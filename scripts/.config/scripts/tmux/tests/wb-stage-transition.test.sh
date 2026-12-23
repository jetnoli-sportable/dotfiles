#!/usr/bin/env bash
# Tests for the stage-transition helper (wb_stage_move_check, wb_stage_log_append
# in wb.sh): every stage move a task on a track makes, through `wb set stage` or
# a wb continue arm and its pick-up, writes one line to the dossier's
# summary/stages.log, and a registered check that fails refuses the move. The
# release path is covered in wb-continue-hook.test.sh. Also the track= and
# stage= fields on the restart log's lines for tracked tasks.
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
FIX="$(mktemp -d -t wb-stage-transition.XXXXXX)"

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ID WBC_TRANSCRIPT WB_CONTINUE_TEST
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
refute() {
  if printf '%s' "$3" | grep -qE -- "$2"; then
    echo "FAIL - $1"
    echo "       unexpected match: $2"
    fail=1
  else echo "ok   - $1"; fi
}
assert_eq() {
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

export WB_TRACKS_DIR="$FIX/tracks"
mkdir -p "$WB_TRACKS_DIR"
cat >"$WB_TRACKS_DIR/lane.md" <<'EOF'
# Lane

## Settings

cap: none

## Stages

- intake | auto | /track
- research | auto | /track
- plan | auto | /track
- plan-approved | stop
- build | auto | /ce-work, /track

## Permissions

- x

## Stop conditions

- x

## Turn endings

- x

## Stage notes

### intake

x
EOF

# shellcheck disable=SC1090
source "$WB"
# shellcheck disable=SC1091
source "$SELF_DIR/wb-continue.sh"
set +e
WB_STAGE_CHECKS=()

WT="$CODE_DIR/proj/.worktrees/x"
mkdir -p "$WT"
git -C "$WT" init -q 2>/dev/null
printf 'one\n' >"$WT/a.txt"
git -C "$WT" add a.txt && git -C "$WT" commit -q -m init

ENTRY=$'### 2026-12-12 10:00 — wb-save\n\n**Done:** x\n\n**Next:** go on'
mk_task() {
  printf -- '---\nstatus: doing\nrepo: proj\nbranch: x\nworktree: .worktrees/x\ntags: []\ncreated: 2026-12-01\nclosed:\n' >"$TASKS_DIR/$1.md"
  [ -z "${2:-}" ] || printf 'track: %s\nstage: %s\n' "$2" "${3:-}" >>"$TASKS_DIR/$1.md"
  printf -- '---\n# Title\n\n## Plan\n\nplan\n\n## Handoffs\n\n%s\n' "$ENTRY" >>"$TASKS_DIR/$1.md"
}
tf() { printf '%s/%s.md\n' "$TASKS_DIR" "$1"; }
stage_of() { wb_get_frontmatter "$(tf "$1")" stage; }
slog() { cat "$TASKS_DIR/dossiers/$1/summary/stages.log" 2>/dev/null; }
slog_lines() { slog "$1" | grep -c .; }

TS_RE='[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+[+-][0-9]{4}'

echo "# wb set stage: the stage log"
mk_task proj--a lane research
out="$(CLAUDE_CODE_SESSION_ID=sess-a cmd_set proj--a stage plan 2>&1)"
rc=$?
assert_eq "set stage plan: exit 0" 0 "$rc"
assert_eq "  one stage-log line" 1 "$(slog_lines proj--a)"
assert "  naming the time, track, research -> plan and the session" \
  "^${TS_RE}	lane	research	plan	sess-a$" "$(slog proj--a)"

(cmd_set proj--a stage plan-approved) >/dev/null 2>&1
assert "a move from Jet's shell records a blank session field" \
  "^${TS_RE}	lane	plan	plan-approved	$" "$(slog proj--a | tail -1)"

(CLAUDE_CODE_SESSION_ID=sess-a cmd_set proj--a stage plan-approved) >/dev/null 2>&1
assert_eq "setting the stage it already has writes no line" 2 "$(slog_lines proj--a)"

mk_task proj--u
(cmd_set proj--u priority P1) >/dev/null 2>&1
assert_eq "an untracked task's wb set writes no stage log" no \
  "$([ -e "$TASKS_DIR/dossiers/proj--u/summary/stages.log" ] && echo yes || echo no)"

echo "# the target must be a stage of the track"
mk_task proj--t lane research
out="$(wb_stage_check_target "$(tf proj--t)" lane research draft-prs 2>&1)"
rc=$?
assert_eq "a v1 stage the track doesn't list: refused" 1 "$rc"
assert "  naming it" "'draft-prs' is not a stage of track 'lane'" "$out"
wb_stage_check_target "$(tf proj--t)" lane research plan
assert_eq "a stage the track lists: passes" 0 "$?"

echo "# a registered check that fails refuses the move"
fail_check() {
  echo "the chain is broken at R4"
  return 1
}
pass_check() { return 0; }
WB_STAGE_CHECKS+=(pass_check fail_check)

mk_task proj--b lane research
out="$(CLAUDE_CODE_SESSION_ID=sess-b cmd_set proj--b stage plan 2>&1)"
rc=$?
assert_eq "failing check: exit 1" 1 "$rc"
assert "  stderr names the check's reason" "the chain is broken at R4" "$out"
assert_eq "  stage: unchanged" research "$(stage_of proj--b)"
assert_eq "  no stage-log line" 0 "$(slog_lines proj--b)"
assert_eq "  the task lock is released" 0 "$(
  CLAUDE_CODE_SESSION_ID=sess-b cmd_set proj--b priority P2 >/dev/null 2>&1
  echo $?
)"

