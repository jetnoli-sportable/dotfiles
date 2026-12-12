#!/usr/bin/env bash
# Tests for the picker's LIVE/DORMANT tabs (U5, reverted from an inline
# combined view to a tab toggle after the inline design turned out to
# visibly flash — collect_dormant_rows is too slow against a real task
# store to recompute on the picker's ~3s auto-reload cadence) — same
# convention as wb-new.test.sh: source wb.sh, a real tmux server on a
# throwaway isolated socket, fixture CODE_DIR/TASKS_DIR/CLAUDE_PROJECTS_DIR.
# Covers collect_dormant_rows directly (no live sessions needed for most of
# it) plus the one scenario that genuinely needs a real session: a renamed
# live session must still suppress its own dormant row (KTD8).
#
# Run: bash scripts/.config/scripts/tmux/tests/wb-picker-rows.test.sh
set -uo pipefail

WB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wb.sh"
FIXTURE_CODE="$(mktemp -d -t wb-picker-code.XXXXXX)"
FIXTURE_TASKS="$(mktemp -d -t wb-picker-tasks.XXXXXX)"
FIXTURE_PROJECTS="$(mktemp -d -t wb-picker-projects.XXXXXX)"
FIXTURE_BIN="$(mktemp -d -t wb-picker-bin.XXXXXX)"
SOCK="wb-picker-sock-$$"
REAL_TMUX="$(command -v tmux)"

cat > "$FIXTURE_BIN/tmux" <<EOF
#!/usr/bin/env bash
exec "$REAL_TMUX" -L "$SOCK" "\$@"
EOF
chmod +x "$FIXTURE_BIN/tmux"
PATH="$FIXTURE_BIN:$PATH"

cleanup() {
  "$REAL_TMUX" -L "$SOCK" kill-server 2>/dev/null || true
  rm -rf "$FIXTURE_CODE" "$FIXTURE_TASKS" "$FIXTURE_PROJECTS" "$FIXTURE_BIN"
}
trap cleanup EXIT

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

export CODE_DIR="$FIXTURE_CODE"
export TASKS_DIR="$FIXTURE_TASKS"
export CLAUDE_PROJECTS_DIR="$FIXTURE_PROJECTS"

# shellcheck disable=SC1090
source "$WB"
set +e   # wb.sh sets -e; this test intentionally captures non-zero exits

mk_task() { # <stem> <status> <repo> <branch> [worktree-override]
  local f="$FIXTURE_TASKS/$1.md" wt="${5:-.worktrees/$4}"
  printf -- '---\nstatus: %s\nrepo: %s\nbranch: %s\nworktree: %s\ntags: []\ncreated: 2026-07-07\nclosed:\n---\n# %s\n' \
    "$2" "$3" "$4" "$wt" "$1" > "$f"
}

mk_transcript() { # <worktree_abs> <id> <touch-date>
  local dir; dir="$(wb_transcript_dir "$1")"
  mkdir -p "$dir"
  printf '{}' > "$dir/$2.jsonl"
  touch -d "$3" "$dir/$2.jsonl"
}

# --- fixture store: exactly the shape the plan's test scenario describes ---
mk_task 'proj--doing-live'    doing   proj feat/doing-live
mk_task 'proj--doing-dormant' doing   proj feat/doing-dormant
mk_task 'proj--in-review'     review  proj feat/in-review
mk_task 'proj--shelved'       paused  proj feat/shelved
mk_task 'proj--planned-task'  planned proj feat/planned-task
mk_task 'proj--doing-cold'    doing   proj feat/doing-cold
mk_task 'proj--no-worktree'   doing   proj feat/no-worktree ""

for stem in doing-live doing-dormant in-review shelved doing-cold; do
  mkdir -p "$FIXTURE_CODE/proj/.worktrees/feat/$stem"
done
mk_transcript "$FIXTURE_CODE/proj/.worktrees/feat/doing-dormant" dormant-id 2026-09-05T00:00:00
mk_transcript "$FIXTURE_CODE/proj/.worktrees/feat/in-review"     review-id  2026-09-06T00:00:00
mk_transcript "$FIXTURE_CODE/proj/.worktrees/feat/shelved"       shelved-id 2026-09-02T00:00:00
# doing-cold and no-worktree deliberately get no transcript.
# doing-live gets a live tmux session instead of a transcript fixture.
tmux new-session -d -s "proj--doing-live" -c "$FIXTURE_CODE/proj/.worktrees/feat/doing-live" 2>/dev/null
tmux set-option -t "=proj--doing-live:" @wb_repo proj >/dev/null
tmux set-option -t "=proj--doing-live:" @wb_slug feat/doing-live >/dev/null

