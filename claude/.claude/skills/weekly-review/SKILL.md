---
name: weekly-review
description: "Use when Jet types /weekly-review or says \"run the weekly review\", or when it has been about a week since the last one (wb done prints the due signal)."
---

# Weekly review

The weekly ceremony. `/park` ([[park]]) is capture; this skill is the review half: it
reconciles the task store against git, triages the week's captured entries, and runs a
short process retro.

## Evidence, in this fixed order

Gather all six before classifying anything — later steps route items collected in
earlier ones, so order matters. Call `wb` (the stowed command on PATH), never a
worktree's own `scripts/…/wb.sh`. Why: `wb week`/`wb reconcile` find the store by
absolute path from any cwd, so a worktree session is fine, but the command that
runs is whatever `~/.config/scripts/tmux/wb.sh` links to. Check with `readlink -f
~/.config/scripts/tmux/wb.sh`: if it points into a feature worktree rather than
the main checkout, say so in the Retro and confirm that branch doesn't change
`wb week` or `wb reconcile` before relying on it.

**1. `wb reconcile --machine`** — task-store/git worktree drift, machine-readable. Parse per
`scripts/.config/scripts/tmux/wb.sh`'s own header comment on `--machine`: an `orphan`
row's fifth field is a merge status, a `missing` row's fifth field is a task-file path —
NOT the same meaning, don't conflate them.

Rows of a third kind, `duplicate`, follow the orphan/missing rows: `duplicate  <class>
<repo>  <key>  <task-file paths, comma-joined>` where class is `jira` (same Jira key on 2+
live tasks), `branch`/`worktree` (one repo, claimed twice), or `prefix` (task filename
doubles its repo, `<repo>--<repo>--…`). Report-only — never merge or close on the
strength of one. Carry each into the Retro as a one-line hygiene item naming the
task files involved (no /decide page row unless it implies a concrete action worth a
verdict); an empty set needs no mention.

**2. The capture doc's unreviewed entries** — mint this week's record, which rolls up
every `- [ ]` entry per section and marks it reviewed in the same call:

```bash
record="$(wb week record)"
```

`$record` now holds the raw entries under each of the four capture-doc sections
(`What's working` / `What's not working` / `New ideas` / `Notes`), plus a link to the
previous record if one exists. This is your classification input for the next section —
read `$record`, don't re-read the capture doc (its rolled-up entries are already
removed from it — `$record` is their durable copy now).

