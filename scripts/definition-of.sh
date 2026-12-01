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
# Not done yet (later slices of F25): the refusals by name (no attestation
# manifest, no provenance layer, a missing or malformed field, a definition
# that is missing or publishes elsewhere), the retries
# of a failed crane call, and the usage error. Until then any of these exits 1
# without the named message.
#
# Seams for the tests: a crane on PATH, the root argument.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

REPO="$1"; INDEX="$2"; ROOT="${3:-$(dirname "$HERE")}"

index=$(crane manifest "${REPO}@${INDEX}") || exit 1
dirs=()
while IFS= read -r att; do
  [ -n "$att" ] || continue
  layer=$(crane manifest "${REPO}@${att}" \
    | jq -r '.layers[]? | select(.annotations["in-toto.io/predicate-type"] == "https://slsa.dev/provenance/v1") | .digest') || exit 1
  dir=$(crane blob "${REPO}@${layer}" \
    | jq -r '.predicate.buildDefinition.externalParameters.request.root.request.args["vcs:localdir:dockerfile"] // empty') || exit 1
  # each distinct value once, in the order the index lists the platforms
  [[ " ${dirs[*]-} " == *" $dir "* ]] || dirs+=("$dir")
done < <(printf '%s' "$index" \
  | jq -r '.manifests[]? | select(.annotations["vnd.docker.reference.type"] == "attestation-manifest") | .digest')

if [ "${#dirs[@]}" -gt 1 ]; then
  list=$(printf '%s, ' "${dirs[@]}")
  printf '::error::definition-of: %s@%s: the platforms disagree on the definition: %s\n' "$REPO" "$INDEX" "${list%, }" >&2
  exit 1
fi
dir="${dirs[0]-}"
name="${dir#image/}"
[ "$(published_repository "$ROOT/image/$name/image.yaml")" = "$REPO" ] || exit 1
printf '%s\n' "$name"
