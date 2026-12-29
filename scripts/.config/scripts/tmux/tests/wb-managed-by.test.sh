#!/usr/bin/env bash
# Tests for `managed_by:`: who `wb new` records as a task's manager, moving a
# lane with `wb set`, and the line `wb done` prints for a manager's open lanes.
# Real wb.sh, wb-store, git and tmux (a private socket) over a made-up store.
# Needs a wb-store whose list has managers; for one not installed yet:
#   WB_STORE_BIN=/path/to/wb-store bash wb-managed-by.test.sh
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WB="$SELF_DIR/wb.sh"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/track-store.sh"
FIX="$(mktemp -d -t wb-managed-by.XXXXXX)"
SOCK="wb-managed-by-$$"
REAL_TMUX="$(command -v tmux)"
trap '"$REAL_TMUX" -L "$SOCK" kill-server 2>/dev/null; rm -rf "${FIX:?}"' EXIT

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR/proj" "$TASKS_DIR" "$FIX/bin"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ID WB_TRACKS_DIR

fail=0
assert() { # <desc> <expected-regex> <actual>
  if grep -qE -- "$2" <<<"$3"; then echo "ok   - $1"
  else echo "FAIL - $1"; echo "       expected match: $2"; echo "       got: $(head -8 <<<"$3")"; fail=1; fi
}
refute() { # <desc> <regex that must NOT match> <actual>
  if grep -qE -- "$2" <<<"$3"; then echo "FAIL - $1"; echo "       unexpected match: $2"; echo "       got: $(head -8 <<<"$3")"; fail=1
  else echo "ok   - $1"; fi
}
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"; else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}

# mk <slug> <status> [<frontmatter line>...]
mk() {
  local slug="$1" status="$2"; shift 2
  { printf -- '---\nstatus: %s\nrepo: proj\nbranch:\nworktree:\n' "$status"
    [ $# -eq 0 ] || printf '%s\n' "$@"
    printf -- '---\n# %s\n\n## Plan\n' "$slug"; } >"$TASKS_DIR/proj--$slug.md"
}
manager() { sed -n 's/^managed_by: *//p' "$TASKS_DIR/proj--$1.md"; }
status() { sed -n 's/^status: *//p' "$TASKS_DIR/proj--$1.md"; }

mk probe doing
if ! "$WB_STORE_BIN" --store "$TASKS_DIR" --json list 2>/dev/null | jq -e '.tasks[0] | has("managers")' >/dev/null; then
  echo "FAIL - $WB_STORE_BIN lists no managers: pull ~/code/wb-store and rebuild it (wb-store.sh --bin-path), or set WB_STORE_BIN to a build that does" >&2
  exit 1
fi
rm "$TASKS_DIR/proj--probe.md"

# Focusing a session does nothing here: there is no client to switch.
cat >"$FIX/bin/tmux" <<STUB
#!/usr/bin/env bash
case "\${1:-}" in attach|switch-client) exit 0 ;; esac
exec "$REAL_TMUX" -L "$SOCK" "\$@"
STUB
chmod +x "$FIX/bin/tmux"
export PATH="$FIX/bin:$PATH"
# shellcheck disable=SC1091
source "$SELF_DIR/tests/as-jet.sh"
# shellcheck disable=SC2034 # read by as_jet
AS_JET_DIR="$FIX"
make_fakeclaude "$FIX/bin"
export WB_CLAUDE_COMM=fakeclaude

git init -q "$CODE_DIR/proj"
git -C "$CODE_DIR/proj" commit -q --allow-empty -m init
printf -- '---\nstatus: planned\nrepo:\nbranch:\nworktree:\nparent:\ntags: []\ncreated:\nclosed:\n---\n# Title\n\n## Plan\n' >"$TASKS_DIR/TEMPLATE.md"

mk top doing 'tags: [coordinator]'
mk lane doing 'managed_by: proj--top'
mk other-top doing 'tags: [coordinator]'
mk other-lane doing 'managed_by: proj--other-top'
mk solo doing
declare -A PANE
for s in lane solo; do
  tmux new-session -d -s "proj--$s" -c "$CODE_DIR/proj"
  tmux set-option -t "=proj--$s:" @task "$TASKS_DIR/proj--$s.md"
  PANE[$s]="$(tmux display-message -p -t "=proj--$s:" '#{pane_id}')"
done

# jet <slug> <wb args>... — wb from the pane of <slug>'s session, run by Jet;
# agent — the same with a Claude process above it. Both set OUT, ERR and RC.
jet() { local s="$1"; shift; from_pane "$s" bash "$WB" "$@"; }
agent() { local s="$1"; shift; from_pane "$s" "$FIX/bin/fakeclaude" bash "$WB" "$@"; }
from_pane() {
  local pane="${PANE[$1]}"; shift
  as_jet env TMUX_PANE="$pane" "$@" >"$FIX/out" 2>"$FIX/err"
  RC=$? OUT="$(cat "$FIX/out")" ERR="$(cat "$FIX/err")"
}

