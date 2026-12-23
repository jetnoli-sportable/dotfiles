#!/usr/bin/env python3
"""id-chain.py - the ID chain of a Full task: design ID -> requirement -> test -> built unit.

Usage: id-chain.py [--check | --stamp] [--repo <dir>] <task-file>

Reads the task file's `plan:` field and its `## Built` and `## Findings` records,
the plan's `### Requirements` and `### Plan changes`, the dossier's
design-record.md and verify/verify.json. The dossier is
<task dir>/dossiers/<task stem>. Formats are in the track skill's
references/ (short-records.md, records.md).

The plan path is relative to the repo. The repo is --repo when given, else
$CODE_DIR/<repo>/<worktree> (CODE_DIR defaults to ~/code) when the task has a
worktree that exists, else $CODE_DIR/<repo>. An absolute `plan:` is used as is.

Modes:
  (default)  print the chain as JSON, one row per requirement; exit 0.
  --check    print one line per broken link to stdout; exit 1 if any, else 0.
  --stamp    record the plan's hash and its count of `### Plan changes` lines in
             <dossier>/plan-approved.json; run it when the plan is approved.
             The hash leaves out the Verification section /verify-plan renders
             between its markers, so re-rendering it at `summary` is no change.

In every mode but --stamp, a plan that changed since the stamp with no new
`### Plan changes` line prints a warning to stderr; it never changes the exit
code. Exit 2: the task file or the plan can't be read, or the task has no plan.

Python 3, standard library only.
"""
import hashlib
import json
import os
import re
import sys

REQ_RE = re.compile(r"^- (R\d+)\.\s")
DESIGN_DEF_RE = re.compile(r"^- (D[DIA]\d+)\.\s")
DESIGN_REF_RE = re.compile(r"\bD[DIA]\d+\b")
R_LIST_RE = re.compile(r"^R\d+(\s*,\s*R\d+)*$")
UNIT_RE = re.compile(r"^U\d+$")
COMMIT_RE = re.compile(r"^([0-9a-f]{7,40}|-)$")
REFLESS = ("fixed", "known-gap", "flagged-fix", "flagged-choice")
STAMP = "plan-approved.json"


def die(msg):
    print(f"id-chain: {msg}", file=sys.stderr)
    sys.exit(2)


def read_text(path):
    try:
        with open(path, encoding="utf-8") as f:
            return f.read()
    except OSError:
        return None


def frontmatter(text):
    lines = text.splitlines()
    out = {}
    if not lines or lines[0] != "---":
        return out
    for line in lines[1:]:
        if line == "---":
            break
        k, sep, v = line.partition(":")
        if sep:
            out[k.strip()] = v.strip()
    return out


def heading_section(text, heading, level):
    """Lines under `<level> <heading>` up to the next heading of that level or higher."""
    out, inside = [], False
    for line in text.splitlines():
        m = re.match(r"^(#+) (.+?)\s*$", line)
        if m and len(m.group(1)) <= level:
            inside = len(m.group(1)) == level and m.group(2) == heading
            continue
        if inside:
            out.append(line)
    return out


def fields(line):
    """A `- a | b | c` record line split on ` | `, or None."""
    if not line.startswith("- "):
        return None
    return [f.strip() for f in line[2:].split(" | ")]


def finding_fields(line):
    """fields() of a `## Findings` line, always with the ref second. Lines used to
    carry a commit id or `-` there; the REFLESS outcomes no longer do and get ""."""
    f = fields(line)
    if f and len(f) > 1 and f[0] in REFLESS and not COMMIT_RE.match(f[1]):
        f.insert(1, "")
    return f


def cited_rids(field):
    return [r.strip() for r in field.split(",")] if R_LIST_RE.match(field) else []


def parse_requirements(plan):
    """({R-ID: requirement text with its indented continuation lines}, [R-IDs
    defined more than once]), in plan order. A repeat keeps the first text: a
    later one must not overwrite it and hide its broken links."""
    reqs, dups, cur = {}, [], None
    for line in heading_section(plan, "Requirements", 3):
        m = REQ_RE.match(line)
        if m:
            cur = m.group(1)
            if cur in reqs:
                if cur not in dups:
                    dups.append(cur)
                cur = None
                continue
            reqs[cur] = line
        elif cur and line.startswith((" ", "\t")) and line.strip():
            reqs[cur] += "\n" + line
        else:
            cur = None
    return reqs, dups


VERIFY_BEGIN, VERIFY_END = "<!-- verify-plan:begin -->", "<!-- verify-plan:end -->"


def without_rendered_verification(plan):
    """The plan with the block verify-plan.py renders (markers included) cut out."""
    a = plan.find(VERIFY_BEGIN)
    b = plan.find(VERIFY_END, a + 1) if a >= 0 else -1
    return plan if b < 0 else plan[:a] + plan[b + len(VERIFY_END):]


def plan_change_lines(plan):
    return sum(1 for line in heading_section(plan, "Plan changes", 3) if line.startswith("- "))


def parse_built(lines):
    """{unit id: [R-IDs]}; a line without a last field of R-IDs cites nothing."""
    units = {}
    for line in lines:
        f = fields(line)
        if not f or len(f) < 3:
            continue
        rids = cited_rids(f[-1]) if len(f) >= 4 else []
        units.setdefault(f[0], [])
        units[f[0]] += [r for r in rids if r not in units[f[0]]]
    return units


def parse_findings(lines):
    """[(ref, or the finding's text without one, [cited R-IDs or unit ids])]; a v1 line cites nothing."""
    out = []
    for line in lines:
        f = finding_fields(line)
        if not f or len(f) < 3:
            continue
        cites = []
        if len(f) >= 4:
            last = f[-1]
            cites = [last] if UNIT_RE.match(last) else cited_rids(last)
        out.append((f[1] or f[2], cites))
    return out


