#!/usr/bin/env bash
# Tests for `wb set` (cmd_set) — set one board-metadata frontmatter field on
# a STORE-ONLY task, under the per-task lock, via the shared
# wb_set_frontmatter rewrite core also used by `wb status`. Same
# fixture/harness convention as wb-status.test.sh (fixture TASKS_DIR, source
# wb.sh, set +e to capture non-zero exits, a real throwaway tmux session for
# the live-session-refusal scenario).
# Run: bash scripts/.config/scripts/tmux/tests/wb-set.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"

# Jet's own shell: a Claude session's id would turn on its stop-stage guard.
unset CLAUDE_CODE_SESSION_ID
FIXTURE="$(mktemp -d -t wb-set-fixture.XXXXXX)"
SESSION="wb-set-test-$$"
trap 'rm -rf "$FIXTURE"; tmux kill-session -t "=$SESSION" 2>/dev/null || true' EXIT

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
assert_not() { # <desc> <regex> <actual> — passes when <regex> does NOT match
  if printf '%s' "$3" | grep -qE "$2"; then
    echo "FAIL - $1"
    echo "       unexpected match: $2"
    fail=1
  else
    echo "ok   - $1"
  fi
}
assert_eq() { # <desc> <expected> <actual>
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
mkdir -p "$XDG_STATE_HOME" "$HOME" "$CODE_DIR" "$TASKS_DIR"

# shellcheck disable=SC1091
source "$SELF_DIR/tests/as-jet.sh"
# shellcheck disable=SC2034 # read by as_jet
AS_JET_DIR="$FIXTURE"
make_fakeclaude "$FIXTURE/bin"

# shellcheck disable=SC1090
source "$WB"
set +e   # wb.sh sets -e; this suite intentionally captures non-zero exits
WB_STAGE_CHECKS=()

mk_task() { # <file> <branch> [extra frontmatter lines...]
  local f="$TASKS_DIR/$1" branch="$2"
  shift 2
  {
    printf -- '---\nstatus: doing\nrepo: proj\nbranch: %s\nworktree: .worktrees/%s\nsize:\ntags: []\ncreated: 2026-07-01\nclosed:\n' \
      "$branch" "$branch"
    local extra
    for extra in "$@"; do printf '%s\n' "$extra"; done
    printf -- '---\n# Title\n'
  } > "$f"
}

# =============================================================================
# Scenario: set priority — valid value.
# =============================================================================

mk_task "proj--set-a.md" set-a
out="$(cmd_set "set-a" priority P1 2>&1)"; rc=$?
assert_eq "priority valid: exit 0" 0 "$rc"
assert "priority valid: confirmation" "proj--set-a\.md priority '' -> 'P1'" "$out"
content="$(cat "$TASKS_DIR/proj--set-a.md")"
assert "priority valid: frontmatter updated" '^priority: P1$' "$content"
after_size="$(printf '%s\n' "$content" | grep -A1 '^size:$' | tail -1)"
assert_eq "priority valid: inserted right after size:" "priority: P1" "$after_size"
if printf '%s' "$content" | grep -q '## Handoffs'; then
  echo "FAIL - priority valid: no Handoffs entry should be appended (noise field)"; fail=1
else
  echo "ok   - priority valid: no Handoffs entry appended"
fi

# =============================================================================
# Scenario: set priority — invalid value.
# =============================================================================

mk_task "proj--set-b.md" set-b
out="$(cmd_set "set-b" priority bogus 2>&1)"; rc=$?
assert_eq "priority invalid: exit 1" 1 "$rc"
assert "priority invalid: message" "not one of P1\|P2\|P3" "$out"
content="$(cat "$TASKS_DIR/proj--set-b.md")"
if printf '%s' "$content" | grep -q '^priority:'; then
  echo "FAIL - priority invalid: no priority: line should have been written"; fail=1
else
  echo "ok   - priority invalid: file untouched"
fi

# =============================================================================
# Scenario: set value — valid + invalid.
# =============================================================================

mk_task "proj--set-c.md" set-c
out="$(cmd_set "set-c" value high 2>&1)"; rc=$?
assert_eq "value valid: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-c.md")"
assert "value valid: frontmatter updated" '^value: high$' "$content"

out="$(cmd_set "set-c" value bogus 2>&1)"; rc=$?
assert_eq "value invalid: exit 1" 1 "$rc"
assert "value invalid: message" "not one of high\|med\|low" "$out"

# =============================================================================
# Scenario: insert-when-missing — a field absent from the file entirely
# (e.g. `jira:`, which mk_task above never seeds) gets inserted, not
# refused.
# =============================================================================

mk_task "proj--set-d.md" set-d
content_before="$(cat "$TASKS_DIR/proj--set-d.md")"
if printf '%s' "$content_before" | grep -q '^jira:'; then
  echo "FAIL - insert-when-missing setup: fixture unexpectedly already has jira:"; fail=1
fi
out="$(cmd_set "set-d" jira https://example.atlassian.net/browse/ABC-1 2>&1)"; rc=$?
assert_eq "insert-when-missing: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-d.md")"
assert "insert-when-missing: jira line inserted" '^jira: https://example\.atlassian\.net/browse/ABC-1$' "$content"

# =============================================================================
# Scenario: parent must name an existing task file.
# =============================================================================

mk_task "proj--set-e.md" set-e
mk_task "proj--set-parent.md" set-parent
out="$(cmd_set "set-e" parent proj--set-parent 2>&1)"; rc=$?
assert_eq "parent exists: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-e.md")"
assert "parent exists: frontmatter updated" '^parent: proj--set-parent$' "$content"
assert_not "parent exists: no Handoffs entry appended" 'wb set \(auto\)' "$content"

out="$(cmd_set "set-e" parent proj--nonexistent 2>&1)"; rc=$?
assert_eq "parent missing: exit 1" 1 "$rc"
assert "parent missing: message" "has no matching task file" "$out"

# =============================================================================
# Scenario: free-text fields refuse values that cannot round-trip through a
# one-line frontmatter field (embedded newline; whitespace+'#' comment start).
# =============================================================================

mk_task "proj--set-nl.md" set-nl
out="$(cmd_set "set-nl" tags $'action-live\nstatus: done' 2>&1)"; rc=$?
assert_eq "tags with embedded newline: exit 1" 1 "$rc"
assert "tags with embedded newline: message" "must be a single line" "$out"
content="$(cat "$TASKS_DIR/proj--set-nl.md")"
if printf '%s' "$content" | grep -q '^status: done$'; then
  echo "FAIL - tags newline: injected status line landed"; fail=1
else
  echo "ok   - tags newline: no injected frontmatter line"
fi

mk_task "proj--set-hash.md" set-hash
out="$(cmd_set "set-hash" rung "plan #1,work" 2>&1)"; rc=$?
assert_eq "rung with whitespace-#: exit 1" 1 "$rc"
assert "rung with whitespace-#: message" "whitespace followed by '#'" "$out"
content="$(cat "$TASKS_DIR/proj--set-hash.md")"
if printf '%s' "$content" | grep -q '^rung: plan'; then
  echo "FAIL - rung hash: value should not have been written"; fail=1
else
  echo "ok   - rung hash: file untouched"
fi

# =============================================================================
# Scenario: depends_on — comma-separated list, each validated.
# =============================================================================

mk_task "proj--set-f.md" set-f
mk_task "proj--set-dep1.md" set-dep1
mk_task "proj--set-dep2.md" set-dep2
out="$(cmd_set "set-f" depends_on "proj--set-dep1,proj--set-dep2" 2>&1)"; rc=$?
assert_eq "depends_on valid list: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-f.md")"
assert "depends_on valid list: frontmatter updated" '^depends_on: proj--set-dep1,proj--set-dep2$' "$content"
assert_not "depends_on valid list: no Handoffs entry appended" 'wb set \(auto\)' "$content"

