---
title: System view on the review page - Plan
type: feat
date: 2026-12-18
topic: system-view
artifact_contract: ce-unified-plan/v1
product_contract_source: lane-design-record
execution: code
---

# System view on the review page - Plan

**Target repos:** `wb-store` (the review server and page, units U1-U7) and `dotfiles` (the spec-writing skill and the comprehension test, U8-U10). Paths below say which repo they belong to.

## Goal Capsule

- **Objective:** a reader opens a change on the wb review page and sees what it does to the system and why, element by element, tied to the real code lines, without reading the diff file by file.
- **Product authority:** Jet. The design record for this task (`DD1`-`DD24`, `DI1`-`DI6`, `DA1`-`DA4`) is the product contract; each requirement below cites the IDs it serves. The round-6 mockup in the task's dossier is the approved look.
- **Means:** an agent writes a spec into the task's dossier; wb-store validates it against the page's own diff and derives every rule-set field (layout, risk level, "older", counts) in Go; a thin `system.js` draws the result (KTD1, KTD3).
- **Authority:** requirements win on behaviour; KTDs win on mechanism within them; a unit overrides neither.
- **Stop conditions for the build:** a requirement proves unbuildable as written; a unit would change a design-record decision; the comprehension rerun (U10, after U6b) meets its stop rule: the System view alone trails raw by 4 or more points and the added-value comparison shows no verified extras on 2 of 3 samples, or any gain rests on `why` items sourced only from the PR body. (The first run's condition, System lower than raw, was met on 2026-12-20; see Plan changes.)
- **Execution profile:** test-first in Go for every server rule (U1-U7); `system.js` stays pure drawing, checked by the walkthrough and a headless-browser pass, since wb-store has no JS test harness.
- **Who ships:** the agent opens one draft PR per unit, stacked per repo; Jet merges.
- **Open blockers:** none.

---

## Product Contract

### Summary

The wb review page gets a third view, System, beside the All and One layouts and the Structure overlay. It opens with an overview of the system, the change and who sees a difference, then a lane diagram of the elements the change touches, then one section per element: a one-line reason, the element's own hunks with key lines labelled, and a caption with was/now, the risks and choices, and what it connects to. An agent writes the content as a spec file in the task's dossier; the page draws it and makes no model call. Four stacked additions follow the core: example requests and messages, UI capture stills, definition hover and jump, and CI Terraform plan rows. A skill in dotfiles tells the agent how to write the spec, and a comprehension test checks that the view helps a reader.

### Problem Frame

The review page shows a change as files and lines (All, One) and as names and folders (Structure). Neither says which components, flows or behaviours the change alters, or why. `/review-guide` comes closest but runs per PR at high cost on a separate page, and it is framed around where to spend review time. The design stage settled where the view lives, what it reads and what it looks like over six mockup rounds; this plan builds it.

### Requirements

**Spec and validation**

- R1. An agent writes the view's content as one spec file in the task's dossier; the page draws only the spec and the repo's git data, with no model or network call. (DD5, DI2)
- R2. The spec draws on the diff always, plus the task's plan, decisions and design record when present, with the PR body and commits as fallback; every reason, risk, pro, con, example and definition cites its source or carries an amber "no source" flag that Checks counts. (DD6, DI1)
- R3. The server checks the spec against the diff the page drew: every hunk sits under an element or in the counted "not on any element" group, and every cited line holds its quoted text on the view's new side. (DD7, DI3)
- R4. A spec that fails validation shows its errors in place of the view, and a spec written for another head commit is drawn under a "stale" banner. (DD5)
- R5. The agent states each risk's level and the server recomputes it from the rubric, flagging any mismatch: unguarded on a live path is red, unguarded elsewhere amber, guarded an outline, and an unread record alone never red. A rollout risk that names a release, stage or environment it did not read shows as "not checked" and never sets red. (DD13)
- R6. A risk in code the diff did not add is tagged "older" only when the spec names the added line that reaches it; a failure path the diff itself opens is never tagged "older". (DD16)
- R7. Each hunk carries a one-line reason; changed lines no reason covers are counted in the bottom bar, and Send warns but still sends. (DD14)
- R8. A reason citing only the PR text, the commit message or the change's own added lines counts as explained and is counted as "restated" in Checks. (DD15)
- R9. Code comments claiming every, never or always are judged when on key lines; the rest are listed in Checks as not judged. (DD17)

**The view**

- R10. System is a third view, toggled from the layout buttons and a key, beside All, One and Structure; the existing layouts and the Structure overlay render exactly as before. (DD1, DI4)
- R11. The page opens with an overview (the system, this change, who sees a difference), then the lane diagram, which folds to a sticky mini diagram on scroll, then one section per element, key parts first and then along the request path. (DD8)
- R12. The diagram is laid out by rule: one lane per deploy unit with each box tagged by repo, and column = longest path from a source; the spec may give lane order and column pins, and a pin that breaks edge direction fails validation. (DD10, DD11)
- R13. Edges show kind, change and an interface label; unchanged and affected boxes show a one-line role. (DD12)
- R14. Each element section shows a reason header whose number badge carries the risk colour, then the code with key lines marked and labelled, highlighted as in the diff, and the caption (was/now, against/for/chose with at most three Against items and "+N more", from/to) beside the code at 1200px or wider and above it otherwise, with no toggle. (DD2, DD9, DD13)
- R15. A comment on an element or claim is saved as an ordinary line comment that quotes the claim, on the claim's line or else the element's first key line, in the existing draft format. (DD19, DI5)
- R16. Keys: j/k move between elements, number keys jump to key parts, x and Shift+X walk risks, g returns to the diagram, ? lists the keys. (DD23)
- R17. The view uses the page's dark themes only. (DI6)
- R18. The view holds a density budget: the overview stays within a fixed height at 1440px wide, each element shows a capped number of words above its first code line, and Checks lists flagged items only. (DD8, DD9)

**Stacked additions**

- R19. Backend changes can carry example requests and messages (HTTP, websocket, pub/sub, MQTT) with Path, Read by and Comes back rows; each cites its send lines, validation fails when those lines hold no send call, and values are flagged "illustrative". (DD21)
- R20. UI changes can carry a section of stepped before and after stills plus loading, error and empty states, read from `<dossier>/captures/` through one allow-listed route, with pins that jump to code; with no capture the page says so. (DD20)
- R21. Names in the view's code hover to their definition and jump to it, built from wb-store's declaration parsers over the changed files plus spec-listed outside names the server confirms; `x.Method` links only when exactly one type has that method, else the card lists the candidates as "depends on receiver type". (DD22)
- R22. A Terraform change shows per-root plan counts and resource addresses plus the rows from each PR's latest CI plan comment per environment, with a link; a row whose commit is not the PR head is flagged stale, and a plan the CI cut off at 65k characters is flagged as partial. (DD18)

**Agent side and proof**

- R23. A dotfiles skill tells an agent how to write the spec: what to read, the source rules, the rubric, and how-tos for captures and CI plan rows; it ends by running wb-store's spec check. (DD5, DD6, DD18, DD20)
- R24. A comprehension test runs on the first build and again at the end, with two comparisons. Floor: one fresh agent answers five fixed review questions from the raw PR and diff, another from the System view alone. Added value: both get the PR body and commits, one adds the diff, the other the System view, and a blind auditor checks each claim the digest does not cover against the code. All answers are scored against the sample's digest. (DD24 as amended 2026-12-23, DA1)

### Key Decisions

- **The view lives on the review page, not on a page of its own.** (session-settled: user-directed — chosen over a /review-guide section or a page per PR: it serves any task branch locally, beside the existing views) Governs R10.
- **The spec is agent-written; wb-store makes no model call.** (session-settled: user-directed — chosen over a model call inside wb-store: keeps the server deterministic and testable) Governs R1, R2.
- **v1 includes the four follow-ons sized S or M; L and larger is deferred.** (session-settled: user-directed — chosen over deferring all four: Jet's sizing rule, `v1-followup-sizing.md` in the dossier) Governs R19-R22.

### Scope Boundaries

- Line-level review stays with the All and One layouts and `/ce-code-review`.
- The view does not duplicate the Lane execution summary, which may link to it.
- No planning canvas.

### Deferred to Follow-Up Work

- A reusable harness that builds and runs any repo at two commits for captures (DD4).
- Resolving `x.Method` by receiver type with go/types or tsserver (DD4).
- Terraform-specific definitions (module and resource address resolution) and changed-resource neighbours on the diagram (DD4). The branch they waited on has since merged as wb-store PR #37, so this is parked as its own task now; v1's name index takes whatever the existing parsers return, `.tf` included, and does nothing Terraform-specific.
- Recordings of UI changes (DD4).

### Considered and not built

- **Caching the validated spec across requests.** The spec is small and the agent rewrites it between loads; Structure recomputes per request too. Build it if a large spec loads slowly.
- **A JS test harness for wb-store.** No harness exists; the server owns every rule (KTD3) so Go tests cover them, and the walkthrough plus a headless-browser pass covers drawing. Build it if a drawing bug escapes twice.

---

## Planning Contract

### Key Technical Decisions

- KTD1. **System is an unsaved overlay, like Structure.** It is a flag in the page script with a lazy `/t/<stem>/system?snap=…` route, a layout button and the key `m`; `Settings.Layout` stays `all|one`, so no settings migration. While the overlay is on it takes j/k, 1-9, x/X, g and ? as Structure's key handler does. Serves R10, R16.
- KTD2. **One spec per task at `<dossier>/system/spec.json`, covering every repo the task spans.** It records base and head per repo key; elements and claims each name their repo (DD11 tags boxes by repo). The review page builds one snapshot per repo, so the validator checks claims, hunk coverage and staleness only for the page's repo and draws other repos' elements as context with no hunk check. Captures live in `<dossier>/captures/` (DD20). The server reads the dossier and never writes there, as the README's "What writes" rule requires. Serves R1, R3, R4.
- KTD3. **The server derives every rule-set field; `system.js` only draws.** Layout positions, edge ports, risk levels, the "older" tag, coverage, line counts, restated counts and the Against ordering are computed in Go and returned as JSON. wb-store has no JS tests, and the prototype's worst faults were in rules computed in page code. `graph.js` is the precedent for a thin, pure drawing file. Serves R3, R5, R6, R12.
- KTD4. **Elements claim hunks by file glob or `path:a-b` new-side range, first match wins.** Hunks have no IDs in wb-store (`diff.go`), so the spec cites positions and the server maps each hunk in `snap.v.Files[].Hunks` to the first element that claims it; unclaimed hunks go to "not on any element", and test files to their element by path rule as in the prototype. Serves R3, R7.
- KTD5. **Key lines cite claims, and claims are checked on the new side.** A spec claim is `{file, line, has}`; the server reads the new side with the same function Structure uses (`newSideBytes`, so worktree views read the worktree) and fails validation when the line does not hold `has`. Serves R3, R5, R19.
- KTD6. **The System diff is rendered by the server's existing row renderer, with a System-aware file lookup for comments.** Element sections reuse `renderRows` and the chroma highlighter, wrapped in containers that carry the same file attributes as a `.file` section. `review.js` finds files through `fileEl(path)`, a map built once at load from `#files .file`, and one file's hunks can sit under several elements, so the comment helpers (`startComment`, `placeInDiff`, `removeThread`, the hash in `draftPayload`) take a lookup that, while System is on, finds the container holding that path and line. Drafts keep the existing format. A second JS renderer would duplicate thread placement. Serves R14, R15, DI5.
- KTD7. **`wb-store system check <stem> [--repo <key>]` prints the same validation as the page.** It mirrors `wb-store graph`: it builds the view from the task's worktree and base for the named repo (default: the task's first), runs the validator and exits non-zero on errors, so the writing agent can loop without opening the page. Serves R4, R23.
- KTD8. **The rubric's inputs are facts in the spec; the level is derived.** Each risk carries `guard`, `scope` (code or rollout), `live` (the path runs today, shown by a read line or record), `unread` hops and an optional `reached_by` claim. The server sets the level (fixing the prototype, which never produced red), compares it with the agent's stated level, and lists any mismatch in Checks. "Older" needs a `reached_by` claim on an added line and no added line among the risk's own cited lines. Serves R5, R6.
- KTD9. **The definition index is opt-in on the highlighter.** A per-request name index wraps `highlighter.line`; with no index (every All and One caller) the output is byte-identical. `Decl` has a start line only, so jumps land on the declaration line and element extents come from the spec, not from `Decl`. Serves R21, DI4.
- KTD10. **The spec format is documented in wb-store; the process lives in the dotfiles skill.** `docs/system-spec.md` in wb-store is the single owner of field names and rules, next to the validator; the skill links it and owns what to read, how to apply the rubric, and the capture and CI how-tos. Serves R23.

### High-Level Technical Design

How a spec becomes the view:

```mermaid
flowchart TB
  A[Agent with system-view skill] -->|reads diff, plan, decisions, design record, PR| S[dossier/system/spec.json]
  A -->|Playwright stills| C[dossier/captures/ + frames.json]
  A -->|loops| K[wb-store system check]
  K --> V
  P[Review page load] --> SN[page snapshot: View, Files, Hunks]
  R["/t/stem/system?snap="] --> V[Validator + derivations in Go]
  S --> V
  SN --> V
  V -->|errors| E[error list in place of view]
  V -->|ok| J[JSON: layout, elements, rendered hunk rows, levels, counts, checks]
  J --> D[system.js draws overview, lanes, mini diagram, sections]
  D -->|c on a claim| DR[existing draft route]
  CI["/t/stem/capture/file"] --> D
```

What the validator does, in order (directional):

```mermaid
flowchart TB
  L[load spec, schema check] --> H[head matches view? else mark stale]
  H --> CL[check every claim on the new side]
  CL --> M[map hunks to elements by glob or range; count the rest]
  M --> G[graph: endpoints exist, acyclic, pins keep edge direction]
  G --> LY[layout: lanes in spec order, column = longest path, ports]
  LY --> RK[risk levels and older tag by rule; compare stated levels]
  RK --> CT[counts: uncovered lines, restated, no-source, unjudged comments]
  CT --> BG[density budget: words above first code line, flags per element]
```

### Assumptions

- The task's base and head can be resolved for `wb-store system check` the same way the review page resolves them for a task stem.
- A Lane task's stacked branches each get the spec for the branch under review; when the page views a different head than the spec records, R4's stale banner is enough for v1.
- The five comprehension questions are generic, not per sample: what the change does to the system, who sees a difference, what can go wrong, what was chosen over what, and what the change leaves out. The bake-off sample digests in the dossier are the scoring key.

### Sequencing

Two stacks, merged in this order: wb-store U1 → U2 → U3 (core), then U4, U5, U6, U6b, U7 each on the core; dotfiles U8 after U3 is pushed, U9 after U7, U10's first run after U8, its rerun after U6b and the skill's why/left_out steps, and its final run after U9. U7 and U9 wait until the rerun clears its stop rule. U4-U7 are independent of each other and stack in that order only to keep one chain.

### Plan changes

- 2026-12-23: U10's first run scored System 18/30 against raw 28/30, meeting the stop condition. Jet chose to fix the spec and rerun (decision "How the build responds to the first comprehension run"). Added U6b (`ground.why`, `ground.left_out`, Chose `over`, spec-doc and check fixes, coverage rule); amended R24 and the stop condition to two gating comparisons (decision "A test that the System view helps understanding", superseding the 2026-12-18 one); added a thin-PR fourth sample, reported only (decision "A thin-PR sample in the comprehension rerun"); U7 and U9 wait for the rerun.

---

## Implementation Units

### U1. Spec format, loader and validator

- **Goal:** wb-store loads `<dossier>/system/spec.json`, checks it against the page snapshot and derives every rule-set field, reachable from a GET route and a CLI.
- **Requirements:** R1, R2, R3, R4, R5, R6, R7, R8, R9, R12
- **Dependencies:** none
- **Files (wb-store):**
  - `internal/review/system.go` (spec types, load, validate, derive)
  - `internal/review/system_layout.go` (lanes, columns, ports)
  - `internal/review/system_risk.go` (rubric, older tag)
  - `internal/review/server.go` (route `sub == "system"`)
  - `internal/web/server.go` (export the `realPath`/`inside` containment helpers the `dossier()` handler uses; the review package already imports `web`)
  - `internal/review/dossier.go` (safe dossier read on top of those helpers: stem check, regular file)
  - `cmd/wb-store/system.go` (`system check`)
  - `docs/system-spec.md`
  - tests: `internal/review/system_test.go`, `system_layout_test.go`, `system_risk_test.go`, `dossier_test.go`, `internal/review/testdata/system/*.json` (invented specs)
- **Approach:**
  1. Seed the Go types from the prototype's manifest shape (change, lanes, claims, ground, elements with files/keys/items, edges, sees), not its 80-field compiled sample.
  2. Validate in the order of the second diagram above; collect all errors rather than stopping at the first.
  3. Port the prototype's useful gates as checks: first source may not be context only, a `code` source must name a hunk on the page, universal words need a checked source, a risk label keeps its condition word, no `file:line` typed into prose.
  4. Derive the risk level (KTD8) and the "older" tag; never accept an agent-written origin.
  5. Apply the round-6 word caps as Checks warnings: system 32, was 26, now 26, who-sees 18, role summary 30, risk label 18 words.
  6. Return JSON with no hunk rows yet; U3 adds them.
- **Patterns to follow:** `structure.go` (`pageSnapshot`, route shape, `newSideBytes`), `tfgraph_read.go` route test, `internal/web/server.go` `dossier()` with `realPath`/`inside` for the safe read, `cmd/wb-store/graph.go` for the CLI.
- **Execution note:** test-first; write the fixture specs and failing tests before the validator.
- **Test scenarios:**
  - A valid fixture spec over a temp repo returns JSON with every hunk mapped and counts that add up (mapped + not on any element = all hunks, with test-file hunks counted under their element).
  - On the two-repo page fixture, one spec validates on each repo's page: claims and coverage are checked for that page's repo only, and the other repo's elements come back as context.
  - A hunk no glob or range claims lands in "not on any element" and is counted.
  - A claim whose line does not hold its `has` text fails with the file, line and expected text.
  - A claim on a worktree view reads the dirty worktree, not HEAD.
  - A spec whose head differs from the view's head returns `stale: true` and still validates.
  - A missing spec returns a "no spec" state, not an error; a malformed one returns its parse error.
  - A stem that fails `IsTaskStem`, a spec path that is a symlink out of the dossier, or a directory is refused.
  - An edge to an unknown element, a cycle, and a column pin that puts a target left of its source each fail validation.
  - Layout: a four-lane, fifteen-element graph places every element in lane order with column = longest path from a source; two outgoing edges from one element get distinct ports.
  - Rubric: unguarded live risk → red; unguarded non-live → amber; guarded → outline; risk resting only on an unread record → amber; a rollout risk with an unread hop → "not checked", not counted in the element's level; stated level differing from the derived one → a Checks mismatch.
  - Older tag (VERDICT fault 1): a risk whose cited failure path includes a line the diff adds is not tagged "older"; one whose own lines are all unchanged and whose `reached_by` claim is an added line is tagged "older"; one with no `reached_by` is not.
  - Restated: a reason citing only the PR body is counted restated and still counts as explained.
  - A key-line comment saying "always" is listed as judged; one off key lines is listed as not judged.
  - `wb-store system check` exits 0 on the valid fixture and non-zero on a broken one, printing the same errors as the route.
- **Verification:** `go test ./internal/review/...` passes with the new tests; `wb-store system check` on the fixture prints no errors.

### U2. The System overlay: overview and lane diagram

- **Goal:** the page gains the System button, key and overlay, drawing the overview, the lane diagram and the sticky mini diagram from U1's JSON.
- **Requirements:** R10, R11, R12, R13, R16, R17, R18
- **Dependencies:** U1
- **Files (wb-store):**
  - `internal/review/templates/system.js` (new, pure drawing)
  - `internal/review/templates/review.js` (flag, loader, key handler, status bar)
  - `internal/review/templates/page.html` (button, popover button, `#system` container, help-table rows, script tag)
  - `internal/review/templates/review.css`
  - `internal/review/page.go` (`staticTypes` adds `system.js`)
  - `README.md` (keys)
  - tests: `internal/review/page_test.go` (button, script and help rows present; All/One output unchanged), `internal/review/server_test.go` (static `system.js` served)
- **Approach:**
  1. Copy Structure's wiring (`setStructure`/`loadStructure`, `body.st`, `syncChrome`).
  2. Draw the SVG in `system.js` from server positions, as `graph.js` does; risk colours come from the derived level only, and each badge also carries the level as text in its title and accessible name, so red and amber differ by more than colour.
  3. The mini diagram follows the round-6 mockup: it shows once the diagram scrolls out, marks the element in view, and a click jumps to that element.
  4. Draw the overlay's other states: a loading line while the route is in flight; "No system spec for this task" naming `<dossier>/system/spec.json` and `wb-store system check`; the validation error list (R4); a failed request with a retry.
  5. Escape every spec string, or render it with `web.Markdown` on the server.
- **Patterns to follow:** Structure overlay in `review.js` and `page.html`; `graph.js`; the round-6 mockup's diagram and mini diagram (dossier `mockups/round6.html`).
- **Test scenarios:**
  - The page HTML carries the System button in both places, the `#system` container, the `m` row in the help table and the `system.js` script tag.
  - The All and One page bodies for a fixture diff are byte-identical before and after this unit (golden comparison).
  - `GET /static/<build>/system.js` returns JavaScript; an unknown static name still 404s.
  - A spec string holding `<script>` reaches the page escaped.
  - The route returns distinct states for no spec, an invalid spec and a valid one, and the page draws a message for each.
- **Verification:** on a real task with a spec, `m` opens the view, the diagram shows lanes and edges, the mini diagram appears on scroll and its clicks jump, `g` returns to the diagram, the overview is at most 200px tall at 1440x1000 (the mockup's 170px cap after Jet's approved 7% text increase), and the browser console shows no errors and no outside requests. On a task with no spec, `m` shows the no-spec message.

### U3. Element sections, captions, comments and the bottom bar

- **Goal:** each element shows its reason header, its own hunks rendered by the server with key lines labelled, the caption beside or above, and comments that save as line drafts.
- **Requirements:** R7, R14, R15, R16, R18
- **Dependencies:** U2
- **Files (wb-store):**
  - `internal/review/system.go` (render each element's hunks with `renderRows` into file-attributed containers)
  - `internal/review/templates/system.js`, `review.js` (sections, Against ordering from the server, "+N more", x/X walk, j/k and number keys moving focus to their target, claim comment anchor, the System-aware file lookup for the comment helpers (KTD6), bottom bar counts, Send warning)
  - `internal/review/templates/review.css` (caption beside at 1200px or wider, above below that)
  - tests: `internal/review/system_test.go`, `internal/review/state_test.go`
- **Approach:** the server returns pre-rendered row HTML per element (KTD6); the page places it inside a container carrying the file's attributes, and the comment helpers find it through the System-aware lookup. The "not on any element" group renders as a last section, headed with its hunk and line counts, folded by default as in the mockup, with the same rows and comment support as an element. A claim comment computes its anchor (claim line, else the element's first key line) and posts through the existing draft route with the claim quoted in the body.
- **Patterns to follow:** `renderBody`/`renderRows` in `page.go`; `startComment`, `placeThread`, `addComment` in `review.js`; prototype `claimAnchor`.
- **Test scenarios:**
  - An element's rendered rows carry the same `data-nl` and gutter attributes as the same lines in All.
  - Key-line labels land on the claimed lines and nowhere else.
  - A draft built from a claim on an added line passes `Draft.validate` with side `new` and the claim's line; one on an element without a claimed line falls back to the first key line.
  - An element with five Against items returns them in rubric order with the first three marked shown and a count of two more.
  - Uncovered-line and restated counts in the JSON match the fixture's hand count.
  - The "not on any element" section's rows carry the same file attributes as their lines in All.
- **Verification:** on a real task, a comment typed on a claim shows its thread in the System section, still shows in All after the overlay is turned off, and appears in the review record as a line comment quoting the claim; a comment typed in the "not on any element" section works the same way; Send with uncovered lines shows the warning and still sends; with the window at 1280px the caption sits beside the code, and at 1100px above it.

### U4. Example requests and messages

- **Goal:** elements can carry example requests and messages with rows and a checked send site.
- **Requirements:** R19
- **Dependencies:** U3
- **Files (wb-store):** `internal/review/system_examples.go`, `system.js`, `review.css`, `docs/system-spec.md`; tests `internal/review/system_examples_test.go`
- **Approach:** an example cites its send lines as a claim range; the validator reads that range on the new side and checks it holds a call from a per-language send-call list, kept as a small table in Go. Panes are highlighted with the existing highlighter by the example's language.
- **Patterns to follow:** prototype `EXAMPLE` fields and the cycle-3 send-site check; `gitShow`/`newSideBytes`.
- **Test scenarios:**
  - An HTTP example whose cited lines hold the send call validates; with the lines moved off the call it fails naming the example.
  - An example with no Read by or Comes back row fails for HTTP and websocket kinds.
  - Constructed examples carry the "illustrative" flag in the JSON; captured ones do not.
  - An example in a language with no send-call entry fails with "no send call list for <lang>", not a silent pass.
- **Verification:** the fixture's example renders with its rows and a send-site chip that jumps to the cited line.

### U5. UI capture stills

- **Goal:** the page shows before and after stills from the dossier with steps, states, pins and a lightbox.
- **Requirements:** R20
- **Dependencies:** U3
- **Files (wb-store):** `internal/review/system_captures.go` (frames list, route `/t/<stem>/capture/<file>`), `server.go`, `system.js`, `review.css`, `docs/system-spec.md`; tests `internal/review/system_captures_test.go`
- **Approach:** the route serves only names listed in `captures/frames.json` with a png, jpg or webp extension, through the safe dossier read from U1; content type comes from the extension. Pins name a claim, so a pin click jumps to code.
- **Test scenarios:**
  - A listed png is served with `image/png`; an unlisted file, an `.svg`, `../` in the name and a symlink out of the dossier are each refused.
  - A frames list naming a missing file fails validation.
  - An element marked as a UI change with no frames returns the "no capture" state.
  - A pin naming an unknown claim fails validation.
- **Verification:** on a task with captures, the strip shows stills, arrows step through them, and a pin jumps to its line.

### U6. Definition hover and jump

- **Goal:** names in the view's code link to their declarations, with honest ambiguity for method calls.
- **Requirements:** R21
- **Dependencies:** U3
- **Files (wb-store):** `internal/review/system_defs.go` (name index from `readDecls`, spec-listed outside names confirmed by `gitShow` plus `exactDecls`), `highlight.go` (opt-in name tagging), `system.js`; tests `internal/review/system_defs_test.go`, `highlight_test.go`
- **Approach:** build the index from both sides of each changed file; a selector `x.Method` resolves when exactly one owner across declared types has `Method`, using `ownerScope` rules, else it returns the candidates. Tagging runs only through the opt-in wrapper (KTD9). The card and keys follow the round-6 mockup: the card shows the signature, the declaration's file and line, and the uses on the page; it opens on hover or with `d` on the focused name, `b` goes back to where the jump started, and both keys join the help table and README. TS, JS and Python cases skip when cgo is off, as the existing decl tests do.
- **Patterns to follow:** `readDecls`, `exactDecls`, `ownerScope` in `decls.go`; the prototype's `lexcheck.js` cases.
- **Test scenarios:**
  - A function declared in the diff links from its call site in another hunk.
  - `x.Update` where two types declare `Update` returns both candidates and no single link (VERDICT fault 2).
  - `x.PushService.Update` does not link to an unrelated `eventService.Update`; a struct field named like a type does not link to the type.
  - A spec-listed outside name found at its cited path and commit links; one not found fails validation.
  - `highlighter.line` output with no index equals the current output for the existing highlight test inputs.
  - A `.tf` name in a changed file links like any other declaration, with no module resolution.
- **Verification:** hovering a linked name shows its card; jump and back keep scroll position; an ambiguous call shows the candidates card.

### U6b. The change-level why, what is left out, and spec-writer fixes

- **Goal:** the spec can say why the change exists and what it leaves out, so the view carries the story on a page that shows no PR body; and the spec format stops tripping its writers.
- **Requirements:** R1, R2, R3, R10, R24 (added 2026-12-23, see Plan changes)
- **Dependencies:** U6
- **Files (wb-store):** `internal/review/system.go` (`SpecGround` gains `why` and `left_out`; Chose items gain `over`; coverage rule; error messages), `templates/system.js` and `review.css` (overview cells; decision text inline), `docs/system-spec.md`; tests in `system_test.go`. **(dotfiles):** `claude/.claude/skills/system-view/SKILL.md` and `references/sources.md`.
- **Approach:** `ground.why` is one `{t, src}` of at most two sentences; `ground.left_out` is up to five `{t, src}` items. Both are optional in the format, cited like any claim, and drawn as overview cells beside the system, was/now and who sees a difference. A Chose item needs `over`, the option it was chosen over, and its decision's text shows inline, not only on hover. The doc shows that `src` and `reasons[].at` are lists, defines `repos[].base`, `edges[].full` and `key`, and the source error names the real cause. The first-match error names the element that took the hunk. The universal-word check runs on code comments only (DD17's scope), not on spec prose. A hunk off every element fails the check unless its file is a lockfile or generated. The skill writes `why` from the plan's problem statement and `left_out` from its Not doing list and parked items (PR body only as DD6's fallback), says a later decision wins over the plan, and turns a decision's rejected option into a Chose item's `over`.
- **Test scenarios:**
  - A spec with `why` and `left_out` renders both in the overview; one without them still passes.
  - A `why` with no source fails; `left_out` past five items fails.
  - A Chose item without `over` fails.
  - A non-generated, non-lockfile file off every element fails; a lockfile off every element passes.
  - A universal word in a lede no longer fails; one in a judged code comment still does.
  - The first-match error names the element that took the hunk.
  - A string where `src` expects a list gets an error that says `src` is a list.
