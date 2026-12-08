#!/usr/bin/env bash
# Check (0.23.0, Done 8 of SPEC-ai-relay): codex-review keys its stamp by branch and REVIEW_SLICE, so a server recheck compares with the
# server review, never the app one. reviews.log carries the slice, the reviewed tree (docs/tasks left out) and the tier.
# A fake `codex` answers; the real one never runs. Run: bash claude/ai/evals/review-slices.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"
cat > "$FAKE/codex" <<'SH'
#!/usr/bin/env bash
# fake codex exec: writes the prompt to $T/prompts/<n>, answers SHIP with one note naming the slice it was asked for
o=""; while [ $# -gt 1 ]; do [ "$1" = -o ] && o="$2"; shift; done
n=$(ls "$EVAL_T/prompts" 2>/dev/null | wc -l | tr -d ' '); mkdir -p "$EVAL_T/prompts"; printf '%s' "$1" > "$EVAL_T/prompts/$(( n + 1 ))"
printf 'VERDICT: SHIP\n- [P3] note from slice %s\n' "${REVIEW_SLICE:-none}" > "$o"; echo '{"type":"turn.completed"}'
SH
chmod +x "$FAKE/codex"; export EVAL_T="$T" CODEX_PREFLIGHT=0 CODEX_RECHECK=0 REVIEW_NOTES_FILES=0 REVIEW_NO_OPENCODE=1 REVIEW_CALLER=loop
mkdir -p "$T/repo" && cd "$T/repo" && git init -q -b main && mkdir -p api app docs/tasks && echo a > api/a.ts && echo b > app/b.ts && git add -A && git commit -qm init
git switch -qc feat/x && echo a2 >> api/a.ts && echo b2 >> app/b.ts && git commit -qam work
REVIEW_SLICE=server codex-review diff main "money. Review only api." > "$T/r1" 2>/dev/null
REVIEW_SLICE=app codex-review diff main "Review only app." > "$T/r2" 2>/dev/null
stamps=$(ls "$STATE/stamps" | grep -vc '\.review$')
check 'two slices keep two stamps' '[ "$stamps" = 2 ]'
check 'each stamp holds its own review' 'grep -q "slice server" $(grep -l "slice server" "$STATE"/stamps/*.review) && [ "$(grep -l "slice server" "$STATE"/stamps/*.review | wc -l | tr -d " ")" = 1 ]'
echo a3 >> api/a.ts && git commit -qam fix
REVIEW_SLICE=server codex-review recheck main > "$T/r3" 2>/dev/null
p3="$T/prompts/3"
check 'server recheck is a re-review' 'grep -q "^Re-review" "$p3"'
check 'server recheck quotes the server review' 'grep -q "note from slice server" "$p3"'
check 'server recheck never quotes the app review' '! grep -q "slice app" "$p3"'
REVIEW_SLICE=app codex-review recheck main > "$T/r4" 2>/dev/null   # app stamp saw the older tree: a model call, not a stamp
REVIEW_SLICE=server codex-review recheck main > "$T/r5" 2>/dev/null  # nothing changed since the server recheck: the stamp answers
check 'an unchanged slice recheck answers from its stamp' 'head -1 "$T/r5" | grep -q "^REVIEWER: stamp"'
L="$STATE/reviews.log"; tree="$(git rev-parse HEAD^{tree})"
check 'log has 16 columns, the last one the base commit' '[ "$(awk -F"\t" "{print NF}" "$L" | sort -u)" = 16 ] && [ "$(cut -f16 "$L" | sort -u)" = "$(git rev-parse main)" ]'
check 'log names the slices' '[ "$(cut -f11 "$L" | tr "\n" " ")" = "server app server app server " ]'
check 'a focus review logs tier focus, a recheck tier normal, a stamp tier stamp' '[ "$(cut -f13 "$L" | tr "\n" " ")" = "focus focus normal normal stamp " ]'
check 'log names the branch and the common dir' '[ "$(cut -f14 "$L" | sort -u)" = feat/x ] && [ "$(cut -f15 "$L" | sort -u)" = "$T/repo/.git" ]'
mkdir -p docs/tasks && echo note > docs/tasks/x-log.md && git add -A && git commit -qm notes
# _common.sh sets its own EXIT trap, which would replace the sandbox's clean-up: source it in a subshell only
check 'reviewed tree = the commit tree without docs/tasks' '[ "$(sed -n 3p "$L" | cut -f12)" = "$( . "$bin/_common.sh"; tree_minus_tasks HEAD)" ]'
[ "$fail" = 0 ] && echo "PASS"
exit "$fail"
