#!/usr/bin/env bash
# Check (0.23.0, SPEC-ai-relay 4.1 and 4.6): `--parallel 2` runs two repos side by side, each group in its own process with its own lock;
# under the weekly floor both groups pause on one shared pause, then both build. Fake claude; no model call.
# Run: bash claude/ai/evals/relay-parallel.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
export AI_RELAY_WEEK_FLOOR=15 AI_RELAY_WEEK_EVERY=300
reset="$(date -u -r $(( $(date +%s) + 2 * 86400 )) '+%b %-d at %-I%p' | sed 's/AM/am/; s/PM/pm/')"
printf 'Current week (all models): 90%% used · resets %s (UTC)\n' "$reset" > "$T/usage"
printf '#!/bin/sh\necho "$1" >> "%s/waits"\nsed -i "" "s/90%%/5%%/" "%s/usage"; rm -f "%s/state/ai-loop/relay/week.reading"\n' "$T" "$T" "$T" > "$FAKE/fake-sleep"; chmod +x "$FAKE/fake-sleep"
export AI_RELAY_SLEEP=fake-sleep
mk() { local r="$T/$1"; mkdir -p "$r/docs/tasks"; git -C "$r" init -q -b main; echo a > "$r/a.txt"; git -C "$r" add a.txt; git -C "$r" commit -qm init
  printf 'docs/tasks/\n.claude/\n' >> "$r/.git/info/exclude"; printf '## 1. s1\n- Branch: `feat/s1`\nStatus: approved\n' > "$r/docs/tasks/b-handoff.md"; }
mk one; mk two
cat > "$T/session.sh" <<'SH'
. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped; basename "$PWD" >> "$EVAL_T/built"
SH
ai-relay --parallel 2 "$T/one/docs/tasks/b-handoff.md" "$T/two/docs/tasks/b-handoff.md" > "$T/out" 2>&1
st() { python3 -I "$bin/_relay.py" field "$T/$1/docs/tasks/b-handoff.md" 1 status; }
check 'both repos built their spec' '[ "$(st one)" = shipped ] && [ "$(st two)" = shipped ] && [ "$(sort "$T/built" | tr "\n" " ")" = "one two " ]'
check 'both groups paused under the floor before building' '[ -n "$(cat "$T/waits" 2>/dev/null)" ] && [ "$(grep -c "week-pause" "$STATE/relay.log")" -ge 1 ] && grep -q "one	.*paused\|one	.*week-pause" "$STATE/relay.log" && grep -q "two	.*paused\|two	.*week-pause" "$STATE/relay.log"'
check 'no lock is left behind' '[ -z "$(ls -d "$STATE"/relay/lock-* 2>/dev/null)" ]'
[ "$fail" = 0 ] && echo "PASS" || { cat "$T/out"; cat "$STATE/relay.log"; }
exit "$fail"
