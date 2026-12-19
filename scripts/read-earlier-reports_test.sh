#!/usr/bin/env bash
# Tests for scripts/read-earlier-reports.sh: when the day's re-attestation of a
# supported digest failed at its definition or at its scan reports, the scan
# report attested earlier to each of its platform manifests is read only through
# cosign verify-attestation --type vuln --offline against the roles that attest
# vuln, the bare predicate written per manifest (track
# per-digest-lifecycle_20261218, FR-3, slice 1.5a). cosign is stubbed.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
READ="$HERE/read-earlier-reports.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

BUILD_ID="https://github.com/acme/dhc/.github/workflows/build.yml@refs/heads/main"
RESCAN_ID="https://github.com/acme/dhc/.github/workflows/rescan.yml@refs/heads/main"
M1="sha256:1111111111111111111111111111111111111111111111111111111111111111"
M2="sha256:2222222222222222222222222222222222222222222222222222222222222222"
INDEX="sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

# one DSSE envelope whose payload is an in-toto statement carrying the vuln
# predicate the re-attester wrote for that manifest
envelope() {
  local m="$1" payload
  payload=$(jq -cn --arg name "ghcr.io/acme/dhc/grafana@$m" --arg hex "${m#sha256:}" '{
    _type: "https://in-toto.io/Statement/v0.1",
    predicateType: "https://cosign.sigstore.dev/attestation/vuln/v1",
    subject: [{name: "ghcr.io/acme/dhc/grafana", digest: {sha256: $hex}}],
    predicate: {
      scanner: {version: "0.77.0", db: {version: "2026-12-15T01:13:46Z"},
                result: {ArtifactName: $name, Results: []}},
      metadata: {scanFinishedOn: "2026-12-15T02:13:36Z"}}}' | base64 -w0)
  printf '{"payloadType":"application/vnd.in-toto+json","payload":"%s","signatures":[]}\n' "$payload" > "$SB/envelope-${m#sha256:}.jsonl"
}

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/root" "$SB/bin" "$SB/out"
  cat > "$SB/root/catalogue-policy.yaml" <<EOF2
verification:
  issuer: https://token.actions.githubusercontent.com
  roles:
    releaser:
      identity: $BUILD_ID
      attests: [spdxjson, cyclonedx, vuln, openvex]
    re-attester:
      identity: $RESCAN_ID
      attests: [openvex, vuln]
EOF2
  printf 'ghcr.io/acme/dhc/grafana\t13.1.5-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$INDEX" "$M1" > "$SB/enum.tsv"
  printf 'ghcr.io/acme/dhc/grafana\t13.1.5-alpine3.23\t%s\tlinux/arm64\t%s\tsupported\n' "$INDEX" "$M2" >> "$SB/enum.tsv"
  printf '{"repository":"ghcr.io/acme/dhc/grafana","digest":"%s","failed":"scan report attestation","retries":3}\n' "$INDEX" > "$SB/record.jsonl"
  envelope "$M1"; envelope "$M2"
  # answers the re-attester's identity with the envelope of the manifest asked
  # for, when there is one; any other identity or reference finds nothing
  cat > "$SB/bin/cosign" <<'STUB'
#!/usr/bin/env bash
printf 'cosign %s\n' "$*" >> "${STUB_ARGV}"
[ "$1" = "verify-attestation" ] || { echo "stub: unexpected $1" >&2; exit 2; }
ref="${@: -1}"; id=""
while [ $# -gt 0 ]; do case "$1" in --certificate-identity) id="$2"; shift ;; esac; shift; done
hex="${ref##*@sha256:}"
case "$id" in
  *rescan.yml*)
    if [ -f "${STUB_DIR}/envelope-${hex}.jsonl" ]; then cat "${STUB_DIR}/envelope-${hex}.jsonl"; exit 0; fi ;;
