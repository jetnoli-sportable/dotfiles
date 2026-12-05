#!/usr/bin/env bash
# Claude Code UserPromptSubmit hook (reply-log plugin): when Jet's prompt has two
# or more numbered points (`1.` or `1)` starting a line), adds a note asking for
# one heading per point with his numbering. The reply-log view (prefix+v) jumps
# between those headings with ]] / [[ and shows the point each one answers (K).
# Prompts without numbered points get nothing, so it costs nothing on them.
# Always exits 0; prints nothing it can't decide on.

payload="$(cat)"
command -v jq >/dev/null 2>&1 || exit 0
prompt="$(jq -r '.prompt // empty' <<<"$payload" 2>/dev/null)" || exit 0
points="$(grep -cE '^[[:space:]]*[0-9]{1,2}[.)][[:space:]]' <<<"$prompt")"
[ "${points:-0}" -ge 2 ] || exit 0

jq -n --arg ctx "Jet numbered his points. In the reply, answer each under its own \`## N. <short title>\` heading using his number N, in his order. Start each with one italic line restating his point, and make each answer readable without the others. Put any link or file path an answer produces on that answer's last line. The closing Needs you / Nothing needed line still ends the reply." \
  '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: $ctx}}'
