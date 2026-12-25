#!/usr/bin/env bash
# Tests for the fresh-context review check (KTD8): `wb review-fresh <dir>
# <session-id>` refuses when the task owning <dir>'s worktree has a stage-log
# line showing that session entering a code-writing stage, and `wb reviewed`
# refuses to stamp on the same condition. The hooks that call it are covered
# in haircut-gate-hook.test.sh and review-stamp-hook.test.sh.
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
FIX="$(mktemp -d -t wb-review-fresh.XXXXXX)"

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ID
trap 'rm -rf "${FIX:?}"' EXIT

fail=0
assert() {
  if printf '%s' "$3" | grep -qE -- "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected match: $2"
    echo "       got: $(printf '%s' "$3" | head -8)"
    fail=1
  fi
}
assert_eq() {
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

mk_wt() {
  local d="$CODE_DIR/proj/.worktrees/$1"
  mkdir -p "$d"
  git -C "$d" init -q 2>/dev/null
  git -C "$d" commit -q --allow-empty -m init
  mkdir -p "$d/sub"
}
mk_task() {
  printf -- '---\nstatus: doing\nrepo: proj\nbranch: %s\nworktree: .worktrees/%s\ntags: []\ncreated: 2026-12-01\nclosed:\n' "$2" "$2" >"$TASKS_DIR/$1.md"
  [ -z "${3:-}" ] || printf 'track: %s\nstage: %s\n' "$3" "$4" >>"$TASKS_DIR/$1.md"
  printf -- '---\n# Title\n\n## Plan\n\nplan\n' >>"$TASKS_DIR/$1.md"
}
log_move() {
  mkdir -p "$TASKS_DIR/dossiers/$1/summary"
  printf '2026-12-12T10:00:00+0000\t%s\t%s\t%s\t%s\n' "$2" "$3" "$4" "$5" >>"$TASKS_DIR/dossiers/$1/summary/stages.log"
}
fresh() {
  OUT="$(bash "$WB" review-fresh "$1" "$2" 2>&1)"
  RC=$?
}

echo "# wb review-fresh"
mk_wt a
mk_task proj--a a lane review
log_move proj--a lane plan-approved build sess-build
log_move proj--a lane build haircut sess-build
log_move proj--a lane haircut review sess-review

fresh "$CODE_DIR/proj/.worktrees/a" sess-build
assert_eq "the session that moved into build is refused" 1 "$RC"
assert "  and the reason names build" "build" "$OUT"
fresh "$CODE_DIR/proj/.worktrees/a/sub" sess-build
assert_eq "  also from a subdirectory of the worktree" 1 "$RC"

fresh "$CODE_DIR/proj/.worktrees/a" sess-review
assert_eq "a restarted session (a new id) passes" 0 "$RC"
assert_eq "  silently" "" "$OUT"
for t in lane full; do
  mk_wt "old-$t"
  mk_task "proj--old-$t" "old-$t" "$t" fix
  log_move "proj--old-$t" "$t" build haircut sess-haircut
  log_move "proj--old-$t" "$t" review fix sess-fix
  fresh "$CODE_DIR/proj/.worktrees/old-$t" sess-fix
  assert_eq "$t: a session that entered the old fix stage is refused" 1 "$RC"
  assert "  and the reason names fix" "entered fix" "$OUT"
  fresh "$CODE_DIR/proj/.worktrees/old-$t" sess-haircut
  assert_eq "  one that entered the old haircut stage passes" 0 "$RC"
done

fresh "$CODE_DIR/proj/.worktrees/a" ""
assert_eq "no session id: passes" 0 "$RC"

mk_wt b
mk_task proj--b b lane jet-review
log_move proj--b lane summary jet-review ""
log_move proj--b lane jet-review fix-rebase sess-rebase
fresh "$CODE_DIR/proj/.worktrees/b" sess-rebase
assert_eq "a session that only moved into fix-rebase is refused" 1 "$RC"
assert "  and the reason names fix-rebase" "fix-rebase" "$OUT"
fresh "$CODE_DIR/proj/.worktrees/b" ""
assert_eq "a blank (Jet's shell) session field never matches" 0 "$RC"

mk_wt c
mk_task proj--c c fix review
log_move proj--c fix intake design-plan sess-front
log_move proj--c fix design-plan build sess-front
fresh "$CODE_DIR/proj/.worktrees/c" sess-front
assert_eq "Fix: the session that moved into build is refused" 1 "$RC"

mk_wt i
mk_task proj--i i full review
log_move proj--i lane plan-approved build sess-lane
log_move proj--i full haircut review sess-review
fresh "$CODE_DIR/proj/.worktrees/i" sess-lane
assert_eq "a build logged under the track's old name still counts" 1 "$RC"

mk_wt j
mk_task proj--j j known-fix build
log_move proj--j known-fix intake build sess-wrong
CLAUDE_CODE_SESSION_ID=sess-wrong bash "$WB" set proj--j track quick >/dev/null 2>&1
assert_eq "known-fix build -> quick lands on design-plan" "stage: design-plan" "$(grep '^stage:' "$TASKS_DIR/proj--j.md")"
fresh "$CODE_DIR/proj/.worktrees/j" sess-wrong
assert_eq "  and the session that built stays refused" 1 "$RC"

mk_wt d
mk_task proj--d d lane review
log_move proj--d lane intake research sess-front
log_move proj--d lane research design sess-front
fresh "$CODE_DIR/proj/.worktrees/d" sess-front
assert_eq "a session that only entered non-code stages passes" 0 "$RC"

mk_wt g
mk_task proj--g g lane review
log_move proj--g lane "" build sess-blank
fresh "$CODE_DIR/proj/.worktrees/g" sess-blank
assert_eq "a move into build from a blank stage still names its session" 1 "$RC"

track_skill_copy "$FIX/track"
printf '# Patch\n\n## Settings\n\ncap: default\n\n## Stages\n\n- build\n- review-loop\n- merge\n' >"$FIX/track/tracks/patch.md"
export WB_TRACKS_DIR="$FIX/track/tracks"
mk_wt h
mk_task proj--h h patch review
log_move proj--h patch "" build sess-patch
fresh "$CODE_DIR/proj/.worktrees/h" sess-patch
assert_eq "a made-up track with a writes_code stage gets the check" 1 "$RC"
sed -i '/^writes_code:/d' "$FIX/track/stages/build.md"
fresh "$CODE_DIR/proj/.worktrees/h" sess-patch
assert_eq "  and loses it with the fact" 0 "$RC"
sed -i 's/^writes_code: yes$/&\nmax_rounds: 2/' "$FIX/track/stages/fix-rebase.md"
printf '# Other\n\n## Settings\n\ncap: default\n\n## Stages\n\n- fix-rebase\n- merge\n' >"$FIX/track/tracks/other.md"
mk_task proj--h h other fix-rebase
log_move proj--h other "" fix-rebase sess-other-loop
fresh "$CODE_DIR/proj/.worktrees/h" sess-other-loop
assert_eq "any stage with a max_rounds setting is a loop stage" 0 "$RC"
mk_wt k
mk_task proj--k k quick build
log_move proj--k quick design-plan build sess-k
cp "$FIX/track/tracks/quick.md" "$FIX/quick.good"
echo 'bad line' >>"$FIX/track/tracks/quick.md"
fresh "$CODE_DIR/proj/.worktrees/k" sess-k
assert_eq "a track file that doesn't parse: the session in its log is refused" 1 "$RC"
assert "  naming the track" "track 'quick'" "$OUT"
cp "$FIX/quick.good" "$FIX/track/tracks/quick.md"
unset WB_TRACKS_DIR
real_store="$WB_STORE_BIN"
export WB_STORE_BIN="$FIX/no-wb-store"
fresh "$CODE_DIR/proj/.worktrees/a" sess-build
assert_eq "wb-store missing: a session in the stage log is refused" 1 "$RC"
assert "  naming wb-store" "wb-store" "$OUT"
fresh "$CODE_DIR/proj/.worktrees/a" sess-other
assert_eq "  a session that is not in the log still passes" 0 "$RC"
export WB_STORE_BIN="$real_store"

mk_wt e
mk_task proj--e e
fresh "$CODE_DIR/proj/.worktrees/e" sess-build
assert_eq "an untracked task passes" 0 "$RC"

mk_wt f
fresh "$CODE_DIR/proj/.worktrees/f" sess-build
assert_eq "a worktree no task owns passes" 0 "$RC"
fresh "$FIX" sess-build
assert_eq "a directory outside any repo passes" 0 "$RC"

echo "# a review round: the review comes before the session's own fixes"
record() { OUT="$(bash "$WB" review-fresh "$1" "$2" --record 2>&1)"; RC=$?; }
begin() { # <stem> <session> — what a pick-up into the round records
  # shellcheck disable=SC1090,SC1091
  ( source "$WB"; source "$SELF_DIR/wb-continue.sh"; set +e; _wbc_record_round "$TASKS_DIR/$1.md" "$2" start )
}
rlog() { cat "$TASKS_DIR/dossiers/$1/summary/reviews.log" 2>/dev/null; }
mk_wt l; mk_wt l2
printf 'one\n' >"$CODE_DIR/proj/.worktrees/l/a.txt"
git -C "$CODE_DIR/proj/.worktrees/l" add a.txt; git -C "$CODE_DIR/proj/.worktrees/l" commit -q -m code
mkdir -p "$CODE_DIR/other/.worktrees"; mv "$CODE_DIR/proj/.worktrees/l2" "$CODE_DIR/other/.worktrees/l2"
L="$CODE_DIR/proj/.worktrees/l" L2="$CODE_DIR/other/.worktrees/l2"
mk_task proj--l l quick review-loop
sed -i 's#^worktree: .*#&\nworktrees: other/.worktrees/l2#' "$TASKS_DIR/proj--l.md"
log_move proj--l quick build review-loop sess-r1
begin proj--l sess-r1
printf 'two\n' >>"$L/a.txt"
fresh "$L" sess-r1
assert_eq "an uncommitted edit before the round's review: refused" 1 "$RC"
assert "  saying only a haircut may come first" "^fresh-context review:.*only a haircut.*/track review-loop" "$OUT"
git -C "$L" commit -q -am 'chore: trim comments (haircut)'
record "$L" sess-r1
assert_eq "a review that starts is recorded" 0 "$RC"
assert_eq "  with the session and the stage" "sess-r1 review review-loop" "$(rlog proj--l | tail -1 | cut -f2-4 | tr '\t' ' ')"
: >"$L/new-file"
fresh "$L" sess-r1
assert_eq "nothing committed or edited since: it may review again (an untracked file is no fix)" 0 "$RC"
printf 'three\n' >>"$L/a.txt"
record "$L" sess-r1
assert_eq "a tracked file edited: a second review is refused" 1 "$RC"
assert "  saying the fixes have begun and the next review needs a fresh round" "^fresh-context review:.*fixes have begun.*fresh round.*/track review-loop" "$OUT"
assert_eq "  and is not recorded" 2 "$(rlog proj--l | wc -l)"
git -C "$L" commit -q -am fixes
fresh "$L" sess-r1
assert_eq "the fixes committed: still refused" 1 "$RC"
log_move proj--l quick review-loop review-loop sess-r2
begin proj--l sess-r2
record "$L" sess-r2
assert_eq "the next round's session may review" 0 "$RC"
git -C "$L2" commit -q --allow-empty -m fixes
fresh "$L" sess-r2
assert_eq "a commit in the task's other worktree counts" 1 "$RC"
printf 'x\n' >"$L2/b.txt"; git -C "$L2" add b.txt; git -C "$L2" commit -q -m code
begin proj--l sess-two
record "$L" sess-two
printf 'fix\n' >>"$L2/b.txt"
fresh "$L" sess-two
assert_eq "an uncommitted fix in the other worktree counts" 1 "$RC"
printf 'fix\n' >>"$L/a.txt"
fresh "$L" sess-two
assert_eq "  and so do uncommitted fixes in both" 1 "$RC"
git -C "$L" checkout -q -- a.txt
begin proj--l sess-dirty
record "$L" sess-dirty
record "$L" sess-dirty
assert_eq "a worktree that was dirty before the review doesn't count" 0 "$RC"
printf 'more\n' >>"$L2/b.txt"
fresh "$L" sess-dirty
assert_eq "  until it is edited again" 1 "$RC"
git -C "$L2" checkout -q -- b.txt
log_move proj--l quick build review-loop sess-build
log_move proj--l quick design-plan build sess-build
record "$L" sess-build
assert_eq "a session that built and then entered the round is refused" 1 "$RC"
assert "  as the writer" "entered build" "$OUT"
begin proj--l sess-r3
record "$L" sess-r3
record "$L" sess-stay
assert_eq "a session with no line of its own may review while the code is as last recorded" "0 sess-stay" "$RC $(rlog proj--l | tail -1 | cut -f2)"
git -C "$L" commit -q --allow-empty -m fixes
fresh "$L" sess-stay
assert_eq "  not once it has changed" 1 "$RC"
fresh "$L" sess-cleared
assert_eq "  nor may the session a /clear starts then" 1 "$RC"
CLAUDE_CODE_SESSION_ID=sess-cleared bash "$WB" set proj--l stage draft-pr >/dev/null 2>&1
CLAUDE_CODE_SESSION_ID=sess-cleared bash "$WB" set proj--l stage review-loop >/dev/null 2>&1
fresh "$L" sess-cleared
assert_eq "  also after it moves the stage out and back" 1 "$RC"
begin proj--l sess-r4
fresh "$L" sess-r4
assert_eq "  the next round's may" 0 "$RC"

mk_wt m
mk_task proj--m m quick draft-pr
record "$CODE_DIR/proj/.worktrees/m" sess-m
assert_eq "outside a loop stage nothing is recorded" "0 " "$RC $(rlog proj--m)"

echo "# a stack in one worktree"
mk_wt st
mk_task proj--st st quick review-loop
ST="$CODE_DIR/proj/.worktrees/st"
git -C "$ST" update-ref refs/remotes/origin/main HEAD
git -C "$ST" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
for br in s s2; do git -C "$ST" checkout -q -b "$br"; git -C "$ST" commit -q --allow-empty -m "$br"; done
git -C "$ST" checkout -q s
begin proj--st sess-st
record "$ST" sess-st
git -C "$ST" checkout -q s2
record "$ST" sess-st
assert_eq "checking out the next branch is no fix" 0 "$RC"
git -C "$ST" checkout -q -b s3
fresh "$ST" sess-st
assert_eq "  nor is naming a new branch" 0 "$RC"
git -C "$ST" commit -q --allow-empty -m fix; git -C "$ST" checkout -q s
fresh "$ST" sess-st
assert_eq "  a commit on it is" 1 "$RC"
git -C "$ST" branch -q -D s3
fresh "$ST" sess-st
assert_eq "  also once that branch is deleted" 1 "$RC"
begin proj--st sess-st2; record "$ST" sess-st2
git -C "$ST" checkout -q s2; git -C "$ST" commit -q --allow-empty -m fix; git -C "$ST" checkout -q s
fresh "$ST" sess-st2
assert_eq "a commit on a branch that is not checked out is a fix" 1 "$RC"

HC='chore: trim comments (haircut)'
code() { echo "$2" >>"$1/$2.sh"; git -C "$1" add -A; git -C "$1" commit -q -m "$3"; }
stack() { # <name> — repo $CODE_DIR/<name>, its worktree $ST at s1 of s1 <- s2, task <name>--st
  local r="$CODE_DIR/$1"
  git init -q -b main "$r"; git -C "$r" commit -q --allow-empty -m init
  git -C "$r" update-ref refs/remotes/origin/main main
  git -C "$r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  ST="$r/.worktrees/st"
  git -C "$r" worktree add -q -b s1 "$ST" main; code "$ST" one s1
  git -C "$ST" checkout -q -b s2; code "$ST" two s2; git -C "$ST" checkout -q s1
  stack_task "$1--st" "$1" st review-loop
}
stack_task() { # <stem> <repo> <worktree> <stage>
  mk_task "$1" "$3" quick "$4"; sed -i "s/^repo: .*/repo: $2/" "$TASKS_DIR/$1.md"
}
stack lanes
git -C "$ST" checkout -q s2
git -C "$CODE_DIR/lanes" worktree add -q "$CODE_DIR/lanes/.worktrees/below" s1
git -C "$CODE_DIR/lanes" worktree add -q -b s3 "$CODE_DIR/lanes/.worktrees/above" s2
stack_task lanes--below lanes below build; stack_task lanes--above lanes above build
begin lanes--st sess-o; record "$ST" sess-o
code "$CODE_DIR/lanes/.worktrees/below" b "below"; code "$CODE_DIR/lanes/.worktrees/above" a "above"
fresh "$ST" sess-o
assert_eq "commits by the tasks stacked below and above are not this one's fixes" 0 "$RC"
git -C "$CODE_DIR/lanes/.worktrees/above" checkout -q -b s4
fresh "$ST" sess-o
assert_eq "  also once that task has moved to its next branch" 0 "$RC"

stack merged
git -C "$ST" checkout -q s2
begin merged--st sess-m; record "$ST" sess-m
git -C "$CODE_DIR/merged" merge -q --no-ff -m "merge s1" s1
git -C "$CODE_DIR/merged" update-ref refs/remotes/origin/main main
fresh "$ST" sess-m
assert_eq "the bottom branch merged during the review is no fix" 0 "$RC"
git -C "$ST" checkout -q s1; code "$ST" m "fix on s1"; git -C "$ST" checkout -q s2
fresh "$ST" sess-m
assert_eq "  a commit on it still is" 1 "$RC"
begin merged--st sess-m2; record "$ST" sess-m2
git -C "$ST" checkout -q s1
fresh "$ST" sess-m2
assert_eq "checking out a merged branch is no fix" 0 "$RC"

echo "# before a round's first review, only a haircut"
stack hc
begin hc--st sess-h
code "$ST" one "test: drop redundant tests (haircut)"; code "$ST" one "$HC"
git -C "$ST" rebase -q --onto s1 "s1~2" s2 2>/dev/null
code "$ST" two "$HC"
fresh "$ST" sess-h
assert_eq "haircut commits, and the branch above rebased onto them: may review" "0 s2" "$RC $(git -C "$ST" rev-parse --abbrev-ref HEAD)"
code "$ST" three "feature"; code "$ST" three "$HC"
fresh "$ST" sess-h
assert_eq "a code commit under a haircut: refused" 1 "$RC"
begin hc--st sess-h2
git -C "$ST" checkout -q -b s5; code "$ST" five "feature"
fresh "$ST" sess-h2
assert_eq "  also on a branch made since" 1 "$RC"

begin hc--st sess-h3
git -C "$ST" reset -q --hard HEAD~1
fresh "$ST" sess-h3
assert_eq "a commit dropped with a reset: refused" 1 "$RC"
begin hc--st sess-h4
git -C "$ST" commit -q --amend -m "amended"
fresh "$ST" sess-h4
assert_eq "an amended commit: refused" 1 "$RC"

stack up
git -C "$ST" checkout -q s2; git -C "$ST" checkout -q -b s3; code "$ST" three s3; git -C "$ST" checkout -q s1
begin up--st sess-u
code "$ST" one "$HC"; git -C "$ST" checkout -q s3; git -C "$ST" rebase -q --update-refs s1
fresh "$ST" sess-u
assert_eq "a stack of three rebased onto its haircut: may review" "0 4" "$RC $(git -C "$ST" rev-list --count main..HEAD)"
git -C "$CODE_DIR/up" commit -q --allow-empty -m "main moves"
git -C "$ST" merge -q --no-edit main
fresh "$ST" sess-u
assert_eq "  and with main merged in" 0 "$RC"
git -C "$CODE_DIR/up" commit -q --allow-empty -m "main moves again"
git -C "$ST" merge -q --no-commit main >/dev/null 2>&1; code "$ST" extra "merge with an edit"
fresh "$ST" sess-u
assert_eq "  not with an edit made inside the merge" 1 "$RC"

stack old
begin old--st sess-x
LOG="$(git -C "$ST" rev-parse --path-format=absolute --git-path logs/HEAD)"
sed -i 1d "$LOG"
fresh "$ST" sess-x
assert_eq "git dropped old lines from its log: no change" 0 "$RC"
code "$ST" one fix
fresh "$ST" sess-x
assert_eq "  a commit after that still is" 1 "$RC"

echo "# what git's log of a worktree can miss or show differently"
stack remade
remake() { git -C "$CODE_DIR/remade" worktree remove "$ST"; git -C "$CODE_DIR/remade" worktree add -q "$ST" s1; }
begin remade--st sess-w; remake
fresh "$ST" sess-w
assert_eq "a worktree removed and added again with nothing committed: may review" 0 "$RC"
code "$ST" one "feature"; code "$ST" one "$HC"; remake
fresh "$ST" sess-w
assert_eq "  with the session's own commit in it: refused" 1 "$RC"
begin remade--st sess-w2; record "$ST" sess-w2; code "$ST" one "fix"; remake
fresh "$ST" sess-w2
assert_eq "  also after its review" 1 "$RC"

stack moved
git -C "$CODE_DIR/moved" update-ref refs/heads/s1 "$(git -C "$ST" commit-tree -p s1 -m x "s1^{tree}")"
begin moved--st sess-out
fresh "$ST" sess-out
assert_eq "a branch moved from outside the worktree before the round: may review" 0 "$RC"
code "$ST" one "$HC"
fresh "$ST" sess-out
assert_eq "  also after its haircut" 0 "$RC"
code "$ST" one "feature"
fresh "$ST" sess-out
assert_eq "  not after a code commit" 1 "$RC"

begin moved--st sess-or; record "$ST" sess-or
git -C "$ST" checkout -q --orphan orphan; code "$ST" one "feature"
fresh "$ST" sess-or
assert_eq "the first commit on an orphan branch: refused" 1 "$RC"

stack picked
git -C "$ST" checkout -q --detach; code "$ST" one "$HC"; PICK="$(git -C "$ST" rev-parse HEAD)"; git -C "$ST" checkout -q s1
begin picked--st sess-p
git -C "$ST" cherry-pick "$PICK" >/dev/null 2>&1
fresh "$ST" sess-p
assert_eq "a haircut commit cherry-picked: may review" "0 $HC" "$RC $(git -C "$ST" log -1 --format=%s)"

stack clash
git -C "$ST" checkout -q s2; code "$ST" one "s2 edits one"; git -C "$ST" checkout -q s1; echo other >"$ST/one.sh"; git -C "$ST" commit -q -a -m "s1 rewrites one"; git -C "$ST" checkout -q s2
begin clash--st sess-c
git -C "$ST" rebase -q s1 >/dev/null 2>&1
assert_eq "a rebase stops at a conflict" "UU one.sh" "$(git -C "$ST" status --porcelain -uno)"
echo resolved >"$ST/one.sh"; git -C "$ST" add one.sh; GIT_EDITOR=true git -C "$ST" rebase --continue >/dev/null 2>&1
fresh "$ST" sess-c
assert_eq "  finished with rebase --continue: may review" "0 s2" "$RC $(git -C "$ST" rev-parse --abbrev-ref HEAD)"

echo dirty >>"$ST/one.sh"; begin clash--st sess-ad; record "$ST" sess-ad; git -C "$ST" add one.sh
fresh "$ST" sess-ad
assert_eq "git add of an edit made before the review is no fix" 0 "$RC"
echo more >>"$ST/one.sh"; git -C "$ST" add one.sh
fresh "$ST" sess-ad
assert_eq "  a staged new edit is" 1 "$RC"

echo "# a session with no line of its own, outside the round"
stack un
sed -i 's/^stage: .*/stage: build/' "$TASKS_DIR/un--st.md"
started() { mkdir -p "$HOME/.claude/projects/p"; printf '{"type":"mode"}\n{"type":"user","timestamp":"%s"}\n' "$(date -u -d "$2" +%FT%T.000Z)" >"$HOME/.claude/projects/p/$1.jsonl"; }
started sess-late "1 hour"
fresh "$ST" sess-late
assert_eq "nothing committed since it started: may review" 0 "$RC"
started sess-new "1 hour ago"
fresh "$ST" sess-new
assert_eq "code committed since it started: refused" 1 "$RC"
assert "  asking for a fresh session" "^fresh-context review: code was committed.*after this session started.*fresh session" "$OUT"
CLAUDE_CODE_SESSION_ID=sess-new bash "$WB" set un--st stage review-loop >/dev/null 2>&1
fresh "$ST" sess-new
assert_eq "  also once it moved the task into the round itself" "1 sess-new start" "$RC $(rlog un--st | tail -1 | cut -f2-3 | tr '\t' ' ')"
sed -i 's/^stage: .*/stage: draft-pr/' "$TASKS_DIR/un--st.md"
fresh "$ST" sess-new
assert_eq "  and after the round" 1 "$RC"

echo "# Jet's own wb set starts a round"
jet_set() { ( # shellcheck disable=SC1090
  source "$WB"; wb_jet_shell() { return 0; }; cmd_set un--st stage review-loop ) 2>&1; }
code "$ST" one "more"
jet_set >/dev/null
fresh "$ST" sess-j
assert_eq "moving the task into the round: the next session may review" "0 2" "$RC $(rlog un--st | wc -l)"
code "$ST" one "more"
fresh "$ST" sess-j
assert_eq "  until the code changes" 1 "$RC"
jet_set >/dev/null
fresh "$ST" sess-j
assert_eq "  and again with the task already there" "0 3" "$RC $(rlog un--st | wc -l)"
begin un--st sess-own; code "$ST" one "more"
OUT="$(jet_set)"
assert "  and says which sessions the round is for" "session you start from now on.*already refused stays refused" "$OUT"
fresh "$ST" sess-own
assert_eq "  a session with a line of its own stays refused" 1 "$RC"
sed -i 's/^stage: .*/stage: draft-pr/' "$TASKS_DIR/un--st.md"
assert "  the same when it moves the task there" "session you start from now on" "$(jet_set)"
ROWS="$(rlog un--st | wc -l)"
CLAUDE_CODE_SESSION_ID=sess-j bash "$WB" set un--st stage review-loop >/dev/null 2>&1
assert_eq "  a session's own does not" "$ROWS" "$(rlog un--st | wc -l)"

echo "# the haircut gate records the review it lets through"
git -C "$L" checkout -q -b feat/l
begin proj--l sess-r5
gate() {
  jq -n --arg c "$L" --arg s "$1" --arg a "${2:-}" '{hook_event_name:"PreToolUse",tool_name:"Skill",cwd:$c,session_id:$s,tool_input:{skill:"ce-code-review",args:$a}}' |
    WB_SH="$WB" bash "$SELF_DIR/haircut-gate-hook.sh"
}
assert_eq "the round's review passes the gate" "" "$(gate sess-r5 "base:HEAD~1 plan:docs/p.md Not doing: 2 more tracks")"
assert_eq "  and is recorded" sess-r5 "$(rlog proj--l | tail -1 | cut -f2)"
git -C "$L" commit -q --allow-empty -m fixes
assert "after a fix, its second review is denied" "fixes have begun" "$(gate sess-r5)"
git init -q "$HOME/elsewhere"
begin proj--l sess-nd
NOT_DOING="base:HEAD~1 plan:docs/p.md Not doing: edits to ~/elsewhere."
assert_eq "a Not doing line naming another repo: the round's review passes" "" "$(gate sess-nd "$NOT_DOING")"
assert_eq "  and is recorded" sess-nd "$(rlog proj--l | tail -1 | cut -f2)"
git -C "$L" commit -q --allow-empty -m fixes
assert "  and after a fix its second review is denied" "fixes have begun" "$(gate sess-nd "$NOT_DOING")"
assert "  as is the writer's" "entered build" "$(gate sess-build "$NOT_DOING")"
begin proj--l sess-r5b
gate sess-r5b >/dev/null
gate sess-r6 123 >/dev/null
assert_eq "a review of another target is not recorded" sess-r5b "$(rlog proj--l | tail -1 | cut -f2)"

echo "# wb reviewed"
reviewed() { # <session-id> [<task stem>]
  local file="$TASKS_DIR/${2:-proj--a}.md"
  OUT="$(
    # shellcheck disable=SC1090
    source "$WB"
    set +e
    wb_session_task_file() { printf '%s\n' "$file"; }
    CLAUDE_CODE_SESSION_ID="$1" cmd_reviewed sess 2>&1
  )"
  RC=$?
}
stamp() { sed -n 's/^reviewed: *//p' "$TASKS_DIR/${1:-proj--a}.md"; }

