#!/usr/bin/env bash
# Fake `claude` for the ai-relay evals. It does only what a session can do: edit files, commit, write handoff lines, start ai-bg jobs,
# print a limit message. It never merges. `claude -p "/usage"` prints $EVAL_T/usage. Any other call is session n: it sources
# $EVAL_T/session.<n>.sh, else $EVAL_T/session.sh (bash, run in the repo), which may set RESULT, IS_ERROR, SUBTYPE and EXIT.
p=""; prev=""; for a in "$@"; do [ "$prev" = -p ] && p="$a"; prev="$a"; done
if [ "$p" = /usage ]; then cat "$EVAL_T/usage" 2>/dev/null; exit 0; fi
n=$(( $(cat "$EVAL_T/count" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$EVAL_T/count"
printf '%s\n' "$*" >> "$EVAL_T/calls"; env > "$EVAL_T/env.$n"
RESULT="done"; IS_ERROR=false; SUBTYPE=success; EXIT=0
f="$EVAL_T/session.$n.sh"; [ -f "$f" ] || f="$EVAL_T/session.sh"
[ -f "$f" ] && . "$f"
printf '{"type":"result","subtype":"%s","is_error":%s,"result":"%s","total_cost_usd":0.5,"num_turns":3,"session_id":"s%s"}\n' "$SUBTYPE" "$IS_ERROR" "$RESULT" "$n"
exit "$EXIT"
