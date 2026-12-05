---
name: track
description: "Use when Jet or a pick-up types /track <stage>, or when a session on a task with a track: field needs its stage's instructions, its permissions, or the formats of the records the lane writes (Built, Findings, Merge order, defaults, summary/prs.json)."
---

# track

A track is an ordered list of stages for a task. Its definition is
`tracks/<track>.md` beside this file: `lane.md` for a big batch of work,
`fix.md` for a small fix. `/track <stage>` carries out one stage's notes.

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
  `/wb-continue /track fix-findings`. Don't set `stage:` yourself, because the
  pick-up moves it.
- **Stop** (`- <id> | stop`): run `wb set "$task_file" stage <id>` and end the
  turn with `**Needs you:**`. Setting a stop stage closes the run.

## 4. Records

Read `references/records.md` before you write any record. It holds the exact
formats, and the execution summary generator parses them exactly. Write each
record when its moment comes, never in a batch at the end. Use the verbs it
shows, and never edit the task file by hand.

| Record | When to write it |
|---|---|
| `## Built` | A unit is committed. One line per unit. |
| `## Findings` | A finding is fixed or parked. One line per finding. |
| `## Merge order` | The PR order is set or changes. One whole block per write. |
| Defaults | A question comes up that the plan or the decisions already answer. Record the answer instead of asking. |
| Follow-ups | Something is parked to its own task. On a tracked task, park without asking first. |
| `summary/prs.json` | The summary stage runs. |

## Rules

- Commit, push and draft PRs need no confirmation on a tracked task. Merge is
  Jet's.
- Never add a stage, skip one, or reorder them. A stage that can't finish is a
  stop condition.
- The definition's `## Turn endings` governs every turn's last line.
