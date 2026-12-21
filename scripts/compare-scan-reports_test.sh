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

# 2: the findings are compared whole. Each row is one jq filter on today's
#    predicate against the one attested the day before. Any field of a finding,
#    reported or suppressed, that is another, and any finding more or fewer, is
#    a change; the order the scanner lists them in is none.
# findings_row <name> <changed|unchanged> <filter on today's> [filter on both]
findings_row() {
  local both="${4:-.}" out rc
  fresh
  predicate "$SB/attested.json" 2026-12-15 "$both"
  predicate "$SB/today.json" "$TODAY" "$both | $3"
  out=$(run 7); rc=$?
  if [ "$2" = changed ]; then
    [ "$rc" -eq 1 ] && [[ "$out" == "changed: findings"* ]] && [[ "$out" != *$'\n'* ]] \
      && pass "$1: changed" \
      || fail "$1: rc=$rc, expected 1 and one line 'changed: findings...'" "$out"
  else
    [ "$rc" -eq 0 ] && [ "$out" = "unchanged" ] \
      && pass "$1: unchanged" \
      || fail "$1: rc=$rc, expected 0 and 'unchanged'" "$out"
  fi
  rm -rf "$SB"
}
REPORTED='.scanner.result.Results[0].Vulnerabilities'
SUPPRESSED='.scanner.result.Results[0].ExperimentalModifiedFindings'
SECOND="$REPORTED += [$REPORTED[0] | .VulnerabilityID = \"CVE-2026-3003\"]"
SECOND_TARGET='.scanner.result.Results += [.scanner.result.Results[0]
  | .Target = "usr/share/grafana/bin/grafana-cli"
  | .Vulnerabilities[0].VulnerabilityID = "CVE-2026-3003"
  | del(.ExperimentalModifiedFindings)]'
findings_row "a reported finding added" changed "$SECOND"
findings_row "the reported finding gone" changed "del($REPORTED)"
findings_row "reported, another VulnerabilityID" changed "$REPORTED[0].VulnerabilityID = \"CVE-2026-3003\""
findings_row "reported, another PURL" changed "$REPORTED[0].PkgIdentifier.PURL = \"pkg:golang/golang.org/x/net@v0.50.0#http2\""
findings_row "reported, another PkgName" changed "$REPORTED[0].PkgName = \"golang.org/x/crypto\""
findings_row "reported, another InstalledVersion" changed "$REPORTED[0].InstalledVersion = \"v0.49.0\""
findings_row "reported, another FixedVersion" changed "$REPORTED[0].FixedVersion = \"0.52.0\""
findings_row "reported, another Severity" changed "$REPORTED[0].Severity = \"HIGH\""
findings_row "the reported finding now suppressed" changed "$SUPPRESSED += [{Type: \"vulnerability\", Status: \"not_affected\", Source: \"OpenVEX\", Statement: \"vulnerable_code_not_in_execute_path\", Finding: $REPORTED[0]}] | del($REPORTED)"
findings_row "suppressed, another Status" changed "$SUPPRESSED[0].Status = \"fixed\""
findings_row "suppressed, another Source" changed "$SUPPRESSED[0].Source = \".trivyignore.yaml\""
findings_row "suppressed, another Statement" changed "$SUPPRESSED[0].Statement = \"vulnerable_code_not_present\""
findings_row "the suppressed finding gone" changed "del($SUPPRESSED)"
findings_row "two reported findings in another order" unchanged "$REPORTED |= reverse" "$SECOND"
findings_row "two targets in another order" unchanged '.scanner.result.Results |= reverse' "$SECOND_TARGET"

