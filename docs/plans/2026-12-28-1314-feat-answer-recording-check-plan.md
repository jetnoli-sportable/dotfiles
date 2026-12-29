---
title: Answer Recording Check - Plan
type: feat
date: 2026-12-28
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Answer Recording Check - Plan

## Goal Capsule

- **Objective:** when Jet answers a question, the answer is in the task's decision files, or he is told it is still open.
- **Means:** one script compares questions with decision files, called by a Stop hook for chat and by `wb decide-clear` for pages and buffers (KTD1).
- **Authority:** the task's recorded decisions and design record come first, then this plan. DD, DI and DA numbers below refer to that design record.
- **Stop when:** a choice would change a requirement or a scope line, or the live check in U1 fails and its fallback fails too.
- **Execution profile:** one branch, one PR, ready for review. Jet merges.

---

## Product Contract

### Summary

A Stop hook reads the last round of `❓` questions Jet replied to and sends the agent back once when an answer is neither recorded nor asked again.
`wb decide-clear` makes the same comparison before it drops a page or a buffer.
`wb decision` gains a way to name the question an answer settles, for a decision whose title differs.

### Problem Frame

Answers are recorded only because the skill text asks for it, and some get lost.
Nothing compares what Jet answered with what was written, so a lost answer shows up later as a question asked twice or a choice made against his answer.

### Requirements

**Matching a question to a decision**

- R1. A question counts as recorded when a decision file of any status has the same title, ignoring case, punctuation and spacing, or has a body line `Question: <title>`. (DD4, DD10)
- R2. `wb decision --answers "<question title>"`, repeatable, writes one `Question:` line per title into the decision. (DD10)

**Chat questions**

- R3. When Jet has replied to a round of `❓` questions and any of them is neither recorded nor marked open, the end of the turn is blocked, and the message names each missing question. (DD1, DD3, DD5)
- R4. A round blocks at most once, keyed on the id of Jet's reply. Questions still missing at the next stop are logged and the turn ends. (DD5, DI1)
- R5. Only Jet's own prompts are replies, whether typed or queued mid-turn. Slash commands, messages from other sessions and background-task notices are not. (DD11)
- R6. A question counts as open when the closing reply asks it again in the `❓` format with the same title, or when it is an item on a page or buffer the needs-you marker still lists. (DD7, DD8)
- R7. An armed `/wb-continue` restart is not claimed at a stop where R3 blocks. It stays armed and is claimed at a later stop. (DD16)

**Pages and buffers**

- R8. In a task, `wb decide-clear <file|url>` refuses while any question on that surface is neither recorded nor marked open, and names each one. (DD1, DD3, DD6)
- R9. `wb decide-clear --open "<title>" <file|url>`, repeatable, passes the named questions, prints them, and tells the agent to ask them again in chat. (DD7, DD9)
- R10. `--abandoned <file|url>` skips the check for one surface, and `--all` skips it for every surface. (DD6, DD13)
- R11. An unchanged buffer, a surface whose file or spec is gone, a `verdicts` page, and a run-and-paste or unknown buffer clear without a check. (DD1, DD13, DD17)
- R12. In a task, `wb decide-open page` needs `--spec <spec.json>`, which links the page to its questions, or `--no-check`. (DD12)
- R13. A page's questions are its current spec's `items` plus the `decided` entries that carry a `round`. (DD14)
- R14. A buffer's questions follow from its shape: numbered headings in Questions and Interview, and findings in triage. A finding with no tick and no note passes. (DD17)

**Safety**

- R15. The check writes no decision, and does nothing outside a wb task. (DI2, DI3)
- R16. Any error in the hook lets the turn end, and it reads a bounded tail of the transcript so a large one stays inside its 5-second limit. (DD15, DI4, DA1)

**Instructions**

- R17. The skills that ask, record or clear questions describe the new flags, and no skill command is refused because it lacks one. (DD7, DD9, DD10, DD12, DD13)

### Scope Boundaries

Not in this change (DD1, DD2):

- Casual decisions made in chat, and pages where every row takes one verdict list.
- Blocking the track's stage.
- Recording an answer automatically.
- Any change to the page format.

Considered and not built:

