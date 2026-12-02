#!/usr/bin/env bash
# Tests for scripts/check-exceptions.sh: exception ceilings tiered by the
# finding's severity and KEV status (task 10.1, Req 6.50, 6.51, 6.59, 6.60).
#
# The lint bounds every exception by the LARGEST ceiling from decided_at; this
# script applies the tier the finding actually earns: the KEV ceiling when
# CISA lists it as exploited, else the ceiling for its severity in the scan
# report, else (no finding matched) the largest applicable ceiling. The gate
# runs it per image against the PR build's report; the rescan runs it over
# every unexpired exception against the day's reports, because severity and
# KEV status change after the decision. No KEV set means no evaluation, which
# is a refusal, never a pass.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CE="$HERE/check-exceptions.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

TODAY=$(date -u +%F)
d() { date -u -d "$1" +%F; }   # relative dates: the rules are about durations

fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/root/triage/accepted-risk" "$SB/reports" "$SB/vex"
  cat > "$SB/root/catalogue-policy.yaml" <<'EOF'
triage:
  aperture: [CRITICAL, HIGH]
  ceilings: {CRITICAL: 30d, HIGH: 90d}
  kev_ceiling: 14d
  expiry_warning: 14d
  kev_feed: https://example.invalid/kev.json
EOF
  printf '{"vulnerabilities":[{"cveID":"CVE-2026-0003"}],"count":1}\n' > "$SB/kev.json"
}
entry() { # id decided expiry -> one yaml entry
  cat <<YAML
  - id: $1
    purls: ["pkg:golang/x"]
    paths: ["usr/local/bin/app"]
    treatment: accept
    owner: mm-weber
    ref: "triage/LOG.md#x"
    blocked: "no fix"
    statement: "accept: x"
    decided_at: $2
    expired_at: $3
YAML
}
# A Trivy report (SchemaVersion 2, as Trivy writes it): uncovered findings under Vulnerabilities, ignorefile-suppressed
# ones under ExperimentalModifiedFindings (where an exception's own finding
# shows up when the exception works).
report() { # file, then "ID:SEV:uncovered|suppressed"...
  local f="$1"; shift
  python3 - "$f" "$@" <<'PY'
import json, sys
vulns, mods = [], []
for spec in sys.argv[2:]:
    cve, sev, where = spec.split(":")
    if where == "uncovered": vulns.append({"VulnerabilityID": cve, "Severity": sev, "PkgName": "x"})
    else: mods.append({"Type": "vulnerability", "Status": "ignored", "Source": "triage/accepted-risk/grafana.yaml",
                       "Finding": {"VulnerabilityID": cve, "Severity": sev, "PkgName": "x"}})
json.dump({"SchemaVersion": 2, "Results": [{"Vulnerabilities": vulns, "ExperimentalModifiedFindings": mods}]}, open(sys.argv[1], "w"))
PY
}
gate()   { "$CE" gate   "$SB/root" grafana "$SB/report.json" "${1:-$SB/kev.json}" 2>&1; }
rescan() { "$CE" rescan "$SB/root" "$SB/reports" "${1:-$SB/kev.json}" "$SB/vex" 2>&1; }
# The compile report of one digest, as scripts/compile-vex.sh writes it through
# COMPILE_VEX_REPORT into the rescan's vex directory: '<key>__<hex>.report.json',
# where <key> is the repository's short name and 'image' is the DEFINITION the
# digest was compiled under. The rescan mode reads it to know which Trivy
# reports ('<key>__<hex>__<platform>.json') belong to which exception file.
compiled() { # key, hex, definition
  python3 - "$SB/vex/$1__$2.report.json" "$1" "$2" "$3" <<'PY'
import json, sys
path, key, d12, definition = sys.argv[1:5]
json.dump({"image": definition, "product": key, "digest": "sha256:" + d12.ljust(64, "0")}, open(path, "w"), indent=2)
PY
}

# 1: a HIGH finding's exception within the HIGH ceiling passes.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0001 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0001:HIGH:suppressed"
out=$(gate); rc=$?
[ "$rc" -eq 0 ] && pass "HIGH exception within its ceiling passes" || fail "HIGH exception within its ceiling passes" "$out"
grep -q "CVE-2026-0001" <<<"$out" && grep -qi "ok" <<<"$out" && pass "and is listed with its tier" || fail "and is listed with its tier" "$out"