# 3: the same findings, but the attested record is as old as the maximum age or
#    older: a change. The age is whole calendar days in UTC, today's day minus
#    the day of the attested .metadata.scanFinishedOn, so the hour a rescan
#    runs at does not matter. An age that cannot be read or trusted (no time,
#    no readable time, a time in the future) is never "unchanged". Only
#    scanFinishedOn moves: every other time in the record stays one day old.
# age_row <name> <changed|unchanged> <maximum age> <filter on the attested>
age_row() {
  local out rc
  fresh
  predicate "$SB/attested.json" 2026-12-15 "$4"
  predicate "$SB/today.json" "$TODAY"
  out=$(run "$3"); rc=$?
  if [ "$2" = changed ]; then
    [ "$rc" -eq 1 ] && [[ "$out" == "changed: age"* ]] && [[ "$out" != *$'\n'* ]] \
      && pass "$1: changed" \
      || fail "$1: rc=$rc, expected 1 and one line 'changed: age...'" "$out"
  else
    [ "$rc" -eq 0 ] && [ "$out" = "unchanged" ] \
      && pass "$1: unchanged" \
      || fail "$1: rc=$rc, expected 0 and 'unchanged'" "$out"
  fi
  rm -rf "$SB"
}
FINISHED='.metadata.scanFinishedOn'
age_row "attested 6 days before, at 00:00:01Z, maximum 7" unchanged 7 "$FINISHED = \"2026-12-10T00:00:01Z\""
age_row "attested 7 days before, at 23:59:59Z, maximum 7" changed 7 "$FINISHED = \"2026-12-09T23:59:59Z\""
age_row "attested 30 days before, maximum 7" changed 7 "$FINISHED = \"2026-11-16T02:13:36.914014438Z\""
age_row "attested at +02:00, 7 days before by its UTC day, maximum 7" changed 7 "$FINISHED = \"2026-12-10T01:00:00+02:00\""
age_row "attested without a scan time" changed 7 "del($FINISHED)"
age_row "attested with a scan time that is no time" changed 7 "$FINISHED = \"not a time\""
age_row "attested tomorrow" changed 7 "$FINISHED = \"2026-12-17T00:00:01Z\""
age_row "attested today, maximum 0" changed 0 "$FINISHED = \"2026-12-16T00:00:01Z\""

# 4: a damaged predicate, on either side, never answers "unchanged": exit 2 and
#    an ::error:: line. A list of another type is damage too, also when both
#    sides carry the same damage and so compare equal. A list that is absent or
#    null is none: Trivy omits it when it is empty.
# damage <file> <empty|broken|jq filter>: damages one predicate in place.
damage() {
  case "$2" in
    empty) : > "$1" ;;
    broken) echo '{"scanner": {"result": ' > "$1" ;;
    *) jq "$2" "$1" > "$1.damaged" && mv "$1.damaged" "$1" ;;
  esac
}
# damaged_row <name> <damage> <side>...: one check per side, attested, today or both
damaged_row() {
  local name="$1" how="$2" side out rc
  shift 2
  for side in "$@"; do
    fresh
    predicate "$SB/attested.json" 2026-12-15
    predicate "$SB/today.json" "$TODAY"
    [ "$side" = today ] || damage "$SB/attested.json" "$how"
    [ "$side" = attested ] || damage "$SB/today.json" "$how"
    out=$(run 7); rc=$?
    [ "$rc" -eq 2 ] && grep -q '^::error::compare-scan-reports:' <<< "$out" && ! grep -qx 'unchanged' <<< "$out" \
      && pass "$name, $side: refused" \
      || fail "$name, $side: rc=$rc, expected 2 and a line '::error::compare-scan-reports:...'" "$out"
    rm -rf "$SB"
  done
}
damaged_row "an empty file" empty attested today
damaged_row "broken JSON" broken attested today
damaged_row "no .scanner.result" 'del(.scanner.result)' attested today
damaged_row "Results a string" '.scanner.result.Results = "none"' attested today both
damaged_row "Vulnerabilities a string" "$REPORTED = \"none\"" attested today both
damaged_row "ExperimentalModifiedFindings an object" "$SUPPRESSED |= {first: .[0]}" attested today both
findings_row "no Results on both sides" unchanged . 'del(.scanner.result.Results)'

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all compare-scan-reports tests passed"
