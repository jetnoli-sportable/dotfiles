---
title: wb ls --json
status: current
tile: The task list as JSON, with each task's track, stage, plan, review, PR, coordinator flag and live session state.
group: workflow
kind: guide
updated: 2026-12-28
---

## Overview

`wb ls --json` prints every task that isn't done, as one JSON document. The
picker and the tmux status line read it to show where each task stands.
`--all` includes done tasks.

```bash
wb ls --json
wb ls --json --all
wb ls --refresh-prs          # refresh the PR cache, print nothing
wb ls --refresh-prs --json   # refresh, then print
```

It makes one `wb-store --json list` call and one `jq` call. wb-store reads
the task files, the track definitions and the PR cache. wb.sh adds the live
session state from the picker's pane scan. `wb ls --json` never calls `gh`.

## The schema rule

The document carries `schema_version`, which is 1. Within a schema version,
fields are only ever added. A field is never removed, renamed or given a new
type. A reader must ignore fields it doesn't know. A change that breaks this
rule needs a new `schema_version`.

## The document

```json
{
  "schema_version": 1,
  "generated_at": "2026-12-21T10:00:00Z",
  "tasks": [ ... ]
}
```

- `schema_version`: 1.
- `generated_at`: when the list was made, UTC, `YYYY-MM-DDTHH:MM:SSZ`.
- `tasks`: one object per task, in wb-store's order (by stem).

## A task

Each task is the task object of `wb-store --json list`, with `pr_state`
read as `pr`, plus `session`:

```json
{
  "stem": "dotfiles--picker-task-state",
  "repo": "dotfiles",
  "title": "Task state in the picker",
  "status": "doing",
  "layout": "dossier",
  "path": [],
  "parent": null,
  "rung": null,
  "size": null,
  "priority": null,
  "value": null,
  "tags": ["coordinator"],
  "jira": null,
  "pr": {"number": 263, "url": "https://github.com/o/r/pull/263", "state": "open", "checked_at": "2026-12-20T10:00:00Z"},
  "created": "2026-12-20",
  "closed": null,
  "reviewed": "2026-12-21",
  "mtime": "2026-12-21T09:58:12Z",
  "track": "full",
  "stage": "build",
  "stage_kind": "auto",
  "plan": {"state": "approved", "path": "docs/plans/plan.md"},
  "review": {"state": "done", "date": "2026-12-21"},
  "coordinator": true,
  "managed_by": "dotfiles--coordinator",
  "managers": ["dotfiles--coordinator"],
  "tree": "dotfiles--coordinator",
  "deps": [{"stem": "dotfiles--wb-ls-json", "state": "met"}],
  "session": {"name": "dotfiles--picker-task-state", "state": "busy", "panes": 1, "hooks_stale": false, "waiting": null}
}
```

Fields from the task file's frontmatter, as wb-store reads them:

- `stem`: the task file's name without `.md`. The key to use for a task.
- `repo`, `title`, `status`, `layout`, `parent`, `rung`, `size`, `priority`,
  `value`, `jira`, `created`, `closed`, `reviewed`: the frontmatter values, or
  null when absent. `title` is the first `# ` heading.
- `path`, `tags`: the frontmatter lists, empty when absent.
- `mtime`: the task file's modification time, UTC.

Task state:

- `track`, `stage`: the task's track (`full`, `quick`, `known-fix`, or an
  old name, `lane` or `fix`, on a task that still has it) and stage, or null.
- `stage_kind`: `auto` or `stop`, from the track definition. Null when the
  task has no track, or the track or stage isn't defined.
- `plan.state`: `none`, `drafted` or `approved`. Drafted means the task has a
  `plan:` field or a dossier page of kind `plan`. Approved means the stage is
  past the plan stage: after `design-plan` on Quick, after `plan-approved` on
  Full. Known-fix has no plan stage, so it never reads approved. `plan.path` is
  the plan's path when one is known, else null.
- `review.state`: `done` when the task has a `reviewed:` date, else `none`.
  `review.date` is that date, or null.
