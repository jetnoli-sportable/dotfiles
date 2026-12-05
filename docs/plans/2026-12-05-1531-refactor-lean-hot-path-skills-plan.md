---
title: Lean Hot-Path Skills - Plan
type: refactor
date: 2026-12-05
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Lean Hot-Path Skills - Plan

## Goal Capsule

- **Objective:** A session that a wb-continue restart starts has most of its context window free for the work it was restarted to do, and the six skills on that path cost less to load without behaving differently.
- **Means:** Move the restart pick-up into its own small skill (KTD1), then trim prose from the six skills under a rule-inventory check (KTD5), delivered as two stacked PRs (KTD2).
- **Authority:** The three decisions of 2026-12-05 in the task dossier (`dotfiles--skills-hot-path-trim`) outrank this plan. This plan outranks the byte targets, which are estimates.
- **Stop conditions:** Stop and ask Jet if a trim cannot keep a behaviour rule without restoring most of the cut text, if a test outside the wb-continue suites fails because of a skill's wording, or if evidence shows KTD1 or KTD3 cannot work.
- **Execution profile:** Shell and Markdown only. PR 1 is test-first on the two script changes. PR 2 is prose editing guarded by a before/after inventory.
- **Who finishes:** The building session opens both PRs as drafts and reports them to the `dotfiles--coordinator` session. The coordinator vets, merges and re-stows. Merge is Jet's.

---

## Product Contract

### Summary

A new typed-only skill, `wb-continue-pickup`, holds the restart pick-up that is now step 0 of `/wb-resume`, and the restart prompt points at it. A second PR trims `wb-resume`, `handoff`, `close-out`, `wb-save`, `wb-continue` and `track`, moving design reasons to `docs/guides/` and rarely needed detail to `references/` files.

### Problem Frame

After a wb-continue restart, the coordinator session sat at about 21% of its context before doing much work. The restart's own output is small, about 1k tokens. The cost is the skill text: the restart types `/wb-resume --continue <id>`, which loads all 23,126 bytes of `wb-resume/SKILL.md` to run a step that is 3,261 bytes. The other skills a restart-driven session loads next carry the same kind of weight: reasons a past design was chosen, scenario lists that restate the steps, and script messages quoted word for word.

### Key Decisions

- **Pick-up as its own skill.** A restart loads only what it runs. Governs R1, R2.
- **Old restarts keep working through the change.** The merge and the re-stow happen at different moments. Governs R3, R4.
- **No behaviour rule is lost in the trim.** Byte counts are a result, not the pass criterion. Governs R6, R7.

### Requirements

**Restart pick-up**

- R1. A restart-born session picks up its save by loading a skill that holds only the pick-up procedure.
- R2. The pick-up skill is typed-only, so it never appears in the skill listing and the model cannot invoke it unprompted.
- R3. A restart that fires while the pick-up skill is not installed still picks up its save.
- R4. A release is not refused because the restarted session's launch prompt is in the older or the newer form.
- R5. Plain `/wb-resume` behaves as it does today.

**Prose trim**

- R6. Every behaviour rule in the six skills before the trim is present after it, in the skill body or in a reference file the body says when to load.
- R7. Jet's 2 Dec 2026 rulings stay in force: `/close-out` keeps its confirmation asks, and it ends its tmux session by default once wrapped up.
- R8. Design reasons and history worth keeping move to `docs/guides/`; nothing is deleted that a guide does not already cover or receive.

**Measurement**

- R9. Each PR reports the bytes of every touched `SKILL.md` before and after.
- R10. A restart's starting context is reported as tokens from the first-turn usage of a restart-born session's transcript, before the change and, once the new skill is installed, after.

### Success Criteria

- A restart-born session's first-turn context is lower by about 16 KB (about 4k tokens): the 19.9 KB of `wb-resume` text it no longer loads, less the pick-up skill of under 4 KB that loads in its place.
- The six skills total well under their current 102,149 bytes. Estimates: wb-resume about 9 KB plus the retained step 0, handoff about 8, close-out about 14, wb-save about 10, wb-continue about 4.5, track about 3.
- The rule inventory shows zero dropped rules.

### Scope Boundaries

