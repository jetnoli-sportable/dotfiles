#!/usr/bin/env python3
"""execution-summary.py - turns a task's records into its execution summary page.

Usage: execution-summary.py <task-file>

Reads the task file (## Built, ## Findings, ## Merge order), the dossier's
decisions/ (defaults), open-items/ (follow-ups and notes), summary/prs.json, the
optional summary/glance.json (headline, needs, per-PR chips, diagrams, diffs) and
the optional verify/verify.json, and writes <dossier>/execution-summary.html. The
dossier is <task dir>/dossiers/<task stem>. Record formats are in the track
skill's references/records.md.

Python 3, standard library only. The generator makes no network call. The page
loads marked, DOMPurify and Mermaid from cdnjs to render Markdown and diagrams,
and shows their source as plain text when they don't load. The page holds no
timestamp of "now", so the same records always give the same bytes.
"""
import html
import json
import os
import re
import sys

OUTCOMES = ("fixed", "fixed-now", "parked")
CHECK_STATES = ("ok", "warn", "bad", "todo")
STATE_ICON = {"ok": "✓", "warn": "!", "bad": "×", "todo": "○"}
OUTCOME_STATE = {"passed": "ok", "failed": "bad", "skipped": "warn", "not-run": "todo"}
REPO_COLOURS = 6
AGENT_RUN_NOTE = "run by the agent"

ROW_RE = re.compile(r"^- ([^|]+?) \| ([^|]+?) \| (\S.*)$")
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


def parse_rows(lines, label, unread, accept=None):
    """Rows `- a | b | c` of a section; `accept` filters on the first column.
    Lines that are not rows (or are refused) go to `unread` under `label`."""
    rows = []
    for line in lines:
        if not line.strip():
            continue
        m = ROW_RE.match(line)
        if m and (accept is None or m.group(1).strip() in accept):
            rows.append(tuple(g.strip() for g in m.groups()))
        else:
            unread.append((label, line))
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
    """Yield the body lines (front matter stripped) of each record file in a directory, by file name."""
    try:
        names = sorted(n for n in os.listdir(dirpath) if n.endswith(".md"))
    except OSError:
        return
    for n in names:
        text = read_text(os.path.join(dirpath, n))
        if text is not None:
            yield strip_frontmatter(text)


def parse_defaults(dossier):
    out = []
    for body in read_records(os.path.join(dossier, "decisions")):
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
    d = os.path.join(dossier, "open-items")
    try:
        names = sorted(n for n in os.listdir(d) if n.endswith(".md"))
    except OSError:
        return out
    for n in names:
        lines = strip_frontmatter(read_text(os.path.join(d, n)) or "")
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

    def row(number, head, title, p):
        return dict(number=number, head=head, title=title, base=p.get("base") or "",
                    state=p.get("state") or "unknown", url=p.get("url") or "",
                    description=p.get("description") or "")

    rows, seen = [], set()
    for num, head, title in order:
        p = by_num.get(num, {})
        rows.append(row(num, p.get("head") or head, p.get("title") or title, p))
        seen.add(num)
    for p in prs or []:
        if p.get("number") in seen:
            continue
        rows.append(row(p.get("number"), p.get("head") or "", p.get("title") or "", p))
    return rows


def _str(v):
    return isinstance(v, str)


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
    for key, need in (("diagrams", ("title", "mermaid")), ("diffs", ("title", "pr", "path"))):
        items = g.get(key, [])
        if not isinstance(items, list):
            return "%s is not a list" % key
        for it in items:
            if not (isinstance(it, dict) and all(_str(it.get(k)) for k in need)):
                return "%s must be a list of {%s}" % (key, ", ".join(need))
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
    steps = (v.get("walkthrough") or {}).get("steps", [])
    if not isinstance(steps, list) or not all(isinstance(s, dict) and _str(s.get("id")) for s in steps):
        return "walkthrough.steps must be a list of {id, title}"
    if not isinstance((v.get("run") or {}).get("steps", {}), dict):
        return "run.steps is not an object"
    return None


def read_diff(dossier, rel, unread):
    """The diff text at summary/<rel>, which must resolve inside summary/diffs/."""
    root = os.path.realpath(os.path.join(dossier, "summary", "diffs"))
    path = os.path.realpath(os.path.join(dossier, "summary", rel))
    if not path.startswith(root + os.sep):
        unread.append(("Summary", "glance.json diff path outside summary/diffs/: %s" % rel))
        return None
    text = read_text(path)
    if text is None:
        unread.append(("Summary", "glance.json diff not found: %s" % rel))
    return text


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
pre.diff{font:13.5px/1.5 ui-monospace,SFMono-Regular,Menlo,monospace;background:var(--bg);border:1px solid var(--line);padding:10px 0;overflow-x:auto}
pre.diff span{display:block;padding:0 14px;white-space:pre}
pre.diff .a{background:color-mix(in srgb,var(--ok) 14%,transparent)}pre.diff .d{background:color-mix(in srgb,var(--bad) 14%,transparent)}
pre.diff .h{color:var(--accent);background:color-mix(in srgb,var(--accent) 8%,transparent);margin:6px 0}
.muted{color:var(--muted)}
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
document.querySelectorAll('aside a').forEach(a=>a.addEventListener('click',()=>{
  const t=document.querySelector(a.getAttribute('href'));if(t&&t.tagName==='DETAILS')t.open=true;
  if(narrow())root.classList.add('closed');}));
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