mk_task "proj--set-g.md" set-g
out="$(cmd_set "set-g" depends_on "proj--set-dep1,proj--nonexistent" 2>&1)"; rc=$?
assert_eq "depends_on invalid entry: exit 1" 1 "$rc"
assert "depends_on invalid entry: message" "has no matching task file" "$out"
content="$(cat "$TASKS_DIR/proj--set-g.md")"
if printf '%s' "$content" | grep -q '^depends_on: proj'; then
  echo "FAIL - depends_on invalid entry: no partial write should have landed"; fail=1
else
  echo "ok   - depends_on invalid entry: file untouched"
fi

# =============================================================================
# Scenario: refuses status (points at wb status/wb done) and other
# tooling-owned/unknown fields.
# =============================================================================

mk_task "proj--set-h.md" set-h
out="$(cmd_set "set-h" status doing 2>&1)"; rc=$?
assert_eq "refuses status: exit 1" 1 "$rc"
assert "refuses status: points at wb status/wb done" 'wb status.*wb done' "$out"

out="$(cmd_set "set-h" created 2026-01-01 2>&1)"; rc=$?
assert_eq "refuses created: exit 1" 1 "$rc"
assert "refuses created: message" "not settable via" "$out"

out="$(cmd_set "set-h" bogus-field foo 2>&1)"; rc=$?
assert_eq "refuses unknown field: exit 1" 1 "$rc"
assert "refuses unknown field: message" "unknown field" "$out"

out="$(cmd_set "set-h" worktree .worktrees/x 2>&1)"; rc=$?
assert_eq "refuses worktree: exit 1" 1 "$rc"
assert "refuses worktree: message" "not settable via" "$out"

out="$(cmd_set "set-h" worktrees other/.worktrees/x 2>&1)"; rc=$?
assert_eq "refuses worktrees: exit 1" 1 "$rc"
assert "refuses worktrees: message" "'worktrees' is not settable via.*tooling-owned" "$out"

# =============================================================================
# Scenario: branch is settable (a seeded slash name `wb new` adopts as the git
# branch), validated as a real branch name.
# =============================================================================

mk_task "proj--set-br.md" set-br
out="$(cmd_set "set-br" branch feat/set-br 2>&1)"; rc=$?
assert_eq "branch valid: exit 0" 0 "$rc"
assert "branch valid: confirmation" "proj--set-br\.md branch 'set-br' -> 'feat/set-br'" "$out"
assert_eq "branch valid: frontmatter updated" "feat/set-br" "$(wb_get_frontmatter "$TASKS_DIR/proj--set-br.md" branch)"
assert_not "branch valid: no Handoffs entry appended" 'wb set \(auto\)' "$(cat "$TASKS_DIR/proj--set-br.md")"

for bad in 'has space' 'a..b' '-lead' 'trail/' 'x.lock' '@{-1}' 'we?ird'; do
  out="$(cmd_set "set-br" branch "$bad" 2>&1)"; rc=$?
  assert_eq "branch invalid '$bad': exit 1" 1 "$rc"
  assert "branch invalid '$bad': message" "not a valid git branch name" "$out"
done
assert_eq "branch invalid: file untouched" "feat/set-br" "$(wb_get_frontmatter "$TASKS_DIR/proj--set-br.md" branch)"

out="$(cmd_set "set-br" branch --unset 2>&1)"; rc=$?
assert_eq "branch --unset: exit 0" 0 "$rc"
assert_eq "branch --unset: cleared" "" "$(wb_get_frontmatter "$TASKS_DIR/proj--set-br.md" branch)"

# =============================================================================
# Scenario: branch on a task whose worktree dir already exists — only the
# branch actually checked out there is accepted (the repair case: field says
# feat/x, worktree is on feat-x); anything else is refused naming it.
# =============================================================================

git init -q -b development "$CODE_DIR/proj"
git -c user.email=t@t -c user.name=t -C "$CODE_DIR/proj" commit -q --allow-empty -m init
git -C "$CODE_DIR/proj" worktree add -q -b feat-x "$CODE_DIR/proj/.worktrees/set-wt"
mk_task "proj--set-wt.md" set-wt
wb_set_frontmatter "$TASKS_DIR/proj--set-wt.md" branch feat/x

out="$(cmd_set "set-wt" branch feat/y 2>&1)"; rc=$?
assert_eq "branch w/ worktree, mismatch: exit 1" 1 "$rc"
assert "branch w/ worktree, mismatch: names the checked-out branch" "checked out on 'feat-x'" "$out"
assert_eq "branch w/ worktree, mismatch: file untouched" "feat/x" "$(wb_get_frontmatter "$TASKS_DIR/proj--set-wt.md" branch)"

out="$(cmd_set "set-wt" branch --unset 2>&1)"; rc=$?
assert_eq "branch w/ worktree, --unset: exit 1" 1 "$rc"
assert_eq "branch w/ worktree, --unset: file untouched" "feat/x" "$(wb_get_frontmatter "$TASKS_DIR/proj--set-wt.md" branch)"

out="$(cmd_set "set-wt" branch feat-x 2>&1)"; rc=$?
assert_eq "branch w/ worktree, match: exit 0" 0 "$rc"
assert_eq "branch w/ worktree, match: frontmatter updated" "feat-x" "$(wb_get_frontmatter "$TASKS_DIR/proj--set-wt.md" branch)"

# no-op re-assert of the current branch: succeeds even though the worktree is
# on another branch (field feat/x, worktree on feat-x) — nothing changes, so no
# guard, no Handoffs entry.
wb_set_frontmatter "$TASKS_DIR/proj--set-wt.md" branch feat/x
h_before="$(/usr/bin/grep -c 'via `wb set`' "$TASKS_DIR/proj--set-wt.md" || true)"
out="$(cmd_set "set-wt" branch feat/x 2>&1)"; rc=$?
assert_eq "branch w/ worktree, no-op (same value): exit 0" 0 "$rc"
assert "branch w/ worktree, no-op: message says already" "already 'feat/x'" "$out"
assert_eq "branch w/ worktree, no-op: no Handoffs entry added" "$h_before" "$(/usr/bin/grep -c 'via `wb set`' "$TASKS_DIR/proj--set-wt.md" || true)"
assert_eq "branch w/ worktree, no-op: field unchanged" "feat/x" "$(wb_get_frontmatter "$TASKS_DIR/proj--set-wt.md" branch)"

# =============================================================================
# Scenario: no-op when unchanged.
# =============================================================================

mk_task "proj--set-i.md" set-i "priority: P2"
before_mtime="$(stat -c %Y "$TASKS_DIR/proj--set-i.md" 2>/dev/null || stat -f %m "$TASKS_DIR/proj--set-i.md")"
sleep 1
out="$(cmd_set "set-i" priority P2 2>&1)"; rc=$?
assert_eq "no-op: exit 0" 0 "$rc"
assert "no-op: message says already" "already 'P2'" "$out"
after_mtime="$(stat -c %Y "$TASKS_DIR/proj--set-i.md" 2>/dev/null || stat -f %m "$TASKS_DIR/proj--set-i.md")"
assert_eq "no-op: file not rewritten (mtime unchanged)" "$before_mtime" "$after_mtime"

# =============================================================================
# Scenario: no field appends a Handoffs entry — spot-check size, tags and
# jira (priority is covered above).
# =============================================================================

