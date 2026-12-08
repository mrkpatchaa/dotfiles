#!/usr/bin/env bash
# Check (0.23.1): a job's header lines that could loosen the gate or widen the run (Verify, Base, Integration, Mode, On open findings,
# Plan specs, Stop after, Decide) are pinned at its first start. Each case fails on 9d9984b.
#   0 a handoff with no Verify: line is refused at start (fails on ac6a00d, where an absent line read as "none")
#   1 a later start refuses a handoff whose Verify:, Integration:, Stop after: or Decide: line changed, naming the line; `--repin` lets it start
#   2 a session that changes Verify:, sets On open findings: continue or Plan specs: unattended, or removes Mode: job gets its section
#     blocked, naming the line, and nothing merges; a later start of the handoff with no Mode: line refuses
#   3 --repin refuses while a runner holds the repo lock, and leaves the pins in place (fails on 5481412)
#   4 Mode: is read one way for the pin and for the dispatch: `Mode: JOB` after a pinned `Mode: job` still runs as a job (fails on 5481412)
#   5 an incomplete pin set (an older runner killed while it pinned) refuses, in job mode and as a spec run, and points at --repin
#     (fails on 6664f9b, which filled the gaps or started the spec run)
# Fake claude; no model call. Run: bash claude/ai/evals/relay-pin.sh  (exit 0 = pass)
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
H="$R/docs/tasks/j-handoff.md"; I=relay/j
job() {  # a one-section job whose session does nothing (no progress: the run stops after one session)
  new_repo; printf 'Mode: job\nVerify: sh ./verify.sh\n\n## 1. s1\n- Branch: `feat/s1`\nDepends on: none\nStatus: approved\n\n' > "$H"
  printf 'echo "Tests  3 passed (3)"\n' > "$R/verify.sh"; g add verify.sh; g commit -qm verify; : > "$T/session.sh"; }
sessions() { cat "$T/calls" 2>/dev/null | grep -c "unattended job --model"; }
hset() { sed -i '' "s|^$1: .*|$1: $2|" "$H"; }

# 0) no Verify: line: refused at start (an absent line must not read as a value)
job; sed -i '' '/^Verify: /d' "$H"; relay "$H"
check '0) a job handoff with no Verify: line is refused at start' 'grep -q "no Verify: line (the merge gate needs the full check command)" "$T/out" && [ ! -f "$T/calls" ]'

# 1) a changed Verify: line at a later start
job; AI_RELAY_IDLE=1 relay "$H"
check 'fixture: the first start ran one session' '[ "$(sessions)" = 1 ]'
hset Verify 'true'; AI_RELAY_IDLE=1 relay "$H"
check "1) a changed Verify: line refuses the start and names the line ($(sessions) session(s))" '[ "$(sessions)" = 1 ] && grep -q "the handoff'"'"'s Verify: line changed since the job'"'"'s first start" "$T/out"'
ai-relay --repin "$H" > "$T/out" 2>&1; AI_RELAY_IDLE=1 relay "$H"
check "1) after ai-relay --repin the start runs again ($(sessions) sessions)" '[ "$(sessions)" = 2 ] && ! grep -q "job refused" "$T/out"'
printf 'Integration: relay/other\n%s\n' "$(cat "$H")" > "$H"; AI_RELAY_IDLE=1 relay "$H"
check '1) an Integration: line added later refuses the start too' '[ "$(sessions)" = 2 ] && grep -q "Integration: line changed" "$T/out"'

for v in 'Stop after:1' 'Decide:docs/decide.md' 'Decide:none'; do
  job; AI_RELAY_IDLE=1 relay "$H"; printf '%s: %s\n%s\n' "${v%%:*}" "${v#*:}" "$(cat "$H")" > "$H"; AI_RELAY_IDLE=1 relay "$H"
  check "1) a ${v%%:*}: ${v#*:} line added later refuses the start ($(sessions) session(s))" '[ "$(sessions)" = 1 ] && grep -q "${v%%:*}: line changed" "$T/out"'
done

# 2) a session edits a pinned line and writes Merge-ready
cat > "$T/edit-session" <<'SH'
h=docs/tasks/j-handoff.md; . "$EVAL_T/helpers.sh"; commit_on feat/s1 built relay/j
case "$(cat "$EVAL_T/edit")" in
  verify) sed -i '' 's|^Verify: .*|Verify: true|' "$h" ;;
  mode) sed -i '' '/^Mode: /d' "$h" ;;
  *) { cat "$EVAL_T/edit"; cat "$h"; } > "$h.new"; mv "$h.new" "$h" ;;