- **Verification:** the task's own spec, refreshed, renders `why` and `left_out` in the overview.

### U7. CI Terraform plan rows

- **Goal:** Terraform elements show quoted plan rows per environment with their commit, link and flags.
- **Requirements:** R22
- **Dependencies:** U3
- **Files (wb-store):** `internal/review/system.go` (plan rows type and checks), `system.js`, `review.css`, `docs/system-spec.md`; tests `internal/review/system_test.go`
- **Approach:** the spec carries `{pr, root, env, counts, addresses, commit, link, truncated}` per row; the server marks a row stale when its commit is not the PR head the view shows and passes `truncated` through as a "partial plan" flag. The page reads no network; the agent gathers rows with read-only `gh` (U9).
- **Test scenarios:**
  - A row whose commit equals the head shows no flag; a different commit shows "stale".
  - A truncated row shows "partial plan" and its counts are not presented as complete.
  - A row without a link or commit fails validation.
- **Verification:** the fixture's two environments render as rows on the rollout chip with their links.

### U8. The system-view skill (core)

- **Goal:** an agent can write a valid spec for any task branch by following one skill.
- **Requirements:** R2, R5, R6, R8, R9, R23
- **Dependencies:** U3 pushed (the skill runs its check)
- **Files (dotfiles):** `claude/.claude/skills/system-view/SKILL.md`, `claude/.claude/skills/system-view/references/rubric.md`, `claude/.claude/skills/system-view/references/sources.md`
- **Approach:** the skill reads the diff, then the plan, decisions and design record when present, else the PR body and commits (R2); it links `docs/system-spec.md` in wb-store for the format (KTD10) and ends by running `wb-store system check` until clean. The rubric reference states the facts each risk needs, not levels. Keep work facts out: examples in the skill are invented.
- **Patterns to follow:** existing skills' frontmatter and description style; `/review-guide`'s source rules.
- **Test expectation:** none in-repo -- the skill is prose; U10's comprehension run is its proof.
- **Verification:** a fresh agent given only the skill writes a spec for this task's own wb-store branch that `wb-store system check` accepts.

