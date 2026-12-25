#!/usr/bin/env bash
# wb-status-task.sh prints the current session's task state for status-right:
# "<track> · plan ▸ work ▸ review · <stage> [· paused] [· waiting: you] [· #N state]",
# the track and the current phase in their own colours. Fake tmux and a stub wb sit on PATH, so nothing touches a real tmux server, gh or wb.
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

# bar <phase>: the three phases as printed, <phase> highlighted ("" for none).
bar() {
  local hi='#[fg=#cba6f7,bold]' off='#[fg=#7f849c,nobold]' s='plan ▸ work ▸ review'
  [ -z "$1" ] || s="${s/$1/$hi$1$off}"
  printf '#[fg=#7f849c]%s#[fg=#cdd6f4]' "$s"
}
# lit <track> [<phase>]: the track, then the phases.
lit() { printf '#[fg=#f9e2af]%s#[fg=#cdd6f4] · %s' "$1" "$(bar "${2:-}")"; }
seg() { FAKE_TASK="$1" bash "$SCRIPT" s1; }

for f in "$T"/stages/*.md; do
  check "stage $(basename "$f" .md) names one phase" "1 1" \
    "$(grep -c '^phase:' "$f") $(grep -cE '^phase: (plan|work|review)$' "$f")"
done

mk_task "$T/proj--a.md" build
echo '{"number":263,"url":"u","state":"open","checked_at":"2026-12-20T00:00:00Z"}' > "$T/pr/proj--a.json"
check "fix build with open PR" "$(lit fix work) · build · #263 ready" "$(FAKE_TASK="$T/proj--a.md" bash "$SCRIPT" s1)"

check "no task prints nothing" "" "$(FAKE_TASK="" bash "$SCRIPT" s1)"

mk_task "$T/proj--b.md" merge
check "stop stage waits on you" "$(lit fix review) · merge · waiting: you" "$(FAKE_TASK="$T/proj--b.md" bash "$SCRIPT" s1)"

shown() { FAKE_TASK="$1" WB_STORE_BIN="$2" bash "$SCRIPT" s1 2>"$T/err"; echo "$? $(cat "$T/err")"; }
check "no wb-store: no error, no waiting mark" "$(lit fix) · merge"$'\n0 ' "$(shown "$T/proj--b.md" "$T/bin/none")"
printf '#!/bin/sh\necho "Error: unknown command" >&2\nexit 1\n' > "$T/bin/old-store"; chmod +x "$T/bin/old-store"
check "a wb-store with no track command: the same" "$(lit fix) · merge"$'\n0 ' "$(shown "$T/proj--b.md" "$T/bin/old-store")"
sed -i 's/^kind: stop$/&\nreplaces: ship/' "$T/stages/merge.md"
mk_task "$T/proj--c.md" ship
check "an old id of a stop stage waits on you" "$(lit fix review) · ship · waiting: you" "$(FAKE_TASK="$T/proj--c.md" bash "$SCRIPT" s1)"
printf -- '---\ntrack: --help\nstage: merge\n---\n' > "$T/proj--d.md"
check "a track that reads as an option" "$(lit --help) · merge" "$(FAKE_TASK="$T/proj--d.md" bash "$SCRIPT" s1)"
printf -- '---\ntrack: a#[fg=red]\nstage: b#{pid}\n---\n' > "$T/proj--e.md"
check "a # in the track or the stage prints as a #, never as a tmux format" "$(lit 'a##[fg=red]') · b##{pid}" "$(FAKE_TASK="$T/proj--e.md" bash "$SCRIPT" s1)"

printf '#!/usr/bin/env bash\necho x >> "%s"\nexec "%s" "$@"\n' "$T/store.calls" "$WB_STORE_BIN" > "$T/bin/count-store"
chmod +x "$T/bin/count-store"
mk_task "$T/proj--f.md" design-plan
check "design-plan is plan" "$(lit fix plan) · design-plan" "$(WB_STORE_BIN="$T/bin/count-store" seg "$T/proj--f.md")"
check "the phase and the stop mark share one wb-store run" "1" "$(wc -l < "$T/store.calls")"
mk_task "$T/proj--f.md" review
check "an old stage id takes the phase of its replacement" "$(lit fix review) · review" "$(seg "$T/proj--f.md")"
mk_task "$T/proj--f.md" nosuch
check "an unknown stage highlights nothing" "$(lit fix) · nosuch"$'\n0 ' "$(shown "$T/proj--f.md" "$WB_STORE_BIN")"
printf -- '---\nstatus: doing\ntrack: nosuch\nstage: build\n---\n' > "$T/proj--f.md"
check "an unknown track highlights nothing" "$(lit nosuch) · build"$'\n0 ' "$(shown "$T/proj--f.md" "$WB_STORE_BIN")"

for pair in prospective:plan planned:plan doing:work review:review; do
  printf -- '---\nstatus: %s\ntrack:\n---\n' "${pair%:*}" > "$T/proj--g.md"
  check "no track, ${pair%:*} is ${pair#*:}" "$(bar "${pair#*:}")" "$(seg "$T/proj--g.md")"
done
echo '{"number":7,"state":"draft"}' > "$T/pr/proj--g.json"
check "no track: the PR state follows the phases" "$(bar review) · #7 draft" "$(seg "$T/proj--g.md")"

printf -- '---\nstatus: paused\n---\n' > "$T/proj--h.md"
check "paused, no track" "$(bar "") · paused" "$(seg "$T/proj--h.md")"
printf -- '---\nstatus: paused\ntrack: fix\nstage: build\n---\n' > "$T/proj--h.md"
check "paused on a track keeps the stage" "$(lit fix) · build · paused" "$(seg "$T/proj--h.md")"
printf -- '---\nstatus: done\n---\n' > "$T/proj--h.md"
check "done, no track" "" "$(seg "$T/proj--h.md")"
printf -- '---\nstatus: done\ntrack: fix\nstage: merge\n---\n' > "$T/proj--h.md"
check "done at a stop stage prints nothing" "" "$(seg "$T/proj--h.md")"

ln -s "$SCRIPT" "$T/bin/linked.sh"
check "run through a symlink it finds the helper" "$(lit fix work) · build · #263 ready" \
  "$(cd / && FAKE_TASK="$T/proj--a.md" bash "$T/bin/linked.sh" s1)"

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
