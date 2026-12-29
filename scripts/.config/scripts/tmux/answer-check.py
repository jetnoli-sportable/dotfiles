#!/usr/bin/env python3
"""Answer check: which questions Jet was asked have no decision file.

  answer-check.py surface --decisions <dir> [--open "<title>"]... page <spec.json>
  answer-check.py surface --decisions <dir> [--open "<title>"]... buffer <file>

prints each missing question's title on its own line. Exit 3: some are missing.
Exit 0: none are. Any other exit: the check itself failed.

  answer-check.py stop

is the Stop hook, with the hook payload on stdin. It takes the last round of ❓
questions Jet replied to in chat and blocks the turn once when an answer is
neither recorded nor open, meaning asked again in the closing reply or on a
page or buffer still waiting for him. It always exits 0.

  answer-check.py holds

reads the same payload for wb-continue-hook.sh. Exit 3: this stop blocks, so a
restart has to wait. Any other exit: it can go on. It writes and prints nothing.

State is in ~/.local/state/answer-check (ANSWER_CHECK_STATE moves it):
  rounds     one line per outcome: <reply id> pass|blocked|left <stop hash>.
             The last line for a reply counts.
  log.jsonl  questions still missing after a block, and errors.
  seen/<id>  the sessions `stop` has run in. `holds` never holds any other.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import time

MISSING = 3
STATE = os.environ.get("ANSWER_CHECK_STATE") or os.path.expanduser("~/.local/state/answer-check")
LOG = os.path.join(STATE, "log.jsonl")
ROUNDS = os.path.join(STATE, "rounds")
SEEN = os.path.join(STATE, "seen")
TAIL = 8 << 20
TASK_TIMEOUT = 2


def log(event, **fields):
    try:
        os.makedirs(STATE, exist_ok=True)
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(json.dumps({"ts": int(time.time()), "event": event, **fields}) + "\n")
    except OSError:
        pass


def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


# --- titles and decisions ------------------------------------------------------------------

def title_key(title):
    """Letters and digits only, any case; a title with neither is compared as it is."""
    return "".join(c for c in title.casefold() if c.isalnum()) or title.strip()


def decision_titles(text):
    """A decision file's own title, and the questions its `Question:` lines name."""
    lines = text.splitlines()
    if lines and lines[0] == "---" and "---" in lines[1:]:
        lines = lines[lines.index("---", 1) + 1:]
    start = next((i for i, l in enumerate(lines) if l.startswith("# ")), None)
    if start is None:
        return []
    return [lines[start][2:]] + [l.strip()[len("Question:"):] for l in lines[start + 1:]
                                 if l.strip().startswith("Question:")]


def recorded_keys(decisions_dir):
    try:
        names = os.listdir(decisions_dir)
    except FileNotFoundError:
        return set()
    return {title_key(t) for n in names if n.endswith(".md")
            for t in decision_titles(read(os.path.join(decisions_dir, n)))}


# --- a page's questions --------------------------------------------------------------------

def page_questions(text, every=False):
    """The questions that need a decision; with <every>, a verdicts page's rows too."""
    spec = json.loads(text)
    if spec.get("layout") == "verdicts" and not every:
        return []
    settled = [d for d in spec.get("decided") or [] if d.get("round") is not None]
    return [i["title"] for i in (spec.get("items") or []) + settled]


# --- a buffer's questions (shapes: claude/.claude/skills/decide/references/buffer-shapes.md) ---

HEADING_RE = re.compile(r"(#{1,6})\s+(.*)")
FENCE_RE = re.compile(r"\s*(`{3,}(?=[^`]*$)|~{3,})")
NUMBERED = {"decisions": re.compile(r"##\s+[A-Z]?\d+\.\s+(.*\S)"),
            "interview": re.compile(r"##\s+I\d+\.\s+(.*\S)")}
NOT_QUESTIONS = {title_key("Anything else"), title_key("Decisions made")}
FINDING_RE = re.compile(r"###\s+Finding\s+\d+\s*[-–—]\s*(.*\S)")
NOTES_RE = re.compile(r"###\s+Questions\s*/\s*Notes\b")
TICK_RE = re.compile(r"\s*[-*+]\s+\[[xX]\]")


def plain_lines(text):
    """The lines outside fenced code, HTML comments and blockquotes."""
    fence, comment = "", False
    for line in text.splitlines():
        if fence:
            s = line.strip()
            if s.startswith(fence) and not s.strip(fence[0]):
                fence = ""
        elif comment:
            comment = "-->" not in line
        elif line.lstrip().startswith("<!--"):
            comment = "-->" not in line
        elif FENCE_RE.match(line):
            fence = FENCE_RE.match(line).group(1)
        elif not line.lstrip().startswith(">"):
            yield line


