# shared by grunt-run / codex-review / ai-limits (bash 3.2 compatible — macOS default bash)
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ai-loop"; mkdir -p "$STATE_DIR/active"
_BIN="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_PY="$(command -v python3 2>/dev/null || echo /usr/bin/python3)"
COOLDOWN="${AI_LIMIT_COOLDOWN:-1800}"        # skip a limited lane this long ONLY when it did not say when it resets (30 min)
STALL_COOLDOWN="${AI_STALL_COOLDOWN:-900}"   # skip a lane this long after it went silent or ran out of time (15 min)
STALL_TIMEOUT="${AI_STALL_TIMEOUT:-300}"     # kill a lane that has produced no output at all for this long
LANE_TIMEOUT="${AI_LANE_TIMEOUT:-1200}"      # kill a lane that is still running after this long, whatever it prints
POLL="${AI_LANE_POLL:-2}"
MAX_SKIP=$(( 8 * 86400 ))                    # never believe a reset further away than this (weekly windows are 7 days)

# Any wording that means "limit", used on the output of a command that has already failed.
LIMIT_RE='rate.?limit|usage.?limit|limit (has been |was )?(reached|exceeded|hit)|hit your (usage|weekly|5-hour)|quota|\b429\b|too many requests|insufficient (balance|credit|funds)|resource.?exhausted|out of credits'
# Only wording that means "this account is out until a reset", used WHILE a command runs. A passing 429 must not match: the CLI retries those itself.
HARD_LIMIT_RE='hit your usage limit|usage_limit_exceeded|usage limit (has been |was )?(reached|exceeded)|UsageLimitError|exceeded retry limit|insufficient (balance|credit|funds)|out of credits|quota (has been |was )?(exceeded|exhausted)|resets in [0-9]'

