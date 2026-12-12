#!/usr/bin/env bash
# Tests for the track-definition reader in wb.sh (wb_track_*): one markdown
# file per track in the /track skill, read by bash for `wb set` validation,
# restart classing and the pick-up print. Same fixture/harness convention as
# wb-set.test.sh (fixture HOME, source wb.sh, set +e to capture non-zero exits).
# Run: bash scripts/.config/scripts/tmux/tests/wb-track.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
REPO_TRACKS="$(cd "$SELF_DIR/../../../../claude/.claude/skills/track/tracks" && pwd)"

FIXTURE="$(mktemp -d -t wb-track-fixture.XXXXXX)"
trap 'rm -rf "$FIXTURE"' EXIT

fail=0
assert() { # <desc> <expected-regex> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected match: $2"
    echo "       got: $(printf '%s' "$3" | head -8)"
    fail=1
  fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then
    echo "ok   - $1"
  else
    echo "FAIL - $1 (expected '$2', got '$3')"
    fail=1
  fi
}

export XDG_STATE_HOME="$FIXTURE/state"
export HOME="$FIXTURE/home"
export CODE_DIR="$FIXTURE/code"
export TASKS_DIR="$FIXTURE/tasks"
mkdir -p "$XDG_STATE_HOME" "$HOME" "$CODE_DIR" "$TASKS_DIR"
unset WB_TRACKS_DIR

# shellcheck disable=SC1090
source "$WB"
set +e   # wb.sh sets -e; this suite intentionally captures non-zero exits

# Scenario: the lane definition lists its fourteen stages in order (R2); the
# four stops read as stop (R4). HOME is the fixture, so the reader falls back
# to the repo-relative definitions.

out="$(wb_track_stages lane)"; rc=$?
assert_eq "lane stages: exit 0" 0 "$rc"
expected_lane="intake research design plan plan-approved build haircut review fix cut-stack summary jet-review fix-rebase merge"
assert_eq "lane stages: the fourteen ids in order" "$expected_lane" "$(printf '%s' "$out" | tr '\n' ' ' | sed 's/ $//')"

for s in design plan-approved jet-review merge; do
  assert_eq "lane $s reads as stop" stop "$(wb_track_stage_kind lane "$s")"
done
for s in intake research plan build haircut review fix cut-stack summary fix-rebase; do
  assert_eq "lane $s reads as auto" auto "$(wb_track_stage_kind lane "$s")"
done
wb_track_stage_kind lane no-such-stage >/dev/null 2>&1; rc=$?
assert_eq "an unlisted stage: non-zero" 1 "$rc"

assert_eq "lane cap is none" none "$(wb_track_cap lane)"
assert_eq "fix cap is default" default "$(wb_track_cap fix)"
assert_eq "fix stages in order" "intake design-plan build haircut review draft-pr merge" "$(wb_track_stages fix | tr '\n' ' ' | sed 's/ $//')"
assert_eq "fix merge reads as stop" stop "$(wb_track_stage_kind fix merge)"
assert_eq "fix draft-pr reads as auto" auto "$(wb_track_stage_kind fix draft-pr)"
for s in intake design-plan; do
  assert_eq "fix $s reads as auto" auto "$(wb_track_stage_kind fix "$s")"
done
assert_eq "fix design-plan has no command (runs in the intake session)" "" "$(wb_track_stage_commands fix design-plan)"


assert_eq "lane build commands" "/ce-work /track" "$(wb_track_stage_commands lane build | tr '\n' ' ' | sed 's/ $//')"
assert_eq "lane haircut commands" "/haircut" "$(wb_track_stage_commands lane haircut)"
assert_eq "lane review restarts into fix" "/track" "$(wb_track_stage_commands lane fix)"
# R6: fix, cut-stack and summary share one session; research shares intake's.
for s in research cut-stack summary; do
  out="$(wb_track_stage_commands lane "$s")"; rc=$?
  assert_eq "lane $s: exit 0, no command (runs in the session before it)" "0 " "$rc $out"
done

# Scenario: a definition with a malformed stage line reads as unreadable, not
# as a shorter track. Built from the shipped lane file with one line damaged.

