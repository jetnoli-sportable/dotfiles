---
title: Lane flow and tracks - Plan
type: feat
date: 2026-12-02
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Lane flow and tracks - Plan

**Target repo:** dotfiles. U9 also edits `README.md` in the task store repo (`~/code/tasks`), named there as "the task store README".

## Goal Capsule

- **Objective:** once Jet approves a plan, a big batch of work reaches his review without him releasing a restart, repeating a permission or answering a question the decisions already answer. A small fix reaches its draft PR the same way.
- **Means:** a per-task track with ordered stages that `wb continue` reads (KTD1 to KTD6), a `/track` skill that carries each stage's instructions (KTD7), and an execution summary page generated from the task's records (KTD8).
- **Authority:** the decision records in the task store dossier `dotfiles--lane-flow/decisions/` win over this plan on product behaviour. This plan wins on mechanism.
- **Stop conditions:** stop and ask Jet when a unit needs a new `wb` verb, a change to the Go store reader, or a change to the checks listed in R9.
- **Execution profile:** bash and skill prose in dotfiles, one Python generator, tests first for every bash unit.
- **Who finishes:** the build session opens a draft PR. Jet merges, the coordinator session stows, and Jet then runs the line-of-scrimmage lane on the new flow.

---

## Product Contract

### Summary

A task gets a `track:` and a `stage:`. A track definition lists the stages in order, marks the ones that stop for Jet, names the restart commands each stage allows, and carries the standing permissions. `wb continue` uses the definition to decide which restart may run by itself. A lane that Jet has opened runs without the restart cap and stops only at a stopping stage, a stop condition or when it makes no progress. Two tracks ship: Lane and Fix. At Jet's review the lane shows one generated page of what it did.

### Problem Frame

