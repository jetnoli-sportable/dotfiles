#!/usr/bin/env bash
# retro.test.sh — runs retro.py against a task built in a temp dir (stage log,
# restart log, findings, friction notes) and checks the numbers it reports.
# Run: bash retro.test.sh
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL="$SCRIPT_DIR/retro.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/retro-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

FAIL=0
pass() { echo "PASS: $1"; }
fail() {
  echo "FAIL: $1"
  FAIL=1
}
has() { # <desc> <regex> <text>
  if printf '%s\n' "$3" | grep -qE -- "$2"; then pass "$1"; else
    fail "$1"
    echo "  expected: $2"
    printf '%s\n' "$3" | sed 's/^/  got: /' | head -30
  fi
}
hasnt() { # <desc> <regex> <text>
  if printf '%s\n' "$3" | grep -qE -- "$2"; then
    fail "$1"
    echo "  unexpected: $2"
  else pass "$1"; fi
}

# task <name>: a Lane task at $WORK/<name>/tasks/proj--t.md with a stage log of
# three moves, the second made from Jet's shell, and an XDG state dir.
task() {
  T="$WORK/$1/tasks/proj--t.md"
  D="$WORK/$1/tasks/dossiers/proj--t"
  STATE="$WORK/$1/state"
  mkdir -p "$D/summary" "$STATE/wb"
  cat >"$T" <<'EOF'
---
track: lane
stage: build
---
# T

## Findings

- fixed | 5d6e7f8 | Arm path ignores a missing definition | U2
- fixed | 6e7f809 | Wrong log path | U3
- known-gap | - | The picker lags by a second | R4
EOF
  printf '%s\t%s\t%s\t%s\t%s\n' \
    2026-12-12T10:00:00+0000 lane intake plan s1 \
    2026-12-12T10:30:00+0000 lane plan plan-approved "" \
    2026-12-12T12:00:00+0000 lane plan-approved build s2 >"$D/summary/stages.log"
  {
    echo '2026-12-12T12:00:05+0000 wbc event=restarted stem=proj--t id=a state=restarted reason="the fresh Claude picked up the save" track=lane stage=build'
    echo '2026-12-12T12:00:01+0000 wbc event=armed stem=proj--t id=a state=armed reason="x" track=lane stage=plan-approved'
    echo '2026-12-12T12:00:05+0000 wbc event=restarted stem=proj--other id=b state=restarted reason="x" track=lane stage=build'
  } >"$STATE/wb/continue.log"
}
run() { OUT="$(XDG_STATE_HOME="$STATE" WB_RETRO_NOW=2026-12-12T13:00:00+0000 python3 "$TOOL" "$T" 2>&1)"; }

task base
run
has "per-stage time: plan took 30 minutes" '^- plan: 30m' "$OUT"
has "per-stage time: plan-approved took 1h 30m" '^- plan-approved: 1h 30m' "$OUT"
has "the open stage counts up to now, marked so" '^- build: 1h 0m \(so far\), 1 restart' "$OUT"
hasnt "a stage with no restart shows none" '^- plan: .*restart' "$OUT"
hasnt "another task's restart is not counted" '2 restarts' "$OUT"
has "restarts total" '^Restarts: 1$' "$OUT"
has "Jet's move from his shell is an override" '^- 2026-12-12 10:30: plan -> plan-approved$' "$OUT"
has "one override" '^Jet.s overrides: 1$' "$OUT"
has "findings by outcome" '^- fixed: 2$' "$OUT"
has "  and the known gap" '^- known-gap: 1$' "$OUT"
has "no friction says so" 'No friction notes in the dossier' "$OUT"

task friction
mkdir -p "$D/friction"
printf -- '---\ntime: 2026-12-12T10:10:00+0000\nstage: plan\nkind: misled\n---\n# The plan note names an old flag\n' >"$D/friction/2026-12-12-1010-old-flag.md"
printf -- '---\ntime: 2026-12-12T12:10:00+0000\nstage: build\nkind: spun\n---\n# Reran the suite three times\n' >"$D/friction/2026-12-12-1210-reran.md"
printf -- '---\ntime: 2026-12-12T12:20:00+0000\nstage: build\nkind: unneeded\n---\n# The haircut found nothing\n' >"$D/friction/2026-12-12-1220-haircut.md"
run
has "friction grouped: a plan heading" '^### plan$' "$OUT"
has "  with its note and kind" '^- misled: The plan note names an old flag$' "$OUT"
has "friction grouped: build has both of its notes" \
  '### build' "$(printf '%s\n' "$OUT" | grep -A3 '^### build$' | grep -c '^- ' | grep -qx 2 && echo '### build')"
hasnt "no 'no friction' line when there are notes" 'No friction notes in the dossier' "$OUT"

[ "$FAIL" = 0 ] && echo "ALL PASS" || {
  echo "FAILURES"
  exit 1
}
