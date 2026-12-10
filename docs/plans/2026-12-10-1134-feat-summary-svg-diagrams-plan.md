---
title: Summary page draws diagrams as inline SVG - Plan
type: feat
date: 2026-12-10
artifact_contract: ce-unified-plan/v1
product_contract_source: ce-plan-bootstrap
execution: code
---

# Summary page draws diagrams as inline SVG - Plan

## Goal Capsule

- **Objective:** When Jet opens a lane's execution summary page at `jet-review`, the "How it works" diagrams are clean, readable drawings in light and dark. The checks tile never makes a step that hasn't run yet look like a failure.
- **Means:** `glance.json` `diagrams[]` accepts an `svg` file that the generator checks against an allowlist and inlines, styled by page CSS classes (KTD1, KTD2, KTD3). A small drawing helper ships beside the generator (KTD4). The tile counts passed, failed, skipped and not run yet separately (KTD5).
- **Authority:** The lane prototype frozen in the task dossier (`reference/execution-summary-v2.2.py`, `reference/build.py`, outside the repo) sets the look: its `.dg` CSS and its drawing functions. Its diagram content and key wording are work content and are not carried over.
- **Stop conditions:** Stop and ask if a published artifact strips or refuses inline SVG, or if the allowlist would refuse the helper's own output.
- **Execution profile:** One branch (`summary-svg-diagrams`), one draft PR into `development`. Merging is Jet's.

---

## Product Contract

### Summary

A diagram in `summary/glance.json` names either an SVG file under `summary/diagrams/` or Mermaid source. The generator parses each SVG file and refuses any it does not fully trust. It inlines the rest, re-serialized, and page CSS styles them through classes. A key explains the box styles. `track/scripts/diagram.py` draws such SVGs, and the summary stage now says to use it. The checks tile shows passed out of total and lists failed, skipped and not-yet-run steps beside that.

### Problem Frame

