---
title: tracks
status: current
tile: Put a task on the Lane or Fix track, so it runs from intake to Jet's review, stopping only where it should.
group: skills
kind: guide
updated: 2026-12-12
---

## Overview

A **track** is an ordered list of stages for one kind of work. A task records
its track in `track:` and where it is in `stage:` (both are frontmatter fields
in the task file; `wb set` writes them). The track's definition says which
stages stop for you, which restart commands each stage allows, and what the
session may do without asking. `wb continue` reads the definition to decide
which session-written restart may run by itself, and the
[`/track`](wb-continue.html) skill carries out each stage's instructions.

Two tracks ship.

- **Lane** is for large work, from task creation to merge. Stages in order:
  `intake`, `research`, `design`, `plan`, `plan-approved`, `build`, `haircut`,
  `review`, `fix`, `cut-stack`, `summary`, `jet-review`, `fix-rebase`, `merge`.
  It stops at `plan-approved` (you approve the design record and the plan
  together), `jet-review` and `merge`, and at `design` only when it has
  questions for you. Its restart cap is lifted once you start a leg,
  the stretch from one stopping stage to the next (below), and two gates guard its stage moves (below).
- **Fix** is for small work. Stages: `intake`, `design-plan`, `build`,
  `haircut`, `review`, `draft-pr`, `merge`. It stops at `merge`, and at
  `design-plan` only when design questions are open. It keeps the restart cap
  of 3: `intake` and `design-plan` share the first session, so `review` is
  the third restart.

On a tracked task the session commits, pushes and opens draft PRs without
asking, and never merges. Between stopping stages a turn ends with
`**Nothing needed.** Continuing into <stage>.`; `**Needs you:**` appears only at
a stopping stage or a stop condition.

## Try it now

Put a task on the Lane track at creation, or switch an existing one:

```
wb new --track lane <repo> <slug>
wb set <task> track lane && wb set <task> stage intake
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

**Definition files.** One markdown file per track, in the `/track` skill:
`claude/.claude/skills/track/tracks/lane.md` and `fix.md`. `wb` looks in
`WB_TRACKS_DIR`, then `~/.claude/skills/track/tracks`, then the same path inside
the checkout. A definition that is missing or cannot be parsed fails closed:
`wb set` refuses and a session's restart waits in the ready list.

| Section | Holds |
|---|---|
| `## Settings` | `cap: none` (an open leg lifts the restart cap) or `cap: default` |
| `## Stages` | One line per stage: `- <id> \| stop`, or `- <id> \| auto` (continues in the same session), or `- <id> \| auto \| <command>, <command>` (restarts into a fresh session with one of those slash commands) |
| `## Permissions` | Bullets the pick-up prints verbatim |
| `## Stop conditions` | Bullets the pick-up prints verbatim |
| `## Turn endings` | The turn-ending rule, printed verbatim |
| `## Stage notes` | A `### <id>` block per stage, which `/track <id>` carries out |

`/track` is accepted as a stage's command only when followed by exactly that
stage's id. `/ce-work`, `/haircut` and the reviews keep their argument rules from
[wb-continue](wb-continue.html).

**How a leg opens and closes.**

| Event | What happens |
|---|---|
| You type `/wb-continue …` while a Lane task sits at a stopping stage | The request is armed and a leg opens (a marker file under `wb/continue/run/`) |
| A session arms a restart | No leg opens. A session-written restart at a stopping stage waits in the ready list with "stopping stage" |
| You release a restart waiting at a stopping stage (picker, <kbd>prefix</kbd> <kbd>y</kbd> or `wb continue release`) | The stage moves on and a leg opens, as for a typed `/wb-continue`; a release that moves nothing opens none |
| Fresh session picks up a restart | `wb continue pickup` sets `stage:` to the stage the command belongs to, and prints the task's track, stage, permissions and overrides |
| Two restarts in a row leave the stage and every branch tip unchanged | The leg stops; the next request waits with "no progress" |
| The leg's stall count can't be saved | The leg stops; the request says the count could not be saved |
| `wb set <task> stage <stopping stage>`, a change of `track:`, or `wb done` | The leg closes |

A stage with no restart command (Lane's `research`, `cut-stack` and `summary`,
Fix's `design-plan` and `draft-pr`) runs in the session that finished the stage before it, and
that session sets `stage:` itself with `wb set`. Lane's `review` session fixes
nothing: it restarts into `fix`, so the code is never changed by the session
that reviewed it.

**Lane's gates.** Every Lane stage move (`wb set`, a session's restart, your
release) passes two checks first, and is refused, naming what to fix, when one
fails. A restart the checks refused stays refused on release until they pass:

- *Live page.* The execution summary must be published at its latest state:
  the session records each publish with `wb summary-published <task> <link>
  <slug>`, and the move is refused while the page rebuilt from the records
  differs from that publish.
- *ID chain.* From `plan` on, `id-chain.py --check` must find every
  requirement citing a design ID and a test, and every built unit citing a
  requirement. A move back to an earlier stage, such as `design` to repair the
  record, skips this check.

Your move off `plan-approved` also stamps the approved plan, so a later edit to
it with no line under its `### Plan changes` shows as a warning on the summary.
A task on another track is never checked. The full flow, including the manual removal of a stale run
marker, is in [wb-continue](wb-continue.html).

**Fresh-context review.** A code review must come from a session that did not
write the code. The stage log names the session that entered each stage, and
a session that entered a code-writing stage (Lane's `build`, `fix` and
`fix-rebase`, Fix's `build`) is refused a review: the haircut gate denies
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
drafts edits to Lane's stage notes as a draft PR, which you merge or close.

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
  the Lane track.

## Known rough edges

- A stale run marker after a crash keeps the cap lifted for that task. Remove it
  by hand (see [wb-continue](wb-continue.html)).
- `wb set <task> stage` checks that the stage exists, not that it is the next one.
  It does refuse a forward jump over a stop stage (`summary` to `fix-rebase` skips
  `jet-review`): set the stop stage first. From a Claude session it also refuses
  any forward move off a stop stage (`jet-review` to `fix-rebase`), so only your
  typed `/wb-continue` or a `wb set` from your own shell moves the task on.
- The 30-minute age limit may send a long stage to the ready list while it waits
  on subagents. Not yet seen in a real run.
- The Go store reader (`wb-store`) still parses the old `path` field and shows
  neither `track` nor `stage`.
- Only Lane and Fix exist. A Research and a Design track wait for Lane v2's
  sign-off.
- A gate bug blocks every Lane stage move. Each refusal names the record or
  link it failed on; fix that, or move the stage from your own shell after
  fixing it.
- The shape step, the Design exit check and the mutation-testing trial stay by hand.
- Known gap (reopens only on an incident): the track reader, about 140 lines of
  `wb_track_*` and `_wb_track_parse`, still lives in `wb.sh` rather than its own
  sourced file.

## Next steps / reverting

- To take one task off its track: `wb set <task> track --unset` (this also closes
  its leg). It then restarts by the untracked rules.
- To stop all automatic restarts: `touch ~/.local/state/wb/disable-continue`.
- Pairs with [wb-continue](wb-continue.html), which decides each restart.
