#!/usr/bin/env bash
set -uo pipefail

LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib-cmd-split.sh"
# shellcheck source=../lib-cmd-split.sh
. "$LIB" || {
  echo "FAIL - cannot source $LIB"
  exit 1
}

fail=0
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
expect() {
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
# an option's value attached to it (-ujet) is not the next word
expect 'terraform/0' 'sudo -ujet terraform apply'
expect 'terraform/0' 'sudo -iujet terraform apply'
expect 'terraform/0' 'sudo -iu jet terraform apply'
expect 'go/0' 'timeout -k5 10 go test'
expect 'go/0' 'nice -n5 go test'
# shellcheck disable=SC2016 # $p is the loop variable, left for the splitter
expect 'for/0 go/0 done/0' 'for p in a b; do go test ./$p; done'
expect 'ssh/0 go/1' "ssh host 'go test'"
expect 'bash/0 go/1' 'bash -c "go test"'
expect 'bash/0 cd/1 go/1 go/1 echo/0' "bash -c 'cd x && go test; go vet' && echo done"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
