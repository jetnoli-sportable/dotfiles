# Fix track

The track for small work (one branch, one PR): an intake and a combined design-and-plan stage, then build to a PR the same way. It stops at the merge, and before the build only when design questions are open.

## Settings

cap: default

## Stages

- intake | auto | /track
- design-plan | auto
- build | auto | /ce-work, /track
- haircut | auto | /haircut
- review | auto | /ce-code-review, /track
- build | auto
- draft-pr | auto
- merge | stop

## Permissions

- Commit, push and open a PR on this task without asking. When `ce-work`'s shipping step or `ce-commit-push-pr` asks to confirm, answer yes yourself; don't ask Jet.
- Open the PR ready for review on jetnoli-sportable/* and JetNoLi/* repos, and as a draft on work repos. Never merge it. Merge is Jet's.
- Restart into the next stage with `/wb-continue` without asking.
- Park a follow-up or a finding to its own task without asking (`/park`, then the Follow-ups record from `/track`).
- When the plan or the decisions answer a question, take that answer and record it with `wb decision --default`; don't ask.

## Stop conditions

- The task reached a stopping stage.
- The combined design-plan stage has open design questions: ask them through the `grilling` skill, which picks chat or one `/decide` page, and stop until Jet answers.
- A design choice comes up that the plan and the decisions don't cover.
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
- End with `**Needs you:**` only at a stopping stage or a stop condition. Several asks go in a numbered list under it, and each item starts with the label its explanation above used (a section headed "Test gap" gives the item "Test gap: ...").
- "What next?" is not an ask. Never end a turn between stopping stages with `**Needs you:**`.

## Stage notes

### intake

- Write the brief in `$dossier/brief.md`: what the fix is, why, and what done looks like. Propose the track in one line (`**Track:** fix — <reason>`, format in `/track`). Work too large for Fix gets `**Track:** lane` and a switch with `wb set "$task_file" track lane`.
- Run `wb set "$task_file" stage design-plan` and carry on in this session.

### design-plan

- No restart command: this stage runs in the intake session, which keeps the chain inside the restart cap.
- Read the docs first, as Lane's design stage does (`references/design-stage.md`, sections 1 and 2): the brief, the dossier and earlier decisions. Find facts yourself.
- Questions the docs leave open are a stop condition: run the `grilling` skill on them. It decides where each round goes, records each answer as a decision, and runs its review round on the agreed design before the plan is written. With no open questions grilling does not run, and neither does its review round.
- With no open questions, or once they are answered, write the plan (`/ce-plan`, or a short plan in the brief for a one-file fix).
- Arm `/wb-continue /ce-work <plan path>`.

### build

- Run `/ce-work` with the plan or the fix description. Tests first.
- Commit, and write the `## Built` line.
- Don't run `/haircut` or a review in this session.
- Arm `/wb-continue /haircut`.

### haircut

- Run `/haircut` on the branch diff and commit its result.
- Arm `/wb-continue /ce-code-review`.

### review

- Run `/ce-code-review` on the branch.
- Fix each finding the review says to fix, commit, and record it `fixed` in `## Findings`.
- Judge each remaining finding with `ce-pov` against five conditions: the direction is clear with no design choice; it is well scoped; it is small; it is low risk; it does not affect other work. All five hold: fix it and record it `fixed-now`. Any fails: park it to a new task and record it `parked`.
- Then run `wb set "$task_file" stage draft-pr` and carry on with the draft-pr notes in this session. The stage has no restart command, which keeps the fix inside the restart cap.

### draft-pr

- Run the repo's tests on the branch tip, since review fixes landed after the last test run. Put the command and its exit code in the PR's "Verification" section. A failure is a stop condition.
- Push the branch and open one PR (ready for review or draft, as in Permissions).
- Run `wb set "$task_file" stage merge`.

### merge

Stopping stage. End with `**Needs you:**`: merge the PR (name it and what it fixes), or say to hold it.
