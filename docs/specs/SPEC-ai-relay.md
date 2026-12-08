# SPEC: ai-relay (ai-night renamed, with the izysend runner's features)

Status: draft, waits for the owner's approval (8 Dec 2026)
Plugin version: ai 0.23.0
Branch: `claude/ai-relay` from `main` (dotfiles)

## 1. Why

`ai-night` builds the specs of an `/ai:loop` handoff with one fresh `claude -p` session per spec. It ran on 2 nights only (26 Oct and 11 Nov 2026).

The izysend runner (`~/devs/izysend/run-v1.sh`, `weekly-guard.sh` and `reborn/claude/v1-autonomous-build-prompt.md`) built izysend Plans 1 to 8 from 13 Nov to 7 Dec 2026. It ran for days, across usage limits. It has features that `ai-night` lacks. It also copies the loop's stages into its own prompt, so the two drift apart.

This spec does three things:

1. It renames `ai-night` to `ai-relay`. The tool runs for days, not only at night. Each fresh session passes the work to the next.
2. It adds the four izysend features the owner chose on 8 Dec 2026, each with a setting.
3. It keeps every `/ai:loop` stage in both modes. `/ai:loop … unattended` stays the one source of the stages. No job prompt copies them.

## 2. What the izysend runner proved (from `v1-run-logs/runner.log`)

- The limit wait worked. It waited and resumed 15 times from 24 Nov to 7 Dec.
- The weekly guard paused the run on 25 Nov 03:00 (24% of the week left, floor 25%). It **did not restart** the run after the reset on 29 Nov. The log has no "restarting" line. The owner started it again on 1 Dec.
- On 1 Dec 11:10 the runner stopped at once on a **stale STOP file**. The guard used the same STOP file to pause, and nobody removed it.
- Lesson: a pause must be part of the runner itself and survive a restart of the runner. The owner's stop switch must not double as the pause.

## 3. Two modes

### 3.1 Spec mode (today's `ai-night`)

`ai-relay docs/tasks/<batch>-handoff.md [more…]`

Each spec builds on its own branch from its base. Nothing merges. This is today's behaviour, plus the features in section 4.

### 3.2 Job mode (new, from izysend)

`ai-relay docs/tasks/<job>-handoff.md` where the handoff starts with a `Mode: job` header.

A job is a handoff whose specs depend on each other. Each spec builds on a branch from the **integration branch**. After its gate passes (section 5.3), the session merges it into the integration branch with `git merge --no-ff`. The next spec then builds on it. The integration branch never merges into `main` and is never pushed. The owner reviews it and merges it.

Header lines of a job handoff (each one optional except `Mode`):

| Line | Meaning | Default |
| --- | --- | --- |
| `Mode: job` | turns on job mode | spec mode |
| `Integration: <branch>` | the branch specs merge into, created from `Base` if missing | `relay/<job>` |
| `Base: <branch>` | where the integration branch starts | `main` |
| `Stop after: <n>` | the last section to build, then the final report | the last section |
| `Plan specs: unattended` | a section with `Spec: none` gets its spec written by the session (section 5.4) | off: a section with no spec is `blocked` |
| `Decide: <path>` | the rules a session uses for an undecided point, like izysend's section 4 table | none: an undecided point blocks the spec |
| `Lock: push, hosted` | the lock (section 4.4) | `push, hosted` in job mode, off in spec mode |
| `On open findings: continue` | section 4.3 | `stop` |

Each section of a job handoff can add `Depends on: <n>, <n>`. With no such line, a section depends on every section before it.

## 4. The four features

Every setting has an environment variable. A handoff header line wins over the variable for that handoff. `AI_NIGHT_*` names stay readable as fallbacks until 8 Jan 2027.

### 4.1 Limits and stop

