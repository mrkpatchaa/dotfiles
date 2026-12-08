#!/usr/bin/env bash
# Check (0.23.0, Done 2 of SPEC-ai-relay): no dotfiles code, skill, aliases.zsh or README text outside the changelog names the old runner
# or its variables. docs/specs/ and the changelog are exempt. The migration code builds the old names from parts, so it passes too.
# No model call. Run: bash claude/ai/evals/rename.sh  (exit 0 = pass)
set -uo pipefail
root="$(cd "$(dirname "$0")/../../.." && git rev-parse --show-toplevel)"; cd "$root" || exit 1
old='ai-ni''ght|AI_NI''GHT_'; fail=0
hits="$(git ls-files | grep -v '^docs/specs/' | grep -v '^claude/README.md$' | while read -r f; do [ -f "$f" ] && grep -EHn "$old" "$f"; done)"
[ -z "$hits" ] && echo "ok:   no file outside docs/specs/ and the README names the old runner" || { echo "FAIL: old name in:"; echo "$hits"; fail=1; }
pre="$(awk '/^## Changelog/{exit} {print}' claude/README.md | grep -En "$old")"
[ -z "$pre" ] && echo "ok:   the README names it only in its changelog" || { echo "FAIL: README outside the changelog:"; echo "$pre"; fail=1; }
[ ! -e claude/ai/bin/ai-ni''ght ] && [ -x claude/ai/bin/ai-relay ] && echo "ok:   bin/ai-relay exists, the old command does not" || { echo "FAIL: bin still has the old command, or no ai-relay"; fail=1; }
[ "$fail" = 0 ] && echo "PASS"
exit "$fail"
