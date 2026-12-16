---
title: wb small fixes, honest messages and missing test pins - Plan
type: fix
date: 2026-12-16
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# wb small fixes, honest messages and missing test pins - Plan

## Goal Capsule

- **Objective:** what wb tells Jet matches what happened. A failed fetch in `wb new` names the real cause, Decisions records read cleanly in the task page, the turn snapshot never leaves its two refs out of step, and the tests catch drift that today goes unnoticed.
- **Means:** five small fixes and test additions in `scripts/.config/scripts/tmux/`, one unit each (U1–U5). Two choices were made by Jet (KTD1, KTD2).
- **Authority:** this plan, then the task brief (`dossiers/dotfiles--wb-small-fixes/brief.md` in the task store), then the existing tests.
- **Stop conditions:** stop and report if sourcing `lib.sh` from `claude-notify-hook.sh` changes any existing notify-hook test result, or if `git update-ref --stdin` with `start`/`prepare`/`commit` is missing from the installed git.
- **Execution profile:** bash and the shell suites in `scripts/.config/scripts/tmux/tests/`, plus one line in `docs/wb-guide.md`. Branch `wb-small-fixes`, one draft PR against `development`.
- **Who finishes:** `/ce-work`, then `/haircut` and a code review in fresh contexts. Jet merges.

---

## Product Contract

### Summary

The 2026-12-12 follow-ups sweep grouped seven open items left on finished tasks into this task. Two are already fixed and tested on `development` (see Scope Boundaries). This plan covers the other five: a misleading message in `wb new`, malformed Decisions records, three notify-hook and turn-snapshot leftovers, a session-naming test that can't catch drift, and three deferred tests.

### Problem Frame

Each item is small, but each makes wb say something untrue or leaves a path untested. `wb new` tells Jet he's offline when origin answered. A Decisions body without the `### <date> <HH:MM> — <title>` first line becomes a record whose H1 carries `###` or `**bold**` markup. `lib.sh` copies two notify-hook timing constants and its lock path, kept in step only by a comment. The turn snapshot moves two refs in two steps, so a kill between them leaves the turn ref past `turn-start`. The restart suite's fake `wb resume` derives the session name itself, so it can't notice `_wb_task_session` drifting from `cmd_new`.

### Requirements

- R1. When `ls-remote` finds the branch on origin but the refresh fetch fails, `wb new` aborts with a message saying origin was reached and the fetch failed, not "couldn't reach origin".
- R2. A Decisions body whose first line isn't the canonical `### <date> <HH:MM> — <title>` still produces a record with a plain title: no leading `#`s and no `**bold**` lead. A `### <date> — <title>` line with no time supplies the date and the title.
- R3. `claude-notify-hook.sh` and `lib.sh` share one definition of the done threshold, the subagent-marker lifetime and the per-pane lock path.
- R4. The turn snapshot's stop moves `refs/worktree/wb/turn` and `turn-start` together or not at all.
- R5. `docs/wb-guide.md` says Last turn is per worktree, so two Claude panes in one worktree share it.
- R6. A test fails if `_wb_task_session` and the session `cmd_resume` creates disagree, including for a worktree path with a slash (`.worktrees/feat/x`).
- R7. Tests cover a chained Bash command (`&&`, `;`, `|`) not matching an allow rule, and the permission-prompt log's no-`jq` and inside-tmux cases.

### Scope Boundaries

- Already fixed, closed with a pointer only: release-time wait reasons no longer set the yellow refused mark (`wb-continue-hook.test.sh`, "turn in progress: a wait is not a failure"). The pick-up wait logs `dropped` when `wb pause`/`down`/`done` dropped the request (`wb-continue-hook.test.sh`, "the log says the request was dropped during the restart").
- Not keying the open-turn marker by pane: the guide line (R5) is enough.
- Not reworking the notify hook's liveness rule. It keeps its own `sync_working`/`agents_live` logic; only the constants and lock path move (KTD2).
- Not rewriting existing malformed records in task stores. R2 fixes new writes only.

---

## Planning Contract

### Key Technical Decisions

