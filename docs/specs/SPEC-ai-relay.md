# SPEC: ai-relay (ai-night renamed, with the izysend runner's features)

Status: approved (owner, 8 Dec 2026). Revised after the Codex spec review of 8 Dec 2026 (REVISE, 9 P1, 1 P2, 1 P3, section 10).
Plugin version: ai 0.23.0
Branch: `claude/ai-relay` from `main` (dotfiles)

## 1. Why

`ai-night` builds the specs of an `/ai:loop` handoff with one fresh `claude -p` session per spec. It ran on 2 nights only (26 Oct and 11 Nov 2026).

The izysend runner (`~/devs/izysend/run-v1.sh`, `weekly-guard.sh` and `reborn/claude/v1-autonomous-build-prompt.md`) built izysend Plans 1 to 8 from 13 Nov to 7 Dec 2026. It ran for days, across usage limits. It has features that `ai-night` lacks. It also copies the loop's stages into its own prompt, so the two drift apart.

This spec does three things:

1. It renames `ai-night` to `ai-relay`, at once and with no alias (owner, 8 Dec 2026). The tool runs for days, not only at night. Each fresh session passes the work to the next.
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

A job is a handoff whose specs depend on each other. Each spec builds on a branch from the **integration branch**. When the spec passes the merge gate (section 5.3), **the runner** merges it into the integration branch. The next spec then builds on it. The integration branch never merges into `Base` and is never pushed. The owner reviews it and merges it.

Header lines of a job handoff (each one optional except `Mode`):

| Line | Meaning | Default |
| --- | --- | --- |
| `Mode: job` | turns on job mode | spec mode |
| `Integration: <branch>` | the branch specs merge into | `relay/<job>` |
| `Base: <branch>` | where the integration branch starts, and the acceptance base of the receipts | `main` |
| `Verify: <command>` | the full check the runner runs on each merge result, e.g. `pnpm verify` | none: the job refuses to start in job mode without it |
| `Stop after: <n>` | the last section to build, then the final report | the last section |
| `Plan specs: unattended` | a section with `Spec: none` gets its spec written by the session (section 5.4) | off: such a section is `blocked` |
| `Decide: <path>` | the rules a session uses for an undecided point, like izysend's section 4 table | none: an undecided point blocks the spec |
| `Lock: on` / `Lock: off` | the lock (section 4.4) | on in job mode, off in spec mode. A handoff line can only turn it on: `Lock: off` is ignored in job mode and under `AI_RELAY_LOCK=1`, and a lock recorded on stays on (build decision, 8 Dec 2026) |
| `On open findings: continue` | section 4.3 | `stop` |

`Verify:`, `Base:`, `Integration:`, `Mode:`, `On open findings:`, `Plan specs:`, `Stop after:` and `Decide:` are pinned (0.23.1): the first start records them, as the runner reads them, in the runner's state file. A handoff pinned as a job never starts as a spec run. A later start whose handoff differs refuses and names the line, and a session that changes one gets its section blocked. The owner changes them by editing the line and running `ai-relay --repin <handoff>`.

Each section of a job handoff can add `Depends on: <n>, <n>`. With no such line, a section depends on every section before it.

**Integration branch checks**, by the runner before the first session:

- `Integration` must differ from `Base`, and must not be `main`, `master`, `develop`, `production` or any branch that has an upstream. Otherwise the run refuses to start.
- If the branch does not exist, the runner creates it from `Base`.
- If it exists, `Base`'s tip must be its ancestor (`git merge-base --is-ancestor`), and every commit on it that is not on `Base` must be reachable from a section's recorded `Merged:` commit. Otherwise the run refuses to start and names the stray commits.

## 4. The four features

Every setting has an `AI_RELAY_*` environment variable. A handoff header line wins over the variable for that handoff. The `AI_NIGHT_*` names stop working.

### 4.1 Limits and stop

