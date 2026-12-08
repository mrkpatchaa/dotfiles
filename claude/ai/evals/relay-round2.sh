#!/usr/bin/env bash
# Check (0.23.0, review round 2 of SPEC-ai-relay): job-mode bookkeeping and gate edges.
#   P2-1 a stop between the runner's records and the handoff line: the restart records the merge and goes on (no wedge)
#   P2-2 a deleted integration branch is not recreated when a section was merged into it
#   P2-3 Ctrl-C mid-session after the session wrote `Status: shipped`: the next start undoes it
#   P2-4 an integration branch checked out in a worktree refuses the start
#   P2-5 zero tests: "0 passing" fails, mixed outputs (pnpm -r, go ./...) pass
#   P2-6 Verify has a time limit, and a signal during Verify leaves no gate worktree and no Verify process
#   P2-8 under the lock, a push to a remote's pushurl (or a plain-path url) fails
#   P3-1 the report session cannot ship a section; P3-5 a Merge-ready written before a limit goes to the gate; P3-6 nothing to merge
# Fake claude and codex; no model call. Run: bash claude/ai/evals/relay-round2.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
H="$R/docs/tasks/j-handoff.md"; I=relay/j
cat > "$FAKE/codex" <<'SH'
#!/usr/bin/env bash
o=""; while [ $# -gt 1 ]; do [ "$1" = -o ] && o="$2"; shift; done; printf 'VERDICT: SHIP\n- [P3] fine\n' > "$o"; echo '{}'
SH
chmod +x "$FAKE/codex"
export CODEX_PREFLIGHT=0 CODEX_RECHECK=0 REVIEW_NOTES_FILES=0 REVIEW_CALLER=loop
# the session: build section n with a real codex-review, write Merge-ready; $EVAL_T/mode.<n> changes what it does
cat > "$T/job-session" <<'SH'
h=docs/tasks/j-handoff.md
case "$*" in *"job report"*) [ -f "$EVAL_T/report-ships" ] && python3 -I "$BIN/_relay.py" set "$h" 1 Status=shipped; echo "# report" > docs/tasks/j-report.md; return 0 ;; esac
n="$(python3 -I "$BIN/_relay.py" target "$h")"; mode="$(cat "$EVAL_T/mode.$n" 2>/dev/null || echo ok)"; br="feat/s$n"; d=".claude/worktrees/s$n"
case "$mode" in
  ship-and-wait) python3 -I "$BIN/_relay.py" set "$h" "$n" Status=shipped; echo $$ > "$EVAL_T/s.pid"; sleep 60; return 0 ;;
  idle) return 0 ;;
  nothing) python3 -I "$BIN/_relay.py" set "$h" "$n" Status=building "Merge-ready=$(git rev-parse "$br")"; return 0 ;;
esac
git worktree add -q "$d" "$br"
( cd "$d"; echo "s$n" > "s$n.txt"; [ -f "$EVAL_T/verify-mode" ] && cp "$EVAL_T/verify-mode" VMODE && git add VMODE; git add "s$n.txt"; git commit -qm "s$n"
  codex-review diff relay/j > /dev/null 2>&1 )
python3 -I "$BIN/_relay.py" set "$h" "$n" Status=building "Merge-ready=$(git rev-parse "$br")"
[ "$mode" = limit ] && { RESULT="You have hit your limit · resets 3am (UTC)"; IS_ERROR=true; EXIT=1; }
return 0
SH
job() {  # job <sections>
  local i; new_repo; rm -f "$T"/mode.* "$T/report-ships" "$T/verify-mode" "$STATE/reviews.log"; cp "$T/job-session" "$T/session.sh"
  cat > "$R/verify.sh" <<'SH'
#!/bin/sh
case "$(cat VMODE 2>/dev/null)" in
  mocha0) echo "  0 passing (2ms)" ;;
  pnpm) printf 'packages/a test: No test files found, exiting with code 0\npackages/b test:  Tests  4 passed (4)\n' ;;
  go) printf '?   \texample.com/m/cmd\t[no test files]\nok  \texample.com/m/lib\t0.012s\n' ;;
  slow) sleep 30; echo "Tests  1 passed (1)" ;;
  *) echo "Tests  3 passed (3)" ;;
esac
SH
  g add verify.sh; g commit -qm verify
  printf 'Mode: job\nVerify: sh ./verify.sh\n\n' > "$H"
  for i in $(seq 1 "$1"); do printf '## %s. s%s\n- Branch: `feat/s%s`\nDepends on: none\nStatus: approved\n\n' "$i" "$i" "$i" >> "$H"; done; }
merged_of() { python3 -I "$bin/_relay.py" field "$H" "$1" merged; }
upto() { local i; for i in $(seq 1 "$1"); do eval "$2" && return 0; sleep 1; done; return 1; }

# P2-1: TERM between the runner's state records and the handoff line, then a restart
job 2; AI_RELAY_CRASH_AT=recorded relay "$H"
check 'P2-1 fixture: the run stopped after the merge, before the handoff line' '[ -z "$(merged_of 1)" ] && g rev-parse -q --verify $I^2 >/dev/null'
m1="$(g rev-parse $I)"; relay "$H"
check 'P2-1: the restart records Merged: for section 1 and ships section 2 (no wedge)' '[ "$(merged_of 1)" = "$m1" ] && [ "$(status_of 1)$(status_of 2)" = shippedshipped ] && grep -q "recorded Merged: $m1" "$T/out"'

