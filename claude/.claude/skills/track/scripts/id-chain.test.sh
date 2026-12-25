#!/usr/bin/env bash
# id-chain.test.sh — runs id-chain.py against the chain-task fixture (copied to a
# temp dir; nothing is written into the repo) and checks each scenario.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
TOOL="$SCRIPT_DIR/id-chain.py"
FIXTURE="$SKILL_DIR/fixtures/chain-task"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/id-chain-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAIL=0
pass() { echo "PASS: $1"; }
fail() {
  echo "FAIL: $1"
  FAIL=1
}

fresh() {
  cp -R "$FIXTURE" "$WORK/$1"
  TASK="$WORK/$1/chain-task.md"
  REPO="$WORK/$1/repo"
  PLAN="$REPO/docs/plans/2026-12-01-0900-feat-shelf-labels-plan.md"
  DOSSIER="$WORK/$1/dossiers/chain-task"
  VJ="$DOSSIER/verify/verify.json"
  OUT="$WORK/$1.out"
  ERR="$WORK/$1.err"
}

check() {
  python3 "$TOOL" --check --repo "$REPO" "$TASK" >"$OUT" 2>"$ERR"
  RC=$?
}
data() {
  python3 "$TOOL" --repo "$REPO" "$TASK" >"$OUT" 2>"$ERR"
  RC=$?
}
stamp() {
  python3 "$TOOL" --stamp --repo "$REPO" "$TASK" >"$OUT" 2>"$ERR"
  RC=$?
}

rc() { if [ "$RC" = "$2" ]; then pass "$1"; else fail "$1 (rc=$RC)"; fi; }

has() {
  local label="$1" file="$2" sub ok=1
  shift 2
  for sub in "$@"; do grep -qF -- "$sub" "$file" 2>/dev/null || {
    ok=0
    echo "  missing: $sub"
  }; done
  if [ "$ok" = 1 ]; then pass "$label"; else fail "$label"; fi
}

lacks() { if ! grep -qF -- "$3" "$2" 2>/dev/null; then pass "$1"; else fail "$1"; fi; }

row() {
  python3 - "$OUT" "$3" "$2" <<'PY' && pass "$1" || fail "$1"
import json, sys
d = json.load(open(sys.argv[1]))
r = next(x for x in d["requirements"] if x["id"] == sys.argv[2])
ok = eval(sys.argv[3])
if not ok:
    print("  row:", json.dumps(r))
sys.exit(0 if ok else 1)
PY
}

edit_json() {
  python3 - "$VJ" "$1" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
exec(sys.argv[2])
json.dump(d, open(sys.argv[1], "w"), indent=2)
PY
}

fresh main
check
rc "intact fixture passes --check" 0
[ ! -s "$OUT" ] && pass "intact fixture prints no broken link" || fail "intact fixture prints no broken link"
data
rc "data mode exits 0" 0
row "R1 chain" 'r["design"] == ["DD1"] and r["tests"] == ["T1"] and r["steps"] == [] and r["units"] == ["U1"] and r["gap"] is False' R1
row "R2 chain" 'r["design"] == ["DD1", "DI1"] and r["tests"] == ["T1"] and r["steps"] == ["S1"] and r["units"] == ["U1"]' R2
row "R4 chain" 'r["design"] == ["DA1"] and r["tests"] == ["T2"] and r["units"] == ["U2"]' R4
row "findings join by R-ID and by unit" 'r["findings"] == ["5d6e7f8", "chain-repo--label-colours"]' R2
row "D1 in the plan is not read as a design ID" 'r["design"] == ["DD2"]' R3

fresh newfindings
python3 - "$TASK" <<'PY'
import sys
t = open(sys.argv[1]).read()
new = """## Findings

- fixed | New fix | R4
- known-gap | New gap | U2
- flagged-choice | New choice | the other option | R4
- fixed | New fix citing nothing
- flagged-fix | 91a2b3c | Old flagged fix | the other option | R4
"""
open(sys.argv[1], "w").write(t.replace("## Findings\n\n", new, 1))
PY
check
rc "old and new Findings lines pass --check" 0
data
row "a new finding is named by its text, an old one by its commit" 'r["findings"] == ["New fix", "New gap", "New choice", "91a2b3c"]' R4
row "  and old lines join as before" 'r["findings"] == ["5d6e7f8", "chain-repo--label-colours"]' R2

