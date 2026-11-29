#!/usr/bin/env bash
# Tests for the work-name denylist check in .githooks/pre-commit.
#
# Each case builds a throwaway repo under a mktemp dir, stages a change and
# runs the hook in it. The denylist is a temp file named by $DOTFILES_DENYLIST;
# patterns here are neutral placeholders (example-corp), never real names.
#
# Run: bash scripts/.config/scripts/tmux/tests/precommit-denylist.test.sh
set -uo pipefail

HOOK="${HOOK:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)/.githooks/pre-commit}"
ROOT="$(mktemp -d -t precommit-denylist.XXXXXX)"
trap 'rm -rf "$ROOT"' EXIT

# Run from inside a commit, git exports GIT_DIR, GIT_INDEX_FILE and friends;
# left set, they would send every fixture git call at the real repo.
while read -r v; do unset "$v"; done < <(git rev-parse --local-env-vars)

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
g() { git -c core.hooksPath=/dev/null -c commit.gpgsign=false "$@"; }

fail=0
n=0
# new_repo: fresh repo with one committed file; echoes its path.
new_repo() {
  n=$((n + 1))
  local d="$ROOT/r$n"
  g init -q "$d"
  echo base >"$d/base.txt"
  g -C "$d" add -A
  g -C "$d" commit -q -m base
  echo "$d"
}
DENY="$ROOT/denylist"
printf '%s\n' '# comment line' '' 'example-corp' 'secret-[0-9]+' >"$DENY"

# run_hook <repo> [denylist]: runs the hook; sets $out and $rc.
run_hook() {
  out="$(cd "$1" && DOTFILES_DENYLIST="${2-$DENY}" bash "$HOOK" 2>&1)"
  rc=$?
}
check() { # <name> <want-rc> [grep-pattern]
  if [ "$rc" -ne "$2" ]; then
    echo "FAIL - $1: exit $rc, want $2"
    printf '    %s\n' "${out//$'\n'/$'\n'    }"
    fail=1
  elif [ -n "${3-}" ] && ! grep -qE -e "$3" <<<"$out"; then
    echo "FAIL - $1: output lacks /$3/"
    printf '    %s\n' "${out//$'\n'/$'\n'    }"
    fail=1
  else
    echo "ok - $1"
  fi
}

# 1. absent denylist: one skip line, exit 0
r="$(new_repo)"; echo "mentions Example-Corp" >"$r/a.txt"; g -C "$r" add -A
run_hook "$r" "$ROOT/missing"
check "absent denylist is skipped" 0 'check skipped'

# 2. clean added line passes
r="$(new_repo)"; echo "nothing to see" >"$r/a.txt"; g -C "$r" add -A
run_hook "$r"
check "clean change passes" 0

# 3. added line matching (case-insensitive) blocks and names file, line, pattern
r="$(new_repo)"; echo "   talks to Example-Corp today   " >"$r/a.txt"; g -C "$r" add -A
run_hook "$r"
check "added line match blocks" 1 'a\.txt: talks to Example-Corp today$'
grep -q 'pattern: example-corp' <<<"$out" || { echo "FAIL - pattern not printed"; fail=1; }
grep -q -- '--no-verify' <<<"$out" || { echo "FAIL - escape not named"; fail=1; }

# 4. a match on a line that is not added (already committed) passes
r="$(new_repo)"; echo "example-corp" >"$r/old.txt"; g -C "$r" add -A; g -C "$r" commit -q -m old
echo "fine" >>"$r/old.txt"; g -C "$r" add -A
run_hook "$r"
check "unchanged old match is not rechecked" 0

# 5. removed line does not trigger
r="$(new_repo)"; echo "example-corp" >"$r/old.txt"; g -C "$r" add -A; g -C "$r" commit -q -m old
: >"$r/old.txt"; g -C "$r" add -A
run_hook "$r"
check "removed line passes" 0

# 6. added file path match blocks
r="$(new_repo)"; mkdir -p "$r/docs"; echo ok >"$r/docs/example-corp-notes.md"; g -C "$r" add -A
run_hook "$r"
check "added path match blocks" 1 'file path: docs/example-corp-notes\.md'

# 7. renamed path match blocks
r="$(new_repo)"; g -C "$r" mv base.txt secret-42.txt
run_hook "$r"
check "renamed path match blocks" 1 'file path: secret-42\.txt'

# 8. blank and comment lines are ignored (a comment word must not match)
r="$(new_repo)"; echo "comment line" >"$r/a.txt"; g -C "$r" add -A
run_hook "$r"
check "comment and blank lines ignored" 0

# 9. the +++ header line of a new file is not matched as added content
r="$(new_repo)"; echo "x" >"$r/example-corp.txt"; g -C "$r" add -A
run_hook "$r"
check "path-only match reported as path" 1 'file path: example-corp\.txt'

# 10. a ^ anchor matches the start of the line text, not the tagged record
ANCH="$ROOT/anchor"; printf '%s\n' '^anchored-word' >"$ANCH"
r="$(new_repo)"; printf '%s\n' "mid anchored-word here" >"$r/a.txt"; g -C "$r" add -A
run_hook "$r" "$ANCH"
check "^ pattern does not match mid-line" 0
r="$(new_repo)"; printf '%s\n' "anchored-word at start" >"$r/a.txt"; g -C "$r" add -A
run_hook "$r" "$ANCH"
check "^ pattern matches line start" 1 'a\.txt: anchored-word at start'

# 11. alternation inside a group
ALT="$ROOT/alt"; printf '%s\n' 'zz(alpha|beta)zz' >"$ALT"
r="$(new_repo)"; printf '%s\n' "has zzbetazz inside" >"$r/a.txt"; g -C "$r" add -A
run_hook "$r" "$ALT"
check "alternation pattern matches" 1 'a\.txt: has zzbetazz inside'
r="$(new_repo)"; printf '%s\n' "has zzgammazz inside" >"$r/a.txt"; g -C "$r" add -A
run_hook "$r" "$ALT"
check "alternation pattern ignores others" 0

# 12. a match in the second of two files reports that file
r="$(new_repo)"; echo clean >"$r/a.txt"; echo "uses example-corp" >"$r/b.txt"; g -C "$r" add -A
run_hook "$r"
check "second file's match names the second file" 1 'b\.txt: uses example-corp$'
grep -q 'in a\.txt' <<<"$out" && { echo "FAIL - wrong file named"; fail=1; }

# 13. the file name is not matched against line patterns
r="$(new_repo)"; echo clean >"$r/a.txt"; g -C "$r" add -A
TAG="$ROOT/tag"; printf '%s\n' 'a\.txt.clean' >"$TAG"
run_hook "$r" "$TAG"
check "file name not matched by text pattern" 0

exit "$fail"
