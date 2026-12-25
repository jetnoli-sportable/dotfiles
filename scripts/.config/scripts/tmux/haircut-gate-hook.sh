#!/usr/bin/env bash
# Claude Code hook: stops a review of the current branch (/ce-code-review via
# the Skill tool, or typed as a slash command) until /haircut has swept the
# branch's latest code commit, and stops one from a session that wrote the
# task's code (`wb review-fresh`, which also records each review of the branch
# that passes). One script for PreToolUse (matcher Skill) and
# UserPromptSubmit, told apart by hook_event_name. Anything it can't evaluate
# passes: no output, exit 0.

payload="$(cat)"
# Runs on every prompt and Skill call; nearly none are reviews.
[[ $payload == *ce-code-review* ]] || exit 0

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
. "$here/lib-review-target.sh" 2>/dev/null || exit 0
command -v jq >/dev/null 2>&1 && command -v git >/dev/null 2>&1 || exit 0

event="$(jq -r '.hook_event_name // empty' <<<"$payload" 2>/dev/null)" || exit 0
cwd="$(jq -r '.cwd // empty' <<<"$payload")"
[ -n "$cwd" ] || exit 0

args=""
case "$event" in
  PreToolUse)
    [ "$(jq -r '.tool_name // empty' <<<"$payload")" = Skill ] || exit 0
    case "$(jq -r '.tool_input.skill // empty' <<<"$payload")" in
      ce-code-review | compound-engineering:ce-code-review) ;;
      *) exit 0 ;;
    esac
    args="$(jq -r '.tool_input.args // empty' <<<"$payload")"
    ;;
  UserPromptSubmit)
    prompt="$(jq -r '.prompt // empty' <<<"$payload")"
    rest="${prompt#/compound-engineering:ce-code-review}"
    [ "$rest" = "$prompt" ] && rest="${prompt#/ce-code-review}"
    [ "$rest" = "$prompt" ] && exit 0
    # The command name must end there: not /ce-code-review-extra.
    case "$rest" in "" | [[:space:]]*) ;; *) exit 0 ;; esac
    args="$rest"
    ;;
  *) exit 0 ;;
esac

# A review can name another checkout by path (a worktree of this or another
# repo); the gate then checks that one, not the session's cwd.
own="$cwd"
target="$(review_target_repo "$args")"
[ -n "$target" ] && cwd="$target"

git -C "$cwd" rev-parse --is-inside-work-tree >/dev/null 2>&1 || exit 0

deny() {
  if [ "$event" = PreToolUse ]; then
    jq -n --arg r "$1" \
      '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  else
    jq -n --arg r "$1" '{decision: "block", reason: $r}'
  fi
  exit 0
}

# Before the other-target exit: the session that wrote the code may not review
# it under any target, a PR number or URL included. A writer session reviewing
# an unrelated PR from its own worktree is refused too; it can do that from a
# fresh session. The session's own directory is checked as well as the one the
# arguments name, so a path never takes its own task out of the check.
sid="$(jq -r '.session_id // empty' <<<"$payload")"
if [ -n "$sid" ]; then
  for dir in "$own" "$cwd"; do
    why="$("${WB_SH:-$here/wb.sh}" review-fresh "$dir" "$sid" 2>/dev/null)"
    [ $? -eq 1 ] && [[ $why == "fresh-context review:"* ]] && deny "$why"
    [ "$own" != "$cwd" ] || break
  done
fi

review_target_is_other "$cwd" "$args" && exit 0

pass() {
  [ -z "$sid" ] || "${WB_SH:-$here/wb.sh}" review-fresh "$cwd" "$sid" --record >/dev/null 2>&1
  exit 0
}

git -C "$cwd" symbolic-ref -q HEAD >/dev/null 2>&1 || pass # detached: no branch to sweep
base="$(review_target_default_branch "$cwd")"
[ -n "$base" ] || pass
mb="$(git -C "$cwd" merge-base "$base" HEAD 2>/dev/null)" || pass

# Newest first in topological order, not by timestamp: commit dates can run
# backwards after a rebase or amend. Whichever of "code commit" and "haircut
# commit" comes first decides.
unswept=""
unswept_sha=""
while IFS=$'\t' read -r sha subject; do
  # The subject /haircut commits with (claude/.claude/skills/haircut/SKILL.md).
  case "$subject" in "chore: trim comments (haircut"*) break ;; esac
  # Merge commits list no files here, so they never count as code.
  if git -C "$cwd" diff-tree --root --no-commit-id --name-only -r "$sha" 2>/dev/null |
    grep -qv -e '\.md$' -e '^docs/'; then
    unswept="$(git -C "$cwd" log -1 --format='%h %s' "$sha")"
    unswept_sha="$sha"
    break
  fi
done < <(git -C "$cwd" log --topo-order --format='%H%x09%s' "$mb..HEAD" 2>/dev/null)
[ -n "$unswept" ] || pass

# A sweep that found nothing to trim makes no commit; it records the HEAD it
# swept in this worktree's git dir instead. That counts when the newest code
# commit is in the swept history and the swept commit is still on this branch,
# so a rebase or a later code commit needs a fresh sweep.
clean_file="$(git -C "$cwd" rev-parse --path-format=absolute --git-path haircut-clean 2>/dev/null)"
if [ -n "$clean_file" ] && [ -f "$clean_file" ]; then
  swept="$(head -n1 "$clean_file" 2>/dev/null)"
  if [ -n "$swept" ] &&
    git -C "$cwd" merge-base --is-ancestor "$unswept_sha" "$swept" 2>/dev/null &&
    git -C "$cwd" merge-base --is-ancestor "$swept" HEAD 2>/dev/null; then
    pass
  fi
fi

deny "haircut gate: the newest code commit has no /haircut sweep after it ($unswept). Run /haircut (it commits its trims, or records a nothing-to-trim sweep), then retry the review."
