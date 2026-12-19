#!/usr/bin/env bash
# risky-command-guard.sh — Claude Code PreToolUse hook (matchers "Bash" and
# "Edit|Write") that stops agent commands able to take out the whole
# workbench or another session's uncommitted work, or that Jet has asked to
# confirm every time.
#
# Why it exists: on 2026-10-25 a subagent's throwaway fzf test wrote
#   S=-L pt$$                 # unquoted: runs "pt965618" with env S=-L
#   tmux $S kill-server       # $S empty -> kills the REAL tmux server
# and all 21 wb sessions died at once. Sibling of
# tasks-git-hooks/pretooluse-guard.sh, which covers destructive git inside
# ~/code/tasks; this one covers everything else.
#
# How it decides: it only sees the text the agent typed, never the values
# variables expand to — that is the point: `tmux $S kill-server` is refused
# because no literal -L/-S socket flag is visible. The text is
#   1. rid of backslash-newlines, as bash does (`terra\<newline>form` is
#      terraform);
#   2. stripped of heredoc bodies that are data (a file, a commit message;
#      a `<<` inside quotes opens none),
#      keeping bodies whose owner is a shell or SQL client, also behind a
#      wrapper (`timeout 600 bash <<EOF`), or that are piped into a shell
#      (`cat <<EOF | bash`); with an unquoted delimiter (<<EOF) bash still
#      runs the body's $( ) and backticks, even across lines, so those are
#      kept; `source <(cmd)` is read as `cmd | bash`;
#   3. quote-processed in one pass over the whole command: quoted text handed
#      to a shell (`bash -c`, `sh -lc`, `su -c`, `sg -c`, `script -c`,
#      `flock -c`, `runuser -c`, `env -S`, `nix-shell --run`, `eval`,
#      `ssh host`, `watch`, `parallel`, a `trap` handler, `bash <<< '…'`,
#      `tmux new-window|run-shell|send-keys …`, every argument of
#      `printf '…' '…' | bash -s`) is lifted out and
#      checked as commands; other quoted text stays one visible argument with
#      its separators neutralised, so `rm -rf 'build'` and `pkill -f 'tmux'`
#      are judged by what they name while a commit message can never form a
#      command; the code inside $( ) and backticks (outside single-quoted
#      data) is checked as its own command, and the command around it keeps
#      a placeholder word, so `terraform -chdir="$(pwd)" apply` stays one
#      command; arithmetic (`(( $(date +%s) < end ))`, `$(( … ))`) stays one
#      word, not a command; a `"$(cat <<'EOF' … EOF)"` argument with a quoted
#      delimiter is text, its code just `cat`; `# comments` are dropped;
#   4. split into simple commands (on ; & | newlines);
#   5. per simple command: leading VAR=x, shell keywords (if/then/do/{/!,
#      `function f`) and wrappers with their options (an option's value
#      attached, `sudo -ujet`, or as the next word) are stripped, by the one
#      wrapper table below (env, sudo, nice, timeout N, xargs, watch, exec,
#      eval, flock FILE, systemd-run --unit X, parallel --jobs N, coproc,
#      direnv exec DIR, mise exec … --, asdf exec...), a leading backslash
#      (`\gcloud`) is ignored, and the first word picks the rule; a command
#      run by `docker exec CONTAINER`, `docker run IMAGE` or tmux is checked
#      the same way;
#   6. unquoted echo/printf text piped to a shell (`echo cmd | bash`) is
#      checked as a command too.
#
#   deny (blocked, reason fed back to the agent; only the kill switch passes it):
#     git checkout -- / restore fed its paths by xargs, outside scratch:
#       denied with the rewrite (name the paths), which always exists
#     markdown backticks inside double-quoted --body or -m/--message text
#       (also inside `zsh -ic '…'`): bash runs each span as a command;
#       denied with the rewrite (--body-file, git commit -F)
#     rm -r of a variable the command never assigns (not set in the
#       environment either): shell variables don't carry between Bash
#       calls, so it expands empty; denied with the rewrite ("${S:?}/x",
#       or assign the literal path first)
#     tmux kill-server, or kill-session -a, without a literal -L/-S socket
#     pkill/killall aimed at tmux, claude, a shell, ghostty, node, or a user
#     kill with -1 as a target (every process you own); `kill -1 PID` is a
#       hangup to one process and only asks
#     rm -r of /, ~, $HOME, ~/code, ~/code/{tasks,notes,dotfiles}, ~/.claude,
#       ~/.config, /tmp, /tmp/tmux-<uid> (the socket dir: every session
#       unreachable)
#     shutdown/reboot/poweroff/halt, systemctl poweroff|reboot|halt|suspend
#     mkfs, dd of=/dev/…
#     terraform/tofu/terragrunt apply, destroy, import, taint, untaint,
#       force-unlock, refresh, state rm|mv|push|replace-provider, workspace
#       delete, and any -auto-approve or -lock=false (global options like
#       -chdir skipped; terragrunt's apply-all/destroy-all too; also set
#       through TF_CLI_ARGS* where a variable is set, including `make
#       VAR=…` and `docker run -e VAR=…`, and in a terraform
#       container under docker/podman run): the agent never changes real
#       infrastructure or shared state; Jet runs those. -help/-version pass
#     a restart release or stage move handed to tmux to run or type
#       (run-shell, send-keys, new-window, if-shell, pipe-pane, set-buffer,
#       a #() format… with `wb continue release`, `_continue-release`,
#       `wbc_release`, `wb-continue-hook.sh release` or `wb set … stage` in
#       the text), and `/wb-continue` in text tmux types or runs:
#       the tmux server's commands have no session id and no Claude parent,
#       so wb would take them for Jet's and move the task past a stopping
#       stage. A session's own `wb continue release`, run directly, passes
#   ask (Jet confirms):
#     tmux kill-session/kill-window/kill-pane on the default server
#     any other kill/pkill/killall, any other rm -r, find -delete
#     SQL DROP TABLE|DATABASE|SCHEMA, TRUNCATE TABLE (not in git/gh/echo
#       text)
#     psql that writes (-f, < file, a heredoc, or INSERT, UPDATE, DELETE,
#       DROP, TRUNCATE, ALTER or CREATE anywhere in the command text, where a
#       variable or function argument may carry the SQL), and psql to any host that
#       isn't local (Jet runs SQL against shared databases)
#     git stash, stash pop, stash clear, stash branch (a pop), an untagged
#       stash push, and a stash drop the same command didn't find by tag:
#       one stash stack serves every worktree of a repo
#     git reset --hard, clean -f, checkout -- / checkout <ref>, restore,
#       switch, cherry-pick and branch -D in a main checkout the session
#       didn't start in, in a worktree another tmux session has a pane in, or
#       in a directory a cd or -C hides (branch -D of literal branches no
#       worktree has checked out, whose tips a remote-tracking ref holds,
#       passes); anywhere, a path-less discard
#       (reset --hard, clean -f, checkout -- ., restore .) of a tree with
#       uncommitted changes; and git clean -x/-X anywhere, which deletes
#       ignored files (.env, local databases) that git status never lists.
#       git worktree remove --force of a worktree with uncommitted changes
#       or a live pane. Agent scratch is exempt.
#     Edit/Write of ~/.claude/settings.json or a top-level ~/code/tasks/*.md
#       task file (the wb verbs own those)
#     every gcloud, gsutil and bq call not on the read-only list
#       (cloud_read_only), inside $( ) too
#       (`curl -H "…$(gcloud auth print-access-token)"`): the global
#       CLAUDE.md rule is that live cloud writes are approved one by one;
#       `command -v gcloud` is only a lookup and passes
#       (a Google Cloud SDK container always asks)
#     terraform/tofu test (run blocks apply by default), terraform init
#       -migrate-state/-force-copy
#     kubectl writes and runs (apply, create, patch, edit, scale, delete,
#       exec, rollout restart…); get, describe, logs and other reads pass
#     a command word that is or contains a $( ) or backtick span
#       (unknowable), except `$(which X)` / `$(command -v X)`, judged as X
#     a terraform subcommand from a variable or $( ) (`terraform $v`)
#     git push to development/dev/main/master, any --force/-f/+ref push, and
#       a push with no destination or HEAD when the current branch is one
#       (read from the repo the command's cd's and -C lead to); --all,
#       --mirror, --branches or a refspec glob; a destination from a variable
#       or $( ), unless it is a loop over a literal list (`for b in x y`);
#       a push after a cd or -C the guard can't resolve, a cd inside ( ), or
#       --git-dir/--work-tree (repo unknown); a lease push to a current
#       branch that can't be read; and any push in a repo whose pre-push hook
#       runs dvc (a cloud write)
#     systemctl stop|kill|restart
#     git commit/push --no-verify, git commit -n (push -n is a dry run and
#       passes) and git -c core.hooksPath=…: each skips the repo's hooks
#     gh pr merge/review/comment/close/reopen/edit/ready and gh issue
#       create/comment/close/edit (pgh too), unless the owner file
#       (~/.config/gh-router/owners, read through lib-gh-owner.sh) marks the
#       repo's owner own; an owner the guard can't read asks. On an own
#       owner's repo the guard returns allow (its only allow, so no prompt)
#       when the whole command is that one `gh`/`pgh` call: no other
#       command, prefix or wrapper, nothing lifted from quotes, no $( ) or
#       backticks, one repo flag, and no other rule flagged
#     backstop: any simple command still mentioning kill-server with no
#       literal -L/-S socket (catches forms the rules above don't parse,
#       at the price of an ask on prose that quotes it)
#   allowed without asking: rm -r whose every target is agent scratch below
#     ~/.cleanroom/, /tmp/claude-<uid>/ or /tmp/compound-engineering-<uid>/,
#     written as a literal path ($HOME counts) or through a scratch variable
#     (find_scratch_vars: assigned that literal path once, before use, either
#     unconditionally or inside the same unbroken && chain as the rm), that
#     still lands in scratch once symlinks are resolved.
#     Never when a target holds a space, brace, /./ or a $( ), when rm runs
#     under xargs, or when the command also mv's something into scratch: each
#     adds or reshapes targets after the guard has read the text.
#   allowed without asking: kill %N, kill $(jobs -p), kill $!, kill $p with
#     p=$! the variable's only assignment, kill $(cat <scratch path>.pid)
#     (a relative pid file after a literal cd into scratch too), kill PID of
#     a process in the session's own wb-agent-*.scope cgroup other than
#     claude and the processes between it and the hook, and pkill -f
#     "<full scratch path>" (the agent's own jobs)
#   tmux kill-server WITH a literal -L/-S socket is allowed (a private server).
#
# Out of reach by design: commands inside a file run later (`bash t.sh`),
# python/node subprocess calls, and a variable used as the command word
# (`$TMUX_BIN kill-server`). Known spelling gaps, left open on purpose
# (2026-12-03: the threat is an accident, not an adversary, and terraform
# writes are also denied in settings): a heredoc fed to `docker exec -i CTR
# bash` or kubectl exec is read as data; escape-decoded words
# (`$'\x74erraform' apply`); tmux's global `-c 'cmd'` and `mise exec -c`;
# terragrunt global options outside its list hiding the verb; process_quotes' lifts() keeping its own wrapper list; $( ) nested
# more than five deep; quote tracking inside $( ); shell aliases. Also left
# open (2026-12-05, no use or harm in two weeks of calls): state a command
# changes before a later git (`git switch main && git push` is judged on the
# branch from before the switch; a cd after `[ -d X ] &&` or inside an
# if/loop body counts as run; `bash -c '…'` text is judged in the outer
# command's final directory); branch moves git can undo from the reflog and
# that never overwrite uncommitted work (rebase, merge, pull, reset
# --soft/--mixed/--keep/--merge) pass in a shared main checkout; local psql
# side effects that aren't writes (`\!`, COPY ... FROM PROGRAM, `\i`, GRANT,
# pg_terminate_backend). Also left open (2026-12-12): a release or stage move
# the session fully detaches (`( wb continue release x & )`, `setsid -f`),
# which re-parents away from claude so wb takes it for Jet's; and one hidden
# in a script, variable, function or loaded buffer (load-buffer) that tmux
# runs or types, since the tmux rule matches text; and `send-keys -K`, which
# fires Jet's own key bindings. The detached class includes systemd-run, at,
# cron and a new pid namespace (unshare -p). It is an accident guard, not a sandbox: Claude
# Code's docs say a hook is best-effort (a timed-out hook doesn't block) and
# point to permissions.deny rules for a hard deny. An "ask" from this hook
# still reaches Jet in auto mode; in bypassPermissions mode hook behaviour
# isn't documented.
#
# Fails OPEN on internal errors (missing jq, bad JSON): a broken guard must
# never block every Bash call. Kill-switch: touch the file in $KILL_SWITCH.
set -uo pipefail

