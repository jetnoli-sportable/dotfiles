#!/usr/bin/env bash
# Adding a track is one file: a track made only of existing stages works through
# wb new, wb set and wb continue with no code change. And a wb-store that is
# missing, fails, or has no `track` command stops every stage move by name.
# Run: bash scripts/.config/scripts/tmux/tests/wb-track-new.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
CHAIN="$(cd "$SELF_DIR/../../../../claude/.claude/skills/track/fixtures/chain-task" && pwd)"
FIX="$(mktemp -d -t wb-track-new.XXXXXX)"

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR/dossiers"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ID WBC_TRANSCRIPT WB_CONTINUE_TEST
trap 'rm -rf "${FIX:?}"' EXIT

fail=0
assert() { # <desc> <expected-regex> <actual>
  if printf '%s' "$3" | grep -qE -- "$2"; then echo "ok   - $1"
  else echo "FAIL - $1"; echo "       expected match: $2"; echo "       got: $(printf '%s' "$3" | head -8)"; fail=1; fi
}
refute() { # <desc> <regex that must NOT match> <actual>
  if printf '%s' "$3" | grep -qE -- "$2"; then echo "FAIL - $1"; echo "       unexpected match: $2"; echo "       got: $(printf '%s' "$3" | head -8)"; fail=1
  else echo "ok   - $1"; fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}

track_skill_copy "$FIX/track"
export WB_TRACKS_DIR="$FIX/track/tracks"
cat >"$WB_TRACKS_DIR/patch.md" <<'EOF'
# Patch track

A plan and a build, with a draft PR.

## Settings

cap: default

## Stages

- intake
- plan
- build
- review-loop
- draft-pr
- merge

## Permissions

- PATCH-ONLY may skip the page.
EOF

# shellcheck disable=SC1090
source "$WB"
# shellcheck disable=SC1091
source "$SELF_DIR/wb-continue.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/as-jet.sh"
# shellcheck disable=SC2034 # read by as_jet
AS_JET_DIR="$FIX"
set +e

SID_OLD=sess-old-1 SID_NEW=sess-new-2
mkdir -p "$XDG_STATE_HOME/wb/continue/hooked" && : >"$XDG_STATE_HOME/wb/continue/hooked/$SID_OLD"
git init -q "$CODE_DIR/chain-repo"
WT="$CODE_DIR/chain-repo/.worktrees/x"
mkdir -p "$WT"
cp -R "$CHAIN/repo/." "$WT/"
git -C "$WT" init -q && git -C "$WT" add . && git -C "$WT" commit -q -m init
PLAN="$WT/docs/plans/2026-12-01-0900-feat-shelf-labels-plan.md"

tf() { printf '%s/%s.md\n' "$TASKS_DIR" "$1"; }
field() { wb_get_frontmatter "$(tf "$1")" "$2"; }
as_session() { ( export CLAUDE_CODE_SESSION_ID="$SID_OLD"; "$@" ) 2>&1; }
save_entry() { printf '## Handoffs\n\n### 2026-12-12 10:00 — wb-save\n\n**Done:** x\n\n**Next:** go on\n'; }
# mk_task <stem> <track> <stage> — a task with the chain fixture's records and a save entry
mk_task() {
  sed -e '/^## Handoffs/,$d' -e "s/^track: .*/track: $2/" -e "s/^stage: .*/stage: $3/" -e "s#^worktree:.*#worktree: .worktrees/x#" "$CHAIN/chain-task.md" >"$(tf "$1")"
  save_entry >>"$(tf "$1")"
  rm -rf "${TASKS_DIR:?}/dossiers/$1"
  cp -R "$CHAIN/dossiers/chain-task" "$TASKS_DIR/dossiers/$1"
}
arm() { ( export CLAUDE_CODE_SESSION_ID="$SID_OLD"; printf '%s' "$2" | wbc_arm "$(tf "$1")" ) 2>&1; }

