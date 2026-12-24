#!/usr/bin/env bash
# Tests for scripts/image-manifests.sh, which resolves the published images a pull request's added
# statements name to their platform manifests in the registry (Req 6.73; FR-2 to FR-4, task 27.3).
# Contract: image-manifests.sh [<summary-file>] reads on standard input lines
# <repository><TAB><tag>, what scripts/statement-images.sh prints: the published images a pull
# request's added statements name. Every pair is read, a last line that does not end in a newline
# too. It asks the registry for each with
#   crane manifest <repository>:<tag>
# and prints on standard output, for a tag that serves an image index, one row per platform
# manifest, tab-separated:
#   <repository>  <tags>  <platform>  <digest>
# the platform as os/architecture and the digest that manifest's own (sha256:...), so that each can
# be pulled by digest. Entries of the index whose platform is unknown/unknown, or that carry the
# annotation vnd.docker.reference.type (BuildKit's attestation manifests), are no images and are
# left out, as scripts/enumerate-catalogue.sh leaves them out. Several tags of a repository that
# serve the same manifest give one row, the tags joined by commas in the order the pairs arrived.
# A tag no image is published under is not measured and fails nothing. The registry says so by
# answering crane's read with MANIFEST_UNKNOWN, the repository is there and the tag is not, or with
# DENIED, no repository of that name can be read without credentials, which is what a definition
# never published gives. For each such pair the script prints no row and one line on standard error,
#   ::notice::<repository>:<tag>: not measured, no image is published under this tag (the registry answered <CODE>) (Req 6.73)
# and, given <summary-file>, appends one line to that file,
#   - `<repository>:<tag>`: not measured, no image is published under this tag (the registry answered <CODE>)
# then reads the pairs that follow. Any other failed read gave no answer about the image and fails
# by name: the script prints one line on standard error,
#   ::error::<repository>:<tag>: its manifest could not be read (<crane's standard error, on one line>), so nothing says which images to read (Req 6.73)
# and crane's text nowhere else, reads the pairs that follow, and exits 1 at the end. A tag that
# serves something other than an image index, a single image manifest or bytes that are no JSON,
# names no platform, so nothing says which runner reads it. It fails by name in the same way, with
# no row, none of jq's own text and the line
#   ::error::<repository>:<tag>: what this tag serves is not an image index, so its platform manifests cannot be read (Req 6.73)
# A platform manifest for a platform other than linux/amd64 and linux/arm64 fails by name too: the
# read runs each manifest on a runner of its own processor and has a runner for these two, the
# platforms catalogue-policy.yaml admits. Such an entry of an index gets no row and the line
#   ::error::<repository>:<tag>: its manifest <digest> is for <platform>, and the read has a runner for linux/amd64 and linux/arm64 only (Req 6.73)
# The linux/amd64 and linux/arm64 manifests of that index and the pairs that follow give their
# rows, and the exit is 1 at the end. A tag whose index names no image, its list empty or holding
# attestation manifests alone, would give no row, and the image a statement names would go unread
# while the run stays green. It fails by name in the same way, with the line
#   ::error::<repository>:<tag>: its index names no image, so there is nothing to read (Req 6.73)
# Messages go to standard error.
#
# crane is a stand-in here: a small script in the case's sandbox, first on PATH, that appends its
# name and arguments to one log and, for the reference it is asked for, prints what the case has
# the registry serve or fails with the answer the case gives it. So a case reads what the registry
# was asked and what was printed, without a registry or a network.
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
  mkdir -p "$FIX/served" "$FIX/refused" "$SB/bin"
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
# crane manifest <reference>: the bytes the registry serves for that reference, as serve set them,
# or the failed read refuse set for it, its text on standard error and exit 1.
if [ "$#" -eq 2 ] && [ "$1" = manifest ]; then
  key=$(tr '/:' '__' <<<"$2")
  if [ -f "$FIX/refused/$key" ]; then cat "$FIX/refused/$key" >&2; exit 1; fi
  if [ -f "$FIX/served/$key" ]; then cat "$FIX/served/$key"; exit 0; fi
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