now() { date +%s; }
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }  # GNU first (fails on macOS → BSD form)
lane_key() { printf '%s/%s.limited' "$STATE_DIR" "$(printf '%s' "$1" | tr '/:' '__')"; }
provider_of() { case "$1" in */*) printf '%s' "${1%%/*}" ;; esac; }
is_limited_msg() { grep -Eiq "$LIMIT_RE" "$1"; }
fmt_clock() { date -r "$1" '+%a %H:%M' 2>/dev/null || date -d "@$1" '+%a %H:%M' 2>/dev/null || echo "?"; }  # BSD first: GNU `date -r` wants a file
fmt_dur() { local s=$1; [ "$s" -lt 0 ] && s=0
  if [ "$s" -ge 86400 ]; then echo "$(( s / 86400 ))d $(( s % 86400 / 3600 ))h"
  elif [ "$s" -ge 3600 ]; then echo "$(( s / 3600 ))h $(( s % 3600 / 60 ))m"
  elif [ "$s" -ge 60 ]; then echo "$(( s / 60 )) min"
  else echo "${s}s"; fi; }

# Prepaid credit ran out ("Insufficient balance. Top up at …", DeepSeek through OpenCode, Nov 2026). No reset comes: mark_limited skips the lane
# for a day, like model_disabled, instead of the 30-min guess that retried it on every review. `ai-limits clear <lane>` after a top-up.
BALANCE_RE='insufficient (balance|credit|funds)|out of credits'
lane_balance() { [ "$(lane_how "$1")" = balance ]; }

# State file per lane: line 1 = epoch until which the lane is skipped, line 2 = how we know (reported | guessed | balance | stalled | timeout | usage-snapshot), line 3 = the lane's own words.
_own_until() { local f u; f="$(lane_key "$1")"; [ -f "$f" ] || { echo 0; return; }
  u="$(sed -n '1p' "$f" | tr -cd '0-9')"; [ -n "$u" ] || u=$(( $(mtime "$f") + COOLDOWN ))   # empty file = written by plugin ≤ 0.3.0
  echo "$u"; }
lane_until() { local u p pu; u="$(_own_until "$1")"; p="$(provider_of "$1")"   # a model is also out while its whole provider is out
  if [ -n "$p" ]; then pu="$(_own_until "$p")"; [ "$pu" -gt "$u" ] && u="$pu"; fi; echo "$u"; }
recently_limited() { [ "$(lane_until "$1")" -gt "$(now)" ]; }
lane_how() { local f; f="$(lane_key "$1")"; [ -f "$f" ] && sed -n '2p' "$f"; }
lane_back() { local u; u="$(lane_until "$1")"; echo "$(fmt_clock "$u") (in $(fmt_dur $(( u - $(now) ))))"; }   # "Tue 14:32 (in 2h 13m)"

# mark_limited <lane> [limit|stalled|timeout|usage-snapshot] [file-with-the-lane's-output | epoch]...
mark_limited() { local lane="$1" kind="${2:-limit}" until="" how why="" n; [ $# -gt 0 ] && shift; [ $# -gt 0 ] && shift; n="$(now)"
  case "$kind" in
    limit) until="$("$_PY" "$_BIN/_limits.py" reset "$@" 2>/dev/null | sed -n '1p' | tr -cd '0-9')"
           why="$(cat "$@" 2>/dev/null | grep -Eio ".{0,80}($HARD_LIMIT_RE).{0,120}" | tail -1)"
           [ -n "$why" ] || why="$(cat "$@" 2>/dev/null | grep -Eio ".{0,80}($LIMIT_RE).{0,120}" | tail -1)"
           if [ -n "$until" ]; then how=reported
           elif cat "$@" 2>/dev/null | grep -Eiq "$BALANCE_RE"; then how=balance; until=$(( n + 86400 ))   # an empty balance stays empty until a top-up
           else how=guessed; until=$(( n + COOLDOWN )); fi ;;
    usage-snapshot) until="$(printf '%s' "${1:-}" | tr -cd '0-9')"; how="$kind"; why="Codex's own usage data shows a window at 100%"; [ -n "$until" ] || until=$(( n + COOLDOWN )) ;;
    *)     until=$(( n + STALL_COOLDOWN )); how="$kind" ;;
  esac
  [ "$until" -gt $(( n + MAX_SKIP )) ] && until=$(( n + MAX_SKIP ))
  printf '%s\n%s\n%s\n' "$until" "$how" "$why" > "$(lane_key "$lane")"; }


# oc_standalone — prints --standalone when this opencode has it (2.x). In 2.x `opencode run` attaches to a shared background service
# (`opencode serve --service`) and the session lives there: killing the client leaves the session editing the worktree. On 5 Oct 2026 an
# abandoned grunt-run session kept editing a test file in assigame-next (anomalyco/opencode #52206, closed "not planned"). --standalone
# gives each call a private server that exits with it, so the watchdog's kill_tree stops the work. 1.x has no service and no flag.
# It also brings back the limit messages: 2.x `--print-logs` prints server logs "only with --standalone" (opencode run --help), so
# under the shared service the watchdog could not see a provider limit on stderr.
# OPENCODE_STANDALONE=0 opts out (back to the shared service). Call it once per script: it runs `opencode run --help`.
oc_standalone() { [ "${OPENCODE_STANDALONE:-1}" = 0 ] && return 0
  opencode run --help 2>&1 | grep -q -- '--standalone' && printf '%s' --standalone; return 0; }

# norm_verdict [file] — the verdict word of a review in upper case (SHIP, NEEDS WORK, BLOCK, READY, REVISE), or nothing. Tolerates case and
# markdown ("**Verdict:** ship"): on 4 Oct 2026 the hook's headless Claude reviews never wrote the exact `VERDICT:` line and all 56 were thrown away.
# Review stamps (0.15.0): what the last full or re-review of a branch saw. One file per branch under $STATE_DIR/stamps:
# tree<TAB>verdict<TAB>epoch<TAB>base<TAB>caller<TAB>round, plus <file>.review with the review text. work_tree is the whole working tree,
# untracked files included (.gitignore respected), written as a git tree object through a temporary index; the real index is never touched.
TAB="$(printf '\t')"
# REVIEW_SLICE=<name> (0.23.0) keys the stamp by branch and slice, so a slice's recheck compares with that slice's review. Empty: the
# branch's single stamp, as before.
stamp_file() { local c b; c="$(common_dir)"
  b="$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse HEAD 2>/dev/null)"; mkdir -p "$STATE_DIR/stamps"
  printf '%s/stamps/%s' "$STATE_DIR" "$(printf '%s|%s%s' "$c" "$b" "${REVIEW_SLICE:+|slice:$REVIEW_SLICE}" | cksum | cut -d' ' -f1)"; }
common_dir() { (cd "${1:-.}" 2>/dev/null && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P); }   # one name for a repo across its worktrees
# tree_minus_tasks <tree-ish> — that tree without docs/tasks/ (0.23.0). codex-review logs it as the reviewed tree, and ai-relay's merge gate
# compares it with the tree of the commit to merge: reviews leave docs/tasks out, and the loop writes run notes there after a review.
tracked_tree() { local idx t; idx="$(mktemp)"; rm -f "$idx"; cp "$(git rev-parse --git-path index 2>/dev/null)" "$idx" 2>/dev/null   # tracked files as they are now
  t="$(GIT_INDEX_FILE="$idx" git add -u -- :/ >/dev/null 2>&1 && GIT_INDEX_FILE="$idx" git write-tree 2>/dev/null)"; rm -f "$idx"; printf '%s' "$t"; }
tree_minus_tasks() { local idx t; idx="$(mktemp)"; rm -f "$idx"
  t="$(GIT_INDEX_FILE="$idx" git read-tree "$1" 2>/dev/null && { GIT_INDEX_FILE="$idx" git rm -r -q -f --cached --ignore-unmatch -- ':/docs/tasks' >/dev/null 2>&1; GIT_INDEX_FILE="$idx" git write-tree 2>/dev/null; })"
  rm -f "$idx"; printf '%s' "$t"; }
work_tree() { local idx t; idx="$(mktemp)"; rm -f "$idx"; cp "$(git rev-parse --git-path index 2>/dev/null)" "$idx" 2>/dev/null
  # docs/tasks/review-notes/ is written by codex-review after the snapshot (0.18.0): left out, or no tree would ever match the stamp again
  t="$(GIT_INDEX_FILE="$idx" git add -A -- :/ >/dev/null 2>&1 && { GIT_INDEX_FILE="$idx" git rm -r -q --cached --ignore-unmatch -- ':/docs/tasks/review-notes' >/dev/null 2>&1; GIT_INDEX_FILE="$idx" git write-tree 2>/dev/null; })"; rm -f "$idx"; printf '%s' "$t"; }
norm_verdict() { grep -iEo 'verdict[*_` ]*:[*_` ]*(ship|needs work|block|ready|revise)' "${1:--}" 2>/dev/null | head -1 | sed -E 's/.*:[*_` ]*//' | tr '[:lower:]' '[:upper:]'; }

# The cheap lane (OpenCode) can be switched off: AI_CHEAP_LANE=off for a shell, `git config ai-loop.cheaplane off` for a clone,
# `git config --global ai-loop.cheaplane off` everywhere (bin/ai-lane sets and shows it). grunt-run then runs the brief on Sonnet in a
# headless Claude session (0.14.2; exit 76 only with --no-claude or when Sonnet fails) and codex-review skips its OpenCode fallbacks.
# The grunt agent passes --no-claude and does the work itself on Sonnet; the implementer stays on Opus for the substantive logic.
cheap_lane_off() { [ "${AI_CHEAP_LANE:-}" = off ] && return 0; [ "$(git ${1:+-C "$1"} config --get ai-loop.cheaplane 2>/dev/null)" = off ]; }

# Status files for the plugin's review-status band (hooks/review-status.tsx): active/<pid>.json while run_lane runs a lane,
# last.json when a tool ends. LANE_DETAIL (set by the caller: the review mode, the grunt agent) rides along.
_json_str() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '; }
lane_status() { printf '{"tool":"%s","lane":"%s","detail":"%s","repo":"%s","started":%s,"pid":%s}\n' \
  "$(_json_str "${1%%:*}")" "$(_json_str "${1#*: }")" "$(_json_str "${LANE_DETAIL:-}")" "$(_json_str "$(basename "$PWD")")" "$(now)" "$$" > "$STATE_DIR/active/$$.json" 2>/dev/null; }
lane_status_clear() { rm -f "$STATE_DIR/active/$$.json"; }
trap 'lane_status_clear' EXIT
note_last() {  # note_last <tool> <lane> <result> <detail>
  printf '{"tool":"%s","lane":"%s","result":"%s","detail":"%s","repo":"%s","finished":%s}\n' \
  "$(_json_str "$1")" "$(_json_str "$2")" "$(_json_str "$3")" "$(_json_str "$4")" "$(_json_str "$(basename "$PWD")")" "$(now)" > "$STATE_DIR/last.json" 2>/dev/null; }

_tree() { local c; for c in $(pgrep -P "$1" 2>/dev/null); do _tree "$c"; done; echo "$1"; }
kill_tree() { local pids; pids="$(_tree "$1")"; kill -TERM $pids 2>/dev/null; sleep 1; kill -KILL $pids 2>/dev/null; wait "$1" 2>/dev/null; return 0; }
_size() { local a b; a="$(wc -c < "$1" 2>/dev/null | tr -d ' ')"; b="$(wc -c < "$2" 2>/dev/null | tr -d ' ')"; echo $(( ${a:-0} + ${b:-0} )); }

# live_limit_seen <out> <err> — true as soon as the running CLI says the account is out.
# Looks at stderr (both CLIs put errors and logs there) and at error events of `codex exec --json` on stdout — never at review text or diff
# lines, which may quote these very phrases (lines starting with space, + or - are skipped for the same reason).
live_limit_seen() {
  grep -E '^[^ +-]' "$2" 2>/dev/null | grep -Eiq "$HARD_LIMIT_RE" && return 0
  grep -E '^\{"type":"(error|turn\.failed)"' "$1" 2>/dev/null | grep -Eiq "$HARD_LIMIT_RE"; }

# failed_on_limit <out> <err> — for a command that has already failed: was a limit the reason? Broad wording on stderr (diff-like lines skipped);
# on stdout only error events, or hard-limit wording when stdout is a short error rather than a review.
failed_on_limit() { grep -E '^[^ +-]' "$2" 2>/dev/null | grep -Eiq "$LIMIT_RE" && return 0
  live_limit_seen "$1" "$2" && return 0
  [ "$(wc -c < "$1" 2>/dev/null | tr -d ' ')" -lt 4000 ] && grep -Eiq "$HARD_LIMIT_RE" "$1" 2>/dev/null; }

# run_lane <label> <out> <err> <command...>
# Runs the command with a watchdog. Returns the command's own exit code, or: 200 = it reported a hard limit while running (killed at once),
# 201 = no output for STALL_TIMEOUT (killed), 202 = still running after LANE_TIMEOUT (killed). Prints a heartbeat on stderr every minute.
run_lane() { local rc; lane_status "$1"; _run_lane "$@"; rc=$?; lane_status_clear; return $rc; }
_run_lane() { local label="$1" out="$2" err="$3"; shift 3
  "$@" >"$out" 2>"$err" </dev/null &
  local pid=$! start n size prev=-1 changed beat; start="$(now)"; changed="$start"; beat="$start"
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$POLL"; n="$(now)"; size="$(_size "$out" "$err")"
    if [ "$size" != "$prev" ]; then prev="$size"; changed="$n"
      if live_limit_seen "$out" "$err"; then kill_tree "$pid"; echo "$label: limit reported after $(( n - start ))s — stopped waiting" >&2; return 200; fi
    fi
    if [ $(( n - changed )) -ge "$STALL_TIMEOUT" ]; then kill_tree "$pid"; echo "$label: silent for $(fmt_dur "$STALL_TIMEOUT") — killed (a CLI retrying a limit in silence looks like this)" >&2; return 201; fi
    if [ $(( n - start )) -ge "$LANE_TIMEOUT" ]; then kill_tree "$pid"; echo "$label: still running after $(fmt_dur "$LANE_TIMEOUT") — killed" >&2; return 202; fi
    if [ $(( n - beat )) -ge 60 ]; then beat="$n"; echo "$label: working, $(fmt_dur $(( n - start ))) so far, last output $(( n - changed ))s ago" >&2; fi
  done
  wait "$pid"; }

# Free OpenCode models (plugin 0.6.0). OPENCODE_FREE_MODELS="opencode-go/<id>-free …" (aliases.zsh) lists models that cost nothing right now;
# grunt-run tries them before GRUNT_MODELS and codex-review before REVIEW_FALLBACK_MODELS. A repo opts out with `git config ai-loop.freelane off`
# (most free models may train on what they are sent). free_models [dir] prints the usable ones: listed, not skipped, repo not opted out.
free_models() { local m
  [ -n "${OPENCODE_FREE_MODELS:-}" ] || return 0
  [ "$(git ${1:+-C "$1"} config --get ai-loop.freelane 2>/dev/null)" = off ] && return 0
  for m in $OPENCODE_FREE_MODELS; do recently_limited "$m" || printf '%s ' "$m"; done; }
# cli_rejected <err> — the installed CLI refused the command line itself (a flag removed in an upgrade): every model would fail the same way,
# so callers stop trying models and say so instead of skipping them as if they were down. A variant the model does not have counts too
# (0.22.12): on 25 Nov 2026 GRUNT_VARIANT=xhigh failed every model with "Variant unavailable for opencode-go/deepseek-v4.1-flash: xhigh".
# codex-review retries such a model without the variant first, so it never reaches this check with that message.
cli_rejected() { grep -Eiq 'unrecognized (flag|option|argument)|unknown (flag|option)|unexpected argument|variant unavailable' "$1" 2>/dev/null; }
# model_disabled <err> — the account has no access to this model (disabled in the OpenCode account, retired id): skip it for a day and say so,
# instead of retrying it on every call (seen 1 and 3 Oct 2026: glm-5.3 "Model access is disabled", fledge-alpha "Model unavailable").
model_disabled() { grep -Eiq 'model access is disabled|model unavailable|model not found|unknown model|no such model' "$1" 2>/dev/null; }
variant_unavailable() { grep -Eiq 'variant unavailable' "$1" 2>/dev/null; }
mark_disabled() { printf '%s\n%s\n%s\n' "$(( $(now) + 86400 ))" disabled "not available to this account — remove it from GRUNT_MODELS / REVIEW_FALLBACK_MODELS / OPENCODE_FREE_MODELS, or enable it in OpenCode" > "$(lane_key "$1")"; }
is_free() { case " ${OPENCODE_FREE_MODELS:-} " in *" $1 "*) return 0 ;; esac; return 1; }
