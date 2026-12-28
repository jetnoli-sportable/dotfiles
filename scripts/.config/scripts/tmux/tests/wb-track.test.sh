#!/usr/bin/env bash
# Tests for wb.sh's track functions (wb_track_*), which ask `wb-store track`,
# and for the shipped tracks: every stage, kind and command a task from the
# single-file lane and fix can hold (fixtures/track-golden) still works, under
# those old names. Same fixture/harness convention as
# wb-set.test.sh (fixture HOME, source wb.sh, set +e to capture non-zero exits).
# Run: bash scripts/.config/scripts/tmux/tests/wb-track.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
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
refute() { # <desc> <regex that must NOT match> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then echo "FAIL - $1 (matched '$2')"; fail=1; else echo "ok   - $1"; fi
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

# Scenario: the lane definition lists its twelve stages in order (R2); the
# four stops read as stop (R4). HOME is the fixture, so the reader uses
# the definitions in its own checkout.

out="$(wb_track_stages lane)"; rc=$?
assert_eq "lane stages: exit 0" 0 "$rc"
expected_lane="intake research design plan plan-approved build review-loop cut-stack summary jet-review fix-rebase merge"
assert_eq "lane stages: the twelve ids in order" "$expected_lane" "$(printf '%s' "$out" | tr '\n' ' ' | sed 's/ $//')"

for s in plan-approved jet-review merge; do
  assert_eq "lane $s reads as stop" stop "$(wb_track_stage_kind lane "$s")"
done
for s in intake research design plan build review-loop cut-stack summary fix-rebase; do
  assert_eq "lane $s reads as auto" auto "$(wb_track_stage_kind lane "$s")"
done
wb_track_stage_kind lane no-such-stage >/dev/null 2>&1; rc=$?
assert_eq "an unlisted stage: non-zero" 1 "$rc"

assert_eq "lane cap is none" none "$(wb_track_cap lane)"
assert_eq "fix cap is 5: a wrong known-fix build, one build and three rounds" 5 "$(wb_track_cap fix)"
assert_eq "fix stages in order" "intake design-plan build review-loop draft-pr merge" "$(wb_track_stages fix | tr '\n' ' ' | sed 's/ $//')"
assert_eq "fix merge reads as stop" stop "$(wb_track_stage_kind fix merge)"
assert_eq "fix draft-pr reads as auto" auto "$(wb_track_stage_kind fix draft-pr)"
for s in intake design-plan; do
  assert_eq "fix $s reads as auto" auto "$(wb_track_stage_kind fix "$s")"
done
assert_eq "fix design-plan has no command (runs in the intake session)" "" "$(wb_track_stage_commands fix design-plan)"



assert_eq "lane is full" full "$(wb_track_name lane)"
assert_eq "fix is quick" quick "$(wb_track_name fix)"
assert_eq "a current name is itself" known-fix "$(wb_track_name known-fix)"
out="$(wb_track_name nosuch)"; rc=$?
assert_eq "an unknown track has no name: non-zero, nothing printed" "1 " "$rc $out"

assert_eq "known-fix stages in order" "intake build review-loop draft-pr merge" "$(wb_track_stages known-fix | paste -sd' ')"
assert_eq "known-fix cap is 4" 4 "$(wb_track_cap known-fix)"
assert_eq "known-fix has no planning stage" "" "$(_wb_track_first_with known-fix ends_planning yes)"

note() { cmd_track show "$1" --notes "$2"; }
for t in full quick known-fix; do
  out="$(note "$t" intake)"
  assert "$t intake: check the size and whether the track fits" "size.*track fits" "$out"
  for n in full quick known-fix; do assert "$t intake: one line says what $n is for" "^  - \`$n\`: " "$out"; done
  assert "$t intake: a settled term goes into the design record" 'design-record\.md.*## Vocabulary' "$out"
done
out="$(note known-fix intake | sed -n '/^### When `build` comes next$/,/^### When/p')"
assert "known-fix intake: the brief names the cause, the fix and done-when" "cause.*fix.*done-when" "$out"
assert "  a missing one means quick" 'wb set "\$task_file" track quick' "$out"
assert "  then arms the build on the brief" '/wb-continue /ce-work <brief path>' "$out"
assert "  and a one-paragraph plan: what changes and how it is proven" '`\$dossier/plan\.md`.*one paragraph.*what changes.*proven' "$out"
out="$(note known-fix build | sed -n '/^### When the track has no planning stage/,/^### Last/p')"
assert "known-fix build: a wrong direction moves to quick" 'wb set "\$task_file" track quick' "$out"
assert "  and carries on at design-plan, keeping or reverting the code" "design-plan.*(keep|revert)" "$out"
refute "design-plan: every plan is written with /ce-plan" "one-file fix" "$(note quick design-plan)"

steps() { grep -oE '`/ce-plan`|`/haircut plan <plan path>`|Run `/verify-plan`|id-chain\.py --check|`/wb-continue /ce-work <plan path>`' <<<"$1" | awk '!s[$0]++' | paste -sd' '; }
assert_eq "full plan: plan, haircut, verification, ID chain, in that order" \
  '`/ce-plan` `/haircut plan <plan path>` Run `/verify-plan` id-chain.py --check' "$(steps "$(note full plan)")"
out="$(note quick design-plan)"
assert_eq "quick design-plan: plan, haircut, then the build is armed" \
  '`/ce-plan` `/haircut plan <plan path>` `/wb-continue /ce-work <plan path>`' "$(steps "$out")"
assert "  and no plan skips it" 'every plan gets it' "$out"
assert "full plan-approved: shows the cuts it applied" 'cuts the plan haircut applied' "$(note full plan-approved)"
assert "the plan haircut protects the brief when the design record has no scope, a Vocabulary-only one included" \
  'no design record, or it has no scope items under `## Scope`.*Vocabulary.*done-when and Not doing lines count as `\(asked\)`' \
  "$(paste -sd' ' "$(dirname "$(wb_track_dir)")/../haircut/references/plan-haircut.md")"
for t in full quick; do
  assert "$t: stops for the plan haircut's questions" 'plan haircut raises.*`grilling`' "$(wb_track_section "$t" stop-conditions)"
done

SKILL_DIR="$(dirname "$(wb_track_dir)")"
for t in full quick known-fix; do
  out="$(note "$t" build)"
  assert "$t build: every build prompt, subagents' included, says to make the minimal change" 'every build prompt.*subagent.*Make the minimal change' "$out"
  assert "$t build: a question waits for the units that don't need its answer" "finish the units that don't depend on the answer" "$out"
  assert "$t build: then arms the review rounds" '/wb-continue /track review-loop`' "$out"

  out="$(note "$t" review-loop)"
  assert "$t review-loop: the review gets the plan, or the brief" 'plan:<plan path>.*brief' "$out"
  assert "  and the Not doing lines" "Not doing" "$out"
  assert "  and is asked what is missing and what nobody asked for" "misses.*never asked for" "$out"
  order="$(grep -oE '`/haircut`|`/ce-code-review|`wb reviewed`|summary/round-<n>\.md|^- Fix|`/wb-continue /track review-loop`' <<<"$out" | awk '!s[$0]++' | paste -sd' ')"
  assert "  haircut, review, stamp, report, fixes, then the next round, in that order" \
    '`/haircut`.*`/ce-code-review.*`wb reviewed`.*summary/round-<n>.md.*- Fix.*`/wb-continue /track review-loop`' "$order"

  out="$(wb_track_section "$t" stop-conditions)"
  assert "$t: stops for a changed requirement, scope line or key decision" "change a requirement, a scope line \\(in or out\\) or a key decision" "$out"
  assert "  or the brief's own scope where no plan is approved" "no approval stop.*done-when and Not doing lines" "$out"
  assert "  and flags any other reversible choice" "reversible choice.*flagged-choice.*next stop" "$out"
  refute "  not for every design choice" "A design choice comes up|high bar" "$out"
  while IFS= read -r line; do
    assert_eq "  keeps: ${line:2:50}" 1 "$(grep -Fxc -- "$line" <<<"$out")"
  done <<'SAFETY'
- The same check fails twice after a fix.
- The next step touches another lane's branch, a shared branch or a teammate's PR.
- The next step needs a live cloud command or a Terraform write: put it on a command card instead.
- A `/decide` surface for this task is open.
- The auto-mode classifier blocks a push or a PR: ask Jet once with the exact command.
- The no-progress brake stopped the leg.
SAFETY
  assert "  and the questions at design" '`design` or `design-plan` has questions the docs leave open' "$out"
done
for p in "full jet-review" "quick merge" "known-fix merge"; do
  read -r t s <<<"$p"
  out="$(note "$t" "$s")"
  assert "$t $s: says when the last round's fixes were not re-reviewed" 'summary/round-<n>\.md.*not re-reviewed' "$out"
  assert "  and shows the flagged items" "flagged" "$out"
  assert "  and the line wb set prints at a stop" "the line .wb set. printed" "$out"
done
for t in quick known-fix; do
  out="$(note "$t" merge | sed -n '/^### When it has none$/,$p')"
  assert "$t merge: three summary lines, what changed, how it was tested, what is left" \
    '`\$dossier/summary\.md`.*three lines.*what changed.*tested.*left' "$out"
done

short="$(cat "$SKILL_DIR/references/short-records.md")"
for k in "p0: " "p1: " "tests: " "exit: "; do assert "short-records gives the round file's $k" "^$k" "$short"; done
assert "  and the flagged lines, which every track writes" '^Format: `- <flagged-fix\|flagged-choice> \| ' "$short"
assert_eq "nothing sends a session to a stage that is gone" "" \
  "$(grep -rnE '/track (haircut|review|fix)\b[^-]|/wb-continue /(haircut|ce-code-review)|stage (haircut|review|fix)\b[^-]|(fix|review) session|summary/review\.md' "$SKILL_DIR"/{SKILL.md,shared.md,stages,tracks,references})"
assert_eq "no notes send a task to a track by its old name" "" "$(grep -rnE '[^/]track (lane|fix)\b|\*\*Track:\*\* (lane|fix)\b' "$(dirname "$(wb_track_dir)")"/{SKILL.md,shared.md,stages,tracks,references})"

assert_eq "lane build commands" "/ce-work /track" "$(wb_track_stage_commands lane build | tr '\n' ' ' | sed 's/ $//')"
assert_eq "review-loop commands: /track, and the old stages' own" "/track /haircut /ce-code-review" "$(wb_track_stage_commands lane review-loop | paste -sd' ')"
for t in "full 4" "quick 3" "known-fix 3"; do
  assert_eq "${t% *}: ${t#* } review rounds" "${t#* }" "$(wb_track_stage_fact "${t% *}" review-loop max_rounds)"
done
while IFS='|' read -r t want; do
  got="$(for s in $(wb_track_stages "$t"); do
    for d in $(wb_track_stage_fact "$t" "$s" writes | tr ',' ' '); do [ "$d" = none ] || echo "$s:$d"; done
  done | paste -sd' ')"
  assert_eq "$t: the docs its stages write, each by one stage" "$want" "$got"
