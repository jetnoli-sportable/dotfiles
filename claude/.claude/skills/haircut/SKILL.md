---
name: haircut
description: "Use when Jet types /haircut or says \"comment sweep\", \"trim the comments\", \"clean up comments before review\", \"drop unnecessary tests\" or \"trim the tests\". Also run it unasked after implementation and any simplification pass, before any code review starts."
---

# haircut

Code reviewers read every comment a branch adds. Most of them restate the
code or narrate the change, and some are accurate but unnecessary. `/haircut`
is a strict pass: no comment is the default. It keeps a comment only when
a reader could make a wrong change without it that nothing else would catch,
and flags code that is only
understandable with its comment. Every kept comment is more text each later
reader and agent has to reason about. Tests the branch added get the same
scrutiny. A redundant test is more code to read and maintain.
It edits code only to delete tests the branch added that clearly meet the
bar, in their own commit after a passing test run. Everything else it
touches is a comment, so it is safe to run unasked.

## Scope

- **Only comment lines the branch added or changed.** Comments that predate
  the branch are never touched, even on a line next to a changed one.
- **Resolve the default branch, never hard-code it.** `origin/HEAD` is set
  by `git clone` but not by `git remote add`, so fall back to asking the
  remote:

  ```bash
  base=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null)
  if [ -z "$base" ]; then
    def=$(git ls-remote --symref origin HEAD 2>/dev/null \
      | awk '$1 == "ref:" { sub("^refs/heads/", "", $2); print $2; exit }')
    [ -n "$def" ] && base="origin/$def"
  fi
  mb=$(git merge-base "$base" HEAD)
  ```

  If `base` is still empty, stop: `haircut: cannot resolve the default
  branch (no origin/HEAD, and ls-remote gave nothing)`. Never fall back to a
  guessed `main`.
- **A branch stacked on a blocker's branch** starts from that branch, not
  from the default, so the default merge base would also sweep the
  blocker's commits. In a wb session (step 7 shows how to find the task
  file), for each stem in the task file's `depends_on:`, read the blocker's
  `branch:` from `~/code/tasks/<stem>.md`. For each ref of that branch that
  exists (`refs/heads/<branch>` and `refs/remotes/origin/<branch>`; the two
  can differ when one is stale), add `git merge-base <ref> HEAD` as a
  candidate. Use whichever candidate is newest (a later one has the earlier one as an
  ancestor: `git merge-base --is-ancestor "$mb" "$cand"`). A blocker that
  has already merged into the default gives no newer candidate, so the
  default merge base stands. Name the base you used in the report.
- **Committed work:** `git diff "$mb" HEAD`. **Uncommitted work:**
  `git diff HEAD`. Take the `+` lines that are comments from both. The test
  sweep takes the added test functions and table cases from the same diffs,
  with the same base.
- **Skip these files:** `*.md` and other prose (skill text is writing, not
  code comments), generated files, vendored dirs, lock files
  (`package-lock.json`, `go.sum`).
- **Edits code only to delete added tests** (see Test rules). The comment
  sweep never edits code. If a comment can only go by changing code, flag it.

## Rules

Each added or changed comment gets one of three outcomes. Each one faces
one question: **if this were removed, what would a reader really lose?**
A comment stays only if, without it, a reader could make a wrong change
that the code, types and tests would not catch, and you can name both the
change and what it breaks: reordering calls that must run in order, a race,
a concurrent map write, renaming stored enum names, running tests in
parallel that share state, relying on a database behaviour the code does not
show. If you cannot name both, remove it. It goes even when it is accurate
and says something the name does not, unless a caller depends on what it
says and nothing else shows it. No comment is the default.

A comment on a return value the reader cannot check from the code (what it
returns in a special state) goes only when a test pins that behaviour.
Otherwise flag it: the comment stays until the code or a test carries it.

Test code gets the same rules as any other code.

A comment that survives should be cut to 1-2 lines where possible.

### Remove

