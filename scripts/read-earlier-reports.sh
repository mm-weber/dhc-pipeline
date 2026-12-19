#!/usr/bin/env bash
# read-earlier-reports.sh <root> <enumeration.tsv> <reattest.jsonl> <out-dir>
#
# The scan report attested earlier to each platform manifest of a supported
# digest whose scan reports were not attested today (track
# per-digest-lifecycle_20261218, FR-3, FR-4b). The day's record
# (<reattest.jsonl>) names each digest whose re-attestation failed with the
# step that failed, and each digest it skipped since it was not scanned
# completely (a "skipped" line); a skip, or a failure at "definition
# unreadable" or "scan report attestation", leaves the day's scan reports
# unattested, and only a digest the enumeration lists as supported holds
# issues. An OpenVEX failure (the four other steps) comes after
# the day's scan reports were attested, and a superseded digest holds none, so
# neither is read. For the digests read the lifecycle tool counts the latest
# attested report where it agrees with the day's scan, so that report is read
# here, only through
# `cosign verify-attestation --type vuln --offline` against the role
# identities catalogue-policy.yaml admits for vuln (Req 6.58). `--offline`
# keeps cosign from asking the transparency log, whose outage is the reason a
# digest fails: the attestation's own bundle is enough to verify it (measured
# 2026-12-18, data/per-digest-lifecycle-2026-12-18.md, last section). The
# re-attestation attests the report to each platform manifest, so that is
# where it is read. Output: <out-dir>/sha256-<manifest hex>.vuln.json, the
# bare vuln predicate (https://cosign.sigstore.dev/attestation/vuln/v1). A
# verify that fails is tried again, up to three attempts,
# READ_EARLIER_REPORTS_RETRY_DELAY seconds apart (default 10; the tests set 0).
# A manifest no identity verifies a report for after the retries gets no file
# and a ::warning:: naming it with cosign's last error line; the run goes on
# and exits 0, since a missing earlier report is no failure of the read: the
# lifecycle tool keeps the closes it would have counted for that manifest.
set -uo pipefail
ROOT="${1:?usage: read-earlier-reports.sh <root> <enumeration.tsv> <reattest.jsonl> <out-dir>}"
TSV="${2:?usage: read-earlier-reports.sh <root> <enumeration.tsv> <reattest.jsonl> <out-dir>}"
RECORD="${3:?usage: read-earlier-reports.sh <root> <enumeration.tsv> <reattest.jsonl> <out-dir>}"
OUT="${4:?usage: read-earlier-reports.sh <root> <enumeration.tsv> <reattest.jsonl> <out-dir>}"
[ -f "$TSV" ] || { echo "::error::read-earlier-reports: enumeration '$TSV' does not exist" >&2; exit 2; }
[ -f "$RECORD" ] || { echo "::error::read-earlier-reports: re-attestation record '$RECORD' does not exist" >&2; exit 2; }
[ -f "$ROOT/catalogue-policy.yaml" ] || { echo "::error::read-earlier-reports: no catalogue-policy.yaml under '$ROOT'" >&2; exit 2; }

ISSUER=$(python3 -c 'import sys,yaml; print((yaml.safe_load(open(sys.argv[1])) or {}).get("verification",{}).get("issuer",""))' "$ROOT/catalogue-policy.yaml")
mapfile -t IDS < <(python3 - "$ROOT/catalogue-policy.yaml" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])) or {}
for role in ((doc.get("verification") or {}).get("roles") or {}).values():
    if "vuln" in (role.get("attests") or []) and role.get("identity"):
        print(role["identity"])
PY
)
[ -n "$ISSUER" ] && [ "${#IDS[@]}" -gt 0 ] || { echo "::error::read-earlier-reports: catalogue-policy.yaml names no issuer or no role that attests vuln (Req 6.58)" >&2; exit 2; }
mkdir -p "$OUT"

# the digests the record names as skipped, or as failed at a step that leaves
# the day's scan reports unattested, as <repository>@<digest>
declare -A failed=()
while IFS=$'\t' read -r repo digest; do
  [ -n "$repo" ] && failed["${repo}@${digest}"]=1
done < <(jq -r 'select(.skipped or .failed == "definition unreadable" or .failed == "scan report attestation") | [.repository, .digest] | @tsv' "$RECORD")

declare -A seen=()
# shellcheck disable=SC2034  # tag is the enumeration's column, unused here
while IFS=$'\t' read -r repo tag digest platform manifest status; do
  [ -n "$repo" ] && [ "$status" = supported ] && [ -n "${failed[${repo}@${digest}]:-}" ] || continue
  ref="${repo}@${manifest}"
  [ -n "${seen[$ref]:-}" ] && continue
  seen[$ref]=1
  out="$OUT/sha256-${manifest#sha256:}.vuln.json"
  ok=false; why=""
  for attempt in 1 2 3; do
    for id in "${IDS[@]}"; do
      # stdin is the enumeration here; a tool that read it would eat the rows
      if cosign verify-attestation --type vuln --offline --certificate-oidc-issuer "$ISSUER" --certificate-identity "$id" "$ref" </dev/null 2>"$OUT/.err" \
           | jq -cn 'first(inputs | .payload | @base64d | fromjson
                           | select(.predicateType == "https://cosign.sigstore.dev/attestation/vuln/v1")
                           | .predicate)' > "$out.tmp" 2>/dev/null \
         && [ -s "$out.tmp" ]; then
        mv "$out.tmp" "$out"; ok=true; break 2
      fi
      why=$(tail -n 1 "$OUT/.err" 2>/dev/null || true)
    done
    [ "$attempt" -lt 3 ] && sleep "${READ_EARLIER_REPORTS_RETRY_DELAY:-10}"
  done
  rm -f "$out.tmp" "$OUT/.err"
  if [ "$ok" = true ]; then
    echo "read-earlier-reports: ${ref} (${platform}): earlier scan report read through verification"
  else
    echo "::warning::read-earlier-reports: no verifiable earlier scan report on ${ref} (${platform})${why:+: ${why}}; the lifecycle tool keeps the closes it would have counted for it"
  fi
done < "$TSV"
exit 0
