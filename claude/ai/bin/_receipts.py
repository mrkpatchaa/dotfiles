#!/usr/bin/env python3
"""ai-relay run receipts (0.22.0; job receipts 0.23.0). Standard library only.

  _receipts.py write <dir> <out.json> <repo> <handoff> <n> <outcome> <sec> <before> <after> [--accept-base B --build-base I [--build-tip T]]
      One receipt per spec run: <dir>/<YYYY-MM-DD>/<repo>-<HHMMSS>-<n>.json, then that day's SUMMARY.md again.
      A job run (0.23.0) builds on the integration branch I and is accepted only in the job's Base B: it stores both.
  _receipts.py report <dir> [--days N]
      Accepted (the branch tip stored by the run is in its base), rejected (not in it after 7 days), pending (younger).
      A run that stored no tip and ended blocked built nothing: failed.
      A squash merge drops the tip from the base, so it reads as rejected: merge relay branches with a merge commit.
      A job receipt stays pending while its integration branch exists, and turns rejected when that branch is deleted without a merge
      into Base, or after AI_RELAY_JOB_PENDING_DAYS (30) days.
  _receipts.py backfill <dir> <relay.log> <relay-output-dir> <repos-root>
      Receipts for the runs already in relay.log, from the saved outputs. Skips a run that has a receipt.

A receipt holds no prompt text and no secrets: counts, cost, statuses, the branch and its tip.
"""
import datetime as dt
import glob
import json
import os
import re
import subprocess
import sys

OPEN = ("approved", "building")
REJECT_AFTER_DAYS = 7
JOB_PENDING_DAYS = int(os.environ.get("AI_RELAY_JOB_PENDING_DAYS") or 30)


def git(repo, *args):
    try:
        r = subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, timeout=30)
        return r.stdout.strip() if r.returncode == 0 else None
    except Exception:
        return None


def branch_commits(repo, tip, base):
    """Commits of the branch. Unmerged: base..tip. Merged: from the base's first parent at the merge commit to the tip."""
    if subprocess.run(["git", "-C", repo, "merge-base", "--is-ancestor", tip, base], capture_output=True).returncode != 0:
        return git(repo, "rev-list", "--count", f"{base}..{tip}")
    line = git(repo, "rev-list", "--first-parent", "--ancestry-path", f"{tip}..{base}")
    if not line:  # fast-forward or the base is the tip: no merge commit to measure from
        return None
    merge = line.split()[-1]
    return git(repo, "rev-list", "--count", f"{merge}^1..{tip}")


def branch_tip(repo, branch, base):
    """The branch tip. A merged branch is often deleted: then the second parent of the merge commit that names it."""
    tip = git(repo, "rev-parse", "--verify", "-q", "--end-of-options", branch)
    if tip:
        return tip
    names = (f"Merge branch '{branch}'", f"Merge branch '{branch}' into ")
    merges = git(repo, "log", "--merges", "--first-parent", "-n", "500", "--format=%P%x09%s", "--end-of-options", base) or ""
    for line in merges.splitlines():
        parents, _, subject = line.partition("\t")
        parents = parents.split()
        pr = re.match(r"^Merge pull request #\d+ from [^/\s]+/(\S+)$", subject)
        if len(parents) >= 2 and (subject == names[0] or subject.startswith(names[1]) or (pr and pr.group(1) == branch)):
            return parents[1]
    return None


def default_base(repo):
    """The branch a repo merges into: origin/HEAD, else the first of main, master, develop that exists."""
    ref = git(repo, "symbolic-ref", "--short", "-q", "refs/remotes/origin/HEAD")
    if ref and "/" in ref:
        return ref.split("/", 1)[1]
    for b in ("main", "master", "develop"):
        if git(repo, "rev-parse", "--verify", "-q", "--end-of-options", b):
            return b
    return "main"


def resolve_base(repo, base):
    """The base if it resolves here, else the repo's default branch. Receipts before 0.22.8 wrote "main" for every
    handoff whose base the parser missed, and assigame-next has no main (its 11 Nov 2026 receipts read "pending")."""
    if base and git(repo, "rev-parse", "--verify", "-q", "--end-of-options", base):
        return base
    return default_base(repo)


def handoff_specs(path):
    """[(spec name, branch, base)] in file order, one per `Status:` line.
    A finished handoff moves from docs/tasks/ to docs/archive/, so a later backfill looks there too."""
    text = None
    for p in (path, path.replace("/docs/tasks/", "/docs/archive/")):
        try:
            text = open(p, encoding="utf-8").read()
            break
        except OSError:
            continue
    if text is None:
        return []
    specs, name, branch, base = [], None, None, None
    for line in text.splitlines():
        m = re.match(r"^##\s+(?:\d+\.\s*)?(.+?)\s*$", line)
        if m:
            name, branch, base = m.group(1), None, None
            continue
        m = re.match(r"^-\s*Branch:\s*`([^`]+)`(.*)$", line)
        if m:  # the base comes as ", base `x`", " · base `x`" or ". Base: x" (handoffs of Oct–Nov 2026)
            b = re.search(r"\bbase:?\s*`?([A-Za-z0-9._/-]+)", m.group(2), re.I)
            branch, base = m.group(1), b.group(1) if b else None
            continue
        if re.match(r"^Status:\s*[a-z]+", line):
            specs.append((name, branch, base))
    return specs


