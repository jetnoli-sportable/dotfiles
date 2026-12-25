# jet-review

## Settings

kind: stop

## Notes

Stopping stage. Before ending, run the walkthrough with `/verify-plan`'s step recorder: `step-start`, run the step, `step-finish`, then republish and record the page before the next step. Run every local step. Hand each cloud step to Jet with `step-handover`, which prints its command card.

End with `**Needs you:**`: read the execution summary (its link and dossier path), the flagged items, the open risks, the command cards for the cloud steps and what to paste back, then review the PRs in merge order. Say what each kind of reply does: a review comment on a PR becomes a `fix-rebase` change, and a rejected flagged item is reverted there. Arm `/wb-continue /track fix-rebase` before you end; it waits for Jet, and his release opens the leg into `fix-rebase` once his comments are in. He can also type that same command.
