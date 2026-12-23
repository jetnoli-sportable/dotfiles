#!/usr/bin/env bash
# wb-status-task.sh prints the current session's task state for status-right:
# "<track> · <stage> [· waiting: you] [· #N state]", the track in its own colour. Fake tmux and a stub wb sit
# on PATH, so nothing touches a real tmux server, gh or wb.
# Run: bash scripts/.config/scripts/tmux/tests/wb-status-task.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wb-status-task.sh"
T="$(mktemp -d -t wb-status-task.XXXXXX)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/pr"
# shellcheck disable=SC1091
source "$(dirname "$SCRIPT")/tests/track-store.sh"
track_skill_copy "$T"

cat > "$T/bin/tmux" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_TASK:-}"
EOS
cat > "$T/bin/wb" <<EOS
#!/usr/bin/env bash
echo "\$*" >> "$T/wb.calls"
EOS
chmod +x "$T/bin/tmux" "$T/bin/wb"

mk_task() {
  printf -- '---\nstatus: doing\ntrack: fix\nstage: %s\n---\nbody\n' "$2" > "$1"
}

export PATH="$T/bin:$PATH" WB_TRACKS_DIR="$T/tracks" WB_PR_CACHE_DIR="$T/pr" WB_BIN="$T/bin/wb"
touch "$T/pr/.refresh-stamp"

fail=0
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; fail=1; fi
}

# lit <track> — the track as the segment prints it: Mocha yellow, then the bar's text colour
lit() { printf '#[fg=#f9e2af]%s#[fg=#cdd6f4]' "$1"; }

mk_task "$T/proj--a.md" build
echo '{"number":263,"url":"u","state":"open","checked_at":"2026-12-20T00:00:00Z"}' > "$T/pr/proj--a.json"
check "fix build with open PR" "$(lit fix) · build · #263 ready" "$(FAKE_TASK="$T/proj--a.md" bash "$SCRIPT" s1)"

check "no task prints nothing" "" "$(FAKE_TASK="" bash "$SCRIPT" s1)"

mk_task "$T/proj--b.md" merge
check "stop stage waits on you" "$(lit fix) · merge · waiting: you" "$(FAKE_TASK="$T/proj--b.md" bash "$SCRIPT" s1)"

shown() { FAKE_TASK="$1" WB_STORE_BIN="$2" bash "$SCRIPT" s1 2>"$T/err"; echo "$? $(cat "$T/err")"; }
check "no wb-store: no error, no waiting mark" "$(lit fix) · merge"$'\n0 ' "$(shown "$T/proj--b.md" "$T/bin/none")"
printf '#!/bin/sh\necho "Error: unknown command" >&2\nexit 1\n' > "$T/bin/old-store"; chmod +x "$T/bin/old-store"
check "a wb-store with no track command: the same" "$(lit fix) · merge"$'\n0 ' "$(shown "$T/proj--b.md" "$T/bin/old-store")"
sed -i 's/^kind: stop$/&\nreplaces: ship/' "$T/stages/merge.md"
mk_task "$T/proj--c.md" ship
check "an old id of a stop stage waits on you" "$(lit fix) · ship · waiting: you" "$(FAKE_TASK="$T/proj--c.md" bash "$SCRIPT" s1)"
printf -- '---\ntrack: --help\nstage: merge\n---\n' > "$T/proj--d.md"
check "a track that reads as an option" "$(lit --help) · merge" "$(FAKE_TASK="$T/proj--d.md" bash "$SCRIPT" s1)"
printf -- '---\ntrack: a#[fg=red]\nstage: b#{pid}\n---\n' > "$T/proj--e.md"
check "a # in the track or the stage prints as a #, never as a tmux format" "$(lit 'a##[fg=red]') · b##{pid}" "$(FAKE_TASK="$T/proj--e.md" bash "$SCRIPT" s1)"

touch -d '10 minutes ago' "$T/pr/.refresh-stamp"
rm -f "$T/wb.calls"
FAKE_TASK="$T/proj--b.md" bash "$SCRIPT" s1 >/dev/null
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$T/wb.calls" ] && break; sleep 0.2; done
check "due refresh runs wb ls --refresh-prs" "ls --refresh-prs" "$(cat "$T/wb.calls" 2>/dev/null)"
age=$(( $(date +%s) - $(stat -c %Y "$T/pr/.refresh-stamp") ))
check "stamp updated" "1" "$([ "$age" -lt 60 ] && echo 1 || echo 0)"

rm -f "$T/wb.calls"
FAKE_TASK="$T/proj--b.md" bash "$SCRIPT" s1 >/dev/null
sleep 0.5
check "fresh stamp starts nothing" "no" "$([ -e "$T/wb.calls" ] && echo yes || echo no)"

exit "$fail"
