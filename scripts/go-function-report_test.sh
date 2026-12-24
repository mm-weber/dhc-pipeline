#!/usr/bin/env bash
# Tests for scripts/go-function-report.sh, the report of the govulncheck step (Req 6.13; FR-4,
# task 23.5), which replaces scripts/govulncheck-report.sh.
# Contract: go-function-report.sh <label>=<directory> [<label>=<directory> ...] writes markdown for
# the job summary on stdout: one section per binary, in argument order, opened by a line that
# carries the label (the binary's path inside the image), then one row per advisory with at least
# one finding in that binary's scan. <directory> holds, for that one binary:
#   extract.json  what govulncheck -mode=extract writes: a header, then a body {path, main,
#                 goVersion, goos, goarch, modules, pkgSymbols: [{pkg, name}]}, every function
#                 the binary holds, inlined copies included
#   scan.json     what govulncheck -mode=binary -format json writes for extract.json: a stream of
#                 {config}, {SBOM}, {progress}, {osv} and {finding} values
#   refused, unverified  only when the step wrote them
# A row's answer is computed from the extract and the advisory's OSV entry
# (affected[].ecosystem_specific.imports), not from govulncheck's findings: those hide the
# unexported functions of a package where an exported one is found (uniqueVulns).
#
# Every case builds its own sandbox from scratch under mktemp -d and reads the exit code, stdout
# and stderr. The layout of a row is the script's to choose; a case reads the answer, the id and
# the functions named within the one line of that row.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPORT="$HERE/go-function-report.sh"
FAILURES=0
TOTAL=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { TOTAL=$((TOTAL+1)); echo "ok   $1"; }
fail() { TOTAL=$((TOTAL+1)); echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

# run: the report on the arguments given; stdout in OUT, stderr in ERR, the exit code in RC.
# stdout is the job summary, so the rows are read there and nowhere else.
run() {
  OUT=$("$REPORT" "$@" 2>"$SB/.stderr"); RC=$?
  ERR=$(cat "$SB/.stderr")
}

# section: the lines after the first line that carries the label, to the end of the report.
section() { # label
  awk -v s="$1" 'f { print } index($0, s) { f = 1 }' <<<"$OUT"
}

# offset: the byte offset in the row of the first match of a function name as a whole word, so that
# union is not found inside another name. Empty when the row does not name it.
offset() { # row, function
  grep -obwF -- "$2" <<<"$1" | head -n1 | cut -d: -f1
}

# extract_json: what govulncheck -mode=extract writes, two JSON values one after the other: the
# header, then the body with the pkgSymbols given. The rest of the body is shaped like a real
# extract: a linux/amd64 binary carrying openfga v1.18.3, the version grafana 13.1.11 ships.
extract_json() { # pkgSymbols as a JSON array of {pkg, name}
  printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}'
  printf '{"path":"github.com/grafana/grafana/pkg/cmd/grafana","main":{"Path":"github.com/grafana/grafana","Version":"(devel)","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null},"goVersion":"go1.25.9","goos":"linux","goarch":"amd64","modules":[{"Path":"github.com/openfga/openfga","Version":"v1.18.3","Replace":null,"Time":null,"Main":false,"Indirect":false,"Dir":"","GoMod":"","GoVersion":"","Error":null}],"pkgSymbols":%s}\n' "$1"
}

# scan_head: the values a scan opens with, none of which is a finding: the config, the SBOM (the
# binary's Go version and modules) and a progress line.
scan_head() {
  printf '%s\n' \
    '{"config":{"protocol_version":"v1.0.0","scanner_name":"govulncheck","scanner_version":"v1.6.0","db":"file:///k/fulldb","db_last_modified":"2026-12-15T00:00:00Z","scan_level":"symbol","scan_mode":"binary"}}' \
    '{"SBOM":{"go_version":"go1.25.9","modules":[{"path":"stdlib","version":"v1.25.9"},{"path":"github.com/openfga/openfga","version":"v1.18.3"}]}}' \
    '{"progress":{"message":"Scanning your binary for known vulnerabilities..."}}'
}

# osv_openfga_graph: openfga's entry x_DHC-2026-137181 as govulncheck prints it, cut to one import,
# internal/graph, with three of its nine functions, in the order given (not sorted).
osv_openfga_graph() {
  printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"x_DHC-2026-137181","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"],"summary":"OpenFGA: request timeouts can grant unauthorized access; the functions its fix changes","details":"Written by hand because Go'"'"'s entry GO-2026-7047 names no function.","affected":[{"package":{"name":"github.com/openfga/openfga","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.10.3"},{"fixed":"1.23.0"}]}],"ecosystem_specific":{"imports":[{"path":"github.com/openfga/openfga/internal/graph","symbols":["union","LocalChecker.weight2","fastPathUnion"]}]}}],"references":[{"type":"ADVISORY","url":"https://github.com/advisories/GHSA-637h-v79h-mvqf"},{"type":"FIX","url":"https://github.com/openfga/openfga/commit/9b420733fc2ef7607e3287405ebaad144c90775e"}]}}'
}

# osv_go_7047: Go's entry for openfga's advisory as govulncheck prints it, the real line of
# 2026-12-15. Its ecosystem_specific is empty: it names no package and no function.
osv_go_7047() {
  printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","published":"0001-01-01T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"],"summary":"OpenFGA: Request timeouts can cause OpenFGA to grant unauthorized access in github.com/openfga/openfga","details":"OpenFGA: Request timeouts can cause OpenFGA to grant unauthorized access in github.com/openfga/openfga","affected":[{"package":{"name":"github.com/openfga/openfga","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.10.3"},{"fixed":"1.23.0"}]}],"ecosystem_specific":{}}],"references":[{"type":"ADVISORY","url":"https://github.com/openfga/openfga/security/advisories/GHSA-637h-v79h-mvqf"},{"type":"ADVISORY","url":"https://nvd.nist.gov/vuln/detail/CVE-2026-137181"},{"type":"FIX","url":"https://github.com/openfga/openfga/commit/9b420733fc2ef7607e3287405ebaad144c90775e"},{"type":"WEB","url":"https://github.com/openfga/openfga/releases/tag/v1.23.0"}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-7047","review_status":"UNREVIEWED"}}}'
}

# finding_module: a finding at module level, which names no package and no function.
finding_module() { # osv id, module, version, fixed version
  printf '{"finding":{"osv":"%s","fixed_version":"%s","trace":[{"module":"%s","version":"%s"}]}}\n' "$1" "$4" "$2" "$3"
}

OPENFGA="github.com/openfga/openfga"
GRAPH="$OPENFGA/internal/graph"
GRAFANA_BIN="usr/share/grafana/bin/grafana"

# 1: listed functions present (FR-4). openfga's entry, cut to internal/graph: union,
# LocalChecker.weight2 and fastPathUnion, with one finding at module level only, so the answer
# cannot come from govulncheck's finding. The extract holds union and LocalChecker.weight2 of
# internal/graph, NewLocalChecker of the same package (not listed), and, made up for this case,
# a fastPathUnion of internal/check: a listed name, but under another package. The row names the
# two listed functions the binary holds, sorted, and neither of the other two.
name="listed functions present: the row for x_DHC-2026-137181 names LocalChecker.weight2 and union, sorted, not fastPathUnion, not NewLocalChecker"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.weight2"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"},{"pkg":"'"$OPENFGA"'/internal/check","name":"fastPathUnion"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "x_DHC-2026-137181" <<<"$sec")
nrows=$(grep -cF -- "x_DHC-2026-137181" <<<"$sec")
at_weight2=$(offset "$rows" "LocalChecker.weight2")
at_union=$(offset "$rows" "union")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry x_DHC-2026-137181, wanted 1" "$sec"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row does not answer 'listed functions present'" "$rows"
elif [ -z "$at_weight2" ] || [ -z "$at_union" ]; then fail "$name" "the row does not name both LocalChecker.weight2 and union" "$rows"
elif grep -qF -- "fastPathUnion" <<<"$rows"; then fail "$name" "the row names fastPathUnion, which the binary holds only under another package" "$rows"
elif grep -qF -- "NewLocalChecker" <<<"$rows"; then fail "$name" "the row names NewLocalChecker, which the entry does not list" "$rows"
elif [ "$at_weight2" -ge "$at_union" ]; then fail "$name" "the row names union before LocalChecker.weight2, wanted them sorted" "$rows"
else pass "$name"; fi

