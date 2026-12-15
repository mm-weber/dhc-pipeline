#!/usr/bin/env bash
# go-function-scan.sh <rootfs> <output directory> <database>...
#
# The scan of one image's Go binaries for the govulncheck step (Req 6.13, 6.16, 6.69; FR-2, FR-3,
# FR-5). For every ELF file below <rootfs> (scripts/go-candidates.sh lists them) that
# "go version -m" reads, it writes the directory <output>/<label with every "/" turned into "_">
# (_2, _3 ... added while that name is taken), the label being the path below <rootfs>, and the
# line <label><TAB><directory name> in <output>/binaries.tsv. The directory holds what
# scripts/go-function-report.sh reads:
#   extract.json  govulncheck -mode=extract on the binary, or on a copy given its symbol back
#   scan.json     govulncheck -mode=binary -db <database> -format json extract.json, for each
#                 database in order, the streams one after the other; the database
#                 "default" is govulncheck's own, called without -db
#   refused       one line, the reason, when the binary cannot be read precisely; govulncheck is
#                 then not run on it (FR-3, Req 6.16)
#   unverified    lines <entry id><TAB><reason>: an entry of ADVISORIES (default
#                 triage/go-advisories) whose module the binary carries and whose names
#                 advisory-functions cannot find at that module's version (Req 6.69)
# A binary whose symbol table names go:func.* is read as it is. A stripped one lacks the symbol
# go:func.*, without which govulncheck reads no function; it gets it back on a copy, never the file
# in <rootfs>, by objcopy at the address gofunc-address prints. gofunc-address runs under a limit
# of memory and time; its refusal, an exit other than 0 or a limit reached is written as refused.
# Its last lines are the counts the evidence gate reads: go binaries, refused, broken. Exit 0 when
# every Go binary has its directory complete or refused; 1 when a tool produced nothing for a
# binary, named; 2 for usage.
set -euo pipefail

# Without a database there is nothing to scan against, and a scan against none would read as a
# binary nothing affects.
if [ "$#" -lt 3 ]; then
  echo "usage: go-function-scan.sh <rootfs> <output directory> <database>..." >&2
  exit 2
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
root=$1
out=$2
shift 2

# The copies given their symbol back live here, outside <rootfs>, whose files are never written.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# gofunc-address reads a file out of the image, and a crafted one can keep Go's ELF reader busy
# (phase 2's review), so it runs under a time limit. 60 s is about 400 times the 0.15 s it takes on
# grafana's server binary. GOFUNC_ADDRESS_SECONDS overrides it.
gofunc_seconds=${GOFUNC_ADDRESS_SECONDS:-60}
# A crafted file can also make it unpack gigabytes (phase 2's review), so it runs under a limit of
# virtual memory. Go's runtime reserves address space at start, so no real binary starts under
# 512 MB, and grafana's server binary needs between 768 MB and 1 GB (the review's measure): 2048 MB
# is about twice that. GOFUNC_ADDRESS_MEGABYTES overrides it; govulncheck runs without it.
gofunc_megabytes=${GOFUNC_ADDRESS_MEGABYTES:-2048}

ADVISORIES=${ADVISORIES:-$(dirname "$HERE")/triage/go-advisories}

rc=0
go_binaries=0
refused=0
broken=0
# broken: a tool of this step failed on the binary at $rel. The step broke, not the binary, so it is
# not refused; no extract or scan is left, since a partial one would read as a result.
broken() { # what ran, its exit code
  local line
  line=$(head -n1 "$tmp/err")
  [ -n "$line" ] || line="exited $2 and wrote nothing"
  echo "::error::go-function-scan: $rel: $1: $line" >&2
  rm -f -- "$dir/extract.json" "$dir/scan.json"
  broken=$((broken + 1))
  rc=1
}

