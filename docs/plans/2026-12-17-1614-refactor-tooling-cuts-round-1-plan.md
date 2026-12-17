---
title: Tooling cuts round 1 - Plan
type: refactor
date: 2026-12-17
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Tooling cuts round 1 - Plan

**Target repos:** this repo (dotfiles) for PRs 1, 2, 3 and 5; `wb-store` (`~/code/wb-store`) for PR 4, with paths in U15 relative to that repo; the tasks store (`~/code/tasks`) for U11's one-line AGENTS.md edit, committed in that repo and in none of the five PRs.

---

## Goal Capsule

- **Objective:** Jet's personal Claude Code setup has fewer skills, hooks, binds and docs to keep up, with every tool he still uses working as before.
- **Means:** five stacked PRs that apply the "Do" verdicts of the coordinator decision "Tooling cuts (round 1)" and its follow-on decisions (KTD1).
- **Authority:** the task's recorded decisions (task file `dotfiles--tooling-cuts`, Decisions) and the agreed scope (`dossiers/dotfiles--tooling-cuts/scope.md` in the tasks store) win over this plan. This plan wins over the research dossiers.
- **Execution profile:** Fix track. One build session builds U1 to U15 in stack order; haircut and code review then run once across the stack; draft-pr opens five drafts.
- **Stop conditions:** a design choice no decision or KTD covers; the same check failing twice after a fix; anything needing a cloud command; key code-review findings.
- **Who finishes:** the Fix track opens five draft PRs. Jet merges, then runs the post-merge runbook (Documentation / Operational Notes).

---

## Product Contract

### Summary

Cut, merge or shrink the tooling the 2026-12-17 audit found unused, as Jet decided item by item. Hooks merge into one plugin, four skills are cut or merged and two shrink, two `wb` verbs change, the docgen pipeline and its outputs go, and the review page loses its Last turn view.

### Problem Frame

Each skill, hook and generated page costs context on every run and edits on every change. The audit measured use and Jet ruled on 25 items. Two later lanes (permission fixes and lane-core) edit the same hooks and settings, so the cuts go first to leave them less to touch.

### Requirements

**Hooks (PR 1)**
- R1. The five hooks-only plugins (context-nudge-hook, pane-status, reply-log, wb-continue-hook, wb-review-hook) become one plugin that registers every hook they keep.
- R2. The guards and tool hooks in `claude/.claude/settings.recommended.json` stay where they are, and `wb install-hooks` is unchanged.
- R3. The review queue keeps Send through the typed `deliver` route and SessionStart, and drops its Stop, UserPromptSubmit, StopFailure and Interrupt hooks.
- R4. The turn snapshot hook is gone.
- R5. The reply viewer (prefix+v) and the reply format hook are gone; the reply log writer stays for the session card and the reader lens.

**Skills (PR 2)**
- R6. /review-guide and /validate-review-comments are gone; pragmatic-review and verify-plan keep working.
- R7. /compare-page is part of /decide as a page shape that keeps compare-page's layout.
- R8. /wb-save is part of /wb-continue as a save-and-stay mode.
- R9. /diagram shrinks to a short note, with its render check unchanged.
- R10. /wb-decide loses its Test scenarios block and step 7.

**wb (PR 3)**
- R11. `wb pause` becomes `wb down --pause`.
- R12. The store-specialist agent is gone, with its three conditions met: its AGENTS.md line goes, `wb set … jira` refuses to overwrite a different value, and `wb append` warns on an unknown heading.

**Docs (PR 5)**
- R13. The docgen pipeline and its outputs are gone from this repo (INDEX, help picker on prefix+?, templates, config, where-we-are.md), and nothing still points at them.
- R14. Live docs link to `.md` files instead of rendered `.html` copies.
- R15. notes.sh with alias N, tmux/instructions.md, the prefix+m bind and stale README lines are gone.

**Review page (PR 4)**
- R16. The review page has no Last turn view; keys 1 to 4 work as before.

### Key Decisions

- **Guards stay in settings.** Governs R2. (session-settled: user-directed — chosen over moving them into the merged plugin: they would fire twice until the live settings were hand-edited, and an off flag would reach risky-command-guard; the coordinator confirmed.)
- **Reply log: keep the writer, drop the viewer.** Governs R5. The session card and the reader lens read the log.
- **Compare-page merge only; the decide rework is a follow-up.** Governs R7. (session-settled: user-directed — chosen over doing loop rounds, a wording audit and a generator review here: that is a redesign, not a cut.)
- **docgen repo and docs/roadmap.md stay.** Governs R13. A ce-pov found both cost nothing once this repo stops calling docgen, and ten live docs link to roadmap.md.
- **Test-suite shrinks leave this task.** (session-settled: user-directed — chosen over shrinking wb-continue-hook.test.sh and wb-picker-grouping.test.sh here: no target size, and PR 1 changes what one of them covers.) A follow-up runs /haircut on both after PR 1 merges.

### Scope Boundaries

- Not doing: anything Jet marked Keep (artifact-summary, quick-wins, wait-what, receipts and session-report, session.sh, unused CE skills); pragmatic-review; cuts.md items not on the decision page (haircut scenarios, claude-sessions modes, terraform deny duplicates, verify-plan page); anything in the permission-fixes task.
- Considered and not built: a fallback for old `?view=turn` review URLs. The page answers 400 at once, Jet sees it and clicks Full, and no saved draft uses the turn view (0 found under `~/.local/state/wb/review`).
- Considered and not built: a new env-var kill switch per hook. Each kept hook already has a `disable-<name>` state file or none today; the merge keeps that as it is (KTD3).

