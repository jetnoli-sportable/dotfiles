---
title: Coordinator view, a live popup of a coordinator's lanes - Plan
type: feat
date: 2026-12-26
topic: coordinator-view
artifact_contract: ce-unified-plan/v1
product_contract_source: design-record
execution: code
---

# Coordinator view, a live popup of a coordinator's lanes - Plan

## Goal Capsule

- **Objective:** Jet presses one key and sees everything a coordinator runs: what needs him, what is running, and what comes next. He no longer opens sessions or hand-written pages to find out.
- **Means:** tasks record which coordinator runs them (KTD1), one command joins the task store with live sessions (KTD2), and a tmux popup shows the result (KTD4).
- **Authority:** the design record in the task's dossier (`dossiers/dotfiles--coordinator-view/design-record.md`), then the requirements here, then the technical decisions. No unit overrides them.
- **Shape:** eight PRs over two repos, three in `wb-store` and five in dotfiles. Test-first in each.
- **Stop when:** a choice would change a requirement, a line under Scope Boundaries or a key technical decision, or one of the track's stop conditions applies.

## Product Contract

### Problem Frame

A coordinator is a task that launches and follows other tasks, called lanes here. Nothing records which lanes a coordinator runs: `dotfiles--coordinator` has none on file, because it launches them without setting `parent:`. The hand-written status goes stale, and two lanes had questions open for days while `wb ls --json` read them as idle.

### Requirements

**Which lanes belong to a coordinator**

- R1. A task's manager is its `managed_by:` field, or its `parent:` when that is blank. `parent:` keeps its meaning, and no existing family page or command changes. (DD1, DD3)
- R2. A task is in a tree when following its managers upwards, itself included, reaches a task tagged `coordinator`. The highest tagged task is the top, and trees nest to any depth. (DD11)
- R3. `wb ls --json` gains each task's `managed_by`, its managers, its tree's top and its dependencies with their state. No existing field changes. (DD10, DI1)
- R4. An agent whose task is in a tree becomes the manager of every task it creates with `wb new`, planned and parked ones included. (DD4)
- R5. An agent in a tree that first starts a task (planned or parked to doing) becomes its manager, replacing any earlier one, and the command prints the change. Starting a task already under way fills in the manager only when the task is in no tree. No automatic write makes a loop. (DD4, DI3)
- R6. Jet's own shell and the picker never set a manager. (DD4)
- R7. `wb set <task> managed_by <task>` moves a lane and everything under it, and `--unset` clears the field, also while the lane's session is live. It refuses the task itself, a missing task and a loop. `wb done` on a manager with open lanes prints one line saying where they now show. (DD4, DD14, DD27)
- R8. Once, by hand: `li-notes--roadmap` gets the `coordinator` tag, and the 4 running and 11 planned dotfiles tasks named in the tree-rules research get `managed_by: dotfiles--coordinator`. (DD4)

**What the popup shows**

- R9. One command, `wb lanes`, holds the logic and prints JSON. It reads local files and tmux only, never GitHub or a model. (DD2, DD13, DI2)
- R10. `prefix+O` opens the popup. From a coordinator's session, or any lane in its tree, it shows the top coordinator. Anywhere else it lists the coordinators to pick from. (DD6, DD22)
- R11. The popup shows needs-you, then running lanes as a tree, then what's next. Finished managers are skipped, and their open work shows under the nearest open manager above. Done lanes are left out. A lane still `doing` whose PR has merged stays listed with that PR's state. (DD2, DD7, DD11, DD14)
- R12. A lane needs Jet when its session is blocked on him, a `/decide` surface is open, a `/wb-continue` waits for his release, failed or was refused, it is at a stopping stage, or its last reply ends with a stated ask. The ask counts only while the session isn't working, and still counts, with its age, once the session has ended. An ask made in an automatic turn, such as one started by another session's message, counts too. (DD5, DD15, DD17, DD31)
- R13. Each lane has one needs-you row, giving every reason and its path in the tree, whatever the lane's status. (DD14, DD18)
- R14. A lane at a stopping stage whose PR has merged reads "wind down" and doesn't count, but only when the task is known to have one PR. Its closing ask stops counting too, and its text still shows. A blocked session, an open `/decide` surface or a `/wb-continue` that needs him still counts. Without a known single PR it stays in needs-you, showing the merged PR. (DD9, DD19, DD30)
- R15. What's next lists planned lanes: ready ones first, then blocked ones naming what they wait on. Each group is sorted by `priority`, then oldest first. Parked tasks are a count. (DD8)
- R16. Lanes in `review` sit with the running ones, marked. Paused ones are a count unless they need Jet. A lane with no track shows its status in place of a stage. (DD20)
- R17. Enter jumps to the lane's session. With no session it resumes a lane that is under way, and opens the task file of a planned one. (DD2, DD21)
- R18. A task with `managed_by` set whose managers reach no coordinator is listed under "No coordinator" in the coordinator list, and every popup counts these while there are any. A loop is reported, and never hangs the view or hides a lane. (DD27, DI3)
- R19. A footer reads "N sessions outside any tree need you" when N is above zero. (DD28)
- R20. The hand-written "Waits on Jet" text shows below needs-you in grey with its age. It is never counted, and appears only for tasks that manage others. (DD5)
- R21. A coordinator with status `done` stays in the coordinator list while any lane in its tree is open. (DD7)

