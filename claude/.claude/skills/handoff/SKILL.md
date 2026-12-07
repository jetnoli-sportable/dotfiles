---
name: handoff
description: "Use when Jet types /handoff or says \"hand this off\", \"route this to <repo>\" or \"spin up an agent for this\", or asks to send one tangential piece of the discussion to its own worker. Single target only."
---

# Handoff

`/handoff` routes something under discussion to the worker that should own it:
a live tmux session for that repo and slug (switch to it, pointer on the
clipboard), or a fresh one (`wb new --agent`, then inject the pointer once it
boots). `scripts/.config/scripts/tmux/handoff.sh <repo> <slug>`, with no flags,
does all the mechanical work: checking for a live session, spawning, polling
for boot-ready, and clearing the one-time permission prompt. Never check
`tmux has-session` yourself, because the switch-or-spawn decision (R5) belongs
to the script. This skill decides which repo and slug the conversation maps to,
and makes sure the task file carries the context and instructions the routed
worker needs before `handoff.sh` runs. Its job ends at "task file is ready,
here's `<repo> <slug>`".

> **Store-only field/status edits:** never Edit/Write a task file's frontmatter by
> hand — `wb status <task-ref> <planned|paused|doing|review>` flips status and
> `wb set <task-ref> <field> <value>` (any field `wb help` lists) writes any
> other frontmatter field under the task lock, both refusing when a live session owns the task.

## Scope

- **Single target only.** Route one repo and slug per invocation. Fan-out,
  splitting a discussion into several linked tasks, is a different unit. Don't
  approximate it by looping this skill, and don't grow the skill to half-support
  it. If a discussion has several independent targets, route the most relevant
  one and say so. `~/code/tasks/README.md` holds the frontmatter schema and the
  parent/child convention, which this skill does not use.
- **Side effects.** Never modify `scripts/.config/scripts/tmux/wb.sh`, and never
  call a bare `wb new` or `cmd_new` (no `--agent`, no `--planned`). Only
  `handoff.sh` runs `wb new --agent`, inside its own spawn branch. Against
  `~/code/tasks/<repo>--<disp_slug>.md` the skill uses exactly two locked `wb`
  verbs, `wb new --planned` (step 3, creation only) and `wb append` (step 5,
  body writes), plus one final shell-out to `handoff.sh`. Task files under
  `~/code/tasks` are never written with the Edit/Write tool.
  The opening ask goes into the dossier's `brief.md` (step 4), not the task
  file. If something seems to need a `wb.sh` change or helper, don't add it.
  Note it as a follow-up in the target task's `open-items/` instead.
- **Triggers:** `/handoff`, "hand this off", "route this to <repo>", "spin up an
  agent for this", "send this to its own worker", or any mid-conversation ask
  to move a tangential piece of the discussion out to its own session instead
  of working it here.

## What to do

### 1. Infer `repo` and `slug`

The slug is a branch-shaped task-file topic string, such as `feat/foo-bar`.
Before minting one, check `~/code/tasks/<repo>--*.md` for a task that already
represents this discussion. Task files are `<repo>--<slug>.md`, with `/` and
`.` in the slug turned into `-`. Match by `repo:` frontmatter first, then by
judgment on the task's title and `branch:` against what is being discussed,
not only an exact filename hit. A discussion about "the flaky auth test"
matches an existing `be--api--fix-flaky-auth-test.md`.

- A task matches: reuse its repo and slug, reading the slug off its `branch:`
  field. Never mint a second slug for the same work.
- Nothing matches: mint a short, branch-shaped slug that describes the piece
  being routed (e.g. `feat/retry-backoff`, `fix-flaky-auth-test`).
- Ask one brief clarifying question only when it is genuinely ambiguous: a
  cross-repo discussion with no obvious target repo, or unclear which thread
  "this" refers to. Otherwise proceed without asking.

### 2. Compute the task-file path the way `handoff.sh` will

