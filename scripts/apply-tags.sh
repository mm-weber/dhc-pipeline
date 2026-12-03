#!/usr/bin/env bash
# apply-tags.sh
#
# Moves a release leg's tags onto the signed digest one at a time (cluster
# 3.17b of the requirements check, Req 2.35 and 2.36). Called by build.yml's
# step "apply definition-derived tags".
#
# Reads from the environment:
#   IMAGE   the repository, e.g. ghcr.io/mm-weber/valkey
#   DIGEST  the signed digest, sha256: and 64 lowercase hex digits
#   TAGS    the tags as full references, one per line
#   NAME    the definition's name, for the messages
# A missing one, or a malformed DIGEST, ends the run with exit 2 before
# anything is written.
#
# The order (Req 2.35): the full version tag first, then major.minor, then
# major, counted by the dot-separated parts of the version before the first
# '-' (9.1.3-alpine3.23, then 9.1-alpine3.23, then 9-alpine3.23), whatever the
# order of TAGS; a variant suffix (-compat) keeps that order within its set.
# Tags with the same number of parts keep their input order.
#
# Each tag is written with crane, which copies the signed manifest's bytes:
# 'crane tag IMAGE@DIGEST <tag>' when the reference is in IMAGE's repository,
# 'crane copy IMAGE@DIGEST <ref>' otherwise; then read back with
# 'crane digest <ref>' before the next is written. A read-back that is not
# DIGEST, or a write or read that fails, moves no further tag and exits 1
# with an ::error:: line naming the tag and the tags not moved (Req 2.36);
# the step summary then lists the tags moved and the tags not moved. On
# success one line per tag is printed and '<NAME>: published <n> tag(s) on
# <DIGEST>' is appended to GITHUB_STEP_SUMMARY.
#
# Nothing is rolled back after a stop: with this order the tags written are
# the full version first, and the aliases not written stay on the last good
# release.
set -euo pipefail

for v in IMAGE DIGEST TAGS NAME; do
  if [ -z "${!v:-}" ]; then
    echo "apply-tags.sh: ${v} is not set" >&2
    exit 2
  fi
done
if ! [[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "apply-tags.sh: DIGEST '${DIGEST}' is not a digest (sha256: and 64 lowercase hex digits)" >&2
  exit 2
fi
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"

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
    echo "not moved: ${tags[*]:$1}"
  } >>"$SUMMARY"
  exit 1
}

for i in "${!tags[@]}"; do
  ref="${tags[$i]}"
  if [ "${ref%:*}" = "$IMAGE" ]; then
    crane tag "${IMAGE}@${DIGEST}" "${ref##*:}" || stop "$i" "writing tag ${ref} from ${IMAGE}@${DIGEST} failed"
  else
    crane copy "${IMAGE}@${DIGEST}" "$ref" || stop "$i" "writing tag ${ref} from ${IMAGE}@${DIGEST} failed"
  fi
  got=$(crane digest "$ref") || stop "$i" "reading tag ${ref} back failed"
  if [ "$got" != "$DIGEST" ]; then
    moved+=("$ref")
    stop "$i" "tag ${ref} resolves to ${got}, not the signed digest ${DIGEST}"
  fi
  moved+=("$ref")
  echo "${ref} -> ${DIGEST}"
done

echo "${NAME}: published ${#tags[@]} tag(s) on ${DIGEST}" >>"$SUMMARY"
