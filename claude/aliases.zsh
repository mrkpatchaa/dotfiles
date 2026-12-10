# ai-loop — sourced from ~/.zshrc. Launch aliases pair the main model with the subagent default.
export PATH="$HOME/devs/dotfiles/claude/ai/bin:$PATH"   # grunt-run, codex-review, jev-triage, ai-limits usable from your own shell too

# Subagent caps (docs: sub-agents; defaults are 20 concurrent, depth 3). Depth 1 = subagents can't spawn subagents.
# /ai:loop only needs main → implementer / grunt; grunt-run and codex-review are Bash calls, not subagents. Nesting agents? Set depth 2.
_cc_caps='CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS=5 CLAUDE_CODE_MAX_SUBAGENT_SPAWN_DEPTH=1'   # 5 since 0.12.0: /ai:preship sends five checkers at once; the loop runs one agent at a time

# Next-prompt suggestions (grey text after each reply) are a background request that re-reads the whole context from cache.
# Cheap per call per the docs, but it is one extra request per turn on 1M-context sessions. Delete this line if you use Tab to accept them.
export CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false

# Since 22 Sep 2026 the `opus` alias is Opus 5.5 (Fable-level on most tasks, ahead of Fable 5.1 on Anthropic's Terminal-Bench and FrontierCode,
# cheaper than Opus 5). cc-opus is the daily driver; cc-fable is for what cc-opus gets wrong.
#
# Effort (plugin 0.5.3, 24 Sep 2026; code.claude.com/docs/en/model-config): each alias now pins it with --effort, which applies to that
# session only and beats a default you once saved with /effort + Enter, so a launch always starts where the alias says. /effort still
# works mid-session. CLAUDE_CODE_EFFORT_LEVEL is deliberately not exported: it overrides /effort, which would lock the level for the session.
# Opus 5.5 ignores a top-level "effortLevel" in settings.json (its own default is medium).
# cc-opus starts at $CC_OPUS_EFFORT, default medium (4 Nov 2026: back on a smaller Max plan, high spent the window too fast; high since 24 Sep).
# The alias reads it at each launch: `export CC_OPUS_EFFORT=high` in ~/.zshrc.local for every session, `CC_OPUS_EFFORT=high; cc-opus` for this shell.
# Climb effort before you switch models: cc-opus medium → /effort high (medium got it wrong) → /effort xhigh → only then cc-fable.
# (@SKatalystAI's rule of thumb: Opus 5.5 medium ≈ Fable 5.1 high, Opus 5.5 high ≈ Fable 5.1 max.) Since Claude Code v2.1.280 a
# mid-session /effort change keeps the prompt cache (Anthropic's Lydia Hallie), so dropping to medium for a rote stretch and back is free.
# /effort ultracode = xhigh + dynamic workflows: many agents, large spend — only when you mean it.
# Subagents inherit the session's effort unless their definition says otherwise. The ai plugin pins them: implementer opus/medium,
# reviewer opus/high, grunt sonnet/medium (a relay to the OpenCode lane; does the work itself when the lane is off). So an xhigh main session no longer drags the build up with it.
#
# Subagent model (0.7.0, 26 Sep 2026): Sonnet builds took too many implementer ↔ Codex review rounds (snowlan), so the implementer
# is Opus 5.5 at medium. cc-opus and cc-fable no longer set CLAUDE_CODE_SUBAGENT_MODEL_FORCE: with it on, Claude Code ignores every
# agent's `model:` line (grunt's relay ran on the forced model too). Without it the agent files decide; CLAUDE_CODE_SUBAGENT_MODEL=opus
# only fills in for agents that name no model. Built-in Explore keeps its own (Haiku). Rote chunks and small updates: the free /
# OpenCode lane through grunt, or a cc-sonnet session, whose subagents are all forced to Sonnet (was Haiku: not worth the quality loss).
# Subagent effort: only an agent's `effort:` line sets it (no env var for subagents alone; CLAUDE_CODE_EFFORT_LEVEL would override
# main and subagents together and lock /effort). Agents without one inherit the session's level.

