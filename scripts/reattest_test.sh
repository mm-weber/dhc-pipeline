#!/usr/bin/env bash
# Tests for scripts/reattest.sh: the rescan's re-attestation, replacing
# (task 10.3; Req 6.42, 6.43, 6.55, 6.58; ADR 0004).
#
# cosign, trivy, crane, vexctl and curl are stubbed; the compiler is real. What
# the suite pins is the contract: every report attested with --replace before
# compiling, its predicate naming the vulnerability database it was matched
# against; the previous document read only through verify-attestation against
# the policy's role identities; nothing written when the statement set is
# unchanged and every count is one; --replace on the digest AND every platform
# manifest when it differs or a count is wrong; several previous documents
# merged with vexctl; a digest with a missing report skipped whole; --dry-run
# writes nothing; a failed write fails the run; and the record that makes the
# first real run a measurement.
# shellcheck disable=SC2015  # `test && pass || fail`: pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REATTEST="$HERE/reattest.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
INDEX="sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
M1="sha256:a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1a1"
# A second grafana digest and its platform manifest, after INDEX in the order
# reattest.sh walks the enumeration (sorted by repository@digest).
NEXT="sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"
NEXT_M="sha256:e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1e1"
BUILD_ID="https://github.com/acme/dhc/.github/workflows/build.yml@refs/heads/main"
RESCAN_ID="https://github.com/acme/dhc/.github/workflows/rescan.yml@refs/heads/main"
# The two facts that name the vulnerability database (Req 6.55): the repository
# the rescan declares, which trivy records nowhere itself, and the UpdatedAt
# that only `trivy version --format json` reports.
DB_REPO="ghcr.io/aquasecurity/trivy-db:2"
DB_UPDATED="2026-10-15T07:10:08.755380281Z"

att() { # <digest> <openvex layers> [<logIndex>...] -> the stub's .att manifest
  local d="$1" n="$2"; shift 2
  local idxs
  idxs=$(printf '%s\n' "$@" | jq -R 'select(. != "") | tonumber' | jq -s -c .)
  jq -n --argjson n "$n" --argjson idxs "$idxs" '
    {schemaVersion: 2,
     layers: ([{annotations: {predicateType: "https://spdx.dev/Document"}}]
              + [range($n) as $i
                 | {annotations: ({predicateType: "https://openvex.dev/ns"}
                                  + (if $idxs[$i] then {"dev.sigstore.cosign/bundle": ({Payload: {logIndex: $idxs[$i]}} | tojson)} else {} end))}])}'     > "$SB/att-${d#sha256:}.json"
}
envelope() { # <identity: build|rescan> <document.json> -> one DSSE-shaped line the cosign stub returns
  local who="$1" doc="$2"
  jq -c --slurpfile d "$doc" '{predicateType:"https://openvex.dev/ns", predicate:$d[0]}' -n \
    | { read -r stmt; printf '{"payloadType":"application/vnd.in-toto+json","payload":"%s","signatures":[]}\n' "$(printf '%s' "$stmt" | base64 -w0)"; } \
    >> "$SB/verify-${who}.jsonl"
}
vuln_envelope() { # <digest> <manifest> <scan time> <database version> -> today's report of the digest as the manifest's attested one, one DSSE line for the cosign stub
  local d="$1" m="$2" at="$3" db="$4" pred="$SB/attested-vuln.json"
  STUB_ARGV=/dev/null "$SB/bin/trivy" convert --output "$pred" "$SB/out/trivy/grafana__${d:7:12}__linux-amd64.json"
  jq -c --arg at "$at" --arg uri "$DB_REPO" --arg db "$db" '
    .scanner.db = {uri: $uri, version: $db} | .metadata = {scanStartedOn: $at, scanFinishedOn: $at}
    | {payloadType: "application/vnd.in-toto+json", signatures: [],
       payload: ({predicateType: "https://cosign.sigstore.dev/attestation/vuln/v1", predicate: .} | tojson | @base64)}' "$pred" \
    >> "$SB/verify-vuln-${m#sha256:}.jsonl"
}
report() { # [<digest>, INDEX by default] writes today's report for its one manifest: one uncovered finding
  local d="${1:-$INDEX}"
  mkdir -p "$SB/out/trivy"
  cat > "$SB/out/trivy/grafana__${d:7:12}__linux-amd64.json" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-09-03T06:00:00Z","ArtifactName":"ghcr.io/acme/dhc/grafana",
 "Results":[{"Target":"usr/share/grafana/bin/grafana","Class":"lang-pkgs","Type":"gobinary","Vulnerabilities":[
   {"VulnerabilityID":"CVE-2026-43871","PkgName":"github.com/apache/thrift","Severity":"HIGH",
    "PkgIdentifier":{"PURL":"pkg:golang/github.com/apache/thrift@v0.23.1"}}]}]}