# 2: package present, no listed function (FR-4). The same entry and finding; the extract holds
# internal/graph, but only functions the entry does not list, so the package is in the binary
# and none of union, LocalChecker.weight2, fastPathUnion is. The row says so and names none of them.
name="package present, no listed function: the row for x_DHC-2026-137181 says so and names none of union, LocalChecker.weight2, fastPathUnion"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.ResolveCheck"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "x_DHC-2026-137181" <<<"$sec")
nrows=$(grep -cF -- "x_DHC-2026-137181" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry x_DHC-2026-137181, wanted 1" "$sec"
elif ! grep -qF -- "package present, no listed function" <<<"$rows"; then fail "$name" "the row does not answer 'package present, no listed function'" "$rows"
elif grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row also answers 'listed functions present'" "$rows"
elif grep -qF -e "union" -e "LocalChecker.weight2" -e "fastPathUnion" <<<"$rows"; then fail "$name" "the row names a listed function the binary does not hold" "$rows"
else pass "$name"; fi

# 3: no listed package present (FR-4). The same entry and finding; the extract holds no function
# of internal/graph. It holds Parse of otel/baggage and, made up for this case, a union of
# internal/check: a listed name under another package, which must not count as the package.
name="no listed package present: the row for x_DHC-2026-137181 says so and names none of union, LocalChecker.weight2, fastPathUnion"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"go.opentelemetry.io/otel/baggage","name":"Parse"},{"pkg":"'"$OPENFGA"'/internal/check","name":"union"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "x_DHC-2026-137181" <<<"$sec")
nrows=$(grep -cF -- "x_DHC-2026-137181" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry x_DHC-2026-137181, wanted 1" "$sec"
elif ! grep -qF -- "no listed package present" <<<"$rows"; then fail "$name" "the row does not answer 'no listed package present'" "$rows"
elif grep -qF -e "listed functions present" -e "package present, no listed function" <<<"$rows"; then fail "$name" "the row also gives another answer" "$rows"
elif grep -qF -e "union" -e "LocalChecker.weight2" -e "fastPathUnion" <<<"$rows"; then fail "$name" "the row names a listed function the binary does not hold under its package" "$rows"
else pass "$name"; fi

# 4: not measured, the advisory names no function (FR-4). Go's entry GO-2026-7047 with a finding at
# module level, and an extract that holds openfga's functions, union and LocalChecker.weight2 of
# internal/graph among them. With nothing listed there is nothing to look for, so the row is not
# measured, and says why; it must not read as absent nor as present.
name="not measured, the advisory names no function: the row for GO-2026-7047 says so, and gives no other answer"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.weight2"},{"pkg":"'"$OPENFGA"'/internal/check","name":"Resolver.executeStrategy"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_go_7047; finding_module GO-2026-7047 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-7047" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-7047" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-7047, wanted 1" "$sec"
elif ! grep -qF -- "not measured" <<<"$rows"; then fail "$name" "the row does not answer 'not measured'" "$rows"
elif ! grep -qF -- "names no function" <<<"$rows"; then fail "$name" "the row does not give the reason, that the advisory names no function" "$rows"
elif grep -qF -e "listed functions present" -e "package present, no listed function" -e "no listed package present" <<<"$rows"; then fail "$name" "the row also gives another answer" "$rows"
else pass "$name"; fi

# 5: an import without symbols lists the whole package (FR-4). Made up for this case: Go entry
# GO-2026-9999 of stdlib, one import {path: net/http/httputil} and no symbols, with a finding at
# module level. The extract holds two functions of net/http/httputil and one of net/http. Every
# function the binary holds of that package is a listed one, so the row answers present, says the
# whole package is listed, and names the two it holds, sorted, not the one of net/http.
name="an import without symbols: the row for GO-2026-9999 answers listed functions present, all of net/http/httputil, and names the two held, sorted"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"net/http/httputil","name":"ReverseProxy.ServeHTTP"},{"pkg":"net/http/httputil","name":"NewSingleHostReverseProxy"},{"pkg":"net/http","name":"Server.Serve"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9999","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: an advisory that lists a whole package","details":"Made up for this suite: an advisory that lists a whole package","affected":[{"package":{"name":"stdlib","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.25.10"}]}],"ecosystem_specific":{"imports":[{"path":"net/http/httputil"}]}}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-9999","review_status":"REVIEWED"}}}'; finding_module GO-2026-9999 stdlib v1.25.9 v1.25.10; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-9999" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-9999" <<<"$sec")
at_new=$(offset "$rows" "NewSingleHostReverseProxy")
at_serve=$(offset "$rows" "ReverseProxy.ServeHTTP")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-9999, wanted 1" "$sec"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row does not answer 'listed functions present'" "$rows"
elif grep -qF -e "package present, no listed function" -e "no listed package present" -e "not measured" <<<"$rows"; then fail "$name" "the row also gives another answer" "$rows"
elif ! grep -qF -- "all of net/http/httputil" <<<"$rows"; then fail "$name" "the row does not say 'all of net/http/httputil'" "$rows"
elif [ -z "$at_new" ] || [ -z "$at_serve" ]; then fail "$name" "the row does not name both NewSingleHostReverseProxy and ReverseProxy.ServeHTTP" "$rows"
elif grep -qF -- "Server.Serve" <<<"$rows"; then fail "$name" "the row names Server.Serve, a function of net/http, which is not listed" "$rows"
elif [ "$at_new" -ge "$at_serve" ]; then fail "$name" "the row names ReverseProxy.ServeHTTP before NewSingleHostReverseProxy, wanted them sorted" "$rows"
else pass "$name"; fi

# 6: the same whole-package import, and the package not held (FR-4): the entry of case 5, an
# extract with a function of net/http only. Nothing of net/http/httputil is in the binary, so the
# row answers no listed package present and names nothing. A guard: it passed when written.
name="an import without symbols, its package not held: the row for GO-2026-9999 answers no listed package present"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"net/http","name":"Server.Serve"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9999","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: an advisory that lists a whole package","details":"Made up for this suite: an advisory that lists a whole package","affected":[{"package":{"name":"stdlib","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.25.10"}]}],"ecosystem_specific":{"imports":[{"path":"net/http/httputil"}]}}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-9999","review_status":"REVIEWED"}}}'; finding_module GO-2026-9999 stdlib v1.25.9 v1.25.10; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-9999" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-9999" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-9999, wanted 1" "$sec"
elif ! grep -qF -- "no listed package present" <<<"$rows"; then fail "$name" "the row does not answer 'no listed package present'" "$rows"
elif grep -qF -e "listed functions present" -e "package present, no listed function" -e "not measured" <<<"$rows"; then fail "$name" "the row also gives another answer" "$rows"
elif grep -qF -e "all of" -e "Server.Serve" <<<"$rows"; then fail "$name" "the row names functions where the binary holds none of the package" "$rows"
else pass "$name"; fi

