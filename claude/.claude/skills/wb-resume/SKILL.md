---
name: wb-resume
description: "Use when Jet types /wb-resume in a freshly cleared session to pick a task back up from its Handoffs log, or a wb-continue restart runs /wb-resume --continue <request-id>."
disable-model-invocation: true
---

# wb-resume — pick a task back up after `/clear`

`/wb-resume` runs in a freshly cleared session. It reads back the snapshot
`/wb-save` wrote to the task file's `## Handoffs` section, then acts on it.
Hold it to the same bar as a fresh `/handoff` worker, which acts on its opening
ask instead of acknowledging it.

## Scope

- **Read-only against the task file.** Never write a `## Handoffs` entry. Only
  `/wb-save` and `wb.sh`'s automatic stamps write them (`cmd_pause`, `cmd_done`,
  `cmd_resume`, and `wb continue pickup` in step 0, all through
  `wb_append_handoff`). You may propose edits elsewhere in conversation, but
  running `/wb-resume` never touches the file on disk. A new decision or plan
  revision that comes out of step 3's confirm-first conversation is a fresh
  `/wb-save` or a direct edit under `## Plan`, never something this skill does
  on its own.
- **Never shell out to `wb resume <task>`** (`cmd_resume` in `wb.sh`). That CLI
  command recreates a torn-down worktree and tmux session. This skill only
  re-reads context and assumes the worktree and session are alive, because you
  are running inside them. Don't conflate the two when reading `wb.sh` or its
  tests. If the session or worktree is gone, that is out of scope: the human
  runs `wb resume <task>` first, and `/wb-resume` applies once inside the live
  session.
- **This session's task only.** Operate on the task this tmux session is bound
  to via `@task`. Take no repo or slug argument, never search other sessions,
  and never resume a different task.
- **Typed only** (`disable-model-invocation`). Jet types `/wb-resume` after a
  `/clear`, or a wb-continue restart passes `/wb-resume --continue <request-id>`
  as a typed prompt.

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

`wb new` stamps every wb-managed session with `@task`, the exact task-file
path. Read it, and never re-derive it from cwd or branch name:

```bash
session="$(tmux display-message -p '#S')"
task_file="$(tmux show -t "=$session:" -v @task 2>/dev/null || true)"
```

**No `@task` set:** this is not a wb task session. Print this and stop, with no
fallback read and no partial action:

```
wb-resume: <session> has no @task — not a wb task session
```

Never guess a repo or slug from the working directory, and never shell out to
`wb resume` to fix it.

**`@task` set but the file doesn't exist:** print this and stop. Never surface a
raw file-not-found tool error instead:

```
wb-resume: no task file at <task_file> (from this session's @task) — it may have been moved or deleted
```

### 2. Find the most recent rich (`/wb-save`) entry

Read `## Now` first: it states the goal, the current rung, the next action and
what waits on Jet. The task file holds one handoff. Never read it as the plan
without checking its shape, because an `(auto)` stamp can displace the last
rich entry (for example, the task was paused and then resumed after the save).

- If the task file's handoff is a rich `wb-save` entry, use it. Nothing newer
  can exist.
- If it is an `(auto)` stamp, the rich entry is the newest file in the
  dossier's `handoffs/` whose frontmatter says `auto: false`. Use that file's
  text. The `(auto)` stamp and any auto files in `handoffs/` newer than the rich
  entry are the gap that step 3 checks.

If the dossier's `notes.md` changed since the saved entry's timestamp, say so in
the one-line statement. Read it only when Jet points to it. See
`docs/wb-guide.md`, "Dossier layout".

The heading line tells the two entry shapes apart, in the task file and in
`handoffs/` files alike:

- **Rich:** `### <YYYY-MM-DD HH:MM> — wb-save`, with no trailing `(auto)`. It
  has `**Done:**`, `**In flight:**` and `**Next:**` fields, and newer entries
  put a `**Drift:**` line before them. It may also have:
  - A fenced ` ```run ` block right after `**Next:**`. Its content is the
    authoritative statement of what to run, because `/wb-save` writes one only
    when the save request named a concrete resume action. Extract the lines
    between the fences along with the three prose fields. An entry without one
    is normal and valid, not a gap. Example:

    ````
    **Next:** Run a full code review
    ```run
    /ce-code-review --full --subagents
    ```
    ````
  - `**Received:**`, the `[wb-propagate]` messages the saved session had
    received. Carry it forward: a decision recorded in this session because of
    one of those messages gets the Prompted-by bullet.
  - `**Open /decide surfaces:**`. Step 3b reopens each one listed.
- **Terse, automatic:** `### <YYYY-MM-DD HH:MM> — <source> (auto)` (e.g.
  `wb pause (auto)`, `wb done (auto)`, `wb resume (auto)`), with a one-line body
  such as `` Session paused via `wb pause`. ``. It always ends in `(auto)`.

When `**Drift:**` starts with anything other than `none` or
`nothing to check against` (a `none: <reason>` line counts as `none`), quote it
in the one-line statement. Drift is reported, not a reason to stop: continue as
the matching branch of step 3 says.

### 3. Check for a gap after that rich entry, then act

Check whether any entries, rich or terse, are newer than the rich entry: the
task file's handoff when it is an `(auto)` stamp, and any `handoffs/` files with
a later timestamp. Never decide silently which case applies. Say which one in
the one-line statement.

