#!/bin/bash
# The lock's remote check leaves out the refs in AI_RELAY_REMOTE_IGNORE, and only those (mojatable, 14 Dec 2026: a Renovate push
# to origin during a session stopped a job). No model call. Fails on ai-relay without refs_kept.
set -u
R="$(cd "$(dirname "$0")/.." && pwd)/bin/ai-relay"; fail=0
def="$(sed -n '/^REMOTE_IGNORE=/p; /^refs_kept() (/,/done )$/p' "$R")"
[ -n "$def" ] || { echo "FAIL: refs_kept is missing"; exit 1; }
d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT; mkdir -p "$d/refs/heads/renovate"; touch "$d/refs/heads/renovate/x"   # a file the glob must not match
in="$(printf 'a1\tHEAD\nb2\trefs/heads/main\nc3\trefs/heads/renovate/github-actions\nd4\trefs/heads/renovate-not-a-bot\ne5\trefs/heads/relay/x\n')"
out="$(cd "$d" && AI_RELAY_REMOTE_IGNORE='refs/heads/renovate/*' bash -c "$def"$'\n''refs_kept' <<< "$in")"
want="$(printf 'a1\tHEAD\nb2\trefs/heads/main\nd4\trefs/heads/renovate-not-a-bot\ne5\trefs/heads/relay/x')"
[ "$out" = "$want" ] && echo "ok: renovate/* left out, the rest kept" || { echo "FAIL: ignore filter"; diff <(echo "$want") <(echo "$out"); fail=1; }
out="$(cd "$d" && AI_RELAY_REMOTE_IGNORE='' bash -c "$def"$'\n''refs_kept' <<< "$in")"
[ "$out" = "$in" ] && echo "ok: no setting, every ref kept" || { echo "FAIL: default must keep every ref"; fail=1; }
n="$(grep -c 'lsr "${SN_URL\[$i\]}" | refs_kept' "$R")"
[ "$n" = 2 ] && echo "ok: both ls-remote readings go through refs_kept" || { echo "FAIL: $n of 2 ls-remote readings filtered"; fail=1; }
exit $fail
