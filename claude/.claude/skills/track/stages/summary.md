# summary

## Settings

kind: auto
phase: review
writes: summary

## Notes

- No restart command: this stage runs in the session of the last review round.
- Run the repo's tests on the tip of the last branch in merge order. Add the command and its exit code to that PR's description under "Verification". A failure is a stop condition.
- Read `verify/verify.json` back: set each test's `status` to `built` or `planned`, and write each PR's "Verification" and "How to test" sections as `/verify-plan` section 7 describes.
- Re-render the plan's Verification section from the updated `verify.json` (`verify-plan.py render`) and commit it. The plan-approved stamp leaves that rendered block out of its hash, so this is not a plan change and needs no `### Plan changes` line.
- Refresh `summary/prs.json` and write `summary/glance.json` (formats in `/track`). Draw diagrams and save key diffs as `/track` describes. Flagged items (`flagged-fix`, `flagged-choice`) go in `glance.json`'s `needs`.
- The page's ID table must show each requirement planned, built, tested and reviewed. Ask, in `needs`, whether to copy `design-record.md` into the repo beside the plan or keep it in the dossier.
- Run `wb set "$task_file" stage jet-review`, which closes the leg.
