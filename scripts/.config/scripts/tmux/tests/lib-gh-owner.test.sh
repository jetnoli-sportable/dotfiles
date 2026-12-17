#!/usr/bin/env bash
# Tests for lib-gh-owner.sh: which GitHub owner a gh command acts on, and what
# the owner file says about that owner. The gh router and the guard both read
# owners through it.
set -uo pipefail
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
unset GH_REPO

LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/lib-gh-owner.sh"
# shellcheck source=../lib-gh-owner.sh
. "$LIB" || {
  echo "FAIL - cannot source $LIB"
  exit 1
}

TMP="$(mktemp -d -t lib-gh-owner.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
export GH_ROUTER_OWNERS="$TMP/owners"
cat >"$GH_ROUTER_OWNERS" <<'EOF'
# comment
mine     keyring:personal own
Second   keyring:second   own
workorg  default
EOF
git init -q -b main "$TMP/repo"
git -C "$TMP/repo" remote add origin git@github.com:Origin-Owner/repo.git
git -C "$TMP/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$TMP/repo" worktree add -q "$TMP/wt" -b wt
git init -q -b main "$TMP/noremote"
mkdir -p "$TMP/plain"

fail=0
check() { # <expected> <label> <actual>
  if [ "$3" = "$1" ]; then echo "ok   - $2 -> [$1]"; else
    echo "FAIL - $2: expected [$1], got [$3]"
    fail=1
  fi
}
owner() { # <dir> <gh args...>
  local d="$1"
  shift
  (cd "$d" && gh_owner "$@")
}

# --- repo flag, every spelling ---------------------------------------------
check o '-R o/r' "$(owner "$TMP/plain" pr merge 1 -R o/r)"
check o '-Ro/r' "$(owner "$TMP/plain" pr merge 1 -Ro/r)"
check o '--repo o/r' "$(owner "$TMP/plain" pr merge --repo o/r 1)"
check o '--repo=o/r' "$(owner "$TMP/plain" pr merge --repo=o/r 1)"
check o 'HOST/OWNER/REPO' "$(owner "$TMP/plain" pr view -R github.com/o/r)"
check o 'https URL' "$(owner "$TMP/plain" pr view -R https://github.com/o/r)"
check o 'URL with .git' "$(owner "$TMP/plain" pr view --repo https://github.com/o/r.git)"
check o 'flag beats origin' "$(owner "$TMP/repo" pr merge -R o/r)"
check o 'flag beats GH_REPO' "$(
  GH_REPO=g/r
  export GH_REPO
  owner "$TMP/plain" pr merge -R o/r
)"
check '' 'unreadable -R $X' "$(owner "$TMP/repo" pr merge -R '$X')"
check '' 'unreadable -R x' "$(owner "$TMP/repo" pr merge -R 'x')"
check '' '-R with no value' "$(owner "$TMP/repo" pr merge -R)"
check b 'last -R wins' "$(owner "$TMP/plain" pr merge -R a/r -R b/r)"
check '' '-R after --' "$(owner "$TMP/plain" api -- -R o/r)"

# --- gh api repos/OWNER/... --------------------------------------------------
check o 'api repos/o/r/pulls' "$(owner "$TMP/plain" api repos/o/r/pulls)"
check o 'api /repos/o/r' "$(owner "$TMP/plain" api -X GET /repos/o/r)"
check o 'api repos beats origin' "$(owner "$TMP/repo" api repos/o/r/pulls)"
check '' 'api user' "$(owner "$TMP/plain" api user)"
check o 'api -R beats path' "$(owner "$TMP/plain" api -R o/r repos/x/r)"
check '' 'repos/ outside api' "$(owner "$TMP/plain" pr comment 1 --body repos/o/r)"

# --- GH_REPO -----------------------------------------------------------------
check g 'GH_REPO' "$(
  GH_REPO=g/r
  export GH_REPO
  owner "$TMP/plain" pr merge 1
)"
check g 'GH_REPO beats origin' "$(
  GH_REPO=g/r
  export GH_REPO
  owner "$TMP/repo" pr merge 1
)"
check '' 'GH_REPO unreadable' "$(
  GH_REPO='$R'
  export GH_REPO
  owner "$TMP/repo" pr merge 1
)"

# --- origin remote -----------------------------------------------------------
check Origin-Owner 'origin (ssh)' "$(owner "$TMP/repo" pr merge 1)"
check Origin-Owner 'origin in worktree' "$(owner "$TMP/wt" pr merge 1)"
git -C "$TMP/repo" remote set-url origin https://github.com/Https-Owner/repo.git
check Https-Owner 'origin (https)' "$(owner "$TMP/repo" pr merge 1)"
git -C "$TMP/repo" remote set-url origin ssh://git@github.com/Ssh-Owner/repo
check Ssh-Owner 'origin (ssh://)' "$(owner "$TMP/repo" pr merge 1)"
check '' 'no remote' "$(owner "$TMP/noremote" pr merge 1)"
check '' 'not a repo' "$(owner "$TMP/plain" pr merge 1)"

# --- owner file --------------------------------------------------------------
check 'keyring:personal own' 'entry mine' "$(gh_owner_entry mine)"
check 'keyring:personal own' 'entry MINE (case)' "$(gh_owner_entry MINE)"
check 'keyring:second own' 'entry second' "$(gh_owner_entry second)"
check 'default' 'entry workorg' "$(gh_owner_entry workorg)"
check '' 'entry unlisted' "$(gh_owner_entry stranger)"
check '' 'entry empty owner' "$(gh_owner_entry '')"
gh_owner_is_own mine
check 0 'mine is own' "$?"
gh_owner_is_own MINE
check 0 'MINE is own' "$?"
gh_owner_is_own workorg
check 1 'workorg not own' "$?"
gh_owner_is_own stranger
check 1 'unlisted not own' "$?"
gh_owner_is_own ''
check 1 'empty not own' "$?"
check '' 'missing owner file' "$(GH_ROUTER_OWNERS="$TMP/nope" gh_owner_entry mine)"

[ "$fail" -eq 0 ] && echo "ALL PASS" || {
  echo "SOME FAILED"
  exit 1
}