def task_sections(text):
    out, cur = {}, None
    for line in text.splitlines():
        m = re.match(r"^## (.+?)\s*$", line)
        if m:
            cur = m.group(1)
            out.setdefault(cur, [])
        elif cur is not None:
            out[cur].append(line)
    return out


def resolve_plan(task_path, fm, repo_arg):
    plan = fm.get("plan", "")
    if not plan:
        die(f"{task_path} has no plan: field")
    if os.path.isabs(plan):
        return plan
    if repo_arg:
        base = repo_arg
    else:
        code = os.environ.get("CODE_DIR") or os.path.expanduser("~/code")
        base = os.path.join(code, fm.get("repo", ""))
        wt = fm.get("worktree", "")
        if wt and os.path.isdir(os.path.join(base, wt)):
            base = os.path.join(base, wt)
    return os.path.join(base, plan)


def main(argv):
    mode, repo_arg, task_path = "data", None, None
    args = list(argv)
    while args:
        a = args.pop(0)
        if a in ("--check", "--stamp"):
            mode = a[2:]
        elif a == "--repo" and args:
            repo_arg = args.pop(0)
        elif a.startswith("-") or task_path:
            die(f"usage: id-chain.py [--check | --stamp] [--repo <dir>] <task-file> (got {a})")
        else:
            task_path = a
    if not task_path:
        die("usage: id-chain.py [--check | --stamp] [--repo <dir>] <task-file>")

    task = read_text(task_path)
    if task is None:
        die(f"can't read {task_path}")
    fm = frontmatter(task)
    stem = os.path.splitext(os.path.basename(task_path))[0]
    dossier = os.path.join(os.path.dirname(os.path.abspath(task_path)), "dossiers", stem)
    plan_path = resolve_plan(task_path, fm, repo_arg)
    plan = read_text(plan_path)
    if plan is None:
        die(f"can't read the plan {plan_path}")
    plan_hash = hashlib.sha256(without_rendered_verification(plan).encode("utf-8")).hexdigest()
    changes = plan_change_lines(plan)
    stamp_path = os.path.join(dossier, STAMP)

    if mode == "stamp":
        os.makedirs(dossier, exist_ok=True)
        with open(stamp_path, "w", encoding="utf-8") as f:
            json.dump({"sha256": plan_hash, "plan_changes": changes}, f, indent=2)
            f.write("\n")
        return 0

    warnings = []
    try:
        stamp = json.loads(read_text(stamp_path) or "null")
    except ValueError:
        stamp = None
    if isinstance(stamp, dict) and stamp.get("sha256") != plan_hash \
            and changes <= int(stamp.get("plan_changes") or 0):
        warnings.append("plan changed after plan-approved with no new line under ### Plan changes")

    design_path = os.path.join(dossier, "design-record.md")
    design_text = read_text(design_path) or ""
    defined = {m.group(1) for m in map(DESIGN_DEF_RE.match, design_text.splitlines()) if m}

    try:
        verify = json.loads(read_text(os.path.join(dossier, "verify", "verify.json")) or "{}")
    except ValueError:
        verify = {}
    if not isinstance(verify, dict):
        verify = {}

    def cited_by(items):
        out = {}
        for it in items if isinstance(items, list) else []:
            if isinstance(it, dict) and isinstance(it.get("requirements"), list):
                for r in it["requirements"]:
                    out.setdefault(r, []).append(it.get("id"))
        return out

    tests = cited_by(verify.get("tests"))
    walk = verify.get("walkthrough")
    steps = cited_by(walk.get("steps") if isinstance(walk, dict) else None)
    gaps = {}
    for r in verify.get("requirements") or []:
        if isinstance(r, dict) and isinstance(r.get("accepted_gap"), str) and r["accepted_gap"].strip():
            gaps[r.get("id")] = r["accepted_gap"].strip()

    secs = task_sections(task)
    units = parse_built(secs.get("Built", []))
    findings = parse_findings(secs.get("Findings", []))
    reqs, dup_rids = parse_requirements(plan)

    broken, rows = [], []
    if not reqs:
        broken.append("plan carries no IDs")
    broken += [f"{rid} is defined twice" for rid in dup_rids]
    for rid, text in reqs.items():
        design = list(dict.fromkeys(DESIGN_REF_RE.findall(text)))
        unit_ids = [u for u, rs in units.items() if rid in rs]
        row = {
            "id": rid,
            "design": design,
            "tests": tests.get(rid, []),
            "steps": steps.get(rid, []),
            "units": unit_ids,
            "findings": [ref for ref, cites in findings if rid in cites or set(cites) & set(unit_ids)],
            "gap": not tests.get(rid) and not steps.get(rid) and rid in gaps,
            "gap_reason": gaps.get(rid),
        }
        rows.append(row)
        if not design:
            broken.append(f"{rid} cites no design ID")
        for d in design:
            if d not in defined:
                broken.append(f"{rid} cites {d}, which the design record lacks")
        if not row["tests"] and not row["steps"] and not row["gap"]:
            broken.append(f"{rid} has no test or walkthrough step citing it")
    for u, rs in units.items():
        if not [r for r in rs if r in reqs]:
            broken.append(f"built unit {u} cites no requirement")

    for w in warnings:
        print(f"warning: {w}", file=sys.stderr)
    if mode == "check":
        for b in broken:
            print(b)
        return 1 if broken else 0
    json.dump({
        "task": stem,
        "plan": plan_path,
        "design_record": design_path,
        "requirements": rows,
        "units": [{"id": u, "requirements": rs} for u, rs in units.items()],
        "broken": broken,
        "warnings": warnings,
    }, sys.stdout, indent=2)
    print()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
