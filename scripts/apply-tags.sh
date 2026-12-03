#!/usr/bin/env bash
# apply-tags.sh
#
# Moves a release leg's tags onto the signed digest one at a time (cluster
# 3.17b of the requirements check, Req 2.34, 2.35 and 2.36). Called by
# build.yml's step "apply definition-derived tags".
#
# Reads from the environment:
#   IMAGE   the repository, e.g. ghcr.io/mm-weber/valkey
#   DIGEST  the signed digest, sha256: and 64 lowercase hex digits
#   TAGS    the tags as full references, one per line, each IMAGE:<tag>
#           (blank lines skipped)
#   NAME    the definition's name, for the messages
#   RUN_SHA the commit the leg was built from, 40 lowercase hex digits
#   GITHUB_SERVER_URL, GITHUB_REPOSITORY  the repository main is read from
# A missing one, a malformed DIGEST or RUN_SHA, or a TAGS line that is not
# IMAGE:<tag> (the meta step always writes that; a bare '9.1.3' would name
# Docker Hub's library/9.1.3) ends the run with exit 2 naming it, before
# anything is read or written.
#
# Only the tip of main moves tags (Req 2.34). Before any crane call main's tip
# is read with 'git ls-remote <server>/<repo> refs/heads/main' (the repository
# is public, no token), tried again as definition-lib.sh sets it (retry_total,
# retry_rest; DHC_RETRY_RESTS). When the tip is not RUN_SHA no tag is moved:
# '::notice::<NAME>: not tagged: built from <RUN_SHA short>, main is now at
# <tip short> (Req 2.34)' is printed and appended to GITHUB_STEP_SUMMARY, exit
# 0. A re-run of an older nightly after a newer bump merged would otherwise
# move the aliases back to the older build. When the tip cannot be read, or
# lists no main, no tag is moved and the run exits 1 naming the read: never
# tag on an unknown tip.
#
# The order (Req 2.35): the full version tag first, then major.minor, then
# major, counted by the dot-separated parts of the version before the first
# '-' (9.1.3-alpine3.23, then 9.1-alpine3.23, then 9-alpine3.23), whatever the
# order of TAGS; a variant suffix (-compat) keeps that order within its set.
# Tags with the same number of parts keep their input order.
#
# Each tag is written with 'crane tag IMAGE@DIGEST <tag>' (the bare tag),
# which copies the signed manifest's bytes, then read back with
# 'crane digest <ref>' before the next is written. A read-back that is not
# DIGEST, or a write or read that fails, moves no further tag and exits 1
# with an ::error:: line naming the tag and the tags not moved (Req 2.36);
# the step summary then lists the tags moved (a tag that read back another
# digest was written, so it is among them) and the tags not moved, no tag on
# both lines. On
# success one line per tag is printed and '<NAME>: published <n> tag(s) on
# <DIGEST>' is appended to GITHUB_STEP_SUMMARY.
#
# Nothing is rolled back after a stop: with this order the tags written are
# the full version first, and the aliases not written stay on the last good
# release.
set -euo pipefail

for v in IMAGE DIGEST TAGS NAME RUN_SHA GITHUB_SERVER_URL GITHUB_REPOSITORY; do
  if [ -z "${!v:-}" ]; then
    echo "apply-tags.sh: ${v} is not set" >&2
    exit 2
  fi
done
if ! [[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "apply-tags.sh: DIGEST '${DIGEST}' is not a digest (sha256: and 64 lowercase hex digits)" >&2
  exit 2
fi
if ! [[ "$RUN_SHA" =~ ^[0-9a-f]{40}$ ]]; then
  echo "apply-tags.sh: RUN_SHA '${RUN_SHA}' is not a commit (40 lowercase hex digits)" >&2
  exit 2
fi
while IFS= read -r ref; do
  [ -n "$ref" ] || continue
  tag="${ref#"${IMAGE}:"}"
  if [ "$tag" = "$ref" ] || [ -z "$tag" ] || [[ "$tag" == *[/:]* ]]; then
    echo "apply-tags.sh: TAGS line '${ref}' is not ${IMAGE}:<tag>" >&2
    exit 2
  fi
done <<<"$TAGS"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

# Main's tip, read before any crane call (Req 2.34).
url="${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}"
attempt=1; total=$(retry_total)
while :; do
  if listing=$(git ls-remote "$url" refs/heads/main 2>&1); then
    tip=$(awk '$2 == "refs/heads/main" { print $1; exit }' <<<"$listing")
    [ -n "$tip" ] && break
    reason="no refs/heads/main listed"
  else
    reason=$(tr '\n' ' ' <<<"$listing")
  fi
  if ! rest=$(retry_rest "$attempt"); then
    echo "::error::${NAME}: main's tip could not be read (git ls-remote ${url} refs/heads/main: ${reason%% }, after ${attempt} attempts); no tag moved (Req 2.34)"
    exit 1
  fi
  attempt=$((attempt + 1))
  echo "retrying git ls-remote ${url} refs/heads/main in ${rest%%|*}s (attempt ${attempt} of ${total}): ${reason%% }" >&2
  sleep "${rest%%|*}"
done
if [ "$tip" != "$RUN_SHA" ]; then
  skip="${NAME}: not tagged: built from ${RUN_SHA:0:7}, main is now at ${tip:0:7} (Req 2.34)"
  echo "::notice::${skip}"
  echo "$skip" >>"$SUMMARY"
  exit 0
fi

# Order: most version parts first, input order kept among equals.
mapfile -t tags < <(
  i=0
  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    tag="${ref##*:}"
    version="${tag%%-*}"
    dots="${version//[^.]/}"
    printf '%d\t%d\t%s\n' "${#dots}" "$i" "$ref"
    i=$((i + 1))
  done <<<"$TAGS" | sort -t $'\t' -k1,1nr -k2,2n | cut -f3-
)

moved=()
stop() { # stop <index of the tag that failed> <message>
  local rest=("${tags[@]:$(($1 + 1))}")
  echo "::error::${NAME}: $2; stopped before ${rest[*]:-no further tag} (Req 2.36)"
  {
    echo "${NAME}: stopped at ${tags[$1]}, the tags after it not written (Req 2.36)"
    echo "moved: ${moved[*]:-none}"
    echo "not moved: ${tags[*]:${#moved[@]}}"
  } >>"$SUMMARY"
  exit 1
}

for i in "${!tags[@]}"; do
  ref="${tags[$i]}"
  crane tag "${IMAGE}@${DIGEST}" "${ref#"${IMAGE}:"}" || stop "$i" "writing tag ${ref} from ${IMAGE}@${DIGEST} failed"
  got=$(crane digest "$ref") || stop "$i" "reading tag ${ref} back failed"
  if [ "$got" != "$DIGEST" ]; then
    moved+=("$ref")
    stop "$i" "tag ${ref} resolves to ${got}, not the signed digest ${DIGEST}"
  fi
  moved+=("$ref")
  echo "${ref} -> ${DIGEST}"
done

echo "${NAME}: published ${#tags[@]} tag(s) on ${DIGEST}" >>"$SUMMARY"
