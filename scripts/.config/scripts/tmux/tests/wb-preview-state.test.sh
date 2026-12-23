#!/usr/bin/env bash
# Tests for the task state in the picker (R11, R12): the STATE column
# wb_format_for_display draws from `wb ls --json`, the status block the
# preview opens with (_track_line), and the PR refresh the picker's reload
# starts. Same harness as wb-ls-json.test.sh: fixture HOME/TASKS_DIR, a stub
# wb-store (WB_STORE_BIN) printing fixtures/wb-ls/list.json plus one bare
# task, the pane scan stubbed, and a gh stub that records every call. No
# tmux server: the tmux stub fails every call.
# Run: bash scripts/.config/scripts/tmux/tests/wb-preview-state.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
FIXTURES="$SELF_DIR/tests/fixtures"

FIXTURE="$(mktemp -d -t wb-preview-state.XXXXXX)"
trap 'rm -rf "$FIXTURE"' EXIT

fail=0
assert_eq() {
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
export WB_PR_CACHE_DIR="$FIXTURE/pr"
export GH_TOKEN=test-token
mkdir -p "$XDG_STATE_HOME" "$HOME" "$CODE_DIR" "$TASKS_DIR" "$WB_PR_CACHE_DIR"

BIN="$FIXTURE/bin"
mkdir -p "$BIN"
STORE_JSON="$FIXTURE/list.json"
jq '.tasks += [{stem: "proj--bare", repo: "proj", status: "doing", track: null, stage: null,
  stage_kind: null, plan: {state: "none", path: null}, review: {state: "none", date: null},
  coordinator: false, pr_state: null}]' "$FIXTURES/wb-ls/list.json" >"$STORE_JSON"