def reacted_findings(lines):
    """Triage findings Jet ticked or wrote a note on."""
    found, title, notes = [], None, False
    for line in lines:
        m = FINDING_RE.match(line)
        if m:
            title, notes = m.group(1), False
        elif re.match(r"##?\s", line):
            title = None
        elif NOTES_RE.match(line):
            notes = True
        elif title and (TICK_RE.match(line) or notes and line.replace("_(yours)_", "").strip()):
            found.append(title)
            title = None
    return found


def buffer_questions(text, every=False):
    """The questions that need a decision; with <every>, findings Jet left alone too."""
    lines = list(plain_lines(text))
    first = next((m.group(2) for m in map(HEADING_RE.match, lines) if m), "")
    shape = first.split(":")[0].strip().lower()
    if shape == "triage":
        if every:
            return [m.group(1) for m in map(FINDING_RE.match, lines) if m]
        return reacted_findings(lines)
    if shape not in NUMBERED:
        return []
    titles = [m.group(1) for m in map(NUMBERED[shape].match, lines) if m]
    return [t for t in titles if title_key(t) not in NOT_QUESTIONS]


# --- the questions in chat -----------------------------------------------------------------

ASKED_RE = re.compile(r"(?:[\s*_#+-]|\d+[.)])*❓[\s*]*\S")
BOLD_RE = re.compile(r"\*\*(.+?)\*\*")
# "Q3 - ", "Q3b: ", "Q3 (reworded)": a number needs a separator, a note or the end after it.
NUMBER_RE = re.compile(r"^Q\d+[a-z]?\s*(?:\([^)]*\)[-–—:.)*\s]*|[-–—:.)*]+|$)\s*")


def chat_title(line):
    """The first bold text that is more than a question number, else the whole line."""
    for text in BOLD_RE.findall(line) + [line[line.index("❓"):]]:
        title = NUMBER_RE.sub("", text.strip("❓* ")).replace("**", "")
        if title:
            return title
    return ""


def chat_questions(text):
    return [t for t in map(chat_title, filter(ASKED_RE.match, plain_lines(text))) if t]


def transcript_tail(path):
    with open(path, "rb") as f:
        start = max(0, f.seek(0, 2) - TAIL)
        f.seek(start)
        lines = f.read().split(b"\n")
    for line in lines[1:] if start else lines:
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        if isinstance(entry, dict) and not entry.get("isSidechain"):
            yield entry


def texts(content):
    if isinstance(content, str):
        return [content]
    return [b.get("text") or "" for b in content or [] if isinstance(b, dict) and b.get("type") == "text"]


def is_reply(entry):
    """Jet's own prompt, typed or queued mid-turn, and not a slash command."""
    if entry.get("type") == "user":
        source, content = entry, (entry.get("message") or {}).get("content")
    elif entry.get("type") == "attachment":
        source = entry.get("attachment") or {}
        content = source.get("prompt")
        if source.get("type") != "queued_command" or source.get("commandMode") != "prompt":
            return False
    else:
        return False
    if (source.get("origin") or {}).get("kind") != "human":
        return False
    return not "".join(texts(content)).lstrip().startswith(("<command-message", "<command-name"))


def last_round(path):
    """(reply id, titles) for the latest reply with questions before it, or None."""
    found, asked = None, []
    for entry in transcript_tail(path):
        if entry.get("type") == "assistant":
            for text in texts((entry.get("message") or {}).get("content")):
                asked += chat_questions(text)
        elif asked and is_reply(entry):
            found, asked = (entry["uuid"], asked), []
    return found


# --- what is open or recorded in the task --------------------------------------------------

