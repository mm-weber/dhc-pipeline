#!/usr/bin/env bash
# Tests for scripts/go-function-published.sh, the read of one published platform manifest
# (Req 6.73; FR-2 to FR-4, task 27.3).
# Contract: go-function-published.sh <repository> <tags> <platform> <digest> gives one platform
# manifest of a published image the read the pull request's build gets in
# .github/workflows/build.yml, step "govulncheck reachability (Req 6.13)". <tags> is the tag, or
# the comma-joined tags, that serve the manifest, and is a label only; <platform> is
# os/architecture; <digest> is the manifest's own sha256 digest. The script
#   prepares the tools of the read before it pulls anything, as the build's step does:
#     govulncheck installed at the version GOVULNCHECK_VERSION names, gofunc-address and
#     advisory-functions built from triage/rescan of this repository, and the folder ADVISORIES
#     names, triage/go-advisories by default, written as a database of its own by
#     scripts/go-advisories-db.sh;
#   pulls the image as <repository>@<digest>, never by a tag and never with a platform flag;
#   exports its filesystem (docker create, docker export into tar, docker rm) into a work
#     directory of its own;
#   runs scripts/go-function-scan.sh over it, against govulncheck's own database and then that
#     one, and scripts/go-function-report.sh over what the scan wrote;
#   prints on standard output a section headed
#       ### Go functions: <repository>:<tags> (<platform>, <digest>)
#     that holds the report, or, for a manifest that holds no Go binary, the build step's
#     sentence that says so;
#   prints one ::notice:: line per Go binary, which names the manifest and the binary with its
#     answers counted and every row of its table named (Req 6.77), as scripts/go-function-notice.sh
#     writes it for <repository>@<digest> and the report; its suite says how a line reads.
# It exits 0 when every Go binary of the manifest was read, also when it holds none.
# A manifest that cannot be pulled is red by name: after docker's own text, standard error ends
# with the one line
#   ::error::<repository>@<digest> (<platform>): the manifest could not be pulled, so nothing
#     of it was read (Req 6.73)
# standard output stays empty, since a section would read as a reading, docker is not called
# again, and the exit is 1, whatever docker's was.
# A manifest whose filesystem cannot be exported is red by name too, and nothing of it is
# reported, since a partial filesystem would read as measured (finding F21). When docker create,
# docker export or the tar that unpacks it fails, standard error ends, after the tool's own text,
# with the one line
#   ::error::<repository>@<digest> (<platform>): the filesystem could not be exported, so
#     nothing of it was read: a partial filesystem would read as measured (Req 6.73, finding F21)
# standard output stays empty, no scan is run, a container that was created is still removed, and
# the exit is 1.
# A Go binary the scan could not read precisely fails the read by name. The section is printed
# whole, the report showing that binary as not measured with its reason, which is the evidence;
# standard error holds one line per such binary
#   ::error::<repository>@<digest> (<platform>): <the binary's path in the image> (<its Go
#     release>): not read, <the reason as the scan recorded it> (Req 6.73, 6.16)
# and the exit is 1. The processor is the manifest's platform. The Go release is what go version
# <file> prints for the binary after "<file>: ", whole: a binary built with a Go experiment has
# more than one word there (go1.21.0 X:boringcrypto). It is asked while the exported filesystem
# is still there: not every reason the scan records names it. Where go cannot say it, the line
# says unknown Go release in its place, and the read is red for the refusal alone.
# Where GITHUB_STEP_SUMMARY names a file, the section is also appended to it, for the reader of
# the run: the heading, the empty line and the report, and below the report the legend of the
# build's step "govulncheck reachability (Req 6.13)", its empty line and its three lines as they
# stand there, so that the two sections read alike. The ::notice:: lines are for the log and are
# not appended, what the file held stays, and standard output is the same with it and without.
# A scan that did not read every Go binary is red by the manifest's name, and nothing of it is
# reported: a partial report would read as measured (finding F21). scripts/go-function-scan.sh
# exits 1 when a tool produced nothing for a binary, which its own ::error::go-function-scan:
# line names, or when the ELF files could not all be listed. After the scan's lines, standard
# error ends with the one line
#   ::error::<repository>@<digest> (<platform>): the scan did not read every Go binary (its
#     lines above name what broke), so nothing of this manifest is reported: a partial report
#     would read as measured (Req 6.73, finding F21)
# standard output stays empty, nothing is appended to GITHUB_STEP_SUMMARY, and the exit is 1,
# whatever the scan's was.
# The install of govulncheck is tried up to three times, as the build's step tries it, with a
# rest after each attempt that failed, as scripts/definition-lib.sh sets it (retry_rest): 10 s and
# 30 s, or what DHC_RETRY_RESTS names, which is the seam of this suite. An install that works on
# a later attempt lets the read go on as if nothing had happened. A govulncheck that does not
# install is red by name: when the last attempt has failed too, standard error ends, after go's
# own text, with the one line
#   ::error::<repository>@<digest> (<platform>): govulncheck <version> did not install after <n>
#     attempts, so nothing of this manifest was read (Req 6.73, finding F21)
# standard output stays empty, docker is not called, and the exit is 1.
# The read never ends red without naming its manifest. Whatever else fails, the build of
# gofunc-address and advisory-functions, scripts/go-advisories-db.sh, the report, a full disk,
# ends the read with one more line on standard error, the last,
#   ::error::<repository>@<digest> (<platform>): the read ended early with exit <code> (the
#     lines above say where), so nothing more of this manifest is reported (Req 6.73, finding F21)
# and with exit 1, whatever the failing command's code was. A failure that has a line of its own
# gets no second one, a usage error stays exit 2 without it, and a read that ends well prints
# none.
# A call that cannot be a read is a usage error: with an argument count other than four, or
# without GOVULNCHECK_VERSION, standard error holds one line that says what is wrong, no
# ::error:: line, since nothing was asked of an image, standard output stays empty, nothing is
# started, and the exit is 2.
#
# Every tool is a stand-in here: a small script in the case's sandbox, first on PATH, that appends
# its name and arguments to one log and prints fixed output. The docker stand-in's export prints a
# tar archive of a filesystem the case built in its sandbox. The scripts the one tested runs,
# scripts/go-advisories-db.sh, scripts/go-function-scan.sh with scripts/go-candidates.sh,
# scripts/go-function-report.sh and scripts/go-function-notice.sh, are the real ones, and so are
# jq and tar; only case 16 runs a copy of the scripts with a stand-in for the last. So a case
# reads what was called, with what, and what was printed, without a registry, Docker, Go,
# govulncheck or a real binary. ADVISORIES points at a folder in the sandbox, so no case reads
# triage/go-advisories.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PUBLISHED="$HERE/go-function-published.sh"
FAILURES=0
TOTAL=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { TOTAL=$((TOTAL+1)); echo "ok   $1"; }
fail() { TOTAL=$((TOTAL+1)); echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

# fresh: a sandbox with an empty image filesystem, IMAGE, which the case fills and the docker
# stand-in exports; an empty folder of advisories; a folder for temporary files and an empty one
# the script is started in; the fixtures the govulncheck stand-in prints; and the stand-ins
# themselves. CALLS is the log they share: one line per call, the tool's name, then its arguments,
# each after one space; a go build adds a line of its own, go: build run in <directory>. CID is
# the container id docker create prints, made up: 64 hex digits, as docker writes one. VERSION is
# what run sets GOVULNCHECK_VERSION to, the build's pin unless a case names another before run;
# emptied, it leaves the variable unset.
# NOT_GO lists the ELF files the go stand-in refuses as go refuses a C program, one path below the
# image's root per line: none unless a case writes one. DOCKER_FAILS lists the calls the docker
# stand-in fails, one per line as <call> <exit code> <text>, the call being pull, create, export
# or rm and the text what docker prints on standard error: none unless a case writes one. Such a
# call fails at once and prints nothing else; listed as <call>-late it does its work first and
# fails then, as an export does that breaks off after it has written. STRIPPED lists the Go
# binaries built without a symbol table, one per line as <path below the image's root> and, where
# gofunc-address refuses the binary, a space and its reason: the readelf stand-in prints no symbol
# for such a file, and the gofunc-address stand-in refuses one that has a reason. None unless a
# case writes one. RELEASES lists the Go release the go stand-in names for a file, one per line as
# <path below the image's root> <release>, the release being the rest of the line, a space in it
# and all: go1.25.9 for a file a case does not list. SUMMARY is
# the file run names in GITHUB_STEP_SUMMARY: none unless a case names one before run.
# EXTRACT_FAILS lists the binaries on which the govulncheck stand-in breaks in extract mode, one
# per line as <path below the image's root> <exit code> <text>, the text being what it prints on
# standard error: none unless a case writes one. INSTALL_FAILS holds what go install prints on
# standard error when it fails, one line per call that fails: the first line is the first call's,
# the second the second's, and a call past the last line goes well. Empty unless a case writes
# one. The sleep stand-in returns at once, so no case waits, and its calls are in CALLS. RESTS is
# what run sets DHC_RETRY_RESTS to, two rests of no seconds: a case that empties it before run
# leaves the variable unset, so the script's own rests show in the calls of sleep. BUILD_FAILS
# holds, where a case writes it, the one line <exit code> <text>: go build then prints the text
# on standard error and ends with that code. NO_RELEASE lists the files for which go version
# <file> fails while go version -m still reads them, one path below the image's root per line:
# none unless a case writes one.
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  IMAGE="$SB/image"; ADV="$SB/advisories"; FIX="$SB/fixtures"
  mkdir -p "$IMAGE" "$ADV" "$FIX" "$SB/bin" "$SB/tmp" "$SB/cwd"
  CALLS="$SB/calls"; : > "$CALLS"
  NOT_GO="$SB/not-go"; : > "$NOT_GO"
  DOCKER_FAILS="$SB/docker-fails"; : > "$DOCKER_FAILS"
  STRIPPED="$SB/stripped"; : > "$STRIPPED"
  RELEASES="$SB/releases"; : > "$RELEASES"
  EXTRACT_FAILS="$SB/extract-fails"; : > "$EXTRACT_FAILS"
  INSTALL_FAILS="$SB/install-fails"; : > "$INSTALL_FAILS"
  BUILD_FAILS="$SB/build-fails"; : > "$BUILD_FAILS"
  NO_RELEASE="$SB/no-release"; : > "$NO_RELEASE"
  SUMMARY=""
  RESTS="0 0"
  VERSION=v1.6.0
  CID=c0ffee11c0ffee22c0ffee33c0ffee44c0ffee55c0ffee66c0ffee77c0ffee88
  # What govulncheck -mode=extract prints: the header, then the body (the shape of the samples),
  # here of a linux/arm64 binary.
  printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' \
    '{"path":"example.com/app","main":{"Path":"example.com/app","Version":"(devel)","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"goVersion":"go1.25.9","goos":"linux","goarch":"arm64","modules":[{"Path":"golang.org/x/net","Version":"v0.62.0","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null}],"pkgSymbols":[{"pkg":"main","name":"main"},{"pkg":"golang.org/x/net/idna","name":"ToASCII"}]}' \
    > "$FIX/extract.json"
  # What govulncheck -mode=binary -format json prints for it: a scan that found nothing.
  printf '%s\n' '{"config":{"protocol_version":"v1.0.0","scanner_name":"govulncheck","scanner_version":"v1.6.0","db":"file:///db1","db_last_modified":"2026-12-15T00:00:00Z","scan_level":"symbol","scan_mode":"binary"}}' \
    '{"progress":{"message":"Scanning your binary for known vulnerabilities..."}}' \
    > "$FIX/scan.json"
  standin docker <<'SH'
