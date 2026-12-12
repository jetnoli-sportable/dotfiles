#!/usr/bin/env bash
# verify-plan.test.sh — tests verify-plan.py `check`: the example passes silently, and
# mutated copies of it fail with a message naming the item and field.
# Run: ./verify-plan.test.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
TOOL="$SCRIPT_DIR/verify-plan.py"
FIXTURE="$SKILL_DIR/fixtures/example-verify.json"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/verify-plan-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAIL=0
pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; FAIL=1; }

# check <file>: sets OUT and RC.
check() { OUT="$(python3 "$TOOL" check "$1" 2>&1)"; RC=$?; }

# mutate <name> <python statements on s>: writes a changed copy of the fixture to $WORK/<name>.json
mutate() {
  python3 - "$FIXTURE" "$WORK/$1.json" "$2" <<'PY'
import copy, json, sys
s = json.load(open(sys.argv[1]))
exec(sys.argv[3])
json.dump(s, open(sys.argv[2], "w"))
PY
}

# reject <name> <python> <substring>...: the mutated copy must fail and the output must hold every substring
reject() {
  local name="$1" py="$2"; shift 2
  mutate "$name" "$py"; check "$WORK/$name.json"
  local ok=1 sub
  [ "$RC" != 0 ] || ok=0
  for sub in "$@"; do [[ "$OUT" == *"$sub"* ]] || ok=0; done
  if [ "$ok" = 1 ]; then pass "rejects: $name"; else fail "rejects: $name (rc=$RC out=$OUT)"; fi
}

# accept <name> <python>: the mutated copy must pass with no output
accept() {
  mutate "$1" "$2"; check "$WORK/$1.json"
  if [ "$RC" = 0 ] && [ -z "$OUT" ]; then pass "accepts: $1"; else fail "accepts: $1 (rc=$RC out=$OUT)"; fi
}

# The fixture passes, silently.
check "$FIXTURE"
if [ "$RC" = 0 ] && [ -z "$OUT" ]; then pass "example fixture passes silently"; else fail "example fixture (rc=$RC out=$OUT)"; fi

# Dangling reference: the message names the test and the id.
reject unknown-req 's["tests"][0]["requirements"].append("R99")' "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["tests"][0]["id"])' "$FIXTURE")" "R99"
reject dup-req-id 's["requirements"][1]["id"] = s["requirements"][0]["id"]' "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["requirements"][0]["id"])' "$FIXTURE")" "duplicate"
reject bad-access 's["walkthrough"]["steps"][0]["access"] = ["root"]' "root" "local" "cloud-read" "cloud-write" "prod" "permission"
reject bad-lane 's["tests"][0]["lane"] = "smoke"' "smoke" "unit" "integration" "e2e" "walkthrough"
reject unknown-part 's["tests"][0]["real_parts"].append("nope")' "nope"
reject unknown-decision 's["tests"][0]["decision"] = "D99"' "D99"
reject proposed-on-answered 's["tests"][5]["decision"] = "D2"' "test T6: decision D2 is answered; set the test to planned, or remove it"
accept planned-on-answered 's["tests"][5]["decision"] = "D2"; s["tests"][5]["status"] = "planned"'
accept proposed-on-open "s['tests'][5]['decision'] = 'D1'"
reject unknown-step-req 's["walkthrough"]["steps"][0]["requirements"].append("R98")' "R98"
reject bad-step-id 's["walkthrough"]["steps"][0]["id"] = "S1/../x"' "S1/../x" "letters, digits"
reject bad-requirement-id 's["requirements"][0]["id"] = "R 1"' "R 1" "letters, digits"
reject blank-name 's["tests"][0]["name"] = "   "' "name"

# Coverage: strip the uncovered requirement's cover, then add each way out.
UNCOVERED='r = s["requirements"][-1]["id"]
for t in s["tests"]:
    t["requirements"] = [x for x in t["requirements"] if x != r]
for st in s["walkthrough"]["steps"]:
    st["requirements"] = [x for x in st["requirements"] if x != r]
for d in s["decisions"]:
    d["requirements"] = [x for x in d.get("requirements", []) if x != r]
s["requirements"][-1].pop("accepted_gap", None)'
reject uncovered "$UNCOVERED" "uncovered"
accept covered-by-open-decision "$UNCOVERED
d = [d for d in s['decisions'] if d['status'] == 'open'][0]
d['requirements'] = [r]"
accept covered-by-accepted-gap "$UNCOVERED
s['requirements'][-1]['accepted_gap'] = 'Cannot be exercised without a second household.'"
reject answered-decision-does-not-cover "$UNCOVERED
d = [d for d in s['decisions'] if d['status'] == 'answered'][0]
d['requirements'] = [r]" "uncovered"

