# shellcheck shell=bash
# wb-continue.sh — the verbs of `wb continue`: stage, arm, status, drop,
# pickup, release. Sourced lazily by wb.sh's dispatch (like
# wb-decide.sh), so this file only defines functions; no top-level command
# runs just by sourcing it. It calls wb.sh's own helpers at run time.
#
# A saved session (a rich /wb-continue save entry under "## Handoffs", its
# heading ending "— wb-save") that should carry on in a fresh context has ONE
# request per task, kept under
# ${XDG_STATE_HOME:-$HOME/.local/state}/wb/continue/<stem>/:
#   request      key=value lines, one per field (WBC_FIELDS below)
#   entry.md     the Handoffs entry as it was when the request was made, frozen
#   instruction  the raw instruction text (absent when there is none)
#   row          one picker line: state<TAB>reason<TAB>done-line<TAB>command
# The files other than `row` are never rewritten after the request is made, so
# what pickup prints is exactly what was armed. Every state change happens under
# the lock `continue-<stem>` (taken before the task lock whenever both are
# needed), appends one line to .../wb/continue.log, and rewrites `row`.
# wb/continue/born/<session-id> marks a session a restart started and holds its
# chain depth: how many automatic restarts in a row led to it (1 when Jet typed
# or released the restart; an empty legacy marker counts as 1), then the request
# id its launch prompt carries. "born" can
# never be a task stem, which always contains "--". wb/continue/hooked/<session-id>
# is written by the hook (SessionStart and Stop): a session without one started before
# the hook was installed (a /clear does not load plugins), so its Stop hook will
# never restart it; arm sends its requests to the ready list and records
# no_hook=1, so a release skips the turn-end checks only the Stop hook can feed.
# Arm sweeps markers over 30 days old.
#
# States: armed (the Stop hook may restart the pane), claimed, restarting,
# ready (waits for a release), refused, failed.
#
# A save goes stale only when Jet typed a prompt after its `created` time
# (_wbc_typed_since over the session's transcript); turns other sessions,
# notifications or crons opened never count.
# Each Stop records last_busy (anything blocks), last_cron (1 when a scheduled
# job is pending) and bg_tasks (the running non-monitor tasks, by description or
# command). bg_wait is when a release last waited only on background work: a
# second release within 60 s goes past it.
# wb/continue/picked-up/<id> marks a request the fresh Claude's pick-up removed,
# so the helper can tell that from a drop; pick-up sweeps markers over a day old.
# released=1 marks a restart Jet released (picker, prefix+y), for the pick-up text.
# stage_by=release marks a target stage Jet's release recorded at a stopping
# stage (wbch_release_target), not the arm.

# shellcheck source=/dev/null
source "${BASH_SOURCE[0]%/*}/lib-review-target.sh"

WBC_FIELDS=(id stem task_file state reason typed declined restart_born command
  session_id pane tmux_session model entry_sha entry_heading tip tree_sha
  worktree created updated new_session_id chain_depth save_tip save_tree
  last_stop last_busy effort permission_mode model_fallback released no_hook
  track stage stage_by last_cron bg_tasks bg_wait)

wbc_dir() { printf '%s/%s\n' "$(wb_continue_state_root)" "$1"; }

# wbc_get <stem> <field> — the field's value (blank when unset or no request).
wbc_get() {
  local f; f="$(wbc_dir "$1")/request"
  [ -f "$f" ] || return 1
  _wbc_kv_get "$f" "$2"
}

_wbc_kv_get() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    if [[ "$line" == "$2="* ]]; then printf '%s\n' "${line#*=}"; return 0; fi
  done < "$1"
  return 0
}

_wbc_oneline() { local v="${1//[$'\t\r\n']/ }"; printf '%s' "$v"; }

_wbc_write_file() { # <path> <content> — atomic: temp + mv
  local tmp="$1.tmp.$$"
  printf '%s' "$2" > "$tmp" && mv -f "$tmp" "$1"
}

# wbc_set <event> <stem> <state> <reason> [field=value ...] — CALLER HOLDS
# continue-<stem>. Merges the fields into the request (creating it), sets state
# and reason, stamps `updated`, rewrites `row`, appends the log line (not for
# the event `snapshot`, the Stop hook's per-turn bookkeeping).
wbc_set() {
  local event="$1" stem="$2" state="$3" reason="$4"; shift 4
  local dir f line k kv_arg
  local -A kv=()
  dir="$(wbc_dir "$stem")"; mkdir -p "$dir" || return 1
  f="$dir/request"
  if [ -f "$f" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
      kv["${line%%=*}"]="${line#*=}"
    done < "$f"
  fi
  for kv_arg in "$@"; do kv["${kv_arg%%=*}"]="${kv_arg#*=}"; done
  kv[stem]="$stem"; kv[state]="$state"; kv[reason]="$(_wbc_oneline "$reason")"
  kv[updated]="$EPOCHSECONDS"
  [ -n "${kv[created]:-}" ] || kv[created]="${kv[updated]}"
  local out=""
  for k in "${WBC_FIELDS[@]}"; do out+="$k=$(_wbc_oneline "${kv[$k]:-}")"$'\n'; done
  _wbc_write_file "$f" "$out" || return 1
  # A snapshot changes neither state nor reason, so the picker row stands.
  if [ "$event" = snapshot ] && [ -f "$dir/row" ]; then return 0; fi
  local done_line=""
  [ ! -f "$dir/entry.md" ] || done_line="$(_wbc_done_line "$dir/entry.md")"
  _wbc_write_file "$dir/row" "$state"$'\t'"${kv[reason]}"$'\t'"$(_wbc_oneline "$done_line")"$'\t'"${kv[command]:-}"$'\n'
  [ "$event" = snapshot ] || wb_continue_log "$event" "$stem" "${kv[id]:-}" "$state" "${kv[reason]}"
  return 0
}

# _wbc_done_line <entry-file> — first line of the entry's **Done:** field,
# bold leader stripped (the next non-blank line when the leader line is bare).
_wbc_done_line() {
  awk '
    found && NF { print; exit }
    !found && /^\*\*Done:\*\*/ { s = $0; sub(/^\*\*Done:\*\*[ \t]*/, "", s); if (s != "") { print s; exit } found = 1 }
  ' "$1"
}

_wbc_lock() { wb_task_lock_acquire_guarded "continue-$1"; }
_wbc_unlock() { wb_task_lock_release "continue-$1"; }

# _wbc_resolve_task [<task>] — the task file: <task> like wb append, else the
# current tmux session's task.
_wbc_resolve_task() {
  local q="${1:-}" session f
  if [ -n "$q" ]; then _wb_append_resolve_task "$q" "wb continue"; return; fi
  if [ -n "${TMUX_PANE:-}" ]; then
    session="$(tmux display-message -p -t "$TMUX_PANE" '#S' 2>/dev/null)" || session=""
    if [ -n "$session" ] && f="$(wb_session_task_file "$session")" && [ -f "$f" ]; then
      printf '%s\n' "$f"; return 0
    fi
  fi
  echo "wb continue: no task given and the current tmux session has none (pass <task>)" >&2
  return 1
}

# _wbc_live_entry <task-file> — the Handoffs entry (from its first "### " line,
# trailing blank lines dropped); returns 1 when there is none.
_wbc_live_entry() {
  local text
  _wb_has_heading "$1" Handoffs || return 1
  text="$(_wb_section_text "$1" Handoffs | awk 'f || /^### / { f = 1; print }')"
  [ -n "$text" ] || return 1
  printf '%s\n' "$text"
}

_wbc_sha() { sha256sum | cut -d' ' -f1; }

# _wbc_worktree <task-file> — the task's worktree, from its frontmatter the way
# cmd_down derives it.
_wbc_worktree() {
  local repo branch rel
  repo="$(wb_get_frontmatter "$1" repo)"
  branch="$(wb_get_frontmatter "$1" branch)"
  rel="$(wb_get_frontmatter "$1" worktree)"
  [ -n "$rel" ] || rel=".worktrees/$branch"
  printf '%s/%s\n' "$(wb_repo_dir "$repo")" "$rel"
}

# _wbc_tip <worktree> / _wbc_tree_sha <worktree> — the drift snapshot: branch
# tip, and a hash of status, diff against HEAD and each untracked file's bytes,
# so an edit to an already-dirty file or to an untracked file changes it.
_wbc_tip() { GIT_OPTIONAL_LOCKS=0 git -C "$1" rev-parse HEAD 2>/dev/null || true; }
_wbc_tree_sha() {
  local wt="$1"
  [ -d "$wt" ] || return 0
  {
    GIT_OPTIONAL_LOCKS=0 git -C "$wt" status --porcelain=v1 -uall 2>/dev/null
    GIT_OPTIONAL_LOCKS=0 git -C "$wt" diff HEAD --binary 2>/dev/null
    GIT_OPTIONAL_LOCKS=0 git -C "$wt" ls-files --others --exclude-standard -z 2>/dev/null |
      (cd "$wt" && xargs -0 -r sha256sum 2>/dev/null)
  } | _wbc_sha
}

# wbc_drift_check <stem> — prints the reason and returns 1 on the first failing
# check; 0 when the request still matches what is live. Callers check the state
# themselves: the helper runs this while the request is claimed, pickup while
# it is restarting.
wbc_drift_check() {
  local stem="$1" dir f live heading
  dir="$(wbc_dir "$stem")"
  [ -f "$dir/request" ] || { echo "no continue request for $stem"; return 1; }
  f="$(wbc_get "$stem" task_file)"
  [ -f "$f" ] || { echo "the task file is gone"; return 1; }
  live="$(_wbc_live_entry "$f")" || live=""
  heading="${live%%$'\n'*}"
  [ "$heading" = "$(wbc_get "$stem" entry_heading)" ] \
    || { echo "a newer Handoffs entry landed since the save"; return 1; }
  [ "$(printf '%s\n' "$live" | _wbc_sha)" = "$(wbc_get "$stem" entry_sha)" ] \
    || { echo "the save entry changed since it was armed"; return 1; }
  local wt; wt="$(wbc_get "$stem" worktree)"
  [ "$(_wbc_tip "$wt")" = "$(wbc_get "$stem" tip)" ] \
    || { echo "branch moved since the save"; return 1; }
  [ "$(_wbc_tree_sha "$wt")" = "$(wbc_get "$stem" tree_sha)" ] \
    || { echo "working tree changed since the save"; return 1; }
  return 0
}

# _wbc_stale_secs — how long a claimed or restarting request may go without an
# update: WB_CONTINUE_STALE_SECS, else 300 s or the helper's own longest wait
# (prompt timeout + pick-up timeout, defaults 20 and 120) plus 60 s, whichever
# is longer, so a healthy helper is never demoted while it still waits.
_wbc_stale_secs() {
  if [[ "${WB_CONTINUE_STALE_SECS:-}" =~ ^[0-9]+$ ]]; then printf '%s\n' "$WB_CONTINUE_STALE_SECS"; return 0; fi
  local p="${WB_CONTINUE_PROMPT_TIMEOUT:-20}" u="${WB_CONTINUE_PICKUP_TIMEOUT:-120}" n=300
  [[ "$p" =~ ^[0-9]+$ ]] || p=20
  [[ "$u" =~ ^[0-9]+$ ]] || u=120
  [ $((p + u + 60)) -le "$n" ] || n=$((p + u + 60))
  printf '%s\n' "$n"
}

# wbc_stale_demote <stem> — CALLER HOLDS continue-<stem>. A request claimed or
# restarting whose last update is older than _wbc_stale_secs, or
# whose recorded pane is gone, lost its helper (a hard kill the exit trap cannot
# see): log stale-claim and make it `failed`, naming the old session. Returns 0
# when it demoted one.
wbc_stale_demote() {
  local stem="$1" state updated pane old why="" age
  state="$(wbc_get "$stem" state 2>/dev/null)"
  case "$state" in claimed|restarting) ;; *) return 1 ;; esac
  updated="$(wbc_get "$stem" updated)"
  pane="$(wbc_get "$stem" pane)"
  if [[ "$updated" =~ ^[0-9]+$ ]] && age=$((EPOCHSECONDS - updated)) && [ "$age" -gt "$(_wbc_stale_secs)" ]; then
    why="no update for ${age}s"
  elif [ -n "$pane" ] && [ "$(tmux display-message -p -t "$pane" '#{pane_id}' 2>/dev/null)" != "$pane" ]; then
    why="its pane is gone"
  fi
  [ -n "$why" ] || return 1
  old="$(wbc_get "$stem" session_id)"
  wbc_set stale-claim "$stem" failed "the restart never finished ($why); the old session is $old: claude --resume $old"
}

