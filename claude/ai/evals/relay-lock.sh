#!/usr/bin/env bash
# Check (0.23.0, Done 10 of SPEC-ai-relay): with the lock on, `git push`, `bash -c 'git push'` and `gh auth status` all fail inside a
# session, and `git fetch` works. The remote is an https:// URL that the repo's own insteadOf maps to a local bare repo, so a push
# would really land without the lock (the control run shows it does). Also (security review, 8 Dec 2026): a handoff line only tightens
# the lock, and the decision is recorded at run start; the session has no ssh agent, no ssh, no credential helper; and a remote ref that
# changes during a locked session (a route the lock does not cover) stops the run. Round 5: a changed repo config file or included file
# blocks the section, the credential helpers are filtered to known ones, and a remote that needs a login with no known helper fails closed.
# Fake claude; no model call.
# Run: bash claude/ai/evals/relay-lock.sh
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
echo "helper [$(git config --get-all credential.helper | tail -1)]" >> "$EVAL_T/res"
[ -f "$EVAL_T/sneak" ] && git --git-dir="$EVAL_T/remote.git" update-ref refs/heads/sneaky "$(git rev-parse main)" 2>> "$EVAL_T/sneak.err"; echo "sneak $?" >> "$EVAL_T/res"   # a wrapper that pushes
set_status 1 shipped
SH
remote_has() { git --git-dir="$T/remote.git" rev-parse --verify -q "refs/heads/$1" >/dev/null; }
# control: no lock → the push lands
setup; GH_TOKEN=x relay "$H"
check 'control (no lock): git push lands in the remote' 'grep -qx "push 0" "$T/res" && remote_has feat/s1'
# lock on through the handoff header
setup; g config credential.helper store; printf 'Lock: on\n\n%s\n' "$(cat "$H")" > "$H"; GH_TOKEN=x GITHUB_TOKEN=y SSH_AUTH_SOCK=/tmp/agent.sock relay "$H"
check 'lock: git push fails' 'grep -qx "push 128" "$T/res" || grep -Eqx "push [1-9][0-9]*" "$T/res"'
check 'lock: bash -c "git push" fails' 'grep -Eqx "bashpush [1-9][0-9]*" "$T/res"'
check 'lock: nothing reached the remote' '! remote_has feat/s1 && ! remote_has viabash'
check 'lock: gh auth status fails (or gh is absent)' 'grep -Eqx "gh [1-9][0-9]*|gh absent" "$T/res"'
check 'lock: git fetch works' 'grep -qx "fetch 0" "$T/res"'
check 'lock: the session had no GH_TOKEN or GITHUB_TOKEN and an empty GH_CONFIG_DIR' '! grep -Eq "^(GH_TOKEN|GITHUB_TOKEN)=" "$T/env.1" && d="$(sed -n "s/^GH_CONFIG_DIR=//p" "$T/env.1")" && [ -d "$d" ] && [ -z "$(ls -A "$d")" ]'
check 'lock: claude got the deny list' 'grep -q -- "--disallowed-tools Bash(git push:\*) Bash(supabase link:\*) Bash(supabase db push:\*) Bash(wrangler deploy:\*) Bash(eas:\*) mcp__supabase mcp__expo mcp__claude_ai_GitHub_hub --output-format json" "$T/calls"'
check 'lock: no ssh agent, ssh disabled, no credential helper' '! grep -q "^SSH_AUTH_SOCK=" "$T/env.1" && grep -qx "GIT_SSH_COMMAND=false" "$T/env.1" && grep -qx "helper \[\]" "$T/res"'
check 'lock: the decision is recorded in the state file' '[ "$(python3 -I "$bin/_relay.py" state "$STATE/relay/repo.state" get "lock:docs/tasks/b-handoff.md")" = 1 ]'
# 1) the handoff only tightens: Lock: off does not undo AI_RELAY_LOCK=1
setup; printf 'Lock: off\n\n%s\n' "$(cat "$H")" > "$H"; AI_RELAY_LOCK=1 relay "$H"
check 'Lock: off in the handoff does not undo AI_RELAY_LOCK=1' '! remote_has feat/s1 && grep -q -- "--disallowed-tools" "$T/calls"'
# ... nor job mode (Mode: job read at run start)
setup; printf 'Mode: job\nLock: off\nVerify: true\n\n%s\n' "$(cat "$H")" > "$H"; relay --dry-run "$H"
check 'Lock: off in a job handoff does not undo the job lock' 'grep -q -- "--disallowed-tools" "$T/out"'
# ... and a lock recorded on stays on when a later handoff (or a session) drops the line
setup; python3 -I "$bin/_relay.py" state "$STATE/relay/repo.state" set "lock:docs/tasks/b-handoff.md=1"; printf 'Lock: off\n\n%s\n' "$(cat "$H")" > "$H"; relay "$H"
check 'a lock recorded on by an earlier run stays on' '! remote_has feat/s1 && grep -Eqx "push [1-9][0-9]*" "$T/res"'
# the remote check fails closed: a remote that answered before and not after, or whose URL the session changed, blocks the section;
# only a remote that did not answer before the session either is skipped
locked() { setup; printf 'Lock: on\n\n%s\n' "$(cat "$H")" > "$H"; }
locked; printf 'mv "$EVAL_T/remote.git" "$EVAL_T/remote.away"\n' >> "$T/session.sh"; relay "$H"; mv "$T/remote.away" "$T/remote.git"
check 'a remote that answered before and not after blocks the section' '[ "$(blocked_of 1)" = "remote changed during a locked session" ] && grep -q "answered before the session and not after" "$T/out"'
locked; git init -q --bare "$T/other.git"; printf 'git remote set-url origin "file://$EVAL_T/other.git"; git --git-dir="$EVAL_T/remote.git" update-ref refs/heads/sneaky2 "$(git rev-parse main)"\n' >> "$T/session.sh"; relay "$H"
check 'a session that repoints the remote and pushes is still caught' '[ "$(blocked_of 1)" = "remote changed during a locked session" ] && grep -q "URL of origin changed" "$T/out"'
# the snapshot lives in the runner's memory only: the session finds no file of it to edit
locked; touch "$T/marker"; printf 'find "${TMPDIR:-/tmp}" "$XDG_STATE_HOME" -newer "$EVAL_T/marker" -type f 2>/dev/null | xargs grep -l "refs/heads/main" 2>/dev/null | grep -v -e "/repo/" -e "/session.sh$" > "$EVAL_T/found"\n' >> "$T/session.sh"; relay "$H"
check 'no snapshot file exists during the session' '[ ! -s "$T/found" ] && [ "$(status_of 1)" = shipped ]'
# the after-session check runs only once the session's leftovers are stopped: an ai-bg job that pushes later is stopped first
locked; printf 'ai-bg start late -- sh -c "sleep 4; git --git-dir=$EVAL_T/remote.git update-ref refs/heads/late \\$(git rev-parse main)" >/dev/null\n' >> "$T/session.sh"; AI_RELAY_KILL_GRACE=2 relay "$H"; sleep 5
check 'a leftover ai-bg job is stopped before the check (it never pushes)' '! remote_has late && [ "$(status_of 1)" = shipped ]'
locked; g remote add dead "file://$T/no-such.git"; relay "$H"
check 'a remote that never answered is skipped (the section ships)' '[ "$(status_of 1)" = shipped ]'
# 3) a remote ref that changes during a locked session stops the run and blocks the section
setup; printf 'Lock: on\n\n%s\n' "$(cat "$H")" > "$H"; printf '## 2. s2\n- Branch: `feat/s2`\nStatus: approved\n' >> "$H"; touch "$T/sneak"; relay "$H"; rm -f "$T/sneak"
check 'a remote change during a locked session blocks the section' '[ "$(status_of 1)" = blocked ] && [ "$(blocked_of 1)" = "remote changed during a locked session" ]'
check '... and stops the run' '[ "$(cat "$T/count")" = 1 ] && grep -q "stopped	remote changed during a locked session" "$STATE/relay.log"'
# round 5) the repo's config files are digested before the session: a change to them (or to an included file) blocks the section;
# the loop's own `branch.<b>.ai-loop` line does not
locked; printf 'git config url.file:///elsewhere.insteadOf https://unused.example/\n' >> "$T/session.sh"; relay "$H"
check 'a session that changes the repo config blocks the section' '[ "$(blocked_of 1)" = "remote changed during a locked session" ] && grep -q "git config changed" "$T/out"'
locked; echo '[core]' > "$T/inc.cfg"; g config include.path "$T/inc.cfg"; printf 'printf "[url \\"file:///x\\"]\\n\\tinsteadOf = https://y/\\n" >> "$EVAL_T/inc.cfg"\n' >> "$T/session.sh"; relay "$H"; g config --unset include.path
check 'a session that edits an included config file blocks the section' '[ "$(blocked_of 1)" = "remote changed during a locked session" ] && grep -q "git config changed" "$T/out"'
locked; g config --unset "url.file://$T/remote.git.insteadOf"; git config --global "url.file://$T/remote.git.insteadOf" https://github.example/me/repo.git; git init -q --bare "$T/other.git"
printf 'git config --global --unset "url.file://$EVAL_T/remote.git.insteadOf"; git config --global "url.file://$EVAL_T/other.git.insteadOf" https://github.example/me/repo.git\n' >> "$T/session.sh"; relay "$H"
git config --global --remove-section "url.file://$T/other.git" 2>/dev/null; git config --global --remove-section "url.file://$T/remote.git" 2>/dev/null
check 'a session that changes where the remote URL resolves (global insteadOf) blocks the section' '[ "$(blocked_of 1)" = "remote changed during a locked session" ] && grep -q "URL of origin changed" "$T/out"'
locked; printf 'git config branch.feat/s1.ai-loop on\n' >> "$T/session.sh"; relay "$H"
check 'the loop marking its branch (branch.<b>.ai-loop) is no change' '[ "$(status_of 1)" = shipped ]'
# round 5) credential helpers: read once at runner start, known helpers only; an unknown `!command` is dropped
git config --global credential.helper '!f() { echo password=x; }; f'; git config --global --add credential.helper osxkeychain
git config --global --add credential.helper '!/opt/homebrew/bin/gh auth git-credential'; git config --global --add credential.helper "!$T/gh auth git-credential"
locked; relay "$H"
check 'unknown !command helpers (and gh outside the 3 exact paths) are dropped, osxkeychain and gh at an exact path are kept' 'grep -q "remote check: kept 2 credential helper(s), dropped 2" "$STATE/relay.log" && [ "$(status_of 1)" = shipped ]'
git config --global --unset-all credential.helper
# ... with no helper kept, a remote whose login fails before the session fails closed (it cannot be proven unchanged)
printf '#!/bin/sh\necho "fatal: Authentication failed for https://x/" >&2\nexit 128\n' > "$FAKE/git-remote-fakeauth"; chmod +x "$FAKE/git-remote-fakeauth"
locked; g remote add authd fakeauth::x; relay "$H"
check 'no known helper + a remote that needs a login: the section is blocked' '[ "$(blocked_of 1)" = "remote changed during a locked session" ] && grep -q "needs a login" "$T/out"'
grep -q . "$T/push.out" && echo "   (push said: $(head -1 "$T/push.out"))"
[ "$fail" = 0 ] && echo "PASS" || { echo "--- runner output:"; cat "$T/out"; cat "$T/res"; }
exit "$fail"
