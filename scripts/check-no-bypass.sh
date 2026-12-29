#!/usr/bin/env bash
# check-no-bypass.sh <owner/repo>
#
# Holds that the identity behind RENOVATE_TOKEN bypasses no ruleset GitHub
# applies to the repository's default branch (Req 3.17).
#
# It reads the default branch's name, then the rules GitHub applies to that
# branch, then each ruleset they name, once. The token reaches curl on stdin
# (-H @-), never as an argument. A read that fails is tried again, resting as
# definition-lib.sh sets it (DHC_RETRY_RESTS).
#
# A 403 or 429 with x-ratelimit-remaining: 0 or a Retry-After header is named
# as GitHub's rate limit.
#
# Exit codes: 0 each of those rulesets answers "never"; 1 a ruleset answers
# something else, so the identity can bypass it; 2 something could not be read
# or is not there: a failed read, no ruleset on the branch, or an answer without
# current_user_can_bypass; also usage (no repository argument, or
# RENOVATE_TOKEN unset or empty; no request is made). Every ruleset is read before deciding, so that each
# one at fault is named.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

err() { printf '::error::check-no-bypass: %s\n' "$1" >&2; }

if [ $# -ne 1 ] || [ -z "$1" ]; then
  err "usage: check-no-bypass.sh <owner/repo>, the repository is missing or there is more than one argument"
  exit 2
fi
REPO="$1"
if [ -z "${RENOVATE_TOKEN:-}" ]; then
  err "RENOVATE_TOKEN is unset or empty; no identity to check"
  exit 2
fi

WORK=$(mktemp -d) || { err "a temporary directory could not be created"; exit 2; }
trap 'rm -rf "$WORK"' EXIT

api_get() { # <url> -> the body in $WORK/body; exit 1 when no attempt got a 200
  local url="$1" attempt=1 total rest
  total=$(retry_total)
  while :; do
    github_attempt "$url" "$WORK"
    [ "$GH_CODE" != 200 ] || return 0
    if ! rest=$(retry_rest "$attempt" "$GH_AFTER"); then
      err "${url}: ${GH_REASON}, after ${attempt} attempts"
      return 1
    fi
    attempt=$((attempt + 1))
    echo "retrying ${url} in ${rest%%|*}s${rest#*|} (attempt ${attempt} of ${total}): ${GH_REASON}" >&2
    sleep "${rest%%|*}"
  done
}

field() { # <python expression over the JSON body, doc> -> its value on stdout
  python3 -c 'import json, sys
doc = json.load(open(sys.argv[1], "rb"))
print(eval(sys.argv[2]))' "$WORK/body" "$1"
}

api="https://api.github.com/repos/${REPO}"
api_get "$api" || exit 2
branch=$(field 'doc["default_branch"]') || exit 2
api_get "$api/rules/branches/$branch?per_page=100" || exit 2
ids=$(field '" ".join(str(i) for i in sorted({rule["ruleset_id"] for rule in doc}))') || exit 2
if [ -z "$ids" ]; then
  err "${REPO}: GitHub applies no ruleset to ${branch}"
  exit 2
fi

names="" status=0
for id in $ids; do
  api_get "$api/rulesets/$id" || exit 2
  name=$(field 'doc["name"]') || exit 2
  bypass=$(field 'doc.get("current_user_can_bypass", "")') || exit 2
  if [ -z "$bypass" ]; then
    err "${REPO}: ruleset ${name}: GitHub's answer holds no current_user_can_bypass; not read as no (Req 3.17)"
    [ "$status" -eq 1 ] || status=2
  elif [ "$bypass" != never ]; then
    err "${REPO}: ruleset ${name}: current_user_can_bypass is \"${bypass}\", so Renovate does not start; take the identity off that ruleset's bypass list (Req 3.17)"
    status=1
  fi
  names="${names:+$names, }${name}"
done
[ "$status" -eq 0 ] || exit "$status"
echo "check-no-bypass: the identity behind RENOVATE_TOKEN bypasses nothing on ${branch} of ${REPO} (rulesets: ${names})"
