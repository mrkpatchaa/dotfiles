#!/usr/bin/env bash
# Check (0.23.4): the relay effort is configurable like cc-opus. AI_RELAY_EFFORT sets it for every handoff, an `Effort:` header line
# wins for its handoff, and an unknown word keeps the variable's level and says so. Dry runs only, no model call.
# Run: bash claude/ai/evals/relay-effort.sh
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
new_repo; spec_handoff 1; relay --dry-run "$H"
check 'default: effort high' 'grep "dry run, section 1" "$T/out" | grep -q -- "--effort high "'
AI_RELAY_EFFORT=medium relay --dry-run "$H"
check 'AI_RELAY_EFFORT=medium: effort medium' 'grep "dry run, section 1" "$T/out" | grep -q -- "--effort medium "'
spec_handoff 1; { printf 'Effort: XHigh\n\n'; cat "$H"; } > "$T/h" && mv "$T/h" "$H"; AI_RELAY_EFFORT=medium relay --dry-run "$H"
check 'Effort: XHigh beats the variable, any case' 'grep "dry run, section 1" "$T/out" | grep -q -- "--effort xhigh " && grep -q "effort xhigh (the handoff" "$T/out"'
spec_handoff 1; { printf 'Effort: turbo\n\n'; cat "$H"; } > "$T/h" && mv "$T/h" "$H"; AI_RELAY_EFFORT=low relay --dry-run "$H"
check 'Effort: turbo keeps the variable and says so' 'grep "dry run, section 1" "$T/out" | grep -q -- "--effort low " && grep -q "Effort: turbo is not" "$T/out"'
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; }
exit "$fail"
