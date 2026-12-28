#!/usr/bin/env bash
# Tests for `wb lanes`: what it tells wb-store about live sessions and waiting
# markers and recaps, which tree it opens on, where Enter goes, and the docs on `o`.
# Real wb.sh, wb-store and tmux (a private socket) over a made-up store. fzf is
# a stub that picks rows through the real enter: binding.
# Needs a wb-store with `lanes`; for one not installed yet:
#   WB_STORE_BIN=/path/to/wb-store bash wb-lanes.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
CONF="$SELF_DIR/../../../../tmux/.config/tmux/tmux.conf"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
if ! "$WB_STORE_BIN" lanes --help >/dev/null 2>&1; then
  echo "FAIL - $WB_STORE_BIN has no lanes command: pull ~/code/wb-store and rebuild it (wb-store.sh --bin-path), or set WB_STORE_BIN to a build that has one" >&2
  exit 1
fi
FIX="$(mktemp -d -t wb-lanes.XXXXXX)"
SOCK="wb-lanes-$$"
REAL_TMUX="$(command -v tmux)"
REAL_STAT="$(command -v stat)"
trap '"$REAL_TMUX" -L "$SOCK" kill-server 2>/dev/null; rm -rf "${FIX:?}"' EXIT

export HOME="$FIX/home" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export GH_TOKEN=test-token
state_dir() {
  export XDG_STATE_HOME="$FIX/$1"
  MARKS="$XDG_STATE_HOME/wb/needs-you" CONT="$XDG_STATE_HOME/wb/continue" STAMP="$XDG_STATE_HOME/wb/pr/.refresh-stamp"
  mkdir -p "$MARKS" "$CONT" "${STAMP%/*}"
}
state_dir state
mkdir -p "$HOME/.claude/skills/session-hooks/hooks" "$CODE_DIR/proj" "$TASKS_DIR" "$FIX/bin" "$FIX/race"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ID WB_TRACKS_DIR WB_PR_CACHE_DIR WB_CONTINUE_MAX_AGE
unset CLAUDE_SESSIONS_DIR CLAUDE_PROJECTS_DIR REPLY_LOG_DIR

fail=0
assert() { # <desc> <expected-regex> <actual>
  if grep -qE -- "$2" <<<"$3"; then echo "ok   - $1"
  else echo "FAIL - $1"; echo "       expected match: $2"; echo "       got: $(head -8 <<<"$3")"; fail=1; fi
}
refute() { # <desc> <regex that must NOT match> <actual>
  if grep -qE -- "$2" <<<"$3"; then echo "FAIL - $1"; echo "       unexpected match: $2"; echo "       got: $(head -8 <<<"$3")"; fail=1
  else echo "ok   - $1"; fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}
wait_for() { # <command>... — up to 10 s
  local n=0
  until "$@"; do n=$((n + 1)); [ "$n" -lt 500 ] || return 1; sleep 0.02; done
}

