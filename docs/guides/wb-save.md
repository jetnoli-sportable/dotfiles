---
title: wb-save
status: current
tile: Write a structured done/in-flight/next snapshot before a manual /clear.
group: skills
kind: guide
updated: 2026-12-05
---

## Overview

The "save" half of a human-in-the-loop context-reset pair —
[`/wb-resume`](wb-resume.html) is the other half. It exists because an
agent autonomously clearing its own context was tried and hard-blocked:
Claude Code's auto-mode classifier denied an earlier dry-run's attempt to
`tmux send-keys` `/clear` into its own pane, as "an agent self-driving
its own pane to alter its own session/oversight state." `/wb-save`
writes the state that needs to survive the clear; the human runs
`/clear` themselves.

## Try it now

Right before you're about to `/clear`:

```
/wb-save
```

or any of: "save my progress", "checkpoint this", "save state before I
clear". The agent checks the session's work against the task's scope
(the parent's current rung, the brief's "Done when" and "Not doing", the
family's `concepts.md`), composes drift/done/in-flight/next from the actual
conversation, appends it to the task file's `## Handoffs` section, and
confirms in one line (plus a sentence naming what drifted, when it did):

```
Saved to ## Handoffs — /clear when you're ready.
```

If you say what should happen on resume — "wb-save and set resume to run
a full ce-code-review" — the entry also gets a fenced `run:` directive
naming that action literally, so `/wb-resume` can execute it
deterministically instead of re-reading prose:

````
### 2026-08-31 10:05 — wb-save
**Drift:** none
**Done:** landed the parser fix
**In flight:** nothing
**Next:** run a full code review before merging

```run
/ce-code-review --full --subagents
```
````

No directive is written if you don't state a concrete next action — a
plain "save my progress" produces the four-field entry with no directive.

Every save is also staged as a ready request (`wb continue stage`), so you can
carry it on in a fresh context later without visiting the pane:
<kbd>prefix</kbd> <kbd>y</kbd> in the pane, or <kbd>c</kbd> on its picker row
(the row shows **ready to continue** when the save has a next command). To save
and restart in one step, use [`/wb-continue`](wb-continue.html).

## Reference

| Step | What happens |
|---|---|
| Locate the task file | Reads `@task` off the current tmux session (`tmux show -t "=$session:" -v @task`) — never cwd/branch inference |
| Check for drift | Reads, never writes: the parent's `ladder.md` current rung and "Not in this rung" (else the parent's `## Now`), this task's `rung:` and `brief.md` "Done when" / "Not doing", and the top parent's `concepts.md`. Writes one line: `**Drift:** none`, one sentence naming what drifted and which line it conflicts with, or `**Drift:** nothing to check against`. Never blocks the save |
| Compose the entry | **Drift** first, then **Done** / **In flight** / **Next**, drawn from what actually happened this session — a genuinely empty field is stated plainly (`**Done:** nothing yet this session`), never invented |
| Refresh `## Now` first | Runs `wb now <task_file> -` first to replace `## Now` (goal, rung, next action, what waits on you), then the append below, which moves the previous handoff to `handoffs/`. Mentions `notes.md` only if it changed since the last save |
| Append | Shells out to `wb append <task_file> Handoffs` (the locked, heading-scoped append verb) with the four-field block over stdin — never an Edit/Write-tool edit to a task file |
| Stage | Then `wb continue stage <task_file>`: records the save (a frozen copy of the entry, the branch tip, a working-tree hash) as a ready request for a later release. Types nothing, restarts nothing |
| Entry shape | `### <YYYY-MM-DD HH:MM> — wb-save` heading (no `(auto)` suffix — that's reserved for `wb.sh`'s own mechanical `pause`/`done`/`resume` entries), then `**Drift:**`/`**Done:**`/`**In flight:**`/`**Next:**` |
| Next-action directive | Optional last element: a fenced ` ```run ` block right after `**Next:**`, containing the literal command to run on resume — only emitted when the save-request explicitly named one |
| No `@task` set | Stops before touching any file: `wb-save: this session has no @task — not a wb task session.` |
| `@task` set but file missing | Stops: `wb-save: no task file at <path> — recorded in this session's @task, but missing on disk.` |

## Known rough edges

- **Append-only, on purpose.** Never touches any existing content —
  prior `## Handoffs` entries, `## Plan` — so it can't be
  used to correct or edit something already recorded; that's a manual
  task-file edit instead.
- **Never invokes `/clear` itself, never touches tmux state** beyond the
  one read-only `@task` lookup. This is a closed design boundary, not a
  gap — see Overview. Continuing in a fresh context without a manual `/clear`
  is [`/wb-continue`](wb-continue.html)'s job, and even there a Stop hook
  restarts the pane, never a skill.
- **The task file keeps one handoff, not a log:**
  each save moves the old one to `handoffs/`. "Never touches existing content" still
  holds, because the old entry is moved, not edited. See [wb-guide](../wb-guide.html), "Dossier layout".
- **Shared log.** `## Handoffs` also receives `wb.sh`'s own automatic
  `pause`/`done`/`resume` entries. Seeing a terse automatic entry
  interleaved with a rich `/wb-save` one is expected, not a bug.
- **The entry format is a shared contract.** `/wb-resume` reads `/wb-save`
  entries and `wb.sh`'s automatic stamps side by side, so an entry that
  drifts from `wb_append_handoff`'s section conventions breaks resume
  without any error. The skill still writes through `wb append`, not
  `wb_append_handoff`, because that helper hardcodes the `(auto)` suffix and a
  single-line body for its mechanical callers. `wb append`'s multi-line stdin
  form exists for the richer entry. Both take the same per-task `flock` lock
  that `cmd_pause`, `cmd_done`, `cmd_resume` and `handoff.sh` use.
- **Why `**Received:**` goes last.** It follows any ` ```run ` block so the
  run directive keeps its place right after `**Next:**`.

## Next steps / reverting

- Pairs with [`/wb-resume`](wb-resume.html), which reads this same
  `## Handoffs` section back on the other side of a `/clear`.
- Nothing to revert or unwire — skipping `/wb-save` just means
  `/wb-resume` (or a human) falls back to reading `## Plan` cold instead
  of a written snapshot.
