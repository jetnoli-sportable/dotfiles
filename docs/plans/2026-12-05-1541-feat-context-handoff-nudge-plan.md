---
title: Context Hand-off Nudge - Plan
type: feat
date: 2026-12-05
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Context Hand-off Nudge - Plan

## Goal Capsule

- **Objective:** A long Claude session learns that its context is past 40% while there is still room to finish the current unit, commit and hand off with `/wb-continue`, and Jet sees the same signal on the status line and once in chat.
- **Means:** a hooks-only plugin whose PostToolUse hook adds a one-time reminder to the model's context, plus a one-time Stop notice to Jet (KTD1, KTD2).
- **Authority:** this plan, then the task file `dotfiles--context-handoff-nudge` and its dossier decisions.
- **Stop conditions:** stop and ask if any hook would block a tool call or a turn, or if the plugin needs an entry in `settings.recommended.json`.
- **Execution profile:** one branch (`context-handoff-nudge`), plain bash plus jq, tests in the repo's `*.test.sh` style.
- **Finishes and ships:** the build session commits and opens a draft PR. Merging is Jet's call.

---

## Product Contract

### Summary

Add a hook that tells the model once per session, in the middle of a turn, that context has passed 40% and it should finish the unit, commit and run `/wb-continue`. Show Jet the same notice once when a turn ends, and turn the status line's context figure yellow at 40%.

### Problem Frame

Build sessions fill their context window before they hand off. The round-3 `/ce-work` session on `wb-continue-fix-forward` peaked at 343K tokens (86% of the window) and was already past 40% before it edited a line. Whole-file reads, thinking and Bash output each added tens of thousands of tokens. Jet wants a hand-off once context passes 30–40%, and wants it enforced by a hook rather than an instruction, following the memory note "prefer hooks over instruction files".

### Requirements

**Model nudge**

- R1. When a tool call finishes and the session's cached `context_pct` is at or above the threshold, the model receives this reminder once per session: context is past the threshold, so finish the current unit, commit, then `/wb-continue` to carry on in a fresh session. The text also states the convention that `/ce-work` builds hand off at a unit boundary once past the threshold.
- R2. The threshold defaults to 40 and can be changed with an environment variable.
- R3. The hook never blocks, never forces a turn, and never fails a tool call. Any error exits 0 with no output.
- R4. The hook stays silent when the cache file is missing, unreadable, malformed or stale, or when the call comes from a subagent.

**Jet's notice**

- R5. When a turn ends with context at or above the threshold, Jet sees a one-time `systemMessage` with the same advice, sent independently of R1's marker.

**Status line**

- R6. The context percentage on the status line turns yellow at 40% and red at 85%. The 5h and weekly usage windows keep yellow at 60% and red at 85%.

**Wiring and proof**

- R7. The hooks are registered by a hooks-only plugin under `claude/.claude/skills/` and do not appear in `settings.recommended.json`.
- R8. Tests in `scripts/.config/scripts/tmux/tests/` cover R1–R7.

### Key Decisions

