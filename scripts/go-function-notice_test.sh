#!/usr/bin/env bash
# Tests for scripts/go-function-notice.sh: one notice for each Go binary of a
# report, its answers counted and every row of its table named (Req 6.77).
#
# The script is given <reference> <report.md>:
#   <reference>  what the notices name the image by;
#   <report.md>  what scripts/go-function-report.sh wrote: per binary a line
#                '#### `<label>`', then its table, or a 'not measured: <reason>'
#                line, or the sentence that no advisory affects it.
# Its stdout is one line per binary, in the report's order:
#   ::notice::<reference>: <label>: <p> listed functions present, <k> package
#   present without a listed function, <a> no listed package present, <n> not
#   measured<names>                                            (one line)
# <names> is '; <id> (<aliases>): <answer>' for each row, without the brackets
# where the row has no alias; ids starting with x_ first, then the newest first
# by year and number. The reason of a 'not measured' row is left to the report.
# The line without '::notice::' is at most 4000 bytes: what does not fit is
# counted by a last part '; <n> of <m> advisories left out'.
# x_ ids among themselves are ordered the same way.
# A row that cannot be read, or a binary with an '> **input error**' line of the
# report, is exit 1, one '::error::go-function-notice: ' line naming the binary
# and no notice at all. So are an input error before any binary, and a report
# with no binary, which have none to name. A missing or empty report, or a wrong
# call, is exit 2.
#
# Each case has a sandbox of its own. The script runs under C.UTF-8, the suite
# under C, so that every length the suite takes is a length in bytes.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
# shellcheck disable=SC2016  # the backticks of a report's heading are text, not a command
set -u
export LC_ALL=C
HERE="$(cd "$(dirname "$0")" && pwd)"
NOTICE="$HERE/go-function-notice.sh"
REAL="$HERE/testdata/go-function-notice/report-grafana-13.1.7.md"
REF="registry.example/dhc/app@sha256:0000000000000000000000000000000000000000000000000000000000000000"
LIMIT=4000
FAILURES=0
PASSES=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

pass() { echo "ok   $1"; PASSES=$((PASSES+1)); }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
# short <text>: a long line by its two ends and its length, for a failure.
short() {
  if [ "${#1}" -le 400 ]; then printf '%s' "$1"
  else printf '%s [...] %s (%d bytes)' "${1:0:200}" "${1: -160}" "${#1}"; fi
}
shorts() { local line; while IFS= read -r line; do short "$line"; echo; done <<<"$1"; }

fresh() { SB=$(mktemp -d "$TMP/case.XXXXXX"); REPORT="$SB/report.md"; : > "$REPORT"; }
# The report, written as scripts/go-function-report.sh writes it.
heading() { printf '#### `%s`\n\n' "$1" >> "$REPORT"; }
table_head() {
  printf '| Answer | Advisory | Aliases | Source | Modules | Functions |\n| --- | --- | --- | --- | --- | --- |\n' >> "$REPORT"
}
row() { # <answer> <id> <aliases>
  local source="Go's database" held=""
  case "$2" in x_*) source="triage/go-advisories" ;; esac
  [ "$1" != "listed functions present" ] || held="example.com/mod/pkg.F, example.com/mod/pkg.T.M"
  printf '| %s | %s | %s | %s | example.com/mod v1.0.0, stdlib v1.26.6 | %s |\n' "$1" "$2" "$3" "$source" "$held" >> "$REPORT"
}
table_end() { echo >> "$REPORT"; }

