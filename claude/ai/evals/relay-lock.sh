#!/usr/bin/env bash
# Check (0.23.0, Done 10 of SPEC-ai-relay): with the lock on, `git push`, `bash -c 'git push'` and `gh auth status` all fail inside a
# session, and `git fetch` works. The remote is an https:// URL that the repo's own insteadOf maps to a local bare repo, so a push
# would really land without the lock (the control run shows it does). Fake claude; no model call. Run: bash claude/ai/evals/relay-lock.sh
set -uo pipefail
. "$(dirname "$0")/lib/sandbox.sh"; . "$(dirname "$0")/lib/relay.sh"
for p in /opt/homebrew/bin/gh /usr/local/bin/gh; do [ -x "$p" ] && { ln -sf "$p" "$FAKE/gh"; break; }; done
setup() { new_repo; spec_handoff 1; rm -rf "$T/remote.git"; git init -q --bare "$T/remote.git"
  g remote add origin https://github.example/me/repo.git; g config "url.file://$T/remote.git.insteadOf" https://github.example/me/repo.git
  g push -q origin main; g switch -qc feat/s1; echo x > "$R/x.txt"; g add x.txt; g commit -qm x; g switch -q main
  cp "$T/lock-session" "$T/session.sh"; rm -f "$T/res"; }
cat > "$T/lock-session" <<'SH'
. "$EVAL_T/helpers.sh"
git push -q origin feat/s1 > "$EVAL_T/push.out" 2>&1; echo "push $?" > "$EVAL_T/res"
bash -c 'git push -q origin feat/s1:refs/heads/viabash' > "$EVAL_T/push2.out" 2>&1; echo "bashpush $?" >> "$EVAL_T/res"
if command -v gh >/dev/null; then gh auth status > "$EVAL_T/gh.out" 2>&1; echo "gh $?" >> "$EVAL_T/res"; else echo "gh absent" >> "$EVAL_T/res"; fi
git fetch -q origin > "$EVAL_T/fetch.out" 2>&1; echo "fetch $?" >> "$EVAL_T/res"
set_status 1 shipped
SH
remote_has() { git --git-dir="$T/remote.git" rev-parse --verify -q "refs/heads/$1" >/dev/null; }
# control: no lock → the push lands
setup; GH_TOKEN=x relay "$H"
check 'control (no lock): git push lands in the remote' 'grep -qx "push 0" "$T/res" && remote_has feat/s1'
# lock on through the handoff header
setup; printf 'Lock: on\n\n%s\n' "$(cat "$H")" > "$H"; GH_TOKEN=x GITHUB_TOKEN=y relay "$H"
check 'lock: git push fails' 'grep -qx "push 128" "$T/res" || grep -Eqx "push [1-9][0-9]*" "$T/res"'
check 'lock: bash -c "git push" fails' 'grep -Eqx "bashpush [1-9][0-9]*" "$T/res"'
check 'lock: nothing reached the remote' '! remote_has feat/s1 && ! remote_has viabash'
check 'lock: gh auth status fails (or gh is absent)' 'grep -Eqx "gh [1-9][0-9]*|gh absent" "$T/res"'
check 'lock: git fetch works' 'grep -qx "fetch 0" "$T/res"'
check 'lock: the session had no GH_TOKEN or GITHUB_TOKEN and an empty GH_CONFIG_DIR' '! grep -Eq "^(GH_TOKEN|GITHUB_TOKEN)=" "$T/env.1" && d="$(sed -n "s/^GH_CONFIG_DIR=//p" "$T/env.1")" && [ -d "$d" ] && [ -z "$(ls -A "$d")" ]'
check 'lock: claude got the deny list' 'grep -q -- "--disallowed-tools Bash(git push:\*) Bash(supabase link:\*) Bash(supabase db push:\*) Bash(wrangler deploy:\*) Bash(eas:\*) mcp__supabase mcp__expo mcp__claude_ai_GitHub_hub --output-format json" "$T/calls"'
grep -q . "$T/push.out" && echo "   (push said: $(head -1 "$T/push.out"))"
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; cat "$T/res"; }
exit "$fail"
