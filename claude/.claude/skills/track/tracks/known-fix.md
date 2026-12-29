# Known-fix track

The track for a problem whose cause and fix are already known (one branch, one PR): a brief and a one-paragraph plan, then the build to a PR as on Quick. It has no design and no planning stage, and stops only at the merge. When the direction proves wrong, the task moves to `quick` at `design-plan`.

## Settings

cap: 4

## Stages

- intake | writes: brief, plan
- build
- review-loop | max_rounds: 3
- draft-pr
- merge

## Permissions

- When the direction proves wrong at any stage before `merge`, run `wb set <task> track quick` without asking. It moves the task to `design-plan`; carry on with that stage's notes. Once `merge` is reached only Jet can switch it: end with `**Needs you:**` and give him that command to run.
