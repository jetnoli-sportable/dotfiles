#!/usr/bin/env bash
# Tests for `wb down --pause` — plain-bash assertions against a fixture store
# and a real (but throwaway) tmux session.
# Sources wb.sh (safe: see the BASH_SOURCE guard at the bottom of wb.sh) to
# call cmd_down directly against fixture tmux state. --pause shelves a task ON
# PURPOSE (the progress axis): status paused, set inside cmd_down's one lock
# and winning over the open-PR review flip, one `wb pause (auto)` handoff
# entry, and the session closed. wb-down.test.sh covers plain `wb down`.
# Run: bash scripts/.config/scripts/tmux/tests/wb-down-pause.test.sh
set -uo pipefail

WB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wb.sh"
FIXTURE="$(mktemp -d -t wb-down-pause-fixture.XXXXXX)"
SESSION="wb-down-pause-test-$$"
trap 'rm -rf "$FIXTURE"; tmux kill-session -t "=$SESSION" 2>/dev/null || true' EXIT

fail=0
assert() { # <desc> <expected-regex> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected match: $2"
    echo "       got: $(printf '%s' "$3" | head -5)"
    fail=1
  fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

# shellcheck disable=SC1090
source "$WB"
set +e   # wb.sh sets -e; this test intentionally captures non-zero exits
TASKS_DIR="$FIXTURE"
CLAUDE_PROJECTS_DIR="$FIXTURE/projects"   # no real ~/.claude/projects reads/writes from this test

mk_task() { # <file> <status> <repo> <branch>
  local f="$FIXTURE/$1"
  printf -- '---\nstatus: %s\nrepo: %s\nbranch: %s\nworktree: .worktrees/x\ntags: []\ncreated: 2026-07-07\nclosed:\n---\n# Title\n' \
    "$2" "$3" "$4" > "$f"
}
mk_session() { # <session> <slug>
  tmux new-session -d -s "$1" 2>/dev/null
  tmux set-option -t "=$1:" @wb_repo proj >/dev/null
  tmux set-option -t "=$1:" @wb_slug "$2" >/dev/null
}
status_of() { wb_get_frontmatter "$1" status; }

# Lock trace: --pause takes the task lock once, never twice or nested.
LOCK_TRACE="$FIXTURE/.lock-trace"
eval "$(declare -f wb_task_lock_acquire_guarded | sed '1s/.*/_orig_acquire_guarded()/')"
eval "$(declare -f wb_task_lock_release | sed '1s/.*/_orig_release()/')"
wb_task_lock_acquire_guarded() { echo acquire >> "$LOCK_TRACE"; _orig_acquire_guarded "$@"; }
wb_task_lock_release()          { echo release >> "$LOCK_TRACE"; _orig_release "$@"; }

# --- happy path: paused, one entry, session closed ----------------------------
wb_branch_has_open_pr() { return 1; }
mk_task 'proj--feat-alpha.md' doing proj feat/alpha
mk_session "$SESSION" feat/alpha
out="$(cmd_down --pause "$SESSION" 2>&1)"; rc=$?
assert_eq "exits 0" 0 "$rc"
assert "confirmation names paused" 'paused' "$out"
assert_eq "status flipped to paused" paused "$(status_of "$FIXTURE/proj--feat-alpha.md")"
if tmux has-session -t "=$SESSION" 2>/dev/null; then
  echo "FAIL - tmux session survived wb down --pause"; fail=1
else
  echo "ok   - tmux session closed"
fi
assert_eq "one lock, never nested" "$(printf 'acquire\nrelease')" "$(cat "$LOCK_TRACE")"
F="$FIXTURE/proj--feat-alpha.md"
assert_eq "exactly one wb pause (auto) entry" 1 "$(grep -c '^### .* — wb pause (auto)$' "$F")"
assert_eq "no wb down entry" 0 "$(grep -c '^### .* — wb down (auto)$' "$F")"
assert "entry keeps the wb pause stamp text" 'Session paused via `wb pause`\.' "$(cat "$F")"
assert_eq "no superseded entry moved to handoffs/" "" \
  "$(ls "$FIXTURE"/dossiers/proj--feat-alpha/handoffs/ 2>/dev/null)"

# --- an open PR: --pause still ends paused, not review ------------------------
wb_branch_has_open_pr() { return 0; }
mk_task 'proj--feat-beta.md' doing proj feat/beta
mk_session "$SESSION" feat/beta
cmd_down --pause "$SESSION" >/dev/null 2>&1
assert_eq "open PR: status paused, not review" paused "$(status_of "$FIXTURE/proj--feat-beta.md")"

# --- plain wb down is unchanged: open PR flips review, wb down entry ---------
mk_task 'proj--feat-gamma.md' doing proj feat/gamma
mk_session "$SESSION" feat/gamma
cmd_down "$SESSION" >/dev/null 2>&1
assert_eq "plain down with an open PR: status review" review "$(status_of "$FIXTURE/proj--feat-gamma.md")"
assert_eq "plain down: one wb down entry" 1 "$(grep -c '^### .* — wb down (auto)$' "$FIXTURE/proj--feat-gamma.md")"
wb_branch_has_open_pr() { return 1; }

# --- errors keep the wb down: prefix ------------------------------------------
out="$(unset TMUX; cmd_down --pause 2>&1)"
assert_eq "no session arg + no TMUX -> wb down usage error" \
  "wb down: run inside the target session, or pass a session name" "$out"
tmux new-session -d -s "${SESSION}-bare" 2>/dev/null
out="$(cmd_down --pause "${SESSION}-bare" 2>&1)"; rc=$?
assert_eq "bare session -> wb down error" \
  "wb down: ${SESSION}-bare has no @wb_repo/@wb_slug — not a wb task session" "$out"
[ "$rc" -ne 0 ] && echo "ok   - bare session: non-zero exit" || { echo "FAIL - bare session exit 0"; fail=1; }
tmux kill-session -t "=${SESSION}-bare" 2>/dev/null || true

# --- wb pause is gone -----------------------------------------------------------
out="$(bash "$WB" pause 2>&1)"; rc=$?
[ "$rc" -ne 0 ] && echo "ok   - wb pause: non-zero exit" || { echo "FAIL - wb pause exit 0"; fail=1; }
assert "wb pause: unknown verb" 'unknown|usage|Usage' "$out"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