# Optional sections.
accept no-parts 'del s["parts"]
for t in s["tests"]:
    t.pop("real_parts", None); t.pop("faked_parts", None)'
reject no-parts-but-tests-name-parts 'del s["parts"]' "real_parts"
accept no-run 's.pop("run", None)'
reject run-unknown-step 's["run"] = {"revision": s["walkthrough"]["revision"], "steps": {"S99": {"outcome": "passed"}}}' "S99"
reject run-bad-outcome 's["run"] = {"revision": s["walkthrough"]["revision"], "steps": {s["walkthrough"]["steps"][0]["id"]: {"outcome": "meh"}}}' "meh" "passed" "failed" "skipped" "not-run"
reject run-stale-revision 's["walkthrough"]["revision"] = 2; s["run"] = {"revision": 1, "steps": {s["walkthrough"]["steps"][0]["id"]: {"outcome": "passed"}}}' "revision 1" "revision 2" "record-run"
accept run-valid 's["run"] = {"revision": s["walkthrough"]["revision"], "steps": {s["walkthrough"]["steps"][0]["id"]: {"outcome": "skipped", "skip_reason": "no cloud access today"}}}'

# Optional title and summary: strings, never required.
reject title-not-string 's["title"] = 5' "title"
reject summary-not-string 's["summary"] = ["x"]' "summary"
accept no-title-no-summary 's.pop("title", None); s.pop("summary", None)'
reject bad-stage 's["stage"] = "done"' "stage" "shaping"
reject blank-task 's["task"] = ""' "task"
OUT="$(python3 "$TOOL" check 2>&1)"; RC=$?
if [ "$RC" != 0 ] && [[ "$OUT" == *"required"* ]]; then pass "rejects: missing file argument"; else fail "missing file argument (rc=$RC out=$OUT)"; fi

# Unreadable input fails cleanly.
echo "{not json" > "$WORK/broken.json"; check "$WORK/broken.json"
if [ "$RC" != 0 ] && [ -n "$OUT" ]; then pass "rejects: malformed json"; else fail "malformed json (rc=$RC)"; fi
check "$WORK/missing.json"
if [ "$RC" != 0 ] && [ -n "$OUT" ]; then pass "rejects: missing file"; else fail "missing file (rc=$RC)"; fi

# ---------------------------------------------------------------- build
# build_copy <name> [python]: copies the fixture (optionally mutated) into $WORK/<name>/verify.json
build_copy() {
  mkdir -p "$WORK/$1"
  if [ -n "${2:-}" ]; then mutate "$1" "$2"; mv "$WORK/$1.json" "$WORK/$1/verify.json"; else cp "$FIXTURE" "$WORK/$1/verify.json"; fi
}
build() { OUT="$(python3 "$TOOL" build "$1" 2>&1)"; RC=$?; }

build_copy b1; build "$WORK/b1/verify.json"
if [ "$RC" = 0 ] && [ -s "$WORK/b1/shaping.html" ]; then pass "build writes shaping.html beside the source"; else fail "build (rc=$RC out=$OUT)"; fi
cp "$WORK/b1/shaping.html" "$WORK/first.html"; build "$WORK/b1/verify.json"
if cmp -s "$WORK/first.html" "$WORK/b1/shaping.html"; then pass "building twice is byte-identical"; else fail "build is not deterministic"; fi

# Hostile text: a closing script tag in a requirement sentence.
build_copy b2 's["requirements"][0]["sentence"] = "Try </script><script>alert(1)</script> and <!-- x & y"'
build "$WORK/b2/verify.json"
if [ "$RC" = 0 ] && python3 - "$WORK/b1/shaping.html" "$WORK/b2/shaping.html" <<'PYEOF'
import re, sys
def counts(p):
    t = open(p, encoding="utf-8").read()
    return len(re.findall(r"<script", t, re.I)), len(re.findall(r"</script", t, re.I))
a, b = counts(sys.argv[1]), counts(sys.argv[2])
sys.exit(0 if a == b and a[0] == a[1] and a[0] >= 2 else 1)
PYEOF
then pass "a </script in a sentence builds with one closing tag per script block"; else fail "script-end safety (rc=$RC out=$OUT)"; fi

# Both pages: map.html is written beside shaping.html, identical on every build.
if [ -s "$WORK/b1/map.html" ]; then pass "build writes map.html beside the source"; else fail "map.html missing"; fi
cp "$WORK/b1/map.html" "$WORK/first-map.html"; build "$WORK/b1/verify.json"
if cmp -s "$WORK/first-map.html" "$WORK/b1/map.html"; then pass "building twice is byte-identical for map.html too"; else fail "map.html is not deterministic"; fi
if python3 - "$WORK/b2/map.html" <<'PYEOF'
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
a, b = len(re.findall(r"<script", t, re.I)), len(re.findall(r"</script", t, re.I))
sys.exit(0 if a == b and a >= 2 else 1)
PYEOF
then pass "a </script in a sentence builds map.html with one closing tag per script block"; else fail "map.html script-end safety"; fi

