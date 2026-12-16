#!/usr/bin/env bash
# status-issue.sh <body-file> <month>
#
# The rescan's lookup of the "Catalogue status" issue (finding F4), one issue
# per UTC month since F72 (Req 6.66, 6.67). <month> is YYYY-MM, the month of
# the run (the workflow passes date -u +%Y-%m, read once per run). The daily
# rescan reads the clock history from the named issue's body.
#
# gh is asked for the REST list of the repository's issues, open and closed
# (gh api --paginate
# "repos/{owner}/{repo}/issues?state=all&per_page=100&sort=created&direction=asc";
# gh fills {owner}/{repo} from GH_REPO or the checkout), once per attempt. The
# list is read oldest first (sort=created, direction=asc): read newest first,
# an issue opened between two page requests moves a later entry across the
# page boundary, where it is never read; read oldest first, the status issues
# sit near the start. The list is
# not read with 'gh issue list': gh sends that call, with --label as with
# --search, as a search query, and a search answer can be stale or incomplete
# and still be a valid array, which would read as "no status issue yet"; it
# would also hang on the label staying on the issue. The REST list depends on
# neither. With --paginate gh follows every page and prints one JSON array per
# page, one after the other; all of them are read as one list (a gh that
# joins the pages into one array is read the same way), so no limit
# cuts the list (the former LIMIT and its at-limit refusal are gone:
# pagination replaces them). The filter is applied here. An issue counts only
# when its body carries the marker <!-- catalogue-status -->. The endpoint
# also returns pull requests, as entries with a pull_request key: those never
# count. A body of null (an empty body) carries no marker. The pages are
# offset-based: an issue opened between two page requests pushes an entry
# onto the next page, so the same issue can come back on two pages. Entries
# with the same number and the same body are one issue and count once.
# Neither the title nor the status label plays a part: an issue titled
# "Catalogue status 2026-12" whose body carries no marker is not read.
#
# A marked issue's month is read from a second marker in its body,
# <!-- catalogue-status-month: YYYY-MM -->. A marked issue without it is the
# legacy issue (#151 today), older than every month. <month> is refused as a
# usage error (exit 2, the value named in quotes, gh not asked) unless it is
# YYYY-MM with a month 01 to 12: 2026-1, 202612, 2026-12-05, 2026-00 and
# 2026-13 are refused.
#
# The answer is one line on stdout:
#   current N   issue N is <month>'s issue;
#   rollover M  <month> has no issue yet; M is the issue of the latest month
#               before <month>, or the legacy issue when no such month has
#               one (example: for 2026-12, November's issue before October's,
#               whatever their numbers or their order in the list);
#   none        no issue carries the marker: there is no status issue yet.
# Then one line 'close K' for every other marked issue still open (example:
# 'current 170' with the legacy #151 and November's #160 still open is
# followed by 'close 151' and 'close 160'). Then one line 'legacy K' for every
# legacy issue (marked, no month marker) among those 'close K' lines, so the caller
# retitles K whatever the answer: 'current 477' with the legacy #151 left open
# after a partial rollover is followed by 'close 151' and 'legacy 151'; an
# open legacy issue that is the answer ('rollover 151') gets none, nor does a
# closed one. The body of N or M is written to
# <body-file>; with 'none', <body-file> is left existing and empty. Exit 0.
#
# <body-file> is written whole or not at all: the content goes to a temporary
# file beside it, which is then moved into place. When any step of that
# cannot be done (the directory is missing or not writable, <body-file> is an
# existing directory, the body cannot be extracted, the write or the move
# fails) the lookup fails by name on stderr, naming the file, prints nothing
# on stdout and leaves no temporary file and no new body file behind, exit 1
# (a body file that existed before stays as it was, with its old content): a
# cut or missing body would read downstream as "no history", so the answer is
# never printed beside one.
#
# The lookup refuses what it cannot answer without losing or splitting a
# month's history (F72). Each refusal is a sentence naming the issues as #N;
# all of them go on one ::error::status-issue: line on stderr, nothing is
# printed on stdout (so no 'close K' line) and <body-file> is not written,
# exit 1:
#   more than one legacy issue (marked, no month marker): it cannot say which
#     one holds the clock history, so it does not pick the first; the line
#     says to remove the status marker line from every other one (closing
#     them is not enough, closed issues are read too); the advice names the
#     markers without their comment delimiters ("the catalogue-status marker
#     line", "the catalogue-status-month marker line"), so no refusal line
#     holds a marker that would be planted by pasting it into an issue;
#   a month marker whose value is not YYYY-MM with a month 01 to 12 (2026-1,
#     2026-00, 2026-13): named with its value, not read as a legacy issue;
#   two issues for one month, open or closed ('#170, #172 both name 2026-12');
#     the line says to remove both markers from every issue for that month
#     but the one holding its history (keep #170, delete both marker lines
#     from #172's body); closing is not enough, closed issues are read too;
#   a month later than <month> (#180 marked 2027-01 on a 2026-12 run): a clock
#     or marker error, never closed;
#   <month>'s issue closed: read as 'current' the run would edit a closed
#     issue, read as 'rollover' a second issue for the month would start
#     without the month's history; the line says to reopen it. Not added
#     when two or more issues name <month>: the line above covers it, and its
#     advice clears both.
#
# A gh call that fails, or whose answer is not one JSON array of objects per
# page, or one array joining the pages (nothing at all, an object among the documents, an array item that is
# not an object, no JSON), is tried again,
# resting between attempts as definition-lib.sh sets it (retry_total,
# retry_rest; DHC_RETRY_RESTS), each retry one line on stderr. When no attempt
# is left the lookup fails by name on stderr, with the number of attempts and
# the last attempt's last error line, prints nothing on stdout and does not
# write <body-file>, exit 1: a failed call or a wrong answer never reads as
# "no status issue yet".
#
# gh's stderr of an attempt is kept in a temporary file made by mktemp. When
# that file cannot be created (TMPDIR missing or not writable) the lookup is
# not started: it fails by name on stderr, gh is not asked, nothing is printed
# on stdout and <body-file> is not written, exit 1.
#
# Exit codes: 0 the lookup answered (one status issue, or none yet); 1 the
# lookup failed after every attempt, it refused (above), <body-file> could not
# be written, or the temporary file for gh's stderr could not be created; 2
# usage (not exactly two arguments, or <month> not YYYY-MM: gh is not asked).
#
# Seams for the tests: a gh on PATH, DHC_RETRY_RESTS.
set -uo pipefail