# 2: the same span is a breach when the report says the finding is CRITICAL
#    (30d): the tier follows the finding, not the entry.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0002 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0002:CRITICAL:suppressed"
out=$(gate); rc=$?
[ "$rc" -eq 1 ] && pass "CRITICAL finding tiers the exception at 30 days" || fail "CRITICAL finding tiers the exception at 30 days" "rc=$rc" "$out"
grep -q "CVE-2026-0002" <<<"$out" && grep -q "CRITICAL" <<<"$out" && grep -q "30" <<<"$out" \
  && pass "naming the exception, the tier and the ceiling" || fail "naming the exception, the tier and the ceiling" "$out"

# 3: a KEV-listed finding is tiered at the KEV ceiling whatever its severity.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0003 "$TODAY" "$(d '+20 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0003:HIGH:suppressed"
out=$(gate); rc=$?
[ "$rc" -eq 1 ] && grep -qi "KEV" <<<"$out" && grep -q "14" <<<"$out" \
  && pass "a KEV-listed finding is held to the KEV ceiling" || fail "a KEV-listed finding is held to the KEV ceiling" "rc=$rc" "$out"

# 4: an exception matching no finding is tiered by the largest ceiling.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0009 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0001:HIGH:uncovered"
out=$(gate); rc=$?
[ "$rc" -eq 0 ] && grep -qi "no finding" <<<"$out" && pass "an unmatched exception passes within the largest ceiling" || fail "an unmatched exception passes within the largest ceiling" "rc=$rc" "$out"
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0009 "$TODAY" "$(d '+100 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0001:HIGH:uncovered"
out=$(gate); rc=$?
[ "$rc" -eq 1 ] && pass "and breaches beyond it" || fail "and breaches beyond it" "rc=$rc" "$out"

# 5: an uncovered finding (the exception did not suppress) still tiers by
#    the report's severity.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0004 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0004:CRITICAL:uncovered"
out=$(gate); rc=$?
[ "$rc" -eq 1 ] && pass "severity is read from uncovered findings too" || fail "severity is read from uncovered findings too" "rc=$rc" "$out"

# 6: no KEV set is no evaluation: refuse, never pass (Req 6.59, 6.60).
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0001 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0001:HIGH:suppressed"
out=$(gate "$SB/missing.json"); rc=$?
[ "$rc" -eq 2 ] && grep -qi "KEV" <<<"$out" && pass "a missing KEV file refuses with exit 2" || fail "a missing KEV file refuses with exit 2" "rc=$rc" "$out"
echo '{ not json' > "$SB/bad.json"
out=$(gate "$SB/bad.json"); rc=$?
[ "$rc" -eq 2 ] && pass "an unparseable KEV file refuses with exit 2" || fail "an unparseable KEV file refuses with exit 2" "rc=$rc" "$out"

# 7: no accepted-risk file for the image is nothing to tier.
fresh
report "$SB/report.json" "CVE-2026-0001:HIGH:uncovered"
out=$(gate); rc=$?
[ "$rc" -eq 0 ] && pass "no exception file is a clean pass" || fail "no exception file is a clean pass" "rc=$rc" "$out"

# 8: an entry without decided_at cannot be tiered: fail by name (the lint
#    also rejects it, but the gate must not silently pass it).
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0001 "$TODAY" "$(d '+60 days')" | grep -v decided_at; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0001:HIGH:suppressed"
out=$(gate); rc=$?
[ "$rc" -eq 1 ] && grep -q "decided_at" <<<"$out" && pass "no decided_at fails by name" || fail "no decided_at fails by name" "rc=$rc" "$out"

# 9: rescan mode: every unexpired exception across every file against the
#    day's reports for that image (files named <image>__*.json), expired
#    ones skipped, KEV re-evaluated.
fresh
mkdir -p "$SB/root/image/grafana" "$SB/root/image/valkey"
{ echo "vulnerabilities:"
  entry CVE-2026-0001 "$TODAY" "$(d '+60 days')"                        # HIGH, fine
  entry CVE-2026-0005 "$(d '-100 days')" "$(d '-1 day')"                # expired: skipped even though its span breached
} > "$SB/root/triage/accepted-risk/grafana.yaml"
{ echo "vulnerabilities:"; entry CVE-2026-0003 "$TODAY" "$(d '+30 days')"; } > "$SB/root/triage/accepted-risk/valkey.yaml"   # KEV-listed, 30 > 14
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0001:HIGH:suppressed" "CVE-2026-0005:HIGH:uncovered"
compiled grafana abc123 grafana
report "$SB/reports/valkey__def456__linux-amd64.json" "CVE-2026-0003:HIGH:suppressed"
compiled valkey def456 valkey
out=$(rescan); rc=$?
[ "$rc" -eq 1 ] && pass "rescan mode fails on a breach" || fail "rescan mode fails on a breach" "rc=$rc" "$out"
grep -q "CVE-2026-0003" <<<"$out" && grep -q "valkey" <<<"$out" && pass "naming the file and exception" || fail "naming the file and exception" "$out"
grep -q "CVE-2026-0005" <<<"$out" && fail "expired exceptions are outside Req 6.51" "$out" || pass "expired exceptions are outside Req 6.51"
grep -qE "ok grafana CVE-2026-0001" <<<"$out" && pass "and the healthy one is listed ok" || fail "and the healthy one is listed ok" "$out"

