#!/usr/bin/env python3
"""Reader lens: counted checks that keep a reply's end readable for Jet.
"""
import hashlib
import json
import os
import re
import statistics
import sys
import time

STATE = os.environ.get("READER_LENS_STATE") or os.path.expanduser("~/.local/state/reader-lens")
LOG = os.path.join(STATE, "log.jsonl")
BLOCKED = os.path.join(STATE, "blocked")
OFF = os.path.join(STATE, "off")
PENDING = os.path.join(STATE, "pending-repair")

MIN_REPLY = 1800
MAX_DECISIONS = 3
MAX_ASK = 600
KILL_RATE = 0.15


def log(event, **fields):
    try:
        os.makedirs(STATE, exist_ok=True)
        with open(LOG, "a", encoding="utf-8") as f:
            f.write(json.dumps({"ts": int(time.time()), "event": event, **fields}) + "\n")
    except OSError:
        pass


# --- the closing ask: a "**Needs you:**" line among the last 12 non-blank lines and the
# last 1,200 characters, unless the last line is "**Nothing needed.**" (the rule of
# wb-store's needsYouRe and replyEnd, internal/store/asks.go) -------------------------------

NEEDS_RE = re.compile(r"^(- )?\*\*Needs you:\*\*[ \t\n\r\f\v]*(.*)$")


def closing_ask(text):
    if "**Needs you:**" not in text:
        return False
    lines = [l.rstrip(" \t") for l in text.split("\n") if l.strip()]
    if not lines:
        return False
    end = "\n".join(lines[-12:])[-1200:]
    kept = end.split("\n")
    if "**Nothing needed.**" in kept[-1]:
        return False
    return any(NEEDS_RE.match(l) for l in kept)



ASK_RE = re.compile(r"\*\*Needs you:?\*\*:?", re.I)
CODE_RE = re.compile(r"(?<![\w#/.-])([A-Z]{1,2}\d{1,3}[a-z]?)(?![\w-])")
CODE_STOP = {"V1", "V2", "V3", "V4", "E2", "S3", "H1", "H2", "H3", "P0", "P1", "P2", "IO", "UTF8", "MD5", "B2"}
ITEM_RE = re.compile(r"^\s*(?:\d+[.)]|[-*]|[a-z][.)])\s+", re.M)
SHORT_CODE = re.compile(r"\b(?:[A-Z]{1,2}\d{1,2}[a-z]?)\b")
NARROW = re.compile(r"\bthe\s+((?:[`\"']?[\w-]+[`\"']?\s+){1,3}(?:fix|check|sweep|record|figure|note|rule|gate|"
                    r"guard|seam|cleanup|warning|pass|trim|split|list|test))\b", re.I)
KNOWN = {"the picker's ready list", "the continue key", "the ready list"}


def split_ask(text):
    m = None
    for m in ASK_RE.finditer(text):
        pass
    return (text[:m.start()], text[m.end():]) if m else (text, "")


def strip_code(s):
    s = re.sub(r"```.*?```", " ", s, flags=re.S)
    return re.sub(r"`[^`]*`", " CODE ", s)


DECIDE_RE = re.compile(r"\b(or|pick|choose|which|whether|decide)\b", re.I)


def decisions(ask):
    parts = [p for p in ITEM_RE.split(ask)[1:] if p.strip()]
    if len(parts) <= 1:
        parts = [ask]
    return sum(1 for p in parts if "?" in p or DECIDE_RE.search(p))


def codes(ask):
    return sorted({c for c in CODE_RE.findall(strip_code(ask)) if c not in CODE_STOP})


def head(name):
    w = [x for x in re.findall(r"[\w-]+", name.lower()) if x != "the"]
    return " ".join(w[-2:]) if w else name.lower()


def coined_labels(ask, full):
    out = []
    for m in NARROW.finditer(ask):
        n = m.group(0)
        if n.lower() in KNOWN or '"' in n or SHORT_CODE.fullmatch(n):
            continue
        if len(re.findall(re.escape(head(n)), full.lower())) <= 2:
            out.append(n)
    return out



