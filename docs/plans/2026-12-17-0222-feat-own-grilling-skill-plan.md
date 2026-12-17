---
title: Our own grilling skill, with a glossary - Plan
type: feat
date: 2026-12-17
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Our own grilling skill, with a glossary - Plan

## Goal Capsule

- **Objective:** a grilling session leaves nothing behind in the chat that only lives there: every settled answer and every settled term is written down as it settles, questions arrive on the right surface, nothing contradicts what was already decided, and the agreed plan gets an independent check for over-engineering before it counts as done.
- **Means:** rewrite `claude/.claude/skills/grilling/SKILL.md` as our own skill (KTD1), with scenarios and a shell test pinning its rules (KTD3); point `design-stage.md` at it; remove `wait-what` (KTD4).
- **Authority:** the task brief (`dossiers/dotfiles--own-grilling/brief.md` in the task store) and its three decisions, then this plan.
- **Stop conditions:** a design choice not covered by R1–R12 or the KTDs; any wording that would put a work fact (employer, product, repo names other than dotfiles) into the skill or its examples.
- **Execution profile:** markdown skill files plus one bash test in `scripts/.config/scripts/tmux/tests/`. Branch `own-grilling`, one draft PR against `development`.
- **Who finishes:** `/ce-work`, then `/haircut` and `/ce-code-review` in fresh sessions (Fix track). Jet merges.

## Product Contract

### Summary

Grilling becomes ours. It keeps upstream's rounds, frontier and recommended answers, and adds: the chat-or-page surface rule, reading Decisions and code before asking, settling overloaded terms first and recording them, recording each answer with `wb decision` as it settles, finishing lookups before dependent questions, and a final independent review round. `wait-what` goes.

### Problem Frame

Our `grilling` is a near-verbatim copy of Matt Pocock's. In today's sessions Jet had to redirect questions to a page twice, ask for the independent review himself, and recorded decisions were ignored 16+ times across mined transcripts. Upstream's `domain-modeling` skill shows how to treat vocabulary (sharpen, record inline, keep the glossary free of implementation detail), but its `GLOSSARY.md` plus ADR files do not fit our store, where Decisions records already do the ADR job.

### Requirements

**Ownership**

- R1. The skill states it is ours and no longer tracks upstream; `LICENSE` keeps the MIT text and the credit to Matt Pocock, with a line saying it was adapted.
- R2. Nothing in the skill or its scenarios names a work repo, product or employer.

**Before asking**

- R3. Before a round, check each recommendation against the task's recorded Decisions (`decisions/` in the dossier) and the code; a contradiction becomes a question, never a silent override.
- R4. A question that depends on a running lookup waits for it; the session is done only once every fact is looked up.

**Terms**

- R5. When a word in play could mean two things, its question goes in the earliest round, ahead of questions that depend on it, and uses an invented concrete edge case to pin the boundary.
- R6. A settled term is written the moment it settles, by scope ("the repo" is the task's `repo:` field, or the current checkout with no task, so a work task's term never lands in the dotfiles glossary): a term that outlives the task goes in the repo's glossary when one exists, in the tight format (one or two sentences, what it is, an `_Avoid_:` line for rejected synonyms, no implementation detail); with no glossary, it goes in the repo's concepts or similar vocabulary file, and grilling offers to create a glossary; a task-scoped term goes in `design-record.md` Vocabulary on Lane, or as `wb decision "Term: <term>"` otherwise.

**Asking and recording**

- R7. A round of one to three questions goes in chat in the round format; four or more go on one `/decide` page, and later rounds go on that same page.
- R8. Each question follows Jet's explaining rules: why it matters first, terms defined at first use, recommendation last, worded so "yes" accepts it.
- R9. Each answer is recorded with `wb decision` when it settles, not in a batch at the end. In a session with no wb task, `wb decision` cannot run: settled answers and task-scoped terms go in a running "Settled" list in chat instead, repeated in full at done.

**Done**

