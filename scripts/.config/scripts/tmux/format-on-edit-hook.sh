#!/usr/bin/env bash
# PostToolUse hook (Write|Edit): format the edited file with the
# formatter nvim's conform uses for its type (shfmt for shell). Never blocks:
# every path exits 0 with nothing on stdout.
#
# Two rules keep it from causing churn: a file whose committed version was not
# already formatter-clean is left alone, and while the work plugin is enabled
# a file its own format hook would format in this repo is skipped.
set -uo pipefail

command -v jq >/dev/null 2>&1 || exit 0
command -v git >/dev/null 2>&1 || exit 0

file="$(jq -r '.tool_input.file_path // empty' 2>/dev/null)" || exit 0
# Claude Code sends absolute paths; anything else could be read as an option.
[[ "$file" == /* ]] && [ -f "$file" ] || exit 0

case "$file" in
  *.md | "$HOME"/code/tasks/*) exit 0 ;;
esac

dir="$(dirname -- "$file")"
repo_root="$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || exit 0
[ -n "$repo_root" ] || exit 0

group=
case "$file" in
  *.lua) group=lua ;;
  *.go) group=go ;;
  *.js | *.jsx | *.ts | *.tsx | *.css | *.html | *.json | *.yaml | *.yml) group=prettier ;;
  *.sh | *.bash) group=shell ;;
  *)
    case "$(basename -- "$file")" in
      *.*) ;;
      *)
        IFS= read -r first <"$file" || true
        case "$first" in
          '#!/usr/bin/env bash' | '#!/bin/bash' | '#!/bin/sh' | '#!/usr/bin/env sh') group=shell ;;
        esac
        ;;
    esac
    ;;
esac
[ -n "$group" ] || exit 0

# Mirrors the work plugin's detect-formatter.sh first-match order, read from
# the git root: ruff, then go.mod, then prettier.
plugin_formatter() {
  if [ -f "$repo_root/pyproject.toml" ] && [ -f "$repo_root/uv.lock" ] &&
    grep -qE '^\[tool\.ruff(\.|\])' "$repo_root/pyproject.toml" 2>/dev/null; then
    echo ruff
  elif [ -f "$repo_root/go.mod" ]; then
    echo go
  elif [ -f "$repo_root/package.json" ] && grep -q '"prettier"' "$repo_root/package.json" 2>/dev/null; then
    local rc
    for rc in .prettierrc .prettierrc.json .prettierrc.yaml .prettierrc.yml .prettierrc.js \
      .prettierrc.cjs .prettierrc.mjs .prettierrc.ts prettier.config.js prettier.config.cjs \
      prettier.config.mjs prettier.config.ts; do
      if [ -f "$repo_root/$rc" ]; then
        echo prettier
        return
      fi
    done
  fi
}

# The work plugin's key (<plugin>@<marketplace>) is read from a local file so
# its name stays out of this repo. First non-comment line, trimmed; no key, no skip.
work_plugin="$(grep -vE '^[[:space:]]*(#|$)' "$HOME/.config/dotfiles/work-format-plugin" 2>/dev/null |
  head -n1 | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
if [ -n "$work_plugin" ] && { [ "$group" = go ] || [ "$group" = prettier ]; }; then
  if [ "$(jq -r --arg k "$work_plugin" '.enabledPlugins[$k] // false' "$HOME/.claude/settings.json" 2>/dev/null)" = true ]; then
    [ "$(plugin_formatter)" = "$group" ] && exit 0
  fi
fi

find_bin() {
  if command -v "$1" 2>/dev/null; then
    return 0
  elif [ -x "$HOME/.local/share/nvim/mason/bin/$1" ]; then
    echo "$HOME/.local/share/nvim/mason/bin/$1"
  else
    return 1
  fi
}

bins=()
case "$group" in
  lua) tools=(stylua) ;;
  go) tools=(goimports gofumpt) ;;
  prettier) tools=(prettier) ;;
  shell) tools=(shfmt) ;;
esac
for t in "${tools[@]}"; do
  b="$(find_bin "$t")" || exit 0
  bins+=("$b")
done

work="$(mktemp -d)" || exit 0
trap 'rm -rf "$work"' EXIT

# Prettier's config is repo content, and prettier runs code it names: JS
# configs, plugins, a parser path, a string naming a shared config. So prettier
# never looks for a config itself. The hook finds the one it would use, copies
# it to $work and hands over that copy only when it is plain data; otherwise
# the file is left unformatted.

# json_config FILTER FILE -- write FILE's config, as jq parsed it, to $config.
# Built-in parsers are the names prettier 2 and 3 both know: prettier 2 loads
# any other name as a file. An override matched by path is refused because
# prettier matches it relative to the config, which has moved.
json_config() {
  jq -se "$1"' | if length == 1 and (.[0] | type == "object") then .[0] else error("not one object") end
    | if any(.. | objects; has("plugins") or has("pluginSearchDirs")) then error("plugins") else . end
    | if all(.. | objects | select(has("parser")) | .parser; IN("babel", "babel-flow", "babel-ts", "flow",
        "typescript", "css", "less", "scss", "json", "json5", "json-stringify", "graphql", "markdown",
        "mdx", "vue", "yaml", "html", "angular", "lwc", "glimmer")) then . else error("parser") end
    | if any(.overrides[]? | .files, .excludeFiles | .. | strings; contains("/")) then error("path") else . end
  ' "$2" >"$work/config.json" 2>/dev/null || return 1
  config="$work/config.json"
}

# text_config FILE -- the same for YAML, TOML and JSON5, which nothing here can
# parse, so the copy is matched as text and anything unusual is refused: a
# plugin or parser, YAML anchors, tags and escapes, bytes other than printable
# ASCII, a second document, and a first line that isn't a key (a bare string
# names a module).
text_config() {
  local copy="$work/${1##*/}"
  cp -- "$1" "$copy" 2>/dev/null || return 1
  LC_ALL=C grep -aqE 'plugin|parser|[\\&!]|[^[:print:][:space:]]|[[:cntrl:]]' < <(tr -d '\t\n' <"$copy") && return 1
  grep -q overrides "$copy" && grep -q / "$copy" && return 1
  awk -v toml="$([[ "$1" == *.toml ]] && echo 1)" '
    /^[ \t]*(#|$)/ { next }
    !seen && /^---$/ && !marker { marker = 1; next }
    /^(---|\.\.\.)/ { bad = 1 }
    !seen { seen = 1; if (!(toml || /^\{/ || /^[A-Za-z]+:([ \t]|$)/)) bad = 1 }
    END { exit bad }' "$copy" || return 1
  config="$copy"
}

# find_prettier_config -- set $config; fail when the config must be refused.
# Follows prettier's search: up from the file, first match in this order.
find_prettier_config() {
  local d="$dir" f
  while :; do
    for f in package.json package.yaml .prettierrc .prettierrc.json .prettierrc.yaml .prettierrc.yml \
      .prettierrc.json5 .prettierrc.{js,ts,mjs,mts,cjs,cts} prettier.config.{js,ts,mjs,mts,cjs,cts} .prettierrc.toml; do
      [ -f "$d/$f" ] || continue
      case "$f" in
        package.json)
          jq -e .prettier "$d/$f" >/dev/null 2>&1 || continue
          json_config 'map(.prettier)' "$d/$f"
          ;;
        package.yaml)
          grep -q prettier "$d/$f" || continue
          return 1
          ;;
        .prettierrc) json_config . "$d/$f" || { ! jq -e . "$d/$f" >/dev/null 2>&1 && text_config "$d/$f"; } ;;
        .prettierrc.json) json_config . "$d/$f" ;;
        .prettierrc.yaml | .prettierrc.yml | .prettierrc.json5 | .prettierrc.toml) text_config "$d/$f" ;;
        *) return 1 ;;
      esac
      return
    done
    [ "$d" = / ] && break
    d="$(dirname -- "$d")"
  done
  # An empty config, not --no-config: that would turn .editorconfig off too.
  echo '{}' >"$work/config.json"
  config="$work/config.json"
}
config=
if [ "$group" = prettier ]; then
  find_prettier_config || exit 0
