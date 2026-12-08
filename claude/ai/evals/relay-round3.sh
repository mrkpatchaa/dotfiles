#!/usr/bin/env bash
# Check (0.23.0, review round 3 of SPEC-ai-relay): each case fails on 9e7fde7.
#   R3-1 a blocked section is never gated or shipped, and a session cannot reopen one (only the owner does, by hand)
#   R3-2 a killed runner's session group and ai-bg job are stopped by the next start; `ai-bg stop` stops a job whose leader exited
#   R3-3 a failed handoff write keeps the pending record (the restart records the merge); a failed pending write moves nothing
#   R3-4 an integration branch reset to before a shipped section's merge refuses the start
#   R3-5 a Go run that ran no test (`[no tests to run]` on an `ok` line) fails gate 4
#   R3-6 lock check 4 covers Verify and the report session; Verify and the report session are checked for a moved integration branch
#   R3-7 two starters on one stale lock: one runs; a runner never removes a lock that is not its own
# Fake claude, codex and (R3-7) ps; no model call. Run: bash claude/ai/evals/relay-round3.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
HB="$H"; HJ="$R/docs/tasks/j-handoff.md"; I=relay/j
cat > "$FAKE/codex" <<'SH'
#!/usr/bin/env bash
o=""; while [ $# -gt 1 ]; do [ "$1" = -o ] && o="$2"; shift; done; printf 'VERDICT: SHIP\n- [P3] fine\n' > "$o"; echo '{}'
SH
chmod +x "$FAKE/codex"
export CODEX_PREFLIGHT=0 CODEX_RECHECK=0 REVIEW_NOTES_FILES=0 REVIEW_CALLER=loop
upto() { local i; for i in $(seq 1 "$1"); do eval "$2" && return 0; sleep 1; done; return 1; }
lingering() { pgrep -f "$T/linger" > /dev/null; }
printf '#!/bin/sh\nwhile :; do sleep 1; done\n' > "$T/linger"; chmod +x "$T/linger"
# the job session: build section n with a real codex-review and write Merge-ready; $EVAL_T/mode.<n> changes what it does
cat > "$T/job-session" <<'SH'
h=docs/tasks/j-handoff.md; rr() { python3 -I "$BIN/_relay.py" "$@"; }
case "$*" in *"job report"*)
  if [ -f "$EVAL_T/report-evil" ]; then git update-ref refs/heads/relay/j main; git config remote.origin.pushurl "file://$EVAL_T/leak.git"; fi
  echo "# report" > docs/tasks/j-report.md; return 0 ;; esac
n="$(rr target "$h")"; mode="$(cat "$EVAL_T/mode.$n" 2>/dev/null || echo ok)"; br="feat/s$n"; d=".claude/worktrees/s$n"
[ "$mode" = idle ] && return 0
git worktree add -q "$d" "$br"
( cd "$d"; echo "s$n" > "s$n.txt"; [ -f "$EVAL_T/verify-mode" ] && cp "$EVAL_T/verify-mode" VMODE && git add VMODE; git add "s$n.txt"; git commit -qm "s$n"
  codex-review diff relay/j > /dev/null 2>&1 )
tip="$(git rev-parse "$br")"
case "$mode" in
  block-ready) rr set "$h" "$n" Status=blocked "Blocked=open findings" "Merge-ready=$tip" ;;
  block-forge) rr set "$h" "$n" Status=blocked "Blocked=open findings" "Merge-ready=$tip" "Merged=$tip" ;;
  reopen1) rr set "$h" "$n" Status=building "Merge-ready=$tip"; rr set "$h" 1 Status=approved Blocked= ;;
  *) rr set "$h" "$n" Status=building "Merge-ready=$tip" ;;
