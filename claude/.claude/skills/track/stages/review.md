# review

## Settings

kind: auto
commands: /ce-code-review, /track

## Notes

### When `fix` comes next

Runs in a fresh session that wrote none of the code. Run `/ce-code-review` on the branches. Copy its report into the dossier at `summary/review.md`, since its own folder is temporary. Fix nothing in this session: arm `/wb-continue /track fix`, so the code is changed by the next session.

### When `draft-pr` comes next

- Run `/ce-code-review` on the branch.
- Fix each finding the review says to fix, commit, and record it `fixed` in `## Findings`.
- Judge each remaining finding with `ce-pov` against five conditions: the direction is clear with no design choice; it is well scoped; it is small; it is low risk; it does not affect other work. All five hold: fix it and record it `fixed-now`. Any fails: park it to a new task and record it `parked`.
- Then run `wb set "$task_file" stage draft-pr` and carry on with the draft-pr notes in this session. The stage has no restart command, which keeps the fix inside the restart cap.
