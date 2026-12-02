#!/usr/bin/env python3
"""execution-summary.py - turns a task's records into its execution summary page.

Usage: execution-summary.py <task-file>

Reads the task file (## Built, ## Findings, ## Merge order), the dossier's
decisions/ (defaults), open-items/ (follow-ups) and summary/prs.json, and writes
<dossier>/execution-summary.html. The dossier is <task dir>/dossiers/<task stem>.
Record formats are in the track skill's SKILL.md.

Python 3, standard library only, no network. The page holds no timestamp of "now",
so the same records always give the same bytes.
"""
import html
import json
import os
import re
import sys

OUTCOMES = ("fixed", "fixed-now", "parked")
OUTCOME_LABEL = {"fixed": "Fixed", "fixed-now": "Fixed now", "parked": "Parked"}
STATE_CLASS = {"draft": "draft", "open": "open", "merged": "merged", "closed": "closed"}

BUILT_RE = re.compile(r"^- ([^|]+?) \| ([^|]+?) \| (\S.*)$")
FINDING_RE = re.compile(r"^- ([^|]+?) \| ([^|]+?) \| (\S.*)$")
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


def parse_built(lines, unread):
    rows = []
    for line in lines:
        if not line.strip():
            continue
        m = BUILT_RE.match(line)
        if m:
            rows.append(tuple(g.strip() for g in m.groups()))
        else:
            unread.append(("Built", line))
    return rows


def parse_findings(lines, unread):
    rows = []
    for line in lines:
        if not line.strip():
            continue
        m = FINDING_RE.match(line)
        if m and m.group(1).strip() in OUTCOMES:
            rows.append(tuple(g.strip() for g in m.groups()))
        else:
            unread.append(("Findings", line))
    return rows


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
    """Yield (title, body lines) for each record file in a directory, by file name."""
    try:
        names = sorted(n for n in os.listdir(dirpath) if n.endswith(".md"))
    except OSError:
        return
    for n in names:
        text = read_text(os.path.join(dirpath, n))
        if text is not None:
            yield n, strip_frontmatter(text), text


def parse_defaults(dossier):
    out = []
    for _, body, _ in read_records(os.path.join(dossier, "decisions")):
        i = 0
        while i < len(body) and not body[i].strip():
            i += 1
        if i >= len(body) or not body[i].startswith("# "):
            continue
        title = body[i][2:].strip()
        rest = [l for l in body[i + 1:]]
        while rest and not rest[0].strip():
            rest.pop(0)
        if rest and rest[0].strip() == "Default taken.":
            out.append((title, [l for l in rest[1:] if l.strip()]))
    return out


def parse_followups(dossier):
    out = []
    for _, body, _ in read_records(os.path.join(dossier, "open-items")):
        lines = [l for l in body]
        while lines and not lines[0].strip():
            lines.pop(0)
        if not lines:
            continue
        title, task = lines[0].strip(), None
        for l in lines[1:]:
            m = re.match(r"^Task:\s*(\S+)\s*$", l)
            if m:
                task = m.group(1)
        out.append((title, task))
    return out


def load_prs(dossier):
    text = read_text(os.path.join(dossier, "summary", "prs.json"))
    if text is None:
        return None, None
    try:
        data = json.loads(text)
        if not isinstance(data, list):
            raise ValueError("not an array")
        return [p for p in data if isinstance(p, dict)], None
    except ValueError as e:
        return None, "summary/prs.json: %s" % e


def merge_prs(order, prs):
    """PRs in the task file's current order, joined to prs.json by number."""
    by_num = {p.get("number"): p for p in (prs or [])}
    rows, seen = [], set()
    for num, head, title in order:
        p = by_num.get(num, {})
        rows.append(dict(number=num, head=p.get("head") or head, title=p.get("title") or title,
                         state=p.get("state") or "unknown", url=p.get("url") or "",
                         description=p.get("description") or ""))
        seen.add(num)
    for p in prs or []:
        if p.get("number") in seen:
            continue
        rows.append(dict(number=p.get("number"), head=p.get("head") or "", title=p.get("title") or "",
                         state=p.get("state") or "unknown", url=p.get("url") or "",
                         description=p.get("description") or ""))
    return rows


CSS = """
:root{--bg:#14161a;--panel:#1c1f25;--text:#e6e8eb;--muted:#9aa3ad;--line:#2d323a;--accent:#7cb7ff;
--ok:#5fcf8a;--warn:#e6b450;--bad:#ef7b7b}
:root[data-theme="light"]{--bg:#fafbfc;--panel:#fff;--text:#1d2329;--muted:#5d6872;--line:#d8dde3;--accent:#0b62c4;
--ok:#1a7f45;--warn:#8a5a00;--bad:#b3261e}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,sans-serif}
nav{position:sticky;top:0;z-index:5;background:var(--panel);border-bottom:1px solid var(--line);
display:flex;flex-wrap:wrap;gap:6px 18px;padding:10px 24px}
nav a{color:var(--accent);text-decoration:none}
nav a:hover{text-decoration:underline}
main{max-width:1400px;margin:0 auto;padding:8px 24px 64px}
h1{font-size:24px;margin:20px 0 2px}
h2{font-size:18px;margin:32px 0 12px;padding-top:56px;margin-top:-24px;border-bottom:1px solid var(--line)}
.sub,.muted{color:var(--muted)}
.card{background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:12px 16px;margin:10px 0}
.card h3{margin:0 0 6px;font-size:15px}
table{border-collapse:collapse;width:100%}
th,td{text-align:left;padding:6px 10px;border-bottom:1px solid var(--line);vertical-align:top}
th{color:var(--muted);font-weight:600}
code{font:13px ui-monospace,monospace;background:var(--bg);padding:1px 5px;border-radius:4px}
.badge{display:inline-block;padding:1px 9px;border-radius:10px;font-size:12px;border:1px solid var(--line)}
.draft{color:var(--warn)}.open{color:var(--accent)}.merged{color:var(--ok)}.closed{color:var(--bad)}.unknown{color:var(--muted)}
.fixed,.fixed-now{color:var(--ok)}.parked{color:var(--warn)}
.desc{white-space:pre-wrap;margin:8px 0 0;padding:8px 12px;background:var(--bg);border-radius:6px;overflow-wrap:anywhere}
a{color:var(--accent)}
"""