KILL_SWITCH="${XDG_STATE_HOME:-$HOME/.local/state}/claude/disable-risky-command-guard"
[ -e "$KILL_SWITCH" ] && exit 0
[ -t 0 ] && exit 0

payload="$(cat)"
[ -z "$payload" ] && exit 0
command -v jq >/dev/null 2>&1 || { echo "risky-command-guard: jq not found -- failing open" >&2; exit 0; }
# \037 rather than a tab: read collapses leading whitespace separators, so an
# empty tool_name would take the cwd
IFS=$'\037' read -r tool_name payload_cwd < <(printf '%s' "$payload" \
  | jq -r '(.tool_name // "") + "\u001f" + (.cwd // "")' 2>/dev/null) \
  || { echo "risky-command-guard: bad payload -- failing open" >&2; exit 0; }

# Edit/Write: Claude Code's settings and the top-level task files. Agents
# edited both unprompted (a replay of two weeks of agent calls, 2026-12-03); the task
# files belong to the wb verbs, which keep the fields they own consistent.
# Dossier files stay free.
ask_out() {
  jq -n --arg r "risky-command-guard: $1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
}
case "$tool_name" in
  Edit|Write|MultiEdit)
    fp="$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)"
    [ -z "$fp" ] && exit 0
    [[ "$fp" == "~/"* ]] && fp="$HOME/${fp#\~/}"
    case "$fp" in /*) ;; *) fp="${payload_cwd:-$PWD}/$fp" ;; esac
    fp="$(realpath -m -- "$fp" 2>/dev/null)" || exit 0
    if [ "$fp" = "$(realpath -m -- "$HOME/.claude/settings.json")" ]; then
      ask_out "Claude Code's settings.json holds every permission and hook; Jet confirms each edit"
    elif [ "${fp%/*}" = "$(realpath -m -- "${TASKS_DIR:-$HOME/code/tasks}")" ] && [[ "$fp" == *.md ]]; then
      ask_out "top-level task files change through wb append, wb now, wb set or wb followup-done, which keep the fields they own consistent; dossier files are free to edit"
    fi
    exit 0 ;;
esac

cmd="$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)" \
  || { echo "risky-command-guard: bad payload -- failing open" >&2; exit 0; }
[ -z "$cmd" ] && exit 0

decision=""   # "", ask, deny — deny wins
reasons=()
gh_own_write=""
TF_CARD="Jet runs it: hand over the exact command, what it changes, which workspace/project, and what to paste back"

flag() {
  local level="$1" why="$2"
  reasons+=("$why")
  if [ "$level" = deny ] || [ -z "$decision" ]; then
    [ "$decision" = deny ] || decision="$level"
  fi
}

# The command splitter: the wrapper table (strip_prefixes, first_word), the
# quote and heredoc passes and the segment split. Resolved through the link,
# since scripts are stowed file by file and a new sibling only appears in
# ~/.config/scripts/tmux after a re-stow.
# shellcheck source=lib-cmd-split.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib-cmd-split.sh" 2>/dev/null \
  || { echo "risky-command-guard: lib-cmd-split.sh not found -- failing open" >&2; exit 0; }
# The gh owner lookup, shared with the gh router. Without it no owner reads as
# own, so gh write actions ask.
# shellcheck source=lib-gh-owner.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/lib-gh-owner.sh" 2>/dev/null || {
  gh_owner() { :; }
  gh_owner_is_own() { return 1; }
}

rm_target_is_catastrophic() {
  local t="$1"
  t="${t%\"}"; t="${t#\"}"; t="${t%\'}"; t="${t#\'}"
  t="${t//\$\{HOME\}/\$HOME}"
  t="${t%/\*}"; t="${t%/}"
  # a $( ) that prints nothing leaves its parent: `rm -rf ~/code/$(…)` can
  # delete ~/code, so a trailing /_subst_ is judged as that parent
  local u="$t"
  while [[ "$u" == *"$SUBST" ]]; do u="${u%"$SUBST"}"; done
  [[ "$u" == */ ]] && t="${u%/}"
  case "$t" in
    ''|'~'|'$HOME'|"$HOME"|/home) return 0 ;;  # '' is what / and /* strip to
    /tmp) return 0 ;;
  esac
  [[ "$t" =~ ^/tmp/tmux-[0-9]+$ ]] && return 0  # the tmux socket dir: every session unreachable
  local sub
  for sub in code code/tasks code/notes code/dotfiles .claude .config; do
    case "$t" in
      "~/$sub"|"\$HOME/$sub"|"$HOME/$sub") return 0 ;;
    esac
  done
  return 1
}

# Agent scratch that is deleted all day and holds nothing of Jet's: clean-room
# copies, session scratchpads, code-review run folders. A target counts only
# when its literal text says so. No variable but $HOME is trusted: knowing what
# `$S` holds when rm runs needs real data-flow analysis (the 2026-07-10 wipe
# was a "scratch" variable a sourced script had re-pointed at ~/code), and
# regexes over text kept missing forms.
rm_target_is_scratch() {
  local t="$1" r
  if [ $home_trusted = 1 ]; then t="${t//\$\{HOME\}/$HOME}"; t="${t//\$HOME/$HOME}"; fi
  [[ "$t" == "~/"* ]] && t="$HOME/${t#\~/}"
  # a space can split into extra targets; .. and /./ climb or name the root
  # a $( ) (also inside a scratch variable's value) can come out empty
  [[ "$t" == *"$SEP"* || "$t" == *[[:space:]]* || "$t" == *'$'* || "$t" == *"$SUBST"* ]] && return 1
  [[ "$t" == *..* || "/$t/" == */./* ]] && return 1
  scratch_text "$t" || return 1
  # a symlink inside scratch (a clean-room copy of logs/ -> the main checkout)
  # would delete its target's contents
  r="$(realpath -m -- "$t" 2>/dev/null)" || return 1
  scratch_text "$r"
}

scratch_text() {
  local t="$1"
  # $SEP (never in a typed path) stands in for ~/.cleanroom so /cleanroom/x can't match
  case "$t" in "$HOME/.cleanroom/"*) t="${SEP}cleanroom/${t#"$HOME/.cleanroom/"}" ;; esac
  [[ "$t" =~ ^(/tmp/claude-[0-9]+|/tmp/compound-engineering-[0-9]+|${SEP}cleanroom)/[^/*?[{}]+(/.*)?$ ]]
}

# mv into scratch then rm -r of it deletes something that was never scratch
moves_into_scratch() {
  local seg dest
  for seg in "${segments[@]}"; do
    # shellcheck disable=SC2086
    set -f; set -- $seg; set +f
    [ $# -eq 0 ] && continue
    seg="$(strip_prefixes "$@")"
    set -f; set -- $seg; set +f
    [ "${1:-}" = mv ] || [[ "${1:-}" == */mv ]] || continue
    shift
    dest=""   # -t DIR / --target-directory=DIR, else the last operand
    while [ $# -gt 0 ]; do
      case "$1" in
        -t) dest="${2:-}"; break ;;
        --target-directory=*) dest="${1#*=}"; break ;;
        -*) ;;
        *) dest="$1" ;;
      esac
      shift
    done
    dest="${dest//\$\{HOME\}/$HOME}"; dest="${dest//\$HOME/$HOME}"
    [[ "$dest" == "~/"* ]] && dest="$HOME/${dest#\~/}"
    case "$dest" in /tmp/claude-*|/tmp/compound-engineering-*|"$HOME/.cleanroom"*) return 0 ;; esac
  done
  return 1
}

# A cloud CLI call that only reads: true when it may run without asking.
# gcloud: a read verb among the positional words and no write verb anywhere,
# so a resource named "list" after "delete" still asks; `gcloud deploy
# <pipeline noun> list|describe` is the one read under a write verb. gsutil and bq: the
# first positional word is the verb. Flags that take a value are skipped so
# the value isn't read as a verb; anything unclear asks.
cloud_read_only() {
  local tool="$1" a pos=() dry=0 skip=0
  shift
  for a in "$@"; do
    if [ $skip = 1 ]; then skip=0; continue; fi
    case "$a" in
      *"$SUBST"*) return 1 ;;
      --dry_run|--dry-run|--dry_run=true) dry=1 ;;
      --*=*) ;;
      --project|--account|--region|--zone|--location|--format|--filter|--configuration|--impersonate-service-account|--limit|--sort-by|--page-size|--verbosity|--project_id|--dataset_id|--max_results|-u|-o|-p|-n) skip=1 ;;
      -*) ;;
      *) pos+=("$a") ;;
    esac
  done
  [ ${#pos[@]} -gt 0 ] || return 1
  case "$tool" in
    gcloud)
      local read=0
      # Cloud Deploy reads (`gcloud deploy releases list`): only with deploy
      # as the first positional word and one of these nouns after it; deploy
      # stays a write verb everywhere else (`gcloud run deploy list` deploys
      # a service named "list")
      if [ "${pos[0]}" = deploy ]; then
        case "${pos[1]:-}" in
          delivery-pipelines|targets|releases|rollouts|automations|job-runs)
            case "${pos[2]:-}" in list|describe) pos=("${pos[@]:2}") ;; esac ;;
        esac
      fi
      for a in "${pos[@]}"; do
        case "$a" in
          list|describe|get-iam-policy|ls|read|get-value|info|version|list-grantable-roles|tail) read=1 ;;
          delete|create|update|deploy|set|unset|add|remove|ssh|scp|execute|import|export|patch|enable|disable|start|stop|reset|resize|cancel|submit|call|publish|cp|mv|rm|rsync|login|revoke|activate-service-account|configure-docker|print-access-token|print-identity-token|access|set-iam-policy|add-iam-policy-binding|remove-iam-policy-binding|suspend|resume|restart|restore|rollback|promote|failover|undelete|apply|attach|detach|connect|proxy|tunnel|upload|download|sign-url|generate|replace|move|clone|wait|init) return 1 ;;
        esac
      done
      [ $read = 1 ] ;;
    gsutil)
      case "${pos[0]}" in ls|du|stat) return 0 ;; esac
      return 1 ;;
    bq)
      case "${pos[0]}" in
        ls|show) return 0 ;;
        query) [ $dry = 1 ] ;;
        *) return 1 ;;
      esac ;;
    *) return 1 ;;
  esac
}

