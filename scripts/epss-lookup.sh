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
# When curl fails (its retries are used up): no <out.json> is left, an earlier
# one is removed (a stale score file must not be read as today's), one
# '::warning::epss-lookup: ...' line goes to stderr and the exit code is 3, so
# the caller files the issues with the EPSS cell "unavailable".
#
# The behaviour arrives test first, see scripts/epss-lookup_test.sh.
set -euo pipefail

CVES_FILE="$1"
OUT="$2"
EPSS_URL="https://api.first.org/data/v1/epss"

ids=$(grep '^CVE-' "$CVES_FILE" | paste -sd, -)

tmp=$(mktemp "$OUT.XXXXXX")
trap 'rm -f "$tmp"' EXIT
if ! curl -sSf --retry 3 --max-time 30 -o "$tmp" "$EPSS_URL?cve=$ids"; then
  rm -f "$OUT"
  echo "::warning::epss-lookup: the EPSS lookup failed (curl), no scores for this run" >&2
  exit 3
fi
mv "$tmp" "$OUT"
