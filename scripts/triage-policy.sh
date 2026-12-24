#!/usr/bin/env bash
# triage-policy.sh <root> <query> [arg]
#
# The one reader of catalogue-policy.yaml's `triage` section (task 10.1,
# Req 6.49): the decision aperture, the exception ceilings, the KEV ceiling,
# the expiry warning window, the scan report's maximum age, the status issue's
# bound, the issue comment's bound, the status branch and the KEV feed.
# Every consumer reads through this script (the accepted-risk lint, the
# exception tiering in both arms, scan-image.sh's --severity, the workflows'
# counts and the issue filer's ranking), so a fork edits one file and every
# gate follows (Req 7.7).
#
#   aperture           severities in rank order, comma-joined (CRITICAL,HIGH)
#   ceiling <SEV>      exception ceiling for one aperture severity, in days
#   largest-ceiling    the outer bound the lint enforces from decided_at
#   kev-ceiling        the ceiling for a finding listed in CISA KEV, in days
#   expiry-warning     the window the rescan reports lapsing exceptions in
#   report-max-age     the age a kept scan report is signed again at, in days
#                      (Req 6.42)
#   issue-findings     the most undecided findings the status issue lists, a
#                      whole number above 0 (Req 6.66)
#   comment-evidence-lines   the most evidence lines a comment on a closed or
#                      reopened cve issue shows, a whole number above 0
#                      (Req 6.72)
#   status-branch      the branch that holds the status data and nothing else,
#                      never main (Req 6.47)
#   kev-feed           the KEV catalogue URL both arms fetch
#   trivy-db           feeds.trivy-db, the Trivy database's address, the one
#                      value trivy-env-check.sh lets TRIVY_DB_REPOSITORY hold
#                      (Req 6.70, 7.13)
#   drill-feed <name>  the substitute a dispatched rescan fetches in place of
#                      the KEV feed, by the drill input's name (task 16.8)
#   resolved-labels    the closing labels per evidence grade, as JSON
#                      {grade: {name, color, description}} (task 10.6, Req 6.56)
#   support            the support statement as JSON {supported_set,
#                      superseded}, both sentences required (Req 6.49); the
#                      status issue publishes it (review D7)
#   consumers          the VEX consumers, "<name>\t<authoritative>" per line
#                      in declared order (task 13.4, Req 9.11)
#   authoritative-consumer   the one consumer marked authoritative
#   other-consumers    every other consumer, one per line
#   consumer-gating    true|false: whether a portability divergence fails a
#                      run (a fork switch; false here, design Decision 10)
#
# Durations are whole days written as `<n>d`: the exception schema carries
# dates, so a sub-day ceiling would be unenforceable; a fork wanting one
# switches decided_at and expired_at to datetimes and this reader with them.
# A section with holes (a missing key, an aperture severity without a
# ceiling, a malformed duration) refuses with exit 2 and names the hole,
# because a gate that reads a default instead of a declared value has stopped
# being declared.
set -euo pipefail

err() { printf '::error::triage-policy: %s\n' "$1" >&2; }
if [ "$#" -lt 2 ]; then
  err "usage: triage-policy.sh <root> <aperture|ceiling <SEV>|largest-ceiling|kev-ceiling|expiry-warning|report-max-age|issue-findings|comment-evidence-lines|status-branch|kev-feed|trivy-db|drill-feed <name>|resolved-labels|support|consumers|authoritative-consumer|other-consumers|consumer-gating>"
  exit 2
fi
ROOT="$1"; QUERY="$2"; ARG="${3:-}"
POLICY="$ROOT/catalogue-policy.yaml"
[ -f "$POLICY" ] || { err "no catalogue-policy.yaml under ${ROOT}"; exit 2; }

python3 - "$POLICY" "$QUERY" "$ARG" <<'PY'
import re, sys, yaml
policy, query, arg = sys.argv[1], sys.argv[2], sys.argv[3]
def refuse(msg):
    print(f"::error::triage-policy: {msg} (catalogue-policy.yaml triage section, Req 6.49)", file=sys.stderr)
    sys.exit(2)
doc = yaml.safe_load(open(policy)) or {}
t = doc.get("triage") or {}
def days(key, value):
    m = re.fullmatch(r"(\d+)d", str(value).strip())
    if not m:
        refuse(f"{key} is '{value}'; durations are whole days written as <n>d")
    return int(m.group(1))
def count(key):
    if key not in t: refuse(f"{key} is missing")
    n = t[key]
    # True is an int to Python, so the type is compared, not asked by isinstance.
    if type(n) is not int or n < 1:
        refuse(f"{key} is '{n}'; it is a whole number above 0")
    return n
aperture = t.get("aperture")
if not isinstance(aperture, list) or not aperture:
    refuse("aperture is missing or empty")
aperture = [str(s) for s in aperture]
ceilings = t.get("ceilings") or {}
for sev in aperture:
    if sev not in ceilings:
        refuse(f"aperture severity {sev} has no ceiling")
if query == "aperture":
    print(",".join(aperture))
elif query == "ceiling":
    if arg not in aperture:
        refuse(f"{arg or '(none)'} is not in the aperture {aperture}")
    print(days(f"ceilings.{arg}", ceilings[arg]))
elif query == "largest-ceiling":
    print(max(days(f"ceilings.{s}", ceilings[s]) for s in aperture))
elif query == "kev-ceiling":
    if "kev_ceiling" not in t: refuse("kev_ceiling is missing")
    print(days("kev_ceiling", t["kev_ceiling"]))
