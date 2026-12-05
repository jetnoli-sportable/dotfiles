#!/usr/bin/env bash
# Seed the machine-local config files that dotfiles' tracked config reads but
# never tracks (identity, work aliases, work plugin key). Copies each missing
# file from local-templates/; never touches one that already exists.
# Idempotent: a second run prints nothing to do.
set -euo pipefail

templates="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/local-templates"

# <template> <destination> <what to fill in>
seeds=(
  "gitconfig.local|$HOME/.gitconfig.local|git identity ([user] name, email): until it's set, git refuses to commit or guesses an identity"
  "zshrc.local|$HOME/.zshrc.local|machine-local aliases and PATH tweaks (optional)"
  "tmux-local.conf|$HOME/.config/tmux/local.conf|machine-local tmux binds (optional)"
  "work-format-plugin|$HOME/.config/dotfiles/work-format-plugin|work plugin key <plugin>@<marketplace> (optional)"
)

created=0
for seed in "${seeds[@]}"; do
  IFS='|' read -r src dest note <<<"$seed"
  { [ -e "$dest" ] || [ -L "$dest" ]; } && continue
  mkdir -p "$(dirname "$dest")"
  cp "$templates/$src" "$dest"
  [ "$created" = 0 ] && echo "local-config: created from templates. Fill in:"
  echo "  $dest — $note"
  created=$((created + 1))
done
[ "$created" = 0 ] && echo "local-config: all local files present, nothing to do."
exit 0
