#!/usr/bin/env bash
# tmux safety: every tmux call goes through ONE shim on PATH that fixes the
# socket (-L t under this run's own TMUX_TMPDIR, -f /dev/null); the default
# socket is never touched.
set -uo pipefail

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECK="$SELF_DIR/answer-check.py"

FIX="$(mktemp -d -t answer-check-fixture.XXXXXX)"
# shellcheck disable=SC2317,SC2329  # runs from the EXIT trap
cleanup() {
  tmux kill-server >/dev/null 2>&1
  rm -rf "$FIX"
}

export HOME="$FIX/home" XDG_STATE_HOME="$FIX/state" CODE_DIR="$FIX/code" TASKS_DIR="$FIX/tasks"
export TMUX_TMPDIR="$FIX/tmuxdir" ANSWER_CHECK_STATE="$FIX/check"
mkdir -p "$HOME" "$XDG_STATE_HOME" "$CODE_DIR" "$TASKS_DIR" "$TMUX_TMPDIR" "$FIX/bin"
unset TMUX TMUX_PANE CLAUDE_CODE_SESSION_ATTENDED CLAUDE_CODE_ENTRYPOINT
REAL_TMUX="$(command -v tmux)"
cat > "$FIX/bin/tmux" <<'SHIM'
#!/bin/sh
exec "$REAL_TMUX" -L t -f /dev/null "$@"
SHIM
chmod +x "$FIX/bin/tmux"
export REAL_TMUX PATH="$FIX/bin:$PATH"
trap cleanup EXIT

DEC="$FIX/decisions"
PAGE_URL=https://example.test/artifact/surface
SPEC="$FIX/decision-records/2026-01-01-0000-page/spec.json"
mkdir -p "${SPEC%/*}"; echo "$PAGE_URL" > "${SPEC%/*}/page-url"
BUF="$FIX/buffer.md"

fail=0
assert_eq() { # <desc> <expected> <actual>
  if [ "$2" = "$3" ]; then echo "ok   - $1"
  else echo "FAIL - $1 (expected '$2', got '$3')"; fail=1; fi
}
reset() { rm -rf "$DEC"; mkdir -p "$DEC"; }
decision() { # <title> [<status> [<body>]]
  printf -- '---\nstatus: %s\nsupersedes: []\nsuperseded_by: []\nreview_at:\n---\n# %s\n\n%s\n' \
    "${2:-in-force}" "$1" "${3:-**Answer:** A.}" > "$DEC/$(find "$DEC" -type f | wc -l).md"
}
surface() { # <page|buffer> <url|file> [--open <title>]…
  local kind="$1" ref="$2"; shift 2
  "$CHECK" surface --decisions "$DEC" "$@" "$kind" "$ref" 2>/dev/null
  echo "exit $?"
}
one() { jq -n --arg t "$1" '{layout: "items", items: [{id: "a", title: $t}]}' > "$SPEC"; }

# --- matching a title to a decision ------------------------------------------------------
reset; one "Which store format?"
assert_eq "no decision: the title is printed, exit 3" "Which store format?
exit 3" "$(surface page "$PAGE_URL")"
decision "which STORE-format"
assert_eq "case, punctuation and spacing don't count" "exit 0" "$(surface page "$PAGE_URL")"
reset; decision "Which store" ; decision "Which store format, and where"
assert_eq "part of a title, or more than it, is not a match" "Which store format?
exit 3" "$(surface page "$PAGE_URL")"
reset; decision "Which store format?" superseded
assert_eq "a superseded decision counts" "exit 0" "$(surface page "$PAGE_URL")"
reset; decision "Storage" in-force $'**Answer:** B.\n\nQuestion: Something else\nQuestion: which store format'
assert_eq "a Question: line counts" "exit 0" "$(surface page "$PAGE_URL")"
reset; decision "Storage" in-force $'We discussed Question: which store format\n# Which store format?'
assert_eq "the title elsewhere in a body does not" "Which store format?
exit 3" "$(surface page "$PAGE_URL")"
reset; one "ÉCOLE: où?"; decision "école où"
assert_eq "accented letters match across case" "exit 0" "$(surface page "$PAGE_URL")"
reset; decision "ecole o"
assert_eq "and are not dropped" "ÉCOLE: où?
exit 3" "$(surface page "$PAGE_URL")"
reset; one "???"; decision "!!!"
assert_eq "a title with no letters or digits is compared as it is" "???
exit 3" "$(surface page "$PAGE_URL")"
decision "???"
assert_eq "and matches itself" "exit 0" "$(surface page "$PAGE_URL")"
rm -rf "$DEC"; one "Which store format?"
assert_eq "no decisions folder means no decisions" "Which store format?
exit 3" "$(surface page "$PAGE_URL")"

