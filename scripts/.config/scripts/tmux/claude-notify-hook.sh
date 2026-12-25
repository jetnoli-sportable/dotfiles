#!/usr/bin/env bash
# Claude Code hook → push the agent's state onto its own tmux pane as the
# @claude_blocked and @claude_working options, so claude-sessions.sh, the
# status-left segment, and the jump/preview bindings can read it instantly
# (no content-scan, no poll lag). @claude_working is ground truth for "this
# agent is working" — current Claude Code's pane-title glyph is a static "✳"
# whether a turn is generating or idle at the prompt, so tmux_claude_panes
# (lib.sh) can no longer tell those apart from the glyph alone.
#
# "Working" means a turn is running OR a subagent it launched is still alive.
# Subagents run in the background, so the main turn ends (Stop fires) right
# after spawning them and stays idle until they report back, often minutes
# later; keyed on the turn alone, the picker showed that pane green "done"
# while its agents worked (reproduced 2026-11-05, Claude Code 2.1.318). The two
# halves are kept as separate markers and @claude_working is derived from them:
#   @claude_turn            1 while a turn runs (start .. done)
#   @claude_agent_<id>      per live subagent (agent-start .. agent-stop, or the
#                           TaskStop call that stopped it), holding
#                           its start epoch; one option per agent so parallel
#                           starts can't race a count. A marker older than
#                           CLAUDE_AGENT_TTL_SECS counts as a lost SubagentStop and is
#                           dropped (see agents_live).
#   @claude_background      how many background tasks (shells, monitors,
#                           subagents) were still running when the turn or a
#                           subagent last stopped, from the input's
#                           background_tasks[]; unset at 0. While set, Stop
#                           does not light "done".
#   @claude_hooks           claude_hooks_stamp (lib.sh) of the hooks.json this
#                           process loaded at startup; tmux_claude_panes marks
#                           a pane whose stamp differs as hooks-stale.
#
# Wired by the hooks-only session-hooks plugin
# (claude/.claude/skills/session-hooks/hooks/hooks.json, stowed into
# ~/.claude/skills/), so a new machine gets it from stow. Never also wire these
# in ~/.claude/settings.json: plugin and settings hooks both run, so every
# event would fire twice. SESSION_HOOKS_BIN overrides where the plugin finds
# this script (default ~/.config/scripts/tmux).
#   UserPromptSubmit -> claude-notify-hook.sh start          (a turn began)
#   Notification     -> claude-notify-hook.sh needs-input    (agent is asking you)
#   Stop             -> claude-notify-hook.sh done           (turn finished)
#   StopFailure      -> claude-notify-hook.sh done           (turn ended on an API error)
#   Interrupt        -> claude-notify-hook.sh interrupt      (Esc, rewind or remote stop)
#   SubagentStart    -> claude-notify-hook.sh agent-start    (a subagent began)
#   SubagentStop     -> claude-notify-hook.sh agent-stop     (a subagent finished)
#   SessionStart     -> claude-notify-hook.sh session-start  (claude (re)started)
#   PostToolUse      -> claude-notify-hook.sh tool           (a tool call: a turn is running)
#
# Known gaps, one line each; a gap reopens only on an incident:
# - A remote stop followed at once by a new prompt can let `start` take the
#   pane lock before `interrupt`, which then clears the new turn's @claude_turn.
#
# Runs inside the agent's TTY, so $TMUX_PANE names the agent's own pane. Every
# call passes it with -t: without -t, tmux acts on the attached client's
# FOCUSED pane, so an agent finishing while you look at another pane would mark
# that pane instead (reproduced on tmux 3.7c, 2026-10-22). No $TMUX_PANE means
# no pane of our own, so nothing is written. Always exits 0 so a hook can never
# block or fail Claude.
set -uo pipefail

# Hooks receive JSON on stdin. Guarded so a manual, stdin-less invocation
# can't hang on the read.
input=""
[ -t 0 ] || input="$(cat 2>/dev/null || true)"

