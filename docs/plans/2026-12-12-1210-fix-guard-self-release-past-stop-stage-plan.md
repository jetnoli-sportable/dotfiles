---
title: Guard a session's self-release past a stop stage - Plan
type: fix
date: 2026-12-12
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Guard a session's self-release past a stop stage - Plan

## Goal Capsule

- **Objective:** only Jet can move a lane task off a stopping stage or open a run by releasing a restart. A Claude session that strips its session id or goes through tmux can no longer pass for him. Nothing Jet does by hand changes.
- **Means:** a parent-process check joins the empty-session-id test at the three places that decide "this is Jet" (KTD1, KTD2). The risky-command guard refuses release and stage moves that a session sends through tmux (KTD3).
- **Authority:** this plan, then `docs/guides/wb-continue.md` as the behaviour contract, then the existing tests.
- **Stop conditions:** stop and report if Jet's real release paths (the `prefix y` binding, the picker's `c`, `wb continue release` typed in his own shell) turn out to have a `claude` process among their ancestors. Also stop if the Claude Code process on this machine is not named `claude` in `/proc/<pid>/comm`.
- **Execution profile:** bash in `scripts/.config/scripts/tmux/` and the shell suites in `scripts/.config/scripts/tmux/tests/`, plus guide and comment text. Branch `guard-self-release-past-stop-stage`, one draft PR.
- **Who finishes:** `/ce-work`, then code review in a fresh context; Jet merges.

---

## Product Contract

### Summary

Three checks treat an empty `CLAUDE_CODE_SESSION_ID` as proof that Jet is acting: the `released=1` mark on a release, the stage move and run that a release at a stop stage writes, and the stop-stage guard in `wb set`. A session's Bash tool can empty that variable (`env -u`), or hand the command to the tmux server (`tmux run-shell`, `send-keys`), whose environment has none. Since PR #233 such a release also opens a run, which lifts the chain cap on automatic restarts. This plan closes both routes.

### Problem Frame

PR #224 let Jet's release at a stop stage move the lane on, and PR #233 made that release open a run. Both rely on the session id being empty only for Jet. Four of six reviewers of #224 pointed out that a session can make it empty. No skill does this today (checked 2026-12-09). Still, a confused agent trying to "act as Jet" would skip his review and run uncapped, and nothing would stop it.

### Key Decisions

- **Two layers: a parent-process check in the release code, and a guard rule for the tmux route only.** (session-settled: user-approved — chosen over matching every env-stripping spelling in the guard: a text match can't cover `env -u`, `env -i`, `unset`, scripts and subshells, while the parent-process chain survives all of them.) Governs R1, R2, R3, R4.
- **Sessions may still run `wb continue release`.** (session-settled: user-approved — chosen over refusing it from a session outright: coordinator sessions use it, and a release from a session already moves no stage and opens no run.) Governs R5.

### Requirements

**Who counts as Jet**

- R1. A release counts as Jet's (it marks `released=1`, records a stop-stage target and may open a run) only when the session id is empty *and* no `claude` process is among the releasing process's ancestors.
- R2. `wb set … stage` refuses a forward move off a stop stage when the session id is set *or* a `claude` process is an ancestor.
- R3. Jet's own paths keep working unchanged: `prefix y` (tmux `run-shell` from a key binding), the picker's `c`, and `wb continue release` or `wb set` typed in a shell outside Claude.

**The tmux route**

- R4. The risky-command guard denies a Bash command that hands `wb continue release`, `wbc_release`, or `wb set … stage` to tmux to run or type (`run-shell`, `send-keys`, `new-window`, `split-window`, `new-session`, `respawn-*`, `display-popup` and their short forms). It also denies `send-keys` (and its short form) whose typed text contains `/wb-continue`: typed into a Claude pane, that turn is recorded as human-typed, and the typed arm would move the task off a stop stage and open a run. Text that only mentions those words, such as a commit message, passes.

**Unchanged**

- R5. A session can still run `wb continue release`; it restarts the pane and moves nothing, as today.

**Release-path tests from the #233 review**

- R6. A release at a stop stage of a capped track (`cap: default`) opens no run.
- R7. After Jet's release opens a run, a fourth automatic restart goes ahead (the cap of 3 doesn't stop it).
- R8. When the tmux helper fails to start after Jet's release at `plan-approved`, the test pins what happens to the run marker (see KTD5).

### Scope Boundaries

- A command a session runs fully detached, so that its parent exits first (`( wb continue release x & )`, `setsid -f`, `nohup … & disown`), is re-parented away from `claude` and still passes as Jet. Left open and written down in the guide and the guard header: it takes deliberate effort, and the guard's stated threat is an accident.
- A session editing the task file's `stage:` directly is out of scope; that edit already asks Jet (the Edit/Write rule in `risky-command-guard.sh`).
- The guard does not add text rules for `env -u CLAUDE_CODE_SESSION_ID` and its variants; the parent-process check covers them (see Key Decisions).
- `wb continue release` from a session is not refused (R5).

