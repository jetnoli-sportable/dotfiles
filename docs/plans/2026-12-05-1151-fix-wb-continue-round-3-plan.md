---
title: wb continue round 3 - Plan
type: fix
date: 2026-12-05
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# wb continue round 3 - Plan

## Goal Capsule

- **Objective:** a saved session restarts unless Jet himself typed something after the save, and no restart stays blocked for good without Jet being able to see it and push it through.
- **Means:** an "any typed prompt since" check on the transcript replaces the Stop counter (KTD1); a release names the running background task and goes through on a second press (KTD2); the picker shows an old waiting request as ready (KTD3); a typed turn resets the restart chain (KTD4).
- **Authority:** this plan, then `docs/guides/wb-continue.md` as the behaviour contract, then the existing tests.
- **Stop conditions:** stop and report if the transcript no longer marks typed prompts (`turnOrigin`/`origin.kind == "human"`, or `queued_command` attachments with a human origin), or if the Stop payload stops listing `background_tasks` at all. A task with no `description` falls back to its command (U2) and is not a reason to stop.
- **Execution profile:** shell (bash) changes in `scripts/.config/scripts/tmux/`, with the existing shell test suites. One branch, `wb-continue-round-3`, one draft PR.
- **Who finishes:** `/ce-work`, then `/ce-code-review`; the coordinator (`dotfiles--coordinator`) gets the PR number; Jet merges.

---

## Product Contract

### Summary

Three fixes to the existing wait and release checks of `wb continue`, from the trial that began on 2 Dec 14:51. Only turns Jet typed count as working on after a save. Long-lived background work can be released past by hand, and an old waiting request shows up in the picker. A turn Jet typed resets the restart chain cap.

### Problem Frame

In the trial, all 17 automatic restarts carried out the right command, but Jet cleared six panes by hand. On 5 Dec at 04:21 the coordinator's save was refused after three messages from other sessions each opened a turn. The ready lane counts every Stop (`stops_since_save`), not only typed turns. On 4 Dec a metrics server (`make run`) ran as a background task in the line-of-scrimmage pane. Every release waited on "background work", and one armed request sat from 16:21 to 00:22 because the 30-minute age limit is only checked at a turn end. Also on 4 Dec, the chain cap held back a restart at 10:49 even though Jet had been typing in that session since 08:37.

### Key Decisions

- **Keep the automatic path live; round 3 is exactly these three fixes.** (session-settled: user-approved — chosen over deleting the automatic path or going back to shadow mode: 17 of 17 restarts were right.) Governs R1 to R7.
- **Leave the pick-up-line skips and filler-word commands alone.** (session-settled: user-approved — chosen over a helper-side tmux message and a filler-word filter, after `/ce-pov`: both are cosmetic, and nothing went wrong in the trial.)

### Requirements

**Typed turns only**

- R1. A release or an armed wait refuses with "the session kept working after the save" only when a prompt Jet typed (including one queued while a turn ran) arrived after the save was made.
- R2. Messages from other sessions, background-task notifications, scheduled prompts and the save turn's own Stop never count, on the ready lane or the armed lane.
- R3. A release after background work has finished goes through with no new save, so the "when it finishes, save again" advice is removed.

**Background work**

- R4. When a release waits only on background work, its message names the running task(s) by description and says a second release within 60 seconds goes ahead and stops them.
- R5. A second release of the same request within 60 seconds, with background work still the only blocker, restarts the pane. Every other check still applies.
- R6. In the picker, an armed request older than the age limit (`WB_CONTINUE_MAX_AGE`, 1800 s) shows as ready to continue even when no turn has ended since.

**Restart chain**

- R7. A session in which Jet typed a prompt (other than its own pick-up launch prompt) arms at chain depth 0, so its next automatic restart starts a new chain.

### Scope Boundaries

- Automatic restarts still wait on background work; only Jet's release can go past it (R5).
- No new key, command or background process. The status-line marks and the picker layout stay as they are.
- Not built: stopping the background task before the respawn. The respawn ends the old Claude and its child processes anyway. That changes if a background task is seen to survive the respawn.
- Not built: a time-gap reset of the chain cap. A loop with nobody watching can go quiet for hours, so time says nothing about whether a person is there.

### Deferred to Follow-Up Work

