#!/usr/bin/env bash
# Tests for scripts/statement-images.sh, which lists the published images that the statements a
# pull request adds name (Req 6.73; FR-2, task 27.3).
# Contract: statement-images.sh <base-root> [root] prints the published images that the statements
# a pull request adds name, when such a statement says not_affected with the justification
# vulnerable_code_not_in_execute_path: lines <repository><TAB><tag> on standard output, sorted,
# each once, which scripts/image-manifests.sh reads. base-root and root are what
# scripts/lint-vex-append.sh takes: the base of the pull request as files (scripts/base-tree.sh
# writes it) and the head, this repository by default.
# Added has one definition, the append lint's. The script runs
#   scripts/lint-vex-append.sh <base-root> <root>
# with LINT_VEX_APPEND_NEW naming a temporary file and the lint's own output sent to standard
# error, and reads the new claims from that file: one JSON object per line with the keys file, cve,
# product, type, name, version, status and justification. A claim is one statement and one product.
# For each new claim with that status and that justification whose product is a pkg:oci purl, the
# image is found as the rest of the repository finds it (scripts/definition-lib.sh): the
# definitions of the head whose image: ends in the product's name (definitions_publishing), the
# repository being that image: line (published_repository). A claim at a version names
# <repository>:<version>, the version being the tag. A claim without a version speaks for every
# release: it names every tag (published_tags) of each definition of the head that publishes to its
# repository, a runtime and its variant alike. A new claim of another kind names nothing: one with
# another status (fixed, affected, under_investigation), whatever justification it carries, and one
# that says not_affected with another justification. Req 6.73 asks the read for the one kind of
# claim that rests on the function report. A change the append lint refuses is not read: when
# scripts/lint-vex-append.sh ends with any exit code but 0, which claims are new is not settled, so
# the script prints nothing on standard output, lets the lint's own lines through on standard
# error, adds one ::error line of its own there, which names the lint and its exit code, and exits
# 1, whatever the lint's code was. A new claim of the kind that counts whose product names no image
# of this catalogue is reported as not measured, by name, and fails nothing: a product whose purl
# is not of type oci, and a pkg:oci product whose name is the last path segment of no head
# definition's image: line. For each the script prints no line on standard output and one
# ::notice line on standard error, which holds the product's @id as written and says not measured,
# and goes on. scripts/lint-vex-product.sh refuses such a product (Req 6.17); this script only says
# what it did not read. A new claim without a version whose definitions list no tag gets the same
# line: nothing is published for its product, and Req 6.73 asks that it be named.
#
# Nothing is a stand-in here. The script runs the real scripts/lint-vex-append.sh and reads the
# definitions through the real scripts/definition-lib.sh, and a case builds the base and the head
# as two small trees in its sandbox, as scripts/lint-vex-append_test.sh builds its own: the
# definitions (image/<name>/image.yaml with image: and tags:), the policy that names them and the
# statements (triage/vex/<file>). DHC_TODAY is the lint's clock, so no case depends on the day it
# runs. No registry is asked and no network is needed.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
IMAGES="$HERE/statement-images.sh"
FAILURES=0
TOTAL=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { TOTAL=$((TOTAL+1)); echo "ok   $1"; }
fail() { TOTAL=$((TOTAL+1)); echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

# Today, for the lint: it refuses a new claim whose UTC day is later than tomorrow.
export DHC_TODAY=2026-12-24
# The status and the justification whose statements the script lists images for.
STATUS=not_affected
JUSTIFICATION=vulnerable_code_not_in_execute_path

# fresh: a sandbox with an empty base and an empty head, the two roots the script is given.
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  BASE="$SB/base"; HEAD="$SB/head"
  mkdir -p "$BASE" "$HEAD"
}

