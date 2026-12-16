#!/usr/bin/env bash
# Coverage for tmux-server-scope.sh and the tmux.conf line that runs it.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$DIR/tmux-server-scope.sh"
CONF="$(cd "$DIR/../../../.." && pwd)/tmux/.config/tmux/tmux.conf"
T="$(mktemp -d -t tmux-server-scope.XXXXXX)"
live_pid=""
sock="tmux-server-scope-test-$$"
# shellcheck disable=SC2317 # called by the EXIT trap
cleanup() {
  if [[ -n "$live_pid" ]]; then
    kill "$live_pid" 2>/dev/null
    systemctl --user stop "tmux-server-$live_pid.scope" 2>/dev/null
  fi
  tmux -L "$sock" kill-server 2>/dev/null
  rm -rf "$T"
}
trap cleanup EXIT

fail=0
ok() { echo "ok - $1"; }
bad() {
  echo "FAIL - $1"
  fail=1
}

mkdir -p "$T/bin" "$T/proc/4242" "$T/proc/4343" "$T/proc/4444"
cat >"$T/bin/busctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"$T/busctl.args"
for a in "\$@"; do
  [[ "\$a" =~ ^tmux-server-([0-9]+)\.scope$ ]] &&
    echo "0::/user.slice/user-1000.slice/user@1000.service/app.slice/\$a" >"$T/proc/\${BASH_REMATCH[1]}/cgroup"
done
exit 0
EOF
cat >"$T/bin/logger" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >"$T/logger.msg"
EOF
chmod +x "$T/bin/busctl" "$T/bin/logger"
echo '0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-ghostty-surface-transient-1.scope' >"$T/proc/4242/cgroup"
echo '0::/user.slice/user-1000.slice/user@1000.service/app.slice/tmux-server-4343.scope' >"$T/proc/4343/cgroup"

run() { PATH="$T/bin:$PATH" TMUX_SCOPE_PROC="$T/proc" bash "$SCRIPT" "$@"; }

rm -f "$T/busctl.args" "$T/logger.msg"
run 4242
rc=$?
args="$(tr '\n' ' ' <"$T/busctl.args" 2>/dev/null)"
[[ $rc -eq 0 ]] && ok "exits 0 after moving" || bad "exit $rc after moving"
[[ "$args" == *"StartTransientUnit"*"tmux-server-4242.scope"* ]] && ok "names the scope after the pid" || bad "scope name: $args"
[[ "$args" == *"PIDs au 1 4242 "* ]] && ok "adopts the server pid" || bad "PIDs: $args"
[[ "$args" == *"ManagedOOMPreference s avoid "* ]] && ok "sets ManagedOOMPreference=avoid" || bad "avoid: $args"
[[ ! -e "$T/logger.msg" ]] && ok "logs nothing on success" || bad "logged on success: $(cat "$T/logger.msg")"

rm -f "$T/busctl.args"
run 4343
[[ ! -e "$T/busctl.args" ]] && ok "no-op when already in its scope" || bad "called busctl on reload"

echo '0::/user.slice/user-1000.slice/user@1000.service/app.slice/tmux-server-4343.scope' >"$T/proc/4444/cgroup"
rm -f "$T/busctl.args"
run 4444
args="$(tr '\n' ' ' <"$T/busctl.args" 2>/dev/null)"
[[ "$args" == *"tmux-server-4444.scope"* ]] && ok "moves a server born in another server's scope" || bad "server in another server's scope: '$args'"

rm -f "$T/busctl.args"
run 9999
rc=$?
[[ $rc -eq 0 && ! -e "$T/busctl.args" ]] && ok "quiet when the pid is gone" || bad "pid gone: rc=$rc"

run abc 2>/dev/null
rc=$?
[[ $rc -eq 2 ]] && ok "rejects a non-numeric pid" || bad "non-numeric pid gave $rc"

ghostty='0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-ghostty-surface-transient-1.scope'

printf '#!/usr/bin/env bash\nexit 0\n' >"$T/bin/busctl"
echo "$ghostty" >"$T/proc/4242/cgroup"
rm -f "$T/logger.msg"
run 4242
rc=$?
msg="$(cat "$T/logger.msg" 2>/dev/null)"
[[ $rc -eq 0 && "$msg" == *"move still pending"* ]] && ok "logs a move that never lands" || bad "pending move: rc=$rc log='$msg'"

printf '#!/usr/bin/env bash\necho "Failed to connect to bus" >&2\nexit 1\n' >"$T/bin/busctl"
rm -f "$T/logger.msg"
run 4242
rc=$?
[[ $rc -eq 0 ]] && ok "fails open when busctl fails" || bad "busctl failure gave $rc"
msg="$(cat "$T/logger.msg" 2>/dev/null)"
[[ "$msg" == *"-t tmux-server-scope"*"4242 not moved"*"Failed to connect to bus"* ]] &&
  ok "logs why the server wasn't moved" || bad "log line: '$msg'"

if ! busctl --user status >/dev/null 2>&1; then
  echo "skip - live: no systemd --user manager"
  exit $fail
fi

tail -f /dev/null &
live_pid=$!
bash "$SCRIPT" "$live_pid"
if grep -q "tmux-server-$live_pid.scope" "/proc/$live_pid/cgroup"; then
  ok "live: process moved into tmux-server-$live_pid.scope"
  pref="$(systemctl --user show "tmux-server-$live_pid.scope" -p ManagedOOMPreference --value)"
  [[ "$pref" == avoid ]] && ok "live: scope has ManagedOOMPreference=avoid" || bad "live: preference is '$pref'"
  cgdir="/sys/fs/cgroup$(cut -d: -f3 "/proc/$live_pid/cgroup")"
  if python3 -I -c 'import os, sys; os.getxattr(sys.argv[1], "user.oomd_avoid")' "$cgdir" 2>/dev/null; then
    ok "live: cgroup has the user.oomd_avoid xattr"
  else
    bad "live: no user.oomd_avoid xattr on $cgdir"
  fi
else
  bad "live: process still in $(cat "/proc/$live_pid/cgroup")"
fi
kill "$live_pid" 2>/dev/null
systemctl --user stop "tmux-server-$live_pid.scope" 2>/dev/null
live_pid=""

if command -v tmux >/dev/null 2>&1; then
  line="$(grep -E "^run-shell .*tmux-server-scope\.sh" "$CONF")"
  printf '%s\n' "${line//\~\/.config\/scripts\/tmux\/tmux-server-scope.sh/$SCRIPT}" >"$T/tmux.conf"
  tmux -L "$sock" -f "$T/tmux.conf" new-session -d -s t
  spid="$(tmux -L "$sock" display -p '#{pid}')"
  ppid_="$(tmux -L "$sock" display -p -t t '#{pane_pid}')"
  scg="$(cat "/proc/$spid/cgroup")"
  pcg="$(cat "/proc/$ppid_/cgroup")"
  [[ "$scg" == *"tmux-server-$spid.scope" ]] && ok "conf: server moved at start" || bad "conf: server in $scg"
  [[ "$pcg" == "$scg" ]] && ok "conf: first pane is in the server's scope" || bad "conf: first pane in $pcg"
  tmux -L "$sock" kill-server 2>/dev/null
else
  echo "skip - conf: tmux not installed"
fi

exit $fail