mk_task "proj--set-j.md" set-j
out="$(cmd_set "set-j" size M 2>&1)"; rc=$?
assert_eq "size noise: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-j.md")"
if printf '%s' "$content" | grep -q '## Handoffs'; then
  echo "FAIL - size noise: no Handoffs entry should be appended"; fail=1
else
  echo "ok   - size noise: no Handoffs entry appended"
fi

out="$(cmd_set "set-j" tags "foo,bar" 2>&1)"; rc=$?
assert_eq "tags noise: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-j.md")"
if printf '%s' "$content" | grep -q '## Handoffs'; then
  echo "FAIL - tags noise: no Handoffs entry should be appended"; fail=1
else
  echo "ok   - tags noise: no Handoffs entry appended"
fi

out="$(cmd_set "set-j" jira "https://example.atlassian.net/browse/ABC-2" 2>&1)"; rc=$?
assert_eq "jira structural: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-j.md")"
assert_not "jira: no Handoffs entry appended" 'wb set \(auto\)' "$content"

# =============================================================================
# Scenario: R26 canonical `tags:` — list form, idempotent across input
# shapes, additive (merges rather than clobbers, no duplicates), and the
# migration path (re-running against a bare-scalar file normalizes it).
# =============================================================================

# Idempotent across input shapes: comma, comma-space, and already-bracketed
# all produce the identical canonical `[a, b]` result on a fresh field.
mk_task "proj--tags-shape-a.md" tags-shape-a
cmd_set "tags-shape-a" tags "a,b" >/dev/null 2>&1
assert_eq "tags shape 'a,b': canonical list form" "[a, b]" \
  "$(wb_get_frontmatter "$TASKS_DIR/proj--tags-shape-a.md" tags)"

mk_task "proj--tags-shape-b.md" tags-shape-b
cmd_set "tags-shape-b" tags "a, b" >/dev/null 2>&1
assert_eq "tags shape 'a, b': canonical list form" "[a, b]" \
  "$(wb_get_frontmatter "$TASKS_DIR/proj--tags-shape-b.md" tags)"

mk_task "proj--tags-shape-c.md" tags-shape-c
cmd_set "tags-shape-c" tags "[a, b]" >/dev/null 2>&1
assert_eq "tags shape '[a, b]': canonical list form" "[a, b]" \
  "$(wb_get_frontmatter "$TASKS_DIR/proj--tags-shape-c.md" tags)"

# Additive: setting tags on a file that already has a list merges rather
# than clobbers, and does not duplicate an existing tag.
mk_task "proj--tags-merge.md" tags-merge
cmd_set "tags-merge" tags "a,b" >/dev/null 2>&1
cmd_set "tags-merge" tags "b,c" >/dev/null 2>&1
assert_eq "tags merge: union, no duplicate, existing order preserved" "[a, b, c]" \
  "$(wb_get_frontmatter "$TASKS_DIR/proj--tags-merge.md" tags)"

# --unset still clears the field outright (regression on the just-shipped
# behaviour — merge must never apply on the clearing path).
mk_task "proj--tags-unset.md" tags-unset
cmd_set "tags-unset" tags "a,b" >/dev/null 2>&1
out="$(cmd_set "tags-unset" tags --unset 2>&1)"; rc=$?
assert_eq "tags --unset: exit 0" 0 "$rc"
assert_eq "tags --unset: field cleared, not merged" "" \
  "$(wb_get_frontmatter "$TASKS_DIR/proj--tags-unset.md" tags)"

# A tag value containing whitespace-then-'#' is still refused by the shared
# frontmatter validator (same guard as every other field).
mk_task "proj--tags-hash.md" tags-hash
out="$(cmd_set "tags-hash" tags "plan #1,work" 2>&1)"; rc=$?
assert_eq "tags whitespace-#: exit 1" 1 "$rc"
assert "tags whitespace-#: message" "whitespace followed by '#'" "$out"

# Migration path: re-running `wb set tags` against a pre-existing
# bare-scalar `tags: action-live` file with the SAME value normalizes it
# into canonical list form.
mk_task "proj--tags-migrate.md" tags-migrate
sed -i 's/^tags: \[\]$/tags: action-live/' "$TASKS_DIR/proj--tags-migrate.md"
cmd_set "tags-migrate" tags "action-live" >/dev/null 2>&1
assert_eq "tags migration: bare scalar normalized to list form" "[action-live]" \
  "$(wb_get_frontmatter "$TASKS_DIR/proj--tags-migrate.md" tags)"

# jira must start with https://
out="$(cmd_set "set-j" jira "http://example.com" 2>&1)"; rc=$?
assert_eq "jira invalid scheme: exit 1" 1 "$rc"
assert "jira invalid scheme: message" "must start with https://" "$out"

# =============================================================================
# Scenario: pr — optional list of full GitHub PR URLs (comma-separated, in the
# order they were opened). Missing key lands right after jira:; entries are
# trimmed and re-joined with ", "; anything that isn't a PR URL is refused
# before any write.
# =============================================================================

PR1="https://github.com/jetnoli-sportable/dotfiles/pull/95"
PR2="https://github.com/acme/be--api/pull/1234"

mk_template_task_pr() { # <file> <branch> — TEMPLATE.md-shaped, no pr: line, priority already set
  printf -- '---\nstatus: planned\npath:\nrepo: proj\nbranch: %s\nworktree:\nparent:\ndepends_on:\nsize:\npriority: P1\nvalue:\ntags: []\njira:\ncreated: 2026-07-01\nclosed:\nreviewed:\nclaude_sessions:\n---\n# Title\n' \
    "$2" > "$TASKS_DIR/$1"
}

mk_template_task_pr "proj--pr-a.md" pr-a
out="$(cmd_set "pr-a" pr "$PR1" 2>&1)"; rc=$?
assert_eq "pr single: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--pr-a.md")"
assert_eq "pr single: value stored" "$PR1" "$(wb_get_frontmatter "$TASKS_DIR/proj--pr-a.md" pr)"
assert_eq "pr single: inserted right after jira:" "pr: $PR1" "$(printf '%s\n' "$content" | grep -A1 '^jira:' | tail -1)"
assert_eq "pr single: priority: untouched (no pr/priority prefix clash)" "P1" "$(wb_get_frontmatter "$TASKS_DIR/proj--pr-a.md" priority)"
assert_eq "pr single: exactly one pr: line" "1" "$(printf '%s\n' "$content" | grep -c '^pr:')"

out="$(cmd_set "pr-a" pr " $PR1 ,$PR2" 2>&1)"; rc=$?
assert_eq "pr list: exit 0" 0 "$rc"
assert_eq "pr list: entries trimmed, joined with ', '" "$PR1, $PR2" "$(wb_get_frontmatter "$TASKS_DIR/proj--pr-a.md" pr)"

out="$(cmd_set "pr-a" pr "$PR1,$PR2" 2>&1)"; rc=$?
assert_eq "pr list same value: exit 0" 0 "$rc"
assert "pr list same value: no-op" "pr already" "$out"

for bad in "http://github.com/o/r/pull/1" "https://github.com/o/r/issues/1" \
           "https://gitlab.com/o/r/pull/1" "https://github.com/o/r/pull/1/files" \
           "github.com/o/r/pull/1" "$PR1," "$PR1,,$PR2"; do
  before="$(cat "$TASKS_DIR/proj--pr-a.md")"
  out="$(cmd_set "pr-a" pr "$bad" 2>&1)"; rc=$?
  assert_eq "pr invalid '$bad': exit 1" 1 "$rc"
  assert "pr invalid '$bad': message" "is not a full GitHub PR URL" "$out"
  assert_eq "pr invalid '$bad': file untouched" "$before" "$(cat "$TASKS_DIR/proj--pr-a.md")"