- `coordinator`: true when the tags include `coordinator`.
- `managed_by`: the task's `managed_by:` field, or null when blank. See
  [Which task manages a task](../wb-guide.md#which-task-manages-a-task).
- `managers`: the tasks above this one, nearest first. Each step up follows
  `managed_by`, or `parent` when that is blank. A manager with no readable
  task file is the last entry. A loop ends the list before the first repeat.
  The task itself is never in it. Making X the manager of Y would close a loop
  exactly when Y is X or is in X's `managers`.
- `tree`: the highest task tagged `coordinator` among the task and its
  `managers`, or null when there is none. A coordinator inside a loop doesn't
  count.
- `deps`: the tasks in `depends_on`, as `[{stem, state}]`. `state` is `met`,
  `unmet`, `dangling` (no task file), `broken` (its frontmatter can't be read)
  or `cycle`.
- `pr`: the task's PR from the PR cache, or null when the cache has no entry.
  `{number, url, state, checked_at}`, where `state` is `draft`, `open`,
  `merged`, `closed` or `unknown`. `unknown` means the last lookup failed;
  `number` and `url` then keep the last known values, or are null.
  `checked_at` is when the lookup ran, UTC. This replaces wb-store's own
  `pr` field, the frontmatter list of PR links, which `wb ls` leaves out.

Live state:

- `session`: null when the task has no live tmux session. Otherwise:
  - `name`: the tmux session name.
  - `state`: the most urgent state of its Claude panes, one of `needs-you`,
    `done`, `busy`, `background`, `idle`, in that order of urgency.
    `needs-you` is a pane blocked on Jet (a permission prompt, a question, an
    open `/decide` buffer). `done` is a long turn that just finished.
    `busy` is a turn that is running. `background` is a finished turn whose
    background tasks still run. `idle` is a pane at its prompt, or a session
    with no Claude pane.
  - `panes`: how many Claude panes the session has.
  - `hooks_stale`: true when any pane runs hooks that are no longer
    installed. Its state then comes from its screen, not from hook markers.
  - `waiting`: what the task waits on, or null: `your answers` (an open
    `/decide` surface), or the state of its `/wb-continue` request:
    `restart armed`, `your release`, `restart failed`, `refused restart`.

When a task has more than one live session, `session` is the most urgent.

## The PR cache

Each task's PR state is a file `~/.local/state/wb/pr/<stem>.json`
(`$WB_PR_CACHE_DIR` overrides the directory), holding the `pr` object above.
`wb ls --json` only reads it, through wb-store.

`wb ls --refresh-prs` writes it. It looks up each task that is doing, in
review, or has a live session, and skips any whose file is younger than
5 minutes. For each other task it runs one
`gh pr list --head <branch> --state all` through the gh router and keeps the
newest PR. gh's `OPEN` with `isDraft` gives `draft`; otherwise `OPEN`,
`MERGED` and `CLOSED` give `open`, `merged` and `closed`. A failed lookup
writes `unknown`. A branch with no PR has its file removed.

`--refresh-prs` touches `.refresh-stamp` in the same directory when it
starts. The picker and the status line start `wb ls --refresh-prs` in the
background only when that stamp is older than 5 minutes.

## Environment

- `TASKS_DIR`: the task store, default `~/code/tasks`.
- `WB_STORE_BIN`: a wb-store binary to run instead of the shim
  (`~/.config/scripts/wb-store.sh`). wb.sh passes it `--store "$TASKS_DIR"`.
- `WB_TRACKS_DIR`: the track definitions wb-store reads. wb.sh passes the ones in
  its own checkout, else `~/.claude/skills/track/tracks`.
- `WB_PR_CACHE_DIR`: the PR cache, default `~/.local/state/wb/pr`.

## Known rough edges

- An older wb-store build leaves out `managed_by`,
  `managers`, `tree` and `deps`.
- wb-store's `warnings` (an unknown track, a bad frontmatter value) are not
  in the output. Run `wb-store.sh list` to see them.
- The frontmatter `pr:` list is not in the output; `pr` is the cache entry.
- A task whose branch has no PR is looked up again on every refresh, since
  it has no cache file to be fresh.