- **Any reset.** A Claude limit message pauses the run until its reset, whatever the distance. `AI_RELAY_MAX_WAIT` (seconds) stays as an opt-in cap, default 0 (no cap). Today the cap is 6 h and a later reset stops the run.
- **One parser.** `limit_wait` in `_common.sh` reads a time of day only, so "resets Dec 12, 9am" reads as tomorrow. Replace it with `_limits.py reset`, which already reads dates. Add the two forms seen in the izysend logs to its tests: "resets Dec 12, 9am (Africa/Casablanca)" and "resets 10:50pm (Africa/Casablanca)".
- **Weekly floor.** `AI_RELAY_WEEK_FLOOR=15` (percent of the week left, 0 = off). Before each session, and every 10 minutes while one runs, `ai-relay` reads `claude -p "/usage"` (the izysend guard's parser, moved into `_limits.py week`). Under the floor:
  - It stops the running session as in section 4.5 (`AI_RELAY_WEEK_KILL=1`, default 1). A stopped session counts as `limit`.
  - It writes `pause_until` to the run's state file and sleeps until the reset plus 10 minutes.
  - When `ai-relay` starts and finds a future `pause_until`, it says so and waits. So the pause survives a restart of the runner or the Mac.
  - With `--parallel 2`, one reading serves both groups, and both pause.
  - When `/usage` cannot be read, the run goes on and logs `week unknown`.
- **Stop switch.** `touch <repo>/.relay-stop` (or `ai-relay --stop <repo>`) stops the run at the next session boundary. `ai-relay` renames it to `.relay-stop.done` when it stops, so a stale switch never blocks the next start. The runner adds `.relay-stop*` to `.git/info/exclude`. `--stop --now` also stops the running session, as in section 4.5.

### 4.2 Progress by commits, and the caps

- A session made progress when a Status line changed **or** a new commit exists: `git rev-list --branches --not <branch tips before the session>` is not empty. Deleted branches (from `ai-wt-clean`) are not progress.
- **The runner owns the counters.** Before it starts a session for a section, it writes `attempts += 1` for that section to the state file. The counters survive a restart of the runner.
- `AI_RELAY_SESSIONS_PER_SPEC=3`: sessions that ended without a limit. `AI_RELAY_MAX_ATTEMPTS=5`: every session, limit-stopped ones included. At either cap **the runner** writes `Status: blocked` and `Blocked: session cap` in the section and goes on. So a spec costs at most `AI_RELAY_MAX_ATTEMPTS` × `AI_RELAY_BUDGET` ($40 by default), whatever the sessions write.
- `AI_RELAY_IDLE=2`: stop the handoff after 2 sessions in a row with no progress. Today it is 1.
- **Resume state.** The loop writes two lines in the spec's handoff section as it goes, and reads them first in a resumed session:
  - `Stage: 3 | 3b | 4 | 5`
  - `Rounds: verify <n>; <slice> <n>; …` (fix rounds used so far, per slice, never reset)
  A resumed session starts from that stage on the existing branch and worktree. It never starts a fix loop again at round 0.
- **Run notes.** The loop appends one line per finished step to `docs/tasks/<slug>-log.md`: date, stage, result, commit. A resumed session reads it, as izysend's build log does.
- **Reconcile first.** A resumed session first runs `git status` in the spec's worktree. It commits work that belongs to the current stage, or stashes it with a named stash, and logs which in the run notes.

### 4.3 Log and continue

Today, after round 2 of Stage 5 with an open P0 or P1, the loop writes `Status: blocked` and stops, and `ai-night` goes on to the next spec.

- **Open findings file.** Every finding still open after the last round goes to `docs/tasks/<batch>-open.md`, one entry per finding: section number, source (`verifier` or `review:<slice>`), level, files, the failing test, and `open`. P0 first. An entry becomes `resolved <commit>` only when a later round or the owner fixes it.
- **Verifier findings stay findings.** A verifier failure still unfixed after its two rounds is an open entry, whatever Stage 4 says later. Its failing test stays in the branch as a failing test (Codex P3: a blocked branch never merges, so there is no reason to skip the test).
- **A section with an open entry is never `shipped` or merged.** The runner checks the open findings file before any merge (section 5.3). The section ends `Status: blocked`, `Blocked: open findings`. Its receipt is never `accepted` until the owner merges it.
- `On open findings: stop` (default): the handoff stops at the first such section, as today in job mode. In spec mode, `stop` and `continue` both go on to the next spec, as today.
- `On open findings: continue` in job mode: **the runner** marks every section that depends on a blocked one `Status: blocked`, `Blocked: depends on <n>`, and goes on with the sections that do not.
- **No new status word.** The reason goes on a `Blocked: <reason>` line under `Status:`. `statuses()` and `left()` need no change.

**Review slices.** A spec may list review slices:

```
Review slices:
- server: apps/api packages/db | money, the ledger, who can read each column
- app: apps/mobile packages/ui | what the app stores and shows
```

- Stage 4 runs one `REVIEW_SLICE=<name> codex-review diff <base> "<focus> Review only <paths>."` per slice, one after the other. Each slice gets its own two Stage 5 rounds.
- `codex-review` keys its stamp, its saved review and its round counter by branch **and** slice (`REVIEW_SLICE`, empty = today's single stamp). So a recheck of the server slice compares with the server review, never the app one.
- **Final tree.** A slice's SHIP counts only for the tree it reviewed. If a later fix changes a file inside a slice's paths, that slice needs a recheck on the final tree. The recheck uses that slice's rounds. With none left, the section is blocked with `Blocked: open findings`.
- `codex-review` adds the slice, the reviewed tree and the lane tier to its `reviews.log` line, so the runner can check the gate without trusting the session's words.

This is how izysend reviewed Plan 7 (about 20,000 lines), which one review could not finish.

### 4.4 Long jobs and the lock

- Job mode is section 3.2.
- **Final report, by the runner.** When no section up to `Stop after` is `approved` or `building`, the runner starts one last session: `/ai:loop <handoff> unattended job report`. It writes `docs/tasks/<job>-report.md`, under two pages, with izysend's sections: run it, proven, faked or skipped, needs the owner, provisional decisions, blocked specs, next. It runs even when every section is blocked. If that session fails, the runner writes a short report itself from the handoff's Status and Blocked lines. The report session gets the same checks as a build session: the lock's remote check around it, and the integration branch at the runner's recorded tip after it. A hit is added at the end of the report, and the run ends with a failure (review round 3).
- **The lock guards against mistakes by the agent, not against an attacker.** It has three layers, all set by the runner for the session and everything it starts:
  1. **Tools:** `--disallowed-tools` from `AI_RELAY_LOCK_DENY`. Default: `Bash(git push:*) Bash(supabase link:*) Bash(supabase db push:*) Bash(wrangler deploy:*) Bash(eas:*) mcp__supabase mcp__expo mcp__claude_ai_GitHub_hub`.
  2. **Git, for every child process:** `GIT_CONFIG_COUNT`/`GIT_CONFIG_KEY_n`/`GIT_CONFIG_VALUE_n` set `url.relay-locked://.pushInsteadOf` for `git@github.com:`, `ssh://` and `https://`. Any `git push`, from a script, a subagent or `grunt-run`, then fails. Fetch still works. No repo file changes.
  3. **Credentials:** the session starts with `AI_RELAY_LOCK_UNSET` removed from its environment (default `GH_TOKEN GITHUB_TOKEN CLOUDFLARE_API_TOKEN SUPABASE_ACCESS_TOKEN EXPO_TOKEN`), and with `GH_CONFIG_DIR` set to an empty folder, so `gh` is signed out.
  - **What it does not cover:** a tool whose login lives in the keychain or in its own config file (Supabase CLI, `wrangler` OAuth, `eas`), when it is called through a wrapper script such as `npm run deploy`. The handoff lists these in its report. Name them in the README.
  - `ai-relay --smoke` gets a 4th question: does a subagent of a `claude -p` session started with `--disallowed-tools` also get the deny list?
- **Receipts in job mode.** Each receipt stores `accept_base` (the job's `Base`) apart from `build_base` (the integration branch). A receipt is `accepted` only when its tip is in `accept_base`. A job receipt stays `pending` while its integration branch exists, and turns `rejected` only when that branch is deleted without a merge into `Base`, or after 30 days (`AI_RELAY_JOB_PENDING_DAYS`). Spec-mode receipts keep today's 7-day rule.

### 4.5 Stopping a session cleanly

This applies to the weekly floor and to `--stop --now`.

- The runner starts each session in its own process group, and exports `AI_RELAY_RUN=<run id>`.
- `ai-bg start` records `AI_RELAY_RUN` with each job it starts. `ai-bg stop --run <id>` (new) stops those jobs and their process groups. A job counts while its process group lives, also when its first process has exited. `ai-bg start` refuses a name whose old job's group still lives, so its tracking files are never replaced while its processes run.
- To stop a session, the runner sends `TERM` to the group and runs `ai-bg stop --run <id>`. After 30 seconds it sends `KILL`. It waits until no process of the group or of those jobs is left, and only then releases the lock. After every session that ends on its own, with or without the lock, the runner stops what is left of its group and of its run's `ai-bg` jobs the same way, so nothing of one session runs beside the next (review round 3; a resumed session starts its review again).
- The next session reconciles the worktree first (section 4.2).

### 4.6 Locks and state

- The repo lock is a folder `lock-<repo>` with a file `pid` (the runner's PID and start time).
- When the lock exists, the runner reads `pid`. If that process is gone, or its start time differs, the lock is stale: the runner logs it, removes it and takes it. Otherwise the start refuses, as today.
- The runner replaces a stale lock under a short mutex folder `lock-<repo>.take` and reads `pid` again there, so two starters on one stale lock never both run. A mutex left by a starter that died makes the next start refuse and name the folder to delete (fail closed). A runner removes only a lock whose `pid` holds its own PID and start time.
- The lock folder also holds the run id and the process group of the running session or Verify. A runner that takes over a stale lock stops that group (unless the machine restarted since) and that run's `ai-bg` jobs before its first session. The stale lock's records move to `lock-<repo>.orphans/` and stay there until that cleanup worked, so a takeover stopped by a signal leaves them for the next start. Every start retries them and refuses to run while one of their groups still lives. The launcher of a session or of Verify writes its own group record into the lock, reads it back, and only then runs the command, so a runner killed at any moment leaves the group of whatever runs on record. The runner waits for that record (10 seconds at most) and stops the session or Verify and the run when it does not appear. When the runner cannot write its pid, its run id or a process-group record into the lock, it does not start, or it stops the session and the run (fail closed).
- The state file `$STATE_DIR/relay/<repo>.state` holds `pause_until`, the per-section counters and the run id. The runner writes it to a temporary file and renames it, so a crash never leaves half a file.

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
| Stage 3b failing tests | kept, plus the two-round cap and the open findings file (4.3) | the same |
| Stage 4 Codex review, focus and tier rule | kept, plus review slices (4.3) | kept, plus review slices |
| Stage 5, at most two rounds | kept, per slice, with `Rounds:` across sessions (4.2) | the same |
| Exit 75 fallback to the `reviewer` agent, `REVIEWER:` line | kept | kept, but a fallback, `free` or `downgraded` review is not the merge gate (5.3) |
| Review notes in `docs/tasks/review-notes/<branch>.md` | kept | kept |
| `ADVISOR:` lines of the implementer and verifier | kept | kept |
| Main-session advisor | none (`claude -p`) | none (`claude -p`) |
| Patterns and gotchas lines | kept: proposed in the report, added only on the owner's yes | kept, the same way |
| Never merge | kept | changed: the runner merges into the integration branch only (5.3) |
| Never push or deploy | kept, and the lock when set | kept, and the lock on by default |
| Report and handoff section update | kept | kept, plus the final report (4.4) |
| Archive on merge | kept: when the owner merges | kept: when the owner merges the integration branch |
| `codex-review` through `ai-bg`, subagents in the foreground | kept | kept |

### 5.2 Background subagents

izysend set `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` to 3 h and let the implementer run in the background. `AI_RELAY_BG_WAIT` (milliseconds, default 0) sets that variable for each session. At 0 the unattended rule "subagents in the foreground" stays. Above 0, the loop may run the implementer in the background and wait on it. Default 0 keeps today's behaviour.

### 5.3 Merge gate in job mode (the runner's)

The session does not merge. When it believes a spec is done, it writes `Merge-ready: <commit>` in the section and ends. The runner then checks, in this order, and merges only if all hold:

1. `<commit>` is the tip of the section's branch, and the integration branch's tip is its ancestor or can merge with it.
2. For each review slice (or the one review when the spec has none), `reviews.log` has a Codex answer with verdict SHIP, on the normal, focus or boost tier (not `free`, `fallback` or `downgraded`; boost is a stronger Codex review, accepted at build time, 8 Dec 2026), for this repo, this slice and a reviewed tree equal to `<commit>`'s tree. The review's base (reviews.log column 16) is the integration branch. With slices, every path the section changes, `docs/tasks/` left out, lies inside some slice.
3. The open findings file has no `open` entry for the section.
4. In a temporary worktree of the integration branch, `git merge --no-ff --no-commit <commit>` has no conflict, and the `Verify:` command passes there. A run that reports zero tests counts as a failure.

Then the runner commits the merge, moves the integration branch to it, and writes `Merged: <merge commit>` and `Status: shipped` in the section. If any check fails, the runner writes `Status: blocked` and `Blocked: gate <check number>: <reason>`, and leaves the integration branch as it was.

A blocked section is never gated, whatever `Merge-ready:` line it has. When a session gives a blocked section another status, the runner sets it back. Only the owner reopens a section: between runs, they edit its `Status:` line back to `approved` and remove its `Blocked:` line.

In check 4, a line that says no test ran (`[no tests to run]`, `no test files`, `0 tests` and the like) never counts as a line that shows tests ran. Under the lock, `Verify:` gets the session's remote check: a change blocks the section with `Blocked: gate 4: a remote changed during Verify under the lock` and stops the run. A Verify that moves the integration branch blocks the section and stops the run too.

**Crash recovery.** On start, for each section with `Merge-ready:` but no `Merged:`, the runner checks whether `<commit>` is already in the integration branch. If so, it records the merge commit and `Status: shipped`. If not, it runs the gate again. The runner writes a pending record before it moves the integration branch and does not move it when that write fails. It clears the record only after its own merge record and the handoff line are both written. A failed write stops the run and keeps the record, so the next start completes the merge. At start, every merge the runner recorded must still be in the integration branch. A branch reset to an older tip refuses the start.

### 5.4 Unattended planning (opt-in)

Only with `Plan specs: unattended`. For a section with `Spec: none` and a `Scope:` line:

1. The session writes `docs/specs/SPEC-<slug>.md` from the scope, with real names from the code.
2. It answers Stage 1's questions from the `Decide:` file. Each answer goes to `docs/tasks/<job>-open.md` marked provisional.
3. It runs Stage 2 always, folds the P0/P1 findings, commits the spec, and builds it.

Without the opt-in such a section is `blocked` with the reason `needs a spec`.

## 6. Rename

- `bin/ai-night` → `bin/ai-relay`. `ai-night` is removed at once, with no alias (owner, 8 Dec 2026).
- Keep every subcommand: `--smoke`, `--report`, `--receipts [--days N] [--backfill]`, `--audit`, `--parallel`, `--max-specs`, `--dry-run`. Add `--stop`.
- Keep the settings `MODEL`, `EFFORT`, `PERMISSION`, `MAX_TURNS`, `AUTOCOMPACT` and `BUDGET` with their defaults, under `AI_RELAY_*` names.
- State: `$STATE_DIR/night.log` → `relay.log`, `$STATE_DIR/night/` → `relay/`. `ai-relay` moves them once, on its first start, if the new names do not exist. Old lock folders have no `pid` file, so they count as stale (section 4.6).
- Receipts: `~/devs/.ai-night/receipts` → `~/devs/.ai-relay/receipts`. Move the 26 Oct and 11 Nov folders once, then remove `~/devs/.ai-night`.
- Text: update `ai-night` in these dotfiles files: `README.md` (section "Unattended nights" → "Unattended runs"), `aliases.zsh`, `ai/bin/_common.sh`, `_receipts.py`, `ai-bg`, `grunt-run`, `mobile-setup`, `evals/receipts-base.sh`, `skills/loop/SKILL.md`, `skills/test-audit/SKILL.md`. Changelog entries of old versions keep the old name.
- Hub (a separate PR): `lab/prompts/efficiency-pass.md` line 27 and the current rules in `lab/decisions.md` (lines 47 and 59). Old notes, batches and backlog Done items keep the old name.
- izysend: `run-v1.sh` and `weekly-guard.sh` stay as they are. The next izysend plan can run as a job handoff (a follow-up, not part of this spec).

## 7. Out of scope

- An API-key lane when a plan limit stops a run (backlog item).
- Running on the home server (backlog item).
- A Rex window per run. `ai-relay` runs where it is started.
- A lock that also stops an agent that tries to get around it.

## 8. Done means

Every runner item is proven by a test under `evals/` with a fake `claude` on PATH. The fake does only what a session could do: edit files, commit, write handoff lines. It never merges.

1. `ai-relay --dry-run` on a spec handoff and on a job handoff prints the `claude -p` command for the first spec, with `unattended` (and `job`), the model, effort, permission, budget, and for the job the `--disallowed-tools` list.
2. In dotfiles code, skills, `aliases.zsh` and the README outside its changelog, nothing names `ai-night` or `AI_NIGHT_`. `docs/specs/` and old changelog entries are exempt. `command -v ai-night` finds nothing after the plugin reloads.
3. `_limits.py reset` returns the right epoch for "resets Dec 12, 9am (Africa/Casablanca)", "resets 10:50pm (Africa/Casablanca)" and "usage limit reached|<epoch>". `limit_wait` is gone and nothing calls it.
4. A fake limit message with a reset 2 days away makes `ai-relay` wait, not stop, when `AI_RELAY_MAX_WAIT=0`.
5. A fake `/usage` under the floor makes `ai-relay` stop the session, its child process and an `ai-bg` job it started, and write `pause_until`. A runner killed with `KILL` during the pause, then started again, finds its stale lock, removes it, and waits until `pause_until`.
6. `.relay-stop` stops the run at the next boundary and is renamed `.relay-stop.done`. A second start runs.
7. A fake session that commits but changes no Status line counts as progress. After `AI_RELAY_SESSIONS_PER_SPEC` such sessions, the runner writes `Blocked: session cap`. A session that only deletes a branch is not progress. A fake session that never writes anything still stops at `AI_RELAY_MAX_ATTEMPTS`.
8. `codex-review` with `REVIEW_SLICE=server` then `REVIEW_SLICE=app` keeps two stamps. A server `recheck` compares with the server review.
9. Job mode, 3 sections, on a throwaway repo:
   - a section with all gate evidence merges, and section 2's branch starts from the integration branch after that merge. `Base` is unchanged.
   - the gate refuses, each with its own `Blocked: gate <n>` reason: no SHIP in `reviews.log`, a `free` lane SHIP, a SHIP for an older tree, an `open` entry, a failing `Verify:` command, a `Verify:` that runs zero tests.
   - with `continue`, a section that depends on a blocked one is blocked with `depends on`, and an independent one still runs.
   - a runner killed after the merge commit but before the handoff update records `Merged:` on the next start, and does not merge twice.
   - when every section is blocked, the final report is still written.
   - `Integration: main`, and an integration branch with a stray commit, both refuse to start.
10. With the lock on, `git push`, `bash -c 'git push'` and `gh auth status` all fail inside a fake session, and `git fetch` works.
11. A job receipt reads `pending`, not `accepted`, after the local merge, still `pending` at 8 days, and `accepted` once its tip is in `Base`.
12. The loop skill text has the `Stage:`, `Rounds:` and `Merge-ready:` lines, the run notes, the reconcile step, the open findings file, review slices, job mode and unattended planning (5.4). The verifier checks the table in 5.1 row by row against the new skill text.
13. `ai-relay --receipts --days 60` lists the 26 Oct and 11 Nov runs from the moved folder.
14. `ai-relay --smoke` passes its 4 questions on this Mac.
15. Every eval under `evals/` passes.

## 9. Build order

1. `_limits.py` reset tests and `week`, `limit_wait` removed.
2. `codex-review` slices and the richer `reviews.log` line.
3. `ai-bg` run ids and `stop --run`.
4. `ai-relay`: rename, state and locks, limits and stop, progress and caps, the lock.
5. `ai-relay`: job mode, the merge gate, the final report.
6. `_receipts.py`: `accept_base`, job aging.
7. Loop skill text, README, the other renamed files.

## 10. Codex spec review, 8 Dec 2026

Reviewer: codex (gpt-6-astra). Verdict: REVISE. Every finding was folded in:

| Finding | Where it went |
| --- | --- |
| P1 review slices share one stamp | 4.3 (slice-keyed stamps, final-tree rechecks), Done 8 |
| P1 stale locks block the resume | 4.6, Done 5 |
| P1 stopping a session leaves its workers running | 4.5, Done 5 |
| P1 integration branch checks and merge recovery | 3.2, 5.3, Done 9 |
| P1 receipts use the wrong base | 4.4 (`accept_base`, job aging), Done 11 |
| P1 the session cap relies on the session | 4.2 (runner-owned counters, `MAX_ATTEMPTS`), Done 7 |
| P1 verifier failures can lose their status | 4.3 (open entries block the gate), 5.3 check 3 |
| P1 the lock leaves other routes open | 4.4 (three layers, named limits), 7, Done 10 |
| P1 tests bypass the gate, no final report path | 5.3 (runner-owned gate), 4.4 (runner-owned report), Done 9 |
| P2 the rename check contradicts the spec | Done 2 (scoped) |
| P3 skipping failing tests adds bookkeeping | 4.3 (failing tests stay failing on the blocked branch) |
