#!/usr/bin/env python3
"""ai-relay helpers (0.23.0). Standard library only. ai-relay calls these; every write is a temporary file and a rename.

  _relay.py header <handoff> <key>              value of a header line (Mode, Integration, Base, Verify, Stop after, Plan specs,
                                                Decide, Lock, On open findings) above the first `## ` section, or nothing
  _relay.py target <handoff>                    number of the section the next session builds: the first `approved` or `building`
                                                section up to `Stop after`; nothing when none is left
  _relay.py left <handoff>                      how many such sections are left
  _relay.py field <handoff> <n> <name>          status | blocked | branch | merge_ready | merged | spec | spec_none | depends
  _relay.py set <handoff> <n> <Key=value>…      set Status, Blocked, Merged or Merge-ready lines in section n ("Key=" removes it)
  _relay.py state <file> get <key> | set <key=value>… | incr <key>    the run's state file (JSON)
  _relay.py deny <list>                         one deny-list entry per line ("Bash(git push:*) mcp__x" → 2 lines)
  _relay.py limit <out.json> <err> <rc>         reset epoch when the session ended on a Claude limit, "unknown" when it did but
                                                gave no time, nothing otherwise
Job mode (section 3.2 of SPEC-ai-relay):
  _relay.py deps-block <handoff>                block every open section that depends on a blocked one ("depends on <n>"); prints them
  _relay.py first-blocked <handoff>             the first blocked section up to `Stop after`, or nothing
  _relay.py open-entries <n> <file>…            open entries of section n in the open findings tables (an unreadable row counts)
  _relay.py slices <spec text file>             "name<TAB>paths" per review slice of a spec
  _relay.py gate-reviews <repo> <reviews.log> <commit gate tree> <slices file> <integration tip>   merge gate check 2: prints why it fails, or nothing
  _relay.py list <handoff>                      "n<TAB>status<TAB>merge_ready<TAB>merged" per section up to `Stop after`
  _relay.py section-text <handoff> <n>          the lines of section n
  _relay.py report <handoff> <out.md>           the short final report the runner writes when the report session failed
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

OPEN = ("approved", "building")
HEADER_KEYS = ("Mode", "Integration", "Base", "Verify", "Stop after", "Plan specs", "Decide", "Lock", "On open findings")


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def write_atomic(path, text):
    tmp = f"{path}.tmp.{os.getpid()}"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def header(text, key):
    for line in text.splitlines():
        if line.startswith("## "):
            break
        m = re.match(r"^\s*(?:[-*]\s*)?\**" + re.escape(key) + r"\**\s*:\s*(.+?)\s*$", line, re.I)
        if m:
            return m.group(1).strip().strip("`").strip()
    return ""


def sections(text):
    """[{n, start, end, lines...}] for every `## ` section that has a Status line, in file order."""
    lines = text.splitlines()
    out, cur = [], None
    for i, line in enumerate(lines):
        if line.startswith("## "):
            if cur:
                cur["end"] = i
                out.append(cur)
            m = re.match(r"^##\s+(\d+)[.):]?\s*(.*)$", line)
            cur = {"n": int(m.group(1)) if m else None, "title": (m.group(2) if m else line[3:]).strip(), "start": i}
    if cur:
        cur["end"] = len(lines)
        out.append(cur)
    res, ordinal = [], 0
    for s in out:
        body = lines[s["start"] + 1:s["end"]]
        st = next((re.match(r"^Status:\s*([a-z]+)", l) for l in body if re.match(r"^Status:\s*[a-z]+", l)), None)
        if not st:
            continue
        ordinal += 1
        s["n"] = s["n"] if s["n"] is not None else ordinal
        s["status"] = st.group(1)
        s["body"] = body
        s.update(parse_fields(body))
        res.append(s)
    return res


def parse_fields(body):
    f = {"blocked": "", "branch": "", "merge_ready": "", "merged": "", "spec": "", "spec_none": "0", "depends": "all", "scope": ""}
    for l in body:
        m = re.match(r"^Blocked:\s*(.*)$", l)
        if m:
            f["blocked"] = m.group(1).strip()
        m = re.match(r"^Merge-ready:\s*`?([0-9a-fA-F]{7,40})", l)
        if m:
            f["merge_ready"] = m.group(1)
        m = re.match(r"^Merged:\s*`?([0-9a-fA-F]{7,40})", l)
        if m:
            f["merged"] = m.group(1)
        m = re.match(r"^\s*(?:[-*]\s*)?Branch:\s*`([^`]+)`", l) or re.match(r"^\s*(?:[-*]\s*)?Branch:\s*([^\s,;·`]+)", l)
        if m and not f["branch"]:
            f["branch"] = m.group(1)
        m = re.match(r"^\s*(?:[-*]\s*)?Depends on:\s*(.*)$", l, re.I)
        if m:
            v = m.group(1).strip().lower()
            f["depends"] = "none" if v in ("", "none", "-", "nothing") else ",".join(re.findall(r"\d+", v)) or "none"
        m = re.match(r"^\s*(?:[-*]\s*)?Spec:\s*`?([^`\s]+)", l)
        if m:
            if m.group(1).lower().rstrip(".") == "none":
                f["spec_none"] = "1"
            elif not f["spec"]:
                f["spec"] = m.group(1)
        m = re.match(r"^\s*(?:[-*]\s*)?Scope:\s*(.*)$", l)
        if m:
            f["scope"] = m.group(1).strip()
    if not f["spec"]:
        m = re.search(r"docs/specs/SPEC-[A-Za-z0-9._-]+\.md", "\n".join(body))
        if m:
            f["spec"] = m.group(0)
    return f


def stop_after(text):
    v = re.findall(r"\d+", header(text, "Stop after"))
    return int(v[0]) if v else None


def in_scope(text):
    cap = stop_after(text)
    return [s for s in sections(text) if cap is None or s["n"] <= cap]


def find(text, n):
    for s in sections(text):
        if s["n"] == int(n):
            return s
    return None


def set_lines(path, n, pairs):
    text = read(path)
    s = find(text, n)
    if not s:
        raise SystemExit(f"_relay.py: no section {n} with a Status line in {path}")
    lines = text.splitlines()
    body = lines[s["start"] + 1:s["end"]]
    order = ["Status", "Blocked", "Merge-ready", "Merged"]
    for key, val in pairs:
        idx = next((i for i, l in enumerate(body) if re.match(r"^" + re.escape(key) + r":", l)), None)
        new = f"{key}: {val}" if val else None
        if idx is not None:
            if new:
                body[idx] = new
            else:
                del body[idx]
        elif new:  # insert under the Status line, after the lines that come before this one in `order`
            at = next(i for i, l in enumerate(body) if re.match(r"^Status:", l))
            for k in order[1:order.index(key)] if key in order else order[1:]:
                j = next((i for i, l in enumerate(body) if re.match(r"^" + re.escape(k) + r":", l)), None)
                if j is not None and j > at:
                    at = j
            body.insert(at + 1, new)
    lines[s["start"] + 1:s["end"]] = body
    write_atomic(path, "\n".join(lines) + ("\n" if text.endswith("\n") else ""))


def state(path, op, args):
    try:
        d = json.loads(read(path))
    except Exception:
        d = {}
    if op == "get":
        v = d.get(args[0], "")
        print(v)
        return
    if op == "set":
        for a in args:
            k, _, v = a.partition("=")
            if v == "":
                d.pop(k, None)
            else:
                d[k] = v
    elif op == "incr":
        d[args[0]] = str(int(d.get(args[0]) or 0) + 1)
        print(d[args[0]])
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    write_atomic(path, json.dumps(d, indent=1, sort_keys=True) + "\n")


def deny(spec):
    for item in re.findall(r"[^\s(]+\([^)]*\)|[^\s]+", spec):
        print(item)


LIMIT_GATE = re.compile(r"(?:hit|reached) your[^\n]{0,40}?limit|usage limit (?:has been |was )?reached|limit reached\|\d{10}", re.I)


def limit(out, err, rc):
    """Claude's own wording only: a loop report that quotes a lane's "Resets in 2h" must not pause the run."""
    try:
        raw = read(out)
    except OSError:
        raw = ""
    try:
        d = json.loads(raw)
        result, is_error = str(d.get("result") or ""), bool(d.get("is_error"))
    except Exception:
        d, result, is_error = None, raw[-2000:], True
    try:
        e = read(err)[-4000:]
    except OSError:
        e = ""
    texts = [e] if LIMIT_GATE.search(e) else []
    if LIMIT_GATE.search(result) and (is_error or rc != "0" or len(result) < 600):
        texts.append(result)
    if not texts:
        return
    import _limits
    at = _limits.parse_reset("\n".join(texts))
    print(int(at) if at else "unknown")


def deps_block(path):
    changed = []
    while True:
        text = read(path)
        secs = in_scope(text)
        status = {x["n"]: x["status"] for x in secs}
        hit = None
        for x in secs:
            if x["status"] not in OPEN:
                continue
            deps = [d["n"] for d in secs if d["n"] < x["n"]] if x["depends"] == "all" else \
                ([] if x["depends"] == "none" else [int(d) for d in x["depends"].split(",") if d])
            bad = next((d for d in deps if status.get(d) == "blocked"), None)
            if bad is not None:
                hit = (x["n"], bad)
                break
        if not hit:
            break
        set_lines(path, hit[0], [("Status", "blocked"), ("Blocked", f"depends on {hit[1]}")])
        changed.append(str(hit[0]))
    if changed:
        print(" ".join(changed))


def open_entries(n, paths):
    """Rows of a markdown table: | Section | Source | Level | Files | Failing test | State |. State `open` blocks; `resolved <commit>`
    and `provisional` (an unattended planning answer, 5.4) do not. A row whose section or state cannot be read counts as open."""
    count = 0
    for p in paths:
        try:
            text = read(p)
        except OSError:
            continue
        for line in text.splitlines():
            if not line.strip().startswith("|"):
                continue
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if not cells or all(re.fullmatch(r":?-{2,}:?", c) for c in cells if c) or cells[0].lower().startswith("section"):
                continue
            sec = re.match(r"(?:§|#|section\s*)?(\d+)(?:\.\s|\s*$)", cells[0], re.I)   # "1", "§1", "1. <slug>" (the loop writes the last)
            state_ = cells[-1].lower()
            known = re.match(r"(open|resolved|provisional)\b", state_)
            if sec and int(sec.group(1)) != int(n):
                continue
            if not sec or not known or known.group(1) == "open":
                count += 1
    print(count)


def slices(text):
    out, on = [], False
    for line in text.splitlines():
        if re.match(r"^\s*(?:#+\s*)?Review slices:?\s*$", line, re.I):
            on = True
            continue
        if on:
            m = re.match(r"^\s*[-*]\s*([A-Za-z0-9_.-]+)\s*:\s*([^|]+?)\s*(?:\|.*)?$", line)
            if m:
                out.append((m.group(1), m.group(2).split()))
            elif line.strip() or out:  # the list ends at its first blank line or at any other line
                on = False
    return out


ALLOWED_TIERS = ("normal", "focus", "boost")


def gate_reviews(repo, log, ctree, slices_file, integ_tip=""):
    """Check 2: per slice (or the one review), the last Codex review on the normal, focus or boost tier of this repo whose reviewed tree
    matches the commit says SHIP. With slices a tree matches on the slice's paths; a later change no slice covers fails the gate.
    The review's base (reviews.log column 16) must be the integration branch: its recorded tip or a commit on it. A review against the
    section's own branch diffs nothing, so it is no review of the section's work. A row with no base column does not count."""
    import subprocess

    def git(*a):
        return subprocess.run(["git", "-C", repo, *a], capture_output=True, text=True)
    common = os.path.realpath(os.path.join(repo, git("rev-parse", "--git-common-dir").stdout.strip()))
    try:
        sl = slices(read(slices_file)) if slices_file else []
    except OSError:
        sl = []
    covered = [p.rstrip("/") for _, ps in sl for p in ps]
    based = {}

    def on_integ(b):  # the review's base is on the integration branch (its recorded tip or an older commit of it)
        if b not in based:
            based[b] = bool(b) and bool(integ_tip) and git("merge-base", "--is-ancestor", b, integ_tip).returncode == 0
        return based[b]
    rows = []
    try:
        for line in open(log, encoding="utf-8", errors="replace"):
            f = line.rstrip("\n").split("\t")
            if len(f) < 15 or f[2] not in ("diff", "recheck") or f[6] not in ("ok", "same"):
                continue
            if os.path.realpath(f[14]) != common:
                continue
            rows.append({"lane": f[3], "verdict": f[5], "slice": "" if f[10] == "-" else f[10], "tree": f[11], "tier": f[12],
                         "base": f[15] if len(f) > 15 and f[15] != "-" else ""})
    except OSError:
        pass
    if sl and integ_tip:  # with slices, every path the section changes (docs/tasks/ left out) must be inside some slice
        names = [x for x in git("diff", "--name-only", "-z", "--no-renames", "--no-ext-diff", integ_tip, ctree).stdout.split("\0") if x]
        loose = [x for x in names if not x.startswith("docs/tasks/")
                 and not any(x == c or x.startswith(c + "/") for c in covered)]
        if loose:
            more = f" and {len(loose) - 3} more" if len(loose) > 3 else ""
            return f"{', '.join(loose[:3])}{more} changed and no review slice covers them"
    for name, paths in (sl or [("", [])]):
        label = f"slice {name}" if name else "the review"
        mine = [r for r in rows if r["slice"] == name and r["tree"] not in ("", "-")]
        if paths:
            match = lambda r: git("diff", "--quiet", r["tree"], ctree, "--", *paths).returncode == 0
        else:
            match = lambda r: r["tree"] == ctree
        codex = [r for r in mine if r["lane"] == "codex" and r["tier"] in ALLOWED_TIERS]
        good = [r for r in codex if on_integ(r["base"])]
        same = [r for r in good if match(r)]
        if not same:
            off = [r for r in codex if match(r) and r["verdict"] == "SHIP" and not on_integ(r["base"])]
            if off:
                b = off[-1]["base"][:12] or "no base recorded"
                return f"the Codex SHIP for {label} on this tree was a review against {b}, not the integration branch"
        if same:
            last = same[-1]
            if last["verdict"] != "SHIP":
                return f"the last Codex review of {label} on this tree says {last['verdict']}"
            if paths:  # a change after this review that no slice covers was never reviewed
                names = [x for x in git("diff", "--name-only", "-z", "--no-renames", "--no-ext-diff", last["tree"], ctree).stdout.split("\0") if x]
                loose = [n for n in names if not any(n == c or n.startswith(c + "/") for c in covered)]
                if loose:
                    return f"{loose[0]} changed after the {label} review and no review slice covers it"
            continue
        other = [r for r in mine if r["verdict"] == "SHIP" and match(r)]
        if other:
            return f"the SHIP for {label} on this tree came from a {other[-1]['tier']} review ({other[-1]['lane']}), not Codex on its normal or focus tier"
        if any(r["verdict"] == "SHIP" for r in good):
            return f"the Codex SHIP for {label} is for an older tree; recheck it on the final tree"
        return f"no Codex SHIP in reviews.log for {label}"
    return ""


def report(path, out):
    text = read(path)
    job = os.path.basename(path).replace("-handoff.md", "")
    lines = [f"# {job}: final report (written by ai-relay)", "",
             "The report session did not finish, so ai-relay wrote this short report from the handoff's Status and Blocked lines.", "",
             "| Section | Status | Blocked | Merged |", "|---|---|---|---|"]
    for x in in_scope(text):
        lines.append(f"| {x['n']}. {x['title']} | {x['status']} | {x['blocked'] or '-'} | {x['merged'] or '-'} |")
    lines += ["", f"Integration branch: `{header(text, 'Integration') or 'relay/' + job}`, base `{header(text, 'Base') or 'main'}`. "
              "Nothing was pushed. Read the handoff and its run notes before you merge."]
    write_atomic(out, "\n".join(lines) + "\n")


def main(a):
    cmd = a[0] if a else ""
    if cmd == "header" and len(a) == 3:
        print(header(read(a[1]), a[2]))
    elif cmd == "target" and len(a) == 2:
        s = next((s for s in in_scope(read(a[1])) if s["status"] in OPEN), None)
        if s:
            print(s["n"])
    elif cmd == "left" and len(a) == 2:
        print(sum(1 for s in in_scope(read(a[1])) if s["status"] in OPEN))
    elif cmd == "field" and len(a) == 4:
        s = find(read(a[1]), a[2])
        if s:
            print(s.get(a[3], ""))
    elif cmd == "set" and len(a) >= 4:
        set_lines(a[1], a[2], [p.partition("=")[::2] for p in a[3:]])
    elif cmd == "state" and len(a) >= 3:
        state(a[1], a[2], a[3:])
    elif cmd == "deny" and len(a) == 2:
        deny(a[1])
    elif cmd == "limit" and len(a) == 4:
        limit(a[1], a[2], a[3])
    elif cmd == "deps-block" and len(a) == 2:
        deps_block(a[1])
    elif cmd == "first-blocked" and len(a) == 2:
        s = next((s for s in in_scope(read(a[1])) if s["status"] == "blocked"), None)
        if s:
            print(s["n"])
    elif cmd == "open-entries" and len(a) >= 2:
        open_entries(a[1], a[2:])
    elif cmd == "slices" and len(a) == 2:
        for name, paths in slices(read(a[1])):
            print(name + "\t" + " ".join(paths))
    elif cmd == "gate-reviews" and len(a) in (5, 6):
        r = gate_reviews(a[1], a[2], a[3], a[4], a[5] if len(a) == 6 else "")
        if r:
            print(r)
    elif cmd == "list" and len(a) == 2:
        for x in in_scope(read(a[1])):
            print(f"{x['n']}\t{x['status']}\t{x['merge_ready'] or '-'}\t{x['merged'] or '-'}")
    elif cmd == "section-text" and len(a) == 3:
        x = find(read(a[1]), a[2])
        if x:
            print("\n".join(x["body"]))
    elif cmd == "report" and len(a) == 3:
        report(a[1], a[2])
    else:
        sys.stderr.write(__doc__)
        return 64
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
