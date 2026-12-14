#!/usr/bin/env bash
# Check (0.23.8): codex-review reads its tiers from claude/ai/codex-tiers.sh itself, so a review started from a shell without
# aliases.zsh (a bash script, a Rex pane, launchd) never falls back to the config.toml model. A value already in the env wins.
# A fake `codex` records its -m argument; the real one never runs. Run: bash claude/ai/evals/codex-tiers.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"
cat > "$FAKE/codex" <<'SH'
#!/usr/bin/env bash
m="-"; o=""; while [ $# -gt 1 ]; do case "$1" in -m) m="$2" ;; -o) o="$2" ;; esac; shift; done
echo "$m" >> "$EVAL_T/models"; printf 'VERDICT: SHIP\n' > "$o"; echo '{"type":"turn.completed"}'
SH
chmod +x "$FAKE/codex"; export EVAL_T="$T" CODEX_PREFLIGHT=0 CODEX_RECHECK=0 REVIEW_NOTES_FILES=0 REVIEW_NO_OPENCODE=1 REVIEW_CALLER=loop
export CODEX_TIERS_FILE="$bin/../codex-tiers.sh"   # the sandbox turns the file off; this check is about it
for v in $(env | grep -o '^CODEX_REVIEW_[A-Z_]*\|^CODEX_BOOST_UNTIL'); do unset "$v"; done   # a shell without aliases.zsh
mkdir -p "$T/repo" && cd "$T/repo" && git init -q -b main && echo a > a.ts && git add -A && git commit -qm init
git switch -qc feat/x && echo a2 >> a.ts && git commit -qam work
CODEX_BOOST_UNTIL=2000-01-01 codex-review diff main > /dev/null 2>&1
check 'no tier in the env: the ordinary tier from codex-tiers.sh (gpt-6-luna), never the config.toml model' '[ "$(tail -1 "$T/models")" = gpt-6-luna ]'
echo a3 >> a.ts && git commit -qam more
CODEX_BOOST_UNTIL=2000-01-01 CODEX_REVIEW_MODEL=my-model codex-review diff main > /dev/null 2>&1
check 'a tier already in the env wins' '[ "$(tail -1 "$T/models")" = my-model ]'
[ "$fail" = 0 ] && echo "PASS"
exit "$fail"
