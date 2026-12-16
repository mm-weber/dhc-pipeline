#!/usr/bin/env bash
# epss-lookup.sh <cves-file> <out.json>
#
# The rescan's EPSS lookup (F18). <cves-file> holds one id per line; only the
# lines starting with CVE- are asked (EPSS scores CVEs only, a GHSA id is
# never sent). One curl call for those ids, comma-joined, to the address the
# policy file declares for FIRST.org's API: feeds.first-epss of the
# catalogue-policy.yaml one level above this script's folder (Req 7.13); curl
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
# A policy file that declares no address is a failure of the same class, there
# is no default (Req 7.13): no policy file, one that is no YAML, no
# feeds.first-epss in it, or the key without a value or with an empty one. One
# '::error::epss-lookup: ...' line naming the key goes to stderr, exit 2, curl
# is not called and nothing is written: no <out.json>, and an earlier one is
# left as it is. The refusal comes before the ids are looked at, so a day with
# nothing to ask is refused too. Exit 2 and not 3: 3 tells the caller to go on
# without scores, and a hole in the policy file is not a lookup that failed.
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
# Exit codes: 0 scores (or nothing to ask), 2 usage, unreadable <cves-file> or
# no address declared, 3 lookup failed.
#
# The behaviour arrives test first, see scripts/epss-lookup_test.sh.
set -euo pipefail

if [ $# -ne 2 ]; then
  echo "usage: epss-lookup.sh <cves-file> <out.json>" >&2
  exit 2
fi

CVES_FILE="$1"
OUT="$2"
# the address is the declared one, none is held here: feeds.first-epss of the
# policy file of the repository this script sits in (Req 7.13). Every hole is
# read as empty: no policy file, one that is no YAML, no feeds, no key, a key
# without a value (YAML null), an empty string. The import stays outside the
# try: a runner without PyYAML is no hole in the policy file.
POLICY="$(cd "$(dirname "$0")/.." && pwd)/catalogue-policy.yaml"
EPSS_URL=$(python3 -c '
import sys, yaml
try:
    print((yaml.safe_load(open(sys.argv[1])) or {}).get("feeds",{}).get("first-epss") or "")
except Exception:
    pass' "$POLICY")
# The address is declared or the run ends here, before the ids are looked at
# and before anything is written. Exit 2 and not 3: 3 is a lookup that failed.
[ -n "$EPSS_URL" ] || { echo "::error::epss-lookup: catalogue-policy.yaml feeds.first-epss is missing or empty, and this script keeps no default of its own (Req 7.13)" >&2; exit 2; }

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
