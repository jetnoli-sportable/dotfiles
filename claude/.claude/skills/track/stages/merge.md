# merge

## Settings

kind: stop

## Notes

### When the track has a `jet-review` stage

Stopping stage. First rebuild the execution summary (`python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`), publish it to the same link, and record it with `wb summary-published`.

Then report each PR's state in merge order and wait. End with `**Needs you:**`: merge the PRs in order, or say which to hold.

### When it has none

Stopping stage. End with `**Needs you:**`: merge the PR (name it and what it fixes), or say to hold it.