printf -- '---\nstatus: planned\nrepo:\nbranch:\nworktree:\nparent:\ntags: []\ncreated:\nclosed:\n---\n# Title\n' >"$TASKS_DIR/TEMPLATE.md"

echo "# a third track, added as one file"
(cmd_new --planned --track patch chain-repo made-up) >/dev/null 2>&1
assert_eq "wb new --track patch: on the track, at intake" "patch intake" \
  "$(field chain-repo--made-up track) $(field chain-repo--made-up stage)"

mk_task proj--a patch intake
out="$(as_session cmd_set proj--a stage plan)"; assert_eq "wb set stage: intake -> plan" "0 plan" "$? $(field proj--a stage)"
sed -i 's/^- R1\. \(.*\) (DD1)$/- R1. \1/' "$PLAN"
out="$(as_session cmd_set proj--a stage build)"; rc=$?
assert_eq "  plan -> build with a broken ID chain is refused" "1 plan" "$rc $(field proj--a stage)"
assert "  naming the broken link" "R1.*design" "$out"
git -C "$WT" checkout -q -- .

arm proj--a "/ce-work docs/plans/$(basename "$PLAN")" >/dev/null
assert_eq "wb continue arm: plan -> build" "armed build" "$(wbc_get proj--a state) $(wbc_get proj--a stage)"
_wbc_lock proj--a; wbc_set test proj--a restarting test "new_session_id=$SID_NEW"; _wbc_unlock proj--a
out="$( ( export CLAUDE_CODE_SESSION_ID="$SID_NEW"; wbc_pickup "$(wbc_get proj--a id)" ) 2>&1)"
assert_eq "  the pick-up moves the stage" build "$(field proj--a stage)"
assert "  and prints the shared permissions" "^- Commit, push and open PRs" "$out"
assert "  and the track's own" "^- PATCH-ONLY" "$out"
refute "  and none of Lane's" "wb summary-published" "$out"
assert_eq "  the session that built can't stamp the review" build \
  "$(wb_review_fresh_reason "$(tf proj--a)" "$SID_NEW" | grep -o 'entered [a-z-]*' | cut -d' ' -f2)"
mk_task proj--a patch plan
arm proj--a "/track review-loop" >/dev/null
assert_eq "  a command of a later stage waits" ready "$(wbc_get proj--a state)"

# restart <stem> <command> — save and arm as a session, then pick up as a fresh
# one; prints the pick-up
restart() {
  sed -i '/^## Handoffs/,$d' "$(tf "$1")"; save_entry >>"$(tf "$1")"
  arm "$1" "$2" >/dev/null
  [ "$(wbc_get "$1" state)" = armed ] || { echo "not armed: $(wbc_get "$1" reason)"; return 1; }
  _wbc_lock "$1"; wbc_set test "$1" restarting test "new_session_id=$SID_NEW"; _wbc_unlock "$1"
  ( export CLAUDE_CODE_SESSION_ID="$SID_NEW"; wbc_pickup "$(wbc_get "$1" id)" ) 2>&1
}

echo "# known-fix, intake to merge"
(cmd_new --planned --track known-fix chain-repo known) >/dev/null 2>&1
assert_eq "wb new --track known-fix" "known-fix intake" "$(field chain-repo--known track) $(field chain-repo--known stage)"
mk_task proj--k known-fix intake
restart proj--k "/ce-work $TASKS_DIR/dossiers/proj--k/brief.md" >/dev/null
assert_eq "the brief starts the build" build "$(field proj--k stage)"
restart proj--k "/track review-loop" >/dev/null
assert_eq "  build restarts into review-loop" review-loop "$(field proj--k stage)"
for s in draft-pr merge; do
  as_session cmd_set proj--k stage "$s" >/dev/null
  assert_eq "  wb set moves it to $s" "$s" "$(field proj--k stage)"
done
mk_task proj--k known-fix build
as_session cmd_set proj--k track quick >/dev/null
restart proj--k "/ce-work docs/plans/$(basename "$PLAN")" >/dev/null
assert_eq "a wrong direction: quick, and its plan starts a new build" "quick build" "$(field proj--k track) $(field proj--k stage)"

