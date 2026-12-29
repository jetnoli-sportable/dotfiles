#!/usr/bin/env bash
# Tests for tasks-git-hooks/pre-commit. The scan cases skip without gitleaks.
# Run: bash scripts/.config/scripts/tmux/tests/tasks-precommit-hook.test.sh
set -uo pipefail

HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../tasks-git-hooks" && pwd)"
ROOT="$(mktemp -d -t tasks-precommit.XXXXXX)"
trap 'rm -rf "$ROOT"' EXIT
REPO="$ROOT/store"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null XDG_STATE_HOME="$ROOT/state"
unset GITLEAKS_CONFIG GITLEAKS_CONFIG_TOML
git init -q "$REPO"
git -C "$REPO" config user.name t
git -C "$REPO" config user.email t@t
git -C "$REPO" config core.hooksPath "$HOOKS"

fail=0
check() { # <name> <0 = pass>
  if [ "$2" = 0 ]; then echo "ok   - $1"; else
    echo "FAIL - $1"
    fail=1
  fi
}
commit() { # <file> <content> -- sets out, rc
  printf '%s\n' "$2" >"$REPO/$1"
  git -C "$REPO" add -A
  out="$(git -C "$REPO" commit -m c 2>&1)"
  rc=$?
  git -C "$REPO" reset -q
}

[ -x "$HOOKS/pre-commit" ]
check "hook is executable" $?

mkdir "$ROOT/bin"
for b in git bash env timeout; do ln -s "$(command -v "$b")" "$ROOT/bin/$b"; done
printf 'x\n' >"$REPO/a.md"
git -C "$REPO" add -A
out="$(PATH="$ROOT/bin" git -C "$REPO" commit -m c 2>&1)"
check "no gitleaks: commit goes through" $?
grep -q 'gitleaks not installed' <<<"$out"
check "no gitleaks: says the scan was skipped" $?

if command -v gitleaks >/dev/null; then
  # Generated, so no secret scanner flags this file.
  secret="ghp_$(printf '%s' "$ROOT$RANDOM" | sha256sum | cut -c1-36)"
  commit clean.md 'plain notes'
  check "clean commit goes through" "$rc"
  commit leak.md "token: $secret"
  [ "$rc" -ne 0 ] && grep -q 'leak.md' <<<"$out"
  check "commit adding a secret is blocked, naming the file" $?
  ! grep -q "$secret" <<<"$out"
  check "the secret itself is not printed" $?
  echo '*.md -diff' >"$REPO/.gitattributes"
  commit leak.md "token: $secret"
  [ "$rc" -ne 0 ]
  check "a -diff attribute doesn't hide a secret" $?
  rm "$REPO/.gitattributes"
  git -C "$REPO" config color.ui always
  commit leak.md "token: $secret"
  [ "$rc" -ne 0 ]
  check "coloured diffs don't hide a secret" $?
  git -C "$REPO" config --unset color.ui
  git -C "$REPO" config color.diff always
  commit leak.md "token: $secret"
  [ "$rc" -ne 0 ]
  check "color.diff doesn't hide a secret" $?
  git -C "$REPO" config --unset color.diff
  echo '*.md -diff' >"$ROOT/attributes"
  git -C "$REPO" config core.attributesFile "$ROOT/attributes"
  commit leak.md "token: $secret"
  [ "$rc" -ne 0 ]
  check "a -diff attribute from the user's config doesn't hide a secret" $?
  git -C "$REPO" config --unset core.attributesFile
  printf '[extend]\nuseDefault = true\n[[allowlists]]\nregexes = ["%s"]\n' "$secret" >"$REPO/.gitleaks.toml"
  commit leak.md "token: $secret"
  check "a value on the store's allow-list goes through" "$rc"
  echo 'not toml [' >"$REPO/.gitleaks.toml"
  commit clean.md 'more notes'
  [ "$rc" = 0 ] && grep -q 'secret scan failed' <<<"$out"
  check "broken allow-list: commit goes through with a warning" $?
else
  echo "skip - gitleaks not installed, scan cases not run"
fi

[ "$fail" -eq 0 ] && echo "ALL PASS" || echo "FAILURES"
exit "$fail"
