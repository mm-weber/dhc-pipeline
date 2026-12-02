#!/usr/bin/env bash
# check-exceptions.sh gate   <root> <image> <trivy.json> <kev.json>
# check-exceptions.sh rescan <root> <reports-dir> <kev.json> <compile-reports-dir>
#
# Exception ceilings tiered by what the finding actually is (task 10.1):
#
#   KEV-listed  -> the policy's kev_ceiling, whatever the severity: CISA says
#                  it is being exploited, and an exception that outlives that
#                  window is a decision nobody re-made (Req 6.50, 6.51)
#   in a report -> the ceiling for the finding's severity there (an uncovered
#                  finding counts too: the exception may not have matched)
#   no finding  -> the largest applicable ceiling: the entry excuses nothing
#                  today, but its clock is still bounded
#
# breach = expired_at - decided_at > tier, in whole days. The lint
# (lint-accepted-risk.sh) bounds every entry by the LARGEST ceiling before
# any scan exists; this is the per-finding tightening that needs a report.
#
# gate: one image, the PR build's report (Req 6.50). rescan: every UNEXPIRED
# exception in every file, against the day's reports for that definition,
# because severity is re-rated and KEV lists grow after the decision
# (Req 6.51). Both fail on any breach, naming file, exception and tier.
#
# The gate's one report must be readable as a Trivy report (owner's decision
# 1A of 2026-12-01; F21, F22, F33, F34): a JSON object with SchemaVersion whose
# Results, when present, is a list of objects. Trivy writes Results with
# omitempty, so a clean image's report may carry no Results key, and that is a
# readable report with no findings. Anything else (missing, empty, not JSON,
# not an object, no SchemaVersion, malformed Results) is an error by name with
# exit 1 after the tiers are printed, never skipped: skipped, its findings would
# be unseen and the exception would pass on the largest ceiling.
#
# Which reports belong to an exception file <def>.yaml in rescan mode (F25):
# the report file key is the repository's short name, and two definitions can
# publish to one repository (image/valkey-compat publishes to .../valkey), so
# the key does not say whose report it is. The compile report of the digest
# does: scripts/compile-vex.sh writes '<key>__<12 hex>.report.json' into the
# compile reports directory, and its field 'image' is the definition the digest
# was compiled under. For <def>.yaml the Trivy reports read are
# '<key>__<12 hex>__<platform>.json' in the reports directory, for exactly the
# compile reports whose 'image' is <def>. The pairing fails closed: a compile
# report that cannot be read or names no definition is an error by name, and so
# is any '*.json' in the reports directory that no compile report claims by
# its '<key>__<12 hex>' stem, because its findings would be tiered against
# nothing. A report that is paired with an exception file's definition but is
# not readable JSON, or is JSON but not an object, is an error by name too:
# skipped, its findings would be unseen and the exceptions tiered without
# them. Any of these ends the run with
# exit 1 after the tiers are printed, and a tier breach does not hide it:
# breaches, pairing errors and unreadable reports of one run are all printed
# before the exit. A
# definition with an exception file and no compile report naming it is said so
# in one warning line, and its entries get the largest applicable ceiling
# (the "no finding" tier above).
#
# decided_at and expired_at are calendar days, a plain ISO date (YYYY-MM-DD).
# An entry whose expired_at is present but is anything else (a datetime, for
# one) is refused by name in both modes, never skipped: skipped, its finding
# would be counted as nothing to tier.
# A refused entry is counted with the breaches in the closing "over their tier" line.
#
# "Unexpired" in rescan mode is judged against DHC_TODAY (a plain YYYY-MM-DD,
# the test seam) or, without it, the UTC day of the wall clock; a DHC_TODAY
# that is not a plain ISO date is refused by name with exit 2. expired_at is
# the first day without coverage (owner's decision of 2026-12-01, Trivy's
# reading): an entry is unexpired while today < expired_at, read through
# expired() in scripts/days.py.
#
# The KEV set is an input, never fetched here; a missing or unparseable file
# is a NON-EVALUATION and refuses with exit 2. So is a file that parses but
# holds no trustworthy list (an empty object, a rate-limit body): its
# 'vulnerabilities' must be a non-empty list and the feed's own 'count' must
# equal the list's length. The callers turn that into "the feed is
# unavailable, fail closed" (Req 6.59, 6.60): evaluating with an empty KEV
# set would quietly hand every exploited finding the widest tier.
set -euo pipefail

err() { printf '::error::check-exceptions: %s\n' "$1" >&2; }
MODE="${1:-}"
case "$MODE" in
  gate)   [ "$#" -eq 5 ] || { err "usage: check-exceptions.sh gate <root> <image> <trivy.json> <kev.json>"; exit 2; }
          ROOT="$2"; IMAGE="$3"; REPORTS="$4"; KEV="$5" ;;
  rescan) [ "$#" -eq 5 ] || { err "usage: check-exceptions.sh rescan <root> <reports-dir> <kev.json> <compile-reports-dir>"; exit 2; }
          ROOT="$2"; IMAGE=""; REPORTS="$3"; KEV="$4"; COMPILED="$5" ;;
  *) err "usage: check-exceptions.sh gate|rescan ..."; exit 2 ;;