- `dotfiles--wb-auto-save-hook` and `dotfiles--wb-reinject-handoff-after-compact`, split out on 5 Dec.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Anchor on the save's `created` time and scan every opener after it.** A new helper answers "did a person type a prompt after epoch T?" over the whole transcript. It takes the human-turn filter from `_wbc_used_beyond_launch` and the timestamp handling from `_wbc_human_turn_after`, without the launch-prompt exclusion. `_wbc_human_turn_after` looks only at the last opener, so it misses a typed turn followed by a cross-session message. `created` is written during the save turn, after its own prompt, so the save turn never counts. This drops the `stops_since_save` field and its writers.
- KTD2. **The second-press window lives on the request.** A release that waits only on background work records the time of that wait on the request. The next release within 60 s skips the background-task part of the busy check and runs every other check as normal. A pending scheduled job still makes every press wait, because today one busy flag covers both, so the Stop hook records the two apart. The Stop hook already parses `background_tasks`. It also stores the descriptions of the running non-monitor tasks, so the release message can name them without a transcript read.
- KTD3. **Age-out is computed by the reader, not written by a timer.** The picker row already reads the `row` file with builtins. For a row in state `armed` only, it also reads `created` from the request and shows the ready mark when the request is older than the age limit. Release already accepts armed requests, so no state change is needed. The row format stays as it is, because its fields are split by position in several places.
- KTD4. **Chain reset uses the existing "used beyond launch" check.** At arm, a born session whose own transcript shows a typed prompt other than its pick-up launch arms at depth 0 (`_wbc_used_beyond_launch`). The cap check in the Stop hook reads the depth from the request, so it follows without its own change.

### Sequencing

U1 first: U2 edits the same Stop hook and release-check code that U1 changes, so it lands second. R3 is delivered in U1. U3 is independent.

---

## Implementation Units

### U1. Typed-prompt anchor replaces the Stop counter

- **Goal:** only prompts Jet typed after the save make a save stale, on every lane.
- **Requirements:** R1, R2, R3 (KTD1).
- **Dependencies:** none.
- **Files:** `scripts/.config/scripts/tmux/wb-continue.sh`, `scripts/.config/scripts/tmux/wb-continue-hook.sh`, `scripts/.config/scripts/tmux/tests/wb-continue.test.sh`, `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, `scripts/.config/scripts/tmux/tests/fixtures/hook-payloads/` (new transcript fixtures as needed).
- **Approach:**
  1. Add the helper from KTD1 next to `_wbc_human_turn_after` in `wb-continue.sh`.
  2. Use it in the Stop hook's armed-wait refusal (`wbch_stop`), in `wbch_release_check`'s ready/failed branch (in place of `stops_since_save`), and in the helper's final look before the respawn. The last one is the 18 Nov A2 gap.
  3. Remove `stops_since_save` from `WBC_FIELDS`, from the arm write and from the Stop snapshot, and update the header comments that describe it.
  4. Drop the "when it finishes, save again" release wording.
- **Patterns to follow:** `_wbc_used_beyond_launch` (jq over `turnOrigin` and `queued_command` lines); the existing R4/R8 "kept working" test blocks in `wb-continue-hook.test.sh`.
- **Test scenarios:**
  - A ready save followed by three cross-session-message turns: the release restarts (the 5 Dec case).
  - A ready save followed by one typed turn: refused with "the session kept working after the save; save again".
  - A typed turn, then a cross-session message as the last opener: refused (the last-opener gap).
  - A prompt queued while the save turn was still running, timestamped after `created`: refused.
  - An interrupted save turn (no Stop recorded for it) followed by one typed turn: refused (the old counter's -1 case).
  - An armed request with a background-task notification turn: still armed, not refused.
  - A ready save whose background work finished in a notification turn: the release restarts with no new save.
  - A turn typed between the helper's claim and its final look: the helper ends with the refusal, not a respawn.
- **Verification:** both suites pass, and `stops_since_save` no longer appears outside comments that record history.

### U2. Background work: name it, release past it, age it out

- **Goal:** a long-lived background task can't block a release for good, and an old armed request shows up for Jet.
- **Requirements:** R4, R5, R6 (KTD2, KTD3).
- **Dependencies:** U1.
- **Files:** `scripts/.config/scripts/tmux/wb-continue-hook.sh`, `scripts/.config/scripts/tmux/wb-continue.sh`, `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, `scripts/.config/scripts/tmux/tests/wb-picker-rows.test.sh`.
- **Approach:**
  1. In `wbch_stop`, store the descriptions of the running non-monitor tasks on the request, or the command when a task has no description. Clear them when nothing is running. Record pending scheduled jobs apart from background tasks, so the release can tell the two blockers apart.
  2. In `wbch_release_check`, when background tasks are the only blocker, record the wait time and print the reason with the task names and the "release again within 60 s" line. When a recorded wait is under 60 s old, skip the background-task check. A pending scheduled job still waits with "a scheduled job is pending" on every press.
  3. In the picker's row builder in `wb.sh`, for state `armed` only, compare `created` from the request against the age limit and show the ready mark when the request is older.