fresh ae3-untested
edit_json 'd["tests"] = [t for t in d["tests"] if t["id"] != "T2"]'
check
rc "R4 with no test fails --check" 1
has "the refusal names R4" "$OUT" "R4"
[ "$(wc -l <"$OUT" | tr -d ' ')" = 1 ] && pass "one line for one broken link" || fail "one line for one broken link ($(cat "$OUT"))"

fresh ae3-reword
stamp
rc "stamp exits 0" 0
[ -f "$DOSSIER/plan-approved.json" ] && pass "stamp writes plan-approved.json" || fail "stamp writes plan-approved.json"
check
lacks "no warning right after the stamp" "$ERR" "Plan changes"
sed -i 's/^- R2\. Labels print in the order they were asked for/- R2. Labels come out in the order they were requested/' "$PLAN"
check
rc "reworded R2 with links intact passes" 0
has "plan-changed warning prints" "$ERR" "warning: plan changed after plan-approved with no new line under ### Plan changes"
sed -i 's/^(none yet)$/- 2026-12-02 10:00 | Reworded R2 to match the printer screen | R2/' "$PLAN"
check
rc "logged change passes" 0
lacks "no warning once the change is logged" "$ERR" "warning:"

fresh rerender
printf '\n<!-- verify-plan:begin -->\n## Verification\n\n- planned\n<!-- verify-plan:end -->\n' >>"$PLAN"
stamp
sed -i 's/^- planned$/- built/' "$PLAN"
check
lacks "re-rendering the Verification block after the stamp is no plan change" "$ERR" "warning:"
sed -i 's/^- R2\. Labels print in the order they were asked for/- R2. Labels come out in the order they were requested/' "$PLAN"
check
has "  an edit outside the block still warns" "$ERR" "warning: plan changed after plan-approved"

fresh dd9
sed -i 's/(DA1)$/(DD9)/' "$PLAN"
check
rc "R4 citing DD9 fails" 1
has "names the broken design link" "$OUT" "R4 cites DD9, which the design record lacks"

fresh nodesign
sed -i 's/ (DA1)$//' "$PLAN"
check
rc "R4 with no design ID fails" 1
has "names the requirement with no design ID" "$OUT" "R4 cites no design ID"

fresh built-v1
sed -i 's/^- U1 | 1a2b3c4 | Label printer and its queue | R1, R2$/- U1 | 1a2b3c4 | Label printer and its queue/' "$TASK"
check
rc "Built line with no R-ID field fails" 1
has "names the unit" "$OUT" "built unit U1 cites no requirement"

fresh built-title
sed -i 's/^- U2 | 2b3c4d5 | Keep the R4 check honest | R4$/- U2 | 2b3c4d5 | Keep the R4 check honest/' "$TASK"
check
rc "Built title with R4 and no R-ID field fails" 1
has "names U2" "$OUT" "built unit U2 cites no requirement"
data
row "the title's R4 is not a citation" 'r["units"] == []' R4

fresh gap
data
row "R3 covered by accepted_gap is marked as a gap" 'r["gap"] is True and r["tests"] == [] and r["steps"] == [] and r["gap_reason"].startswith("No printer")' R3
check
rc "accepted gap with a reason passes" 0

fresh open-decision
edit_json 'del d["requirements"][2]["accepted_gap"]'
check
rc "R3 covered only by an open decision fails" 1
has "names R3 as untested" "$OUT" "R3 has no test or walkthrough step citing it"

fresh dup-rid
sed -i 's/^- R4\. A printer that reports no size is refused with a message\. (DA1)$/- R4. A printer that reports no size is refused with a message. (DD9)\n- R4. A second R4 that cites a real design ID. (DA1)/' "$PLAN"
check
rc "an R-ID defined twice fails" 1
has "says R4 is defined twice" "$OUT" "R4 is defined twice"
has "the first R4's broken link still shows" "$OUT" "R4 cites DD9, which the design record lacks"

fresh no-ids
printf '# Shelf labels - Plan\n\n### Requirements\n\n- Print a label from the record page.\n' >"$PLAN"
check
rc "plan with no IDs fails" 1
has "says plan carries no IDs" "$OUT" "plan carries no IDs"

[ "$FAIL" = 0 ] && echo "all passed" || {
  echo "FAILED"
  exit 1
}
