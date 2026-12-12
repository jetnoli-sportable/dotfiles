---
title: /handoff — route a discussion to the right worker
status: current
tile: Route something being discussed right now to a live session, a fresh one, or a helper agent in this very window — without retyping context by hand.
group: workflow
kind: guide
updated: 2026-12-05
---

`/handoff` takes something being discussed in the current conversation and
routes it to the worker that should own it — an already-live tmux session
(switch + clipboard) or a freshly spawned one (`wb new --agent` + inject).
Single-target only: one repo/slug per invocation.

## Try it

Mid-conversation, once a clearly-standalone piece of work has come up:

```
/handoff
```

The skill infers `repo`/`slug` from context (checking `~/code/tasks/` for a
task that already represents this, same lookup the worktree-seeding rule
already uses), seeds or updates that task file, then hands off to
`scripts/.config/scripts/tmux/handoff.sh <repo> <slug>` — no flags to pass,
no path to type by hand.

What happens next depends on whether that repo/slug already has a live
session:

- **Live session exists** → switches you into it and puts a short pointer
  on the clipboard (`wl-copy`), naming the task file. Paste it in whenever
  you're ready.
- **No live session** → `wb new --agent` spawns one, `handoff.sh` polls for
  the boot-ready screen, injects the pointer, then polls for and clears the
  one-time `~/code/tasks/` read-permission prompt automatically. You land
  on a session that's already read its task file and started working.

## The first action lives in the task file, not a flag

Unlike a typical CLI tool, `handoff.sh` takes no `--first-action` flag.
`/handoff` writes a line directly into the target task file's body,
immediately under its title — the exact convention this task file itself
used to bootstrap its own `/ce-plan` pass:

```
**First action when picked up:** `/ce-plan` from this file.
```

Defaults to `/ce-plan`; the skill only picks something else (e.g.
`/ce-work`) when the work is already fully scoped, and always says which
it chose and why. This isn't just a style choice — it also means the
pointer `handoff.sh` injects is a single fixed string with nothing
runtime-variable in it, which is what makes the boot-ready/permission-
prompt anchors safe to match against (see `docs/archive/roadmap-handoff.md`'s
dry-run findings for the mechanical reasoning).

**The brief.** Every new task has `layout: dossier`, so there is no "First action" line.
`/handoff` drafts a `brief.md` in the task's dossier instead: type, why, done
when, not doing, and each claim marked checked or assumed with its date. The
routed worker's first session confirms the blank or assumed fields one question
at a time. See [wb-guide](wb-guide.html), "Dossier layout".

## Why the skill works the way it does

**Why `wb new --planned` is safe when a bare `wb new` is not.** The plan's key
technical decision "Responsibility split"
(`docs/plans/2026-07-11-001-feat-handoff-v1-plan.md`) explains the hazard. If
the skill ran a bare `wb new <repo> <slug>` (no `--agent`, no `--planned`) or
`cmd_new`, the session would already exist by the time `handoff.sh` runs its
own `wb new --agent` moments later. `cmd_new`'s `is_new` check would see it as
existing, so the step that types `claude` into the agent pane would never run.
The boot poller would then wait forever for a process that was never started.
`--planned` returns before it touches a worktree or a tmux session (see its
header comment in `wb.sh`), so it cannot trip that hazard. It creates the file
from `~/code/tasks/TEMPLATE.md`, fills `status: planned` on purpose rather than
`doing`, and never stamps `worktree:` because no worktree exists yet.

**Why the path comes from the sanitized slug.** Every real consumer of the task
path (`wb_seed_task`, `cmd_new`, `cmd_pause`, the board) builds it from the
slug after `wb_sanitize`. Branch-shaped slugs such as `feat/foo-bar` contain a
`/`, so the raw slug and the sanitized slug name two different files. If the
skill wrote to the raw path, it would fill one file with context while
`wb new --agent` seeded a blank one and the worker read that. Nothing would
report the mismatch. Sourcing `wb.sh` to call its own helpers keeps the path in
step with them. Sourcing is safe because the CLI dispatch at the end of
`wb.sh` only fires when the file is executed, the same property
`scripts/.config/scripts/tmux/tests/wb-resume.test.sh` and `handoff.sh` rely
on.

**Why context goes through `wb append`.** The verb is append-only by
construction. It can only add a new record and never changes a byte of
`## Plan`, the decision files or existing follow-ups, so "never overwrite"
holds because of the verb rather than because the agent remembers it.

**Why the opening ask defaults to an align check.** A buffer opened before the
ground is understood comes out mis-shaped. An align check costs the routed
worker little, and it can skip shapes that don't apply. A session that starts
asking questions one at a time in chat costs the requester more. The check is
dropped when nothing is left to decide, because a buffer with no real questions
is worse than none (`/decide` keeps a single or trivial question in chat).

**Why the skill rarely asks.** It runs in a low-ceremony personal workflow
biased toward auto mode, so it asks a clarifying question only when the repo or
the piece being routed is genuinely ambiguous.

**Why the bootstrap-gap warning files no follow-up.** `handoff.sh`'s R11
warning goes to stderr only. It used to file an open item on the spawned task
on every spawn, but nothing on that task could act on it, and identical items
piled up (91 by 12 Dec 2026). The fix is a repo's `.worktree-bootstrap`
manifest, so the skill relays the warning instead.

**Why `handoff.sh` messages carry source references.** A trailing reference
such as `(see wb_bootstrap, wb.sh:142-171)` is for whoever debugs
`handoff.sh`. It is not meant for the user, so the skill may drop it.

## Pane mode — removed 2026-09-14

`/handoff-pane` (a second agent in a split pane of the current tmux window,
sharing this session's worktree) was removed in the 2026-09-14 piece audit —
zero measured usage since it shipped. `/handoff` covers the routing use case:
an already-live session (switch + clipboard) or a freshly spawned one (`wb new
--agent`). If you need a second agent looking at this exact worktree's
uncommitted changes again in the future, that's the gap `/handoff-pane` used
to fill; for now, commit or stash first and route via `/handoff` instead.

## What v1 doesn't do

- **Fan-out.** One discussion → several linked tasks depends on the task
  parent/child relationship — already shipped (PR #17), not just designed.
  The gap is that `/handoff` itself isn't wired to loop over it yet.
  `/handoff` routes the single most relevant target and says so.
- **Instructing an already-busy live agent directly.** The switch path is
  clipboard-only — you paste the pointer in yourself when the agent is
  ready for it, rather than `/handoff` injecting into a pane that might be
  mid-turn on something else.
- **Non-blocking invocation.** Running independently of the current
  turn — not blocking on it, not affecting its response — is a real,
  different idea raised while planning v1, deliberately parked until v1
  has seen real usage (`docs/archive/roadmap-handoff.md` "Follow-on idea").
- **Self-handoff between stages.** Clearing your own context mid-task
  (e.g. after `/ce-plan` finishes, before `/ce-work` starts) is a
  different mechanic entirely — same session, not a different one — and
  its own not-yet-planned follow-up (`docs/archive/roadmap-handoff.md`
  "Follow-on idea: self-handoff between stages").

Full mechanical rationale — the anchor sets, the permission handshake, why
`wb.sh` is never touched, all three dry-run findings — lives in
[`archive/roadmap-handoff.md`](archive/roadmap-handoff.html), not repeated here.
