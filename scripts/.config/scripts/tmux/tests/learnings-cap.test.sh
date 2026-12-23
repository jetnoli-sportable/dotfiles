#!/usr/bin/env bash
# learnings.md files are staging: at most 10 entries each, cleared by
# /weekly-review. An entry is one line starting "- YYYY-MM-DD "; its
# continuation lines and sub-bullets are indented and don't count.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)"
SKILLS="$REPO/claude/.claude/skills"
SHARED="$SKILLS/track/shared.md"
WEEKLY="$SKILLS/weekly-review/SKILL.md"
CAP=10
TMP="$(mktemp -d -t learnings-cap.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

fail=0
ok() { echo "ok   - $1"; }
bad() {
  echo "FAIL - $1"
  fail=1
}

pin() {
  if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3 (no \"$2\" in ${1#"$REPO"/})"; fi
}

D='20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]'

entries() { grep -cE "^- $D " "$1"; }

# Lines that would hold an entry the count misses: a list item or a date at the
# left margin, a dated heading, a dated sub-bullet, or any unindented text once
# the entries have started.
strays() {
  awk -v d="$D" '
    $0 ~ ("^- " d " ") { seen = 1; next }
    (seen && /^[^ \t]/) || /^([-*+]|[0-9]+[.)])[ \t]/ ||
    $0 ~ ("^(#+ *)?" d) || $0 ~ ("^[ \t]+([-*+]|[0-9]+[.)])[ \t]+" d) { print FILENAME ":" FNR ": " $0 }
  ' "$1"
}

# Prints why a file breaks the rule; prints nothing when it is fine.
problems() {
  local n
  n="$(entries "$1")"
  [ "$n" -le "$CAP" ] || echo "$n entries, the cap is $CAP"
  strays "$1"
}

for s in decide quick-wins verify-plan; do
  if [ -f "$SKILLS/$s/learnings.md" ]; then ok "$s keeps its learnings.md"; else bad "$s/learnings.md is gone"; fi
done

for f in "$SKILLS"/*/learnings.md; do
  p="$(problems "$f")"
  if [ -z "$p" ]; then ok "${f#"$REPO"/} has $(entries "$f") entries, each in the counted format"; else bad "${f#"$REPO"/}: $p"; fi
done

# The counter itself, on a copy of a real file filled to the cap.
fixture="$TMP/learnings.md"
cp "$SKILLS/verify-plan/learnings.md" "$fixture"
while [ "$(entries "$fixture")" -lt "$CAP" ]; do
  printf '%s\n' "- 2026-12-01 — filler, wrapped" "  onto a second line:" "  - with a sub-bullet" >>"$fixture"
done
if [ -z "$(problems "$fixture")" ]; then ok "ten entries pass, wrapped lines and sub-bullets uncounted"; else bad "ten entries should pass: $(problems "$fixture")"; fi

while IFS='|' read -r name line; do
  cp "$fixture" "$TMP/eleventh.md"
  printf '%s\n' "$line" >>"$TMP/eleventh.md"
  if [ -n "$(problems "$TMP/eleventh.md")" ]; then ok "an eleventh entry fails: $name"; else bad "an eleventh entry got through: $name"; fi
done <<'CASES'
in the format|- 2026-12-02 — one more
no date|- one more
no bullet|2026-12-02 — one more
another bullet|* 2026-12-02 — one more
a colon after the date|- 2026-12-02: one more
a dated heading|## 2026-12-02 one more
a dated sub-bullet|  - 2026-12-02 — one more
plain text|One more.
CASES

pin "$SHARED" "Record a lesson only from a failed test, an accepted finding, a correction from Jet or a step that slowed or misled the run." "a lesson has four sources"
pin "$SHARED" "a hook or lint rule, a test, a skill edit or a decision. Otherwise drop it." "a lesson goes to one place or is dropped"
pin "$SHARED" "\`wb new --prospective dotfiles <slug>\`" "a work-repo lesson about a skill becomes a task"
pin "$WEEKLY" "claude/.claude/skills/*/learnings.md" "weekly-review gathers every learnings.md"
pin "$WEEKLY" "## Clear the learnings files" "weekly-review clears them"
for s in decide quick-wins verify-plan; do
  pin "$SKILLS/$s/SKILL.md" "at most 10 entries" "$s states the cap"
  pin "$SKILLS/$s/SKILL.md" "track/shared.md" "$s points at the lesson rule"
done

exit "$fail"