| What | Example |
|------|---------|
| Restates code that reads clearly | `# increment the counter` above `count += 1` |
| Doc comment on an unexported helper or test helper that restates its name or signature | `// buildFixture builds a fixture.` above `func buildFixture()` |
| Test-case narration that repeats the test name or the assertion | `// check that an empty list returns an error` in `TestEmptyListErrors` |
| Field comment that repeats the struct tag or the field name | `// the user's email` above `Email string` |
| Doc comment on an exported symbol, unless the repo's linter requires it (see below) | `// Name returns the name.` above `func (u User) Name()` |
| Narrates the change | `# now uses the new helper` |
| Refers to the session, plan or task | `# per the plan, U3` or `# see ABC-1234` |
| Commented-out code | `# old_call(x)` |
| Link to anything but reference documentation | a PR link, a Jira link, a chat link |
| Accurate but unnecessary: true, but no reader would change the code wrongly without it. Not when a caller depends on it and nothing else shows it (`// returns sorted desc` above `fetch(...)`) | `// results are sorted by name` above a call to `sortByName` |
| Long API prose: paragraphs on parameters, return values or usage the signature already shows | a 6-line doc listing what each argument is |

### Keep

| What | Example |
|------|---------|
| Cross-code invariant: one rule kept in step in two places | `# must match the CHECK constraint in schema.sql` |
| Counter-intuitive behaviour a caller or editor would get wrong, where no name or type could carry it | `# Close is safe to call twice: shutdown and the deferred cleanup both call it` |
| Security reason | `# compare in constant time: avoids a timing leak` |
| Ordering or parallelism constraint | `# not t.Parallel(): tests share one database` |
| Workaround with its cause | `# retry: the API returns 503 during deploys` |
| Link to reference documentation | `# see https://www.rfc-editor.org/rfc/rfc9110` |
| License header | `# SPDX-License-Identifier: MIT` |
| A comment a tool reads | see below |
| An exported doc the repo's linter requires | see below |

When a rename or a type could carry what the comment says, flag the rename
instead of keeping it: `# empty means "all"` suggests a flag named
`allowAll`, and `# caller holds the lock` suggests the suffix `fooLocked`.

**Comments a tool reads** (never remove, never reword):

- docgen's index takes the `#` block directly above a tmux keybind, a zsh
  alias or a zsh function (except functions named `_…` or `zvm_…`) as its
  one-liner (`commentAbove` in `~/code/docgen/index.go`; the block ends at a
  blank line, and `##` or `#!` lines are not read):

  ```tmux
  # Open the task picker
  bind m new-window -c "$HOME" "~/.config/scripts/tmux/wb.sh"
  ```

- docgen takes a `.sh` script's first comment line after the shebang as its
  one-liner (`parseScripts`):

  ```bash
  #!/usr/bin/env bash
  # Pick a wb task and attach to its session.
  ```

- A script's help text, when the script prints its own comments for
  `--help`. Look for a `sed` or `grep` on `"$0"`; the lines it prints are
  output, not comments:

  ```bash
  -h|--help) sed -n '/^# Usage:/,/^set -uo/p' "$0" | sed '$d; s/^# \{0,1\}//' ;;
  ```

- Directives: `# shellcheck disable=SC2086`, `// eslint-disable-next-line`,
  `//go:build linux`, `# type: ignore`.

