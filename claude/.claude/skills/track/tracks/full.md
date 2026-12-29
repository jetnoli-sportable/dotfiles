# Full track

The track for large work, from task creation to merge: intake, research, design and the plan, then a test-first build, up to four review rounds in fresh sessions, the stack of PRs and a live summary. It halts only at its three stops (`plan-approved`, `jet-review`, `merge`), at `design` when grilling has questions for Jet, and at a stop condition.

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
- review-loop
- cut-stack
- summary
- jet-review
- fix-rebase
- merge | writes: none

## Permissions

- Push a rewritten branch with `--force-with-lease` only, and only a branch of this task.
- Publish the execution summary as a private page, and record each publish with `wb summary-published`, without asking.

## Stop conditions

- A stage move is refused over a broken ID chain, and fixing the named record does not clear it.
