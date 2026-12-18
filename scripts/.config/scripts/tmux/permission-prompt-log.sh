#!/usr/bin/env bash
# permission-prompt-log.sh — PermissionRequest hook: log every permission prompt with its tool, input and the guard's reason.
#
# Claude Code runs it just before it shows a permission prompt, main agent and
# subagents alike. It appends one tab-separated line to PERMISSION_PROMPT_LOG:
# local time, session id, the tool and a short form of its input (one line,
# at most 300 characters), and the reason a guard asked, or `-` when no guard
# did (Claude Code raised the prompt itself). Counting these lines is the only
# record of how often Jet is asked: an approved prompt leaves no mark in the
# transcript.
#
# The hook input carries no reason, so the two PreToolUse guards beside this
# script are run again on the same tool call; they are deterministic and
# take about 50 ms. Log only: it never prints a decision, so the prompt shows
# as it would without it. Fails silent (no jq, a guard missing).
set -uo pipefail

PERMISSION_PROMPT_LOG="${PERMISSION_PROMPT_LOG:-${XDG_STATE_HOME:-$HOME/.local/state}/claude/permission-prompts.tsv}"

[ -t 0 ] && exit 0
payload="$(cat)"
[ -n "$payload" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

dir="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
pre="$(printf '%s' "$payload" | jq -c '.hook_event_name = "PreToolUse"' 2>/dev/null)" || exit 0
reasons=""
for guard in "$dir/risky-command-guard.sh" "$dir/tasks-git-hooks/pretooluse-guard.sh"; do
  [ -x "$guard" ] || continue
  r="$(printf '%s' "$pre" | timeout 5 "$guard" 2>/dev/null |
    jq -r 'select(.hookSpecificOutput.permissionDecision == "ask") | .hookSpecificOutput.permissionDecisionReason' 2>/dev/null)"
  [ -n "$r" ] && reasons+="${reasons:+; }$r"
done

IFS=$'\037' read -r sid tool < <(printf '%s' "$payload" | jq -r '
  (.session_id // "") + "\u001f" + (.tool_name // "") + " "
  + ((.tool_input.command // .tool_input.file_path // .tool_input.skill
      // (.tool_input | tojson)) | tostring)
  | gsub("[\\t\\n\\r ]+"; " ")' 2>/dev/null) || exit 0

mkdir -p "$(dirname "$PERMISSION_PROMPT_LOG")" 2>/dev/null || exit 0
printf '%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$sid" \
  "$(printf '%s' "$tool" | cut -c1-300)" \
  "$(printf '%s' "${reasons:--}" | tr -s '\t\n\r ' ' ')" >>"$PERMISSION_PROMPT_LOG" 2>/dev/null
exit 0
