#!/usr/bin/env bash
# status-issue.sh <body-file>
#
# The rescan's lookup of the open "Catalogue status" issue (finding F4). The
# daily rescan reads the clock history from that issue's body and updates the
# issue in place.
#
# gh is asked for the open issues labelled status (--state open --label
# status --json number,body), at most LIMIT issues, once per attempt. The
# list is read by label, as open-cve-issues.sh reads its list, and not through
# GitHub's issue search: a search answer can be stale or incomplete and still
# be a valid array, which would read as "no status issue yet". The filter is
# applied here, so the script sees how many issues came back. An issue counts
# only when its body carries the marker <!-- catalogue-status -->: an issue
# that merely carries the label is not the status issue.
#
# The marked issue's number is printed on stdout and its body is written to
# <body-file>. When no open issue carries the marker there is no status issue
# yet: nothing is printed, <body-file> is left existing and empty, exit 0.
#
# <body-file> is written whole or not at all: the content goes to a temporary
# file beside it, which is then moved into place. When that cannot be done
# (the directory is missing or not writable) the lookup fails by name on
# stderr, naming the file, prints nothing on stdout and leaves no temporary
# file behind, exit 1: a cut or missing body would read downstream as "no
# history", so the number is never printed beside one.
#
# More than one open issue carrying the marker is refused: the lookup cannot
# say which one holds the clock history, so it does not pick the first. It
# fails by name on stderr, naming every marked issue as #N, prints nothing on
# stdout and does not write <body-file>, exit 1.
#
# A gh call that fails, or that answers with anything but exactly one JSON
# array (nothing, an object, two documents, no JSON), is tried again, resting
# between attempts as definition-lib.sh sets it (retry_total, retry_rest;
# DHC_RETRY_RESTS), each retry one line on stderr. When no attempt is left the
# lookup fails by name on stderr, with the number of attempts and the last
# attempt's last error line, prints nothing on stdout and does not write
# <body-file>, exit 1: a failed call or a wrong answer never reads as "no
# status issue yet".
#
# A list that holds as many issues as LIMIT may be cut: gh returns no more
# than the limit and does not say whether more exist, so the status issue, or
# a second marked one, can sit past the cut. Such a list is not read. The
# lookup fails by name on stderr at once, without a retry (asking again
# returns the same list), prints nothing on stdout and does not write
# <body-file>, exit 1.
#
# Exit codes: 0 the lookup answered (one status issue, or none yet); 1 the
# lookup failed after every attempt, came back at the limit, more than one
# issue carries the marker, or <body-file> could not be written; 2 usage (not
# exactly one argument: gh is not asked).
#
# Seams for the tests: a gh on PATH, DHC_RETRY_RESTS.
set -uo pipefail

# shellcheck source=scripts/definition-lib.sh
. "$(cd "$(dirname "$0")" && pwd)/definition-lib.sh"

# The most issues one lookup asks for; a list of this length is not read.
LIMIT=100

# The marker a status issue's body carries.
MARKER='<!-- catalogue-status -->'

if [ $# -ne 1 ]; then echo "usage: status-issue.sh <body-file>" >&2; exit 2; fi
body_file=$1

err=$(mktemp); tmp=; trap 'rm -f "$err" ${tmp:+"$tmp"}' EXIT

# write_body: stdin becomes <body-file>, through a temporary file beside it
# that is moved into place; a failure is named on stderr and ends the lookup.
write_body() {
  if tmp=$(mktemp "${body_file}.XXXXXX" 2>/dev/null) && cat > "$tmp" 2>/dev/null && mv -f "$tmp" "$body_file" 2>/dev/null; then
    tmp=; return 0
  fi
  echo "::error::status-issue: the body file ${body_file} could not be written" >&2
  exit 1
}
attempt=1; total=$(retry_total)
while :; do
  if out=$(gh issue list --state open --label status --limit "$LIMIT" --json number,body 2>"$err"); then
    jq -es 'length == 1 and (.[0] | type == "array")' <<<"$out" >/dev/null 2>&1 && break
    reason="gh's answer is not a JSON array"
  else
    reason=$(grep -v '^[[:space:]]*$' "$err" | tail -n 1)
    reason="${reason:-gh exited without an error message}"
  fi
  if ! rest=$(retry_rest "$attempt"); then
    echo "::error::status-issue: the status issue could not be read after ${attempt} attempts: ${reason}" >&2
    exit 1
  fi
  attempt=$((attempt + 1))
  echo "retrying gh issue list (open, label status) in ${rest%%|*}s (attempt ${attempt} of ${total}): ${reason}" >&2
  sleep "${rest%%|*}"
done
listed=$(jq 'length' <<<"$out") || exit 1
if [ "$listed" -ge "$LIMIT" ]; then
  echo "::error::status-issue: ${listed} open issues came back for a limit of ${LIMIT}; the list may be cut, so it is not read (raise the limit in scripts/status-issue.sh)" >&2
  exit 1
fi
# shellcheck disable=SC2016  # jq expressions, not shell expansion
marked=$(jq -c --arg m "$MARKER" '[.[] | select(.body | contains($m))]' <<<"$out") || exit 1
count=$(jq 'length' <<<"$marked")
if [ "$count" -eq 0 ]; then write_body < /dev/null; exit 0; fi
if [ "$count" -gt 1 ]; then
  # shellcheck disable=SC2016  # jq expressions, not shell expansion
  echo "::error::status-issue: ${count} open issues carry the status marker, the lookup needs exactly one: $(jq -r '[.[] | "#\(.number)"] | join(", ")' <<<"$marked"); close all but the one holding the clock history" >&2
  exit 1
fi
write_body < <(jq -j '.[0].body' <<<"$marked")
jq -r '.[0].number' <<<"$marked"
