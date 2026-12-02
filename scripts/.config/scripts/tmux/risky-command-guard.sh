#!/usr/bin/env bash
# risky-command-guard.sh — Claude Code PreToolUse hook (matcher "Bash") that
# stops agent commands able to take out the whole workbench, or that Jet has
# asked to confirm every time.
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
#   2. stripped of heredoc bodies that are data (a file, a commit message),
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
#      command; `# comments` are dropped;
#   4. split into simple commands (on ; & | newlines);
#   5. per simple command: leading VAR=x, shell keywords (if/then/do/{/!,
#      `function f`) and wrappers with their options are stripped, by the one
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
#   ask (Jet confirms):
#     tmux kill-session/kill-window/kill-pane on the default server
#     any other kill/pkill/killall, any other rm -r, find -delete
#     SQL DROP TABLE|DATABASE|SCHEMA, TRUNCATE TABLE (not in git/gh/echo
#       text)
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
#       (read from -C's directory, else the session's); --all, --mirror,
#       --branches or a refspec glob; a destination from a variable or $( );
#       a push after a cd or with --git-dir/--work-tree (repo unknown); a
#       lease push to a current branch that can't be read; and any push in a
#       repo whose pre-push hook runs dvc (a cloud write)
#     systemctl stop|kill|restart
#     backstop: any simple command still mentioning kill-server with no
#       literal -L/-S socket (catches forms the rules above don't parse,
#       at the price of an ask on prose that quotes it)
#   allowed without asking: rm -r whose every target is agent scratch below
#     ~/.cleanroom/, /tmp/claude-<uid>/ or /tmp/compound-engineering-<uid>/,
#     written as a literal path ($HOME counts, other variables never do) that
#     still lands in scratch once symlinks are resolved. Never when a target
#     holds a space, brace or /./, when rm runs under xargs, when the command
#     contains $( ) or backticks, or when it also mv's something into scratch:
#     each adds or reshapes targets after the guard has read the text.
#   tmux kill-server WITH a literal -L/-S socket is allowed (a private server).
#
# Out of reach by design: commands inside a file run later (`bash t.sh`),
# python/node subprocess calls, and a variable used as the command word
# (`$TMUX_BIN kill-server`). It is an accident guard, not a sandbox: Claude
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
cmd="$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)" \
  || { echo "risky-command-guard: bad payload -- failing open" >&2; exit 0; }
[ -z "$cmd" ] && exit 0

decision=""   # "", ask, deny — deny wins
reasons=()
SEP=$'\001'   # stands in for whitespace/separators inside a quoted argument
SUBST=_subst_ # stands in for a $( ) or backtick span inside its command
TF_CARD="Jet runs it: hand over the exact command, what it changes, which workspace/project, and what to paste back"

flag() {
  local level="$1" why="$2"
  reasons+=("$why")
  if [ "$level" = deny ] || [ -z "$decision" ]; then
    [ "$decision" = deny ] || decision="$level"
  fi
}

