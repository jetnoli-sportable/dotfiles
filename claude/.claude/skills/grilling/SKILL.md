---
name: grilling
description: "Use when Jet wants a plan, decision or idea stress-tested by relentless questioning, or says \"grill me\" or any other 'grill' phrase."
---

This skill is ours. It began as Matt Pocock's `grilling` skill (credit in `LICENSE`) and no longer tracks it.

Interview Jet relentlessly until you reach a shared understanding, and leave nothing behind that lives only in the chat. Every answer and every term is written down the moment it settles.

Map the work as a **design tree**: every decision branches into the decisions that hang off it. Work the tree in **rounds**. The **frontier** is every decision whose prerequisites are already settled. These are the questions you can ask now without guessing at answers you haven't heard yet. Ask the whole frontier in one round, then wait for the answers. Each answer reshapes the tree: settled decisions push the frontier outward and unblock the questions that depended on them. Recompute the frontier and ask the next round. A question whose answer depends on another question still open in this round belongs to a later round.

`references/scenarios.md` shows the expected behaviour case by case.

## Read first

Before each round, check every recommendation you are about to give against what is already written:

- the task's recorded Decisions, the files in `decisions/` in the task's dossier, in force and superseded;
- the repo's glossary, so each question uses its terms and a new term doesn't duplicate one;
- the code the question is about.

When a recommendation would contradict a recorded decision or the code, the contradiction becomes the question. Cite the decision or the file, and ask whether to change it. Never recommend over it silently.

## Terms first

When a word in play could mean two things, ask about it in the earliest round, ahead of the questions that depend on it. Pin the boundary with an invented, concrete edge case: "a family shares one login but has two customers on the invoice. Is that one account or two?"

Write a settled term down the moment it settles. Where it goes depends on its scope. "The repo" is the task's `repo:` field, or the current checkout when there is no task, so a work task's term never lands in this repo's glossary.

- **A term that outlives the task** goes in the repo's glossary when it has one. With no glossary, it goes in the repo's concepts file or a similar vocabulary file, and you offer to create a glossary.
- **A task-scoped term** goes under Vocabulary in `design-record.md` on a tracked task, or as `wb decision "Term: <term>"` otherwise.

A new glossary entry is one or two sentences saying what the term is, then an `_Avoid_:` line naming the rejected synonyms. It holds no implementation detail: no paths, no function names. Leave existing entries as they are.

```markdown
## Account

A customer who can be invoiced. One login may act for several accounts.

_Avoid_: user, login, profile
```

## Ask

Where a round goes depends on how many questions it holds:

- **One to three questions:** in chat, in the round format below.
- **Four or more:** on one `/decide` page. Later rounds go on that same page as a new round, never on a new page and never back in chat. The one exception is a question left open when its page is cleared (Record as you go).

Each question follows the explaining rules. Say why it matters first. Define a term at its first use. Put the recommended answer last, and word the question so "yes" accepts it.

The round format in chat:

```
❓ **Q1** - **<question title>**: <why it matters, then the question; it may run to several paragraphs and list choices>

➡️ <your recommended answer>

---

❓ **Q2** - **<question title>**: <why it matters, then the question>

➡️ <your recommended answer>
```

## Record as you go

Record each answer with `wb decision` as soon as it settles, before you compose the next round. Never batch the answers at the end. On a `/decide` page, its own recording step writes them.

```bash
wb decision "Loans renew at most twice" <<'ENTRY'
Jet, 2026-12-17 (asked): a loan renews at most twice; the third request is refused with the due date.
ENTRY
```

When the decision's title differs from the question's, add `--answers "<question title>"`, once for each question it settles. Terms are included: `wb decision --answers "What an account is" "Term: account"`. A question that settled a glossary term still needs its decision.

When Jet didn't settle a question, ask it again in your closing reply, in the ❓ format with the same title. A Stop hook checks the last round he answered, and sends you back once if a question was neither recorded nor asked again. A question marked open when its page is cleared (`wb decide-clear --open`) is asked again the same way, in chat.

With no wb task, `wb decision` can't run. Keep a running **Settled** list in chat instead: each settled answer and each task-scoped term, one line each, added to as they settle. Repeat the full list when the session is done.

## Lookups

Finding facts is your job, never Jet's. When a frontier question needs a fact from the code, the store or a tool, look it up yourself, and hand a long lookup to a sub-agent. A running lookup is an unsettled prerequisite. The questions that depend on it wait for its result, and the rest of the frontier goes out now. The decisions are Jet's: put each one to him and wait.

## Independent review

When the frontier is empty, run a review round if either of these holds:

- the grilling settled a plan or a design, such as Full's design stage, Quick's design-plan or a standalone grilling of a plan;
- the session was large, or of high value, impact or risk.

Two read-only reviewers check the agreed plan or design, one for over-engineering and one for gaps. Run them as section 1 of `haircut/references/plan-haircut.md` says, with the agreed design in place of the plan when no plan is written yet. Skip its other sections: here nothing is applied, and every proposed cut and gap comes back to Jet as one final round, asked and recorded like any other.

On a tracked task, this round reviews the agreed design, before a plan is written. The plan haircut (`/haircut plan`) then reviews the written plan, in the `plan` or `design-plan` stage. They read different things, so both run.

Skip this round after a grilling that only answered stray questions, such as one question at intake. Questions the plan haircut raised count as stray: they start no second review.

## Done

The session is done when all of these hold:

- the frontier is empty, with every branch of the design tree visited and nothing left silently assumed;
- every fact looked up, with no lookup still running;
- the review round answered, when the Independent review section calls for one;
- Jet confirms you have reached a shared understanding.

Don't act on the result before that.
