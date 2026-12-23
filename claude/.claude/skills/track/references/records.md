# Full's track records

Only Full needs this file. `short-records.md` holds the records every track
writes; read it first. This file adds Full's fields and its other records.
The execution summary generator (`scripts/execution-summary.py`) and the ID-chain
check (`scripts/id-chain.py`) parse them exactly. Write each one as it happens,
with the verbs shown, and never edit the task file by hand.

## `## Built`

Full adds a last field, the plan requirements the unit implements:

```bash
wb append "$task_file" Built "- U3 | 1a2b3c4 | Track-aware restart classing | R4, R7"
```

The ID-chain check refuses a unit that cites none. An R-ID inside the title is
not a citation.

## `## Findings`

Full may add a last field, `<cites>`: the unit id the finding is about (`U1`) or
the R-IDs it bears on (`R2, R5`).

```bash
wb append "$task_file" Findings "- fixed | Arm path ignores a missing definition | U2"
wb append "$task_file" Findings "- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice | R9"
```

A finding the run settled itself, flagged for Jet at `jet-review`, takes one of
two outcomes, with the alternative it rejected. Its cites are required.

```bash
wb append "$task_file" Findings "- flagged-fix | Notes now sort by time, not file name | keep the file-name order | U4"
wb append "$task_file" Findings "- flagged-choice | Waiting-on reads the restart row, not the log | read wb/continue.log for the last state | R2"
```

Format: `- <flagged-fix|flagged-choice> | <what was done> | <rejected alternative> | <cites>`.

- `flagged-fix`: a fix with a clear direction and high confidence, applied.
- `flagged-choice`: a decision, settled by taking an easily reversible option
  after an evaluation (`ce-pov`, a bake-off or similar). Name the evaluation
  in the rejected-alternative field when it helps Jet judge it.

## `summary/prs.json`

The one record of the PRs and their merge order. Write it to
`$dossier/summary/prs.json` at `cut-stack`, when the PRs open, and refresh it at
`summary`. It is a JSON array with one object per PR, first to merge first.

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
`open`, `merged`, `closed`. An optional `repo` names the PR's repository;
without it the page reads the repository from `url`. Build each entry from `gh`, or from `pgh` when the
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
- `diagrams[].mermaid` is Mermaid source, written by hand. Draw horizontal
  lanes: `flowchart TB` with `direction LR` subgraphs, linked subgraph to
  subgraph. Mermaid ignores a subgraph's direction once one of its nodes links
  outside it, and a tall top-down diagram shrinks until its text can't be read.
- `diffs[].path` is relative to `summary/` and must sit under
  `summary/diffs/`. Write each diff with
  `git diff origin/<base>...HEAD -- <file> > "$dossier/summary/diffs/<name>.diff"`.

## `design-record.md`

The design record lives in the task's dossier, at `$dossier/design-record.md`,
and is updated in place. It has these sections:

```markdown
# <task title> - design record

## Scope

- DD2. In: labels for one shop's shelf printers. Out: stock counts. Size: one PR, about a day. (asked)

## Decisions

- DD1. Labels are printed from one queue, oldest first, so a reprint never jumps ahead.
- DD2. The label size is read from the printer, not configured. (asked)

## Invariants

- DI1. A label is never printed twice for one book.

## Assumptions

- DA1. Every shelf printer reports its label size.

## Vocabulary

- **Queue**: labels waiting for the printer, oldest first.

## Research

- <a finding from `research`, with its source>
```

Each decision is `DD<n>`, each invariant `DI<n>` and each assumption `DA<n>`.
An ID is defined by a line that starts `- <ID>. `, in any section. An item
that came from Jet's answer to a grilling question ends with `(asked)`; an
unmarked item was settled from the docs without asking him, and the
`plan-approved` page marks it for him to check. IDs are
stable: never renumber one, and when an item is dropped, leave its number
unused. Plain `D<n>` is a decision inside `verify.json`, never a design ID.
`fixtures/chain-task/` holds a worked example.

## `summary/stages.log`

Every stage move appends one tab-separated line to `$dossier/summary/stages.log`
(wb writes it; never by hand):

```
<ISO time>\t<track>\t<from stage>\t<to stage>\t<session id>
```

