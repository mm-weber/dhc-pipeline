#!/usr/bin/env bash
# Tests for scripts/go-function-scan.sh, the scan of one image's Go binaries for the govulncheck
# step (Req 6.13, 6.16, 6.69; FR-2, FR-3, FR-5, task 23.5).
# Contract: go-function-scan.sh <rootfs> <output directory> <database>... reads every ELF file of
# <rootfs> (scripts/go-candidates.sh lists them) that "go version -m" reads, and writes for each
# one the directory <output>/<label with every "/" turned into "_">, label = the path below
# <rootfs>, holding what scripts/go-function-report.sh reads:
#   extract.json  govulncheck -mode=extract on the binary, or on a copy given its symbol back
#   scan.json     govulncheck -mode=binary -db <database> -format json <that extract.json>, for each
#                 database in order, the streams one after the other
#   refused, unverified  when the binary cannot be read precisely, or an entry of ADVISORIES
#                 cannot be checked at the binary's module version
# A binary that keeps its section .symtab is read as it is. A stripped one gets go:func.* back on a
# copy, at the address gofunc-address prints, by objcopy.
#
# Every tool the script calls is a stand-in here: a small script in the case's sandbox, first on
# PATH, that appends its name and arguments to one log and prints fixed output. So a case reads
# what was called, with what, and what was written, without Go, govulncheck or a real binary.
# ADVISORIES points at a folder in the sandbox, so no case reads triage/go-advisories.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCAN="$HERE/go-function-scan.sh"
FAILURES=0
TOTAL=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { TOTAL=$((TOTAL+1)); echo "ok   $1"; }
fail() { TOTAL=$((TOTAL+1)); echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

# fresh: a sandbox with an empty rootfs, an empty output directory, an empty folder of advisories,
# the fixtures the stand-ins print, and the stand-ins themselves. CALLS is the log they share:
# one line per call, the tool's name, then its arguments, each after one space.
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  ROOT="$SB/rootfs"; OUTDIR="$SB/out"; ADV="$SB/advisories"; FIX="$SB/fixtures"
  mkdir -p "$ROOT" "$OUTDIR" "$ADV" "$FIX" "$SB/bin"
  CALLS="$SB/calls"; : > "$CALLS"
  # What govulncheck -mode=extract prints: the header, then the body (the shape of the samples).
  printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' \
    '{"path":"example.com/app","main":{"Path":"example.com/app","Version":"(devel)","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"goVersion":"go1.25.9","goos":"linux","goarch":"amd64","modules":[{"Path":"golang.org/x/net","Version":"v0.62.0","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null}],"pkgSymbols":[{"pkg":"main","name":"main"},{"pkg":"golang.org/x/net/idna","name":"ToASCII"}]}' \
    > "$FIX/extract.json"
  # What govulncheck -mode=binary -format json prints for it: a scan that found nothing.
  printf '%s\n' '{"config":{"protocol_version":"v1.0.0","scanner_name":"govulncheck","scanner_version":"v1.6.0","db":"file:///db1","db_last_modified":"2026-12-15T00:00:00Z","scan_level":"symbol","scan_mode":"binary"}}' \
    '{"progress":{"message":"Scanning your binary for known vulnerabilities..."}}' \
    > "$FIX/scan.json"
  standin go <<'SH'
# go version -m <file>: the build information of a Go binary.
if [ "$1" = version ] && [ "$2" = -m ]; then
  printf '%s: go1.25.9\n\tpath\texample.com/app\n\tmod\texample.com/app\t(devel)\t\n' "$3"
  exit 0
fi
exit 2
SH
  standin readelf <<'SH'
# The section headers and the symbol table of a binary that keeps its symbol table, go:func.*
# among its symbols: printed whatever readelf is asked, so the script may ask for either.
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
    printf 'CALLS=%q FIX=%q\n' "$CALLS" "$FIX"
    printf '{ printf %%s %q; printf " %%s" "$@"; printf "\\n"; } >> "$CALLS"\n' "$1"
    cat
  } > "$SB/bin/$1"
  chmod +x "$SB/bin/$1"
}

# elf: a file at $1 that starts with the ELF magic, which is all go-candidates.sh reads.
elf() { # path
  mkdir -p "$(dirname "$1")"
  { printf '\177ELF'; head -c 200 /dev/zero; } > "$1"
}

# run: the scan on the sandbox's rootfs and output directory and the databases given, the
# stand-ins first on PATH; stdout in OUT, stderr in ERR, the exit code in RC.
run() { # database...
  OUT=$(PATH="$SB/bin:$PATH" ADVISORIES="$ADV" "$SCAN" "$ROOT" "$OUTDIR" "$@" 2>"$SB/.stderr"); RC=$?
  ERR=$(cat "$SB/.stderr")
}

# called: true when CALLS holds exactly the line given.
called() { grep -qFx -- "$1" "$CALLS"; }

# 1: a binary that keeps its symbol table is read as it is (FR-2). usr/bin/app, which go version -m
# reads and whose sections include .symtab; one database. extract.json is govulncheck's extract of
# the file in the rootfs itself, scan.json its scan of that extract against the database. Nothing
# needs giving back, so neither gofunc-address nor objcopy is called.
name="a binary with .symtab: extract.json from govulncheck -mode=extract on the file itself, scan.json from -mode=binary on that extract, no gofunc-address, no objcopy"
fresh
elf "$ROOT/usr/bin/app"
run file:///db1
dir="$OUTDIR/usr_bin_app"
want_extract="govulncheck -mode=extract $ROOT/usr/bin/app"
want_scan="govulncheck -mode=binary -db file:///db1 -format json $dir/extract.json"
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! called "$want_extract"; then fail "$name" "no call: $want_extract" "--- calls:" "$(cat "$CALLS")"
elif ! called "$want_scan"; then fail "$name" "no call: $want_scan" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$FIX/extract.json" "$dir/extract.json"; then fail "$name" "$dir/extract.json is not there or is not what govulncheck -mode=extract printed" "$(ls -la "$dir" 2>&1)"
elif ! cmp -s "$FIX/scan.json" "$dir/scan.json"; then fail "$name" "$dir/scan.json is not there or is not what govulncheck -mode=binary printed" "$(ls -la "$dir" 2>&1)"
elif grep -qE '^(gofunc-address|objcopy)( |$)' "$CALLS"; then fail "$name" "gofunc-address or objcopy called for a binary that keeps .symtab" "--- calls:" "$(cat "$CALLS")"
else pass "$name"; fi

# 2: a stripped binary gets its symbol back on a copy (FR-2). usr/local/bin/webhook, whose sections
# hold no .symtab, as a Go binary built with -s has none; gofunc-address prints 0x36707e0, the
# address of go:func.* in its module record. objcopy adds the symbol at that address to a copy
# outside the rootfs, and govulncheck reads the copy, never the file in the rootfs: without
# go:func.* it would read no function at all. The objcopy stand-in writes its output as the input
# plus a line, so a copy written over the rootfs file would show as a changed file.
name="a stripped binary: gofunc-address on the rootfs file, objcopy --add-symbol go:func.*=0x36707e0,global onto a copy outside the rootfs, govulncheck on the copy, the rootfs file unchanged"
fresh
standin readelf <<'SH'
# The section headers of a binary built with -s: no .symtab, no .strtab.
cat <<'OUT'
There are 4 section headers, starting at offset 0x2000:

Section Headers:
  [Nr] Name              Type            Address          Off    Size   ES Flg Lk Inf Al
  [ 0]                   NULL            0000000000000000 000000 000000 00      0   0  0
  [ 1] .text             PROGBITS        0000000000401000 001000 000800 00  AX  0   0 32
  [ 2] .gopclntab        PROGBITS        0000000000402000 001800 000400 00   A  0   0 32
  [ 3] .go.buildinfo     PROGBITS        0000000000403000 001c00 000100 00  WA  0   0 16
