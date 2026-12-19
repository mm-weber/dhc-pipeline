#!/usr/bin/env bash
# drill.sh <drill-dir> <worktree> <status-issue.json>
#
# The issue lifecycle replayed on the catalogue's live attested data, three
# ways (track per-digest-lifecycle_20261218, FR-6, slice 1.6). Read only:
# nothing is attested, no issue is touched. The devcontainer cannot reach
# Sigstore's TUF mirror, so a cosign wrapper hands every verify-attestation
# the trusted root read through GitHub (<drill-dir>/trusted_root.json);
# everything else is the code of the worktree, run as the workflow runs it.
#   A  every supported digest attested today
#   B  grafana's supported digest failed at "scan report attestation", its
#      earlier attested reports read by scripts/read-earlier-reports.sh
#   C  as B, without the earlier reports
# Drill modification, the one: in the drill's copy of the issue list, #460
# (CVE-2026-137181, closed 2026-12-11) is set open, so that one close stands
# to be decided; every other issue is as GitHub lists it.
set -euo pipefail
D="${1:?drill dir}"; W="${2:?worktree}"; STATUS="${3:?status issue json}"
mkdir -p "$D/bin" "$D/trivy" "$D/earlier-none" "$D/out"
cat > "$D/bin/cosign" <<EOF
#!/usr/bin/env bash
if [ "\$1" = verify-attestation ]; then shift; exec /usr/local/bin/cosign verify-attestation --trusted-root "$D/trusted_root.json" "\$@"; fi
exec /usr/local/bin/cosign "\$@"
EOF
chmod +x "$D/bin/cosign"

