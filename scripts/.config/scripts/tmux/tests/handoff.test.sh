#!/usr/bin/env bash
# Tests for `handoff.sh` (U1) — plain-bash assertions against real throwaway
# tmux sessions, same convention as wb-resume.test.sh / wb-pause.test.sh:
# source wb.sh (safe: the BASH_SOURCE guard at its end) to compute expected
# values via wb_sanitize/wb_task_file, and exercise handoff.sh itself as a
# real subprocess (it has no such guard — it's meant to run directly).
#
# Isolation: every tmux call (this file's and handoff.sh's) goes through a
# PATH-shadowed `tmux` wrapper that runs the real binary on a private server
# (`-L handoff-test-$$ -f /dev/null`), never the live one, and $TMUX is a fake
# value so handoff.sh's in-tmux guard still passes. The wrapper also turns
# `switch-client`/`attach` into a logged no-op: tmux_focus (lib.sh) calls
# switch-client on the switch path, and the private server has no client to
# switch. `wl-copy`/`wl-paste` are stubbed the same way (see below), so the
# suite never touches the real clipboard.
# Run: bash scripts/.config/scripts/tmux/tests/handoff.test.sh
set -uo pipefail

HANDOFF="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/handoff.sh"
WB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wb.sh"
REAL_TMUX="$(command -v tmux)"
FIXTURE="$(mktemp -d -t handoff-fixture.XXXXXX)"
STUBDIR="$(mktemp -d -t handoff-stub.XXXXXX)"
SOCK="handoff-test-$$"
SOCK_FILE="${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK"   # kill-server leaves it behind
FOCUS_LOG="$FIXTURE/.focus-calls"
: > "$FOCUS_LOG"

cleanup() {
  "$REAL_TMUX" -L "$SOCK" kill-server 2>/dev/null || true
  rm -f "$SOCK_FILE"
  rm -rf "$FIXTURE" "$STUBDIR"
}
trap cleanup EXIT

# Private-server tmux wrapper — see header comment.
cat > "$STUBDIR/tmux" <<EOF
#!/usr/bin/env bash
case "\$1" in
  switch-client|attach)
    echo "\$@" >> "$FOCUS_LOG"
    exit 0
    ;;
esac
exec "$REAL_TMUX" -L "$SOCK" -f /dev/null "\$@"
EOF
chmod +x "$STUBDIR/tmux"
export PATH="$STUBDIR:$PATH"
export TMUX="fake,1,0"
unset TMUX_PANE

# wl-copy/wl-paste stubs: handoff.sh's switch path copies the pointer with
# wl-copy, and the real one can block waiting for keyboard focus a background
# run never gives it, besides overwriting the real clipboard. The stubs keep
# the "clipboard" in a file.
CLIP_FILE="$FIXTURE/.clipboard"
cat > "$STUBDIR/wl-copy" <<EOF
#!/usr/bin/env bash
cat > "$CLIP_FILE"
EOF
cat > "$STUBDIR/wl-paste" <<EOF
#!/usr/bin/env bash
cat "$CLIP_FILE"
EOF
chmod +x "$STUBDIR/wl-copy" "$STUBDIR/wl-paste"

fail=0
assert() { # <desc> <expected-regex> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected match: $2"
    echo "       got: $(printf '%s' "$3" | head -5)"
    fail=1
  fi
}

assert_eq() { # <desc> <expected-exact> <actual>
  if [ "$3" = "$2" ]; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       got:      $3"
    fail=1
  fi
}

# shellcheck disable=SC1090
source "$WB"
set +e   # wb.sh sets -e; this test intentionally captures non-zero exits
export TASKS_DIR="$FIXTURE"   # both this test's own wb_* calls and the
                               # handoff.sh subprocess (inherits via export)
                               # resolve task files against the same fixture

# run_handoff <repo> <slug> — invokes handoff.sh as a real subprocess. Combines stdout+stderr (same convention as
# wb-resume.test.sh's run_resume).
run_handoff() {
  out="$(bash "$HANDOFF" "$@" 2>&1)"
  rc=$?
}

