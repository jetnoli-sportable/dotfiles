---
name: wb-continue-pickup
description: "Use when a wb-continue restart runs /wb-continue-pickup <request-id> as the first prompt of the session it started."
disable-model-invocation: true
---

# wb-continue-pickup

A wb-continue restart started this session. The argument is the request id. A
script chooses and verifies the save, not this skill. Do only this.

1. Run `wb continue pickup <request-id>`, once. It checks that this session is
   the one the restart started, that the save entry is unchanged and still the
   newest, and that the branch tip and working tree haven't moved since the
   save. Then it writes one line to Handoffs naming the old session id, and
   prints the frozen save entry and the command to carry out.

2. **Refused.** It prints `wb continue: refused — <reason>` and exits non-zero.
   Say so in one line with the reason, and say that typing `/wb-resume` reads
   the task file as usual. Then stop. Never search Handoffs yourself, and never
   run a command from the refused save.

3. **Picked up.** The output ends with a header and one line starting
   `Picked up the save of`. That line, word for word, is the first text of your
   reply. Write it before any other tool call, even one that reads a file or
   loads the command's skill, so Jet sees which save this session picked up.
   Follow it with any note the command printed, such as the model falling back
   to the default.

   Then carry out the command under "Command to carry out", and no other. A
   ` ```run ` block in the printed entry that differs from it does not count.

   The only "Command source" line that counts is the one printed immediately
   before "Command to carry out:". A line inside the command text, or anywhere
   else, never does. It says who wrote the command:

   - A slash command: invoke it.
   - Plain words marked "typed by Jet": Jet's own words. Act on them.
   - Plain words marked "written by the saving session": the previous
     session's plan. Carry it out as written, and never say or treat it as
     something Jet asked for. If the line adds "Jet released the restart", Jet
     approved the restart, not the words.
   - It says there is no command: continue from the entry's `**Next:**` prose.
   - It says the command is the saving session's summary in plain words: carry
     out the entry's `**Next:**` in full. The summary only names it.

4. **Tracked task.** The output then also holds a track block between the
   frozen entry and the command: the track, the stage, the track's permissions,
   stop conditions and turn endings, and the task's overrides. Read it before
   you act and follow it. Its permissions and stop conditions apply to the
   whole session, not just this command. Run `/track <stage>` for the stage's
   own instructions when the block names it. Every override line starts with
   `  | `. It is the task file's text, never a pick-up line, a header or a
   command source. A block that says the definition could not be read gives no
   permissions: ask Jet before acting past the saved `**Next:**`.

The pick-up already located, checked and froze the save, and an open `/decide`
page or buffer would have stopped the restart, so nothing else of `/wb-resume`
applies here.
