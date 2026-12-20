---
title: wb ls --json, true session state, and task state in the picker and tmux status - Plan
type: feat
date: 2026-12-20
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# wb ls --json, true session state, and task state in the picker and tmux status - Plan

## Goal Capsule

- Objective: Jet can see each task's state at a glance in the picker and the tmux status: lane stage, plan, review, PR, whether it's a coordinator, and whether its session is busy, running background work, waiting on him or idle. A working pane must never show as idle or done.
- Means: `wb-store`'s list JSON gains the task-file fields. `wb ls --json` adds live session state to it, and the picker and status line read that. Fixes to the pane-state hooks make the session state true. Two PRs: wb-store first, then dotfiles.
- Not doing: the looping badge (waits on the loop design), the coordinator view, generating the roadmap page.

## Product Contract

### Summary

Add `wb ls --json`: a versioned list of tasks with their track, stage, plan, review, PR, coordinator flag and live session state. Fix the four causes of falsely idle panes found on 2026-12-20 (dossier `debug-false-idle.md`). The picker gets a state column and a status block in its preview, coordinator rows get their own style, and the tmux status line shows the current session's task state.

### Problem Frame

The picker shows only repo, name, branch and age, so Jet opens each task to learn where it stands. The pane state is also wrong in four ways:
- Sessions started before #259 still load hook plugins whose folders were removed, so none of their state hooks run.
- A leftover "done" marker outranks "working".
- Turns that Claude Code starts by itself may not fire UserPromptSubmit.
- Background shells and monitors are not counted.

### Requirements

Task list
- R1. `wb ls --json` prints `{schema_version, generated_at, tasks: [...]}`, one entry per task that isn't done (`--all` includes done tasks). Each entry carries the `wb-store --json list` summary plus `track`, `stage`, `stage_kind` (auto or stop), `plan`, `review`, `pr`, `coordinator` and `session`.
- R2. `plan` is `none`, `drafted` (a `plan:` field or a dossier page of kind `plan`) or `approved` (the track stage is past the plan stage: Fix after `design-plan`, Lane after `plan-approved`), plus the plan path when one is known.
- R3. `review` is `{state: none|done, date}`, from `reviewed:`.
- R4. `pr` is `{number, url, state: draft|open|merged|closed|unknown, checked_at}` or null. It is read from the PR cache, never from the network inside `wb ls`.
- R5. `coordinator` is true when the task's tags include `coordinator`.
- R6. `session` is null with no live tmux session. Otherwise it is `{name, state, panes, hooks_stale, waiting}`, where `state` is one of `busy`, `background`, `needs-you`, `done`, `idle`, and `waiting` is the existing needs-you or continue reason.
- R7. The schema is documented in `docs/guides/wb-ls-json.md`, with the rule that fields are only ever added within a `schema_version`.

Session state
- R8. Any tool call marks the pane's turn as running, and clears a `done` or `needs-input` marker.
- R9. While the session has unfinished background tasks after its turn ends, the pane reads `background`, not done or idle.
- R10. A pane whose hooks are not the current set reads as hooks-stale, and its busy state comes from its screen footer.

Display
- R11. Picker rows show a compact state column, for example `fix·build P✓ R✓ #263`. The preview opens with a status block that spells the same thing out.
- R12. Coordinator rows show in their own colour with a marker.
- R13. The tmux status line shows the current session's task state on one line, next to the existing counts.

### Scope Boundaries

- No looping indicator (decision of 2026-12-17).
- No pane classification in Go: session state stays in `lib.sh` (decision of 2026-12-20, option B).
- No coordinator view and no roadmap page generation.

## Planning Contract

### Key Technical Decisions