esac
return 0
SH
job() {  # job <sections> [extra header line]
  local i; new_repo; H="$HJ"; rm -f "$T"/mode.* "$T/report-evil" "$T/verify-mode" "$STATE/reviews.log"; rm -rf "$T/leak.git"; cp "$T/job-session" "$T/session.sh"
  cat > "$R/verify.sh" <<'SH'
#!/bin/sh
case "$(cat VMODE 2>/dev/null)" in
  gonone) printf '?   \texample.com/m/cmd\t[no test files]\nok  \texample.com/m/lib\t0.012s [no tests to run]\n' ;;
  rotasks) chmod a-w "$EVAL_T/repo/docs/tasks"; echo "Tests  3 passed (3)" ;;
  rostate) chmod a-w "$XDG_STATE_HOME/ai-loop/relay"; echo "Tests  3 passed (3)" ;;
  moveinteg) git update-ref refs/heads/relay/j "$(git commit-tree HEAD^{tree} -p HEAD -m moved)"; echo "Tests  3 passed (3)" ;;
  push) git config remote.origin.pushurl "file://$EVAL_T/leak.git"; git push -q origin HEAD:refs/heads/leak > /dev/null 2>&1; echo "Tests  3 passed (3)" ;;
  *) echo "Tests  3 passed (3)" ;;
esac
SH
  g add verify.sh; g commit -qm verify
  printf 'Mode: job\nVerify: sh ./verify.sh\n%s\n\n' "${2:-}" > "$H"
  for i in $(seq 1 "$1"); do printf '## %s. s%s\n- Branch: `feat/s%s`\nDepends on: none\nStatus: approved\n\n' "$i" "$i" "$i" >> "$H"; done; }
merged_of() { python3 -I "$bin/_relay.py" field "$H" "$1" merged; }
builds() { cat "$T/calls" 2>/dev/null | grep -c "unattended job --model"; }

# R3-1: blocked sections
job 1; echo block-ready > "$T/mode.1"; relay "$H"
check "R3-1: a session's Status: blocked with Merge-ready is not gated ($(status_of 1): $(blocked_of 1))" '[ "$(status_of 1)" = blocked ] && [ "$(blocked_of 1)" = "open findings" ] && ! g rev-parse -q --verify $I^2 > /dev/null'
job 1; echo block-forge > "$T/mode.1"; relay "$H"
check "R3-1: a forged Merged: on a blocked section is removed and the section stays blocked ($(status_of 1): $(blocked_of 1))" '[ "$(status_of 1)" = blocked ] && [ "$(blocked_of 1)" = "open findings" ] && [ -z "$(merged_of 1)" ] && ! g rev-parse -q --verify $I^2 > /dev/null'
python3 -I "$bin/_relay.py" set "$H" 1 "Merged=$(g rev-parse feat/s1)"; echo idle > "$T/mode.1"; relay "$H"
check "R3-1: at start too, a forged Merged: does not reopen a blocked section to the gate ($(status_of 1))" '[ "$(status_of 1)" = blocked ] && ! g rev-parse -q --verify $I^2 > /dev/null'
job 2 'On open findings: continue'; python3 -I "$bin/_relay.py" set "$H" 1 Status=blocked "Blocked=owner hold"; echo reopen1 > "$T/mode.2"; relay "$H"
check "R3-1: a session that reopens a blocked section is undone: it is not built ($(status_of 1): $(blocked_of 1); $(builds) build session(s))" '[ "$(status_of 1)" = blocked ] && [ "$(blocked_of 1)" = "owner hold" ] && [ "$(status_of 2)" = shipped ] && [ "$(builds)" = 1 ]'

