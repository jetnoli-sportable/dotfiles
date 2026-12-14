#!/usr/bin/env bash
# Coverage for tmux-server-scope.sh: the busctl call it makes to move the tmux
# server into an oomd-omitted scope, and the cases where it must do nothing.
# busctl is stubbed on PATH and /proc is a fixture tree (TMUX_SCOPE_PROC), so
# no systemd --user manager is needed. The last scenario uses the real user
# manager when there is one, and skips otherwise.
#
# Run: bash scripts/.config/scripts/tmux/tests/tmux-server-scope.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/tmux-server-scope.sh"
T="$(mktemp -d -t tmux-server-scope.XXXXXX)"
cleanup() { rm -rf "$T"; }
trap cleanup EXIT

fail=0
ok() { echo "ok - $1"; }
bad() {
  echo "FAIL - $1"
  fail=1
}

mkdir -p "$T/bin" "$T/proc/4242" "$T/proc/4343"
cat >"$T/bin/busctl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"$T/busctl.args"
EOF
chmod +x "$T/bin/busctl"
echo '0::/user.slice/user-1000.slice/user@1000.service/app.slice/app-ghostty-surface-transient-1.scope' >"$T/proc/4242/cgroup"
echo '0::/user.slice/user-1000.slice/user@1000.service/app.slice/tmux-server-4343.scope' >"$T/proc/4343/cgroup"

run() { PATH="$T/bin:$PATH" TMUX_SCOPE_PROC="$T/proc" bash "$SCRIPT" "$@"; }

# 1. A server in the Ghostty window's scope is moved, with omit set.
rm -f "$T/busctl.args"
run 4242
rc=$?
args="$(tr '\n' ' ' <"$T/busctl.args" 2>/dev/null)"
[[ $rc -eq 0 ]] && ok "exits 0 after moving" || bad "exit $rc after moving"
[[ "$args" == *"StartTransientUnit"*"tmux-server-4242.scope"* ]] && ok "names the scope after the pid" || bad "scope name: $args"
[[ "$args" == *"PIDs au 1 4242 "* ]] && ok "adopts the server pid" || bad "PIDs: $args"
[[ "$args" == *"ManagedOOMPreference s omit "* ]] && ok "sets ManagedOOMPreference=omit" || bad "omit: $args"

# 2. Already in its scope (a config reload): no call.
rm -f "$T/busctl.args"
run 4343
[[ ! -e "$T/busctl.args" ]] && ok "no-op when already in its scope" || bad "called busctl on reload"

# 3. Process gone: no call, exit 0.
rm -f "$T/busctl.args"
run 9999
rc=$?
[[ $rc -eq 0 && ! -e "$T/busctl.args" ]] && ok "quiet when the pid is gone" || bad "pid gone: rc=$rc"

# 4. Bad argument: usage error.
run abc 2>/dev/null
rc=$?
[[ $rc -eq 2 ]] && ok "rejects a non-numeric pid" || bad "non-numeric pid gave $rc"

# 5. busctl failing (no user manager) is not an error.
printf '#!/usr/bin/env bash\nexit 1\n' >"$T/bin/busctl"
run 4242
rc=$?
[[ $rc -eq 0 ]] && ok "fails open when busctl fails" || bad "busctl failure gave $rc"

# 6. Live: a real process lands in a real omit scope.
if busctl --user status >/dev/null 2>&1; then
  tail -f /dev/null &
  p=$!
  bash "$SCRIPT" "$p"
  for _ in $(seq 1 50); do
    grep -q "tmux-server-$p.scope" "/proc/$p/cgroup" && break
    sleep 0.1
  done
  if grep -q "tmux-server-$p.scope" "/proc/$p/cgroup"; then
    ok "live: process moved into tmux-server-$p.scope"
    pref="$(systemctl --user show "tmux-server-$p.scope" -p ManagedOOMPreference --value)"
    [[ "$pref" == omit ]] && ok "live: scope has ManagedOOMPreference=omit" || bad "live: preference is '$pref'"
  else
    bad "live: process still in $(cat "/proc/$p/cgroup")"
  fi
  kill "$p" 2>/dev/null
else
  echo "skip - live: no systemd --user manager"
fi

exit $fail
