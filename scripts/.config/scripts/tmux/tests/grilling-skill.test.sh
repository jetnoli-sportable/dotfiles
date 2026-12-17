#!/usr/bin/env bash
# Pins the rules of the grilling skill (claude/.claude/skills/grilling) so an
# edit can't silently drop one. The scenarios they come from are in
# claude/.claude/skills/grilling/references/scenarios.md.
#
# Run: bash scripts/.config/scripts/tmux/tests/grilling-skill.test.sh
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

pin() { # <file> <fixed string> <rule it pins>
  if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3 (no \"$2\" in ${1#"$REPO"/})"; fi
}

pin "$SKILL" "wb decision" "each answer is recorded with wb decision"
pin "$SKILL" "/decide" "four or more questions go on a /decide page"
pin "$SKILL" "same page" "later rounds go on the same page"
pin "$SKILL" "_Avoid_" "glossary entries name rejected synonyms"
pin "$SKILL" "Sonnet" "the review round uses a Sonnet reviewer"
pin "$SKILL" "Fable" "the review round uses a Fable reviewer"
pin "$SKILL" "sizing-test.md" "the over-engineering reviewer is briefed with sizing-test.md"
pin "$SKILL" "Settled" "with no wb task, a Settled list in chat"
pin "$SKILL" "plan-haircut" "the review round notes the plan-haircut step"
pin "$SKILL" "every fact looked up" "done waits for every lookup"
pin "$LICENSE" "MIT" "LICENSE keeps the MIT text"
pin "$LICENSE" "Matt Pocock" "LICENSE keeps the credit to Matt Pocock"

# grilling's review round briefs a reviewer with these two files.
for f in sequencing-checks.md sizing-test.md; do
  if [ -f "$SKILLS/pragmatic-review/references/$f" ]; then
    ok "pragmatic-review/references/$f exists"
  else
    bad "pragmatic-review/references/$f is gone; grilling's review round reads it, so repoint grilling/SKILL.md first"
  fi
done

exit "$fail"
