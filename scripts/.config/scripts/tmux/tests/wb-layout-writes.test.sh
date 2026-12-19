#!/usr/bin/env bash
# Tests for U10: the dossier writers — record files, the shared handoff
# helper, `wb now` and `wb decide-supersede`. Every task is on the dossier layout.
#
# Run in the Docker sandbox (see tests/Dockerfile):
#   docker run --rm -v "$(pwd)":/repo:ro -w /repo wb-tests \
#     bash scripts/.config/scripts/tmux/tests/wb-layout-writes.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"

FIXTURE="$(mktemp -d -t wb-layout-writes-fixture.XXXXXX)"
trap 'rm -rf "$FIXTURE"' EXIT

fail=0
assert() { # <desc> <expected-regex> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then echo "ok   - $1"
  else echo "FAIL - $1"; echo "       expected match: $2"; echo "       got: $(printf '%s' "$3" | head -8)"; fail=1; fi
}
assert_not() { # <desc> <regex> <actual>
  if printf '%s' "$3" | grep -qE "$2"; then echo "FAIL - $1"; echo "       unexpected match: $2"; fail=1
  else echo "ok   - $1"; fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"
  else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}

export XDG_STATE_HOME="$FIXTURE/state"
export HOME="$FIXTURE/home"
export CODE_DIR="$FIXTURE/code"
export TASKS_DIR="$FIXTURE/tasks"
mkdir -p "$XDG_STATE_HOME" "$HOME" "$CODE_DIR" "$TASKS_DIR"

# shellcheck disable=SC1090
source "$WB"
set +e

mk_layout_task() { # <stem> [extra frontmatter lines...]
  local stem="$1"; shift
  { printf -- '---\nstatus: doing\nrepo: proj\nbranch: b\nlayout: dossier\ntags: []\ncreated: 2026-07-01\nclosed:\n'
    for l in "$@"; do printf '%s\n' "$l"; done
    printf -- '---\n# Title\n\n## Plan\n\nplan text\n\n## Follow-ups\n\n## Decisions\n'
  } > "$TASKS_DIR/$stem.md"
}

# --- Decisions: record file ---------------------
mk_layout_task proj--lay-a
A="$TASKS_DIR/proj--lay-a.md"
D="$TASKS_DIR/dossiers/proj--lay-a"
out="$(printf '### 2026-11-01 18:45 — Stage 0 Q3: Keep the Probe 6 board\n- Decided: keep it.\n- Why: it still works.\n' | cmd_append proj--lay-a Decisions - 2>&1)"; rc=$?
assert_eq "Decisions: exit 0" 0 "$rc"
F="$D/decisions/2026-11-01-1845-stage-0-q3-keep-the-probe-6-board.md"
if [ -f "$F" ]; then echo "ok   - layout Decisions: file named <ts>-<slug>.md"; else echo "FAIL - layout Decisions: expected $F, have: $(ls "$D/decisions" 2>&1)"; fail=1; fi
assert "decision file: status in-force" '^status: in-force$' "$(cat "$F" 2>/dev/null)"
assert "decision file: supersedes/superseded_by empty lists" '^supersedes: \[\]$' "$(cat "$F" 2>/dev/null)"
assert "decision file: title heading + body kept" '^# Stage 0 Q3: Keep the Probe 6 board$' "$(cat "$F" 2>/dev/null)"
assert "decision file: body bullets kept" '^- Why: it still works\.$' "$(cat "$F" 2>/dev/null)"
assert "decision file: frontmatter at byte 0" '^---$' "$(head -1 "$F" 2>/dev/null)"
assert_not "task file gained no entry under ## Decisions" 'Keep the Probe 6' "$(cat "$A")"
assert_eq "no generated views written (wb-store renders on read)" "no" "$(for v in decisions.md handoffs.md index.md; do [ -e "$D/$v" ] && echo yes; done | head -1 | grep . || echo no)"

