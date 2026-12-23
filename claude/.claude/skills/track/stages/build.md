# build

## Settings

kind: auto
commands: /ce-work, /track
writes_code: yes

## Notes

### When the track has a `cut-stack` stage

- Run `/ce-work` with the plan. Test-first per unit: write the plan's failing test, see it fail, make it pass, run the suite, then commit citing the unit's R-IDs.
- Send each unit to a subagent, naming its model and effort.
- After each unit's commit, write its `## Built` line with its R-IDs (format in `/track`).
- A check failure or finding that bit during the build becomes a lint rule, test or hook before the run moves on.
- An edit to the plan adds a line under its `### Plan changes`.
- Commit and push the branches. Don't open PRs yet; they open at `cut-stack`.

### When the track has a `draft-pr` stage

- Run `/ce-work` with the plan or the fix description. Tests first.
- Commit, and write the `## Built` line.

### Last, on every track

- Don't run `/haircut` or a review in this session. Arm `/wb-continue /haircut`.
