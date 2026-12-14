# Sourced by the ai-relay evals (0.23.0): every path the tools write to points into a temp dir, so the owner's real state
# (~/.local/state/ai-loop, ~/.codex, ~/devs/.ai-relay) is never read or touched. PATH holds the fakes first and no Homebrew
# folder, so the real claude, codex and opencode cannot run. Sets: T (temp dir), bin (the plugin's bin), FAKE (fake bin dir).
bin="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../bin" && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/ai-relay-eval.XXXXXX")"; T="$(cd "$T" && pwd -P)"
FAKE="$T/fakebin"; mkdir -p "$FAKE" "$T/home" "$T/state" "$T/codex"
for v in $(env | sed -n 's/^\(AI_RELAY_[A-Z_]*\)=.*/\1/p; s/^\(GIT_CONFIG_[A-Z_0-9]*\)=.*/\1/p; s/^\(CODEX_[A-Z_]*\)=.*/\1/p; s/^\(REVIEW_[A-Z_]*\)=.*/\1/p'); do unset "$v"; done
unset OPENCODE_FREE_MODELS GH_TOKEN GITHUB_TOKEN CLOUDFLARE_API_TOKEN SUPABASE_ACCESS_TOKEN EXPO_TOKEN GH_CONFIG_DIR AI_CHEAP_LANE XDG_CONFIG_HOME
export CODEX_TIERS_FILE=""   # no tiers unless a check sets them (0.23.8)
export HOME="$T/home" XDG_STATE_HOME="$T/state" CODEX_HOME="$T/codex" AI_RELAY_RECEIPTS="$T/home/devs/.ai-relay/receipts"
export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@local GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@local
export PATH="$FAKE:$bin:/usr/bin:/bin:/usr/sbin:/sbin"
STATE="$T/state/ai-loop"
trap 'kill $(jobs -p) 2>/dev/null; [ -n "${KEEP_T:-}" ] || rm -rf "$T"' EXIT
fail=0
check() { if eval "$2"; then echo "ok:   $1"; else echo "FAIL: $1"; fail=1; fi; }   # check <what> <shell test>
