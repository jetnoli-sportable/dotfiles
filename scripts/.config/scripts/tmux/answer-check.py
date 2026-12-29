#!/usr/bin/env python3
"""Answer check: which questions Jet was asked have no decision file.

  answer-check.py surface --decisions <dir> [--open "<title>"]... page <spec.json>
  answer-check.py surface --decisions <dir> [--open "<title>"]... buffer <file>

prints each missing question's title on its own line. Exit 3: some are missing.
Exit 0: none are. Any other exit: the check itself failed.
"""
import argparse
import json
import os
import re
import sys

MISSING = 3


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

def page_questions(text):
    spec = json.loads(text)
    if spec.get("layout") == "verdicts":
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


def buffer_questions(text):
    lines = list(plain_lines(text))
    first = next((m.group(2) for m in map(HEADING_RE.match, lines) if m), "")
    shape = first.split(":")[0].strip().lower()
    if shape == "triage":
        return reacted_findings(lines)
    if shape not in NUMBERED:
        return []
    titles = [m.group(1) for m in map(NUMBERED[shape].match, lines) if m]
    return [t for t in titles if title_key(t) not in NOT_QUESTIONS]


# --- commands ------------------------------------------------------------------------------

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
    args = parser.parse_args()
    try:
        return cmd_surface(args)
    except Exception as e:
        print("answer-check: %r" % e, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