**What each lane shows**

- R22. Its position in its track: the stage name and its number out of the track's stages. (DD12)
- R23. Its standing docs, each present or missing, with a key to open one. A doc is missing only once it is due. A task with no track shows only the docs it has. Coordinators also list spec, ladder and concepts files that exist. (DD13, DD16, DD24, DD25)
- R24. The plan is found through the task's `plan:` path, the repo's `docs/plans/` or the dossier. (DD26)
- R25. One line on its current action, with its age: the open ask, else Claude Code's recap, else the Now block's Next line. (DD13)
- R26. A mark when a reply is typed in its prompt box but not sent. If the detection breaks, only this mark is lost. (DD2, DD29)

**Smaller tracks**

- R27. `known-fix` writes a one-paragraph plan before the build. `known-fix` and `quick` both write a three-line summary at the merge stop. (DD24)

### Scope Boundaries

- **Not doing:** the browser family page, the roadmap page, a coordinator review loop, a shared stage-to-phase mapping (the view shows stage names, and `dotfiles--status-bar-phase` owns the phases), a `--managed-by` flag on `wb new`, and moving finished managers' lanes in the files.
- **Deferred:** the session card beside the list, until Jet opens sessions from the popup only to read more than the action line. Putting the cursor on the current lane, until he has to hunt for it in a long tree. "Wind down" on the full track, until a one-PR full lane sits in needs-you after its merge often enough to annoy.
- **Known gap:** a lane that passed a stage before U6 landed may show that stage's doc as missing. Nothing is written afterwards to fix it, and it goes when the lane closes.
- **Not back-filled:** parked tasks, `wb-store` tasks, done tasks and every work repo.
- **Left to the coordinator:** a summary for tasks with no track, which its own decision gives to `/close-out`. That skill doesn't write one today.

## Planning Contract

### Key Technical Decisions