- No `wb.sh` behaviour change beyond the restart prompt and the filter that recognises it.
- No existing skill outside the six is trimmed. `wb-continue-pickup` is the only new skill.
- No change to what `wb continue pickup` prints.
- Considered and not built: a `references/` file under wb-resume for step 0 (the whole SKILL.md still loads first), and having the pick-up script print its own rules (puts instructions beside a saved entry another session wrote).

#### Deferred to Follow-Up Work

- Remove the hook's fallback to the old prompt, step 0 of `wb-resume`, its two `--continue` scenario lines and the `--continue` clause of its description, once the pick-up skill is confirmed stowed. That takes a further 3.3 KB off `wb-resume`.
- Record the after-change restart context (R10) from the first restart that runs with the new skill installed, and report it to the coordinator.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **The pick-up lives in `claude/.claude/skills/wb-continue-pickup/SKILL.md`, invoked as `/wb-continue-pickup <request-id>`.** (session-settled: user-approved — chosen over a `references/` file under wb-resume and over the pick-up script printing the rules: a restart loads about 19.8 KB less, and instructions stay out of script output that carries a previous session's words.) The name matches the command it runs, `wb continue pickup`. Net of the new skill's own text, the saving per restart is about 16 KB. Its frontmatter sets `disable-model-invocation: true`, as `wb-resume` does.
- KTD2. **Two stacked PRs: the split, then the trim.** (session-settled: user-approved — chosen over one PR, one PR per skill, and parallel PRs: a script change should not sit inside a 100 KB prose diff, and both PRs edit `wb-resume`.) PR 1 is the current branch against `development`. PR 2 is a branch cut from PR 1's tip with PR 1's branch as its base.
- KTD3. **The hook types the new prompt only when the skill is installed.** `wb-continue-hook.sh` builds the launch line with `/wb-continue-pickup <id>` when `$HOME/.claude/skills/wb-continue-pickup/SKILL.md` exists, and with `/wb-resume --continue <id>` otherwise. Scripts are per-file symlinks into the main checkout, so the new prompt goes live at merge; the skill directory appears only after stow runs (`install.sh` stows `claude` with `--no-folding`). Without the fallback, a restart in that gap types an unknown slash command and waits out the 120 s pick-up timeout. For the same reason `wb-resume` keeps step 0 in both PRs.
- KTD4. **`_wbc_used_beyond_launch` treats both prompt forms as the launch prompt.** A human prompt is exempt when it contains `/wb-resume` and `--continue <id>`, or the exact command name `/wb-continue-pickup` and the id. The match is on the full name so a typed `/wb-continue <text>` still counts as use. A restart launched before the merge has the old form in its transcript, and one launched after has the new one.
- KTD5. **A rule inventory guards the trim.** Before any prose edit, a subagent lists every behaviour rule in each of the six skills with its source section. After the trim, a second subagent that has not seen the edits checks each row against the trimmed skill and its reference files and marks it kept, moved (with the load trigger that reaches it) or dropped. Some rules live only in scenario lists, for example close-out's "`wb done` is not run again, no `--keep`/`--throwaway` added", so the check reads rows, not sections.
- KTD6. **`references/` holds what a skill needs on some runs only.** The body names each reference file and the condition for reading it. This follows `decide/references`, `verify-plan/references` and `pragmatic-review/references`.
- KTD7. **The pick-up guide text moves into `docs/guides/wb-continue.md`.** The new skill gets no guide page of its own; the wb-continue guide already explains the restart and is where a reader looks.

### Assumptions

- The hook fallback (KTD3) is the saving session's recommended default. Jet approved the direction without choosing between the fallback and deleting step 0 outright. It is cheap to reverse: drop the fallback and step 0 in PR 1 instead of in the follow-up.
- "21% of context" assumes a 200k window; the window size was not confirmed. R10 reports tokens, which does not depend on it.
- A slash command passed as the `claude` launch argument appears in the transcript with `<command-name>` and `<command-args>` tags, as the existing `launch_prompt` fixture in `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh` models. The build checks this against a real restart-born transcript before relying on it.
- The rule inventory may be too long for a PR description. If it exceeds GitHub's body limit, the PR carries per-skill counts and every moved or dropped row, and the full table goes in the task dossier.

### Sizes before the change

| Skill | Bytes | Largest sections |
|---|---|---|
| wb-resume | 23,126 | step 3 (3,742), scenarios (3,368), step 2 (3,324), step 0 (3,261), Notes (1,724), Scope (1,560) |
| handoff | 19,427 | step 4 (4,434), step 6 (4,208), step 3 (2,323), step 5 (1,997) |
| close-out | 26,603 | test scenarios (4,373), step 7 (3,778) plus its two sub-sections (3,556), step 4 (3,238), step 6 (3,123) |
| wb-save | 19,184 | step 4 (4,223), step 5 with five example entries (about 5,000), test scenarios (2,768), Scope (1,798) |
| wb-continue | 7,892 | Who decides what (1,809), test scenarios (1,803) |
| track | 5,917 | record formats under section 4 (about 3,700) |

---

## Implementation Units

### U1. The `wb-continue-pickup` skill

- **Goal:** A skill that holds the pick-up procedure and nothing else.
- **Requirements:** R1, R2; KTD1.
- **Dependencies:** none.
- **Files:** create `claude/.claude/skills/wb-continue-pickup/SKILL.md`.
- **Approach:**
  1. Carry every rule of `wb-resume` step 0 across: run `wb continue pickup <request-id>` once; on a refusal say so in one line and stop, with no fallback search; on a pick-up, the `Picked up the save of` line is the reply's first text before any other tool call; which "Command source" line counts and what each source means; the track block's permissions and stop conditions apply to the whole session; an unreadable track definition gives no permissions.
  2. The request id is the skill's argument. The refusal line still tells Jet that typing `/wb-resume` reads the task file as usual.
  3. Write the description as a when-to-use line naming the restart, in the form the other skills use.
- **Patterns to follow:** frontmatter of `claude/.claude/skills/wb-resume/SKILL.md`.
- **Test scenarios:** Test expectation: none -- prose only; U2's suites exercise the prompt that loads it.
- **Verification:** The file is under 4 KB, its frontmatter has `disable-model-invocation: true`, and each rule of step 0 can be pointed to in it.

### U2. Repoint the restart prompt, with the fallback and the both-forms filter

- **Goal:** The hook launches the new skill when it is installed, and a release recognises either launch prompt.
- **Requirements:** R1, R3, R4; KTD3, KTD4.
- **Dependencies:** U1.
- **Files:** modify `scripts/.config/scripts/tmux/wb-continue-hook.sh` (the launch line in step 8 of the restart), `scripts/.config/scripts/tmux/wb-continue.sh` (`_wbc_used_beyond_launch` and its comment), `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, `scripts/.config/scripts/tmux/tests/wb-continue-launch.test.sh`.
- **Approach:**
  1. Both test files stub `claude` and strip the `/wb-resume --continue ` prefix to get the request id; make the stub take the id from either form.
  2. The test fixtures set `HOME` to a scratch directory, so a test installs the skill by creating the file under that `HOME`. Make the installed case the default and keep one case without it.
  3. `launch_prompt` in the hook test gains a form argument so the A1 release cases run against both.
- **Execution note:** Write the failing assertions for both prompt forms first; the hook suite runs real tmux on a private socket and is slow, so run the two wb-continue suites, not the whole directory, while iterating.
- **Patterns to follow:** the existing A1 cases and `fresh_transcript` helper in `wb-continue-hook.test.sh`.
- **Test scenarios:**
  - Skill file present under the test `HOME`: the typed line and the stub's argv end with `/wb-continue-pickup <id>` as one quoted argument, after the model, effort and permission-mode flags.
  - Skill file absent: the typed line and argv end with `/wb-resume --continue <id>`, as today.
  - Either form reaching the stub: `wb continue pickup` runs with the bare request id and removes the request.
  - Transcript holding only the new-form launch prompt: the release goes ahead.
  - Transcript holding only the old-form launch prompt: the release goes ahead.
  - New-form launch prompt followed by a human prompt, and by a queued human prompt: refused with "the restarted session was used; save again there".
  - A human-typed `/wb-continue <text containing the id>` after the launch prompt: refused, because only the full pick-up command name is exempt.
  - Unreadable transcript: still refused.
  - Launch test: the new-form prompt reaches `claude` as one argument through the zsh wrapper.
- **Verification:** `wb-continue-hook.test.sh`, `wb-continue-launch.test.sh`, `wb-continue.test.sh` and `wb-continue-hook-plugin.test.sh` pass.

### U3. Docs and pointers for the split

- **Goal:** Every place that names the restart prompt says what is now true.
- **Requirements:** R5, R8; KTD7.
- **Dependencies:** U1, U2.
- **Files:** modify `docs/glossary.md` (Restart-born session), `docs/guides/wb-continue.md` (overview, the pieces table, next steps), `docs/guides/wb-resume.md` (the `--continue` section), `claude/.claude/skills/wb-continue/SKILL.md` (the sentence naming `/wb-resume --continue`), `claude/.claude/skills/wb-resume/SKILL.md` (a line on step 0 saying it serves restarts from before the pick-up skill was installed), `docs/INDEX.md` (regenerated).
- **Approach:** The wb-continue guide gains a short section on the pick-up skill and the fallback. The wb-resume guide's section shrinks to a pointer. `docs/INDEX.md` is generated by `docgen.sh index`; regenerate it, do not hand-edit. Leave `docs/plans/2026-11-15-1125-feat-wb-continue-plan.md` as the record it is.
- **Test scenarios:** Test expectation: none -- documentation.
- **Verification:** A search for `wb-resume --continue` finds only the fallback in the hook, the old-form cases in the tests, `wb-resume`'s own step 0 and the docs that describe the fallback.

### U4. Rule inventory before the trim

- **Goal:** A table of every behaviour rule in the six skills as they stand at PR 1's tip.
- **Requirements:** R6; KTD5.
- **Dependencies:** U1 to U3 (PR 1 complete; this starts PR 2's branch).
- **Files:** none in the repo. The table is written to the task dossier.
- **Approach:** One subagent per skill, or one for all six, reads the full `SKILL.md` and lists each rule as: skill, source section, the rule in one sentence, and whether it appears in more than one place. A rule is anything that changes what the agent does, says, refuses or asks. Reasons, history and examples are not rules; an example that fixes an output format is. Choose the subagent's model for a careful reading job instead of inheriting.
- **Test scenarios:** Test expectation: none -- an inventory, checked by U8.
- **Verification:** Spot-check ten rows across the six skills against the source text, including one from each scenario list.

### U5. Trim `wb-resume` and `handoff`

- **Goal:** The two largest loads on the restart path say only what the agent needs in order to act.
- **Requirements:** R5, R6, R8.
- **Dependencies:** U4.
- **Files:** modify `claude/.claude/skills/wb-resume/SKILL.md`, `claude/.claude/skills/handoff/SKILL.md`, `docs/guides/wb-resume.md`, `docs/handoff-guide.md`.
- **Approach:**
  1. `wb-resume`: move the naming-collision essay and the Notes section to the guide, keeping the one rule that the skill never shells out to `wb resume`. Fold "Behavior for each required scenario" into the steps: a scenario that restates a step is cut, and one that holds a rule found nowhere else moves into its step. Tighten steps 2 and 3 around the two entry shapes and the gap check. Step 0 stays (KTD3).
  2. `handoff`: move the argument for why `wb new --planned` is safe to `docs/handoff-guide.md`. In step 6, keep a `handoff.sh` message only where the agent must act differently on it; the script prints the rest. Tighten step 4 to the rules for choosing and writing `first_action`.
  3. `wb-append.test.sh` (its W14 scenario) reads `handoff/SKILL.md`: the file must still mention `wb append` or `wb new --planned`, and must state the rule against using the Edit or Write tool on a task file with "never" and "Edit/Write tool" in one sentence, within 200 characters.
- **Test scenarios:** Test expectation: none -- prose; U8 checks the rules.
- **Verification:** `wb-append.test.sh` passes; each file's byte count is recorded; the guide holds every moved reason.

### U6. Trim `close-out` and `wb-save`

- **Goal:** The two closing skills lose their restated scenarios and inline examples.
- **Requirements:** R6, R7, R8.
- **Dependencies:** U4.
- **Files:** modify `claude/.claude/skills/close-out/SKILL.md`, `claude/.claude/skills/wb-save/SKILL.md`, `docs/guides/wb-save.md`; create `claude/.claude/skills/wb-save/references/entry-examples.md`.
- **Approach:**
  1. `close-out`: fold "Test scenarios this skill's behavior must cover" into the steps under the same rule as U5. Keep the confirmation asks and the default of ending the tmux session (R7). Cut the opening history of what the skill replaces. Tighten steps 4, 6 and 7.
  2. `wb-save`: keep one example entry in step 5 and move the other four to `references/entry-examples.md`, read when the entry has a shape the kept example does not show. Fold the test scenarios into the steps. Move Scope's design reasons to the guide.
  3. `close-out` must still not contain the two retired terms that `parked-items-retirement.test.sh` checks for.
  4. `wb-append.test.sh` reads `wb-save/SKILL.md` under the same three checks U5 lists for `handoff`.
- **Test scenarios:** Test expectation: none -- prose; U8 checks the rules.
- **Verification:** `wb-append.test.sh` and `parked-items-retirement.test.sh` pass; byte counts recorded.

### U7. Trim `wb-continue` and `track`

- **Goal:** The two small skills keep their rules and shed their duplicates.
- **Requirements:** R6, R8.
- **Dependencies:** U4.
- **Files:** modify `claude/.claude/skills/wb-continue/SKILL.md`, `claude/.claude/skills/track/SKILL.md`, `docs/guides/wb-continue.md`, `docs/guides/tracks.md`; create `claude/.claude/skills/track/references/records.md`.
- **Approach:**
  1. `wb-continue`: fold "Test scenarios" into the steps and Rules. Reduce "Who decides what" to the rules it states; the reasons go to the guide.
  2. `track`: move the record formats (`## Built`, `## Findings`, `## Merge order`, Defaults, Follow-ups, `summary/prs.json`) to `references/records.md`. The body lists each record with the moment it is written and tells the agent to read the reference before writing one. Keep the skill's description, which names those records, so a session looking for a format still finds the skill.
- **Test scenarios:** Test expectation: none -- prose; U8 checks the rules.
- **Verification:** `wb-track.test.sh` and `lanes-check.test.sh` pass (they read `track/tracks/`, which this unit does not touch); byte counts recorded.

### U8. Inventory check and byte table

- **Goal:** Proof that the trim lost nothing, and the numbers for the PR.
- **Requirements:** R6, R9; KTD5.
- **Dependencies:** U5, U6, U7.
- **Files:** none in the repo beyond fixes the check forces in the files of U5 to U7.
- **Approach:** A subagent that did not make the edits takes U4's table and the trimmed files and marks each row kept, moved or dropped, quoting where it found the rule. Every dropped row is either restored or shown to Jet as a rule that was not behavioural. A moved row passes only if the body states when to read the reference. Then record bytes per `SKILL.md` at `development`, at PR 1's tip and at PR 2's tip.
- **Test scenarios:** Test expectation: none -- a review step.
- **Verification:** Zero dropped rows remain; the byte table and the inventory result are in PR 2's description.

---

## Verification Contract

| Check | Applies to | Command or evidence |
|---|---|---|
| Restart suites | PR 1 | `bash scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, `wb-continue-launch.test.sh`, `wb-continue.test.sh`, `wb-continue-hook-plugin.test.sh` in the same directory |
| Stow layout | PR 1 | `bash scripts/.config/scripts/tmux/tests/stow-check.test.sh` |
| Skill-text tests | PR 2 | `wb-append.test.sh`, `parked-items-retirement.test.sh`, `wb-track.test.sh`, `lanes-check.test.sh` in the same directory |
| Byte counts | both | `wc -c` on each touched `SKILL.md` at `development`, PR 1's tip and PR 2's tip |
| Restart context baseline | PR 1 | First-turn usage (input plus cache-read plus cache-creation tokens) of a restart-born session's transcript from before the change |
| Rule inventory | PR 2 | U8's table: every row kept or moved, none dropped |
| Docs index | PR 1 | `docs/INDEX.md` regenerated by `docgen.sh index` and lists the new skill |
| Pre-commit | both | The repo's `.githooks/pre-commit` runs its mapped tests on commit |

Run the test files one at a time; several start real tmux servers.

## Definition of Done

- PR 1: U1 to U3 built, the four restart suites pass, the description carries the byte table and the restart-context baseline, and it is open as a draft against `development`.
- PR 2: U4 to U8 built, the skill-text tests pass, the description carries the byte table and the inventory result, and it is open as a draft against PR 1's branch.
- Both PR descriptions are written through `/unslop`, and both PRs are reported to `dotfiles--coordinator` with the two deferred follow-ups named.
- No abandoned drafts, scratch tables or unused reference files are left in either diff.
- Prose in the skills, guides and references is written through `/unslop`.
