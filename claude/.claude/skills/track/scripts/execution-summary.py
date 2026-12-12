#!/usr/bin/env python3
"""execution-summary.py - turns a task's records into its execution summary page.

Usage: execution-summary.py <task-file>

Reads the task file (## Built, ## Findings, ## Merge order), the dossier's
decisions/ (defaults), open-items/ (follow-ups and notes), friction/ (friction
notes), summary/stages.log (the stage timeline), summary/prs.json, the optional
summary/glance.json (headline, needs, per-PR chips, diagrams, diffs) and the
optional verify/verify.json, the ID chain from id-chain.py (with the plan's
### Plan changes), and the wb state directory's restart row and needs-you marker
for what the run is waiting on. It writes <dossier>/execution-summary.html. The
dossier is <task dir>/dossiers/<task stem>. Record formats are in the track
skill's references/records.md. Every record it could not read is listed on the
page under "Could not read" and printed to stderr; the exit code stays 0. Each
section with no record says "Nothing recorded", so the page builds at intake.

Python 3, standard library only. The generator makes no network call. SVG
diagrams (drawn with diagram.py) are checked against an allowlist and inlined.
The page loads marked, DOMPurify and, only for Mermaid diagrams, Mermaid from
cdnjs, and shows their source as plain text when they don't load. The page holds
no timestamp of "now", so the same records always give the same bytes.
"""
import contextlib
import functools
import html
import importlib.util
import io
import json
import os
import re
from collections import Counter
import sys
import xml.etree.ElementTree as ET

OUTCOME_GROUPS = (("fixed", "Fixed", "ok"), ("fixed-now", "Fixed now", "ok"), ("hardened", "Hardened", "ok"),
                  ("follow-up", "Follow-ups filed", "warn"), ("parked", "Parked", "warn"),
                  ("known-gap", "Known gaps", "warn"))
FLAGGED = {"flagged-fix": "fix applied", "flagged-choice": "choice taken"}
OUTCOMES = tuple(o for o, _, _ in OUTCOME_GROUPS) + tuple(FLAGGED)
FIXED_OUTCOMES = ("fixed", "fixed-now", "hardened")
PARKED_OUTCOMES = ("parked", "follow-up")
CITES_RE = re.compile(r"^(U\d+|R\d+(\s*,\s*R\d+)*)$")
TIME_RE = re.compile(r"^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2})")
WAIT_ROW = {"ready": ("You", "a saved session is ready to continue."),
            "failed": ("You", "the restart failed."),
            "refused": ("You", "a continue was refused."),
            "armed": ("Restart", "the run is armed to restart in a fresh session when this turn ends."),
            "claimed": ("Restart", "a fresh session is picking the run up."),
            "restarting": ("Restart", "a fresh session is picking the run up.")}
CHECK_STATES = ("ok", "warn", "bad", "todo")
STATE_ICON = {"ok": "✓", "warn": "!", "bad": "×", "todo": "○"}
OUTCOME_STATE = {"passed": "ok", "failed": "bad", "skipped": "warn", "not-run": "todo", "running": "warn"}
REPO_COLOURS = 6
AGENT_RUN_NOTE = "run by the agent"

SVG_NS = "http://www.w3.org/2000/svg"
SVG_TAGS = {"svg", "g", "defs", "marker", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon",
            "text", "tspan", "title", "desc"}
SVG_ATTRS = {"x", "y", "x1", "y1", "x2", "y2", "cx", "cy", "r", "rx", "ry", "width", "height", "d", "points",
             "viewBox", "text-anchor", "dominant-baseline", "class", "id", "role", "aria-label", "aria-hidden",
             "marker-start", "marker-end", "markerWidth", "markerHeight", "refX", "refY", "orient"}
KEY_CLASSES = {"new", "gone", "dim"}
ET.register_namespace("", SVG_NS)

ORDER_RE = re.compile(r"^\d+\. #(\d+) \| ([^|]+?) \| (\S.*)$")
BLOCK_RE = re.compile(r"^### \d{4}-\d{2}-\d{2} \d{2}:\d{2}\s*$")


def esc(s):
    return html.escape(str(s), quote=True)


def read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None


def sections(text):
    """Map each `## <heading>` to its lines, up to the next `## ` heading."""
    out, cur = {}, None
    for line in text.splitlines():
        m = re.match(r"^## (.+?)\s*$", line)
        if m:
            cur = m.group(1)
            out.setdefault(cur, [])
        elif cur is not None:
            out[cur].append(line)
    return out


def strip_frontmatter(text):
    lines = text.splitlines()
    seen = 0
    for i, line in enumerate(lines):
        if line == "---":
            seen += 1
            if seen == 2:
                return lines[i + 1:]
    return lines


def record_fields(line):
    """A `- a | b | c [| ...]` record line split on ` | `, or None (the id-chain.py split)."""
    if not line.startswith("- "):
        return None
    f = [x.strip() for x in line[2:].split(" | ")]
    return f if len(f) >= 3 and all(f[:3]) else None


def split_cites(f):
    """(middle fields, cites) of a record split by record_fields: the last field is its cites
    when there are four or more fields and it reads as a unit id or a list of R-IDs; a v1 line cites nothing."""
    if len(f) >= 4 and CITES_RE.match(f[-1]):
        return f[2:-1], f[-1]
    return f[2:], ""


def parse_built(lines, unread):
    """(unit, sha, title, cites) per `## Built` line; v1 lines have no cites."""
    rows = []
    for line in lines:
        if not line.strip():
            continue
        f = record_fields(line)
        if not f:
            unread.append(("Built", line))
            continue
        mid, cites = split_cites(f)
        rows.append((f[0], f[1], " | ".join(mid), cites))
    return rows


def parse_findings(lines, unread):
    """(outcome, ref, text, cites, rejected) per `## Findings` line. An R10 line (flagged-*)
    must have five fields: the fourth is the alternative it rejected, the last its cites."""
    rows = []
    for line in lines:
        if not line.strip():
            continue
        f = record_fields(line)
        if not f or f[0] not in OUTCOMES:
            unread.append(("Findings", line))
            continue
        mid, cites = split_cites(f)
        rejected = ""
        if f[0] in FLAGGED:
            if len(f) != 5 or not cites or not mid[1:]:
                unread.append(("Findings", line))
                continue
            mid, rejected = mid[:1], mid[1]
        rows.append((f[0], f[1], " | ".join(mid), cites, rejected))
    return rows


def parse_stage_log(dossier, unread):
    """(time, track, from, to, session) per summary/stages.log line, in log order; None when the log is missing."""
    text = read_text(os.path.join(dossier, "summary", "stages.log"))
    if text is None:
        return None
    rows = []
    for line in text.splitlines():
        if not line.strip():
            continue
        f = line.split("\t")
        if len(f) == 4:
            f.append("")
        if len(f) != 5 or not TIME_RE.match(f[0]) or not f[3].strip():
            unread.append(("Stage log", line))
            continue
        rows.append(tuple(x.strip() for x in f))
    return rows


