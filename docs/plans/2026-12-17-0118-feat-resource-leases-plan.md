---
title: Resource leases v0, a queue for test runs and other shared resources - Plan
type: feat
date: 2026-12-17
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Resource leases v0, a queue for test runs and other shared resources - Plan

## Goal Capsule

- **Objective:** agent sessions on Jet's machine can no longer exhaust its memory or collide over a one-at-a-time resource by running heavy commands at once. At most the configured number of test runs execute together, each within a memory and time cap. Jet can see who holds and who waits, and can stop any run.
- **Means:** a `wb lease` verb that holds one of N `flock` slots and runs the command as a capped, named systemd unit; a PreToolUse hook routes agents' test commands through it (KTD1, KTD2, KTD6).
- **Authority:** the brief (`~/code/tasks/dossiers/dotfiles--resource-leases/brief.md`) and the task's in-force decisions (`dossiers/dotfiles--resource-leases/decisions/`, newest per title) win over this plan. This plan wins over unit-level choices.
- **Stop conditions:** U1's spike shows that neither the rewrite nor the block-and-redirect fallback works without a permission prompt in auto mode (stop and ask Jet; KTD6); a design choice comes up that the decisions don't cover; the same check fails twice after a fix.
- **Execution profile:** test-first per unit. Fix track: one branch (`resource-leases`), one draft PR. Merge is Jet's.

---

## Product Contract

### Summary

Add `wb lease <resource> -- <cmd>`, `wb leases` and `wb lease cancel`, with resources declared in a local `~/.config/wb/leases.conf` and a built-in `unit-tests` default. A new Bash PreToolUse hook rewrites agents' `go test`, `pytest` and `make test` calls to go through `wb lease unit-tests`. The rewritten call runs in the foreground when a slot is free and in the background when none is.

### Problem Frame

Several agent sessions share one machine (30 GB RAM, 22 cores). On 14 Dec one agent's `go test` reached 6.5G, and systemd-oomd killed gnome-shell and two agents. PR #245 capped Go at `-p=4` and set gnome-shell to oomd `avoid`, but concurrent runs from several sessions still add up. Separately, two sessions both wanted to run a replay (a work-repo command that can run only once at a time) and one blocked the other. Jet has no single place to see which resources are held and requested.

### Requirements

**Queue and caps**

- R1. `wb lease <resource> -- <cmd>` runs the command at once when a slot is free, or waits until one frees; at most the resource's slot count (default 2 for `unit-tests`) runs at once across all sessions.
- R2. Each leased run is a named systemd unit with a memory cap (default 8G, no swap) and a run-time limit (default 30 min). A capped or timed-out run reports why in plain words, and the command's exit code passes through.
- R3. A killed holder frees its slot by itself. Killing an agent session stops its leased runs. A slot stays held until its run is dead.
- R4. A nested lease for a resource already held runs straight through.

**Agent routing**

- R5. An agent's `go test`, `pytest` or `make test`, alone or inside a chained command, goes through `wb lease unit-tests` with no agent action.
- R6. Commands that only mention a test command (a commit message, a grep, a heredoc body) are not leased, and an unclear match is left alone.
- R7. When a slot is free and no one is waiting, the rewritten call runs in the foreground with its output inline; otherwise it runs in the background and the agent is told it was queued.

**View and control**

- R8. `wb leases` shows, per resource, what holds each slot (session, command, start time) and who waits, with the cancel command beside each run and each waiter.
- R9. `wb lease cancel <id>` stops a run or a waiter and frees its slot.

**Configuration and install**

- R10. Resources come from `~/.config/wb/leases.conf`. dotfiles ships only the mechanism and the `unit-tests` default, and a missing conf falls back to that default.
- R11. The hook ships as an entry in `claude/.claude/settings.recommended.json`, documented beside the other hooks. There is no `Bash(wb lease *)` allow rule.

### Key Decisions

All from the task's in-force decisions (Jet, 16-17 Dec 2026, after three independent plan reviews). Each governs the requirements named.

- **Agents only; Jet's terminal is never gated.** Governs R5.
- **Resources live in an uncommitted local conf.** dotfiles is going public and replays are work-specific. Governs R10.
- **The hook rewrites; it never blocks.** No `permissionDecision`, so normal permission checks still apply. The one exception is the fallback in "First build step": if U1 shows the rewrite fails in auto mode, the hook denies and names the `wb lease` command to rerun. Governs R5, R7, R11.
- **Cancel is in v0.** "Surely cancelling should be in v0 otherwise there is no safety net?" Governs R9.
- **No strict arrival order.** Slot polling, with ordering added only if starvation shows up. Governs R1, R8.