- KTD1. Clean up malformed Decisions titles in `_wb_record_parse`'s fallback branch instead of refusing the body (session-settled: user-directed — chosen over refusing with an error: refusing loses a session's decision whenever the shape is slightly off). The clean-up strips leading `#` runs from the title, and a leading `**…**` span becomes the title (its inner text, without the asterisks). A second pattern accepts `### <date> — <title>` with no time and takes the date from it. The time then falls back to now, as today. The parse is shared with Follow-ups records, which benefit the same way.
- KTD2. `claude-notify-hook.sh` sources `lib.sh` for `CLAUDE_DONE_MIN_SECS`, `CLAUDE_AGENT_TTL_SECS` and the lock path (session-settled: user-directed — chosen over a test that the copies match: the copies would remain). The hook locates `lib.sh` beside its own resolved path, as `wb-review-hook.sh` does. A missing `lib.sh` exits 0 so the hook never fails Claude. The hook's own `DONE_MIN_SECS`/`AGENT_TTL_SECS` names go, and the "keep in step" comment in `lib.sh` becomes "the notify hook reads these". The lock path moves into a small `lib.sh` helper that `claude_pane_lock` and the hook both call.
- KTD3. The stop's two ref moves become one `git update-ref --stdin` transaction with each ref's expected old value, through the existing `git_` wrapper and its timeout. `prompt` keeps its single move. The lock waits stay inside the hook timeouts already documented at the top of `wb-turn-snapshot.sh`. Shorten the stop's lock wait only if the transaction leaves the stop's budget clearly smaller. A stop that fails or is killed before its transaction moves nothing and leaves the open-turn marker, so the next prompt records that turn as interrupted. That is accepted, as for an Esc: the transaction removes only the half-moved state where `turn` was written and `turn-start` was not.
- KTD4. Item 6's pin runs the real `cmd_resume` (which calls `cmd_new`) and checks that `_wb_task_session` names the session it created. `cmd_new` builds the name itself (`<repo>--$(wb_sanitize <worktree slug>)` in `wb.sh`) and never calls `_wb_task_session`, so only a real run can catch the two drifting. The case goes in `wb-new.test.sh`, which already runs the real `cmd_new` against a fixture repo on a private tmux socket. The `wb-restart.test.sh` fake stays as it is, and that suite gains the `.worktrees/feat/x` restart case. The `wb-breakdown.test.sh` that the open item names no longer exists.
- KTD5. The chained-command test gets a compound-aware matcher in the test file. It splits on `&&`, `||`, `;` and `|` outside quotes and requires every part to match a rule, the way Claude Code judges compound commands. Then it asserts that a chain with one unallowed part doesn't match.

---

## Implementation Units

### U1. `wb new`: its own message for a failed refresh fetch