reviewed sess-build
assert_eq "wb reviewed from the session that wrote the code: refused" 1 "$RC"
assert "  naming build" "build" "$OUT"
assert_eq "  and nothing is stamped" "" "$(stamp)"

reviewed sess-review
assert_eq "wb reviewed in a round with no review on record: refused" 1 "$RC"
assert "  saying so" "no review by this session is on record" "$OUT"
sed -i 's/^stage: .*/stage: cut-stack/' "$TASKS_DIR/proj--a.md"
reviewed sess-review
assert_eq "  also once the task has left the round" "1 " "$RC $(stamp)"
sed -i 's/^stage: .*/stage: draft-pr/' "$TASKS_DIR/proj--a.md"
log_move proj--a full review-loop draft-pr sess-mover
reviewed sess-mover
assert_eq "  and to the session that moved it out" "1 " "$RC $(stamp)"
sed -i 's/^stage: .*/stage: review/' "$TASKS_DIR/proj--a.md"
reviewed ""
assert_eq "  Jet's own shell may" "0 $(date +%F)" "$RC $(stamp)"
sed -i 's/^reviewed: .*/reviewed:/' "$TASKS_DIR/proj--a.md"
reviewed sess-elsewhere proj--e
assert_eq "  and so may a session on an untracked task" "0 $(date +%F)" "$RC $(stamp proj--e)"
record "$CODE_DIR/proj/.worktrees/a" sess-review
reviewed sess-review
assert_eq "wb reviewed from a fresh session: stamps" 0 "$RC"
assert_eq "  today's date" "$(date +%F)" "$(stamp)"

begin proj--l sess-r7
reviewed sess-r7 proj--l
assert "wb reviewed with only the round's start on record: refused" "no review by this session is on record" "$OUT"
record "$L" sess-r7
printf 'four\n' >>"$L/a.txt"
reviewed sess-r7 proj--l
assert_eq "wb reviewed once the round's fixes have begun: refused" 1 "$RC"
assert "  saying so" "fixes have begun" "$OUT"
assert_eq "  and nothing is stamped" "" "$(stamp proj--l)"
git -C "$L" checkout -q -- a.txt
reviewed sess-r7 proj--l
assert_eq "wb reviewed between the review and the fixes: stamps" "0 $(date +%F)" "$RC $(stamp proj--l)"

[ "$fail" = 0 ] && echo "PASS" || echo "FAILED"
exit "$fail"