### Scope Boundaries

- Not doing: strict arrival order, reordering the queue, live slot-count changes, a picker tab.
- Not doing: gating Jet's own terminal. Tests run inside Docker stay outside every cap (a known limit, stated in the docs).
- Not doing: a `Bash(wb lease *)` allow rule (it would approve anything behind the wrapper).
- Considered and not built: a check of every chained form (`python -m pytest`, `uv run pytest`, `npm test`); `leases.conf` `match=` covers them when needed.
- Known limit: an agent scope kept alive by an orphaned child (`wl-copy`, `gopls`) keeps its leased runs going until RuntimeMaxSec. `wb lease cancel` is the remedy, and U7 documents it.
- Considered and not built: a time limit on a foreground call that loses the race for a slot. The Bash tool's own timeout ends it, the trap cleans up, and the retry goes to the background. It would change if agents stall on it in use.

### Deferred to Follow-Up Work

- A picker tab for the view, and reorder or live slot changes.
- A `replay` resource line in Jet's local conf, once U1 shows how the replay collision happened.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Slots are `flock`ed files; no tickets.** N lock files per resource under `${XDG_RUNTIME_DIR:-/tmp}/wb-leases/<resource>/` (mode 0700). A waiter polls `flock -n` over them every 1-2 s with jitter. The kernel frees a lock when its holder dies, so there is no stale state to clean. Open slot files with `<>`, never `>` (truncate-before-lock hazard, `wb-locks.sh`). Holder info lives in a separate file written by tmp+rename, and the lock fd is closed in the child so daemons a test spawns can't hold the slot. A slot whose lock is free still counts as held while the unit named in its info file is active, so a wrapper killed with SIGKILL doesn't free its slot early (R3).
- KTD2. **Each run is a `systemd-run --user --scope` unit.** Unit name `wb-lease-<resource>-<session>-<pid>`, sanitised to `[A-Za-z0-9_-]`. Properties: `MemoryMax`, `MemorySwapMax=0`, `RuntimeMaxSec`, `TimeoutStopSec=10s`, `OOMPolicy=stop`, and `BindsTo=`/`After=` the agent's scope from `/proc/self/cgroup` (or from `WB_AGENT_SCOPE` when nested). No `--collect`: after the main process exits, `wb lease` stops the unit (killing any leftover daemons), reads `Result` (`timeout`, `oom-kill`), prints the plain message, then runs `reset-failed`. Checked live on systemd 255, 2026-12-17: timeout gives exit 143 and `Result=timeout`; OOM gives 137 and `Result=oom-kill`; a bound scope exits 143 when its agent scope stops.
- KTD3. **The slot is held until the unit is dead.** `wb lease` traps TERM, HUP and INT, stops its unit, then exits. A foreground call that loses the race just waits; the Bash tool's timeout ends it if needed.
- KTD4. **One command splitter, shared.** Move risky-command-guard's quote and heredoc processing and segment split into `scripts/.config/scripts/tmux/lib-cmd-split.sh`, wrapped in one function. It still exposes the state the guard reads later (`filtered`, `main_text`, `tmux_spans`, the rewritten `cmd`), and it marks each segment as top-level or lifted from quoted code (`bash -c`, `ssh`, `watch`, `eval` bodies). Both the guard and the lease hook source it via their own resolved path (`readlink -f`), because scripts are stowed file by file and a sibling only resolves after a re-stow. The guard's output stays byte-identical, and `tests/risky-command-guard.test.sh` is the net.
- KTD5. **The hook wraps the whole command, never splices.** The rewrite is `<abs path>/wb.sh lease <resource> --cmd-stdin` with the original text in a quoted heredoc under a random delimiter that doesn't occur in it; `wb lease` runs it with `bash -c`. Nothing is re-quoted, and `wb.sh` is called by path because `wb` is a zsh alias that `bash -c` can't see. (A hook can't set an env var, so the decision's env-var form is not possible; the heredoc keeps its "never re-quoted" intent.) `updatedInput` carries every original field (`timeout`, `description`, an agent's own `run_in_background: true`). The hook prefilters by substring so most calls exit in milliseconds (pattern: `haircut-gate-hook.sh`). It fails open on any error, and it emits no `permissionDecision` except in the KTD6 fallback.
- KTD6. **The spike decides rewrite or block-and-redirect.** The docs say permission rules run against the rewritten input, and that in auto mode a rewritten call can still be denied because the classifier reviewed the input Claude wrote. If the spike shows rewritten calls denied or prompting in auto mode, switch to the fallback the in-force "First build step" decision approves: deny, naming the exact `wb lease` command to rerun in the background. If the fallback prompts too, stop and ask Jet.
- KTD7. **A local conf with a test override.** `leases.conf` has one line per resource: `<resource> slots=<n> mem=<size> max=<minutes> match=<phrase>[,<phrase>...]`. It mirrors `wb-done-sweep.sh`'s built-in-then-local shape with a `WB_LEASES_CONF` override, so tests never read Jet's file. Bad lines are skipped with a warning on stderr. The hook and `wb lease` share the parser.
- KTD8. **`wb-lease.sh` is a lazy-sourced module.** A `lease|leases)` dispatch arm in `wb.sh` sources it, following `wb-continue.sh` and `wb-decide.sh`, so a merge before a re-stow can't break other verbs.

### High-Level Technical Design

Lifecycle of one leased run:

```mermaid
stateDiagram-v2
  [*] --> Hook: agent Bash call
  Hook --> Untouched: no match, unclear, already leased
  Hook --> Foreground: match, a slot free and no waiter
  Hook --> Background: match, no slot free or a waiter queued
  Foreground --> Waiting: lost the race
  Background --> Waiting
  Foreground --> Running: slot locked
  Waiting --> Running: slot locked
  Waiting --> [*]: cancelled or agent ended
  Running --> Done: command exits
  Running --> Stopped: timeout, OOM, cancel, agent scope ends
  Done --> [*]: exit code passes through
  Stopped --> [*]: plain reason printed
```

Process layout while running:

```mermaid
flowchart TB
  A[agent scope wb-agent-...scope] --> W[wb lease: holds slot lock, traps signals]
  W -->|systemd-run --scope| U[wb-lease-unit-tests-...scope: MemoryMax, RuntimeMaxSec]
  A -. BindsTo .-> U
  W -->|after exit| R[stop unit, read Result, print reason, reset-failed, release lock]
```

### Assumptions

- `updatedInput` and `run_in_background` hold up in auto mode with several Bash calls in one response and inside subagents. U1 tests this first.
- A Bash tool call runs inside the agent's own scope, so `/proc/self/cgroup` names it. Checked 2026-12-17 from this session.
- The replay collision needs a lease rather than serializing itself. U1 checks this.

### Sequencing

U1 first: its result picks KTD6's branch before any hook code. U2 and U3 have no dependency on each other. U4 needs U3. U5 needs U4. U6 needs U1, U2 and U3. U7 lands last.

---

## Implementation Units

### U1. Spike: hook rewrite in auto mode, and the replay collision

**Goal:** settle KTD6 before building the hook, and find out how the replay collision happened.

**Requirements:** R5, R7, R11

**Dependencies:** none

**Files:**
- `~/code/tasks/dossiers/dotfiles--resource-leases/spike-hook-rewrite.md` (results; outside the repo)
- a throwaway hook script and settings entry in scratch; nothing committed

**Approach:**
1. Register a throwaway PreToolUse Bash hook that rewrites `echo spike-*` into a wrapped command, sets `run_in_background` on alternate calls, and logs what it saw.
2. In a fresh auto-mode session, check: one call; two Bash calls in one response; a call inside a subagent; that a rewritten call is not prompted or denied; that the guard's `ask`/`deny` on the original command still wins.
3. Read the work repo's replay command and Jet's account of the collision. Record whether replay already serializes itself.
4. Measure the peak memory of the work repo's heaviest `make test` / `go test ./...` under the current `-p=4`. If it is above the 8G default, stop and ask Jet for the `mem` and `slots` values; `slots` x `mem` plus room for the desktop and agents must fit in 30 GB.
5. Write the result, choose KTD6's branch, and record it with `wb decision --default`. If both branches prompt, stop and ask Jet.

**Test expectation:** none -- a spike; its output is a recorded decision.

**Verification:** the dossier file names each case with what happened, and records the measured peak; a decision records the branch taken.

### U2. Shared command splitter

**Goal:** the guard and the lease hook split commands with the same code (KTD4).

**Requirements:** R6

**Dependencies:** none

**Files:**
- `scripts/.config/scripts/tmux/lib-cmd-split.sh` (new)
- `scripts/.config/scripts/tmux/risky-command-guard.sh`
- `scripts/.config/scripts/tmux/tests/lib-cmd-split.test.sh` (new)
- `.githooks/pre-commit` (suite regex covers the lib)

**Approach:**
1. Move the wrapper tables, `strip_prefixes`, `first_word`, the quote and heredoc functions and the top-level split into one function that fills a `segments` array.
2. The guard sources the lib from its `readlink -f` directory. If the lib is missing it fails open with a stderr line, as it does for missing `jq`.
3. Make the guard test's `GUARD=<copy>` override still work, or drop it if nothing uses it.

**Execution note:** run `tests/risky-command-guard.test.sh` before and after the move; its output must not change.

**Patterns to follow:** `haircut-gate-hook.sh` sourcing `lib-review-target.sh`.

**Test scenarios:**
- `cd x && go test ./... | tee log` gives three segments whose first words are `cd`, `go`, `tee`.
- `git commit -m "fix go test"` gives one segment with first word `git`.
- A heredoc body containing `go test` produces no `go` segment.
- `timeout 60 nice FOO=1 go test` gives first word `go` after prefixes.
- `do go test` inside a `for` loop gives first word `go`.
- `ssh host 'go test'` and `bash -c "go test"`: the `go` segment is marked as lifted, not top-level.
- The full guard suite passes unchanged.

**Verification:** both suites pass, and the guard runs from `~/.config/scripts/tmux` with the lib not yet stowed.

### U3. `leases.conf` parsing and the state directory

**Goal:** one parser and one state-dir helper that `wb lease`, `wb leases` and the hook share (KTD7).

**Requirements:** R10

**Dependencies:** none

**Files:**
- `scripts/.config/scripts/tmux/wb-lease.sh` (new; conf and state-dir parts)
- `scripts/.config/scripts/tmux/tests/wb-lease-conf.test.sh` (new)

**Approach:** parse into per-resource fields; apply the built-in `unit-tests slots=2 mem=8G max=30 match=go test,pytest,make test` when the file or that line is missing or invalid; validate resource names as safe file and unit names.

**Patterns to follow:** `wb-done-sweep.sh` lines 11-19 (built-in then `~/.config/wb/`, env overrides).

**Test scenarios:**
- No file: only `unit-tests`, with the defaults.
- A file with only `replay slots=1`: `replay` plus the default `unit-tests`.
- `slots=0`, `slots=x`, `mem=8GB`, an unknown key, a duplicate line, CRLF line endings, a comment-only file: the bad line is skipped with one stderr warning and the rest loads.
- A resource name with `/` or spaces is rejected.
- `WB_LEASES_CONF` set: the real `~/.config/wb/leases.conf` is never read.

**Verification:** the suite passes and prints nothing on stdout for warnings.

### U4. `wb lease`: acquire, run capped, report, release

**Goal:** the verb itself (R1-R4) per KTD1, KTD2, KTD3.

**Requirements:** R1, R2, R3, R4

**Dependencies:** U3

**Files:**
- `scripts/.config/scripts/tmux/wb-lease.sh`
- `scripts/.config/scripts/tmux/wb.sh` (dispatch arm and help header, KTD8)
- `zsh/.zshrc` (agent wrapper unsets `WB_LEASE_HELD`)
- `scripts/.config/scripts/tmux/tests/wb-lease.test.sh` (new)
- `scripts/.config/scripts/tmux/tests/wb-claude-wrapper.test.sh`

**Approach:**
1. Skip straight to running when the resource is in `WB_LEASE_HELD` (a comma list).
2. Try each slot with `flock -n`, skipping a slot whose info file names a unit that is still active. If none is free, write a waiter marker (pid, session, command, time) and poll with jitter.
3. On acquire: write the info file, export `WB_LEASE_HELD` and `WB_AGENT_SCOPE`, start the unit with the lock fd closed, and wait for it with signal traps set. With `--cmd-stdin`, read the command from stdin and run it with `bash -c`.
4. After the main process exits: stop the unit, read `Result`, print the reason line, `reset-failed`, and exit with the command's code.
5. If `systemd-run` fails, run the command in the held slot without caps and warn.

**Execution note:** test-first with a `systemd-run` stub on PATH that logs its argv and runs the command after the flags (bare names like `go`, not only absolute paths). Then run a few real-systemd checks on this machine, skipped when `systemctl --user` is unusable.

**Patterns to follow:** `tests/wb-claude-wrapper.test.sh` (systemd-run stub, real-scope skip), `lib.sh` `claude_pane_lock` (`XDG_RUNTIME_DIR` fallback).

**Test scenarios:**
- Three parallel `wb lease unit-tests -- sleep 2` with `slots=2`: two start at once, the third starts after one ends.
- Kill -9 a holder's wrapper while its unit runs: a waiter does not take the slot until the unit is dead, then takes it within about 2 s.
- The stub's argv has `MemoryMax=8G`, `MemorySwapMax=0`, `RuntimeMaxSec=1800`, `TimeoutStopSec=10s`, `OOMPolicy=stop`, and `BindsTo=` the scope named in a fake cgroup file.
- No `wb-agent-*` scope in the cgroup: no `BindsTo=`.
- Nested `wb lease unit-tests` inside a held run: no second slot, no second unit.
- SIGTERM to the wrapper: the stub unit is stopped, then the lock is freed and the marker removed.
- Exit code 3 from the command comes back as 3.
- Real systemd: `max` of a few seconds gives the timeout message and exit 143; a small `mem` cap with a memory hog gives the memory message and 137; the name is free afterwards.
- `systemd-run` missing: the command runs with a warning.
- A daemon the command leaves behind is dead once `wb lease` exits, and does not keep the slot.
- `--cmd-stdin` runs the text it reads exactly, for quotes, `$(...)`, newlines and a 100 KB command.
- The agent wrapper test asserts `WB_LEASE_HELD` is unset in the launched agent.

**Verification:** the suite passes in Docker (stubbed) and locally (real-systemd cases run).

### U5. `wb leases` and `wb lease cancel`

**Goal:** Jet sees holders and waiters and can stop either (R8, R9).

**Requirements:** R8, R9

**Dependencies:** U4

**Files:**
- `scripts/.config/scripts/tmux/wb-lease.sh`
- `scripts/.config/scripts/tmux/tests/wb-lease.test.sh`

**Approach:**
1. `wb leases`: per resource, each slot whose lock is held shows session, the command's first line (truncated), start time and elapsed, and `wb lease cancel <unit>`.
2. Waiters show "waiting since" with `wb lease cancel wait-<pid>`. Markers whose pid is gone are dropped.
3. A closing line says when the hook is missing from `~/.claude/settings.json`.
4. `cancel` accepts only `wb-lease-*` names or `wait-<pid>` ids with a live marker, and the stopped run prints the cancelled message.

**Test scenarios:**
- No state dir: "no leases" and exit 0.
- Two held and two waiting: both runs and both waiters, each with its cancel command.
- Info file present but lock free: not shown as held.
- Lock held, info not yet written: shown as held with "starting".
- A waiter marker from a dead pid: not shown.
- A multi-line command: shown as its first line only.
- `cancel wb-agent-x.scope`, `cancel 'wb-lease-*'` and an unknown id: refused with a clear message, exit non-zero.
- `cancel wait-<pid>`: the waiter exits and its marker is gone.
- Cancel a running lease: the holder prints the cancelled message.
- Settings without the hook: the closing line names it.

**Verification:** the suite passes.

### U6. The lease hook

**Goal:** agents' test commands go through `wb lease` with no agent action (R5-R7), in the branch U1 chose.

**Requirements:** R5, R6, R7

**Dependencies:** U1, U2, U3

**Files:**
- `scripts/.config/scripts/tmux/lease-hook.sh` (new)
- `scripts/.config/scripts/tmux/tests/lease-hook.test.sh` (new)
- `scripts/.config/scripts/tmux/tests/fixtures/hook-payloads/PreToolUse-Bash.json` (new captured payload)

**Approach:**
1. Prefilter: exit at once unless the command contains a match word from the conf.
2. Split with U2's lib and match a resource on the first words of top-level segments only. A self-backgrounded (`&`), `eval` or unparsable command, `wb lease`/`wb.sh lease`, or `WB_LEASE_HELD` in the hook's env exits with no output.
3. Probe the slots (lock free and no waiter).
4. Emit `updatedInput` per KTD5: the wrapped command, `run_in_background: true` when no slot is free or a waiter is queued, and `additionalContext` saying it was queued and, when the command has a `cd` or `source`, that it does not carry over.
5. In the fallback branch, emit a deny whose reason is the exact `wb lease` command to rerun in the background.

**Patterns to follow:** `haircut-gate-hook.sh` (prefilter, fail open, `WB_SH` override); `tests/risky-command-guard.test.sh` (`decide`/`expect` helpers on stdin JSON).

**Test scenarios:**
- `go test ./...`, `pytest -x`, `make test` with free slots: rewritten, no `run_in_background`, no `permissionDecision`.
- The same with every slot held: `run_in_background: true` and the queued context.
- One slot free but a waiter queued: background.
- An agent's own `run_in_background: true`: stays true; `timeout` and `description` kept.
- `cd x && go test ./... | tee log`: the whole command is wrapped once, and the context mentions the `cd`.
- The wrapped command, run through a stub `wb.sh`, reproduces the original byte for byte for quotes, `$(...)`, newlines, a line equal to a likely delimiter, and a 100 KB command.
- The emitted command calls `wb.sh` by absolute path and has no bare `wb ` word.
- `ssh host 'go test'`, `watch go test`, `bash -c "go test"`: no output (lifted, so unclear).
- `git commit -m "fix go test"`, `grep -r 'go test' .`, `echo pytest`, a heredoc body with `go test`: no output.
- `go test ./... &`, `eval "$X"`, an unterminated quote: no output.
- `wb lease unit-tests -- go test`, and `WB_LEASE_HELD=unit-tests` in the hook env: no output.
- A missing or malformed conf, unparsable stdin, an unset `XDG_RUNTIME_DIR`: exit 0, no stdout, under 1 s.
- A non-matching command finishes under 50 ms (prefilter).

**Verification:** the suite passes, and a live agent call in a scratch repo runs `go test` through a lease (shown by `wb leases` while it runs).

### U7. Install entry, docs and gates

**Goal:** the hook can be installed the documented way and is checked by the repo's own tests (R11).

**Requirements:** R10, R11

**Dependencies:** U2, U4, U5, U6

**Files:**
- `claude/.claude/settings.recommended.json` (third Bash PreToolUse entry, after the guard)
- `claude/README.md` (hook bullet, mentioning `updatedInput` and the no-allow-rule rule)
- `scripts/.config/scripts/tmux/tests/settings-deny-rules.test.sh` (hook-registration row)
- `.githooks/pre-commit` (suites for the lib and the hook)
- `docs/wb-guide.md` (a "Resource leases" subsection under "Session memory isolation": verbs, `leases.conf` format, env vars, `wb-lease-*` in the orphan-scope listing, the Docker and orphaned-agent-scope known limits)
- `docs/INDEX.md` (rebuilt with `docgen.sh index`)

**Approach:** each new script gets a one-line first comment for its INDEX row. The PR description says the new files need a re-stow.

**Test scenarios:**
- The settings test fails without the new registration row and passes with it.
- `wb help` lists `wb lease` and `wb leases` (`tests/wb-help.test.sh`).

**Verification:** both suites pass, and `shellcheck` is clean on every changed script.

---

## Verification Contract

| Suite | Covers |
|---|---|
| `scripts/.config/scripts/tmux/tests/risky-command-guard.test.sh` (about 40 s) | U2, no change in guard behaviour |
| `scripts/.config/scripts/tmux/tests/lib-cmd-split.test.sh` | U2 |
| `scripts/.config/scripts/tmux/tests/wb-lease-conf.test.sh` | U3 |
| `scripts/.config/scripts/tmux/tests/wb-lease.test.sh` | U4, U5 (real-systemd cases run locally, skipped in Docker) |
| `scripts/.config/scripts/tmux/tests/wb-claude-wrapper.test.sh` | U4 wrapper change |
| `scripts/.config/scripts/tmux/tests/lease-hook.test.sh` | U6 |
| `scripts/.config/scripts/tmux/tests/settings-deny-rules.test.sh`, `wb-help.test.sh` | U7 |

Run each suite on its own, one after another, never in parallel. `shellcheck` on the changed scripts stays clean.

Manual check on this machine: with the hook installed, an agent's `go test` in a scratch Go module shows under `wb leases` while it runs. A third concurrent call goes to the background. `wb lease cancel` stops a run and frees its slot.

## Definition of Done

- Every suite above passes on the branch tip.
- U1's result, including the measured test peak, is recorded in the dossier and as a decision, and U6 follows the branch it chose.
- Each R1-R11 is covered by a unit's tests or the manual check.
- No spike or abandoned-attempt code is left in the diff.
- The PR description names the re-stow step and the settings merge Jet does by hand.