OUT
SH
standin gofunc-address <<'SH'
echo 0x36707e0
SH
standin objcopy <<'SH'
# objcopy ... <input> <output>: the output is the input with one line added.
in=${@: -2:1}; out=${@: -1}
if [ ! "$in" -ef "$out" ]; then cp -- "$in" "$out"; fi
printf 'go:func.* added\n' >> "$out"
SH
bin="$ROOT/usr/local/bin/webhook"
elf "$bin"
cp "$bin" "$SB/webhook.before"
run file:///db1
dir="$OUTDIR/usr_local_bin_webhook"
prefix="objcopy --add-symbol go:func.*=0x36707e0,global $bin "
objl=$(grep -F -- "$prefix" "$CALLS")
copy=${objl#"$prefix"}
at_obj=$(grep -nF -- "$prefix" "$CALLS" | head -n1 | cut -d: -f1)
at_ext=$(grep -nFx -- "govulncheck -mode=extract $copy" "$CALLS" | head -n1 | cut -d: -f1)
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! called "gofunc-address $bin"; then fail "$name" "no call: gofunc-address $bin" "--- calls:" "$(cat "$CALLS")"
elif [ "$(grep -c '^objcopy ' "$CALLS")" -ne 1 ] || [ -z "$objl" ]; then fail "$name" "not exactly one call: $prefix<copy>" "--- calls:" "$(cat "$CALLS")"
elif [ -z "$copy" ] || [[ "$copy" == *" "* ]]; then fail "$name" "the objcopy call does not end with one path, the copy" "$objl"
elif [[ "$copy" == "$ROOT" || "$copy" == "$ROOT"/* ]]; then fail "$name" "the copy $copy is inside the rootfs" "$objl"
elif [ -z "$at_ext" ]; then fail "$name" "no call: govulncheck -mode=extract $copy" "--- calls:" "$(cat "$CALLS")"
elif [ "$at_ext" -le "$at_obj" ]; then fail "$name" "govulncheck -mode=extract runs on the copy before objcopy has written it" "--- calls:" "$(cat "$CALLS")"
elif grep -E '^govulncheck ' "$CALLS" | grep -qF -- "$bin"; then fail "$name" "govulncheck is run on the rootfs file" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$SB/webhook.before" "$bin"; then fail "$name" "the rootfs file $bin changed"
elif ! called "govulncheck -mode=binary -db file:///db1 -format json $dir/extract.json"; then fail "$name" "no call: govulncheck -mode=binary -db file:///db1 -format json $dir/extract.json" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$FIX/extract.json" "$dir/extract.json"; then fail "$name" "$dir/extract.json is not there or is not what govulncheck -mode=extract printed" "$(ls -la "$dir" 2>&1)"
elif ! cmp -s "$FIX/scan.json" "$dir/scan.json"; then fail "$name" "$dir/scan.json is not there or is not what govulncheck -mode=binary printed" "$(ls -la "$dir" 2>&1)"
else pass "$name"; fi

# 3: a binary gofunc-address refuses is written as refused and read no further (FR-3, Req 6.16).
# Two stripped binaries. For usr/bin/alpha, gofunc-address exits 1 with the line it prints for a Go
# release it does not know; usr/local/bin/webhook is read as in case 2. alpha's directory holds
# refused, the reason without gofunc-address's "gofunc-address: <path>: " in front, and no extract
# or scan: govulncheck's fallback on a binary without go:func.* prints every function as found, so
# it must not run on it. One refusal stops nothing else: webhook is read, and the exit is 0.
name="gofunc-address refuses one of two stripped binaries: refused holds its reason, no objcopy, no govulncheck, no extract or scan for it; the other read as usual; exit 0"
fresh
standin readelf <<'SH'
# The section headers of a binary built with -s: no .symtab, no .strtab.
cat <<'OUT'
There are 4 section headers, starting at offset 0x2000:

Section Headers:
  [Nr] Name              Type            Address          Off    Size   ES Flg Lk Inf Al
  [ 0]                   NULL            0000000000000000 000000 000000 00      0   0  0
  [ 1] .text             PROGBITS        0000000000401000 001000 000800 00  AX  0   0 32
  [ 2] .gopclntab        PROGBITS        0000000000402000 001800 000400 00   A  0   0 32
  [ 3] .go.buildinfo     PROGBITS        0000000000403000 001c00 000100 00  WA  0   0 16
OUT
SH
standin gofunc-address <<'SH'
# Refuses usr/bin/alpha as gofunc-address refuses a Go release it does not know; reads the rest.
case "$1" in
  */usr/bin/alpha)
    printf 'gofunc-address: %s: built by "go1.28.0": this command does not know the module record of that Go release for EM_X86_64\n' "$1" >&2
    exit 1 ;;
esac
echo 0x36707e0
SH
standin objcopy <<'SH'
# objcopy ... <input> <output>: the output is the input with one line added.
in=${@: -2:1}; out=${@: -1}
if [ ! "$in" -ef "$out" ]; then cp -- "$in" "$out"; fi
printf 'go:func.* added\n' >> "$out"
SH
alpha="$ROOT/usr/bin/alpha"; webhook="$ROOT/usr/local/bin/webhook"
elf "$alpha"; elf "$webhook"
run file:///db1
adir="$OUTDIR/usr_bin_alpha"; wdir="$OUTDIR/usr_local_bin_webhook"
reason='built by "go1.28.0": this command does not know the module record of that Go release for EM_X86_64'
read_alpha=$(grep -E '^(objcopy|govulncheck) ' "$CALLS" | grep -F -e "$alpha" -e "$adir")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! called "gofunc-address $alpha"; then fail "$name" "no call: gofunc-address $alpha" "--- calls:" "$(cat "$CALLS")"
elif [ ! -f "$adir/refused" ]; then fail "$name" "no file $adir/refused" "$(ls -la "$adir" 2>&1)"
elif [ "$(cat "$adir/refused")" != "$reason" ]; then fail "$name" "$adir/refused does not hold exactly: $reason" "--- it holds:" "$(cat "$adir/refused")"
elif [ -e "$adir/extract.json" ] || [ -e "$adir/scan.json" ]; then fail "$name" "$adir holds an extract or a scan of a refused binary" "$(ls -la "$adir" 2>&1)"
elif [ -n "$read_alpha" ]; then fail "$name" "objcopy or govulncheck called for the refused binary" "$read_alpha"
elif ! called "gofunc-address $webhook"; then fail "$name" "no call: gofunc-address $webhook" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qF -- "objcopy --add-symbol go:func.*=0x36707e0,global $webhook " "$CALLS"; then fail "$name" "no objcopy call for $webhook" "--- calls:" "$(cat "$CALLS")"
elif ! called "govulncheck -mode=binary -db file:///db1 -format json $wdir/extract.json"; then fail "$name" "no call: govulncheck -mode=binary -db file:///db1 -format json $wdir/extract.json" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$FIX/extract.json" "$wdir/extract.json" || ! cmp -s "$FIX/scan.json" "$wdir/scan.json"; then fail "$name" "$wdir does not hold the extract and scan govulncheck printed" "$(ls -la "$wdir" 2>&1)"
elif [ -e "$wdir/refused" ]; then fail "$name" "$wdir holds refused, where gofunc-address read it" "$(cat "$wdir/refused")"
else pass "$name"; fi

# 4: gofunc-address runs under a time limit (FR-3, Req 6.16). Phase 2's review: a crafted file can
# keep Go's ELF reader busy for long, and the step must not hang on it. The limit is a value named
# in the script; GOFUNC_ADDRESS_SECONDS overrides it, here to 1. The stand-in waits 5 s, then prints
# an address; it waits in one process (read with a timeout on a FIFO nobody writes), so stopping
# it leaves no child holding its output open. The binary is refused with a reason that names the
# limit of 1 s, gets no objcopy and no govulncheck, and the run ends well before the 5 s are up.
name="gofunc-address over its time limit (GOFUNC_ADDRESS_SECONDS=1): refused naming the limit of 1 s, no objcopy, no govulncheck, the run well under 5 s, exit 0"
fresh
standin readelf <<'SH'
# The section headers of a binary built with -s: no .symtab, no .strtab.
cat <<'OUT'
There are 4 section headers, starting at offset 0x2000:

Section Headers:
  [Nr] Name              Type            Address          Off    Size   ES Flg Lk Inf Al
  [ 0]                   NULL            0000000000000000 000000 000000 00      0   0  0
  [ 1] .text             PROGBITS        0000000000401000 001000 000800 00  AX  0   0 32
  [ 2] .gopclntab        PROGBITS        0000000000402000 001800 000400 00   A  0   0 32
  [ 3] .go.buildinfo     PROGBITS        0000000000403000 001c00 000100 00  WA  0   0 16
OUT
SH
mkfifo "$FIX/never"
standin gofunc-address <<'SH'
# Busy for 5 s, then the address: nothing is ever written to the FIFO, so read waits out its -t.
read -r -t 5 _ <>"$FIX/never"
echo 0x36707e0
SH
bin="$ROOT/usr/local/bin/webhook"
elf "$bin"
export GOFUNC_ADDRESS_SECONDS=1
t0=$(date -u +%s%N)
run file:///db1
t1=$(date -u +%s%N)
unset GOFUNC_ADDRESS_SECONDS
ms=$(( (t1 - t0) / 1000000 ))
dir="$OUTDIR/usr_local_bin_webhook"
read_bin=$(grep -E '^(objcopy|govulncheck) ' "$CALLS" | grep -F -e "$bin" -e "$dir")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! called "gofunc-address $bin"; then fail "$name" "no call: gofunc-address $bin" "--- calls:" "$(cat "$CALLS")"
elif [ "$ms" -ge 4000 ]; then fail "$name" "the run took $ms ms, wanted well under the stand-in's 5 s: nothing stopped gofunc-address at 1 s" "--- calls:" "$(cat "$CALLS")" "--- $dir:" "$(ls -la "$dir" 2>&1)"
elif [ ! -f "$dir/refused" ]; then fail "$name" "no file $dir/refused" "$(ls -la "$dir" 2>&1)"
elif ! grep -qi 'limit' "$dir/refused" || ! grep -qE '(^|[^0-9])1 (s|second)' "$dir/refused"; then fail "$name" "$dir/refused does not name the limit of 1 s" "--- it holds:" "$(cat "$dir/refused")"
elif [ -e "$dir/extract.json" ] || [ -e "$dir/scan.json" ]; then fail "$name" "$dir holds an extract or a scan of a refused binary" "$(ls -la "$dir" 2>&1)"
elif [ -n "$read_bin" ]; then fail "$name" "objcopy or govulncheck called for the refused binary" "$read_bin"
else pass "$name"; fi

# 5: gofunc-address runs under a limit of virtual memory (FR-3). Phase 2's review: a crafted file can
# make Go's ELF reader unpack gigabytes. The limit is a value named in the script;
# GOFUNC_ADDRESS_MEGABYTES overrides it, here to 512, which ulimit -v counts as 524288 kilobytes.
# The stand-ins log the limit they run under: gofunc-address must run under it, and govulncheck,
# which needs far more on a large binary, must not. The binary is then read as usual.
name="gofunc-address under a memory limit (GOFUNC_ADDRESS_MEGABYTES=512): it runs with ulimit -v 524288, govulncheck without it, the binary read as usual"
fresh
standin readelf <<'SH'
# The section headers of a binary built with -s: no .symtab, no .strtab.
cat <<'OUT'
There are 4 section headers, starting at offset 0x2000:

Section Headers:
  [Nr] Name              Type            Address          Off    Size   ES Flg Lk Inf Al
  [ 0]                   NULL            0000000000000000 000000 000000 00      0   0  0
  [ 1] .text             PROGBITS        0000000000401000 001000 000800 00  AX  0   0 32
  [ 2] .gopclntab        PROGBITS        0000000000402000 001800 000400 00   A  0   0 32
  [ 3] .go.buildinfo     PROGBITS        0000000000403000 001c00 000100 00  WA  0   0 16
OUT
SH
standin gofunc-address <<'SH'
echo "ulimit-v=$(ulimit -v)" >> "$CALLS"
echo 0x36707e0
SH
standin objcopy <<'SH'
# objcopy ... <input> <output>: the output is the input with one line added.
in=${@: -2:1}; out=${@: -1}
if [ ! "$in" -ef "$out" ]; then cp -- "$in" "$out"; fi
printf 'go:func.* added\n' >> "$out"
SH
standin govulncheck <<'SH'
echo "govulncheck-ulimit-v=$(ulimit -v)" >> "$CALLS"
for a in "$@"; do
  case "$a" in
    -mode=extract) cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary) cat "$FIX/scan.json"; exit 0 ;;
  esac
