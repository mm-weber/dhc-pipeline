#!/usr/bin/env bash
# status-issue.sh <body-file>
#
# The rescan's lookup of the open "Catalogue status" issue (finding F4). The
# daily rescan reads the clock history from that issue's body and updates the
# issue in place.
#
# gh is asked once for the open issues whose title holds "Catalogue status"
# (--json number,body); the filter is applied here. An issue counts only when
# its body carries the marker <!-- catalogue-status -->: an issue that merely
# quotes the title is not the status issue.
#
# The marked issue's number is printed on stdout and its body is written to
# <body-file>. When no open issue carries the marker there is no status issue
# yet: nothing is printed, <body-file> is left existing and empty, exit 0.
#
# More than one open issue carrying the marker is refused: the lookup cannot
# say which one holds the clock history, so it does not pick the first. It
# fails by name on stderr, naming every marked issue as #N, prints nothing on
# stdout and does not write <body-file>, exit 1.
#
# Seam for the tests: a gh on PATH.
set -uo pipefail

# The marker a status issue's body carries.
MARKER='<!-- catalogue-status -->'

body_file=$1

out=$(gh issue list --state open --search '"Catalogue status" in:title' --json number,body) || exit 1
# shellcheck disable=SC2016  # jq expressions, not shell expansion
marked=$(jq -c --arg m "$MARKER" '[.[] | select(.body | contains($m))]' <<<"$out") || exit 1
count=$(jq 'length' <<<"$marked")
if [ "$count" -eq 0 ]; then : > "$body_file"; exit 0; fi
if [ "$count" -gt 1 ]; then
  # shellcheck disable=SC2016  # jq expressions, not shell expansion
  echo "::error::status-issue: ${count} open issues carry the status marker, the lookup needs exactly one: $(jq -r '[.[] | "#\(.number)"] | join(", ")' <<<"$marked"); close all but the one holding the clock history" >&2
  exit 1
fi
jq -j '.[0].body' <<<"$marked" > "$body_file"
jq -r '.[0].number' <<<"$marked"
