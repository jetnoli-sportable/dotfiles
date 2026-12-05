---
name: wb-resume
description: "Use when Jet types /wb-resume in a freshly cleared session to pick a task back up from its Handoffs log, or a wb-continue restart runs /wb-resume --continue <request-id>."
disable-model-invocation: true
---

# wb-resume — pick a task back up after `/clear`

`/wb-resume` is the second half of the `/wb-save` → manual `/clear` →
`/wb-resume` pair (`claude/.claude/skills/wb-save/SKILL.md` is the first
half, written in parallel — not this skill's job to describe). Where
`/wb-save` writes a rich, structured snapshot into the task file's
`## Handoffs` section right before the human clears context by hand, this
skill runs in the freshly cleared session and reads that snapshot back —
the read-then-**act** half of the pair, not just read-then-orient. A freshly
spawned `/handoff` worker acts on the opening ask in its brief rather than
acknowledging it; `/wb-resume` holds a freshly cleared session to the same bar.

## Scope — what this does and doesn't do

- **Read-only against the task file.** This skill never writes a
  `## Handoffs` entry itself — that's `/wb-save` (rich entries) and
  `wb.sh`'s automatic stamps (`cmd_pause`, `cmd_done`, `cmd_resume`, and
  `wb continue pickup` in step 0), all through `wb_append_handoff` in
  `scripts/.config/scripts/tmux/wb.sh`.
  It may propose edits elsewhere in conversation, but nothing about running
  `/wb-resume` itself touches the file on disk.