ISSUER=$(python3 -c 'import sys,yaml; print(yaml.safe_load(open(sys.argv[1]))["verification"]["issuer"])' "$W/catalogue-policy.yaml")
mapfile -t IDS < <(python3 -c 'import sys,yaml
for r in yaml.safe_load(open(sys.argv[1]))["verification"]["roles"].values():
    if "vuln" in (r.get("attests") or []): print(r["identity"])' "$W/catalogue-policy.yaml")

# the enumeration of the supported set: the status data's digests and
# platforms, each platform's manifest read from the image index
python3 -I - "$STATUS" > "$D/supported.tsv" <<'PY'
import json, re, sys
d = json.loads(re.findall(r'```json\n(.*?)```', json.load(open(sys.argv[1]))['body'], re.S)[0])
for r in d['repositories']:
    for g in r['digests']:
        print(r['repository'], g['digest'], ','.join(g['tags']), ','.join(g['platforms']), sep='\t')
PY
: > "$D/enumeration.tsv"
while IFS=$'\t' read -r repo digest tags platforms; do
  name=${repo#ghcr.io/}
  tok=$(curl -s --resolve ghcr.io:443:140.82.121.33 "https://ghcr.io/token?scope=repository:${name}:pull" | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["token"])')
  curl -s --resolve ghcr.io:443:140.82.121.33 -H "Authorization: Bearer $tok" -H 'Accept: application/vnd.oci.image.index.v1+json' \
    "https://ghcr.io/v2/${name}/manifests/${digest}" > "$D/index.json"
  python3 -I - "$D/index.json" "$repo" "$digest" "$tags" "$platforms" >> "$D/enumeration.tsv" <<'PY'
import json, sys
idx, repo, digest, tags, plats = json.load(open(sys.argv[1])), sys.argv[2], sys.argv[3], sys.argv[4].split(','), sys.argv[5].split(',')
for m in idx.get('manifests', []):
    p = m.get('platform', {}); plat = f"{p.get('os')}/{p.get('architecture')}"
    if plat in plats:
        for t in tags:
            print(repo, t, digest, plat, m['digest'], 'supported', sep='\t')
PY
done < "$D/supported.tsv"

# the day's reports: each supported manifest's scan report as attested now,
# read through verification (the drill's stand-in for the day's scan)
first=""
while IFS=$'\t' read -r repo _ digest plat manifest _; do
  short=${repo##*/}; hex=${digest#sha256:}; f="$D/trivy/${short}__${hex:0:12}__${plat/\//-}.json"
  [ -s "$f" ] && continue
  for id in "${IDS[@]}"; do
    if PATH="$D/bin:$PATH" cosign verify-attestation --type vuln --offline --certificate-oidc-issuer "$ISSUER" --certificate-identity "$id" "${repo}@${manifest}" </dev/null 2>/dev/null \
        | jq -cn 'first(inputs | .payload | @base64d | fromjson | select(.predicateType == "https://cosign.sigstore.dev/attestation/vuln/v1") | .predicate)' > "$f.pred" \
        && [ -s "$f.pred" ]; then
      jq '.scanner.result' "$f.pred" > "$f"; [ -n "$first" ] || first="$f.pred"; break
    fi
  done
  [ -s "$f" ] || { echo "drill: no attested scan report read for ${repo}@${manifest}" >&2; exit 1; }
done < "$D/enumeration.tsv"
jq '{Version: .scanner.version, VulnerabilityDB: {UpdatedAt: .scanner.db.version}}' "$first" > "$D/scanner.json"

PATH="$D/bin:$PATH" FETCH_SBOMS_RETRY_DELAY=0 "$W/scripts/fetch-sboms.sh" "$W" "$D/enumeration.tsv" "$D/sbom" > "$D/out/fetch-sboms.log" 2>&1
"$W/scripts/triage-policy.sh" "$W" resolved-labels > "$D/labels.json"
APERTURE=$("$W/scripts/triage-policy.sh" "$W" aperture)

# the issue list as the workflow takes it, and the drill's one modification
gh issue list --repo mm-weber/dhc-pipeline --state all --label cve --limit 2000 --json number,state,body,labels,createdAt > "$D/issues.json"
jq 'map(if .number == 460 then .state = "OPEN" else . end)' "$D/issues.json" > "$D/issues-drill.json"

# the records: A every supported digest attested; B grafana's failed at its scan reports
cut -f1,3 "$D/enumeration.tsv" | sort -u > "$D/digests.tsv"
jq -Rc 'split("\t") | {repository: .[0], digest: .[1], reattested: false, retries: 0}' "$D/digests.tsv" > "$D/record-A.jsonl"
jq -Rc 'split("\t") | if (.[0] | endswith("/grafana")) then {repository: .[0], digest: .[1], failed: "scan report attestation", retries: 3} else {repository: .[0], digest: .[1], reattested: false, retries: 0} end' "$D/digests.tsv" > "$D/record-B.jsonl"
PATH="$D/bin:$PATH" READ_EARLIER_REPORTS_RETRY_DELAY=0 "$W/scripts/read-earlier-reports.sh" "$W" "$D/enumeration.tsv" "$D/record-B.jsonl" "$D/earlier" > "$D/out/read-earlier-reports.log" 2>&1

go -C "$W/triage/rescan" build -o "$D/rescan-lifecycle" ./cmd/rescan-lifecycle
run() { # <name> <record> <earlier dir or empty>
  local args=(--enumeration "$D/enumeration.tsv" --reports "$D/trivy" --sboms "$D/sbom" --issues "$D/issues-drill.json"
              --scanner "$D/scanner.json" --vex-dir "$W/triage/vex" --labels "$D/labels.json" --aperture "$APERTURE"
              --reattest-record "$2" --out "$D/out/actions-$1.json")
  [ -n "$3" ] && args+=(--earlier "$3")
  "$D/rescan-lifecycle" "${args[@]}" > "$D/out/run-$1.log" 2>&1
}
run A "$D/record-A.jsonl" "$D/earlier-none"
run B "$D/record-B.jsonl" "$D/earlier"
run C "$D/record-B.jsonl" ""
for v in A B C; do
  jq -c --arg v "$v" '{run: $v, close: [.close[] | {number: .number, label: .label}], reopen: [.reopen[].number], kept: [.kept[].number], held: [.held[] | {number: .number, reason: .reason}]}' "$D/out/actions-$v.json"
done | tee "$D/out/summary.jsonl"