- R10. When the frontier is empty and the grilling settled a plan or design (Lane's design stage, Fix's design-plan, a standalone grilling of a plan), or the session was large, high value, high impact or high risk, two read-only reviewers on different models (Sonnet and Fable, through the Agent tool) check the agreed plan: one for over-engineering, briefed with `pragmatic-review/references/sequencing-checks.md` and `sizing-test.md` (not the interactive skill itself), one for gaps. Their proposed cuts come back to Jet as one final round. A note says to point this step at the plan-haircut step once it exists, and names the dependency: the coordinator's audit recommends cutting `pragmatic-review`, so these two files may move. A grilling that only answered stray questions skips this round.
- R11. Done means: frontier empty, every fact looked up, the review round answered when R10 calls for it, and Jet confirms the shared understanding.

**Glossary reader**

- R12. `wait-what` is removed; grilling is the glossary's reader (R6, R3).

### Key Decisions

- **Where a settled term goes** — repo glossary if it exists, else the repo's concepts or similar file plus an offer to create a glossary (session-settled: user-directed — chosen over creating `GLOSSARY.md` in every repo and over task-only terms: Jet's Q1 answer, 2026-12-17). Governs R6.
- **Remove `wait-what`** (session-settled: user-approved — chosen over repointing it at the glossary: `/ce-pov` found no typed run and grilling already reads the glossary; Jet asked for the POV, 2026-12-17). Governs R12.

### Scope Boundaries

- Not doing a `GLOSSARY.md` or `docs/adr/` per repo, nor separate decision-record files.
- Not building the plan-haircut stage; R10 only notes it.
- Deferred to its own task: a deterministic check that every answer was recorded (Jet, 2026-12-17).
- Not adding question metadata (impact or confidence labels); upstream rejected it.
- Not rewriting existing `docs/glossary.md` entries that carry paths; only new entries follow the tight format.

## Planning Contract

### Key Technical Decisions