# --- default (normal) mode: two dormant rows, nothing else ------------------
out="$(collect_dormant_rows normal)"
assert "normal mode: doing-dormant present" 'proj--doing-dormant\.md' "$out"
assert "normal mode: in-review present" 'proj--in-review\.md' "$out"
if printf '%s' "$out" | grep -q 'proj--shelved\.md'; then
  echo "FAIL - normal mode: paused task must not appear outside search"; fail=1
else
  echo "ok   - normal mode: paused task absent"
fi
for absent in doing-live planned-task doing-cold no-worktree; do
  if printf '%s' "$out" | grep -q "proj--$absent\.md"; then
    echo "FAIL - normal mode: proj--$absent must not appear"; fail=1
  else
    echo "ok   - normal mode: proj--$absent absent"
  fi
done
row_count="$(printf '%s\n' "$out" | grep -c 'proj--')"
if [ "$row_count" -eq 2 ]; then
  echo "ok   - normal mode: exactly 2 dormant rows"
else
  echo "FAIL - normal mode: expected exactly 2 dormant rows, got $row_count"; fail=1
fi

# --- search mode: paused joins the pool, planned still doesn't --------------
out="$(collect_dormant_rows search)"
assert "search mode: shelved (paused) appears" 'proj--shelved\.md' "$out"
if printf '%s' "$out" | grep -q 'proj--planned-task\.md'; then
  echo "FAIL - search mode: planned task must still be absent"; fail=1
else
  echo "ok   - search mode: planned task still absent"
fi

# --- row shape: kind=task, empty session/target, slug populated ------------
row="$(printf '%s\n' "$out" | grep 'proj--doing-dormant\.md')"
field_count="$(printf '%s' "$row" | awk -F'\t' '{print NF}')"
assert "dormant row: 13 raw fields" '^13$' "$field_count"
# Field 13 is the row's visit time; on a dormant row that is the newest
# transcript's mtime (doing-dormant's single transcript, touched above).
assert "dormant row: field 13 is the newest transcript's epoch" \
  "^$(date -d 2026-09-05T00:00:00 +%s)$" "$(printf '%s' "$row" | cut -f13)"
kind_field="$(printf '%s' "$row" | cut -f9)"
assert "dormant row: kind=task" '^task$' "$kind_field"
target_field="$(printf '%s' "$row" | cut -f6)"
session_field="$(printf '%s' "$row" | cut -f7)"
if [ -z "$target_field" ] && [ -z "$session_field" ]; then
  echo "ok   - dormant row: target and session both empty"
else
  echo "FAIL - dormant row: target/session should both be empty (got target='$target_field' session='$session_field')"; fail=1
fi
slug_field="$(printf '%s' "$row" | cut -f11)"
assert "dormant row: slug populated from branch:" '^feat/doing-dormant$' "$slug_field"

# --- age rendering: a transcript 2 days old reads "...2d" -------------------
mk_task 'proj--two-days-old' doing proj feat/two-days-old
mkdir -p "$FIXTURE_CODE/proj/.worktrees/feat/two-days-old"
mk_transcript "$FIXTURE_CODE/proj/.worktrees/feat/two-days-old" agedid "$(date -u -d '2 days ago' +%Y-%m-%dT%H:%M:%S)"
out="$(collect_dormant_rows normal | grep 'proj--two-days-old\.md')"
assert "age rendering: 2 days old reads 2d" '2d' "$out"
tmux kill-session -t "=proj--doing-live" 2>/dev/null

# --- a downed task with an open /decide surface still needs Jet ------------
DN_STATE="$(mktemp -d -t wb-picker-dnstate.XXXXXX)"
mkdir -p "$DN_STATE/wb/needs-you"
printf 'page https://example.test/a r1\n' > "$DN_STATE/wb/needs-you/proj--doing-dormant"
out="$(XDG_STATE_HOME="$DN_STATE" collect_dormant_rows normal)"
row="$(printf '%s\n' "$out" | grep 'proj--doing-dormant\.md')"
assert "dormant needs-you: labelled needs-you" '^~ needs-you ' "$(printf '%s' "$row" | cut -f5)"
other="$(printf '%s\n' "$out" | grep 'proj--in-review\.md')"
assert "dormant needs-you: an unmarked row keeps its status label" '^~ review ' "$(printf '%s' "$other" | cut -f5)"
assert "dormant needs-you: drawn in the needs-you colour" $'^\033\\[1;35m' "$(printf '%s\n' "$row" | WB_PICKER_SESSION= wb_format_for_display)"
rm -rf "$DN_STATE"

