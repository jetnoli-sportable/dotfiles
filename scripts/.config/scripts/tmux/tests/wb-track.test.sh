#!/usr/bin/env bash
# Tests for wb.sh's track functions (wb_track_*), which ask `wb-store track`,
# and for the shipped tracks: the stage files must say what the single-file
# lane and fix said (fixtures/track-golden). Same fixture/harness convention as
# wb-set.test.sh (fixture HOME, source wb.sh, set +e to capture non-zero exits).
# Run: bash scripts/.config/scripts/tmux/tests/wb-track.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
OLD_LANE="$SELF_DIR/tests/fixtures/tracks/lane.md"
GOLDEN="$SELF_DIR/tests/fixtures/track-golden"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"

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
# four stops read as stop (R4). HOME is the fixture, so the reader uses
# the definitions in its own checkout.

out="$(wb_track_stages lane)"; rc=$?
assert_eq "lane stages: exit 0" 0 "$rc"
expected_lane="intake research design plan plan-approved build haircut review fix cut-stack summary jet-review fix-rebase merge"
assert_eq "lane stages: the fourteen ids in order" "$expected_lane" "$(printf '%s' "$out" | tr '\n' ' ' | sed 's/ $//')"

for s in plan-approved jet-review merge; do
  assert_eq "lane $s reads as stop" stop "$(wb_track_stage_kind lane "$s")"
done
for s in intake research design plan build haircut review fix cut-stack summary fix-rebase; do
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
for s in research cut-stack summary; do
  out="$(wb_track_stage_commands lane "$s")"; rc=$?
  assert_eq "lane $s: exit 0, no command (runs in the session before it)" "0 " "$rc $out"
done

# Scenario: a definition with a malformed stage line reads as unreadable, not
# as a shorter track. Built from the old-layout lane file with one line damaged.

BAD="$FIXTURE/bad"
mkdir -p "$BAD"
sed 's/^- build | auto | .*/- build auto \/ce-work/' "$OLD_LANE" > "$BAD/lane.md"
out="$(WB_TRACKS_DIR="$BAD" wb_track_stages lane 2>/dev/null)"; rc=$?
[ "$rc" -ne 0 ] && echo "ok   - malformed stage line: stages exit non-zero" || { echo "FAIL - malformed stage line: stages exit $rc"; fail=1; }
assert_eq "malformed stage line: no stages printed" "" "$out"
WB_TRACKS_DIR="$BAD" wb_track_cap lane >/dev/null 2>&1; rc=$?
[ "$rc" -ne 0 ] && echo "ok   - malformed stage line: cap exit non-zero" || { echo "FAIL - malformed stage line: cap exit $rc"; fail=1; }
assert_eq "malformed stage line: track not listed" "" "$(WB_TRACKS_DIR="$BAD" wb_track_list 2>/dev/null)"

# Scenario: every other fail-closed exit of the parser. Each case damages one
# thing in a copy of the old-layout lane file; the reader must refuse the whole
# definition, never read it as a shorter or looser track.
while IFS='|' read -r desc expr; do
  sed "$expr" "$OLD_LANE" > "$BAD/lane.md"
  if cmp -s "$BAD/lane.md" "$OLD_LANE"; then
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

# Scenario: the assembled tracks against the parser's saved output. A line that
# changed when the two tracks' notes were merged is in reworded.tsv, and
# nothing else may appear, vanish or change.

lines() { grep -vE '^(### .*)?$' | sort -u; }
reworded() { awk -F'\t' 'NR == FNR { new[$1] = $2; next } { print (($0 in new) ? new[$0] : $0) }' "$GOLDEN/reworded.tsv" -; }

for t in lane fix; do
  assert_eq "$t: cap, stages, kinds and commands are unchanged" "$(cat "$GOLDEN/$t/records")" \
    "$(cmd_track show "$t" | grep -E $'^(cap|stage)\t')"
  for s in permissions stop-conditions turn-endings; do
    want="$(cat "$GOLDEN/$t/$s")"
    # The line above Lane's stage notes has no stage file to sit in.
    [ "$t:$s" != lane:permissions ] || want+=$'\n'"- $(cat "$GOLDEN/lane/notes/_every-stage")"
    assert_eq "$t: $s carries the same lines" "$(printf '%s\n' "$want" | reworded | lines)" \
      "$(wb_track_section "$t" "$s" | lines)"
  done
  for s in $(wb_track_stages "$t"); do
    got="$(cmd_track show "$t" --notes "$s")"
    if [ -f "$GOLDEN/lane/notes/$s" ] && [ -f "$GOLDEN/fix/notes/$s" ]; then
      assert_eq "$t: $s carries both tracks' lines" \
        "$(cat "$GOLDEN/lane/notes/$s" "$GOLDEN/fix/notes/$s" | reworded | { cat; [ "$s" != haircut ] || echo '- When the track has a `cut-stack` stage, push.'; } | lines)" \
        "$(printf '%s\n' "$got" | lines)"
    else
      assert_eq "$t: $s notes are unchanged" "$(cat "$GOLDEN/$t/notes/$s")" "$got"
    fi
  done
done

# Scenario: which track directory is used.

mkdir -p "$HOME/.claude/skills/track/tracks"
cp "$SEC/demo.md" "$HOME/.claude/skills/track/tracks/"
assert_eq "the checkout's tracks win over the stowed ones" "fix lane" "$(wb_track_list | paste -sd' ')"
assert_eq "WB_TRACKS_DIR wins over both" "demo" "$(WB_TRACKS_DIR="$SEC" wb_track_list)"
assert_eq "an option is never read as a track name" 1 "$(wb_track_cap --help >/dev/null 2>&1; echo $?)"

# Scenario: an id a stage took over still finds that stage.

NEW="$FIXTURE/renamed"
track_skill_copy "$NEW"
sed -i 's/^kind: auto$/&\nreplaces: trim, tidy/' "$NEW/stages/haircut.md"
export WB_TRACKS_DIR="$NEW/tracks"
assert_eq "an old stage id gives the new stage's kind" auto "$(wb_track_stage_kind lane trim)"
assert_eq "  its commands" /haircut "$(wb_track_stage_commands lane tidy)"
assert_eq "  and its id" haircut "$(wb_track_stage_id lane trim)"
assert_eq "a listed id is itself" build "$(wb_track_stage_id lane build)"
wb_track_stage_id lane nosuch >/dev/null; assert_eq "an unknown id is non-zero" 1 "$?"
unset WB_TRACKS_DIR

out="$(cmd_track 2>&1)"; assert "wb track with no verb prints its usage" "usage: wb track show" "$out"
out="$(cmd_track show nosuch 2>&1)"; rc=$?
assert "wb track show of an unknown track fails with wb-store's reason" "^1 .*nosuch" "$rc $out"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
