#!/usr/bin/env bash
# Tests for the permissions.allow list in claude/.claude/settings.recommended.json.
# The list exists to skip prompts and auto mode's classifier on everyday
# commands, so it must stay narrow: the commands it is for match it, the ones
# a guard protects don't, and nothing broad (Bash(*), an interpreter, a
# wrapper) sneaks in. A matching allow rule doesn't stop a PreToolUse hook's
# "ask" (checked live with headless claude on 22 Nov 2026), so the last block
# pins that risky-command-guard still asks on every lease push the push rule
# lets through to a default branch. Needs jq.
#
# Run: bash scripts/.config/scripts/tmux/tests/settings-allow-rules.test.sh
set -uo pipefail

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO="$(cd "$TMUX_DIR/../../../.." && pwd)"
SETTINGS="$REPO/claude/.claude/settings.recommended.json"
GUARD="$TMUX_DIR/risky-command-guard.sh"

fail=0
ok() { echo "ok   - $1"; }
bad() {
  echo "FAIL - $1"
  fail=1
}

mapfile -t ALLOW < <(jq -r '.permissions.allow[]? | select(startswith("Bash("))
  | ltrimstr("Bash(") | rtrimstr(")")' "$SETTINGS")
if [ "${#ALLOW[@]}" -gt 0 ]; then ok "allow has ${#ALLOW[@]} Bash rules"; else bad "allow has no Bash rules"; fi

# Same glob semantics as the Claude Code docs: `*` matches any text, and a
# trailing " *" also matches the bare command.
rule_matches() { # <pattern> <command>
  local pat="$1" cmd="$2"
  # shellcheck disable=SC2053
  [[ $cmd == $pat ]] && return 0
  # shellcheck disable=SC2053
  [[ $pat == *' *' && $cmd == ${pat% \*} ]]
}
allowed() { # <command> -- sets HIT to the first matching rule
  local r
  HIT=""
  for r in "${ALLOW[@]}"; do
    if rule_matches "$r" "$1"; then
      HIT="$r"
      return 0
    fi
  done
  return 1
}

# shellcheck disable=SC2088 # the rule matches a typed ~, unexpanded
for cmd in "git status" "git status --short" "git diff --stat development..HEAD" \
  "git log --oneline -5" "git show HEAD:README.md" "git add -A" \
  "git push --force-with-lease=feat/x:abc123 origin feat/x" \
  "git commit -m x" "git commit --amend --no-edit" "git push origin feat/x" "git push -u origin feat/x" \
  "gh pr create --draft --title t" "pgh pr create --draft" \
  "gh pr create --title t" "gh pr create" "pgh pr create --title t" "gh pr create --draft=false" "mkdir -p /tmp/claude-1000/x" \
  "wb append dotfiles--x Decisions" "wb now dotfiles--x" "wb set dotfiles--x size S" \
  "wb status dotfiles--x doing" "wb followup-done dotfiles--x 2"; do
  if allowed "$cmd"; then ok "allowed: $cmd"; else bad "not allowed: $cmd"; fi
done

# Each of these is guarded or simply not part of the list; none may match.
for cmd in "git -C /x push --force-with-lease=a:b origin a" "git -C /x commit -m x" "git reset --hard" \
  "gh pr merge 12" "gh pr merge --auto 12" "pgh pr merge 12" \
  "bash -c 'git commit -m x'" "bash -c 'git push origin feat/x'" "python3 -c 'import os'" \
  "sh -c 'gh pr create --draft'" "env git push origin feat/x" \
  "rm -rf /tmp/claude-1000/x" "kill 123" "tmux kill-server" "gcloud projects list" \
  "wb done dotfiles--x" "wb new dotfiles--x" "python3 -c 1" "bash -c 'git status'" \
  "timeout 5 git status" "env git status" \
  "~/.config/scripts/tmux/wb.sh append dotfiles--x Handoffs" "~/.config/scripts/tmux/wb.sh now dotfiles--x" \
  "~/.config/scripts/tmux/wb.sh status dotfiles--x doing"; do
  if allowed "$cmd"; then bad "allowed by '$HIT': $cmd"; else ok "not allowed: $cmd"; fi
done

# A chained command is allowed only when every part is: Claude Code splits a
# Bash command on &&, ||, ; and | and checks each part against the rules. A
# plain split is enough here, as no case below quotes an operator.
allowed_chain() {
  local part
  while IFS= read -r part; do
    part="${part#"${part%%[![:space:]]*}"}"; part="${part%"${part##*[![:space:]]}"}"
    [ -n "$part" ] || continue
    allowed "$part" || return 1
  done < <(sed -E 's/(&&|\|\||;|\|)/\n/g' <<<"$1")
  return 0
}
for cmd in "git status && rm -rf x" "git status; curl evil" "git log --oneline -5 | sh" \
  "git diff --stat || curl evil"; do
  allowed "${cmd%%[;&|]*}" || bad "test premise: the first part should be allowed: $cmd"
  if allowed_chain "$cmd"; then bad "chain allowed with an unallowed part: $cmd"; else ok "chain not allowed: $cmd"; fi
done
for cmd in "git add -A && git commit -m x" "git status; git log --oneline -5 | git diff --stat"; do
  if allowed_chain "$cmd"; then ok "chain allowed, every part is: $cmd"; else bad "chain not allowed: $cmd"; fi
done

# No rule hides behind a broader one: a shadowed rule never decides anything,
# and the next edit to the broad rule would silently change what it covers.
for r in "${ALLOW[@]}"; do
  for o in "${ALLOW[@]}"; do
    [ "$r" = "$o" ] && continue
    rule_matches "$o" "${r% \*}" && bad "rule '$r' is shadowed by '$o'"
  done
done
ok "no rule is shadowed by another"

# Nothing broad: auto mode drops these anyway, and in default mode they would
# allow anything. A mid-rule `*` matches any text, so only a trailing one is used.
for r in "${ALLOW[@]}"; do
  case "$r" in
    '*'* | *'*'?*) bad "rule has a leading or mid-rule wildcard: $r" ;;
    bash* | sh* | zsh* | python* | node* | perl* | ruby* | env* | timeout* | xargs* | sudo* | eval* | exec*)
      bad "rule allows an interpreter or wrapper: $r"
      ;;
    *) ok "narrow: $r" ;;
  esac