# A Go binary may hide in a file go-candidates.sh could not read, so the evidence is then
# incomplete and says so; the files it did list are still read.
listed=true
list=$("$HERE/go-candidates.sh" "$root") || {
  echo "::error::go-function-scan: the ELF files of $root could not all be listed (scripts/go-candidates.sh names them above)" >&2
  listed=false
  rc=1
}
# binaries.tsv: one line <label><TAB><directory name> per Go binary given a directory, which the step
# reads to call the report. Made first, so no binary can take its name.
mkdir -p "$out"
: >"$out/binaries.tsv"
# The list is read on its own descriptor: a tool in the loop that reads its stdin would otherwise take
# the names still to come, and those binaries would go unscanned and uncounted.
while IFS= read -r -u 3 rel; do
  [ -n "$rel" ] || continue
  bin="$root/$rel"
  # go-candidates lists every ELF file; only a Go binary carries the build information.
  go version -m "$bin" >/dev/null 2>&1 || continue
  go_binaries=$((go_binaries + 1))
  # "/" turned into "_" can give two binaries one name (usr/bin/a_b, usr/bin_a/b), and one would
  # overwrite the other's files: a name already taken gets _2, _3 ...
  dname=${rel//\//_}
  n=1
  while [ -e "$out/$dname" ]; do
    n=$((n + 1))
    dname="${rel//\//_}_$n"
  done
  dir="$out/$dname"
  mkdir -p "$dir"
  printf '%s\t%s\n' "$rel" "$dname" >>"$out/binaries.tsv"
  # Its symbols unknown, a binary is neither read as it is nor taken for stripped. What decides is
  # the symbol go:func.* (go.func.* in older releases), not the section .symtab: stripping can keep
  # the table and drop that one symbol, and govulncheck then cannot read the binary as it is.
  readelf -s -W "$bin" >"$tmp/symbols" 2>"$tmp/err" && code=0 || code=$?
  if [ "$code" -ne 0 ]; then
    broken readelf "$code"
    continue
  fi
  read_from=$bin
  if ! grep -qE '[[:space:]](go:func|go\.func)\.\*$' "$tmp/symbols"; then
    # Stripped: without go:func.* govulncheck reads no function (FR-2), so a copy gets it back.
    # A binary it cannot read precisely is refused and read no further: govulncheck's fallback on
    # a binary without go:func.* prints every function as found (FR-3, Req 6.16).
    # The limits hold in this subshell only; a limit that cannot be set is a refusal with its reason.
    address=$(exec 2>"$tmp/err"; ulimit -v $((gofunc_megabytes * 1024)) &&
      timeout "$gofunc_seconds" gofunc-address "$bin") && code=0 || code=$?
    if [ "$code" -ne 0 ]; then
      if [ "$code" -eq 124 ]; then
        reason="gofunc-address reached its time limit of $gofunc_seconds s"
      else
        reason=$(head -n1 "$tmp/err")
        reason=${reason#"gofunc-address: $bin: "}
        [ -n "$reason" ] || reason="gofunc-address exited $code"
      fi
      printf '%s\n' "$reason" >"$dir/refused"
      refused=$((refused + 1))
      continue
    fi
    read_from="$tmp/${rel//\//_}"
    objcopy --add-symbol "go:func.*=$address,global" "$bin" "$read_from" 2>"$tmp/err" && code=0 || code=$?
    if [ "$code" -ne 0 ] || [ ! -s "$read_from" ]; then
      rm -f -- "$read_from"
      broken objcopy "$code"
      continue
    fi
  fi
  govulncheck -mode=extract "$read_from" >"$dir/extract.json" 2>"$tmp/err" && code=0 || code=$?
  # A copy is as large as the binary; it is not kept once read.
  [ "$read_from" = "$bin" ] || rm -f -- "$read_from"
  if [ "$code" -ne 0 ] || [ ! -s "$dir/extract.json" ]; then
    broken "govulncheck -mode=extract" "$code"
    continue
  fi
  # govulncheck exits 0 on a binary whose functions it cannot read, its body without functions. Read
  # on, every advisory would answer no listed package present, an all-clear nobody measured
  # (Req 6.16), so such an extract is no result.
  if ! jq -e 'select(type == "object" and has("pkgSymbols")) | .pkgSymbols | length > 0' \
      "$dir/extract.json" >/dev/null 2>"$tmp/err"; then
    [ -s "$tmp/err" ] || echo "the extract lists no function" >"$tmp/err"
    broken "govulncheck -mode=extract" 0
    continue
  fi
  : >"$dir/scan.json"
  for db in "$@"; do
    # "default" is govulncheck's own database, called without -db: the build never writes Go's
    # database address (the owner's option A of 2026-12-15).
    db_args=(-db "$db")
    [ "$db" != default ] || db_args=()
    govulncheck -mode=binary "${db_args[@]}" -format json "$dir/extract.json" >"$tmp/scan" 2>"$tmp/err" &&
      code=0 || code=$?
    if [ "$code" -ne 0 ] || [ ! -s "$tmp/scan" ]; then
      broken "govulncheck -mode=binary -db $db" "$code"
      continue 2
    fi
    cat "$tmp/scan" >>"$dir/scan.json"
  done
  # Each hand-written entry is checked at the version of its module this binary carries: a name
  # missing there would read as absent in govulncheck without a word (FR-5, Req 6.69).
  # Lines <module><TAB><version><TAB><replacement>. A module replaced in go.mod by the same path at
  # another version holds that version's code, the one govulncheck matches, so its names are checked
  # there. One replaced by another path or a local directory holds code that is not the module's at
  # any version: the third field names the replacement, and its names cannot be checked.
  modules=$(jq -r 'select(type == "object" and has("modules")) | .modules[]?
      | .Path + "\t" + ((.Replace // {}) as $r
        | if $r.Path == null then .Version + "\t"
          elif $r.Path == .Path and ($r.Version // "") != "" then $r.Version + "\t"
          else .Version + "\t" + $r.Path + (if ($r.Version // "") != "" then "@" + $r.Version else "" end)
          end)' \
    "$dir/extract.json" 2>"$tmp/err") && code=0 || code=$?
  if [ "$code" -ne 0 ]; then
    broken "jq on extract.json" "$code"
    continue
  fi
  for entry in "$ADVISORIES"/*.json; do
    [ -e "$entry" ] || continue
    # An entry that cannot be read cannot be checked: it is named by its file, which
    # scripts/lint-go-advisories.sh keeps as <id>.json, so the report finds it by its id.
    if ! id=$(jq -r '.id' "$entry" 2>/dev/null) ||
      ! module=$(jq -r '.affected[0].package.name' "$entry" 2>/dev/null); then
      name=${entry##*/}
      printf '%s\t%s\n' "${name%.json}" "the entry could not be read" >>"$dir/unverified"
      continue
    fi
    version=$(awk -F'\t' -v m="$module" '$1 == m { print $2; exit }' <<<"$modules")
    [ -n "$version" ] || continue
    replaced=$(awk -F'\t' -v m="$module" '$1 == m { print $3; exit }' <<<"$modules")
    if [ -n "$replaced" ]; then
      printf '%s\t%s\n' "$id" "$module is replaced by $replaced, so its source is not that module's at any version" \
        >>"$dir/unverified"
      continue
    fi
    advisory-functions -version "$version" "$entry" >/dev/null 2>"$tmp/err" && code=0 || code=$?
    if [ "$code" -ne 0 ]; then
      reason=$(head -n1 "$tmp/err")
      reason=${reason#"advisory-functions: $id: "}
      [ -n "$reason" ] || reason="advisory-functions exited $code"
      printf '%s\t%s\n' "$id" "$reason" >>"$dir/unverified"
    fi
  done
done 3<<<"$list"

# What the evidence gate reads, last on stdout in the key=value form of GITHUB_OUTPUT.
printf 'listed=%s\ngo_binaries=%s\nrefused=%s\nbroken=%s\n' "$listed" "$go_binaries" "$refused" "$broken"
exit "$rc"
