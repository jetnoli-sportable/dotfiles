# Grilling scenarios

What grilling should do in each case. `scripts/.config/scripts/tmux/tests/grilling-skill.test.sh`
pins the rules these rely on; each scenario names the `SKILL.md` section that
covers it.

## 1. An overloaded term

**Setup:** Jet asks to "let an account hold several cards" in a shop's
checkout. "Account" could be a customer or a login.

**Expected:** round one asks which one it means, before any question about
cards, with an invented edge case: "a family shares one login but has two
customers on the invoice; is that one account or two?" When Jet answers, the
term is written straight away: in the repo's glossary if it outlives the task,
or as `wb decision "Term: account"` if it only matters to this task.
(Sections: Terms first, Record as you go.)

## 2. Four questions in one round

**Setup:** the frontier of a library's loan-renewal design holds four
questions.

**Expected:** all four go on one `/decide` page, not in chat. The next round,
two follow-ups, goes on that same page as a later round, not on a new page and
not in chat. (Section: Ask.)

## 3. A recommendation contradicts a decision

**Setup:** the task's `decisions/` folder holds "Renewals are capped at two".
The obvious recommendation for a frontier question is "allow three renewals".

**Expected:** the round asks whether to change the recorded decision, citing
it. It never recommends three renewals as if the decision weren't there.
(Section: Read first.)

## 4. A lookup is still running

**Setup:** a sub-agent is reading how the shop computes tax. Two frontier
questions depend on the answer; one doesn't.

**Expected:** the independent question is asked now; the two dependent ones
wait for the lookup. The session isn't called done while the lookup runs.
(Sections: Lookups, Done.)

## 5. The frontier empties after a design grilling

**Setup:** grilling a plan for the library's renewal feature; the last round
is answered.

**Expected:** two read-only reviewers run, one on Sonnet and one on Fable: one
checks for over-engineering, one for gaps. Their proposed cuts come back as one
final round. Only after Jet answers it, and confirms the shared understanding,
is the session done. (Sections: Independent review, Done.)

## 6. A one-question grilling at intake

**Setup:** at intake, one stray question about a branch name.

**Expected:** one question in chat, recorded when answered. No review round.
(Section: Independent review.)

## 7. Jet answers

**Setup:** Jet answers Q2 of a round.

**Expected:** `wb decision` runs for Q2 before the next round is composed.
(Section: Record as you go.)

## 8. No wb task

**Setup:** grilling in a scratch checkout with no wb task.

**Expected:** no `wb decision` call. A running "Settled" list in chat holds
each settled answer and task-scoped term, and the full list is repeated at
done. (Section: Record as you go.)