# refuse: the registry does not serve the reference $1. crane exits 1 for it with the text read
# from stdin on standard error, which is how crane 0.22.1 ends a read that failed.
refuse() { # reference
  cat > "$FIX/refused/$(tr '/:' '__' <<<"$1")"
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

# 3: a tag no image is published under is not measured, named, and fails nothing (FR-4, Req 6.73).
# The registry says so in two ways, both measured at ghcr.io on 2026-12-24 with crane 0.22.1, each
# with exit 1 and its text on standard error: MANIFEST_UNKNOWN where the repository is there and
# the tag is not, and DENIED where no repository of that name can be read without credentials,
# which is what a definition never published gives. Three pairs: the first answered
# MANIFEST_UNKNOWN, the second a tag that serves the fixture index, the third answered DENIED. The
# summary file the script is given already holds one line. Each tag not measured is one ::notice::
# line on standard error, one line appended to the summary and no row, in the order the pairs
# arrived; crane's own text is not passed on. The pair between them gives its two rows, the line
# the summary held stays, and the exit is 0.
name="a tag answered MANIFEST_UNKNOWN, a published tag, a tag answered DENIED, a summary file given: one ::notice:: line and one summary line per tag not measured, the two rows of the published tag, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
absent="$repo:13.1.12-alpine3.23"
never=ghcr.io/acme/dhc/newimage:1.0-alpine3.23
refuse "$absent" <<'TXT'
Error: fetching manifest ghcr.io/acme/dhc/grafana:13.1.12-alpine3.23: GET https://ghcr.io/v2/acme/dhc/grafana/manifests/13.1.12-alpine3.23: MANIFEST_UNKNOWN: manifest unknown
TXT
serve "$repo:13.1.11-alpine3.23"
refuse "$never" <<'TXT'
2026/12/24 05:50:34 No matching credentials were found for "ghcr.io"
Error: fetching manifest ghcr.io/acme/dhc/newimage:1.0-alpine3.23: GET https://ghcr.io/token?scope=repository%3Aacme%2Fdhc%2Fnewimage%3Apull&service=ghcr.io: DENIED: requested access to the resource is denied
TXT
printf '%s\t%s\n' "$repo" 13.1.12-alpine3.23 "$repo" 13.1.11-alpine3.23 ghcr.io/acme/dhc/newimage 1.0-alpine3.23 > "$SB/pairs"
held="### The published images this pull request's statements name"
printf '%s\n' "$held" > "$SB/summary"
run "$SB/summary" < "$SB/pairs"
want=$(printf '%s\t%s\t%s\t%s\n' \
  "$repo" 13.1.11-alpine3.23 linux/amd64 "$AMD64" \
  "$repo" 13.1.11-alpine3.23 linux/arm64 "$ARM64" | LC_ALL=C sort)
got=$(LC_ALL=C sort <<<"$OUT")
want_err=$(printf '::notice::%s: not measured, no image is published under this tag (the registry answered %s) (Req 6.73)\n' \
  "$absent" MANIFEST_UNKNOWN "$never" DENIED)
{ printf '%s\n' "$held"
  printf -- '- `%s`: not measured, no image is published under this tag (the registry answered %s)\n' \
    "$absent" MANIFEST_UNKNOWN "$never" DENIED
} > "$SB/summary.want"
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0: a tag no image is published under fails nothing" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the two rows of the published tag" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$ERR" != "$want_err" ]; then fail "$name" "stderr is not exactly the two ::notice:: lines, one per tag not measured" "--- wanted:" "$want_err" "--- stderr:" "$ERR"
elif ! cmp -s "$SB/summary.want" "$SB/summary"; then fail "$name" "the summary file is not the line it held, then one line per tag not measured" "--- wanted:" "$(cat "$SB/summary.want")" "--- it holds:" "$(cat "$SB/summary")"
else pass "$name"; fi

# 4: any other failed read of a tag fails by name, after every pair was read (FR-4, Req 6.73).
# Where crane's read fails and its text holds neither MANIFEST_UNKNOWN nor DENIED, the registry
# gave no answer about the image, so nothing says which images to read: the run is red, and a run
# that stopped there would leave the pairs that follow unread and unnamed. Three pairs: the first
# fails as a registry that cannot be reached does, the second serves the fixture index, the third
# fails with the registry's answer TOOMANYREQUESTS. Each failed read is one ::error:: line on
# standard error that names the tag and holds crane's text, in the order the pairs arrived, and
# crane's text is printed nowhere else. The pair between them gives its two rows, and the exit is 1.
name="a registry that cannot be reached, a published tag, a tag answered TOOMANYREQUESTS: one ::error:: line per failed read naming the tag with crane's text, the two rows of the published tag, exit 1"
fresh
repo=ghcr.io/acme/dhc/grafana
down="$repo:13-alpine3.23"
throttled=ghcr.io/acme/dhc/valkey:9.0-alpine3.23
down_said='Error: fetching manifest ghcr.io/acme/dhc/grafana:13-alpine3.23: Get "https://ghcr.io/v2/": dial tcp: lookup ghcr.io: no such host'
throttled_said='Error: fetching manifest ghcr.io/acme/dhc/valkey:9.0-alpine3.23: GET https://ghcr.io/v2/acme/dhc/valkey/manifests/9.0-alpine3.23: TOOMANYREQUESTS: retry-after: 393.951µs, allowed: 44000/minute'
refuse "$down" <<<"$down_said"
serve "$repo:13.1.11-alpine3.23"
refuse "$throttled" <<<"$throttled_said"
printf '%s\t%s\n' "$repo" 13-alpine3.23 "$repo" 13.1.11-alpine3.23 ghcr.io/acme/dhc/valkey 9.0-alpine3.23 > "$SB/pairs"
run < "$SB/pairs"
want=$(printf '%s\t%s\t%s\t%s\n' \
  "$repo" 13.1.11-alpine3.23 linux/amd64 "$AMD64" \
  "$repo" 13.1.11-alpine3.23 linux/arm64 "$ARM64" | LC_ALL=C sort)
got=$(LC_ALL=C sort <<<"$OUT")
want_err=$(printf '::error::%s: its manifest could not be read (%s), so nothing says which images to read (Req 6.73)\n' \
  "$down" "$down_said" "$throttled" "$throttled_said")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1: a read that failed without the registry's answer is red" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$ERR" != "$want_err" ]; then fail "$name" "stderr is not exactly the two ::error:: lines, one per failed read, in the order of the pairs" "--- wanted:" "$want_err" "--- stderr:" "$ERR" "--- stdout:" "$OUT" "--- calls:" "$(cat "$CALLS")"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the two rows of the published tag" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 5: a tag that serves something other than an image index fails by name (FR-4, Req 6.73). Every
# catalogue image is published for two platforms, so its tag serves an index. A tag that serves a
# single image manifest, or bytes that are no JSON, names no platform, so the script cannot say
# which runner reads it. Three pairs: the first serves a single image manifest in the shape of a
# real one (a config and two layers, no list of manifests), the second the fixture index, the
# third an HTML error page. Each of the two is one ::error:: line on standard error that names the
# tag, in the order the pairs arrived, with none of jq's own text, and no row. The pair between
# them gives its two rows, and the exit is 1.
name="a tag that serves a single image manifest, a published tag, a tag that serves an HTML page: one ::error:: line per tag that serves no index, none of jq's text, the two rows of the published tag, exit 1"
fresh
repo=ghcr.io/acme/dhc/grafana
single=ghcr.io/acme/dhc/valkey:8.1-alpine3.22
page=ghcr.io/acme/dhc/cert-manager-webhook:1.19-alpine3.23
cat > "$FIX/single.json" <<'JSON'
{
  "schemaVersion": 2,
  "mediaType": "application/vnd.oci.image.manifest.v1+json",
  "config": {
    "mediaType": "application/vnd.oci.image.config.v1+json",
    "digest": "sha256:2828282828282828282828282828282828282828282828282828282828282828",
    "size": 2314
  },
  "layers": [
    {
      "mediaType": "application/vnd.oci.image.layer.v1.tar+gzip",
      "digest": "sha256:3939393939393939393939393939393939393939393939393939393939393939",
      "size": 3641715
    },
    {
      "mediaType": "application/vnd.oci.image.layer.v1.tar+gzip",
      "digest": "sha256:4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a",
      "size": 10485760
    }
  ]
}
JSON
cat > "$FIX/page.html" <<'HTML'
<html>
<head><title>502 Bad Gateway</title></head>
<body>
<center><h1>502 Bad Gateway</h1></center>
<hr><center>nginx</center>
</body>
</html>
HTML
serve "$single" "$FIX/single.json"
serve "$repo:13.1.11-alpine3.23"
serve "$page" "$FIX/page.html"
printf '%s\t%s\n' ghcr.io/acme/dhc/valkey 8.1-alpine3.22 "$repo" 13.1.11-alpine3.23 ghcr.io/acme/dhc/cert-manager-webhook 1.19-alpine3.23 > "$SB/pairs"
run < "$SB/pairs"
want=$(printf '%s\t%s\t%s\t%s\n' \
  "$repo" 13.1.11-alpine3.23 linux/amd64 "$AMD64" \
  "$repo" 13.1.11-alpine3.23 linux/arm64 "$ARM64" | LC_ALL=C sort)
got=$(LC_ALL=C sort <<<"$OUT")
want_err=$(printf '::error::%s: what this tag serves is not an image index, so its platform manifests cannot be read (Req 6.73)\n' \
  "$single" "$page")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1: a tag that serves no index is red, by name, after every pair was read" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$ERR" != "$want_err" ]; then fail "$name" "stderr is not exactly the two ::error:: lines, one per tag that serves no index, in the order of the pairs" "--- wanted:" "$want_err" "--- stderr:" "$ERR" "--- stdout:" "$OUT" "--- calls:" "$(cat "$CALLS")"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the two rows of the published tag" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 6: a platform manifest for a third platform fails by name (FR-3, FR-4, Req 6.73). The read runs