esac
python3 -I "$BIN/_relay.py" set "$h" 1 Status=building "Merge-ready=$(git rev-parse feat/s1)"
SH
for e in 'verify|Verify' 'On open findings: continue|On open findings' 'Plan specs: unattended|Plan specs' 'mode|Mode'; do
  job; cp "$T/edit-session" "$T/session.sh"; printf '%s\n' "${e%%|*}" > "$T/edit"; relay "$H"
  check "2) a session that edits the ${e#*|}: line has its section blocked, nothing merged ($(status_of 1): $(blocked_of 1 | cut -c1-60))" '[ "$(status_of 1)" = blocked ] && case "$(blocked_of 1)" in "the session changed the handoff'"'"'s ${e#*|}: line"*) true ;; *) false ;; esac && ! g rev-parse -q --verify $I^2 > /dev/null'
done
n0="$(wc -l < "$T/calls" | tr -d ' ')"; relay "$H"
check "2) the handoff with no Mode: line then refuses to start as a spec run ($(wc -l < "$T/calls" | tr -d ' ') calls, $n0 before)" '[ "$(wc -l < "$T/calls" | tr -d " ")" = "$n0" ] && grep -q "Mode: line changed" "$T/out"'

# 3) --repin while a runner holds the lock
job; printf '%s\n' 'for i in $(seq 1 30); do [ -f "$EVAL_T/go" ] && break; sleep 1; done' > "$T/session.sh"; rm -f "$T/go"
AI_RELAY_IDLE=1 ai-relay "$H" > "$T/out" 2>&1 & r=$!
for i in $(seq 1 20); do [ -s "$T/calls" ] && break; sleep 1; done
ai-relay --repin "$H" > "$T/rp" 2>&1; rc=$?; touch "$T/go"; wait "$r"
hset Verify 'true'; AI_RELAY_IDLE=1 relay "$H"
check "3) --repin refuses while a runner holds the lock (exit $rc) and the pins stay" '[ "$rc" != 0 ] && grep -q "another ai-relay runs there" "$T/rp" && grep -q "Verify: line changed" "$T/out"'

# 4) Mode: JOB after a pinned Mode: job
job; : > "$T/session.sh"; AI_RELAY_IDLE=1 relay "$H"; n0="$(sessions)"
sed -i '' 's/^Mode: job$/Mode: JOB/' "$H"; AI_RELAY_IDLE=1 relay "$H"
check "4) Mode: JOB runs as the pinned job, not as a spec run ($(sessions) job session(s), $n0 before)" '[ "$(sessions)" = $(( n0 + 1 )) ] && ! grep -q "job refused" "$T/out"'

# 5) an incomplete pin set: the fixture drops records from the state file, as a runner killed between separate writes left them
drop_pins() { python3 -I - "$STATE/relay/repo.state" "$@" <<'PY2'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
for k in sys.argv[2:]:
    d.pop("pin:%s:docs/tasks/j-handoff.md" % k, None)
json.dump(d, open(p, "w"))
PY2
}
job; AI_RELAY_IDLE=1 relay "$H"; n0="$(wc -l < "$T/calls" | tr -d ' ')"
drop_pins Decide; AI_RELAY_IDLE=1 relay "$H"
check '5) a job with an incomplete pin set refuses and points at --repin' '[ "$(wc -l < "$T/calls" | tr -d " ")" = "$n0" ] && grep -q "pinned lines of this job are incomplete (no record for Decide:)" "$T/out" && grep -q -- "--repin" "$T/out"'
drop_pins Mode; sed -i '' 's/^Mode: job$/Mode: spec/' "$H"; python3 -I "$bin/_relay.py" set "$H" 1 Status=approved; AI_RELAY_IDLE=1 relay "$H"
check '5) with no Mode: record, a spec run of that handoff refuses too' '[ "$(wc -l < "$T/calls" | tr -d " ")" = "$n0" ] && grep -q "no Mode: record (an incomplete pin set)" "$T/out"'

[ "$fail" = 0 ] && echo "PASS" || { echo "--- last runner output:"; cat "$T/out"; }
exit "$fail"
