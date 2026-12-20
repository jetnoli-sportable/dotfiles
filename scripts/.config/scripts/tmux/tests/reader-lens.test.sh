#!/usr/bin/env bash
# Synthetic fixtures only: no real conversation text. READER_LENS_STATE and
# XDG_STATE_HOME point into a temp root, so the real log is never touched.
# shellcheck disable=SC2015 # ok/bad only echo and set a flag
set -uo pipefail

TMUX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LENS="${LENS:-$TMUX_DIR/reader-lens.py}"
REVIEW_HOOK="$TMUX_DIR/wb-review-hook.sh"
ROOT="$(mktemp -d -t reader-lens.XXXXXX)"
trap 'rm -rf "$ROOT"' EXIT

export READER_LENS_STATE="$ROOT/lens" HOME="$ROOT/home" XDG_STATE_HOME="$ROOT/state"
export LANG=C.UTF-8 LC_ALL=C.UTF-8
unset CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_SESSION_ATTENDED
mkdir -p "$HOME"
LOG="$READER_LENS_STATE/log.jsonl"

fail=0
ok() { echo "ok   - $1"; }
bad() {
  echo "FAIL - $1${2:+ ($2)}"
  fail=1
}
assert_eq() { [ "$2" = "$3" ] && ok "$1" || bad "$1" "expected [$2], got [$3]"; }
assert_has() { [[ "$3" == *"$2"* ]] && ok "$1" || bad "$1" "expected [$2] in [$3]"; }
assert_lacks() { [[ "$3" != *"$2"* ]] && ok "$1" || bad "$1" "did not expect [$2] in [$3]"; }

reset() { rm -rf "$READER_LENS_STATE"; }
loglines() { [ -f "$LOG" ] && wc -l <"$LOG" | tr -d ' ' || echo 0; }
lastlog() { tail -n 1 "$LOG" 2>/dev/null; }