done <<'WRITES'
full|intake:brief design:design-record plan:plan review-loop:review summary:summary
quick|intake:brief design-plan:plan review-loop:review merge:summary
known-fix|intake:brief intake:plan review-loop:review merge:summary
WRITES
for s in research cut-stack summary; do
  out="$(wb_track_stage_commands lane "$s")"; rc=$?
  assert_eq "lane $s: exit 0, no command (runs in the session before it)" "0 " "$rc $out"
done

BAD="$FIXTURE/bad"
good_track() { track_def "$BAD" lane none 'plan-approved stop' 'build auto /ce-work, /track' 'merge stop'; }
good_track
assert_eq "the track the cases damage reads whole" "plan-approved build merge none" \
  "$(export WB_TRACKS_DIR="$BAD/tracks"; wb_track_stages lane | paste -sd' ') $(WB_TRACKS_DIR="$BAD/tracks" wb_track_cap lane)"
while IFS='|' read -r desc file expr reason; do
  rm -rf "${BAD:?}"; good_track
  cp "$BAD/$file" "$FIXTURE/undamaged"
  sed -i "$expr" "$BAD/$file"
  if cmp -s "$BAD/$file" "$FIXTURE/undamaged"; then
    echo "FAIL - $desc: the sed expression changed nothing"; fail=1; continue
  fi
  out="$(WB_TRACKS_DIR="$BAD/tracks" wb_track_stages lane 2>/dev/null)"; rc=$?
  [ "$rc" -ne 0 ] && [ -z "$out" ] && echo "ok   - $desc: stages refused" \
    || { echo "FAIL - $desc: stages exit $rc, printed '$out'"; fail=1; }
  out="$(WB_TRACKS_DIR="$BAD/tracks" wb_track_cap lane 2>/dev/null)"; rc=$?
  [ "$rc" -ne 0 ] && [ -z "$out" ] && echo "ok   - $desc: cap refused" \
    || { echo "FAIL - $desc: cap exit $rc, printed '$out'"; fail=1; }
  assert_eq "$desc: track not listed" "" "$(WB_TRACKS_DIR="$BAD/tracks" wb_track_list 2>/dev/null)"
  assert "$desc: refused for that fault" "$reason" "$(WB_TRACKS_DIR="$BAD/tracks" cmd_track show lane 2>&1)"