# 7: an import limited to another operating system does not count (FR-4). Made up for this case:
# GO-2026-9998, two affected modules, as Go entries for stdlib and a dependency can have: stdlib
# with internal/syscall/windows X for goos windows only, and openfga with internal/graph union.
# A finding for each. The binary is linux/amd64; its extract holds X (made up, so that only the
# goos limit keeps it out) and NewLocalChecker of internal/graph, not union. X does not count, so
# the row answers package present, no listed function, and does not name X.
name="an import limited to windows does not count on linux/amd64: the row for GO-2026-9998 answers package present, no listed function, X not named"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"internal/syscall/windows","name":"X"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9998","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: one import limited to windows, one for every system","details":"Made up for this suite: one import limited to windows, one for every system","affected":[{"package":{"name":"stdlib","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.25.10"}]}],"ecosystem_specific":{"imports":[{"path":"internal/syscall/windows","goos":["windows"],"symbols":["X"]}]}},{"package":{"name":"github.com/openfga/openfga","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.10.3"},{"fixed":"1.23.0"}]}],"ecosystem_specific":{"imports":[{"path":"github.com/openfga/openfga/internal/graph","symbols":["union"]}]}}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-9998","review_status":"REVIEWED"}}}'; finding_module GO-2026-9998 "$OPENFGA" v1.18.3 v1.23.0; finding_module GO-2026-9998 stdlib v1.25.9 v1.25.10; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-9998" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-9998" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-9998, wanted 1" "$sec"
elif ! grep -qF -- "package present, no listed function" <<<"$rows"; then fail "$name" "the row does not answer 'package present, no listed function'" "$rows"
elif grep -qF -e "listed functions present" -e "no listed package present" -e "not measured" <<<"$rows"; then fail "$name" "the row also gives another answer" "$rows"
elif grep -qwF -- "X" <<<"$rows"; then fail "$name" "the row names X, listed for windows only" "$rows"
else pass "$name"; fi

# 8: a binary the step refused (FR-3, Req 6.16). The directory holds refused, one line in the words
# gofunc-address uses for a Go release it does not know, and also case 1's extract and scan, which
# would answer listed functions present for x_DHC-2026-137181. The step runs no govulncheck on a
# refused binary; should the files be there all the same, they are not read, because a binary not
# read precisely proves nothing either way. The section is one not-measured line with the reason.
name="a refused binary: its section is one not-measured line with the reason, no row for x_DHC-2026-137181, whatever else the directory holds"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
reason='built by "go1.28.0": this command does not know the module record of that Go release for EM_X86_64'
printf '%s\n' "$reason" > "$SB/grafana/refused"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.weight2"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
nm=$(grep -F -- "not measured" <<<"$sec")
nnm=$(grep -cF -- "not measured" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nnm" -ne 1 ]; then fail "$name" "$nnm line(s) in the binary's section say not measured, wanted 1" "$sec"
elif ! grep -qF -- "$reason" <<<"$nm"; then fail "$name" "the not-measured line does not carry the reason '$reason'" "$nm"
elif grep -qF -- "x_DHC-2026-137181" <<<"$sec"; then fail "$name" "the section carries x_DHC-2026-137181, read from a binary the step refused" "$sec"
elif grep -qF -- "listed functions present" <<<"$sec"; then fail "$name" "the section says listed functions present for a binary the step refused" "$sec"
else pass "$name"; fi

# 9: a hand-written entry the step could not verify (FR-5, Req 6.69). The directory holds case 1's
# extract and scan, which alone answer listed functions present for x_DHC-2026-137181, and
# unverified with a line for it: a name the entry lists is not in the source the step read, so the
# list cannot be trusted and the row is not measured, with that reason. The report carries the
# reason as the step wrote it and does not check it, hence v1.19.0 where the binary has v1.18.3.
# Beside it, Go's real entry GO-2026-6975 (otel, the samples of 2026-12-15) with its two findings,
# and the extract holding Baggage.Extract of otel/propagation: that row keeps its own answer.
name="an unverified entry: the row for x_DHC-2026-137181 is not measured with the reason from unverified; GO-2026-6975 beside it keeps listed functions present"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
reason='github.com/openfga/openfga@v1.19.0 has no function union'
printf 'x_DHC-2026-137181\t%s\n' "$reason" > "$SB/grafana/unverified"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.weight2"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"},{"pkg":"go.opentelemetry.io/otel/propagation","name":"Baggage.Extract"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0
  printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-6975","modified":"0001-01-01T00:00:00Z","published":"0001-01-01T00:00:00Z","aliases":["CVE-2026-128086","GHSA-rrfc-gjm9-cgrj"],"summary":"Memory allocation amplification in W3C baggage parsing in go.opentelemetry.io/otel","details":"Memory allocation amplification in W3C baggage parsing in go.opentelemetry.io/otel","affected":[{"package":{"name":"go.opentelemetry.io/otel","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.0.0-RC1"},{"fixed":"1.47.0"}]}],"ecosystem_specific":{"imports":[{"path":"go.opentelemetry.io/otel/baggage","symbols":["Parse","parseMember"]},{"path":"go.opentelemetry.io/otel/propagation","symbols":["Baggage.Extract"]}]}}],"references":[{"type":"ADVISORY","url":"https://github.com/open-telemetry/opentelemetry-go/security/advisories/GHSA-rrfc-gjm9-cgrj"},{"type":"FIX","url":"https://github.com/open-telemetry/opentelemetry-go/commit/f09d1de32f4ac7e5ef16394533721106b1a57b89"},{"type":"FIX","url":"https://github.com/open-telemetry/opentelemetry-go/pull/9024"},{"type":"WEB","url":"https://github.com/open-telemetry/opentelemetry-go/releases/tag/v1.47.0"}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-6975","review_status":"REVIEWED"}}}' \
    '{"finding":{"osv":"GO-2026-6975","fixed_version":"v1.47.0","trace":[{"module":"go.opentelemetry.io/otel","version":"v1.45.0"}]}}' \
    '{"finding":{"osv":"GO-2026-6975","fixed_version":"v1.47.0","trace":[{"module":"go.opentelemetry.io/otel","version":"v1.45.0","package":"go.opentelemetry.io/otel/propagation"}]}}'
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "x_DHC-2026-137181" <<<"$sec")
nrows=$(grep -cF -- "x_DHC-2026-137181" <<<"$sec")
other=$(grep -F -- "GO-2026-6975" <<<"$sec")
nother=$(grep -cF -- "GO-2026-6975" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry x_DHC-2026-137181, wanted 1" "$sec"
elif ! grep -qF -- "not measured" <<<"$rows"; then fail "$name" "the row for x_DHC-2026-137181 does not answer 'not measured'" "$rows"
elif ! grep -qF -- "$reason" <<<"$rows"; then fail "$name" "the row for x_DHC-2026-137181 does not carry the reason '$reason'" "$rows"
elif grep -qF -e "listed functions present" -e "package present, no listed function" -e "no listed package present" <<<"$rows"; then fail "$name" "the row for x_DHC-2026-137181 also gives another answer" "$rows"
elif [ "$nother" -ne 1 ]; then fail "$name" "$nother line(s) in the binary's section carry GO-2026-6975, wanted 1" "$sec"
elif ! grep -qF -- "listed functions present" <<<"$other"; then fail "$name" "the row for GO-2026-6975 does not keep its answer 'listed functions present'" "$other"
elif grep -qF -- "not measured" <<<"$other"; then fail "$name" "the row for GO-2026-6975 says not measured, which only x_DHC-2026-137181 is" "$other"
else pass "$name"; fi

# 10: Go's entry naming no function and the folder's entry for the same advisory (FR-5, Req 6.69).
# The merged database gives govulncheck both: GO-2026-7047, the real line, and x_DHC-2026-137181 cut
# to internal/graph, both with aliases CVE-2026-137181 and GHSA-637h-v79h-mvqf, a finding at module
# level each. The folder's entry exists only because Go's names no function, so the two are one
# advisory and make one row, the folder's: listed functions present, union named, its source
# triage/go-advisories. A second row, not measured, would put the same advisory down twice.
name="Go's entry naming no function and the folder's entry share an alias: one row, x_DHC-2026-137181's, listed functions present, source triage/go-advisories"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_go_7047; osv_openfga_graph
  finding_module GO-2026-7047 "$OPENFGA" v1.18.3 v1.23.0
  finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -e "CVE-2026-137181" -e "GO-2026-7047" -e "x_DHC-2026-137181" <<<"$sec")