esac

HERE="$(cd "$(dirname "$0")" && pwd)"

# Today is a calendar day: DHC_TODAY (a plain YYYY-MM-DD, the test seam) or,
# without it, the UTC day of the wall clock. Anything else is refused by name.
# The reading is scripts/days.py, the one place the time rule is implemented.
TODAY=$(python3 - "$HERE" <<'PY'
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days
try:
    print(days.today(os.environ))
except ValueError as e:
    sys.exit(f"::error::check-exceptions: {e}")
PY
) || exit 2

APERTURE=$("$HERE/triage-policy.sh" "$ROOT" aperture)
KEV_DAYS=$("$HERE/triage-policy.sh" "$ROOT" kev-ceiling)
LARGEST=$("$HERE/triage-policy.sh" "$ROOT" largest-ceiling)
CEILINGS=""
IFS=',' read -r -a sevs <<< "$APERTURE"
for s in "${sevs[@]}"; do CEILINGS="${CEILINGS}${s}=$("$HERE/triage-policy.sh" "$ROOT" ceiling "$s") "; done

python3 - "$MODE" "$ROOT" "$IMAGE" "$REPORTS" "$KEV" "$APERTURE" "$KEV_DAYS" "$LARGEST" "$CEILINGS" "$TODAY" "$HERE" "${COMPILED:-}" <<'PY'
import datetime, glob, json, os, re, sys, yaml
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[11])
from days import as_day, expired
mode, root, image, reports, kev_path, aperture, kev_days, largest, ceilings = sys.argv[1:10]
aperture = aperture.split(",")
kev_days, largest = int(kev_days), int(largest)
ceilings = {kv.split("=")[0]: int(kv.split("=")[1]) for kv in ceilings.split()}
compiled_dir = sys.argv[12]
def err(msg): print(f"::error::check-exceptions: {msg}", file=sys.stderr)
def warn(msg): print(f"::warning::check-exceptions: {msg}", file=sys.stderr)

def kev_shape(doc):
    """What is wrong with the parsed KEV file, or None: 'vulnerabilities' is a
    non-empty list and the feed's own 'count' equals its length."""
    vulns = doc.get("vulnerabilities") if isinstance(doc, dict) else None
    if not isinstance(vulns, list):
        return "it has no 'vulnerabilities' list"
    if not vulns:
        return "its 'vulnerabilities' list is empty"
    count = doc.get("count")
    if isinstance(count, bool) or not isinstance(count, int):
        return f"it has no usable 'count' to check its {len(vulns)} entries against"
    if count != len(vulns):
        return f"its 'count' says {count} but the list holds {len(vulns)}"
    return None

try:
    kev_doc = json.load(open(kev_path))
    wrong = kev_shape(kev_doc)
    kev = set() if wrong else {v.get("cveID") for v in kev_doc["vulnerabilities"]}
except Exception as e:
    err(f"no usable KEV set at {kev_path} ({type(e).__name__}); the tiers cannot be evaluated, refusing rather than evaluating without it (Req 6.59, 6.60)")
    sys.exit(2)
if wrong:
    err(f"no usable KEV set at {kev_path}: {wrong}; the tiers cannot be evaluated, refusing rather than evaluating without it (Req 6.59, 6.60)")
    sys.exit(2)

def gate_shape(doc):
    """Gate mode: is the parsed report a Trivy report? An object with
    SchemaVersion; Results, when present (Trivy writes it with omitempty), is a
    list of objects."""
    if not isinstance(doc, dict) or "SchemaVersion" not in doc:
        return False
    results = doc.get("Results", [])
    return isinstance(results, list) and all(isinstance(r, dict) for r in results)

def severities(paths):
    """cve -> highest severity (by aperture rank) across reports, from both uncovered
    and ignorefile-suppressed findings. A report that is not readable JSON is
    collected in 'unreadable'. In rescan mode so is one that is JSON but not an
    object; in gate mode so is one that is not a Trivy report (gate_shape)."""
    rank = {s: len(aperture) - i for i, s in enumerate(aperture)}
    best = {}
    for p in paths:
        try:
            doc = json.load(open(p))
        except Exception:
            if p not in unreadable:
                unreadable.append(p)
            continue
        if (mode == "rescan" and not isinstance(doc, dict)) or (mode == "gate" and not gate_shape(doc)):
            if p not in unreadable:
                unreadable.append(p)
            continue
        for r in doc.get("Results") or []:
            found = [(v.get("VulnerabilityID"), v.get("Severity")) for v in r.get("Vulnerabilities") or []]
            found += [((m.get("Finding") or {}).get("VulnerabilityID"), (m.get("Finding") or {}).get("Severity"))
                      for m in r.get("ExperimentalModifiedFindings") or []]
            for cve, sev in found:
                if cve and (cve not in best or rank.get(sev, 0) > rank.get(best[cve], 0)):
                    best[cve] = sev
    return best

