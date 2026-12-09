---
title: Lane flow release at a stop stage - Plan
type: fix
date: 2026-12-09
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Lane flow release at a stop stage - Plan

## Goal Capsule

- **Objective:** when Jet passes a lane task's stopping stage, by typing `/wb-continue /<skill> …` or by releasing the waiting restart himself, the fresh session starts at the next stage and can carry out its command.
- **Means:** detect a stacked `/wb-continue` as typed (KTD1); a release at a stop stage, when no Claude session runs it, records the target stage a typed arm would (KTD2, KTD5).
- **Authority:** this plan, then `docs/guides/wb-continue.md` as the behaviour contract, then the existing tests.
- **Stop conditions:** stop and report if the stacked transcript shape (`stackedExpansion`, `stackedOriginalInput`, shared `promptId`) is missing from the real transcripts this plan cites, or if a release turns out to run with `CLAUDE_CODE_SESSION_ID` set from the tmux key or picker.
- **Execution profile:** bash in `scripts/.config/scripts/tmux/`, the shell suites in `scripts/.config/scripts/tmux/tests/`, one skill text edit. Branch `lane-flow-release-at-stop-stage`, one draft PR.
- **Who finishes:** `/ce-work`, then code review; the PR number goes to coordinator-44; Jet merges.

---

## Product Contract

### Summary

Two failures stop Jet from passing a stopping stage. A typed `/wb-continue /ce-work <plan>` is not recognised as typed, so it is refused as a session-written arm. A release of a refused request restarts the pane but never moves the stage, so the fresh session cannot `wb set` itself past the stop. This plan fixes both and stops `/wb-save` claiming Jet typed something he did not.

### Problem Frame

On 2026-12-08 a work-repo task sat at `plan-approved` on the lane track. Jet typed `/wb-continue /ce-work <plan path>`; the arm was refused with "stage plan-approved is a stopping stage; a restart from it waits for Jet". He released it; the fresh session got `/ce-work` but its `wb set … stage build` hit the guard in `wb.sh` that stops a session moving forward off a stop stage. Earlier the same day the same thing happened after Jet typed `/ce-work` directly and released a session-armed restart, and that session's save said Jet had typed `/wb-continue`.

### Key Decisions

- **A release at a stop stage is Jet's approval.** (session-settled: user-directed — chosen over refusing the release and asking Jet to type `/wb-continue`: the refusal text already says the restart "waits for Jet", so his release is that approval.) Governs R3, R4, R5.
- **A slash command Jet types directly is not approval.** (session-settled: user-approved — chosen over treating a typed listed command such as `/ce-work` as approval: the save and arm happen turns later and tying them back is fragile; the release covers the case.) Governs nothing; recorded under Scope Boundaries.

### Requirements

**Typed detection**

- R1. A `/wb-continue <instruction>` Jet types counts as typed even when the instruction itself starts with a slash command.
- R2. The recorded instruction is the full text Jet typed after `/wb-continue`, including the inner slash command (`/ce-work docs/plans/x.md`, not only the plan path).

**Release at a stop stage**

