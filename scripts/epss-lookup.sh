#!/usr/bin/env bash
# epss-lookup.sh <cves-file> <out.json>
#
# The rescan's EPSS lookup (F18). <cves-file> holds one id per line; only the
# lines starting with CVE- are asked (EPSS scores CVEs only, a GHSA id is
# never sent). One curl call to FIRST.org for those ids, comma-joined; curl
# itself retries (--retry 3), fails on an HTTP error (-f) and is bounded in
# time (--max-time). The answer is written to <out.json> through a temporary
# file moved into place.
#
# The behaviour arrives test first, see scripts/epss-lookup_test.sh.
set -euo pipefail

CVES_FILE="$1"
OUT="$2"
EPSS_URL="https://api.first.org/data/v1/epss"

ids=$(grep '^CVE-' "$CVES_FILE" | paste -sd, -)

tmp=$(mktemp "$OUT.XXXXXX")
trap 'rm -f "$tmp"' EXIT
curl -sSf --retry 3 --max-time 30 -o "$tmp" "$EPSS_URL?cve=$ids"
mv "$tmp" "$OUT"
