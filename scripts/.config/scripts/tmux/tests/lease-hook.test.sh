#!/usr/bin/env bash
# Tests for lease-hook.sh — the PreToolUse hook (matcher Bash) that rewrites an
# agent's go test / pytest / make test call to run through
# `wb.sh lease <resource> --cmd-stdin`.
#
# Payloads are tests/fixtures/hook-payloads/PreToolUse-Bash.json with the
# command (and other tool_input fields) swapped in through jq. Slot state lives
# in a throwaway XDG_RUNTIME_DIR; the conf is a throwaway WB_LEASES_CONF. Needs
# jq and flock.
#
# Run: bash scripts/.config/scripts/tmux/tests/lease-hook.test.sh
set -uo pipefail

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="${HOOK:-$TMUX_DIR/lease-hook.sh}"
FIX="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixtures/hook-payloads/PreToolUse-Bash.json"
ROOT="$(mktemp -d -t lease-hook.XXXXXX)"
stop_jobs() {
  local pids
  pids="$(jobs -p)"
  # shellcheck disable=SC2086 # one pid per word
  [ -z "$pids" ] || kill $pids 2>/dev/null
  wait 2>/dev/null
}
# shellcheck disable=SC2317 # run by the EXIT trap
cleanup() {
  stop_jobs
  rm -rf "$ROOT"
}
trap cleanup EXIT

export XDG_RUNTIME_DIR="$ROOT/run"
mkdir -p "$XDG_RUNTIME_DIR"
export WB_LEASES_CONF="$ROOT/leases.conf"
echo 'unit-tests slots=2 mem=1G max=5 match=go test,pytest,make test' >"$WB_LEASES_CONF"
STATE="$XDG_RUNTIME_DIR/wb-leases/unit-tests"
# The stub records its arguments and stdin, so running the emitted command
# shows exactly what `wb lease` would receive.
export WB_SH="$ROOT/wb-stub.sh"
cat >"$WB_SH" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$ROOT/stub-args"
cat >"$ROOT/stub-stdin"
SH
chmod +x "$WB_SH"
unset WB_LEASE_HELD

fail=0
ok() { echo "ok   - $1"; }
bad() {
  echo "FAIL - $1"
  fail=1
}
[ -x "$HOOK" ] || bad "hook is not executable (Claude Code runs it directly): $HOOK"

# payload <command> [extra tool_input JSON] -> the fixture with them swapped in
payload() {
  jq --arg c "$1" --argjson x "${2:-{\}}" '.tool_input = (.tool_input + {command: $c} + $x)' "$FIX"
}
# run_hook <command> [extra] -> the hook's stdout in OUT, its status in RC
run_hook() {
  OUT="$(payload "$@" | timeout 5 "$HOOK")"
  RC=$?
}
q() { jq -r "$1" <<<"$OUT"; }

# expect_none <label> <command>: exit 0 and no stdout
expect_none() {
  run_hook "$2"
  if [ "$RC" -eq 0 ] && [ -z "$OUT" ]; then ok "no rewrite: $1"; else bad "expected no output (rc $RC): $1: $OUT"; fi
}
# expect_rewrite <label> <command> <fg|bg> [extra]: a rewrite with no
# permissionDecision, wrapping the whole command once
expect_rewrite() {
  local label="$1" c="$2" mode="$3"
  run_hook "$c" "${4:-{\}}"
  if [ "$RC" -ne 0 ] || [ -z "$OUT" ]; then
    bad "expected a rewrite (rc $RC): $label"
    return
  fi
  local bg wrapped
  bg="$(q '.hookSpecificOutput.updatedInput.run_in_background // false')"
  wrapped="$(q '.hookSpecificOutput.updatedInput.command')"
  [ "$(q '.hookSpecificOutput.hookEventName')" = PreToolUse ] || bad "$label: hookEventName"
  [ "$(q '.hookSpecificOutput.permissionDecision // "none"')" = none ] || bad "$label: has a permissionDecision"
  [[ "$wrapped" == "$WB_SH lease unit-tests --cmd-stdin <<'WBLEASE_"* ]] || bad "$label: wrapped as [$wrapped]"
  [ "$(grep -c -- '--cmd-stdin' <<<"$wrapped")" -eq 1 ] || bad "$label: wrapped more than once"
  if [ "$mode" = bg ]; then
    [ "$bg" = true ] || bad "$label: expected run_in_background true, got $bg"
    [[ "$(q '.hookSpecificOutput.additionalContext')" == "Queued for a unit-tests slot"* ]] || bad "$label: no queued context"
  elif [ "$mode" = fg ]; then
    [ "$(q '.hookSpecificOutput.updatedInput | has("run_in_background")')" = false ] || bad "$label: has run_in_background"
  fi
  ok "rewrite ($mode): $label"
}

