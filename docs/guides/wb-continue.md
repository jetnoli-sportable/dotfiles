---
title: wb-continue
status: current
tile: Save and carry on in a fresh context, or save and stay before a manual /clear.
group: skills
kind: guide
updated: 2026-12-29
---

## Overview

A wb session that needs a fresh context used to stop and wait for you to type
`/clear` and then `/wb-resume`. With several sessions running, most of those
visits decided nothing: the save already said what was done and what came next.
`/wb-continue` removes them.

```
/wb-continue <instruction>
```

means: save, restart this pane with a fresh Claude, and do this. It runs the
save steps (`wb-continue/references/save-steps.md`), then asks for a restart. When the turn ends, the
wb-continue Stop hook checks that nothing is still running and restarts the same
pane with a fresh Claude. That Claude is handed the save through
`/wb-continue-pickup`, which a script checks: it is exactly the save that asked
for the restart, nothing newer landed, and the branch and working tree haven't
moved since.

A Claude can't clear its own context: Claude Code's auto-mode check refused an
agent typing `/clear` into its own pane, twice, in July 2026. So nothing here
types into a Claude. The hook restarts the pane's shell and types the launch
command into the shell.

The launch command starts the fresh Claude lighter than a normal session. It
turns off the claude.ai connectors (`ENABLE_CLAUDEAI_MCP_SERVERS=false`) and
leaves out the claude-artifacts MCP server, Workflow and ScheduleWakeup
(`--disallowedTools`). That saves about 14k tokens a restart (measured
2026-12-12). The built-in Artifact tool stays, so `/decide` and other page
publishing still work. A restarted lane can't run `/loop` without an interval or a
workflow. Start a normal session for those.

Saves that shouldn't restart by themselves wait in the picker's **ready to
continue** list, and one key starts them.

## Try it now

In a wb session, at a point where the next step can run in a fresh context:

```
/wb-continue tell me where things stand on the entrypoint PR
```

The session saves, says the pane will restart when the turn ends, and stops.
While shadow mode is on (see below), nothing restarts: the log records what would
have happened, and you `/clear` and `/wb-resume` as usual. With shadow mode off,
the same pane shows a fresh Claude a few seconds later. Its first line names the
save it received, and then it answers your instruction.

Any `/wb-continue stay` save can be continued later too:

- In the pane: <kbd>prefix</kbd> <kbd>y</kbd>.
- In the picker: the row shows **ready to continue** when the save has a next
  command. <kbd>c</kbd> releases that row, <kbd>C</kbd> every ready row. An
  automatic restart still waiting 30 minutes after its save shows the same way,
  even when no turn has ended since.

## Save and stay

```
/wb-continue stay
```

or "save my progress", "checkpoint this", "save state before I clear", and
always right before a manual `/clear`. It runs the same save as every
`/wb-continue` and then stops: nothing restarts. The session checks its work
against the task's scope (the parent's current rung, the brief's "Done when"
and "Not doing", the family's `concepts.md`), writes drift, done, in flight and
next from the actual conversation to the task file's `## Handoffs`, and
confirms in one line, plus a sentence naming what drifted when it did:

```
Saved to ## Handoffs — /clear when you're ready.
```

Then you `/clear` and run `/wb-resume`, or release the staged save later
(below). A bare `/wb-continue` keeps its meaning: save and restart.

