---
title: tracks
status: current
tile: Put a task on the Full, Quick or Known-fix track, so it runs from intake to Jet's review, stopping only where it should.
group: skills
kind: guide
updated: 2026-12-28
---

## Overview

A **track** is an ordered list of stages for one kind of work. A task records
its track in `track:` and where it is in `stage:` (both are frontmatter fields
in the task file; `wb set` writes them). The track's definition says which
stages stop for you, which restart commands each stage allows, and what the
session may do without asking. `wb continue` reads the definition to decide
which session-written restart may run by itself, and the
[`/track`](wb-continue.md) skill carries out each stage's instructions.

Three tracks ship.

- **Full** (`full`) is for large work: several units, or a stack of PRs. Stages in order:
  `intake`, `research`, `design`, `plan`, `plan-approved`, `build`,
  `review-loop`, `cut-stack`, `summary`, `jet-review`, `fix-rebase`, `merge`.
  It stops at `plan-approved` (you approve the design record and the plan
  together), `jet-review` and `merge`, and at `design` only when it has
  questions for you. Its restart cap is lifted once you start a leg,
  the stretch from one stopping stage to the next (below), and two gates guard its stage moves (below).
- **Quick** (`quick`) is for small work, one branch and one PR, with a design
  question or a plan to write. Stages: `intake`, `design-plan`, `build`,
  `review-loop`, `draft-pr`, `merge`. It stops at `merge`, and at
  `design-plan` only when the design or the plan haircut has questions for you. Its restart cap is 5: the
  build, three review rounds, and one known-fix build that turned out wrong.
- **Known-fix** (`known-fix`) is for a problem whose cause and fix are already
  known. Stages: `intake`, `build`, `review-loop`, `draft-pr`, `merge`.
  There is no design and no planning stage: at `intake` the brief names the
  cause, the fix and done-when, and a one-paragraph `plan.md` in the dossier says
  what changes and how it is proven. The build works from the brief. It stops at
  `merge`. Its restart cap is 4.

**The plan haircut.** Full and Quick run `/haircut plan` on the written plan,
before the build. Two reviewers read it separately, one for over-engineering and
one for gaps. Cuts that touch nothing you answered yourself (an `(asked)` item)
are applied, recorded as `flagged-choice` and shown at the next stop. Anything
else, additions included, is a question that stops the run.

**Review rounds.** One round of `review-loop` is one fresh session: it runs
`/haircut` and `/ce-code-review`, stamps the review, saves the report as
`summary/round-<n>.md` in the task's dossier, then makes its fixes. When the
review reported a P0 or P1 it restarts into the next round, up to 4 rounds on
Full and 3 on the others. Otherwise it goes on to the next stage. When the last
round still reported one, the fix is made and tested, and the next stop tells you
it was not re-reviewed. The pick-up prints `Round: 2 of 4`, counted in the stage
log since the task last entered another stage that writes code, so moving on to
`draft-pr` and back doesn't start the count again. A session's own restart
past the limit waits in the ready list; your release, or a `/wb-continue` you
type, starts another round.

**The line at a stop.** When a task moves to a stopping stage, `wb set` prints one
line from the saved round reports, which the session repeats at `jet-review` and
`merge`: `haircut done · review: 2 rounds, no P0 or P1 left · tests passed`. It
covers the code as of the last round, and it only informs: it never holds a move.

**The summary on small tracks.** At `merge`, Quick and Known-fix write
`summary.md` in the dossier, three lines: what changed, how it was tested and what
is left. Full has the execution summary page instead (below).

**Learnings.** A lesson from a run goes to one place (a hook or lint, a test, a
skill edit or a decision) or is dropped.

**What a run stops for.** A choice that would change a requirement, a scope line
or a key decision of the approved plan. On Quick and Known-fix, which have no
approval stop, that means the brief's done-when and Not doing lines, the plan and
the recorded decisions, as they stood when the build was armed. The session makes
any other reversible choice itself, records it as `flagged-choice` or
`flagged-fix`, and shows it at the next stop.

