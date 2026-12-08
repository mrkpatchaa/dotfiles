#!/usr/bin/env bash
# Check (0.23.1): a job's Verify:, Base: and Integration: lines are pinned at its first start. Each case fails on 9d9984b.
#   1 a later start refuses a handoff whose Verify: (or Integration:) line changed, naming the line; `ai-relay --repin` lets it start
#   2 a session that changes the Verify: line gets its section blocked, naming the line, and nothing merges
# Fake claude; no model call. Run: bash claude/ai/evals/relay-pin.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
H="$R/docs/tasks/j-handoff.md"; I=relay/j
job() {  # a one-section job whose session does nothing (no progress: the run stops after one session)
  new_repo; printf 'Mode: job\nVerify: sh ./verify.sh\n\n## 1. s1\n- Branch: `feat/s1`\nDepends on: none\nStatus: approved\n\n' > "$H"
  printf 'echo "Tests  3 passed (3)"\n' > "$R/verify.sh"; g add verify.sh; g commit -qm verify; : > "$T/session.sh"; }
sessions() { cat "$T/calls" 2>/dev/null | grep -c "unattended job --model"; }
hset() { sed -i '' "s|^$1: .*|$1: $2|" "$H"; }

# 1) a changed Verify: line at a later start
job; AI_RELAY_IDLE=1 relay "$H"
check 'fixture: the first start ran one session' '[ "$(sessions)" = 1 ]'
hset Verify 'true'; AI_RELAY_IDLE=1 relay "$H"
check "1) a changed Verify: line refuses the start and names the line ($(sessions) session(s))" '[ "$(sessions)" = 1 ] && grep -q "the handoff'"'"'s Verify: line changed since the job'"'"'s first start" "$T/out"'
ai-relay --repin "$H" > "$T/out" 2>&1; AI_RELAY_IDLE=1 relay "$H"
check "1) after ai-relay --repin the start runs again ($(sessions) sessions)" '[ "$(sessions)" = 2 ] && ! grep -q "job refused" "$T/out"'
printf 'Integration: relay/other\n%s\n' "$(cat "$H")" > "$H"; AI_RELAY_IDLE=1 relay "$H"
check '1) an Integration: line added later refuses the start too' '[ "$(sessions)" = 2 ] && grep -q "Integration: line changed" "$T/out"'

# 2) a session edits the Verify: line and writes Merge-ready
job
cat > "$T/session.sh" <<'SH'
. "$EVAL_T/helpers.sh"; commit_on feat/s1 built relay/j
sed -i '' 's|^Verify: .*|Verify: true|' docs/tasks/j-handoff.md
python3 -I "$BIN/_relay.py" set docs/tasks/j-handoff.md 1 Status=building "Merge-ready=$(git rev-parse feat/s1)"
SH
relay "$H"
check "2) a session that changes the Verify: line has its section blocked, nothing merged ($(status_of 1): $(blocked_of 1 | cut -c1-60))" '[ "$(status_of 1)" = blocked ] && case "$(blocked_of 1)" in "the session changed the handoff'"'"'s Verify: line"*) true ;; *) false ;; esac && ! g rev-parse -q --verify $I^2 > /dev/null'

[ "$fail" = 0 ] && echo "PASS" || { echo "--- last runner output:"; cat "$T/out"; }
exit "$fail"
