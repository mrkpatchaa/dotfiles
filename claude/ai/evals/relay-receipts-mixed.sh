#!/usr/bin/env bash
# Verifier check (0.23.0, SPEC-ai-relay 4.4 "Receipts in job mode"): `ai-relay <job handoff> <spec handoff>` of one repo runs both in one
# process. Only the job's receipts store accept_base and build_base. A spec-mode receipt keeps its own base and the 7-day rule, even when a
# job handoff ran before it in the same process. Through the real entry point, with the fake claude; no model call.
# Run: bash claude/ai/evals/relay-receipts-mixed.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
new_repo; spec_handoff 1; J="$R/docs/tasks/j-handoff.md"
printf 'Mode: job\nVerify: true\n\n## 1. done\n- Branch: `feat/j1`\nStatus: shipped\n' > "$J"
cat > "$T/session.sh" <<'SH'
case "$*" in *"job report"*) echo "# report" > docs/tasks/j-report.md; return 0 ;; esac
. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped
SH
ai-relay "$J" "$H" > "$T/out" 2>&1
f="$(grep -l '"handoff": "docs/tasks/b-handoff.md"' "$AI_RELAY_RECEIPTS"/*/*.json 2>/dev/null | head -1)"
[ -n "$f" ] || f="$(ls "$AI_RELAY_RECEIPTS"/*/*.json 2>/dev/null | head -1)"
field() { python3 -I -c 'import json,sys; v=json.load(open(sys.argv[1])).get(sys.argv[2]); print("" if v is None else v)' "$f" "$1" 2>/dev/null; }
check 'the job ran first and the spec handoff built its section' '[ -f "$R/docs/tasks/j-report.md" ] && [ "$(status_of 1)" = shipped ] && [ -n "$f" ]'
check "the spec-mode receipt has no job fields (accept_base [$(field accept_base)], build_base [$(field build_base)], base [$(field base)])" \
  '[ -z "$(field accept_base)" ] && [ -z "$(field build_base)" ] && [ "$(field base)" = main ]'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; ls -R "$AI_RELAY_RECEIPTS" 2>/dev/null | head; }
exit "$fail"
