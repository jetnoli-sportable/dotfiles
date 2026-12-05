#!/usr/bin/env bash
# Headless checks of answer navigation in the reply-log viewer (claude-tmux.replies):
#   - ]] / [[ stop at each turn heading and each top-level answer heading, never
#     inside a code fence, and take a count;
#   - the context for an answer numbered N is point N of the prompt, else the whole
#     prompt, plus the links and paths that answer mentions;
#   - K opens the float with that context and closes it again;
#   - reply-format-hook.sh asks for numbered headings only on a prompt with 2+ points.
# Run: bash scripts/.config/scripts/tmux/tests/reply-navigation.test.sh
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)"
ROOT="$(mktemp -d -t reply-navigation.XXXXXX)"
trap 'rm -rf "$ROOT"' EXIT

cat >"$ROOT/log.md" <<'MD'
# task · 2026-12-05 10:00
## 2026-12-05 10:00 · three questions
<!-- turn {"prompt_id":"p1","session_id":"s1","ts":"2026-12-05T10:00:00.000Z"} -->
### Prompt
> Some context first.
> 1. Should the view jump?
>    more on one
> 2. What about floats?
> 3. And artifacts?
### Reply
Intro line.

#### 1. Jumping
*Should the view jump?*
Yes. See `nvim/.config/nvim/lua/claude-tmux/replies.lua`.
```sh
## not a turn
#### not an answer
```
##### a sub-heading, not a stop

#### #2: Floats
Page: https://claude.ai/artifact/abc-123.

#### Needs you
- nothing
### Artifacts
- wrote: /tmp/x/out.txt

## 2026-12-05 10:05 · no headings
<!-- turn {"prompt_id":"p2","session_id":"s1","ts":"2026-12-05T10:05:00.000Z"} -->
### Prompt
> plain prompt
### Reply
### Claude top heading
Edited ~/code/dotfiles/readme.md
### Artifacts
- edited: /home/u/code/dotfiles/readme.md
MD

fail=0
ok()  { echo "ok   - $1"; }
bad() { echo "FAIL - $1"; fail=1; }

# lua <code> — run <code> with M = the module and L = the log's lines; prints what it writes
lua() {
  nvim --headless -u NONE \
    -c "lua package.path='$REPO/nvim/.config/nvim/lua/?.lua;'..package.path; vim.opt.rtp:prepend('$REPO/nvim/.config/nvim')" \
    -c "lua M = require('claude-tmux.replies'); L = vim.fn.readfile('$ROOT/log.md'); $1" \
    -c 'qa!' 2>&1
}
line() { grep -n -F -- "$1" "$ROOT/log.md" | head -1 | cut -d: -f1; }

t1="$(line '## 2026-12-05 10:00')"; a1="$(line '#### 1. Jumping')"; a2="$(line '#### #2: Floats')"
an="$(line '#### Needs you')"; t2="$(line '## 2026-12-05 10:05')"; h2="$(line '### Claude top heading')"

echo "# stops"
got="$(lua "io.stdout:write(table.concat(M.stops(M.parse(L)), ' '))")"
want="$t1 $a1 $a2 $an $t2 $h2"
[ "$got" = "$want" ] && ok "stops are turns and top-level answers, fences skipped ($got)" || bad "stops [$got], want [$want]"

echo "# context"
ctx() { lua "local c = M.context(L, $1); io.stdout:write(tostring(c.number), '|', table.concat(c.prompt, '/'), '|', table.concat(c.artifacts, ' '))"; }
got="$(ctx $((a1 + 2)))"
[ "$got" = "1|1. Should the view jump?/   more on one|nvim/.config/nvim/lua/claude-tmux/replies.lua" ] && ok "answer 1: point 1 with its continuation, and its file" || bad "answer 1: [$got]"
got="$(ctx $((a2 + 1)))"
[ "$got" = "2|2. What about floats?|https://claude.ai/artifact/abc-123" ] && ok "answer #2: point 2, and its link without the trailing full stop" || bad "answer 2: [$got]"
got="$(ctx "$an")"
case "$got" in "nil|Some context first./1. Should"*"|") ok "unnumbered answer: whole prompt, nothing mentioned" ;; *) bad "needs-you: [$got]" ;; esac
got="$(ctx "$t1")"
case "$got" in *"|nvim/.config/nvim/lua/claude-tmux/replies.lua https://claude.ai/artifact/abc-123 wrote: /tmp/x/out.txt") ok "on the turn heading: the whole reply's mentions plus the turn's Artifacts" ;; *) bad "turn: [$got]" ;; esac
got="$(ctx $((h2 + 1)))"
[ "$got" = "nil|plain prompt|~/code/dotfiles/readme.md" ] && ok "a Claude '#' heading (### here) is an answer, not a section" || bad "turn 2: [$got]"

echo "# jumps and the float in a live buffer"
got="$(lua "vim.cmd('edit $ROOT/log.md'); vim.bo.filetype = 'markdown'; local f = M.navigation(0)
  local function at() return vim.api.nvim_win_get_cursor(0)[1] end
  vim.api.nvim_win_set_cursor(0, {1, 0})
  local r = {}
  vim.cmd('normal ]]'); r[#r+1] = at()
  vim.cmd('normal ]]'); r[#r+1] = at()
  vim.cmd('normal 2]]'); r[#r+1] = at()
  vim.cmd('normal [['); r[#r+1] = at()
  vim.cmd('normal K'); vim.wait(50)
  local open = f.is_open()
  local fl = {}
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(w).relative ~= '' then fl = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(w), 0, -1, false) end
  end
  vim.cmd('normal K')
  io.stdout:write(table.concat(r, ' '), '|', tostring(open), '|', fl[1] or '', '|', tostring(f.is_open()))")"
want="$t1 $a1 $an $a2|true|**You asked · point 2**|false"
[ "$got" = "$want" ] && ok "]] [[ and 2]] land on the stops; K toggles a float for point 2" || bad "live: [$got], want [$want]"

echo "# reply-format-hook.sh"
hook="$REPO/scripts/.config/scripts/tmux/reply-format-hook.sh"
got="$(jq -n --arg p $'context\n1. one\n  2) two' '{prompt:$p}' | "$hook" | jq -r '.hookSpecificOutput.additionalContext')"
case "$got" in *'## N. <short title>'*) ok "two numbered points: asks for numbered headings" ;; *) bad "two points: [$got]" ;; esac
got="$(jq -n --arg p $'2. a. 4, why keep html?' '{prompt:$p}' | "$hook")"
[ -z "$got" ] && ok "one numbered line: nothing" || bad "one point: [$got]"
got="$(printf 'not json' | "$hook")"; rc=$?
[ -z "$got" ] && [ "$rc" = 0 ] && ok "bad payload: nothing, exit 0" || bad "bad payload: rc $rc [$got]"

echo
if [ "$fail" = 0 ]; then echo "ALL PASSED"; else echo "SOME FAILED"; exit 1; fi
