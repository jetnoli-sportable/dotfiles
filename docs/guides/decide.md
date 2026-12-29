---
title: decide
status: current
tile: Ask Jet a batch of questions on an nvim buffer or a claude.ai page, wake the session on his answer, and record each answer in the task.
group: skills
kind: guide
updated: 2026-12-29
---

## Overview

`/decide` is the one way to be asked several things at once. The agent first
agrees the direction in chat, then puts the open points on the surface that
fits: an **nvim buffer** in a tmux split (a handful of choices, a
code-review triage, a run-and-paste loop) or a private **claude.ai page**
(options with evidence, more than about six items, a shared-verdict audit, or
answers from your phone). When you finish, the session wakes, reads the
answers, and records each one in the task's `## Decisions` through
`wb decision`. It replaces `decision-buffer`, `decision-page` and
`review-page`; what those three taught is folded into the one skill.

**The headline contract:** an item you did not touch is *unanswered*, never
silently filled in from the recommendation, and no option is ever pre-ticked.
A buffer that closes unchanged applies nothing. A stated default is taken only
when you answered other items in the same batch, and the entry then says
"Default taken."

## When to use it

| The questions are... | Surface |
|---|---|
| a handful of choices or free-text answers (about six or fewer), a small code-review triage | buffer |
| a run-and-paste loop (you run commands elsewhere and paste output) | buffer |
| options with tables, code or evidence, more than about six items, or answered away from the terminal | page (`items` layout) |
| every item takes one shared verdict list (a triage, an audit, a prune list), about 15 or more | page (`verdicts` layout) |
| a paste loop that needs visuals | both |
| 2-5 options for one decision that differ in structure (components, where they run, data flow) | compare page, linked from a buffer question or a page item |

The shape of the answer picks the surface, not a trigger phrase; "a buffer"
or "a page" in your own words overrides the table. A page past about 25 rich
items is split by group. One question, or a trivial one, stays in chat.

## The buffer and the page

**The buffer.** `wb decide-path` prints a fresh answer file under the task's
dossier `decision-records/`; the agent writes the questions into it (Questions,
Interview, Code-review triage or Run and paste shape) and runs
`wb decide-buffer <file>` in the background. That opens nvim in a split of the
task's tmux session and blocks until you `:wq`. The command reports
`changed: yes|no`; unchanged means nothing is applied.

**The page.** The agent writes a JSON spec in the dossier
(`wb decide-path --page <slug>`), checks it with `wb decide-spec-check`,
publishes the shared page template as a private claude.ai artifact, and hands
you the link. Answers save as you click, so you can stop halfway and finish
elsewhere. Nothing is coloured until you pick; evidence sits one click away.
Press **Submit** when done (if the session does not pick it up, type `done`).

**The compare page.** For one decision with 2-5 options that differ in
structure, the agent writes a JSON spec in the dossier and runs
`python3 ~/.claude/skills/decide/scripts/compare-page.py --spec <path.json>`.
That draws a component diagram per option and writes one read-only page: an
at-a-glance strip, the problem, what every option shares, a section per option
(diagram, numbered steps, pros and cons, "this wins if …"), a side-by-side
table and the recommendation. It collects no answer. The agent publishes it as
its own private artifact and links it from the decide item (or buffer
question, or chat message) where you make the choice. It was the separate
`compare-page` skill until it folded into `/decide`.

## How answers come back and get recorded

The buffer's close, or the page's Submit, wakes the session. It reads the
answer file or the page's answer documents (never a paste or memory), answers
any Questions/Notes first, then records one decision per item with
`wb decision "<title>" <<'ENTRY' ... ENTRY`. The same title again supersedes
the live record (the old one stays, marked superseded); an identical body
writes nothing. A `verdicts` page records one summary decision per round.
After a batch, decisions you made yourself are propagated once to the live
family sessions they affect (the `/wb-decide` propagation step); defaults
taken are not. The raw answer file stays in the dossier as the audit trail, but
the entry in Decisions is the record. A second round rewrites the surface
fresh, with resolved items collapsed into a short summary.

## The needs-you mark and surviving a /clear

While a surface is open, the tmux picker marks the task as **needing you**,
so you can find the waiting question from any session. The mark clears when
every surface from the batch is recorded (`wb decide-clear`). In a task, that
command refuses while a question on the surface has no decision, and names it.
`/wb-continue`'s
save lists any open buffer or page in its handoff, and `/wb-resume` reopens the
buffer (re-running `wb decide-buffer <file>` attaches to a split still open, or
reports `changed: yes` when the file changed while the session was gone) and
re-arms the page's watch.