# --- the session's own facts -------------------------------------------------

# _wbc_transcript_of <session-id> — that session's transcript, in any project dir.
_wbc_transcript_of() {
  local g
  for g in "${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}"/*/"$1.jsonl"; do
    if [ -f "$g" ]; then printf '%s\n' "$g"; return 0; fi
  done
  return 1
}

_wbc_transcript() {
  if [ "${WB_CONTINUE_TEST:-}" = 1 ] && [ -n "${WBC_TRANSCRIPT:-}" ]; then printf '%s\n' "$WBC_TRANSCRIPT"; return 0; fi
  [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || return 1
  _wbc_transcript_of "$CLAUDE_CODE_SESSION_ID"
}

# _wbc_last_opener <transcript> — the LAST user line with a turnOrigin: the
# prompt that opened the current turn (tool results and skill bodies have none).
_wbc_last_opener() {
  grep -aF '"turnOrigin"' "$1" 2>/dev/null \
    | jq -cR 'fromjson? | select(type == "object" and .type == "user" and (.turnOrigin != null))' 2>/dev/null \
    | tail -n 1
}

# _wbc_typed_since <transcript> <epoch> — 0 when a person typed a prompt stamped
# in <epoch>'s second or later anywhere in the transcript (a queued_command attachment
# with a human origin is one typed while a turn ran), 1 when not, 2 when the
# transcript or the epoch cannot be read. Messages from other sessions, task
# notifications and scheduled prompts never count; neither does a line with no
# readable stamp. The save's `created` is written during the save turn, at
# least a model round-trip after its own prompt, so that prompt never counts;
# a prompt queued in created's own second does.
_wbc_typed_since() {
  local out
  [ -r "$1" ] && [[ "$2" =~ ^[0-9]+$ ]] || return 2
  out="$(grep -aE '"turnOrigin"|"queued_command"' "$1" 2>/dev/null \
    | jq -nR --argjson since "$2" 'any(inputs | fromjson? | select(type == "object")
        | select((.type == "user" and .turnOrigin == "human" and .origin.kind? == "human")
            or (.type == "attachment" and .attachment.type? == "queued_command" and .attachment.origin.kind? == "human"))
        | (.timestamp // "") | strings | sub("\\.[0-9]+Z$"; "Z") | try fromdateiso8601 catch empty
        | select(. >= $since); true)' 2>/dev/null)"
  case "$out" in true) return 0 ;; false) return 1 ;; *) return 2 ;; esac
}

_wbc_typed_reason() {
  if [ "$1" = 2 ]; then echo "the session's transcript could not be read; save again"
  else echo "the session kept working after the save; save again"; fi
}

# _wbc_used_beyond_launch <transcript> <request-id> — 0 when a person sent that
# session a prompt other than the pick-up launch prompt, 1 when not, 2 when the
# transcript cannot be read. The launch prompt is `/wb-continue-pickup
# <request-id>`, which the transcript records as a command-name tag and a
# command-args tag holding exactly the id. A typed `/wb-continue <text>` is use
# even when the text holds the id. A
# prompt typed while a turn runs has no turnOrigin: it is a queued_command
# attachment.
_wbc_used_beyond_launch() {
  local out
  [ -r "$1" ] || return 2
  out="$(grep -aE '"turnOrigin"|"queued_command"' "$1" 2>/dev/null \
    | jq -nR --arg id "$2" 'any(inputs | fromjson? | select(type == "object")
        | if .type == "user" and .turnOrigin == "human" and .origin.kind == "human" then .message.content
          elif .type == "attachment" and .attachment.type? == "queued_command" and .attachment.origin.kind? == "human" then .attachment.prompt
          else empty end
        | (if type == "string" then . elif type == "array" then [.[]? | select(type == "object") | (.text? // empty)] | join("\n") else "" end)
        | select((contains("<command-name>/wb-continue-pickup</command-name>")
            and contains("<command-args>" + $id + "</command-args>")) | not); true)' 2>/dev/null)"
  case "$out" in true) return 0 ;; false) return 1 ;; *) return 2 ;; esac
}

# _wbc_typed_info — sets WBC_TYPED (1 only when the prompt that opened the
# current turn is a person's typed /wb-continue) and WBC_TYPED_ARGS (the raw
# text between <command-args> and the last </command-args>). The opener is the
# LAST user line with a turnOrigin (tool results and skill bodies have none; a
# cron-fired prompt has one, "scheduled", and no origin). Any doubt: 0.
_wbc_typed_info() {
  WBC_TYPED=0; WBC_TYPED_ARGS=""
  local tr last kind turn content rest
  tr="$(_wbc_transcript)" || return 0
  [ -r "$tr" ] || return 0
  last="$(_wbc_last_opener "$tr")" || last=""
  [ -n "$last" ] || return 0
  turn="$(printf '%s' "$last" | jq -r '.turnOrigin // empty' 2>/dev/null)" || return 0
  kind="$(printf '%s' "$last" | jq -r '.origin.kind // empty' 2>/dev/null)" || return 0
  [ "$turn" = human ] && [ "$kind" = human ] || return 0
  content="$(printf '%s' "$last" | jq -j 'if (.message.content | type) == "string" then .message.content else empty end' 2>/dev/null; printf x)"
  content="${content%x}"
  case "$content" in
    *'<command-name>/wb-continue</command-name>'*) ;;
    *) _wbc_typed_stacked "$tr" "$last"; return 0 ;;
  esac
  WBC_TYPED=1
  local open='<command-args>' close='</command-args>'
  if [[ "$content" == *"$open"* ]]; then
    rest="${content#*"$open"}"
    WBC_TYPED_ARGS="${rest%"$close"*}"
  fi
  return 0
}

# _wbc_typed_stacked <transcript> <opener> — Jet's `/wb-continue /<skill> …`:
# Claude Code records the /wb-continue line (human origin, no turnOrigin, its
# args stripped of the inner command) and makes the expanded inner command the
# turn's opener, marked stackedExpansion and sharing the first line's promptId.
# The full typed text is that line's stackedOriginalInput.
_wbc_typed_stacked() {
  local pid input
  pid="$(printf '%s' "$2" | jq -r 'select(.stackedExpansion == true) | .turnPromptId // .promptId // empty' 2>/dev/null)" || return 0
  [ -n "$pid" ] || return 0
  input="$(grep -aF '"stackedOriginalInput"' "$1" 2>/dev/null \
    | jq -jR --arg p "$pid" 'fromjson? | select(type == "object" and .type == "user" and .promptId == $p
        and .origin.kind? == "human" and (.message.content | type) == "string"
        and (.message.content | contains("<command-name>/wb-continue</command-name>")))
      | .stackedOriginalInput | strings' 2>/dev/null; printf x)"
  input="${input%x}"
  [[ "$input" =~ ^/wb-continue([[:space:]]|$) ]] || return 0
  WBC_TYPED=1
  input="${input#/wb-continue}"
  WBC_TYPED_ARGS="${input#"${input%%[![:space:]]*}"}"
}

_wbc_model() {
  local tr; tr="$(_wbc_transcript)" || return 0
  [ -r "$tr" ] || return 0
  grep -aF '"assistant"' "$tr" 2>/dev/null \
    | jq -rR 'fromjson? | select(type == "object" and .type == "assistant") | .message.model // empty' 2>/dev/null \
    | tail -n 1
}

_wbc_born() { [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] && [ -e "$(wb_continue_state_root)/born/$CLAUDE_CODE_SESSION_ID" ]; }

# _wbc_chain_depth — this session's restart chain depth: 0 when no restart
# started it, or when Jet typed it a prompt other than its pick-up launch (the
# marker's second line names the launch's request id; without one the launch
# can't be told apart, so the depth stands). Else its born marker's number (1
# when the marker is empty). A cron's prompt is not typed, so it never resets.
_wbc_chain_depth() {
  local d="" lid="" f
  _wbc_born || { echo 0; return 0; }
  f="$(wb_continue_state_root)/born/$CLAUDE_CODE_SESSION_ID"
  { read -r d; read -r lid; } <"$f" 2>/dev/null || true
  [[ "$d" =~ ^[0-9]+$ ]] && [ "$d" -ge 1 ] || d=1
  if [ -n "$lid" ] && _wbc_used_beyond_launch "$(_wbc_transcript)" "$lid"; then d=0; fi
  printf '%s\n' "$d"
}

_wbc_cap_reason() { printf 'the restart chain reached its cap (depth %s, cap %s); a release starts a new chain\n' "$1" "$2"; }

_wbc_chain_cap() {
  local cap="${WB_CONTINUE_CHAIN_CAP:-}"
  [[ "$cap" =~ ^[1-9][0-9]*$ ]] || cap="$([ -z "$1" ] || wb_track_cap "$1" 2>/dev/null)"
  [[ "$cap" =~ ^[1-9][0-9]*$ ]] || cap=3
  printf '%s\n' "$cap"
}

# --- review rounds ---------------------------------------------------------------
# A loop stage is one with a `max_rounds` fact: each fresh session that enters it
# runs one round.

# _wbc_rounds <task-file> <track> <stage> — rounds of the loop stage since the task
# last entered another stage that writes code: the stage-log lines that moved into
# it, under its own id or one it replaced. The ids it replaced were one round between
# them (haircut, review, fix), so only the first of them starts another.
_wbc_rounds() {
  local log; log="$(_wb_dossier_dir "$1")/summary/stages.log"
  [ -f "$log" ] || { echo 0; return 0; }
  awk -F'\t' -v want="$3" '
    FNR == NR { if ($1 == "stage") id[$2] = $2; else if ($1 == "alias" && !($2 in id)) { id[$2] = $3; if (!($3 in first)) first[$3] = $2 } else if ($1 == "fact" && $3 == "writes_code" && $4 == "yes") writes[$2] = 1; next }
    { if (id[$4] != want) { if (id[$4] in writes) n = 0 } else if ($4 == want || n == 0 || $4 == first[want]) n++ }
    END { print n + 0 }' <(_wb_track_records "$2") "$log"
}

# _wbc_round_limit <task-file> <track> <stage> — why a session's own restart may
# not start another round of <stage>; nothing when it may.
_wbc_round_limit() {
  local max; max="$(wb_track_stage_fact "$2" "$3" max_rounds)"
  [ -n "$max" ] || return 0
  [ "$(_wbc_rounds "$1" "$2" "$3")" -lt "$max" ] 2>/dev/null \
    || echo "$3 has had its $max rounds (max_rounds); only Jet can start another, by a release or a typed /wb-continue"
}

_wbc_task_trees() {
  local entry
  _wbc_worktree "$1"
  while IFS= read -r entry; do printf '%s/%s\n' "$(wb_repo_dir "${entry%%/*}")" "${entry#*/}"; done < <(_wb_task_worktrees "$1" quiet)
}

