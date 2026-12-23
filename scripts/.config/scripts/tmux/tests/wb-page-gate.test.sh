#!/usr/bin/env bash
# Tests for the live-page gate (KTD3): `wb summary-published` records a publish
# of the execution summary (link, slug and the page's hash in
# summary/page.json), and the stage check wb_stage_check_page refuses a move
# while the page rebuilt from the records differs from the last recorded
# publish. The check is registered by hand here; wb.sh switches it on for
# Lane.
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
FIX="$(mktemp -d -t wb-page-gate.XXXXXX)"

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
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

export WB_TRACKS_DIR="$FIX/tracks"
mkdir -p "$WB_TRACKS_DIR"
for t in lane full fix; do
  printf '# %s\n\n## Settings\n\ncap: none\n\n## Stages\n\n- intake | auto | /track\n- plan | auto | /track\n- build | auto | /ce-work\n- summary | auto | /track\n- jet-review | stop\n\n## Permissions\n\n- x\n\n## Stop conditions\n\n- x\n\n## Turn endings\n\n- x\n\n## Stage notes\n\n### intake\n\nx\n' "$t" >"$WB_TRACKS_DIR/$t.md"
done

# shellcheck disable=SC1090
source "$WB"
set +e
WB_STAGE_CHECKS=(wb_stage_check_page)

mk_task() {
  printf -- '---\nstatus: doing\nrepo: proj\nbranch: x\nworktree: .worktrees/x\ntags: []\ncreated: 2026-12-01\nclosed:\ntrack: %s\nstage: %s\n---\n# Title\n\n## Plan\n\nplan\n\n## Built\n\n' "$2" "$3" >"$TASKS_DIR/$1.md"
}
D() { printf '%s/dossiers/%s' "$TASKS_DIR" "$1"; }
move() { cmd_set "$1" stage "$2" 2>&1; }
publish() { (cmd_summary_published "$1" "https://claude.ai/artifact/abc" "abc-slug") 2>&1; }
page_hash() { sed 's/<!-- wb:volatile -->.*<!-- \/wb:volatile -->//' "$(D "$1")/execution-summary.html" | sha256sum | cut -d' ' -f1; }

mk_task proj--j lane ''
out="$( (move proj--j intake) )"; rc=$?
assert_eq "joining Lane at its first stage needs no publish" 0 "$rc"
assert_eq "  stage set" intake "$(wb_get_frontmatter "$TASKS_DIR/proj--j.md" stage)"
mk_task proj--k lane ''
out="$( (move proj--k plan) )"; rc=$?
assert_eq "joining Lane past its first stage still needs a publish" 1 "$rc"
assert "  telling the agent to publish first" "publish the execution summary first" "$out"

mk_task proj--a lane intake
out="$( (move proj--a plan) )"
rc=$?
assert_eq "no publish recorded: leaving intake on Lane is refused" 1 "$rc"
assert "  telling the agent to publish first" "publish the execution summary first" "$out"
assert_eq "  stage unchanged" intake "$(wb_get_frontmatter "$TASKS_DIR/proj--a.md" stage)"

out="$(publish proj--a)"
rc=$?
assert_eq "wb summary-published: exit 0" 0 "$rc"
J="$(D proj--a)/summary/page.json"
assert_eq "  page.json holds the link" "https://claude.ai/artifact/abc" "$(jq -r .link "$J")"
assert_eq "  and the slug" abc-slug "$(jq -r .slug "$J")"
assert_eq "  and the hash of the page as rebuilt now" "$(page_hash proj--a)" "$(jq -r .sha256 "$J")"

h1="$(page_hash proj--a)"
python3 "$(_wb_track_script execution-summary.py)" "$TASKS_DIR/proj--a.md" >/dev/null 2>&1
assert_eq "rebuilding twice with no record change gives the same hash" "$h1" "$(page_hash proj--a)"

out="$( (move proj--a plan) )"
rc=$?
assert_eq "after a recorded publish, a move with no new records passes" 0 "$rc"
assert "  and says the page must be republished" "republish the execution summary" "$out"

publish proj--a >/dev/null
printf -- '- 2026-12-12 10:00 | abc1234 | Add the thing | R1\n' >>"$TASKS_DIR/proj--a.md"
out="$( (move proj--a build) )"
rc=$?
assert_eq "a new ## Built line after the publish refuses the next move" 1 "$rc"
assert "  saying the page changed since the last publish" "changed since the last recorded publish" "$out"
assert "  and naming the record that changed" "proj--a.md" "$out"
publish proj--a >/dev/null
out="$( (move proj--a build) )"
rc=$?
assert_eq "  recording a republish lets it pass" 0 "$rc"

publish proj--a >/dev/null
mkdir -p "$XDG_STATE_HOME/wb/continue/proj--a"
printf 'ready\tsaved; waits for a release\tx\t/haircut\n' > "$XDG_STATE_HOME/wb/continue/proj--a/row"
out="$( (move proj--a summary) )"; rc=$?
assert_eq "a save writing the restart row after the publish does not refuse the move" 0 "$rc"
assert "  though the page shows the new wait" "waits for a release|Jet" "$(cat "$(D proj--a)/execution-summary.html")"

out="$( (cmd_summary_check proj--a) 2>&1)"; rc=$?
assert_eq "wb summary-check after a move with no republish: exit 1" 1 "$rc"
assert "  with the gate's reason" "changed since the last recorded publish" "$out"
publish proj--a >/dev/null
( cmd_summary_check proj--a ) >/dev/null 2>&1
assert_eq "  exit 0 once the republish is recorded" 0 "$?"

mk_task proj--l full intake
out="$( (move proj--l plan) )"
assert_eq "Full is gated as Lane is" 1 "$?"

mk_task proj--f fix intake
out="$( (move proj--f plan) )"
rc=$?
assert_eq "on a track the gate is not switched on for, a move passes with no page" 0 "$rc"

mk_task proj--j lane summary
publish proj--j >/dev/null
(move proj--j jet-review) >/dev/null
publish proj--j >/dev/null
assert "after a move and a recorded republish, the page shows the new stage" "jet-review" "$(cat "$(D proj--j)/execution-summary.html")"
assert_eq "  and its hash matches page.json" "$(jq -r .sha256 "$(D proj--j)/summary/page.json")" "$(page_hash proj--j)"

exit "$fail"
