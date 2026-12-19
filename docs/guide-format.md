---
title: Guide format — the shapes a skill/TUI guide page follows
status: current
tile: The single-skill 5-section shape, and the command-family alternate — and which to use.
group: workflow
kind: page
updated: 2026-07-14
---

`docs/guides/*.md` pages already converge on a shape without being told
to — this page names it, so the next new guide follows it on purpose
instead of by accident, and covers the one alternate shape that's
equally real: one page documenting a whole command family.

## The standard shape: single-skill guide

Five sections, in this order, followed exactly by `decide.md`,
`notes-tui.md`, `weekly-review.md` and `park.md`:

1. **Overview** — what the thing is, one paragraph.
2. **Try it now** — the shortest real invocation that produces output,
   copy-pasteable.
3. **Reference** — the full command/flag surface, usually a table.
4. **Known rough edges** — real gaps and their scope, not hidden.
5. **Next steps / reverting** — what's next for this feature, and how to
   turn it off if it doesn't work out.

This is the default for any new single-skill guide. Two existing pages —
`claude-tmux.md` (six module-specific sections) and `tasks-store-guards.md`
(a coverage matrix + three runbooks) — flex the shape for genuine depth
rather than deviating by accident: both are reference docs for a
multi-part subsystem, not a single command. Reach for that flex only when
a subsystem genuinely doesn't fit five sections, not as a default.

## The alternate shape: command-family guide

`wb-guide.md` and `handoff-guide.md` don't document one skill — they
document a family of related subcommands (`wb new`/`wb done`/`wb
review`, or the whole `/handoff` surface) on one
page, each subcommand getting its own `##`/`###` section rather than its
own file. Use this shape when a set of skills are tightly coupled enough
that reading them separately would mean constantly flipping between
pages — the same judgment call already made for `wb-guide.md`.
