#!/usr/bin/env bash
# go-function-published.sh <repository> <tags> <platform> <digest>
#
# The read of one platform manifest of a published image (Req 6.73; FR-2 to FR-4): what the pull
# request's build gets in .github/workflows/build.yml, step "govulncheck reachability (Req 6.13)",
# given to a manifest that is already in the registry. <tags> is the tag, or the comma-joined tags,
# that serve the manifest, and <platform> is os/architecture, as scripts/image-manifests.sh prints
# them; both are labels only. <digest> is the manifest's own sha256 digest and alone decides what
# is read.
# Before it pulls anything, the script prepares the tools of the read, as the build's step does at
# its start, in a work directory of its own, made with mktemp and removed when the script ends:
#   govulncheck          go install golang.org/x/vuln/cmd/govulncheck@$GOVULNCHECK_VERSION, the
#                        version the job pins, which has to be set; the bin of go env GOPATH
#                        first on PATH
#   gofunc-address, advisory-functions
#                        go build in triage/rescan of the repository this script lies in,
#                        wherever it is called from, into <work directory>/bin, first on PATH
#   <work directory>/go-advisories-db
#                        the folder ADVISORIES names (default triage/go-advisories of that
#                        repository), written as a database of its own by
#                        scripts/go-advisories-db.sh
# An install that fails is tried again, as the build's step tries it, resting between attempts as
# scripts/definition-lib.sh sets it (retry_rest): the rests DHC_RETRY_RESTS names, the seam of the
# suite, or else 10 s and 30 s, which is three attempts, the build's own. Each retry is one line
# on standard error, and an install that works on a later attempt lets the read go on as if
# nothing had happened. A govulncheck that does not install is red by name: when the last attempt
# has failed too, standard error ends, after go's own text, with the one line
#   ::error::<repository>@<digest> (<platform>): govulncheck <version> did not install after <n>
#     attempts, so nothing of this manifest was read (Req 6.73, finding F21)
# standard output stays empty, and docker is not called: nothing is pulled for a read that has no
# tool.
# The image is then pulled as <repository>@<digest>, never by a tag and never with a platform
# flag. Its filesystem is exported (docker create, docker export into tar, docker rm) into the
# work directory and removed as soon as the scan is done. scripts/go-function-scan.sh reads its Go
# binaries against govulncheck's own database and then that one, and scripts/go-function-report.sh
# writes the report from what the scan wrote. On standard output, in this order:
#   ::notice::<repository>@<digest>: <binary>: ...   one line per Go binary, its answers counted
#                                                    and every advisory named (Req 6.77), as
#                                                    scripts/go-function-notice.sh writes it
#   ### Go functions: <repository>:<tags> (<platform>, <digest>)
#                                                    the heading, an empty line, then the report
#                                                    as scripts/go-function-report.sh wrote it
# A manifest that holds no Go binary is read all the same and says so: the report, which takes at
# least one binary, is not called, no notice is printed, and below the heading and the empty line
# stands the build step's sentence
#   _no Go binaries found in this image (no ELF file that `go version -m` reads)._
# Where GITHUB_STEP_SUMMARY names a file, the section is also appended to it, for the reader of the
# run: the heading, the empty line and the report or that sentence, and below a report the legend
# of the build's step, an empty line and its three lines as they stand there, so that the two
# sections read alike. The notices are for the log and are not appended, the legend is not printed
# on standard output, and what the file held stays.
# A manifest that cannot be pulled is red by name. The pull is tried once: a red job is rerun by
# hand, and the line says what to rerun. After docker's own text, standard error ends with the one
# line
#   ::error::<repository>@<digest> (<platform>): the manifest could not be pulled, so nothing of
#     it was read (Req 6.73)
# standard output stays empty, since a section would read as a reading, and docker is not called
# again.
# A manifest whose filesystem cannot be exported is red by name too, and nothing of it is scanned
# or reported: a partial filesystem would read as measured (finding F21). When docker create,
# docker export or the tar that unpacks it fails, standard error ends, after the tool's own text,
# with the one line
#   ::error::<repository>@<digest> (<platform>): the filesystem could not be exported, so nothing
#     of it was read: a partial filesystem would read as measured (Req 6.73, finding F21)
# standard output stays empty, and a container that was created is still removed.
# A Go binary the scan could not read precisely fails the read by name: what was not read proves
# nothing (Req 6.16). The scan records such a binary with its reason and ends well, and the section
# is printed whole, the report showing the binary as not measured with that reason, which is the
# evidence. For each such binary standard error holds one line
#   ::error::<repository>@<digest> (<platform>): <the binary's path in the image> (<its Go
#     release>): not read, <the reason as the scan recorded it> (Req 6.73, 6.16)
# and the exit is 1, after the section. The processor is the manifest's platform. The Go release
# is what go version <file> prints for the binary after "<file>: ", whole: a binary built with a
# Go experiment has more than one word there (go1.21.0 X:boringcrypto). It is asked before the
# exported filesystem is removed, and is "unknown Go release" where go fails or prints nothing. A
# binary that was read gets no such line.
# A scan that did not read every Go binary is red by the manifest's name, and nothing of it is
# reported: a partial report would read as measured (finding F21). scripts/go-function-scan.sh
# exits 1 when a tool produced nothing for a binary, which its own ::error::go-function-scan: line
# names, or when the ELF files could not all be listed. After the scan's lines, standard error
# ends with the one line
#   ::error::<repository>@<digest> (<platform>): the scan did not read every Go binary (its lines
#     above name what broke), so nothing of this manifest is reported: a partial report would read
#     as measured (Req 6.73, finding F21)
# standard output stays empty, and nothing is appended to GITHUB_STEP_SUMMARY.
# A notice that cannot be written ends the read before the section: scripts/go-function-notice.sh
# prints its own ::error:: line, standard output stays empty, nothing is appended to
# GITHUB_STEP_SUMMARY, and the guard below adds the line that names the manifest (Req 6.77).
# The read never ends red without naming its manifest. Whatever else fails, the build of
# gofunc-address and advisory-functions, scripts/go-advisories-db.sh, the report, the notices, a
# full disk, is caught by one guard on the way out, which adds one more line on standard error,
# the last,
#   ::error::<repository>@<digest> (<platform>): the read ended early with exit <code> (the lines
#     above say where), so nothing more of this manifest is reported (Req 6.73, finding F21)
# <code> being the failing command's. A failure that has a line of its own gets no second one.
# What go, docker and the scripts it runs print goes to standard error, so that it never lands in
# the section. Exit 0 when the manifest was read, also when it holds no Go binary, and no
# ::error:: line then; 2 for usage, or when GOVULNCHECK_VERSION is not set, with the one line that
# says so; 1 for every other end, whatever the failing command's exit code was, named by its
# manifest in one of the ::error:: lines above.
set -euo pipefail

