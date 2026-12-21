#!/usr/bin/env bash
# status-right segment: the current session's task state on one line, e.g.
#   fix · build · #263 ready      fix · merge · waiting: you
# It runs every status-interval (5s), so it never calls `wb ls`: the session's
# @task option names the task file, the frontmatter gives track and stage, the
# track definition says whether the stage is a stop stage, and the PR state
# comes from the cache `wb ls --refresh-prs` fills. When the cache stamp is
# older than 5 minutes it starts that refresh detached, so the status line
# never waits on gh. A session with no task prints nothing. Always exits 0.
#
# Wired in tmux.conf:  #(~/.config/scripts/tmux/wb-status-task.sh '#{session_name}')
# Env seams (tests): WB_TRACKS_DIR, WB_PR_CACHE_DIR, WB_BIN.
set -uo pipefail

session="${1:-}"
task=$(tmux display-message -p ${session:+-t "$session"} '#{@task}' 2>/dev/null) || exit 0
[ -n "$task" ] && [ -f "$task" ] || exit 0

fm() { sed -n "/^---\$/,/^---\$/{s/^$1:[[:space:]]*//p}" "$task" | head -n 1; }
track=$(fm track)
stage=$(fm stage)
[ -n "$track" ] || exit 0

out="$track"
[ -n "$stage" ] && out="$out · $stage"

tracks_dir="${WB_TRACKS_DIR:-$HOME/.claude/skills/track/tracks}"
if [ -n "$stage" ] && [ -f "$tracks_dir/$track.md" ]; then
  kind=$(awk -v s="$stage" '
    /^## /          { in_st = ($0 == "## Stages"); next }
    in_st && /^- /  { split(substr($0, 3), f, /[[:space:]]*\|[[:space:]]*/)
                      if (f[1] == s) { print f[2]; exit } }' "$tracks_dir/$track.md")
  [ "$kind" = stop ] && out="$out · waiting: you"
fi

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