# Remote Control (0.14.10): every cc-* session connects to claude.ai/code and the Claude app at start, so it can be driven from the phone.
# The flag sits right after `claude`: it takes an optional session name, and placed last it would swallow a prompt passed to the alias.
# Plain `claude` and `claude -p` (ai-relay) stay off. Mid-session: /remote-control shows the QR code or disconnects.
alias cc-fable="$_cc_caps CLAUDE_CODE_SUBAGENT_MODEL=opus claude --remote-control --model fable --effort high"      # no advisor: a Fable main only accepts a Fable advisor
alias cc-opus="$_cc_caps CLAUDE_CODE_SUBAGENT_MODEL=opus claude --remote-control --model 'opus[1m]' --effort \${CC_OPUS_EFFORT:-medium} --autocompact 400k --advisor fable"  # 1M context (included on Max); quoted because zsh reads [1m] as a glob. --autocompact 400k (28 Oct 2026: back from 250k, for balance over cost; 250k since 20 Oct, 400k since 9 Oct): compact at 400k, not near 967k. /usage on 20 Oct put 71% of usage above 150k context — every call re-reads the whole context — and one replay of a week measured about 29% less weekly usage at 250k than at 400k. /autocompact auto for one session that needs the full window. The compact settings live here only, not in ~/.claude/settings.json (28 Oct), so plain `claude` runs on Claude Code's defaults. Idle compaction (compacts an idle session before the prompt cache expires) uses its built-in 200k minimum; CLAUDE_CODE_IDLE_COMPACT_MIN_TOKENS changes it, "idleCompaction": false turns it off. Fable advisor on by default since 5 Oct 2026, on trial for a few days: Fable reads the session and weighs in before a plan, on a repeated error and before done, while Opus keeps building. Fable has its own limit (two sessions stopped on it, 4 Oct 03:11 UTC): /advisor off mid-session, or remove the flag if the trial ends
# Sonnet drives, Opus is consulted at decision points (before an approach, on a recurring error, before "done").
# Counts toward the Max window; each consult re-reads the whole transcript uncached, so keep these sessions short.
# Mid-session: /advisor off · /advisor opus. Stays off if DISABLE_TELEMETRY (or anything blocking feature flags) is set.
alias cc-sonnet="$_cc_caps CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1 CLAUDE_CODE_SUBAGENT_MODEL=sonnet claude --remote-control --model sonnet --effort high --advisor opus"
alias cc-sonnet-solo="$_cc_caps CLAUDE_CODE_SUBAGENT_MODEL_FORCE=1 CLAUDE_CODE_SUBAGENT_MODEL=sonnet claude --remote-control --model sonnet --effort high"   # the old cc-sonnet, for comparing /usage

# Codex review tiers (read by codex-review, so also by the commit hook, /ai:loop and /ai:ship). Plus quota is the scarce budget.
# Ids from OpenAI's model list (22 Sep 2026: GPT-6 Sol and Luna on Plus, half the price of the 5.6 pair). Needs a Codex CLI that lists them
# under /model — update Codex first. Astra is left out: OpenAI puts Sol at Astra-level reliability; set the risky tier to gpt-6-astra if you disagree.
# 0.16.0 (17 Oct 2026, Codex rollouts 10–17 Oct): per review, Sol xhigh took ~1.9 % of the week, Sol medium ~1.1 %, Astra low ~1.2 %, Luna max
# ~0.15 %. Luna max reviews were not SHIP about as often as Sol (75 % vs 77 %), with fewer BLOCKs (4 % vs 11 %). Sol stays for focus reviews only.
export CODEX_REVIEW_MODEL="gpt-6-luna"         # ordinary diff reviews, rechecks (/ai:loop Stage 5, /ai:ship); was gpt-6.1-sol medium
export CODEX_REVIEW_EFFORT="max"
export CODEX_REVIEW_MODEL_RISKY="gpt-6.2-sol"  # a full diff review with a focus (auth, money, data, migrations); rechecks stay on Luna
export CODEX_REVIEW_EFFORT_RISKY="medium"      # was xhigh: 113 runs used ~60 % of the 10–17 Oct week
export CODEX_REVIEW_MODEL_COMMIT="gpt-6-luna"  # the pre-commit hook: small diffs, many calls. Unset both to review commits on Sol.
export CODEX_REVIEW_EFFORT_COMMIT="high"       # max is Luna's best mode but slower; the hook has 540 s
export CODEX_REVIEW_EFFORT_CHEAP="max"         # the weekly-budget downgrade tier (Luna): loop reviews have 35 min, so use Luna's best mode (0.5.3; was high)
# Spec reviews: Luna max since 0.16.0 (the Astra-low trial of 7–17 Oct cost ~1.2 % of the week per review, Luna max ~0.24 %).
export CODEX_REVIEW_MODEL_SPEC="gpt-6-luna"
export CODEX_REVIEW_EFFORT_SPEC="max"
# Boost (0.21.0, 20 Oct 2026). OpenAI's 28-day pledge (from 4 Oct: an improvement or a full Codex reset each day, until about 1 Nov) resets the
# window every few days. 13–20 Oct: three windows ended early, at 82 %, 91 % and 35 % (the last two under these Luna tiers, ~17 points a day).
# The 0.15 tiers spent ~40 points a day, about one window per reset. So until CODEX_BOOST_UNTIL, full diff and spec reviews use them again.
# Rechecks and the commit hook stay on Luna. The 90 % downgrade still applies. Past the date, or with CODEX_BOOST_UNTIL unset, the tiers above apply.
# 2 Nov 2026: extended to the end of November (set to 1 Dec, the check is "before that day"). The owner still has Codex resets left.
# 30 Nov 2026: extended to the end of December. Two full resets (weekly + 5-hour) remain. They expire on 12 Dec 20:22 and 26 Dec 04:58 UTC.
export CODEX_BOOST_UNTIL="2027-01-01"
export CODEX_REVIEW_MODEL_BOOST="gpt-6.2-sol"        # ordinary diff review, ~1.1–1.7 % of the week per run (Luna max ~0.15–0.3 %) · 6.2 Sol trial 10–17 Dec 2026 (hub backlog), was gpt-6.1-sol
export CODEX_REVIEW_EFFORT_BOOST="medium"
export CODEX_REVIEW_MODEL_RISKY_BOOST="gpt-6.2-sol"  # diff review with a focus. high sits between medium and xhigh (~1.9 % per run)
export CODEX_REVIEW_EFFORT_RISKY_BOOST="high"
export CODEX_REVIEW_MODEL_SPEC_BOOST="gpt-6-astra"   # spec review, ~1.2 % per run ("Astra Light")
export CODEX_REVIEW_EFFORT_SPEC_BOOST="low"
export CODEX_REVIEW_MODEL_COMMIT_BOOST="gpt-6.2-sol"  # trial 10 Nov 2026: the commit hook on the boost too. Unset both to go back to Luna.
export CODEX_REVIEW_EFFORT_COMMIT_BOOST="medium"     # Sol medium took 228-457 s on full diffs; the hook lane stops at 400 s, commit diffs are smaller
# Weekly budget (plugin 0.5.1, after the 21–24 Sep week: Astra/Sol reviews spent a Plus week in 2.5 days, Luna reviews did not move the counter):
# once Codex's last usage snapshot shows the 7-day window at 90 % or more, codex-review runs every review on gpt-6-luna high and says so in its
# REVIEWER line. Tune with CODEX_WEEKLY_DOWNGRADE_AT (0 = off), CODEX_REVIEW_MODEL_CHEAP, CODEX_REVIEW_EFFORT_CHEAP. The commit hook keeps the
# _COMMIT model even when jev-triage says ADVERSARIAL (CODEX_REVIEW_MODEL_COMMIT_RISKY overrides). `ai-limits` shows the week, `ai-limits log` the calls.
# 0.5.2: a stored Codex limit (or a snapshot that would downgrade) older than CODEX_RECHECK_EVERY (1800 s) is re-checked with a one-word Luna turn
# before it is believed — limits get reset, credits get bought. CODEX_RECHECK=0 trusts the stored date instead.

