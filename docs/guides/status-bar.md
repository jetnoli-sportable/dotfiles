---
title: Status bar marks
status: current
tile: What ✳ ✔ on the tmux status bar and window list mean, what clears them, and every key that jumps to an agent.
group: workflow
kind: page
updated: 2026-12-28
---

## Overview

The tmux status bar carries two small marks about Claude sessions. Each one
means something is waiting for you. Each mark appears only while that is true,
so an empty bar means nothing needs you. A number after a mark is a count. The
bar redraws every 5 seconds.

```
 ✳4 ✔1   1 nvim  ✳2 agent  3 shell                     agent   dotfiles--coordinator
 └─ left: agents waiting on you
                 └─ window list: this window holds one of them
```

## The two marks

| Mark | Where | Colour | Means | Clears when |
|---|---|---|---|---|
| **✳N** | left | magenta | N Claude panes **need you**: a permission prompt, a question, or idle waiting for input | you focus that pane |
| **✔N** | left | cyan | N Claude panes **finished a long turn** (30 s or more) that you haven't looked at yet | you focus that pane |
| **✳** before a window | window list | magenta | a pane in that window needs you | you focus that pane |
| **✔** before a window | window list | cyan | a pane in that window finished a long turn, and none needs you | you focus that pane |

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
In the current session, the window list shows which windows they are in. For
the rest, press `prefix` + `j` (below) or open the wb picker (`prefix` + `a`).

## The session's task and phase

The right end of the bar shows the task of the session you're in:

```
quick · plan ▸ work ▸ review · build · #263 ready
```

That is the track in yellow, the three phases with the current one in bold
mauve and the others dimmed, the stage, then the PR's state. `waiting: you`
follows the stage when the track stops there for you.

| The task | Phase highlighted |
|---|---|
| on a track | the one its stage names: `plan` up to the plan's approval, `work` for `build`, `review` for every stage after it |
| with no track | from its status: `prospective` and `planned` are plan, `doing` is work, `review` is review |
| `paused` | none, and `· paused` is added |
| `done` | the segment is empty |

When a tracked task's phase can't be read (`wb-store` is missing, or the track
or stage is unknown), no phase is highlighted. `wb-status-task.sh` draws the
segment and `lib-phase.sh` works out the phase. Each stage's `phase:` setting is
described in [tracks](tracks.md).

## Jumping to an agent

`prefix` + `j` jumps to the agent that most needs you. Press it again to move
on to the next one, and keep pressing to walk all of them. Agents that need
you come first; the rest, finished or idle at the prompt, follow in session and
window order. After the last one it wraps back to the first.

The walk follows a list taken at the first press, so it doesn't jump around
while agents change. An agent you just answered keeps its place in the list,
and one that starts working again is skipped. The walk starts over from the
most urgent when a new agent starts waiting, or when one already in the list
comes to need you.

Every way to jump somewhere today:

| Key or command | Lands on |
|---|---|
| `prefix` + `j` | the most urgent waiting agent; repeat for the next one |
| `prefix` + `J` | a preview of the most urgent agent; `j` or Enter jumps, any other key closes |
| `prefix` + `a` or `m` | the wb picker: every session, agent and task; Enter jumps |
| `prefix` + `O` | [the coordinator view](coordinator-view.md): this session's coordinator and its lanes; Enter jumps |
| `ca` (shell alias) | the agent picker (`claude-sessions.sh`); Enter jumps to the pane |
| `wb resume <task>` | that task's session, rebuilt first if it was torn down |
| `/handoff` | the session that should own the work, created if needed |
| `prefix` + `1`…`9`, `n`, `p` | a window in the current session (tmux's own) |
| `ctrl` + `h`/`j`/`k`/`l` | the next pane in that direction (vim-tmux-navigator) |

`prefix` + `1`…`5` stay with tmux's window selection rather than jumping to the
first five waiting agents; repeating `prefix` + `j` covers that need. New jump
keys wait for a review of this map.

## Reference

| Mark | Set by | Read by | Configured at |
|---|---|---|---|
| ✳ ✔ | `claude-notify-hook.sh` (pane option `@claude_blocked`) | `claude-status.sh` | `tmux.conf`, `status-left` |
| ✳ ✔ in the window list | the same `@claude_blocked` | the format in `@claude_win_flag` | `tmux.conf`, prepended to `window-status-format` and `window-status-current-format` |
| `prefix` + `j` walk | `claude-sessions.sh goto` | server options `@claude_jump_list` (the list) and `@claude_jump_idx` (the position) | `tmux.conf`, `bind j` |

The theme (catppuccin) owns the rest of the right side: the window name, then
the session name. After them comes the session's task ([above](#the-sessions-task-and-phase)). The block before the session name turns red while the tmux
prefix key is active.

Check a mark by hand:

```
tmux list-panes -a -F '#{session_name} #{@claude_blocked}' | grep -v ' $'   # which panes light ✳ ✔
```

## Known rough edges

- **✳ and ✔ don't say which session.** The count is global. The window list
  only shows windows in the session you're in; `prefix` + `j` or the picker
  reaches the others.

## Turning a mark off

The marks are one block in `~/.config/tmux/tmux.conf`. Remove `status-left` for
the ✳ and ✔ counts, or the `@claude_win_flag` lines for the window-list marks,
then reload tmux (`prefix` + `r`). A reload doesn't take a mark already added
to the window formats back out; restart tmux or set the formats again.
