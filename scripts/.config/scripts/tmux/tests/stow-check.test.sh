#!/usr/bin/env bash
# Tests for stow-check.sh — the read-only check that live links in $HOME match
# the dotfiles checkout. Builds a fake home and a fake checkout under a mktemp
# dir, stows into the fake home, then breaks it one way per case. The real
# $HOME and real links are never touched. Needs stow.
#
# Run: bash scripts/.config/scripts/tmux/tests/stow-check.test.sh
# shellcheck disable=SC2329,SC2001  # helpers are called through check
set -uo pipefail

CHECK="${CHECK:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/../stow-check.sh}"
T="$(mktemp -d -t stow-check.XXXXXX)"
trap 'rm -rf "$T"' EXIT
fail=0
N=0

new_fixture() { # sets D (fake checkout) and H (fake home), already stowed clean
  N=$((N + 1))
  D="$T/f$N/dot"
  H="$T/f$N/home"
  mkdir -p "$D/scripts/.config/scripts/tmux" "$D/claude/.claude/skills/s1" "$H"
  # real dirs in the home, so stow links files, as in the real home (no folding)
  mkdir -p "$H/.config/scripts/tmux"
  echo keep >"$H/.config/scripts/keep.sh"
  echo a >"$D/scripts/.config/scripts/a.sh"
  echo b >"$D/scripts/.config/scripts/tmux/b.sh"
  echo s >"$D/claude/.claude/skills/s1/SKILL.md"
  cat >"$D/install.sh" <<'X'
stow -t "$HOME" scripts
stow --no-folding -t "$HOME" claude
X
  (cd "$D" && stow -t "$H" scripts && stow --no-folding -t "$H" claude)
  export HOME="$H" DOTFILES="$D"
}

run() { out="$(bash "$CHECK" "$@" 2>&1)"; rc=$?; }
check() { # check <name> <condition...>
  local name="$1"
  shift
  if "$@"; then echo "PASS - $name"; else
    echo "FAIL - $name"
    echo "$out" | sed 's/^/    /'
    fail=1
  fi
}
rc_is() { [ "$rc" = "$1" ]; }
has() { grep -qF -- "$1" <<<"$out"; }

new_fixture
run
check "clean -> exit 0" rc_is 0
run --quiet
check "clean --quiet -> silent" test -z "$out"

new_fixture
echo n >"$D/scripts/.config/scripts/new.sh"
run
check "unlinked file -> exit 1 and named" rc_is 1
check "unlinked file named" has "new.sh"
run --quiet
check "--quiet still prints a problem" test -n "$out"

new_fixture
mkdir -p "$T/f$N/dot/.worktrees/wt/scripts/.config/scripts"
echo w >"$D/.worktrees/wt/scripts/.config/scripts/a.sh"
rm "$H/.config/scripts/a.sh"
ln -s "$D/.worktrees/wt/scripts/.config/scripts/a.sh" "$H/.config/scripts/a.sh"
run
check "link into .worktrees -> exit 1" rc_is 1
check "worktree link named" has ".worktrees/"

new_fixture
rm "$D/scripts/.config/scripts/tmux/b.sh"
run
check "dangling link -> exit 1" rc_is 1
check "dangling link named" has "Dangling"

new_fixture
rm "$H/.config/scripts/a.sh"
echo real >"$H/.config/scripts/a.sh"
run
check "conflict with a real file -> exit 1" rc_is 1
check "conflict reported" has "onflict"

exit "$fail"