# definition: the definition $2 of the tree $1, which publishes the repository $3 under the tags
# given: image/$2/image.yaml with its image: line and its tags: list, and its name in the active
# set of the tree's catalogue-policy.yaml. The lint reads that file for its removed list, of which
# there is none here. Given no tag, the definition has no tags: key at all.
definition() { # tree, name, repository, tag...
  local root=$1 name=$2 repository=$3 tag
  shift 3
  mkdir -p "$root/image/$name"
  { printf 'name: %s\nimage: %s\n' "$name" "$repository"
    [ $# -eq 0 ] || printf 'tags:\n'
    for tag in "$@"; do printf '  - %s\n' "$tag"; done
    printf 'platforms:\n  - linux/amd64\n  - linux/arm64\n'
  } > "$root/image/$name/image.yaml"
  [ -f "$root/catalogue-policy.yaml" ] || printf 'active_set:\n' > "$root/catalogue-policy.yaml"
  printf '  - %s\n' "$name" >> "$root/catalogue-policy.yaml"
}

# statement: one OpenVEX statement on standard output, on one line: the vulnerability $1, the
# status $2, the justification $3 (none when it is empty), its own timestamp $4, and one product
# for each @id after that.
statement() { # CVE, status, justification, timestamp, product @id...
  local cve=$1 status=$2 justification=$3 stamp=$4
  shift 4
  jq -cn --arg cve "$cve" --arg status "$status" --arg justification "$justification" --arg stamp "$stamp" '
    {vulnerability: {name: $cve}, status: $status}
    + (if $justification == "" then {} else {justification: $justification} end)
    + {timestamp: $stamp, products: [$ARGS.positional[] | {"@id": .}]}' --args "$@"
}

# vex: the file triage/vex/$2 of the tree $1, an OpenVEX document of the statements on stdin, one
# per line, as statement prints them.
vex() { # tree, file
  mkdir -p "$1/triage/vex"
  jq -s --arg id "https://openvex.dev/docs/${2%.openvex.json}" \
    '{"@context": "https://openvex.dev/ns/v0.2.0", "@id": $id, author: "triage", version: 1, statements: .}' \
    > "$1/triage/vex/$2"
}

# run: the script on the sandbox's base and head; stdout in OUT and, byte for byte, in the file
# $SB/.stdout, stderr in ERR, the exit code in RC.
run() {
  "$IMAGES" "$BASE" "$HEAD" > "$SB/.stdout" 2> "$SB/.stderr"; RC=$?
  OUT=$(cat "$SB/.stdout"); ERR=$(cat "$SB/.stderr")
}

# 1: a claim the pull request adds at a version names that tag of its repository, and a claim the
# base holds already names nothing (FR-2). One definition, grafana, publishes
# ghcr.io/acme/dhc/grafana under two exact tags, in the base and in the head alike; neither tag
# floats as the lint reads it (A4), since neither continues the other. The base holds one statement
# on CVE-2026-1001, not_affected with vulnerable_code_not_in_execute_path, about grafana at the
# older tag. The head keeps it and adds a second of the same kind about grafana at the other tag,
# later than the first and not in the future. The lint counts one new claim, so stdout is exactly
# one line: the repository and the added claim's tag. The older tag is still published in the head,
# so nothing but its claim not being new keeps it off the list.
name="the base holds a claim about an image at one tag and the head adds one at another: stdout is the one line <repository><TAB><the added claim's tag>, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
older=13.1.6-alpine3.23
newer=13.1.7-alpine3.23
qualifier=repository_url=ghcr.io%2Facme%2Fdhc%2Fgrafana
for tree in "$BASE" "$HEAD"; do definition "$tree" grafana "$repo" "$older" "$newer"; done
published=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-01T00:00:00Z "pkg:oci/grafana@$older?$qualifier")
added=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-20T00:00:00Z "pkg:oci/grafana@$newer?$qualifier")
vex "$BASE" CVE-2026-1001.openvex.json <<<"$published"
printf '%s\n' "$published" "$added" | vex "$HEAD" CVE-2026-1001.openvex.json
printf '%s\t%s\n' "$repo" "$newer" > "$SB/want"
run
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $IMAGES is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! cmp -s "$SB/want" "$SB/.stdout"; then fail "$name" "stdout is not exactly the one line of the added claim, its repository and its tag" "--- wanted:" "$(cat "$SB/want")" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 2: a claim without a version names every tag of each definition that publishes to its repository
# (FR-2). Such a claim speaks for every release. Two definitions publish ghcr.io/acme/dhc/valkey, as
# image/valkey and image/valkey-compat do in the catalogue: the runtime under a floating pair and
# an exact tag, its variant under the same three with -compat at the end. A third, grafana,
# publishes another repository under three tags of its own. The base holds one statement, about
# grafana at its exact tag, and the head keeps it: that claim is not new, and no statement the head
# adds names grafana. The head adds one statement in a file of its own, on CVE-2026-2001,
# not_affected with vulnerable_code_not_in_execute_path, about pkg:oci/valkey without a version.
# The lint counts one new claim, so stdout is exactly six lines, the repository with each tag of
# the runtime and of its variant, sorted (LC_ALL=C), and no line for grafana.
name="a new claim without a version about a repository two definitions publish to: stdout is the six lines <repository><TAB><tag>, every tag of both, sorted, and none of a third definition, exit 0"
fresh
repo=ghcr.io/acme/dhc/valkey
runtime=(9-alpine3.23 9.2-alpine3.23 9.2.2-alpine3.23)
compat=(9-alpine3.23-compat 9.2-alpine3.23-compat 9.2.2-alpine3.23-compat)
for tree in "$BASE" "$HEAD"; do
  definition "$tree" valkey "$repo" "${runtime[@]}"
  definition "$tree" valkey-compat "$repo" "${compat[@]}"
  definition "$tree" grafana ghcr.io/acme/dhc/grafana 13-alpine3.23 13.1-alpine3.23 13.1.7-alpine3.23
