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
# A registry blip is not "this digest has no definition". A crane call that
# fails, or exits 0 with an answer that is not JSON, is tried again, resting
# between attempts as definition-lib.sh sets it (retry_total, retry_rest;
# DHC_RETRY_RESTS). Each retry is one line on stderr, "retrying crane
# <manifest|blob> <repository>@<digest> in <n>s (attempt <k> of <N>):
# <reason>"; crane's own stderr is not passed through. When no attempt is
# left the read fails by name, same shape as above:
#   <what> could not be read after <N> attempts: <last error line>
# where <what> is the index, attestation manifest <digest> or the provenance
# statement <layer digest>, and the last error line is the last line crane
# wrote on stderr in the last attempt ("the answer is not JSON" for an answer
# that was not).
#
# Called with fewer than two arguments or more than three: exit 2, one usage
# line on stderr, crane not called.
#
# Seams for the tests: a crane on PATH, DHC_RETRY_RESTS, the root argument.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  echo "usage: definition-of.sh <repository> <index-digest> [root]" >&2
  exit 2
fi
REPO="$1"; INDEX="$2"; ROOT="${3:-$(dirname "$HERE")}"
PREDICATE="https://slsa.dev/provenance/v1"

refuse() { # reason: the one ::error line, exit 1
  printf '::error::definition-of: %s@%s: %s\n' "$REPO" "$INDEX" "$1" >&2
  exit 1
}

# registry_read <what, for the message> <manifest|blob> <digest> -> the JSON
# answer on stdout; retried, then refused by name. Called in a command
# substitution, so the caller ends the run: x=$(registry_read ...) || exit 1.
registry_read() {
  local what="$1" kind="$2" ref="${REPO}@$3" out err reason rest attempt=1 total
  err=$(mktemp); total=$(retry_total)
  while :; do
    if out=$(crane "$kind" "$ref" 2>"$err"); then
      if printf '%s' "$out" | jq -e . >/dev/null 2>&1; then
        rm -f "$err"; printf '%s' "$out"; return 0
      fi
      reason="the answer is not JSON"
    else
      reason=$(grep . "$err" | tail -n 1)
      [ -n "$reason" ] || reason="crane $kind failed without a message"
    fi
    if ! rest=$(retry_rest "$attempt"); then
      rm -f "$err"
      refuse "$what could not be read after $attempt attempts: $reason"
    fi
    attempt=$((attempt + 1))
    echo "retrying crane $kind $ref in ${rest%%|*}s (attempt $attempt of $total): $reason" >&2
    sleep "${rest%%|*}"
  done
}

index=$(registry_read "the index" manifest "$INDEX") || exit 1
dirs=(); seen=0
while IFS= read -r att; do
  [ -n "$att" ] || continue
  seen=$((seen + 1))
  attman=$(registry_read "attestation manifest ${att}" manifest "$att") || exit 1
  layer=$(printf '%s' "$attman" \
    | jq -r --arg p "$PREDICATE" '.layers[]? | select(.annotations["in-toto.io/predicate-type"] == $p) | .digest') || exit 1
  [ -n "$layer" ] || refuse "attestation manifest ${att} has no provenance layer (predicate type ${PREDICATE})"
  # "<json type> <value>", so an absent field (null) and an empty string differ
  statement=$(registry_read "the provenance statement ${layer}" blob "$layer") || exit 1
  dir=$(printf '%s' "$statement" \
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
