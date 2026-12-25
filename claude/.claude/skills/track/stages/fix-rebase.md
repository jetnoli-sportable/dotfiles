# fix-rebase

## Settings

kind: auto
phase: review
commands: /track
writes_code: yes

## Notes

- For each review comment from Jet: when it directs a change, make it, commit and push. Never reply on the PR: list in chat what changed for each comment, with any suggested reply in a code block for Jet to post. When it is a question, collect it. A rejected flagged item is reverted, and the plan change logged under `### Plan changes`.
- Rebase the PRs above each changed one, and push them with `--force-with-lease`.
- Questions left: end with `**Needs you:**`, one item per question.
- None left: run `wb set "$task_file" stage merge`.