- **The model nudge fires from PostToolUse, not Stop.** (session-settled: user-approved — chosen over a Stop hook injecting to the model: per the Claude Code hooks docs, Stop's `decision: "block"` and `additionalContext` both force another turn, and a Stop hook fires only after a long turn has already overrun.) Governs R1, R3, R5.
- **The hooks are wired as a hooks-only plugin.** (session-settled: user-approved — chosen over adding them to `settings.recommended.json`, which Jet merges by hand, so the hook might never run.) Governs R7.
- **No reading cap.** Limiting reads to grep plus ranges of 80 lines or fewer stays advice, not a hook. Jet rejected enforcing it on 2026-12-05.

### Scope Boundaries

- Not blocking the turn, forcing a restart, or launching `/wb-continue` automatically.
- Not trimming skill prose. The `skills-hot-path-trim` task owns that.
- Not changing the 5h and weekly usage thresholds.
- Considered and not built: firing again after `/compact` lowers context. A compacted session already has room, and a second nudge would need a reset rule. Revisit if compacted sessions are seen running past 40% again without a hand-off.
- Considered and not built: a second, firmer reminder at a higher figure such as 70%. The task asks for one reminder per session. Revisit if sessions that got the 40% reminder still run past 80% without handing off.
- Considered and not built: staying silent outside wb task panes, where `/wb-continue` stops with "no `@task`". The task asks for the reminder in every session, and that failure is immediate and visible. Revisit if plain sessions find the reminder noisy.
- Considered and not built: nudging subagents. A subagent's context is not the session's, and the statusline cache is keyed by the parent session.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **One script with two verbs, wired by a hooks-only plugin.** `context-nudge-hook.sh` takes `post-tool-use` and `stop` verbs, like `wb-continue-hook.sh`. The plugin lives at `claude/.claude/skills/context-nudge-hook/`, and its command path defaults to `$HOME/.config/scripts/tmux` with a `CONTEXT_NUDGE_BIN` override for tests, mirroring `WB_CONTINUE_BIN`. (session-settled: user-approved — chosen over `settings.recommended.json` registration: that file is merged by hand.)
- KTD2. **The model hears it through PostToolUse `additionalContext`.** Output is `{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":…}}`. That reaches Claude next to the tool result without forcing a turn. Stop returns only `{"systemMessage":…}`, which is shown to Jet, not to the model. (session-settled: user-approved — chosen over a Stop hook injecting to the model, which forces a continuation.)
- KTD3. **Read the statusline cache, not the transcript.** Hook input has no context-usage field. `statusline.sh` already writes `context_pct` and `ts` to `${CLAUDE_STATUS_CACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/claude-status}/<session_id>.json`. The hook validates `session_id` against `^[A-Za-z0-9-]+$` (the cache writer's own rule) before building the path.
- KTD4. **Treat the cache as stale after 300 seconds.** A value older than that, measured against the cache's `ts`, is ignored. `CLAUDE_CONTEXT_NUDGE_MAX_AGE` overrides it. This stops a figure from before a `/compact` from firing the nudge.
- KTD5. **Two per-session markers under XDG state.** `${XDG_STATE_HOME:-$HOME/.local/state}/claude/context-nudge/<session_id>.model` and `.user` are created only after the matching output is printed, so R1 and R5 each fire once and independently. A marker that can't be written still lets the output through, because a repeat beats a crash (R3).
- KTD6. **Threshold variable `CLAUDE_CONTEXT_NUDGE_PCT`, default 40.** A non-integer value falls back to 40. `context_pct` is a float in the cache, so it is floored before the comparison.
- KTD7. **Status line: context gets its own thresholds.** `traffic()` takes optional warn and crit arguments. The context call passes 40/85, and the usage windows keep the 60/85 default.

### High-Level Technical Design

```mermaid
flowchart TB
  SL[statusline.sh renders] -->|writes context_pct, ts| C[(claude-status/SID.json)]
  PTU[PostToolUse event] --> H[context-nudge-hook.sh post-tool-use]
  ST[Stop event] --> H2[context-nudge-hook.sh stop]
  H --> G{subagent? cache fresh? pct >= threshold? marker absent?}
  H2 --> G
  C --> G
  G -->|no| X[exit 0, no output]
  G -->|yes, post-tool-use| A[additionalContext to model, touch SID.model]
  G -->|yes, stop| M[systemMessage to Jet, touch SID.user]
```

---

## Implementation Units

### U1. Context nudge hook script

- **Goal:** the hook logic for both events.
- **Requirements:** R1–R5. KTD2–KTD6.
- **Dependencies:** none.
- **Files:** `scripts/.config/scripts/tmux/context-nudge-hook.sh` (new), `scripts/.config/scripts/tmux/tests/context-nudge-hook.test.sh` (new).
- **Approach:**
  1. Read the payload from stdin. Exit 0 quietly if `jq` is missing, the verb is unknown, `agent_id` is present, or `session_id` fails the KTD3 pattern.
  2. Exit if the verb's marker exists, before reading the cache.
  3. Read `context_pct` and `ts` from the cache. Exit on a missing file, bad JSON, non-numeric values or a stale `ts` (KTD4).
  4. Compare the floored percentage with the threshold (KTD6), then print the verb's JSON (KTD2) and touch its marker (KTD5).
  - One message function builds the advice text, so R1 and R5 read the same.
  - Every path ends in exit 0, and stderr is discarded.
- **Patterns to follow:** `review-stamp-hook.sh` (never blocks, exits 0 on anything unknown), the `wb-continue-hook.sh` verb dispatch, and the `claude-notify-hook.sh` `XDG_STATE_HOME` path.
- **Test scenarios:** each runs against a temp `CLAUDE_STATUS_CACHE_DIR` and `XDG_STATE_HOME`.
  - At 41% with a fresh cache, `post-tool-use` prints valid JSON with `hookEventName` `PostToolUse`, and the `additionalContext` names the threshold and `/wb-continue`.
  - A second `post-tool-use` in the same session prints nothing.
  - At exactly 40%, it fires.
  - At 39.9%, it is silent, and no marker is written.
  - With `CLAUDE_CONTEXT_NUDGE_PCT=30`, 35% fires. With `abc`, 35% is silent and 45% fires.
  - A missing cache, malformed JSON, a non-numeric `context_pct`, or a `ts` 400 seconds old each gives no output and exit 0.
  - A payload with `agent_id` gives no output.
  - A `session_id` of `../x` gives no output, and nothing is written outside the temp dirs.
  - At 50%, `stop` prints `systemMessage` only, with no `decision` and no `hookSpecificOutput`. A second `stop` prints nothing.
  - The markers are independent: after `post-tool-use` has fired, `stop` still fires once, and the reverse also holds.
  - With a read-only state dir, the output still prints and the exit code is 0.
  - An unknown verb or empty stdin exits 0 with no output.
- **Verification:** the test file passes, and `shellcheck` is clean on the script.

### U2. Hooks-only plugin

- **Goal:** register U1 for PostToolUse and Stop.
- **Requirements:** R7. KTD1.
- **Dependencies:** U1.
- **Files:** `claude/.claude/skills/context-nudge-hook/.claude-plugin/plugin.json` (new), `claude/.claude/skills/context-nudge-hook/hooks/hooks.json` (new), `scripts/.config/scripts/tmux/tests/context-nudge-hook-plugin.test.sh` (new), `claude/README.md`.
- **Approach:** copy the `wb-continue-hook` plugin layout.
  - PostToolUse with no matcher, so it runs after every tool.
  - Stop as the second hook, with timeout 5 on each.
  - No SubagentStop, and no SKILL.md in the plugin directory.
  - Add one bullet to the README's Tracked list. It notes that the hook must not be copied into `settings.recommended.json`.
- **Patterns to follow:** `claude/.claude/skills/wb-continue-hook/` and `tests/wb-continue-hook-plugin.test.sh`.
- **Test scenarios:**
  - `plugin.json` parses, its name is `context-nudge-hook`, and its keys are only name, description and author.
  - `hooks.json` has exactly the `PostToolUse` and `Stop` keys, one entry each, both synchronous with timeout 5.
  - Each command, with `CONTEXT_NUDGE_BIN` pointed at the repo's scripts, resolves to an executable script and to a verb the script accepts.
  - `settings.recommended.json` contains no `context-nudge-hook` command.
- **Verification:** the plugin test passes, and `stow-check.sh` reports the new files linked after `stow --no-folding`.

### U3. Status line context colour at 40%

- **Goal:** the context figure warns at 40% (R6).
- **Requirements:** R6. KTD7.
- **Dependencies:** none.
- **Files:** `claude/.claude/statusline.sh`, `scripts/.config/scripts/tmux/tests/statusline.test.sh`.
- **Approach:** give `traffic()` optional warn and crit arguments that default to 60 and 85. The context call passes 40 and 85. Update the comment above it.
- **Patterns to follow:** the existing traffic-light assertion in `statusline.test.sh`.
- **Test scenarios:**
  - Context at 39% renders green.
  - Context at 40% renders yellow (`38;2;223;142;29`).
  - Context at 85% renders red.
  - A 5h window at 45% still renders green, and at 60% yellow.
  - All existing statusline assertions still pass.
- **Verification:** `statusline.test.sh` passes.

---

## Verification Contract

| Check | Command | Proves |
|---|---|---|
| Hook behaviour | `bash scripts/.config/scripts/tmux/tests/context-nudge-hook.test.sh` | R1–R5 |
| Plugin wiring | `bash scripts/.config/scripts/tmux/tests/context-nudge-hook-plugin.test.sh` | R7 |
| Status line | `bash scripts/.config/scripts/tmux/tests/statusline.test.sh` | R6 |
| Lint | `shellcheck` on the new and changed scripts | style gate |
| Stow | `stow --no-folding -t "$HOME" claude scripts` then `stow-check.sh` | R7 lands live |
| Live smoke | launch `CLAUDE_CONTEXT_NUDGE_PCT=1 claude` (hooks inherit the launch environment, so exporting it from a tool call does nothing). Let the status line render, run one tool, and see the reminder arrive once. End the turn and see the notice once. Repeat with a subagent's tool call first, and confirm the main model still gets the reminder | R1, R4, R5 end to end |

---

## Definition of Done

- All three test files pass, and `shellcheck` is clean.
- The live smoke run shows one model reminder and one notice for Jet per session.
- The plugin is stowed and loads as `context-nudge-hook@skills-dir` after a session restart.
- The diff contains no experimental code from abandoned attempts.
- A draft PR is open against `development`.