done
exit 2
SH
bin="$ROOT/usr/local/bin/webhook"
elf "$bin"
own=$(ulimit -v)
export GOFUNC_ADDRESS_MEGABYTES=512
run file:///db1
unset GOFUNC_ADDRESS_MEGABYTES
dir="$OUTDIR/usr_local_bin_webhook"
other=$(grep '^govulncheck-ulimit-v=' "$CALLS" | grep -vFx -- "govulncheck-ulimit-v=$own")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! called "gofunc-address $bin"; then fail "$name" "no call: gofunc-address $bin" "--- calls:" "$(cat "$CALLS")"
elif ! called "ulimit-v=524288"; then fail "$name" "gofunc-address did not run under ulimit -v 524288" "--- calls:" "$(cat "$CALLS")"
elif ! grep -q '^govulncheck-ulimit-v=' "$CALLS"; then fail "$name" "govulncheck was not run" "--- calls:" "$(cat "$CALLS")"
elif [ -n "$other" ]; then fail "$name" "govulncheck ran under a memory limit, where the suite has ulimit -v $own" "$other"
elif [ -e "$dir/refused" ]; then fail "$name" "$dir holds refused" "$(cat "$dir/refused")"
elif ! grep -qF -- "objcopy --add-symbol go:func.*=0x36707e0,global $bin " "$CALLS"; then fail "$name" "no objcopy call for $bin" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$FIX/extract.json" "$dir/extract.json" || ! cmp -s "$FIX/scan.json" "$dir/scan.json"; then fail "$name" "$dir does not hold the extract and scan govulncheck printed" "$(ls -la "$dir" 2>&1)"
else pass "$name"; fi