# --- variables and directories the guard can resolve ------------------------
# A scratch variable (Jet, 2026-12-03): in `S=/tmp/claude-1000/<id>/scratchpad;
# rm -rf $S/x`, $S stands for its literal path when S is assigned exactly
# once, as a statement of its own that always runs (nothing conditional, no
# loop, group or subshell before it) or inside an unbroken && chain nothing
# after it reads, to a literal agent-scratch path, before
# its first use, and nothing in the command can re-point it (source, eval,
# read, for, +=, a second assignment). Any other variable stays unknown: the
# 2026-07-10 wipe was a "scratch" variable a sourced script re-pointed.
declare -A SVARS=()
REPOINT_WORDS='for|read|unset|local|declare|typeset|readonly|mapfile|readarray|getopts|printf'
find_scratch_vars() {
  [ "$home_trusted" = 1 ] || return 0
  # a non-empty IFS splits an unquoted $S into other targets
  local ifs_re='(^|[^[:alnum:]_])IFS\+?=[^[:space:];&|]'
  [[ "$filtered" =~ $ifs_re ]] && return 0
  local rest="$main_text" pre="" stmt sep prev=";" compound=0 w name val ok rp_re
  local list_ok=1 chain_ok after csep
  local -a words
  local st_re='^([^;&|'$'\n'']*)(&&|\|\||[;&|'$'\n''])?'
  local comp_re='(^|[^[:alnum:]_])(if|then|else|elif|fi|for|while|until|do|done|case|esac|select|function|coproc)([^[:alnum:]_]|$)|[(){}]'
  while [ -n "$rest" ]; do
    [[ "$rest" =~ $st_re ]] || break
    stmt="${BASH_REMATCH[1]}" sep="${BASH_REMATCH[2]}"
    rest="${rest:${#BASH_REMATCH[0]}}"
    # `cd /x && S=<scratch> && rm -rf "$S/y"`: an assignment inside an
    # unbroken && chain runs exactly when the rest of the chain does. It
    # counts only when nothing before it in the list is joined by || or |,
    # and nothing after the chain (or in code lifted from quotes) reads S.
    chain_ok=0
    if [ $compound = 0 ] && [ "$prev" = "&&" ] && [ $list_ok = 1 ] && [[ "$sep" == "&&" || -z "$sep" ]]; then
      chain_ok=1 after="$rest" csep="$sep"
      while [ "$csep" = "&&" ] && [[ "$after" =~ $st_re ]]; do
        csep="${BASH_REMATCH[2]}" after="${after:${#BASH_REMATCH[0]}}"
      done
      after+=$'\n'"${filtered#"$main_text"}"
    fi
    if [ $compound = 0 ] && { [[ "$prev" == ";" || "$prev" == $'\n' ]] || [ $chain_ok = 1 ]; } && [[ "$sep" != "|" && "$sep" != "&" ]]; then
      set -f; read -ra words <<<"$stmt"; set +f
      [ "${words[0]:-}" = export ] && words=("${words[@]:1}")
      ok=${#words[@]}
      for w in "${words[@]}"; do [[ "$w" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]] || ok=0; done
      if [ "$ok" != 0 ]; then
        for w in "${words[@]}"; do
          name="${w%%=*}" val="${w#*=}"
          [[ "$val" == "~/"* ]] && val="$HOME/${val#\~/}"
          val="${val//\$\{HOME\}/$HOME}"; val="${val//\$HOME/$HOME}"
          rm_target_is_scratch "$val" || continue
          [[ "$pre" =~ \$\{?$name([^[:alnum:]_]|$) ]] && continue
          [ $chain_ok = 1 ] && [[ "$after" =~ \$\{?$name([^[:alnum:]_]|$) ]] && continue
          [ "$(assign_count "$name")" = 1 ] || continue
          [[ "$filtered" == *"\${$name="* || "$filtered" == *"\${$name:="* ]] && continue
          rp_re='(^|[^[:alnum:]_])('"$REPOINT_WORDS"')[^;&|'$'\n'']*[[:space:]]'"$name"'([^[:alnum:]_]|$)'
          [[ "$filtered" =~ $rp_re ]] && continue
          SVARS[$name]="$val"
        done
      fi
    fi
    [[ "$stmt" =~ $comp_re ]] && compound=1
    case "$sep" in ';'|$'\n') list_ok=1 ;; '&&') ;; *) list_ok=0 ;; esac
    pre+="$stmt$sep"; prev="$sep"
    [ -z "$sep" ] && break
  done
}

# assign_count NAME: how many `NAME=` or `NAME+=` the whole command holds
assign_count() {
  local t="$filtered" n=0
  while [[ "$t" =~ (^|[^[:alnum:]_\$])$1(\[[^]]*\])?\+?=(.*) ]]; do n=$((n + 1)); t="${BASH_REMATCH[3]}"; done
  printf '%s' "$n"
}