# Wrappers: commands that run the command after them. This one table is read
# by strip_prefixes, which every check uses to reach the real command word
# (including the owner of a heredoc and the shell a pipe feeds), and its names
# feed WRAP_RE for the awk pass. Per wrapper:
#   WRAP_SHORT     short options that take a value (`sudo -u jet`)
#   WRAP_LONG      long options that take a separate value (`--unit tf`);
#                  `--opt=value` is one word and needs no entry. Only options
#                  whose value is required belong in either list: an optional
#                  value binds only when attached (`xargs --replace=X`,
#                  `watch -dpermanent`), so listing one would eat the command
#   WRAP_OPERANDS  operands before the command (timeout's duration, flock's
#                  lock file, taskset's CPU mask)
# env has no -S: `env -S 'cmd'` is lifted as code; an unquoted -S cmd runs cmd.
declare -A WRAP_SHORT=(
  [env]=uC [sudo]=ugCDprtUTh [doas]=uC [nice]=n [ionice]=cnp [timeout]=ks
  [xargs]=adEILnPs [watch]=n [stdbuf]=ioe [time]=fo [exec]=a [flock]=wE
  [taskset]="" [runuser]=ugl [systemd-run]=upEMHs [parallel]=jSaE
  [command]="" [nohup]="" [builtin]="" [setsid]="" [eval]="" [unbuffer]=""
  [chronic]="" [coproc]=""
)
declare -A WRAP_LONG=(
  [env]="--unset --chdir"
  [sudo]="--user --group --chdir --prompt --close-from --host --role --type --other-user"
  [nice]="--adjustment"
  [timeout]="--kill-after --signal"
  [xargs]="--arg-file --delimiter --max-args --max-procs --max-chars --process-slot-var"
  [watch]="--interval"
  [flock]="--timeout --wait --conflict-exit-code"
  [runuser]="--user --group --supp-group --shell --whitelist-environment"
  [systemd-run]="--unit --property --description --slice --uid --gid --nice --working-directory --setenv --machine --host --on-active --on-boot --on-calendar --timer-property --path-property --socket-property"
  [parallel]="--jobs --sshlogin --arg-file --delay --timeout --joblog --results --tmpdir --colsep --env --load --memfree --retries --basefile --workdir --return --transfer-file --halt --max-args --max-replace-args"
)
declare -A WRAP_OPERANDS=([timeout]=1 [flock]=1 [taskset]=1)
WRAP_RE="direnv|mise|asdf"
for _w in "${!WRAP_SHORT[@]}"; do WRAP_RE+="|$_w"; done
SHELLS_RE='bash|sh|zsh|dash|ksh'
# tmux subcommands that run (or type) a command, each with its options that
# take a value; check_segment reads the table, process_quotes the names
declare -A TMUX_RUN_VALS=(
  [new-window]=ceFlnt [neww]=ceFlnt [split-window]=ceFlnt [splitw]=ceFlnt
  [respawn-pane]=cet [respawnp]=cet [respawn-window]=cet [respawnw]=cet
  [new-session]=ceFfnstxy [new]=ceFfnstxy [run-shell]=cdt [run]=cdt
  [send-keys]=Nt [send]=Nt [display-popup]=bcdehsStTwxy [popup]=bcdehsStTwxy
)
TMUX_RUN_RE=""
for _w in "${!TMUX_RUN_VALS[@]}"; do TMUX_RUN_RE+="${TMUX_RUN_RE:+|}$_w"; done

