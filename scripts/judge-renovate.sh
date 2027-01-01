#!/usr/bin/env bash
# judge-renovate.sh <owner/repo> <head commit> <verdict file>
#
# The verdict on one Renovate pull request, for review-renovate.sh to act on:
# the approval job's first half (Req 3.18, 3.19; task 34.14). It runs from a
# checkout of main and asks two things:
#
# 1. admit-renovate.sh, whether the change is one that needs no person. The pull
#    request's commit is fetched into a fresh clone without a file checked out,
#    so it is data here and nothing of it runs.
# 2. For a definition's patch, whether the release has aged three days (Req
#    3.7): the newest status renovate/stability-days that Renovate itself set on
#    the commit must be "success". It follows the push by seconds, so while
#    there is none it is looked for again, as definition-lib.sh sets the rests.
#
# Renovate's login and the address its commits carry are catalogue-policy.yaml's
# renovate.login and renovate.author. GITHUB_TOKEN, when set, goes to GitHub.
#
# The verdict file holds "not-admitted" from the start and "approve" only as the
# last act, so a run that is ended on the way leaves no approval. Its form is
# admit-renovate.sh's.
#
# Exit 0 with either verdict; admit-renovate.sh's 1 or 2 when it ends so; 2 when
# something could not be read, or Renovate set no such status.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

[ $# -eq 3 ] || { echo "::error::judge-renovate: usage: judge-renovate.sh <owner/repo> <head commit> <verdict file>" >&2; exit 2; }
REPO="$1" HEAD="$2" VERDICT="$3"
CONTEXT=renovate/stability-days

not_admitted() { # <reason> -> the verdict file
  jq -n --arg h "$HEAD" --arg r "$1" '{verdict: "not-admitted", head: $h, reasons: [{file: null, line: null, reason: $r}]}' > "$VERDICT" ||
    { echo "::error::judge-renovate: $VERDICT: the verdict cannot be written" >&2; exit 2; }
}
stop() { # <reason> -> "not-admitted", and the job red
  not_admitted "$1"
  echo "::error::judge-renovate: $1 (Req 3.19)" | defused >&2
  exit 2
}
says() { jq -e --arg v "$1" '.verdict == $v' "$WORK/verdict" > /dev/null 2>&1; } # <verdict>: whether admit-renovate.sh wrote it
declared() { # <key under renovate> -> its value in the policy file, or the end
  python3 -I -c 'import sys, yaml; print(yaml.safe_load(open(sys.argv[1]))["renovate"][sys.argv[2]])' \
    "$ROOT/catalogue-policy.yaml" "$1" 2> /dev/null
}

not_admitted "the judgement did not come to its end"
LOGIN=$(declared login) || stop "catalogue-policy.yaml declares no renovate.login"
AUTHOR=$(declared author) || stop "catalogue-policy.yaml declares no renovate.author"
WORK=$(mktemp -d) || stop "a temporary directory could not be created"
trap 'rm -rf "$WORK"' EXIT

BASE=$(git -C "$ROOT" rev-parse HEAD) || stop "main's commit cannot be read"
git clone -q --no-checkout "$ROOT" "$WORK/clone" || stop "main cannot be cloned"
attempt=1
until git -C "$WORK/clone" fetch -q --no-tags "${DHC_GITHUB_URL:-https://github.com}/$REPO.git" "$HEAD" 2> "$WORK/err"; do
  rest=$(retry_rest "$attempt") || stop "origin not read: the pull request's commit, after $attempt attempts: $(tail -n 1 "$WORK/err")"
  sleep "${rest%%|*}"; attempt=$((attempt + 1))
done

RENOVATE_AUTHOR="$AUTHOR" "$HERE/admit-renovate.sh" "$WORK/clone" "$BASE" "$HEAD" "$WORK/verdict"; code=$?
if says not-admitted; then cp "$WORK/verdict" "$VERDICT"; exit "$code"; fi
[ "$code" -eq 0 ] || exit "$code"
says approve || stop "admit-renovate.sh left no verdict"

git -C "$WORK/clone" diff --quiet "$BASE...$HEAD" -- image/; code=$?
case $code in
  0) ;; # a chart's digest: our own image, which has no age to wait for
  1)
    attempt=1
    while :; do
      # The first page, newest first: Renovate writes one only when it changes.
      answer=$(github_read "repos/$REPO/commits/$HEAD/statuses") || stop "origin not read: $answer"
      state=$(jq -er --arg c "$CONTEXT" --arg l "$LOGIN" \
        'arrays | map(select(.context == $c and .creator.login == $l)) | .[0].state // "none"' <<< "$answer") ||
        stop "origin not read: the commit's statuses are no list"
      [ "$state" = none ] || break
      rest=$(retry_rest "$attempt") || stop "no status $CONTEXT by $LOGIN on the commit, after $attempt reads"
      sleep "${rest%%|*}"; attempt=$((attempt + 1))
    done
    [ "$state" = success ] || { not_admitted "$CONTEXT is $state: the release has not aged three days (Req 3.7)"; exit 0; } ;;
  *) stop "the changed files cannot be read" ;;
esac
cp "$WORK/verdict" "$VERDICT"
