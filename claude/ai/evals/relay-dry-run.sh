#!/usr/bin/env bash
# Check (0.23.0, Done 1 of SPEC-ai-relay): `ai-relay --dry-run` prints the claude -p command for the first spec: on a spec handoff with
# `unattended`, on a job handoff with `unattended job` and the --disallowed-tools list; both with model, effort, permission and budget.
# A dry run starts nothing: no session, no integration branch, no state moved. No model call. Run: bash claude/ai/evals/relay-dry-run.sh
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
new_repo; spec_handoff 2; relay --dry-run "$H"; line="$(grep 'dry run, section 1' "$T/out")"
check 'spec: the command for section 1' 'grep -q "claude -p '"'"'/ai:loop docs/tasks/b-handoff.md unattended'"'"' --model opus --effort high --permission-mode auto --max-turns 400 --max-budget-usd 40 --output-format json" <<<"$line"'
check 'spec: no deny list (the lock is off in spec mode)' '! grep -q -- "--disallowed-tools" <<<"$line"'
J="$R/docs/tasks/j-handoff.md"; printf 'Mode: job\nVerify: pnpm verify\n\n## 1. one\n- Branch: `feat/one`\nStatus: approved\n' > "$J"
AI_RELAY_MODEL=sonnet AI_RELAY_EFFORT=medium AI_RELAY_BUDGET=12 relay --dry-run "$J"; line="$(grep 'dry run, section 1' "$T/out")"
check 'job: unattended job, and the settings from AI_RELAY_*' 'grep -q "claude -p '"'"'/ai:loop docs/tasks/j-handoff.md unattended job'"'"' --model sonnet --effort medium --permission-mode auto --max-turns 400 --max-budget-usd 12" <<<"$line"'
check 'job: the deny list' 'grep -q -- "--disallowed-tools '"'"'Bash(git push:\*)'"'"' '"'"'Bash(supabase link:\*)'"'"' '"'"'Bash(supabase db push:\*)'"'"' '"'"'Bash(wrangler deploy:\*)'"'"' '"'"'Bash(eas:\*)'"'"' mcp__supabase mcp__expo mcp__claude_ai_GitHub_hub --output-format json" <<<"$line"'
check 'dry run started nothing' '[ ! -f "$T/count" ] && ! g rev-parse -q --verify relay/j >/dev/null && grep -q "would create relay/j from main" "$T/out"'
check 'dry run left state alone: no state file, lock folder, gh folder or exclude line' '[ ! -f "$STATE/relay/repo.state" ] && [ ! -e "$STATE/relay/lock-repo" ] && [ ! -e "$STATE/relay/gh-empty" ] && ! grep -q relay-stop "$R/.git/info/exclude"'
# a job dry run never writes the handoff (verifier round 1): a Spec: none section, a dependent of a blocked one, a crash left a merge
printf 'Mode: job\nVerify: true\nOn open findings: continue\n\n## 1. a\n- Branch: `feat/a`\nStatus: blocked\nBlocked: x\n\n## 2. b\n- Spec: none\n- Branch: `feat/b`\nStatus: approved\n' > "$J"
g branch relay/j main; cp "$J" "$T/before"; relay --dry-run "$J"
check 'job dry run: Spec: none and a blocked dependency leave the handoff as it was' 'cmp -s "$J" "$T/before"'
printf 'Mode: job\nVerify: true\n\n## 1. a\n- Branch: `feat/a`\nStatus: building\n' > "$J"
g switch -qc feat/a; echo x > "$R/x"; g add x; g commit -qm x; c="$(g rev-parse HEAD)"; g switch -q relay/j; g merge -q --no-ff -m "relay: merge section 1" feat/a; m="$(g rev-parse HEAD)"; g switch -q main
printf 'Merge-ready: %s\n' "$c" >> "$J"; mkdir -p "$STATE/relay"; python3 -I "$bin/_relay.py" state "$STATE/relay/repo.state" set "pending:docs/tasks/j-handoff.md=1,$m"
cp "$J" "$T/before"; relay --dry-run "$J"
check 'job dry run after a crash: reports the merge it would record, writes nothing' 'cmp -s "$J" "$T/before" && grep -q "a real start records Merged: $m" "$T/out"'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; }
exit "$fail"
