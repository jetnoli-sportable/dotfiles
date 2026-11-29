---
name: wb-save
description: Write a rich, structured snapshot of the current session's progress — what's done, what's in flight, the immediate next action — into the current task file's `## Handoffs` section, so the human can safely `/clear` without losing continuity. Use when the user types `/wb-save`, or says "save my progress", "checkpoint this", "save state before I clear", "write a handoff snapshot" — always immediately before a manual `/clear`. Locates the task file via the current tmux session's `@task` option, never cwd/branch inference. Append-only; never invokes `/clear` or touches its own pane or tmux state itself (the one exception: decisions accepted in its shelf review are messaged to affected live family sessions).
---

# wb-save

`/wb-save` is the "save" half of a human-in-the-loop context-reset pair for
a single task's own session — `/wb-resume` (a sibling skill, not this one)
is the other half. It exists because an agent autonomously clearing its own
context was tried and hard-blocked: Claude Code's auto-mode classifier
denied an earlier dry-run's attempt to `tmux send-keys` `/clear` into its
own pane, twice, both times as "an agent self-driving its own pane to alter
its own session/oversight state." `/wb-save` writes the state that needs
to survive the clear; the human runs `/clear` themselves.

> **Store-only field/status edits:** never Edit/Write a task file's frontmatter by
> hand — `wb status <task-ref> <planned|paused|doing|review>` flips status and
> `wb set <task-ref> <field> <value>` (any field `wb help` lists) writes any
> other frontmatter field under the task lock, both refusing when a live session owns the task.

## Scope — what this does and doesn't do

- **Writes into the current session's task file only.** No picking among
  multiple candidate tasks — the tmux session this skill runs in names its own
  task file via `@task`. The cross-session reads are the propagate call at the
  end of step 2's shelf review (`/wb-decide` step 6), which reads which family
  sessions are live and their task files, and step 3's drift check, which reads
  the parent task, its dossier and the top parent's `concepts.md`. Both are
  read-only; neither ever writes another task's file.
- **Never invokes `/clear`, never sends any keystroke to any pane, never
  touches tmux session state beyond the one read-only `@task` lookup in
  step 1.** This boundary is load-bearing, not incidental caution — see
  the intro above. Don't attempt `send-keys`, `capture-pane`, or anything
  else pane-directed as a workaround; if something seems to need it,
  that's a sign the request is out of scope for this skill, not a gap to
  route around. Continuing in a fresh context without a manual `/clear` is
  `/wb-continue`'s job, and even there a Stop hook does the restart, never a
  skill; this skill only stages a request file (step 5) that Jet can release
  later. One narrow exception: when step 2's review records decisions,
  `/wb-decide` step 6 may read `wb family --sessions` (a read of other sessions'
  `@task`) and ListAgents, and send `[wb-propagate]` messages with SendMessage to
  *other* sessions it affects. Nothing is ever sent to this session's own pane.
- **Dossier layout:** step 5 first replaces `## Now` through `wb now`, and
  `wb append … Handoffs -` then moves the previous handoff to `handoffs/` instead
  of piling it up. See `docs/wb-guide.md`, "Dossier layout".
- **Append-only.** Never overwrites any existing content in the task file —
  including prior `## Handoffs` entries, `## Plan`, the decision files, or
  anything else already there. The other writes are decision records: step 2
  records the session's own decisions through `wb append <task> Decisions -`,
  and in step 2's checkpoint review, when Jet accepts a shelved decision draft it goes in through
  `wb append <task> Decisions -`, and the `wb-capture.sh` verbs (`sweep`,
  `shelved`, `accept`, `dismiss`, `keep`) move or log drafts; they read the pane's
  capture id themselves, and this skill still sends nothing to any pane. Nothing else.
- **Trigger phrasing:** `/wb-save`, "save my progress", "checkpoint this",
  "save state before I clear", "write a handoff snapshot".

## What to do

### 1. Locate the task file via `@task`

```bash
tmux show -t "=$(tmux display-message -p '#S'):" -v @task
```

This mirrors the session-option lookup convention `cmd_pause`/`cmd_done`
already use (`scripts/.config/scripts/tmux/wb.sh:816-820`), but reads
`@task` directly — the exact task-file path `cmd_new` already stamps onto
every wb-managed session (`wb.sh:334-336`) — instead of re-deriving
`repo`/`slug` from `@wb_repo`/`@wb_slug` and reconstructing the path by
hand.

