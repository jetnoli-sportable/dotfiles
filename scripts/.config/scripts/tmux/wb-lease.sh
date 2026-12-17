# wb-lease.sh — resource leases: `wb lease`, `wb leases`, `wb lease cancel`, and the leases.conf parser lease-hook.sh shares.
# shellcheck shell=bash
# Sourced lazily by wb.sh's dispatch (like wb-continue.sh) and by lease-hook.sh,
# so this file only defines functions; nothing runs just by sourcing it.
#
# Resources come from ${XDG_CONFIG_HOME:-~/.config}/wb/leases.conf, never
# committed ($WB_LEASES_CONF overrides the path, so tests never read the real
# one). One line per resource, `#` comments:
#   <resource> slots=<n> mem=<size> max=<minutes> match=<phrase>[,<phrase>...]
# match= takes the rest of the line, so its phrases may hold spaces. A missing
# key takes the default (slots=1, mem=8G, max=30, no match); a resource with no
# match is leased only when called by name. A bad line is skipped with one
# warning on stderr. unit-tests is always defined, with the built-in defaults
# slots=2 mem=8G max=30 match=go test,pytest,make test: they apply when the
# file, or a valid unit-tests line in it, is missing, and a unit-tests line
# takes its missing keys from them.
# shellcheck disable=SC2034  # the WBL_* maps are read by wb.sh and lease-hook.sh

# wb_lease_conf_load — fill WBL_NAMES (conf order, unit-tests last when only
# built in) and the WBL_SLOTS / WBL_MEM / WBL_MAX / WBL_MATCH maps by name.
wb_lease_conf_load() {
  WBL_NAMES=()
  declare -gA WBL_SLOTS=() WBL_MEM=() WBL_MAX=() WBL_MATCH=()
  local conf="${WB_LEASES_CONF:-${XDG_CONFIG_HOME:-$HOME/.config}/wb/leases.conf}"
  local line n=0
  if [ -f "$conf" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      n=$((n + 1))
      _wbl_conf_line "$line" || echo "wb lease: $conf line $n skipped: $_WBL_ERR" >&2
    done <"$conf"
  fi
  [ -n "${WBL_SLOTS["unit-tests"]-}" ] || _wbl_conf_line unit-tests
}

# _wbl_conf_line <line> — add one resource; blank and comment lines add
# nothing. Returns 1 with the reason in _WBL_ERR on a bad line.
_wbl_conf_line() {
  local line="${1%$'\r'}" name rest key val
  local slots=1 mem=8G max=30 match=""
  line="${line%%#*}"
  read -r name rest <<<"$line"
  [ -n "$name" ] || return 0
  if [[ ! $name =~ ^[A-Za-z0-9_-]+$ ]]; then
    _WBL_ERR="resource name '$name' may hold only letters, digits, - and _"
    return 1
  fi
  [ "$name" != unit-tests ] || { slots=2 match="go test,pytest,make test"; }
  if [ -n "${WBL_SLOTS[$name]-}" ]; then
    _WBL_ERR="$name is already defined"
    return 1
  fi
  while [ -n "$rest" ]; do
    if [[ $rest == match=* ]]; then
      match="${rest#match=}"
      match="${match%"${match##*[![:space:]]}"}"
      break
    fi
    read -r key rest <<<"$rest"
    val="${key#*=}"
    case "$key" in
      slots=*)
        [[ $val =~ ^[1-9][0-9]*$ ]] || {
          _WBL_ERR="slots must be a whole number above 0, not '$val'"
          return 1
        }
        slots="$val"
        ;;
      mem=*)
        [[ $val =~ ^[1-9][0-9]*[KMGT]?$ ]] || {
          _WBL_ERR="mem must look like 8G or 512M, not '$val'"
          return 1
        }
        mem="$val"
        ;;
      max=*)
        [[ $val =~ ^[1-9][0-9]*$ ]] || {
          _WBL_ERR="max must be minutes above 0, not '$val'"
          return 1
        }
        max="$val"
        ;;
      *)
        _WBL_ERR="unknown setting '$key' (known: slots= mem= max= match=)"
        return 1
        ;;
    esac
  done
  WBL_NAMES+=("$name")
  WBL_SLOTS[$name]="$slots" WBL_MEM[$name]="$mem" WBL_MAX[$name]="$max" WBL_MATCH[$name]="$match"
}

