#!/usr/bin/env bash
# Tests for `wb friction <task> <kind> "<note>"`: one file per note under the
# dossier's friction/, with the task's stage, the time and the kind.
# Run: bash scripts/.config/scripts/tmux/tests/wb-friction.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
FIX="$(mktemp -d -t wb-friction.XXXXXX)"

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ID
trap 'rm -rf "${FIX:?}"' EXIT

fail=0
assert() { # <desc> <regex> <actual>
  if printf '%s' "$3" | grep -qE -- "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected match: $2"
    echo "       got: $(printf '%s' "$3" | head -8)"
    fail=1
  fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

printf -- '---\nstatus: doing\nrepo: proj\nbranch: x\ntrack: lane\nstage: build\ncreated: 2026-12-01\nclosed:\n---\n# T\n' >"$TASKS_DIR/proj--t.md"
FR="$TASKS_DIR/dossiers/proj--t/friction"

out="$(bash "$WB" friction proj--t misled "The build note names an old flag" 2>&1)"
assert_eq "wb friction: exit 0" 0 "$?"
assert_eq "  writes one file" 1 "$(find "$FR" -name '*.md' | wc -l | tr -d ' ')"
f="$(find "$FR" -name '*.md' | head -1)"
assert "  named <date>-<HHMM>-<slug>.md" '/[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}-the-build-note-names-an-old-flag\.md$' "$f"
body="$(cat "$f")"
assert "  with the task's stage" '^stage: build$' "$body"
assert "  the time" 'time: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}[+-][0-9]{4}' "$body"
assert "  the kind" 'kind: misled' "$body"
assert "  and the note as its title" '^# The build note names an old flag$' "$body"
assert "  and says where it wrote" 'friction/' "$out"

bash "$WB" friction proj--t misled "The build note names an old flag" >/dev/null 2>&1
assert_eq "the same note twice in a minute: a second file" 2 "$(find "$FR" -name '*.md' | wc -l | tr -d ' ')"

for k in unneeded spun slowed; do
  bash "$WB" friction proj--t "$k" "note $k" >/dev/null 2>&1
  assert_eq "kind $k is accepted" 0 "$?"
done

out="$(bash "$WB" friction proj--t annoying "x" 2>&1)"
assert_eq "an unknown kind is refused" 1 "$?"
assert "  naming the kinds" 'unneeded.*misled.*spun.*slowed' "$out"
assert_eq "  and writes nothing" 5 "$(find "$FR" -name '*.md' | wc -l | tr -d ' ')"

[ "$fail" = 0 ] && echo "PASS" || echo "FAILED"
exit "$fail"
