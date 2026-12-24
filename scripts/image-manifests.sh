#!/usr/bin/env bash
# image-manifests.sh [<summary-file>]
#
# The platform manifests of the published images a pull request's added statements name (Req 6.73;
# FR-2 to FR-4). It reads on standard input lines <repository><TAB><tag>, what
# scripts/statement-images.sh prints, a last line that does not end in a newline too, asks the
# registry for each with
#   crane manifest <repository>:<tag>
# and prints on standard output, for a tag that serves an image index, one row per platform
# manifest, tab-separated, the rows sorted:
#   <repository>  <tags>  <platform>  <digest>
# the platform as os/architecture and the digest that manifest's own (sha256:...), so that each can
# be pulled by digest. Entries of the index whose platform is unknown/unknown, or that carry the
# annotation vnd.docker.reference.type (BuildKit's attestation manifests), are no images and are
# left out, by the filter scripts/enumerate-catalogue.sh uses, so the two read an index alike.
# Several tags of a repository that serve the same manifest give one row, the tags joined by commas
# in the order the pairs arrived, so that each manifest is read once and not once per tag.
# A tag no image is published under is not measured and fails nothing. The registry says so by
# answering crane's read with MANIFEST_UNKNOWN, the repository is there and the tag is not, or with
# DENIED, no repository of that name can be read without credentials, which is what a definition
# never published gives (both as measured at ghcr.io on 2026-12-24 with crane 0.22.1). For each
# such pair it prints no row and one line on standard error,
#   ::notice::<repository>:<tag>: not measured, no image is published under this tag (the registry answered <CODE>) (Req 6.73)
# and, given <summary-file>, appends one line to that file,
#   - `<repository>:<tag>`: not measured, no image is published under this tag (the registry answered <CODE>)
# then reads the pairs that follow. Any other failed read gave no answer about the image and fails
# by name: it prints one line on standard error,
#   ::error::<repository>:<tag>: its manifest could not be read (<crane's standard error, on one line>), so nothing says which images to read (Req 6.73)
# and crane's text nowhere else, then reads the pairs that follow, so that every pair is read and
# every failure named in one run. A tag that serves something other than an image index, a single
# image manifest or bytes that are no JSON, names no platform, so nothing says which runner reads
# it. It fails by name in the same way, with no row, none of jq's own text and the line
#   ::error::<repository>:<tag>: what this tag serves is not an image index, so its platform manifests cannot be read (Req 6.73)
# A platform manifest for a platform other than linux/amd64 and linux/arm64 fails by name too: the
# read runs each manifest on a runner of its own processor and has a runner for these two, the
# platforms catalogue-policy.yaml admits. Such an entry of an index gets no row and the line
#   ::error::<repository>:<tag>: its manifest <digest> is for <platform>, and the read has a runner for linux/amd64 and linux/arm64 only (Req 6.73)
# The linux/amd64 and linux/arm64 manifests of that index and the pairs that follow give their rows.
# A tag whose index names no image, its list empty or holding attestation manifests alone, would
# give no row, and the image a statement names would go unread while the run stays green. It fails
# by name in the same way, with the line
#   ::error::<repository>:<tag>: its index names no image, so there is nothing to read (Req 6.73)
# Exit 0 when every pair gave its rows or its notice; 1 when a read failed, a tag serves no index,
# an index names no image or a manifest is for a platform without a runner, each named; 2 for usage.
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "usage: image-manifests.sh [<summary-file>]" >&2
  exit 2
fi
summary=${1:-}

# What crane printed for the pair being read, the images its index names, and rows: one row per tag
# and platform manifest, in the order the pairs arrived, before the tags are joined.
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
: >"$tmp/rows"

# The registry's two answers for a tag no image is published under, as crane 0.22.1 prints them in
# its last line: "... GET <address>: <CODE>: <the registry's words>" (ghcr.io, 2026-12-24). The
# colons around the code keep a tag or a path that merely spells one of them from matching.
unpublished=': (MANIFEST_UNKNOWN|DENIED): '

