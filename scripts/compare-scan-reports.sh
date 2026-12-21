#!/usr/bin/env bash
# compare-scan-reports.sh <attested predicate.json> <today's predicate.json> <max age in days>
#
# Decides whether today's scan report of a platform manifest has to be
# attested, or the attested one is kept (Req 6.42 as amended 2026-12-21; track
# attest-on-change_20261218, FR-2). Both files are bare vuln predicates
# (https://cosign.sigstore.dev/attestation/vuln/v1). A newer scanner or
# database version alone is no change (the owner's answer of 2026-12-21), so
# an ordinary day signs nothing again.
# The findings, reported and suppressed, are compared whole; their order is no
# change.
# Not implemented yet: the age of the attested report. Until then the maximum
# age is required but not read, and equal findings of any age are "unchanged".
# Exit 0: unchanged, prints "unchanged". Exit 1: changed, prints
# "changed: <reason>". Exit 2: usage, a missing argument or file, a predicate
# that cannot be read or has no scan result.
set -uo pipefail
[ "$#" -eq 3 ] || { echo "::error::compare-scan-reports: usage: compare-scan-reports.sh <attested predicate.json> <today's predicate.json> <max age in days>" >&2; exit 2; }
for file in "$1" "$2"; do
  [ -f "$file" ] || { echo "::error::compare-scan-reports: predicate '$file' does not exist" >&2; exit 2; }
done

# findings <predicate.json>: one line per finding, sorted, duplicates kept.
# Slurped, because jq answers an empty file with no output and exit 0.
findings() {
  jq -cs '
    def fields: [.VulnerabilityID, .PkgName, .PkgIdentifier.PURL, .InstalledVersion, .FixedVersion, .Severity];
    if length == 1 and (.[0].scanner.result | type) == "object" then .[0].scanner.result
    else error("no single predicate with an object at .scanner.result") end
    | .Results[]?
    | .Target as $target
    | (.Vulnerabilities[]? | [$target, "reported"] + fields),
      (.ExperimentalModifiedFindings[]?
        | [$target, "suppressed"] + (.Finding | fields) + [.Status, .Source, .Statement])
  ' < "$1" | LC_ALL=C sort \
    || { echo "::error::compare-scan-reports: predicate '$1' cannot be read as a scan report" >&2; return 2; }
}
attested=$(findings "$1") || exit 2
today=$(findings "$2") || exit 2

if [ "$attested" != "$today" ]; then
  # grep counts the findings only: an empty list still is one empty line.
  new=$(LC_ALL=C comm -13 <(printf '%s\n' "$attested") <(printf '%s\n' "$today") | grep -c .)
  gone=$(LC_ALL=C comm -23 <(printf '%s\n' "$attested") <(printf '%s\n' "$today") | grep -c .)
  echo "changed: findings, $new new and $gone gone"
  exit 1
fi
echo "unchanged"
