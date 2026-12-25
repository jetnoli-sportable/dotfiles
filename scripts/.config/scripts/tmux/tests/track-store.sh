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

track_skill_copy() {
  local skill; skill="$(dirname "${BASH_SOURCE[0]}")/../../../../../claude/.claude/skills/track"
  mkdir -p "$1" && cp -R "$skill/tracks" "$skill/stages" "$skill/shared.md" "$1/"
}

# track_def <dir> <name> <cap> <stage>... — write a made-up track into <dir>,
# read with WB_TRACKS_DIR=<dir>/tracks. A stage is "<id> <kind> [<commands>]",
# which writes its file with no other fact, or a bare "<id>", which uses the
# stage file <dir> already has.
track_def() {
  local dir="$1" name="$2" cap="$3" s id kind cmds; shift 3
  mkdir -p "$dir/tracks" "$dir/stages"
  [ -e "$dir/shared.md" ] || printf '# Shared\n\n## Permissions\n\n## Stop conditions\n\n## Turn endings\n' >"$dir/shared.md"
  printf '# %s\n\n## Settings\n\ncap: %s\n\n## Stages\n\n' "$name" "$cap" >"$dir/tracks/$name.md"
  for s in "$@"; do
    read -r id kind cmds <<<"$s"
    printf -- '- %s\n' "$id" >>"$dir/tracks/$name.md"
    [ -n "$kind" ] || continue
    printf '# %s\n\n## Settings\n\nkind: %s\n%s' "$id" "$kind" "${cmds:+commands: $cmds
}" >"$dir/stages/$id.md"
  done
}

# track_def_stack <dir> — the track the wb continue suites restart along, in a
# <dir> that track_skill_copy filled.
track_def_stack() {
  track_def "$1" stack none plan-approved build 'draft-prs auto' 'haircut auto /haircut' \
    'review auto /ce-code-review, /track' 'fix-findings auto /track' 'fix-now auto /track' \
    'cut-stack auto /track' 'summary auto /track' jet-review fix-rebase merge
}
