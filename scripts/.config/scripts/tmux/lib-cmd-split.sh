#!/usr/bin/env bash
# lib-cmd-split.sh — splits a Bash command into simple commands the way risky-command-guard.sh reads it; sourced by the guard and the lease hook.
#
# Sourced, never run. cmd_split CMD runs steps 1-4 of the pipeline described
# in risky-command-guard.sh's header (backslash-newlines, heredoc bodies,
# quotes, the split) and sets these globals:
#   cmd         CMD with backslash-newlines removed and `source <(x)` read as
#               `x | bash`
#   filtered    every command text the guard judges: the quote-processed
#               command, then the code pulled out of $( ) and backticks
#   main_text   the quote-processed command alone, without that code
#   code_text   cmd with data heredoc bodies dropped, quotes as typed
#   tmux_spans  quoted spans tmux runs or types, each SUB \037 TEXT \006
#   segments    filtered split on ; & | && || ( ) $( and backticks
#   seg_lifted  parallel to segments: 1 when the segment was lifted out of
#               quoted code another program runs (`bash -c '…'`, `ssh host
#               '…'`, `watch`, `eval`, tmux run-shell and the rest of
#               process_quotes' lifts), 0 when it is top-level. Code from
#               $( ) and backticks counts as top-level: this shell runs it.
# Segments keep quoted arguments as one word, their whitespace and separators
# turned into $SEP; strip_prefixes and first_word reach a segment's command
# word past assignments, shell keywords and wrappers.

# shellcheck disable=SC2034 # SEP is for the callers
SEP=$'\001'   # stands in for whitespace/separators inside a quoted argument
SUBST=_subst_ # stands in for a $( ) or backtick span inside its command
LIFT=$'\004'  # marks where a lifted span opens and closes, inside cmd_split only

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
SQL_WRITE_RE='(^|[^[:alnum:]_])(insert|update|delete|drop|truncate|alter|create)[[:space:]]'
# tmux subcommands that run (or type) a command, each with its options that
# take a value; check_segment reads the table, process_quotes the names
declare -A TMUX_RUN_VALS=(
  [new-window]=ceFlnt [neww]=ceFlnt [split-window]=ceFlnt [splitw]=ceFlnt
  [respawn-pane]=cet [respawnp]=cet [respawn-window]=cet [respawnw]=cet
  [new-session]=ceFfnstxy [new]=ceFfnstxy [run-shell]=cdt [run]=cdt
  [send-keys]=Nt [send]=Nt [display-popup]=bcdehsStTwxy [popup]=bcdehsStTwxy
  [if-shell]=t [if]=t [pipe-pane]=t [pipep]=t [set-buffer]=bnt [setb]=bnt
)
TMUX_RUN_RE=""
for _w in "${!TMUX_RUN_VALS[@]}"; do TMUX_RUN_RE+="${TMUX_RUN_RE:+|}$_w"; done