seen_check() {
  printf '%s|%s|%s|%s\n' "$(basename "$1")" "$2" "$3" "$4" >"$FIX/seen"
  return 0
}
WB_STAGE_CHECKS=(seen_check)
(cmd_set proj--b stage plan) >/dev/null 2>&1
assert_eq "a check is called with the task file, track, from and to" "proj--b.md|lane|research|plan" "$(cat "$FIX/seen")"
WB_STAGE_CHECKS=()

echo "# arm and pick-up"
SID_OLD=sess-old-1
SID_NEW=sess-new-2
mkdir -p "$XDG_STATE_HOME/wb/continue/hooked" && : >"$XDG_STATE_HOME/wb/continue/hooked/$SID_OLD"
arm_as_session() {
  (
    export CLAUDE_CODE_SESSION_ID="$SID_OLD"
    printf '%s' "$2" | wbc_arm "$(tf "$1")"
  ) >/dev/null 2>&1
}
restarting() {
  _wbc_lock "$1"
  wbc_set test "$1" restarting "test" "new_session_id=$2"
  _wbc_unlock "$1"
}
pickup_as() { (
  CLAUDE_CODE_SESSION_ID="$1"
  wbc_pickup "$2" 2>&1
); }

mk_task proj--c lane research
arm_as_session proj--c "/track plan"
assert_eq "arm with passing checks: armed for plan" "armed plan" "$(wbc_get proj--c state) $(wbc_get proj--c stage)"
assert_eq "  the arm itself writes no stage-log line" 0 "$(slog_lines proj--c)"
restarting proj--c "$SID_NEW"
out="$(pickup_as "$SID_NEW" "$(wbc_get proj--c id)")"
assert_eq "  the pick-up asks for no publish" 0 "$(grep -c publish <<<"$out")"
assert_eq "pick-up moves the stage" plan "$(stage_of proj--c)"
assert_eq "  and appends exactly one stage-log line" 1 "$(slog_lines proj--c)"
assert "  whose session is the new session's id, not the arming one's" \
  "^${TS_RE}	lane	research	plan	${SID_NEW}$" "$(slog proj--c)"

mk_task proj--s lane plan
arm_as_session proj--s "/track plan"
assert_eq "a stage's own command restarts it into itself: armed for the same stage" "armed plan" "$(wbc_get proj--s state) $(wbc_get proj--s stage)"
restarting proj--s "$SID_NEW"
pickup_as "$SID_NEW" "$(wbc_get proj--s id)" >/dev/null
assert_eq "  the pick-up leaves the stage" plan "$(stage_of proj--s)"
assert "  and logs a line with the new session's id" "^${TS_RE}	lane	plan	plan	${SID_NEW}$" "$(slog proj--s)"

WB_STAGE_CHECKS=(fail_check)
mk_task proj--d lane research
arm_as_session proj--d "/track plan"
assert_eq "arm with a failing check: ready" ready "$(wbc_get proj--d state)"
assert "  with the check's reason" "the chain is broken at R4" "$(wbc_get proj--d reason)"
assert_eq "  the stage stays research" research "$(stage_of proj--d)"
assert_eq "  no stage-log line" 0 "$(slog_lines proj--d)"
WB_STAGE_CHECKS=()

echo "# the restart log names the track and stage of tracked tasks"
LOG="$XDG_STATE_HOME/wb/continue.log"
assert "a tracked task's line ends in track= and stage=" \
  'stem=proj--d id=proj--d@[0-9a-f]{8} state=ready reason="[^"]*" track=lane stage=research$' "$(grep 'stem=proj--d ' "$LOG" | tail -1)"
mk_task proj--e
(
  export CLAUDE_CODE_SESSION_ID="$SID_OLD"
  wbc_stage "$(tf proj--e)"
) >/dev/null 2>&1
assert "an untracked task's line is unchanged" \
  '^[0-9T:+-]+ wbc event=stage stem=proj--e id=proj--e@[0-9a-f]{8} state=ready reason="saved; waits for a release"$' "$(grep 'stem=proj--e ' "$LOG" | tail -1)"

exit "$fail"
