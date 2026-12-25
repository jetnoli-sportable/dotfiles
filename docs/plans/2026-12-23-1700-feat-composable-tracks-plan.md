---
title: Composable tracks, fewer interruptions, capped review rounds - Plan
type: feat
date: 2026-12-23
topic: lane-core
execution: code
---

# Composable tracks, fewer interruptions, capped review rounds - Plan

## Goal Capsule

- **Objective:** a long run stops only when Jet is needed, and adding a track means writing one short list.
- **Authority:** the design record in the task's dossier (`dossiers/dotfiles--lane-core/design-record.md`), then the requirements here, then the technical decisions. A unit overrides none of them.
- **Shape:** eight PRs. U1 is in `wb-store`; U2 to U8 are stacked in dotfiles. Test-first in each.
- **Not doing:** the `standard` track, a coordinator review loop, a general loop engine, a looping badge, the haircut comment-bar change, checking the ID chain only once, dropping Mermaid.
- **Stop when:** a choice would change a requirement, a line in "Not doing" or a key decision below, or one of the safety stops applies.

## Product Contract

### Requirements

- R1. `wb-store` is the only program that reads and assembles tracks; `wb`, the restart script and the status bar ask it. (DD23)
- R2. A stage is one file holding its instructions, its facts and its settings with defaults. A track is an ordered list of stages that may override settings. Adding a track needs no code change. (DD23)
- R3. Behaviour now tied to the names `lane` and `fix` (code-writing stages, the ID-chain check, the approved-plan stamp, where planning ends, stage mapping on a track switch) comes from stage or track facts. (DD23)
- R4. `full` replaces `lane` and `quick` replaces `fix`. The old names still work, and existing records and stage ids still parse. (DD32, DI3)
- R5. `known-fix` runs intake, build, the review stages, draft-pr, merge, with no design or plan. Its brief names the cause, the fix and done-when. A wrong direction moves the task to `quick` at `design-plan`. (DD33, DD22)
- R6. The execution summary is published at intake and the three stops. No stage move or walkthrough step is refused over an unpublished page. (DD19, DD29)
- R7. `wb friction` and `retro.py` are gone; `stages.log` stays. (DD20)
- R8. The Findings line is shorter, PR order has one record, and `quick` and `known-fix` don't load all of `records.md`. Old lines still parse. (DD15, DI3)
- R9. One fresh session runs a round: haircut, review, fixes. Another round starts only while the review reported a P0 or P1, up to 4 rounds on `full` and 3 on `quick` and `known-fix`. (DD5, DD6, DD17, DD26, DA1)
- R10. When the last round still finds a P0 or P1, it is fixed, the tests run, and the next stop says it was not re-reviewed. (DD17)
- R11. A session that wrote code before its review cannot stamp that review; the stamp is written before the round's own fixes start. (DI1, DD26, DD27)
- R12. Each review gets the plan (or the brief when there is none) and the Not doing lines, and reports what is missing or was never asked for. (DD2, DD25)
- R13. A run stops for a changed requirement, scope line or key decision. It makes and flags any other reversible choice. The safety stops and the three stops on `full` stay, and merge is Jet's. (DD7, DD13, DD16, DD24, DI2)
- R14. When a question interrupts a build, units that don't depend on the answer finish first. (DD8)
- R15. Every build prompt says to make the minimal change. (DD2)
- R16. On a tracked task the plan haircut and a separate gaps reviewer run in parallel on the written plan. Cuts touching no `(asked)` item are applied and listed; everything else is asked. (DD11, DD18, DD22)
- R17. `pragmatic-review` is gone, and `grilling`'s review still works. (DD1)
- R18. A lesson comes only from a failed test, an accepted finding, a correction from Jet or a step that slowed or misled the run, and goes to a hook or lint, a test, a skill edit or a decision, or is dropped. A work-repo lesson about a skill becomes a task. (DD9, DD20, DD28)
- R19. Each `learnings.md` holds at most 10 entries, checked by a test, and `weekly-review` clears them. (DD10)
- R20. Terms settled at intake go into the design record's Vocabulary. (DD12)
- R21. The track has its own colour in the tmux status bar, and a task can't have a track and no stage. (DD3)
- R22. When a run stops for Jet it prints one line on haircut, review rounds and tests, built from saved reports and the recorded test exit code. It never blocks. (DD2, DD21, DD30)
- R23. Intake checks the task's size and whether the proposed track fits. (DD2)

