# Comprehension test

This test checks that the System view helps a reader understand a change.
On each sample, one fresh agent answers five fixed questions from the raw PR
and diff. A second fresh agent answers the same questions from the System
view. A third agent scores both answer sets against the sample's digest,
without knowing which set came from which side. Run it on the first build
and again at the end. If the System side scores lower than the raw side,
stop and report it.

A sample is a finished change with a digest. The digest is a hand-written
account of what the change does and why. It is the scoring key, so no
answerer ever sees it.

## The five questions

Ask them in this wording, every run, on every sample:

1. What does this change do to the system? Name the parts it adds, changes
   or removes, and how they connect.
2. Who or what sees a difference after this change, and where?
3. What can go wrong with this change, and what guards against it?
4. What was chosen over what, and why?
5. What does this change leave out, or leave for later?

## Scoring

The scorer gets the digest, the questions, this rubric and the two answer
sets, labelled only A and B in an order you pick at random and write down.
For each answer set and each question it gives:

- **2:** correct, and covers the digest's key facts for that question.
- **1:** partly right, or right but missing key facts.
- **0:** wrong, or missing.
- **Contradictions:** the number of claims that contradict the digest.

A set's total is out of 10. A claim the digest does not mention is neither
credit nor contradiction. For example, if the digest says "the export job
now retries twice" and an answer says "the export job never retries", that
is one contradiction.

## Run procedure

For each sample:

1. **Recreate the change.** The sample's branch is usually merged and its
   worktree gone. Make a scratch repo under the run's scratch directory that
   borrows the real repo's objects through `.git/objects/info/alternates`.
   Set `origin/<default>` and `origin/HEAD` in it to the sample's base, and
   check out a branch at the sample's head. A `git worktree add` shares the
   real repo's refs, so once the PR has merged its merge-base is the head
   itself and the diff is empty. When the sample spans several PRs off one
   base in the same repo, merge them in the scratch repo only.
2. **Recreate the task.** Make a scratch store with a task file whose
   `repo`, `branch`, `worktree`, `worktrees` and `plan` point at the scratch
   repos, and a dossier holding copies of the task's plan and decisions.
   Point wb-store at it with `TASKS_DIR` and `CODE_DIR`. Confirm with
   `wb-store system check <task> --json` that `view_head` is the sample's
   head.
3. **Write the spec.** A fresh agent follows only this skill and loops on
   `wb-store system check` until it is clean. Record the time it took and
   the final check output. If the diff is too large for the check or the
   page, record that and go on to the next sample.
4. **Collect the two inputs.** Raw: the PR body or bodies, the diff and the
   commit messages, saved as files. System: the route's JSON from
   `GET /t/<task>/system?view=full` and a text dump of the rendered System
   overlay from a headless browser. Stop the server and browser after.
5. **Answer.** Start two fresh agents on the same model and effort, each
   given the five questions and one input. Neither sees the digest, the
   plan, the design record or the other's answers. The System answerer may
   follow the view's own code rows but must not read the diff file by file.
   Time each one.
6. **Score.** Start a fresh scorer with the digest, the questions, this
   rubric and the two sets as A and B. Record its raw output.

## Results

Write the results to the task's dossier under `comprehension/<run>/`,
never to a repo. Name the run, for example `first-run` or `final-run`. Keep
in that folder:

- `results.md`: per sample, the raw and System scores (unblinded after
  scoring), the contradiction counts, each answerer's time, the spec
  writing time and check result, and one paragraph on where the System
  view helped or hurt. Then the totals and the verdict against the stop
  condition.
- Each answer set and the scorer's raw output, one file each.

Delete the scratch repos and stores when the run is recorded.
