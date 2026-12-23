# Quick track

The track for small work (one branch, one PR) with a design question or a plan to write: an intake and a combined design-and-plan stage, then build to a PR the same way. It stops at the merge, and before the build only when the design or the plan haircut has questions for Jet. Its cap covers the build and three review rounds, plus one `known-fix` build that turned out wrong before the task moved here.

## Settings

cap: 5
old_names: fix

## Stages

- intake
- design-plan
- build
- review-loop | max_rounds: 3
- draft-pr
- merge