# --- --open ------------------------------------------------------------------------------
reset
jq -n '{layout: "items", items: [{id: "a", title: "First one"}, {id: "b", title: "Second one"}]}' > "$SPEC"
assert_eq "--open passes the title it names, matched the same way" "Second one
exit 3" "$(surface page "$PAGE_URL" --open "first ONE?")"
assert_eq "--open repeats" "exit 0" "$(surface page "$PAGE_URL" --open "First one" --open "Second one")"
assert_eq "an --open title that isn't on the surface changes nothing" "First one
Second one
exit 3" "$(surface page "$PAGE_URL" --open "Third one")"

# --- pages -------------------------------------------------------------------------------
jq -n '{layout: "items", rev: "2",
  decided: [{id: "a", title: "Round one, kept", decision: "A", round: 1},
            {id: "b", title: "Round one, lost", decision: "B", round: 1},
            {title: "Settled before the page", decision: "C"}],
  items: [{id: "c", title: "Round two"}]}' > "$SPEC"
reset; decision "Round one, kept"
assert_eq "a two-round page: its items, and decided entries that carry a round" "Round two
Round one, lost
exit 3" "$(surface page "$PAGE_URL")"
jq -n '{layout: "verdicts", verdicts: [], items: [{id: "a", title: "Row"}]}' > "$SPEC"
assert_eq "a verdicts page has nothing to check" "exit 0" "$(surface page "$PAGE_URL")"
echo '{not json' > "$SPEC"
assert_eq "a spec that isn't JSON is a failed check, not a missing title" "exit 1" "$(surface page "$PAGE_URL")"

# --- buffers -----------------------------------------------------------------------------
reset
cat > "$BUF" <<'MD'
# Decisions: storage
<!-- Tick one box per question.
## 8. In a comment
-->

## Decisions made

- Something settled earlier

## 1. Which format

- [x] A. Markdown

> ## 7. In a quote

```markdown
## 9. In a fence
~~~
## 10. Still in the fence
```

### Questions / Notes

_(yours)_

## T2. Where it lives

## Anything else
MD
assert_eq "Questions: the numbered headings, a letter before the number or not, and nothing quoted, commented or fenced" "Which format
Where it lives
exit 3" "$(surface buffer "$BUF")"
decision "Which format"
assert_eq "a recorded one is left out" "Where it lives
exit 3" "$(surface buffer "$BUF")"

reset
cat > "$BUF" <<'MD'
# Interview: storage

## Decisions made

## I1. Who reads it

Answer: me

## I2. How often

Answer:

## I3. Anything else

_(yours)_
MD
assert_eq "Interview: the I-numbered headings, never Anything else" "Who reads it
How often
exit 3" "$(surface buffer "$BUF")"

cat > "$BUF" <<'MD'
# Triage: the storage review

## store.go

### Finding 1 — Ticked

- [x] **A — fix it**
- [ ] **Skip**

### Questions / Notes

_(yours)_

### Finding 2 — Left alone

```markdown
- [x] an example
```

- [ ] **A — fix it**

### Questions / Notes

_(yours)_

### Finding 3 - Noted

- [ ] **A — fix it**

### Questions / Notes

_(yours)_ is this real?

## other.go

### Finding 4 – Noted without the placeholder

- [ ] **A — fix it**

### Questions / Notes

why now?

