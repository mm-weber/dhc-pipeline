#!/usr/bin/env bash
# epss-lookup.sh <cves-file> <out.json>
#
# The rescan's EPSS lookup (F18). <cves-file> holds one id per line; only the
# lines starting with CVE- are asked (EPSS scores CVEs only, a GHSA id is
# never sent). One curl call to FIRST.org for those ids, comma-joined; curl
# itself follows redirects (-L), retries every kind of failure (--retry 3
# --retry-all-errors), fails on an HTTP error (-f) and is bounded in time
# (--max-time). The answer is written to <out.json> through a temporary file
# moved into place, and only when it is a JSON object whose .data is a list
# (an HTML page, an API message or an empty body is no answer) and whose
# .total, when it is a number, is not larger than the length of .data (a
# larger .total means the API's page size cut the answer: incomplete).
#
# A <cves-file> that cannot be read is a usage-class failure: an error line
# naming it on stderr, exit 2, curl is not called, no <out.json> is written.
#
# With no CVE id in <cves-file> there is nothing to ask: <out.json> is
# {"data":[]}, curl is not called, exit 0.
#
# When curl fails (its retries are used up) or its answer is not such an
# object or is incomplete: no <out.json> is left, an earlier one is removed (a stale score file
# must not be read as today's), one '::warning::epss-lookup: ...' line goes to
# stderr and the exit code is 3, so the caller files the issues with the EPSS
# cell "unavailable".
#
# Exit codes: 0 scores (or nothing to ask), 2 usage or unreadable <cves-file>,
# 3 lookup failed.
#
# The behaviour arrives test first, see scripts/epss-lookup_test.sh.
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "usage: epss-lookup.sh <cves-file> <out.json>" >&2
  exit 2
fi

CVES_FILE="$1"
OUT="$2"
EPSS_URL="https://api.first.org/data/v1/epss"

if [ ! -f "$CVES_FILE" ] || [ ! -r "$CVES_FILE" ]; then
  echo "epss-lookup: cannot read the ids file $CVES_FILE" >&2
  exit 2
fi

# grep's exit 1 is "no CVE id" and goes on; any other grep failure stops here
ids=$({ grep '^CVE-' "$CVES_FILE" || [ $? -eq 1 ]; } | paste -sd, -)

tmp=$(mktemp "$OUT.XXXXXX")
trap 'rm -f "$tmp"' EXIT

if [ -z "$ids" ]; then
  echo '{"data":[]}' > "$tmp"
  mv "$tmp" "$OUT"
  exit 0
fi

unavailable() { # <what went wrong>
  rm -f "$OUT"
  echo "::warning::epss-lookup: the EPSS lookup failed ($1), no scores for this run" >&2
  exit 3
}

curl -sSfL --retry 3 --retry-all-errors --max-time 30 -o "$tmp" "$EPSS_URL?cve=$ids" || unavailable "curl"
# -s: an empty body is zero values, which plain jq -e would let through
jq -es 'length == 1 and (.[0] | type == "object" and (.data | type == "array"))' "$tmp" >/dev/null 2>&1 \
  || unavailable "the answer is not a JSON object with a data list"
# a .total above the number of scores: the API's page size cut the answer
jq -e '(.total | type) != "number" or .total <= (.data | length)' "$tmp" >/dev/null 2>&1 \
  || unavailable "the answer is incomplete, .total is larger than the data list"
mv "$tmp" "$OUT"
