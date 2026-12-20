---
name: track
description: "Use when Jet or a pick-up types /track <stage>, or when a session on a task with a track: field needs its stage's instructions, its permissions, or the formats of the records the lane writes (Built, Findings, Merge order, defaults, summary/prs.json, summary/glance.json)."
---

# track

A track is an ordered list of stages for a task. Its definition is
`tracks/<track>.md` beside this file: `lane.md` for large work (several
units, a stack of PRs) from intake to merge, `fix.md` for small work (one
branch, one PR). `/track <stage>` carries out one stage's notes.

## 1. Find the task, its track and its stage

```bash
task_file="$(wb task-file)"
track="$(sed -n 's/^track: *//p' "$task_file" | head -n 1)"
stage="$(sed -n 's/^stage: *//p' "$task_file" | head -n 1)"
def="${WB_TRACKS_DIR:-$HOME/.claude/skills/track/tracks}/$track.md"
dossier="$(dirname "$task_file")/dossiers/$(basename "$task_file" .md)"
```

No `track:` means the task is not tracked. Say so and stop. A missing
definition file is a stop condition.

`/track` with no argument means the current `stage:`. When the argument and
`stage:` differ, don't guess. Stop, and end with `**Needs you:**` naming both.

## 2. Run the stage

Read the definition's `## Permissions`, `## Stop conditions` and
`## Turn endings`. The pick-up already printed them, and they apply for the
whole session. Then carry out the `### <stage>` block under `## Stage notes`.

## 3. End the stage

Look up the next stage in `## Stages`:

- **No command** (`- <id> | auto`): it shares this session. Run
  `wb set "$task_file" stage <id>` and carry on with its notes.
- **Commands** (`- <id> | auto | <command>, ...`): it runs in a fresh session.
  Run `/wb-continue` with its first command. `/track` takes the stage id, as in
  `/wb-continue /track fix`. The pick-up moves `stage:` itself.
- **Stop** (`- <id> | stop`): run `wb set "$task_file" stage <id>`, carry out
  the stop's own notes (Lane's `plan-approved` writes the review page there),
  and end the turn with `**Needs you:**`. Setting a stop stage closes
  the leg.

On Lane a move can be refused: while the execution summary has an unpublished
change, and from `plan` on while the ID chain is broken. The refusal names
what to fix. Fix it and move again; never work around it.

## 4. Records

Read `references/records.md` before you write any record. It holds the exact
formats, and the execution summary generator parses them exactly. If it is not
beside this file (stow has not linked it yet), read
`~/code/dotfiles/claude/.claude/skills/track/references/records.md`. Write each
one as it happens, never in a batch at the end. Use the verbs it
shows, and never edit the task file by hand.

| Record | What it is, or when it is written |
|---|---|
| `## Built` | One line per unit. |
| `## Findings` | One line per finding. |
| `## Merge order` | One whole block per write. |
| `design-record.md` | Lane's `research` and `design` stages, updated in place. |
| `### Plan changes` | Every edit to the plan after `plan-approved`. |
| `summary/page.json` | After every publish of the execution summary, through `wb summary-published`. |
| Defaults | A question comes up that the plan or the decisions already answer. Record the answer instead of asking. |
| Follow-ups | Something is parked to its own task. On a tracked task, park without asking first. |
| `summary/prs.json` | The summary stage runs. |
| `summary/glance.json` | The summary stage runs, after `prs.json`. |

## Rules

- Commit, push and PRs need no confirmation on a tracked task. PRs open ready
  for review on jetnoli-sportable/* and JetNoLi/* repos, as drafts on work repos. Merge is Jet's.
- Never add a stage, skip one, or reorder them. A stage with nothing to do
  still runs: it records why and exits at once (Lane's `research` on familiar
  ground). A stage that can't finish is a stop condition.
- The definition's `## Turn endings` governs every turn's last line.