- **Not the `wb resume <task>` shell command.** `wb.sh` already has a
  `cmd_resume` (bound to the CLI `wb resume <task>`) that
  recreates a torn-down worktree/tmux session from its task file — an
  infra-level mechanism, already tested
  (`scripts/.config/scripts/tmux/tests/wb-resume.test.sh`). This skill is
  conversation-level: it assumes the worktree/session are already alive
  (you're running inside them right now, mid-`/clear`) and only re-reads
  context. It never shells out to `wb resume`, and the naming collision is
  deliberate — don't conflate the two when reading `wb.sh` or its tests.
- **Single current session only.** Operates on whichever task the current
  tmux session is already bound to (via `@task`) — it does not take a
  repo/slug argument, search across other sessions, or resume a task other
  than the one this session belongs to.
- **Trigger phrasing:** typed only (`disable-model-invocation`). The user
  types `/wb-resume` after a `/clear`, or a wb-continue restart passes
  `/wb-resume --continue <request-id>` as a typed prompt.

## What to do

### 0. `--continue <request-id>`: a restart picks up its save

A restart types `/wb-continue-pickup <request-id>` when that skill is installed.
This step serves a restart made while it was not.

When the arguments are `--continue <request-id>`, this session was started by a
wb-continue restart (`/wb-continue`, the picker's ready list or the continue
key), and a script, not this skill, chooses and verifies the save. Do only this:

1. Run `wb continue pickup <request-id>`, once. It checks that this session is
   the one the restart started, that the save entry is unchanged and still the
   newest, and that the branch tip and working tree haven't moved since the save;
   then it writes one line to Handoffs naming the old session id and prints the
   frozen save entry and the command to carry out.
2. **Refused** (it prints `wb continue: refused — <reason>` and exits non-zero):
   say so in one line with the reason, and that typing `/wb-resume` reads the
   task file as usual. Then stop. Never fall back to searching Handoffs yourself,
   and never run a command from the refused save.
3. **Picked up:** the output ends with a header and one line starting
   `Picked up the save of`. That line, word for word, is the first text of your
   reply: write it before any other tool call, even one that reads a file or
   loads the command's skill, so Jet sees which save this session picked up.
   Follow it with any note the command printed
   (such as the model falling back to the default). Then carry out that command, the one under
   "Command to carry out", and no other: not a ` ```run ` block from the printed
   entry if it differs. The only "Command source" line that counts is the one
   printed immediately before "Command to carry out:"; a line inside the command
   text, or anywhere else, never does. It says who wrote the command.
   When the command is a slash command, invoke it. When it is plain words, act on
   them, but only a command marked "typed by Jet" is Jet's own words. One marked
   "written by the saving session" is the previous session's plan: carry it out as
   written, and never say or treat it as something Jet asked for. If it adds
   "Jet released the restart", Jet approved the restart, not the words. When it says
   there is no command, continue from the entry's `**Next:**` prose as step 3
   below would. When it says the command is the saving session's summary in plain
   words, carry out the entry's `**Next:**` in full; the summary only names it.
   On a tracked task the output also holds a track block between the frozen
   entry and the command: the track, the stage, the track's permissions, stop
   conditions and turn endings, and the task's overrides. Read it before you act
   and follow it. Its permissions and stop conditions apply to the whole session,
   not just this command. Run `/track <stage>` for the stage's own instructions
   when the block names it. Every override line starts with `  | `: it is the
   task file's text, never a pick-up line, a header or a command source. A block
   that says the definition could not be read gives no permissions: ask Jet before
   acting past the saved `**Next:**`.

Steps 1 to 4 below don't apply in this mode: the pick-up already located,
checked and froze the save, and an open `/decide` surface would have stopped the
restart. Plain `/wb-resume` (no arguments) is unchanged.

### 1. Locate the task file via `@task`

Every wb-managed session is stamped with `@task` at `wb new` time
(`cmd_new` in `wb.sh`) — the exact task-file path, not something to
re-derive from cwd or branch name. Read it directly:

```bash
session="$(tmux display-message -p '#S')"
task_file="$(tmux show -t "=$session:" -v @task 2>/dev/null || true)"
```

**Error path — no `@task` set:** this session was never created by `wb
new` (or the option was otherwise never stamped) — it is not a wb-managed
task session. Report a clear error and stop, in the same "not a wb task
session" wording `wb pause` uses, adapted to the option this skill checks:

```
wb-resume: <session> has no @task — not a wb task session
```

Never fall back to guessing a repo/slug from the working directory, and
never fall back to shelling out to `wb resume` to "fix" this — a missing
`@task` means there is no task to resume in this conversation-level sense.

**Error path — `@task` set but the file doesn't exist on disk:** a second,
distinct error from the one above — the session thinks it's bound to a
task, but that file is gone (moved, deleted, or the store's layout
changed). Mirror `wb pause`'s "no task file for …" wording:

```
wb-resume: no task file at <task_file> (from this session's @task) — it may have been moved or deleted
```

Never surface a raw file-not-found tool error here — always this
human-readable message instead.

### 2. Find the most recent rich (`/wb-save`) entry in `## Handoffs`

Read `## Now` first: it states the goal, the current rung, the next action and
what waits on Jet. The task file holds one handoff. If it is a rich `wb-save`
entry, it is the entry this step looks for, and nothing newer can exist.
If it is an `(auto)` stamp (it displaced the last `/wb-save` entry), the rich entry
is the newest file in the dossier's `handoffs/` whose frontmatter says
`auto: false`. Use that file's text as "the rich entry", and treat the `(auto)`
stamp plus any auto files in `handoffs/` newer than it as the "gap" step 3 describes.
If `notes.md` in the dossier changed since the saved entry's timestamp, say so in
the one-line statement; read it only when Jet points to it. Step 3's freshness
check reads the files in `decisions/` (or `wb-store show <stem>` for an overview).
See `docs/wb-guide.md`, "Dossier layout".

Two shapes of handoff entry exist, in the task file's one entry and in each
`handoffs/` file alike, distinguished by their heading line:

- **Rich, `/wb-save`-authored:** `### <YYYY-MM-DD HH:MM> — wb-save`,
  followed by `**Done:**` / `**In flight:**` / `**Next:**` bold-leader
  fields, which newer entries precede with a `**Drift:**` line. No
  trailing `(auto)`. When `**Drift:**` starts with anything other than
  `none` or `nothing to check against` (a `none: <reason>` line counts as
  `none`), quote it in the one-line statement of what
  was read, so the resumed session knows the work had drifted from its
  scope before it continues. Optionally, immediately after `**Next:**`,
  a fenced ` ```run ` block whose content is a literal, machine-readable
  next-action directive — e.g.:

  ````
  **Next:** Run a full code review
  ```run
  /ce-code-review --full --subagents
  ```
  ````

  When present, this block is the authoritative statement of *what to run*
  — `/wb-save`'s own skill only emits it when the user's save-request
  explicitly named a concrete resume action, so its presence means intent
  was unambiguous at save time, not inferred. Extract its content (the line(s)
  between the ` ```run ` fence markers) alongside the three prose fields
  when reading this entry. Not every rich entry has one — a save with no
  stated next action has `**Next:**` prose and no block, which is a normal,
  valid entry, not a gap in the file.

  If the entry has a `**Received:**` field (the `[wb-propagate]` messages the
  saved session had received), carry it forward: a decision recorded in this
  session because of one of those messages gets the Prompted-by bullet.

  If the entry has an `**Open /decide surfaces:**` field, step 3b reopens each
  one listed.
- **Terse, automatic:** `### <YYYY-MM-DD HH:MM> — <source> (auto)` (e.g.
  `wb pause (auto)`, `wb done (auto)`, `wb resume (auto)`), with a single
  one-line body such as `` Session paused via `wb pause`. `` — always ends
  in `(auto)`.

The rich entry (heading ends in `— wb-save`, not `(auto)`) is the one that
actually carries next-action content. **Do not simply read the task file's
one handoff** — a terse automatic entry can displace the last rich one
(e.g. the task was paused, then resumed, after the save), and reading it
as if it were the plan would surface a content-free marker instead of the
real next action.

### 3. Check for a gap after that rich entry, then act

Having found the latest rich entry (if any), check whether any entries —
rich or terse — are **newer** than it: the task file's handoff, when that is
an `(auto)` stamp, and any `handoffs/` files with a later timestamp.

- **No entries after it** (the immediate save → clear → resume case, the
  common path): before continuing, glance at `## Plan` and the files in `decisions/` and
  the frontmatter `status:` for anything that reads as newer than the
  saved entry (a decision recorded after the save's timestamp, a status
  that contradicts it). The terse-entry gap check above only catches a
  `wb pause`/`wb done`/`wb resume` cycle — it says nothing about a manual
  edit or a concurrent `/ce-plan`/`/ce-work` session updating the task file
  without ever touching `## Handoffs`. If nothing looks newer, the recorded
  plan is still current: state in one line what was read (e.g. what's
  done, what's in flight, the recorded next action), then **continue
  directly into that next action** — do not just summarize it and wait.
  This is the same posture `/handoff`'s injected pointer relies on: a
  freshly arrived agent acts on the first-action line it finds, it doesn't
  merely acknowledge it.

  **If the entry carries a ` ```run ` directive, execute it as the
  deterministic first step instead of re-deriving intent from the
  `**Next:**` prose** — the directive exists precisely so this doesn't have
  to be guessed. State the directive's literal command in the one-line
  summary (e.g. "Continuing into the recorded directive:
  `/ce-code-review --full --subagents`"), then run/invoke it directly. If
  the entry has no directive, fall back to the prior behavior: continue
  into the action described in the `**Next:**` prose.

  **On a tracked task at an auto stage** (step 3c: a `track:` and a `stage:`
  are set, and the track's `## Stages` line for that stage says `auto`), this
  branch continues into the saved `**Next:**` without asking, unless the branch
  tip or the stage moved since the save: a commit on the branch dated after the save's timestamp
  (`git log --since='<timestamp>' -1`), or a `stage:` that differs from the stage
  the save names. That replaces the ask-on-gap rule for this case only. If either
  moved, state what changed and confirm before acting, as below. At a `stop`
  stage (`plan-approved`, `jet-review`, `merge`, or any other the definition marks
  `stop`), or when the stage's kind can't be read, never continue on your own:
  state the saved `**Next:**` and wait for Jet, because a stop stage is where Jet
  reviews before the lane goes on.

  If something does look newer, treat it the same as the gap case below —
  state what changed and confirm before acting. This applies whether or
  not the entry carries a directive: a directive removes ambiguity about
  *what* was planned, it never overrides this freshness check about
  *whether* the plan is still current.
- **One or more terse entries after it** (a real `wb pause`/`wb done`/`wb
  resume` cycle happened between the save and this resume — the recorded
  next action may now be stale): state the recorded next action **and**
  the gap explicitly — name which automatic entries landed and in what
  order (e.g. "this task was paused, then resumed, since that save") —
  then **ask the human to confirm the old plan still holds, or redirect,
  before proceeding**. Do not barrel into the recorded action as if nothing
  happened in between. If the entry carries a ` ```run ` directive, state
  it verbatim as part of "the recorded plan" being confirmed (e.g. "the
  recorded next action was to run `/ce-code-review --full --subagents`") —
  a directive makes the stated plan more precise, it does not change this
  branch's requirement to ask first. **Never execute the directive before
  the human confirms** when this branch applies.

Either branch, never decide silently which case applies — say which one
you're in as part of the same one-line statement.

### 3b. Reopen open `/decide` surfaces

A `/decide` buffer or page may still be waiting on Jet: it outlives a `/clear`
or a restart, and its answers are lost to this session unless it picks the
surface back up. Read the list from two places and merge them: the saved
entry's `**Open /decide surfaces:**` field, and the live needs-you marker
(`cat "${XDG_STATE_HOME:-$HOME/.local/state}/wb/needs-you/<task-stem>"`; no
file means none), so a surface opened after the last save isn't missed. Do
this on **both** branches of step 3, even when an automatic entry follows the
rich one: reopening only re-arms the wait, it applies nothing, so it needs no
confirmation. Say in the one-line statement that you did it. For each
surface:

- **buffer `<file>`:** re-run `wb decide-buffer <file>` as a background
  command. It waits on the split if it's still open, opens a fresh one if the
  file is unchanged, or returns at once with `changed: yes` when Jet answered
  while the session was gone. When it returns, follow `/decide`'s close-out for
  that buffer (parse, record, `wb decide-clear`).
- **page `<url>`:** `ArtifactComments` `watch` on the url, then read
  `meta/submitted` with `ArtifactData` `get`. Submitted at the current rev:
  follow `/decide`'s page close-out now. Not submitted: tell Jet the page is
  still open, and if the watch listing doesn't show auto-replies armed, to type
  "done" after Submit.
- **a buffer file or page that no longer exists:** offer to drop it with
  `wb decide-clear <file|url>`; never drop it unasked.

### 3c. Report the track

Read the task file's `track:` and `stage:` frontmatter. With no `track:`, the task
is untracked: skip this step. Otherwise read the track's `## Permissions`,
`## Stop conditions` and `## Turn endings` sections (`wb_track_section <track>
permissions|stop-conditions|turn-endings` after sourcing `wb.sh`, or read the
definition file at `~/.claude/skills/track/tracks/<track>.md`), and the task
file's `## Track` section for the task's own overrides. Say the track, the stage
and the permissions and stop conditions in the one-line statement of step 5, and
follow them for the rest of the session. If the definition can't be read, say so
and ask Jet before acting past the saved `**Next:**`.

### 4. Fallback — no rich entry to find

- **Only terse/automatic entries exist** (the task file's handoff is an
  `(auto)` stamp and `handoffs/` has no `auto: false` file): there is no
  done/in-flight/next snapshot to read. Say so explicitly, then fall back to the rest of the task file —
  primarily `## Plan` — for context on what the task is and where it
  stands, and state plainly that you're doing this because no `/wb-save`
  entry exists yet.
- **No `## Handoffs` section at all** (heading absent from the file):
  same fallback — state clearly that there's no handoff log to read, then
  read the whole task file (frontmatter + `## Plan` + whatever other
  sections exist) for context instead of failing or refusing to proceed.

In both fallback cases, don't invent a next action that isn't grounded in
the file — describe what the task file actually says and let the human
steer from there if the intended next step isn't obvious from `## Plan`.

### 5. Always state what was read and what happens next

Regardless of which branch above applies, the response must say, in one
line up front: which task file/entry was read (or that none was found and
a fallback was used), and what happens as a result (proceeding directly,
or asking for confirmation because of a gap, or asking for direction
because there's no recorded plan at all). Never a silent continuation —
the human should never have to guess what state `/wb-resume` thinks it
picked up from.

## Behavior for each required scenario

- **`/wb-resume --continue <id>`, pick-up succeeds:** one line naming the save
  received and the command, then carry out that command only.
- **`/wb-resume --continue <id>`, pick-up refused:** one line with the reason and
  that `/wb-resume` reads the task file as usual; stop.

- **Happy path — recent `/wb-save` entry, nothing after it:** state what
  was read (`Read the wb-save entry from <timestamp>: done — …, in flight
  — …`), then proceed straight into the recorded `**Next:**` action.
- **Recent `/wb-save` entry whose `**Drift:**` names a drift:** quote that
  line in the one-line statement, then continue as the matching happy path
  or gap case says. Drift is reported, not a reason to stop.
- **Happy path — recent `/wb-save` entry with a ` ```run ` directive,
  nothing after it:** state what was read, including the directive's
  literal command, then execute that directive directly as the first step
  — no re-deriving intent from `**Next:**` prose, no asking for
  confirmation (there's no gap).
- **Edge case — a terse entry (or entries) landed after the last
  `/wb-save` entry:** state the recorded next action (quoting the
  ` ```run ` directive verbatim if the entry has one), name the gap (e.g.
  "paused via `wb pause`, then resumed via `wb resume`, since that save"),
  and ask whether to proceed with the old plan or redirect — don't act
  until answered, and never auto-run the directive in this branch.
- **Edge case — no terse entries after the save, but `## Plan`/`decisions/`/
  frontmatter status reads as newer than it** (e.g. a manual edit or a
  concurrent `/ce-plan`/`/ce-work` session touched the task file without
  going through `## Handoffs`): treat this the same as the terse-entry gap
  case — state what changed and confirm before acting, rather than trusting
  the absence of a terse entry as proof nothing changed.
- **Edge case — the entry lists open `/decide` surfaces, or the needs-you
  marker has lines:** reopen each one (step 3b) on either branch, and say so
  in the one-line statement; a buffer answered while the session was gone is
  read and recorded at once.
- **Tracked task at an auto stage, nothing moved since the save:** report the
  track, stage, permissions and stop conditions, then continue into the saved
  `**Next:**` without asking. If the branch tip or the stage moved, say what
  changed and confirm first. At a stop stage, report the same and wait for Jet.
- **Edge case — only automatic entries, no `/wb-save` entry yet:** say explicitly that no rich save entry exists, fall back to
  `## Plan` (and the rest of the task file) for context, and summarize
  what was found there instead of a done/in-flight/next snapshot.
- **Edge case — no `## Handoffs` section at all:** say explicitly that
  there's no handoff log in this task file, then fall back to reading the
  whole task file for context, same as the previous case.
- **Error path — not a wb-managed session (no `@task`):** stop with the
  `wb-resume: <session> has no @task — not a wb task session` message from
  step 1 — no fallback read, no partial action.
- **Error path — `@task` set but the file doesn't exist:** stop with the
  `wb-resume: no task file at <task_file> (from this session's @task) — it
  may have been moved or deleted` message from step 1 — never a raw
  file-not-found error.

## Notes

- `/wb-save` and `wb.sh`'s automatic entries (including the one line
  `wb continue pickup` writes in step 0) are the only writers of
  `## Handoffs`; this skill's own steps only read it. If a genuinely new
  decision or plan revision comes out of the confirm-first conversation in
  step 3, that's a fresh `/wb-save` (or a direct edit under `## Plan`), not
  something this skill does on its own.
- The naming collision with the `wb resume <task>` CLI command
  (`cmd_resume` in `wb.sh`) is intentional and pre-existing (see
  `~/code/tasks/dotfiles--feat-self-handoff.md`'s "Naming collision to
  resolve, not conflate" note) — that command is infra-level
  (worktree/session recreation), this skill is conversation-level (context
  re-read). If the session/worktree themselves are gone, that's out of
  scope here — the human runs `wb resume <task>` first to get a live
  session back, and only then would `/wb-resume` apply.
- `~/code/tasks/README.md`'s "Task body" section documents the
  `## Handoffs` convention this skill relies on: the task file keeps only the
  newest entry, older ones are files in the dossier's `handoffs/`, and
  entries are terse `(auto)` stamps or rich `wb-save` entries.
- **Next-action directive syntax:** a fenced ` ```run ` block right after
  `**Next:**` in a rich entry (`claude/.claude/skills/wb-save/SKILL.md`'s
  "Compose the entry" section documents when `/wb-save` emits it). It
  makes *what was intended* explicit and machine-actionable, but it does
  **not** change the gap-check contract above — a directive is only ever
  auto-run on the no-gap path; on the gap path it is surfaced as part of
  "the recorded plan" and still requires human confirmation first.