done
published=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-01T00:00:00Z "pkg:oci/grafana@13.1.7-alpine3.23?repository_url=ghcr.io%2Facme%2Fdhc%2Fgrafana")
added=$(statement CVE-2026-2001 "$STATUS" "$JUSTIFICATION" 2026-12-20T00:00:00Z "pkg:oci/valkey?repository_url=ghcr.io%2Facme%2Fdhc%2Fvalkey")
for tree in "$BASE" "$HEAD"; do vex "$tree" CVE-2026-1001.openvex.json <<<"$published"; done
vex "$HEAD" CVE-2026-2001.openvex.json <<<"$added"
for tag in "${runtime[@]}" "${compat[@]}"; do printf '%s\t%s\n' "$repo" "$tag"; done | LC_ALL=C sort > "$SB/want"
run
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $IMAGES is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! cmp -s "$SB/want" "$SB/.stdout"; then fail "$name" "stdout is not exactly the six lines, the repository with every tag of the two definitions that publish to it, sorted" "--- wanted:" "$(cat "$SB/want")" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 3: only a new claim that says not_affected with vulnerable_code_not_in_execute_path names an
# image (FR-2): Req 6.73 asks the read for the one kind of claim that rests on the function report.
# One definition, grafana, publishes eight exact tags. The base holds one statement about grafana
# at the first of them, and the head keeps it. The head adds seven statements on CVE-2026-3001 in a
# file of their own, each about grafana at a tag of its own, so that a line on stdout shows by its
# tag which kind of claim was named:
#   three with another status: fixed, affected and under_investigation. Each carries the
#     justification that counts, as a statement does whose status moved on and whose justification
#     was left behind, so nothing but its status keeps it off the list;
#   three that say not_affected with another justification: vulnerable_code_not_present,
#     component_not_present and inline_mitigations_already_exist;
#   one of the kind that counts.
# The lint counts seven new claims, and stdout is exactly one line: the repository and the tag of
# the seventh.
name="new claims of seven kinds, each about an image at a tag of its own: stdout is the one line of the claim that says not_affected with vulnerable_code_not_in_execute_path, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
qualifier=repository_url=ghcr.io%2Facme%2Fdhc%2Fgrafana
kept=13.1.0-alpine3.23
counted=13.1.7-alpine3.23
# The claims the head adds: the tag, the status and the justification of each.
kinds="13.1.1-alpine3.23 fixed $JUSTIFICATION
13.1.2-alpine3.23 affected $JUSTIFICATION
13.1.3-alpine3.23 under_investigation $JUSTIFICATION
13.1.4-alpine3.23 $STATUS vulnerable_code_not_present
13.1.5-alpine3.23 $STATUS component_not_present
13.1.6-alpine3.23 $STATUS inline_mitigations_already_exist
$counted $STATUS $JUSTIFICATION"
mapfile -t tags < <(cut -d' ' -f1 <<<"$kinds")
for tree in "$BASE" "$HEAD"; do definition "$tree" grafana "$repo" "$kept" "${tags[@]}"; done
published=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-01T00:00:00Z "pkg:oci/grafana@$kept?$qualifier")
for tree in "$BASE" "$HEAD"; do vex "$tree" CVE-2026-1001.openvex.json <<<"$published"; done
while read -r tag status justification; do
  statement CVE-2026-3001 "$status" "$justification" 2026-12-20T00:00:00Z "pkg:oci/grafana@$tag?$qualifier"
done <<<"$kinds" | vex "$HEAD" CVE-2026-3001.openvex.json
printf '%s\t%s\n' "$repo" "$counted" > "$SB/want"
run
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $IMAGES is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! cmp -s "$SB/want" "$SB/.stdout"; then fail "$name" "stdout is not exactly the one line of the claim that counts; a line at another tag names a claim of another kind" "--- the claims added, each with its tag, its status and its justification:" "$kinds" "--- wanted:" "$(cat "$SB/want")" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
else pass "$name"; fi

