#!/usr/bin/env bash
# definition-of.sh <repository> <index-digest> [root]
#
# Which definition (the directory under image/) built the index a repository
# holds under a digest (finding F25). Two definitions can publish to one
# repository (image/valkey-compat publishes to .../valkey), so the repository
# name does not say it. The BuildKit SLSA provenance statement each platform
# of the index carries does.
#
# crane is asked for the index (crane manifest <repository>@<index-digest>),
# then for each attestation manifest the index lists (an entry whose
# annotation vnd.docker.reference.type is attestation-manifest; crane manifest
# <repository>@<digest>), then for that manifest's provenance layer (the layer
# whose annotation in-toto.io/predicate-type is
# https://slsa.dev/provenance/v1; crane blob <repository>@<layer digest>).
# The layer is an in-toto statement; the directory is its
# predicate.buildDefinition.externalParameters.request.root.request.args
# ["vcs:localdir:dockerfile"], image/<dir>.
#
# Every platform's statement must name the same directory. When they name
# different ones the script refuses by name: exit 1, nothing on stdout, one
# line on stderr, "::error::definition-of: <repository>@<index-digest>: the
# platforms disagree on the definition: <value>, <value>", each distinct
# value once, in the order the index lists the platforms.
#
# The definition's name (<dir>) is printed on stdout when
# <root>/image/<dir>/image.yaml publishes to <repository>
# (definition-lib.sh, published_repository), exit 0. <root> defaults to the
# repository root above scripts/.
#
# The value is a name, never a path to follow: it must be exactly
# image/<one path segment of letters, digits, dot, underscore, hyphen>, and
# the segment may not be . or .. (both would leave image/<dir>). Anything
# else, a JSON value that is not a string included, is refused before any
# file is looked at. Three more refusals by name, same shape as below:
#   vcs:localdir:dockerfile is '<value>', not image/<one path segment ...>
#   the definition image/<dir>/image.yaml does not exist
#   the definition image/<dir>/image.yaml publishes to <other>, not to <repository>
#
# A digest without a readable build record has no definition. Four refusals
# by name, each exit 1, nothing on stdout, one line on stderr,
# "::error::definition-of: <repository>@<index-digest>: <reason>":
#   the index lists no attestation manifest
#   attestation manifest <digest> has no provenance layer (predicate type ...)
#   the provenance statement <layer digest> has no vcs:localdir:dockerfile field
#   vcs:localdir:dockerfile is empty in the provenance statement <layer digest>
# The first platform with an unreadable record ends the run.
#
# Not done yet (later slices of F25): the retries of a failed crane call and
# the usage error. Until then either exits 1 without the named message.
#
# Seams for the tests: a crane on PATH, the root argument.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

REPO="$1"; INDEX="$2"; ROOT="${3:-$(dirname "$HERE")}"
PREDICATE="https://slsa.dev/provenance/v1"

refuse() { # reason: the one ::error line, exit 1
  printf '::error::definition-of: %s@%s: %s\n' "$REPO" "$INDEX" "$1" >&2
  exit 1
}

index=$(crane manifest "${REPO}@${INDEX}") || exit 1
dirs=(); seen=0
while IFS= read -r att; do
  [ -n "$att" ] || continue
  seen=$((seen + 1))
  layer=$(crane manifest "${REPO}@${att}" \
    | jq -r --arg p "$PREDICATE" '.layers[]? | select(.annotations["in-toto.io/predicate-type"] == $p) | .digest') || exit 1
  [ -n "$layer" ] || refuse "attestation manifest ${att} has no provenance layer (predicate type ${PREDICATE})"
  # "<json type> <value>", so an absent field (null) and an empty string differ
  dir=$(crane blob "${REPO}@${layer}" \
    | jq -r '.predicate.buildDefinition.externalParameters.request.root.request.args["vcs:localdir:dockerfile"] | "\(type) \(.)"') || exit 1
  case "$dir" in
    "null "*) refuse "the provenance statement ${layer} has no vcs:localdir:dockerfile field" ;;
    "string ") refuse "vcs:localdir:dockerfile is empty in the provenance statement ${layer}" ;;
  esac
  dir="${dir#* }"
  # each distinct value once, in the order the index lists the platforms
  [[ " ${dirs[*]-} " == *" $dir "* ]] || dirs+=("$dir")
done < <(printf '%s' "$index" \
  | jq -r '.manifests[]? | select(.annotations["vnd.docker.reference.type"] == "attestation-manifest") | .digest')

[ "$seen" -gt 0 ] || refuse "the index lists no attestation manifest"
if [ "${#dirs[@]}" -gt 1 ]; then
  list=$(printf '%s, ' "${dirs[@]}")
  refuse "the platforms disagree on the definition: ${list%, }"
fi
dir="${dirs[0]-}"
name="${dir#image/}"
# a name, never a path: refused on its shape before any file is looked at
if ! [[ "$dir" =~ ^image/[A-Za-z0-9._-]+$ ]] || [ "$name" = . ] || [ "$name" = .. ]; then
  refuse "vcs:localdir:dockerfile is '${dir}', not image/<one path segment of letters, digits, dot, underscore, hyphen>"
fi
[ -f "$ROOT/image/$name/image.yaml" ] || refuse "the definition image/${name}/image.yaml does not exist"
published=$(published_repository "$ROOT/image/$name/image.yaml")
[ "$published" = "$REPO" ] || refuse "the definition image/${name}/image.yaml publishes to ${published}, not to ${REPO}"
printf '%s\n' "$name"
