# design-plan

## Settings

kind: auto
phase: plan
writes: plan
ends_planning: yes
switch_to: design, intake

## Notes

- No restart command: this stage runs in the session that moves into it, which keeps the chain inside the restart cap.
- Read the docs first, as Full's design stage does (`references/design-stage.md`, sections 1 and 2): the brief, the dossier and earlier decisions. Find facts yourself.
- Questions the docs leave open are a stop condition: run the `grilling` skill on them. It decides where each round goes, records each answer as a decision, and runs its review round on the agreed design before the plan is written. With no open questions grilling does not run, and neither does its review round.
- With no open questions, or once they are answered, write the plan (`/ce-plan`).
- Set the task's `plan:` field to the plan's repo path (`wb set "$task_file" plan <path>`). The review rounds find the plan there.
- Run `/haircut plan <plan path>` on the written plan; every plan gets it, open questions or not. Its questions are a stop condition.
- Arm `/wb-continue /ce-work <plan path>`.
