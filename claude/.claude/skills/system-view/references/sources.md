# Sources

A reviewer trusts the System view only as far as each sentence can be
checked. So every reason, risk, pro, con, example and definition names its
source. The page shows the source next to the sentence and counts the
sentences that have none.

The spec doc, `docs/system-spec.md` in wb-store, lists the source kinds and
how each is written. This page says which one to pick.

## Pick the strongest source you read

Prefer a source a reviewer can open and check against the code:

1. A claim. A claim says that a line of a file holds some text, and
   wb-store checks it. Use one for anything the code itself shows.
2. A code range or a git command that shows the hunk or the history.
3. A test, a CI run, a tag, a capture or a doc you read.
4. A record of intent: the plan, a task decision, the design record, a
   contract, a review comment or the task file. Name the item, such as
   "plan R4" or "decision D3".
5. The PR body or a commit message. For `ground.why` and
   `ground.left_out`, use these only when no plan or decision exists (DD6).
6. Your own inference, marked as inferred, with what you inferred from.

Put the proof first. A source marked as context only supports the one
before it, so it can never come first. The check fails a list that starts
with context.

## No source

When you cannot find a source, mark the sentence "no source". Do not leave
it out, and do not borrow a source that does not say it. The page shows an
amber flag on it and counts it. A few flags on a change are normal. Many
flags mean the records were thin, and the reviewer should know that.

## Restated reasons

A hunk's reason is restated when every source it cites is the PR body, a
commit message or a claim on a line the change itself adds. Such a reason
repeats what the change says about itself. It still counts as a reason, and
the page counts it as restated.

Reach for the plan, a decision, the design record, or a line the change did
not add, such as the caller that needed the new code. Accept a restated
reason only when no record exists. That is common for a small fix with no
plan.

## Why and left out

`ground.why` (one item, at most two sentences) comes from the plan's
problem statement. `ground.left_out` (up to five items) comes from its Not
doing list and parked follow-ups. Cite the plan section. Use the PR body
and commits only when no plan or decision exists. A later decision that
contradicts the plan wins; cite the decision.

A decision that rejected an option becomes a Chose item, and its required
`over` names that option. Example, invented: decision D2 picked a queue
over a cron job per report, so the item says what was chosen and
`over: "a cron job per report"`, sourced to D2.

`src` and `reasons[].at` are lists, even with one entry.

## Universal words, in code comments only

wb-store finds added code comments that claim every, never or always. It
judges such a comment only when it sits on a key line, and lists the rest
as not judged. If a comment like that carries a rule the change depends on,
make its line a key line, and check that the code keeps the promise. A
claim, a code range, a test, a capture, a tag, a CI run, a file or a doc
counts as a checked source; a plan or PR body cannot prove "never".

The check does not read spec prose, so a sentence in the spec may say
"every" or "only" freely. Still cite what you checked for a sweeping claim.

## Line numbers

Never type `path:line` into a sentence. The check fails it. Cite the line
as a claim, so wb-store can confirm the text is still there.

## Keep inference honest

An inferred source says what you read and what you concluded from it, such
as "inferred: the worker is the only consumer in the compose file". Use it
when the conclusion follows from what you read but no record states it. It
is not a way around "no source": if you read nothing, the sentence has no
source.
