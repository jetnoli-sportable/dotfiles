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

# --- a personal-owner repo goes through the real router ----------------------
# The real gh-bin/gh beside wb.sh picks the owner's keyring token, then runs
# the gh it finds further down PATH (a stub that logs every call).
ROUTER_DIR="$(cd "$(dirname "$WB")" && pwd)/gh-bin"
mkdir -p "$T/real" "$T/stub" "$T/mine"
ln -s "$ROUTER_DIR" "$T/real/gh-bin"
cat >"$T/stub/gh" <<EOF
#!/usr/bin/env bash
printf 'token=%s %s\n' "\${GH_TOKEN-<unset>}" "\$*" >>"$T/gh-calls"
[ -e "$T/unresolvable" ] && { echo 'GraphQL: Could not resolve to a Repository with the name x.' >&2; exit 1; }
case " \$* " in *" --state merged "*) echo '[{"number":7}]' ;; *) echo '[]' ;; esac
EOF
cat >"$T/stub/secret-tool" <<'EOF'
#!/usr/bin/env bash
[ "$5" = personal ] && printf tok-personal
EOF
chmod +x "$T/stub/gh" "$T/stub/secret-tool"
printf '%s\n' 'mine keyring:personal own' >"$T/owners"
git init -q -b main "$T/mine"
git -C "$T/mine" remote add origin git@github.com:Mine/r.git
SCRIPT_DIR="$T/real"
export GH_ROUTER_OWNERS="$T/owners"
PATH="$T/stub:$PATH"
unset GH_TOKEN GH_REPO

check merged 'personal-owner repo: merge status through the router' "$(wb_pr_merge_status "$T/mine" feat/x)"
check 'token=tok-personal pr list --head feat/x --state merged --json number' \
  'router handed gh the personal token' "$(cat "$T/gh-calls" 2>/dev/null)"

rm -f "$T/gh-calls"
touch "$T/unresolvable"
check unknown 'a repo the token cannot see reads unknown' "$(wb_pr_merge_status "$T/mine" feat/x)"
check 1 'no second try with another token' "$(wc -l <"$T/gh-calls" | tr -d ' ')"

[ "$fail" -eq 0 ] && echo "ALL PASS" || {
  echo "SOME FAILED"
  exit 1
}
