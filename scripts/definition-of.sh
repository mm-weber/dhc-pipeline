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
# then, for each platform manifest the index lists, for the attestation
# manifest that is its build record (an entry whose annotation
# vnd.docker.reference.type is attestation-manifest and whose
# vnd.docker.reference.digest is the platform manifest's digest; crane manifest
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
# The field's value is text from the registry and the refusals go into a
# workflow log, so wherever a refusal shows a value it shows it as JSON
# ("image/valkey", a newline as \n): the refusal stays one line and nothing
# in the value can open a workflow command of its own. A value whose JSON
# form is longer than 200 characters is cut there, followed by
# "... (cut, <n> characters)".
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
#   vcs:localdir:dockerfile is <value>, not image/<one path segment ...>
#   the definition image/<dir>/image.yaml does not exist
#   the definition image/<dir>/image.yaml publishes to <other>, not to <repository>
#
# A digest without a readable build record has no definition. The platforms
# are walked, not the attestation manifests found, so a platform without a
# record never passes on its neighbour's. Fourteen refusals by name, each exit 1,
# nothing on stdout, one line on stderr,
# "::error::definition-of: <repository>@<index-digest>: <reason>":
#   the index is not an image index of the expected shape (its manifests
#     is not a list, or the list holds an entry that is not an object)
#   the index lists no attestation manifest
#   the index lists an attestation manifest under the digest <value>, not
#     sha256:<64 hex>
#   the index lists a platform manifest under the digest <value>, not
#     sha256:<64 hex>
#   attestation manifest <digest> refers to the digest <value>, not
#     sha256:<64 hex> (null when the entry names none)
#   attestation manifest <digest> refers to <digest>, which the index does
#     not list as a platform manifest
#   platform manifest <digest> has no build record (no attestation manifest
#     refers to it)
#   attestation manifest <digest> is not a manifest of the expected shape (a
#     JSON array, or its layers is there and is not a list)
#   attestation manifest <digest> has no provenance layer (predicate type ...)
#   attestation manifest <digest> has <n> provenance layers (predicate type
#     ...), want one (which one speaks for the platform is not ours to pick)
#   attestation manifest <digest> names its provenance layer by the digest
#     <value>, not sha256:<64 hex>
#   the provenance statement <layer digest> is not a provenance statement of
#     the expected shape (a JSON array, or a request.root that is a string)
#   the provenance statement <layer digest> has no vcs:localdir:dockerfile field
#   vcs:localdir:dockerfile is empty in the provenance statement <layer digest>
# A digest is text from the registry too: one that is not exactly
# sha256:<64 lowercase hex digits> is shown as JSON, like the field's value
# above, and never handed to crane.
# The index is checked whole before any record is read (its shape, then the
# next six, each in the order the index lists its entries), so it is never
# answered from the part read so far; after that the first platform with an
# unreadable record ends the run. None of these is retried: the answer was
# read, and it is the answer that is wrong.
#
# A registry blip is not "this digest has no definition". A crane call that
# fails, or exits 0 with an answer that is not one JSON document (no JSON, or
# two documents), is tried again, resting
# between attempts as definition-lib.sh sets it (retry_total, retry_rest;
# DHC_RETRY_RESTS). Each retry is one line on stderr, "retrying crane
# <manifest|blob> <repository>@<digest> in <n>s (attempt <k> of <N>):
# <reason>"; crane's own stderr is not passed through. When no attempt is
# left the read fails by name, same shape as above:
#   <what> could not be read after <N> attempts: <last error line>
# where <what> is the index, attestation manifest <digest> or the provenance
# statement <layer digest>, and the last error line is the last line crane
# wrote on stderr in the last attempt ("the answer is not one JSON document"
# for an answer that was not). Wherever crane's error line is shown it carries
# no carriage return, and one longer than 500 characters is cut there, followed
# by the same mark as a value.
#
# One failure is not a blip: an error line holding MANIFEST_UNKNOWN, or
# BLOB_UNKNOWN when a blob was asked for, is the registry saying it does not
# hold the reference, and it will not hold it on the next attempt either. It
# is not retried (a 404 without such a code is): one crane call, then
#   <what> does not exist in the registry: <the error line>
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

shown() { # <one line> [limit, default 200] -> the same, cut at that many characters with a mark
  local limit="${2:-200}"
  if [ "${#1}" -gt "$limit" ]; then printf '%s... (cut, %s characters)' "${1:0:$limit}" "${#1}"; else printf '%s' "$1"; fi
}