# strip_prefixes WORDS... — echo the words with leading assignments, shell
# keywords and wrapper commands (plus the wrappers' own options) removed.
strip_prefixes() {
  local w vals long last
  while [ $# -gt 0 ]; do
    case "$1" in
      [A-Za-z_]*=*|if|then|else|elif|do|while|until|'!'|'{'|'}') shift; continue ;;
      # `function f { cmd; }`: the body runs when f is called
      function) shift; [ $# -gt 0 ] && shift; continue ;;
    esac
    w="${1##*/}"; w="${w//\\/}"   # `\gcloud` only skips aliases; gcloud still runs
    # `command -v X` only looks X up; nothing runs
    if [ "$w" = command ] && [[ "${2:-}" =~ ^-[pvV]*[vV][pvV]*$ ]]; then printf '\n'; return; fi
    # `direnv exec DIR CMD` runs CMD with DIR's environment
    if [ "$w" = direnv ]; then
      [ "${2:-}" = exec ] || break
      shift 2; [ $# -gt 0 ] && shift; continue
    fi
    # `mise exec TOOL@VER... -- CMD` and `asdf exec CMD` run CMD with a pinned tool
    if [ "$w" = mise ] && [[ "${2:-}" == exec || "${2:-}" == x ]]; then
      shift 2
      while [ $# -gt 0 ] && [ "$1" != -- ]; do shift; done
      [ $# -gt 0 ] && shift; continue
    fi
    if [ "$w" = asdf ] && [ "${2:-}" = exec ]; then shift 2; continue; fi
    # `coproc NAME { cmd; }` names the coprocess; `coproc cmd` doesn't
    if [ "$w" = coproc ] && [ "${3:-}" = '{' ]; then shift 2; continue; fi
    [ -n "$w" ] && [ "${WRAP_SHORT[$w]+set}" ] || break
    vals="${WRAP_SHORT[$w]}" long=" ${WRAP_LONG[$w]:-} "
    shift
    while [ $# -gt 0 ]; do
      case "$1" in
        --) shift; break ;;
        --*=*) shift ;;
        --*) if [[ "$long" == *" $1 "* ]] && [ $# -ge 2 ]; then shift 2; else shift; fi ;;
        -?*)
          last="${1: -1}"
          if [[ "$1" =~ ^-[A-Za-z]+$ ]] && [ -n "$vals" ] && [[ "$vals" == *"$last"* ]] && [ $# -ge 2 ]; then
            shift 2
          else
            shift
          fi ;;
        # `env $(cat .env | xargs) node app.js`: the $( ) supplies assignments
        # (its code is checked on its own); the command after it is still read
        [A-Za-z_]*=*|"$SUBST") if [ "$w" = env ]; then shift; else break; fi ;;
        *) break ;;
      esac
    done
    [ "${WRAP_OPERANDS[$w]:-0}" = 1 ] && [ $# -gt 0 ] && shift
  done
  printf '%s\n' "$*"
}

# first_word WORDS... — the command word strip_prefixes reaches, without a
# path or a leading backslash
first_word() {
  local s w
  s="$(strip_prefixes "$@")"
  w="${s%%[[:space:]]*}"; w="${w##*/}"
  printf '%s' "${w//\\/}"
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
  [[ "$t" == *"$SEP"* || "$t" == *[[:space:]]* || "$t" == *'$'* ]] && return 1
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
# so a resource named "list" after "delete" still asks. gsutil and bq: the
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
        [ $# -gt 0 ] && check_segment "$*"
      fi
      ;;
    pkill|killall)
      if [[ "$rest" =~ [[:space:]](-u|--user)[[:space:]] ]] \
        || [[ "$rest" =~ (^|[[:space:]/])(tmux|claude|zsh|bash|sh|ghostty|node|systemd)([[:space:]]|$) ]]; then
        flag deny "$w aimed at tmux/claude/a shell/ghostty/node/a user would take down live sessions"
      else
        flag ask "$w: process kills are confirmed every time"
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
      for t in "${args[@]:$i}"; do [ "$t" = -1 ] && hit=1; done
      if [ $hit = 1 ]; then
        flag deny "kill with target -1 signals every process you own"
      else
        flag ask "kill: process kills are confirmed every time"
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
        local hit=0 scratch=1
        for a in "${targets[@]}"; do
          rm_target_is_catastrophic "$a" && hit=1
          rm_target_is_scratch "$a" || scratch=0
        done
        [ ${#targets[@]} -eq 0 ] || [ $via_xargs = 1 ] || [ $has_subst = 1 ] || [ $mv_scratch = 1 ] && scratch=0
        if [ $hit = 1 ]; then
          flag deny "rm -r of /, home, ~/code, the task/notes store, dotfiles, ~/.claude, ~/.config, /tmp or the tmux socket dir"
        elif [ $scratch = 1 ]; then
          :
        else
          flag ask "rm -r: recursive deletes are confirmed every time (no ask for agent scratch written as a literal path, e.g. rm -rf /tmp/claude-\$UID/<dir> or ~/.cleanroom/<dir>; variables like \$S always ask)"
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
      local prev="" gdir="" dirunk=0 pdir pre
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
          if [ "$prev" = -C ]; then gdir="${a//$SEP/ }"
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
            case "$lease" in development|dev|main|master) hitdef=1 ;; esac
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
          case "$r" in development|dev|main|master) hitdef=1 ;; esac
          case "$r" in HEAD|@) tocur=1 ;; esac
          # a variable, $( ) or a refspec glob names branches only known when it runs
          case "$r" in *'$'*|*"$SUBST"*) varref=1 ;; *'*'*) mass=1 ;; esac
        done
        # no destination named, or HEAD: the push goes to the current branch
        [ ${#after[@]} -lt 2 ] && tocur=1
        # The repo the push runs in: -C's directory, else the session's. A cd
        # in the same command, --git-dir/--work-tree, or a -C path built at run
        # time leave it unknown.
        payload_cwd="$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)"
        pdir="${payload_cwd:-.}"
        [ "$saw_cd" = 1 ] && dirunk=1
        if [ -n "$gdir" ]; then
          case "$gdir" in *'$'*|*"$SUBST"*) dirunk=1 ;; '~') gdir="$HOME" ;; '~/'*) gdir="$HOME/${gdir#\~/}" ;; esac
          case "$gdir" in /*) pdir="$gdir" ;; *) pdir="$pdir/$gdir" ;; esac
        fi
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
          flag ask "git push after a cd, or with --git-dir/--work-tree or a -C path built at run time: the guard can't tell which repo's branch and hooks it uses"
        elif [ $force = 1 ] && [ $tocur = 1 ] && [ -z "$cur" ]; then
          flag ask "force-push to the current branch, which could not be read (a detached HEAD or not a repo), so it may be a default branch"
        elif [ -n "$pre" ] && [ -f "$pre" ] && grep -qi dvc "$pre" 2>/dev/null; then
          flag ask "this repo's pre-push hook runs dvc, which writes to cloud storage; each dvc push needs Jet's approval"
        fi
      fi
      ;;
  esac
}

# Heredoc bodies are data (a commit message quoting `tmux $S kill-server`,
# a file being written) unless they feed a shell or SQL client, so drop the
# body lines unless the command owning the `<<` is one, or the opening line
# pipes into a shell. Both are judged by first_word, so a wrapper in front
# (`timeout 600 bash <<EOF`, `sudo -u jet bash <<EOF`) is seen through.
# `<<<` (a herestring) is not a heredoc. With an unquoted delimiter (<<EOF,
# not <<'EOF') bash still runs the body's $( ) and backticks, even ones that
# span lines (a ``` fence opens a backtick that the closing fence ends), so
# those spans are kept, each as `: $(span)`: the wrapper keeps a stray quote in
# a span (`it's`) from swallowing the commands after the heredoc.
HEREDOC_RUNNERS="|$SHELLS_RE|ssh|eval|source|psql|mysql|sqlite3|bq|duckdb|"
drop_data_heredocs() {
  local line term="" keep=0 quoted=0 body="" s head tail seg next pipe
  local re='(^|[^<])<<-?[[:space:]]*(["'\'']?)([A-Za-z_][A-Za-z0-9_]*)'
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -n "$term" ]; then
      s="${line#"${line%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"
      if [ "$s" = "$term" ]; then
        [ $keep = 0 ] && [ $quoted = 0 ] && subst_spans "$body"
        term="" body=""
      elif [ $keep = 1 ]; then
        printf '%s\n' "$line"
      else
        body+="$line"$'\n'
      fi
      continue
    fi
    printf '%s\n' "$line"
    [[ "$line" =~ $re ]] || continue
    quoted=0; [ -n "${BASH_REMATCH[2]}" ] && quoted=1
    term="${BASH_REMATCH[3]}"
    head="${line%%"${BASH_REMATCH[0]}"*}${BASH_REMATCH[1]}"
    tail="${line#*"${BASH_REMATCH[0]}"}"
    # judge only the simple command that owns the heredoc
    seg="${head##*[;&|(]}"
    set -f
    # shellcheck disable=SC2086 # word-splitting the segment is the intent
    seg="$(first_word $seg)"
    keep=0
    [[ "$HEREDOC_RUNNERS" == *"|$seg|"* ]] && keep=1
    # the body also runs when any later stage of its pipeline is a shell
    # (`cat <<EOF | tee run.log | bash`); the pipeline ends at ; & or ||
    pipe="${tail%%[;&]*}"; pipe="${pipe%%||*}"
    while [ $keep = 0 ] && [[ "$pipe" == *'|'* ]]; do
      pipe="${pipe#*|}"
      # shellcheck disable=SC2086
      next="$(first_word ${pipe%%|*})"
      [[ -n "$next" && "|$SHELLS_RE|ssh|" == *"|$next|"* ]] && keep=1
    done
    set +f
  done
  [ -n "$term" ] && [ $keep = 0 ] && [ $quoted = 0 ] && subst_spans "$body"
  return 0
}

# subst_spans TEXT — print each $( ) and backtick span in TEXT (which may span
# lines) as `: $(span)`, one per line
subst_spans() {
  [[ "$1" == *'$('* || "$1" == *'`'* ]] || return 0
  printf '%s' "$1" | awk -v RS='\001' '
    {
      line = $0; out = ""; n = length(line)
      for (i = 1; i <= n; i++) {
        c = substr(line, i, 1)
        if (c == "\\") { i++; continue }
        if (c == "$" && substr(line, i + 1, 1) == "(" && substr(line, i + 2, 1) != "(") {
          depth = 1; body = ""
          for (i += 2; i <= n; i++) { d = substr(line, i, 1); if (d == "(") depth++; else if (d == ")" && --depth == 0) break; body = body d }
          out = out ": $(" body ")\n"
        } else if (c == "`") {
          j = index(substr(line, i + 1), "`"); if (j == 0) j = n - i + 1
          out = out ": $(" substr(line, i + 1, j - 1) ")\n"; i += j
        }
      }
      printf "%s", out
    }'
}

# One pass over the whole command (quotes may span lines). Quoted text handed
# to a shell is lifted onto its own `;`-delimited segment with inner quotes
# dropped; other quoted text is kept as one argument, its whitespace and
# separators turned into $SEP. `$( )` and backticks in double quotes stay
# code. Unquoted `# comments` are dropped.
process_quotes() {
  awk -v RS='\001' -v ORS='' -v SUBST="$SUBST" -v WRAP="$WRAP_RE" -v SHELLS="$SHELLS_RE" -v TMUXRUN="$TMUX_RUN_RE" '
    function data(c) { return (c ~ /[[:space:];&|()`<>]/) ? "\001" : c }
    function lifts(cur) {
      return cur ~ ("(^|[[:space:]/])(" SHELLS "|su|sg|runuser|script|flock)([[:space:]]+[^[:space:]]+)*[[:space:]]+-[A-Za-z]*c[A-Za-z]*[[:space:]]*$") \
        || cur ~ /(^|[[:space:]])eval[[:space:]]/ || cur ~ /(^|[[:space:]\/])(ssh|watch|parallel)[[:space:]]/ \
        || cur ~ /(^|[[:space:]])trap[[:space:]]+(--[[:space:]]+)?$/ \
        || cur ~ /(^|[[:space:]\/])env([[:space:]]+[^[:space:]]+)*[[:space:]]+(-S|--split-string)[[:space:]=]*$/ \
        || cur ~ /(^|[[:space:]\/])nix-shell([[:space:]]+[^[:space:]]+)*[[:space:]]+--(run|command)[[:space:]=]*$/ \
        || cur ~ ("(^|[[:space:]/])(" SHELLS ")([[:space:]]+[^[:space:]]+)*[[:space:]]*<<<[[:space:]]*$") \
        || cur ~ ("(^|[[:space:]/])tmux[[:space:]](.*[[:space:]])?(" TMUXRUN ")[[:space:]]")
    }
    # `echo "cmd" | bash`: the quoted text reaches a shell that reads stdin.
    # Flags and redirects may follow the shell (`bash -s`, `bash 2>&1`), but
    # not -c: `bash -c "x"` runs its argument, not stdin.
    function piped_to_shell(cur, rest,   tail) {
      if (cur !~ /(^|[[:space:]\/])(echo|printf)[[:space:]]/) return 0
      sub(/\n.*/, "", rest)
      # after a wrapper name any words may precede the shell (`| sudo -u jet
      # bash`); a false lift only adds an ask or a deny
      if (!match(rest, "\\|[[:space:]]*(((" WRAP ")[[:space:]]+([^[:space:]|;&]+[[:space:]]+)*)|((-[^[:space:]|;&]*|[0-9][^[:space:]|;&]*)[[:space:]]+)*)([^[:space:]|;&]*/)?(" SHELLS ")($|[[:space:];&|)])")) return 0
      tail = substr(rest, RSTART + RLENGTH - 1)
      gsub(/[0-9]*[<>]&[0-9-]*/, "", tail)
      sub(/[;&|)].*/, "", tail)
      return tail !~ /(^|[[:space:]])-[A-Za-z]*c/
    }
    # The code inside $( ) or backticks becomes its own line; the enclosing
    # command keeps one placeholder word, so `terraform -chdir="$(pwd)" apply`
    # stays one command. `$(which terraform)` stands for terraform itself.
    function stand_in(code,   w) {
      extra = extra "\n" code
      if (code ~ /^[[:space:]]*(which|command[[:space:]]+-[vV]|type[[:space:]]+-[pP])[[:space:]]+[^[:space:]]+[[:space:]]*$/) {
        w = code; sub(/[[:space:]]+$/, "", w); sub(/.*[[:space:]\/]/, "", w); return w
      }
      return SUBST
    }
    # at s[i] = "$" of "$(": return the inner code, leave i on the closing ")"
    function paren_body(   d, depth, body) {
      depth = 1; body = ""
      for (i += 2; i <= n; i++) { d = substr(s, i, 1); if (d == "(") depth++; else if (d == ")" && --depth == 0) break; body = body d }
      return body
    }
    # at s[i] = backtick: return the inner code, leave i on the closing backtick
    function tick_body(   j, body) {
      j = index(substr(s, i + 1), "`"); if (j == 0) j = n - i + 1
      body = substr(s, i + 1, j - 1); i += j; return body
    }
    {
      s = $0; n = length(s); out = ""; extra = ""; st = 0   # 0 code, 1/2 single/double data, 3/4 single/double lifted
      piped = 0   # inside `printf FMT ARG… | bash`: every quoted argument is code
      ansi = 0; esc = 0   # ANSI-C quoting: a $ opened the quote, so a backslash escapes the next char
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1)
        if (st == 1) {
          if (esc && c == "\\" && i < n) { i++; out = out data(substr(s, i, 1)); continue }
          if (c == "\047") st = 0; else out = out data(c); continue
        }
        # $( ) and backticks run as code everywhere but single-quoted data
        # ($(( )) is arithmetic and stays put)
        if (c == "$" && substr(s, i + 1, 1) == "(" && substr(s, i + 2, 1) != "(") { out = out stand_in(paren_body()); continue }
        if (c == "`") { out = out stand_in(tick_body()); continue }
        if (st == 2) {
          if (c == "\\" && i < n) { i++; out = out data(substr(s, i, 1)); continue }
          if (c == "\"") { st = 0; continue }
          out = out data(c); continue
        }
        if (st == 3 && c == "\047") { out = out ";"; st = 0; continue }
        if (st == 4 && c == "\\" && substr(s, i + 1, 1) == "\"") { i++; continue }
        if (st == 4 && c == "\"") { out = out ";"; st = 0; continue }
        if (st != 0 && (c == "\047" || c == "\"")) continue
        # tmux A \; B runs B as another tmux command: split it off with the
        # same tmux word and global options, so B is judged as `tmux B`
        if (st == 0 && c == "\\" && substr(s, i + 1, 1) == ";") {
          cur = out; sub(/.*[;&|(\n]/, "", cur)
          if (match(cur, /(^|[[:space:]\/])tmux([[:space:]]+(-[LSf][[:space:]]*[^-[:space:]][^[:space:]]*|-[^[:space:]]+))*/)) {
            out = out "; " substr(cur, RSTART, RLENGTH) " "; i++; continue
          }
        }
        if (c == "\\" && i < n) { out = out c substr(s, i + 1, 1); i++; continue }
        # ANSI-C ($ before a single quote) and locale ($ before a double
        # quote) quoting: the quotes still group a word, and the $ is not text
        if (st == 0 && c == "$" && (substr(s, i + 1, 1) == "\047" || substr(s, i + 1, 1) == "\"")) { ansi = (substr(s, i + 1, 1) == "\047"); continue }
        if (st == 0 && c == "#" && (i == 1 || substr(s, i - 1, 1) ~ /[[:space:];&|(]/)) {
          j = index(substr(s, i), "\n"); if (j == 0) break; i += j - 2; continue
        }
        if (st == 0 && (c == "\047" || c == "\"")) {
          esc = ansi; ansi = 0
          cur = out; sub(/.*[;&|(\n]/, "", cur)
          if (!piped && piped_to_shell(cur, substr(s, i))) piped = 1
          if (piped || lifts(cur)) { out = out ";"; st = (c == "\047") ? 3 : 4 } else st = (c == "\047") ? 1 : 2
          continue
        }
        if (st == 0 && c ~ /[;&|()\n]/) piped = 0
        out = out c
      }
      print out "\002" extra
    }'
}

