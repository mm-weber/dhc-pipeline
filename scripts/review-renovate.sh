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
# Built so far: the verdict "approve" for the pull request's head commit writes
# one review on that commit, or none when the approval already stands there
# (Req 3.18). Every other case ends without a write, exit 2.
#
# The token goes to curl on stdin (-H @-), never as an argument. A read is tried
# again as definition-lib.sh sets it; the write is sent once, because a second
# POST could write a second review.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

die() { printf '::error::review-renovate: %s\n' "$1" >&2; exit 2; }

[ $# -eq 3 ] || die "usage: review-renovate.sh <owner/repo> <number> <verdict file>"
REPO="$1" NUMBER="$2" VERDICT="$3"
[ -n "${APPROVE_TOKEN:-}" ] && [ -n "${APPROVE_LOGIN:-}" ] || die "APPROVE_TOKEN or APPROVE_LOGIN is unset or empty"
head=$(jq -er 'select(.verdict == "approve") | .head | strings' "$VERDICT") \
  || die "$VERDICT: no verdict \"approve\" with a head commit"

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

read_github "$API"
now=$(jq -er '.head.sha' "$WORK/body") || die "$API: no head commit in the answer"
[ "$now" = "$head" ] || die "pull request ${NUMBER}: the head is ${now}, the verdict is for ${head}"

page=1
while :; do
  read_github "$API/reviews?per_page=100&page=${page}"
  count=$(jq -er 'arrays | length' "$WORK/body") || die "$API/reviews: the answer is no list"
  if jq -e --arg l "$APPROVE_LOGIN" --arg h "$head" \
      'any(.[]; .user.login == $l and .state == "APPROVED" and .commit_id == $h)' "$WORK/body" >/dev/null; then
    echo "review-renovate: pull request ${NUMBER} is already approved on ${head}"
    exit 0
  fi
  [ "$count" -eq 100 ] || break
  page=$((page + 1))
done

code=$(github "$API/reviews" -X POST -d "$(jq -cn --arg h "$head" '{event: "APPROVE", commit_id: $h}')") \
  && [ "$code" = 200 ] || die "pull request ${NUMBER}: the review was not written: HTTP ${code}"
echo "review-renovate: pull request ${NUMBER} approved on ${head}"