**Exported docs a linter requires** are not tool-read: they can be cut. Keep
an exported doc only when the repo's linter config enables the rule that
requires it (check `.golangci.yml` or `revive.toml` for revive's `exported`;
don't assume). Keep it as one line starting with the symbol's name
(staticcheck ST1020, the Go doc convention): `// Run blocks until ctx is
cancelled.` above `func Run()`. Anything longer must pass the wrong-change
test on its own. A new Go package keeps a one-line package comment.

### Flag

A comment that explains what code does, where the code does not read
clearly without it, stays until the code is reworked. The code is reported as a rework or
simplification candidate:

```python
# match YYYY-MM-DD or YYYY/MM/DD
DATE = re.compile(r"(\d{4})[-/](\d{2})[-/](\d{2})")   # flag: dense regex
```

The test is the code alone. If a reader would get it without the comment,
remove. If not, keep the comment and flag the code. When unsure what the
comment is for, ask: would a reader make a wrong change without it? Keep it
only if yes. Flag is for comments that explain dense code,
not a way to keep a comment you are unsure about.

### Not comments

- `#` lines inside a heredoc or a string are data, not comments. Leave them:

  ```bash
  cat <<'EOF'
  # this line is file content
  EOF
  ```

- A shebang (`#!/usr/bin/env bash`) and an encoding line
  (`# -*- coding: utf-8 -*-`) stay.

## Test rules

Only test functions or table-driven cases the branch added. A test that
predates the branch is never touched. Each added test gets one outcome. When
unsure, flag. A flagged test stays.

### Delete when clear-cut unnecessary

| What | Example |
|------|---------|
| Duplicate: asserts a behaviour another test already asserts | `TestParseEmpty` repeats the empty-input case of `TestParse` |
| Tests how the code is written, not what it does: asserts a private helper was called, counts mock calls on internals, greps source or skill text | `assert helper.called` on a private `_normalize` |
| Trivial wiring: a constructor sets a field, a getter returns it, a constant equals itself | `assert NewUser("a").Name == "a"` |
| No assertion, unless "it does not crash/panic" is the behaviour under test | a test that calls `Run()` and checks nothing |

### Never delete

| What | Example |
|------|---------|
| Regression test: pins a bug that was fixed | `TestNoPanicOnNilConfig` added in a fix commit |
| Small edge-case test for a case that can really happen | an empty list, a zero timeout |
| The only test covering a behaviour | the one test of the retry path |

### Flag

Anything not clearly in the delete table is flagged, not deleted. It may pin
an edge case, or you cannot tell whether another test covers it. Flagged
tests go in the report and become follow-ups (step 7).

## What to do

### 1. Sweep tests

Resolve the base as in Scope and list the test functions and table cases the
branch added, with file and line. Only committed tests (`git diff "$mb"
HEAD`) can be deleted. A test that exists only in uncommitted work is
flagged at most, so a failed run can never erase it. For each, check the
delete table, then the never-delete table. If one does not qualify clearly,
flag it. In a group of duplicates, keep one and delete only the others, then
check the never-delete table against the tests that would remain. Leave the
code under test and any helpers or imports that other tests still use.

Run the affected test files or packages before deleting anything, and again
after. Never use `pytest -n auto`; use `-n 4` or less, and `-p=4` for Go. A
test that fails before the sweep is never deleted. Delete nothing and flag
the candidates when any of these hold: the first run fails, you cannot find
or run the repo's test command, or the second run fails. Before deleting,
copy each file you will edit to the session's scratch directory. If the
second run fails, copy them back, never `git checkout`. Then say so in the
report and go on to step 2: the comment sweep still runs.

Commit only the deletions, with the index checks of step 5: only the
sweep's hunks, never `git stash`, never `--no-verify`, never a pathspec
commit. Subject `test: drop redundant tests (haircut)`, with the attribution
lines the session requires. If nothing
qualifies, make no commit.

This commit lands before the comment sweep's commit, or its recorded clean
sweep, so the review gate works unchanged. The gate
wants a haircut commit or a clean record after the newest code commit.

### 2. Collect

Run the commands in Scope. List each added or changed comment line with its
file and line number. If there are none, or step 3 removes none, the sweep
found nothing to trim. Say "nothing to trim", record the sweep, and stop
there: make no commit, empty or otherwise. Recording it lets the
review-start gate see that the sweep ran:

```bash
git rev-parse HEAD > "$(git rev-parse --path-format=absolute --git-path haircut-clean)"
```

The file sits in this worktree's git dir, so it is never committed. The gate
accepts it until a new code commit lands or a rebase rewrites the swept
commit. After that, run `/haircut` again.

The review gate (`haircut-gate-hook.sh`, on the Skill tool and on typed
prompts) stops a `/ce-code-review` of the current branch when no haircut
commit, and no recorded clean sweep, follows the branch's newest code commit.
When the review arguments name a checkout by absolute or `~`-relative path,
the gate checks that checkout's repo instead of the session's cwd.
Run `/haircut`, commit its result, then retry. The gate only sees commits:
code edited after the last haircut and left uncommitted passes it unswept,
so still run `/haircut` first.

### 3. Decide

Give each comment one outcome: remove, keep, or flag. Apply the Rules in
order: not a comment, tool-read, keep list, remove list, flag. Keep comes
before remove, so a comment that passes the keep test is kept whole even when it also cites a ticket or a link. It
counts once, as kept, and its reference goes on the report's `References:`
line so a person can decide whether it still belongs there:

```bash
# retry: the API returns 503 during deploys (ABC-1234)   <- kept; ABC-1234 under References
# TODO(ABC-1234): drop this shim after the migration     <- kept; ABC-1234 under References
# see ABC-1234                                           <- removed: nothing but a reference
```

### 4. Edit

Delete the removed comment lines. When the comment is trailing on a code
line, delete only the comment and its leading whitespace. Change nothing
else: not the code, not blank lines around it, not comments that predate the
branch.

### 5. Commit only the sweep's hunks

The commit holds the haircut's own edits and nothing else. Step 1's test
commit follows the same rules, with its deleted test hunks in place of
removed comments. The tree may hold
uncommitted code edits, including in a file the sweep touched. Those stay
uncommitted and unstaged.

- A file with no other uncommitted changes: `git add <file>`.
- A file that also holds uncommitted code edits: build a patch of only the
  sweep's hunks (`git diff -U0 -- <file>`, cut down to those hunks) and apply
  it to the index with `git apply --cached --unidiff-zero comment-only.patch`.
- A removed comment that was itself uncommitted leaves no hunk against
  `HEAD`; it just disappears from the uncommitted work.
- Check with plain `git diff --cached`, line by line: every `-` line is a
  removed comment line, or pairs with a `+` line that is identical except
  that its trailing comment and the whitespace before it are gone. Any other
  `+` line, a removed blank line, or an indentation change means stop and
  report; do not commit. The same goes for changes that were already staged
  before the sweep. Never use `--word-diff` as the check: it hides
  indentation changes and removed blank lines.
- **Pre-commit hooks can add files after that check.** This dotfiles repo's
  hook writes nothing: it checks and never stages, so the commit holds only
  what you staged. A hook in another repo may stage its own output; there,
  stop if `git status --porcelain` shows files the hook would add.
- Then plain `git commit`. Not `git commit -- <file>`: a pathspec commits the
  whole working file, uncommitted code included. Never `--no-verify`.
- After the commit, check it: `git show --name-only --format= HEAD` lists
  only the swept files. A comment the sweep removes never changes the
  docs (comments docgen reads are always kept), so a `docs/` path there is
  drift. If it lists anything else, report it. Do not amend.
- If a hunk cannot be separated from an uncommitted code edit, stop. Do not
  commit that file. Name it in the report.
- **Never use `git stash`.** The stash stack is shared with every other
  session and worktree.
- Commit message: `chore: trim comments (haircut)`, with the attribution
  lines the session requires.

### 6. Report

Short, grouped by outcome, each with `file:line`. Each keep names its
wrong change, `file:line (change X breaks Y)`, so it can be audited:

```
Haircut: 3 removed, 3 kept, 1 flagged (base: origin/development)
Tests:      2 dropped (lib/b_test.go:40 duplicate of :12, ...), 1 flagged (lib/c_test.go:8 unsure: may pin an edge case)
Removed:    scripts/a.sh:12 (restates), scripts/a.sh:30 (task ref), lib/b.py:8 (commented-out code)
Kept:       lib/b.py:21 (reordering the calls breaks the cache warm-up), tmux/keys.conf:4 (docgen reads it), lib/d.py:40 (removing the retry breaks deploys)
Flagged:    lib/c.py:15 (dense regex, needs its comment; rework candidate)
References: lib/d.py:40 cites ABC-1234 (check it still belongs)
```

Omit the `References:` line when no kept comment cites anything. Omit the
`Tests:` line when the sweep found no added tests.

### 7. Follow-ups in a wb session

Find the task file the way `wb-continue/references/save-steps.md` step 1
does:

```bash
tmux show -t "=$(tmux display-message -p '#S'):" -v @task
```

If it is empty, this is not a wb session: report only. Otherwise run one
append per flagged spot (rework candidates and flagged tests; `References:`
entries never become follow-ups). Skip a spot whose `file:line` already
appears in the task's `## Follow-ups`, so a rerun does not append it again:

```bash
wb append <task> Follow-ups - "lib/c.py:15: dense date regex needs its comment; consider a named helper"
wb append <task> Follow-ups - "lib/c_test.go:8: unsure whether this test pins an edge case; check, then keep or drop"
```

## Test scenarios

1. A branch adds `# increment the counter` above `count += 1`: removed.
2. A branch adds `# retry: the API returns 503 during deploys` above
   a retry loop: kept (without it, a reader could remove the retry).
3. A branch adds `# see ABC-1234` or a PR link: removed.
   `# see https://www.rfc-editor.org/rfc/rfc9110` is kept.
4. A branch adds a tmux keybind with a comment above it under `tmux/`: kept
   (docgen reads it).
5. A dense regex carries `# match YYYY-MM-DD or YYYY/MM/DD`: the comment
   stays and the line is flagged as a rework candidate; in a wb session a
   `Follow-ups` entry is appended.
6. A comment that predates the branch, on a line the branch did not touch:
   untouched.
7. A `#` line inside a heredoc: untouched.
8. No comments in the diff, or every one kept: reports "nothing to trim",
   makes no commit, and writes HEAD's SHA to the worktree's `haircut-clean`
   file; the review gate then lets a review of the branch start.
9. Dirty tree with an uncommitted code edit in a file whose branch comment is
   trimmed: the haircut commit holds only the comment change, and the code
   edit is still uncommitted and unstaged afterwards.
10. A hunk that mixes a trimmed comment with an uncommitted code edit and
    cannot be split: stop, name the file, commit nothing for it.
11. A branch adds `# retry: the API returns 503 during deploys (ABC-1234)`:
    kept whole, counted once as kept, ABC-1234 listed under `References:`,
    and no follow-up is appended. `# TODO(ABC-1234): drop this shim after
    the migration` is kept the same way; a bare `# see ABC-1234` is removed.
    A rerun does not append a follow-up already in the task's
    `## Follow-ups`.
12. A branch adds a zsh function with a comment above it in `zsh/.zshrc`:
    kept (docgen reads it). A function named `_helper` gets no such
    protection.
13. A script's `# Usage:` block that its `--help` prints with `sed` on
    `"$0"`: kept.
14. A trailing comment removed from a committed code line: the staged
    change is that line without its comment, the check passes, and the code
    is unchanged. If the edit also changed the line's indentation or deleted
    a blank line next to it, the check stops and nothing is committed.
15. A repo with no `origin/HEAD` (e.g. one set up with `git remote add`):
    the base comes from `git ls-remote --symref origin HEAD`. If that is
    also empty, stop with the cannot-resolve message.
16. A wb task whose `depends_on:` blocker branch is not merged yet: the
    sweep covers only this task's own commits, and the report names the
    blocker branch as the base.
17. A trimmed comment in a docgen input (e.g. a `.sh` under
    `scripts/.config/scripts/`): the haircut commit holds only the swept
    file, and `git show --name-only` lists no `docs/` path.
18. A Go test adds `// check that an empty list returns an error` inside
    `TestEmptyListErrors`: removed (it repeats the test name). The same
    rules apply to test code as to other code.
19. A branch adds `// Name returns the name.` above exported `Name()`:
    removed. `// Run blocks until ctx is cancelled, then drains requests.`
    above `Run()`: removed unless the repo's linter config enables revive's
    `exported` rule; saying more than the name is not enough. When the
    linter requires it, it is kept as one line starting with `Run`.
20. A branch adds `// copy the map: callers write to it concurrently` above
    a map copy: kept, since without it a reader could not see the race.
    `// buildFixture builds a fixture.` above an unexported test helper:
    removed.
21. A kept comment runs to five lines: cut it to 1-2 lines where possible,
    keeping the constraint or reason.
22. A field comment `// the user's email` above `Email string
    \`json:"email"\``: removed. A new Go package's one-line package comment
    is kept.
23. A branch adds `// results are sorted by name` above `sortByName(xs)`,
    or a six-line doc listing each parameter: removed. Accurate but
    unnecessary is a removal. `// returns sorted desc` above `fetch(...)`,
    where callers depend on the order and nothing else shows it: kept.
24. A branch adds `// an unfinished job gives none` above a return the code does
    not make obvious: removed if a test pins that behaviour, otherwise
    flagged and kept until the code or a test carries it.
25. A branch adds `# empty means "all"` or `# caller holds the lock`:
    flagged, suggesting `allowAll` or a `Locked` suffix.
26. A branch adds a test that duplicates another added test's assertion:
    deleted in a `test: drop redundant tests (haircut)` commit that lands
    before the comment commit. The gate then allows a review.
27. A branch adds a regression test for a fixed bug: kept, never deleted.
28. A branch adds a test that may pin an edge case, and the sweep cannot
    tell: flagged, not deleted, and in a wb session a `Follow-ups` entry is
    appended (once per `file:line`).
29. A test that predates the branch and looks redundant: untouched.
30. The affected tests fail after the deletions: the saved copies are put
    back, nothing is committed, the report says so, and the comment sweep
    still runs.
31. The branch adds no tests: no test commit, and no `Tests:` line.
32. An added test already fails before the sweep, or the test command
    cannot be found: nothing is deleted and the candidates are flagged.
33. Two added tests duplicate each other: one is deleted, one stays.
34. A redundant test exists only in uncommitted work: flagged, not deleted.

## Notes

- The rules live here only. The review gate (`haircut-gate-hook.sh`) points
  at this skill and does not restate them, so they drift in one place.
- Prose files are out of scope on purpose: `.md` and skill text are writing,
  not code comments.
- This skill does not rewrite code to make it self-describing. It flags the
  code and leaves the rework to a person. Its only code edit is deleting
  added tests that clearly meet the bar.