# bash deletes backslash-newline outright: `terra\<newline>form` is terraform
cmd="${cmd//$'\\\n'/}"
# `source <(cmd)` and `bash <(cmd)` run cmd's output as a script, the same as
# `cmd | bash`, which the checks below already read. The replacement is
# quoted: bash 5.2's patsub_replacement turns an unquoted & into the match,
# which put `source <(` back each pass and hung the hook (a timed-out hook
# doesn't block). Each pass removes one `<(`; the cap is a backstop.
ps_re="(^|[;&|({[:space:]])(source|\\.|$SHELLS_RE)[[:space:]]+<\\(([^()]*)\\)"
for ((_i = 0; _i < 20; _i++)); do
  [[ "$cmd" =~ $ps_re ]] || break
  _m="${BASH_REMATCH[0]}" _r="${BASH_REMATCH[1]}${BASH_REMATCH[3]} | bash"
  cmd="${cmd/"$_m"/"$_r"}"
done
has_subst=0   # $( ) / backtick output can become rm targets the guard never sees
[[ "$cmd" == *'$('* || "$cmd" == *'`'* ]] && has_subst=1
# process_quotes returns the command, then \002, then the code it pulled out
# of $( ) and backticks; that code gets the same pass (nesting, up to 5 deep)
pending="$(printf '%s\n' "$cmd" | drop_data_heredocs)"
filtered=""
for _ in 1 2 3 4 5; do
  [[ "$pending" == *[![:space:]]* ]] || break
  res="$(printf '%s' "$pending" | process_quotes)"
  filtered+="${res%%$'\002'*}"$'\n'
  pending="${res#*$'\002'}"
