#!/usr/bin/env bash
# check-removed.sh <root>
#
# The daily check of the repositories the catalogue no longer publishes
# (requirements check, finding F8). The other daily checks build their
# repository list from image/*/image.yaml, so a repository that left the tree
# is scanned by none of them; a tag still served from it is an image somebody
# can pull that nothing watches. catalogue-policy.yaml's removed list names
# every pair (definition, repository) that left, read through definition-lib's
# removed_pairs. For each distinct repository of that list:
#
#   - one a current definition still publishes (an image: line read through
#     published_repository) is said so in one line and not asked: its digests
#     are the rescan's;
#   - one of which every entry is marked served_by: upstream (a fork's record of
#     upstream's repository, read through removed_upstream) is not asked: one
#     plain line. One unmarked entry, and it is asked;
#   - any other is asked for its tags as an anonymous consumer would ask: a
#     pull token, then every page of the tag list (the Link header's
#     rel="next"). Tags starting "sha256-" (signatures and attestations stored
#     under a digest's name) are no catalogue tags and are left out. A tag left
#     is one ::error line naming the repository, the definitions that
#     published there, how many tags and the first five;
#   - a token request, or the request for the first list page, refused by the
#     registry itself is an answer: no anonymous consumer can pull, one plain
#     line. That is a 401, 403 or 404 without a Retry-After header or an
#     x-ratelimit-remaining of 0, whose JSON body has a non-empty errors list
#     with every code DENIED, UNAUTHORIZED or NAME_UNKNOWN (as measured at
#     ghcr.io on 2026-12-01). A later page refused is no answer: the first page
#     was served.
#
# Anything else (a failed connection, another status, a rate limit or a proxy's
# page under one of those statuses, a 200 that is not the expected JSON or
# names another repository, a Link to a page already read or out of this tag
# list) is tried again, resting as definition-lib.sh sets it (retry_total, retry_rest;
# DHC_RETRY_RESTS), each retry one line on stderr. When no attempt is left the
# repository fails by name in one ::error line: an unreadable list is never
# "no tags".
#
# Requests are curl with NO credentials, as check-visibility.sh's are and for
# its reason: the rescan job logs into ghcr, and the question is what ANYONE
# can pull. -q keeps a curlrc out; a list request carries only the anonymous
# token the registry just issued, and only to that repository's tag list.
#
# Exit codes: 0 no tag left in any repository asked, or no entries; 1 a repository has tags
# left or could not be read (every repository is checked first), or no
# temporary directory could be created; 2 usage, a removed list removed_pairs
# refuses, or an image.yaml that cannot be read.
#
# Seams for the tests: a curl on PATH, DHC_RETRY_RESTS.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

err() { printf '::error::check-removed: %s\n' "$1" >&2; }

