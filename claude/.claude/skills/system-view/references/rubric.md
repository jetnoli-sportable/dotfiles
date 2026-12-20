# The risk rubric

A risk's colour tells a reviewer where to look first, so it must follow one
rule for every change. You do not pick the colour. You state the facts the
rubric needs, and wb-store derives the level from them. You also state the
level you expect. wb-store compares the two and lists any mismatch in
Checks, so a mismatch means one of your facts is wrong or your stated level
is.

The spec doc, `docs/system-spec.md` in wb-store, spells each fact's field
name and the exact rule under "What wb-store works out". This page says how
to decide each fact.

## The facts

**Guard.** Name the test, type check, CI step or runtime check that would
catch the failure before a user meets it. Name a real one you read, such as
"the test that rejects an empty batch". Leave it empty when nothing guards
the path. A test you only expect someone to write is not a guard.

**Scope.** A code risk lives in the code on the page. A rollout risk
depends on where or when the code runs: a release, a stage, an environment,
a migration order, a flag's value in production. Pick rollout whenever the
risk turns on something outside the diff that ships separately.

**Live.** Set it when the path runs today, and you read a line or a record
that shows it. Examples: a caller in the code, a cron entry, a route table,
a CI log. A path that only the new code calls is not live until it ships.

**Unread hops.** List each step on the path to the failure that you did not
read yourself. Examples: "the deploy config in the infra repo", "the
consumer of this queue". Leave the list empty only when you read every
step.

**Reached by.** Set this only for a risk in code the diff did not add. It
names the claim on the added line that now reaches that older code. See
"Older" below.

## How the facts become a level

Read the exact rule in the spec doc. In short:

- A guarded risk is an outline.
- An unguarded risk on a live path with no unread hops is red.
- Any other unguarded risk is amber. A path that is live only by a record
  nobody read is never red.
- A rollout risk with an unread hop is "not checked". It never sets the
  element's colour.

So a risk cannot turn red on a guess. To make a risk red you must read the
path end to end and find no guard.

## Older

"Older" tags a risk that sat in the code before this change and that the
change now reaches. It tells the reviewer the fix belongs in a follow-up,
not in this PR. wb-store sets the tag only when both of these hold:

- The risk's reached-by claim sits on a line the diff adds.
- The risk cites at least one claim of its own, and none of those claims
  sits on an added line.

A failure path the diff itself opens is never older, and neither is a
rollout risk. If the risk's own cited lines are new, it belongs to this
change.

Invented example: a change adds a call to an old `retry_upload` helper. The
helper retries forever on a 500 response. The risk cites a claim on the
helper's loop, an unchanged line, and its reached-by claim names the added
call. wb-store tags it older. If the change had added the loop, the risk
would not be older.

A fix for an older risk is a follow-up task, not a suggestion on the page.

## Writing the risk

- State the failure, its trigger and who sees it in one or two sentences.
- If the text starts with if, until, when or unless, its short label must
  keep that word. A label that drops the condition reads as a certainty, so
  the check fails it.
- Keep the label within the word cap in the spec doc.
- Cite the lines the risk rests on as claims, so the reviewer can jump to
  them and wb-store can test "older".
- Use a fail item for a failure path the change handles on purpose. Use a
  con for a cost that is not a failure. Use a trade for a choice between
  two goods, with what it gave and what it gave up.
