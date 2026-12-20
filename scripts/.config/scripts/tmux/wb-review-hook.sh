#!/usr/bin/env bash
# wb-review-hook.sh — delivers a code review Jet sent from the wb review page
# (wb-store review) to the Claude session of the task it was written for.
#
# The page's Send writes the review to a queue; this script hands queued reviews
# to Claude by one of two routes, whichever comes first. Both routes claim an
# item by an atomic rename (pending -> claimed), so a review is never handed
# over twice.
#   deliver <stem>       run by the review server after Send, and every 10 s
#                        while an item is pending: type the pointer at an idle
#                        session's prompt, when every guard passes; otherwise
#                        leave the review queued and say why. Exits 3 when no
#                        Claude runs for the task, 0 otherwise
#   hook-session-start   SessionStart hook: add the pointer to Claude's context
# A review sent mid-turn is typed at the prompt once the turn has ended.
# hook-stop, hook-stop-failure, hook-interrupt and hook-prompt are retired: they
# exit 0 and print nothing, for sessions started while they were still wired.
#
# Wired by the hooks-only session-hooks plugin
# (claude/.claude/skills/session-hooks/hooks/hooks.json, stowed into
# ~/.claude/skills/). Never also wire these in ~/.claude/settings.json: plugin
# and settings hooks both run, so every event would fire twice.
# SESSION_HOOKS_BIN overrides where the plugin finds this script (default
# ~/.config/scripts/tmux).
#
# The hook runs at every session start of every Claude, so everything before a
# queue item matches is plain bash: the kill switch, three environment guards
# and a glob. No tmux call, no jq until a pending item exists.
# Always exits 0 except `deliver`'s 3. The hook prints only its JSON; `deliver`
# prints nothing.
#
# State, under ${XDG_STATE_HOME:-~/.local/state}/wb:
#   disable-review                     kill switch: every verb exits at once
#   review/<stem>/queue/pending|claimed|delivered/<id>.json, queue/status
#                                      the queue contract written by wb-store
#
# Tunables (env): WB_REVIEW_SETTLE_MS (1500) and WB_REVIEW_SETTLE_MAX_MS (5000)
# for the idle wait before typing.
set -uo pipefail

WBRH_SRC="${BASH_SOURCE[0]}"
case "$WBRH_SRC" in */*) WBRH_DIR="${WBRH_SRC%/*}" ;; *) WBRH_DIR=. ;; esac
WBRH_STATE="${XDG_STATE_HOME:-$HOME/.local/state}/wb"
WBRH_Q="$WBRH_STATE/review"
WBRH_VERB="${1:-}"

# --- the cheap prefilter (plain bash, no forks) -----------------------------------

# wbrh_any_work — a pending item exists for some task.
wbrh_any_work() {
  local f
  for f in "$WBRH_Q"/*/queue/pending/*.json; do
    [ -e "$f" ] && return 0
  done
  return 1
}

# wbrh_has_pending <stem> — the task has at least one pending item.
wbrh_has_pending() {
  local f
  for f in "$WBRH_Q/$1"/queue/pending/*.json; do [ -e "$f" ] && return 0; done
  return 1
}

# wbrh_stem_ok <stem> — a safe task stem: no slash, plain characters only.
wbrh_stem_ok() { [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]] && [ "$1" != . ] && [ "$1" != .. ]; }

# wbrh_stem_of <task-path> — the stem (basename without .md); false when unsafe.
wbrh_stem_of() {
  local b="${1##*/}"
  b="${b%.md}"
  wbrh_stem_ok "$b" || return 1
  printf '%s' "$b"
}

case "$WBRH_VERB" in
  hook-session-start)
    exec 2>/dev/null
    [ -e "$WBRH_STATE/disable-review" ] && exit 0
    [ "${CLAUDE_CODE_SESSION_ATTENDED:-}" = 0 ] && exit 0
    case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk*) exit 0 ;; esac
    [ -n "${TMUX_PANE:-}" ] || exit 0
    wbrh_any_work || exit 0
    ;;
  deliver)
    exec >/dev/null 2>&1
    wbrh_stem_ok "${2:-}" || exit 0
    ;;
  # Retired hook verbs: sessions started before they were unwired still call them.
  hook-stop | hook-stop-failure | hook-interrupt | hook-prompt) exit 0 ;;
  *) exit 0 ;;
esac

# shellcheck source=lib.sh
source "$WBRH_DIR/lib.sh" || exit 0

# --- queue helpers -------------------------------------------------------------------

# wbrh_status <stem> <text> — the one-line reason a pending item still waits,
# written through a temp file and a rename.
wbrh_status() {
  local d="$WBRH_Q/$1/queue"
  [ -d "$d" ] || return 0
  printf '%s\n' "$2" >"$d/status.tmp.$$" && mv -f "$d/status.tmp.$$" "$d/status"
}

