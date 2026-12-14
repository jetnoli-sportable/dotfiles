#!/usr/bin/env bash
# wb-continue-hook.sh — the Stop and SessionStart hooks of `wb continue`, and
# the helper the Stop hook starts. A saved session that asked to carry on in a
# fresh context (a request under ${XDG_STATE_HOME:-~/.local/state}/wb/continue/,
# see wb-continue.sh) is restarted here: the same pane, a fresh Claude, handed a
# script-verified copy of the save through `wb continue pickup`.
#
# Wired by the hooks-only wb-continue-hook plugin
# (claude/.claude/skills/wb-continue-hook/hooks/hooks.json, stowed into
# ~/.claude/skills/). Never also wire these in ~/.claude/settings.json: plugin
# and settings hooks both run, so every event would fire twice. WB_CONTINUE_BIN
# overrides where the plugin finds this script (default ~/.config/scripts/tmux).
#   Stop          -> wb-continue-hook.sh hook-stop
#   SessionStart  -> wb-continue-hook.sh hook-session-start
#
#   hook-stop            record the turn's snapshot on this session's request;
#                        for an armed request apply the guards (age, background
#                        work, scheduled jobs, a /decide surface, Jet looking)
#                        and, when all clear, claim it and start the helper
#   hook-session-start   marks the session as hooked (continue/hooked/<id>, which
#                        hook-stop also writes);
#                        a /clear by hand drops the pane's request
#   helper <stem> <id> [release]
#                        run by the tmux server (so it outlives the pane it
#                        respawns): settle, re-check, confirm the pane's Claude,
#                        then restart the pane's shell and type the launch
#                        command, and wait for the fresh Claude's pick-up. The
#                        `release` flag (Jet's own release, KTD11) skips shadow
#                        mode and returns a pane that is busy to `ready`
#   release <task> | --all | --pane <pane-id>
#                        what `wb continue release` runs: the same checks and
#                        restart as the Stop hook path, started by Jet
#
# The hooks run on every turn end of every Claude, so everything before a
# request matches is plain bash: the kill switch, three environment guards, a
# glob and a read loop. No tmux call, no jq, no wb.sh source until a request
# names this session. Always exits 0 and prints nothing.
#
# Files in ${XDG_STATE_HOME:-~/.local/state}/wb:
#   disable-continue   kill switch: the hooks exit at once while it exists
#   continue-live      shadow mode is ON unless this exists: the helper runs
#                      every check, logs "would-restart" and stops short of the
#                      respawn (the key and the picker release are not shadowed)
#
# Tunables (env; the helper reads the tmux server's environment, so set them
# with `tmux set-environment -g`): WB_CONTINUE_MAX_AGE (1800 s an armed request
# may wait), WB_CONTINUE_SETTLE_MS (1500) and WB_CONTINUE_SETTLE_MAX_MS (5000)
# for the idle wait, WB_CONTINUE_PROMPT_TIMEOUT (20 s for the shell to appear),
# WB_CONTINUE_PICKUP_TIMEOUT (120 s for the pick-up), WB_CONTINUE_SESSIONS_DIR
# (Claude's session registry, default ~/.claude/sessions).
set -uo pipefail

WBCH_SRC="${BASH_SOURCE[0]}"
case "$WBCH_SRC" in */*) WBCH_DIR="${WBCH_SRC%/*}" ;; *) WBCH_DIR=. ;; esac
WBCH_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/wb"
WBCH_VERB="${1:-}"

# --- the cheap prefilter (plain bash, no forks) -----------------------------------

# wbch_any_request — true when at least one request file exists.
wbch_any_request() {
  local f
  for f in "$WBCH_STATE"/continue/*/request; do [ -f "$f" ] && return 0; done
  return 1
}

# wbch_find <field> <value> [<task-file>] — sets WBCH_STEM to the first request
# whose `<field>=<value>` line matches exactly (fixed string) and, when a task
# file is given, whose `task_file` is that one (a pane id can name requests of
# several tasks after a tmux restart); false when none does.
wbch_find() {
  local f line hit tf want="${3:-}"
  WBCH_STEM=""
  [ -n "$2" ] || return 1
  for f in "$WBCH_STATE"/continue/*/request; do
    [ -f "$f" ] || continue
    hit=0 tf=""
    while IFS= read -r line || [ -n "$line" ]; do
      [[ "$line" == "$1=$2" ]] && hit=1
      [[ "$line" == task_file=* ]] && tf="${line#task_file=}"
    done <"$f"
    [ "$hit" = 1 ] || continue
    [ -z "$want" ] || [ "$tf" = "$want" ] || continue
    f="${f%/request}"
    WBCH_STEM="${f##*/}"
    return 0
  done
  return 1
}

case "$WBCH_VERB" in
  hook-stop | hook-session-start)
    exec >/dev/null 2>&1
    [ "${CLAUDE_CODE_SESSION_ATTENDED:-}" = 0 ] && exit 0
    case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk*) exit 0 ;; esac
    [ -n "${TMUX_PANE:-}" ] || exit 0
    WBCH_INPUT="" WBCH_SID=""
    [ -t 0 ] || IFS= read -r -d '' WBCH_INPUT || true # builtin: no fork
    [[ "$WBCH_INPUT" =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9._-]+)\" ]] && WBCH_SID="${BASH_REMATCH[1]}"
    # Before the request check, on both events: `wb continue arm` reads this to
    # tell a session that loaded the hook from one started before it existed.
    # Stop writes it too, so sessions already running when the hook gained it
    # count after one turn end, and a long-lived session's mark stays fresh.
    if [ -n "$WBCH_SID" ]; then
      [ -d "$WBCH_STATE/continue/hooked" ] || mkdir -p "$WBCH_STATE/continue/hooked"
      : >"$WBCH_STATE/continue/hooked/$WBCH_SID"
    fi
    # The kill switch comes after the mark, so a session started while it was on
    # still reads as hooked once it is lifted.
    [ -e "$WBCH_STATE/disable-continue" ] && exit 0
    wbch_any_request || exit 0
    if [ "$WBCH_VERB" = hook-stop ]; then
      wbch_find session_id "$WBCH_SID" || exit 0
    else
      [[ "$WBCH_INPUT" =~ \"source\"[[:space:]]*:[[:space:]]*\"clear\" ]] || exit 0
      wbch_find pane "$TMUX_PANE" || exit 0
    fi
    ;;
  helper) exec >/dev/null 2>&1 ;;
  release) ;; # Jet's own action: no kill switch, no hook guards, prints its result
  *) exit 0 ;;
esac

# wb.sh needs bash 5 and tmux's run-shell can find an older one first. Say so in
# the log, which a request's reader checks, and stop.
if [ "${BASH_VERSINFO[0]:-0}" -lt 5 ]; then
  mkdir -p "$WBCH_STATE" 2>/dev/null
  printf '%s wbc event=no-bash5 stem=%s id= state= reason="wb continue needs bash 5, found %s"\n' \
    "$(date '+%Y-%m-%dT%H:%M:%S%z')" "${WBCH_STEM:-${2:-}}" "${BASH_VERSION:-?}" >>"$WBCH_STATE/continue.log" 2>/dev/null
  exit 0
