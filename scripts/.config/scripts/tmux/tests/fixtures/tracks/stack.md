# Stack track (fixture: Lane v1, kept for the wb continue tests)

The track for a big batch of work: Jet approves the plan, then the stages run to his review without a restart, a repeated permission or a question the decisions already answer.

## Settings

cap: none

## Stages

- plan-approved | stop
- build | auto | /ce-work, /track
- draft-prs | auto
- haircut | auto | /haircut
- review | auto | /ce-code-review, /track
- fix-findings | auto | /track
- fix-now | auto | /track
- cut-stack | auto | /track
- summary | auto | /track
- jet-review | stop
- fix-rebase | auto | /track
- merge | stop

## Permissions

- Commit, push and open draft PRs on this task without asking. When `ce-work`'s shipping step or `ce-commit-push-pr` asks to confirm, answer yes yourself; don't ask Jet.
- Open PRs as drafts only, and never merge one. Merge is Jet's.
- Push a rewritten branch with `--force-with-lease` only, and only a branch of this task.
- Restart into the next stage with `/wb-continue` without asking.
- Park a follow-up or a finding to its own task without asking (`/park`, then the Follow-ups record from `/track`).
- When the plan or the decisions answer a question, take that answer and record it with `wb decision --default`; don't ask.

## Stop conditions

- The task reached a stopping stage.
- A design choice comes up that the plan and the decisions don't cover.
- The same check fails twice after a fix.
- The next step touches another lane's branch, a shared branch or a teammate's PR.
- The next step needs a live cloud command or a Terraform write: put it on a command card instead.
- A `/decide` surface for this task is open.
- The auto-mode classifier blocks a push or a PR: ask Jet once with the exact command.
- The no-progress brake stopped the run.
- At a stop condition, end the turn with `**Needs you:**` and the exact ask.

## Turn endings

- Between stopping stages, end every turn with this last line, exactly: `**Nothing needed.** Continuing into <stage>.` `<stage>` is the stage id the next turn or restart works on.
- Keep `**Nothing needed.**` bold, with its full stop, at the start of the last line. The ask classifier and the review hook match that literal string on the last line; any other wording, such as `**Nothing needed — continuing into <stage>.**`, reads as an ask.
- End with `**Needs you:**` only at a stopping stage or a stop condition. Several asks go in a numbered list under it, and each item starts with the label its explanation above used (a section headed "PR 3" gives the item "PR 3: ...").
- "What next?" is not an ask. Never end a turn between stopping stages with `**Needs you:**`.

## Stage notes

### plan-approved

Stopping stage. The session that finished the plan sets `stage: plan-approved` and ends with `**Needs you:**` asking Jet to approve the plan by typing `/wb-continue /ce-work <plan path>`. That typed command, or Jet releasing the waiting restart, opens the run.

Before asking, write a review page of the plan: a short view Jet reads in place of the plan file, with the goal capsule, a diagram of how the change works, the key decisions with their reasons, the work units with their proof, the merge order, and the open questions with their defaults. Keep its source and the generated HTML in the task's dossier, publish it as a private page, and give the link and the dossier path in the ask. The plan file stays the plan of record, and the page says so.

### build

- Run `/ce-work` with the plan.
- Send each unit to a subagent, naming its model and effort. Tests first.
- One commit per unit, in dependency order.
- After each unit's commit, write its `## Built` line.
- Don't run `/haircut` or a review in this session.
- After the last unit, run `wb set "$task_file" stage draft-prs` and carry on in this session.

### draft-prs

- No restart command: this stage runs in the build session.
- Commit and push every branch. Open stacked draft PRs, one per branch, each based on the branch below it. Ask the PR skill for a stack explicitly; it stacks only when asked.
- Write the first `## Merge order` block.
- Arm `/wb-continue /haircut`.

### haircut

- Run `/haircut` on the stack's diff and commit its result on the branch that holds each change. Push.
- Arm `/wb-continue /ce-code-review`.

### review

Runs in the restarted session. Run `/ce-code-review` on the stack. What follows the review, in order:

1. Fix the findings the review says to fix, and record each one (`fix-findings`).
2. Run the fix-now test through `ce-pov` on each remaining finding (`fix-now`).
3. Fix the ones that pass. Park the rest, each with a task.
4. Cut the stack (`cut-stack`).
5. Build the execution summary page, which Jet reads first at his review (`summary`).

In this session: copy the review's report into the dossier at `summary/review.md`, since its own folder is temporary. Then arm `/wb-continue /track fix-findings`.

### fix-findings

- Read `summary/review.md` in the dossier.
- Fix each finding the review says to fix. Run the tests. Commit on the branch that holds the code.
- Write one `## Findings` line per finding with outcome `fixed` and its commit.
- Push. Arm `/wb-continue /track fix-now`.

### fix-now

- Take every finding in `summary/review.md` that has no `## Findings` line yet.
- Judge each with `ce-pov` against five conditions: the direction is clear with no design choice; it is well scoped; it is small; it is low risk; it does not affect other work.
- All five hold: fix it, commit, and record it `fixed-now` with its commit.
- Any fails: park it to a new task and record it `parked` with that task's stem.
- Push. Arm `/wb-continue /track cut-stack`.

### cut-stack

- Place the branches on the line of commits. Group adjacent units only.
- For each branch a grouping absorbs, close its draft PR with a comment naming the PR that now holds its commits.
- Retarget each surviving PR to its new base.
- Push rewritten branches with `--force-with-lease`.
- Write a new `## Merge order` block.
- Arm `/wb-continue /track summary`.

### summary

- Run the repo's tests on the tip of the last branch in merge order, since `cut-stack` rewrote the branches after the last test run. Add the command and its exit code to that PR's description under "Verification". A failure is a stop condition.
- If the dossier has `verify/verify.json`, read it back: set each test's `status` to `built` or `planned`, record the steps you ran as `/verify-plan` section 5 describes, and write that PR's sections as `/verify-plan` section 7 describes: the steps you ran under "Verification", the steps left for Jet under "How to test".
- Write `summary/prs.json` in the dossier, in the current merge order (format in `/track`).
- Write `summary/glance.json` (format in `/track`): a one-line headline, what needs Jet, and each PR's short title, check chips and merge gate. Take each chip from a result this run recorded. When the change has an architecture or workflow worth drawing, draw it as SVG into `summary/diagrams/` with `~/.claude/skills/track/scripts/diagram.py` (format in `/track`), and save the key file diffs into `summary/diffs/`.
- Run `python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`. It writes `execution-summary.html` into the dossier. If it prints a "could not read" line on stderr, fix that diagram or diff and run it again before publishing.
- Publish that file with the Artifact tool. Name the dossier path beside the link.
- Run `wb set "$task_file" stage jet-review`, which closes the run.

### jet-review

Stopping stage. End with `**Needs you:**`: read the execution summary page (its link and dossier path), then review the PRs in merge order. Jet replies with a typed `/wb-continue`, which opens the next run.

### fix-rebase

- For each review comment from Jet: when it directs a change, make it, commit, push, and reply on the comment with what changed. When it is a question, collect it.
- Rebase the PRs above each changed one, and push them with `--force-with-lease`.
- Questions left: end with `**Needs you:**`, one item per question.
- None left: run `wb set "$task_file" stage merge`.

### merge

Stopping stage. Report each PR's state in merge order and wait. End with `**Needs you:**`: merge the PRs in order, or say which to hold.
