#!/usr/bin/env bash
# Tests for answer-check.py surface: which questions on a /decide page or
# buffer have no decision file. Synthetic files only, in a temp folder.
# Run: bash scripts/.config/scripts/tmux/tests/answer-check.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$SELF_DIR/answer-check.py"

FIX="$(mktemp -d -t answer-check-fixture.XXXXXX)"
trap 'rm -rf "$FIX"' EXIT
DEC="$FIX/decisions"
SPEC="$FIX/spec.json"
BUF="$FIX/buffer.md"

fail=0
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"
  else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}
reset() { rm -rf "$DEC"; mkdir -p "$DEC"; }
decision() { # <title> [<status> [<body>]]
  printf -- '---\nstatus: %s\nsupersedes: []\nsuperseded_by: []\nreview_at:\n---\n# %s\n\n%s\n' \
    "${2:-in-force}" "$1" "${3:-**Answer:** A.}" > "$DEC/$(find "$DEC" -type f | wc -l).md"
}
# The missing titles, then the exit code on its own line.
surface() { # <page|buffer> <file> [--open <title>]…
  local kind="$1" file="$2"; shift 2
  "$CHECK" surface --decisions "$DEC" "$@" "$kind" "$file" 2>/dev/null
  echo "exit $?"
}
one() { jq -n --arg t "$1" '{layout: "items", items: [{id: "a", title: $t}]}' > "$SPEC"; }

# --- matching a title to a decision ------------------------------------------------------
reset; one "Which store format?"
assert_eq "no decision: the title is printed, exit 3" "Which store format?
exit 3" "$(surface page "$SPEC")"
decision "which STORE-format"
assert_eq "case, punctuation and spacing don't count" "exit 0" "$(surface page "$SPEC")"
reset; decision "Which store" ; decision "Which store format, and where"
assert_eq "part of a title, or more than it, is not a match" "Which store format?
exit 3" "$(surface page "$SPEC")"
reset; decision "Which store format?" superseded
assert_eq "a superseded decision counts" "exit 0" "$(surface page "$SPEC")"
reset; decision "Storage" in-force $'**Answer:** B.\n\nQuestion: Something else\nQuestion: which store format'
assert_eq "a Question: line counts" "exit 0" "$(surface page "$SPEC")"
reset; decision "Storage" in-force $'We discussed Question: which store format\n# Which store format?'
assert_eq "the title elsewhere in a body does not" "Which store format?
exit 3" "$(surface page "$SPEC")"
reset; one "ÉCOLE: où?"; decision "école où"
assert_eq "accented letters match across case" "exit 0" "$(surface page "$SPEC")"
reset; decision "ecole o"
assert_eq "and are not dropped" "ÉCOLE: où?
exit 3" "$(surface page "$SPEC")"
reset; one "???"; decision "!!!"
assert_eq "a title with no letters or digits is compared as it is" "???
exit 3" "$(surface page "$SPEC")"
decision "???"
assert_eq "and matches itself" "exit 0" "$(surface page "$SPEC")"
rm -rf "$DEC"; one "Which store format?"
assert_eq "no decisions folder means no decisions" "Which store format?
exit 3" "$(surface page "$SPEC")"

# --- --open ------------------------------------------------------------------------------
reset
jq -n '{layout: "items", items: [{id: "a", title: "First one"}, {id: "b", title: "Second one"}]}' > "$SPEC"
assert_eq "--open passes the title it names, matched the same way" "Second one
exit 3" "$(surface page "$SPEC" --open "first ONE?")"
assert_eq "--open repeats" "exit 0" "$(surface page "$SPEC" --open "First one" --open "Second one")"
assert_eq "an --open title that isn't on the surface changes nothing" "First one
Second one
exit 3" "$(surface page "$SPEC" --open "Third one")"

# --- pages -------------------------------------------------------------------------------
jq -n '{layout: "items", rev: "2",
  decided: [{id: "a", title: "Round one, kept", decision: "A", round: 1},
            {id: "b", title: "Round one, lost", decision: "B", round: 1},
            {title: "Settled before the page", decision: "C"}],
  items: [{id: "c", title: "Round two"}]}' > "$SPEC"
reset; decision "Round one, kept"
assert_eq "a two-round page: its items, and decided entries that carry a round" "Round two
Round one, lost
exit 3" "$(surface page "$SPEC")"
jq -n '{layout: "verdicts", verdicts: [], items: [{id: "a", title: "Row"}]}' > "$SPEC"
assert_eq "a verdicts page has nothing to check" "exit 0" "$(surface page "$SPEC")"
echo '{not json' > "$SPEC"
assert_eq "a spec that isn't JSON is a failed check, not a missing title" "exit 1" "$(surface page "$SPEC")"

# --- buffers -----------------------------------------------------------------------------
reset
cat > "$BUF" <<'MD'
# Decisions: storage
<!-- Tick one box per question.
## 8. In a comment
-->

## Decisions made

- Something settled earlier

## 1. Which format

- [x] A. Markdown

> ## 7. In a quote

```markdown
## 9. In a fence
~~~
## 10. Still in the fence
```

### Questions / Notes

_(yours)_

## T2. Where it lives

## Anything else
MD
assert_eq "Questions: the numbered headings, a letter before the number or not, and nothing quoted, commented or fenced" "Which format
Where it lives
exit 3" "$(surface buffer "$BUF")"
decision "Which format"
assert_eq "a recorded one is left out" "Where it lives
exit 3" "$(surface buffer "$BUF")"

reset
cat > "$BUF" <<'MD'
# Interview: storage

## Decisions made

## I1. Who reads it

Answer: me

## I2. How often

Answer:

## I3. Anything else

_(yours)_
MD
assert_eq "Interview: the I-numbered headings, never Anything else" "Who reads it
How often
exit 3" "$(surface buffer "$BUF")"

cat > "$BUF" <<'MD'
# Triage: the storage review

## store.go

### Finding 1 — Ticked

- [x] **A — fix it**
- [ ] **Skip**

### Questions / Notes

_(yours)_

### Finding 2 — Left alone

```markdown
- [x] an example
```

- [ ] **A — fix it**

### Questions / Notes

_(yours)_

### Finding 3 - Noted

- [ ] **A — fix it**

### Questions / Notes

_(yours)_ is this real?

## other.go

### Finding 4 – Noted without the placeholder

- [ ] **A — fix it**

### Questions / Notes

why now?

### Finding 5 — Last, left alone

- [ ] **A — fix it**

### Questions / Notes

_(yours)_

## Notes on the review

Some text that belongs to no finding.
MD
assert_eq "Triage: only findings with a tick or a note" "Ticked
Noted
Noted without the placeholder
exit 3" "$(surface buffer "$BUF")"

printf '# Run and paste: login\n\n## 1. Check the login\n\nOutput: ok\n' > "$BUF"
assert_eq "Run and paste has nothing to check" "exit 0" "$(surface buffer "$BUF")"
printf '# Picks\n\n## 1. Tidy the logs\n' > "$BUF"
assert_eq "nor does an unknown shape" "exit 0" "$(surface buffer "$BUF")"

if [ "$fail" = 0 ]; then echo "ALL PASS"; else echo "FAILURES"; fi
exit "$fail"
