#!/usr/bin/env python3
"""retro.py - a track run's numbers and friction notes, for the retro at Lane's merge stop.

Usage: retro.py <task-file>

Prints Markdown: for each stage, the time spent in it and the restarts into it;
the restart total; Jet's overrides (stage moves made from his shell, the ones
with a blank session in summary/stages.log); findings by outcome; and the
friction notes grouped by the stage they were written in. Reads the dossier's
summary/stages.log and friction/, the task file's ## Findings, and the wb
restart log ($XDG_STATE_HOME/wb/continue.log, lines for this task's stem).
The record parsers are execution-summary.py's, so both read records alike.
WB_RETRO_NOW (an ISO time) stands in for now, for the stage still open.

Python 3, standard library only. Records it could not read go to stderr.
"""
import datetime
import importlib.util
import os
import re
import sys


def load_summary():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "execution-summary.py")
    spec = importlib.util.spec_from_file_location("execution_summary", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


ES = load_summary()
RESTART_RE = re.compile(r"\bevent=restarted stem=(\S+) .*?\bstage=(\S*)\s*$")


def when(t):
    return datetime.datetime.strptime(t, "%Y-%m-%dT%H:%M:%S%z")


def span(seconds):
    m = int(seconds // 60)
    return "%dh %dm" % divmod(m, 60) if m >= 60 else "%dm" % m


def restarts(stem):
    """{stage: restarts into it} from the restart log's restarted lines for <stem>."""
    out = {}
    text = ES.read_text(os.path.join(ES.state_dir(), "wb", "continue.log")) or ""
    for line in text.splitlines():
        m = RESTART_RE.search(line)
        if m and m.group(1) == stem:
            out[m.group(2) or "?"] = out.get(m.group(2) or "?", 0) + 1
    return out


def friction(dossier, unread):
    """(stage, kind, title) per friction/ note, by file name."""
    out, d = [], os.path.join(dossier, "friction")
    try:
        names = sorted(n for n in os.listdir(d) if n.endswith(".md"))
    except OSError:
        return out
    for n in names:
        fm, body = ES.front_matter(ES.read_text(os.path.join(d, n)) or "")
        title = next((x[2:].strip() for x in body if x.startswith("# ")), "")
        if not fm.get("stage") or not title:
            unread.append(("Friction", "friction/%s: needs a stage: line and a # title" % n))
            continue
        out.append((fm["stage"], fm.get("kind", ""), title))
    return out


def retro(task_path, now):
    unread = []
    stem = os.path.basename(task_path)[:-3] if task_path.endswith(".md") else os.path.basename(task_path)
    dossier = os.path.join(os.path.dirname(os.path.abspath(task_path)), "dossiers", stem)
    secs = ES.sections(ES.read_text(task_path) or "")
    moves = ES.parse_stage_log(dossier, unread) or []
    back = restarts(stem)

    spent, order = {}, []
    for i, (t, _, _, to, _) in enumerate(moves):
        end = when(moves[i + 1][0]) if i + 1 < len(moves) else now
        if to not in spent:
            order.append(to)
            spent[to] = 0
        spent[to] += max(0, (end - when(t)).total_seconds())
    open_stage = moves[-1][3] if moves else None

    out = ["# Retro: %s" % stem, "", "## Stages", ""]
    if not order:
        out.append("No stage moves in summary/stages.log.")
    for s in order:
        line = "- %s: %s%s" % (s, span(spent[s]), " (so far)" if s == open_stage else "")
        if back.get(s):
            line += ", %d restart%s" % (back[s], "" if back[s] == 1 else "s")
        out.append(line)
    out += ["", "Restarts: %d" % sum(back.values()), ""]

    overrides = [m for m in moves if not m[4] and m[2]]
    out += ["Jet's overrides: %d" % len(overrides)]
    out += ["- %s %s: %s -> %s" % (m[0][:10], m[0][11:16], m[2], m[3]) for m in overrides]

    counts = {}
    for row in ES.parse_findings(secs.get("Findings", []), unread):
        counts[row[0]] = counts.get(row[0], 0) + 1
    out += ["", "## Findings", ""]
    out += ["- %s: %d" % (o, counts[o]) for o in ES.OUTCOMES if o in counts] or ["No findings recorded."]

    notes = friction(dossier, unread)
    out += ["", "## Friction", ""]
    if not notes:
        out.append("No friction notes in the dossier.")
    stages = order + sorted({n[0] for n in notes} - set(order))
    for s in stages:
        here = [n for n in notes if n[0] == s]
        if here:
            out += ["### %s" % s, ""] + ["- %s: %s" % (k or "note", t) for _, k, t in here] + [""]
    return "\n".join(out).rstrip() + "\n", unread


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) != 1:
        print("usage: retro.py <task-file>", file=sys.stderr)
        return 2
    env_now = os.environ.get("WB_RETRO_NOW")
    now = when(env_now) if env_now else datetime.datetime.now(datetime.timezone.utc)
    text, unread = retro(argv[0], now)
    for label, line in unread:
        print("retro.py: could not read (%s): %s" % (label, line), file=sys.stderr)
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
