# Full track

The track for large work, from task creation to merge: intake, research, design and the plan, then a test-first build, haircut, a fresh-context review, one fix-and-cut session and a live summary. It halts only at its three stops (`plan-approved`, `jet-review`, `merge`), at `design` when grilling has questions for Jet, and at a stop condition.

## Settings

cap: none
old_names: lane

## Stages

- intake
- research
- design
- plan
- plan-approved
- build
- haircut
- review
- fix
- cut-stack
- summary
- jet-review
- fix-rebase
- merge

## Permissions

- Push a rewritten branch with `--force-with-lease` only, and only a branch of this task.
- Publish the execution summary as a private page, and record each publish with `wb summary-published`, without asking.
- Every stage, stops included: right after each stage move, republish the execution summary and record it (`wb summary-published <task> <link> <slug>`). The move prints the reminder. A move is refused while the page has an unpublished change, and from `plan` on while the ID chain is broken; the refusal names the record or the link to fix.
- Log friction at any stage with `wb friction <task> <kind> "<note>"` (kind: `unneeded`, `misled`, `spun` or `slowed` when Jet's part slowed the run), without asking. A friction note never becomes a question to Jet mid-run.

## Stop conditions

- A finding from the build or the review breaks an agreed decision, convention or part of the plan. The exception is held to a high bar:
  - The fix has a clear direction and you are confident in it: apply it, record it `flagged-fix` in `## Findings`, and carry on.
  - It involves a decision: stop, or take an easily reversible option chosen after an evaluation (`ce-pov` for a single choice, `ce-bakeoff` when the options need building out), record it `flagged-choice`, and carry on.
  - Either way, log any plan change under the plan's `### Plan changes`. Never apply such a fix silently; each flagged item gets its own block at `jet-review`.
- A stage move is refused by a gate (a broken ID chain, or an unpublished page change) and fixing the named record does not clear it.
