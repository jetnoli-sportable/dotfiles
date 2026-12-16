#!/usr/bin/env bash
# tmux-server-scope.sh <server-pid> — move the tmux server into its own
# systemd --user scope with ManagedOOMPreference=avoid.
#
# The server starts inside the Ghostty window's scope, which Ghostty marks
# ManagedOOMMemoryPressure=kill; oomd killing that scope kills every pane.
# avoid, not omit: panes forked after the move are born in this scope, and omit
# would exempt every pane workload from oomd.
#
# Never fails the caller: a server that can't be moved stays where it is, and
# the reason goes to the journal (journalctl --user -t tmux-server-scope).
set -uo pipefail

pid="${1:-}"
[[ "$pid" =~ ^[0-9]+$ ]] || {
  echo "usage: tmux-server-scope.sh <server-pid>" >&2
  exit 2
}

proc="${TMUX_SCOPE_PROC:-/proc}" # tests point this at a fixture tree
cg="$(cat "$proc/$pid/cgroup" 2>/dev/null)" || exit 0
case "$cg" in
  */tmux-server-*.scope) exit 0 ;;
esac

warn() { logger -t tmux-server-scope "tmux server $pid not moved; oomd can still kill it with its window: $1" 2>/dev/null; }

command -v busctl >/dev/null 2>&1 || {
  warn "busctl not found"
  exit 0
}

err="$(busctl --user call org.freedesktop.systemd1 /org/freedesktop/systemd1 \
  org.freedesktop.systemd1.Manager StartTransientUnit 'ssa(sv)a(sa(sv))' \
  "tmux-server-$pid.scope" fail 4 \
  PIDs au 1 "$pid" \
  Description s "tmux server $pid" \
  ManagedOOMPreference s avoid \
  CollectMode s inactive-or-failed \
  0 2>&1 >/dev/null)" || {
  warn "${err:-busctl failed}"
  exit 0
}

# StartTransientUnit only queues the move. Wait for it, so tmux forks its first
# pane after the server has left the window's scope.
for _ in $(seq 1 40); do
  grep -q "/tmux-server-$pid.scope" "$proc/$pid/cgroup" 2>/dev/null && exit 0
  sleep 0.05
done
warn "move still pending after 2s"
exit 0