# unassigned_var WORD: print the first variable WORD expands that the
# command never assigns (no NAME=, loop, read, local...) and the environment
# doesn't set; ${S:?} and ${S?} stop the command instead of expanding empty.
# Nothing when the command sources or evals something, which may assign it.
unassigned_var() {
  local t="$1" n rest rp_re
  [ "$home_trusted" = 1 ] || return 1
  while [[ "$t" =~ \$(\{?)([A-Za-z_][A-Za-z0-9_]*)(.*) ]]; do
    n="${BASH_REMATCH[2]}" rest="${BASH_REMATCH[3]}" t="${BASH_REMATCH[3]}"
    [ -n "${BASH_REMATCH[1]}" ] && [[ "$rest" == '?'* || "$rest" == ':?'* ]] && continue
    [ -n "${!n+set}" ] && continue
    [ "$(assign_count "$n")" = 0 ] || continue
    [ -n "${LOOPS[$n]+set}" ] && continue
    rp_re='(^|[^[:alnum:]_])('"$REPOINT_WORDS"')[^;&|'$'\n'']*[[:space:]]'"$n"'([^[:alnum:]_]|$)'
    [[ "$filtered" =~ $rp_re ]] && continue
    printf '%s' "$n"; return 0
  done
  return 1
}

# expand_vars WORD: WORD with every scratch variable ($S, ${S}) replaced by
# its path; other variables are left as they are
expand_vars() {
  local w="$1" n
  for n in "${!SVARS[@]}"; do
    w="${w//\$\{$n\}/"${SVARS[$n]}"}"
    while [[ "$w" =~ ^(.*)\$$n([^[:alnum:]_].*)?$ ]]; do w="${BASH_REMATCH[1]}${SVARS[$n]}${BASH_REMATCH[2]}"; done
  done
  printf '%s' "$w"
}

# Loop lists: `for b in feat-a feat-b; do git push origin "$b"; done` pushes
# only those literal branches. LOOPS[b] holds the words, or is empty when the
# list isn't literal or b is assigned anywhere else.
declare -A LOOPS=()
find_loop_lists() {
  local t="$filtered" name list ok
  local re='(^|[^[:alnum:]_])for[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)[[:space:]]+in[[:space:]]+([^;&|'$'\n'']*)(.*)'
  while [[ "$t" =~ $re ]]; do
    name="${BASH_REMATCH[2]}" list="${BASH_REMATCH[3]}" t="${BASH_REMATCH[4]}"
    ok=1
    [[ "$list" == *'$'* || "$list" == *"$SUBST"* || "$list" == *[*?[]* || "$list" == *"$SEP"* ]] && ok=0
    [ "$(assign_count "$name")" = 0 ] || ok=0
    [ -n "${LOOPS[$name]+set}" ] && ok=0   # a second loop over the same name
    if [ $ok = 1 ]; then LOOPS[$name]="$list"; else LOOPS[$name]=""; fi
  done
}

# The directory a git command runs in: the session's cwd, moved by each cd
# in order. UNKNOWN_DIR when a cd target can't be read from the text.
UNKNOWN_DIR='?'
resolve_dir() { # PATH -> absolute path against $cur_dir, or UNKNOWN_DIR
  local d
  d="$(expand_vars "$1")"; d="${d//$SEP/ }"
  [ "$d" = "~" ] && d="$HOME"
  [[ "$d" == "~/"* ]] && d="$HOME/${d#\~/}"
  if [ "$home_trusted" = 1 ]; then d="${d//\$\{HOME\}/$HOME}"; d="${d//\$HOME/$HOME}"; fi
  if [[ "$d" == *'$'* || "$d" == *"$SUBST"* || "$d" == *[*?[]* || -z "$d" ]]; then printf '%s' "$UNKNOWN_DIR"; return; fi
  if [[ "$d" != /* ]]; then
    [ "$cur_dir" = "$UNKNOWN_DIR" ] && { printf '%s' "$UNKNOWN_DIR"; return; }
    d="$cur_dir/$d"
  fi
  realpath -m -- "$d" 2>/dev/null || printf '%s' "$UNKNOWN_DIR"
}
track_cd() {
  local -a w
  local a t=""
  set -f; read -ra w <<<"$1"; set +f
  [ ${#w[@]} -gt 0 ] || return 0
  set -f; read -ra w <<<"$(strip_prefixes "${w[@]}")"; set +f
  case "${w[0]:-}" in
    cd|pushd) ;;
    popd) cur_dir="$UNKNOWN_DIR"; return ;;
    *) return ;;
  esac
  [ "$cd_in_subshell" = 1 ] && { cur_dir="$UNKNOWN_DIR"; return; }
  for a in "${w[@]:1}"; do case "$a" in -[LPe@]*|--) ;; *) t="$a"; break ;; esac; done
  [ -z "$t" ] && t="$HOME"
  [ "$t" = - ] && { cur_dir="$UNKNOWN_DIR"; return; }
  cur_dir="$(resolve_dir "$t")"
  # a cd that fails leaves the shell where it was, and only `&&` stops the
  # commands after it
  local s="${1%"${1##*[![:space:]]}"}"
  if [ "$cur_dir" != "$UNKNOWN_DIR" ] && [ ! -d "$cur_dir" ] \
    && [[ "$filtered" != *"$s&&"* && "$filtered" != *"$s &&"* ]]; then
    cur_dir="$UNKNOWN_DIR"
  fi
}

# --- git: uncommitted work, and branches other sessions use (2026-12-03) ----
# Destructive git rested only on the auto-mode classifier, which let the same
# command through minutes after blocking it (seen in that replay). A
# target is judged by whose it is: agent scratch and the session's own
# worktree (the one Claude started in, CLAUDE_PROJECT_DIR) are the agent's;
# a main checkout it didn't start in is shared; a sibling worktree is someone
# else's while another tmux session has a pane in it.
own_top="" own_top_loaded=0
load_own_top() {
  [ $own_top_loaded = 1 ] && return; own_top_loaded=1
  own_top="$(git -C "${CLAUDE_PROJECT_DIR:-${payload_cwd:-$PWD}}" rev-parse --show-toplevel 2>/dev/null)"
}
pane_lines="" own_session="" panes_loaded=0
load_panes() {
  [ $panes_loaded = 1 ] && return; panes_loaded=1
  command -v tmux >/dev/null 2>&1 || return 0
  if [ -n "${TMUX:-}" ] && [ -n "${TMUX_PANE:-}" ]; then
    own_session="$(timeout 2 tmux display -p -t "$TMUX_PANE" '#S' 2>/dev/null)"
  fi
  # no server, or none reachable: nobody else is working anywhere
  # a session name never holds a colon; tmux 3.4 prints a tab in -F as _
  pane_lines="$(timeout 2 tmux list-panes -a -F '#{session_name}:#{pane_current_path}' 2>/dev/null)"
}
# live_owner DIR: the first tmux session, other than this one, with a pane in DIR
live_owner() {
  local line name path
  while IFS= read -r line; do
    name="${line%%:*}" path="${line#*:}"
    [ -n "$path" ] && [ "$name" != "$own_session" ] || continue
    [[ "$path/" == "$1/"* ]] && { printf '%s' "$name"; return 0; }
  done <<<"$pane_lines"
  return 1
}
git_dirty() { [ -n "$(git -C "$1" status --porcelain 2>/dev/null | head -n 1)" ]; }
# git_kind DIR: sets gk_kind (unknown scratch norepo own main busy other),
# gk_top and gk_owner
git_kind() {
  local d="$1" gd cd
  gk_top="" gk_owner=""
  [ "$d" = "$UNKNOWN_DIR" ] && { gk_kind=unknown; return; }
  scratch_text "$d" && { gk_kind=scratch; return; }
  gk_top="$(git -C "$d" rev-parse --show-toplevel 2>/dev/null)"
  [ -n "$gk_top" ] || { gk_kind=norepo; return; }
  load_own_top
  [ "$gk_top" = "$own_top" ] && { gk_kind=own; return; }
  gd="$(git -C "$d" rev-parse --path-format=absolute --git-dir 2>/dev/null)"
  cd="$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  [ -n "$gd" ] && [ "$gd" = "$cd" ] && { gk_kind=main; return; }
  load_panes
  gk_owner="$(live_owner "$gk_top")" && { gk_kind=busy; return; }
  gk_kind=other
}

# branch_tips_on_remote TOP NAME...: every NAME is a literal local branch
# that no worktree has checked out, and a remote-tracking ref contains its
# tip (`git branch -D` drops the branch's reflog, so only a remote copy
# keeps the commits; a squash-merged PR's head stays on the remote)
branch_tips_on_remote() {
  local top="$1" n tip wts
  shift
  [ $# -gt 0 ] || return 1
  wts="$(git -C "$top" worktree list --porcelain 2>/dev/null)"
  for n in "$@"; do
    [[ "$n" =~ ^[A-Za-z0-9._/-]+$ && "$n" != -* ]] || return 1
    [[ $'\n'"$wts"$'\n' == *$'\n'"branch refs/heads/$n"$'\n'* ]] && return 1
    tip="$(git -C "$top" rev-parse -q --verify "refs/heads/$n^{commit}" 2>/dev/null)" || return 1
    [ -n "$(git -C "$top" branch -r --contains "$tip" 2>/dev/null | head -n 1)" ] || return 1
  done
}

# check_git_target ARGS: the words after `git`
check_git_target() {
  local sub="" gdir="" unk=0 dir a class="" pathless=0 what force=0 dry=0 dd=0 staged=0 wt=0 ign=0
  local -a paths=()
  while [ $# -gt 0 ]; do
    case "$1" in
      -C) gdir="${2:-}"; shift; [ $# -gt 0 ] && shift ;;
      -c|--namespace|--exec-path|--config-env) shift; [ $# -gt 0 ] && shift ;;
      --git-dir|--work-tree) unk=1; shift; [ $# -gt 0 ] && shift ;;
      --git-dir=*|--work-tree=*) unk=1; shift ;;
      -*) shift ;;
      *) sub="$1"; shift; break ;;
    esac
  done
  dir="$cur_dir"
  [ -n "$gdir" ] && dir="$(resolve_dir "$gdir")"
  [ $unk = 1 ] && dir="$UNKNOWN_DIR"
  what="git $sub"
  case "$sub" in
    stash) check_git_stash "$dir" "$@"; return ;;
    worktree) check_git_worktree_remove "$dir" "$@"; return ;;
    reset)
      for a in "$@"; do [ "$a" = --hard ] && { class=discard; pathless=1; what="git reset --hard"; }; done ;;
    clean)
      while [ $# -gt 0 ]; do
        case "$1" in
          -e|--exclude) shift ;;
          -e?*) ;; # an attached pattern (-e.env): its letters aren't flags
          --force) force=1 ;;
          --dry-run) dry=1 ;;
          --*) ;;
          -*) [[ "$1" == *f* ]] && force=1; [[ "$1" == *n* ]] && dry=1; [[ "$1" == *[xX]* ]] && ign=1 ;;
          *) paths+=("$1") ;;
        esac
        [ $# -gt 0 ] && shift
      done
      if [ $force = 1 ] && [ $dry = 0 ]; then
        class=discard what="git clean -f"
        [ $ign = 1 ] && what="git clean -x"
      fi ;;
    checkout|restore|switch)
      for a in "$@"; do
        if [ $dd = 1 ]; then paths+=("$a"); continue; fi
        case "$a" in
          --) dd=1 ;;
          -S|--staged) staged=1 ;;
          -W|--worktree) wt=1 ;;
          -f|--force|--discard-changes) pathless=1 ;;
          -*) ;;
          *) paths+=("$a") ;;
        esac
      done
      case "$sub" in
        restore) [ $staged = 1 ] && [ $wt = 0 ] && return; class=discard ;;
        checkout) if [ $dd = 1 ] || [ $pathless = 1 ]; then class=discard; else class=move; fi ;;
        switch) class=move ;;
      esac ;;
    cherry-pick) class=move ;;
    branch)
      local del=0 frc=0
      for a in "$@"; do
        case "$a" in
          --delete) del=1 ;; --force) frc=1 ;;
          --*) ;;
          -*) [[ "$a" == *D* ]] && { del=1; frc=1; }; [[ "$a" == *d* ]] && del=1; [[ "$a" == *f* ]] && frc=1 ;;
          *) paths+=("$a") ;;
        esac
      done
      [ $del = 1 ] && [ $frc = 1 ] && { class=move; what="git branch -D"; } ;;
  esac
  [ -n "$class" ] || return 0
  # the whole tree: no path (xargs may add every file), `.`, or a file list
  # from a variable or $( ) (`git checkout -- $(git diff --name-only)`)
  case "$sub" in
    clean|checkout|restore)
      [ "$class" = discard ] && [ ${#paths[@]} -eq 0 ] && pathless=1
      for a in "${paths[@]}"; do
        case "$a" in .|./|:/|'*'|':/*'|*'$'*|*"$SUBST"*) pathless=1 ;; esac
      done ;;
  esac
  git_kind "$dir"
  # paths from xargs are invisible to the guard, and naming them is always
  # possible: deny with the rewrite instead of asking (check_segment's
  # via_xargs, in scope here)
  if [ "${via_xargs:-0}" = 1 ] && [ "$class" = discard ] && [[ "$sub" == checkout || "$sub" == restore ]]; then
    case "$gk_kind" in
      scratch|norepo) ;;
      *) flag deny "$what with paths from xargs: the guard can't see which files it discards. Name the paths instead, git $sub -- <path>...; that named form is the sanctioned rewrite, so run it without asking"
         return ;;
    esac
  fi
  if [ "$what" = "git branch -D" ] && [[ "$gk_kind" == main || "$gk_kind" == busy ]] \
    && branch_tips_on_remote "$gk_top" "${paths[@]}"; then
    return 0
  fi
  case "$gk_kind" in
    scratch|norepo) ;;
    unknown) flag ask "$what in a directory the guard can't resolve (a cd or -C from a variable or \$( )), so it can't tell whose work it touches" ;;
    main) flag ask "$what in $gk_top, a main checkout this session didn't start in: other sessions share it, and their uncommitted work or checked-out branch would go; do it in your own worktree, or ask Jet" ;;
    busy) flag ask "$what in $gk_top, where tmux session $gk_owner is working right now" ;;
    *) if [ $ign = 1 ] && [ "$class" = discard ]; then
         flag ask "$what in $gk_top also deletes ignored files (.env, local databases, caches), which git status never lists and git can't bring back: drop -x, or ask Jet"
       elif [ $pathless = 1 ] && git_dirty "$gk_top"; then
         flag ask "$what discards every uncommitted change in $gk_top, and it has some: commit them first, or name the files to discard"
       fi ;;
  esac
}

# The stash stack is one per repo, shared by all its worktrees: a bare
# `git stash pop` can take another session's entry. Tagged pushes, and a drop
# of the entry the same command found by its tag (`git stash list | grep tag`),
# are the CLAUDE.md recipe and pass.
check_git_stash() {
  local dir="$1" op a tagged=0 ref=0
  shift
  case "${1:-}" in ''|-*) op=push ;; *) op="$1"; shift ;; esac
  case "$op" in
    push|save)
      for a in "$@"; do case "$a" in -m|--message|--message=*|-m?*) tagged=1 ;; esac; done
      if [ "$op" = save ]; then for a in "$@"; do case "$a" in -*) ;; *) tagged=1 ;; esac; done; fi
      [ $tagged = 1 ] && return ;;
    drop)
      # the ref must come from the lookup (a variable or $( )); a literal
      # stash@{N} is the top of the shared stack whatever was listed first
      for a in "$@"; do case "$a" in *'$'*|*"$SUBST"*) ref=1 ;; esac; done
      local look_re='stash[[:space:]]+list[^;&'$'\n'']*\|[[:space:]]*(grep|awk)'
      [ $ref = 1 ] && [[ "$filtered" =~ $look_re ]] && return ;;
    pop|clear|branch) ;;
    *) return ;;
  esac
  git_kind "$dir"
  case "$gk_kind" in scratch|norepo) return ;; esac
  flag ask "git stash $op acts on the top of the stash stack, which every worktree of the repo shares: use git stash push -m <tag>, then apply or drop the entry found by that tag in the same command"
}

# `git worktree remove --force` skips git's own check for uncommitted changes
check_git_worktree_remove() {
  local dir="$1" a force=0 t="" td save owner
  shift
  [ "${1:-}" = remove ] || return 0
  shift
  for a in "$@"; do case "$a" in -f|--force) force=1 ;; -*) ;; *) [ -z "$t" ] && t="$a" ;; esac; done
  [ $force = 1 ] && [ -n "$t" ] || return 0
  save="$cur_dir"; cur_dir="$dir"; td="$(resolve_dir "$t")"; cur_dir="$save"
  if [ "$td" = "$UNKNOWN_DIR" ]; then
    flag ask "git worktree remove --force of a worktree the guard can't resolve (a variable or \$( )): --force deletes its uncommitted changes"
    return
  fi
  scratch_text "$td" && return
  # git also takes a worktree's unique last path component (`remove -f busy`)
  if [ ! -d "$td" ]; then
    local w m=""
    while IFS= read -r w; do
      case "$w" in "worktree "*/"$t") m="${w#worktree }" ;; esac
    done < <(git -C "$dir" worktree list --porcelain 2>/dev/null)
    if [ -z "$m" ]; then
      flag ask "git worktree remove --force $t: the guard can't find that worktree to check it, and --force deletes its uncommitted changes"
      return
    fi
    td="$m"
  fi
  load_panes
  if owner="$(live_owner "$td")"; then
    flag ask "git worktree remove --force $td: tmux session $owner is working in it"
  elif git_dirty "$td"; then
    flag ask "git worktree remove --force $td: it has uncommitted changes, which --force deletes"
  fi
}

# loop_words REF: the words of the literal loop list REF ($b or ${b}) names,
# else REF itself
loop_words() {
  local n="$1"
  if [[ "$n" =~ ^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$ ]] && [ "${BASH_REMATCH[0]}" != '${'"${BASH_REMATCH[1]}" ] \
    && [ -n "${LOOPS[${BASH_REMATCH[1]}]:-}" ]; then
    # shellcheck disable=SC2086 # the list's words, which hold no glob characters
    printf '%s\n' ${LOOPS[${BASH_REMATCH[1]}]}
  else
    printf '%s\n' "$n"
  fi
}

# psql (Jet, 2026-12-03): against a local database (a docker container, the
# local socket, localhost) only writes ask: a script (-f, < file, a heredoc
# with a write) or a write statement in -c. Any other host is a shared
# database, which keeps the global rule: Jet runs the SQL.
check_psql() {
  local a prev="" host="" file=0 sqlw=0 text h unknown=""
  local -a hosts
  # PGHOST set before psql, here or by an earlier `export PGHOST=`
  local env_re='(^|[^[:alnum:]_])PGHOST=([^[:space:];&|]*)' pipe_re='(^|[^|])\|[^|;&'$'\n'']*(^|[[:space:]/])psql([[:space:]]|$)'
  [[ "$filtered" =~ $env_re ]] && host="${BASH_REMATCH[2]}"
  [[ "$filtered" =~ (^|[^[:alnum:]_])(PGSERVICE|PGHOSTADDR)= ]] && unknown="${BASH_REMATCH[2]}"
  while [ $# -gt 0 ] && [ "$1" != -- ]; do shift; done
  shift
  text=" ${*//$SEP/ } "
  for a in "$@"; do
    a="${a//$SEP/ }"
    case "$prev" in
      -h|--host) host="$a" ;;
      -c|--command|-v|--set|--variable) prev="$a"; continue ;;
    esac
    # a cluster of flags ends in the option that takes a value: `-Atc "$1"`
    # is -A -t -c, and "$1" is the SQL, not the database
    [[ "$a" =~ ^-[AabeEHlnqsStwWxX01z]+([cdfFhLopPRTUv].*)$ ]] && a="-${BASH_REMATCH[1]}"
    case "$a" in -c?*|--command=*|-v?*|--set=*|--variable=*) prev="$a"; continue ;; esac
    case "$a" in --dbname=*) a="${a#--dbname=}" ;; -d?*) a="${a#-d}" ;; esac
    # the connection comes from a variable or $( ): no telling where it goes
    [[ "$a" == *'$'* || "$a" == *"$SUBST"* ]] && unknown="$a"
    case "$a" in
      -f|--file|--file=*|-f?*) file=1 ;;
      --host=*) host="${a#--host=}" ;;
      -h?*) host="${a#-h}" ;;
      --guard-sql-write) sqlw=1 ;;
      postgres://*|postgresql://*)
        host="${a#*://}"; host="${host%%/*}"; host="${host##*@}"
        [[ "$host" == \[* ]] && host="${host%%]*}]" || host="${host%%:*}" ;;
      *service=*) unknown="$a" ;;
      *host=*) [[ "$a" =~ (^|[[:space:]])host=([^[:space:]]*) ]] && host="${BASH_REMATCH[2]}" ;;
    esac
    prev="$a"
  done
  if [ -n "$unknown" ]; then
    flag ask "psql to a database named by $unknown, which the guard can't read: SQL against a shared database is Jet's to run (hand over a read-only script)"
    return
  fi
  # libpq tries every host of a comma list
  IFS=, read -ra hosts <<<"$host"
  for h in "${hosts[@]}"; do
    case "$h" in
      ''|localhost|127.*|::1|'[::1]'|/*) ;;
      *) flag ask "psql to $h, which is not a local database: SQL against a shared database is Jet's to run (hand over a read-only script)"; return ;;
    esac
  done
  # SQL piped in (`cat x.sql | psql`) is a script like `< file`
  [[ "$filtered" =~ $pipe_re ]] && file=1
  local rd_re='[[:space:]]0?<[[:space:]]*[^<&([:space:]]'
  if [ $file = 1 ] || [ $sqlw = 1 ] || [[ "$text" =~ $rd_re ]] \
    || [[ "${code_text,,}" =~ $SQL_WRITE_RE ]]; then
    flag ask "psql runs a write script or statement (-f, < file, or INSERT/UPDATE/DELETE/DROP/TRUNCATE/ALTER/CREATE anywhere in the command, since the SQL may arrive through a variable or a function argument): writes are confirmed every time, read-only queries pass"
  fi
}

# An agent's own background processes (Jet, 2026-12-03): a job number, the
# shell's own job list, or a pid file in agent scratch. process_quotes turns
# `$(jobs -p)` and `$(cat FILE.pid)` into $SUBST stand-ins that say so.
kill_target_is_own() {
  local t="$1" pf n
  [[ "$t" =~ ^%[0-9]+$ ]] && return 0
  [ "$t" = "${SUBST}jobs" ] && return 0
  t="${t#\"}"; t="${t%\"}"
  [[ "$t" == '$!' || "$t" == '${!}' ]] && return 0
  if [[ "$t" =~ ^\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?$ ]]; then
    n="${BASH_REMATCH[1]}"
    [[ "$filtered" =~ (^|[^[:alnum:]_])$n=\$!([^[:alnum:]_]|$) ]] && [ "$(assign_count "$n")" = 1 ] && return 0
    return 1
  fi
  [[ "$t" =~ ^[0-9]+$ ]] && { pid_in_own_scope "$t"; return; }
  if [[ "$t" == "${SUBST}pidfile:"* ]]; then
    pf="$(expand_vars "${t#"${SUBST}pidfile:"}")"
    [[ "$pf" != /* && "$pf" != '~'* && "$cur_dir" != "$UNKNOWN_DIR" ]] && pf="$cur_dir/$pf"
    [[ "$pf" == *'$'* || "$pf" == *..* || "$pf" == *"$SEP"* || "$pf" == *"$SUBST"* ]] && return 1
    scratch_text "$pf" && scratch_text "$(realpath -m -- "$pf" 2>/dev/null)"
    return
  fi
  return 1
}
# A bare pid in this session's own cgroup: the claude() wrapper starts each
# session in its own wb-agent-*.scope, and everything the session starts
# stays there, even after setsid or nohup. Never claude itself or a process
# between it and this hook. Outside such a scope (claude run without the
# wrapper) nothing counts.
pid_in_own_scope() {
  local pid="$1" mine theirs p line
  read -r mine </proc/self/cgroup 2>/dev/null || return 1
  [[ "$mine" == */wb-agent-*.scope ]] || return 1
  read -r theirs <"/proc/$pid/cgroup" 2>/dev/null || return 1
  [ "$theirs" = "$mine" ] || return 1
  p=$$
  while [[ "$p" =~ ^[0-9]+$ ]] && [ "$p" -gt 1 ]; do
    [ "$p" = "$pid" ] && return 1
    read -r line <"/proc/$p/stat" 2>/dev/null || return 1
    line="${line##*) }"; read -r _ p _ <<<"$line"
  done
  return 0
}