for PAGE in shaping.html map.html; do
  H="$WORK/b1/$PAGE"
  # Page metadata comment (the format wb-store's page reader reads).
  if python3 - "$H" <<'PYEOF'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
start = [i for i, l in enumerate(lines) if l.strip() == "---"]
ok = bool(start) and start[0] < 5 and len(start) >= 2
block = lines[start[0] + 1:start[1]] if ok else []
ok = ok and "tags: [verify-plan]" in block
ok = ok and any(l.startswith("retire_when: task:example--book-holds done") for l in block)
sys.exit(0 if ok else 1)
PYEOF
  then pass "$PAGE: metadata block opens within the first five lines with tags and retire_when"; else fail "$PAGE: page metadata block"; fi
  # Colour blocks and no vertical-scroll containers.
  if grep -q 'prefers-color-scheme: *dark' "$H" && grep -q ':root:not(\[data-theme="light"\])' "$H" && grep -q ':root\[data-theme="dark"\]' "$H"; then pass "$PAGE: light and dark colour blocks are present"; else fail "$PAGE: colour blocks"; fi
  if grep -Eiq 'overflow(-y)? *: *(auto|scroll)|max-height' "$H"; then fail "$PAGE: has a vertical-scroll container rule"; else pass "$PAGE: no vertical-scroll container rules"; fi
  if grep -q '<title>[^<]*Book holds' "$H"; then pass "$PAGE: browser title uses the document title"; else fail "$PAGE: browser title"; fi
done
build_copy b3 's["page"]["url"] = "https://example.test/p"'; build "$WORK/b3/verify.json"
if grep -q '^url: https://example.test/p$' "$WORK/b3/shaping.html" && grep -q '^url: https://example.test/p$' "$WORK/b3/map.html"; then pass "page url is emitted when present"; else fail "page url line"; fi
build_copy b5 's.pop("title")'; build "$WORK/b5/verify.json"
if grep -q '<title>[^<]*example--book-holds' "$WORK/b5/map.html"; then pass "browser title falls back to the task name"; else fail "title fallback"; fi

# An invalid document is refused and nothing is written.
build_copy b4 's["tests"][0]["requirements"].append("R99")'; build "$WORK/b4/verify.json"
if [ "$RC" != 0 ] && [[ "$OUT" == *R99* ]] && [ ! -e "$WORK/b4/shaping.html" ] && [ ! -e "$WORK/b4/map.html" ]; then pass "build refuses an invalid document"; else fail "build invalid (rc=$RC out=$OUT)"; fi

# ---------------------------------------------------------------- record-run
STATE="$SKILL_DIR/fixtures/example-run-state"
record() { OUT="$(python3 "$TOOL" record-run "$1" "$2" 2>&1)"; RC=$?; }
sum_of() { sha256sum "$1" | cut -d' ' -f1; }
# run_field <verify.json> <python expr on d>: prints the value
run_field() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1" "$2"; }

build_copy r1; record "$WORK/r1/verify.json" "$STATE"
if [ "$RC" = 0 ] \
  && [ "$(run_field "$WORK/r1/verify.json" '[d["run"]["steps"][k]["outcome"] for k in ("S1","S2","S3","S4")]')" = "['passed', 'failed', 'skipped', 'passed']" ] \
  && [ "$(run_field "$WORK/r1/verify.json" 'd["run"]["steps"]["S3"]["skip_reason"]')" = "No access to the shared test mail account today." ] \
  && [ "$(run_field "$WORK/r1/verify.json" 'd["run"]["revision"]')" = 1 ] \
  && [ "$(run_field "$WORK/r1/verify.json" 'd["run"]["steps"]["S1"]["time"]')" = "2026-11-16T10:02:00.000Z" ]; then
  pass "record-run writes each step's outcome, skip reason and time (plain and wrapped documents)"; else fail "record-run outcomes (rc=$RC out=$OUT)"; fi
if python3 - "$WORK/r1/verify.json" "$STATE/steps/S4.json" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8")); s = json.load(open(sys.argv[2], encoding="utf-8"))
sys.exit(0 if d["run"]["steps"]["S4"]["output"] == s["output"] and "</script>" in s["output"] else 1)
PYEOF
then pass "record-run keeps pasted text byte for byte"; else fail "pasted text changed"; fi