def render_diff(text):
    out = []
    for l in text.splitlines():
        if l.startswith(("diff --git", "index ", "--- ", "+++ ")):
            continue
        cls = "h" if l.startswith("@@") else "a" if l.startswith("+") else "d" if l.startswith("-") else "c"
        out.append('<span class="%s">%s</span>' % (cls, esc(l) or " "))
    return '<pre class="diff">%s</pre>' % "".join(out)


def diff_counts(text):
    lines = text.splitlines()
    adds = sum(1 for l in lines if l.startswith("+") and not l.startswith("+++"))
    dels = sum(1 for l in lines if l.startswith("-") and not l.startswith("---"))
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
    built = parse_rows(secs.get("Built", []), "Built", unread)
    findings = parse_rows(secs.get("Findings", []), "Findings", unread, OUTCOMES)
    order = parse_merge_order(secs.get("Merge order", []), unread)
    prs, prs_err = load_prs(dossier)
    if prs_err:
        unread.append(("Summary", prs_err))
    rows = merge_prs(order, prs)
    glance = load_json_record(dossier, "summary/glance.json", unread, glance_shape_error) or {}
    gprs = glance.get("prs", {})
    verify = load_json_record(dossier, "verify/verify.json", unread, verify_shape_error) or {}
    notes = read_notes(dossier)
    defaults = parse_defaults(dossier)
    fm = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    stage = (re.search(r"^stage:\s*(\S+)", fm.group(1), re.M) if fm else None)
    stage = stage.group(1) if stage else ""
    m = re.search(r"^# (.+)$", text, re.M)
    title = m.group(1).strip() if m else stem

    repos = []
    for r in rows:
        r["repo"] = repo_of(r["url"])
        if r["repo"] not in repos:
            repos.append(r["repo"])
        r["kind"] = "r%d" % (repos.index(r["repo"]) % REPO_COLOURS)
        r["g"] = gprs.get(str(r["number"]), {})
        r["short"] = r["g"].get("short") or r["title"]

    diffs = []
    for d in glance.get("diffs", []):
        body = read_diff(dossier, d["path"], unread)
        if body is not None:
            diffs.append((d, body))

    wsteps = (verify.get("walkthrough") or {}).get("steps", [])
    run_steps = (verify.get("run") or {}).get("steps", {})

    out, nav = [], []

    def h2(sid, heading, extra=""):
        nav.append((sid, heading))
        return '<h2 id="%s"%s>%s</h2>' % (sid, extra, esc(heading))

    # header and needs
    out.append('<header>%s<h1>%s</h1>%s</header>'
               % ('<span class="stage">%s</span>' % esc(stage.replace("-", " ")) if stage else "", esc(title),
                  md(glance["headline"], "lede") if glance.get("headline") else ""))
    if glance.get("needs"):
        items = "".join("<li><b>%s</b>%s</li>" % (esc(n["label"]), md(n["text"], "md", inline=True))
                        for n in glance["needs"])
        out.append('<section class="needs">%s<ol>%s</ol></section>' % (h2("needs", "Needs you"), items))

    # tiles
    fixed = sum(1 for f in findings if f[0] != "parked")
    parked = sum(1 for f in findings if f[0] == "parked")
    named = [p for p in repos if p]
    tiles = [(len(rows), "PRs across %d repos" % len(named) if len(named) > 1 else "PRs"),
             (len(built), "units built"), (fixed, "findings fixed"), (parked, "findings parked")]
    if wsteps:
        passed = sum(1 for s in wsteps if (run_steps.get(s["id"]) or {}).get("outcome") == "passed")
        tiles.append(("%d/%d" % (passed, len(wsteps)), "checks passed"))
    out.append('<div class="tiles">%s</div>' % "".join(
        '<div class="tile"><b>%s</b><span>%s</span></div>' % (esc(a), esc(b)) for a, b in tiles))

    # merge order
    if rows:
        steps = "".join(
            '<a class="step %s" href="#pr-%s"><span class="n">%d</span> <span class="r">%s #%s</span>'
            '<div class="t">%s</div>%s</a>'
            % (r["kind"], r["number"], i, esc(r["repo"]), r["number"], esc(r["short"]),
               '<div class="g">%s</div>' % esc(r["g"]["gate"]) if r["g"].get("gate") else "")
            for i, r in enumerate(rows, 1))
        legend = ""
        if named:
            parts = []
            for repo in named:
                bases = []
                for r in rows:
                    if r["repo"] == repo and r["base"] and r["base"] not in bases:
                        bases.append(r["base"])
                parts.append('<i class="r%d"></i>%s%s' % (repos.index(repo) % REPO_COLOURS, esc(repo),
                                                          ", into %s" % esc(", ".join(bases)) if bases else ""))
            legend = '<div class="legend">%s</div>' % "".join(parts)
        out.append(h2("order", "Merge order") + '<div class="flow">%s</div>%s' % (steps, legend))
    else:
        out.append(h2("order", "Merge order")
                   + none_recorded("no merge order in the task file and no summary/prs.json."))

    # diagrams
    if glance.get("diagrams"):
        figs = "".join(
            '<figure class="dg"><figcaption><b>%s</b>%s</figcaption><pre class="mermaid">%s</pre></figure>'
            % (esc(dg["title"]), md(dg["caption"], "md cap") if dg.get("caption") else "", esc(dg["mermaid"]))
            for dg in glance["diagrams"])
        out.append(h2("how", "How it works") + '<div class="diagrams">%s</div>' % figs)

    # PRs
    if rows:
        cards = [] if prs is not None else ['<p class="muted">No summary/prs.json: state and descriptions unknown.</p>']
        for i, r in enumerate(rows, 1):
            checks = r["g"].get("checks", [])
            chips = [chip("state", r["state"])] + [chip(c.get("state", "todo"), c["label"], c.get("note", ""))
                                                    for c in checks]
            gate = "; ".join(c["note"] for c in checks if c.get("note") and c.get("state", "todo") != "ok")
            link = ' · <a href="%s">open on GitHub</a>' % esc(r["url"]) if r["url"] else ""
            cards.append(
                '<details class="pr %s" id="pr-%s"><summary><span class="top"><span class="num">%d · #%s</span>'
                '<span class="title">%s</span></span><div class="meta">%s</div>%s</summary>'
                '<div class="body"><p class="who">%s%s · <code>%s</code></p>%s</div></details>'
                % (r["kind"], r["number"], i, r["number"], esc(r["short"]), "".join(chips),
                   '<div class="gate">%s</div>' % esc(gate) if gate else "",
                   esc(r["title"]), link, esc(r["head"]), md(r["description"]) if r["description"] else ""))
        out.append(h2("prs", "PRs") + "".join(cards))

    # diffs
    if diffs:
        cards = []
        for i, (d, body) in enumerate(diffs):
            adds, dels = diff_counts(body)
            cards.append('<details class="pr"%s><summary><span class="top"><span class="title">%s</span></span>'
                         '<div class="meta">%s%s%s</div></summary><div class="body">%s%s</div></details>'
                         % (" open" if i == 0 else "", esc(d["title"]), chip("state", "#" + d["pr"]),
                            chip("ok", "+%d" % adds), chip("bad", "−%d" % dels),
                            '<p class="who">%s</p>' % esc(d["note"]) if d.get("note") else "", render_diff(body)))
        out.append(h2("diffs", "Diffs") + "".join(cards))

    # verification
    if wsteps:
        vs = []
        for s in wsteps:
            rs = run_steps.get(s["id"]) or {}
            o = rs.get("outcome") or "not-run"
            who = "agent" if rs.get("note") == AGENT_RUN_NOTE else "Jet"
            vs.append('<div class="row"><b>%s</b><span>%s</span><span class="who">%s</span>%s</div>'
                      % (esc(s["id"]), esc(s.get("title", "")), who, chip(OUTCOME_STATE.get(o, "todo"), o.replace("-", " "))))
        out.append(h2("verify", "Verification") + '<div class="list steps">%s</div>' % "".join(vs))

    # findings
    fr = "".join('<div class="row">%s%s<span class="ref"><code>%s</code></span></div>'
                 % (chip("warn" if oc == "parked" else "ok", oc.replace("-", " ")), md(txt, "md", inline=True), esc(ref))
                 for oc, ref, txt in findings)
    out.append(h2("findings", "Findings")
               + ('<div class="list">%s</div>' % fr if fr else none_recorded("no findings under ## Findings in the task file.")))

    # follow-ups and notes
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

    # built and defaults, folded
    if built:
        bt = "".join("<tr><td>%s</td><td><code>%s</code></td><td>%s</td></tr>" % (esc(u), esc(c), esc(t))
                     for u, c, t in built)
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
        side += ['<a href="#pr-%s"><small>%d</small><span><b class="%s" style="color:var(--c)">#%s</b> %s</span></a>'
                 % (r["number"], i, r["kind"], r["number"], esc(r["short"])) for i, r in enumerate(rows, 1)]

    scripts = list(SCRIPTS) + ([MERMAID] if glance.get("diagrams") else [])
    page = ('<!doctype html>\n<html lang="en"><head><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1">'
            "<title>Execution summary: %s</title>"
            '<meta name="claude:search" content="The execution summary of one lane run: what needs a decision, '
            "the merge order with its gates, each PR as a collapsible card with check chips and its rendered "
            'description, diagrams, diffs, the verification steps, findings and follow-ups.">'
            "<style>%s</style>%s</head><body>\n"
            '<button class="tog tog-out" aria-label="Show sidebar">☰</button>'
            "<aside>%s</aside>\n<main>%s</main>\n<script>%s</script></body></html>\n"
            % (esc(title), CSS, "".join('<script src="%s"></script>' % s for s in scripts),
               "".join(side), "".join(out), JS))
    return dossier, page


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
