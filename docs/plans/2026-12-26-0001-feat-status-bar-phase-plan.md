---
title: Show each session's plan, work or review phase in the status bar - Plan
type: feat
date: 2026-12-26
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Show each session's plan, work or review phase in the status bar - Plan

## Goal Capsule

- Objective: Jet can tell from the tmux status bar whether the session he is in is in plan, work or review, whichever track its task is on, or with no track at all.
- Means: each track stage names its phase, a small shell helper turns a task into a phase, and the status segment draws all three phases with the current one highlighted (KTD1, KTD2).
- Authority: the task's decision "Status bar phase: direction and mapping" (2026-12-26), then this plan.
- Stop conditions: the work turns out to need a wb-store change, or a stage fits none of the three phases.
- Ships as one PR to `development`, ready for review. Merge is Jet's.

## Product Contract

### Summary

The segment gains `plan ▸ work ▸ review` between the track name and the stage. A task with no track, which shows nothing today, gets the same three words from its status.

### Problem Frame

The segment prints the track's own stage name (`lane · design`, `known-fix · review-loop`), which doesn't map to a phase at a glance. It prints nothing for a session whose task has no track, such as the coordinator and the li-notes sessions.

### Key Decisions

- **Phase from status when there is no track** (session-settled: user-approved — chosen over reading `reviewed:` or `plan:`: tasks still being built already carry a review date). Governs R3. A stopgap until every task has a track.
- **`paused` and `done` mean the same on a track as off it** (session-settled: user-approved — chosen over showing the last stage's phase: a finished task would read `waiting: you`). Governs R6.
- **Every stage after the build is review, `fix-rebase` included** (session-settled: user-approved — chosen over calling `fix-rebase` work: it answers review comments). Governs R2.

### Requirements

- R1. The segment reads `<track> · plan ▸ work ▸ review · <stage>`, then `waiting: you` and the PR state as today. The current phase is highlighted and the other two are dimmed.
- R2. On a track, the phase comes from the stage. Plan: `intake`, `research`, `design`, `design-plan`, `plan`, `plan-approved`. Work: `build`. Review: `review-loop`, `cut-stack`, `summary`, `draft-pr`, `jet-review`, `fix-rebase`, `merge`. An old stage id takes the phase of the stage that replaced it.
- R3. With no track, `prospective` and `planned` are plan, `doing` is work and `review` is review.
- R4. When a tracked task's phase can't be read (no `wb-store`, an unknown track or stage), nothing is highlighted and no error shows. It never falls back to the status, which would show a task in design as work.
- R5. The coordinator view (`dotfiles--coordinator-view`) can get a task's phase from the same helper.
- R6. With or without a track, a `paused` task highlights nothing and adds `· paused`, and a `done` task prints nothing.

### Scope Boundaries

Not doing: an explore track, changes to wb-store, the coordinator popup, or changes to track files beyond the phase setting.

## Planning Contract

### Key Technical Decisions

- KTD1. **The phase is a `phase:` setting in each `stages/<id>.md`** (session-settled: user-approved — chosen over a stage list in shell: a new stage then carries its own phase). `wb-store track show` already prints any setting it doesn't know as `fact <stage> phase <value>`, checked with the installed binary.
- KTD2. **One sourced helper, `lib-phase.sh`, holds the lookup** (session-settled: user-approved — chosen over a phase field in wb-store's list JSON: that needs a second PR, and this script can't call `wb ls`). `wb_phase <status> <track> <stage> <track records>` prints `plan`, `work`, `review` or nothing. It takes the records as text, so the segment still runs `wb-store` once per refresh.
- KTD3. **The segment sources the helper beside its own real path** (`readlink -f`, as it does for the tracks directory). Scripts are linked one by one, so a new file has no link until the next re-stow.
- KTD4. **wb-store doesn't validate `phase:`**, so a test checks every shipped stage file.
- KTD5. **`status-right-length` goes from 100 to 140.** tmux cuts the right side at that width and this segment comes last. The longest live session name takes 51 columns before the segment, which needs up to about 75 with the phases.

## Implementation Units

### U1. Phase setting and lookup helper

- Goal: every shipped stage names its phase, and one function returns a task's phase.
- Requirements: R2, R3, R4, R5, R6 (KTD1, KTD2, KTD4)
- Files: `claude/.claude/skills/track/stages/*.md`, `scripts/.config/scripts/tmux/lib-phase.sh` (new), `scripts/.config/scripts/tmux/tests/wb-status-task.test.sh`, `docs/guides/tracks.md`
- Approach: add `phase:` to the 14 stage files. Resolve old stage ids from the `alias` records, with a current id winning over an alias. Add `phase` to the guide's table of stage settings.
- Test scenarios:
  - Every file in `stages/` has exactly one `phase:`, and it is plan, work or review.
  - U2's scenarios cover the lookup through the segment.
- Verification: the test fails when a `phase:` line is removed from a stage file.

### U2. The three phases in the segment

- Goal: the status bar shows the phase for every session whose task isn't done.
- Requirements: R1, R3, R4, R6 (KTD2, KTD3, KTD5)
- Dependencies: U1
- Files: `scripts/.config/scripts/tmux/wb-status-task.sh`, `scripts/.config/scripts/tmux/tests/wb-status-task.test.sh`, `tmux/.config/tmux/tmux.conf`, `docs/guides/status-bar.md`
- Approach: run `track show` once and use its records for both the phase and the stop mark. Drop the early exit for a task with no track. Highlight with a bold theme colour other than the track's yellow, and restore the bar's own text colour afterwards. Set the width beside the line that adds the segment.
- Test scenarios:
  - A tracked task at `design-plan`, `build` and `merge` highlights plan, work and review in turn, with stage, `waiting: you` and PR state unchanged.
  - An old stage id highlights the phase of the stage that replaced it.
  - No track: each of `prospective`, `planned`, `doing` and `review` highlights its phase.
  - `paused` and `done`, each with and without a track: `paused` highlights nothing and says so while keeping the stage, and `done` prints nothing, even at a stop stage.
  - No track with a cached PR: the PR state follows the phases.
  - A missing `wb-store` and an unknown track each highlight nothing, print no error and exit 0.
  - The script run through a symlink from another directory still finds the helper.
- Verification: run the segment against every live tmux session and compare each with its task file. Add the longest result to its session's own part of the bar and confirm the total is under 140 columns, and that left side, window list and right side together fit the attached terminal.

## Verification Contract

- `bash scripts/.config/scripts/tmux/tests/wb-status-task.test.sh` covers R1 to R4 and R6.
- `bash scripts/.config/scripts/tmux/tests/wb-track.test.sh` shows the new setting leaves the shipped tracks readable.
- `shellcheck` is clean on the two scripts.

## Definition of Done

- Each requirement holds, and both suites pass.
- Every live session whose task isn't done shows its phase, except a paused one, which says so instead (R6).
- Both guides describe the phases, and no abandoned code is left in the diff.
