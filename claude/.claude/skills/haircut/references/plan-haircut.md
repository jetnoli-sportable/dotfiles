# The plan haircut

`/haircut plan <plan path>` checks a written plan before anything is built on
it. Two reviewers read it, one for what to cut and one for what is missing. It
never sweeps code, writes `haircut-clean` or makes a haircut commit, so the
review gate still asks for the code sweep later.

## 1. Run two reviewers

Start both at once through the Agent tool, each a fresh, read-only agent on its
own model:

- **Over-engineering**, on Sonnet. Brief it with `sizing-test.md` and
  `sequencing-checks.md`, both beside this file. It traces every unit to the
  requirement or scope item it serves; a unit that serves none is a cut. It may
  only propose to remove, defer or reorder. Where either file suggests adding
  work, it writes a question instead.
- **Gaps**, on Fable. It names what the plan misses, and what it assumes
  without saying so or checking.

Give each one the plan, the brief, the design record when there is one, and the
recorded decisions. Don't tell either one what the other found or what you
think of the plan.

## 2. Apply or ask

An `(asked)` item is a line of the design record, or a recorded decision, that
came from Jet's own answer. When there is no design record, or it has no scope items under `## Scope` (intake
may have written only a Vocabulary), the brief's done-when and Not doing lines
count as `(asked)` too. A cut touches one when it removes, weakens or delays
what the item says. To check, follow the cut from its unit to the requirements
it serves, and from those to the items they cite.

- **A cut that touches no `(asked)` item:** apply it to the plan and list it.
- **A cut that touches one, and anything to add:** ask Jet. Look up facts
  yourself first. The `grilling` skill's Ask section says where the questions
  go, and its Record as you go section how to record the answers.

Applying a cut leaves no loose ends in the plan:

- A requirement that no unit serves any more goes too. If it cites an `(asked)`
  item, the cut touches that item, so ask.
- Take a removed ID out of every line that cites it, in the plan and in
  `verify.json` if it exists. Never renumber the IDs that stay.
- A deferred unit moves to the plan's list of what it isn't doing, with the
  event that would make it needed.

## 3. List the cuts

On a tracked task, write one `flagged-choice` line per applied cut under
`## Findings` (format in `/track`), citing the requirements or the unit it
touched. The next stop shows Jet every flagged line.

```bash
wb append "$task_file" Findings "- flagged-choice | Plan haircut: deferred the retry queue until a second caller exists | keep U5 in this plan | R4"
```

With no tracked task, list the cuts in chat.