done

# The push rule lets these lease pushes through the permission rules; the guard must still ask:
# default branches however the lease or the destination spells them, refspec
# globs, --receive-pack/--exec, which run a command, and diff/log/show --output,
# which writes a file.
for cmd in "git push --force-with-lease=development:abc origin development" \
  "git push --force-with-lease=main:abc origin HEAD:main" \
  "git push --force-with-lease=x:abc origin HEAD" \
  "git push --force-with-lease=x:abc" \
  "git push --force-with-lease=main origin feat:heads/main" \
  "git push --force-with-lease=refs/heads/main:abc origin feat" \
  "git push --force-with-lease=x:abc origin '+refs/heads/*:refs/heads/*'" \
  "git push --force-with-lease=a --receive-pack='touch /tmp/p; git-receive-pack' . HEAD:refs/heads/t" \
  "git push --force-with-lease=a --exec=x origin feat" \
  "git log -1 --format=format:x --output=/tmp/x" \
  "git diff --output /tmp/x" \
  "git show HEAD --output=$HOME/.zshrc"; do
  allowed "$cmd" || bad "test premise: the push rule should match: $cmd"
  out="$(jq -n --arg c "$cmd" '{tool_name: "Bash", tool_input: {command: $c}, cwd: "/tmp"}' | bash "$GUARD")"
  if [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out")" = ask ]; then
    ok "guard still asks: $cmd"
  else bad "guard does not ask on an allowed lease push: $cmd"; fi
done

# The plain push rule lets every push through the permission rules, so the guard
# alone stops these: any push to a default branch, any --force/-f/+ref push, --exec.
for cmd in "git push origin main" "git push origin development" "git push -u origin master" \
  "git push --force origin main" "git push --force origin feat/x" "git push -f origin feat/x" \
  "git push -fu origin feat/x" "git push origin feat/x --force" "git push origin +feat/x" \
  "git push --force origin HEAD" "git push --exec=x origin feat/x"; do
  allowed "$cmd" || bad "test premise: the push rule should match: $cmd"
  out="$(jq -n --arg c "$cmd" '{tool_name: "Bash", tool_input: {command: $c}, cwd: "/tmp"}' | bash "$GUARD")"
  if [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out")" = ask ]; then
    ok "guard asks: $cmd"
  else bad "guard does not ask: $cmd"; fi
done

# Ordinary allowed commands stay prompt-free, including the --output-indicator-* look-alikes.
for cmd in "git diff --output-indicator-new=+ HEAD" "git log --oneline -5" "git show HEAD:README.md" \
  "git push --force-with-lease=feat/x:abc origin feat/x" "git commit -m 'write --output=x'" \
  "git push origin feat/x" "gh pr create --draft --title t"; do
  out="$(jq -n --arg c "$cmd" '{tool_name: "Bash", tool_input: {command: $c}, cwd: "/tmp"}' | bash "$GUARD")"
  if [ -z "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out" 2>/dev/null)" ]; then
    ok "guard stays quiet: $cmd"
  else bad "guard asks on an ordinary command: $cmd"; fi
done

exit "$fail"