# Free OpenCode models (plugin 0.6.0). When OpenCode Zen runs a model for free, list it in ~/.zshrc.local (untracked, so the lists
# — OPENCODE_FREE_MODELS, GRUNT_MODELS, GRUNT_VARIANT, REVIEW_FALLBACK_MODELS — change without touching this repo): grunt-run tries it before GRUNT_MODELS,
# codex-review asks it before the paid Go fallbacks (after Codex), and the agents send it more than the rote parts while `grunt-run --free-status`
# exits 0. Ids end in -free (opencode.ai/docs/zen; `/models` in the OpenCode TUI). Free periods end without notice: a model that errors is skipped
# for 15 min, then retried. Mind the data terms: most free models may train on what they are sent (Space Bunny Free is zero-retention; the
# Nemotron trials say no confidential data). Per repo opt-out: `git config ai-loop.freelane off`. Reviews only: REVIEW_FREE=0.
# export OPENCODE_FREE_MODELS="opencode-go/space-bunny-free opencode-go/longcat-2.5-preview-free"
# NVIDIA build.nvidia.com (batch 7, 26 Sep 2026): free endpoints for DeepSeek V4.1 Flash, GLM 5.3, GLM 5.3 Flash, Kimi K3 — OpenAI-compatible,
# https://integrate.api.nvidia.com/v1, key in NVIDIA_API_KEY. Free tier = development/testing/evaluation only, per-model rate limits unpublished,
# data terms not checked: treat like the training free models (opt-out repos stay out). To try: add the provider in OpenCode, `opencode models`
# to get the exact ids, then append e.g. the Kimi K3 and GLM 5.3 ids to OPENCODE_FREE_MODELS (is_free matches the id as written).

# Cheap lane off (0.12.0): `ai-lane off` per clone, `ai-lane off --global`, or for one shell `export AI_CHEAP_LANE=off` — grunt does the work
# itself on Sonnet, the implementer's rote chunks run in a headless Sonnet session (0.14.2: GRUNT_CLAUDE_EFFORT=medium; low is
# cheaper for pure renames), codex-review has no OpenCode fallback. `ai-lane` shows what applies.

# Jev triage key: keep it out of every repo. jev-triage reads $TYPESAFE_API_KEY, else this file (chmod 600):
#   mkdir -p ~/.config/typesafe && pbpaste > ~/.config/typesafe/api-key && chmod 600 ~/.config/typesafe/api-key
# Enable per clone: git config ai-loop.jevtriage shadow   (see hook-scripts/review-before-commit.sh) · compare: ai-limits triage