# pkill -f "<full agent-scratch path>" matches only processes started from it
pkill_own_scratch() {
  local a pat="" f=0
  for a in "$@"; do
    case "$a" in
      -f|--full) f=1 ;;
      -[0-9]*|-[A-Z]*) ;;   # a signal
      -*) return 1 ;;
      *) [ -n "$pat" ] && return 1; pat="$a" ;;
    esac
  done
  [ $f = 1 ] && [ -n "$pat" ] || return 1
  pat="$(expand_vars "$pat")"
  [[ "$pat" == *[\\\$\*+?\(\)\[\]{}\|^]* || "$pat" == *..* || "$pat" == *"$SEP"* || "$pat" == *"$SUBST"* ]] && return 1
  scratch_text "$pat" || return 1
  # pkill matches the pattern anywhere in every command line, so it must
  # name one session's file, not a root that holds every session's scratch
  [[ "$pat" =~ ^/tmp/claude-[0-9]+/[^/]+/[^/]+/[^/]+ \
    || "$pat" =~ ^/tmp/compound-engineering-[0-9]+/[^/]+/[^/]+ \
    || "$pat" =~ ^$HOME/\.cleanroom/[^/]+/[^/]+ ]]
}

# wb takes a command with no session id and no Claude parent for Jet's, and
# anything the tmux server runs or types into a pane has neither.
tmux_hands_release() {
  local sub="$1" t=" ${2//$SEP/ } "
  local lead='(^|[[:space:];&|(/])'
  # the release spellings match anywhere in the text, so a path or prefix
  # glued to them still counts
  local rel_re='continue[[:space:]]+release([[:space:]]|$)|_continue-release|wbc_release'
  local hook_re="${lead}wb-continue-hook\\.sh[[:space:]]+release([[:space:]]|$)"
  local set_re="${lead}wb(\\.sh)?[[:space:]]+set[[:space:]](.*[[:space:]])?stage([[:space:]]|$)"
  if [[ "$t" =~ $rel_re || "$t" =~ $hook_re || "$t" =~ $set_re ]]; then
    flag deny "a restart release or stage move run or typed by tmux would pass for Jet's (no session id, no Claude parent); only Jet moves a task past a stopping stage. Run wb continue release directly: from a session it restarts the pane and moves nothing"
  elif [[ "$t" =~ [[:space:]]/wb-continue([[:space:]]|$) ]]; then
    flag deny "/wb-continue typed into a pane or given to a claude that tmux starts is a turn Claude records as Jet's, which moves the task off a stopping stage and opens a run; only Jet types it"
  fi
}

# Skipping git hooks (2026-12-17): the pre-commit hook holds the work-name
# denylist and the guard's own test suite, so commit/push --no-verify, commit
# -n (push -n is a dry run) and `git -c core.hooksPath=…` ask.
check_git_hookskip() { # <git args...>
  local a sub="" val i c
  while [ $# -gt 0 ]; do
    case "$1" in
      -c) val="${2:-}"; [ $# -gt 0 ] && shift ;;
      -c?*) val="${1#-c}" ;;
      -C|--git-dir|--work-tree|--namespace|--super-prefix|--config-env) shift ;;
      -*) ;;
      *) sub="$1"; shift; break ;;
    esac
    [[ "${val:-}" == [Cc][Oo][Rr][Ee].[Hh][Oo][Oo][Kk][Ss][Pp][Aa][Tt][Hh]=* ]] && {
      flag ask "git -c core.hooksPath=… skips the repo's hooks (the work-name denylist and test suites in pre-commit)"
      return
    }
    val=""
    [ $# -gt 0 ] && shift
  done
  case "$sub" in commit|push) ;; *) return ;; esac
  for a in "$@"; do
    [ "$a" = -- ] && break
    if [ "$a" = --no-verify ]; then
      flag ask "git $sub --no-verify skips the repo's hooks (the work-name denylist and test suites in pre-commit); fix what the hook reports instead"
      return
    fi
    # commit's -n is --no-verify, also in a cluster (-anm), up to the first
    # option that takes a value (-mn is the message "n")
    if [ "$sub" = commit ] && [[ "$a" =~ ^-[A-Za-z]+$ ]]; then
      for ((i = 1; i < ${#a}; i++)); do
        c="${a:i:1}"
        case "$c" in n) flag ask "git commit -n is --no-verify: it skips the repo's hooks (the work-name denylist and test suites in pre-commit)"; return ;; m|F|c|C|t|u|S) break ;; esac
      done
    fi
  done
}