# same minute + same title -> -2
printf '### 2026-11-01 18:45 — Stage 0 Q3: Keep the Probe 6 board\nagain\n' | cmd_append proj--lay-a Decisions - >/dev/null 2>&1
if [ -f "${F%.md}-2.md" ]; then echo "ok   - same minute, same title: -2 suffix"; else echo "FAIL - -2 suffix missing: $(ls "$D/decisions")"; fail=1; fi
printf '### 2026-11-01 18:45 — Stage 0 Q3: Keep the Probe 6 board\nthird\n' | cmd_append proj--lay-a Decisions - >/dev/null 2>&1
if [ -f "${F%.md}-3.md" ]; then echo "ok   - third collision: -3 suffix"; else echo "FAIL - -3 suffix missing"; fail=1; fi

# no heading: now + first line as title; slug capped at 50
long="A very long decision title that certainly exceeds the fifty character slug limit by a lot"
printf '%s\nbody line\n' "$long" | cmd_append proj--lay-a Decisions - >/dev/null 2>&1
newest="$(ls "$D/decisions" | grep 'a-very-long' | head -1)"
assert "no heading: file named <now>-<slug>" '^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}-a-very-long-decision-title' "$newest"
slugpart="${newest#????-??-??-????-}"; slugpart="${slugpart%.md}"
if [ "${#slugpart}" -le 50 ]; then echo "ok   - slug at most 50 chars (${#slugpart})"; else echo "FAIL - slug too long (${#slugpart})"; fail=1; fi

