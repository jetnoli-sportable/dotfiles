# quick-wins — learnings ratchet

Append-only. One dated line per calibration observation. Read at the top of
every run (SKILL.md step 1), written at the end of any run that acted (step 7).
This is how the skill's sense of "actually quick" improves with use: each run
that acts leaves behind whether its prediction held.

Format: `YYYY-MM-DD — observation — source`. When a mis-classification *shape*
recurs, graduate it from a line here into a `thresholds.md` knob or a clause in
SKILL.md's classifier, and note that you did.

---

## 2026-08-24 (seed — the originating calibration)

These six state-management defects from a work repo are the classifier's
honesty check (SKILL.md, "Honesty check"). They are the reference
calibration; do not let a future run drift off them without a deliberate
reason.

- 2026-08-24 — An update function missing the early-return its sibling create
  function has is the archetypal QUICK-WIN: one line, and the sibling had
  already settled the shape, so there was no open "how". Shape-already-settled is the strongest quick signal.
  — originating /ce-simplify-code pass
- 2026-08-24 — One item was small *and* wrong to do here: it belonged to
  another PR's ticket, so acting would have silently closed someone else's ticket.
  "Small" never overrides ownership — ownership is a first-class axis, not a tie-
  breaker. — originating session
- 2026-08-24 — Four defects that look tractable were NEEDS-A-PLAN because each hid
  a decision, not a diff: a nil-interface bug (the fix *is* a design choice),
  lock granularity on a hot path (concurrency), a double-persist semantic
  question, and a shelved delete-or-wire call. Failure signal: if a run ever
  calls the nil-interface bug or the hot-path lock "quick," the classifier has
  drifted. — originating session
- 2026-08-24 — General shape: "small diff" and "quick win" are not the same
  predicate. The disqualifier that catches the most false positives is *an open
  implementation choice* — if you'd have to pick between two reasonable
  approaches, it needs a plan no matter how few lines it is. — design of this skill

## 2026-08-24 (first run against the live store — ~80 planned tasks + 50 ledger items)

- 2026-08-24 — CROSS-REPO ACTION BOUNDARY: a quick-win is classified
  repo-agnostically, but nearly all genuine quick-wins in the store were in
  work repos while the run happened from a `dotfiles` session.
  You cannot edit another repo from the wrong worktree. Only current-repo items
  are "do now here"; cross-repo picks route via `/handoff`. Folded into SKILL.md
  step 6 + the auto-lane gate the same day. — first run
- 2026-08-24 — Top genuine quick-win found: a work-repo test task (already
  tagged quick-win) — two one-line test assertions in named files,
  fixtures already supply the value, no depends_on, ownership none. High
  confidence; not auto-laned only because it is cross-repo from a dotfiles session.
- 2026-08-24 — `dotfiles--fix-wb-new-planned-depends-on-body` classified
  QUICK-WIN (medium conf): fix direction fully specified, single file (wb.sh),
  but touches a 5600-line script + needs a test, so not a one-liner → surface
  for a pick, don't auto-lane. Notable: it fixes the very verb this skill uses
  to create tasks.
- 2026-08-24 — A work-repo input-guard task is the archetype of "small but
  confirm-first": the fix is 3 lines OR a comment
  depending on a bounded reachability check. QUICK-WIN medium conf — a bounded
  factual confirm is not the same as an open implementation choice, so it stays
  a quick-win, but the confirm keeps it out of the auto-lane.
- 2026-08-24 — Correctly declined as NEEDS-A-PLAN despite small-looking titles:
  a work-repo rendering bug (an open "why is this nil?" investigation gates
  one-line-vs-plumbing), `fix-check-docs-hook-missing-dirs`
  (delete-vs-fix decision first), `claude-working-stale-on-crash` (unconfirmed
  assumption + touches global settings.json). The "answer this before fixing"
  section is a reliable NEEDS-A-PLAN signal.
- 2026-08-24 — Ledger↔task-store dedup is real and necessary: several open
  ledger items are already promoted to planned tasks (two work-repo security
  fixes each had both a ledger line and a planned task).
  Step-3 reconciliation must run before classifying or the shortlist double-counts.
- 2026-08-24 — Honesty check PASSED: applied to the six state-management
  defects the classifier yields 1 QUICK-WIN (the missing early-return), 1
  OWNED-ELSEWHERE (another PR's ticket), 4 NEEDS-A-PLAN (nil-interface bug,
  hot-path lock, double-persist, delete-or-wire). It did NOT call the
  nil-interface bug or the lock quick. — calibration

## 2026-10-17 (dotfiles-scoped batch run — 51 planned + 38 files' Follow-ups → 7 PRs)

- 2026-10-17 — Sizing worked: the classifiers fanned out to four parallel Sonnet agents (two over planned tasks, two over Follow-ups). The result was 9 QUICK-WIN, 3 OWNED-ELSEWHERE, about 40 ALREADY-DONE (nearly all Follow-ups bullets) and about 45 NEEDS-A-PLAN. Follow-ups blocks are mostly a journal: over 80% of bullets were done, promoted, or status notes. Run step-3 reconcile hard there. — batch run
- 2026-10-17 — All 7 picks shipped as PRs (#74-#80) with no design surprise. That confirms "well-defined medium effort" (written fix direction + named test) as a valid QUICK-WIN band for agent execution, even though none were auto-lane eligible. — batch run
- 2026-10-17 — Calibration miss, though the agent caught it: I pre-settled the lint-sections fence fork as "toggle only on a whole trimmed-line ``` match". The implementer correctly refused, because a ```bash opener would never open a fence and every real block would invert. An "A or B" fork pre-settled by the orchestrator without reading the code is still an open choice. Let the implementer settle it against the code and record it as a Decision. — fix-wb-lint-sections-hardening (#79)
- 2026-10-17 — Two status-review traps:
  (a) `wb done`/`wb status` hygiene: two planned tasks had already shipped (wb-save-resume-next-action, #43) or were fixed in an open PR (fix-wb-new-agent-stale-base, #73). ALREADY-DONE also covers tasks that are planned-but-shipped, so check `git log --grep` per planned task.
  (b) `wb status <task> review` is refused once `wb new` has created a live session for the task. The orchestrator must flip each task with `wb down <session> --keep-session`, which sets review when the PR is open, doesn't kill the session, and is non-destructive. Don't brief subagents to run `wb status`. — batch run
- 2026-10-17 — Parallelism hazard was smaller than feared: two PRs both editing wb.sh, in different functions, plus four PRs carrying docgen-regenerated INDEX/HUB/try-it drift, merged cleanly (`git merge-tree` dry run). Check with merge-tree before serializing on "same file" alone; serialize only on same-function or adjacent hunks. — batch run
- 2026-10-17 — Wave 2 (perf, docgen kind, reconcile, stacked #82) also shipped without surprises. Reviews: `/ce-code-review mode:agent` in Sonnet subagents kept orchestrator context small. Most runs self-selected the lite path; force `depth:full` for shared-helper or perf refactors, where it earned its keep on #84. A reviewer's suggested fix shape is a hypothesis, not a settled pattern: on #84 the proposed `read || [ -n ]` fix still diverged on ~1.4% of fuzz inputs, and the implementer's differential fuzz against the old implementation caught it. Brief fix agents to verify the suggestion and fall back to the alternative. — batch run wave 2