# --- KTD8: a renamed live session still suppresses its dormant row ---------
mk_task 'proj--renamed-src' doing proj feat/renamed-src
mkdir -p "$FIXTURE_CODE/proj/.worktrees/feat/renamed-src"
mk_transcript "$FIXTURE_CODE/proj/.worktrees/feat/renamed-src" renamed-id 2026-09-07T00:00:00
tmux new-session -d -s "proj--renamed-src" -c "$FIXTURE_CODE/proj/.worktrees/feat/renamed-src" 2>/dev/null
tmux set-option -t "=proj--renamed-src:" @wb_repo proj >/dev/null
tmux set-option -t "=proj--renamed-src:" @wb_slug feat/renamed-src >/dev/null
# Confirm it WOULD be dormant before the rename (session name still matches
# the stem, but there's no @task option pointing at it yet — wb_new always
# sets one; simulate that here too so wb_session_task_file resolves it).
tmux set-option -t "=proj--renamed-src:" @task "$FIXTURE_TASKS/proj--renamed-src.md" >/dev/null
tmux rename-session -t "=proj--renamed-src:" "totally-different-name"
out="$(collect_dormant_rows normal)"
if printf '%s' "$out" | grep -q 'proj--renamed-src\.md'; then
  echo "FAIL - a renamed live session's task must not read as dormant"; fail=1
else
  echo "ok   - a renamed live session's task correctly stays off the dormant list"
fi
tmux kill-session -t "=totally-different-name" 2>/dev/null

# --- picker's periodic auto-refresh never blocks on typing (R14) -----------
# The fix is at the bind level: the periodic `load:` reload uses plain
# `reload(...)`, not the blocking `reload-sync(...)` every other action
# bind uses — render_rows itself re-reads the mode file fresh on every
# call, so a stale in-flight refresh mid-search still renders the correctly
# widened pool rather than clobbering it (see render_rows's own header
# comment). Source-text guard, same convention as wb-schema.test.sh's
# _ctrl_x self-guard check — a live "typing is never interrupted" claim
# needs a genuinely attached client to observe, disproportionate here.
picker_block="$(awk '/^picker\(\) \{/{p=1} p{print} p&&/^}/{exit}' "$WB")"
assert "picker: periodic load bind uses async reload, not reload-sync" \
  'load:reload\(sleep 3' "$picker_block"
if printf '%s' "$picker_block" | grep -q 'load:reload-sync'; then
  echo "FAIL - picker: the periodic load bind must not be reload-sync (blocks typing)"; fail=1
else
  echo "ok   - picker: the periodic load bind is not reload-sync"
fi
assert "picker: entering search widens the pool via a reload" \
  'i:.*_set-mode.*search.*reload-sync' "$picker_block"

# --- tmux.conf: the picker launches with a neutral cwd (R15) ---------------
TMUX_CONF="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)/tmux/.config/tmux/tmux.conf"
if [ -f "$TMUX_CONF" ]; then
  bind_m="$(grep '^bind m new-window' "$TMUX_CONF")"
  bind_a="$(grep '^bind a new-window' "$TMUX_CONF")"
  assert "tmux.conf: bind m launches the picker with -c \$HOME" '.-c "\$HOME"' "$bind_m"
  assert "tmux.conf: bind a launches the picker with -c \$HOME" '.-c "\$HOME"' "$bind_a"
else
  echo "FAIL - could not locate tmux.conf at $TMUX_CONF"; fail=1
fi

# --- _down's self-target guard against killing your own session -----------
# Same rationale as wb-schema.test.sh's _ctrl_x self-guard check: exercising
# this live needs a genuinely attached tmux client in the target session,
# disproportionate to fixture here — a source-text guard on _down's own
# function body instead, asserting the identity check exists, it degrades
# to --keep-session (not a full close) on a self-target, and it checks that
# call's own exit status rather than assuming success.
down_block="$(awk '/^_down\(\) \{/{p=1} p{print} p&&/^}/{exit}' "$WB")"
assert "_down: checks for the currently-attached session" \
  'tmux display-message -p' "$down_block"
assert "_down: self-target case degrades to --keep-session" \
  'cmd_down --keep-session "\$session"' "$down_block"
assert "_down: self-target's --keep-session call checks its own exit status" \
  'if ! cmd_down --keep-session' "$down_block"

# --- ctrl-x on a dormant row (session-less task) reaches cmd_done ----------
# Dormant rows have no live session/target field to key off of; the ctrl-x
# bind must also pass the row's ref (task-file) field so _ctrl_x's task
# case can fall back to cmd_done's store-only stem resolution.
assert "picker: ctrl-x bind passes the ref field through to _ctrl_x" \
  'ctrl-x:become\(.*_ctrl-x \{10\} \{8\} \{7\} \{9\}\)' "$picker_block"
ctrl_x_block="$(awk '/^_ctrl_x\(\) \{/{p=1} p{print} p&&/^}/{exit}' "$WB")"
assert "_ctrl_x: task case falls back to a store-only cmd_done when there is no live session" \
  '_ctrl_x_done "\$\(basename "\$ref" \.md\)"' "$ctrl_x_block"