- **No entries after it** (the common save, clear, resume case). First glance
  at `## Plan`, the files in `decisions/` (or `wb-store show <stem>` for an
  overview) and the frontmatter `status:` for anything newer than the saved
  entry, such as a decision recorded after the save's timestamp or a status
  that contradicts it. The terse-entry check only catches a `wb pause`,
  `wb done` or `wb resume` cycle. A manual edit or a concurrent `/ce-plan` or
  `/ce-work` session can change the task file without touching `## Handoffs`,
  so never trust the absence of a terse entry as proof nothing changed.
  - If nothing looks newer, state in one line what was read (what's
    done, what's in flight, the recorded next action), e.g.
    `Read the wb-save entry from <timestamp>: done — …, in flight — …`. Then
    continue directly into the recorded next action, without asking for
    confirmation. Do not just summarize it and wait.
  - If the entry carries a ` ```run ` directive, run it as the deterministic
    first step instead of re-deriving intent from the `**Next:**` prose. Name
    its literal command in the one-line statement (e.g. "Continuing into the
    recorded directive: `/ce-code-review --full --subagents`"), then run or
    invoke it. With no directive, continue into the action the `**Next:**`
    prose describes. The stop-stage rule in the next bullet overrides this: a
    directive never carries a session past a stop stage.
  - **Tracked task at an auto stage** (step 3c: `track:` and `stage:` are
    set, and the track's `## Stages` line for that stage says `auto`):
    continue into the saved `**Next:**` without asking, unless the branch tip
    or the stage moved since the save. The tip moved if a commit on the branch
    is dated after the save's timestamp (`git log --since='<timestamp>' -1`).
    The stage moved if `stage:` differs from the stage the save names. This
    replaces the ask-on-gap rule for this case only. If either moved, state
    what changed and confirm before acting.
  - **Tracked task at a stop stage** (`plan-approved`, `jet-review`, `merge`,
    or any other the definition marks `stop`), or a stage whose kind can't be
    read: never continue on your own, with or without a ` ```run ` directive.
    State the saved `**Next:**` and wait for Jet, because a stop stage is where
    Jet reviews before the lane goes on.
  - If something does look newer, treat it as the gap case below: state what
    changed and confirm before acting. This holds whether or not the entry has
    a directive. A directive settles what was planned. It never overrides this
    check on whether the plan is still current.
- **One or more terse entries after it** (a `wb pause`, `wb done` or
  `wb resume` cycle happened since the save, so the next action may be stale).
  State the recorded next action and the gap. Name which automatic entries
  landed and in what order (e.g. "this task was paused, then resumed, since
  that save"). Quote any ` ```run ` directive verbatim as part of the recorded
  plan (e.g. "the recorded next action was to run
  `/ce-code-review --full --subagents`"). Then ask the human to confirm the old
  plan still holds or to redirect, and don't act until answered. Never execute
  the directive before the human confirms.

### 3b. Reopen open `/decide` surfaces

A `/decide` buffer or page can outlive a `/clear` or a restart, and its answers
are lost to this session unless it picks the surface back up. Merge two lists:
the saved entry's `**Open /decide surfaces:**` field and the live needs-you
marker (`cat "${XDG_STATE_HOME:-$HOME/.local/state}/wb/needs-you/<task-stem>"`;
no file means none), so a surface opened after the last save isn't missed. Do
this on both branches of step 3, even when an automatic entry follows the rich
one. Reopening only re-arms the wait and applies nothing, so it needs no
confirmation. Say in the one-line statement that you did it. For each surface:

- **buffer `<file>`:** re-run `wb decide-buffer <file>` as a background
  command. It waits on the split if it's still open, opens a fresh one if the
  file is unchanged, or returns at once with `changed: yes` when Jet answered
  while the session was gone. When it returns, follow `/decide`'s close-out for
  that buffer (parse, record, `wb decide-clear`), so an answered buffer is read
  and recorded at once.
- **page `<url>`:** `ArtifactComments` `watch` on the url, then read
  `meta/submitted` with `ArtifactData` `get`. Submitted at the current rev:
  follow `/decide`'s page close-out now. Not submitted: tell Jet the page is
  still open, and if the watch listing doesn't show auto-replies armed, to type
  "done" after Submit.
- **a buffer file or page that no longer exists:** offer to drop it with
  `wb decide-clear <file|url>`. Never drop it unasked.

### 3c. Report the track

Read the task file's `track:` and `stage:` frontmatter. With no `track:`, the
task is untracked: skip this step. Otherwise read the track's `## Permissions`,
`## Stop conditions` and `## Turn endings` sections (`wb_track_section <track>
permissions|stop-conditions|turn-endings` after sourcing `wb.sh`, or read the
definition file at `~/.claude/skills/track/tracks/<track>.md`), and the task
file's `## Track` section for the task's own overrides. Say the track, the
stage, the permissions and the stop conditions in step 5's one-line statement,
and follow them for the rest of the session. If the definition can't be read,
say so and ask Jet before acting past the saved `**Next:**`.

### 4. Fallback: no rich entry to find

- **Only automatic entries** (the task file's handoff is an `(auto)` stamp and
  `handoffs/` has no `auto: false` file). Say explicitly that no `/wb-save`
  entry exists and that this is why you fall back. Use `## Plan` and the rest
  of the task file for context, and summarize what is there instead of a
  done/in-flight/next snapshot.
- **No `## Handoffs` section at all.** Say there is no handoff log in this task
  file, then read the whole task file (frontmatter, `## Plan`, other sections)
  for context. Don't fail or refuse to proceed.

In both cases, never invent a next action the file doesn't ground. Describe
what the task file says, and let the human steer if `## Plan` doesn't make the
next step obvious.

### 5. Always state what was read and what happens next

On every branch, say in one line up front which task file or entry was read
(or that none was found and a fallback was used), and what happens next:
proceeding directly, asking for confirmation because of a gap, or asking for
direction because there is no recorded plan. Never continue silently.
