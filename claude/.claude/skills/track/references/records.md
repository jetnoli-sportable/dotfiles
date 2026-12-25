# Track records

The execution summary generator
(`claude/.claude/skills/track/scripts/execution-summary.py`) and the ID-chain
check (`claude/.claude/skills/track/scripts/id-chain.py`) parse these records
exactly. Write each one as it happens, never in a batch at the end. Use
the verbs shown, and never edit the task file by hand.

## `## Built`

One line per unit.

```bash
wb append "$task_file" Built "- U3 | 1a2b3c4 | Track-aware restart classing | R4, R7"
```

Format: `- <unit id> | <short commit sha> | <unit title> | <R-IDs>`. The last
field lists the plan requirements the unit implements, comma-separated
(`R4, R7`). The ID-chain check reads only that last field, and only when the
line has four fields or more, so an R-ID inside the title is not a citation. A
v1 line, `- <unit id> | <short commit sha> | <unit title>`, cites nothing, and
the check refuses it by naming the unit. The execution summary reads the same
last field, shows it in its own column, and reads a v1 line as citing nothing.

## `## Findings`

One line per finding.

```bash
wb append "$task_file" Findings "- fixed | 5d6e7f8 | Arm path ignores a missing definition | U2"
wb append "$task_file" Findings "- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice | R9"
```

Format: `- <outcome> | <ref> | <finding> | <cites>`. `<cites>` is the unit
id the finding is about (`U1`) or the R-IDs it bears on (`R2, R5`). A line
without it (the v1 format) cites nothing; the check does not refuse it. The
ID-chain data lists a finding under each requirement it cites, directly or
through its unit. `<outcome>` is one of these:

- `fixed`: one of the review's own fixes (Full's `fix` stage, Quick's
  and Known-fix's `review`). `<ref>` is the short commit sha.
- `fixed-now`: passed the fix-now test and was fixed. `<ref>` is the short
  commit sha.
- `parked`: failed the fix-now test (Quick's and Known-fix's `review`; Full
  files these as `follow-up`). `<ref>` is the stem of the task it was
  parked to (`<repo>--<slug>`, the task file name without `.md`).

At `fix`, each finding left after the review's own fixes takes one of the R28
outcomes. `fixed` (above) is the first; the other three are:

- `hardened`: made into a lint rule, test or hook, because it bit in use or
  weakens a stop. `<ref>` is the short commit sha.
- `follow-up`: worth fixing but fails the fix-now test, so filed as its own
  task. `<ref>` is that task's stem, as for `parked`.
- `known-gap`: judged not worth fixing. `<ref>` is `-`; the finding text says
  why.

The summary page groups findings under their outcome, in the order fixed,
fixed now, hardened, follow-ups filed, parked, known gaps.

### R10 items

A finding the run settled itself under R10 and flags for Jet at
`jet-review` takes one of two outcomes and one extra field, the alternative it
rejected, just before `<cites>`:

```bash
wb append "$task_file" Findings "- flagged-fix | 8091a2b | Friction notes sort by file name, not time | prefer the note's time: field and sort on it | U4"
wb append "$task_file" Findings "- flagged-choice | 91a2b3c | Waiting-on reads the restart row, not the log | read wb/continue.log for the last state | R2"
```

Format: `- <flagged-fix|flagged-choice> | <short commit sha> | <what was done> | <rejected alternative> | <cites>`.

- `flagged-fix`: a fix with a clear direction and high confidence, applied.
- `flagged-choice`: a decision, settled by taking an easily reversible option
  after an evaluation (`ce-pov`, a bake-off or similar). Name the evaluation
  in the rejected-alternative field when it helps Jet judge it.

Both need all five fields, `<cites>` included; a shorter line is listed under
"Could not read". The ID-chain check reads `<ref>` and `<cites>` as for any
finding. The summary page shows each R10 item in its own block under
"Flagged for your review", with the alternative it rejected.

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