done

before="$(cat "$TASKS_DIR/proj--pr-a.md")"
out="$(cmd_set "pr-a" pr "$PR1"$'\n'"$PR2" 2>&1)"; rc=$?
assert_eq "pr embedded newline: exit 1" 1 "$rc"
assert "pr embedded newline: message" "single line" "$out"
assert_eq "pr embedded newline: file untouched" "$before" "$(cat "$TASKS_DIR/proj--pr-a.md")"

# --unset on a file with no pr: key backfills it empty right after jira:;
# with no jira: either, a set lands before the closing ---.
mk_template_task_pr "proj--pr-b.md" pr-b
out="$(cmd_set "pr-b" pr --unset 2>&1)"; rc=$?
assert_eq "pr backfill: exit 0" 0 "$rc"
assert_eq "pr backfill: empty key right after jira:" "pr: " \
  "$(grep -A1 '^jira:' "$TASKS_DIR/proj--pr-b.md" | tail -1)"
mk_task "proj--pr-c.md" pr-c
out="$(cmd_set "pr-c" pr "$PR1" 2>&1)"; rc=$?
assert_eq "pr no jira: exit 0" 0 "$rc"
assert_eq "pr no jira: inserted before closing ---" "pr: $PR1" \
  "$(awk '/^---$/{n++; if(n==2){print prev; exit}} {prev=$0}' "$TASKS_DIR/proj--pr-c.md")"

out="$(cmd_set "pr-a" pr --unset 2>&1)"; rc=$?
assert_eq "pr unset: exit 0" 0 "$rc"
assert "pr unset: confirmation" "pr '.*' -> \(cleared\)" "$out"
assert_eq "pr unset: cleared" "" "$(wb_get_frontmatter "$TASKS_DIR/proj--pr-a.md" pr)"
assert_eq "pr unset: key kept" "1" "$(grep -c '^pr:' "$TASKS_DIR/proj--pr-a.md")"

# =============================================================================
# Scenario: wb_set_frontmatter / cmd_set dedupe regression — a
# TEMPLATE.md-shaped file already ships an empty `priority:`/`value:` line
# right after `size:`. The `after_key=size` insertion path must not fire
# just because it walks past `size:` before reaching that existing (empty,
# further-down-in-source-order-wise-adjacent) line — it must REPLACE the
# existing line, never insert a second one.
# =============================================================================

mk_template_task() { # <file> <branch> — TEMPLATE.md's own frontmatter field
  # order, with priority:/value: already present (empty) right after size:,
  # same shape as a freshly `wb new`-created task file.
  local f="$TASKS_DIR/$1" branch="$2"
  printf -- '---\nstatus: doing\npath:\nrepo: proj\nbranch: %s\nworktree: .worktrees/%s\nparent:\ndepends_on:\nsize:\npriority:\nvalue:\ntags: []\njira:\ncreated: 2026-07-01\nclosed:\nreviewed:\nclaude_sessions:\n---\n# Title\n' \
    "$branch" "$branch" > "$f"
}

# (a) set on a template that already has the empty key -> exactly one
# priority: line afterward, holding the new value.
mk_template_task "proj--set-tmpl.md" set-tmpl
out="$(cmd_set "set-tmpl" priority P3 2>&1)"; rc=$?
assert_eq "template dedupe: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-tmpl.md")"
count="$(printf '%s\n' "$content" | grep -c '^priority:')"
assert_eq "template dedupe: exactly one priority: line" "1" "$count"
assert "template dedupe: it holds the new value" '^priority: P3$' "$content"

# (b) a file with a pre-existing duplicate -> after set, exactly one line
# with the new value.
{
  printf -- '---\nstatus: doing\nrepo: proj\nbranch: set-dup\nworktree: .worktrees/set-dup\n'
  printf -- 'size:\npriority: P1\npriority:\nvalue:\ntags: []\ncreated: 2026-07-01\nclosed:\n'
  printf -- '---\n# Title\n'
} > "$TASKS_DIR/proj--set-dup.md"
out="$(cmd_set "set-dup" priority P2 2>&1)"; rc=$?
assert_eq "pre-existing duplicate: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--set-dup.md")"
count="$(printf '%s\n' "$content" | grep -c '^priority:')"
assert_eq "pre-existing duplicate: exactly one priority: line" "1" "$count"
assert "pre-existing duplicate: it holds the new value" '^priority: P2$' "$content"

# (c) re-running set with the SAME value on a duplicated file repairs it —
# must not be treated as a no-op even though the first occurrence already
# matches.
{
  printf -- '---\nstatus: doing\nrepo: proj\nbranch: set-dup2\nworktree: .worktrees/set-dup2\n'
  printf -- 'size:\npriority: P1\npriority:\nvalue:\ntags: []\ncreated: 2026-07-01\nclosed:\n'
  printf -- '---\n# Title\n'
} > "$TASKS_DIR/proj--set-dup2.md"
out="$(cmd_set "set-dup2" priority P1 2>&1)"; rc=$?
assert_eq "same-value repair: exit 0" 0 "$rc"
if printf '%s' "$out" | grep -q 'already'; then
  echo "FAIL - same-value repair: must not short-circuit as a no-op"; fail=1
else
  echo "ok   - same-value repair: did not short-circuit as a no-op"
fi
content="$(cat "$TASKS_DIR/proj--set-dup2.md")"
count="$(printf '%s\n' "$content" | grep -c '^priority:')"
assert_eq "same-value repair: exactly one priority: line" "1" "$count"
assert "same-value repair: it holds the value" '^priority: P1$' "$content"

# =============================================================================
# Scenario: --unset clears a structural field. This is the case the flag was
# added for: parent's validation requires the value to name an existing task
# file, so before --unset there was no way to UN-parent a task through the
# locked path at all (hit 2026-09-15 retiring a date-named skills umbrella).
# =============================================================================

mk_task "proj--unset-parent.md" unset-parent
mk_task "proj--unset-mum.md" unset-mum
cmd_set "unset-parent" parent "proj--unset-mum" >/dev/null 2>&1
out="$(cmd_set "unset-parent" parent --unset 2>&1)"; rc=$?
assert_eq "--unset parent: exit 0" 0 "$rc"
assert "--unset parent: confirmation says cleared" "parent 'proj--unset-mum' -> \\(cleared\\)" "$out"
content="$(cat "$TASKS_DIR/proj--unset-parent.md")"
assert "--unset parent: frontmatter value is empty" '^parent:[[:space:]]*$' "$content"
assert_not "--unset parent: no Handoffs entry appended" 'wb set \(auto\)' "$content"

# =============================================================================
# Scenario: --unset on priority writes no Handoffs entry either.
# =============================================================================

mk_task "proj--unset-prio.md" unset-prio
cmd_set "unset-prio" priority P1 >/dev/null 2>&1
out="$(cmd_set "unset-prio" priority --unset 2>&1)"; rc=$?
assert_eq "--unset priority: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--unset-prio.md")"
assert "--unset priority: frontmatter value is empty" '^priority:[[:space:]]*$' "$content"
if printf '%s' "$content" | grep -q '## Handoffs'; then
  echo "FAIL - --unset priority: no Handoffs entry should be appended (noise field)"; fail=1
else
  echo "ok   - --unset priority: no Handoffs entry appended"
fi

# =============================================================================
# Scenario: --unset on an already-empty field is a no-op, and says so.
# =============================================================================

mk_task "proj--unset-noop.md" unset-noop "parent:"
before="$(cat "$TASKS_DIR/proj--unset-noop.md")"
out="$(cmd_set "unset-noop" parent --unset 2>&1)"; rc=$?
assert_eq "--unset no-op: exit 0" 0 "$rc"
assert "--unset no-op: says already empty" "parent already empty" "$out"
assert_eq "--unset no-op: file untouched" "$before" "$(cat "$TASKS_DIR/proj--unset-noop.md")"