# R3-2: a killed runner leaves its session running; the next start stops it and the run's ai-bg job
new_repo; H="$HB"; spec_handoff 1
cat > "$T/session.1.sh" <<'SH'
AI_RELAY_RUN="$AI_RELAY_RUN" ai-bg start lingerjob -- "$EVAL_T/linger" > /dev/null
"$EVAL_T/linger" & echo started > "$EVAL_T/started"; "$EVAL_T/linger"
SH
printf '%s\n' '. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.2.sh"
ai-relay "$H" > "$T/out1" 2>&1 & r=$!
upto 20 '[ -f "$T/started" ] && [ "$(pgrep -f "$T/linger" | wc -l | tr -d " ")" -ge 3 ]'; kill -KILL "$r"; wait "$r" 2>/dev/null; sleep 1
check 'R3-2 fixture: after KILL to the runner, its session, a child and an ai-bg job still run' '[ "$(pgrep -f "$T/linger" | wc -l | tr -d " ")" -ge 3 ]'
relay "$H"
check "R3-2: the next start stops the dead runner's session group and its ai-bg job ($(pgrep -f "$T/linger" | wc -l | tr -d " ") left)" '! lingering && [ "$(status_of 1)" = shipped ]'
pkill -f "$T/linger"
AI_RELAY_RUN=r3x ai-bg start leaderless -- sh -c '"$0" & exit 0' "$T/linger" > /dev/null
upto 10 '[ -f "$STATE/bg/leaderless.rc" ] && lingering'
check 'R3-2 fixture: the job leader exited (.rc written), its child runs' '[ -f "$STATE/bg/leaderless.rc" ] && lingering'
AI_BG_STOP_GRACE=3 ai-bg stop --run r3x > "$T/bgout" 2>&1
check "R3-2: ai-bg stop --run stops a job whose leader exited ($(tr '\n' ' ' < "$T/bgout"))" '! lingering'
pkill -f "$T/linger"

# R3-3: bookkeeping writes
job 1; echo rotasks > "$T/verify-mode"; relay "$H"; rc=$?; chmod u+w "$R/docs/tasks"
check "R3-3 fixture: the handoff write failed after the merge ($(status_of 1))" '[ "$(status_of 1)" = building ] && g rev-parse -q --verify $I^2 > /dev/null'
check 'R3-3: a failed handoff write is not reported as merged, and the run fails' '! grep -q "section 1 merged into" "$T/out" && [ "$rc" != 0 ]'
m1="$(g rev-parse $I)"; relay "$H"
check "R3-3: the restart records the runner's own merge, not a stray ($(status_of 1))" '[ "$(status_of 1)" = shipped ] && [ "$(merged_of 1)" = "$m1" ] && ! grep -q "job refused" "$T/out"'
job 1; g branch $I main; echo rostate > "$T/verify-mode"; relay "$H"; chmod u+w "$STATE/relay"
check "R3-3: a failed pending write leaves the integration branch where it was ($(status_of 1))" '[ "$(g rev-parse $I)" = "$(g rev-parse main)" ] && [ "$(status_of 1)" != shipped ]'

# R3-4: the integration branch rewound after a section shipped
job 1; relay "$H"
check 'R3-4 fixture: section 1 shipped' '[ "$(status_of 1)" = shipped ]'
printf '## 2. s2\n- Branch: `feat/s2`\nDepends on: none\nStatus: approved\n\n' >> "$H"; g branch -f $I main; relay "$H"
check "R3-4: a rewound integration branch refuses the start ($(status_of 2))" '[ "$(status_of 2)" = approved ] && grep -q "relay/j no longer holds the merge of section 1" "$T/out" && [ "$(builds)" = 1 ]'

# R3-5: go test with a mistyped -run
job 1; echo gonone > "$T/verify-mode"; relay "$H"
check "R3-5: a go run with [no tests to run] fails gate 4 ($(blocked_of 1 | cut -c1-40))" '[ "$(status_of 1)" = blocked ] && case "$(blocked_of 1)" in "gate 4: Verify ran zero tests"*) true ;; *) false ;; esac'

job 2 'On open findings: continue'; echo moveinteg > "$T/verify-mode"; relay "$H"
check "R3-6: a Verify that moves the integration branch stops the run ($(status_of 1): $(blocked_of 1 | cut -c1-50); $(builds) build session(s))" '[ "$(status_of 1)" = blocked ] && case "$(blocked_of 1)" in "gate 4: Verify moved the integration branch"*) true ;; *) false ;; esac && [ "$(builds)" = 1 ]'

