# shellcheck shell=bash
# track-store.sh — for every suite that reads a track: point wb.sh at a
# wb-store that has the `track` command. Source it before HOME changes.
# WB_STORE_BIN wins, for a build that is not installed yet:
#   WB_STORE_BIN=/path/to/wb-store bash wb-track.test.sh
WB_STORE_BIN="${WB_STORE_BIN:-$HOME/.local/bin/wb-store}"
export WB_STORE_BIN
if ! "$WB_STORE_BIN" track --help >/dev/null 2>&1; then
  echo "FAIL - $WB_STORE_BIN has no track command: pull ~/code/wb-store and rebuild it (wb-store.sh --bin-path), or set WB_STORE_BIN to a build that has one" >&2
  exit 1
fi

# track_skill_copy <dir> — copy the shipped tracks, stages and shared lines into
# <dir>, for a suite that adds its own track. WB_TRACKS_DIR is then <dir>/tracks.
track_skill_copy() {
  local skill; skill="$(dirname "${BASH_SOURCE[0]}")/../../../../../claude/.claude/skills/track"
  mkdir -p "$1" && cp -R "$skill/tracks" "$skill/stages" "$skill/shared.md" "$1/"
}
