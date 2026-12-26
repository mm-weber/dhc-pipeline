#!/usr/bin/env bash
# Tests for scripts/control-check.sh <root> <dir> <pairs>: the control check of
# Req 6.78. Before a close on absence is graded, the scanner is asked the known
# pairs (versions it must report and versions it must be silent on), and only a
# scanner that answers each one as recorded is asked the run's documents. The
# documents lie at <dir>/<issue>/<hex>.cdx.json, and each answer is written
# beside its document as <hex>.answer.json.
#
# Trivy itself is stubbed: what this suite pins is the order, the invocation and
# the refusals, not Trivy's matching. The stub answers a document from the
# document: every component that expects "reported <id>" (as the pairs do) and
# every bom-ref a case lists in STUB_REPORTED.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/control-check.sh"
PAIRS="$HERE/../triage/control-pairs.cdx.json"
FAILURES=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
# want <label> <expected> <command...>: what was expected beside what came.
want() {
  local label="$1" expected="$2"; shift 2
  if "$@" >/dev/null 2>&1; then pass "$label"; else fail "$label" "expected: $expected" "got:" "$(shown)"; fi
}
shown() {
  printf 'rc=%s\nstdout: %s\nstderr: %s\n' "$rc" "$out" "$err"
  printf 'calls of the stub scanner:\n'; cat "$SB/calls"
  printf 'files under the directory:\n'; (cd "$DIR" && find . -type f | sort)
}

fresh() { # sandbox: a stub trivy, a copy of the pairs file, an empty directory
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  DIR="$SB/control"
  mkdir -p "$SB/bin" "$DIR"
  : > "$SB/calls"
  cp "$PAIRS" "$SB/control-pairs.cdx.json"
  cat > "$SB/bin/trivy" <<'STUB'
#!/usr/bin/env bash
# One line per call, each argument quoted so that an empty one stays visible.
{ printf '%q ' "$@"; echo; } >> "$STUB_LOG"
if [ "$1" = version ]; then
  echo '{"Version":"0.77.0","VulnerabilityDB":{"UpdatedAt":"2026-12-26T07:15:28Z"}}'
  exit 0
fi
[ "$1" = sbom ] || { echo "stub trivy: unexpected call: $*" >&2; exit 2; }
out=""; prev=""; doc=""
for a in "$@"; do
  [ "$prev" = "--output" ] && out="$a"
  prev="$a"; doc="$a"
done
[ -n "$out" ] || { echo "stub trivy: no --output" >&2; exit 2; }
if [ -n "${STUB_FAIL:-}" ] && [[ "$doc" == *"$STUB_FAIL" ]]; then
  # Half an answer left behind, so the caller has something to clean up.
  printf '{"SchemaVersion":2,' > "$out"
  echo "stub trivy: FATAL this document cannot be scanned" >&2
  exit 1
fi
jq --arg wrong "${STUB_WRONG:-}" --arg also "${STUB_REPORTED:-}" --arg id "${STUB_ID:-}" '
  ($also | split(" ")) as $more
  | [ .components[]
      | ."bom-ref" as $ref
      | select($ref != $wrong)
      | ( (.properties[]? | select(.name == "dhc:control:expect") | .value
            | select(startswith("reported ")) | ltrimstr("reported ")),
          (select($more | index($ref)) | $id) )
      | {VulnerabilityID: ., PkgIdentifier: {BOMRef: $ref}} ] as $found
  | {SchemaVersion: 2, CreatedAt: "2026-12-26T14:05:09Z", ArtifactType: "cyclonedx"}
    # Trivy writes no Results key at all when it reports nothing.
    + (if ($found | length) > 0 then {Results: [{Target: "", Vulnerabilities: $found}]} else {} end)
' "$doc" > "$out"
STUB
  chmod +x "$SB/bin/trivy"
}

# document <issue>/<name> <package URL...>: a document as the command writes one.
document() {
  local path="$DIR/$1.cdx.json"; shift
  mkdir -p "$(dirname "$path")"
  jq -n '{bomFormat: "CycloneDX", specVersion: "1.5", version: 1,
          components: [$ARGS.positional[] | {type: "library", "bom-ref": ., purl: .}]}' \
    --args "$@" > "$path"
}

# [NAME=value ...]: the script with only these variables beside PATH and HOME,
# so the runner's own environment cannot decide a case. Exit code in rc, stdout
# in out, stderr in err.
chk() {
  (cd "$SB" && env -i PATH="$SB/bin:$PATH" HOME="${HOME:-/tmp}" STUB_LOG="$SB/calls" "$@" \
     "$CHECK" "$SB" "$DIR" "$SB/control-pairs.cdx.json") > "$SB/stdout" 2> "$SB/stderr"; rc=$?
  out=$(cat "$SB/stdout"); err=$(cat "$SB/stderr")
}

