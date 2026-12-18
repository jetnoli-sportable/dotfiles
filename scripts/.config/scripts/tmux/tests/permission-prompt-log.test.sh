#!/usr/bin/env bash
# Tests for permission-prompt-log.sh, the PermissionRequest hook that logs
# every permission prompt with its tool, input and the guard's reason.
#
# Run: bash scripts/.config/scripts/tmux/tests/permission-prompt-log.test.sh
set -uo pipefail

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$TMUX_DIR/permission-prompt-log.sh"
ROOT="$(mktemp -d -t perm-log.XXXXXX)"
trap 'rm -rf "$ROOT"' EXIT
LOG="$ROOT/state/claude/permission-prompts.tsv"
mkdir -p "$ROOT/home/.claude"
git init -q "$ROOT/cwd"   # git stash asks only inside a repo

fail=0
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else
    echo "FAIL - $1 (expected [$2], got [$3])"
    fail=1
  fi
}
log_req() { # <tool_name> <tool_input json> [extra env...] -- prints the hook's stdout
  local tool="$1" input="$2"
  shift 2
  jq -nc --arg t "$tool" --argjson i "$input" --arg c "$ROOT/cwd" \
    '{session_id: "sid-1", transcript_path: "/nonexistent", cwd: $c, permission_mode: "auto",
      hook_event_name: "PermissionRequest", tool_name: $t, tool_input: $i}' |
    env HOME="$ROOT/home" XDG_STATE_HOME="$ROOT/state" CLAUDE_PROJECT_DIR="" "$@" timeout 10 "$HOOK"
}
line() { sed -n "${1}p" "$LOG"; }

[ -x "$HOOK" ] || {
  echo "FAIL - hook is not executable: $HOOK"
  fail=1
}

out="$(log_req Bash '{"command":"git stash","description":"stash"}')"
assert_eq "never decides: no stdout" "" "$out"
IFS=$'\t' read -r when sid tool reason <<<"$(line 1)"
assert_eq "timestamp" 1 "$([[ "$when" =~ ^2[0-9]{3}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9]{4}$ ]] && echo 1)"
assert_eq "session id" sid-1 "$sid"
assert_eq "tool and input" "Bash git stash" "$tool"
assert_eq "the guard's reason" 1 "$([[ "$reason" == "risky-command-guard: git stash"* ]] && echo 1)"

log_req Bash '{"command":"ls -la"}' >/dev/null
assert_eq "a prompt no guard asked for: reason -" $'Bash ls -la\t-' "$(line 2 | cut -f3-)"

log_req Bash '{"command":"printf \"a\tb\"\nrm -rf build"}' >/dev/null
assert_eq "tabs and newlines folded to one line" 'Bash printf "a b" rm -rf build' "$(line 3 | cut -f3)"
assert_eq "every ask reason on the line" 1 "$([[ "$(line 3 | cut -f4)" == *"rm -r"* ]] && echo 1)"

log_req Edit "{\"file_path\":\"$ROOT/home/.claude/settings.json\",\"old_string\":\"a\",\"new_string\":\"b\"}" >/dev/null
assert_eq "Edit is summarized by its file" "Edit $ROOT/home/.claude/settings.json" "$(line 4 | cut -f3)"
assert_eq "Edit carries the guard's reason" 1 "$([[ "$(line 4 | cut -f4)" == *"settings.json"* ]] && echo 1)"

log_req WebFetch '{"url":"https://example.com/x","prompt":"read it"}' >/dev/null
assert_eq "other tools: compact input" 'WebFetch {"url":"https://example.com/x","prompt":"read it"}' "$(line 5 | cut -f3)"

long="$(printf 'x%.0s' {1..400})"
log_req Bash "{\"command\":\"echo $long\"}" >/dev/null
assert_eq "input cut to 300 characters" 300 "$(line 6 | cut -f3 | tr -d '\n' | wc -c)"

# no jq: nothing logged, exit 0, still silent
NOJQ="$ROOT/nojq"
mkdir -p "$NOJQ"
for t in bash cat date dirname mkdir tr cut readlink timeout env; do ln -s "$(command -v "$t")" "$NOJQ/$t"; done
before="$(wc -l <"$LOG")"
out="$(log_req Bash '{"command":"git stash"}' PATH="$NOJQ")"
assert_eq "no jq: exits 0" 0 "$?"
assert_eq "no jq: no stdout" "" "$out"
assert_eq "no jq: nothing logged" "$before" "$(wc -l <"$LOG")"

[ "$fail" = 0 ] && echo "ALL PASSED" || {
  echo "FAILED"
  exit 1
}
