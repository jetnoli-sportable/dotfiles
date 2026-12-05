# Track records

The execution summary generator
(`claude/.claude/skills/track/scripts/execution-summary.py`) parses these
records exactly. Write each one as it happens, never in a batch at the end. Use
the verbs shown, and never edit the task file by hand.

## `## Built`

One line per unit.

```bash
wb append "$task_file" Built "- U3 | 1a2b3c4 | Track-aware restart classing"
```

Format: `- <unit id> | <short commit sha> | <unit title>`. Fields are split on
the first two ` | `, and the title is the rest of the line.

## `## Findings`

One line per finding.

```bash
wb append "$task_file" Findings "- fixed | 5d6e7f8 | Arm path ignores a missing definition"
wb append "$task_file" Findings "- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice"
```

Format: `- <outcome> | <ref> | <finding>`. `<outcome>` is one of these:

- `fixed`: fixed in the fix-findings stage. `<ref>` is the short commit sha.
- `fixed-now`: passed the fix-now test and was fixed. `<ref>` is the short
  commit sha.
- `parked`: failed the fix-now test. `<ref>` is the stem of the task it was
  parked to (`<repo>--<slug>`, the task file name without `.md`).

## `## Merge order`

One block per write.

```bash
wb append "$task_file" "Merge order" <<'EOF'
### 2026-12-03 14:10
1. #201 | lane-flow-u1 | Track definitions and their bash reader
2. #202 | lane-flow-u2 | The track and stage fields
EOF
```

Each write appends a whole block. It starts with a `### <YYYY-MM-DD HH:MM>`
line, then has one numbered line per PR, first to merge first, as
`<n>. #<PR number> | <head branch> | <PR title>`. The last block is the current
order, and earlier blocks are history. `wb append` only appends, so a new order
is a new block, never a rewrite.

## Defaults

When a question comes up that the plan or the decisions already answer, record
the answer as a default instead of asking.

```bash
wb decision --task "$task_file" --default "Where the run marker lives" <<'EOF'
Took: wb/continue/run/<stem> in the state directory
Why: KTD3 of the plan
EOF
```

The title is the question. `--default` writes `Default taken.` as the first
body line. Then come `Took: <what was chosen>` and `Why: <the decision, KTD or
plan line it rests on>`, one line each.

## Follow-ups

Park a follow-up to its own task (see `/park`). On a tracked task, don't ask
first. Then link it from this task.

```bash
wb new --prospective --title "Brake counts a typed arm twice" dotfiles wb-brake-window
wb append "$task_file" Follow-ups $'Brake counts a typed arm twice\n\nTask: dotfiles--wb-brake-window'
```

The open-items record's first line is the title. A body line
`Task: <repo>--<slug>` links the task. Without it the follow-up is unlinked.

## `summary/prs.json`

The summary stage writes it into `$dossier/summary/prs.json`. It is a JSON
array with one object per PR, in the current merge order.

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

`number` is an integer, and the rest are strings. `state` is one of `draft`,
`open`, `merged`, `closed`. Build each entry from `gh`, or from `pgh` when the
repo's owner needs it (see the global instructions).

```bash
gh pr view 201 --json number,title,url,baseRefName,headRefName,state,isDraft,body \
  | jq '{number, title, url, base: .baseRefName, head: .headRefName,
         state: (if .isDraft and .state == "OPEN" then "draft" else (.state | ascii_downcase) end),
         description: .body}'
```

Collect the entries with `jq -s .` in merge order and write the file.