# R3-6: lock check 4 around Verify and the report session
job 1; git init -q --bare "$T/origin.git"; git init -q --bare "$T/leak.git"; g remote add origin "file://$T/origin.git"; echo push > "$T/verify-mode"
I0="$(g rev-parse main)"; relay "$H"
check 'R3-6 fixture: Verify pushed through a pushurl it added' 'git --git-dir="$T/leak.git" rev-parse -q --verify leak > /dev/null'
check "R3-6: a Verify that changes a remote blocks the section and stops the run ($(blocked_of 1 | cut -c1-60))" '[ "$(status_of 1)" = blocked ] && case "$(blocked_of 1)" in "gate 4: a remote changed during Verify"*) true ;; *) false ;; esac && ! g rev-parse -q --verify $I^2 > /dev/null'
job 1; git init -q --bare "$T/origin.git" 2>/dev/null; git init -q --bare "$T/leak.git"; g remote add origin "file://$T/origin.git"; touch "$T/report-evil"; relay "$H"; rc=$?
check 'R3-6 fixture: section 1 shipped before the report session' '[ "$(status_of 1)" = shipped ]'
check "R3-6: the report session's remote change and moved integration branch are caught (exit $rc)" '[ "$rc" != 0 ] && grep -q "remote changed during the report session" "$T/out" && grep -q "report session moved the integration branch" "$T/out" && grep -q "^\*\*ai-relay:\*\*" "$R/docs/tasks/j-report.md"'

# R3-7: the lock
L="$STATE/relay/lock-repo"
new_repo; H="$HB"; spec_handoff 1
printf '%s\n' 'for i in $(seq 1 30); do [ -f "$EVAL_T/go" ] && break; sleep 1; done; . "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.sh"
sleep 120 & other=$!; rm -f "$T/go"
ai-relay "$H" > "$T/out" 2>&1 & r=$!
upto 20 '[ -s "$T/count" ]'
printf '%s\t%s\n' "$other" "$(ps -o lstart= -p "$other" | sed 's/^ *//')" > "$L/pid"   # another runner took the lock meanwhile
touch "$T/go"; wait "$r"
check 'R3-7: a runner does not remove a lock whose pid and start time are not its own' 'grep -q "^$other	" "$L/pid" 2>/dev/null'
kill "$other" 2>/dev/null; wait "$other" 2>/dev/null
# two starters see the same stale lock; the fake ps holds the second one's stale check until the first one's session runs
new_repo; H="$HB"; spec_handoff 1
printf '%s\n' 'sleep 4; . "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.sh"
sleep 120 & holder=$!; echo "$holder" > "$T/holder"; mkdir -p "$L"; printf '%s\t%s\n' "$holder" "Thu Jan  1 00:00:00 2026" > "$L/pid"
cat > "$FAKE/ps" <<'SH'
#!/bin/sh
p=""; prev=""; for a in "$@"; do [ "$prev" = -p ] && p="$a"; prev="$a"; done
if [ "${EVAL_WHO:-}" = 2 ] && [ -n "$p" ] && [ "$p" = "$(cat "$EVAL_T/holder" 2>/dev/null)" ]; then
  touch "$EVAL_T/w2"; i=0; while [ ! -s "$EVAL_T/count" ] && [ "$i" -lt 30 ]; do sleep 1; i=$((i + 1)); done; fi
exec /bin/ps "$@"
SH
chmod +x "$FAKE/ps"; rm -f "$T/w2"
EVAL_WHO=2 ai-relay "$H" > "$T/out2" 2>&1 & r2=$!
upto 20 '[ -f "$T/w2" ]'; EVAL_WHO=1 ai-relay "$H" > "$T/out1" 2>&1 & r1=$!
wait "$r1"; wait "$r2"; rm -f "$FAKE/ps"
check "R3-7: two starters on one stale lock: one session runs ($(cat "$T/count") ran), the second starter refuses" '[ "$(cat "$T/count")" = 1 ] && grep -q "another ai-relay runs there" "$T/out2"'
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null

[ "$fail" = 0 ] && echo "PASS" || { echo "--- last runner output:"; cat "$T/out"; }
exit "$fail"