---

## Planning Contract

### Key Technical Decisions

- KTD1. **One helper, `wb_under_claude`, in `wb.sh`.** It walks the parent chain from the calling shell (`$BASHPID`) through `/proc/<pid>/stat` and succeeds when any ancestor's `/proc/<pid>/comm` is `claude`. It stops at pid 1, at an unreadable entry, or after 64 steps. `wb.sh` is already sourced by `wb-continue-hook.sh` and `wb-continue.sh`, so all three call sites reach it. When `/proc` can't be read, the helper says "not under Claude" and today's env-only test stands, so a platform without `/proc` keeps working. (session-settled: user-approved — the parent-process layer; see Key Decisions.) Governs R1, R2, R3.
- KTD2. **A single predicate replaces the three env tests.** `wb_jet_shell` returns true when `CLAUDE_CODE_SESSION_ID` is empty and `wb_under_claude` fails. `wbch_release_one` (the `released=1` branch), `wbch_release_target` (its early return) and the `wb set` stop-stage guard call it instead of reading the variable. The `wb set` refusal message names both causes. The two decisions inside one release (`released=1`, target and run) must agree, so `wbch_release_one` evaluates the predicate once and passes the result on rather than walking `/proc` twice. Governs R1, R2.
- KTD3. **The test seam is the process name, not a fake `/proc`, and it can only add a name.** `wb_under_claude` always matches `claude`. `WB_CLAUDE_COMM`, when set, names one more process to match, so setting it can never switch the check off and R1 holds in production with no guard rule behind it. The suites run beneath a real Claude, so the calls that release or `wb set` "as Jet" go through a test helper (`as_jet`) that detaches the call (`( ( cmd; echo $? >rc ) & )`, so its parent exits and it re-parents to the user's systemd, checked 2026-12-12), waits for the `rc` file and replays its output. The new tests run a stub named `fakeclaude` inside `as_jet` with `WB_CLAUDE_COMM=fakeclaude` to prove a stripped-id release from beneath it is refused. This replaces the fake-`/proc`-root seam proposed in chat: building a fake chain needs the real pids in advance, while a named stub gives a real parent chain.
- KTD4. **The guard rule lives in the tmux branch of `check_segment`, not on the whole command.** The tmux branch already finds the command tmux will run (unquoted, via `check_segment "$*"`; quoted, via `process_quotes`' lift). The new rule needs to know a command came through tmux. For the unquoted path that is the `check_segment "$*"` call site. The quoted path is different: `process_quotes` lifts the quoted text onto its own line on the `\002` code channel, and the main loop splits it on `;&|()`, so the tmux branch's segment has no arguments and the lifted `wb continue release x` looks exactly like a session's plain call (R5). So `process_quotes` also emits the raw text of every span it lifts because of the tmux clause of `lifts()`, on a separate output channel, across all its passes, and the guard matches the release/stage pattern against each whole span before splitting. That also catches `'cd /x && wb continue release t'`. Matching the whole command string instead would deny a commit message that quotes `tmux run-shell` and `wb continue release` together, as this PR's own will. Match `wb` and `wb.sh` by their last path component, `continue release`, `_continue-release` (with `-all`) and `wbc_release` anywhere in the tmux-run text, `wb-continue-hook.sh` (by last path component) followed by `release`, and `wb set` with a `stage` argument. The rule matches text only: a release hidden in a script file, variable or function that tmux runs still passes. Like the detached gap, that takes deliberate effort, and the guard header and guide say so. Socket flags don't exempt anything: a private server started by a session carries the session's environment anyway, and test suites run as files the guard never reads. Governs R4.
- KTD5. **After a failed helper, the run marker stays open, and a test pins it.** `wbch_release_target` writes the run at claim time, before the helper starts. When `tmux run-shell` then fails, the request returns to `ready` and the marker stays. At a stop stage an open run lets no session-written arm through, because `_wbc_track_target` with `auto=1` still refuses a stop stage. Jet's next release re-applies the target, and a session's release clears it (KTD5 of the #224 plan). If execution shows an open run *does* let an automatic arm past the stop, close the marker on helper failure instead, and test that. Governs R8.

### Assumptions

- The Claude Code process is named `claude` in `/proc/<pid>/comm` (checked 2026-12-12: zsh → claude → zsh → tmux server). An npm install would show `node`; if Jet ever runs that, `WB_CLAUDE_COMM` takes a second name.
- Jet's tmux server was not started from inside a Claude session. If it were, `prefix y` would run beneath `claude` and his releases would stop counting. The #224 plan already makes this assumption about the session id; the guide states it.

### High-Level Technical Design

*Directional only: who counts as Jet after this change.*

| Route | session id | `claude` ancestor | Counts as Jet? | Stopped by |
|---|---|---|---|---|
| `prefix y` / picker `c` (tmux `run-shell` from a key) | empty | no | yes | — |
| `wb continue release` in Jet's own shell | empty | no | yes | — |
| Session, plain `wb continue release` | set | yes | no | id (today) |
| Session, `env -u CLAUDE_CODE_SESSION_ID wb …` | empty | yes | no | ancestor check (new) |
| Session, `tmux run-shell 'wb continue release …'` | empty | no | would be yes | guard deny (new) |
| Session, `tmux send-keys -t <Jet's pane> 'wb …' Enter` | empty | no | would be yes | guard deny (new) |
| Session, `tmux send-keys -t <Claude pane> '/wb-continue …' Enter` (typed arm) | n/a (transcript says human-typed) | n/a | would be yes | guard deny (new) |
| Session, fully detached `( wb … & )` | empty | no (re-parented) | yes | left open (Scope Boundaries) |

---

## Implementation Units

### U1. `wb_under_claude` and `wb_jet_shell`, wired into the three checks

- **Goal:** a release or `wb set` from beneath a Claude process never counts as Jet's, whatever its environment says.
- **Requirements:** R1, R2, R3, R5; KTD1, KTD2, KTD3.
- **Dependencies:** none.
- **Files:** `scripts/.config/scripts/tmux/wb.sh`, `scripts/.config/scripts/tmux/wb-continue-hook.sh`, `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, `scripts/.config/scripts/tmux/tests/wb-set.test.sh` (the `wb set` stop-stage tests), plus every suite that releases or `wb set`s as Jet (they gain the `as_jet` helper, in a shared test lib if one exists, else per suite).
- **Approach:**
  1. Add both helpers to `wb.sh` near the other track helpers, with a comment naming the threat and the detached-process gap.
  2. Replace the env test in `wbch_release_one`, `wbch_release_target` and the `wb set` guard per KTD2; update the comments that say "a release run outside Claude" and "carries no session id".
  3. Route each "as Jet" release and `wb set` through `as_jet` per KTD3. Find the suites by grepping for `wbc_release`, `continue release`, `_continue-release` and `wb set .* stage`.
- **Execution note:** write the stripped-id refusal test first and watch it fail on the current code.
- **Patterns to follow:** the existing `CLAUDE_CODE_SESSION_ID="some-other-id"` release cases (`wb-continue-hook.test.sh`, "a release from inside a Claude session restarts it").
- **Test scenarios:**
  - A staged request at `plan-approved`, released with no session id inside `as_jet` from beneath a `fakeclaude` stub (`WB_CLAUDE_COMM=fakeclaude`): restarts, stage stays `plan-approved`, no run marker, the pick-up claims no move and not "Jet released the restart".
  - The same release inside `as_jet` with no stub: stage moves to `build`, run opens (the existing case keeps passing).
  - `wb set <task> stage build` at `plan-approved` on a lane task, no session id, inside `as_jet` from beneath `fakeclaude`: refused, message names the Claude ancestor; stage unchanged.
  - The same `wb set` inside `as_jet` with no stub: allowed.
  - `wb_under_claude` inside `as_jet` with `WB_CLAUDE_COMM` unset: fails; inside `as_jet` beneath the stub with `WB_CLAUDE_COMM=fakeclaude`: succeeds; with `WB_CLAUDE_COMM` set to a dead name, called directly when the suite runs inside a real Claude session (`CLAUDE_CODE_SESSION_ID` set): succeeds, so the default `claude` match can't be switched off, and the case fails naming the ancestor comms if Claude's process name has drifted.
  - The existing release, `--all` and pick-up cases all still pass through `as_jet`.
- **Verification:** `wb-continue-hook.test.sh`, `wb-continue.test.sh`, `wb-continue-launch.test.sh`, and `wb-set.test.sh` pass; shellcheck clean.

### U2. Guard rule for the tmux route

- **Goal:** a session can't get a release or stage move run by the tmux server or typed into a pane, nor type `/wb-continue` into a Claude pane.
- **Requirements:** R4; KTD4.
- **Dependencies:** none (independent of U1).
- **Files:** `scripts/.config/scripts/tmux/risky-command-guard.sh`, `scripts/.config/scripts/tmux/tests/risky-command-guard.test.sh`.
- **Approach:**
  1. In the tmux branch of `check_segment` (unquoted path) and against each tmux-lifted span from `process_quotes` (quoted path, per KTD4), when the text tmux runs matches KTD4's release/stage pattern, flag deny. The reason says only Jet releases past a stop stage, and a session's own `wb continue release` (run directly) still works.
  2. Add the rule to the header's deny list, and to its "left open" paragraph add the detached-process gap and the text-only limit (a release hidden in a script, variable or function that tmux runs).
- **Patterns to follow:** the existing `tmux send-keys -t x 'terraform apply' Enter` deny and the lifted-command tests near it.
- **Test scenarios:**
  - deny: `tmux run-shell 'wb continue release my-task'`; `tmux run-shell -b "~/.config/scripts/tmux/wb.sh continue release --pane %3"`; `tmux send-keys -t %3 'wb continue release my-task' Enter`; `tmux new-window 'wb set my-task stage build'`; `tmux run-shell 'bash -c "wbc_release x"'`; `tmux -L private run-shell 'wb continue release x'`; `tmux run-shell 'cd /x && wb continue release t'`; `tmux run-shell 'bash ~/.config/scripts/tmux/wb-continue-hook.sh release my-task'`; `tmux run-shell 'wb.sh _continue-release /x/t.md'`.
  - deny: `tmux send-keys -t %3 '/wb-continue go' Enter`; `tmux send-keys -t %3 -l '/wb-continue'`; `tmux send -t %3 '/wb-continue build' Enter`.
  - allow: `wb continue release my-task` (plain, from the session); `wb set my-task priority high` via `tmux run-shell`; `tmux send-keys -t %3 'ls' Enter`.
  - allow: `git commit -m "guard: deny tmux run-shell 'wb continue release'"`; `grep -n 'wb continue release' wb-continue-hook.sh`.
  - The guard's full existing suite still passes, with no hang.
- **Verification:** `risky-command-guard.test.sh` passes.

### U3. Release-path tests from the #233 review

- **Goal:** pin the three release behaviours the #233 review found untested.
- **Requirements:** R6, R7, R8; KTD5.
- **Dependencies:** U1 (the `as_jet` helper must be in place for "Jet" releases to count).
- **Files:** `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, a capped fixture track under `scripts/.config/scripts/tmux/tests/fixtures/`.
- **Approach:**
  1. Add a fixture track with `cap: default` whose stop stage is not the last (say `approve | stop`, `build | auto | /ce-work`, `done | stop`). Point `WB_TRACKS_DIR` at a directory holding it and a copy of `lane.md` for the cases that need it. `WB_TRACKS_DIR` replaces the default lookup entirely, so the copy is required.
  2. Add the three cases next to the existing "Jet's release … opens the run" cases.
- **Test scenarios:**
  - R6: the capped track at its stop stage, a staged plain save, Jet's release: the stage moves to the next stage, and no run marker is written.
  - R7: after Jet's release at `plan-approved` opens a run, an automatic arm at chain depth 3 or more arms (it doesn't go to `ready` with the cap reason). Follow the existing "no run marker: the same request arms with a raised cap" pattern.
  - R8: the shim makes `run-shell` fail. After Jet's release at `plan-approved` the request is back in `ready` with "tmux could not start the helper", and the run marker matches KTD5. A following session-written arm at `plan-approved` is still refused as a stop stage.
- **Verification:** `wb-continue-hook.test.sh` passes.

### U4. Guide and comments

- **Goal:** the guide says what now stops a session passing for Jet, and what doesn't.
- **Requirements:** R1–R5.
- **Dependencies:** U1, U2.
- **Files:** `docs/guides/wb-continue.md`, comments in `wb.sh` (the `WB_SET_FIELDS` block near the stop-stage note) and `wb-continue-hook.sh` (`wbch_release_target`'s header).
- **Approach:** replace the guide's "Nothing blocks that yet; the planned self-release guard …" passage (around the run section) with the two layers, the gaps left open (detached processes, and a release hidden in a script that tmux runs) and the tmux-server assumption; update the code comments that define Jet's release as "no session id".
- **Test scenarios:** Test expectation: none -- prose only.
- **Verification:** the guide matches what U1–U3 test.

---

## Verification Contract

| Suite | Covers |
|---|---|
| `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh` | U1, U3; no regression in release, helper and pick-up |
| `scripts/.config/scripts/tmux/tests/risky-command-guard.test.sh` | U2; no regression in the guard |
| `scripts/.config/scripts/tmux/tests/wb-set.test.sh` | U1's `wb set` cases |
| `scripts/.config/scripts/tmux/tests/wb-continue.test.sh`, `wb-continue-launch.test.sh` | no regression |

Run each suite on its own, one after another, never in parallel. `shellcheck` on the changed scripts stays clean.

## Definition of Done

- R1–R8 each have a passing test, or for R3's real key binding, the guard and helper tests plus the unchanged `prefix y` command.
- All listed suites pass; shellcheck clean.
- The guide and guard header describe both layers and the gap left open.
- The open item in the task dossier (`open-items/2026-12-11-…`) is closed by U3.
