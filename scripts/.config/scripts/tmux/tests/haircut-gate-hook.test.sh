#!/usr/bin/env bash
# Tests for haircut-gate-hook.sh (the review-start gate) and lib-review-target.sh
# (the review-target rule it shares with the review-stamp hook).
#
# Payloads are the captured real ones in tests/fixtures/hook-payloads/ with
# skill, args, prompt and cwd swapped in through jq. Repos are throwaway, built
# under a mktemp dir with a local bare repo as `origin`. Needs git and jq.
#
# Run: bash scripts/.config/scripts/tmux/tests/haircut-gate-hook.test.sh
set -uo pipefail
# A run from inside a git hook inherits GIT_DIR and friends, which would point
# the fixture repos at the real one.
while read -r v; do unset "$v"; done < <(git rev-parse --local-env-vars)

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GATE="${GATE:-$TMUX_DIR/haircut-gate-hook.sh}"
LIB="$TMUX_DIR/lib-review-target.sh"
FIX="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/fixtures/hook-payloads"
ROOT="$(mktemp -d -t haircut-gate.XXXXXX)"
trap 'rm -rf "$ROOT"' EXIT

# Fixture repos must not depend on the host's git config or run its hooks.
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
g() { git -c core.hooksPath=/dev/null -c commit.gpgsign=false "$@"; }

export WB_SH="$ROOT/wb-stub.sh"
cat >"$WB_SH" <<'SH'
#!/usr/bin/env bash
[ "$1" = review-fresh ] || exit 0
[ "${4:-}" != --record ] || echo "$2 $3" >>"$WB_RECORDS"
[ "$3" = writer ] || exit 0
echo "fresh-context review: this session wrote the code (it entered build on proj--a)."
exit 1
SH
chmod +x "$WB_SH"
export WB_RECORDS="$ROOT/records"
recorded() { # <label> <expected count of reviews recorded since the last call>
  local n; n="$(cat "$WB_RECORDS" 2>/dev/null | wc -l)"; rm -f "$WB_RECORDS"
  if [ "$n" = "$2" ]; then echo "ok   - $1"; else echo "FAIL - $1: expected $2, got $n"; fail=1; fi
}

fail=0
[ -x "$GATE" ] || {
  echo "FAIL - gate is not executable (Claude Code runs it directly): $GATE"
  fail=1
}
[ -f "$FIX/PreToolUse-Skill.json" ] || {
  echo "FAIL - missing fixtures in $FIX"
  exit 1
}

# new_repo <name>: clone of a bare origin whose HEAD is `development`, on
# branch feat/x with one shared commit on development.
new_repo() {
  local d="$ROOT/$1"
  g init -q --bare -b development "$d.origin"
  g clone -q "$d.origin" "$d" 2>/dev/null
  g -C "$d" checkout -q -b development 2>/dev/null
  echo base >"$d/base.txt"
  g -C "$d" add -A
  g -C "$d" commit -q -m "base"
  g -C "$d" push -q origin development
  g -C "$d" remote set-head origin development >/dev/null
  g -C "$d" checkout -q -b feat/x
  echo "$d"
}
commit() { # <repo> <file> <subject>: commit a change to <file>
  mkdir -p "$(dirname "$1/$2")"
  echo "$3 $RANDOM" >>"$1/$2"
  g -C "$1" add -A
  g -C "$1" commit -q -m "$3"
}
HC='chore: trim comments (haircut)'

skill_payload() { # <skill> <args|NOARGS> <cwd>
  jq --arg s "$1" --arg a "$2" --arg c "$3" \
    '.cwd=$c | .tool_input.skill=$s | if $a=="NOARGS" then del(.tool_input.args) else .tool_input.args=$a end' \
    "$FIX/PreToolUse-Skill.json"
}
prompt_payload() { # <fixture> <cwd> [prompt override]
  jq --arg c "$2" --arg p "${3-}" '.cwd=$c | if $p!="" then .prompt=$p else . end' "$FIX/$1"
}
run() { "$GATE" 2>/dev/null; }

check() { # <label> <expected: allow|deny|block> <payload-json>
  local out got
  out="$(printf '%s' "$3" | run)"
  if [ -z "$out" ]; then
    got=allow
  elif [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out")" = deny ]; then
    got=deny
  elif [ "$(jq -r '.decision // empty' <<<"$out")" = block ]; then
    got=block
  else got="odd:$out"; fi
  if [ "$got" = "$2" ]; then echo "ok   - $1: $2"; else
    echo "FAIL - $1: expected $2, got $got"
    fail=1
  fi
  LAST="$out"
}
CR=compound-engineering:ce-code-review