def front_matter(text):
    """(front matter dict, body lines) of a record file."""
    fm, lines = {}, text.splitlines()
    if lines and lines[0] == "---":
        for i, line in enumerate(lines[1:], 1):
            if line == "---":
                return fm, lines[i + 1:]
            k, sep, v = line.partition(":")
            if sep:
                fm[k.strip()] = v.strip()
    return fm, lines


def read_friction(dossier, unread):
    """(time, stage, title, body, kind) per friction/ note, by file name."""
    out, d = [], os.path.join(dossier, "friction")
    try:
        names = sorted(n for n in os.listdir(d) if n.endswith(".md"))
    except OSError:
        return out
    for n in names:
        fm, body = front_matter(read_text(os.path.join(d, n)) or "")
        while body and not body[0].strip():
            body.pop(0)
        if not fm.get("stage") or not body or not body[0].startswith("# "):
            unread.append(("Friction", "friction/%s: needs a stage: line and a # title" % n))
            continue
        out.append((fm.get("time", ""), fm["stage"], body[0][2:].strip(), "\n".join(body[1:]).strip(), fm.get("kind", "")))
    return out


def state_dir():
    return os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state")


def waiting_on(stem):
    """[(who, html)] the run waits on: the needs-you marker's open /decide surfaces and the
    wb continue request row, both read-only from the wb state directory."""
    out, base = [], os.path.join(state_dir(), "wb")
    for line in (read_text(os.path.join(base, "needs-you", stem)) or "").splitlines():
        parts = line.split()
        if parts[:1] == ["page"] and len(parts) > 1:
            url = parts[1]
            link = '<a href="%s">%s</a>' % (esc(url), esc(url)) if url.startswith("https://") else esc(url)
            out.append(("You", "answers on an open /decide page: " + link))
        elif parts[:1] == ["buffer"]:
            out.append(("You", "answers in an open /decide buffer."))
    row = (read_text(os.path.join(base, "continue", stem, "row")) or "").split("\n", 1)[0]
    if row:
        f = (row.split("\t") + ["", "", ""])[:4]
        state, reason, done, cmd = f
        if state in WAIT_ROW:
            who, what = WAIT_ROW[state]
            bits = [esc(what)]
            if reason:
                bits.append("Reason: %s." % esc(reason))
            if done:
                bits.append("Done: %s." % esc(done))
            if cmd:
                bits.append("Command: <code>%s</code>" % esc(cmd))
            out.append((who, " ".join(bits)))
    return out