echo "# review rounds, per track"
LOOP=review-loop
# hop <stem> <command> — session $AT saves and arms; when that restarts by
# itself, a fresh session one deeper picks it up and becomes $AT. OUT is the
# pick-up's text, or why the restart waits.
HOPS=0 AT=""
hop() {
  local depth
  sed -i '/^## Handoffs/,$d' "$(tf "$1")"; save_entry >>"$(tf "$1")"
  : >"$XDG_STATE_HOME/wb/continue/hooked/$AT"
  ( export CLAUDE_CODE_SESSION_ID="$AT"; printf '%s' "$2" | wbc_arm "$(tf "$1")" ) >/dev/null 2>&1
  [ "$(wbc_get "$1" state)" = armed ] || { OUT="waits: $(wbc_get "$1" reason)"; return 1; }
  land "$1"
}
land() { # <stem> — the pick-up half of hop
  local depth; depth="$(wbc_get "$1" chain_depth)"
  HOPS=$((HOPS + 1)); AT="sess-hop-$HOPS"
  mkdir -p "$XDG_STATE_HOME/wb/continue/born"; echo $((depth + 1)) >"$XDG_STATE_HOME/wb/continue/born/$AT"
  _wbc_lock "$1"; wbc_set test "$1" restarting test "new_session_id=$AT"; _wbc_unlock "$1"
  OUT="$( ( export CLAUDE_CODE_SESSION_ID="$AT"; wbc_pickup "$(wbc_get "$1" id)" ) 2>&1)"
}
start() { HOPS=$((HOPS + 1)); AT="sess-hop-$HOPS"; }
round_line() { sed -n 's/^Round: //p' <<<"$OUT"; }
fixes() { git -C "$WT" commit -q --allow-empty -m "fix the round's findings"; }
last_log() { tail -n 1 "$TASKS_DIR/dossiers/$1/summary/stages.log"; }

while read -r t from cmd max next; do
  stem="proj--loop-$t"
  mk_task "$stem" "$t" "$from"
  start
  if [ "$t" = full ]; then
    mkdir -p "$XDG_STATE_HOME/wb/continue/run"; _wbc_run_write "$stem" "$AT" "" 0
  else
    hop "$stem" "$cmd $PLAN"
    assert_eq "$t: $from restarts into build" build "$(field "$stem" stage)"
  fi
  for n in $(seq "$max"); do
    fixes
    hop "$stem" "/track $LOOP"
    assert_eq "$t: round $n starts by itself, in the loop stage" "$LOOP $n of $max" "$(field "$stem" stage) $(round_line)"
    assert "  logged with the fresh session" "	$LOOP	$AT\$" "$(last_log "$stem")"
  done
  fixes
  hop "$stem" "/track $LOOP"
  assert "$t: a session's restart past round $max waits, naming the limit" "^waits: .*$LOOP.*$max rounds.*max_rounds" "$OUT"
  out="$( (export CLAUDE_CODE_SESSION_ID="$AT"; cmd_set "$stem" stage "$next") 2>&1)"; rc=$?
  assert_eq "$t: the last round's session goes on to $next, no release needed" "0 $next" "$rc $(field "$stem" stage)"
done <<'EOF2'
full build - 4 cut-stack
quick design-plan /ce-work 3 draft-pr
known-fix intake /ce-work 3 draft-pr
EOF2

