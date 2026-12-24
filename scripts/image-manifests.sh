#!/usr/bin/env bash
# image-manifests.sh
#
# The platform manifests of the published images a pull request's added statements name (Req 6.73;
# FR-2). It reads on standard input lines <repository><TAB><tag>, what scripts/statement-images.sh
# prints, asks the registry for each with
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
set -euo pipefail

# One row per tag and platform manifest, in the order the pairs arrived, before the tags are joined.
rows=$(mktemp)
trap 'rm -f -- "$rows"' EXIT

# The pairs are read on their own descriptor, and the loop's standard input is empty: a tool in the
# loop that reads its stdin would otherwise take the pairs still to come, and those images would go
# unread.
while IFS=$'\t' read -r -u 3 repo tag; do
  crane manifest "$repo:$tag" | jq -r --arg repo "$repo" --arg tag "$tag" '
    .manifests[]
    | select(((.platform.os // "unknown") + "/" + (.platform.architecture // "unknown")) != "unknown/unknown")
    | select((.annotations["vnd.docker.reference.type"] // "") == "")
    | [$repo, $tag, (.platform.os + "/" + .platform.architecture), .digest]
    | @tsv' >>"$rows"
done 3<&0 </dev/null

# Rows are joined only when repository, platform and digest are the same: the same digest in two
# repositories is two images to pull.
awk -F'\t' -v OFS='\t' '
  { key = $1 FS $3 FS $4; if (key in tags) tags[key] = tags[key] "," $2; else tags[key] = $2 }
  END { for (key in tags) { split(key, k, FS); print k[1], tags[key], k[2], k[3] } }
' "$rows" | LC_ALL=C sort
