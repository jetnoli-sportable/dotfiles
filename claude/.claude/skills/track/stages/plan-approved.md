# plan-approved

## Settings

kind: stop
phase: plan
ends_planning: yes
stamp_plan: yes
switch_to: design-plan, intake

## Notes

Stopping stage. Set `stage: plan-approved` from the plan session, then write a review page of the plan: a short view Jet reads in place of the plan file. It opens with the design record, its scope first (each `DD`, `DI` and `DA` item, marking the ones with no `(asked)` tag, which `design` settled from the docs without asking him), since this is where he confirms it. Then the goal capsule, a diagram of how the change works, the key decisions with their reasons, the cuts the plan haircut applied (its `flagged-choice` lines in `## Findings`, each with the alternative it rejected), the ID chain from design decision to requirement to test (`id-chain.py` without `--check` prints it as JSON), the work units with their proof, the merge order, and `/verify-plan`'s open decisions with their defaults. Keep its source and the generated HTML in the task's dossier, and publish it as a private page. The plan file stays the plan of record, and the page says so.

Then rebuild the execution summary (`python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`), publish it to the same link, and record it with `wb summary-published`.

End with `**Needs you:**`: approve the plan by typing `/wb-continue /ce-work <plan path>`, with the answers to the open decisions, and give the review page's link and dossier path. Jet's move off this stage stamps the approved plan.