# 10: rescan mode with nothing breaching exits 0 and counts.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0001 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0001:HIGH:suppressed"
compiled grafana abc123 grafana
out=$(rescan); rc=$?
[ "$rc" -eq 0 ] && grep -q "1 exception" <<<"$out" && pass "rescan mode passes and counts" || fail "rescan mode passes and counts" "rc=$rc" "$out"

# 11: a KEV file that parses but holds no trustworthy list is no KEV set
#     either (F26): a rate-limit body or an empty object would otherwise read
#     as "nothing is KEV-listed" and hand every exploited finding the widest
#     tier. The shape rule: 'vulnerabilities' is a non-empty list and the
#     feed's own 'count' equals its length. Anything else refuses by name
#     with exit 2 in both modes, saying what is wrong with the file.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0003 "$TODAY" "$(d '+20 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0003:HIGH:suppressed"
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0003:HIGH:suppressed"
compiled grafana abc123 grafana
kev_shape() { # label, body, the word the message must carry
  local label="$1" body="$2" word="$3" f="$SB/kev-shape.json" mode out rc line bad=""
  printf '%s\n' "$body" > "$f"
  for mode in gate rescan; do
    out=$($mode "$f"); rc=$?
    line=$(grep -E '^::error::check-exceptions: .*KEV' <<<"$out" | grep -F "$f" | grep -F "$word")
    [ "$rc" -eq 2 ] && [ -n "$line" ] || bad="$bad"$'\n'"$mode: rc=$rc"$'\n'"$out"
  done
  [ -z "$bad" ] && pass "a KEV file with $label refuses with exit 2 in both modes" \
    || fail "a KEV file with $label refuses with exit 2 in both modes" "$bad"
}
kev_shape "no list at all ({})"            '{}'                                                             "vulnerabilities"
kev_shape "an error body instead of a list" '{"message":"rate limited"}'                                     "vulnerabilities"
kev_shape "an empty list"                  '{"vulnerabilities":[],"count":0}'                               "vulnerabilities"
kev_shape "a count that is not its length" '{"vulnerabilities":[{"cveID":"CVE-2026-0003"},{"cveID":"CVE-2026-0007"}],"count":3}' "count"
kev_shape "no count"                       '{"vulnerabilities":[{"cveID":"CVE-2026-0003"},{"cveID":"CVE-2026-0007"}]}'           "count"
printf '%s\n' '{"vulnerabilities":[{"cveID":"CVE-2026-0003"},{"cveID":"CVE-2026-0007"}],"count":2}' > "$SB/kev-good.json"
out=$(gate "$SB/kev-good.json"); rc=$?
out2=$(rescan "$SB/kev-good.json"); rc2=$?
[ "$rc" -eq 1 ] && [ "$rc2" -eq 1 ] && grep -q "listed in CISA KEV" <<<"$out" && grep -q "listed in CISA KEV" <<<"$out2" \
  && pass "and a list with a matching count evaluates as before" || fail "and a list with a matching count evaluates as before" "gate rc=$rc" "$out" "rescan rc=$rc2" "$out2"

# 12: the shape rule at its edges (review pins), each refused by name with
#     exit 2 in both modes: a 'vulnerabilities' that is not a list (a string
#     or an object would otherwise be walked as if it were one), a count
#     SMALLER than the list (the rule is equality, not an upper bound), a
#     count of true (which a loose comparison takes for 1), and a file whose
#     top-level value is an array instead of the feed's object.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0003 "$TODAY" "$(d '+20 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0003:HIGH:suppressed"
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0003:HIGH:suppressed"
compiled grafana abc123 grafana
kev_shape "a string where the list belongs"   '{"vulnerabilities":"CVE-2026-0003","count":13}'                 "'vulnerabilities' list"
kev_shape "an object where the list belongs"  '{"vulnerabilities":{"CVE-2026-0003":{}},"count":1}'             "'vulnerabilities' list"
kev_shape "a count smaller than its length"   '{"vulnerabilities":[{"cveID":"CVE-2026-0003"},{"cveID":"CVE-2026-0007"}],"count":1}' "'count' says 1"
kev_shape "a count of true"                   '{"vulnerabilities":[{"cveID":"CVE-2026-0003"}],"count":true}'   "'count'"
kev_shape "an array at the top level"         '[{"cveID":"CVE-2026-0003"}]'                                    "'vulnerabilities' list"