- An off file for the hook. A round blocks once at most, so a bug can't trap a session. A run of false blocks in the log would change this.
- Checking more than the latest answered round at a stop. Two rounds answered inside one turn are rare. A lost answer traced to one would change this.
- Checking Jet's own restart from the picker or the tmux key. He chose to restart, and the Stop hook has already checked the turn.

Known gaps, accepted in the design: a wrong "marked open" is only visible because the question is asked again; a question reusing the title of an existing decision passes; open questions don't carry over a restart; answers relayed by another session are not checked; an answer from a buffer's first round is not checked once the second round rewrites the file; a question asked again earlier in the turn, but not in the last message, is missed.

---

## Planning Contract

### Key Technical Decisions

- KTD1. The script is `answer-check.py`, standard-library Python 3 beside `reader-lens.py`, with three commands. `stop` is the hook, `holds` answers for the restart hook, and `surface` lists what is missing from one page or buffer.
- KTD2. `stop` finds the latest reply that has `❓` questions between it and the reply before it. It does not rely on the reply belonging to the current turn, so a turn Jet interrupted is still checked at the next stop.
- KTD3. A round's outcome is one appended line in `~/.local/state/answer-check/rounds`: the reply's id, `pass`, `blocked` or `left`, and a hash of the closing message and `stop_hook_active`. A `pass` is final, so a later turn that doesn't repeat an open question never turns it into a miss.
- KTD4. `holds` writes nothing and exits 3 when this stop blocks: the round has misses and no line yet, or its `blocked` line carries this stop's hash. The two hooks run in parallel, so each must reach the same answer whichever runs first. Any other exit code lets the restart go on. It holds only when `stop` has already run in this session, which `stop` marks in `~/.local/state/answer-check/seen/<session id>`. A session started before the hook existed would otherwise wait for a block that never comes. It shares every early exit `stop` has.
- KTD5. The hook looks up the task with `wb task-file` only after it has found an unsettled round, so an ordinary turn end pays for one transcript read and nothing else.
- KTD6. The transcript read is the last 8 MB. The longest turn found after an answered round was 2.8 MB.
- KTD7. A question's title is the first bold text on its line with a leading `Q<n>` and separator removed. When that leaves nothing, the next bold text is used, and a line with no bold text gives its whole text. Local transcripts hold both `**Q1** - **Title**` and `**Q1 - Title**` in similar numbers. Lines inside fenced code, block quotes and HTML comments are skipped.
- KTD8. `decide-open --spec` writes the URL to `page-url` beside the spec, and `decide-clear` finds the spec by that URL, taking the newest folder. The needs-you marker keeps its format, because `wb continue`, `/wb-resume` and the picker read it.
- KTD9. When `surface` itself fails, `decide-clear` prints a warning and clears. A script bug should not leave a task marked as waiting on Jet.
- KTD10. `--answers` lines are added to the body before the existing "unchanged" comparison, after any `Default taken.` first line, so both rules keep working.

### High-Level Technical Design

```mermaid
flowchart TB
  stop["Stop hook payload"] --> round{"Latest answered round,<br/>no line in rounds?"}
  round -->|no round, or pass / left| done["Turn ends"]
  round -->|blocked line| left["Log what is still missing,<br/>write left"] --> done
  round -->|new| miss{"Any question neither<br/>recorded nor open?"}
  miss -->|no| pass["Write pass"] --> done
  miss -->|yes| block["Write blocked,<br/>block and name them"]
  block --> agent["Agent records, or asks again"] --> stop
  clear["wb decide-clear"] --> skip{"--all, --abandoned,<br/>or nothing to check?"}
  skip -->|yes| drop["Drop the surface"]
  skip -->|no| smiss{"Any question neither<br/>recorded nor --open?"}
  smiss -->|no| drop
  smiss -->|yes| refuse["Refuse and name them"]
```

### Assumptions

- The transcript already holds Jet's prompt and the earlier questions when the Stop hook runs (DA1). U1 proves it before anything is built on it.
- Hooks load when a session starts, so sessions already running are not checked until they restart.

### Sequencing

U1 first, because its result decides where U4 gets the round from.
U2 and U3 stand alone, U4 needs U3, U5 needs U4, and U6 comes last.

---

## Implementation Units

### U1. Prove the transcript is ready at Stop