- KTD1. One skill file plus references, no second `domain-modeling` skill: upstream's split is why its paper trail silently fails to load; folding term rules into grilling keeps one load.
- KTD2. `design-stage.md` section 3 keeps the "record into design-record with IDs" parts that are Lane-specific and cites grilling for the surface threshold instead of restating it (one owner per rule); the "don't edit that skill" line goes.
- KTD3. Tests are `claude/.claude/skills/grilling/references/scenarios.md` plus `scripts/.config/scripts/tmux/tests/grilling-skill.test.sh`, which greps the skill for each pinned rule and fails naming the missing one (session-settled: user-directed — chosen over scenarios alone: Jet's Q3 answer, 2026-12-17).
- KTD4. Removing `wait-what` deletes its directory and regenerates `docs/INDEX.md` with `docgen index`; the generated file is never hand-edited.

## Implementation Units

### U1. Scenarios and the pinning test (first)

- **Goal:** the expected behaviour is written down and checked before the skill changes.
- **Requirements:** R2–R11.
- **Dependencies:** none.
- **Files:** `claude/.claude/skills/grilling/references/scenarios.md` (new), `scripts/.config/scripts/tmux/tests/grilling-skill.test.sh` (new).
- **Approach:**
  1. Write five or six scenarios, each with a short setup and the expected behaviour, using neutral examples (a library, a shop), never work ones.
  2. Write the test in the style of `settings-deny-rules.test.sh`: `ok`/`bad` helpers, one check per rule, exit non-zero when any fails.
- **Execution note:** run the test against the current skill and see it fail before U2.
- **Patterns to follow:** `scripts/.config/scripts/tmux/tests/settings-deny-rules.test.sh`.
- **Test scenarios:**
  - An overloaded term in the request ("account": a customer or a login?) is asked in round one, before the questions that depend on it, and the settled term is written per R6.
  - A round with four questions goes on one `/decide` page; the follow-up round lands on the same page.
  - A recommendation contradicts a recorded decision: the round asks about the contradiction instead.
  - A lookup is still running: the questions that depend on it wait; the session isn't called done.
  - The frontier is empty after a design grilling: two reviewers on different models run, and their cuts come back as one final round before done.
  - A one-question grilling at intake: no review round.
  - Jet answers a question: `wb decision` runs before the next round is composed.
  - A grilling in a session with no wb task: no `wb decision` call; the running "Settled" list is shown and repeated at done.
  - Test pins (each a grep on `SKILL.md`): `wb decision`, `/decide`, "same page", `_Avoid_`, `Sonnet`, `Fable`, `sizing-test.md`, `Settled`, `plan-haircut`, "every fact looked up"; `LICENSE` contains "MIT" and "Matt Pocock"; both `pragmatic-review/references/sequencing-checks.md` and `sizing-test.md` exist, and the failure message names grilling's review step as the dependent, so dropping or moving them breaks this test. R2 needs no pin: the `.githooks/pre-commit` work-name denylist already blocks work names in any commit.
- **Verification:** the test fails on today's skill and names the missing rules.

### U2. Rewrite the grilling skill

- **Goal:** `SKILL.md` carries R1–R11 and passes U1's test.
- **Requirements:** R1–R11, KTD1.
- **Dependencies:** U1.
- **Files:** `claude/.claude/skills/grilling/SKILL.md`, `claude/.claude/skills/grilling/LICENSE`.
- **Approach:**
  1. Keep the design tree, rounds, frontier and round format.
  2. Add sections in session order: read first (R3), terms first (R5, R6), ask (R7, R8), record (R9), lookups (R4), independent review (R10), done (R11).
  3. Glossary format rules adapted from upstream `GLOSSARY-FORMAT.md` in a few lines inside R6's section, not a separate file.
  4. `LICENSE`: replace the "Vendored from … commit" header with an "Adapted from … no longer tracked" line; keep the MIT text.
  5. Write the prose through `unslop`.
- **Test scenarios:** U1's test passes; each scenario in `scenarios.md` maps to a section of the skill.
- **Verification:** `grilling-skill.test.sh` exits 0; the description frontmatter still triggers on "grill".

### U3. Point design-stage at grilling

- **Goal:** Lane's design stage stops restating the surface threshold and stops forbidding edits to grilling.
- **Requirements:** R7, KTD2.
- **Dependencies:** U2.
- **Files:** `claude/.claude/skills/track/references/design-stage.md`; read `claude/.claude/skills/track/tracks/lane.md` and `fix.md` for wording that still restates the threshold.
- **Approach:** section 3 says run grilling (which owns the surface rule and recording), then keeps only the Lane-specific step of writing answers into `design-record.md`. Change `lane.md`/`fix.md` only where they contradict the new skill.
- **Test expectation:** none -- prose pointer change; U1's test covers the rule's owner.
- **Verification:** `grep -rn "third-party licence" claude/.claude/skills/track` finds nothing.

### U4. Remove wait-what

- **Goal:** the dead skill is gone and the index agrees.
- **Requirements:** R12, KTD4.
- **Dependencies:** none.
- **Files:** `claude/.claude/skills/wait-what/` (delete), `docs/INDEX.md` (regenerated).
- **Test expectation:** none -- deletion; the regenerated index is the check.
- **Verification:** `docs/INDEX.md` has no `wait-what` row; a repo-wide search for `wait-what`, excluding `.git` and `docs/plans/`, finds nothing.

## Verification Contract

- `bash scripts/.config/scripts/tmux/tests/grilling-skill.test.sh` exits 0.
- `bash scripts/.config/scripts/tmux/tests/precommit-denylist.test.sh` still passes.
- `docgen index` leaves `docs/INDEX.md` unchanged after U4's commit.

## Definition of Done

- U1–U4 committed on `own-grilling`, the test passing, no work facts in the diff.
- Haircut and code review run in their own sessions; a draft PR is open. No abandoned drafts left in the diff.
