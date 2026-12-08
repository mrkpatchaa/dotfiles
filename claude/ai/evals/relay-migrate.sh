#!/usr/bin/env bash
# Check (0.23.0, Done 13 of SPEC-ai-relay, on temp dirs): the first start of ai-relay moves the old runner's state (night.log, night/)
# and its receipts folder (~/devs/.<old name>/receipts) to relay.log, relay/ and ~/devs/.ai-relay/receipts, once, removes the empty old
# folder, and `--receipts --days 60` lists the moved runs. An old lock folder with no pid file counts as stale. HOME and XDG_STATE_HOME
# are temp dirs here: the owner's real folders are never touched. No model call. Run: bash claude/ai/evals/relay-migrate.sh
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
old="$HOME/devs/.ai-ni""ght"; mkdir -p "$old/receipts/2026-10-26" "$old/receipts/2026-11-11" "$STATE/night/lock-repo"
touch -t 202611110000 "$STATE/night/lock-repo"
for d in 2026-10-26 2026-11-11; do printf '{"date":"%s","repo":"hub","spec":"spec-%s","outcome":"ok","cost_usd":15.6,"tip":null,"status_after":"shipped"}\n' "$d" "$d" > "$old/receipts/$d/hub-010000-1.json"; done
printf '2026-11-11T01:00:00\thub\tdocs/tasks/x-handoff.md\t1\tok\t60s\n' > "$STATE/night.log"
ai-relay --receipts --days 60 > "$T/out" 2>&1
check 'the 26 Oct and 11 Nov runs are listed from the moved folder' 'grep -q "2026-10-26  hub  spec-2026-10-26" "$T/out" && grep -q "2026-11-11  hub  spec-2026-11-11" "$T/out" && grep -q "receipts (60 days): 2 runs" "$T/out"'
check 'the receipts moved and the old folder is gone' '[ -f "$AI_RELAY_RECEIPTS/2026-10-26/hub-010000-1.json" ] && [ ! -e "$old" ]'
check 'night.log and night/ moved to relay.log and relay/' '[ -f "$STATE/relay.log" ] && [ ! -e "$STATE/night.log" ] && [ -d "$STATE/relay/lock-repo" ] && [ ! -e "$STATE/night" ]'
ai-relay --receipts --days 60 > "$T/out2" 2>&1
check 'a second start moves nothing again' '! grep -q "moved" "$T/out2"'
new_repo; mkdir -p "$STATE/relay/lock-repo"; touch -t 202611110000 "$STATE/relay/lock-repo"; spec_handoff 1
printf '. "$EVAL_T/helpers.sh"; commit_on feat/s1 x; set_status 1 shipped\n' > "$T/session.sh"; relay "$H"
check 'an old lock folder with no pid file is taken over as stale' 'grep -q "stale lock with no pid file" "$T/out" && [ "$(status_of 1)" = shipped ]'
[ "$fail" = 0 ] && echo "PASS" || cat "$T/out"
exit "$fail"