# pull and rm go well and print nothing; create prints the container's id. export, asked for that
# container, prints the image filesystem as a tar archive, its names without ./ in front, as
# docker writes them. A call DOCKER_FAILS lists does none of that: it prints the text listed on
# standard error and ends with the exit code listed. One listed as <call>-late does all of that
# first, and then prints its text and ends with its code.
late=""
while read -r call code text; do
  case "$call" in
    "${1:-}") printf '%s\n' "$text" >&2; exit "$code" ;;
    "${1:-}-late") late="$code $text" ;;
  esac
done < "$SB/docker-fails"
case "${1:-}" in
  pull|rm) ;;
  create) printf '%s\n' "$CID" ;;
  export)
    [ "${!#}" = "$CID" ] || { echo "Error response from daemon: No such container: ${!#}" >&2; exit 1; }
    ls -A "$IMAGE" | tar -c -C "$IMAGE" -T - ;;
  *) echo "docker stand-in: '${1:-}' is no call of the contract (pull, create, export, rm)" >&2; exit 1 ;;
esac
rc=$?
[ -z "$late" ] || { printf '%s\n' "${late#* }" >&2; exit "${late%% *}"; }
exit "$rc"
SH
  standin go <<'SH'
case "${1:-}" in
  version)
    # go version alone: the release of go itself.
    [ -n "${2:-}" ] || { echo "go version go1.25.9 linux/arm64"; exit 0; }
    # go version <file>: the file and the Go release that built it, the one RELEASES lists for it
    # or else go1.25.9. go version -m <file>: that line and the build information of a Go binary,
    # or, for a file NOT_GO lists, the line and the exit 1 go has for a C program. A file that is
    # not there gets the line and the exit 1 go has for it. For a file NO_RELEASE lists, go
    # version <file> without -m fails, with a line in go's shape and exit 1, while go version -m
    # still reads it.
    file=${!#}
    [ -e "$file" ] || { echo "stat $file: no such file or directory" >&2; exit 1; }
    release=go1.25.9
    while read -r path listed; do
      [[ "$file" != */"$path" ]] || release=$listed
    done < "$SB/releases"
    if [ "$2" = -m ]; then
      while IFS= read -r not_go; do
        [[ "$file" != */"$not_go" ]] || { echo "$file: could not read Go build info from $file: not a Go executable" >&2; exit 1; }
      done < "$SB/not-go"
      printf '%s: %s\n\tpath\texample.com/app\n\tmod\texample.com/app\t(devel)\t\n' "$file" "$release"
    else
      while IFS= read -r unsaid; do
        [[ "$file" != */"$unsaid" ]] || { echo "$file: could not read Go build info from $file: unexpected EOF" >&2; exit 1; }
      done < "$SB/no-release"
      printf '%s: %s\n' "$file" "$release"
    fi ;;
  # What the script asks of go when it prepares its tools: an install and a build that go well
  # and write nothing, so that govulncheck, gofunc-address and advisory-functions stay the
  # stand-ins, and a GOPATH inside the sandbox, whose bin holds no tool. A build also logs the
  # directory it is run in, which is where go looks for the packages it is given.
  # An install fails with exit 1, as go does, while INSTALL_FAILS has a line for it. The call is
  # already in CALLS, so its number is the count of installs there.
  install)
    n=$(grep -c '^go install ' "$CALLS")
    text=$(sed -n "${n}p" "$SB/install-fails")
    [ -z "$text" ] || { printf '%s\n' "$text" >&2; exit 1; } ;;
  # A build fails where BUILD_FAILS has its line, with the text and the exit code listed there.
  build)
    printf 'go: build run in %s\n' "$(pwd -P)" >> "$CALLS"
    if read -r code text < "$SB/build-fails"; then printf '%s\n' "$text" >&2; exit "$code"; fi ;;
  env) [ "${2:-}" = GOPATH ] || exit 2; printf '%s\n' "$SB/gopath" ;;
  *) exit 2 ;;
esac
SH
  standin readelf <<'SH'
# The section headers and the symbol table of a binary that keeps its symbol table, go:func.*
# among its symbols: printed whatever readelf is asked. For a file STRIPPED lists, nothing: a
# binary built with -s has no symbol table to print.
while read -r path reason; do
  [[ "${!#}" != */"$path" ]] || exit 0
