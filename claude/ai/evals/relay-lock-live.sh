#!/usr/bin/env bash
# Verifier check (0.23.0, SPEC-ai-relay 4.5 and 4.6): the repo lock of a runner that still lives is never taken, and a runner that ends
# leaves no session behind. The other evals cover only a dead pid and a lock with no pid file.
#   1) a live pid with its own start time: the start refuses and runs no session; the same pid with another start time is stale.
#   2) a live runner started under a French locale and another time zone, and a second start under LC_ALL=C TZ=UTC (launchd, ssh, an
#      agent's shell): the second start must refuse. `ps -o lstart=` prints the start time in the caller's locale and time zone
#      ("mar.  8 déc. 17:21:28 2026" against "Tue Dec  8 08:21:28 2026"). The TZ part alone fails on a Mac with no fr_FR locale.
#   3) TERM to the runner mid-session: the session, a child that ignores TERM and an ai-bg job are all gone when the lock is released.
#   4) HUP to the runner mid-session (the terminal tab closed): no session is left running with no runner (its lock would read stale, and
#      the next start would run a second session in the same worktree).
# Fake claude; no model call. Run: bash claude/ai/evals/relay-lock-live.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
alive() { kill -0 "$(cat "$1" 2>/dev/null || echo 999999)" 2>/dev/null; }
upto() { local i; for i in $(seq 1 "$1"); do eval "$2" && return 0; sleep 1; done; return 1; }
L="$STATE/relay/lock-repo"

# 1) a live pid: its own start time holds the lock, another start time does not
new_repo; spec_handoff 1; printf '%s\n' '. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.sh"
sleep 120 & holder=$!
mkdir -p "$L"; printf '%s\t%s\n' "$holder" "$(ps -o lstart= -p "$holder" | sed 's/^ *//')" > "$L/pid"
relay "$H"
check '1) a live pid with its own start time: the start refuses, no session runs' 'grep -q "another ai-relay runs there (pid $holder)" "$T/out" && [ ! -f "$T/count" ] && grep -q "^$holder	" "$L/pid"'
printf '%s\t%s\n' "$holder" "Thu Jan  1 00:00:00 2026" > "$L/pid"; relay "$H"
check '1) the same live pid with another start time is stale (pid reused): taken over' 'grep -q "stale lock" "$T/out" && [ "$(status_of 1)" = shipped ]'
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null

# 2) a live runner under fr_FR.UTF-8, a second start under C
new_repo; spec_handoff 1
printf '%s\n' 'echo $$ > "$EVAL_T/s.pid"; for i in $(seq 1 60); do [ -f "$EVAL_T/go" ] && break; sleep 1; done; . "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.sh"
rm -f "$T/go"; LC_ALL=fr_FR.UTF-8 TZ=Asia/Tokyo ai-relay "$H" > "$T/out1" 2>&1 & r1=$!
upto 20 '[ -s "$T/s.pid" ]'
check '2) fixture: the first runner and its session are alive' 'kill -0 "$r1" 2>/dev/null && alive "$T/s.pid"'
LC_ALL=C TZ=UTC ai-relay "$H" > "$T/out2" 2>&1
check '2) a second start under another locale and time zone refuses while the first runner lives' 'grep -q "another ai-relay runs there" "$T/out2" && [ "$(cat "$T/count")" = 1 ]'
touch "$T/go"; wait "$r1"

# 3) TERM to the runner: nothing of the session is left when the lock goes
new_repo; spec_handoff 1; rm -f "$T"/*.pid
cat > "$T/session.sh" <<'SH'
echo $$ > "$EVAL_T/s.pid"
ai-bg start leftover -- sh -c 'trap "" TERM; sleep 120' >/dev/null; cp "$XDG_STATE_HOME/ai-loop/bg/leftover.pid" "$EVAL_T/bg.pid"
sh -c 'trap "" TERM; sleep 120' & echo $! > "$EVAL_T/child.pid"
wait
SH
ai-relay "$H" > "$T/out" 2>&1 & r=$!
upto 20 '[ -s "$T/child.pid" ] && [ -s "$T/bg.pid" ]'; kill -TERM "$r"; wait "$r"
check '3) TERM: the lock is released and the session, its TERM-proof child and its ai-bg job are gone' '[ ! -d "$L" ] && ! alive "$T/s.pid" && ! alive "$T/child.pid" && ! alive "$T/bg.pid"'

# 4) HUP to the runner: no orphan session
new_repo; spec_handoff 1; rm -f "$T"/*.pid
printf '%s\n' 'echo $$ > "$EVAL_T/s.pid"; sleep 120 & echo $! > "$EVAL_T/child.pid"; wait' > "$T/session.sh"
ai-relay "$H" > "$T/out" 2>&1 & r=$!
upto 20 '[ -s "$T/child.pid" ]'; kill -HUP "$r"; wait "$r"; sleep 2
check "4) HUP: no session is left running without its runner (runner gone: $(kill -0 $r 2>/dev/null && echo no || echo yes), session alive: $(alive "$T/s.pid" && echo yes || echo no))" '! alive "$T/s.pid" && ! alive "$T/child.pid"'
for f in s child bg; do alive "$T/$f.pid" && kill -KILL "$(cat "$T/$f.pid")" 2>/dev/null; done
[ "$fail" = 0 ] && echo "PASS" || { echo "--- last runner output:"; cat "$T/out"; echo "--- second start (2):"; cat "$T/out2" 2>/dev/null; }
exit "$fail"