# 4: a change the append lint refuses is not read, by name. Which claims are new is not settled
# then, so no image is listed for it. The fixture is case 1's but for one timestamp: the statement
# the head adds about grafana at the other tag carries the timestamp of the base's statement, as
# one does that was copied from it with only its tag changed. It is of the kind that counts and its
# tag is published, so nothing but the lint's refusal keeps it off the list: the lint's A2 refuses
# a new claim that is not later than a published claim about the same CVE and product, with one
# ::error line and exit 1. The script exits 1, stdout is empty, and stderr holds the lint's own
# ::error line for that claim and, as its last line, the script's own, which names the lint and its
# exit code. set -e alone would end the script with the lint's exit code, which is 1 here too, so
# it is that last line that tells a refusal by name from a script that just stopped.
name="the head adds a claim not later than the base's about the same CVE and product, which the lint refuses: exit 1, stdout empty, stderr the lint's ::error line for that claim and, last, the script's own line naming the lint and its exit 1"
fresh
repo=ghcr.io/acme/dhc/grafana
older=13.1.6-alpine3.23
newer=13.1.7-alpine3.23
qualifier=repository_url=ghcr.io%2Facme%2Fdhc%2Fgrafana
for tree in "$BASE" "$HEAD"; do definition "$tree" grafana "$repo" "$older" "$newer"; done
published=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-01T00:00:00Z "pkg:oci/grafana@$older?$qualifier")
added=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-01T00:00:00Z "pkg:oci/grafana@$newer?$qualifier")
vex "$BASE" CVE-2026-1001.openvex.json <<<"$published"
printf '%s\n' "$published" "$added" | vex "$HEAD" CVE-2026-1001.openvex.json
refusal="::error::statement-images: scripts/lint-vex-append.sh refuses this change (exit 1, its lines above), so the statements it adds are not listed (Req 6.73)"
run
lint_line=$(grep -F -- "::error file=triage/vex/CVE-2026-1001.openvex.json::lint-vex-append: " <<<"$ERR" | grep -F -- "pkg:oci/grafana@$newer?$qualifier")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $IMAGES is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 1 ]; then fail "$name" "exit=$RC, wanted 1" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ -s "$SB/.stdout" ]; then fail "$name" "stdout is not empty: an image is listed for a change the lint refuses" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ -z "$lint_line" ]; then fail "$name" "stderr does not hold the lint's own ::error line for the added claim" "--- stderr:" "$ERR"
elif [ "$(tail -n1 <<<"$ERR")" != "$refusal" ]; then fail "$name" "the last line of stderr is not the script's own, which names the lint and its exit code" "--- wanted as the last line:" "$refusal" "--- stderr:" "$ERR"
else pass "$name"; fi

# 5: a new claim of the kind that counts whose product names no image of this catalogue is reported
# as not measured, by name, and fails nothing (Req 6.73). One definition, grafana, with two exact
# tags. The base holds one statement about grafana at the first, and the head keeps it. The head
# adds one statement on CVE-2026-5001 in a file of its own, not_affected with
# vulnerable_code_not_in_execute_path, about three products, so three claims, in this order:
#   pkg:oci/loki at a version: an OCI purl whose name is the last path segment of no definition's
#     image: line;
#   pkg:oci/grafana at the other tag, which the definition publishes: it gives its line, after a
#     product that gave none, so the script goes on past one;
#   pkg:golang/example.com/mod@v1.2.3: a purl of another type.
# The lint counts three new claims and refuses none: that a product names an image is
# scripts/lint-vex-product.sh's to hold. The script exits 0, stdout is exactly grafana's line, and
# stderr holds exactly two ::notice lines of the script, one for each of the other two products
# with its @id as written. Other lines on stderr, the lint's summary, are let through.
name="one new statement about an image no definition publishes, a published image and a product that is no OCI purl: stdout is the one line of the published image, stderr one ::notice line of not measured for each of the other two with its @id, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
older=13.1.6-alpine3.23
newer=13.1.7-alpine3.23
qualifier=repository_url=ghcr.io%2Facme%2Fdhc%2Fgrafana
unpublished="pkg:oci/loki@3.4.2-alpine3.23?repository_url=ghcr.io%2Facme%2Fdhc%2Floki"
module=pkg:golang/example.com/mod@v1.2.3
for tree in "$BASE" "$HEAD"; do definition "$tree" grafana "$repo" "$older" "$newer"; done
published=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-01T00:00:00Z "pkg:oci/grafana@$older?$qualifier")
added=$(statement CVE-2026-5001 "$STATUS" "$JUSTIFICATION" 2026-12-20T00:00:00Z "$unpublished" "pkg:oci/grafana@$newer?$qualifier" "$module")
for tree in "$BASE" "$HEAD"; do vex "$tree" CVE-2026-1001.openvex.json <<<"$published"; done
vex "$HEAD" CVE-2026-5001.openvex.json <<<"$added"
printf '%s\t%s\n' "$repo" "$newer" > "$SB/want"
said="names no image this catalogue publishes, so nothing is read for it: not measured (Req 6.73)"
want_notices=$(printf '::notice::statement-images: %s %s\n' "$unpublished" "$said" "$module" "$said" | LC_ALL=C sort)
run
notices=$(grep -- '^::notice::' <<<"$ERR" | LC_ALL=C sort)
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $IMAGES is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! cmp -s "$SB/want" "$SB/.stdout"; then fail "$name" "stdout is not exactly the one line of the product a definition publishes" "--- wanted:" "$(cat "$SB/want")" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$notices" != "$want_notices" ]; then fail "$name" "the ::notice lines on stderr are not exactly two, one for each product that names no image" "--- wanted, in any order:" "$want_notices" "--- stderr:" "$ERR"
else pass "$name"; fi

