#!/usr/bin/env bash
# wb-status-task.sh prints the current session's task state for status-right:
# "<track> · <stage> [· waiting: you] [· #N state]". Fake tmux and a stub wb sit
# on PATH, so nothing touches a real tmux server, gh or wb.
# Run: bash scripts/.config/scripts/tmux/tests/wb-status-task.test.sh
set -uo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wb-status-task.sh"
T="$(mktemp -d -t wb-status-task.XXXXXX)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/tracks" "$T/pr"

# fake tmux: `display-message -p -t S '#{@task}'` prints $FAKE_TASK
cat > "$T/bin/tmux" <<'EOS'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_TASK:-}"
EOS
# stub wb records its args
cat > "$T/bin/wb" <<EOS
#!/usr/bin/env bash
echo "\$*" >> "$T/wb.calls"
EOS
chmod +x "$T/bin/tmux" "$T/bin/wb"

cat > "$T/tracks/fix.md" <<'EOS'
# fix
## Stages

- build | auto | /ce-work
- merge | stop

## Permissions
EOS

mk_task() { # <file> <stage>
  printf -- '---\nstatus: doing\ntrack: fix\nstage: %s\n---\nbody\n' "$2" > "$1"
}

export PATH="$T/bin:$PATH" WB_TRACKS_DIR="$T/tracks" WB_PR_CACHE_DIR="$T/pr" WB_BIN="$T/bin/wb"
touch "$T/pr/.refresh-stamp"   # fresh stamp unless a test says otherwise

fail=0
check() { # <name> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$2] got [$3]"; fail=1; fi
}

mk_task "$T/proj--a.md" build
echo '{"number":263,"url":"u","state":"open","checked_at":"2026-12-20T00:00:00Z"}' > "$T/pr/proj--a.json"
check "fix build with open PR" "fix · build · #263 ready" "$(FAKE_TASK="$T/proj--a.md" bash "$SCRIPT" s1)"

check "no task prints nothing" "" "$(FAKE_TASK="" bash "$SCRIPT" s1)"

mk_task "$T/proj--b.md" merge
check "stop stage waits on you" "fix · merge · waiting: you" "$(FAKE_TASK="$T/proj--b.md" bash "$SCRIPT" s1)"

# refresh: stale stamp starts wb in the background and re-stamps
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