## Planning Contract

### Key Technical Decisions

- KTD1. **`wb-store track show <name>`** prints the assembled track as the tab-separated `cap` and `stage` records `_wb_track_parse` prints today, plus facts and settings. `wb.sh` keeps its `wb_track_*` functions as thin callers, so their users don't change.
- KTD2. **Layout** under the `track` skill: `stages/<id>.md`, `tracks/<name>.md`, and one `shared.md` for permissions, stop conditions and turn endings. A track adds only its own extra lines.
- KTD3. **Old names are data:** a track lists its old names, a stage lists the ids it replaced. `haircut`, `review` and `fix` resolve to `review-loop` once U5 lands.
- KTD4. **Restart cap becomes a number** where needed. `known-fix` needs 4: one build and three rounds. `quick` needs 5, so a task that moved there after a wrong `known-fix` build still gets its three rounds. `full` keeps `none`.
- KTD5. **A missing or failing `wb-store` stops a stage move** with an error naming it. The status bar shows nothing rather than an error.
- KTD6. **The approved-plan hash stays a warning.** Stopping rules are stage notes, not a gate.

## Implementation Units

### U1. `wb-store` assembles tracks

- **Repo:** `wb-store`, own branch and PR. **Requirements:** R1, R2, R3, R4
- **Files:** `internal/store/track.go`, `track_test.go`, a new command in `cmd/wb-store/`, README.
- Reads both the new layout and today's single-file tracks. Replaces the `planStage` name map with a fact, keeping it as the fallback for old files.
- **Proof:** output for today's `lane` and `fix` equals `_wb_track_parse`'s, recorded as fixtures first.

### U2. Dotfiles uses it, with stage files

- **Requirements:** R1, R2, R3. **Depends on:** U1 merged and installed. Until then, tests may use a binary built from U1's branch.
- **Files:** `wb.sh`, `wb-continue.sh`, `wb-status-task.sh`, `skills/track/`, the track fixtures and the 10 test files that use them, `docs/guides/tracks.md`.
- Moves `lane` and `fix` to stage files with no behaviour change, then deletes the bash parser and the awk copy.

### U3. `full`, `quick`, `known-fix`

- **Requirements:** R4, R5, R20, R23. **Depends on:** U2
- **Files:** `skills/track/`, `quick-wins/SKILL.md`, `verify-plan` template, `wb.sh` switch mapping, docs.
- `known-fix` uses the existing haircut and review stages until U5.

### U4. Cuts

- **Requirements:** R6, R7, R8. **Depends on:** U3
- **Files:** `wb.sh` (page check, `summary-check`, `friction`), `execution-summary.py`, `verify-plan.py`, `retro.py`, `records.md`, and their tests.

### U5. Rounds and stopping rules

- **Requirements:** R9, R10, R11, R12, R13, R14, R15. **Depends on:** U4
- Start with a fixture test that a stage can restart into itself; so far this was only read in the code. If it can't, stop and say so.
- **Files:** `stages/review-loop.md`, `wb-continue.sh`, `wb.sh` (fresh-review check), `haircut-gate-hook.sh`, `shared.md`, build notes.

### U6. Plan haircut

- **Requirements:** R16, R17. **Depends on:** U5
- **Files:** `haircut/`, `grilling/SKILL.md`, `grilling-skill.test.sh`, `pragmatic-review/` (removed), `.gitignore`, `_lib/mdpage.py`, READMEs and guides.
- Move `sizing-test.md` and `sequencing-checks.md` to `haircut/references/` before removing the skill. Check whether `build-page.py` and the ignored business-keys file have other users first.

### U7. Learnings

- **Requirements:** R18, R19. **Depends on:** U6
- **Files:** the `learnings.md` files in `decide`, `quick-wins` and `verify-plan`, `weekly-review/`, a cap test.
- Count entries before trimming. Route each removed entry; list the dropped ones in the PR.