If you say what should happen on resume ("save and set resume to run a full
ce-code-review"), the entry also gets a fenced `run` block naming that action
literally, so `/wb-resume` runs it instead of re-reading prose:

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

A plain "save my progress" names no action, so the entry has no run block. The
heading still ends `— wb-save`: `wb continue` and `/wb-resume` match that token.

| Save step | What happens |
|---|---|
| Locate the task file | Reads `@task` off the current tmux session, never the cwd or branch. No `@task`: stops before touching any file (`wb-continue: this session has no @task — not a wb task session.`). `@task` set but the file is missing: stops with `wb-continue: no task file at <path> …` |
| Record decisions | Each real call made this session goes to `decisions/` through `wb append <task> Decisions -`; the entry's **Done** names them |
| Check for drift | Read-only. Writes one line: `**Drift:** none`, one sentence naming what drifted and which line it conflicts with, or `**Drift:** nothing to check against`. Never blocks the save |
| Refresh `## Now` | `wb now <task_file> -` replaces the block (goal, rung, next action, what waits on you) |
| Append | `wb append <task_file> Handoffs` with the block on stdin, never an Edit or Write tool edit. The previous handoff moves to `handoffs/`, so the task file keeps one |
| Stage | `wb continue stage <task_file>` records the save as a ready request. Types nothing, restarts nothing |

The save never edits a recorded entry: the old handoff moves whole to
`handoffs/`, and correcting one is a manual task-file edit. `## Handoffs` also
receives `wb.sh`'s terse `(auto)` stamps from `pause`, `done` and `resume`, and
`/wb-resume` reads both shapes side by side, so an entry that drifts from
`wb_append_handoff`'s section conventions breaks resume without any error. The
save writes through `wb append`, not `wb_append_handoff`, because that helper
hardcodes the `(auto)` suffix and a one-line body. Both take the same per-task
lock.

## Who decides whether it restarts by itself

| Who asked | The command | Restarts by itself? |
|---|---|---|
| You typed `/wb-continue …` (the turn opened with it) | anything | yes, with your words passed on verbatim |
| The session called it by itself (a build reaching its review, a plan approved for work) | a stage on the automatic list: a read-only code review (`/ce-code-review`, `/compound-engineering:ce-code-review` or `/code-review`, with no arguments or only the read-only ones listed below), `/ce-work` with no argument or one `.md` plan path, or a bare `/haircut` | yes, when the branch tip and working tree are unchanged since the save and you're not looking at the pane; otherwise it waits in the ready list |
| The session called it by itself | a listed stage with any other argument, or anything else | no, it waits in the ready list |
| The session declined (you have to act first, e.g. switch the model) | anything | no, it waits in the ready list |
| A session started by a restart, by itself | a stage on the automatic list | yes, the same way, until its restart chain depth reaches the cap (3, or the number its track sets); the next waits in the ready list |
| `/wb-continue stay` | any or none | no, it's staged for a release |
| A session, on a task with a `track:` | a command the track's definition lists for the task's current stage or the stage directly after it (`/ce-work`, `/haircut`, a review, or `/track <stage>`), with the usual argument rules | yes, on the same checks as above, unless the stage has had its [review rounds](tracks.md); the pick-up moves `stage:` to the stage the command belongs to |
| A session, on a task with a `track:` | a command the definition does not list for those two stages, or any command while the task sits at a stopping stage | no, it waits in the ready list with the reason; at a stopping stage your release moves the lane on (below) |
| You typed `/wb-continue …` on a task with a `track:`, at a stopping stage of the lane | anything, including another slash command (`/wb-continue /ce-work <plan>`) | yes, and it opens a leg (below) |

The read-only arguments are, for `/ce-code-review` and
`/compound-engineering:ce-code-review`: `plan:<path>`, `base:<ref>`,
`depth:<value>`, `grouping:<value>`, `mode:agent`, `mode:headless` and a bare PR
number. For `/code-review`: `low`, `medium`, `high`, `xhigh`, `--max-findings <n>`
(or `=<n>`, or `all`) and a bare PR number. Anything else on a session-written
review sends it to the ready list with the reason "the review command has
arguments that are not read-only review options": `apply:local`, `--fix`,
`--comment`, `max`, free words (`/ce-code-review then push and open the PR`), a
second line, or `&&` and `;`. `/ce-work` with free words, or `/haircut` with any
argument, waits too. A command that is on none of these gets "the command is not
one that restarts by itself". What you typed is never checked this way: any
`/wb-continue` instruction you typed restarts by itself.

Before a session-written stage restarts by itself, `wb continue arm` compares git
with what the save recorded (the request the save staged): when the branch tip
or the working tree changed after the save, the request waits in the ready list
with that reason. A second arm of the same save still compares with the save's own
snapshot, not the first arm's. When there is no staged request for the same save, the working
tree must be clean, and a tree git can't read (a missing worktree) counts as not clean. The helper and a release check again against the arm's own
snapshot, as before.

**Tracked tasks.** A task with a `track:` field (see the
[tracks guide](tracks.md)) is classed by its track's definition, not by the
list above. The definition names, per stage, the commands a session may arm
for it. A session-written restart runs by itself only when its command belongs
to the task's current stage or the stage directly after it; the other checks in
this guide still apply. A task with no track keeps the rules above unchanged.

**Legs and the brake.** A *leg* is the stretch of a lane from one stopping
stage to the next, and you start each one: you type
`/wb-continue …` while the lane sits at a stopping stage, such as
`plan-approved`, or you release a restart waiting there (below). A session
cannot open a leg, and neither can a release run from inside a Claude session.
wb counts a release or a `wb set` as yours only when `CLAUDE_CODE_SESSION_ID`
is empty and no process named `claude` is among its parents. A session that
strips the variable with `env -u` still runs beneath Claude, so it doesn't
pass. Commands the tmux server runs have neither mark. So the risky-command
guard denies a release or a `wb set … stage` that a session hands to tmux to
run or type (run-shell, send-keys, new-window, if-shell, pipe-pane, a pasted
buffer, a `#()` format). It also denies `/wb-continue` in text tmux types or
runs, such as `send-keys` into a pane or `new-window "claude '/wb-continue …'"`,
because Claude records either as a turn you typed. Some routes stay open. A
release the session fully detaches, such as `( wb continue release x & )`,
`setsid -f`, `systemd-run --user` or `at`, is re-parented away from Claude and
passes as yours. A release hidden in a script, variable, function or file-loaded
buffer that tmux runs also passes, because the guard reads only the command
text, and so does `send-keys -K` firing your own key bindings. All of these take
deliberate steps, and the guard is there to stop accidents.

**Releasing at a stopping stage.** A restart waiting at a stopping stage says it
"waits for Jet", and your release is that approval. When you release it
(<kbd>c</kbd>, <kbd>prefix</kbd> <kbd>y</kbd>, or `wb continue release <task>`
from your own shell), the request records the stage a typed `/wb-continue` of
the same command would target, and the pick-up moves `stage:` there and says
"Stage moved from <old> to <new> on Jet's release". A `/wb-continue stay` save with
no command moves to the next stage. A command that neither the stopping stage nor
the next one lists, such as a review at `plan-approved`, moves nothing, as for a
typed arm. Three limits: a release run from inside a Claude session records
no stage and is not marked as yours, so the pick-up never says you released it; releasing every task at once (<kbd>C</kbd>, `release --all`) skips a
request at a stopping stage; and a target an earlier release recorded is dropped
before the next release, so a restart that failed never carries the approval
forward. When your release moves the stage on, it also opens a leg, as a typed
arm does, so the chain cap stops applying. A release that moves nothing opens
none. All of this relies on the tmux key and the
picker running outside Claude. That holds unless you started the tmux server
itself from inside a Claude session. Then the server's environment carries that
session's `CLAUDE_CODE_SESSION_ID`, and wb stops counting your releases as yours. While the leg is open, the restart chain cap of 3 does
not apply to the task, and the Stop hook does not wait because you are looking
at the pane. Text on the input line still holds a restart. Every other wait and
refusal in this guide still applies.

The leg records, per task, the last session that armed a restart, a progress
value and a stall count. The progress value is the stage the restart targets
plus the branch tip of the task's `worktree:` and of each entry in its
`worktrees:`. When a restart from a new session leaves the progress value
unchanged, the stall count goes up by one; a different value resets it. At two
stalls the next request waits in the ready list with the reason "no progress".
A second arm from the same session changes nothing, and your own typed
`/wb-continue` resets the count.

The leg closes when the lane reaches its next stopping stage, when the task's
`track:` changes, and when the task is done (`wb done`). A task with no track, and a lane
you have not started, keep the cap of 3. Quick has a cap of 5
and Known-fix a cap of 4, which their tracks set.

A crash can leave a leg's marker behind (its file is still called the run
marker), which keeps the cap lifted for that task.
Remove it by hand. `<stem>` is the task file's name without `.md`, such as
`dotfiles--lane-flow`:

