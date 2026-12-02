#!/usr/bin/env bash
# Tests for scripts/compile-vex.sh — Req 6.28, 6.29, 6.30.
#
# What makes this worth a compiler rather than a jq expression: a product
# identifier Trivy does not match is completely inert, and inert is
# indistinguishable from correct. Measured on the published image, one real
# finding, one statement each:
#
#   pkg:oci/grafana@13.0.4-alpine3.23  fixed  -> reported 1, suppressed 0
#   pkg:oci/grafana@sha256:b6987eb...  fixed  -> reported 0, suppressed 1
#
# Trivy builds the product identifier from the RepoDigest, so a tag never
# matches. Source carries the tag because that is what a human can review;
# compilation turns it into the digest, which is what Trivy compares.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
COMPILE="$HERE/compile-vex.sh"
DIGEST="sha256:b6987eb3910fe3f4a05011f76f76c5d56728017a6db1afb491d7f4ba51ff182e"
FAILURES=0
SB=""

fresh() { SB=$(mktemp -d); mkdir -p "$SB/src" "$SB/out"; }

# A source document in the shape triage/vex/ actually holds.
src() { # $1 = filename, $2 = product @id, $3 = status, [$4 = second product @id]
  local extra=""
  [ -n "${4:-}" ] && extra=",{\"@id\":\"$4\",\"subcomponents\":[{\"@id\":\"pkg:golang/example.com/m\"}]}"
  cat > "$SB/src/$1" <<JSON
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/public/t",
 "author":"test","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"$2","subcomponents":[{"@id":"pkg:golang/github.com/grafana/tempo"}]}$extra],
   "status":"$3","timestamp":"2026-08-04T00:00:00Z"}]}
JSON
}

run() { "$COMPILE" "$SB/src" "$SB/out" grafana "$DIGEST" 13.1.1-alpine3.23 13-alpine3.23 2>&1; }