`handoff.sh` builds the path from the sanitized slug,
`wb_task_file "$repo" "$(wb_sanitize "$slug")"`, where `wb_sanitize` turns `/`,
`.` and `:` into `-`. Never build it from the raw slug, or the context lands in
a different file from the one the worker reads. Don't re-derive the transform
by hand. `cd` to the dotfiles root and source `wb.sh`'s own helpers, which is
safe because its CLI dispatch doesn't fire when sourced:

```bash
DOTFILES="${DOTFILES_ROOT:-$HOME/code/dotfiles}"
task_file="$(cd "$DOTFILES" && bash -c '
  source scripts/.config/scripts/tmux/wb.sh
  wb_task_file "$1" "$(wb_sanitize "$2")"
' _ "$repo" "$slug")"
```

### 3. Ensure the task file exists

If a file exists at `$task_file`, skip to step 4. Never overwrite existing
frontmatter or body content wholesale.

If it is missing, create it with `wb new --planned`, the locked creation verb,
instead of an Edit/Write-tool file creation:

```bash
DOTFILES="${DOTFILES_ROOT:-$HOME/code/dotfiles}"
task_file="$("$DOTFILES/scripts/.config/scripts/tmux/wb.sh" new --planned --title "<title>" "$repo" "$slug")"
```

It seeds the file from `~/code/tasks/TEMPLATE.md` with `status: planned`,
`repo:`, `branch:` and `created:`, leaves `worktree:` blank, and only fills
blank fields on an existing file. Pass `--title` a short, readable title of
your own (e.g. `feat/foo-bar` becomes `Foo bar`), not a mechanical transform of
the slug. Don't stamp `status: doing` or `worktree:`. `handoff.sh`'s
`wb new --agent` fills both once the worktree exists. `docs/handoff-guide.md`
explains why `--planned` is safe here when a bare `wb new` is not.

### 4. Write `first_action` into the brief

There is no "First action" line in the task file. Draft the task's `brief.md`
in its dossier (`wb new` seeds it): type, why, done when, not doing, and each
claim marked *checked* or *assumed* with its date. Fill what this discussion
settled and leave the rest blank or marked *assumed*. The routed worker's first
session confirms those fields one question at a time. See `docs/wb-guide.md`,
"Dossier layout".

The first action is one `**Opening ask:**` line right under the brief's
`# Brief:` heading.

**Choose the action.** Default to `/ce-plan`. Pick something else, such as
`/ce-work`, only when the work is fully scoped with no open design decisions.
Always tell the user which action you chose and why, never a silent inference.
If the brief already has an opening ask, leave it alone unless the new
discussion calls for a different first action. Say so when you change it.

**Add the align check by default.** Whatever the stage (`/ce-ideate`,
`/ce-brainstorm`, `/ce-plan`, `/ce-work`), the routed worker first presents the
gathered findings and a proposed direction in chat and checks alignment before
opening anything, per `decide/SKILL.md` section 1, "Agree the direction in chat
first". Read that file for its current wording instead of recalling it. A task
file's "first action: buffer" line does not bypass the check, and a surface is
never the first move. The routed worker runs the check itself. Your line only
names what to do if a buffer turns out to be warranted. Never write "open a
decision buffer" as the opening ask on its own.

For that buffer, recommend the shape that fits the routed task. A spike or
scoping task (open-ended investigation, "figure out X", no settled direction
yet) gets **Interview** (or **Questions** when findings need a reaction;
`decide/references/buffer-shapes.md`). A settled plan (the routing discussion
already has clear direction and only needs decisions checked off) gets
**Questions** with a recommended option each. Put the check and the shape in
the same line, adapting this template to the task at write time:

```
**Opening ask:** present findings and a proposed direction, then check
alignment before opening any surface (see `decide/SKILL.md` section 1) — if a
buffer turns out to be warranted, default to [Interview|Questions] given this
is a [spike/scoping|settled-plan] task, then `/ce-plan` from the task file.
```

