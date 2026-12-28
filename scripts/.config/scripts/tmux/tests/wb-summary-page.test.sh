#!/usr/bin/env bash
# Tests for the execution summary's publish record: `wb summary-published`
# writes the link and slug to summary/page.json, and no stage move waits on it.
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
REPO="$(cd "$SELF_DIR/../../../.." && pwd)"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
FIX="$(mktemp -d -t wb-summary-page.XXXXXX)"

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ID WB_TRACKS_DIR
trap 'rm -rf "${FIX:?}"' EXIT

fail=0
assert_eq() {
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

TF="$TASKS_DIR/proj--a.md"
printf -- '---\nstatus: doing\nrepo: proj\nbranch: x\ntrack: full\nstage: intake\ncreated: 2026-12-01\nclosed:\n---\n# T\n\n## Built\n\n' >"$TF"
PAGE="$TASKS_DIR/dossiers/proj--a/summary/page.json"
stage() { sed -n 's/^stage: *//p' "$TF"; }

echo "# stage moves"
out="$(bash "$WB" set proj--a stage research 2>&1)"
assert_eq "a move on Full with the page never published passes" "0 research" "$? $(stage)"
assert_eq "  and asks for no publish" 0 "$(grep -c publish <<<"$out")"

bash "$WB" summary-published proj--a "https://claude.ai/artifact/abc" abc-slug >/dev/null 2>&1
assert_eq "wb summary-published: exit 0" 0 "$?"
assert_eq "  page.json holds link, slug and recorded" "link recorded slug" "$(jq -r 'keys | join(" ")' "$PAGE")"
assert_eq "  with their values" "https://claude.ai/artifact/abc abc-slug" "$(jq -r '"\(.link) \(.slug)"' "$PAGE")"

printf -- '- U1 | abc1234 | Add the thing | R1\n' >>"$TF"
bash "$WB" set proj--a stage design >/dev/null 2>&1
assert_eq "a move with a record newer than the publish passes" "0 design" "$? $(stage)"

echo "# removed verbs"
for v in summary-check friction; do
  out="$(bash "$WB" "$v" proj--a misled "x" 2>&1)"
  assert_eq "wb $v is refused as unknown" "2 wb: unknown verb '$v' — try wb help" "$? $out"
done
removed='wb friction|cmd_friction|summary-check|summary_check|retro\.py|wb:volatile|wb_stage_check_page|_wb_track_has_live_page|wb_stage_after_move|pragmatic-review'
self="$(basename "${BASH_SOURCE[0]}")"
out="$(cd "$REPO" && git grep -nE "$removed" scripts claude docs/guides ":(exclude)*/$self" 2>/dev/null)"
# above 1: git could not search (an archive copy, a worktree mounted in Docker), and empty output would pass
[ $? -le 1 ] || out="$(cd "$REPO" && grep -rnE "$removed" scripts claude docs/guides --exclude-dir=__pycache__ --exclude="$self")"
assert_eq "nothing live names what was removed" "" "$out"

[ "$fail" = 0 ] && echo "PASS" || echo "FAILED"
exit "$fail"