# --- accepting a dormant task row resolves the REAL task file, not a ------
# --- repo+slug re-derivation (KTD7: a wb-breakdown migrated child's -------
# --- inherited branch would otherwise resolve back onto its parent) -------
assert "picker: accepting a task row forces cmd_new onto the row's own ref via the override" \
  '_WB_TASK_FILE_OVERRIDE="\$ref" cmd_new "\$repo" "\$slug"' "$picker_block"

# --- render_rows: LIVE and DORMANT are separate tabs, not one combined -----
# --- view (reverted design) -------------------------------------------------
# The fixture above already produces exactly 2 dormant rows in normal mode;
# reuse it here rather than building a new one.
MODE_FILE="$(mktemp -t wb-test-mode.XXXXXX)"; printf 'normal' > "$MODE_FILE"
VIEW_FILE="$(mktemp -t wb-test-view.XXXXXX)"; printf 'live' > "$VIEW_FILE"

rr_live="$(render_rows "$MODE_FILE" "$VIEW_FILE")"
if printf '%s' "$rr_live" | grep -q 'proj--doing-dormant\.md\|proj--in-review\.md'; then
  echo "FAIL - render_rows(live): dormant rows must never appear in the LIVE tab"; fail=1
else
  echo "ok   - render_rows(live): dormant rows absent from the LIVE tab"
fi

# No cache yet (never toggled to dormant) — render_rows(dormant) must not
# crash and must simply show nothing, not stale/wrong content.
printf 'dormant' > "$VIEW_FILE"
rr_dormant_uncached="$(render_rows "$MODE_FILE" "$VIEW_FILE")"
if printf '%s' "$rr_dormant_uncached" | grep -q 'proj--'; then
  echo "FAIL - render_rows(dormant) with no cache yet must show no task rows"; fail=1
else
  echo "ok   - render_rows(dormant) with no cache yet shows no task rows"
fi

# _refresh_dormant populates the cache; render_rows(dormant) then shows it,
# and — the whole point of caching — shows ONLY the dormant rows, no live
# ones mixed in.
bash "$WB" _refresh-dormant "$MODE_FILE" "$VIEW_FILE" 2>&1 >/dev/null
rr_dormant="$(render_rows "$MODE_FILE" "$VIEW_FILE")"
assert "render_rows(dormant): doing-dormant present after _refresh_dormant" 'proj--doing-dormant\.md' "$rr_dormant"
assert "render_rows(dormant): in-review present after _refresh_dormant" 'proj--in-review\.md' "$rr_dormant"
if printf '%s' "$rr_dormant" | grep -q 'proj--doing-live\.md'; then
  echo "FAIL - render_rows(dormant): a live-tab task must not leak into the DORMANT tab"; fail=1
else
  echo "ok   - render_rows(dormant): no live-tab task leaks into the DORMANT tab"
fi

# _refresh_dormant is a no-op while the LIVE tab is showing (ctrl-r fires it
# unconditionally — see picker()'s ctrl-r bind — so this must not blow away
# an existing dormant cache just because the user is currently on LIVE).
printf 'stale-marker' > "$VIEW_FILE.cache"
printf 'live' > "$VIEW_FILE"
bash "$WB" _refresh-dormant "$MODE_FILE" "$VIEW_FILE" 2>&1 >/dev/null
cache_after="$(cat "$VIEW_FILE.cache" 2>/dev/null)"
assert "_refresh_dormant: no-op while the LIVE tab is active" '^stale-marker$' "$cache_after"

# _toggle_view flips live<->dormant and populates the cache synchronously
# on the way IN to dormant (so the very first render is never empty).
printf 'live' > "$VIEW_FILE"; rm -f "$VIEW_FILE.cache"
bash "$WB" _toggle-view "$MODE_FILE" "$VIEW_FILE" 2>&1 >/dev/null
assert "_toggle_view: live -> dormant" '^dormant$' "$(cat "$VIEW_FILE")"
if [ -s "$VIEW_FILE.cache" ]; then
  echo "ok   - _toggle_view: populates the dormant cache on entry"
else
  echo "FAIL - _toggle_view: dormant cache is empty right after switching in"; fail=1
fi
bash "$WB" _toggle-view "$MODE_FILE" "$VIEW_FILE" 2>&1 >/dev/null
assert "_toggle_view: dormant -> live" '^live$' "$(cat "$VIEW_FILE")"

rm -f "$MODE_FILE" "$VIEW_FILE" "$VIEW_FILE.cache"

# --- picker: tab toggles the view, ctrl-r also refreshes the dormant cache -
assert "picker: tab bind calls _toggle-view then reload-sync" \
  'tab:execute-silent\(.*_toggle-view.*\)\+reload-sync' "$picker_block"
assert "picker: ctrl-r also refreshes the dormant cache before reloading" \
  'ctrl-r:execute-silent\(.*_refresh-dormant.*\)\+reload-sync' "$picker_block"
