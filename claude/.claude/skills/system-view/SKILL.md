---
name: system-view
description: "Use when Jet types /system-view or says \"write the system spec\", \"fill in the System view\" or \"explain this branch as a system\", or when a task's stage needs the System view spec written, refreshed after new commits, or fixed after wb-store system check fails."
---

# system-view

The System view on the wb review page shows what a change does to the
system, one element at a time, tied to the real code lines. A reader should
understand the change without reading the diff file by file. The page
draws one file that you write, the spec, at
`<dossier>/system/spec.json`. wb-store checks the spec against the diff
and works out every field that follows a rule: risk levels, the "older"
tag, the layout and the counts. You supply facts and sources. You never
supply a level or a count that wb-store can derive.

Arguments: `$ARGUMENTS` (a task name, or nothing for the current task)

`<skill>` below is the directory holding this file.

## The format lives in wb-store

`docs/system-spec.md` in the wb-store repo owns every field name, every
allowed value and every rule that fails a spec. Read all of it before you
write. Use the main wb-store checkout once the System view has merged
there, else the worktree that holds it. This skill does not repeat
the format, because a copy here would drift. It covers what to read, how
to source each sentence and how to state a risk's facts.

Read these parts of the spec doc for these jobs:

- "The file": the top-level fields, the element fields, the item fields and
  the source kinds.
- "Hunks": how elements take hunks, and which reason a hunk shows.
- "What fails a spec": the errors `wb-store system check` prints.
- "What wb-store works out": what you must not write by hand.

## 1. Find the task and its diff

```bash
task_file="$(wb task-file $ARGUMENTS)"
task="$(basename "$task_file" .md)"
dossier="$(dirname "$task_file")/dossiers/$task"
```

The task file's frontmatter names its repo, branch and worktrees. One spec
covers every repo the task spans. Ask wb-store what it sees before you
write anything:

```bash
wb-store system check "$task" --json | jq '{repo, view_head}'
wb-store system check "$task" --repo <key> --json | jq '{repo, view_head}'   # each other repo
```

With no spec yet the command exits non-zero, but it still prints the repo
name to use in the spec and the head commit the page shows. A spec whose
head differs from the page's head is drawn as stale, so take the head from
here.

Then read the diff the page shows: `git diff <base>...<head>` in each
worktree, with `<base>` the merge-base with the default branch. Repos
differ in their default branch (`main`, `development`); read it with
`git symbolic-ref --short refs/remotes/origin/HEAD`. The page's
full view also shows uncommitted edits in the worktree, so run
`git status` too.

## 2. Read the records

Read the diff first, always. Then read whichever of these exist:

1. The plan, named by `plan:` in the task file. Read its requirements, key
   decisions and the units that match the diff.
2. The task's decisions, in `<dossier>/decisions/`.
3. The design record, `<dossier>/design-record.md`.

When none exist, read the PR body and the commit messages. Use
`gh pr view`, or `pgh` for a repo outside the work org, and
`git log --format='%h %s%n%b' <base>..<head>`. These are the fallback
(DD6), because they restate the change rather than explain it. Use them for
`why` and `left_out` only when no plan or decision exists.

When a later decision contradicts the plan, the decision wins. Write what
the decision says, not the plan.

Note which record each fact came from while you read. Every sentence you
write later needs that source.

## 3. Pick the elements

An element is a part of the system a reader would name: a service, a job, a
table, a page, a config file, a check in CI. It is a box on the diagram. A
file is often too small to be an element and a repo too large. Aim for three
to eight elements.

- Mark each element's state: new, changed, removed, unchanged or affected.
  Add an unchanged or affected element only when a reader needs it to see
  how a changed one is reached.
- Put each element in a lane. A lane is one deploy unit, such as a server,
  a CLI or a CI pipeline.
- Draw an edge for each call, message, permission, config read or copy
  between elements. The diagram reads left to right. If you pin an
  element's column, every edge must still go strictly left to right.