done < "$SB/stripped"
cat <<'OUT'
There are 4 section headers, starting at offset 0x2000:

Section Headers:
  [Nr] Name              Type            Address          Off    Size   ES Flg Lk Inf Al
  [ 0]                   NULL            0000000000000000 000000 000000 00      0   0  0
  [ 1] .text             PROGBITS        0000000000401000 001000 000800 00  AX  0   0 32
  [ 2] .gopclntab        PROGBITS        0000000000402000 001800 000400 00   A  0   0 32
  [ 3] .symtab           SYMTAB          0000000000000000 001c00 000300 18      4  10  8
Symbol table '.symtab' contains 4 entries:
   Num:    Value          Size Type    Bind   Vis      Ndx Name
     0: 0000000000000000     0 NOTYPE  LOCAL  DEFAULT  UND 
     1: 0000000000401000    64 FUNC    GLOBAL DEFAULT    1 main.main
     2: 00000000004a2000     0 OBJECT  GLOBAL DEFAULT    2 go:func.*
     3: 0000000000402000     0 OBJECT  GLOBAL DEFAULT    2 runtime.firstmoduledata
OUT
SH
  standin govulncheck <<'SH'
# The extract of a binary and the scan of an extract, from the fixtures. For a binary
# EXTRACT_FAILS lists, the extract breaks instead: the text listed on standard error, nothing on
# standard output, and the exit code listed.
for a in "$@"; do
  case "$a" in
    -mode=extract)
      while read -r path code text; do
        [[ "${!#}" != */"$path" ]] || { printf '%s\n' "$text" >&2; exit "$code"; }
      done < "$SB/extract-fails"
      cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary) cat "$FIX/scan.json"; exit 0 ;;
  esac
done
exit 2
SH
  standin gofunc-address <<'SH'
# The address of go:func.*, or, for a file STRIPPED lists with a reason, gofunc-address's refusal:
# its one line on standard error, which names the file and then the reason, and exit 1.
while read -r path reason; do
  [[ "$1" != */"$path" ]] || [ -z "$reason" ] || { printf 'gofunc-address: %s: %s\n' "$1" "$reason" >&2; exit 1; }
done < "$SB/stripped"
echo 0x4a2000
SH
  standin objcopy <<'SH'
exit 0
SH
  standin advisory-functions <<'SH'
exit 0
SH
  standin sleep <<'SH'
exit 0
SH
}

# standin: a stand-in named $1 in the sandbox's bin, its behaviour read from stdin. It logs first,
# so a call is in CALLS whatever the stand-in then does.
standin() { # name
  { printf '#!/usr/bin/env bash\n'
    printf 'SB=%q CALLS=%q FIX=%q IMAGE=%q CID=%q\n' "$SB" "$CALLS" "$FIX" "$IMAGE" "$CID"
    printf '{ printf %%s %q; printf " %%s" "$@"; printf "\\n"; } >> "$CALLS"\n' "$1"
    cat
  } > "$SB/bin/$1"
  chmod +x "$SB/bin/$1"
}

# elf: a file at $1 that starts with the ELF magic, which is all go-candidates.sh reads. The go
# stand-in reads every such file as a Go binary, unless NOT_GO lists it.
elf() { # path
  mkdir -p "$(dirname "$1")"
  { printf '\177ELF'; head -c 200 /dev/zero; } > "$1"
}

# run: the script on the arguments given, the stand-ins first on PATH and GOVULNCHECK_VERSION set
# to VERSION, as the job sets it; stdout in OUT, stderr in ERR, the exit code in RC. The script is
# started in an empty folder of the sandbox, so nothing it does hangs on where it is called from.
# TMPDIR is a folder of the sandbox, so a work directory the script makes with mktemp is removed
# with the sandbox. GITHUB_STEP_SUMMARY names SUMMARY where a case set one. Otherwise it is
# unset, also where the suite itself runs in a workflow: no case writes to that run's summary.
# DHC_RETRY_RESTS names RESTS, two rests of no seconds as the other suites set it: three attempts
# as scripts/definition-lib.sh counts them, and no rest of the build's 10 s and 30 s. Where a case
# emptied RESTS or VERSION its variable is unset, whatever the suite itself was started with.
run() { # repository, tags, platform, digest
  OUT=$(cd "$SB/cwd" || exit
    unset GITHUB_STEP_SUMMARY DHC_RETRY_RESTS GOVULNCHECK_VERSION
    [ -z "$SUMMARY" ] || export GITHUB_STEP_SUMMARY="$SUMMARY"
    [ -z "$RESTS" ] || export DHC_RETRY_RESTS="$RESTS"
    [ -z "$VERSION" ] || export GOVULNCHECK_VERSION="$VERSION"
    PATH="$SB/bin:$PATH" ADVISORIES="$ADV" TMPDIR="$SB/tmp" \
      "$PUBLISHED" "$@" 2>"$SB/.stderr"); RC=$?
  ERR=$(cat "$SB/.stderr")
}

# legend: what the build's step "govulncheck reachability (Req 6.13)" puts below its report: an
# empty line and three lines, as they stand in .github/workflows/build.yml.
legend() {
  printf '%s\n' "" \
    '> **listed functions present**: the binary holds code the advisory names, as a copy of its own or inlined. Presence is not a call: before a `not_affected` / `vulnerable_code_not_in_execute_path` statement, the log shows every call into it in code the entrypoint never runs (Req 6.14).' \
    '> **package present, no listed function** and **no listed package present**: the code the advisory names is not in this binary (Req 6.15).' \
    '> **not measured**: no answer, with its reason; never cited as evidence (Req 6.16).'
}

# called: true when CALLS holds exactly the line given.
called() { grep -qFx -- "$1" "$CALLS"; }

# 1: the read that goes well (FR-2). The manifest's filesystem holds one Go binary, usr/bin/app,
# which keeps its symbol table. The image is pulled as <repository>@<digest>, so the manifest read
# is the one its digest names: no docker call names a tag of the repository or carries --platform.
# Standard output holds the heading, which names the tags, the platform and the digest; below it
# the section scripts/go-function-report.sh writes for usr/bin/app from what govulncheck printed,
# opened by its line #### `usr/bin/app`; and one notice, which names the manifest by its digest
# and the binary. Standard error holds no ::error:: line: a read that ends well names no failure.
name="a manifest with one Go binary that keeps its symbol table: docker pull <repository>@<digest>, no docker call with a tag or --platform, the heading with tags, platform and digest, the report's section below it, one notice naming the manifest and the binary, no ::error:: line, exit 0"
fresh
elf "$IMAGE/usr/bin/app"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
heading="### Go functions: $repo:1.0,1 (linux/arm64, $digest)"
# The section as the report writes it from the two files the govulncheck stand-in prints.
want=$("$HERE/go-function-report.sh" "usr/bin/app=$FIX")
below=$(awk -v h="$heading" 'f { print } $0 == h { f = 1 }' <<<"$OUT")
by_tag=$(grep -E '^docker ' "$CALLS" | grep -F -e "$repo:" -e --platform)
notices=$(grep -E '^::notice::' <<<"$OUT")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! called "docker pull $repo@$digest"; then fail "$name" "no call: docker pull $repo@$digest" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$by_tag" ]; then fail "$name" "a docker call names a tag of $repo or carries --platform" "$by_tag"
elif ! grep -qFx -- "$heading" <<<"$OUT"; then fail "$name" "no line on stdout: $heading" "--- stdout:" "$OUT"
elif [ -z "$want" ] || [[ "$below" != *"$want"* ]]; then fail "$name" "below the heading, stdout does not hold the section scripts/go-function-report.sh writes for usr/bin/app:" "$want" "--- stdout:" "$OUT"
elif [ "$(grep -c . <<<"$notices")" -ne 1 ]; then fail "$name" "not exactly one ::notice:: line on stdout" "--- stdout:" "$OUT"
elif [[ "$notices" != *"$repo@$digest"* ]] || [[ "$notices" != *usr/bin/app* ]]; then fail "$name" "the notice does not name $repo@$digest and usr/bin/app" "$notices"
elif grep -q '^::error::' <<<"$ERR"; then fail "$name" "stderr holds an ::error:: line, and the read ended well:" "$(grep '^::error::' <<<"$ERR")"
else pass "$name"; fi

