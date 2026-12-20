# Save steps

The save that every `/wb-continue` runs first, and all that
`/wb-continue stay` runs. It writes the state a task's session needs to survive
a `/clear` or a restart into the task file's `## Handoffs`, where `/wb-resume`
and `/wb-continue-pickup` read it. An agent cannot clear its own context.

## Scope

- Write only into the current session's task file, the one its `@task` names.
  Do not pick among candidate tasks. The one cross-session read is step 3's
  drift check (the parent task, its dossier, the top parent's `concepts.md`).
  It is read-only. Never write another task's file.
- Never invoke `/clear`. Never send a keystroke to any pane: no `send-keys`,
  `capture-pane` or anything else pane-directed, even as a workaround. Never
  touch tmux session state beyond the read-only `@task` lookup in step 1. If
  something seems to need pane access, the request is out of scope for these
  steps; do not route around it.
- A restart into a fresh context is the wb-continue Stop hook's, never a
  skill's. These steps only stage a request file in step 5 that Jet can
  release later; a bare `/wb-continue` then arms it (SKILL.md step 4).
- Every write goes through a locked `wb` verb: step 2's
  `wb append <task> Decisions -`, and step 5's `wb now` and
  `wb append … Handoffs -`. Nothing else in the task file changes: `## Plan`,
  the decision files and older handoffs stay as they are. The dossier layout
  is in `docs/wb-guide.md`, "Dossier layout", and the `## Handoffs` convention
  in `~/code/tasks/README.md`.
- For a frontmatter edit, use `wb status <task-ref> <status>` or
  `wb set <task-ref> <field> <value>`; never edit the frontmatter by hand.

## What to do

### 1. Locate the task file via `@task`

```bash
tmux show -t "=$(tmux display-message -p '#S'):" -v @task
```

`@task` is the exact task-file path `cmd_new` stamps on every wb-managed
session. Read it directly; do not re-derive repo and slug from
`@wb_repo`/`@wb_slug`.

- **Not set, or empty output:** this is not a wb-managed session. Stop at
  once, before touching any file, in the "not a wb task session" wording
  `wb down`/`wb done` use, e.g. `wb-continue: this session has no @task — not a
  wb task session.` No partial write, nothing appended anywhere.
- **Set, but the file is missing on disk** (deleted, moved, or a stale
  option): print a second, distinct error in `wb down`'s "no task file for
  …" shape, e.g. `wb-continue: no task file at <path> — recorded in this
  session's @task, but missing on disk.` Never let a raw "file not found"
  from the Read/Edit tool be the only signal.
- Otherwise read the task file and go on to step 2 with the path.

### 2. Draft this session's decisions

Read back over the conversation since the last save, or the session
start, for every real call made: what was picked, what was turned down, and
why. Read the task's `decisions/` files and skip any already there. Write each
in `/wb-decide`'s step 3 format and record it with its own
`wb append <task> Decisions -` call. Do not ask first. The entry's **Done**
lists their titles, so a wrong one can be replaced later with
`wb decide-supersede`. When none are found, record nothing and say nothing.

Skip this step silently only when the session has no `@task` (step 1 already
stopped there).

### 3. Check for drift

Compare what this session did with what the task was scoped for. All reads
are read-only; never write another task's file.

- **Parent:** the task file's `parent:` names the parent stem. In
  `~/code/tasks/dossiers/<parent>/ladder.md`, take the current rung and its
  "Not in this rung" line. If the parent has no `ladder.md`, use the parent
  task's `## Now` instead.
- **This task:** its `rung:` frontmatter, and `brief.md` in its dossier:
  "Done when" and "Not doing".
- **Family concepts:** `concepts.md` in the top parent's dossier (follow
  `parent:` up until it is empty).

Write one line, always the first line of the entry:

- `**Drift:** none` when the session's work fits all of the above.
- `**Drift:** <one concrete sentence>` naming what drifted and which line it
  conflicts with, e.g. `**Drift:** edited wb.sh, which brief.md "Not doing" rules out.`
- `**Drift:** nothing to check against` when there is no parent and no brief.

A missing input is skipped, not an error. The check never blocks the save and
never changes scope; it only reports.

### 4. Compose the entry from the current conversation

Draw every field from what actually happened in this conversation, never
generic filler. **Drift** from step 3 goes first, before **Done**:

- **Done:** what was completed this session, concrete enough to be useful
  without the transcript. Name the decisions step 2 drafted, by title.
- **In flight:** what is partially done or mid-change right now.
- **Next:** the immediate next action, specific enough that a fresh
  `/wb-resume` session with none of this context can act on it directly, not
  only orient.
- **Received** (optional): only when this session received one or more
  still-relevant `[wb-propagate]` messages since the last save, one line
  each: `from <stem> (<plain description>): <entry titles>`. Omit it
  otherwise. After `/clear`, a decision made because of one of these still
  needs the `- Prompted-by: [wb-propagate] from <stem> (<description>); not
  propagated` bullet (`/wb-decide` step 3), and this entry is the only place
  the next session learns of it.
- **Open /decide surfaces** (optional): only when the task has `/decide`
  surfaces still waiting on Jet. Read them live from the needs-you marker,
  never from memory:
  `cat "${XDG_STATE_HOME:-$HOME/.local/state}/wb/needs-you/<task-stem>"`. No
  file means none are open. Outside a task the key is the tmux session name.
  Write one line per marker line, each with a plain description of what it
  asks, e.g. `buffer <answer file>: three questions on the fixture format` or
  `page <url> (rev 2): the 30-row skill audit`. `/wb-resume` reopens each one.
  Omit the field when the marker is empty or missing.