# 13: expired_at is a calendar day (the time rule). An entry whose expired_at
#     is a datetime ('YYYY-MM-DD 00:00:00', which YAML reads as a datetime)
#     is refused by name in both modes, never skipped: skipped, a CRITICAL
#     whose exception runs 82 days against a 30-day ceiling is reported as
#     "0 exception(s) within their tiers".
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0006 "$TODAY" "$(d '+82 days') 00:00:00"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0006:CRITICAL:suppressed"
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0006:CRITICAL:suppressed"
compiled grafana abc123 grafana
names_the_field() { grep -F "::error::check-exceptions:" <<<"$1" | grep -F "triage/accepted-risk/grafana.yaml" | grep -F "CVE-2026-0006" | grep -qF "expired_at"; }
out=$(gate); rc=$?
[ "$rc" -ne 0 ] && names_the_field "$out" \
  && pass "gate mode refuses a datetime expired_at by name" || fail "gate mode refuses a datetime expired_at by name" "rc=$rc" "$out"
out=$(rescan); rc=$?
[ "$rc" -ne 0 ] && names_the_field "$out" \
  && pass "rescan mode refuses a datetime expired_at by name" || fail "rescan mode refuses a datetime expired_at by name" "rc=$rc" "$out"

# 14: today comes from DHC_TODAY (a plain YYYY-MM-DD, the seam lint-compat.sh
#     already has), the wall clock is only the fallback: a rescan judges
#     "unexpired" by the day it is told, so a run does not depend on which
#     side of midnight UTC it started. The dates are literals around a fixed
#     day far from the real one: read by the wall clock, the exception that
#     expired 2031-03-10 is still running and its 129 days are measured. A
#     DHC_TODAY that is not a plain ISO date is refused by name.
fresh
{ echo "vulnerabilities:"
  entry CVE-2026-0007 2030-11-01 2031-03-10                             # expired five days before the fixed day
  entry CVE-2026-0008 2031-03-05 2031-04-01                             # HIGH, 27 days, still running
} > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0007:HIGH:uncovered" "CVE-2026-0008:HIGH:suppressed"
compiled grafana abc123 grafana
out=$(DHC_TODAY=2031-03-15 rescan); rc=$?
[ "$rc" -eq 0 ] && ! grep -q "CVE-2026-0007" <<<"$out" \
  && pass "on DHC_TODAY=2031-03-15 an exception expired 2031-03-10 is outside the rescan" || fail "on DHC_TODAY=2031-03-15 an exception expired 2031-03-10 is outside the rescan" "rc=$rc" "$out"
grep -q "ok grafana CVE-2026-0008" <<<"$out" && grep -qF "1 exception(s) within their tiers" <<<"$out" \
  && pass "and the one running to 2031-04-01 is measured" || fail "and the one running to 2031-04-01 is measured" "rc=$rc" "$out"
out=$(DHC_TODAY=tomorrow rescan); rc=$?
[ "$rc" -ne 0 ] && grep -q "DHC_TODAY" <<<"$out" \
  && pass "DHC_TODAY=tomorrow is refused by name" || fail "DHC_TODAY=tomorrow is refused by name" "rc=$rc" "$out"

# --- pins from the mutation review of the time rule ---------------------------

# 15: the expiry-day boundary (owner's decision of 2026-12-01, Trivy's reading
#     product wide). expired_at is the first day without coverage: Trivy drops
#     the entry at midnight UTC at the start of expired_at, so an exception is
#     live while today < expired_at and expired when today >= expired_at. One
#     day before expired_at is the last covered day and the rescan still
#     measures the exception; on expired_at itself it is outside the rescan,
#     and so it is one day later.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0010 2031-03-01 2031-03-15; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0010:HIGH:suppressed"
compiled grafana abc123 grafana
out=$(DHC_TODAY=2031-03-14 rescan); rc=$?
[ "$rc" -eq 0 ] && grep -q "ok grafana CVE-2026-0010" <<<"$out" && grep -qF "1 exception(s) within their tiers" <<<"$out" \
  && pass "on DHC_TODAY=2031-03-14 an exception expiring 2031-03-15 is still measured (its last covered day)" || fail "on DHC_TODAY=2031-03-14 an exception expiring 2031-03-15 is still measured (its last covered day)" "rc=$rc" "$out"
