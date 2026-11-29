#!/usr/bin/env bash
# Tests for `wb followups <task>` and `wb followup-done <task> <ref> [<note>|-]`:
# listing a task's OPEN follow-ups and marking one done (open-items/ record:
# status: closed + closed: <date>, views rebuilt). Covers the ref rules
# (exact id/index, else a unique case-insensitive substring), an ambiguous ref,
# no match, an already-closed item, the note, and the counts dropping.
#
# Run in the Docker sandbox (see tests/Dockerfile):
#   docker run --rm -v "$(pwd)":/repo:ro -w /repo wb-tests \
#     bash scripts/.config/scripts/tmux/tests/wb-followup-done.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"

FIXTURE="$(mktemp -d -t wb-followup-done-fixture.XXXXXX)"
trap 'rm -rf "$FIXTURE"' EXIT

fail=0
assert() { # <desc> <expected-regex> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then echo "ok   - $1"
  else echo "FAIL - $1"; echo "       expected match: $2"; echo "       got: $(printf '%s' "$3" | head -8)"; fail=1; fi
}
assert_not() { # <desc> <regex> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then echo "FAIL - $1"; echo "       unexpected match: $2"; fail=1
  else echo "ok   - $1"; fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"
  else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}

export XDG_STATE_HOME="$FIXTURE/state"
export HOME="$FIXTURE/home"
export CODE_DIR="$FIXTURE/code"
export TASKS_DIR="$FIXTURE/tasks"
mkdir -p "$XDG_STATE_HOME" "$HOME" "$CODE_DIR" "$TASKS_DIR"
unset TMUX

# shellcheck disable=SC1090
source "$WB"
set +e

TODAY="$(date '+%Y-%m-%d')"

# --- a task with open-items records -----------------------------------------------------------------
{ printf -- '---\nstatus: doing\nrepo: proj\nbranch: b\nlayout: dossier\ntags: []\ncreated: 2026-07-01\nclosed:\n---\n# Title\n\n## Plan\n\nplan text\n'; } > "$TASKS_DIR/proj--lay.md"
printf -- '- [ ] Rotate the staging keys\n- [ ] Rewrite the retry loop\n  - with a detail\n- plain: Tidy the logs\n- [ ] Rotate the prod keys\n' | cmd_append proj--lay Follow-ups - > /dev/null 2>&1
D="$TASKS_DIR/dossiers/proj--lay"
out="$(cmd_followups proj--lay 2>&1)"; rc=$?
assert_eq "followups: exit 0" 0 "$rc"
assert_eq "followups: four open lines" 4 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
assert "followups: <id><TAB><title>" $'^[0-9]{4}-[0-9]{2}-[0-9]{2}-rewrite-the-retry-loop\tRewrite the retry loop$' "$out"
assert_eq "open count before" 4 "$(wb_followup_count)"

# ambiguous substring: two items match "keys"
out="$(cmd_followup_done proj--lay keys 2>&1)"; rc=$?
assert_eq "ambiguous ref exits 1" 1 "$rc"
assert "ambiguous ref lists the staging candidate" 'rotate-the-staging-keys' "$out"
assert "ambiguous ref lists the prod candidate" 'rotate-the-prod-keys' "$out"
assert_eq "nothing changed by the ambiguous call" 4 "$(_wb_open_items "$TASKS_DIR/proj--lay.md" | wc -l | tr -d ' ')"
out="$(cmd_followup_done proj--lay "no such thing" 2>&1)"; rc=$?
assert_eq "no match exits 1" 1 "$rc"
assert "no match says so" 'no open follow-up matches' "$out"

# a unique, case-insensitive substring of the title, with a note
out="$(cmd_followup_done proj--lay "RETRY loop" "fixed in #12" 2>&1)"; rc=$?
assert_eq "unique substring exits 0" 0 "$rc"
F="$(ls "$D"/open-items/*-rewrite-the-retry-loop.md)"
assert "status closed" '^status: closed$' "$(cat "$F")"
assert "closed: <today> in the frontmatter" "^closed: $TODAY\$" "$(sed -n '1,/^---$/p;' "$F"; sed -n '2,8p' "$F")"
assert "the note is appended as a Closed line" "^Closed $TODAY: fixed in #12\$" "$(cat "$F")"
assert "body kept" 'with a detail' "$(cat "$F")"
assert_eq "frontmatter still opens at byte 0 and has one status line" 1 "$(grep -c '^status:' "$F")"
assert_eq "open count dropped" 3 "$(wb_followup_count)"
assert_not "the closed item is no longer listed" 'retry' "$(cmd_followups proj--lay 2>&1)"

# already closed
out="$(cmd_followup_done proj--lay "retry loop" 2>&1)"; rc=$?
assert_eq "already-closed item exits 1" 1 "$rc"
assert "already-closed message" 'already done' "$out"

# exact id, no note: no Closed line
ID="$(cmd_followups proj--lay | grep 'Tidy the logs' | cut -f1)"
out="$(cmd_followup_done proj--lay "$ID" 2>&1)"; rc=$?
assert_eq "exact id exits 0" 0 "$rc"
assert_not "no note, no Closed line" '^Closed ' "$(cat "$D/open-items/$ID.md")"
assert_eq "open count after two closed" 2 "$(wb_followup_count)"
# note from stdin
echo "from stdin" | cmd_followup_done proj--lay "staging keys" - > /dev/null 2>&1
assert "note read from stdin with '-'" "^Closed $TODAY: from stdin\$" "$(cat "$D"/open-items/*staging-keys.md)"

# --- usage and dispatch --------------------------------------------------------------
out="$(bash "$WB" followup-done 2>&1)"; rc=$?
assert_eq "no argument: exit 1" 1 "$rc"
assert "no argument: usage" 'usage: wb followup-done' "$out"
assert "dispatch: wb followups runs" 'Rotate the prod keys' "$(bash "$WB" followups proj--lay 2>&1)"
assert "wb help lists followups" '^  wb followups ' "$(cmd_help)"
assert "wb help lists followup-done" '^  wb followup-done ' "$(cmd_help)"

echo
[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
