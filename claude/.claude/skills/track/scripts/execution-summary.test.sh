#!/usr/bin/env bash
# execution-summary.test.sh — runs execution-summary.py against the summary-task fixture
# (copied to a temp dir; nothing is written into the repo) and checks the six U8 scenarios.
# Run: bash execution-summary.test.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
TOOL="$SCRIPT_DIR/execution-summary.py"
FIXTURE="$SKILL_DIR/fixtures/summary-task"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/execution-summary-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAIL=0
pass() { echo "PASS: $1"; }
fail() {
  echo "FAIL: $1"
  FAIL=1
}

# fresh <name>: copies the fixture to $WORK/<name>; sets TASK and PAGE.
fresh() {
  cp -R "$FIXTURE" "$WORK/$1"
  TASK="$WORK/$1/summary-task.md"
  PAGE="$WORK/$1/dossiers/summary-task/execution-summary.html"
}

# run: generates the page; sets RC.
run() {
  python3 "$TOOL" "$TASK" >/dev/null 2>&1
  RC=$?
}

# has <label> <substring>...: the page must hold every substring.
has() {
  local label="$1" sub ok=1
  shift
  for sub in "$@"; do grep -qF -- "$sub" "$PAGE" 2>/dev/null || {
    ok=0
    echo "  missing: $sub"
  }; done
  if [ "$ok" = 1 ]; then pass "$label"; else fail "$label"; fi
}

# lacks <label> <substring>: the page must not hold it.
lacks() {
  if [ -f "$PAGE" ] && ! grep -qF -- "$2" "$PAGE"; then pass "$1"; else fail "$1"; fi
}

# before <label> <a> <b>: a first appears on the page before b.
before() {
  local a b
  a="$(grep -boF -m1 -- "$2" "$PAGE" 2>/dev/null | head -n1 | cut -d: -f1)"
  b="$(grep -boF -m1 -- "$3" "$PAGE" 2>/dev/null | head -n1 | cut -d: -f1)"
  if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; then pass "$1"; else fail "$1 ($a, $b)"; fi
}

# 1. The fixture: three units with commits, both defaults with titles, a finding of each
#    kind, two PRs in the recorded (last-block) order with state and description.
fresh main
run
[ "$RC" = 0 ] && pass "fixture exits 0" || fail "fixture exits 0 (rc=$RC)"
has "units with commits" "U1" "1a2b3c4" "U2" "2b3c4d5" "U3" "3c4d5e6" "Track-aware restart classing"
has "defaults with titles" "Where the run marker lives" "Whether a finding is fixed now" "KTD3 of the plan"
has "findings of each kind" "Arm path ignores a missing definition" "5d6e7f8" "Stage note names the wrong file" "6e7f809" "Brake counts a typed arm twice"
has "PR state and description" "draft" "open" "Adds the track definitions." "Second paragraph with &lt;b&gt;markup&lt;/b&gt; &amp; an ampersand."
before "PRs follow the last merge-order block (201 before 202)" "#201" "#202"
has "section ids" 'id="prs"' 'id="built"' 'id="defaults"' 'id="findings"' 'id="followups"'
before "section order: prs, built" 'id="prs"' 'id="built"'
before "section order: built, defaults" 'id="built"' 'id="defaults"'
before "section order: defaults, findings" 'id="defaults"' 'id="findings"'
before "section order: findings, follow-ups" 'id="findings"' 'id="followups"'
lacks "clean fixture has no Could not read section" "Could not read"
lacks "non-default decision is left out" "Not a default"

# 2. Byte-identical on a second run.
cp "$PAGE" "$WORK/first.html"
run
cmp -s "$WORK/first.html" "$PAGE" && pass "two runs are byte-identical" || fail "two runs are byte-identical"

# 3. Parked finding shows its task; unlinked follow-up shows as unlinked.
has "parked shows its task" "dotfiles--wb-brake-window"
has "unlinked follow-up" "Docs mention the old flag" "unlinked"

# 4. No ## Built: says nothing recorded, exit 0.
fresh nobuilt
python3 - "$TASK" <<'PY'
import re, sys
p = sys.argv[1]
t = open(p).read()
open(p, "w").write(re.sub(r"## Built\n\n(- .*\n)+\n", "", t))
PY
run
[ "$RC" = 0 ] && pass "no Built exits 0" || fail "no Built exits 0 (rc=$RC)"
has "no Built says nothing recorded" "Nothing recorded"
lacks "no Built page has no unit" "1a2b3c4"

# 5. Malformed Findings line: under Could not read; the others still render.
fresh malformed
sed -i 's/^- fixed-now | 6e7f809 | .*/- this line is not a finding/' "$TASK"
run
[ "$RC" = 0 ] && pass "malformed exits 0" || fail "malformed exits 0 (rc=$RC)"
has "malformed line is listed" "Could not read" "this line is not a finding"
has "other findings still render" "Arm path ignores a missing definition" "Brake counts a typed arm twice"
before "malformed line sits under Could not read" "Could not read</h2>" "this line is not a finding"

# 6. Missing prs.json: merge order from the task file, state unknown.
fresh noprs
rm "$WORK/noprs/dossiers/summary-task/summary/prs.json"
run
[ "$RC" = 0 ] && pass "no prs.json exits 0" || fail "no prs.json exits 0 (rc=$RC)"
has "merge order from task file, state unknown" "#201" "#202" "unknown" "The track and stage fields"
before "task-file order kept" "#201" "#202"

[ "$FAIL" = 0 ] && echo "all passed" || {
  echo "FAILED"
  exit 1
}