if [ $# -ne 1 ] || [ -z "$1" ]; then
  err "usage: check-removed.sh <root>"
  exit 2
fi
ROOT="${1%/}"

pairs=$(removed_pairs "$ROOT") || exit 2
upstream=$(removed_upstream "$ROOT") || exit 2
if [ -z "$pairs" ]; then
  echo "check-removed: the removed list has no entries; nothing to check"
  exit 0
fi

published=""
for f in "$ROOT"/image/*/image.yaml; do
  [ -f "$f" ] || continue
  if ! repo=$(published_repository "$f"); then
    err "$f cannot be read"
    exit 2
  fi
  published+="$repo"$'\n'
done

if ! WORK=$(mktemp -d); then
  err "a temporary directory could not be created (TMPDIR=${TMPDIR:-/tmp})"
  exit 1
fi
trap 'rm -rf "$WORK"' EXIT

# read_answer <token|list|refusal> <url>: judges the answer in $WORK/body and
# $WORK/headers: a 200 as token or list, a 401, 403 or 404 as refusal. A token
# answer: the token on stdout. A list page: its catalogue tags are appended to
# $WORK/tags, its url to $WORK/seen, and the next page's url (empty on the last
# page) is on stdout. The registry's own refusal: nothing on stdout. Anything
# else: the problem on stdout, exit 1, and no file is written.
read_answer() {
  python3 - "$1" "$2" "$WORK" <<'PY'
import json, os, re, sys
from urllib.parse import urljoin
kind, url, work = sys.argv[1:]
def refuse(msg):
    print(msg)
    sys.exit(1)
def header_values(name):
    values = []
    with open(os.path.join(work, "headers"), encoding="latin-1") as f:
        for line in f:
            if line.startswith("HTTP/"):
                values = []  # a proxy's response precedes the registry's
            elif line.lower().startswith(name + ":"):
                values.append(line.split(":", 1)[1].strip())
    return values
try:
    with open(os.path.join(work, "body"), "rb") as f:
        doc = json.load(f)
except (OSError, ValueError, RecursionError):
    refuse("HTTP 200 that is not JSON" if kind != "refusal" else "not JSON")
if not isinstance(doc, dict):
    refuse("HTTP 200 whose JSON is not an object" if kind != "refusal" else "JSON that is not an object")
if kind == "refusal":
    try:
        limited = header_values("retry-after") or "0" in header_values("x-ratelimit-remaining")
    except OSError:
        refuse("an answer without headers")
    if limited:
        refuse("a rate limit")
    errors = doc.get("errors")
    if not isinstance(errors, list) or not errors or not all(
            isinstance(e, dict) and e.get("code") in ("DENIED", "UNAUTHORIZED", "NAME_UNKNOWN") for e in errors):
        refuse("an answer that is no refusal of the registry's own")
    sys.exit(0)
if kind == "token":
    token = doc.get("token")
    if not isinstance(token, str) or not re.fullmatch(r"[A-Za-z0-9._~+/=-]+", token):
        refuse("HTTP 200 whose JSON holds no token")
    print(token)
    sys.exit(0)
# https://<host>/v2/<path>/tags/list
if doc.get("name") != url.split("?", 1)[0].split("/", 4)[4].removesuffix("/tags/list"):
    refuse("HTTP 200 whose JSON does not name the repository")
tags = doc.get("tags")
if tags is None and "tags" in doc:
    tags = []  # the registry's empty list
if not isinstance(tags, list) or not all(
        isinstance(t, str) and re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._-]{0,127}", t) for t in tags):
    refuse("HTTP 200 whose JSON holds no list of tags")
link = ", ".join(header_values("link"))
found = re.search(r'<([^<>]*)>[^<>]*?;\s*rel\s*=\s*"?next\b', link, re.I)
if link and not found and re.search(r"\bnext\b", link, re.I):
    refuse("a Link header that cannot be read")
following = ""
seen_file = os.path.join(work, "seen")
if found:
    following = urljoin(url, found.group(1))
    base = url.split("?", 1)[0] + "?"
    if not following.startswith(base) or not re.fullmatch(r"[!-~]+", following):
        refuse("a Link header that leaves the repository's tag list")
    seen = [url]
    if os.path.exists(seen_file):
        with open(seen_file, encoding="utf-8") as f:
            seen += f.read().splitlines()
    if following in seen:
        refuse("a Link header to a page already read")
with open(seen_file, "a", encoding="utf-8") as f:
    f.write(url + "\n")
with open(os.path.join(work, "tags"), "a", encoding="utf-8") as f:
    f.writelines(t + "\n" for t in tags if not t.startswith("sha256-"))
print(following)
PY
}

# ask <token|list> <url> [curl args...] -> 0 with ANSWER as read_answer prints
# it; 3 with CODE when the registry itself refused (401, 403, 404, judged by
# read_answer); 1 with REASON when no attempt was answered. Not for a command substitution: it sets variables.
ask() {
  local kind="$1" url="$2" attempt=1 total after rest
  shift 2
  total=$(retry_total)
  while :; do
    after=""
    # a stale file must not stand in for an answer without a body
    rm -f "$WORK/body" "$WORK/headers"
    if ! CODE=$(curl -q -sS -g --max-time 60 -o "$WORK/body" -D "$WORK/headers" -w '%{http_code}' "$@" "$url" 2>"$WORK/err"); then
      REASON=$(tr -d '\r' < "$WORK/err" | grep . | tail -n 1)
      REASON="${REASON:-curl failed without a message}"
    else
      # a served answer carries no rest: a 200 that cannot be read rests as set
      [ "$CODE" != 200 ] && [ -f "$WORK/headers" ] && after=$(header_value retry-after "$WORK/headers")
      case "$CODE" in
        200)
          if ANSWER=$(read_answer "$kind" "$url"); then return 0; fi
          REASON="${ANSWER:-the answer could not be read}" ;;
        401 | 403 | 404)
          # a later page refused is no answer: an earlier one was served
          if [ "$kind" = list ] && [ -s "$WORK/seen" ]; then
            REASON="HTTP $CODE on a later page"
          elif ANSWER=$(read_answer refusal "$url"); then
            return 3
          else
            REASON="HTTP $CODE, ${ANSWER:-the answer could not be read}"
          fi ;;
        *)
          REASON="HTTP $CODE" ;;
      esac
    fi
    if ! rest=$(retry_rest "$attempt" "$after"); then
      REASON="$REASON, after $attempt attempts"
      return 1
    fi
    attempt=$((attempt + 1))
    echo "retrying $url in ${rest%%|*}s${rest#*|} (attempt $attempt of $total): $REASON" >&2
    sleep "${rest%%|*}"
  done
}

# list_tags <repository> -> as ask: 0 with every catalogue tag in $WORK/tags,
# 3 or 1 with WHAT naming the request.
list_tags() {
  local host="${1%%/*}" path="${1#*/}" token url
  rm -f "$WORK/seen"; : > "$WORK/tags"
  WHAT="pull-token request"
  ask token "https://${host}/token?scope=repository:${path}:pull" || return
  token="$ANSWER"
  WHAT="tag list request"
  url="https://${host}/v2/${path}/tags/list?n=1000"
  while [ -n "$url" ]; do
    ask list "$url" -H "Authorization: Bearer $token" || return
    url="$ANSWER"
  done
}

