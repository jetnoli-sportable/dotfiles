#!/usr/bin/env bash
# status-right segment: the current session's task state on one line, e.g.
#   quick · plan ▸ work ▸ review · build · #263 ready
# with the current phase highlighted (lib-phase.sh). A task with no track has
# no track name or stage, and its phase comes from its status.
# It runs every status-interval (5s), so it never calls `wb ls`: the session's
# @task option names the task file, the frontmatter gives status, track and stage,
# the track definition (`wb-store track`) gives the stage's phase and whether it is a stop stage,
# and the PR state comes from the cache `wb ls --refresh-prs` fills. When the cache stamp is
# older than 5 minutes it starts that refresh detached, so the status line
# never waits on gh. A session with no task, or a done one, prints nothing. Always exits 0.
#
# Wired in tmux.conf:  #(~/.config/scripts/tmux/wb-status-task.sh '#{session_name}')
# Env seams (tests): WB_STORE_BIN, WB_TRACKS_DIR, WB_PR_CACHE_DIR, WB_BIN.
set -uo pipefail

session="${1:-}"
task=$(tmux display-message -p ${session:+-t "$session"} '#{@task}' 2>/dev/null) || exit 0
[ -n "$task" ] && [ -f "$task" ] || exit 0

fm() { sed -n "/^---\$/,/^---\$/{s/^$1:[[:space:]]*//p}" "$task" | head -n 1; }
track=$(fm track)
stage=$(fm stage)
status=$(fm status)
[ "$status" != "done" ] || exit 0

here=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")
# shellcheck source=lib-phase.sh
. "$here/lib-phase.sh"

# The built wb-store, never wb-store.sh, which can start a build. The track
# directory is wb.sh's wb_track_dir choice.
records=""
if [ -n "$track" ] && [ -n "$stage" ]; then
  tracks_dir="${WB_TRACKS_DIR:-$here/../../../../claude/.claude/skills/track/tracks}"
  [ -n "${WB_TRACKS_DIR:-}" ] || [ -d "$tracks_dir" ] || tracks_dir="$HOME/.claude/skills/track/tracks"
  records=$(WB_TRACKS_DIR="$tracks_dir" "${WB_STORE_BIN:-$HOME/.local/bin/wb-store}" track show -- "$track" 2>/dev/null)
fi

# Theme colours (catppuccin mocha): the track in yellow, the current phase in
# bold mauve, the other two dimmed, then back to the text colour the rest of
# status-right uses. #[default] would drop the bar's own.
# tmux expands this output as a format, so a # from the task file is doubled.
phases="plan ▸ work ▸ review"
phase=$(wb_phase "$status" "$track" "$stage" "$records")
[ -n "$phase" ] && phases="${phases/"$phase"/"#[fg=#cba6f7,bold]$phase#[fg=#7f849c,nobold]"}"
out="#[fg=#7f849c]$phases#[fg=#cdd6f4]"
[ -n "$track" ] && out="#[fg=#f9e2af]${track//#/##}#[fg=#cdd6f4] · $out"
[ -n "$track" ] && [ -n "$stage" ] && out="$out · ${stage//#/##}"
[ "$status" = paused ] && out="$out · paused"
kind=$(awk -F'\t' -v s="$(wb_stage_id "$stage" "$records")" '$1 == "stage" && $2 == s { print $3 }' <<<"$records")
[ "$kind" = stop ] && out="$out · waiting: you"

cache="${WB_PR_CACHE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/wb/pr}"
stem=$(basename "$task" .md)
if [ -f "$cache/$stem.json" ]; then
  json=$(cat "$cache/$stem.json")
  num=$(printf '%s' "$json" | sed -n 's/.*"number":[[:space:]]*\([0-9][0-9]*\).*/\1/p')
  state=$(printf '%s' "$json" | sed -n 's/.*"state":[[:space:]]*"\([a-z]*\)".*/\1/p')
  if [ -n "$num" ]; then
    case "$state" in
      open) out="$out · #$num ready" ;;
      draft | merged | closed) out="$out · #$num $state" ;;
      *) out="$out · #$num" ;;
    esac
  fi
fi

printf '%s\n' "$out"

stamp="$cache/.refresh-stamp"
if [ ! -e "$stamp" ] || [ -n "$(find "$stamp" -mmin +5 2>/dev/null)" ]; then
  wb_bin="${WB_BIN:-$(command -v wb || echo "$HOME/.config/scripts/tmux/wb.sh")}"
  mkdir -p "$cache" 2>/dev/null && touch "$stamp" 2>/dev/null &&
    { setsid "$wb_bin" ls --refresh-prs >/dev/null 2>&1 </dev/null & } 2>/dev/null
fi
exit 0