today = as_day(sys.argv[10])
unpaired = []  # rescan mode: compile reports and Trivy reports that cannot be paired
unreadable = []  # Trivy reports that cannot be read (rescan: paired ones; gate: the one report)
lane = os.path.join(root, "triage", "accepted-risk")
if mode == "gate":
    files = [os.path.join(lane, f"{image}.yaml")]
    if not os.path.exists(files[0]):
        print(f"check-exceptions: {image}: no accepted-risk file, nothing to tier")
        sys.exit(0)
    report_paths = {image: [reports]}
else:
    files = sorted(glob.glob(os.path.join(lane, "*.yaml")) + glob.glob(os.path.join(lane, "*.yml")))
    # definition -> the Trivy reports of the digests compiled under it (F25):
    # the compile report '<key>__<12 hex>.report.json' names the definition in
    # 'image'; the digest's Trivy reports are '<key>__<12 hex>__<platform>.json'.
    report_paths = {}
    claimed = set()
    suffix = ".report.json"
    for c in sorted(glob.glob(os.path.join(glob.escape(compiled_dir), "*" + suffix))):
        try:
            definition = json.load(open(c)).get("image")
        except Exception as e:
            definition = None
        stem = os.path.basename(c)[:-len(suffix)]
        mine = sorted(glob.glob(os.path.join(glob.escape(reports), glob.escape(stem) + "__*.json")))
        claimed.update(mine)
        if not isinstance(definition, str) or not definition:
            unpaired.append(f"compile report {c} cannot be read or names no definition in 'image', so its digest's reports cannot be tiered against any exception file")
            continue
        report_paths.setdefault(definition, []).extend(mine)
    for p in sorted(glob.glob(os.path.join(glob.escape(reports), "*.json"))):
        if p not in claimed:
            unpaired.append(f"report {p} is claimed by no compile report in {compiled_dir}, so its findings cannot be tiered against any exception file")
    for f in files:
        name = os.path.splitext(os.path.basename(f))[0]
        if name not in report_paths:
            warn(f"{os.path.relpath(f, root)}: no compile report in {compiled_dir} names the definition {name}, so no report is read for it and its exceptions get the largest applicable ceiling")

breaches, checked = [], 0
for f in files:
    name = os.path.splitext(os.path.basename(f))[0]
    rel = os.path.relpath(f, root)
    sev_of = severities(report_paths.get(name, []))
    doc = yaml.safe_load(open(f)) or {}
    for e in doc.get("vulnerabilities") or []:
        cve = e.get("id", "?")
        expiry, decided = as_day(e.get("expired_at")), as_day(e.get("decided_at"))
        if e.get("expired_at") is None:
            continue  # a missing field is the lint's problem, not a tier
        if expiry is None:
            checked += 1
            breaches.append(f"{rel}: {cve} has expired_at '{e.get('expired_at')}', not a plain YYYY-MM-DD date, so its ceiling cannot be measured")
            continue
        if mode == "rescan" and expired(expiry, today):
            continue  # lapsed (today >= expired_at): Req 6.10 reports it, Req 6.51 is about the unexpired
        checked += 1
        if decided is None:
            breaches.append(f"{rel}: {cve} has no usable decided_at, so its ceiling cannot be measured")
            continue
        span = (expiry - decided).days
        if cve in kev:
            tier, why = kev_days, "listed in CISA KEV"
        elif cve in sev_of and sev_of[cve] in ceilings:
            tier, why = ceilings[sev_of[cve]], f"{sev_of[cve]} in the scan report"
        else:
            tier, why = largest, "no finding matched, largest applicable ceiling"
        if span > tier:
            breaches.append(f"{rel}: {cve} runs {span} days from {decided} to {expiry}, over its {tier}-day ceiling ({why})")
        else:
            print(f"check-exceptions: ok {name} {cve}: {span} days within the {tier}-day ceiling ({why})")

for b in breaches:
    err(b)
if breaches:
    err(f"{len(breaches)} exception(s) over their tier across {checked} checked (Req 6.50/6.51)")
for u in unpaired:
    err(u)
if unpaired:
    err(f"{len(unpaired)} report(s) could not be paired with a definition, so the tiers are not fully evaluated (Req 6.51)")
for p in unreadable:
    err(f"report {p} cannot be read, so its findings are missing from the tiers")
if unreadable:
    err(f"{len(unreadable)} report(s) could not be read, so the tiers are not fully evaluated (Req 6.51)")
if breaches or unpaired or unreadable:
    sys.exit(1)
print(f"check-exceptions: {checked} exception(s) within their tiers")
PY