# wb_lease_state_dir <resource> — print (and create, mode 0700) the
# resource's state dir: its slot lock files, holder info and waiter markers.
wb_lease_state_dir() {
  local root="${XDG_RUNTIME_DIR:-/tmp}/wb-leases"
  [ -n "${XDG_RUNTIME_DIR-}" ] || root="/tmp/wb-leases-$(id -u)"
  (umask 077 && mkdir -p "$root/$1") || return 1
  printf '%s/%s\n' "$root" "$1"
}

# --- wb lease <resource> (-- <cmd...> | --cmd-stdin) --------------------------
# Holds one of the resource's slots for the run: slot-<n>.lock is flock'd for
# as long as this process lives (the kernel frees it if we die), and
# slot-<n>.info (written by tmp+rename) says who holds it. The command runs as
# the capped scope unit wb-lease-<resource>-<session>-<pid>, bound to the
# agent's scope so it stops when the agent does. A waiter leaves a wait-<pid>
# marker and polls every 1-2 s. A slot whose lock is free still counts as held
# while the unit named in its info file is active, so a wrapper killed with
# SIGKILL can't hand its slot on while its run still holds memory.
# WB_LEASE_MAX_SEC (seconds) overrides max= and WB_LEASE_CGROUP the cgroup
# file read for the agent scope; both are for tests.

wb_lease_main() {
  local res="${1-}"
  if [ "$res" = cancel ]; then
    shift
    wb_lease_cancel "$@"
    return
  fi
  if [ -z "$res" ]; then
    echo "usage: wb lease <resource> -- <command...> | wb lease <resource> --cmd-stdin" >&2
    return 2
  fi
  shift
  local -a argv
  case "${1-}" in
    --) shift; argv=("$@") ;;
    --cmd-stdin) local text; text="$(cat; printf x)"; argv=(bash -c "${text%x}") ;;
    *) echo "usage: wb lease <resource> -- <command...> | wb lease <resource> --cmd-stdin" >&2; return 2 ;;
  esac
  [ "${#argv[@]}" -gt 0 ] || { echo "wb lease: no command given" >&2; return 2; }
  wb_lease_conf_load
  [ -n "${WBL_SLOTS[$res]-}" ] || { echo "wb lease: unknown resource $res (resources: ${WBL_NAMES[*]})" >&2; return 2; }
  case ",${WB_LEASE_HELD-}," in *",$res,"*) "${argv[@]}"; return ;; esac
  _wbl_run "$res" "${argv[@]}"
}

_wbl_systemd_ok() {
  command -v systemd-run >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1
}

# _wbl_agent_scope — the wb-agent-*.scope this process runs under, if any.
_wbl_agent_scope() {
  if [ -n "${WB_AGENT_SCOPE-}" ]; then printf '%s\n' "$WB_AGENT_SCOPE"; return; fi
  local cg
  cg="$(sed -n 's|^0::.*/||p' "${WB_LEASE_CGROUP:-/proc/self/cgroup}" 2>/dev/null | head -n 1)"
  case "$cg" in wb-agent-*.scope) printf '%s\n' "$cg" ;; esac
}

# _wbl_session <scope> — the wb session name the agent scope carries
# (wb-agent-<session>-<pid>-<ns>.scope), else "terminal".
_wbl_session() {
  local s="${1%.scope}"
  if [ -n "$s" ]; then
    s="${s#wb-agent-}"
    s="${s%-*}"
    printf '%s\n' "${s%-*}"
  else
    echo terminal
  fi
}