# wbrh_claim <stem> <route> — claim every pending item of the task by rename.
# Sets WBRH_POINTER (one instruction naming every record), WBRH_CLAIMED (the
# claimed ids) and WBRH_ROUTE (<route>, for
# wbrh_mark_delivered); false when nothing was claimed, because nothing was
# pending or another route won every rename.
# An item whose record path is empty or holds a control character is left alone.
wbrh_claim() {
  local stem="$1" route="$2" q="$WBRH_Q/$1/queue" f id rec
  local -a recs=() ids=()
  WBRH_POINTER="" WBRH_CLAIMED=()
  mkdir -p "$q/claimed" "$q/delivered" || return 1
  for f in "$q"/pending/*.json; do
    [ -e "$f" ] || continue
    id="${f##*/}"
    id="${id%.json}"
    [[ "$id" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || continue
    rec="$(jq -r '.record // empty' "$f" 2>/dev/null)" || continue
    [ -n "$rec" ] && [[ "$rec" != *[[:cntrl:]]* ]] || continue
    mv "$f" "$q/claimed/$id.json" 2>/dev/null || continue
    recs+=("$rec")
    ids+=("$id")
  done
  [ "${#ids[@]}" -gt 0 ] || return 1
  local n="${#recs[@]}" list="" i
  if [ "$n" = 1 ]; then
    WBRH_POINTER="Jet sent a code review: read ${recs[0]} and address each comment."
  else
    for ((i = 0; i < n; i++)); do
      if [ "$i" = 0 ]; then
        list="${recs[i]}"
      elif [ "$i" = $((n - 1)) ]; then
        list="$list and ${recs[i]}"
      else
        list="$list, ${recs[i]}"
      fi
    done
    WBRH_POINTER="Jet sent $n code reviews: read $list, and address each comment."
  fi
  WBRH_CLAIMED=("${ids[@]}")
  WBRH_ROUTE="$route"
  return 0
}

# wbrh_mark_delivered <stem> — move the claimed ids to delivered with the route
# and time added, and drop the stale status line.
wbrh_mark_delivered() {
  local q="$WBRH_Q/$1/queue" id ts
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  for id in "${WBRH_CLAIMED[@]}"; do
    if jq --arg r "$WBRH_ROUTE" --arg t "$ts" '. + {route: $r, delivered: $t}' "$q/claimed/$id.json" >"$q/delivered/.$id.tmp.$$" 2>/dev/null; then
      mv -f "$q/delivered/.$id.tmp.$$" "$q/delivered/$id.json"
      rm -f "$q/claimed/$id.json"
    else
      rm -f "$q/delivered/.$id.tmp.$$"
      mv -f "$q/claimed/$id.json" "$q/delivered/$id.json"
    fi
  done
  rm -f "$q/status"
}

# wbrh_unclaim <stem> — put the claimed ids back to pending (a hand-over failed).
wbrh_unclaim() {
  local q="$WBRH_Q/$1/queue" id
  for id in "${WBRH_CLAIMED[@]}"; do mv -f "$q/claimed/$id.json" "$q/pending/$id.json" 2>/dev/null; done
}

# wbrh_pane_stem — the stem of the task whose tmux session holds $TMUX_PANE,
# from the session's @task option (wb sets it to the task file's path).
wbrh_pane_stem() {
  local task
  task="$(tmux display-message -p -t "$TMUX_PANE" '#{@task}' 2>/dev/null)" || return 1
  [ -n "$task" ] || return 1
  wbrh_stem_of "$task"
}

# --- the session-start hook -----------------------------------------------------------

wbrh_hook() {
  local stem
  stem="$(wbrh_pane_stem)" || return 0
  wbrh_has_pending "$stem" || return 0
  wbrh_claim "$stem" session-start || return 0
  jq -n --arg r "$WBRH_POINTER" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $r}}'
  wbrh_mark_delivered "$stem"
}

# --- deliver (the idle route) -------------------------------------------------------

# wbrh_find_pane <stem> — sets WBRH_PANE to the Claude pane of the tmux session
# whose @task names this stem; false when there is none.
wbrh_find_pane() {
  local name task row
  WBRH_PANE=""
  while IFS='|' read -r name task; do
    [ -n "$task" ] || continue
    [ "$(wbrh_stem_of "$task")" = "$1" ] || continue
    row="$(tmux_claude_panes "$name" | head -n 1)"
    [ -n "$row" ] || continue
    IFS=$'\t' read -r _ WBRH_PANE _ <<<"$row"
    [ -n "$WBRH_PANE" ] && return 0
  done < <(tmux list-sessions -F '#{session_name}|#{@task}' 2>/dev/null)
  return 1
}

wbrh_deliver() {
  local stem="$1" pane info working mode
  wbrh_has_pending "$stem" || return 0
  if [ -e "$WBRH_STATE/disable-review" ]; then
    wbrh_status "$stem" "review delivery is switched off"
    return 0
  fi
  if ! wbrh_find_pane "$stem"; then
    wbrh_status "$stem" "no Claude running for this task"
    return 3
  fi
  pane="$WBRH_PANE"
  info="$(tmux display-message -p -t "$pane" '#{@claude_working}|#{pane_in_mode}' 2>/dev/null)" || info=""
  IFS='|' read -r working mode <<<"$info"
  if [ -n "$working" ] || ! tmux_settle "$pane" "${WB_REVIEW_SETTLE_MS:-1500}" "${WB_REVIEW_SETTLE_MAX_MS:-5000}"; then
    wbrh_status "$stem" "waiting for the turn to end"
    return 0
  fi
  # settle can wait seconds: the pane may have entered copy mode meanwhile.
  mode="$(tmux display-message -p -t "$pane" '#{pane_in_mode}' 2>/dev/null)"
  if [ "$mode" = 1 ]; then
    wbrh_status "$stem" "the pane is in copy mode"
    return 0
  fi
  if tmux_input_pending "$pane"; then
    if [ "$TMUX_INPUT" = text ]; then
      wbrh_status "$stem" "text on the input line"
    else
      wbrh_status "$stem" "a permission question is on screen"
    fi
    return 0
  fi
  wbrh_claim "$stem" prompt || return 0
  if tmux send-keys -t "$pane" -l -- "$WBRH_POINTER" && tmux send-keys -t "$pane" Enter; then
    wbrh_mark_delivered "$stem"
  else
    wbrh_unclaim "$stem"
    wbrh_status "$stem" "typing into the pane failed"
  fi
}

case "$WBRH_VERB" in
  hook-session-start) wbrh_hook ;;
  deliver)
    wbrh_deliver "$2"
    [ "$?" = 3 ] && exit 3
    ;;
esac
exit 0