#### Deferred to Follow-Up Work

- /haircut on wb-continue-hook.test.sh and wb-picker-grouping.test.sh, after PR 1 merges.
- The /decide rework: loop rounds, wording audit, generator review, and possibly porting compare-page's renderer into decide's page.
- More track types (Jet's note); the coordinator carries it into lane-core's design round.

### Outstanding Questions

- Q1 (blocks U4 only). The "N unseen" count on the status bar and in the picker is cleared only by the reply viewer, so it sticks once the viewer goes. Recommended: cut the unseen feature with the viewer. The other choice is to clear it on the pane's next prompt.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Five PRs, stacked.** PR 1 (U1 to U4) on `development`; PR 2 (U5 to U9) on PR 1; PR 3 (U10, U11) on PR 2; PR 5 (U12 to U14) on PR 2; PR 4 (U15) in wb-store on its `main`. (session-settled: user-directed — chosen over one PR: the hooks.json edits must share a PR, and splitting the rest keeps each review readable.)
- KTD2. **The merged plugin is `claude/.claude/skills/session-hooks/`, with one `SESSION_HOOKS_BIN` override.** It replaces the five `*_BIN` variables. It keeps the skills-dir plugin shape: `.claude-plugin/plugin.json` with name, description and author only, `hooks/hooks.json`, no SKILL.md. Two of the five hooks are not wb-specific, so the name avoids the wb- prefix.
- KTD3. **No new kill-switch mechanism.** Hooks keep their existing `disable-<name>` files (`disable-review`, `disable-continue`, `reader-lens/off`, reply log `.disabled`). The cuts list's "env flag per hook" line was a guess at what the merge loses, not a decision.
- KTD4. **compare-page's generator moves into decide with its behaviour and output unchanged; only its path constants change.** `compare-page.py`, its template, fixture and test move under `claude/.claude/skills/decide/`. decide's SKILL.md gains a "compare" page shape that runs the generator and links its output from a decide item. The other routes were emitting diagrams as svg blocks, which loses the layout Jet likes, or porting 584 lines of routing to JS, which is the deferred decide rework. (session-settled: user-directed — Jet's answer "merge only, keeping compare-page's layout".)
- KTD5. **A shared skills lib at `claude/.claude/skills/_lib/`.** It holds `mdpage.py` with its page template and `pagekit.py`. Callers find it via `Path(__file__).resolve().parents[2] / "_lib"`, the realpath pattern pragmatic-review already uses. compare-page's `kit.js`, `kit.css` and `page-kit.test.sh` have no consumer and are deleted.
- KTD6. **Save-and-stay is `/wb-continue stay`; a bare `/wb-continue` keeps its current meaning.** The context nudge and the track tell the model to run a bare `/wb-continue` to hand off to a fresh session, so that meaning cannot change. wb-save's Scope section, steps 1 to 5 and its entry examples move to `wb-continue/references/save-steps.md` and `references/entry-examples.md`. The entry heading keeps the `— wb-save` token that `wb-continue.sh` and wb-resume match. (session-settled: user-directed — keep the token, chosen over renaming it.)
- KTD7. **`wb down --pause` keeps the "wb pause" stamp.** The handoff entry source stays `wb pause` and its text `Session paused via \`wb pause\`.`, so wb-resume, the wb-store fixtures and the `(auto)` parser need no change. The status flip moves inside cmd_down's lock, which removes cmd_pause's lock-release hand-off. `--no-status-flip` goes, since only cmd_pause used it.
- KTD8. **`wb set … jira` refuses under the lock.** It refuses when the field already holds a different value, using cmd_jira_set's message shape. `--unset` stays as the escape.
- KTD9. **`wb append` warns, then appends.** It warns to stderr and exits 0 when the heading is not one of Now, Plan, Handoffs, Decisions, Follow-ups, Built or Findings and the file has no such heading yet.
- KTD10. **The Last turn view in wb-store goes in full.** That covers `KindTurn`, `LastTurn`, `turnRef`, the key-5 binding and its README text. Keys 1 to 4 keep their numbers.
- KTD11. **docs/wb-guide.md's Last turn lines belong to PR 1.** U3 removes them with the hook. PR 4 touches only wb-store.
- KTD12. **The link rewrite covers live docs only:** `readme.md`, `claude/README.md`, `zsh/.zshrc` and `docs/*.md` and `docs/guides/*.md` outside `docs/plans` and `docs/archive`. A link whose `.md` target was deleted in PR 2 or PR 5 is dropped or re-pointed, not rewritten.

### High-Level Technical Design

Branch stack and merge order:

```mermaid
flowchart TB
  dev[development] --> P1[PR 1 hooks: U1-U4]
  P1 --> P2[PR 2 skills: U5-U9]
  P2 --> P3[PR 3 wb: U10-U11]
  P2 --> P5[PR 5 docs: U12-U14]
  main[wb-store main] --> P4[PR 4 Last turn: U15]
  P1 -. merge before .-> P4
  P1 -. rebase target .-> PF[permission-fixes task]
```

The merged plugin's hooks after PR 1. Order within an event does not matter, since hooks for one event already run in parallel across plugins.

| Event | Hooks (script verb, timeout) |
|---|---|
| UserPromptSubmit | claude-notify-hook start (5); reader-lens.py prompt (3) |
| Notification, matcher `*` | claude-notify-hook needs-input (5) |
| PostToolUse | context-nudge-hook post-tool-use (5) |
| Stop | claude-notify-hook done; context-nudge-hook stop; claude-reply-log hook-stop; reader-lens.py stop; wb-continue-hook hook-stop (all 5) |
| StopFailure | claude-notify-hook done (5) |
| Interrupt | claude-notify-hook interrupt (5) |
| SubagentStart, SubagentStop | claude-notify-hook agent-start, agent-stop (5) |
| SessionStart | claude-notify-hook session-start; wb-continue-hook hook-session-start; wb-review-hook hook-session-start (all 5) |
| SessionEnd | claude-reply-log hook-session-end (5) |

### Assumptions

- A folder under `claude/.claude/skills/` with no SKILL.md and no `.claude-plugin/` (the `_lib` of KTD5) is ignored by Claude Code's skill loader. U5 checks this in a fresh session before relying on it. If it isn't ignored, the lib moves to `claude/.claude/lib/`.
- The coordinator keeps the live roadmap page updated as stages move; this task does not publish it.

### Risks

- PR 3 and PR 5 both stack on PR 2 and both edit `docs/wb-guide.md` and `docs/guides/wb-resume.md`. Whichever merges second needs a rebase; the edits are on different lines (verb rename against link and bind edits).

---

## Implementation Units

| U-ID | Title | Key files | Depends on |
|---|---|---|---|
| U1 | One session-hooks plugin | `claude/.claude/skills/session-hooks/`, five old plugin dirs | — |
| U2 | Trim the review queue hook | `scripts/.config/scripts/tmux/wb-review-hook.sh`, `reader-lens.py` | U1 |
| U3 | Cut the turn snapshot | `wb-turn-snapshot.sh`, `docs/wb-guide.md` | U1 |
| U4 | Drop the reply viewer | `claude-reply-log.sh`, `replies.lua`, `tmux.conf` | U1, Q1 |
| U5 | Shared skills lib | `claude/.claude/skills/_lib/` | U1 |
| U6 | Cut review-guide and validate-review-comments | the two skill dirs, guides | U5 |
| U7 | compare-page into decide | `decide/`, `compare-page/` | U5 |
| U8 | wb-save into wb-continue | `wb-continue/`, `wb-save/`, `wb-continue.sh` | U1 |
| U9 | Shrink diagram and wb-decide | `diagram/SKILL.md`, `wb-decide/SKILL.md` | — |
| U10 | wb down --pause | `wb.sh`, `wb-pause.test.sh` | U8 |
| U11 | Store-specialist and its conditions | `agents/store-specialist.md`, `wb.sh` | U10 |
| U12 | Cut docgen | `docgen.sh`, `help.sh`, `lanes-check.sh`, `tmux.conf` | U6 |
| U13 | Rewrite .html links | live docs | U12 |
| U14 | notes.sh, instructions.md, prefix+m, README | `notes.sh`, `instructions.md`, `tmux.conf`, `readme.md` | U12 |
| U15 | Remove the Last turn view (wb-store) | `internal/review/*` | — |

### U1. One session-hooks plugin

**Goal:** One plugin registers every kept hook from the five hooks-only plugins.
**Requirements:** R1, R2; KTD2, KTD3.
**Dependencies:** none.
**Files:**
- Create `claude/.claude/skills/session-hooks/.claude-plugin/plugin.json` and `claude/.claude/skills/session-hooks/hooks/hooks.json`.
- Delete `claude/.claude/skills/{context-nudge-hook,pane-status,reply-log,wb-continue-hook,wb-review-hook}/`.
- Test: create `scripts/.config/scripts/tmux/tests/session-hooks-plugin.test.sh`. Delete `context-nudge-hook-plugin.test.sh`, `pane-status-plugin.test.sh`, `reply-log-plugin.test.sh` and `wb-continue-hook-plugin.test.sh`, and the plugin section of `wb-review-hook.test.sh`.
- Comments and docs naming old plugins: headers of `wb-review-hook.sh`, `wb-continue-hook.sh`, `claude-notify-hook.sh` and `claude-reply-log.sh`; `claude/README.md` (plugin list); `docs/guides/reply-log.md`, `docs/guides/wb-continue.md`, `docs/guides/tasks-store-guards.md` (the pane-status sentence) and `docs/wb-guide.md`.

**Approach:**
1. Build hooks.json as one entry per event, with several `hooks[]` where an event has more than one. U1 carries every hook the five plugins register today; U2, U3 and U4 then delete theirs, so the file ends at the HTD table.
2. Copy the reader lens entries exactly as the reply-log plugin has them, including the 3-second prompt timeout.
3. Every command uses `"${SESSION_HOOKS_BIN:-$HOME/.config/scripts/tmux}/<script>" <verb>`.
4. Leave a short top-of-file note in the plugin's description or README naming how to add a hook (one entry per event, append to `hooks[]`), for the queued grilling recording-check Stop hook.
5. Do not touch `settings.recommended.json`, except to confirm it holds none of these scripts.

**Patterns to follow:** `pane-status/hooks/hooks.json` (many events) and `reply-log/hooks/hooks.json` (several hooks per event); the common block of the existing `*-plugin.test.sh` files.
**Test scenarios:**
- The manifest parses, its name equals the folder, its keys are exactly author, description and name, and there is no SKILL.md.
- Every script and verb the five plugins registered is registered in hooks.json with its old timeout, all `type: command`, none async. (U4, the last PR 1 unit, tightens this to an exact match with the HTD table once U2 to U4 have removed their hooks.)
- Each command matches the `SESSION_HOOKS_BIN` form, its script resolves executable with `HOME=/nonexistent`, and its verb is a dispatch arm in the script.
- `settings.recommended.json` names none of the plugin's scripts.
- No file under `claude/.claude/skills/` names any of the five old `*_BIN` variables.

**Verification:** the new test passes, and the reference check (Verification Contract) finds no `skills/(context-nudge-hook|pane-status|reply-log|wb-continue-hook|wb-review-hook)/` path and none of the five old `*_BIN` names outside the allowed paths.

### U2. Trim the review queue hook

**Goal:** Send delivers through `deliver` and SessionStart only.
**Requirements:** R3.
**Dependencies:** U1.
**Files:**
- Modify `scripts/.config/scripts/tmux/wb-review-hook.sh`.
- Modify `scripts/.config/scripts/tmux/reader-lens.py` (comment only).
- Test: modify `scripts/.config/scripts/tmux/tests/wb-review-hook.test.sh` and `scripts/.config/scripts/tmux/tests/reader-lens.test.sh`.

**Approach:**
- Apply the cut list in the coordinator's `research-2026-12-17/review-send-queue-pov.md`, section "Cut list for the Fix task", function by function. That removes the Stop, StopFailure, Interrupt and prompt verbs, the hold and in-flight machinery, `wbrh_closing_ask` and `wbrh_continue_pending`.
- Keep every guard in `wbrh_deliver` except the two hold-clear calls and the in-flight block.
- In `reader-lens.test.sh`, delete the `pending()` and `both()` setup and the "lens vs review hook" and closing-ask parity cases, which run the removed `hook-stop`. The lens is now the only Stop-time blocker, so the "never both block in one turn" property holds by construction. Keep one case asserting `wb-review-hook.sh hook-stop` is now a no-op (exit 0, no output) and the lens alone blocks.
- Rewrite `reader-lens.py`'s comment that says its closing-ask check mirrors `wbrh_closing_ask`.

**Patterns to follow:** the pov's keep and delete lists for test sections; the script's existing guard order.
**Test scenarios:**
- Typed `deliver` on an idle pane with a pending review sends it and marks it delivered (AE2 kept).
- `deliver` refuses on a busy pane, in copy mode, with text on the input line, or with a permission question on screen, leaving the review pending.
- SessionStart with a pending review prints the additionalContext JSON and marks it delivered (AE3 kept).
- A removed verb (`hook-stop`, `hook-prompt`) exits 0 with no output.
- With a pending review and a five-item closing ask, only the reader lens blocks the Stop.

**Verification:** `wb-review-hook.test.sh` and `reader-lens.test.sh` pass, and the script is near the pov's estimate of about 270 lines.

### U3. Cut the turn snapshot

**Goal:** No hook writes turn snapshots.
**Requirements:** R4; KTD11.
**Dependencies:** U1.
**Files:**
- Delete `scripts/.config/scripts/tmux/wb-turn-snapshot.sh` and `scripts/.config/scripts/tmux/tests/wb-turn-snapshot.test.sh`.
- Remove its entries from the session-hooks hooks.json.
- Modify `docs/wb-guide.md` (Last turn mentions: the "Last turn in every tab" line, the view-5 row, the hook paragraph, "Last turn per repo").

**Approach:** Leave the existing `refs/worktree/wb/turn*` refs in worktrees; they are private and harmless.
**Test scenarios:** Test expectation: none -- a pure removal. U1's plugin test asserts the hook is gone from hooks.json.
**Verification:** `rg wb-turn-snapshot` finds only `docs/plans`.

### U4. Drop the reply viewer

**Goal:** prefix+v, the viewer and the format hook are gone; the log writer keeps feeding the card and the lens.
**Requirements:** R5; Q1.
**Dependencies:** U1, and Jet's answer to Q1.
**Files:**
- Modify `scripts/.config/scripts/tmux/claude-reply-log.sh` (remove `view`, `take_unseen` and their header lines; keep `chain_for_task` and the sourced helpers `claude-card.sh` uses).
- Delete `nvim/.config/nvim/lua/claude-tmux/replies.lua` (a leaf; nothing requires it) and `scripts/.config/scripts/tmux/reply-format-hook.sh`.
- Modify `tmux/.config/tmux/tmux.conf` (the prefix+v block and comments naming it).
- Modify `docs/guides/reply-log.md` (cut "Moving between answers", the prefix+v lines and the viewer reference rows; keep "The context card").
- Test: delete `reply-log-viewer.test.sh` and `reply-navigation.test.sh`; remove the view sections of `claude-reply-log.test.sh`.
- If Q1 is answered "cut": remove `wbch_unseen_scan` and `wbch_unseen_write` from `wb-continue-hook.sh`; remove the unseen sum and picker label from `wb.sh` and the status segment from `tmux.conf`; remove their tests in `wb-continue-hook.test.sh`, the picker tests and `claude-status.test.sh`.
- If Q1 is answered "clear on prompt": `claude-notify-hook.sh start` removes the task's unseen state file and unsets the pane's `@wb_unseen`, as `take_unseen` does today.
- Test: extend `session-hooks-plugin.test.sh` to assert hooks.json matches the HTD table exactly.

**Approach:**
- Keep `cmd_chain` only if something outside the viewer calls it; otherwise remove it and its tests.
- The card's "italic restatement" heuristic falls back to `?`-ending lines once the format hook goes. Accept that.

**Test scenarios:**
- The writer sections of `claude-reply-log.test.sh` (Stop, SessionEnd, chain, `pane_session`) still pass.
- `claude-card.test.sh` passes, with the card showing the last reply and its open questions from a reply file.
- If unseen is cut: the picker row and the status bar show no unseen count after a chained restart.
- If unseen clears on prompt: after a chained restart the count shows; the next prompt in that pane clears it.

**Verification:** the listed suites pass, and `rg "replies.lua|reply-format-hook|prefix\+v"` finds only `docs/plans` and `docs/archive`.

### U5. Shared skills lib

**Goal:** `mdpage.py`, its page template and `pagekit.py` live in one shared folder, and every importer uses it.
**Requirements:** R6, R7; KTD5.
**Dependencies:** U1 (stack order only).
**Files:**
- Create `claude/.claude/skills/_lib/mdpage.py`, `claude/.claude/skills/_lib/page.template.html` and `claude/.claude/skills/_lib/pagekit.py`, moved with `git mv` to keep history.
- Modify `claude/.claude/skills/pragmatic-review/scripts/build-page.py` (import path and docstring), `claude/.claude/skills/pragmatic-review/SKILL.md` (the lines naming review-guide's mdpage and page shell), and `claude/.claude/skills/verify-plan/scripts/verify-plan.py` (the `script_safe()` path).
- Test: `claude/.claude/skills/pragmatic-review/scripts/build-page.test.sh` (keep its symlinked-script case); `claude/.claude/skills/verify-plan/scripts/verify-plan.test.sh` and `page-logic.test.sh`.

**Approach:** `mdpage.py` resolves its template next to itself. Confirm in a fresh Claude session that `_lib` does not show up as a skill (Assumptions).
**Execution note:** run the pragmatic-review and verify-plan suites before deleting anything in U6 or U7.
**Test scenarios:**
- pragmatic-review's build-page, run through a stow-style symlink, finds `mdpage` and its template and writes a page.
- `verify-plan.py`'s `script_safe()` loads `pagekit` from `_lib` and rejects a payload with a closing script tag as before.

**Verification:** both suites pass with `review-guide/` and `compare-page/kit/` still present, then again after U6 and U7 delete them.

### U6. Cut review-guide and validate-review-comments

**Goal:** Both skills are gone, with nothing pointing at them.
**Requirements:** R6.
**Dependencies:** U5.
**Files:**
- Delete `claude/.claude/skills/review-guide/` and `claude/.claude/skills/validate-review-comments/`, with their tests.
- Delete `docs/guides/review-guide.md` and `docs/guides/validate-review-comments.md`.
- Modify `docs/guides/pragmatic-review.md` (the shell wording) and `docs/wb-guide.md` (the skill list).

**Approach:** They go together, because validate-review-comments uses review-guide's `cite_check.py`.
**Test scenarios:** Test expectation: none -- removal. U5's suites prove the survivors.
**Verification:** `rg "review-guide|validate-review-comments"` finds only `docs/plans`, `docs/archive` and `docs/INDEX.md` (deleted in U12).

### U7. compare-page into decide

**Goal:** /decide offers a "compare" page shape built by compare-page's generator, and /compare-page is gone.
**Requirements:** R7; KTD4.
**Dependencies:** U5.
**Files:**
- Move `compare-page/scripts/compare-page.py`, `compare-page/templates/page.html`, `compare-page/fixtures/example-spec.json`, `compare-page/references/spec.md` and `compare-page/scripts/compare-page.test.sh` under `claude/.claude/skills/decide/`, into `scripts/`, `templates/compare-page.html`, `fixtures/`, `references/compare-spec.md` and `scripts/`.
- Merge `compare-page/learnings.md` into `decide/learnings.md`.
- Delete the rest of `claude/.claude/skills/compare-page/`, including `kit.js`, `kit.css` and `page-kit.test.sh` (KTD5).
- Modify `claude/.claude/skills/decide/SKILL.md`: add the compare shape to the shape table, and add a publish step that runs the generator and links its page from a decide item.
- Modify `docs/guides/decide.md` (replace the wrong "shared template" claim), `docs/guides/decision-page.md` and `docs/guides/review-page.md`.

**Approach:**
- Point `compare-page.py`'s skill-dir, template and `pagekit` paths at their new homes.
- Move the trigger phrases from compare-page's description into decide's description: "compare 2-5 options for one decision", "diagram, pros and cons for each option". Keep decide under its description length cap.

**Test scenarios:**
- `decide/scripts/compare-page.test.sh` passes from its new path. That covers validation, escaping, determinism, the 2-5 option bounds and edge routing.
- The generator, run on the moved fixture, writes a self-contained page whose layout matches what the old path produced, compared byte for byte on the fixture.

**Verification:** `rg compare-page` finds only decide's own files, `docs/plans` and `docs/archive`.

### U8. wb-save into wb-continue

**Goal:** /wb-continue covers save-and-stay; /wb-save is gone; the entry heading token stays.
**Requirements:** R8; KTD6.
**Dependencies:** U1.
**Files:**
- Create `claude/.claude/skills/wb-continue/references/save-steps.md` (wb-save steps 1-5) and `claude/.claude/skills/wb-continue/references/entry-examples.md`.
- Modify `claude/.claude/skills/wb-continue/SKILL.md`: the frontmatter description drops "Not for a plain save" and gains wb-save's triggers ("save my progress", "checkpoint this", "save state before I clear"), which map to `/wb-continue stay`; the body cites the new references, and a bare `/wb-continue` still saves and restarts.
- Delete `claude/.claude/skills/wb-save/` and `docs/guides/wb-save.md`, folding anything still true into `docs/guides/wb-continue.md`.
- Modify `scripts/.config/scripts/tmux/wb-continue.sh` (the error text and comments naming /wb-save; keep the `— wb-save` match) and `scripts/.config/scripts/tmux/wb.sh` (the default Now text and comments).
- Modify the skills that cite /wb-save: `close-out`, `haircut`, `wb-resume`, `decide` and `wb-decide`.
- Modify the docs: `docs/wb-guide.md`, `docs/glossary.md`, and `docs/guides/{wb-resume,wb-decide,decide,tracks,reply-log}.md`.
- Test: `scripts/.config/scripts/tmux/tests/wb-continue.test.sh` (the error-text assertion) and `scripts/.config/scripts/tmux/tests/wb-append.test.sh` (the skill-file loop checks `wb-continue/references/save-steps.md` instead of `wb-save/SKILL.md`, since that file now holds the `wb append` steps).

**Approach:**
- Where a skill says "resolve the task file the way /wb-save does", point it at `wb-continue/references/save-steps.md` step 1.
- The task-file template's Now line becomes "the first `/wb-continue` or `wb now` replaces this".

**Test scenarios:**
- `wb continue` on a task whose newest Handoffs entry ends `— wb-save` proceeds as before.
- On a task without such an entry it refuses with the reworded message naming /wb-continue.
- The wb-append heading-shape cases pass unchanged, and its skill-file loop finds `wb append` in `save-steps.md`.
- The context nudge's message still names a bare `/wb-continue` for the fresh-session hand-off (`context-nudge-hook.test.sh` unchanged).

**Verification:** both suites pass, and `rg "/wb-save"` finds only `docs/plans`, `docs/archive` and the kept heading token.

### U9. Shrink diagram and wb-decide

**Goal:** /diagram is a short note; /wb-decide loses its author-only blocks.
**Requirements:** R9, R10.
**Dependencies:** none.
**Files:**
- Modify `claude/.claude/skills/diagram/SKILL.md`. Keep the frontmatter, the SVG-vs-D2 trade-off, "no Mermaid", the pinned D2 command and spelling, and the Rules block. Drop the generator and Structurizr sections.
- Modify `claude/.claude/skills/wb-decide/SKILL.md`: delete step 7 (promote to concepts.md) and the Test scenarios block.

**Approach:** The `diagram/scripts/` folder, `render-check-hook.sh` and its wiring at `settings.recommended.json` stay untouched.
**Test scenarios:** Test expectation: none -- prose-only skill edits. `diagram/scripts/render-check*.test.sh` must still pass.
**Verification:** both SKILL.md files still parse their frontmatter, and the render-check suites pass.

### U10. wb down --pause

**Goal:** `wb down --pause` shelves a task in one locked step; `wb pause` is gone.
**Requirements:** R11; KTD7.
**Dependencies:** U8 (stack order).
**Files:**
- Modify `scripts/.config/scripts/tmux/wb.sh`: cmd_down flag loop and lock block; delete cmd_pause; edit the dispatch verb list, header usage lines, runtime refusal strings naming `wb pause`, and the comment about the cmd_pause test idiom.
- Test: rename `scripts/.config/scripts/tmux/tests/wb-pause.test.sh` to `wb-down-pause.test.sh` and rewrite it; edit `scripts/.config/scripts/tmux/tests/wb-continue.test.sh` (drop cmd_pause from the wb_continue_drop loop).
- Modify the docs: `docs/wb-guide.md` (the session lifecycle section and examples), `docs/guides/wb-resume.md` and `claude/.claude/skills/wb-resume/SKILL.md` (verb name only; the stamp text is unchanged).

**Approach:**
1. `--pause` sets `status paused` inside cmd_down's lock, winning over the open-PR `review` flip.
2. It calls `wb_continue_drop` with event `pause` and reason `wb pause`.
3. It writes one handoff entry with the kept stamp instead of today's two.

**Execution note:** write the new test cases first against the current cmd_pause behaviour, then move them to `wb down --pause`.
**Test scenarios:**
- `wb down --pause` in a task session sets status paused and closes the session.
- It writes exactly one `wb pause (auto)` entry with the kept text.
- With an open PR, `--pause` still leaves status paused, not review.
- Outside a task session with no name, it fails with the `wb down:` usage error.
- A session with no `@wb_repo` or `@wb_slug` fails with the `wb down:` error.
- `wb pause` is now an unknown verb.
- `wb down` without `--pause` behaves as before.

**Verification:** `wb-down-pause.test.sh`, `wb-down.test.sh`, `wb-continue.test.sh`, `wb-handoffs.test.sh` and `wb-lock-integration.test.sh` pass.

### U11. Store-specialist and its conditions

**Goal:** The agent is gone, and the two `wb` guards it relied on exist.
**Requirements:** R12; KTD8, KTD9.
**Dependencies:** U10 (same file).
**Files:**
- Delete `claude/.claude/agents/store-specialist.md`.
- Modify `scripts/.config/scripts/tmux/wb.sh`: in cmd_set, refuse a different jira value after the locked `old=` read; in cmd_append, warn before the default branch; update the `WB_SET_FIELDS` comment to say jira is write-once.
- Modify `AGENTS.md` in the tasks store repo: drop the sentence naming the agent. This is the one edit outside this repo; commit it in the tasks repo, which has its own history.
- Test: `scripts/.config/scripts/tmux/tests/wb-set.test.sh` and `scripts/.config/scripts/tmux/tests/wb-append.test.sh`.

**Test scenarios:**
- `wb set <task> jira <url>` on an empty field writes it.
- The same URL again is a no-op success.
- A different URL is refused with the existing value named and the file unchanged.
- `--unset` then a new URL works.
- `wb append` under `Notes` on a file without that heading warns on stderr, exits 0 and creates the heading.
- Under `Decisions`, `Built` or `Findings` it does not warn.
- Under a custom heading the file already has, it does not warn.

**Verification:** both suites pass, and `rg store-specialist` finds only `docs/plans` and `docs/archive`.

### U12. Cut docgen

**Goal:** Nothing in this repo runs, reads or names docgen, the INDEX, the help picker or where-we-are.md.
**Requirements:** R13; KTD12.
**Dependencies:** U6 (review-guide's `inventory.py` is already gone).
**Files:**
- Delete `scripts/.config/scripts/docgen.sh`, `docs/docgen.json`, `docs/_templates/`, `docs/INDEX.md`, `docs/docgen.md`, `docs/where-we-are.md`, `scripts/.config/scripts/tmux/help.sh` and `docs/guides/help.md`.
- Modify `tmux/.config/tmux/tmux.conf` (the prefix+? block and comments citing it; prefix+H stays), `install.sh` (the docgen comment and the slice-5 echo), `.githooks/pre-commit` (the INDEX comment block) and `.gitignore` (the docs html lines).
- Modify `scripts/.config/scripts/tmux/lanes-check.sh`: remove `is_generated`, the gen branch with its merge dry run, the `item_head` snapshot and the header prose.
- Modify comments: `ask.sh`, `capture.sh` and `wb-store.sh`.
- Modify docs: `docs/glossary.md` (drop the Hub card, sidecar and INDEX entries), `docs/guide-format.md` (drop "How docgen finds either shape"), `docs/setup.md`, `docs/roadmap.md` (the where-we-are link only; history rows stay), `claude/README.md` (the INDEX mention).
- Modify `claude/.claude/skills/haircut/SKILL.md`: drop the rules that keep comments "docgen reads".
- Test: `scripts/.config/scripts/tmux/tests/lanes-check.test.sh` (delete section 9 and its fixture lines).

**Approach:**
- After the change, every file two lanes both touch is a plain STOP.
- `parked-items-retirement.test.sh` stays valid; reword its comment only.

**Test scenarios:**
- Two items editing the same file STOP whatever the file, with no merge dry run.
- Items touching different files are CLEAR.
- Uncommitted overlap is reported as before.

**Verification:** `lanes-check.test.sh` passes, and `rg "docgen|INDEX\.md|help\.sh|where-we-are|HUB\.html"` finds only the allowed paths, docs/roadmap.md's history rows and references to the kept docgen repo (the `wb-done.test.sh` fixture, `quick-wins/learnings.md`).

### U13. Rewrite .html links

**Goal:** Live docs link to `.md` targets that exist.
**Requirements:** R14; KTD12.
**Dependencies:** U12, after U6 to U8 have deleted their guides.
**Files:** live docs only: `docs/*.md`, `docs/guides/*.md`, `readme.md`, `claude/README.md` and `zsh/.zshrc`. That is about 104 references, 41 of them in `docs/roadmap.md`'s raw HTML anchors.
**Approach:**
- Rewrite each `X.html` target to `X.md` where `X.md` exists.
- Drop or re-point links to targets deleted in PR 2 or PR 5.
- Leave links into other repos (`notes-tui/notes-guide.html`) alone.

**Test scenarios:** Test expectation: none -- text only. Verification below is the check.
**Verification:** a scan of the live docs finds no relative `.html` link and no relative `.md` link whose target is missing.

### U14. notes.sh, instructions.md, prefix+m, README

**Goal:** The unused daily-notes flow, the stale hand-written tmux reference and the duplicate wb bind are gone.
**Requirements:** R15.
**Dependencies:** U12 (both edit tmux.conf and readme.md).
**Files:**
- Delete `scripts/.config/scripts/tmux/notes.sh` and `scripts/.config/scripts/tmux/instructions.md`.
- Modify `tmux/.config/tmux/tmux.conf` (delete `bind m`; keep `bind a` and its comment).
- Modify `zsh/.zshrc` (delete alias N and its comment; reword the comments naming prefix+m and the N flow).
- Modify `readme.md`: drop the notes.sh and instructions.md rows and recipe lines, and fix the prefix+m checklist line. Make sure session.sh and claude-sessions.sh still have a one-line entry, since instructions.md was their only reference.
- Modify `scripts/.config/scripts/tmux/lib.sh` (header comment), `docs/setup.md`, `docs/wb-guide.md` (prefix+m mention), `docs/guides/notes-tui.md` (the notes.sh flow) and `claude/README.md` (drop `skills/pr-review-session/`, and list current skills and the session-hooks plugin).

**Test scenarios:** Test expectation: none -- removals and prose. `bash -n` on the remaining tmux scripts and `tmux -f tmux/.config/tmux/tmux.conf` parse checks cover it.
**Verification:** `rg "notes\.sh|instructions\.md|bind m"` finds only `docs/plans`, `docs/archive` and `nvim/.config/nvim/instructions.md`.

### U15. Remove the Last turn view (wb-store)

**Goal:** The review page offers keys 1 to 4, with no Last turn view.
**Requirements:** R16; KTD10.
**Dependencies:** none in code. Merge after PR 1 is live, so the view never shows a stale snapshot.
**Files (wb-store repo):**
- Modify `internal/review/content.go` (drop `KindTurn` from `knownKind`), `internal/review/diff.go` (`readsRevision`), `internal/review/git.go` (`turnRef`, `LastTurn`, the `Turn` type if now unused), `internal/review/page.go` (the turn branch and the page-text uses), `internal/review/templates/page.html` (the key-5 control and help line), `internal/review/templates/review.js` (key 5), `internal/review/state_routes.go` (the "commit and turn views" error text), `internal/review/context.go` (the `KindTurn` case and the Last turn link candidate), `internal/review/send.go` (the last-turn view label) and `README.md` (the views paragraph).
- Test: delete the turn tests in `page_test.go`, `git_test.go`, `structure_test.go`, `page_multirepo_test.go`, `send_test.go` and `snapshot_test.go`, and the `recordTurn` and `turnTime` helpers; rewrite `content_test.go`'s revision-read case to use the commit view.

**Approach:** Branch from an updated `main`, since local is one commit behind origin (#37, which touches `review.js` and `page.html`).
**Test scenarios:**
- `?view=turn` and a draft or tick request with kind `turn` answer 400 like any unknown view.
- Full, Uncommitted, Commits and Since render as before, and keys 1 to 4 switch between them.
- The revision-read path still serves a file at a commit, through the commit view.

**Verification:** `go test ./...` passes and `rg -i "turn" internal/review` finds no Last turn code.

---

## Verification Contract

| Scope | Command | When |
|---|---|---|
| dotfiles shell suites | `bash scripts/.config/scripts/tmux/tests/<suite>.test.sh` for every suite a unit names; before draft-pr, every `scripts/.config/scripts/tmux/tests/*.test.sh` one at a time | per unit, then the whole set on each branch tip |
| skill suites | `bash claude/.claude/skills/<skill>/scripts/*.test.sh` for pragmatic-review, verify-plan, decide and diagram | U5, U7, U9 and each branch tip |
| syntax | `shellcheck` on each edited `.sh`; `bash -n` on the tmux scripts | per unit |
| wb-store | `go test ./...` in wb-store | U15 |
| references | `rg --hidden -g '!.git'` from the repo root for every check a unit's Verification names. Allowed everywhere: `docs/plans`, `docs/archive`, `docs/brainstorms`; until U12 lands, also `docs/INDEX.md` and `docs/where-we-are.md` | per unit |

Run suites one at a time, never in parallel from several sessions (a resource-lease concern for agent sessions). Put the commands and exit codes in each PR's Verification section.

---

## Definition of Done

- U1 to U15 meet their Verification. U4 follows Jet's answer to Q1.
- Every suite in the Verification Contract passes on each of the five branch tips.
- Five draft PRs are open with the stack in KTD1. Each description names the PR it stacks on and links this plan.
- No abandoned-attempt code, commented-out blocks or stray test fixtures are left in any diff.
- The post-merge runbook below is in PR 1's and PR 5's descriptions.

---

## Documentation / Operational Notes

Post-merge runbook, for Jet after each merge, not part of Done:
1. Pull `development` in the main checkout.
2. Restow: `stow -R --no-folding -t "$HOME" claude scripts tmux zsh nvim`.
3. Remove the dangling links stow leaves for deleted files. After PR 1, that's the five old plugin dirs under `~/.claude/skills/`, `~/.config/scripts/tmux/{wb-turn-snapshot.sh,reply-format-hook.sh}` and `~/.config/nvim/lua/claude-tmux/replies.lua`. After PR 2, `review-guide`, `validate-review-comments`, `compare-page` and `wb-save`. After PR 3, `~/.claude/agents/store-specialist.md`. After PR 5, `~/.config/scripts/docgen.sh` and `~/.config/scripts/tmux/{help.sh,notes.sh,instructions.md}`. Each is a delete in the home directory, so it goes on a command card.
4. Run `scripts/.config/scripts/stow-check.sh` to confirm no drift.
5. Reload tmux (`tmux source-file ~/.config/tmux/tmux.conf`) and `source ~/.zshrc`.
6. Restart Claude sessions, since hook registrations load at session start. Until then, old sessions keep calling the deleted turn-snapshot and format-hook scripts, and those calls fail harmlessly.

---

## Appendix

Sources: the coordinator's `research-2026-12-17/cuts.md`, `review-send-queue-pov.md` and `store-specialist-pov.md`; the task's decisions, 2026-12-17, including "Review round fixes taken into scope"; four per-PR research inventories made for this plan, whose findings are folded into the units above.