out=$(DHC_TODAY=2031-03-15 rescan); rc=$?
[ "$rc" -eq 0 ] && ! grep -q "CVE-2026-0010" <<<"$out" && grep -qF "0 exception(s) within their tiers" <<<"$out" \
  && pass "on DHC_TODAY=2031-03-15 an exception expiring 2031-03-15 is outside the rescan" || fail "on DHC_TODAY=2031-03-15 an exception expiring 2031-03-15 is outside the rescan" "rc=$rc" "$out"
out=$(DHC_TODAY=2031-03-16 rescan); rc=$?
[ "$rc" -eq 0 ] && ! grep -q "CVE-2026-0010" <<<"$out" && grep -qF "0 exception(s) within their tiers" <<<"$out" \
  && pass "and one day later, on DHC_TODAY=2031-03-16, as well" || fail "and one day later, on DHC_TODAY=2031-03-16, as well" "rc=$rc" "$out"

# 16: a DHC_TODAY that is not a plain ISO date ends the run with exit 2, the
#     code of a non-evaluation (the one a missing KEV set has), and not with
#     exit 1, the code of a breach that was measured. In both modes.
out=$(DHC_TODAY=tomorrow rescan); rc=$?
[ "$rc" -eq 2 ] && grep -q "DHC_TODAY" <<<"$out" \
  && pass "rescan mode refuses DHC_TODAY=tomorrow with exit 2" || fail "rescan mode refuses DHC_TODAY=tomorrow with exit 2" "rc=$rc" "$out"
report "$SB/report.json" "CVE-2026-0010:HIGH:suppressed"
out=$(DHC_TODAY=20261224 gate); rc=$?
[ "$rc" -eq 2 ] && grep -q "DHC_TODAY" <<<"$out" \
  && pass "gate mode refuses DHC_TODAY=20261224 with exit 2" || fail "gate mode refuses DHC_TODAY=20261224 with exit 2" "rc=$rc" "$out"

# 17: decided_at is a calendar day as well. Written with a time of day (YAML
#     reads '2031-03-01 10:00:00' as a datetime) it is refused by name in both
#     modes, never cut to its day: cut, the 19 days would be measured from a
#     day nobody wrote and reported as within the ceiling.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0011 "2031-03-01 10:00:00" 2031-03-20; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/report.json" "CVE-2026-0011:HIGH:suppressed"
report "$SB/reports/grafana__abc123__linux-amd64.json" "CVE-2026-0011:HIGH:suppressed"
compiled grafana abc123 grafana
names_decided_at() { grep -F "::error::check-exceptions:" <<<"$1" | grep -F "triage/accepted-risk/grafana.yaml" | grep -F "CVE-2026-0011" | grep -qF "decided_at"; }
out=$(DHC_TODAY=2031-03-05 gate); rc=$?
[ "$rc" -eq 1 ] && names_decided_at "$out" \
  && pass "gate mode refuses a decided_at with a time of day by name" || fail "gate mode refuses a decided_at with a time of day by name" "rc=$rc" "$out"
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] && names_decided_at "$out" \
  && pass "rescan mode refuses a decided_at with a time of day by name" || fail "rescan mode refuses a decided_at with a time of day by name" "rc=$rc" "$out"

# --- F25: a report belongs to the definition its digest was compiled under ----

# 18: two definitions publish to one repository (image/valkey-compat publishes
#     to .../valkey), so the report file key, the repository's short name, does
#     not say whose report it is. The compile report of the digest does: its
#     'image' is the definition. Two digests of the valkey repository, one
#     compiled as valkey and one as valkey-compat; the same finding is CRITICAL
#     in the compat digest's report and HIGH in the valkey digest's. A 60-day
#     exception in valkey-compat.yaml is held to the 30-day CRITICAL ceiling
#     (by file name it finds no report and passes on the largest ceiling), and
#     the same exception in valkey.yaml instead passes on the 90-day HIGH
#     ceiling (by file name the compat report is read too and refuses it).
two_valkey_digests() { # the exception file's definition
  fresh
  mkdir -p "$SB/root/image/valkey" "$SB/root/image/valkey-compat"
  { echo "vulnerabilities:"; entry CVE-2026-0012 2031-03-01 2031-04-30; } > "$SB/root/triage/accepted-risk/$1.yaml"
  report "$SB/reports/valkey__3f9c1d7ab204__linux-amd64.json" "CVE-2026-0012:HIGH:suppressed"
  compiled valkey 3f9c1d7ab204 valkey
  report "$SB/reports/valkey__6e080491a512__linux-amd64.json" "CVE-2026-0012:CRITICAL:suppressed"
  compiled valkey 6e080491a512 valkey-compat
}
two_valkey_digests valkey-compat
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] && grep -F "::error::check-exceptions: triage/accepted-risk/valkey-compat.yaml: CVE-2026-0012 runs 60 days" <<<"$out" | grep -qF "over its 30-day ceiling (CRITICAL in the scan report)" \
  && pass "an exception in valkey-compat.yaml is tiered by the digest compiled as valkey-compat (CRITICAL, 30 days)" \
  || fail "an exception in valkey-compat.yaml is tiered by the digest compiled as valkey-compat (CRITICAL, 30 days)" "rc=$rc" "$out"