nrows=$(grep -cF -e "CVE-2026-137181" -e "GO-2026-7047" -e "x_DHC-2026-137181" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry CVE-2026-137181, GO-2026-7047 or x_DHC-2026-137181, wanted 1" "$sec"
elif ! grep -qF -- "x_DHC-2026-137181" <<<"$rows"; then fail "$name" "the one row is not x_DHC-2026-137181's" "$rows"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row does not answer 'listed functions present'" "$rows"
elif grep -qF -e "package present, no listed function" -e "no listed package present" -e "not measured" <<<"$rows"; then fail "$name" "the row also gives another answer" "$rows"
elif [ -z "$(offset "$rows" "union")" ]; then fail "$name" "the row does not name union" "$rows"
elif ! grep -qF -- "triage/go-advisories" <<<"$rows"; then fail "$name" "the row does not name its source triage/go-advisories" "$rows"
elif grep -qF -- "Go's database" <<<"$rows"; then fail "$name" "the row names Go's database as a source too" "$rows"
else pass "$name"; fi

# 11: Go's entry names functions and the folder's entry shares an alias (FR-5, Req 6.69): the day Go
# publishes its list, before our file is deleted. Made up for this case: GO-2026-7047's real line
# with one import, internal/graph NewLocalChecker. Beside it x_DHC-2026-137181 cut to internal/graph
# (union among its three), a finding at module level each. The extract holds NewLocalChecker, not
# union. Go's list is the one used: one row, GO-2026-7047's, source Go's database, listed functions
# present naming NewLocalChecker, and the folder's id named once, in the same cell as the word
# delete, as the file to delete. Its own answer (package present, no listed function) is not given.
name="Go's entry names functions and shares an alias with x_DHC-2026-137181: one row, GO-2026-7047's, from Go's list, x_DHC-2026-137181 named only as the one to delete"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.ResolveCheck"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","published":"0001-01-01T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"],"summary":"OpenFGA: Request timeouts can cause OpenFGA to grant unauthorized access in github.com/openfga/openfga","details":"OpenFGA: Request timeouts can cause OpenFGA to grant unauthorized access in github.com/openfga/openfga","affected":[{"package":{"name":"github.com/openfga/openfga","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.10.3"},{"fixed":"1.23.0"}]}],"ecosystem_specific":{"imports":[{"path":"github.com/openfga/openfga/internal/graph","symbols":["NewLocalChecker"]}]}}],"references":[{"type":"ADVISORY","url":"https://github.com/openfga/openfga/security/advisories/GHSA-637h-v79h-mvqf"},{"type":"ADVISORY","url":"https://nvd.nist.gov/vuln/detail/CVE-2026-137181"},{"type":"FIX","url":"https://github.com/openfga/openfga/commit/9b420733fc2ef7607e3287405ebaad144c90775e"},{"type":"WEB","url":"https://github.com/openfga/openfga/releases/tag/v1.23.0"}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-7047","review_status":"UNREVIEWED"}}}'; osv_openfga_graph
  finding_module GO-2026-7047 "$OPENFGA" v1.18.3 v1.23.0
  finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -e "CVE-2026-137181" -e "GO-2026-7047" -e "x_DHC-2026-137181" <<<"$sec")
nrows=$(grep -cF -e "CVE-2026-137181" -e "GO-2026-7047" -e "x_DHC-2026-137181" <<<"$sec")
nx=$(grep -oF -- "x_DHC-2026-137181" <<<"$rows" | wc -l)
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry CVE-2026-137181, GO-2026-7047 or x_DHC-2026-137181, wanted 1" "$sec"
elif ! grep -qF -- "GO-2026-7047" <<<"$rows"; then fail "$name" "the one row is not GO-2026-7047's" "$rows"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row does not answer 'listed functions present' from Go's list" "$rows"
elif grep -qF -e "package present, no listed function" -e "no listed package present" -e "not measured" <<<"$rows"; then fail "$name" "the row also gives another answer" "$rows"
elif [ -z "$(offset "$rows" "NewLocalChecker")" ]; then fail "$name" "the row does not name NewLocalChecker, the function Go's entry lists" "$rows"
elif ! grep -qF -- "Go's database" <<<"$rows"; then fail "$name" "the row does not name its source Go's database" "$rows"
elif [ "$nx" -ne 1 ]; then fail "$name" "the row names x_DHC-2026-137181 $nx time(s), wanted once, as the file to delete" "$rows"
elif ! grep -qE -- 'x_DHC-2026-137181[^|]*[Dd]elet|[Dd]elet[^|]*x_DHC-2026-137181' <<<"$rows"; then fail "$name" "the row does not say, in the cell naming x_DHC-2026-137181, that it can be deleted" "$rows"
else pass "$name"; fi

# 12: input that cannot be read is named in place (FR-4). Two binaries: usr/bin/alpha, whose
# directory holds an extract and no scan.json, then case 1's good directory. A scan that is not
# there is not a clean scan, so the first section says which file is missing, an ::error:: line
# on stderr says it as an annotation, and the exit is 1. The walk goes on: the second binary was
# measured and its row is the reason the step ran.
name="a missing scan.json: named in its own section and in an ::error:: line, exit 1, the next binary still reported"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/alpha" "$SB/grafana"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"}]' > "$SB/alpha/extract.json"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.weight2"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"},{"pkg":"'"$OPENFGA"'/internal/check","name":"fastPathUnion"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/grafana/scan.json"
ALPHA_BIN="usr/bin/alpha"
run "$ALPHA_BIN=$SB/alpha" "$GRAFANA_BIN=$SB/grafana"
# The first section: the lines after the label of alpha, up to the label of the second binary.
first=$(awk -v s="$ALPHA_BIN" -v e="$GRAFANA_BIN" 'index($0, e) { exit } f { print } index($0, s) { f = 1 }' <<<"$OUT")
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "x_DHC-2026-137181" <<<"$sec")
nrows=$(grep -cF -- "x_DHC-2026-137181" <<<"$sec")
annot=$(grep '^::error::' <<<"$ERR" | grep -F -- "$ALPHA_BIN" | grep -F -- "scan.json")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$ALPHA_BIN" <<<"$OUT" || ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "the report does not carry both labels, $ALPHA_BIN and $GRAFANA_BIN" "$OUT"
elif ! grep -qF -- "scan.json" <<<"$first"; then fail "$name" "the section of $ALPHA_BIN does not name the missing scan.json" "$OUT"
elif [ -z "$annot" ]; then fail "$name" "no ::error:: line on stderr names $ALPHA_BIN and scan.json" "$ERR"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the section of $GRAFANA_BIN carry x_DHC-2026-137181, wanted 1" "$OUT"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row for x_DHC-2026-137181 in the section of $GRAFANA_BIN does not answer 'listed functions present'" "$rows"
else pass "$name"; fi

