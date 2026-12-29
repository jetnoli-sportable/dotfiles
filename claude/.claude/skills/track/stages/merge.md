# merge

## Settings

kind: stop
phase: review
writes: summary

## Notes

### When the track has a `jet-review` stage

Stopping stage. First rebuild the execution summary (`python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`), publish it to the same link, and record it with `wb summary-published`.

Then report each PR's state in merge order and give the line `wb set` printed on the move here (haircut, review rounds, tests); it doesn't cover code changed in `fix-rebase`, so say what changed there. End with `**Needs you:**`: merge the PRs in order, or say which to hold.

### When it has none

Stopping stage. End with `**Needs you:**`: merge the PR (name it and what it fixes), or say to hold it. Before that line:

- Give the line `wb set` printed on the move here (haircut, review rounds, tests).
- List each `flagged-fix` and `flagged-choice` from `## Findings`, with the alternative it rejected.
- When the last `summary/round-<n>.md` has a `p0` or `p1` above 0, say that the fixes for those findings were not re-reviewed, and name them.
- Write `$dossier/summary.md`, three lines: what changed, how it was tested, what is left.