# --- Skill events -----------------------------------------------------
r="$(new_repo a)"
commit "$r" src/app.sh "add app"
check "unswept code commit" deny "$(skill_payload $CR "" "$r")"
reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$LAST")"
case "$reason" in *"/haircut"*"add app"*) echo "ok   - deny reason names /haircut and the code commit" ;;
*)
  echo "FAIL - deny reason: $reason"
  fail=1
  ;;
esac
[ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$LAST")" = PreToolUse ] || {
  echo "FAIL - hookEventName"
  fail=1
}
check "bare skill name, no args key" deny "$(skill_payload ce-code-review NOARGS "$r")"

commit "$r" src/app.sh "$HC"
check "after haircut commit" allow "$(skill_payload $CR "" "$r")"
commit "$r" src/app.sh "more code"
check "code commit after haircut" deny "$(skill_payload $CR "" "$r")"
commit "$r" src/app.sh "$HC"
commit "$r" docs/plan.txt "docs only"
commit "$r" notes.md "md only"
check "haircut then docs/md-only commits" allow "$(skill_payload $CR "" "$r")"

commit "$r" src/app.sh "unswept again"
check "words, then the path, then base:, from another checkout" deny "$(skill_payload $CR "Review the checkout at $r base:origin/development" "$(new_repo a2)")"
g -C "$r" checkout -q --detach
check "detached, the session that wrote the code" deny "$(skill_payload $CR "" "$r" | jq '.session_id="writer"')"
rm -f "$WB_RECORDS"
check "  another session" allow "$(skill_payload $CR "" "$r" | jq '.session_id="fresh"')"
recorded "  and its review is recorded" 1

r="$(new_repo b)"
commit "$r" src/a.sh "code"
g -C "$r" commit -q --allow-empty -m 'chore: trim comments (haircut, nothing to trim)'
check "empty nothing-to-trim haircut counts as a sweep" allow "$(skill_payload $CR "" "$r")"

clean_mark() { # <repo> [rev]: record a nothing-to-trim sweep of rev (default HEAD)
  g -C "$1" rev-parse "${2:-HEAD}" >"$(g -C "$1" rev-parse --path-format=absolute --git-path haircut-clean)"
}
r="$(new_repo b2)"
commit "$r" src/a.sh "code"
clean_mark "$r"
check "nothing-to-trim marker at HEAD counts as a sweep" allow "$(skill_payload $CR "" "$r")"
commit "$r" notes.md "md after marker"
check "marker, then md-only commit" allow "$(skill_payload $CR "" "$r")"
commit "$r" src/a.sh "code after marker"
check "code commit after marker" deny "$(skill_payload $CR "" "$r")"
clean_mark "$r"
g -C "$r" commit -q --amend -m "code after marker, amended"
check "marker of a commit no longer on the branch" deny "$(skill_payload $CR "" "$r")"
echo "not-a-sha" >"$(g -C "$r" rev-parse --path-format=absolute --git-path haircut-clean)"
check "garbage marker" deny "$(skill_payload $CR "" "$r")"
g -C "$r" worktree add -q -b feat/y "$ROOT/b2-wt" HEAD 2>/dev/null
clean_mark "$r"
check "marker is per worktree" deny "$(skill_payload $CR "" "$ROOT/b2-wt")"

r="$(new_repo c)"
commit "$r" docs/a.txt "docs"
commit "$r" b.md "md"
check "only docs/md commits" allow "$(skill_payload $CR "" "$r")"
r="$(new_repo d)"
check "no commits ahead of default" allow "$(skill_payload $CR "" "$r")"

# --- args: other targets pass, own branch does not ------------------------
r="$(new_repo e)"
commit "$r" src/a.sh "code"
g -C "$r" branch other-branch development
check "args: PR number" allow "$(skill_payload $CR 123 "$r")"
check "args: PR URL" allow "$(skill_payload $CR https://github.com/o/r/pull/45 "$r")"
check "args: other existing branch" allow "$(skill_payload $CR other-branch "$r")"
check "args: prose naming current branch" deny "$(skill_payload $CR "Review branch feat/x against origin/development" "$r")"
check "args: range ending at current branch" deny "$(skill_payload $CR "origin/development...feat/x" "$r")"
check "args: base: key alone" deny "$(skill_payload $CR "base:origin/development" "$r")"