# _wbl_info_get <file> <key> — one key=value field (cmd= is the first line).
_wbl_info_get() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n 1; }

_wbl_unit_active() { [ -n "$1" ] && systemctl --user is-active -q "$1" 2>/dev/null; }

# _wbl_try_slot <dir> <n> — take slot n: on success its lock stays open on
# _WBL_FD. A free lock whose info names a still-active unit is not free.
_wbl_try_slot() {
  local fd
  exec {fd}<>"$1/slot-$2.lock" || return 1
  if flock -n "$fd" && ! _wbl_unit_active "$(_wbl_info_get "$1/slot-$2.info" unit)"; then
    _WBL_FD=$fd _WBL_SLOT=$2
    return 0
  fi
  exec {fd}>&-
  return 1
}

# _wbl_write <file> — stdin to <file> by tmp+rename, so readers never see half.
_wbl_write() { cat >"$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"; }

_wbl_run() {
  local res="$1"; shift
  local dir scope session unit n i start text="$*"
  dir="$(wb_lease_state_dir "$res")" || { echo "wb lease: cannot create the lease state dir" >&2; return 1; }
  scope="$(_wbl_agent_scope)"
  session="$(_wbl_session "$scope")"
  unit="$(printf '%s' "wb-lease-$res-$session" | tr -c 'A-Za-z0-9_-' '-')"
  unit="${unit:0:80}-$$.scope"
  [ "${1-}" = bash ] && [ "${2-}" = -c ] && text="$3"
  n="${WBL_SLOTS[$res]}"
  _WBL_DIR="$dir" _WBL_UNIT="" _WBL_FD="" _WBL_WAIT="$dir/wait-$$"
  trap '_wbl_signal 129' HUP
  trap '_wbl_signal 130' INT
  trap '_wbl_signal 143' TERM
  start="$(date +%s)"
  while :; do
    for ((i = 1; i <= n; i++)); do _wbl_try_slot "$dir" "$i" && break 2; done
    [ -e "$_WBL_WAIT" ] || printf 'pid=%s\nresource=%s\nsession=%s\nstart=%s\ncmd=%s\n' \
      "$$" "$res" "$session" "$start" "$text" | _wbl_write "$_WBL_WAIT"
    sleep "1.$((RANDOM % 10))"
  done
  rm -f "$_WBL_WAIT"
  start="$(date +%s)"

  local -a sr=()
  if _wbl_systemd_ok; then
    _WBL_UNIT="$unit"
    sr=(systemd-run --user --scope --quiet --unit="$unit"
      -p MemoryMax="${WBL_MEM[$res]}" -p MemorySwapMax=0
      -p RuntimeMaxSec="${WB_LEASE_MAX_SEC:-$((WBL_MAX[$res] * 60))}"
      -p TimeoutStopSec=10s -p OOMPolicy=stop)
    [ -z "$scope" ] || sr+=(-p "BindsTo=$scope" -p "After=$scope")
    sr+=(--)
  else
    echo "wb lease: systemd-run is unavailable; running $res without its caps" >&2
  fi
  printf 'unit=%s\npid=%s\nresource=%s\nsession=%s\nstart=%s\ncmd=%s\n' \
    "$_WBL_UNIT" "$$" "$res" "$session" "$start" "$text" | _wbl_write "$dir/slot-$_WBL_SLOT.info"

  local rc=0 pid
  export WB_LEASE_HELD="${WB_LEASE_HELD:+$WB_LEASE_HELD,}$res"
  [ -z "$scope" ] || export WB_AGENT_SCOPE="$scope"
  "${sr[@]}" "$@" {_WBL_FD}>&- &
  pid=$!
  wait "$pid" || rc=$?
  _wbl_report "$res" "$rc"
  _wbl_release
  return "$rc"
}

