#!/usr/bin/env bash
# lib-gh-owner.sh — which GitHub owner a gh command acts on, and what the owner file says about it; sourced by the gh router and risky-command-guard.sh.
#
# Sourced, never run. Functions:
#   gh_owner ARGS...      prints the owner a `gh ARGS...` run from the current
#                         directory acts on, or nothing when it can't be read.
#                         Order: the -R/--repo flag (any spelling), else
#                         `gh api repos/OWNER/...`, else GH_REPO, else the
#                         origin remote of the current directory's repo. A
#                         flag or GH_REPO whose value isn't a plain repo name
#                         (`-R "$X"` seen as the literal `$X`) prints nothing
#                         and stops there: the cwd's owner would be a guess.
#   gh_owner_entry OWNER  prints the owner file's "<token-source>[ own]" for
#                         OWNER (case-insensitive), or nothing when unlisted
#   gh_owner_is_own OWNER succeeds when the owner file marks OWNER `own`
# The owner file is $GH_ROUTER_OWNERS, default ~/.config/gh-router/owners.

_GH_OWNER_RE='^[A-Za-z0-9][A-Za-z0-9-]*$'
_GH_REPO_RE='^[A-Za-z0-9._-]+$'

# _gh_owner_of_repo VALUE — owner from OWNER/REPO, HOST/OWNER/REPO or a URL.
_gh_owner_of_repo() {
  local v="$1" rest
  v="${v%/}"
  v="${v%.git}"
  case "$v" in
    https://* | http://*)
      rest="${v#*://}"
      v="${rest#*/}"
      ;;
  esac
  local IFS=/
  # shellcheck disable=SC2206 # splitting on / is the intent
  local parts=($v)
  case "${#parts[@]}" in
    2) set -- "${parts[0]}" "${parts[1]}" ;;
    3) set -- "${parts[1]}" "${parts[2]}" ;;
    *) return 1 ;;
  esac
  [[ $1 =~ $_GH_OWNER_RE && $2 =~ $_GH_REPO_RE ]] || return 1
  printf '%s\n' "$1"
}

# _gh_owner_of_remote URL — owner from a GitHub remote URL (scp, ssh:// or https).
_gh_owner_of_remote() {
  local u="$1"
  case "$u" in
    *://*) u="${u#*://}" ;;
    *@*:*) u="${u#*@}" ;;
    *) return 1 ;;
  esac
  u="${u#*@}"
  u="${u/://}"
  _gh_owner_of_repo "$u"
}

gh_owner() {
  local a flag="" seen_flag=0 api_path=""
  local first="${1:-}"
  while [ $# -gt 0 ]; do
    a="$1"
    shift
    case "$a" in
      --) break ;;
      -R | --repo)
        seen_flag=1
        flag="${1:-}"
        [ $# -gt 0 ] && shift
        ;;
      --repo=*)
        seen_flag=1
        flag="${a#--repo=}"
        ;;
      -R?*)
        seen_flag=1
        flag="${a#-R}"
        ;;
      repos/* | /repos/*)
        [ "$first" = api ] && [ -z "$api_path" ] && api_path="$a"
        ;;
    esac
  done
  if [ "$seen_flag" = 1 ]; then
    _gh_owner_of_repo "$flag"
    return 0
  fi
  if [ -n "$api_path" ]; then
    api_path="${api_path#/}"
    api_path="${api_path#repos/}"
    a="${api_path%%/*}"
    [[ $a =~ $_GH_OWNER_RE ]] && printf '%s\n' "$a"
    return 0
  fi
  if [ -n "${GH_REPO:-}" ]; then
    _gh_owner_of_repo "$GH_REPO"
    return 0
  fi
  local url
  url="$(git remote get-url origin 2>/dev/null)" || return 0
  _gh_owner_of_remote "$url"
  return 0
}

gh_owner_entry() {
  local want="${1,,}" file="${GH_ROUTER_OWNERS:-$HOME/.config/gh-router/owners}"
  local owner src mark
  [ -n "$want" ] && [ -r "$file" ] || return 0
  while read -r owner src mark _; do
    case "$owner" in '' | '#'*) continue ;; esac
    if [ "${owner,,}" = "$want" ]; then
      printf '%s\n' "$src${mark:+ $mark}"
      return 0
    fi
  done <"$file"
  return 0
}

gh_owner_is_own() {
  local entry
  entry="$(gh_owner_entry "$1")"
  [ "${entry##* }" = own ]
}