# 6: the hand-written entries are checked at the module version the binary carries (FR-5, Req 6.69).
# A name the step cannot find in that version's source would read as absent in govulncheck without
# a word, so such an entry is written to unverified and the report says not measured. ADVISORIES
# holds openfga's x_DHC-2026-137181 and, made up for this case, x_DHC-2026-000001 for a module the
# binary does not carry. The extract lists github.com/openfga/openfga at v1.19.0. advisory-functions
# is called once, -version v1.19.0 on openfga's entry, never on the other; it exits 1 with the line
# it prints for a name missing at that version, and unverified holds the entry's id, a tab and that
# line without advisory-functions' "advisory-functions: <id>: " in front. The binary is read as
# usual, and the exit is 0.
name="an entry for a module the binary carries: advisory-functions -version v1.19.0 on it alone, its refusal written to unverified as <id><TAB><reason>, exit 0"
fresh
printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' \
  '{"path":"github.com/grafana/grafana/pkg/cmd/grafana","main":{"Path":"github.com/grafana/grafana","Version":"(devel)","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"goVersion":"go1.25.9","goos":"linux","goarch":"amd64","modules":[{"Path":"github.com/openfga/openfga","Version":"v1.19.0","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},{"Path":"golang.org/x/net","Version":"v0.62.0","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null}],"pkgSymbols":[{"pkg":"github.com/openfga/openfga/internal/graph","name":"NewLocalChecker"}]}' \
  > "$FIX/extract.json"
printf '%s\n' '{"schema_version":"1.3.1","id":"x_DHC-2026-137181","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"],"summary":"OpenFGA: request timeouts can grant unauthorized access; the functions its fix changes","affected":[{"package":{"name":"github.com/openfga/openfga","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.10.3"},{"fixed":"1.23.0"}]}],"ecosystem_specific":{"imports":[{"path":"github.com/openfga/openfga/internal/graph","symbols":["union"]}]},"database_specific":{"functions_read_at":"v1.18.3"}}],"references":[{"type":"FIX","url":"https://github.com/openfga/openfga/commit/9b420733fc2ef7607e3287405ebaad144c90775e"}]}' \
  > "$ADV/x_DHC-2026-137181.json"
printf '%s\n' '{"schema_version":"1.3.1","id":"x_DHC-2026-000001","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: an entry for a module the binary does not carry","affected":[{"package":{"name":"example.com/not-in-this-binary","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.0.0"}]}],"ecosystem_specific":{"imports":[{"path":"example.com/not-in-this-binary/pkg","symbols":["F"]}]},"database_specific":{"functions_read_at":"v0.9.0"}}],"references":[{"type":"FIX","url":"https://example.com/fix"}]}' \
  > "$ADV/x_DHC-2026-000001.json"
standin advisory-functions <<'SH'
# Refuses openfga's entry at v1.19.0 as advisory-functions refuses a name missing at that version.
case "$*" in
  "-version v1.19.0 "*/x_DHC-2026-137181.json)
    echo 'advisory-functions: x_DHC-2026-137181: github.com/openfga/openfga/internal/graph has no function union at github.com/openfga/openfga@v1.19.0 (Req 6.69)' >&2
    exit 1 ;;
esac
echo "$*: checked"
SH
bin="$ROOT/usr/share/grafana/bin/grafana"
elf "$bin"
run file:///db1
dir="$OUTDIR/usr_share_grafana_bin_grafana"
want_call="advisory-functions -version v1.19.0 $ADV/x_DHC-2026-137181.json"
want_line="x_DHC-2026-137181"$'\t'"github.com/openfga/openfga/internal/graph has no function union at github.com/openfga/openfga@v1.19.0 (Req 6.69)"
n_af=$(grep -c '^advisory-functions ' "$CALLS")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif grep -q '^advisory-functions .*x_DHC-2026-000001' "$CALLS"; then fail "$name" "advisory-functions called on the entry for a module the binary does not carry" "--- calls:" "$(cat "$CALLS")"
elif [ "$n_af" -ne 1 ]; then fail "$name" "advisory-functions called $n_af time(s), wanted once" "--- calls:" "$(cat "$CALLS")"
elif ! called "$want_call"; then fail "$name" "no call: $want_call" "--- calls:" "$(cat "$CALLS")"
elif [ ! -f "$dir/unverified" ]; then fail "$name" "no file $dir/unverified" "$(ls -la "$dir" 2>&1)"
elif [ "$(cat "$dir/unverified")" != "$want_line" ]; then fail "$name" "$dir/unverified does not hold exactly the one line: $want_line" "--- it holds:" "$(cat -A "$dir/unverified")"
elif [ -e "$dir/refused" ]; then fail "$name" "$dir holds refused" "$(cat "$dir/refused")"
elif ! cmp -s "$FIX/extract.json" "$dir/extract.json" || ! cmp -s "$FIX/scan.json" "$dir/scan.json"; then fail "$name" "$dir does not hold the extract and scan govulncheck printed" "$(ls -la "$dir" 2>&1)"
else pass "$name"; fi

# 7: govulncheck fails on one binary (FR-3): the scan goes on and says so. Two binaries that keep
# .symtab. For usr/bin/alpha, govulncheck -mode=extract exits 1, prints nothing on stdout and
# "govulncheck: boom" on stderr; usr/bin/beta is read as usual. An empty or partial extract.json or
# scan.json left in alpha's directory would read as a result, so none is left; it is not refused
# either, since nothing said the binary cannot be read precisely: the tool broke. One stderr line
# names alpha and govulncheck's reason, beta is read, and the exit is 1 at the end.
name="govulncheck -mode=extract fails on one of two binaries: one stderr line names it and the reason, no extract or scan left for it, the other read as usual, exit 1"
fresh
standin govulncheck <<'SH'
for a in "$@"; do
  case "$a" in
    -mode=extract)
      case "${@: -1}" in
        */usr/bin/alpha) echo 'govulncheck: boom' >&2; exit 1 ;;
      esac
      cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary) cat "$FIX/scan.json"; exit 0 ;;
  esac
done
exit 2
SH
alpha="$ROOT/usr/bin/alpha"; beta="$ROOT/usr/bin/beta"
elf "$alpha"; elf "$beta"
run file:///db1
adir="$OUTDIR/usr_bin_alpha"; bdir="$OUTDIR/usr_bin_beta"
named=$(grep -F -- "usr/bin/alpha" <<<"$ERR" | grep -F -- "boom")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif ! called "govulncheck -mode=extract $beta"; then fail "$name" "the scan stopped: no call: govulncheck -mode=extract $beta" "--- calls:" "$(cat "$CALLS")" "--- stderr:" "$ERR"
elif ! called "govulncheck -mode=binary -db file:///db1 -format json $bdir/extract.json"; then fail "$name" "no call: govulncheck -mode=binary -db file:///db1 -format json $bdir/extract.json" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$FIX/extract.json" "$bdir/extract.json" || ! cmp -s "$FIX/scan.json" "$bdir/scan.json"; then fail "$name" "$bdir does not hold the extract and scan govulncheck printed" "$(ls -la "$bdir" 2>&1)"
elif [ -e "$adir/extract.json" ] || [ -e "$adir/scan.json" ]; then fail "$name" "$adir holds an extract or a scan, where govulncheck produced nothing" "$(ls -la "$adir" 2>&1)"
elif grep -E '^govulncheck .*-mode=binary' "$CALLS" | grep -qF -- "$adir"; then fail "$name" "govulncheck -mode=binary run on alpha's failed extract" "--- calls:" "$(cat "$CALLS")"
elif [ -e "$adir/refused" ]; then fail "$name" "$adir holds refused, where the tool broke" "$(cat "$adir/refused")"
elif [ "$(grep -c . <<<"$named")" -ne 1 ]; then fail "$name" "not exactly one stderr line names usr/bin/alpha and govulncheck's reason, boom" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 8: the counts the evidence gate reads (FR-3, Req 6.13), as the last three lines of stdout, in the
# key=value form a step appends to GITHUB_OUTPUT: go_binaries, refused, broken. The rootfs holds an
# ELF file that is no Go program (go version -m fails on usr/lib/libc.so.6), a Go binary that keeps
# .symtab (usr/bin/server), a stripped one gofunc-address refuses (usr/bin/legacy) and one whose
# extract fails (usr/bin/worker). Three Go binaries, one refused, one broken; the C library is no
# Go binary and is counted nowhere. A broken binary makes the exit 1.
name="the counts: last three lines go_binaries=3, refused=1, broken=1 for one non-Go ELF file, one Go binary read, one refused, one broken; exit 1"
fresh
standin go <<'SH'
# go version -m <file>: the build information of a Go binary; none for the C library.
if [ "$1" = version ] && [ "$2" = -m ]; then
  case "$3" in
    */usr/lib/libc.so.6) echo "$3: could not read Go build info from $3: not a Go executable" >&2; exit 1 ;;
  esac
  printf '%s: go1.25.9\n\tpath\texample.com/app\n\tmod\texample.com/app\t(devel)\t\n' "$3"
  exit 0