# 13: a binary no advisory affects says so (FR-4). A good extract, and a scan that holds the config,
# SBOM and progress lines and the entries of the binary's modules, GO-2026-7047 and
# x_DHC-2026-137181, but no finding: govulncheck prints an entry for every advisory of a module it
# sees and a finding only where the range holds the version. The section is one line that says no
# advisory affects the modules, no table and no advisory id, so "looked and found nothing" never
# reads like an empty table or like "never looked".
name="no finding: the section is one line saying no advisory affects the binary's modules, no table, no advisory id, exit 0"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"}]' > "$SB/grafana/extract.json"
{ scan_head; osv_go_7047; osv_openfga_graph; } > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
nsay=$(grep -ciF -- "no advisory affects" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nsay" -ne 1 ]; then fail "$name" "$nsay line(s) in the binary's section say no advisory affects it, wanted 1" "$sec"
elif grep -q '^[[:space:]]*|' <<<"$sec"; then fail "$name" "the section holds a table, where no advisory affects the binary" "$sec"
elif grep -qF -e "GO-2026-7047" -e "x_DHC-2026-137181" <<<"$sec"; then fail "$name" "the section names an advisory that has no finding" "$sec"
elif grep -qF -- "not measured" <<<"$sec"; then fail "$name" "the section says not measured, where the scan ran and found nothing" "$sec"
elif grep -q '^::error::' <<<"$ERR"; then fail "$name" "an ::error:: line, where the input is good" "$ERR"
else pass "$name"; fi

# 14: called with no argument. An empty report would read as a step that found nothing, so the
# script refuses: exit 2, as the other scripts do for usage, a usage line on stderr that gives the
# form <label>=<directory>, and nothing on stdout, the job summary.
name="no argument: exit 2, a usage line naming <label>=<directory> on stderr, nothing on stdout"
SB=$(mktemp -d); SANDBOXES+=("$SB")
run
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 2 ]; then fail "$name" "exit=$RC, wanted 2" "$OUT" "--- stderr:" "$ERR"
elif [ -n "$OUT" ]; then fail "$name" "stdout is not empty" "$OUT"
elif ! grep -i -- "usage" <<<"$ERR" | grep -qF -- "<label>=<directory>"; then fail "$name" "no line on stderr gives the usage with <label>=<directory>" "$ERR"
else pass "$name"; fi

# 15: arguments that are not <label>=<directory> (FR-4). Three arguments: a directory without a
# label and without "=", then "=" and a directory with an empty label, then case 1's good binary.
# All three directories hold case 1's good files, so a script that reads a bad argument anyway
# reports a binary under a name nobody gave it, or under none. Each bad argument is an input error,
# named as given on stdout where its section would stand and in an ::error:: line; it is not read.
# The good binary is still reported, and the exit is 1.
name="an argument without '=' and one with an empty label: each an input error named as given, neither read, the good binary still reported, exit 1"
SB=$(mktemp -d); SANDBOXES+=("$SB")
for d in alpha beta grafana; do
  mkdir -p "$SB/$d"
  extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.weight2"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"},{"pkg":"'"$OPENFGA"'/internal/check","name":"fastPathUnion"}]' > "$SB/$d/extract.json"
  { scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/$d/scan.json"
done
no_eq="$SB/alpha"
no_label="=$SB/beta"
run "$no_eq" "$no_label" "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "x_DHC-2026-137181" <<<"$sec")
nall=$(grep -cF -- "x_DHC-2026-137181" <<<"$OUT")
errs=$(grep -iF -- "input error" <<<"$OUT")
annots=$(grep '^::error::' <<<"$ERR")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
elif [ "$nall" -ne 1 ]; then fail "$name" "$nall row(s) for x_DHC-2026-137181 in the report, wanted 1, the good binary's (more: a bad argument was read; none: the good binary was not)" "$OUT"
elif ! grep -qF -- "$no_eq" <<<"$errs"; then fail "$name" "no input error on stdout names the argument $no_eq" "$OUT"
elif ! grep -qF -- "$no_label" <<<"$errs"; then fail "$name" "no input error on stdout names the argument $no_label" "$OUT"
elif ! grep -qF -- "$no_eq" <<<"$annots"; then fail "$name" "no ::error:: line names the argument $no_eq" "$ERR"
elif ! grep -qF -- "$no_label" <<<"$annots"; then fail "$name" "no ::error:: line names the argument $no_label" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the good binary's row for x_DHC-2026-137181 does not answer 'listed functions present'" "$sec"
else pass "$name"; fi

# 16: input that parses but has the wrong shape (FR-4). Two binaries: usr/bin/alpha, whose
# extract.json holds the header only, no body with pkgSymbols, beside case 1's good scan; then
# case 1's good binary. An extract without its body lists no function, and read as one it would
# answer no listed package present for an advisory nobody measured. So it is an input error named
# in alpha's section and in an ::error:: line, alpha gets no row, the walk goes on to the good
# binary, and the exit is 1.
name="an extract.json with the header only: an input error named in its section and as ::error::, no row for it, the good binary still reported, exit 1"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/alpha" "$SB/grafana"
printf '%s\n' '{"name":"govulncheck-extract","version":"0.1.0"}' > "$SB/alpha/extract.json"
extract_json '[{"pkg":"'"$GRAPH"'","name":"union"},{"pkg":"'"$GRAPH"'","name":"LocalChecker.weight2"},{"pkg":"'"$GRAPH"'","name":"NewLocalChecker"},{"pkg":"'"$OPENFGA"'/internal/check","name":"fastPathUnion"}]' > "$SB/grafana/extract.json"
for d in alpha grafana; do
  { scan_head; osv_openfga_graph; finding_module x_DHC-2026-137181 "$OPENFGA" v1.18.3 v1.23.0; } > "$SB/$d/scan.json"
done
ALPHA_BIN="usr/bin/alpha"
run "$ALPHA_BIN=$SB/alpha" "$GRAFANA_BIN=$SB/grafana"
# The first section: the lines after the label of alpha, up to the label of the second binary.
first=$(awk -v s="$ALPHA_BIN" -v e="$GRAFANA_BIN" 'index($0, e) { exit } f { print } index($0, s) { f = 1 }' <<<"$OUT")
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "x_DHC-2026-137181" <<<"$sec")
annot=$(grep '^::error::' <<<"$ERR" | grep -F -- "$ALPHA_BIN" | grep -F -- "extract.json")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$ALPHA_BIN" <<<"$OUT" || ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "the report does not carry both labels, $ALPHA_BIN and $GRAFANA_BIN" "$OUT"
elif ! grep -iF -- "input error" <<<"$first" | grep -qF -- "extract.json"; then fail "$name" "no input error in the section of $ALPHA_BIN names extract.json" "$OUT"
elif grep -qF -e "x_DHC-2026-137181" -e "no advisory affects" <<<"$first"; then fail "$name" "the section of $ALPHA_BIN reads as measured, from an extract without its body" "$first"
elif [ -z "$annot" ]; then fail "$name" "no ::error:: line on stderr names $ALPHA_BIN and extract.json" "$ERR"
elif [ "$(grep -cF -- "x_DHC-2026-137181" <<<"$sec")" -ne 1 ]; then fail "$name" "the section of $GRAFANA_BIN does not hold exactly one row for x_DHC-2026-137181" "$OUT"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row for x_DHC-2026-137181 in the section of $GRAFANA_BIN does not answer 'listed functions present'" "$rows"
else pass "$name"; fi