RUN_RE = re.compile(r"compound-engineering-%d/ce-code-review/\d{8}-\d{6}-[0-9a-f]{8}" % os.getuid())
FOR_YOU_RE = re.compile(r"^##\s+For you\s*$", re.M | re.I)
H2_RE = re.compile(r"^##\s", re.M)
REVIEW_JARGON = [
    ("severity code", re.compile(r"\bP[0-3]\b")),
    ("confidence", re.compile(r"\bconfidence\b", re.I)),
    ("owner", re.compile(r"\bowner\b", re.I)),
    ("fix class", re.compile(r"\b(?:manual|gated_auto|safe_auto)\b")),
    ("finding number", re.compile(r"(?<![\w/&])#\d+\b|\bfindings? \d+\b", re.I)),
]


def review_problems(text):
    heads = list(FOR_YOU_RE.finditer(text))
    if not heads or H2_RE.search(text, heads[-1].end()):
        return ["no ## For you block at the end"]
    block = text[heads[-1].end():]
    out = []
    for name, rx in REVIEW_JARGON:
        found = sorted({m.group(0) for m in rx.finditer(block)})
        if found:
            out.append(name if name in ("confidence", "owner") else "%s %s" % (name, ", ".join(found)))
    return out



def dl_text(n, chars):
    return (
        "Reader lens: this ask holds %d decisions (%d characters), more than Jet reads well in chat. "
        "Print only a replacement closing block: one numbered line per decision, each a plain question "
        "with your recommendation, no codes such as Q3, no names coined in this session. Then "
        "**Needs you:** \"take all my recommendations, or say page and I will put them on a /decide page "
        "with the full context of each.\" A good line reads: \"1. Give each hook-test run its own tmux "
        "socket, since two runs at once break each other? I recommend yes.\"" % (n, chars))


def review_text(problems):
    return (
        "Reader lens: review report. Jet reads only your closing block. End with `## For you`, at most "
        "1,200 characters: one line per finding, starting **Fix now.**, **Follow up.** or **Leave.**, "
        "saying what breaks and for whom, with one concrete detail (a file, a value, a case). No severity "
        "codes, confidence, owner, fix class or finding numbers. Then one **Needs you:** line. Print only "
        "that block. Problems: %s. A good line reads: \"**Fix now.** Two test runs at once share one tmux "
        "socket, so the second run kills the first.\"" % "; ".join(problems))


def first_block(check, ask):
    """True, and remembered, the first time <check> blocks this ask."""
    key = "%s %s" % (check, hashlib.sha1(ask.encode("utf-8")).hexdigest())
    try:
        with open(BLOCKED, encoding="utf-8") as f:
            if key in f.read().split("\n"):
                return False
    except OSError:
        pass
    os.makedirs(STATE, exist_ok=True)
    with open(BLOCKED, "a", encoding="utf-8") as f:
        f.write(key + "\n")
    return True


def cmd_stop(payload):
    if payload.get("stop_hook_active"):
        return
    if os.path.exists(OFF):
        log("off")
        return
    text = payload.get("last_assistant_message") or ""
    session = re.sub(r"[^\w.-]", "", str(payload.get("session_id") or ""))
    if session and os.path.exists(os.path.join(PENDING, session)):
        os.remove(os.path.join(PENDING, session))
        log("repair-reply", chars=len(text))
    if len(text) < MIN_REPLY:
        return
    review = bool(RUN_RE.search(text))
    if not closing_ask(text):
        log("checked", chars=len(text), has_ask=False, review=review, blocks=[])
        return
    body, ask = split_ask(text)
    ask = ask.strip()
    n, chars = decisions(ask), len(ask)
    reasons, blocks = [], []
    problems = review_problems(text) if review else []
    if problems and first_block("review", ask):
        blocks.append("review")
        reasons.append(review_text(problems))
    if (n >= MAX_DECISIONS or chars >= MAX_ASK) and first_block("DL", ask):
        blocks.append("DL")
        reasons.append(dl_text(n, chars))
    entry = dict(chars=len(text), has_ask=True, review=review, decisions=n, ask_chars=chars,
                 codes=codes(ask), labels=coined_labels(ask, text), blocks=blocks)
    if blocks:
        entry.update(ask=ask, problems=problems)
    log("checked", **entry)
    if reasons:
        print(json.dumps({"decision": "block", "reason": "\n\n".join(reasons)}))