if [ "$#" -ne 4 ]; then
  echo "usage: go-function-published.sh <repository> <tags> <platform> <digest>" >&2
  exit 2
fi
# The version of govulncheck is the job's pin (Req 7.5): one written here would be a second pin.
if [ -z "${GOVULNCHECK_VERSION:-}" ]; then
  echo "go-function-published.sh: GOVULNCHECK_VERSION is not set; it names the version of govulncheck to install" >&2
  exit 2
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
repository=$1
tags=$2
platform=$3
digest=$4
# The manifest is named by its digest wherever the build's step names its ref.
ref="$repository@$digest"

# The guard on the way out, set before anything of the read can fail. The work directory goes,
# and a read that ends red without a line of its own gets the one that names its manifest, with
# exit 1 whatever the failing command's code was (finding F21). A failure that prints its own line
# sets named and gets no second one; a usage error ends above, before the guard is set; a read
# that ends well prints none.
work=""
named=false
on_exit() {
  local code=$?
  [ -z "$work" ] || rm -rf "$work" || true
  if [ "$code" -ne 0 ] && [ "$named" != true ]; then
    echo "::error::${ref} (${platform}): the read ended early with exit ${code} (the lines above say where), so nothing more of this manifest is reported (Req 6.73, finding F21)" >&2
    exit 1
  fi
}
trap on_exit EXIT
# The tools built here, the export, what the scan writes and the report live here, and go when
# the script ends.
work=$(mktemp -d)

# The tools of the read, before anything is pulled. What they print goes to standard error:
# standard output is the notices and the section.
go version >&2
# govulncheck at the exact version the job pins, compiled from source via the module proxy; the Go
# sumdb gives every module version go.sum-style checksum verification.
# The install is retried as the build's step retries it: three attempts, resting 10s and 30s
# between them (definition-lib.sh's retry_rest), or with the rests DHC_RETRY_RESTS names. Each
# retry is one line on standard error. Silence reads as failure: with no retry left the read is
# red by name, before anything is pulled, so that no section can say "no Go binaries" about a
# manifest nobody looked at.
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"
retry_rests=${DHC_RETRY_RESTS:-10 30}
attempt=1; total=$(DHC_RETRY_RESTS="$retry_rests" retry_total)
until go install "golang.org/x/vuln/cmd/govulncheck@${GOVULNCHECK_VERSION}" >&2; do
  if ! rest=$(DHC_RETRY_RESTS="$retry_rests" retry_rest "$attempt"); then
    echo "::error::${ref} (${platform}): govulncheck ${GOVULNCHECK_VERSION} did not install after ${attempt} attempts, so nothing of this manifest was read (Req 6.73, finding F21)" >&2
    named=true; exit 1
  fi
  attempt=$((attempt + 1))
  echo "retrying go install govulncheck@${GOVULNCHECK_VERSION} in ${rest%%|*}s (attempt ${attempt} of ${total})" >&2
  sleep "${rest%%|*}"