cat >"$BIN/wb-store" <<STUB
#!/usr/bin/env bash
cat "$STORE_JSON"
STUB
GH_CALLS="$FIXTURE/gh-calls"
: >"$GH_CALLS"
cat >"$BIN/gh" <<STUB
#!/usr/bin/env bash
echo "\$*" >> "$GH_CALLS"
exit 1
STUB
cat >"$BIN/tmux" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
chmod +x "$BIN"/*
export PATH="$BIN:$PATH"
export WB_STORE_BIN="$BIN/wb-store"
unset TMUX

# shellcheck disable=SC1090
source "$WB"
set +e # wb.sh sets -e; this suite intentionally captures non-zero exits

for t in fix-approved bare lane-approved; do printf -- '---\nstatus: doing\n---\n# %s\n' "$t" >"$TASKS_DIR/proj--$t.md"; done

# shellcheck disable=SC2317 # called by wb.sh
wb_session_table() { printf '0|proj--fix-approved|%s/proj--fix-approved.md|proj|fix-approved\n' "$TASKS_DIR"; }
# shellcheck disable=SC2317 # called by wb.sh
tmux_claude_panes() { printf '2\tproj--fix-approved:1.0\tworking\tTitle\tstale\n'; }

export FZF_COLUMNS=200 WB_PICKER_NOW=1000000 WB_PICKER_SESSION=other
strip_ansi() { sed -E 's/\x1b\[[0-9;]*m//g'; }
row() {
  printf 'proj\t%s\t[b]\t3\t- idle\t\t%s\t%s/%s.md\t%s\t0\t\t\t0\n' "$1" "$1" "$TASKS_DIR" "$1" "${2:-task}"
}
# state_cell — the STATE cell of the display line on stdin: the text under the
# header's STATE, up to its BRANCH ($out, line 1).
state_cell() {
  local header before_state before_branch text
  header="$(line 1 | strip_ansi)"
  before_state="${header%%STATE*}"
  before_branch="${header%%BRANCH*}"
  text="$(strip_ansi | cut -f1)"
  printf '%s\n' "${text:${#before_state}:${#before_branch}-${#before_state}}"
}

# =============================================================================
# The STATE column, through render_rows: one wb ls --json per render.
# =============================================================================
ROWS="$(row proj--fix-approved)
$(row proj--bare)
$(row proj--lane-approved)
$(printf 'proj\tpane-1\t[b]\t3\t- idle\t%%9\tproj--fix-approved\t%s/proj--fix-approved.md\tagent\t1\t\ta1\t0' "$TASKS_DIR")
$(printf 'plain\tplain\t[main]\t3\t- no agent\t\tplain\t%s\trepo\t0\t\t\t0' "$CODE_DIR")"
# shellcheck disable=SC2317 # called by render_rows
collect_combined_rows() { printf '%s\n' "$ROWS"; }
MF="$FIXTURE/mode"
VF="$FIXTURE/view"
echo normal >"$MF"
echo live >"$VF"
out="$(render_rows "$MF" "$VF")"
line() { printf '%s\n' "$out" | sed -n "$1p"; }

assert_eq "the header names the STATE column" "REPO NAME STATE BRANCH AGE" "$(line 1 | strip_ansi | tr -s ' ' | sed 's/ $//')"
assert_eq "a Fix task in build with a plan, review and PR" "build P+ R+ #263" "$(line 2 | state_cell | sed 's/ *$//')"
assert_eq "a task with none of them: a blank cell, no stray separators" "" "$(line 3 | state_cell | tr -d ' ')"
assert_eq "a coordinator row: the marker" "@build P+" "$(line 4 | state_cell | sed 's/ *$//')"
c4="$(line 4 | cut -f1)"
assert_eq "a coordinator row: the coordinator colour on its cell" yes "$([[ "$c4" == *$'\033[34m@build'* ]] && echo yes)"
assert_eq "an agent sub-row: a blank cell" "" "$(line 5 | state_cell | tr -d ' ')"
assert_eq "a repo row: a blank cell" "" "$(line 6 | state_cell | tr -d ' ')"

# PR marks, straight through the jq program. A failed first lookup leaves
# number null (wb-store passes the cache's null through), which reads #?.
pr_mark() { jq -r "$WB_PICKER_STATE_JQ" <<<"{\"tasks\":[{\"stem\":\"s\",\"pr\":$1}]}" | cut -f4; }
assert_eq "an open PR" "#7" "$(pr_mark '{"number":7,"state":"open"}')"
assert_eq "a draft PR" "#7d" "$(pr_mark '{"number":7,"state":"draft"}')"
assert_eq "a merged PR" "#7m" "$(pr_mark '{"number":7,"state":"merged"}')"
assert_eq "a failed lookup of a known PR" "#7?" "$(pr_mark '{"number":7,"state":"unknown"}')"
assert_eq "a failed first lookup: number unknown" "#?" "$(pr_mark '{"number":null,"url":null,"state":"unknown"}')"
w2="$(line 2 | cut -f1 | strip_ansi)"
h="$(line 1 | strip_ansi)"
assert_eq "the row is as wide as the header (its AGE cell padded to 4)" "$((${#h} + 1))" "${#w2}"
assert_eq "the render leaves the document for the preview" proj--fix-approved \
  "$(jq -r '.tasks[] | select(.stem == "proj--fix-approved") | .session.name' "$VF.ls" 2>/dev/null)"

# =============================================================================
# The preview's status block: Track, Plan, Review, PR, Session, in order.
# =============================================================================
block="$(_track_line "$TASKS_DIR/proj--fix-approved.md" "$VF.ls" | strip_ansi)"
assert_eq "the block's lines, in order" "Track    fix · build
Plan     approved · docs/plans/fix.md
Review   done · 2026-12-18
PR       #263 open · https://example.invalid/pull/263
Session  busy · 1 pane · hooks stale · restart" "$(printf '%s\n' "$block" | sed '/^$/d')"
bare="$(_track_line "$TASKS_DIR/proj--bare.md" "$VF.ls" | strip_ansi | sed '/^$/d')"
assert_eq "a bare task spells out none" "Track    none
Plan     none
Review   none
PR       none
Session  none" "$bare"
assert_eq "no document: no block" "" "$(_track_line "$TASKS_DIR/proj--bare.md" "$FIXTURE/missing.ls")"

assert_eq "rendering and the preview never call gh" 0 "$(wc -l <"$GH_CALLS")"

# =============================================================================
# The periodic reload starts the PR refresh in the background when the stamp
# is due, and not when it is fresh.
# =============================================================================
KICKS="$FIXTURE/kicks"
cat >"$BIN/wb-refresh" <<STUB
#!/usr/bin/env bash
sleep 2
echo "\$*" >> "$KICKS"
STUB
chmod +x "$BIN/wb-refresh"
# shellcheck disable=SC2034 # read by _wb_pr_refresh_kick
SELF="$BIN/wb-refresh"
rm -f "$WB_PR_CACHE_DIR/.refresh-stamp"
t0="$(date +%s%N)"
_wb_pr_refresh_kick
t1="$(date +%s%N)"
assert_eq "a due stamp: the kick returns without waiting" yes "$([ $(((t1 - t0) / 1000000)) -lt 1000 ] && echo yes)"
for _ in $(seq 1 40); do
  [ -s "$KICKS" ] && break
  sleep 0.1
done
assert_eq "a due stamp: wb ls --refresh-prs runs" "ls --refresh-prs" "$(cat "$KICKS" 2>/dev/null)"
: >"$KICKS"
touch "$WB_PR_CACHE_DIR/.refresh-stamp"
_wb_pr_refresh_kick
sleep 2.5
assert_eq "a fresh stamp: nothing runs" "" "$(cat "$KICKS")"

# The real verb in its own process: the refresh touches the stamp as it starts.
rm -f "$WB_PR_CACHE_DIR/.refresh-stamp"
bash "$WB" render "$MF" "$VF" >/dev/null 2>&1
for _ in $(seq 1 50); do
  [ -e "$WB_PR_CACHE_DIR/.refresh-stamp" ] && break
  sleep 0.1
done
assert_eq "the render verb kicks the refresh" yes \
  "$([ -e "$WB_PR_CACHE_DIR/.refresh-stamp" ] && echo yes)"

exit "$fail"