fi

# Sourced at the top level, not inside a function: wb.sh declares associative
# arrays that would turn local.
# shellcheck source=wb.sh
source "$WBCH_DIR/wb.sh" || exit 0
# shellcheck source=wb-continue.sh
source "$WBCH_DIR/wb-continue.sh" || exit 0
set +e +u
_wb_lock_trap_append_if_top_level wb_task_lock_release_all

# --- shared bits -----------------------------------------------------------------------

# wbch_looking <pane> — Jet is looking: the pane is in copy mode, or it is the
# active pane of the active window of a session with a client active within the
# last 60 seconds. One display-message and one list-clients.
wbch_looking() {
  local info mode pactive wactive sess act now
  info="$(tmux display-message -p -t "$1" '#{pane_in_mode}|#{pane_active}|#{window_active}|#{session_name}' 2>/dev/null)" || return 1
  IFS='|' read -r mode pactive wactive sess <<<"$info"
  [ "$mode" = 1 ] && return 0
  [ "$pactive" = 1 ] && [ "$wactive" = 1 ] || return 1
  now="$(date +%s)"
  while IFS= read -r act; do
    [[ "$act" =~ ^[0-9]+$ ]] || continue
    [ $((now - act)) -le 60 ] && return 0
  done < <(tmux list-clients -t "=$sess" -F '#{client_activity}' 2>/dev/null)
  return 1
}

# wbch_blocking_ids <transcript-path> <running-ids...> — prints, one per line,
# the running ids that are not monitors. Monitors show as type "shell" in the
# payload, so they are told apart through the transcript: a line whose
# toolUseResult is an object with a `persistent` key names a monitor in its
# taskId. An unreadable transcript keeps every running id (fail closed).
wbch_blocking_ids() {
  local tpath="$1" id m
  shift
  local -A mon=()
  if [ "$#" -gt 0 ] && [ -r "$tpath" ]; then
    while IFS= read -r m; do [ -z "$m" ] || mon["$m"]=1; done < <(
      grep -aF '"persistent"' "$tpath" 2>/dev/null |
        jq -rR 'fromjson? | select(type == "object") | .toolUseResult | select(type == "object" and has("persistent")) | .taskId // empty' 2>/dev/null
    )
  fi
  for id in "$@"; do [ -n "${mon[$id]:-}" ] || printf '%s\n' "$id"; done
}

# --- hook-stop ----------------------------------------------------------------------------

wbch_stop() {
  local stem="$WBCH_STEM" sid="$WBCH_SID" line effort perm ncron tpath
  line="$(jq -r '[(.effort.level // ""), (.permission_mode // ""), ((.session_crons // []) | length), (.transcript_path // "")] | join("|")' <<<"$WBCH_INPUT" 2>/dev/null)"
  IFS='|' read -r effort perm ncron tpath <<<"$line"
  [[ "${ncron:-}" =~ ^[0-9]+$ ]] || ncron=1 # unreadable: assume a job is pending
  local -a running=() blocking=()
  local nblock=0 parse_ok=1 names=""
  jq -e . >/dev/null 2>&1 <<<"$WBCH_INPUT" || parse_ok=0
  if [ "$parse_ok" = 1 ]; then
    mapfile -t running < <(jq -r '(.background_tasks // [])[] | select((.status // "running") == "running" and (.type // "") != "monitor") | .id // ""' <<<"$WBCH_INPUT" 2>/dev/null)
    mapfile -t blocking < <(wbch_blocking_ids "$tpath" "${running[@]}")
    nblock="${#blocking[@]}"
    if [ "$nblock" -gt 0 ]; then
      names="$(jq -r --args '[(.background_tasks // [])[] | select(.id as $i | $ARGS.positional | index($i))
        | (.description // .command // .id // "") | strings | select(. != "")] | join("; ")' "${blocking[@]}" <<<"$WBCH_INPUT" 2>/dev/null)"
    fi
  else
    nblock=1
  fi
  local busy=0 cron=0
  [ "$ncron" -gt 0 ] && cron=1
  { [ "$nblock" -gt 0 ] || [ "$cron" = 1 ]; } && busy=1

  _wbc_lock "$stem" || return 0
  local state now created reason event new_state cur_reason
  state="$(wbc_get "$stem" state)"
  if [ -z "$state" ] || [ "$(wbc_get "$stem" session_id)" != "$sid" ]; then
    _wbc_unlock "$stem"
    return 0
  fi
  now="$(date +%s)"
  cur_reason="$(wbc_get "$stem" reason)"
  local -a snap=("last_stop=$now" "last_busy=$busy" "last_cron=$cron" "bg_tasks=$names" "effort=$effort" "permission_mode=$perm")
  new_state="$state"
  reason="$cur_reason"
  event=snapshot

  local claim=0 refuse=0
  if [ "$state" = armed ] && [ "$(wbc_get "$stem" pane)" = "$TMUX_PANE" ]; then
    created="$(wbc_get "$stem" created)"
    # An open run (Jet typed /wb-continue on the lane) has no cap and does not
    # wait for Jet looking; the helper's input-line check still applies.
    local run_open=0
    _wbc_run_open "$stem" "$(wbc_get "$stem" track)" && run_open=1
    # A transcript it cannot read is not a refusal here: the waits below still
    # apply, and the helper's final look reads it again and fails closed.
    local max="${WB_CONTINUE_MAX_AGE:-1800}"
    if _wbc_typed_since "$tpath" "$created"; then
      new_state=refused
      event=hook-refused
      reason="$(_wbc_typed_reason 0)"
      refuse=1
    elif [[ "${created:-}" =~ ^[0-9]+$ ]] && [ $((now - created)) -gt "$max" ]; then
      new_state=ready
      event=hook-ready
      reason="waited $(((now - created) / 60)) minutes; release it from the picker"
    elif [ "$nblock" -gt 0 ]; then
      reason="waiting: background work still running"
    elif [ "$ncron" -gt 0 ]; then
      reason="waiting: a scheduled job is pending"
    elif [ -s "$(wb_needs_you_file "$stem")" ]; then
      reason="waiting: a /decide surface is open"
    elif [ "$(wbc_get "$stem" typed)" != 1 ] && [ "$run_open" = 0 ] && [[ "$(wbc_get "$stem" chain_depth)" =~ ^[0-9]+$ ]] \
      && [ "$(wbc_get "$stem" chain_depth)" -ge "$(_wbc_chain_cap)" ]; then
      # Again here, in the hook's own environment: the arm's cap came from the session's.
      new_state=ready
      event=hook-ready
      reason="$(_wbc_cap_reason "$(wbc_get "$stem" chain_depth)" "$(_wbc_chain_cap)")"
    elif [ "$(wbc_get "$stem" typed)" != 1 ] && [ "$run_open" = 0 ] && wbch_looking "$TMUX_PANE"; then
      new_state=ready
      event=hook-ready
      reason="Jet was looking at the pane"
    elif ! wbch_armed_target_ok "$stem"; then
      new_state=ready
      event=hook-ready
      reason="$WBCH_MOVE_REFUSAL"
    else
      new_state=claimed
      event=hook-claim
      reason="claimed by the Stop hook"
      claim=1
    fi
    # A repeated wait reason is a snapshot, not a new log line.
    [ "$new_state" != armed ] || [ "$reason" = "$cur_reason" ] || event=hook-wait
  fi
  wbc_set "$event" "$stem" "$new_state" "$reason" "${snap[@]}"
  _wbc_unlock "$stem"
  if [ "$refuse" = 1 ]; then
    WBCH_PANE="$TMUX_PANE"
    wbch_pane_reason "$reason"
  fi
  [ "$claim" = 1 ] || return 0

  # Only the Stop that moved armed -> claimed gets here. The helper is owned by
  # the tmux server so it outlives the pane it respawns; only the stem and the
  # request id go on its command line.
  local id self cmd
  id="$(wbc_get "$stem" id)"
  self="$(readlink -f "$WBCH_SRC" 2>/dev/null)" || self="$WBCH_SRC"
  cmd="$(printf '%q ' "$BASH" "$self" helper "$stem" "$id")"
  if ! tmux run-shell -b -t "$TMUX_PANE" "$cmd" 2>/dev/null; then
    _wbc_lock "$stem" || return 0
    if [ "$(wbc_get "$stem" id)" = "$id" ] && [ "$(wbc_get "$stem" state)" = claimed ]; then
      wbc_set hook-ready "$stem" ready "tmux could not start the helper; release it from the picker"
    fi
    _wbc_unlock "$stem"
  fi
  return 0
}

# --- hook-session-start ----------------------------------------------------------------------

# A /clear by hand gives the session a NEW id, so the request is found by its
# pane, and only dropped when the pane's tmux session is that request's task.
wbch_session_start() {
  local stem="$WBCH_STEM" file
  [ "$(jq -r '.source // empty' <<<"$WBCH_INPUT" 2>/dev/null)" = clear ] || return 0
  file="$(wbch_pane_task_file "$TMUX_PANE")" || return 0
  wbch_find pane "$TMUX_PANE" "$file" || return 0
  stem="$WBCH_STEM"
  _wbc_lock "$stem" || return 0
  if [ "$(wbc_get "$stem" pane)" = "$TMUX_PANE" ]; then
    wb_continue_drop_files "$stem" session-clear "cleared by hand"
  fi
  _wbc_unlock "$stem"
  return 0
}

# --- the helper ---------------------------------------------------------------------------------

WBCH_DONE=0 WBCH_ID="" WBCH_PANE="" WBCH_RELEASE="" WBCH_DRIFT="" WBCH_PREV_NEW=""

# wbch_on_exit — the helper never leaves a request claimed or restarting
# without a word: on any exit it did not plan, say so in the request and log.
# shellcheck disable=SC2329 # runs as the EXIT trap (wbch_on_exit_trap)
wbch_on_exit() {
  [ "$WBCH_VERB" = helper ] && [ "$WBCH_DONE" = 0 ] && [ -n "$WBCH_STEM" ] || return 0
  local state
  state="$(wbc_get "$WBCH_STEM" state 2>/dev/null)"
  [ "$(wbc_get "$WBCH_STEM" id 2>/dev/null)" = "$WBCH_ID" ] || return 0
  case "$state" in
    claimed) wbch_set helper-crash ready "the helper stopped unexpectedly; release it from the picker" ;;
    restarting) wbch_set helper-crash failed "the helper stopped unexpectedly after the restart began; the old session is $(wbc_get "$WBCH_STEM" session_id): claude --resume $(wbc_get "$WBCH_STEM" session_id)" ;;
  esac
}

