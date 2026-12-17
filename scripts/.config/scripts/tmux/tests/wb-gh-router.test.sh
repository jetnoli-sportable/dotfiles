#!/usr/bin/env bash
# Tests that wb's PR lookups (wb_pr_merge_status, wb_branch_has_open_pr) run
# the gh router stowed beside wb.sh by path, not whatever gh is on PATH: the
# tmux server's PATH can predate the router's PATH entry.
# Run: bash scripts/.config/scripts/tmux/tests/wb-gh-router.test.sh
set -uo pipefail
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)

WB="${WB:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/wb.sh}"
T="$(mktemp -d -t wb-gh-router.XXXXXX)"
trap 'rm -rf "$T"' EXIT

fail=0
check() { # <expected> <label> <actual>
  if [ "$3" = "$1" ]; then echo "ok   - $2"; else
    echo "FAIL - $2: expected [$1], got [$3]"
    fail=1
  fi
}

# shellcheck disable=SC1090
source "$WB"
set +e

mkdir -p "$T/dir/gh-bin" "$T/poison" "$T/repo"
cat >"$T/dir/gh-bin/gh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$PWD" "\$@" >"$T/router-args"
case " \$* " in *" --state merged "*) echo '[{"number":7}]' ;; *) echo '[]' ;; esac
EOF
printf '#!/usr/bin/env bash\necho "PATH gh ran" >&2; exit 1\n' >"$T/poison/gh"
chmod +x "$T/dir/gh-bin/gh" "$T/poison/gh"
SCRIPT_DIR="$T/dir"
PATH="$T/poison:$PATH"

check merged 'merge status comes from the router beside wb.sh' "$(wb_pr_merge_status "$T/repo" feat/x)"
check "$(printf '%s\n' "$T/repo" pr list --head feat/x --state merged --json number)" \
  'router ran in the repo with the PR-list arguments' "$(cat "$T/router-args" 2>/dev/null)"
wb_branch_has_open_pr "$T/repo" feat/x 2>/dev/null
check 1 'open-PR check reads the router answer (none open)' "$?"

[ "$fail" -eq 0 ] && echo "ALL PASS" || {
  echo "SOME FAILED"
  exit 1
}
