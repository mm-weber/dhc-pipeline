#!/usr/bin/env bash
# Tests for scripts/compare-scan-reports.sh: whether today's scan report of a
# platform manifest has to be attested, read from the attested vuln predicate
# and today's. The findings, reported and suppressed, are compared whole, and
# an attested record of the maximum age or older counts as a change (track
# attest-on-change_20261218, FR-2, Req 6.42). Exit 0 is unchanged, 1 changed,
# 2 usage.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
COMPARE="$HERE/compare-scan-reports.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

TODAY="2026-12-16"

# predicate <file> <scan day> [jq filter]: one bare cosign vuln predicate with
# one reported and one suppressed finding, its scan time, report time and
# database version all of that day. The filter changes single fields of it,
# e.g. '.scanner.result.Results[0].Vulnerabilities[0].Severity = "HIGH"'.
predicate() {
  jq -n --arg day "$2" '{
    invocation: {uri: "", event_id: "", "builder.id": ""},
    scanner: {
      uri: "pkg:github/aquasecurity/trivy@0.77.0",
      version: "0.77.0",
      db: {uri: "ghcr.io/aquasecurity/trivy-db:2", version: ($day + "T01:13:46.649904606Z")},
      result: {
        SchemaVersion: 2,
        CreatedAt: ($day + "T02:05:34.148721006Z"),
        ArtifactName: "ghcr.io/acme/dhc/grafana@sha256:1111111111111111111111111111111111111111111111111111111111111111",
        Results: [{
          Target: "usr/share/grafana/bin/grafana", Class: "lang-pkgs", Type: "gobinary",
          Vulnerabilities: [{
            VulnerabilityID: "CVE-2026-1001",
            PkgName: "golang.org/x/net",
            PkgIdentifier: {PURL: "pkg:golang/golang.org/x/net@v0.50.0"},
            InstalledVersion: "v0.50.0",
            FixedVersion: "0.51.0",
            Severity: "MEDIUM"}],
          ExperimentalModifiedFindings: [{
            Type: "vulnerability",
            Status: "not_affected",
            Source: "OpenVEX",
            Statement: "vulnerable_code_not_in_execute_path",
            Finding: {
              VulnerabilityID: "CVE-2026-2002",
              PkgName: "github.com/getkin/kin-openapi",
              PkgIdentifier: {PURL: "pkg:golang/github.com/getkin/kin-openapi@v0.133.0"},
              InstalledVersion: "v0.133.0",
              FixedVersion: "0.134.0",
              Severity: "HIGH"}}]}]}},
    metadata: {
      scanStartedOn: ($day + "T02:13:36.914014438Z"),
      scanFinishedOn: ($day + "T02:13:36.914014438Z")}}' | jq "${3:-.}" > "$1"
}

fresh() { SB=$(mktemp -d); }
run() { DHC_TODAY="$TODAY" "$COMPARE" "$SB/attested.json" "$SB/today.json" "$1" 2>&1; }

# 1: the same findings, one reported and one suppressed, attested yesterday;
#    only the database version, the report's CreatedAt and the scan time are
#    another. That is every ordinary day, and a newer database alone is no
#    change (the owner's answer C of 2026-12-21), so nothing is signed again.
fresh
predicate "$SB/attested.json" 2026-12-15
predicate "$SB/today.json" "$TODAY"
out=$(run 7); rc=$?
[ "$rc" -eq 0 ] && [ "$out" = "unchanged" ] \
  && pass "same findings, another database version and scan time, one day old: unchanged" \
  || fail "same findings, one day old: rc=$rc, expected 0 and 'unchanged'" "$out"
rm -rf "$SB"

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all compare-scan-reports tests passed"