# 2: the script prepares the tools of the read itself, before it pulls anything, as the build's
# step does at its start (Req 6.69, 6.73). The manifest of case 1, with GOVULNCHECK_VERSION naming
# v1.5.1, which is not the build's pin, so a version written into the script would show.
# govulncheck is installed at that version. gofunc-address and advisory-functions are built in
# triage/rescan of this repository, wherever the script is called from: run starts it in the
# sandbox. The real scripts/go-advisories-db.sh writes the folder ADVISORIES names into a
# directory as a database of its own, and its closing line names that directory and, the folder
# being empty, no entry. The scan is asked against govulncheck's own database and then that
# directory, so the one binary is scanned twice: without -db, then with -db file://<directory>.
name="the tools of the read, prepared before the pull: go install govulncheck@<GOVULNCHECK_VERSION>, go build of gofunc-address and advisory-functions in triage/rescan, the folder ADVISORIES names written as a database by scripts/go-advisories-db.sh, the scan without -db and then with -db file://<that database>, exit 0"
fresh
elf "$IMAGE/usr/bin/app"
VERSION=v1.5.1
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
install="go install golang.org/x/vuln/cmd/govulncheck@v1.5.1"
build='go build -o <directory>/ ./cmd/gofunc-address ./cmd/advisory-functions'
rescan=$(cd "$(dirname "$HERE")/triage/rescan" && pwd -P)
at_install=$(grep -nFx -- "$install" "$CALLS" | head -n1 | cut -d: -f1)
at_build=$(grep -nE '^go build -o [^ ]+/ \./cmd/gofunc-address \./cmd/advisory-functions$' "$CALLS" | head -n1 | cut -d: -f1)
at_pull=$(grep -nFx -- "docker pull $repo@$digest" "$CALLS" | head -n1 | cut -d: -f1)
built_in=$(sed -n 's/^go: build run in //p' "$CALLS")
scans=$(grep -E '^govulncheck -mode=binary ' "$CALLS")
n_scans=$(grep -c . <<<"$scans")
# The directory of the second database, as the second scan names it.
db=$(sed -n '2s|^govulncheck -mode=binary -db file://\([^ ]*\) .*|\1|p' <<<"$scans")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ -z "$at_install" ]; then fail "$name" "no call: $install" "--- calls:" "$(cat "$CALLS")"
elif [ -z "$at_build" ]; then fail "$name" "no call: $build" "--- calls:" "$(cat "$CALLS")"
elif [ "$built_in" != "$rescan" ]; then fail "$name" "the build is not run in $rescan" "--- calls:" "$(cat "$CALLS")"
elif [ -z "$at_pull" ] || [ "$at_install" -ge "$at_pull" ] || [ "$at_build" -ge "$at_pull" ]; then fail "$name" "go install and go build do not both come before docker pull" "--- calls:" "$(cat "$CALLS")"
elif [ "$n_scans" -ne 2 ]; then fail "$name" "$n_scans govulncheck -mode=binary calls, wanted 2: one binary against two databases" "--- calls:" "$(cat "$CALLS")"
elif [[ "$(sed -n 1p <<<"$scans")" == *" -db "* ]]; then fail "$name" "the first scan carries -db, where govulncheck's own database is asked without" "$scans"
elif [ -z "$db" ]; then fail "$name" "the second scan carries no -db file://<directory>" "$scans"
# What the real scripts/go-advisories-db.sh prints when it writes the sandbox's folder there.
elif ! merged=$("$HERE/go-advisories-db.sh" "$ADV" "$db") || ! grep -qFx -- "$merged" <<<"$OUT"$'\n'"$ERR"; then fail "$name" "neither stdout nor stderr holds the closing line of scripts/go-advisories-db.sh for the folder ADVISORIES names and the directory the scan was given:" "$merged" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 3: a manifest that holds no Go binary is read, says so and is green (Req 6.73). Many images hold
# none, a C program or a shell image, and nothing to report is a reading. The filesystem holds
# usr/bin/busybox, an ELF file go version -m refuses as it refuses a C program, and
# etc/os-release, plain text. Standard output is the heading, an empty line and the build step's
# sentence, and nothing else. There is no binary to count, so neither stream holds a notice, and
# scripts/go-function-report.sh, which takes at least one binary, is not called, so its usage
# error does not end the read.
name="a manifest with no Go binary, one ELF file go version -m refuses and one text file: stdout is the heading, an empty line and the build step's sentence that no Go binaries were found, no ::notice:: line, exit 0"
fresh
elf "$IMAGE/usr/bin/busybox"
printf '%s\n' usr/bin/busybox > "$NOT_GO"
mkdir -p "$IMAGE/etc"
printf 'NAME="Alpine Linux"\n' > "$IMAGE/etc/os-release"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
heading="### Go functions: $repo:1.0,1 (linux/arm64, $digest)"
sentence='_no Go binaries found in this image (no ELF file that `go version -m` reads)._'
want="$heading"$'\n\n'"$sentence"
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qE '^go version -m [^ ]*/usr/bin/busybox$' "$CALLS"; then fail "$name" "go version -m was not asked about usr/bin/busybox, so nothing says it is no Go binary" "--- calls:" "$(cat "$CALLS")"
elif [ "$OUT" != "$want" ]; then fail "$name" "stdout is not exactly the heading, an empty line and the sentence:" "$want" "--- stdout:" "$OUT"
elif grep -q '^::notice::' <<<"$ERR"; then fail "$name" "a ::notice:: line on stderr, where there is no binary to count" "$(grep '^::notice::' <<<"$ERR")"
else pass "$name"; fi

# 4: a manifest that cannot be pulled is red by name (FR-4, Req 6.73). The docker stand-in fails
# the pull as docker does for a digest the registry does not hold, with the exit code 125, so that
# a script that only passes docker's code on would show. The manifest's filesystem is the one of
# case 1: were the read to go on, there would be a binary to report. Standard error holds docker's
# text and ends with the one ::error:: line, which names the manifest by its digest and its
# platform. Standard output is empty, since a section would read as a reading. docker is called
# once, for the pull: there is no create, export or rm of an image that is not there. The exit
# is 1.
name="a manifest that cannot be pulled: stderr holds docker's text and ends with one ::error:: line naming <repository>@<digest> and the platform, nothing on stdout, no docker call after the pull, exit 1 whatever docker's exit code"
fresh
elf "$IMAGE/usr/bin/app"
printf '%s\n' 'pull 125 Error response from daemon: manifest unknown' > "$DOCKER_FAILS"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
want="::error::$repo@$digest (linux/arm64): the manifest could not be pulled, so nothing of it was read (Req 6.73)"
dockers=$(grep -E '^docker ' "$CALLS")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$dockers" != "docker pull $repo@$digest" ]; then fail "$name" "the docker calls are not the one pull alone: docker pull $repo@$digest" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$OUT" ]; then fail "$name" "stdout is not empty, and a section would read as a reading" "--- stdout:" "$OUT"
elif ! grep -qFx -- 'Error response from daemon: manifest unknown' <<<"$ERR"; then fail "$name" "stderr does not hold docker's text: Error response from daemon: manifest unknown" "--- stderr:" "$ERR"
elif [ "$(tail -n1 <<<"$ERR")" != "$want" ] || [ "$(grep -c '^::error::' <<<"$ERR")" -ne 1 ]; then fail "$name" "stderr does not end with the one ::error:: line:" "$want" "--- stderr:" "$ERR"
else pass "$name"; fi