two_valkey_digests valkey
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 0 ] && grep -qF "check-exceptions: ok valkey CVE-2026-0012: 60 days within the 90-day ceiling (HIGH in the scan report)" <<<"$out" \
  && pass "and the same exception in valkey.yaml is tiered by the digest compiled as valkey only (HIGH, 90 days)" \
  || fail "and the same exception in valkey.yaml is tiered by the digest compiled as valkey only (HIGH, 90 days)" "rc=$rc" "$out"

# 19: in rescan mode the pairing of compile reports and Trivy reports fails
#     closed (review M2 of F25). (a) A compile report that is not readable JSON
#     or carries no 'image' string is an error by name with exit 1, not a
#     warning: its digest's findings would be tiered against nothing. (b) So is
#     a Trivy report in the reports directory whose '<key>__<hex>' stem no
#     compile report claims. (c) Two digests of ONE definition, the finding
#     HIGH in one report and CRITICAL in the other: the exception is tiered
#     CRITICAL whichever order the files sort in. (d) The old four-argument
#     rescan call is a usage error (exit 2). (e) A definition with an exception
#     file and no compile report naming it stays a warning, with the largest
#     ceiling.
names_error() { grep -F "::error::check-exceptions:" <<<"$1" | grep -qF "$2"; }
pairing_base() { # one healthy grafana digest and one 27-day HIGH exception for it
  fresh
  { echo "vulnerabilities:"; entry CVE-2026-0013 2031-03-01 2031-03-28; } > "$SB/root/triage/accepted-risk/grafana.yaml"
  report "$SB/reports/grafana__abc123abc123__linux-amd64.json" "CVE-2026-0013:HIGH:suppressed"
  compiled grafana abc123abc123 grafana
}
# (a) not readable JSON
pairing_base
echo '{ not json' > "$SB/vex/valkey__3f9c1d7ab204.report.json"
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] && names_error "$out" "$SB/vex/valkey__3f9c1d7ab204.report.json" \
  && pass "a compile report that is not readable JSON is an error by name (exit 1)" \
  || fail "a compile report that is not readable JSON is an error by name (exit 1)" "rc=$rc" "$out"
# (a) no 'image' string
pairing_base
printf '{"image": 7, "product": "valkey"}\n' > "$SB/vex/valkey__3f9c1d7ab204.report.json"
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] && names_error "$out" "$SB/vex/valkey__3f9c1d7ab204.report.json" \
  && pass "a compile report with no 'image' string is an error by name (exit 1)" \
  || fail "a compile report with no 'image' string is an error by name (exit 1)" "rc=$rc" "$out"
# (b) a Trivy report no compile report claims
pairing_base
report "$SB/reports/valkey__6e080491a512__linux-arm64.json" "CVE-2026-0013:CRITICAL:uncovered"
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] && names_error "$out" "$SB/reports/valkey__6e080491a512__linux-arm64.json" \
  && pass "a Trivy report whose stem no compile report claims is an error by name (exit 1)" \
  || fail "a Trivy report whose stem no compile report claims is an error by name (exit 1)" "rc=$rc" "$out"
# (c) two digests of one definition, either sort order
two_digests_one_definition() { # hex of the HIGH digest, hex of the CRITICAL digest
  fresh
  { echo "vulnerabilities:"; entry CVE-2026-0014 2031-03-01 2031-04-30; } > "$SB/root/triage/accepted-risk/valkey.yaml"
  report "$SB/reports/valkey__$1__linux-amd64.json" "CVE-2026-0014:HIGH:suppressed"
  compiled valkey "$1" valkey
  report "$SB/reports/valkey__$2__linux-amd64.json" "CVE-2026-0014:CRITICAL:suppressed"
  compiled valkey "$2" valkey
}
bad=""
for order in "3f9c1d7ab204 6e080491a512" "6e080491a512 3f9c1d7ab204"; do
  # shellcheck disable=SC2086
  two_digests_one_definition $order
  out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
  [ "$rc" -eq 1 ] && grep -F "::error::check-exceptions: triage/accepted-risk/valkey.yaml: CVE-2026-0014 runs 60 days" <<<"$out" | grep -qF "over its 30-day ceiling (CRITICAL in the scan report)" \
    || bad="$bad"$'\n'"HIGH then CRITICAL digest = $order: rc=$rc"$'\n'"$out"