# 17: one advisory, two affected modules (FR-4). Made up for this case, shaped like GO-2026-7051 on
# grafana's server, which has findings in golang.org/x/net and stdlib: GO-2026-9996, x/net with
# idna ToASCII and stdlib with net/http Client.Do, a finding at module level for each, and an
# extract holding both. One row that names both modules, each once with its version beside it, and
# each function under its full package path: idna.ToASCII beside net/http.Client.Do leaves a
# reader unable to tell which module a name belongs to.
name="two affected modules: one row naming golang.org/x/net v0.62.0 and stdlib v1.25.9 once each, the functions under their full package paths"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"golang.org/x/net/idna","name":"ToASCII"},{"pkg":"net/http","name":"Client.Do"},{"pkg":"net/http","name":"Server.Serve"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9996","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: one advisory, two affected modules","details":"Made up for this suite: one advisory, two affected modules","affected":[{"package":{"name":"golang.org/x/net","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.63.0"}]}],"ecosystem_specific":{"imports":[{"path":"golang.org/x/net/idna","symbols":["ToASCII"]}]}},{"package":{"name":"stdlib","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.25.10"}]}],"ecosystem_specific":{"imports":[{"path":"net/http","symbols":["Client.Do"]}]}}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-9996","review_status":"REVIEWED"}}}'
  finding_module GO-2026-9996 golang.org/x/net v0.62.0 v0.63.0
  finding_module GO-2026-9996 stdlib v1.25.9 v1.25.10
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-9996" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-9996" <<<"$sec")
# The module x/net as a name of its own, not as the start of a package path under it.
nxnet=$(grep -oE -- 'golang\.org/x/net([^/]|$)' <<<"$rows" | wc -l)
nstd=$(grep -oF -- "stdlib" <<<"$rows" | wc -l)
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! grep -qF -- "$GRAFANA_BIN" <<<"$OUT"; then fail "$name" "no line carries the label $GRAFANA_BIN" "$OUT"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-9996, wanted 1" "$sec"
elif ! grep -qF -- "listed functions present" <<<"$rows"; then fail "$name" "the row does not answer 'listed functions present'" "$rows"
elif [ "$nxnet" -ne 1 ] || [ "$nstd" -ne 1 ]; then fail "$name" "the row names the module golang.org/x/net $nxnet time(s) and stdlib $nstd time(s), wanted each once" "$rows"
elif ! grep -qE -- 'golang\.org/x/net[^|,/]{0,3}v0\.62\.0' <<<"$rows"; then fail "$name" "the row does not give v0.62.0 beside golang.org/x/net" "$rows"
elif ! grep -qE -- 'stdlib[^|,/]{0,3}v1\.25\.9' <<<"$rows"; then fail "$name" "the row does not give v1.25.9 beside stdlib" "$rows"
elif ! grep -qF -- "golang.org/x/net/idna.ToASCII" <<<"$rows"; then fail "$name" "the row does not name golang.org/x/net/idna.ToASCII, its full package path" "$rows"
elif ! grep -qF -- "net/http.Client.Do" <<<"$rows"; then fail "$name" "the row does not name net/http.Client.Do" "$rows"
elif grep -qF -- "Server.Serve" <<<"$rows"; then fail "$name" "the row names Server.Serve, which the advisory does not list" "$rows"
else pass "$name"; fi

