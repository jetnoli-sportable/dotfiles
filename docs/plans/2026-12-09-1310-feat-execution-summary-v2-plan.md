---
title: Execution summary page v2 - Plan
type: feat
date: 2026-12-09
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Execution summary page v2 - Plan

## Goal Capsule

- **Objective:** At `jet-review`, Jet opens a lane's execution summary page and takes in what needs him, the merge order and each PR's state in one glance. Each PR's description reads as rendered Markdown when he opens it.
- **Means:** Replace the drawing half of `execution-summary.py` with the approved v2 layout, made generic (KTD1, KTD3), and add the optional `summary/glance.json` input (KTD4).
- **Authority:** The approved v2 generator (kept outside the repo in the task's dossier, `reference/execution-summary-v2.1.py`, which adds diagrams and diffs to the first approved copy) is the visual and structural target. Where it hardcodes work content, this plan's requirements win.
- **Stop conditions:** Stop and ask if the page cannot render Markdown inside a published artifact, or if keeping v1's parsing contract would force a change to a record format.
- **Execution profile:** One branch, one draft PR into `development`. The session that builds it opens the PR. Merging is Jet's.

---

## Product Contract

### Summary

The generator keeps v1's record parsing and replaces how the page is drawn. The new page has a collapsible sidebar, a "Needs you" panel and stat tiles. It also has a merge-order strip, collapsed PR cards with check chips, the verification steps, findings as chip rows, and follow-ups split from notes. Built units and defaults are folded away at the end. PR descriptions and notes render as Markdown in the browser, and fall back to plain text. A new optional `summary/glance.json` supplies the short headline, the needs list, per-PR chips, and optional architecture diagrams and file diffs. The summary stage writes it beside `prs.json`.

### Problem Frame

Jet found the first lane page hard to read. PR bodies showed as raw Markdown, the sticky top nav and expanded cards made a long wall of text, and the "Follow-ups parked" table mixed real parked follow-ups with standing notes. He approved a prototype of v2 on 2026-12-09 as the target.

### Requirements

**Rendering**

- R1. PR descriptions, glance text, findings text and open-item bodies render as Markdown via marked and DOMPurify loaded from cdnjs (KTD2).
- R2. When those libraries do not load, the same text shows as plain, pre-wrapped text, with nothing lost.
- R3. The page follows the system light/dark theme and is readable at 390, 1280 and 1680 px wide.
- R4. The main column takes the full width beside the sidebar, centred up to 1480px, with 16.5px body text and PR prose capped at 96ch.

**Layout and content**

- R5. A collapsible sidebar replaces the sticky top nav. It lists the sections the page draws, and the PRs in merge order. It is closed by default on narrow screens.
- R6. The page opens with the stage, the task title, the glance headline when present, and a "Needs you" panel only when glance lists needs.
- R7. Each PR is a collapsed card. Its summary line shows the merge position, number, short title, a state chip, any glance check chips and the notes of the non-ok checks.
- R8. A merge-order strip shows one step per PR, coloured by repo, with its glance gate when present. A legend names each repo and the base it merges into.
- R9. When `verify/verify.json` exists, a Verification section lists each walkthrough step with its outcome and who runs it. Without it, the section and the checks tile are left out.
- R10. Open-items with a `Task:` line show as follow-ups parked to their own task. The rest show as notes carried on this task, each collapsed to its title, and no note shows its title twice.
- R11. Built units and defaults sit in folded sections at the end, and the "Could not read" section from v1 stays.

**Inputs and contract**

- R12. Without `glance.json` the page still builds, using PR titles in place of short titles and showing no chips beyond state.
- R13. A `glance.json` that is not valid JSON, or not the expected shape, is reported under "Could not read", and the page builds as if it were absent.
- R14. The page contains no work content, and nothing in the generator names a specific repo, project or page title.
- R15. The same records still give byte-identical pages.
**Diagrams and diffs**

- R17. When `glance.json` lists `diagrams`, a "How it works" section after the merge order shows each as a figure with its title, Markdown caption and a Mermaid drawing that follows the light/dark theme. Without Mermaid, the source text shows instead.
- R18. When `glance.json` lists `diffs`, a "Diffs" section after the PRs shows each unified diff as a collapsible card. The card shows its title, PR number chip, +N and −N chips, and its note. Added, deleted and hunk lines are coloured, git header lines are dropped, and only the first card starts open.
- R19. A diff `path` that is missing, or that resolves outside the dossier's `summary/diffs/`, is reported under "Could not read", and that card is left out.

**Docs**

- R16. `references/records.md`, the track `SKILL.md` record table and the lane track's `summary` stage document `glance.json`, so the summary session writes it the way it writes `prs.json`.

### Scope Boundaries

- Record formats (`## Built`, `## Findings`, `## Merge order`, defaults, open-items, `prs.json`) do not change.
- The prototype's example `glance.json`, screenshots and PR text stay in the work dossier and never enter this repo.
- Considered and not built: Subresource Integrity hashes on the two CDN scripts. Pages are private artifacts, and a wrong hash would silently force the plain-text fallback. Revisit if pages are shared outside Jet's account.
- Considered and not built: a JSON-schema validator for `glance.json`. A shape check that reports to "Could not read" covers the failure Jet would see (R13).

### Deferred to Follow-Up Work

- Retiring the prototype copy in the work dossier once the lane uses this generator.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **Replace the renderers in place in `execution-summary.py`.** The parsers, `merge_prs` and `main` stay. The `render_*` functions, CSS and `build_page` drawing are replaced by v2's. One generator means one thing to test and no import-by-path coupling like the prototype's. (session-settled: user-approved — chosen over keeping v1 and adding a v2 script: Jet approved v2 "as the reference for execution-summary.py".)
- KTD2. **Markdown renders in the browser from marked 12.0.2 and DOMPurify 3.1.6 on cdnjs.** Each Markdown slot holds the escaped source, and a small page script fills it. The generator stays standard-library only and makes no network call. The page itself now loads two scripts. (session-settled: user-approved — chosen over a Python Markdown renderer: it keeps the generator dependency-free, and Jet approved the prototype that works this way.)
- KTD3. **Repo colour and legend come from the data.** The repo is parsed from each PR URL, and colours come from a fixed palette in order of first appearance. The legend names each repo with the base(s) its PRs merge into, so `merge_prs` carries `base` through. This replaces the prototype's `"lib" in repo` test and hardcoded legend.
- KTD4. **`glance.json` shape:** `headline` (string), `needs` (list of `{label, text}`), and `prs` (object keyed by PR number as a string, each `{short, gate, checks: [{label, state, note}]}`), with `state` one of `ok`, `warn`, `bad`, `todo`. Every key is optional. A missing file is silent, and a bad file or bad shape is reported (R13). Unknown keys are ignored. Two more optional keys follow Jet's 2026-12-09 request for "diagrams of the architecture and workflow.yml diffs": `diagrams` (list of `{title, caption, mermaid}`) and `diffs` (list of `{title, pr, path, note}`, with `path` relative to `summary/`, e.g. `diffs/deploy.yml.diff`).
- KTD6. **Mermaid 10.9.1 from cdnjs renders diagrams in the browser** with `securityLevel: strict`, `useMaxWidth`, and its theme picked from the page theme. Diffs render server-side, since they need no library. Diff lines are `display:block` spans joined with no newline, because a newline join double-spaces them. (session-settled: user-directed — chosen over no diagrams: Jet asked for architecture and workflow diagrams on the review page, and the prototype he saw uses Mermaid this way.)
- KTD5. **"Who runs it" is `agent` when the step's `run.steps[<id>].note` is "run by the agent", otherwise `Jet`.** verify-plan's SKILL.md section 5 has the agent write that note on every step it runs, and the rest are left for Jet. A step's `access` records reach, not who runs it, so the prototype's `permission` test would label Jet's local checks as the agent's.

### Assumptions

- The stage chip reads `stage:` from the task's front matter. It is left out when absent.
- Tile wording is generic: "PRs" with "across N repos" when N > 1, "units built", "findings fixed", "findings parked", and "checks passed" only with `verify.json`.
- The page `<title>` is "Execution summary: <task title>". The `claude:search` meta describes the page type, not the task.
- Browser checks run headless (Chromium via Playwright, or whatever is installed) against the fixture page. Screenshots go to scratch, never the repo.

---

## Implementation Units

### U1. Generator draws the v2 page

- **Goal:** `execution-summary.py` writes the v2 layout from the existing records plus optional `glance.json` and `verify/verify.json`.
- **Requirements:** R1–R15, R17–R19. KTD1–KTD6.
- **Dependencies:** none.
- **Files:** `claude/.claude/skills/track/scripts/execution-summary.py`, `claude/.claude/skills/track/scripts/execution-summary.test.sh`, `claude/.claude/skills/track/fixtures/summary-task/` (new `summary/glance.json` with one diagram and one diff, new `summary/diffs/<name>.diff`, new `verify/verify.json`, one new open-item note whose title is a truncated prefix of its first body line, followed by more Markdown lines, and a PR in a second repo).
- **Approach:**
  1. Keep the parsers. Add `base` to `merge_prs` rows, a `read_notes` that returns date, title, body and task (from the prototype). When the body's first non-blank line starts with the title (records often truncate the title), that full line becomes the title and leaves the body, and loaders for `glance.json` (shape-checked, errors to `unread`) and `verify.json`.
  2. Port the prototype's CSS, page script and section builders. Swap out its work-specific bits per KTD3, the Assumptions and R14.
  3. Keep the "Could not read" section and the module docstring accurate (no network call by the generator, and the page loads two CDN scripts).
- **Patterns to follow:** the prototype for markup and CSS, v1's `unread` handling for errors, and v1's tests' `has`/`lacks`/`before` helpers.
- **Test scenarios:**
  - Fixture with `glance.json`: the page has the headline, a "Needs you" panel with each label, each PR's short title, chips with their state classes, and the gate text.
  - Same fixture with `glance.json` removed: exits 0, has no "Needs you" panel, and shows PR titles where short titles were.
  - `glance.json` replaced with `{not json`: exits 0, and the page lists it under "Could not read".
  - `glance.json` whose `prs` is a list: exits 0 and lists a shape error under "Could not read".
  - PR description with `<b>markup</b> & an ampersand` appears escaped inside a `data-md` slot, with no raw `<b>markup</b>` in the page.
  - The page includes the marked and DOMPurify script tags and the pre-wrap fallback branch.
  - Open-item with a `Task:` line renders as a parked card naming the task. One without renders as a collapsed note whose title is the full first body line, and that line appears once.
  - With `verify.json`: each step id and title, a `passed` chip, `agent` for a step whose run note is "run by the agent", and `Jet` for a `local` step without it. Without it: no Verification section and no checks tile.
  - Two repos give two legend entries with their bases, and the steps carry different colour classes.
  - With a diagram: a "How it works" section holds the title, caption slot and the escaped Mermaid source in a `pre.mermaid`, and the page includes the Mermaid script tag.
  - With a diff: a "Diffs" section holds a card with the PR chip, the right +N and −N counts, `a`/`d`/`h` line classes, and no `diff --git` or `index ` lines. Spans are joined with no newline between them.
  - A diff `path` of `../../summary-task.md` or a missing file is listed under "Could not read", and no card renders for it.
  - Without `diagrams`/`diffs`: neither section nor its sidebar link appears.
  - Without `glance.json` and `verify.json`: the sidebar has no `#needs` or `#verify` link.
  - Two runs give byte-identical output. The existing v1 scenarios (no Built, malformed finding, no `prs.json`, merge-order history) still pass, with assertions updated only where v2 changed the markup.
  - The generator holds no repo name, task name or page title from the prototype's source lane (the pre-commit work-name denylist checks every commit).
- **Verification:** `bash claude/.claude/skills/track/scripts/execution-summary.test.sh` prints `all passed`.

### U2. Document glance.json and the summary stage

- **Goal:** A summary-stage session knows to write `summary/glance.json` and how.
- **Requirements:** R16.
- **Dependencies:** U1 (the shape it documents).
- **Files:** `claude/.claude/skills/track/references/records.md`, `claude/.claude/skills/track/SKILL.md`, `claude/.claude/skills/track/tracks/lane.md`, `docs/guides/tracks.md`.
- **Approach:**
  1. `records.md` gains a `summary/glance.json` section after `prs.json`, with a generic example and the KTD4 rules (including `diagrams` and `diffs`), and notes that open-items with `Task:` are follow-ups and the rest are notes.
  2. `SKILL.md`'s record table and description name `summary/glance.json`.
  3. The lane `summary` stage writes `glance.json` after `prs.json`: a one-line headline, what needs Jet, and each PR's short title, check chips and merge gate. Each chip comes from a result recorded in this run (the tip test's exit code, that PR's verify outcomes, its Findings), and its `note` names that source. A session never sets a state it did not observe. When the change has an architecture or workflow shape worth drawing, it adds Mermaid diagrams written by hand and saves key file diffs with `git diff origin/<base>...HEAD -- <file>` into `summary/diffs/`. The layout tip goes there too: draw horizontal lanes (`flowchart TB` with `direction LR` subgraphs linked subgraph to subgraph), because Mermaid ignores a subgraph's direction once a node links outside it, and tall diagrams shrink past readability.
  4. `docs/guides/tracks.md` stops saying the page makes no network call. The generator makes none, and the page loads two libraries and falls back to plain text.
- **Test expectation:** none -- documentation only. U1's fixture `glance.json` follows the documented example.
- **Verification:** The example in `records.md` parses with the generator and renders a Needs panel.

### U3. Browser checks

- **Goal:** Show the page renders as approved in a real browser.
- **Requirements:** R2–R5, R17, R18.
- **Dependencies:** U1.
- **Files:** none in the repo. Screenshots go to the session scratch directory.
- **Approach:** Generate the fixture page with `glance.json`, including its diagram and diff. Screenshot it at 390, 1280 and 1680 px in light and dark, with one PR card open. Repeat at 1280 with cdnjs blocked to show the plain-text fallback.
- **Test expectation:** none -- visual smoke check, recorded in the PR description.
- **Verification:** Markdown headings and lists render in an open card. The sidebar is closed at 390 and open at 1280 and 1680. The content is centred at 1680. Both themes are legible. The diagram draws legibly in both themes, and diff lines are single-spaced. The blocked run shows pre-wrapped source text and the Mermaid source.

---

## Verification Contract

| Gate | Command or check | Units |
|---|---|---|
| Generator tests | `bash claude/.claude/skills/track/scripts/execution-summary.test.sh` | U1 |
| No work content | `.githooks/pre-commit` work-name denylist passes on every commit, with no `--no-verify` | U1, U2 |
| Browser checks | Six screenshots (3 widths × 2 themes) plus one fallback shot, reviewed | U3 |

## Definition of Done

- All three gates pass, and the PR description lists the commands with their results.
- The prototype is not copied into the repo, and no work-dossier file is copied in either.
- No dead v1 render code is left behind.