done
[ -z "$bad" ] && pass "two digests of one definition tier the exception CRITICAL in either sort order" \
  || fail "two digests of one definition tier the exception CRITICAL in either sort order" "$bad"
# (d) the old four-argument call
pairing_base
out=$(DHC_TODAY=2031-03-05 "$CE" rescan "$SB/root" "$SB/reports" "$SB/kev.json" 2>&1); rc=$?
[ "$rc" -eq 2 ] && names_error "$out" "usage: check-exceptions.sh rescan" \
  && pass "the old four-argument rescan call is a usage error (exit 2)" \
  || fail "the old four-argument rescan call is a usage error (exit 2)" "rc=$rc" "$out"
# (e) an exception file whose definition no compile report names
pairing_base
{ echo "vulnerabilities:"; entry CVE-2026-0015 2031-03-01 2031-04-30; } > "$SB/root/triage/accepted-risk/valkey-compat.yaml"
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 0 ] \
  && grep -qxF "::warning::check-exceptions: triage/accepted-risk/valkey-compat.yaml: no compile report in $SB/vex names the definition valkey-compat, so no report is read for it and its exceptions get the largest applicable ceiling" <<<"$out" \
  && grep -qF "check-exceptions: ok valkey-compat CVE-2026-0015: 60 days within the 90-day ceiling (no finding matched, largest applicable ceiling)" <<<"$out" \
  && pass "a definition no compile report names stays a warning with the largest ceiling" \
  || fail "a definition no compile report names stays a warning with the largest ceiling" "rc=$rc" "$out"

# 20: in rescan mode a breach does not hide a pairing error (F25). One
#     exception over its ceiling (a CRITICAL finding, 60 days against 30) AND
#     one Trivy report no compile report claims: the run exits 1 and prints
#     BOTH the breach line and the error naming the unpaired report. Printed
#     one at a time, the pairing error would show up only on the run after the
#     breach is cleared, and until then the unclaimed report's findings are
#     tiered against nothing without anyone being told.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0016 2031-03-01 2031-04-30; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/reports/grafana__abc123abc123__linux-amd64.json" "CVE-2026-0016:CRITICAL:suppressed"
compiled grafana abc123abc123 grafana
report "$SB/reports/valkey__6e080491a512__linux-arm64.json" "CVE-2026-0016:CRITICAL:uncovered"
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] \
  && grep -F "::error::check-exceptions: triage/accepted-risk/grafana.yaml: CVE-2026-0016 runs 60 days" <<<"$out" | grep -qF "over its 30-day ceiling (CRITICAL in the scan report)" \
  && names_error "$out" "report $SB/reports/valkey__6e080491a512__linux-arm64.json is claimed by no compile report" \
  && pass "a breach and an unpaired report in one rescan run are both printed (exit 1)" \
  || fail "a breach and an unpaired report in one rescan run are both printed (exit 1)" "rc=$rc" "$out"

# 21: in rescan mode a claimed Trivy report that is not readable JSON is an
#     error by name with exit 1 (F25, N44), never skipped in silence: skipped,
#     its CRITICAL finding (30 days) is not seen and the 60-day exception is
#     tiered by the largest ceiling. The closing line that counts the reports
#     that could not be paired is pinned on a run with one unpaired report; the
#     unreadable report IS paired, so its run must not print that line in the
#     wording that says only "paired".
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0017 2031-03-01 2031-04-30; } > "$SB/root/triage/accepted-risk/grafana.yaml"
report "$SB/whole.json" "CVE-2026-0017:CRITICAL:suppressed"
head -c 60 "$SB/whole.json" > "$SB/reports/grafana__abc123abc123__linux-amd64.json"
compiled grafana abc123abc123 grafana
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] && names_error "$out" "report $SB/reports/grafana__abc123abc123__linux-amd64.json cannot be read" \
  && pass "a claimed Trivy report holding truncated JSON is an error by name (exit 1)" \
  || fail "a claimed Trivy report holding truncated JSON is an error by name (exit 1)" "rc=$rc" "$out"
! grep -qF "could not be paired with a definition, so" <<<"$out" \
  && pass "and is not counted as a report that could not be paired" \
  || fail "and is not counted as a report that could not be paired" "$out"
pairing_base
report "$SB/reports/valkey__6e080491a512__linux-arm64.json" "CVE-2026-0013:CRITICAL:uncovered"
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] && grep -qE '^::error::check-exceptions: 1 report\(s\) could not be paired with a definition.*, so the tiers are not fully evaluated \(Req 6\.51\)$' <<<"$out" \
  && pass "one unpaired report closes the run with the count line (1 report(s) could not be paired)" \
  || fail "one unpaired report closes the run with the count line (1 report(s) could not be paired)" "rc=$rc" "$out"

