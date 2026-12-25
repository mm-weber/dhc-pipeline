#!/usr/bin/env bash
# lint-live-evidence.sh [--cut] [root]
#
# The live-evidence ledger covers every criterion (task 16.1, Req 7.11).
# docs/live-evidence.md records, for every criterion the requirements name,
# the mechanism that criterion rests on and the one live exercise, natural or
# induced, that showed it working, or the reason none has; this lint holds
# that a criterion cannot arrive without its evidence obligation, and that a
# retired number never gets a row back.
#
# Two inputs, both under the root (default: this repository):
#   .specs/dhc-catalogue-mvp/requirements.md
#                the criteria: inside each `### Requirement N:` section,
#                every line `M. ...` is criterion N.M; numbers have gaps
#                (a retired number is never reused), so a number absent
#                from the file is no criterion
#   docs/live-evidence.md
#                the ledger: every table row whose first cell is a criterion
#                number, six cells each:
#                | criterion | mechanism | status | first live exercise | evidence | induced by |
#
# Holds that every criterion has exactly one row, every row names a criterion
# that exists, every row's status is one of exercised, defect, drill 16.N
# (one or more group-16 tasks, `drill 16.4, 16.5`) or unexercised, and every
# row names its mechanism and carries its evidence or its reason. An
# unexercised row's reason names one of three kinds: 'harms consumers: <why>'
# or 'carried to the successor: <event>', the two reasons Req 7.11 admits at
# the cut (a live exercise harms consumers, or a maintainer's decision
# recorded in triage/LOG.md carries the mechanism to the successor), or
# 'awaiting: <event>', allowed until the track's cut; any other reason, or a
# kind with no text after it, fails by row id. With --cut (run by task 12.1,
# which cuts the successor) every awaiting row fails too, naming its event;
# a row of the other two kinds passes with --cut as without it.
#
# Every exercised or defect row cites, in its evidence cell, at least one
# triage/LOG.md heading (F31, owner 2026-11-28): 'LOG <date>' as the ledger
# writes it, or the forms lint-log-anchors.sh reads ('LOG.md <date>',
# 'LOG.md#<slug>', each with or without 'triage/'). Every such citation is
# resolved by that script's resolver (its resolve mode; 'LOG <date>' is
# handed over as 'LOG.md <date>'); a row with none fails by row id, and a
# citation that resolves to no heading fails by row id, naming it. A heading
# is evidence only inside a dated entry (a '## <date> ...' heading up to the
# next heading of level one or two): a slug that names only the log's title
# or a heading before or between entries ('LOG.md#triage-log') fails by row
# id too. A line inside a fenced code block is no heading here either, by
# lint-log-anchors.sh's fence rule. A resolver that exits non-zero or answers
# fewer lines than it was asked fails the lint, exit 2, naming the resolver.
# A row carried to the successor cites the LOG heading of its decision, and
# that citation is resolved too; a carried row with none fails by row id.
# Drill, 'harms consumers:' and 'awaiting:' rows need none. A third input is
# read for this:
#   triage/LOG.md the headings the citations resolve against
#
# Every failure is reported, not just the first. Exit 1 on any failure, exit
# 2 when any input is missing.
set -euo pipefail
CUT=0
if [ "${1:-}" = "--cut" ]; then CUT=1; shift; fi
[ $# -le 1 ] || { echo "::error::lint-live-evidence: usage: lint-live-evidence.sh [--cut] [root]" >&2; exit 2; }
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"
REQS="$ROOT/.specs/dhc-catalogue-mvp/requirements.md"
LEDGER="$ROOT/docs/live-evidence.md"
[ -f "$LEDGER" ] || { echo "::error::lint-live-evidence: no docs/live-evidence.md under ${ROOT}; nothing to hold against the criteria (Req 7.11)" >&2; exit 2; }
[ -f "$REQS" ] || { echo "::error::lint-live-evidence: no .specs/dhc-catalogue-mvp/requirements.md under ${ROOT}; no criteria to cover (Req 7.11)" >&2; exit 2; }
[ -f "$ROOT/triage/LOG.md" ] || { echo "::error::lint-live-evidence: no triage/LOG.md under ${ROOT}; nothing to resolve the ledger's LOG citations against (Req 7.11)" >&2; exit 2; }
ANCHORS="$(cd "$(dirname "$0")" && pwd)/lint-log-anchors.sh"

python3 - "$REQS" "$LEDGER" "$CUT" "$ROOT" "$ANCHORS" <<'PY'
import re, subprocess, sys

reqs, ledger, cut = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
root, anchors = sys.argv[4], sys.argv[5]
# a LOG citation: 'LOG <date>' (the ledger's form) or the forms lint-log-anchors.sh reads
CITE = re.compile(r"(?<![\w/])(?:triage/)?(?:LOG\.md#[A-Za-z0-9._-]+|LOG(?:\.md)?\s+\d{4}-\d{2}-\d{2})")
REL = "docs/live-evidence.md"
CELLS = 6  # criterion, mechanism, status, first live exercise, evidence, induced by
KINDS = ("harms consumers:", "carried to the successor:", "awaiting:")  # the three kinds of an unexercised reason
STATUS = re.compile(r"^(?:exercised|defect|unexercised|drill 16\.\d{1,2}(?:, 16\.\d{1,2})*)$")

# the criteria: N.M for every `M. ...` line inside a `### Requirement N:` section
criteria = set()
section = None
for line in open(reqs, encoding="utf-8"):
    m = re.match(r"^### Requirement (\d+):", line)
    if m:
        section = int(m.group(1)); continue
    if re.match(r"^#{1,3} ", line):  # another chapter or section closes it; `####` stays inside
        section = None; continue
    m = re.match(r"^(\d+)\. ", line)
    if m and section is not None:
        criteria.add(f"{section}.{int(m.group(1))}")

failures = 0
def error(msg):
    global failures
    failures += 1
    print(f"::error file={REL}::live evidence (Req 7.11): {msg}")

# the rows, in file order: every table row whose first cell is a criterion number
rows = {}  # criterion number -> how many rows carry it
counts = {"exercised": 0, "defect": 0, "drill": 0, "unexercised": 0}
cited = []  # (row, the citation as written) for every exercised, defect or carried row's LOG citation
for line in open(ledger, encoding="utf-8"):
    m = re.match(r"^\| (\d+\.\d+) \|", line)
    if not m:
        continue
    name = m.group(1)
    rows[name] = rows.get(name, 0) + 1
    s = line.strip()
    s = s[1:] if s.startswith("|") else s
    s = s[:-1] if s.endswith("|") else s
    cells = [c.strip() for c in s.split("|")]
    if len(cells) != CELLS:
        error(f"row {name} has {len(cells)} cells, the ledger's rows have {CELLS}"); continue
    _, mechanism, status, _, evidence, _ = cells
    if name not in criteria:
        error(f"row {name} names no criterion in requirements.md")
    if not mechanism:
        error(f"row {name} names no mechanism")
    if STATUS.match(status):
        counts[status.split(" ")[0]] += 1  # `drill 16.4` counts as drill
    else:
        error(f"row {name} status '{status}' is not exercised, defect, drill 16.N or unexercised")
    if status in ("exercised", "defect"):
        found = list(dict.fromkeys(c.rstrip(".") for c in CITE.findall(evidence)))
        if not found:
            error(f"row {name} {status} cites no LOG <date> heading (Req 7.11)")
        cited.extend((name, c) for c in found)
    if not evidence:
        error(f"row {name} carries no evidence or reason")
    elif status == "unexercised":
        kind = next((k for k in KINDS if evidence.startswith(k)), None)
        text = evidence[len(kind):].strip() if kind else ""
        if kind is None:
            error(f"row {name} unexercised reason names none of 'harms consumers: <why>', 'carried to the successor: <event>' or 'awaiting: <event>'")
        elif not text:
            error(f"row {name} reason '{kind}' gives no text after its kind")
        elif cut and kind == "awaiting:":
            error(f"{name} is still awaiting: {text} at the cut (Req 7.11)")
        elif kind == "carried to the successor:":  # its decision is a LOG entry, cited and resolved as an exercised row's is
            found = list(dict.fromkeys(c.rstrip(".") for c in CITE.findall(evidence)))
            if not found:
                error(f"row {name} carried to the successor cites no LOG <date> heading for its decision (Req 7.11)")
            cited.extend((name, c) for c in found)

# the slugs of the headings inside a dated entry: a '## <date> ...' heading and every heading
# below it up to the next heading of level one or two; the slug as lint-log-anchors.sh's gh_slug makes it,
# and a line inside a fenced code block is no heading, by that script's fence rule
dated, entry = set(), False
fence = None  # the backticks or tildes that opened the code block we are in
for line in open(f"{root}/triage/LOG.md", encoding="utf-8"):
    f = re.match(r"^ {0,3}(`{3,}|~{3,})(.*)$", line)
    if fence:
        if f and f.group(1).startswith(fence) and not f.group(2).strip():
            fence = None
        continue
    if f and not (f.group(1).startswith("`") and "`" in f.group(2)):  # a backtick in the info string opens no block
        fence = f.group(1)
        continue
    m = re.match(r"^(#{1,6})\s+(.*\S)\s*$", line)
    if not m:
        continue
    text = m.group(2)
    if len(m.group(1)) <= 2:
        entry = len(m.group(1)) == 2 and re.match(r"^\d{4}-\d{2}-\d{2}\b", text) is not None
    if entry:
        dated.add(re.sub(r"[^\w\- ]", "", text.strip().lower()).replace(" ", "-"))

# every citation, through lint-log-anchors.sh's resolver ('LOG <date>' handed over as 'LOG.md <date>')
if cited:
    asked = [re.sub(r"^((?:triage/)?LOG)(?=\s)", r"\1.md", c) for _, c in cited]
    p = subprocess.run(["bash", anchors, "resolve", root, *asked], capture_output=True, text=True)
    answers = p.stdout.splitlines()
    if p.returncode != 0 or len(answers) != len(asked):
        sys.stderr.write(p.stdout + p.stderr)
        print("::error::lint-live-evidence: lint-log-anchors.sh resolve gave no answer for the ledger's LOG citations (Req 7.11)", file=sys.stderr)
        sys.exit(2)
    for (name, c), answer in zip(cited, answers):
        if not answer.startswith("ok\t"):
            error(f"row {name} cites '{c}', which resolves to no heading in triage/LOG.md")
        elif "#" in c and c.split("#", 1)[1] not in dated:
            error(f"row {name} cites '{c}', which resolves to no dated entry in triage/LOG.md")

# every criterion has exactly one row, in numeric order
for name in sorted(criteria, key=lambda c: tuple(int(x) for x in c.split("."))):
    n = rows.get(name, 0)
    if n == 0:
        error(f"criterion {name} has no ledger row")
    elif n > 1:
        error(f"criterion {name} has {n} ledger rows")

if failures:
    print(f"lint-live-evidence: {failures} failure(s); every criterion has one ledger row, every row a known status and its evidence or reason, every unexercised reason harms consumers, is carried to the successor or awaits an event, every exercised or defect row a LOG heading that resolves (Req 7.11)")
    sys.exit(1)
print(f"lint-live-evidence: {len(criteria)} criteria, one ledger row each ({counts['exercised']} exercised, {counts['defect']} defect, {counts['drill']} drill, {counts['unexercised']} unexercised)")
PY
