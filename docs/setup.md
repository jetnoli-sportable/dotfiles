---
title: Shell & terminal setup
status: current
tile: zsh, Ghostty, oh-my-posh, git — what's configured and why.
group: start-here
kind: page
updated: 2026-12-05
---

The pieces of the stack that live *under* the workflow tooling. For every
alias, keybind, and script with its source line, use the INDEX
(`prefix+?` in tmux, or `docs/INDEX.md`); for the tmux/Claude tooling
itself, see the [wb guide](wb-guide.html) and the
[roadmap](roadmap.html)'s Origins section for why it was built.

## zsh — `zsh/.zshrc`

Prompt (oh-my-posh), zsh-vi-mode, zinit plugins (autosuggestions,
completions, syntax highlighting), zoxide, and the aliases/functions that
drive the rest of this stack — `s`, `N`, `ca`, `wb`, `pgh`, `note`, and
friends are all defined here. Every one of them is in the INDEX with its
line number and a one-liner; `prefix+?` previews the surrounding comment
context.

Machine-local overrides go in `~/.zshrc.local` (sourced last, lives
outside the repo; see [Local files](#local-files)).

## Ghostty — `ghostty/.config/ghostty/config`

Terminal emulator config, kept **alongside** GNOME Terminal rather than
replacing it — Ghostty is used for inline image support GNOME Terminal
lacks. Catppuccin Mocha palette, `MesloLGL Nerd Font`,
`minimum-contrast = 1.6`. Known limitation (see the decision record via
`prefix+?`): the grayscale-AA glyph rendering is softer than GNOME
Terminal's and isn't fixable via config — don't re-add render knobs
chasing this, it's been tried.

## oh-my-posh — `ohmyposh/.config/ohmyposh/zen.json`

The prompt theme (`zen` segment set), sourced from `.zshrc`.

## git — `git/.gitconfig`

Minimal: an `[include]` of `~/.gitconfig.local` for identity, and a
`gh auth git-credential` helper scoped separately for `github.com` and
`gist.github.com`. No aliases defined — if you're looking for a `git`
shortcut and it's not in `.zshrc`, it doesn't exist yet. For repos the
default `gh` account can't see, `pgh` wraps `gh` with the personal-account
PAT from the keyring.

## nvim — `nvim/.config/nvim/`

Own git history, own docs: `nvim/.config/nvim/README.md` and
`instructions.md` (both indexed). The piece relevant to the workflow is
the `lua/claude-tmux/` bridge — `<leader>a` maps to grab/pick/follow
Claude's transcript into a buffer and reply from nvim; the full keymap
table lives in `nvim/.config/nvim/instructions.md`.

## Local files

Four files hold config that stays off the repo: identity and work-only
settings. The tracked config reads each one at runtime, and `install.sh`
seeds any that are missing from the templates in
`scripts/.config/scripts/setup/local-templates/` (via `local-config.sh`).
It never overwrites a file that exists and prints the ones it created.

| File | Read by | Holds | If left as the template |
|---|---|---|---|
| `~/.gitconfig.local` | `[include]` in `git/.gitconfig` | `[user]` name and email | git refuses to commit, or commits under a guessed identity with a warning — fill this in first |
| `~/.zshrc.local` | last line of `zsh/.zshrc` | host PATH tweaks, work aliases | nothing extra loads |
| `~/.config/tmux/local.conf` | `source-file -q` in `tmux.conf` | machine-local binds | nothing extra loads |
| `~/.config/dotfiles/work-format-plugin` | `format-on-edit-hook.sh` | the work plugin key, `<plugin>@<marketplace>`, on its own line | the hook formats Go and Prettier files itself, even where the work plugin does too |

Comment lines (`#`) in the templates are ignored, so a seeded file is safe
as it is; only git needs filling in.