elif query == "expiry-warning":
    if "expiry_warning" not in t: refuse("expiry_warning is missing")
    print(days("expiry_warning", t["expiry_warning"]))
elif query == "report-max-age":
    if "report_max_age" not in t: refuse("report_max_age is missing")
    print(days("report_max_age", t["report_max_age"]))
elif query == "issue-findings":
    print(count("status_issue_findings"))
elif query == "comment-evidence-lines":
    print(count("comment_evidence_lines"))
elif query == "status-branch":
    if "status_branch" not in t: refuse("status_branch is missing")
    branch = t["status_branch"]
    if not isinstance(branch, str) or not re.fullmatch(r"[a-z0-9][a-z0-9._-]*", branch):
        refuse(f"status_branch is '{branch}'; it is a plain branch name matching ^[a-z0-9][a-z0-9._-]*$")
    if branch == "main":
        refuse("status_branch is 'main'; the status is never committed to the default branch")
    print(branch)
elif query == "kev-feed":
    if not t.get("kev_feed"): refuse("kev_feed is missing")
    print(t["kev_feed"])
elif query == "drill-feed":
    # A dispatched rescan's drill input defaults to none: no drill, never a
    # feed. Only a declared name reads an address (task 16.8).
    drills = t.get("drills") or {}
    if not isinstance(drills, dict) or not drills:
        refuse("drills is missing: the drill substitutes are declared under triage.drills (task 16.8)")
    if not arg or arg == "none":
        refuse("drill-feed needs a declared drill name: 'none' (the drill input's default) is no drill and no feed")
    if arg not in drills:
        refuse(f"drill '{arg}' is not declared under triage.drills (declared: {', '.join(map(str, drills))})")
    if not isinstance(drills[arg], str) or not drills[arg].strip():
        refuse(f"drill '{arg}' has no address under triage.drills")
    print(drills[arg].strip())
elif query == "resolved-labels":
    import json
    labels = t.get("resolved_labels") or {}
    for grade in ("fixed", "removed", "not_affected", "accepted", "absent"):
        entry = labels.get(grade)
        if not isinstance(entry, dict) or not entry.get("name"):
            refuse(f"resolved_labels.{grade} has no name")
    print(json.dumps({g: {"name": str(e["name"]), "color": str(e.get("color", "")), "description": str(e.get("description", ""))}
                      for g, e in labels.items()}, sort_keys=True))
elif query == "support":
    import json
    support = t.get("support")
    if not isinstance(support, dict) or not all(k in support for k in ("supported_set", "superseded")):
        refuse("support statement is missing: triage.support needs supported_set and superseded")
    for key in ("supported_set", "superseded"):
        if not isinstance(support[key], str):
            refuse(f"support.{key} is not a string")
        if not support[key].strip():
            refuse(f"support.{key} is empty")
    print(json.dumps({k: support[k].strip() for k in ("supported_set", "superseded")}, sort_keys=True))
elif query == "trivy-db":
    feeds = doc.get("feeds") or {}
    addr = feeds.get("trivy-db") if isinstance(feeds, dict) else None
    if not isinstance(addr, str) or not addr.strip():
        print("::error::triage-policy: feeds.trivy-db is missing or empty (catalogue-policy.yaml feeds section, Req 7.13)", file=sys.stderr)
        sys.exit(2)
    print(addr)
elif query in ("consumers", "authoritative-consumer", "other-consumers", "consumer-gating"):
    def refuse_c(msg):
        print(f"::error::triage-policy: {msg} (catalogue-policy.yaml consumers section, Req 9.11)", file=sys.stderr)
        sys.exit(2)
    c = doc.get("consumers") or {}
    lst = c.get("list") if isinstance(c, dict) else None
    if not isinstance(lst, list) or not lst:
        refuse_c("consumers.list is missing")
    names, flags = [], []
    for e in lst:
        if not isinstance(e, dict) or not e.get("name") or not isinstance(e.get("authoritative"), bool):
            refuse_c("every consumer needs a name and a boolean authoritative flag")
        names.append(str(e["name"])); flags.append(e["authoritative"])
    if len(names) != len(set(names)):
        refuse_c("consumer names must be unique")
    if sum(flags) != 1:
        refuse_c(f"exactly one consumer must be authoritative, {sum(flags)} are")
    # Req 6.1 as amended (review D5, 2026-09-09): the scan gate is built on
    # Trivy's ignore-file and suppressed-finding reporting, so the
    # authoritative consumer is Trivy by name (design Decision 10 states the
    # coupling). A fork flipping this needs a gate adapter for its scanner
    # first; until then the flip is a refusal, not a silent Trivy gate.
    if names[flags.index(True)] != "trivy":
        refuse_c(f"the authoritative consumer is '{names[flags.index(True)]}', but the scan gate is built on trivy (Req 6.1); a different authoritative consumer needs a gate adapter for it first (design Decision 10)")
    if query == "consumers":
        for n, f in zip(names, flags):
            print(f"{n}\t{'true' if f else 'false'}")
    elif query == "authoritative-consumer":
        print(names[flags.index(True)])
    elif query == "other-consumers":
        for n, f in zip(names, flags):
            if not f: print(n)
    else:
        g = c.get("gating", False)
        if not isinstance(g, bool):
            refuse_c("consumers.gating must be true or false")
        print("true" if g else "false")
else:
    print(f"::error::triage-policy: unknown query '{query}'", file=sys.stderr); sys.exit(2)
PY