- **Any reset.** A Claude limit message pauses the run until its reset, whatever the distance. `AI_RELAY_MAX_WAIT` (seconds) stays as an opt-in cap, default 0 (no cap). Today the cap is 6 h and a later reset stops the run.
- **One parser.** `limit_wait` in `_common.sh` reads a time of day only, so "resets Dec 12, 9am" reads as tomorrow. Replace it with `_limits.py reset`, which already reads dates. Add a test for "resets Dec 12, 9am (Africa/Casablanca)" and "resets 10:50pm (Africa/Casablanca)", the two forms in the izysend logs.
- **Weekly floor.** `AI_RELAY_WEEK_FLOOR=15` (percent of the week left, 0 = off). Before each session, and every 10 minutes while one runs, `ai-relay` reads `claude -p "/usage"` (the izysend guard's parser, moved into `_limits.py week`). Under the floor:
  - It stops the running session (`AI_RELAY_WEEK_KILL=1`, default 1). A stopped session counts as `limit`, never as no progress.
  - It writes `pause-until <epoch>` to its state file (`$STATE_DIR/relay/<repo>.state`) and sleeps until the reset plus 10 minutes.
  - When `ai-relay` starts and finds a future `pause-until`, it says so and waits. So the pause survives a restart of the runner or the Mac.
  - With `--parallel 2`, one reading serves both groups, and both pause.
- **Stop switch.** `touch <repo>/.relay-stop` (or `ai-relay --stop <repo>`) stops the run at the next session boundary. `ai-relay` renames it to `.relay-stop.done` when it stops, so a stale switch never blocks the next start. `.relay-stop*` goes in the repo's ignore list through `.git/info/exclude`. `--stop --now` also ends the running session.

### 4.2 Progress by commits

- A session made progress when a Status line changed **or** a new commit exists: `git rev-list --branches --not <tips before the session>` is not empty. Deleted branches (from `ai-wt-clean`) are not progress.
- A spec may span several sessions. `AI_RELAY_SESSIONS_PER_SPEC=3` caps them, so one spec costs at most 3 × `AI_RELAY_BUDGET` ($40 each). At the cap the session writes `Status: blocked` with the reason `session cap`.
- `AI_RELAY_IDLE=2`: stop the handoff after 2 sessions in a row with no progress. Today it is 1.
- **Resume state.** The loop writes two lines in the spec's handoff section as it goes, and reads them first in a resumed session:
  - `Stage: 3 | 3b | 4 | 5`
  - `Rounds: <n>` (Stage 5 fix rounds used so far, never reset)
  A resumed session starts from that stage on the existing branch and worktree. It never starts Stage 5 again at round 0.
- **Run notes.** The loop appends one line per finished step to `docs/tasks/<slug>-log.md`: date, stage, result, commit. A resumed session reads it, as izysend's build log.

### 4.3 Log and continue

Today, after round 2 of Stage 5 with an open P0 or P1, the loop writes `Status: blocked` and stops. `ai-relay` then goes on to the next spec. The new setting changes two things:

- `On open findings: continue` (or `AI_RELAY_ON_OPEN=continue`):
  - The verifier (Stage 3b) gets the same two-round cap per spec. A failing verifier test that is still not fixed after round 2 stays as a skipped test (`test.todo`, `it.skip` or the language's equal) with a link to its entry. So the suite stays green.
  - Open findings after the last round go to `docs/tasks/<batch>-open.md`: the finding, its level, the files, the failing test. P0 first.
  - The spec still ends `Status: blocked` with the reason `open findings`. It is never `shipped`, and its receipt is never `accepted` until the owner merges it.
- **Job mode:** a spec that ends blocked is not merged. With `continue`, the job goes on with every later section that does not depend on it (`Depends on:`). A section that depends on it becomes `blocked` with the reason `depends on <n>`. With `stop`, the job writes its final report and stops.
- **No new status word.** The reason goes on a `Blocked: <reason>` line under `Status:`. `statuses()`, `left()` and `_receipts.py` need no change for this.
- **Review slices.** A spec may list review slices:
  ```
  Review slices:
  - server: apps/api packages/db | money, the ledger, who can read each column
  - app: apps/mobile packages/ui | what the app stores and shows
  ```
  Stage 4 then runs one `codex-review diff <base> "<focus> Review only <paths>."` per slice, one after the other. Each slice gets its own two Stage 5 rounds. This is how izysend reviewed Plan 7 (about 20,000 lines), which one review could not finish.

### 4.4 Long jobs and the lock

- Job mode is section 3.2.
- **Final report.** When every section up to `Stop after` is `shipped` (merged into the integration branch) or `blocked`, the last session writes `docs/tasks/<job>-report.md`, under two pages, with izysend's sections: run it, proven, faked or skipped, needs the owner, provisional decisions, blocked specs, next.
- **Lock.** `ai-relay` starts every session of a locked handoff with `--disallowed-tools` built from `AI_RELAY_LOCK_DENY`. Default:
  `Bash(git push:*) Bash(supabase link:*) Bash(supabase db push:*) Bash(wrangler deploy:*) Bash(eas:*) mcp__supabase mcp__expo mcp__claude_ai_GitHub_hub`
  The lock edits no file in the repo. Today's loop rule "never push" stays as well.
- **Receipts in job mode.** A merge into the integration branch is not acceptance. A receipt is `accepted` only when its tip is in the job's `Base` (the owner merged the integration branch), as today.

## 5. Parity with `/ai:loop`

Both modes start every session with `claude -p "/ai:loop <handoff> unattended"`. Job mode adds `job` to the arguments. Every stage rule lives only in `skills/loop/SKILL.md`.

### 5.1 Table

| Loop rule | Spec mode | Job mode |
| --- | --- | --- |
| Stage 1 questions and approval gate | kept: done by the owner before the run | kept, except a `Spec: none` section with `Plan specs: unattended` (section 5.4) |
| Stage 2 spec review, and when it runs | kept: done before the run | kept: and it always runs for a spec the session wrote |
| `ai-wt-clean` before Stage 3 | kept | kept |
| Stage 3 build by the `implementer`, cheap lane | kept | kept |
| Stage 3b verifier, and when it runs | kept | kept |
| Stage 3b failing tests | kept: fixed by the implementer | changed with `continue`: two rounds, then logged (4.3) |
| Stage 4 Codex review, focus and tier rule | kept, plus review slices (4.3) | kept, plus review slices |
| Stage 5, at most two rounds | kept, with `Rounds:` across sessions (4.2) | kept, per slice |
| Exit 75 fallback to the `reviewer` agent, `REVIEWER:` line | kept | kept, but a fallback, `free` or `downgraded` review is not the merge gate (5.3) |
| Review notes in `docs/tasks/review-notes/<branch>.md` | kept | kept |
| `ADVISOR:` lines of the implementer and verifier | kept | kept |
| Main-session advisor | none (`claude -p`) | none (`claude -p`) |
| Patterns and gotchas lines | kept: proposed in the report, added only on the owner's yes | kept, the same way |
| Never merge | kept | changed: local merge into the integration branch only, never `main` |
| Never push or deploy | kept, and the lock when set | kept, and the lock on by default |
| Report and handoff section update | kept | kept, plus the final report (4.4) |
| Archive on merge | kept: when the owner merges | kept: when the owner merges the integration branch |
| `codex-review` through `ai-bg`, subagents in the foreground | kept | kept |

### 5.2 Background subagents

izysend set `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` to 3 h and let the implementer run in the background. `AI_RELAY_BG_WAIT` (milliseconds, default 0) sets that variable for each session. At 0 the unattended rule "subagents in the foreground" stays. Above 0, the loop may run the implementer in the background and wait on it. Default 0 keeps today's behaviour.

### 5.3 Merge gate in job mode

A spec merges into the integration branch only when all of these hold:

- Stage 4 (every slice) ended at SHIP from Codex itself, on its normal or focus tier.
- The full test suite passes on the spec branch.
- The handoff section names the merge commit.

A review by the fallback, a `free` or `downgraded` lane, a timeout or exit 75 is not the gate. The session writes `Blocked: no Codex review` and the job treats the spec as in 4.3.

### 5.4 Unattended planning (opt-in)

Only with `Plan specs: unattended`. For a section with `Spec: none` and a `Scope:` line:

1. The session writes `docs/specs/SPEC-<slug>.md` from the scope, with real names from the code.
2. It answers Stage 1's questions from the `Decide:` file. Each answer goes to `docs/tasks/<job>-open.md` marked provisional.
3. It runs Stage 2 always, folds the P0/P1 findings, commits the spec, and builds it.

Without the opt-in such a section is `blocked` with the reason `needs a spec`.

## 6. Rename

- `bin/ai-night` → `bin/ai-relay`. `bin/ai-night` stays until 8 Jan 2027 as a two-line script: it prints "ai-night is now ai-relay" to stderr and runs `ai-relay` with the same arguments.
- Keep every subcommand: `--smoke`, `--report`, `--receipts [--days N] [--backfill]`, `--audit`, `--parallel`, `--max-specs`, `--dry-run`. Add `--stop`.
- Keep the settings `MODEL`, `EFFORT`, `PERMISSION`, `MAX_TURNS`, `AUTOCOMPACT` and `BUDGET` with their defaults, under `AI_RELAY_*` names.
- State: `$STATE_DIR/night.log` → `relay.log`, `$STATE_DIR/night/` → `relay/`, lock folders `lock-<repo>` move with it. `ai-relay` moves them once, on its first start, if the new names do not exist.
- Receipts: `~/devs/.ai-night/receipts` → `~/devs/.ai-relay/receipts`. Move the 26 Oct and 11 Nov folders once, and leave a symlink `~/devs/.ai-night` → `~/devs/.ai-relay` until 8 Jan 2027.
- Text: update `ai-night` in these dotfiles files: `README.md` (section "Unattended nights" → "Unattended runs"), `aliases.zsh`, `ai/bin/_common.sh`, `_receipts.py`, `ai-bg`, `grunt-run`, `mobile-setup`, `evals/receipts-base.sh`, `skills/loop/SKILL.md`, `skills/test-audit/SKILL.md`. Changelog entries of old versions keep the old name.
- Hub (a separate PR): `lab/prompts/efficiency-pass.md` line 27 and the current rules in `lab/decisions.md` (lines 47 and 59). Old notes, batches and backlog Done items keep the old name.
- izysend: `run-v1.sh` and `weekly-guard.sh` stay as they are. The next izysend plan can run as a job handoff (a follow-up, not part of this spec).

## 7. Out of scope

- An API-key lane when a plan limit stops a run (backlog item).
- Running on the home server (backlog item).
- A Rex window per run. `ai-relay` runs where it is started.

## 8. Done means

1. `ai-relay --dry-run` on a spec handoff and on a job handoff prints the `claude -p` command for the first spec, with `unattended` (and `job`), the model, effort, permission, budget and, for the job, the `--disallowed-tools` list.
2. `ai-night <args>` prints the notice and runs `ai-relay` with the same arguments. `AI_NIGHT_BUDGET=5` still sets the budget when `AI_RELAY_BUDGET` is unset.
3. `_limits.py reset` returns the right epoch for "resets Dec 12, 9am (Africa/Casablanca)", "resets 10:50pm (Africa/Casablanca)" and "usage limit reached|<epoch>". `limit_wait` is gone and nothing calls it.
4. With a fake `claude` on PATH that prints a limit message with a reset 2 days away, `ai-relay` waits (it does not stop) when `AI_RELAY_MAX_WAIT=0`.
5. With a fake `/usage` reading under the floor, `ai-relay` writes `pause-until`, and a second `ai-relay` start on the same repo waits until that time.
6. `.relay-stop` stops the run at the next boundary and is renamed `.relay-stop.done`. A second start runs.
7. With a fake `claude` that commits but changes no Status line, the run counts progress. It stops after `AI_RELAY_SESSIONS_PER_SPEC` sessions with `Blocked: session cap`. A session that only deletes a branch is not progress.
8. The loop skill text has the `Stage:` and `Rounds:` lines, the run-notes log, the `On open findings` rule, review slices, job mode with the merge gate (5.3), and unattended planning (5.4). The parity table in 5.1 holds line by line against the new skill text: the verifier checks each row.
9. Job mode on a throwaway repo with 2 sections, using a fake `claude` that writes `Status: shipped` and a merge commit: section 2's branch starts from the integration branch after section 1's merge, and `main` is unchanged.
10. A receipt from a job run reads `pending`, not `accepted`, until its tip is in `Base`.
11. `ai-relay --receipts --days 60` lists the 26 Oct and 11 Nov runs from the moved folder.
12. `ai-relay --smoke` passes its 3 questions on this Mac.
13. The tests run under `evals/` with the existing receipts eval, and all pass.