CONFUSED = re.compile(r"(?i)\b(what (is|are|does|do you mean|am i)|what's the|whats the|explain|reiterate|remind me|"
                      r"confus|unclear|not sure what|too (long|much)|text heavy|in more detail|walk me through|"
                      r"pseudo ?code|psuedo|concretely|what do you mean|what does .* mean)")
TERM = re.compile(r"(?i)what (?:is|are|does) (?:the |a |an )?([a-z0-9`][\w\-` +']{2,40}?)"
                  r"(?: about| you are referring to| mean)?(?:\?|$| and | vs|,)")
KINDS = [
    ("route", re.compile(r"(?i)put (this|it|the \w+) on a|on a (/decide|decide|html) page|too much .*buffer|"
                         r"html (page|artifact)|too (long|much)|text heavy")),
    ("restate", re.compile(r"(?i)reiterate|restate|numbering|remind me (first|what the questions)|"
                           r"what('s| is) the question|what are the questions|which question")),
    ("claim", re.compile(r"(?i)->|in more detail|concretely|walk me through|pseudo ?code|psuedo|scenario|"
                         r"what do you mean by|what does .* mean|explain (this|that|what)")),
    ("term", TERM),
]
MIN_PREV = 1000
MAX_PROMPT = 400
AUTO_PROMPTS = ("Another Claude session sent a message:", "(message from another session)", "(background",
                "<task-notification", "<agent-message", "[SYSTEM", "Your claude.ai usage limit has reset.",
                "Jet sent a code review:", "Base directory")
JET_SENT_REVIEWS = re.compile(r"Jet sent \d+ code reviews:")

READ_RULE = (
    "Use this conversation when it holds the fact. Read only when it does not (the name came from a file, "
    "task, PR or tool result you can no longer see, or the example needs real values): at most three "
    "read-only calls, no edits, subagents or skills. If you still cannot confirm a fact, say so in one line.")
WORK_AFTER = "If Jet's message also asks for work, do that work after this answer, as usual."


def norm(s):
    return re.sub(r"\s+", " ", re.sub(r"[^a-z0-9]+", " ", s.lower())).strip()


def repair_note(kind, term, prompt):
    if kind == "term":
        return "\n".join([
            'Jet did not follow "%s" in your last reply. Answer that first, in this shape, under 150 words. %s'
            % (term, READ_RULE),
            "**%s** is what, in one plain sentence." % term,
            "**Where it came from.** The turn, file or finding that introduced it, in one line, with any "
            "identifier described.",
            "**Example.** One concrete case with real names or values, two to four lines, or pseudo code if "
            "it is a mechanism.",
            "**Needs you:** the original ask again, every name glossed where it stands, no codes.",
            WORK_AFTER])
    if kind == "claim":
        return "\n".join([
            'Jet did not follow your last reply ("%s"). Answer that first, in this shape, under 150 words. %s'
            % (prompt.strip()[:120], READ_RULE),
            "**The claim.** What you said, in plain words.",
            "**Concretely.** One scenario with real values, or 5 to 10 lines of pseudo code.",
            "**What it means for you.** What Jet should do or expect, in one line.",
            "**Needs you:** the original ask again, every name glossed where it stands, no codes.",
            WORK_AFTER])
    if kind == "restate":
        return ("Jet lost track of the questions in your last reply. Reprint only the open questions, numbered "
                "1, 2, 3, no Q codes, each standing alone: the question, why it is asked now, your "
                "recommendation. Under 200 words.")
    return ("Jet wants your last reply somewhere other than chat. Move it where Jet says; keep the "
            "recommendation and the ask in chat.")


def last_reply(path, tail=4 << 20):
    with open(path, "rb") as f:
        f.seek(0, 2)
        f.seek(max(0, f.tell() - tail))
        lines = f.read().decode("utf-8", "replace").split("\n")
    for line in reversed(lines):
        try:
            entry = json.loads(line)
        except ValueError:
            continue
        msg = entry.get("message") if isinstance(entry, dict) else None
        if entry.get("type") != "assistant" or not isinstance(msg, dict):
            continue
        content = msg.get("content")
        texts = [c.get("text", "") for c in content if isinstance(c, dict) and c.get("type") == "text"] \
            if isinstance(content, list) else []
        if any(t.strip() for t in texts):
            return "\n".join(texts)
    return None