# --- review args naming a repo by path --------------------------------
# cwd in repo A, review of repo B: the gate checks B, not A.
ra="$(new_repo pa)"
commit "$ra" src/a.sh "unswept in A"
rb="$(new_repo pb)"
commit "$rb" src/b.sh "code in B"
commit "$rb" src/b.sh "$HC"
check "path arg: cwd unswept, target swept" allow "$(skill_payload $CR "$rb" "$ra")"
check "path arg: no path, cwd unswept" deny "$(skill_payload $CR "" "$ra")"
check "path arg in prose, trailing period" allow "$(skill_payload $CR "review the branch in $rb." "$ra")"
check "path arg with base: still names the checkout" allow "$(skill_payload $CR "base:origin/development $rb" "$ra")"
check "path arg in the prose after base: and the target is not the target" deny "$(skill_payload $CR "base:origin/development plan:docs/p.md Not doing: edits to $rb." "$ra")"
check "  with the checkout named first, that one is" allow "$(skill_payload $CR "base:origin/development --deep $rb plan:docs/p.md Not doing: edits to $ra." "$ra")"
check "path arg: typed command" allow "$(prompt_payload UserPromptSubmit-ce-code-review.json "$ra" "/ce-code-review $rb")"
rc="$(new_repo pc)"
check "path arg: cwd clean, target clean" allow "$(skill_payload $CR "$rc" "$rc")"
rd="$(new_repo pd)"
commit "$rd" src/d.sh "unswept in D"
check "path arg: cwd clean, target unswept" deny "$(skill_payload $CR "$rd" "$rc")"
case "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$LAST")" in *"unswept in D"*) echo "ok   - deny names the target repo's commit" ;; *)
  echo "FAIL - deny reason does not name the target's commit"
  fail=1
  ;;
esac
check "path arg: typed command, target unswept" block "$(prompt_payload UserPromptSubmit-ce-code-review.json "$rc" "/ce-code-review $rd")"
# ~-relative path
mkdir -p "$ROOT/home"
ln -s "$rd" "$ROOT/home/pd-link"
# shellcheck disable=SC2088
(HOME="$ROOT/home" && export HOME && check "path arg: ~-relative target unswept" deny "$(skill_payload $CR "~/pd-link" "$rc")") || true
check "path arg: not a git dir falls back to cwd" deny "$(skill_payload $CR "$ROOT" "$ra")"
check "path arg: missing dir falls back to cwd" deny "$(skill_payload $CR "$ROOT/nope" "$ra")"
check "path arg: target a PR number in its own repo" allow "$(skill_payload $CR "$rd 123" "$rc")"

# --- other skills and prompts -----------------------------------------
check "other skill: haircut" allow "$(skill_payload haircut "" "$r")"
check "other skill: ce-plan" allow "$(skill_payload ce-plan "" "$r")"

# --- UserPromptSubmit -------------------------------------------------
check "typed /ce-code-review" block "$(prompt_payload UserPromptSubmit-ce-code-review.json "$r")"
reason="$(jq -r '.reason' <<<"$LAST")"
case "$reason" in *"/haircut"*"code"*) echo "ok   - block reason names /haircut" ;; *)
  echo "FAIL - block reason: $reason"
  fail=1
  ;;
esac
check "typed plugin-qualified with base:development" block "$(prompt_payload UserPromptSubmit-ce-code-review-base-development.json "$r")"
check "typed command naming a PR" allow "$(prompt_payload UserPromptSubmit-ce-code-review.json "$r" "/ce-code-review 123")"
check "typed command, PR on its second line" allow "$(prompt_payload UserPromptSubmit-ce-code-review.json "$r" $'/ce-code-review\nhttps://github.com/o/r/pull/45')"
g -C "$r" update-ref refs/remotes/origin/colleague-branch development
check "args: bare remote-only branch" allow "$(skill_payload $CR colleague-branch "$r")"
check "args: PR URL after a context line" allow "$(skill_payload $CR $'review the hooks\nhttps://github.com/o/r/pull/45' "$r")"
check "prose mentioning code review" allow "$(prompt_payload UserPromptSubmit-ce-code-review.json "$r" "please do a ce-code-review later")"
check "longer command name is not a match" allow "$(prompt_payload UserPromptSubmit-ce-code-review.json "$r" "/ce-code-review-extra")"

r="$(new_repo fresh)"
commit "$r" src/app.sh "add app"
commit "$r" src/app.sh "$HC"
writer() { jq '.session_id="writer"'; }
check "session that wrote the code, branch swept" deny "$(skill_payload $CR "" "$r" | writer)"
reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$LAST")"
case "$reason" in *"fresh-context review"*"build"*) echo "ok   - deny reason names the stage it wrote in" ;;
*)
  echo "FAIL - deny reason: $reason"
  fail=1
  ;;
