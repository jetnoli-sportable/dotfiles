---
title: wb-resume
status: current
tile: Pick a task back up after /clear — reads the last /wb-save snapshot and acts on it.
group: skills
kind: guide
updated: 2026-12-05
---

## Overview

The second half of the `/wb-save` → manual `/clear` → `/wb-resume` pair.
Where `/wb-save` writes a rich done/in-flight/next snapshot into the task
file's `## Handoffs` section right before the human clears context by
hand, `/wb-resume` runs in the freshly cleared session and reads that
snapshot back — then **acts** on the recorded next step, the same way a
freshly spawned `/handoff` agent acts on its injected pointer rather than
just acknowledging it. Read-only: it never writes to the task file
itself, and it's not the `wb resume <task>` shell command (see Known
rough edges) — this is conversation-level context re-read, not
worktree/session recreation.

## Try it now

Right after a manual `/clear` that followed a `/wb-save`:

```
/wb-resume
```

The agent states what it found in one line, then continues directly:

```
Read the wb-save entry from 2026-07-14 13:20: done — U3 landed, in
flight — U4. Continuing into: fix roadmap-wb-reconcile.md's status line.
```

If a `wb pause`/`wb done`/`wb resume` cycle happened after the last save,
it states the recorded plan **and** the gap, then asks before proceeding
rather than assuming the old plan still holds.

If the `/wb-save` entry it read carries a fenced `run:` directive (see
[`/wb-save`](wb-save.html)) — a literal next-action command the user
explicitly stated at save time — `/wb-resume` runs that directive directly
instead of re-deriving intent from the `**Next:**` prose, e.g.:

```
Read the wb-save entry from 2026-08-31 10:05: done — parser fix landed.
Continuing into the recorded directive: /ce-code-review --full --subagents
```

This only happens on the no-gap path. If a `wb pause`/`wb done`/`wb
resume` cycle landed after the save, the directive is quoted as part of
"the recorded plan" being confirmed — it is never auto-run across a gap.

## `--continue`: a restart from before the pick-up skill

A session started by a [`/wb-continue`](wb-continue.html) restart opens with
`/wb-continue-pickup <request-id>`, a separate skill. The wb-continue guide
describes it under "How the fresh Claude picks up the save". When that skill is
not installed, the restart types `/wb-resume --continue <request-id>`, and step
0 of this skill runs the same pick-up. Plain `/wb-resume` with no arguments is
unchanged.

## Reference

| Situation | Behavior |
|---|---|
| Recent `/wb-save` entry, nothing after it | States what was read, proceeds straight into the recorded **Next** action |
| Recent `/wb-save` entry with a `run:` directive, nothing after it | States the directive's literal command, then executes it directly — no confirmation needed |
| A terse automatic entry (`wb pause`/`wb done`/`wb resume`) landed after the last `/wb-save` entry | States the recorded next action and the gap, asks to confirm or redirect before acting |
| No terse entry after the save, but `## Plan`/`decisions/`/frontmatter `status:` reads as newer | Treated the same as the gap case above — confirm before acting |
| Reading order | Reads `## Now` first, then the task file's one handoff. If that is an `(auto)` stamp, the rich entry is the newest file in `handoffs/` with `auto: false`, and the auto stamp and any newer auto files are the gap. Freshness check reads `decisions/`; says so if `notes.md` changed |
| `## Handoffs` has only automatic entries, no `/wb-save` entry yet | Says so explicitly, falls back to `## Plan` for context |
| No `## Handoffs` section at all | Says so explicitly, falls back to reading the whole task file |
| No `@task` set on this session | Stops: `wb-resume: <session> has no @task — not a wb task session` |
| `@task` set but the file doesn't exist on disk | Stops: `wb-resume: no task file at <task_file> (from this session's @task) — it may have been moved or deleted` |

## Known rough edges

- **Single current session only.** Operates on whichever task this tmux
  session is already bound to via `@task` — no repo/slug argument, no
  searching across other sessions.
- **Naming collision with `wb resume <task>`, deliberate.** `wb.sh`'s
  `cmd_resume` (`wb.sh:352-390`) is a different, infra-level mechanism
  that recreates a torn-down worktree/tmux session from its task file.
  `/wb-resume` never shells out to it — if the worktree/session
  themselves are gone, run `wb resume <task>` first to get a live
  session back, then `/wb-resume` applies once you're in it.
- **Why the shared name is kept.** The collision was already there when the
  skill was written, and it was kept on purpose. The "Naming collision to
  resolve, not conflate" note in `~/code/tasks/dotfiles--feat-self-handoff.md`
  records the choice. `wb resume <task>` works at the infra level and has its
  own tests in `scripts/.config/scripts/tmux/tests/wb-resume.test.sh`.
  `/wb-resume` works at the conversation level and only re-reads context.
- **Doesn't detect drift with certainty.** The gap check catches
  automatic `wb pause`/`wb done`/`wb resume` entries and an eyeballed
  read of `## Plan`/`decisions/`/status — it isn't a diff against every
  possible out-of-band edit.

## Where the formats are defined

- `~/code/tasks/README.md`, section "Task body", documents the `## Handoffs`
  convention the skill relies on. The task file keeps only the newest entry,
  and older entries are files in the dossier's `handoffs/`. Each entry is a
  terse `(auto)` stamp or a rich `wb-save` entry.
- The "Compose the entry" section of `claude/.claude/skills/wb-save/SKILL.md`
  says when `/wb-save` writes a ` ```run ` block after `**Next:**`. The block
  makes the intended action explicit and machine-readable. It does not change
  the gap check. The skill runs a directive by itself only on the no-gap path.
  Across a gap, it quotes the directive as part of the plan and waits for
  confirmation.
- Only `/wb-save` and `wb.sh`'s automatic stamps write `## Handoffs`. A plan
  change that comes out of a resume conversation goes through a fresh
  `/wb-save`.
- `/wb-save` is the first half of the save, clear, resume pair. Its own skill
  file describes it. `/wb-resume` is the half that reads the snapshot and then
  acts on it, instead of only orienting.

## Next steps / reverting

- Pairs with [`/wb-save`](wb-save.html) — save before clearing, resume
  after. Neither skill invokes `/clear` itself; that stays a manual step.
- If `/wb-resume` ever picks the wrong context back up, the task file's
  `## Handoffs` section is a plain markdown log — read it yourself
  (`nvim` the task file) instead of trusting the skill's summary.