- **Goal:** know whether the hook can read the round from the transcript.
- **Requirements:** R3, R16 (DA1)
- **Dependencies:** none
- **Files:** none in the repo. The result goes in the design record under DA1.
- **Approach:** in a private tmux server, run a real interactive Claude with a throwaway Stop hook that copies the transcript as it stands and saves the payload. Cover a typed reply to a `❓` question, a reply answered with no tool call, and a prompt queued mid-turn. If a reply is missing from any copy, U4 saves the round from a `UserPromptSubmit` hook instead, as DA1 says, and the plan's KTD2 changes with it.
- **Test scenarios:** Test expectation: none -- this is a live probe, and U4's tests cover the behaviour built on it.
- **Verification:** each saved copy is checked for the reply's entry and the earlier question lines, and the outcome is written down either way.

### U2. `wb decision --answers`

- **Goal:** a decision can name the questions it settles.
- **Requirements:** R2 (KTD10)
- **Dependencies:** none
- **Files:** `scripts/.config/scripts/tmux/wb-decide.sh`, `scripts/.config/scripts/tmux/wb.sh` (help text), `scripts/.config/scripts/tmux/tests/wb-decision.test.sh`
- **Approach:** parse the flag beside `--default`, before the arguments reach the task lookup.
- **Test scenarios:**
  - Two `--answers` flags write two `Question:` lines after the body.
  - With `--default`, `Default taken.` stays the first line.
  - The same title, body and `--answers` again writes nothing and says "unchanged".
  - `--answers` with no value, or a blank one, prints usage and writes nothing.
- **Verification:** the decision suite passes, and calls without the flag write what they wrote before.

### U3. The surface check in `wb decide-open` and `wb decide-clear`

- **Goal:** a page or buffer can't be cleared while an answer on it is lost.
- **Requirements:** R1, R8, R9, R10, R11, R12, R13, R14, R15 (KTD1, KTD8, KTD9)
- **Dependencies:** none
- **Files:** `scripts/.config/scripts/tmux/answer-check.py` (new), `scripts/.config/scripts/tmux/wb-decide.sh`, `scripts/.config/scripts/tmux/wb.sh` (help text), `scripts/.config/scripts/tmux/tests/answer-check.test.sh` (new), `scripts/.config/scripts/tmux/tests/wb-decide-buffer.test.sh`
- **Approach:**
  1. Put title matching, decision reading, and page and buffer parsing in `answer-check.py`, and expose them as `surface`.
  2. Add `--spec` and `--no-check` to `decide-open`.
  3. Add `--open` and `--abandoned` to `decide-clear`, and run `surface` before the marker line is dropped. The buffer's checksum on that line says whether it changed.
- **Patterns to follow:** `reader-lens.py` for script layout; the private tmux shim and `mk_task` in `wb-decide-buffer.test.sh`.
- **Test scenarios:**
  - A title differing only in case, punctuation and spacing matches. So does a `Question:` line, and so does a superseded file.
  - A page with one of two items recorded: `decide-clear` exits non-zero, names the other, and the marker line stays. Recording it, then clearing, drops the line.
  - `--open` with the missing title clears, and prints the title and the instruction to ask again. With a title that isn't on the page, it still refuses.
  - A `decided` entry with a `round` and no decision file is named. One without a `round` is not.
  - `--abandoned` clears one unrecorded page and leaves another surface's line in place. `--all` clears both.
  - Questions and Interview buffers name their numbered headings, and never "Anything else" or "Decisions made".
  - In a triage buffer, an unticked finding with no note passes, and one with a tick or a note is named. A `[x]` inside a fenced block is not a tick.
  - An unchanged buffer, a run-and-paste buffer, a deleted buffer, a `verdicts` page and a page opened with `--no-check` all clear.
  - `decide-open page <url> <rev>` in a task with neither flag is refused and leaves the marker as it was. Outside a task it works as before, and so does `decide-clear`.
  - A spec that is not valid JSON clears with a warning.
- **Verification:** both suites pass, and the marker lines written are unchanged in format.

### U4. The Stop hook for chat questions

