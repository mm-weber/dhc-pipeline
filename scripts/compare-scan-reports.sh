#!/usr/bin/env bash
# compare-scan-reports.sh <attested predicate.json> <today's predicate.json> <max age in days>
#
# Decides whether today's scan report of a platform manifest has to be
# attested, or the attested one is kept (Req 6.42 as amended 2026-12-21; track
# attest-on-change_20261218, FR-2). Both files are bare vuln predicates
# (https://cosign.sigstore.dev/attestation/vuln/v1). A newer scanner or
# database version alone is no change (the owner's answer of 2026-12-21), so
# an ordinary day signs nothing again.
# Not implemented yet: the comparison of the findings and the age of the
# attested report. Until then every pair of existing files is "unchanged".
# Exit 0: unchanged, prints "unchanged". Exit 1: changed, prints
# "changed: <reason>". Exit 2: usage, a missing argument or file.
set -uo pipefail
[ "$#" -eq 3 ] || { echo "::error::compare-scan-reports: usage: compare-scan-reports.sh <attested predicate.json> <today's predicate.json> <max age in days>" >&2; exit 2; }
for file in "$1" "$2"; do
  [ -f "$file" ] || { echo "::error::compare-scan-reports: predicate '$file' does not exist" >&2; exit 2; }
done
echo "unchanged"
