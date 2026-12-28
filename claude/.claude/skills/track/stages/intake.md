# intake

## Settings

kind: auto
phase: plan
writes: brief
commands: /track

## Notes

### First, on every track

- Check the task's size and whether the proposed track fits. If it does not, switch with `wb set "$task_file" track <name>` and follow the notes for the stage that comes next on the new track:
  - `full`: several units, or a stack of PRs.
  - `quick`: one branch and one PR, with a design question or a plan to write.
  - `known-fix`: the cause and the fix are already known.
- A term settled here goes straight into `$dossier/design-record.md` under `## Vocabulary`, as `- **<term>**: <meaning>`. Create the file if it does not exist.

### When `research` comes next

- Write the brief in `$dossier/brief.md`: what the work is and why. State only the scope that is already firm; `design` settles the rest. Propose the track in one line (`**Track:** full — <reason>`).
- Build the execution summary (`python3 ~/.claude/skills/track/scripts/execution-summary.py "$task_file"`), publish it with the Artifact tool, and record the first publish with `wb summary-published`. Give Jet the link.
- Run `wb set "$task_file" stage research` and carry on in this session.

### When `design-plan` comes next

- Write the brief in `$dossier/brief.md`: what the fix is, why, what done looks like, and a `Not doing:` line for what is out of scope. Propose the track in one line (`**Track:** quick — <reason>`).
- Run `wb set "$task_file" stage design-plan` and carry on in this session.

### When `build` comes next

- Write the brief in `$dossier/brief.md`: the cause, the fix, done-when, and a `Not doing:` line for what is out of scope. If any of the first three is not known, it is not a known fix: run `wb set "$task_file" track quick` and follow the notes above for `design-plan`. Propose the track in one line (`**Track:** known-fix — <reason>`).
- Write the plan in `$dossier/plan.md`: one paragraph on what changes and how it is proven.
- Arm `/wb-continue /ce-work <brief path>`.