esac
echo "Error: no matching attestations" >&2; exit 1
STUB
  chmod +x "$SB/bin/cosign"
  export STUB_ARGV="$SB/argv" STUB_DIR="$SB"; : > "$STUB_ARGV"
}
run() { PATH="$SB/bin:$PATH" READ_EARLIER_REPORTS_RETRY_DELAY=0 "$READ" "$SB/root" "$SB/enum.tsv" "$SB/record.jsonl" "$SB/out" 2>&1; }

# 1: a digest whose scan report attestation failed today: the report attested
#    earlier to each of its platform manifests is read through verification
#    with the role that attests vuln, and its bare predicate written per manifest
fresh
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "both manifests read: the run succeeds" || fail "rc=$rc" "$out"
for m in "$M1" "$M2"; do
  f="$SB/out/sha256-${m#sha256:}.vuln.json"
  jq -e --arg name "ghcr.io/acme/dhc/grafana@$m" \
       '.scanner.version == "0.77.0" and .scanner.result.ArtifactName == $name
        and (.metadata.scanFinishedOn | type == "string" and length > 0)' "$f" >/dev/null 2>&1 \
    && pass "the bare vuln predicate of ${m:0:13}... is written under its digest" || fail "output file for $m" "$(ls -A "$SB/out")" "$(cat "$f" 2>/dev/null)"
done
calls=$(grep -c . "$STUB_ARGV")
[ "$calls" -gt 0 ] && [ "$(grep -vc -e '--type vuln' "$STUB_ARGV")" -eq 0 ] && [ "$(grep -vc -e '--offline' "$STUB_ARGV")" -eq 0 ] \
  && pass "every verify-attestation call asks for --type vuln and --offline" || fail "cosign calls ($calls)" "$(cat "$STUB_ARGV")"
rm -rf "$SB"

# 2: no earlier report is read for a digest the lifecycle tool counts none
#    for, though each manifest carries a vuln attestation a read would find:
#    a supported digest whose OpenVEX attestation failed (its scan reports
#    were attested today), a supported digest re-attested today, and a
#    superseded digest whose scan report attestation failed (it holds no
#    issues). Each read would be a registry and Sigstore call for nothing.
fresh
D3="sha256:3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a3a"
D4="sha256:4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a4a"
D5="sha256:5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a"
M3="sha256:3333333333333333333333333333333333333333333333333333333333333333"
M4="sha256:4444444444444444444444444444444444444444444444444444444444444444"
M5="sha256:5555555555555555555555555555555555555555555555555555555555555555"
printf 'ghcr.io/acme/dhc/grafana\t13.1.5-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$D3" "$M3" > "$SB/enum.tsv"
printf 'ghcr.io/acme/dhc/grafana\t12.4.0-alpine3.23\t%s\tlinux/amd64\t%s\tsupported\n' "$D4" "$M4" >> "$SB/enum.tsv"
printf 'ghcr.io/acme/dhc/grafana\t13.1.2-alpine3.23\t%s\tlinux/amd64\t%s\tsuperseded\n' "$D5" "$M5" >> "$SB/enum.tsv"
printf '{"repository":"ghcr.io/acme/dhc/grafana","digest":"%s","failed":"openvex attestation","retries":3}\n' "$D3" > "$SB/record.jsonl"
printf '{"repository":"ghcr.io/acme/dhc/grafana","digest":"%s","reattested":true,"retries":0}\n' "$D4" >> "$SB/record.jsonl"
printf '{"repository":"ghcr.io/acme/dhc/grafana","digest":"%s","failed":"scan report attestation","retries":3}\n' "$D5" >> "$SB/record.jsonl"
envelope "$M3"; envelope "$M4"; envelope "$M5"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "nothing to read: the run succeeds" || fail "rc=$rc" "$out"
not_read() {
  local m="$1" what="$2"
  [ ! -e "$SB/out/sha256-${m#sha256:}.vuln.json" ] && ! grep -q -e "@$m" "$STUB_ARGV" \
    && pass "$what is not read" \
    || fail "$what (${m:0:13}...) is read" "$(grep -e "@$m" "$STUB_ARGV")" "$(ls -A "$SB/out")"
}
not_read "$M3" "a supported digest whose OpenVEX attestation failed"
not_read "$M4" "a supported digest re-attested today"
not_read "$M5" "a superseded digest whose scan report attestation failed"
files=$(find "$SB/out" -name '*.vuln.json')
[ -z "$files" ] && ! grep -q -e 'verify-attestation' "$STUB_ARGV" \
  && pass "no verify-attestation call is made and no .vuln.json is written" \
  || fail "reads made" "$(cat "$STUB_ARGV")" "$files"
