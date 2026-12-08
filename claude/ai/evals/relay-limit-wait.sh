#!/usr/bin/env bash
# Check (0.23.0, Done 4 of SPEC-ai-relay): a Claude limit whose reset is 2 days away makes ai-relay wait, not stop, when
# AI_RELAY_MAX_WAIT=0 (the default); a cap set by the owner still stops. AI_RELAY_SLEEP logs the wait instead of sleeping.
# Fake claude; no model call. Run: bash claude/ai/evals/relay-limit-wait.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
printf '#!/bin/sh\necho "$1" >> "%s/waits"\n' "$T" > "$FAKE/fake-sleep"; chmod +x "$FAKE/fake-sleep"; export AI_RELAY_SLEEP=fake-sleep
reset_in_2d="$(LIMITS_NOW= python3 -I -c 'import time; t=time.localtime(time.time()+2*86400); print(time.strftime("%b %-d, %-I%p", t).lower().capitalize().replace("am","am").replace("pm","pm"))')"
limit_session() { printf '%s\n' "RESULT=\"You've hit your limit · resets $reset_in_2d\"; IS_ERROR=true; EXIT=1" > "$T/session.1.sh"; }
new_repo; spec_handoff 1; limit_session
cat > "$T/session.2.sh" <<'SH'
. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped
SH
relay "$H"; rc=$?
w="$(head -1 "$T/waits" 2>/dev/null)"
check 'the run waited, then ran the same spec again' '[ "$(cat "$T/count")" = 2 ] && [ "$(status_of 1)" = shipped ] && [ "$rc" = 0 ]'
check "the wait is about 2 days (${w:-none} s)" '[ -n "$w" ] && [ "$w" -gt $(( 86400 + 3600 )) ] && [ "$w" -le $(( 2 * 86400 + 200 )) ]'
check 'the log says limit, then ok' '[ "$(cut -f5 "$STATE/relay.log" | tr "\n" " ")" = "limit ok done " ]'
new_repo; spec_handoff 1; limit_session; rm -f "$T/waits"
AI_RELAY_MAX_WAIT=21600 relay "$H"
check 'with AI_RELAY_MAX_WAIT=21600 the same limit stops the run' '[ "$(cat "$T/count")" = 1 ] && [ ! -f "$T/waits" ] && grep -q "past AI_RELAY_MAX_WAIT" "$T/out"'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; }
exit "$fail"
