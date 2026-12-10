---
title: tracks
status: current
tile: Put a task on the Lane or Fix track, so a plan runs to Jet's review with no restart release.
group: skills
kind: guide
updated: 2026-12-05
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

- **Lane** is for a big batch of work. Stages in order: `plan-approved`,
  `build`, `draft-prs`, `haircut`, `review`, `fix-findings`, `fix-now`,
  `cut-stack`, `summary`, `jet-review`, `fix-rebase`, `merge`. It stops at
  `plan-approved`, `jet-review` and `merge`. Its restart cap is lifted
  once you start a run (below).
- **Fix** is for a small fix. Stages: `build`, `haircut`, `review`, `draft-pr`,
  `merge`. It stops at `merge` and keeps the restart cap of 3.

On a tracked task the session commits, pushes and opens draft PRs without
asking, and never merges. Between stopping stages a turn ends with
`**Nothing needed.** Continuing into <stage>.`; `**Needs you:**` appears only at
a stopping stage or a stop condition.

## Try it now

Put a task on the Lane track and park it at the first stopping stage:

```
wb set <task> track lane
wb set <task> stage plan-approved
```

`wb set` refuses a track with no definition and a stage the track does not list.
When you approve the plan, type the command yourself:

```
/wb-continue /ce-work docs/plans/<plan>.md
```

That opens a run. Releasing the waiting restart from the picker, or with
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
| `## Settings` | `cap: none` (a run lifts the restart cap) or `cap: default` |
| `## Stages` | One line per stage: `- <id> \| stop`, or `- <id> \| auto` (continues in the same session), or `- <id> \| auto \| <command>, <command>` (restarts into a fresh session with one of those slash commands) |
| `## Permissions` | Bullets the pick-up prints verbatim |
| `## Stop conditions` | Bullets the pick-up prints verbatim |
| `## Turn endings` | The turn-ending rule, printed verbatim |
| `## Stage notes` | A `### <id>` block per stage, which `/track <id>` carries out |

`/track` is accepted as a stage's command only when followed by exactly that
stage's id. `/ce-work`, `/haircut` and the reviews keep their argument rules from
[wb-continue](wb-continue.html).

**How a run opens and closes.**

| Event | What happens |
|---|---|
| You type `/wb-continue …` while a Lane task sits at a stopping stage | The request is armed and a run opens (a marker file under `wb/continue/run/`) |
| A session arms a restart, or you release one from the picker | No run opens. A session-written restart at a stopping stage waits in the ready list with "stopping stage" |
| Fresh session picks up a restart | `wb continue pickup` sets `stage:` to the stage the command belongs to, and prints the task's track, stage, permissions and overrides |
| Two restarts in a row leave the stage and every branch tip unchanged | The run stops; the next request waits with "no progress" |
| The run's stall count can't be saved | The run stops; the request says the count could not be saved |
| `wb set <task> stage <stopping stage>`, a change of `track:`, or `wb done` | The run closes |

A stage with no restart command (`draft-prs` on Lane, `draft-pr` on Fix) runs in
the session that finished the stage before it, and that session sets `stage:`
itself with `wb set`. The full flow, including the manual removal of a stale run
marker, is in [wb-continue](wb-continue.html).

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

- `wb continue stage` is an existing verb: it records a `/wb-save` as a ready
  request. It has nothing to do with a task's `stage:`.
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
- Only Lane and Fix exist. A Research and a Design track are planned.
- The shape step, the Design exit check and the mutation-testing trial stay by hand.
- Known gap (reopens only on an incident): the track reader, about 140 lines of
  `wb_track_*` and `_wb_track_parse`, still lives in `wb.sh` rather than its own
  sourced file.

## Next steps / reverting

- To take one task off its track: `wb set <task> track --unset` (this also closes
  its run). It then restarts by the untracked rules.
- To stop all automatic restarts: `touch ~/.local/state/wb/disable-continue`.
- Pairs with [wb-continue](wb-continue.html), which decides each restart.