line()     { grep -qxF -- "$1" "$SB/stdout"; }  # a whole line of stdout
says()     { grep -qF -- "$1" "$SB/stdout"; }
asked()    { awk '$1 == "sbom" { print $NF }' "$SB/calls"; }  # in call order
only_pairs_asked() { [ "$(asked)" = "$SB/control-pairs.cdx.json" ]; }
no_answer_beside_a_document() { [ -z "$(find "$DIR" -mindepth 2 -name '*.answer.json*')" ]; }
# The bom-refs an answer file reports, as one line.
reports() { jq -r '[.Results[]?.Vulnerabilities[]?.PkgIdentifier.BOMRef] | join(" ")' "$DIR/$1"; }

GO_OLD='pkg:golang/stdlib@v1.27.4'
GO_OTHER='pkg:golang/stdlib@v1.26.11'
SUMMARY='control check: 13 known answers as recorded (trivy 0.77.0, database 2026-12-26T07:15:28Z)'

# 1: two documents, every one answered. The pairs are asked first; each answer
#    is the scanner's own, beside its document.
fresh
document 548/aaaa "$GO_OLD" pkg:golang/stdlib@1.27.5
document 552/bbbb "$GO_OTHER" pkg:golang/stdlib@1.27.5
chk STUB_REPORTED="$GO_OLD $GO_OTHER" STUB_ID=CVE-2026-97048
want "every document answered: exit 0" "exit 0" [ "$rc" -eq 0 ]
want "the summary names the pairs, the scanner, the database and the count" \
  "the line '$SUMMARY; 2 documents asked'" line "$SUMMARY; 2 documents asked"
scanner_kept() {
  [ "$(jq -cS . "$DIR/scanner.json")" = '{"Version":"0.77.0","VulnerabilityDB":{"UpdatedAt":"2026-12-26T07:15:28Z"}}' ]
}
want "scanner.json holds the scanner's version answer" "the version and database date in $DIR/scanner.json" scanner_kept
want "the pairs' answer is kept" "pairs.answer.json, an answer to a CycloneDX document with findings" \
  jq -e '.ArtifactType == "cyclonedx" and ([.Results[].Vulnerabilities[]] | length > 0)' "$DIR/pairs.answer.json"
answer_548() { [ "$(reports 548/aaaa.answer.json)" = "$GO_OLD" ]; }
answer_552() { [ "$(reports 552/bbbb.answer.json)" = "$GO_OTHER" ]; }
want "548's answer is beside its document" "548/aaaa.answer.json reporting $GO_OLD alone" answer_548
want "552's answer is beside its document" "552/bbbb.answer.json reporting $GO_OTHER alone" answer_552
no_part() { [ "$rc" -eq 0 ] && [ -z "$(find "$DIR" -name '*.part')" ]; }
want "no .part file is left" "exit 0 and no *.part under $DIR" no_part
in_order() {
  [ "$(asked)" = "$(printf '%s\n' "$SB/control-pairs.cdx.json" "$DIR/548/aaaa.cdx.json" "$DIR/552/bbbb.cdx.json")" ]
}
want "the pairs are asked before any document, then the documents in sorted order" \
  "three sbom calls: the pairs, 548/aaaa, 552/bbbb" in_order
# Every question is asked of the run's own database with nothing that could hide
# a finding: no update, no configuration, no ignore policy or file, no VEX,
# every severity and status.
every_call_has() {
  [ "$(grep -c '^sbom ' "$SB/calls")" -eq 3 ] && [ "$(grep '^sbom ' "$SB/calls" | grep -cF -- " $1 ")" -eq 3 ]
}
for flag in --skip-db-update --offline-scan "--config ''" "--ignore-policy ''" "--ignorefile ''" "--format json"; do
  want "every sbom call has $flag" "' $flag ' in each of the three sbom calls" every_call_has "$flag"
done
no_call_has() { grep -q '^sbom ' "$SB/calls" && ! grep -qE -- "(^| )$1([ =]|\$)" "$SB/calls"; }
for flag in --vex --severity --ignore-status; do
  want "no call has $flag" "sbom calls, none with $flag" no_call_has "$flag"
done

# 2: a pair answered otherwise. A scanner silent on a version it must report
#    would pass every document off as fixed, so no document is asked.
fresh
document 548/aaaa "$GO_OLD"
chk STUB_WRONG=pkg:npm/lodash@4.17.20
want "a reported pair left out: exit 1" "exit 1" [ "$rc" -eq 1 ]
WRONG='::error::control check: the scanner does not answer the known pairs as recorded, so nothing it says today is read:'
want "naming the pair and what was expected" "a line with '$WRONG pkg:npm/lodash@4.17.20 expected reported for CVE-2021-23337'" \
  says "$WRONG pkg:npm/lodash@4.17.20 expected reported for CVE-2021-23337"