**Goal:** R1.
**Requirements:** R1.
**Dependencies:** none.
**Files:** `scripts/.config/scripts/tmux/wb.sh` (`_wb_new_add_worktree`'s branch-on-origin check), `scripts/.config/scripts/tmux/tests/wb-new-start-point.test.sh`.
**Approach:** keep the fetch failure apart from the `ls-remote` failure (today both set `lsrc=1`). On a fetch failure, abort before creating anything, as now, and say origin has the branch but refreshing `origin/<branch>` failed, with a hint that a concurrent `wb new` in the same repo can cause it and to retry.
**Execution note:** test first.
**Patterns to follow:** the "own branch, origin unreachable" block in `wb-new-start-point.test.sh` and its git shim.
**Test scenarios:**
- `ls-remote` succeeds and the shimmed `fetch` of `refs/heads/<branch>` fails: output names the fetch failure, does not say "couldn't reach origin", and no worktree or branch is created.
- `ls-remote` fails: the existing "couldn't reach origin" message still appears.
**Verification:** both cases pass, and the rest of `wb-new-start-point.test.sh` is unchanged.

### U2. Decisions records: clean titles from malformed bodies

**Goal:** R2.
**Requirements:** R2, KTD1.
**Dependencies:** none.
**Files:** `scripts/.config/scripts/tmux/wb.sh` (`_wb_record_parse`), `scripts/.config/scripts/tmux/tests/wb-decision.test.sh` (or `wb-layout-writes.test.sh`, wherever record-file writes are already asserted).
**Approach:** in the fallback branch, first try a no-time variant of the canonical regex to pick up the date. Otherwise take the first line and strip leading `#`s and spaces. If what remains starts with a `**…**` span, that span's inner text is the title. When the first line was a heading (a leading `#` run, with or without the no-time date), drop it from the body, as the canonical branch does. For the bold-lead and plain cases the body stays the whole text, as today, so nothing is lost.
**Execution note:** test first.
**Test scenarios:**
- Body starting `### 2026-11-12 — Pick X`: record file is dated `2026-11-12`, H1 is `# Pick X`, and no body line repeats the heading.
- Body starting `**Pick X** (12 Nov). We chose X because…`: H1 is `# Pick X`, the file slug is `pick-x`, and the body keeps the full paragraph.
- Body `# ## Pick X`: H1 is `# Pick X`, and no body line repeats the heading.
- Canonical `### 2026-11-12 10:30 — Pick X`: unchanged from today (date, time and title).
- Plain one-line body `Pick X`: unchanged from today.
**Verification:** the new cases pass, and the existing decision and follow-up record tests are unchanged.

### U3. Notify-hook constants, atomic turn refs, per-worktree guide line

**Goal:** R3, R4, R5.
**Requirements:** R3, R4, R5, KTD2, KTD3.
**Dependencies:** none.
**Files:** `scripts/.config/scripts/tmux/claude-notify-hook.sh`, `scripts/.config/scripts/tmux/lib.sh`, `scripts/.config/scripts/tmux/wb-turn-snapshot.sh`, `docs/wb-guide.md` (the "Last turn per repo" bullet), `scripts/.config/scripts/tmux/tests/claude-notify-hook.test.sh`, `scripts/.config/scripts/tmux/tests/wb-turn-snapshot.test.sh`.
**Approach:**
1. Add the lock-path helper to `lib.sh`. Have `claude_pane_lock` use it.
2. Source `lib.sh` in the notify hook after the stdin read and before first use. Replace the hook's constants and lock-path line with `lib.sh`'s.
3. In `wbts_run_stop`, build both new commits first, then move both refs in one transaction. Keep `wbts_set` for `prompt`'s single move.
4. Add one sentence to the guide bullet saying the view is per worktree, so two panes in one worktree share it.
**Execution note:** test first for the transaction. Run the notify-hook suite before and after the sourcing change and compare.
**Test scenarios:**
- Notify hook: the existing suite passes unchanged after sourcing `lib.sh`. A new assertion checks that `claude-notify-hook.sh` defines no copy of either constant (it reads `lib.sh`'s).
- Notify hook run with a `NOTIFY_HOOK` path whose directory has no `lib.sh`: exits 0 and does not block.
- Turn snapshot stop where the `turn-start` update would fail (expected old value made stale before the transaction): neither ref moves, `turn` never points past `turn-start`, and the open-turn marker is still set.
- Turn snapshot stop, normal path: both refs move, as the existing tests already assert.
**Verification:** both suites pass, and `shellcheck` is clean on the three scripts.

### U4. Pin `wb restart`'s session naming to `cmd_new`'s

**Goal:** R6.
**Requirements:** R6, KTD4.
**Dependencies:** none.
**Files:** `scripts/.config/scripts/tmux/tests/wb-new.test.sh`, `scripts/.config/scripts/tmux/tests/wb-restart.test.sh`.
**Approach:** in `wb-new.test.sh`, run the real `cmd_resume` on a task with `worktree: .worktrees/feat/x`, using that suite's fixture repo and private tmux socket. Assert that `tmux has-session -t "=$(_wb_task_session <task>)"` succeeds, and that `_wb_task_session` gives the literal `proj--feat-x`. In `wb-restart.test.sh`, leave the fake `wb resume` as it is and add a `.worktrees/feat/x` restart case.
**Test scenarios:**
- Real `cmd_resume` on a `.worktrees/feat/x` task: the session `_wb_task_session` names exists afterwards.
- `_wb_task_session` for that task returns `proj--feat-x`.
- Restart of a `.worktrees/feat/x` task through the fake: dry-run lists it, the real run finds the session and does not report it as crashed.
**Verification:** both suites pass. Temporarily changing `_wb_task_session`'s slash handling makes the `wb-new.test.sh` case fail (checked locally, not committed).

### U5. Deferred tests: chained commands and the prompt log

**Goal:** R7.
**Requirements:** R7, KTD5.
**Dependencies:** U3 (the notify-hook test file changes there too; land U3 first to avoid conflicts).
**Files:** `scripts/.config/scripts/tmux/tests/settings-allow-rules.test.sh`, `scripts/.config/scripts/tmux/tests/claude-notify-hook.test.sh`.
**Approach:** add the compound-aware matcher (KTD5) and its cases. In the notify-hook suite, add a no-`jq` run (a `PATH` without `jq`, through the existing `FAKEBIN` pattern) and an inside-tmux run (`TMUX` and `TMUX_PANE` set to the test server).
**Test scenarios:**
- `git status && rm -rf x` with only `git status` allowed: not allowed.
- `ls; curl evil` and `cat f | sh`: not allowed when one part has no rule.
- A chain whose every part is allowed: allowed.
- needs-input permission prompt with no `jq` on `PATH`: nothing is logged, and the hook exits 0.
- needs-input permission prompt inside tmux: one line is logged, as outside tmux, and the pane options still update.
**Verification:** both suites pass.

---

## Verification Contract

| Suite | Covers |
|---|---|
| `scripts/.config/scripts/tmux/tests/wb-new-start-point.test.sh` | U1 |
| `scripts/.config/scripts/tmux/tests/wb-decision.test.sh`, `wb-layout-writes.test.sh`, `wb-append.test.sh` | U2, no regression in record writes |
| `scripts/.config/scripts/tmux/tests/claude-notify-hook.test.sh`, `claude-status.test.sh`, `claude-sessions` suites that source `lib.sh` | U3, U5 |
| `scripts/.config/scripts/tmux/tests/wb-turn-snapshot.test.sh` | U3 |
| `scripts/.config/scripts/tmux/tests/wb-new.test.sh`, `wb-restart.test.sh` | U4 |
| `scripts/.config/scripts/tmux/tests/settings-allow-rules.test.sh` | U5 |

Run each suite on its own, one after another, never in parallel. `shellcheck` on the changed scripts stays clean.

## Definition of Done

- U1–U5 are done, each with its tests passing. The behaviour fixes (U1, U2, U3's transaction) each have a test that failed before the change.
- Every suite in the Verification Contract passes on the branch tip.
- The PR description lists all seven open items, says which two were already fixed and where, and maps the other five to U1–U5.
- No dead-end or experimental code is left in the diff.