### U9. Skill sections for examples, captures and CI plan rows

- **Goal:** the skill covers the stacked additions.
- **Requirements:** R19, R20, R22, R23
- **Dependencies:** U4, U5, U7, U8
- **Files (dotfiles):** `claude/.claude/skills/system-view/references/examples.md`, `references/captures.md` (Playwright how-to: archive both commits, build, run, intercept states, write `frames.json`; say "no capture" when the before build fails), `references/ci-plan-rows.md` (latest comment per environment, commit from the run's head SHA via read-only `gh run view`, the 65k cut-off), `SKILL.md`
- **Test expectation:** none in-repo -- prose; verified by use.
- **Verification:** following `ci-plan-rows.md` on a Terraform PR yields rows `wb-store system check` accepts; following `captures.md` on a wb-store UI change yields frames the page shows.

### U10. Comprehension test

- **Goal:** prove the view helps a reader understand a change, on the first build and at the end.
- **Requirements:** R24
- **Dependencies:** U8 for the first run; U9 for the final run
- **Files (dotfiles):** `claude/.claude/skills/system-view/references/comprehension-test.md` (the five questions, the scoring rubric, the run procedure); results go to the task's dossier under `comprehension/`, not the repo.
- **Approach:** for each bake-off sample with a digest, the floor comparison has one fresh agent answer the five questions from the PR and diff and another from the System view page alone (a dump in the page's default state: code rows folded to key lines, hidden text hidden, no route JSON or spec file in reach). The added-value comparison gives both answerers the PR body and commits, one with the diff and one with the System view. A fresh auditor, blind to which side wrote what, checks every claim the digest does not cover against the code at head (true, false, unverifiable). A scorer marks every answer set against the digest, blind to its side, with the 0-2 scale and a per-question fact count. Spec writers never get the PR body. One prompt template serves every sample. A thin-PR fourth sample is reported but does not gate. Record scores and the time each took. The samples are merged PRs whose task worktrees are gone, and the review page needs a worktree, so the procedure recreates a scratch worktree and a scratch task per sample at its base and head before writing its spec.
- **Test expectation:** none in-repo -- the run is the test.
- **Verification:** each run's results are in the dossier. The rerun continues the build when the floor is within 3 points of raw in total (no sample more than 2 behind) and, in the added-value comparison, the view side's fact recall is at least the diff side's and it has more verified extras on 2 of 3 samples with no more contradictions. It narrows the view to a map and risk overlay (Jet decides, since it narrows the firm scope) when the floor trails by 4 or more but extras appear on 2 of 3; otherwise it stops the feature. The final run repeats it on the finished build.

---

## Verification Contract

| Gate | Command or check | Applies to |
|---|---|---|
| Go tests | `go test -p 4 ./...` in wb-store | U1-U7 |
| Vet and format | `go vet ./...`, `gofmt -l .` empty | U1-U7 |
| No-cgo build | `CGO_ENABLED=0 go test -p 4 ./internal/review/...` | U6 |
| Spec check | `wb-store system check <stem>` exits 0 | U1, U8, U9 |
| Browser pass | headless browser at 1440x1000 and 1280x800: no console errors, no outside requests, overview at most 200px tall at 1440, first key line on screen after a number-key jump | U2, U3 |
| Comprehension | U10 procedure | U8 (first), U9 (final) |

The walkthrough and per-requirement tests are rendered from `verify/verify.json` in the section below.

---

<!-- verify-plan:begin -->
## Verification

Generated from verify.json by `verify-plan.py render`. Change verify.json and render again; do not edit this section by hand.

### Tests

- **T1** [integration, proposed] Hunks map to elements and counts add up (R3, R7)
- **T2** [integration, proposed] Claims are checked on the new side, worktree included (R3)
- **T3** [integration, proposed] Missing, malformed, invalid and stale specs (R4, R1)
- **T4** [integration, proposed] Dossier reads refuse escapes (R1, R20)
- **T5** [unit, proposed] Rubric levels and mismatches (R5)
- **T6** [unit, proposed] Older tag only with a named added line (R6)
- **T7** [unit, proposed] Restated and sweeping-comment counts (R8, R9, R2)
- **T8** [unit, proposed] Layout by rule (R12, R13)
- **T9** [integration, proposed] Two-repo spec validates per page (R3, R12)
- **T10** [integration, proposed] All and One byte-identical (R10, R21)
- **T11** [integration, proposed] Page carries the view's wiring (R10, R16, R17)
- **T12** [integration, proposed] Element rows match All's rows (R14, R15)
- **T13** [unit, proposed] Claim comments make valid drafts (R15)
- **T14** [unit, proposed] Against order and +N more (R14)
- **T15** [integration, proposed] Example send-site check (R19)
- **T16** [integration, proposed] Capture frames and route (R20)
- **T17** [unit, proposed] Definition index and ambiguity (R21)
- **T18** [unit, proposed] Plan rows stale and partial (R22)
- **T19** [integration, proposed] Spec check CLI matches the route (R4, R23)
- **T20** [e2e, proposed] Browser pass (R1, R11, R14, R16, R17, R18)
- **T21** [walkthrough, proposed] Comprehension run (R24, R23)

### Walkthrough

1. **S1** Go suite: go test -p 4 ./... (R3, R5, R6, R10)
2. **S2** No-cgo build: CGO_ENABLED=0 go test -p 4 ./internal/review/... (R21)
3. **S3** Spec check on this task: wb-store system check dotfiles--system-diff-view --repo wb-store (R23, R4)
4. **S4** Browser pass: Run the headless-browser pass at 1440x1000, 1280x800 and 1100x800 on this task's System view (R1, R11, R14, R17, R18)
5. **S5** Read a change in the System view: Open this task's review page, press m, read the diagram and two element sections, use j/k, a number key, x and g (R11, R12, R13, R14, R16)
6. **S6** Comment on a claim: On a claim press c, type a note, turn the overlay off, then Send (R15, R7)
7. **S7** Comprehension results: Read comprehension/ results for the first and final runs (R24)
<!-- verify-plan:end -->

## Definition of Done

- Every unit's tests pass and its verification holds.
- All and One output is byte-identical to `main` for the golden fixtures.
- The four VERDICT faults are covered by tests: older tag (U1), bare-name method links (U6), unchecked rollout claims (U1), density (U2/U3 browser pass).
- `docs/system-spec.md` and the skill agree with the validator; README key list and the page help table list `m` and the System keys.
- Mockup-only chrome (sample tabs, state toggles, the full checks panel) is not in the build.
- No abandoned-attempt code remains in any diff.
- The comprehension test's final run is recorded in the dossier.

---

## Sources

- Design record, brief, decisions, the round-6 mockup and its generator, and `v1-followup-sizing.md`: the task's dossier (`dotfiles--system-diff-view`).
- wb-store at `e3e0898` (main, includes PR #37): `internal/review/structure.go`, `server.go`, `page.go`, `highlight.go`, `decls.go`, `diff.go`, `state.go`, `snapshot.go`, `templates/review.js`, `templates/graph.js`; `internal/web/server.go` for the safe dossier read.
