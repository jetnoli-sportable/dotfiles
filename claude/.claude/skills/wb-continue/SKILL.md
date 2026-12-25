---
name: wb-continue
description: "Use when Jet types /wb-continue <instruction>, or when a session reaches a step that must run in a fresh context (a build reaching its code review) and should continue by itself. Use /wb-continue stay (save without a restart) when Jet types it or says \"save my progress\", \"checkpoint this\", \"save state before I clear\" or \"write a handoff snapshot\"; always just before a manual /clear."
---

# wb-continue

`/wb-continue <instruction>` saves, restarts this pane in a fresh context, and
carries out the instruction. It replaces the manual save, `/clear`,
`/wb-resume` round trip for stops where Jet has nothing to decide.

`/wb-continue stay` only saves: it runs the save steps, writes the entry, and
stops. Nothing restarts. Jet runs `/clear` himself and `/wb-resume` picks the
work up, or he releases the staged save later from the picker or with the
continue key. See "Save and stay" below.

Never try to clear your own context. This skill writes the save and a restart
request. When the turn ends, the wb-continue Stop hook checks that nothing is
still running and restarts the pane. The fresh Claude picks up exactly this save
through `/wb-continue-pickup`. The guide `docs/guides/wb-continue.md` has the
reasons.

## Who decides what

The script decides whether a request restarts by itself, never this skill. The
skill can only decline (step 3). It cannot make a request qualify.

- **Jet typed `/wb-continue`** (the turn opened with it): any instruction
  qualifies. The script reads his words from the transcript's record
  of the prompt, and the fresh Claude receives them verbatim.
- **The session called it** (through the Skill tool, or in a turn Jet opened
  with something else): it restarts by itself only when the command is on the
  automatic list, Jet isn't looking at the pane, and the branch tip and working
  tree are unchanged since the save (or the tree is clean when there is no save
  snapshot). The list holds a read-only code review (`/ce-code-review`,
  `/compound-engineering:ce-code-review` or `/code-review`), `/ce-work` with at
  most one `.md` plan path, and a bare `/haircut`. Anything else waits in the
  picker's "ready to continue" list for Jet to release with one key.
- **A session started by a restart** may restart itself the same way up to a
  restart chain depth of 3 (`WB_CONTINUE_CHAIN_CAP`). A restart Jet typed or
  released is depth 1, and each automatic one adds 1. At the cap the continue
  goes to the ready list. A release, or a `/wb-continue` Jet types, starts a
  new chain.
- **A tracked task** (its task file has `track:`): the track definition decides
  what restarts by itself, not the list above. A command restarts when the
  definition lists it for the current stage or the stage directly after, and
  the pick-up moves `stage:` to that stage. A track can set its own depth cap, and
  a review stage has a limit of rounds. On a leg Jet opened (the stretch of a
  lane from one stopping stage to the next) there is no depth cap. The
  no-progress brake stops the leg instead. Decline (step 3) only at a
  stopping stage or a stop condition the definition lists. See `/track`.

## Save and stay

`/wb-continue stay`, or a plain "save my progress", and always just before a
manual `/clear`:

1. Run steps 1 to 5 of `references/save-steps.md`. A concrete next action Jet
   named goes in the run block as usual; a plain save has none.
2. Reply with one line confirming the save landed and that running `/clear` is
   the next manual step, e.g. `Saved to ## Handoffs — /clear when you're
   ready.` When the drift check found drift, add one sentence saying what
   drifted.
3. Stop. Don't arm, don't decline, don't restart. The request step 5 staged
   sits in the picker's ready list until Jet releases it.

## What to do

A bare `/wb-continue`, or one with an instruction:

### 1. Save

Run steps 1 to 5 of `references/save-steps.md`: locate the task through
`@task`, record the session's decisions, run the drift check, compose the
entry, and do step 5's writes. `references/entry-examples.md` shows entries
written out. The instruction is the save's next action.

- **Next:** describes it in plain words.
- When the instruction is a command (it starts with `/` or names a skill to
  run), also copy it exactly into the ` ```run ` block.
- When you call `/wb-continue` yourself and the next step is plain words, the
  whole plan is **Next:**. In step 4 pass nothing on stdin, or the whole of
  **Next:**. Never pass a one-line summary or its first sentence.
- The save's step 5 already stages a ready request (`wb continue stage`). The
  arm in step 4 replaces it.

If any part of the save fails or stops (no `@task`, a write refused), stop
there. Never arm without a save that landed.

### 2. Don't say "/clear when you're ready"

That line belongs to `stay`. Step 5 below replaces it.

### 3. Decline when Jet must act first

Decline the restart (`--decline` in step 4) when the save says Jet has to do
something before the next step: switch the model or effort, answer a question,
read or approve something, or run a command only he can run. A declined request
still lands in the ready list, and Jet releases it once he has done his part.

An open `/decide` surface for this task needs no decline. Save and arm as
usual. The hook won't restart a pane while the needs-you marker has lines.

### 4. Arm

Pass the instruction on stdin exactly as given (step 1 covers a plain-words
step you chose). When Jet typed the command, the script ignores
stdin and reads his words itself.

```bash
printf '%s' "$instruction" | wb continue arm "$task_file"
# when declining:
printf '%s' "$instruction" | wb continue arm --decline "$task_file"
```

### 5. Say what happens, then end the turn

Write one line built from what `wb continue arm` printed. It says that the pane
restarts into a fresh context when this turn ends, and with which command, or
that the save waits in the picker's ready list, and why. When a `/decide`
surface is open, it says the hook holds the restart until the surface is
answered. When step 1's drift check found drift, add one sentence saying what drifted.

When arm's reason says this Claude has no wb-continue hook (it prints `ready —
this Claude has no wb-continue hook …`), no restart will come. Say that the
save waits in the ready list, to release from the picker or with the continue
key, and that quitting and restarting Claude gets the hook for next time. Never
promise a restart in that case.

Then end the turn at once. Don't carry out the instruction yourself, don't
start anything in the background, and don't schedule anything. Background work
or a scheduled wakeup holds the restart until it finishes.

## Rules

- Never type into any pane, never send `/clear`, never run `tmux send-keys`.
  The restart belongs to the Stop hook and its helper.
- One request per task. Running `/wb-continue` again replaces the last request.
- `/wb-continue stay` means save and stay. Don't arm a restart from it. Jet
  releases it from the picker or with the continue key.