# =============================================================================
# Scenario: --unset on a field whose key is MISSING entirely materialises it
# as an empty line (the schema-backfill path: every optional key present,
# value blank).
# =============================================================================

mk_task "proj--unset-missing.md" unset-missing
out="$(cmd_set "unset-missing" depends_on --unset 2>&1)"; rc=$?
assert_eq "--unset missing key: exit 0" 0 "$rc"
assert "--unset missing key: says key added" "depends_on: key added \\(empty\\)" "$out"
content="$(cat "$TASKS_DIR/proj--unset-missing.md")"
assert "--unset missing key: empty key line inserted" '^depends_on:[[:space:]]*$' "$content"
assert_eq "--unset missing key: exactly one key line" 1 \
  "$(grep -c '^depends_on:' "$TASKS_DIR/proj--unset-missing.md")"
if printf '%s' "$content" | grep -q 'wb set (auto)'; then
  echo "FAIL - --unset missing key: no Handoffs entry should be appended (value unchanged)"; fail=1
else
  echo "ok   - --unset missing key: no Handoffs entry appended"
fi
out="$(cmd_set "unset-missing" depends_on --unset 2>&1)"
assert "--unset missing key: second run is the plain no-op" "depends_on already empty" "$out"

# =============================================================================
# Scenario: size accepts XS; the enum stays strict uppercase and the error
# lists every legal value.
# =============================================================================

mk_task "proj--size-xs.md" size-xs
out="$(cmd_set "size-xs" size XS 2>&1)"; rc=$?
assert_eq "size XS: exit 0" 0 "$rc"
assert "size XS: frontmatter written" '^size: XS$' "$(cat "$TASKS_DIR/proj--size-xs.md")"
out="$(cmd_set "size-xs" size xs 2>&1)"; rc=$?
assert_eq "size xs (lowercase): exit 1" 1 "$rc"
assert "size xs (lowercase): error lists the enum" "size 'xs' is not one of XS\\|S\\|M\\|L\\|XL" "$out"

# =============================================================================
# Scenario: an empty value behaves exactly like --unset (so a caller passing
# "" doesn't hit the enum/existence validation either).
# =============================================================================

mk_task "proj--unset-empty.md" unset-empty
cmd_set "unset-empty" size L >/dev/null 2>&1
out="$(cmd_set "unset-empty" size "" 2>&1)"; rc=$?
assert_eq "empty value: exit 0" 0 "$rc"
content="$(cat "$TASKS_DIR/proj--unset-empty.md")"
assert "empty value: frontmatter cleared" '^size:[[:space:]]*$' "$content"

# =============================================================================
# Scenario: rung — free text naming a rung heading of the parent's ladder.md;
# inserted when missing, single-line checked, cleared by --unset.
# =============================================================================

mk_task "proj--set-rung.md" set-rung
out="$(cmd_set "set-rung" rung "Go reader" 2>&1)"; rc=$?
assert_eq "rung valid: exit 0" 0 "$rc"
assert "rung valid: frontmatter updated" '^rung: Go reader$' "$(cat "$TASKS_DIR/proj--set-rung.md")"
out="$(cmd_set "set-rung" rung $'Go reader\nstatus: done' 2>&1)"; rc=$?
assert_eq "rung with embedded newline: exit 1" 1 "$rc"
assert "rung with embedded newline: message" "must be a single line" "$out"
assert_not "rung with embedded newline: status untouched" '^status: done$' "$(cat "$TASKS_DIR/proj--set-rung.md")"
out="$(cmd_set "set-rung" rung --unset 2>&1)"; rc=$?
assert_eq "rung --unset: exit 0" 0 "$rc"
assert "rung --unset: cleared" '^rung:[[:space:]]*$' "$(cat "$TASKS_DIR/proj--set-rung.md")"

# =============================================================================
# Scenario: managed_by — what needs no wb-store. Moving a lane, a live one and
# a loop are in wb-managed-by.test.sh.
# =============================================================================

mk_task "proj--set-mgr.md" set-mgr "managed_by: proj--set-rung"
out="$(cmd_set "set-mgr" managed_by proj--set-mgr 2>&1)"; rc=$?
assert_eq "managed_by itself: exit 1" 1 "$rc"
assert "managed_by itself: message" "cannot be the task itself" "$out"
out="$(cmd_set "set-mgr" managed_by proj--does-not-exist 2>&1)"; rc=$?
assert_eq "managed_by missing task: exit 1" 1 "$rc"
assert "managed_by missing task: message" "has no matching task file" "$out"
assert "managed_by refusals: file untouched" '^managed_by: proj--set-rung$' "$(cat "$TASKS_DIR/proj--set-mgr.md")"
out="$(WB_STORE_BIN="$FIXTURE/no-store" cmd_set "set-mgr" managed_by --unset 2>&1)"; rc=$?
assert_eq "managed_by --unset with no wb-store: exit 0" 0 "$rc"
assert "managed_by --unset: cleared" '^managed_by:[[:space:]]*$' "$(cat "$TASKS_DIR/proj--set-mgr.md")"

# =============================================================================
# Scenario: REGRESSION — --unset must not weaken validation of real values.
# =============================================================================

mk_task "proj--unset-guard.md" unset-guard
out="$(cmd_set "unset-guard" parent "proj--does-not-exist" 2>&1)"; rc=$?
assert_eq "real value still validated: exit 1" 1 "$rc"
assert "real value still validated: message" "has no matching task file" "$out"
out="$(cmd_set "unset-guard" priority bogus 2>&1)"; rc=$?
assert_eq "real enum still validated: exit 1" 1 "$rc"
out="$(cmd_set "unset-guard" bogusfield --unset 2>&1)"; rc=$?
assert_eq "--unset on unknown field still refused: exit 1" 1 "$rc"
assert "--unset on unknown field: message" "unknown field" "$out"

# =============================================================================
# Scenario: refuses when a LIVE tmux session's @task points at the resolved
# file. Skipped if this harness has no usable tmux server.
# =============================================================================

if tmux new-session -d -s "$SESSION" 2>/dev/null; then
  mk_task "proj--set-live.md" set-live
  LIVE_FILE="$TASKS_DIR/proj--set-live.md"
  tmux set-option -t "=$SESSION:" @task "$LIVE_FILE" >/dev/null

  out="$(cmd_set "set-live" priority P1 2>&1)"; rc=$?
  assert_eq "live session refusal: exit 1" 1 "$rc"
  assert "live session refusal: names the live session" "has a live session $SESSION" "$out"
  content="$(cat "$LIVE_FILE")"
  if printf '%s' "$content" | grep -q '^priority: P1'; then
    echo "FAIL - live session refusal: priority should not have been written"; fail=1
  else
    echo "ok   - live session refusal: file untouched"
  fi

  # rung: is the one field allowed on a live task: the coordinator places a
  # child on the ladder while the child's session is mid-work.
  out="$(cmd_set "set-live" rung "wb done rework" 2>&1)"; rc=$?
  assert_eq "live session, rung: exit 0" 0 "$rc"
  assert "live session, rung: frontmatter updated" '^rung: wb done rework$' "$(cat "$LIVE_FILE")"
  assert_not "live session, rung: no refusal message" 'has a live session' "$out"

  # The task's own session may set its fields: the caller's tmux session
  # (read through TMUX/TMUX_PANE) is the one whose @task names the file.
  own_tmux="$(tmux display-message -p -t "=$SESSION:" '#{socket_path},#{pid},0')"
  own_pane="$(tmux display-message -p -t "=$SESSION:" '#{pane_id}')"
  out="$(TMUX="$own_tmux" TMUX_PANE="$own_pane" cmd_set "set-live" priority P1 2>&1)"; rc=$?
  assert_eq "own session: exit 0" 0 "$rc"
  assert "own session: frontmatter updated" '^priority: P1$' "$(cat "$LIVE_FILE")"
  assert_not "own session: no refusal message" 'has a live session' "$out"

  tmux kill-session -t "=$SESSION" 2>/dev/null