Write the bare form instead when the discussion already resolved every open
question, when the user says to skip the alignment step ("just spin it up and
have it start"), or when the stage is `/ce-work` on a fully scoped plan with no
decisions left. When in doubt, include the check.

```
**Opening ask:** `/ce-plan` from the task file.
```

Write the line with a direct Read and Edit of `brief.md`. The brief has no `##`
section for `wb append` to target, and it is not task-file content.

### 5. Write the rich context

`handoff.sh` injects only a short pointer naming the task file, so anything not
written here is lost to the routed worker. Pass the full context to
`wb append` as a multi-line body on stdin. Never write or edit task-file body
content under a `##` section with the Edit/Write tool. Always use `wb append`.

- **New task (empty `## Plan`):** target `Plan` with what is being discussed,
  why, the relevant constraints, and anything already decided or ruled out.

  ```bash
  wb append "$task_file" Plan <<EOF
  <the rich context>
  EOF
  ```

- **Active task whose `## Plan` holds other in-flight narrative:** target
  `Follow-ups`, so the new context lands as its own block (a file in the
  dossier's `open-items/`) and `## Plan` stays untouched.

  ```bash
  wb append "$task_file" Follow-ups <<EOF
  <the new discussion's context, as its own block>
  EOF
  ```

### 6. Run `handoff.sh` and relay the outcome

Run `handoff.sh <repo> <slug>` with no flags, because `first_action` already
lives in `brief.md`. Steps 2 to 5 each ran as a separate tool call (`bash -c`
for step 2, a `wb new --planned` Bash call for step 3, Read and Edit for step
4, a `wb append` Bash call for step 5), and shell state does not persist
between calls. Write the literal repo, slug and path values from steps 1 and 2,
never `$DOTFILES`, `$repo` or `$slug`:

```bash
/home/jetnoli/code/dotfiles/scripts/.config/scripts/tmux/handoff.sh dotfiles feat/foo-bar
```

Read the script's stdout and stderr to see which case happened, never guess,
and relay it to the user in one line. Each message starts `handoff: `; you may
drop a trailing source reference such as `(see wb_bootstrap, wb.sh:142-171)`.
On a clean switch (`switched to live session <session> — pointer copied to
clipboard`), say they were switched in and the pointer is on the clipboard. On
a clean spawn (`spawned <session>, injected pointer, cleared the tasks/ read
permission prompt`), say it spawned, injected and is ready with no manual step.
The other messages need these reactions:

- `must run from inside a tmux client (...)`: should not fire in normal use.
  Surface it as-is, because the invoking environment is unusual.
- `invalid repo: <repo>` or `invalid slug: <slug>`: the value has a `..`
  segment, a leading `/`, a `:` or another disallowed character. Re-derive a
  clean repo and slug. Never retry the same values.
- `switched to live session <session>, but its agent window has no running
  claude process`: they switched in but may need to start the agent
  themselves.
- A switch message ending `— clipboard copy failed — pointer not on clipboard`
  (`wl-copy` failed): the switch still happened, but the pointer is not on the
  clipboard to paste.
- `warning: <session> is live but <task_file> does not exist`: mention the
  inconsistent state. The switch itself still succeeded.
- `spawned <session> but it never showed a boot-ready anchor within <N>s —
  check <target> by hand` (exit 1): the spawn may need a manual look at that
  pane.
- `spawned and injected <session> — no permission prompt seen within <N>s`
  (exit 0): not a failure. It spawned and injected fine, and only the
  permission state is unconfirmed.
- `spawned and injected <session> — a permission prompt appeared but didn't
  match the expected tasks/Read shape; leaving it for you to answer at
  <target>`: tell the user to answer that prompt by hand.
- `warning: <repo_dir> has neither a .worktree-bootstrap manifest nor a root
  .env* file` (alongside any spawn outcome): mention it as non-blocking.
  `handoff.sh` already records it as a follow-up in the task's `open-items/`.