# 5: a manifest whose filesystem cannot be exported is red by name, and nothing of it is reported:
# a partial filesystem would read as measured (FR-4, Req 6.73, finding F21). The filesystem is the
# one of case 1. The docker stand-in's export writes its archive and fails then, with a text of
# docker's and the exit code 125. So the tar that unpacks the stream ends well and usr/bin/app is
# there to be read: only docker's own exit says the filesystem may be partial, and a script that
# asks tar alone would scan and report it. Standard error holds docker's text and ends with the
# one ::error:: line, which names the manifest by its digest and its platform. Standard output is
# empty. No scan is run: neither go version -m nor govulncheck is called. The container docker
# create printed is still removed. The exit is 1.
name="a filesystem that cannot be exported, docker export failing after tar has unpacked what it wrote: stderr holds docker's text and ends with one ::error:: line naming <repository>@<digest> and the platform, nothing on stdout, no scan, the container removed, exit 1 whatever docker's exit code"
fresh
elf "$IMAGE/usr/bin/app"
printf '%s\n' 'export-late 125 unexpected EOF' > "$DOCKER_FAILS"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
want="::error::$repo@$digest (linux/arm64): the filesystem could not be exported, so nothing of it was read: a partial filesystem would read as measured (Req 6.73, finding F21)"
missing=$(for call in pull create export; do grep -q "^docker $call " "$CALLS" || printf ' %s' "$call"; done)
scanned=$(grep -E '^(go version -m|govulncheck) ' "$CALLS")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$missing" ]; then fail "$name" "no docker call:$missing" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qE "^docker rm (.* )?$CID\$" "$CALLS"; then fail "$name" "the temporary container is not removed: no call docker rm of $CID" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$scanned" ]; then fail "$name" "a scan is run on a filesystem whose export failed" "$scanned"
elif [ -n "$OUT" ]; then fail "$name" "stdout is not empty, and a section would read as a reading" "--- stdout:" "$OUT"
elif ! grep -qFx -- 'unexpected EOF' <<<"$ERR"; then fail "$name" "stderr does not hold docker's text: unexpected EOF" "--- stderr:" "$ERR"
elif [ "$(tail -n1 <<<"$ERR")" != "$want" ] || [ "$(grep -c '^::error::' <<<"$ERR")" -ne 1 ]; then fail "$name" "stderr does not end with the one ::error:: line:" "$want" "--- stderr:" "$ERR"
else pass "$name"; fi

# 6: a Go binary the scan could not read precisely fails the read by name (FR-4, Req 6.73, 6.16).
# Two Go binaries: usr/bin/app, read as in case 1, and usr/local/bin/plugin, stripped, which the
# gofunc-address stand-in refuses in the restore step's own words for a pair of Go release and
# processor it does not know, here go1.28.0 on arm64. The scan writes that reason as the binary's
# refusal, counts it and ends well, so only this script can turn the read red. Standard output
# still holds the whole section, as scripts/go-function-report.sh writes it for the two: the
# refused binary stands in it as not measured with its reason, which is the evidence. Standard
# error holds one ::error:: line, which names the manifest by its digest, its platform, which is
# the processor, the binary, its Go release and the reason as recorded. The release is go's own
# word: the script asks go version for the binary while the exported filesystem is still there,
# and takes it neither from the reason, which happens to name it here and for other refusals does
# not, nor from another binary: go1.28.0 for the plugin, go1.25.9 for the binary that was read.
# There is no ::error:: line for that one, on either stream. The exit is 1.
name="one Go binary read and one stripped that gofunc-address refuses: the whole section on stdout, the refused binary not measured with its reason; one ::error:: line on stderr naming <repository>@<digest>, the platform, the binary, the Go release go version prints for it and the recorded reason; none for the binary read; exit 1"
fresh
elf "$IMAGE/usr/bin/app"
elf "$IMAGE/usr/local/bin/plugin"
reason='built by "go1.28.0": this command does not know the module record of that Go release for EM_AARCH64'
printf '%s %s\n' usr/local/bin/plugin "$reason" > "$STRIPPED"
printf '%s\n' 'usr/local/bin/plugin go1.28.0' > "$RELEASES"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
heading="### Go functions: $repo:1.0,1 (linux/arm64, $digest)"
# The section as the report writes it for the two binaries, in the scan's order: app from the two
# files the govulncheck stand-in prints, plugin from a directory that holds the refusal alone.
mkdir -p "$SB/plugin"
printf '%s\n' "$reason" > "$SB/plugin/refused"
want=$("$HERE/go-function-report.sh" "usr/bin/app=$FIX" "usr/local/bin/plugin=$SB/plugin")
below=$(awk -v h="$heading" 'f { print } $0 == h { f = 1 }' <<<"$OUT")
want_error="::error::$repo@$digest (linux/arm64): usr/local/bin/plugin (go1.28.0): not read, $reason (Req 6.73, 6.16)"
errors=$(grep '^::error::' <<<"$OUT"$'\n'"$ERR")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qFx -- "$heading" <<<"$OUT"; then fail "$name" "no line on stdout: $heading" "--- stdout:" "$OUT"
elif [ -z "$want" ] || [[ "$below" != *"$want"* ]]; then fail "$name" "below the heading, stdout does not hold the section scripts/go-function-report.sh writes for the two binaries, the refused one not measured with its reason:" "$want" "--- stdout:" "$OUT"
elif ! grep -qE '^go version [^ ]*/usr/local/bin/plugin$' "$CALLS"; then fail "$name" "go version <file> was not asked for usr/local/bin/plugin, so its Go release is not go's own word" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qFx -- "$want_error" <<<"$ERR"; then fail "$name" "no line on stderr:" "$want_error" "--- stderr:" "$ERR"
elif [ "$(grep -c . <<<"$errors")" -ne 1 ]; then fail "$name" "not exactly one ::error:: line, the refused binary's" "$errors"
else pass "$name"; fi

# 7: the section is also what a reader of the run sees (FR-2). GITHUB_STEP_SUMMARY names a file
# that already holds one line, as an earlier step leaves it. The filesystem is the one of case 1.
# The file keeps its line and gains, below it, the heading, an empty line, the report as
# scripts/go-function-report.sh writes it and the legend of the build's step, so that the two
# sections read alike. The notices are for the log: none is in the file. Standard output is as
# in case 1, and the legend is not on it: it is the same with the summary and without.
name="GITHUB_STEP_SUMMARY names a file that holds a line: the line stays, and below it the heading, an empty line, the report and the build step's legend are appended, no ::notice:: line among them; stdout as in case 1, without the legend; exit 0"
fresh
elf "$IMAGE/usr/bin/app"
SUMMARY="$SB/summary.md"
earlier='_a line an earlier step left_'
printf '%s\n' "$earlier" > "$SUMMARY"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
heading="### Go functions: $repo:1.0,1 (linux/arm64, $digest)"
# What the file has to hold, to the byte: the report is the one of case 1.
{ printf '%s\n' "$earlier" "$heading" ""
  "$HERE/go-function-report.sh" "usr/bin/app=$FIX"
  legend
} > "$SB/summary.want"
want=$("$HERE/go-function-report.sh" "usr/bin/app=$FIX")
below=$(awk -v h="$heading" 'f { print } $0 == h { f = 1 }' <<<"$OUT")
notices=$(grep -E '^::notice::' <<<"$OUT")
legend_out=$(grep -Fx -f <(legend | grep .) <<<"$OUT")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$(head -n1 "$SUMMARY")" != "$earlier" ]; then fail "$name" "the line the file held is not its first line any more" "--- the file:" "$(cat "$SUMMARY" 2>&1)"
elif grep -q '^::notice::' "$SUMMARY"; then fail "$name" "the file holds a ::notice:: line, which is for the log" "$(grep '^::notice::' "$SUMMARY")"
elif ! cmp -s "$SB/summary.want" "$SUMMARY"; then fail "$name" "the file is not its line, then the heading, an empty line, the report and the legend (< wanted, > found):" "$(diff "$SB/summary.want" "$SUMMARY")"
elif ! grep -qFx -- "$heading" <<<"$OUT"; then fail "$name" "no line on stdout: $heading" "--- stdout:" "$OUT"
elif [ -z "$want" ] || [[ "$below" != *"$want"* ]]; then fail "$name" "below the heading, stdout does not hold the section scripts/go-function-report.sh writes for usr/bin/app:" "$want" "--- stdout:" "$OUT"
elif [ "$(grep -c . <<<"$notices")" -ne 1 ] || [[ "$notices" != *"$repo@$digest"* ]] || [[ "$notices" != *usr/bin/app* ]]; then fail "$name" "not exactly one ::notice:: line on stdout that names $repo@$digest and usr/bin/app" "--- stdout:" "$OUT"
elif [ -n "$legend_out" ]; then fail "$name" "stdout holds the legend, which case 1's output does not: standard output is the same with GITHUB_STEP_SUMMARY and without" "$legend_out"
else pass "$name"; fi

