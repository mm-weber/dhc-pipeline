#!/usr/bin/env bash
# lint-rescan-reads.sh [workflow]
#
# Findings F9 and F24 of the requirements check (cluster 3.3, "rescan reads fail
# closed"): the rescan workflow reads the open cve issues, once as the
# finding to issue map before the re-attestation (step id issues_map) and
# once as the id list before the reporter (step id dedup). Both reads used to
# turn a failed read into an empty answer and carry on green, so an API
# outage looked like "no open issues": the re-attestation ran without the
# map and the reporter filed every finding again. The same workflow writes
# the record of the failed scans (unscanned.tsv) in the scan step and reads
# it back in its last step (F9); a record never written, or never read back,
# is a failed scan that ends green. A third read came with cluster 3.6
# (findings F18 and F19): step id refresh reads the bodies of the open cve
# issues to fill in their EPSS and CISA KEV cells, and is held like the other
# two, so a failed read is never "no open issue to bring up to date". The
# rules this lint holds:
#   R1 step issues_map runs scripts/open-cve-issues.sh map, step dedup
#      runs scripts/open-cve-issues.sh ids and step refresh runs
#      scripts/open-cve-issues.sh bodies (the script is the tested read
#      that refuses on a failed read);
#   R2 no line of those run blocks that calls scripts/open-cve-issues.sh
#      carries a fallback (a "||" anywhere on that line);
#   R3 the consumer of each read runs only when its read succeeded: step
#      reattest's if: names steps.issues_map.outcome == 'success' and step
#      report's if: names steps.dedup.outcome == 'success';
#   R4 the run block of step scan creates the record (a line truncating
#      "$OUT/unscanned.tsv") and appends to it (a line with
#      >> "$OUT/unscanned.tsv");
#   R5 the LAST step of the job that holds step scan runs
#      scripts/check-unscanned.sh "$OUT/unscanned.tsv" with no fallback (no
#      "||" on that line). The always() of that step's if: is held by
#      scripts/lint-rescan-steps.sh, not here;
#   R7 the fill-in is handed the ids the EPSS lookup asked for (cluster
#      3.6, second review): step enrich runs scripts/epss-lookup.sh
#      "$OUT/cves.txt" "$OUT/epss.json", and in the run block of step
#      refresh a command sets --epss "$OUT/epss.json" and every command
#      that does carries --asked "$OUT/cves.txt" too. Without --asked no
#      EPSS cell of an open issue is ever filled in. (There is no R6 in
#      this lint.)
# A call and its backslash-continued lines are one command, so "that line" in
# R2 and R5 is the whole command and a "||" counts wherever it sits in it.
# Comment lines are dropped before the joining, so a comment is never a call.
#
# What this lint does not hold: it reads text, not shell. A fallback written
# as 'if ! ...; then', a ';' followed by a second command, continue-on-error
# on a step, or an if: that names the right step inside a larger expression
# (one that is true without it) are not found. The always() of the last
# step's if: is held by scripts/lint-rescan-steps.sh. R7 holds that the two
# file names sit on the lines named, not that the reporter is then called
# with that argument.
#
# Why a lint: the workflow itself is not run by any test, so nothing else
# would notice a fallback put back or a consumer keyed on another step.
#
# Reads the workflow as YAML (PyYAML, the validate job's dependency); an
# unreadable file or a missing step id the rules need is a refusal by name,
# not a vacuous pass. Exit 1 on any violation.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/rescan.yml}"
[ -f "$WF" ] || { echo "::error::lint-rescan-reads: ${WF} does not exist"; exit 1; }

python3 - "$WF" <<'PY'
import re, sys, yaml
path = sys.argv[1]
SCRIPT = "scripts/open-cve-issues.sh"
READS = {"issues_map": "map", "dedup": "ids", "refresh": "bodies"}  # step id -> mode (R1, R2)
CONSUMERS = {"reattest": "issues_map", "report": "dedup"}  # step id -> its read (R3)
SCAN = "scan"                                          # step id writing the record (R4)
RECORD = '"$OUT/unscanned.tsv"'
CHECK = "scripts/check-unscanned.sh"                   # the read back of the record (R5)
ENRICH, FILL = "enrich", "refresh"                     # the EPSS lookup and the fill-in (R7)
LOOKUP = 'scripts/epss-lookup.sh "$OUT/cves.txt" "$OUT/epss.json"'
EPSS_ARG, ASKED_ARG = '--epss "$OUT/epss.json"', '--asked "$OUT/cves.txt"'
try:
    wf = yaml.safe_load(open(path))
except Exception as e:  # noqa: BLE001
    print(f"::error file={path}::lint-rescan-reads: not parseable YAML: {e}")
    sys.exit(1)