# gh_body_file_ok PATH: a --body-file gh may post without a prompt: stdin, a
# path under the cwd, or one under this user's agent scratch
gh_body_file_ok() {
  local f="$1"
  [ "$f" = - ] && return 0
  [[ "$f" == *'$'* || "$f" == *'`'* || "$f" == '~'* || "/$f/" == */../* ]] && return 1
  [[ "$f" != /* || "$f" == "/tmp/claude-$(id -u)/"?* ]]
}
# gh_origin_is_target DIR: gh would act on DIR's origin: origin is the only
# remote and no `gh repo set-default` points elsewhere
gh_origin_is_target() {
  local remotes res
  remotes="$(git -C "$1" remote 2>/dev/null)"
  [ "$remotes" = origin ] || return 1
  res="$(git -C "$1" config --get remote.origin.gh-resolved 2>/dev/null)"
  [ -z "$res" ] || [ "$res" = base ]
}

# gh write actions (2026-12-17): merging, reviewing, commenting on, closing or
# editing a PR or issue speaks for Jet on someone's repo. They ask unless the
# owner file marks the repo's owner `own`; an owner the guard can't read asks.
# The owner is read the way the gh router reads it (lib-gh-owner.sh), from the
# directory the command's cd's lead to and a GH_REPO set in its prefix.
GH_WRITES=' pr/merge pr/review pr/comment pr/close pr/reopen pr/edit pr/ready issue/create issue/comment issue/close issue/edit '
check_gh() { # <prefix words...> -- <gh args...>
  local -a pre=() args=() pos=()
  local a gh_repo="" owner dir skip=0 early_repo=0 files_ok=1 want_file=0 url_owner=""
  while [ $# -gt 0 ] && [ "$1" != -- ]; do pre+=("$1"); shift; done
  shift
  for a in "$@"; do
    a="${a//$SEP/ }"; a="${a#[\"\']}"; a="${a%[\"\']}"
    args+=("$a")
    # a repo flag's value is not the subcommand or verb (`gh -R o/r pr merge`)
    if [ $skip = 1 ]; then skip=0; [ ${#pos[@]} -lt 2 ] && early_repo=1; continue; fi
    if [ $want_file = 1 ]; then want_file=0; gh_body_file_ok "$a" || files_ok=0; continue; fi
    case "$a" in
      -R | --repo) skip=1 ;;
      -R?* | --repo=*) [ ${#pos[@]} -lt 2 ] && early_repo=1 ;;
      -F | --body-file) want_file=1 ;;
      -F?*) gh_body_file_ok "${a#-F}" || files_ok=0 ;;
      --body-file=*) gh_body_file_ok "${a#--body-file=}" || files_ok=0 ;;
      -*) ;;
      *) pos+=("$a") ;;
    esac
  done
  [ $want_file = 1 ] && files_ok=0
  [[ "$GH_WRITES" == *" ${pos[0]:-}/${pos[1]:-} "* ]] || return 0
  # a PR or issue URL (or OWNER/REPO#N) names the repo gh acts on
  for a in "${pos[@]:2}"; do
    if [[ "$a" =~ ^https?://[^/]+/([^/]*) ]] || [[ "$a" =~ ^([^/[:space:]]+)/[^/[:space:]]+#[0-9]+$ ]]; then
      url_owner="${BASH_REMATCH[1]}"; [ -n "$url_owner" ] || url_owner="?"
      break
    fi
  done
  gh_repo="${GH_REPO:-}"
  for a in "${pre[@]}"; do
    [[ "$a" == GH_REPO=* ]] && { gh_repo="${a#GH_REPO=}"; gh_repo="${gh_repo#[\"\']}"; gh_repo="${gh_repo%[\"\']}"; }
  done
  dir="$cur_dir"
  [ "$dir" = "$UNKNOWN_DIR" ] && dir=/
  owner="$(cd "$dir" 2>/dev/null || cd /; GH_REPO="$gh_repo" gh_owner "${args[@]}")"
  local repos=0
  for a in "${args[@]}"; do [[ "$a" =~ ^(-R|--repo)(=|$)|^-R. ]] && repos=$((repos + 1)); done
  if [ -n "$url_owner" ] && [ "${url_owner,,}" != "${owner,,}" ]; then
    flag ask "gh ${pos[0]} ${pos[1]} names $url_owner's repo in a URL, but the guard read the owner as ${owner:-unknown}; only owners marked own in ~/.config/gh-router/owners pass"
    return 0
  fi
  # owner read from origin: gh prefers an upstream remote or a set-default
  if [ -n "$owner" ] && [ "$repos" = 0 ] && [ -z "$gh_repo" ] && ! gh_origin_is_target "$dir"; then
    flag ask "gh ${pos[0]} ${pos[1]} runs in a clone with a remote besides origin or a gh default repo, so it may act on a repo other than $owner's; only owners marked own in ~/.config/gh-router/owners pass"
    return 0
  fi
  if gh_owner_is_own "$owner"; then
    # R15: the allow below needs one plain gh command. Here: nothing before
    # gh (no VAR=, env, timeout), at most one repo flag (gh takes the last
    # one and the owner was read from the first), the flag after the verb,
    # and any --body-file under the cwd or scratch.
    [ ${#pre[@]} -eq 0 ] && [ "$repos" -le 1 ] && [ $early_repo = 0 ] && [ $files_ok = 1 ] \
      && gh_own_write="gh ${pos[0]} ${pos[1]} on $owner's repo, marked own in ~/.config/gh-router/owners"
    return 0
  fi
  if [ -z "$owner" ]; then
    flag ask "gh ${pos[0]} ${pos[1]} speaks for Jet on a repo whose owner the guard can't read (a variable, an unresolved cd, or no GitHub origin); only owners marked own in ~/.config/gh-router/owners pass"
  else
    flag ask "gh ${pos[0]} ${pos[1]} speaks for Jet on $owner's repo; only owners marked own in ~/.config/gh-router/owners pass"
  fi
}

check_segment() {
  local seg="$1" w rest
  # shellcheck disable=SC2086 # word-splitting the segment is the intent
  set -f; set -- $seg; set +f
  [ $# -eq 0 ] && return
  local -a orig=("$@") sets=()
  local k
  seg="$(strip_prefixes "$@")"
  set -f; set -- $seg; set +f
  # the leading words strip_prefixes removed: assignments, wrappers and
  # their options
  local -a prefix=("${orig[@]:0:${#orig[@]}-$#}")
  # TF_CLI_ARGS* adds flags to every later terraform call. It counts where it
  # sets a variable (`TF_CLI_ARGS=… cmd`, `env TF_CLI_ARGS=…`, `export …`,
  # `make deploy TF_CLI_ARGS=…`, `docker run -e TF_CLI_ARGS=…`), not where a
  # commit message or a grep pattern only mentions it.
  sets=("${prefix[@]}")
  k="${1:-}"
  case "${k##*/}" in
    export|declare|typeset|local|readonly|make|gmake) sets+=("${@:2}") ;;
    docker|podman)
      local prev=""
      for k in "${@:2}"; do
        case "$prev" in -e|--env) sets+=("$k") ;; esac
        case "$k" in --env=*) sets+=("${k#--env=}") ;; -e?*) sets+=("${k#-e}") ;; esac
        prev="$k"
      done ;;
  esac
  for k in "${sets[@]}"; do
    if [[ "${k//$SEP/ }" =~ ^TF_CLI_ARGS[A-Za-z_]*=.*(-auto-approve|-lock=(0|f|F|false|FALSE|False)([[:space:]]|$)) ]]; then
      flag deny "TF_CLI_ARGS carrying ${BASH_REMATCH[1]} makes terraform skip its review step or state lock; $TF_CARD"
    fi
  done
  [ $# -eq 0 ] && return
  local via_xargs=0   # xargs appends targets from stdin the guard never sees
  for k in "${prefix[@]}"; do [ "${k##*/}" = xargs ] && via_xargs=1; done
  w="${1##*/}"; w="${w//\\/}"; shift
  rest=" $* "
  rest="${rest//$SEP/ }"

  case "$w" in
    git|gh|pgh|echo|printf) ;;
    *)
      local lower="${w,,}${rest,,}"
      if [[ "$lower" =~ (^|[^[:alnum:]_])(drop[[:space:]]+(table|database|schema)|truncate[[:space:]]+table)[[:space:]] ]] \
        || [[ "$w$rest" =~ (^|[^[:alnum:]_])TRUNCATE[[:space:]]+[[:alnum:]_\`\"] ]]; then
        flag ask "SQL DROP/TRUNCATE: drops are confirmed every time"
      fi ;;
  esac

  case "$w" in
    tmux)
      local has_socket=0
      [[ "$rest" =~ [[:space:]]-[LS] ]] && has_socket=1
      if [[ "$rest" =~ [[:space:]]kill-ser[a-z]*[[:space:]] ]]; then
        if [ $has_socket = 0 ]; then
          flag deny "tmux kill-server with no literal -L/-S socket would kill the real tmux server and every wb session (2026-10-25 incident). Use a fixed, quoted private socket: tmux -L \"test-\$\$\" -f /dev/null ..."
        fi
      elif [ $has_socket = 0 ] && [[ "$rest" =~ [[:space:]](kill-session|kill-window|kill-pane|killw|killp)[[:space:]] ]]; then
        local what="${BASH_REMATCH[1]}"
        if [[ "$rest" =~ [[:space:]]kill-session[[:space:]](.*[[:space:]])?-[A-Za-z]*a[A-Za-z]*[[:space:]] ]]; then
          flag deny "tmux kill-session -a on the default server kills every other wb session"
        else
          flag ask "tmux $what on the default server targets a real session"
        fi
      fi
      # an unquoted command after new-window, run-shell, send-keys…: tmux runs
      # (or types) it; quoted text was already lifted by process_quotes
      local sub="" vals=""
      while [ $# -gt 0 ]; do
        case "$1" in
          -[LSf]) shift; [ $# -gt 0 ] && shift ;;
          -*) shift ;;
          *) sub="$1"; shift; break ;;
        esac
      done
      if [ -n "$sub" ] && [ "${TMUX_RUN_VALS[$sub]+set}" ]; then vals="${TMUX_RUN_VALS[$sub]}"; else sub=""; fi
      if [ -n "$sub" ]; then
        while [ $# -gt 0 ]; do
          case "$1" in
            --) shift; break ;;
            -?*) if [[ "$1" =~ ^-[A-Za-z]$ ]] && [[ "$vals" == *"${1:1}"* ]]; then shift; fi; [ $# -gt 0 ] && shift ;;
            *) break ;;
          esac
        done
        if [ $# -gt 0 ]; then
          tmux_hands_release "$sub" "$*"
          check_segment "$*"
        fi
      fi
      ;;
    pkill|killall)
      if [[ "$rest" =~ [[:space:]](-u|--user)[[:space:]] ]] \
        || [[ "$rest" =~ (^|[[:space:]/])(tmux|claude|zsh|bash|sh|ghostty|node|systemd)([[:space:]]|$) ]]; then
        flag deny "$w aimed at tmux/claude/a shell/ghostty/node/a user would take down live sessions"
      elif [ "$w" = pkill ] && pkill_own_scratch "$@"; then
        :
      else
        flag ask "$w: process kills are confirmed every time (no ask for pkill -f \"<full agent-scratch path>\")"
      fi
      ;;
    kill)
      # skip the signal spec so only targets are judged: `kill -1 PID` is SIGHUP
      local args=("$@") i=0 t hit=0
      case "${args[0]:-}" in
        -l|-L|--list|--table) return ;;
        -s|-n|--signal) i=2 ;;
        --) i=0 ;;
        -*) i=1 ;;
      esac
      [ "${args[$i]:-}" = "--" ] && i=$((i + 1))
      local own=1 n=0
      for t in "${args[@]:$i}"; do
        [ "$t" = -1 ] && hit=1
        [[ "$t" =~ ^[0-9]*(\&[>]|[<>]) ]] && continue   # a redirection, not a target
        n=$((n + 1))
        kill_target_is_own "$t" || own=0
      done
      if [ $hit = 1 ]; then
        flag deny "kill with target -1 signals every process you own"
      elif [ $own = 0 ] || [ $n = 0 ]; then
        flag ask "kill: process kills are confirmed every time (no ask for the agent's own jobs: kill %N, kill \$(jobs -p), kill \$!, p=\$!; kill \$p, kill \$(cat <agent-scratch>/x.pid), or a pid in this session's own cgroup)"
      fi
      ;;
    rm)
      local a recursive=0 targets=()
      for a in "$@"; do
        case "$a" in
          --recursive) recursive=1 ;;
          --*) ;;
          -*[rR]*) recursive=1 ;;
          -*) ;;
          *) targets+=("$a") ;;
        esac
      done
      if [ $recursive = 1 ]; then
        local hit=0 scratch=1 unset_v=""
        for a in "${targets[@]}"; do
          rm_target_is_catastrophic "$a" && hit=1
          [ -z "$unset_v" ] && unset_v="$(unassigned_var "$a")"
          # a $( ) in the target adds or reshapes targets after the guard
          # has read the text
          [[ "$a" == *"$SUBST"* ]] && scratch=0
          rm_target_is_scratch "$(expand_vars "$a")" || scratch=0
        done
        [ ${#targets[@]} -eq 0 ] || [ $via_xargs = 1 ] || [ $mv_scratch = 1 ] && scratch=0
        if [ $hit = 1 ]; then
          flag deny "rm -r of /, home, ~/code, the task/notes store, dotfiles, ~/.claude, ~/.config, /tmp or the tmux socket dir"
        elif [ -n "$unset_v" ]; then
          flag deny "rm -r of \$$unset_v, which this command never assigns: shell variables don't carry between Bash calls, so it expands empty and the delete lands on the path around it. Write \"\${$unset_v:?}/...\" or assign the literal path first in the same command; that named form is the sanctioned rewrite, so send it without asking"
        elif [ $scratch = 1 ]; then
          :
        else
          flag ask "rm -r: recursive deletes are confirmed every time (no ask for agent scratch: a literal path like rm -rf /tmp/claude-\$UID/<dir> or ~/.cleanroom/<dir>, or a variable assigned one at the start of the same command, S=/tmp/claude-\$UID/<dir>; rm -rf \$S/x)"
        fi
      fi
      ;;
    find)
      [[ "$rest" =~ [[:space:]]-delete[[:space:]] ]] && flag ask "find -delete: recursive deletes are confirmed every time"
      local a on=0 sub=()
      for a in "$@"; do
        if [ $on = 1 ]; then
          case "$a" in
            ';'|'\;'|'\'|'+') on=0; [ ${#sub[@]} -gt 0 ] && check_segment "${sub[*]}"; sub=() ;;
            *) sub+=("$a") ;;
          esac
        else
          case "$a" in -exec|-execdir|-ok|-okdir) on=1 ;; esac
        fi
      done
      [ ${#sub[@]} -gt 0 ] && check_segment "${sub[*]}"
      ;;
    ssh)
      # an unquoted remote command: skip ssh's options and the host
      while [ $# -gt 0 ]; do
        case "$1" in
          -[bcDEeFIiJLlmOopQRSWw]) if [ $# -ge 2 ]; then shift 2; else shift; fi ;;
          -*) shift ;;
          *) shift; break ;;
        esac
      done
      [ $# -gt 0 ] && check_segment "$*"
      ;;
    shutdown|reboot|poweroff|halt) flag deny "$w would stop the machine" ;;
    systemctl)
      if [[ "$rest" =~ [[:space:]](poweroff|reboot|halt|suspend|hibernate|kexec)[[:space:]] ]]; then
        flag deny "systemctl ${BASH_REMATCH[1]} would stop the machine"
      elif [[ "$rest" =~ [[:space:]](stop|kill|restart)[[:space:]] ]]; then
        flag ask "systemctl ${BASH_REMATCH[1]} stops a running unit (wb agents run in systemd scopes)"
      fi
      ;;
    mkfs|mkfs.*) flag deny "$w formats a filesystem" ;;
    dd) [[ "$rest" =~ [[:space:]]of=/dev/ ]] && flag deny "dd of=/dev/... overwrites a device" ;;
    terraform|tofu|terragrunt)
      local args=() i=0 word="" verb="" sub_verb="" a
      # `:::` starts parallel's own arguments, which terraform never sees
      for a in "$@"; do [[ "$a" == :::* ]] && break; args+=("$a"); done
      # -help/-version only print: `terraform apply -help` changes nothing
      for a in "${args[@]}"; do [[ "$a" =~ ^--?(h|help|version)$ ]] && return; done
      # tf_next_word: from args[i], skip options (global ones like -chdir=DIR
      # come before the subcommand) and set $word; i is left on that word
      tf_next_word() {
        word=""
        while [ $i -lt ${#args[@]} ]; do
          case "${args[$i]}" in
            -chdir|--chdir) i=$((i + 2)) ;;
            # terragrunt's global options that take a separate value
            --log-level|--log-format|--working-dir|--config|--tf-path|--download-dir|--iam-assume-role|--source|--parallelism|--terragrunt-config|--terragrunt-working-dir|--terragrunt-log-level|--terragrunt-tfpath|--terragrunt-download-dir|--terragrunt-iam-role|--terragrunt-source|--terragrunt-parallelism|--queue-include-dir|--queue-exclude-dir|--feature)
              if [ "$w" = terragrunt ]; then i=$((i + 2)); else i=$((i + 1)); fi ;;
            -*) i=$((i + 1)) ;;
            *) word="${args[$i]}"; return ;;
          esac
        done
      }
      tf_next_word; verb="$word"
      # terragrunt run-all apply / terragrunt run -- apply
      if [ "$w" = terragrunt ] && [[ "$verb" == run-all || "$verb" == run ]]; then
        i=$((i + 1)); tf_next_word; verb="$word"
      fi
      if [[ "$verb" == state || "$verb" == workspace ]]; then
        i=$((i + 1)); tf_next_word; sub_verb="$word"
      fi
      for a in "${args[@]}"; do
        if [[ "$a" =~ ^--?auto-approve(=|$) ]]; then
          flag deny "$w -auto-approve applies without a review step; $TF_CARD"
        elif [[ "$a" =~ ^--?lock=(0|f|F|false|FALSE|False)$ ]]; then
          flag deny "$w -lock=false skips the state lock and can corrupt shared state; $TF_CARD"
        elif [[ "$a" =~ ^--?(migrate-state|force-copy)(=|$) ]]; then
          flag ask "$w init ${BASH_REMATCH[0]%=} copies state into a backend and can overwrite what is there"
        fi
      done
      # a verb from a variable or $( ) is only known when it runs
      if [[ "$verb" == *'$'* || "$verb" == *"$SUBST"* || "$sub_verb" == *'$'* || "$sub_verb" == *"$SUBST"* ]]; then
        flag ask "$w subcommand comes from a variable or \$( ), so the guard can't tell whether it changes infrastructure; $TF_CARD"
      fi
      case "$verb" in
        apply|destroy|import|taint|untaint|force-unlock|refresh|apply-all|destroy-all)
          flag deny "$w $verb changes real infrastructure or its state; $TF_CARD" ;;
        state)
          case "$sub_verb" in
            rm|mv|push|replace-provider) flag deny "$w state $sub_verb rewrites shared state; $TF_CARD" ;;
          esac ;;
        workspace)
          [ "$sub_verb" = delete ] && flag deny "$w workspace delete removes a workspace and its shared state; $TF_CARD" ;;
        test) flag ask "$w test runs apply by default (run blocks without command = plan) and creates real resources" ;;
      esac
      ;;
    docker|podman)
      # a containerised terraform or gcloud is still terraform or gcloud
      # Only the image (the first word after run's options) is matched: an
      # option value like `--name terraform` or `-w /src/terraform` is not one.
      local after=() verb=""
      while [ $# -gt 0 ] && [ "$1" != run ] && [ "$1" != exec ]; do shift; done
      verb="${1:-}"; [ $# -gt 0 ] && shift
      if [ "$verb" = exec ]; then
        # docker exec [options] CONTAINER CMD...: CMD runs in the container
        while [ $# -gt 0 ]; do
          case "$1" in
            --) shift; break ;;
            --*=*) shift ;;
            -e|--env|--env-file|-u|--user|-w|--workdir|--detach-keys) shift; [ $# -gt 0 ] && shift ;;
            -*) shift ;;
            *) break ;;
          esac
        done
        [ $# -gt 1 ] && check_segment "${*:2}"
        return
      fi
      while [ $# -gt 0 ]; do
        case "$1" in
          --) shift; break ;;
          --*=*) shift ;;
          # long options that take no value; any other long option takes one
          --rm|--detach|--interactive|--tty|--privileged|--init|--publish-all|--read-only|--sig-proxy|--no-healthcheck|--oom-kill-disable|--quiet|--disable-content-trust|--help|--replace|--rmi|--read-only-tmpfs|--no-hosts|--env-host|--http-proxy|--passwd) shift ;;
          --*) shift; [ $# -gt 0 ] && shift ;;
          # short flags: d i t P q take no value; -p80:80 carries its own
          -*) if [[ "$1" =~ ^-[ditPq]*$ ]] || [[ "$1" =~ ^-[ditPq]*[A-Za-z]. ]]; then shift; else shift; [ $# -gt 0 ] && shift; fi ;;
          *) break ;;
        esac
      done
      if [[ "${1:-}" =~ ^([^[:space:]]+/)?(terraform|tofu|opentofu|terragrunt|cloud-sdk|google-cloud-cli)(:[^/[:space:]]*)?(@sha256:[[:xdigit:]]+)?$ ]]; then
        shift
        [[ "${BASH_REMATCH[2]}" == *tofu* ]] && after=(tofu "$@") || after=("${BASH_REMATCH[2]}" "$@")
      fi
      case "${after[0]:-}" in
        terraform|tofu|terragrunt) check_segment "${after[*]}" ;;
        cloud-sdk|google-cloud-cli)
          flag ask "$w run of a Google Cloud SDK image acts on live cloud accounts; every call is confirmed" ;;
        # any other image: the words after it are the command run inside
        *) [ $# -gt 1 ] && check_segment "${*:2}" ;;
      esac
      ;;
    *"$SUBST"*)
      flag ask "the command word comes from \$( ) or backticks, so the guard can't see what runs"
      ;;
    gcloud|gsutil|bq)
      cloud_read_only "$w" "$@" ||
        flag ask "$w acts on live cloud accounts with Jet's credentials; only the read-only list (gcloud list/describe/get-iam-policy/ls/read/get-value/info/version, gsutil ls/du/stat, bq ls/show and query --dry_run) runs unasked. Prefer handing Jet the exact command, what it does, read-only or mutating, which project, and what to paste back"
      ;;
    kubectl)
      # skip global options (and the values some take) to reach the verb
      local verb="" next=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --*=*) shift ;;
          -n|--namespace|--context|--cluster|--user|--kubeconfig|-s|--server|--token|--as|--as-group|--request-timeout|--cache-dir|-v|--v)
            shift; [ $# -gt 0 ] && shift ;;
          -*) shift ;;
          *) verb="$1"; next="${2:-}"; break ;;
        esac
      done
      case "$verb" in
        delete|rm|apply|create|replace|patch|edit|scale|autoscale|set|label|annotate|taint|drain|cordon|uncordon|expose|run|exec|cp|debug)
          flag ask "$w $verb changes or runs something in a live cluster; only read-only kubectl (get, describe, logs) runs without asking" ;;
        rollout)
          case "$next" in status|history) ;; *) flag ask "$w rollout $next changes a live workload" ;; esac ;;
      esac
      ;;
    git)
      local a r lease gitsub="" push=0 force=0 hard=0 hitdef=0 mass=0 varref=0 runs=0 tocur=0 cur="" after=()
      local prev="" gdir="" dirunk=0 pdir pre lw=() b
      # diff, log and show are allowed without a prompt, but --output=<file> makes them write any file
      for a in "$@"; do
        if [ -z "$gitsub" ]; then
          case "$a" in diff|log|show|whatchanged|format-patch) gitsub="$a" ;; [!-]*) gitsub=- ;; esac
          continue
        fi
        case "$a" in
          --output|--output=*) flag ask "git $gitsub --output writes its output to a file, which may be anywhere"; break ;;
        esac
      done
      for a in "$@"; do
        if [ $push = 0 ]; then
          # git's own options before the subcommand: -C and --git-dir/--work-tree
          # move the repo the push reads its branch and hooks from
          if [ "$prev" = -C ]; then gdir="$a"
          else case "$a" in --git-dir|--git-dir=*|--work-tree|--work-tree=*) dirunk=1 ;; push) push=1 ;; esac
          fi
          prev="$a"; continue
        fi
        case "$a" in
          --force-with-lease=*)
            force=1
            # --force-with-lease=<ref>[:<expect>] names the branch it rewrites
            lease="${a#--force-with-lease=}"; lease="${lease%%:*}"
            lease="${lease#refs/heads/}"; lease="${lease#heads/}"
            mapfile -t lw < <(loop_words "$lease")
            for r in "${lw[@]}"; do
              case "$r" in development|dev|main|master) hitdef=1 ;; esac
            done
            ;;
          --force|--force=*) force=1; hard=1 ;;
          --force-with-lease) force=1 ;;
          # every local branch (or every ref), default branches included
          --all|--mirror|--branches) mass=1 ;;
          # the remote end's program: git runs it through a shell for a local-path remote
          --receive-pack|--receive-pack=*|--exec|--exec=*) runs=1 ;;
          --*) ;;
          -*) [[ "$a" =~ ^-[A-Za-z]*f ]] && { force=1; hard=1; } ;;
          *) after+=("$a") ;;
        esac
      done
      if [ $push = 1 ]; then
        for r in "${after[@]:1}"; do
          [[ "$r" == +* ]] && { force=1; hard=1; }
          r="${r#+}"; r="${r##*:}"; r="${r#refs/heads/}"; r="${r#heads/}"
          # a loop variable over a literal list stands for each of its words
          mapfile -t lw < <(loop_words "$r")
          for b in "${lw[@]}"; do
            case "$b" in development|dev|main|master) hitdef=1 ;; esac
            case "$b" in HEAD|@) tocur=1 ;; esac
            # a variable, $( ) or a refspec glob names branches only known when it runs
            case "$b" in *'$'*|*"$SUBST"*) varref=1 ;; *'*'*) mass=1 ;; esac
          done
        done
        # no destination named, or HEAD: the push goes to the current branch
        [ ${#after[@]} -lt 2 ] && tocur=1
        # The repo the push runs in: the session's directory as each cd in
        # the command moves it, then -C's. A cd or -C the guard can't read,
        # a cd inside ( ), or --git-dir/--work-tree leave it unknown.
        pdir="$cur_dir"
        [ -n "$gdir" ] && pdir="$(resolve_dir "$gdir")"
        [ "$pdir" = "$UNKNOWN_DIR" ] && dirunk=1
        if [ $dirunk = 0 ] && [ $tocur = 1 ] && [ $hitdef = 0 ]; then
          cur="$(git -C "$pdir" branch --show-current 2>/dev/null)"
          case "$cur" in development|dev|main|master) hitdef=1 ;; esac
        fi
        # a pre-push hook that runs dvc push uploads to cloud storage
        pre=""
        if [ $dirunk = 0 ]; then
          pre="$(git -C "$pdir" rev-parse --git-path hooks/pre-push 2>/dev/null)"
          case "$pre" in ''|/*) ;; *) pre="$pdir/$pre" ;; esac
        fi
        if [ $runs = 1 ]; then
          flag ask "git push --receive-pack/--exec runs an arbitrary command"
        elif [ $hitdef = 1 ]; then
          flag ask "git push to a default branch lands on shared history, which is Jet's to merge"
        elif [ $mass = 1 ]; then
          flag ask "git push --all, --mirror, --branches or a refspec glob pushes every matching branch, default branches included"
        elif [ $hard = 1 ]; then
          flag ask "git push --force, -f or +refspec overwrites the remote branch with no lease check"
        elif [ $varref = 1 ]; then
          flag ask "git push to a branch only known when it runs (a variable or \$( )), which may be a default branch"
        elif [ $dirunk = 1 ]; then
          flag ask "git push after a cd or -C the guard can't resolve (a variable, \$( ), a cd inside ( ), or --git-dir/--work-tree): it can't tell which repo's branch and hooks it uses"
        elif [ $force = 1 ] && [ $tocur = 1 ] && [ -z "$cur" ]; then
          flag ask "force-push to the current branch, which could not be read (a detached HEAD or not a repo), so it may be a default branch"
        elif [ -n "$pre" ] && [ -f "$pre" ] && grep -qi dvc "$pre" 2>/dev/null; then
          flag ask "this repo's pre-push hook runs dvc, which writes to cloud storage; each dvc push needs Jet's approval"
        fi
      fi
      check_git_hookskip "$@"
      check_git_target "$@"
      ;;
    psql) check_psql "${prefix[@]}" -- "$@" ;;
    gh|pgh) check_gh "${prefix[@]}" -- "$@" ;;
  esac
}

cmd_split "$cmd"
# $HOME is trusted in scratch targets unless this command could change it
home_trusted=1
src_re='(^|[;&|({!'$'\n'']|(^|[^[:alnum:]_])(if|then|else|elif|do|while|until|command|builtin|exec|time|nohup))[[:space:]]*(source|\.|eval)([[:space:]]|$)'
[[ "$filtered" =~ $src_re || "$filtered" =~ (^|[^[:alnum:]_])HOME\+?= ]] && home_trusted=0
mv_scratch=0
moves_into_scratch && mv_scratch=1
find_scratch_vars
find_loop_lists
# A cd inside ( ) ends with the subshell, but the segments below have lost
# the parentheses: after such a cd the directory counts as unknown.
cd_in_subshell=0
[[ "$main_text" =~ \((|[^\)]*[^[:alnum:]_-])(cd|pushd)([[:space:]]|$) ]] && cd_in_subshell=1
cur_dir="${payload_cwd:-$PWD}"

# a quoted span tmux runs or types, judged whole before the split: the split
# leaves `wb continue release x` looking like a session's own direct call
if [ -n "$tmux_spans" ]; then
  while IFS= read -r -d $'\006' _span; do
    tmux_hands_release "${_span%%$'\037'*}" "${_span#*$'\037'}"
  done <<<"$tmux_spans"
fi
# the tmux server runs a #() format as a shell command in any subcommand's text
if [[ "$cmd" =~ (^|[[:space:]\;\&\|\(/])tmux[[:space:]] && "$cmd" == *'#('* ]]; then
  tmux_hands_release "" "$cmd"
fi

# Markdown backticks in double-quoted --body / -m text (`zsh -ic '…'` too):
# bash runs each span as a command. The same text always fits in a file, so
# deny with that rewrite. `"$(cat <<'EOF' … EOF)"` keeps its backticks as text.
body_re='(^|[[:space:]])(--body|--message|-[A-Za-z]*m)(=|[[:space:]]+)"([^"\\`$]|\\.|\$[^(])*`'
if [[ "$code_text" =~ $body_re ]]; then
  flag deny "backticks inside double-quoted ${BASH_REMATCH[2]} text run as commands before gh or git sees them. Write the text to a file and pass --body-file <file> (gh) or git commit -F <file>; that named form is the sanctioned rewrite, so send it without asking"
fi

backstop=0
for seg in "${segments[@]}"; do
  track_cd "$seg"
  check_segment "$seg"
  seg=" ${seg//$SEP/ } "
  if [[ "$seg" =~ [^[:alnum:]_-]kill-server[^[:alnum:]_-] ]] && ! [[ "$seg" =~ [[:space:]]-[LS] ]]; then
    backstop=1
  fi
done

# `echo terraform apply | bash`: unquoted echo/printf text piped to a shell
# (not `bash -c`) is code; quoted text was already lifted by process_quotes
while IFS= read -r line; do
  [[ "$line" == *'|'* ]] || continue
  IFS='|' read -ra stages <<<"$line"
  for ((p = 0; p + 1 < ${#stages[@]}; p++)); do
    set -f
    # shellcheck disable=SC2086 # word-splitting the stage is the intent
    a="$(strip_prefixes ${stages[p]})" b="$(strip_prefixes ${stages[p + 1]})"
    set +f
    read -r aw arest <<<"$a"; read -r bw brest <<<"$b"
    [[ "${aw##*/}" =~ ^(echo|printf)$ && "${bw##*/}" =~ ^(bash|sh|zsh|dash|ksh)$ ]] || continue
    [[ " $brest " =~ [[:space:]]-[A-Za-z]*c ]] && continue
    while [[ "$arest" =~ ^-[neE]+([[:space:]]+|$) ]]; do arest="${arest#"${BASH_REMATCH[0]}"}"; done
    check_segment "$arest"
  done
done < <(printf '%s\n' "$filtered" | sed -E 's/&&|\|\||[;&()]/\n/g')

if [ $backstop = 1 ] && [ "$decision" != deny ]; then
  flag ask "mentions tmux kill-server with no literal -L/-S socket in the same command; if it runs, it kills every wb session"
fi

# R15: the guard's only allow. A gh write action on an own owner's repo
# passes without a prompt when the whole command is that one gh call, typed
# as `gh` or `pgh` (so the router picks the token): no other command, nothing
# lifted from quotes, no $( ) or backticks, no redirection (quoted < and >
# are gone from main_text), and no other rule flagged.
# shellcheck disable=SC2154 # seg_lifted is set by cmd_split (lib-cmd-split.sh)
if [ -z "$decision" ] && [ -n "$gh_own_write" ] && [ ${#segments[@]} -eq 1 ] \
  && [ "${seg_lifted[0]}" = 0 ] && [ "$filtered" = "$main_text" ] \
  && [[ "$main_text" != *[\<\>]* ]]; then
  read -r _w _ <<<"${segments[0]}"
  if [ "$_w" = gh ] || [ "$_w" = pgh ]; then
    jq -n --arg r "risky-command-guard: $gh_own_write" \
      '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow", permissionDecisionReason: $r}}'
    exit 0
  fi
fi

[ -z "$decision" ] && exit 0

reason="risky-command-guard: $(printf '%s; ' "${reasons[@]}")"
reason="${reason%; }"
jq -n --arg d "$decision" --arg r "$reason" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
exit 0