# 8: a scan that did not read every Go binary is red by the manifest's name, and nothing of it is
# reported: a partial report would read as measured (FR-4, Req 6.73, finding F21). The filesystem
# is the one of case 1. The govulncheck stand-in breaks on usr/bin/app in extract mode as a Go
# program does that runs out of memory: its text on standard error, nothing on standard output,
# exit 2. The scan names the binary and the tool in its own ::error::go-function-scan: line and
# exits 1. After the scan's lines the read adds the one line that says which manifest of which
# image they belong to. Standard output is empty, the summary file GITHUB_STEP_SUMMARY names is
# as it was, and the exit is 1.
name="a scan that breaks on a Go binary, govulncheck failing in extract mode: stderr holds the scan's own ::error::go-function-scan: line for the binary and ends with one ::error:: line naming <repository>@<digest> and the platform, nothing on stdout, nothing appended to the summary, exit 1"
fresh
elf "$IMAGE/usr/bin/app"
text='fatal error: runtime: out of memory'
printf '%s\n' "usr/bin/app 2 $text" > "$EXTRACT_FAILS"
SUMMARY="$SB/summary.md"
printf '%s\n' '_a line an earlier step left_' > "$SUMMARY"
cp "$SUMMARY" "$SB/summary.before"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
want_error="::error::$repo@$digest (linux/arm64): the scan did not read every Go binary (its lines above name what broke), so nothing of this manifest is reported: a partial report would read as measured (Req 6.73, finding F21)"
scan_error=$(grep -E '^::error::go-function-scan: usr/bin/app: ' <<<"$ERR")
errors=$(grep -E '^::error::' <<<"$ERR")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
elif [ -n "$OUT" ]; then fail "$name" "stdout is not empty: what is reported of a scan that broke would read as measured" "$OUT"
elif ! cmp -s "$SB/summary.before" "$SUMMARY"; then fail "$name" "the summary file is not as it was (< before, > now):" "$(diff "$SB/summary.before" "$SUMMARY")"
elif [[ "$scan_error" != *"$text"* ]]; then fail "$name" "stderr does not hold the scan's own ::error::go-function-scan: line for usr/bin/app with govulncheck's text: $text" "--- stderr:" "$ERR"
elif [ "$(tail -n1 <<<"$ERR")" != "$want_error" ]; then fail "$name" "stderr does not end with the line:" "$want_error" "--- stderr:" "$ERR"
elif [ "$(grep -c . <<<"$errors")" -ne 2 ]; then fail "$name" "not exactly two ::error:: lines, the scan's and the read's" "$errors"
else pass "$name"; fi

# 9: the install of govulncheck is tried up to three times, as the build's step tries it
# (Req 6.73, 6.13). The manifest of case 1. The go stand-in fails go install twice, with a text
# as go has it for a proxy that does not answer in time, and the third call goes well. The read
# goes on as if nothing had happened: the install is in the call log three times, standard output
# is as in case 1, and the exit is 0. After each install that failed the script rests as
# DHC_RETRY_RESTS names it, here twice for 0 seconds: a script that took its rests from elsewhere
# would show in the calls of the sleep stand-in, and the suite would not wait for it.
name="go install govulncheck fails twice and goes well the third time: three installs in the call log, the two rests DHC_RETRY_RESTS names between them, stdout as in case 1, exit 0"
fresh
elf "$IMAGE/usr/bin/app"
install="go install golang.org/x/vuln/cmd/govulncheck@$VERSION"
no_answer="go: golang.org/x/vuln/cmd/govulncheck@$VERSION: Get \"https://proxy.golang.org/golang.org/x/vuln/@v/$VERSION.info\": net/http: TLS handshake timeout"
printf '%s\n' "$no_answer" "$no_answer" > "$INSTALL_FAILS"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
heading="### Go functions: $repo:1.0,1 (linux/arm64, $digest)"
want=$("$HERE/go-function-report.sh" "usr/bin/app=$FIX")
below=$(awk -v h="$heading" 'f { print } $0 == h { f = 1 }' <<<"$OUT")
notices=$(grep -E '^::notice::' <<<"$OUT")
rests=$(grep -E '^sleep( |$)' "$CALLS")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$(grep -cFx -- "$install" "$CALLS")" -ne 3 ]; then fail "$name" "not three calls: $install" "--- calls:" "$(cat "$CALLS")"
elif [ "$rests" != $'sleep 0\nsleep 0' ]; then fail "$name" "the rests are not the two DHC_RETRY_RESTS names, 0 and 0 seconds:" "$rests" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qFx -- "$heading" <<<"$OUT"; then fail "$name" "no line on stdout: $heading" "--- stdout:" "$OUT"
elif [ -z "$want" ] || [[ "$below" != *"$want"* ]]; then fail "$name" "below the heading, stdout does not hold the section scripts/go-function-report.sh writes for usr/bin/app:" "$want" "--- stdout:" "$OUT"
elif [ "$(grep -c . <<<"$notices")" -ne 1 ] || [[ "$notices" != *"$repo@$digest"* ]] || [[ "$notices" != *usr/bin/app* ]]; then fail "$name" "not exactly one ::notice:: line on stdout that names $repo@$digest and usr/bin/app" "--- stdout:" "$OUT"
else pass "$name"; fi

# 10: a govulncheck that does not install is red by name (FR-4, Req 6.73, finding F21). The go
# stand-in fails the install every time, five lines for a script that would try more than three
# times. DHC_RETRY_RESTS is not set, so the script's own rests show in the calls of the sleep
# stand-in, which returns at once: 10 s and 30 s, three attempts, the build's own. After go's
# text standard error ends with the one ::error:: line, which names the manifest, its platform,
# the version and the attempts. Standard output is empty, docker is not called, since nothing is
# pulled for a read that has no tool, and the exit is 1.
name="go install govulncheck fails every time, DHC_RETRY_RESTS not set: three installs with rests of 10 s and 30 s, stderr holds go's text and ends with one ::error:: line naming <repository>@<digest>, the platform, the version and 3 attempts, nothing on stdout, no docker call, exit 1"
fresh
elf "$IMAGE/usr/bin/app"
RESTS=""
install="go install golang.org/x/vuln/cmd/govulncheck@$VERSION"
no_answer="go: golang.org/x/vuln/cmd/govulncheck@$VERSION: Get \"https://proxy.golang.org/golang.org/x/vuln/@v/$VERSION.info\": net/http: TLS handshake timeout"
printf '%s\n' "$no_answer" "$no_answer" "$no_answer" "$no_answer" "$no_answer" > "$INSTALL_FAILS"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
want="::error::$repo@$digest (linux/arm64): govulncheck $VERSION did not install after 3 attempts, so nothing of this manifest was read (Req 6.73, finding F21)"
rests=$(grep -E '^sleep( |$)' "$CALLS")
dockers=$(grep -E '^docker( |$)' "$CALLS")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$(grep -cFx -- "$install" "$CALLS")" -ne 3 ]; then fail "$name" "not three calls: $install" "--- calls:" "$(cat "$CALLS")"
elif [ "$rests" != $'sleep 10\nsleep 30' ]; then fail "$name" "the rests are not the script's own, 10 s and 30 s, the build's:" "$rests" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$dockers" ]; then fail "$name" "docker was called for a read that has no govulncheck:" "$dockers"
elif [ -n "$OUT" ]; then fail "$name" "stdout is not empty, and a section would read as a reading" "--- stdout:" "$OUT"
elif ! grep -qFx -- "$no_answer" <<<"$ERR"; then fail "$name" "stderr does not hold go's text: $no_answer" "--- stderr:" "$ERR"
elif [ "$(tail -n1 <<<"$ERR")" != "$want" ] || [ "$(grep -c '^::error::' <<<"$ERR")" -ne 1 ]; then fail "$name" "stderr does not end with the one ::error:: line:" "$want" "--- stderr:" "$ERR"
else pass "$name"; fi