# --- free slots: foreground --------------------------------------------------
expect_rewrite 'go test' 'go test ./...' fg
expect_rewrite 'pytest' 'pytest -x' fg
expect_rewrite 'make test' 'make test' fg
expect_rewrite 'wrapped by timeout' 'timeout 600 go test ./...' fg
[ "$(q '.hookSpecificOutput.updatedInput.timeout')" = 600000 ] || bad "fixture timeout dropped"

# --- an agent's own fields are kept ------------------------------------------
expect_rewrite 'own run_in_background' 'go test ./...' bg-own '{"run_in_background": true, "timeout": 1234, "description": "my tests"}'
[ "$(q '.hookSpecificOutput.updatedInput.run_in_background')" = true ] || bad "own run_in_background lost"
[ "$(q '.hookSpecificOutput.updatedInput.timeout')" = 1234 ] || bad "timeout lost"
[ "$(q '.hookSpecificOutput.updatedInput.description')" = "my tests" ] || bad "description lost"

# --- chained command: wrapped whole, cd noted --------------------------------
c='cd x && go test ./... | tee log'
expect_rewrite 'cd chain' "$c" fg
[[ "$(q '.hookSpecificOutput.additionalContext')" == *cd* ]] || bad "cd chain: context doesn't mention cd: $(q '.hookSpecificOutput.additionalContext')"
bash -c "$(q '.hookSpecificOutput.updatedInput.command')"
[ "$(cat "$ROOT/stub-stdin")" = "$c" ] || bad "cd chain: stdin differs"
[ "$(cat "$ROOT/stub-args")" = "lease unit-tests --cmd-stdin" ] || bad "cd chain: args $(cat "$ROOT/stub-args")"
run_hook 'go test ./...'
[[ "$(q '.hookSpecificOutput.additionalContext')" != *cd* ]] || bad "plain call mentions cd"

# --- the wrapped text reaches wb lease byte for byte -------------------------
roundtrip() { # <label> <command>
  local wrapped delim
  run_hook "$2"
  wrapped="$(q '.hookSpecificOutput.updatedInput.command')"
  delim="$(head -n1 <<<"$wrapped")"
  delim="${delim##*<<\'}" delim="${delim%\'}"
  [[ "$2" != *"$delim"* ]] || bad "$1: delimiter $delim occurs in the text"
  [[ " $wrapped " != *" wb "* ]] || bad "$1: bare wb word"
  rm -f "$ROOT/stub-stdin"
  bash -c "$wrapped"
  # a heredoc body always ends with a newline
  if cmp -s "$ROOT/stub-stdin" <(printf '%s\n' "$2"); then ok "round trip: $1"; else bad "round trip: $1"; fi
}
# shellcheck disable=SC2016,SC1003 # the $( ), $X and backslashes are text for the hook
roundtrip 'quotes and substitutions' 'go test -run "Test'"'"'A" ./... $(echo x) `pwd` $X \$Y \\'
roundtrip 'newlines and delimiter-like lines' "go test ./...
WBLEASE_X
WBLEASE_
EOF
'WBLEASE_1'
echo done"
big="go test ./... # $(head -c 100000 /dev/zero | tr '\0' a)"
roundtrip '100 KB command' "$big"

# --- every slot held: background ---------------------------------------------
mkdir -p "$STATE"
# the job itself holds the lock, so killing it frees the slot
(flock 9 && exec sleep 60) 9>"$STATE/slot-1.lock" &
(flock 9 && exec sleep 60) 9>"$STATE/slot-2.lock" &
for _ in $(seq 50); do
  flock -n "$STATE/slot-1.lock" true || flock -n "$STATE/slot-2.lock" true || break
  sleep 0.1
done
expect_rewrite 'go test, slots held' 'go test ./...' bg
expect_rewrite 'pytest, slots held' 'pytest -x' bg
expect_rewrite 'make test, slots held' 'make test' bg
stop_jobs