mk_layout_task proj--lay-m
MD="$TASKS_DIR/dossiers/proj--lay-m/decisions"
printf '### 2026-11-12 — Pick X\nWe chose X.\n' | cmd_append proj--lay-m Decisions - >/dev/null 2>&1
MF="$(cd "$MD" 2>/dev/null && printf '%s\n' *-pick-x.md | head -1)"
assert "dated heading, no time: file dated from the heading" '^2026-11-12-[0-9]{4}-pick-x\.md$' "$MF"
assert "dated heading, no time: plain H1" '^# Pick X$' "$(cat "$MD/$MF" 2>/dev/null)"
assert_eq "dated heading, no time: heading not repeated in the body" 1 "$(grep -c 'Pick X' "$MD/$MF" 2>/dev/null)"
rm -f "$MD"/*
printf '**Pick Y** (12 Nov). We chose Y because it works.\n' | cmd_append proj--lay-m Decisions - >/dev/null 2>&1
MF="$(ls "$MD" 2>/dev/null | head -1)"
assert "bold lead: slug from the bold text" '^[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{4}-pick-y\.md$' "$MF"
assert "bold lead: H1 is the bold text" '^# Pick Y$' "$(cat "$MD/$MF" 2>/dev/null)"
assert "bold lead: body keeps the full paragraph" '^\*\*Pick Y\*\* \(12 Nov\)\. We chose Y because it works\.$' "$(cat "$MD/$MF" 2>/dev/null)"
rm -f "$MD"/*
printf '# ## Pick Z\nbecause.\n' | cmd_append proj--lay-m Decisions - >/dev/null 2>&1
MF="$(ls "$MD" 2>/dev/null | head -1)"
assert "stray #s: H1 is plain" '^# Pick Z$' "$(cat "$MD/$MF" 2>/dev/null)"
assert_eq "stray #s: heading not repeated in the body" 1 "$(grep -c 'Pick Z' "$MD/$MF" 2>/dev/null)"
assert "stray #s: body kept" '^because\.$' "$(cat "$MD/$MF" 2>/dev/null)"
rm -f "$MD"/*
printf '### 2026-11-13 — **Pick W** over V\nbecause.\n' | cmd_append proj--lay-m Decisions - >/dev/null 2>&1
MF="$(ls "$MD" 2>/dev/null | head -1)"
assert "heading with a bold lead: H1 keeps the whole title" '^# Pick W over V$' "$(cat "$MD/$MF" 2>/dev/null)"
rm -f "$MD"/*
printf '#123 fixed the flaky test\nbecause.\n' | cmd_append proj--lay-m Decisions - >/dev/null 2>&1
MF="$(ls "$MD" 2>/dev/null | head -1)"
assert "issue-number lead: not a heading, first line stays in the body" '^#123 fixed the flaky test$' "$(cat "$MD/$MF" 2>/dev/null)"

# --- Follow-ups ---------------------------------------------------------------
printf 'Check the migration on a store copy\n' | cmd_append proj--lay-a Follow-ups - >/dev/null 2>&1
OI="$(ls "$D/open-items" 2>/dev/null | head -1)"
assert "follow-up: open-items/<date>-<slug>.md" '^[0-9]{4}-[0-9]{2}-[0-9]{2}-check-the-migration-on-a-store-copy\.md$' "$OI"
assert "follow-up: since = today" "^since: $(date '+%Y-%m-%d')\$" "$(cat "$D/open-items/$OI" 2>/dev/null)"
assert "follow-up: status open" '^status: open$' "$(cat "$D/open-items/$OI" 2>/dev/null)"

# bullet bodies: one record per top-level bullet, bullet/checkbox dropped from the title
out="$(printf -- '- [ ] first thing\n  indented detail\n- [ ] second thing\n- plain third\n- [x] already done\n' | cmd_append proj--lay-a Follow-ups - 2>&1)"
assert "bullet follow-ups: the message names every file written" 'wrote open-items/[0-9-]+-first-thing\.md, open-items/[0-9-]+-second-thing\.md, .*already-done\.md in' "$out"
assert_eq "bullet follow-ups: four more records" 5 "$(ls "$D/open-items" | wc -l | tr -d ' ')"
FA="$(ls "$D"/open-items/*-first-thing.md 2>/dev/null | head -1)"
assert "bullet follow-ups: title is the text, no checkbox" '^first thing$' "$(sed -n '7p' "$FA" 2>/dev/null)"
assert "bullet follow-ups: indented line stays with its item" '^  indented detail$' "$(cat "$FA" 2>/dev/null)"
assert "bullet follow-ups: second item is its own record" '^second thing$' "$(cat "$D"/open-items/*-second-thing.md 2>/dev/null)"
assert "bullet follow-ups: plain bullet loses its '- '" '^plain third$' "$(cat "$D"/open-items/*-plain-third.md 2>/dev/null)"
assert_not "bullet follow-ups: first item did not swallow the second" 'second thing' "$(cat "$FA" 2>/dev/null)"
assert "bullet follow-ups: a ticked item is written closed" '^status: closed$' "$(cat "$D"/open-items/*-already-done.md 2>/dev/null)"
assert_eq "bullet follow-ups: four of the five are open (the ticked one is not)" 4 "$(_wb_open_items "$A" | wc -l | tr -d ' ')"
assert_eq "bullet follow-ups: no bullet in any open title" 0 "$(grep -l '^- ' "$D"/open-items/*.md 2>/dev/null | wc -l | tr -d ' ')"

# heading bodies: a heading owns the bullets under it, one record per heading
mk_layout_task proj--lay-fh
H="$TASKS_DIR/proj--lay-fh.md"; HD="$TASKS_DIR/dossiers/proj--lay-fh"
out="$(printf -- '### 2026-11-04 — Pilot snags\n- first snag\n- second snag\n\n### 2026-11-05 — Later note\n- [x] a ticked line\n' | cmd_append proj--lay-fh Follow-ups - 2>&1)"
assert_eq "heading follow-ups: one record per heading" 2 "$(ls "$HD/open-items" | wc -l | tr -d ' ')"
HA="$(ls "$HD"/open-items/*pilot-snags*.md 2>/dev/null | head -1)"
assert "heading follow-ups: the heading's record holds its first bullet" '^- first snag$' "$(cat "$HA" 2>/dev/null)"
assert "heading follow-ups: ...and its second" '^- second snag$' "$(cat "$HA" 2>/dev/null)"
assert_not "heading follow-ups: the first block did not swallow the second heading" 'Later note' "$(cat "$HA" 2>/dev/null)"
assert_eq "heading follow-ups: both records open (a [x] inside a block does not close it)" 2 "$(_wb_open_items "$H" | wc -l | tr -d ' ')"

# a heading inside a fence does not split
out="$(printf -- '- fenced item\n  ```\n  # not a heading\n  ```\n- second\n' | cmd_append proj--lay-fh Follow-ups - 2>&1)"
assert_eq "fenced heading: bullets still split" 4 "$(ls "$HD/open-items" | wc -l | tr -d ' ')"

# --- Other headings unchanged --------------------------------
cmd_append proj--lay-a Plan "extra plan line" >/dev/null 2>&1
assert "heading Plan: appended under ## Plan as before" 'extra plan line' "$(cat "$A")"

# --- decide-supersede ----------------------------------------------------------
mk_layout_task proj--lay-s
S="$TASKS_DIR/proj--lay-s.md"; SD="$TASKS_DIR/dossiers/proj--lay-s"
printf '### 2026-10-17 10:00 — Probe 6: delete the board\n- Decided: delete.\n' | cmd_append proj--lay-s Decisions - >/dev/null 2>&1
OLDID="2026-10-17-1000-probe-6-delete-the-board"
out="$(printf '### 2026-10-17 16:00 — Step back from deleting the board\n- Why: still needed.\n' | cmd_decide_supersede proj--lay-s "$OLDID" - 2>&1)"; rc=$?
assert_eq "decide-supersede: exit 0" 0 "$rc"
NEWID="2026-10-17-1600-step-back-from-deleting-the-board"
assert "supersede: new file supersedes the old id" "^supersedes: \[$OLDID\]\$" "$(cat "$SD/decisions/$NEWID.md" 2>/dev/null)"
assert "supersede: old file status superseded" '^status: superseded$' "$(cat "$SD/decisions/$OLDID.md")"
assert "supersede: old file superseded_by new" "^superseded_by: \[$NEWID\]\$" "$(cat "$SD/decisions/$OLDID.md")"
assert "supersede: old file body untouched" '^- Decided: delete\.$' "$(cat "$SD/decisions/$OLDID.md")"
snap="$(cd "$SD" && find . -type f | LC_ALL=C sort | xargs cat | md5sum)"
out="$(printf 'again\n' | cmd_decide_supersede proj--lay-s "$OLDID" - 2>&1)"; rc=$?
assert_eq "supersede already-superseded: exit 1" 1 "$rc"
out="$(printf 'again\n' | cmd_decide_supersede proj--lay-s "no-such-id" - 2>&1)"; rc=$?
assert_eq "supersede unknown id: exit 1" 1 "$rc"
snap2="$(cd "$SD" && find . -type f | LC_ALL=C sort | xargs cat | md5sum)"
assert_eq "refused supersedes wrote nothing" "$snap" "$snap2"

# --- Handoffs: wb_append_handoff and wb append Handoffs ------------------------
check_handoffs() { # <label> <task file> <dossier dir>
  local label="$1" tf="$2" dd="$3"
  assert_eq "$label: one handoff heading left in the task file" 1 "$(grep -c '^### ' "$tf")"
  assert_eq "$label: two files in handoffs/" 2 "$(find "$dd/handoffs" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
}
mk_layout_task proj--lay-h
H="$TASKS_DIR/proj--lay-h.md"; HD="$TASKS_DIR/dossiers/proj--lay-h"
# distinct minutes: the auto stamp uses `date`, so fake it with explicit headings via wb_handoff_write
wb_handoff_write "$H" $'### 2026-11-01 10:00 — wb pause (auto)\n\nfirst'
wb_handoff_write "$H" $'### 2026-11-01 11:00 — wb resume (auto)\n\nsecond'
wb_handoff_write "$H" $'### 2026-11-01 12:00 — wb done (auto)\n\nthird'
check_handoffs "wb_handoff_write x3" "$H" "$HD"
assert "newest stays in the task file" '^third$' "$(cat "$H")"
assert "moved file carries source/auto" '^auto: true$' "$(cat "$HD/handoffs/2026-11-01-1000.md")"
assert "moved file carries source" '^source: wb pause$' "$(cat "$HD/handoffs/2026-11-01-1000.md")"
# the real wb_append_handoff, three calls in one minute: names collide -> -2
mk_layout_task proj--lay-h2
H2="$TASKS_DIR/proj--lay-h2.md"; H2D="$TASKS_DIR/dossiers/proj--lay-h2"
wb_append_handoff "$H2" "wb pause" "one"; wb_append_handoff "$H2" "wb resume" "two"; wb_append_handoff "$H2" "wb done" "three"
assert_eq "wb_append_handoff x3: one handoff heading in task file" 1 "$(grep -c '^### ' "$H2")"
assert_eq "wb_append_handoff x3: two files in handoffs/" 2 "$(find "$H2D/handoffs" -maxdepth 1 -name '*.md' | wc -l | tr -d ' ')"
assert "wb_append_handoff x3: newest message in the task file" '^three$' "$(cat "$H2")"
# the /wb-continue save path
mk_layout_task proj--lay-h3
H3="$TASKS_DIR/proj--lay-h3.md"; H3D="$TASKS_DIR/dossiers/proj--lay-h3"
printf '### 2026-11-01 10:00 — wb-save\n**Done:** a\n**Next:** b\n' | cmd_append proj--lay-h3 Handoffs - >/dev/null 2>&1
printf '### 2026-11-01 11:00 — wb-save\n**Done:** c\n**Next:** d\n' | cmd_append proj--lay-h3 Handoffs - >/dev/null 2>&1
printf '### 2026-11-01 12:00 — wb-save\n**Done:** e\n**Next:** f\n' | cmd_append proj--lay-h3 Handoffs - >/dev/null 2>&1
check_handoffs "wb append Handoffs x3" "$H3" "$H3D"
assert "wb-save: the newest block is in the task file" '^\*\*Done:\*\* e$' "$(cat "$H3")"
assert "wb-save: moved file has auto: false" '^auto: false$' "$(cat "$H3D/handoffs/2026-11-01-1100.md")"
# a task file with several handoffs (pre-migration) ends with exactly one
mk_layout_task proj--lay-h4
H4="$TASKS_DIR/proj--lay-h4.md"
printf '\n## Handoffs\n\n### 2026-10-01 09:00 — wb pause (auto)\n\nold one\n\n### 2026-10-02 09:00 — wb pause (auto)\n\nold two\n' >> "$H4"
wb_handoff_write "$H4" $'### 2026-11-01 12:00 — wb-save\nnew'
assert_eq "several existing handoffs: exactly one remains in the task file" 1 "$(grep -c '^### ' "$H4")"
assert_eq "several existing handoffs: both moved out" 2 "$(find "$TASKS_DIR/dossiers/proj--lay-h4/handoffs" -name '*.md' | wc -l | tr -d ' ')"

# --- cheap-fix guards: a failed write is reported, not announced as done ------
FW="$TASKS_DIR/proj--failw.md"
printf -- '---\nstatus: doing\nrepo: proj\nlayout: dossier\n---\n# Title\n\n## Now\n\nold\n' > "$FW"
_wb_replace_block_real="$(declare -f _wb_replace_block)"
_wb_replace_block() { return 1; }
out="$( (printf 'x\n' | cmd_now proj--failw -) 2>&1 )"; rc=$?
eval "$_wb_replace_block_real"
assert_eq "wb now: a failed rewrite exits non-zero" 1 "$rc"
assert_not "wb now: a failed rewrite does not say replaced" 'replaced' "$out"
mk_layout_task proj--failsup
printf '### 2026-11-01 10:00 — Old call\nbody\n' | cmd_append proj--failsup Decisions - >/dev/null 2>&1
OLDID="$(ls "$TASKS_DIR/dossiers/proj--failsup/decisions" | head -1)"; OLDID="${OLDID%.md}"
wb_fm_write_real="$(declare -f wb_fm_write)"
wb_fm_write() { return 1; }
out="$( (printf 'New call\n' | cmd_decide_supersede proj--failsup "$OLDID" -) 2>&1 )"; rc=$?
eval "$wb_fm_write_real"
assert_eq "decide-supersede: a failed flip of the old decision exits non-zero" 1 "$rc"
assert "decide-supersede: the failure is reported" 'could not mark' "$out"

# --- wb now -------------------------------------------------------------------
NOW="$TASKS_DIR/proj--now.md"
printf -- '---\nstatus: doing\nrepo: proj\nlayout: dossier\n---\n# Title\n\n## Now\n\nold goal\nold next\n\n## Plan\n\nplan text\n\n## Handoffs\n\nh\n' > "$NOW"
cp "$NOW" "$FIXTURE/now.before"
printf 'new goal\nnew next\n' | cmd_now proj--now - >/dev/null 2>&1
expected="$(sed -e 's/^old goal$/new goal/' -e 's/^old next$/new next/' "$FIXTURE/now.before")"
assert_eq "wb now: only the Now block changed" "$expected" "$(cat "$NOW")"
printf '## Now\nwith heading\n' | cmd_now proj--now - >/dev/null 2>&1
assert_eq "wb now: a leading '## Now' line is not duplicated" 1 "$(grep -c '^## Now$' "$NOW")"
NONOW="$TASKS_DIR/proj--nonow.md"
printf -- '---\nstatus: doing\nrepo: proj\n---\n# Title\n\n## Plan\n\nplan text\n' > "$NONOW"
printf 'goal here\n' | cmd_now proj--nonow - >/dev/null 2>&1
assert_eq "wb now: no ## Now -> inserted below the title, above the first section" "---
status: doing
repo: proj
---
# Title

## Now

goal here

## Plan

plan text" "$(cat "$NONOW")"
printf 'goal two\n' | cmd_now proj--nonow - >/dev/null 2>&1
assert_eq "wb now: second call replaces, does not duplicate" 1 "$(grep -c '^## Now$' "$NONOW")"
assert "wb now: second call body" '^goal two$' "$(cat "$NONOW")"
assert "wb now: title and plan survive the replace" '^# Title$' "$(cat "$NONOW")"
NOSEC="$TASKS_DIR/proj--nosec.md"
printf -- '---\nstatus: doing\n---\n# Title\n\nintro line\n' > "$NOSEC"
printf 'goal\n' | cmd_now proj--nosec - >/dev/null 2>&1
assert_eq "wb now: no sections at all -> appended at EOF" "---
status: doing
---
# Title

intro line

## Now

goal" "$(cat "$NOSEC")"
FMH="$TASKS_DIR/proj--fmh.md"
printf -- '---\nstatus: doing\nnote: |\n\n## Now\n---\n# Title\n\n## Plan\n\np\n' > "$FMH"
printf 'goal\n' | cmd_now proj--fmh - >/dev/null 2>&1
assert_eq "wb now: a heading-shaped line inside the frontmatter is never matched" 2 "$(grep -c '^## Now$' "$FMH")"
# a dozen saves keep the file small (AE9)
for i in 1 2 3 4 5 6 7 8; do
  printf '### 2026-11-01 1%d:00 — wb-save\n**Done:** x\n**Next:** y\n' "$i" | cmd_append proj--lay-h3 Handoffs - >/dev/null 2>&1
  printf 'goal %d\n' "$i" | cmd_now proj--lay-h3 - >/dev/null 2>&1
done
if [ "$(wc -l < "$H3")" -lt 40 ]; then echo "ok   - task file stays under 40 lines after many saves ($(wc -l < "$H3"))"; else echo "FAIL - task file grew to $(wc -l < "$H3") lines"; fail=1; fi

# --- concurrency: two shells appending to one task -----------------------
mk_layout_task proj--lay-c
CD="$TASKS_DIR/dossiers/proj--lay-c"
( printf '### 2026-11-01 09:00 — Concurrent one\nx\n' | bash "$WB" append proj--lay-c Decisions - >/dev/null 2>&1 ) &
p1=$!
( printf '### 2026-11-01 09:00 — Concurrent two\ny\n' | bash "$WB" append proj--lay-c Decisions - >/dev/null 2>&1 ) &
p2=$!
wait "$p1" "$p2"
n="$(find "$CD/decisions" -name '*.md' | wc -l | tr -d ' ')"
# one of the two may legitimately lose the lock (exit 75) rather than wait; retry that one serially
if [ "$n" != 2 ]; then
  [ -f "$CD/decisions/2026-11-01-0900-concurrent-one.md" ] || printf '### 2026-11-01 09:00 — Concurrent one\nx\n' | bash "$WB" append proj--lay-c Decisions - >/dev/null 2>&1
  [ -f "$CD/decisions/2026-11-01-0900-concurrent-two.md" ] || printf '### 2026-11-01 09:00 — Concurrent two\ny\n' | bash "$WB" append proj--lay-c Decisions - >/dev/null 2>&1
  echo "note - one concurrent writer reported lock contention and was retried"
fi
assert_eq "concurrent appends: two decision files" 2 "$(find "$CD/decisions" -name '*.md' | wc -l | tr -d ' ')"

# --- wb help ---------------------------------------------------------------------
help="$(cmd_help)"
assert "wb help lists now" '^  wb now ' "$help"
assert "wb help lists decide-supersede" '^  wb decide-supersede ' "$help"

echo
[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
