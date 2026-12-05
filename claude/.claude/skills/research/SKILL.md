---
name: research
description: "Use when Jet types /research, asks for a best-practices pass on how a common problem is usually handled, or wants a tool, repo, plugin or skill vetted before adopting it, or when another skill needs either."
---

# /research

Two jobs: a best-practices pass (section 1) and vetting something before
it's adopted (section 2). Say which one in a line before starting.

Arguments: `$ARGUMENTS` (the question, or nothing to ask for one)

Other research goes elsewhere. Say so in one line and invoke that skill:

- Named options, and the question is which one: `compound-engineering:ce-pov`.
- How or why something works the way it does: `compound-engineering:ce-explain`.
- A sourced report on an open field: `anthropic-skills:deep-research`.
- A fact one page settles: answer it inline, with its source.

When another skill calls this one, it says which job and where the result
goes; return it in the shape the caller asks for.

## 1. Best-practices pass

1. Write the problem as a neutral phrase, without naming the current
   solution, so the searches find the field and not this repo.
2. Run 3–5 standard web searches, in one turn. Prefer official docs, the
   tool's own maintainers, and engineering write-ups with real systems behind
   them. Use extended search only when standard results are thin or out of
   date.
3. Read the two or three best pages (the `web-fetch` agent, or WebFetch).
4. A practice counts when two independent sources you read describe it.
   Something only a search snippet supports goes on a separate **Leads**
   list, marked unread, never among the practices. Note where sources
   disagree, and mark vendor content as vendor content.
5. Compare against what this repo or setup does now, citing file and line.

Output, in chat: each practice in one line with its sources, what Jet does
now, and the gap if there is one. Then the leads, if any. End with a
recommendation and its options, pros and cons. No subagents, and no report
file unless asked.

## 2. Vetting a skill, plugin or tool

Never install anything while vetting. For a product or library, run
`compound-engineering:ce-pov` on the adoption question first, then these
checks on anything it would install. Read before judging:

1. **Read all of it.** The SKILL.md, its references, and every script it
   runs. Registry listings and READMEs are claims, not the skill.
2. **What it runs and sends.** Commands, `curl` or other network calls,
   API keys it needs, Docker images (pinned or not), hosted services that
   receive code or config.
3. **What it writes, and where.** Repo folders it creates. These dotfiles
   are, or will become, public, and in an employer repo anything a skill
   writes is employer content.
4. **Overlap.** Compare its description and triggers with what's installed:
   `~/.claude/skills/` (some entries link into `~/.agents/skills/`), and the
   plugins under `~/.claude/plugins/`. Two skills that trigger on the same
   words fight each other. Every installed skill also adds its description
   to each session's context.
5. **Upkeep.** License, maintainers, last release, open issues. A
   one-maintainer beta is fine to adapt, riskier to adopt.

Verdict: **adopt** (install as is), **adapt** (borrow ideas into a skill of
Jet's own), or **skip**, with one line on why and the options' pros and
cons. Jet chooses; installing is a separate step Jet approves.

## Rules

- State facts with their source. Mark what you couldn't verify, and say when
  a page failed to load.
- Employer details never go in these dotfiles; work findings go in the work
  repo or the task store.
- Inside a wb task, record a decision Jet makes with `/wb-decide`, and put
  long findings in a file in the task's dossier, not only in chat.
