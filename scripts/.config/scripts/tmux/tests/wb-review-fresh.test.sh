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
printf '# Patch\n\n## Settings\n\ncap: default\n\n## Stages\n\n- build\n- review\n- merge\n' >"$FIX/track/tracks/patch.md"
export WB_TRACKS_DIR="$FIX/track/tracks"
mk_wt h
mk_task proj--h h patch review
log_move proj--h patch "" build sess-patch
fresh "$CODE_DIR/proj/.worktrees/h" sess-patch
assert_eq "a made-up track with a writes_code stage gets the check" 1 "$RC"
sed -i '/^writes_code:/d' "$FIX/track/stages/build.md"
fresh "$CODE_DIR/proj/.worktrees/h" sess-patch
assert_eq "  and loses it with the fact" 0 "$RC"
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

echo "# wb reviewed"
reviewed() {
  OUT="$(
    # shellcheck disable=SC1090
    source "$WB"
    set +e
    wb_session_task_file() { printf '%s\n' "$TASKS_DIR/proj--a.md"; }
    CLAUDE_CODE_SESSION_ID="$1" cmd_reviewed sess 2>&1
  )"
  RC=$?
}
stamp() { sed -n 's/^reviewed: *//p' "$TASKS_DIR/proj--a.md"; }

reviewed sess-build
assert_eq "wb reviewed from the session that wrote the code: refused" 1 "$RC"
assert "  naming build" "build" "$OUT"
assert_eq "  and nothing is stamped" "" "$(stamp)"

reviewed sess-review
assert_eq "wb reviewed from a fresh session: stamps" 0 "$RC"
assert_eq "  today's date" "$(date +%F)" "$(stamp)"

[ "$fail" = 0 ] && echo "PASS" || echo "FAILED"
exit "$fail"
