#!/usr/bin/env bash
# image-manifests.sh
#
# The platform manifests of the published images a pull request's added statements name (Req 6.73;
# FR-2). It reads on standard input lines <repository><TAB><tag>, what scripts/statement-images.sh
# prints, asks the registry for each with
#   crane manifest <repository>:<tag>
# and prints on standard output, for a tag that serves an image index, one row per platform
# manifest, tab-separated, the rows sorted:
#   <repository>  <tag>  <platform>  <digest>
# the platform as os/architecture and the digest that manifest's own (sha256:...), so that each can
# be pulled by digest. Entries of the index whose platform is unknown/unknown, or that carry the
# annotation vnd.docker.reference.type (BuildKit's attestation manifests), are no images and are
# left out, by the filter scripts/enumerate-catalogue.sh uses, so the two read an index alike.
set -euo pipefail

# The pairs are read on their own descriptor, and the loop's standard input is empty: a tool in the
# loop that reads its stdin would otherwise take the pairs still to come, and those images would go
# unread.
while IFS=$'\t' read -r -u 3 repo tag; do
  crane manifest "$repo:$tag" | jq -r --arg repo "$repo" --arg tag "$tag" '
    .manifests[]
    | select(((.platform.os // "unknown") + "/" + (.platform.architecture // "unknown")) != "unknown/unknown")
    | select((.annotations["vnd.docker.reference.type"] // "") == "")
    | [$repo, $tag, (.platform.os + "/" + .platform.architecture), .digest]
    | @tsv'
done 3<&0 </dev/null | LC_ALL=C sort