# 22: in rescan mode a claimed Trivy report that is valid JSON but not an
#     object ([]) holds no findings to read either (F25): exit 1 and the same
#     named line as an unreadable report, not a Python traceback.
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0018 2031-03-01 2031-04-30; } > "$SB/root/triage/accepted-risk/grafana.yaml"
echo '[]' > "$SB/reports/grafana__abc123abc123__linux-amd64.json"
compiled grafana abc123abc123 grafana
out=$(DHC_TODAY=2031-03-05 rescan); rc=$?
[ "$rc" -eq 1 ] \
  && grep -qxF "::error::check-exceptions: report $SB/reports/grafana__abc123abc123__linux-amd64.json cannot be read, so its findings are missing from the tiers" <<<"$out" \
  && ! grep -qF "Traceback" <<<"$out" \
  && pass "a claimed Trivy report that is JSON but not an object is the same error by name, no traceback (exit 1)" \
  || fail "a claimed Trivy report that is JSON but not an object is the same error by name, no traceback (exit 1)" "rc=$rc" "$out"

# 23: in gate mode a scan report that cannot be read is refused by name, never
#     skipped (owner's decision 1A of 2026-12-01; F21, F22, F33, F34). Skipped,
#     its findings are unseen and the exception passes on the largest ceiling:
#     a trivy.json holding 'Internal Server Error' would pass the tier check in
#     silence. A Trivy report is an object with SchemaVersion; Trivy 0.76.1
#     writes Results with omitempty (pkg/types/report.go), so a clean image's
#     report may carry no Results key at all, and that is a readable report
#     with no findings. Refused: missing, empty, not JSON, JSON but not an
#     object, an object without SchemaVersion ({} or {"Results": []}: not a
#     Trivy report), Results present but not a list, a Results entry that is
#     not an object. Each is one ::error line naming the file, exit 1 (the
#     gate stays closed), no traceback. The exception here (60 days, no
#     finding, largest ceiling 90) passes on a readable report.
bad=""
for kind in missing empty text array empty-object results-no-schema results-not-list result-not-object; do
  fresh
  { echo "vulnerabilities:"; entry CVE-2026-0019 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
  case "$kind" in
    missing)           : ;;
    empty)             : > "$SB/report.json" ;;
    text)              echo 'Internal Server Error' > "$SB/report.json" ;;
    array)             echo '[]' > "$SB/report.json" ;;
    empty-object)      echo '{}' > "$SB/report.json" ;;
    results-no-schema) echo '{"Results": []}' > "$SB/report.json" ;;
    results-not-list)  echo '{"SchemaVersion": 2, "Results": "none"}' > "$SB/report.json" ;;
    result-not-object) echo '{"SchemaVersion": 2, "Results": ["x"]}' > "$SB/report.json" ;;
  esac
  out=$(gate); rc=$?
  named=$(grep -F "::error::check-exceptions:" <<<"$out" | grep -cF "$SB/report.json")
  [ "$rc" -eq 1 ] && [ "$named" -eq 1 ] && ! grep -qF "Traceback" <<<"$out" \
    || bad="$bad"$'\n'"$kind: rc=$rc, error lines naming the report=$named"$'\n'"$out"
done
[ -z "$bad" ] && pass "gate mode refuses a missing, empty, non-JSON, non-object, SchemaVersion-less or malformed-Results report by name (exit 1, no traceback)" \
  || fail "gate mode refuses a missing, empty, non-JSON, non-object, SchemaVersion-less or malformed-Results report by name (exit 1, no traceback)" "$bad"
fresh
{ echo "vulnerabilities:"; entry CVE-2026-0019 "$TODAY" "$(d '+60 days')"; } > "$SB/root/triage/accepted-risk/grafana.yaml"
echo '{"SchemaVersion": 2, "ArtifactName": "grafana"}' > "$SB/report.json"
out=$(gate); rc=$?
[ "$rc" -eq 0 ] && ! grep -qF "::error::" <<<"$out" \
  && grep -qxF "check-exceptions: ok grafana CVE-2026-0019: 60 days within the 90-day ceiling (no finding matched, largest applicable ceiling)" <<<"$out" \
  && pass "a clean report with SchemaVersion and no Results key is readable: the exception passes (exit 0)" \
  || fail "a clean report with SchemaVersion and no Results key is readable: the exception passes (exit 0)" "rc=$rc" "$out"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all check-exceptions tests passed"
