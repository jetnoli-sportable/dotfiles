---
title: Status bar marks
status: current
tile: What ✳ ✔ ✎ on the tmux status bar mean, when each appears, and what clears it.
group: workflow
kind: page
updated: 2026-11-29
---

## Overview

The tmux status bar carries three small marks about Claude sessions. Each one
means something is waiting for you. Each mark appears only while that is true,
so an empty bar means nothing needs you. A number after a mark is a count. The
bar redraws every 5 seconds.

```
 ✳4 ✔1   1 nvim  2 agent  3 shell                 ✎2   agent   dotfiles--coordinator
 └─ left: agents waiting on you                     └─ right: drafts waiting on you
```

## The three marks

| Mark | Where | Colour | Means | Clears when |
|---|---|---|---|---|
| **✳N** | left | magenta | N Claude panes **need you**: a permission prompt, a question, or idle waiting for input | you focus that pane |
| **✔N** | left | cyan | N Claude panes **finished a long turn** (30 s or more) that you haven't looked at yet | you focus that pane |
| **✎N** | right, leftmost | peach | N **shelved decision drafts** for this session's task, written by the background capture sweep and waiting for your review | you review them: `/wb-decide shelved`, or the review inside `/wb-save`, `/close-out` and `wb done` |

### ✳ and ✔: agents waiting on you

Claude Code's hooks mark the pane. `claude-notify-hook.sh` sets the pane option
`@claude_blocked` to `needs-input` when Claude needs you, or to `done` when a
turn of 30 seconds or more ends. Shorter turns light nothing, so quick replies
don't nag. Focusing the pane clears the mark (a `pane-focus-in` hook): reaching
the agent counts as seeing it.

The same hook keeps a count of permission prompts. Each one appends a line to
`~/.local/state/claude/permission-prompts.tsv` (time, session id, the tool and
its command or file, the prompt's message), in or out of tmux. An approved
prompt leaves no mark in the transcript, so this file is how prompts per week
get counted; `wc -l` or `cut -f3 | sort | uniq -c` over a date range answers it.

The count covers every pane in every tmux session, not just the one you're in.
Use the wb picker (`prefix` + `a`) to find which ones.

### ✎: decision drafts to review

The capture sweep reads a wb session's conversation in the background and
drafts decisions that weren't recorded. It never puts them in front of the
agent. Each draft waits on its task's shelf. The count is per session: a
session shows only its own task's drafts, and a session with no task shows
nothing.

## Reference

| Mark | Set by | Read by | Configured at |
|---|---|---|---|
| ✳ ✔ | `claude-notify-hook.sh` (pane option `@claude_blocked`) | `claude-status.sh` | `tmux.conf`, `status-left` |
| ✎ | the capture sweep (`wb-capture.sh`, shelf files) | `capture-status.sh "#{@task}"` | `tmux.conf`, prepended to `status-right` |

The theme (catppuccin) owns the rest of the right side: the window name, then
the session name. The block before the session name turns red while the tmux
prefix key is active.

Check a mark by hand:

```
~/.config/scripts/tmux/wb-capture.sh shelved --count --task <stem> # ✎ count for a task
tmux list-panes -a -F '#{session_name} #{@claude_blocked}' | grep -v ' $'   # which panes light ✳ ✔
```

## Known rough edges

- **✳ and ✔ don't say which session.** The count is global; the picker
  tells you where.
- **✎ only shows in a session with a task.** Drafts for a task whose session is
  closed show on the weekly review and in `wb-capture.sh shelved --all`.

## Turning a mark off

Each mark is one block in `~/.config/tmux/tmux.conf`. Remove `status-left` for
✳ and ✔, or the `run-shell` line that prepends ✎, then reload tmux
(`prefix` + `r`).