### U8. Status

- **Requirements:** R21, R22. **Depends on:** U7
- **Files:** `wb-status-task.sh`, tmux config, `wb.sh` (`wb set track` fills a blank stage), stop-stage notes.

## Verification Contract

- Every PR runs the suites it touches: `scripts/.config/scripts/tmux/tests/*.test.sh`, the track, grilling and `verify-plan` skill tests, and `go test -p 4 ./...` in `wb-store`.
- Run the `lane` compatibility checks on a copy of `dotfiles--system-diff-view`'s records. Never edit that task.

<!-- verify-plan:begin -->
## Verification

Generated from verify.json by `verify-plan.py render`. Change verify.json and render again; do not edit this section by hand.

### Tests

- **T1** [integration, built] Assembled lane and fix match the bash parser (R1, R2)
- **T2** [integration, built] A new track needs only a file (R2, R3)
- **T3** [integration, built] wb gates follow facts (R1, R3)
- **T4** [integration, built] Old track names and stage ids resolve (R4)
- **T5** [integration, built] known-fix runs and moves to quick (R5)
- **T6** [integration, built] No refusal over a stale page (R6)
- **T7** [integration, built] Removed commands and skill leave no callers (R7, R17)
- **T8** [integration, built] Short and old records both parse (R8)
- **T9** [integration, built] Rounds repeat and stop (R9, R10)
- **T10** [integration, built] A writer can't stamp its own review (R11)
- **T11** [integration, built] Stage notes carry the agreed rules (R12, R13, R14, R15, R16, R18, R20, R23)
- **T12** [integration, built] Learnings stay under the cap (R19)
- **T13** [integration, built] Status bar colour and filled stage (R21)
- **T14** [integration, built] Status line at a stop (R22)

### Walkthrough

1. **S1** wb-store suite: go test -p 4 ./... (R1, R2, R3, R4)
2. **S2** wb suites: for t in scripts/.config/scripts/tmux/tests/*.test.sh; do bash "$t" || echo "FAIL $t"; done (R4, R5, R6, R9, R11, R21, R22)
3. **S3** Skill suites: find claude/.claude/skills -name "*.test.sh" -exec bash {} \; (R8, R12, R13, R16, R17, R19)
<!-- verify-plan:end -->

## Definition of Done

- Every requirement has a passing test or a passed walkthrough step.
- No code outside track and stage files depends on a track's name.
- PRs are open and ready for review, `wb-store` first. Merge is Jet's.

## Risks

- **Install order:** merging U2 before U1 is installed stops stage moves on every tracked task. U2's PR says so at the top.
- **A live `lane` run:** `dotfiles--system-diff-view` picks up each change as it merges. R4's tests cover its stage ids.

### Plan changes

- 2026-12-24 01:52 | Raised the restart cap of `quick` from 4 to 5, so a task moved over from `known-fix` can start its third review round by itself (KTD4; approved by Jet in chat) | R9
- 2026-12-24 22:33 | A round's session may add only haircut commits before its review, and a session with no line in `reviews.log` is held to the last one; both came from the second review (approved by Jet in chat) | R11
- 2026-12-24 22:33 | In a review round, `wb reviewed` refuses a session with no review of its own on record (approved by Jet in chat) | R11
- 2026-12-24 22:33 | Once a task has reached a stop, only Jet switches its track, also after a move back before the stop (approved by Jet in chat) | R13
- 2026-12-24 22:33 | `fix-rebase` answers PR comments in chat, with replies for Jet to post, and never replies on the PR (approved by Jet in chat) | U2
- 2026-12-25 15:57 | The gate reads git's log of each of the task's worktrees instead of comparing the stack's branch tips; a commit made from another worktree is not seen (approved by Jet in chat) | R11
- 2026-12-25 15:57 | A session can't review once code was committed in the task's worktrees after it started, at any stage (approved by Jet in chat) | R11
- 2026-12-25 15:57 | Jet's own `wb set <task> stage review-loop` starts a round, also when the task is already there (approved by Jet in chat) | R11