# wbch_pane_reason <text> — the lasting reason on the pane (empty clears it).
wbch_pane_reason() {
  [ -n "$WBCH_PANE" ] || return 0
  if [ -n "$1" ]; then
    tmux set -p -t "$WBCH_PANE" @wb_continue_reason "$1" 2>/dev/null
  else tmux set -p -u -t "$WBCH_PANE" @wb_continue_reason 2>/dev/null; fi
  return 0
}

# wbch_stale_exit — the request was replaced or dropped while the helper ran
# (the caller has released the lock): log it and end the helper quietly.
wbch_stale_exit() {
  rm -f "$(wb_continue_state_root)/picked-up/$WBCH_ID"
  wb_continue_log helper-stale "$WBCH_STEM" "$WBCH_ID" gone "the request was replaced or dropped while the helper ran"
  WBCH_DONE=1
  exit 0
}

# wbch_set <event> <state> <reason> [field=value ...] — a state change under
# the lock. A request that was replaced or dropped meanwhile ends the helper.
wbch_set() {
  _wbc_lock "$WBCH_STEM" || return 1
  if [ "$(wbc_get "$WBCH_STEM" id)" != "$WBCH_ID" ]; then
    _wbc_unlock "$WBCH_STEM"
    wbch_stale_exit
  fi
  local ev="$1"
  shift
  wbc_set "$ev" "$WBCH_STEM" "$@"
  local rc=$?
  _wbc_unlock "$WBCH_STEM"
  return "$rc"
}

# wbch_end <event> <state> <reason> [field=value ...] — change state and end.
# A refusal or failure also becomes the pane's lasting reason.
wbch_end() {
  local st="$2" why="$3"
  wbch_set "$@"
  case "$st" in refused | failed) wbch_pane_reason "$why" ;; esac
  WBCH_DONE=1
  exit 0
}

# wbch_back_armed <reason> — the request waits for the next quiet turn end.
# A release by Jet goes back to `ready` instead: an `armed` request would let a
# later Stop restart a pane Jet only meant to release by hand. A wait keeps the
# fresh session id a failed-after-respawn request already had (WBCH_PREV_NEW);
# only the id this run minted goes.
wbch_back_armed() {
  if [ "$WBCH_RELEASE" = release ]; then
    wbch_end helper-ready ready "$1" "new_session_id=$WBCH_PREV_NEW" model_fallback=
  fi
  wbch_end helper-armed armed "$1" "new_session_id=$WBCH_PREV_NEW" model_fallback=
}

# wbch_input_pending <pane> — text on Claude's input line, or no input line on
# screen (a dialog, a menu, an unreadable screen: fail closed); WBCH_PENDING
# says which. The check itself is lib.sh's tmux_input_pending.
wbch_input_pending() {
  WBCH_PENDING="text or a dialog on the input line"
  tmux_input_pending "$1"
}

# wbch_settle <pane> — wait until @claude_working has been empty for the whole
# settle time; false when it stays set, or is set again, past the overall limit.
wbch_settle() {
  tmux_settle "$1" "${WB_CONTINUE_SETTLE_MS:-1500}" "${WB_CONTINUE_SETTLE_MAX_MS:-5000}"
}

