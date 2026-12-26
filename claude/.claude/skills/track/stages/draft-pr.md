# draft-pr

## Settings

kind: auto
phase: review

## Notes

- No restart command: this stage runs in the session of the last review round.
- Put the test command and exit code from the last `summary/round-<n>.md` in the PR's "Verification" section. Run the tests again only when the branch has moved since. A failure is a stop condition.
- Push the branch and open one PR (ready for review or draft, as in Permissions).
- Run `wb set "$task_file" stage merge`.
