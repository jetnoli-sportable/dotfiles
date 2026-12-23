#!/usr/bin/env bash
# execution-summary.test.sh — runs execution-summary.py against the summary-task fixture
# (copied to a temp dir; nothing is written into the repo) and checks each scenario.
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

fresh() {
  local stem="${2:-summary-task}"
  cp -R "$SKILL_DIR/fixtures/$stem" "$WORK/$1"
  TASK="$WORK/$1/$stem.md"
  DOSSIER="$WORK/$1/dossiers/$stem"
  PAGE="$DOSSIER/execution-summary.html"
  STATE="$WORK/$1/state"
  CODE="$WORK/$1/code"
}

run() {
  CODE_DIR="$CODE" XDG_STATE_HOME="$STATE" python3 "$TOOL" "$TASK" >/dev/null 2>"${1:-/dev/null}"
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

count() { grep -oF -- "$1" "$PAGE" 2>/dev/null | wc -l | tr -d ' '; }

fresh main
run
[ "$RC" = 0 ] && pass "fixture exits 0" || fail "fixture exits 0 (rc=$RC)"
has "units with commits" "U1" "1a2b3c4" "U2" "2b3c4d5" "U3" "3c4d5e6" "Track-aware restart classing"
has "defaults with titles" "Where the run marker lives" "Whether a finding is fixed now" "KTD3 of the plan"
has "findings of each kind" "Arm path ignores a missing definition" "5d6e7f8" "Stage note names the wrong file" "6e7f809" "Brake counts a typed arm twice"
has "PR state and description" "draft" "open" "Adds the track definitions."
has "description is escaped into a Markdown slot" 'data-md>Adds the track definitions.' "Second paragraph with &lt;b&gt;markup&lt;/b&gt; &amp; an ampersand."
lacks "no raw markup from a description" "<b>markup</b>"
has "Markdown libraries and fallback" "marked/12.0.2/marked.min.js" "dompurify/3.1.6/purify.min.js" "whiteSpace='pre-wrap'"
before "PRs follow the last merge-order block (201 before 202)" 'id="pr-dotfiles-201"' 'id="pr-dotfiles-202"'
before "second-repo PR follows (202 before 31)" 'id="pr-dotfiles-202"' 'id="pr-widgets-31"'
has "CDN scripts are deferred" '<script defer src="https://cdnjs.cloudflare.com/ajax/libs/marked/12.0.2/marked.min.js">' '<script defer src="https://cdnjs.cloudflare.com/ajax/libs/mermaid/10.9.1/mermaid.min.js">'
lacks "no blocking CDN script" '<script src="https://cdnjs'
has "rendering waits for the deferred scripts" "document.addEventListener('DOMContentLoaded',()=>{"
has "https url is a link" '<a href="https://github.com/example/dotfiles/pull/201">open on GitHub</a>'
has "section ids" 'id="order"' 'id="prs"' 'id="verify"' 'id="findings"' 'id="followups"' 'id="built"' 'id="defaults"'
before "section order: order, prs" 'id="order"' 'id="prs"'
before "section order: prs, verify" 'id="prs"' 'id="verify"'
before "section order: verify, findings" 'id="verify"' 'id="findings"'
before "section order: findings, follow-ups" 'id="findings"' 'id="followups"'
before "section order: follow-ups, built" 'id="followups"' 'id="built"'
before "section order: built, defaults" 'id="built"' 'id="defaults"'
lacks "clean fixture has no Could not read section" "Could not read"
lacks "non-default decision is left out" "Not a default"
has "page title names the task" "<title>Execution summary: Summary fixture task</title>"
has "stage chip" '<span class="stage">summary</span>'

has "glance headline and needs" "Three draft PRs add **tracks**" 'id="needs"' "<b>Review</b>" "<b>Decide</b>" 'href="#needs"'
has "glance short titles" "Track reader" "Stage fields"
has "glance check chips" 'class="chip ok"' 'class="chip warn"' 'class="chip bad"' "tip test exit 0"
has "glance gate on the merge strip" "Merge first; nothing depends on it."
has "non-ok check notes on the card" "S2 left for Jet"

has "two repos in the legend with their bases" "dotfiles" "into development" "widgets" "into main"
has "repos get distinct colours" 'class="step r0"' 'class="step r1"'
has "PRs counted across repos" "PRs across 2 repos"

has "merge-order steps open their card" "querySelectorAll('aside a, a.step')"
has "diagram section" 'id="how"' "How a stage hands off" "Each stage **arms** the next." '<pre class="mermaid">flowchart TB' "mermaid/10.9.1/mermaid.min.js" "if(window.mermaid)" "securityLevel:'strict'"
has "mermaid source is escaped" 'a1[plan] --&gt; a2[units]'
has "client-side Markdown goes through DOMPurify" "const ok=window.marked&&window.DOMPurify" "el.innerHTML=DOMPurify.sanitize(out)"
before "diagrams follow the merge order" 'id="order"' 'id="how"'
has "svg diagram is inlined" "Stages of a lane" '<div class="svg"><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1000 300"' 'class="box new"' 'marker-end="url(#lane-ah)"'
lacks "inlined svg has no namespace prefix" "ns0:"
before "diagrams keep their order" "Stages of a lane" "How a stage hands off"
has "diagram key" 'class="key"' "new in this change" "removed" "unchanged"
lacks "diagram CSS does not restyle Mermaid svg" ".dg svg"
lacks "diagram CSS does not restyle Mermaid text" ".dg text"
python3 "$SCRIPT_DIR/diagram.py" --example "$WORK/example.svg"
cmp -s "$WORK/example.svg" "$FIXTURE/dossiers/summary-task/summary/diagrams/lane-handoff.svg" && pass "fixture svg matches diagram.py --example" || fail "fixture svg matches diagram.py --example"

has "diff card" 'id="diffs"' "Track reader script" "#201" "+2" "−2" "The new reader, whole." '<span class="h">@@ -1,4 +1,4 @@</span>' '<span class="a">+echo new</span>' '<span class="d">-echo old</span>'
lacks "diff drops git headers" "diff --git"
lacks "diff drops index line" "index 1111111"
has "deleted line starting with -- stays in the diff" '<span class="d">--- a comment line that starts with two dashes</span>'
has "diff spans joined without newlines" '</span><span class="a">+echo new</span><span class="a">+echo stage</span>'
before "diffs follow the PRs" 'id="prs"' 'id="diffs"'

has "verification steps" "S1" "Run the track reader tests" "S2" "Open the page and read it"
has "checks tile counts a pending step apart" "<b>1/2</b><span>walkthrough steps passed</span><small>1 not run yet</small>"
lacks "checks tile: nothing failed" "failed</small>"
lacks "current run has no stale line" "walkthrough is now at"
has "agent ran S1" '<b>S1</b><span>Run the track reader tests</span><span class="who">agent</span>'
has "Jet runs S2" '<b>S2</b><span>Open the page and read it</span><span class="who">Jet</span>'
has "passed step gets an ok chip" '<b>S1</b><span>Run the track reader tests</span><span class="who">agent</span><span class="chip ok"><b>✓</b>passed</span>'
has "pending step gets a todo chip" '<b>S2</b><span>Open the page and read it</span><span class="who">Jet</span><span class="chip todo"><b>○</b>not run</span>'

has "parked follow-up shows its task" "Parked to their own task" "dotfiles--wb-brake-window"
has "notes carried on the task" "Notes carried on this task" "Docs mention the old flag"
[ "$(count "Summary page wants a short headline")" = 1 ] && pass "truncated note title shows once" || fail "truncated note title shows once ($(count "Summary page wants a short headline"))"
has "note takes the full first line as its title" "Summary page wants a short headline for each lane run, so the review opens on the point."
has "note body keeps the rest" "keep it to **one line**"

has "timeline rows with times from the log" 'id="timeline"' \
  '<tr><td><time title="2026-12-01T09:00:00+0200">2026-12-01 09:00</time></td><td><b>intake</b></td><td class="who">start</td><td class="who">lane</td><td><code>1111aaaa</code></td></tr>' \
  '<tr><td><time title="2026-12-02T11:05:00+0200">2026-12-02 11:05</time></td><td><b>plan</b></td><td class="who">from design</td><td class="who">lane</td><td></td></tr>'
before "timeline keeps log order (intake, design)" '<b>intake</b></td>' '<b>design</b></td>'
before "timeline keeps log order (design, plan)" '<b>design</b></td>' '<b>plan</b></td>'
before "timeline keeps log order (build, summary)" '<b>build</b></td>' '<b>summary</b></td>'
has "current stage from the log's last line" 'id="where"' '<p>Stage <b>summary</b> on track <b>lane</b>, since <time title="2026-12-03T15:10:02+0200">2026-12-03 15:10</time>.</p>'
has "waiting on, with no restart row or marker" 'id="waiting"' "Nothing recorded: no open /decide surface and no restart request"
has "ID table header" 'id="ids"' '<th>Requirement</th><th>Planned</th><th>Built</th><th>Tested</th><th>Reviewed</th>'
has "R2 planned and tested, not built" '<tr><td><b>R2</b></td><td><span class="chip ok"><b>✓</b>DD1</span></td><td><span class="chip todo"><b>○</b>not built</span></td><td><span class="chip ok"><b>✓</b>S2</span></td>'
has "R1 built by its unit" '<tr><td><b>R1</b></td><td><span class="chip ok"><b>✓</b>DD1</span></td><td><span class="chip ok"><b>✓</b>U4</span></td>'
has "R3 accepted gap" '<span class="chip warn" title="No slow dossier to time against; checked by eye."><b>!</b>accepted gap</span>'
has "reviewed counts the findings citing it" '<span class="chip ok" title="7f8091a, dotfiles--stage-log-rotation, 8091a2b"><b>✓</b>3 findings</span>'
has "broken links listed under the table" "built unit U1 cites no requirement"
has "v2 Built line: R-IDs in their own column" "<td>U4</td><td><code>4d5e6f7</code></td><td>Summary reads the stage log</td><td>R1</td>"
lacks "v2 Built line: R-IDs are not in the title" "Summary reads the stage log | R1"
has "hardened finding under its outcome" '<h3>Hardened</h3><div class="list"><div class="row"><span class="chip ok"><b>✓</b>hardened</span><span class="md" data-md data-inline>Stage log accepts a blank session id</span><span class="ref"><code>7f8091a</code> · R1</span></div>'
has "known-gap finding under its outcome" '<h3>Known gaps</h3><div class="list"><div class="row"><span class="chip warn"><b>!</b>known gap</span><span class="md" data-md data-inline>Timeline shows no time spent per stage</span>'
has "follow-up finding under its outcome" '<h3>Follow-ups filed</h3>' "dotfiles--stage-log-rotation"
lacks "v2 Findings line: cites not in the text" "stage per stage | R2"
has "step detail: command, checks, expected, output" '<dt>Command</dt><dd><code>bash scripts/track.test.sh</code></dd>' '<dt>Checks</dt><dd>The reader parses every track file</dd>' '<dt>Expected</dt><dd>all passed, exit 0</dd>' '<dt>Output</dt><dd><pre class="out">PASS: lane parses' 'all passed</pre></dd>'
has "step with an instruction shows it" '<dt>Instruction</dt><dd>Open execution-summary.html in a browser</dd>'
before "step detail follows its pass chip" '<b>S1</b><span>Run the track reader tests</span><span class="who">agent</span><span class="chip ok"><b>✓</b>passed</span>' '<dt>Command</dt><dd><code>bash scripts/track.test.sh</code></dd>'
lacks "an old task's friction/ folder is ignored" "The build note names an old flag"
lacks "  with no friction section" 'id="friction"'
[ "$(count 'class="card flagged"')" = 2 ] && pass "each flagged item has its own block" || fail "each flagged item has its own block ($(count 'class="card flagged"'))"
has "flagged item with the alternative it rejected" 'id="flagged"' "Decided during the run without asking you; each needs your confirmation." "Friction notes sort by file name, not time" "fix applied" "<p><b>Rejected:</b> prefer the note&#x27;s time: field and sort on it</p>" "choice taken" "read wb/continue.log for the last state"
before "flagged items come before the merge order" 'id="flagged"' 'id="order"'
has "plan changes after approval" 'id="plan-changes"' '<tr><td>2026-12-02 10:00</td><td>Reworded R2 to name the restart row</td><td>R2</td></tr>'

cp "$PAGE" "$WORK/first.html"
run
cmp -s "$WORK/first.html" "$PAGE" && pass "two runs are byte-identical" || fail "two runs are byte-identical"

fresh noglance
rm "$WORK/noglance/dossiers/summary-task/summary/glance.json"
rm "$WORK/noglance/dossiers/summary-task/verify/verify.json"
run
[ "$RC" = 0 ] && pass "no glance.json exits 0" || fail "no glance.json exits 0 (rc=$RC)"
lacks "no glance: no Needs panel" 'id="needs"'
lacks "no glance: no needs link" 'href="#needs"'
lacks "no verify.json: no verify link" 'href="#verify"'
lacks "no verify.json: no checks tile" "walkthrough steps passed"
lacks "no glance: no diagrams" 'id="how"'
lacks "no glance: no diffs" 'id="diffs"'
lacks "no glance: no Mermaid script" "mermaid.min.js"
has "no glance: PR titles stand in" "Track definitions and their bash reader" "The track and stage fields"
lacks "no glance: no Could not read" "Could not read"

fresh badglance
printf '{not json' >"$WORK/badglance/dossiers/summary-task/summary/glance.json"
run
[ "$RC" = 0 ] && pass "bad glance.json exits 0" || fail "bad glance.json exits 0 (rc=$RC)"
has "bad glance.json is listed" "Could not read" "summary/glance.json"
lacks "bad glance: page as if absent" 'id="needs"'

fresh badstamp
printf '{"sha256": "x", "plan_changes": "many"}' >"$WORK/badstamp/dossiers/summary-task/plan-approved.json"
run
[ "$RC" = 0 ] && pass "a malformed plan-approved.json still builds the page" || fail "a malformed plan-approved.json still builds the page (rc=$RC)"
has "  and says the chain could not be read" "id-chain.py could not read its records"

fresh shapeglance
printf '{"prs": [1, 2]}' >"$WORK/shapeglance/dossiers/summary-task/summary/glance.json"
run
[ "$RC" = 0 ] && pass "wrong-shape glance.json exits 0" || fail "wrong-shape glance.json exits 0 (rc=$RC)"
has "wrong-shape glance.json is listed" "Could not read" "summary/glance.json"

fresh baddiff
python3 - "$WORK/baddiff/dossiers/summary-task/summary/glance.json" <<'PY2'
import json, sys
p = sys.argv[1]
g = json.load(open(p))
g["diffs"] = [{"title": "Escapes", "pr": "201", "path": "../../../summary-task.md"},
              {"title": "Gone", "pr": "201", "path": "diffs/missing.diff"}]
json.dump(g, open(p, "w"))
PY2
run
[ "$RC" = 0 ] && pass "bad diff paths exit 0" || fail "bad diff paths exit 0 (rc=$RC)"
has "bad diff paths are listed" "Could not read" "../../../summary-task.md" "diffs/missing.diff"
lacks "escaping diff is not drawn" "Summary fixture task</span>"
lacks "no diff section when no diff is readable" 'id="diffs"'

fresh symdiff
ln -s ../../../../summary-task.md "$WORK/symdiff/dossiers/summary-task/summary/diffs/link.diff"
python3 - "$WORK/symdiff/dossiers/summary-task/summary/glance.json" <<'PY2'
import json, sys
p = sys.argv[1]
g = json.load(open(p))
g["diffs"] = [{"title": "Linked", "pr": "201", "path": "diffs/link.diff"}]
json.dump(g, open(p, "w"))
PY2
run
[ "$RC" = 0 ] && pass "symlinked diff exits 0" || fail "symlinked diff exits 0 (rc=$RC)"
has "symlink out of summary/diffs/ is refused" "Could not read" "path outside summary/diffs/: diffs/link.diff"
lacks "symlinked diff draws no diff section" 'id="diffs"'

HOSTILE='<script>PWNED()</script> <img src=x onerror=PWNED()>'
HOSTILE_ESC='&lt;script&gt;PWNED()&lt;/script&gt; &lt;img src=x onerror=PWNED()&gt;'

fresh hostile
python3 - "$WORK/hostile/dossiers/summary-task" "$HOSTILE" <<'PY2'
import json, sys
d, bad = sys.argv[1], sys.argv[2]
p = d + "/summary/prs.json"
prs = json.load(open(p))
prs[0]["description"] = "Desc " + bad
json.dump(prs, open(p, "w"))
p = d + "/summary/glance.json"
g = json.load(open(p))
g["needs"][0]["text"] = "Need " + bad
json.dump(g, open(p, "w"))
p = d + "/open-items/2026-12-03-docs-mention-the-old-flag.md"
open(p, "a").write("\nNote " + bad + "\n")
PY2
run
[ "$RC" = 0 ] && pass "hostile markup exits 0" || fail "hostile markup exits 0 (rc=$RC)"
has "hostile markup is escaped in each slot" "Desc $HOSTILE_ESC" "Need $HOSTILE_ESC" "Note $HOSTILE_ESC"
lacks "no raw hostile script" "<script>PWNED"
lacks "no raw hostile img" "<img src=x"

fresh nobuilt
python3 - "$TASK" <<'PY2'
import re, sys
p = sys.argv[1]
t = open(p).read()
open(p, "w").write(re.sub(r"## Built\n\n(- .*\n)+\n", "", t))
PY2
run
[ "$RC" = 0 ] && pass "no Built exits 0" || fail "no Built exits 0 (rc=$RC)"
has "no Built says nothing recorded" "Nothing recorded"
lacks "no Built page has no unit" "1a2b3c4"

fresh malformed
sed -i 's/^- fixed-now | 6e7f809 | .*/- this line is not a finding/' "$TASK"
run
[ "$RC" = 0 ] && pass "malformed exits 0" || fail "malformed exits 0 (rc=$RC)"
has "malformed line is listed" "Could not read" "this line is not a finding"
has "other findings still render" "Arm path ignores a missing definition" "Brake counts a typed arm twice"
before "malformed line sits under Could not read" "Could not read</h2>" "this line is not a finding"

n=0
for shape in '{"walkthrough": ["x"]}' '{"run": [1]}' '{"run": {"steps": {"S1": "passed"}}}'; do
  n=$((n + 1))
  fresh "badverify$n"
  printf '%s' "$shape" >"$WORK/badverify$n/dossiers/summary-task/verify/verify.json"
  run
  [ "$RC" = 0 ] && pass "bad verify.json exits 0 ($shape)" || fail "bad verify.json exits 0 ($shape, rc=$RC)"
  has "bad verify.json is listed ($shape)" "Could not read" "verify/verify.json"
  lacks "no checks tile for bad verify.json ($shape)" "walkthrough steps passed"
done

# glance <name> <python dict literal for diagrams>: rewrites the fixture glance's diagrams.
glance() {
  python3 - "$WORK/$1/dossiers/summary-task/summary/glance.json" "$2" <<'PY2'
import ast, json, sys
p = sys.argv[1]
g = json.load(open(p))
g["diagrams"] = ast.literal_eval(sys.argv[2])
json.dump(g, open(p, "w"))
PY2
}

fresh mermaidesc
glance mermaidesc '[{"title": "Breakout", "mermaid": "flowchart LR\n a</pre><script>PWNED()</script>"}]'
run
has "mermaid source breakout is escaped" '<pre class="mermaid">flowchart LR' "a&lt;/pre&gt;&lt;script&gt;PWNED()&lt;/script&gt;"
lacks "mermaid source breakout leaves no raw script" "<script>PWNED"

fresh svgonly
glance svgonly '[{"title": "Only SVG", "svg": "diagrams/lane-handoff.svg"}]'
run
has "svg-only page draws the diagram" "Only SVG" '<div class="svg"><svg'
lacks "svg-only page loads no Mermaid" "mermaid.min.js"

fresh svgmissing
glance svgmissing '[{"title": "Missing drawing", "svg": "diagrams/missing.svg"}]'
run
[ "$RC" = 0 ] && pass "missing svg exits 0" || fail "missing svg exits 0 (rc=$RC)"
has "missing svg is listed" "Could not read" "diagrams/missing.svg"
lacks "missing svg draws no figure" "Missing drawing"

fresh svgoutside
glance svgoutside '[{"title": "Outside", "svg": "../summary-task.md"}, {"title": "Sibling", "svg": "prs.json"}]'
run
has "svg paths outside summary/diagrams/ are listed" "Could not read" "outside summary/diagrams/: ../summary-task.md" "outside summary/diagrams/: prs.json"
lacks "outside svg draws no figure" "<b>Outside</b>"

NS='xmlns="http://www.w3.org/2000/svg"'
n=0
for pair in \
  "<svg $NS><script>PWNED()</script></svg>|element script is not allowed" \
  "<svg $NS onload=\"PWNED()\"><rect x=\"1\"/></svg>|attribute onload on &lt;svg&gt; is not allowed" \
  "<svg $NS><foreignObject><div>PWNED</div></foreignObject></svg>|element foreignObject is not allowed" \
  "<svg $NS><rect href=\"javascript:PWNED()\"/></svg>|attribute href on &lt;rect&gt; is not allowed" \
  "<svg $NS><rect class=\"box\" style=\"fill:url(http://x/PWNED)\"/></svg>|attribute style on &lt;rect&gt; is not allowed" \
  "<svg $NS><path class=\"edge\" d=\"M0 0\" marker-end=\"url(http://x/PWNED)\"/></svg>|attribute marker-end on &lt;path&gt; points outside the drawing" \
  "<svg $NS><rect fill=\"#000\"/><text>PWNED</text></svg>|attribute fill on &lt;rect&gt; is not allowed" \
  "<!DOCTYPE svg [<!ENTITY e \"PWNED\">]><svg $NS><text>&e;</text></svg>|has a DOCTYPE or ENTITY declaration" \
  "<svg $NS><text>PWNED</svg>|not well-formed XML" \
  "<svg $NS><path class=\"edge\" d=\"M0 0\" marker-end=\"URL(http://x/PWNED)\"/></svg>|attribute marker-end on &lt;path&gt; points outside the drawing" \
  "<svg $NS><path class=\"edge\" d=\"M0 0\" marker-end=\"u\\72l(http://x/PWNED)\"/></svg>|attribute marker-end on &lt;path&gt; points outside the drawing" \
  "<svg xmlns=\"http://www.w3.org/1999/xhtml\"><b>PWNED</b></svg>|root is not an SVG &lt;svg&gt; element" \
  "<svg $NS><x:rect xmlns:x=\"http://x/foreign\"/><text>PWNED</text></svg>|element {http://x/foreign}rect is not allowed"; do
  n=$((n + 1))
  bad="${pair%%|*}"
  reason="${pair#*|}"
  fresh "hostile$n"
  printf '%s' "$bad" >"$WORK/hostile$n/dossiers/summary-task/summary/diagrams/h.svg"
  glance "hostile$n" '[{"title": "Hostile drawing", "svg": "diagrams/h.svg"}]'
  run "$WORK/hostile$n.err"
  [ "$RC" = 0 ] && pass "hostile svg $n exits 0" || fail "hostile svg $n exits 0 (rc=$RC)"
  has "hostile svg $n is refused for its own reason" "Could not read" "diagrams/h.svg refused: $reason"
  lacks "hostile svg $n leaves no trace on the page" "PWNED"
  lacks "hostile svg $n draws no figure" "Hostile drawing"
  grep -qF "diagrams/h.svg" "$WORK/hostile$n.err" && pass "hostile svg $n is reported on stderr" || fail "hostile svg $n is reported on stderr"
done

fresh svgplain
printf '<svg %s viewBox="0 0 10 10"><rect class="box" x="1" y="1" width="8" height="8"/></svg>' "$NS" >"$WORK/svgplain/dossiers/summary-task/summary/diagrams/plain.svg"
glance svgplain '[{"title": "Plain boxes", "svg": "diagrams/plain.svg"}]'
run
has "plain svg is drawn" "Plain boxes"
lacks "no key without new, removed or unchanged boxes" "new in this change"

fresh svgempty
glance svgempty '[{"title": "Empty path", "svg": ""}]'
run
[ "$RC" = 0 ] && pass "empty svg path exits 0" || fail "empty svg path exits 0 (rc=$RC)"
has "empty svg path is listed" "Could not read" "outside summary/diagrams/"
lacks "empty svg path draws no figure" "<b>Empty path</b>"

n=0
for both in '[{"title": "Both", "svg": "diagrams/lane-handoff.svg", "mermaid": "flowchart LR\n a-->b"}]' '[{"title": "Neither"}]'; do
  n=$((n + 1))
  fresh "oneof$n"
  glance "oneof$n" "$both"
  run
  has "a diagram needs exactly one of svg or mermaid ($both)" "Could not read" "summary/glance.json"
done

fresh tiles
python3 - "$WORK/tiles/dossiers/summary-task/verify/verify.json" <<'PY2'
import json, sys
p = sys.argv[1]
v = json.load(open(p))
v["walkthrough"]["steps"] = [{"id": "S%d" % i, "title": "Step %d" % i} for i in range(1, 7)]
v["run"]["steps"] = {"S1": {"outcome": "passed"}, "S2": {"outcome": "failed"}, "S3": {"outcome": "skipped"},
                     "S4": {"outcome": "not-run"}, "S5": {"outcome": "handed-over"}}
json.dump(v, open(p, "w"))
PY2
run
has "checks tile lists each outcome" '<b>1/6</b><span>walkthrough steps passed</span><small><em class="bad">1 failed</em> · 1 skipped · 1 handed over · 2 not run yet</small>'
has "failed step gets a bad chip" '<b>S2</b><span>Step 2</span><span class="who">Jet</span><span class="chip bad"><b>×</b>failed</span>'
has "skipped step gets a warn chip" '<b>S3</b><span>Step 3</span><span class="who">Jet</span><span class="chip warn"><b>!</b>skipped</span>'

fresh allpassed
python3 - "$WORK/allpassed/dossiers/summary-task/verify/verify.json" <<'PY2'
import json, sys
p = sys.argv[1]
v = json.load(open(p))
v["run"]["steps"]["S2"] = {"outcome": "passed"}
json.dump(v, open(p, "w"))
PY2
run
has "all passed: tile without a second line" '<b>2/2</b><span>walkthrough steps passed</span></div>'

fresh unread
python3 - "$TASK" <<'PY2'
import sys
p = sys.argv[1]
t = open(p).read()
t = t.replace("3. #31 | widget-colours | Widget colours follow the theme\n",
              "3. #31 | widget-colours | Widget colours follow the theme\nnot a merge-order line\n")
t = t.replace("- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice\n",
              "- parked | dotfiles--wb-brake-window | Brake counts a typed arm twice\n- blocked | abc1234 | Something\n")
open(p, "w").write(t)
PY2
run
[ "$RC" = 0 ] && pass "unread lines exit 0" || fail "unread lines exit 0 (rc=$RC)"
before "bad merge-order line sits under Could not read" "Could not read</h2>" "not a merge-order line"
before "unknown finding outcome sits under Could not read" "Could not read</h2>" "- blocked | abc1234 | Something"
has "known findings still render beside an unknown outcome" "Arm path ignores a missing definition" "Brake counts a typed arm twice"
has "merge order still renders beside a bad line" 'id="pr-widgets-31"'

verify_rev() {
  python3 - "$WORK/$1/dossiers/summary-task/verify/verify.json" "$2" "$3" "${4:-}" <<'PY2'
import ast, json, sys
p = sys.argv[1]
v = json.load(open(p))
for part, val in (("run", sys.argv[2]), ("walkthrough", sys.argv[3])):
    val = ast.literal_eval(val)
    if val is None:
        v[part].pop("revision", None)
    else:
        v[part]["revision"] = val
if sys.argv[4]:
    v["run"]["steps"]["S2"] = {"outcome": "passed"}
json.dump(v, open(p, "w"))
PY2
}

fresh stale
verify_rev stale 1 2
run
has "stale run reads 0 passed on the checks tile" '<b>0/2 (stale)</b><span>walkthrough steps passed</span><small><em class="warn">run is for revision 1; walkthrough is now at revision 2</em></small>'
has "stale passed step gets a stale chip with its old outcome" '<b>S1</b><span>Run the track reader tests</span><span class="who">agent</span><span class="chip warn" title="passed in revision 1"><b>!</b>stale</span>'
has "step the stale run never reached stays not run" '<b>S2</b><span>Open the page and read it</span><span class="who">Jet</span><span class="chip todo"><b>○</b>not run</span>'
lacks "stale run shows no green passed chip" '<span class="chip ok"><b>✓</b>passed</span>'

fresh stalenorev
verify_rev stalenorev None 2
run
[ "$RC" = 0 ] && pass "run without a revision exits 0" || fail "run without a revision exits 0 (rc=$RC)"
lacks "run without a revision: no stale line" "walkthrough is now at"

fresh stalestr
verify_rev stalestr '"2"' 1
run
[ "$RC" = 0 ] && pass "string revision exits 0" || fail "string revision exits 0 (rc=$RC)"
lacks "string revision: no stale line" "walkthrough is now at"

fresh stalebool
verify_rev stalebool True 2
run
lacks "boolean revision: no stale line" "walkthrough is now at"

fresh staleall
verify_rev staleall 1 2 all
run
has "all passed but stale: the tile reads 0 with the stale line" '<b>0/2 (stale)</b><span>walkthrough steps passed</span><small><em class="warn">run is for revision 1; walkthrough is now at revision 2</em></small>'
[ "$(count '<b>!</b>stale</span>')" = 2 ] && pass "all passed but stale: both steps show stale" || fail "all passed but stale: both steps show stale ($(count '<b>!</b>stale</span>'))"

fresh samenum
sed -i 's/^3\. #31 | widget-colours | .*/&\n4. #201 | widget-twin | Widgets reuse a number/' "$TASK"
python3 - "$WORK/samenum/dossiers/summary-task/summary" <<'PY2'
import json, sys
d = sys.argv[1]
prs = json.load(open(d + "/prs.json"))
prs.append({"number": 201, "title": "Widgets reuse a number", "url": "https://github.com/example/widgets/pull/201",
            "base": "main", "head": "widget-twin", "state": "open", "description": "Twin."})
json.dump(prs, open(d + "/prs.json", "w"))
g = json.load(open(d + "/glance.json"))
g["prs"]["widgets#201"] = {"short": "Widget twin", "checks": [{"label": "lint", "state": "ok"}]}
json.dump(g, open(d + "/glance.json", "w"))
PY2
run
[ "$RC" = 0 ] && pass "two repos sharing a PR number exit 0" || fail "two repos sharing a PR number exit 0 (rc=$RC)"
[ "$(count 'id="pr-dotfiles-201"')" = 1 ] && [ "$(count 'id="pr-widgets-201"')" = 1 ] && pass "shared number gets one card per repo" || fail "shared number gets one card per repo"
has "shared number keeps each repo's glance" "Track reader" "Widget twin" "Twin."
before "shared-number PR keeps its merge position" 'id="pr-widgets-31"' 'id="pr-widgets-201"'
lacks "shared number does not join the wrong record" "No summary/prs.json"

fresh oddprs
python3 - "$WORK/oddprs/dossiers/summary-task/summary/prs.json" <<'PY2'
import json, sys
p = sys.argv[1]
prs = json.load(open(p))
prs[1]["number"] = "#202"
prs[1]["url"] = "javascript:alert(1)"
prs.append({"number": [7], "title": "Listed number", "url": "https://github.com/example/widgets/pull/7"})
json.dump(prs, open(p, "w"))
PY2
run
[ "$RC" = 0 ] && pass "odd prs.json numbers exit 0" || fail "odd prs.json numbers exit 0 (rc=$RC)"
has "string number is coerced" 'id="pr-202"' "The track and stage fields"
has "non-scalar number goes to Could not read" "Could not read" "entry without a whole PR number: Listed number"
lacks "non-https url is not a link" 'href="javascript:'
has "non-https url shows as text" "javascript:alert(1)"

fresh who
python3 - "$WORK/who/dossiers/summary-task/verify/verify.json" <<'PY2'
import json, sys
p = sys.argv[1]
v = json.load(open(p))
v["walkthrough"]["steps"].append({"id": "S3", "title": "Explicit by field", "access": ["local"]})
v["run"]["steps"]["S1"]["note"] = "Run by the agent, retried once"
v["run"]["steps"]["S2"] = {"outcome": "passed", "note": "run by the agent", "by": "jet"}
v["run"]["steps"]["S3"] = {"outcome": "passed", "note": "", "by": "agent"}
json.dump(v, open(p, "w"))
PY2
run
has "note starting with the agent phrase counts" '<b>S1</b><span>Run the track reader tests</span><span class="who">agent</span>'
has "explicit by wins over the note" '<b>S2</b><span>Open the page and read it</span><span class="who">Jet</span>'
has "explicit by agent" '<b>S3</b><span>Explicit by field</span><span class="who">agent</span>'

fresh noprs
rm "$WORK/noprs/dossiers/summary-task/summary/prs.json"
run
[ "$RC" = 0 ] && pass "no prs.json exits 0" || fail "no prs.json exits 0 (rc=$RC)"
has "merge order from task file, state unknown" "#201" "#202" "unknown" "The track and stage fields"
before "task-file order kept" 'id="pr-201"' 'id="pr-202"'

fresh prsonly
sed -i '/^## Merge order/,/^## Handoffs/{/^## Handoffs/!d}' "$TASK"
run
before "no Merge order block: prs.json gives the order (201, 202)" 'id="pr-dotfiles-201"' 'id="pr-dotfiles-202"'
before "  (202, 31)" 'id="pr-dotfiles-202"' 'id="pr-widgets-31"'
has "  on the merge strip too" 'id="order"' '<span class="n">3</span> <span class="r">widgets #31</span>'
lacks "  with nothing unreadable" "Could not read"

fresh waiting
mkdir -p "$STATE/wb/needs-you" "$STATE/wb/continue/summary-task"
printf 'page https://claude.ai/artifact/abc 3\n' >"$STATE/wb/needs-you/summary-task"
printf 'ready\t\tSummary built\twb continue release summary-task\n' >"$STATE/wb/continue/summary-task/row"
run
has "waiting on an open /decide page" '<li><b>You</b> answers on an open /decide page: <a href="https://claude.ai/artifact/abc">https://claude.ai/artifact/abc</a></li>'
has "waiting on a ready restart" '<li><b>You</b> a saved session is ready to continue. Done: Summary built. Command: <code>wb continue release summary-task</code></li>'
lacks "waiting: no nothing-recorded line" "no open /decide surface and no restart request"

fresh running
python3 - "$DOSSIER/verify/verify.json" <<'PY2'
import json, sys
p = sys.argv[1]
v = json.load(open(p))
v["run"]["steps"]["S2"] = {"outcome": "running", "output": "opening the page"}
json.dump(v, open(p, "w"))
PY2
run
[ "$RC" = 0 ] && pass "running step exits 0" || fail "running step exits 0 (rc=$RC)"
has "running step gets a running chip and its output so far" '<b>S2</b><span>Open the page and read it</span><span class="who">Jet</span><span class="chip warn"><b>!</b>running</span>' '<pre class="out">opening the page</pre>'
lacks "running step is not unreadable" "Could not read"

fresh nolog
rm "$DOSSIER/summary/stages.log"
run
has "no stage log: stage from the front matter" '<p>Stage <b>summary</b> on track <b>lane</b>.</p>' "Nothing recorded: no summary/stages.log in the dossier."

fresh badlog
printf 'not a stage line\n' >>"$DOSSIER/summary/stages.log"
run
before "bad stage-log line sits under Could not read" "Could not read</h2>" "not a stage line"

fresh newfindings
python3 - "$TASK" <<'PY2'
import sys
p = sys.argv[1]
t = open(p).read()
new = """- fixed | New fix without cites
- fixed | New fix citing a requirement | R1
- fixed | New fix naming `a | b` in its text | U4
- parked | dotfiles--new-parked | New parked finding | R2
- known-gap | New gap, because nobody hits it
- known-gap | New gap with cites | R2
- flagged-fix | New flagged fix | the way not taken | U4
- flagged-choice | New flagged choice | the other option | R1, R2
- flagged-choice | New flagged choice with no cites | the other option
- fixed | 5d6e7f8
"""
open(p, "w").write(t.replace("\n## Merge order", new + "\n## Merge order", 1))
PY2
run
[ "$RC" = 0 ] && pass "old and new Findings lines in one file exit 0" || fail "old and new Findings lines in one file exit 0 (rc=$RC)"
has "new fixed line without cites" '<span class="md" data-md data-inline>New fix without cites</span><span class="ref"></span>'
has "new fixed line with cites" '<span class="md" data-md data-inline>New fix citing a requirement</span><span class="ref">R1</span>'
has "new fixed line with a bar in its text" '<span class="md" data-md data-inline>New fix naming `a | b` in its text</span><span class="ref">U4</span>'
has "new parked line keeps its task" 'New parked finding</span><span class="ref"><code>dotfiles--new-parked</code> · R2</span>'
has "new known gaps" 'New gap, because nobody hits it</span><span class="ref"></span>' 'New gap with cites</span><span class="ref">R2</span>'
has "new flagged lines" 'New flagged fix</span></h3><p><span class="chip warn"><b>!</b>fix applied</span> <span class="ref">U4</span></p><p><b>Rejected:</b> the way not taken</p>' \
  'New flagged choice</span></h3>' "<b>Rejected:</b> the other option"
before "new flagged line without cites sits under Could not read" "Could not read</h2>" "- flagged-choice | New flagged choice with no cites | the other option"
before "  so does a commit id with no finding" "Could not read</h2>" "<code>- fixed | 5d6e7f8</code>"
has "old lines beside them read as before" 'Arm path ignores a missing definition</span><span class="ref"><code>5d6e7f8</code></span>' \
  'Timeline shows no time spent per stage</span><span class="ref"><code>-</code> · R2</span>' '<span class="ref"><code>8091a2b</code> · U4</span>'
has "reviewed counts new and old findings" 'title="7f8091a, dotfiles--stage-log-rotation, 8091a2b, New fix citing a requirement, New fix naming `a, New flagged fix, New flagged choice"'

fresh shortflag
sed -i 's/^- flagged-choice | 91a2b3c | .*/- flagged-choice | 91a2b3c | No alternative given | R2/' "$TASK"
run
before "flagged item without its rejected alternative sits under Could not read" "Could not read</h2>" "- flagged-choice | 91a2b3c | No alternative given | R2"

fresh intake intake-task
run
[ "$RC" = 0 ] && pass "intake fixture exits 0" || fail "intake fixture exits 0 (rc=$RC)"
lacks "intake: no Could not read" "Could not read"
lacks "intake: no could-not-read line in any section" "could not read"
has "intake: stage chip and timeline" '<span class="stage">intake</span>' 'id="timeline"' '<time title="2026-12-12T09:00:00+0200">2026-12-12 09:00</time></td><td><b>intake</b></td><td class="who">start</td>'
has "intake: waiting on" 'id="waiting"' "Nothing recorded: no open /decide surface and no restart request"
has "intake: each new section falls back" "Nothing recorded: no plan yet (the task file has no plan: field)." "Nothing recorded: no flagged-fix or flagged-choice lines under ## Findings." "Nothing recorded: no plan changes after approval." "Nothing recorded: no findings under ## Findings in the task file."
cp "$PAGE" "$WORK/intake-first.html"
run
cmp -s "$WORK/intake-first.html" "$PAGE" && pass "intake: two runs are byte-identical" || fail "intake: two runs are byte-identical"

# A missing <from> writes an empty slice, so a lacks check on it passes without testing anything.
slice() {
  python3 - "$@" <<'PY2'
import sys
d, start, end = open(sys.argv[1]).read(), sys.argv[3], sys.argv[4]
i = d.find(start)
j = d.find(end, i) if i >= 0 else -1
open(sys.argv[2], "w").write(d[i:j] if j >= 0 else "")
PY2
}

# Offline by default, so real Markdown and Mermaid rendering is only checked with SUMMARY_BROWSER_NET=1
# (needs cdnjs). Run that after any change to the page JS. SUMMARY_CHROME names the binary.
browser() {
  local chrome="${SUMMARY_CHROME:-}" pw="$HOME/.cache/ms-playwright" dom="$WORK/dom.html" rc
  if [ -z "$chrome" ]; then
    chrome="$(ls -d "$pw"/chromium-*/chrome-linux64/chrome 2>/dev/null | sort -V | tail -n1)"
    [ -n "$chrome" ] || chrome="$(ls -d "$pw"/chromium-*/chrome-linux/chrome 2>/dev/null | sort -V | tail -n1)"
  fi
  if [ ! -x "$chrome" ]; then
    echo "SKIP: browser check (no Chromium at ${chrome:-$pw/chromium-*/chrome-linux64/chrome})"
    return
  fi
  python3 - "$WORK/hostile/dossiers/summary-task/execution-summary.html" "$WORK/probe.html" <<'PY2'
import sys
page = open(sys.argv[1]).read()
probe = """<script>
document.addEventListener('DOMContentLoaded',()=>{
  const b=document.body,r=document.documentElement;
  document.querySelector('.tog').click();
  b.dataset.closed=r.classList.contains('closed')?'1':'0';
  const s=document.querySelectorAll('a.step')[1],t=document.querySelector(s.getAttribute('href'));
  b.dataset.before=t.open?'open':'closed';
  s.click();
  b.dataset.opened=t.open?t.id:'';
});
</script>"""
i = page.rindex("</body>")
open(sys.argv[2], "w").write(page[:i] + probe + page[i:])
PY2
  local offline=(--host-resolver-rules="MAP cdnjs.cloudflare.com 127.0.0.1:9")
  [ "${SUMMARY_BROWSER_NET:-}" = 1 ] && offline=()
  timeout 60 "$chrome" --headless=new --no-sandbox --disable-gpu --window-size=1400,900 "${offline[@]}" \
    --virtual-time-budget=20000 --dump-dom "file://$WORK/probe.html" >"$dom" 2>"$WORK/chrome.err"
  rc=$?
  [ "$rc" = 0 ] && [ -s "$dom" ] && pass "browser: Chromium dumped the page" || {
    fail "browser: Chromium dumped the page (rc=$rc, $chrome)"
    return
  }
  PAGE="$dom"
  has "browser: sidebar toggle closes the sidebar" 'data-closed="1"' '<html lang="en" class="closed">'
  has "browser: merge-order step opens its PR card" 'data-before="closed"' 'data-opened="pr-dotfiles-202"'
  slice "$dom" "$WORK/desc.html" 'id="pr-dotfiles-201"' '</details>'
  slice "$dom" "$WORK/mermaid.html" '<pre class="mermaid"' '</pre>'
  if [ "${SUMMARY_BROWSER_NET:-}" = 1 ]; then
    PAGE="$WORK/desc.html"
    has "browser: description renders as Markdown" "<p>Desc"
    lacks "browser: DOMPurify drops the hostile script" "<script"
    lacks "browser: DOMPurify drops the onerror attribute" "onerror"
    PAGE="$WORK/mermaid.html"
    has "browser: Mermaid draws an svg" "<svg"
  else
    python3 - "$dom" <<'PY2' && pass "browser: every Markdown slot falls back to pre-wrap" || fail "browser: every Markdown slot falls back to pre-wrap"
import re, sys
d = open(sys.argv[1]).read()
slots = re.findall(r'<[^>]* data-md=""[^>]*>', d)
sys.exit(0 if slots and all('style="white-space: pre-wrap;"' in s for s in slots) else 1)
PY2
    PAGE="$WORK/desc.html"
    has "browser: fallback keeps hostile markup as text" "Desc $HOSTILE_ESC"
  fi
}
browser

[ "$FAIL" = 0 ] && echo "all passed" || {
  echo "FAILED"
  exit 1
}