# 6: a new claim without a version about an image whose definitions list no tag is not measured,
# by name (Req 6.73). Such a claim names every tag of its definitions, and here there is none, so
# nothing is published for its product. Two definitions: loki, whose image.yaml has its image: line
# and no tags: key, and grafana, with a floating pair and an exact tag. The base holds one
# statement about grafana at an older release, whose tag the head no longer lists, and the head
# keeps it. The head adds one statement on CVE-2026-6001 in a file of its own, not_affected with
# vulnerable_code_not_in_execute_path, about two products without a version, loki first and grafana
# after it. The lint counts two new claims. The script exits 0, stdout is exactly grafana's three
# lines, and stderr holds exactly one ::notice line of the script, the line every product without
# an image gets, with loki's @id.
name="one new statement without a version about an image whose definition lists no tags and about one with three: stdout is the three lines of the second, stderr one ::notice line of not measured with the first product's @id, exit 0"
fresh
repo=ghcr.io/acme/dhc/grafana
tags=(13-alpine3.23 13.1-alpine3.23 13.1.7-alpine3.23)
untagged="pkg:oci/loki?repository_url=ghcr.io%2Facme%2Fdhc%2Floki"
for tree in "$BASE" "$HEAD"; do
  definition "$tree" loki ghcr.io/acme/dhc/loki
  definition "$tree" grafana "$repo" "${tags[@]}"
done
published=$(statement CVE-2026-1001 "$STATUS" "$JUSTIFICATION" 2026-12-01T00:00:00Z "pkg:oci/grafana@13.0.9-alpine3.23?repository_url=ghcr.io%2Facme%2Fdhc%2Fgrafana")
added=$(statement CVE-2026-6001 "$STATUS" "$JUSTIFICATION" 2026-12-20T00:00:00Z "$untagged" "pkg:oci/grafana?repository_url=ghcr.io%2Facme%2Fdhc%2Fgrafana")
for tree in "$BASE" "$HEAD"; do vex "$tree" CVE-2026-1001.openvex.json <<<"$published"; done
vex "$HEAD" CVE-2026-6001.openvex.json <<<"$added"
for tag in "${tags[@]}"; do printf '%s\t%s\n' "$repo" "$tag"; done | LC_ALL=C sort > "$SB/want"
want_notices="::notice::statement-images: $untagged names no image this catalogue publishes, so nothing is read for it: not measured (Req 6.73)"
run
notices=$(grep -- '^::notice::' <<<"$ERR")
if [ "$RC" -eq 126 ] || [ "$RC" -eq 127 ]; then fail "$name" "exit=$RC: $IMAGES is missing or cannot be run" "$OUT" "--- stderr:" "$ERR"
elif [ "$RC" -ne 0 ]; then fail "$name" "exit=$RC, wanted 0" "$OUT" "--- stderr:" "$ERR"
elif ! cmp -s "$SB/want" "$SB/.stdout"; then fail "$name" "stdout is not exactly the three lines of the definition that lists tags" "--- wanted:" "$(cat "$SB/want")" "--- stdout:" "$OUT" "--- stderr:" "$ERR"
elif [ "$notices" != "$want_notices" ]; then fail "$name" "the ::notice lines on stderr are not exactly one, for the product whose definition lists no tags" "--- wanted:" "$want_notices" "--- stderr:" "$ERR"
else pass "$name"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $TOTAL statement-images tests failed"; exit 1; fi
echo "all $TOTAL statement-images tests passed"
