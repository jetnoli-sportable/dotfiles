#!/usr/bin/env bash
# Tests for setup/local-config.sh, which seeds the machine-local config files
# from templates. Runs under a throwaway HOME; the real one is never touched.
#
# Run: bash scripts/.config/scripts/tmux/tests/local-config.test.sh
set -uo pipefail

SCRIPT="${SCRIPT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/setup/local-config.sh}"
T="$(mktemp -d -t local-config.XXXXXX)"
trap 'rm -rf "$T"' EXIT
fail=0
check() { # <name> <condition-result: 0 pass>
  if [ "$2" = 0 ]; then echo "ok   - $1"; else
    echo "FAIL - $1"
    fail=1
  fi
}
files=(.gitconfig.local .zshrc.local .config/tmux/local.conf .config/dotfiles/work-format-plugin)

# Fresh HOME: all four seeded, each named in the output.
H="$T/fresh"
mkdir -p "$H"
out="$(HOME="$H" "$SCRIPT")"
check "exits 0 on a fresh HOME" $?
for f in "${files[@]}"; do
  [ -s "$H/$f" ]
  check "seeds ~/$f" $?
  [[ "$out" == *"$H/$f"* ]]
  check "names ~/$f in its output" $?
done

# Second run: nothing changes.
before="$(cd "$H" && find . -type f -exec md5sum {} + | sort)"
out="$(HOME="$H" "$SCRIPT")"
after="$(cd "$H" && find . -type f -exec md5sum {} + | sort)"
[ "$before" = "$after" ]
check "second run changes nothing" $?
[[ "$out" == *"nothing to do"* ]]
check "second run says nothing to do" $?

# An existing file (or a dangling link) is left alone; the rest are seeded.
H="$T/partial"
mkdir -p "$H"
echo mine >"$H/.zshrc.local"
ln -s "$T/nowhere" "$H/.gitconfig.local"
HOME="$H" "$SCRIPT" >/dev/null
[ "$(cat "$H/.zshrc.local")" = mine ]
check "keeps an existing file" $?
[ -L "$H/.gitconfig.local" ] && [ ! -e "$T/nowhere" ]
check "keeps a dangling link, writes nothing through it" $?
[ -s "$H/.config/tmux/local.conf" ]
check "still seeds the missing ones" $?

# The seeded git file sets no identity: git must stay loud until it's filled in.
H="$T/fresh"
[ -z "$(HOME="$H" GIT_CONFIG_NOSYSTEM=1 git config --file "$H/.gitconfig.local" --get user.email)" ]
check "git template sets no identity" $?

exit "$fail"
