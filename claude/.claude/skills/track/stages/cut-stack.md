# cut-stack

## Settings

kind: auto
phase: review

## Notes

- No restart command: this stage runs in the session of the last review round.
- Place the branches on the line of commits. Group adjacent units only. Push rewritten branches with `--force-with-lease`.
- Open the stacked PRs (draft or ready, as in Permissions), one per branch, each based on the branch below it. Ask the PR skill for a stack explicitly; it stacks only when asked.
- Write `summary/prs.json`, the PRs in merge order (format in `/track`).
- Run `wb set "$task_file" stage summary` and carry on in this session.
