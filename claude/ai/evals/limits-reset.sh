#!/usr/bin/env bash
# Check (0.23.0, Done 3 of SPEC-ai-relay): _limits.py reads Claude's reset forms from the izysend logs and the weekly /usage line.
# The expected epochs come from a second path, TZ=<zone> + time.mktime, not from zoneinfo. No model call. Run: bash claude/ai/evals/limits-reset.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"
NOW=1796112000   # Tue 1 Dec 2026 12:00 UTC
exp() { TZ="$1" python3 -I -c 'import sys,time; time.tzset(); y,mo,d,h,mi=map(int,sys.argv[1:6]); print(int(time.mktime((y,mo,d,h,mi,0,0,0,-1))))' "${@:2}"; }
got() { printf '%s\n' "$1" > "$T/msg"; LIMITS_NOW=$NOW python3 -I "$bin/_limits.py" reset "$T/msg"; }
check 'resets Dec 12, 9am (Africa/Casablanca)' '[ "$(got "You'"'"'ve hit your limit · resets Dec 12, 9am (Africa/Casablanca)")" = "$(exp Africa/Casablanca 2026 12 12 9 0)" ]'
check 'resets 10:50pm (Africa/Casablanca), later today' '[ "$(got "You'"'"'ve hit your limit · resets 10:50pm (Africa/Casablanca)")" = "$(exp Africa/Casablanca 2026 12 1 22 50)" ]'
check 'resets 9:30am (Asia/Tokyo) is already past there: tomorrow' '[ "$(got "hit your limit · resets 9:30am (Asia/Tokyo)")" = "$(exp Asia/Tokyo 2026 12 2 9 30)" ]'
check 'usage limit reached|<epoch>' '[ "$(got "Claude AI usage limit reached|1796200000")" = 1796200000 ]'
check 'resets 3am with no zone: local time, tomorrow' '[ "$(got "You'"'"'ve hit your limit · resets 3am")" = "$(exp "${TZ:-}" 2026 12 2 3 0)" ]'
check 'Codex form still read (try again in 2h)' '[ "$(got "Try again in 2 hours")" = $(( NOW + 7200 )) ]'
printf 'Current session: 3%% used\nCurrent week (all models): 86%% used · resets Dec 4 at 9am (Africa/Casablanca)\n' > "$T/usage"
check 'week: used % and reset epoch from /usage' '[ "$(LIMITS_NOW=$NOW python3 -I "$bin/_limits.py" week "$T/usage")" = "86 $(exp Africa/Casablanca 2026 12 4 9 0)" ]'
check 'week: reads stdin too' '[ "$(LIMITS_NOW=$NOW python3 -I "$bin/_limits.py" week < "$T/usage" | cut -d" " -f1)" = 86 ]'
printf 'Current week (all models): 43%% used · day 1 of 7 · resets Dec 4 at 9am (Africa/Casablanca)\n' > "$T/usage2"
check 'week: the "day N of 7" form (0.23.7)' '[ "$(LIMITS_NOW=$NOW python3 -I "$bin/_limits.py" week "$T/usage2")" = "43 $(exp Africa/Casablanca 2026 12 4 9 0)" ]'
check 'week: nothing on unreadable output' '[ -z "$(echo "Unknown skill: usage" | python3 -I "$bin/_limits.py" week)" ]'
[ "$fail" = 0 ] && echo "PASS"
exit "$fail"