echo "# create"
agent lane new --planned proj c-planned
assert_eq "an agent in a tree plans a task: it is the manager" proj--lane "$(manager c-planned)"
assert_eq "  and stdout is only the path" "$TASKS_DIR/proj--c-planned.md" "$OUT"
agent lane new --prospective proj c-parked
assert_eq "  parks one" proj--lane "$(manager c-parked)"
agent lane new proj c-started
assert_eq "  starts one" "0 proj--lane" "$RC $(manager c-started)"
agent lane new --planned --parent proj--other-top proj c-parent
assert_eq "  creates one under another tree's parent" proj--lane "$(manager c-parent)"
assert_eq "  and the field sits beside parent:" "managed_by: proj--lane" "$(grep -A1 '^parent:' "$TASKS_DIR/proj--c-parent.md" | tail -n 1)"
agent solo new --planned proj n-planned
agent solo new --prospective proj n-parked
agent solo new proj n-started
assert_eq "an agent in no tree creates the same three" "planned prospective doing" "$(status n-planned) $(status n-parked) $(status n-started)"
refute "  with no manager" managed_by "$(cat "$TASKS_DIR"/proj--n-*.md)"

echo "# Jet's shell"
jet lane new --planned proj j-planned
jet lane new --prospective proj j-parked
jet lane new proj j-started
assert_eq "Jet's shell in the lane's session creates the same three" "planned prospective doing" "$(status j-planned) $(status j-parked) $(status j-started)"
refute "  with no manager" managed_by "$(cat "$TASKS_DIR"/proj--j-*.md)"
mk j-first planned 'managed_by: proj--other-lane'
jet lane new proj j-first
assert_eq "  and a first start keeps the old manager" "doing proj--other-lane" "$(status j-first) $(manager j-first)"

echo "# first start"
mk f-parked prospective 'managed_by: proj--other-lane'
agent lane new --planned proj f-parked
assert_eq "planning a task that exists keeps its manager" proj--other-lane "$(manager f-parked)"
agent lane new proj f-parked
assert_eq "an agent starts a task another lane parked: the manager changes" "doing proj--lane" "$(status f-parked) $(manager f-parked)"
assert "  old and new on stderr" "proj--f-parked.*proj--other-lane -> proj--lane" "$ERR"
refute "  not on stdout" "proj--other-lane" "$OUT"
mk f-resumed planned 'parent: proj--other-top'
sed -i 's/^branch:$/branch: f-resumed/' "$TASKS_DIR/proj--f-resumed.md"
agent lane resume proj--f-resumed
assert_eq "wb resume is a first start too" "doing proj--lane" "$(status f-resumed) $(manager f-resumed)"
assert "  and names the parent it leaves" "proj--other-top -> proj--lane" "$ERR"

echo "# under way"
for st in doing review paused; do
  mk "u-$st" "$st" 'managed_by: proj--other-lane'
  agent lane new proj "u-$st"
  assert_eq "a $st task in another tree keeps its manager" proj--other-lane "$(manager "u-$st")"
  mk "a-$st" "$st"
  agent lane new proj "a-$st"
  assert_eq "a $st task in no tree is adopted" proj--lane "$(manager "a-$st")"
done
mk boss planned
mk top doing 'tags: [coordinator]' 'managed_by: proj--boss'
agent lane new proj boss
assert_eq "a start that would make a loop writes no manager" "0 doing " "$RC $(status boss) $(manager boss)"
assert "  and says so" "proj--boss.*loop" "$ERR"
mk top doing 'tags: [coordinator]'

echo "# set"
wb_set() { ERR="$(bash "$WB" set "$@" 2>&1)"; RC=$?; }
wb_set proj--lane managed_by proj--other-top
assert_eq "wb set moves a lane whose session is live" "0 proj--other-top" "$RC $(manager lane)"
wb_set proj--lane managed_by --unset
assert_eq "  --unset clears it" "0 " "$RC $(manager lane)"
wb_set proj--lane managed_by proj--top
wb_set proj--lane managed_by proj--lane
assert_eq "the task itself is refused" "1 proj--top" "$RC $(manager lane)"
assert "  by name" "cannot be the task itself" "$ERR"
wb_set proj--lane managed_by proj--nope
assert_eq "a missing task is refused" "1 proj--top" "$RC $(manager lane)"
assert "  by name" "proj--nope.*no matching task file" "$ERR"
wb_set proj--top managed_by proj--lane
assert_eq "a loop is refused" "1 " "$RC $(manager top)"
assert "  by name" "loop" "$ERR"