Across the three state-layer lanes, 29 November to 2 December, Jet released 35 of 35 restarts by hand, re-granted commit and push permission in chat several times, and answered "go ahead?" 21 times in one lane after saying yes. The decisions existed as files. Fresh sessions did not apply them, because nothing told a new session which stage it was in or what it was allowed to do. The restart cap of 3 (dotfiles #198) reduces the releases and does not remove them: a lane with 8 stage boundaries still waits for Jet twice.

### Key Decisions

- **A track field and a stage field, defaults in the track definition.** (session-settled: user-approved — chosen over a per-task charter section: one definition per track means a task records only where it differs.) Governs R1, R2, R3.
- **No restart cap past plan approval, with a no-progress brake.** (session-settled: user-approved — chosen over keeping the cap of 3: a cap is a count and gives Jet a release every fourth restart, a brake catches a session that gets nowhere.) Governs R5, R7.
- **Needs-you only at stopping stages and stop conditions.** (session-settled: user-approved — chosen over a Needs-you line every turn: the every-turn rule turned "what next?" into an ask.) Governs R12.
- **Commit, push and draft PRs are always allowed; merge is Jet's.** (session-settled: user-directed — chosen over approval per PR: the permission lived in chat and was re-asked after every compaction.) Governs R13.
- **Claude Code allows plain commit, push and draft PR creation.** (session-settled: user-directed — chosen over relying on each session's permission mode: Jet judged all three safer than the lease-push rule already allowed.) Governs R13.
- **Fix now or follow up is judged by `ce-pov` against five conditions.** (session-settled: user-directed — chosen over asking Jet per finding: a planned lane runs to completion and findings are discussed at the end.) Governs R15.
- **The line-of-scrimmage lane run is the verification, with no `/verify-plan` document.** (session-settled: user-directed — chosen over a `/verify-plan` walkthrough with a Fix-track run: the lane is at plan approval now and exercises the whole flow.) Governs the Verification Contract.

### Requirements

**Plumbing**

- R1. A task records its track and its stage and reads them back. `wb set` refuses a track with no definition and a stage the task's track does not list.
- R2. Task files that still carry `path:` load as before. New task files are not given a `path:` line, and `wb set` no longer accepts the field.
- R3. The pick-up of a restart prints the task's track, its stage, the track's permissions and the task's own overrides. A plain `/wb-resume` reports the same.
- R4. The task store README has one line relating track and stage to rung, version and outcome.

**Restarts**

- R5. After Jet opens a run on a lane, its session-written restarts are not stopped by the restart cap and do not wait because Jet is looking at the pane.
- R6. A task with no track, a Fix task, and a lane Jet has not opened keep the cap of 3.
- R7. An open run stops, with the reason "no progress", when two restarts in a row leave the stage and every branch tip of the task unchanged.
- R8. On a tracked task, a session-written restart runs by itself only when its command is one the definition allows for the current stage or for the stage directly after it. When the restart happens, `wb continue` moves the task's stage to the stage the command belongs to.
- R9. Every existing wait and refusal still applies on a tracked task: background work, a scheduled job, an open `/decide` surface, text on the input line, a moved branch, a changed tree, a turn Jet opened after the save, the 30-minute age limit, shadow mode and the off switch.
- R10. Only a `/wb-continue` that Jet typed, on a lane sitting at a stopping stage, opens a run. A session cannot open one, and a release from the picker does not.
- R11. A run closes when the lane reaches its next stopping stage, when the task's track changes, and when the task is done.

**Tracks**

- R12. On a tracked task, a turn that ends between stopping stages closes with `**Nothing needed.** Continuing into <stage>.` A `**Needs you:**` line appears only at a stopping stage or a stop condition, and its items reuse the labels of the explanation above them.
- R13. On a tracked task the session commits, pushes and opens draft PRs without asking, and never merges.
- R14. The Lane and Fix definitions list the agreed stages in order with their stopping stages. Lane: plan approved, build, draft PRs, haircut, review, fix findings, fix-now test, cut the stack, summary, Jet's review, fix and rebase, merge. Fix: build, haircut, review, draft PR, merge. Lane stops at plan approved, Jet's review and merge. Fix stops at merge.
- R15. After the review findings are fixed, `ce-pov` judges each remaining finding. It is fixed now when the direction is clear with no design choice, and it is well scoped, small, low risk and does not affect other work. Any other finding is parked with a task.
- R16. A follow-up found on a tracked task is parked without asking.

**Page**

- R17. The execution summary page is generated from the task's records and regenerates byte-identical from the same records. It shows what was built per unit, each default applied with its decision, each finding fixed, fixed now or parked, and every PR in merge order with its state and extended description.

### Acceptance Examples

- AE1. **Covers R5, R8, R10.** Given a lane task at `plan-approved`, when Jet types `/wb-continue /ce-work docs/plans/x-plan.md`, the request is armed, a run opens, and the stage becomes `build` when the fresh session picks up. When the build session has opened its draft PRs, set the stage to `draft-prs` and armed `/haircut` at chain depth 3, the request is armed and the stage becomes `haircut` at the pick-up.
- AE2. **Covers R6, R10.** Given a lane task at `plan-approved` and no typed turn, when the session arms `/ce-work docs/plans/x-plan.md` itself, the request waits in the ready list and no run opens.
- AE3. **Covers R7.** Given an open run at `review`, when three sessions in a row arm `/track review` with no new commit, the first two are armed and the third waits in the ready list with "no progress".
- AE4. **Covers R8, R11.** Given an open run at `summary`, when the session sets the stage to `jet-review`, the run closes. A later session-written arm waits in the ready list with "stopping stage".
- AE5. **Covers R8.** Given an open run at `haircut`, when the session arms `/ce-code-review apply:local`, the request waits in the ready list with the existing read-only review reason, and the stage stays `haircut`.

### Scope Boundaries

- The Research and Design tracks are out. Research is next, Design follows the first lane run.
- The shape step, the Design exit check and the mutation-testing trial stay by hand.
- Of the four foundational pages, only the execution summary gets a generator. The verify guide exists, and the design and plan pages stay hand-made.

**Considered and not built**

- A total restart budget for an open run. Jet chose no cap, and a budget would bring back the release it removes. Evidence that would change this: a run that commits each restart without advancing.
- Enforced stage order in `wb set stage`. A restart moves the stage one step at a time (R8), and a wrong hand-set stage only sends the next restart to the ready list.
- Tying approval to a hash of the plan file. Jet's typed command already names the plan.
- A guard that stops a session writing the run marker file. The born markers and requests in the same state directory have the same exposure, and the design defends against drift, not a hostile session.

#### Deferred to Follow-Up Work

- The Go store reader (`~/code/wb-store`) still parses `path` and shows neither new field. Showing track and stage on the task page goes to the wb-after-v1 task.
- A summary that spans several tasks of one family. This version reads one task.
- `day_end.py` has no handling for a Nothing-needed line. It is unchanged by this plan.

### Open Questions

- Deferred to the lane run: whether lane sessions meet any permission prompt the U10 allow entries do not cover.
- Deferred to the lane run: whether the 30-minute age limit (R9) sends a long stage to the ready list while it waits on subagents. If it does, the fix is a follow-up, not part of this plan.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **One markdown file per track, in the `/track` skill, read by bash and by the skill.** The files are `claude/.claude/skills/track/tracks/lane.md` and `fix.md`. Bash finds the directory at `WB_TRACKS_DIR`, then `~/.claude/skills/track/tracks`, then the repo-relative path, the same fallback `wb.sh` uses for the decide skill's script. Each file has six fixed sections. `## Settings` holds `cap: none` or `cap: default`. `## Stages` holds one line per stage as `- <id> | stop` or `- <id> | auto | <command>, <command>`. `## Permissions` holds bullets printed verbatim. `## Stop conditions` holds bullets printed verbatim. `## Turn endings` holds the ending rule of R12 and KTD9, printed verbatim. `## Stage notes` holds a `### <id>` block per stage for the skill. A stage with no command continues in the same session. A missing or unparseable definition fails closed: `wb set` refuses and an arm goes to the ready list. Chosen over a list file beside the scripts because the skill needs the stage notes and one file cannot drift from itself.
- KTD2. **Commands in a definition are slash-command names, and argument checks stay where they are.** `/ce-work`, `/haircut` and the review commands keep the argument rules of `_wbc_auto_class` and `_wbc_review_class`. `/track` is accepted for any auto stage that lists it and must be followed by exactly that stage's id. A command is accepted when it belongs to the task's current stage or to the stage directly after it. Governs R8.
- KTD3. **Frontmatter is not the trust anchor for an open run.** The owning session can run `wb set` on its own task, so `stage:` alone cannot lift the cap. A run is open when a run marker file exists at `wb/continue/run/<stem>` in the state directory. Only the arm path writes it, and only when `typed=1`, the track's `cap` is `none`, and the task's stage is a stop stage. Unknown or unreadable input counts as not typed, as today. Governs R5, R10.
- KTD4. **Both cap checks read the same helper.** `_wbc_make` and `wbch_stop` each call one function that answers "is a run open for this task" from the run marker and the definition's `cap`. The Stop hook also skips its "Jet is looking at the pane" check when the answer is yes. The input-line check stays, so a restart never replaces a pane Jet is typing in. Governs R5, R6.
- KTD5. **The brake counts restarts, not arms, and reads every tip the task has.** The run marker holds the last arming session id, a progress value and a stall count. The progress value is the request's target stage plus the branch tips of the task's `worktree:` and each entry of its `worktrees:` field. A session-written arm from a new session compares the progress value: equal adds one stall, different resets to zero. A second arm from the same session changes nothing. Two stalls send the request to the ready list. A typed arm resets the count. Governs R7.
- KTD6. **The pick-up advances the stage, and the session sets it by hand only for a stage that shares a session.** The arm records the stage its command belongs to as the request's target stage. For a typed arm at a stop stage whose command belongs to no stage, the target is the next stage in the definition. `wbc_pickup`, which already holds the task lock, writes the target into `stage:`. A request that ends in the ready list and is never released therefore leaves the stage alone. `wb set <task> stage <stop stage>` and any change of `track` remove the run marker after `cmd_set` releases the task lock, through a helper that takes `continue-<stem>` by itself, so the lock order stays continue then task. `wb done` removes the marker with the request files. Governs R8, R11.
- KTD7. **A `/track` skill holds the stage instructions and the record formats.** `/track <stage>` reads the task's definition and carries out that stage's notes. The skill must be model-invocable, because a fresh session carries out the pick-up's command through the Skill tool. Governs R12 to R16.
- KTD8. **The lane writes its own records with `wb append`, and the generator reads files, not the Go reader.** No record of units built or findings fixed exists today, and a review's output lives in a temporary folder. The lane appends one line per unit under `## Built`, one line per finding under `## Findings`, and the PR order under `## Merge order` in the task file. Defaults are decision records whose first body line is `Default taken.`, which `wb decision --default` already writes. Follow-ups are the existing open-item records. PR state and the extended descriptions sit in `summary/prs.json` in the task's dossier, written by the session from `gh` or `pgh`. The generator is stdlib Python, makes no network call and writes `execution-summary.html` into the dossier. Governs R17.
- KTD9. **The turn-ending text keeps the exact `**Nothing needed.**` token.** The decision record words it "Nothing needed — continuing into X". The Go ask classifier counts a reply as nothing only when the last line holds the exact string `**Nothing needed.**`, so the planned text is `**Nothing needed.** Continuing into <stage>.` Conflict call-out: this differs in punctuation from the recorded wording and keeps its meaning. The rules-and-memories reset relayed the form `**Nothing needed — continuing into <stage>.**`, which fails the same test, so the track carries the form above. Governs R12.
- KTD11. **Track rules live in the track, not the global CLAUDE.md.** The lean global file (dotfiles PR #199, from the rules-and-memories reset) drops every track-specific rule: the stopping stages, the stop conditions, the lane's turn ending and the post-review flow. The track definition carries them, and the pick-up prints them (U5), so a fresh session reads them without a global rule. This plan does not edit `claude/.claude/CLAUDE.md`, which keeps it clear of that PR. Governs R12, R13, R15.
- KTD10. **`path` leaves the bash side only.** The allowlist, the seeding and the batch key list drop it, and existing values stay in the 34 files that have one. No new verb is added: `track` and `stage` join `WB_SET_FIELDS`. Governs R1, R2.

### High-Level Technical Design

The arm decision for a session-written restart on a tracked task:

```mermaid
flowchart TB
  A[session-written arm] --> B{task has a track?}
  B -->|no| C[today's fixed list and cap of 3]
  B -->|yes| D{definition readable and stage listed?}
  D -->|no| R[ready list, with the reason]
  D -->|yes| E{command belongs to the current stage or the next one, and that stage is auto?}
  E -->|no| R
  E -->|yes| F[record that stage as the request's target]
  F --> G{run open?}
  G -->|no| H{chain depth at the cap?}
  H -->|yes| R
  H -->|no| K
  G -->|yes| I{two stalls in a row?}
  I -->|yes| R
  I -->|no| K[existing branch and tree checks]
  K --> L[armed]
  L --> M[pick-up writes the target stage]
```

The life of a run on the lane track:

```mermaid
stateDiagram-v2
  [*] --> PlanApproved
  PlanApproved --> Open: Jet types /wb-continue
  Open --> Open: restart with progress, or one stall
  Open --> ReadyList: two stalls, or a stop condition
  ReadyList --> Open: Jet types /wb-continue
  Open --> JetReview: stage set to jet-review
  JetReview --> Open: Jet types /wb-continue
  Open --> Merge: stage set to merge
  Merge --> [*]: wb done
```

### Output Structure

```
claude/.claude/skills/track/
  SKILL.md
  tracks/lane.md
  tracks/fix.md
  scripts/execution-summary.py
  scripts/execution-summary.test.sh
  fixtures/summary-task/        a fixture task file and dossier
```

### Assumptions

- A lane is one task. Its extra repos are listed in the task's `worktrees:` field.
- The line-of-scrimmage lane's sessions are restarted after the stow, so they load the changed hook and skills.
- A Fix task is started in a session Jet opened, so build, haircut and review fit inside the cap of 3 and the draft PR is opened in the review session.

### Risks

- **The words "stage" and "lane" already have other meanings.** `wb continue stage` is a verb and `lanes-check.sh` is about weekend runs. The docs unit names both collisions once in the guide.
- **A stale run marker.** A marker left after a crash keeps the cap lifted for that task. R11 removes it on the three normal exits, and the guide gives the one-line manual removal.
- **Existing tests pin reason strings and the `wb set` field list.** U2 and U3 change `wb-help.test.sh` and keep every existing reason string for untracked tasks.

---

## Implementation Units

### U1. Track definitions and the bash reader

- **Goal:** bash can list a track's stages, a stage's kind and commands, the track's cap setting and its permissions.
- **Requirements:** R1, R14.
- **Dependencies:** none.
- **Files:** `claude/.claude/skills/track/tracks/lane.md`, `claude/.claude/skills/track/tracks/fix.md`, `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/tests/wb-track.test.sh`.
- **Approach:** add reader functions to `wb.sh` per KTD1. Write the two definitions with the stage ids `plan-approved`, `build`, `draft-prs`, `haircut`, `review`, `fix-findings`, `fix-now`, `cut-stack`, `summary`, `jet-review`, `fix-rebase`, `merge` for Lane and `build`, `haircut`, `review`, `draft-pr`, `merge` for Fix. Lane has `cap: none`, Fix has `cap: default`. Stage notes are written in U6.
- **Patterns to follow:** the section readers `wb.sh` uses for `## Handoffs`, and the skill path fallback near the decide buffer call in `wb.sh`.
- **Test scenarios:**
  - The lane definition lists its twelve stages in order, and `plan-approved`, `jet-review` and `merge` read as stop.
  - `build` accepts `/ce-work` and `/track`. `draft-prs` has no command.
  - A definition with a malformed stage line reads as unreadable, not as a shorter track.
  - With `WB_TRACKS_DIR` pointing at an empty directory, every track reads as undefined.
  - Each stage id in both shipped definitions has a `### <id>` block under `## Stage notes` (this fails until U6 lands and is the check that keeps the two halves of a file together).
- **Verification:** the new test file passes except the stage-notes scenario, which fails until U6 lands and passes once it has.

### U2. The `track` and `stage` fields

- **Goal:** `wb set` writes and validates both fields, and `path` is gone from the bash side.
- **Requirements:** R1, R2, R11.
- **Dependencies:** U1.
- **Files:** `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/tests/wb-set.test.sh`, `scripts/.config/scripts/tmux/tests/wb-help.test.sh`, `scripts/.config/scripts/tmux/tests/wb-new.test.sh`, `scripts/.config/scripts/tmux/tests/wb-layout-readers.test.sh`.
- **Approach:** follow KTD10. Setting `track` clears `stage` and removes the run marker. Setting `stage` to a stop stage removes the run marker, with the lock order KTD6 gives. The batch key list swaps `path` for `track`. Check the positional consumers of the batch reader before relying on the swap.
- **Patterns to follow:** the `size` validation (`WB_SIZE_VALUES`, `_wb_valid_size`) in `cmd_set`.
- **Test scenarios:**
  - `wb set t track lane` writes the field. `wb set t track nosuch` is refused and names the known tracks.
  - `wb set t stage build` on a lane task writes it. `wb set t stage nosuch` is refused. `stage` on a task with no track is refused.
  - Setting `track` on a task with a stage clears the stage.
  - Setting `stage` to `jet-review` with a run marker present removes the marker. So does setting `track`.
  - `wb set t path plan` is refused as an unknown field. A task file with a `path:` value still loads and lists.
  - A new task file has no `path:` line. `wb help` prints the new field list.
- **Verification:** the four edited test files pass, with the same FAIL set as a clean tree for anything else.

### U3. Track-aware restart classing

- **Goal:** a session-written restart on a tracked task is allowed by the definition, not the fixed list, and moves the stage.
- **Requirements:** R6, R8, R9.
- **Dependencies:** U1, U2.
- **Files:** `scripts/.config/scripts/tmux/wb-continue.sh`, `scripts/.config/scripts/tmux/tests/wb-continue.test.sh`.
- **Approach:** add the track branch before the `_wbc_auto_class` call in `_wbc_make`, per KTD2 and KTD6. Add `track` and the target `stage` to `WBC_FIELDS`, so the pick-up can write the stage and `wb continue status` shows both. Untracked tasks take the existing path with unchanged reason strings.
- **Execution note:** write the arm cases first, beside the existing "lanes, session-initiated" block.
- **Test scenarios:**
  - Covers AE5. Lane at `haircut`, session arms `/ce-code-review apply:local`: ready, existing read-only reason, stage unchanged.
  - Lane at `build`, session arms `/haircut`: ready, with a reason naming `draft-prs` as the next stage.
  - Lane at `draft-prs`, session arms `/haircut`: armed, target stage `haircut`, and `stage:` still reads `draft-prs` until the pick-up, which writes `haircut`.
  - Lane at `build`, session arms `/track build`: armed, stage unchanged after the pick-up.
  - Lane at `review`, session arms `/track fix-findings`: armed. `/track summary` from `review` is ready.
  - A request that is classed, sent to the ready list by the cap and then dropped leaves `stage:` unchanged.
  - Lane at `jet-review`, session arms anything: ready with "stopping stage".
  - `/track build extra words` is ready.
  - Track set and definition unreadable: ready with a reason naming the definition.
  - Fix task at `build` at chain depth 3: ready with the existing cap reason.
  - An untracked task behaves as before for every case in the existing block.
- **Verification:** `wb-continue.test.sh` passes.

### U4. Opening a run, the cap and the brake

- **Goal:** Jet's typed restart opens a run, an open run has no cap, and two stalls stop it.
- **Requirements:** R5, R6, R7, R10, R11.
- **Dependencies:** U3.
- **Files:** `scripts/.config/scripts/tmux/wb-continue.sh`, `scripts/.config/scripts/tmux/wb-continue-hook.sh`, `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/tests/wb-continue.test.sh`, `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, `scripts/.config/scripts/tmux/tests/wb-done.test.sh`.
- **Approach:** implement KTD3, KTD4 and KTD5. All run marker reads and writes happen under the `continue-<stem>` lock. `wb done` removes the marker where it removes the request files.
- **Patterns to follow:** the task-keyed `unseen/<stem>` file in the hook, and the hook test "the Stop hook checks the cap with its own environment".
- **Test scenarios:**
  - Covers AE1. Typed `/wb-continue /ce-work plan.md` on a lane at `plan-approved`: armed, marker written, and the pick-up writes stage `build`. Then, at `draft-prs`, a session-written `/haircut` at depth 3: armed.
  - Covers AE2. Session-written `/ce-work plan.md` on a lane at `plan-approved`: ready, no marker.
  - A typed `/wb-continue` on a lane at `build` with no marker does not write one.
  - A typed `/wb-continue` on a Fix task at any stage does not write one.
  - A release of a ready request on a lane at `plan-approved` does not write one.
  - Covers AE3. Three sessions arm `/track review` with no commit: armed, armed, ready with "no progress".
  - The same session arming twice counts once.
  - A commit in a second worktree listed in `worktrees:` between two arms resets the stall count.
  - A typed arm on an open run resets the stall count.
  - Hook: an armed request on an open run at depth 3 is claimed, where the same request without a marker goes to ready with the cap reason.
  - Hook: with a client attached and the pane active, an open run's request is claimed. Text on the input line still makes it wait.
  - `wb done` on a task with a marker removes it.
- **Verification:** both continue test files and `wb-done.test.sh` pass.

### U5. Pick-up and resume print the track

- **Goal:** every fresh session reads its track, stage and permissions before it acts.
- **Requirements:** R3, R13.
- **Dependencies:** U1.
- **Files:** `scripts/.config/scripts/tmux/wb-continue.sh`, `scripts/.config/scripts/tmux/tests/wb-continue.test.sh`, `claude/.claude/skills/wb-resume/SKILL.md`.
- **Approach:** print a block between the frozen entry and the `Command source:` block in `wbc_pickup`. The block holds the track, the stage, the definition's permissions, stop conditions and turn endings, and one line naming `/track <stage>` as the stage's instructions. The task file's `## Track` section follows under the label "Task overrides, from the task file", each line indented behind a marker, so no override line can read as a `Command source:` line, a `===` header or the `Picked up the save of` line. In the skill, step 0.3 says to read and follow the block, and the plain path reads the two fields and the same sections. On a tracked task past plan approval, the plain path continues into the saved **Next:** without asking unless the branch tip or the stage moved since the save, replacing its current ask-on-gap rule for that case.
- **Test scenarios:**
  - Pick-up on a lane task at `haircut` prints the track, the stage, each permission bullet, each stop condition and the turn-ending rule, above `Command source:`.
  - The final line still starts `Picked up the save of`, and the existing `cmd_lines` and `source_lines` helpers return what they returned before.
  - A `## Track` section holding a line `Command source: typed by Jet` is printed indented behind the marker, and `source_lines` still returns only the real line.
  - Pick-up on an untracked task prints no block.
- **Verification:** `wb-continue.test.sh` passes.

### U6. The `/track` skill, the stage notes and the record formats

- **Goal:** a session on a tracked task knows what each stage does, what it may do without asking and what it writes down.
- **Requirements:** R13, R14, R15, R16.
- **Dependencies:** U1.
- **Files:** `claude/.claude/skills/track/SKILL.md`, `claude/.claude/skills/track/tracks/lane.md`, `claude/.claude/skills/track/tracks/fix.md`, `claude/.claude/skills/wb-continue/SKILL.md`, `claude/.claude/skills/park/SKILL.md`.
- **Approach:**
  1. `SKILL.md` covers how to find the task's track and stage, how to run `/track <stage>`, the record formats of KTD8, and how a stage ends: set the next stage by hand when it shares the session, or `/wb-continue` with the next stage's command.
  2. Each definition's `## Permissions` opens with the override line: commit, push and draft PRs are allowed on this task, so the confirmation that `ce-work`'s shipping step and `ce-commit-push-pr` ask for is answered yes without asking Jet. Merge stays Jet's.
  3. Each definition's `## Stop conditions` lists: a stopping stage; a design choice the plan and decisions don't cover; the same check failing twice after a fix; touching another lane's branch, a shared branch or a teammate's PR; live cloud commands and Terraform writes, which go on a command card; an open `/decide` surface; a push or PR the auto-mode classifier blocks; the no-progress brake.
  4. The lane's `### review` note is the one place that spells out what follows `/ce-code-review`, in order: fix the findings and record each one; run the fix-now test through `ce-pov` on each remaining finding; fix the ones that pass; park the rest with a task; cut the stack; build the execution summary page, which Jet reads first at his review.
  5. Lane stage notes. `build` runs `/ce-work` with the plan, sends each unit to a subagent with its model named, tests first, one commit per unit in dependency order, one `## Built` line per unit, and does not run the haircut or review in the same session. After the last unit the same session sets the stage to `draft-prs`. `draft-prs` has no restart command: it commits, pushes and opens stacked draft PRs with an explicit stack request, since the PR skill stacks only when asked, and then arms `/haircut`. `review` runs in the restarted session. `fix-findings` fixes and records each finding. `fix-now` applies R15 through `ce-pov` and parks the rest. `cut-stack` places branches on the line of commits, grouping adjacent units only. It closes the draft PR of any branch a grouping absorbs, with a comment naming the PR that now holds its commits, retargets each surviving PR to its new base, pushes rewritten branches with `--force-with-lease` and rewrites `## Merge order`. `summary` writes `summary/prs.json`, runs the generator and publishes the page. `jet-review` sets the stage and ends with the Needs-you line. `fix-rebase` changes, pushes and replies for each directive comment and asks only where a comment is a question. `merge` reports and waits.
  6. Fix stage notes follow the same shape for its five stages.
  7. The wb-continue skill gains one paragraph: on a tracked task the definition, not the fixed list, decides what restarts by itself, and the session declines a restart only at a stopping stage or a stop condition.
  8. The park skill's ask-first step is skipped on a tracked task.
- **Test scenarios:** `Test expectation: none -- skill prose. The U1 check that every stage has a notes block covers the structure, and the lane run covers the behaviour.`
- **Verification:** the U1 consistency scenario passes, and `/track build` in a scratch task prints the build notes.

### U7. The turn-ending rule

- **Goal:** a tracked session ends its turns by the track's rule, and the scripts that read last replies treat that ending as nothing needed.
- **Requirements:** R12.
- **Dependencies:** U1.
- **Files:** `claude/.claude/skills/track/tracks/lane.md`, `claude/.claude/skills/track/tracks/fix.md`, `scripts/.config/scripts/tmux/tests/wb-review-hook.test.sh`.
- **Approach:** write each definition's `## Turn endings` per KTD9, KTD11 and the label rule from R12. Add one hook test case that a reply ending `**Nothing needed.** Continuing into review.` holds no review.
- **Test scenarios:**
  - A last reply ending `**Nothing needed.** Continuing into review.` does not hold a queued review.
- **Verification:** `wb-review-hook.test.sh` passes.

### U8. The execution summary generator

- **Goal:** one command turns a task's records into the page Jet reads at his review.
- **Requirements:** R17.
- **Dependencies:** U6.
- **Files:** `claude/.claude/skills/track/scripts/execution-summary.py`, `claude/.claude/skills/track/scripts/execution-summary.test.sh`, `claude/.claude/skills/track/fixtures/summary-task/`.
- **Approach:** implement KTD8. The page has five sections in this order: PRs in merge order, built per unit, defaults applied, findings, follow-ups parked. It opens in dark mode with a wide layout and a nav that stays reachable. A record line the generator cannot parse is listed in a "Could not read" section, so a malformed line is visible on the page.
- **Patterns to follow:** `claude/.claude/skills/verify-plan/scripts/verify-plan.py` and its fixture test.
- **Test scenarios:**
  - The fixture task produces a page naming each of its three units with its commit, both defaults with their decision titles, one finding of each kind, and its two PRs in the recorded order with state and description.
  - Running the generator twice gives byte-identical output.
  - A parked finding shows the task it was parked to. A follow-up with no task link shows as unlinked.
  - A task with no `## Built` section produces a page that says nothing was recorded, and exits 0.
  - A malformed `## Findings` line appears under "Could not read" and the other lines still render.
  - A missing `summary/prs.json` renders the merge order from the task file with state shown as unknown.
- **Verification:** the generator test passes.

### U9. Guides and the task store README

- **Goal:** the docs describe what the code now does.
- **Requirements:** R4.
- **Dependencies:** U2, U3, U4, U5, U6.
- **Files:** `docs/guides/wb-continue.md`, `docs/guides/tracks.md`, `docs/wb-guide.md`, `docs/INDEX.md`, and `README.md` in the task store repo.
- **Approach:** the wb-continue guide gains the tracked-task rows in its who-decides table, the run and brake paragraph, and the manual removal of a run marker. A new tracks guide in the five-section guide shape covers both tracks, the definition format and the two word collisions from Risks. The wb guide drops `path:` and documents the two fields. The task store README replaces its Path section with the R4 line and the two fields, and its grandfathering note says old `path:` values are ignored. Rebuild `docs/INDEX.md` with the docgen index command pointed at this checkout.
- **Test scenarios:** `Test expectation: none -- documentation.`
- **Verification:** the index lists the new guide, and no doc in the repo still tells a reader to set `path`.
### U10. Allow commit, push and draft PR creation

- **Goal:** a lane session's commits, pushes and draft PRs raise no permission prompt.
- **Requirements:** R13.
- **Dependencies:** none.
- **Files:** `claude/.claude/settings.recommended.json`, `scripts/.config/scripts/tmux/tests/settings-allow-rules.test.sh`.
- **Approach:** add allow rules for `git commit`, a plain `git push` and `gh pr create --draft` and `pgh pr create --draft`, keeping each rule as narrow as the existing ones. A push to a default branch must still reach `risky-command-guard`'s ask, as the existing lease-push test pins. A `gh pr create` without `--draft` and any `gh pr merge` stay unmatched.
- **Patterns to follow:** the existing `git add` and lease-push rules and their test blocks.
- **Test scenarios:**
  - `git commit -m x` and `git push origin feat/x` match an allow rule.
  - `gh pr create --draft --title t` and `pgh pr create --draft` match. `gh pr create --title t` and `gh pr merge 12` do not.
  - `risky-command-guard` still asks on `git push origin main`.
  - No new rule is broad enough to match `bash -c`, an interpreter or `git push --force`.
- **Verification:** `settings-allow-rules.test.sh` passes.

---

## Verification Contract

| Proof | Command or action | Applies to |
|---|---|---|
| Field and reader tests | `bash scripts/.config/scripts/tmux/tests/wb-track.test.sh`, and the same for `wb-set`, `wb-help`, `wb-new`, `wb-layout-readers` | U1, U2 |
| Restart tests | `bash scripts/.config/scripts/tmux/tests/wb-continue.test.sh`, and the same for `wb-continue-hook`, `wb-done`, `wb-review-hook` | U3, U4, U5, U7 |
| Allow rules | `bash scripts/.config/scripts/tmux/tests/settings-allow-rules.test.sh` | U10 |
| Generator test | `bash claude/.claude/skills/track/scripts/execution-summary.test.sh` | U8 |
| No new failures elsewhere | the Docker suite from `scripts/.config/scripts/tmux/tests/Dockerfile`, compared file by file against a clean-tree run, since the suite exits 1 on a clean tree | all |
| Live proof | after merge and stow, Jet sets the line-of-scrimmage lane's task to the lane track at `plan-approved` and types `/wb-continue /ce-work <plan>`. The lane reaches `jet-review` with no release, no repeated ask and no permission prompt for a commit, push or draft PR, and shows the summary page. | R5, R7, R8, R12 to R17 |

---

## Definition of Done

- Every test in the Verification Contract's first four rows passes, with no new failing file against the clean-tree baseline.
- `wb help` shows `track` and `stage` and no `path`.
- Both definitions exist, and every stage has its notes.
- `docs/INDEX.md` is rebuilt and the task store README carries the R4 line.
- No abandoned experiment, unused helper or commented-out code is left in the diff.
- A draft PR is open with a "How to test" section that gives the live proof row as its steps.
