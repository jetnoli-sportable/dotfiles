#!/usr/bin/env bash
# Shared helpers for the tmux scripts in this directory.
# Sourced by session.sh and claude-sessions.sh — keeps the
# attach/switch logic (and the fd-binary quirk) in one place.

# fd ships as `fdfind` on Debian/Ubuntu. Shell aliases don't apply inside
# scripts, so resolve the real executable once.
FD_BIN="$(command -v fdfind || command -v fd || true)"

# tmux_ensure_session <name> <dir> — create a detached session if absent.
# Uses the `=` exact-name match so "03" never attaches to "03-foo".
tmux_ensure_session() {
  tmux has-session -t "=$1" 2>/dev/null || tmux new-session -d -s "$1" -c "$2"
}

# tmux_focus <name> — bring a session to the foreground.
tmux_focus() {
  if [ -n "${TMUX:-}" ]; then
    tmux switch-client -t "=$1"
  else
    tmux attach -t "=$1"
  fi
}

# tmux_attach_or_create <name> <dir> — ensure the session exists, then focus it.
tmux_attach_or_create() {
  tmux_ensure_session "$1" "$2"
  tmux_focus "$1"
}

# tmux_find_claude_pane <cwd> — print the session:window.pane target of the
# Claude Code pane running in <cwd> (first match wins), or exit 1 if none.
# Reuses the same `pane_current_command == claude` detection as the picker.
tmux_find_claude_pane() {
  local cwd="$1" cmd sess win pane path
  while IFS='|' read -r cmd sess win pane path; do
    [ "$cmd" = "claude" ] || continue
    [ "$path" = "$cwd" ] || continue
    printf '%s:%s.%s\n' "$sess" "$win" "$pane"
    return 0
  done < <(tmux list-panes -a -F \
    '#{pane_current_command}|#{session_name}|#{window_index}|#{pane_index}|#{pane_current_path}')
  return 1
}

# tmux_goto_pane <target> — focus a specific session:window.pane target.
tmux_goto_pane() {
  local target="$1" session winpane window
  session="${target%%:*}"
  winpane="${target#*:}"   # window.pane
  window="${winpane%%.*}"
  if [ -n "${TMUX:-}" ]; then
    tmux switch-client -t "$session"
    tmux select-window -t "$session:$window"
    tmux select-pane -t "$target"
  else
    tmux attach -t "$session" \; select-window -t "$session:$window" \; select-pane -t "$target"
  fi
}

# tmux_code_repos — every git repo dir under ~/code (by .git presence) plus a
# short allow-list of dirs that live outside ~/code's flat layout. Shared by
# session.sh and wb.sh so repo discovery stays in one place.
tmux_code_repos() {
  local extra=(
    "$HOME/code/notes"
    "$HOME/code/daemon"
  )
  { printf '%s\n' "${extra[@]}"
    "$FD_BIN" --type d --hidden --no-ignore-vcs \
      --exclude .terraform --exclude node_modules \
      '^\.git$' "$HOME/code" -X dirname
  } | sort -u
}

