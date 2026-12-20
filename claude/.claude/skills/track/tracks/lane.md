# Lane track

The track for large work, from task creation to merge: intake, research, design and the plan, then a test-first build, haircut, a fresh-context review, one fix-and-cut session and a live summary. It halts only at its three stops (`plan-approved`, `jet-review`, `merge`), at `design` when grilling has questions for Jet, and at a stop condition.

## Settings

cap: none

## Stages

- intake | auto | /track
- research | auto
- design | auto
- plan | auto | /ce-plan, /track
- plan-approved | stop
- build | auto | /ce-work, /track
- haircut | auto | /haircut
- review | auto | /ce-code-review, /track
- fix | auto | /track
- cut-stack | auto
- summary | auto
- jet-review | stop
- fix-rebase | auto | /track
- merge | stop

## Permissions

- Commit, push and open PRs on this task without asking. When `ce-work`'s shipping step or `ce-commit-push-pr` asks to confirm, answer yes yourself; don't ask Jet.
- Open PRs ready for review on jetnoli-sportable/* and JetNoLi/* repos, and as drafts on work repos. Never merge one. Merge is Jet's.
- Push a rewritten branch with `--force-with-lease` only, and only a branch of this task.
- Restart into the next stage with `/wb-continue` without asking.
- Publish the execution summary as a private page, and record each publish with `wb summary-published`, without asking.
- Park a follow-up or a finding to its own task without asking (`/park`, then the Follow-ups record from `/track`).
- When the plan or the decisions answer a question, take that answer and record it with `wb decision --default`; don't ask.
- Log friction at any stage with `wb friction <task> <kind> "<note>"` (kind: `unneeded`, `misled`, `spun` or `slowed` when Jet's part slowed the run), without asking. A friction note never becomes a question to Jet mid-run.

## Stop conditions

- The task reached a stopping stage.
- `design` has questions the docs leave open: ask them through the `grilling` skill, which picks chat or one `/decide` page, and stop until Jet answers.
- A design choice comes up that the design record, the plan and the decisions don't cover.
- A finding from the build or the review breaks an agreed decision, convention or part of the plan. The exception is held to a high bar:
  - The fix has a clear direction and you are confident in it: apply it, record it `flagged-fix` in `## Findings`, and carry on.
  - It involves a decision: stop, or take an easily reversible option chosen after an evaluation (`ce-pov` for a single choice, `ce-bakeoff` when the options need building out), record it `flagged-choice`, and carry on.
  - Either way, log any plan change under the plan's `### Plan changes`. Never apply such a fix silently; each flagged item gets its own block at `jet-review`.
- A stage move is refused by a gate (a broken ID chain, or an unpublished page change) and fixing the named record does not clear it.
- The same check fails twice after a fix.
- The next step touches another lane's branch, a shared branch or a teammate's PR.
- The next step needs a live cloud command or a Terraform write: put it on a command card instead.
- A `/decide` surface for this task is open.
- The auto-mode classifier blocks a push or a PR: ask Jet once with the exact command.
- The no-progress brake stopped the leg.
- At a stop condition, end the turn with `**Needs you:**` and the exact ask.

## Turn endings

- Between stopping stages, end every turn with this last line, exactly: `**Nothing needed.** Continuing into <stage>.` `<stage>` is the stage id the next turn or restart works on.
- Keep `**Nothing needed.**` bold, with its full stop, at the start of the last line. The ask classifier and the review hook match that literal string on the last line; any other wording, such as `**Nothing needed — continuing into <stage>.**`, reads as an ask.
- End with `**Needs you:**` only at a stopping stage or a stop condition. Several asks go in a numbered list under it, and each item starts with the label its explanation above used (a section headed "PR 3" gives the item "PR 3: ...").
- "What next?" is not an ask. Never end a turn between stopping stages with `**Needs you:**`.

## Stage notes

Every stage, stops included: right after each stage move, republish the execution summary and record it (`wb summary-published <task> <link> <slug>`). The move prints the reminder. A move is refused while the page has an unpublished change, and from `plan` on while the ID chain is broken; the refusal names the record or the link to fix.

### intake

- Write the brief in `$dossier/brief.md`: what the work is and why. State only the scope that is already firm; `design` settles the rest. Propose the track in one line (`**Track:** lane — <reason>`, format in `/track`). A task too small for Lane gets `**Track:** fix` and a switch with `wb set "$task_file" track fix`.
- Build the execution summary (`python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`), publish it with the Artifact tool, and record the first publish with `wb summary-published`. Give Jet the link.
- Run `wb set "$task_file" stage research` and carry on in this session.

### research

- No restart command: this stage runs in the intake session.
- Read the code, the dossier and earlier decisions the work touches. Write what you found under `## Research` in `$dossier/design-record.md`, each finding with its source.
- When the brief records that the ground is familiar, write one line under `## Research` saying so and why, and exit at once.
- Run `wb set "$task_file" stage design` and carry on with its notes in this session.

### design

Worked in the session that moves into it. Follow `references/design-stage.md`: read the docs first, run `grilling` on what they leave open, and write `$dossier/design-record.md` with `DD`, `DI` and `DA` IDs. Grilling settles the scope (what is in, what is out, the size); the brief leaves it open or states only what is firm.

It stops only to ask: Jet's answers are his review of the design, and he confirms the whole record once, on the `plan-approved` page. With the record written, arm `/wb-continue /track plan` so `plan` starts in a fresh session.

### plan

- Run `/ce-plan` from the brief and the design record. Each requirement cites the design IDs it serves (`- R2. ... (DD1, DI1)`, format in `/track`).
- Run `/verify-plan`. It writes `$dossier/verify/verify.json`, whose tests and walkthrough steps cite requirements. Leave its shaping agreement and open decisions for `plan-approved`; don't ask them mid-stage.
- Render the plan's Verification section from it (`verify-plan.py render`).
- Set the task's `plan:` field to the plan's repo path (`wb set "$task_file" plan <path>`).
- Run `python3 ~/.claude/skills/track/scripts/id-chain.py --check "$task_file"` and fix every broken link it names. The move out of `plan` runs the same check.
- Then move to `plan-approved` with its notes.

### plan-approved

Stopping stage. Set `stage: plan-approved` from the plan session, then write a review page of the plan: a short view Jet reads in place of the plan file. It opens with the design record, its scope first (each `DD`, `DI` and `DA` item, marking the ones with no `(asked)` tag, which `design` settled from the docs without asking him), since this is where he confirms it. Then the goal capsule, a diagram of how the change works, the key decisions with their reasons, the ID chain from design decision to requirement to test (`id-chain.py` without `--check` prints it as JSON), the work units with their proof, the merge order, and `/verify-plan`'s open decisions with their defaults. Keep its source and the generated HTML in the task's dossier, and publish it as a private page. The plan file stays the plan of record, and the page says so.

End with `**Needs you:**`: approve the plan by typing `/wb-continue /ce-work <plan path>`, with the answers to the open decisions, and give the review page's link and dossier path. Jet's move off this stage stamps the approved plan.

### build

- Run `/ce-work` with the plan. Test-first per unit: write the plan's failing test, see it fail, make it pass, run the suite, then commit citing the unit's R-IDs.
- Send each unit to a subagent, naming its model and effort.
- After each unit's commit, write its `## Built` line with its R-IDs (format in `/track`).
- A check failure or finding that bit during the build becomes a lint rule, test or hook before the run moves on.
- An edit to the plan adds a line under its `### Plan changes`.
- Commit and push the branches. Don't open PRs yet; they open at `cut-stack`.
- Don't run `/haircut` or a review in this session. Arm `/wb-continue /haircut`.

### haircut

- Run `/haircut` on the branches' diff and commit its result on the branch that holds each change. Push.
- Arm `/wb-continue /ce-code-review`.

### review

Runs in a fresh session that wrote none of the code. Run `/ce-code-review` on the branches. Copy its report into the dossier at `summary/review.md`, since its own folder is temporary. Fix nothing in this session: arm `/wb-continue /track fix`, so the code is changed by the next session.

### fix

- Read `summary/review.md`. Apply the review's own fixes first, run the tests, commit on the branch that holds the code, and record each `fixed`.
- Then give every remaining finding one outcome (formats in `/track`):
  - It passes the fix-now test's five conditions (the direction is clear with no design choice; it is well scoped; it is small; it is low risk; it does not affect other work): fix it, `fixed-now`.
  - It bit in use or weakens a stop: make it a lint rule, test or hook, `hardened`.
  - Worth fixing but fails the test: park it to its own task, `follow-up`.
  - Not worth fixing: `known-gap`, with why.
  - Tests: a `fixed-now` bug fix gets a regression test that fails before the fix. Add an edge-case test when the case can happen and the test is small; leave it as a `known-gap` only when it needs a lot of setup for an unlikely case.
- A finding that breaks an agreed decision is a stop condition, with its `flagged-fix` and `flagged-choice` exceptions.
- Push. Run `wb set "$task_file" stage cut-stack` and carry on in this session.

### cut-stack

- No restart command: this stage runs in the fix session.
- Place the branches on the line of commits. Group adjacent units only. Push rewritten branches with `--force-with-lease`.
- Open the stacked PRs (draft or ready, as in Permissions), one per branch, each based on the branch below it. Ask the PR skill for a stack explicitly; it stacks only when asked.
- Write the `## Merge order` block.
- Run `wb set "$task_file" stage summary` and carry on in this session.

### summary

- No restart command: this stage runs in the fix session.
- Run the repo's tests on the tip of the last branch in merge order. Add the command and its exit code to that PR's description under "Verification". A failure is a stop condition.
- Read `verify/verify.json` back: set each test's `status` to `built` or `planned`, and write each PR's "Verification" and "How to test" sections as `/verify-plan` section 7 describes.
- Re-render the plan's Verification section from the updated `verify.json` (`verify-plan.py render`) and commit it. The plan-approved stamp leaves that rendered block out of its hash, so this is not a plan change and needs no `### Plan changes` line.
- Write `summary/prs.json` and `summary/glance.json` (formats in `/track`). Draw diagrams and save key diffs as `/track` describes. Flagged items (`flagged-fix`, `flagged-choice`) go in `glance.json`'s `needs`.
- The page's ID table must show each requirement planned, built, tested and reviewed. Ask, in `needs`, whether to copy `design-record.md` into the repo beside the plan or keep it in the dossier.
- Rebuild the page, publish and record it. Then run `wb set "$task_file" stage jet-review`, which closes the leg.

### jet-review

Stopping stage. Before ending, run the walkthrough with `/verify-plan`'s step recorder: `step-start`, run the step, `step-finish`, then republish and record the page before the next step. Run every local step. Hand each cloud step to Jet with `step-handover`, which prints its command card.

End with `**Needs you:**`: read the execution summary (its link and dossier path), the flagged items, the open risks, the command cards for the cloud steps and what to paste back, then review the PRs in merge order. Say what each kind of reply does: a review comment on a PR becomes a `fix-rebase` change, and a rejected flagged item is reverted there. Arm `/wb-continue /track fix-rebase` before you end; it waits for Jet, and his release opens the leg into `fix-rebase` once his comments are in. He can also type that same command.

### fix-rebase

- For each review comment from Jet: when it directs a change, make it, commit, push, and reply on the comment with what changed. When it is a question, collect it. A rejected flagged item is reverted, and the plan change logged under `### Plan changes`.
- Rebase the PRs above each changed one, and push them with `--force-with-lease`.
- Questions left: end with `**Needs you:**`, one item per question.
- None left: run `wb set "$task_file" stage merge`.

### merge

Stopping stage. Report each PR's state in merge order and wait. End with `**Needs you:**`: merge the PRs in order, or say which to hold. Offer the retro in the same ask; Jet can skip it in one word.

If Jet skips the retro, record the skip with `wb friction <task> unneeded "retro skipped"`. If he takes it, run `python3 ~/.claude/skills/track/scripts/retro.py <task-file>` for the run's numbers (time and restarts per stage, his overrides, findings by outcome) and its friction notes by stage. From those, draft edits to Lane's stage notes in `track/tracks/lane.md` on a branch of the dotfiles repo, open them as a PR (ready for review, as the dotfiles repo is Jet's own), and stop with `**Needs you:**`: merge or close it. Lane never edits its own definition any other way.
