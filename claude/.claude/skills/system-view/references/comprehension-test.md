# Comprehension test

This test checks that the System view helps a reader understand a change. It
runs on the first build, again after the spec fixes, and at the end. Two
comparisons gate the build.

A sample is a finished change with a digest. The digest is a hand-written
account of what the change does and why, with a **fact list** under each
question. It is the scoring key, so no answerer ever sees it. Sample-specific
scope notes (what a question should not be marked down for) go in the digest.

## The five questions

Ask them in this wording, every run, on every sample:

1. What does this change do to the system? Name the parts it adds, changes
   or removes, and how they connect.
2. Who or what sees a difference after this change, and where?
3. What can go wrong with this change, and what guards against it?
4. What was chosen over what, and why?
5. What does this change leave out, or leave for later?

## The two comparisons

- **Floor.** Raw (PR body or bodies, commits, diff) against the System view
  page alone.
- **Added value.** Both sides get the PR body and commits. One adds the
  diff. The other adds the System view page.

The System answerer reads a page dump in the page's default state: code rows
folded to key lines, hidden text hidden. No route JSON and no `spec.json` is
anywhere in reach. The System answerer may follow the view's own code rows
but must not read the diff file by file.

## Scoring

One scorer per sample gets the digest, the questions, this rubric and the
answer sets, labelled by letter in a random order you write down. It marks,
blind to side:

- **0-2 per question.** 2: correct and covers the key facts. 1: partly
  right or missing key facts. 0: wrong or missing.
- **Fact count per question:** how many of the digest's listed facts the
  answer states.
- **Contradictions:** claims that contradict the digest.

A claim the digest does not cover is neither credit nor contradiction at
this stage. The auditor settles it.

## The auditor

A fresh auditor, blind to which side wrote what, takes every answer claim
the digest does not cover and checks it against the code at head. It marks
each **true**, **false** or **unverifiable**. Verified-true extras are
reported per side beside the score. False extras count as contradictions.

## Run procedure

One prompt template serves every sample and every role (answerers,
auditor, scorer). Only the inputs change.

For each sample:

1. **Recreate the change.** The branch is usually merged and its worktree
   gone. Make a scratch repo that borrows the real repo's objects through
   `.git/objects/info/alternates`. Set `origin/<default>` and `origin/HEAD`
   to the sample's base and check out a branch at its head. A
   `git worktree add` shares the real repo's refs, so once merged the
   merge-base is the head and the diff is empty. For a sample of several
   PRs off one base in one repo, merge them in the scratch repo only.
2. **Recreate the task.** Make a scratch store with a task file whose
   `repo`, `branch`, `worktree`, `worktrees` and `plan` point at the scratch
   repos. The scratch task gives the spec writer the plan, decisions and
   design record only. It gets no PR body, and no commit prose beyond what
   the repo history holds. Point wb-store at it with `TASKS_DIR` and
   `CODE_DIR`, and confirm `wb-store system check <task> --json` shows the
   sample's head as `view_head`.
3. **Write the spec.** A fresh agent follows only this skill and loops on
   `wb-store system check` until clean. Record its time and the final
   check output. If the diff is too large for the check or page, record that
   and go on.
4. **Collect inputs.** Raw files: PR bodies, commits, diff. System: a text
   dump of the page in its default state. Stop the server and browser after.
5. **Answer.** Start fresh answerers on the same model and effort, one per
   arm, each with the five questions and its inputs. None sees the digest,
   plan, design record or another's answers. Record each answerer's time per
   arm.
6. **Audit, then score.** Run the auditor, then the scorer.

## Thin-PR sample

A sample whose PR body is thin or human-written is run and reported the
same way but never gates. It shows what the view adds where the body says
little.

## Stop rule

After the rerun:

- **Continue** when the floor is within 3 points of raw in total (no
  sample more than 2 behind) and, in the added-value comparison, the view
  side's fact recall is at least the diff side's and it has more verified
  extras on 2 of 3 gating samples, with no more contradictions.
- **Narrow** when the floor trails by 4 or more but extras appear on 2 of
  3. Narrowing cuts the view to a map and risk overlay. Jet decides, since
  it narrows the firm scope.
- **Stop** the feature otherwise.

The final run repeats this on the finished build.

## Results

Write results to the task's dossier under `comprehension/<run>/`, never to
a repo (for example `first-run`, `rerun`, `final-run`). Keep:

- `results.md`: per sample and per arm, the scores, fact counts,
  contradictions, verified-true extras, answerer times, spec-writing time
  and check result, and a paragraph on where the view helped or hurt. Then
  totals, thin-PR sample separately, and the verdict against the stop rule.
- Each answer set, the auditor's output and the scorer's raw output.

Delete the scratch repos and stores once the run is recorded.
