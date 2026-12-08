#!/usr/bin/env bash
# Check (0.23.0, Done 5 of SPEC-ai-relay): a fake /usage under the weekly floor makes ai-relay stop the running session, its child
# process and an ai-bg job it started, and write pause_until. A runner killed with KILL during the pause, then started again, finds its
# stale lock, removes it, and waits until pause_until. Fake claude; no model call. Run: bash claude/ai/evals/relay-week-floor.sh
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
export AI_RELAY_WEEK_FLOOR=15 AI_RELAY_WEEK_EVERY=1
reset="$(date -u -r $(( $(date +%s) + 3 * 86400 )) '+%b %-d at %-I%p' | sed 's/AM/am/; s/PM/pm/')"
usage() { printf 'Current week (all models): %s%% used · resets %s (UTC)\n' "$1" "$reset" > "$T/usage"; }
reset_epoch="$(python3 -I "$bin/_limits.py" week < <(usage 0; cat "$T/usage") | cut -d' ' -f2)"
usage 50
new_repo; spec_handoff 1
cat > "$T/session.1.sh" <<'SH'
echo $$ > "$EVAL_T/session.pid"
ai-bg start probe -- sleep 300 >/dev/null; cp "$XDG_STATE_HOME/ai-loop/bg/probe.pid" "$EVAL_T/bg.pid"
sleep 300 & echo $! > "$EVAL_T/child.pid"
printf 'Current week (all models): 90%% used · resets %s (UTC)\n' "$(sed -n 's/.*resets \(.*\) (UTC).*/\1/p' "$EVAL_T/usage")" > "$EVAL_T/usage"
wait
SH
cat > "$T/session.2.sh" <<'SH'
. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped
SH
# the pause: log the wait, then really sleep so the runner can be killed during it
printf '#!/bin/sh\necho $$ > "%s/sleep.pid"; echo "$1" >> "%s/waits"\nexec sleep 60\n' "$T" "$T" > "$FAKE/sleep-long"; chmod +x "$FAKE/sleep-long"
AI_RELAY_SLEEP=sleep-long ai-relay "$H" > "$T/out" 2>&1 & runner=$!
for i in $(seq 1 60); do [ -s "$T/waits" ] && break; sleep 1; done
alive() { kill -0 "$(cat "$1" 2>/dev/null || echo 999999)" 2>/dev/null; }
check 'the session was stopped' '! alive "$T/session.pid"'
check 'its child process was stopped' '! alive "$T/child.pid"'
check 'its ai-bg job was stopped' '! alive "$T/bg.pid"'
pu="$(python3 -I "$bin/_relay.py" state "$STATE/relay/repo.state" get pause_until)"
check "pause_until is the reset + 10 min ($pu)" '[ "$pu" = $(( reset_epoch + 600 )) ]'
check 'the stopped session counts as a limit' 'grep -q "	limit	.*weekly floor" "$STATE/relay.log"'
kill -KILL "$runner"; wait "$runner" 2>/dev/null; kill "$(cat "$T/sleep.pid")" 2>/dev/null
check 'the killed runner left its lock behind' '[ -f "$STATE/relay/lock-repo/pid" ]'
# restart: the stale lock is taken over and the run waits until pause_until; the wait "ends" with the week reset
printf '#!/bin/sh\necho "$1" >> "%s/waits2"\nsed -i "" "s/90%%/0%%/" "%s/usage"\n' "$T" "$T" > "$FAKE/fake-sleep"; chmod +x "$FAKE/fake-sleep"
t0=$(date +%s); AI_RELAY_SLEEP=fake-sleep relay "$H"
w="$(head -1 "$T/waits2" 2>/dev/null)"
check 'the restart found the stale lock' 'grep -q "stale lock" "$T/out"'
check "the restart waited until pause_until (${w:-none} s)" '[ -n "$w" ] && [ $(( t0 + w - pu )) -ge -3 ] && [ $(( t0 + w - pu )) -le 3 ]'
check 'after the pause the spec was built' '[ "$(status_of 1)" = shipped ] && [ "$(cat "$T/count")" = 2 ]'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; echo "--- log:"; cat "$STATE/relay.log"; }
exit "$fail"