done <<'CASES'
malformed stage line|tracks/lane.md|s/^- build$/- build auto \/ce-work/|malformed stage line
missing Permissions heading|shared.md|/^## Permissions$/d|no ## Permissions section
bad cap value|tracks/lane.md|s/^cap: none$/cap: unlimited/|cap "unlimited"
stop stage with a command|stages/plan-approved.md|s/^kind: stop$/&\ncommands: \/ce-work/|a stop stage has a command
auto stage with an empty command|stages/build.md|s/^commands: .*/commands:/|commands: empty list
non-slash command|stages/build.md|s/^commands: .*/commands: ce-work/|commands: bad item "ce-work"
duplicate stage id|tracks/lane.md|s/^- build$/- plan-approved/|stage "plan-approved" repeats
no stages at all|tracks/lane.md|/^- /d|no stages
CASES


EMPTY="$FIXTURE/empty"
mkdir -p "$EMPTY"
for t in lane fix; do
  WB_TRACKS_DIR="$EMPTY" wb_track_stages "$t" >/dev/null 2>&1; rc=$?
  [ "$rc" -ne 0 ] && echo "ok   - empty WB_TRACKS_DIR: $t undefined" || { echo "FAIL - empty WB_TRACKS_DIR: $t read (exit $rc)"; fail=1; }