BAD="$FIXTURE/bad"
mkdir -p "$BAD"
sed 's/^- build | auto | .*/- build auto \/ce-work/' "$REPO_TRACKS/lane.md" > "$BAD/lane.md"
out="$(WB_TRACKS_DIR="$BAD" wb_track_stages lane 2>/dev/null)"; rc=$?
[ "$rc" -ne 0 ] && echo "ok   - malformed stage line: stages exit non-zero" || { echo "FAIL - malformed stage line: stages exit $rc"; fail=1; }
assert_eq "malformed stage line: no stages printed" "" "$out"
WB_TRACKS_DIR="$BAD" wb_track_cap lane >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && echo "ok   - malformed stage line: cap exit non-zero" || { echo "FAIL - malformed stage line: cap exit $rc"; fail=1; }
assert_eq "malformed stage line: track not listed" "" "$(WB_TRACKS_DIR="$BAD" wb_track_list 2>/dev/null)"

# Scenario: every other fail-closed exit of the parser. Each case damages one
# thing in a copy of the shipped lane file; the reader must refuse the whole
# definition, never read it as a shorter or looser track.
while IFS='|' read -r desc expr; do
  sed "$expr" "$REPO_TRACKS/lane.md" > "$BAD/lane.md"
  if cmp -s "$BAD/lane.md" "$REPO_TRACKS/lane.md"; then
    echo "FAIL - $desc: the sed expression changed nothing"; fail=1; continue
  fi
  out="$(WB_TRACKS_DIR="$BAD" wb_track_stages lane 2>/dev/null)"; rc=$?
  [ "$rc" -ne 0 ] && [ -z "$out" ] && echo "ok   - $desc: stages refused" \
    || { echo "FAIL - $desc: stages exit $rc, printed '$out'"; fail=1; }
  out="$(WB_TRACKS_DIR="$BAD" wb_track_cap lane 2>/dev/null)"; rc=$?
  [ "$rc" -ne 0 ] && [ -z "$out" ] && echo "ok   - $desc: cap refused" \
    || { echo "FAIL - $desc: cap exit $rc, printed '$out'"; fail=1; }
done <<'CASES'
missing Permissions heading|/^## Permissions$/d
bad cap value|s/^cap: none$/cap: unlimited/
stop stage with a command|s/^- plan-approved | stop$/- plan-approved | stop | \/ce-work/
auto stage with an empty command|s/^- build | auto | .*/- build | auto | /
non-slash command|s/^- build | auto | .*/- build | auto | ce-work/
duplicate stage id|s/^- build | auto | .*/- plan-approved | auto | \/ce-work/
no stages at all|/^## Stages$/,/^## Permissions$/{/^- /d}
CASES


EMPTY="$FIXTURE/empty"
mkdir -p "$EMPTY"
for t in lane fix; do
  WB_TRACKS_DIR="$EMPTY" wb_track_stages "$t" >/dev/null 2>&1; rc=$?
  [ "$rc" -ne 0 ] && echo "ok   - empty WB_TRACKS_DIR: $t undefined" || { echo "FAIL - empty WB_TRACKS_DIR: $t read (exit $rc)"; fail=1; }
done
assert_eq "empty WB_TRACKS_DIR: no tracks listed" "" "$(WB_TRACKS_DIR="$EMPTY" wb_track_list)"
assert_eq "default dir lists both shipped tracks" "fix lane" "$(wb_track_list | tr '\n' ' ' | sed 's/ $//')"


SEC="$FIXTURE/sec"
mkdir -p "$SEC"
cat > "$SEC/demo.md" <<'DEF'
# Demo track

A track for the section reader test.

## Settings

cap: default

## Stages

- one | auto | /haircut
- two | stop

## Permissions

- may run `git commit`
- may push the branch

## Stop conditions

- a failing check

## Turn endings

End each reply with a line.

## Stage notes

### one

Notes for one.

### two

Notes for two.
DEF
assert_eq "permissions printed verbatim" $'- may run `git commit`\n- may push the branch' "$(WB_TRACKS_DIR="$SEC" wb_track_section demo permissions)"
assert_eq "stop conditions printed verbatim" "- a failing check" "$(WB_TRACKS_DIR="$SEC" wb_track_section demo stop-conditions)"
assert_eq "turn endings printed verbatim" "End each reply with a line." "$(WB_TRACKS_DIR="$SEC" wb_track_section demo turn-endings)"

# Scenario: each stage id in both shipped definitions has a "### <id>" block
# under "## Stage notes". It keeps the two
# halves of a definition file together.

for t in lane fix; do
  notes="$(_wb_section_text "$REPO_TRACKS/$t.md" "Stage notes")"
  for s in $(wb_track_stages "$t"); do
    if printf '%s\n' "$notes" | grep -qxF "### $s"; then
      echo "ok   - $t has a stage-notes block for $s"
    else
      echo "FAIL - $t has no '### $s' block under '## Stage notes'"
      fail=1
    fi
  done
done

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