JSON
}
fresh() {
  SB=$(mktemp -d) || { echo "FAIL no sandbox"; exit 1; }
  mkdir -p "$SB/bin" "$SB/root/image/grafana" "$SB/root/triage/vex" "$SB/out"
  cat > "$SB/root/catalogue-policy.yaml" <<EOF2
verification:
  registry: ghcr.io/acme/dhc
  issuer: https://token.actions.githubusercontent.com
  rekor: https://rekor.sigstore.dev
  roles:
    releaser:
      identity: $BUILD_ID
      attests: [spdxjson, cyclonedx, vuln, openvex]
    re-attester:
      identity: $RESCAN_ID
      attests: [openvex, vuln]
triage:
  aperture: [CRITICAL, HIGH]
  ceilings: {CRITICAL: 30d, HIGH: 90d}
  kev_ceiling: 14d
  expiry_warning: 14d
  report_max_age: 7d
  kev_feed: https://example.invalid/kev.json
feeds:
  trivy-db: $DB_REPO
EOF2
  printf 'name: Grafana 13.1.x\nimage: ghcr.io/acme/dhc/grafana\ntags:\n  - 13-alpine3.23\n  - 13.1.5-alpine3.23\n' > "$SB/root/image/grafana/image.yaml"
  printf 'ghcr.io/acme/dhc/grafana\t13.1.5-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$INDEX" "$M1" > "$SB/enum.tsv"
  cat > "$SB/bin/cosign" <<'STUB'
#!/usr/bin/env bash
printf 'cosign %s\n' "$*" >> "${STUB_ARGV}"
case "$1" in
  verify-attestation)
    # A read of a manifest's attested scan report (--type vuln) is answered
    # from a file of its own, $STUB_DIR/verify-vuln-<manifest hex>.jsonl, and
    # never counts against STUB_VERIFY_FAIL_FIRST. Inert unless a case writes it.
    if [[ " $* " == *" --type vuln "* ]]; then
      last="${*: -1}"; f="${STUB_DIR}/verify-vuln-${last##*@sha256:}.jsonl"
      [ -f "$f" ] && cat "$f" && exit 0
      echo "no matching attestations" >&2; exit 1
    fi
    for a in "$@"; do case "$a" in *build.yml*) f="${STUB_DIR}/verify-build.jsonl";; *rescan.yml*) f="${STUB_DIR}/verify-rescan.jsonl";; esac; done
    # A read that fails the way a registry or Sigstore blip does for the first
    # STUB_VERIFY_FAIL_FIRST calls per identity, then answers. Inert unless set.
    if [ -n "${STUB_VERIFY_FAIL_FIRST:-}" ]; then
      c="${f:-${STUB_DIR}/verify-none.jsonl}.calls"; n=$(( $(cat "$c" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$c"
      [ "$n" -le "$STUB_VERIFY_FAIL_FIRST" ] && { echo "Error: GET https://ghcr.io/v2/: unexpected status code 503 Service Unavailable" >&2; exit 1; }
    fi
    [ -f "${f:-}" ] && cat "$f" && exit 0
    echo "no matching attestations" >&2; exit 1 ;;
  attest)
    [ -n "${STUB_FAIL_ATTEST:-}" ] && { echo "stub: refused" >&2; exit 1; }
    # An attest refused on every attempt for one type and one target, every
    # other attest answered as below: the file $STUB_DIR/attest-refuse holds
    # "<vuln|openvex> <target>". Inert unless a case writes it.
    if [ -f "${STUB_DIR}/attest-refuse" ]; then
      t=""; p=""; for a in "$@"; do [ "$p" = --type ] && t="$a"; p="$a"; done
      last="${*: -1}"
      [ "$t $last" = "$(cat "${STUB_DIR}/attest-refuse")" ] && { echo "stub: $t attest refused for $last" >&2; exit 1; }
    fi
    # A budget of attempts that fail the way Rekor did on 2026-09-04, then succeed.
    if [ -s "${STUB_DIR}/attest-fail-budget" ] && [ "$(cat "${STUB_DIR}/attest-fail-budget")" -gt 0 ]; then
      echo $(( $(cat "${STUB_DIR}/attest-fail-budget") - 1 )) > "${STUB_DIR}/attest-fail-budget"
      echo "Signature already exists. Fetching and verifying inclusion proof." >&2
      echo "Error: signing ${@: -1}: [GET /api/v1/log/entries/{entryUUID}][404] getLogEntryByUuidNotFound" >&2
      exit 1
    fi
    exit 0 ;;
esac
exit 2
STUB
  cat > "$SB/bin/trivy" <<'STUB'
#!/usr/bin/env bash
printf 'trivy %s\n' "$*" >> "${STUB_ARGV}"
# The one query that is not a conversion: the vulnerability database's
# UpdatedAt (Req 6.55). Matched on that exact argument shape, so every other
# invocation stays the conversion below, which writes its input to --output in
# the shape of a cosign-vuln predicate: the report under scanner.result, and
# scanner.db empty, as trivy leaves it.
if [ "$*" = "version --format json" ]; then
  printf '{"Version":"0.75.0","VulnerabilityDB":{"Version":2,"UpdatedAt":"%s"}}\n' "$STUB_DB_UPDATED"
  exit 0
fi
# Each argument on its own line as well, for the last conversion: "$*" above
# loses an empty argument.
printf '%s\n' "$@" > "${STUB_DIR}/trivy-convert-args"
out=""; while [ $# -gt 0 ]; do case "$1" in --output) out="$2"; shift;; esac; last="$1"; shift; done
jq '{invocation: {parameters: null, uri: "", event_id: "", "builder.id": ""},
     scanner: {uri: "pkg:github/aquasecurity/trivy@0.75.0", version: "0.75.0", db: {uri: "", version: ""}, result: .},
     metadata: {scanStartedOn: .CreatedAt, scanFinishedOn: .CreatedAt}}' "$last" > "$out"
STUB
  cat > "$SB/bin/crane" <<'STUB'
#!/usr/bin/env bash
printf 'crane %s\n' "$*" >> "${STUB_ARGV}"
ref="$2"; hex="${ref##*sha256-}"; hex="${hex%.att}"
# A read of the .att tag that fails with the words in STUB_CRANE_FAIL on stderr,
# whatever the sandbox holds for the tag. Inert unless set.
[ -n "${STUB_CRANE_FAIL:-}" ] && { echo "Error: fetching manifest ${ref}: ${STUB_CRANE_FAIL}" >&2; exit 1; }
# A read by digest ('crane manifest|blob <repo>@sha256:<hex>', which the .att
# reads above never are) is answered with the file
# $STUB_CRANE_RECORDS/<manifest|blob>/<hex>: the build record
# scripts/definition-of.sh reads. Inert unless STUB_CRANE_RECORDS is set.
if [ -n "${STUB_CRANE_RECORDS:-}" ] && [[ "$ref" == *@sha256:* ]]; then
  f="${STUB_CRANE_RECORDS}/$1/${ref##*@sha256:}"
  [ -f "$f" ] || { echo "Error: fetching $1 ${ref}: MANIFEST_UNKNOWN: manifest unknown" >&2; exit 1; }
  cat "$f"; exit 0
fi
# A read of one .att tag that fails with the words in $STUB_DIR/att-<hex>.fail
# on stderr, every other tag answered as below. Inert unless a case writes it.
f="${STUB_DIR}/att-${hex}.fail"; [ -f "$f" ] && { echo "Error: fetching manifest ${ref}: $(cat "$f")" >&2; exit 1; }
f="${STUB_DIR}/att-${hex}.json"; [ -f "$f" ] || { echo MANIFEST_UNKNOWN >&2; exit 1; }
cat "$f"
STUB
  cat > "$SB/bin/vexctl" <<'STUB'
#!/usr/bin/env bash
printf 'vexctl %s\n' "$*" >> "${STUB_ARGV}"
# A merge refused for one digest's documents, every other merge answered as
# below: the file $STUB_DIR/merge-refuse names that digest's work directory
# (<short name>__<12 hex>). Inert unless a case writes it.
[ -f "${STUB_DIR}/merge-refuse" ] && [[ "$*" == *"/$(cat "${STUB_DIR}/merge-refuse")/"* ]] && { echo "stub: merge refused" >&2; exit 1; }
shift; jq -s '{"@context":"https://openvex.dev/ns/v0.2.0","@id":"merged","author":"stub","version":1,"timestamp":"2026-01-01T00:00:00Z",statements:(map(.statements[]))}' "$@"
STUB
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "${STUB_ARGV}"
exit 0
STUB
  # Stands in for scripts/definition-of.sh <repository> <index-digest> [root]
  # (finding F25). reattest.sh calls the helper by path, so a stub on PATH is
  # never found: REATTEST_DEFINITION_OF names the helper to run, and every case
  # gets this one. It answers the repository's short name, which is the
  # definition wherever one definition publishes to one repository. A case
  # about a shared repository writes the answer for a digest to
  # $SB/definition-<64 hex>, or the reason of a refusal to
  # $SB/definition-fail-<64 hex> (exit 1, one ::error line on stderr, nothing
  # on stdout, as the helper refuses). Inert unless a case writes such a file.
  cat > "$SB/bin/definition-of" <<'STUB'
#!/usr/bin/env bash
printf 'definition-of %s\n' "$*" >> "${STUB_ARGV}"
hex="${2#sha256:}"
if [ -f "${STUB_DIR}/definition-fail-${hex}" ]; then
  echo "::error::definition-of: $1@$2: $(cat "${STUB_DIR}/definition-fail-${hex}")" >&2; exit 1
fi
if [ -f "${STUB_DIR}/definition-${hex}" ]; then cat "${STUB_DIR}/definition-${hex}"; exit 0; fi
printf '%s\n' "${1##*/}"
STUB
  chmod +x "$SB"/bin/*
  export STUB_ARGV="$SB/argv" STUB_DIR="$SB" STUB_DB_UPDATED="$DB_UPDATED"; : > "$STUB_ARGV"
  # What the rescan workflow declares for trivy, and the only source for the
  # database's origin (Req 6.55).
  export TRIVY_DB_REPOSITORY="$DB_REPO"
  export REATTEST_DEFINITION_OF="$SB/bin/definition-of"
  report
  # The default digest carries one OpenVEX attestation, on the digest and on its
  # manifest. A case that leaves it so adds an envelope that verifies; a case
  # about a digest never attested before says so with new_digest.
  att "$INDEX" 1 4242; att "$M1" 1 4243
}
# A digest that carries no OpenVEX attestation yet: the first run after a
# release. Nothing to read, so one read and no retry; the document is attested.
new_digest() { att "$INDEX" 0; att "$M1" 0; }
# The healthy digest after INDEX: NEXT has its own report today and carries no
# OpenVEX attestation yet, so a run that reaches it re-attests it as new.
next_digest() {
  printf 'ghcr.io/acme/dhc/grafana\t13-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$NEXT" "$NEXT_M" >> "$SB/enum.tsv"
  report "$NEXT"; att "$NEXT" 0; att "$NEXT_M" 0
}
run() { PATH="$SB/bin:$PATH" "$REATTEST" "$SB/root" "$SB/enum.tsv" "$SB/out" "$@" 2>&1; }
rec() { jq -r "$1" "$SB/out/reattest.jsonl"; }
calls() { grep -c "$1" "$STUB_ARGV" || true; }
compiled_doc() { local f; for f in "$SB"/out/reattest/grafana__*/out/*.openvex.json; do echo "$f"; return; done; }

# 1: no previously attested document: the report is attested with --replace
#    first, and the document is then attested to the digest AND the manifest
fresh; new_digest
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "a clean first run exits 0" || fail "rc=$rc" "$out"
[ "$(calls 'cosign attest --yes --type vuln --replace')" -eq 1 ] && pass "today's report is attested with --replace (Req 6.42)" || fail "vuln attest calls" "$(cat "$STUB_ARGV")"
grep -q "type vuln --replace --predicate .* ghcr.io/acme/dhc/grafana@${M1}" "$STUB_ARGV" && pass "to the platform manifest" || fail "vuln target" "$(cat "$STUB_ARGV")"
grep -q "cosign verify-attestation --type openvex --certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-identity ${BUILD_ID}" "$STUB_ARGV" && pass "the previous document is read through verification, releaser identity" || fail "verify releaser" "$(cat "$STUB_ARGV")"
grep -q "certificate-identity ${RESCAN_ID}" "$STUB_ARGV" && pass "and re-attester identity (Req 6.58)" || fail "verify re-attester" "$(cat "$STUB_ARGV")"
[ "$(calls "type openvex --replace --predicate .* ghcr.io/acme/dhc/grafana@${INDEX}")" -eq 1 ] && pass "the document is attested to the digest with --replace" || fail "index attest" "$(cat "$STUB_ARGV")"
[ "$(calls "type openvex --replace --predicate .* ghcr.io/acme/dhc/grafana@${M1}")" -eq 1 ] && pass "and to the platform manifest (Req 6.43)" || fail "manifest attest" "$(cat "$STUB_ARGV")"
[ "$(rec '.reattested')" = "true" ] && [ "$(rec '.previous_documents')" = "0" ] && pass "the record says why: no previous document" || fail "record" "$(cat "$SB/out/reattest.jsonl")"
[ "$(rec '.compiled.under_investigation')" = "1" ] && pass "and what was compiled (one uncovered finding)" || fail "compiled counts" "$(cat "$SB/out/reattest.jsonl")"
# the read is one attempt (pin): the registry shows no attestation, so nothing
# is read again; one verify call per role identity, two in this policy
[ "$(calls 'cosign verify-attestation --type openvex')" -eq 2 ] && pass "a digest the registry shows no attestation on is read once, one verify call per identity" || fail "a digest the registry shows no attestation on is read once: $(calls 'cosign verify-attestation --type openvex') verify call(s), want 2" "$(grep verify-attestation "$STUB_ARGV")"
FIRST=$(mktemp); cp "$(compiled_doc)" "$FIRST"   # survives the next fresh sandbox

# 2: unchanged: the previously attested document has the same statement set
#    and every count is one, so the report is re-attested and nothing else is
fresh; envelope build "$FIRST"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "unchanged run exits 0" || fail "rc=$rc" "$out"
[ "$(calls 'type vuln --replace')" -eq 1 ] && pass "the report is still attested daily" || fail "vuln attest" "$(cat "$STUB_ARGV")"
[ "$(calls 'type openvex --replace')" -eq 0 ] && pass "no OpenVEX write when the statement set is unchanged" || fail "unexpected openvex attest" "$(cat "$STUB_ARGV")"
[ "$(rec '.differs')" = "false" ] && [ "$(rec '.reattested')" = "false" ] && [ "$(rec '.previous_documents')" = "1" ] && pass "recorded as unchanged with one previous document" || fail "record" "$(cat "$SB/out/reattest.jsonl")"
[ "$(calls 'curl')" -eq 0 ] && pass "no Rekor lookup when nothing was replaced" || fail "curl called" "$(cat "$STUB_ARGV")"
# the read is one attempt (pin): a document verified, so nothing is read again
[ "$(calls 'cosign verify-attestation --type openvex')" -eq 2 ] && pass "a document that verified is read once, one verify call per identity" || fail "a document that verified is read once: $(calls 'cosign verify-attestation --type openvex') verify call(s), want 2" "$(grep verify-attestation "$STUB_ARGV")"

# 3: differs: the attested document carries a statement today's compile does
#    not (a decision retired), so the digest and manifest are replaced
fresh; jq '.statements += [{"vulnerability":{"name":"CVE-2026-00009"},"products":[{"@id":"pkg:oci/grafana@'"$INDEX"'"}],"status":"under_investigation","timestamp":"2026-08-01T00:00:00Z"}]' "$FIRST" > "$SB/prev.json"; envelope build "$SB/prev.json"
out=$(run); rc=$?
[ "$(rec '.differs')" = "true" ] && [ "$(rec '.reattested')" = "true" ] && pass "a different statement set is re-attested" || fail "record" "$(cat "$SB/out/reattest.jsonl")"
[ "$(calls 'type openvex --replace')" -eq 2 ] && pass "on the digest and the one manifest" || fail "openvex attest count" "$(cat "$STUB_ARGV")"
grep -q 'rekor.sigstore.dev/api/v1/log/entries?logIndex=4242' "$STUB_ARGV" && pass "the replaced entry's Rekor index is looked up (the measurement)" || fail "rekor lookup" "$(cat "$STUB_ARGV")"
[ "$(rec '.rekor_retained[0].retained')" = "true" ] && pass "and its retention recorded" || fail "retention" "$(cat "$SB/out/reattest.jsonl")"

# 4: a document-level difference alone (id, timestamp, version) is not a
#    difference: those are compile artefacts, not content
fresh; jq '.["@id"] = "https://openvex.dev/docs/other" | .timestamp = "2026-01-01T00:00:00Z" | .version = 7' "$FIRST" > "$SB/prev.json"; envelope rescan "$SB/prev.json"
out=$(run); rc=$?
[ "$(rec '.differs')" = "false" ] && [ "$(calls 'type openvex --replace')" -eq 0 ] && pass "document id, timestamp and version are ignored by the differs test" || fail "canonicalisation" "$(cat "$SB/out/reattest.jsonl")"

# 5: wrong count: two OpenVEX attestations on the digest, both verifying; the
#    carry-forward input is their vexctl merge, and the count is repaired even
#    though the merged set equals today's
fresh; att "$INDEX" 2 5001 5002; envelope build "$FIRST"; envelope rescan "$FIRST"
out=$(run); rc=$?
[ "$(calls 'vexctl merge')" -eq 1 ] && pass "several previous documents are merged with vexctl" || fail "vexctl" "$(cat "$STUB_ARGV")"
[ "$(rec '.previous_documents')" = "2" ] && [ "$(rec '.wrong_count')" = "true" ] && [ "$(rec '.reattested')" = "true" ] && pass "and the count is repaired by a replace (Req 6.43, 6.44)" || fail "record" "$(cat "$SB/out/reattest.jsonl")"
[ "$(rec '.openvex_before.index.openvex')" = "2" ] && pass "the record keeps the before-state (two layers)" || fail "before" "$(cat "$SB/out/reattest.jsonl")"
[ "$(calls 'logIndex=5001')" -eq 1 ] && [ "$(calls 'logIndex=5002')" -eq 1 ] && pass "both replaced entries are looked up in Rekor" || fail "rekor" "$(cat "$STUB_ARGV")"

# 6: a manifest without today's report: the digest is skipped whole, named,
#    and nothing is written for it
fresh; rm "$SB"/out/trivy/*.json
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "a skipped digest is not a failed run" || fail "rc=$rc" "$out"
grep -q 'skipped' <<<"$out" && grep -q "$INDEX" <<<"$out" && pass "the skip names the digest" || fail "naming" "$out"
[ "$(calls 'cosign attest')" -eq 0 ] && pass "and nothing was attested for it" || fail "attested" "$(cat "$STUB_ARGV")"
[ "$(rec '.skipped')" != "null" ] && pass "and the record says so" || fail "record" "$(cat "$SB/out/reattest.jsonl")"

# 7: --dry-run decides everything and writes nothing
fresh; new_digest
out=$(run --dry-run); rc=$?
[ "$(calls 'cosign attest')" -eq 0 ] && pass "--dry-run makes no cosign attest call" || fail "attest in dry-run" "$(cat "$STUB_ARGV")"
grep -q 'would run: cosign attest --yes --type openvex --replace' <<<"$out" && pass "and says what it would have run" || fail "dry-run output" "$out"
[ "$(rec '.dry_run')" = "true" ] && pass "and records the dry run" || fail "record" "$(cat "$SB/out/reattest.jsonl")"

# 8: a refused write fails the run, by name, after a bounded number of attempts
fresh
out=$(REATTEST_RETRY_DELAY=0 STUB_FAIL_ATTEST=1 run); rc=$?
[ "$rc" -eq 1 ] && pass "a refused attestation fails the run" || fail "rc=$rc" "$out"
grep -q "::error::reattest: cosign attest --type vuln --replace failed for ghcr.io/acme/dhc/grafana@${M1}" <<<"$out" && pass "naming the target" || fail "naming" "$out"
[ "$(calls 'type vuln --replace')" -eq 3 ] && pass "after three attempts, not one and not forever" || fail "attempts" "$(cat "$STUB_ARGV")"
grep -q "(attempt 2 of 3)" <<<"$out" && pass "each failed attempt named on the way" || fail "attempt warnings" "$out"
[ "$(rec '.failed')" = "scan report attestation" ] && [ "$(rec '.retries')" = "2" ] && pass "and the record counts the retries" || fail "record" "$(cat "$SB/out/reattest.jsonl")"

# 9: the open-issue map reaches the compiler, so the statement names its issue
fresh; new_digest; printf '{"CVE-2026-43871":"https://github.com/acme/dhc/issues/9"}\n' > "$SB/issues.json"
out=$(REATTEST_ISSUES="$SB/issues.json" run); rc=$?
grep -q 'issues/9' "$(compiled_doc)" && pass "the compiled statement carries the open issue link" || fail "issue link" "$(cat "$(compiled_doc)")"

# 10: a Sigstore blip is retried, not failed. Measured 2026-09-04 (run
#     33854524508): Rekor answered "already exists" to an upload cosign's client
#     had retried, then 404 for the entry by UUID from a lagging replica, and
#     one of ninety writes failed the day. A new attempt signs with fresh keys
#     and lands a new entry, so one failed attempt is named and tried again.
fresh; new_digest; echo 1 > "$SB/attest-fail-budget"
out=$(REATTEST_RETRY_DELAY=0 run); rc=$?
[ "$rc" -eq 0 ] && pass "one failed attempt does not fail the run" || fail "rc=$rc" "$out"
[ "$(calls 'type vuln --replace')" -eq 2 ] && pass "the write was attempted again" || fail "attempts" "$(cat "$STUB_ARGV")"
grep -q "::warning::reattest: cosign attest --type vuln --replace failed for ghcr.io/acme/dhc/grafana@${M1} (attempt 1 of 3)" <<<"$out" && pass "and the failed attempt is named" || fail "warning" "$out"
[ "$(rec '.retries')" = "1" ] && [ "$(rec '.reattested')" = "true" ] && pass "counted in the record, which is otherwise a normal one" || fail "record" "$(cat "$SB/out/reattest.jsonl")"
grep -q '0 failed, 1 retried' <<<"$out" && pass "and in the summary line" || fail "summary" "$out"

# 11: the re-attested report names the database it matched against (Req 6.55).
#     `trivy convert --format cosign-vuln` leaves scanner.db empty, so the
#     predicate attested today names the scanner but not the vulnerability
#     database, and a consumer cannot tell a finding from a week-old database
#     apart from one from today's. The predicate read here is the very file the
#     cosign stub was handed.
fresh; new_digest
out=$(run); rc=$?
pred=$(sed -n 's/^cosign attest --yes --type vuln --replace --predicate \([^ ]*\) .*/\1/p' "$STUB_ARGV" | head -n1)
db=$([ -n "$pred" ] && [ -f "$pred" ] && jq -c '.scanner.db // "the predicate carries no scanner.db"' "$pred" \
      || echo '"no predicate was handed to cosign attest --type vuln"')
[ "$(jq -r '.uri? // ""' <<<"$db")" = "$DB_REPO" ] && [ "$(jq -r '.version? // ""' <<<"$db")" = "$DB_UPDATED" ] \
  && pass "the re-attested predicate names the vulnerability database" \
  || fail "the re-attested predicate names the vulnerability database" "predicate: ${pred:-none}" "scanner.db: $db" "$out"

# 12: the read of the previous document is retried (finding F3). A registry or
#     Sigstore blip on the one read gave an empty previous document: the compile
#     then stamped today as first seen for every statement and the document was
#     replaced, a loss that cannot be undone. Here the read fails once for
#     every identity and answers on the second attempt; the document is carried.
#     REATTEST_READ_RETRY_DELAY is the pause between attempts, 0 here.
fresh; envelope build "$FIRST"
out=$(REATTEST_READ_RETRY_DELAY=0 STUB_VERIFY_FAIL_FIRST=1 run); rc=$?
[ "$rc" -eq 0 ] && [ "$(rec '.previous_documents')" = "1" ] && [ "$(rec '.differs')" = "false" ] && [ "$(calls 'type openvex --replace')" -eq 0 ] \
  && pass "a failed read of the previous document is tried again, and the document is carried" \
  || fail "a failed read of the previous document is tried again, and the document is carried" "rc=$rc" "record: $(cat "$SB/out/reattest.jsonl")" "$(grep -E 'verify-attestation|type openvex --replace' "$STUB_ARGV")" "$out"

# 13: an attestation the registry shows and nothing can read is a failure, not
#     a first run (finding F3, fail closed). The digest carries one OpenVEX
#     attestation and its document is there, but the read fails on every one of
#     the three attempts. Carrying on would stamp today as first seen for every
#     statement and replace the document, so the digest fails instead: named,
#     nothing replaced, recorded as failed, and the run exits 1.
fresh; envelope build "$FIRST"
out=$(REATTEST_READ_RETRY_DELAY=0 STUB_VERIFY_FAIL_FIRST=99 run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error::reattest: ghcr.io/acme/dhc/grafana@${INDEX}: .*could not be read through verification" <<<"$out" \
  && [ "$(calls 'type openvex --replace')" -eq 0 ] && [ "$(rec 'select(.digest == "'"$INDEX"'") | .failed // empty')" != "" ] \
  && pass "an attestation the registry shows but no attempt can read fails the digest, and nothing is replaced" \
  || fail "an attestation the registry shows but no attempt can read fails the digest, and nothing is replaced" "rc=$rc" "openvex --replace calls: $(calls 'type openvex --replace')" "record: $(cat "$SB/out/reattest.jsonl")" "$out"
# the number of attempts (pins): exactly three, each one verify call per role
# identity (two in this policy), and the error says how many were made
[ "$(calls 'cosign verify-attestation --type openvex')" -eq 6 ] && pass "the unreadable document is read in exactly three attempts (six verify calls for two identities)" || fail "the unreadable document is read in exactly three attempts: $(calls 'cosign verify-attestation --type openvex') verify call(s), want 6" "$(grep verify-attestation "$STUB_ARGV")"
grep -q "::error::reattest: ghcr.io/acme/dhc/grafana@${INDEX}: .*could not be read through verification after 3 attempts" <<<"$out" && pass "and the error names the three attempts" || fail "the error does not say 'after 3 attempts'" "$out"

# 14: a failed read of the .att tag is not "no attestation" (cluster 3.3, fail
#     closed). The count of OpenVEX attestations comes from crane manifest on
#     the .att tag. Only the registry's MANIFEST_UNKNOWN says the tag is not
#     there; any other failure (here a 503, with the verification read failing
#     the same way) leaves the count unknown, and a digest whose previous
#     document may exist and was not read fails as in case 13: named, nothing
#     replaced, recorded as failed, exit 1. The contrast keeps holding: with
#     MANIFEST_UNKNOWN and nothing verifying, the digest is a new one and its
#     document is attested.
fresh
out=$(REATTEST_READ_RETRY_DELAY=0 STUB_VERIFY_FAIL_FIRST=99 STUB_CRANE_FAIL="unexpected status code 503 Service Unavailable" run); rc=$?
blip_ok=false
[ "$rc" -eq 1 ] && grep -q "::error::reattest: ghcr.io/acme/dhc/grafana@${INDEX}: .*could not be read through verification" <<<"$out" \
  && [ "$(calls 'type openvex --replace')" -eq 0 ] && [ "$(rec 'select(.digest == "'"$INDEX"'") | .failed // empty')" != "" ] && blip_ok=true
blip_detail="503 on the .att tag: rc=$rc, openvex --replace calls: $(calls 'type openvex --replace'), record: $(cat "$SB/out/reattest.jsonl")"; blip_out="$out"
blip_verify=$(calls 'cosign verify-attestation --type openvex'); blip_argv=$(grep verify-attestation "$STUB_ARGV")
fresh
out=$(REATTEST_READ_RETRY_DELAY=0 STUB_CRANE_FAIL="MANIFEST_UNKNOWN: manifest unknown" run); rc=$?
absent_ok=false
[ "$rc" -eq 0 ] && [ "$(calls "type openvex --replace --predicate .* ghcr.io/acme/dhc/grafana@${INDEX}")" -eq 1 ] \
  && [ "$(rec '.reattested')" = "true" ] && [ "$(rec '.previous_documents')" = "0" ] && absent_ok=true
[ "$blip_ok" = true ] && [ "$absent_ok" = true ] \
  && pass "a failed read of the .att tag other than MANIFEST_UNKNOWN fails the digest; MANIFEST_UNKNOWN is a new digest" \
  || fail "a failed read of the .att tag other than MANIFEST_UNKNOWN fails the digest; MANIFEST_UNKNOWN is a new digest" \
       "503 fails the digest: $blip_ok; MANIFEST_UNKNOWN proceeds as new: $absent_ok" "$blip_detail" \
       "MANIFEST_UNKNOWN on the .att tag: rc=$rc, openvex --replace calls: $(calls 'type openvex --replace'), record: $(cat "$SB/out/reattest.jsonl")" "$blip_out"
# an unknown count is read again like a shown attestation (pin): the 503 half
# made three attempts, one verify call per role identity each
[ "$blip_verify" -eq 6 ] && pass "an unknown count is read in three attempts, like a shown attestation (six verify calls)" || fail "an unknown count is read in three attempts: $blip_verify verify call(s), want 6" "$blip_argv"
# only the code MANIFEST_UNKNOWN says the tag is not there (pins). Another
# registry code that ends in UNKNOWN, and the words "manifest unknown" without
# the code, are failed reads: the digest fails like the 503. The code alone,
# without the words, is a new digest.
att_read_fails() { # <what the crane stub says on stderr> <test name>
  fresh
  out=$(REATTEST_READ_RETRY_DELAY=0 STUB_VERIFY_FAIL_FIRST=99 STUB_CRANE_FAIL="$1" run); rc=$?
  [ "$rc" -eq 1 ] && grep -q "::error::reattest: ghcr.io/acme/dhc/grafana@${INDEX}: .*could not be read through verification" <<<"$out" \
    && [ "$(calls 'type openvex --replace')" -eq 0 ] && [ "$(rec 'select(.digest == "'"$INDEX"'") | .failed // empty')" = "previous document unreadable" ] \
    && pass "$2" \
    || fail "$2" "rc=$rc, openvex --replace calls: $(calls 'type openvex --replace'), record: $(cat "$SB/out/reattest.jsonl")" "$out"
}
att_read_fails "NAME_UNKNOWN: repository name not known" "NAME_UNKNOWN on the .att tag is not MANIFEST_UNKNOWN: the digest fails, nothing is replaced"
att_read_fails "unexpected status code 404 Not Found: manifest unknown" "the words 'manifest unknown' without the code are not MANIFEST_UNKNOWN: the digest fails, nothing is replaced"
fresh
out=$(REATTEST_READ_RETRY_DELAY=0 STUB_CRANE_FAIL="MANIFEST_UNKNOWN" run); rc=$?
[ "$rc" -eq 0 ] && [ "$(rec '.reattested')" = "true" ] && [ "$(rec '.previous_documents')" = "0" ] \
  && pass "the code MANIFEST_UNKNOWN alone, without the words, is a new digest" \
  || fail "the code MANIFEST_UNKNOWN alone, without the words, is a new digest" "rc=$rc, record: $(cat "$SB/out/reattest.jsonl")" "$out"

# 15: the definition of a digest comes from scripts/definition-of.sh, not from
#     the repository name (finding F25). Two definitions can publish to one
#     repository: image/valkey-compat publishes to .../valkey. Two valkey
#     digests in one run. For the first the helper refuses (no build record):
#     nothing is attested for it, it is counted and recorded as failed, the run
#     exits 1, and the run goes on. For the second the helper answers
#     valkey-compat: the compile runs as valkey-compat, so the finding Trivy
#     suppressed by triage/accepted-risk/valkey-compat.yaml is published as
#     affected (compiled as valkey it is dropped, and the accepted risk
#     vanishes from the re-attested document). The report and the work
#     directory stay keyed by the repository's short name (valkey__<12 hex>),
#     which is what the rescan writes and its other steps read back.
V_FAIL="sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
V_FAIL_M="sha256:b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1b1"
V_COMPAT="sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
V_COMPAT_M="sha256:c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1c1"
fresh
mkdir -p "$SB/root/image/valkey" "$SB/root/image/valkey-compat" "$SB/root/triage/accepted-risk"
printf 'name: Valkey 9.1.x\nimage: ghcr.io/acme/dhc/valkey\ntags:\n  - 9-alpine3.23\n' > "$SB/root/image/valkey/image.yaml"
printf 'name: Valkey compat 9.1.x\nimage: ghcr.io/acme/dhc/valkey\nvariant: compat\ntags:\n  - 9-alpine3.23-compat\n' > "$SB/root/image/valkey-compat/image.yaml"
cat > "$SB/root/triage/accepted-risk/valkey-compat.yaml" <<'YAML'
vulnerabilities:
  - id: CVE-2026-55501
    purls: ["pkg:apk/alpine/busybox"]
    treatment: accept
    owner: acme
    statement: "accept: busybox is the one package the compat variant adds; waiting on the next alpine release"
    decided_at: 2026-09-01
    expired_at: 2026-10-01
YAML
{ printf 'ghcr.io/acme/dhc/valkey\t9-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$V_FAIL" "$V_FAIL_M"
  printf 'ghcr.io/acme/dhc/valkey\t9-alpine3.23-compat\t%s\tlinux/amd64\t%s\tsupported\n' "$V_COMPAT" "$V_COMPAT_M"; } > "$SB/enum.tsv"
rm "$SB"/out/trivy/*.json
# the digest without a definition: a report with one uncovered finding, so a
# run that carried on would have something to attest
cat > "$SB/out/trivy/valkey__${V_FAIL:7:12}__linux-amd64.json" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-09-03T06:00:00Z","ArtifactName":"ghcr.io/acme/dhc/valkey",
 "Results":[{"Target":"ghcr.io/acme/dhc/valkey (alpine 3.23.0)","Class":"os-pkgs","Type":"alpine","Vulnerabilities":[
   {"VulnerabilityID":"CVE-2026-55502","PkgName":"musl","Severity":"HIGH",
    "PkgIdentifier":{"PURL":"pkg:apk/alpine/musl@1.2.5-r21"}}]}]}
JSON
# the compat digest: the scan ran with valkey-compat's exception file and kept
# what it suppressed (--show-suppressed), under the repository-keyed file name
cat > "$SB/out/trivy/valkey__${V_COMPAT:7:12}__linux-amd64.json" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-09-03T06:00:00Z","ArtifactName":"ghcr.io/acme/dhc/valkey",
 "Results":[{"Target":"ghcr.io/acme/dhc/valkey (alpine 3.23.0)","Class":"os-pkgs","Type":"alpine",
   "ExperimentalModifiedFindings":[
     {"Type":"vulnerability","Status":"ignored","Source":"triage/accepted-risk/valkey-compat.yaml",
      "Statement":"accept: busybox is the one package the compat variant adds; waiting on the next alpine release",
      "Finding":{"VulnerabilityID":"CVE-2026-55501","PkgName":"busybox","Severity":"HIGH",
                 "PkgIdentifier":{"PURL":"pkg:apk/alpine/busybox@1.37.0-r30"}}}]}]}
JSON
echo "the index lists no attestation manifest" > "$SB/definition-fail-${V_FAIL#sha256:}"
echo "valkey-compat" > "$SB/definition-${V_COMPAT#sha256:}"
out=$(run); rc=$?
vdoc=""; for vdoc in "$SB/out/reattest/valkey__${V_COMPAT:7:12}"/out/*.openvex.json; do break; done
v_affected=$([ -f "$vdoc" ] && jq '[.statements[]? | select(.status == "affected" and .vulnerability.name == "CVE-2026-55501")] | length' "$vdoc" || echo "no document")
[ "$v_affected" = "1" ] && [ "$(rec 'select(.digest == "'"$V_COMPAT"'") | .skipped // empty')" = "" ] && [ ! -e "$SB/out/reattest/valkey-compat__${V_COMPAT:7:12}" ] \
  && grep -Fxq "definition-of ghcr.io/acme/dhc/valkey ${V_COMPAT} $SB/root" "$STUB_ARGV" \
  && pass "a digest is compiled as the definition the helper names (valkey-compat's accepted risk is published), under the repository-keyed report and work directory" \
  || fail "a digest is compiled as the definition the helper names (valkey-compat's accepted risk is published), under the repository-keyed report and work directory" \
       "affected statements for CVE-2026-55501 in the document under out/reattest/valkey__${V_COMPAT:7:12}: $v_affected, want 1" \
       "helper calls: $(grep '^definition-of ' "$STUB_ARGV" || echo none), want: definition-of ghcr.io/acme/dhc/valkey ${V_COMPAT} $SB/root" \
       "work directories: $(ls "$SB/out/reattest")" "record: $(cat "$SB/out/reattest.jsonl")" "$out"
[ "$rc" -eq 1 ] && [ "$(calls "cosign attest .*ghcr.io/acme/dhc/valkey@${V_FAIL}")" -eq 0 ] && [ "$(calls "cosign attest .*ghcr.io/acme/dhc/valkey@${V_FAIL_M}")" -eq 0 ] \
  && [ "$(rec 'select(.digest == "'"$V_FAIL"'") | .failed // empty')" = "definition unreadable" ] && grep -q ' 1 failed' <<<"$out" \
  && [ "$(calls "type openvex --replace --predicate .* ghcr.io/acme/dhc/valkey@${V_COMPAT}")" -eq 1 ] && [ "$(rec 'select(.digest == "'"$V_COMPAT"'") | .reattested')" = "true" ] \
  && pass "a digest whose definition the helper cannot read fails: nothing attested for it, recorded and counted, exit 1, and the next digest is still processed" \
  || fail "a digest whose definition the helper cannot read fails: nothing attested for it, recorded and counted, exit 1, and the next digest is still processed" \
       "rc=$rc, want 1" "cosign attest calls for the digest or its manifest: $(grep -E "^cosign attest .*@(${V_FAIL}|${V_FAIL_M})" "$STUB_ARGV" || echo none), want none" \
       "record: $(cat "$SB/out/reattest.jsonl")" "want failed:\"definition unreadable\" for ${V_FAIL}" "$out"

# 16: what production runs is the helper beside the script, and a replaced
#     helper is never silent (review M3, L6; mutants A6, A7). Two valkey
#     digests in one run: the real index of the 9-alpine3.23-compat tag with
#     its report, and a digest whose report is missing. The crane stub serves
#     the cut real build record of scripts/testdata/definition-of by digest
#     (STUB_CRANE_RECORDS), whatever the repository.
#     With REATTEST_DEFINITION_OF unset the script runs its sibling
#     scripts/definition-of.sh: crane is asked for the index, the attestation
#     manifest and the provenance statement of the digest, the stand-in is
#     never run, and nothing on stderr speaks of a replaced helper.
#     With REATTEST_DEFINITION_OF set, one notice line on stderr says the
#     helper was replaced and by what (once per run, not per digest).
#     Either way the helper is asked only for a digest that has every
#     platform report: the skipped digest causes no helper call.
R_INDEX="sha256:536a2567091dfd251e9c476994d6223e514cd807a9d798da4880989b076e5d18"
R_PLAT="sha256:30d571625400f66200e7842dcfd12f2a8c51f4b3035aaf361dd90774e4b8d3cc"
R_ATT="sha256:fd2a5032f81dfb5838cde5fb5f1f3afec24686975b27210206c508dfbdb9baa1"
R_STMT="sha256:cd43127161cd8b2a5232f6536670fa6ac1fc1b5c4bdaff2c4adc05760fd1fddf"
V_SKIP="sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
V_SKIP_M="sha256:d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1d1"
RECORDS="$HERE/testdata/definition-of"
two_valkey_digests() { # a fresh sandbox: the real compat index with its report and its build record, and a digest without a report
  fresh
  mkdir -p "$SB/root/image/valkey" "$SB/root/image/valkey-compat" "$SB/records/manifest" "$SB/records/blob"
  printf 'name: Valkey 9.1.x\nimage: ghcr.io/acme/dhc/valkey\ntags:\n  - 9-alpine3.23\n' > "$SB/root/image/valkey/image.yaml"
  printf 'name: Valkey compat 9.1.x\nimage: ghcr.io/acme/dhc/valkey\nvariant: compat\ntags:\n  - 9-alpine3.23-compat\n' > "$SB/root/image/valkey-compat/image.yaml"
  { printf 'ghcr.io/acme/dhc/valkey\t9-alpine3.23-compat\t%s\tlinux/amd64\t%s\tsupported\n' "$R_INDEX" "$R_PLAT"
    printf 'ghcr.io/acme/dhc/valkey\t9-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$V_SKIP" "$V_SKIP_M"; } > "$SB/enum.tsv"
  rm "$SB"/out/trivy/*.json
  cat > "$SB/out/trivy/valkey__${R_INDEX:7:12}__linux-amd64.json" <<JSON
{"SchemaVersion":2,"CreatedAt":"2026-09-03T06:00:00Z","ArtifactName":"ghcr.io/acme/dhc/valkey",
 "Results":[{"Target":"ghcr.io/acme/dhc/valkey (alpine 3.23.0)","Class":"os-pkgs","Type":"alpine","Vulnerabilities":[
   {"VulnerabilityID":"CVE-2026-55502","PkgName":"musl","Severity":"HIGH",
    "PkgIdentifier":{"PURL":"pkg:apk/alpine/musl@1.2.5-r21"}}]}]}
JSON
  att "$R_INDEX" 0; att "$R_PLAT" 0
  cp "$RECORDS/index-compat-amd64.json" "$SB/records/manifest/${R_INDEX#sha256:}"
  cp "$RECORDS/attman-compat-amd64.json" "$SB/records/manifest/${R_ATT#sha256:}"
  cp "$RECORDS/statement-compat-amd64.json" "$SB/records/blob/${R_STMT#sha256:}"
  export STUB_CRANE_RECORDS="$SB/records"
}
run_split() { # as run, stdout to $SB/stdout and stderr to $SB/stderr
  PATH="$SB/bin:$PATH" "$REATTEST" "$SB/root" "$SB/enum.tsv" "$SB/out" "$@" > "$SB/stdout" 2> "$SB/stderr"
}
two_valkey_digests
(unset REATTEST_DEFINITION_OF; run_split); rc=$?
WANT_READS="crane manifest ghcr.io/acme/dhc/valkey@${R_INDEX}
crane manifest ghcr.io/acme/dhc/valkey@${R_ATT}
crane blob ghcr.io/acme/dhc/valkey@${R_STMT}"
[ "$rc" -eq 0 ] && [ "$(grep -E '^crane (manifest|blob) [^ ]*@sha256:' "$STUB_ARGV")" = "$WANT_READS" ] && [ "$(calls '^definition-of ')" -eq 0 ] \
  && [ "$(rec 'select(.digest == "'"$R_INDEX"'") | .reattested')" = "true" ] \
  && pass "REATTEST_DEFINITION_OF unset: the sibling scripts/definition-of.sh reads the digest's build record with crane, and the digest is re-attested" \
  || fail "REATTEST_DEFINITION_OF unset: the sibling scripts/definition-of.sh did not read the digest's build record with crane" \
       "rc=$rc, want 0" "want these reads by digest, and no others:" "$WANT_READS" "got:" "$(grep -E '^(crane (manifest|blob) [^ ]*@sha256:|definition-of )' "$STUB_ARGV" || echo none)" \
       "record: $(cat "$SB/out/reattest.jsonl")" "$(cat "$SB/stdout" "$SB/stderr")"
[ "$(grep -c 'REATTEST_DEFINITION_OF' "$SB/stderr")" -eq 0 ] \
  && pass "REATTEST_DEFINITION_OF unset: nothing on stderr speaks of a replaced helper" \
  || fail "REATTEST_DEFINITION_OF unset: stderr speaks of a replaced helper" "$(cat "$SB/stderr")"
[ "$(calls "@${V_SKIP}")" -eq 0 ] && [ "$(rec 'select(.digest == "'"$V_SKIP"'") | .skipped // empty')" != "" ] \
  && pass "REATTEST_DEFINITION_OF unset: the digest skipped for a missing report is not asked of the registry" \
  || fail "REATTEST_DEFINITION_OF unset: the digest skipped for a missing report was asked of the registry" "$(grep "@${V_SKIP}" "$STUB_ARGV")" "record: $(cat "$SB/out/reattest.jsonl")"
two_valkey_digests
run_split; rc=$?
[ "$(grep -c 'REATTEST_DEFINITION_OF' "$SB/stderr")" -eq 1 ] \
  && grep 'REATTEST_DEFINITION_OF' "$SB/stderr" | grep '^::notice::reattest: ' | grep -qF -- "$SB/bin/definition-of" \
  && pass "REATTEST_DEFINITION_OF set: one ::notice line on stderr says the helper was replaced and by what" \
  || fail "REATTEST_DEFINITION_OF set: stderr holds no one ::notice line saying the helper was replaced and by what" \
       "want: one line '::notice::reattest: ...' holding REATTEST_DEFINITION_OF and $SB/bin/definition-of" "stderr: $(cat "$SB/stderr")"
[ "$(grep '^definition-of ' "$STUB_ARGV")" = "definition-of ghcr.io/acme/dhc/valkey ${R_INDEX} $SB/root" ] \
  && pass "REATTEST_DEFINITION_OF set: the helper is asked for the digest with every report, and not for the skipped one" \
  || fail "REATTEST_DEFINITION_OF set: the helper is not asked for exactly the digest with every report" \
       "want: definition-of ghcr.io/acme/dhc/valkey ${R_INDEX} $SB/root" "got: $(grep '^definition-of ' "$STUB_ARGV" || echo none)"
unset STUB_CRANE_RECORDS

# 17: every failure is recorded, and the run goes on to the next digest
#     (Req 6.63; spec "Plan 2.4, batch 2", PR C, items 15 and 18; PR C
#     review, finding 2). The lifecycle withholds a day's closes for each
#     record line with `failed` (rescan.yml, "select(.failed != null)"), so a
#     failure that writes no such line lets a close through. A digest of the
#     enumeration with no line in the record makes rescan-status refuse the
#     whole day's status ("no line for ...", triage/rescan/cmd/internal/inputs),
#     which would undo F71 for every other digest, so a failure that ends the
#     run instead of going on to the next digest loses that digest's line.
#     Each failure path is made to fail alone on the grafana digest INDEX: its
#     definition, the attest of its scan report, the read of its previous
#     document, the vexctl merge of two previously attested documents, the
#     compile (here INDEX's report for today has no CreatedAt, which
#     compile-vex.sh refuses; an issue map that does not exist would be
#     refused for NEXT too), and the OpenVEX attest after its three attempts.
#     Each writes exactly one line for INDEX, with its repository, the reason
#     in `failed` and the retries, and the run exits 1. NEXT, the healthy
#     digest after it in the enumeration, is re-attested and has its own line.
failure_recorded() { # <want failed> <want retries> <test name> [env for run...]
  local want="$1" want_retries="$2" name="$3, and the next digest still gets its own line"
  local lines got_failed got_repo got_retries next_lines next_reattested; shift 3
  next_digest
  out=$(env REATTEST_RETRY_DELAY=0 REATTEST_READ_RETRY_DELAY=0 "$@" PATH="$SB/bin:$PATH" "$REATTEST" "$SB/root" "$SB/enum.tsv" "$SB/out" 2>&1); rc=$?
  lines=$(jq -c --arg d "$INDEX" 'select(.digest == $d)' "$SB/out/reattest.jsonl" | grep -c . || true)
  got_failed=$(rec 'select(.digest == "'"$INDEX"'") | .failed // "no failed key"' | head -n1)
  got_repo=$(rec 'select(.digest == "'"$INDEX"'") | .repository' | head -n1)
  got_retries=$(rec 'select(.digest == "'"$INDEX"'") | .retries // "none"' | head -n1)
  next_lines=$(jq -c --arg d "$NEXT" 'select(.digest == $d)' "$SB/out/reattest.jsonl" | grep -c . || true)
  next_reattested=$(rec 'select(.digest == "'"$NEXT"'") | .reattested' | head -n1)
  [ "$rc" -eq 1 ] && [ "$lines" -eq 1 ] && [ "$got_failed" = "$want" ] \
    && [ "$got_repo" = "ghcr.io/acme/dhc/grafana" ] && [ "$got_retries" = "$want_retries" ] \
    && [ "$next_lines" -eq 1 ] && [ "$next_reattested" = "true" ] \
    && pass "$name" \
    || fail "$name" "rc=$rc, want 1" "record lines for ${INDEX}: $lines, want 1" \
         "failed: $got_failed, want: $want" "repository: $got_repo, want: ghcr.io/acme/dhc/grafana" \
         "retries: $got_retries, want: $want_retries" \
         "record lines for ${NEXT}: $next_lines, want 1" "reattested for ${NEXT}: ${next_reattested:-none}, want true" \
         "record: $(cat "$SB/out/reattest.jsonl")" "$out"
}
# the definition: the helper refuses for INDEX (as case 15)
fresh; echo "the index lists no attestation manifest" > "$SB/definition-fail-${INDEX#sha256:}"
failure_recorded "definition unreadable" 0 \
  "a digest whose definition cannot be read is recorded: one line, failed \"definition unreadable\""
# the scan report: every attest of INDEX's report to its manifest is refused,
# three attempts (two retries)
fresh; echo "vuln ghcr.io/acme/dhc/grafana@${M1}" > "$SB/attest-refuse"
failure_recorded "scan report attestation" 2 \
  "a failed attestation of the scan report is recorded: one line, failed \"scan report attestation\""
# the previous document: the registry shows one OpenVEX attestation on INDEX
# (the default sandbox) and nothing verifies in three attempts (as case 13)
fresh
failure_recorded "previous document unreadable" 0 \
  "an OpenVEX attestation the registry shows and no attempt can read is recorded: one line, failed \"previous document unreadable\""
# the merge: two documents verify on INDEX (as case 5), and vexctl refuses to
# merge them. The verify stub answers by identity, not by digest, so NEXT
# reads the same two documents, and its merge goes through.
fresh; att "$INDEX" 2 5001 5002; envelope build "$FIRST"; envelope rescan "$FIRST"
echo "grafana__${INDEX:7:12}" > "$SB/merge-refuse"
failure_recorded "previous documents merge" 0 \
  "a failed vexctl merge of the previous documents is recorded: one line, failed \"previous documents merge\""
# the compile: the real compiler refuses a report without a CreatedAt
fresh; new_digest
jq 'del(.CreatedAt)' "$SB/out/trivy/grafana__${INDEX:7:12}__linux-amd64.json" > "$SB/no-created-at.json"
mv "$SB/no-created-at.json" "$SB/out/trivy/grafana__${INDEX:7:12}__linux-amd64.json"
failure_recorded "compile" 0 \
  "a failed compile is recorded: one line, failed \"compile\""
# the OpenVEX attest: the report attest succeeds, every OpenVEX attest on INDEX
# is refused, three attempts (two retries)
fresh; new_digest; echo "openvex ghcr.io/acme/dhc/grafana@${INDEX}" > "$SB/attest-refuse"
failure_recorded "openvex attestation" 2 \
  "a failed OpenVEX attestation is recorded: one line, failed \"openvex attestation\""

# 18: a skipped digest says what the registry shows (F69; Req 6.64; spec
#     "Plan 2.4, batch 2", PR C, items 16 and 18; PR C review, findings 2
#     and 4). Before the skip for a missing report, the digest's .att tag is
#     read once, as step 2 reads it, and the skip line carries it:
#     {"skipped":"missing report: ...",
#     "openvex_before":{"index":{"openvex":n,"rekor":[...]}}}. The status
#     draws "attested earlier, not re-checked today" from n of 1 or more,
#     "not attested" from 0, and "attestation unknown" from -1 (the registry
#     could not say, or answered with a body that is not a manifest). Nothing
#     is attested for the digest, the run goes on to NEXT, the healthy digest
#     after it in the enumeration, which is re-attested and has its own line
#     (as in case 17), and the run exits 0.
skip_says() { # <want index JSON> <test name> [env for run...]
  local want="$1" name="$2, and the next digest still gets its own line"
  local lines got_skipped got_index att_reads attests next_lines next_reattested; shift 2
  next_digest
  rm "$SB/out/trivy/grafana__${INDEX:7:12}__linux-amd64.json"
  out=$(env "$@" PATH="$SB/bin:$PATH" "$REATTEST" "$SB/root" "$SB/enum.tsv" "$SB/out" 2>&1); rc=$?
  lines=$(jq -c --arg d "$INDEX" 'select(.digest == $d)' "$SB/out/reattest.jsonl" | grep -c . || true)
  got_skipped=$(rec 'select(.digest == "'"$INDEX"'") | .skipped // "no skipped key"' | head -n1)
  got_index=$(rec 'select(.digest == "'"$INDEX"'") | .openvex_before.index // "none" | tojson' | head -n1)
  att_reads=$(calls "^crane manifest ghcr.io/acme/dhc/grafana:sha256-${INDEX#sha256:}.att")
  attests=$(grep -cE "^cosign attest .*@(${INDEX}|${M1})( |$)" "$STUB_ARGV" || true)
  next_lines=$(jq -c --arg d "$NEXT" 'select(.digest == $d)' "$SB/out/reattest.jsonl" | grep -c . || true)
  next_reattested=$(rec 'select(.digest == "'"$NEXT"'") | .reattested' | head -n1)
  [ "$rc" -eq 0 ] && [ "$lines" -eq 1 ] && [[ "$got_skipped" == "missing report: "* ]] \
    && [ "$got_index" = "$want" ] && [ "$att_reads" -eq 1 ] && [ "$attests" -eq 0 ] \
    && [ "$next_lines" -eq 1 ] && [ "$next_reattested" = "true" ] \
    && pass "$name" \
    || fail "$name" "rc=$rc, want 0" "record lines for ${INDEX}: $lines, want 1" \
         "skipped: $got_skipped, want: missing report: ..." \
         "openvex_before.index: $got_index, want: $want" \
         ".att reads of the digest: $att_reads, want 1" \
         "cosign attest calls for the skipped digest or its manifest: $attests, want 0" \
         "record lines for ${NEXT}: $next_lines, want 1" "reattested for ${NEXT}: ${next_reattested:-none}, want true" \
         "record: $(cat "$SB/out/reattest.jsonl")" "$out"
}
# the registry shows one OpenVEX attestation (the default sandbox, log index 4242)
fresh
skip_says '{"openvex":1,"rekor":[4242]}' \
  "a skipped digest the registry shows one OpenVEX attestation on: the skip line carries openvex 1 and its log index"
# the registry shows none: the .att tag is not there (MANIFEST_UNKNOWN)
fresh; new_digest
skip_says '{"openvex":0,"rekor":[]}' \
  "a skipped digest the registry shows no OpenVEX attestation on: the skip line carries openvex 0"
# the registry could not say: the read of INDEX's .att tag fails with another
# error (NEXT's reads answer)
fresh; echo "GET https://ghcr.io/v2/acme/dhc/grafana/manifests/x: unexpected status code 503 Service Unavailable" > "$SB/att-${INDEX#sha256:}.fail"
skip_says '{"openvex":-1,"rekor":[]}' \
  "a skipped digest whose .att tag could not be read: the skip line carries openvex -1, unknown"
# the read exits 0 with a body that is JSON and not a manifest: null, and an
# object with no layers array, are no count, as the empty body of case 19
fresh; echo 'null' > "$SB/att-${INDEX#sha256:}.json"
skip_says '{"openvex":-1,"rekor":[]}' \
  "a skipped digest whose .att manifest read exits 0 with the body null: the skip line carries openvex -1, unknown"
fresh; echo '{}' > "$SB/att-${INDEX#sha256:}.json"
skip_says '{"openvex":-1,"rekor":[]}' \
  "a skipped digest whose .att manifest read exits 0 with the body {}: the skip line carries openvex -1, unknown"

# 19: an empty .att manifest still gives the skip its line (F69, F71; Req
#     6.64; spec "Plan 2.4, batch 2", PR C, item 16; PR C review, finding 4).
#     crane manifest can exit 0 and print nothing. An empty body is no count:
#     the skip line says openvex -1, the registry could not say, as for a read
#     that fails. A digest of the enumeration with no line in the record makes
#     rescan-status refuse the whole day's status ("no line for ...",
#     triage/rescan/cmd/internal/inputs), which would undo F71 for every other
#     digest. Two grafana digests: the first has no report today and its .att
#     read answers nothing; the next has its report and carries no OpenVEX
#     attestation yet, so it is re-attested. Each gets exactly one line,
#     nothing is attested for the skipped one, and the run exits 0.
fresh
printf 'ghcr.io/acme/dhc/grafana\t13-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$NEXT" "$NEXT_M" >> "$SB/enum.tsv"
mv "$SB/out/trivy/grafana__${INDEX:7:12}__linux-amd64.json" "$SB/out/trivy/grafana__${NEXT:7:12}__linux-amd64.json"
: > "$SB/att-${INDEX#sha256:}.json"   # the crane stub prints this file and exits 0
att "$NEXT" 0; att "$NEXT_M" 0
out=$(run); rc=$?
skip_lines=$(jq -c --arg d "$INDEX" 'select(.digest == $d)' "$SB/out/reattest.jsonl" | grep -c . || true)
skip_reason=$(rec 'select(.digest == "'"$INDEX"'") | .skipped // "no skipped key"' | head -n1)
skip_index=$(rec 'select(.digest == "'"$INDEX"'") | .openvex_before.index // "none" | tojson' | head -n1)
skip_att_reads=$(calls "^crane manifest ghcr.io/acme/dhc/grafana:sha256-${INDEX#sha256:}.att")
skip_attests=$(grep -cE "^cosign attest .*@(${INDEX}|${M1})( |$)" "$STUB_ARGV" || true)
next_lines=$(jq -c --arg d "$NEXT" 'select(.digest == $d)' "$SB/out/reattest.jsonl" | grep -c . || true)
next_reattested=$(rec 'select(.digest == "'"$NEXT"'") | .reattested' | head -n1)
[ "$rc" -eq 0 ] && [ "$skip_lines" -eq 1 ] && [[ "$skip_reason" == "missing report: "* ]] \
  && [ "$skip_index" = '{"openvex":-1,"rekor":[]}' ] && [ "$skip_att_reads" -eq 1 ] && [ "$skip_attests" -eq 0 ] \
  && [ "$next_lines" -eq 1 ] && [ "$next_reattested" = "true" ] \
  && pass "a skipped digest whose .att manifest read exits 0 with an empty body: the skip line carries openvex -1, unknown, and the next digest still gets its own line" \
  || fail "a skipped digest whose .att manifest read exits 0 with an empty body: the skip line carries openvex -1, unknown, and the next digest still gets its own line" \
       "rc=$rc, want 0" "record lines for ${INDEX}: $skip_lines, want 1" \
       "skipped: $skip_reason, want: missing report: ..." \
       "openvex_before.index: $skip_index, want: {\"openvex\":-1,\"rekor\":[]}" \
       ".att reads of the skipped digest: $skip_att_reads, want 1" \
       "cosign attest calls for the skipped digest or its manifest: $skip_attests, want 0" \
       "record lines for ${NEXT}: $next_lines, want 1" "reattested for ${NEXT}: ${next_reattested:-none}, want true" \
       "record: $(cat "$SB/out/reattest.jsonl")" "$out"

# 20: a .att body that is not a manifest is an unknown count in step 2 too
#     (F69, F71; Req 6.40, 6.58; PR C review, finding 4). INDEX has its report
#     today, so it is not skipped; its .att read exits 0 with an empty body,
#     and the document attested to it does not verify. An unknown count is
#     read like a shown attestation, in three attempts: nothing verifies, so
#     the digest fails by name with failed "previous document unreadable" and
#     has its one record line (case 17's checks, NEXT included). It is never
#     compiled without its previous document, and never replaced as if it
#     were a new digest.
fresh; : > "$SB/att-${INDEX#sha256:}.json"   # the crane stub prints this file and exits 0
failure_recorded "previous document unreadable" 0 \
  "a digest whose .att manifest read exits 0 with an empty body and whose document does not verify is recorded: one line, failed \"previous document unreadable\""
empty_work="$SB/out/reattest/grafana__${INDEX:7:12}"
empty_compiled=$(compgen -G "$empty_work/out/*.openvex.json" || true)
empty_openvex=$(grep -cE "^cosign attest .*--type openvex .*@(${INDEX}|${M1})( |$)" "$STUB_ARGV" || true)
[ ! -e "$empty_work/compile-report.json" ] && [ -z "$empty_compiled" ] && [ "$empty_openvex" -eq 0 ] \
  && grep -q "::error::reattest: ghcr.io/acme/dhc/grafana@${INDEX}: .*could not be read through verification" <<<"$out" \
  && pass "a digest whose .att manifest read exits 0 with an empty body is not compiled without its previous document, not replaced as a new digest, and fails by name" \
  || fail "a digest whose .att manifest read exits 0 with an empty body is not compiled without its previous document, not replaced as a new digest, and fails by name" \
       "compile report: $([ -e "$empty_work/compile-report.json" ] && echo "$empty_work/compile-report.json" || echo none), want none" \
       "compiled documents: ${empty_compiled:-none}, want none" \
       "cosign attest --type openvex calls for the digest or its manifest: $empty_openvex, want 0" \
       "want an ::error:: line naming ghcr.io/acme/dhc/grafana@${INDEX} and 'could not be read through verification'" "$out"

# 21: the retention lookup asks the declared log (task 21.3, slice 1.4; Req
#     7.13; spec FR-3). The log's address is verification.rekor of the policy
#     file under <root>, the file the issuer and the roles are read from. The
#     sandbox declares another log than the public one and a replacement
#     happens as in case 3, so a script that holds an address of its own asks
#     the wrong log here: the lookup of the replaced entry (log index 4242)
#     goes to the declared log, and no request names the public log.
#     A set REATTEST_REKOR changes nothing: with a third address in it for a
#     second run, the request still goes to the declared log and none names
#     the third. Each run has its own sandbox.
DECLARED_LOG="https://rekor.example.org"
THIRD_LOG="https://rekor.third.example"
WANT_LOOKUP="${DECLARED_LOG}/api/v1/log/entries?logIndex=4242"
another_log() { # a fresh sandbox in which a replacement happens (case 3's), its policy file declaring DECLARED_LOG
  fresh; jq '.statements += [{"vulnerability":{"name":"CVE-2026-00009"},"products":[{"@id":"pkg:oci/grafana@'"$INDEX"'"}],"status":"under_investigation","timestamp":"2026-08-01T00:00:00Z"}]' "$FIRST" > "$SB/prev.json"; envelope build "$SB/prev.json"
  sed -i "s#^  rekor: https://rekor.sigstore.dev\$#  rekor: ${DECLARED_LOG}#" "$SB/root/catalogue-policy.yaml"
}
lookups() { grep '^curl ' "$STUB_ARGV" || echo none; }
another_log
out=$(unset REATTEST_REKOR; run); rc=$?
grep -Fq -- "$WANT_LOOKUP" "$STUB_ARGV" \
  && pass "another log declared: the replaced entry is looked up in the declared log, verification.rekor (Req 7.13)" \
  || fail "another log declared: the replaced entry is looked up in the declared log, verification.rekor (Req 7.13)" \
       "want a request to: $WANT_LOOKUP" "curl calls: $(lookups)" "rc=$rc" "record: $(cat "$SB/out/reattest.jsonl")"
[ "$(calls '^curl .*rekor\.sigstore\.dev')" -eq 0 ] \
  && pass "another log declared: no request names the public log" \
  || fail "another log declared: no request names the public log" \
       "want no curl call naming rekor.sigstore.dev" "curl calls: $(lookups)"
another_log
out=$(REATTEST_REKOR="$THIRD_LOG" run); rc=$?
grep -Fq -- "$WANT_LOOKUP" "$STUB_ARGV" \
  && pass "another log declared, REATTEST_REKOR set to a third address: the lookup still goes to the declared log" \
  || fail "another log declared, REATTEST_REKOR set to a third address: the lookup still goes to the declared log" \
       "want a request to: $WANT_LOOKUP" "curl calls: $(lookups)" "rc=$rc" "record: $(cat "$SB/out/reattest.jsonl")"
[ "$(calls '^curl .*rekor\.third\.example')" -eq 0 ] \
  && pass "another log declared, REATTEST_REKOR set to a third address: no request names the third address" \
  || fail "another log declared, REATTEST_REKOR set to a third address: no request names the third address" \
       "want no curl call naming ${THIRD_LOG}" "curl calls: $(lookups)"

# 22: no default (task 21.3, slice 1.5; Req 7.13; spec FR-5). A policy file
#     under <root> that declares no address under verification.rekor is an
#     unusable input, as one without an issuer is: the run ends with exit 2
#     and one error line naming that key and the criterion, before anything
#     is attested, and no request is sent. A key without a value and an empty
#     string are the same hole as no key. Each hole has a sandbox of its own
#     in which a replacement would happen (case 21's another_log, the hole
#     put where its address stood), so a run that goes on is seen attesting
#     and looking up. Every run has case 21's third address in REATTEST_REKOR:
#     a set variable is no declaration, so the refusal holds with it set, and
#     a script that fell back to it would go on and ask that address. Refused,
#     the run has called no tool: no cosign, neither attest nor
#     verify-attestation, no curl, and no other stub, because a read of the
#     registry by crane is a request too. The record holds no line; the script
#     empties it before its refusals, so the file may be there.
while IFS='|' read -r hole edit; do
  another_log; sed -i "$edit" "$SB/root/catalogue-policy.yaml"
  out=$(REATTEST_REKOR="$THIRD_LOG" run); rc=$?
  errs=$(grep '^::error::reattest: ' <<<"$out"); wrong=()
  [ "$rc" -eq 2 ] || wrong+=("exit=$rc, wanted 2")
  [ "$(grep -c . <<<"$errs")" = "1" ] || wrong+=("$(grep -c . <<<"$errs") error line(s) of the script's own, wanted 1")
  grep -F "verification.rekor" <<<"$errs" | grep -qF "Req 7.13" || wrong+=("no error line holds both verification.rekor and Req 7.13")
  name="$hole: the run is refused with exit 2 and one error line naming the key and Req 7.13"
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}" "output: $out"; fi
  wrong=(); record_lines=$(grep -c . "$SB/out/reattest.jsonl" 2>/dev/null || true)
  [ "$(calls '^cosign ')" -eq 0 ] || wrong+=("$(calls '^cosign attest ') cosign attest and $(calls '^cosign verify-attestation ') cosign verify-attestation call(s), wanted no cosign call")
  [ "$(calls '^curl ')" -eq 0 ] || wrong+=("$(calls '^curl ') curl call(s), wanted none: $(lookups)")
  [ ! -s "$STUB_ARGV" ] || wrong+=("$(calls .) call(s) to the stubs in all, wanted none")
  [ "${record_lines:-0}" -eq 0 ] || wrong+=("$record_lines line(s) in the record, wanted none: $(cat "$SB/out/reattest.jsonl")")
  name="$hole: nothing was attested and nothing was asked, no tool was called and the record holds no line"
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi
done <<'EOF'
no verification.rekor key|/^  rekor: /d
verification.rekor without a value|s/^  rekor: .*$/  rekor:/
verification.rekor an empty string|s/^  rekor: .*$/  rekor: ""/
EOF

# 23: the re-attestation converts today's report as the release does, through
#     scripts/convert-vuln-report.sh: no settings file, no ignore file or
#     policy, and the policy's aperture (Req 6.70 as widened in #539, 6.49).
#     Measured on Trivy 0.77.0 offline on 2026-12-16: a trivy.yaml or a TRIVY_
#     variable cut the signed record from 22 findings to 6 or removed a
#     finding from it; with these four flags all 22 stayed. The sandbox's
#     aperture is changed to one with MEDIUM, and the run starts in an empty
#     folder: only the root reattest.sh is given can supply that aperture, so
#     a conversion that read the folder it starts in instead fails here.
fresh; new_digest
sed -i -e 's/^  aperture: \[CRITICAL, HIGH\]$/  aperture: [CRITICAL, HIGH, MEDIUM]/' \
       -e 's/^  ceilings: {CRITICAL: 30d, HIGH: 90d}$/  ceilings: {CRITICAL: 30d, HIGH: 90d, MEDIUM: 180d}/' "$SB/root/catalogue-policy.yaml"
mkdir "$SB/elsewhere"
out=$(cd "$SB/elsewhere" && run); rc=$?
[ "$rc" -eq 0 ] && pass "the re-attestation exits 0" || fail "the re-attestation exits 0" "rc=$rc" "$out"
conv_follows() { # label, flag, the argument that must come next in the last trivy convert call
  awk -v f="$2" -v v="$3" 'p && $0 == v { found = 1 } { p = ($0 == f) } END { exit !found }' "$SB/trivy-convert-args" 2>/dev/null \
    && pass "$1" || fail "$1" "$(sed 's/^$/<empty>/' "$SB/trivy-convert-args" 2>/dev/null || echo '<trivy convert not called>')"
}
conv_follows "its trivy convert: --config gets an empty argument" --config ""
conv_follows "--ignorefile gets an empty argument" --ignorefile ""
conv_follows "--ignore-policy gets an empty argument" --ignore-policy ""
conv_follows "--severity gets the root's aperture, in its order" --severity "CRITICAL,HIGH,MEDIUM"

# 24: a conversion refused before Trivy starts is not told as a failed trivy
#     convert (Req 6.70). With TRIVY_SEVERITY set, convert-vuln-report.sh
#     refuses by name and Trivy never runs; the re-attestation fails, carries
#     that refusal, and its own error line names the conversion of the report,
#     not "trivy convert failed", which would send the reader to Trivy.
fresh; new_digest
out=$(TRIVY_SEVERITY=CRITICAL run); rc=$?
conv_report="$SB/out/trivy/grafana__${INDEX:7:12}__linux-amd64.json"
own=$(grep '^::error::reattest: ' <<<"$out")
[ "$rc" -ne 0 ] && pass "TRIVY_SEVERITY set: the re-attestation fails" || fail "TRIVY_SEVERITY set: the re-attestation fails" "rc=$rc" "$out"
grep '^::error::convert-vuln-report: ' <<<"$out" | grep -qF "TRIVY_SEVERITY" && pass "carrying the conversion's own refusal, naming the variable" || fail "carrying the conversion's own refusal, naming the variable" "$out"
[ "$(calls '^trivy convert')" -eq 0 ] && pass "trivy convert never ran" || fail "trivy convert never ran" "$(cat "$STUB_ARGV")"
! grep -qF "trivy convert failed" <<<"$own" && grep -F "$conv_report" <<<"$own" | grep -qF "conversion" \
  && pass "its own error line names the conversion of the report, not a failed trivy convert" || fail "its own error line names the conversion of the report, not a failed trivy convert" "own lines: $own"

# 25: a scan report that says what the attested one says is not signed again
#     (Req 6.42 as amended 2026-12-21; track attest-on-change_20261218, FR-2).
#     The manifest's attested report was made yesterday, against another
#     database version, and holds today's findings: it is kept. It is read
#     once, offline, against one anchored pattern of the two role identities
#     that attest vuln; the pattern is tried on identities rather than compared
#     as text, so how it escapes them is free. The OpenVEX document is
#     unchanged too, so its part of the run is case 2's: read once per
#     identity, nothing written.
fresh; envelope build "$FIRST"
vuln_envelope "$INDEX" "$M1" "2026-12-20T06:00:00.123456789Z" "2026-10-14T07:10:08.755380281Z"
out=$(DHC_TODAY=2026-12-21 run); rc=$?
wrong=()
[ "$rc" -eq 0 ] || wrong+=("exit=$rc, want 0" "$out")
[ "$(calls '^cosign attest .*--type vuln ')" -eq 0 ] || wrong+=("$(calls '^cosign attest .*--type vuln ') cosign attest --type vuln call(s), want none")
vuln_reads=$(grep '^cosign verify-attestation .*--type vuln ' "$STUB_ARGV" || true)
if [ "$(grep -c . <<<"$vuln_reads")" -ne 1 ]; then
  wrong+=("$(grep -c . <<<"$vuln_reads") read(s) of the attested report (cosign verify-attestation --type vuln), want 1")
else
  why=$(python3 - "$vuln_reads" "ghcr.io/acme/dhc/grafana@$M1" "$BUILD_ID" "$RESCAN_ID" <<'PY'
import re, sys
args, ref, ids = sys.argv[1].split(" "), sys.argv[2], sys.argv[3:]
def value(flag):
    return args[args.index(flag) + 1] if flag in args[:-1] else ""
if "--offline" not in args:
    print("the read has no --offline")
if args[-1] != ref:
    print(f"the read is of {args[-1]}, want {ref}")
if value("--certificate-oidc-issuer") != "https://token.actions.githubusercontent.com":
    print("the read does not name the policy's issuer")
pattern = value("--certificate-identity-regexp")
if not (pattern.startswith("^(") and pattern.endswith(")$")):
    print(f"the identity pattern is not anchored as ^(...)$: '{pattern}'")
for i in ids:
    if not re.search(pattern, i):
        print(f"the identity pattern does not admit {i}")
    for other in ("x" + i, i + "x", i.replace(".yml", "xyml"), i.replace("github.com", "githubxcom")):
        if re.search(pattern, other):
            print(f"the identity pattern admits {other}")
PY
) || why="the read's arguments could not be checked"
  [ -z "$why" ] || wrong+=("$why" "read: $vuln_reads")
fi
[ "$(calls '^cosign verify-attestation --type openvex ')" -eq 2 ] && [ "$(calls '^cosign attest .*--type openvex ')" -eq 0 ] \
  && [ "$(rec '[.previous_documents, .differs, .reattested] | @json')" = '[1,false,false]' ] \
  || wrong+=("the OpenVEX part is not case 2's: $(calls '^cosign verify-attestation --type openvex ') read(s), want 2; $(calls '^cosign attest .*--type openvex ') attest call(s), want 0; [previous_documents, differs, reattested] $(rec '[.previous_documents, .differs, .reattested] | @json'), want [1,false,false]")
[ "$(rec '[.reports_attested, .reports_kept] | @json')" = '[0,1]' ] || wrong+=("record: [reports_attested, reports_kept] $(rec '[.reports_attested, .reports_kept] | @json'), want [0,1]")
name="a report with the attested one's findings, one day later and from another database version: the attested one is kept, nothing is signed for the manifest, and the record counts it (Req 6.42)"
if [ "${#wrong[@]}" -eq 0 ]; then pass "$name"; else fail "$name" "${wrong[@]}"; fi

# 26: every doubt signs (Req 6.42 as amended 2026-12-21; FR-2). Each row is
#     case 25's sandbox, in which the attested report is kept, with one thing
#     changed: today's report is then attested once with --replace, the
#     attested one was read once and never again, the record counts one
#     attested and none kept, and one log line says why. Two policy files that
#     cannot answer the question are refused before any cosign call, and
#     --dry-run keeps what a real run keeps.
kept_setup() { # case 25's sandbox: the manifest's attested report is yesterday's and says what today's says
  fresh; envelope build "$FIRST"
  vuln_envelope "$INDEX" "$M1" "2026-12-20T06:00:00.123456789Z" "2026-10-14T07:10:08.755380281Z"
  VULN_FILE="$SB/verify-vuln-${M1#sha256:}.jsonl"
}
verdict() { # <name>: passes when the row's wrong list is empty
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$1"; else fail "$1" "${wrong[@]}" "calls: $(grep '^cosign ' "$STUB_ARGV" || echo none)" "output: $out"; fi
}
report_calls() { # <attest calls wanted> <[reports_attested, reports_kept] wanted>: the exit code, the one read and the record of a run that ends well
  local n
  [ "$rc" -eq 0 ] || wrong+=("exit=$rc, want 0")
  n=$(calls '^cosign attest .*--type vuln '); [ "$n" -eq "$1" ] || wrong+=("$n cosign attest --type vuln call(s), want $1")
  n=$(calls '^cosign verify-attestation .*--type vuln '); [ "$n" -eq 1 ] || wrong+=("$n read(s) of the attested report, want 1")
  n=$(rec '[.reports_attested, .reports_kept] | @json'); [ "$n" = "$2" ] || wrong+=("record: [reports_attested, reports_kept] $n, want $2")
}
doubt_signs() { # <what differs from case 25> <the reason in the log line> [<jq filter on the attested envelope; without one there is no attested report>]
  local why
  kept_setup; wrong=()
  if [ $# -gt 2 ]; then
    jq -c 'def predicate(f): .payload |= (@base64d | fromjson | .predicate |= f | tojson | @base64); '"$3" "$VULN_FILE" > "$SB/edited" \
      && mv "$SB/edited" "$VULN_FILE" || wrong+=("the attested envelope could not be edited")
  else rm "$VULN_FILE"; fi
  out=$(DHC_TODAY=2026-12-21 run); rc=$?
  report_calls 1 '[1,0]'
  [ "$(calls "^cosign attest .*--type vuln .*--replace .*ghcr.io/acme/dhc/grafana@${M1}\$")" -eq 1 ] || wrong+=("no attest of today's report with --replace to the manifest")
  why=$(grep -F "attesting today's scan report:" <<<"$out")
  [ "$(grep -c . <<<"$why")" -eq 1 ] && [[ "$why" == *"ghcr.io/acme/dhc/grafana@${M1}: attesting today's scan report: "*"$2"* ]] \
    || wrong+=("log line: ${why:-none}, want one naming the manifest and: $2")
  verdict "$1: today's report is signed, once, and the log says why"
}
doubt_signs "a finding today that the attested report does not have" "changed: findings" \
  'predicate(.scanner.result.Results[0].Vulnerabilities = [])'
doubt_signs "an attested report made 7 days ago, the policy's maximum" "changed: age" \
  'predicate(.metadata = {scanStartedOn: "2026-12-14T06:00:00Z", scanFinishedOn: "2026-12-14T06:00:00Z"})'
doubt_signs "two attested reports, each of which alone would be kept" "2 attested reports, not one" '., .'
doubt_signs "no attested report" "no readable attested report: no matching attestations"
doubt_signs "an attested envelope whose payload is not base64 JSON" "no readable attested report" '.payload = "not base64 JSON"'
doubt_signs "an attested predicate without a scan result, a comparison that failed" "(comparison exit 2)" \
  'predicate(del(.scanner.result))'

while IFS='|' read -r hole edit cause; do
  kept_setup; sed -i "$edit" "$SB/root/catalogue-policy.yaml"; wrong=()
  out=$(PATH="$SB/bin:$PATH" DHC_TODAY=2026-12-21 "$REATTEST" "$SB/root" "$SB/enum.tsv" "$SB/out" 2>&1 >/dev/null); rc=$?   # stderr alone, which run mixes with stdout
  [ "$rc" -eq 2 ] || wrong+=("exit=$rc, want 2")
  [ "$(calls '^cosign ')" -eq 0 ] || wrong+=("$(calls '^cosign ') cosign call(s), want none")
  grep '^::error::' <<<"$out" | grep -qF -- "$cause" || wrong+=("no error line on stderr says: $cause")
  verdict "$hole: the run is refused with exit 2 before any cosign call, and stderr names the cause"
done <<'EOF'
a policy without report_max_age|/^  report_max_age: /d|report_max_age is missing
a policy where no role attests vuln|s/, vuln//|no role that attests vuln
EOF

kept_setup; wrong=()
out=$(DHC_TODAY=2026-12-21 run --dry-run); rc=$?
report_calls 0 '[0,1]'
! grep -q 'would run: cosign attest .*--type vuln ' <<<"$out" || wrong+=("the dry run says it would attest the report")
verdict "--dry-run with a report to keep: nothing is attested and the record counts it as kept"

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all reattest tests passed"