mk_task proj--again quick build
start; hop proj--again "/track $LOOP"; fixes; hop proj--again "/track $LOOP"
assert_eq "two rounds in" "2 of 3" "$(round_line)"
stay() { # <stem> — session $AT saves without a move, and a fresh one picks it up
  sed -i '/^## Handoffs/,$d' "$(tf "$1")"; save_entry >>"$(tf "$1")"
  ( export CLAUDE_CODE_SESSION_ID="$AT"; wbc_stage "$(tf "$1")" ) >/dev/null 2>&1
  land "$1"
}
assert_eq "the pick-up into a round records its start" "$AT start $LOOP" "$(tail -1 "$TASKS_DIR/dossiers/proj--again/summary/reviews.log" | cut -f2-4 | tr '\t' ' ')"
_wbc_record_round "$(tf proj--again)" "$AT" review
stay proj--again
assert_eq "a restart that moves no stage is the same round" "2 of 3" "$(round_line)"
assert_eq "  whose session may still review before the fixes" "" "$(wb_review_fresh_reason "$(tf proj--again)" "$AT")"
fixes
assert "  and not after them" "fixes have begun" "$(wb_review_fresh_reason "$(tf proj--again)" "$AT")"
mk_task proj--stay quick build
start; stay proj--stay
assert "a build carried on in a fresh session: that one wrote the code too" "entered build" "$(wb_review_fresh_reason "$(tf proj--stay)" "$AT")"
hop proj--stay "/track $LOOP"
assert_eq "  and the round after it is the first" "1 of 3" "$(round_line)"
(cmd_set proj--again stage build; cmd_set proj--again stage "$LOOP") >/dev/null 2>&1
start; hop proj--again "/track $LOOP"
assert_eq "a move back to build starts the count again" "2 of 3" "$(round_line)"
mk_task proj--again quick build
start
for n in 1 2 3; do hop proj--again "/track $LOOP"; done
(cmd_set proj--again stage draft-pr; cmd_set proj--again stage "$LOOP") >/dev/null 2>&1
assert "a move on to draft-pr and back does not" "has had its 3 rounds" "$(_wbc_round_limit "$(tf proj--again)" quick "$LOOP")"
mk_task proj--again quick design-plan
start; hop proj--again "/ce-work $PLAN"
assert_eq "no Round line outside the loop stage" "" "$(round_line)"

mk_task proj--again quick build
start
for n in 1 2 3; do hop proj--again "/track $LOOP"; fixes; done
eval "real_$(declare -f _wbc_typed_info)"
_wbc_typed_info() { WBC_TYPED=1 WBC_TYPED_ARGS="/track $LOOP"; }
hop proj--again ""
eval "$(declare -f real__wbc_typed_info | sed 's/^real_//')"
assert_eq "Jet's typed restart goes past the limit" "4 of 3" "$(round_line)"

mk_task proj--kq known-fix intake
start; hop proj--kq "/ce-work $PLAN"
( export CLAUDE_CODE_SESSION_ID="$AT"; cmd_set proj--kq track quick ) >/dev/null 2>&1
hop proj--kq "/ce-work $PLAN"
for n in 1 2 3; do
  fixes; hop proj--kq "/track $LOOP"
  assert_eq "a wrong known-fix build, then quick: round $n starts by itself" "$n of 3" "$(round_line)"
done

echo "# a round logged under the old stage ids counts once"
rounds_of() { # <track> <stage>... — rounds counted after moves through the stages
  local t="$1" from="" s log="$TASKS_DIR/dossiers/proj--w/summary/stages.log"; shift
  mk_task proj--w "$t" build; mkdir -p "${log%/*}"; : >"$log"
  for s in "$@"; do printf '2026-12-12T10:00:00+0000\t%s\t%s\t%s\ts\n' "$t" "$from" "$s" >>"$log"; from="$s"; done
  _wbc_rounds "$(tf proj--w)" "$t" "$LOOP"
}
for t in lane fix; do
  assert_eq "$t: haircut, review and fix are one round" 1 "$(rounds_of "$t" build haircut review fix)"
  assert_eq "  a review-loop round after them is the second" 2 "$(rounds_of "$t" build haircut review fix "$LOOP")"
  assert_eq "  two old passes are two" 2 "$(rounds_of "$t" build haircut review fix haircut review fix)"
done