# registry_read <what, for the message> <manifest|blob> <digest> -> the JSON
# answer on stdout; retried, then refused by name. Called in a command
# substitution, so the caller ends the run: x=$(registry_read ...) || exit 1.
registry_read() {
  local what="$1" kind="$2" ref="${REPO}@$3" out err reason rest attempt=1 total
  err=$(mktemp); total=$(retry_total)
  while :; do
    if out=$(crane "$kind" "$ref" 2>"$err"); then
      if printf '%s' "$out" | jq -es 'length == 1 and (.[0] | . != null and . != false)' >/dev/null 2>&1; then
        rm -f "$err"; printf '%s' "$out"; return 0
      fi
      reason="the answer is not one JSON document"
    else
      reason=$(tr -d '\r' < "$err" | grep . | tail -n 1)
      [ -n "$reason" ] || reason="crane $kind failed without a message"
      # the code is looked for in the whole line, before the cut
      case "$kind $reason" in *MANIFEST_UNKNOWN* | "blob "*BLOB_UNKNOWN*)
        rm -f "$err"
        refuse "$what does not exist in the registry: $(shown "$reason" 500)" ;;
      esac
      reason=$(shown "$reason" 500)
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
# One line: "refuse <reason>" for the first thing wrong with the index, or
# else one line per platform's build record, "<attestation manifest digest>",
# in the order the index lists the platforms.
records=$(printf '%s' "$index" | jq -r '
  # a list entry that is not an object fails here, before anything is answered
  def is_att: .annotations["vnd.docker.reference.type"] == "attestation-manifest";
  def refers: .annotations["vnd.docker.reference.digest"];
  def is_digest: type == "string" and test("\\Asha256:[0-9a-f]{64}\\z");
  def shown: tojson | if length > 200 then "\(.[0:200])... (cut, \(length) characters)" else . end;
  # so does a manifests that is there and is not a list
  (.manifests | if . == null or type == "array" then . else error("not a list") end)
  | [.[]? | select(is_att)] as $atts
  | [.[]? | select(is_att | not)] as $platforms
  | if ($atts | length) == 0 then "refuse the index lists no attestation manifest"
    else
      (first($atts[] | select(.digest | is_digest | not)
        | "refuse the index lists an attestation manifest under the digest \(.digest | shown), not sha256:<64 hex>")
      // first($platforms[] | select(.digest | is_digest | not)
        | "refuse the index lists a platform manifest under the digest \(.digest | shown), not sha256:<64 hex>")
      // first($atts[] | select(refers | is_digest | not)
        | "refuse attestation manifest \(.digest) refers to the digest \(refers | shown), not sha256:<64 hex>")
      // first($atts[] | select(refers as $r | $platforms | all(.digest != $r))
        | "refuse attestation manifest \(.digest) refers to \(refers), which the index does not list as a platform manifest")
      // first($platforms[] | select(.digest as $d | $atts | all(refers != $d))
        | "refuse platform manifest \(.digest) has no build record (no attestation manifest refers to it)")
      // ($platforms[] | .digest as $d | $atts[] | select(refers == $d) | .digest))
    end' 2>/dev/null) || refuse "the index is not an image index of the expected shape"
case "$records" in "refuse "*) refuse "${records#refuse }" ;; esac
dirs=()
while IFS= read -r att; do
  [ -n "$att" ] || continue
  attman=$(registry_read "attestation manifest ${att}" manifest "$att") || exit 1
  # "<how many provenance layers> <the first one's digest, as one line of JSON>";
  # a layers that is there and is not a list fails here
  layer=$(printf '%s' "$attman" \
    | jq -r --arg p "$PREDICATE" '(.layers | if . == null or type == "array" then . else error("not a list") end) | [.[]? | select(.annotations["in-toto.io/predicate-type"] == $p) | .digest] | "\(length) \(.[0] | tojson)"' 2>/dev/null) \
    || refuse "attestation manifest ${att} is not a manifest of the expected shape"
  case "${layer%% *}" in
    0) refuse "attestation manifest ${att} has no provenance layer (predicate type ${PREDICATE})" ;;
    1) layer="${layer#* }"
       [[ "$layer" =~ ^\"sha256:[0-9a-f]{64}\"$ ]] \
         || refuse "attestation manifest ${att} names its provenance layer by the digest $(shown "$layer"), not sha256:<64 hex>"
       layer="${layer#\"}"; layer="${layer%\"}" ;;
    *) refuse "attestation manifest ${att} has ${layer%% *} provenance layers (predicate type ${PREDICATE}), want one" ;;
  esac
  statement=$(registry_read "the provenance statement ${layer}" blob "$layer") || exit 1
  # the value as one line of JSON, so an absent field (null) and an empty
  # string ("") differ and no newline of the value reaches the log
  dir=$(printf '%s' "$statement" \
    | jq -c '.predicate.buildDefinition.externalParameters.request.root.request.args["vcs:localdir:dockerfile"]' 2>/dev/null) \
    || refuse "the provenance statement ${layer} is not a provenance statement of the expected shape"
  case "$dir" in
    null) refuse "the provenance statement ${layer} has no vcs:localdir:dockerfile field" ;;
    '""') refuse "vcs:localdir:dockerfile is empty in the provenance statement ${layer}" ;;
  esac
  # each distinct value once, in the order the index lists the platforms
  [[ " ${dirs[*]-} " == *" $dir "* ]] || dirs+=("$dir")
done <<< "$records"

if [ "${#dirs[@]}" -gt 1 ]; then
  list=$(for dir in "${dirs[@]}"; do printf '%s, ' "$(shown "$dir")"; done)
  refuse "the platforms disagree on the definition: ${list%, }"
fi
dir="${dirs[0]-}"
name="${dir#\"image/}"; name="${name%\"}"
# a name, never a path: refused on its shape (a JSON string holding exactly
# image/<segment>) before any file is looked at
if ! [[ "$dir" =~ ^\"image/[A-Za-z0-9._-]+\"$ ]] || [ "$name" = . ] || [ "$name" = .. ]; then
  refuse "vcs:localdir:dockerfile is $(shown "$dir"), not image/<one path segment of letters, digits, dot, underscore, hyphen>"
fi
[ -f "$ROOT/image/$name/image.yaml" ] || refuse "the definition image/${name}/image.yaml does not exist"
published=$(published_repository "$ROOT/image/$name/image.yaml")
[ "$published" = "$REPO" ] || refuse "the definition image/${name}/image.yaml publishes to ${published}, not to ${REPO}"
printf '%s\n' "$name"
