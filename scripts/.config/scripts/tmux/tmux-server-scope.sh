#!/usr/bin/env bash
# tmux-server-scope.sh <server-pid> — move the tmux server into its own
# systemd --user scope that systemd-oomd never picks (ManagedOOMPreference=omit).
#
# Why: the server starts inside whatever cgroup launched it, usually a Ghostty
# window's app-ghostty-surface-transient-*.scope. Ghostty marks that scope
# ManagedOOMMemoryPressure=kill, so when its processes stall on memory for 20s
# oomd kills the whole scope: the tmux server dies, every pane closes, and every
# agent exits with it (14 Dec 2026, 27 sessions). The agents already run in
# their own wb-agent-* scopes (the claude() wrapper in zsh/.zshrc); this takes
# the server out of the window's scope too, so a pressure kill costs one agent,
# never all of them. Panes the server forks afterwards are born in the new scope.
#
# tmux.conf runs this with #{pid} at server start and on every reload, so it is
# a no-op when the server is already in its scope. It never fails loudly: with
# no user manager or no busctl the server simply stays where it is.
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

command -v busctl >/dev/null 2>&1 || exit 0

busctl --user call org.freedesktop.systemd1 /org/freedesktop/systemd1 \
  org.freedesktop.systemd1.Manager StartTransientUnit 'ssa(sv)a(sa(sv))' \
  "tmux-server-$pid.scope" fail 4 \
  PIDs au 1 "$pid" \
  Description s "tmux server $pid (kept out of oomd's reach)" \
  ManagedOOMPreference s omit \
  CollectMode s inactive-or-failed \
  0 >/dev/null 2>&1 || exit 0
