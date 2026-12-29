#!/usr/bin/env bash
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)"
SKILLS="$REPO/claude/.claude/skills"
SKILL="$SKILLS/grilling/SKILL.md"
LICENSE="$SKILLS/grilling/LICENSE"
CUT="$SKILLS/haircut/references/plan-haircut.md"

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
pin "$SKILL" "--answers \"<question title>\"" "a decision under another title names its question"
pin "$SKILL" "in the ❓ format with the same title" "an unsettled question is asked again with the same title"
pin "$SKILL" "**One to three questions:** in chat" "one to three questions go in chat"
pin "$SKILL" "**Four or more:** on one \`/decide\` page" "four or more questions go on a /decide page"
pin "$SKILL" "the repo's glossary, so" "read first includes the glossary"
pin "$SKILL" "Later rounds go on that same page" "later rounds go on the same page"
pin "$SKILL" "_Avoid_" "glossary entries name rejected synonyms"
pin "$SKILL" "Settled" "with no wb task, a Settled list in chat"
pin "$SKILL" "haircut/references/plan-haircut.md" "the review round briefs its reviewers from the plan haircut"
pin "$SKILL" "before a plan is written" "on a tracked task, the round reviews the design and the plan haircut the plan"
pin "$SKILL" "Questions the plan haircut raised" "the plan haircut's questions start no second review round"
pin "$SKILL" "every fact looked up" "done waits for every lookup"
pin "$LICENSE" "MIT" "LICENSE keeps the MIT text"
pin "$LICENSE" "Matt Pocock" "LICENSE keeps the credit to Matt Pocock"

pin "$SKILLS/haircut/SKILL.md" "references/plan-haircut.md" "/haircut plan leads to the plan haircut"
pin "$CUT" "**Over-engineering**, on Sonnet" "the over-engineering reviewer is Sonnet"
pin "$CUT" "**Gaps**, on Fable" "the gaps reviewer is Fable"
pin "$CUT" "remove, defer or reorder" "the over-engineering reviewer only cuts"
for f in sequencing-checks.md sizing-test.md; do
  pin "$CUT" "$f" "the over-engineering reviewer is briefed with $f"
  if [ -f "$SKILLS/haircut/references/$f" ]; then ok "haircut/references/$f exists"; else bad "haircut/references/$f is gone; plan-haircut.md briefs a reviewer with it"; fi
done

if [ -e "$SKILLS/wait-what" ]; then bad "wait-what is back; grilling is the glossary's reader"; else ok "wait-what is removed"; fi

# In a task, `wb decide-open page` is refused without one of these flags.
opens="$(grep -rnoE --include='*.md' 'wb decide-open page[^`]*' "$SKILLS")"
if [ -n "$opens" ]; then ok "the skills open pages with wb decide-open page"; else bad "no skill names wb decide-open page"; fi
bare="$(grep -vE -- '--spec|--no-check' <<<"$opens")"
if [ -z "$bare" ]; then ok "every wb decide-open page has --spec or --no-check"; else bad "wb decide-open page without --spec or --no-check: ${bare//"$REPO"\//}"; fi

for f in "$SKILLS"/track/{tracks,stages}/*.md "$SKILLS/track/shared.md" "$SKILLS/track/references/design-stage.md"; do
  if grep -qiE "up to three|four or more" "$f"; then
    bad "${f#"$REPO"/} restates the question threshold; point it at grilling instead"
  else
    ok "${f#"$REPO"/} leaves the question threshold to grilling"
  fi
done

exit "$fail"