esac
rm -f "$WB_RECORDS"
check "typed review from the session that wrote the code" block "$(prompt_payload UserPromptSubmit-ce-code-review.json "$r" | writer)"
recorded "a refused review is not recorded" 0
check "a fresh session, branch swept" allow "$(skill_payload $CR "" "$r")"
recorded "  and is recorded as started" 1
check "the writer reviewing by PR number is still the writer" deny "$(skill_payload $CR 123 "$r" | writer)"
check "  by PR URL" deny "$(skill_payload $CR https://github.com/o/r/pull/45 "$r" | writer)"
check "  typed, naming a PR" block "$(prompt_payload UserPromptSubmit-ce-code-review.json "$r" "/ce-code-review 123" | writer)"
wt_other="$(new_repo elsewhere)"
cat >"$ROOT/wb-by-dir.sh" <<SH
#!/usr/bin/env bash
[ "\$2" = "$r" ] || exit 0
exec "$WB_SH" "\$@"
SH
chmod +x "$ROOT/wb-by-dir.sh"
(WB_SH="$ROOT/wb-by-dir.sh" && export WB_SH && check "  naming a checkout its task doesn't own" deny "$(skill_payload $CR "$wt_other" "$r" | writer)"; exit "$fail") || fail=1
check "  a fresh session reviewing the PR passes" allow "$(skill_payload $CR 123 "$r")"
recorded "  with no record: it is another target" 0
commit "$r" src/app.sh "more"
check "an unswept branch, fresh session" deny "$(skill_payload $CR "" "$r")"
recorded "  is not recorded" 0
clean_mark "$r"
check "  swept with nothing to trim" allow "$(skill_payload $CR "" "$r")"
recorded "  is recorded" 1
(WB_SH="$ROOT/nope.sh" && check "wb.sh missing: the writer passes this check" allow "$(skill_payload $CR "" "$r" | writer)") || fail=1

# --- cases the gate cannot evaluate pass -------------------------------
check "not a git repo" allow "$(skill_payload $CR "" "$ROOT")"
r="$(new_repo f)"
commit "$r" src/a.sh "code"
g -C "$r" checkout -q --detach
check "detached HEAD" allow "$(skill_payload $CR "" "$r")"
r="$(new_repo g)"
commit "$r" src/a.sh "code"
g -C "$r" remote remove origin
check "no resolvable default branch" allow "$(skill_payload $CR "" "$r")"
check "garbage stdin" allow "not json"

# --- lib-review-target.sh, direct -------------------------------------
# shellcheck source=/dev/null
. "$LIB"
r="$(new_repo h)"
commit "$r" src/a.sh "code"
g -C "$r" branch other-branch development
g -C "$r" update-ref refs/remotes/origin/remote-only development
tgt() { # <expected: other|own> <args>
  local got=own
  review_target_is_other "$r" "$2" && got=other
  if [ "$got" = "$1" ]; then echo "ok   - target $1: ${2//$'\n'/\\n}"; else
    echo "FAIL - target expected $1, got $got: ${2//$'\n'/\\n}"
    fail=1
  fi
}
tgt other "123"
tgt other "#123"
tgt other "review #123 please"
tgt other "https://github.com/o/r/pull/9"
tgt other "other-branch"
tgt other "origin/remote-only"
# shellcheck disable=SC2016
tgt other 'review `other-branch`.'
tgt other "origin/development...other-branch"
tgt own ""
tgt own "Review branch feat/x against origin/development"
tgt own "origin/development...feat/x"
tgt own "base:origin/development"
tgt own "base:other-branch plan:docs/p.md mode:report --fix"
# base: always means the current checkout (ce-code-review refuses base: with a
# PR or branch target), so numbers and branch names in its prose don't count.
tgt own "base:page-fixes — review branch feat/x (units 1–6: 10 commits from 6ef189d to f13b37c)"
tgt own "--full base:abc1234 (branch other-branch vs development; PR #12 follow-up)"
tgt own "development"
tgt own "no-such-branch"
# A bare name that exists only on the remote: ce-code-review resolves it as
# origin/<name>, so it is another branch.
tgt other "remote-only"
tgt other "review branch remote-only please"
# Arguments spanning lines: the target can sit after the first newline.
tgt other $'focus on hooks\nhttps://github.com/o/r/pull/9'
tgt other $'mode:agent\n#145'
tgt other $'context line\nother-branch'
tgt own $'Review branch feat/x\nagainst origin/development'
tgt own $'focus on hooks\nbase:origin/development'
# The helper is sourced into hooks, so it must leave the caller's variables alone.
before="$(set | /usr/bin/grep -c '^review_target_[a-z_]*=')"
if [ "$before" = 0 ]; then echo "ok   - helper leaves no review_target_ globals"; else
  echo "FAIL - helper leaked $before globals"
  fail=1
fi

exit "$fail"