fi
exit 2
SH
standin readelf <<'SH'
# usr/bin/legacy is built with -s: no .symtab. The others keep it.
symtab='  [ 3] .symtab           SYMTAB          0000000000000000 001c00 000300 18      4  10  8'
symbols='
Symbol table '\''.symtab'\'' contains 4 entries:
   Num:    Value          Size Type    Bind   Vis      Ndx Name
     0: 0000000000000000     0 NOTYPE  LOCAL  DEFAULT  UND 
     1: 0000000000401000    64 FUNC    GLOBAL DEFAULT    1 main.main
     2: 00000000004a2000     0 OBJECT  GLOBAL DEFAULT    2 go:func.*
     3: 0000000000402000     0 OBJECT  GLOBAL DEFAULT    2 runtime.firstmoduledata'
case "${@: -1}" in */usr/bin/legacy) symtab=''; symbols='' ;; esac
cat <<OUT
There are 4 section headers, starting at offset 0x2000:

Section Headers:
  [Nr] Name              Type            Address          Off    Size   ES Flg Lk Inf Al
  [ 0]                   NULL            0000000000000000 000000 000000 00      0   0  0
  [ 1] .text             PROGBITS        0000000000401000 001000 000800 00  AX  0   0 32
  [ 2] .gopclntab        PROGBITS        0000000000402000 001800 000400 00   A  0   0 32
$symtab
$symbols
OUT
SH
standin gofunc-address <<'SH'
printf 'gofunc-address: %s: built by "go1.28.0": this command does not know the module record of that Go release for EM_X86_64\n' "$1" >&2
exit 1
SH
standin govulncheck <<'SH'
for a in "$@"; do
  case "$a" in
    -mode=extract)
      case "${@: -1}" in
        */usr/bin/worker) echo 'govulncheck: boom' >&2; exit 1 ;;
      esac
      cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary) cat "$FIX/scan.json"; exit 0 ;;
  esac
done
exit 2
SH
elf "$ROOT/usr/lib/libc.so.6"; elf "$ROOT/usr/bin/server"; elf "$ROOT/usr/bin/legacy"; elf "$ROOT/usr/bin/worker"
run file:///db1
want=$(printf '%s\n' go_binaries=3 refused=1 broken=1)
last=$(tail -n 3 <<<"$OUT")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$last" != "$want" ]; then fail "$name" "the last three lines of stdout are not go_binaries=3, refused=1, broken=1" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 9: the ELF files could not all be listed (FR-3, Req 6.13). go-candidates.sh exits 1 when it cannot
# read a file, after printing the ELF files it could read; a Go binary may hide in the file it could
# not read, so the evidence is incomplete and must say so. The rootfs holds a readable Go binary,
# usr/bin/server, and a file of mode 000, usr/share/locked. The readable binary is read; a fourth
# line listed=false comes among the last lines beside the three counts, still printed; one ::error::
# line says the ELF files could not all be listed; the exit is 1. Skipped where a mode-000 file can
# be read all the same (root), since the case would then show nothing.
name="the ELF files could not all be listed: the readable binary read, listed=false among the last lines with the counts, one ::error:: line, exit 1"
fresh
elf "$ROOT/usr/bin/server"
mkdir -p "$ROOT/usr/share"; printf 'unreadable\n' > "$ROOT/usr/share/locked"; chmod 000 "$ROOT/usr/share/locked"
if [ -r "$ROOT/usr/share/locked" ]; then
  echo "skip $name: a mode-000 file is readable all the same here (root?), so the case would show nothing"
else
  run file:///db1
  chmod 600 "$ROOT/usr/share/locked"
  dir="$OUTDIR/usr_bin_server"
  want=$(printf '%s\n' broken=0 go_binaries=1 listed=false refused=0)
  last=$(tail -n 4 <<<"$OUT" | LC_ALL=C sort)
  nerr=$(grep '^::error::' <<<"$ERR" | grep -cF -- "could not all be listed")
  if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
  elif ! called "govulncheck -mode=extract $ROOT/usr/bin/server"; then fail "$name" "the readable binary was not read: no call: govulncheck -mode=extract $ROOT/usr/bin/server" "--- stdout:" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
  elif ! cmp -s "$FIX/extract.json" "$dir/extract.json" || ! cmp -s "$FIX/scan.json" "$dir/scan.json"; then fail "$name" "$dir does not hold the extract and scan govulncheck printed" "$(ls -la "$dir" 2>&1)"
  elif [ "$last" != "$want" ]; then fail "$name" "the last four lines of stdout are not go_binaries=1, refused=0, broken=0 and listed=false" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
  elif [ "$nerr" -ne 1 ]; then fail "$name" "$nerr ::error:: line(s) say the ELF files could not all be listed, wanted 1" "--- stderr:" "$ERR"
  elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
  else pass "$name"; fi
fi

# 10: fewer than three arguments is a usage error. Without a database there is nothing to scan
# against, and a scan that ran against none would read as a binary nothing affects. So with no
# argument, with the rootfs alone, and with the rootfs and the output directory but no database:
# exit 2, a usage line on stderr naming "<rootfs> <output directory> <database>...", nothing on
# stdout, no tool called, nothing written. The rootfs holds a Go binary, so a call would show.
name="fewer than three arguments (none; rootfs; rootfs and output directory): exit 2, a usage line on stderr, nothing on stdout, no tool called, nothing written"
fresh
elf "$ROOT/usr/bin/app"
problems=()
for n in 0 1 2; do
  args=("$ROOT" "$OUTDIR"); args=("${args[@]:0:$n}")
  : > "$CALLS"
  OUT=$(PATH="$SB/bin:$PATH" ADVISORIES="$ADV" "$SCAN" ${args[@]+"${args[@]}"} 2>"$SB/.stderr"); RC=$?
  ERR=$(cat "$SB/.stderr")
  if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then problems+=("$n argument(s): exit=$RC: $SCAN is missing or cannot be run")
  elif [ "$RC" -ne 2 ]; then problems+=("$n argument(s): exit=$RC, wanted 2")
  elif [ -n "$OUT" ]; then problems+=("$n argument(s): stdout is not empty: $OUT")
  elif ! grep -i -- "usage" <<<"$ERR" | grep -qF -- "<rootfs> <output directory> <database>..."; then problems+=("$n argument(s): no stderr line gives the usage with <rootfs> <output directory> <database>...: $ERR")
  elif [ -s "$CALLS" ]; then problems+=("$n argument(s): a tool was called: $(tr '\n' ';' < "$CALLS")")
  elif [ -n "$(ls -A "$OUTDIR")" ]; then problems+=("$n argument(s): the output directory is not empty: $(ls -A "$OUTDIR" | tr '\n' ' ')")
  fi
done
if [ "${#problems[@]}" -gt 0 ]; then fail "$name" "${problems[@]}"; else pass "$name"; fi

# 11: no failing step ends the scan before the counts (FR-3, Req 6.13): without them the evidence
# gate reads nothing. Two binaries that keep .symtab; for usr/bin/alpha, readelf exits 1 with
# "readelf: Error: bad file". Its sections are then unknown, so it is neither read as it is nor
# taken for stripped: no gofunc-address, objcopy or govulncheck names it. One ::error:: line names
# alpha and readelf's reason, alpha counts as broken, usr/bin/beta is read as usual, the counts are
# printed (go_binaries=2, broken=1), and the exit is 1.
name="readelf fails on one of two binaries: one ::error:: line names it and the reason, it counts as broken and is read no further, the other read as usual, the counts printed, exit 1"
fresh
standin readelf <<'SH'
case "${@: -1}" in
  */usr/bin/alpha) echo 'readelf: Error: bad file' >&2; exit 1 ;;