### Finding 5 — Last, left alone

- [ ] **A — fix it**

### Questions / Notes

_(yours)_

---

## Notes on the review

Some text that belongs to no finding.
MD
assert_eq "Triage: only findings with a tick or a note" "Ticked
Noted
Noted without the placeholder
exit 3" "$(surface buffer "$BUF")"

printf '# Run and paste: login\n\n## 1. Check the login\n\nOutput: ok\n' > "$BUF"
assert_eq "Run and paste has nothing to check" "exit 0" "$(surface buffer "$BUF")"
printf '# Picks\n\n## 1. Tidy the logs\n' > "$BUF"
assert_eq "nor does an unknown shape" "exit 0" "$(surface buffer "$BUF")"

# --- stop: the questions Jet answered in chat --------------------------------------------
TASK="$TASKS_DIR/proj--chat.md"
printf -- '---\nstatus: doing\nlayout: dossier\n---\n# chat\n\n## Handoffs\n\n## Decisions\n' > "$TASK"
tmux new-session -d -s proj--chat "sleep 600"
tmux set-option -t "=proj--chat:" @task "$TASK" >/dev/null
tmux new-session -d -s plain "sleep 600"
P="$(tmux list-panes -t "=proj--chat:" -F '#{pane_id}')"
PLAIN="$(tmux list-panes -t "=plain:" -F '#{pane_id}')"
SOCK="$(tmux display-message -p -t "$P" '#{socket_path},#{pid},0')"

DEC="$TASKS_DIR/dossiers/proj--chat/decisions"
T="$FIX/transcript.jsonl"
ROUNDS="$ANSWER_CHECK_STATE/rounds"
LOG="$ANSWER_CHECK_STATE/log.jsonl"
MARKER="$XDG_STATE_HOME/wb/needs-you/proj--chat"
mkdir -p "${MARKER%/*}"

fresh() { reset; rm -rf "$ANSWER_CHECK_STATE" "$MARKER"; : > "$T"; }
entry() { jq -nc "$@" >> "$T"; }
# shellcheck disable=SC2016  # jq's variables, not the shell's
say() { entry --arg t "$1" '{type: "assistant", uuid: "a", message: {content: [{type: "text", text: $t}]}}'; }
# shellcheck disable=SC2016
typed() { # <uuid> <text>
  entry --arg u "$1" --arg t "$2" \
    '{type: "user", uuid: $u, origin: {kind: "human"}, promptSource: "typed", message: {content: $t}}'
}
# shellcheck disable=SC2016
queued() { # <uuid> <origin kind> <text>
  entry --arg u "$1" --arg k "$2" --arg t "$3" '{type: "attachment", uuid: $u,
    attachment: {type: "queued_command", commandMode: "prompt", prompt: $t, origin: {kind: $k}}}'
}
payload() { # <closing reply> [<stop_hook_active>]
  jq -nc --arg p "$T" --arg m "$1" --argjson a "${2:-false}" \
    '{session_id: "s1", transcript_path: $p, last_assistant_message: $m, stop_hook_active: $a}'
}
hook() { TMUX="$SOCK" TMUX_PANE="${PANE:-$P}" "$CHECK" "${1:-stop}" 2>&1; }
reason() { jq -r 'select(.decision == "block") | .reason'; }
stop() { # <closing reply> [<stop_hook_active>]
  local out code
  out="$(payload "$@" | hook)"; code=$?
  if [ -n "$out" ]; then reason <<<"$out" | sed -n 's/^  //p'; fi
  echo "exit $code"
}
outcomes() { awk '{print $1, $2}' "$ROUNDS" 2>/dev/null; }
events() { jq -r '[.event, .round, (.missing // [] | join("+"))] | join(" ")' "$LOG" 2>/dev/null; }
THREE=$'Some context.\n\n❓ **Q1** - **Which format**: Markdown or JSON?\n\n❓ **Q2** - **Where it lives**: here?\n\n❓ **Q3** - **Who reads it**: you?'

