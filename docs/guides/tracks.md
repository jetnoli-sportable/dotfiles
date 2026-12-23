---
title: tracks
status: current
tile: Put a task on the Full, Quick or Known-fix track, so it runs from intake to Jet's review, stopping only where it should.
group: skills
kind: guide
updated: 2026-12-23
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
  `intake`, `research`, `design`, `plan`, `plan-approved`, `build`, `haircut`,
  `review`, `fix`, `cut-stack`, `summary`, `jet-review`, `fix-rebase`, `merge`.
  It stops at `plan-approved` (you approve the design record and the plan
  together), `jet-review` and `merge`, and at `design` only when it has
  questions for you. Its restart cap is lifted once you start a leg,
  the stretch from one stopping stage to the next (below), and two gates guard its stage moves (below).
- **Quick** (`quick`) is for small work, one branch and one PR, with a design
  question or a plan to write. Stages: `intake`, `design-plan`, `build`,
  `haircut`, `review`, `draft-pr`, `merge`. It stops at `merge`, and at
  `design-plan` only when design questions are open. It keeps the restart cap
  of 3: `intake` and `design-plan` share the first session, so `review` is
  the third restart.
- **Known-fix** (`known-fix`) is for a problem whose cause and fix are already
  known. Stages: `intake`, `build`, `haircut`, `review`, `draft-pr`, `merge`.
  There is no design or plan: the brief names the cause, the fix and done-when,
  and the build works from it. It stops at `merge` and has the same restart cap.

**Old names.** Full was called `lane` and Quick was called `fix`. Both names
still work wherever a track is named. A task that has `track: lane` or
`track: fix` carries on as it is, and `wb` writes the current name the next time
you set its track. `wb set <task> track full` on a `lane` task is a rename: it
keeps the stage, at any stage.

**When a known fix turns out wrong.** From the build on, a track can't be
switched, with one exception: `wb set <task> track quick` on a Known-fix task
moves it to `design-plan`. The session designs and plans there, and keeps or
reverts the code as the new design says. The session that wrote the code still
can't review it. The move keeps the restart count, so a late one can reach the
cap of 3; the next restart then waits in the ready list for your release.

On a tracked task the session commits, pushes and opens draft PRs without
asking, and never merges. Between stopping stages a turn ends with
`**Nothing needed.** Continuing into <stage>.`; `**Needs you:**` appears only at
a stopping stage or a stop condition.

## Try it now

Put a task on the Full track at creation, or switch an existing one:

```
wb new --track full <repo> <slug>
wb set <task> track full && wb set <task> stage intake
```

A new task starts at `intake`; an existing one with no stage needs it set. The session writes the brief, researches, grills you on
what the docs leave open (it waits only for your answers), plans, and stops at
`plan-approved` with a review page of the design record and the plan. `wb set` refuses a track with no definition and a stage the track does
not list. Once a task has reached a stopping stage, only you, from your own
shell, can switch its track; a session can switch it only before the first
stop. Only you clear the stage at a stop, and a stage set from blank can't jump
past a stop. When you approve the plan, type the command yourself:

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
| `tracks/<name>.md` | `## Settings`: `cap: none` (an open leg lifts the restart cap) or `cap: default`. `## Stages`: one `- <id>` line per stage, in order. `## Permissions`, `## Stop conditions` and `## Turn endings`, each optional: the lines only this track has |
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
| `commands: /a, /b` | The stage restarts into a fresh session with one of these. Without it, the stage carries on in the same session |
| `writes_code: yes` | A session that entered this stage can't review the code, and from the first such stage on the track can't be switched, except as `ends_planning` says |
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
The status bar leaves out "waiting: you" until then.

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
that session sets `stage:` itself with `wb set`. Full's `review` session fixes
nothing: it restarts into `fix`, so the code is never changed by the session
that reviewed it.

**Full's gates.** Every Full stage move (`wb set`, a session's restart, your
release) passes two checks first, and is refused, naming what to fix, when one
fails. A restart the checks refused stays refused on release until they pass:

- *Live page.* The execution summary must be published at its latest state:
  the session records each publish with `wb summary-published <task> <link>
  <slug>`, and the move is refused while the page rebuilt from the records
  differs from that publish.
- *ID chain.* From `plan` on, `id-chain.py --check` must find every requirement
  citing a design ID and a test, and every built unit citing a requirement. This
  goes for any track with a `plan` stage. A move back to an earlier stage, such as `design` to repair the
  record, skips this check.

Your move off `plan-approved` also stamps the approved plan, so a later edit to
it with no line under its `### Plan changes` shows as a warning on the summary.
A task on Quick or Known-fix is never checked. The full flow, including the manual removal of
a stale run marker, is in [wb-continue](wb-continue.md).

**Fresh-context review.** A code review must come from a session that did not
write the code. The stage log names the session that entered each stage, and
a session that entered a code-writing stage (Full's `build`, `fix` and
`fix-rebase`, the other tracks' `build`) is refused a review: the haircut gate denies
`/ce-code-review` before it starts (it asks `wb review-fresh <dir>
<session-id>`), and `wb reviewed` refuses to stamp. The restart into `review`
gives the review its fresh session. Untracked tasks are not checked.

**Friction and the retro.** Any session in the run can log friction with
`wb friction <task> <kind> "<note>"`, where the kind is `unneeded`, `misled`,
`spun` or `slowed` (your part slowed the run). Notes go to the dossier's
`friction/`, show on the execution summary, and are never asked about mid-run.
At `merge` the session offers the retro, and you can skip it in one word.
`claude/.claude/skills/track/scripts/retro.py <task-file>` prints the run's
time and restarts per stage, your overrides (moves made from your shell),
findings by outcome and the friction notes by stage. From those the session
drafts edits to Full's stage notes as a PR, which you merge or close.

**Records and permissions.** The lane writes its own records with `wb append`
(`## Built`, `## Findings`, `## Merge order`). The formats of every record,
defaults, follow-ups, `summary/prs.json` and `summary/glance.json` included, are in the `/track`
skill's `references/records.md`. The skill's `SKILL.md` lists each record with
the moment it is written and points there, so a stage that writes no record
loads less text. The execution summary generator is
`claude/.claude/skills/track/scripts/execution-summary.py`. It reads the task file and its dossier,
makes no network call, and writes `execution-summary.html` into the dossier. The
page loads marked, DOMPurify and Mermaid from cdnjs to render Markdown and
diagrams, and shows the plain source text when they don't load.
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
- A gate bug blocks every Full stage move. Each refusal names the record or
  link it failed on; fix that, or move the stage from your own shell after
  fixing it.
- The shape step, the Design exit check and the mutation-testing trial stay by hand.

## Next steps / reverting

- To take one task off its track: `wb set <task> track --unset` (this also closes
  its leg). It then restarts by the untracked rules.
- To stop all automatic restarts: `touch ~/.local/state/wb/disable-continue`.
- Pairs with [wb-continue](wb-continue.md), which decides each restart.
