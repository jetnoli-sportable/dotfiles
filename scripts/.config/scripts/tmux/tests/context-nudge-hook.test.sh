#!/usr/bin/env bash
# shellcheck disable=SC2015 # the ok/bad helpers are not if-then-else
set -uo pipefail

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$TMUX_DIR/context-nudge-hook.sh"

T="$(mktemp -d)"
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
export CLAUDE_STATUS_CACHE_DIR="$T/cache" XDG_STATE_HOME="$T/state"
unset CLAUDE_CONTEXT_NUDGE_TOKENS CLAUDE_CONTEXT_NUDGE_BACKSTOP_PCT CLAUDE_CONTEXT_NUDGE_MAX_AGE
mkdir -p "$CLAUDE_STATUS_CACHE_DIR"
MARK="$XDG_STATE_HOME/claude/context-nudge"

fail=0
ok()   { echo "ok   - $1"; }
bad()  { echo "FAIL - $1${2:+ ($2)}"; fail=1; }
assert_eq() { [ "$2" = "$3" ] && ok "$1" || bad "$1" "expected [$2], got [$3]"; }

# cache SID TOKENS [AGE_SECONDS] [PCT]; the percentage defaults to 10, under the backstop
cache() { printf '{"context_tokens":%s,"context_pct":%s,"ts":%s}' "$2" "${4:-10}" "$(( $(date +%s) - ${3:-0} ))" >"$CLAUDE_STATUS_CACHE_DIR/$1.json"; }
# run VERB SID [EXTRA_JSON_FIELDS]; sets out and rc
run() { out="$(printf '{"session_id":"%s"%s}' "$2" "${3:+,$3}" | bash "$HOOK" "$1" 2>/dev/null)"; rc=$?; }
event() { jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null; }

cache s1 310000
run post-tool-use s1
assert_eq "310k tokens: exit 0" 0 "$rc"
assert_eq "310k tokens: valid JSON, PostToolUse" PostToolUse "$(event)"
msg="$(jq -r .hookSpecificOutput.additionalContext <<<"$out" 2>/dev/null)"
case "$msg" in *"300k tokens"*) ok "message names 300k tokens";; *) bad "message names 300k tokens" "$msg";; esac
case "$msg" in *"/wb-continue"*) ok "message names /wb-continue";; *) bad "message names /wb-continue";; esac
run post-tool-use s1
assert_eq "second post-tool-use: nothing" "" "$out"

cache s2 300000
run post-tool-use s2
assert_eq "exactly 300k fires" PostToolUse "$(event)"
cache s3 299999
run post-tool-use s3
assert_eq "299,999 silent" "" "$out"
[ ! -e "$MARK/s3.model" ] && ok "299,999 writes no marker" || bad "299,999 writes no marker"
cache s3b 160000 0 40
run post-tool-use s3b
assert_eq "160k at 40% (the old threshold): silent" "" "$out"

cache s4 250000
CLAUDE_CONTEXT_NUDGE_TOKENS=200000 run post-tool-use s4
assert_eq "TOKENS=200000, 250k fires" PostToolUse "$(event)"
cache s5 250000
CLAUDE_CONTEXT_NUDGE_TOKENS=abc run post-tool-use s5
assert_eq "TOKENS=abc, 250k silent" "" "$out"
cache s6 350000
CLAUDE_CONTEXT_NUDGE_TOKENS=abc run post-tool-use s6
assert_eq "TOKENS=abc, 350k fires" PostToolUse "$(event)"

cache bs1 200000 0 85
run post-tool-use bs1
assert_eq "backstop: 85% under 300k fires" PostToolUse "$(event)"
msg="$(jq -r .hookSpecificOutput.additionalContext <<<"$out" 2>/dev/null)"
case "$msg" in *"85% of the auto-compact window"*) ok "backstop message names the percentage";; *) bad "backstop message names the percentage" "$msg";; esac
cache bs2 200000 0 84.9
run post-tool-use bs2
assert_eq "backstop: 84.9% silent" "" "$out"
cache bs3 200000 0 70
CLAUDE_CONTEXT_NUDGE_BACKSTOP_PCT=70 run post-tool-use bs3
assert_eq "BACKSTOP_PCT=70, 70% fires" PostToolUse "$(event)"
cache bs4 200000 0 84
CLAUDE_CONTEXT_NUDGE_BACKSTOP_PCT=abc run post-tool-use bs4
assert_eq "BACKSTOP_PCT=abc: falls back to 85, 84% silent" "" "$out"
cache bs5 200000 0 86
CLAUDE_CONTEXT_NUDGE_BACKSTOP_PCT=abc run post-tool-use bs5
assert_eq "BACKSTOP_PCT=abc: falls back to 85, 86% fires" PostToolUse "$(event)"
cache bs6 200000 0 90
run stop bs6
msg="$(jq -r .systemMessage <<<"$out" 2>/dev/null)"
case "$msg" in "Context is at 90% of the auto-compact window."*) ok "stop on the backstop alone: message names the percentage";; *) bad "stop on the backstop alone: message names the percentage" "$msg";; esac
printf '{"context_tokens":200000,"context_pct":"high","ts":%s}' "$(date +%s)" >"$CLAUDE_STATUS_CACHE_DIR/nanpct.json"
run post-tool-use nanpct
assert_eq "tokens under threshold, non-numeric pct: no output" "" "$out"; assert_eq "tokens under threshold, non-numeric pct: exit 0" 0 "$rc"
printf '{"context_pct":90,"ts":%s}' "$(date +%s)" >"$CLAUDE_STATUS_CACHE_DIR/oldfmt.json"
run post-tool-use oldfmt
assert_eq "cache with no context_tokens: backstop still fires" PostToolUse "$(event)"
printf '{"context_pct":50,"ts":%s}' "$(date +%s)" >"$CLAUDE_STATUS_CACHE_DIR/oldfmt2.json"
run post-tool-use oldfmt2
assert_eq "cache with no context_tokens, 50%: silent" "" "$out"

