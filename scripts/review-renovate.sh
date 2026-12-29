#!/usr/bin/env bash
# review-renovate.sh <owner/repo> <number> <verdict file>
#
# Writes or withdraws the approving review of a Renovate pull request, as the
# verdict file says (Req 3.18, 3.19). The approving token is in APPROVE_TOKEN,
# the approving identity's login in APPROVE_LOGIN.
#
# The verdict file: {"verdict": "approve" or "not-admitted", "head": "<commit>",
# "reasons": [{"file", "line", "reason"}]}.
#
# Built so far: "approve" for the pull request's head commit writes one review on
# that commit, or none when the approval already stands there (Req 3.18). A head
# that is not the verdict's commit gets no write, exit 2. "not-admitted" prints
# every reason and dismisses each standing approval by APPROVE_LOGIN, on any
# commit; a person's approval is left alone (Req 3.19). A refused write or a
# verdict file that cannot be read ends with exit 2.
#
# The token goes to curl on stdin (-H @-), never as an argument. A read is tried
# again as definition-lib.sh sets it; a write is sent once, because a second
# POST could write a second review.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

die() { printf '::error::review-renovate: %s\n' "$1" >&2; exit 2; }

[ $# -eq 3 ] || die "usage: review-renovate.sh <owner/repo> <number> <verdict file>"
REPO="$1" NUMBER="$2" VERDICT="$3"
[ -n "${APPROVE_TOKEN:-}" ] && [ -n "${APPROVE_LOGIN:-}" ] || die "APPROVE_TOKEN or APPROVE_LOGIN is unset or empty"
bad="$VERDICT: no verdict \"approve\" or \"not-admitted\" with a head commit"
verdict=$(jq -er '.verdict | select(. == "approve" or . == "not-admitted")' "$VERDICT") || die "$bad"
head=$(jq -er '.head | strings' "$VERDICT") || die "$bad"

WORK=$(mktemp -d) || die "a temporary directory could not be created"
trap 'rm -rf "$WORK"' EXIT
API="https://api.github.com/repos/${REPO}/pulls/${NUMBER}"

github() { # <url> [curl args...] -> the status on stdout; body and headers in $WORK
  local url="$1"; shift
  rm -f "$WORK/body" "$WORK/headers"
  printf 'Authorization: Bearer %s\n' "$APPROVE_TOKEN" \
    | curl -q -sS --max-time 60 -o "$WORK/body" -D "$WORK/headers" -w '%{http_code}' \
        -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' \
        -H @- "$@" "$url"
}

read_github() { # <url> -> the answer in $WORK/body, or exit 2
  local code after rest attempt=1
  while :; do
    code=$(github "$1") && [ "$code" = 200 ] && return 0
    after=""
    [ ! -f "$WORK/headers" ] || after=$(header_value retry-after "$WORK/headers")
    rest=$(retry_rest "$attempt" "$after") || die "$1: HTTP ${code}, after ${attempt} attempts"
    attempt=$((attempt + 1))
    echo "retrying $1 in ${rest%%|*}s${rest#*|} (attempt ${attempt} of $(retry_total)): HTTP ${code}" >&2
    sleep "${rest%%|*}"
  done
}

# An approval too few does no harm, so "not-admitted" holds for any head.
if [ "$verdict" = approve ]; then
  read_github "$API"
  now=$(jq -er '.head.sha' "$WORK/body") || die "$API: no head commit in the answer"
  [ "$now" = "$head" ] || die "pull request ${NUMBER}: the head is ${now}, the verdict is for ${head}"
fi

# Every page is read before anything is written: the standing approvals of
# APPROVE_LOGIN, one "<id> <commit>" a line.
page=1 own=""
while :; do
  read_github "$API/reviews?per_page=100&page=${page}"
  count=$(jq -er 'arrays | length' "$WORK/body") || die "$API/reviews: the answer is no list"
  own+=$(jq -r --arg l "$APPROVE_LOGIN" \
    '.[] | select(.user.login == $l and .state == "APPROVED") | "\(.id) \(.commit_id)"' "$WORK/body")$'\n'
  [ "$count" -eq 100 ] || break
  page=$((page + 1))
done

if [ "$verdict" = approve ]; then
  if grep -q " ${head}\$" <<<"$own"; then
    echo "review-renovate: pull request ${NUMBER} is already approved on ${head}"
    exit 0
  fi
  code=$(github "$API/reviews" -X POST -d "$(jq -cn --arg h "$head" '{event: "APPROVE", commit_id: $h}')") \
    && [ "$code" = 200 ] || die "pull request ${NUMBER}: the review was not written: HTTP ${code}"
  echo "review-renovate: pull request ${NUMBER} approved on ${head}"
  exit 0
fi

jq -r '.reasons[] | "review-renovate: not admitted: \(.file) line \(.line): \(.reason)"' "$VERDICT" \
  || die "$VERDICT: the reasons cannot be read"
message=$(jq -c '{message: (.reasons[0] | "not admitted: \(.file) line \(.line): \(.reason)")}' "$VERDICT")
failed=0
while read -r id _; do
  [ -n "$id" ] || continue
  if code=$(github "$API/reviews/${id}/dismissals" -X PUT -d "$message") && [ "$code" = 200 ]; then
    echo "review-renovate: pull request ${NUMBER}: approval ${id} dismissed"
  else
    printf '::error::review-renovate: pull request %s: approval %s still stands: HTTP %s\n' "$NUMBER" "$id" "$code" >&2
    failed=2
  fi
done <<<"$own"
exit "$failed"