rm -rf "$SB"

# 3: a manifest no identity verifies an earlier scan report for, after the
#    retries, is named in a warning with cosign's last error line and gets no
#    file; the other manifest is still read and the run succeeds (a missing
#    earlier report is not a failure of the read: the lifecycle tool keeps the
#    closes it would have counted for that manifest)
fresh
rm -f "$SB/envelope-${M2#sha256:}.jsonl"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "a manifest without an earlier report: the run succeeds" || fail "rc=$rc" "$out"
jq -e --arg name "ghcr.io/acme/dhc/grafana@$M1" '.scanner.result.ArtifactName == $name' \
     "$SB/out/sha256-${M1#sha256:}.vuln.json" >/dev/null 2>&1 \
  && pass "the other manifest's earlier report is still read" || fail "output file for $M1" "$(ls -A "$SB/out")" "$out"
[ ! -e "$SB/out/sha256-${M2#sha256:}.vuln.json" ] \
  && pass "no file for a manifest without a verifiable earlier report" || fail "invented report for $M2" "$(ls -A "$SB/out")"
grep -E '^::warning::read-earlier-reports:' <<<"$out" | grep -F -e "$M2" | grep -qF -e 'no matching attestations' \
  && pass "the miss is named with cosign's last line" || fail "warning" "$out"
rm -rf "$SB"

# 4: a supported digest the day's re-attestation skipped, since it was not
#    scanned completely (reattest.sh writes a "skipped" line, no failure): none
#    of its scan reports was attested today, so the report attested earlier to
#    each of its platform manifests is read through verification as for a
#    failed one, and its bare predicate written per manifest (FR-4b, slice 1.8c)
fresh
printf '{"repository":"ghcr.io/acme/dhc/grafana","digest":"%s","skipped":"no scan report today for linux/arm64","openvex_before":{"index":{"openvex":1}}}\n' "$INDEX" > "$SB/record.jsonl"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "a skipped digest: the run succeeds" || fail "skipped digest: rc=$rc" "$out"
for m in "$M1" "$M2"; do
  f="$SB/out/sha256-${m#sha256:}.vuln.json"
  jq -e --arg name "ghcr.io/acme/dhc/grafana@$m" \
       '.scanner.version == "0.77.0" and .scanner.result.ArtifactName == $name
        and (.metadata.scanFinishedOn | type == "string" and length > 0)' "$f" >/dev/null 2>&1 \
    && pass "a skipped digest: the bare vuln predicate of ${m:0:13}... is written under its digest" \
    || fail "skipped digest: output file for $m" "$(ls -A "$SB/out")" "$(cat "$f" 2>/dev/null)" "$out"
done
calls=$(grep -c . "$STUB_ARGV")
[ "$calls" -gt 0 ] && [ "$(grep -vc -e '--type vuln' "$STUB_ARGV")" -eq 0 ] && [ "$(grep -vc -e '--offline' "$STUB_ARGV")" -eq 0 ] \
  && pass "a skipped digest: every verify-attestation call asks for --type vuln and --offline" \
  || fail "skipped digest: cosign calls ($calls)" "$(cat "$STUB_ARGV")"
rm -rf "$SB"

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all read-earlier-reports tests passed"