Jet found the Mermaid diagrams on the merged summary page (PR #223, the v2 page) hard to read and asked for SVG. The lane that raised this hand-drew SVGs in a prototype, and Jet liked the result. Separately, Jet read the tile "2/8 checks passed" as six failures. None had failed: five steps could only run after merge, and one was skipped.

### Requirements

**Diagrams**

- R1. Each `diagrams[]` entry has a `title`, an optional Markdown `caption`, and exactly one of `svg` (a path relative to `summary/`) or `mermaid` (KTD1).
- R2. An `svg` diagram renders as its figure with the SVG inline, styled by the page's `.dg` classes so it follows light and dark.
- R3. An SVG file that is missing, outside `summary/diagrams/`, not well-formed XML, or holding anything outside the allowlist is left off the page and listed under "Could not read" with the reason (KTD2). The rest of the page still builds.
- R4. The page loads Mermaid only when at least one diagram uses `mermaid`.
- R5. A key under the diagrams names the box styles "new in this change", "removed" and "unchanged". It appears only when an inlined SVG uses one of those classes (KTD3).

**Drawing helper**

- R6. `track/scripts/diagram.py`, Python standard library only, draws boxes, pills, cylinders, diamonds, labelled frames and labelled edges as SVG that uses only the page classes and passes R3's allowlist (KTD4).
- R7. The helper has a non-work example: the track lane's stage handoff.

**Checks tile**

- R8. The tile reads "<passed>/<total> walkthrough steps passed". A second line lists the non-zero counts of failed, skipped and not run yet. Failed is coloured as bad (KTD5).
- R9. A walkthrough step with no entry in `run.steps`, or with outcome `not-run`, counts as not run yet.

**Docs**

- R10. `references/records.md` documents `svg`, the allowlist in one line, the classes and the helper. The summary stage in `tracks/lane.md` says to draw diagrams with the helper.
- R11. Fixtures, examples and the helper hold no work content.

### Scope Boundaries

- Mermaid stays as is. Only its loading becomes conditional.
- No change to how diffs, PR cards or the Verification section render.
- The other summary-page test gaps belong to `dotfiles--summary-page-test-gaps`, which runs after this merges.
- Considered and not built: rewriting SVG ids per figure to avoid collisions between diagrams. The helper already prefixes its ids with a per-diagram uid. A collision would only swap arrowhead markers of the same shape. A report of a broken diagram on a real page would change this.
- Considered and not built: a size cap on SVG files. The agent writes them, and the page is reviewed by eye.
- Considered and not built: a reason why a step is pending, such as "waits for merge". `verify.json` has no field for it, and inventing one would change a record format.

### Deferred to Follow-Up Work

- None.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **`svg` and `mermaid` are alternatives; each diagram carries exactly one.** (session-settled: user-directed — chosen over dropping `mermaid`: summaries already written with Mermaid keep rendering.) An entry with both or neither fails the glance shape check, and the whole glance goes under "Could not read", as any other shape error does today.
- KTD2. **Refuse, never strip.** The generator parses the file with `xml.etree.ElementTree` and refuses the whole file on any of these:
  - a `<!DOCTYPE` or `<!ENTITY`
  - an element outside `svg, g, defs, marker, path, rect, circle, ellipse, line, polyline, polygon, text, tspan, title, desc`
  - an attribute outside this list: `x, y, x1, y1, x2, y2, cx, cy, r, rx, ry, width, height, d, points, viewBox, xmlns, text-anchor, dominant-baseline, class, id, role, aria-label, aria-hidden, marker-start, marker-end, markerWidth, markerHeight, refX, refY, orient`. This rules out every `on*` attribute, `style`, `href`, and paint attributes such as `fill`, `stroke` and `color`, which would hardcode colours that break in one theme.
  - a `url(...)` value that is not a local `url(#id)`

  It inlines the re-serialized tree, never the file's bytes. Stripping leaves a file that looks fine but has been quietly changed, and a filter that tries to repair input is the easier one to get wrong. Refusing everything outside a short allowlist keeps the check small.
- KTD3. **Styling lives in the page, not in the SVG.** The prototype's `.dg` CSS carries over, recoloured from its hardcoded purple to the page's `--accent`, `--bad`, `--muted`, `--line`, `--ink` and `--bg` variables. The rules are scoped under `.dg .svg` (the wrapper U2 puts around an inlined SVG), never bare `.dg`, so the SVG Mermaid draws inside the same figure keeps its own sizing and text styles. The arrowhead's fill comes from a page rule on the marker path's class, not a `fill` attribute. Because `<style>` and paint attributes are refused (KTD2), every diagram follows the page theme. The key's wording is generic.
- KTD4. **The helper is a library with an example, not a diagram store.** `diagram.py` exposes an `Svg` class taken from `reference/build.py`, with a required uid that prefixes marker ids. `python3 diagram.py --example <out.svg>` writes the lane-handoff example. The test fixture's SVG is that example's output, and a test checks the two still match, so the helper and the allowlist can't drift apart.
- KTD5. **The tile counts outcomes, not just passes.** Counting uses the same "no entry means not-run" rule the Verification section already applies (`scripts/execution-summary.py:627`). The headline number stays passed/total, so the tile reads the same when everything passed.

### Assumptions

- A claude.ai artifact renders inline SVG with page CSS. The lane's published prototype page does this (assumed 2026-12-10, reported by the lane).
- No summary page so far needs Mermaid beyond the lane pages already published (assumed 2026-12-10, from the brief).
- Research ran inline (the generator, its tests, the fixture, the prototype and `build.py`). No research agents were dispatched, because the change follows patterns already in the file, such as `read_diff`'s path check and `glance_shape_error`.

---

## Implementation Units

### U1. Drawing helper

**Goal:** A generic, importable SVG drawing helper with a non-work example.
**Requirements:** R6, R7, R11; KTD4.
**Dependencies:** none.
**Files:** `claude/.claude/skills/track/scripts/diagram.py` (new); `claude/.claude/skills/track/fixtures/summary-task/dossiers/summary-task/summary/diagrams/lane-handoff.svg` (new, generated); `claude/.claude/skills/track/scripts/execution-summary.test.sh`.
**Approach:**
1. Take `Svg` (text, box with optional pill, cyl, diamond, frame, edge, render) from `reference/build.py`. Leave the module-level diagram code behind.
2. Add a `--example <out.svg>` entry point drawing build → review → summary → jet-review as boxes in a frame, with labelled edges and one box each of the `new`, `dim` and `gone` styles, so the key has something to show.
3. Fix the prototype's `text` class from `t` to the classes the page CSS actually styles.
4. Give the marker's arrowhead path a class (`ah`) instead of `fill="currentColor"`, so the output uses no paint attributes (KTD2, KTD3).
**Patterns to follow:** `reference/build.py` (dossier); the standard-library-only rule in `execution-summary.py`'s docstring.
**Test scenarios:**
- Running `diagram.py --example` into a temp file gives bytes identical to the committed fixture SVG.
**Verification:** The example opens in a browser as a readable drawing.

### U2. Generator inlines sanitized SVG diagrams

**Goal:** `diagrams[].svg` renders inline, hostile or broken files are refused, and Mermaid loads only when used.
**Requirements:** R1–R5; KTD1, KTD2, KTD3.
**Dependencies:** U1 (fixture SVG).
**Files:** `claude/.claude/skills/track/scripts/execution-summary.py`; `claude/.claude/skills/track/scripts/execution-summary.test.sh`; `claude/.claude/skills/track/fixtures/summary-task/dossiers/summary-task/summary/glance.json`.
**Approach:**
1. `glance_shape_error`: each diagram has a string `title` and exactly one of string `svg` or string `mermaid`.
2. Add `read_svg(dossier, rel, unread)`, mirroring `read_diff`: the path must resolve inside `summary/diagrams/`. Parse, walk and check the tree against KTD2. On any failure, add one `unread` row naming the file and the reason, and return None.
3. Re-serialize with the SVG namespace registered as the default, so the output carries no `ns0:` prefixes. The output must be deterministic, so the same records still give the same bytes.
4. Render an `svg` figure as `<div class="svg">` holding the inlined SVG. Render `mermaid` figures as today. Leave out any figure whose SVG was refused.
5. Add the diagram CSS scoped under `.dg .svg` (KTD3), including the `ah` arrowhead rule, and the key, shown only when an inlined SVG has a `new`, `gone` or `dim` class.
6. Add `MERMAID` to the scripts only when some diagram has `mermaid`.
7. Update the module docstring, which names Mermaid as the diagram renderer.
8. `main()` prints each "Could not read" row to stderr and still exits 0, so the unattended summary stage sees a refused diagram before it publishes.
**Patterns to follow:** `read_diff` (`scripts/execution-summary.py:298`) for the path check and the unread row; the existing diagram render at `:585`.
**Test scenarios:**
- The fixture glance has one `svg` diagram (the U1 example) and one `mermaid` diagram. The page holds the inlined `<svg`, the figure title, the caption, the key and the Mermaid script.
- Only an `svg` diagram: the page has no `mermaid.min.js`.
- The SVG path names a missing file: the figure is absent, "Could not read" names the file, and the page still builds with exit 0.
- The SVG path is `../prs.json` or an absolute path: refused as outside `summary/diagrams/`.
- Hostile SVGs, one test each, all refused with the hostile content absent from the page: a `<script>` element, an `onload` attribute, a `<foreignObject>`, `href="javascript:…"`, a `style` attribute holding `url(http…)`, and a `<!DOCTYPE>` with an entity.
- Malformed XML: refused as not well-formed.
- An entry with both `svg` and `mermaid`, and one with neither: a glance shape error, reported under "Could not read".
- An SVG with no `new`, `gone` or `dim` class: no key.
- Running twice gives byte-identical pages.
- The U1 example passes the sanitizer unchanged: no refusal row, and the inlined SVG holds the example's boxes and labels.
- The page CSS holds no bare `.dg svg` or `.dg text` selector, so Mermaid output is not restyled.
- A refused SVG prints its "Could not read" row to stderr, and the exit code stays 0.
**Verification:** The fixture page shows the example diagram in light and dark, and the existing tests still pass.

### U3. Checks tile shows each outcome

**Goal:** The tile can't be read as failures when steps are only pending.
**Requirements:** R8, R9; KTD5.
**Dependencies:** none.
**Files:** `claude/.claude/skills/track/scripts/execution-summary.py`; `claude/.claude/skills/track/scripts/execution-summary.test.sh`.
**Approach:** Count each walkthrough step's outcome (absent counts as `not-run`). The tile's number stays passed/total. Its label becomes "walkthrough steps passed", with a second line built from the non-zero counts in this order: failed (in the bad colour), skipped, not run yet.
**Patterns to follow:** The existing tile tuple list at `scripts/execution-summary.py:556` and the outcome lookup at `:627`.
**Test scenarios:**
- The fixture (S1 passed, S2 with no entry): "1/2", "walkthrough steps passed", "1 not run yet", and no "failed" or "skipped".
- One step each of passed, failed, skipped and not-run plus one absent: "1/5", "1 failed", "1 skipped", "2 not run yet".
- All passed: "2/2" and no second line.
- Update the existing assertions that match "checks passed" (`execution-summary.test.sh:109,132,195`) to the new label.
**Verification:** The tile reads correctly in each case above.

### U4. Document SVG diagrams and the helper

**Goal:** The summary stage draws diagrams with the helper by default.
**Requirements:** R10, R11.
**Dependencies:** U1, U2.
**Files:** `claude/.claude/skills/track/references/records.md`; `claude/.claude/skills/track/tracks/lane.md`.
**Approach:**
1. records.md: change the glance example to an `svg` diagram. Document `svg` (path under `summary/diagrams/`), the one-of rule, the allowlist in one sentence, the classes (`box`, `box.new`, `box.dim`, `box.gone`, `frame`, `fl`, `edge`, `edge.dash`, `el`), that a refused file shows under "Could not read", and the helper's usage. Keep the Mermaid paragraph as the alternative.
2. lane.md summary stage: "add diagrams" now says to draw them as SVG with `diagram.py` into `summary/diagrams/`. After running `execution-summary.py`, fix every diagram or diff it reports as unread on stderr and rerun it before publishing.
3. Write the prose through `unslop`.

**Test expectation:** none (documentation only).
**Verification:** A fresh reader of records.md can write a valid `svg` diagram entry without reading the generator.

---

## Verification Contract

- `bash claude/.claude/skills/track/scripts/execution-summary.test.sh` passes, including the new scenarios in U1–U3.
- The fixture page, opened in a browser in light and dark at 1280 px, shows the example SVG readable, with the key, and the tile with "1 not run yet".
- The published artifact check: publish the fixture page once as a private artifact and confirm the SVG renders. This is the stop condition in the Goal Capsule.

## Definition of Done

- U1–U4 landed on `summary-svg-diagrams`, with tests green.
- A draft PR into `development` whose description covers the new `svg` input, the refusal rules, the tile change and how to test.
- The coordinator (`dotfiles--coordinator`) is told the PR is up.