load_bind_line="$(printf '%s' "$picker_block" | grep -- '--bind "load:')"
if printf '%s' "$load_bind_line" | grep -q '_refresh-dormant\|_toggle-view'; then
  echo "FAIL - picker: the periodic load bind must not trigger a dormant recompute"; fail=1
else
  echo "ok   - picker: the periodic load bind still only re-renders (no dormant recompute)"
fi

# --- picker preview: the context card for a row with a pane, wb's own _preview
# when it's silent and for every row with no pane (dormant rows included)
assert "picker: --preview comes from wb_preview_cmd" 'preview "\$\(wb_preview_cmd\)"' "$picker_block"
PV="$(mktemp -d -t wb-preview.XXXXXX)"
# stubs: the card echoes its argument, or prints nothing for a "silent" one;
# tmux reports the capture it was asked for
printf '#!/bin/sh\ncase "$1" in ""|*silent*) ;; *nolog*) echo "STATE $1"; exit 3 ;; *) echo "CARD $1" ;; esac\n' >"$PV/claude-card.sh"
printf '#!/bin/sh\necho "TMUX $*"\n' >"$PV/tmux"
chmod +x "$PV/claude-card.sh" "$PV/tmux"
printf -- '---\nstatus: doing\n---\n# TASK-FILE-BODY\n' >"$PV/silent-task.md"
git init -q "$PV/silent-repo" && touch "$PV/silent-repo/untracked"
preview() { # <{7}> <{9}> [shell] [{8}] — run the command as fzf does: fields single-quoted, under $SHELL
  local cmd
  cmd="$(SCRIPT_DIR="$PV" wb_preview_cmd)"
  cmd="${cmd//\{7\}/\'$1\'}"; cmd="${cmd//\{8\}/\'${4:-}\'}"; cmd="${cmd//\{9\}/\'$2\'}"
  # colours stripped: the fallback (_preview) styles the task title
  PATH="$PV:$PATH" "${3:-bash}" -c "$cmd" 2>&1 | sed -E 's/\x1b\[[0-9;]*m//g'
}
printf -- '---\nstatus: doing\n---\n# LIVE-TASK-BODY\n' >"$PV/live-task.md"
assert "preview, live task session with no Claude pane: the task summary, not a dormant card" '^LIVE-TASK-BODY$' "$(preview '' "$PV/live-task.md" bash demo-session)"
nolog="$(preview %nolog "$PV/live-task.md" bash demo-session)"
assert "preview, card exit 3 (no logged turns): the state lines" '^STATE %nolog$' "$nolog"
assert "preview, card exit 3: then the pane's screen" '^TMUX capture-pane -ep -t %nolog$' "$nolog"
if command -v zsh >/dev/null 2>&1; then
  assert "preview under zsh: card exit 3 adds the pane's screen" '^TMUX capture-pane -ep -t %nolog$' "$(preview %nolog "$PV/x.md" zsh demo-session)"
fi
assert "preview, live row: the card for the pane" '^CARD %5$' "$(preview %5 "$PV/silent-task.md")"
printf -- '---\nstatus: doing\n---\n# DORMANT-TASK\n' >"$PV/task.md"
dormant="$(preview '' "$PV/task.md")"
assert "preview, dormant row: the task summary" '^DORMANT-TASK$' "$dormant"
if printf '%s\n' "$dormant" | grep -q "^CARD"; then
  echo "FAIL - preview, dormant row: the card is not asked for a task file"; fail=1
else
  echo "ok   - preview, dormant row: the card is not asked for a task file"
fi
assert "preview, live row with a silent card: the pane's screen" '^TMUX capture-pane -ep -t %silent$' "$(preview %silent "$PV/silent-task.md")"
assert "preview, dormant row with a silent card: the task summary" '^TASK-FILE-BODY$' "$(preview '' "$PV/silent-task.md")"
assert "preview, repo row with a silent card: git status" 'untracked$' "$(preview '' "$PV/silent-repo")"
if command -v zsh >/dev/null 2>&1; then
  assert "preview under zsh (fzf runs \$SHELL): live row" '^CARD %5$' "$(preview %5 "$PV/x.md" zsh)"
  assert "preview under zsh: dormant fallback" '^TASK-FILE-BODY$' "$(preview '' "$PV/silent-task.md" zsh)"
fi
# --- the track line (R33): track, stage, what it waits on, the summary link --
TL_STATE="$PV/state"
mk_tl() { # <stem> <track> <stage>
  printf -- '---\nstatus: doing\ntrack: %s\nstage: %s\n---\n# %s\n' "$2" "$3" "$1" > "$FIXTURE_TASKS/$1.md"
}
mk_tl proj--tl-lane lane build
mkdir -p "$TL_STATE/wb/continue/proj--tl-lane" "$FIXTURE_TASKS/dossiers/proj--tl-lane/summary"
printf 'armed\tready to go\tdone x\t/haircut\n' > "$TL_STATE/wb/continue/proj--tl-lane/row"
printf '{\n  "link": "https://claude.ai/artifact/tl-1",\n  "slug": "tl-1",\n  "sha256": "x"\n}\n' \
  > "$FIXTURE_TASKS/dossiers/proj--tl-lane/summary/page.json"