# shellcheck source=scripts/definition-lib.sh
. "$(cd "$(dirname "$0")" && pwd)/definition-lib.sh"

# The marker a status issue's body carries.
MARKER='<!-- catalogue-status -->'

if [ $# -ne 2 ]; then echo "usage: status-issue.sh <body-file> <month>" >&2; exit 2; fi
body_file=$1 month=$2
if ! [[ $month =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]]; then
  echo "usage: status-issue.sh <body-file> <month>: the month '$month' is not YYYY-MM (month 01 to 12)" >&2; exit 2
fi

# err holds gh's stderr of the last attempt; tmp is the body's temporary file
# while it is not yet moved into place. Neither outlives the lookup.
tmp=
if ! err=$(mktemp 2>/dev/null); then
  echo "::error::status-issue: a temporary file for gh's stderr could not be created (TMPDIR=${TMPDIR:-/tmp})" >&2
  exit 1
fi
trap 'rm -f "$err"; [ -z "$tmp" ] || rm -f "$tmp"' EXIT

# write_body <command...>: the command's stdout becomes <body-file>, through a
# temporary file beside it that is moved into place. The command writes
# straight into the temporary file, so its failure is the failed write; that
# and a failed move are named on stderr and end the lookup.
write_body() {
  if [ ! -d "$body_file" ] && tmp=$(mktemp "${body_file}.XXXXXX" 2>/dev/null) \
    && "$@" > "$tmp" 2>/dev/null && mv -f "$tmp" "$body_file" 2>/dev/null; then
    tmp=; return 0
  fi
  echo "::error::status-issue: the body file ${body_file} could not be written" >&2
  exit 1
}

attempt=1; total=$(retry_total)
while :; do
  if out=$(gh api --paginate "repos/{owner}/{repo}/issues?state=all&per_page=100&sort=created&direction=asc" 2>"$err"); then
    jq -es 'length >= 1 and all(.[]; type == "array" and all(.[]; type == "object"))' <<<"$out" >/dev/null 2>&1 && break
    reason="gh's answer is not a JSON array of objects"
  else
    reason=$(grep -v '^[[:space:]]*$' "$err" | tail -n 1)
    reason="${reason:-gh exited without an error message}"
  fi
  if ! rest=$(retry_rest "$attempt"); then
    echo "::error::status-issue: the status issue could not be read after ${attempt} attempts: ${reason}" >&2
    exit 1
  fi
  attempt=$((attempt + 1))
  echo "retrying gh api (issues) in ${rest%%|*}s (attempt ${attempt} of ${total}): ${reason}" >&2
  sleep "${rest%%|*}"
done
# The answer, read from the marked issues: refuse (one sentence per refusal,
# empty when the lookup can answer), line (the answer line), named (the issue
# it names, as a one-element array, or none), close (every other marked issue
# still open). A month marker's value is read whatever its shape, so that a
# wrong one is refused by name instead of reading as the legacy issue.
# shellcheck disable=SC2016  # jq expressions, not shell expansion
# The refusals name the marker lines to delete without their comment
# delimiters, so that no refusal line pasted into an issue plants a marker.
answer=$(jq -cs --arg m "$MARKER" --arg month "$month" '
  [.[][] | select((has("pull_request") | not) and ((.body // "") | contains($m)))]
  | unique_by([.number, .body])
  | map(. + {month: ((.body | capture("<!-- catalogue-status-month:\\s*(?<m>.*?)\\s*-->") | .m) // null)})
  | map(select(.month == null)) as $legacy
  | def nums: map("#\(.number)") | join(", ");
    [ (if ($legacy | length) > 1 then
         "\($legacy | length) issues carry the status marker without a month marker (legacy), the lookup needs at most one: \($legacy | nums); remove the catalogue-status marker line from the body of every issue except the one holding the clock history (closing them is not enough, closed issues are read too)"
       else empty end),
      (.[] | select(.month != null and (.month | test("^[0-9]{4}-(0[1-9]|1[0-2])$") | not))
       | "#\(.number) carries the month marker \"\(.month)\", which is not a month YYYY-MM (01 to 12); correct the marker"),
      (map(select(.month != null)) | group_by(.month)[] | select(length > 1)
       | "\(sort_by(.number) | nums) both name \(.[0].month); remove both markers (the catalogue-status marker line and the catalogue-status-month marker line) from every issue for that month except the one holding its history"),
      (.[] | select(.month != null and (.month | test("^[0-9]{4}-(0[1-9]|1[0-2])$")) and .month > $month)
       | "#\(.number) names \(.month), a month later than \($month), the month of the run; correct the marker or the clock"),
      (if ([.[] | select(.month == $month)] | length) > 1 then empty else
       .[] | select(.month == $month and .state != "open")
       | "#\(.number), the issue of \($month), the month of the run, is closed; reopen it, or a second \($month) issue would start without its history" end)
    ] as $refuse
  | if ($refuse | length) > 0 then {refuse: $refuse}
    else
      (first(.[] | select(.month == $month))
       // (map(select(.month != null and .month < $month)) | max_by(.month))
       // ($legacy | first)) as $pick
      | {refuse: [],
         line: (if $pick == null then "none"
                elif $pick.month == $month then "current \($pick.number)"
                else "rollover \($pick.number)" end),
         named: [$pick // empty],
         close: [.[] | select(.state == "open" and .number != $pick.number) | .number],
         legacy: [$legacy[] | select(.state == "open" and .number != $pick.number) | .number]}
    end' <<<"$out") || exit 1
if [ "$(jq '.refuse | length' <<<"$answer")" -gt 0 ]; then
  echo "::error::status-issue: $(jq -r '.refuse | join("; ")' <<<"$answer")" >&2
  exit 1
fi
named=$(jq -c '.named' <<<"$answer")
if [ "$(jq 'length' <<<"$named")" -eq 0 ]; then write_body :; else write_body jq -j '.[0].body' <<<"$named"; fi
jq -r '.line, (.close[] | "close \(.)"), (.legacy[] | "legacy \(.)")' <<<"$answer"
