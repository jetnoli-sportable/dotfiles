#!/usr/bin/env bash
# Tests for `wb ls --json` (cmd_ls) and `wb ls --refresh-prs`. Same harness
# convention as wb-track.test.sh: fixture HOME/TASKS_DIR, source wb.sh,
# set +e. wb-store is a stub (WB_STORE_BIN) that prints
# fixtures/wb-ls/list.json (its `track` command is the real one), which the real `wb-store --json list` printed for
# the task files mk_task writes below (tracks from fixtures/tracks, one PR
# cache entry for proj--fix-approved). The pane scan is stubbed by
# overriding wb_session_table and tmux_claude_panes; gh is a stub on PATH
# that records every call, behind the gh router (GH_TOKEN set, so the router
# passes straight through to it).
# Run: bash scripts/.config/scripts/tmux/tests/wb-ls-json.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
REAL_STORE="$WB_STORE_BIN"
FIXTURES="$SELF_DIR/tests/fixtures"

FIXTURE="$(mktemp -d -t wb-ls-json.XXXXXX)"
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
export WB_TRACKS_DIR="$FIXTURES/tracks"
export GH_TOKEN=test-token
mkdir -p "$XDG_STATE_HOME" "$HOME" "$CODE_DIR/proj" "$TASKS_DIR" "$WB_PR_CACHE_DIR"

