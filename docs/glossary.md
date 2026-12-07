---
title: Glossary — recurring workflow terms
status: current
tile: One canonical definition per term that keeps coming up. Jump to any of them.
group: start-here
kind: guide
updated: 2026-11-15
---

Terms that recur across this docs project, the task store, and the tmux/wb
tooling — defined once here instead of re-explained inline every time they
come up. Each term is its own section so the sticky table of contents can
jump straight to it.

## Release lane

The picker's **ready to continue** rows: saved sessions waiting for Jet to carry
them on in a fresh context with one key (<kbd>c</kbd> on a row, <kbd>C</kbd> for
all, <kbd>prefix</kbd> <kbd>y</kbd> in the pane). A save lands here when it
shouldn't restart by itself: a session's own continue for anything but a stage
on the automatic list (a read-only code review, `/ce-work` with a plan path, a
bare `/haircut`), one whose git state changed after the save, one at the end of a
3-restart chain, a declined one, one Jet was looking at, or a plain `/wb-save`
with a next command. See [wb-continue](guides/wb-continue.html).

## Restart-born session

A Claude session that a `/wb-continue` restart (or a release) started. Its first
prompt is `/wb-continue-pickup <request-id>` (`/wb-resume --continue
<request-id>` while the pick-up skill is not installed), and it is recorded in
`~/.local/state/wb/continue/born/<session-id>`, which holds its restart chain
depth. A restart-born session may restart itself again by its own choice until
its restart chain depth reaches 3; a `/wb-continue` Jet types there
still counts as typed and starts a new chain.

## Unseen output

Turns of a session that finished after Jet last looked at its pane and before the
pane was restarted. They are counted at the restart, marked on the pane and its
picker row until Jet opens the reply viewer (<kbd>prefix</kbd> <kbd>v</kbd>), which
opens at a divider above the first of them. The count adds up across restarts.

## Frontmatter

The YAML block delimited by `---` lines at the top of a markdown source.
Every docs page (`docs/*.md`), task file (`~/code/tasks/*.md`), and plan
(`docs/plans/*.md`) carries one. Tools parse it directly — `docgen` reads a
page's `title`/`status`/`tile`/`group`/`kind` to drive its HUB tile and page
chrome without touching prose; `wb` reads a task file's `status`/`repo`/
`branch`/`worktree`/`parent` fields the same way.

## Transcript

The session log a Claude Code conversation leaves behind. Normally just a
debugging aid, but it doubled as the recovery source after the 2026-07-10
`~/code/tasks` deletion incident — both `tasks--task-note-convergence.md`
and the incident's own recovery notes were rebuilt by mining a transcript
that had read the originals in full.

## Capture doc

The standing weekly-capture doc (`~/code/tasks/weeks/capture.md`), never
cleared. `/park` appends a non-work-shaped item under one of its four
sections (`What's working`, `What's not working`, `New ideas`, `Notes`) via
`wb week append`; `/weekly-review` rolls unreviewed (`- [ ]`) entries into a
per-week output record and marks them reviewed (`- [x]`). Replaces the
retired `/park` ledger (a JSON-line file with no per-entry reviewed state,
which is what let entries go untriaged across two weekly-routing reviews).

## Worktree

A git worktree — an isolated checkout of one branch in its own directory,
so more than one branch can be checked out (and worked on by a separate
agent session) at the same time. `wb new` creates one per task under
`.worktrees/<branch>` and points that task's tmux session at it.

## Task store

The central repo at `~/code/tasks`: one markdown file per task, a shared
frontmatter schema (`status`, `repo`, `branch`, `worktree`, `parent`,
`tags`, `created`, `closed`), and a freeform body underneath. `wb` reads
and writes these files directly; humans can too. See `tasks/README.md` for
the full schema.

## Tile

One clickable card on `HUB.html`, grouped under a `group` heading (e.g.
"Personal workflow"). Most tiles come from a page's own frontmatter
(`title`/`tile`/`status`); a sidecar tile (below) is the exception.

## Sidecar

A HUB tile for something that isn't a generated page and has no
frontmatter of its own to drive one — declared directly as an entry in
`docs/docgen.json`'s `hub.sidecar` array (`docgen/config.go:57-65`) with
its own title, tile text, href, and path.

## INDEX entry

One row in the fenced JSONL block (and the human table below it) inside
`docs/INDEX.md`. Produced by `docgen`'s `index` step scanning a declared
source — tmux binds, zsh aliases, skill descriptions, decision records,
`MEMORY.md`, TUI READMEs, the task store — into a common `Entry` shape,
alongside a `doc` entry for every rendered page.

## Decision buffer

A markdown (and, for larger rounds, companion HTML) doc opened in the
user's nvim buffer for a design discussion instead of a chat menu — one
`- [ ] Choose Option X` block per decision, inline code from the real
codebase, pros/cons, and that decision's own inline recommendation and
Questions/Notes, all self-contained per decision. See the `/decide`
skill (`decision-buffer`'s successor).

## Parent/child task relationship

A task's `parent:` frontmatter field, set to the coordinating parent
task's filename stem, when that task is one piece of a larger effort
broken into sub-tasks (e.g. a cross-repo feature with separate frontend
and backend halves). The parent task itself is session-less — it carries
a placeholder `repo:` and is never `wb new`'d into its own worktree, since
it coordinates rather than does work directly. Shipped as dotfiles PR #17;
see `tasks/README.md`'s "Parent/child tasks" section for the full schema.
