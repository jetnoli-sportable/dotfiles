#!/usr/bin/env bash
# New-machine bootstrap: symlink every stow package into $HOME and restore
# plugin state. Idempotent — safe to re-run after adding a package.
set -euo pipefail
cd "$(dirname "$0")"

command -v stow >/dev/null || sudo apt install -y stow
# The clipboard for tmux and nvim (scripts/.config/scripts/tmux/clipboard.sh).
command -v xclip >/dev/null || sudo apt install -y xclip
# wb-picker-grouping.test.sh checks the picker under both mawk and gawk.
command -v gawk >/dev/null || sudo apt install -y gawk
# Inline images in nvim (snacks.nvim): ImageMagick converts, rsvg-convert
# renders SVG for it (imagemagick/.config/ImageMagick/delegates.xml).
command -v convert >/dev/null && command -v rsvg-convert >/dev/null || \
  sudo apt install -y imagemagick librsvg2-bin

# Posting, the API-client TUI. Pinned below 3: the 3.x beta doesn't run request scripts.
command -v posting >/dev/null || ! command -v uv >/dev/null || uv tool install 'posting<3' || echo "install.sh: posting install failed, continuing" >&2

# gitleaks, for the task store's pre-commit secret scan
# (scripts/.config/scripts/tmux/tasks-git-hooks/pre-commit). Pinned, with the
# checksum from the release page.
install_gitleaks() {
  local v=8.30.1 sum=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb d rc=0
  [ "$(uname -sm)" = "Linux x86_64" ] || return 1
  d="$(mktemp -d)"
  curl -fsSL -o "$d/gitleaks.tar.gz" "https://github.com/gitleaks/gitleaks/releases/download/v$v/gitleaks_${v}_linux_x64.tar.gz" &&
    echo "$sum  $d/gitleaks.tar.gz" | sha256sum -c --quiet - &&
    tar -xzf "$d/gitleaks.tar.gz" -C "$d" gitleaks &&
    install -D -m 755 "$d/gitleaks" "$HOME/.local/bin/gitleaks" || rc=1
  rm -rf "$d"
  return "$rc"
}
command -v gitleaks >/dev/null || install_gitleaks || echo "install.sh: gitleaks install failed, continuing" >&2

# Commit checks — see .githooks/pre-commit for what they cover.
git config core.hooksPath .githooks

# -t "$HOME" is required: this repo lives at ~/code/dotfiles, so stow's
# default target (the parent directory) would be ~/code, not $HOME.
stow -t "$HOME" zsh git ohmyposh tmux scripts nvim ghostty run-or-raise

# claude needs --no-folding: ~/.claude/ holds live untracked state (projects/,
# todos/, /decide buffer state files) that a folded dir-symlink would shadow.
stow --no-folding -t "$HOME" claude

# systemd needs --no-folding: ~/.config/systemd/user also holds units and
# drop-ins written by systemctl, which a folded dir-symlink would put in the repo.
stow --no-folding -t "$HOME" systemd

# imagemagick needs --no-folding too: ~/.local/bin holds other tools' binaries.
stow --no-folding -t "$HOME" imagemagick

# tmux plugins — tpm lives under the XDG tree (tmux.conf sets
# TMUX_PLUGIN_MANAGER_PATH accordingly); the rest install with prefix+I.
[ -d ~/.config/tmux/plugins/tpm ] || \
  git clone https://github.com/tmux-plugins/tpm ~/.config/tmux/plugins/tpm
echo "Open tmux and press <prefix> + I to install tmux plugins."

# Keep the systemd user manager running after logout, so the tmux server (and
# the agents in it) survive a GNOME log-out/in. A reboot still ends them; undo
# with `loginctl disable-linger "$USER"`.
loginctl enable-linger "$USER"

# nvim plugins restore to the committed lockfile
command -v nvim >/dev/null && nvim --headless "+Lazy! restore" +qa || true

# Correct + lock default browser MIME/scheme associations against Slack's
# xdg-settings bug re-hijacking text/html on every launch — see the script
# for details. Needs sudo (chattr +i); safe/expected to prompt here. The
# script itself exits 0 and warns if its preconditions (xdg-utils, the
# target browser) aren't met, but guard the call site too, matching the
# nvim step above -- a failure here shouldn't abort the rest of bootstrap.
~/.config/scripts/setup/default-browser.sh || echo "default-browser setup failed — see above" >&2

# Seed the machine-local files the tracked config reads (git identity, work
# aliases, work plugin key) from templates; existing files are left alone.
~/.config/scripts/setup/local-config.sh || echo "local config seeding failed — see above" >&2

# GNOME tiling (Forge + Run or Raise + workspaces) — see gnome/README.md.
# Runs after the stow above: Run or Raise must find shortcuts.conf already linked.
bash gnome/install.sh || echo "gnome/install.sh failed — see above" >&2

echo "Done. Start a new shell. Fill in ~/.gitconfig.local before your first commit (see docs/setup.md)."
echo "Still needed by hand: fdfind, fzf, zoxide, oh-my-posh, lazygit, nvm/pyenv/tfenv as desired,"
echo "and mermaid-cli once Node is set up (npm i -g @mermaid-js/mermaid-cli) for Mermaid diagrams in nvim."
