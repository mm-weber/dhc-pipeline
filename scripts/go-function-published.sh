#!/usr/bin/env bash
# go-function-published.sh <repository> <tags> <platform> <digest>
#
# The read of one platform manifest of a published image (Req 6.73; FR-2 to FR-4): what the pull
# request's build gets in .github/workflows/build.yml, step "govulncheck reachability (Req 6.13)",
# given to a manifest that is already in the registry. <tags> is the tag, or the comma-joined tags,
# that serve the manifest, and <platform> is os/architecture, as scripts/image-manifests.sh prints
# them; both are labels only. <digest> is the manifest's own sha256 digest and alone decides what
# is read: the image is pulled as <repository>@<digest>, never by a tag and never with a platform
# flag. Its filesystem is exported (docker create, docker export into tar, docker rm) into a work
# directory of the script's own, made with mktemp and removed when the script ends; the exported
# filesystem is removed as soon as the scan is done. scripts/go-function-scan.sh reads its Go
# binaries against govulncheck's own database, and scripts/go-function-report.sh writes the report
# from what the scan wrote. On standard output, in this order:
#   ::notice::<repository>@<digest>: <binary>: ...   one line per Go binary, its answers counted,
#                                                    as the build's step prints it
#   ### Go functions: <repository>:<tags> (<platform>, <digest>)
#                                                    the heading, an empty line, then the report
#                                                    as scripts/go-function-report.sh wrote it
# What docker and the scan print goes to standard error, so that it never lands in the section.
# Exit 0 when the manifest was read; 2 for usage. A command that fails ends the read where it
# stands, with its exit code.
set -euo pipefail

if [ "$#" -ne 4 ]; then
  echo "usage: go-function-published.sh <repository> <tags> <platform> <digest>" >&2
  exit 2
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
repository=$1
tags=$2
platform=$3
digest=$4
# The manifest is named by its digest wherever the build's step names its ref.
ref="$repository@$digest"

# The export, what the scan writes and the report live here, and go when the script ends.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# docker's own output goes to standard error: standard output is the notices and the section.
docker pull "$ref" >&2

# Export the image filesystem rather than guessing paths: which Go binaries an upstream tarball
# ships is exactly what we do not know in advance.
mkdir -p "$work/rootfs"
cid=$(docker create "$ref")
docker export "$cid" | tar -x --no-same-owner --no-same-permissions \
  --exclude 'dev/*' --exclude 'proc/*' --exclude 'sys/*' -C "$work/rootfs"
# Removing the temporary container is cleanup, not evidence: a failed rm (for example a daemon
# hiccup after the export already finished) is a warning and never ends the read, nor turns a
# complete export into a failed one.
docker rm -f "$cid" >/dev/null || echo "::warning::the temporary container ${cid} of ${ref} could not be removed; the export itself is not affected" >&2
# The unpack keeps the image's modes, so a file the image ships as mode 000 (for example
# /etc/shadow on a CIS-hardened image) or a mode-000 directory is unreadable to this user:
# go-candidates would name it as unreadable and the rm -rf below could not delete inside such a
# directory. The files are ours (--no-same-owner), so give the owner read and write on everything
# and search on directories (write too: rm needs it on a mode-000 or 555 directory to delete what
# is inside). A chmod that still fails is left to go-candidates, which names what it cannot read.
chmod -R u+rwX "$work/rootfs" || echo "::warning::some files of ${ref} could not be made readable; go-candidates below names them" >&2

# Every Go binary of the manifest (scripts/go-function-scan.sh), asked against govulncheck's own
# database. The scan's last lines, its counts, go to standard error with the rest of the log.
"$HERE/go-function-scan.sh" "$work/rootfs" "$work/gv" default >&2
# Drop the export as soon as the scan is done: a repackaged image is about 1.1 GB, and the report
# reads only what the scan wrote.
rm -rf "$work/rootfs"

# binaries.tsv gives each Go binary's label and directory, which is what the report is called with.
args=()
while IFS=$'\t' read -r label dir; do
  [ -n "$label" ] || continue
  args+=("${label}=$work/gv/${dir}")
done <"$work/gv/binaries.tsv"
# The report is kept outside the scan's directory, where a binary's directory could take its name.
"$HERE/go-function-report.sh" "${args[@]}" >"$work/report.md"

# One notice per Go binary with its answers counted, so the evidence can be read through the API as
# annotations as well as in the section. The hand-written entries' rows are named.
awk -v ref="${ref}" '
  function flush() { if (label != "") printf "::notice::%s: %s: %d listed functions present, %d package present without a listed function, %d no listed package present, %d not measured%s\n", ref, label, p, k, a, n, own; }
  /^#### / { flush(); label = $0; sub(/^#### `/, "", label); sub(/`$/, "", label); p = k = a = n = 0; own = ""; next }
  /^\| listed functions present \|/ { p++ }
  /^\| package present, no listed function \|/ { k++ }
  /^\| no listed package present \|/ { a++ }
  /^\| not measured/ || /^not measured: / { n++ }
  /^\| [^|]*\| x_/ { split($0, c, "|"); gsub(/^ +| +$/, "", c[2]); gsub(/^ +| +$/, "", c[3]); own = own "; " c[3] ": " c[2] }
  END { flush() }' "$work/report.md"

echo "### Go functions: ${repository}:${tags} (${platform}, ${digest})"
echo
cat "$work/report.md"