The time looks like `2026-12-12T15:10:02+0200`. `<from stage>` is blank for
the first line, and `<session id>` is blank when Jet's shell made the move.
The last line's `<to stage>` is the current stage.

Who writes the lines:

- `wb set <task> stage <s>` writes a line with the setting session's id.
- A wb continue restart writes its line at the pick-up, with the fresh
  session's id, never the arming session's. A restart that stays on the same
  stage (a `build` carrying on in a new session) still writes one, so each
  session that worked in a stage is on record.
- `wb set <task> track <t>` writes a line under the new track when the task had
  a stage, from the old stage to the one the switch kept or mapped. Writing the
  current name over an old one (`full` on a `lane` task) is no switch and writes
  no line. Lines under the old names still count.

The summary's timeline and the fresh-context review check read this file.

## `summary/page.json`

`wb summary-published <task> <link> <slug>` writes this file after each publish
of the execution summary; never write it by hand.

```json
{
  "link": "https://claude.ai/artifact/…",
  "slug": "…",
  "recorded": "2026-12-12T15:10:02+0200"
}
```

The picker shows `link` on the task's track line.

## The plan: IDs and `### Plan changes`

The task file's `plan:` frontmatter field names the plan's path, relative to
the repo (`plan: docs/plans/2026-12-01-0900-feat-shelf-labels-plan.md`).

Under the plan's `### Requirements`, each requirement is a line
`- R<n>. <text>`, and indented lines below it continue it. A requirement cites
the design IDs it serves anywhere in its text, by convention at the end:
`- R2. Labels print in request order. (DD1, DI1)`. Tests and walkthrough steps
in `verify.json` cite requirements through their `requirements` list. A
requirement no test or step can prove carries an `accepted_gap` reason on its
entry in `verify.json`'s `requirements`. An open `verify.json` decision that
names a requirement does not count as its test.

Every edit to the plan after `plan-approved` adds one line under the plan's
`### Plan changes` heading:

```markdown
### Plan changes

- 2026-12-02 10:00 | Reworded R2 to match the printer screen | R2
```

Format: `- <YYYY-MM-DD HH:MM> | <what changed and why> | <IDs it touches>`.
Lines are only added, never edited. The check counts the lines that start
with `- `.

## The ID-chain check

`scripts/id-chain.py <task-file>` reads the records above and prints the
chain as JSON, one row per requirement:

```json
{
  "task": "chain-task",
  "plan": "<plan path>",
  "design_record": "<dossier>/design-record.md",
  "requirements": [
    {"id": "R3", "design": ["DD2"], "tests": [], "steps": [], "units": [],
     "findings": [], "gap": true, "gap_reason": "No printer in the test lab reports a size; ..."}
  ],
  "units": [{"id": "U1", "requirements": ["R1", "R2"]}],
  "broken": [],
  "warnings": []
}
```

`gap` is true when only an `accepted_gap` covers the requirement.

With `--check` it prints one line per broken link instead and exits 1 when
there is any. The broken links are: a requirement that cites no design ID, or one the
design record lacks; a requirement no test or step cites and with no accepted
gap; a built unit that cites no requirement of the plan; and a plan with no
R-IDs ("plan carries no IDs"). Exit 2 means the task file or plan can't be
read, or the task has no `plan:` field.

The plan path resolves against `--repo <dir>` when given, else
`$CODE_DIR/<repo>/<worktree>` when that folder exists, else
`$CODE_DIR/<repo>` (`CODE_DIR` defaults to `~/code`).

On Full, wb runs `--check` on every stage move out of `plan` or a later
stage, and refuses the move while it exits non-zero, naming the broken links
(or, for exit 2, what could not be read). A move on another track is never
checked.

`id-chain.py --stamp <task-file>` runs by itself when Full's move off
`plan-approved` is written (Jet's `wb set`, or the pick-up of his release or
typed `/wb-continue`); run it by hand only to re-stamp. It writes
`$dossier/plan-approved.json` with the plan's sha256 and its count of
`### Plan changes` lines. From then on, when the plan's hash differs and the
count has not grown, every run prints
`warning: plan changed after plan-approved with no new line under ### Plan changes`
to stderr. The warning never changes the exit code. Without the file, no
warning is printed.