**3. Tasks moved and PRs merged since the last review.** Find the previous record from
the "Previous record" line `wb week record` just printed (or `none` on the first-ever
run). If one exists, read its "Actioned vs. carried over" section for the task refs it
seeded, then check each: `status: done`? A merged PR (`gh pr list --state merged` /
`wb reconcile`'s orphan rows already surface merged branches)? The review
opens by checking whether last week's accepted increments actually shipped, not just
trusting the plan.

**4. Skill-usage counts** — reproducible per-skill counts with stated blind spots:

```bash
scripts/.config/scripts/skill-usage.sh --skills-dir claude/.claude/skills --since <YYYY-MM-DD>
```

`--since` takes only an ISO date: the previous record's date, or with no previous
record the date 30 days ago, computed first (`date -d '30 days ago' +%F`). A
relative string like `30d-ago` fails. Transcripts older than about a month may be
gone, so the counts' first-seen dates show the real window; state it.

A zero count is NOT DETECTED, never "unused" — carry that caveat forward if you cite a
count in a suggestion.

**5. Reader-lens stats** — how often the reader lens blocked a reply's closing ask this week:

```bash
~/.config/scripts/tmux/reader-lens.py stats --week
```

Carry any `KILL:` line into the Retro as a one-line item: that check goes log-only.

**6. The learnings files** — lessons staged in dotfiles skills since the last review:

```bash
tail -n +1 ~/code/dotfiles/claude/.claude/skills/*/learnings.md
```

They are cleared in "Clear the learnings files" below.

## Classify each capture entry

For every entry gathered in evidence step 2, classify it and state the classification
in one line:

| Classification | Routes to |
|---|---|
| **Task idea** — a concrete change worth doing | Sprint planning, as a candidate suggestion |
| **Skill idea** — a new/changed agent skill | Sprint planning, as a candidate suggestion |
| **Grievance** — friction, something that didn't work | Retro |
| **Workflow improvement** — a process observation, not a specific task | Retro, and Sprint planning if it implies a concrete change |

`What's working` entries are a fourth feed and are **never auto-closing** — a positive
note may let you *ask* whether it settles an open question from a prior review, but it
never closes one on its own (Jet's own correction during design: "if it allows us to
consider something settled we can ask that during the review").

## Present on the /decide page

**Never an nvim buffer**: the review can run past 50 rows, which needs a page. Build a `verdicts` spec as
`claude/.claude/skills/decide/references/page-spec.md` describes and publish it through
`/decide`'s page path (`claude/.claude/skills/decide/SKILL.md`, section 4 "The page":
`wb decide-path --page <slug>`, `wb decide-spec-check`, publish,
`wb decide-open page <url> <rev> --no-check`, since the answers go in this skill's own record).
Build one row per Task-idea/Skill-idea candidate (Retro-routed
grievances/workflow items don't need a row — they're narrative, not a decision — unless
one implies a concrete action worth a verdict too). Cap candidate rows at **five** —
if classification produced more, pick the five most load-bearing and note the rest
explicitly as carried over to next week's capture doc rather than silently dropped.
After a long gap (W47 came nine weeks after W38), propose in chat first: entries
already covered or watch-only get a one-line note in the record instead of a row,
work entries go to their own tasks as follow-ups, and the live ones are grouped
into rows. Exceed five rows only when Jet agrees.

Each row's `suggested` verdict is one of: `Seed as prospective task` / `Seed as planned
task` / `Already covered (name the existing task)` / `Drop`, with a one-line `reason`.
Put the evidence (which capture entry, plus anything from steps 1/3/4 that bears on it)
in the row's `context` so the verdict can be judged from the page alone.

End the turn with the link, as `/decide` says. When Jet submits, read the answers the
way `/decide`'s "Reading the answers" does (`ArtifactData` `answers` plus
`meta/submitted`). "Carried over" means not accepted: a row Jet left alone counts only
when he ticked "accept the remaining suggestions" (unticked by default), and a row with
a note and no choice is answered by its note (status `noted`): read the note as his
answer and apply no suggestion to that row. Rows carried over join the carry-over list
in the record, not the seeding step.

This skill takes the answers back and records them in its own per-week output record
(below) rather than as `/decide`'s one summary decision per round; seeding still goes
through the locked `wb` verbs. Run `wb decide-clear <url>` once the record is written.

## Seed accepted suggestions

For every row that resolves to `Seed as prospective task` or `Seed as planned task`, two
locked-verb calls — `wb new` has no `--tags` flag, so tagging is always a second call:

```bash
# "Seed as prospective task":
task_file="$(wb new --prospective "$repo" "$slug")"
# "Seed as planned task":
task_file="$(wb new --planned "$repo" "$slug")"
wb set "$repo--$slug" tags weekly-review
```

Never use the Edit or Write tool on a file under `$TASKS_DIR` directly for this — creation
and tagging are the only two writes this step makes, both through locked verbs (`wb new`/
`wb set`, the same ones `wb append` composes over), both taking argv values (never a
composed/interpolated string).

## Clear the learnings files

Give every entry from evidence step 6 one outcome, then delete it from its
`learnings.md`:

- **A skill edit, a hook or lint rule, or a test** — the change is small and clear:
  make it now.
- **A decision** — it settles a question: record it with `wb decision`.
- **Dropped** — the skill already says it, it is obsolete, or it is one run's
  detail with no rule in it.

An entry that needs a bigger change is a Skill idea: give it a candidate row, and
delete it once the row is seeded or dropped. One that is carried over stays in its
file. The files are part of the dotfiles checkout, so edit them there and commit
the removals with the edits they led to. A test fails when a file passes 10
entries.

## Emit the output record

`wb week record` already minted `$record` with placeholder `## Retro`, `## Sprint
planning`, and `## Actioned vs. carried over` sections (each reading `(filled in by
/weekly-review)`). Edit that file (a plain doc under `weeks/`, not a task file, so outside
the locked-verb requirement) to replace those
placeholders with:

- **Retro** — every Grievance/Workflow-improvement item, one line each, plus what — if
  anything — a `What's working` entry settled this round (asked, not assumed).
  Then one line per learnings entry cleared: where it went, or why it was dropped.
- **Sprint planning** — the page's resolved rows: what was seeded (task ref),
  what was dropped (one-line why), what was already covered (link the existing task).
- **Actioned vs. carried over** — two numbers recorded in every record: (1) suggestions accepted vs. dropped, (2) suggestions already
  covered by an existing task (the review's duplicate rate) — plus the >5-candidate
  carry-over list from the page step, if any.

## Notes

- Evidence order is fixed (reconcile → capture doc → moved/merged → skill-usage →
  reader lens → learnings) because later classification depends on earlier evidence,
  not just for tidiness.
- `wb week append`/`wb week record`/`wb new`/`wb set`/`wb decision` are the only writers this skill
  ever calls — never a raw Edit/Write against `$TASKS_DIR` task files. The week record
  itself is the one exception (see "Emit the output record" above).
- The ceremony is started by hand, prompted by `wb done`'s due nudge; no calendar or
  hook runs it.
- If suggestion counts or duplicate rates trend toward "nothing new surfaced" over a few
  weeks, that's the signal to reconsider the ceremony, not to automate it harder.
