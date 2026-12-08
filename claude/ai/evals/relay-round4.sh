#!/usr/bin/env bash
# Check (0.23.0, review round 4 of SPEC-ai-relay): R4-1 to R4-3 fail on 39b0127, R4-4 on 8d78f49.
#   R4-1 `ai-bg start` never replaces the tracking files of an old job whose process group still runs (its leader exited)
#   R4-2 a takeover stopped by a signal while it cleans up after a dead runner: the next start finishes that cleanup before its session
#   R4-3 a lock record that cannot be written (the session's process group) stops the session and the run (fail closed)
#   R4-4 a runner killed between starting a session and recording its group: the next start still stops that session (fails on 8d78f49)
# Fake claude and (R4-3) ps; no model call. Run: bash claude/ai/evals/relay-round4.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
upto() { local i; for i in $(seq 1 "$1"); do eval "$2" && return 0; sleep 1; done; return 1; }
L="$STATE/relay/lock-repo"
printf '#!/bin/sh\nwhile :; do sleep 1; done\n' > "$T/linger"; printf '#!/bin/sh\ntrap "" TERM\nwhile :; do sleep 1; done\n' > "$T/hard"; chmod +x "$T/linger" "$T/hard"
lingering() { pgrep -f "$T/linger" > /dev/null; }
hard() { pgrep -f "$T/hard" > /dev/null; }

# R4-1: a job whose leader exited but whose group still runs, then a second start under the same name
AI_RELAY_RUN=r4 ai-bg start same -- sh -c '"$0" & exit 0' "$T/linger" > /dev/null
upto 10 '[ -f "$STATE/bg/same.rc" ] && lingering'
check 'R4-1 fixture: the first job ended (.rc written) and left a child running' '[ -f "$STATE/bg/same.rc" ] && lingering'
ai-bg start same -- true > /dev/null 2> "$T/start2"; rc=$?
AI_BG_STOP_GRACE=3 ai-bg stop --run r4 > /dev/null 2>&1
check "R4-1: the second start refuses (exit $rc), and stop --run still finds and stops the first job's child" '[ "$rc" != 0 ] && grep -q "still runs" "$T/start2" && ! lingering'
pkill -f "$T/linger"

# R4-2: KILL the runner; a second start takes the lock over and gets TERM while it stops the dead runner's session
new_repo; spec_handoff 1
printf '%s\n' '"$EVAL_T/hard" & echo started > "$EVAL_T/started"; "$EVAL_T/hard"' > "$T/session.1.sh"
printf '%s\n' '. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.2.sh"
ai-relay "$H" > "$T/out1" 2>&1 & r=$!
upto 20 '[ -f "$T/started" ]'; kill -KILL "$r"; wait "$r" 2>/dev/null
AI_RELAY_KILL_GRACE=30 ai-relay "$H" > "$T/out2" 2>&1 & r=$!
upto 20 'grep -q "still runs — stopping it" "$T/out2"'; sleep 1; kill -TERM "$r"; wait "$r" 2>/dev/null
check 'R4-2 fixture: the takeover was stopped mid-cleanup, the dead runner'"'"'s TERM-proof session still runs' 'hard && [ "$(cat "$T/count")" = 1 ]'
relay "$H"
check "R4-2: the next start finishes the cleanup before its session ($(pgrep -f "$T/hard" | wc -l | tr -d ' ') left, $(status_of 1))" '! hard && [ "$(status_of 1)" = shipped ] && [ "$(cat "$T/count")" = 2 ]'
pkill -KILL -f "$T/hard"

# R4-3: the session's process-group record cannot be written (a fake ps puts a folder where the record goes)
new_repo; spec_handoff 1
printf '%s\n' 'sleep 6; . "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.sh"
cat > "$FAKE/ps" <<SH
#!/bin/sh
[ -d "$L" ] && [ ! -e "$L/pgid" ] && mkdir "$L/pgid"
exec /bin/ps "\$@"
SH
chmod +x "$FAKE/ps"; relay "$H"; rc=$?; rm -f "$FAKE/ps"
check "R4-3: a lock record that cannot be written stops the session and the run (exit $rc, $(status_of 1))" '[ "$(status_of 1)" = approved ] && [ "$rc" != 0 ] && grep -q "could not record the session" "$T/out"'

# R4-4: KILL the runner after it started a session and before the session's group is recorded. A fake ps stalls at that point: on the
# old code the runner records the group after the launch (the session already runs); now the launcher records it before the command runs.
new_repo; spec_handoff 1; rm -f "$T/started" "$T/in-gap"; rm -rf "$T/gap-once"
printf '%s\n' '"$EVAL_T/linger" & echo started > "$EVAL_T/started"; "$EVAL_T/linger"' > "$T/session.1.sh"
printf '%s\n' '. "$EVAL_T/helpers.sh"; commit_on feat/s1 built; set_status 1 shipped' > "$T/session.2.sh"
cat > "$FAKE/ps" <<SH
#!/bin/sh
[ -d "$L" ] && mkdir "$T/gap-once" 2>/dev/null && { touch "$T/in-gap"; sleep 5; }
exec /bin/ps "\$@"
SH
chmod +x "$FAKE/ps"; ai-relay "$H" > "$T/out1" 2>&1 & r=$!
upto 20 '[ -f "$T/in-gap" ]'; kill -KILL "$r"; wait "$r" 2>/dev/null; rm -f "$FAKE/ps"
upto 20 '[ -f "$T/started" ]'
check 'R4-4 fixture: the runner died in the gap and its session runs' '[ -f "$T/started" ] && lingering && ! kill -0 "$r" 2>/dev/null'
relay "$H"
check "R4-4: the next start stops that session before its own ($(pgrep -f "$T/linger" | wc -l | tr -d ' ') left, $(status_of 1))" '! lingering && [ "$(status_of 1)" = shipped ] && [ "$(cat "$T/count")" = 2 ]'
pkill -f "$T/linger"

[ "$fail" = 0 ] && echo "PASS" || { echo "--- last runner output:"; cat "$T/out"; echo "--- out2:"; cat "$T/out2" 2>/dev/null; }
exit "$fail"