```
rm -f "${XDG_STATE_HOME:-$HOME/.local/state}/wb/continue/run/<stem>"
```

**The restart chain.** Each automatic restart records how deep its chain is in the
fresh session's `born/<session-id>` marker: 1 after a restart you typed or
released, one more after an automatic one. A session at the cap
(`WB_CONTINUE_CHAIN_CAP`, else the number in its track's `cap:`, else 3) can't arm another automatic restart; its continue
waits with the reason "the restart chain reached its cap", and releasing it
starts a new chain. A prompt you type in a restarted session, other than the
launch prompt it started with, also starts a new chain: its next continue arms
at depth 0, so the cap only stops chains nobody has looked at. A cron's prompt
or a message from another session doesn't. The Stop hook checks the cap again in
its own environment, so a session can't lift it by setting
`WB_CONTINUE_CHAIN_CAP` for its arm. The helper's `helper-restarting` log line
names the depth.

The fresh Claude is told who wrote the command: its pick-up prints a `Command
source:` line, "typed by Jet" for your words or "written by the saving session,
not by Jet" for the session's own plan, which it carries out as written without
treating it as something you said. When you released the restart yourself
(<kbd>c</kbd>, <kbd>C</kbd>, <kbd>prefix</kbd> <kbd>y</kbd>) for a session-written
command, the line adds "; Jet released the restart": you approved the restart,
not the words. Only the line directly above "Command to carry out:" counts.
A restart with no command still says who started it, on a `Restart source:`
line, so a later save can name you from the pick-up output rather than
the request, which the pick-up deletes.

A script decides the row, never the session: it reads the transcript's record of
the prompt that opened the turn. A cron job, a task notification, a message from
another session or a usage-limit resume never counts as typed by you. "Looking at
the pane" means it's in copy mode, or it's the active pane of the active window
of a session whose client was used in the last minute.

## When it waits, and when it refuses

Nothing restarts while any of these hold. The request waits for the next quiet
turn end; if it is still waiting 30 minutes after the save, the next turn end
moves it to the ready list, and the picker shows it as ready to continue
before then:

- background work is running (monitors don't count);
- a scheduled job is pending;
- a `/decide` surface is open for the task (so its answers never arrive at a
  session that no longer exists; the session saves and arms as usual);
- the answer check blocks this turn end, because an answer you gave in chat has no
  decision recorded (it blocks once per reply, so a later turn end restarts);
- a new turn started, or there's text or a dialog on the input line.

A release (<kbd>c</kbd>, <kbd>C</kbd>, <kbd>prefix</kbd> <kbd>y</kbd>) that only
has to wait for one of these, or for a turn in progress, text on the input line, a
locked request or a missing turn-end record, tells you why in the tmux message
(or the picker's line) and in `continue.log`, and leaves the status line alone:
waiting is not a failure, so the yellow mark never shows for it.

A release that waits only on background work names it: "background work is still
running (make run); release again within 60 s to restart anyway; the restart stops
the running work". A second release of the same request within 60 seconds goes past
the background work and runs every other check as usual; after 60 seconds the next
release waits again and opens a new window. Releasing every task at once
(`release --all`, the picker's C) never goes past background work: its message is
cut to three lines, so press c on the row itself. When the work finishes on its own, a
release goes through on the same save. A pending scheduled job is different: the
release waits on it every time ("a scheduled job is pending"). Automatic restarts
always wait on both.

A release also waits, with "no turn end was recorded since the save (is the
wb-continue hook loaded?)", when the Stop hook has not recorded a turn end for the
save yet; without that record it can't tell whether background work is running.

A Claude that started before the `session-hooks` plugin was installed has no
hooks (a `/clear` doesn't load plugins), so nothing would ever restart it. The
hook's SessionStart and Stop leave a marker per session under
`~/.local/state/wb/continue/hooked/`; `wb continue arm` in a session without one
puts the save in the ready list with "restart Claude to get the hook", even when
the session declined the restart. Release it from the picker, and quit and start
Claude again to get the hook for next time. Without the hook nothing records that
session's turn ends, so a release can't see whether background work is running.
It still reads the session's transcript for prompts you typed after the save, and
still refuses when files or the branch moved.

The pick-up's last line, `Picked up the save of <time> (<request id>); carrying
out: …`, is the line the fresh Claude prints first. When the saving session
passed its next step in plain words, the pick-up labels that as its summary and
points at the entry's **Next:**, which holds the whole plan. This is why the
saving session passes nothing on stdin, or the whole plan, never a one-line
summary. The fresh Claude carries out only the command it receives, so a summary
would drop the rest of the plan.

A restart is **refused**, and the save is left untouched, when the save entry
changed, a newer Handoffs entry landed, the branch moved, or the working tree
changed since the save. A restart or a release is also refused with "the session
kept working after the save; save again" when you typed a prompt after the save,
including one you typed while a turn was running: the fresh Claude would start
from an older save and silently drop that work (the old session is still there
with `claude --resume <old-id>`). Run `/wb-continue stay` again, then release. Only your
own prompts count. Turns opened by a message from another session, a background
task's notification or a cron job don't, so a save stays good however many of
those arrive after it. The check reads the session's transcript, at each turn end
while the request waits and again right before the restart, so a prompt typed
between the two is caught too. When the transcript can't be read, the release or
restart is refused with "the session's transcript could not be read; save again".
Only a refusal or a failed restart shows as a yellow `↻N` in the status
line (its reason is on the pane, and the row's reason in the picker); the next
save in that pane clears it. `/clear` then `/wb-resume` always works as before.

A restart that began but never finished (the helper was killed, or its pane is
gone) stops blocking after five minutes (longer if you raised the prompt or pick-up
timeouts: never shorter than the helper's own waits plus a minute): the next save or
release turns it into a failed request naming the old session, and a failed request can
be released again. A request that already respawned its pane keeps the fresh session's
id through any wait, so it stays releasable: the release accepts the fresh Claude, the
Claude that saved (a helper killed before the respawn) or none, never another Claude.
A release also refuses when the restarted Claude has been used: if its transcript
shows a prompt you sent other than the pick-up prompt (a turn you opened, or a
message you typed while it was working), the request is refused with
"the restarted session was used; save again there", so a release never kills a
Claude you have been working in.

A pane at a plain shell is free to restart only when that shell has no child process:
a script, a loop or a background job in it blocks the release ("a command is still
running in the pane's shell"). Text typed after a bare shell prompt is not detected.

## How the fresh Claude picks up the save

The hook types `/wb-continue-pickup <request-id>` as the fresh Claude's first
prompt. That skill holds only the pick-up, so a restart loads about 3 KB of
skill text and not the 23 KB of `/wb-resume`.

The skill runs `wb continue pickup <request-id>` once and acts only on what it
prints: the frozen save entry and the one command to carry out. The script, not
the skill, checks that this session is the one the restart started, that the
save is unchanged and still the newest, and that the branch and working tree
haven't moved. It writes one `wb continue (auto)` line to Handoffs naming the
old session. The skill relays a refusal in one line, and a plain `/wb-resume`
then reads the task file as usual.

When a release checks whether you used the restarted session, only that exact
launch prompt (the `/wb-continue-pickup` command with the request id as its
whole argument) does not count as use.

## Reference

| Piece | What it is |
|---|---|
| `wb continue stage [<task>]` | What the save runs after its entry lands: records the save as a ready request |
| `wb continue arm [--decline] [<task>]` | What `/wb-continue` runs: records the request and picks its row |
| `wb continue status [<task>]` / `drop [<task>]` | Show or remove the task's request |
| `wb continue release <task> \| --all \| --pane <pane>` | Your release: the same checks, then the restart (picker <kbd>c</kbd>/<kbd>C</kbd>, <kbd>prefix</kbd> <kbd>y</kbd>) |
| `wb continue pickup <request-id>` | Run by the fresh Claude through `/wb-continue-pickup`; single use |
| `/wb-continue-pickup <request-id>` | The skill the restart types as the fresh Claude's first prompt. Typed only |
| `~/.local/state/wb/continue/<task>/` | The request: a frozen copy of the save entry, the instruction, the branch tip and working-tree hash at save time |
| `~/.local/state/wb/continue.log` | One line per change: `<time> wbc event=… stem=… id=… state=… reason="…"` |
| `~/.local/state/wb/continue/run/<task>` | The leg's marker (the path keeps the old word "run"): exists only while a leg is open |
| `session-hooks` plugin | Registers the Stop and SessionStart hooks (`wb-continue-hook.sh`); never also wire them in `settings.json` |
| Handoffs | Each restart adds one `wb continue (auto)` entry naming the old session; `claude --resume <old-id>` reopens it |

## Shadow mode and the off switch

The automatic restart ships in **shadow mode**: every check runs and the log gets
`event=would-restart`, but nothing restarts. Your own releases (<kbd>c</kbd>,
<kbd>C</kbd>, <kbd>prefix</kbd> <kbd>y</kbd>) are live from the start. After a
few days of the log agreeing with what you did by hand, turn shadow mode off:

```
touch ~/.local/state/wb/continue-live
```

To turn the feature off entirely (the hooks exit at once, sessions behave as they
did before): `touch ~/.local/state/wb/disable-continue`.

## Known rough edges

- **One Claude per tmux session.** A second Claude in the same session never
  claims a request, and that's all the handling it gets.
- **Messages sent during the restart's few seconds** go to a session that no
  longer exists. The sender's own task file still records the decision.
- **The input-line check reads Claude's screen.** If Claude Code changes its
  prompt glyph, every restart waits (it fails closed) until the check is updated.
- **Turns nobody typed are dropped without a word.** A turn opened by another
  session's message, a task notification or a cron doesn't make a save stale. Work
  such a turn did outside git (a task-store write outside Handoffs, a post, a
  decision made in conversation) is lost on restart, and the release doesn't say how
  many such turns it dropped.
- **A second release also covers background work started after the first.** The
  60-second window doesn't compare the task names, so a task that started between
  the two presses is stopped without being named.
- **A re-release after a failed restart skips the typed-prompt check** once the old
  Claude has left the pane. If you resumed the old session by hand, typed there and
  exited, the release restarts from the old save; only the git drift check stands
  in the way.

Known gaps, one line each; a gap reopens only on an incident:

- The no-progress brake reads each worktree's checked-out tip, not every branch
  of a stacked lane, so a restart that commits only to a branch that isn't
  checked out counts as a stall. It brakes early, which is the safe side.
- Untested: a pick-up whose track changed between arm and pick-up leaves the
  stage alone.
- Untested: a stage the definition no longer lists sends the request to the
  ready list.
- Untested: a typed arm at a stop stage of a cap-none track whose definition
  can't be read opens no leg.

## Next steps / reverting

- Pairs with [`/wb-resume`](wb-resume.md) (pick up by hand after a `/clear`). The fresh
  Claude runs `/wb-continue-pickup`.
- The design is in `docs/plans/2026-11-15-1125-feat-wb-continue-plan.md`.
- To revert: `touch ~/.local/state/wb/disable-continue`. The hooks share the
  `session-hooks` plugin with every other session hook, so there is no separate
  plugin link to remove.