fresh; say "$THREE"; typed r1 "1 yes, 2 here, 3 me"
decision "Which format"; decision "Where it lives"
out="$(payload "Done." | hook)"
assert_eq "one answer of three not recorded: blocked, naming only that one" "  Who reads it" "$(reason <<<"$out" | grep '^  ')"
for want in 'wb decision' '--answers' '❓' 'same title' 'Question: <' 'to Jet'; do
  assert_eq "the message says: $want" yes "$(reason <<<"$out" | grep -qF -- "$want" && echo yes || echo no)"
done
assert_eq "the outcome is one line: reply, outcome, hash" yes \
  "$(grep -qE '^r1 blocked [0-9a-f]{40}$' "$ROUNDS" && echo yes || echo no)"
assert_eq "nothing is logged yet" "" "$(events)"
assert_eq "still missing at the next stop: the turn ends" "exit 0" "$(stop "Done." true)"
assert_eq "and it is logged" "left r1 Who reads it" "$(events)"
assert_eq "a further stop says nothing" "exit 0" "$(stop "Done.")"
assert_eq "and logs nothing" "left r1 Who reads it" "$(events)"
assert_eq "the last line for the reply is left" $'r1 blocked\nr1 left' "$(outcomes)"
assert_eq "the check wrote no decision" 2 "$(find "$DEC" -type f | wc -l)"

fresh; say "$THREE"; typed r1 "yes to all"
stop "Done." >/dev/null
decision "Which format"; decision "Where it lives"; decision "Storage" in-force $'**Answer:** me.\n\nQuestion: who reads it?'
assert_eq "recorded after the block, one by a Question: line: the turn ends" "exit 0" "$(stop "Recorded." true)"
assert_eq "the round passes, with nothing logged" $'r1 blocked\nr1 pass ' "$(outcomes) $(events)"

# --- stop: asked again ---------------------------------------------------------------------
fresh; say "$THREE"; typed r1 "1 yes, 2 here, 3 what do you mean?"
decision "Which format"; decision "Where it lives"
AGAIN=$'I mean the reader.\n\n❓ **Q1 - Who reads it?** You or the agent?'
assert_eq "asked again in the closing reply: open, so it passes" "exit 0" "$(stop "$AGAIN")"
assert_eq "as a pass" "r1 pass" "$(outcomes)"
say "$AGAIN"
assert_eq "a later turn without it isn't blocked for the old round" "exit 0" "$(stop "Something else.")"
typed r2 "me"
assert_eq "the question asked again, answered and not recorded: a new round" $'Who reads it?\nexit 0' "$(stop "Done.")"
assert_eq "with its own outcome" $'r1 pass\nr2 blocked' "$(outcomes)"
fresh; say "$THREE"; typed r1 "ok"
decision "Which format"; decision "Where it lives"
assert_eq "naming it in the closing reply without the ❓ isn't asking" $'Who reads it\nexit 0' "$(stop "Still open: **Who reads it**")"