- **Goal:** a lost chat answer is named before the turn ends.
- **Requirements:** R1, R3, R4, R5, R6, R15, R16 (KTD2, KTD3, KTD5, KTD6, KTD7)
- **Dependencies:** U1, U3
- **Files:** `scripts/.config/scripts/tmux/answer-check.py`, `claude/.claude/skills/session-hooks/hooks/hooks.json`, `claude/.claude/skills/session-hooks/.claude-plugin/plugin.json` (description), `scripts/.config/scripts/tmux/tests/answer-check.test.sh`, `scripts/.config/scripts/tmux/tests/session-hooks-plugin.test.sh`
- **Approach:** the block message names each missing question and gives both ways out: `wb decision`, with `--answers` when the title differs, or asking it again in the closing reply. It adds that a hand-written `Question: <title>` line in a decision body also counts, and that replacing a decision just written, only to add that line, needs no report to Jet. Headless runs exit early, as `reader-lens.py` does. The log is `~/.local/state/answer-check/log.jsonl`, and an environment variable moves the state directory for tests.
- **Execution note:** test first, with synthetic transcripts only.
- **Test scenarios:**
  - Three questions, a reply, two recorded: blocked, naming only the third.
  - The next stop with the third still missing ends the turn and logs it. A further stop logs nothing.
  - The third asked again in the closing reply passes. The next turn, without it, isn't blocked for the old round.
  - The re-asked question answered and not recorded is blocked as a new round.
  - A title on an open page passes. After that page is cleared, the same title is a miss.
  - A slash command, a peer message and a task notice after the questions check nothing. A typed reply after them is checked against those questions.
  - A reply queued mid-turn counts as a reply.
  - Both title styles, a title with no bold text, and a question line inside fenced code follow KTD7.
  - `stop_hook_active` set by another hook does not hide a miss.
  - No task, no transcript, a broken payload and an unwritable state directory each print nothing and exit 0.
  - A 30 MB transcript with the round near its end is checked in under 2 seconds.
- **Verification:** the suite passes, and a real session is blocked once for a skipped answer and then released.

### U5. Hold a restart while an answer is missing

- **Goal:** a restart can't end the session before the missing answer is recorded.
- **Requirements:** R7 (KTD4)
- **Dependencies:** U4
- **Files:** `scripts/.config/scripts/tmux/answer-check.py`, `scripts/.config/scripts/tmux/wb-continue-hook.sh`, `scripts/.config/scripts/tmux/tests/wb-continue-hook.test.sh`, `scripts/.config/scripts/tmux/tests/answer-check.test.sh`
- **Approach:** call `holds` with the same payload as the last wait condition before the claim, so it runs only when a claim is about to happen. The reason reads "waiting: an answer is not recorded".
- **Patterns to follow:** the "a /decide surface is open" wait in `wbch_stop`.
- **Test scenarios:**
  - An armed request with a missing answer stays armed with that reason, whether `stop` ran before or after `holds`.
  - The next stop claims it, both when the answer was recorded and when it was only logged.
  - An armed request with nothing missing is claimed as before.
  - With a missing answer but no `seen` mark for the session, the request is claimed. The same holds in a headless run.
  - With `answer-check.py` absent or failing, the request is claimed as before.
- **Verification:** the restart hook suite passes, existing cases included.

### U6. Skill text and guides

- **Goal:** agents use the new flags, and no existing instruction runs into a refusal.
- **Requirements:** R17
- **Dependencies:** U2, U3, U4
- **Files:** `claude/.claude/skills/grilling/SKILL.md`, `claude/.claude/skills/decide/SKILL.md`, `claude/.claude/skills/decide/references/buffer-shapes.md`, `claude/.claude/skills/weekly-review/SKILL.md`, `claude/.claude/skills/verify-plan/SKILL.md`, `claude/.claude/skills/wb-resume/SKILL.md`, `claude/.claude/skills/quick-wins/SKILL.md`, `claude/.claude/skills/wb-decide/SKILL.md`, `docs/guides/decide.md`, `docs/guides/wb-resume.md`, `docs/wb-guide.md`, `scripts/.config/scripts/tmux/tests/grilling-skill.test.sh`
- **Approach:**
  1. `grilling`: a decision with another title uses `--answers`, terms included. A question Jet didn't settle is asked again in the closing reply with the same title. A question marked open when its page is cleared is asked in chat, the one exception to keeping rounds on the page.
  2. `decide`: `--spec` when a page opens, `--open` for unsettled items, and `--abandoned` for an aborted buffer or a replaced page.
  3. `buffer-shapes`: `--abandoned` for a buffer closed with an abort reason.
  4. `weekly-review` and `verify-plan`'s run page: `--no-check`.
  5. `wb-resume` (a page that no longer exists) and `quick-wins` (a buffer of picks, not decisions): `--abandoned`.
  6. `wb-decide`: a decision that answers a question under another title carries a `Question: <title>` line.
  7. The guides: the new flags, and what the hook does.
