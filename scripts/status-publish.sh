#!/usr/bin/env bash
# status-publish.sh <answer-file> <body-file> <month> <previous-body-file>
#
# The rescan's publish of the "Catalogue status" issue, one issue per UTC
# month (F72, Req 6.47, 6.66, 6.67; review of PR B, finding 3). It was inline
# shell in rescan.yml's status_publish step, held only by a shape lint; it is
# a script now so its order is tested (scripts/status-publish_test.sh, a stub
# gh). The step runs exactly this script (scripts/lint-rescan-reads.sh, R6).
#
# Arguments:
#   <answer-file>         the whole output of the lookup (scripts/status-issue.sh):
#                         first line 'current N', 'rollover M' or 'none', then
#                         'close K' and 'legacy K' lines;
#   <body-file>           the new status body (rescan-status's issue.md);
#   <month>               YYYY-MM (month 01 to 12), the month of the run;
#   <previous-body-file>  the body the lookup wrote for N or M (previous.md).
#                         On 'rollover M' with no month marker
#                         (<!-- catalogue-status-month: ... -->) in it, M is
#                         the legacy issue and is retitled.
#
# What it does:
#   current N   edits N's body; then every 'close K' gets the note, the
#               legacy title when a 'legacy K' line names it, and is closed.
#               Example, day 2 after a retitle failed on day 1: 'current 477',
#               'close 151', 'legacy 151' gives edit 477, comment 151, retitle
#               151, close 151.
#   rollover M  creates 'Catalogue status <month>' (label status) FIRST, reads
#   none        the new number from the URL gh prints, then M (rollover) and
#               every 'close K' get the note 'Closed at the monthly rollover;
#               continued in #NEW', the title 'Catalogue status (legacy, to
#               YYYY-MM-DD)' when they are the legacy issue, and are closed.
#               Example, day 1 of December: 'rollover 151' (#151 has no month
#               marker) gives create, comment 151, retitle 151, close 151.
# A failed create exits 1 naming 'Catalogue status <month>' and touches
# nothing else, so the next run rolls over again. Every failure after it (the
# edit, a note, a retitle, a close, a created URL ending in no number) exits 1
# naming the issue; the steps after it on that issue are not taken, and the
# next run's lookup lists the issue again to close.
#
# Before gh is asked: exactly four arguments (else exit 2), the month is
# YYYY-MM (else exit 2, the value named in quotes), the answer is read whole
# (a first line that is none of the three, a line that is not 'close K' or
# 'legacy K', a 'legacy K' that is not closed here: exit 1, nothing is
# published on a guess), the body file is not empty, and on 'rollover' the
# previous body file can be read. GITHUB_SERVER_URL and GITHUB_REPOSITORY name
# the issue's URL (the runner sets both).
#
# Output: one line 'url=<issue url>' on stdout, written once the month's issue
# is edited or created (the step appends stdout to GITHUB_OUTPUT for the
# summary). Everything else (gh's own output, progress, ::error:: lines) goes
# to stderr. gh reads its token from the environment (GH_TOKEN) only.
#
# The legacy title's day is DHC_TODAY (a plain YYYY-MM-DD, the test seam) or
# the UTC day of the wall clock.
set -uo pipefail

usage="usage: status-publish.sh <answer-file> <body-file> <month> <previous-body-file>"
if [ $# -ne 4 ]; then echo "$usage" >&2; exit 2; fi
answer_file=$1 body_file=$2 month=$3 previous_file=$4
if ! [[ $month =~ ^[0-9]{4}-(0[1-9]|1[0-2])$ ]]; then
  echo "$usage: the month '$month' is not YYYY-MM (month 01 to 12)" >&2; exit 2
fi
die() { echo "::error::status-publish: $1" >&2; exit 1; }

today=${DHC_TODAY:-$(date -u +%F)}
[[ $today =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || die "DHC_TODAY '${today}' is not a plain ISO date (YYYY-MM-DD); nothing published"
[ -n "${GITHUB_SERVER_URL:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ] \
  || die "GITHUB_SERVER_URL and GITHUB_REPOSITORY must both be set (they name the issue's URL); nothing published"
[ -r "$answer_file" ] || die "the lookup's answer ${answer_file} cannot be read; nothing published"
[ -s "$body_file" ] || die "the status body ${body_file} is missing or empty; nothing published"

# The answer, read whole before gh is asked.
mapfile -t lines < "$answer_file"
first=${lines[0]:-}
mode="" number=""
if [[ $first =~ ^(current|rollover)\ ([0-9]+)$ ]]; then
  mode=${BASH_REMATCH[1]} number=${BASH_REMATCH[2]}
elif [ "$first" = none ]; then
  mode=none
else
  die "the lookup's first line '${first}' is none of 'current N', 'rollover M', 'none'; nothing published"
fi
closing=() legacy=()
[ "$mode" = rollover ] && closing+=("$number")
for line in "${lines[@]:1}"; do
  if [[ $line =~ ^close\ ([0-9]+)$ ]]; then closing+=("${BASH_REMATCH[1]}")
  elif [[ $line =~ ^legacy\ ([0-9]+)$ ]]; then legacy+=("${BASH_REMATCH[1]}")
  elif [ -n "$line" ]; then die "the lookup's line '${line}' is neither 'close K' nor 'legacy K'; nothing published"
  fi
done
if [ "$mode" = rollover ]; then
  [ -r "$previous_file" ] || die "the previous body ${previous_file} cannot be read; it says whether #${number} is the legacy issue; nothing published"
  grep -q '<!-- catalogue-status-month:' "$previous_file" || legacy+=("$number")
fi
for k in ${legacy[@]+"${legacy[@]}"}; do
  [[ " ${closing[*]} " == *" $k "* ]] || die "the lookup names #${k} legacy but not to close; nothing published"
done
is_legacy() { [[ " ${legacy[*]} " == *" $1 "* ]]; }

# The month's issue: edited, or created first.
if [ "$mode" = current ]; then
  gh issue edit "$number" --body-file "$body_file" >&2 \
    || die "editing the month's issue #${number} failed; no issue was closed (F72, Req 6.47)"
  new=$number
else
  gh label create status --color 0075CA --description "The catalogue's clocks, maintained by the rescan" >/dev/null 2>&1 || true
  if ! created=$(gh issue create --title "Catalogue status ${month}" --label status --body-file "$body_file"); then
    die "creating the issue 'Catalogue status ${month}' failed; no issue was closed, the next run rolls over again (F72, Req 6.67)"
  fi
  created=$(tail -n 1 <<<"$created")
  new=${created##*/}
  [[ $new =~ ^[0-9]+$ ]] || die "the created issue's URL '${created}' ends in no issue number; no issue was noted, retitled or closed (F72)"
fi
url="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}/issues/${new}"
echo "url=${url}"
echo "status issue: ${url}" >&2

# The issues rolled over from or listed to close: note, legacy title, close.
for k in ${closing[@]+"${closing[@]}"}; do
  gh issue comment "$k" --body "Closed at the monthly rollover; continued in #${new}" >&2 \
    || die "the rollover note on #${k} failed; #${new} is the month's issue, #${k} stays open and the next run closes it (F72, Req 6.67)"
  if is_legacy "$k"; then
    gh issue edit "$k" --title "Catalogue status (legacy, to ${today})" >&2 \
      || die "retitling the legacy issue #${k} failed; it stays open and the next run retitles and closes it (F72, Req 6.67)"
  fi
  gh issue close "$k" >&2 \
    || die "closing #${k} failed; the next run's lookup lists it again to close (F72, Req 6.67)"
  echo "closed #${k}, continued in #${new}" >&2
done
