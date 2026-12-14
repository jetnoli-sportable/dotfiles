#!/usr/bin/env bash
# Entrypoint for the wb-tests image: run a command inside a tmux pane so it sees $TMUX.
set -uo pipefail

if [ "${1:-}" = "--inner" ]; then
  shift
  log="$1" rc_file="$2"; shift 2
  setsid -w "$@" < /dev/null > "$log" 2>&1
  echo "$?" > "$rc_file"
  exit 0
fi

[ $# -gt 0 ] || { echo "usage: in-tmux.sh <command> [args...]" >&2; exit 2; }

run_dir="$(mktemp -d -t wb-tests-run.XXXXXX)"
log="$run_dir/out" rc_file="$run_dir/rc"
: > "$log"

tmux new-session -d -s wb-tests-host "$0" --inner "$log" "$rc_file" "$@" || exit 1
while [ ! -s "$rc_file" ] && tmux has-session -t =wb-tests-host 2>/dev/null; do sleep 1; done &
waiter=$!
tail -n +1 -f "$log" --pid="$waiter"
wait "$waiter"

if [ ! -s "$rc_file" ]; then
  echo "in-tmux.sh: the wrapper's tmux session went away before the command finished" >&2
  exit 1
fi
exit "$(cat "$rc_file")"