esac
# The section headers and the symbol table of a binary that keeps its symbol table, go:func.*
# among its symbols, whatever readelf is asked.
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
alpha="$ROOT/usr/bin/alpha"; beta="$ROOT/usr/bin/beta"
elf "$alpha"; elf "$beta"
run file:///db1
bdir="$OUTDIR/usr_bin_beta"
nerr=$(grep '^::error::' <<<"$ERR" | grep -F -- "usr/bin/alpha" | grep -cF -- "bad file")
last=$(tail -n 4 <<<"$OUT")
read_alpha=$(grep -E '^(gofunc-address|objcopy|govulncheck) ' "$CALLS" | grep -F -- "$alpha")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif ! called "govulncheck -mode=extract $beta"; then fail "$name" "the scan stopped: no call: govulncheck -mode=extract $beta" "--- stdout:" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$FIX/extract.json" "$bdir/extract.json" || ! cmp -s "$FIX/scan.json" "$bdir/scan.json"; then fail "$name" "$bdir does not hold the extract and scan govulncheck printed" "$(ls -la "$bdir" 2>&1)"
elif [ -n "$read_alpha" ]; then fail "$name" "alpha, whose sections are unknown, was read further" "$read_alpha"
elif [ "$nerr" -ne 1 ]; then fail "$name" "$nerr ::error:: line(s) name usr/bin/alpha and readelf's reason, wanted 1" "--- stderr:" "$ERR"
elif ! grep -qFx -- "go_binaries=2" <<<"$last" || ! grep -qFx -- "broken=1" <<<"$last"; then fail "$name" "the last lines of stdout do not hold go_binaries=2 and broken=1" "--- stdout:" "$OUT"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 12: two labels that map to the same directory name. usr/bin/a_b and usr/bin_a/b both turn into
# usr_bin_a_b once "/" becomes "_", so the second binary's files would overwrite the first's and the
# report would read one binary's answers under the other's name. Each gets a directory of its own,
# any free name, and <out>/binaries.tsv says which: one line per Go binary, <label><TAB><directory
# name>, which the step reads to call the report. govulncheck's stand-in writes the binary's path
# into the extract and the scan names the extract it read, so each directory shows whose it is.
name="usr/bin/a_b and usr/bin_a/b, one directory name: two distinct directories, each with its own binary's files, binaries.tsv naming which"
fresh
standin govulncheck <<'SH'
for a in "$@"; do
  case "$a" in
    -mode=extract)
      printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}'
      printf '{"path":"%s","goVersion":"go1.25.9","goos":"linux","goarch":"amd64","modules":[],"pkgSymbols":[{"pkg":"main","name":"main"}]}\n' "${@: -1}"
      exit 0 ;;
    -mode=binary)
      printf '{"progress":{"message":"scanned %s"}}\n' "$(jq -r 'select(has("path")) | .path' "${@: -1}")"
      exit 0 ;;
  esac
done
exit 2
SH
elf "$ROOT/usr/bin/a_b"; elf "$ROOT/usr/bin_a/b"
run file:///db1
tsv="$OUTDIR/binaries.tsv"
d1=$(awk -F'\t' '$1 == "usr/bin/a_b" { print $2 }' "$tsv" 2>/dev/null)
d2=$(awk -F'\t' '$1 == "usr/bin_a/b" { print $2 }' "$tsv" 2>/dev/null)
holds() { # directory name, binary path: its extract names the binary, its scan read that extract
  [ "$(jq -r 'select(has("path")) | .path' "$OUTDIR/$1/extract.json" 2>/dev/null)" = "$2" ] &&
    grep -qF -- "\"scanned $2\"" "$OUTDIR/$1/scan.json" 2>/dev/null
}
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif [ ! -f "$tsv" ]; then fail "$name" "no file $tsv" "$(ls -la "$OUTDIR" 2>&1)"
elif [ "$(grep -c . "$tsv")" -ne 2 ]; then fail "$name" "$tsv does not hold one line per Go binary, two" "$(cat -A "$tsv")"
elif [ -z "$d1" ] || [ -z "$d2" ]; then fail "$name" "$tsv has no line <label><TAB><directory name> for usr/bin/a_b or usr/bin_a/b" "$(cat -A "$tsv")"
elif [ "$d1" = "$d2" ]; then fail "$name" "both binaries are given the one directory $d1" "$(cat -A "$tsv")"
elif [[ "$d1" == */* || "$d2" == */* ]] || [ ! -d "$OUTDIR/$d1" ] || [ ! -d "$OUTDIR/$d2" ]; then fail "$name" "$tsv names something other than two directories in $OUTDIR: $d1, $d2" "$(ls -la "$OUTDIR" 2>&1)"
elif ! holds "$d1" "$ROOT/usr/bin/a_b"; then fail "$name" "$OUTDIR/$d1 does not hold the extract and scan of usr/bin/a_b" "$(cat "$OUTDIR/$d1/extract.json" "$OUTDIR/$d1/scan.json" 2>&1)"
elif ! holds "$d2" "$ROOT/usr/bin_a/b"; then fail "$name" "$OUTDIR/$d2 does not hold the extract and scan of usr/bin_a/b" "$(cat "$OUTDIR/$d2/extract.json" "$OUTDIR/$d2/scan.json" 2>&1)"
else pass "$name"; fi

# 13: a module replaced in go.mod is checked at the replacement's version (FR-5, Req 6.69). The
# extract's module record then carries Replace {Path, Version}, and govulncheck matches the
# replacement's version, so the names are checked there too. The record is grafana's own, taken
# as it is from the review run of 2026-12-15: github.com/coreos/go-systemd/v22 v22.7.0 replaced by
# the same path at v22.6.0. Made up for this case: x_DHC-2026-000002, an entry for that module.
# advisory-functions is called once, -version v22.6.0, never v22.7.0.
name="a replaced module (go-systemd v22.7.0 => v22.6.0): advisory-functions -version v22.6.0, the replacement's version, never v22.7.0"
fresh
printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' \
  '{"path":"github.com/grafana/grafana/pkg/cmd/grafana","main":{"Path":"github.com/grafana/grafana","Version":"(devel)","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"goVersion":"go1.25.9","goos":"linux","goarch":"amd64","modules":[{"Path":"github.com/coreos/go-systemd/v22","Version":"v22.7.0","Replace":{"Path":"github.com/coreos/go-systemd/v22","Version":"v22.6.0","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null}],"pkgSymbols":[{"pkg":"github.com/coreos/go-systemd/v22/journal","name":"Send"}]}' \
  > "$FIX/extract.json"
printf '%s\n' '{"schema_version":"1.3.1","id":"x_DHC-2026-000002","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","aliases":["CVE-2026-000002"],"summary":"Made up for this suite: an entry for a module that grafana replaces","details":"Made up for this suite","affected":[{"package":{"name":"github.com/coreos/go-systemd/v22","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"22.0.0"},{"fixed":"22.8.0"}]}],"ecosystem_specific":{"imports":[{"path":"github.com/coreos/go-systemd/v22/journal","symbols":["Send"]}]},"database_specific":{"functions_read_at":"v22.7.0"}}],"references":[{"type":"FIX","url":"https://example.com/fix"}]}' \
  > "$ADV/x_DHC-2026-000002.json"