# mk <slug> <status> [<frontmatter line>...]
mk() {
  local slug="$1" status="$2"; shift 2
  { printf -- '---\nstatus: %s\nrepo: proj\nbranch: %s\nworktree: .worktrees/%s\n' "$status" "$slug" "$slug"
    [ $# -eq 0 ] || printf '%s\n' "$@"
    printf -- '---\n# %s\n\n## Plan\n' "$slug"; } >"$TASKS_DIR/proj--$slug.md"
}

echo 'set -g base-index 1' >"$FIX/tmux.conf" # wb's window layout needs it
# No client is attached, so jumping to a session only records where to.
cat >"$FIX/bin/tmux" <<STUB
#!/usr/bin/env bash
case "\${1:-}" in attach|switch-client) echo "\$*" >>"$FIX/switches"; exit 0 ;; esac
exec "$REAL_TMUX" -L "$SOCK" -f "$FIX/tmux.conf" "\$@"
STUB
cat >"$FIX/bin/gh" <<STUB
#!/usr/bin/env bash
touch "$FIX/gh-called"
while [ -d "$FIX" ]; do sleep 0.1; done
STUB
# Pick n is line n of picks: Enter on the row "<field 1> <field 2>", or "o " and
# that for the o key, after which the same list reads the next line. It runs the
# list's own o: and enter: bindings, as fzf would. A row that isn't accepted, or
# no line n, is Esc.
cat >"$FIX/bin/fzf" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$@" >"$FIX/fzf-args"
on_enter="\$(sed -n 's/^enter[^:]*:transform(\(.*\))\$/\1/p' "$FIX/fzf-args")"
on_o="\$(sed -n 's/^o:execute(\(.*\))\$/\1/p' "$FIX/fzf-args")"
list=""
while :; do
  n=\$((\$(cat "$FIX/runs") + 1)); echo "\$n" >"$FIX/runs"
  [ -n "\$list" ] || { list="$FIX/list.\$n"; cat >"\$list"; }
  pick="\$(sed -n "\${n}p" "$FIX/picks")"
  [ -n "\$pick" ] || exit 130
  key=enter
  case "\$pick" in "o "*) key=o pick="\${pick#o }" ;; esac
  kind="\${pick%% *}" stem="\${pick#* }"
  row="\$(awk -F'\t' -v k="\$kind" -v s="\$stem" '\$1 == k && \$2 == s { print; exit }' "\$list")"
  [ -n "\$row" ] || { echo "no row \$pick" >>"$FIX/actions"; exit 130; }
  [ "\$key" = o ] || break
  sh -c "\${on_o//\{2\}/\'\$stem\'}" >>"$FIX/said" 2>&1
