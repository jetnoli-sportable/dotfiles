# draft-pr

## Settings

kind: auto

## Notes

- Run the repo's tests on the branch tip, since review fixes landed after the last test run. Put the command and its exit code in the PR's "Verification" section. A failure is a stop condition.
- Push the branch and open one PR (ready for review or draft, as in Permissions).
- Run `wb set "$task_file" stage merge`.