**Old names.** Full was called `lane` and Quick was called `fix`. Both names
still work wherever a track is named. A task that has `track: lane` or
`track: fix` carries on as it is, and `wb` writes the current name the next time
you set its track. `wb set <task> track full` on a `lane` task is a rename: it
keeps the stage, at any stage. `haircut`, `review` and `fix` were stages of their
own before `review-loop`. A task recorded at one, or a restart armed for one,
carries on in `review-loop`.

**When a known fix turns out wrong.** From the build on, a track can't be
switched, with one exception: `wb set <task> track quick` on a Known-fix task
moves it to `design-plan`. The session designs and plans there, and keeps or
reverts the code as the new design says. The session that wrote the code still
can't review it. The move keeps the restart count, so a late one can reach the
cap; the next restart then waits in the ready list for your release.

On a tracked task the session commits, pushes and opens draft PRs without
asking, and never merges. Between stopping stages a turn ends with
`**Nothing needed.** Continuing into <stage>.`; `**Needs you:**` appears only at
a stopping stage or a stop condition.

## Try it now

Put a task on the Full track at creation, or switch an existing one:

```
wb new --track full <repo> <slug>
wb set <task> track full
```

Either way a task with no stage starts at the track's first, `intake`. The session writes the brief, researches, grills you on
what the docs leave open (it waits only for your answers), plans, and stops at
`plan-approved` with a review page of the design record and the plan. `wb set` refuses a track with no definition and a stage the track does
not list. Once a task has reached a stopping stage, only you, from your own
shell, can switch its track; a session can switch it only before the first
stop. A task on a track always has a stage: `wb set <task> stage --unset` is
refused, and `wb set <task> track --unset` clears both. When you approve the plan, type the command yourself:

```
/wb-continue /ce-work docs/plans/<plan>.md
```

That opens a leg. Releasing the waiting restart from the picker, or with
<kbd>prefix</kbd> <kbd>y</kbd>, opens one too. The session saves and restarts into `build`, and each later
stage restarts into the next one until the lane reaches `jet-review`. There it
publishes the execution summary page (what was built per unit, each default
taken, each finding and its outcome, every PR in merge order) and stops for you.

## Reference

**Definition files.** A track is a short list of stages, and each stage is a
file of its own that any track can list. They are in the `/track` skill,
`claude/.claude/skills/track/`:

| File | Holds |
|---|---|
| `tracks/<name>.md` | `## Settings`: `cap: none` (an open leg lifts the restart cap), a number, or `cap: default` (3). `## Stages`: one `- <id>` line per stage, in order. `## Permissions`, `## Stop conditions` and `## Turn endings`, each optional: the lines only this track has |
| `stages/<id>.md` | `## Settings`: the stage's `kind`, `commands` and facts (below). `## Notes`: what `/track <id>` carries out |
| `shared.md` | The permissions, stop conditions and turn endings every track has. The pick-up prints these, then the track's own |

`old_names:` in a track's settings lists the names it had before.

To add a track, write one file in `tracks/`. Nothing else changes: `wb` takes its
behaviour from the stages it lists. A track can change a stage's setting for
itself, as in `- design | kind: stop`, when the stage file already has that
setting.

| Stage setting | What it does |
|---|---|
| `kind: auto` or `kind: stop` | A `stop` stage waits for you |
| `phase: plan`, `work` or `review` | The phase the [status bar](status-bar.md) highlights for a task at this stage. Every stage needs one; a test checks it, `wb-store` doesn't |
| `commands: /a, /b` | The stage restarts into a fresh session with one of these. Without it, the stage carries on in the same session |
| `writes: <doc>, <doc>` | The standing docs the stage writes: `brief`, `design-record`, `plan`, `review` or `summary`. `none` means no doc, for a track that overrides the setting: Full's `merge` writes none, because its `summary` stage writes the summary |
| `writes_code: yes` | A session that entered this stage can't review the code, and from the first such stage on the track can't be switched, except as `ends_planning` says |
| `max_rounds: <n>` | A loop stage: each fresh session that enters it runs one review round, up to `<n>` by its own restarts. The session reviews before it writes, so entering the stage doesn't bar it from the review |
| `old_writers: <id>, <id>` | Which ids in `replaces` were stages that wrote code first. A session that entered one still can't review |
| `id_chain: from-here` | The ID chain is checked on each move from this stage on |
| `stamp_plan: yes` | Your move off this stage stamps the approved plan |
| `ends_planning: yes` | The plan shows as approved once the task is past this stage. A task on a track with no such stage can switch after its build has started, to a track where this stage is `auto`, and lands on it |
| `switch_to: <id>, <id>` | Where a task here lands when its track is switched and the new track has no such stage: the first of these the new track has |
| `replaces: <id>, <id>` | Old ids of this stage. A task recorded at one still works |