run post-tool-use nocache
assert_eq "missing cache: no output" "" "$out"; assert_eq "missing cache: exit 0" 0 "$rc"
echo '{bad' >"$CLAUDE_STATUS_CACHE_DIR/bad.json"
run post-tool-use bad
assert_eq "malformed cache: no output" "" "$out"; assert_eq "malformed cache: exit 0" 0 "$rc"
printf '{"context_tokens":"high","context_pct":"high","ts":%s}' "$(date +%s)" >"$CLAUDE_STATUS_CACHE_DIR/nan.json"
run post-tool-use nan
assert_eq "non-numeric tokens and pct: no output" "" "$out"; assert_eq "non-numeric tokens and pct: exit 0" 0 "$rc"
cache old 900000 400
run post-tool-use old
assert_eq "400s-old cache: no output" "" "$out"; assert_eq "400s-old cache: exit 0" 0 "$rc"

cache sub 900000
run post-tool-use sub '"agent_id":"a1"'
assert_eq "agent_id: no output" "" "$out"
printf '{"context_tokens":900000,"ts":%s}' "$(date +%s)" >"$T/x.json"
run post-tool-use ../x
assert_eq "session_id ../x: no output" "" "$out"
assert_eq "session_id ../x: nothing written outside" "" "$(find "$T" \( -name '*.model' -o -name '*.user' \) -not -path "$MARK/*")"

cache s7 500000
run stop s7
assert_eq "stop: systemMessage present" true "$(jq 'has("systemMessage")' <<<"$out" 2>/dev/null)"
assert_eq "stop: systemMessage only" '["systemMessage"]' "$(jq -c keys <<<"$out" 2>/dev/null)"
run stop s7
assert_eq "second stop: nothing" "" "$out"

cache s8 500000
run post-tool-use s8
run stop s8
assert_eq "stop fires after post-tool-use" true "$(jq 'has("systemMessage")' <<<"$out" 2>/dev/null)"
cache s9 500000
run stop s9
run post-tool-use s9
assert_eq "post-tool-use fires after stop" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"

cache ro 600000
chmod 555 "$MARK"
run post-tool-use ro
chmod 755 "$MARK"
assert_eq "read-only state dir: output printed" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"
assert_eq "read-only state dir: exit 0" 0 "$rc"

out="$(echo '{"session_id":"s1"}' | bash "$HOOK" bogus 2>/dev/null)"; rc=$?
assert_eq "unknown verb: no output" "" "$out"; assert_eq "unknown verb: exit 0" 0 "$rc"
out="$(bash "$HOOK" post-tool-use </dev/null 2>/dev/null)"; rc=$?
assert_eq "empty stdin: no output" "" "$out"; assert_eq "empty stdin: exit 0" 0 "$rc"

cache race 500000
for i in 1 2 3 4 5 6; do
  printf '{"session_id":"race"}' | bash "$HOOK" post-tool-use >"$T/race.$i" 2>/dev/null &
done
wait
assert_eq "six concurrent post-tool-use: one nudge" 1 "$(cat "$T"/race.* | grep -c PostToolUse)"

printf '{"session_id":"sl-1","context_window":{"used_percentage":80,"total_input_tokens":320000},"model":{"display_name":"Opus"}}' \
  | COLUMNS=200 bash "$TMUX_DIR/../../../../claude/.claude/statusline.sh" >/dev/null 2>&1
run post-tool-use sl-1
assert_eq "fires from a cache that statusline.sh wrote" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"

if [ "$fail" -eq 0 ]; then echo "ALL PASSED"; else echo "FAILED"; fi
exit "$fail"
