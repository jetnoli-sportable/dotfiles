---
title: Reader lens stage 1 - Plan
type: feat
date: 2026-12-17
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Reader lens stage 1 - Plan

## Goal Capsule

- **Objective:** Jet can follow the end of a reply without asking what it means. A closing ask stays short enough to answer in chat, a code-review report ends in a plain summary of what to do, and when Jet does ask "what is X?", the answer comes back short and in a fixed shape.
- **Means:** one script, `reader-lens.py`, run from two reply-log plugin hooks (turn end and prompt submit), with no model call (KTD1).
- **Authority:** this plan, then the bakeoff winner (`winner.md` in the task store's `dossiers/dotfiles--coordinator/research-2026-12-17/reader-lens-bakeoff/`), then its verdict (`pov.md` beside it), then the task brief (`dossiers/dotfiles--reader-lens/brief.md`).
- **Stop conditions:** stop and report if the both-block tests (U4) cannot pass without changing `wb-review-hook.sh`, if Claude Code's Stop payload no longer carries `last_assistant_message` or `stop_hook_active`, or if any test needs real conversation text.
- **Execution profile:** Python 3 standard library only, shell test suites in `scripts/.config/scripts/tmux/tests/`. Branch `reader-lens`, one draft PR against `development`.
- **Who finishes:** `/ce-work`, then `/haircut` and a code review in fresh contexts. Jet merges.

---

## Product Contract

### Summary

Add the reader lens's first stage: two turn-end blocks, the "what is X?" repair note, a stats command for the weekly review, and the test that the lens never blocks in the same turn as the review-delivery hook. The publish gate, the decide-page rules and the plain-words line are later stages.

### Problem Frame

The largest group of Jet's corrections (about 60) is explanations he can't follow: coined labels, compressed claims, closing asks holding many decisions, long pages. His explaining rules sit in instruction files that nothing checks. The bakeoff found that no model reader can tell confusing replies from accepted ones, so stage 1 uses counted checks at the two places that are dense enough to gate.

### Key Decisions

- **The code-review block ships in stage 1** (session-settled: user-directed — chosen over leaving it for stage 2 as `pov.md` did: reviews drew a question in 8 of 29 reports, and the task file lists it). Governs R3.
- **Stats read the live log only; the 30-day backfill stays in stage 2** (session-settled: user-approved — proposed in chat with the tradeoff, Jet did not object). Governs R8.
- **The both-block test pins today's `wb-review-hook.sh`.** The tooling-cuts page that would cut it is unanswered. Governs R6.

### Requirements

**Turn-end blocks**

- R1. When a long reply's closing ask holds 3 or more decision items, or runs to 600 characters or more, the turn ends in a block whose reason asks for one replacement closing block (text in `winner.md` section 8, "D or L block").
- R2. A reply is checked only when it has a closing ask by the review hook's own test (`wbrh_closing_ask`): a `**Needs you:**` line among its last 12 non-blank lines, last line not `**Nothing needed.**`.
- R3. When a reply with a closing ask is a code-review report and does not end in a `## For you` block, the turn ends in a block asking for that block (text in `winner.md` section 8, "Review block"). A `## For you` block that holds severity codes (`P0`–`P3`), `confidence`, `owner`, fix classes (`manual`, `gated_auto`, `safe_auto`) or bare finding numbers also blocks, naming each problem.
- R4. Each check blocks a given ask at most once. No block when `stop_hook_active` is true, when the off file `~/.local/state/reader-lens/off` exists, or when the reply is under 1,800 characters.
- R5. Codes in the ask (such as `Q4a`, `U5`) and coined labels ("the socket fix", variant V8) are logged, never blocked.

**Coexisting with the review-delivery hook**

- R6. The lens and `wb-review-hook.sh` never both block in one turn: with a review queued, a five-item ask makes only the lens block, a reply with no ask makes only the review hook block, and on `stop_hook_active` the lens is silent.

**Repair note**

- R7. When Jet's prompt reads as confusion about the previous reply (detector from candidate E) and that reply was 1,000 characters or more or contains the phrase asked about, the lens adds a note telling the writer to answer first, under 150 words, in the shape for its kind: term, claim, restate or route (texts in `winner.md` section 4).

**Log and stats**

- R8. Every checked reply, block, logged code or coined label, repair and off-file skip is one line in `~/.local/state/reader-lens/log.jsonl`. `reader-lens.py stats [--week]` prints, per blocking check, its fire rate over long replies and whether it crossed its kill line (D and L over 15%), plus repair counts and off-file use. The weekly review runs it.
- R9. The blocked ask's text is in the log, so the week-1 hand check of 20 blocks can read them without the transcripts.

**Clean-up**

- R10. The dead `skillOverrides` key for `compound-engineering:ce-noslop` leaves `settings.recommended.json`.

### Scope Boundaries

- Not in this change: the publish gate (page budget, unslop counts), the four decide-spec rules, the decide-buffer limit, the "In plain words:" line, any model call, the 30-day backfill.
- unslop's text does not change (third-party licence).
- No instruction file gains a line. The weekly-review step is a command, not a rule.

### Success Criteria

`winner.md` section 10's two-week test, read from the log: D and L blocks on 10% of long replies or fewer; repair median 1,000 characters or less; the off file untouched. The week-1 hand check of 20 blocks (more than 5 fine as written means raise the thresholds) is Jet's, outside this change.

---

## Planning Contract

### Key Technical Decisions

- KTD1. One Python 3 script with subcommands `stop`, `prompt` and `stats`, standard library only. The detection regexes are ported, not rewritten, from the bakeoff scripts in `dossiers/dotfiles--reader-lens/port-sources/` in the task store: `candA/lens.py` (items, codes), `candY/trig.py` with `cand3_shape.py` (V8 coined labels), `e_detect.py` and `candX/kinds.py` (confusion detector and kinds), `candC_stop.py` (review block). Bash would mean reimplementing those regexes; the design names a `.py` file.
- KTD2. `stop` ports `wbrh_closing_ask` line for line as its first gate: same 12-line window, same 1,200-character tail, same `**Nothing needed.**` exemption. The review hook blocks only when that predicate is false and the lens only when it is true, so the two cannot both block, whichever runs first. A review report with no closing ask is logged, not blocked.
- KTD3. A code-review report is recognised by the `ce-code-review` run-folder pattern `review-stamp-hook.sh` already matches (`compound-engineering-<uid>/ce-code-review/<YYYYMMDD-HHMMSS-hex8>`) appearing in the reply text.
- KTD4. "Block once" is a set of SHA-1 hashes of blocked asks in `~/.local/state/reader-lens/blocked`, keyed by check name, so a writer that ignores the block is let through on the next turn.
- KTD5. `prompt` reads the previous reply from the payload's `transcript_path`, scanning the JSONL from the end for the last assistant text. A missing or unreadable transcript means no note.
- KTD6. Every failure path exits 0 with no output. The lens must never break a turn; a crash is a skipped check, logged when the log is writable.
- KTD7. The state directory honours `READER_LENS_STATE` (default `~/.local/state/reader-lens`), so tests never touch the real log.

### High-Level Technical Design

```
Stop payload ──► reader-lens.py stop
   stop_hook_active / off file / <1,800 chars ──► exit 0 (off file: log "off")
   no closing ask (wbrh_closing_ask false) ──► log "checked", exit 0   ← review hook may block here
   closing ask present:
       review report without a clean "## For you" ──► block once (review)
       ask has 3+ items or 600+ chars           ──► block once (D/L)
       always log codes and V8 labels

UserPromptSubmit payload ──► reader-lens.py prompt
   detector miss, or previous reply short and phrase absent ──► exit 0
   else classify term / claim / restate / route ──► additionalContext note, log "repair"
```

When both the review and D/L checks fail, one block carries both reasons, so the writer reprints one closing block.

---

## Implementation Units

### U1. `reader-lens.py stop`: the two turn-end blocks

**Goal:** R1–R5, R9.
**Requirements:** R1, R2, R3, R4, R5, R9, KTD1–KTD4, KTD6, KTD7.
**Dependencies:** none.
**Files:** `scripts/.config/scripts/tmux/reader-lens.py` (new), `scripts/.config/scripts/tmux/tests/reader-lens.test.sh` (new).
**Approach:** port the closing-ask predicate first, then item counting and codes from `candA/lens.py`, V8 from `candY/trig.py` and its `cand3_shape.py` helpers, and the review-block checks from `candC_stop.py`. Block output is `{"decision": "block", "reason": ...}` on stdout.
**Execution note:** test first. Fixtures are synthetic replies written in the test file.
**Patterns to follow:** `review-stamp-hook.test.sh` for the `ok`/`bad` helpers and a temp root removed on exit.
**Test scenarios:**
- Long reply, ask with five numbered decisions: block, reason names 5 decisions; a second run on the same reply does not block.
- Long reply, one-line ask of 650 characters: block.
- Long reply, two-item ask under 600 characters: no block, one `checked` log line.
- Reply of 1,500 characters with a five-item ask: no block.
- Last line `**Nothing needed.**` with a `**Needs you:**` earlier in the reply: no block.
- `stop_hook_active: true`: no output.
- Off file present: no output, one `off` log line.
- Review report (run-folder path in text) with an ask and no `## For you`: block with the review text. With a clean `## For you` block: no review block. With `P1` and `confidence` in that block: block naming both.
- Ask containing `Q3` and "the socket fix": logged as code and V8 label, no block from them alone.
- Malformed JSON on stdin: exit 0, no output.

### U2. `reader-lens.py prompt`: the repair note

**Goal:** R7.
**Requirements:** R7, KTD5, KTD6, KTD7.
**Dependencies:** U1 (shared script and log helpers).
**Files:** `scripts/.config/scripts/tmux/reader-lens.py`, `scripts/.config/scripts/tmux/tests/reader-lens.test.sh`.
**Approach:** port the detector regex from `e_detect.py` and the kind regexes from `candX/kinds.py`. Output is `hookSpecificOutput.additionalContext`, as `reply-format-hook.sh` does. Note texts come verbatim from `winner.md` section 4, with `<X>` filled in.
**Execution note:** test first. Transcripts are small synthetic JSONL files.
**Test scenarios:**
- "what is the socket fix?" after a 1,200-character reply: term note naming "socket fix".
- "what is the socket fix?" after a 400-character reply that contains "socket fix": term note.
- Same prompt after a 400-character reply without it: no note.
- "walk me through that concretely": claim note. "reiterate the questions": restate note. "put this on a page": route note.
- "add a test for the parser": no note.
- Missing `transcript_path`: no output, exit 0.

### U3. `reader-lens.py stats` and the weekly-review step

**Goal:** R8.
**Requirements:** R8, KTD7.
**Dependencies:** U1, U2.
**Files:** `scripts/.config/scripts/tmux/reader-lens.py`, `scripts/.config/scripts/tmux/tests/reader-lens.test.sh`, `claude/.claude/skills/weekly-review/SKILL.md`.
**Approach:** `stats` reads the log (the last 7 days with `--week`) and prints one line per check: fires, long replies checked, rate, and `KILL: over 15%, drop to log-only` when crossed. Then repair count with median follow-up length if logged, and off-file days. Add one evidence item to the weekly review's list: run `reader-lens.py stats --week` and carry any kill line into the Retro.
**Test scenarios:**
- A fabricated log with 2 D/L blocks in 20 checked replies: rate 10%, no kill line.
- 4 in 20: kill line printed.
- Empty or missing log: a "no data" line, exit 0.
- Entries older than 7 days are left out with `--week`.

### U4. Hook wiring and the both-block test

**Goal:** R6, R10.
**Requirements:** R6, R10, KTD2.
**Dependencies:** U1, U2.
**Files:** `claude/.claude/skills/reply-log/hooks/hooks.json`, `claude/.claude/settings.recommended.json`, `scripts/.config/scripts/tmux/tests/reply-log-plugin.test.sh`, `scripts/.config/scripts/tmux/tests/reader-lens.test.sh`.
**Approach:** add a second hook to the existing Stop entry and to the existing UserPromptSubmit entry, both in the `REPLY_LOG_BIN` form (`winner.md` section 7), timeouts 5 and 3. Update the plugin test's shape assertions to accept both hooks per event. Remove `skillOverrides`. The both-block cases run the real `wb-review-hook.sh hook-stop` and `reader-lens.py stop` on the same payload, with `WBRH_STATE` pointing at a temporary queue holding a pending review and the review-hook suite's fake tmux.
**Patterns to follow:** `wb-review-hook.test.sh` for queuing a pending review on a private tmux socket.
**Test scenarios:**
- Pending review, long reply with a five-item ask: only the lens blocks; the review hook holds.
- Pending review, long reply with no ask: only the review hook blocks.
- Pending review, `stop_hook_active: true`: the lens prints nothing.
- Plugin test: each event's commands resolve to executable files and `reader-lens.py` dispatches `stop` and `prompt`.
- `settings.recommended.json` parses and has no `skillOverrides` key.

---

## Verification Contract

| Suite | Covers |
|---|---|
| `scripts/.config/scripts/tmux/tests/reader-lens.test.sh` | U1–U4 |
| `scripts/.config/scripts/tmux/tests/reply-log-plugin.test.sh` | U4 wiring |
| `scripts/.config/scripts/tmux/tests/wb-review-hook.test.sh` | no regression in the review hook |
| `scripts/.config/scripts/tmux/tests/settings-allow-rules.test.sh`, `settings-deny-rules.test.sh` | settings file still valid |

Run each with `bash <path>`, one at a time. `python3 -m py_compile` on the script passes. Then run the D/L and review checks once over `poc/corpus.jsonl` in the bakeoff folder from a scratch script (not committed) and confirm the fire rates are close to `winner.md` section 3.

## Definition of Done

- U1–U4 are done with their tests passing, and each behaviour has a test that failed before the code existed.
- The three both-block cases pass.
- No fixture holds real conversation text; the log path is outside the repo.
- The PR description lists what is deliberately left for stage 2 and 3, and the week-1 hand check Jet owns.
- No dead-end or experimental code is left in the diff.