# --- stop: on an open page or buffer -------------------------------------------------------
fresh; say "❓ **Q1** - **Which format**: Markdown?"; typed r1 "put it on a page"
PAGE="$TASKS_DIR/dossiers/proj--chat/decision-records/2026-01-01-0000-page"; mkdir -p "$PAGE"
URL=https://example.test/artifact/chat
echo "$URL" > "$PAGE/page-url"
echo '{"layout": "items", "items": [{"id": "a", "title": "Which format?"}]}' > "$PAGE/spec.json"
echo "page $URL r1" > "$MARKER"
assert_eq "an item on an open page passes" "exit 0" "$(stop "On the page.")"
rm "$MARKER"; typed r2 "carry on"
assert_eq "and that round stays passed once the page is cleared" "exit 0" "$(stop "Done.")"
say "❓ **Q1** - **Which format**: Markdown?"; typed r3 "yes"
assert_eq "with the page cleared, the same title is a miss" $'Which format\nexit 0' "$(stop "Done.")"
open_stop() { rm -rf "$ANSWER_CHECK_STATE"; stop "It is on there."; }
echo "page $URL r1" > "$MARKER"
echo '{"layout": "verdicts", "verdicts": [], "items": [{"id": "a", "title": "Which format"}]}' > "$PAGE/spec.json"
assert_eq "a row of an open verdicts page passes too" "exit 0" "$(open_stop)"
echo '{"layout": "items", "decided": [{"id": "a", "title": "Which format", "round": 1}], "items": []}' > "$PAGE/spec.json"
assert_eq "so does an entry an open page settled in an earlier round" "exit 0" "$(open_stop)"
rm "$PAGE/spec.json"
assert_eq "an open page with no spec to read opens nothing" $'Which format\nexit 0' "$(open_stop)"
BUF="$FIX/an open buffer.md"
echo "buffer $BUF %9 0" > "$MARKER"
printf '# Decisions: storage\n\n## 1. Which format\n\n- [ ] A\n' > "$BUF"
assert_eq "a heading in an open buffer passes" "exit 0" "$(open_stop)"
printf '# Triage: storage\n\n### Finding 1 — Which format\n\n- [ ] A\n' > "$BUF"
assert_eq "so does a finding in an open triage buffer, ticked or not" "exit 0" "$(open_stop)"
rm "$BUF"
assert_eq "a deleted buffer opens nothing" $'Which format\nexit 0' "$(open_stop)"

# --- stop: which prompts are replies -------------------------------------------------------
others() {
  typed c1 $'<command-message>grilling</command-message>\n<command-name>/grilling</command-name>'
  typed c2 '<command-name>/compact</command-name>'
  entry '{type: "user", uuid: "p1", isMeta: true, origin: {kind: "peer"}, message: {content: "hello from a session"}}'
  entry '{type: "user", uuid: "n1", origin: {kind: "task-notification"}, message: {content: "<task-notification>done"}}'
  entry '{type: "user", uuid: "t1", message: {content: [{type: "tool_result", content: "ok"}]}}'
  entry '{type: "user", uuid: "h1", isMeta: true, message: {content: "Stop hook feedback: no"}}'
  queued q1 peer "hello mid-turn"
  queued q2 task-notification "done mid-turn"
  entry '{type: "attachment", uuid: "b1", attachment: {type: "queued_command", commandMode: "bash", prompt: "ls", origin: {kind: "human"}}}'
  entry '{type: "user", uuid: "s1", isSidechain: true, origin: {kind: "human"}, message: {content: "to a subagent"}}'
}
fresh; say "❓ **Q1** - **Which format**: Markdown?"; others
assert_eq "commands, peers, notices, tool results and hook feedback check nothing" "exit 0 " "$(stop "Done.") $(outcomes)"
say "Noted."; typed r1 $'<pasted_content id="1">yes</pasted_content>'
assert_eq "a typed reply after them is checked against the questions before them" $'Which format\nexit 0' "$(stop "Done.")"
assert_eq "keyed on Jet's reply" "r1 blocked" "$(outcomes)"
fresh; say "❓ **Q1** - **Which format**: Markdown?"; queued q3 human "yes"
assert_eq "a reply queued mid-turn counts" $'Which format\nexit 0 q3 blocked' "$(stop "Done.") $(outcomes)"
fresh; say "❓ **Q1** - **Which format**: Markdown?"
entry '{type: "user", uuid: "r1", origin: {kind: "human"}, message: {content: [{type: "image"}, {type: "text", text: "this one"}]}}'
assert_eq "so does one sent as a list of blocks" $'Which format\nexit 0' "$(stop "Done.")"
fresh; say "❓ **Q1** - **Old one**: a?"; typed r1 "yes"; say "❓ **Q1** - **New one**: b?"; typed r2 "yes"; say "Ok."; typed r3 "thanks"
assert_eq "the latest reply with questions before it is the round" $'New one\nexit 0 r2 blocked' "$(stop "Done.") $(outcomes)"
fresh; say "❓ **Q1** - **First part**: a?"; say "❓ **Q2** - **Second part**: b?"; typed r1 "yes"
entry '{type: "assistant", isSidechain: true, message: {content: [{type: "text", text: "❓ **Q3** - **From a subagent**"}]}}'
typed r2 "and?"
assert_eq "questions add up over entries, a subagent's are skipped" $'First part\nSecond part\nexit 0' "$(stop "Done.")"
fresh; say "Nothing to ask."; typed r1 "ok"; say "❓ **Q1** - **Not answered yet**: a?"
assert_eq "questions nobody has replied to are not a round" "exit 0 " "$(stop "❓ **Q1** - **Not answered yet**: a?") $(outcomes)"