done
PATH="$(go env GOPATH)/bin:$PATH"; export PATH

# The measurement of FR-2 to FR-5: our own two commands, built from triage/rescan of the
# repository this script lies in, not of the caller's directory, the go command checking every
# module against the checksum database as it does for govulncheck. gofunc-address gives a stripped
# binary its one symbol back (ADR 0007, decision 1); advisory-functions checks a hand-written
# entry's names at the module version the binary carries (Req 6.69).
(cd "$(dirname "$HERE")/triage/rescan" && go build -o "$work/bin/" ./cmd/gofunc-address ./cmd/advisory-functions) >&2
PATH="$work/bin:$PATH"; export PATH
# The folder's hand-written advisories as a database of their own, the second lookup beside
# govulncheck's own database, whose address this repository never writes (the owner's option A of
# 2026-12-15, ADR 0007, third amendment; Req 7.13). An empty folder gives an empty database.
ADVISORIES=${ADVISORIES:-$(dirname "$HERE")/triage/go-advisories}
localdb="$work/go-advisories-db"
"$HERE/go-advisories-db.sh" "$ADVISORIES" "$localdb" >&2

# docker's own output goes to standard error too. One attempt: a red job is rerun by hand, and the
# line below says what to rerun. Nothing was read, so nothing is printed on standard output, where
# a section would read as a reading, and the exit is 1 whatever docker's was.
if ! docker pull "$ref" >&2; then
  echo "::error::${ref} (${platform}): the manifest could not be pulled, so nothing of it was read (Req 6.73)" >&2
  named=true; exit 1
fi

# Export the image filesystem rather than guessing paths: which Go binaries an upstream tarball
# ships is exactly what we do not know in advance.
# A failed create, export or unpack is recorded and ends the read below: a partial filesystem
# would read as measured (finding F21). Either side of the pipe counts (pipefail): an export that
# breaks off after tar has unpacked what it wrote shows in docker's exit code alone.
mkdir -p "$work/rootfs"
if ! cid=$(docker create "$ref"); then
  export_ok=false
else
  export_ok=true
  docker export "$cid" | tar -x --no-same-owner --no-same-permissions \
    --exclude 'dev/*' --exclude 'proc/*' --exclude 'sys/*' -C "$work/rootfs" || export_ok=false
  # Removing the temporary container is cleanup, not evidence: a failed rm (for example a daemon
  # hiccup after the export already finished) is a warning and never ends the read, nor turns a
  # complete export into a failed one. It is removed also when the export failed.
  docker rm -f "$cid" >/dev/null || echo "::warning::the temporary container ${cid} of ${ref} could not be removed; the export itself is not affected" >&2
fi
# The unpack keeps the image's modes, so a file the image ships as mode 000 (for example
# /etc/shadow on a CIS-hardened image) or a mode-000 directory is unreadable to this user:
# go-candidates would name it as unreadable and the rm -rf below could not delete inside such a
# directory. The files are ours (--no-same-owner), so give the owner read and write on everything
# and search on directories (write too: rm needs it on a mode-000 or 555 directory to delete what
# is inside). A chmod that still fails is left to go-candidates, which names what it cannot read.
chmod -R u+rwX "$work/rootfs" || echo "::warning::some files of ${ref} could not be made readable; go-candidates below names them" >&2
# Nothing of a filesystem that may be partial is scanned or reported, and nothing is printed on
# standard output, where a section would read as a reading. The exit is 1 whatever the tool's was.
if [ "$export_ok" != true ]; then
  echo "::error::${ref} (${platform}): the filesystem could not be exported, so nothing of it was read: a partial filesystem would read as measured (Req 6.73, finding F21)" >&2
  named=true; exit 1
fi

# Every Go binary of the manifest (scripts/go-function-scan.sh), asked against govulncheck's own
# database and then the folder's. The scan's last lines, its counts, go to standard error with the
# rest of the log. A scan that did not read every Go binary names what broke in its own lines; the
# line below says which manifest they belong to. Nothing of it is reported, on standard output or
# in the summary: a partial report would read as measured (finding F21). The exit is 1 whatever
# the scan's was.
if ! "$HERE/go-function-scan.sh" "$work/rootfs" "$work/gv" default "file://$localdb" >&2; then
  echo "::error::${ref} (${platform}): the scan did not read every Go binary (its lines above name what broke), so nothing of this manifest is reported: a partial report would read as measured (Req 6.73, finding F21)" >&2
  named=true; exit 1
