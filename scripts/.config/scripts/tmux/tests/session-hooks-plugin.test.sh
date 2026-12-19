#!/usr/bin/env bash
# Tests for the session-hooks plugin: the one hooks-only skills-dir plugin at
# claude/.claude/skills/session-hooks/ that registers every session hook (pane
# state, context nudge, reply log, reader lens, wb continue, review queue).
# The manifest parses; hooks.json registers exactly the hooks in WANT below,
# each synchronous, through the SESSION_HOOKS_BIN form, to a script that exists
# and dispatches the verb; and nothing is duplicated into
# settings.recommended.json (plugin and settings hooks both run, so a copy there
# would fire every event twice).
#
# Why a plugin: stow carries it to a new machine; hook entries in the untracked
# ~/.claude/settings.json never travel.
#
# Static checks only: no tmux, no claude, no hook is executed.
#
# Run: bash scripts/.config/scripts/tmux/tests/session-hooks-plugin.test.sh
set -uo pipefail

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$TMUX_DIR/../../../.." && pwd)"
PLUGIN="$REPO/claude/.claude/skills/session-hooks"
HOOKS="$PLUGIN/hooks/hooks.json"
MANIFEST="$PLUGIN/.claude-plugin/plugin.json"
SETTINGS="$REPO/claude/.claude/settings.recommended.json"

fail=0
ok() { echo "ok   - $1"; }
bad() {
  echo "FAIL - $1${2:+ ($2)}"
  fail=1
}
assert_eq() { [ "$2" = "$3" ] && ok "$1" || bad "$1" "expected [$2], got [$3]"; }

# Every hook the plugin registers: event script verb timeout ("-" for no verb).
WANT="$(
  sort <<'EOF'
Interrupt claude-notify-hook.sh interrupt 5
Interrupt wb-review-hook.sh hook-interrupt 5
Notification claude-notify-hook.sh needs-input 5
PostToolUse context-nudge-hook.sh post-tool-use 5
SessionEnd claude-reply-log.sh hook-session-end 5
SessionStart claude-notify-hook.sh session-start 5
SessionStart wb-continue-hook.sh hook-session-start 5
SessionStart wb-review-hook.sh hook-session-start 5
Stop claude-notify-hook.sh done 5
Stop claude-reply-log.sh hook-stop 5
Stop context-nudge-hook.sh stop 5
Stop reader-lens.py stop 5
Stop wb-continue-hook.sh hook-stop 5
Stop wb-review-hook.sh hook-stop 5
Stop wb-turn-snapshot.sh stop 10
StopFailure claude-notify-hook.sh done 5
StopFailure wb-review-hook.sh hook-stop-failure 5
StopFailure wb-turn-snapshot.sh stop 10
SubagentStart claude-notify-hook.sh agent-start 5
SubagentStop claude-notify-hook.sh agent-stop 5
UserPromptSubmit claude-notify-hook.sh start 5
UserPromptSubmit reader-lens.py prompt 3
UserPromptSubmit reply-format-hook.sh - 5
UserPromptSubmit wb-review-hook.sh hook-prompt 5
UserPromptSubmit wb-turn-snapshot.sh prompt 5
EOF
)"

# --- manifest ---------------------------------------------------------------
jq -e . "$MANIFEST" >/dev/null 2>&1 && ok "plugin.json parses" || bad "plugin.json parses"
assert_eq "plugin name equals its folder" session-hooks "$(jq -r .name "$MANIFEST" 2>/dev/null)"
assert_eq "manifest keys are name/description/author only" '["author","description","name"]' \
  "$(jq -c 'keys' "$MANIFEST" 2>/dev/null)"
[ ! -e "$PLUGIN/SKILL.md" ] && ok "plugin dir carries no SKILL.md (hooks only)" ||
  bad "plugin dir carries no SKILL.md (hooks only)"

# --- hooks.json -------------------------------------------------------------
jq -e . "$HOOKS" >/dev/null 2>&1 && ok "hooks.json parses" || bad "hooks.json parses"
assert_eq "one entry per event" 0 "$(jq '[.hooks[] | select(length != 1)] | length' "$HOOKS" 2>/dev/null)"
assert_eq "Notification matches every notification type" '*' "$(jq -r '.hooks.Notification[0].matcher' "$HOOKS" 2>/dev/null)"
assert_eq "every hook is type command" 0 "$(jq '[.hooks[][].hooks[] | select(.type != "command")] | length' "$HOOKS" 2>/dev/null)"
assert_eq "no hook is async" 0 "$(jq '[.hooks[][].hooks[] | select(.async == true)] | length' "$HOOKS" 2>/dev/null)"

# Resolve each command the way the hook runner's shell would, with
# SESSION_HOOKS_BIN pointed at the repo (HOME bogus so a fallback can't pass).
got=""
while IFS=$'\t' read -r ev timeout cmd; do
  case "$cmd" in
    '"${SESSION_HOOKS_BIN:-$HOME/.config/scripts/tmux}/'*) ;;
    *) bad "$ev: command uses the SESSION_HOOKS_BIN form" "$cmd" ;;
  esac
  # shellcheck disable=SC2016
  path="$(SESSION_HOOKS_BIN="$TMUX_DIR" HOME=/nonexistent bash -c 'eval "set -- $1"; printf %s "$1"' _ "$cmd")"
  # shellcheck disable=SC2016
  verb="$(SESSION_HOOKS_BIN="$TMUX_DIR" HOME=/nonexistent bash -c 'eval "set -- $1"; printf %s "${2:-}"' _ "$cmd")"
  script="$(basename "$path")"
  [ -x "$path" ] && ok "$ev $script: exists and is executable" || bad "$ev $script: exists and is executable" "$path"
  if [ -n "$verb" ]; then
    # The scripts dispatch in different styles (case arms, a Python tuple), so
    # this only asks that code outside comments names the verb.
    [ "$(/usr/bin/grep -vE '^[[:space:]]*#' "$path" 2>/dev/null | /usr/bin/grep -cwF -- "$verb")" -gt 0 ] &&
      ok "$ev $script: dispatches $verb" || bad "$ev $script: dispatches $verb"
  fi
  got+="$ev $script ${verb:--} $timeout"$'\n'
done < <(jq -r '.hooks | to_entries[] | .key as $ev | .value[].hooks[] | [$ev, (.timeout | tostring), .command] | @tsv' "$HOOKS" 2>/dev/null)
assert_eq "registers exactly the wanted hooks" "$WANT" "$(printf %s "$got" | sort)"

# --- no duplicate wiring in settings ----------------------------------------
jq -e . "$SETTINGS" >/dev/null 2>&1 && ok "settings.recommended.json parses" || bad "settings.recommended.json parses"
for script in $(awk '{print $2}' <<<"$WANT" | sort -u); do
  assert_eq "settings.recommended.json names no $script" 0 \
    "$(jq --arg s "$script" '[.. | strings | select(contains($s))] | length' "$SETTINGS")"
done

# --- the old per-plugin overrides are gone ----------------------------------
assert_eq "no skill file names an old *_BIN override" "" \
  "$(/usr/bin/grep -rlE 'CONTEXT_NUDGE_BIN|PANE_STATUS_BIN|REPLY_LOG_BIN|WB_CONTINUE_BIN|WB_REVIEW_BIN' "$REPO/claude/.claude/skills" 2>/dev/null)"

if [ "$fail" -eq 0 ]; then echo "ALL PASSED"; else echo "FAILED"; fi
exit "$fail"
