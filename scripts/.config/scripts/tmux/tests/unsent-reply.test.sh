#!/usr/bin/env bash
# lib.sh's tmux_unsent_reply on saved Claude Code screens (tmux capture-pane
# -ep, v2.1.358, words invented): only typed text gives the mark.
#
# Run: bash scripts/.config/scripts/tmux/tests/unsent-reply.test.sh
set -uo pipefail

TESTS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib.sh
. "$TESTS/../lib.sh"

# The "pane" is a fixture name.
tmux_capture_pane() { cat "$TESTS/fixtures/unsent-reply/$1.txt"; }

fail=0
check() { # <fixture> <yes|no>
  local out got=no
  [ -s "$TESTS/fixtures/unsent-reply/$1.txt" ] || { echo "FAIL: no fixture $1"; fail=1; return; }
  out="$(tmux_unsent_reply "$1" 2>&1)" && got=yes
  if [ "$got" = "$2" ] && [ -z "$out" ]; then
    echo "ok: $1: $2"
  else
    echo "FAIL: $1: expected $2 and no output, got $got, output: $out"
    fail=1
  fi
}

check typed yes
check suggestion no
check empty no
check empty-working no   # the prompt character is grey while a turn runs
check permission no
check no-box no

exit "$fail"
