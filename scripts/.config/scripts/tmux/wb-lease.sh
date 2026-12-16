# shellcheck shell=bash
# wb-lease.sh — resource leases: the leases.conf parser and state dir shared by `wb lease`, `wb leases` and lease-hook.sh.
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