- **Test scenarios:**
  - Pins: `grilling` names `--answers` and asking again with the same title.
  - Every `wb decide-open page` in a skill carries `--spec` or `--no-check`.
- **Verification:** the pins pass, and a search for `decide-open` and `decide-clear` across the skills and guides finds no command the new checks would refuse.

---

## Verification Contract

Each suite is `bash scripts/.config/scripts/tmux/tests/<name>`:

- `answer-check.test.sh`, `wb-decision.test.sh`, `wb-decide-buffer.test.sh`, `wb-continue-hook.test.sh`, `session-hooks-plugin.test.sh`, `grilling-skill.test.sh`, `wb-help.test.sh`.
- `shellcheck` is clean on the changed shell scripts.

---

<!-- verify-plan:begin -->
## Verification

Generated from verify.json by `verify-plan.py render`. Change verify.json and render again; do not edit this section by hand.

### Tests

- **T1** [unit, built] Title variants, Question lines and superseded files match (R1)
- **T2** [integration, built] --answers writes Question lines and keeps the old rules (R1, R2)
- **T3** [integration, built] A skipped answer blocks once and names the question (R3, R4)
- **T4** [integration, built] Still missing at the next stop: logged, turn ends (R4)
- **T5** [integration, built] A question asked again is a new round (R4, R6)
- **T6** [integration, built] Which prompts count as replies (R5)
- **T7** [integration, built] An item on an open page passes until the page is cleared (R6)
- **T8** [integration, built] A restart waits for the missing answer (R7)
- **T9** [integration, built] A restart is never held for a hook that has not run (R7, R16)
- **T10** [integration, built] Clearing a page or buffer with a lost answer is refused (R8, R9, R12)
- **T11** [integration, built] --abandoned drops one surface and --all drops both (R10)
- **T12** [integration, built] Surfaces with nothing to check clear (R11, R12)
- **T13** [unit, built] A two-round page checks settled entries (R13)
- **T14** [unit, built] Each buffer shape gives its questions (R14)
- **T15** [integration, built] No task, broken input, unwritable state: silent (R15, R16)
- **T16** [integration, built] A 30 MB transcript is checked in time (R16)
- **T17** [unit, built] The hook is registered (R3, R16)
- **T18** [unit, built] Skills carry the new flags (R17)

### Walkthrough

1. **S1** Run the changed suites: for t in answer-check.test.sh wb-decision.test.sh wb-decide-buffer.test.sh wb-continue-hook.test.sh session-hooks-plugin.test.sh grilling-skill.test.sh wb-help.test.sh; do bash scripts/.config/scripts/tmux/tests/$t || echo "FAILED $t"; done (R1, R2, R3, R4, R5, R6, R7, R8, R9, R10, R11, R12, R13, R14, R15, R16, R17)
2. **S2** Skip an answer in a real session: In a private tmux server, run an interactive Claude with the worktree's hook and a made-up task. Have it ask two questions, answer both, and tell it to record only the first. (R3, R4, R16)
3. **S3** Search the skills for commands the check would refuse: grep -rnE 'decide-(open|clear)' claude/.claude/skills docs/guides (R17)
<!-- verify-plan:end -->

## Definition of Done

- Every requirement holds, and the suites above pass.
- U1's result is in the design record.
- The PR says that `stow` must run after the merge to link `answer-check.py`, and that running sessions pick the hook up when they restart.
- No abandoned code or probe hook is left in the diff.

### Plan changes

- 2026-12-29 19:54 | KTD7 also names block quotes and HTML comments as skipped, matching the code; Jet's call after a search of past transcripts | KTD7
