#!/usr/bin/env bash
# shellcheck disable=SC2329 # the EXIT trap
# Tests for `claude-sessions.sh goto` (prefix+j): repeated presses walk every
# waiting agent in rank order instead of always landing on the most urgent.
# Real tmux on ONE fixed private -L socket with -f /dev/null (never the default
# server). The script's own tmux goes through a shim that records the three
# focus commands (switch-client, select-window, select-pane) instead of running
# them, since the test server has no client to switch.
# Agent panes run a copy of `sleep` named `claude`, so pane_current_command
# reads "claude" (same trick as lib-claude-panes.test.sh).
# Run: bash scripts/.config/scripts/tmux/tests/claude-sessions-goto.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$SELF_DIR/claude-sessions.sh"
FIX="$(mktemp -d -t claude-goto.XXXXXX)"
SOCK="claude-goto-test-sock"
REAL_TMUX="$(command -v tmux)"
LOG="$FIX/focus.log"

mkdir -p "$FIX/bin" "$FIX/stub"
cp "$(command -v sleep)" "$FIX/stub/claude"
cat >"$FIX/bin/tmux" <<EOF
#!/usr/bin/env bash
case "\$1" in
  switch-client|select-window|select-pane) echo "\$*" >>"$LOG"; exit 0 ;;
esac
exec "$REAL_TMUX" -u -L "$SOCK" -f /dev/null "\$@"
EOF
chmod +x "$FIX/bin/tmux"

cleanup() {
  "$REAL_TMUX" -L "$SOCK" kill-server 2>/dev/null || true
  rm -rf "${FIX:?}"
}
trap cleanup EXIT

fail=0
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

rt() { "$REAL_TMUX" -u -L "$SOCK" -f /dev/null "$@"; }

# agent <window name> <title> [@claude_blocked] — a window whose one pane runs
# the claude stub with that title (and marker).
agent() {
  rt new-window -d -t s -n "$1" "$FIX/stub/claude 600"
  rt select-pane -t "s:$1" -T "$2"
  [ -z "${3:-}" ] || rt set -p -t "s:$1" @claude_blocked "$3"
}
win_of() { rt display -p -t "s:$1" '#{window_index}'; }

# press — one prefix+j; prints the pane it focused (empty when none).
press() {
  : >"$LOG"
  PATH="$FIX/bin:$PATH" TMUX=test bash "$SCRIPT" goto >/dev/null 2>&1
  awk '$1 == "select-pane" { print $NF }' "$LOG"
}

rt new-session -d -s s -n base -x 120 -y 30 'sleep 600'

echo "# no waiter"
assert_eq "nothing waiting: no jump" "" "$(press)"

agent a "✳ task a" # waiting (idle at the prompt)
agent b "✳ task b" needs-input
agent c "✳ task c" # waiting
agent w "✳ task w" # working: never a jump target
rt set -p -t s:w @claude_working 1
A="s:$(win_of a).0" B="s:$(win_of b).0" C="s:$(win_of c).0"

echo "# repeated presses walk the waiters"
assert_eq "first press lands on the needs-input agent" "$B" "$(press)"
assert_eq "second press moves on to the first waiting agent" "$A" "$(press)"
assert_eq "third press reaches the other waiting agent" "$C" "$(press)"
assert_eq "fourth press wraps back to the top" "$B" "$(press)"

echo "# a handled agent does not restart the cycle"
rt set -pu -t s:b @claude_blocked # focusing b acknowledged it: now plain waiting
assert_eq "b dropping to waiting keeps the walk going" "$A" "$(press)"
assert_eq "and the walk still reaches c" "$C" "$(press)"

echo "# an agent that stops waiting is skipped"
rt set -p -t s:b @claude_working 1 # b started a new turn
assert_eq "the walk skips b, which is now working" "$A" "$(press)"
rt set -pu -t s:b @claude_working

echo "# a change in the waiter set starts over at the most urgent"
agent d "✳ task d" done
D="s:$(win_of d).0"
assert_eq "a new waiter resets the walk to the top" "$A" "$(press)"
rt set -p -t s:c @claude_blocked needs-input
assert_eq "an agent rising to needs-input resets the walk to it" "$C" "$(press)"
assert_eq "then the walk carries on in rank order" "$A" "$(press)"
assert_eq "through every waiter" "$B" "$(press)"
assert_eq "including the finished one" "$D" "$(press)"

echo "# nobody left"
for w in a b c d; do rt kill-window -t "s:$w"; done
assert_eq "no waiter left: no jump" "" "$(press)"
assert_eq "and the snapshot is cleared" "" "$(rt show -gv @claude_jump_list 2>/dev/null)"

echo
if [ "$fail" -eq 0 ]; then echo "ALL PASSED"; else echo "FAILED"; fi
exit "$fail"