bin="$ROOT/usr/share/grafana/bin/grafana"
elf "$bin"
run file:///db1
dir="$OUTDIR/usr_share_grafana_bin_grafana"
want_call="advisory-functions -version v22.6.0 $ADV/x_DHC-2026-000002.json"
n_af=$(grep -c '^advisory-functions ' "$CALLS")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif grep -q '^advisory-functions .*v22\.7\.0' "$CALLS"; then fail "$name" "advisory-functions called at v22.7.0, the version go.mod replaced" "--- calls:" "$(cat "$CALLS")"
elif [ "$n_af" -ne 1 ] || ! called "$want_call"; then fail "$name" "not exactly one call: $want_call" "--- calls:" "$(cat "$CALLS")"
elif [ -e "$dir/unverified" ]; then fail "$name" "$dir holds unverified, where advisory-functions found the names" "$(cat "$dir/unverified")"
else pass "$name"; fi

# 14: a module replaced by another path cannot be checked (FR-5, Req 6.69). govulncheck then reads
# the replacement's code, which is not the module's own at any version, so no version of the
# module's source says whether the entry's names are there. The record is grafana's own, taken as
# it is from the review run of 2026-12-15: cuelang.org/go v0.11.1 replaced by github.com/grafana/cue
# v0.0.0-20230926092038-971951014e3f. Made up for this case: x_DHC-2026-000003, an entry for
# cuelang.org/go. advisory-functions is not called for it; unverified holds one line, its id, a tab
# and a reason naming the module and its replacement, and the report says not measured.
name="a module replaced by another path (cuelang.org/go => github.com/grafana/cue): no advisory-functions, unverified naming the module and its replacement"
fresh
printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' \
  '{"path":"github.com/grafana/grafana/pkg/cmd/grafana","main":{"Path":"github.com/grafana/grafana","Version":"(devel)","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"goVersion":"go1.25.9","goos":"linux","goarch":"amd64","modules":[{"Path":"cuelang.org/go","Version":"v0.11.1","Replace":{"Path":"github.com/grafana/cue","Version":"v0.0.0-20230926092038-971951014e3f","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null}],"pkgSymbols":[{"pkg":"cuelang.org/go/cue","name":"Value.Decode"}]}' \
  > "$FIX/extract.json"
printf '%s\n' '{"schema_version":"1.3.1","id":"x_DHC-2026-000003","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","aliases":["CVE-2026-000003"],"summary":"Made up for this suite: an entry for a module that grafana replaces by another path","details":"Made up for this suite","affected":[{"package":{"name":"cuelang.org/go","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.12.0"}]}],"ecosystem_specific":{"imports":[{"path":"cuelang.org/go/cue","symbols":["Value.Decode"]}]},"database_specific":{"functions_read_at":"v0.11.1"}}],"references":[{"type":"FIX","url":"https://example.com/fix"}]}' \
  > "$ADV/x_DHC-2026-000003.json"
bin="$ROOT/usr/share/grafana/bin/grafana"
elf "$bin"
run file:///db1
dir="$OUTDIR/usr_share_grafana_bin_grafana"
id=$(cut -f1 "$dir/unverified" 2>/dev/null); why=$(cut -f2- "$dir/unverified" 2>/dev/null)
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif grep -q '^advisory-functions ' "$CALLS"; then fail "$name" "advisory-functions called for a module whose code govulncheck read from another path" "--- calls:" "$(cat "$CALLS")"
elif [ ! -f "$dir/unverified" ]; then fail "$name" "no file $dir/unverified" "$(ls -la "$dir" 2>&1)"
elif [ "$(grep -c . "$dir/unverified")" -ne 1 ] || [ "$id" != "x_DHC-2026-000003" ]; then fail "$name" "$dir/unverified does not hold one line for x_DHC-2026-000003" "$(cat -A "$dir/unverified")"
elif [[ "$why" != *cuelang.org/go* || "$why" != *github.com/grafana/cue* ]]; then fail "$name" "the reason does not name cuelang.org/go and its replacement github.com/grafana/cue" "$(cat -A "$dir/unverified")"
else pass "$name"; fi

# 15: a binary that keeps .symtab but not the symbol go:func.* (FR-2). Stripping can keep the table
# and drop that one symbol (strip --discard-all, strip -K main.main, objcopy --strip-symbol); read as
# it is, govulncheck exits 1 on it ("unrecognized binary format") and it would count as broken,
# though gofunc-address can read it. What decides is the symbol, go:func.* or the older go.func.*,
# not the section. The stand-in prints, whatever readelf is asked, the section headers with .symtab
# and a symbol table with main.main, go:buildinfo and runtime.firstmoduledata, neither go:func.* nor
# go.func.*. gofunc-address and objcopy run as for a stripped binary, the extract reads the copy,
# nothing is broken.
name="a binary with .symtab but no go:func.* symbol: gofunc-address and objcopy as for a stripped binary, the extract on the copy, nothing broken"
fresh
standin readelf <<'SH'
# Section headers with .symtab, and a symbol table without go:func.* or go.func.*.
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
     2: 0000000000403000    32 OBJECT  GLOBAL DEFAULT    3 go:buildinfo
     3: 0000000000402000     0 OBJECT  GLOBAL DEFAULT    2 runtime.firstmoduledata
OUT
SH
standin gofunc-address <<'SH'
echo 0x36707e0
SH
standin objcopy <<'SH'
# objcopy ... <input> <output>: the output is the input with one line added.
in=${@: -2:1}; out=${@: -1}
if [ ! "$in" -ef "$out" ]; then cp -- "$in" "$out"; fi
printf 'go:func.* added\n' >> "$out"
SH
bin="$ROOT/usr/bin/discarded"
elf "$bin"
run file:///db1
dir="$OUTDIR/usr_bin_discarded"
prefix="objcopy --add-symbol go:func.*=0x36707e0,global $bin "
objl=$(grep -F -- "$prefix" "$CALLS")
copy=${objl#"$prefix"}
last=$(tail -n 4 <<<"$OUT")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif ! called "gofunc-address $bin"; then fail "$name" "no call: gofunc-address $bin" "--- calls:" "$(cat "$CALLS")"
elif [ -z "$objl" ] || [ -z "$copy" ] || [[ "$copy" == "$ROOT"/* ]]; then fail "$name" "no call: $prefix<copy outside the rootfs>" "--- calls:" "$(cat "$CALLS")"
elif ! called "govulncheck -mode=extract $copy"; then fail "$name" "no call: govulncheck -mode=extract $copy" "--- calls:" "$(cat "$CALLS")"
elif grep -E '^govulncheck ' "$CALLS" | grep -qF -- "$bin"; then fail "$name" "govulncheck is run on the rootfs file" "--- calls:" "$(cat "$CALLS")"
elif ! cmp -s "$FIX/extract.json" "$dir/extract.json" || ! cmp -s "$FIX/scan.json" "$dir/scan.json"; then fail "$name" "$dir does not hold the extract and scan govulncheck printed" "$(ls -la "$dir" 2>&1)"
elif ! grep -qFx -- "broken=0" <<<"$last" || ! grep -qFx -- "refused=0" <<<"$last" || ! grep -qFx -- "go_binaries=1" <<<"$last"; then fail "$name" "the counts are not go_binaries=1, refused=0, broken=0" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 16: an extract that lists no function is no result (FR-2, Req 6.16). govulncheck -mode=extract
# exits 0 on a binary whose functions it cannot read, and writes a body without pkgSymbols, or with
# an empty list. Read on, every advisory of that binary would answer no listed package present, an
# all-clear nobody measured. Three binaries that keep go:func.*: usr/bin/alpha, whose body has no
# pkgSymbols; usr/bin/beta, whose pkgSymbols is []; usr/bin/gamma, read as usual. alpha and beta
# count as broken, each named in one ::error:: line saying the extract lists no function, with no
# extract.json or scan.json left; gamma is read; the exit is 1.
name="an extract that lists no function (pkgSymbols missing, or []): broken, one ::error:: line each, no extract or scan left, the scan goes on, exit 1"
fresh
standin govulncheck <<'SH'
for a in "$@"; do
  case "$a" in
    -mode=extract)
      body='"path":"example.com/app","main":{"Path":"example.com/app","Version":"(devel)","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"goVersion":"go1.25.9","goos":"linux","goarch":"amd64","modules":[]'
      case "${@: -1}" in
        */usr/bin/alpha) printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' "{$body}"; exit 0 ;;
        */usr/bin/beta) printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' "{$body,\"pkgSymbols\":[]}"; exit 0 ;;
      esac
      cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary) cat "$FIX/scan.json"; exit 0 ;;
  esac
