#!/usr/bin/env bash
# Check (0.23.0, Done 9 of SPEC-ai-relay): job mode on throwaway repos. The fake session builds in the section's worktree, runs the real
# codex-review (a fake `codex` or free `opencode` answers) so reviews.log is real, and writes Merge-ready. It never merges: the runner does.
# Covers: a merge, and the next section's branch starting from it with Base unchanged; each gate refusal with its own reason; depends on
# a blocked section with `continue`; a crash between the merge and the handoff update; the final report when every section is blocked;
# Integration: main and a stray commit refused. No model call. Run: bash claude/ai/evals/relay-job.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
H="$R/docs/tasks/j-handoff.md"; I=relay/j
cat > "$FAKE/codex" <<'SH'
#!/usr/bin/env bash
o=""; while [ $# -gt 1 ]; do [ "$1" = -o ] && o="$2"; shift; done; printf 'VERDICT: %s\n- [P3] fine\n' "${FAKE_VERDICT:-SHIP}" > "$o"; echo '{}'
SH
cat > "$FAKE/opencode" <<'SH'
#!/usr/bin/env bash
case "$*" in *--help*) echo "--standalone"; exit 0 ;; esac; printf 'VERDICT: SHIP\n- [P3] free says fine\n'
SH
chmod +x "$FAKE/codex" "$FAKE/opencode"
export CODEX_PREFLIGHT=0 CODEX_RECHECK=0 REVIEW_NOTES_FILES=0 REVIEW_CALLER=loop
cat > "$T/session.sh" <<'SH'
h=docs/tasks/j-handoff.md
case "$*" in *"job report"*) [ -f "$EVAL_T/report-fails" ] && { EXIT=1; IS_ERROR=true; RESULT=crashed; return 0; }; echo "# report" > docs/tasks/j-report.md; return 0 ;; esac
n="$(python3 -I "$BIN/_relay.py" target "$h")"; mode="$(cat "$EVAL_T/mode.$n" 2>/dev/null || echo ok)"; br="feat/s$n"; d=".claude/worktrees/s$n"
git rev-parse "$br" > "$EVAL_T/start.$n"
git worktree add -q "$d" "$br"
( cd "$d"; ln -s /tmp node_modules; echo "s$n" > "s$n.txt"; [ "$mode" = fail ] && touch BREAK; [ "$mode" = zero ] && touch NOTESTS; [ "$mode" = tap ] && touch TAP0; [ "$mode" = silent ] && touch SILENT; git add "s$n.txt"; [ -e BREAK ] && git add BREAK; [ -e NOTESTS ] && git add NOTESTS; [ -e TAP0 ] && git add TAP0; [ -e SILENT ] && git add SILENT; git commit -qm "s$n"
  case "$mode" in
    noreview) ;;
    slices*) mkdir -p api app; echo a > api/a.ts; echo b > app/b.ts; echo c > "app/my file.ts"; git add api app; git commit -qm slices
          REVIEW_SLICE=server codex-review diff relay/j "Review only api." > /dev/null 2>&1; REVIEW_SLICE=app codex-review diff relay/j "Review only app." > /dev/null 2>&1
          echo b2 >> app/b.ts; [ "$mode" = slices-loose ] && { mkdir -p "loose dir"; echo loose > "loose dir/x y.txt"; git add "loose dir"; }; [ "$mode" = slices-rename ] && git mv a.txt app/a.txt; git commit -qam "fix in app"
          REVIEW_SLICE=app codex-review recheck relay/j > /dev/null 2>&1 ;;
    free) printf '%s\nreported\neval\n' "$(( $(date +%s) + 3600 ))" > "$XDG_STATE_HOME/ai-loop/codex.limited"
          OPENCODE_FREE_MODELS=opencode-go/x-free codex-review diff relay/j > /dev/null 2>&1; rm -f "$XDG_STATE_HOME/ai-loop/codex.limited" ;;
    *) codex-review diff relay/j > /dev/null 2>&1 ;;
  esac
  [ "$mode" = older ] && { echo more >> "s$n.txt"; git commit -qam more; } )