fi

# Formatter's stdin mode, given the real path so it finds the same config as
# the in-place run.
format_stdin() {
  case "$group" in
    lua) "${bins[0]}" --stdin-filepath "$file" - ;;
    prettier) "${bins[0]}" --config "$config" --stdin-filepath "$file" ;;
    shell) "${bins[0]}" --filename "$file" ;;
    go) "${bins[0]}" -srcdir "$dir" | "${bins[1]}" ;;
  esac
}
format_in_place() {
  case "$group" in
    lua) "${bins[0]}" "$file" ;;
    prettier) "${bins[0]}" --config "$config" --write -- "$file" ;;
    shell) "${bins[0]}" -w "$file" ;;
    go) "${bins[0]}" -w "$file" && "${bins[1]}" -w "$file" ;;
  esac
}

prefix="$(git -C "$dir" rev-parse --show-prefix 2>/dev/null)" || exit 0
rel="$prefix$(basename -- "$file")"
# $(...) drops trailing newlines, so compare through files.
tmp="$work/head"
# No HEAD version (a new or untracked file) counts as clean.
if git -C "$repo_root" cat-file blob "HEAD:$rel" >"$tmp" 2>/dev/null; then
  format_stdin <"$tmp" >"$tmp.fmt" 2>/dev/null || exit 0
  cmp -s "$tmp" "$tmp.fmt" || exit 0
fi

format_in_place >/dev/null 2>&1 || true
exit 0
