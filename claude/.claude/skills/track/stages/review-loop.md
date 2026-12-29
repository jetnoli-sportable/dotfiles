# review-loop

## Settings

kind: auto
phase: review
writes: review
commands: /track, /haircut, /ce-code-review
writes_code: yes
max_rounds: 4
replaces: haircut, review, fix
old_writers: fix

## Notes

One fresh session runs one whole round, from the first step, whichever command started it. The pick-up prints `Round: <n> of <max>`.

- Run `/haircut` on the diff of the task's branch or branches, and commit its result on the branch that holds each change. Commit and edit nothing else before the review, or the gate refuses it.
- Run `/ce-code-review base:<the base /haircut used> plan:<plan path>` on each branch's checkout, with the brief's path when the task has no `plan:` field. After those, add the dossier's `plan.md` when there is one and the Not doing lines of the brief and the plan, and ask it to report what the diff misses and what was never asked for. Review every checkout before you fix anything.
- Run `wb reviewed` before the first fix. Once the fixes begin, this session can neither stamp nor review again.
- Save the report as `$dossier/summary/round-<n>.md` (format in `/track`). At round 1, first move any `round-*.md` an earlier build left into `summary/old-rounds/`.
- Fix every P0 and P1, and apply the review's own fixes. Then give every remaining finding one outcome (formats in `/track`):
  - It passes the fix-now test's five conditions (the direction is clear with no design choice; it is well scoped; it is small; it is low risk; it does not affect other work): fix it, `fixed`.
  - It bit in use or weakens a stop: make it a lint rule, test or hook, `fixed`.
  - Worth fixing but fails the test: park it to its own task, `parked`.
  - Not worth fixing: `known-gap`, with why.
  - Tests: a bug fix gets a regression test that fails before the fix. Add an edge-case test when the case can happen and the test is small; leave it as a `known-gap` only when it needs a lot of setup for an unlikely case.
- A fix that would change the frozen scope is a stop condition. A fix that takes any other reversible choice is recorded `flagged-fix` or `flagged-choice`.
- Commit each fix on the branch that holds the code. An edit to an approved plan adds a line under its `### Plan changes`.
- Run the tests, fill in the round file's `tests` and `exit`, and push.

Then end the round:

- The review reported a P0 or P1, and `<n>` is below `<max>`: arm `/wb-continue /track review-loop`.
- It reported neither, or this was the last round: move to the next stage with `wb set "$task_file" stage <id>` (`cut-stack` or `draft-pr`) and carry on in this session. When the last round reported one, the next stop tells Jet that its fix was not re-reviewed.
