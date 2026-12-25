# Lines every track shares

`wb track show <track> --section <name>` prints a section's lines here first, then the track's own.

## Permissions

- Commit, push and open PRs on this task without asking. When `ce-work`'s shipping step or `ce-commit-push-pr` asks to confirm, answer yes yourself; don't ask Jet.
- Open PRs ready for review on jetnoli-sportable/* and JetNoLi/* repos, and as drafts on work repos. Never merge one. Merge is Jet's.
- Restart into the next stage with `/wb-continue` without asking.
- Park a follow-up or a finding to its own task without asking (`/park`, then the Follow-ups record from `/track`).
- Record a lesson only from a failed test, an accepted finding, a correction from Jet or a step that slowed or misled the run. It goes to one place: a hook or lint rule, a test, a skill edit or a decision. Otherwise drop it.
- Outside dotfiles, every work repo included, a lesson that should change a skill becomes a task: `wb new --prospective dotfiles <slug>`, with the work detail kept in that task. Only a dotfiles session edits a skill or its `learnings.md`.
- When the plan or the decisions answer a question, take that answer and record it with `wb decision --default`; don't ask.

## Stop conditions

- The task reached a stopping stage.
- `design` or `design-plan` has questions the docs leave open, or the plan haircut raises any: ask them through the `grilling` skill, which picks chat or one `/decide` page, and stop until Jet answers.
- A choice would change a requirement, a scope line (in or out) or a key decision of the approved plan. On a track with no approval stop, the frozen scope is the brief's done-when and Not doing lines, the plan and the recorded decisions, as they stand when the build is armed. A choice that can't easily be undone also stops the run. Any other reversible choice is made, recorded `flagged-choice` (`flagged-fix` for a fix) in `## Findings`, and shown at the next stop.
- The same check fails twice after a fix.
- The next step touches another lane's branch, a shared branch or a teammate's PR.
- The next step needs a live cloud command or a Terraform write: put it on a command card instead.
- A `/decide` surface for this task is open.
- The auto-mode classifier blocks a push or a PR: ask Jet once with the exact command.
- The no-progress brake stopped the leg.
- At a stop condition, end the turn with `**Needs you:**` and the exact ask.

## Turn endings

- Between stopping stages, end every turn with this last line, exactly: `**Nothing needed.** Continuing into <stage>.` `<stage>` is the stage id the next turn or restart works on.
- Keep `**Nothing needed.**` bold, with its full stop, at the start of the last line. The ask classifier and the review hook match that literal string on the last line; any other wording, such as `**Nothing needed — continuing into <stage>.**`, reads as an ask.
- End with `**Needs you:**` only at a stopping stage or a stop condition. Several asks go in a numbered list under it, and each item starts with the label its explanation above used (a section headed "PR 3" gives the item "PR 3: ...").
- "What next?" is not an ask. Never end a turn between stopping stages with `**Needs you:**`.
