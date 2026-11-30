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
# followed by one closing line with the count.
#
# Exit codes:
#   0  the record names no manifest
#   1  the record names at least one unscanned manifest
#   2  usage
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: check-unscanned.sh <record file>" >&2; exit 2; }

n=0
while IFS=$'\t' read -r ref platform index || [ -n "$ref" ]; do
  [ -n "$ref" ] || continue
  echo "::error::rescan: ${ref} (${platform}) was not scanned today; its digest ${index} keeps yesterday's attested report and OpenVEX document and gets no issue for a new finding (Req 2.22, 6.3, 6.42)"
  n=$((n+1))
done < "$1"

echo "${n} platform manifest(s) not scanned"
[ "$n" -eq 0 ]