echo "# tasks and restarts recorded at the old review stages"
while read -r t old next; do
  for cmd in "/haircut" "/ce-code-review" "/track $old" "/track $LOOP"; do
    mk_task proj--w "$t" "$old"
    start; hop proj--w "$cmd"
    assert_eq "$t at $old, $cmd: a review round" "$LOOP 1" "$(field proj--w stage) $(round_line | cut -d' ' -f1)"
  done
  mk_task proj--w "$t" "$old"
  out="$(as_session cmd_set proj--w stage "$next")"
  assert_eq "  and a session there moves on to $next" "0 $next" "$? $(field proj--w stage)"
done <<'EOF2'
lane haircut cut-stack
lane review cut-stack
lane fix cut-stack
fix haircut draft-pr
fix review draft-pr
known-fix haircut draft-pr
known-fix review draft-pr
EOF2
for p in "haircut /haircut haircut" "haircut /ce-code-review review" "review /track@fix fix"; do
  read -r at cmd target <<<"$p"
  mk_task proj--w lane "$at"
  start; : >"$XDG_STATE_HOME/wb/continue/hooked/$AT"
  ( export CLAUDE_CODE_SESSION_ID="$AT"; printf '%s' "${cmd/@/ }" | wbc_arm "$(tf proj--w)" ) >/dev/null 2>&1
  _wbc_lock proj--w; wbc_set test proj--w armed test "stage=$target"; _wbc_unlock proj--w
  land proj--w
  assert_eq "a ${cmd/@/ } armed for the old $target stage lands in the loop" "$LOOP" "$(field proj--w stage)"
  assert "  logged under its name now" "	$LOOP	$AT\$" "$(last_log proj--w)"
  assert_eq "  and its session may review" "" "$(wb_review_fresh_reason "$(tf proj--w)" "$AT")"
done

echo "# tasks on the tracks' old names"
for p in "lane full" "fix quick"; do
  old="${p% *}" now="${p#* }"
  (cmd_new --planned --track "$old" chain-repo "named-$old") >/dev/null 2>&1
  assert_eq "wb new --track $old writes $now" "$now intake" "$(field "chain-repo--named-$old" track) $(field "chain-repo--named-$old" stage)"
  mk_task "chain-repo--held-$old" "$old" build
  out="$( (cmd_new --planned --track "$now" chain-repo "held-$old") 2>&1)"
  refute "wb new --track $now on a task recorded as $old: already on it" "is already on track" "$out"
  assert_eq "  and the task is left as it is" "$old build" "$(field "chain-repo--held-$old" track) $(field "chain-repo--held-$old" stage)"
done
mk_task proj--ren lane build
start; sed -i '/^## Handoffs/,$d' "$(tf proj--ren)"; save_entry >>"$(tf proj--ren)"
arm proj--ren "/track $LOOP" >/dev/null
(cmd_set proj--ren track full) >/dev/null 2>&1
land proj--ren
assert_eq "renamed while a restart waits: the pick-up still moves the stage" "full $LOOP 1 of 4" "$(field proj--ren track) $(field proj--ren stage) $(round_line)"
sed -i 's/^stage: .*/stage:/' "$(tf chain-repo--held-fix)"
(cmd_new --planned --track quick chain-repo held-fix) >/dev/null 2>&1
assert_eq "wb new --track on a task with a track and no stage writes its first stage" "fix intake" "$(field chain-repo--held-fix track) $(field chain-repo--held-fix stage)"
mk_task proj--o fix build
out="$(restart proj--o /haircut)"
assert_eq "a fix task restarts on, its track untouched" "fix review-loop" "$(field proj--o track) $(field proj--o stage)"
assert "  and its pick-up prints the track's block" "^- Commit, push and open PRs" "$out"
mk_task proj--o lane intake
as_session cmd_set proj--o stage research >/dev/null
assert_eq "a lane task moves on, its track untouched" "lane research" "$(field proj--o track) $(field proj--o stage)"
mk_task proj--o lane build
out="$(restart proj--o /haircut)"
assert_eq "  and restarts on" "lane review-loop" "$(field proj--o track) $(field proj--o stage)"
assert "  and its pick-up prints Full's own lines" "wb summary-published" "$out"

