#!/usr/bin/env bash
# Check (0.23.0, Done 7 of SPEC-ai-relay): a session that commits but changes no Status line is progress; after
# AI_RELAY_SESSIONS_PER_SPEC such sessions the runner writes `Blocked: session cap` and goes on. A session that only deletes a branch
# is not progress. A session that never writes anything (it only hits limits) still stops at AI_RELAY_MAX_ATTEMPTS, and the counters
# survive a restart of the runner. Fake claude; no model call. Run: bash claude/ai/evals/relay-progress-caps.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
printf '#!/bin/sh\necho "$1" >> "%s/waits"\n' "$T" > "$FAKE/fake-sleep"; chmod +x "$FAKE/fake-sleep"; export AI_RELAY_SLEEP=fake-sleep
# 1) commits only: progress every time, so the idle rule never fires; the cap does, after 3 sessions, and section 2 runs next
new_repo; spec_handoff 2
cat > "$T/session.sh" <<'SH'
. "$EVAL_T/helpers.sh"; n=$(cat "$EVAL_T/count")
if [ "$n" -le 3 ]; then commit_on feat/s1 "step $n"; else commit_on feat/s2 done; set_status 2 shipped; fi
SH
relay "$H"
check 'three commit-only sessions on section 1, then the session cap' '[ "$(status_of 1)" = blocked ] && [ "$(blocked_of 1)" = "session cap" ]'
check 'commit-only sessions count as progress (logged ok, no idle stop)' '[ "$(grep -c "	ok	" "$STATE/relay.log")" = 4 ] && ! grep -q "idle" "$STATE/relay.log"'
check 'the run went on to section 2' '[ "$(status_of 2)" = shipped ] && [ "$(cat "$T/count")" = 4 ]'
# 2) a session that only deletes a branch is not progress: two in a row stop the handoff (AI_RELAY_IDLE=2)
new_repo; spec_handoff 1; for b in x y; do g branch "old/$b"; done
cat > "$T/session.sh" <<'SH'
n=$(cat "$EVAL_T/count"); git branch -D "old/$( [ "$n" = 1 ] && echo x || echo y)" >/dev/null
SH
relay "$H"
check 'branch deletion is no progress: idle stop after 2 sessions' '[ "$(cat "$T/count")" = 2 ] && grep -q "stopped	idle 2" "$STATE/relay.log"'
# 3) a session that only ever hits a limit: never "no progress", but MAX_ATTEMPTS ends it, across a restart of the runner
new_repo; spec_handoff 1
printf '%s\n' 'RESULT="You'"'"'ve hit your limit · resets 3am"; IS_ERROR=true; EXIT=1; [ "$(cat "$EVAL_T/count")" = 2 ] && ai-relay --stop . 2>/dev/null' > "$T/session.sh"
AI_RELAY_MAX_ATTEMPTS=3 relay --max-specs 1 "$H"
check 'first runner: 2 limited sessions (--max-specs 1 does not count them), then the stop switch' '[ "$(cat "$T/count")" = 2 ] && [ "$(status_of 1)" = approved ]'
AI_RELAY_MAX_ATTEMPTS=3 relay "$H"
check 'restarted runner: one more attempt, then session cap (counters kept)' '[ "$(cat "$T/count")" = 3 ] && [ "$(blocked_of 1)" = "session cap" ]'
check 'the cap resets the counters, so a section set back to approved starts fresh' '[ -z "$(python3 -I "$bin/_relay.py" state "$STATE/relay/repo.state" get "attempts:docs/tasks/b-handoff.md#1")" ]'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; echo "--- log:"; cat "$STATE/relay.log"; }
exit "$fail"