by_id = {}
steps_of = {}  # step id -> the steps of the job that holds it
for job in ((wf or {}).get("jobs") or {}).values():
    for s in ((job or {}).get("steps") or []):
        if s.get("id"):
            by_id[s["id"]] = s
            steps_of[s["id"]] = job["steps"]
def run_lines(step):
    # comment lines dropped first, then a line ending in a backslash is joined
    # with the next: a call and its continuation lines are one command
    out, cur = [], ""
    for l in str(step.get("run") or "").splitlines():
        if l.lstrip().startswith("#"):
            continue
        l = cur + (l.lstrip() if cur else l)
        if l.rstrip().endswith("\\"):
            cur = l.rstrip()[:-1].rstrip() + " "
            continue
        out.append(l)
        cur = ""
    if cur:
        out.append(cur)
    return out
violations = 0
def err(msg):
    global violations
    print(f"::error file={path}::lint-rescan-reads: {msg}")
    violations += 1
for sid in list(READS) + list(CONSUMERS) + [SCAN, ENRICH]:
    if sid not in by_id:
        err(f"no step with `id: {sid}` in any job; the rules are measured on it")
if violations:
    print(f"lint-rescan-reads: {violations} violation(s)")
    sys.exit(1)
for sid, mode in READS.items():
    calls = [l for l in run_lines(by_id[sid]) if SCRIPT in l]
    want = f"{SCRIPT} {mode}"
    if not any(want in l for l in calls):
        err(f"step '{sid}' does not run '{want}'; the read of the open cve issues goes through the tested script, which refuses on a failed read (F24, R1)")
    for l in calls:
        if "||" in l:
            err(f"step '{sid}' calls {SCRIPT} with a fallback ('||') on the line '{l.strip()}'; a failed read fails the step, it is never an empty answer (F24, R2)")
for sid, read in CONSUMERS.items():
    want = f"steps.{read}.outcome == 'success'"
    cond = str(by_id[sid].get("if") or "")
    if want not in cond:
        what = "declares no if:" if not cond else f"has if: '{cond}'"
        err(f"step '{sid}' {what}, which does not name {want}; it consumes that read and runs only when the read succeeded (F24, R3)")
scan_lines = run_lines(by_id[SCAN])
if not any(re.search(r'(?<!>)>\s*' + re.escape(RECORD), l) for l in scan_lines):
    err(f"step '{SCAN}' has no line truncating {RECORD} ('> {RECORD}'); the record of the failed scans starts empty on every run (F9, R4)")
if not any(f">> {RECORD}" in l for l in scan_lines):
    err(f"step '{SCAN}' has no line appending to the record ('>> {RECORD}'); a failed scan that is not recorded is not seen by the job's last step (F9, R4)")
last = steps_of[SCAN][-1]
last_name = last.get("name") or last.get("id") or "(unnamed)"
checks = [l for l in run_lines(last) if CHECK in l]
want = f"{CHECK} {RECORD}"
if not any(want in l for l in checks):
    err(f"the last step of the job that holds step '{SCAN}', '{last_name}', does not run '{want}'; the record of the failed scans is read back last, after everything else has run (F9, R5)")
for l in checks:
    if "||" in l:
        err(f"step '{last_name}' calls {CHECK} with a fallback ('||') on the line '{l.strip()}'; a recorded failed scan fails the run (F9, R5)")
if not any(LOOKUP in l for l in run_lines(by_id[ENRICH])):
    err(f"step '{ENRICH}' does not run '{LOOKUP}'; the list the EPSS lookup asks is the one step '{FILL}' hands the reporter as {ASKED_ARG} (F18, R7)")
epss_lines = [l for l in run_lines(by_id[FILL]) if EPSS_ARG in l]
if not epss_lines:
    err(f"step '{FILL}' has no line setting {EPSS_ARG} together with {ASKED_ARG}; without the asked ids no EPSS cell of an open issue is filled in (F18, R7)")
for l in epss_lines:
    if ASKED_ARG not in l:
        err(f"step '{FILL}' sets {EPSS_ARG} without {ASKED_ARG} on the line '{l.strip()}'; the reporter fills in an EPSS cell only for an id the lookup asked, and that list is cves.txt (F18, R7)")
if violations:
    print(f"lint-rescan-reads: {violations} violation(s)")
    sys.exit(1)
print(f"lint-rescan-reads: {len(READS)} read(s) of the open cve issues go through {SCRIPT} with no fallback, {len(CONSUMERS)} consumer(s) are keyed on their read's success, the record of the failed scans is held (written by step '{SCAN}', read back by the job's last step through {CHECK}), and step '{FILL}' hands the reporter the ids step '{ENRICH}' asked ({ASKED_ARG} beside {EPSS_ARG})")
PY
