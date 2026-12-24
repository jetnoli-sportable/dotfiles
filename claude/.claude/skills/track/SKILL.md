---
name: track
description: "Use when Jet or a pick-up types /track <stage>, or when a session on a task with a track: field needs its stage's instructions, its permissions, or the formats of the records the lane writes (Built, Findings, defaults, summary/prs.json, summary/glance.json)."
---

# track

A track is an ordered list of stages for a task, from intake to merge: `full`
for large work (several units, a stack of PRs), `quick` for small work (one
branch, one PR) that needs a design or a plan, and `known-fix` for a problem
whose cause and fix are already known. `full` was called `lane` and `quick` was
called `fix`; the old names still work. `/track <stage>` carries out one stage's
notes.

Read a track through `wb track`, never from its files. It puts the track
together from its list of stages (`tracks/<track>.md`), one file per stage
(`stages/<id>.md`) and the lines every track shares (`shared.md`).

## 1. Find the task, its track and its stage

```bash
task_file="$(wb task-file)"
track="$(sed -n 's/^track: *//p' "$task_file" | head -n 1)"
stage="$(sed -n 's/^stage: *//p' "$task_file" | head -n 1)"
wb track show "$track"
dossier="$(dirname "$task_file")/dossiers/$(basename "$task_file" .md)"
```

`wb track show` prints one tab-separated line per stage, in order: `stage`, the
id, `auto` or `stop`, then its commands.

No `track:` means the task is not tracked. Say so and stop. A `wb track show`
that fails is a stop condition; its message says what to fix.

`/track` with no argument means the current `stage:`. The argument and `stage:`
may each be an id that was since renamed (`fix`, now `review-loop`): an
`alias` line of `wb track show` gives the old id, then the current one. Use the
current ids from here on. When the two still differ, don't guess. Stop, and end
with `**Needs you:**` naming both.

## 2. Run the stage

Read the track's permissions, stop conditions and turn endings. The pick-up
already printed them, and they apply for the whole session. Then read the
stage's notes and carry them out.

```bash
for s in permissions stop-conditions turn-endings; do wb track show "$track" --section "$s"; done
wb track show "$track" --notes "$stage"
```

Notes under a heading such as "When `research` comes next" or "When the track
has a `cut-stack` stage" apply only when that is true of this track.

## 3. End the stage

Look up the next stage in the `wb track show` list:

- **No command** (`auto`, nothing after it): it shares this session. Run
  `wb set "$task_file" stage <id>` and carry on with its notes.
- **Commands** (`auto`, then `<command>,<command>`): it runs in a fresh session.
  Run the `/wb-continue` command that the notes you just carried out name. When
  they name none, run `/wb-continue /track <id>`, as in
  `/wb-continue /track review-loop`. The pick-up moves `stage:` itself. A stage
  whose notes say so restarts into itself with the same command.
- **Stop** (`stop`): run `wb set "$task_file" stage <id>`, carry out
  the stop's own notes (Full's `plan-approved` writes the review page there),
  and end the turn with `**Needs you:**`. Setting a stop stage closes
  the leg.

On Full a move from `plan` on is refused while the ID chain is broken. The
refusal names what to fix. Fix it and move again; never work around it.

## 4. Records

Read `references/short-records.md` before you write any record. It holds the
formats every track uses. When the track's stages include `plan`, `cut-stack` or
`summary` (of the shipped tracks, only Full's do), and only then, read
`references/records.md` too. The formats are parsed exactly. If a file is not
beside this one (stow has not linked it yet), read it in
`~/code/dotfiles/claude/.claude/skills/track/references/`. Write each
record as it happens, never in a batch at the end. Use the verbs shown, and
never edit the task file by hand.

| Record | What it is, or when it is written |
|---|---|
| `## Built` | One line per unit. |
| `## Findings` | One line per finding. |
| `design-record.md` | A term settles at `intake`; Full's `research` and `design` stages. Updated in place. |
| `summary/round-<n>.md` | A review round saves its report, and again after its fixes. |
| Defaults | A question comes up that the plan or the decisions already answer. Record the answer instead of asking. |
| Follow-ups | Something is parked to its own task. On a tracked task, park without asking first. |
| `### Plan changes` (Full) | Every edit to the plan after `plan-approved`. |
| `summary/page.json` (Full) | After every publish of the execution summary, through `wb summary-published`. |
| `summary/prs.json` (Full) | The PRs open at `cut-stack`, and again at `summary`. |
| `summary/glance.json` (Full) | The summary stage runs, after `prs.json`. |

## Rules

- Commit, push and PRs need no confirmation on a tracked task. PRs open ready
  for review on jetnoli-sportable/* and JetNoLi/* repos, as drafts on work repos. Merge is Jet's.
- Never add a stage, skip one, or reorder them. A stage with nothing to do
  still runs: it records why and exits at once (Full's `research` on familiar
  ground). A stage that can't finish is a stop condition.
- The track's turn endings govern every turn's last line.