def current_task():
    """The task file of the session the hook runs in, or None."""
    wb = os.path.join(os.path.dirname(os.path.realpath(__file__)), "wb.sh")
    run = subprocess.run(["bash", wb, "task-file"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL, text=True, timeout=TASK_TIMEOUT)
    return run.stdout.strip() if run.returncode == 0 else None


def surface_titles(stem, dossier):
    """Every item on the pages and buffers in the task's needs-you marker (format: wb-decide.sh)."""
    state = os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")
    try:
        lines = read(os.path.join(state, "wb/needs-you", stem)).splitlines()
    except FileNotFoundError:
        return []
    titles = []
    for line in lines:
        kind, _, rest = line.partition(" ")
        if kind == "page":
            file, questions = page_spec(dossier, rest.split(" ")[0]), page_questions
        else:
            file, questions = rest.rsplit(" ", 2)[0], buffer_questions
        if file and os.path.isfile(file):
            titles += questions(read(file), every=True)
    return titles


def page_spec(dossier, url):
    """The spec of the newest page folder linked to <url>, as _wb_decide_check finds it."""
    records = os.path.join(dossier, "decision-records")
    for name in sorted(os.listdir(records) if os.path.isdir(records) else [], reverse=True):
        link = os.path.join(records, name, "page-url")
        if os.path.isfile(link) and read(link).strip() == url:
            return os.path.join(records, name, "spec.json")
    return None


# --- a round's outcome ---------------------------------------------------------------------

def stop_hash(payload):
    stop = "%s %s" % (payload.get("last_assistant_message"), payload.get("stop_hook_active"))
    return hashlib.sha1(stop.encode("utf-8", "replace")).hexdigest()


def last_outcome(reply):
    """(outcome, stop hash) from the reply's last line, or (None, None)."""
    try:
        lines = [l.split() for l in read(ROUNDS).splitlines()]
    except FileNotFoundError:
        return None, None
    return next(((l[1], l[2]) for l in reversed(lines) if len(l) == 3 and l[0] == reply), (None, None))


def write_outcome(reply, outcome, payload):
    os.makedirs(STATE, exist_ok=True)
    with open(ROUNDS, "a", encoding="utf-8") as f:
        f.write("%s %s %s\n" % (reply, outcome, stop_hash(payload)))


def unsettled_round(payload):
    """(reply id, its last outcome and stop hash, missing titles), or None when there is nothing to check."""
    found = last_round(payload["transcript_path"])
    if not found:
        return None
    reply, asked = found
    last = last_outcome(reply)
    if last[0] in ("pass", "left"):
        return None
    task = current_task()
    if not task:
        return None
    stem = os.path.basename(task)[:-len(".md")]
    dossier = os.path.join(os.path.dirname(task), "dossiers", stem)
    settled = recorded_keys(os.path.join(dossier, "decisions"))
    settled |= {title_key(t) for t in chat_questions(payload.get("last_assistant_message") or "")
                + surface_titles(stem, dossier)}
    missing = {}
    for title in asked:
        if title_key(title) not in settled:
            missing.setdefault(title_key(title), title)
    return reply, last, list(missing.values())


# --- commands ------------------------------------------------------------------------------

BLOCK = """Answer check: Jet replied to these questions, but no decision records the answer:
  %s
Before you end the turn, for each one:
- If Jet settled it, record it with wb decision "<title>", the body on stdin. When the decision's title differs, \
add --answers "<question title>". A hand-written `Question: <question title>` line in a decision's body also counts.
- If he didn't, ask it again in your closing reply, as a ❓ line with the same title.
If you replace a decision you just wrote only to add that line, don't report it to Jet."""


def headless():
    return os.environ.get("CLAUDE_CODE_SESSION_ATTENDED") == "0" or \
        os.environ.get("CLAUDE_CODE_ENTRYPOINT", "").startswith("sdk")


def seen_mark(payload):
    """The file that marks this session as one `stop` has run in, or None without a session id."""
    session = re.sub(r"[^\w.-]", "", str(payload.get("session_id") or ""))
    return os.path.join(SEEN, session) if session else None


def cmd_stop():
    if headless():
        return
    payload = json.loads(sys.stdin.read())
    mark = seen_mark(payload)
    if mark:
        try:
            os.makedirs(SEEN, exist_ok=True)
            open(mark, "w").close()
        except OSError:
            pass
    found = unsettled_round(payload)
    if not found:
        return
    reply, (outcome, _), missing = found
    if not missing:
        write_outcome(reply, "pass", payload)
    elif outcome == "blocked":
        log("left", session=payload.get("session_id"), round=reply, missing=missing)
        write_outcome(reply, "left", payload)
    else:
        write_outcome(reply, "blocked", payload)
        print(json.dumps({"decision": "block", "reason": BLOCK % "\n  ".join(missing)}))


def cmd_holds():
    if headless():
        return 0
    payload = json.loads(sys.stdin.read())
    mark = seen_mark(payload)
    if not mark or not os.path.exists(mark):
        return 0
    found = unsettled_round(payload)
    if not found:
        return 0
    _, last, missing = found
    # `stop` runs in parallel: its line for this same stop may be there already.
    return MISSING if missing and last in ((None, None), ("blocked", stop_hash(payload))) else 0


def cmd_surface(args):
    questions = (page_questions if args.kind == "page" else buffer_questions)(read(args.file))
    settled = recorded_keys(args.decisions) | {title_key(t) for t in args.open}
    missing = [" ".join(q.split()) for q in questions if title_key(q) not in settled]
    for title in dict.fromkeys(missing):
        print(title)
    return MISSING if missing else 0


def main():
    parser = argparse.ArgumentParser(prog="answer-check.py")
    commands = parser.add_subparsers(dest="command", required=True)
    surface = commands.add_parser("surface")
    surface.add_argument("--decisions", required=True)
    surface.add_argument("--open", action="append", default=[])
    surface.add_argument("kind", choices=("page", "buffer"))
    surface.add_argument("file")
    commands.add_parser("stop")
    commands.add_parser("holds")
    args = parser.parse_args()
    if args.command == "stop":
        try:
            cmd_stop()
        except Exception as e:  # never break a turn
            log("error", cmd="stop", error=repr(e)[:300])
        return 0
    if args.command == "holds":
        try:
            return cmd_holds()
        except Exception:  # never hold a restart on an error
            return 0
    try:
        return cmd_surface(args)
    except Exception as e:
        print("answer-check: %r" % e, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
