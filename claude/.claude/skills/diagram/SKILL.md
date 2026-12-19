---
name: diagram
description: "Use when Jet types /diagram or asks for a diagram, architecture picture, flow, sequence, ERD or map of a codebase or change, or when another skill needs one drawn."
---

# /diagram

Hand-written SVG reads best but costs about 4× D2's tokens and needs a
check against a render. D2 lays itself out and its source is short and
diffable. Jet doesn't want Mermaid, even where another skill suggests it.

Arguments: `$ARGUMENTS` (what to draw, or nothing to ask)

When another skill calls this one, it has usually settled the case and where
the diagram lives; take those as given and return the diagram the way it asks.

## Pick the format

| Situation | Format |
|---|---|
| Jet reads it on a page, up to ~15 boxes | Hand-written SVG |
| Kept in a repo, or more than ~15 boxes | D2 source plus its rendered SVG |

Draw the mechanism the question turns on, not an inventory, and label every
arrow. Say the format in one line before drawing.

## Hand-written SVG

Load `artifact-diagramming` (and `artifact-design` before writing a page) and
follow its mechanics. Write the SVG to its own file, then **check it against a
render before showing it:**

```bash
rc=0
png=$(bash ~/.claude/skills/diagram/scripts/render-check.sh in.svg <scratchpad>) || rc=$?
```

Use your session scratchpad for `<scratchpad>`. It prints a PNG's path; read
it and fix any label on a line or box, any arrow short of its box and any text
off the edge. Exit codes: 2 no such input, 3 no renderer (give Jet the install
command it prints, and say the diagram is unchecked), 4 the render failed. Stop
after two rounds; if it still doesn't read, switch to D2. The PostToolUse hook
`scripts/render-check-hook.sh` runs the same check on every HTML or SVG file a
session writes; read its PNGs too.

## D2

Pinned to v0.10.1 (check with `go version -m "$(command -v d2)"`; `d2
--version` can misreport it). Render:

```bash
d2 --layout elk --theme 1 --dark-theme 200 --pad 20 <name>.d2 <name>.svg
```

- Use `elk` for boxes and arrows; sequence diagrams ignore the layout.
- Write `sequence-diagram`, not `sequence_diagram`: v0.10 warns that the
  underscore form is legacy and goes in D2 1.0.
- Write `sequence-diagram`, not `sequence_diagram` (the underscore form is
  legacy).
- Highlight with `stroke-width` or `bold`, not a fill: a source colour doesn't
  follow dark mode.
- In a repo, commit the `.d2` and the `.svg` side by side and link the SVG.
- Render-check it like an SVG before showing it.
- Installing `d2` is Jet's call: `go install github.com/d2lang/d2@v0.10.1` on
  Linux, `brew install d2` on macOS.

## Rules

- Never send diagram source or code to a hosted renderer or editor (the
  public PlantUML server, Eraser, Stately's import) without asking. Every
  tool above runs locally.
- These dotfiles are, or will become, public: diagrams committed here carry
  no employer details. Work diagrams go in the work repo or the task store.
- Mark anything proposed rather than built, in the caption or the title.