# products() prints every compiled product @id across all output documents.
products() { cat "$SB/out"/*.json 2>/dev/null | jq -r '.statements[]?.products[]?."@id"' 2>/dev/null; }

check() { # name, expected, actual
  if [ "$2" = "$3" ]; then echo "ok   $1"
  else echo "FAIL $1: expected '$2', got '$3'"; FAILURES=$((FAILURES+1)); fi
}
contains() { # name, haystack, needle
  if grep -qF "$3" <<<"$2"; then echo "ok   $1"
  else echo "FAIL $1: missing '$3' in:"; echo "$2" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); fi
}

# --- Req 6.29: the product becomes the scanned image's digest ----------------

# 1: a versionless source product claims every build, so it compiles for this one.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run >/dev/null
check "versionless product gets the digest" "pkg:oci/grafana@$DIGEST" "$(products)"

# 2: a source tag matching the build is the same claim, scoped to this release.
fresh
src a.json "pkg:oci/grafana@13.1.1-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
run >/dev/null
check "matching tag is replaced by the digest" "pkg:oci/grafana@$DIGEST" "$(products)"

# 3: qualifiers go. Trivy compares repository_url exactly and the gate scans a
#    throwaway local registry, so a real repository_url never matches there
#    (upstream trivy#9399). lint-vex-product.sh is what checks the host instead.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run >/dev/null
check "qualifiers are stripped" "pkg:oci/grafana@$DIGEST" "$(products)"

# --- Req 6.30: a claim does not outlive the release it was argued about ------

# 4: THE case behind review finding 2.4. A statement argued about 13.0.4 must
#    not suppress on 13.1.1, which nobody examined. Anchored against a document
#    that does survive, so an empty output cannot pass this.
fresh
src a.json "pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
src b.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run >/dev/null
check "non-matching tag is dropped, matching one kept" "pkg:oci/grafana@$DIGEST" "$(products)"

# 5: dropping is reported. A silent drop is the failure this whole lane exists
#    to prevent, and it looks exactly like a statement that worked.
fresh
src a.json "pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
out=$(run)
contains "a dropped statement is reported" "$out" "13.0.4-alpine3.23"
contains "the drop names the CVE" "$out" "CVE-2026-00001"

# 6: a statement about another image is dropped, not restamped onto this one.
#    Anchored the same way.
fresh
src a.json "pkg:oci/valkey?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" not_affected
src b.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run >/dev/null
check "another image's statement is dropped" "pkg:oci/grafana@$DIGEST" "$(products)"

# 7: every source document merges into ONE compiled document per digest, named
#    after the published image (ADR 0003). Two sources in, one file out: with
#    several OpenVEX attestations on a digest `trivy --vex oci` applies one
#    chosen at random (ADR 0004), so exactly one document is the invariant.
fresh
src a.json "pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
src b.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run >/dev/null
check "sources merge into one named document" "grafana.openvex.json" "$(ls "$SB/out" | tr '\n' ' ' | sed 's/ $//')"
check "and it carries the surviving statement" "1" "$(jq '.statements | length' "$SB/out/grafana.openvex.json")"

# 7b: the document is written even when nothing applies (ADR 0003 measured
#     vexctl, Trivy, cosign and Kyverno all accept an empty statement list).
#     Before ADR 0003 an emptied document was skipped, which left a published
#     digest with no OpenVEX attestation at all and no way to tell "compiled
#     nothing" from "never compiled".
fresh
src a.json "pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
run >/dev/null
check "an empty document is still written" "grafana.openvex.json" "$(ls "$SB/out" | tr '\n' ' ' | sed 's/ $//')"
check "with zero statements"               "0"                    "$(jq '.statements | length' "$SB/out/grafana.openvex.json")"

# --- the parts that must survive compilation --------------------------------

# 8: subcomponents are what scope a suppression to one package. Losing them
#    would widen every statement to the whole image.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run >/dev/null
check "subcomponent survives" "pkg:golang/github.com/grafana/tempo" \
  "$(cat "$SB/out"/*.json | jq -r '.statements[0].products[0].subcomponents[0]."@id"')"

# 9: status and timestamp are the claim and its supersession order (Req 6.22).
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
run >/dev/null
check "status survives"    "fixed"                "$(cat "$SB/out"/*.json | jq -r '.statements[0].status')"
check "timestamp survives" "2026-08-04T00:00:00Z" "$(cat "$SB/out"/*.json | jq -r '.statements[0].timestamp')"

# 10: one statement, two products, one of them another image. The statement
#     survives with only the product that applies.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected \
          "pkg:oci/valkey?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey"
run >/dev/null
check "only the applicable product survives" "pkg:oci/grafana@$DIGEST" "$(products)"

# --- inputs that are not decisions ------------------------------------------

# 11: no source documents is a normal state, not a failure.
fresh
out=$(run); rc=$?
check "empty source dir exits 0" "0" "$rc"

# 12: a missing digest cannot produce a matching product, so it is a usage
#     error rather than a document full of unmatchable statements.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
"$COMPILE" "$SB/src" "$SB/out" grafana >/dev/null 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then echo "ok   missing digest is a usage error"
else echo "FAIL missing digest is a usage error: exit 0"; FAILURES=$((FAILURES+1)); fi

# 13: a source directory that is not there is not a clean tree. Compiling
#     nothing and reporting success is the same invisible failure one level up.
fresh
"$COMPILE" "$SB/nope" "$SB/out" grafana "$DIGEST" 13.1.1-alpine3.23 >/dev/null 2>&1; rc=$?
if [ "$rc" -ne 0 ]; then echo "ok   missing source dir is an error"
else echo "FAIL missing source dir is an error: exit 0"; FAILURES=$((FAILURES+1)); fi

# 14: a product that is not a pkg:oci purl matches no container image, and the
#     reason it was dropped has to say that rather than blame the image name.
fresh
src a.json "pkg:golang/github.com/grafana/tempo" not_affected
src b.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
out=$(run)
contains "a non-oci product is dropped as such" "$out" "not a pkg:oci purl"
check "a non-oci product does not reach the output" "pkg:oci/grafana@$DIGEST" "$(products)"

# --- Req 6.32: what was dropped has to be readable by something -------------
#
# The drop lines above are prose on stdout, which is fine for a human reading a
# log and useless to a job summary. A workflow that greps prose breaks the first
# time the wording changes, so the counts and reasons are also emitted as JSON
# when COMPILE_VEX_REPORT names a path. This is what stops the rescan's
# fail-soft path being indistinguishable from its success path — the same
# defect as an inert statement, one level up.

run_report() { COMPILE_VEX_REPORT="$SB/report.json" run; }
rjq() { jq -r "$1" "$SB/report.json" 2>/dev/null; }

# 15: the report records what compiled and against what
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run_report >/dev/null
check "report names the image"     "grafana"  "$(rjq '.image')"
check "report names the digest"    "$DIGEST"  "$(rjq '.digest')"
check "report counts compiled"     "1"        "$(rjq '.compiled')"
check "report counts dropped"      "0"        "$(rjq '.dropped')"

# 16: a drop is recorded with the reason, not just counted. A count says
#     something vanished; only the reason says whether that was correct.
fresh
src a.json "pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
src b.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run_report >/dev/null
check "report counts the drop"      "1"                "$(rjq '.dropped')"
check "the drop names its CVE"      "CVE-2026-00001"   "$(rjq '.drops[0].cve')"
contains "the drop quotes the product" "$(rjq '.drops[0].product')" "13.0.4-alpine3.23"
contains "the drop gives a reason"     "$(rjq '.drops[0].reason')" "not a tag of this build"

# 17: drops are classified, because they are not equally interesting. A
#     statement for another catalogue image was never going to apply and is
#     noise; a statement scoped to another release is the one a reviewer has to
#     see. Classifying here rather than filtering means the report keeps
#     everything and the caller decides what to render.
fresh
src a.json "pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" fixed
src b.json "pkg:oci/valkey?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" not_affected
src c.json "pkg:golang/github.com/grafana/tempo" not_affected
run_report >/dev/null
check "a wrong tag is kind=tag"        "tag"       "$(rjq '.drops[] | select(.product|test("13.0.4")) | .kind')"
check "another image is kind=image"    "image"     "$(rjq '.drops[] | select(.product|test("valkey")) | .kind')"
check "a non-oci purl is kind=malformed" "malformed" "$(rjq '.drops[] | select(.product|test("golang")) | .kind')"
check "all three are still recorded"   "3"         "$(rjq '.dropped')"

# 18: no report is asked for, none is written, and nothing complains
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run >/dev/null; rc=$?
check "no report requested, exit still 0" "0" "$rc"
if [ ! -e "$SB/report.json" ]; then echo "ok   no report requested, none written"
else echo "FAIL no report requested, none written"; FAILURES=$((FAILURES+1)); fi

# --- a variant definition publishes under its sibling's name ----------------
#
# Every definition's directory name equalled the last segment of its `image:`
# until image/valkey-compat/, which publishes to .../valkey as a `-compat` tag
# (docs/CONVENTIONS.md, "Naming"). Trivy builds the product purl from the
# scanned image's RepoDigest, so on a compat build it sees `valkey` — keying
# compilation on the directory stamped `valkey-compat` into every product and
# matched nothing at all, which is the inert case this whole lane exists to
# catch, arriving through the caller.

# defs() lays out a definition tree the compiler can resolve: the product name
# comes from the definition's `image:`, so the script has to be able to find the
# definition.
defs() { # $1 = directory under image/, $2 = published repository
  mkdir -p "$SB/image/$1"
  printf 'image: %s\ntags:\n  - 9.1.1-alpine3.23-compat\n' "$2" > "$SB/image/$1/image.yaml"
}
# Rooted at the sandbox the way lint-pins.sh and lint-vex-product.sh take a root
# argument, and run from an unrelated cwd on purpose: the definition lookup is
# the script's own, not the caller's. Keyed on cwd it fell back to the directory
# name from anywhere but the repo root — the inert product this lane exists to
# prevent, wearing a clean compile.
run_in_root() { ( cd / && COMPILE_VEX_ROOT="$SB" "$COMPILE" "$SB/src" "$SB/out" "$@" 2>&1 ); }

# 19: the product name comes from `image:`, not from the directory. A statement
#     written the way Trivy will read it survives a compat build.
fresh
defs valkey-compat ghcr.io/mm-weber/dhc/valkey
src a.json "pkg:oci/valkey@9.1.1-alpine3.23-compat?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" fixed
run_in_root valkey-compat "$DIGEST" 9.1.1-alpine3.23-compat >/dev/null
check "variant compiles under its published name" "pkg:oci/valkey@$DIGEST" "$(products)"

# 20: and the directory name is not a product identifier. Written that way a
#     statement passes review, compiles, and suppresses nothing.
fresh
defs valkey-compat ghcr.io/mm-weber/dhc/valkey
src a.json "pkg:oci/valkey-compat?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" not_affected
out=$(run_in_root valkey-compat "$DIGEST" 9.1.1-alpine3.23-compat)
check "the directory name is not a product" "" "$(products)"
contains "and the drop says which name was built" "$out" "building 'valkey'"

# 21: the runtime sibling's release tags are not this build's. Two definitions
#     share one repository, so the tag list is the only thing separating them.
fresh
defs valkey-compat ghcr.io/mm-weber/dhc/valkey
src a.json "pkg:oci/valkey@9.1.1-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" fixed
run_in_root valkey-compat "$DIGEST" 9.1.1-alpine3.23-compat >/dev/null
check "the sibling's tag is dropped" "" "$(products)"

# 22: the report still identifies the definition, not the published name. Both
#     valkey definitions compile as `valkey`, and a rescan summary that labelled
#     its rows with that would render two rows nothing tells apart.
fresh
defs valkey-compat ghcr.io/mm-weber/dhc/valkey
src a.json "pkg:oci/valkey?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fvalkey" not_affected
COMPILE_VEX_REPORT="$SB/report.json" run_in_root valkey-compat "$DIGEST" 9.1.1-alpine3.23-compat >/dev/null
check "report keeps the definition as its identity" "valkey-compat" "$(rjq '.image')"
check "report names the resolved product too"       "valkey"        "$(rjq '.product')"

# 23: no definition in reach is the pre-variant contract — the name given is
#     the name used. Every caller relied on that before variants existed, and
#     the tests above run without a definition tree.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
run_in_root grafana "$DIGEST" 13.1.1-alpine3.23 >/dev/null
check "no definition tree falls back to the given name" "pkg:oci/grafana@$DIGEST" "$(products)"

# --- release-arm inputs: manifest digests and the attested scan report -------
#
# Req 2.9 attests one document to the index AND to every platform manifest, so
# a consumer pinning either resolves the same claims; Req 2.12 turns whatever
# the release-time scan still reports into published under_investigation
# statements, derived from that report and carrying its timestamp.

DOC="$SB/out/grafana.openvex.json"
MANIFEST="sha256:1111111111111111111111111111111111111111111111111111111111111111"
doc() { jq "$@" "$SB/out/grafana.openvex.json"; }

# A trivy report in the shape the release scan writes: post-suppression
# findings are what remains uncovered.
report() { # $1 = filename, $2 = CVE, [$3 = package purl], [$4 = target]
  cat > "$SB/$1" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-08-28T06:00:00Z",
 "ArtifactName":"ghcr.io/mm-weber/dhc/grafana",
 "Results":[{"Target":"${4:-grafana}","Class":"os-pkgs","Vulnerabilities":[
   {"VulnerabilityID":"$2","PkgName":"openssl","Severity":"HIGH",
    "PkgIdentifier":{"PURL":"${3:-pkg:apk/alpine/openssl@3.5.0}"}}]}]}
JSON
}

# 24: one document covers the index and every scanned platform manifest, so a
#     consumer pinning a platform digest gets the same claims (Req 6.29).
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
COMPILE_VEX_MANIFEST_DIGESTS="$MANIFEST" run >/dev/null
check "index digest is a product"    "pkg:oci/grafana@$DIGEST"   "$(doc -r '.statements[0].products[]."@id"' | grep -F "$DIGEST")"
check "manifest digest is a product" "pkg:oci/grafana@$MANIFEST" "$(doc -r '.statements[0].products[]."@id"' | grep -F "$MANIFEST")"

# 25: an uncovered finding in the attested report is published as
#     under_investigation rather than passing unremarked (Req 2.12).
fresh
report scan.json CVE-2026-99999
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "uncovered finding gets a statement"  "CVE-2026-99999"       "$(doc -r '.statements[0].vulnerability.name')"
check "with status under_investigation"     "under_investigation"  "$(doc -r '.statements[0].status')"
check "carrying the report's timestamp"     "2026-08-28T06:00:00Z" "$(doc -r '.statements[0].timestamp')"
# Subcomponents hang off the product, which is where OpenVEX 0.2.0 puts them
# and where every document under triage/vex/ carries them.
check "scoped to the package it was found in" "pkg:apk/alpine/openssl@3.5.0" "$(doc -r '.statements[0].products[0].subcomponents[0]."@id"')"
contains "and saying what it derives from" "$(doc -r '.statements[0].status_notes')" "release-time scan report"

# 26: a finding a source statement already covers is not restated as
#     under_investigation: that would publish two answers to one question.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
report scan.json CVE-2026-00001 pkg:golang/github.com/grafana/tempo@v1.5.1
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "covered finding keeps its one statement" "1"            "$(doc '.statements | length')"
check "and keeps the source status"             "not_affected" "$(doc -r '.statements[0].status')"

# 26b: a source statement that names subcomponents covers those packages only.
#      The same CVE id reported on another package is a different question,
#      and nobody answered it: it is published as under_investigation rather
#      than hidden behind the answer given for the first package (Req 2.12).
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
report scan.json CVE-2026-00001
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "a scoped statement leaves the other package open" "not_affected under_investigation" \
  "$(doc -r '[.statements[] | select(.vulnerability.name == "CVE-2026-00001") | .status] | sort | join(" ")')"
check "and the open one names that package" "pkg:apk/alpine/openssl@3.5.0" \
  "$(doc -r '[.statements[] | select(.vulnerability.name == "CVE-2026-00001" and .status == "under_investigation") | .products[0].subcomponents[0]."@id"] | join(" ")')"

# A source document whose products are given whole, for the coverage cases
# below: what a statement answers is decided by which products survive and
# which subcomponents they name, and src() fixes both.
src_products() { # $1 = filename, $2 = status, $3 = products (a JSON array)
  cat > "$SB/src/$1" <<JSON
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/public/t",
 "author":"test","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-00001"},
   "products":$3,
   "status":"$2","timestamp":"2026-08-04T00:00:00Z"}]}
JSON
}
GRAFANA="pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
GRAFANA_OLD="pkg:oci/grafana@13.0.4-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
statuses() { doc -r '[.statements[] | select(.vulnerability.name == "CVE-2026-00001") | .status] | sort | join(" ")'; }
open_package() { doc -r '[.statements[] | select(.status == "under_investigation") | .products[0].subcomponents[0]."@id"] | join(" ")'; }

# 26c: a source statement that names no subcomponents answers for the CVE id,
#      whatever package it is reported on. That is what an unscoped OpenVEX
#      statement means, and Trivy suppresses on it the same way; restating the
#      finding as under_investigation would contradict the source statement.
fresh
src_products a.json not_affected "[{\"@id\":\"$GRAFANA\"}]"
report scan.json CVE-2026-00001
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "an unscoped statement answers for the whole CVE id" "1"            "$(doc '.statements | length')"
check "and it is the source statement"                     "not_affected" "$(doc -r '.statements[0].status')"

# 26d: a subcomponent names a package, not a prefix. golang.org/x/network is
#      not golang.org/x/net at some version, so the statement about x/net does
#      not answer for it and the finding stays open.
fresh
src_products a.json not_affected "[{\"@id\":\"$GRAFANA\",\"subcomponents\":[{\"@id\":\"pkg:golang/golang.org/x/net\"}]}]"
report scan.json CVE-2026-00001 pkg:golang/golang.org/x/network@v1.0.0
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "a package whose name only starts the same is not covered" "not_affected under_investigation" "$(statuses)"
check "and the open one names that package" "pkg:golang/golang.org/x/network@v1.0.0" "$(open_package)"

# 26e: qualifiers are not identity either. A finding whose purl carries a
#      qualifier and no version is still the package the subcomponent names.
fresh
src_products a.json not_affected "[{\"@id\":\"$GRAFANA\",\"subcomponents\":[{\"@id\":\"pkg:apk/alpine/openssl\"}]}]"
report scan.json CVE-2026-00001 "pkg:apk/alpine/openssl?arch=x86_64"
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "a qualified purl is covered by its package's statement" "1"            "$(doc '.statements | length')"
check "and it is the source statement"                         "not_affected" "$(doc -r '.statements[0].status')"

# 26f: only a product that survives compilation answers anything. A statement
#      argued about 13.0.4 is dropped for this build (test 4), so the package
#      it named is unanswered here and the finding is open. Counting the
#      dropped product's subcomponents would hide the finding behind a claim
#      the published document does not carry.
fresh
src_products a.json not_affected "[{\"@id\":\"$GRAFANA_OLD\",\"subcomponents\":[{\"@id\":\"pkg:apk/alpine/openssl\"}]}]"
report scan.json CVE-2026-00001
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "a dropped statement answers nothing" "under_investigation" "$(statuses)"
check "and the open one names the package"  "pkg:apk/alpine/openssl@3.5.0" "$(open_package)"
#      The same within one statement: the product for this build names tempo,
#      the product for 13.0.4 names openssl. The statement survives, and still
#      only the surviving product's package is answered.
fresh
src_products a.json not_affected "[{\"@id\":\"$GRAFANA\",\"subcomponents\":[{\"@id\":\"pkg:golang/github.com/grafana/tempo\"}]},{\"@id\":\"$GRAFANA_OLD\",\"subcomponents\":[{\"@id\":\"pkg:apk/alpine/openssl\"}]}]"
report scan.json CVE-2026-00001
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "a dropped product's subcomponents do not count" "not_affected under_investigation" "$(statuses)"
check "and the open one names the package"             "pkg:apk/alpine/openssl@3.5.0" "$(open_package)"

# 26g: an unscoped answer stays whole. A second statement for the same CVE id
#      that names a package adds nothing to "the whole id" and must not narrow
#      it, whichever file the compiler happens to read first.
fresh
src_products a.json not_affected "[{\"@id\":\"$GRAFANA\"}]"
src b.json "$GRAFANA" not_affected
report scan.json CVE-2026-00001
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "unscoped then scoped: both source statements, nothing open" "not_affected not_affected" "$(statuses)"
fresh
src a.json "$GRAFANA" not_affected
src_products b.json not_affected "[{\"@id\":\"$GRAFANA\"}]"
report scan.json CVE-2026-00001
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "scoped then unscoped: both source statements, nothing open" "not_affected not_affected" "$(statuses)"

# 26h: one statement, two products that both survive for this build: the
#      versionless one names tempo, the one for this release names nothing.
#      The product with no subcomponents is compiled as it stands and excuses
#      the CVE id everywhere in this digest, so the statement answers for the
#      whole id. Reading it as scoped because its other product names a
#      package would publish openssl as under_investigation beside a product
#      that already answers for it: two answers to one question.
GRAFANA_NOW="pkg:oci/grafana@13.1.1-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
fresh
src_products a.json not_affected "[{\"@id\":\"$GRAFANA\",\"subcomponents\":[{\"@id\":\"pkg:golang/github.com/grafana/tempo\"}]},{\"@id\":\"$GRAFANA_NOW\"}]"
report scan.json CVE-2026-00001
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run >/dev/null
check "one unscoped product makes the statement answer for the whole CVE id" "not_affected" "$(statuses)"

# 27: every platform manifest is scanned separately, so the same finding
#     arrives once per report; the document states it once.
fresh
report scan-amd64.json CVE-2026-99999
report scan-arm64.json CVE-2026-99999
COMPILE_VEX_SCAN_REPORTS="$SB/scan-amd64.json $SB/scan-arm64.json" run >/dev/null
check "one statement per finding, not per report" "1" "$(doc '.statements | length')"

# 28: first seen is the property a clock is measured from (cluster B), so a
#     finding already stated on a previous release keeps that timestamp
#     instead of resetting it on every rebuild.
fresh
report scan.json CVE-2026-99999
cat > "$SB/previous.json" <<'JSON'
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/previous",
 "author":"dhc-pipeline triage","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-99999"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000"}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}]}
JSON
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "first seen carries forward"          "2026-07-01T00:00:00Z" "$(doc -r '.statements[0].timestamp')"
check "and the product is this build's"     "pkg:oci/grafana@$DIGEST" "$(doc -r '.statements[0].products[0]."@id"')"

# 29: a report the scan never produced is a usage error, not a clean compile:
#     silently treating a missing report as "nothing uncovered" is exactly the
#     inert-looks-correct failure this lane exists to prevent (Req 2.26 is the
#     workflow's answer; the compiler refuses rather than guesses).
fresh
out=$(COMPILE_VEX_SCAN_REPORTS="$SB/absent.json" run; echo "rc=$?")
contains "a missing scan report fails loudly" "$out" "absent.json"
contains "and exits non-zero"                 "$out" "rc=2"

# --- task 10.2: affected from exceptions, carry-forward, lapses ---------------
#
# Req 6.38: an unexpired accepted-risk exception naming a finding this digest's
# attested scan report lists compiles to a published `affected` statement,
# carrying the decision (treatment, statement, issue, binaries, expiry) and the
# finding's first-seen time. Req 6.41: an expired one compiles to nothing, and
# the finding it named, if the report still lists it, is `under_investigation`
# with a note naming the lapse. Req 6.40: a statement carried forward keeps its
# timestamp and records change in last_updated.

# An exception file in the shape triage/accepted-risk/<image>.yaml holds. Named
# as the scan names its --ignorefile, because the compiler attributes a
# suppression to the file it was handed by that name and to no other.
exceptions() { # $1 = CVE, $2 = expired_at, [$3 = statement text], [$4 = treatment], [$5 = package purl]
  mkdir -p "$SB/accepted-risk"
  cat > "$SB/accepted-risk/grafana.yaml" <<YAML
vulnerabilities:
  - id: $1
    purls: ["${5:-pkg:golang/stdlib}"]
    paths: ["usr/share/grafana/data/plugins-bundled/zipkin/*"]
    treatment: ${4:-transfer}
    owner: mm-weber
    issue: "https://github.com/grafana/grafana-zipkin-datasource/issues/94"
    ref: "LOG.md#transfer-example"
    blocked: "avoidance declined; remediation closed to us"
    statement: "${3:-transfer: waiting on a release built with go1.26.7}"
    decided_at: ${EXC_DECIDED_AT:-2026-08-10}
    expired_at: $2
YAML
}
# A report in the shape the release scan writes with --show-suppressed: the
# ignorefile's suppressions are kept, each attributed to its entry's statement.
report_suppressed() { # $1 = filename, $2 = CVE, $3 = statement text, [$4 = purl]
  cat > "$SB/$1" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-08-28T06:00:00Z",
 "ArtifactName":"ghcr.io/mm-weber/dhc/grafana",
 "Results":[{"Target":"usr/share/grafana/data/plugins-bundled/zipkin/gpx_grafana-zipkin-datasource_linux_amd64",
   "Class":"lang-pkgs","Type":"gobinary",
   "ExperimentalModifiedFindings":[
     {"Type":"vulnerability","Status":"ignored","Statement":"$3","Source":"triage/accepted-risk/grafana.yaml",
      "Finding":{"VulnerabilityID":"$2","PkgName":"stdlib","Severity":"HIGH",
                 "PkgIdentifier":{"PURL":"${4:-pkg:golang/stdlib@v1.26.4}"}}}]}]}
JSON
}
run_x() { COMPILE_VEX_EXCEPTIONS="$SB/accepted-risk/grafana.yaml" COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run; }

# 30: an unexpired exception naming a suppressed finding compiles to affected,
#     carrying the decision and the finding's first-seen time (Req 6.38).
fresh
exceptions CVE-2026-56853 2026-11-02 "transfer: waiting on a release built with go1.26.7"
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
run_x >/dev/null
check "one statement"                          "1"                    "$(doc '.statements | length')"
check "status affected"                        "affected"             "$(doc -r '.statements[0].status')"
check "names the finding"                      "CVE-2026-56853"       "$(doc -r '.statements[0].vulnerability.name')"
check "product is this digest"                 "pkg:oci/grafana@$DIGEST" "$(doc -r '.statements[0].products[0]."@id"')"
check "scoped to the package it was found in"  "pkg:golang/stdlib@v1.26.4" "$(doc -r '.statements[0].products[0].subcomponents[0]."@id"')"
check "first seen is the report's timestamp"   "2026-08-28T06:00:00Z" "$(doc -r '.statements[0].timestamp')"
check "decision clock starts at decided_at"    "2026-08-10T00:00:00Z" "$(doc -r '.statements[0].action_statement_timestamp')"
contains "action statement carries the treatment" "$(doc -r '.statements[0].action_statement')" "transfer"
contains "and the statement text"                 "$(doc -r '.statements[0].action_statement')" "waiting on a release built with go1.26.7"
contains "and the upstream issue"                 "$(doc -r '.statements[0].action_statement')" "grafana-zipkin-datasource/issues/94"
contains "and the binaries"                       "$(doc -r '.statements[0].action_statement')" "plugins-bundled/zipkin/*"
contains "and the expiry"                         "$(doc -r '.statements[0].action_statement')" "2026-11-02"
check "and does not say the treatment twice"  "1" "$(doc -r '.statements[0].action_statement' | grep -o 'transfer:' | wc -l | tr -d ' ')"

# 30b: one entry per binary (Req 6.7), so the same package at the same version
#      in two binaries arrives as two suppressions under two entries; the
#      document states the finding once and carries both decisions.
fresh
mkdir -p "$SB/accepted-risk"
cat > "$SB/accepted-risk/grafana.yaml" <<'YAML'
vulnerabilities:
  - id: CVE-2026-84304
    purls: ["pkg:golang/google.golang.org/grpc"]
    paths: ["usr/share/grafana/bin/grafana"]
    treatment: transfer
    owner: mm-weber
    issue: "https://github.com/grafana/grafana/issues/131921"
    ref: "LOG.md#x"
    blocked: "inside the server binary"
    statement: "transfer: waiting on a grafana release carrying grpc-go 1.83.1"
    decided_at: 2026-09-03
    expired_at: 2026-11-02
  - id: CVE-2026-84304
    purls: ["pkg:golang/google.golang.org/grpc"]
    paths: ["usr/share/grafana/data/plugins-bundled/zipkin/*"]
    treatment: transfer
    owner: mm-weber
    issue: "https://github.com/grafana/grafana-zipkin-datasource/issues/94"
    ref: "LOG.md#y"
    blocked: "as above, other binary"
    statement: "transfer: waiting on zipkin v12.4.7+ reaching the plugin catalog"
    decided_at: 2026-09-03
    expired_at: 2026-11-02
YAML
cat > "$SB/scan.json" <<'JSON'
{"SchemaVersion":2,"CreatedAt":"2026-08-28T06:00:00Z","ArtifactName":"ghcr.io/mm-weber/dhc/grafana",
 "Results":[
  {"Target":"usr/share/grafana/bin/grafana","Class":"lang-pkgs","Type":"gobinary",
   "ExperimentalModifiedFindings":[{"Type":"vulnerability","Status":"ignored","Source":"triage/accepted-risk/grafana.yaml",
     "Statement":"transfer: waiting on a grafana release carrying grpc-go 1.83.1",
     "Finding":{"VulnerabilityID":"CVE-2026-84304","PkgName":"google.golang.org/grpc","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/google.golang.org/grpc@v1.82.1"}}}]},
  {"Target":"usr/share/grafana/data/plugins-bundled/zipkin/gpx_grafana-zipkin-datasource_linux_amd64","Class":"lang-pkgs","Type":"gobinary",
   "ExperimentalModifiedFindings":[{"Type":"vulnerability","Status":"ignored","Source":"triage/accepted-risk/grafana.yaml",
     "Statement":"transfer: waiting on zipkin v12.4.7+ reaching the plugin catalog",
     "Finding":{"VulnerabilityID":"CVE-2026-84304","PkgName":"google.golang.org/grpc","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/google.golang.org/grpc@v1.82.1"}}}]}]}
JSON
run_x >/dev/null
check "one statement for one finding and package"  "1" "$(doc '.statements | length')"
contains "carrying the server binary's decision"   "$(doc -r '.statements[0].action_statement')" "grafana/issues/131921"
contains "and the plugin's"                         "$(doc -r '.statements[0].action_statement')" "zipkin-datasource/issues/94"

# 31: a finding a source statement covers is never restated as affected: the
#     source statement is the answer (Req 6.38 "that no source statement covers").
#     The exception names the tempo package and its paths match the suppressed
#     finding's binary, so the entry really applies: only the source statement's
#     coverage stands between this finding and a published affected statement.
#     With an entry for another package nothing is published either way, and
#     the test passes without the check it is here for.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
exceptions CVE-2026-00001 2026-11-02 "" "" pkg:golang/github.com/grafana/tempo
report_suppressed scan.json CVE-2026-00001 "transfer: waiting on a release built with go1.26.7" \
  pkg:golang/github.com/grafana/tempo@v1.5.1
run_x >/dev/null
check "covered finding keeps its one statement" "1"            "$(doc '.statements | length')"
check "and it is the source statement"          "not_affected" "$(doc -r '.statements[0].status')"

# 31b: a source statement that names subcomponents covers those packages only.
#      The same CVE id suppressed by an unexpired exception on another package
#      is a finding no source statement covers, so its affected statement is
#      still owed (Req 6.38) rather than hidden behind the answer given for
#      the first package.
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
exceptions CVE-2026-00001 2026-11-02
report_suppressed scan.json CVE-2026-00001 "transfer: waiting on a release built with go1.26.7"
run_x >/dev/null
check "a scoped statement leaves the other package's exception owed" "affected not_affected" \
  "$(doc -r '[.statements[] | select(.vulnerability.name == "CVE-2026-00001") | .status] | sort | join(" ")')"
check "and the affected one names that package" "pkg:golang/stdlib@v1.26.4" \
  "$(doc -r '[.statements[] | select(.vulnerability.name == "CVE-2026-00001" and .status == "affected") | .products[0].subcomponents[0]."@id"] | join(" ")')"

# 32: an expired exception compiles to nothing, and the finding it named, still
#     reported (its suppression lapsed with it), is under_investigation naming
#     the lapse, so the decision clock restarts without losing first seen (6.41).
fresh
exceptions CVE-2026-56853 2026-08-01
report scan.json CVE-2026-56853 "pkg:golang/stdlib@v1.26.4" \
  "usr/share/grafana/data/plugins-bundled/zipkin/gpx_grafana-zipkin-datasource_linux_amd64"
run_x >/dev/null
check "no affected statement from a lapsed exception" "0" "$(doc '[.statements[] | select(.status=="affected")] | length')"
check "the finding is under_investigation"            "under_investigation" "$(doc -r '.statements[0].status')"
contains "with a note naming the lapse"               "$(doc -r '.statements[0].status_notes')" "expired"
contains "and when"                                   "$(doc -r '.statements[0].status_notes')" "2026-08-01"

# 33: carry-forward (Req 6.40). A statement the compiler wrote before keeps its
#     timestamp; an unchanged one carries no last_updated, a changed one is
#     stamped with this compile's report timestamp.
previous_affected() { # $1 = action statement text
  cat > "$SB/previous.json" <<JSON
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/previous",
 "author":"dhc-pipeline triage","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-56853"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:golang/stdlib@v1.26.4"}]}],
   "status":"affected","timestamp":"2026-07-01T00:00:00Z",
   "action_statement":"$1","action_statement_timestamp":"2026-08-10T00:00:00Z"}]}
JSON
}
fresh
exceptions CVE-2026-56853 2026-11-02 "transfer: waiting on a release built with go1.26.7"
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
run_x >/dev/null
same=$(doc -r '.statements[0].action_statement')
previous_affected "$same"
COMPILE_VEX_PREVIOUS="$SB/previous.json" run_x >/dev/null
check "first seen carries forward"            "2026-07-01T00:00:00Z" "$(doc -r '.statements[0].timestamp')"
check "unchanged content sets no last_updated" "null"                "$(doc -r '.statements[0].last_updated')"
previous_affected "transfer: an earlier wording of the same decision"
COMPILE_VEX_PREVIOUS="$SB/previous.json" run_x >/dev/null
check "changed content keeps first seen"      "2026-07-01T00:00:00Z" "$(doc -r '.statements[0].timestamp')"
check "and records the change"                "2026-08-28T06:00:00Z" "$(doc -r '.statements[0].last_updated')"

# 33b: first seen is carried forward only from a statement the compiler itself
#      wrote for a finding (under_investigation, affected). A not_affected or
#      fixed statement is a hand-written decision about ONE package and its
#      timestamp is when that was decided: the same CVE id reported today on
#      another package is first seen today, and stamped with the tempo
#      decision's date its clock would start months before anyone saw it.
previous_statements() { # $1 = further statements, each with a leading comma
  cat > "$SB/previous.json" <<JSON
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://openvex.dev/docs/dhc/previous",
 "author":"dhc-pipeline triage","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:golang/github.com/grafana/tempo"}]}],
   "status":"not_affected","justification":"vulnerable_code_not_in_execute_path",
   "timestamp":"2026-03-01T00:00:00Z"}${1:-}]}
JSON
}
openssl_first_seen() {
  doc -r '[.statements[] | select(.status == "under_investigation" and .products[0].subcomponents[0]."@id" == "pkg:apk/alpine/openssl@3.5.0") | .timestamp] | join(" ")'
}
fresh
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
report scan.json CVE-2026-00001
previous_statements
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "another package's decision date is not this finding's first seen" "2026-08-28T06:00:00Z" "$(openssl_first_seen)"
#      The control: the compiler's own earlier statement for the same package
#      and CVE id still carries, with the not_affected one standing before it.
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:apk/alpine/openssl@3.5.0"}]}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "the compiler's own earlier statement still carries its first seen" "2026-07-01T00:00:00Z" "$(openssl_first_seen)"

# 33c: first seen belongs to the finding on ONE package (Req 6.40), also when
#      the earlier statement is the compiler's own. The previous document holds
#      an under_investigation statement for x/net under a CVE id; today the
#      same id is reported on openssl as well. openssl is first seen today:
#      stamped with x/net's date its clock would start weeks before anyone saw
#      it there. x/net keeps the date it was first seen.
xnet_first_seen() {
  doc -r '[.statements[] | select(.status == "under_investigation" and .products[0].subcomponents[0]."@id" == "pkg:golang/golang.org/x/net@v0.30.0") | .timestamp] | join(" ")'
}
fresh
report scan-xnet.json CVE-2026-00001 pkg:golang/golang.org/x/net@v0.30.0
report scan-openssl.json CVE-2026-00001
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:golang/golang.org/x/net@v0.30.0"}]}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan-xnet.json $SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "a package first seen today is stamped today, not with another package's first seen" "2026-08-28T06:00:00Z" "$(openssl_first_seen)"
check "and the package stated before keeps its own first seen"                            "2026-07-01T00:00:00Z" "$(xnet_first_seen)"
#      The control: a previous statement that names no package (a document
#      from before subcomponent scoping) is about the finding as such, and
#      still hands its first seen to the package reported today.
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000"}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "a previous statement naming no package still carries its first seen" "2026-07-01T00:00:00Z" "$(openssl_first_seen)"

# 33d: the version is not package identity for first seen (Req 6.40). A rebuild
#      that moves openssl from 3.5.0 to 3.5.1, still vulnerable under the same
#      CVE id, is the same finding on the same package: its clock keeps
#      running from the day it was first seen, and a patch release that does
#      not fix it must not restart it. Qualifiers after "?" are not identity
#      either (26e). Another package under the same id is still first seen
#      today (33c), so this is not the old "closest statement" fallback.
first_seen_of() { # $1 = package purl as reported today
  doc -r --arg purl "$1" '[.statements[] | select(.status == "under_investigation" and .products[0].subcomponents[0]."@id" == $purl) | .timestamp] | join(" ")'
}
fresh
report scan-openssl.json CVE-2026-00001 pkg:apk/alpine/openssl@3.5.1
report scan-xnet.json CVE-2026-00001 pkg:golang/golang.org/x/net@v0.30.0
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:apk/alpine/openssl@3.5.0"}]}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json $SB/scan-xnet.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "the same package at another version keeps its first seen" "2026-07-01T00:00:00Z" "$(first_seen_of pkg:apk/alpine/openssl@3.5.1)"
check "and another package under the same id is still stamped today" "2026-08-28T06:00:00Z" "$(xnet_first_seen)"
#      The same with qualifiers: the previous statement was written from the
#      arm64 report, today's finding arrives from the amd64 one.
report scan-openssl.json CVE-2026-00001 "pkg:apk/alpine/openssl@3.5.0?arch=x86_64"
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:apk/alpine/openssl@3.5.0?arch=aarch64"}]}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "the same package with other qualifiers keeps its first seen" "2026-07-01T00:00:00Z" "$(first_seen_of "pkg:apk/alpine/openssl@3.5.0?arch=x86_64")"

# 33e: an "@" before the last "/" belongs to the name, not to a version
#      (Req 6.40). pkg:npm/@scope/name carries no version at all, and read as
#      one it would be the package "pkg:npm/" at version "scope/name": every
#      scoped npm package under one CVE id would then be one package and share
#      one clock. Each keeps its own first seen and neither takes the other's.
fresh
report scan-name.json CVE-2026-00001 pkg:npm/@scope/name
report scan-other.json CVE-2026-00001 pkg:npm/@scope/other
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:npm/@scope/name"}]}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}
  ,{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:npm/@scope/other"}]}],
   "status":"under_investigation","timestamp":"2026-07-15T00:00:00Z"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan-name.json $SB/scan-other.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "a scoped package keeps its own first seen"            "2026-07-01T00:00:00Z" "$(first_seen_of pkg:npm/@scope/name)"
check "and so does a second package under the same scope"    "2026-07-15T00:00:00Z" "$(first_seen_of pkg:npm/@scope/other)"
#      The one that tells the two apart: only @scope/name was stated before,
#      so @scope/other is first seen today and must not start on its
#      neighbour's clock (33c, for a purl whose only "@" is the scope).
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:npm/@scope/name"}]}],
   "status":"under_investigation","timestamp":"2026-07-01T00:00:00Z"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan-name.json $SB/scan-other.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "the scoped package stated before keeps its first seen"                  "2026-07-01T00:00:00Z" "$(first_seen_of pkg:npm/@scope/name)"
check "and its neighbour in the scope is stamped today, not with that first seen" "2026-08-28T06:00:00Z" "$(first_seen_of pkg:npm/@scope/other)"

# 33f: the preference order when the candidates mix (Req 6.40). The previous
#      document holds, under one CVE id, a statement naming no package with
#      today's status and a statement for the same package at another version
#      with the other status (an exception that has lapsed since). The same
#      package beats the unnamed statement, whatever its status: first seen is
#      the day the finding was seen on this package, and the unnamed statement
#      is only the answer when nothing names the package.
fresh
report scan-openssl.json CVE-2026-00001 pkg:apk/alpine/openssl@3.5.1
previous_statements ',{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000"}],
   "status":"under_investigation","timestamp":"2026-06-01T00:00:00Z"}
  ,{"vulnerability":{"name":"CVE-2026-00001"},
   "products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000",
                "subcomponents":[{"@id":"pkg:apk/alpine/openssl@3.5.0"}]}],
   "status":"affected","timestamp":"2026-07-01T00:00:00Z",
   "action_statement":"transfer: waiting on an openssl release"}'
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "the same package in the other status beats a statement naming no package" "2026-07-01T00:00:00Z" "$(first_seen_of pkg:apk/alpine/openssl@3.5.1)"

# 33g: qualifiers and subpath are not package identity on their own account
#      (Req 6.40). 33d's qualifier case carries a version, and cutting the
#      version there takes the qualifiers with it, so it never reaches the
#      step that cuts them. A purl without a version has nothing else to cut
#      them: the arm64 and the amd64 report of one unversioned package are one
#      finding on one package, and so are two subpaths of one module.
prev_st() { # $1 = package purl ("" names none), $2 = status, [$3 = timestamp]; prints one further statement
  local subs="" ts=""
  [ -n "$1" ] && subs=",\"subcomponents\":[{\"@id\":\"$1\"}]"
  [ -n "${3:-}" ] && ts=",\"timestamp\":\"$3\""
  printf ',{"vulnerability":{"name":"CVE-2026-00001"},"products":[{"@id":"pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000"%s}],"status":"%s"%s}\n' "$subs" "$2" "$ts"
}
last_updated_of() { # $1 = package purl as reported today
  doc -r --arg purl "$1" '[.statements[] | select(.status == "under_investigation" and .products[0].subcomponents[0]."@id" == $purl) | .last_updated // "none"] | join(" ")'
}
fresh
report scan-openssl.json CVE-2026-00001 "pkg:apk/alpine/openssl?arch=x86_64"
previous_statements "$(prev_st "pkg:apk/alpine/openssl?arch=aarch64" under_investigation 2026-07-01T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "a package without a version keeps its first seen across qualifiers" "2026-07-01T00:00:00Z" "$(first_seen_of "pkg:apk/alpine/openssl?arch=x86_64")"
report scan-xnet.json CVE-2026-00001 "pkg:golang/golang.org/x/net#idna"
previous_statements "$(prev_st "pkg:golang/golang.org/x/net#http2" under_investigation 2026-07-01T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-xnet.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "and across subpaths" "2026-07-01T00:00:00Z" "$(first_seen_of "pkg:golang/golang.org/x/net#idna")"

# 33h: the exact purl is preferred over the same package at another version
#      (Req 6.40). The previous document holds openssl at two versions, each
#      with its own first seen (two binaries carrying two versions, or a
#      rebuild caught halfway). Today's purl equals one of them exactly, and
#      that one's first seen is taken, whichever of the two is listed first.
fresh
report scan-openssl.json CVE-2026-00001 pkg:apk/alpine/openssl@3.5.1
previous_statements "$(prev_st pkg:apk/alpine/openssl@3.5.0 under_investigation 2026-07-01T00:00:00Z)$(prev_st pkg:apk/alpine/openssl@3.5.1 under_investigation 2026-07-15T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "the exact purl's first seen is taken, listed after the other version" "2026-07-15T00:00:00Z" "$(first_seen_of pkg:apk/alpine/openssl@3.5.1)"
previous_statements "$(prev_st pkg:apk/alpine/openssl@3.5.1 under_investigation 2026-07-15T00:00:00Z)$(prev_st pkg:apk/alpine/openssl@3.5.0 under_investigation 2026-07-01T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "and listed before it"                                                 "2026-07-15T00:00:00Z" "$(first_seen_of pkg:apk/alpine/openssl@3.5.1)"

# 33i: a decision's timestamp is not a first seen, also when the decision was
#      about the SAME package (33b covers another package's). The previous
#      document holds a hand-written not_affected for openssl; the decision is
#      no longer in source today and openssl is still reported. Today's
#      under_investigation statement is first seen today: the time someone
#      decided is not the time the finding was seen, and the status page keeps
#      the published first seen for that row.
fresh
report scan-openssl.json CVE-2026-00001
previous_statements "$(prev_st pkg:apk/alpine/openssl@3.5.0 not_affected 2026-04-01T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "a withdrawn decision about the same package is not its first seen" "2026-08-28T06:00:00Z" "$(openssl_first_seen)"
check "and it is not a change to a statement the compiler wrote"          "none"                 "$(last_updated_of pkg:apk/alpine/openssl@3.5.0)"

# 33j: the statement chosen may carry no timestamp (a report without
#      CreatedAt stamps none). First seen is then the package's, from whichever
#      earlier statement about it has one: here the exact purl has none and
#      the same package at another version does. Failing that, the one from a
#      statement naming no package, before falling back to today.
fresh
report scan-openssl.json CVE-2026-00001 pkg:apk/alpine/openssl@3.5.1
previous_statements "$(prev_st pkg:apk/alpine/openssl@3.5.1 under_investigation)$(prev_st pkg:apk/alpine/openssl@3.5.0 under_investigation 2026-07-01T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "an undated statement takes the package's first seen from another version" "2026-07-01T00:00:00Z" "$(first_seen_of pkg:apk/alpine/openssl@3.5.1)"
previous_statements "$(prev_st pkg:apk/alpine/openssl@3.5.1 under_investigation)$(prev_st "" under_investigation 2026-06-01T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "or from a statement naming no package"                                    "2026-06-01T00:00:00Z" "$(first_seen_of pkg:apk/alpine/openssl@3.5.1)"

# 33k: a previous statement naming no package is the previous statement for
#      the package reported today, not only a source for its first seen (33c's
#      control reads the timestamp, which the fallback by finding supplies
#      either way). Naming the package is a change to the packages the
#      statement is about, so it is recorded in last_updated (Req 6.40).
fresh
report scan-openssl.json CVE-2026-00001
previous_statements "$(prev_st "" under_investigation 2026-07-01T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan-openssl.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run >/dev/null
check "a statement naming no package hands over its first seen"   "2026-07-01T00:00:00Z" "$(openssl_first_seen)"
check "and the package it now names is recorded as a change"      "2026-08-28T06:00:00Z" "$(last_updated_of pkg:apk/alpine/openssl@3.5.0)"

# 33l: the package a purl names is decided by ONE rule in two places (Req
#      6.40): package_identity here and packageIdentity in triage/rescan,
#      which keys the vulnerability status by package. The two must not
#      drift, so both suites read the same vectors,
#      triage/rescan/testdata/package-identity.tsv (purl, tab, identity). The
#      function is lifted out of the compiler as written, from its "def" to
#      the next line that is not indented, and run on every vector.
VECTORS="$HERE/../triage/rescan/testdata/package-identity.tsv"
identity_def=$(awk '/^def package_identity[(]/{on=1; print; next} on && /^[^ \t]/{exit} on{print}' "$COMPILE")
identity_out=$(IDENTITY_DEF="$identity_def" python3 - "$VECTORS" 2>&1 <<'PY'
import os, sys
exec(os.environ["IDENTITY_DEF"])
vectors = differ = 0
with open(sys.argv[1]) as fh:
    for line in fh.read().removesuffix("\n").split("\n"):
        if line.startswith("#"):
            continue
        purl, tab, want = line.partition("\t")
        if not tab:
            differ += 1
            print(f"not purl<TAB>identity: {line!r}")
            continue
        vectors += 1
        got = package_identity(purl)
        if got != want:
            differ += 1
            print(f"package_identity({purl!r}) = {got!r}, want {want!r}")
if not differ:
    print(f"{vectors} vectors agree")
PY
)
check "package_identity agrees with the vectors shared with triage/rescan" "15 vectors agree" "$identity_out"

# 34: an exception naming a finding the report lists nowhere compiles to
#     nothing: an affected statement about a finding this digest does not
#     carry would be an invented claim (Req 6.38 "naming a finding in that
#     document's digest").
fresh
exceptions CVE-2026-77777 2026-11-02
report scan.json CVE-2026-99999
run_x >/dev/null
check "no statement for a finding the digest does not carry" "0" "$(doc '[.statements[] | select(.vulnerability.name=="CVE-2026-77777")] | length')"

# 35: the compile report counts what this lane produced, so a job summary can
#     render it without grepping prose (Req 6.32).
fresh
exceptions CVE-2026-56853 2026-11-02
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
COMPILE_VEX_REPORT="$SB/report.json" run_x >/dev/null
check "report counts affected statements" "1" "$(jq '.affected' "$SB/report.json")"
check "and lapses"                        "0" "$(jq '.lapsed' "$SB/report.json")"

# 36: an exception file that does not exist is the common case (most images
#     carry no exceptions) and compiles as before, never as an error.
fresh
report scan.json CVE-2026-99999
out=$(COMPILE_VEX_EXCEPTIONS="$SB/absent.yaml" COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run; echo "rc=$?")
contains "no exception file is not an error" "$out" "rc=0"
check "and the uncovered finding is still stated" "under_investigation" "$(doc -r '.statements[0].status')"

# --- task 10.3: a carried-forward statement names its open issue ------------
#
# The rescan files one issue per finding (Req 6.3) and promised the link back
# in the published statement (task 9.1). An open `cve` issue for a finding the
# compiler states as affected or under_investigation is named in that
# statement's status notes, which is a content change and so is what triggers
# the one re-attestation that publishes it (Req 6.40).

# 37: the issue URL lands in the notes of compiler-written statements only.
fresh
exceptions CVE-2026-56853 2026-11-02
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
src a.json "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana" not_affected
printf '{"CVE-2026-56853":"https://github.com/acme/dhc/issues/77","CVE-2026-00001":"https://github.com/acme/dhc/issues/78"}\n' > "$SB/issues.json"
COMPILE_VEX_ISSUES="$SB/issues.json" run_x >/dev/null
contains "the affected statement names its issue" "$(doc -r '.statements[] | select(.status=="affected") | .status_notes')" "issues/77"
check "a source statement is left as authored" "null" "$(doc -r '.statements[] | select(.status=="not_affected") | .status_notes')"

# 38: an issue that appears later is a content change: the carried-forward
#     statement keeps first seen and records the change (Req 6.40).
fresh
exceptions CVE-2026-56853 2026-11-02 "transfer: waiting on a release built with go1.26.7"
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
run_x >/dev/null
same=$(doc -r '.statements[0].action_statement')
previous_affected "$same"
printf '{"CVE-2026-56853":"https://github.com/acme/dhc/issues/77"}\n' > "$SB/issues.json"
COMPILE_VEX_ISSUES="$SB/issues.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run_x >/dev/null
check "first seen kept"                   "2026-07-01T00:00:00Z" "$(doc -r '.statements[0].timestamp')"
check "and the new link is a recorded change" "2026-08-28T06:00:00Z" "$(doc -r '.statements[0].last_updated')"

# 39: a map that does not exist is a usage error, never "no issues".
fresh
report scan.json CVE-2026-99999
out=$(COMPILE_VEX_ISSUES="$SB/absent.json" COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run; echo "rc=$?")
contains "a missing issue map fails loudly" "$out" "absent.json"
contains "and exits non-zero"               "$out" "rc=2"

# 40: one finding, one package, two statuses (measured 2026-09-04 on grafana
#     13.1.2): a stdlib CVE is excepted in the zipkin binary (affected) and
#     uncovered in the server binary (under_investigation), so the document
#     carries both, and a recompile from the same inputs must pair each with its
#     own kind. Paired across kinds, the loser is re-stamped on every compile,
#     the document differs daily, and the digest is re-attested for nothing.
report_both() { # $1 = filename, $2 = CVE, $3 = statement text, $4 = purl, [$5 = CreatedAt]
  cat > "$SB/$1" <<JSON
{"SchemaVersion":2,"CreatedAt":"${5:-2026-08-28T06:00:00Z}",
 "ArtifactName":"ghcr.io/mm-weber/dhc/grafana",
 "Results":[
  {"Target":"usr/share/grafana/bin/grafana","Class":"lang-pkgs","Type":"gobinary",
   "Vulnerabilities":[{"VulnerabilityID":"$2","PkgName":"stdlib","Severity":"HIGH",
                       "PkgIdentifier":{"PURL":"$4"}}]},
  {"Target":"usr/share/grafana/data/plugins-bundled/zipkin/gpx_grafana-zipkin-datasource_linux_amd64",
   "Class":"lang-pkgs","Type":"gobinary",
   "ExperimentalModifiedFindings":[
     {"Type":"vulnerability","Status":"ignored","Statement":"$3","Source":"triage/accepted-risk/grafana.yaml",
      "Finding":{"VulnerabilityID":"$2","PkgName":"stdlib","Severity":"HIGH",
                 "PkgIdentifier":{"PURL":"$4"}}}]}]}
JSON
}
canon() { python3 -c 'import json,sys; print(sorted(json.dumps(s, sort_keys=True) for s in json.load(open(sys.argv[1]))["statements"]))' "$1"; }
fresh
exceptions CVE-2026-39821 2026-11-02 "transfer: waiting on a grafana release that bundles grafana-zipkin-datasource v12.4.7+"
report_both scan.json CVE-2026-39821 "transfer: waiting on a grafana release that bundles grafana-zipkin-datasource v12.4.7+" "pkg:golang/stdlib@v1.26.3"
run_x >/dev/null
check "both statuses are published for the finding" "affected under_investigation" "$(doc -r '[.statements[] | select(.vulnerability.name=="CVE-2026-39821") | .status] | sort | join(" ")')"
cp "$SB/out/grafana.openvex.json" "$SB/previous.json"
COMPILE_VEX_PREVIOUS="$SB/previous.json" run_x >/dev/null
check "a recompile from the same inputs re-stamps nothing" "" "$(doc -r '.statements[] | select(.last_updated != null) | "\(.vulnerability.name) \(.status)"')"
check "and the statement set is the previous one" "true" "$([ "$(canon "$SB/previous.json")" = "$(canon "$SB/out/grafana.openvex.json")" ] && echo true || echo false)"

# 40b: the transition is not a collision. A finding published under_investigation
#      before its exception was decided pairs with the new affected statement:
#      first seen stands and the decision is a recorded change (Req 6.40), while
#      the still-uncovered binary's statement pairs with its own kind, unchanged.
fresh
report scan.json CVE-2026-39821 pkg:golang/stdlib@v1.26.3 usr/share/grafana/bin/grafana
run_x >/dev/null
check "before the decision: one under_investigation statement" "under_investigation" "$(doc -r '[.statements[] | select(.vulnerability.name=="CVE-2026-39821") | .status] | join(" ")')"
cp "$SB/out/grafana.openvex.json" "$SB/previous.json"
exceptions CVE-2026-39821 2026-11-02 "transfer: waiting on a grafana release that bundles grafana-zipkin-datasource v12.4.7+"
report_both scan.json CVE-2026-39821 "transfer: waiting on a grafana release that bundles grafana-zipkin-datasource v12.4.7+" "pkg:golang/stdlib@v1.26.3" 2026-09-01T06:00:00Z
COMPILE_VEX_PREVIOUS="$SB/previous.json" run_x >/dev/null
check "the decision keeps the finding's first seen" "2026-08-28T06:00:00Z" "$(doc -r '.statements[] | select(.vulnerability.name=="CVE-2026-39821" and .status=="affected") | .timestamp')"
check "and is a recorded change"                    "2026-09-01T06:00:00Z" "$(doc -r '.statements[] | select(.vulnerability.name=="CVE-2026-39821" and .status=="affected") | .last_updated')"
check "the uncovered binary's statement is unchanged" "2026-08-28T06:00:00Z null" "$(doc -r '.statements[] | select(.vulnerability.name=="CVE-2026-39821" and .status=="under_investigation") | "\(.timestamp) \(.last_updated)"')"

# --- the time rule: a calendar day is a plain ISO date -----------------------
#
# One written time rule for the repository (spike of 2026-12-01): a calendar
# day (decided_at, expired_at) is YYYY-MM-DD and nothing else. YAML reads
# '2027-02-20 00:00:00' and '2027-02-20T23:30:00-05:00' as datetimes, and the
# compiler's date reader cut both to a day without a word: the second one is
# 2027-02-21 in UTC, so the published "Expires:" was a day nobody wrote.

# 41: an accepted-risk entry whose expired_at or decided_at is not a plain ISO
#     date is refused by name: non-zero exit, one line naming the file, the
#     entry and the field, and no document written. A plain date compiles as
#     before (the control, so a compiler that refuses everything cannot pass).
refused_date() { # $1 = field, $2 = decided_at, $3 = expired_at, $4 = the form, for the case name
  local out rc line
  fresh
  EXC_DECIDED_AT="$2" exceptions CVE-2026-56853 "$3" "transfer: waiting on a release built with go1.26.7"
  report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
  out=$(run_x); rc=$?
  line=$(grep -F "grafana.yaml" <<<"$out" | grep -F "CVE-2026-56853" | grep -F "$1" | head -n 1)
  if [ "$rc" -ne 0 ]; then echo "ok   $1 as $4 exits non-zero"
  else echo "FAIL $1 as $4 exits non-zero: exit 0"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); fi
  if [ -n "$line" ]; then echo "ok   $1 as $4 is refused naming the file, the entry and the field"
  else echo "FAIL $1 as $4 is refused naming the file, the entry and the field: no line names grafana.yaml, CVE-2026-56853 and $1 in:"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); fi
  check "$1 as $4 writes no document" "" "$(ls "$SB/out")"
}
refused_date expired_at 2026-08-10            "2027-02-20 00:00:00"       "a datetime with a space"
refused_date expired_at 2026-08-10            "2027-02-20T23:30:00-05:00" "a datetime with an offset"
refused_date decided_at "2026-08-10 00:00:00" 2027-02-20                  "a datetime with a space"
refused_date decided_at "2026-08-10T23:30:00-05:00" 2027-02-20            "a datetime with an offset"
fresh
EXC_DECIDED_AT=2026-08-10 exceptions CVE-2026-56853 2027-02-20 "transfer: waiting on a release built with go1.26.7"
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
out=$(run_x; echo "rc=$?")
contains "plain ISO dates compile as before" "$out" "rc=0"
check "and the entry is published as affected" "affected" "$(doc -r '.statements[0].status')"

# --- the time rule: an instant is compared after parsing, and never guessed ---
#
# An instant is an RFC 3339 UTC timestamp to the second, and two instants are
# compared after parsing, never as text. The compiler picked the newest of
# several timestamps with a text max() in two places (the compile stamp from
# the reports' CreatedAt, the document timestamp from the statements' stamps),
# and took the wall clock when no report carried a CreatedAt.

# 42: the newest of several report instants is the later instant, written in
#     UTC to the second; a report without a CreatedAt is refused by name.
report_at() { # $1 = filename, $2 = CVE, $3 = CreatedAt ("" = the report carries none)
  local created=""
  [ -n "$3" ] && created="\"CreatedAt\":\"$3\","
  cat > "$SB/$1" <<JSON
{"SchemaVersion":2,$created
 "ArtifactName":"ghcr.io/mm-weber/dhc/grafana",
 "Results":[{"Target":"grafana","Class":"os-pkgs","Vulnerabilities":[
   {"VulnerabilityID":"$2","PkgName":"openssl","Severity":"HIGH",
    "PkgIdentifier":{"PURL":"pkg:apk/alpine/openssl@3.5.0"}}]}]}
JSON
}
# (a) an offset: 2026-12-02T00:30:00+02:00 is 22:30 UTC on the 1st, so the
#     23:00Z report is the later instant although its text sorts lower.
fresh
report_at scan-amd64.json CVE-2026-11111 2026-12-02T00:30:00+02:00
report_at scan-arm64.json CVE-2026-22222 2026-12-01T23:00:00Z
out=$(COMPILE_VEX_SCAN_REPORTS="$SB/scan-amd64.json $SB/scan-arm64.json" run; echo "rc=$?")
contains "two reports with different offsets compile" "$out" "rc=0"
check "the document timestamp is the later instant, in UTC to the second" "2026-12-01T23:00:00Z" "$(doc -r '.timestamp')"
# (b) mixed precision: the report with the fraction is the newer one, and it is
#     written to the second, neither with its fraction nor rounded up.
fresh
report_at scan-amd64.json CVE-2026-11111 2026-12-01T10:00:01Z
report_at scan-arm64.json CVE-2026-22222 2026-12-01T10:00:01.900000000Z
out=$(COMPILE_VEX_SCAN_REPORTS="$SB/scan-amd64.json $SB/scan-arm64.json" run; echo "rc=$?")
contains "two reports of mixed precision compile" "$out" "rc=0"
check "the document timestamp is the newer instant, to the second" "2026-12-01T10:00:01Z" "$(doc -r '.timestamp')"
# (c) no report carries a CreatedAt: the day of the evidence is unknown, and
#     measured against the wall clock nothing would ever count as expired.
fresh
report_at scan.json CVE-2026-11111 ""
out=$(COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run); rc=$?
line=$(grep -F "scan.json" <<<"$out" | grep -F "CreatedAt" | head -n 1)
if [ "$rc" -ne 0 ]; then echo "ok   a compile whose reports carry no CreatedAt exits non-zero"
else echo "FAIL a compile whose reports carry no CreatedAt exits non-zero: exit 0"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); fi
if [ -n "$line" ]; then echo "ok   and is refused naming the report and the missing CreatedAt"
else echo "FAIL and is refused naming the report and the missing CreatedAt: no line names scan.json and CreatedAt in:"; echo "$out" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); fi
check "and writes no document" "" "$(ls "$SB/out")"

# --- pins from the mutation review of the time rule ---------------------------

ZIPKIN="usr/share/grafana/data/plugins-bundled/zipkin/gpx_grafana-zipkin-datasource_linux_amd64"
stamped() { # $1 = a report under $SB that a helper above wrote, $2 = the CreatedAt it gets
  sed -i "s|\"CreatedAt\":\"[^\"]*\"|\"CreatedAt\":\"$2\"|" "$SB/$1"
}
run_reports() { # the report files under $SB, in the order given
  local list="" f
  for f in "$@"; do list="$list$SB/$f "; done
  COMPILE_VEX_EXCEPTIONS="$SB/accepted-risk/grafana.yaml" COMPILE_VEX_SCAN_REPORTS="$list" run
}

# 43: the expiry-day boundary (owner's decision of 2026-12-01, Trivy's reading
#     product wide). expired_at is the first day without coverage: Trivy drops
#     the entry at midnight UTC at the start of expired_at, so an entry is
#     live while the report's UTC day < expired_at and expired from that day
#     on. A report created on the day before, up to its last second in UTC,
#     still publishes the entry as affected (covered, not lapsed); a report
#     created on expired_at, from its first second in UTC, reads it as lapsed:
#     the finding it still reports gets the lapse wording.
fresh
exceptions CVE-2026-56853 2026-08-28 "transfer: waiting on a release built with go1.26.7"
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
stamped scan.json 2026-08-27T23:59:59Z
run_x >/dev/null
check "a report created the day before the expiry day publishes the entry as affected" "affected" "$(doc -r '[.statements[].status] | join(" ")')"
fresh
exceptions CVE-2026-56853 2026-08-28
report scan.json CVE-2026-56853 "pkg:golang/stdlib@v1.26.4" "$ZIPKIN"
stamped scan.json 2026-08-28T00:00:00Z
run_x >/dev/null
check "a report created on the expiry day publishes no affected statement" "under_investigation" "$(doc -r '[.statements[].status] | join(" ")')"
contains "and names the lapse" "$(doc -r '.statements[0].status_notes')" "expired on 2026-08-28"

# 44: the day exceptions are measured against is the UTC day of the NEWEST
#     report, whatever the order the reports are given in. Two reports, of
#     2026-08-27 and of 2026-08-29, and an exception that expired between
#     them, on 2026-08-28: measured against the older report, or against the
#     one that happens to be given last, the exception would still run.
newest_report_case() { # the two report files, in the order they are given to the compiler
  fresh
  exceptions CVE-2026-56853 2026-08-28
  report scan-old.json CVE-2026-56853 "pkg:golang/stdlib@v1.26.4" "$ZIPKIN"
  stamped scan-old.json 2026-08-27T06:00:00Z
  report scan-new.json CVE-2026-56853 "pkg:golang/stdlib@v1.26.4" "$ZIPKIN"
  stamped scan-new.json 2026-08-29T06:00:00Z
  run_reports "$@" >/dev/null
  contains "given as $1 then $2, an exception expired between the two reports is lapsed" \
    "$(doc -r '[.statements[].status_notes] | join(" ")')" "expired on 2026-08-28"
}
newest_report_case scan-new.json scan-old.json
newest_report_case scan-old.json scan-new.json
#     And it is that report's UTC day: 2026-08-29T01:30:00+02:00 is 23:30 UTC
#     on the 28th, the last covered day of an entry with expired_at 2026-08-29,
#     so the entry is still published as affected. Read by its local day, the
#     29th, the report would fall on the expiry day and the entry would lapse.
fresh
exceptions CVE-2026-56853 2026-08-29 "transfer: waiting on a release built with go1.26.7"
report_suppressed scan.json CVE-2026-56853 "transfer: waiting on a release built with go1.26.7"
stamped scan.json 2026-08-29T01:30:00+02:00
run_x >/dev/null
check "a report stamped with an offset is measured on its UTC day" "affected" "$(doc -r '[.statements[].status] | join(" ")')"

# 45: an offset stamp that wins is written as its UTC instant, not as its
#     local reading with a Z behind it: 2026-12-02T02:30:00+02:00 is 00:30 UTC
#     on the 2nd, later than 23:00 UTC on the 1st.
fresh
report_at scan-amd64.json CVE-2026-11111 2026-12-02T02:30:00+02:00
report_at scan-arm64.json CVE-2026-22222 2026-12-01T23:00:00Z
out=$(COMPILE_VEX_SCAN_REPORTS="$SB/scan-amd64.json $SB/scan-arm64.json" run; echo "rc=$?")
contains "two reports, the newer one stamped with an offset, compile" "$out" "rc=0"
check "the document timestamp is the offset stamp's UTC instant" "2026-12-02T00:30:00Z" "$(doc -r '.timestamp')"

# --- F23: a published claim stays whole, a later correction cancels it ------
#
# Owner's decisions of 2026-12-01: VEX is additive. A wrong claim is never
# removed from the source; it is corrected by a LATER statement,
# under_investigation at the same product and subcomponents, saying why. Trivy
# reads the newest statement as the one that decides (measured with Trivy
# 0.76.1 on CVE-2026-100349: after the correction the finding is reported
# again), so the compiler must read it the same way. A not_affected or fixed
# source statement answers a finding only while no later source
# under_investigation follows it with the identical source product @id and the
# identical subcomponent set, "later" compared as instants. A cancelled claim
# is still carried into the document unchanged; it simply answers nothing, so
# what the report still lists is published as the compiler would publish any
# unanswered finding.

CVEX=CVE-2026-100349
G7="pkg:oci/grafana@13.1.7-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
G13="pkg:oci/grafana@13-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
KIN="pkg:golang/github.com/getkin/kin-openapi"
KIN_AT="pkg:golang/github.com/getkin/kin-openapi@v0.133.0"
TEMPO="pkg:golang/github.com/grafana/tempo"
TEMPO_AT="pkg:golang/github.com/grafana/tempo@v1.5.1"
SERVER="usr/share/grafana/bin/grafana"
WHY="The not_affected claim of 2026-10-21 rested on the server linking no openapi3filter; a plugin was found that links it, so the claim no longer holds."

stmt() { # $1 = status, $2 = timestamp, $3 = product @id, $4 = subcomponent purls (space separated, "" = none), [$5 = status_notes]
  jq -nc --arg c "$CVEX" --arg s "$1" --arg t "$2" --arg p "$3" --arg subs "$4" --arg n "${5:-}" '
    {vulnerability: {name: $c},
     products: [{"@id": $p} + (if $subs == "" then {} else {subcomponents: [$subs | split(" ")[] | {"@id": .}]} end)],
     status: $s, timestamp: $t}
    + (if $s == "not_affected" then {justification: "vulnerable_code_not_in_execute_path"} else {} end)
    + (if $n == "" then {} else {status_notes: $n} end)'
}
claim()      { stmt not_affected "$1" "${2:-$G7}" "${3:-$KIN}"; }        # $1 = timestamp, [$2 = product @id], [$3 = subcomponents]
correction() { stmt under_investigation "$1" "${2:-$G7}" "${3:-$KIN}" "$WHY"; }
vex_src() { # $1 = filename under src/, then the statements in document order
  local f="$1"; shift
  printf '%s\n' "$@" | jq -s '{"@context": "https://openvex.dev/ns/v0.2.0", "@id": "https://openvex.dev/docs/public/t",
                               author: "test", version: 1, statements: .}' > "$SB/src/$f"
}
# The build this lane is about: 13.1.7-alpine3.23, also carrying its floating tag.
run_g7() { "$COMPILE" "$SB/src" "$SB/out" grafana "$DIGEST" 13.1.7-alpine3.23 13-alpine3.23 2>&1; }
kin_statuses() { doc -r --arg c "$CVEX" '[.statements[] | select(.vulnerability.name == $c) | .status] | sort | join(" ")'; }
# What the compiler itself derived for the finding: anything for it that is not
# a source statement (no source statement here carries the report's notes).
derived() { # jq expression applied to the derived statements
  doc -r --arg c "$CVEX" --arg why "$WHY" \
    "[.statements[] | select(.vulnerability.name == \$c and (.status == \"under_investigation\" or .status == \"affected\") and .status_notes != \$why)] | $1"
}
# Every source statement reaches the document unchanged: the same members, the
# same subcomponents. Only the product @id is rewritten to the digest (Req 6.29).
carried() {
  local want
  want=$(jq -s -c '[.[].statements[] | .products |= ([.[] | .subcomponents] | unique)]' "$SB"/src/*.json)
  doc -r --argjson want "$want" '[.statements[] | .products |= ([.[] | .subcomponents] | unique)] as $have
    | [$want[] | select(. as $w | $have | any(.[]; . == $w) | not)] | length'
}
report_kin() { # $1 = filename; the release-time scan of 2026-12-01 lists the finding on kin-openapi in the server
  report "$1" "$CVEX" "$KIN_AT" "$SERVER"
  stamped "$1" 2026-12-01T06:00:00Z
}

# 46 (a): the worked example. Claim of 2026-10-21, correction of 2026-12-01,
#     the report lists the finding, no exception. Both source statements are
#     carried unchanged, and the finding is published as under_investigation
#     derived from the report, as any unanswered finding is.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a corrected claim: both source statements and the derived one" "not_affected under_investigation under_investigation" "$(kin_statuses)"
check "and both source statements are carried unchanged" "0" "$(carried)"
check "the derived statement is one, under_investigation" "under_investigation" "$(derived 'map(.status) | join(" ")')"
check "naming the package the report lists" "$KIN_AT" "$(derived 'map(.products[0].subcomponents[0]."@id") | join(" ")')"
contains "and saying it derives from the report" "$(derived 'map(.status_notes) | join(" ")')" "release-time scan report"
#     Which file the compiler reads first does not decide: the correction in a
#     file sorted before the claim's cancels it the same way.
fresh
vex_src a.json "$(correction 2026-12-01T00:00:00Z)"
vex_src b.json "$(claim 2026-10-21T00:00:00Z)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a correction read before its claim still cancels it" "under_investigation" "$(derived 'map(.status) | join(" ")')"

# 46 (b): the same, with an unexpired accepted-risk exception that suppressed
#     the finding: both source statements plus the compiler's affected
#     statement carrying the decision.
run_x_g7() { COMPILE_VEX_EXCEPTIONS="$SB/accepted-risk/grafana.yaml" COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7; }
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z)"
exceptions "$CVEX" 2026-12-31 "transfer: waiting on a grafana release without the openapi3filter path" "" "$KIN"
report_suppressed scan.json "$CVEX" "transfer: waiting on a grafana release without the openapi3filter path" "$KIN_AT"
stamped scan.json 2026-12-01T06:00:00Z
run_x_g7 >/dev/null
check "a corrected claim under a live exception: both plus affected" "affected not_affected under_investigation" "$(kin_statuses)"
check "and both source statements are carried unchanged" "0" "$(carried)"
check "the derived statement is affected" "affected" "$(derived 'map(.status) | join(" ")')"
contains "carrying the exception's action statement" "$(derived 'map(.action_statement // "") | join(" ")')" "waiting on a grafana release without the openapi3filter path"

# 46 (c): the same, with an exception that expired before the report: both
#     plus under_investigation naming the lapse.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z)"
exceptions "$CVEX" 2026-11-30 "" "" "$KIN"
report scan.json "$CVEX" "$KIN_AT" "$ZIPKIN"
stamped scan.json 2026-12-01T06:00:00Z
run_x_g7 >/dev/null
check "a corrected claim under a lapsed exception: both plus under_investigation" "not_affected under_investigation under_investigation" "$(kin_statuses)"
check "and both source statements are carried unchanged" "0" "$(carried)"
contains "the derived statement names the lapse" "$(derived 'map(.status_notes) | join(" ")')" "expired on 2026-11-30"

# 46 (d): claim, correction, then a later fixed: a new claim answers again,
#     nothing is derived, all three source statements are carried.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z)" \
  "$(stmt fixed 2026-12-15T00:00:00Z "$G7" "$KIN")"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a claim after the correction answers again" "fixed not_affected under_investigation" "$(kin_statuses)"
check "and all three source statements are carried unchanged" "0" "$(carried)"
check "and nothing is derived" "0" "$(derived 'length')"

# 46 (e): a correction takes the answer back for the package it names, read
#     as Trivy reads it once every surviving product is this build's digest:
#     for one finding (CVE id and package) the newest surviving statement
#     whose subcomponents name that package, or name none, decides. A
#     correction for another subcomponent, or at a tag this build does not
#     carry (dropped before anything reads it), leaves the claim answering.
#     Replaced here: until F23's second round this case expected a wider
#     subcomponent set, another tag of the same build (13-alpine3.23) and the
#     versionless product to leave the claim answering. All three survive this
#     build's tag check and name kin-openapi, so Trivy reads them as the newest
#     statement for the finding and reports it again.
not_cancelled() { # name, correction statement
  fresh
  vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$2"
  report_kin scan.json
  COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
  check "$1" "0" "$(derived 'length')"
}
takes_back() { # name, correction statement
  fresh
  vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$2"
  report_kin scan.json
  COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
  check "$1" "under_investigation" "$(derived 'map(.status) | join(" ")')"
}
G1="pkg:oci/grafana@13.1.1-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
not_cancelled "a correction for another subcomponent leaves the claim answering" \
  "$(correction 2026-12-01T00:00:00Z "$G7" "$TEMPO")"
not_cancelled "a correction at a tag this build does not carry is dropped, the claim answers" \
  "$(correction 2026-12-01T00:00:00Z "$G1" "$KIN")"
takes_back "a correction for a wider subcomponent set naming the package takes the answer back" \
  "$(correction 2026-12-01T00:00:00Z "$G7" "$KIN $TEMPO")"
takes_back "a correction at the floating tag this build carries takes the answer back" \
  "$(correction 2026-12-01T00:00:00Z "$G13" "$KIN")"
takes_back "a correction at the versionless product takes the answer back" \
  "$(correction 2026-12-01T00:00:00Z "$GRAFANA" "$KIN")"
#     "Later" is an instant, never text. 2026-10-21T01:00:00+02:00 sorts after
#     the claim's 2026-10-21T00:00:00Z as text and is an hour BEFORE it.
not_cancelled "a correction earlier as an instant, later as text, leaves the claim answering" \
  "$(correction 2026-10-21T01:00:00+02:00)"
#     And 2026-10-20T23:30:00-02:00 sorts before it as text and is 01:30 UTC
#     on the 21st, after it: that correction cancels.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-10-20T23:30:00-02:00)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a correction later as an instant, earlier as text, cancels the claim" "under_investigation" "$(derived 'map(.status) | join(" ")')"

# 46 (f): the correction is about one package. Another package's claim under
#     the same CVE id keeps answering; only the corrected package is derived.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z "$G7" "$KIN")" "$(claim 2026-10-21T00:00:00Z "$G7" "$TEMPO")" \
  "$(correction 2026-12-01T00:00:00Z)"
cat > "$SB/scan.json" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-12-01T06:00:00Z",
 "ArtifactName":"ghcr.io/mm-weber/dhc/grafana",
 "Results":[{"Target":"$SERVER","Class":"lang-pkgs","Type":"gobinary","Vulnerabilities":[
   {"VulnerabilityID":"$CVEX","PkgName":"github.com/getkin/kin-openapi","Severity":"HIGH","PkgIdentifier":{"PURL":"$KIN_AT"}},
   {"VulnerabilityID":"$CVEX","PkgName":"github.com/grafana/tempo","Severity":"HIGH","PkgIdentifier":{"PURL":"$TEMPO_AT"}}]}]}
JSON
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "the corrected package alone is derived" "$KIN_AT" "$(derived 'map(.products[0].subcomponents[0]."@id") | join(" ")')"
check "and every source statement is carried unchanged" "0" "$(carried)"

# 46 (g): first seen of the derived statement is the report's, or a previous
#     document's for the compiler's own statement, never the cancelled
#     claim's timestamp (a decision's time is not a first seen, 33b, 33i).
prev_doc() { # the statements of the previously attested document
  printf '%s\n' "$@" | jq -s --arg d "pkg:oci/grafana@sha256:0000000000000000000000000000000000000000000000000000000000000000" \
    '{"@context": "https://openvex.dev/ns/v0.2.0", "@id": "https://openvex.dev/docs/dhc/previous",
      author: "dhc-pipeline triage", version: 1, statements: [.[] | .products[0]["@id"] = $d]}' > "$SB/previous.json"
}
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "with no previous document, first seen is the report's" "2026-12-01T06:00:00Z" "$(derived 'map(.timestamp) | join(" ")')"
#     The previous document carried the claim as compiled then: its time is a
#     decision's, and the finding is first seen today.
prev_doc "$(claim 2026-10-21T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run_g7 >/dev/null
check "the cancelled claim's time is not first seen" "2026-12-01T06:00:00Z" "$(derived 'map(.timestamp) | join(" ")')"
#     The previous document carried the compiler's own statement for the
#     package: that first seen carries.
prev_doc "$(claim 2026-10-21T00:00:00Z)" "$(stmt under_investigation 2026-11-15T00:00:00Z "$G7" "$KIN_AT" "uncovered at release time")"
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run_g7 >/dev/null
check "a previous derived statement's first seen carries" "2026-11-15T00:00:00Z" "$(derived 'map(.timestamp) | join(" ")')"

# 46 (h): the newest surviving statement for the finding decides, whatever
#     product each one names. A versionless not_affected of 2026-11-15 beside
#     the 13.1.7 claim, and only the 13.1.7 claim corrected on 2026-12-01: the
#     correction is the newest statement naming kin-openapi, so the finding is
#     no longer answered, and what the report lists is derived.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(claim 2026-11-15T00:00:00Z "$GRAFANA")" \
  "$(correction 2026-12-01T00:00:00Z)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a versionless claim beside the corrected one does not keep answering" "under_investigation" "$(derived 'map(.status) | join(" ")')"
check "and every source statement is carried unchanged" "0" "$(carried)"
#     The same under a live exception: the derived statement is affected.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(claim 2026-11-15T00:00:00Z "$GRAFANA")" \
  "$(correction 2026-12-01T00:00:00Z)"
exceptions "$CVEX" 2026-12-31 "transfer: waiting on a grafana release without the openapi3filter path" "" "$KIN"
report_suppressed scan.json "$CVEX" "transfer: waiting on a grafana release without the openapi3filter path" "$KIN_AT"
stamped scan.json 2026-12-01T06:00:00Z
run_x_g7 >/dev/null
check "and under a live exception it is published as affected" "affected" "$(derived 'map(.status) | join(" ")')"

# 46 (i): a re-claim after the correction answers, at any surviving product:
#     claim at 13.1.7, correction at the floating tag, re-claim versionless.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z "$G13")" \
  "$(claim 2026-12-15T00:00:00Z "$GRAFANA")"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a re-claim after the correction answers" "0" "$(derived 'length')"
#     Correction, re-claim, second correction: the second correction is the
#     newest, so the finding is not answered.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z "$G13")" \
  "$(claim 2026-12-15T00:00:00Z "$GRAFANA")" "$(correction 2026-12-20T00:00:00Z "$G13")"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "correction, re-claim, second correction: not answered" "under_investigation" "$(derived 'map(.status) | join(" ")')"

# 46 (j): another package's claim stays when the correction is at the
#     floating tag: tempo is answered, only kin-openapi is derived.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z "$G7" "$KIN")" "$(claim 2026-10-21T00:00:00Z "$G7" "$TEMPO")" \
  "$(correction 2026-12-01T00:00:00Z "$G13" "$KIN")"
cat > "$SB/scan.json" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-12-01T06:00:00Z",
 "ArtifactName":"ghcr.io/mm-weber/dhc/grafana",
 "Results":[{"Target":"$SERVER","Class":"lang-pkgs","Type":"gobinary","Vulnerabilities":[
   {"VulnerabilityID":"$CVEX","PkgName":"github.com/getkin/kin-openapi","Severity":"HIGH","PkgIdentifier":{"PURL":"$KIN_AT"}},
   {"VulnerabilityID":"$CVEX","PkgName":"github.com/grafana/tempo","Severity":"HIGH","PkgIdentifier":{"PURL":"$TEMPO_AT"}}]}]}
JSON
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a correction at the floating tag derives the corrected package alone" "$KIN_AT" "$(derived 'map(.products[0].subcomponents[0]."@id") | join(" ")')"

# 46 (k): a SOURCE under_investigation carried in the previous document is a
#     correction, not a statement the compiler wrote: its timestamp is not a
#     first seen, and it is not the previous statement for the derived one.
#     The derived statement reads as it would with no previous document.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-11-20T00:00:00Z)"
report_kin scan.json
prev_doc "$(claim 2026-10-21T00:00:00Z)" "$(correction 2026-11-20T00:00:00Z)"
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run_g7 >/dev/null
check "a previous source correction's time is not first seen" "2026-12-01T06:00:00Z" "$(derived 'map(.timestamp) | join(" ")')"
check "and it is not recorded as a change" "none" "$(derived 'map(.last_updated // "none") | join(" ")')"

# 46 (l): equal instants. The lint refuses a correction at its claim's
#     instant, but the compiler reads the array as Trivy 0.76.1 does
#     (measured): at one instant the statement EARLIER in the array decides.
#     Claim then correction: suppressed, so answered, nothing derived.
#     Correction then claim: reported, so not answered, derived. "Later" for a
#     correction is strictly later; at the same instant only the order counts.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-12-01T00:00:00Z)" "$(correction 2026-12-01T00:00:00Z)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "same instant, claim first: answered" "0" "$(derived 'length')"
fresh
vex_src "$CVEX.openvex.json" "$(correction 2026-12-01T00:00:00Z)" "$(claim 2026-12-01T00:00:00Z)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "same instant, correction first: not answered" "under_investigation" "$(derived 'map(.status) | join(" ")')"

# 46 (m): only under_investigation corrects. The compiler's own affected
#     statement of 2026-11-20 in the previous document (a source affected is
#     refused by the lint) is not a correction of the claim of 2026-10-21.
fresh
vex_src "$CVEX.openvex.json" "$(claim 2026-10-21T00:00:00Z)"
report_kin scan.json
prev_doc "$(claim 2026-10-21T00:00:00Z)" "$(stmt affected 2026-11-20T00:00:00Z "$G7" "$KIN_AT" "accepted-risk exception in grafana.yaml")"
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" COMPILE_VEX_PREVIOUS="$SB/previous.json" run_g7 >/dev/null
check "a previous affected statement does not take the answer back" "0" "$(derived 'length')"

# 46 (n): a claim whose timestamp does not read as an instant cannot be shown
#     newer than a correction, so it does not outrank one: with a correction
#     of 2026-12-01 at the same product the finding is not answered.
fresh
vex_src "$CVEX.openvex.json" "$(claim not-a-time)" "$(correction 2026-12-01T00:00:00Z)"
report_kin scan.json
COMPILE_VEX_SCAN_REPORTS="$SB/scan.json" run_g7 >/dev/null
check "a claim with an unreadable timestamp does not outrank a correction" "under_investigation" "$(derived 'map(.status) | join(" ")')"

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all tests passed"