definitions_of() { # repository, pairs -> its definitions, comma-separated
  awk -F'\t' -v r="$1" '$2 == r { printf "%s%s", sep, $1; sep = ", " }' <<<"$2"
}

failures=0
while IFS= read -r repo; do
  definitions=$(definitions_of "$repo" "$pairs")
  if grep -qxF -- "$repo" <<<"$published"; then
    echo "check-removed: ${repo} (removed from ${definitions}) is still published by a current definition; its digests are the rescan's"
    continue
  fi
  if [ "$definitions" = "$(definitions_of "$repo" "$upstream")" ]; then
    echo "check-removed: ${repo} (${definitions}) is not asked: every entry for it says upstream serves it"
    continue
  fi
  list_tags "$repo"; rc=$?
  if [ "$rc" -eq 3 ]; then
    echo "check-removed: ${repo} (${definitions}) answered ${CODE} to an anonymous ${WHAT}; no anonymous consumer can pull from it"
  elif [ "$rc" -ne 0 ]; then
    err "${repo} (${definitions}): the anonymous ${WHAT} got no usable answer, so its tags are not known: ${REASON}"
    failures=$((failures + 1))
  elif [ -s "$WORK/tags" ]; then
    tags=$(awk '!seen[$0]++' "$WORK/tags")
    first=$(head -n 5 <<<"$tags" | paste -sd, | sed 's/,/, /g')
    err "${repo} (${definitions}) is no longer published but still serves $(grep -c . <<<"$tags") tag(s) to an anonymous consumer, unscanned; the first: ${first}"
    failures=$((failures + 1))
  else
    echo "check-removed: ${repo} (${definitions}) serves no catalogue tag to an anonymous consumer"
  fi
done < <(cut -f2 <<<"$pairs" | awk '!seen[$0]++')

[ "$failures" -eq 0 ] || exit 1
