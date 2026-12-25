#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)"
SKILLS="$REPO/claude/.claude/skills"
SKILL="$SKILLS/grilling/SKILL.md"
LICENSE="$SKILLS/grilling/LICENSE"

fail=0
ok() { echo "ok   - $1"; }
bad() {
  echo "FAIL - $1"
  fail=1
}

pin() {
  if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3 (no \"$2\" in ${1#"$REPO"/})"; fi
}

pin "$SKILL" "Record each answer with \`wb decision\` as soon as it settles" "each answer is recorded with wb decision as it settles"
pin "$SKILL" "**One to three questions:** in chat" "one to three questions go in chat"
pin "$SKILL" "**Four or more:** on one \`/decide\` page" "four or more questions go on a /decide page"
pin "$SKILL" "the repo's glossary, so" "read first includes the glossary"
pin "$SKILL" "Later rounds go on that same page" "later rounds go on the same page"
pin "$SKILL" "_Avoid_" "glossary entries name rejected synonyms"
pin "$SKILL" "Sonnet" "the review round uses a Sonnet reviewer"
pin "$SKILL" "Fable" "the review round uses a Fable reviewer"
pin "$SKILL" "sizing-test.md" "the over-engineering reviewer is briefed with sizing-test.md"
pin "$SKILL" "Settled" "with no wb task, a Settled list in chat"
pin "$SKILL" "plan-haircut" "the review round notes the plan-haircut step"
pin "$SKILL" "every fact looked up" "done waits for every lookup"
pin "$LICENSE" "MIT" "LICENSE keeps the MIT text"
pin "$LICENSE" "Matt Pocock" "LICENSE keeps the credit to Matt Pocock"

for f in sequencing-checks.md sizing-test.md; do
  if [ -f "$SKILLS/pragmatic-review/references/$f" ]; then
    ok "pragmatic-review/references/$f exists"
  else
    bad "pragmatic-review/references/$f is gone; grilling's review round reads it, so repoint grilling/SKILL.md first"
  fi
done

if [ -e "$SKILLS/wait-what" ]; then bad "wait-what is back; grilling is the glossary's reader"; else ok "wait-what is removed"; fi

for f in "$SKILLS"/track/{tracks,stages}/*.md "$SKILLS/track/shared.md" "$SKILLS/track/references/design-stage.md"; do
  if grep -qiE "up to three|four or more" "$f"; then
    bad "${f#"$REPO"/} restates the question threshold; point it at grilling instead"
  else
    ok "${f#"$REPO"/} leaves the question threshold to grilling"
  fi
done

exit "$fail"