# 11: the read never ends red without naming its manifest (FR-4, Req 6.73, finding F21). The go
# stand-in fails the build of gofunc-address and advisory-functions with a compiler's text and
# the exit code 2, where go's own is 1, so that a script that passes the code on, or writes a 1
# of its own into the line, would show. This failure has no line of its own, so after go's text
# standard error ends with the one line that names the manifest, its platform and the code.
# Standard output is empty, nothing is pulled, and the exit is 1.
name="go build of gofunc-address and advisory-functions fails with exit 2: stderr holds go's text and ends with one ::error:: line naming <repository>@<digest>, the platform and exit 2, nothing on stdout, no docker call, exit 1"
fresh
elf "$IMAGE/usr/bin/app"
compiler='cmd/gofunc-address/main.go:41:2: undefined: moduleRecord'
printf '%s\n' "2 $compiler" > "$BUILD_FAILS"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
want="::error::$repo@$digest (linux/arm64): the read ended early with exit 2 (the lines above say where), so nothing more of this manifest is reported (Req 6.73, finding F21)"
dockers=$(grep -E '^docker( |$)' "$CALLS")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$OUT" ]; then fail "$name" "stdout is not empty, and a section would read as a reading" "--- stdout:" "$OUT"
elif [ -n "$dockers" ]; then fail "$name" "docker was called for a read whose tools did not build:" "$dockers"
elif ! grep -qFx -- "$compiler" <<<"$ERR"; then fail "$name" "stderr does not hold go's text: $compiler" "--- stderr:" "$ERR"
elif [ "$(tail -n1 <<<"$ERR")" != "$want" ] || [ "$(grep -c '^::error::' <<<"$ERR")" -ne 1 ]; then fail "$name" "stderr does not end with the one ::error:: line:" "$want" "--- stderr:" "$ERR"
else pass "$name"; fi

# 12: a call that cannot be a read is a usage error (Req 6.73, 7.5). Two calls: one with three
# arguments, the digest missing, and one with four arguments and GOVULNCHECK_VERSION not set, the
# version being the job's pin and never the script's. Each prints one line on standard error that
# says what is wrong, the first naming the four arguments, the second the variable, and no
# ::error:: line, since nothing was asked of an image. Standard output is empty, no stand-in is
# called, go and docker among them, and the exit is 2.
name="three arguments, and four arguments without GOVULNCHECK_VERSION: each one line on stderr that says what is wrong and is no ::error:: line, nothing on stdout, no tool called, exit 2"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
fresh
run "$repo" 1.0,1 linux/arm64
rc_args=$RC; out_args=$OUT; err_args=$ERR; calls_args=$(cat "$CALLS")
fresh
VERSION=""
run "$repo" 1.0,1 linux/arm64 "$digest"
calls_var=$(cat "$CALLS")
if [ "$rc_args" -eq 126 ] || [ "$rc_args" -eq 127 ]; then fail "$name" "exit=$rc_args: $PUBLISHED is missing or cannot be run" "$out_args" "--- stderr:" "$err_args"
elif [ "$rc_args" -ne 2 ]; then fail "$name" "three arguments: exit=$rc_args, wanted 2" "$out_args" "--- stderr:" "$err_args" "--- calls:" "$calls_args"
elif [ -n "$out_args" ]; then fail "$name" "three arguments: stdout is not empty" "--- stdout:" "$out_args"
elif [ -n "$calls_args" ]; then fail "$name" "three arguments: a tool was called for a call that cannot be a read:" "$calls_args"
elif [ "$(grep -c . <<<"$err_args")" -ne 1 ] || [[ "$err_args" != usage:*"<repository> <tags> <platform> <digest>"* ]]; then fail "$name" "three arguments: stderr is not the one line usage: ... <repository> <tags> <platform> <digest>" "--- stderr:" "$err_args"
elif [ "$RC" -ne 2 ]; then fail "$name" "without GOVULNCHECK_VERSION: exit=$RC, wanted 2" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$calls_var"
elif [ -n "$OUT" ]; then fail "$name" "without GOVULNCHECK_VERSION: stdout is not empty" "--- stdout:" "$OUT"
elif [ -n "$calls_var" ]; then fail "$name" "without GOVULNCHECK_VERSION: a tool was called for a call that cannot be a read:" "$calls_var"
elif [ "$(grep -c . <<<"$ERR")" -ne 1 ] || [[ "$ERR" != *GOVULNCHECK_VERSION* ]] || [[ "$ERR" == ::error::* ]]; then fail "$name" "without GOVULNCHECK_VERSION: stderr is not one line that names the variable and is no ::error:: line" "--- stderr:" "$ERR"
else pass "$name"; fi

# 13: the Go release in the line of a refused binary is what go prints for it, whole (FR-4,
# Req 6.73, 6.16). The two binaries of case 6, the refused one built with a Go experiment: for it
# go version prints <file>: go1.21.0 X:boringcrypto, more than one word after the file. The line
# names it (go1.21.0 X:boringcrypto): the last word alone, X:boringcrypto, is no Go release. The
# exit is 1.
name="a refused binary built with a Go experiment, go version printing go1.21.0 X:boringcrypto for it: its ::error:: line names the release whole, (go1.21.0 X:boringcrypto), and is the only one; exit 1"
fresh
elf "$IMAGE/usr/bin/app"
elf "$IMAGE/usr/local/bin/plugin"
reason='built by "go1.21.0 X:boringcrypto": this command does not know the module record of that Go release for EM_AARCH64'
printf '%s %s\n' usr/local/bin/plugin "$reason" > "$STRIPPED"
printf '%s\n' 'usr/local/bin/plugin go1.21.0 X:boringcrypto' > "$RELEASES"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
want_error="::error::$repo@$digest (linux/arm64): usr/local/bin/plugin (go1.21.0 X:boringcrypto): not read, $reason (Req 6.73, 6.16)"
errors=$(grep '^::error::' <<<"$OUT"$'\n'"$ERR")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qFx -- "$want_error" <<<"$ERR"; then fail "$name" "no line on stderr:" "$want_error" "--- the ::error:: lines:" "$errors"
elif [ "$(grep -c . <<<"$errors")" -ne 1 ]; then fail "$name" "not exactly one ::error:: line, the refused binary's" "$errors"
else pass "$name"; fi