# tmux_pane_awaiting_input <target> — true if the pane is showing a modal that
# needs YOU (a permission prompt or AskUserQuestion menu) rather than sitting
# idle. Calibrated against Claude Code v2.1.179: every such modal drops the
# `-- INSERT --` input box and shows an "Esc to cancel" footer (permission
# prompts additionally say "Do you want to proceed?"). Idle and working panes
# always keep `-- INSERT --`. If a future Claude Code changes this modal UI,
# this pair of greps is the one thing to recalibrate (capture a live prompt
# with `tmux capture-pane -ep -t <target>` and compare).
# Builtins, not tail and grep: the picker runs this per waiting pane every 3 s.
# No pattern spans a newline, so a substring test matches what grep did.
tmux_pane_awaiting_input() {
  local screen; local -a lines
  mapfile -t lines < <(tmux capture-pane -ep -t "$1" 2>/dev/null)
  local from=$(( ${#lines[@]} > 20 ? ${#lines[@]} - 20 : 0 ))
  printf -v screen '%s\n' "${lines[@]:from}"
  [[ "$screen" != *'-- INSERT --'* ]] && [[ "$screen" == *'Esc to cancel'* \
    || "$screen" == *'Do you want to proceed'* || "$screen" == *'Do you want to run'* ]]
}

# Claude's running-turn footer line, e.g. "✻ Harmonizing… (1m 12s · ↓ 3.1k tokens".
CLAUDE_RUNNING_LINE_RE='…[[:space:]]\(([0-9]+[hms][[:space:]]?)+·'

# tmux_pane_turn_running <target> — true when the pane's footer shows
# CLAUDE_RUNNING_LINE_RE. The extra busy signal for a hooks-stale pane, which
# may have missed the event that sets @claude_working.
tmux_pane_turn_running() {
  local -a lines; local line
  mapfile -t lines < <(tmux capture-pane -p -t "$1" 2>/dev/null)
  local from=$(( ${#lines[@]} > 20 ? ${#lines[@]} - 20 : 0 ))
  for line in "${lines[@]:from}"; do
    [[ "$line" =~ $CLAUDE_RUNNING_LINE_RE ]] && return 0
  done
  return 1
}

# tmux_claude_panes [session] — emit one row per running Claude pane, tab-separated:
#   <rank>\t<target>\t<status>\t<task>\t<hooks>
# rank orders needs-input(0) before done/waiting(1) before working and
# background(2) before idle(3), so callers surface the agent that's actually
# blocking you first. background: the turn ended but background tasks it
# started (shells, monitors, subagents) still run (@claude_background).
# hooks is "stale" when the pane's @claude_hooks stamp is missing or isn't
# claude_hooks_stamp: that process loaded hooks other than the installed ones,
# so it may have missed events. @claude_working and @claude_background are
# still trusted, and the screen footer (tmux_pane_turn_running) can upgrade the
# pane to working; done and needs-input are ignored. A process whose hooks
# stopped running keeps its last working/background value until it restarts.
# Empty otherwise, and when no hooks.json is installed.
# Pass a session name to scope to just that session's panes (used by wb's
# per-session urgency check); omit to scan every session (claude-sessions.sh).
# See tmux_pane_awaiting_input for the "needs input" modal-detection note —
# this is the single shared home for that calibration.
#
# The title glyph alone can no longer tell "working" from "idle at the
# prompt": this case was calibrated against Claude Code v2.1.179, where an
# active turn showed a distinct braille-spinner glyph and only an idle prompt
# showed "✳". Confirmed live against v2.1.241: the title glyph is a static
# "✳" during BOTH an actively-generating turn and a genuinely idle one, so
# the glyph case can no longer reach its
# "working" branch for a real agent — every in-progress session read back as
# "waiting" until Stop fired. @claude_working (claude-notify-hook.sh: set while
# a turn or a subagent it launched runs) is the ground-truth fix for that; the
# glyph stays as the fallback for a pane with no hook data (e.g. an older
# Claude Code build, or claude launched outside wb's hook-managed settings).
tmux_claude_panes() {
  local scope="${1:-}" want
  local cmd sess win pane blocked working background hooks title target glyph task status rank stale
  want="$(claude_hooks_stamp)"
  while IFS='|' read -r cmd sess win pane blocked working background hooks title; do
    [ "$cmd" = "claude" ] || continue
    [ -z "$scope" ] || [ "$sess" = "$scope" ] || continue
    target="$sess:$win.$pane"
    glyph="${title%% *}"          # leading token
    task="${title#* }"            # everything after it
    [ "$task" = "$title" ] && task=""   # no space => no task text
    case "$glyph" in
      ✳)               status="waiting"; rank=1 ;;   # turn finished, idle at the prompt
      ""|[A-Za-z0-9]*) status="idle";    rank=3 ;;   # plain text, no spinner
      *)               status="working"; rank=2 ;;   # a spinner glyph
    esac
    stale=""
    [ -n "$want" ] && [ "$hooks" != "$want" ] && stale="stale"
    # "needs input" — BLOCKED on you, not merely idle. Two signals:
    #   (1) @claude_blocked: a marker the agent sets on its own pane before it
    #       blocks on an nvim buffer (the /decide buffer). That block shows a
    #       spinner in the pane, so a content scan can't see it — hence the
    #       explicit marker. Its value (e.g. "nvim-buffer") is the reason why.
    #   (2) a live permission / AskUserQuestion menu (tmux_pane_awaiting_input).
    #       Such modals carry the ✳ glyph, so only ✳ ("waiting") panes are scanned.
    # A pushed marker (claude-notify-hook.sh) is ground truth and beats the glyph:
    #   "done"  -> a long turn just finished (Stop hook); awaiting you, rank 1
    #   any other non-empty value (needs-input / nvim-buffer / ...) -> blocked, rank 0
    # With hooks installed the content scan is a fallback for unmarked ✳ panes.
    # A stale pane's done and needs-input may be out of date, so they are
    # ignored. nvim-buffer comes from /decide's open-buffer.sh, not a hook, and
    # no screen scan can see it, so it counts on any pane.
    if [ -n "$stale" ]; then
      case "$blocked" in done|needs-input) blocked="" ;; esac
    fi
    if [ "$blocked" = done ]; then
      status="done"; rank=1
    elif [ -n "$blocked" ]; then
      status="needs-input"; rank=0
    elif [ "$status" = "waiting" ] && tmux_pane_awaiting_input "$target"; then
      status="needs-input"; rank=0
    elif [ "$status" = "waiting" ] && [ "$working" = "1" ]; then
      status="working"; rank=2   # @claude_working: a turn is actually running (see above)
    elif [ -n "$stale" ] && tmux_pane_turn_running "$target"; then
      status="working"; rank=2
    elif [ "$status" = "waiting" ] && [ -n "$background" ]; then
      status="background"; rank=2
    fi
    [ -n "$task" ] || task="Claude Code"
    printf '%d\t%s\t%s\t%s\t%s\n' "$rank" "$target" "$status" "$task" "$stale"
  done < <(tmux list-panes -a -F \
    '#{pane_current_command}|#{session_name}|#{window_index}|#{pane_index}|#{@claude_blocked}|#{@claude_working}|#{@claude_background}|#{@claude_hooks}|#{pane_title}')
}

# wb_live_agent_count — total live `claude` panes across every tmux session
# on this server (R7). Deliberately NOT built on tmux_claude_panes: that
# function does a full needs-input/working/waiting classification for every
# pane — including a `tmux capture-pane` + two greps per "waiting" pane
# (tmux_pane_awaiting_input, above) — all of which this count would discard.
# This is the same minimal `pane_current_command == claude` query the
# claude() wrapper (zsh/.zshrc) uses directly, since zsh can't call this bash
# function (separate process) — the two are independently-maintained copies
# of one predicate, not a shared implementation; keep them in sync if the
# definition of "live" ever changes.
wb_live_agent_count() {
  # `|| true`: grep -c exits 1 on zero matches (the common case — no live
  # agents), which would otherwise abort any caller running under `set -e`
  # (wb.sh does) at this command substitution — same idiom wb.sh's own
  # zero-count helpers already use (e.g. wb.sh:3846, :5254).
  tmux list-panes -a -F '#{pane_current_command}' 2>/dev/null | grep -cx claude || true
}

# tmux_session_agent_state <session> — tri-state liveness check for a wb
# session's ":agent" window: "dead" (no exact "=<session>" tmux session
# exists at all), "unknown" (the session exists, but its ":agent" pane
# either doesn't exist or isn't running a claude process — e.g. a prior
# spawn's boot-ready timeout leaves the session behind with nothing killing
# it, or a bare `wb new` (no --agent) deliberately leaves the "agent"
# window as an idle shell, wb_layout_session wb.sh:210-214), or "alive"
# (the session exists AND the ":agent" pane's pane_current_command is
# exactly "claude"). Extracted from handoff.sh's own switch-path check — a
# pure relocation of that field-proven two-stage check (see that call
# site's own comment for the "zombie session" scenario it guards against),
# not a rewrite: only the return value changed shape, from a 0/1 flag to
# this 3-way string. handoff.sh's own caller today still only tells alive
# apart from not-alive and folds dead/unknown into the same branch; a
# lock-contention caller (a future, separate unit) needs the two told
# apart to decide whether a lock holder can be treated as an orphan.
tmux_session_agent_state() {
  local session="$1"
  tmux has-session -t "=$session" 2>/dev/null || { echo dead; return; }
  if [ "$(tmux list-panes -t "=$session:agent" -F '#{pane_current_command}' 2>/dev/null)" = "claude" ]; then
    echo alive
  else
    echo unknown
  fi
}

# tmux_capture_pane <pane> — the pane's current screen, colours kept. A seam
# for tests of tmux_input_pending.
tmux_capture_pane() { tmux capture-pane -ep -t "$1" 2>/dev/null; }

# tmux_input_pending <pane> — true when text is on Claude's input line or no
# input line is on screen (a dialog, a menu, an unreadable screen: fail closed);
# TMUX_INPUT says which, "text" or "none". False only when the input line is
# empty. The input line is the last line that starts with the prompt glyph
# followed by a no-break space (transcript lines use a plain space). An empty
# line is blank or shows a dim placeholder; typed text is not dim.
# shellcheck disable=SC2034 # TMUX_INPUT is read by the callers
tmux_input_pending() {
  local screen line plain rest prompt=$'\xe2\x9d\xaf\xc2\xa0' found="" ext
  ext="$(shopt -p extglob)"
  shopt -s extglob
  screen="$(tmux_capture_pane "$1")" || screen=""
  while IFS= read -r line; do
    plain="${line//$'\e'\[*([0-9;])m/}"
    [[ "$plain" == "$prompt"* ]] && found="$line"
  done <<<"$screen"
  eval "$ext"
  TMUX_INPUT=none
  [ -n "$found" ] || return 0
  rest="${found#*"$prompt"}"
  rest="${rest//$'\e'\[[039]m/}"
  rest="${rest//$'\e'\[49m/}"
  rest="${rest//$'\e'\[m/}"
  while [[ "$rest" == *[[:space:]] ]]; do rest="${rest%?}"; done
  TMUX_INPUT=text
  [ -n "$rest" ] && [[ "$rest" != $'\e[2m'* ]]
}

# tmux_settle <pane> <need_ms> <max_ms> — wait until @claude_working has been
# empty for the whole settle time (the notify hook clears it on Stop, alongside
# the caller's own hook); false when it stays set, or is set again, past the
# overall limit.
tmux_settle() {
  local need="$2" max="$3" t0 now clear_since="" working
  t0="${EPOCHREALTIME/./}"
  while :; do
    now="${EPOCHREALTIME/./}"
    working="$(tmux show -pv -t "$1" @claude_working 2>/dev/null)"
    if [ -n "$working" ]; then
      clear_since=""
    else
      [ -n "$clear_since" ] || clear_since="$now"
      [ $(((now - clear_since) / 1000)) -ge "$need" ] && return 0
    fi
    [ $(((now - t0) / 1000)) -ge "$max" ] && return 1
    sleep 0.1
  done
}

# claude-notify-hook.sh reads these and claude_pane_lock, so the hook and the
# helpers below share one definition of its "done" rule, agent marker lifetime
# and lock.
CLAUDE_DONE_MIN_SECS=30
CLAUDE_AGENT_TTL_SECS=7200

# claude_hooks_stamp — a short hash of the installed session-hooks hooks.json
# ($SESSION_HOOKS_JSON overrides the path); empty when it can't be read.
# claude-notify-hook.sh stamps it on the pane at startup, and tmux_claude_panes
# compares: a process keeps the hooks it loaded, so after a hook change it may
# miss events until it restarts, and after a plugin rename (as in #259) its
# hooks may not run at all, which leaves its markers at their last value.
claude_hooks_stamp() {
  local f="${SESSION_HOOKS_JSON:-$HOME/.claude/skills/session-hooks/hooks/hooks.json}" sum
  sum="$(cksum <"$f" 2>/dev/null)" || return 0
  printf '%s' "${sum%% *}"
}

# claude_pane_lock <pane> — take claude-notify-hook.sh's per-pane lock on fd 9
# for the rest of the calling shell (run it in a subshell to scope it). Best
# effort, as there: without flock, or after 2 s, carry on.
claude_pane_lock() {
  local lock="${XDG_RUNTIME_DIR:-/tmp}/claude-notify-hook-${1#%}.lock"
  if command -v flock >/dev/null 2>&1 && exec 9>>"$lock" 2>/dev/null; then
    flock -w 2 9 2>/dev/null || true
  fi
}

# claude_pane_live <pane> — a turn is running on the pane or a subagent marker
# is fresh (what claude-notify-hook.sh's sync_working and agents_live derive).
claude_pane_live() {
  local name val
  while read -r name val; do
    case "$name" in
      # show -p prints an empty value as '' or ""
      @claude_turn) [ -n "$val" ] && [ "$val" != "''" ] && [ "$val" != '""' ] && return 0 ;;
      @claude_agent_*) [[ "$val" =~ ^[0-9]+$ ]] && ((EPOCHSECONDS - val < CLAUDE_AGENT_TTL_SECS)) && return 0 ;;
    esac
  done < <(tmux show -p -t "$1" 2>/dev/null)
  return 1
}

# claude_pane_flag_done <pane> — claude-notify-hook.sh's "done" rule: with
# nothing live, a turn that started at least CLAUDE_DONE_MIN_SECS ago lights
# @claude_blocked done. A second argument "idle" says the caller already found
# the pane not live, skipping the check.
claude_pane_flag_done() {
  local s
  [ "${2:-}" = idle ] || ! claude_pane_live "$1" || return 0
  s="$(tmux show -pv -t "$1" @claude_started 2>/dev/null)"
  [[ "$s" =~ ^[0-9]+$ ]] && ((EPOCHSECONDS - s >= CLAUDE_DONE_MIN_SECS)) || return 0
  tmux set -p -t "$1" @claude_blocked "done" 2>/dev/null
  return 0
}