done
[ -z "\$on_enter" ] || [ "\$(sh -c "\${on_enter//\{2\}/\'\$stem\'}")" = accept ] || { echo "ignored \$kind" >>"$FIX/actions"; exit 130; }
printf '%s\n' "\$row"
STUB
cat >"$FIX/race/stat" <<STUB
#!/usr/bin/env bash
rm -f "$MARKS/proj--gone"
exec "$REAL_STAT" "\$@"
STUB
chmod +x "$FIX"/bin/* "$FIX/race/stat"
export PATH="$FIX/bin:$PATH"
cp "$(command -v sleep)" "$FIX/claude"
echo '{}' >"$HOME/.claude/skills/session-hooks/hooks/hooks.json"
HOOKS="$(cksum <"$HOME/.claude/skills/session-hooks/hooks/hooks.json")"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/as-jet.sh"
# shellcheck disable=SC2034 # read by as_jet
AS_JET_DIR="$FIX"

mk top doing 'tags: [coordinator]'
mk lane doing 'managed_by: proj--top'
mk nested doing 'managed_by: proj--lane'
mk quiet doing 'managed_by: proj--top'
mk resting paused 'managed_by: proj--top'
mk reviewed review 'managed_by: proj--top'
mk later planned 'managed_by: proj--top'
mk idea prospective 'managed_by: proj--top'
mk other-top doing 'tags: [coordinator]'
mk other-lane doing 'managed_by: proj--other-top'
mk solo doing

# session <name> [<task slug>] — a session with one shell pane, and PANE[name].
declare -A PANE
session() {
  tmux new-session -d -s "$1" -x 200 -y 50 -c "$FIX" 'exec sleep 1000'
  if [ -n "${2:-}" ]; then
    tmux set-option -t "=$1:" @task "$TASKS_DIR/proj--$2.md"
    tmux set-option -t "=$1:" @wb_repo proj
    tmux set-option -t "=$1:" @wb_slug "$2"
  fi
  PANE[$1]="$(tmux display-message -p -t "=$1:" '#{pane_id}')"
}
# claude_pane <session> <state> — a window with a Claude in that state. Sets AT,
# its session:window.pane.
claude_pane() {
  local id
  id="$(tmux new-window -d -P -F '#{pane_id}' -t "=$1:" "exec '$FIX/claude' 1000")"
  tmux select-pane -t "$id" -T '✳ made up'
  tmux set-option -p -t "$id" @claude_hooks "${HOOKS%% *}"
  case "$2" in
    needs-you) tmux set-option -p -t "$id" @claude_blocked needs-input ;;
    busy)      tmux set-option -p -t "$id" @claude_working 1 ;;
  esac
  wait_for claude_runs "$id"
  AT="$(tmux display-message -p -t "$id" '#{session_name}:#{window_index}.#{pane_index}')"
}
# shellcheck disable=SC2317 # called by wait_for
claude_runs() { [ "$(tmux display-message -p -t "$1" '#{pane_current_command}')" = claude ]; }

session proj--top top
session proj--nested nested
session proj--solo solo
session plain
session orphan deleted

# from <session> <command>... — run in that session's pane.
from() {
  local pane="${PANE[$1]}"; shift
  TMUX="$("$REAL_TMUX" -L "$SOCK" display-message -p '#{socket_path},#{pid},0')" TMUX_PANE="$pane" "$@"
}
lanes() { bash "$WB" lanes --json "$@"; }
top_from() { from "$1" lanes 2>&1 | jq -r '.coordinator // "list"'; }

echo "# open"
assert_eq "from the coordinator's session: its own tree" proj--top "$(top_from proj--top)"
assert_eq "from a nested lane: the top coordinator" proj--top "$(top_from proj--nested)"
assert_eq "from a task in no tree: the list" list "$(top_from proj--solo)"
assert_eq "from a session with no task: the list" list "$(top_from plain)"
assert_eq "from a session whose task file is gone: the list" list "$(top_from orphan)"
assert_eq "outside tmux: the list" list "$(lanes | jq -r '.coordinator // "list"')"
assert_eq "a task by name, from another tree's session" proj--other-top "$(from proj--top lanes proj--other-lane | jq -r .coordinator)"
assert "a task that doesn't exist is refused" "wb lanes: .*proj--nope" "$(lanes proj--nope 2>&1)"
assert "prefix+O opens the popup" '^bind O display-popup .*wb\.sh lanes' "$(cat "$CONF")"
assert_eq "  and is bound once" 1 "$(grep -cE '^bind(-key)? O ' "$CONF")"
refute "--json never refreshes PRs" . "$(ls "$STAMP" 2>/dev/null)"

echo "# sessions"
lane() { jq -c --arg s "proj--$1" '.lanes[] | select(.stem == $s) | .session'; }
claude_pane proj--nested idle
idle_at="$AT"
claude_pane proj--nested busy
busy_at="$AT"
assert_eq "a busy pane wins over an idle one" "{\"name\":\"proj--nested\",\"pane\":\"$busy_at\",\"state\":\"busy\"}" "$(lanes proj--top | lane nested)"
claude_pane proj--nested needs-you
nested_at="$AT"
doc="$(lanes proj--top)"
assert_eq "a blocked pane wins over both" "{\"name\":\"proj--nested\",\"pane\":\"$nested_at\",\"state\":\"needs-you\"}" "$(lane nested <<<"$doc")"
assert_eq "  and the lane needs Jet, under its manager" '["proj--nested",["proj--top","proj--lane"],["session"]]' \
  "$(jq -c '.needs_you[] | [.stem, .path, [.reasons[].kind]]' <<<"$doc")"
assert_eq "a session with no Claude is idle, with no pane" '{"name":"proj--top","pane":"","state":"idle"}' "$(lane top <<<"$doc")"
assert_eq "a lane with no session" null "$(lane quiet <<<"$doc")"

echo "# recaps"
# recap_on <pane> <session id> <time> <text> — the recap in that pane's transcript.
recap_on() {
  tmux set-option -p -t "$1" @claude_session_id "$2"
  jq -nc --arg at "$3" --arg text "$4" '{type: "system", subtype: "away_summary", content: $text, timestamp: $at}' \
    >"$HOME/.claude/projects/-work/$2.jsonl"
}
action() { lanes proj--top | jq -c '.lanes[] | select(.stem == "proj--nested") | .action | [.source, .text, .at]'; }
mkdir -p "$HOME/.claude/projects/-work"
printf '\n## Now\n\nNext: ship it\n' >>"$TASKS_DIR/proj--nested.md"
tmux set-option -p -t "$nested_at" @claude_session_id sess-gone
assert_eq "a pane whose transcript is missing: the Next line" '["next","ship it",null]' "$(action)"
recap_on "$nested_at" sess-old 2026-12-01T08:00:00.000Z "The older recap."
assert_eq "a recap is its lane's action, with its time" '["recap","The older recap.","2026-12-01T08:00:00Z"]' "$(action)"
recap_on "$idle_at" sess-new 2026-12-01T09:00:00.000Z "The newer recap."
assert_eq "two Claude panes: the newest recap, whichever pane needs Jet" \
  "[\"recap\",\"The newer recap.\",\"2026-12-01T09:00:00Z\"] $nested_at" "$(action) $(lanes proj--top | lane nested | jq -r .pane)"

echo "# reasons"
# mark <slug> <epoch>; request <slug> <state> <reason> <created epoch> <epoch> [<command>]
mark() { echo "page https://example.test/$1 1" >"$MARKS/proj--$1"; touch -d "@$2" "$MARKS/proj--$1"; }
request() {
  mkdir -p "$CONT/proj--$1"
  printf 'id=x\nstate=%s\ncreated=%s\n' "$2" "$4" >"$CONT/proj--$1/request"
  printf '%s\t%s\tsome work\t%s\n' "$2" "$3" "${6-/ce-work}" >"$CONT/proj--$1/row"
  touch -d "@$5" "$CONT/proj--$1/row"
}
now="$(date +%s)"
mark later 1000000000
mark resting 1000000000
request resting ready "saved; waits for a release" "$now" 1000003600
request quiet failed "the pane is gone" "$now" 1000003600
request reviewed refused "you typed since the save" "$now" 1000003600
request lane armed "typed by Jet" "$now" 1000003600
request idea armed "typed by Jet" "$((now - 7200))" 1000003600
request nested ready "saved; waits for a release" "$now" 1000003600 ""
mkdir -p "$CONT/run" "$CONT/born"
: >"$MARKS/proj--lane"
mark gone 1000000000
doc="$(PATH="$FIX/race:$PATH" lanes proj--top)"
reasons() { jq -c --arg s "proj--$1" '[.needs_you[] | select(.stem == $s) | .reasons[] | select(.kind == "waiting") | [.text, .at]]' <<<"$doc"; }
assert_eq "an open /decide surface on a planned task" '[["your answers","2001-09-09T01:46:40Z"]]' "$(reasons later)"
assert_eq "one with a restart to release too: both, each with its own time" \
  '[["your answers","2001-09-09T01:46:40Z"],["your release","2001-09-09T02:46:40Z"]]' "$(reasons resting)"
assert_eq "a failed restart says why" '[["restart failed: the pane is gone","2001-09-09T02:46:40Z"]]' "$(reasons quiet)"
assert_eq "a refused restart says why" '[["restart refused: you typed since the save","2001-09-09T02:46:40Z"]]' "$(reasons reviewed)"
assert_eq "an armed restart past the age limit waits for release" '[["your release","2001-09-09T02:46:40Z"]]' "$(reasons idea)"
assert_eq "a save with no command to run (/wb-continue stay) adds nothing" '[]' "$(reasons nested)"
assert_eq "a fresh armed one and an empty marker add nothing" '[]' "$(reasons lane)"
assert_eq "a marker removed while it reads: the rest still print" "no 6" \
  "$([ -e "$MARKS/proj--gone" ] && echo yes || echo no) $(jq '.needs_you | length' <<<"$doc")"
state_dir state-2

echo "# enter"
# press [<"<kind> <stem>">...] — open the popup's list from session FROM and
# press Enter on those rows, one per screen. The four actions only say what they
# would do. Sets ACTIONS.
FROM=plain
press() {
  : >"$FIX/actions"
  : >"$FIX/said"
  echo 0 >"$FIX/runs"
  touch "$STAMP"
  printf '%s\n' "$@" >"$FIX/picks"
  from "$FROM" bash "$FIX/routes" 2>&1
  ACTIONS="$(cat "$FIX/actions")"
}
cat >"$FIX/routes" <<ROUTES
source "$WB"
tmux_goto_pane() { echo "pane \$1" >>"$FIX/actions"; }
tmux_focus() { echo "session \$1" >>"$FIX/actions"; }
cmd_resume() { echo "resume \$1" >>"$FIX/actions"; }
export EDITOR="$FIX/editor"
SELF="$FIX/wb"
cmd_lanes
ROUTES
# The o key runs wb.sh again. This runs the same function with no real browser.
cat >"$FIX/wb" <<SELF_STUB
#!/usr/bin/env bash
source "$WB"
_wb_page_open() { echo "browser \$1" >>"$FIX/actions"; }
verb="\$1"; shift
"\${verb//-/_}" "\$@"
SELF_STUB
chmod +x "$FIX/wb"
# shellcheck disable=SC2016 # $1 is the editor's own
printf '#!/bin/sh\necho "edit $1" >>"%s"\n' "$FIX/actions" >"$FIX/editor"
chmod +x "$FIX/editor"

cp "$FIX/bin/fzf" "$FIX/fzf-stub"
printf '#!/bin/sh\nexit 2\n' >"$FIX/bin/fzf"
FROM=proj--top
assert "fzf can't open: says to use --json" "wb lanes: .*--json" "$(from "$FROM" bash "$FIX/routes" 2>&1)"
from "$FROM" bash "$FIX/routes" >/dev/null 2>&1
assert_eq "  and fails" 1 "$?"
cp "$FIX/fzf-stub" "$FIX/bin/fzf"

press "lane proj--nested"
assert_eq "a lane with a session: the pane that needs an answer" "pane $nested_at" "$ACTIONS"
press "needs proj--nested"
assert_eq "  from its needs-you row too" "pane $nested_at" "$ACTIONS"
press "lane proj--top"
assert_eq "the coordinator's own row, with no Claude pane: its session" "session proj--top" "$ACTIONS"
press "lane proj--quiet"
assert_eq "a doing lane with no session: resumed" "resume proj--quiet" "$ACTIONS"
press "lane proj--reviewed"
assert_eq "a review lane with no session: resumed" "resume proj--reviewed" "$ACTIONS"
press "next proj--later"
assert_eq "a planned lane: its task file" "edit $TASKS_DIR/proj--later.md" "$ACTIONS"
mark resting "$now"
press "needs proj--resting"
assert_eq "a paused lane: its task file" "edit $TASKS_DIR/proj--resting.md" "$ACTIONS"
rm -f "$MARKS/proj--resting"
press "header "
assert_eq "a heading does nothing" "ignored header" "$ACTIONS"
press "note "
assert_eq "a note does nothing" "ignored note" "$ACTIONS"
assert "only the display field shows" '^--with-nth=6$' "$(cat "$FIX/fzf-args")"
assert "ctrl-r runs the row source for the same tree" "^ctrl-r:reload.*_lanes-rows.*proj--top" "$(cat "$FIX/fzf-args")"

FROM=plain
press "coordinator proj--other-top" "lane proj--other-lane"
assert_eq "a coordinator in the list opens its tree, and Enter works there" "resume proj--other-lane" "$ACTIONS"
press "coordinator proj--other-top"
assert_eq "Esc in that tree goes back to the list, and Esc there closes" "3 same" \
  "$(cat "$FIX/runs") $(cmp -s "$FIX/list.1" "$FIX/list.3" && echo same || echo different)"
FROM=proj--top
press
assert_eq "Esc in a tree the popup opened on closes it" 1 "$(cat "$FIX/runs")"

echo "# docs"
mk docs doing 'managed_by: proj--top' 'track: known-fix' 'stage: build'
DOCS="$TASKS_DIR/dossiers/proj--docs"
mkdir -p "$DOCS/summary"
touch "$DOCS/brief.md" "$DOCS/execution-summary.html"
FROM=proj--top
press "o lane proj--docs" "brief present" "lane proj--quiet"
assert_eq "o, then Enter on a Markdown doc: the editor, then the lanes again" \
  "edit $DOCS/brief.md|resume proj--quiet" "$(paste -sd'|' "$FIX/actions")"
assert "a lane's row shows its place in the track" "proj--docs.* build 2/" "$(sed 's/\x1b\[[0-9;]*m//g' "$FIX/list.1")"
press "o lane proj--docs" "summary present"
assert_eq "a page that was never published: the local file" "browser $DOCS/execution-summary.html" "$ACTIONS"
echo '{"link": "https://example.test/summary"}' >"$DOCS/summary/page.json"
press "o lane proj--docs" "summary present"
assert_eq "a published page: its link" "browser https://example.test/summary" "$ACTIONS"
press "o lane proj--docs" "plan missing"
assert_eq "a missing doc opens nothing" "" "$ACTIONS"
assert "  and says so" "proj--docs.*plan is missing" "$(cat "$FIX/said")"
mkdir -p "$CODE_DIR/proj/docs"
sed -i 's|^stage: build|&\nplan: docs/plan.html|' "$TASKS_DIR/proj--docs.md"
touch "$CODE_DIR/proj/docs/plan.html"
press "o lane proj--docs" "plan present"
assert_eq "another HTML doc never uses the summary's link" "browser $CODE_DIR/proj/docs/plan.html" "$ACTIONS"
press "o lane proj--docs"
assert_eq "Esc in the docs opens nothing and goes back to the lanes" "3 " "$(cat "$FIX/runs") $ACTIONS"
press "o lane proj--quiet"
assert_eq "a lane with no docs says so, with no list" "2" "$(cat "$FIX/runs")"
assert "  by name" "no docs listed for proj--quiet" "$(cat "$FIX/said")"
press "o header "
assert_eq "o on a heading does nothing" "2 " "$(cat "$FIX/runs") $ACTIONS$(cat "$FIX/said")"
FROM=plain
press "o coordinator proj--top"
assert "o in the list of coordinators" "no docs listed for proj--top" "$(cat "$FIX/said")"
assert "wb.sh runs the docs list by its name" "no docs listed for proj--top" "$(bash "$WB" _lanes-docs proj--top proj--top 2>&1 </dev/null)"

# The popup's shell has no Claude above it. An agent here would take the task over.
git init -q "$CODE_DIR/proj"
git -C "$CODE_DIR/proj" commit -q --allow-empty -m init
mk stray doing 'managed_by: proj--missing'
echo 0 >"$FIX/runs"
echo "broken proj--stray" >"$FIX/picks"
from plain as_jet env TMUX_PANE="${PANE[proj--solo]}" bash "$WB" lanes >"$FIX/out" 2>&1
assert_eq "resuming for real starts the session" 0 "$(tmux has-session -t =proj--stray 2>/dev/null; echo $?)"
assert "  goes to it" "proj--stray" "$(cat "$FIX/switches" 2>/dev/null)"
assert_eq "  and doesn't change its manager" "managed_by: proj--missing" "$(grep ^managed_by "$TASKS_DIR/proj--stray.md")"
tmux kill-session -t =proj--stray 2>/dev/null

echo "# footers"
rows() { bash "$WB" _lanes-rows "$@" | cut -f6 | sed 's/\x1b\[[0-9;]*m//g'; }
claude_pane plain needs-you
assert "the list names a task whose manager is missing" "^No coordinator \(1\)" "$(rows)"
tree="$(rows proj--top)"
assert "a tree counts it" "^1 task has no coordinator" "$tree"
assert "a session with no task that needs Jet is counted" "^1 session outside any tree needs you" "$tree"
rm "$TASKS_DIR/proj--stray.md"
tmux kill-session -t =plain
tree="$(rows proj--top)"
assert "with neither, the tree still prints" "^Running" "$tree"
refute "  and neither count shows" "no coordinator|outside any tree" "$tree"

echo "# unsent replies"
unmarked() { [ "$(nested_shows "reply typed, not sent")" = 0 ]; }
screen() { cat "$SELF_DIR/tests/fixtures/unsent-reply/$1.txt" >"$(tmux display-message -p -t "$nested_at" '#{pane_tty}')"; }
nested_shows() { rows proj--top | grep -E '^ *proj--nested ' | grep -cE "$1"; }
screen typed
wait_for nested_shows "reply typed, not sent" >/dev/null
assert_eq "a reply typed in a lane's prompt box marks both its rows" 2 "$(nested_shows "reply typed, not sent")"
assert_eq "  and no other row" 2 "$(rows proj--top | grep -c "reply typed, not sent")"
screen suggestion
wait_for unmarked
assert_eq "a dimmed suggestion doesn't, and both rows stay" "0 2" "$(nested_shows "reply typed, not sent") $(nested_shows .)"

echo "# offline"
rm -f "$STAMP" "$FIX/gh-called"
assert "the rows print while gh hangs" "^Running" "$(rows proj--top)"
assert_eq "  in a PR refresh started behind them" 0 "$(wait_for test -e "$FIX/gh-called"; echo $?)"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
