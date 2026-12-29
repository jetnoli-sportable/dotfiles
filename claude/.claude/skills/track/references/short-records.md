# Records every track writes

Write each record as it happens, with the verbs shown. Full adds fields and
records of its own (`records.md`).

## `## Built`

One line per unit. Use `U1` when the work has no plan with units.

```bash
wb append "$task_file" Built "- U3 | 1a2b3c4 | Track-aware restart classing"
```

Format: `- <unit id> | <short commit sha> | <unit title>`.

## `## Findings`

One line per finding from the build or the review, with no commit id.

```bash
wb append "$task_file" Findings "- fixed | Arm path ignores a missing definition"
wb append "$task_file" Findings "- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice"
wb append "$task_file" Findings "- known-gap | No time shown per stage; nobody has asked for it"
```

- `- fixed | <finding>`: fixed, or made into a lint rule, test or hook.
- `- parked | <task stem> | <finding>`: moved to its own task. The stem is the
  task file's name without `.md`.
- `- known-gap | <finding, with why>`: judged not worth fixing.

A choice or a fix the run settled itself, for Jet to check at the next stop,
takes one of two outcomes, with the alternative it rejected:

```bash
wb append "$task_file" Findings "- flagged-fix | Notes now sort by time, not file name | keep the file-name order | U4"
wb append "$task_file" Findings "- flagged-choice | Waiting-on reads the restart row, not the log | read wb/continue.log for the last state | U2"
```

Format: `- <flagged-fix|flagged-choice> | <what was done> | <rejected alternative> | <cites>`.
`<cites>` is the unit it is about, `U1` when the work has no plan with units.

- `flagged-fix`: a fix with a clear direction and high confidence, applied.
- `flagged-choice`: a decision, settled by taking an easily reversible option.

## `summary/round-<n>.md`

One file per review round, `$dossier/summary/round-<n>.md`: these fields first,
then the review's report as written, since its own folder is temporary.

```markdown
---
p0: 0
p1: 2
tests: bash tests/run.sh
exit: 0
---

<the review's report>
```

`p0` and `p1` count the findings of that priority the review reported about this
work; its pre-existing section doesn't count. Leave `tests` and `exit` empty when
you save the report, and fill them in after the round's fixes: the test command,
and its exit code.

## Defaults

When a question comes up that the plan or the decisions already answer, record
the answer as a default instead of asking.

```bash
wb decision --task "$task_file" --default "Where the run marker lives" <<'EOF'
Took: wb/continue/run/<stem> in the state directory
Why: KTD3 of the plan
EOF
```

The title is the question. `Took:` is what was chosen and `Why:` the decision
or plan line it rests on, one line each.

## Follow-ups

Park a follow-up to its own task (see `/park`) without asking, then link it from
this one with a `Task:` line. The first line is the title.

```bash
wb new --prospective --title "Brake counts a typed arm twice" dotfiles wb-brake-window
wb append "$task_file" Follow-ups $'Brake counts a typed arm twice\n\nTask: dotfiles--wb-brake-window'
```