- **Not set / empty output** — this is not a wb-managed session. Stop
  immediately, before touching any file. Tell the user clearly, in the
  same error class `cmd_pause`/`cmd_done` already produce for a missing
  `@wb_repo`/`@wb_slug` (`wb.sh:820`: `"$session has no @wb_repo/@wb_slug —
  not a wb task session"`) — e.g. `wb-save: this session has no @task —
  not a wb task session.` No partial write, nothing appended anywhere.
- **Set, but the file it points to doesn't exist on disk** (deleted,
  moved, or a stale option left over from a torn-down task) — this is a
  second, distinct error. Don't let a raw "file not found" from the
  Read/Edit tool be the only signal the user sees. Mirror `cmd_pause`'s own
  shape for this case (`wb.sh:824`: `"no task file for $repo/$slug
  ($task_file)"`) — e.g. `wb-save: no task file at <path> — recorded in
  this session's @task, but missing on disk.`
- Otherwise, proceed to step 2 with the path in hand.

### 2. Draft this session's decisions, then review the shelved drafts

**Draft first.** Read back over the conversation since the last `/wb-save` (or
the session start) for every real call that got made: what was picked, what
was turned down, and why. Skip any already in the task's `decisions/` (read the
files), and any a shelved draft already covers
(`~/.config/scripts/tmux/wb-capture.sh shelved --task <stem>` lists them; the
review below settles those). Write each one in `/wb-decide`'s step 3 format and record it with its
own `wb append <task> Decisions -` call. Don't ask before each one; the entry's
**Done** lists their titles, so a wrong one can be replaced later with
`wb decide-supersede`. None found is fine: say nothing. This replaces waiting
for the background sweep to find them.

**Then review the shelf.** Run `/wb-decide`'s step 2b, the shared checkpoint review procedure, here: one
`wb-capture.sh sweep` (Bash `timeout: 300000`), its result line in one sentence,
then each of this task's shelved drafts one at a time for accept / edit / dismiss
/ leave. Dismiss a draft that duplicates a decision recorded in the drafting step
above. Don't restate the procedure here; follow it there. Do it before composing
the entry so the entry can say how many decisions were recorded, dismissed or left.

Skip this step silently only when the session has no `@task` (step 1 already
stopped there). Otherwise always run it: when capture is disabled or muted the sweep
prints its `skipped:` line and the review of any existing shelved drafts still runs.

### 3. Check for drift

Compare what this session did with what the task was scoped for. All reads are
read-only; never write another task's file.

- **Parent:** the task file's `parent:` names the parent stem. In
  `~/code/tasks/dossiers/<parent>/ladder.md`, take the current rung and its "Not
  in this rung" line. If the parent has no `ladder.md`, use the parent task's
  `## Now` instead.
- **This task:** its `rung:` frontmatter, and `brief.md` in its dossier: "Done
  when" and "Not doing".
- **Family concepts:** `concepts.md` in the top parent's dossier (follow `parent:`
  up until it is empty).

Write one line, always the first line of the entry:

- `**Drift:** none` when the session's work fits all of the above.
- `**Drift:** <one concrete sentence>` naming what drifted and which line it
  conflicts with, e.g. `**Drift:** edited wb.sh, which brief.md "Not doing" rules out.`
- `**Drift:** nothing to check against` when there is no parent and no brief.

A missing input is skipped, not an error. The check never blocks the save and
never changes scope; it only reports.

### 4. Compose the entry from the current conversation

Draw the fields from what has actually happened in this
conversation — never generic filler. **Drift** comes from step 3 and goes first,
before **Done**:

- **Done** — what has actually been completed this session, concrete and
  specific enough to be useful without the rest of the transcript. Name the
  decisions step 2 drafted, by title. If step 2 reviewed shelved drafts, say
  how many were recorded, dismissed and left.
