# cut-stack

## Settings

kind: auto

## Notes

- No restart command: this stage runs in the fix session.
- Place the branches on the line of commits. Group adjacent units only. Push rewritten branches with `--force-with-lease`.
- Open the stacked PRs (draft or ready, as in Permissions), one per branch, each based on the branch below it. Ask the PR skill for a stack explicitly; it stacks only when asked.
- Write the `## Merge order` block.
- Run `wb set "$task_file" stage summary` and carry on in this session.