tl_dormant="$(XDG_STATE_HOME="$TL_STATE" preview '' "$FIXTURE_TASKS/proj--tl-lane.md")"
assert "track line, dormant Lane row: track, stage and what it waits on" '^lane · build · waiting: restart armed' "$tl_dormant"
assert "  and the summary link" 'https://claude.ai/artifact/tl-1' "$tl_dormant"
tl_live="$(XDG_STATE_HOME="$TL_STATE" preview %5 "$FIXTURE_TASKS/proj--tl-lane.md")"
assert "track line, live row with a card: the same line" '^lane · build · waiting: restart armed' "$tl_live"
assert "  above the card" '^lane · build.*CARD %5' "$(printf '%s' "$tl_live" | tr '\n' ' ')"
assert_not_tl() { if printf '%s' "$2" | grep -q "$3"; then echo "FAIL - $1"; fail=1; else echo "ok   - $1"; fi; }
assert_not_tl "an untracked row shows no track line" "$(XDG_STATE_HOME="$TL_STATE" preview '' "$PV/task.md")" ' · waiting\|^lane\|^fix'
mk_tl proj--tl-nopage lane plan
tl_np="$(XDG_STATE_HOME="$TL_STATE" preview '' "$FIXTURE_TASKS/proj--tl-nopage.md" 2>&1)"
assert "a Lane row with no publish record: the line, no link" '^lane · plan$' "$tl_np"
assert_not_tl "  and no error" "$tl_np" 'No such file\|error'
mk_tl proj--tl-fix fix intake
mkdir -p "$FIXTURE_TASKS/dossiers/proj--tl-fix"
printf '# Brief\n\nWhat to do.\n\n**Track:** fix — two files, no design questions\n' > "$FIXTURE_TASKS/dossiers/proj--tl-fix/brief.md"
assert "a Fix row at intake shows the proposal's reason" \
  '^fix · intake · proposed: two files, no design questions$' "$(XDG_STATE_HOME="$TL_STATE" preview '' "$FIXTURE_TASKS/proj--tl-fix.md")"

rm -rf "$PV"

# --- the /decide needs-you marker: a task (or plain session) with an open
# buffer or page needs Jet with no Claude pane live (R19, KTD5/KD7) -----------
NY_STATE="$(mktemp -d -t wb-picker-nystate.XXXXXX)"
tmux new-session -d -s plainsess -c "$FIXTURE_CODE" 2>/dev/null
row_field() { printf '%s' "$1" | awk -F'\t' -v n="$2" '{ print $n }'; }
no_marker="$(XDG_STATE_HOME="$NY_STATE" wb_live_session_row proj--doing-live 0)"
assert "marker: without one a pane-less task row is rank 3 'no agent'" '^3$' "$(row_field "$no_marker" 4)"
mkdir -p "$NY_STATE/wb/needs-you"
printf 'page https://example.test/a r1\n' > "$NY_STATE/wb/needs-you/proj--doing-live"
marked="$(XDG_STATE_HOME="$NY_STATE" wb_live_session_row proj--doing-live 0)"
assert "marker: a marked task with no Claude pane is rank 0" '^0$' "$(row_field "$marked" 4)"
assert "marker: ... labelled needs you" ' needs you$' "$(row_field "$marked" 5)"
assert "marker: ... with the agent count left at 0" '^0$' "$(row_field "$marked" 10)"
printf 'buffer /tmp/x.md %%1 abc\n' > "$NY_STATE/wb/needs-you/plainsess"
plain="$(XDG_STATE_HOME="$NY_STATE" wb_live_session_row plainsess 0)"
assert "marker: a plain session is keyed by its name and needs you" '^0$' "$(row_field "$plain" 4)"
assert "marker: ... labelled needs you" ' needs you$' "$(row_field "$plain" 5)"
: > "$NY_STATE/wb/needs-you/plainsess"
empty="$(XDG_STATE_HOME="$NY_STATE" wb_live_session_row plainsess 0)"
assert "marker: an empty marker file does not count" '^3$' "$(row_field "$empty" 4)"