# _wbc_default_ref <worktree> — the default branch as the review gate finds it,
# else a local main or master. Nothing when there is none.
_wbc_default_ref() {
  local ref
  for ref in "$(review_target_default_branch "$1")" main master; do
    [ -n "$ref" ] && git -C "$1" rev-parse -q --verify "$ref^{commit}" >/dev/null 2>&1 || continue
    printf '%s\n' "$ref"; return 0
  done
}

# _wbc_stack_refs <worktree> <task-file> — `<sha>:<branch>` for the branch checked
# out there and for each other local branch of its stack: those holding the first
# commit HEAD has past the default branch. A branch checked out in another open
# task's worktree is that task's, not this one's.
_wbc_stack_refs() {
  local g=(env GIT_OPTIONAL_LOCKS=0 git -C "$1") def mb first="" cur ref path rel
  cur="$("${g[@]}" symbolic-ref -q --short HEAD 2>/dev/null)" || cur=""
  printf '%s:%s\n' "$(_wbc_tip "$1")" "$cur"
  def="$(_wbc_default_ref "$1")"
  [ -n "$def" ] && mb="$("${g[@]}" merge-base "$def" HEAD 2>/dev/null)" \
    && first="$("${g[@]}" rev-list --first-parent --reverse "$mb..HEAD" 2>/dev/null)"
  [ -n "$first" ] || return 0
  while IFS=$'\t' read -r ref path; do
    [ "${ref#*:}" != "$cur" ] || continue
    rel="${path#"$CODE_DIR"/}"
    [ -z "$path" ] || [ "$rel" = "$path" ] || ! wb_worktree_other_owner "${rel%%/*}" "${rel#*/}" "$2" >/dev/null || continue
    printf '%s\n' "$ref"
  done < <("${g[@]}" for-each-ref --contains "${first%%$'\n'*}" --format='%(objectname):%(refname:lstrip=2)%09%(worktreepath)' refs/heads 2>/dev/null)
}