# wbch_descends <pid> <ancestor> — true when <pid> is <ancestor> or below it.
wbch_descends() {
  local p="$1" top="$2" n=0 stat rest
  while [ "$n" -lt 30 ] && [[ "$p" =~ ^[0-9]+$ ]] && [ "$p" -gt 1 ]; do
    [ "$p" = "$top" ] && return 0
    stat="$(<"/proc/$p/stat")" 2>/dev/null || return 1
    rest="${stat##*) }"
    # shellcheck disable=SC2086 # split on purpose: the stat fields
    set -- $rest
    p="${2:-}"
    n=$((n + 1))
  done
  return 1
}

# wbch_pane_claude_is <pane> <session-id> — a live Claude process under the pane
# registered that session id (KTD3). A headless child's own entry never matches.
# With an empty id: any live Claude under the pane. Returns 2 when the pane has
# no pid to look under.
wbch_pane_claude_is() {
  local panepid dir f b sid any=1
  panepid="$(tmux display-message -p -t "$1" '#{pane_pid}' 2>/dev/null)"
  [[ "$panepid" =~ ^[0-9]+$ ]] || return 2
  dir="${WB_CONTINUE_SESSIONS_DIR:-$HOME/.claude/sessions}"
  for f in "$dir"/*.json; do
    [ -f "$f" ] || continue
    b="${f##*/}"
    b="${b%.json}"
    [[ "$b" =~ ^[0-9]+$ ]] && [ -d "/proc/$b" ] || continue
    wbch_descends "$b" "$panepid" || continue
    sid="$(jq -r '.sessionId // empty' "$f" 2>/dev/null)"
    [ -n "$sid" ] || continue
    [ "$sid" = "$2" ] && return 0
    any=0
  done
  [ -z "$2" ] && return "$any"
  return 1
}

# wbch_pane_claude_ok <pane> <old-id> <new-id> — the identity check. A request
# with a fresh session id (<new-id> set: the restart got as far as minting it)
# accepts the Claude that saved (a helper killed before the respawn), the one the
# restart started, or none (it respawned and failed). Any other request needs
# the Claude that saved.
wbch_pane_claude_ok() {
  local rc
  if [ -n "$3" ]; then
    wbch_pane_claude_is "$1" "$3" && return 0
    wbch_pane_claude_is "$1" "$2" && return 0
    wbch_pane_claude_is "$1" ""
    rc=$?
    [ "$rc" = 1 ] # none live, and the pane exists
    return
  fi
  wbch_pane_claude_is "$1" "$2"
}

# wbch_pane_is_shell <pane> — the pane runs a plain shell (no input line to read).
wbch_pane_is_shell() {
  case "$(tmux display-message -p -t "$1" '#{pane_current_command}' 2>/dev/null)" in
    bash | zsh | sh | dash | fish) return 0 ;;
  esac
  return 1
}