Under each step the page shows the step's `command` (or `instruction`), what
it checks (`why`), the `expected` result and, once run, the run step's
`output`. A run step whose `outcome` is `running` shows a "running" chip with
its output so far. Each field is optional.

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
The last line's `<to stage>` is the current stage; without the log the page
falls back to the task file's `stage:` field. The summary's stage timeline
lists the lines in log order and shows each time as `YYYY-MM-DD HH:MM`. A line
that does not have this shape is listed under "Could not read".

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

The summary's timeline, the retro numbers and the fresh-context review check
all read this file.

## `summary/page.json`

`wb summary-published <task> <link> <slug>` writes this file after each publish
of the execution summary; never write it by hand.

```json
{
  "link": "https://claude.ai/artifact/…",
  "slug": "…",
  "sha256": "<hash of the page as rebuilt at the publish>",
  "recorded": "2026-12-12T15:10:02+0200"
}
```

On Full, a stage move rebuilds the page and is refused while its hash differs
from `sha256`, or while the file is missing (the live-page gate). The hash
leaves out the page's `<!-- wb:volatile -->` span. A successful move prints
that the page must be republished, so publish and record it right after every
move. The picker shows `link` on the task's track line.

## The track proposal in the brief

At `intake` the brief (`$dossier/brief.md`) proposes the track in one line:

```
**Track:** quick — two files, one design question
```

The name is `full`, `quick` or `known-fix`.

The picker shows the reason beside the stage while the task is at `intake`.

## Friction notes: `friction/`

`wb friction` writes one file per note under `$dossier/friction/`, the same
pattern as `decisions/`: the file name is `<YYYY-MM-DD>-<HHMM>-<slug>.md`, and
the file is front matter, a `# ` title line, and an optional body.

```markdown
---
time: 2026-12-02T17:00:00+0200
stage: build
kind: misled
---
# The build note names an old flag

The note says `--strict`; the script only takes `--check`.
```

`time` is the ISO time the note was written, `stage` the stage it was
written in, and `kind` one of `unneeded` (a step that wasn't needed), `misled`
(a note or doc pointed the wrong way), `spun` (effort went round in circles)
or `slowed` (Jet's part slowed the run). The title is the note in one line; the body adds detail and is
Markdown. The summary page lists notes by file name with their stage, time,
title and body. A note without `stage:` or a `# ` title is listed under
"Could not read". `retro.py` groups the notes by stage with their kind. A
friction note never becomes a question to Jet mid-run.

## What the summary is waiting on

The page's "Waiting on" reads two wb state files, read-only, from
`${XDG_STATE_HOME:-~/.local/state}/wb/`:

- `needs-you/<task stem>`: one line per open `/decide` surface
  (`page <url> <rev>` or `buffer <file> …`); each shows as Jet's to answer.
- `continue/<task stem>/row`: `state<TAB>reason<TAB>done-line<TAB>command`.
  `ready`, `failed` and `refused` show as Jet's; `armed`, `claimed` and
  `restarting` show as a restart under way. Other states show nothing.

With neither, the page says the run is with the agent. These files sit outside
the dossier and change on every save, arm and release, so the page wraps this
section between `<!-- wb:volatile -->` and `<!-- /wb:volatile -->`, and the
live-page gate (`summary/page.json`) leaves that span out of the hash it
compares.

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
with `- `. The summary page lists them under "Plan changes after approval"; a
`- ` line that is not this shape is listed under "Could not read".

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

The summary page runs the check in its own process and draws one row per
requirement. Planned: the design IDs it cites. Built: the units whose `## Built`
line cites it, or "not built". Tested: the tests and walkthrough steps in
`verify.json` that cite it, "accepted gap" with the reason as a tooltip, or
"no test". Reviewed: how many `## Findings` lines cite it, directly or through
a unit built for it, with their refs as a tooltip, or "no finding". Reviewed
counts findings, so a requirement the review found nothing on reads
"no finding". Broken links and warnings follow the table. With no `plan:`
field yet, or a plan the check can't read, the section reads
"Nothing recorded" with the reason. With
`--check` it prints one line per broken link instead and exits 1 when there is
any. The broken links are: a requirement that cites no design ID, or one the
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
