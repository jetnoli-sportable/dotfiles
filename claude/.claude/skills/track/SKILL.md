---
name: track
description: "Use when Jet or a pick-up types /track <stage>, or when a session on a task with a track: field needs its stage's instructions, its permissions, or the formats of the records the lane writes (Built, Findings, Merge order, defaults, summary/prs.json)."
---

# track

A track is an ordered list of stages for a task. The definition lives in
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

No `track:` means the task is not tracked: say so and stop. A missing
definition file is a stop condition.

`/track` with no argument means the current `stage:`. When the argument and
`stage:` differ, don't guess: stop and end with `**Needs you:**` naming both.

## 2. Run the stage

Read the definition's `## Permissions`, `## Stop conditions` and
`## Turn endings`, then its `### <stage>` block under `## Stage notes`, and
carry that block out. The pick-up already printed the first three; they apply
for the whole session.

## 3. End the stage

Look up the next stage in `## Stages`:

- **No command** (`- <id> | auto`): it shares this session. Run
  `wb set "$task_file" stage <id>` and carry on with its notes.
- **Commands** (`- <id> | auto | <command>, ...`): it runs in a fresh session.
  Run `/wb-continue` with its first command; `/track` takes the stage id, as in
  `/wb-continue /track fix-findings`. The pick-up moves `stage:` itself.
- **Stop** (`- <id> | stop`): run `wb set "$task_file" stage <id>` and end the
  turn with `**Needs you:**`. Setting a stop stage closes the run.

## 4. Records

The execution summary generator
(`claude/.claude/skills/track/scripts/execution-summary.py`) parses these
exactly. Write each one as it happens, never in a batch at the end. Use the
verbs shown; never edit the task file by hand.

### `## Built` — one line per unit

```bash
wb append "$task_file" Built "- U3 | 1a2b3c4 | Track-aware restart classing"
```

Format: `- <unit id> | <short commit sha> | <unit title>`. Fields are split on
the first two ` | `; the title is the rest of the line.

### `## Findings` — one line per finding

```bash
wb append "$task_file" Findings "- fixed | 5d6e7f8 | Arm path ignores a missing definition"
wb append "$task_file" Findings "- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice"
```

Format: `- <outcome> | <ref> | <finding>`. `<outcome>` is one of:

- `fixed`: fixed in the fix-findings stage. `<ref>` is the short commit sha.
- `fixed-now`: passed the fix-now test and was fixed. `<ref>` is the short
  commit sha.
- `parked`: failed the fix-now test. `<ref>` is the stem of the task it was
  parked to (`<repo>--<slug>`, the task file name without `.md`).

### `## Merge order` — one block per write

```bash
wb append "$task_file" "Merge order" <<'EOF'
### 2026-12-03 14:10
1. #201 | lane-flow-u1 | Track definitions and their bash reader
2. #202 | lane-flow-u2 | The track and stage fields
EOF
```

Each write appends a whole block: a `### <YYYY-MM-DD HH:MM>` line, then one
numbered line per PR, first to merge first, as
`<n>. #<PR number> | <head branch> | <PR title>`. The last block is the
current order; earlier blocks are history. (`wb append` only appends, so a
rewrite is a new block.)

### Defaults

When a question comes up that the plan or the decisions already answer,
record the answer as a default instead of asking:

```bash
wb decision --task "$task_file" --default "Where the run marker lives" <<'EOF'
Took: wb/continue/run/<stem> in the state directory
Why: KTD3 of the plan
EOF
```

The title is the question. `--default` writes `Default taken.` as the first
body line. Then `Took: <what was chosen>` and `Why: <the decision, KTD or plan
line it rests on>`, one line each.

### Follow-ups

A follow-up is parked to its own task (see `/park`; on a tracked task it does
not ask first), then linked from this task:

```bash
wb new --prospective --title "Brake counts a typed arm twice" dotfiles wb-brake-window
wb append "$task_file" Follow-ups $'Brake counts a typed arm twice\n\nTask: dotfiles--wb-brake-window'
```

The open-items record's first line is the title. A body line
`Task: <repo>--<slug>` links the task; without it the follow-up is unlinked.

### `summary/prs.json` — PR state and descriptions

Written by the summary stage into `$dossier/summary/prs.json`. A JSON array
with one object per PR, in the current merge order:

```json
[
  {
    "number": 201,
    "title": "Track definitions and their bash reader",
    "url": "https://github.com/<owner>/<repo>/pull/201",
    "base": "development",
    "head": "lane-flow-u1",
    "state": "draft",
    "description": "<the PR body, Markdown, verbatim>"
  }
]
```

`number` is an integer, the rest strings. `state` is one of `draft`, `open`,
`merged`, `closed`. Build each entry from `gh` (or `pgh` when the
repo's owner needs it, per the global instructions):

```bash
gh pr view 201 --json number,title,url,baseRefName,headRefName,state,isDraft,body \
  | jq '{number, title, url, base: .baseRefName, head: .headRefName,
         state: (if .isDraft and .state == "OPEN" then "draft" else (.state | ascii_downcase) end),
         description: .body}'
```

Collect the entries with `jq -s .` in merge order and write the file.

## Rules

- Commit, push and draft PRs need no confirmation on a tracked task. Merge is
  Jet's.
- Never add a stage, skip one, or reorder them. A stage that can't finish is a
  stop condition.
- The definition's `## Turn endings` governs every turn's last line.