filler() {
  local n=0 line="Plain words about the work that went well today and why."
  while [ "$n" -lt "$1" ]; do
    printf '%s\n' "$line"
    n=$((n + ${#line} + 1))
  done
}
stop() {
  jq -n --arg m "$1" --argjson a "${2:-false}" \
    '{hook_event_name:"Stop",session_id:"s1",stop_hook_active:$a,last_assistant_message:$m}' |
    "$LENS" stop
}
decision() { jq -r '.decision // empty' <<<"$1" 2>/dev/null; }
reason() { jq -r '.reason // empty' <<<"$1" 2>/dev/null; }

FIVE_ASK='**Needs you:**
1. Should the parser accept tabs?
2. Should the cache expire daily?
3. Should the log rotate weekly?
4. Should the page list every run?
5. Should the button stay blue?'
TWO_ASK='**Needs you:**
1. Should the parser accept tabs? I recommend yes.
2. Should the cache expire daily? I recommend no.'
LONG_LINE="$(printf 'Should we %.0s' $(seq 1 70))keep going?"
LONG="$(filler 2000)"

reset
out="$(stop "$LONG
$FIVE_ASK")"
assert_eq "D: five-item ask on a long reply blocks" block "$(decision "$out")"
assert_has "D: reason names five decisions" "holds 5 decisions" "$(reason "$out")"
assert_has "D: reason is the D or L text" "Print only a replacement closing block" "$(reason "$out")"
assert_eq "D: the blocked ask is in the log" yes "$(lastlog | jq -r 'if (.ask | contains("cache expire daily")) then "yes" else "no" end')"
assert_eq "D: the log names the check" '["DL"]' "$(lastlog | jq -c .blocks)"
out="$(stop "$LONG
$FIVE_ASK")"
assert_eq "D: the same ask is not blocked twice" "" "$out"

reset
out="$(stop "$LONG
**Needs you:** $LONG_LINE")"
assert_eq "L: one-line ask of 600+ characters blocks" block "$(decision "$out")"

reset
out="$(stop "$LONG
$TWO_ASK")"
assert_eq "two-item short ask: no block" "" "$out"
assert_eq "two-item short ask: one log line" 1 "$(loglines)"
assert_eq "two-item short ask: logged as checked" checked "$(lastlog | jq -r .event)"

reset
out="$(stop "$LONG
**Needs you:** merge when ready. Done so far:
- tests pass
- docs updated
- branch pushed")"
assert_eq "three list items, none a decision: no block" "" "$out"

reset
out="$(stop "$LONG
**Needs you:** pick for each, or say page:
1. Should the parser accept tabs? I recommend yes.
2. Should the cache expire daily? I recommend no.")"
assert_eq "two items under a lead-in that says pick or: no block" "" "$out"
assert_eq "the lead-in is not counted as a decision" 2 "$(lastlog | jq -r .decisions)"

reset
for env in CLAUDE_CODE_ENTRYPOINT=sdk-cli CLAUDE_CODE_SESSION_ATTENDED=0; do
  out="$(jq -n --arg m "$LONG
$FIVE_ASK" '{hook_event_name:"Stop",session_id:"s1",last_assistant_message:$m}' | env "$env" "$LENS" stop)"
  assert_eq "headless child ($env): no block" "" "$out"
done
assert_eq "headless child: nothing logged" 0 "$(loglines)"

reset
out="$(stop "$(filler 1500)
$FIVE_ASK")"
assert_eq "reply under 1,800 characters: no block" "" "$out"

reset
out="$(stop "$LONG
$FIVE_ASK

Then I carried on.
**Nothing needed.**")"
assert_eq "last line Nothing needed: no block" "" "$out"

reset
out="$(stop "$LONG
$FIVE_ASK" true)"
assert_eq "stop_hook_active: no output" "" "$out"
assert_eq "stop_hook_active: nothing logged" 0 "$(loglines)"

reset
mkdir -p "$READER_LENS_STATE" && : >"$READER_LENS_STATE/off"
out="$(stop "$LONG
$FIVE_ASK")"
assert_eq "off file: no output" "" "$out"
assert_eq "off file: one off log line" "1 off" "$(loglines) $(lastlog | jq -r .event)"

RUN="/tmp/compound-engineering-$(id -u)/ce-code-review/20261217-101500-0a1b2c3d"
REVIEW="Review done. Run folder: $RUN
$LONG"
reset
out="$(stop "$REVIEW
**Needs you:** Should I fix the parser now?")"
assert_eq "review without For you: blocks" block "$(decision "$out")"
assert_has "review without For you: review text" "Reader lens: review report" "$(reason "$out")"
assert_has "review without For you: names the problem" "no ## For you block" "$(reason "$out")"

reset
out="$(stop "$REVIEW
## For you
**Fix now.** The parser drops tabs, so indented lists lose their items.
**Needs you:** Should I fix the parser now?")"
assert_eq "review with a clean For you: no block" "" "$out"

reset
out="$(stop "$REVIEW
## For you
**Fix now.** P1 with high confidence: the parser drops tabs.
**Needs you:** Should I fix the parser now?")"
assert_eq "review For you with P1 and confidence: blocks" block "$(decision "$out")"
assert_has "names the severity code" "severity code P1" "$(reason "$out")"
assert_has "names confidence" "confidence" "$(reason "$out")"

reset
out="$(stop "$REVIEW
## For you
**Fix now.** Finding #3, owner Jet, class safe_auto: the parser drops tabs.
**Needs you:** Should I fix the parser now?")"
assert_has "names a finding number" "finding number #3" "$(reason "$out")"
assert_has "names owner" "owner" "$(reason "$out")"
assert_has "names the fix class" "fix class safe_auto" "$(reason "$out")"

reset
out="$(stop "$REVIEW")"
assert_eq "review with no closing ask: no block" "" "$out"
assert_eq "review with no closing ask: logged as a review" true "$(lastlog | jq -r .review)"

reset
out="$(stop "$REVIEW
$FIVE_ASK")"
assert_has "review and D in one block: review text" "Reader lens: review report" "$(reason "$out")"
assert_has "review and D in one block: D text" "holds 5 decisions" "$(reason "$out")"

reset
out="$(stop "$LONG
**Needs you:** Should Q3 wait until the socket fix lands?")"
assert_eq "code and V8 label alone: no block" "" "$out"
assert_eq "code logged" '["Q3"]' "$(lastlog | jq -c .codes)"
assert_eq "V8 label logged" '["the socket fix"]' "$(lastlog | jq -c .labels)"

reset
out="$(printf 'not json' | "$LENS" stop)"
assert_eq "malformed stdin: exit 0" "0" "$?"
assert_eq "malformed stdin: no output" "" "$out"

transcript() {
  {
    jq -cn '{type:"user",message:{role:"user",content:"start"}}'
    jq -cn --arg t "$2" '{type:"assistant",message:{role:"assistant",content:[{type:"text",text:$t}]}}'
    jq -cn '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"Bash",input:{}}]}}'
  } >"$1"
}
prompt() {
  jq -n --arg p "$1" --arg t "$2" '{hook_event_name:"UserPromptSubmit",session_id:"s1",prompt:$p,transcript_path:$t}' |
    "$LENS" prompt
}
note() { jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$1" 2>/dev/null; }

T_LONG="$ROOT/long.jsonl" T_LONG_HAS="$ROOT/long-has.jsonl" T_SHORT_HAS="$ROOT/short-has.jsonl" T_SHORT="$ROOT/short.jsonl"
transcript "$T_LONG" "$(filler 1200)"
transcript "$T_LONG_HAS" "$(filler 1200)
The socket fix is next."
transcript "$T_SHORT_HAS" "$(filler 300)
The socket fix is next."
transcript "$T_SHORT" "$(filler 400)"

reset
out="$(prompt "what is the socket fix?" "$T_LONG_HAS")"
assert_has "term after a long reply: term note" 'Jet did not follow "socket fix" in your last reply' "$(note "$out")"
assert_eq "term note: hook event" UserPromptSubmit "$(jq -r .hookSpecificOutput.hookEventName <<<"$out")"
assert_eq "term note: logged as a repair" "repair term" "$(lastlog | jq -r '.event + " " + .kind')"

out="$(prompt "what is the socket fix?" "$T_SHORT_HAS")"
assert_has "term in a short reply that holds it: term note" '"socket fix"' "$(note "$out")"

out="$(prompt "what is the socket fix?" "$T_SHORT")"
assert_eq "term absent from a short reply: no note" "" "$out"
out="$(prompt "what is the socket fix?" "$T_LONG")"
assert_eq "term absent from a long reply: no note" "" "$out"
out="$(prompt "what is left to do?" "$T_LONG")"
assert_eq "status question after a long reply: no note" "" "$out"
out="$(prompt "Another Claude session sent a message: reiterate the questions" "$T_LONG")"
assert_eq "message from another session: no note" "" "$out"
out="$(prompt "<task-notification> walk me through that concretely" "$T_LONG")"
assert_eq "task notification: no note" "" "$out"
reset
LONG_PROMPT="what is the socket fix? $(printf 'Then rebase and rerun the suites. %.0s' $(seq 1 13))"
out="$(prompt "$LONG_PROMPT" "$T_LONG_HAS")"
assert_eq "confused prompt over 400 characters: no note" "" "$out"
assert_eq "confused prompt over 400 characters: logged as skipped" repair-skipped-long "$(lastlog | jq -r .event)"
assert_has "stats count the skipped long prompts" "Repairs skipped, prompt over 400 characters: 1" "$("$LENS" stats)"
reset
out="$(prompt "$(printf 'Rebase and rerun the suites. %.0s' $(seq 1 15))" "$T_LONG_HAS")"
assert_eq "long prompt with no confused question: nothing logged" 0 "$(loglines)"
out="$(CLAUDE_CODE_ENTRYPOINT=sdk-cli prompt "reiterate the questions" "$T_LONG")"
assert_eq "headless child prompt: no note" "" "$out"

out="$(prompt "walk me through that concretely" "$T_LONG")"
assert_has "claim note" "**Concretely.**" "$(note "$out")"
out="$(prompt "reiterate the questions" "$T_LONG")"
assert_has "restate note" "Reprint only the open questions" "$(note "$out")"
out="$(prompt "put this on a page" "$T_LONG")"
assert_has "route note" "Move it where Jet says" "$(note "$out")"
out="$(prompt "add a test for the parser" "$T_LONG")"
assert_eq "plain work request: no note" "" "$out"

out="$(jq -n '{hook_event_name:"UserPromptSubmit",prompt:"what is the socket fix?"}' | "$LENS" prompt)"
assert_eq "missing transcript_path: exit 0" 0 "$?"
assert_eq "missing transcript_path: no output" "" "$out"

reset
prompt "what is the socket fix?" "$T_LONG_HAS" >/dev/null
stop "$(filler 700)
**Nothing needed.**" >/dev/null
assert_eq "the reply after a repair logs its length" "repair-reply yes" \
  "$(lastlog | jq -r '.event + " " + (if .chars > 600 then "yes" else "no" end)')"

fakelog() {
  local i ts blocks
  ts=$(($(date +%s) - ${3:-0} * 86400))
  mkdir -p "$READER_LENS_STATE"
  for ((i = 0; i < $1; i++)); do
    blocks='[]'
    [ "$i" -lt "$2" ] && blocks='["DL"]'
    printf '{"ts":%s,"event":"checked","blocks":%s}\n' "$ts" "$blocks" >>"$LOG"
  done
}
reset
fakelog 20 2
out="$("$LENS" stats)"
assert_has "stats: 2 in 20 is 10%" "D/L block: 2 of 20 long replies (10%)" "$out"
assert_lacks "stats: no kill line at 10%" "KILL" "$out"
reset
fakelog 20 4
assert_has "stats: 4 in 20 prints the kill line" "KILL: over 15%, drop to log-only" "$("$LENS" stats)"
reset
out="$("$LENS" stats)"
assert_eq "stats: missing log exits 0" 0 "$?"
assert_has "stats: missing log says no data" "no data" "$out"
reset
fakelog 10 0 10
fakelog 20 2
assert_has "stats --week leaves out older entries" "D/L block: 2 of 20 long replies" "$("$LENS" stats --week)"
assert_has "stats without --week counts them" "D/L block: 2 of 30 long replies" "$("$LENS" stats)"

mkdir -p "$ROOT/bin" "$XDG_STATE_HOME/wb/review/tk-a/queue/pending"
cat >"$ROOT/bin/tmux" <<SH
#!/usr/bin/env bash
# Fake tmux: the pane's @task is the test task; every other call succeeds silently.
[ "\$1" = display-message ] && printf '%s\n' "$ROOT/tasks/tk-a.md"
exit 0
SH
chmod +x "$ROOT/bin/tmux"
printf '{"id":"r-1","stem":"tk-a","record":"%s","created":"2026-12-17T10:00:00Z","comments":1}\n' \
  "$ROOT/tasks/dossiers/tk-a/reviews/r.md" >"$XDG_STATE_HOME/wb/review/tk-a/queue/pending/r-1.json"
reset
payload="$(jq -n --arg m "$LONG
$FIVE_ASK" '{hook_event_name:"Stop",session_id:"s1",stop_hook_active:false,last_assistant_message:$m}')"
assert_eq "pending review, five-item ask: the lens blocks" block "$(decision "$("$LENS" stop <<<"$payload")")"
for m in "$LONG" "$LONG
$FIVE_ASK"; do
  payload="$(jq -n --arg m "$m" '{hook_event_name:"Stop",session_id:"s1",stop_hook_active:false,last_assistant_message:$m}')"
  rev="$(PATH="$ROOT/bin:$PATH" TMUX_PANE=%1 bash "$REVIEW_HOOK" hook-stop <<<"$payload")"
  assert_eq "pending review: hook-stop exits 0 and prints nothing ($([[ "$m" == *Needs* ]] && echo ask || echo no ask))" "0:" "$?:$rev"
done

# closing_ask edge cases: the rule of wb-store's needsYouRe and replyEnd.
ask() {
  python3 -I -c 'import importlib.util as u, sys
s = u.spec_from_file_location("lens", sys.argv[1]); m = u.module_from_spec(s); s.loader.exec_module(m)
print(m.closing_ask(sys.stdin.read()))' "$LENS"
}
tail_lines() { seq 1 "$1" | sed 's/^/Line of plain words /'; }
assert_eq "closing_ask: bulleted Needs you" True "$(printf 'Done.\n- **Needs you:** merge PR 2\n' | ask)"
assert_eq "closing_ask: Needs you mid-line is not an ask" False "$(printf 'I wrote **Needs you:** in the page.\nDone.\n' | ask)"
assert_eq "closing_ask: 11 non-blank lines after it, inside the window" True \
  "$({
    echo '**Needs you:** pick one'
    tail_lines 11
  } | ask)"
assert_eq "closing_ask: blank lines don't count toward the window" True \
  "$({
    echo '**Needs you:** pick one'
    tail_lines 11 | sed 'G'
  } | ask)"
assert_eq "closing_ask: 12 non-blank lines after it, outside the window" False \
  "$({
    echo '**Needs you:** pick one'
    tail_lines 12
  } | ask)"
assert_eq "closing_ask: past the last 1,200 characters" False \
  "$({
    echo '**Needs you:** pick one'
    printf 'x%.0s' $(seq 1 1300)
    echo
  } | ask)"
assert_eq "closing_ask: last line Nothing needed wins" False \
  "$(printf '**Needs you:** pick one\n**Nothing needed.**\n' | ask)"

if [ "$fail" -eq 0 ]; then echo "ALL PASSED"; else echo "FAILED"; fi
exit "$fail"