def cmd_prompt(payload):
    prompt = (payload.get("prompt") or "").lstrip()
    if not prompt or prompt.startswith(AUTO_PROMPTS) or JET_SENT_REVIEWS.match(prompt):
        return
    if not (CONFUSED.search(prompt) or KINDS[0][1].search(prompt)):
        return
    if len(prompt) > MAX_PROMPT:
        log("repair-skipped-long", prompt_chars=len(prompt))
        return
    path = payload.get("transcript_path")
    if not path:
        return
    try:
        reply = last_reply(path)
    except OSError:
        return
    if not reply:
        return
    terms = [m.group(1).strip().strip("`") for m in TERM.finditer(prompt)]
    found = [t for t in terms if norm(t) and norm(t) in norm(reply)]
    kind = next((k for k, rx in KINDS if rx.search(prompt)), "other")
    if not found and (kind == "term" or len(reply) < MIN_PREV):
        return
    term = (found or terms or [""])[0]
    log("repair", kind=kind, term=term, reply_chars=len(reply))
    if kind == "other":
        return
    session = re.sub(r"[^\w.-]", "", str(payload.get("session_id") or ""))
    if session:
        os.makedirs(PENDING, exist_ok=True)
        open(os.path.join(PENDING, session), "w").close()
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "UserPromptSubmit",
                                             "additionalContext": repair_note(kind, term, prompt)}}))



def cmd_stats(args):
    since = time.time() - 7 * 86400 if "--week" in args else 0
    rows = []
    try:
        with open(LOG, encoding="utf-8") as f:
            for line in f:
                try:
                    r = json.loads(line)
                except ValueError:
                    continue
                if isinstance(r, dict) and r.get("ts", 0) >= since:
                    rows.append(r)
    except OSError:
        pass
    if not rows:
        print("reader-lens: no data%s" % (" in the last 7 days" if since else ""))
        return
    checked = [r for r in rows if r.get("event") == "checked"]
    n = len(checked)
    for check, name, kill in (("DL", "D/L block", True), ("review", "Review block", False)):
        fires = sum(1 for r in checked if check in (r.get("blocks") or []))
        rate = fires / n if n else 0
        line = "%s: %d of %d long replies (%.0f%%)" % (name, fires, n, 100 * rate)
        if kill and rate > KILL_RATE:
            line += "  KILL: over 15%, drop to log-only"
        print(line)
    repairs = [r for r in rows if r.get("event") == "repair"]
    kinds = {}
    for r in repairs:
        kinds[r.get("kind", "?")] = kinds.get(r.get("kind", "?"), 0) + 1
    print("Repairs: %d%s" % (len(repairs), " (%s)" % ", ".join("%s %d" % kv for kv in sorted(kinds.items()))
                                                        if kinds else ""))
    follow = [r["chars"] for r in rows if r.get("event") == "repair-reply" and isinstance(r.get("chars"), int)]
    if follow:
        print("Repair replies: median %d characters over %d" % (statistics.median(follow), len(follow)))
    skipped = sum(1 for r in rows if r.get("event") == "repair-skipped-long")
    if skipped:
        print("Repairs skipped, prompt over %d characters: %d" % (MAX_PROMPT, skipped))
    off_days = {time.strftime("%Y-%m-%d", time.localtime(r.get("ts", 0))) for r in rows if r.get("event") == "off"}
    print("Off file: used on %d day%s" % (len(off_days), "" if len(off_days) == 1 else "s"))


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "stats":
        cmd_stats(argv[2:])
        return
    if cmd not in ("stop", "prompt"):
        return
    if os.environ.get("CLAUDE_CODE_SESSION_ATTENDED") == "0" or \
            os.environ.get("CLAUDE_CODE_ENTRYPOINT", "").startswith("sdk"):
        return
    try:
        payload = json.loads(sys.stdin.read())
    except ValueError:
        return
    if not isinstance(payload, dict):
        return
    try:
        (cmd_stop if cmd == "stop" else cmd_prompt)(payload)
    except Exception as e:  # never break a turn
        log("error", cmd=cmd, error=repr(e)[:300])


if __name__ == "__main__":
    main(sys.argv)
    sys.exit(0)