else
  echo "skip - live session refusal: no usable tmux server in this harness"
fi


for t in lane:none fix:default; do
  track_def "$FIXTURE" "${t%%:*}" "${t##*:}" 'plan-approved stop' 'build auto /ce-work, /track' 'jet-review stop' 'merge stop'
done
export WB_TRACKS_DIR="$FIXTURE/tracks"
RUN_DIR="$XDG_STATE_HOME/wb/continue/run"

mk_marker() { mkdir -p "$RUN_DIR"; printf 'sess1\n' > "$RUN_DIR/$1"; }

mk_task "proj--set-tr.md" set-tr
out="$(cmd_set "set-tr" track lane 2>&1)"; rc=$?
assert_eq "track lane: exit 0" 0 "$rc"
assert "track lane: frontmatter written" '^track: lane$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
assert "track lane: a task with no stage starts at the track's first" '^stage: plan-approved$' "$(cat "$TASKS_DIR/proj--set-tr.md")"

out="$(cmd_set "set-tr" track nosuch 2>&1)"; rc=$?
assert_eq "track nosuch: exit 1" 1 "$rc"
assert "track nosuch: names the unknown track" "nosuch" "$out"
assert "track nosuch: names the known tracks" "lane" "$out"
assert "track nosuch: names fix too" "fix" "$out"
assert "track nosuch: field untouched" '^track: lane$' "$(cat "$TASKS_DIR/proj--set-tr.md")"

mk_task "proj--set-blank.md" set-blank "track: lane" "stage:"
out="$(as_jet cmd_set "set-blank" stage build 2>&1)"; rc=$?
assert_eq "blank -> build (over plan-approved): refused, a blank stage is before the first" 1 "$rc"
assert "  names plan-approved" "skips the stopping stage 'plan-approved'" "$out"
out="$(as_jet cmd_set "set-tr" stage build 2>&1)"; rc=$?
assert_eq "stage build on lane task: exit 0" 0 "$rc"
assert "stage build: frontmatter written" '^stage: build$' "$(cat "$TASKS_DIR/proj--set-tr.md")"

out="$(as_jet cmd_set "set-tr" stage nosuch 2>&1)"; rc=$?
assert_eq "stage nosuch: exit 1" 1 "$rc"
assert "stage nosuch: message names the stage and the track" "nosuch.*lane" "$out"
assert "stage nosuch: stage untouched" '^stage: build$' "$(cat "$TASKS_DIR/proj--set-tr.md")"

mk_task "proj--set-notrack.md" set-notrack
out="$(cmd_set "set-notrack" stage build 2>&1)"; rc=$?
assert_eq "stage on a task with no track: exit 1" 1 "$rc"
assert "stage on a task with no track: message" "no track" "$out"
assert_not "stage on a task with no track: nothing written" '^stage:' "$(cat "$TASKS_DIR/proj--set-notrack.md")"

(cmd_set "set-tr" stage plan-approved) >/dev/null 2>&1
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set "set-tr" track fix 2>&1)"; rc=$?
assert_eq "session: a track switch at a stop stage is refused" 1 "$rc"
assert "  naming the stop" "stopping stage 'plan-approved'" "$out"
assert "  track stays lane" '^track: lane$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set "set-tr" stage --unset 2>&1)"; rc=$?
assert_eq "session: stage --unset on a track is refused" 1 "$rc"
assert "  naming the way off the track" "track 'lane'.*track --unset" "$out"
assert "  stage stays plan-approved" '^stage: plan-approved$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
out="$(as_jet cmd_set "set-tr" stage "" 2>&1)"; rc=$?
assert_eq "  from Jet's shell too" "1 plan-approved" "$rc $(wb_get_frontmatter "$TASKS_DIR/proj--set-tr.md" stage)"
out="$(cmd_set "set-notrack" stage --unset 2>&1)"; rc=$?
assert_eq "stage --unset with no track: exit 0" 0 "$rc"
mk_marker proj--set-tr
out="$(as_jet cmd_set "set-tr" track fix 2>&1)"; rc=$?
assert_eq "track change: exit 0" 0 "$rc"
assert "track change: track written" '^track: fix$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
assert "track change: the stage the new track also has is kept" '^stage: plan-approved$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
[ ! -e "$RUN_DIR/proj--set-tr" ] && echo "ok   - track change: run marker removed" \
  || { echo "FAIL - track change: run marker still present"; fail=1; }

(as_jet cmd_set "set-tr" stage build) >/dev/null 2>&1
mk_marker proj--set-tr
(cmd_set "set-tr" track fix) >/dev/null 2>&1
assert "same track again: stage kept" '^stage: build$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
[ ! -e "$RUN_DIR/proj--set-tr" ] && echo "ok   - same track again: run marker removed" \
  || { echo "FAIL - same track again: run marker still present"; fail=1; }

(as_jet cmd_set "set-tr" stage build) >/dev/null 2>&1
mk_marker proj--set-tr
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set "set-tr" track --unset 2>&1)"; rc=$?
assert_eq "session: track --unset past a stop is refused" 1 "$rc"
out="$(as_jet cmd_set "set-tr" track --unset 2>&1)"; rc=$?
assert_eq "track --unset: exit 0" 0 "$rc"
assert "track --unset: stage cleared" '^stage: ?$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
[ ! -e "$RUN_DIR/proj--set-tr" ] && echo "ok   - track --unset: run marker removed" \
  || { echo "FAIL - track --unset: run marker still present"; fail=1; }

(cmd_set "set-tr" track lane) >/dev/null 2>&1
(as_jet cmd_set "set-tr" stage plan-approved) >/dev/null 2>&1
mk_marker proj--set-tr
(as_jet cmd_set "set-tr" stage build) >/dev/null 2>&1
[ -e "$RUN_DIR/proj--set-tr" ] && echo "ok   - stage to an auto stage: run marker kept" \
  || { echo "FAIL - stage to an auto stage: run marker removed"; fail=1; }
out="$(as_jet cmd_set "set-tr" stage jet-review 2>&1)"; rc=$?
assert_eq "stage jet-review: exit 0" 0 "$rc"
assert "stage jet-review: written" '^stage: jet-review$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
[ ! -e "$RUN_DIR/proj--set-tr" ] && echo "ok   - stage to a stop stage: run marker removed" \
  || { echo "FAIL - stage to a stop stage: run marker still present"; fail=1; }

(as_jet cmd_set "set-tr" stage merge) >/dev/null 2>&1
mk_marker proj--set-tr
(as_jet cmd_set "set-tr" stage merge) >/dev/null 2>&1
[ ! -e "$RUN_DIR/proj--set-tr" ] && echo "ok   - stage merge again: run marker removed" \
  || { echo "FAIL - stage merge again: run marker still present"; fail=1; }
(as_jet cmd_set "set-tr" stage build) >/dev/null 2>&1
out="$(as_jet cmd_set "set-tr" stage merge 2>&1)"; rc=$?
assert_eq "build -> merge (over jet-review): refused" 1 "$rc"
assert "build -> merge: names jet-review" "skips the stopping stage 'jet-review'" "$out"
assert "build -> merge: stage stays build" '^stage: build$' "$(cat "$TASKS_DIR/proj--set-tr.md")"