Then give each element the hunks it changed. A hunk is one block of changed
lines in the diff. wb-store gives each hunk to the first element, in spec
order, whose file pattern matches it. So put narrow patterns before wide
ones. Patterns follow these rules:

- `**` spans folders. `*` and `?` stay within one folder.
- `[...]` is not a character class. It matches the brackets literally.
- `path:a-b` takes the hunks of `path` whose new-side lines overlap lines
  a to b. Use it to split one file between two elements. A new file is a
  single hunk, so it cannot be split. It goes whole to one element.

A test file goes to an element the same way and is counted as a test.

When the spec lists more than one repo, every element, claim and reason
names its repo. An element that lives in no repo, such as a file in the
dossier, takes the repo that reads it.

Each hunk needs a one-line reason saying why it changed. An element's lede
covers all its hunks. A placed reason, an entry in the spec's list of
reasons, wins over the lede for the hunks it matches. Use one where a hunk
does something the lede does not explain.

## 4. Write the content

For each element, write the was and now lines, the key lines and the items.

- **Key lines.** Pick the one to three lines that decide how the element
  behaves. Cite each as a claim: a file, a line number on the new side and
  the text that line holds. A key line must sit inside the element's own
  hunks. Never type `file:line` into a sentence. Cite it as a claim instead.
- **Items.** These are the risks, failure paths, cons, pros and trades. A
  risk needs the rubric facts in `<skill>/references/rubric.md`. Read it
  before you write any risk.
- **Why.** `ground.why` is one cited item, at most two sentences: why the
  change exists. Take it from the plan's problem statement.
- **Left out.** `ground.left_out` is up to five cited items: what the
  change does not do, or leaves for later. Take them from the plan's Not
  doing list and from parked follow-ups.
- **Chose items.** A decision that rejected an option becomes a Chose item.
  Its required `over` names the rejected option.
- **Overview.** The three overview cells say what the system is, what it
  did before and what it does now. The who-sees rows say who notices a
  difference and where.

Note that `src` and `reasons[].at` are lists, even for one entry.

Example, invented. A plan's problem statement says nightly reports time out
because each one is built in one request. Its Not doing list says
"per-user schedules" and a later decision picked a queue over cron.

```json
"ground": {
  "why": {"t": "Nightly reports time out because each is built in one request.",
          "src": [["plan", "Problem statement"]]},
  "left_out": [{"t": "Per-user report schedules stay fixed at 02:00.",
                "src": [["plan", "Not doing"]]}]
}
```

and in the report builder's trades, a Chose item with
`"over": "a cron job per report"`, sourced to that decision. The spec doc's
"Why and left out" section has the full shape and the caps.

Every reason, risk, pro, con, example and definition cites a source, or
carries a "no source" flag that the page counts. Follow
`<skill>/references/sources.md`.

Keep within the word caps in the spec doc. A long cell is a warning, not an
error, but the page has no room for it.

## 5. Check until clean

```bash
wb-store system check "$task"                 # the task's first repo
wb-store system check "$task" --repo <key>    # each other repo
```

Fix every error and run it again. The spec is clean when all of these hold:

- The command exits 0.
- No `mismatch:` lines remain. A mismatch means the level you stated
  differs from the level wb-store derived from your facts. Fix the fact
  that is wrong. If the facts are right, take the derived level.
- No `warning:` lines remain.
- Every hunk sits on an element, and every changed line has a reason. Only
  a lockfile or a generated file may sit off every element. Say so in your
  report.
- Each "no source" and "restated" count is one you can defend. See
  `sources.md`.

The universal-word check (see `sources.md`) applies to code comments only,
not to spec prose. The "not judged" line lists added code comments that claim every, never or
always and sit off key lines. wb-store judges such a comment only when it
is a key line. If one of them states a rule the change relies on and its
element has fewer than three key lines, make it a key line. Otherwise
leave it listed, and name it in your report.

Report the spec path, the final check output and any hunk you left off
every element, with the reason.