# --- stop: a question's title --------------------------------------------------------------
fresh
say '❓ **Q1** - **Two bolds**: a?
❓ **Q2 - One bold**: b?
❓ **Q3: With a colon.** c?
❓ **Q4b – A dash and a letter?** d?
❓ **Q5 (reworded)** - **After a note**: e?
❓ No bold at all?
❓ Q7 - No bold, numbered
❓ **Q8** Only the number bold?
- ❓ **Q9** - **In a list**
**❓ Q10 - All bold**
❓ **Q4 revenue** is a title
❓ **Two bolds** again
**Bold** then ❓ later

```
❓ **Q11** - **In a fence**
```
~~~
❓ **Q12** - **In a tilde fence**
~~~
> ❓ **Q13** - **In a quote**'
typed r1 "yes to all"
assert_eq "titles, once each" 'Two bolds
One bold
With a colon.
A dash and a letter?
After a note
No bold at all?
No bold, numbered
Only the number bold?
In a list
All bold
Q4 revenue
exit 0' "$(stop "Done.")"

# --- stop: when it stays silent ------------------------------------------------------------
lost() { fresh; say "❓ **Q1** - **Which format**: Markdown?"; typed r1 "yes"; }
lost
assert_eq "stop_hook_active set by another hook does not hide a miss" $'Which format\nexit 0' "$(stop "Done." true)"
lost
assert_eq "outside a task" "exit 0 " "$(PANE="$PLAIN" stop "Done.") $(outcomes)"
assert_eq "in a headless run" "exit 0 " "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli stop "Done.") $(outcomes)"
assert_eq "in an unattended session" "exit 0 " "$(CLAUDE_CODE_SESSION_ATTENDED=0 stop "Done.") $(outcomes)"
assert_eq "with a broken payload" "0" "$(out="$(echo '{not json' | hook)"; echo "$out$?")"
assert_eq "with a payload that isn't an object" "0" "$(out="$(echo '[]' | hook)"; echo "$out$?")"
lost; rm "$T"
assert_eq "with no transcript" "exit 0" "$(stop "Done.")"
assert_eq "but the error is logged" "error" "$(jq -r .event "$LOG")"
lost; echo '{cut off' >> "$T"
assert_eq "a half-written last line is skipped" $'Which format\nexit 0' "$(stop "Done.")"
lost; : > "$FIX/a-file"
assert_eq "with a state directory it can't write" "exit 0" "$(ANSWER_CHECK_STATE="$FIX/a-file/state" stop "Done.")"
lost; mkdir -p "$ANSWER_CHECK_STATE"; : > "$ROUNDS"; chmod 400 "$ROUNDS"
assert_eq "with an outcome it can't write down" "exit 0" "$(stop "Done.")"

# --- holds: does this stop block? -----------------------------------------------------------
holds() { # <closing reply> [<stop_hook_active>]
  local out code
  out="$(payload "$@" | hook holds)"; code=$?
  echo "${out}exit $code"
}
state_files() { find "$ANSWER_CHECK_STATE" -type f -exec cksum {} + 2>/dev/null | sort; }
mark() { mkdir -p "$ANSWER_CHECK_STATE/seen"; : > "$ANSWER_CHECK_STATE/seen/s1"; }

