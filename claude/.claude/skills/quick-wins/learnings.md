# quick-wins learnings

Staging, at most 10 entries: one per call this skill got wrong, or per step that
misled a run. Read at the top of every run (SKILL.md step 1), written at the end
of a run that acted (step 7). `/weekly-review` moves each one to its home,
usually a `thresholds.md` knob or a clause in SKILL.md's classifier, and removes
it here. Format: `- YYYY-MM-DD — observation — source`. New entries go at the
bottom.

- 2026-08-24 — `dotfiles--fix-wb-new-planned-depends-on-body` classified
  QUICK-WIN (medium conf): fix direction fully specified, single file (wb.sh),
  but touches a 5600-line script + needs a test, so not a one-liner → surface
  for a pick, don't auto-lane. Notable: it fixes the very verb this skill uses
  to create tasks.
- 2026-08-24 — Correctly declined as NEEDS-A-PLAN despite small-looking titles:
  a work-repo rendering bug (an open "why is this nil?" investigation gates
  one-line-vs-plumbing), `fix-check-docs-hook-missing-dirs`
  (delete-vs-fix decision first), `claude-working-stale-on-crash` (unconfirmed
  assumption + touches global settings.json). The "answer this before fixing"
  section is a reliable NEEDS-A-PLAN signal.
- 2026-10-17 — All 7 picks shipped as PRs (#74-#80) with no design surprise. That confirms "well-defined medium effort" (written fix direction + named test) as a valid QUICK-WIN band for agent execution, even though none were auto-lane eligible. — batch run
- 2026-10-17 — Calibration miss, though the agent caught it: I pre-settled the lint-sections fence fork as "toggle only on a whole trimmed-line ``` match". The implementer correctly refused, because a ```bash opener would never open a fence and every real block would invert. An "A or B" fork pre-settled by the orchestrator without reading the code is still an open choice. Let the implementer settle it against the code and record it as a Decision. — fix-wb-lint-sections-hardening (#79)
- 2026-10-17 — Two status-review traps:
  (a) `wb done`/`wb status` hygiene: two planned tasks had already shipped (wb-save-resume-next-action, #43) or were fixed in an open PR (fix-wb-new-agent-stale-base, #73). ALREADY-DONE also covers tasks that are planned-but-shipped, so check `git log --grep` per planned task.
  (b) `wb status <task> review` is refused once `wb new` has created a live session for the task. The orchestrator must flip each task with `wb down <session> --keep-session`, which sets review when the PR is open, doesn't kill the session, and is non-destructive. Don't brief subagents to run `wb status`. — batch run
- 2026-10-17 — Parallelism hazard was smaller than feared: two PRs both editing wb.sh, in different functions, plus four PRs carrying docgen-regenerated INDEX/HUB/try-it drift, merged cleanly (`git merge-tree` dry run). Check with merge-tree before serializing on "same file" alone; serialize only on same-function or adjacent hunks. — batch run
- 2026-10-17 — Wave 2 (perf, docgen kind, reconcile, stacked #82) also shipped without surprises. Reviews: `/ce-code-review mode:agent` in Sonnet subagents kept orchestrator context small. Most runs self-selected the lite path; force `depth:full` for shared-helper or perf refactors, where it earned its keep on #84. A reviewer's suggested fix shape is a hypothesis, not a settled pattern: on #84 the proposed `read || [ -n ]` fix still diverged on ~1.4% of fuzz inputs, and the implementer's differential fuzz against the old implementation caught it. Brief fix agents to verify the suggestion and fall back to the alternative. — batch run wave 2
