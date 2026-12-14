#!/usr/bin/env bash
# Check (0.23.3): a session that ends on its own --max-turns or --max-budget-usd cap is logged `capped`, not `error`, and does not count
# toward the two-errors stop. claude -p ends such a session with exit 1 and subtype error_max_turns or error_max_budget_usd.
# Fake claude; no model call. Run: bash claude/ai/evals/relay-capped.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
new_repo; spec_handoff 1
cat > "$T/session.sh" <<'SH'
. "$EVAL_T/helpers.sh"; n=$(cat "$EVAL_T/count")
case "$n" in
  1) commit_on feat/s1 "step 1"; SUBTYPE=error_max_turns; IS_ERROR=true; RESULT=""; EXIT=1 ;;
  2) commit_on feat/s1 "step 2"; SUBTYPE=error_max_budget_usd; IS_ERROR=true; RESULT=""; EXIT=1 ;;
  *) commit_on feat/s1 done; set_status 1 shipped ;;
esac
SH
relay "$H"
check 'two capped sessions do not stop the run: the third ships the spec' '[ "$(cat "$T/count")" = 3 ] && [ "$(status_of 1)" = shipped ]'
check 'the log says capped with the cap, never error' '[ "$(grep -c "	capped	turns;" "$STATE/relay.log")" = 1 ] && [ "$(grep -c "	capped	budget;" "$STATE/relay.log")" = 1 ] && ! grep -q "	error	" "$STATE/relay.log"'
# a plain failure (exit 1, no cap subtype) is still an error, and two of them still stop the run
new_repo; spec_handoff 1
printf '%s\n' 'IS_ERROR=true; RESULT="boom"; EXIT=1' > "$T/session.sh"
relay "$H"
check 'two plain errors still stop the run' '[ "$(cat "$T/count")" = 2 ] && [ "$(grep -c "	error	" "$STATE/relay.log")" = 2 ] && ! grep -q capped "$STATE/relay.log"'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; echo "--- log:"; cat "$STATE/relay.log"; }
exit "$fail"