# _wbl_report <resource> <rc> — stop the unit (leftover daemons die with it),
# say in plain words why a capped run stopped, then free the unit's name.
_wbl_report() {
  local unit="$_WBL_UNIT" result
  [ -n "$unit" ] || return 0
  systemctl --user stop "$unit" 2>/dev/null || true
  result="$(systemctl --user show -p Result --value "$unit" 2>/dev/null || true)"
  if [ -e "$_WBL_DIR/cancel-$unit" ]; then
    echo "wb lease: cancelled with wb lease cancel; don't retry unless asked" >&2
  elif [ "$result" = timeout ]; then
    echo "wb lease: stopped: ran past the ${WB_LEASE_MAX_SEC:+${WB_LEASE_MAX_SEC}s}${WB_LEASE_MAX_SEC:-${WBL_MAX[$1]} min} limit for $1" >&2
  elif [ "$result" = oom-kill ]; then
    echo "wb lease: stopped: used more than the ${WBL_MEM[$1]} memory cap for $1" >&2
  elif [ "$2" -gt 128 ]; then
    echo "wb lease: $unit was killed (signal $(($2 - 128))); see journalctl --user -u $unit" >&2
  fi
  systemctl --user reset-failed "$unit" 2>/dev/null || true
  return 0
}

# _wbl_release — drop the holder info and marker, then the lock.
_wbl_release() {
  [ -z "$_WBL_FD" ] || rm -f "$_WBL_DIR/slot-$_WBL_SLOT.info"
  rm -f "$_WBL_WAIT" "$_WBL_DIR/cancel-$_WBL_UNIT"
  [ -z "$_WBL_FD" ] || exec {_WBL_FD}>&-
  _WBL_FD=""
}

# _wbl_signal <rc> — TERM/HUP/INT: stop the run first, so the slot is never
# free while the run still holds memory, then let go and exit.
_wbl_signal() {
  trap '' HUP INT TERM
  if [ -e "$_WBL_DIR/cancel-wait-$$" ]; then
    rm -f "$_WBL_DIR/cancel-wait-$$"
    echo "wb lease: cancelled with wb lease cancel; don't retry unless asked" >&2
  fi
  [ -z "$_WBL_UNIT" ] || [ -z "$_WBL_FD" ] || systemctl --user stop "$_WBL_UNIT" 2>/dev/null || true
  [ -z "$_WBL_UNIT" ] || [ -z "$_WBL_FD" ] || systemctl --user reset-failed "$_WBL_UNIT" 2>/dev/null || true
  _wbl_release
  exit "$1"
}

# _wbl_live_waiters <dir> — print the wait-<pid> markers whose process lives,
# and drop the rest.
_wbl_live_waiters() {
  local m
  for m in "$1"/wait-*; do
    [ -f "$m" ] || continue
    case "$m" in *.tmp.*) continue ;; esac
    if kill -0 "${m##*/wait-}" 2>/dev/null; then printf '%s\n' "$m"; else rm -f "$m"; fi
  done
}

# wb_lease_free_slot <resource> — 0 when a slot is free and no one waits for
# one (what the lease hook needs to run a call in the foreground). Assumes
# wb_lease_conf_load has run.
wb_lease_free_slot() {
  local dir i fd
  dir="$(wb_lease_state_dir "$1")" || return 1
  [ -z "$(_wbl_live_waiters "$dir")" ] || return 1
  for ((i = 1; i <= ${WBL_SLOTS[$1]:-0}; i++)); do
    exec {fd}<>"$dir/slot-$i.lock" || continue
    if flock -n "$fd" && ! _wbl_unit_active "$(_wbl_info_get "$dir/slot-$i.info" unit)"; then
      exec {fd}>&-
      return 0
    fi
    exec {fd}>&-
  done
  return 1
}