BIN="$FIXTURE/bin"
mkdir -p "$BIN"
STORE_CALLS="$FIXTURE/store-calls"
cat >"$BIN/wb-store" <<STUB
#!/usr/bin/env bash
case " \$* " in *" track "*) exec "$REAL_STORE" "\$@" ;; esac
echo "\$*" >> "$STORE_CALLS"
cat "$FIXTURES/wb-ls/list.json"
STUB
GH_CALLS="$FIXTURE/gh-calls"; : > "$GH_CALLS"
GH_REPLIES="$FIXTURE/gh-replies"
mkdir -p "$GH_REPLIES"
cat >"$BIN/gh" <<STUB
#!/usr/bin/env bash
echo "\$*" >> "$GH_CALLS"
while [ \$# -gt 0 ]; do [ "\$1" = --head ] && b="\$2"; shift; done
[ -f "$GH_REPLIES/\$b" ] || { echo "gh: no reply" >&2; exit 1; }
cat "$GH_REPLIES/\$b"
STUB
cat >"$BIN/tmux" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
chmod +x "$BIN"/*
export PATH="$BIN:$PATH"
export WB_STORE_BIN="$BIN/wb-store"
unset TMUX

mk_task() { # <slug> <status> <extra frontmatter> — the files list.json was made from
  printf -- '---\nstatus: %s\nrepo: proj\nbranch: %s\nworktree: .worktrees/%s\ntags: []\ncreated: 2026-12-01\n%s---\n# %s\n' \
    "$2" "$1" "$1" "$3" "$1" >"$TASKS_DIR/proj--$1.md"
}
mk_task fix-none doing $'track: fix\nstage: intake\n'
mk_task fix-drafted doing $'track: fix\nstage: design-plan\nplan: docs/plans/fix.md\n'
mk_task fix-approved review $'track: fix\nstage: build\nplan: docs/plans/fix.md\nreviewed: 2026-12-18\n'
mk_task lane-none doing $'track: lane\nstage: intake\n'
mk_task lane-drafted doing $'track: lane\nstage: plan\nplan: docs/plans/lane.md\n'
mk_task lane-approved doing $'track: lane\nstage: build\nplan: docs/plans/lane.md\n'
mk_task shipped "done" $'track: fix\nstage: merge\nclosed: 2026-12-10\n'

# shellcheck disable=SC1090
source "$WB"
set +e # wb.sh sets -e; this suite intentionally captures non-zero exits

SESSIONS="" PANES=""
# shellcheck disable=SC2317 # called by wb.sh
wb_session_table() { [ -z "$SESSIONS" ] || printf '%s\n' "$SESSIONS"; }
# shellcheck disable=SC2317 # called by wb.sh
tmux_claude_panes() { [ -z "$PANES" ] || printf '%s\n' "$PANES"; }
sess() { printf '0|proj--%s|%s/proj--%s.md|proj|%s' "$1" "$TASKS_DIR" "$1" "$1"; }
pane() { printf '%s\tproj--%s:%s\t%s\tTitle\t%s' "$1" "$2" "$3" "$4" "${5:-}"; }

q() { jq -r "$1" <<<"$out"; }
task() { q ".tasks[] | select(.stem == \"proj--$1\") | $2"; }

# =============================================================================
# The store fields: passed through from wb-store, its pr_state read as pr.
# =============================================================================
out="$(cmd_ls --json)"
rc=$?
assert_eq "wb ls --json: exit 0" 0 "$rc"
assert_eq "schema_version is 1" 1 "$(q .schema_version)"
assert_eq "generated_at is a UTC timestamp" yes "$([[ "$(q .generated_at)" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$ ]] && echo yes)"
assert_eq "one wb-store call, on TASKS_DIR" "--store $TASKS_DIR --json list" "$(cat "$STORE_CALLS" 2>/dev/null)"

for t in fix lane; do
  assert_eq "$t task before its plan: plan none" none "$(task "$t-none" .plan.state)"
  assert_eq "$t task with a plan: drafted" drafted "$(task "$t-drafted" .plan.state)"
  assert_eq "$t task past its plan stage: approved" approved "$(task "$t-approved" .plan.state)"
  assert_eq "$t approved plan keeps its path" "docs/plans/$t.md" "$(task "$t-approved" .plan.path)"
done
assert_eq "reviewed: date comes through" "done 2026-12-18" "$(task fix-approved '"\(.review.state) \(.review.date)"')"
assert_eq "an unreviewed task: review none" "none null" "$(task fix-none '"\(.review.state) \(.review.date)"')"
assert_eq "the PR comes from the cache, as pr" "263 open https://example.invalid/pull/263" \
  "$(task fix-approved '"\(.pr.number) \(.pr.state) \(.pr.url)"')"
assert_eq "no pr_state field left" null "$(task fix-approved .pr_state)"
assert_eq "a missing cache entry: pr null" null "$(task fix-none .pr)"
assert_eq "nothing calls gh" 0 "$(wc -l <"$GH_CALLS" 2>/dev/null || echo 0)"
assert_eq "a coordinator tag: coordinator true" true "$(task lane-approved .coordinator)"
assert_eq "no coordinator tag: false" false "$(task fix-none .coordinator)"
assert_eq "track, stage and stage kind" "fix build auto" "$(task fix-approved '"\(.track) \(.stage) \(.stage_kind)"')"
assert_eq "no live session: session null" null "$(task fix-none .session)"

# =============================================================================
# Done tasks: only with --all.
# =============================================================================
assert_eq "a done task is left out" "" "$(task shipped .stem)"
assert_eq "six tasks without --all" 6 "$(q '.tasks | length')"
out="$(cmd_ls --json --all)"
assert_eq "--all: the done task appears" proj--shipped "$(task shipped .stem)"

# =============================================================================
# Session state (R6): each pane status, one pane per session.
# =============================================================================
SESSIONS="$(sess fix-none)
$(sess fix-drafted)
$(sess fix-approved)
$(sess lane-none)
$(sess lane-drafted)
$(sess lane-approved)"
PANES="$(pane 0 fix-none 1.0 needs-input)
$(pane 1 fix-drafted 1.0 "done")
$(pane 2 fix-approved 1.0 working)
$(pane 2 lane-none 1.0 background)
$(pane 1 lane-drafted 1.0 waiting)
$(pane 3 lane-approved 1.0 idle)"
mkdir -p "$XDG_STATE_HOME/wb/needs-you" "$XDG_STATE_HOME/wb/continue/proj--lane-drafted"
echo "decide buffer" >"$XDG_STATE_HOME/wb/needs-you/proj--fix-none"
printf 'ready\t\t\t/wb-resume\n' >"$XDG_STATE_HOME/wb/continue/proj--lane-drafted/row"
out="$(cmd_ls --json)"
assert_eq "needs-input -> needs-you" needs-you "$(task fix-none .session.state)"
assert_eq "done -> done" "done" "$(task fix-drafted .session.state)"
assert_eq "working -> busy" busy "$(task fix-approved .session.state)"
assert_eq "background -> background" background "$(task lane-none .session.state)"
assert_eq "waiting -> idle" idle "$(task lane-drafted .session.state)"
assert_eq "idle -> idle" idle "$(task lane-approved .session.state)"
assert_eq "session name and pane count" "proj--fix-approved 1" "$(task fix-approved '"\(.session.name) \(.session.panes)"')"
assert_eq "fresh hooks: hooks_stale false" false "$(task fix-approved .session.hooks_stale)"
assert_eq "a needs-you marker: waiting" "your answers" "$(task fix-none .session.waiting)"
assert_eq "a ready continue request: waiting" "your release" "$(task lane-drafted .session.waiting)"
assert_eq "nothing pending: waiting null" null "$(task fix-approved .session.waiting)"

SESSIONS="$(sess fix-approved)"
PANES="$(pane 3 fix-approved 1.0 idle)
$(pane 2 fix-approved 2.0 working)
$(pane 2 fix-approved 3.0 background stale)"
out="$(cmd_ls --json)"
assert_eq "idle + working + background -> busy" busy "$(task fix-approved .session.state)"
assert_eq "three panes" 3 "$(task fix-approved .session.panes)"
assert_eq "a stale pane: hooks_stale true" true "$(task fix-approved .session.hooks_stale)"
PANES="$(pane 2 fix-approved 1.0 working)
$(pane 1 fix-approved 2.0 "done")
$(pane 0 fix-approved 3.0 needs-input)"
out="$(cmd_ls --json)"
assert_eq "working + done + needs-input -> needs-you" needs-you "$(task fix-approved .session.state)"
assert_eq "nothing calls gh with sessions live" 0 "$(wc -l <"$GH_CALLS" 2>/dev/null || echo 0)"

# =============================================================================
# --refresh-prs (KTD2): doing, review or live tasks; fresh entries skipped;
# gh failing writes unknown.
# =============================================================================
SESSIONS="" PANES=""
rm -f "$WB_PR_CACHE_DIR"/*.json
printf '{"number":263,"url":"u","state":"open","checked_at":"2026-12-20T10:00:00Z"}' >"$WB_PR_CACHE_DIR/proj--fix-approved.json"
printf '{"number":7,"url":"https://example.invalid/pull/7","state":"open","checked_at":"2026-12-20T09:00:00Z"}' >"$WB_PR_CACHE_DIR/proj--fix-none.json"
touch -d '-10 minutes' "$WB_PR_CACHE_DIR/proj--fix-none.json"
printf '[{"number":12,"url":"https://example.invalid/pull/12","state":"OPEN","isDraft":true}]' >"$GH_REPLIES/lane-drafted"
printf '[{"number":9,"url":"https://example.invalid/pull/9","state":"MERGED","isDraft":false}]' >"$GH_REPLIES/lane-none"
printf '[]' >"$GH_REPLIES/lane-approved"
: >"$GH_CALLS"
out="$(cmd_ls --refresh-prs)"
rc=$?
assert_eq "--refresh-prs: exit 0" 0 "$rc"
assert_eq "--refresh-prs alone prints nothing" "" "$out"
assert_eq "the refresh stamp is touched" yes "$([ -f "$WB_PR_CACHE_DIR/.refresh-stamp" ] && echo yes)"
assert_eq "a fresh entry is skipped" 0 "$(grep -c -- '--head fix-approved ' "$GH_CALLS")"
assert_eq "a done task is not looked up" 0 "$(grep -c -- '--head shipped ' "$GH_CALLS")"
assert_eq "one gh call per stale doing/review task" 5 "$(wc -l <"$GH_CALLS")"
assert_eq "the call shape" "pr list --head lane-none --state all --json number,url,state,isDraft" \
  "$(grep -- '--head lane-none ' "$GH_CALLS")"
pr() { jq -r "$2" "$WB_PR_CACHE_DIR/proj--$1.json" 2>/dev/null; }
assert_eq "gh fails: state unknown, the last number kept" "unknown 7" "$(pr fix-none '"\(.state) \(.number)"')"
assert_eq "gh fails with no earlier entry: unknown, number null" "unknown null" "$(pr fix-drafted '"\(.state) \(.number)"')"
assert_eq "an open draft -> draft" "draft 12 https://example.invalid/pull/12" "$(pr lane-drafted '"\(.state) \(.number) \(.url)"')"
assert_eq "MERGED -> merged" merged "$(pr lane-none .state)"
assert_eq "no PR found: no cache entry" no "$([ -e "$WB_PR_CACHE_DIR/proj--lane-approved.json" ] && echo yes || echo no)"
assert_eq "checked_at is set" yes "$([[ "$(pr lane-none .checked_at)" =~ ^20[0-9-]{8}T ]] && echo yes)"
assert_eq "the fresh entry is untouched" 2026-12-20T10:00:00Z "$(pr fix-approved .checked_at)"

SESSIONS="$(sess shipped)"
: >"$GH_CALLS"
rm -f "$WB_PR_CACHE_DIR"/proj--{fix-none,fix-drafted,lane-none,lane-drafted}.json
cmd_ls --refresh-prs >/dev/null
assert_eq "a live done task is looked up" 1 "$(grep -c -- '--head shipped ' "$GH_CALLS")"

# =============================================================================
# KTD8: wb still reads the old single-file tracks (fixtures/tracks, copied
# from wb-store's testdata/tracks) through wb-store.
# =============================================================================
kinds() {
  local s out=""
  for s in $(wb_track_stages "$1"); do out+="$s:$(wb_track_stage_kind "$1" "$s") "; done
  printf '%s' "${out% }"
}
assert_eq "fix fixture: stages and kinds" \
  "intake:auto design-plan:auto build:auto haircut:auto review:auto draft-pr:auto merge:stop" "$(kinds fix)"
assert_eq "lane fixture: stages and kinds" \
  "intake:auto research:auto design:auto plan:auto plan-approved:stop build:auto haircut:auto review:auto fix:auto cut-stack:auto summary:auto jet-review:stop fix-rebase:auto merge:stop" \
  "$(kinds lane)"
# broken.md repeats a stage; wb-store rejects it.
assert_eq "broken fixture: the track is undefined" "fail" "$(wb_track_stage_kind broken build >/dev/null 2>&1 && echo ok || echo fail)"

exit "$fail"