- KTD1. `wb-store --json list` (schema_version 1, fields added) gains `track`, `stage`, `stage_kind`, `plan`, `review`, `coordinator` and `pr_state`. It reads `tracks/*.md` from `$WB_TRACKS_DIR` (default `~/.claude/skills/track/tracks`) and the PR cache files. `wb ls --json` is a wb.sh verb that pipes that output into one `jq` program, which adds only `session` from `_wb_render_prefetch`'s pane scan. Session-settled (Jet, 2026-12-20, after a /ce-pov: "Where wb ls --json lives", option B).
- KTD2. PR state is cached in one file per task stem under `~/.local/state/wb/pr/`, holding `{number,url,state,checked_at}`. `wb ls --refresh-prs` looks up tasks that are doing, in review or have a live session, skips any entry younger than 5 minutes, and runs one `gh pr list --head <branch> --state all` per stale task, through `_wb_gh_pr_list`'s router. The picker's periodic reload and the status line start it in the background at most once per 5 minutes, using a stamp file. Session-settled (Jet, 2026-12-20: "PR state cache").
- KTD3. Coordinators are marked by the existing `coordinator` tag. No new field. Session-settled (Jet, 2026-12-20: "How coordinator tasks are marked").
- KTD4. A new `tool` event on PostToolUse runs in claude-notify-hook.sh. It sets `@claude_turn` and `@claude_working`, and it unsets `@claude_blocked` when that marker is `done` or `needs-input`. When the turn is already marked and nothing is blocked, it returns before taking the pane lock, because it runs on every tool call.
- KTD5. `done` (Stop) and `agent-stop` (SubagentStop) count the `background_tasks[]` entries in their input whose status is not finished, and store the count in `@claude_background` (unset at 0). The `done` marker is not set while the count is above 0. `tmux_claude_panes` adds a `background` status at rank 2, after the needs-input and done checks. The first step of U1 logs a real Stop payload and confirms the field names. If the field is missing, the fallback is `pgrep -P` on the pane's claude pid for live non-MCP children.
- KTD6. `session-start` stamps `@claude_hooks` with a short hash of the installed `hooks.json`. `tmux_claude_panes` compares it with the current hash, cached per render, and marks a mismatch or a missing stamp as stale. For a stale pane, a footer scan (`tmux_pane_awaiting_input`'s capture) that finds the running-turn line `… (Ns ·` gives `working`.
- KTD8. Both suites check the same track fixture (`tracks/fix.md` and `tracks/lane.md`, copied into wb-store's testdata), so the Go and bash track parsers can't drift apart silently.
- KTD7. The picker reads `wb ls --json` once per render and caches it as an associative array keyed by task file. It doesn't change the TSV row format. The state column is added inside `wb_format_for_display`, and the NAME column gives up the width.

### High-Level Technical Design

Directional only:

```
hooks ──> pane options (@claude_turn, @claude_agent_*, @claude_background, @claude_blocked, @claude_hooks)
                         │
tmux_claude_panes (lib.sh) ── status per pane ──┐
wb-store --json list ─┐                          ├─> wb ls --json ──> picker column + preview block
task files (awk)  ────┼──────────────────────────┤                └─> tmux status segment (current task)
PR cache files ───────┘                          │
```

## Implementation Units

- U1. Pane-state hook fixes
  - Goal: R8, R9, R10, so the session state is true before anything displays it.
  - Files: `scripts/.config/scripts/tmux/claude-notify-hook.sh`, `scripts/.config/scripts/tmux/lib.sh`, `claude/.claude/skills/session-hooks/hooks/hooks.json`, `scripts/.config/scripts/tmux/tests/claude-notify-hook.test.sh`, `scripts/.config/scripts/tmux/tests/lib-claude-panes.test.sh`, `scripts/.config/scripts/tmux/tests/session-hooks-plugin.test.sh`
  - Approach: first log one real Stop payload from a session that has a background `sleep`, to confirm `background_tasks[]`. Then build KTD4, KTD5 and KTD6 tests-first.
  - Test scenarios:
    - A `done` marker followed by a `tool` event reads `working`.
    - A `needs-input` marker followed by a `tool` event reads `working`.
    - A `tool` event when the turn is already marked makes no tmux writes.
    - A Stop with one running shell task reads `background`, with no `done` marker. A later Stop with an empty list goes to `done` (long turn) or `waiting`.
    - SubagentStop updates the count the same way.
    - No `@claude_hooks` stamp, or an old one, reads stale. A stale pane whose footer shows a running turn reads `working`.
    - A session-start with source `startup` clears `@claude_background`.
- U0. wb-store: task-file fields in `list` (repo `wb-store`, its own branch and PR, merged before the dotfiles PR)
  - Goal: the task-file half of R1 to R5.
  - Files: `internal/render/json.go` (`TaskSummary`), a new `internal/store/track.go` and its test, `internal/store/prcache.go` and its test, golden files under `internal/store/testdata/golden/`, README's JSON section
  - Test scenarios:
    - The Fix and Lane track fixtures give each stage's kind.
    - A plan reads none, drafted or approved at each boundary.
    - A `coordinator` tag gives true.
    - A PR cache file is read, and a missing or corrupt one gives null.
    - An unknown track gives null fields and a warning, not an error.
    - Existing goldens change only by the added fields.
- U2. `wb ls --json`
  - Goal: R1 to R7.
  - Files: `scripts/.config/scripts/tmux/wb.sh` (new `cmd_ls`, verb list, help), `scripts/.config/scripts/tmux/tests/wb-ls-json.test.sh`, `docs/guides/wb-ls-json.md`, `docs/wb-guide.md` (one link)
  - Approach: KTD1 and KTD2. Uses the store fixtures under `tests/fixtures` and a `WB_STORE_BIN` seam for a stub `wb-store`. Stubs the PR cache and the pane scan.
  - Test scenarios:
    - Fix and Lane tasks at each plan boundary give none, drafted and approved.
    - The `reviewed:` date comes through.
    - The PR comes from the cache. A missing cache gives null, and nothing calls gh.
    - A `coordinator` tag gives true.
    - A live session with each pane status maps to its `session.state`. Several panes take the most urgent.
    - A done task appears only with `--all`.
    - `schema_version` is 1.
    - `--refresh-prs` skips fresh entries and writes `unknown` when gh fails.
- U3. Picker and preview
  - Goal: R11, R12.
  - Files: `scripts/.config/scripts/tmux/wb.sh` (`_wb_render_prefetch`, `wb_format_for_display`, `wb_column_header`, `_preview`, `_track_line`), `scripts/.config/scripts/tmux/tests/wb-picker-rows.test.sh`, a new `scripts/.config/scripts/tmux/tests/wb-preview-state.test.sh`
  - Approach: KTD7. The preview block replaces `_track_line`'s single line with these lines: `Track` (with stage and waiting), `Plan`, `Review`, `PR`, `Session`, then Now and Handoff as today. Background: the busy label becomes `~ background`.
  - Test scenarios:
    - The column renders for a Fix task in build with a plan, review and PR.
    - A task with none of them renders without stray separators.
    - A coordinator row gets the colour code and the marker.
    - A non-task row keeps a blank column.
    - The preview block's lines are in order.
    - Rendering never calls gh.
- U4. tmux status segment
  - Goal: R13.
  - Files: new `scripts/.config/scripts/tmux/wb-status-task.sh`, `tmux/.config/tmux/tmux.conf` (status-right append, after the catppuccin load), `scripts/.config/scripts/tmux/tests/wb-status-task.test.sh`
  - Approach: the script takes the current session, reads its task file's frontmatter and the PR cache directly (no full `wb ls`, because it runs every 5 seconds), and starts the background PR refresh when it is due.
  - Test scenarios:
    - A Fix task in build with PR #263 ready prints `fix · build · #263 ready`.
    - A session with no task prints nothing.
    - A stop stage shows `waiting: you`.
    - A due refresh starts in the background and is stamped.

Sequencing: U0 (wb-store PR) and U1 in parallel. U2 after U0 merges, then U3 and U4.

## Verification Contract

- `bash scripts/.config/scripts/tmux/tests/<name>.test.sh` for each changed or new suite, then the repo's whole test run, the same one CI runs.
- `shellcheck` on the changed scripts.
- Hand check: open the picker with a session that runs `sleep 120` in the background and confirm it reads `background`. Restart one stale session and confirm the stale marker clears.

## Definition of Done

- U0 is one PR on the wb-store repo. U1 to U4 are one PR on jetnoli-sportable/dotfiles. Both are opened ready for review, and `go test ./...` and every shell suite above pass.
- `docs/guides/wb-ls-json.md` documents schema version 1.
- The four stale sessions found on 2026-12-20 show as stale until they restart.

## Risks & Dependencies

- The `background_tasks[]` field is taken from the docs, not seen. U1's first step settles it, and KTD5 names the fallback.
- The picker reloads every 3 seconds. `wb ls --json` must stay within the current about 0.4 seconds live-render budget. It makes one `wb-store` call (about 0.2 seconds) per render. If that is too slow, the picker reads a cached copy that is at most 3 seconds old.
- The PostToolUse hook runs on every tool call. Its fast path must not take the lock or fork tmux more than once.

## Sources / Research

- Dossier: `brief.md`, `debug-false-idle.md`, and `decisions/` (2026-12-20).
- `scripts/.config/scripts/tmux/lib.sh` (`tmux_claude_panes`, `claude_pane_live`); `claude-notify-hook.sh`; wb.sh `_wb_render_prefetch`, `wb_live_session_row`, `_track_line`, `_wb_gh_pr_list`.
- `wb-store --json list` schema: `~/code/wb-store/internal/render/json.go` (`TaskSummary`).
