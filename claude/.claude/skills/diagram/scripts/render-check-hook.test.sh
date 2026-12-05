#!/usr/bin/env bash
# render-check-hook.test.sh — checks the PostToolUse hook that renders the
# diagrams in a page the agent just wrote: which files and <svg>s it picks,
# that it caps at three, that it stays quiet with no renderer, and that its
# output is the hook JSON naming real PNGs. The render cases need Playwright's
# headless Chromium and are skipped without it.
#
# Run: ./render-check-hook.test.sh
# shellcheck disable=SC2015
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$SCRIPT_DIR/render-check-hook.sh"
WORK="$(mktemp -d)"
FAIL=0
pass() { echo "PASS: $1"; }
fail() {
  echo "FAIL: $1"
  FAIL=1
}
trap 'rm -rf "$WORK"' EXIT

[ -x "$HOOK" ] && pass "hook is executable" || fail "hook is executable"

run() { # <file> [tool] -> stdout of the hook
  jq -n --arg f "$1" --arg t "${2:-Write}" \
    '{hook_event_name: "PostToolUse", tool_name: $t, tool_input: {file_path: $f}}' |
    XDG_CACHE_HOME="$WORK/cache" "$HOOK"
}
DIAGRAM='<svg viewBox="0 0 200 100"><rect x="10" y="10" width="80" height="40" fill="none" stroke="currentColor"/><text x="20" y="35">box</text></svg>'
ICON='<svg viewBox="0 0 16 16"><path d="M0 0h16v16H0z"/></svg>'

printf '<p>no svg</p>\n' >"$WORK/plain.html"
printf '%s\n' "<p>$ICON</p>" >"$WORK/icon.html"
printf '%s\n' "$DIAGRAM" >"$WORK/notes.md"
printf '%s\n' "<p>$ICON</p>" "$DIAGRAM" >"$WORK/one.html"
# Distinct labels, since an identical diagram is a cache hit and stays silent.
for i in 1 2 3 4; do printf '%s\n' "${DIAGRAM/box</box $i<}"; done >"$WORK/four.html"
printf '%s\n' "${DIAGRAM/box</svg box<}" >"$WORK/drawing.svg"
printf '%s\n' '<style>.box{fill:none}</style>' "$DIAGRAM" >"$WORK/styled.html"

for f in plain.html icon.html notes.md missing.html; do
  out="$(run "$WORK/$f")"
  [ -z "$out" ] && pass "$f: silent" || fail "$f: silent (got: $out)"
done

if ! command -v qlmanage >/dev/null 2>&1; then
  out="$(PLAYWRIGHT_BROWSERS_PATH="$WORK/none" run "$WORK/one.html")"
  [ -z "$out" ] && pass "no renderer: silent" || fail "no renderer: silent (got: $out)"
fi

pw=${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}
if command -v qlmanage >/dev/null 2>&1 || ls -d "$pw"/chromium* >/dev/null 2>&1; then
  pngs() { jq -r '.hookSpecificOutput.additionalContext' <<<"$1" | grep -o '[^ ]*\.check\.png'; }
  for case in "one.html Write 1" "four.html Edit 3" "drawing.svg Write 1"; do
    read -r f tool want <<<"$case"
    out="$(run "$WORK/$f" "$tool")"
    [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out" 2>/dev/null)" = PostToolUse ] &&
      pass "$f: hook JSON" || fail "$f: hook JSON (got: $out)"
    n=0
    while read -r p; do [ -s "$p" ] && n=$((n + 1)); done < <(pngs "$out")
    [ "$n" -eq "$want" ] && pass "$f: $want PNG(s) rendered" || fail "$f: $want PNG(s) rendered (got $n)"
  done
  p="$(pngs "$(run "$WORK/styled.html")" | head -1)"
  grep -q '.box{fill:none}' "${p%.check.png}.svg" 2>/dev/null &&
    pass "styled.html: page CSS carried into the SVG" || fail "styled.html: page CSS carried into the SVG"
  out="$(run "$WORK/one.html" Edit)"
  [ -z "$out" ] && pass "unchanged diagram: silent on the next edit" || fail "unchanged diagram: silent on the next edit (got: $out)"
  printf '%s\n' "${DIAGRAM/box</box two<}" >>"$WORK/one.html"
  [ "$(pngs "$(run "$WORK/one.html" Edit)" | wc -l)" -eq 1 ] &&
    pass "changed diagram: only the new one rendered" || fail "changed diagram: only the new one rendered"
else
  echo "SKIP: render cases (no headless Chromium in $pw)"
fi

[ "$FAIL" -eq 0 ] && echo "ALL PASS" || {
  echo "SOME FAILED"
  exit 1
}