# head_of <reference> <label> <p> <k> <a> <n>: a notice up to 'not measured'.
head_of() {
  printf '::notice::%s: %s: %d listed functions present, %d package present without a listed function, %d no listed package present, %d not measured' "$@"
}
# bytes_of <line>: the length of the message, the line without '::notice::'.
bytes_of() { local message=${1#::notice::}; echo "${#message}"; }

# run [<argument>...]: the script with these arguments, "$REF" "$REPORT" when
# none is given.
run() {
  [ $# -gt 0 ] || set -- "$REF" "$REPORT"
  invoke "$@"
}
# invoke [<argument>...]: the script with exactly these arguments.
invoke() {
  env LC_ALL=C.UTF-8 "$NOTICE" "$@" > "$SB/stdout" 2>"$SB/stderr"; RC=$?
  OUT=$(cat "$SB/stdout"); ERR=$(cat "$SB/stderr")
}
# check_lines <label> <line>...: exit 0 and stdout is exactly these lines.
check_lines() {
  local label=$1; shift
  if [ "$RC" -eq 0 ] && printf '%s\n' "$@" | cmp -s - "$SB/stdout"; then pass "$label"
  else
    fail "$label" "rc=$RC, want 0" "want:" "$(shorts "$(printf '%s\n' "$@")")" "got:" "$(shorts "$OUT")" \
      "stderr: $(short "$ERR")"
  fi
}

# rows_of <n>: the rows of a binary with n advisories, GO-2026-1001 and up, in
# the report's order; answers and alias lists vary, so the parts vary in length.
# Sets PARTS, each row's part in the notice's order (newest first), and P K A N.
rows_of() {
  local i id aliases answer
  PARTS=(); P=0; K=0; A=0; N=0
  for ((i=1; i<=$1; i++)); do
    id="GO-2026-$((1000 + i))"
    case $((i % 3)) in
      0) aliases="" ;;
      1) aliases="CVE-2026-$((2000 + i))" ;;
      2) aliases="CVE-2026-$((2000 + i)), GHSA-aaaa-bbbb-$((3000 + i))" ;;
    esac
    case $((i % 4)) in
      0) answer="listed functions present"; P=$((P+1)); row "$answer" "$id" "$aliases" ;;
      1) answer="package present, no listed function"; K=$((K+1)); row "$answer" "$id" "$aliases" ;;
      2) answer="no listed package present"; A=$((A+1)); row "$answer" "$id" "$aliases" ;;
      3) answer="not measured"; N=$((N+1))
         row "not measured: the advisory names no function" "$id" "$aliases" ;;
    esac
    PARTS=("; $id${aliases:+ ($aliases)}: $answer" "${PARTS[@]}")
  done
}
# binary <label> <n>: a section with a table of rows_of <n>.
binary() { heading "$1"; table_head; rows_of "$2"; table_end; }