`wb-store` is the only program that reads these files. `wb track show <name>`
prints a track put together, `--section permissions` one of its sections,
`--notes <stage>` one stage's instructions, and `wb track list` the names. `wb`
reads the files in `WB_TRACKS_DIR` when that is set, else in the checkout it runs
from, else in `~/.claude/skills/track`.

A track that is missing or cannot be read fails closed: `wb set` refuses and a
session's restart waits in the ready list. The same happens when `wb-store` is
missing or its build has no `track` command. The message then names `wb-store`:
run `git pull` in `~/code/wb-store`, then `wb-store.sh --bin-path` to rebuild it.
The status bar highlights no phase and leaves out "waiting: you" until then.

`/track` is accepted as a stage's command only when followed by exactly that
stage's id. `/ce-work`, `/haircut` and the reviews keep their argument rules from
[wb-continue](wb-continue.md).

**How a leg opens and closes.**

| Event | What happens |
|---|---|
| You type `/wb-continue …` while a Full task sits at a stopping stage | The request is armed and a leg opens (a marker file under `wb/continue/run/`) |
| A session arms a restart | No leg opens. A session-written restart at a stopping stage waits in the ready list with "stopping stage" |
| You release a restart waiting at a stopping stage (picker, <kbd>prefix</kbd> <kbd>y</kbd> or `wb continue release`) | The stage moves on and a leg opens, as for a typed `/wb-continue`; a release that moves nothing opens none |
| Fresh session picks up a restart | `wb continue pickup` sets `stage:` to the stage the command belongs to, and prints the task's track, stage, permissions and overrides |
| Two restarts in a row leave the stage and every branch tip unchanged | The leg stops; the next request waits with "no progress" |
| The leg's stall count can't be saved | The leg stops; the request says the count could not be saved |
| `wb set <task> stage <stopping stage>`, a change of `track:`, or `wb done` | The leg closes |