# P2-2: the integration branch deleted after a merge
g branch -D $I > /dev/null; relay "$H"
check 'P2-2: a deleted integration branch with merged sections is not recreated, and they are named' '! g rev-parse -q --verify $I >/dev/null && grep -q "relay/j is gone but section(s) 1 2 were merged into it" "$T/out"'

# P2-3: Ctrl-C while the session runs, after it wrote Status: shipped
# (a background job of a script starts with SIGINT ignored; perl restores the default, as a terminal's Ctrl-C finds it)
job 1; echo ship-and-wait > "$T/mode.1"; rm -f "$T/s.pid"; perl -e '$SIG{INT}="DEFAULT"; exec @ARGV' ai-relay "$H" > "$T/out" 2>&1 & r=$!
upto 20 '[ -s "$T/s.pid" ]'; kill -INT "$r"; wait "$r"
check 'P2-3 fixture: the session wrote shipped before the Ctrl-C' '[ "$(status_of 1)" = shipped ]'
echo idle > "$T/mode.1"; relay "$H"
check "P2-3: the next start undoes a shipped with no runner merge ($(status_of 1): $(blocked_of 1 | cut -c1-60))" '[ "$(status_of 1)" = blocked ] && case "$(blocked_of 1)" in *"Status: shipped with no runner merge"*) true ;; *) false ;; esac'

# P2-4: the integration branch checked out in a worktree
job 1; g branch $I main; g worktree add -q "$T/wt-integ" $I; relay "$H"
check 'P2-4: an integration branch checked out in a worktree refuses the start' 'grep -q "relay/j is checked out in $T/wt-integ" "$T/out" && [ ! -f "$T/count" ]'
g worktree remove --force "$T/wt-integ"

# P2-5: zero tests and mixed outputs
for v in mocha0:blocked pnpm:shipped go:shipped; do
  job 1; echo "${v%%:*}" > "$T/verify-mode"; relay "$H"
  check "P2-5: Verify output ${v%%:*} → ${v#*:} ($(blocked_of 1 | cut -c1-40))" '[ "$(status_of 1)" = "${v#*:}" ]'
done

# P2-6: the Verify time limit, and a signal during Verify
job 1; echo slow > "$T/verify-mode"; AI_RELAY_VERIFY_TIMEOUT=2 relay "$H"
check "P2-6: a Verify past AI_RELAY_VERIFY_TIMEOUT fails the gate ($(blocked_of 1 | cut -c1-40))" 'case "$(blocked_of 1)" in "gate 4: Verify timed out after 2 s"*) true ;; *) false ;; esac'
job 1; echo slow > "$T/verify-mode"; ai-relay "$H" > "$T/out" 2>&1 & r=$!
upto 30 'grep -q "running Verify" "$T/out"'; sleep 1; kill -TERM "$r"; wait "$r"
check 'P2-6: TERM during Verify leaves no gate worktree, no Verify process and no lock' '[ "$(g worktree list | grep -c relay-gate)" = 0 ] && ! pgrep -f "sleep 30" >/dev/null && [ ! -d "$STATE/relay/lock-repo" ]'

# P2-8: a pushurl (and a plain-path url) under the lock
new_repo; spec_handoff 1; git init -q --bare "$T/push.git"; git init -q --bare "$T/plain.git"
g remote add origin https://github.example/me/repo.git; g config url.file:///nowhere.insteadOf https://github.example/me/repo.git
g config remote.origin.pushurl "file://$T/push.git"; g remote add plain "$T/plain.git"
printf 'Lock: on\n\n%s\n' "$(cat "$H")" > "$H"
printf '%s\n' '. "$EVAL_T/helpers.sh"; commit_on feat/s1 built' 'git push -q origin feat/s1 > "$EVAL_T/p1" 2>&1; echo "pushurl $?" > "$EVAL_T/res"' \
  'git push -q plain feat/s1 > "$EVAL_T/p2" 2>&1; echo "plain $?" >> "$EVAL_T/res"' 'set_status 1 shipped' > "$T/session.sh"
relay "$H"
check 'P2-8: a push to a pushurl and to a plain-path remote both fail under the lock, nothing lands' 'grep -Eqx "pushurl [1-9][0-9]*" "$T/res" && grep -Eqx "plain [1-9][0-9]*" "$T/res" && ! git --git-dir="$T/push.git" rev-parse -q --verify feat/s1 >/dev/null && ! git --git-dir="$T/plain.git" rev-parse -q --verify feat/s1 >/dev/null'

# P3-1: the report session writes Status: shipped on a blocked section
job 1; echo idle > "$T/mode.1"; touch "$T/report-ships"; python3 -I "$bin/_relay.py" set "$H" 1 Status=blocked "Blocked=test"; relay "$H"
check "P3-1: the report session cannot ship a section ($(status_of 1))" '[ "$(status_of 1)" = blocked ]'

# P3-5: Merge-ready, then a limit: the gate runs, no second session for the section
job 1; echo limit > "$T/mode.1"; AI_RELAY_SLEEP=true relay "$H"
check 'P3-5: a Merge-ready written before a limit is gated at once (one build session)' '[ "$(status_of 1)" = shipped ] && [ "$(grep -c "unattended job --model" "$T/calls")" = 1 ]'

# P3-6: a Merge-ready that is already in the integration branch
job 1; g branch $I main; g branch feat/s1 main; echo nothing > "$T/mode.1"; relay "$H"
check "P3-6: nothing to merge ($(blocked_of 1 | cut -c1-60))" 'case "$(blocked_of 1)" in "gate 1: "*"is already in relay/j: nothing to merge") true ;; *) false ;; esac'

[ "$fail" = 0 ] && echo "PASS" || { echo "--- last runner output:"; cat "$T/out"; }
exit "$fail"