# The platforms the read has a runner for: the two catalogue-policy.yaml admits (Req 7.7) and the
# two the workflow's read jobs run on. A third is refused by name here, not passed over.
runners=(linux/amd64 linux/arm64)

rc=0

# The pairs are read on their own descriptor, and the loop's standard input is empty: a tool in the
# loop that reads its stdin would otherwise take the pairs still to come, and those images would go
# unread. read answers false for a last line without a newline, though it holds a pair: the second
# test keeps that pair from being passed over without a word.
while IFS=$'\t' read -r -u 3 repo tag || [ -n "$repo" ]; do
  crane manifest "$repo:$tag" >"$tmp/served" 2>"$tmp/err" && code=0 || code=$?
  if [ "$code" -ne 0 ]; then
    if [[ $(<"$tmp/err") =~ $unpublished ]]; then
      said="not measured, no image is published under this tag (the registry answered ${BASH_REMATCH[1]})"
      echo "::notice::$repo:$tag: $said (Req 6.73)" >&2
      [ -z "$summary" ] || printf -- '- `%s`: %s\n' "$repo:$tag" "$said" >>"$summary"
    else
      # No answer about the image: the run is red, but only at the end, since a run that stopped here
      # would leave the pairs that follow unread and unnamed. crane's lines are joined by a space, an
      # ::error:: being one line.
      echo "::error::$repo:$tag: its manifest could not be read ($(paste -sd' ' "$tmp/err")), so nothing says which images to read (Req 6.73)" >&2
      rc=1
    fi
    continue
  fi
  # What crane said beside a manifest it did serve is passed on.
  cat "$tmp/err" >&2
  # An index is what holds a list of manifests, the test scripts/enumerate-catalogue.sh makes of
  # one. Anything else names no platform; jq's own words about it would name no tag, so they are
  # not passed on.
  if ! jq -e '.manifests | type == "array"' "$tmp/served" >/dev/null 2>&1; then
    echo "::error::$repo:$tag: what this tag serves is not an image index, so its platform manifests cannot be read (Req 6.73)" >&2
    rc=1
    continue
  fi
  jq -r '
    .manifests[]
    | select(((.platform.os // "unknown") + "/" + (.platform.architecture // "unknown")) != "unknown/unknown")
    | select((.annotations["vnd.docker.reference.type"] // "") == "")
    | [(.platform.os + "/" + .platform.architecture), .digest]
    | @tsv' "$tmp/served" >"$tmp/images"
  # Without a word such an index would give no row and a green run with the image unread.
  if [ ! -s "$tmp/images" ]; then
    echo "::error::$repo:$tag: its index names no image, so there is nothing to read (Req 6.73)" >&2
    rc=1
    continue
  fi
  while IFS=$'\t' read -r platform digest; do
    if [ "$platform" = "${runners[0]}" ] || [ "$platform" = "${runners[1]}" ]; then
      printf '%s\t%s\t%s\t%s\n' "$repo" "$tag" "$platform" "$digest" >>"$tmp/rows"
    else
      echo "::error::$repo:$tag: its manifest $digest is for $platform, and the read has a runner for ${runners[0]} and ${runners[1]} only (Req 6.73)" >&2
      rc=1
    fi
  done <"$tmp/images"
done 3<&0 </dev/null

# Rows are joined only when repository, platform and digest are the same: the same digest in two
# repositories is two images to pull.
awk -F'\t' -v OFS='\t' '
  { key = $1 FS $3 FS $4; if (key in tags) tags[key] = tags[key] "," $2; else tags[key] = $2 }
  END { for (key in tags) { split(key, k, FS); print k[1], tags[key], k[2], k[3] } }
' "$tmp/rows" | LC_ALL=C sort
exit "$rc"