# each manifest on a runner of its own processor, and the workflow has a runner for linux/amd64
# and linux/arm64, the two platforms catalogue-policy.yaml admits; a third is refused by name, not
# passed over (the track's spec, out of scope). Two pairs: the first tag serves an index of three
# image manifests, linux/amd64, linux/riscv64 and linux/arm64 in that order, and their attestation
# manifests; the second serves the fixture index. The linux/riscv64 manifest is one ::error:: line
# on standard error that names the tag, that manifest's digest and its platform, and no row. The
# other two manifests of that index and the pair that follows give their rows, four in all, and
# the exit is 1.
name="a tag whose index holds a linux/riscv64 manifest beside linux/amd64 and linux/arm64, then a published tag: one ::error:: line naming the tag, that manifest's digest and linux/riscv64, no row for it, the four rows of the two platforms, exit 1"
fresh
repo=ghcr.io/acme/dhc/grafana
three=ghcr.io/acme/dhc/valkey
three_amd64=sha256:5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b5b
three_riscv64=sha256:7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d7d
three_arm64=sha256:6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c6c
cat > "$FIX/three-index.json" <<JSON
{
  "schemaVersion": 2,
  "mediaType": "application/vnd.oci.image.index.v1+json",
  "manifests": [
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "$three_amd64",
      "size": 1612,
      "platform": {
        "architecture": "amd64",
        "os": "linux"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "$three_riscv64",
      "size": 1612,
      "platform": {
        "architecture": "riscv64",
        "os": "linux"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "$three_arm64",
      "size": 1612,
      "platform": {
        "architecture": "arm64",
        "os": "linux"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "sha256:8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e8e",
      "size": 566,
      "annotations": {
        "vnd.docker.reference.digest": "$three_amd64",
        "vnd.docker.reference.type": "attestation-manifest"
      },
      "platform": {
        "architecture": "unknown",
        "os": "unknown"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "sha256:9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f",
      "size": 566,
      "annotations": {
        "vnd.docker.reference.digest": "$three_riscv64",
        "vnd.docker.reference.type": "attestation-manifest"
      },
      "platform": {
        "architecture": "unknown",
        "os": "unknown"
      }
    },
    {
      "mediaType": "application/vnd.oci.image.manifest.v1+json",
      "digest": "sha256:0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a0a",
      "size": 566,
      "annotations": {
        "vnd.docker.reference.digest": "$three_arm64",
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
serve "$three:9.0-alpine3.23" "$FIX/three-index.json"
serve "$repo:13.1.11-alpine3.23"
printf '%s\t%s\n' "$three" 9.0-alpine3.23 "$repo" 13.1.11-alpine3.23 > "$SB/pairs"
run < "$SB/pairs"
want=$(printf '%s\t%s\t%s\t%s\n' \
  "$three" 9.0-alpine3.23 linux/amd64 "$three_amd64" \
  "$three" 9.0-alpine3.23 linux/arm64 "$three_arm64" \
  "$repo" 13.1.11-alpine3.23 linux/amd64 "$AMD64" \
  "$repo" 13.1.11-alpine3.23 linux/arm64 "$ARM64" | LC_ALL=C sort)
got=$(LC_ALL=C sort <<<"$OUT")
want_err="::error::$three:9.0-alpine3.23: its manifest $three_riscv64 is for linux/riscv64, and the read has a runner for linux/amd64 and linux/arm64 only (Req 6.73)"
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1: a manifest for a platform the read has no runner for is red, by name" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$ERR" != "$want_err" ]; then fail "$name" "stderr is not exactly the one ::error:: line that names the linux/riscv64 manifest" "--- wanted:" "$want_err" "--- stderr:" "$ERR" "--- stdout:" "$OUT"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the four rows, linux/amd64 and linux/arm64 of each tag" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 7: a tag whose index names no image fails by name (FR-4, Req 6.73). An index whose list of
# manifests is empty, or holds attestation manifests alone, gives no row, and without a word the
# image the statement names would go unread while the run stays green. Three pairs: the first
# serves an index whose list is empty, the second the fixture index, the third the fixture index
# without its two image manifests, so its two attestation manifests and nothing else. Each of the
# two is one ::error:: line on standard error that names the tag, in the order the pairs arrived,
# and no row. The pair between them gives its two rows, and the exit is 1.
name="a tag whose index has an empty list, a published tag, a tag whose index holds two attestation manifests alone: one ::error:: line per tag whose index names no image, the two rows of the published tag, exit 1"
fresh
repo=ghcr.io/acme/dhc/grafana
empty=ghcr.io/acme/dhc/valkey:9.0-alpine3.23
attested=ghcr.io/acme/dhc/cert-manager-webhook:1.19-alpine3.23
cat > "$FIX/empty-index.json" <<'JSON'
{
  "schemaVersion": 2,
  "mediaType": "application/vnd.oci.image.index.v1+json",
  "manifests": []
}
JSON
# The fixture index lists its two image manifests first, then their attestation manifests.
jq 'del(.manifests[0, 1])' "$FIX/index.json" > "$FIX/attestations-index.json"
serve "$empty" "$FIX/empty-index.json"
serve "$repo:13.1.11-alpine3.23"
serve "$attested" "$FIX/attestations-index.json"
printf '%s\t%s\n' ghcr.io/acme/dhc/valkey 9.0-alpine3.23 "$repo" 13.1.11-alpine3.23 ghcr.io/acme/dhc/cert-manager-webhook 1.19-alpine3.23 > "$SB/pairs"
run < "$SB/pairs"
want=$(printf '%s\t%s\t%s\t%s\n' \
  "$repo" 13.1.11-alpine3.23 linux/amd64 "$AMD64" \
  "$repo" 13.1.11-alpine3.23 linux/arm64 "$ARM64" | LC_ALL=C sort)
got=$(LC_ALL=C sort <<<"$OUT")
want_err=$(printf '::error::%s: its index names no image, so there is nothing to read (Req 6.73)\n' "$empty" "$attested")
held=$(jq -r '[.manifests[].annotations["vnd.docker.reference.type"]] | join(" ")' "$FIX/attestations-index.json" 2>&1)
if [ "$held" != "attestation-manifest attestation-manifest" ]; then fail "$name" "the case's own fixture is not an index of two attestation manifests alone" "$held"
elif [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1: a tag whose index names no image is red, by name" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$ERR" != "$want_err" ]; then fail "$name" "stderr is not exactly the two ::error:: lines, one per tag whose index names no image, in the order of the pairs" "--- wanted:" "$want_err" "--- stderr:" "$ERR" "--- stdout:" "$OUT" "--- calls:" "$(cat "$CALLS")"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the two rows of the published tag" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 8: every pair on standard input is read, whether or not the last line ends in a newline (FR-2,
# Req 6.73). read answers false for a last line without one, so a loop that goes by that answer
# alone passes the pair over without a word, and its image would go unread on a green run. Two
# pairs of two repositories, each tag serving an index with digests of its own, written so that
# the second line has no newline at its end. crane is asked for both references, stdout is exactly
# the four rows, and the exit is 0.
name="two pairs of two repositories, the second line without a newline at its end: crane asked for both references, the four rows, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
other=ghcr.io/acme/dhc/valkey
other_amd64=sha256:e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4e4
other_arm64=sha256:f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5f5
sed -e "s/$AMD64/$other_amd64/" -e "s/$ARM64/$other_arm64/" \
  -e "s/$AMD64_ATTESTATION/sha256:0606060606060606060606060606060606060606060606060606060606060606/" \
  -e "s/$ARM64_ATTESTATION/sha256:1717171717171717171717171717171717171717171717171717171717171717/" \
  "$FIX/index.json" > "$FIX/other-index.json"
serve "$repo:13.1.11-alpine3.23"
serve "$other:9.0-alpine3.23" "$FIX/other-index.json"
printf '%s\t%s\n%s\t%s' "$repo" 13.1.11-alpine3.23 "$other" 9.0-alpine3.23 > "$SB/pairs"
run < "$SB/pairs"
want=$(printf '%s\t%s\t%s\t%s\n' \
  "$repo" 13.1.11-alpine3.23 linux/amd64 "$AMD64" \
  "$repo" 13.1.11-alpine3.23 linux/arm64 "$ARM64" \
  "$other" 9.0-alpine3.23 linux/amd64 "$other_amd64" \
  "$other" 9.0-alpine3.23 linux/arm64 "$other_arm64" | LC_ALL=C sort)
got=$(LC_ALL=C sort <<<"$OUT")
missing=()
for ref in "$repo:13.1.11-alpine3.23" "$other:9.0-alpine3.23"; do
  called "crane manifest $ref" || missing+=("no call: crane manifest $ref")
done
if [ "$(wc -l < "$SB/pairs")" -ne 1 ] || [ -z "$(tail -c 1 "$SB/pairs")" ]; then fail "$name" "the case's own pairs are not two lines, the second without a newline at its end" "$(od -c "$SB/pairs" | tail -n 3)"
elif [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $MANIFESTS is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "${#missing[@]}" -gt 0 ]; then fail "$name" "${missing[@]}" "--- calls:" "$(cat "$CALLS")" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$got" != "$want" ]; then fail "$name" "stdout is not exactly the four rows, two for each pair" "--- wanted:" "$want" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $TOTAL image-manifests tests failed"; exit 1; fi
echo "all $TOTAL image-manifests tests passed"
