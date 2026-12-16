#!/usr/bin/env bash
# Tests for the leases.conf parser and state-dir helper in wb-lease.sh
# (wb_lease_conf_load, wb_lease_state_dir).
#
# Run in the Docker sandbox (see tests/Dockerfile):
#   docker run --rm -v "$(pwd)":/repo:ro -w /repo wb-tests \
#     bash scripts/.config/scripts/tmux/tests/wb-lease-conf.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

FIXTURE="$(mktemp -d -t wb-lease-conf.XXXXXX)"
trap 'rm -rf "$FIXTURE"' EXIT

fail=0
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

export HOME="$FIXTURE/home"
export XDG_CONFIG_HOME="$FIXTURE/config"
mkdir -p "$HOME" "$XDG_CONFIG_HOME/wb"

# shellcheck source=wb-lease.sh
source "$SELF_DIR/wb-lease.sh"

# load <conf-text-or-NONE> — run the loader against a fresh conf in a subshell
# and print one line per resource (name slots mem max match), then the
# stderr line count and the stdout of the loader itself.
load() {
  local conf="$FIXTURE/leases.conf"
  rm -f "$conf"
  [ "$1" = NONE ] || printf '%b' "$1" >"$conf"
  (
    export WB_LEASES_CONF="$conf"
    wb_lease_conf_load >"$FIXTURE/out" 2>"$FIXTURE/err"
    for r in "${WBL_NAMES[@]}"; do
      printf '%s|%s|%s|%s|%s\n' "$r" "${WBL_SLOTS[$r]}" "${WBL_MEM[$r]}" "${WBL_MAX[$r]}" "${WBL_MATCH[$r]}"
    done
    printf 'warnings=%s stdout=[%s]\n' "$(grep -c . "$FIXTURE/err")" "$(cat "$FIXTURE/out")"
  )
}

DEFAULT='unit-tests|2|8G|30|go test,pytest,make test'

assert_eq "no file: only the built-in unit-tests" \
  "$DEFAULT
warnings=0 stdout=[]" "$(load NONE)"

assert_eq "only replay slots=1: replay plus the default unit-tests" \
  "replay|1|8G|30|
$DEFAULT
warnings=0 stdout=[]" "$(load 'replay slots=1\n')"

assert_eq "a full unit-tests line replaces the default, match keeps its spaces" \
  "unit-tests|3|4G|10|go test,uv run pytest
warnings=0 stdout=[]" "$(load 'unit-tests slots=3 mem=4G max=10 match=go test,uv run pytest\n')"

assert_eq "a unit-tests line with only slots keeps the other defaults" \
  "unit-tests|1|8G|30|go test,pytest,make test
warnings=0 stdout=[]" "$(load 'unit-tests slots=1\n')"

for bad in 'replay slots=0' 'replay slots=x' 'replay mem=8GB' 'replay max=0' \
  'replay colour=red' 'replay/x slots=1' 'replay oops'; do
  assert_eq "bad line '$bad' is skipped with one warning; the rest loads" \
    "other|2|8G|30|
$DEFAULT
warnings=1 stdout=[]" "$(load "other slots=2\n$bad\n")"
done

assert_eq "a duplicate resource line: the first wins, one warning" \
  "replay|1|8G|30|
$DEFAULT
warnings=1 stdout=[]" "$(load 'replay slots=1\nreplay slots=3\n')"

assert_eq "a bad unit-tests line falls back to the built-in default" \
  "$DEFAULT
warnings=1 stdout=[]" "$(load 'unit-tests slots=many\n')"

assert_eq "CRLF line endings load as if LF" \
  "replay|1|2G|5|
$DEFAULT
warnings=0 stdout=[]" "$(load 'replay slots=1 mem=2G max=5\r\n')"

assert_eq "comments, blank lines and a comment-only file give the default" \
  "$DEFAULT
warnings=0 stdout=[]" "$(load '# leases\n\n   # indented comment\n')"

assert_eq "a trailing comment after a line is allowed" \
  "replay|1|8G|30|
$DEFAULT
warnings=0 stdout=[]" "$(load 'replay slots=1   # the daemon\n')"

# WB_LEASES_CONF set: the real ~/.config/wb/leases.conf is never read.
printf 'secret slots=1\n' >"$XDG_CONFIG_HOME/wb/leases.conf"
assert_eq "WB_LEASES_CONF set: the real conf is not read" \
  "$DEFAULT
warnings=0 stdout=[]" "$(load NONE)"
assert_eq "WB_LEASES_CONF unset: the real conf is read" \
  "secret|1|8G|30|
$DEFAULT" "$( (
    unset WB_LEASES_CONF
    wb_lease_conf_load 2>/dev/null
    for r in "${WBL_NAMES[@]}"; do
      printf '%s|%s|%s|%s|%s\n' "$r" "${WBL_SLOTS[$r]}" "${WBL_MEM[$r]}" "${WBL_MAX[$r]}" "${WBL_MATCH[$r]}"
    done
  ))"

# State dir: under XDG_RUNTIME_DIR, mode 0700, per resource.
export XDG_RUNTIME_DIR="$FIXTURE/run"
mkdir -p "$XDG_RUNTIME_DIR"
d="$(wb_lease_state_dir unit-tests)"
assert_eq "state dir is under XDG_RUNTIME_DIR" "$XDG_RUNTIME_DIR/wb-leases/unit-tests" "$d"
assert_eq "state dir exists with mode 700" "700 700" \
  "$(stat -c %a "$XDG_RUNTIME_DIR/wb-leases") $(stat -c %a "$d")"

exit "$fail"