def section(sid, heading, body):
    return '<section><h2 id="%s">%s</h2>\n%s</section>\n' % (sid, esc(heading), body)


def none_recorded(what):
    return '<p class="muted">Nothing recorded: %s</p>\n' % esc(what)


def render_prs(rows, note):
    if not rows:
        return none_recorded("no merge order in the task file and no summary/prs.json.")
    out = [note] if note else []
    for r in rows:
        state = r["state"]
        cls = STATE_CLASS.get(state, "unknown")
        num = "#%s" % r["number"]
        link = '<a href="%s">%s</a>' % (esc(r["url"]), esc(num)) if r["url"] else esc(num)
        desc = '<div class="desc">%s</div>' % esc(r["description"]) if r["description"] else ""
        out.append('<div class="card"><h3>%s %s <span class="badge %s">%s</span></h3>'
                   '<div class="muted">head <code>%s</code></div>%s</div>\n'
                   % (link, esc(r["title"]), cls, esc(state), esc(r["head"]), desc))
    return "".join(out)


def render_built(rows):
    if not rows:
        return none_recorded("no units under ## Built in the task file.")
    body = "".join("<tr><td>%s</td><td><code>%s</code></td><td>%s</td></tr>\n"
                   % (esc(u), esc(c), esc(t)) for u, c, t in rows)
    return "<table><tr><th>Unit</th><th>Commit</th><th>Title</th></tr>\n%s</table>\n" % body


def render_defaults(rows):
    if not rows:
        return none_recorded("no default decisions in the dossier.")
    out = []
    for title, lines in rows:
        out.append('<div class="card"><h3>%s</h3>%s</div>\n'
                   % (esc(title), "".join("<div>%s</div>" % esc(l) for l in lines)))
    return "".join(out)


def render_findings(rows):
    if not rows:
        return none_recorded("no findings under ## Findings in the task file.")
    out = []
    for oc in OUTCOMES:
        group = [r for r in rows if r[0] == oc]
        if not group:
            continue
        body = []
        for _, ref, text in group:
            what = "parked to task <code>%s</code>" % esc(ref) if oc == "parked" else "commit <code>%s</code>" % esc(ref)
            body.append("<tr><td>%s</td><td>%s</td></tr>\n" % (esc(text), what))
        out.append('<h3 class="%s">%s (%d)</h3><table>%s</table>\n' % (oc, esc(OUTCOME_LABEL[oc]), len(group), "".join(body)))
    return "".join(out)


def render_followups(rows):
    if not rows:
        return none_recorded("no open follow-ups in the dossier.")
    body = []
    for title, task in rows:
        link = "<code>%s</code>" % esc(task) if task else '<span class="muted">unlinked</span>'
        body.append("<tr><td>%s</td><td>%s</td></tr>\n" % (esc(title), link))
    return "<table><tr><th>Follow-up</th><th>Task</th></tr>\n%s</table>\n" % "".join(body)


def render_unread(rows):
    body = "".join("<tr><td>%s</td><td><code>%s</code></td></tr>\n" % (esc(w), esc(l)) for w, l in rows)
    return ('<p class="muted">These lines did not match their record format and were skipped.</p>'
            "<table><tr><th>Where</th><th>Line</th></tr>\n%s</table>\n" % body)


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
    findings = parse_findings(secs.get("Findings", []), unread)
    order = parse_merge_order(secs.get("Merge order", []), unread)
    prs, prs_err = load_prs(dossier)
    if prs_err:
        unread.append(("Summary", prs_err))
    note = ""
    if prs is None:
        note = '<p class="muted">No summary/prs.json: state and descriptions unknown.</p>\n'
    m = re.search(r"^# (.+)$", text, re.M)
    title = m.group(1).strip() if m else stem

    parts = [
        ("prs", "PRs in merge order", render_prs(merge_prs(order, prs), note)),
        ("built", "Built per unit", render_built(built)),
        ("defaults", "Defaults applied", render_defaults(parse_defaults(dossier))),
        ("findings", "Findings", render_findings(findings)),
        ("followups", "Follow-ups parked", render_followups(parse_followups(dossier))),
    ]
    if unread:
        parts.append(("unread", "Could not read", render_unread(unread)))
    nav = "".join('<a href="#%s">%s</a>' % (i, esc(h)) for i, h, _ in parts)
    main = "".join(section(i, h, b) for i, h, b in parts)
    return dossier, ('<!doctype html>\n<html lang="en"><head><meta charset="utf-8">'
                     '<meta name="viewport" content="width=device-width,initial-scale=1">'
                     "<title>Execution summary</title><style>%s</style></head><body>\n"
                     "<nav>%s</nav>\n<main><h1>%s</h1><div class=\"sub\"><code>%s</code></div>\n%s</main>\n"
                     "</body></html>\n" % (CSS, nav, esc(title), esc(stem), main))


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if len(argv) != 1:
        print("usage: execution-summary.py <task-file>", file=sys.stderr)
        return 2
    dossier, page = build_page(argv[0])
    os.makedirs(dossier, exist_ok=True)
    out = os.path.join(dossier, "execution-summary.html")
    with open(out, "w", encoding="utf-8") as f:
        f.write(page)
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