fi

# binaries.tsv gives each Go binary's label and directory, which is what the report is called with.
# A binary the scan could not read precisely is named with its reason and its Go release (FR-3),
# and the read is red for it, after the section. The release is what go version prints after the
# file's name, whole, asked here while the export is still there: not every reason the scan
# records names it. It is cut by the file's own name as it was passed, not at the first ": ", which
# a path may hold too. The processor is the manifest's platform. The list is read on its own descriptor: a tool in the loop that reads
# its stdin would otherwise take the lines still to come.
refused_n=0
args=()
while IFS=$'\t' read -r -u 3 label dir; do
  [ -n "$label" ] || continue
  args+=("${label}=$work/gv/${dir}")
  if [ -f "$work/gv/${dir}/refused" ]; then
    refused_n=$((refused_n + 1))
    bin="$work/rootfs/$label"
    release=$(go version "$bin") || release=""
    release=${release#"$bin: "}
    echo "::error::${ref} (${platform}): ${label} (${release:-unknown Go release}): not read, $(head -n1 "$work/gv/${dir}/refused") (Req 6.73, 6.16)" >&2
  fi
done 3<"$work/gv/binaries.tsv"
# Drop the export as soon as the scan is done and its refusals are named: a repackaged image is
# about 1.1 GB, and the report reads only what the scan wrote.
rm -rf "$work/rootfs"

# A manifest that holds no Go binary has nothing to report and nothing to count: the report, which
# takes at least one binary, is not called, and no notice is printed.
if [ "${#args[@]}" -gt 0 ]; then
  # The report is kept outside the scan's directory, where a binary's directory could take its name.
  "$HERE/go-function-report.sh" "${args[@]}" >"$work/report.md"

  # One notice per Go binary with its answers counted and every advisory named (Req 6.77), so the
  # evidence can be read through the API as annotations as well as in the section.
  # scripts/go-function-notice.sh writes them. Where it cannot, the read ends here, before the
  # section is printed, and the guard on the way out names the manifest.
  "$HERE/go-function-notice.sh" "$ref" "$work/report.md"
  # DRILL, never merged: the report's rows by another reader, to compare with the notices, and two
  # messages that measure where GitHub cuts one.
  python3 -I - "$work/report.md" <<'DRILL'
import re, sys
out, label = [], ""
for line in open(sys.argv[1], encoding="utf-8"):
    if line.startswith("#### "):
        label = line[6:].strip().rstrip("`").rsplit("/", 1)[-1]
    elif line.startswith("| ") and "-20" in line.split(" | ")[-5]:
        c = line.split(" | ")
        out.append(f"{label}!{c[-5]}!{c[-4].strip()}!{c[0][2:].split(':')[0]}")
print("::notice::DRILL-ROWS " + "#".join(out))
print("::notice::DRILL-4000 " + "x" * 3988 + "E")
print("::notice::DRILL-4200 " + "x" * 4188 + "E")
DRILL
fi

# The section goes to standard output and, where GITHUB_STEP_SUMMARY names a file, is appended to
# it as well, as the build's step does. Without the variable there is nothing to append to.
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
{
  echo "### Go functions: ${repository}:${tags} (${platform}, ${digest})"
  echo
  if [ "${#args[@]}" -eq 0 ]; then
    echo "_no Go binaries found in this image (no ELF file that \`go version -m\` reads)._"
  else
    cat "$work/report.md"
  fi
} | tee -a "$summary"
# Below a report the summary gets the legend of the build's step, as it stands there, so that the
# two sections read alike. It is for the reader of the run, not for standard output.
if [ "${#args[@]}" -gt 0 ]; then
  {
    echo
    echo "> **listed functions present**: the binary holds code the advisory names, as a copy of its own or inlined. Presence is not a call: before a \`not_affected\` / \`vulnerable_code_not_in_execute_path\` statement, the log shows every call into it in code the entrypoint never runs (Req 6.14)."
    echo "> **package present, no listed function** and **no listed package present**: the code the advisory names is not in this binary (Req 6.15)."
    echo "> **not measured**: no answer, with its reason; never cited as evidence (Req 6.16)."
  } >>"$summary"
fi
# The section is printed whole, the binary that was not read among it; the read is red for it,
# by the lines printed above for each such binary.
[ "$refused_n" = 0 ] || { named=true; exit 1; }
