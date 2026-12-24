#!/usr/bin/env bash
# Tests for scripts/go-function-published.sh, the read of one published platform manifest
# (Req 6.73; FR-2 to FR-4, task 27.3).
# Contract: go-function-published.sh <repository> <tags> <platform> <digest> gives one platform
# manifest of a published image the read the pull request's build gets in
# .github/workflows/build.yml, step "govulncheck reachability (Req 6.13)". <tags> is the tag, or
# the comma-joined tags, that serve the manifest, and is a label only; <platform> is
# os/architecture; <digest> is the manifest's own sha256 digest. The script
#   pulls the image as <repository>@<digest>, never by a tag and never with a platform flag;
#   exports its filesystem (docker create, docker export into tar, docker rm) into a work
#     directory of its own;
#   runs scripts/go-function-scan.sh over it, and scripts/go-function-report.sh over what the
#     scan wrote;
#   prints on standard output a section headed
#       ### Go functions: <repository>:<tags> (<platform>, <digest>)
#     that holds the report;
#   prints one ::notice:: line per Go binary, which names the manifest and the binary with its
#     answers counted, as the build's step does.
# It exits 0 when every Go binary of the manifest was read.
#
# Every tool is a stand-in here: a small script in the case's sandbox, first on PATH, that appends
# its name and arguments to one log and prints fixed output. The docker stand-in's export prints a
# tar archive of a filesystem the case built in its sandbox. The scripts the one tested runs,
# scripts/go-function-scan.sh with scripts/go-candidates.sh and scripts/go-function-report.sh, are
# the real ones, and so are jq and tar. So a case reads what was called, with what, and what was
# printed, without a registry, Docker, Go, govulncheck or a real binary. ADVISORIES points at a
# folder in the sandbox, so no case reads triage/go-advisories.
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
# stand-in exports; an empty folder of advisories; a folder for temporary files; the fixtures the
# govulncheck stand-in prints; and the stand-ins themselves. CALLS is the log they share: one line
# per call, the tool's name, then its arguments, each after one space. CID is the container id
# docker create prints, made up: 64 hex digits, as docker writes one.
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  IMAGE="$SB/image"; ADV="$SB/advisories"; FIX="$SB/fixtures"
  mkdir -p "$IMAGE" "$ADV" "$FIX" "$SB/bin" "$SB/tmp"
  CALLS="$SB/calls"; : > "$CALLS"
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
# docker writes them.
case "${1:-}" in
  pull|rm) ;;
  create) printf '%s\n' "$CID" ;;
  export)
    [ "${!#}" = "$CID" ] || { echo "Error response from daemon: No such container: ${!#}" >&2; exit 1; }
    ls -A "$IMAGE" | tar -c -C "$IMAGE" -T - ;;
  *) echo "docker stand-in: '${1:-}' is no call of the contract (pull, create, export, rm)" >&2; exit 1 ;;
esac
SH
  standin go <<'SH'
case "${1:-}" in
  version)
    # go version -m <file>: the build information of a Go binary. go version alone: the release.
    if [ "${2:-}" = -m ]; then
      printf '%s: go1.25.9\n\tpath\texample.com/app\n\tmod\texample.com/app\t(devel)\t\n' "$3"
    else
      echo "go version go1.25.9 linux/arm64"
    fi ;;
  # What the script asks of go when it prepares its tools: an install and a build that go well
  # and write nothing, so that govulncheck, gofunc-address and advisory-functions stay the
  # stand-ins, and a GOPATH inside the sandbox, whose bin holds no tool.
  install|build) ;;
  env) [ "${2:-}" = GOPATH ] || exit 2; printf '%s\n' "$SB/gopath" ;;
  *) exit 2 ;;
esac
SH
  standin readelf <<'SH'
# The section headers and the symbol table of a binary that keeps its symbol table, go:func.*
# among its symbols: printed whatever readelf is asked.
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
for a in "$@"; do
  case "$a" in
    -mode=extract) cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary) cat "$FIX/scan.json"; exit 0 ;;
  esac
done
exit 2
SH
  standin gofunc-address <<'SH'
echo 0x4a2000
SH
  standin objcopy <<'SH'
exit 0
SH
  standin advisory-functions <<'SH'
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
# stand-in reads every such file as a Go binary.
elf() { # path
  mkdir -p "$(dirname "$1")"
  { printf '\177ELF'; head -c 200 /dev/zero; } > "$1"
}

# run: the script on the arguments given, the stand-ins first on PATH and GOVULNCHECK_VERSION set
# as the job sets it; stdout in OUT, stderr in ERR, the exit code in RC. TMPDIR is a folder of the
# sandbox, so a work directory the script makes with mktemp is removed with the sandbox.
run() { # repository, tags, platform, digest
  OUT=$(PATH="$SB/bin:$PATH" GOVULNCHECK_VERSION=v1.6.0 ADVISORIES="$ADV" TMPDIR="$SB/tmp" \
    "$PUBLISHED" "$@" 2>"$SB/.stderr"); RC=$?
  ERR=$(cat "$SB/.stderr")
}

# called: true when CALLS holds exactly the line given.
called() { grep -qFx -- "$1" "$CALLS"; }

# 1: the read that goes well (FR-2). The manifest's filesystem holds one Go binary, usr/bin/app,
# which keeps its symbol table. The image is pulled as <repository>@<digest>, so the manifest read
# is the one its digest names: no docker call names a tag of the repository or carries --platform.
# Standard output holds the heading, which names the tags, the platform and the digest; below it
# the section scripts/go-function-report.sh writes for usr/bin/app from what govulncheck printed,
# opened by its line #### `usr/bin/app`; and one notice, which names the manifest by its digest
# and the binary.
name="a manifest with one Go binary that keeps its symbol table: docker pull <repository>@<digest>, no docker call with a tag or --platform, the heading with tags, platform and digest, the report's section below it, one notice naming the manifest and the binary, exit 0"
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
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $TOTAL go-function-published tests failed"; exit 1; fi
echo "all $TOTAL go-function-published tests passed"
