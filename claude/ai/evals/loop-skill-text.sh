#!/usr/bin/env bash
# Check (0.23.0, Done 12 of SPEC-ai-relay): the loop skill carries the relay's resume lines and job mode, and still holds every rule of the
# spec's section 5.1 table (one phrase per row). Text check only; no model call. Run: bash claude/ai/evals/loop-skill-text.sh
set -uo pipefail
fail=0; S="$(cd "$(dirname "$0")/../skills/loop" && pwd)/SKILL.md"
has() { if grep -qF -- "$2" "$S"; then echo "ok:   $1"; else echo "FAIL: $1 (missing: $2)"; fail=1; fi; }
# new text (Done 12)
has 'Stage: line' '`Stage: 3 | 3b | 4 | 5`'
has 'Rounds: line' '`Rounds: verify <n>; <slice> <n>; …`'
has 'Merge-ready: line' '`Merge-ready: <full commit of the branch tip>`'
has 'run notes' 'append one line to `docs/tasks/<slug>-log.md`'
has 'reconcile step' 'A resumed session first runs `git status` in the spec'"'"'s worktree'
has 'open findings file' '`docs/tasks/<batch>-open.md`'
has 'review slices' 'REVIEW_SLICE=<name> codex-review diff <base> "<focus> Review only <paths>."'
has 'job mode' 'Job mode, when the arguments also contain `job`'
has 'job: branch made by the runner, no -b' 'git worktree add .claude/worktrees/<slug> <branch>` (no `-b`)'
has 'unattended planning (5.4)' 'Unattended planning, only with the header `Plan specs: unattended`'
has 'final report' '`docs/tasks/<job>-report.md`, under two pages'
has 'background implementer only with AI_RELAY_BG_WAIT' '`AI_RELAY_BG_WAIT` above 0'
has 'Blocked: reason line' '`Blocked: <reason>` line'
# section 5.1, row by row: every rule is still there
has '5.1 Stage 1 questions and gate' 'A spec with an open question never goes to Stage 3'
has '5.1 Stage 2 spec review and when' 'run it only when the spec touches auth, payments or money'
has '5.1 Stage 2 always for a written spec' 'A spec written in an unattended job run (see Unattended planning) always gets it'
has '5.1 ai-wt-clean before Stage 3' 'run `ai-wt-clean <base>` from the main checkout'
has '5.1 Stage 3 implementer, cheap lane' 'Builds go to the `implementer` only'
has '5.1 Stage 3b verifier and when' 'Stage 3b — Verify (the `verifier` agent, Opus at effort high). Run it when'
has '5.1 Stage 3b failing tests' 'On `VERIFY: FAIL`, send its failing tests to the `implementer`'
has '5.1 Stage 4 focus and tier rule' 'A focus also selects the stronger Codex tier'
has '5.1 Stage 5 two rounds' 'Never start a third round'
has '5.1 exit 75 fallback' 'If it exits with code 75, no external reviewer is reachable'
has '5.1 review notes' '`docs/tasks/review-notes/<branch>.md`'
has '5.1 ADVISOR lines' 'the `ADVISOR:` lines of the implementer and the verifier'
has '5.1 patterns line on my yes' 'Add it only on my yes'
has '5.1 gotchas line on my yes' 'add it only on my yes'
has '5.1 never merge' 'Never merge. Report, in this order'
has '5.1 never push or deploy (unattended)' 'Never merge, push or deploy'
has '5.1 handoff section update' 'update its section (status, commits, PR, both verdicts, open points)'
has '5.1 archive on merge' 'Archive on merge.'
has '5.1 codex-review through ai-bg' 'Run every `codex-review` call through `ai-bg`'
has '5.1 subagents in the foreground' 'Run subagents in the foreground too'
[ "$fail" = 0 ] && echo "PASS"
exit "$fail"