# expect <head>: the line the limit rule gives for <head> and PARTS: every part
# when the message fits, else the most leading parts that fit together with the
# part that counts the others. Sets WANT, NAMED and LEFT.
expect() {
  local total=${#PARTS[@]} joined="" k
  WANT="$1$(printf '%s' "${PARTS[@]}")"; NAMED=$total; LEFT=0
  [ "$(bytes_of "$WANT")" -gt "$LIMIT" ] || return 0
  for ((k=0; k<total; k++)); do
    local line="$1$joined; $((total - k)) of $total advisories left out"
    [ "$(bytes_of "$line")" -le "$LIMIT" ] || break
    WANT=$line; NAMED=$k; LEFT=$((total - k))
    joined+=${PARTS[k]}
  done
}
# padded <bytes>: $REF made that many bytes longer.
padded() { local pad; printf -v pad '%*s' "$1" ''; printf '%s%s' "$REF" "${pad// /x}"; }

# today's notice: the awk program of scripts/go-function-published.sh below "One
# notice per Go binary", copied here as it stood when this script took over.
today() { # <reference> <report>
  awk -v ref="$1" '
    function flush() { if (label != "") printf "::notice::%s: %s: %d listed functions present, %d package present without a listed function, %d no listed package present, %d not measured%s\n", ref, label, p, k, a, n, own; }
    /^#### / { flush(); label = $0; sub(/^#### `/, "", label); sub(/`$/, "", label); p = k = a = n = 0; own = ""; next }
    /^\| listed functions present \|/ { p++ }
    /^\| package present, no listed function \|/ { k++ }
    /^\| no listed package present \|/ { a++ }
    /^\| not measured/ || /^not measured: / { n++ }
    /^\| [^|]*\| x_/ { split($0, c, "|"); gsub(/^ +| +$/, "", c[2]); gsub(/^ +| +$/, "", c[3]); own = own "; " c[3] ": " c[2] }
    END { flush() }' "$2"
}
# check_counts <label> <report>: after run, each line up to its first ';' is
# today's line up to its first ';'.
check_counts() {
  local want got
  want=$(today "$REF" "$2" | sed 's/;.*//'); got=$(sed 's/;.*//' "$SB/stdout")
  [ "$RC" -eq 0 ] && [ -n "$want" ] && [ "$got" = "$want" ] && pass "$1" \
    || fail "$1" "rc=$RC" "want:" "$want" "got:" "$(shorts "$got")" "stderr: $(short "$ERR")"
}

# case 1: every row is named: identifier, aliases, answer; x_ first, then the
# newest. The counts before them are today's (case 13).
case1_report() {
  heading usr/bin/app; table_head
  row "listed functions present" GO-2026-9901 CVE-2026-999674
  row "no listed package present" GO-2026-9902 ""
  row "listed functions present" x_DHC-2026-137181 "CVE-2026-137181, GHSA-637h-v79h-mvqf"
  table_end
}
fresh; case1_report
run
check_lines "case 1, three rows: the whole line, every row named, order x_, 9902, 9901" \
  "$(head_of "$REF" usr/bin/app 2 0 1 0); x_DHC-2026-137181 (CVE-2026-137181, GHSA-637h-v79h-mvqf): listed functions present; GO-2026-9902: no listed package present; GO-2026-9901 (CVE-2026-999674): listed functions present"
check_counts "case 13, the three rows of case 1: the counts agree with today's awk" "$REPORT"

# case 2: the reason of a 'not measured' row stays in the report; its '|' and
# ';' shift no column.
reason="not measured: the part for a | b; c names 3 not measured"
fresh; heading usr/bin/app; table_head
row "$reason" GO-2026-9903 CVE-2026-999675
table_end
run
check_lines "case 2, a reason with '|' and ';': '<id> (<alias>): not measured', counted once" \
  "$(head_of "$REF" usr/bin/app 0 0 0 1); GO-2026-9903 (CVE-2026-999675): not measured"
fresh; heading usr/bin/app; table_head
row "no listed package present" GO-2026-9904 ""
row "$reason" x_DHC-2026-1 CVE-2026-999676
table_end
run
check_lines "case 2, the same reason on an x_ row: still named first, under its id and alias" \
  "$(head_of "$REF" usr/bin/app 0 0 1 1); x_DHC-2026-1 (CVE-2026-999676): not measured; GO-2026-9904: no listed package present"

# case 3: a hundred rows do not fit: what does not is counted, inside the limit.
fresh; binary usr/bin/app 100
head=$(head_of "$REF" usr/bin/app "$P" "$K" "$A" "$N")
expect "$head"
run
check_lines "case 3, a hundred rows: the whole line, as many named as fit" "$WANT"
size=$(bytes_of "$OUT")
[ "$RC" -eq 0 ] && [[ "$OUT" == "::notice::"* ]] && [ "$size" -le "$LIMIT" ] \
  && pass "case 3, a hundred rows: the message is at most $LIMIT bytes" \
  || fail "case 3, a hundred rows: no message of at most $LIMIT bytes" "rc=$RC, $size bytes"
left=0
[[ "$OUT" =~ \;\ ([0-9]+)\ of\ 100\ advisories\ left\ out$ ]] && left=${BASH_REMATCH[1]}
named=$(grep -oE '; GO-2026-[0-9]+' <<<"$OUT" | grep -c .)
[ "$left" -gt 0 ] && [ $((named + left)) -eq 100 ] \
  && pass "case 3, a hundred rows: the last part counts the left-out rows, $named named + $left left out = 100" \
  || fail "case 3, a hundred rows: named + left out is not 100" "named=$named left=$left" "got: $(short "$OUT")"
[[ "$OUT" == *"; GO-2026-1100"* ]] && [[ "$OUT" != *"GO-2026-1001"* ]] \
  && pass "case 3, a hundred rows: the newest is named, the oldest is not" \
  || fail "case 3, a hundred rows: the newest is not named, or the oldest is" "got: $(short "$OUT")"
# One row more in front of the count, which then counts one less.
more=$LIMIT
if [ "$left" -gt 0 ]; then
  tail="; $left of 100 advisories left out"
  wider="${OUT%"$tail"}${PARTS[named]:-}; $((left - 1)) of 100 advisories left out"
  more=$(bytes_of "$wider")
fi
[ "$left" -gt 0 ] && [ "$more" -gt "$LIMIT" ] \
  && pass "case 3, a hundred rows: naming the next row would not have fit ($more bytes)" \
  || fail "case 3, a hundred rows: the next row would still fit, or nothing is counted" "with it: $more bytes"
# The limit to the byte: the reference grows until the cut line is exactly full,
# then by one more.
expect "$head"
spare=$((LIMIT - $(bytes_of "$WANT"))); full=$NAMED
for grown in "$spare" $((spare + 1)); do
  ref=$(padded "$grown")
  expect "$(head_of "$ref" usr/bin/app "$P" "$K" "$A" "$N")"
  run "$ref" "$REPORT"
  check_lines "case 3, the reference $grown bytes longer: $NAMED named (before: $full), $(bytes_of "$WANT") bytes" "$WANT"
done
# Bytes, not characters: a reference with two-byte characters.
ref="registry.example/$(printf 'é%.0s' {1..300})"
expect "$(head_of "$ref" usr/bin/app "$P" "$K" "$A" "$N")"
run "$ref" "$REPORT"
check_lines "case 3, a reference of two-byte characters: the limit is bytes, $NAMED named" "$WANT"

# case 4: the largest number of rows that fits whole, and one more. The number
# is found here, by trying, from the lengths alone.
whole=0
fresh
for ((n=1; n<=100; n++)); do
  rows_of "$n"
  expect "$(head_of "$REF" usr/bin/app "$P" "$K" "$A" "$N")"
  [ "$LEFT" -eq 0 ] || break
  whole=$n
done
fresh; binary usr/bin/app "$whole"
head=$(head_of "$REF" usr/bin/app "$P" "$K" "$A" "$N")
expect "$head"
run
check_lines "case 4, $whole rows, the most that fit: every row named, no 'left out'" "$WANT"
spare=$((LIMIT - $(bytes_of "$WANT")))
ref=$(padded "$spare")
expect "$(head_of "$ref" usr/bin/app "$P" "$K" "$A" "$N")"
run "$ref" "$REPORT"
check_lines "case 4, $whole rows in a message of exactly $(bytes_of "$WANT") bytes: whole, $LEFT left out" "$WANT"
ref=$(padded $((spare + 1)))
expect "$(head_of "$ref" usr/bin/app "$P" "$K" "$A" "$N")"
run "$ref" "$REPORT"
check_lines "case 4, $whole rows, one byte too many: $LEFT left out" "$WANT"
fresh; binary usr/bin/app $((whole + 1))
expect "$(head_of "$REF" usr/bin/app "$P" "$K" "$A" "$N")"
run
check_lines "case 4, $((whole + 1)) rows, one more than fit: $LEFT of $((whole + 1)) left out" "$WANT"

# case 5: newest first by number, not by text. The report's order is the text's.
fresh; heading usr/bin/app; table_head
row "no listed package present" GO-2025-20000 ""
row "no listed package present" GO-2026-10000 ""
row "no listed package present" GO-2026-9999 ""
table_end
run
check_lines "case 5, numbers of five digits: 10000, 9999, then 2025-20000" \
  "$(head_of "$REF" usr/bin/app 0 0 3 0); GO-2026-10000: no listed package present; GO-2026-9999: no listed package present; GO-2025-20000: no listed package present"

# The hand-written ids among themselves go by number too, not by text.
fresh; heading usr/bin/app; table_head
row "no listed package present" GO-2026-9999 ""
row "no listed package present" x_DHC-2025-999999 ""
row "no listed package present" x_DHC-2026-137181 ""
row "no listed package present" x_DHC-2026-20000 ""
row "no listed package present" x_DHC-2026-9999 ""
table_end
run
check_lines "case 5, x_ ids among themselves: 137181, 20000, 9999, then 2025, all before GO-" \
  "$(head_of "$REF" usr/bin/app 0 0 5 0); x_DHC-2026-137181: no listed package present; x_DHC-2026-20000: no listed package present; x_DHC-2026-9999: no listed package present; x_DHC-2025-999999: no listed package present; GO-2026-9999: no listed package present"

# case 6: each binary's line has its own limit: a cut one, then a whole one.
fresh; binary usr/bin/first 100
expect "$(head_of "$REF" usr/bin/first "$P" "$K" "$A" "$N")"
first=$WANT
binary usr/bin/second 30
expect "$(head_of "$REF" usr/bin/second "$P" "$K" "$A" "$N")"
run
check_lines "case 6, the first binary cut, the second whole" "$first" "$WANT"

# check_red <label> [<binary>]: after run, exit 1, exactly one error line, which
# names <binary> where one is given, and nothing on stdout.
check_red() {
  local named
  named=$(grep '^::error::go-function-notice: ' <<<"$ERR")
  [ "$RC" -eq 1 ] && [ ! -s "$SB/stdout" ] && [ "$(grep -c . <<<"$named")" -eq 1 ] && grep -qF -- "${2:-}" <<<"$named" \
    && pass "$1: exit 1, one error line${2:+ naming $2}, nothing on stdout" \
    || fail "$1: not exit 1 with one error line${2:+ naming $2} and nothing on stdout" \
         "rc=$RC" "stdout: $(shorts "$OUT")" "stderr: $(short "$ERR")"
}

# case 7: a row that cannot be read: exit 1, one error line naming its binary,
# and no notice, not even for the binaries that are fine.
check_refused() { # <label> <the bad row, whole>
  fresh
  heading usr/bin/good; table_head; row "listed functions present" GO-2026-9901 CVE-2026-999674; table_end
  heading usr/bin/bad; table_head; row "no listed package present" GO-2026-9902 ""; printf '%s\n' "$2" >> "$REPORT"; table_end
  heading usr/bin/after; table_head; row "no listed package present" GO-2026-9904 ""; table_end
  run
  check_red "$1" usr/bin/bad
}
check_refused "case 7, an unknown answer" \
  "| listed functions maybe | GO-2026-9905 | CVE-2026-999677 | Go's database | example.com/mod v1.0.0 |  |"
check_refused "case 7, an answer that only begins like a known one" \
  "| listed functions present, probably | GO-2026-9905 |  | Go's database | example.com/mod v1.0.0 |  |"
check_refused "case 7, a row one column short" \
  "| listed functions present | GO-2026-9905 | CVE-2026-999677 | Go's database | example.com/mod v1.0.0 |"
check_refused "case 7, a row of three columns" \
  "| listed functions present | GO-2026-9905 | CVE-2026-999677 |"

# case 8: no report to read, or a wrong call: exit 2, said on stderr only.
check_usage() { # <label> [<argument>...]
  local label=$1; shift
  invoke "$@"
  [ "$RC" -eq 2 ] && [ -s "$SB/stderr" ] && [ ! -s "$SB/stdout" ] \
    && pass "$label: exit 2, a message on stderr, nothing on stdout" \
    || fail "$label: not exit 2 with a message on stderr and nothing on stdout" \
         "rc=$RC" "stdout: $(shorts "$OUT")" "stderr: $(short "$ERR")"
}
fresh; rm "$REPORT"
check_usage "case 8, a missing report" "$REF" "$REPORT"
fresh
check_usage "case 8, an empty report" "$REF" "$REPORT"
fresh; case1_report
check_usage "case 8, no argument"
check_usage "case 8, one argument" "$REF"
check_usage "case 8, three arguments" "$REF" "$REPORT" extra

# case 9: a binary the step refused has no table: one not measured, no name.
fresh; heading usr/bin/refused
printf 'not measured: stripped, and no symbol table | could be restored; go1.21\n\n' >> "$REPORT"
run
check_lines "case 9, a refused binary: 1 not measured, nothing named" \
  "$(head_of "$REF" usr/bin/refused 0 0 0 1)"

# case 10: a binary no advisory affects: every count 0, no name.
unaffected="_no advisory affects the versions of this binary's modules._"
fresh; heading usr/bin/quiet
printf '%s\n\n' "$unaffected" >> "$REPORT"
run
check_lines "case 10, a binary no advisory affects: all counts 0, nothing named" \
  "$(head_of "$REF" usr/bin/quiet 0 0 0 0)"

# case 11: one line per binary, in the report's order, each with its own rows.
fresh
heading usr/bin/zeta; table_head; row "listed functions present" GO-2026-9901 CVE-2026-999674; table_end
heading usr/bin/alpha; table_head; row "package present, no listed function" GO-2026-9902 ""; table_end
run
check_lines "case 11, two binaries: two lines in the report's order" \
  "$(head_of "$REF" usr/bin/zeta 1 0 0 0); GO-2026-9901 (CVE-2026-999674): listed functions present" \
  "$(head_of "$REF" usr/bin/alpha 0 1 0 0); GO-2026-9902: package present, no listed function"

# case 12: the longest real report known (testdata/go-function-notice/README.txt):
# 42 rows of grafana's server, every id and alias named, nothing left out.
fresh
REF="ghcr.io/mm-weber/dhc/grafana@sha256:21a685eeeb8395117781098f0ecb34007e55c7e04fe4c81f1cd95af59d170d20"
# Its rows as <id>\t<aliases>\t<answer>, newest first; columns from the right.
awk -F'|' '
  function trim(s) { gsub(/^ +| +$/, "", s); return s }
  /^\| / && !/^\| (Answer|---) / { answer = trim($2); if (answer ~ /^not measured: /) answer = "not measured"
    printf "%s\t%s\t%s\n", trim($(NF-5)), trim($(NF-4)), answer }' "$REAL" | sort -t- -k2,2nr -k3,3nr > "$SB/rows"
names=""; wanted=()
while IFS= read -r line; do
  id=${line%%$'\t'*}; rest=${line#*$'\t'}; aliases=${rest%%$'\t'*}; answer=${rest#*$'\t'}
  names+="; $id${aliases:+ ($aliases)}: $answer"
  wanted+=("$id")
  for alias in ${aliases//,/ }; do wanted+=("$alias"); done
done < "$SB/rows"
rows=$(grep -c . "$SB/rows")
run "$REF" "$REAL"
missing=()
for one in "${wanted[@]}"; do [[ "$OUT" == *"$one"* ]] || missing+=("$one"); done
[ "$RC" -eq 0 ] && [ "$(grep -c . "$SB/stdout")" -eq 1 ] && [[ "$OUT" == "::notice::$REF: usr/share/grafana/bin/grafana: "* ]] \
  && pass "case 12, the real report: one line, for usr/share/grafana/bin/grafana" \
  || fail "case 12, the real report: not one line for its binary" "rc=$RC" "got: $(shorts "$OUT")" "stderr: $(short "$ERR")"
[ "$rows" -eq 42 ] && [ "${#missing[@]}" -eq 0 ] \
  && pass "case 12, the real report: all 42 ids and each of their aliases are named" \
  || fail "case 12, the real report: ids or aliases are missing" "rows=$rows missing=${#missing[@]} of ${#wanted[@]}: ${missing[*]:0:6}"
size=$(bytes_of "$OUT")
[[ "$OUT" == "::notice::"* ]] && [[ "$OUT" != *"left out"* ]] && [ "$size" -le "$LIMIT" ] \
  && pass "case 12, the real report: nothing left out, $size bytes" \
  || fail "case 12, the real report: left out, or over $LIMIT bytes, or no notice" "$size bytes: $(short "$OUT")"
check_lines "case 12, the real report: the whole line, newest first" \
  "$(today "$REF" "$REAL" | sed 's/;.*//')$names"
check_counts "case 13, the real report: the counts agree with today's awk" "$REAL"

# case 14: a binary the report could not read has an input error in place of its
# table. Counted as it stands it would read like a clean binary, so it is red.
# The line is as scripts/go-function-report.sh writes it.
input_error() { printf '> **input error**: %s\n\n' "$1" >> "$REPORT"; }
empty_scan='`scan.json` is empty: govulncheck wrote nothing to it, so it did not run'
fresh
heading usr/bin/good; table_head; row "listed functions present" GO-2026-9901 CVE-2026-999674; table_end
heading usr/bin/unread; input_error "$empty_scan"
heading usr/bin/after; table_head; row "no listed package present" GO-2026-9904 ""; table_end
run
check_red "case 14, a binary with an input error" usr/bin/unread
# A bad argument of the report has no heading; first in the report, no label.
fresh
input_error 'argument `usr/bin/app` is not `<label>=<directory>`, so nothing was read for it'
heading usr/bin/good; table_head; row "listed functions present" GO-2026-9901 CVE-2026-999674; table_end
run
check_red "case 14, an input error before any heading"
fresh
input_error 'argument `usr/bin/app` is not `<label>=<directory>`, so nothing was read for it'
run
check_red "case 14, an input error and no heading at all"

# case 15: a caller always passes at least one binary, so a report that names
# none is not a report of them.
fresh; echo "no section of any binary" > "$REPORT"
run
check_red "case 15, a report of one plain line and no heading"
fresh; table_head; row "listed functions present" GO-2026-9901 CVE-2026-999674; table_end
run
check_red "case 15, a table with no heading"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all $PASSES go-function-notice tests passed"
else echo "$FAILURES test(s) failed, $PASSES passed"; exit 1; fi
