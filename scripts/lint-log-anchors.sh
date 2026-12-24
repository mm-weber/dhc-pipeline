#!/usr/bin/env bash
# lint-log-anchors.sh [refs|statements|all] [root]
# lint-log-anchors.sh resolve root <citation>...
#
# F13's mechanical link (task 13.6, Req 9.18). triage/LOG.md is prose and
# stays prose; the records the machines read cite it, and this lint holds
# that every citation resolves to a real heading and that every decision
# carries one, so the 1,000-odd lines of reasoning cannot quietly drift away
# from the exceptions and statements that rest on them.
#
# Two halves, run alone or together:
#   refs         every accepted-risk exception's `ref:` (called from
#                lint-accepted-risk.sh, Req 6.7, 6.11)
#   statements   every VEX source statement's log citation, read from
#                status_notes (validate runs this half beside the product lint)
# A third mode shares the resolver and lints nothing: 'resolve root
# <citation>...' prints one line per citation given, 'ok' or 'no', a tab and
# the citation, and exits 0 (lint-live-evidence.sh reads the ledger's LOG
# citations through it, F31).
#
# Two citation forms, the ones the records already use:
#   LOG.md#<slug>       a heading's GitHub slug: lowercased, everything but
#                       letters, digits, spaces, dashes and underscores
#                       dropped, spaces to dashes; a dash between spaces is
#                       dropped and its two spaces stay, so the anchor of a
#                       heading written "FIX, then a dash, then stdlib" ends
#                       up "fix--stdlib", double dash, as GitHub renders it
#   LOG.md <YYYY-MM-DD> a day heading (`## <date> ...`) of that date
# A line inside a fenced code block is no heading: a fence is three or more
# backticks or tildes, at most three spaces in, closed by the same character,
# at least as many, alone on its line. Backticks open one only when no further
# backtick follows on the line (else it is inline code); tildes have no limit.
# A `triage/` prefix is accepted on both. A citation that resolves to nothing
# is named with the nearest heading; a decision with no citation at all is
# named too, because that is the rot F13 called out. Exit 1 on any failure,
# exit 2 when there is no LOG to resolve against.
#
# F22 (Req 6.14): a statement whose justification is
# vulnerable_code_not_in_execute_path also needs an evidence kind, one of
# govulncheck, callers, function-table, structural: written 'Evidence kind:
# <kind>' in a section it cites (the cited heading up to the next heading of
# the same or a higher level; a dated citation reads its day heading's
# section), or 'Evidence kind (<CVE id>): <kind>' anywhere in the LOG. Missing
# or unknown is named with the statement and its cited heading. Other
# justifications are not asked.
# F67 (Req 6.15; FR-7) added callers: a function the Go step
# (go-function-report.sh) finds present in the binary, and every call into it,
# with the code that holds the call and why that code never runs (FR-6).
# F66 (Req 6.15) asks such a statement, its citations resolved, to cite at
# least one section that names its CVE id or an alias (the vulnerability's
# aliases list), or it is named with its citations.
# Req 6.74 (task 27.4): such a statement is attached to every platform
# manifest of its image, so, its citations resolved and F22 and F66 passed, it
# is asked for one cited report for each platform of each published image its
# products name. A cited report is one line that holds both the run the
# report comes from and the heading the read of a published image prints
# (scripts/go-function-published.sh, Req 6.73), the run before the heading or
# after it:
#   run <digits>
#   Go functions: <repository>:<tags> (<platform>, sha256:<64 hex>)
# The line counts in two places: in a section the statement cites, or anywhere
# in the log when it also names the statement's vulnerability id or an alias,
# read as F66 reads an id (not inside a longer word, no digit after it). The
# second place exists because a published statement is never edited
# (scripts/lint-vex-append.sh) and a written LOG entry is not edited either:
# a report read later, as for a platform a definition gains, is cited from a
# later entry, as an evidence kind is ('Evidence kind (<CVE id>): <kind>').
# A product is asked when it is a pkg:oci purl that carries one
# repository_url. The repository is that repository_url, decoded, and where
# the product carries a version, the tags, joined by commas, hold it. A
# product without a version claims every tag of its image, and the tags of a
# definition move with every release while a recorded statement does not: it
# is asked for each platform alone, and any report of its repository on that
# platform counts, whatever its tags. The platforms are those declared
# (platforms: in image.yaml) by the definitions that publish the product's
# name. Which definitions those are is not read a second time here: the Python
# asks scripts/definition-lib.sh (definitions_publishing) through a shell that
# sources it, because the name is known only once a statement is read. A
# missing report is one line that names the statement's vulnerability, the
# repository, with the version where the product carries one, and the
# platform, and the closing line counts such reports apart from the citations
# that do not resolve.
# A product the rule asks for which no platform is known, because no
# definition publishes its name or none that does declares a platform, is
# refused by name in one line and counted with those reports: the rule would
# otherwise pass with nothing asked, and Req 6.74 does not let the decision be
# recorded for a product no image is published for. A product of another
# shape (no pkg:oci purl, or not one repository_url) is not this rule's to
# refuse: that its shape is right is held by scripts/lint-vex-product.sh
# (Req 6.17), which runs in the same validate.
# The rule's day is 2026-12-24: a statement whose own timestamp is of an
# earlier day in UTC is kept as recorded (Req 6.22) and is not asked. The
# timestamp is parsed as scripts/lint-vex-append.sh parses one (RFC 3339, any
# offset, brought to UTC), never compared as text. A statement whose own
# timestamp is absent, or is no RFC 3339 timestamp, is asked.
# A statement whose only evidence kind is structural measures no binary and is
# not asked either: it is asked when a kind it names, read as F22 reads them,
# is govulncheck, callers or function-table, with structural beside it or not.
set -uo pipefail
MODE="${1:-all}"; ROOT="${2:-.}"
case "$MODE" in refs|statements|all|resolve) ;; *) echo "::error::lint-log-anchors: usage: lint-log-anchors.sh [refs|statements|all] [root] | resolve root <citation>..." >&2; exit 2 ;; esac
shift $(( $# < 2 ? $# : 2 ))  # what is left: the citations of the resolve mode
LOG="$ROOT/triage/LOG.md"
[ -f "$LOG" ] || { echo "::error::lint-log-anchors: no triage/LOG.md under ${ROOT}; nothing to resolve citations against (Req 9.18)" >&2; exit 2; }
# The library the Python asks which definitions publish an image (Req 6.74); it lies beside this script.
LIB="$(cd "$(dirname "$0")" && pwd)/definition-lib.sh"

python3 - "$MODE" "$ROOT" "$LIB" "$@" <<'PY'
import datetime, difflib, glob, json, os, re, subprocess, sys
from urllib.parse import unquote
import yaml

mode, root, lib = sys.argv[1:4]
log = os.path.join(root, "triage", "LOG.md")

def gh_slug(text):
    t = text.strip().lower()
    t = re.sub(r"[^\w\- ]", "", t)   # GitHub keeps letters, digits, _ and -; drops the rest
    return t.replace(" ", "-")

headings, days = [], set()
lines = open(log, encoding="utf-8").read().splitlines()
marks = []  # (line index, level, slug, day or None) per heading
fence = None  # the backticks or tildes that opened the code block we are in
for i, line in enumerate(lines):
    f = re.match(r"^ {0,3}(`{3,}|~{3,})(.*)$", line)
    if fence:
        if f and f.group(1).startswith(fence) and not f.group(2).strip():
            fence = None
        continue
    if f and not (f.group(1)[0] == "`" and "`" in f.group(2)):  # inline code, as GitHub renders it
        fence = f.group(1)
        continue
    m = re.match(r"^(#{1,6})\s+(.*\S)\s*$", line)
    if not m:
        continue
    text = m.group(2)
    headings.append((gh_slug(text), text))
    d = re.match(r"^(\d{4}-\d{2}-\d{2})\b", text)
    day = d.group(1) if d and len(m.group(1)) == 2 else None
    if day:
        days.add(day)
    marks.append((i, len(m.group(1)), gh_slug(text), day))

KINDS = {"govulncheck", "callers", "function-table", "structural"}
MEASURED = KINDS - {"structural"}  # the kinds that rest on a read of the binary, so on a report (Req 6.74); a structural argument measures none
def section_text(kind, key):
    """The cited heading's lines up to the next heading of the same or a higher level."""
    out = []
    for n, (i, lvl, slug, day) in enumerate(marks):
        # A level-1 heading is the log's title: its section is the whole file, so it proves nothing.
        if lvl > 1 and ((kind == "slug" and slug == key) or (kind == "date" and day == key)):
            end = next((j for j, l2, _, _ in marks[n + 1:] if l2 <= lvl), len(lines))
            out.extend(lines[i:end])
    return "\n".join(out)
def kinds_named(vuln, cited):
    """F22 (Req 6.14): the evidence kinds a statement names, in a section it cites or on a line of the log that names its CVE."""
    named = set()
    for c in cited:
        kind, key, _ = resolve(c.rstrip("."))
        named.update(re.findall(r"Evidence kind:\s*`?([\w-]+)", section_text(kind, key)))
    named.update(k for cve, k in re.findall(r"Evidence kind \((CVE-[\d-]+)\):\s*`?([\w-]+)", "\n".join(lines)) if cve == vuln)
    return named & KINDS
def id_pattern(ids):
    """Where one of ids is named: not inside a longer word and with no digit after it, so CVE-2026-100352 does not name CVE-2026-10035."""
    return re.compile(r"(?<!\w)(?:" + "|".join(re.escape(i) for i in ids) + r")(?!\d)")
def names_cve(ids, cited):
    """F66 (Req 6.15): the claim cites its evidence, so a cited section names the CVE or an alias."""
    pat = id_pattern(ids)
    return any(pat.search(section_text(*resolve(c.rstrip("."))[:2])) for c in cited)
RULE_DAY = datetime.date(2026, 12, 24)  # the rule's day (Req 6.74), in UTC: a statement of an earlier day is kept as recorded (Req 6.22)
RFC3339 = re.compile(r"([0-9]{4}-[0-9]{2}-[0-9]{2})T([0-9]{2}:[0-9]{2}:[0-9]{2})(?:\.([0-9]+))?(Z|[+-][0-9]{2}:[0-9]{2})")
def before_rule_day(stamp):
    """Whether a statement's timestamp is of a UTC day before the rule's day. It is parsed as scripts/lint-vex-append.sh
    parses one (instant; the fraction of a second moves no day), never compared as text. A value that is no RFC 3339
    timestamp is of no such day, so its statement is asked."""
    m = RFC3339.fullmatch(stamp) if isinstance(stamp, str) else None
    if m:
        day, clock, _, zone = m.groups()
        try:
            return datetime.datetime.fromisoformat(f"{day}T{clock}{'+00:00' if zone == 'Z' else zone}").astimezone(datetime.timezone.utc).date() < RULE_DAY
        except (ValueError, OverflowError):
            pass
    return False
def platforms(name):
    """The platforms declared (platforms: in image.yaml) by the definitions that publish the image name, sorted,
    each once. Which definitions those are is scripts/definition-lib.sh's to say (definitions_publishing)."""
    asked = subprocess.run(["bash", "-c", '. "$1" && definitions_publishing "$2" "$3"', "bash", lib, root, name],
                           stdout=subprocess.PIPE, text=True, check=True)
    return sorted({p for d in asked.stdout.splitlines() for p in (yaml.safe_load(open(os.path.join(root, d))) or {}).get("platforms") or []})
def uncited_reports(products, cited, ids):
    """Req 6.74: (repository, version, platform) for each report cited in neither of its two places: a section the
    statement cites, or a line anywhere in the log that also names one of ids, the statement's id and its aliases
    (a written entry is not edited, so a report read later is cited from a later entry). A product is asked
    when it is a pkg:oci purl with one repository_url, for each platform of its name's definitions. The version is None
    for a product without one, which is asked for the platform alone. The platform is None, once, for a product for which
    no platform is known: nothing can be asked for it, and it is named, not passed."""
    text = "\n".join(section_text(*resolve(c.rstrip("."))[:2]) for c in cited)
    named = id_pattern(ids)
    # A heading counts on a line that also names its run, before it or after it: the run is what a reviewer follows to the report.
    # It counts for each of its tags and, whatever they are, for a product without a version (None).
    held = {(r, t, p) for line in text.splitlines() + [l for l in lines if named.search(l)] if re.search(r"\brun \d+", line)
            for r, tags, p in re.findall(r"Go functions: (\S+):(\S+) \((\S+), sha256:[0-9a-f]{64}\)", line) for t in (None, *tags.split(","))}
    out = []
    for product in products if isinstance(products, list) else []:
        pid = product.get("@id") if isinstance(product, dict) else None
        m = re.fullmatch(r"pkg:oci/(?:[^?#]*/)?([^/@?#]+)(?:@([^/@?#]*))?\?([^#]*)(?:#.*)?", pid, re.I) if isinstance(pid, str) else None
        urls = [unquote(v) for k, _, v in (q.partition("=") for q in m.group(3).split("&")) if k.lower() == "repository_url"] if m else []
        if len(urls) == 1:
            version = m.group(2) or None  # an empty version (grafana@) is none, as scripts/lint-vex-append.sh reads it
            out += [(urls[0], version, p) for p in platforms(m.group(1)) or [None] if (urls[0], version, p) not in held]
    return out
slugs = {s for s, _ in headings}
failures = 0
no_kind = 0  # the failures that are a missing or unknown evidence kind (F22); the rest are citations
no_cve = 0  # the failures that are a cited section not naming the CVE (F66)
no_report = 0  # the failures of Req 6.74: a platform's report cited in neither of its two places, or a product no definition publishes for a platform
malformed = 0  # the failures that are a statement, or its vulnerability, that cannot be read
def error(rel, msg):
    global failures
    failures += 1
    print(f"::error file={rel}::LOG anchor (Req 9.18): {msg}")

def resolve(citation):
    """(kind, key, ok): kind slug|date|none."""
    c = (citation or "").strip()
    m = re.match(r"^(?:triage/)?LOG\.md#([A-Za-z0-9._-]+)$", c)
    if m:
        return "slug", m.group(1), m.group(1) in slugs
    m = re.match(r"^(?:triage/)?LOG\.md\s+(\d{4}-\d{2}-\d{2})$", c)
    if m:
        return "date", m.group(1), m.group(1) in days
    return "none", c, False

def nearest(slug):
    cands = difflib.get_close_matches(slug, list(slugs), n=1, cutoff=0.5)
    return f"; nearest: LOG.md#{cands[0]}" if cands else ""

if mode == "resolve":
    for c in sys.argv[4:]:
        print(f"{'ok' if resolve(c)[2] else 'no'}\t{c}")
    sys.exit(0)

refs = citations = 0
if mode in ("refs", "all"):
    for path in sorted(glob.glob(os.path.join(root, "triage", "accepted-risk", "*.y*ml"))):
        rel = os.path.relpath(path, root)
        try:
            doc = yaml.safe_load(open(path)) or []
        except Exception as e:  # noqa: BLE001
            error(rel, f"unreadable ({e})"); continue
        # Trivy's ignorefile shape: a top-level `vulnerabilities:` list (a bare
        # list is accepted too)
        entries = doc.get("vulnerabilities") if isinstance(doc, dict) else doc
        entries = entries if isinstance(entries, list) else []
        for e in entries:
            if not isinstance(e, dict):
                continue
            ident = str(e.get("id", "?"))
            kind, key, ok = resolve(str(e.get("ref", "") or ""))
            refs += 1
            if ok:
                continue
            if kind == "date":
                error(rel, f"{ident} ref 'LOG.md {key}' names no day heading in triage/LOG.md")
            else:
                error(rel, f"{ident} ref '{e.get('ref', '') or ''}' resolves to no heading in triage/LOG.md{nearest(key) if kind == 'slug' else ''}")

if mode in ("statements", "all"):
    pat = re.compile(r"(?:triage/)?LOG\.md(?:#[A-Za-z0-9._-]+|\s+\d{4}-\d{2}-\d{2})")
    for path in sorted(glob.glob(os.path.join(root, "triage", "vex", "*.json"))):
        rel = os.path.relpath(path, root)
        try:
            doc = json.load(open(path))
        except Exception as e:  # noqa: BLE001
            error(rel, f"unreadable ({e})"); continue
        for n, s in enumerate(doc.get("statements") or []):
            if not isinstance(s, dict):
                error(rel, f"statement {n} is malformed: a statement must be an object, found {json.dumps(s)[:80]}")
                malformed += 1
                continue
            # A vulnerability that is not an object, or a name that is not a string, cannot be read: named, not a traceback.
            v = s.get("vulnerability") or {}
            vuln = (v.get("name") or v.get("@id") or "?") if isinstance(v, dict) else None
            if not isinstance(vuln, str):
                error(rel, f"statement {n} is malformed: its vulnerability must be an object whose name is a string, found {json.dumps(v)[:80]}")
                malformed += 1
                continue
            status = s.get("status") or "?"
            notes = " ".join(str(s.get(k) or "") for k in ("status_notes", "impact_statement", "action_statement", "justification"))
            found = pat.findall(notes)
            citations += 1
            if not found:
                error(rel, f"statement {vuln} ({status}) cites no triage/LOG.md heading; every decision has one")
                continue
            if s.get("justification") == "vulnerable_code_not_in_execute_path" and all(resolve(c.rstrip("."))[2] for c in found) and not kinds_named(vuln, found):
                no_kind += 1
                error(rel, f"statement {vuln} ({status}, vulnerable_code_not_in_execute_path) cites {', '.join(repr(c.rstrip('.')) for c in found)}, and neither that section nor any 'Evidence kind ({vuln}): <kind>' line names an evidence kind (govulncheck, callers, function-table, structural) (Req 6.14, 6.15)")
            # Only a list holds aliases (a string read letter by letter would make each letter one), and only an
            # advisory id counts, CVE-, GHSA- or GO-, the three our triage reads: a word such as grafana proves nothing.
            aliases = v.get("aliases")
            aliases = [a for a in aliases if isinstance(a, str) and re.fullmatch(r"CVE-\d{4}-\d{4,}|GHSA(-[0-9a-z]{4}){3}|GO-\d{4}-\d{4,}", a)] if isinstance(aliases, list) else []
            if s.get("justification") == "vulnerable_code_not_in_execute_path" and all(resolve(c.rstrip("."))[2] for c in found) and not names_cve([vuln] + aliases, found):
                no_cve += 1
                error(rel, f"statement {vuln} ({status}, vulnerable_code_not_in_execute_path) cites {', '.join(repr(c.rstrip('.')) for c in found)}, and no cited section names its CVE id {vuln} or an alias; the claim must cite the evidence for this CVE (Req 6.15)")
            # Req 6.74: asked once the citations resolve and the two checks above pass, because a report is looked for in the sections the statement cites
            # (and on the lines of the log that name its id), and not asked of a statement whose own timestamp is of a day before the rule's, nor of one that names no measured kind.
            if s.get("justification") == "vulnerable_code_not_in_execute_path" and all(resolve(c.rstrip("."))[2] for c in found) and kinds_named(vuln, found) & MEASURED and names_cve([vuln] + aliases, found) and not before_rule_day(s.get("timestamp")):
                for repository, version, platform in uncited_reports(s.get("products"), found, [vuln] + aliases):
                    no_report += 1
                    if platform is None:
                        error(rel, f"statement {vuln} ({status}, vulnerable_code_not_in_execute_path) names the product {repository + (':' + version if version else '')}, and no definition publishes it for a platform: no image/<name>/image.yaml whose image: ends in the product's name declares one under platforms:, so there is no report to ask for; the decision is not recorded for a product no image is published for (Req 6.74)")
                        continue
                    error(rel, f"statement {vuln} ({status}, vulnerable_code_not_in_execute_path) cites {', '.join(repr(c.rstrip('.')) for c in found)}, and no report of {repository + (':' + version if version else '')} for {platform} is cited: one line that names the run of the read, 'run <number>', and holds the heading that read prints, 'Go functions: {repository}:<tags> ({platform}, sha256:<digest>)', either in a section the statement cites or, for a report read after that entry was written, anywhere in the log on a line that also names {vuln}; the statement is attached to every platform manifest of its image, so it cites one report for each (Req 6.74)")
            for c in found:
                kind, key, ok = resolve(c.rstrip("."))
                if ok:
                    continue
                if kind == "date":
                    error(rel, f"statement {vuln} ({status}) cites '{c}', and no heading of that day exists in triage/LOG.md")
                else:
                    error(rel, f"statement {vuln} ({status}) cites '{c}', which resolves to no heading in triage/LOG.md{nearest(key)}")

if failures:
    said = []
    if failures - no_kind - no_cve - no_report - malformed:
        said.append(f"{failures - no_kind - no_cve - no_report - malformed} citation(s) do not resolve; every exception ref and statement citation must name a triage/LOG.md heading (Req 9.18)")
    if no_kind:
        said.append(f"{no_kind} vulnerable_code_not_in_execute_path statement(s) name no evidence kind; the cited section or an 'Evidence kind (<CVE id>): <kind>' line names govulncheck, callers, function-table or structural (Req 6.14, 6.15)")
    if no_cve:
        said.append(f"{no_cve} vulnerable_code_not_in_execute_path statement(s) cite no section that names their CVE id or an alias; the claim cites its evidence (Req 6.15)")
    if no_report:
        said.append(f"{no_report} report(s) asked of vulnerable_code_not_in_execute_path statement(s) are cited neither in a section the statement cites nor on a line of the log that names its id, or cannot be asked for because no definition publishes the product for a platform; such a statement cites one report for each platform of each published image it names (Req 6.74)")
    if malformed:
        said.append(f"{malformed} statement(s) are malformed, not an object or their vulnerability not an object whose name is a string, so nothing in them was checked")
    print("lint-log-anchors: " + "; ".join(said))
    sys.exit(1)
parts = []
if mode in ("refs", "all"): parts.append(f"{refs} exception ref(s)")
if mode in ("statements", "all"): parts.append(f"{citations} statement citation(s)")
print(f"lint-log-anchors: {' and '.join(parts)} resolve to LOG.md headings")
PY
