# The design stage

Lane's `design` stage turns the brief into a design record, which Jet confirms
with the plan on the `plan-approved` page. It grills with the docs: read what is written first, then
ask only what the docs leave open. It stops only to ask; Jet confirms the
record on the `plan-approved` page.

The format of `design-record.md` is in `records.md` ("design-record.md"), with
a worked example in `fixtures/chain-task/`. Don't restate it here.

## 1. Read the docs first

Read, in this order:

1. The brief: the task file (`wb task-file`), its body and its Decisions.
2. The dossier: `$dossier/`, including `concepts.md` and any handoffs.
3. Earlier decisions: the files in `$dossier/decisions/`, in force and
   superseded.
4. The Research section of `$dossier/design-record.md`, which `research`
   filled. When `research` was skipped, its recorded reason says why.

Finding facts is your job. Look up anything in the code or the store yourself;
never ask Jet for it.

## 2. List what the docs leave open

Write down, for yourself:

- the design choices no doc settles;
- the assumptions the work rests on (a fact taken as true but not checked);
- the invariants it must keep (a rule that holds before and after every step);
- the terms it uses that a reader could take two ways;
- the scope: what is in, what is out, and how much Jet will spend on it.

Scope is always on the list. The brief leaves it open on purpose, or states
only the parts that are firm, because research and design tend to move it.
Confirm what the brief states and ask what it leaves open; never carry a
scope over from the brief unasked.

An item the docs settle goes into the record with its source, not into a
question. An assumption or invariant becomes a question only when it is in
doubt.

## 3. Ask

Run the `grilling` skill on the open items only: its rounds, frontier and
recommended answers. Don't edit that skill (it carries a third-party licence);
these steps wrap it. The surface follows the count of questions in a round:

- **Up to three:** ask them inline in chat, in grilling's format.
- **Four or more:** put them on one `/decide` page. Follow-ups go on that
  same page as a later round, never on a new page.

This threshold wins over `/decide`'s own counts. Record each answer through
`/decide` section 5 or `wb decision`, so it lands in `decisions/`.

## 4. Write the design record

Write or update `$dossier/design-record.md` in place:

- each choice as `DD<n>`, each invariant as `DI<n>`, each assumption as
  `DA<n>`, citing the decision file or doc it came from;
- end an item with `(asked)` when it came from Jet's answer to a question.
  An unmarked item was settled from the docs, and the `plan-approved` page
  marks those for Jet to check;
- the scope under `## Scope`, each line a `DD<n>`: what is in, what is out,
  and the size Jet agreed to, so the plan can cite them;
- the vocabulary, one line per term;
- keep the Research section `research` wrote; add to it, don't rewrite it.

IDs are stable. Never renumber one; a dropped item leaves its number unused.
The `plan` stage cites these IDs from its requirements, and `id-chain.py`
blocks the move out of `plan` when a cited ID is missing.

## 5. Move on to plan

`design` is not a stopping stage. Grilling's questions stop the turn until Jet
answers them, and his answers are his review of the design. With the record
written, arm `/wb-continue /track plan` so `plan` starts in a fresh session.
Jet confirms the whole record once, on the `plan-approved` review page, which
marks the items settled without asking him.

## Grilling at other stages

Grilling may also run at `intake`, `research` and `plan` when a question comes
up there. Use the same steps: docs first, the same thresholds, and answers
recorded as decisions. Anything it settles about the design goes into
`design-record.md` with a new ID.