# strip_prefixes WORDS... — echo the words with leading assignments, shell
# keywords and wrapper commands (plus the wrappers' own options) removed.
strip_prefixes() {
  local w vals long last i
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
    # `wb lease RES -- CMD` runs CMD; `wb lease RES --cmd-stdin` runs its
    # heredoc body with bash, so it reads as a bash heredoc
    if [[ ($w == wb || $w == wb.sh) && ${2:-} == lease && $# -ge 4 ]]; then
      case "$4" in
        --) shift 4; continue ;;
        --cmd-stdin) printf 'bash\n'; return ;;
      esac
    fi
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
          # the first option in the cluster that takes a value takes the rest
          # of the word (`-ujet`), or the next word when it ends the cluster
          # (`-iu jet`)
          last=""
          if [[ "$1" =~ ^-[A-Za-z]+$ ]] && [ -n "$vals" ]; then
            for ((i = 1; i < ${#1}; i++)); do
              [[ "$vals" == *"${1:i:1}"* ]] && { last="${1:i:1}"; break; }
            done
          fi
          if [ -n "$last" ] && [ "$i" -eq $((${#1} - 1)) ] && [ $# -ge 2 ]; then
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
  local line term="" keep=0 quoted=0 body="" s head tail seg next pipe sql=0 sqlbody=""
  local re='(^|[^<])<<-?[[:space:]]*(["'\'']?)([A-Za-z_][A-Za-z0-9_]*)'
  while IFS= read -r line || [ -n "$line" ]; do
    if [ -n "$term" ]; then
      s="${line#"${line%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"
      if [ "$s" = "$term" ]; then
        [ $keep = 0 ] && [ $quoted = 0 ] && subst_spans "$body"
        # a psql heredoc (also `docker exec -i db psql <<SQL`) that writes:
        # check_psql reads this marker line
        [ $sql = 1 ] && [[ "${sqlbody,,}" =~ $SQL_WRITE_RE ]] \
          && printf 'psql --guard-sql-write\n'
        [ $keep = 1 ] && printf ')\n'
        term="" body="" sqlbody=""
        continue
      fi
      [ $sql = 1 ] && sqlbody+="$line"$'\n'
      if [ $keep = 1 ]; then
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
    sql=0; [[ " $seg " =~ [[:space:]/]psql[[:space:]] ]] && sql=1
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
    # a body a shell runs is a subshell: an assignment or cd in it stays in
    # the child (find_scratch_vars and the cd_in_subshell check read the parentheses)
    [ $keep = 1 ] && printf '(\n'
  done
  [ -n "$term" ] && [ $keep = 0 ] && [ $quoted = 0 ] && subst_spans "$body"
  return 0
}

# A `<<` inside quotes is text, not a heredoc: `probe $'git commit -m "x
# <<EOF"'` opened one that never closed, and its "body" then ran as code.
# This pass tracks quotes across lines (skipping real heredoc bodies, whose
# quotes mean nothing) and writes a quoted `<<` as `<\003`, which
# drop_data_heredocs doesn't read as an opener; the caller turns \003 back.
mask_quoted_heredocs() {
  awk '
    BEGIN { st = 0; nt = 0 }   # st: 0 code, 1 single, 2 double quotes
    {
      line = $0
      if (nt > 0) {   # inside a heredoc body: the line is data
        s = line; sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s)
        if (s == terms[1]) { for (k = 1; k < nt; k++) terms[k] = terms[k + 1]; nt-- }
        print line; next
      }
      out = ""; n = length(line)
      for (i = 1; i <= n; i++) {
        c = substr(line, i, 1)
        if (st == 1) {
          if (esc && c == "\\") { out = out c substr(line, i + 1, 1); i++; continue }
          if (c == "\047") st = 0
          else if (c == "<" && substr(line, i + 1, 1) == "<") { out = out "<\003"; i++; continue }
          out = out c; continue
        }
        if (st == 2) {
          if (c == "\\") { out = out c substr(line, i + 1, 1); i++; continue }
          if (c == "\"") st = 0
          else if (c == "<" && substr(line, i + 1, 1) == "<") { out = out "<\003"; i++; continue }
          out = out c; continue
        }
        if (c == "\\") { out = out c substr(line, i + 1, 1); i++; continue }
        if (c == "#" && (i == 1 || substr(line, i - 1, 1) ~ /[[:space:];&|(]/)) { out = out substr(line, i); break }
        if (c == "\047") { esc = (i > 1 && substr(line, i - 1, 1) == "$"); st = 1; out = out c; continue }
        if (c == "\"") { st = 2; out = out c; continue }
        if (c == "<" && substr(line, i + 1, 1) == "<" && substr(line, i + 2, 1) != "<") {
          rest = substr(line, i + 2)
          if (match(rest, /^-?[ \t]*["\047\\]?[A-Za-z_][A-Za-z0-9_]*/)) {
            t = substr(rest, RSTART, RLENGTH); sub(/^-?[ \t]*["\047\\]?/, "", t)
            terms[++nt] = t
            out = out substr(line, i, 2 + RLENGTH); i += 1 + RLENGTH
            # a closing quote around the delimiter (<<"EOF") is not a new quote
            if (substr(line, i + 1, 1) ~ /["\047]/) { i++; out = out substr(line, i, 1) }
            continue
          }
        }
        if (c == "<" && substr(line, i + 1, 2) == "<<") { out = out "<<<"; i += 2; continue }
        out = out c
      }
      print out
    }'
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
  awk -v RS='\001' -v ORS='' -v SUBST="$SUBST" -v LIFT="$LIFT" -v WRAP="$WRAP_RE" -v SHELLS="$SHELLS_RE" -v TMUXRUN="$TMUX_RUN_RE" '
    function data(c) { return (c ~ /[[:space:];&|()`<>]/) ? "\001" : c }
    function lifts(cur) {
      return cur ~ ("(^|[[:space:]/])(" SHELLS "|su|sg|runuser|script|flock)([[:space:]]+[^[:space:]]+)*[[:space:]]+-[A-Za-z]*c[A-Za-z]*[[:space:]]*$") \
        || cur ~ /(^|[[:space:]])eval[[:space:]]/ || cur ~ /(^|[[:space:]\/])(ssh|watch|parallel)[[:space:]]/ \
        || cur ~ /(^|[[:space:]])trap[[:space:]]+(--[[:space:]]+)?$/ \
        || cur ~ /(^|[[:space:]\/])env([[:space:]]+[^[:space:]]+)*[[:space:]]+(-S|--split-string)[[:space:]=]*$/ \
        || cur ~ /(^|[[:space:]\/])nix-shell([[:space:]]+[^[:space:]]+)*[[:space:]]+--(run|command)[[:space:]=]*$/ \
        || cur ~ ("(^|[[:space:]/])(" SHELLS ")([[:space:]]+[^[:space:]]+)*[[:space:]]*<<<[[:space:]]*$") \
        || tmux_lifts(cur)
    }
    function tmux_lifts(cur) { return tmux_sub(cur) != "" }
    function tmux_sub(cur,   m) {
      if (!match(cur, "(^|[[:space:]/])tmux[[:space:]](.*[[:space:]])?(" TMUXRUN ")[[:space:]]")) return ""
      m = substr(cur, RSTART, RLENGTH - 1); sub(/.*[[:space:]]/, "", m); return m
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
      # a kill target the guard can name: the shell job list, a pid file
      if (code ~ /^[[:space:]]*jobs[[:space:]]+-p[[:space:]]*$/) return SUBST "jobs"
      if (code ~ /^[[:space:]]*cat[[:space:]]+["\047]?[^[:space:]"\047;&|<>`]+\.pid["\047]?[[:space:]]*$/) {
        w = code; sub(/^[[:space:]]*cat[[:space:]]+/, "", w); sub(/[[:space:]]+$/, "", w); gsub(/["\047]/, "", w)
        return SUBST "pidfile:" w
      }
      return SUBST
    }
    # at s[i] = "$" of "$(": return the inner code, leave i on the closing ")"
    function paren_body(   d, depth, body) {
      depth = 1; body = ""
      for (i += 2; i <= n; i++) { d = substr(s, i, 1); if (d == "(") depth++; else if (d == ")" && --depth == 0) break; body = body d }
      return body
    }
    # at s[i] = "$" of `$(cat <<'EOF'` (or <<"EOF", <<\EOF, <<-): the body is
    # text bash never runs, so the code is just `cat`. Leaves i on the closing
    # ")" and returns 1; returns 0 when the span is any other shape.
    function heredoc_arg(   rest, used, dash, dl, nl, line, tail) {
      rest = substr(s, i + 2)
      if (!match(rest, /^[[:space:]]*cat[[:space:]]*<<-?[[:space:]]*(\047[A-Za-z_][A-Za-z0-9_]*\047|"[A-Za-z_][A-Za-z0-9_]*"|\\[A-Za-z_][A-Za-z0-9_]*)[ \t]*\n/)) return 0
      used = RLENGTH; dl = substr(rest, 1, RLENGTH); dash = (dl ~ /<<-/)
      sub(/^[^<]*<<-?[[:space:]]*/, "", dl); sub(/[[:space:]]*$/, "", dl); gsub(/[\047"\\]/, "", dl)
      while (1) {
        tail = substr(rest, used + 1); nl = index(tail, "\n")
        if (!nl) return 0
        line = substr(tail, 1, nl - 1); used += nl
        if (dash) sub(/^\t+/, "", line)
        if (line == dl) break
      }
      if (!match(substr(rest, used + 1), /^[[:space:]]*\)/)) return 0
      i += 1 + used + RLENGTH
      return 1
    }
    # at s[j] = the first "(" of "((": bash reads arithmetic only when the
    # parentheses close as an adjacent "))"; `((cd x); (rm y))` is subshells
    function arith_at(j,   d, c) {
      d = 2
      for (j += 2; j <= n; j++) {
        c = substr(s, j, 1)
        if (c == "(") d++
        else if (c == ")") { d--; if (d == 1) return substr(s, j + 1, 1) == ")"; if (d == 0) return 1 }
      }
      return 0
    }
    # at s[i] = backtick: return the inner code, leave i on the closing backtick
    function tick_body(   j, body) {
      j = index(substr(s, i + 1), "`"); if (j == 0) j = n - i + 1
      body = substr(s, i + 1, j - 1); i += j; return body
    }
    {
      s = $0; n = length(s); out = ""; extra = ""; st = 0; ad = 0   # 0 code, 1/2 single/double data, 3/4 single/double lifted
      # a span lifted because tmux runs or types it: where it starts in out,
      # the subcommand, and every such span so far as SUB \037 TEXT \006
      tstart = 0; tsub = ""; tspans = ""
      # the tmux word and global options of the last tmux span, until an
      # unquoted separator: tmux runs B in `tmux run-shell A \; run-shell B` too
      tpre = ""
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
        if (c == "$" && substr(s, i + 1, 1) == "(" && substr(s, i + 2, 1) != "(") {
          out = out stand_in(heredoc_arg() ? "cat" : paren_body()); continue
        }
        if (c == "`") { out = out stand_in(tick_body()); continue }
        # arithmetic, $(( )) or a (( )) command: its parentheses are not a
        # subshell, so they are kept out of the split and the expression
        # stays one word; a (( )) command gets the no-op word `:`. A $( )
        # inside it was handled above and is still checked as code.
        if (ad > 0) { if (c == "(") ad++; else if (c == ")") ad--; out = out data(c); continue }
        if (c == "$" && substr(s, i + 1, 2) == "((" && arith_at(i + 1)) { out = out "$" data("(") data("("); ad = 2; i += 2; continue }
        if (st != 2 && c == "(" && substr(s, i + 1, 1) == "(" && arith_at(i)) {
          cur = out; sub(/.*[;&|(\n]/, "", cur)
          if (cur ~ /^[[:space:]]*(((if|elif|while|until|then|do|else|for|!)[[:space:]]+)*)$/) { out = out ": " data("(") data("("); ad = 2; i++; continue }
        }
        if (st == 2) {
          if (c == "\\" && i < n) { i++; out = out data(substr(s, i, 1)); continue }
          if (c == "\"") { st = 0; continue }
          out = out data(c); continue
        }
        if ((st == 3 && c == "\047") || (st == 4 && c == "\"")) {
          # a quote right after the closing one continues the same word
          nc = substr(s, i + 1, 1)
          if (nc == "\047" || nc == "\"") { st = (nc == "\047") ? 3 : 4; i++; continue }
          if (tstart) { tspans = tspans tsub "\037" substr(out, tstart) "\006"; tstart = 0 }
          out = out LIFT ";"; st = 0; continue
        }
        if (st == 4 && c == "\\" && substr(s, i + 1, 1) == "\"") { i++; continue }
        if (st != 0 && (c == "\047" || c == "\"")) continue
        # tmux A \; B runs B as another tmux command: split it off with the
        # same tmux word and global options, so B is judged as `tmux B`
        if (st == 0 && c == "\\" && substr(s, i + 1, 1) == ";") {
          cur = out; sub(/.*[;&|(\n]/, "", cur)
          if (match(cur, /(^|[[:space:]\/])tmux([[:space:]]+(-[LSf][[:space:]]*[^-[:space:]][^[:space:]]*|-[^[:space:]]+))*/)) {
            out = out "; " substr(cur, RSTART, RLENGTH) " "; i++; continue
          }
          if (tpre != "") { out = out "; " tpre " "; i++; continue }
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
          if (piped || lifts(cur)) {
            out = out ";" LIFT; st = (c == "\047") ? 3 : 4
            if (!piped && (tsub = tmux_sub(cur)) != "") {
              tstart = length(out) + 1
              if (match(cur, /(^|[[:space:]\/])tmux([[:space:]]+(-[LSf][[:space:]]*[^-[:space:]][^[:space:]]*|-[^[:space:]]+))*/)) tpre = substr(cur, RSTART, RLENGTH)
            }
          } else st = (c == "\047") ? 1 : 2
          continue
        }
        if (st == 0 && c ~ /[;&|()\n]/) { piped = 0; tpre = "" }
        out = out c
      }
      print out "\002" extra "\005" tspans
    }'
}

cmd_split() {
  local pending res marked seg _ _i _m _r ps_re lifted=0
  cmd="$1"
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
  # process_quotes returns the command, then \002, then the code it pulled out
  # of $( ) and backticks, then \005 and the spans it lifted because tmux runs
  # or types them; that code gets the same pass (nesting, up to 5 deep)
  pending="$(printf '%s\n' "$cmd" | mask_quoted_heredocs | drop_data_heredocs)"
  pending="${pending//$'\003'/<}"
  code_text="$pending"
  marked="" main_text="" tmux_spans=""
  for _ in 1 2 3 4 5; do
    [[ "$pending" == *[![:space:]]* ]] || break
    res="$(printf '%s' "$pending" | process_quotes)"
    [ -z "$marked" ] && main_text="${res%%$'\002'*}"
    marked+="${res%%$'\002'*}"$'\n'
    pending="${res#*$'\002'}"
    tmux_spans+="${pending#*$'\005'}"
    pending="${pending%%$'\005'*}"
  done
  marked+="$pending"
  # `py=($(cmd))` assigns an array; the parentheses are not a subshell whose
  # command word is the $( )
  marked="$(printf '%s' "$marked" | sed -E "s/(^|[^[:alnum:]_])([A-Za-z_][A-Za-z0-9_]*\+?=)\((${SUBST}[^[:space:]();&|]*)\)/\1\2\3/g")"
  # A lifted span is `;` LIFT … LIFT `;`, so after the split its first
  # segment starts with LIFT and its last ends with one
  segments=() seg_lifted=()
  while IFS= read -r seg; do
    [[ "$seg" == "$LIFT"* ]] && lifted=1
    seg_lifted+=("$lifted")
    [[ "$seg" == *"$LIFT" ]] && lifted=0
    segments+=("${seg//$LIFT/}")
  done < <(printf '%s\n' "$marked" | sed -E 's/\$\(|`|&&|\|\||[;&|()]/\n/g')
  # shellcheck disable=SC2034 # filtered is for the caller
  filtered="${marked//$LIFT/}" main_text="${main_text//$LIFT/}" tmux_spans="${tmux_spans//$LIFT/}"
}
