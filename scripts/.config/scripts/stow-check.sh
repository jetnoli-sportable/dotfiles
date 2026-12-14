#!/usr/bin/env bash
# stow-check.sh — read-only check that the live links in $HOME match the main
# dotfiles checkout. Never changes a link. Reports, each with a fix hint:
#   1. links stow would add (a pull added a file nobody re-stowed) or a stow
#      conflict
#   2. live links pointing into a .worktrees/ path
#   3. dangling links
# Exit 0 when clean, 1 when anything is reported. --quiet prints nothing on clean.
#
#   stow-check.sh [--quiet]
# DOTFILES overrides the checkout (default ~/code/dotfiles); HOME the target.
set -uo pipefail

quiet=0
[ "${1:-}" = "--quiet" ] && quiet=1
D="${DOTFILES:-$HOME/code/dotfiles}"
[ -d "$D" ] || { echo "stow-check: no checkout at $D" >&2; exit 2; }
command -v stow >/dev/null || { echo "stow-check: stow not installed" >&2; exit 2; }

# The package list comes from install.sh's stow lines: plain ones, then the
# --no-folding ones.
plain=() nofold=()
while read -r line; do
  read -ra w <<<"$line"
  if [[ " ${w[*]} " == *" --no-folding "* ]]; then
    nofold+=("${w[@]: -1}")
  else
    plain+=("${w[@]:3}")
  fi
done < <(grep -E '^stow ' "$D/install.sh")
[ ${#plain[@]} -gt 0 ] || plain=(zsh git ohmyposh tmux scripts nvim ghostty)

out=""
note() { out+="$1"$'\n'; }

# 1. stow dry runs
missing="" conflict=""
dry() { # dry <stow flags...> -- <pkgs...>
  local o l
  o="$(cd "$D" && stow -n -v "$@" 2>&1)"
  while IFS= read -r l; do
    case "$l" in
    LINK:*) missing+="  ${l#LINK: }"$'\n' ;;
    *"existing target"* | *"would cause conflicts"* | *"cannot stow"* | *"conflict"*) conflict+="  ${l#"${l%%[![:space:]]*}"}"$'\n' ;;
    esac
  done <<<"$o"
}
dry -t "$HOME" "${plain[@]}"
[ ${#nofold[@]} -gt 0 ] && for p in "${nofold[@]}"; do dry --no-folding -t "$HOME" "$p"; done
[ -n "$missing" ] && note "Links stow would add (no live link yet):
$missing  fix: cd $D && stow -t \$HOME ${plain[*]}   (claude, systemd and imagemagick also need --no-folding)"
[ -n "$conflict" ] && note "Stow conflicts:
$conflict  fix: resolve by hand (the existing target is stowed from elsewhere, or is a real file)"

# 2 and 3. scan the dirs and files the packages own
roots=()
for pkg in "${plain[@]}" "${nofold[@]}"; do
  [ -d "$D/$pkg" ] || continue
  for e in "$D/$pkg"/.[!.]* "$D/$pkg"/*; do
    [ -e "$e" ] || continue
    b="${e##*/}"
    case "$b" in
    .config | .claude) for c in "$e"/*; do [ -e "$c" ] && roots+=("$HOME/$b/${c##*/}"); done ;;
    .local) for c in "$e"/bin/*; do [ -e "$c" ] && roots+=("$HOME/.local/bin/${c##*/}"); done ;;
    README.md | skills-lock.json) ;;
    *) roots+=("$HOME/$b") ;;
    esac
  done
done
wt="" dang=""
for r in "${roots[@]}"; do
  [ -e "$r" ] || [ -L "$r" ] || continue
  while IFS= read -r l; do
    t="$(readlink "$l")"
    case "$t" in */.worktrees/*) wt+="  $l -> $t"$'\n' ;; esac
  done < <(find "$r" -type l 2>/dev/null)
  while IFS= read -r l; do dang+="  $l -> $(readlink "$l")"$'\n'; done < <(find "$r" -xtype l 2>/dev/null)
done
[ -n "$wt" ] && note "Live links pointing into a .worktrees/ path:
$wt  fix: cd $D && stow -R -t \$HOME <package> from the main checkout"
[ -n "$dang" ] && note "Dangling links:
$dang  fix: delete each by hand if its file was removed, or re-stow if it moved"

if [ -n "$out" ]; then
  printf '%s' "$out"
  exit 1
fi
[ "$quiet" = 1 ] || echo "stow-check: all links match $D"
exit 0