# --- wb leases ----------------------------------------------------------------
# Per resource: each slot whose lock is held (session, the command's first
# line, start and elapsed time, and the cancel command), then each live
# waiter. Holder info shows only while its slot's lock is held.
wb_leases_main() {
  wb_lease_conf_load 2>/dev/null
  local root="${XDG_RUNTIME_DIR:-/tmp}/wb-leases" res dir i fd info lines=() any=0 m
  [ -n "${XDG_RUNTIME_DIR-}" ] || root="/tmp/wb-leases-$(id -u)"
  for res in "${WBL_NAMES[@]}"; do
    dir="$root/$res"
    [ -d "$dir" ] || continue
    lines=()
    for ((i = 1; i <= WBL_SLOTS[$res]; i++)); do
      [ -e "$dir/slot-$i.lock" ] || continue
      exec {fd}<>"$dir/slot-$i.lock" || continue
      if flock -n "$fd"; then exec {fd}>&-; continue; fi
      exec {fd}>&-
      info="$dir/slot-$i.info"
      if [ -f "$info" ]; then
        lines+=("$(_wbl_view_line "  slot $i" "$info" since)    wb lease cancel $(_wbl_info_get "$info" unit)")
      else
        lines+=("  slot $i  starting")
      fi
    done
    while IFS= read -r m; do
      [ -n "$m" ] || continue
      lines+=("$(_wbl_view_line "  waiting" "$m" "waiting since")    wb lease cancel wait-${m##*/wait-}")
    done < <(_wbl_live_waiters "$dir")
    [ "${#lines[@]}" -gt 0 ] || continue
    any=1
    echo "$res (${WBL_SLOTS[$res]} slots)"
    printf '%s\n' "${lines[@]}"
  done
  [ "$any" = 1 ] || echo "no leases"
  grep -qs 'lease-hook\.sh' "$HOME/.claude/settings.json" ||
    echo "The lease hook is not in ~/.claude/settings.json, so agents' test runs are not queued (see claude/README.md)."
  return 0
}

# _wbl_view_line <label> <info-file> <since-word> — label, session, the
# command's first line (cut to 60 chars), start clock and elapsed minutes.
_wbl_view_line() {
  local start cmd now
  start="$(_wbl_info_get "$2" start)"
  cmd="$(_wbl_info_get "$2" cmd)"
  [ "${#cmd}" -le 60 ] || cmd="${cmd:0:57}..."
  now="$(date +%s)"
  printf '%s  %s  %s  %s %s (%sm)' "$1" "$(_wbl_info_get "$2" session)" "$cmd" "$3" \
    "$(date -d "@${start:-$now}" +%H:%M)" "$(((now - ${start:-$now}) / 60))"
}

# --- wb lease cancel <wb-lease-*.scope | wait-<pid>> ----------------------------
# Stops a held run (its wrapper then prints the cancelled line and frees the
# slot) or ends a waiter. Only ids `wb leases` prints are accepted.
wb_lease_cancel() {
  local id="${1-}" root dir info m
  root="${XDG_RUNTIME_DIR:-/tmp}/wb-leases"
  [ -n "${XDG_RUNTIME_DIR-}" ] || root="/tmp/wb-leases-$(id -u)"
  if [[ $id =~ ^wb-lease-[A-Za-z0-9_-]+\.scope$ ]]; then
    for info in "$root"/*/slot-*.info; do
      [ -f "$info" ] || continue
      [ "$(_wbl_info_get "$info" unit)" = "$id" ] || continue
      dir="${info%/*}"
      : >"$dir/cancel-$id"
      systemctl --user stop "$id" 2>/dev/null || true
      echo "wb lease cancel: stopped $id"
      return 0
    done
  elif [[ $id =~ ^wait-[0-9]+$ ]]; then
    for m in "$root"/*/"$id"; do
      [ -f "$m" ] || continue
      kill -0 "${id#wait-}" 2>/dev/null || continue
      : >"${m%/*}/cancel-$id"
      kill -TERM "${id#wait-}"
      echo "wb lease cancel: ended waiter ${id#wait-}"
      return 0
    done
  fi
  echo "wb lease cancel: no lease or waiter '$id' (use an id from wb leases: wb-lease-<...>.scope or wait-<pid>)" >&2
  return 2
}
