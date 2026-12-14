# Codex review tiers for codex-review (0.23.8). codex-review reads this file itself, so the tiers apply in any shell: a bash script,
# a Rex pane, launchd, a relay session. Before 0.23.8 they lived only in aliases.zsh, and a relay started from bash reviewed on the
# config.toml model (gpt-6-astra on 14 Dec). Each line keeps a value already set, so an export in ~/.zshrc.local or a run's env wins;
# set one to "" to leave that tier unset. aliases.zsh sources this file too.
#
# Codex review tiers (read by codex-review, so also by the commit hook, /ai:loop and /ai:ship). Plus quota is the scarce budget.
# Ids from OpenAI's model list (22 Sep 2026: GPT-6 Sol and Luna on Plus, half the price of the 5.6 pair). Needs a Codex CLI that lists them
# under /model — update Codex first. Astra is left out: OpenAI puts Sol at Astra-level reliability; set the risky tier to gpt-6-astra if you disagree.
# 0.16.0 (17 Oct 2026, Codex rollouts 10–17 Oct): per review, Sol xhigh took ~1.9 % of the week, Sol medium ~1.1 %, Astra low ~1.2 %, Luna max
# ~0.15 %. Luna max reviews were not SHIP about as often as Sol (75 % vs 77 %), with fewer BLOCKs (4 % vs 11 %). Sol stays for focus reviews only.
export CODEX_REVIEW_MODEL="${CODEX_REVIEW_MODEL-gpt-6-luna}"         # ordinary diff reviews, rechecks (/ai:loop Stage 5, /ai:ship); was gpt-6.1-sol medium
export CODEX_REVIEW_EFFORT="${CODEX_REVIEW_EFFORT-max}"
export CODEX_REVIEW_MODEL_RISKY="${CODEX_REVIEW_MODEL_RISKY-gpt-6.2-sol}"  # a full diff review with a focus (auth, money, data, migrations); rechecks stay on Luna
export CODEX_REVIEW_EFFORT_RISKY="${CODEX_REVIEW_EFFORT_RISKY-medium}"      # was xhigh: 113 runs used ~60 % of the 10–17 Oct week
export CODEX_REVIEW_MODEL_COMMIT="${CODEX_REVIEW_MODEL_COMMIT-gpt-6-luna}"  # the pre-commit hook: small diffs, many calls. Unset both to review commits on Sol.
export CODEX_REVIEW_EFFORT_COMMIT="${CODEX_REVIEW_EFFORT_COMMIT-high}"       # max is Luna's best mode but slower; the hook has 540 s
export CODEX_REVIEW_EFFORT_CHEAP="${CODEX_REVIEW_EFFORT_CHEAP-max}"         # the weekly-budget downgrade tier (Luna): loop reviews have 35 min, so use Luna's best mode (0.5.3; was high)
# Spec reviews: Luna max since 0.16.0 (the Astra-low trial of 7–17 Oct cost ~1.2 % of the week per review, Luna max ~0.24 %).
export CODEX_REVIEW_MODEL_SPEC="${CODEX_REVIEW_MODEL_SPEC-gpt-6-luna}"
export CODEX_REVIEW_EFFORT_SPEC="${CODEX_REVIEW_EFFORT_SPEC-max}"
# Boost (0.21.0, 20 Oct 2026). OpenAI's 28-day pledge (from 4 Oct: an improvement or a full Codex reset each day, until about 1 Nov) resets the
# window every few days. 13–20 Oct: three windows ended early, at 82 %, 91 % and 35 % (the last two under these Luna tiers, ~17 points a day).
# The 0.15 tiers spent ~40 points a day, about one window per reset. So until CODEX_BOOST_UNTIL, full diff and spec reviews use them again.
# Rechecks and the commit hook stay on Luna. The 90 % downgrade still applies. Past the date, or with CODEX_BOOST_UNTIL unset, the tiers above apply.
# 2 Nov 2026: extended to the end of November (set to 1 Dec, the check is "before that day"). The owner still has Codex resets left.
# 30 Nov 2026: extended to the end of December. Two full resets (weekly + 5-hour) remain. They expire on 12 Dec 20:22 and 26 Dec 04:58 UTC.
export CODEX_BOOST_UNTIL="${CODEX_BOOST_UNTIL-2027-01-01}"
export CODEX_REVIEW_MODEL_BOOST="${CODEX_REVIEW_MODEL_BOOST-gpt-6.2-sol}"        # ordinary diff review, ~1.1–1.7 % of the week per run (Luna max ~0.15–0.3 %) · 6.2 Sol trial 10–17 Dec 2026 (hub backlog), was gpt-6.1-sol
export CODEX_REVIEW_EFFORT_BOOST="${CODEX_REVIEW_EFFORT_BOOST-medium}"
export CODEX_REVIEW_MODEL_RISKY_BOOST="${CODEX_REVIEW_MODEL_RISKY_BOOST-gpt-6.2-sol}"  # diff review with a focus. high sits between medium and xhigh (~1.9 % per run)
export CODEX_REVIEW_EFFORT_RISKY_BOOST="${CODEX_REVIEW_EFFORT_RISKY_BOOST-high}"
export CODEX_REVIEW_MODEL_SPEC_BOOST="${CODEX_REVIEW_MODEL_SPEC_BOOST-gpt-6.2-sol}"  # spec review, like the other boost tiers (0.23.8). Was gpt-6-astra low: 3-4 % of the week per run on 13 Dec, not the ~1.2 % of Oct
export CODEX_REVIEW_EFFORT_SPEC_BOOST="${CODEX_REVIEW_EFFORT_SPEC_BOOST-medium}"
export CODEX_REVIEW_MODEL_COMMIT_BOOST="${CODEX_REVIEW_MODEL_COMMIT_BOOST-gpt-6.2-sol}"  # trial 10 Nov 2026: the commit hook on the boost too. Unset both to go back to Luna.
export CODEX_REVIEW_EFFORT_COMMIT_BOOST="${CODEX_REVIEW_EFFORT_COMMIT_BOOST-medium}"     # Sol medium took 228-457 s on full diffs; the hook lane stops at 400 s, commit diffs are smaller
# Weekly budget (plugin 0.5.1, after the 21–24 Sep week: Astra/Sol reviews spent a Plus week in 2.5 days, Luna reviews did not move the counter):
# once Codex's last usage snapshot shows the 7-day window at 90 % or more, codex-review runs every review on gpt-6-luna high and says so in its
# REVIEWER line. Tune with CODEX_WEEKLY_DOWNGRADE_AT (0 = off), CODEX_REVIEW_MODEL_CHEAP, CODEX_REVIEW_EFFORT_CHEAP. The commit hook keeps the
# _COMMIT model even when jev-triage says ADVERSARIAL (CODEX_REVIEW_MODEL_COMMIT_RISKY overrides). `ai-limits` shows the week, `ai-limits log` the calls.