done
filtered+="$pending"

mapfile -t segments < <(printf '%s\n' "$filtered" | sed -E 's/\$\(|`|&&|\|\||[;&|()]/\n/g')
# $HOME is trusted in scratch targets unless this command could change it
home_trusted=1
src_re='(^|[;&|({!'$'\n'']|(^|[^[:alnum:]_])(if|then|else|elif|do|while|until|command|builtin|exec|time|nohup))[[:space:]]*(source|\.|eval)([[:space:]]|$)'
[[ "$filtered" =~ $src_re || "$filtered" =~ (^|[^[:alnum:]_])HOME\+?= ]] && home_trusted=0
mv_scratch=0
moves_into_scratch && mv_scratch=1
# a cd or pushd anywhere in the command moves the repo a later git push runs in
saw_cd=0
cd_re='(^|[;&|({!'$'\n''])[[:space:]]*(cd|pushd)([[:space:]]|$)'
[[ "$filtered" =~ $cd_re ]] && saw_cd=1

backstop=0
for seg in "${segments[@]}"; do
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

[ -z "$decision" ] && exit 0

reason="risky-command-guard: $(printf '%s; ' "${reasons[@]}")"
reason="${reason%; }"
jq -n --arg d "$decision" --arg r "$reason" \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: $d, permissionDecisionReason: $r}}'
exit 0