done
assert_eq "empty WB_TRACKS_DIR: no tracks listed" "" "$(WB_TRACKS_DIR="$EMPTY" wb_track_list)"
assert_eq "default dir lists the shipped tracks by their current names" "full known-fix quick" "$(wb_track_list | tr '\n' ' ' | sed 's/ $//')"


SEC="$FIXTURE/sec"
track_def "$SEC" demo default 'one auto /haircut' 'two stop'
cat >> "$SEC/tracks/demo.md" <<'DEF'

## Permissions

- may run `git commit`
- may push the branch

## Stop conditions

- a failing check

## Turn endings

End each reply with a line.
DEF
assert_eq "permissions printed verbatim" $'- may run `git commit`\n- may push the branch' "$(WB_TRACKS_DIR="$SEC/tracks" wb_track_section demo permissions)"
assert_eq "stop conditions printed verbatim" "- a failing check" "$(WB_TRACKS_DIR="$SEC/tracks" wb_track_section demo stop-conditions)"
assert_eq "turn endings printed verbatim" "End each reply with a line." "$(WB_TRACKS_DIR="$SEC/tracks" wb_track_section demo turn-endings)"

# Scenario: what the single-file tracks listed still works, asked for by their
# old names; and every stage of every track has instructions.

for t in lane fix; do
  assert "$t: the single-file track's records list stages to check" '^[1-9]' "$(grep -c '^stage' "$GOLDEN/$t.records")"
  while IFS=$'\x1f' read -r _ s kind cmds; do
    assert_eq "$t $s: still a stage, and still $kind" "$kind" "$(wb_track_stage_kind "$t" "$s")"
    assert_eq "  that takes the commands it took" "" "$(comm -23 <(tr ',' '\n' <<<"$cmds" | sed '/^$/d' | sort) <(wb_track_stage_commands "$t" "$s" | sort))"
  done < <(grep '^stage' "$GOLDEN/$t.records" | tr '\t' '\037')
done
for t in $(wb_track_list); do
  for s in $(wb_track_stages "$t"); do
    assert "$t: $s has notes" . "$(cmd_track show "$t" --notes "$s" 2>/dev/null)"
  done
done


mkdir -p "$HOME/.claude/skills"
cp -R "$SEC" "$HOME/.claude/skills/track"
assert_eq "the checkout's tracks win over the stowed ones" "full known-fix quick" "$(wb_track_list | paste -sd' ')"
assert_eq "WB_TRACKS_DIR wins over both" "demo" "$(WB_TRACKS_DIR="$SEC/tracks" wb_track_list)"
assert_eq "an option is never read as a track name" 1 "$(wb_track_cap --help >/dev/null 2>&1; echo $?)"


NEW="$FIXTURE/renamed"
track_skill_copy "$NEW"
sed -i 's/^replaces: .*/&, trim, tidy/' "$NEW/stages/review-loop.md"
export WB_TRACKS_DIR="$NEW/tracks"
assert_eq "an old stage id gives the new stage's kind" auto "$(wb_track_stage_kind lane trim)"
assert_eq "  its commands" /track "$(wb_track_stage_commands lane tidy | head -n 1)"
assert_eq "  and its id" review-loop "$(wb_track_stage_id lane trim)"
assert_eq "a listed id is itself" build "$(wb_track_stage_id lane build)"
wb_track_stage_id lane nosuch >/dev/null; assert_eq "an unknown id is non-zero" 1 "$?"
unset WB_TRACKS_DIR

out="$(cmd_track 2>&1)"; assert "wb track with no verb prints its usage" "usage: wb track show" "$out"
out="$(cmd_track show nosuch 2>&1)"; rc=$?
assert "wb track show of an unknown track fails with wb-store's reason" "^1 .*nosuch" "$rc $out"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