# 14: where go cannot say a refused binary's release, the line still names the binary and says
# unknown Go release, and the read is red for the refusal, not for go's failure (FR-4, Req 6.73,
# 6.16). The two binaries of case 6 and its reason. For the refused one go version <file> fails,
# while go version -m still reads it, so the scan counts it as a Go binary and records its
# refusal. Standard error holds the one ::error:: line of the refusal, with (unknown Go release)
# in the parentheses and no release taken from the reason, and no second line from the guard on
# the way out. Standard output holds the whole section, as in case 6. The exit is 1.
name="a refused binary whose release go cannot say, go version <file> failing for it: one ::error:: line naming the binary with (unknown Go release) and the recorded reason, no second line, the whole section on stdout, exit 1"
fresh
elf "$IMAGE/usr/bin/app"
elf "$IMAGE/usr/local/bin/plugin"
reason='built by "go1.28.0": this command does not know the module record of that Go release for EM_AARCH64'
printf '%s %s\n' usr/local/bin/plugin "$reason" > "$STRIPPED"
printf '%s\n' usr/local/bin/plugin > "$NO_RELEASE"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
heading="### Go functions: $repo:1.0,1 (linux/arm64, $digest)"
mkdir -p "$SB/plugin"
printf '%s\n' "$reason" > "$SB/plugin/refused"
want=$("$HERE/go-function-report.sh" "usr/bin/app=$FIX" "usr/local/bin/plugin=$SB/plugin")
below=$(awk -v h="$heading" 'f { print } $0 == h { f = 1 }' <<<"$OUT")
want_error="::error::$repo@$digest (linux/arm64): usr/local/bin/plugin (unknown Go release): not read, $reason (Req 6.73, 6.16)"
errors=$(grep '^::error::' <<<"$OUT"$'\n'"$ERR")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qE '^go version [^ ]*/usr/local/bin/plugin$' "$CALLS"; then fail "$name" "go version <file> was not asked for usr/local/bin/plugin, so nothing shows that go could not say its release" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qFx -- "$want_error" <<<"$ERR"; then fail "$name" "no line on stderr:" "$want_error" "--- the ::error:: lines:" "$errors"
elif [ "$(grep -c . <<<"$errors")" -ne 1 ]; then fail "$name" "not exactly one ::error:: line, the refused binary's" "$errors"
elif ! grep -qFx -- "$heading" <<<"$OUT"; then fail "$name" "no line on stdout: $heading" "--- stdout:" "$OUT"
elif [ -z "$want" ] || [[ "$below" != *"$want"* ]]; then fail "$name" "below the heading, stdout does not hold the section scripts/go-function-report.sh writes for the two binaries:" "$want" "--- stdout:" "$OUT"
else pass "$name"; fi

# 15: the notice names every advisory of a binary, Go's own too (Req 6.77). The manifest of
# case 1, and a scan with two findings at module level in golang.org/x/net: GO-2026-9901, without
# an alias, lists a function of golang.org/x/net/http2, a package the extract does not hold;
# GO-2026-9902, alias CVE-2026-999675, lists idna ToASCII, which it holds. The report's rows stand
# in the order of the ids, 9901 first. The notice counts the two answers and then names each row
# with its identifier, its aliases, where it has any, and its answer, the newest id first.
name="a scan with two Go advisories for the binary: the one notice counts the answers and names both, newest first, GO-2026-9902 (CVE-2026-999675): listed functions present; GO-2026-9901: no listed package present; exit 0"
fresh
elf "$IMAGE/usr/bin/app"
printf '%s\n' \
  '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9901","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: a package the binary does not hold","affected":[{"package":{"name":"golang.org/x/net","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.63.0"}]}],"ecosystem_specific":{"imports":[{"path":"golang.org/x/net/http2","symbols":["Framer.ReadFrame"]}]}}]}}' \
  '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9902","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","aliases":["CVE-2026-999675"],"summary":"Made up for this suite: a function the binary holds","affected":[{"package":{"name":"golang.org/x/net","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.63.0"}]}],"ecosystem_specific":{"imports":[{"path":"golang.org/x/net/idna","symbols":["ToASCII"]}]}}]}}' \
  '{"finding":{"osv":"GO-2026-9901","fixed_version":"v0.63.0","trace":[{"module":"golang.org/x/net","version":"v0.62.0"}]}}' \
  '{"finding":{"osv":"GO-2026-9902","fixed_version":"v0.63.0","trace":[{"module":"golang.org/x/net","version":"v0.62.0"}]}}' \
  >> "$FIX/scan.json"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
run "$repo" 1.0,1 linux/arm64 "$digest"
want="::notice::$repo@$digest: usr/bin/app: 1 listed functions present, 0 package present without a listed function, 1 no listed package present, 0 not measured; GO-2026-9902 (CVE-2026-999675): listed functions present; GO-2026-9901: no listed package present"
notices=$(grep -E '^::notice::' <<<"$OUT")
# The two rows the notice is written from, as the report prints them.
rows=$(grep -E '^\| [^|]+ \| GO-2026-990[12] \|' <<<"$OUT" | cut -d'|' -f2-4)
want_rows=$' no listed package present | GO-2026-9901 |  \n listed functions present | GO-2026-9902 | CVE-2026-999675 '
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $PUBLISHED is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ "$rows" != "$want_rows" ]; then fail "$name" "the report does not hold the two rows the notice is to name:" "$want_rows" "--- stdout:" "$OUT"
elif [ "$notices" != "$want" ]; then fail "$name" "the ::notice:: lines on stdout are not the one line:" "$want" "--- found:" "$notices"
else pass "$name"; fi

# 16: a notice that cannot be written ends the read red by the manifest's name (Req 6.73, 6.77,
# finding F21). The manifest of case 1. The read is run from a copy of the scripts, in which a
# stand-in for go-function-notice.sh refuses the report as the real one refuses a row it cannot
# read: its one ::error:: line on standard error, nothing on standard output, exit 1. That line
# names a binary and no manifest, so the read ends with its own, as for every failure without a
# line of its own. Standard output holds no section and no notice, and the summary file
# GITHUB_STEP_SUMMARY names is as it was.
name="a notice that cannot be written, go-function-notice.sh exiting 1: stderr holds its ::error:: line and ends with one ::error:: line naming <repository>@<digest>, the platform and exit 1, no section and no notice on stdout, nothing appended to the summary, exit 1"
fresh
elf "$IMAGE/usr/bin/app"
mkdir -p "$SB/repo/scripts" "$SB/repo/triage/rescan"
cp "$HERE"/*.sh "$SB/repo/scripts/"
notice_error='::error::go-function-notice: usr/bin/app: a row of the report cannot be read'
standin go-function-notice.sh <<SH
printf '%s\n' '$notice_error' >&2
exit 1
SH
mv "$SB/bin/go-function-notice.sh" "$SB/repo/scripts/go-function-notice.sh"
SUMMARY="$SB/summary.md"
printf '%s\n' '_a line an earlier step left_' > "$SUMMARY"
cp "$SUMMARY" "$SB/summary.before"
repo=ghcr.io/acme/imgs/app
digest=sha256:9f2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b0d1f3579bd2c4e6a8b
real=$PUBLISHED
PUBLISHED="$SB/repo/scripts/go-function-published.sh"
run "$repo" 1.0,1 linux/arm64 "$digest"
PUBLISHED=$real
want="::error::$repo@$digest (linux/arm64): the read ended early with exit 1 (the lines above say where), so nothing more of this manifest is reported (Req 6.73, finding F21)"
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: the copy of $real is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$OUT" ]; then fail "$name" "stdout is not empty: it is to hold no section and no notice" "$OUT"
elif ! cmp -s "$SB/summary.before" "$SUMMARY"; then fail "$name" "the summary file is not as it was (< before, > now):" "$(diff "$SB/summary.before" "$SUMMARY")"
elif ! grep -qE "^go-function-notice\.sh $repo@$digest [^ ]+\$" "$CALLS"; then fail "$name" "no call: go-function-notice.sh $repo@$digest <report>" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qFx -- "$notice_error" <<<"$ERR"; then fail "$name" "stderr does not hold the line of go-function-notice.sh: $notice_error" "--- stderr:" "$ERR"
elif [ "$(tail -n1 <<<"$ERR")" != "$want" ] || [ "$(grep -c '^::error::' <<<"$ERR")" -ne 2 ]; then fail "$name" "stderr does not end with the read's ::error:: line, the second of two:" "$want" "--- stderr:" "$ERR"
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $TOTAL go-function-published tests failed"; exit 1; fi
echo "all $TOTAL go-function-published tests passed"