_wbc_tree_hash() {
  { GIT_OPTIONAL_LOCKS=0 git -C "$1" status --porcelain -uno; GIT_OPTIONAL_LOCKS=0 git -C "$1" diff HEAD --binary --no-ext-diff; } 2>/dev/null | sha256sum | cut -c1-16
}

# _wbc_code_snapshot <task-file> — one line: per worktree of the task, `tree=<hash
# of its uncommitted tracked changes>`, then its _wbc_stack_refs.
_wbc_code_snapshot() {
  local wt out="" ref
  while IFS= read -r wt; do
    out+=" tree=$(_wbc_tree_hash "$wt")"
    while IFS= read -r ref; do out+=" $ref"; done < <(_wbc_stack_refs "$wt" "$1" | sort -u)
  done < <(_wbc_task_trees "$1")
  printf '%s\n' "${out# }"
}

# _wbc_only_haircuts <worktree> <old sha> <new sha> [<other known sha>...] — every
# commit <new sha> adds is a haircut's. One that a rebase only copied, or that the
# default branch already has, is not new.
_wbc_only_haircuts() {
  local wt="$1" range="$2...$3" def subjects
  shift 3
  def="$(_wbc_default_ref "$wt")"
  subjects="$(git -C "$wt" log --cherry-pick --right-only --no-merges --format=%s "$range" --not "$@" ${def:+"$def"} 2>/dev/null)" || return 1
  ! grep -qvE '^(chore: trim comments|test: drop redundant tests) \(haircut' <<<"${subjects:-chore: trim comments (haircut}"
}

# _wbc_code_moved <task-file> <snapshot> <start|review> — the task's code has
# changed since the snapshot. Checking out another branch of the stack, naming a
# new one, or a branch leaving the stack is no change. Since a round's start,
# neither is a haircut commit.
_wbc_code_moved() {
  local wt tree tok sha name base u=0
  local -a snap trees=() refs=()
  local -A at known
  read -ra snap <<<"$2"
  for tok in "${snap[@]}"; do
    if [[ "$tok" == tree=* ]]; then trees+=("${tok#tree=}"); refs+=(""); else refs[-1]+="$tok "; fi
  done
  while IFS= read -r wt; do
    [ "$u" -lt "${#trees[@]}" ] || return 0
    tree="$(_wbc_tree_hash "$wt")"
    [ "$tree" = "${trees[u]}" ] || { [ "$3" = start ] && [ "$tree" = "$(sha256sum </dev/null | cut -c1-16)" ]; } || return 0
    at=() known=()
    for tok in ${refs[u]}; do
      known["${tok%%:*}"]=1
      [ -z "${tok#*:}" ] || at["${tok#*:}"]="${tok%%:*}"
    done
    while IFS= read -r tok; do
      sha="${tok%%:*}"; name="${tok#*:}"; base=""
      [ -z "$name" ] || base="${at["$name"]:-}"
      [ "$sha" != "$base" ] || continue
      [ -n "$base" ] || [ -z "${known["$sha"]:-}" ] || continue
      [ "$3" = start ] || return 0
      tok="$base"; [ -n "$tok" ] || for tok in "${!known[@]}"; do break; done
      unset "known[$tok]"
      _wbc_only_haircuts "$wt" "$tok" "$sha" "${!known[@]}" || return 0
      known["$tok"]=1
    done < <(_wbc_stack_refs "$wt" "$1"
      for name in "${!at[@]}"; do git -C "$wt" for-each-ref --format='%(objectname):%(refname:lstrip=2)' "refs/heads/$name" 2>/dev/null; done)
    u=$((u + 1))
  done < <(_wbc_task_trees "$1")
  [ "$u" -ne "${#trees[@]}" ]
}

_wbc_loop_stage() {
  local track stage
  track="$(wb_get_frontmatter "$1" track)"; read -r track <<<"$track"
  stage="$(wb_get_frontmatter "$1" stage)"; read -r stage <<<"$stage"
  [ -n "$track" ] && stage="$(wb_track_stage_id "$track" "$stage")" \
    && [ -n "$(wb_track_stage_fact "$track" "$stage" max_rounds)" ] && printf '%s\n' "$stage"
}

# _wbc_record_round <task-file> <session> <start|review> — in a loop stage, one line
# in reviews.log: time, session, start or review, stage, code snapshot.
_wbc_record_round() {
  local stage log
  stage="$(_wbc_loop_stage "$1")" || return 0
  log="$(_wb_dossier_dir "$1")/summary/reviews.log"
  mkdir -p "${log%/*}" 2>/dev/null || return 0
  printf '%s\t%s\t%s\t%s\t%s\n' "$(date '+%Y-%m-%dT%H:%M:%S%z')" "$2" "$3" "$stage" "$(_wbc_code_snapshot "$1")" >>"$log" 2>/dev/null || true
}

# _wbc_carry_session <task-file> <old session> <new session> — in a loop stage the
# new session gets the old one's line: a stage-log line would count as a round.
_wbc_carry_session() {
  local track stage log row
  if _wbc_loop_stage "$1" >/dev/null; then
    log="$(_wb_dossier_dir "$1")/summary/reviews.log"
    row="$(awk -F'\t' -v OFS='\t' -v s="$2" -v n="$3" 's != "" && $2 == s { $2 = n; l = $0 } END { print l }' "$log" 2>/dev/null)"
    [ -z "$row" ] || printf '%s\n' "$row" >>"$log" 2>/dev/null || true
    return 0
  fi
  track="$(wb_get_frontmatter "$1" track)"; read -r track <<<"$track"
  stage="$(wb_get_frontmatter "$1" stage)"; read -r stage <<<"$stage"
  [ -n "$track" ] && stage="$(wb_track_stage_id "$track" "$stage")" || return 0
  [ "$(wb_track_stage_fact "$track" "$stage" writes_code)" != yes ] || wb_stage_log_append "$1" "$track" "$stage" "$stage" "$3"
}

# _wbc_round_spent <task-file> <session> — when the code has changed since the
# session's last line in reviews.log, prints `fixes <stage>` after its own review,
# else `code <stage>`. A session with no line there (one a /clear started) is held
# to the log's last line while the task is in the loop stage. Non-zero otherwise.
_wbc_round_spent() {
  local log row kind stage snap why=code
  log="$(_wb_dossier_dir "$1")/summary/reviews.log"
  row="$(awk -F'\t' -v s="$2" '$2 == s { l = $0 } END { print l }' "$log" 2>/dev/null)"
  if [ -n "$row" ]; then [[ "$row" != *$'\treview\t'* ]] || why=fixes
  elif _wbc_loop_stage "$1" >/dev/null; then row="$(tail -n 1 "$log" 2>/dev/null)"; fi
  IFS=$'\x1f' read -r _ _ kind stage snap <<<"${row//$'\t'/$'\x1f'}"
  [ -n "$snap" ] && _wbc_code_moved "$1" "$snap" "$kind" || return 1
  printf '%s %s\n' "$why" "$stage"
}

# --- runs ------------------------------------------------------------------------
# A run is what Jet opens on a lane at a stopping stage, by typing /wb-continue
# or by releasing a restart waiting there:
# wb/continue/run/<stem> holds `session=` (the last session that armed),
# `progress=` (see _wbc_progress) and `stalls=`. _wbc_make and
# wbch_release_target (wb-continue-hook.sh, through _wbc_jet_opens_run) write it;
# wb set and wb done remove it (wb_run_marker_remove). Every read and write
# happens under continue-<stem>.

_wbc_run_marker() { wb_run_marker_path "$1"; }

# _wbc_run_open <stem> <track> — a run is open for the task: its marker exists
# and the track's definition says `cap: none`. The one answer both cap checks
# (the arm's and the Stop hook's) use. CALLER HOLDS continue-<stem>.
_wbc_run_open() {
  [ -n "$2" ] && [ -f "$(_wbc_run_marker "$1")" ] && [ "$(wb_track_cap "$2" 2>/dev/null)" = none ]
}

_wbc_run_get() {
  local f; f="$(_wbc_run_marker "$1")"
  [ -f "$f" ] || return 0
  _wbc_kv_get "$f" "$2"
}

_wbc_run_write() {
  local m; m="$(_wbc_run_marker "$1")"
  mkdir -p "${m%/*}" && _wbc_write_file "$m" "session=$2"$'\n'"progress=$(_wbc_oneline "$3")"$'\n'"stalls=$4"$'\n'
}