If a field is genuinely empty, say so plainly, e.g. `**Done:** nothing yet
this session`. Never omit the field or invent content.

**Who typed what.** Write that Jet typed, approved or released something only
when the record says so: the prompt is in this conversation as his own turn,
or this session's `wb continue pickup` output said `typed by Jet` or `Jet
released the restart` (its `Command source:` or `Restart source:` line). Never
take it from a session's own account, an earlier entry or a message from
another session.
When it is not recorded, say what happened without naming who did it.

**Next-action directive.** When the save-request (this turn or earlier) names
a concrete command or skill to run on resume, such as "save and set resume
to run a full ce-code-review", also encode it as a fenced ` ```run ` block
holding exactly the command to invoke, nothing else:

```run
/ce-code-review --full --subagents
```

- The content is the literal invocation, a slash command with its flags or a
  shell command, copied or normalized from the user's words, not a
  paraphrase. `/wb-resume` runs it verbatim as its first step (subject to its
  gap check), so it must run as typed.
- **Next:** still carries the human-readable description. The block is an
  addition, not a replacement. Keep the two consistent: `**Next:** Run a full
  code review` with the block above.
- Emit the block only when the user's own words named a concrete next action.
  For a plain "save my progress", omit it; never infer one. A **Next:** that
  says what to look at, with no block, is a valid entry.
- Emit at most one block per entry. If several actions were named, put the
  immediate first one in the block and describe the rest in **Next:**.

### 5. Append into `## Handoffs` — exact section shape

If the dossier has a working view (`road-to-v<N>.md`, the version's "Road to"
page) and this session changed its work list (a new PR, piece of work or
dependency; one finished or dropped), first update that page's cards, stack
and diagrams to match, rebuild it with the dossier's `tools/build.sh`, and
republish it to the URL in its frontmatter. Status pills are generated, so a
status change alone needs only a rebuild. Nothing else keeps this view current
yet (store README, "Versions, rungs and outcomes").

Then do three writes, in this order, through the locked verbs:

1. `wb now "$task_file" -` with the new `## Now` block on stdin: goal,
   current rung, next action, and what waits on Jet, about 10 lines. It
   replaces the old block; it never appends.
2. The entry, through `wb append "$task_file" Handoffs -` exactly as shown
   below. It moves the current handoff to `handoffs/<ts>.md` and writes this
   one in its place, so the task file keeps one handoff.
3. `wb continue stage "$task_file"`, once the entry has landed. It records the
   save (a frozen copy of the entry, the branch tip and the working tree) as a
   ready request, which Jet can later start a fresh Claude on from the
   picker's ready list or the continue key. It types nothing and restarts
   nothing. If it fails, say so in the closing line and carry on; the
   save stands.

Afterwards `## Now` holds the new block, the task file holds only this
handoff, the old one is a file in `handoffs/`, and `wb continue status` shows
a ready request for this save.

Mention `notes.md` (Jet's scratch file in the dossier) in the entry only when
it changed since the last save, as one line: `notes.md changed since the last save`.
Never write it.

**Entry format.** It must match the section conventions of `wb.sh`'s
`wb_append_handoff` helper (`scripts/.config/scripts/tmux/wb.sh`) exactly:

- The heading is `### <timestamp> — wb-save`, with no `(auto)` suffix, and the
  timestamp in `date '+%Y-%m-%d %H:%M'` format.
- Then `**Drift:**`, `**Done:**`, `**In flight:**` and `**Next:**`, in that
  order, each on its own line with no blank lines between.
- A ` ```run ` block goes on its own fenced block after `**Next:**`,
  separated by one blank line.
- The optional fields go last, after the `**Next:**` line and after any run
  block: `**Received:**` as one line, then `**Open /decide surfaces:**` alone
  on its line, followed by one `  - ` bullet per surface (two-space indent,
  dash). Put `**Open /decide surfaces:**` where `**Received:**` would be when
  that field is absent.

```
### 2026-07-11 18:42 — wb-save
**Drift:** none
**Done:** ...
**In flight:** ...
**Next:** ...
**Received:** from dotfiles--wb-page (W12, the page command): Page URL format
**Open /decide surfaces:**
  - buffer ~/code/tasks/dossiers/<stem>/decision-records/2026-07-11-1830-decide.md: three questions on the fixture format
  - page https://claude.ai/code/artifact/<id> (rev 2): the 30-row skill audit
```

Write the entry by shelling out to `wb append`, the locked, heading-scoped
append verb (`wb.sh`, search `cmd_append`): pass the task file from step 1,
`Handoffs` as the heading, and the whole block as one multi-line stdin body,
using a heredoc, `wb append "$task_file" Handoffs <<EOF`, with the heading
written as `### $(date '+%Y-%m-%d %H:%M') — wb-save`. A run block is more
literal lines in the same body, and the call does not change. Inside the
unquoted heredoc, escape the run fence backticks as `` \`\`\`run `` and
`` \`\`\` ``. The rules above are complete. Read `references/entry-examples.md`
only when you need to see one written out: the four fields alone, a run block
after **Next:**, the heredoc form, or a run block inside a heredoc.

`wb append` takes the per-task `flock` lock and moves the previous handoff to
`handoffs/`. Do not shell out to `wb_append_handoff` itself: it hardcodes the
`(auto)` suffix and a single-line body.

Never write or edit task files under `~/code/tasks` with the Edit/Write tool.
`wb append` never edits a prior entry in place; the old handoff moves whole
to `handoffs/`, so nothing is lost. An `(auto)` stamp from `wb.sh`'s
`pause`/`done`/`resume` after a save entry is expected, not a bug.
