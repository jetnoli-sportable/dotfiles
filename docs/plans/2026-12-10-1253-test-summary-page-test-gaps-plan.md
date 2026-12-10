---
title: Summary page test gaps - Plan
type: test
date: 2026-12-10
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Summary page test gaps - Plan

## Goal Capsule

- **Objective:** A change that breaks the execution summary page's escaping, path checks, outcome chips or client-side behaviour turns `execution-summary.test.sh` red, so Jet never opens a lane's summary page that shows hostile markup as live HTML, draws a file from outside the dossier, or reports a stale verification run as current.
- **Means:** Sharper grep assertions for the escaping and parsing gaps (U1, U2). A stale-run line on the checks tile (KTD2, U3). A headless Chromium pass inside the test script that skips when the binary is missing (KTD1, U4).
- **Authority:** The task file `dotfiles--summary-page-test-gaps` and its two open items from PR #231 list the gaps. Jet settled the two open calls on 2026-12-10 (KTD1, KTD2).
- **Stop conditions:** Stop and ask if a new assertion goes red against today's code, since that is a real bug rather than a test gap. Also stop if the headless check cannot drive the page without changing the page's own JS.
- **Execution profile:** One branch (`summary-page-test-gaps`), one draft PR into `development`. Merging is Jet's.

---

## Product Contract

### Summary

`execution-summary.test.sh` gains assertions for every gap the v2 review and PR #231 left open. The checks tile names a stale run. The test script also loads the built page in headless Chromium when the Playwright build is installed.

### Problem Frame