# Through the display pass: counted once, and a multi-agent owner still counts.
snap="$NY_STATE/live.snap"
ny_row() { printf '%s\n' "$marked" | awk -F'\t' -v OFS='\t' -v c="$1" '{ $10 = c; print }'; }
agent_row="$(printf 'proj\tpane-1\t[b]\t3\t- idle\t\tproj--doing-live\t/x\tagent\t1\t\t\t0')"
printf '%s\n' "$(ny_row 0)" | WB_PICKER_SESSION=other wb_format_for_display "$snap" >/dev/null
assert "marker: the snapshot counts a pane-less marked task" '^count	1$' "$(head -1 "$snap")"
printf '%s\n%s\n' "$(ny_row 2)" "$agent_row" | WB_PICKER_SESSION=other wb_format_for_display "$snap" >/dev/null
assert "marker: a marked task with two agents counts once, on the owner row" '^count	1$' "$(head -1 "$snap")"
assert "marker: ... and the owner row is the position u lands on" '^1	proj--doing-live	1	' "$(sed -n 2p "$snap")"
mf="$NY_STATE/mode"; vf="$NY_STATE/view"; echo normal > "$mf"; echo live > "$vf"; cp "$snap" "$vf.snap"
assert "marker: _next_needs selects the marked row" '^pos\(1\)$' "$(FZF_POS=0 _next_needs "$mf" "$vf")"
rm -rf "$NY_STATE"

# --- wb continue rows (U5): a saved session waiting for Jet's release ------
# The row file is written by wbc_set, so these use the real writer. The
# session proj--doing-live is live (created above); its task file is the stem.
# shellcheck disable=SC1091
source "$(dirname "$WB")/wb-continue.sh"
CR_STATE="$(mktemp -d -t wb-picker-crstate.XXXXXX)"
CR_DIR="$CR_STATE/wb/continue/proj--doing-live"
mkdir -p "$CR_DIR"
tmux new-session -d -s crsess -c "$FIXTURE_CODE" 2>/dev/null
tmux set-option -t "=crsess:" @wb_repo proj >/dev/null
tmux set-option -t "=crsess:" @wb_slug feat/doing-live >/dev/null
tmux set-option -t "=crsess:" @task "$FIXTURE_TASKS/proj--doing-live.md" >/dev/null
printf '### 2026-11-15 10:00 — wb-save\n\n**Done:** built the thing\n\n**Next:** go\n' > "$CR_DIR/entry.md"
cr_set() { # <state> <reason> <command>
  XDG_STATE_HOME="$CR_STATE" wbc_set test proj--doing-live "$1" "$2" "task_file=$FIXTURE_TASKS/proj--doing-live.md" "command=$3" >/dev/null
}
cr_row() { XDG_STATE_HOME="$CR_STATE" wb_live_session_row crsess 0; }
cr_preview() { XDG_STATE_HOME="$CR_STATE" _preview_continue "$FIXTURE_TASKS/proj--doing-live.md"; }

cr_set ready "saved; waits for a release" "/ce-code-review"
crr="$(cr_row)"
assert "continue row: ready with a command sorts as rank 1" '^1$' "$(row_field "$crr" 4)"
assert "continue row: ... labelled ready to continue" '^> ready to continue$' "$(row_field "$crr" 5)"
crp="$(cr_preview)"
assert "continue row: the preview shows the Done line" 'Done: built the thing' "$crp"
assert "continue row: the preview shows the command" 'Command: /ce-code-review' "$crp"
crd="$(printf '%s\n' "$crr" | WB_PICKER_SESSION=other wb_format_for_display)"
assert "continue row: the display tags the name (ready)" '\(ready\)' "$crd"
assert "continue row: ... in cyan like finished" $'\033\\[36m' "$crd"

# a session that is working shows working: the ready mark waits for it to go idle
ORIG_CLAUDE_PANES="$(declare -f tmux_claude_panes)"
tmux_claude_panes() { printf '2\tcrsess:0.0\tworking\ttask text\n'; }
crw="$(cr_row)"
assert "continue row: a working session with a ready request stays rank 2" '^2$' "$(row_field "$crw" 4)"
assert "continue row: ... and shows working, not ready to continue" '\* working$' "$(row_field "$crw" 5)"
tmux_claude_panes() { printf '1\tcrsess:0.0\twaiting\ttask text\n'; }
cri="$(cr_row)"
assert "continue row: an idle session with a ready request shows ready to continue" '^1	> ready to continue$' "$(row_field "$cri" 4)	$(row_field "$cri" 5)"
eval "$ORIG_CLAUDE_PANES"

cr_set ready "saved; waits for a release" ""
crn="$(cr_row)"
assert "continue row: ready with no command shows no mark (rank 3)" '^3$' "$(row_field "$crn" 4)"
assert "continue row: ... and the label stays no agent" 'no agent$' "$(row_field "$crn" 5)"
assert_eq_empty() { # <desc> <actual>
  if [ -z "$2" ]; then echo "ok   - $1"; else echo "FAIL - $1"; echo "       got: $2"; fail=1; fi
}
assert_eq_empty "continue row: ... and the preview adds nothing" "$(cr_preview)"