- **Patterns to follow:** the `Stop-background-work.json` fixture and the `CLEAN` / `ONLY_MONITOR` jq overrides in `wb-continue-hook.test.sh`; the builtins-only `row` read in `wb.sh`.
- **Test scenarios:**
  - A release with a running shell task named "make run": waits, and the message names "make run" and the 60 s second press.
  - A second release within 60 s: claims and restarts.
  - A second release after 60 s: waits again with a fresh window.
  - A second release within 60 s while text sits on the input line: still waits on the input line.
  - A second release within 60 s while a scheduled job is pending: still waits on the scheduled job.
  - Only a monitor running: the release goes through on the first press (unchanged).
  - A picker row for an armed request created 31 minutes ago: shows "ready to continue".
  - A picker row for an armed request created 5 minutes ago: no ready mark.
- **Verification:** the hook suite and `wb-picker-rows.test.sh` pass.

### U3. A typed turn resets the restart chain

- **Goal:** the cap only stops chains that no person has looked at.
- **Requirements:** R7 (KTD4).
- **Dependencies:** none.
- **Files:** `scripts/.config/scripts/tmux/wb-continue.sh`, `scripts/.config/scripts/tmux/tests/wb-continue.test.sh`.
- **Approach:** in `wbc_arm`, after reading `_wbc_chain_depth`, set the depth to 0 when the session's own transcript shows a typed prompt other than its pick-up launch. The launch prompt's request id must be available to the check. Read it from the transcript's first `/wb-resume --continue` prompt, or store it in the born marker if that is simpler.
- **Patterns to follow:** the existing chain-depth tests in `wb-continue.test.sh` (born marker set-up, `WB_CONTINUE_CHAIN_CAP`).
- **Test scenarios:**
  - A born session at depth 3 with no typed prompt: a session-written `/ce-code-review` goes to the ready list with the cap reason (unchanged).
  - A born session at depth 3 with one typed prompt after its launch: the same arm is armed, at depth 0 (the 4 Dec case).
  - A born session whose only human prompt is its own launch prompt: depth unchanged.
  - A typed prompt from a cron (`turnOrigin` "scheduled"): depth unchanged.
- **Verification:** `wb-continue.test.sh` passes.

### U4. Guide

- **Goal:** the guide states the new rules.
- **Requirements:** R1 to R7.
- **Dependencies:** U1, U2, U3.
- **Files:** `docs/guides/wb-continue.md`.
- **Approach:** update "When it waits, and when it refuses" for R1 to R5, the restart chain paragraph for R7, and the picker description for R6. Remove the "save again" advice for background work and the stops-counting caveat.
- **Test expectation:** none -- documentation only.
- **Verification:** no passage still says a release of a ready save is refused after background work, or that every turn end counts.

---

## Verification Contract

| Proof | Command or action | Applies to |
|---|---|---|
| Restart tests | `bash scripts/.config/scripts/tmux/tests/wb-continue.test.sh`, and the same for `wb-continue-hook`, `wb-continue-launch`, `wb-continue-hook-plugin` | U1, U2, U3 |
| Picker rows | `bash scripts/.config/scripts/tmux/tests/wb-picker-rows.test.sh` | U2 |
| No new failures elsewhere | the Docker suite from `scripts/.config/scripts/tmux/tests/Dockerfile`, compared file by file against a clean-tree run | all |
| Live proof | after merge and stow: a ready save released after a message from another session restarts; a pane running a server shows the task name on release and restarts on the second press | R1, R4, R5 |

---

## Definition of Done

- Every command in the first three Verification Contract rows passes, with no new failing file against the clean-tree baseline.
- The guide matches the new behaviour (U4).
- No abandoned experiment, unused helper or commented-out code is left in the diff.
- A draft PR is open with a "How to test" section built from the live proof row, and the coordinator has its number.
