# jet-review

## Settings

kind: stop
phase: review

## Notes

Stopping stage. Before ending, run the walkthrough with `/verify-plan`'s step recorder: `step-start`, run the step, `step-finish`. Run every local step. Hand each cloud step to Jet with `step-handover`, which prints its command card.

Then rebuild the execution summary (`python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`), publish it to the same link, and record it with `wb summary-published`.

End with `**Needs you:**`: read the execution summary (its link and dossier path), the flagged items, the open risks, the command cards for the cloud steps and what to paste back, then review the PRs in merge order. When the last `summary/round-<n>.md` has a `p0` or `p1` above 0, say that the fixes for those findings were not re-reviewed, and name them. Just before `**Needs you:**`, give the line `wb set` printed on the move here (haircut, review rounds, tests). Say what each kind of reply does: a review comment on a PR becomes a `fix-rebase` change, and a rejected flagged item is reverted there. Arm `/wb-continue /track fix-rebase` before you end; it waits for Jet, and his release opens the leg into `fix-rebase` once his comments are in. He can also type that same command.