- R3. A release of any request (a plain `/wb-save` or a session arm) for a task whose track puts it at a stopping stage records the target stage a typed arm of the same command would, so the pick-up moves the stage.
- R4. Only a release run outside any Claude session (no `CLAUDE_CODE_SESSION_ID`) records the target; a release run from inside a Claude session restarts as today and moves nothing.
- R5. `release --all` (the picker's C) skips a request whose task sits at a stopping stage with no recorded target, and says nothing about it, like a request with no command.
- R6. The pick-up output tells the fresh session the stage moved on Jet's release, and only when the release is what recorded the target.

**Save honesty**

- R7. `/wb-save` says Jet typed or released something only when the session's own pick-up output says so (`typed by Jet` or `Jet released the restart`, printed for a plain save too), never from the session's own account. (Changed in review: the pick-up deletes the request, so `wb continue status` cannot be read after a restart.)

### Scope Boundaries

- A slash command Jet types directly at a stop stage (without `/wb-continue`) does not count as approval (see Key Decisions).
- No change to the `wb set` stop-stage guard in `wb.sh`; the pick-up writes the stage itself, as it does for a typed arm.
- Considered and not built: the release opening a run as a typed arm does. The existing hook test asserts a release opens no run, and a lane released this way pauses visibly at the chain cap of 3 as a ready request Jet can release; evidence that this pause costs real time would change the call.
- Considered and not built: refusing a release from inside a Claude session outright. R4 already keeps such a release from moving the stage, and refusing would break the existing `wb continue release` use from scripts; evidence of a session releasing its own restarts would change this.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Read the stacked shape from the transcript.** When the turn opener has `stackedExpansion: true`, look for the user line with the same `promptId` (the opener's `turnPromptId`), `origin.kind == "human"` and `<command-name>/wb-continue</command-name>`; take the instruction from its `stackedOriginalInput` minus the leading `/wb-continue `. The `<command-args>` on that line drops the inner command (in the real transcript the args held only the plan path), so it is not used. (session-settled: user-approved — chosen over leaving typed detection as is and relying on the release fix alone: the documented way past a stop stage never worked for a slash-command argument.) Governs R1, R2.
- KTD2. **Compute the target at claim time, inside the release.** In `wbch_release_one`, under the `continue-<stem>` lock where it claims the request, read `track:` and `stage:` from the request's task file (a staged `/wb-save` request records no track), and when the stage is a stop stage and `CLAUDE_CODE_SESSION_ID` is empty, call `_wbc_track_target <track> <stage> <command> 0`; write `track=`, `stage=` and `stage_by=release` with the claim. The pick-up then moves the stage through its existing path in `wbc_pickup`. (session-settled: user-directed — chosen over refusing the release: see Key Decisions.) Governs R3, R4.
- KTD4. **`--all` skips stop stages before the checks.** In `wbch_release_one` with `need=cmd`, return 2 (the silent skip) for a request whose task is at a stop stage and whose `stage` was not recorded by an arm.
- KTD5. **A release-written target is provenance-marked and never outlives its release.** A new field `stage_by` (in `WBC_FIELDS`, blanked by every fresh arm or stage) is `release` only when KTD2 wrote the target. Every release first blanks a target it finds with `stage_by=release` and then applies KTD2 afresh, so a helper that failed to start, or a later release from inside Claude, never carries an earlier approval forward. `wbc_pickup` prints the R6 line only when `stage_by=release`.

### Assumptions

- The tmux key and the picker run `wb continue release` with the tmux server's environment, which has no `CLAUDE_CODE_SESSION_ID`. If Jet's tmux server was started from inside a Claude session, his releases would not record the target; the guide will say so.

---

## Implementation Units

### U1. Typed detection for a stacked `/wb-continue`

- **Goal:** `_wbc_typed_info` sets `WBC_TYPED=1` and the full instruction for the stacked transcript shape.
- **Requirements:** R1, R2; KTD1.
- **Dependencies:** none.
- **Files:** `scripts/.config/scripts/tmux/wb-continue.sh`, `scripts/.config/scripts/tmux/tests/wb-continue.test.sh`.
- **Approach:**
  1. In `_wbc_typed_info`, after the human-turn check, when the opener is not a `/wb-continue` and carries `stackedExpansion: true`, find the matching line by `promptId` and read `stackedOriginalInput`.
  2. Strip the leading `/wb-continue` and following whitespace; anything that is not `/wb-continue` exactly (say `/wb-continue-pickup`) is not typed.
  3. The plain (non-stacked) path stays as it is.
- **Patterns to follow:** the existing jq-over-grep reads in `_wbc_last_opener` and `_wbc_used_beyond_launch`.
- **Test scenarios:**
  - The real two-line shape (a `/wb-continue` line with `stackedOriginalInput: "/wb-continue /ce-work docs/plans/p.md"` and no `turnOrigin`, then a `/compound-engineering:ce-work` line with `turnOrigin: human`, `stackedExpansion: true`, same `promptId`) on a lane task at `plan-approved`: arm is `armed`, `typed=1`, stage target `build`, instruction `/ce-work docs/plans/p.md`.
  - A stacked expansion whose `promptId` matches no `/wb-continue` line (a typed `/ce-work` on its own): not typed, arm refused at the stop stage.
  - A stacked `/wb-continue` line whose origin is not human: not typed.
  - The existing plain typed `/wb-continue` cases still pass unchanged.
- **Verification:** `wb-continue.test.sh` passes with the new cases.

### U2. Release at a stop stage records the target and opens the run

- **Goal:** Jet's release at a stopping stage moves the stage on pick-up; a session's release does not; `--all` skips it.
- **Requirements:** R3, R4, R5, R6; KTD2, KTD4, KTD5.
- **Dependencies:** none (independent of U1).
- **Files:** `scripts/.config/scripts/tmux/wb-continue-hook.sh`, `scripts/.config/scripts/tmux/wb-continue.sh` (pick-up line), `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`.
- **Approach:**
  1. In `wbch_release_one`, add the KTD4 skip next to the existing no-command skip.
  2. At the claim under the lock, clear any earlier release-written target and compute a fresh one per KTD2 and KTD5, passed with the `release` `wbc_set`.
  3. Add `stage_by` to `WBC_FIELDS`; `_wbc_make` writes it blank.
  4. In `wbc_pickup`, when `stage_by=release`, print one line after the track block: the stage moved to `<target>` on Jet's release.
- **Patterns to follow:** the typed-arm branch of `_wbc_make` (target computation); the `cmd` skip in `wbch_release_one`.
- **Test scenarios:**
  - The existing staged-save case at `plan-approved` ("a release of a ready request at plan-approved restarts it, and opens no run"), released with no session id: still restarts and opens no run, and now the task's stage is `build` and the pick-up output names the move.
  - A lane task at `plan-approved` with a session-armed `/ce-work docs/p.md` request (ready, stopping-stage reason), released with no session id: the stage becomes `build`.
  - The same release with `CLAUDE_CODE_SESSION_ID` set: the restart completes, the stage stays `plan-approved`, no run marker.
  - `release --all` with that request at `plan-approved`: not released, prints nothing for it, state stays `ready`.
  - A release at an auto stage (`build`) with a session-armed request: the arm's target stands, `stage_by` stays blank, and the pick-up output has no release line.
  - A request whose release recorded a target but whose helper failed to start (back to `ready`), released again with a session id: the earlier target is cleared and the stage does not move.
  - A release of an untracked task: unchanged.
- **Verification:** `wb-continue-hook.test.sh` passes with the new and changed cases.

### U3. Save honesty and the guide

- **Goal:** `/wb-save` never claims Jet typed or released something that the request does not record, and the guide describes the new release behaviour.
- **Requirements:** R7.
- **Dependencies:** U1, U2.
- **Files:** `claude/.claude/skills/wb-save/SKILL.md`, `docs/guides/wb-continue.md`.
- **Approach:**
  1. In the wb-save step that composes the entry, add one rule per R7.
  2. In the guide, update the table row for a session arm at a stopping stage and the release section: Jet's release at a stop stage moves the stage; a release from inside Claude does not; `C` skips such rows; note the tmux-environment assumption.
- **Test scenarios:** Test expectation: none -- prose only.
- **Verification:** the guide matches the behaviour U1 and U2 test.

---

## Verification Contract

| Suite | Covers |
|---|---|
| `scripts/.config/scripts/tmux/tests/wb-continue.test.sh` | U1, and no regression in arm and pick-up |
| `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh` | U2, and no regression in release and the helper |
| `scripts/.config/scripts/tmux/tests/wb-continue-launch.test.sh` | no regression in launch |

Run each suite on its own, one after another, never in parallel. `shellcheck` on the two changed scripts stays clean.

## Definition of Done

- Every R1-R7 has a passing test or, for R7, the skill rule in place.
- All three suites pass; shellcheck clean.
- No experimental or dead code left from abandoned attempts.
- A draft PR is open and its number, the suites run and their results, and any open findings are sent to coordinator-44.