# --- pure sanitize check: slash-containing slug -> same dashed form --------
assert_eq "wb_sanitize: feat/foo-bar -> feat-foo-bar" "feat-foo-bar" "$(wb_sanitize "feat/foo-bar")"

# --- happy path + slash edge case: live session -> switch + clipboard -----
REPO="testrepo"
SLUG="feat/foo-bar"
DISP_SLUG="$(wb_sanitize "$SLUG")"
SESSION="${REPO}--${DISP_SLUG}"
TASK_FILE="$(wb_task_file "$REPO" "$DISP_SLUG")"

mkdir -p "$(dirname "$TASK_FILE")"
printf -- '---\nstatus: doing\nrepo: %s\nbranch: %s\nworktree: .worktrees/x\ncreated: 2026-07-07\n---\n# Title\n' \
  "$REPO" "$SLUG" > "$TASK_FILE"

tmux new-session -d -s "$SESSION" 2>/dev/null

run_handoff "$REPO" "$SLUG"
assert_eq "happy path: exits 0" "0" "$rc"
if [ "$rc" -ne 0 ]; then echo "       (out: $out)"; fi

expected_pointer="Read the task file at $TASK_FILE - it carries the full context and states the first action to take."
clip="$(cat "$CLIP_FILE" 2>/dev/null)"
assert_eq "happy path: clipboard holds exact pointer string" "$expected_pointer" "$clip"

if printf '%s' "$out" | grep -q 'handoff: spawned'; then
  echo "FAIL - happy path: attempted the spawn path"
  fail=1
else
  echo "ok   - happy path: did not attempt the spawn path"
fi

assert "happy path: tmux_focus called real switch-client for the right session" \
  "switch-client -t =$SESSION" "$(cat "$FOCUS_LOG")"

# --- slug already carrying the repo prefix: same session, not a doubled one --
: > "$FOCUS_LOG"
run_handoff "$REPO" "${REPO}--${SLUG}"
assert_eq "prefixed slug: exits 0" "0" "$rc"
assert "prefixed slug: switches to the un-doubled session" \
  "switch-client -t =$SESSION\$" "$(cat "$FOCUS_LOG")"
run_handoff "$REPO" "${REPO}--"
assert_eq "prefix-only slug: exits non-zero" "1" "$rc"
assert "prefix-only slug: error message" "slug is empty" "$out"

# --- switch-path edge case: session exists but agent window isn't alive ----
# `wb_layout_session` deliberately leaves the "agent" window as an idle
# shell for a bare `wb new` (no --agent), and a prior spawn's boot-ready
# timeout leaves the session behind with nothing killing it — has-session
# alone can't distinguish either from a genuinely live agent.
REPO2B="testrepo2b"
SLUG2B="feat/idle-agent"
DISP_SLUG2B="$(wb_sanitize "$SLUG2B")"
SESSION2B="${REPO2B}--${DISP_SLUG2B}"
TASK_FILE2B="$(wb_task_file "$REPO2B" "$DISP_SLUG2B")"
mkdir -p "$(dirname "$TASK_FILE2B")"
printf -- '---\nstatus: doing\nrepo: %s\nbranch: %s\nworktree: .worktrees/x\ncreated: 2026-07-07\n---\n# Title\n' \
  "$REPO2B" "$SLUG2B" > "$TASK_FILE2B"

tmux new-session -d -s "$SESSION2B" 2>/dev/null
tmux new-window -t "=$SESSION2B" -n agent 2>/dev/null   # plain shell, no claude

run_handoff "$REPO2B" "$SLUG2B"
assert_eq "idle agent window: exits 0 (still switches)" "0" "$rc"
assert "idle agent window: warns no running claude process" \
  "no running claude process" "$out"

# --- switch-path edge case: live session, task file missing ---------------
REPO2="testrepo2"
SLUG2="feat/no-task-file"
DISP_SLUG2="$(wb_sanitize "$SLUG2")"
SESSION2="${REPO2}--${DISP_SLUG2}"
TASK_FILE2="$(wb_task_file "$REPO2" "$DISP_SLUG2")"
# deliberately do NOT create $TASK_FILE2

