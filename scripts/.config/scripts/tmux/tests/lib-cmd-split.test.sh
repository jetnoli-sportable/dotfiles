#!/usr/bin/env bash
# Tests for lib-cmd-split.sh — the command splitter shared by
# risky-command-guard.sh and the lease hook. The guard's own suite
# (risky-command-guard.test.sh) covers everything the guard reads from it;
# these cases pin what a second caller reads: each segment's command word and
# whether the segment is top-level or lifted out of quoted code.
#
# Run: bash scripts/.config/scripts/tmux/tests/lib-cmd-split.test.sh
set -uo pipefail

LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib-cmd-split.sh"
# shellcheck source=../lib-cmd-split.sh
. "$LIB" || {
  echo "FAIL - cannot source $LIB"
  exit 1
}

fail=0
# words <command> -> "WORD/LIFTED ..." for every non-empty segment, where WORD
# is first_word of the segment and LIFTED is its seg_lifted entry
words() {
  local i w out=""
  cmd_split "$1"
  for i in "${!segments[@]}"; do
    set -f
    # shellcheck disable=SC2086 # word-splitting the segment is the intent
    w="$(first_word ${segments[i]})"
    set +f
    [ -n "$w" ] && out+="$w/${seg_lifted[i]} "
  done
  printf '%s' "${out% }"
}
expect() { # <expected> <command>
  local got
  got="$(words "$2")"
  if [ "$got" = "$1" ]; then
    echo "ok   - $1: $2"
  else
    echo "FAIL - expected [$1], got [$got]: $2"
    fail=1
  fi
}

expect 'cd/0 go/0 tee/0' 'cd x && go test ./... | tee log'
expect 'git/0' 'git commit -m "fix go test"'
expect 'cat/0 git/0' "cat > notes.md <<'EOF'
run go test ./... first
EOF
git status"
expect 'go/0' 'timeout 60 nice FOO=1 go test'
# shellcheck disable=SC2016 # $p is the loop variable, left for the splitter
expect 'for/0 go/0 done/0' 'for p in a b; do go test ./$p; done'
expect 'ssh/0 go/1' "ssh host 'go test'"
expect 'bash/0 go/1' 'bash -c "go test"'
expect 'bash/0 cd/1 go/1 go/1 echo/0' "bash -c 'cd x && go test; go vet' && echo done"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
