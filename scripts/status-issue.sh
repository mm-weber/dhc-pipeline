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
# Seam for the tests: a gh on PATH.
set -uo pipefail

# The marker a status issue's body carries.
MARKER='<!-- catalogue-status -->'

body_file=$1

out=$(gh issue list --state open --search '"Catalogue status" in:title' --json number,body) || exit 1
# shellcheck disable=SC2016  # jq expressions, not shell expansion
marked=$(jq -c --arg m "$MARKER" '[.[] | select(.body | contains($m))]' <<<"$out") || exit 1
if [ "$(jq 'length' <<<"$marked")" -eq 0 ]; then : > "$body_file"; exit 0; fi
jq -j '.[0].body' <<<"$marked" > "$body_file"
jq -r '.[0].number' <<<"$marked"
