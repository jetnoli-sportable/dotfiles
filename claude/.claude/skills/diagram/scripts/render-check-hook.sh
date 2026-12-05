#!/usr/bin/env bash
# PostToolUse hook (Write|Edit|MultiEdit): when an agent writes an HTML page or
# an SVG file that holds a diagram, render each diagram with render-check.sh
# and tell the agent where the PNGs are, so it looks before showing the page.
# Most diagrams are drawn outside /diagram, so the check can't live only there.
#
# A diagram is an <svg> with a <text> in it; icons have none. At most three
# per file are rendered. Never blocks: every path exits 0. No renderer
# installed stays quiet, since /diagram already says how to install one.
# Renders are cached by the diagram's hash, so an edit that leaves a diagram
# unchanged says nothing.
# Known gaps: a nested <svg> before the first <text>, ancestor-scoped or linked
# CSS, <foreignObject>-only labels, a race with format-on-edit-hook.sh, slow
# regex on many unclosed <svg> tags, and one cache shared by all sessions.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0
command -v python3 >/dev/null 2>&1 || exit 0

file="$(jq -r '.tool_input.file_path // empty' 2>/dev/null)" || exit 0
[ -n "$file" ] && [ -f "$file" ] || exit 0
case "$file" in
  *.html | *.htm | *.svg) ;;
  *) exit 0 ;;
esac
grep -q '<svg' "$file" 2>/dev/null || exit 0

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
out="${XDG_CACHE_HOME:-$HOME/.cache}/render-check-hook"
mkdir -p "$out" || exit 0
find "$out" -type f -mtime +7 -delete 2>/dev/null

mapfile -t svgs < <(python3 -I - "$file" "$out" <<'PY'
import hashlib, os, re, sys
src, out = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8", errors="replace").read()
# A page styles its diagram's classes from its own <style>, so the cut-out
# SVG carries those blocks; without them every box renders solid black.
styles = "".join(re.findall(r"<style\b.*?</style\s*>", text, re.S | re.I)) if not src.endswith(".svg") else ""
n = 0
for m in re.finditer(r"<svg\b.*?</svg\s*>", text, re.S | re.I):
    svg = m.group(0)
    if "<text" not in svg:
        continue
    n += 1
    if styles:
        svg = re.sub(r"(<svg\b[^>]*>)", lambda t: t.group(1) + styles, svg, count=1)
    path = f"{out}/{hashlib.sha256(svg.encode()).hexdigest()[:16]}.svg"
    if not os.path.exists(path[:-4] + ".check.png"):
        with open(path, "w", encoding="utf-8") as f:
            f.write(svg)
        print(path)
    if n == 3:
        break
PY
)

pngs=()
fails=()
for svg in "${svgs[@]}"; do
  rc=0
  msg="$(bash "$here/render-check.sh" "$svg" "$out" 2>&1)" || rc=$?
  case "$rc" in
    0) pngs+=("$msg") ;;
    3) exit 0 ;;
    *) fails+=("$(basename "$svg"): ${msg//$'\n'/ }") ;;
  esac
done
[ "${#pngs[@]}" -gt 0 ] || [ "${#fails[@]}" -gt 0 ] || exit 0

ctx="render-check: $(basename -- "$file") holds ${#pngs[@]} rendered diagram(s)."
if [ "${#pngs[@]}" -gt 0 ]; then
  ctx+=" Read each PNG before showing the page, and fix any label on a line or box, arrow ending short of its box, or text off the edge: ${pngs[*]}"
fi
if [ "${#fails[@]}" -gt 0 ]; then
  ctx+=" Render failed, so say the diagram is unchecked: ${fails[*]}"
fi
jq -n --arg c "$ctx" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $c}}'
exit 0
