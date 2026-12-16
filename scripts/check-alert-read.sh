#!/usr/bin/env bash
# check-alert-read.sh <owner/repo>
#
# The check, after the Renovate run, that RENOVATE_TOKEN can read the
# repository's Dependabot alerts (requirements check, finding F14). Renovate
# reads those alerts to open the security fix pull requests of Req 3.14; when
# the token lacks "Dependabot alerts: read" it only writes a WARN to the
# Dependency Dashboard and the run stays green. This check turns that red.
#
# One request: GET https://api.github.com/repos/<owner/repo>/dependabot/alerts?per_page=1
# with RENOVATE_TOKEN as a bearer token (not GH_TOKEN or GITHUB_TOKEN: the
# question is what Renovate's token may read). The token never appears in the
# output or in curl's arguments: the Authorization header goes to curl on
# stdin (-H @-), written by printf, a shell builtin.
#
#   - HTTP 200 with a JSON list (empty or not): one plain line, exit 0;
#   - HTTP 401, 404, or a 403 that is no rate limit: one ::error line naming
#     the status and saying the token lacks "Dependabot alerts: read", exit 1,
#     not retried (waiting does not give a token a permission);
#   - anything else (a failed connection, another status, a 200 whose body is
#     not a JSON list, a 403 or 429 carrying x-ratelimit-remaining: 0 or a
#     Retry-After header, which is GitHub's rate limit and named as such) is
#     tried again, resting as definition-lib.sh sets it (retry_total,
#     retry_rest; DHC_RETRY_RESTS; a Retry-After header sets the rest), each
#     retry one line on stderr; when no attempt is left, one ::error line
#     naming the repository, what happened and the number of attempts, exit 1.
#
# Exit codes: 0 the alerts can be read; 1 they cannot, or no answer came, or
# no temporary directory could be created; 2 usage (no repository argument,
# or RENOVATE_TOKEN unset or empty).
#
# Seams for the tests: a curl on PATH, DHC_RETRY_RESTS.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

err() { printf '::error::check-alert-read: %s\n' "$1" >&2; }

if [ $# -ne 1 ] || [ -z "$1" ]; then
  err "usage: check-alert-read.sh <owner/repo>"
  exit 2
fi
REPO="$1"
if [ -z "${RENOVATE_TOKEN:-}" ]; then
  err "RENOVATE_TOKEN is unset or empty; nothing to check the alert read with"
  exit 2
fi

if ! WORK=$(mktemp -d); then
  err "a temporary directory could not be created (TMPDIR=${TMPDIR:-/tmp})"
  exit 1
fi
trap 'rm -rf "$WORK"' EXIT

url="https://api.github.com/repos/${REPO}/dependabot/alerts?per_page=1"
attempt=1; total=$(retry_total)
while :; do
  rm -f "$WORK/body" "$WORK/headers"
  after="" remaining=""
  if ! code=$(printf 'Authorization: Bearer %s\n' "$RENOVATE_TOKEN" \
      | curl -q -sS --max-time 60 -o "$WORK/body" -D "$WORK/headers" -w '%{http_code}' \
          -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' \
          -H @- "$url" 2>"$WORK/err"); then
    reason=$(tr -d '\r' < "$WORK/err" | grep . | tail -n 1)
    reason="${reason:-curl failed without a message}"
  else
    if [ -f "$WORK/headers" ]; then
      after=$(header_value retry-after "$WORK/headers")
      remaining=$(header_value x-ratelimit-remaining "$WORK/headers")
    fi
    case "$code" in
      200)
        if count=$(python3 -c '
import json, sys
try:
    with open(sys.argv[1], "rb") as f:
        doc = json.load(f)
except (OSError, ValueError, RecursionError):
    sys.exit(1)
if not isinstance(doc, list):
    sys.exit(1)
print(len(doc))' "$WORK/body"); then
          echo "check-alert-read: RENOVATE_TOKEN can read the Dependabot alerts of ${REPO} (${count} on the first page of one)"
          exit 0
        fi
        reason="HTTP 200 whose body is not a JSON list" ;;
      403 | 429)
        if [ -n "$after" ] || [ "$remaining" = 0 ]; then
          reason="HTTP ${code}, GitHub's rate limit"
        elif [ "$code" = 403 ]; then
          err "${REPO}: GitHub answered HTTP 403 to the Dependabot alerts request: RENOVATE_TOKEN lacks 'Dependabot alerts: read', so Renovate opens no security fix pull request (Req 3.14)"
          exit 1
        else
          reason="HTTP 429"
        fi ;;
      401 | 404)
        err "${REPO}: GitHub answered HTTP ${code} to the Dependabot alerts request: RENOVATE_TOKEN lacks 'Dependabot alerts: read', so Renovate opens no security fix pull request (Req 3.14)"
        exit 1 ;;
      *)
        reason="HTTP ${code}" ;;
    esac
  fi
  if ! rest=$(retry_rest "$attempt" "$after"); then
    err "${REPO}: the Dependabot alerts request got no usable answer: ${reason}, after ${attempt} attempts"
    exit 1
  fi
  attempt=$((attempt + 1))
  echo "retrying ${url} in ${rest%%|*}s${rest#*|} (attempt ${attempt} of ${total}): ${reason}" >&2
  sleep "${rest%%|*}"
done