(as_jet cmd_set "set-tr" stage jet-review) >/dev/null 2>&1
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set "set-tr" stage merge 2>&1)"; rc=$?
assert_eq "session: jet-review -> merge refused" 1 "$rc"
assert "session: names the stop stage it leaves" "forward off the stopping stage 'jet-review'" "$out"
assert "session: names the session id as the cause" "has a Claude session id$" "$out"
assert "session: stage stays jet-review" '^stage: jet-review$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set "set-tr" stage build 2>&1)"; rc=$?
assert_eq "session: jet-review -> build (backward) allowed" 0 "$rc"
(as_jet cmd_set "set-tr" stage jet-review) >/dev/null 2>&1
out="$(WB_CLAUDE_COMM=fakeclaude as_jet "$FIXTURE/bin/fakeclaude" bash "$WB" set "set-tr" stage merge 2>&1)"; rc=$?
assert_eq "no session id, beneath a Claude process: jet-review -> merge refused" 1 "$rc"
assert "  names the Claude ancestor as the cause" "has a Claude process among its parents$" "$out"
assert_not "  not the session id" "session id" "$out"
assert "  stage stays jet-review" '^stage: jet-review$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
out="$(as_jet cmd_set "set-tr" stage merge 2>&1)"; rc=$?
assert_eq "no session: jet-review -> merge allowed" 0 "$rc"
assert "no session: stage written" '^stage: merge$' "$(cat "$TASKS_DIR/proj--set-tr.md")"
(as_jet cmd_set "set-tr" stage build) >/dev/null 2>&1

mk_marker proj--other-task
(cmd_set "set-tr" track lane) >/dev/null 2>&1
[ -e "$RUN_DIR/proj--other-task" ] && echo "ok   - another task's run marker untouched" \
  || { echo "FAIL - another task's run marker was removed"; fail=1; }

mk_task "proj--set-path.md" set-path "path: plan"
out="$(cmd_set "set-path" path plan 2>&1)"; rc=$?
assert_eq "path: refused (exit 1)" 1 "$rc"
assert "path: unknown field" "unknown field 'path'" "$out"
assert_not "path: not in the allowed list" "allowed:.*\\bpath\\b" "$out"
assert "path: existing value kept" '^path: plan$' "$(cat "$TASKS_DIR/proj--set-path.md")"
assert "path: file with path: still reads" "^doing	proj	" "$(wb_read_task "$TASKS_DIR/proj--set-path.md")"
assert "path: still listed in the store rows" "proj--set-path.md" "$(_wb_store_rows)"
unset WB_TRACKS_DIR


TRACKS_V2="$FIXTURE/v2/tracks"
track_skill_copy "$FIXTURE/v2"
mk_track_def() {
  local n="$1"; shift
  { printf '# %s\n\n## Settings\n\ncap: none\n\n## Stages\n\n' "$n"; printf -- '- %s\n' "$@"; } > "$TRACKS_V2/$n.md"
}
mk_track_def lane intake research 'design | kind: stop' plan plan-approved build review-loop merge
mk_track_def fix intake design-plan build review-loop merge
mk_track_def patch intake 'design-plan | switch_to: nosuch, plan' build merge
mk_track_def short plan build merge
export WB_TRACKS_DIR="$TRACKS_V2"
sw_task() { mk_task "proj--$1.md" "$1" "track: $2" "stage: $3"; }
stage_of() { wb_get_frontmatter "$TASKS_DIR/proj--$1.md" stage; }

sw_task sw-a lane design
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set sw-a track fix 2>&1)"; rc=$?
assert_eq "session: lane design -> fix refused (it would leave the design stop)" 1 "$rc"
assert_eq "  stage stays design" design "$(stage_of sw-a)"
out="$(as_jet cmd_set sw-a track fix 2>&1)"; rc=$?
assert_eq "lane design -> fix: exit 0" 0 "$rc"
assert_eq "  stage: design-plan" design-plan "$(stage_of sw-a)"
sw_task sw-p lane plan
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set sw-p track fix 2>&1)"; rc=$?
assert_eq "session: lane plan -> fix refused (past the design stop, it would skip plan-approved)" 1 "$rc"
assert "  naming design" "stopping stage 'design'" "$out"
assert_eq "  stage stays plan" plan "$(stage_of sw-p)"
sw_task sw-r lane research
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set sw-r track fix 2>&1)"; rc=$?
assert_eq "session: lane research -> fix allowed (before the first stop)" 0 "$rc"
sw_task sw-b fix intake
out="$(CLAUDE_CODE_SESSION_ID=sess-x cmd_set sw-b track lane 2>&1)"; rc=$?
assert_eq "session: fix intake -> lane allowed" 0 "$rc"
assert_eq "fix intake -> lane keeps intake" intake "$(stage_of sw-b)"
sw_task sw-c lane plan-approved
(as_jet cmd_set sw-c track fix) >/dev/null 2>&1
assert_eq "lane plan-approved -> fix: design-plan" design-plan "$(stage_of sw-c)"
sw_task sw-d fix design-plan
(cmd_set sw-d track lane) >/dev/null 2>&1
assert_eq "fix design-plan -> lane: design" design "$(stage_of sw-d)"
sw_task sw-i patch design-plan
(cmd_set sw-i track lane) >/dev/null 2>&1
assert_eq "a made-up track's switch_to: the first listed stage the new track has" plan "$(stage_of sw-i)"
sw_task sw-j lane research
(cmd_set sw-j track patch) >/dev/null 2>&1
assert_eq "lane research -> a made-up track with design-plan: design-plan" design-plan "$(stage_of sw-j)"
sw_task sw-k patch build
out="$(cmd_set sw-k track lane 2>&1)"; rc=$?
assert_eq "a made-up track's writes_code stage holds the track too" 1 "$rc"
sw_task sw-e lane build
out="$(cmd_set sw-e track fix 2>&1)"; rc=$?
assert_eq "lane build -> fix: refused" 1 "$rc"
assert "  names build" "build" "$out"
assert "  task unchanged" '^track: lane$' "$(cat "$TASKS_DIR/proj--sw-e.md")"
assert_eq "  stage unchanged" build "$(stage_of sw-e)"
sw_task sw-f lane review
(cmd_set sw-f track fix) >/dev/null 2>&1
assert_eq "lane review (after build) -> fix: refused" lane "$(wb_get_frontmatter "$TASKS_DIR/proj--sw-f.md" track)"
sw_task sw-g lane design
(cmd_set sw-g track lane) >/dev/null 2>&1
assert_eq "the same track again keeps the stage" design "$(stage_of sw-g)"
mk_task "proj--sw-n.md" sw-n
for p in short:plan lane:intake; do
  sw_task sw-l lane ""
  (cmd_set sw-l track "${p%:*}") >/dev/null 2>&1
  assert_eq "lane with a blank stage -> ${p%:*}: its first stage" "${p#*:}" "$(stage_of sw-l)"
done
(cmd_set sw-n track short) >/dev/null 2>&1
assert_eq "no track and no stage line -> short: its first stage" plan "$(stage_of sw-n)"
sw_task sw-m lane research
(CLAUDE_CODE_SESSION_ID=sess-m cmd_set sw-m track short) >/dev/null 2>&1
assert_eq "a switch with no matching stage: the new track's first" plan "$(stage_of sw-m)"
assert "  logged as the move it is" $'\tshort\tresearch\tplan\tsess-m$' "$(cat "$TASKS_DIR/dossiers/proj--sw-m/summary/stages.log" 2>/dev/null)"
sw_task sw-h lane intake
(CLAUDE_CODE_SESSION_ID=sess-h cmd_set sw-h track fix) >/dev/null 2>&1
assert "a track switch logs a stage-log line under the new track" \
  $'\tfix\tintake\tintake\tsess-h$' "$(cat "$TASKS_DIR/dossiers/proj--sw-h/summary/stages.log" 2>/dev/null)"