@functools.lru_cache(maxsize=None)
def load_id_chain():
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "id-chain.py")
    spec = importlib.util.spec_from_file_location("id_chain", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def id_chain(task_path, fm_text):
    """(chain data, plan text, why there is none): id-chain.py's JSON for the task, run in this
    process. No plan yet, or one it can't read, is a reason for "Nothing recorded", not an error."""
    if not re.search(r"^plan:\s*\S", fm_text, re.M):
        return None, None, "no plan yet (the task file has no plan: field)."
    mod = load_id_chain()
    out, err = io.StringIO(), io.StringIO()
    try:
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = mod.main([task_path])
    except SystemExit:
        msg = err.getvalue().strip().splitlines()
        return None, None, (msg[-1] if msg else "id-chain.py could not run") + "."
    except Exception as e:  # a malformed verify.json or stamp: the page still renders
        return None, None, "id-chain.py could not read its records (%s: %s)." % (type(e).__name__, e)
    if rc != 0:
        return None, None, "id-chain.py exited %s." % rc
    data = json.loads(out.getvalue())
    return data, read_text(data["plan"]), None


def parse_plan_changes(plan, unread):
    """(time, what, ids) per line under the plan's ### Plan changes."""
    rows = []
    if not plan:
        return rows
    for line in load_id_chain().heading_section(plan, "Plan changes", 3):
        if not line.startswith("- "):
            continue
        f = [x.strip() for x in line[2:].split(" | ")]
        if len(f) == 3 and re.match(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$", f[0]) and f[1]:
            rows.append(tuple(f))
        else:
            unread.append(("Plan changes", line))
    return rows


def show_time(t):
    """A log time as <time> showing YYYY-MM-DD HH:MM, the full value in its title."""
    m = TIME_RE.match(t or "")
    return '<time title="%s">%s %s</time>' % (esc(t), m.group(1), m.group(2)) if m else esc(t)


def parse_merge_order(lines, unread):
    """Lines of the last `### <date time>` block only; earlier blocks are history."""
    blocks, cur = [], None
    for line in lines:
        if BLOCK_RE.match(line):
            cur = []
            blocks.append(cur)
        elif cur is not None:
            cur.append(line)
    rows = []
    for line in blocks[-1] if blocks else []:
        if not line.strip():
            continue
        m = ORDER_RE.match(line)
        if m:
            rows.append((int(m.group(1)), m.group(2).strip(), m.group(3).strip()))
        else:
            unread.append(("Merge order", line))
    return rows


def read_records(dirpath):
    """Yield (file name, body lines with front matter stripped) for each record file in a directory, by name."""
    try:
        names = sorted(n for n in os.listdir(dirpath) if n.endswith(".md"))
    except OSError:
        return
    for n in names:
        text = read_text(os.path.join(dirpath, n))
        if text is not None:
            yield n, strip_frontmatter(text)


def parse_defaults(dossier):
    out = []
    for _, body in read_records(os.path.join(dossier, "decisions")):
        i = 0
        while i < len(body) and not body[i].strip():
            i += 1
        if i >= len(body) or not body[i].startswith("# "):
            continue
        title = body[i][2:].strip()
        rest = list(body[i + 1:])
        while rest and not rest[0].strip():
            rest.pop(0)
        if rest and rest[0].strip() == "Default taken.":
            out.append((title, [l for l in rest[1:] if l.strip()]))
    return out


def read_notes(dossier):
    """Open-items as (date, title, body, task). A `Task: <stem>` line makes the item a
    follow-up parked to that task. The body drops the line that repeats the title; when
    that line runs longer than the title (titles are often cut short), it becomes the title."""
    out = []
    for n, lines in read_records(os.path.join(dossier, "open-items")):
        while lines and not lines[0].strip():
            lines.pop(0)
        if not lines:
            continue
        title = lines[0].strip()
        rest = list(lines[1:])
        while rest and not rest[0].strip():
            rest.pop(0)
        if rest and rest[0].strip().startswith(title):
            title = rest.pop(0).strip()
        task, keep = None, []
        for l in rest:
            m = re.match(r"^Task:\s*(\S+)\s*$", l)
            if m:
                task = m.group(1)
            else:
                keep.append(l)
        out.append((n[:10], title, "\n".join(keep).strip(), task))
    return out


def pr_number(v):
    """A PR number as an int, or None when it is not a whole number."""
    if isinstance(v, bool):
        return None
    if isinstance(v, int):
        return v
    if isinstance(v, str) and v.strip().lstrip("#").isdigit():
        return int(v.strip().lstrip("#"))
    return None


def merge_prs(order, prs, unread):
    """PRs in the task file's current order, joined to prs.json by number and,
    when two repos share a number, by head branch."""
    entries = []
    for p in prs or []:
        num = pr_number(p.get("number"))
        if num is None:
            unread.append(("Summary", "summary/prs.json: entry without a whole PR number: %s"
                           % (p.get("title") or p.get("url") or p.get("number"))))
            continue
        url = p.get("url") if isinstance(p.get("url"), str) else ""
        repo = p.get("repo") if isinstance(p.get("repo"), str) and p.get("repo") else repo_of(url)
        entries.append((num, repo, url, p))

    def row(number, repo, url, head, title, p):
        return dict(number=number, repo=repo, head=head, title=title, base=p.get("base") or "",
                    state=p.get("state") or "unknown", url=url, description=p.get("description") or "")

    rows, used = [], set()
    for num, head, title in order:
        cands = [i for i, e in enumerate(entries) if e[0] == num and i not in used]
        pick = next((i for i in cands if entries[i][3].get("head") == head), cands[0] if cands else None)
        if pick is None:
            rows.append(row(num, "", "", head, title, {}))
            continue
        used.add(pick)
        _, repo, url, p = entries[pick]
        rows.append(row(num, repo, url, p.get("head") or head, p.get("title") or title, p))
    for i, (num, repo, url, p) in enumerate(entries):
        if i not in used:
            rows.append(row(num, repo, url, p.get("head") or "", p.get("title") or "", p))
    return rows


def pr_anchor(r):
    """The card's element id: unique per (repo, number)."""
    repo = re.sub(r"[^A-Za-z0-9_-]", "-", r["repo"])
    return "pr-%s-%d" % (repo, r["number"]) if repo else "pr-%d" % r["number"]


def ran_by_agent(step):
    """A run step's explicit `by`, else a note starting "run by the agent"."""
    by = step.get("by")
    if isinstance(by, str) and by.strip():
        return by.strip().lower() == "agent"
    note = step.get("note")
    return isinstance(note, str) and note.strip().lower().startswith(AGENT_RUN_NOTE)


def _str(v):
    return isinstance(v, str)


def _diagram_ok(d):
    if not (isinstance(d, dict) and _str(d.get("title"))):
        return False
    has_svg, has_mermaid = "svg" in d, "mermaid" in d
    return has_svg != has_mermaid and _str(d["svg" if has_svg else "mermaid"])


def glance_shape_error(g):
    """Why `g` is not the glance.json shape, or None. Every key is optional."""
    if not isinstance(g, dict):
        return "not an object"
    if "headline" in g and not _str(g["headline"]):
        return "headline is not a string"
    needs = g.get("needs", [])
    if not (isinstance(needs, list) and all(isinstance(n, dict) and _str(n.get("label")) and _str(n.get("text"))
                                            for n in needs)):
        return "needs must be a list of {label, text}"
    prs = g.get("prs", {})
    if not isinstance(prs, dict):
        return "prs is not an object keyed by PR number"
    for num, p in prs.items():
        if not isinstance(p, dict):
            return "prs.%s is not an object" % num
        for k in ("short", "gate"):
            if k in p and not _str(p[k]):
                return "prs.%s.%s is not a string" % (num, k)
        checks = p.get("checks", [])
        if not isinstance(checks, list):
            return "prs.%s.checks is not a list" % num
        for c in checks:
            if not (isinstance(c, dict) and _str(c.get("label")) and c.get("state", "todo") in CHECK_STATES
                    and _str(c.get("note", ""))):
                return "prs.%s.checks needs {label, state: %s, note}" % (num, "|".join(CHECK_STATES))
    diagrams = g.get("diagrams", [])
    if not (isinstance(diagrams, list) and all(_diagram_ok(d) for d in diagrams)):
        return "diagrams must be a list of {title, and one of svg or mermaid}"
    diffs = g.get("diffs", [])
    if not (isinstance(diffs, list) and all(isinstance(d, dict) and all(_str(d.get(k)) for k in ("title", "pr", "path"))
                                            for d in diffs)):
        return "diffs must be a list of {title, pr, path}"
    return None


def load_json_record(dossier, rel, unread, check=None):
    """A JSON record of the dossier, or None. Missing is silent; unreadable goes to `unread`."""
    text = read_text(os.path.join(dossier, rel))
    if text is None:
        return None
    try:
        data = json.loads(text)
    except ValueError as e:
        unread.append(("Summary", "%s: %s" % (rel, e)))
        return None
    err = check(data) if check else None
    if err:
        unread.append(("Summary", "%s: %s" % (rel, err)))
        return None
    return data


def verify_shape_error(v):
    if not isinstance(v, dict):
        return "not an object"
    walk, run = v.get("walkthrough") or {}, v.get("run") or {}
    if not isinstance(walk, dict):
        return "walkthrough is not an object"
    if not isinstance(run, dict):
        return "run is not an object"
    steps = walk.get("steps", [])
    if not isinstance(steps, list) or not all(isinstance(s, dict) and _str(s.get("id")) for s in steps):
        return "walkthrough.steps must be a list of {id, title}"
    run_steps = run.get("steps", {})
    if not (isinstance(run_steps, dict) and all(isinstance(s, dict) for s in run_steps.values())):
        return "run.steps must be an object of step objects"
    return None


def read_under(dossier, folder, rel, noun, unread):
    """The text at summary/<rel>, which must resolve inside summary/<folder>/, or None."""
    root = os.path.realpath(os.path.join(dossier, "summary", folder))
    path = os.path.realpath(os.path.join(dossier, "summary", rel))
    if not path.startswith(root + os.sep):
        unread.append(("Summary", "glance.json %s path outside summary/%s/: %s" % (noun, folder, rel)))
        return None
    text = read_text(path)
    if text is None:
        unread.append(("Summary", "glance.json %s not found: %s" % (noun, rel)))
    return text


def read_diff(dossier, rel, unread):
    return read_under(dossier, "diffs", rel, "diff", unread)


def checked_svg(text):
    """(inlinable SVG, its class names); raises ValueError(reason) when `text` is off the allowlist."""
    if re.search(r"<!(DOCTYPE|ENTITY)", text, re.I):
        raise ValueError("has a DOCTYPE or ENTITY declaration")
    try:
        root = ET.fromstring(text)
    except ET.ParseError as e:
        raise ValueError("not well-formed XML (%s)" % e)
    if root.tag != "{%s}svg" % SVG_NS:
        raise ValueError("root is not an SVG <svg> element")
    classes = set()
    for el in root.iter():
        tag = el.tag.split("}", 1)[-1] if el.tag.startswith("{%s}" % SVG_NS) else None
        if tag not in SVG_TAGS:
            raise ValueError("element %s is not allowed" % (tag or el.tag))
        for k, v in el.attrib.items():
            if k not in SVG_ATTRS:
                raise ValueError("attribute %s on <%s> is not allowed" % (k, tag))
            if re.search(r"[(\\]", re.sub(r"url\(#[\w.-]+\)", "", v, flags=re.I)):
                raise ValueError("attribute %s on <%s> points outside the drawing" % (k, tag))
            if k == "class":
                classes.update(v.split())
    return ET.tostring(root, encoding="unicode"), classes


def read_svg(dossier, rel, unread):
    """(SVG markup, class names) for summary/<rel>, which must resolve inside summary/diagrams/, or None."""
    text = read_under(dossier, "diagrams", rel, "diagram", unread)
    if text is None:
        return None
    try:
        return checked_svg(text)
    except ValueError as e:
        unread.append(("Summary", "glance.json diagram %s refused: %s" % (rel, e)))
        return None


def repo_of(url):
    m = re.search(r"github\.com/[^/]+/([^/]+)/pull/", url or "")
    return m.group(1) if m else ""


CSS = """
:root{color-scheme:light dark;--bg:light-dark(#f6f7f9,#121418);--panel:light-dark(#fff,#1a1d23);--ink:light-dark(#1b2128,#e4e7eb);
--muted:light-dark(#5f6b77,#97a1ab);--line:light-dark(#dde2e8,#2b3039);--accent:light-dark(#0b5fc0,#7fb6ff);
--ok:light-dark(#17703d,#62d08f);--warn:light-dark(#8a5600,#e7b553);--bad:light-dark(#b0261d,#f08078);--todo:var(--muted);
--r0c:light-dark(#6b3fd1,#b59cff);--r1c:light-dark(#0b7a75,#5fd3cb);--r2c:light-dark(#b4530b,#f5a05a);
--r3c:light-dark(#0b5fc0,#7fb6ff);--r4c:light-dark(#a3196b,#f27fbf);--r5c:light-dark(#4d6b12,#a9d26a);--side:250px}
:root[data-theme=light]{color-scheme:light}:root[data-theme=dark]{color-scheme:dark}
*{box-sizing:border-box;min-width:0}
body{margin:0;background:var(--bg);color:var(--ink);font:16.5px/1.6 system-ui,-apple-system,"Segoe UI",sans-serif;overflow-x:clip}
a{color:var(--accent)}
code{font:13.5px ui-monospace,SFMono-Regular,Menlo,monospace;background:color-mix(in srgb,var(--line) 55%,transparent);padding:1px 5px;border-radius:4px;overflow-wrap:anywhere}
pre{overflow-x:auto;background:var(--bg);padding:10px;border-radius:6px}pre code{background:none;padding:0}
aside{position:fixed;inset:0 auto 0 0;width:var(--side);background:var(--panel);border-right:1px solid var(--line);
padding:14px 12px;overflow-y:auto;transition:transform .2s;z-index:10}
aside h4{margin:16px 8px 6px;font-size:13px;color:var(--muted);font-weight:600}
aside a{display:flex;gap:8px;align-items:baseline;padding:5px 8px;border-radius:6px;text-decoration:none;color:var(--ink);font-size:15px}
aside a:hover{background:var(--bg)}aside a small{color:var(--muted)}
.tog{position:fixed;top:10px;left:10px;z-index:11;width:40px;height:40px;border-radius:8px;border:1px solid var(--line);
background:var(--panel);color:var(--ink);font-size:18px;cursor:pointer}
.tog:focus-visible,summary:focus-visible{outline:2px solid var(--accent);outline-offset:2px}
main{margin-left:var(--side);padding:20px clamp(16px,4vw,48px) 80px;max-width:none;transition:margin .2s}
html.closed aside{transform:translateX(-100%)}html.closed main{margin-left:0}
aside .tog-in{margin:0 0 6px auto;display:block;position:static}
html:not(.closed) .tog-out{display:none}
@media(max-width:900px){main{margin-left:0}aside{box-shadow:0 0 40px #0006}html.closed aside{transform:translateX(-100%)}}
@media(prefers-reduced-motion:reduce){aside,main{transition:none}}
header{padding-left:48px}
h1{font-size:clamp(24px,3vw,34px);line-height:1.15;margin:4px 0 6px;text-wrap:balance}
.lede{color:var(--muted);max-width:90ch;margin:0}
h2{font-size:20px;margin:40px 0 12px;scroll-margin-top:16px}
.stage{display:inline-block;font-size:12px;padding:2px 10px;border-radius:99px;background:var(--accent);color:var(--panel);font-weight:600}
.needs{border:1px solid var(--warn);background:color-mix(in srgb,var(--warn) 9%,var(--panel));border-radius:10px;padding:14px 18px;margin-top:20px}
.needs h2{margin:0 0 8px;color:var(--warn)}
.needs ol{margin:0;padding-left:22px}.needs li{margin:6px 0}.needs li b{margin-right:6px}
.flow{display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:10px}
.step{background:var(--panel);border:1px solid var(--line);border-top:4px solid var(--c);border-radius:8px;padding:10px 12px;text-decoration:none;color:var(--ink);display:block}
.step:hover{border-color:var(--c)}
.step .n{font-weight:700;font-size:20px;color:var(--c)}.step .r{font-size:13px;color:var(--muted)}
.step .t{font-size:14.5px;line-height:1.35;margin-top:2px}.step .g{font-size:13px;color:var(--muted);margin-top:6px;border-top:1px dashed var(--line);padding-top:6px}
.r0{--c:var(--r0c)}.r1{--c:var(--r1c)}.r2{--c:var(--r2c)}.r3{--c:var(--r3c)}.r4{--c:var(--r4c)}.r5{--c:var(--r5c)}
.legend{font-size:13px;color:var(--muted);margin-top:8px}.legend i{display:inline-block;width:10px;height:10px;border-radius:2px;margin:0 4px 0 10px;background:var(--c)}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:10px;margin-top:22px}
.tile{background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:10px 14px}
.tile b{display:block;font-size:28px;line-height:1.1}.tile span{font-size:14px;color:var(--muted)}
details.pr,details.note{background:var(--panel);border:1px solid var(--line);border-left:4px solid var(--c,var(--line));border-radius:8px;margin:10px 0}
details>summary{cursor:pointer;list-style:none;padding:12px 16px}
details>summary::-webkit-details-marker{display:none}
details>summary::before{content:"▸";display:inline-block;width:16px;color:var(--muted);transition:transform .15s}
details[open]>summary::before{transform:rotate(90deg)}
.pr .top{display:inline-flex;flex-wrap:wrap;gap:4px 10px;align-items:baseline;width:calc(100% - 20px)}
.pr .num{font-weight:700;color:var(--c)}.pr .title{font-weight:600}
.pr .meta{display:flex;flex-wrap:wrap;gap:6px;margin:8px 0 0 16px}
.pr .gate{font-size:14px;color:var(--muted);margin:6px 0 0 16px}
.pr .body{padding:0 20px 16px 36px;border-top:1px solid var(--line)}
.chip{display:inline-flex;gap:5px;align-items:center;font-size:13.5px;padding:2px 10px;border-radius:99px;border:1px solid currentColor;white-space:nowrap}
.chip b{font-size:13px}.ok{color:var(--ok)}.warn{color:var(--warn)}.bad{color:var(--bad)}.todo{color:var(--todo)}
.chip.state{color:var(--muted)}
.md{max-width:96ch}.md h2{font-size:15px;margin:18px 0 6px}.md h3{font-size:14px}.md table{border-collapse:collapse;font-size:14px;display:block;overflow-x:auto}
.md th,.md td{border:1px solid var(--line);padding:4px 8px;text-align:left;vertical-align:top}
.md p,.md li{margin:6px 0}
.list{display:grid;gap:8px}
.row{display:grid;grid-template-columns:auto 1fr auto;gap:10px;align-items:baseline;background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:9px 14px}
.row .ref{font-size:13.5px;color:var(--muted)}.row .chip{justify-self:start}
.steps .row{grid-template-columns:44px 1fr auto auto}
.who{font-size:13px;color:var(--muted)}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:10px}
.card{background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:12px 14px}
.card h3{margin:0 0 6px;font-size:15.5px}.card p{margin:4px 0;font-size:15px}
.card .task{font-size:13.5px;color:var(--accent)}
details.note>summary{display:flex;gap:10px;align-items:baseline;padding:10px 14px}
details.note>summary .date{font-size:13px;color:var(--muted);white-space:nowrap}
details.note .md{padding:0 16px 12px 40px;font-size:15px}
details.fold{margin-top:8px}details.fold>summary{padding:6px 0;color:var(--muted);font-size:15px}
table.slim{border-collapse:collapse;width:100%;font-size:15px}table.slim td,table.slim th{padding:5px 8px;border-bottom:1px solid var(--line);vertical-align:top;text-align:left}
.diagrams{display:grid;gap:14px}
figure.dg{margin:0;background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:14px 16px}
figure.dg figcaption b{display:block;font-size:16px;margin-bottom:2px}figure.dg .cap{color:var(--muted);font-size:14.5px;max-width:none}
pre.mermaid{background:none;text-align:center;overflow-x:auto;margin:10px 0 0;font-size:14px}
.dg .svg{overflow-x:auto;margin-top:12px}.dg .svg svg{display:block;width:100%;min-width:760px;height:auto;color:var(--ink)}
.dg .svg .box{fill:var(--bg);stroke:currentColor;stroke-width:1.4}.dg .svg .box.dim{stroke:var(--muted)}
.dg .svg .box.new{fill:color-mix(in srgb,var(--accent) 16%,var(--bg));stroke:var(--accent);stroke-width:2}
.dg .svg .box.gone{fill:color-mix(in srgb,var(--bad) 10%,var(--bg));stroke:var(--bad);stroke-dasharray:5 4}
.dg .svg .frame{fill:none;stroke:var(--line);stroke-width:1.5}.dg .svg .fl{font-size:14px;fill:var(--muted);font-weight:600}
.dg .svg text{fill:currentColor;font-size:15px}.dg .svg text.dim{fill:var(--muted)}.dg .svg .ah{fill:currentColor}
.dg .svg .edge{fill:none;stroke:currentColor;stroke-width:1.5}.dg .svg .edge.dash{stroke-dasharray:6 5}
.dg .svg .edge.new{stroke:var(--accent);stroke-width:2}.dg .svg .edge.bad,.dg .svg .edge.gone{stroke:var(--bad)}
.dg .svg .el{font-size:13.5px;fill:var(--muted);paint-order:stroke;stroke:var(--panel);stroke-width:6px;stroke-linejoin:round}
.diagrams>.key{font-size:13.5px;color:var(--muted)}
.key i{display:inline-block;width:12px;height:12px;border-radius:3px;vertical-align:-1px;margin:0 5px 0 12px;border:2px solid}
.key i:first-child{margin-left:0}.key .k-new{color:var(--accent);background:color-mix(in srgb,var(--accent) 16%,transparent)}
.key .k-gone{color:var(--bad);border-style:dashed}.key .k-dim{color:var(--muted)}
.tile small{display:block;font-size:13px;color:var(--muted);margin-top:2px}.tile small em{font-style:normal}
pre.diff{font:13.5px/1.5 ui-monospace,SFMono-Regular,Menlo,monospace;background:var(--bg);border:1px solid var(--line);padding:10px 0;overflow-x:auto}
pre.diff span{display:block;padding:0 14px;white-space:pre}
pre.diff .a{background:color-mix(in srgb,var(--ok) 14%,transparent)}pre.diff .d{background:color-mix(in srgb,var(--bad) 14%,transparent)}
pre.diff .h{color:var(--accent);background:color-mix(in srgb,var(--accent) 8%,transparent);margin:6px 0}
.muted{color:var(--muted)}
dl.detail{display:grid;grid-template-columns:max-content 1fr;gap:4px 14px;margin:6px 0 4px 58px;font-size:14.5px}
dl.detail dt{color:var(--muted)}dl.detail dd{margin:0}pre.out{margin:0;font:13.5px/1.45 ui-monospace,SFMono-Regular,Menlo,monospace;white-space:pre-wrap}
.card.flagged{border-left:4px solid var(--warn)}.card .ref{font-size:13.5px;color:var(--muted)}
.card .stage{font-size:11.5px}table.ids td{vertical-align:middle}
@media(max-width:600px){header{padding-left:48px}.row,.steps .row{grid-template-columns:1fr}.pr .body{padding:0 14px 14px}}
main>*{max-width:1480px;margin-inline:auto!important}
html:not(.closed) header{padding-left:0}
"""

JS = r"""
{
const root=document.documentElement,KEY='es-side-closed';
const narrow=()=>matchMedia('(max-width:900px)').matches;
let closed;try{closed=localStorage.getItem(KEY)}catch(e){}
if(closed==='1'||(closed===null&&narrow()))root.classList.add('closed');
const toggle=()=>{root.classList.toggle('closed');try{localStorage.setItem(KEY,root.classList.contains('closed')?'1':'0')}catch(e){}};
document.querySelectorAll('.tog').forEach(b=>b.addEventListener('click',toggle));
document.querySelectorAll('aside a, a.step').forEach(a=>a.addEventListener('click',()=>{
  const t=document.querySelector(a.getAttribute('href'));if(t&&t.tagName==='DETAILS')t.open=true;
  if(a.closest('aside')&&narrow())root.classList.add('closed');}));
document.addEventListener('DOMContentLoaded',()=>{
const ok=window.marked&&window.DOMPurify;
document.querySelectorAll('[data-md]').forEach(el=>{
  const src=el.textContent;
  if(!ok){el.style.whiteSpace='pre-wrap';return}
  const out=el.hasAttribute('data-inline')?marked.parseInline(src):marked.parse(src);
  el.innerHTML=DOMPurify.sanitize(out);
  el.querySelectorAll('a[href^="http"]').forEach(a=>{a.target='_blank';a.rel='noopener'});
});
if(window.mermaid){
  const t=root.dataset.theme||(matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light');
  mermaid.initialize({startOnLoad:false,theme:t==='dark'?'dark':'neutral',securityLevel:'strict',flowchart:{htmlLabels:true,curve:'basis',useMaxWidth:true},themeVariables:{fontSize:'16px'}});
  mermaid.run({querySelector:'pre.mermaid'}).catch(()=>{});
}
});
}
"""

CDN = "https://cdnjs.cloudflare.com/ajax/libs/"
SCRIPTS = (CDN + "marked/12.0.2/marked.min.js", CDN + "dompurify/3.1.6/purify.min.js")
MERMAID = CDN + "mermaid/10.9.1/mermaid.min.js"


def chip(state, label, note=""):
    t = ' title="%s"' % esc(note) if note else ""
    return '<span class="chip %s"%s><b>%s</b>%s</span>' % (state, t, STATE_ICON.get(state, "·"), esc(label))


def md(text, cls="md", inline=False):
    """A slot the page script fills by rendering `text` as Markdown."""
    tag = "span" if inline else "div"
    return '<%s class="%s" data-md%s>%s</%s>' % (tag, cls, " data-inline" if inline else "", esc(text), tag)


def none_recorded(what):
    return '<p class="muted">Nothing recorded: %s</p>' % esc(what)


def diff_body(text):
    """The diff's lines without git's per-file header lines, which come before each file's first hunk."""
    out, header = [], True
    for l in text.splitlines():
        if l.startswith("diff --git"):
            header = True
        elif l.startswith("@@"):
            header = False
        if not header:
            out.append(l)
    return out


def render_diff(text):
    out = []
    for l in diff_body(text):
        cls = "h" if l.startswith("@@") else "a" if l.startswith("+") else "d" if l.startswith("-") else "c"
        out.append('<span class="%s">%s</span>' % (cls, esc(l) or " "))
    return '<pre class="diff">%s</pre>' % "".join(out)


def diff_counts(text):
    lines = diff_body(text)
    adds = sum(1 for l in lines if l.startswith("+"))
    dels = sum(1 for l in lines if l.startswith("-"))
    return adds, dels


def render_unread(rows):
    body = "".join("<tr><td>%s</td><td><code>%s</code></td></tr>" % (esc(w), esc(l)) for w, l in rows)
    return ('<p class="muted">These lines did not match their record format and were skipped.</p>'
            '<table class="slim"><tr><th>Where</th><th>Line</th></tr>%s</table>' % body)


def build_page(task_path):
    stem = os.path.basename(task_path)
    stem = stem[:-3] if stem.endswith(".md") else stem
    dossier = os.path.join(os.path.dirname(os.path.abspath(task_path)), "dossiers", stem)
    text = read_text(task_path)
    if text is None:
        raise SystemExit("execution-summary.py: cannot read %s" % task_path)
    secs = sections(text)
    unread = []
    built = parse_built(secs.get("Built", []), unread)
    allfind = parse_findings(secs.get("Findings", []), unread)
    findings = [f for f in allfind if f[0] not in FLAGGED]
    flagged = [f for f in allfind if f[0] in FLAGGED]
    stages = parse_stage_log(dossier, unread)
    friction = read_friction(dossier, unread)
    order = parse_merge_order(secs.get("Merge order", []), unread)
    prs = load_json_record(dossier, "summary/prs.json", unread,
                           lambda d: None if isinstance(d, list) else "not an array")
    if prs is not None:
        prs = [p for p in prs if isinstance(p, dict)]
    rows = merge_prs(order, prs, unread)
    glance = load_json_record(dossier, "summary/glance.json", unread, glance_shape_error) or {}
    gprs = glance.get("prs", {})
    verify = load_json_record(dossier, "verify/verify.json", unread, verify_shape_error) or {}
    notes = read_notes(dossier)
    defaults = parse_defaults(dossier)
    fm = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    fm_text = fm.group(1) if fm else ""
    sm = re.search(r"^stage:\s*(\S+)", fm_text, re.M)
    tm = re.search(r"^track:\s*(\S+)", fm_text, re.M)
    stage, track, since = sm.group(1) if sm else "", tm.group(1) if tm else "", ""
    if stages:
        since, track, _, stage, _ = stages[-1]
    chain, plan_text, no_chain = id_chain(task_path, fm_text)
    plan_changes = parse_plan_changes(plan_text, unread)
    waits = waiting_on(stem)
    m = re.search(r"^# (.+)$", text, re.M)
    title = m.group(1).strip() if m else stem

    repos = []

    def colour(repo):
        return "r%d" % (repos.index(repo) % REPO_COLOURS)

    for r in rows:
        r["id"] = pr_anchor(r)
        if r["repo"] not in repos:
            repos.append(r["repo"])
        r["kind"] = colour(r["repo"])
        r["g"] = gprs.get("%s#%d" % (r["repo"], r["number"])) or gprs.get(str(r["number"]), {})
        r["short"] = r["g"].get("short") or r["title"]

    diffs = []
    for d in glance.get("diffs", []):
        body = read_diff(dossier, d["path"], unread)
        if body is not None:
            diffs.append((d, body))

    figures, key_classes, mermaid = [], set(), False
    for dg in glance.get("diagrams", []):
        if "svg" in dg:
            got = read_svg(dossier, dg["svg"], unread)
            if got is None:
                continue
            svg, classes = got
            body = '<div class="svg">%s</div>' % svg
            key_classes |= classes
        else:
            body = '<pre class="mermaid">%s</pre>' % esc(dg["mermaid"])
            mermaid = True
        figures.append('<figure class="dg"><figcaption><b>%s</b>%s</figcaption>%s</figure>'
                       % (esc(dg["title"]), md(dg["caption"], "md cap") if dg.get("caption") else "", body))

    wsteps = (verify.get("walkthrough") or {}).get("steps", [])
    run_steps = (verify.get("run") or {}).get("steps", {})

    out, nav = [], []

    def h2(sid, heading):
        nav.append((sid, heading))
        return '<h2 id="%s">%s</h2>' % (sid, esc(heading))

    out.append('<header>%s<h1>%s</h1>%s</header>'
               % ('<span class="stage">%s</span>' % esc(stage.replace("-", " ")) if stage else "", esc(title),
                  md(glance["headline"], "lede") if glance.get("headline") else ""))
    if glance.get("needs"):
        items = "".join("<li><b>%s</b>%s</li>" % (esc(n["label"]), md(n["text"], "md", inline=True))
                        for n in glance["needs"])
        out.append('<section class="needs">%s<ol>%s</ol></section>' % (h2("needs", "Needs you"), items))

    fixed = sum(1 for f in findings if f[0] in FIXED_OUTCOMES)
    parked = sum(1 for f in findings if f[0] in PARKED_OUTCOMES)
    named = [p for p in repos if p]
    tiles = [(len(rows), "PRs across %d repos" % len(named) if len(named) > 1 else "PRs", ""),
             (len(built), "units built", ""), (fixed, "findings fixed", ""), (parked, "findings parked", "")]
    run_rev, walk_rev = (verify.get("run") or {}).get("revision"), (verify.get("walkthrough") or {}).get("revision")
    stale = (all(isinstance(r, int) and not isinstance(r, bool) for r in (run_rev, walk_rev)) and run_rev != walk_rev)
    if wsteps:
        if stale:
            rest = ['<em class="warn">run is for revision %d; walkthrough is now at revision %d</em>' % (run_rev, walk_rev)]
            passed = "0/%d (stale)" % len(wsteps)
        else:
            counts = Counter((run_steps.get(s["id"]) or {}).get("outcome") or "not-run" for s in wsteps)
            rest = ['<em class="bad">%d failed</em>' % counts["failed"]] if counts["failed"] else []
            rest += ["%d %s" % (counts[o], word) for o, word in (("running", "running"), ("skipped", "skipped"),
                                                               ("handed-over", "handed over"),
                                                               ("not-run", "not run yet"))
                     if counts[o]]
            passed = "%d/%d" % (counts.get("passed", 0), len(wsteps))
        detail = " · ".join(rest)
        tiles.append((passed, "walkthrough steps passed", "<small>%s</small>" % detail if detail else ""))
    out.append('<div class="tiles">%s</div>' % "".join(
        '<div class="tile"><b>%s</b><span>%s</span>%s</div>' % (esc(a), esc(b), c) for a, b, c in tiles))

    where = "<p>Stage <b>%s</b>%s%s.</p>" % (esc(stage or "unknown"), " on track <b>%s</b>" % esc(track) if track else "",
                                            ", since " + show_time(since) if since else "")
    if waits:
        wait_html = "<ul>%s</ul>" % "".join("<li><b>%s</b> %s</li>" % (esc(w), h) for w, h in waits)
    else:
        wait_html = none_recorded("no open /decide surface and no restart request, so the run is with the agent.")
    # Waiting on reads wb state outside the dossier, which every save, arm and
    # release rewrites; the live-page gate leaves this span out of its hash.
    out.append(h2("where", "Where the run is") + where + '<h3 id="waiting">Waiting on</h3>'
               + "<!-- wb:volatile -->" + wait_html + "<!-- /wb:volatile -->")

    if stages:
        trs = "".join("<tr><td>%s</td><td><b>%s</b></td><td class=\"who\">%s</td><td class=\"who\">%s</td><td>%s</td></tr>"
                      % (show_time(t), esc(to), "from " + esc(fr) if fr else "start", esc(tr),
                         "<code>%s</code>" % esc(sess[:8]) if sess else "")
                      for t, tr, fr, to, sess in stages)
        timeline = ('<table class="slim"><tr><th>When</th><th>Stage</th><th>From</th><th>Track</th><th>Session</th></tr>'
                    "%s</table>" % trs)
    else:
        timeline = none_recorded("no summary/stages.log in the dossier." if stages is None else "no stage moves in summary/stages.log.")
    out.append(h2("timeline", "Stage timeline") + timeline)

    if flagged:
        blocks = "".join(
            '<div class="card flagged"><h3>%s</h3><p>%s <span class="ref"><code>%s</code> · %s</span></p>'
            "<p><b>Rejected:</b> %s</p></div>"
            % (md(txt, "md", inline=True), chip("warn", FLAGGED[oc]), esc(ref), esc(cites), esc(rej))
            for oc, ref, txt, cites, rej in flagged)
        flagged_html = ('<p class="muted">Taken under R10 without asking; each needs your confirmation. '
                        "Reject one as you would any review comment.</p><div class=\"cards\">%s</div>" % blocks)
    else:
        flagged_html = none_recorded("no items flagged under R10.")
    out.append(h2("flagged", "Flagged for your review") + flagged_html)

    if rows:
        steps = "".join(
            '<a class="step %s" href="#%s"><span class="n">%d</span> <span class="r">%s #%d</span>'
            '<div class="t">%s</div>%s</a>'
            % (r["kind"], esc(r["id"]), i, esc(r["repo"]), r["number"], esc(r["short"]),
               '<div class="g">%s</div>' % esc(r["g"]["gate"]) if r["g"].get("gate") else "")
            for i, r in enumerate(rows, 1))
        legend = ""
        if named:
            legend_items = []
            for repo in named:
                bases = []
                for r in rows:
                    if r["repo"] == repo and r["base"] and r["base"] not in bases:
                        bases.append(r["base"])
                legend_items.append('<i class="%s"></i>%s%s' % (colour(repo), esc(repo),
                                                               ", into %s" % esc(", ".join(bases)) if bases else ""))
            legend = '<div class="legend">%s</div>' % "".join(legend_items)
        out.append(h2("order", "Merge order") + '<div class="flow">%s</div>%s' % (steps, legend))
    else:
        out.append(h2("order", "Merge order")
                   + none_recorded("no merge order in the task file and no summary/prs.json."))

    if figures:
        key = ('<div class="key"><i class="k-new"></i>new in this change<i class="k-gone"></i>removed'
               '<i class="k-dim"></i>unchanged</div>' if key_classes & KEY_CLASSES else "")
        out.append(h2("how", "How it works") + '<div class="diagrams">%s%s</div>' % ("".join(figures), key))

    if rows:
        cards = [] if prs is not None else ['<p class="muted">No summary/prs.json: state and descriptions unknown.</p>']
        for i, r in enumerate(rows, 1):
            checks = r["g"].get("checks", [])
            chips = [chip("state", r["state"])] + [chip(c.get("state", "todo"), c["label"], c.get("note", ""))
                                                    for c in checks]
            gate = "; ".join(c["note"] for c in checks if c.get("note") and c.get("state", "todo") != "ok")
            if r["url"].startswith("https://"):
                link = ' · <a href="%s">open on GitHub</a>' % esc(r["url"])
            else:
                link = ' · %s' % esc(r["url"]) if r["url"] else ""
            cards.append(
                '<details class="pr %s" id="%s"><summary><span class="top"><span class="num">%d · #%d</span>'
                '<span class="title">%s</span></span><div class="meta">%s</div>%s</summary>'
                '<div class="body"><p class="who">%s%s · <code>%s</code></p>%s</div></details>'
                % (r["kind"], esc(r["id"]), i, r["number"], esc(r["short"]), "".join(chips),
                   '<div class="gate">%s</div>' % esc(gate) if gate else "",
                   esc(r["title"]), link, esc(r["head"]), md(r["description"]) if r["description"] else ""))
        out.append(h2("prs", "PRs") + "".join(cards))

    if diffs:
        diff_cards = []
        for i, (d, body) in enumerate(diffs):
            adds, dels = diff_counts(body)
            diff_cards.append('<details class="pr"%s><summary><span class="top"><span class="title">%s</span></span>'
                         '<div class="meta">%s%s%s</div></summary><div class="body">%s%s</div></details>'
                         % (" open" if i == 0 else "", esc(d["title"]), chip("state", "#" + d["pr"]),
                            chip("ok", "+%d" % adds), chip("bad", "−%d" % dels),
                            '<p class="who">%s</p>' % esc(d["note"]) if d.get("note") else "", render_diff(body)))
        out.append(h2("diffs", "Diffs") + "".join(diff_cards))

    if wsteps:
        vs = []
        for s in wsteps:
            rs = run_steps.get(s["id"]) or {}
            o = rs.get("outcome") or "not-run"
            who = "agent" if ran_by_agent(rs) else "Jet"
            if stale and o != "not-run":
                oc = chip("warn", "stale", "%s in revision %d" % (o.replace("-", " "), run_rev))
            else:
                oc = chip(OUTCOME_STATE.get(o, "todo"), o.replace("-", " "))
            dl = []
            for key, label, code in (("command", "Command", True), ("instruction", "Instruction", False),
                                     ("why", "Checks", False), ("expected", "Expected", False)):
                if _str(s.get(key)) and s[key]:
                    dl.append("<dt>%s</dt><dd>%s</dd>" % (label, "<code>%s</code>" % esc(s[key]) if code else esc(s[key])))
            if _str(rs.get("output")) and rs["output"]:
                dl.append('<dt>Output</dt><dd><pre class="out">%s</pre></dd>' % esc(rs["output"]))
            vs.append('<div><div class="row"><b>%s</b><span>%s</span><span class="who">%s</span>%s</div>%s</div>'
                      % (esc(s["id"]), esc(s.get("title", "")), who, oc,
                         '<dl class="detail">%s</dl>' % "".join(dl) if dl else ""))
        out.append(h2("verify", "Verification") + '<div class="list steps">%s</div>' % "".join(vs))

    groups = []
    for outcome, heading, state in OUTCOME_GROUPS:
        fr = "".join('<div class="row">%s%s<span class="ref"><code>%s</code>%s</span></div>'
                     % (chip(state, outcome.replace("-", " ")), md(txt, "md", inline=True), esc(ref),
                        " · %s" % esc(cites) if cites else "")
                     for oc, ref, txt, cites, _ in findings if oc == outcome)
        if fr:
            groups.append('<h3>%s</h3><div class="list">%s</div>' % (heading, fr))
    out.append(h2("findings", "Findings")
               + ("".join(groups) or none_recorded("no findings under ## Findings in the task file.")))

    linked = [n for n in notes if n[3]]
    plain = [n for n in notes if not n[3]]
    parts = []
    if linked:
        parts.append('<h3>Parked to their own task</h3><div class="cards">%s</div>' % "".join(
            '<div class="card"><h3>%s</h3><div class="task">→ <code>%s</code></div>%s</div>'
            % (md(t, "md", inline=True), esc(task), md(b) if b else "") for _, t, b, task in linked))
    if plain:
        parts.append('<h3>Notes carried on this task <small class="who">(%d, click to read)</small></h3>' % len(plain))
        parts += ['<details class="note"><summary><span class="date">%s</span>%s</summary>%s</details>'
                  % (esc(date), md(t, "md", inline=True), md(b) if b else "") for date, t, b, _ in plain]
    out.append(h2("followups", "Follow-ups and notes")
               + ("".join(parts) or none_recorded("no open-items in the dossier.")))

    if chain is None:
        ids_html = none_recorded(no_chain)
    elif not chain["requirements"]:
        ids_html = none_recorded("the plan carries no R-IDs.")
    else:
        trs = []
        for r in chain["requirements"]:
            proof = r["tests"] + r["steps"]
            if proof:
                tested = chip("ok", ", ".join(proof))
            elif r["gap"]:
                tested = chip("warn", "accepted gap", r["gap_reason"] or "")
            else:
                tested = chip("todo", "no test")
            n = len(r["findings"])
            trs.append("<tr><td><b>%s</b></td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>" % (
                esc(r["id"]), chip("ok", ", ".join(r["design"]) or "in plan"),
                chip("ok", ", ".join(r["units"])) if r["units"] else chip("todo", "not built"), tested,
                chip("ok", "%d finding%s" % (n, "" if n == 1 else "s"), ", ".join(r["findings"])) if n
                else chip("todo", "no finding")))
        ids_html = ('<table class="slim ids"><tr><th>Requirement</th><th>Planned</th><th>Built</th><th>Tested</th>'
                    "<th>Reviewed</th></tr>%s</table>" % "".join(trs))
        problems = chain["broken"] + chain["warnings"]
        if problems:
            ids_html += ('<p class="muted">Broken links the stage check refuses on, and warnings:</p><ul>%s</ul>'
                         % "".join("<li>%s</li>" % esc(b) for b in problems))
    out.append(h2("ids", "Requirements: planned, built, tested, reviewed") + ids_html)

    if plan_changes:
        pc = "".join("<tr><td>%s</td><td>%s</td><td>%s</td></tr>" % tuple(esc(x) for x in row) for row in plan_changes)
        pc_html = '<table class="slim"><tr><th>When</th><th>What changed</th><th>IDs</th></tr>%s</table>' % pc
    else:
        pc_html = none_recorded("no plan changes after approval.")
    out.append(h2("plan-changes", "Plan changes after approval") + pc_html)

    if friction:
        fn = "".join('<div class="card"><p><span class="stage">%s</span> <span class="who">%s</span></p><h3>%s</h3>%s</div>'
                     % (esc(st), show_time(tm_) if tm_ else "", md(ttl, "md", inline=True), md(body) if body else "")
                     for tm_, st, ttl, body, _ in friction)
        friction_html = '<div class="cards">%s</div>' % fn
    else:
        friction_html = none_recorded("no friction notes in the dossier.")
    out.append(h2("friction", "Friction notes") + friction_html)

    if built:
        bt = "".join("<tr><td>%s</td><td><code>%s</code></td><td>%s</td><td>%s</td></tr>"
                     % (esc(u), esc(c), esc(t), esc(r)) for u, c, t, r in built)
        built_html = ('<details class="fold"><summary>%d units built, one commit each</summary>'
                      '<table class="slim">%s</table></details>' % (len(built), bt))
    else:
        built_html = none_recorded("no units under ## Built in the task file.")
    if defaults:
        df = "".join('<div class="card"><h3>%s</h3>%s</div>' % (esc(t), "".join("<p>%s</p>" % esc(l) for l in ls))
                     for t, ls in defaults)
        defaults_html = ('<details class="fold" id="defaults"><summary>%d defaults taken without asking</summary>'
                         '<div class="cards">%s</div></details>' % (len(defaults), df))
    else:
        defaults_html = '<div id="defaults">%s</div>' % none_recorded("no default decisions in the dossier.")
    out.append(h2("built", "Built and defaults") + built_html + defaults_html)

    if unread:
        out.append(h2("unread", "Could not read") + render_unread(unread))

    side = ['<button class="tog tog-in" aria-label="Hide sidebar">⟨</button>', "<h4>On this page</h4>"]
    side += ['<a href="#%s">%s</a>' % (i, esc(h)) for i, h in nav]
    if rows:
        side.append("<h4>PRs in merge order</h4>")
        side += ['<a href="#%s"><small>%d</small><span><b class="%s" style="color:var(--c)">#%d</b> %s</span></a>'
                 % (esc(r["id"]), i, r["kind"], r["number"], esc(r["short"])) for i, r in enumerate(rows, 1)]

    scripts = list(SCRIPTS) + ([MERMAID] if mermaid else [])
    page = ('<!doctype html>\n<html lang="en"><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1">'
            "<title>Execution summary: %s</title>"
            '<meta name="claude:search" content="The execution summary of one lane run: what needs a decision, '
            "the merge order with its gates, each PR as a collapsible card with check chips and its rendered "
            'description, diagrams, diffs, the verification steps, findings and follow-ups.">'
            "<style>%s</style>%s</head><body>\n"
            '<button class="tog tog-out" aria-label="Show sidebar">☰</button>'
            "<aside>%s</aside>\n<main>%s</main>\n<script>%s</script></body></html>\n"
            % (esc(title), CSS, "".join('<script defer src="%s"></script>' % s for s in scripts),
               "".join(side), "".join(out), JS))
    return dossier, page, unread


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) != 1:
        print("usage: execution-summary.py <task-file>", file=sys.stderr)
        return 2
    dossier, page, unread = build_page(argv[0])
    for label, line in unread:
        print("execution-summary.py: could not read (%s): %s" % (label, line), file=sys.stderr)
    os.makedirs(dossier, exist_ok=True)
    out = os.path.join(dossier, "execution-summary.html")
    with open(out, "w", encoding="utf-8") as f:
        f.write(page)
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