[ "$mode" = open ] && printf '| Section | Source | Level | Files | Failing test | State |\n|---|---|---|---|---|---|\n| %s | verifier | P1 | s.txt | t1 | open |\n| 9 | review | P2 | x | - | resolved abc |\n' "$n" > docs/tasks/j-open.md
python3 -I "$BIN/_relay.py" set "$h" "$n" Status=building "Merge-ready=$(git rev-parse "$br")"
SH
job() {  # job <header lines> -- <section specs: n[:depends]>
  local hdr="" s; while [ "$1" != -- ]; do hdr="$hdr$1\n"; shift; done; shift
  new_repo; rm -f "$T"/mode.* "$T"/start.* "$T/report-fails" "$STATE/reviews.log"; cp "$T/job-session" "$T/session.sh"
  printf '#!/bin/sh\nif [ -f BREAK ]; then echo "1 failed"; exit 1; fi\nif [ -f NOTESTS ]; then echo "No test files found"; exit 0; fi\nif [ -f TAP0 ]; then printf "TAP version 13\\n# tests 0\\n# pass 0\\n"; exit 0; fi\nif [ -f SILENT ]; then exit 0; fi\necho "Tests  3 passed (3)"\n' > "$R/verify.sh"
  g add verify.sh; g commit -qm verify
  printf "Mode: job\nVerify: sh ./verify.sh\n${hdr}\n" > "$H"
  for s in "$@"; do n="${s%%:*}"; printf '## %s. s%s\n- Spec: docs/specs/SPEC-s%s.md\n- Branch: `feat/s%s`\n' "$n" "$n" "$n" "$n" >> "$H"
    [ "$s" != "$n" ] && printf 'Depends on: %s\n' "${s#*:}" >> "$H"; printf 'Status: approved\n\n' >> "$H"; done; }
cp "$T/session.sh" "$T/job-session"
merged_of() { python3 -I "$bin/_relay.py" field "$H" "$1" merged; }

# 1) three sections: each merges; section 2's branch starts from the integration branch after merge 1; Base is unchanged
job -- 1 2 3; base0="$(g rev-parse main)"; relay "$H"
check 'job: all three sections shipped with a Merged line' '[ "$(status_of 1)$(status_of 2)$(status_of 3)" = shippedshippedshipped ] && [ -n "$(merged_of 3)" ]'
check 'job: section 2 started from the integration branch after merge 1' '[ -n "$(merged_of 1)" ] && [ "$(cat "$T/start.2")" = "$(merged_of 1)" ]'
check 'job: the integration branch holds the 3 merges; Base is unchanged' '[ "$(g rev-parse $I)" = "$(merged_of 3)" ] && [ "$(g rev-list --merges --count main..$I)" = 3 ] && [ "$(g rev-parse main)" = "$base0" ]'
check 'job: the session got "unattended job" and the deny list (lock on by default)' 'grep -q -- "-p /ai:loop docs/tasks/j-handoff.md unattended job --model" "$T/calls" && grep -q -- "--disallowed-tools" "$T/calls"'
check 'job: its receipts store accept_base main and build_base relay/j' 'grep -l "\"accept_base\": \"main\"" "$AI_RELAY_RECEIPTS"/*/*.json | xargs grep -l "\"build_base\": \"relay/j\"" | grep -q .'
check 'job: the report session wrote the report' '[ -f "$R/docs/tasks/j-report.md" ] && grep -q "report	.*j-report.md" "$STATE/relay.log"'

# 2) each gate refusal names its own check
for m in noreview:"gate 2: no Codex SHIP" free:"gate 2: the SHIP for the review on this tree came from a free review" \
         older:"gate 2: the Codex SHIP for the review is for an older tree" open:"gate 3: 1 open finding(s) for section 1" \
         fail:"gate 4: Verify failed" zero:"gate 4: Verify ran zero tests" tap:"gate 4: Verify ran zero tests" silent:"gate 4: Verify printed nothing"; do
  job -- 1; echo "${m%%:*}" > "$T/mode.1"; relay "$H"
  check "gate refuses ${m%%:*}: $(blocked_of 1 | cut -c1-90)" '[ "$(status_of 1)" = blocked ] && case "$(blocked_of 1)" in "${m#*:}"*) true ;; *) false ;; esac && ! g rev-parse -q --verify $I^2 >/dev/null'
done
check 'a refused gate leaves the integration branch on Base' '[ "$(g rev-parse $I)" = "$(g rev-parse main)" ]'