# The Submit record is cross-checked: silent when it agrees, a warning (not a failure) when it does not.
if [[ "$OUT" != *warning* ]]; then pass "record-run: no warning when the Submit record matches"; else fail "unexpected warning (out=$OUT)"; fi
# warn_case <name> <python on sub, the Submit record, or None to delete it> <substring>
warn_case() {
  local name="$1" py="$2" sub="$3"
  cp -r "$STATE" "$WORK/w-$name"; build_copy "w-$name"
  python3 - "$WORK/w-$name/meta/submitted.json" "$py" <<'PYEOF'
import json, os, sys
sub = json.load(open(sys.argv[1]))
exec(sys.argv[2])
if sub is None: os.remove(sys.argv[1])
else: json.dump(sub, open(sys.argv[1], "w"))
PYEOF
  record "$WORK/w-$name/verify.json" "$WORK/w-$name"
  if [ "$RC" = 0 ] && [[ "$OUT" == *"verify-plan.py: warning:"*"$sub"* ]] && [ "$(run_field "$WORK/w-$name/verify.json" 'd["run"]["steps"]["S1"]["outcome"]')" = passed ]; then
    pass "record-run warns and still records: $name"; else fail "record-run warning $name (rc=$RC out=$OUT)"; fi
}
warn_case missing-record 'sub = None' "missing"
warn_case wrong-rev 'sub["rev"] = "2"' "revision 2"
warn_case wrong-counts 'sub["counts"]["passed"] = 3' "passed 3 vs 2"

# Absent step id: refused, source untouched.
cp -r "$STATE" "$WORK/bad-state"; echo '{"outcome":"passed","rev":"1","updatedAt":"2026-11-16T11:00:00.000Z"}' > "$WORK/bad-state/steps/S99.json"
build_copy r2; BEFORE="$(sum_of "$WORK/r2/verify.json")"; record "$WORK/r2/verify.json" "$WORK/bad-state"
if [ "$RC" != 0 ] && [[ "$OUT" == *S99* ]] && [ "$BEFORE" = "$(sum_of "$WORK/r2/verify.json")" ]; then pass "record-run refuses a step id absent from the source and leaves it unchanged"; else fail "unknown step (rc=$RC out=$OUT)"; fi

# Old-revision document for a step since removed: ignored and counted, not refused.
cp -r "$STATE" "$WORK/gone-state"; echo '{"outcome":"passed","rev":"0","updatedAt":"2026-11-16T11:00:00.000Z"}' > "$WORK/gone-state/steps/S99.json"
build_copy r2b; record "$WORK/r2b/verify.json" "$WORK/gone-state"
if [ "$RC" = 0 ] && [[ "$OUT" == *"ignored 1 "* ]]; then pass "record-run ignores an old-revision document for a removed step"; else fail "old-revision removed step (rc=$RC out=$OUT)"; fi

