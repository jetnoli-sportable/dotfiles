# plan

## Settings

kind: auto
phase: plan
writes: plan
commands: /ce-plan, /track
id_chain: from-here
switch_to: design-plan, intake

## Notes

- Run `/ce-plan` from the brief and the design record. Each requirement cites the design IDs it serves (`- R2. ... (DD1, DI1)`, format in `/track`).
- Run `/haircut plan <plan path>` on the written plan. Its questions are a stop condition; finish it, answers included, before the steps below, which build on the plan.
- Run `/verify-plan`. It writes `$dossier/verify/verify.json`, whose tests and walkthrough steps cite requirements. Leave its shaping agreement and open decisions for `plan-approved`; don't ask them mid-stage.
- Render the plan's Verification section from it (`verify-plan.py render`).
- Set the task's `plan:` field to the plan's repo path (`wb set "$task_file" plan <path>`).
- Run `python3 ~/.claude/skills/track/scripts/id-chain.py --check "$task_file"` and fix every broken link it names. The move out of `plan` runs the same check.
- Then move to `plan-approved` with its notes.
