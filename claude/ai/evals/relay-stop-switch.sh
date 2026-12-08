#!/usr/bin/env bash
# Check (0.23.0, Done 6 of SPEC-ai-relay): `.relay-stop` stops the run at the next session boundary and is renamed `.relay-stop.done`,
# so a second start runs. `--stop --now` also stops the running session. Fake claude; no model call.
# Run: bash claude/ai/evals/relay-stop-switch.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
new_repo; spec_handoff 3
cat > "$T/session.sh" <<'SH'
. "$EVAL_T/helpers.sh"; n=$(cat "$EVAL_T/count"); commit_on "feat/s$n" "built $n"; set_status "$n" shipped
[ "$n" = 1 ] && ai-relay --stop . 2>/dev/null   # the owner asks for a stop while session 1 runs
SH
relay "$H"
check 'the run stopped after the session that was running' '[ "$(cat "$T/count")" = 1 ] && [ "$(status_of 1)" = shipped ] && [ "$(status_of 2)" = approved ]'
check 'the switch was renamed .relay-stop.done' '[ ! -e "$R/.relay-stop" ] && [ -f "$R/.relay-stop.done" ]'
check '.relay-stop* is in .git/info/exclude' 'grep -qxF ".relay-stop*" "$R/.git/info/exclude" && [ -z "$(g status --porcelain)" ]'
relay "$H"
check 'a second start runs the rest' '[ "$(cat "$T/count")" = 3 ] && [ "$(status_of 3)" = shipped ]'
# the switch ends the run of the repo, not only the handoff that was running: the second handoff does not start
new_repo; spec_handoff 1; H2="$R/docs/tasks/c-handoff.md"; cp "$H" "$H2"
printf '%s\n' '. "$EVAL_T/helpers.sh"; commit_on feat/s1 x; set_status 1 shipped; ai-relay --stop . 2>/dev/null' > "$T/session.sh"
ai-relay "$H" "$H2" > "$T/out" 2>&1
check 'two handoffs in one repo: the switch stops the second one too' '[ "$(cat "$T/count")" = 1 ] && [ "$(python3 -I "$bin/_relay.py" field "$H2" 1 status)" = approved ]'
# --stop --now: the session is stopped mid-run, the run ends, nothing of the session is left running
new_repo; spec_handoff 2
cat > "$T/session.sh" <<'SH'
ai-relay --stop . --now 2>/dev/null; sleep 60 & echo $! > "$EVAL_T/child"; wait
SH
t0=$(date +%s); relay "$H"; sec=$(( $(date +%s) - t0 ))
check "--stop --now ended the running session (${sec}s)" '[ "$sec" -lt 30 ] && [ "$(cat "$T/count")" = 1 ] && ! kill -0 "$(cat "$T/child")" 2>/dev/null'
check '--stop --now: the log says stopped' 'grep -q "stopped	--stop --now" "$STATE/relay.log" || grep -q "stopped.*--stop --now" "$STATE/relay.log"'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; }
exit "$fail"