# wbch_pane_has_child <pane> — the pane's shell has a child process (a running
# script, a loop's command, a background job). Unreadable children count as one.
wbch_pane_has_child() {
  local pid f kids
  pid="$(tmux display-message -p -t "$1" '#{pane_pid}' 2>/dev/null)"
  [[ "$pid" =~ ^[0-9]+$ ]] || return 0
  [ -d "/proc/$pid/task" ] || return 0
  for f in "/proc/$pid"/task/*/children; do
    [ -r "$f" ] || return 0
    kids=""
    read -r kids <"$f" || true
    [[ "$kids" == *[0-9]* ]] && return 0
  done
  return 1
}

# wbch_input_blocked <pane> <new-session-id> — something on the pane stands in
# the way of a restart; WBCH_PENDING says what. With a new session id (the
# request already respawned the pane) the pane may be at a bare shell, which has
# no input line to read: that is free when the shell has no child process, and
# blocked while it runs a command. Anywhere else the input line decides.
# Text typed after a plain shell prompt is not detected: prompts vary too much.
wbch_input_blocked() {
  if [ -n "$2" ] && wbch_pane_is_shell "$1"; then
    if wbch_pane_has_child "$1"; then
      WBCH_PENDING="a command is still running in the pane's shell"
      return 0
    fi
    return 1
  fi
  wbch_input_pending "$1"
}

# wbch_drift_probe <stem> — the drift check under the task lock; the caller
# holds continue-<stem>. Sets WBCH_DRIFT to the reason ("" when none) and
# returns 1 on a drift. (A global, not a printed value: a command substitution
# would take the task lock in a subshell.)
wbch_drift_probe() {
  local task_file
  task_file="$(wbc_get "$1" task_file)"
  wb_task_lock_acquire_guarded "$task_file" >/dev/null 2>&1 || true
  WBCH_DRIFT=""
  WBCH_DRIFT="$(wbc_drift_check "$1")" || {
    wb_task_lock_release "$task_file" 2>/dev/null
    return 1
  }
  wb_task_lock_release "$task_file" 2>/dev/null
  return 0
}

# wbch_drift — the drift check under both locks; a drift refuses the request.
wbch_drift() {
  _wbc_lock "$WBCH_STEM" || return 1
  if [ "$(wbc_get "$WBCH_STEM" id)" != "$WBCH_ID" ]; then
    _wbc_unlock "$WBCH_STEM"
    wbch_stale_exit
  fi
  wbch_drift_probe "$WBCH_STEM" || {
    wbc_set helper-refused "$WBCH_STEM" refused "$WBCH_DRIFT"
    _wbc_unlock "$WBCH_STEM"
    wbch_pane_reason "$WBCH_DRIFT"
    WBCH_DONE=1
    exit 0
  }
  _wbc_unlock "$WBCH_STEM"
  return 0
}

# wbch_safe_word <value> — the value when it is safe to put on the launch line.
wbch_safe_word() { [[ "$1" =~ ^[A-Za-z0-9._:-]+$ ]] && printf '%s' "$1"; }

# wbch_unseen_scan <pane> <old-session-id> — how many of the old session's turns
# Jet has not seen, before the restart takes the pane away. Sets WBCH_UNSEEN_N and
# WBCH_UNSEEN_FIRST (the first such turn's prompt id, the viewer's divider target).
# A turn counts by its END (the timestamp of its last transcript line), not its
# prompt: one that started while Jet watched and finished after he left is unseen.
# Turns are cut at user lines carrying a turnOrigin, and consecutive such lines
# merge (the reply log groups them the same way, under the last prompt id). The
# pane's @wb_seen_at stamp is the last focus-in or focus-out; none counts every
# turn. A pane Jet is looking at counts as seen up to now. Only turns with an
# anchor in the old session's reply file count, so the viewer can find them.
wbch_unseen_scan() {
  local pane="$1" old="$2" stamp tp="" f rf end pid id n=0 first=""
  WBCH_UNSEEN_N=0 WBCH_UNSEEN_FIRST=""
  [[ "$old" =~ ^[A-Za-z0-9-]+$ ]] || return 0
  wbch_looking "$pane" && return 0
  stamp="$(tmux show -pv -t "$pane" @wb_seen_at 2>/dev/null)"
  [[ "$stamp" =~ ^[0-9]+$ ]] || stamp=-1
  tp="$(_wbc_transcript_of "$old")"
  [ -n "$tp" ] || return 0
  rf="${REPLY_LOG_DIR:-$HOME/.claude/replies}/$old.md"
  [ -r "$rf" ] || return 0
  local -A anchors=()
  while IFS= read -r id; do [ -z "$id" ] || anchors["$id"]=1; done < <(
    grep -o '"prompt_id":"[A-Za-z0-9-]*"' "$rf" 2>/dev/null | sed 's/^"prompt_id":"//; s/"$//')
  while IFS=$'\t' read -r end pid; do
    [[ "$end" =~ ^[0-9]+$ ]] && [ "$end" -gt "$stamp" ] || continue
    [ -n "${anchors[$pid]:-}" ] || continue
    n=$((n + 1))
    [ -n "$first" ] || first="$pid"
  done < <(jq -rn -R '
    def ep: try (sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601) catch null;
    reduce (inputs | fromjson? | select(type == "object")) as $e ({g: [], ls: false};
      if ($e.type == "user" and ($e.turnOrigin // null) != null and ($e.isSidechain // false | not)) then
        if .ls then .g[-1].pid = ($e.promptId // .g[-1].pid)
        else .g += [{pid: ($e.promptId // ""), end: ($e.timestamp | ep)}] end | .ls = true
      elif (.g | length) == 0 then .
      else .ls = false | (($e.timestamp // null) | ep) as $t | if $t != null then .g[-1].end = $t else . end end)
    | .g[] | select(.end != null and .pid != "") | "\(.end)\t\(.pid)"' <"$tp" 2>/dev/null)
  WBCH_UNSEEN_N="$n"
  WBCH_UNSEEN_FIRST="$first"
  return 0
}

# wbch_unseen_write <stem> <pane> <old-session-id> — after a restart that went
# ahead: append "<old id> <count> <first unseen prompt id>" to the task's unseen
# file (a second restart adds a line; the mark is the sum) and put the sum on the
# pane, which survives the respawn. Nothing when the count is 0. Lives outside
# the request dir because the request is removed at pick-up.
wbch_unseen_write() {
  local stem="$1" pane="$2" old="$3" dir f
  [ "${WBCH_UNSEEN_N:-0}" -gt 0 ] || return 0
  dir="$(wb_continue_state_root)/unseen"
  mkdir -p "$dir" 2>/dev/null || return 0
  f="$dir/$stem"
  printf '%s %s %s\n' "$old" "$WBCH_UNSEEN_N" "$WBCH_UNSEEN_FIRST" >>"$f" 2>/dev/null || return 0
  wb_continue_unseen_sum "$f"
  tmux set -p -t "$pane" @wb_unseen "$WB_UNSEEN_SUM" 2>/dev/null
  return 0
}

wbch_helper() {
  local stem="$WBCH_STEM" id="$WBCH_ID" state pane wt old prev_new
  state="$(wbc_get "$stem" state 2>/dev/null)"
  if [ "$(wbc_get "$stem" id 2>/dev/null)" != "$id" ] || [ "$state" != claimed ]; then
    wb_continue_log helper-stale "$stem" "$id" "${state:-gone}" "the helper found the request changed before it started"
    WBCH_DONE=1
    return 0
  fi
  pane="$(wbc_get "$stem" pane)"
  WBCH_PANE="$pane"
  wt="$(wbc_get "$stem" worktree)"
  old="$(wbc_get "$stem" session_id)"
  prev_new="$(wbc_get "$stem" new_session_id)"
  WBCH_PREV_NEW="$prev_new"
  wbch_pane_reason ""

  # 1. Settle: the turn that just ended is really over.
  wbch_settle "$pane" || wbch_back_armed "a new turn started"
  # 2. Text or a dialog on the input line.
  if wbch_input_blocked "$pane" "$prev_new"; then wbch_back_armed "$WBCH_PENDING"; fi
  # 3. A /decide surface, then drift.
  [ -s "$(wb_needs_you_file "$stem")" ] && wbch_back_armed "waiting: a /decide surface is open"
  wbch_drift || wbch_back_armed "could not take the request lock for the drift check"
  # 4. The pane's live Claude is the one that saved (or, after a failed restart
  # that already respawned, none or the fresh one).
  wbch_pane_claude_ok "$pane" "$old" "$prev_new" ||
    wbch_end helper-ready ready "could not confirm the pane's Claude is the one that saved"
  # 5. Shadow mode: everything above ran; stop short of the respawn. A release
  # is Jet's own action and is live from the start.
  if [ ! -e "$WBCH_STATE/continue-live" ] && [ "$WBCH_RELEASE" != release ]; then
    wbch_end would-restart ready "shadow mode: would have restarted"
  fi

  # 6. Prepare: the fresh session's id, its born marker and what it keeps. A
  # restart Jet typed or released starts a new chain at depth 1.
  local new model effort pm fb=0 mw depth
  read -r new </proc/sys/kernel/random/uuid
  depth="$(wbc_get "$stem" chain_depth)"
  [[ "$depth" =~ ^[0-9]+$ ]] || depth=0
  if [ "$WBCH_RELEASE" = release ] || [ "$(wbc_get "$stem" typed)" = 1 ]; then depth=1; else depth=$((depth + 1)); fi
  if ! { mkdir -p "$(wb_continue_state_root)/born" && printf '%s\n%s\n' "$depth" "$id" >"$(wb_continue_state_root)/born/$new"; }; then
    wbch_end helper-failed failed "could not mark the fresh session as restart-born"
  fi
  model="$(wbc_get "$stem" model)"
  mw="$(wbch_safe_word "$model")"
  [ -n "$mw" ] || fb=1
  effort="$(wbch_safe_word "$(wbc_get "$stem" effort)")"
  pm="$(wbch_safe_word "$(wbc_get "$stem" permission_mode)")"
  # Transcripts and payloads say "default", which is not a --permission-mode choice.
  [ "$pm" != default ] || pm=""
  wbch_set helper-restarting restarting "restarting the pane (restart chain depth $depth)" "new_session_id=$new" "model_fallback=$fb"
  # Count what Jet has not seen while the old Claude's transcript and the pane's
  # focus stamp are still there; nothing slow may sit between the final look and
  # the respawn.
  # A re-release of a request that already respawned once has counted them.
  # While the old Claude is still the pane's, a prompt Jet typed since the save
  # (even one the Stop hook's turn did not see) refuses: the transcript scan
  # goes here so the fast tmux checks below stay last before the respawn.
  local typed_rc=1
  if [ -z "$prev_new" ] || wbch_pane_claude_is "$pane" "$old"; then
    wbch_unseen_scan "$pane" "$old"
    _wbc_typed_since "$(_wbc_transcript_of "$old")" "$(wbc_get "$stem" created)" && typed_rc=0 || typed_rc=$?
  fi
  if [ "$typed_rc" != 1 ]; then
    rm -f "$(wb_continue_state_root)/born/$new"
    wbch_end helper-refused refused "$(_wbc_typed_reason "$typed_rc")" "new_session_id=$prev_new" model_fallback=
  fi

  # 7. The final look, immediately before the respawn.
  local undo=""
  if wbch_input_blocked "$pane" "$prev_new"; then
    undo="$WBCH_PENDING"
  elif [ -n "$(tmux show -pv -t "$pane" @claude_working 2>/dev/null)" ]; then undo="a new turn started"; fi
  if [ -n "$undo" ]; then
    rm -f "$(wb_continue_state_root)/born/$new"
    wbch_back_armed "$undo"
  fi

  # 8. Restart: the pane's original shell, a prompt, then the fixed launch line.
  tmux respawn-pane -k -t "$pane" -c "$wt" 2>/dev/null || {
    rm -f "$(wb_continue_state_root)/born/$new"
    wbch_end helper-ready ready "tmux could not respawn the pane; release it from the picker" "new_session_id=$prev_new" model_fallback=
  }
  wbch_unseen_write "$stem" "$pane" "$old"
  # A shell seen on two polls in a row: the command name passes through
  # `sh`/`bash` for a few milliseconds on its way to something else.
  local timeout="${WB_CONTINUE_PROMPT_TIMEOUT:-20}" i pcmd="" shells=0
  for ((i = 0; i < timeout * 5; i++)); do
    pcmd="$(tmux display-message -p -t "$pane" '#{pane_current_command}' 2>/dev/null || true)"
    case "$pcmd" in
      bash | zsh | sh | dash | fish) shells=$((shells + 1)) ;;
      *) shells=0 ;;
    esac
    [ "$shells" -ge 2 ] && break
    sleep 0.2
  done
  [ "$shells" -ge 2 ] || pcmd=""
  local resume="claude --resume $old"
  if [ -z "$pcmd" ]; then
    wbch_end helper-failed failed "the pane's shell never appeared; the old session is $old: $resume"
  fi
  # Never deny the built-in Artifact tool: /decide and the lane track publish with it.
  local launch="ENABLE_CLAUDEAI_MCP_SERVERS=false claude --session-id $new"
  [ -z "$mw" ] || launch+=" --model $mw"
  [ -z "$effort" ] || launch+=" --effort $effort"
  [ -z "$pm" ] || launch+=" --permission-mode $pm"
  launch+=" --disallowedTools mcp__claude-artifacts Workflow ScheduleWakeup --"
  launch+=" \"/wb-continue-pickup $id\""
  tmux send-keys -t "$pane" C-u
  tmux send-keys -t "$pane" -l "$launch"
  tmux send-keys -t "$pane" Enter
  tmux set -p -t "$pane" @claude_session_id "$new" 2>/dev/null

  # 9. Wait for the pick-up: it removes the request, or refuses it.
  local pt="${WB_CONTINUE_PICKUP_TIMEOUT:-120}" cur marker
  for ((i = 0; i < pt * 2; i++)); do
    if [ ! -f "$(wbc_dir "$stem")/request" ] || [ "$(wbc_get "$stem" id)" != "$id" ]; then
      marker="$(wb_continue_state_root)/picked-up/$id"
      if [ -e "$marker" ]; then
        rm -f "$marker"
        wb_continue_log restarted "$stem" "$id" restarted "the fresh Claude picked up the save"
      else
        wb_continue_log dropped "$stem" "$id" gone "the request was dropped during the restart"
      fi
      wbch_pane_reason ""
      WBCH_DONE=1
      return 0
    fi
    cur="$(wbc_get "$stem" state)"
    if [ "$cur" != restarting ]; then
      wbch_pane_reason "$(wbc_get "$stem" reason)"
      WBCH_DONE=1
      return 0
    fi
    sleep 0.5
  done
  wbch_end helper-failed failed "the fresh Claude did not pick up the save within ${pt}s; the old session is $old: $resume"
}

# --- release (Jet's own: the picker keys, the tmux key, `wb continue release`) -----

# wbch_release_busy <stem> — the last turn end was busy. A pending scheduled job
# waits on every press. Background work alone waits once: the first press names
# it and stamps bg_wait, and a press within 60 s of that returns 0 so the other
# checks decide (the respawn ends the old Claude and its background tasks). A
# snapshot with no last_cron (written before it existed) just waits. A release
# of every task (`cmd`: --all, the picker's C) never goes past background work:
# its message is cut to three lines, so Jet may not have seen the names.
wbch_release_busy() {
  local stem="$1" need="${2:-any}" cron at names now id
  id="$(wbc_get "$stem" id)"
  cron="$(wbc_get "$stem" last_cron)"
  if [ "$cron" != 0 ]; then
    if [ "$cron" = 1 ]; then echo "a scheduled job is pending"
    else echo "background work or a scheduled job was still running at the last turn end"; fi
    return 1
  fi
  names="$(wbc_get "$stem" bg_tasks)"
  if [ "$need" = cmd ]; then
    echo "background work is still running${names:+ ($names)}; release this task on its own to restart anyway"
    return 1
  fi
  now="$EPOCHSECONDS"
  at="$(wbc_get "$stem" bg_wait)"
  if [[ "$at" =~ ^[0-9]+$ ]] && [ "$now" -ge "$at" ] && [ $((now - at)) -le 60 ]; then return 0; fi
  _wbc_lock "$stem" || { echo "the request is locked by another command"; return 1; }
  [ "$(wbc_get "$stem" id)" != "$id" ] ||
    wbc_set snapshot "$stem" "$(wbc_get "$stem" state)" "$(wbc_get "$stem" reason)" "bg_wait=$now"
  _wbc_unlock "$stem"
  echo "background work is still running${names:+ ($names)}; release again within 60 s to restart anyway; the restart stops the running work"
  return 1
}

# wbch_release_check <stem> [any|cmd] — the KTD8 checks, in order, before anything is
# ended. Prints the reason and returns 1 when the request stays as it is (busy,
# a turn in progress, text on the input line, a /decide surface, the session is
# not there), 2 when the save itself no longer holds (drift, or the session kept
# working after it: the request is refused). Reuses the helper's own input-line, drift and pane-Claude checks.
wbch_release_check() {
  local stem="$1" need="${2:-any}" pane tsess tf busy stop nsid="" tsc used=1 typed_rc=1
  nsid="$(wbc_get "$stem" new_session_id)"
  pane="$(wbc_get "$stem" pane)"
  tf="$(wbc_get "$stem" task_file)"
  tsess=""
  [ -z "$pane" ] || tsess="$(tmux display-message -p -t "$pane" '#S' 2>/dev/null)" || tsess=""
  if [ -z "$tsess" ] || [ "$(wb_session_task_file "$tsess" 2>/dev/null)" != "$tf" ]; then
    echo "the session is not running"
    return 1
  fi
  case "$(wbc_get "$stem" state)" in
    ready | failed)
      if [ -z "$nsid" ] || wbch_pane_claude_is "$pane" "$(wbc_get "$stem" session_id)"; then
        _wbc_typed_since "$(_wbc_transcript_of "$(wbc_get "$stem" session_id)")" "$(wbc_get "$stem" created)" && typed_rc=0 || typed_rc=$?
        if [ "$typed_rc" != 1 ]; then
          _wbc_typed_reason "$typed_rc"
          return 2
        fi
      fi
      if [ -n "$nsid" ] && wbch_pane_claude_is "$pane" "$nsid"; then
        tsc="$(_wbc_transcript_of "$nsid")" && { _wbc_used_beyond_launch "$tsc" "$(wbc_get "$stem" id)" && used=0 || used=$?; }
        if [ "$used" != 1 ]; then
          echo "the restarted session was used; save again there"
          return 2
        fi
      fi
      ;;
  esac
  busy="$(wbc_get "$stem" last_busy)"
  stop="$(wbc_get "$stem" last_stop)"
  # A Claude with no hook never records a turn end; the pane checks below stand in.
  if [ "$(wbc_get "$stem" no_hook)" = 1 ]; then busy=0
  elif [ -z "$stop" ]; then
    echo "no turn end was recorded since the save (is the wb-continue hook loaded?)"
    return 1
  fi
  if [ "$busy" != 0 ]; then
    wbch_release_busy "$stem" "$need" || return 1
  fi
  if [ -n "$(tmux show -pv -t "$pane" @claude_working 2>/dev/null)" ]; then
    echo "a turn is in progress"
    return 1
  fi
  if [ -s "$(wb_needs_you_file "$stem")" ]; then
    echo "a /decide surface is open"
    return 1
  fi
  if wbch_input_blocked "$pane" "$nsid"; then
    echo "$WBCH_PENDING"
    return 1
  fi
  _wbc_lock "$stem" || { echo "the request is locked by another command"; return 1; }
  if ! wbch_drift_probe "$stem"; then
    _wbc_unlock "$stem"
    echo "$WBCH_DRIFT"
    return 2
  fi
  _wbc_unlock "$stem"
  if ! wbch_pane_claude_ok "$pane" "$(wbc_get "$stem" session_id)" "$nsid"; then
    echo "could not confirm the pane's Claude is the one that saved"
    return 1
  fi
  return 0
}

# wbch_release_one <stem> <any|cmd> — release one request: check, claim, start
# the helper detached. Prints one line. `cmd` skips a request with no command
# (--all), silently, as it does a request whose session is gone; `any` releases it (the fresh Claude follows the save's
# Next prose). Returns 0 when released.
wbch_release_one() {
  local stem="$1" need="$2" state reason rc id self cmd
  state="$(wbc_get "$stem" state 2>/dev/null)"
  case "$state" in
    claimed | restarting)
      _wbc_lock "$stem" || { echo "$stem: already restarting"; return 1; }
      wbc_stale_demote "$stem" || true
      state="$(wbc_get "$stem" state 2>/dev/null)"
      _wbc_unlock "$stem"
      ;;
  esac
  case "$state" in
    ready | failed | armed) ;;
    claimed | restarting) echo "$stem: already restarting"; return 1 ;;
    refused) echo "$stem: refused: $(wbc_get "$stem" reason); not released"; return 1 ;;
    *) echo "$stem: no saved session to continue"; return 1 ;;
  esac
  if [ "$need" = cmd ] && [ -z "$(wbc_get "$stem" command)" ]; then return 2; fi
  # Releasing everything at once never passes a stopping stage Jet has not looked at.
  if [ "$need" = cmd ] && wbch_at_stop "$stem"; then return 2; fi
  id="$(wbc_get "$stem" id)"
  WBCH_PANE="$(wbc_get "$stem" pane)"
  reason="$(wbch_release_check "$stem" "$need")" && rc=0 || rc=$?
  if [ "$rc" = 1 ]; then
    wb_continue_log release-wait "$stem" "$id" "$state" "not released: $reason"
    # A request whose session is gone is a leftover: its pane id may now be
    # another session's, so say nothing to the pane (--all: nothing at all).
    [ "$need" = cmd ] && [ "$reason" = "the session is not running" ] && return 2
    echo "$stem: not released: $reason"
    return 1
  elif [ "$rc" = 2 ]; then
    _wbc_lock "$stem" || return 1
    if [ "$(wbc_get "$stem" id)" = "$id" ]; then wbc_set release-refused "$stem" refused "$reason"; fi
    _wbc_unlock "$stem"
    wbch_pane_reason "$reason"
    echo "$stem: refused: $reason"
    return 1
  fi
  # Claim under the lock: a second press, or the Stop hook, may have got here first.
  _wbc_lock "$stem" || return 1
  state="$(wbc_get "$stem" state)"
  if [ "$(wbc_get "$stem" id)" != "$id" ]; then
    _wbc_unlock "$stem"
    echo "$stem: the request changed meanwhile; not released"
    return 1
  fi
  case "$state" in
    ready | failed | armed) ;;
    *) _wbc_unlock "$stem"; echo "$stem: already restarting"; return 1 ;;
  esac
  local -a target_kv=()
  # Only a release from Jet's own shell is his; the pick-up and /wb-save read
  # released=1 as his. Asked once: a parent exiting mid-release changes the
  # parent chain, and the mark and the target must agree.
  local jet=0
  wb_jet_shell && jet=1
  if ! wbch_release_target "$stem" "$jet"; then
    # Held for Jet: the session's next Stop must not claim it again unchecked.
    wbc_set release-refused "$stem" ready "$WBCH_MOVE_REFUSAL"
    _wbc_unlock "$stem"
    wbch_pane_reason "$WBCH_MOVE_REFUSAL"
    echo "$stem: refused: $WBCH_MOVE_REFUSAL"
    return 1
  fi
  if [ "$jet" = 1 ]; then
    wbc_set release "$stem" claimed "released by Jet" released=1 "${target_kv[@]}"
  else
    wbc_set release "$stem" claimed "released from a Claude session" released= "${target_kv[@]}"
  fi
  _wbc_unlock "$stem"
  wbch_pane_reason ""
  self="$(readlink -f "$WBCH_SRC" 2>/dev/null)" || self="$WBCH_SRC"
  cmd="$(printf '%q ' "$BASH" "$self" helper "$stem" "$id" release)"
  if ! tmux run-shell -b -t "$WBCH_PANE" "$cmd" 2>/dev/null; then
    _wbc_lock "$stem" || return 1
    if [ "$(wbc_get "$stem" id)" = "$id" ] && [ "$(wbc_get "$stem" state)" = claimed ]; then
      wbc_set release-ready "$stem" ready "tmux could not start the helper; release it again"
    fi
    _wbc_unlock "$stem"
    echo "$stem: tmux could not start the helper"
    return 1
  fi
  echo "$stem: released"
  return 0
}

# wbch_at_stop <stem> — the request's task sits at a stopping stage of its track
# and no arm recorded a target (a typed arm at a stop stage records one). Sets
# WBCH_STOP_TRACK and WBCH_STOP_STAGE to what it read from the task file.
wbch_at_stop() {
  local tf track stage
  WBCH_STOP_TRACK=""; WBCH_STOP_STAGE=""
  tf="$(wbc_get "$1" task_file)"
  [ -f "$tf" ] || return 1
  track="$(wb_get_frontmatter "$tf" track)"; read -r track <<<"$track"
  stage="$(wb_get_frontmatter "$tf" stage)"; read -r stage <<<"$stage"
  WBCH_STOP_TRACK="$track"; WBCH_STOP_STAGE="$stage"
  [ -n "$track" ] && [ -n "$stage" ] || return 1
  [ "$(wb_track_stage_kind "$track" "$stage" 2>/dev/null)" = stop ] || return 1
  [ -z "$(wbc_get "$1" stage)" ] || [ "$(wbc_get "$1" stage_by)" = release ]
}

# wbch_release_target <stem> <jet> — CALLER HOLDS continue-<stem> and declares
# the array target_kv; <jet> is 1 when wb_jet_shell said this release is Jet's.
# Jet's release at a stopping stage is his approval: record
# the stage a typed arm of the request's command would target, read from the
# task file (a staged /wb-save records no track). An earlier release's target
# is dropped first, so it never carries over. On a cap-none track the release
# also opens a run, as his typed arm does, so the chain cap stops applying. A
# release with a session id or a Claude process among its parents records
# nothing and opens no run: only Jet moves a task off a stop stage. Returns 1,
# with the reason in WBCH_MOVE_REFUSAL, when the stage-transition checks refuse
# the move; the request then stays unreleased. Any release, Jet's or not, first
# re-checks a target the arm recorded.
wbch_release_target() {
  local stem="$1" jet="$2" tf
  WBCH_MOVE_REFUSAL=""
  if [ "$(wbc_get "$stem" stage_by)" = release ]; then target_kv=(stage= stage_by=); fi
  wbch_armed_target_ok "$stem" || return 1
  [ "$jet" = 1 ] || return 0
  wbch_at_stop "$stem" || return 0
  _wbc_track_target "$WBCH_STOP_TRACK" "$WBCH_STOP_STAGE" "$(wbc_command_full "$stem")" 0 || return 0
  [ -n "$WBC_TRACK_TARGET" ] || return 0
  tf="$(wbc_get "$stem" task_file)"
  if ! WBCH_MOVE_REFUSAL="$(wb_stage_move_check "$tf" "$WBCH_STOP_TRACK" "$WBCH_STOP_STAGE" "$WBC_TRACK_TARGET")"; then
    WBCH_MOVE_REFUSAL="the move to $WBC_TRACK_TARGET is refused: $WBCH_MOVE_REFUSAL"
    return 1
  fi
  target_kv=("track=$WBCH_STOP_TRACK" "stage=$WBC_TRACK_TARGET" stage_by=release)
  _wbc_jet_opens_run "$stem" "" "$WBCH_STOP_TRACK" "$WBCH_STOP_STAGE" \
    "$(_wbc_progress "$tf" "$WBC_TRACK_TARGET" "$(wbc_get "$stem" tip)")" || true
}

# wbch_armed_target_ok <stem> — CALLER HOLDS continue-<stem>. Re-runs the
# stage-transition checks on the target an arm recorded, since the arm's check
# may have failed, or the session may have changed what a check reads since
# (a friction note, a plan edit), and the pick-up writes the target unchecked.
# Returns 1 with the reason in WBCH_MOVE_REFUSAL when the checks refuse it.
wbch_armed_target_ok() {
  local stem="$1" tf armed_to armed_track from
  WBCH_MOVE_REFUSAL=""
  armed_to="$(wbc_get "$stem" stage)"; armed_track="$(wbc_get "$stem" track)"
  tf="$(wbc_get "$stem" task_file)"
  [ -n "$armed_to" ] && [ "$(wbc_get "$stem" stage_by)" != release ] && [ -f "$tf" ] || return 0
  [ "$armed_track" = "$(wb_get_frontmatter "$tf" track)" ] || return 0
  from="$(wb_get_frontmatter "$tf" stage)"; read -r from <<<"$from"
  [ "$from" != "$armed_to" ] || return 0
  WBCH_MOVE_REFUSAL="$(wb_stage_move_check "$tf" "$armed_track" "$from" "$armed_to")" && return 0
  WBCH_MOVE_REFUSAL="the move to $armed_to is refused: $WBCH_MOVE_REFUSAL"
  return 1
}

wbch_pane_task_file() {
  local sess
  sess="$(tmux display-message -p -t "$1" '#S' 2>/dev/null)" || return 1
  [ -n "$sess" ] || return 1
  wb_session_task_file "$sess" 2>/dev/null
}

# wbch_release_main <task> | --all | --pane <pane-id>
wbch_release_main() {
  local stem tf d n=0 rc
  case "${1:-}" in
    --all)
      for d in "$WBCH_STATE"/continue/*/request; do
        [ -f "$d" ] || continue
        d="${d%/request}"
        stem="${d##*/}"
        wbch_release_one "$stem" cmd && n=$((n + 1))
      done
      [ "$n" -gt 0 ] || echo "nothing ready to continue"
      ;;
    --pane)
      if [ -z "${2:-}" ] || ! tf="$(wbch_pane_task_file "$2")" || ! wbch_find pane "$2" "$tf"; then
        echo "no saved session to continue in this pane"
        return 1
      fi
      wbch_release_one "$WBCH_STEM" any && n=1
      ;;
    *)
      tf="$(_wbc_resolve_task "${1:-}")" || return 1
      stem="$(basename -- "$tf" .md)"
      wbch_release_one "$stem" any && n=1
      ;;
  esac
  rc=1
  [ "$n" -gt 0 ] && rc=0
  return "$rc"
}

# shellcheck disable=SC2329 # named in the trap below
wbch_on_exit_trap() { wbch_on_exit; }
wb_lock_trap_append wbch_on_exit_trap

case "$WBCH_VERB" in
  hook-stop) wbch_stop ;;
  hook-session-start) wbch_session_start ;;
  release)
    wbch_release_main "${@:2}"
    exit $?
    ;;
  helper)
    WBCH_STEM="${2:-}"
    WBCH_ID="${3:-}"
    WBCH_RELEASE="${4:-}"
    if [[ "$WBCH_STEM" =~ ^[A-Za-z0-9._-]+$ ]] && [[ "$WBCH_ID" == "$WBCH_STEM"@* ]]; then
      wbch_helper
    else WBCH_STEM=""; fi
    ;;
esac
exit 0
