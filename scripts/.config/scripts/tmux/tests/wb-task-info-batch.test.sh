#!/usr/bin/env bash
# _wb_task_info_batch must read each field exactly as the per-row reader it
# stands in for during a picker render: branch as wb_read_task, title as
# wb_task_title, parent and created as wb_get_frontmatter. The picker's
# byte-identical output rests on this; the fixtures are the edge cases where
# those readers' rules differ (first vs last wins, frontmatter opening only
# on line 1, inline comments clipped on branch only).
# Run: bash scripts/.config/scripts/tmux/tests/wb-task-info-batch.test.sh
set -uo pipefail

WB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wb.sh"
FIXTURE="$(mktemp -d -t wb-task-info-batch.XXXXXX)"
trap 'rm -rf "$FIXTURE"' EXIT
fail=0

# shellcheck source=/dev/null
source "$WB"

mk() { printf '%b' "$2" >"$FIXTURE/$1.md"; }
mk plain '---\nbranch: feat-x\nparent: meta--p\ncreated: 2026-01-02\n---\n# Plain title\nbody\n'
mk comment '---\nbranch: feat-x  # note\nparent: meta--p  # kept raw\ncreated: 2026-01-02\n---\n# T\n'
mk dupkeys '---\nbranch: first\nparent: p1\ncreated: c1\nbranch: last\nparent: p2\ncreated: c2\n---\n# T\n'
mk title-in-fm '---\n# not a key\nbranch: b\n---\n# Body title\n'
mk no-fm 'intro\n---\nbranch: ignored\n---\n# Late title\n'
mk unterminated '---\nbranch: b\nparent: p\n# Title inside\n'
mk crlf '---\r\nbranch: b\r\n---\r\n# CRLF title\r\n'
mk prefixkeys '---\nbranch_x: no\nbranchy: no\nparents: no\nbranch: yes\n---\n'
mk quoted '---\nbranch: "feat-q"\n---\n# Q\n'
: >"$FIXTURE/empty.md"

declare -A got=()
while IFS= read -r line; do
  got[${line%%$'\t'*}]="${line#*$'\t'}"
done < <(_wb_task_info_batch "$FIXTURE"/*.md)

for f in "$FIXTURE"/*.md; do
  name="$(basename "$f" .md)"
  if [ ! -s "$f" ]; then
    [ -z "${got[$f]+set}" ] && echo "ok   - $name: no row (falls back to the per-row readers)" ||
      {
        echo "FAIL - $name: expected no row, got '${got[$f]}'"
        fail=1
      }
    continue
  fi
  local_wt=()
  wb_tsv_split "$(wb_read_task "$f")" local_wt
  want="${local_wt[3]}"$'\t'"$(wb_task_title "$f")"$'\t'"$(wb_get_frontmatter "$f" parent)"$'\t'"$(wb_get_frontmatter "$f" created)"
  if [ "${got[$f]-<missing>}" = "$want" ]; then
    echo "ok   - $name: matches the per-row readers"
  else
    echo "FAIL - $name"
    echo "       want: $(printf '%q' "$want")"
    echo "       got:  $(printf '%q' "${got[$f]-<missing>}")"
    fail=1
  fi
done

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
