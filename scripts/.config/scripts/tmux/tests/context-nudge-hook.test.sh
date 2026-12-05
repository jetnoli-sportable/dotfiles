#!/usr/bin/env bash
# shellcheck disable=SC2015 # the ok/bad helpers are not if-then-else
# Tests for context-nudge-hook.sh: the PostToolUse nudge to the model and the
# Stop notice to the user, each fired once per session from the statusline cache.
#
# Run: bash scripts/.config/scripts/tmux/tests/context-nudge-hook.test.sh
set -uo pipefail

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$TMUX_DIR/context-nudge-hook.sh"

T="$(mktemp -d)"
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
export CLAUDE_STATUS_CACHE_DIR="$T/cache" XDG_STATE_HOME="$T/state"
unset CLAUDE_CONTEXT_NUDGE_PCT CLAUDE_CONTEXT_NUDGE_MAX_AGE
mkdir -p "$CLAUDE_STATUS_CACHE_DIR"
MARK="$XDG_STATE_HOME/claude/context-nudge"

fail=0
ok()   { echo "ok   - $1"; }
bad()  { echo "FAIL - $1${2:+ ($2)}"; fail=1; }
assert_eq() { [ "$2" = "$3" ] && ok "$1" || bad "$1" "expected [$2], got [$3]"; }

# cache SID PCT [AGE_SECONDS]
cache() { printf '{"context_pct":%s,"ts":%s}' "$2" "$(( $(date +%s) - ${3:-0} ))" >"$CLAUDE_STATUS_CACHE_DIR/$1.json"; }
# run VERB SID [EXTRA_JSON_FIELDS]; sets out and rc
run() { out="$(printf '{"session_id":"%s"%s}' "$2" "${3:+,$3}" | bash "$HOOK" "$1" 2>/dev/null)"; rc=$?; }

# --- post-tool-use ----------------------------------------------------------
cache s1 41
run post-tool-use s1
assert_eq "41%: exit 0" 0 "$rc"
assert_eq "41%: valid JSON, PostToolUse" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"
msg="$(jq -r .hookSpecificOutput.additionalContext <<<"$out" 2>/dev/null)"
case "$msg" in *"40%"*) ok "message names 40%";; *) bad "message names 40%" "$msg";; esac
case "$msg" in *"/wb-continue"*) ok "message names /wb-continue";; *) bad "message names /wb-continue";; esac
run post-tool-use s1
assert_eq "second post-tool-use: nothing" "" "$out"

cache s2 40
run post-tool-use s2
assert_eq "exactly 40 fires" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"
cache s3 39.9
run post-tool-use s3
assert_eq "39.9 silent" "" "$out"
[ ! -e "$MARK/s3.model" ] && ok "39.9 writes no marker" || bad "39.9 writes no marker"

# --- threshold override -----------------------------------------------------
cache s4 35
CLAUDE_CONTEXT_NUDGE_PCT=30 run post-tool-use s4
assert_eq "PCT=30, 35 fires" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"
cache s5 35
CLAUDE_CONTEXT_NUDGE_PCT=abc run post-tool-use s5
assert_eq "PCT=abc, 35 silent" "" "$out"
cache s6 45
CLAUDE_CONTEXT_NUDGE_PCT=abc run post-tool-use s6
assert_eq "PCT=abc, 45 fires" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"

# --- unusable cache ---------------------------------------------------------
run post-tool-use nocache
assert_eq "missing cache: no output" "" "$out"; assert_eq "missing cache: exit 0" 0 "$rc"
echo '{bad' >"$CLAUDE_STATUS_CACHE_DIR/bad.json"
run post-tool-use bad
assert_eq "malformed cache: no output" "" "$out"; assert_eq "malformed cache: exit 0" 0 "$rc"
printf '{"context_pct":"high","ts":%s}' "$(date +%s)" >"$CLAUDE_STATUS_CACHE_DIR/nan.json"
run post-tool-use nan
assert_eq "non-numeric pct: no output" "" "$out"; assert_eq "non-numeric pct: exit 0" 0 "$rc"
cache old 90 400
run post-tool-use old
assert_eq "400s-old cache: no output" "" "$out"; assert_eq "400s-old cache: exit 0" 0 "$rc"

# --- payload guards ---------------------------------------------------------
cache sub 90
run post-tool-use sub '"agent_id":"a1"'
assert_eq "agent_id: no output" "" "$out"
printf '{"context_pct":90,"ts":%s}' "$(date +%s)" >"$T/x.json"
run post-tool-use ../x
assert_eq "session_id ../x: no output" "" "$out"
assert_eq "session_id ../x: nothing written outside" "" "$(find "$T" \( -name '*.model' -o -name '*.user' \) -not -path "$MARK/*")"

# --- stop -------------------------------------------------------------------
cache s7 50
run stop s7
assert_eq "stop: systemMessage present" true "$(jq 'has("systemMessage")' <<<"$out" 2>/dev/null)"
assert_eq "stop: systemMessage only" '["systemMessage"]' "$(jq -c keys <<<"$out" 2>/dev/null)"
run stop s7
assert_eq "second stop: nothing" "" "$out"

# --- markers independent ----------------------------------------------------
cache s8 50
run post-tool-use s8
run stop s8
assert_eq "stop fires after post-tool-use" true "$(jq 'has("systemMessage")' <<<"$out" 2>/dev/null)"
cache s9 50
run stop s9
run post-tool-use s9
assert_eq "post-tool-use fires after stop" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"

# --- read-only state dir ----------------------------------------------------
cache ro 60
chmod 555 "$MARK"
run post-tool-use ro
chmod 755 "$MARK"
assert_eq "read-only state dir: output printed" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<<"$out" 2>/dev/null)"
assert_eq "read-only state dir: exit 0" 0 "$rc"

# --- unknown verb, empty stdin ---------------------------------------------
out="$(echo '{"session_id":"s1"}' | bash "$HOOK" bogus 2>/dev/null)"; rc=$?
assert_eq "unknown verb: no output" "" "$out"; assert_eq "unknown verb: exit 0" 0 "$rc"
out="$(bash "$HOOK" post-tool-use </dev/null 2>/dev/null)"; rc=$?
assert_eq "empty stdin: no output" "" "$out"; assert_eq "empty stdin: exit 0" 0 "$rc"

if [ "$fail" -eq 0 ]; then echo "ALL PASSED"; else echo "FAILED"; fi
exit "$fail"