# _wbc_progress <task-file> <target-stage> <primary tip> — what a restart must
# change to count as progress: the stage it targets and the branch tip of every
# worktree the task has (worktree: and each worktrees: entry).
_wbc_progress() {
  local out="$2 $3" entry
  while IFS= read -r entry; do
    out+=" $(_wbc_tip "$(wb_repo_dir "${entry%%/*}")/${entry#*/}")"
  done < <(_wb_task_worktrees "$1" quiet)
  printf '%s\n' "$out"
}

# _wbc_jet_opens_run <stem> <session> <track> <stage> <progress> — Jet's approval at a
# stop stage of a cap-none track (his typed arm, or his release) opens a run:
# writes the marker, so the chain cap stops applying. Any other stage, a capped
# track or an unreadable definition opens none. Never call it for a session's
# own arm or release. CALLER HOLDS continue-<stem>.
_wbc_jet_opens_run() {
  [ "$(wb_track_cap "$3" 2>/dev/null)" = none ] \
    && [ "$(wb_track_stage_kind "$3" "$4" 2>/dev/null)" = stop ] \
    && _wbc_run_write "$1" "$2" "$5" 0
}

# _wbc_run_brake <stem> <progress> — a session-written arm on an open run. A
# new session (or one with no id) compares its progress with the marker's:
# equal adds a stall, different resets to 0. The same session arming again
# changes nothing. False at two stalls, with WBC_BRAKE_REASON saying why.
# CALLER HOLDS continue-<stem>.
_wbc_run_brake() {
  local stem="$1" progress="$2" sid="${CLAUDE_CODE_SESSION_ID:-}" stalls
  WBC_BRAKE_REASON="$WBC_NO_PROGRESS_REASON"
  stalls="$(_wbc_run_get "$stem" stalls)"
  [[ "$stalls" =~ ^[0-9]+$ ]] || stalls=0
  if [ -z "$sid" ] || [ "$sid" != "$(_wbc_run_get "$stem" session)" ]; then
    if [ "$(_wbc_oneline "$progress")" = "$(_wbc_run_get "$stem" progress)" ]; then stalls=$((stalls + 1)); else stalls=0; fi
    # A count that can't be saved never rises, so treat the failure as a stall.
    if ! _wbc_run_write "$stem" "$sid" "$progress" "$stalls"; then
      stalls=2; WBC_BRAKE_REASON="$WBC_STALL_WRITE_REASON"
    fi
  fi
  [ "$stalls" -lt 2 ]
}

WBC_NO_PROGRESS_REASON="no progress: two restarts in a row left the stage and every branch tip unchanged; a typed /wb-continue starts the leg again"
WBC_STALL_WRITE_REASON="the leg's stall count could not be saved, so the brake stops the leg; a typed /wb-continue starts it again"

# _wbc_tree_clean <dir> — the tree has no changes; a git error is not clean.
_wbc_tree_clean() {
  local out
  [ -d "$1" ] || return 1
  out="$(GIT_OPTIONAL_LOCKS=0 git -C "$1" status --porcelain=v1 -uall 2>/dev/null)" || return 1
  [ -z "$out" ]
}

_wbc_hooked() {
  local d; d="$(wb_continue_state_root)/hooked"
  find "$d" -type f -mtime +30 -delete 2>/dev/null || true
  [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] && [ -e "$d/$CLAUDE_CODE_SESSION_ID" ]
}

WBC_NO_HOOK_REASON="this Claude has no wb-continue hook (it started before the hook was installed); restart Claude to get the hook"

# _wbc_run_block <entry-file> — the lines of the entry's first ```run fence.
_wbc_run_block() {
  awk '/^```run[ \t]*$/ && !seen { inb = 1; seen = 1; next } inb && /^```/ { exit } inb { print }' "$1"
}

# wbc_command_full <stem> — the command to carry out: the instruction when the
# request has one, else the frozen entry's run block (may be empty).
wbc_command_full() {
  local dir; dir="$(wbc_dir "$1")"
  if [ -f "$dir/instruction" ]; then cat "$dir/instruction"; else _wbc_run_block "$dir/entry.md"; fi
}

# _wbc_review_class <command> — 0: a review command whose every argument is a
# read-only review option (the only session-written command the Stop hook
# restarts on its own); 1: not a review command; 2: a review command with
# anything else (an option that applies fixes or posts, a free word, a second
# line, shell syntax).
_wbc_review_class() {
  local c="$1" first kind w v='[A-Za-z0-9._/@~+:-]+' prev=""
  local -a words
  c="${c#"${c%%[![:space:]]*}"}"
  c="${c%"${c##*[![:space:]]}"}"
  first="${c%%[[:space:]]*}"
  case "$first" in
    /ce-code-review|/compound-engineering:ce-code-review) kind=ce ;;
    /code-review) kind=cr ;;
    *) return 1 ;;
  esac
  [[ "$c" != *$'\n'* ]] || return 2
  read -ra words <<<"${c#"$first"}"
  for w in "${words[@]}"; do
    if [ "$prev" = --max-findings ]; then
      [[ "$w" =~ ^([0-9]+|all)$ ]] || return 2
      prev=""; continue
    fi
    [[ "$w" =~ ^[0-9]+$ ]] && continue
    if [ "$kind" = ce ]; then
      [[ "$w" =~ ^(plan|base|depth|grouping):$v$ || "$w" =~ ^mode:(agent|headless)$ ]] || return 2
    else
      case "$w" in
        low|medium|high|xhigh) ;;
        --max-findings) prev="$w" ;;
        --max-findings=*) [[ "${w#*=}" =~ ^([0-9]+|all)$ ]] || return 2 ;;
        *) return 2 ;;
      esac
    fi
  done
  [ -z "$prev" ] || return 2
  return 0
}

# _wbc_auto_class <command> — may a session-written command restart by itself?
# 0: yes (a read-only review, /ce-work with at most one .md plan path, a bare
# /haircut); 1: not on that list; 2: on it with other arguments. Sets
# WBC_AUTO_REASON to the lane reason either way.
_wbc_auto_class() {
  local c="$1" first rest rc=0
  c="${c#"${c%%[![:space:]]*}"}"
  c="${c%"${c##*[![:space:]]}"}"
  first="${c%%[[:space:]]*}"
  rest="${c#"$first"}"
  rest="${rest#"${rest%%[![:space:]]*}"}"
  case "$first" in
    /ce-work|/compound-engineering:ce-work)
      if [[ "$c" != *$'\n'* ]] && { [ -z "$rest" ] || [[ "$rest" =~ ^[A-Za-z0-9._/@~+:-]+\.md$ ]]; }; then
        WBC_AUTO_REASON="a /ce-work stage, requested by the session"; return 0
      fi
      WBC_AUTO_REASON="the /ce-work command has arguments other than one plan path"; return 2 ;;
    /haircut)
      if [ -z "$rest" ]; then WBC_AUTO_REASON="a /haircut stage, requested by the session"; return 0; fi
      WBC_AUTO_REASON="the /haircut command has arguments"; return 2 ;;
  esac
  _wbc_review_class "$c" || rc=$?
  case $rc in
    0) WBC_AUTO_REASON="a code review, requested by the session" ;;
    2) WBC_AUTO_REASON="the review command has arguments that are not read-only review options" ;;
    *) WBC_AUTO_REASON="the command is not one that restarts by itself (/ce-work, /haircut, a read-only code review)" ;;
  esac
  return "$rc"
}

# --- tracks ----------------------------------------------------------------------