# --- a slot free but a live waiter queued: background ------------------------
sleep 60 &
echo "pid=$!" >"$STATE/wait-$!"
expect_rewrite 'waiter queued' 'go test ./...' bg
stop_jobs
expect_rewrite 'dead waiter ignored' 'go test ./...' fg

# --- unclear: only inside quoted code another program runs -------------------
expect_none 'ssh' "ssh host 'go test'"
expect_none 'watch' 'watch go test'
expect_none 'watch behind a wrapper' 'timeout 60 watch -n 5 go test ./...'
expect_none 'bash -c' 'bash -c "go test"'

# --- only mentions a test command --------------------------------------------
expect_none 'commit message' 'git commit -m "fix go test"'
expect_none 'grep' "grep -r 'go test' ."
expect_none 'echo' 'echo pytest'
expect_none 'heredoc body' "cat > notes.md <<'EOF'
run go test ./... first
EOF"
expect_none 'go vet' 'go vet ./...'

# --- left alone ---------------------------------------------------------------
expect_none 'self-backgrounded' 'go test ./... &'
# shellcheck disable=SC2016
expect_none 'eval' 'eval "$X"'
expect_none 'unterminated quote' 'go test "./...'
expect_none 'wb lease' 'wb lease unit-tests -- go test ./...'
expect_none 'already wrapped' "/x/wb.sh lease unit-tests --cmd-stdin <<'WBLEASE_1'
go test ./...
WBLEASE_1"
OUT="$(payload 'go test ./...' | WB_LEASE_HELD=unit-tests timeout 5 "$HOOK")"
if [ -z "$OUT" ]; then ok "no rewrite: WB_LEASE_HELD"; else bad "WB_LEASE_HELD: $OUT"; fi
OUT="$(payload 'go test ./...' | jq '.tool_name = "Read"' | timeout 5 "$HOOK")"
if [ -z "$OUT" ]; then ok "no rewrite: not Bash"; else bad "not Bash: $OUT"; fi

# --- conf, stdin and env failures: exit 0 within a second ---------------------
within() { # <label> <expect: none|json> <cmd...> (stdin is the payload)
  local label="$1" want="$2" start ms before=$fail
  shift 2
  start="$(date +%s%N)"
  OUT="$("$@")"
  RC=$?
  ms=$((($(date +%s%N) - start) / 1000000))
  [ "$RC" -eq 0 ] || bad "$label: rc $RC"
  [ "$ms" -lt 1000 ] || bad "$label: took ${ms} ms"
  case "$want" in
    none) [ -z "$OUT" ] || bad "$label: output $OUT" ;;
    json) jq -e '.hookSpecificOutput.updatedInput.command' <<<"$OUT" >/dev/null || bad "$label: not a rewrite: $OUT" ;;
  esac
  [ "$fail" != "$before" ] || ok "$label ($want, ${ms} ms)"
}
within 'unparsable stdin' none timeout 5 "$HOOK" <<<'not json go test'
within 'empty stdin' none timeout 5 "$HOOK" </dev/null
# a missing conf leaves the built-in unit-tests resource, as wb lease has
payload 'go test ./...' | within 'missing conf' json env WB_LEASES_CONF="$ROOT/missing.conf" timeout 5 "$HOOK"
printf 'bad line here\nunit-tests slots=x\n' >"$ROOT/bad.conf"
payload 'go test ./...' | within 'malformed conf' json env WB_LEASES_CONF="$ROOT/bad.conf" timeout 5 "$HOOK"
echo 'unit-tests match=' >"$ROOT/nomatch.conf"
payload 'go test ./...' | within 'empty match' none env WB_LEASES_CONF="$ROOT/nomatch.conf" timeout 5 "$HOOK"
payload 'go test ./...' | within 'XDG_RUNTIME_DIR unset' json env -u XDG_RUNTIME_DIR timeout 5 "$HOOK"

# --- prefilter: a non-matching call is fast ----------------------------------
p="$(payload 'ls -la && git status')"
best=999999
for _ in 1 2 3; do
  start="$(date +%s%N)"
  "$HOOK" <<<"$p" >/dev/null
  ms=$((($(date +%s%N) - start) / 1000000))
  [ "$ms" -lt "$best" ] && best=$ms
done
if [ "$best" -lt 50 ]; then ok "prefilter: ${best} ms"; else bad "prefilter took ${best} ms (best of 3)"; fi

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
