# Sourced by the ai-relay evals after sandbox.sh: a throwaway repo with a handoff, the fake claude on PATH, fast polling.
cp "$(dirname "${BASH_SOURCE[0]}")/fake-claude.sh" "$FAKE/claude"; chmod +x "$FAKE/claude"
export EVAL_T="$T" AI_RELAY_POLL=1 AI_RELAY_WEEK_FLOOR=0 AI_RELAY_KILL_GRACE=3
R="$T/repo"; H="$R/docs/tasks/b-handoff.md"
g() { git -C "$R" "$@"; }
new_repo() { rm -rf "$R" "$T/count" "$T/calls" "$T"/session*.sh "$T"/env.* "$STATE/relay" "$STATE/relay.log"
  mkdir -p "$R/docs/tasks" && g init -q -b main && echo a > "$R/a.txt" && g add a.txt && g commit -qm init
  printf '.claude/\ndocs/tasks/\n' >> "$R/.git/info/exclude"; }
# spec_handoff <n>: n sections, all approved, each with its own branch
spec_handoff() { local i; : > "$H"; for i in $(seq 1 "$1"); do printf '## %s. s%s\n- Branch: `feat/s%s` · base `main`\nStatus: approved\n\n' "$i" "$i" "$i" >> "$H"; done; }
status_of() { python3 -I "$bin/_relay.py" field "$H" "$1" status; }
blocked_of() { python3 -I "$bin/_relay.py" field "$H" "$1" blocked; }
# helpers for session scripts (sourced inside the fake, cwd = the repo)
cat > "$T/helpers.sh" <<'SH'
set_status() { python3 -I "$BIN/_relay.py" set docs/tasks/b-handoff.md "$1" "Status=$2"; }
# commit_on <branch> <text> [base]: a commit in the branch's worktree, as the loop makes them
commit_on() { local d=".claude/worktrees/$(printf '%s' "$1" | tr '/' '-')"
  [ -d "$d" ] || git worktree add -q "$d" "$1" 2>/dev/null || git worktree add -q "$d" -b "$1" "${3:-main}"
  (cd "$d" && echo "$2" >> work.txt && git add work.txt && git commit -qm "$2"); }
SH
export BIN="$bin"
relay() { ai-relay "$@" > "$T/out" 2>&1; }