fresh; say "Nothing to ask."; typed r1 "ok"
stop "Done." >/dev/null
assert_eq "a stop with nothing to check still marks the session" yes "$([ -e "$ANSWER_CHECK_STATE/seen/s1" ] && echo yes || echo no)"
assert_eq "and holds nothing" "exit 0" "$(holds "Done.")"
lost; CLAUDE_CODE_ENTRYPOINT=sdk-cli stop "Done." >/dev/null
assert_eq "a headless stop leaves no mark" no "$([ -e "$ANSWER_CHECK_STATE/seen" ] && echo yes || echo no)"
lost; jq -c '.session_id = "../../s 1"' <<<"$(payload "Done.")" | hook >/dev/null
assert_eq "a session id with slashes stays inside the mark folder" "....s1" "$(ls -A "$ANSWER_CHECK_STATE/seen")"
lost; mkdir -p "$ANSWER_CHECK_STATE"; : > "$ANSWER_CHECK_STATE/seen"
assert_eq "a mark it can't write doesn't stop the check" $'Which format\nexit 0' "$(stop "Done.")"

lost
assert_eq "no mark for the session: no hold" "exit 0" "$(holds "Done.")"
assert_eq "and holds makes no state" "" "$(state_files)"
mark; before="$(state_files)"
assert_eq "a miss, before stop has run: holds" "exit 3" "$(holds "Done.")"
assert_eq "with no state written" "$before" "$(state_files)"
stop "Done." >/dev/null; before="$(state_files)"
assert_eq "the same stop, after stop has run: holds" "exit 3" "$(holds "Done.")"
assert_eq "still with no state written" "$before" "$(state_files)"
assert_eq "the next stop, before stop has run: no hold" "exit 0" "$(holds "Done." true)"
stop "Done." true >/dev/null
assert_eq "and after it, with the miss only logged" "exit 0 left" "$(holds "Done." true) $(jq -r .event "$LOG")"
lost; mark; stop "Done." >/dev/null; decision "Which format"
assert_eq "recorded after the block, before stop has run: no hold" "exit 0" "$(holds "Recorded." true)"
stop "Recorded." true >/dev/null
assert_eq "and after it" "exit 0" "$(holds "Recorded." true)"

lost; mark
assert_eq "headless: no hold" "exit 0" "$(CLAUDE_CODE_ENTRYPOINT=sdk-cli holds "Done.")"
assert_eq "unattended: no hold" "exit 0" "$(CLAUDE_CODE_SESSION_ATTENDED=0 holds "Done.")"
assert_eq "outside a task: no hold" "exit 0" "$(PANE="$PLAIN" holds "Done.")"
assert_eq "no session id: no hold" "0" "$(out="$(payload "Done." | jq -c 'del(.session_id)' | hook holds)"; echo "$out$?")"
assert_eq "a broken payload: no hold" "0" "$(out="$(echo '{not json' | hook holds)"; echo "$out$?")"
rm "$T"; before="$(state_files)"
assert_eq "no transcript: no hold" "exit 0" "$(holds "Done.")"
assert_eq "and the error is not logged" "$before" "$(state_files)"

# --- stop: a large transcript --------------------------------------------------------------
filler() { # <MB>
  python3 -c 'import json, sys
line = json.dumps({"type": "user", "message": {"content": [{"type": "tool_result", "content": "x" * 100000}]}})
for _ in range(int(sys.argv[1]) * 10): print(line)' "$1" >> "$T"
}
fresh; filler 28; say "❓ **Q1** - **Which format**: Markdown?"; typed r1 "yes"; filler 2
assert_eq "the transcript is 30 MB" yes "$([ "$(wc -c < "$T")" -ge 30000000 ] && echo yes || echo no)"
t0="${EPOCHREALTIME/./}"
got="$(stop "Done.")"
ms=$(( (${EPOCHREALTIME/./} - t0) / 1000 ))
assert_eq "a round near the end of 30 MB is found" $'Which format\nexit 0' "$got"
assert_eq "in under 2 seconds (${ms} ms)" yes "$([ "$ms" -lt 2000 ] && echo yes || echo no)"
lost; filler 9
assert_eq "one further back than 8 MB is not read" "exit 0 " "$(stop "Done.") $(outcomes)"

if [ "$fail" = 0 ]; then echo "ALL PASS"; else echo "FAILURES"; fi
exit "$fail"
