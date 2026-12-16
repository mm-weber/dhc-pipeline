#!/usr/bin/env bash
# check-unscanned.sh <record file>
#
# The final step of the daily rescan (finding F9, cluster 3.3 "rescan reads
# fail closed"; Req 2.22, 6.3, 6.42). The scan step skips and counts a platform
# manifest whose scan failed, so that every other image still gets its run;
# this step reads the count back and makes the run red. Without it a failed
# scan is an empty answer: the digest keeps yesterday's attested report and
# OpenVEX document, gets no issue for a new finding, and the run stays green.
#
# Contract: <record file> is the TSV the scan step writes (always written,
# empty on a good day), one line per platform manifest whose scan failed:
#   <repository>@<manifest digest> TAB <platform> TAB <index digest>
# Blank lines are not manifests. Each manifest is named in one ::error:: line,
# followed by one closing line with the count. A record that does not exist is
# not an empty record: the scan step writes it on every run, so without it
# nobody can say that every manifest was scanned. It gets one ::error:: line
# that names the path, and no count line (a count of 0 would read as "every
# manifest was scanned").
#
# Exit codes:
#   0  the record exists and names no manifest
#   1  the record names at least one unscanned manifest, or it is missing
#   2  usage
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: check-unscanned.sh <record file>" >&2; exit 2; }

[ -e "$1" ] || { echo "::error::rescan: the record of unscanned platform manifests $1 is missing; the scan step writes it on every run, so without it nobody can say that every platform manifest was scanned (Req 2.22)"; exit 1; }

n=0
while IFS=$'\t' read -r ref platform index || [ -n "$ref" ]; do
  [ -n "$ref" ] || continue
  echo "::error::rescan: ${ref} (${platform}) was not scanned today; its digest ${index} keeps yesterday's attested report and OpenVEX document, and a supported digest gets no issue for a new finding (Req 2.22, 6.3, 6.42)"
  n=$((n+1))
done < "$1"

echo "${n} platform manifest(s) not scanned"
[ "$n" -eq 0 ]