def changed_index(before, after):
    b, a = before.split(), after.split()
    for i, (x, y) in enumerate(zip(b, a)):
        if x != y:
            return i
    return next((i for i, x in enumerate(a) if x in OPEN), None) if a else None


def load_json(path):
    try:
        return json.load(open(path, encoding="utf-8"))
    except Exception:
        return {}


def receipt(out_json, repo, handoff, n, outcome, sec, before, after, when, accept_base=None, build_base=None, build_tip=None):
    d = load_json(out_json)
    u = d.get("usage") or {}
    specs = handoff_specs(handoff)
    i = changed_index(before, after)
    name, branch, base = specs[i] if i is not None and i < len(specs) else (None, None, None)
    base = build_base or resolve_base(repo, base)
    tip = branch_tip(repo, branch, base) if branch else None
    commits = branch_commits(repo, tip, base) if tip else None
    after_list = after.split()
    return {
        "date": when.strftime("%Y-%m-%d"), "ended": when.strftime("%Y-%m-%dT%H:%M:%S"),
        "repo": os.path.basename(repo), "repo_path": repo, "handoff": os.path.relpath(handoff, repo),
        "run": n, "outcome": outcome, "spec": name,
        "status_before": before.split()[i] if i is not None and i < len(before.split()) else None,
        "status_after": after_list[i] if i is not None and i < len(after_list) else None,
        "branch": branch, "base": base, "tip": tip, "commits": int(commits) if commits else None,
        "seconds": int(sec) if str(sec).isdigit() else None,
        "cost_usd": d.get("total_cost_usd"), "turns": d.get("num_turns"), "session": d.get("session_id"),
        "tokens": {k: u.get(k) for k in ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens")},
        "models": sorted((d.get("modelUsage") or {}).keys()),
        **({"job": True, "accept_base": accept_base, "build_base": build_base,
            # no work: the branch tip was already in the integration branch as it stood when the session started (build_tip)
            "no_work": bool(tip and repo and build_tip and subprocess.run(
                ["git", "-C", repo, "merge-base", "--is-ancestor", tip, build_tip], capture_output=True).returncode == 0)}
           if accept_base else {}),
    }


def save(rdir, r, when):
    day = os.path.join(rdir, r["date"])
    os.makedirs(day, exist_ok=True)
    path = os.path.join(day, f"{r['repo']}-{when.strftime('%H%M%S')}-{r['run']}.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(r, f, indent=2)
        f.write("\n")
    summary(day)
    return path


def money(x):
    return f"${x:.2f}" if isinstance(x, (int, float)) else "?"


def summary(day):
    rows = [load_json(p) for p in sorted(glob.glob(os.path.join(day, "*.json")))]
    cost = sum(r.get("cost_usd") or 0 for r in rows)
    secs = sum(r.get("seconds") or 0 for r in rows)
    lines = [f"# ai-relay receipts, {os.path.basename(day)}", "",
             f"{len(rows)} spec runs, {money(cost)} API-equivalent, {secs // 3600} h {secs % 3600 // 60:02d} min.", "",
             "| Repo | Spec | Outcome | Status | Branch | Commits | Time | Cost |", "|---|---|---|---|---|---|---|---|"]
    for r in rows:
        lines.append("| {} | {} | {} | {} → {} | `{}` | {} | {} min | {} |".format(
            r.get("repo"), r.get("spec") or "?", r.get("outcome"), r.get("status_before") or "?", r.get("status_after") or "?",
            r.get("branch") or "?", r.get("commits") if r.get("commits") is not None else "?",
            (r.get("seconds") or 0) // 60, money(r.get("cost_usd"))))
    lines += ["", "Accepted or rejected: `ai-relay --receipts`."]
    with open(os.path.join(day, "SUMMARY.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def verdict(r, today):
    """Only the tip stored at write time counts (0.22.10). No tip means the run built nothing: the branch it names may be built
    later by another run, and its tip of today merged. The 45 s run of 11 Nov 2026 ended "blocked" with no tip and read "accepted"."""
    repo, tip = r.get("repo_path"), r.get("tip")
    base = resolve_base(repo, r.get("base")) if repo else (r.get("base") or "main")
    if not tip and r.get("status_after") == "blocked":
        return "failed"
    if r.get("accept_base"):  # a job run (0.23.0): the local merge into the integration branch is not acceptance
        return job_verdict(r, today, repo, tip)
    if r.get("commits") == 0:
        return "rejected" if (today - dt.date.fromisoformat(r["date"])).days >= REJECT_AFTER_DAYS else "pending"
    if tip and repo and subprocess.run(["git", "-C", repo, "merge-base", "--is-ancestor", tip, base],
                                       capture_output=True).returncode == 0:
        return "accepted"
    age = (today - dt.date.fromisoformat(r["date"])).days
    return "rejected" if age >= REJECT_AFTER_DAYS else "pending"


def job_verdict(r, today, repo, tip):
    accept = r["accept_base"]
    if r.get("no_work"):  # the tip was in the integration branch before the session: nothing of this run can be accepted
        return "rejected" if (today - dt.date.fromisoformat(r["date"])).days >= JOB_PENDING_DAYS else "pending"
    if tip and repo and git(repo, "rev-parse", "--verify", "-q", "--end-of-options", accept) and subprocess.run(
            ["git", "-C", repo, "merge-base", "--is-ancestor", tip, accept], capture_output=True).returncode == 0:
        return "accepted"
    if (today - dt.date.fromisoformat(r["date"])).days >= JOB_PENDING_DAYS:
        return "rejected"
    build = r.get("build_base")
    if repo and build and not git(repo, "rev-parse", "--verify", "-q", "--end-of-options", "refs/heads/" + build):
        return "rejected"  # the integration branch was deleted without a merge into Base
    return "pending"


def report(rdir, days):
    today = dt.date.today()
    since = today - dt.timedelta(days=days)
    rows = []
    for p in sorted(glob.glob(os.path.join(rdir, "*", "*.json"))):
        r = load_json(p)
        if r.get("date") and dt.date.fromisoformat(r["date"]) >= since:
            rows.append(r)
    if not rows:
        print(f"receipts: no run in the last {days} days ({rdir})")
        return
    counts = {"accepted": 0, "rejected": 0, "pending": 0, "failed": 0, "retried": 0, "capped": 0}
    cost = 0.0
    for r in rows:
        o = r.get("outcome")
        v = verdict(r, today) if o == "ok" else {"limit": "retried", "capped": "capped"}.get(o, "failed")
        counts[v] += 1
        cost += r.get("cost_usd") or 0
        print(f"{r['date']}  {r.get('repo')}  {r.get('spec') or '?'}  {o}  {v}  {money(r.get('cost_usd'))}")
    per = money(cost / counts["accepted"]) if counts["accepted"] else "none accepted"
    print(f"receipts ({days} days): {len(rows)} runs, {counts['accepted']} accepted, {counts['rejected']} rejected, "
          f"{counts['pending']} pending, {counts['failed']} failed (no progress or error), {counts['retried']} hit a limit, {counts['capped']} hit a turn or budget cap, "
          f"{money(cost)}, {per} per accepted spec")


def find_repo(root, name):
    for p in [os.path.join(root, name)] + glob.glob(os.path.join(root, "*", name)):
        if os.path.isdir(os.path.join(p, ".git")):
            return p
    return None


def backfill(rdir, log, nd, root):
    done = {(r.get("session")) for r in (load_json(p) for p in glob.glob(os.path.join(rdir, "*", "*.json")))}
    if not os.path.isfile(log):
        print(f"backfill: no relay log at {log}")
        return
    prev, made = {}, 0
    for line in open(log, encoding="utf-8"):
        parts = line.rstrip("\n").split("\t")
        if len(parts) < 6 or parts[3] == "-" or parts[4] in ("done", "stopped"):
            continue
        ts, name, rel, n, outcome, detail = parts[:6]
        repo = find_repo(root, name)
        if not repo:
            continue
        when = dt.datetime.fromisoformat(ts)
        m = re.search(r"(?:^|; )((?:[a-z]+ )*[a-z]+) ?; session", detail)
        key = (name, rel)
        after = m.group(1) if m else (prev.get(key) or "")
        before = prev.get(key) or " ".join(
            ("approved" if i == 0 else s) for i, s in enumerate(after.split()))  # first run: assume spec 1 changed
        prev[key] = after or before
        outs = [p for p in sorted(glob.glob(os.path.join(nd, f"*-{name}-{n}.json")))
                if dt.datetime.strptime(os.path.basename(p)[:15], "%Y%m%d-%H%M%S") <= when]
        if not outs:
            continue
        sec = (re.match(r"(\d+)s", detail) or [None, ""])[1]
        r = receipt(outs[-1], repo, os.path.join(repo, rel), int(n), outcome, sec, before, after, when)
        if r.get("session") in done:
            continue
        save(rdir, r, when)
        made += 1
    print(f"backfill: {made} receipts written to {rdir}")


def main(a):
    if len(a) >= 10 and a[0] == "write":
        rdir, out, repo, handoff, n, outcome, sec, before, after = a[1:10]
        opt = dict(zip(a[10::2], a[11::2]))
        when = dt.datetime.now()
        print(save(rdir, receipt(out, repo, handoff, int(n), outcome, sec, before, after, when,
                                 opt.get("--accept-base"), opt.get("--build-base"), opt.get("--build-tip")), when))
    elif len(a) >= 2 and a[0] == "report":
        days = int(a[a.index("--days") + 1]) if "--days" in a else 30
        report(a[1], days)
    elif len(a) == 5 and a[0] == "backfill":
        backfill(*a[1:5])
    else:
        print(__doc__, file=sys.stderr)
        return 64
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