- **In flight** — what's partially done or mid-change right now.
- **Next** — the immediate next action to take on resume, specific enough
  that a future `/wb-resume` reader (a fresh session with none of this
  conversation's context) can act on it directly, not just orient toward
  it.
- **Received** (optional) — only when this session received one or more
  `[wb-propagate]` messages since the last save that are still relevant, one
  line each: `from <stem> (<plain description>): <entry titles>`. Omit the field
  otherwise. After `/clear`, a decision made because of one of these still
  needs the `- Prompted-by: [wb-propagate] from <stem> (<description>); not
  propagated` bullet (`/wb-decide` step 3), and this entry is the only place the
  next session learns of it. It goes last in the entry, after the `**Next:**`
  line and after any ` ```run ` block, so the run directive keeps its place
  right after `**Next:**`.
- **Open /decide surfaces** (optional) — only when the task has `/decide`
  surfaces still waiting on Jet. Read them live from the needs-you marker,
  never from memory: `cat "${XDG_STATE_HOME:-$HOME/.local/state}/wb/needs-you/<task-stem>"`
  (no file means none are open; outside a task the key is the tmux session
  name). One line per marker line, each with a plain description of what it
  asks, e.g. `buffer <answer file>: three questions on the fixture format` or
  `page <url> (rev 2): the 30-row skill audit`. It goes after `**Received:**`
  (or where that field would be), last in the entry. `/wb-resume` reopens each
  one. Omit the field when the marker is empty or missing.

If a field is genuinely empty (e.g. the session just started and nothing
is done yet), say so plainly — `**Done:** nothing yet this session` —
rather than omitting the field or inventing content to fill it.

**Next-action directive (optional fourth element).** Jet frequently states
the intended resume action in his own save-request itself — "wb-save and
set resume to run a full ce-code-review", "set the ce-plan as next step on
resume". When the save-request (this turn, or earlier in the conversation)
names a concrete command/skill to run on resume, don't just fold that into
the prose `**Next:**` field — also encode it as a literal, machine-readable
directive: a fenced ` ```run ` block containing exactly the command to
invoke, nothing else:

```run
/ce-code-review --full --subagents
```

- The block's content is the literal invocation — a slash command with its
  flags, or a shell command — copied/normalized from what the user said,
  not a paraphrase. `/wb-resume` executes this string verbatim as its first
  step (subject to its own gap-check guardrail), so it must be something
  that can actually run as typed.
- The prose `**Next:**` field still carries the human-readable description
  of the next action (it's read by a human skimming `## Handoffs`, and by
  `/wb-resume`'s fallback path when no directive is present) — the fenced
  block is an *addition*, not a replacement. Keep them consistent: `**Next:**
  Run a full code review` alongside a ` ```run\n/ce-code-review --full
  --subagents\n``` ` block naming the same action.
- **Only emit this block when the user's own words named a concrete next
  action.** If the save-request is a plain "save my progress" with no
  stated resume intent, omit the block entirely — never invent a directive
  to fill it. A `**Next:**` field describing what to look at (not what to
  run) with no block is a normal, valid entry.
- Emit at most one ` ```run ` block per entry — if multiple actions were
  named, pick the immediate first one for the block and describe the rest
  in the `**Next:**` prose (`/wb-resume` only ever acts on the first step
  anyway; sequencing beyond that is a human/planning concern).

### 5. Append into `## Handoffs` — exact section shape

Do two writes, in this order, both through the locked verbs:

1. `wb now "$task_file" -` with the new `## Now` block on stdin: goal, current
   rung, next action, and what waits on Jet, about 10 lines. It replaces the old
   block; it never appends.
2. The rich entry below, through `wb append "$task_file" Handoffs -` exactly as
   shown. That verb moves the task file's current handoff to
   `handoffs/<ts>.md` and writes this one in its place, so the task file keeps
   one handoff.
3. `wb continue stage "$task_file"`, once the entry has landed. It records the
   save (a frozen copy of the entry, the branch tip and the working tree) as a
   ready request, so Jet can later start a fresh Claude on exactly this save
   from the picker's ready list or with the continue key, without visiting the
   pane. It types nothing and restarts nothing. If it fails, say so in the step 6
   line and carry on; the save itself stands.

Mention `notes.md` (Jet's scratch file in the dossier) in the entry only when it
changed since the last save, one line: `notes.md changed since the last save`.
Never write it.

If the dossier has a working view (`road-to-v<N>.md`, the version's "Road to"
page) and this session changed its work list (a new PR, piece of work or
dependency; one finished or dropped), update that page's cards, stack and
diagrams to match, rebuild it with the dossier's `tools/build.sh` and republish
it to the URL in its frontmatter, before the two writes above. Status pills
are generated, so a status change alone needs only a rebuild. Until the task
page generates this view, nothing else keeps it current (store README,
"Versions, rungs and outcomes").

This must match `wb.sh`'s own `wb_append_handoff` helper
(`scripts/.config/scripts/tmux/wb.sh`, search `wb_append_handoff`) section
conventions exactly — `/wb-resume` and `wb.sh`'s own automatic
pause/done/resume entries share this one append-only log, so a drift here
silently breaks that shared contract:

- **Entry format** — a `### <timestamp> — wb-save` heading (no `(auto)`
  suffix; that suffix belongs only to `wb.sh`'s own terse mechanical
  entries), timestamp in the same `date '+%Y-%m-%d %H:%M'` format, followed
  by four bold-leader fields, `**Drift:**` first:

```
### 2026-07-11 18:42 — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...
```

When a next-action directive applies (see above), it goes on its own
fenced block after `**Next:**`, separated by a blank line:

````
### 2026-07-11 18:42 — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...

```run
/ce-code-review --full --subagents
```
````

The optional trailing fields go last, `**Received:**` then `**Open /decide
surfaces:**`, each surface on its own indented line:

```
### 2026-07-11 18:42 — wb-save
**Done:** ...
**In flight:** ...
**Next:** ...
**Received:** from dotfiles--wb-page (W12, the page command): Page URL format
**Open /decide surfaces:**
  - buffer ~/code/tasks/dossiers/<stem>/decision-records/2026-07-11-1830-decide.md: three questions on the fixture format
  - page https://claude.ai/code/artifact/<id> (rev 2): the 30-row skill audit
```

- Shell out to `wb append` — the locked, heading-scoped append verb
  (`scripts/.config/scripts/tmux/wb.sh`, search `cmd_append`) every
  agent-mediated task-file write in this codebase now goes through, instead
  of an Edit-tool write. Pass the task file resolved in step 1, `Handoffs`
  as the heading, and the whole four-line block above as one multi-line
  body via stdin:

```bash
wb append "$task_file" Handoffs <<EOF
### $(date '+%Y-%m-%d %H:%M') — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...
EOF
```

  With a next-action directive, the fenced ` ```run ` block is just more
  literal lines inside the same stdin body — nothing about the `wb append`
  invocation changes:

```bash
wb append "$task_file" Handoffs <<EOF
### $(date '+%Y-%m-%d %H:%M') — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...

\`\`\`run
/ce-code-review --full --subagents
\`\`\`
EOF
```

  `wb append` takes the per-task `flock` lock itself (the same one every
  other task-file writer in this codebase — `wb.sh`'s own `cmd_pause`/
  `cmd_done`/`cmd_resume`, and `handoff.sh` — already goes through) and
  moves the previous handoff out and writes the new one into
  `## Handoffs`. **Do not shell out to
  `wb_append_handoff` itself** — that helper hardcodes the `(auto)` suffix
  meant for its own mechanical callers (`cmd_pause`/`cmd_done`/
  `cmd_resume`) and writes a single-line message body, not this
  four-field structured entry; `wb append`'s multi-line stdin form exists
  specifically for this richer shape.
- **Never write or edit task files under `~/code/tasks` with the Edit/Write
  tool.** `wb append` is append-only by construction — it can only ever add
  a new block under a named heading, never touch a byte of what's already
  there — so shelling out to it *is* the "never overwrite every prior
  character" guarantee this section always carried; there is no separate
  manual-carefulness step left to describe.

### 6. Tell the user, relay, and stop

One line confirming the save landed and that running `/clear` is the next
manual step — e.g. `Saved to ## Handoffs — /clear when you're ready.` When
step 3 found drift, add one sentence saying what drifted.

Never invoke `/clear` yourself, never send it (or anything else) via
`tmux send-keys`, never touch tmux session state beyond the read-only
`@task` lookup in step 1. Step 5's `wb continue stage` writes a state file under
`~/.local/state/wb/continue/`, not tmux state; the restart that may follow is the
wb-continue hook's, started by Jet's release. This is intentional, not an oversight to work
around — see the intro above for why it's a closed door, not an open
question. The only exception is step 2's propagate call (see Scope), which
messages *other* sessions and never this one.

## Test scenarios (behavior to follow for each)

- **Happy path:** mid-task session, `/wb-save` run — read `@task`, read the
  task file, compose drift/done/in-flight/next from actual conversation content,
  append the entry under `## Handoffs`, confirm in one line.
- **Save order:** `wb now` then `wb append … Handoffs -` then `wb continue stage`;
  afterwards `## Now` holds the new block, the task file holds only this handoff,
  the old one is a file in `handoffs/`, and `wb continue status` shows a ready
  request for this save.
- **Drift — work matches the brief:** the entry's first line is `**Drift:** none`.
- **Drift — the session touched something the brief's "Not doing" lists** (e.g.
  the brief rules out `wb.sh` changes and the session edited `wb.sh`): the
  `**Drift:**` line names it and the line it
  conflicts with, and the step 6 reply adds a sentence saying so. The save still
  lands.
- **Drift — parent has no `ladder.md`:** compare against the parent task's
  `## Now` instead.
- **Drift — no parent and no brief:** `**Drift:** nothing to check against`; the
  save proceeds.
- **Drift — save with a `run` directive:** `**Drift:**` is the first field, the
  ` ```run ` block stays directly after `**Next:**`, and `**Received:**` stays
  last.
- **Session decisions drafted:** step 2 records each real call not already in
  `decisions/` with its own `wb append … Decisions -`, without asking first,
  and **Done** names them by title. A session that decided nothing records
  nothing.
- **Edge case — shelved drafts waiting:** step 2 runs the `/wb-decide` step 2b
  procedure (sweep, then each draft: accept / edit / dismiss / leave) before the
  Handoffs entry, and the entry's **Done** says how many were recorded, dismissed and
  left. If the sweep prints `skipped:` or `failed:`, say so and still review the
  drafts already shelved.
- **Edge case — the shelf review records a decision:** step 2b's own item 5 runs
  `/wb-decide` step 6 once for the batch, and the Handoffs entry's **Done** can
  quote its confirm line. A `/clear` and then another `/wb-save` doesn't send it
  again, because each review propagates only the entries it recorded.
- **Edge case — not a wb-managed session (no `@task` set):** stop before
  touching the file at all; one clear error line, no partial write
  anywhere.
- **Edge case — `@task` is set but the file it points to doesn't exist on
  disk:** a distinct, clear error mirroring `cmd_pause`'s "no task file
  for ..." shape — never let this surface as a bare file-not-found from
  the Read/Edit tool.
- **Integration note:** `/wb-save` → a manual `/clear` → `/wb-resume` (a
  sibling skill, not this one) is the intended round-trip. `/wb-resume`
  reads this same `## Handoffs` section back to pick the work up; nothing
  about its internals needs to be understood here.
- **Edge case — save-request names an explicit next action:** e.g.
  "wb-save and set resume to run a full ce-code-review" — compose the
  entry as usual, and additionally append the ` ```run ` directive block
  described above so `/wb-resume` can act on it deterministically instead
  of re-deriving intent from the `**Next:**` prose.
- **Edge case — save-request names no explicit next action:** e.g. plain
  "save my progress" — compose `**Drift:**`/`**Done:**`/`**In flight:**`/`**Next:**` as
  usual and omit the directive block entirely; don't infer one.

## Notes

- The task file keeps one handoff; every write moves the previous one to the
  dossier's `handoffs/`. Entries from `/wb-save` and from `wb.sh`'s own
  automatic `pause`/`done`/`resume` stamps interleave there in time order, so
  an `(auto)` stamp in the task file after a rich `/wb-save` entry is
  expected, not a bug.
- `~/code/tasks/README.md` documents the `## Handoffs` convention for the
  whole task-store schema.
- **Next-action directive syntax:** a fenced ` ```run ` block (its content
  the literal command to run) is the machine-readable counterpart to the
  prose `**Next:**` field — added specifically so `/wb-resume` doesn't have
  to re-derive an explicitly stated resume intent from prose. See "Compose
  the entry" above for when to emit it and "Entry format" for its exact
  placement.
