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
    else:
        sys.stderr.write(__doc__)
        return 64
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
