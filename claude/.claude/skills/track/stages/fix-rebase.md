# fix-rebase

## Settings

kind: auto
commands: /track
writes_code: yes

## Notes

- For each review comment from Jet: when it directs a change, make it, commit, push, and reply on the comment with what changed. When it is a question, collect it. A rejected flagged item is reverted, and the plan change logged under `### Plan changes`.
- Rebase the PRs above each changed one, and push them with `--force-with-lease`.
- Questions left: end with `**Needs you:**`, one item per question.
- None left: run `wb set "$task_file" stage merge`.
