# intake

## Settings

kind: auto
commands: /track

## Notes

### When `research` comes next

- Write the brief in `$dossier/brief.md`: what the work is and why. State only the scope that is already firm; `design` settles the rest. Propose the track in one line (`**Track:** lane — <reason>`, format in `/track`). A task too small for Lane gets `**Track:** fix` and a switch with `wb set "$task_file" track fix`.
- Build the execution summary (`python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`), publish it with the Artifact tool, and record the first publish with `wb summary-published`. Give Jet the link.
- Run `wb set "$task_file" stage research` and carry on in this session.

### When `design-plan` comes next

- Write the brief in `$dossier/brief.md`: what the fix is, why, and what done looks like. Propose the track in one line (`**Track:** fix — <reason>`, format in `/track`). Work too large for Fix gets `**Track:** lane` and a switch with `wb set "$task_file" track lane`.
- Run `wb set "$task_file" stage design-plan` and carry on in this session.
