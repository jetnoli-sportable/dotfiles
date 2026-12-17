#!/usr/bin/env bash
# Claude Code PreToolUse hook (matcher Bash): rewrites an agent's go test / pytest / make test call to run through `wb lease`.
#
# The quoted heredoc passes the text through untouched, and wb.sh is named by
# path because `wb` is a zsh alias that `bash -c` can't see. When no slot is
# free, or someone already waits for one, the call is moved to the background
# so the agent isn't stuck in a queue. The hook only rewrites: it sets no
# permissionDecision, so the normal permission checks (and the risky-command
# guard) still judge the call. Anything unclear (a match only inside quoted
# code another program runs, a self-backgrounded or eval'd command, a syntax
# error) passes untouched. Any failure passes too: no output, exit 0.

payload="$(cat)"
here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
# shellcheck source=wb-lease.sh
. "$here/wb-lease.sh" 2>/dev/null || exit 0
wb_lease_conf_load 2>/dev/null

hit=0
for res in "${WBL_NAMES[@]}"; do
  IFS=, read -ra phrases <<<"${WBL_MATCH[$res]}"
  for p in "${phrases[@]}"; do
    [ -n "$p" ] && [[ $payload == *"$p"* ]] && {
      hit=1
      break 2
    }
  done
done
[ "$hit" = 1 ] || exit 0

command -v jq >/dev/null 2>&1 || exit 0
[ "$(jq -r '.tool_name // empty' <<<"$payload" 2>/dev/null)" = Bash ] || exit 0
command="$(
  jq -r '.tool_input.command // empty' <<<"$payload"
  printf x
)" || exit 0
command="${command%$'\n'x}"
[ -n "$command" ] || exit 0
bash -n -c "$command" 2>/dev/null || exit 0

# shellcheck source=lib-cmd-split.sh
. "$here/lib-cmd-split.sh" 2>/dev/null || exit 0
cmd_split "$command"

amp="$main_text"
for t in '&&' '>&' '<&' '&>' '|&'; do amp="${amp//"$t"/}"; done
[[ $amp == *'&'* ]] && exit 0

matched="" state_cmd=0
for i in "${!segments[@]}"; do
  set -f
  # shellcheck disable=SC2086 # word-splitting the segment is the intent
  set -- ${segments[i]}
  # shellcheck disable=SC2086
  read -ra rest <<<"$(strip_prefixes ${segments[i]})"
  set +f
  [ $# -gt 0 ] || continue
  for ((k = 1; k <= $# - ${#rest[@]}; k++)); do
    case "${!k##*/}" in eval | watch) exit 0 ;; esac
    n=$((k + 1))
    [[ ${!k##*/} == wb || ${!k##*/} == wb.sh ]] && [ "${!n-}" = lease ] && exit 0
  done
  w1="${rest[0]-}" w2="${rest[1]-}"
  w1="${w1##*/}" w1="${w1//\\/}"
  [[ ($w1 == wb || $w1 == wb.sh) && $w2 == lease ]] && exit 0
  [ "${seg_lifted[i]}" = 0 ] || continue
  case "$w1" in cd | pushd | source | . | export) state_cmd=1 ;; esac
  [ -z "$matched" ] || continue
  for res in "${WBL_NAMES[@]}"; do
    IFS=, read -ra phrases <<<"${WBL_MATCH[$res]}"
    for p in "${phrases[@]}"; do
      read -r p1 p2 _ <<<"$p"
      [[ -n $p1 && $w1 == "$p1" ]] || continue
      [ -z "$p2" ] || [ "$w2" = "$p2" ] || continue
      matched="$res"
      break 2
    done
  done
done
[ -n "$matched" ] || exit 0
case ",${WB_LEASE_HELD-}," in *",$matched,"*) exit 0 ;; esac

delim="WBLEASE_$RANDOM$RANDOM"
while [[ $command == *"$delim"* ]]; do delim="WBLEASE_$RANDOM$RANDOM$RANDOM"; done
wb_sh="${WB_SH:-$here/wb.sh}"
wrapped="$wb_sh lease $matched --cmd-stdin <<'$delim'"$'\n'"$command"$'\n'"$delim"

bg=false
wb_lease_free_slot "$matched" 2>/dev/null || bg=true
if [ "$bg" = true ]; then
  context="Queued for a $matched slot with wb lease; it runs in the background and you'll be notified when it finishes."
else
  context="This runs through wb lease $matched, which caps its memory and how many run at once."
fi
[ "$state_cmd" = 0 ] ||
  context+=" It runs in its own shell, so a cd, source or export in it does not carry over to later commands."

jq -c --arg c "$wrapped" --arg ctx "$context" --argjson bg "$bg" '{hookSpecificOutput: {
  hookEventName: "PreToolUse",
  updatedInput: (.tool_input + {command: $c} + (if $bg then {run_in_background: true} else {} end)),
  additionalContext: $ctx}}' <<<"$payload" 2>/dev/null
exit 0