want "no document is asked" "one sbom call, the pairs" only_pairs_asked
stopped_unanswered() { [ "$rc" -eq 1 ] && no_answer_beside_a_document; }
want "no answer is written beside a document" "exit 1 and no .answer.json under $DIR/<issue>/" stopped_unanswered

# 2b: the other direction: a fixed version the scanner reports all the same.
fresh
document 548/aaaa "$GO_OLD"
chk STUB_REPORTED=pkg:npm/lodash@4.17.21 STUB_ID=CVE-2021-23337
want "a silent pair reported: exit 1" "exit 1" [ "$rc" -eq 1 ]
want "naming the pair and that silence was expected" "a line with '$WRONG pkg:npm/lodash@4.17.21 expected silent for CVE-2021-23337'" \
  says "$WRONG pkg:npm/lodash@4.17.21 expected silent for CVE-2021-23337"
want "no document is asked there either" "one sbom call, the pairs" only_pairs_asked

# 3: one of three documents fails. The other two are still answered, and the
#    failed one leaves nothing a later step could read as an answer. The failed
#    one is the middle one in order, so stopping at it shows.
fresh
document 7/aaaa "$GO_OLD"
document 9/bad "$GO_OLD"
document 9/cccc "$GO_OLD"
chk STUB_FAIL=/9/bad.cdx.json STUB_REPORTED="$GO_OLD" STUB_ID=CVE-2026-97048
want "one document without an answer: exit 1" "exit 1" [ "$rc" -eq 1 ]
NONE='::error::control check: no answer for 9/bad: stub trivy: FATAL this document cannot be scanned'
want "naming the document and the scanner's line" "a line with '$NONE'" says "$NONE"
others_answered() { [ "$(reports 7/aaaa.answer.json)" = "$GO_OLD" ] && [ "$(reports 9/cccc.answer.json)" = "$GO_OLD" ]; }
want "the other two are answered" "7/aaaa.answer.json and 9/cccc.answer.json reporting $GO_OLD" others_answered
nothing_for_bad() {
  [ "$rc" -eq 1 ] && asked | grep -qxF "$DIR/9/bad.cdx.json" \
    && [ "$(cd "$DIR/9" && echo bad*)" = bad.cdx.json ]
}
want "no file is left for the failed one" "9/bad asked, and only 9/bad.cdx.json of its files" nothing_for_bad

# 4: a pairs file that records no expectation proves nothing about the scanner.
fresh
document 548/aaaa "$GO_OLD"
jq 'del(.components[].properties[]? | select(.name == "dhc:control:expect"))' "$PAIRS" > "$SB/control-pairs.cdx.json"
chk
want "no pair to ask: exit 1" "exit 1" [ "$rc" -eq 1 ]
no_pair_line() { grep -q '^::error::control check:.*no pair in' "$SB/stdout"; }
want "saying so" "an '::error::control check:' line with 'no pair in'" no_pair_line
unasked() { [ "$rc" -eq 1 ] && ! asked | grep -qF "$DIR/" && no_answer_beside_a_document; }
want "no document is asked without a pair" "exit 1, no sbom call for a document, no answer beside one" unasked

# 5: a Trivy setting in the environment (Req 6.70, scripts/trivy-env-check.sh):
#    refused before the scanner is started at all.
fresh
document 548/aaaa "$GO_OLD"
chk TRIVY_SEVERITY=HIGH
refused_before_the_scanner() { [ "$rc" -eq 1 ] && [ ! -s "$SB/calls" ]; }
want "TRIVY_SEVERITY set: exit 1 before the scanner is called" "exit 1 and no call of the stub" refused_before_the_scanner
REASON='the environment sets TRIVY_SEVERITY, Trivy settings other than TRIVY_DB_REPOSITORY, which can hide findings'
env_line() { grep '^::error::control check:' "$SB/stdout" | grep -qF -- "$REASON"; }
want "with the environment check's reason" "an '::error::control check:' line with '$REASON'" env_line

# 6: no document: the pairs are still asked, so every run shows that the
#    scanner answers, whether or not an issue closes.
fresh
chk
want "no document at all: exit 0" "exit 0" [ "$rc" -eq 0 ]
want "after the pairs" "one sbom call, the pairs" only_pairs_asked
want "saying that none was asked" "the line '$SUMMARY; 0 documents asked'" line "$SUMMARY; 0 documents asked"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all control-check tests passed"