# 18: an advisory's parts apply per module (FR-4, Req 6.13). Go's real entry GO-2024-2748 (CVE-2020-8559)
# has two parts: k8s.io/apimachinery, which lists functions, and k8s.io/kubernetes, which lists none.
# govulncheck keeps a part only where the binary carries its module at an affected version, and
# here its findings name k8s.io/kubernetes v1.18.0 alone (the real lines of a review run on
# 2026-12-15). apimachinery's functions say nothing about kubernetes' code, and the part that
# applies lists no function, so the row is not measured, its reason naming k8s.io/kubernetes;
# answered from the other part, it would read no listed package present, an all-clear nobody
# measured. The extract holds Server.getRun of k8s.io/kubernetes/pkg/kubelet/server and no
# package of apimachinery.
name="GO-2024-2748, a finding for k8s.io/kubernetes only, whose part lists no function: not measured, the reason naming k8s.io/kubernetes, never no listed package present"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"k8s.io/kubernetes/pkg/kubelet/server","name":"Server.getRun"},{"pkg":"main","name":"main"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2024-2748","modified":"0001-01-01T00:00:00Z","published":"0001-01-01T00:00:00Z","aliases":["CVE-2020-8559","GHSA-33c5-9fx5-fvjm"],"summary":"Privilege Escalation in Kubernetes in k8s.io/apimachinery","details":"The Kubernetes kube-apiserver is vulnerable to an unvalidated redirect on proxied upgrade requests that could allow an attacker to escalate privileges from a node compromise to a full cluster compromise.","affected":[{"package":{"name":"k8s.io/apimachinery","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.16.13"},{"introduced":"0.17.0"},{"fixed":"0.17.9"},{"introduced":"0.18.0"},{"fixed":"0.18.7-rc.0"}]}],"ecosystem_specific":{"imports":[{"path":"k8s.io/apimachinery/pkg/util/net","symbols":["ConnectWithRedirects"]},{"path":"k8s.io/apimachinery/pkg/util/proxy","symbols":["UpgradeAwareHandler.ServeHTTP","UpgradeAwareHandler.tryUpgrade"]}]}},{"package":{"name":"k8s.io/kubernetes","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.16.13"},{"introduced":"1.17.0"},{"fixed":"1.17.9"},{"introduced":"1.18.0"},{"fixed":"1.18.7"}]}],"ecosystem_specific":{}}],"references":[{"type":"ADVISORY","url":"https://github.com/advisories/GHSA-33c5-9fx5-fvjm"},{"type":"WEB","url":"https://bugzilla.redhat.com/show_bug.cgi?id=1851422"},{"type":"WEB","url":"https://github.com/kubernetes/kubernetes/issues/92914"},{"type":"WEB","url":"https://github.com/kubernetes/kubernetes/pull/92941"},{"type":"WEB","url":"https://github.com/tdwyer/CVE-2020-8559"},{"type":"WEB","url":"https://groups.google.com/d/msg/kubernetes-security-announce/JAIGG5yNROs/19nHQ5wkBwAJ"},{"type":"WEB","url":"https://groups.google.com/g/kubernetes-security-announce/c/JAIGG5yNROs"},{"type":"WEB","url":"https://security.netapp.com/advisory/ntap-20200810-0004"}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2024-2748","review_status":"REVIEWED"}}}' \
    '{"finding":{"osv":"GO-2024-2748","fixed_version":"v1.18.7","trace":[{"module":"k8s.io/kubernetes","version":"v1.18.0"}]}}' \
    '{"finding":{"osv":"GO-2024-2748","fixed_version":"v1.18.7","trace":[{"module":"k8s.io/kubernetes","version":"v1.18.0","package":"k8s.io/kubernetes/pkg/kubelet/server"}]}}' \
    '{"finding":{"osv":"GO-2024-2748","fixed_version":"v1.18.7","trace":[{"module":"k8s.io/kubernetes","version":"v1.18.0","package":"k8s.io/kubernetes/pkg/kubelet/server","function":"getRun","receiver":"Server"}]}}'
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2024-2748" <<<"$sec")
nrows=$(grep -cF -- "GO-2024-2748" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2024-2748, wanted 1" "$sec"
elif grep -qF -e "no listed package present" -e "listed functions present" -e "package present, no listed function" <<<"$rows"; then fail "$name" "the row answers from the part of k8s.io/apimachinery, which no finding names" "$rows"
elif ! grep -qF -- "not measured" <<<"$rows"; then fail "$name" "the row does not answer 'not measured'" "$rows"
elif ! grep -qE -- 'not measured[^|]*k8s\.io/kubernetes' <<<"$rows"; then fail "$name" "the not-measured reason does not name k8s.io/kubernetes, the module whose part lists no function" "$rows"
else pass "$name"; fi

# 19: the other side of case 18, as a pin (FR-4, Req 6.13): the reviewer's real k8sA run of
# 2026-12-15. The binary carries k8s.io/apimachinery v0.30.0, which GO-2024-2748 does not affect
# (that part's ranges end at 0.18.7-rc.0), beside k8s.io/kubernetes v1.18.0, which it does; govulncheck
# prints the entry once per module it carries and finds only k8s.io/kubernetes. The extract holds
# apimachinery's UpgradeAwareHandler.ServeHTTP, a function the other part lists. Read from that
# part the row would say listed functions present for a module version govulncheck did not keep;
# the part that applies lists no function, so the row is not measured, its reason naming
# k8s.io/kubernetes, and names no function of apimachinery. It passed when written.
name="GO-2024-2748 on k8s.io/apimachinery v0.30.0 (not affected) and k8s.io/kubernetes v1.18.0: not measured naming k8s.io/kubernetes, never listed functions present from apimachinery"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"pkg":"k8s.io/apimachinery/pkg/util/proxy","name":"UpgradeAwareHandler.ServeHTTP"},{"pkg":"k8s.io/kubernetes/pkg/kubelet/server","name":"Server.getRun"},{"pkg":"main","name":"main"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' \
    '{"osv":{"schema_version":"1.3.1","id":"GO-2024-2748","modified":"0001-01-01T00:00:00Z","published":"0001-01-01T00:00:00Z","aliases":["CVE-2020-8559","GHSA-33c5-9fx5-fvjm"],"summary":"Privilege Escalation in Kubernetes in k8s.io/apimachinery","details":"The Kubernetes kube-apiserver is vulnerable to an unvalidated redirect on proxied upgrade requests that could allow an attacker to escalate privileges from a node compromise to a full cluster compromise.","affected":[{"package":{"name":"k8s.io/apimachinery","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.16.13"},{"introduced":"0.17.0"},{"fixed":"0.17.9"},{"introduced":"0.18.0"},{"fixed":"0.18.7-rc.0"}]}],"ecosystem_specific":{"imports":[{"path":"k8s.io/apimachinery/pkg/util/net","symbols":["ConnectWithRedirects"]},{"path":"k8s.io/apimachinery/pkg/util/proxy","symbols":["UpgradeAwareHandler.ServeHTTP","UpgradeAwareHandler.tryUpgrade"]}]}},{"package":{"name":"k8s.io/kubernetes","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.16.13"},{"introduced":"1.17.0"},{"fixed":"1.17.9"},{"introduced":"1.18.0"},{"fixed":"1.18.7"}]}],"ecosystem_specific":{}}],"references":[{"type":"ADVISORY","url":"https://github.com/advisories/GHSA-33c5-9fx5-fvjm"},{"type":"WEB","url":"https://bugzilla.redhat.com/show_bug.cgi?id=1851422"},{"type":"WEB","url":"https://github.com/kubernetes/kubernetes/issues/92914"},{"type":"WEB","url":"https://github.com/kubernetes/kubernetes/pull/92941"},{"type":"WEB","url":"https://github.com/tdwyer/CVE-2020-8559"},{"type":"WEB","url":"https://groups.google.com/d/msg/kubernetes-security-announce/JAIGG5yNROs/19nHQ5wkBwAJ"},{"type":"WEB","url":"https://groups.google.com/g/kubernetes-security-announce/c/JAIGG5yNROs"},{"type":"WEB","url":"https://security.netapp.com/advisory/ntap-20200810-0004"}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2024-2748","review_status":"REVIEWED"}}}' \
    '{"osv":{"schema_version":"1.3.1","id":"GO-2024-2748","modified":"0001-01-01T00:00:00Z","published":"0001-01-01T00:00:00Z","aliases":["CVE-2020-8559","GHSA-33c5-9fx5-fvjm"],"summary":"Privilege Escalation in Kubernetes in k8s.io/apimachinery","details":"The Kubernetes kube-apiserver is vulnerable to an unvalidated redirect on proxied upgrade requests that could allow an attacker to escalate privileges from a node compromise to a full cluster compromise.","affected":[{"package":{"name":"k8s.io/apimachinery","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"0.16.13"},{"introduced":"0.17.0"},{"fixed":"0.17.9"},{"introduced":"0.18.0"},{"fixed":"0.18.7-rc.0"}]}],"ecosystem_specific":{"imports":[{"path":"k8s.io/apimachinery/pkg/util/net","symbols":["ConnectWithRedirects"]},{"path":"k8s.io/apimachinery/pkg/util/proxy","symbols":["UpgradeAwareHandler.ServeHTTP","UpgradeAwareHandler.tryUpgrade"]}]}},{"package":{"name":"k8s.io/kubernetes","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.16.13"},{"introduced":"1.17.0"},{"fixed":"1.17.9"},{"introduced":"1.18.0"},{"fixed":"1.18.7"}]}],"ecosystem_specific":{}}],"references":[{"type":"ADVISORY","url":"https://github.com/advisories/GHSA-33c5-9fx5-fvjm"},{"type":"WEB","url":"https://bugzilla.redhat.com/show_bug.cgi?id=1851422"},{"type":"WEB","url":"https://github.com/kubernetes/kubernetes/issues/92914"},{"type":"WEB","url":"https://github.com/kubernetes/kubernetes/pull/92941"},{"type":"WEB","url":"https://github.com/tdwyer/CVE-2020-8559"},{"type":"WEB","url":"https://groups.google.com/d/msg/kubernetes-security-announce/JAIGG5yNROs/19nHQ5wkBwAJ"},{"type":"WEB","url":"https://groups.google.com/g/kubernetes-security-announce/c/JAIGG5yNROs"},{"type":"WEB","url":"https://security.netapp.com/advisory/ntap-20200810-0004"}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2024-2748","review_status":"REVIEWED"}}}' \
    '{"finding":{"osv":"GO-2024-2748","fixed_version":"v1.18.7","trace":[{"module":"k8s.io/kubernetes","version":"v1.18.0"}]}}' \
    '{"finding":{"osv":"GO-2024-2748","fixed_version":"v1.18.7","trace":[{"module":"k8s.io/kubernetes","version":"v1.18.0","package":"k8s.io/kubernetes/pkg/kubelet/server"}]}}' \
    '{"finding":{"osv":"GO-2024-2748","fixed_version":"v1.18.7","trace":[{"module":"k8s.io/kubernetes","version":"v1.18.0","package":"k8s.io/kubernetes/pkg/kubelet/server","function":"getRun","receiver":"Server"}]}}'
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2024-2748" <<<"$sec")
nrows=$(grep -cF -- "GO-2024-2748" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2024-2748, wanted 1" "$sec"
elif grep -qF -e "listed functions present" -e "UpgradeAwareHandler" -e "no listed package present" -e "package present, no listed function" <<<"$rows"; then fail "$name" "the row answers from the part of k8s.io/apimachinery, a version govulncheck did not keep" "$rows"
elif ! grep -qE -- 'not measured[^|]*k8s\.io/kubernetes' <<<"$rows"; then fail "$name" "the row is not measured with a reason naming k8s.io/kubernetes" "$rows"
else pass "$name"; fi

# 20: a listed function the extract names without its package (FR-4, Req 6.16). govulncheck's
# extract reads "go." at the start of a symbol as a compiler prefix, so a function inlined from a
# module whose path starts with go. loses its package: on the real cert-manager webhook (review
# run of 2026-12-15), go.uber.org/zap v1.27.1 has AddCallerSkip only as {"name":"AddCallerSkip"},
# beside AddCallerSkip.func1 and Any with their package; those three items are taken as they are.
# Made up for this case: GO-2026-9995, listing go.uber.org/zap AddCallerSkip, with a finding for
# the module. Whether the binary holds that function cannot be read, so the row is not measured,
# its reason naming AddCallerSkip and its missing package; read by package alone it would say
# package present, no listed function, an absence nobody measured.
name="a listed function in the extract without its package (go.uber.org/zap AddCallerSkip): not measured, the reason naming it, never package present, no listed function"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"name":"AddCallerSkip"},{"pkg":"go.uber.org/zap","name":"AddCallerSkip.func1"},{"pkg":"go.uber.org/zap","name":"Any"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9995","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: an advisory listing a function of a module whose path starts with go.","details":"Made up for this suite","affected":[{"package":{"name":"go.uber.org/zap","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"1.28.0"}]}],"ecosystem_specific":{"imports":[{"path":"go.uber.org/zap","symbols":["AddCallerSkip"]}]}}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-9995","review_status":"REVIEWED"}}}'
  finding_module GO-2026-9995 go.uber.org/zap v1.27.1 v1.28.0
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-9995" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-9995" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-9995, wanted 1" "$sec"
elif grep -qF -e "package present, no listed function" -e "no listed package present" -e "listed functions present" <<<"$rows"; then fail "$name" "the row answers as if the extract could say whether AddCallerSkip is held" "$rows"
elif ! grep -qF -- "not measured" <<<"$rows"; then fail "$name" "the row does not answer 'not measured'" "$rows"
elif ! grep -qE -- 'not measured[^|]*AddCallerSkip' <<<"$rows" || ! grep -qE -- 'not measured[^|]*package' <<<"$rows"; then fail "$name" "the not-measured reason does not name AddCallerSkip and its missing package" "$rows"
else pass "$name"; fi