A stage with no restart command (Full's `research`, `cut-stack` and `summary`,
Quick's `design-plan`, and `draft-pr`) runs in the session that finished the stage before it, and
that session sets `stage:` itself with `wb set`.

**Full's ID-chain gate.** From `plan` on, every Full stage move (`wb set`, a
session's restart, your release) first runs `id-chain.py --check`. It must find
every requirement citing a design ID and a test, and every built unit citing a
requirement. If not, the move is refused, naming what to fix, and a refused
restart stays refused on release until the check passes. This goes for any track
with a `plan` stage. A move back to an earlier stage, such as `design` to repair
the record, skips the check.

Your move off `plan-approved` also stamps the approved plan, so a later edit to
it with no line under its `### Plan changes` shows as a warning on the summary.
A task on Quick or Known-fix is never checked. The full flow, including the manual removal of
a stale run marker, is in [wb-continue](wb-continue.md).

**The execution summary page.** Full publishes it at intake and at its three
stops, and records each publish with `wb summary-published <task> <link> <slug>`,
so the picker can show the link. Between those it can be out of date, and no
stage move waits on it.

**Fresh-context review.** A code review must come from a session that did not
write the code. The stage log names the session that entered each stage, and
a session that entered a code-writing stage (`build`, and Full's `fix-rebase`)
is refused a review: the haircut gate denies `/ce-code-review` before it starts
(it asks `wb review-fresh <dir> <session-id>`), and `wb reviewed` refuses to
stamp. A session in `review-loop` reviews first and fixes after. The dossier's
`summary/reviews.log` holds the state of the task's worktrees (uncommitted
changes, and the place in git's own log of what was done there) at each round's
pick-up and at each review the gate lets through:

- Before its review, a round's session may add haircut commits, rebase, and merge
  without conflicts. Any other commit, amend, reset or edit and it can't review.
  Code added while resolving a rebase conflict is allowed. Finish the conflict
  with `git add` and `git rebase --continue`: `git commit` counts as any other
  commit.
- After its review, any commit or edit begins its fixes. It can neither review
  nor stamp again. Checking out another branch is no change.
- A session with no line of its own, such as one a `/clear` started mid-round, is
  held to the last line in the log while the task is in `review-loop`.
- At any stage, a session can't review once code has been committed in the task's
  worktrees after that session started.

Each refusal asks for a fresh round (`/wb-continue /track review-loop`) or a fresh
session. Only the task's own worktrees are looked at, so another task's commits
never count. A commit the session makes from some other worktree isn't seen, nor
are uncommitted edits outside `review-loop`. Your own
`wb set <task> stage review-loop` starts a round too, also when the task is
already there: use it when the gate is wrong. The round is for a session you start
afterwards; one already refused for its own changes stays refused. Untracked tasks are not checked. In a review round,
`wb reviewed` also refuses a session that has no review of its own on record.

Known gaps:

- When two open tasks share one worktree, only the first is checked.
- A second clean `/haircut` on one worktree replaces the first one's record. Run
  `/haircut` again to clear that.
- Removing a worktree and adding it again wipes git's log there. A session with a
  line in `summary/reviews.log` is still refused, but the last rule above, which
  goes by when a session started, no longer sees the earlier commits.
  A fix that session committed on another branch of the stack is no longer seen
  either.
- After a branch is moved from outside the worktree, a session that reviews,
  commits a fix on a new branch and checks out the first branch again can review
  again.
- The note `wb set` prints is too strict. A session with no line of its own,
  refused only for an uncommitted edit or for commits from before it started, may
  review after your `wb set`.

**Records and permissions.** The lane writes its own records with `wb append`
(`## Built`, `## Findings`). The formats every track uses, defaults and
follow-ups included, are in the `/track` skill's `references/short-records.md`.
Full's other records, such as `summary/prs.json` (the PRs in merge order) and
`summary/glance.json`, are in `references/records.md`, which only Full loads.
The skill's `SKILL.md` lists each record with the moment it is written. The
execution summary generator is
`claude/.claude/skills/track/scripts/execution-summary.py`. It reads the task
file and its dossier, makes no network call, and writes
`execution-summary.html` into the dossier. The page loads marked, DOMPurify and
Mermaid from cdnjs to render Markdown and diagrams, and shows the plain source
text when they don't load.
Claude Code allows plain commit, push and draft PR creation
(`claude/.claude/settings.recommended.json`); `risky-command-guard.sh` asks on a
push to a default branch and on `--force`, `-f` and `+ref` pushes. `--force-with-lease`
passes.

**Two words that already meant something else.**

- `wb continue stage` is an existing verb: it records a `/wb-continue` save as a
  ready request. It has nothing to do with a task's `stage:`.
- `lanes-check.sh` is about weekend runs of agent work. It has nothing to do with
  a track.

## Known rough edges

- A stale run marker after a crash keeps the cap lifted for that task. Remove it
  by hand (see [wb-continue](wb-continue.md)).
- `wb set <task> stage` checks that the stage exists, not that it is the next one.
  It does refuse a forward jump over a stop stage (`summary` to `fix-rebase` skips
  `jet-review`): set the stop stage first. From a Claude session it also refuses
  any forward move off a stop stage (`jet-review` to `fix-rebase`), so only your
  typed `/wb-continue` or a `wb set` from your own shell moves the task on.
- The 30-minute age limit may send a long stage to the ready list while it waits
  on subagents. Not yet seen in a real run.
- `wb page` and any other direct `wb-store` call read the tracks in `~/.claude`, so
  a new stage file needs a re-stow before they can read the tracks that list it.
- Only Full, Quick and Known-fix exist. There is no track for research or design
  work alone.
- A gate bug blocks every Full stage move. Each refusal names the link it
  failed on; fix that, or move the stage from your own shell after fixing it.
- The shape step, the Design exit check and the mutation-testing trial stay by hand.

## Next steps / reverting

- To take one task off its track: `wb set <task> track --unset` (this also closes
  its leg). It then restarts by the untracked rules.
- To stop all automatic restarts: `touch ~/.local/state/wb/disable-continue`.
- Pairs with [wb-continue](wb-continue.md), which decides each restart.