done
exit 2
SH
elf "$ROOT/usr/bin/alpha"; elf "$ROOT/usr/bin/beta"; elf "$ROOT/usr/bin/gamma"
run file:///db1
gdir="$OUTDIR/usr_bin_gamma"
problems=()
for b in alpha beta; do
  d="$OUTDIR/usr_bin_$b"
  if [ -e "$d/extract.json" ] || [ -e "$d/scan.json" ]; then problems+=("$d holds an extract or a scan, where the extract lists no function: $(ls "$d" | tr '\n' ' ')"); fi
  n=$(grep '^::error::' <<<"$ERR" | grep -F -- "usr/bin/$b" | grep -cF -- "no function")
  if [ "$n" -ne 1 ]; then problems+=("$n ::error:: line(s) name usr/bin/$b and say the extract lists no function, wanted 1"); fi
done
last=$(tail -n 4 <<<"$OUT")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif ! called "govulncheck -mode=extract $ROOT/usr/bin/gamma"; then fail "$name" "the scan stopped: no call: govulncheck -mode=extract $ROOT/usr/bin/gamma" "--- calls:" "$(cat "$CALLS")" "--- stderr:" "$ERR"
elif ! cmp -s "$FIX/extract.json" "$gdir/extract.json" || ! cmp -s "$FIX/scan.json" "$gdir/scan.json"; then fail "$name" "$gdir does not hold the extract and scan govulncheck printed" "$(ls -la "$gdir" 2>&1)"
elif [ "${#problems[@]}" -gt 0 ]; then fail "$name" "${problems[@]}" "--- stderr:" "$ERR"
elif ! grep -qFx -- "broken=2" <<<"$last" || ! grep -qFx -- "go_binaries=3" <<<"$last"; then fail "$name" "the counts are not go_binaries=3 and broken=2" "--- stdout:" "$OUT"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 17: no tool eats the list of files (FR-3, Req 6.13). The tools run inside the loop over the ELF
# files; if they share its input, one that reads its stdin takes the names still to come, those
# binaries are never scanned, and the counts say fewer Go binaries than the image holds, which the
# evidence gate would pass. Three binaries that keep go:func.*, and a govulncheck stand-in that reads
# all of its stdin on -mode=extract before it prints. The scan runs with its own stdin from
# /dev/null, so a fix that hands the tools the scan's stdin does not wait on the terminal. All three
# are scanned, the counts say go_binaries=3, and nothing is broken.
name="a tool that reads its stdin (govulncheck -mode=extract, cat >/dev/null): all three binaries still scanned, go_binaries=3, broken=0, exit 0"
fresh
standin govulncheck <<'SH'
for a in "$@"; do
  case "$a" in
    -mode=extract) cat >/dev/null; cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary) cat "$FIX/scan.json"; exit 0 ;;
  esac
done
exit 2
SH
elf "$ROOT/usr/bin/alpha"; elf "$ROOT/usr/bin/beta"; elf "$ROOT/usr/bin/gamma"
run file:///db1 </dev/null
problems=()
for b in alpha beta gamma; do
  d="$OUTDIR/usr_bin_$b"
  called "govulncheck -mode=extract $ROOT/usr/bin/$b" || problems+=("no call: govulncheck -mode=extract $ROOT/usr/bin/$b")
  { cmp -s "$FIX/extract.json" "$d/extract.json" && cmp -s "$FIX/scan.json" "$d/scan.json"; } || problems+=("$d does not hold the extract and scan govulncheck printed")
done
last=$(tail -n 4 <<<"$OUT")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "${#problems[@]}" -gt 0 ]; then fail "$name" "${problems[@]}" "--- stdout:" "$OUT" "--- calls:" "$(cat "$CALLS")"
elif ! grep -qFx -- "go_binaries=3" <<<"$last" || ! grep -qFx -- "broken=0" <<<"$last"; then fail "$name" "the counts are not go_binaries=3 and broken=0" "--- stdout:" "$OUT"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 18: the database "default" is govulncheck's own (FR-5, Req 6.69, 7.13). The owner's option A of
# 2026-12-15: two lookups, Go's database as govulncheck reads it by default, its address never
# written in this repository, and the folder's local database. So "default" is no address: the scan
# runs govulncheck -mode=binary without -db for it. Called with "default" and "file:///db1", each
# binary gets exactly two scans, the one without -db first, then -db file:///db1, and scan.json is
# their two streams in that order. The stand-in tells them apart by the db its config line names.
name="the database \"default\": govulncheck -mode=binary without -db, then -db file:///db1, both streams in scan.json in that order"
fresh
printf '%s\n' '{"config":{"protocol_version":"v1.0.0","scanner_name":"govulncheck","scanner_version":"v1.6.0","db":"https://vuln.go.dev","db_last_modified":"2026-12-15T00:00:00Z","scan_level":"symbol","scan_mode":"binary"}}' \
  '{"progress":{"message":"Scanning your binary for known vulnerabilities..."}}' > "$FIX/scan-default.json"
standin govulncheck <<'SH'
db=""
prev=""
for a in "$@"; do [ "$prev" = -db ] && db=$a; prev=$a; done
for a in "$@"; do
  case "$a" in
    -mode=extract) cat "$FIX/extract.json"; exit 0 ;;
    -mode=binary)
      if [ -z "$db" ]; then cat "$FIX/scan-default.json"; else sed "s|file:///db1|$db|" "$FIX/scan.json"; fi
      exit 0 ;;
  esac
done
exit 2
SH
bin="$ROOT/usr/bin/app"
elf "$bin"
run default file:///db1
dir="$OUTDIR/usr_bin_app"
own="govulncheck -mode=binary -format json $dir/extract.json"
db1="govulncheck -mode=binary -db file:///db1 -format json $dir/extract.json"
at_own=$(grep -nFx -- "$own" "$CALLS" | head -n1 | cut -d: -f1)
at_db1=$(grep -nFx -- "$db1" "$CALLS" | head -n1 | cut -d: -f1)
n_scans=$(grep -c '^govulncheck .*-mode=binary' "$CALLS")
want=$(cat "$FIX/scan-default.json" "$FIX/scan.json")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $SCAN is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR" "--- calls:" "$(cat "$CALLS")"
elif grep -q '^govulncheck .*-db default' "$CALLS"; then fail "$name" "govulncheck called with -db default, where default means no -db" "--- calls:" "$(cat "$CALLS")"
elif [ -z "$at_own" ]; then fail "$name" "no call: $own" "--- calls:" "$(cat "$CALLS")"
elif [ -z "$at_db1" ]; then fail "$name" "no call: $db1" "--- calls:" "$(cat "$CALLS")"
elif [ "$n_scans" -ne 2 ]; then fail "$name" "$n_scans govulncheck -mode=binary calls, wanted 2" "--- calls:" "$(cat "$CALLS")"
elif [ "$at_own" -ge "$at_db1" ]; then fail "$name" "the scan with -db file:///db1 runs before the one without -db" "--- calls:" "$(cat "$CALLS")"
elif [ "$(cat "$dir/scan.json" 2>/dev/null)" != "$want" ]; then fail "$name" "$dir/scan.json is not the stream without -db, then the stream of file:///db1" "--- it holds:" "$(cat "$dir/scan.json" 2>&1)"
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $TOTAL go-function-scan tests failed"; exit 1; fi
echo "all $TOTAL go-function-scan tests passed"