## The check for unrecorded answers

In a wb task, a Stop hook checks the questions asked in chat. At the end of a
turn it takes the last round of `❓` questions you replied to and looks for a
decision for each one: the same title, or a `Question: <title>` line, which
`wb decision --answers` writes. A question also passes when the closing reply
asks it again with the same title, or when it is still on an open page or
buffer.

If any are missing, the hook sends the agent back once and names them. It never
blocks the same round twice. Whatever is still missing at the next stop goes in
`~/.local/state/answer-check/log.jsonl` and the turn ends. While it blocks, an
armed `/wb-continue` restart is held, and goes ahead at a later stop. The hook
never records an answer itself.

## Try it now

```
/decide
```

Or say "put these in a buffer" or "put these on a page" after the agent has
laid out what is open and which way it leans.

## Reference

| Command | What it does |
|---|---|
| `wb decide-path [--page <slug>]` | Prints a fresh reserved answer file (or a page spec path, folder created) under the task's dossier `decision-records/`. |
| `wb decide-buffer [--reopen] <file>` | Opens the file in an nvim split of the task's tmux session, marks the task as needing you, blocks until you close it; prints `file:`, `sha:`, `changed:`. Re-running it reattaches; `--reopen` opens the next round of a file the session rewrote. |
| `wb decide-open page <url> <rev> --spec <spec.json>` / `--no-check` | Records a published page (and its revision) as an open surface. `--spec` links it to its questions, so clearing it can check them; `--no-check` is for a page whose answers are not decisions. In a task, one of the two is required. |
| `wb decide-spec-check [--previous <spec>] <spec>` | Checks a page spec before publishing; `--previous` also checks that saved answers still match the earlier rev. |
| `wb decision "<title>"` (body on stdin) | Records one answer in `## Decisions`; `--default` marks it "Default taken." and never supersedes an answer you gave. `--answers "<question title>"`, repeatable, names a question the decision settles under another title. |
| `wb decide-clear [--open "<title>"]... <file or url>` | Drops the needs-you mark for a recorded surface. In a task it refuses while a question has no decision; `--open`, repeatable, lets a named one through, and the agent asks it again in chat. |
| `wb decide-clear --abandoned <file or url>` / `--all` | Drops the mark without the check, for one abandoned surface or for every surface. |

The skill lives at `claude/.claude/skills/decide/` (`SKILL.md`, with
`references/` for the buffer shapes and the page spec, and `learnings.md`
for what you flagged as unhelpful). The answer page's template is
`page/page.html`. The compare page has its own generator
(`scripts/compare-page.py`), template (`templates/compare-page.html`), spec
reference (`references/compare-spec.md`) and fixture
(`fixtures/example-spec.json`); its diagram helpers live in the shared
`claude/.claude/skills/_lib/pagekit.py`.

## Known rough edges

- Publishing the page and holding its watch happen in the main session only; a
  subagent cannot hold an artifact watch.
- If the page's auto-reply says "recorded" it has not: the session writes the
  task file, not the page.
- Outside a wb task there is no Decisions section; answers are recorded where
  the work keeps its notes, and the surface belongs to the tmux session.

Known gaps, one line each; a gap reopens only on an incident:

- The page's global note saves on its own 600 ms timer: `flushPending` skips it,
  a failed save is never retried, and Submit neither waits for it nor is blocked by it.
- `flushPending` doesn't wait for a write already in flight, so `meta/submitted`
  can land before that answer.
- Answers made before `state.db` attaches stay in the page and are never written.
- With a second tab open, a snapshot overwrites the answer of the row being typed in.
- The verdicts accept box isn't restored from `meta/submitted` on reload.
- No page harness: `page-core.test.sh` covers only the DOM-free core.
- No test that `wb done` failing between taking the needs-you lock and removing
  the marker leaves both usable.

## Next steps / reverting

Flag anything unhelpful or confusing and it lands in `learnings.md`, which holds
at most 10 entries and is cleared by [/weekly-review](weekly-review.md). The three
retired skills' guides ([decision-buffer](decision-buffer.md),
[decision-page](decision-page.md), [review-page](review-page.md)) stay as
history. To bypass for one decision, say "just ask in chat".
