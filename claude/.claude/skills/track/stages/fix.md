# fix

## Settings

kind: auto
commands: /track
writes_code: yes

## Notes

- Read `summary/review.md`. Apply the review's own fixes first, run the tests, commit on the branch that holds the code, and record each `fixed`.
- Then give every remaining finding one outcome (formats in `/track`):
  - It passes the fix-now test's five conditions (the direction is clear with no design choice; it is well scoped; it is small; it is low risk; it does not affect other work): fix it, `fixed-now`.
  - It bit in use or weakens a stop: make it a lint rule, test or hook, `hardened`.
  - Worth fixing but fails the test: park it to its own task, `follow-up`.
  - Not worth fixing: `known-gap`, with why.
  - Tests: a `fixed-now` bug fix gets a regression test that fails before the fix. Add an edge-case test when the case can happen and the test is small; leave it as a `known-gap` only when it needs a lot of setup for an unlikely case.
- A finding that breaks an agreed decision is a stop condition, with its `flagged-fix` and `flagged-choice` exceptions.
- Push. Run `wb set "$task_file" stage cut-stack` and carry on in this session.