# json_field <name> — a top-level string field of the hook input, or empty.
json_field() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$input" | jq -r --arg k "$1" '.[$k] // empty' 2>/dev/null || true
  else
    printf '%s' "$input" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" 2>/dev/null \
      | head -n1 | sed 's/.*"\([^"]*\)"$/\1/'
  fi
}

[ -n "${TMUX_PANE:-}" ] || exit 0
P="$TMUX_PANE"

case "${BASH_SOURCE[0]}" in */*) CNH_DIR="${BASH_SOURCE[0]%/*}" ;; *) CNH_DIR=. ;; esac
# shellcheck source=lib.sh
source "$CNH_DIR/lib.sh" 2>/dev/null || exit 0

# agent_opt — this hook's subagent marker name, or empty when the input carries
# no usable agent_id. Ids are hex today; anything else is stripped so the name
# stays a valid tmux option.
agent_opt() {
  local id
  id="$(json_field agent_id | tr -cd 'A-Za-z0-9_-')"
  [ -n "$id" ] && printf '@claude_agent_%s' "$id"
}

# agents_live — true while any subagent marker is fresh. Each marker holds the
# epoch its agent started. A marker older than CLAUDE_AGENT_TTL_SECS is taken as a
# SubagentStop that never arrived (an interrupted or killed agent) and is
# removed, so one lost event can't pin the pane "working" for the rest of the
# process. A non-numeric value counts as expired too.
agents_live() {
  local name val now live=1
  now="$(date +%s)"
  while read -r name val; do
    case "$name" in @claude_agent_*) ;; *) continue ;; esac
    if [[ "$val" =~ ^[0-9]+$ ]] && (( now - val < CLAUDE_AGENT_TTL_SECS )); then
      live=0
    else
      tmux set -pu -t "$P" "$name" 2>/dev/null || true
    fi
  done < <(tmux show -p -t "$P" 2>/dev/null)
  return "$live"
}

# sync_working — set @claude_working from @claude_turn and the agent markers.
sync_working() {
  if [ -n "$(tmux show -pv -t "$P" @claude_turn 2>/dev/null || true)" ] || agents_live; then
    tmux set -p -t "$P" @claude_working 1 2>/dev/null || true
  else
    tmux set -pu -t "$P" @claude_working 2>/dev/null || true
  fi
}

# background_count — how many background_tasks[] entries in the input are not
# finished, leaving out the hook's own agent: SubagentStop's list still names
# the stopping agent as running (logged 2026-12-20). Empty when the input has
# no background_tasks field, so the caller keeps the old count.
background_count() {
  command -v jq >/dev/null 2>&1 || return 0
  printf '%s' "$input" | jq -r --arg self "$(json_field agent_id)" '
    if has("background_tasks") then
      [.background_tasks[]? | select(.id != $self)
        | select((.status // "") as $s | ["completed","failed","killed","stopped","cancelled"] | index($s) | not)]
      | length
    else empty end' 2>/dev/null || true
}

sync_background() {
  local n
  n="$(background_count)"
  [[ "$n" =~ ^[0-9]+$ ]] || return 0
  if (( n > 0 )); then
    tmux set -p -t "$P" @claude_background "$n" 2>/dev/null || true
  else
    tmux set -pu -t "$P" @claude_background 2>/dev/null || true
  fi
}

# tool (PostToolUse) runs on every tool call. With the turn already marked and
# nothing to clear, it is done after one tmux read, before the lock. A
# subagent's tool calls carry agent_id and are its own markers' business: they
# must not mark the main turn, which has already stopped.
# TaskStop is the exception: the subagent it stops sends no SubagentStop, so its
# marker is cleared here, before either early exit. @claude_working is left to
# the caller's own Stop or SubagentStop, since the caller is still running.
if [ "${1:-}" = tool ]; then
  if [[ "$input" =~ \"tool_name\"[[:space:]]*:[[:space:]]*\"TaskStop\" ]] &&
    [[ "$input" =~ \"tool_response\".*\"task_id\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9_-]+)\" ]]; then
    tmux set -pu -t "$P" "@claude_agent_${BASH_REMATCH[1]}" 2>/dev/null || true
  fi
  [[ "$input" == *'"agent_id"'* ]] && exit 0
  IFS='|' read -r turn blocked < <(tmux display -p -t "$P" '#{@claude_turn}|#{@claude_blocked}' 2>/dev/null)
  [ -n "${turn:-}" ] && [ "${blocked:-}" != done ] && [ "${blocked:-}" != needs-input ] && exit 0
fi

# Serialise per pane: a Stop and a SubagentStop landing together could each
# read the other's marker before it was cleared and leave @claude_working stuck
# at 1. Best effort: without flock, or if the lock can't be had in 2s, run anyway.
claude_pane_lock "$P"

case "${1:-}" in
  start)        # UserPromptSubmit: clear any stale marker, stamp the start time
    tmux set -p -t "$P" @claude_started "$(date +%s)" 2>/dev/null || true
    tmux set -pu -t "$P" @claude_blocked 2>/dev/null || true
    tmux set -p -t "$P" @claude_turn 1 2>/dev/null || true
    tmux set -p -t "$P" @claude_working 1 2>/dev/null || true
    # Record the Claude session id on the pane. A future `wb up --resume`
    # needs it to `claude --resume <id>` instead of cold-starting the agent —
    # the one piece of a wb session that is NOT reconstructable from the task
    # file (roadmap 9b amendment, 2026-07-06 review).
    sid="$(json_field session_id)"
    [ -n "$sid" ] && { tmux set -p -t "$P" @claude_session_id "$sid" 2>/dev/null || true; }
    ;;
  needs-input)  # Notification: blocked on you (permission / question / idle prompt).
                # The idle prompt does not fire while a subagent is live: a pane
                # sat idle 165s with one running and @claude_blocked stayed unset
                # (Claude Code 2.1.335, 2026-12-03), so it can't hide "working".
    tmux set -p -t "$P" @claude_blocked needs-input 2>/dev/null || true
    ;;
  done)         # Stop, or StopFailure (an API error ended the turn, so Stop never
                # fires): turn finished. Still working while subagents run; once
                # nothing runs, light "done" only for a long-running turn, so
                # trivial sub-30s turns don't light the indicator
    tmux set -pu -t "$P" @claude_turn 2>/dev/null || true
    sync_background
    sync_working
    if ! agents_live && [ -z "$(tmux show -pv -t "$P" @claude_background 2>/dev/null || true)" ]; then
      s="$(tmux show -pv -t "$P" @claude_started 2>/dev/null || true)"
      if [ -n "$s" ] && [ "$(( $(date +%s) - s ))" -ge "$CLAUDE_DONE_MIN_SECS" ]; then
        tmux set -p -t "$P" @claude_blocked done 2>/dev/null || true
      fi
    fi
    ;;
  interrupt)    # Interrupt: Esc, a rewind or a remote stop ended the turn, and
                # neither Stop nor StopFailure fires. Without this the pane showed
                # "working" until the next prompt. Live subagents keep it working.
                # Never lit "done": whoever pressed Esc is looking at the pane.
    tmux set -pu -t "$P" @claude_turn 2>/dev/null || true
    sync_working
    ;;
  agent-start)  # SubagentStart
    opt="$(agent_opt)"
    [ -n "$opt" ] && { tmux set -p -t "$P" "$opt" "$(date +%s)" 2>/dev/null || true; }
    sync_working
    ;;
  agent-stop)   # SubagentStop: fires again if a finished agent is resumed and
                # stops a second time, so unsetting must stay idempotent
    opt="$(agent_opt)"
    [ -n "$opt" ] && { tmux set -pu -t "$P" "$opt" 2>/dev/null || true; }
    sync_background
    sync_working
    ;;
  tool)         # PostToolUse: a tool ran, so a turn is running even if it began
                # without UserPromptSubmit; a "done" or "needs-input" marker is
                # stale (an answered permission prompt keeps working)
    [ -n "$(tmux show -pv -t "$P" @claude_turn 2>/dev/null || true)" ] ||
      tmux set -p -t "$P" @claude_started "$(date +%s)" 2>/dev/null || true
    case "$(tmux show -pv -t "$P" @claude_blocked 2>/dev/null || true)" in
      done|needs-input) tmux set -pu -t "$P" @claude_blocked 2>/dev/null || true ;;
    esac
    tmux set -p -t "$P" @claude_turn 1 2>/dev/null || true
    tmux set -p -t "$P" @claude_working 1 2>/dev/null || true
    ;;
  session-start) # SessionStart: a fresh claude process in this pane (wb resume,
                 # a restart after a crash) inherits the dead one's markers. Reset
                 # them, or a dead turn or agent would show "working" forever.
                 # Not on clear/compact: those happen inside a live process, and
                 # an auto-compact runs mid-turn.
    case "$(json_field source)" in
      startup|resume)
        tmux set -pu -t "$P" @claude_turn 2>/dev/null || true
        tmux set -pu -t "$P" @claude_background 2>/dev/null || true
        tmux set -p -t "$P" @claude_hooks "$(claude_hooks_stamp)" 2>/dev/null || true
        while read -r name _; do
          case "$name" in @claude_agent_*) tmux set -pu -t "$P" "$name" 2>/dev/null || true ;; esac
        done < <(tmux show -p -t "$P" 2>/dev/null)
        sync_working
        ;;
    esac
    ;;
esac

exit 0