# review slices: the server SHIP still holds after an app-only fix (its paths are unchanged); a change no slice covers is refused
slice_spec() { mkdir -p "$R/docs/specs"; printf '# s1\n\nReview slices:\n- server: api s1.txt | money\n- app: app | screens\n' > "$R/docs/specs/SPEC-s1.md"; g add docs/specs; g commit -qm spec; }
job -- 1; slice_spec; echo slices > "$T/mode.1"; relay "$H"
check "slices: each slice SHIP on its own paths lets the section merge (a path with a space inside a slice counts as covered) ($(blocked_of 1 | cut -c1-90))" '[ "$(status_of 1)" = shipped ] && [ -n "$(merged_of 1)" ]'
job -- 1; slice_spec; echo slices-loose > "$T/mode.1"; relay "$H"
check "slices: a later change outside every slice is refused, its path (with spaces) named whole ($(blocked_of 1 | cut -c1-70))" 'case "$(blocked_of 1)" in "gate 2: loose dir/x y.txt changed and no review slice covers them") true ;; *) false ;; esac'
job -- 1; slice_spec; echo slices-rename > "$T/mode.1"; relay "$H"
check "slices: a rename out of an uncovered path into a slice is refused, the old path named ($(blocked_of 1 | cut -c1-70))" 'case "$(blocked_of 1)" in "gate 2: a.txt changed and no review slice covers them") true ;; *) false ;; esac'

# 3) continue: 2 depends on the blocked 1 (no Depends line = every section before), 3 does not and still runs
job 'On open findings: continue' -- 1 2 3:none; echo noreview > "$T/mode.1"; relay "$H"
check 'continue: the dependent section is blocked with "depends on 1"' '[ "$(status_of 2)" = blocked ] && [ "$(blocked_of 2)" = "depends on 1" ]'
check 'continue: the independent section still ran and merged' '[ "$(status_of 3)" = shipped ] && [ -n "$(merged_of 3)" ]'
# the default (stop): the job stops at the blocked section
job -- 1 2; echo noreview > "$T/mode.1"; relay "$H"
check 'stop (default): the job stops at the first blocked section' '[ "$(status_of 2)" = approved ] && [ "$(cat "$T/count")" = 2 ]'

# 4) a crash after the merge commit, before the handoff update: the next start records Merged and does not merge twice
job -- 1; AI_RELAY_CRASH_AT=merged relay "$H"
check 'crash: the merge is on the integration branch, the handoff has no Merged line' '[ "$(g rev-list --merges --count main..$I)" = 1 ] && [ -z "$(merged_of 1)" ]'
relay "$H"   # the killed runner's lock is stale: taken over
check 'crash: the next start records Merged and does not merge twice' '[ "$(merged_of 1)" = "$(g rev-parse $I)" ] && [ "$(status_of 1)" = shipped ] && [ "$(g rev-list --merges --count main..$I)" = 1 ] && grep -q "recovered" "$STATE/relay.log"'

# 5) every section blocked, and the report session fails: the runner still writes the report
job -- 1 2; echo noreview > "$T/mode.1"; touch "$T/report-fails"; relay "$H"
check 'all blocked: the report is still written (by the runner)' '[ "$(status_of 1)" = blocked ] && grep -q "written by ai-relay" "$R/docs/tasks/j-report.md" && grep -q "gate 2" "$R/docs/tasks/j-report.md"'

# 6) refused starts
job 'Integration: main' -- 1; relay "$H"; rc=$?
check 'Integration: main refuses to start' '[ "$rc" != 0 ] && grep -q "job refused — Integration: main" "$T/out" && [ ! -f "$T/count" ]'
job -- 1; g branch $I main; g worktree add -q "$T/wt" $I; (cd "$T/wt" && echo stray > stray.txt && git add stray.txt && git commit -qm stray); g worktree remove "$T/wt"
relay "$H"; rc=$?
check 'a stray commit on the integration branch refuses to start and is named' '[ "$rc" != 0 ] && grep -q "commits that no section.s Merged: line reaches: $(g rev-parse $I | cut -c1-12)" "$T/out"'
# only the runner writes Merged: and shipped, also when the session ends on a limit (verifier round 1)
job -- 1; printf '%s\n' 'python3 -I "$BIN/_relay.py" set docs/tasks/j-handoff.md 1 Status=shipped "Merged=$(git rev-parse main)"; RESULT="You have hit your limit · resets 3am (UTC)"; IS_ERROR=true; EXIT=1' > "$T/session.sh"
AI_RELAY_SLEEP=true AI_RELAY_MAX_WAIT=1 relay "$H"
check "a session's own Merged: and shipped lines are undone, even when it ends on a limit (status $(status_of 1))" '[ "$(status_of 1)" = blocked ] && [ -z "$(merged_of 1)" ] && ! grep -q "^Merged:" "$H"'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- last runner output:"; cat "$T/out"; }
exit "$fail"