# A stale run in the source does not block recording a fresh one.
build_copy r2c 's["walkthrough"]["revision"] = 2; s["run"] = {"revision": 1, "steps": {}}'
cp -r "$STATE" "$WORK/rev2-state"
for f in "$WORK"/rev2-state/steps/*.json; do python3 - "$f" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1])); t = d.get("data", d); t["rev"] = "2"; json.dump(d, open(sys.argv[1], "w"))
PYEOF
done
record "$WORK/r2c/verify.json" "$WORK/rev2-state"
if [ "$RC" = 0 ] && [ "$(run_field "$WORK/r2c/verify.json" 'd["run"]["revision"]')" = 2 ]; then pass "record-run replaces a stale run section"; else fail "stale run replaced (rc=$RC out=$OUT)"; fi

# A write that fails leaves the source untouched and no temp file behind.
build_copy r6; BEFORE="$(sum_of "$WORK/r6/verify.json")"; chmod 555 "$WORK/r6"
record "$WORK/r6/verify.json" "$STATE"; chmod 755 "$WORK/r6"
if [ "$RC" != 0 ] && [[ "$OUT" == *"cannot write"* ]] && [[ "$OUT" != *Traceback* ]] \
  && [ "$BEFORE" = "$(sum_of "$WORK/r6/verify.json")" ] && ! ls "$WORK/r6"/*.tmp >/dev/null 2>&1; then
  pass "record-run: a failed write leaves the source unchanged and no .tmp file"; else fail "failed write (rc=$RC out=$OUT)"; fi

# The temp file is written, then the rename fails: the temp file is removed and the source is untouched.
build_copy r7; BEFORE="$(sum_of "$WORK/r7/verify.json")"
OUT="$(python3 -c '
import os, runpy, sys
def refuse(*a, **k): raise OSError(13, "rename refused")
os.replace = refuse
sys.argv = [sys.argv[1], "record-run", sys.argv[2], sys.argv[3]]
runpy.run_path(sys.argv[0], run_name="__main__")
' "$TOOL" "$WORK/r7/verify.json" "$STATE" 2>&1)"; RC=$?
if [ "$RC" != 0 ] && [[ "$OUT" == *"cannot write"* ]] && [[ "$OUT" != *Traceback* ]] \
  && [ "$BEFORE" = "$(sum_of "$WORK/r7/verify.json")" ] && ! ls "$WORK/r7"/*.tmp >/dev/null 2>&1; then
  pass "record-run: a failed rename removes the temp file and leaves the source unchanged"; else fail "failed rename (rc=$RC out=$OUT)"; fi

# Idempotent.
cp "$WORK/r1/verify.json" "$WORK/r1-first.json"; record "$WORK/r1/verify.json" "$STATE"
if [ "$RC" = 0 ] && cmp -s "$WORK/r1-first.json" "$WORK/r1/verify.json"; then pass "a second record-run with the same state leaves the source byte-identical"; else fail "not idempotent (rc=$RC)"; fi

# Seven-step copy: five recorded first, then all seven.
SEVEN='base = s["walkthrough"]["steps"]
for n in (5, 6, 7):
    x = copy.deepcopy(base[0]); x["id"] = "S%d" % n; x["title"] = "Extra step %d" % n
    base.append(x)
s["walkthrough"]["steps"] = base[:7]'
build_copy r3 "$SEVEN"
mkdir -p "$WORK/st7/steps"
python3 - "$WORK/st7/steps" <<'PYEOF'
import json, sys
for n in range(1, 6):
    json.dump({"outcome": "passed", "skip_reason": "", "output": "out %d" % n, "note": "", "rev": "1", "updatedAt": "2026-11-16T10:0%d:00.000Z" % n},
              open("%s/S%d.json" % (sys.argv[1], n), "w"))
PYEOF
record "$WORK/r3/verify.json" "$WORK/st7"; RC1=$RC
cp "$WORK/r3/verify.json" "$WORK/r3-five.json"
for n in 6 7; do echo '{"outcome":"passed","rev":"1","updatedAt":"2026-11-16T10:30:00.000Z"}' > "$WORK/st7/steps/S$n.json"; done
record "$WORK/r3/verify.json" "$WORK/st7"
if [ "$RC1" = 0 ] && [ "$RC" = 0 ] \
  && [ "$(run_field "$WORK/r3-five.json" 'sorted(d["run"]["steps"])')" = "['S1', 'S2', 'S3', 'S4', 'S5']" ] \
  && [ "$(run_field "$WORK/r3/verify.json" 'sorted(d["run"]["steps"])')" = "['S1', 'S2', 'S3', 'S4', 'S5', 'S6', 'S7']" ] \
  && [ "$(run_field "$WORK/r3/verify.json" '[d["run"]["steps"]["S%d" % n]["output"] for n in range(1, 6)]')" = "['out 1', 'out 2', 'out 3', 'out 4', 'out 5']" ] \
  && [ "$(run_field "$WORK/r3/verify.json" 'd["run"]["steps"]["S7"]["outcome"]')" = passed ]; then
  pass "a second record-run replaces the section: the five earlier outcomes kept, two added"; else fail "replace section (rc1=$RC1 rc=$RC out=$OUT)"; fi

# Older revision ignored and counted.
cp -r "$STATE" "$WORK/old-state"; python3 - "$WORK/old-state/steps/S2.json" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1])); d["rev"] = "0"; json.dump(d, open(sys.argv[1], "w"))
PYEOF
build_copy r4; record "$WORK/r4/verify.json" "$WORK/old-state"
if [ "$RC" = 0 ] && [[ "$OUT" == *"ignored 1 "* ]] \
  && [ "$(run_field "$WORK/r4/verify.json" 'sorted(d["run"]["steps"])')" = "['S1', 'S3', 'S4']" ]; then
  pass "record-run ignores a document from an older walkthrough revision and reports the count"; else fail "older revision (rc=$RC out=$OUT)"; fi

# Output with HTML and a closing script tag builds with one closing tag per script block.
build "$WORK/r1/verify.json"
if [ "$RC" = 0 ] && python3 - "$WORK/r1/map.html" <<'PYEOF'
import re, sys
t = open(sys.argv[1], encoding="utf-8").read()
a, b = len(re.findall(r"<script", t, re.I)), len(re.findall(r"</script", t, re.I))
sys.exit(0 if a == b and a >= 2 and "alert(1)</script>" not in t else 1)
PYEOF
then pass "a source with pasted HTML and a closing script tag builds with one closing tag per script block"; else fail "pasted script tag build (rc=$RC out=$OUT)"; fi

# An invalid result is not written (state names a bad outcome).
cp -r "$STATE" "$WORK/meh-state"; echo '{"outcome":"meh","rev":"1","updatedAt":"x"}' > "$WORK/meh-state/steps/S1.json"
build_copy r5; BEFORE="$(sum_of "$WORK/r5/verify.json")"; record "$WORK/r5/verify.json" "$WORK/meh-state"
if [ "$RC" != 0 ] && [[ "$OUT" == *meh* ]] && [ "$BEFORE" = "$(sum_of "$WORK/r5/verify.json")" ]; then pass "record-run refuses a bad outcome and leaves the source unchanged"; else fail "bad outcome (rc=$RC out=$OUT)"; fi

# render: the plan's Verification section, between markers, from verify.json.
render() { OUT="$(python3 "$TOOL" render "$1" "$2" 2>&1)"; RC=$?; }
check_plan() { OUT="$(python3 "$TOOL" check "$1" --plan "$2" 2>&1)"; RC=$?; }
BEGIN_M='<!-- verify-plan:begin -->'; END_M='<!-- verify-plan:end -->'
# outside <plan>: everything but the text from the begin marker to the end marker
outside() { python3 - "$1" <<'PYEOF'
import re, sys
t = open(sys.argv[1], encoding="utf-8", newline="").read()
print(re.sub(r"<!-- verify-plan:begin -->.*?<!-- verify-plan:end -->", "", t, flags=re.S), end="")
PYEOF
}
mkdir -p "$WORK/rn"; cp "$FIXTURE" "$WORK/rn/verify.json"
printf '# Plan\n\nIntro text.\n\n## Units\n\nU1 stuff.\n\n## Definition of Done\n\n- done\n' > "$WORK/rn/plan.md"
cp "$WORK/rn/plan.md" "$WORK/rn/plan.orig"
render "$WORK/rn/verify.json" "$WORK/rn/plan.md"
PLAN="$WORK/rn/plan.md"
if [ "$RC" = 0 ] \
  && [ "$(grep -cF "$BEGIN_M" "$PLAN")" = 1 ] && [ "$(grep -cF "$END_M" "$PLAN")" = 1 ] \
  && [ "$(grep -nF "$END_M" "$PLAN" | cut -d: -f1)" -lt "$(grep -n '^## Definition of Done' "$PLAN" | cut -d: -f1)" ] \
  && grep -qF 'A new hold goes to the back of the queue' "$PLAN" && grep -qF 'Start the app with sample data' "$PLAN" \
  && [ "$(outside "$PLAN" | tr -d '\n')" = "$(tr -d '\n' < "$WORK/rn/plan.orig")" ]; then
  pass "render inserts the section once, before Definition of Done, leaving the rest as it was"; else fail "render insert (rc=$RC out=$OUT)"; fi

# Tests and steps show the requirements they cite.
if grep -E 'A new hold goes to the back of the queue' "$PLAN" | grep -q 'R1' \
  && grep -E 'Start the app with sample data' "$PLAN" | grep -q 'R1'; then
  pass "render shows the requirement ids each test and step cites"; else fail "render cites R-ids"; fi

# Rendering again with nothing changed leaves the plan byte-identical.
BEFORE="$(sum_of "$PLAN")"; render "$WORK/rn/verify.json" "$PLAN"
if [ "$RC" = 0 ] && [ "$BEFORE" = "$(sum_of "$PLAN")" ]; then pass "render twice leaves the plan byte-identical"; else fail "render idempotent (rc=$RC)"; fi

# check --plan passes when the section matches.
check_plan "$WORK/rn/verify.json" "$PLAN"
if [ "$RC" = 0 ] && [ -z "$OUT" ]; then pass "check --plan is silent when the section matches"; else fail "check --plan match (rc=$RC out=$OUT)"; fi

# A new test changes only the text between the markers; check --plan flags the stale section first.
python3 - "$WORK/rn/verify.json" <<'PYEOF'
import json, sys
d = json.load(open(sys.argv[1]))
t = dict(d["tests"][0]); t["id"] = "T99"; t["name"] = "Brand new agreed test"; t["requirements"] = ["R2"]
d["tests"].append(t); json.dump(d, open(sys.argv[1], "w"))
PYEOF
check_plan "$WORK/rn/verify.json" "$PLAN"; STALE_RC=$RC; STALE_OUT="$OUT"
cp "$PLAN" "$WORK/rn/plan.before"; render "$WORK/rn/verify.json" "$PLAN"
if [ "$STALE_RC" != 0 ] && [[ "$STALE_OUT" == *"differs"* ]] && [ "$RC" = 0 ] \
  && grep -qF 'Brand new agreed test' "$PLAN" && ! grep -qF 'Brand new agreed test' "$WORK/rn/plan.before" \
  && [ "$(outside "$PLAN")" = "$(outside "$WORK/rn/plan.before")" ] \
  && [ "$(grep -cF "$BEGIN_M" "$PLAN")" = 1 ]; then
  pass "re-render after adding a test changes only the text between the markers"; else fail "re-render (rc=$RC stale=$STALE_RC out=$STALE_OUT)"; fi

# check --plan flags a hand-edited section.
sed -i 's/Start the app with sample data/Start the app (hand edited)/' "$PLAN"
check_plan "$WORK/rn/verify.json" "$PLAN"
if [ "$RC" != 0 ] && [[ "$OUT" == *"differs"* ]]; then pass "check --plan flags a hand-edited section"; else fail "check --plan hand edit (rc=$RC out=$OUT)"; fi

# check --plan flags a plan with no section at all.
check_plan "$WORK/rn/verify.json" "$WORK/rn/plan.orig"
if [ "$RC" != 0 ] && [[ "$OUT" == *"no verification section"* ]]; then pass "check --plan flags a plan with no markers"; else fail "check --plan no markers (rc=$RC out=$OUT)"; fi

# No Definition of Done: the section goes at the end, the rest untouched.
printf '# Plan\n\nJust text, no done heading.\n' > "$WORK/rn/nodod.md"; cp "$WORK/rn/nodod.md" "$WORK/rn/nodod.orig"
render "$FIXTURE" "$WORK/rn/nodod.md"
if [ "$RC" = 0 ] && [ "$(tail -n 1 "$WORK/rn/nodod.md")" = "$END_M" ] \
  && [ "$(grep -cF "$BEGIN_M" "$WORK/rn/nodod.md")" = 1 ] \
  && [ "$(outside "$WORK/rn/nodod.md" | tr -d '\n')" = "$(tr -d '\n' < "$WORK/rn/nodod.orig")" ]; then
  pass "render appends the section at the end when there is no Definition of Done"; else fail "render append (rc=$RC out=$OUT)"; fi

# An invalid verify.json is not rendered, and the plan is untouched.
mutate badrender 's["tests"][0]["requirements"].append("R99")'
BEFORE="$(sum_of "$WORK/rn/nodod.orig")"; render "$WORK/badrender.json" "$WORK/rn/nodod.orig"
if [ "$RC" != 0 ] && [[ "$OUT" == *R99* ]] && [ "$BEFORE" = "$(sum_of "$WORK/rn/nodod.orig")" ]; then pass "render refuses an invalid document and leaves the plan alone"; else fail "render invalid (rc=$RC out=$OUT)"; fi

# ---- step recorder: step-start / step-finish / step-handover against a Lane task's live page ----
# The page is the task's execution summary; the gate is `wb summary-check`.
REPO_ROOT="$(cd "$SKILL_DIR/../../../.." && pwd)"
SUMMARY_TOOL="$REPO_ROOT/claude/.claude/skills/track/scripts/execution-summary.py"
WB_SH="$REPO_ROOT/scripts/.config/scripts/tmux/wb.sh"
SW="$WORK/sw"; STEM="demo--steps"
export TASKS_DIR="$SW/tasks" WB_TRACKS_DIR="$SW/tracks"
mkdir -p "$TASKS_DIR/dossiers/$STEM/verify" "$WB_TRACKS_DIR" "$SW/home" "$SW/state" "$SW/code"
printf '# lane\n\n## Settings\n\ncap: none\n\n## Stages\n\n- intake | auto | /track\n- jet-review | stop\n\n## Permissions\n\n- x\n\n## Stop conditions\n\n- x\n\n## Turn endings\n\n- x\n\n## Stage notes\n\n### intake\n\nx\n' >"$WB_TRACKS_DIR/lane.md"
printf -- '---\nstatus: doing\nrepo: proj\nbranch: x\nworktree: .worktrees/x\ntags: []\ncreated: 2026-12-01\nclosed:\ntrack: lane\nstage: jet-review\n---\n# Title\n\n## Plan\n\nplan\n\n## Built\n\n' >"$TASKS_DIR/$STEM.md"
VJ="$TASKS_DIR/dossiers/$STEM/verify/verify.json"
cp "$FIXTURE" "$VJ"
PAGE="$TASKS_DIR/dossiers/$STEM/execution-summary.html"
# wbx <args>: wb.sh in the fixture's world; page(): rebuild the execution summary.
wbx() { HOME="$SW/home" XDG_STATE_HOME="$SW/state" CODE_DIR="$SW/code" bash "$WB_SH" "$@" 2>&1; }
page() { HOME="$SW/home" XDG_STATE_HOME="$SW/state" CODE_DIR="$SW/code" python3 "$SUMMARY_TOOL" "$TASKS_DIR/$STEM.md" >/dev/null 2>&1; }
publish() { wbx summary-published "$STEM" "https://example.invalid/p" "slug" >/dev/null; }
runs() { OUT="$(env HOME="$SW/home" XDG_STATE_HOME="$SW/state" CODE_DIR="$SW/code" python3 "$TOOL" "$@" 2>&1)"; RC=$?; }
step_json() { python3 -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["run"]["steps"].get(sys.argv[2]) or {}, sort_keys=True))' "$VJ" "$1"; }

publish
runs step-start "$VJ" S1
if [ "$RC" = 0 ] && [ "$(step_json S1 | python3 -c 'import json,sys;print(json.load(sys.stdin)["outcome"])')" = running ] \
  && check "$VJ" && [ "$RC" = 0 ] && [ -z "$OUT" ]; then pass "step-start marks S1 running and the document still checks"; else fail "step-start (rc=$RC out=$OUT)"; fi
page
if grep -q 'class="chip warn"><b>!</b>running' "$PAGE" && grep -q '1 running' "$PAGE"; then pass "the rebuilt page shows S1 running"; else fail "page shows running"; fi

printf 'ok 12 tests\nall green\n' >"$WORK/s1.out"
runs step-finish "$VJ" S1 --outcome passed --output-file "$WORK/s1.out"
if [ "$RC" = 0 ] && [ "$(step_json S1)" = "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))["run"]["steps"]["S1"]; d["outcome"]="passed"; d["output"]="ok 12 tests\nall green\n"; d["by"]="agent"; print(json.dumps(d, sort_keys=True))' "$VJ")" ] \
  && [ "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))["run"]; print(d["revision"], d["steps"]["S1"]["outcome"], d["steps"]["S1"]["by"])' "$VJ")" = "1 passed agent" ]; then
  pass "step-finish records the pass, its output and that the agent ran it"; else fail "step-finish (rc=$RC out=$OUT)"; fi
page
if grep -q 'ok 12 tests' "$PAGE" && grep -q '<b>1/4</b><span>walkthrough steps passed' "$PAGE"; then pass "the rebuilt page shows S1's output and the pass"; else fail "page shows output"; fi

BEFORE="$(sum_of "$VJ")"
runs step-start "$VJ" S2
if [ "$RC" != 0 ] && [[ "$OUT" == *"changed since the last recorded publish"* ]] && [ "$BEFORE" = "$(sum_of "$VJ")" ]; then
  pass "step-start S2 before republishing is refused with the gate's reason, and writes nothing"; else fail "gate refusal (rc=$RC out=$OUT)"; fi
publish
runs step-start "$VJ" S2
if [ "$RC" = 0 ] && [[ "$(step_json S2)" == *'"outcome": "running"'* || "$(step_json S2)" == *'"outcome":"running"'* ]]; then pass "step-start S2 goes through once the page is republished"; else fail "S2 after republish (rc=$RC out=$OUT)"; fi
runs step-finish "$VJ" S2 --outcome failed --output-file "$WORK/s1.out"
[ "$RC" = 0 ] && [[ "$(step_json S2)" == *failed* ]] && pass "step-finish records a failure" || fail "step-finish failed (rc=$RC out=$OUT)"
publish

# S3 is cloud-read: never started, only handed over, with a command card and no output.
runs step-start "$VJ" S3
if [ "$RC" != 0 ] && [[ "$OUT" == *step-handover* ]] && [ "$(step_json S3)" = "{}" ]; then pass "step-start refuses a cloud step and points to step-handover"; else fail "start cloud (rc=$RC out=$OUT)"; fi
runs step-handover "$VJ" S3
CARD="$OUT"
if [ "$RC" = 0 ] && [[ "$CARD" == *"mailtool log --recipi"* ]] && [[ "$CARD" == *"read-only"* ]] \
  && [ "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1]))["run"]["steps"]["S3"]; print(d["outcome"], d["by"], repr(d["output"]))' "$VJ")" = "handed-over jet ''" ]; then
  pass "step-handover prints the command card and records handed-over, by jet, with no output"; else fail "handover (rc=$RC out=$CARD)"; fi
check "$VJ"; [ "$RC" = 0 ] && [ -z "$OUT" ] && pass "a document with running and handed-over steps checks" || fail "check after handover ($OUT)"
page
if grep -q 'handed over' "$PAGE" && ! grep -q 'Could not read' "$PAGE"; then pass "the page shows S3 as handed over, not as unreadable"; else fail "page handed over"; fi

exit "$FAIL"