unset WB_TRACKS_DIR
echo "# the shipped tracks: old names, renames and the wrong-direction move"
track_of() { wb_get_frontmatter "$TASKS_DIR/proj--$1.md" track; }
sess() { (CLAUDE_CODE_SESSION_ID=sess-x cmd_set "$@") 2>&1; }
slog_of() { cat "$TASKS_DIR/dossiers/proj--$1/summary/stages.log" 2>/dev/null; }

mk_task "proj--rn-a.md" rn-a
for p in "lane full" "fix quick"; do
  out="$(sess rn-a track "${p% *}")"
  assert_eq "wb set track ${p% *} writes ${p#* }" "0 ${p#* }" "$? $(track_of rn-a)"
done

for st in intake plan plan-approved build review-loop jet-review merge; do
  sw_task "rn-$st" lane "$st"
  out="$(sess "rn-$st" track full)"
  assert_eq "a session renames lane to full at $st, keeping the stage" "0 full $st" "$? $(track_of "rn-$st") $(stage_of "rn-$st")"
  assert_eq "  which is no move: nothing in the stage log" "" "$(slog_of "rn-$st")"
done
sw_task rn-run lane build
run_of="$(wb_run_marker_path proj--rn-run)"
mkdir -p "${run_of%/*}"; : >"$run_of"
sess rn-run track full >/dev/null
assert_eq "a rename keeps the open run" "full yes" "$(track_of rn-run) $([ -e "$run_of" ] && echo yes || echo no)"
sw_task rn-l lane build
out="$(sess rn-l track lane)"
assert_eq "lane written again on a lane task past build: full, same stage" "0 full build" "$? $(track_of rn-l) $(stage_of rn-l)"
sw_task rn-f fix review
out="$(sess rn-f track quick)"
assert_eq "fix is renamed to quick past build, its old stage id with it" "0 quick review-loop" "$? $(track_of rn-f) $(stage_of rn-f)"
sw_task rn-x lane build
out="$(sess rn-x track quick)"
assert_eq "an old name is held like the new one: lane at build -> quick refused" "1 lane build" "$? $(track_of rn-x) $(stage_of rn-x)"

for st in build haircut review review-loop draft-pr; do
  sw_task "wd-$st" known-fix "$st"
  out="$(sess "wd-$st" track quick)"
  assert_eq "known-fix at $st -> quick lands on design-plan" "0 quick design-plan" "$? $(track_of "wd-$st") $(stage_of "wd-$st")"
  assert "  logged under quick with the session" $'\tquick\t'"$st"$'\tdesign-plan\tsess-x$' "$(slog_of "wd-$st")"
done
sw_task wd-old known-fix build
out="$(sess wd-old track fix)"
assert_eq "  also when asked for as fix" "0 quick design-plan" "$? $(track_of wd-old) $(stage_of wd-old)"
sw_task wd-m known-fix merge
out="$(sess wd-m track quick)"
assert_eq "at the merge stop a session can't make the move" "1 known-fix merge" "$? $(track_of wd-m) $(stage_of wd-m)"
(as_jet cmd_set wd-m track quick) >/dev/null 2>&1
assert_eq "  Jet can" "quick design-plan" "$(track_of wd-m) $(stage_of wd-m)"
refused_after_build() { # <old track> <new track>
  sw_task "no-$1-$2" "$1" build
  out="$(sess "no-$1-$2" track "$2")"
  assert_eq "after build, $1 -> $2 is refused" "1 $1 build" "$? $(track_of "no-$1-$2") $(stage_of "no-$1-$2")"
}
refused_after_build quick full
refused_after_build quick known-fix
refused_after_build full quick
refused_after_build full known-fix
refused_after_build known-fix full

sw_task bk full plan
sess bk stage plan-approved >/dev/null
sess bk stage design >/dev/null
out="$(sess bk track quick)"
assert_eq "a session that steps back from a stop still can't switch the track" "1 full design" "$? $(track_of bk) $(stage_of bk)"
assert "  naming the stop" "stopping stage 'plan-approved'" "$out"
(as_jet cmd_set bk track quick) >/dev/null 2>&1
assert_eq "  Jet can" "quick design-plan" "$(track_of bk) $(stage_of bk)"
out="$(sess bk track known-fix)"
assert_eq "  and a stop of the track before that switch no longer counts" "0 known-fix" "$? $(track_of bk)"

sw_task kf-i known-fix intake
sess kf-i track quick >/dev/null
assert_eq "known-fix intake -> quick keeps intake" "quick intake" "$(track_of kf-i) $(stage_of kf-i)"
for p in "quick intake" "quick design-plan" "full research" "full design" "full plan"; do
  sw_task kf-t "${p% *}" "${p#* }"
  sess kf-t track known-fix >/dev/null
  assert_eq "$p -> known-fix lands on intake" "known-fix intake" "$(track_of kf-t) $(stage_of kf-t)"
done
sw_task kf-p full plan-approved
out="$(sess kf-p track known-fix)"
assert_eq "full plan-approved -> known-fix is Jet's" "1 full" "$? $(track_of kf-p)"
(as_jet cmd_set kf-p track known-fix) >/dev/null 2>&1
assert_eq "  and lands on intake" "known-fix intake" "$(track_of kf-p) $(stage_of kf-p)"

mk_task "proj--plan-f.md" plan-f
out="$(cmd_set plan-f plan docs/plans/x.md 2>&1)"; rc=$?
assert_eq "plan: settable" 0 "$rc"
assert "  written" '^plan: docs/plans/x.md$' "$(cat "$TASKS_DIR/proj--plan-f.md")"
unset WB_TRACKS_DIR

printf -- '---\nstatus: planned\nrepo: proj\nbranch: jira-once\nworktree:\ntags: []\njira:\ncreated: 2026-07-01\nclosed:\n---\n# Title\n' \
  > "$TASKS_DIR/proj--jira-once.md"
J1="https://example.atlassian.net/browse/ONE-1" J2="https://example.atlassian.net/browse/TWO-2"
out="$(cmd_set "jira-once" jira "$J1" 2>&1)"; rc=$?
assert_eq "jira empty field: exit 0" 0 "$rc"
assert "jira empty field: written" "^jira: $J1\$" "$(cat "$TASKS_DIR/proj--jira-once.md")"
out="$(cmd_set "jira-once" jira "$J1" 2>&1)"; rc=$?
assert_eq "jira same value: exit 0" 0 "$rc"
before="$(cat "$TASKS_DIR/proj--jira-once.md")"
out="$(cmd_set "jira-once" jira "$J2" 2>&1)"; rc=$?
assert_eq "jira different value: exit 1" 1 "$rc"
assert "jira different value: names the existing value" "already has a different jira: value \\($J1\\) — refusing to overwrite" "$out"
assert_eq "jira different value: file unchanged" "$before" "$(cat "$TASKS_DIR/proj--jira-once.md")"
cmd_set "jira-once" jira --unset >/dev/null 2>&1
out="$(cmd_set "jira-once" jira "$J2" 2>&1)"; rc=$?
assert_eq "jira after --unset: exit 0" 0 "$rc"
assert "jira after --unset: new value written" "^jira: $J2\$" "$(cat "$TASKS_DIR/proj--jira-once.md")"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
