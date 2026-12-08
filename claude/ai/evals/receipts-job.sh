#!/usr/bin/env bash
# Check (0.23.0, Done 11 of SPEC-ai-relay): a job receipt stores accept_base (the job's Base) apart from build_base (the integration
# branch). It reads pending after the runner's local merge, still pending at 8 days, accepted once its tip is in Base; rejected when
# the integration branch is deleted unmerged, or after 30 days. Spec-mode receipts keep the 7-day rule. No model call.
# Run: bash claude/ai/evals/receipts-job.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"
R="$T/repo"; mkdir -p "$R/docs/tasks" && cd "$R" && git init -q -b main && echo a > a.txt && git add a.txt && git commit -qm init
git branch relay/j; git switch -qc feat/s1 relay/j; echo b > b.txt; git add b.txt; git commit -qm s1; tip="$(git rev-parse HEAD)"
git switch -q relay/j; git merge -q --no-ff -m "relay: merge section 1" feat/s1; git switch -q main
printf 'Mode: job\nVerify: true\n\n## 1. s1\n- Branch: `feat/s1`\nStatus: shipped\n' > docs/tasks/j-handoff.md
printf '{}' > "$T/out.json"
python3 -I "$bin/_receipts.py" write "$T/rc" "$T/out.json" "$R" "$R/docs/tasks/j-handoff.md" 1 ok 60 "approved" "shipped" --accept-base main --build-base relay/j > /dev/null
f="$(ls "$T"/rc/*/*.json)"
v() { python3 -I - "$bin" "$f" "$1" <<'PY'
import datetime as dt, json, sys
sys.path.insert(0, sys.argv[1]); import _receipts as R
r = json.load(open(sys.argv[2])); print(R.verdict(r, dt.date.today() + dt.timedelta(days=int(sys.argv[3]))))
PY
}
field() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2]))' "$f" "$1"; }
check 'the receipt stores accept_base main and build_base relay/j, and the tip' '[ "$(field accept_base)" = main ] && [ "$(field build_base)" = relay/j ] && [ "$(field tip)" = "$tip" ]'
check 'pending after the local merge into the integration branch' '[ "$(v 0)" = pending ]'
check 'still pending at 8 days' '[ "$(v 8)" = pending ]'
check 'rejected after 30 days' '[ "$(v 30)" = rejected ]'
git branch -m relay/j relay/gone
check 'rejected when the integration branch is deleted unmerged' '[ "$(v 1)" = rejected ]'
git branch -m relay/gone relay/j; git merge -q --no-ff -m "merge relay/j" relay/j
check 'accepted once the tip is in Base' '[ "$(v 8)" = accepted ] && [ "$(v 40)" = accepted ]'
# a receipt whose tip was already in the integration branch when the session started (--build-tip) is no work: never accepted
git branch feat/s2 relay/j; printf '\n## 2. s2\n- Branch: `feat/s2`\nStatus: shipped\n' >> docs/tasks/j-handoff.md
python3 -I "$bin/_receipts.py" write "$T/rc2" "$T/out.json" "$R" "$R/docs/tasks/j-handoff.md" 2 ok 60 "shipped approved" "shipped shipped" --accept-base main --build-base relay/j --build-tip "$(git rev-parse relay/j)" > /dev/null
f2="$f"; f="$(ls "$T"/rc2/*/*.json)"
check 'a no-work job receipt stores no_work and reads pending, then rejected at 30 days, even with its tip in Base' '[ "$(field no_work)" = True ] && [ "$(v 0)" = pending ] && [ "$(v 30)" = rejected ]'
f="$f2"; check 'the first receipt (written with no --build-tip) is not marked no_work' '[ "$(field no_work)" = False ]'
check 'the summary names ai-relay' 'grep -q "^# ai-relay receipts" "$(dirname "$f")/SUMMARY.md"'
[ "$fail" = 0 ] && echo "PASS"
exit "$fail"