echo "# a renamed stage"
sed -i 's/^kind: auto$/&\nreplaces: trim/' "$FIX/track/stages/draft-pr.md"
mk_task proj--r patch trim
out="$(as_session cmd_set proj--r stage merge)"; rc=$?
assert_eq "a task recorded at the old id moves on" "0 merge" "$rc $(field proj--r stage)"
mk_task proj--r patch haircut
arm proj--r "/ce-code-review" >/dev/null
assert_eq "  and restarts on" "armed review-loop" "$(wbc_get proj--r state) $(wbc_get proj--r stage)"
sed -i 's/^kind: auto$/&\nreplaces: make/' "$FIX/track/stages/build.md"
mk_task proj--r patch plan
arm proj--r "/track make" >/dev/null
assert_eq "  /track with an old id targets the new stage" "armed build" "$(wbc_get proj--r state) $(wbc_get proj--r stage)"
mk_task proj--r patch build
as_session cmd_set proj--r stage trim >/dev/null
assert_eq "  wb set with the old id writes the new one" draft-pr "$(field proj--r stage)"

echo "# wb-store can't read tracks"
cat >"$FIX/old-store" <<'EOF'
#!/bin/sh
echo 'Error: unknown command "track" for "wb-store"' >&2
echo "Run 'wb-store --help' for usage." >&2
exit 1
EOF
chmod +x "$FIX/old-store"
real_store="$WB_STORE_BIN"
broken() { # <desc> — every way in, with WB_STORE_BIN as it is now
  mk_task proj--b lane build
  out="$(as_session cmd_set proj--b stage review-loop)"; rc=$?
  assert_eq "$1: wb set stage is refused" "1 build" "$rc $(field proj--b stage)"
  assert "  naming wb-store and how to get it" "wb-store.*(git pull|--bin-path)" "$out"
  refute "  not an unknown track" "no definition" "$out"
  mk_task proj--b fix intake
  out="$(as_session cmd_set proj--b track lane)"; rc=$?
  assert_eq "$1: wb set track is refused" "1 fix" "$rc $(field proj--b track)"
  assert "  naming wb-store" "wb-store can't read tracks" "$out"
  refute "  not an unknown track" "known tracks" "$out"
  out="$(as_session cmd_set proj--b track --unset)"
  assert "$1: a session's track --unset names wb-store too" "wb-store can't read tracks" "$out"
  out="$( (cmd_new --planned --track lane chain-repo "none") 2>&1)"; rc=$?
  assert_eq "$1: wb new --track is refused, nothing written" "1 no" "$rc $([ -e "$(tf chain-repo--none)" ] && echo yes || echo no)"
  assert "  naming wb-store" "wb-store can't read tracks" "$out"
  mk_task proj--b lane build
  arm proj--b "/haircut" >/dev/null
  assert_eq "$1: a session's restart waits" ready "$(wbc_get proj--b state)"
  assert "  naming wb-store" "wb-store can't read tracks" "$(wbc_get proj--b reason)"
  out="$(cmd_track show lane 2>&1)"; rc=$?
  assert "$1: wb track fails, naming wb-store" "^1 .*wb-store can't read tracks" "$rc $(printf '%s' "$out" | tr '\n' ' ')"
}
export WB_STORE_BIN="$FIX/none"; broken "no binary"
assert "  the message says what went wrong" "No such file" "$out"
export WB_STORE_BIN="$FIX/old-store"; broken "no track command"
assert "  the message says what went wrong" 'unknown command "track"' "$out"
unset WB_STORE_BIN
mk_task proj--b lane build
out="$(as_session cmd_set proj--b stage review-loop)"
assert "no WB_STORE_BIN and no source to build: the shim's own reason is shown" "wb-store can't read tracks.*no source at" "$out"
export WB_STORE_BIN="$real_store"

rm "$FIX/track/stages/review-loop.md"
mk_task proj--b patch build
out="$(as_session cmd_set proj--b stage draft-pr)"
assert "a track with a missing stage file: the refusal names the file" "stages/review-loop.md" "$out"

exit "$fail"