- KTD1. **`wb-store` works out the tree, once.** `list --json` gains `managed_by`, `managers` (nearest first, ending at a missing task or a loop), `tree` (the top coordinator's stem, or null) and `deps`. `wb new` and `wb set` read `managers` and `tree` from it, so bash never walks the chain. The existing `parent:` walk in `internal/store/family.go` stays as it is.
- KTD2. **`wb-store lanes` holds the view's logic, and `wb lanes` feeds it.** wb.sh knows tmux and wb-store knows the store. wb.sh passes one line per live session (stem, session, pane to jump to, state, recap and its time) and one per waiting reason. wb-store returns JSON, or rows ready for fzf with `--rows`. Reasons are plain text to wb-store, so a new signal needs no change there.
- KTD3. **Reasons come from the readers that exist.** wb.sh uses the picker's pane scan and `_wb_task_waiting`, run over every waiting marker and not only live sessions. wb-store uses its ask detector (kind `stated` only) and the track's stop stages. The detector today reads only the last turn Jet typed, so the view takes the newest stated ask from that turn or any automatic turn after it. The family page keeps today's reading. A task can have a `/decide` marker and a `/wb-continue` request at once, so both are read, each with its file's age. `_wb_task_waiting` returns only the first. From the request, `ready`, `failed` and `refused` count, the last two with the reason in its `row` file. `armed` doesn't, because that restart goes ahead by itself, unless it is older than the 30-minute limit (`wb_continue_armed_aged`). Then it needs his release, and the picker already shows it as ready.
- KTD4. **The popup is fzf inside `display-popup`,** like the picker and the `prefix+J` popup. `ctrl-r` reloads it. It starts the picker's background PR refresh but never waits for it.
- KTD5. **The agent test is `$TMUX_PANE` set and `wb_jet_shell` false.** The caller is the task in that pane's session. There is no fallback: with no pane, nothing is stamped. The old status is read under the task lock, before `wb_seed_task` changes it. Notices go to stderr, because `wb new --planned` prints the task path on stdout. If wb-store can't be read, or its list has no `managers` key (an older build), `wb new` warns, stamps nothing and carries on, and `wb set managed_by` refuses.
- KTD6. **A task is known to have one PR** when it is on `quick` or `known-fix` (one branch, one PR by definition) with no extra `worktrees:`. The track name is resolved first, because live files still say `fix`.
- KTD7. **Each stage names the docs it writes, in a `writes:` setting,** and a track can override it. wb-store already passes an unknown setting through as a fact. A doc is due once the lane is past the stage that writes it, or has reached it when that stage is a stop. A new track then needs no code change, as Jet settled for tracks in lane-core's DD23.
- KTD8. **Where each doc lives:** `brief.md`, `design-record.md`, the plan from `plan:`, else the newest `docs/plans/*-<slug>-plan.md` in the task's worktree or repo, else the dossier's `plan.md`, the newest `summary/round-<n>.md` as the review doc, and `execution-summary.html` or `summary.md` as the summary.
- KTD9. **Recaps come from the session card's own reader** (`recap` in `claude-card.sh`), read in parallel for live lanes. Reading all nine live panes one after another took 0.6 s.
- KTD10. **The back-fill runs from the branch during the build.** Today's wb and wb-store ignore the field, so nothing waits on a merge. The tag goes on from li-notes--roadmap's own session, because `wb set tags` refuses from any other while it is live.

### Assumptions

- An agent's Bash calls carry `$TMUX_PANE`. U2 checks this in a live session before relying on it.
- "Under way" for Enter means `doing` or `review`. A paused lane opens its task file, because resuming it would change its status.
- The age of "Waits on Jet" is the newest handoff's time, and there is no age without one. The task file's own time changes on any `wb set`.
- PR state can be up to 5 minutes old, which is how often the cache refreshes. A PR opened since the last refresh reads as none.

### Merge order

| Order | Repo | PR | Units | Needs |
|---|---|---|---|---|
| 1 | wb-store | Managers in the task list | U1 | |
| 2 | dotfiles | Smaller tracks write a plan and summary | U6 | |
| 3 | dotfiles | `managed_by` in wb, back-fill | U2, U3 | 1 |
| 4 | wb-store | `lanes` command | U4 | 1 |
| 5 | dotfiles | `wb lanes` and the popup | U5 | 3, 4 |
| 6 | wb-store | Position, docs and action | U7 | 4 |
| 7 | dotfiles | The same in the popup | U8 | 2, 5, 6 |
| 8 | dotfiles | Unsent replies | U9 | 7 |

Until a wb-store PR is merged and installed, dotfiles tests run with `WB_STORE_BIN` pointing at a build of its branch. `dotfiles--status-bar-phase` (PR #276, open) edits the same stage files, `tmux.conf` and `docs/guides/tracks.md`, so rebase on it before the first dotfiles unit.

## Implementation Units

### U1. Managers and trees in the task list

- **Repo:** wb-store. **Requirements:** R1, R2, R3, R18
- **Files:** `internal/store/manage.go` (new), `internal/store/manage_test.go` (new), `internal/render/json.go`, `internal/render/render_test.go`, `cmd/wb-store/cli_test.go` and its list golden file, `README.md`
- **Approach:** climb `managed_by`, else `parent:`, with a seen-set as in `family.go`. Reuse `Deps` for the dependencies.
- **Test scenarios:**
  - `managed_by` wins over `parent:`, and a blank one falls back to it.
  - A tagged coordinator under another gives the upper one as `tree`. A tagged task above an untagged root still counts.
  - A missing manager, a two-task loop and a self-reference each end the climb, with `tree` null and a warning.
  - A chain longer than 20 still reaches its coordinator.
  - The list's existing fields are unchanged, and `family` output is unchanged for a task with `managed_by`.

### U2. `managed_by` in `wb new`, `wb set` and `wb done`

- **Repo:** dotfiles. **Requirements:** R4, R5, R6, R7. **Depends on:** U1
- **Files:** `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/tests/wb-managed-by.test.sh` (new), `scripts/.config/scripts/tmux/tests/wb-set.test.sh`, `docs/guides/wb-ls-json.md`, `docs/wb-guide.md`
- **Approach:** one helper returns the caller's task when KTD5 holds and the task is in a tree. `cmd_new` calls it on the planned path and the normal path. `managed_by` joins `rung` in skipping the live-session refusal. `wb done` on a manager with open lanes prints one line naming where they now show. Check `$TMUX_PANE` in a live session first.
- **Test scenarios:**
  - An agent in a tree creates a planned, a parked and a started task: each gets the caller. An agent in no tree writes nothing.
  - The same three commands from Jet's shell in that same session write nothing. Only the Claude ancestor differs.
  - First start of a task parked by another lane replaces the manager and prints old and new on stderr. Stdout is still only the path.
  - Restarting a `doing`, `review` or `paused` task in another tree changes nothing; one in no tree is adopted.
  - A start that would make a loop writes nothing.
  - `wb set managed_by` works on a live lane, and refuses itself, a missing task and a loop.
  - With wb-store missing, or printing a list with no `managers`, `wb new` still creates the task and warns, and `wb set managed_by` refuses.
  - `wb done` on a manager with an open lane prints the line; with none it doesn't.

### U3. Tag and back-fill

- **Requirements:** R8. **Depends on:** U2
- **Approach:** an operation, with no code. Recheck the names in section 3 of `research/2026-12-26-tree-rules-combined.md` first, because tasks close daily, and skip any now done. `dotfiles--planning-canvas` joins the tree with a `/decide` marker left from 28 November, so check whether that question is still open and tell Jet. Run the 15 `wb set` writes from the branch. Ask li-notes--roadmap's session to add its tag.
- **Test expectation:** none, it changes data only. Proof is `wb ls --json` listing the lanes under each coordinator.

### U4. `wb-store lanes`

- **Repo:** wb-store. **Requirements:** R9, R11, R12, R13, R14, R15, R16, R18, R19, R20, R21. **Depends on:** U1
- **Files:** `internal/store/lanes.go` (new), `internal/store/lanes_test.go` (new), `internal/render/lanes.go` (new), `cmd/wb-store/lanes.go` (new), `cmd/wb-store/cli_test.go`, `README.md`
- **Approach:** `lanes [<coordinator>]` reads KTD2's lines on stdin. With no name it returns the coordinator list and the "No coordinator" group. The coordinator is the tree's first row and can need Jet itself. An unfinished manager that isn't running but has listed lanes under it is drawn dim, so the tree stays whole.
- **Test scenarios:**
  - A lane with a blocked session and a stated ask gives one row with both reasons and its path.
  - The same stated ask with the session busy, in the background, idle and ended: only busy hides it. A mere question mark never counts.
  - A planned lane with an open `/decide` marker appears in needs-you.
  - A typed turn with an ask, then an automatic turn ending `**Nothing needed.**`: the ask still counts. An ask only in the automatic turn counts too.
  - A `quick` lane, and one whose file says `fix`, at `merge` with a merged PR and an open "merge the PR" ask reads "wind down" and isn't counted. The same lane with the PR open is counted, and so is a `full` one with its PR merged. The merged one is counted again with a blocked session, a `/decide` marker or a failed restart.
  - A done manager between two open ones is skipped. A done coordinator with an open lane stays in the list.
  - What's next orders ready before blocked, P1 before none, then oldest first, and names an unmet dependency.
  - A loop and a missing manager land in "No coordinator", and the command returns.
  - "Waits on Jet" shows for a manager, never for a leaf, and never changes the count.
  - A session with no task that is blocked on Jet counts in the footer; one in the tree doesn't.

### U5. `wb lanes` and the popup

- **Repo:** dotfiles. **Requirements:** R9, R10, R11, R12, R17, R18, R19. **Depends on:** U2, U4
- **Files:** `scripts/.config/scripts/tmux/wb.sh`, `tmux/.config/tmux/tmux.conf`, `scripts/.config/scripts/tmux/tests/wb-lanes.test.sh` (new), `docs/guides/coordinator-view.md` (new), `docs/wb-guide.md`
- **Approach:** `wb lanes --json` prints the document and `wb lanes` opens the popup's list. Rows carry the stem, status, session and pane, and Enter dispatches on them as the picker does, through `tmux_goto_pane`, `cmd_resume` or the editor.
- **Test scenarios:**
  - Opened from the coordinator, from a nested lane, from an unmanaged task and from a session with no task, it shows the right tree or list.
  - Enter on a lane with a session, a `doing` one without, a paused one and a planned one takes the four routes, with the actions stubbed.
  - A `/wb-continue` waiting for release on a task with no live session reaches needs-you, and one that also has a `/decide` marker shows both reasons. A failed and a refused restart each show their reason, a fresh armed one adds nothing, and one past the age limit reads as waiting for release.
  - With `gh` stubbed to hang, the list still prints.
- **Verification:** on the live store, `wb lanes --json` takes under one second.

### U6. Smaller tracks write a plan and a summary

- **Repo:** dotfiles, any time from the start. **Requirements:** R27, R23
- **Files:** `claude/.claude/skills/track/stages/*.md`, `tracks/known-fix.md`, `tracks/quick.md`, `scripts/.config/scripts/tmux/tests/wb-track.test.sh`, `docs/guides/tracks.md`
- **Approach:** `intake` on known-fix writes `plan.md` in the dossier, one paragraph on what changes and how it is proven. The `merge` notes for tracks with no `jet-review` write `summary.md`: what changed, how it was tested, what is left. Add `writes:` per KTD7.
- **Test scenarios:**
  - Every doc in KTD8 is written by exactly one stage of `full`. `quick` and `known-fix` each name a brief, a plan and a summary.
  - `wb track show known-fix --notes` for `intake` and `merge` prints the new instructions.

### U7. Position, docs and current action

- **Repo:** wb-store. **Requirements:** R22, R23, R24, R25. **Depends on:** U4
- **Files:** `internal/store/lanes.go`, `internal/store/docs.go` (new), `internal/store/docs_test.go` (new), `internal/render/lanes.go`
- **Test scenarios:**
  - Stage 6 of 12 on `full`, and an old stage id resolved to its new one.
  - A `quick` lane at `build` with no plan shows it missing; at `intake` it doesn't. The summary is due only at `merge`.
  - An untracked task shows its brief and never a missing doc.
  - A plan is found by each of the three routes, with another task's plan beside it, including one that exists only in the worktree.
  - The action line takes the ask, then the recap, then Next, each with its age, and is blank when there is none.

### U8. The same in the popup

- **Repo:** dotfiles. **Requirements:** R22, R23, R25. **Depends on:** U5, U6, U7
- **Files:** `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/claude-card.sh`, `scripts/.config/scripts/tmux/tests/wb-lanes.test.sh`, `scripts/.config/scripts/tmux/tests/claude-card.test.sh`, `docs/guides/coordinator-view.md`
- **Approach:** `o` lists the lane's docs, and Enter opens one: Markdown in the editor, HTML at its published link when `summary/page.json` has one, else the local file.
- **Test scenarios:**
  - A recap reaches its lane's line with its age. A pane with none leaves the line to Next.
  - `o` opens an existing Markdown doc and a published page, and says so for a missing one.
- **Verification:** U5's one-second limit still holds.

### U9. Typed but unsent replies

- **Repo:** dotfiles. **Requirements:** R26. **Depends on:** U5
- **Files:** `scripts/.config/scripts/tmux/lib.sh`, `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/tests/unsent-reply.test.sh` (new), `scripts/.config/scripts/tmux/tests/fixtures/` (saved screens)
- **Approach:** read the prompt box with `tmux capture-pane -e`. Normal text is typed, dimmed text is Claude Code's suggestion. Anything unrecognised gives no mark. Save the screens with invented text.
- **Test scenarios:** saved screens of typed text, a dimmed suggestion, an empty box, a permission prompt and a screen with no box. Only the first gives the mark.

## Verification Contract

- wb-store: `go vet ./...` and `go test -p 4 ./...`.
- dotfiles: each PR runs the suites it touches under `scripts/.config/scripts/tmux/tests/`, `shellcheck` on changed scripts, and the track skill's tests for U6. The tip of the stack runs every suite, at most 4 at a time.
- Tests use made-up stores, sessions and a private tmux socket. None reads the real task store.

<!-- verify-plan:begin -->
## Verification

Generated from verify.json by `verify-plan.py render`. Change verify.json and render again; do not edit this section by hand.

### Tests

- **T1** [unit, built] The nearest coordinator chain is worked out (R1, R2)
- **T2** [unit, built] Broken chains end (R2, R18)
- **T3** [integration, built] The list only gains fields (R3, R1)
- **T4** [integration, built] Agents stamp what they create (R4)
- **T5** [integration, built] First start changes the manager (R5)
- **T6** [integration, built] Jet's shell never stamps (R6)
- **T7** [integration, built] Moving, clearing and refusing (R7)
- **T8** [integration, built] Closing a manager says where its lanes go (R7)
- **T9** [integration, built] An older wb-store is noticed (R4, R7)
- **T10** [unit, built] Every needs-you signal counts (R12, R13)
- **T11** [unit, built] An ask counts at the right times (R12)
- **T12** [unit, built] A merged single PR winds down (R14)
- **T13** [unit, built] The tree keeps open work (R11, R21)
- **T14** [unit, built] What's next is ordered (R15)
- **T15** [unit, built] Review, paused and untracked lanes (R16)
- **T16** [unit, built] Unattached lanes and outside sessions (R18, R19)
- **T17** [unit, built] Hand-written waits stay grey (R20)
- **T18** [integration, built] The lanes command's output (R9, R11)
- **T19** [integration, built] The popup opens on the right tree (R10)
- **T20** [integration, built] Restart and /decide markers arrive (R12, R13)
- **T21** [integration, built] GitHub can hang (R9)
- **T22** [integration, built] Enter goes to the right place (R17)
- **T23** [integration, built] Broken links and the footer reach the popup (R18, R19)
- **T24** [integration, built] Small tracks name their docs (R27, R23)
- **T25** [unit, built] Position in the track (R22)
- **T26** [unit, built] Docs are missing only when due (R23)
- **T27** [unit, built] The plan is found by each route (R24)
- **T28** [unit, built] The action line's order and age (R25)
- **T29** [integration, built] Recaps and docs in the popup (R22, R23, R25)
- **T30** [unit, built] Typed text is told from a suggestion (R26)

### Walkthrough

1. **S1** wb-store suite: go vet ./... && go test -p 4 ./... (R1, R2, R3, R9, R11, R12, R13, R14, R15, R16, R18, R19, R20, R21, R22, R23, R24, R25)
2. **S2** Every wb suite: printf '%s\n' scripts/.config/scripts/tmux/tests/*.test.sh | xargs -P 4 -I{} sh -c 'bash "{}" >/dev/null 2>&1 || echo "FAIL {}"' (R4, R5, R6, R7, R9, R10, R12, R17, R18, R19, R25, R26, R27)
3. **S3** The back-fill took: scripts/.config/scripts/tmux/wb.sh ls --json | jq -r '.tasks[] | select(.managed_by == "dotfiles--coordinator") | [.stem, .tree] | @tsv' (R8, R3)
4. **S4** Speed on the live store: time scripts/.config/scripts/tmux/wb.sh lanes --json >/dev/null (R9)
5. **S5** Needs-you against the sessions: From the coordinator's session, open the popup with the command the agent gives you (prefix+O once merged) and read the needs-you list. (R10, R11, R12, R13, R14)
6. **S6** Enter and the docs key: Press Enter on a running lane. Open the popup again and press o on a lane, then Enter on a doc. (R17, R23)
7. **S7** A reply typed but not sent: Type a few words in a lane's prompt box without sending them, open the popup, then clear the text and reload with ctrl-r. (R26)
<!-- verify-plan:end -->

## Definition of Done

- Each requirement holds, and every test in the Verification section is built.
- `prefix+O` from the coordinator's session shows its real lanes, and each needs-you row matches what that session shows.
- Both guides describe `managed_by`, `wb lanes` and the popup, and `docs/guides/tracks.md` describes `writes:`.
- No abandoned code is left in any diff.

### Plan changes

- 2026-12-28 14:44 | Marked the tests built, under the names they have in the code | R1, R2, R3, R18, R22, R23, R25
- 2026-12-28 14:44 | The No coordinator list also takes lanes attached by `parent:` to a broken manager, and an unreadable task file gets its own line, so neither can hide a lane | R18
