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
`Task: <repo>--<slug>` links the task. The summary page shows open-items with
that line as follow-ups parked to their own task, and the rest as notes carried
on this task.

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
`open`, `merged`, `closed`. An optional `repo` names the PR's repository; when
it is absent the page takes the repository from `url`. The page tells PRs
apart by repository and number, so two repos in one lane may share a number:
a merge-order line then joins the entry whose `head` matches its branch. An
entry whose `number` is not a whole number is listed under "Could not read".
Only a `url` that starts with `https://` becomes a link. Build each entry from `gh`, or from `pgh` when the
repo's owner needs it (see the global instructions).

```bash
gh pr view 201 --json number,title,url,baseRefName,headRefName,state,isDraft,body \
  | jq '{number, title, url, base: .baseRefName, head: .headRefName,
         state: (if .isDraft and .state == "OPEN" then "draft" else (.state | ascii_downcase) end),
         description: .body}'
```

Collect the entries with `jq -s .` in merge order and write the file.

## `summary/glance.json`

The summary stage writes it into `$dossier/summary/glance.json`, after
`prs.json`. It is what keeps the summary page short: a headline, what needs
Jet, and a few facts per PR. Every key is optional, and the page builds
without the file, using PR titles in place of short titles.

```json
{
  "headline": "Three draft PRs add **tracks**; one check needs Jet.",
  "needs": [
    {"label": "Review", "text": "Read PRs #201 and #202 in order."}
  ],
  "prs": {
    "201": {
      "short": "Track reader",
      "gate": "Merge first; nothing depends on it.",
      "checks": [
        {"label": "tests", "state": "ok", "note": "tip test exit 0"},
        {"label": "walkthrough", "state": "warn", "note": "S2 left for Jet"}
      ]
    }
  },
  "diagrams": [
    {"title": "Stages of a lane", "caption": "Each stage **arms** the next.", "svg": "diagrams/lane.svg"}
  ],
  "diffs": [
    {"title": "Track reader script", "pr": "201", "path": "diffs/track-reader.diff", "note": "The new reader, whole."}
  ]
}
```

- `headline`, `needs[].text`, `diagrams[].caption`: Markdown.
- `prs` is keyed by PR number as a string, or by `<repo>#<number>` when two
  repos in the lane share a number; the `<repo>#<number>` key wins. `short` is
  a title of a few words, and `gate` is what must be true before that PR
  merges.
- `checks[].state` is one of `ok`, `warn`, `bad`, `todo`. Each chip comes from
  a result recorded in this run: the tip test's exit code, that PR's
  `verify.json` outcomes, or its `## Findings` lines. Its `note` names that
  source. Never set a state you did not observe.
- Each diagram has a `title`, an optional `caption`, and exactly one of `svg`
  or `mermaid`. Prefer `svg`.
- `diagrams[].svg` is a path relative to `summary/` that must sit under
  `summary/diagrams/`. Draw it with `scripts/diagram.py`. Its `Svg` class
  draws boxes, pills, cylinders, diamonds, labelled frames and labelled edges,
  and `python3 diagram.py --example <out.svg>` draws a worked example. Give
  each diagram its own `uid`, so arrowheads don't clash on the page.
- The page colours the SVG through classes, in both themes. A `box` takes
  `new`, `dim` for unchanged, or `gone` for removed, and a key under the
  diagrams names the three. A `frame` has its label in `fl`. An `edge` takes
  `dash`, `new` or `bad`, and its label is `el`.
- The generator refuses a whole SVG when it has a DOCTYPE, an element other
  than shapes, text, `g`, `defs` and `marker`, or an attribute off its list.
  The list leaves out `style`, `href`, every `on*` attribute and colour
  attributes such as `fill`. It also refuses a `url()` that points outside the
  drawing.
- `diagrams[].mermaid` is Mermaid source, written by hand. Draw horizontal
  lanes: `flowchart TB` with `direction LR` subgraphs, linked subgraph to
  subgraph. Mermaid ignores a subgraph's direction once one of its nodes links
  outside it, and a tall top-down diagram shrinks until its text can't be read.
- `diffs[].path` is relative to `summary/` and must sit under
  `summary/diffs/`. Write each diff with
  `git diff origin/<base>...HEAD -- <file> > "$dossier/summary/diffs/<name>.diff"`.

A file that is not valid JSON, or not this shape, a diff or diagram path that
is missing or outside its folder, and a refused SVG are listed under "Could
not read" on the page and printed to stderr. The page still builds without
them.

## Who ran a verification step

The page's Verification section reads `verify/verify.json` and marks each
step as run by the agent or left for Jet. A run step's optional `by` field
(`agent` or `jet`) decides it. Without `by`, a step counts as the agent's when
its `note` starts with "run by the agent", in any case, which is the note
`/verify-plan` writes. Every other step, and every step not yet run, reads as
Jet's.

When `run.revision` and `walkthrough.revision` are both whole numbers and
differ, the run is stale: its results belong to an older walkthrough and prove
nothing about the current one. The checks tile then reads "0/2 (stale)" with
the line "run is for revision 1; walkthrough is now at revision 2", and each
step the old run recorded shows a "stale" chip whose tooltip keeps the old
outcome ("passed in revision 1"). A step it never reached still reads "not
run". A missing or non-integer revision on either side counts as not stale.