tmux new-session -d -s "$SESSION2" 2>/dev/null

run_handoff "$REPO2" "$SLUG2"
assert_eq "missing task file: exits 0 (does not fail)" "0" "$rc"
assert "missing task file: warns to stderr" "warning.*$TASK_FILE2.*does not exist" "$out"

expected_pointer2="Read the task file at $TASK_FILE2 - it carries the full context and states the first action to take."
clip2="$(cat "$CLIP_FILE" 2>/dev/null)"
assert_eq "missing task file: still switches and clipboards" "$expected_pointer2" "$clip2"

# --- error path: no live session -> takes the spawn branch, not switch ----
# Branch-selection only — testrepo3 has no real ~/code checkout, so `wb new`
# itself fails loudly ("not a git repo") before any tmux/poller/injection
# logic runs. Full spawn-path coverage (poller, injection shape, bootstrap-
# gap, permission handshake) lives in handoff-poller.test.sh's isolated
# fixtures, not here — a real end-to-end spawn is the plan's manual smoke
# test, not this automated suite.
REPO3="testrepo3"
SLUG3="feat/never-spawned"
run_handoff "$REPO3" "$SLUG3"
assert_eq "no live session: exits non-zero (repo3 has no real git checkout)" "1" "$rc"
assert "no live session: takes the spawn branch, not the switch path" "wb new:.*not a git repo" "$out"

# --- error path: zero positional args --------------------------------------
printf 'sentinel-before-error-test' > "$CLIP_FILE"
run_handoff
assert_eq "zero args: exits non-zero" "1" "$rc"
assert "zero args: usage message on stderr" "usage: handoff\.sh <repo> <slug>" "$out"
clip_after_zero="$(cat "$CLIP_FILE" 2>/dev/null)"
assert_eq "zero args: clipboard untouched (no session/clipboard logic attempted)" \
  "sentinel-before-error-test" "$clip_after_zero"

# --- error path: one positional arg ----------------------------------------
run_handoff "onlyrepo"
assert_eq "one arg: exits non-zero" "1" "$rc"
assert "one arg: usage message on stderr" "usage: handoff\.sh <repo> <slug>" "$out"
clip_after_one="$(cat "$CLIP_FILE" 2>/dev/null)"
assert_eq "one arg: clipboard untouched (no session/clipboard logic attempted)" \
  "sentinel-before-error-test" "$clip_after_one"

# --- error path: invalid repo/slug (path traversal / tmux-target chars) ----
run_handoff "../evil" "feat/x"
assert_eq "invalid repo (traversal): exits non-zero" "1" "$rc"
assert "invalid repo (traversal): error message" "invalid repo" "$out"

run_handoff "test:repo" "feat/x"
assert_eq "invalid repo (colon): exits non-zero" "1" "$rc"
assert "invalid repo (colon): error message" "invalid repo" "$out"

run_handoff "testrepo" "../../etc/passwd"
assert_eq "invalid slug (traversal): exits non-zero" "1" "$rc"
assert "invalid slug (traversal): error message" "invalid slug" "$out"

run_handoff "testrepo" "/absolute/slug"
assert_eq "invalid slug (leading slash): exits non-zero" "1" "$rc"
assert "invalid slug (leading slash): error message" "invalid slug" "$out"

run_handoff "testrepo" "feat/with:colon"
assert_eq "invalid slug (colon): exits non-zero" "1" "$rc"
assert "invalid slug (colon): error message" "invalid slug" "$out"

# --- error path: must run from inside a tmux client -------------------------
out_no_tmux="$(env -u TMUX bash "$HANDOFF" "testrepo" "feat/x" 2>&1)"
rc_no_tmux=$?
assert_eq "no \$TMUX: exits non-zero" "1" "$rc_no_tmux"
assert "no \$TMUX: error message" "must run from inside a tmux client" "$out_no_tmux"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