echo "# wb ls"
mk dep doing 'managed_by: proj--lane' 'depends_on: proj--solo'
assert_eq "wb ls --json carries managed_by, managers, tree and deps" \
  '["proj--lane",["proj--lane","proj--top"],"proj--top","proj--solo"]' \
  "$(bash "$WB" ls --json 2>/dev/null | jq -c '.tasks[] | select(.stem == "proj--dep") | [.managed_by, .managers, .tree, .deps[0].stem]')"

echo "# done"
wb_done() { OUT="$(bash "$WB" "done" "$1" 2>&1)"; RC=$?; }
mk d-top doing 'tags: [coordinator]'
mk d-mid doing 'managed_by: proj--d-top'
mk d-low doing 'managed_by: proj--d-mid'
mk d-lane doing 'managed_by: proj--d-low'
mk d-planned planned 'managed_by: proj--d-low'
mk d-closed "done" 'managed_by: proj--d-low'
wb_done proj--d-mid
assert_eq "wb done on a manager: exit 0" "0 done" "$RC $(status d-mid)"
assert "  its open lane shows under the manager above" "^wb done: 1 open lane.*proj--d-mid.*under proj--d-top\$" "$OUT"
wb_done proj--d-low
assert "a finished manager above is skipped" "^wb done: 2 open lane.*proj--d-low.*under proj--d-top\$" "$OUT"
wb_done proj--d-top
refute "a coordinator with no open lane of its own: no line" "open lane" "$OUT"
mk e-top doing 'tags: [coordinator]'
mk e-lane doing 'managed_by: proj--e-top'
wb_done proj--e-top
assert "a top coordinator keeps its lanes" "^wb done: 1 open lane.*still show under proj--e-top in the coordinator list" "$OUT"
mk e-sub doing 'managed_by: proj--e-lane'
wb_done proj--e-lane
assert "  also once it is done itself" "^wb done: 1 open lane.*proj--e-lane.*under proj--e-top\$" "$OUT"
mk g-solo doing
mk g-lane doing 'managed_by: proj--g-solo'
wb_done proj--g-solo
assert "in no tree: the lanes show under No coordinator" '^wb done: 1 open lane.*proj--g-solo.*under "No coordinator"' "$OUT"
mk i-mid doing 'managed_by: proj--g-solo'
mk i-low doing 'parent: proj--i-mid'
wb_done proj--i-mid
assert "  also a lane attached by parent:" '^wb done: 1 open lane.*proj--i-mid.*under "No coordinator"' "$OUT"
wb_done proj--g-lane
refute "a task that manages nothing: no line" "open lane" "$OUT"
mk h-parent doing
mk h-child doing 'parent: proj--h-parent'
wb_done proj--h-parent
refute "a plain parent in no tree: no line" "open lane" "$OUT"

echo "# old store"
cat >"$FIX/bin/old-store" <<STUB
#!/usr/bin/env bash
echo "\$*" >>"$FIX/store-calls"
"$WB_STORE_BIN" "\$@" | jq 'del(.tasks[].managers)'
STUB
chmod +x "$FIX/bin/old-store"
mk o-mid doing 'managed_by: proj--top'
mk o-lane doing 'managed_by: proj--o-mid'
for bin in old-store no-store; do
  export WB_STORE_BIN="$FIX/bin/$bin"
  agent lane new --planned proj "p-$bin"
  assert_eq "$bin: wb new --planned still creates the task" "0 $TASKS_DIR/proj--p-$bin.md planned " "$RC $OUT $(status "p-$bin") $(manager "p-$bin")"
  assert "  and warns" "^wb new: warning: .*managers" "$ERR"
  agent lane new proj "s-$bin"
  assert_eq "  wb new still starts one" "0 doing " "$RC $(status "s-$bin") $(manager "s-$bin")"
  assert "  and warns" "^wb new: warning: .*managers" "$ERR"
  wb_set proj--lane managed_by proj--other-top
  assert_eq "  wb set managed_by refuses" "1 proj--top" "$RC $(manager lane)"
  assert "  and says why" "managers" "$ERR"
  mk o-mid doing 'managed_by: proj--top'
  wb_done proj--o-mid
  assert_eq "  wb done on a manager still closes it" "0 done" "$RC $(status o-mid)"
  refute "  with no line" "open lane" "$OUT"
done
rm -f "$FIX/store-calls"
export WB_STORE_BIN="$FIX/bin/old-store"
jet lane new --planned proj quiet-jet
refute "Jet's shell gets no warning" "managers" "$ERR"
as_jet "$FIX/bin/fakeclaude" bash "$WB" new --planned proj quiet-pane >"$FIX/out" 2>"$FIX/err"
refute "  nor does an agent with no pane" "managers" "$(cat "$FIX/err")"
assert_eq "  and neither lists the store" "planned planned no" "$(status quiet-jet) $(status quiet-pane) $([ -e "$FIX/store-calls" ] && echo yes || echo no)"

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
