#!/usr/bin/env bash
# Tests for scripts/image-manifests.sh, which resolves the published images a pull request's added
# statements name to their platform manifests in the registry (Req 6.73; FR-2 to FR-4, task 27.3).
# Contract: image-manifests.sh [<summary-file>] reads on standard input lines
# <repository><TAB><tag>, what scripts/statement-images.sh prints: the published images a pull
# request's added statements name. It asks the registry for each with
#   crane manifest <repository>:<tag>
# and prints on standard output, for a tag that serves an image index, one row per platform
# manifest, tab-separated:
#   <repository>  <tags>  <platform>  <digest>
# the platform as os/architecture and the digest that manifest's own (sha256:...), so that each can
# be pulled by digest. Entries of the index whose platform is unknown/unknown, or that carry the
# annotation vnd.docker.reference.type (BuildKit's attestation manifests), are no images and are
# left out, as scripts/enumerate-catalogue.sh leaves them out. Several tags of a repository that
# serve the same manifest give one row, the tags joined by commas in the order the pairs arrived.
# A tag the registry does not hold is a notice and not a failure. Any other failed read, a tag that
# serves no index, and a platform other than linux/amd64 and linux/arm64 fail by name. Messages go
# to standard error.
#
# crane is a stand-in here: a small script in the case's sandbox, first on PATH, that appends its
# name and arguments to one log and prints what the case has the registry serve for the reference
# it is asked for. So a case reads what the registry was asked and what was printed, without a
# registry or a network.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
MANIFESTS="$HERE/image-manifests.sh"
FAILURES=0
TOTAL=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { TOTAL=$((TOTAL+1)); echo "ok   $1"; }
fail() { TOTAL=$((TOTAL+1)); echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

# The digests of the fixture index: its two platform manifests, and the attestation manifest
# BuildKit pushes beside each.
AMD64=sha256:a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0
ARM64=sha256:b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1
AMD64_ATTESTATION=sha256:c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2c2
ARM64_ATTESTATION=sha256:d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3d3

# fresh: a sandbox with the fixture index, a registry that serves nothing yet, and the crane
# stand-in. CALLS is the log of its calls: one line per call, the tool's name, then its arguments,
# each after one space.
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  FIX="$SB/fixtures"
  mkdir -p "$FIX/served" "$SB/bin"
  CALLS="$SB/calls"; : > "$CALLS"
  # What the registry serves for a tag BuildKit built for two platforms, in the shape of a real
  # one: an OCI image index with a linux/amd64 and a linux/arm64 manifest, then one attestation
  # manifest for each, its platform unknown/unknown, annotated with the manifest it speaks of.
  cat > "$FIX/index.json" <<JSON
{
  "schemaVersion": 2,
  "mediaType": "application/vnd.oci.image.index.v1+json",
  "manifests": [
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "$AMD64",
      "size": 1612,
      "platform": {
        "architecture": "amd64",
        "os": "linux"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "$ARM64",
      "size": 1612,
      "platform": {
        "architecture": "arm64",
        "os": "linux"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "$AMD64_ATTESTATION",
      "size": 566,
      "annotations": {
        "vnd.docker.reference.digest": "$AMD64",
        "vnd.docker.reference.type": "attestation-manifest"
      },
      "platform": {
        "architecture": "unknown",
        "os": "unknown"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "$ARM64_ATTESTATION",
      "size": 566,
      "annotations": {
        "vnd.docker.reference.digest": "$ARM64",
        "vnd.docker.reference.type": "attestation-manifest"
      },
      "platform": {
        "architecture": "unknown",
        "os": "unknown"
      }
    }
  ]
}
JSON
  standin crane <<'SH'
# crane manifest <reference>: the bytes the registry serves for that reference, as serve set them.
if [ "$#" -eq 2 ] && [ "$1" = manifest ]; then
  served="$FIX/served/$(tr '/:' '__' <<<"$2")"
  if [ -f "$served" ]; then cat "$served"; exit 0; fi
fi
echo "crane stand-in: nothing is served for: $*" >&2
exit 2
SH
}

# standin: a stand-in named $1 in the sandbox's bin, its behaviour read from stdin. It logs first,
# so a call is in CALLS whatever the stand-in then does.
standin() { # name
  { printf '#!/usr/bin/env bash\n'
    printf 'CALLS=%q FIX=%q\n' "$CALLS" "$FIX"
    printf '{ printf %%s %q; printf " %%s" "$@"; printf "\\n"; } >> "$CALLS"\n' "$1"
    cat
  } > "$SB/bin/$1"
  chmod +x "$SB/bin/$1"
}

# serve: the registry serves the file $2 for the reference $1, the fixture index when no file is
# given. The crane stand-in finds it by the reference with every "/" and ":" turned into "_".
serve() { # reference [file]
  cp -- "${2:-$FIX/index.json}" "$FIX/served/$(tr '/:' '__' <<<"$1")"
}

# run: the script on the arguments given, the pairs on the caller's stdin, the stand-in first on
# PATH; stdout in OUT, stderr in ERR, the exit code in RC.
run() { # [summary-file]
  OUT=$(PATH="$SB/bin:$PATH" "$MANIFESTS" "$@" 2>"$SB/.stderr"); RC=$?
  ERR=$(cat "$SB/.stderr")
}

# called: true when CALLS holds exactly the line given.
called() { grep -qFx -- "$1" "$CALLS"; }

# 1: a tag that serves an image index gives one row per platform manifest (FR-2). One pair on
# stdin, whose tag serves the fixture index: a linux/amd64 and a linux/arm64 manifest, and
# BuildKit's two attestation manifests. crane is asked for the manifest of <repository>:<tag>, and
# stdout is exactly two rows, one per platform, each with that manifest's own digest. The
# attestation manifests are no images, so neither gets a row. The order of the rows is the
# script's to choose, so they are compared sorted.
name="one pair whose tag serves an index of linux/amd64, linux/arm64 and two attestation manifests: crane manifest <repository>:<tag>, two rows, one per platform with that manifest's digest, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
tag=13.1.7-alpine3.23
serve "$repo:$tag"
printf '%s\t%s\n' "$repo" "$tag" > "$SB/pairs"
run < "$SB/pairs"
want=$(printf '%s\t%s\tlinux/amd64\t%s\n%s\t%s\tlinux/arm64\t%s\n' "$repo" "$tag" "$AMD64" "$repo" "$tag" "$ARM64")
got=$(LC_ALL=C sort <<<"$OUT")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! called "crane manifest $repo:$tag"; then fail "$name" "no call: crane manifest $repo:$tag" "--- calls:" "$(cat "$CALLS")"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the two rows, one per platform manifest" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 2: several tags of a repository that serve the same manifest give one row for it (FR-2). The
# catalogue's floating tags are the reason: 13-alpine3.23, 13.1-alpine3.23 and 13.1.11-alpine3.23
# serve one index, and each platform manifest is to be read once, not once per tag. Three pairs of
# one repository whose tags serve the fixture index, in an order that is not the sorted one, and
# between them a pair of another repository whose tag serves an index with other digests. stdout
# is exactly four rows: for the first repository one row per platform, its three tags joined by
# commas in the order the pairs arrived; for the second one row per platform with its one tag.
# Two tags of a repository are joined only in a row whose platform and digest are the same.
name="three tags of one repository that serve the same index, not in sorted order, and a tag of another repository with other digests: four rows, one per platform and repository, the three tags joined by commas in the order they arrived, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
other=ghcr.io/acme/dhc/valkey
other_amd64=sha256:e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4
other_arm64=sha256:f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5
sed -e "s/$AMD64/$other_amd64/" -e "s/$ARM64/$other_arm64/" \
  -e "s/$AMD64_ATTESTATION/sha256:0606060606060606060606060606060606060606060606060606060606060606/" \
  -e "s/$ARM64_ATTESTATION/sha256:1717171717171717171717171717171717171717171717171717171717171717/" \
  "$FIX/index.json" > "$FIX/other-index.json"
for tag in 13.1.11-alpine3.23 13-alpine3.23 13.1-alpine3.23; do serve "$repo:$tag"; done
serve "$other:9.0-alpine3.23" "$FIX/other-index.json"
printf '%s\t%s\n' "$repo" 13.1.11-alpine3.23 "$other" 9.0-alpine3.23 "$repo" 13-alpine3.23 "$repo" 13.1-alpine3.23 > "$SB/pairs"
run < "$SB/pairs"
tags=13.1.11-alpine3.23,13-alpine3.23,13.1-alpine3.23
want=$(printf '%s\t%s\t%s\t%s\n' \
  "$repo" "$tags" linux/amd64 "$AMD64" \
  "$repo" "$tags" linux/arm64 "$ARM64" \
  "$other" 9.0-alpine3.23 linux/amd64 "$other_amd64" \
  "$other" 9.0-alpine3.23 linux/arm64 "$other_arm64" | LC_ALL=C sort)
got=$(LC_ALL=C sort <<<"$OUT")
missing=()
for ref in "$repo:13.1.11-alpine3.23" "$other:9.0-alpine3.23" "$repo:13-alpine3.23" "$repo:13.1-alpine3.23"; do
  called "crane manifest $ref" || missing+=("no call: crane manifest $ref")
done
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "${#missing[@]}" -gt 0 ]; then fail "$name" "${missing[@]}" "--- calls:" "$(cat "$CALLS")"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the four rows, one per platform manifest of each repository, the tags that serve it joined" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $TOTAL image-manifests tests failed"; exit 1; fi
echo "all $TOTAL image-manifests tests passed"
