#!/usr/bin/env bash
# Tests for wb decide-path, decide-buffer, decide-open and decide-clear
# (wb-decide.sh): the needs-you marker and the nvim split, on a private tmux
# socket with a fake nvim.
#
# tmux safety: every tmux call goes through ONE shim on PATH that fixes the
# socket (-L t under this run's own TMUX_TMPDIR, -f /dev/null); the default
# socket is never touched.
# Run: bash scripts/.config/scripts/tmux/tests/wb-decide-buffer.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"

FIX="$(mktemp -d -t wb-decide-buffer-fixture.XXXXXX)"
HOLDER=""
# shellcheck disable=SC2329  # runs from the EXIT trap
cleanup() {
  [ -z "$HOLDER" ] || kill "$HOLDER" 2>/dev/null
  tmux kill-server >/dev/null 2>&1
  rm -rf "$FIX"
}
trap cleanup EXIT

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
export TMUX_TMPDIR="$FIX/tmuxdir"
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR" "$TMUX_TMPDIR" "$FIX/bin"
unset TMUX TMUX_PANE

# The one tmux shim: a fixed private socket, no config file.
REAL_TMUX="$(command -v tmux)"
cat > "$FIX/bin/tmux" <<'SHIM'
#!/bin/sh
exec "$REAL_TMUX" -L t -f /dev/null "$@"
SHIM
chmod +x "$FIX/bin/tmux"
export REAL_TMUX

# A fake nvim: records the env it got, then lives for the seconds in
# $FIX/nvim-secs. It never edits the file; the test does. It re-executes as a
# process whose argv[0] is nvim, since tmux names a pane's command from that.
cat > "$FIX/bin/nvim" <<'FAKE'
#!/usr/bin/env bash
printf '%s' "${WB_REVIEW_BUFFER:-}" > "$(dirname "$0")/../env-capture"
exec -a nvim sleep "$(cat "$(dirname "$0")/../nvim-secs")"
FAKE
chmod +x "$FIX/bin/nvim"
export PATH="$FIX/bin:$PATH"
nvim_secs() { echo "$1" > "$FIX/nvim-secs"; }

fail=0
assert() { # <desc> <expected-regex> <actual>
  if grep -qE -- "$2" <<<"$3"; then echo "ok   - $1"
  else echo "FAIL - $1"; echo "       expected match: $2"; echo "       got: $(printf '%s' "$3" | head -8)"; fail=1; fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"
  else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}
wait_until() { # <secs> <cmd…>
  local n=$(( $1 * 10 )); shift
  while [ "$n" -gt 0 ]; do "$@" && return 0; sleep 0.1; n=$((n - 1)); done
  return 1
}
wb() { "$BASH" "$WB" "$@"; }
panes() { tmux list-panes -t "=$1:" | wc -l | tr -d ' '; }
# shellcheck disable=SC2329  # run by wait_until
has_panes() { [ "$(panes "$1")" = "$2" ]; }
panes_in() { tmux list-panes -a -F '#{session_name}/#{window_name}' | grep -cxF "$1/$2"; }
sha() { sha256sum "$1" | awk '{print $1}'; }
mk_task() { # <stem> [layout line]
  printf -- '---\nstatus: doing\n%s\n---\n# %s\n\n## Handoffs\n\n## Decisions\n' "${2:-layout: dossier}" "$1" > "$TASKS_DIR/$1.md"
}

NYDIR="$XDG_STATE_HOME/wb/needs-you"
NY="$NYDIR/proj--dec"
mk_task proj--dec
tmux new-session -d -s proj--dec -x 160 -y 40 "sleep 600"
tmux set-option -t "=proj--dec:" @task "$TASKS_DIR/proj--dec.md" >/dev/null
P="$(tmux list-panes -t "=proj--dec:" -F '#{pane_id}')"

# --- decide-path -------------------------------------------------------------------------
DR="$TASKS_DIR/dossiers/proj--dec/decision-records"
ans="$(TMUX_PANE="$P" wb decide-path)"
assert "decide-path in a dossier task: a fresh stamped file in its decision-records" \
  "^$DR/[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}-decide\.md$" "$ans"
