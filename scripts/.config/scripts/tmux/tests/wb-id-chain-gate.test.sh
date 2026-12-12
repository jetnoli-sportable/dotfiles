#!/usr/bin/env bash
# Tests for Lane's ID-chain gate (KTD5): wb_stage_check_id_chain refuses a Lane
# stage move from `plan` on while id-chain.py --check finds a broken link, and
# Jet's move off `plan-approved` stamps the plan (id-chain.py --stamp). Also
# that sourcing wb.sh registers both Lane gates. Built on the track skill's
# chain-task fixture, copied into a temp store.
# Run: bash scripts/.config/scripts/tmux/tests/wb-id-chain-gate.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
CHAIN="$(cd "$SELF_DIR/../../../../claude/.claude/skills/track/fixtures/chain-task" && pwd)"
FIX="$(mktemp -d -t wb-id-chain-gate.XXXXXX)"

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR/dossiers"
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

# Fixture tracks: lane, and the same stages under another name.
export WB_TRACKS_DIR="$FIX/tracks"
mkdir -p "$WB_TRACKS_DIR"
for t in lane stack; do
  printf '# %s\n\n## Settings\n\ncap: none\n\n## Stages\n\n- intake | auto | /track\n- research | auto\n- design | stop\n- plan | auto | /track\n- plan-approved | stop\n- build | auto | /ce-work\n- haircut | auto | /haircut\n\n## Permissions\n\n- x\n\n## Stop conditions\n\n- x\n\n## Turn endings\n\n- x\n\n## Stage notes\n\n### intake\n\nx\n' "$t" >"$WB_TRACKS_DIR/$t.md"
done

# shellcheck disable=SC1090
source "$WB"
set +e
# shellcheck disable=SC1091
source "$SELF_DIR/tests/as-jet.sh"
# shellcheck disable=SC2034 # read by as_jet
AS_JET_DIR="$FIX"

# =============================================================================
echo "# sourcing wb.sh registers both Lane gates"
# =============================================================================
assert "the live-page gate is registered" "(^| )wb_stage_check_page( |$)" "${WB_STAGE_CHECKS[*]}"
assert "the ID-chain gate is registered" "(^| )wb_stage_check_id_chain( |$)" "${WB_STAGE_CHECKS[*]}"
WB_STAGE_CHECKS=(wb_stage_check_id_chain)

cp -R "$CHAIN/repo" "$CODE_DIR/chain-repo"
PLAN="$CODE_DIR/chain-repo/docs/plans/2026-12-01-0900-feat-shelf-labels-plan.md"
# mk_task <stem> <track> <stage> [no-plan]: the chain fixture's task under a new stem.
mk_task() {
  sed -e "s/^track: .*/track: $2/" -e "s/^stage: .*/stage: $3/" "$CHAIN/chain-task.md" >"$TASKS_DIR/$1.md"
  [ -z "${4:-}" ] || sed -i '/^plan: /d' "$TASKS_DIR/$1.md"
  rm -rf "$TASKS_DIR/dossiers/$1"
  cp -R "$CHAIN/dossiers/chain-task" "$TASKS_DIR/dossiers/$1"
}
move() { cmd_set "$1" stage "$2" 2>&1; }
stage_of() { wb_get_frontmatter "$TASKS_DIR/$1.md" stage; }
break_chain() { sed -i 's/^- R1\. \(.*\) (DD1)$/- R1. \1/' "$PLAN"; }
mend_chain() { rm -rf "$CODE_DIR/chain-repo" && cp -R "$CHAIN/repo" "$CODE_DIR/chain-repo"; }

# =============================================================================
echo "# before plan: no chain to check"
# =============================================================================
mk_task proj--a lane research no-plan
out="$( (move proj--a design) )"
rc=$?
assert_eq "Lane research -> design with no plan: passes" 0 "$rc"

# =============================================================================
echo "# from plan on: a broken chain refuses the move on Lane only"
# =============================================================================
break_chain
mk_task proj--b lane plan
out="$( (move proj--b plan-approved) )"
rc=$?
assert_eq "Lane plan -> plan-approved with a broken chain: refused" 1 "$rc"
assert "  naming the broken link" "R1.*design" "$out"
assert_eq "  stage unchanged" plan "$(stage_of proj--b)"

mk_task proj--c stack plan
out="$( (move proj--c plan-approved) )"
rc=$?
assert_eq "the same chain on another track: passes" 0 "$rc"

mk_task proj--d lane build
out="$( (move proj--d haircut) )"
rc=$?
assert_eq "a later Lane stage's exit is checked too" 1 "$rc"
mend_chain

mk_task proj--e lane plan
out="$( (move proj--e plan-approved) )"
rc=$?
assert_eq "Lane plan -> plan-approved with an intact chain: passes" 0 "$rc"

mk_task proj--f lane plan no-plan
out="$( (move proj--f plan-approved) )"
rc=$?
assert_eq "Lane plan exit with no plan: field: refused" 1 "$rc"
assert "  saying the chain can't be read" "plan" "$out"

# =============================================================================
echo "# leaving plan-approved stamps the plan"
# =============================================================================
STAMP="$TASKS_DIR/dossiers/proj--e/plan-approved.json"
assert_eq "no stamp before the approval" no "$([ -f "$STAMP" ] && echo yes || echo no)"
(as_jet cmd_set proj--e stage build) >/dev/null 2>&1
assert_eq "Jet's move plan-approved -> build: stage moved" build "$(stage_of proj--e)"
assert_eq "  and plan-approved.json holds the plan's hash" "$(sha256sum "$PLAN" | cut -d' ' -f1)" \
  "$(jq -r .sha256 "$STAMP" 2>/dev/null)"

mk_task proj--g stack plan-approved
(as_jet cmd_set proj--g stage build) >/dev/null 2>&1
assert_eq "another track's move off plan-approved writes no stamp" no \
  "$([ -f "$TASKS_DIR/dossiers/proj--g/plan-approved.json" ] && echo yes || echo no)"

exit "$fail"