The v2 code review (PR #223) and the inline-SVG PR (#231) found page behaviour that no test exercises. None of it is a known bug. Each gap could regress without a red test. Example: dropping `esc()` on Mermaid source still passes today, because the test asserts only the `<pre class="mermaid">flowchart TB` prefix. Separately, the page counts run outcomes without checking that the run was recorded against the current walkthrough. A revised walkthrough can still show "2/2 passed".

### Requirements

**Escaping and paths**

- R1. Mermaid source is asserted escaped: `-->` appears as `--&gt;`, and a `</pre><script>` payload in the source appears only as text.
- R2. `<script>` and `onerror=` markup fed through a PR description, a glance need and an open-item note appears on the page only in escaped form.
- R3. A diff path that is a symlink inside `summary/diffs/` pointing outside the folder is refused and listed under "Could not read".

**Refusals and outcomes**

- R4. Each hostile-SVG case asserts its own refusal reason text, so one guard cannot hide behind another.
- R5. Verification rows show a `bad` chip for `failed` and a `warn` chip for `skipped`.
- R6. An unmatched line in the last Merge order block, and a Findings row with an outcome outside `fixed`, `fixed-now`, `parked`, are listed under "Could not read".

**Stale run**

- R7. When `run.revision` and `walkthrough.revision` are both integers and differ, the checks tile adds a warning line naming both revisions (KTD2). Otherwise the tile is unchanged.

**Browser check**

- R8. When the Playwright Chromium binary exists, the test script loads the built page with cdnjs blocked and asserts the Markdown plain-text fallback, the sidebar toggle, and a merge-order step opening its PR card (KTD1).
- R9. With `SUMMARY_BROWSER_NET=1`, the script also asserts that Markdown renders, DOMPurify drops hostile markup, and Mermaid draws an SVG.
- R10. Without the binary, the script prints `SKIP: browser check (...)` and the run still passes.

### Scope Boundaries

- No change to page rendering except R7.
- verify-plan writing the `by` field is out of scope.
- Considered and not built: a separate browser-test script. One entry point keeps `bash execution-summary.test.sh` the whole proof.
- Considered and not built: Playwright's Node or Python API. The binary's `--dump-dom` is enough, and the script stays bash plus Python stdlib.
- Considered and not built: showing a run step's unknown outcome on the tile. Nothing writes one today.

### Deferred to Follow-Up Work

- None.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **The browser check lives in the test script and skips without the binary.** (session-settled: user-directed — chosen over a manual-only check: client-side JS otherwise has no red test.) The script looks for `$HOME/.cache/ms-playwright/chromium-*/chrome-linux64/chrome`, then the older `chrome-linux/chrome` layout, newest first. An override env var, `SUMMARY_CHROME`, takes precedence. Every run passes `--no-sandbox --disable-gpu`, as `claude/.claude/skills/diagram/scripts/render-check.sh` does, because AppArmor blocks Chromium's user-namespace sandbox on this machine. The default run also passes `--host-resolver-rules="MAP cdnjs.cloudflare.com 127.0.0.1:9"`, so it needs no network and always gives the same result. Real rendering runs only under `SUMMARY_BROWSER_NET=1`, because it needs cdnjs. Use the Playwright build, not snap Chromium, which cannot read `/tmp`.
- KTD2. **A stale run shows as a warning line on the checks tile.** (session-settled: user-directed — chosen over ignoring the revision: a passed count for a changed walkthrough misleads.) The line reads like "run is for revision 1; walkthrough is now at revision 2" inside the tile's `<small>`, in an `<em class="warn">`, after any failed, skipped or not-run counts. A missing or non-integer revision on either side means no line. `verify-plan.py` already flags the mismatch in its own checks, so the page now agrees with it.
- KTD3. **Clicks are driven by a probe script injected into a copy of the page.** `--dump-dom` cannot click. The test copies the built page and inserts a small script before `</body>`. On `DOMContentLoaded` it clicks `.tog` and a merge-order `a.step` whose card is closed, then writes what it saw into `data-` attributes on `<body>`. The dumped DOM is then grepped. The page's own JS stays untouched. `--window-size=1400,900` keeps the page out of the narrow layout, which starts with the sidebar closed. A fresh `--user-data-dir` under `$WORK` keeps `localStorage` clean.
- KTD4. **Every new assertion is proven by breaking its guard once.** For R1 to R6, the implementer briefly breaks the guarding code and confirms the new assertion goes red, then reverts. Examples: drop `esc()` on the Mermaid body, swap `realpath` for `abspath`, reorder the SVG checks. For U4, each probe assertion must fail with the probe's click removed, and each `SUMMARY_BROWSER_NET=1` assertion must fail when run offline. Nothing of this lands in the diff.

### High-Level Technical Design

The browser pass, directional only:

```text
built page --cp--> probe.html (probe <script> inserted before </body>)
probe.html --chrome --headless=new --no-sandbox --disable-gpu --dump-dom --virtual-time-budget=20000
              [--host-resolver-rules=MAP cdnjs... unless SUMMARY_BROWSER_NET=1]
          --> dom.html --grep--> PASS/FAIL lines
no binary --> "SKIP: browser check (no Chromium at <path>)"
```

### Sequencing

U1 and U2 only add tests and can land in either order. U3 changes code, then adds its test. U4 comes last, because its offline fixture reuses U1's hostile description to check the fallback keeps markup as text.

---

## Implementation Units

### U1. Escaping and path assertions

- **Goal:** Close R1 to R3.
- **Requirements:** R1, R2, R3.
- **Dependencies:** None.
- **Files:** `claude/.claude/skills/track/scripts/execution-summary.test.sh`.
- **Approach:** Extend the main scenario's Mermaid assertion. Add one `hostile` scenario that rewrites the fixture's `prs.json` description, a glance `needs[].text` and an open-item body to carry `<script>PWNED()</script>` and `<img src=x onerror=PWNED()>`. Use the existing `glance` helper pattern with Python edits. Add a `symdiff` scenario: `ln -s ../../../../summary-task.md summary/diffs/link.diff`, which resolves to the copied task file at the scenario root, pointed to from `glance.diffs`. Put the hostile Mermaid source in its own `mermaidesc` scenario, not in `hostile`, so U4's rendering check on the `hostile` page is not fed a diagram Mermaid cannot parse.
- **Execution note:** Follow KTD4 for each assertion.
- **Test scenarios:**
  - Main page has `--&gt;` inside `<pre class="mermaid">`.
  - Main page holds `const ok=window.marked&&window.DOMPurify` and `el.innerHTML=DOMPurify.sanitize(out)`, so dropping the client-side sanitize call goes red in the default run.
  - In `mermaidesc`, a Mermaid source containing `</pre><script>PWNED()</script>` yields `&lt;/pre&gt;&lt;script&gt;` and no raw `<script>PWNED`.
  - In the hostile scenario, each of the three slots holds `&lt;script&gt;PWNED()&lt;/script&gt;` and `&lt;img src=x onerror=PWNED()&gt;`, and the page has no raw `<script>PWNED` or `<img src=x`.
  - The symlinked diff is listed as "path outside summary/diffs/: diffs/link.diff", and the task title does not appear inside a diff span.
- **Verification:** `bash execution-summary.test.sh` passes, and each new assertion has gone red once under KTD4.

### U2. Refusal reasons, outcome chips and unread lines

- **Goal:** Close R4 to R6 and the open item "SVG refusal tests don't pin which guard refused".
- **Requirements:** R4, R5, R6.
- **Dependencies:** None.
- **Files:** `claude/.claude/skills/track/scripts/execution-summary.test.sh`.
- **Approach:** Turn the hostile-SVG loop's list into `payload|reason` pairs and assert `refused: <reason>` per case. The reasons come from `checked_svg` in `execution-summary.py`: "has a DOCTYPE or ENTITY declaration", "not well-formed XML", "root is not an SVG <svg> element", "element script is not allowed", "element foreignObject is not allowed", "attribute onload on <svg> is not allowed", "attribute href on <rect> is not allowed", "attribute style on <rect> is not allowed", "attribute fill on <rect> is not allowed", "attribute marker-end on <path> points outside the drawing", and "element {http://x/foreign}rect is not allowed". The `<` and `>` in reasons appear escaped on the page, so assert the escaped form. Extend the `tiles` scenario with chip assertions. Add one `unread` scenario that appends a bad line to the last Merge order block and a `- blocked | abc1234 | Something` Findings row.
- **Execution note:** Follow KTD4. Reordering the checks in `checked_svg` should turn at least one reason assertion red.
- **Test scenarios:**
  - Each of the 13 hostile cases asserts the reason its payload triggers. The three `marker-end` payloads share "points outside the drawing", so the 11 reasons listed above cover all 13.
  - The `tiles` page holds `class="chip bad"><b>×</b>failed` on S2 and `class="chip warn"><b>!</b>skipped` on S3.
  - The `unread` page lists the Merge order line and the `blocked` Findings line under "Could not read", and other findings still render.
- **Verification:** `bash execution-summary.test.sh` passes.

### U3. Stale run on the checks tile

- **Goal:** R7.
- **Requirements:** R7, KTD2.
- **Dependencies:** None.
- **Files:** `claude/.claude/skills/track/scripts/execution-summary.py`, `claude/.claude/skills/track/scripts/execution-summary.test.sh`, `claude/.claude/skills/track/references/records.md`.
- **Approach:** In the tile block of `build_page`, read both revisions. Treat a `bool` as not an integer, as `verify-plan.py` does. Append the stale line to `rest` when both are integers and differ. Add one sentence to the "Who ran a verification step" area of `references/records.md`, or a sibling paragraph, saying the tile flags a run recorded against an older walkthrough revision.
- **Test scenarios:**
  - `stale` (run revision 1, walkthrough revision 2): the tile holds `<em class="warn">run is for revision 1; walkthrough is now at revision 2</em>` after `1 not run yet`.
  - The fixture as is (both 1): there is no "walkthrough is now at" text.
  - Run revision missing, or a string `"2"`: no stale line, and the page exits 0.
  - All passed and stale: the tile still gets its `<small>` with only the stale line.
- **Verification:** `bash execution-summary.test.sh` passes, and the byte-identical second-run check still passes.

### U4. Headless Chromium pass

- **Goal:** R8 to R10.
- **Requirements:** R8, R9, R10, KTD1, KTD3.
- **Dependencies:** U1, whose hostile scenario page it reuses.
- **Files:** `claude/.claude/skills/track/scripts/execution-summary.test.sh`.
- **Approach:** Add a `browser` function at the end of the script, before the summary line. It resolves the binary (`SUMMARY_CHROME`, then the Playwright glob, taking the newest), or prints `SKIP` and returns. It builds the probe copy per KTD3, runs Chromium with a `timeout 60` guard, and greps the dump. Do not count a skip as a failure, and do not print "all passed" differently.
- **Test scenarios (offline, the default):**
  - Each `[data-md]` element has `white-space: pre-wrap` in its style, and the hostile description's `<script>` stays escaped text.
  - After the probe clicks `.tog`, `<html>` has class `closed` (probe attribute `data-closed="1"`).
  - After the probe clicks the second merge-order step, that PR's `<details>` has `open` (probe attribute `data-opened="pr-dotfiles-202"`).
- **Test scenarios (`SUMMARY_BROWSER_NET=1`):**
  - The PR description's `data-md` element holds a rendered `<p>`, not the raw text. Grep within that element, since the Defaults cards already carry static `<p>`.
  - The hostile description has no `<script>` element and no `onerror` attribute after DOMPurify.
  - The `pre class="mermaid"` element holds an `<svg`. Grep within that element, since the inline SVG diagram already carries one.
- **Test scenarios (skip):**
  - `SUMMARY_CHROME=/nonexistent` and no Playwright binary: the output has one `SKIP: browser check` line, and the exit code is 0.
- **Verification:** Run the script three ways: plain, with `SUMMARY_BROWSER_NET=1`, and with the binary hidden (`SUMMARY_CHROME=/nonexistent` plus `HOME` pointed at an empty directory). Each passes.

---

## Verification Contract

- `bash claude/.claude/skills/track/scripts/execution-summary.test.sh` ends with `all passed`.
- `SUMMARY_BROWSER_NET=1 bash claude/.claude/skills/track/scripts/execution-summary.test.sh` ends with `all passed`. This needs network access to cdnjs. The default run does not cover it, so the implementer runs it before opening the PR and after any change to the page's JS.
- With the Chromium binary hidden, the script prints `SKIP: browser check` and ends with `all passed`.
- `shellcheck` on the test script reports nothing new, if `shellcheck` is installed.
- One manual check closes the open item "Confirm inline SVG renders in a published artifact": publish the fixture's built page once as a private artifact, after writing it under the task dossier, and Jet confirms the SVG diagram and its `.dg` styling show in light and dark. This is outside the suite.

## Definition of Done

- R1 to R10 hold, each backed by a named assertion in `execution-summary.test.sh`.
- Every U1 and U2 assertion has gone red once under KTD4. No mutation is left in the diff.
- The only change to `execution-summary.py` is the U3 stale line, and `references/records.md` documents it.
- The two open items from PR #231 can be closed: refusal reasons by U2, the published-artifact check by the manual step.
- Draft PR into `development` is open. No abandoned probe or experiment code remains.
