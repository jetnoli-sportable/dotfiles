#!/usr/bin/env bash
# Tests for `wb lease` (wb-lease.sh): slots, caps, reporting, release.
#
# systemd-run and systemctl are stubbed on PATH for most cases: the fake
# systemd-run records its argv and execs the command after `--` (keeping its
# pid, as a real --scope does), and the fake systemctl answers is-active,
# show -p Result, stop and reset-failed from the stub's pid files. The
# real-systemd cases at the end run only where `systemd-run --user` works
# (skipped in the Docker sandbox).
#
# Run: bash scripts/.config/scripts/tmux/tests/wb-lease.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
REAL_PATH="$PATH"

FIXTURE="$(mktemp -d -t wb-lease.XXXXXX)"
# shellcheck disable=SC2317  # run by the EXIT trap
cleanup() {
  [ -d "$FIXTURE/units" ] && for p in "$FIXTURE"/units/*.pid; do
    [ -f "$p" ] && kill -9 "$(cat "$p")" 2>/dev/null
  done
  rm -rf "$FIXTURE"
}
trap cleanup EXIT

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
assert() { # <desc> <ere> <actual>
  if printf '%s' "$3" | grep -qE -- "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected match: $2"
    echo "       got: $3"
    fail=1
  fi
}
refute() { # <desc> <ere> <actual>
  if printf '%s' "$3" | grep -qE -- "$2"; then
    echo "FAIL - $1"
    echo "       unexpected match: $2"
    echo "       got: $3"
    fail=1
  else echo "ok   - $1"; fi
}

BIN="$FIXTURE/bin"
mkdir -p "$BIN" "$FIXTURE/units" "$FIXTURE/home" "$FIXTURE/run" "$FIXTURE/config"
export HOME="$FIXTURE/home" XDG_RUNTIME_DIR="$FIXTURE/run" XDG_CONFIG_HOME="$FIXTURE/config"
export XDG_STATE_HOME="$FIXTURE/state" STUB_DIR="$FIXTURE/units"
export WB_LEASES_CONF="$FIXTURE/leases.conf"
unset TMUX WB_LEASE_HELD WB_AGENT_SCOPE

cat >"$BIN/systemd-run" <<'STUB'
#!/usr/bin/env bash
unit=""
for a in "$@"; do case "$a" in --unit=*) unit="${a#--unit=}" ;; esac; done
printf '%s\n' "$@" >"$STUB_DIR/$unit.argv"
echo "$$" >"$STUB_DIR/$unit.pid"
[ -z "${STUB_RESULT-}" ] || echo "$STUB_RESULT" >"$STUB_DIR/$unit.result"
args=("$@")
for i in "${!args[@]}"; do
  if [ "${args[$i]}" = -- ]; then
    printf '%s\0' "${args[@]:$((i + 1))}" >"$STUB_DIR/$unit.cmd0"
    exec "${args[@]:$((i + 1))}"
  fi
done
exit 1
STUB
cat >"$BIN/systemctl" <<'STUB'
#!/usr/bin/env bash
[ "$1" = --user ] && shift
echo "$*" >>"$STUB_DIR/systemctl.log"
unit="${*: -1}"
pid="$(cat "$STUB_DIR/$unit.pid" 2>/dev/null)"
case "$1" in
  show-environment) exit 0 ;;
  is-active) [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null ;;
  show) cat "$STUB_DIR/$unit.result" 2>/dev/null || echo success ;;
  stop)
    [ -n "$pid" ] && kill "$pid" 2>/dev/null
    while [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; do sleep 0.05; done
    exit 0 ;;
  reset-failed) exit 0 ;;
esac
STUB
chmod +x "$BIN/systemd-run" "$BIN/systemctl"
export PATH="$BIN:$REAL_PATH"

printf '0::/user.slice/app.slice/wb-agent-mysess-123-456.scope\n' >"$FIXTURE/cgroup"
export WB_LEASE_CGROUP="$FIXTURE/cgroup"

lease() { bash "$WB" lease "$@"; }
slots() { printf 'unit-tests slots=%s\n' "$1" >"$WB_LEASES_CONF"; }
units() { find "$STUB_DIR" -name '*.argv' | sed 's|.*/||; s|\.argv$||' | sort; }
reset_units() { rm -f "$STUB_DIR"/*; }
state="$XDG_RUNTIME_DIR/wb-leases/unit-tests"
# lock_free <slot> — 0 when nothing holds the slot's lock.
lock_free() { flock -n "$state/slot-$1.lock" true; }

echo "=== wb-lease.test.sh ==="

# --- caps and binding -------------------------------------------------------
slots 2
out="$(lease unit-tests -- echo hello 2>&1)"
assert_eq "the command runs and its output passes through" "hello" "$out"
u="$(units)"
assert "unit name names resource, session and pid" '^wb-lease-unit-tests-mysess-[0-9]+\.scope$' "$u"
argv="$(cat "$STUB_DIR/$u.argv")"
for p in MemoryMax=8G MemorySwapMax=0 RuntimeMaxSec=1800 TimeoutStopSec=10s OOMPolicy=stop \
  BindsTo=wb-agent-mysess-123-456.scope After=wb-agent-mysess-123-456.scope; do
  assert "systemd-run gets -p $p" "^$p\$" "$argv"
done
assert "systemd-run runs a --user --scope" '--scope' "$argv"
log="$(cat "$STUB_DIR/systemctl.log")"
assert "the unit is stopped after its main process exits" "^stop $u\$" "$log"
assert "the unit's Result is read" "^show -p Result --value $u\$" "$log"
assert "reset-failed frees the name" "^reset-failed $u\$" "$log"
assert_eq "the slot is free and its info gone afterwards" "free none" \
  "$(lock_free 1 && echo free) $(ls "$state"/slot-*.info 2>/dev/null || echo none)"

reset_units
printf '0::/user.slice/user@1000.service/app.slice/tmux-spawn-1.scope\n' >"$FIXTURE/cgroup"
lease unit-tests -- true
refute "no wb-agent scope in the cgroup: no BindsTo" 'BindsTo' "$(cat "$STUB_DIR"/*.argv)"
assert "no wb-agent scope: the session falls back to terminal" '^wb-lease-unit-tests-terminal-[0-9]+\.scope$' "$(units)"
reset_units
WB_AGENT_SCOPE=wb-agent-outer-1-2.scope lease unit-tests -- true
assert "WB_AGENT_SCOPE wins over the cgroup file" '^BindsTo=wb-agent-outer-1-2.scope$' "$(cat "$STUB_DIR"/*.argv)"
printf '0::/user.slice/app.slice/wb-agent-mysess-123-456.scope\n' >"$FIXTURE/cgroup"

reset_units
printf 'unit-tests slots=1 mem=2G max=5\n' >"$WB_LEASES_CONF"
lease unit-tests -- true
assert "conf mem and max reach the unit" 'MemoryMax=2G' "$(cat "$STUB_DIR"/*.argv)"
assert "max is minutes" '^RuntimeMaxSec=300$' "$(cat "$STUB_DIR"/*.argv)"

# --- exit codes and reasons -------------------------------------------------
slots 2
reset_units
lease unit-tests -- bash -c 'exit 3' 2>/dev/null
assert_eq "the command's exit code passes through" "3" "$?"

reset_units
out="$(STUB_RESULT=timeout lease unit-tests -- bash -c 'kill -TERM $$' 2>&1)"
rc=$?
assert_eq "timeout: exit 143 passes through" "143" "$rc"
assert "timeout: plain reason" 'stopped: ran past the 30 min limit for unit-tests' "$out"
reset_units
out="$(STUB_RESULT=oom-kill lease unit-tests -- bash -c 'kill -KILL $$' 2>&1)"
assert "OOM: plain reason" 'stopped: used more than the 8G memory cap for unit-tests' "$out"
reset_units
out="$(lease unit-tests -- bash -c 'kill -KILL $$' 2>&1)"
assert "another kill: names the unit and journalctl" 'journalctl --user -u wb-lease-unit-tests-' "$out"
reset_units
out="$(lease nosuch -- true 2>&1)"
rc=$?
assert "unknown resource is refused" 'unknown resource nosuch' "$out"
assert_eq "unknown resource exits 2" "2" "$rc"

# --- --cmd-stdin runs the text exactly --------------------------------------
reset_units
big="$(head -c 100000 /dev/zero | tr '\0' 'x')"
for text in "printf '%s\n' \"a b\"  'c\$d' \$(echo sub)" $'echo one\necho two\n\n' "echo ${big}"; do
  reset_units
  printf '%s' "$text" | lease unit-tests --cmd-stdin >/dev/null 2>&1
  printf '%s' "$text" >"$FIXTURE/want"
  awk 'BEGIN{RS="\0"; ORS=""} NR==3{print}' "$STUB_DIR"/*.cmd0 >"$FIXTURE/got"
  assert_eq "--cmd-stdin passes the text byte for byte ($(printf '%s' "${text:0:12}" | tr '\n' ' ')...)" same "$(cmp -s "$FIXTURE/want" "$FIXTURE/got" && echo same || echo differs)"
done
reset_units
# shellcheck disable=SC2016  # the text is for the leased bash -c
out="$(printf '%s' 'echo "$(echo nested) $((1+2))"' | lease unit-tests --cmd-stdin 2>&1)"
assert_eq "--cmd-stdin output matches bash -c" "nested 3" "$out"

# --- nested leases ----------------------------------------------------------
reset_units
out="$(WB_LEASE_HELD=other,unit-tests lease unit-tests -- echo straight 2>&1)"
assert_eq "a held resource runs straight through" "straight" "$out"
assert_eq "a held resource starts no unit" "" "$(units)"
reset_units
# shellcheck disable=SC2016  # expanded by the inner bash
out="$(lease unit-tests -- bash "$WB" lease unit-tests -- bash -c 'echo "$WB_LEASE_HELD"' 2>&1)"
assert_eq "a nested lease sees the resource held" "unit-tests" "$out"
assert_eq "a nested lease starts one unit, not two" "1" "$(units | grep -c .)"

# --- slots ------------------------------------------------------------------
slots 2
reset_units
: >"$FIXTURE/starts"
for _ in 1 2 3; do
  lease unit-tests -- bash -c "date +%s.%N >>'$FIXTURE/starts'; sleep 2" &
done
wait
read -r s1 s2 s3 < <(sort -n "$FIXTURE/starts" | tr '\n' ' ')
assert_eq "three runs on two slots: two start together" "yes" "$(awk -v a="$s1" -v b="$s2" 'BEGIN{print (b-a<1)?"yes":"no"}')"
assert_eq "three runs on two slots: the third waits for one to end" "yes" "$(awk -v a="$s1" -v c="$s3" 'BEGIN{print (c-a>=1.9)?"yes":"no"}')"
assert_eq "no waiter markers are left" "" "$(find "$state" -name 'wait-*')"

slots 1
reset_units
bash "$WB" lease unit-tests -- sleep 3 &
holder=$!
for _ in $(seq 50); do [ -n "$(units)" ] && [ -s "$STUB_DIR/$(units).pid" ] && break; sleep 0.1; done
upid="$(cat "$STUB_DIR"/*.pid)"
kill -9 "$holder"
wait "$holder" 2>/dev/null
lease unit-tests -- bash -c "date +%s.%N >'$FIXTURE/waiter'" &
w=$!
sleep 1
assert_eq "a SIGKILLed wrapper's live unit keeps the slot" "no" "$([ -e "$FIXTURE/waiter" ] && echo yes || echo no)"
while kill -0 "$upid" 2>/dev/null; do sleep 0.1; done
dead="$(date +%s.%N)"
wait "$w"
assert_eq "the waiter takes the slot within about 2 s of the unit dying" "yes" \
  "$(awk -v d="$dead" -v s="$(cat "$FIXTURE/waiter")" 'BEGIN{print (s-d<2.5)?"yes":"no"}')"

reset_units
bash "$WB" lease unit-tests -- sleep 30 &
holder=$!
for _ in $(seq 50); do
  [ -n "$(units)" ] && break
  sleep 0.1
done
u="$(units)"
upid="$(cat "$STUB_DIR/$u.pid")"
kill -TERM "$holder"
wait "$holder"
rc=$?
assert_eq "SIGTERM: the wrapper exits 143" "143" "$rc"
assert "SIGTERM: the unit is stopped" "^stop $u\$" "$(cat "$STUB_DIR/systemctl.log")"
assert_eq "SIGTERM: the run is dead" "dead" "$(kill -0 "$upid" 2>/dev/null && echo alive || echo dead)"
assert_eq "SIGTERM: the lock is free and no marker or info is left" "free " \
  "$(lock_free 1 && echo free) $(find "$state" -type f ! -name '*.lock')"

reset_units
lease unit-tests -- bash -c "sleep 30 & echo \$! >'$FIXTURE/daemon'"
assert_eq "a daemon the command leaves behind does not keep the slot" "free" "$(lock_free 1 && echo free)"
kill "$(cat "$FIXTURE/daemon")" 2>/dev/null

# --- wb leases and wb lease cancel ------------------------------------------
leases() { bash "$WB" leases; }
reset_units
rm -rf "$XDG_RUNTIME_DIR/wb-leases"
out="$(leases 2>&1)"
rc=$?
assert "no state dir: says there are no leases" '^no leases' "$out"
assert_eq "no state dir: exit 0" "0" "$rc"
assert "settings without the hook: the closing line names it" 'lease hook is not in ~/.claude/settings.json' "$out"
mkdir -p "$HOME/.claude"
# shellcheck disable=SC2016  # a literal $HOME, as settings.json holds it
printf '{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"$HOME/.config/scripts/tmux/lease-hook.sh"}]}]}}\n' >"$HOME/.claude/settings.json"
refute "settings with the hook: no closing line" 'lease hook is not' "$(leases 2>&1)"

slots 2
reset_units
bash "$WB" lease unit-tests -- sleep 30 2>"$FIXTURE/h1.err" &
h1=$!
printf 'sleep 30 # first line\n# second line\n' | bash "$WB" lease unit-tests --cmd-stdin &
h2=$!
for _ in $(seq 50); do [ "$(units | grep -c .)" = 2 ] && break; sleep 0.1; done
bash "$WB" lease unit-tests -- echo waiter-one >"$FIXTURE/w1.out" 2>&1 &
w1=$!
bash "$WB" lease unit-tests -- echo waiter-two &
w2=$!
for _ in $(seq 50); do [ "$(find "$state" -name 'wait-*' ! -name '*.tmp.*' | grep -c .)" = 2 ] && break; sleep 0.1; done
out="$(leases 2>&1)"
for u in $(units); do
  assert "two held: each run shows its cancel command" "wb lease cancel $u" "$out"
done
assert "two held: the session shows" 'mysess' "$out"
assert "a multi-line command shows its first line" 'sleep 30 # first line' "$out"
refute "a multi-line command hides the rest" 'second line' "$out"
assert "a waiter shows its cancel command" "wb lease cancel wait-$w1" "$out"
assert "a waiter shows when it started waiting" "waiting since [0-9]{2}:[0-9]{2}" "$out"
assert "the second waiter shows too" "wb lease cancel wait-$w2" "$out"

out="$(bash "$WB" lease cancel "wait-$w1" 2>&1)"
wait "$w1"
assert_eq "cancel wait-<pid>: the waiter exits" "143" "$?"
assert_eq "cancel wait-<pid>: its marker is gone" "" "$(find "$state" -name "wait-$w1")"
assert "cancel wait-<pid>: the waiter says it was cancelled" "cancelled with wb lease cancel" "$(cat "$FIXTURE/w1.out")"

u1="$(grep -l "^pid=$h1\$" "$state"/slot-*.info | xargs sed -n 's/^unit=//p')"
out="$(bash "$WB" lease cancel "$u1" 2>&1)"
assert_eq "cancel <unit>: exit 0" "0" "$?"
wait "$h1"
assert "cancel <unit>: the holder prints the cancelled message" "cancelled with wb lease cancel; don't retry unless asked" "$(cat "$FIXTURE/h1.err")"
wait "$w2"
kill "$h2" 2>/dev/null
wait "$h2" 2>/dev/null

for bad in wb-agent-x.scope 'wb-lease-*' wb-lease-nosuch-1.scope wait-999999 bogus; do
  out="$(bash "$WB" lease cancel "$bad" 2>&1)"
  rc=$?
  assert "cancel $bad: refused with a message" 'wb lease cancel: ' "$out"
  assert_eq "cancel $bad: exits non-zero" "2" "$rc"
done

# Stale state: info present but lock free is not held; lock held without
# info yet shows as starting; a dead waiter's marker is not shown.
reset_units
rm -rf "$XDG_RUNTIME_DIR/wb-leases"
mkdir -p "$state"
printf 'unit=wb-lease-unit-tests-old-1.scope\npid=1\nresource=unit-tests\nsession=oldsess\nstart=1\ncmd=old run\n' >"$state/slot-1.info"
flock "$state/slot-2.lock" sleep 30 &
locker=$!
sleep 0.3
printf 'pid=999999\nresource=unit-tests\nsession=ghost\nstart=1\ncmd=ghost run\n' >"$state/wait-999999"
out="$(leases 2>&1)"
refute "info with a free lock: not shown as held" 'oldsess' "$out"
assert "lock held without info: shown as starting" 'starting' "$out"
refute "a dead waiter's marker: not shown" 'ghost' "$out"
assert_eq "a dead waiter's marker is dropped" "" "$(find "$state" -name 'wait-999999')"
kill "$locker"
wait "$locker" 2>/dev/null

# --- systemd-run missing -----------------------------------------------------
NOSD="$FIXTURE/nosd"
mkdir -p "$NOSD"
for t in bash flock sed awk cat mkdir rm mv date sleep id head tr grep seq env basename dirname readlink sort printf mktemp touch ls tmux; do
  p="$(PATH="$REAL_PATH" command -v "$t")" && [ -x "$p" ] && ln -sf "$p" "$NOSD/$t"
done
reset_units
out="$(PATH="$NOSD" bash "$WB" lease unit-tests -- echo uncapped 2>"$FIXTURE/err")"
assert_eq "systemd-run missing: the command still runs" "uncapped" "$out"
assert "systemd-run missing: a warning on stderr" 'without (its )?caps' "$(cat "$FIXTURE/err")"

# --- real systemd -------------------------------------------------------------
export PATH="$REAL_PATH"
unset WB_LEASE_CGROUP
if systemd-run --user --scope --quiet true >/dev/null 2>&1; then
  printf 'unit-tests slots=2 mem=64M max=30\n' >"$WB_LEASES_CONF"
  out="$(WB_LEASE_MAX_SEC=2 bash "$WB" lease unit-tests -- sleep 30 2>&1)"
  rc=$?
  assert_eq "real: timeout exits 143" "143" "$rc"
  assert "real: timeout prints its reason" 'stopped: ran past the' "$out"
  out="$(bash "$WB" lease unit-tests -- python3 -c 'a = bytearray(512 * 1024 * 1024); print(len(a))' 2>&1)"
  rc=$?
  assert_eq "real: memory cap exits 137" "137" "$rc"
  assert "real: memory cap prints its reason" 'stopped: used more than the 64M memory cap for unit-tests' "$out"
  bash "$WB" lease unit-tests -- bash -c "sleep 60 & echo \$! >'$FIXTURE/rdaemon'"
  assert_eq "real: a leftover daemon is dead once wb lease exits" "dead" \
    "$(kill -0 "$(cat "$FIXTURE/rdaemon")" 2>/dev/null && echo alive || echo dead)"
  assert_eq "real: no wb-lease unit is left loaded" "" \
    "$(systemctl --user list-units --all --no-legend --plain "wb-lease-unit-tests-*" 2>/dev/null)"
else
  echo "ok   - (skipped) real-systemd cases: systemd-run --user unavailable"
fi

exit "$fail"