# _wbc_slash_name <command> — the command's first word with the plugin prefix
# dropped, so /compound-engineering:ce-work reads as /ce-work. Empty when the
# command does not start with a slash.
_wbc_slash_name() {
  local c="$1" first
  c="${c#"${c%%[![:space:]]*}"}"
  first="${c%%[[:space:]]*}"
  [[ "$first" == /* ]] || return 0
  printf '%s\n' "${first/#\/compound-engineering:/\/}"
}

# _wbc_stage_lists <track> <stage> <slash-name> <rest> — the stage lists the
# command (for /track, only when <rest> is the stage's own id).
_wbc_stage_lists() {
  wb_track_stage_commands "$1" "$2" | grep -Fxq -- "$3" || return 1
  [ "$3" != /track ] || [ "$(wb_track_stage_id "$1" "$4")" = "$2" ]
}

# _wbc_track_lists <track> <slash-name> <rest> — some stage of the track lists
# the command (for /track, the stage <rest> names, when it lists /track).
_wbc_track_lists() {
  local track="$1" name="$2" rest="$3" id
  [ -n "$name" ] || return 1
  while IFS= read -r id; do
    _wbc_stage_lists "$track" "$id" "$name" "$rest" && return 0
  done < <(wb_track_stages "$track")
  return 1
}

# _wbc_track_target <track> <stage> <command> <strict> — the stage a command
# on a tracked task belongs to: the current stage, else the stage directly
# after it, and only an auto stage that lists the command's slash-name. /track
# also needs exactly that stage's id after it. Sets WBC_TRACK_TARGET (empty
# when none) and WBC_TRACK_REASON (why not); returns 0 only when the command
# is allowed. <strict> 1 is a session-written arm: a stop stage takes nothing,
# and /ce-work, /haircut and the reviews keep the argument rules of
# _wbc_auto_class (its reason lands in WBC_AUTO_REASON). <strict> 0 is Jet's
# typed arm, matched by command name alone; at a stop stage, a command no
# stage lists targets the next stage.
_wbc_track_target() {
  local track="$1" stage="$2" command="$3" strict="$4"
  local stages i idx=-1 next="" cand name rest c first
  local -a ids
  WBC_TRACK_TARGET=""; WBC_TRACK_REASON=""
  if ! stages="$(wb_track_stages "$track")"; then
    WBC_TRACK_REASON="the definition of track $track could not be read, so no stage can be checked"; return 1
  fi
  mapfile -t ids <<<"$stages"
  if [ -z "$stage" ]; then
    WBC_TRACK_REASON="the task has track $track but no stage recorded"; return 1
  fi
  ! i="$(wb_track_stage_id "$track" "$stage")" || stage="$i"
  for i in "${!ids[@]}"; do [ "${ids[$i]}" = "$stage" ] && idx=$i; done
  if [ "$idx" -lt 0 ]; then
    WBC_TRACK_REASON="stage $stage is not one of track $track's stages in its definition"; return 1
  fi
  next="${ids[$((idx + 1))]:-}"
  if [ "$strict" = 1 ] && [ "$(wb_track_stage_kind "$track" "$stage")" = stop ]; then
    WBC_TRACK_REASON="stage $stage is a stopping stage; a restart from it waits for Jet"; return 1
  fi
  c="${command#"${command%%[![:space:]]*}"}"; c="${c%"${c##*[![:space:]]}"}"
  first="${c%%[[:space:]]*}"; rest="${c#"$first"}"; rest="${rest#"${rest%%[![:space:]]*}"}"
  name="$(_wbc_slash_name "$c")"
  # Jet's typed arm at a stop stage with a command no stage lists (free
  # words, say) moves the lane on to the next stage.
  if [ "$strict" = 0 ] && [ -n "$next" ] && [ "$(wb_track_stage_kind "$track" "$stage")" = stop ] \
    && ! _wbc_track_lists "$track" "$name" "$rest"; then
    WBC_TRACK_TARGET="$next"; return 0
  fi
  if [ -z "$name" ]; then
    WBC_TRACK_REASON="the command is not a slash command, so it is not one that stage $stage${next:+ or the next stage, $next,} lists"; return 1
  fi
  if [ "$name" = /track ] && { [[ "$c" == *$'\n'* ]] || [ -z "$rest" ] || [[ "$rest" =~ [[:space:]] ]]; }; then
    WBC_TRACK_REASON="the /track command must be followed by exactly one stage id and nothing else"; return 1
  fi
  for cand in "$stage" "$next"; do
    [ -n "$cand" ] || continue
    [ "$(wb_track_stage_kind "$track" "$cand")" = auto ] || continue
    _wbc_stage_lists "$track" "$cand" "$name" "$rest" || continue
    WBC_TRACK_TARGET="$cand"; break
  done
  if [ -z "$WBC_TRACK_TARGET" ]; then
    if [ "$name" = /track ] && [ -n "$next" ] && [ "$rest" = "$next" ] && [ "$(wb_track_stage_kind "$track" "$next")" = stop ]; then
      WBC_TRACK_REASON="the next stage, $next, is a stopping stage"
    else
      WBC_TRACK_REASON="${name}${rest:+ $rest} belongs to neither stage $stage nor the next stage${next:+, $next}"
    fi
    return 1
  fi
  [ "$strict" = 1 ] || return 0
  if [ "$name" = /track ]; then
    WBC_AUTO_REASON="a /track $WBC_TRACK_TARGET stage, requested by the session"; return 0
  fi
  _wbc_auto_class "$c" && return 0
  WBC_TRACK_TARGET=""; WBC_TRACK_REASON="$WBC_AUTO_REASON"
  return 1
}

# --- stage / arm ---------------------------------------------------------------

# _wbc_make <verb> <task> <decline> — shared body of stage and arm. Instruction
# comes from the typed prompt record, else stdin (session-initiated arm only).
_wbc_make() {
  local verb="$1" task="$2" decline="$3"
  local task_file stem existing_state
  task_file="$(_wbc_resolve_task "$task")" || return 1
  stem="$(basename -- "$task_file" .md)"

  local typed=0 instruction="" born=0 depth=0
  if [ "$verb" = arm ]; then
    _wbc_typed_info
    if [ "$WBC_TYPED" = 1 ]; then typed=1; instruction="$WBC_TYPED_ARGS"
    elif [ ! -t 0 ]; then instruction="$(cat)"; fi
    [[ "$instruction" == *[![:space:]]* ]] || instruction=""
  fi
  _wbc_born && born=1
  depth="$(_wbc_chain_depth)"

  _wbc_lock "$stem" || return $?
  wbc_stale_demote "$stem" || true
  existing_state="$(wbc_get "$stem" state 2>/dev/null)" || existing_state=""
  case "$existing_state" in
    claimed|restarting)
      _wbc_unlock "$stem"
      echo "wb continue: $verb left alone — the request for $stem is $existing_state" >&2
      [ "$verb" = stage ] && return 0
      return 1 ;;
  esac

  # The live entry, read under the task lock (continue-<stem> is already held).
  local entry heading
  wb_task_lock_acquire_guarded "$task_file" || { _wbc_unlock "$stem"; return 1; }
  entry="$(_wbc_live_entry "$task_file")" || entry=""
  wb_task_lock_release "$task_file"
  heading="${entry%%$'\n'*}"
  if [[ "$heading" != *' — wb-save' ]]; then
    _wbc_unlock "$stem"
    echo "wb continue: $verb refused — the live Handoffs entry in $stem is not a save entry (run /wb-continue stay first)" >&2
    return 1
  fi

  local dir; dir="$(wbc_dir "$stem")"
  # What the save saw of git, when the request on file is this same save
  # (the save's stage, or an earlier arm of it): the automatic lane needs
  # the branch and tree unchanged since then. save_tip/save_tree carry the
  # first snapshot forward, so a re-arm can't adopt a later one.
  local entry_sha save_tip="" save_tree="" same_save=0
  entry_sha="$(printf '%s\n' "$entry" | _wbc_sha)"
  if [ -f "$dir/request" ] && [ "$(wbc_get "$stem" entry_heading)" = "$heading" ] \
    && [ "$(wbc_get "$stem" entry_sha)" = "$entry_sha" ]; then
    same_save=1; save_tip="$(wbc_get "$stem" save_tip)"; save_tree="$(wbc_get "$stem" save_tree)"
    if [ -z "$save_tip" ]; then save_tip="$(wbc_get "$stem" tip)"; save_tree="$(wbc_get "$stem" tree_sha)"; fi
  fi
  mkdir -p "$dir" || { _wbc_unlock "$stem"; return 1; }
  _wbc_write_file "$dir/entry.md" "$entry"$'\n'
  if [ -n "$instruction" ]; then _wbc_write_file "$dir/instruction" "$instruction"; else rm -f "$dir/instruction"; fi

  local command raw_command
  raw_command="$(wbc_command_full "$stem")"
  command="$(_wbc_oneline "$raw_command")"
  command="${command#"${command%%[![:space:]]*}"}"; command="${command%"${command##*[![:space:]]}"}"

  local wt tip tree
  wt="$(_wbc_worktree "$task_file")"
  tip="$(_wbc_tip "$wt")"; tree="$(_wbc_tree_sha "$wt")"

  # A tracked task's session-written arm is classed by its track's stage
  # list; Jet's typed arm stays unclassed and only records the target stage.
  local track="" cur_stage="" auto_rc=0 target_stage=""
  if [ "$verb" = arm ]; then
    track="$(wb_get_frontmatter "$task_file" track)"; read -r track <<<"$track"
    cur_stage="$(wb_get_frontmatter "$task_file" stage)"; read -r cur_stage <<<"$cur_stage"
    if [ -z "$track" ]; then
      [ "$typed" = 1 ] || _wbc_auto_class "$raw_command" || auto_rc=$?
    elif [ "$typed" = 1 ]; then
      _wbc_track_target "$track" "$cur_stage" "$raw_command" 0 || true
      target_stage="$WBC_TRACK_TARGET"
    else
      _wbc_track_target "$track" "$cur_stage" "$raw_command" 1 || auto_rc=$?
      target_stage="$WBC_TRACK_TARGET"
      [ "$auto_rc" = 0 ] || WBC_AUTO_REASON="$WBC_TRACK_REASON"
    fi
  fi

  # Runs: Jet's typed arm at a stop stage opens one (_wbc_jet_opens_run), and
  # on an open run it resets the stall count. His release opens one too
  # (wbch_release_target in wb-continue-hook.sh).
  local run_open=0 progress=""
  if [ "$verb" = arm ] && [ -n "$track" ]; then
    progress="$(_wbc_progress "$task_file" "$target_stage" "$tip")"
    _wbc_run_open "$stem" "$track" && run_open=1
    if [ "$typed" = 1 ] && [ "$run_open" = 1 ]; then
      _wbc_run_write "$stem" "${CLAUDE_CODE_SESSION_ID:-}" "$progress" 0
    elif [ "$typed" = 1 ] && _wbc_jet_opens_run "$stem" "${CLAUDE_CODE_SESSION_ID:-}" "$track" "$cur_stage" "$progress"; then
      run_open=1
    fi
  fi

  local move_refusal=""
  if [ -n "$target_stage" ] && [ "$target_stage" != "$cur_stage" ]; then
    move_refusal="$(wb_stage_move_check "$task_file" "$track" "$cur_stage" "$target_stage")" || true
    [ -z "$move_refusal" ] || move_refusal="the move to $target_stage is refused: $move_refusal"
  elif [ -n "$track" ] && [ -z "$target_stage" ]; then
    move_refusal="$(_wb_track_store_fault)" || true
  fi

  local state reason no_hook=0 cap round_limit=""
  cap="$(_wbc_chain_cap "$track")"
  [ -z "$target_stage" ] || round_limit="$(_wbc_round_limit "$task_file" "$track" "$target_stage")"
  _wbc_hooked || no_hook=1
  if [ "$verb" = stage ]; then state=ready; reason="saved; waits for a release"
  elif [ -e "${XDG_STATE_HOME:-$HOME/.local/state}/wb/disable-continue" ]; then
    state=ready; reason="the wb-continue hooks are switched off (wb/disable-continue exists)"
  elif [ "$no_hook" = 1 ]; then state=ready; reason="$WBC_NO_HOOK_REASON"
  elif [ "$decline" = 1 ]; then state=ready; reason="the session declined an automatic restart"
  elif [ -n "$move_refusal" ]; then state=ready; reason="$(_wbc_oneline "$move_refusal")"
  elif [ "$typed" = 1 ]; then state=armed; reason="typed by Jet"
  elif [ -n "$round_limit" ]; then state=ready; reason="$round_limit"
  elif [ "$run_open" = 0 ] && [ "$depth" -ge "$cap" ]; then
    state=ready; reason="$(_wbc_cap_reason "$depth" "$cap")"
  elif [ "$auto_rc" != 0 ]; then state=ready; reason="$WBC_AUTO_REASON"
  elif [ "$run_open" = 1 ] && ! _wbc_run_brake "$stem" "$progress"; then
    state=ready; reason="$WBC_BRAKE_REASON"
  elif [ -z "$tip" ]; then
    state=ready; reason="the branch tip could not be read; an automatic restart needs it"
  elif [ "$same_save" = 1 ] && [ "$tip" != "$save_tip" ]; then
    state=ready; reason="the branch moved since the save; an automatic restart needs it unchanged"
  elif [ "$same_save" = 1 ] && [ "$tree" != "$save_tree" ]; then
    state=ready; reason="the working tree changed since the save; an automatic restart needs it unchanged"
  elif [ "$same_save" = 0 ] && ! _wbc_tree_clean "$wt"; then
    state=ready; reason="the working tree has uncommitted changes; an automatic restart needs it clean"
  else state=armed; reason="$WBC_AUTO_REASON"
  fi

  local model pane tsess
  model="$(_wbc_model)"; pane="${TMUX_PANE:-}"; tsess=""
  if [ -n "$pane" ]; then tsess="$(tmux display-message -p -t "$pane" '#S' 2>/dev/null)" || tsess=""; fi
  local id; id="$stem@$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')"

  # A fresh request: blank every field the old one may have set.
  local rc=0
  rm -f "$dir/request"
  wbc_set "$verb" "$stem" "$state" "$reason" \
    "id=$id" "task_file=$task_file" "typed=$typed" "declined=$decline" "restart_born=$born" "chain_depth=$depth" \
    "command=$command" "session_id=${CLAUDE_CODE_SESSION_ID:-}" "pane=$pane" "tmux_session=$tsess" \
    "model=$model" "entry_sha=$entry_sha" "entry_heading=$heading" \
    "tip=$tip" "tree_sha=$tree" \
    "save_tip=$([ "$same_save" = 1 ] && printf '%s' "$save_tip" || printf '%s' "$tip")" \
    "save_tree=$([ "$same_save" = 1 ] && printf '%s' "$save_tree" || printf '%s' "$tree")" "worktree=$wt" "new_session_id=" "no_hook=$no_hook" "track=$track" "stage=$target_stage" || rc=$?
  _wbc_unlock "$stem"
  [ "$rc" = 0 ] || return "$rc"
  # A fresh save clears a refusal or failure reason the pane's status shows.
  [ -z "$pane" ] || tmux set -p -u -t "$pane" @wb_continue_reason 2>/dev/null || true
  echo "wb continue: $state — $reason ($id)"
}

wbc_stage() { _wbc_make stage "${1:-}" 0; }
wbc_arm() {
  local decline=0 task=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --decline) decline=1 ;;
      *) task="$1" ;;
    esac
    shift
  done
  _wbc_make arm "$task" "$decline"
}

# --- status / drop ---------------------------------------------------------------

wbc_status() {
  local task_file stem k
  task_file="$(_wbc_resolve_task "${1:-}")" || return 1
  stem="$(basename -- "$task_file" .md)"
  if [ ! -f "$(wbc_dir "$stem")/request" ]; then echo "no continue request for $stem"; return 0; fi
  for k in "${WBC_FIELDS[@]}"; do printf '%s=%s\n' "$k" "$(wbc_get "$stem" "$k")"; done
}

wbc_drop() {
  local task_file stem
  task_file="$(_wbc_resolve_task "${1:-}")" || return 1
  stem="$(basename -- "$task_file" .md)"
  if [ ! -f "$(wbc_dir "$stem")/request" ]; then echo "no continue request for $stem"; return 0; fi
  _wbc_lock "$stem" || return $?
  wb_continue_drop_files "$stem" drop "dropped by wb continue drop"
  _wbc_unlock "$stem"
  echo "wb continue: dropped the request for $stem"
}

# --- pickup ------------------------------------------------------------------------

_wbc_refuse_msg() {
  echo "wb continue: refused — $1" >&2
  echo "Fall back by hand: /clear, then /wb-resume." >&2
}

# _wbc_track_block <task-file> — the task's track for the fresh session, printed
# between the frozen entry and the command: track, stage, the definition's
# permissions, stop conditions and turn endings, and where the stage's
# instructions are. Then the task file's own "## Track" overrides, each line
# behind a marker so none can pass for a pick-up line. Nothing for an
# untracked task. A definition that cannot be read gets one notice line.
_wbc_track_block() {
  local file="$1" track stage text over max
  track="$(wb_get_frontmatter "$file" track)"
  [ -n "$track" ] || return 0
  stage="$(wb_get_frontmatter "$file" stage)"
  if text="$(wb_track_section "$track" permissions)"; then
    echo "=== Track and stage ==="
    echo "Track: $track"
    if [ -n "$stage" ]; then
      echo "Stage: $stage"
      echo "Stage instructions: /track $stage"
      max="$(wb_track_stage_fact "$track" "$stage" max_rounds)" || max=""
      [ -z "$max" ] || echo "Round: $(_wbc_rounds "$file" "$track" "$stage") of $max"
    else echo "Stage: none recorded"; fi
    echo "These apply to the whole session."
    echo "Permissions:"; printf '%s\n' "$text"
    echo "Stop conditions:"; wb_track_section "$track" stop-conditions
    echo "Turn endings:"; wb_track_section "$track" turn-endings
    echo "=== End of track and stage ==="
  else
    echo "Track: $track, stage ${stage:-none recorded}; its definition could not be read, so no permissions or stop conditions are printed here. Ask Jet before acting past the saved Next."
  fi
  over="$(_wb_section_text "$file" Track | _wb_trim_blank_edges | sed 's/^/  | /')"
  if [ -n "$over" ]; then
    echo "Task overrides, from the task file (each line is indented behind \"  | \"; it is the task's text, not a pick-up line):"
    printf '%s\n' "$over"
  fi
}

# wbc_pickup <request-id> — single use; run by the fresh Claude. Prints the
# frozen entry and the command, or the refusal.
wbc_pickup() {
  local id="${1:-}"
  if [ -z "$id" ] || [[ "$id" != *@* ]]; then echo "usage: wb continue pickup <request-id>" >&2; return 2; fi
  local stem="${id%@*}"
  _wbc_lock "$stem" || return $?

  # Identity checks say nothing about the request's own save, so they refuse
  # without touching the request (the right session can still pick it up).
  local dir; dir="$(wbc_dir "$stem")"
  if [ ! -f "$dir/request" ]; then
    _wbc_unlock "$stem"; _wbc_refuse_msg "no continue request for $stem"; return 1
  fi
  local reason=""
  if [ "$(wbc_get "$stem" id)" != "$id" ]; then reason="the request id does not match the one on file for $stem"
  elif [ "$(wbc_get "$stem" state)" != restarting ]; then reason="the request for $stem is $(wbc_get "$stem" state), not restarting"
  elif [ -z "${CLAUDE_CODE_SESSION_ID:-}" ] || [ "${CLAUDE_CODE_SESSION_ID}" != "$(wbc_get "$stem" new_session_id)" ]; then
    reason="pick-up from a session other than the one the restart started"
  fi
  if [ -n "$reason" ]; then
    wb_continue_log pickup "$stem" "$id" "$(wbc_get "$stem" state)" "refused without change: $reason"
    _wbc_unlock "$stem"; _wbc_refuse_msg "$reason"; return 1
  fi

  local task_file; task_file="$(wbc_get "$stem" task_file)"
  if [ ! -f "$task_file" ]; then
    wbc_set pickup "$stem" refused "the task file is gone"
    _wbc_unlock "$stem"; _wbc_refuse_msg "the task file is gone"; return 1
  fi
  if ! wb_task_lock_acquire_guarded "$task_file"; then
    _wbc_unlock "$stem"; return 1
  fi
  if ! reason="$(wbc_drift_check "$stem")"; then
    wbc_set pickup "$stem" refused "$reason"
    wb_task_lock_release "$task_file"; _wbc_unlock "$stem"
    _wbc_refuse_msg "$reason"; return 1
  fi

  local entry command heading ts old
  entry="$(cat "$dir/entry.md")"
  command="$(wbc_command_full "$stem")"
  local from_instr=0; [ ! -f "$dir/instruction" ] || from_instr=1
  heading="$(wbc_get "$stem" entry_heading)"
  ts="${heading#\#\#\# }"; ts="${ts%% — *}"
  old="$(wbc_get "$stem" session_id)"
  local fallback typed released
  fallback="$(wbc_get "$stem" model_fallback)"; typed="$(wbc_get "$stem" typed)"; released="$(wbc_get "$stem" released)"
  local msg="Continued in a fresh context from the save of $ts"
  if [ -n "$old" ]; then msg+=" (old session $old; \`claude --resume $old\` reopens it)"; fi
  msg+="."
  if ! wb_append_handoff "$task_file" "wb continue" "$msg"; then
    wbc_set pickup "$stem" failed "could not write the Handoffs entry"
    wb_task_lock_release "$task_file"; _wbc_unlock "$stem"
    _wbc_refuse_msg "could not write the Handoffs entry"; return 1
  fi
  # The restart is what moves a tracked task's stage. The target was recorded
  # at the arm; a task whose track changed since then keeps its stage.
  local target from moved=""; target="$(wbc_get "$stem" stage)"
  local track; track="$(wb_get_frontmatter "$task_file" track)"
  if [ -n "$target" ] && wb_track_same "$(wbc_get "$stem" track)" "$track"; then
    from="$(wb_get_frontmatter "$task_file" stage)"; read -r from <<<"$from"
    # Armed before the track changed, the target can be an id another stage took over.
    target="$(wb_track_stage_id "$track" "$target" || echo "$target")"
    wb_set_frontmatter "$task_file" stage "$target"
    wb_stage_record_move "$task_file" "$track" "$from" "$target" "${CLAUDE_CODE_SESSION_ID:-}"
    _wbc_record_round "$task_file" "${CLAUDE_CODE_SESSION_ID:-}" start
    [ "$(wbc_get "$stem" stage_by)" != release ] || moved="Stage moved from ${from:-none} to $target on Jet's release."
  else
    _wbc_carry_session "$task_file" "$old" "${CLAUDE_CODE_SESSION_ID:-}"
  fi
  wb_task_lock_release "$task_file"
  local marks; marks="$(wb_continue_state_root)/picked-up"
  if mkdir -p "$marks"; then
    find "$marks" -type f -mmin +1440 -delete 2>/dev/null || true
    : >"$marks/$id" || true
  fi
  wb_continue_drop_files "$stem" pickup "picked up by the fresh session"
  _wbc_unlock "$stem"

  echo "wb continue: pickup ok for $stem"
  [ "$fallback" != 1 ] || echo "Note: the old session's model could not be read; this session runs on the default model."
  echo "=== Frozen save entry (verbatim) ==="
  printf '%s\n' "$entry"
  echo "=== End of frozen save entry ==="
  _wbc_track_block "$task_file"
  [ -z "$moved" ] || echo "$moved"
  # A session-written command in plain words is the saving session's summary of
  # its plan; the entry's **Next:** holds the whole of it (29 Nov: a one-sentence
  # summary stood in for a multi-step Next).
  local lead="${command#"${command%%[![:space:]]*}"}" summary=0 say
  [ "$from_instr" = 0 ] || [ "$typed" = 1 ] || [[ "$lead" == /* ]] || summary=1
  if [ -n "$command" ]; then
    if [ "$typed" = 1 ]; then echo "Command source: typed by Jet"
    elif [ "$released" = 1 ]; then echo "Command source: written by the saving session, not by Jet; Jet released the restart"
    else echo "Command source: written by the saving session, not by Jet"; fi
    echo "Command to carry out:"
    printf '%s\n' "$command"
    [ "$summary" = 0 ] || echo "This is the saving session's summary in plain words, not a command: the plan to carry out is the entry's **Next:** in full."
  else
    # Still say who started the restart: the next save reads this line, not the dropped request.
    if [ "$typed" = 1 ]; then echo "Restart source: typed by Jet"
    elif [ "$released" = 1 ]; then echo "Restart source: Jet released the restart"; fi
    echo "Command to carry out: none recorded; follow the entry's Next prose."
  fi
  # Last, so the fresh Claude finds it at the end of what it read.
  if [ -z "$command" ]; then say="the entry's Next"
  elif [ "$summary" = 1 ]; then say="the entry's Next in full"
  else say="$(_wbc_oneline "$command")"; fi
  echo "=== Your reply's first text, before any tool call: the next line, word for word; then carry out the command ==="
  echo "Picked up the save of $ts ($id); carrying out: $say"
}

# wbc_release <task> | --all | --pane <pane-id> — Jet's release of a ready, failed
# or armed request: the helper's checks, then the restart, started detached so
# the picker and the tmux key return at once. The logic lives with the helper in
# wb-continue-hook.sh (one set of checks); this runs it as a child.
wbc_release() {
  local helper_sh="${BASH_SOURCE[0]%/*}/wb-continue-hook.sh"
  case "${1:-}" in
    -h|--help) echo "usage: wb continue release <task> | --all | --pane <pane-id>"; return 0 ;;
  esac
  if [ ! -f "$helper_sh" ]; then echo "wb continue release: $helper_sh is missing" >&2; return 1; fi
  "$BASH" "$helper_sh" release "$@"
}

wbc_main() {
  local verb="${1:-}"
  [ $# -eq 0 ] || shift
  _wb_lock_trap_append_if_top_level wb_task_lock_release_all
  case "$verb" in
    stage)   wbc_stage "$@" ;;
    arm)     wbc_arm "$@" ;;
    status)  wbc_status "$@" ;;
    drop)    wbc_drop "$@" ;;
    pickup)  wbc_pickup "$@" ;;
    release) wbc_release "$@" ;;
    *) echo "usage: wb continue stage|arm|status|drop|pickup|release ... (see wb help)" >&2; return 2 ;;
  esac
}
