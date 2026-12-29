# build

## Settings

kind: auto
phase: work
commands: /ce-work, /track
writes_code: yes

## Notes

### First, on every track

- Put this line in every build prompt, the `/ce-work` call and each subagent's prompt included: "Make the minimal change: nothing the plan or the brief doesn't ask for."
- When a question interrupts the build, finish the units that don't depend on the answer first, then ask.

### When the track has a `plan-approved` stop

- Jet's answers to the plan's open decisions come in the command he typed to start the build. Before the first unit, record each with `wb decision` and write it into `$dossier/verify/verify.json`, as section 3 step 3 of `/verify-plan` says.

### When the track has a `cut-stack` stage

- Run `/ce-work` with the plan. Test-first per unit: write the plan's failing test, see it fail, make it pass, run the suite, then commit citing the unit's R-IDs.
- Send each unit to a subagent, naming its model and effort.
- After each unit's commit, write its `## Built` line with its R-IDs (format in `/track`).
- A check failure or finding that bit during the build becomes a lint rule, test or hook before the run moves on.
- An edit to the plan adds a line under its `### Plan changes`.
- Commit and push the branches. Don't open PRs yet; they open at `cut-stack`.

### When the track has a `draft-pr` stage

- Run `/ce-work` with the plan, or the brief and the dossier's `plan.md` when the task has no `plan:` field. Tests first.
- Commit, and write the `## Built` line.

### When the track has no planning stage (`plan` or `design-plan`)

- When the direction proves wrong, run `wb set "$task_file" track quick`. It moves the task to `design-plan`. Carry on with that stage's notes in this session, and keep or revert the code as the new design says.

### Last, on every track

- Don't run `/haircut` or a review in this session. Arm `/wb-continue /track review-loop`.
