---
title: wb-decide
status: current
tile: Record a decision into the task's decisions, tell the family sessions it affects, and offer to promote it into the family's CONCEPTS.md.
group: skills
kind: guide
updated: 2026-11-29
---

## Overview

`/wb-decide` records a decision made in a wb session. Decisions made in a
session vanish unless someone writes them into the task's dossier as a
decision file. That matters because the recorded decisions are what a later
session, a reviewer, or you in a month reads to learn *why* the code looks the
way it does.

The live agent is the only one with the full conversation, so it makes the call
and does the write: an ordinary `wb append … Decisions`. `/wb-continue`'s save and
`/close-out` also draft the session's decisions this way, without asking first,
and list the titles so a wrong one can be replaced.

**After a record: telling the rest of the family.** A recorded decision reaches
the other live sessions it affects in the same task family. Other running
sessions never see this task's decisions, so without this a sibling session
could keep building on an assumption that had just changed. After any
successful Decisions append, the skill (step 6) lists the family's live
sessions (`wb family <task> --sessions`, which gives each Claude's SendMessage
name, matched by name against ListAgents), reads each one's `## Plan` and
latest Handoffs entry, and messages only those the decision changes something
for. The default is nobody. A session waiting on its user is named but not
messaged. A session busy in a shell command (a decision buffer, say) is
messaged, and the message waits for its next tool round. A family session where
no Claude's name could be read is listed as "no Claude found", so you can check
by hand whether one was running. `/close-out` sends once per run, not once per
entry. Each message starts `[wb-propagate]` and tells the recipient to act only
within its own task, not to reply or forward, and not to send on any decision it
records because of the message. Such a decision ends with a
`- Prompted-by: [wb-propagate] from <task>` bullet, which every later send
skips.

Step 7 is the promotion offer: copying a decision that changes how the system
behaves into the family's `CONCEPTS.md`, which every new session in the family
loads. It shows the exact lines, the target file, which tasks it reaches and
what each line supersedes, and writes only what you approve. `/close-out`
always offers it. Mid-session it is offered only when the family already has a
`CONCEPTS.md` and another family session is live. Creating a family's first
`CONCEPTS.md` happens only at `/close-out`, followed by
`wb family <task> --reseed` so existing worktrees import it.

## Try it now

In any wb session, after something is actually settled:

```
/wb-decide
```

or `/wb-decide <one-line hint>` to say which decision. Claude reads the
task's existing decision files for style, composes decided / rejected /
why, appends it with `wb append`, and confirms:

```
Recorded to decisions.
```

The command writes one file in the task's `decisions/` (see [wb-guide](../wb-guide.html), "Dossier layout"). Style
and duplicate checks read those files, and a decision that reverses an earlier one
goes through `wb decide-supersede <task> <old-id> -`. That writes the new file with
`supersedes: [<old-id>]` and flips the old file to `status: superseded`, in one
locked step. The family's concepts file is `concepts.md` in the dossier.

## Reference

| Invocation | What it does |
|---|---|
| `/wb-decide [hint]` | Compose a new entry from the conversation and `wb append` it as a decision file. If nothing was actually decided it says so and writes nothing. |

Entries are append-only; a correction is a new entry made with
`wb decide-supersede`, never a rewrite. The write uses a
`<<'WB_DECISION_END'` heredoc rather than `<<'EOF'`, so an entry line reading
exactly `EOF` can't end it early.

**One choice per entry.** When the conversation settled two choices that could
change separately, each gets its own call, so a later reversal replaces a whole
entry.

**Close-out interaction.** `/close-out` step 4 drafts the session's decisions
before the wind-down. If the task has no decisions after it, the agent either
writes a real entry or appends an affirmed marker
(`### <timestamp> — close-out` / `_No decisions: <reason>_`) via `wb append`.
An empty `decisions/` with no marker keeps meaning "nobody checked". Tasks
closed with bare `wb done` (no `/close-out`) are left unmarked.

**`/wb-continue` interaction.** The `/wb-continue` save drafts the session's decisions before
composing its entry, so the Handoffs entry's **Done** can name them by title.

## Known rough edges

- Only works inside a wb tmux session with `@task` set; elsewhere it stops
  with a one-line error and writes nothing.
- `/clear` and `wb resume` session-id behaviour is still being confirmed
  live.