# 21: the rule of case 20 holds for packages under go. only, as a pin (FR-4). govulncheck loses
# the package of a symbol whose package path starts with go., and of no other, so an item without
# its package can never be one of encoding/json's. Go's real GO-2026-7038 with its findings for
# stdlib v1.27.4 (the reviewer's webhook run of 2026-12-15) lists encoding/json Decoder.Decode and
# Unmarshal, and encoding/json/v2 Marshal, Unmarshal and others. The extract holds encoding/json
# Valid with its package, and Unmarshal and Marshal without one, as the webhook holds
# go.yaml.in/yaml functions of those names. The row is answered by package, package present, no
# listed function, never not measured. It passed when written.
name="GO-2026-7038 with items Unmarshal and Marshal without a package: encoding/json is no go. package, so package present, no listed function, never not measured"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"name":"Unmarshal"},{"name":"Marshal"},{"pkg":"encoding/json","name":"Valid"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' \
    '{"osv":{"schema_version":"1.3.1","id":"GO-2026-7038","modified":"0001-01-01T00:00:00Z","published":"0001-01-01T00:00:00Z","aliases":["CVE-2026-97050"],"summary":"Excessive memory consumption from unused JSON errors in decoding in encoding/json","details":"When using the ReportErrorsWithLegacySemantics(true) option (always set by encoding/json, off by default in encoding/json/v2), a malicious input could cause decoding to construct a large number of error values, leading to CPU and/or memory consumption disproportionate to the input size.","affected":[{"package":{"name":"stdlib","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.27.0-0"},{"fixed":"1.27.5"}]}],"ecosystem_specific":{"imports":[{"path":"encoding/json","symbols":["Decoder.Decode","Unmarshal"]}]}},{"package":{"name":"stdlib","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"1.27.0-0"},{"fixed":"1.27.5"}]}],"ecosystem_specific":{"imports":[{"path":"encoding/json/v2","symbols":["Marshal","MarshalEncode","MarshalWrite","Unmarshal","UnmarshalDecode","UnmarshalRead","newUnmarshalErrorAfter","newUnmarshalErrorBefore"]}]}}],"references":[{"type":"FIX","url":"https://go.dev/cl/870225"},{"type":"FIX","url":"https://go.dev/cl/871243"},{"type":"REPORT","url":"https://go.dev/issue/83251"},{"type":"WEB","url":"https://groups.google.com/g/golang-announce/c/m-SiZ8ZdQyI"}],"credits":[{"name":"Anthropic and Ada Logics"}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-7038","review_status":"REVIEWED"}}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4"}]}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4","package":"encoding/json/v2"}]}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4","package":"encoding/json"}]}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4","package":"encoding/json","function":"Unmarshal"}]}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4","package":"encoding/json/v2","function":"Unmarshal"}]}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4","package":"encoding/json/v2","function":"Marshal"}]}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4","package":"encoding/json/v2","function":"MarshalEncode"}]}}' \
    '{"finding":{"osv":"GO-2026-7038","fixed_version":"v1.27.5","trace":[{"module":"stdlib","version":"v1.27.4","package":"encoding/json","function":"Decode","receiver":"Decoder"}]}}'
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-7038" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-7038" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-7038, wanted 1" "$sec"
elif grep -qF -- "not measured" <<<"$rows"; then fail "$name" "the row is not measured because of items without a package, which cannot be encoding/json's" "$rows"
elif ! grep -qF -- "package present, no listed function" <<<"$rows"; then fail "$name" "the row does not answer 'package present, no listed function'" "$rows"
elif grep -qF -e "Unmarshal" -e "Marshal" <<<"$rows"; then fail "$name" "the row names a function the binary does not hold under its package" "$rows"
else pass "$name"; fi

# 22: an import under go. that lists its whole package (FR-4, Req 6.16). Made up for this case:
# GO-2026-9994 of go.yaml.in/yaml/v3, one import {path: go.yaml.in/yaml/v3} and no symbols, with
# a finding for the module. The extract holds no function of that package with its package, but
# items without one, Unmarshal and Node.Decode, and encoding/json Marshal. Any of those items may
# be a function of go.yaml.in/yaml/v3 whose package govulncheck lost, so no listed package present
# would be an all-clear nobody measured: the row is not measured, its reason saying the extract
# names functions without their package.
name="a whole-package import under go. and items without a package: not measured, the reason saying so, never no listed package present"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/grafana"
extract_json '[{"name":"Unmarshal"},{"name":"Node.Decode"},{"pkg":"encoding/json","name":"Marshal"}]' > "$SB/grafana/extract.json"
{ scan_head; printf '%s\n' '{"osv":{"schema_version":"1.3.1","id":"GO-2026-9994","modified":"2026-12-15T00:00:00Z","published":"2026-12-15T00:00:00Z","summary":"Made up for this suite: an advisory listing a whole package under go.","details":"Made up for this suite","affected":[{"package":{"name":"go.yaml.in/yaml/v3","ecosystem":"Go"},"ranges":[{"type":"SEMVER","events":[{"introduced":"0"},{"fixed":"3.0.5"}]}],"ecosystem_specific":{"imports":[{"path":"go.yaml.in/yaml/v3"}]}}],"database_specific":{"url":"https://pkg.go.dev/vuln/GO-2026-9994","review_status":"REVIEWED"}}}'
  finding_module GO-2026-9994 go.yaml.in/yaml/v3 v3.0.4 v3.0.5
} > "$SB/grafana/scan.json"
run "$GRAFANA_BIN=$SB/grafana"
sec=$(section "$GRAFANA_BIN")
rows=$(grep -F -- "GO-2026-9994" <<<"$sec")
nrows=$(grep -cF -- "GO-2026-9994" <<<"$sec")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $REPORT is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif [ "$nrows" -ne 1 ]; then fail "$name" "$nrows line(s) in the binary's section carry GO-2026-9994, wanted 1" "$sec"
elif grep -qF -e "no listed package present" -e "package present, no listed function" -e "listed functions present" <<<"$rows"; then fail "$name" "the row answers as if the extract could say whether go.yaml.in/yaml/v3 is held" "$rows"
elif ! grep -qF -- "not measured" <<<"$rows"; then fail "$name" "the row does not answer 'not measured'" "$rows"
elif ! grep -qE -- 'not measured[^|]*without[^|]*package' <<<"$rows"; then fail "$name" "the not-measured reason does not say the extract names functions without their package" "$rows"
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $TOTAL go-function-report tests failed"; exit 1; fi
echo "all $TOTAL go-function-report tests passed"