assert_eq "the folder is created and the name reserved" yes "$([ -f "$ans" ] && echo yes || echo no)"
ans_b="$(TMUX_PANE="$P" wb decide-path)"
assert_eq "a second call in the same minute gives another name" yes "$([ "$ans" != "$ans_b" ] && echo yes || echo no)"
spec="$(TMUX_PANE="$P" wb decide-path --page 'My page!')"
assert "decide-path --page: <stamp>-<slug>/spec.json" "^$DR/[0-9-]{15}-my-page/spec\.json$" "$spec"
assert_eq "and the page folder exists" yes "$([ -d "${spec%/*}" ] && echo yes || echo no)"
mk_task proj--old "status_note: legacy"
tmux new-session -d -s proj--old "sleep 600"
tmux set-option -t "=proj--old:" @task "$TASKS_DIR/proj--old.md" >/dev/null
O="$(tmux list-panes -t "=proj--old:" -F '#{pane_id}')"
assert "a task not on the dossier layout still gets its dossier folder" \
  "^$TASKS_DIR/dossiers/proj--old/decision-records/[0-9-]{15}-decide\.md$" "$(TMUX_PANE="$O" wb decide-path)"
assert "--task names the task without a pane" "^$DR/" "$(wb decide-path --task proj--dec)"

tmux new-session -d -s plain "sleep 600"
Q="$(tmux list-panes -t "=plain:" -F '#{pane_id}')"
assert "outside a task, in tmux: under the state dir, keyed by the session" \
  "^$XDG_STATE_HOME/wb/decide/plain/[0-9-]{15}-decide\.md$" "$(TMUX_PANE="$Q" wb decide-path)"
out="$(wb decide-path 2>&1)"; code=$?
assert_eq "outside a task and outside tmux it exits 1" 1 "$code"
assert "and says why" 'neither a wb task nor in tmux' "$out"
out="$(TMUX_PANE="$P" wb decide-path --task nope 2>&1)"; code=$?
assert_eq "a --task that names no task exits 1" 1 "$code"
assert "and says so" "no task 'nope'" "$out"

# --- decide-buffer: open, mark, wait ----------------------------------------------------
ans="$FIX/answers-1.md"; echo "Q1: yes or no?" > "$ans"
sha1="$(sha "$ans")"
nvim_secs 3
TMUX_PANE="$P" wb decide-buffer "$ans" > "$FIX/out1" 2>&1 &
w1=$!
wait_until 5 test -s "$NY"
assert_eq "it opens one split in the task's session" 2 "$(panes proj--dec)"
split="$(tmux list-panes -t "=proj--dec:" -F '#{pane_id}' | grep -vxF "$P")"
assert_eq "and marks the task: file, the split's pane, the checksum from before the edit" \
  "buffer $ans $split $sha1" "$(cat "$NY" 2>/dev/null)"
assert_eq "the editor got WB_REVIEW_BUFFER=1" 1 "$(cat "$FIX/env-capture" 2>/dev/null)"
assert_eq "it keeps waiting while the split is open" yes "$(kill -0 "$w1" 2>/dev/null && echo yes || echo no)"
echo "answered" >> "$ans"

# AE1: a re-run on a file whose split is still open waits on that split.
TMUX_PANE="$P" wb decide-buffer "$ans" > "$FIX/out2" 2>&1 &
w2=$!
sleep 1
assert_eq "a re-run opens no second split" 2 "$(panes proj--dec)"
assert_eq "and is still waiting" yes "$(kill -0 "$w2" 2>/dev/null && echo yes || echo no)"
wait "$w1"; c1=$?
wait "$w2"; c2=$?
assert_eq "the first exits 0 once the split closes" 0 "$c1"
assert_eq "and so does the re-run" 0 "$c2"
assert_eq "the first prints the file, its open-time checksum, and that it changed" \
  "file: $ans
sha: $sha1
changed: yes" "$(cat "$FIX/out1")"
assert_eq "the re-run prints the same" "$(cat "$FIX/out1")" "$(cat "$FIX/out2")"
assert_eq "the split is gone" 1 "$(panes proj--dec)"
assert_eq "the marker line stays, with one line for the file" "buffer $ans $split $sha1" "$(cat "$NY")"

# AE6: pane gone and file changed since the first open: nothing opens, the answers are read.
ans2="$FIX/answers-2.md"; echo "Q2: a or b?" > "$ans2"; sha2="$(sha "$ans2")"
nvim_secs 600
TMUX_PANE="$P" wb decide-buffer "$ans2" > "$FIX/out3" 2>&1 &
w3=$!
wait_until 5 grep -q "^buffer $ans2 " "$NY"
split2="$(sed -n "s|^buffer $ans2 \(%[0-9]*\) .*|\1|p" "$NY")"
echo "A" >> "$ans2"
tmux kill-pane -t "$split2"
wait "$w3"
out="$(TMUX_PANE="$P" wb decide-buffer "$ans2" 2>&1)"; code=$?
assert_eq "re-run after the pane is gone and the file changed: exit 0" 0 "$code"
assert_eq "it opens no split" 1 "$(panes proj--dec)"
assert_eq "and prints the file as changed" "file: $ans2
sha: $sha2
changed: yes" "$out"
assert_eq "the marker line keeps its original checksum" "buffer $ans2 $split2 $sha2" "$(grep "^buffer $ans2 " "$NY")"

# The next round: the session rewrites the same file and reopens it with --reopen.
# A split opens and the checksum is taken afresh, so the rewrite isn't read as answers.
printf 'Q2b: c or d?\n' > "$ans2"; sha2b="$(sha "$ans2")"
nvim_secs 3
TMUX_PANE="$P" wb decide-buffer --reopen "$ans2" > "$FIX/out-reopen" 2>&1 &
wr=$!
wait_until 5 has_panes proj--dec 2
assert_eq "--reopen on a rewritten file opens a split" 2 "$(panes proj--dec)"
assert_eq "its line has the new checksum, on a single line" "1 $sha2b" \
  "$(grep -c "^buffer $ans2 " "$NY") $(sed -n "s|^buffer $ans2 %[0-9]* ||p" "$NY")"
wait "$wr"
assert_eq "closed untouched, that round reports unchanged" "file: $ans2
sha: $sha2b
changed: no" "$(cat "$FIX/out-reopen")"
nvim_secs 600

# A recorded pane that is gone, file unchanged: a fresh split, the first checksum kept.
ans3="$FIX/answers-3.md"; echo "Q3: ok?" > "$ans3"; sha3="$(sha "$ans3")"
TMUX_PANE="$P" wb decide-buffer "$ans3" > /dev/null 2>&1 &
w4=$!
wait_until 5 grep -q "^buffer $ans3 " "$NY"
split3="$(sed -n "s|^buffer $ans3 \(%[0-9]*\) .*|\1|p" "$NY")"
tmux kill-pane -t "$split3"
wait "$w4"
nvim_secs 3
TMUX_PANE="$P" wb decide-buffer "$ans3" > "$FIX/out5" 2>&1 &
w5=$!
wait_until 5 has_panes proj--dec 2
assert_eq "pane gone, file unchanged: the re-run opens a split" 2 "$(panes proj--dec)"
new3="$(sed -n "s|^buffer $ans3 \(%[0-9]*\) .*|\1|p" "$NY")"
assert_eq "the marker has the new pane" yes "$([ -n "$new3" ] && [ "$new3" != "$split3" ] && echo yes || echo no)"
assert_eq "and still the first checksum, on a single line" "1 $sha3" \
  "$(grep -c "^buffer $ans3 " "$NY") $(sed -n "s|^buffer $ans3 %[0-9]* ||p" "$NY")"
wait "$w5"
assert "that run reports the file unchanged" 'changed: no' "$(cat "$FIX/out5")"

# A recorded pane that now runs something else (the base pane runs sleep): same, a fresh split.
printf 'buffer %s %s %s\n' "$ans3" "$P" "$sha3" > "$NY"
TMUX_PANE="$P" wb decide-buffer "$ans3" > /dev/null 2>&1 &
w6=$!
wait_until 5 has_panes proj--dec 2
assert_eq "a recorded pane not running nvim is not waited on: a fresh split opens" 2 "$(panes proj--dec)"
assert_eq "its line has the new pane and the first checksum" "yes $sha3" \
  "$([ "$(sed -n "s|^buffer $ans3 \(%[0-9]*\) .*|\1|p" "$NY")" != "$P" ] && echo yes || echo no) $(sed -n "s|^buffer $ans3 %[0-9]* ||p" "$NY")"
wait "$w6"
rm -f "$NY"

# A path with a space: a re-run reuses the open split (the pane is tagged with
# @wb_decide_file and compared exactly, not matched inside tmux's escaped start command).
ans4="$FIX/answers 4.md"; echo "Q4: spaced?" > "$ans4"
nvim_secs 3
TMUX_PANE="$P" wb decide-buffer "$ans4" > "$FIX/out-sp1" 2>&1 &
wsp1=$!
wait_until 5 has_panes proj--dec 2
assert_eq "spaced path: opens one split" 2 "$(panes proj--dec)"
split4="$(tmux list-panes -t "=proj--dec:" -F '#{pane_id}' | grep -vxF "$P")"
assert_eq "spaced path: the split is tagged with the file" "$ans4" "$(tmux show-options -p -v -t "$split4" @wb_decide_file)"
TMUX_PANE="$P" wb decide-buffer "$ans4" > "$FIX/out-sp2" 2>&1 &
wsp2=$!
sleep 1
assert_eq "spaced path: a re-run opens no second split" 2 "$(panes proj--dec)"
assert_eq "spaced path: and is still waiting" yes "$(kill -0 "$wsp2" 2>/dev/null && echo yes || echo no)"
wait "$wsp1"; wait "$wsp2"
assert_eq "spaced path: both report the same" "$(cat "$FIX/out-sp1")" "$(cat "$FIX/out-sp2")"
rm -f "$NY"

# A recorded pane that runs nvim but is tagged for another file is not waited on: a fresh split.
ans5="$FIX/answers-5.md"; echo "Q5: other?" > "$ans5"; sha5="$(sha "$ans5")"
nvim_secs 5
TMUX_PANE="$P" wb decide-buffer "$ans4" > /dev/null 2>&1 &
wo=$!
wait_until 5 has_panes proj--dec 2
other="$(tmux list-panes -t "=proj--dec:" -F '#{pane_id}' | grep -vxF "$P")"
printf 'buffer %s %s %s\n' "$ans5" "$other" "$sha5" >> "$NY"
TMUX_PANE="$P" wb decide-buffer "$ans5" > /dev/null 2>&1 &
w7=$!
wait_until 5 has_panes proj--dec 3
assert_eq "an nvim split tagged for another file is not waited on: a fresh split opens" 3 "$(panes proj--dec)"
wait "$wo"; wait "$w7"
rm -f "$NY"

# --- decide-open and decide-clear --------------------------------------------------------
printf 'buffer %s %%99 %s\n' "$ans" "$sha1" > "$NY"
TMUX_PANE="$P" wb decide-open page https://example.test/artifact/x r1 --no-check
assert_eq "decide-open adds a page line" "buffer $ans %99 $sha1
page https://example.test/artifact/x r1" "$(cat "$NY")"
TMUX_PANE="$P" wb decide-open page https://example.test/artifact/x r2 --no-check
assert_eq "a later rev of the same url replaces its line" "buffer $ans %99 $sha1
page https://example.test/artifact/x r2" "$(cat "$NY")"
TMUX_PANE="$P" wb decide-clear "$ans"
assert_eq "decide-clear <file> drops only that line" "page https://example.test/artifact/x r2" "$(cat "$NY")"
TMUX_PANE="$P" wb decide-clear https://example.test/artifact/x
assert_eq "clearing the last line removes the marker" no "$([ -e "$NY" ] && echo yes || echo no)"
TMUX_PANE="$P" wb decide-open page https://example.test/artifact/y r1 --no-check
wb decide-open page https://example.test/artifact/z r1 --no-check --task proj--dec
assert_eq "--task works without a pane" 2 "$(wc -l < "$NY" | tr -d ' ')"
TMUX_PANE="$P" wb decide-clear --all
assert_eq "decide-clear --all removes the marker" no "$([ -e "$NY" ] && echo yes || echo no)"
out="$(TMUX_PANE="$Q" wb decide-open page https://example.test/artifact/plain r1; cat "$NYDIR/plain")"
assert_eq "outside a task the marker is keyed by the session name" "page https://example.test/artifact/plain r1" "$out"
TMUX_PANE="$Q" wb decide-clear --all

# --- the answer check: decide-open's flags -----------------------------------------------
URL=https://example.test/artifact/checked
decide() { TMUX_PANE="$P" wb "$@" 2>&1; }
record() { echo "**Answer:** A." | decide decision "$@" >/dev/null; }
marker() { cat "$NY" 2>/dev/null; }
echo "buffer $FIX/gone.md %99 0" > "$NY"
out="$(decide decide-open page "$URL" r1)"; code=$?
assert_eq "in a task, decide-open with neither flag is refused" 1 "$code"
assert "naming both flags" 'pass --spec.*--no-check' "$out"
out="$(decide decide-open page "$URL" r1 --spec "$spec" --no-check)"; code=$?
assert_eq "both flags are a usage error" "1 usage" "$code ${out%%:*}"
rm -f "$spec"
out="$(decide decide-open page "$URL" r1 --spec "$spec")"; code=$?
assert_eq "a spec that doesn't exist is refused" 1 "$code"
assert "by name" "no such file: $spec" "$out"
echo '{"items": []}' | tee "$FIX/spec.json" > "${spec%/*}/page.json"
for wrong in "$FIX/spec.json" "${spec%/*}/page.json"; do
  out="$(decide decide-open page "$URL" r1 --spec "$wrong")"; code=$?
  assert_eq "a spec decide-clear would not find is refused: ${wrong##*/}" 1 "$code"
  assert "pointing at the right one" 'wb decide-path --page' "$out"
  assert_eq "and links nothing" no "$([ -e "${wrong%/*}/page-url" ] && echo yes || echo no)"
done
assert_eq "each refusal leaves the marker as it was" "buffer $FIX/gone.md %99 0" "$(marker)"
rm -f "$NY"

# --- the answer check: pages -------------------------------------------------------------
echo '{"layout": "items", "items": [{"id": "a", "title": "Which format"}, {"id": "b", "title": "Where it lives"}]}' > "$spec"
decide decide-open page "$URL" r1 --spec "$spec"
assert_eq "--spec links the page to its spec" "$URL" "$(cat "${spec%/*}/page-url")"
assert_eq "and the marker line keeps its format" "page $URL r1" "$(marker)"
record "Which format"
out="$(decide decide-clear "$URL")"; code=$?
assert_eq "an unrecorded item: decide-clear is refused" 1 "$code"
assert_eq "naming that item and no other" "  Where it lives" "$(grep '^  ' <<<"$out")"
assert "with the ways to proceed" 'wb decision.*--answers.*--open.*--abandoned' "$(tr '\n' ' ' <<<"$out")"
assert_eq "and the marker line stays" "page $URL r1" "$(marker)"
ln -s "$TASKS_DIR" "$FIX/tasks-link"
decide decide-open page "$URL" r1 --spec "$FIX/tasks-link/${spec#"$TASKS_DIR"/}"; code=$?
assert_eq "the dossier spec by another path is accepted" 0 "$code"
out="$(decide decide-clear --open "Not on the page" "$URL")"; code=$?
assert_eq "--open with a title that isn't on the page still refuses" "1 page $URL r1" "$code $(marker)"
out="$(decide decide-clear --open "where it lives" --open "Which format" "$URL")"; code=$?
assert_eq "--open with the missing title clears" "0 " "$code $(marker)"
assert_eq "printing only the unrecorded title" "  Where it lives" "$(grep '^  ' <<<"$out")"
assert "and to ask it again in chat" 'ask.*again in chat' "$out"
decide decide-open page "$URL" r1 --spec "$spec"
record "Where it lives"
out="$(decide decide-clear "$URL")"; code=$?
assert_eq "with every item recorded it clears, saying nothing" "0  " "$code $out $(marker)"

echo '{"layout": "items", "items": [{"id": "a", "title": "Never recorded"}]}' > "$spec"
decide decide-open page "$URL" r1 --spec "$spec"
decide decide-open page "$URL-2" r1 --no-check
decide decide-clear --abandoned "$URL"; code=$?
assert_eq "--abandoned drops that surface only" "0 page $URL-2 r1" "$code $(marker)"
decide decide-clear "$URL-2"; code=$?
assert_eq "a page opened with --no-check clears" "0 " "$code $(marker)"
decide decide-open page "$URL" r1 --spec "$spec"
decide decide-open page "$URL-2" r1 --no-check
decide decide-clear --all; code=$?
assert_eq "--all drops both without a check" "0 " "$code $(marker)"
out="$(decide decide-clear --open "Never recorded" --abandoned "$URL")"
assert "--open with --abandoned is a usage error" '^usage:' "$out"

newer="$DR/9999-01-01-0000-newer"; mkdir -p "$newer"
echo '{"layout": "items", "items": [{"id": "a", "title": "In the newer spec"}]}' > "$newer/spec.json"
decide decide-open page "$URL" r2 --spec "$newer/spec.json"
out="$(decide decide-clear "$URL")"
assert_eq "one url in two folders: the newest folder's spec is checked" "  In the newer spec" "$(grep '^  ' <<<"$out")"
echo '{"layout": "verdicts", "items": [{"id": "a", "title": "Row"}]}' > "$newer/spec.json"
decide decide-clear "$URL"; code=$?
assert_eq "a verdicts page clears" "0 " "$code $(marker)"
decide decide-open page "$URL" r2 --spec "$newer/spec.json"
echo '{not json' > "$newer/spec.json"
out="$(decide decide-clear "$URL")"; code=$?
assert_eq "a spec that isn't valid JSON clears" "0 " "$code $(marker)"
assert "with a warning" "couldn't check" "$out"
echo '{}' > "$newer/spec.json"
decide decide-open page "$URL" r2 --spec "$newer/spec.json"
rm -f "$newer/spec.json"
out="$(decide decide-clear "$URL")"; code=$?
assert_eq "a spec that is gone clears, saying nothing" "0  " "$code $out $(marker)"

# --- the answer check: buffers -----------------------------------------------------------
qbuf="$FIX/check buffer.md"
printf '# Decisions: x\n\n## 1. Buffer question\n\n- [ ] A\n' > "$qbuf"
mark_buffer() { echo "buffer $1 %99 $(sha "$1")" > "$NY"; }
mark_buffer "$qbuf"
decide decide-clear "$qbuf"; code=$?
assert_eq "an unchanged buffer clears" "0 " "$code $(marker)"
mark_buffer "$qbuf"; line="$(marker)"
sed -i 's/\[ \]/[x]/' "$qbuf"
out="$(decide decide-clear "$qbuf")"; code=$?
assert_eq "a changed one with a lost answer is refused, its line kept" "1 $line" "$code $(marker)"
assert_eq "naming the question" "  Buffer question" "$(grep '^  ' <<<"$out")"
record --answers "Buffer question" "Another title"
decide decide-clear "$qbuf"; code=$?
assert_eq "a decision with --answers settles it" "0 " "$code $(marker)"
printf '# Run and paste: x\n\n## 1. Step\n\nOutput:\n' > "$qbuf"
mark_buffer "$qbuf"; echo ok >> "$qbuf"
decide decide-clear "$qbuf"; code=$?
assert_eq "a run-and-paste buffer clears" "0 " "$code $(marker)"
mark_buffer "$qbuf"; rm -f "$qbuf"
decide decide-clear "$qbuf"; code=$?
assert_eq "a deleted buffer clears" "0 " "$code $(marker)"

printf '# Decisions: x\n\n## 1. Outside a task\n' > "$qbuf"
echo "buffer $qbuf %99 0" > "$NYDIR/plain"
TMUX_PANE="$Q" wb decide-clear "$qbuf"; code=$?
assert_eq "outside a task nothing is checked" "0 no" "$code $([ -e "$NYDIR/plain" ] && echo yes || echo no)"

# --- the marker's own lock ---------------------------------------------------------------
mkdir -p "$XDG_STATE_HOME/wb/locks"
LF="$XDG_STATE_HOME/wb/locks/needs-you-proj--dec.lock"
( exec 9>>"$LF"; flock 9; exec sleep 60 ) &
HOLDER=$!
sleep 0.5
TMUX_PANE="$P" wb decide-open page https://example.test/artifact/held r1 --no-check >/dev/null 2>&1; code=$?
assert_eq "a held marker lock makes decide-open exit 75" 75 "$code"
assert_eq "writing nothing" no "$([ -e "$NY" ] && echo yes || echo no)"
TMUX_PANE="$P" wb decide-buffer "$ans" >/dev/null 2>&1; code=$?
assert_eq "and decide-buffer exit 75" 75 "$code"
assert_eq "before opening a split" 1 "$(panes proj--dec)"
assert_eq "and writing nothing" no "$([ -e "$NY" ] && echo yes || echo no)"
kill "$HOLDER" 2>/dev/null; wait "$HOLDER" 2>/dev/null; HOLDER=""

# --- a split that can't open marks nothing -----------------------------------------------
mk_task proj--tiny
tmux new-session -d -s proj--tiny -x 2 -y 2 "sleep 600"
tmux set-option -t "=proj--tiny:" @task "$TASKS_DIR/proj--tiny.md" >/dev/null
R="$(tmux list-panes -t "=proj--tiny:" -F '#{pane_id}')"
out="$(TMUX_PANE="$R" wb decide-buffer "$ans" 2>&1)"; code=$?
assert_eq "a split that can't open: exit 1" 1 "$code"
assert "and says so" "couldn't open the split" "$out"
assert_eq "leaving the task not needing Jet" no "$([ -e "$NYDIR/proj--tiny" ] && echo yes || echo no)"

# --- no caller pane: the agent window, found by exact name --------------------------------
mk_task proj--win
tmux new-session -d -s proj--win -x 160 -y 40 -n nvim "sleep 600"
tmux new-window -d -t "=proj--win:" -n agent "sleep 600"
tmux set-option -w -t "=proj--win:agent" remain-on-exit on
tmux set-option -t "=proj--win:" @task "$TASKS_DIR/proj--win.md" >/dev/null
nvim_secs 2
wb decide-buffer "$ans" --task proj--win > "$FIX/out7" 2>&1 &
w7=$!
wait_until 5 test -s "$NYDIR/proj--win"
assert_eq "with an agent window, the split opens there" 2 "$(panes_in proj--win agent)"
assert_eq "and not in the session's other window" 1 "$(panes_in proj--win nvim)"
# The agent window has remain-on-exit on; a split that inherited it never
# closes, so this fails rather than hanging the run.
wait_until 8 sh -c "! kill -0 $w7 2>/dev/null" || { kill "$w7" 2>/dev/null; echo "FAIL - decide-buffer never returned"; fail=1; }
wait "$w7"; code=$?
assert_eq "it exits 0 once nvim closes" 0 "$code"
assert_eq "the split is gone, not left as a dead pane" 1 "$(panes_in proj--win agent)"
assert_eq "and the agent's own window still stays on exit" on "$(tmux show-options -w -v -t "=proj--win:agent" remain-on-exit)"

mk_task proj--noagent
tmux new-session -d -s proj--noagent -x 160 -y 40 -n main "sleep 600"
tmux new-window -d -t "=proj--noagent:" -n agent-logs "sleep 600"
tmux set-option -t "=proj--noagent:" @task "$TASKS_DIR/proj--noagent.md" >/dev/null
wb decide-buffer "$ans" --task proj--noagent > /dev/null 2>&1 &
w8=$!
wait_until 5 test -s "$NYDIR/proj--noagent"
assert_eq "with no agent window, the split opens in the current window" 2 "$(panes_in proj--noagent main)"
assert_eq "and a window whose name only starts with agent doesn't count" 1 "$(panes_in proj--noagent agent-logs)"
wait "$w8"

# --- wb help -----------------------------------------------------------------------------
help="$(wb help)"
for v in decide-path decide-buffer decide-open decide-clear; do
  assert "wb help lists $v" "^  wb $v( |\$)" "$help"
done

if [ "$fail" = 0 ]; then echo "ALL PASS"; else echo "FAILURES"; fi
exit "$fail"