cr_set failed "the pane's shell never appeared" "/ce-code-review"
crf="$(cr_row)"
assert "continue row: failed with a command is rank 1, labelled restart failed" '^1	> restart failed$' "$(row_field "$crf" 4)	$(row_field "$crf" 5)"
assert "continue row: ... the preview says why and that c tries again" 'tries again' "$(cr_preview)"

cr_set armed "a code review, requested by the session" "/ce-code-review"
sed -i "s/^created=.*/created=$((EPOCHSECONDS - 31 * 60))/" "$CR_DIR/request"
cra="$(cr_row)"
assert "continue row: armed 31 minutes ago shows ready to continue" '^1	> ready to continue$' "$(row_field "$cra" 4)	$(row_field "$cra" 5)"
assert "continue row: ... and the preview says c releases it" 'Ready to continue.*c releases it' "$(cr_preview)"
sed -i "s/^created=.*/created=$((EPOCHSECONDS - 5 * 60))/" "$CR_DIR/request"
cra="$(cr_row)"
assert "continue row: armed 5 minutes ago shows no mark (rank 3)" '^3$' "$(row_field "$cra" 4)"
assert_eq_empty "continue row: ... and no preview block" "$(cr_preview)"
cr_set armed "a code review, requested by the session" ""
sed -i "s/^created=.*/created=$((EPOCHSECONDS - 31 * 60))/" "$CR_DIR/request"
assert "continue row: an old armed request with no command shows no mark" '^3$' "$(row_field "$(cr_row)" 4)"

cr_set refused "working tree changed since the save" "/ce-code-review"
crx="$(cr_row)"
assert "continue row: refused shows no mark (rank 3)" '^3$' "$(row_field "$crx" 4)"
assert "continue row: refused shows its reason in the preview" 'working tree changed since the save' "$(cr_preview)"
cr_out="$(XDG_STATE_HOME="$CR_STATE" wbc_release proj--doing-live 2>&1)"
assert "continue row: the key does not release a refused request (says why)" 'refused: working tree changed since the save; not released' "$cr_out"
assert "continue row: ... and the request stays refused" '^refused$' "$(XDG_STATE_HOME="$CR_STATE" wbc_get proj--doing-live state)"

mkdir -p "$CR_STATE/wb/needs-you"
printf 'page https://example.test/a r1\n' > "$CR_STATE/wb/needs-you/proj--doing-live"
cr_set ready "saved; waits for a release" "/ce-code-review"
assert "continue row: an open /decide surface keeps rank 0 (needs you)" '^0$' "$(row_field "$(cr_row)" 4)"
rm -f "$CR_STATE/wb/needs-you/proj--doing-live"
rm -rf "$CR_DIR"
assert "continue row: no request, no mark and no preview block" '^3$' "$(row_field "$(cr_row)" 4)"
assert_eq_empty "continue row: ... (a dormant or never-saved task prints nothing)" "$(cr_preview)"
rm -rf "$CR_STATE"

# the key-hint line: c and C listed, the header still within 120 columns
hint_plain="$(wb_status_line normal live | sed -n 3p | sed -e $'s/\033\\[[0-9;]*m//g')"
assert "continue keys: the hint lists c continue and C all" 'c continue C all' "$hint_plain"
assert "continue keys: the hint is at most 120 columns" '^.{1,120}$' "$hint_plain"
assert "continue keys: c and C stay typeable in search mode (in navkeys)" "navkeys='[^']*,c,C," "$(grep -n "local navkeys=" "$WB")"
assert "continue keys: c releases the selected row, via the ref field" 'c:execute-silent\(.*_continue-release \{9\}' "$(grep -n '"c:execute-silent' "$WB")"
assert "continue keys: C releases every ready row" 'C:execute-silent\(.*_continue-release-all' "$(grep -n '"C:execute-silent' "$WB")"

# --- unseen mark (U6): output Jet missed to a restart ----------------------
UN_DIR="$CR_STATE/wb/continue/unseen"
mkdir -p "$UN_DIR"
assert "unseen row: no unseen file, no mark on the name" '^[^(]*$' "$(row_field "$(cr_row)" 2)"
printf 'sess-a 2 p-a2\n' >"$UN_DIR/proj--doing-live"
assert "unseen row: one restart shows its count on the name" '\(2 unseen\)$' "$(row_field "$(cr_row)" 2)"
printf 'sess-b 3 p-b1\n' >>"$UN_DIR/proj--doing-live"
assert "unseen row: two restarts show the sum" '\(5 unseen\)$' "$(row_field "$(cr_row)" 2)"
assert "unseen row: the mark is in the display too" '5 unseen' "$(cr_row | WB_PICKER_SESSION=other wb_format_for_display)"
rm -f "$UN_DIR/proj--doing-live"
assert "unseen row: file removed (viewer opened), mark gone" '^[^(]*$' "$(row_field "$(cr_row)" 2)"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
