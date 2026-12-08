#!/usr/bin/env bash
# Claude Code hook (PostToolUse and Stop): once a session's context passes the
# threshold, nudges the model (PostToolUse additionalContext) and tells the user
# (Stop systemMessage), each once per session. Reads the token count and the
# percentage from the statusline cache. Never blocks or forces a turn; anything
# it can't evaluate passes with no output, exit 0.
#
# The threshold is a token count (CLAUDE_CONTEXT_NUDGE_TOKENS, default 300000),
# not a percentage: since Claude Code 2.1.336 used_percentage counts against the
# auto-compact window (about 400k on 1M models since 2.1.334), not the 1M
# window, so a fixed percentage changed meaning under us. The percentage stays
# as a backstop (CLAUDE_CONTEXT_NUDGE_BACKSTOP_PCT, default 85), so the nudge
# still comes before auto-compact if that window ever drops below the token
# threshold.

exec 2>/dev/null
command -v jq >/dev/null || exit 0

verb="${1:-}"
case "$verb" in
post-tool-use) suffix=model ;;
stop) suffix=user ;;
*) exit 0 ;;
esac

payload="$(cat)"
[ -n "$payload" ] || exit 0
# '|' rather than a tab: read would merge empty tab-separated fields
IFS='|' read -r sid agent < <(jq -r '"\(.session_id // "")|\(.agent_id // "")"' <<<"$payload")
[ -z "$agent" ] || exit 0
[[ "$sid" =~ ^[A-Za-z0-9-]+$ ]] || exit 0

marker_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude/context-nudge"
marker="$marker_dir/$sid.$suffix"
[ ! -e "$marker" ] || exit 0

cache="${CLAUDE_STATUS_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/claude-status}/$sid.json"
# tokens or pct may be absent ("-"); a cache from before context_tokens was
# written has only the percentage, so only the backstop applies to it
read -r tokens pct ts < <(jq -r 'select(.ts | type == "number")
  | def n: if type == "number" then floor else "-" end;
  "\(.context_tokens | n) \(.context_pct | n) \(.ts | floor)"' "$cache")
[ -n "$ts" ] || exit 0

threshold="${CLAUDE_CONTEXT_NUDGE_TOKENS:-300000}"
[[ "$threshold" =~ ^[0-9]+$ ]] || threshold=300000
backstop="${CLAUDE_CONTEXT_NUDGE_BACKSTOP_PCT:-85}"
[[ "$backstop" =~ ^[0-9]+$ ]] || backstop=85
max_age="${CLAUDE_CONTEXT_NUDGE_MAX_AGE:-300}"
[[ "$max_age" =~ ^[0-9]+$ ]] || max_age=300

printf -v now '%(%s)T' -1
[ $((now - ts)) -le "$max_age" ] || exit 0
if [ "$tokens" != - ] && [ "$tokens" -ge "$threshold" ]; then
  why="Context has passed $((threshold / 1000))k tokens."
elif [ "$pct" != - ] && [ "$pct" -ge "$backstop" ]; then
  why="Context is at ${pct}% of the auto-compact window."
else
  exit 0
fi

# Claim the marker before printing: parallel tool calls run this hook at once,
# and only the one whose noclobber create wins may print. Unwritable still prints.
mkdir -p "$marker_dir"
if ! (set -C; : >"$marker"); then
  [ ! -e "$marker" ] || exit 0
fi

msg="$why Finish the current unit, commit, then run /wb-continue to carry on in a fresh session. The convention is that /ce-work builds hand off at a unit boundary once past the threshold."

case "$verb" in
post-tool-use)
  jq -n --arg m "$msg" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}' ;;
stop)
  jq -n --arg m "$msg" '{systemMessage: $m}' ;;
esac
exit 0
