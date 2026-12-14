#!/bin/bash
# open-entries reads a Section cell written as "<n>. <slug>", the form the loop writes (mojatable, 14 Dec 2026: every such row,
# resolved or not, counted as open for every section, so the merge gate could never pass). No model call.
set -u
P="$(cd "$(dirname "$0")/.." && pwd)/bin/_relay.py"; fail=0
f="$(mktemp)"; trap 'rm -f "$f"' EXIT
cat > "$f" <<'T'
| Section | Source | Level | Files | Failing test | State |
|---|---|---|---|---|---|
| 1. p1-foundations | review:review | P1 | a.ts | none | resolved owner 14 Dec 2026: option 2 |
| 1. p1-foundations | review:review | P1 | a.ts | none | open: still too small |
| 2 | verifier | P1 | b.ts | b.test.ts | resolved abc123 |
| §3 | review:db | P0 | c.sql | none | provisional |
| 12. p12-other | review:review | P1 | d.ts | none | open |
| junk row | x | P1 | e.ts | none | resolved x |
T
chk() { local got; got="$(python3 "$P" open-entries "$1" "$f")"; [ "$got" = "$2" ] && echo "ok: section $1 has $2" || { echo "FAIL: section $1 has $got, want $2"; fail=1; }; }
chk 1 2; chk 2 1; chk 3 1; chk 12 2; chk 4 1   # the junk row counts once for every section
exit $fail
