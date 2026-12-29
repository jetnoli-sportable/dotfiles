---
title: Coordinator view
status: current
tile: One key shows everything a coordinator runs. What needs you comes first, then what is running, then what comes next.
group: workflow
kind: guide
updated: 2026-12-28
---

## Overview

A coordinator is a task tagged `coordinator` that launches and follows other
tasks, its lanes. `prefix` + `O` opens a popup with all of them, so you don't
have to open sessions to find out where they stand. Enter takes you to a lane.
[The wb guide](../wb-guide.md#which-task-manages-a-task) explains how a lane
joins a coordinator's tree.

The popup reads local files and tmux. It never waits for GitHub, so a PR's state
can be up to 5 minutes old.

## Try it now

Press `prefix` + `O` in a coordinator's session, or in any lane's. In a terminal:

```bash
wb lanes                         # the same list, in the terminal
wb lanes dotfiles--coordinator   # another task's tree
wb lanes --json                  # the same as JSON
```

## Reference

### Which tree it opens on

| Opened from | It shows |
|---|---|
| a coordinator, or a lane at any depth | the tree of the highest coordinator above it |
| a task in no tree, or a session with no task | the list of coordinators |

Enter on a coordinator in the list opens its tree in the same popup.

### What it shows

| Section | What is in it |
|---|---|
| **Needs you** | Each lane that waits for you, on one row with every reason. A lane further down also names the managers above it. The grey `hand-written` lines under it are the "Waits on Jet" text of tasks that manage others. They aren't counted. |
| **Running** | The coordinator and its `doing` and `review` lanes, as a tree. A row has the [place in its track](#a-running-lanes-row), the session's state, the PR, the missing docs and the action line. A grey row is a manager that isn't running itself but has lanes under it. |
| **What's next** | The planned lanes. Ready ones come first, then blocked ones with the task they wait on. |
| Last lines | How many lanes are parked and paused, then the two counts described [below](#no-coordinator-and-outside-sessions). |

Done lanes are left out. A lane whose task is still `doing` stays listed after
its PR merges.

### A running lane's row

**Position.** `build 6/12` means the lane is at the `build` stage, the sixth of
the 12 in its track. A task with no track shows its status.

**Action line.** The end of the row says what the lane is doing now, with its
age. It is the first of these that exists, and the task's title when none does:

| It starts with | Where it comes from |
|---|---|
| `asked` | the open ask in the lane's last reply |
| `recap` | Claude Code's recap in the lane's live session, the one [the session card](reply-log.md#the-context-card) shows. A recap is dropped when you send a new prompt. With several Claude panes, the newest recap counts |
| `next` | the Next line of the task file's `## Now` block. Its age is that of the latest handoff |

**Missing docs.** `no plan` means the lane should have a plan by now and has
none. More than two show as a count, such as `3 docs missing`. A doc is due once
the lane is past the stage that writes it. When the track stops for you at that
stage, the doc is due as soon as the lane reaches it. A task with no track never
shows a missing doc.

**Unsent reply.** `reply typed, not sent` at the end of a row, in either
section, means there is text in the lane's prompt box that you haven't sent.
Claude Code's own dimmed suggestion doesn't count. `wb lanes --json` leaves this
mark out.

### The docs list

`o` lists the lane's docs: the brief, design record, plan, review and summary. A
coordinator also lists its spec, ladder and concepts files. A doc that isn't
there is listed as `missing` once it is due, and left out before that.

Enter opens the doc:

| The doc | Enter |
|---|---|
| Markdown | opens it in the popup, in `$EDITOR` |
| the execution summary page | opens its published link in the browser, or the local file when it was never published |
| another HTML file | opens the local file in the browser |
| missing | says that it is missing |

The popup goes back to the lanes when you close the doc or the list. `o` on a
heading or a grey line does nothing.

### What counts as needs you

| Reason | It clears when |
|---|---|
| Its session is blocked on you: a permission prompt, a question or a `/decide` buffer | you answer, or focus the pane, as with [the ✳ mark](status-bar.md) |
| `your answers`: a `/decide` page or buffer is open | the agent records your answers |
| `your release`: a `/wb-continue` command waits for you, or its automatic restart hasn't happened after 30 minutes | you release it (`prefix` + `y` in its pane, or `c` in the picker), or the save is dropped |
| `restart failed` or `restart refused`, with the reason | the save is released, replaced or dropped |
| It is at a stage where its track stops for you | the stage moves on |
| `asked`: its last reply ends with a stated ask | you reply. The ask is hidden while the session works, and stays after the session ends |

A lane with no session can need you too, and so can a planned or paused one.

**Wind down.** A `quick` or `known-fix` lane whose PR has merged while the lane
is at its stopping stage shows `wind down` in Running. Its stage and its ask
stop counting, because closing the task is all that is left. The other reasons
still count. A lane on another track, or with extra worktrees, may have more PRs
than wb knows about, so it stays in Needs you and shows the merged PR.

### Keys

| Key | What it does |
|---|---|
| `Enter` or `l` | goes to the lane on the row |
| `o` | [lists the lane's docs](#the-docs-list) |
| `ctrl-r` | reloads the list |
| `j` `k` `g` `G` `ctrl-d` `ctrl-u` | move |
| `q`, `h` or `Esc` | closes the popup, or goes back to the list when you came from it |

Where Enter goes:

| The lane | Enter |
|---|---|
| has a live session | jumps to the Claude pane that most needs you, or to the session when no Claude runs in it |
| is `doing` or `review`, with no session | runs `wb resume` on it, which leaves `managed_by:` as it is |
| is anything else, with no session | opens its task file in the popup, in `$EDITOR` |

Enter on a heading or a grey line does nothing.

### No coordinator, and outside sessions

A task with `managed_by:` set whose managers lead to no coordinator is listed
under **No coordinator** in the coordinator list, with the reason: a manager
with no task file, a loop, or a coordinator that lost its tag. So is a task
whose `parent:` leads to such a task. When one needs you, its line says why.
Every tree counts these on one line while there are any, with how many need
you. Fix one with `wb set <task> managed_by <task>`.

A task file whose frontmatter can't be read gets a line of its own in every
list, marked when it needs you, because nothing says whose lane it is. Fix the
file by hand; `wb lanes --json` gives the line that is wrong under `warnings`.

The last line counts the sessions outside every tree that need you. It is left
out when there are none.

### `wb lanes --json`

It prints the document the popup is drawn from, and never starts a PR refresh.
wb.sh sends the live sessions and the waiting reasons, and `wb-store lanes`
builds the view. The fields are in the "Lanes" section of wb-store's README.

## Known rough edges

- The popup is a picture of the moment you opened it. Press `ctrl-r` to update it.
- Opening or reloading the popup starts a PR refresh in the background when the
  last one is 5 minutes old. Its result shows at the next reload. A PR opened
  since the last refresh shows as none.
- wb keeps one PR per task, the newest on its branch. The other PRs of a stack
  don't show.
- A `/decide` page opened from a session with no task isn't shown, because its
  mark belongs to no task.
- `wb resume` needs `repo:` and `branch:` in the task file. Without them the
  popup shows the error for 3 seconds and closes.
- A lane that passed a stage before the tracks named the docs each stage writes
  (28 Dec 2026) may show that stage's doc as missing. Nothing writes it
  afterwards. The mark goes when the lane closes.
- The unsent-reply mark reads how Claude Code draws its prompt box. If a new
  version draws it differently, only this mark goes missing. Text typed in shell
  mode (`!`), or after an empty first line, isn't seen.
- `o` on a task under **No coordinator** says that no docs are listed, because
  wb-store doesn't look them up for those tasks.

## Next steps and reverting

Remove the `bind O` line from `~/.config/tmux/tmux.conf`, then run
`tmux unbind O`. `wb lanes` changes nothing in the task store by itself, so
nothing else needs undoing.
