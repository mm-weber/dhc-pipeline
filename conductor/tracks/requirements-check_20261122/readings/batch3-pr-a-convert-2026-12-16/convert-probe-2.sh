#!/usr/bin/env bash
# Probe 2 (2026-12-16): trivy convert --format cosign-vuln with the four flags against each stray input
# and against all of them at once; same report and database as convert-probe.sh.
set -u
M=$1
cd "$M/w" || exit 2
rm -f trivy.yaml .trivyignore hack/ign policy.rego
[ -s report.json ] || { echo "no report.json: run convert-probe.sh first"; exit 2; }
CVE=CVE-2022-28346
printf '%s\n' "$CVE" > hack/ign
printf 'package trivy\n\nimport rego.v1\n\ndefault ignore := false\n\nignore if {\n\tinput.VulnerabilityID == "%s"\n}\n' "$CVE" > policy.rego
F=(--config '' --ignorefile '' --ignore-policy '' --severity CRITICAL,HIGH)
cv() { local label=$1; shift; local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  rm -f out.json
  docker run --rm --network none -u "$(id -u):$(id -g)" -v "$M/cache:/cache" -v "$M/w:/w" -w /w "${envs[@]}" ghcr.io/aquasecurity/trivy:0.77.0 \
    convert --cache-dir /cache --format cosign-vuln --output /w/out.json "$@" /w/report.json >log.txt 2>&1
  printf '%-66s rc=%s records=%s cve=%s\n' "$label" "$?" "$(jq '[.scanner.result.Results[]?.Vulnerabilities[]?] | length' out.json 2>/dev/null)" "$(jq --arg c $CVE '[.scanner.result.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID==$c)] | length' out.json 2>/dev/null)"
}
for mode in plain flags; do
  if [ $mode = flags ]; then fl=("${F[@]}"); else fl=(); fi
  printf 'severity: [CRITICAL]\n' > trivy.yaml; cv "$mode: trivy.yaml severity CRITICAL" -- "${fl[@]}"; rm trivy.yaml
  printf 'ignorefile: hack/ign\n' > trivy.yaml; cv "$mode: trivy.yaml ignorefile:" -- "${fl[@]}"; rm trivy.yaml
  printf 'ignore-policy: policy.rego\n' > trivy.yaml; cv "$mode: trivy.yaml ignore-policy:" -- "${fl[@]}"; rm trivy.yaml
  cp hack/ign .trivyignore; cv "$mode: .trivyignore" -- "${fl[@]}"; rm .trivyignore
  cv "$mode: TRIVY_IGNOREFILE" -e TRIVY_IGNOREFILE=hack/ign -- "${fl[@]}"
  cv "$mode: TRIVY_IGNORE_POLICY" -e TRIVY_IGNORE_POLICY=policy.rego -- "${fl[@]}"
  cv "$mode: TRIVY_SEVERITY=CRITICAL" -e TRIVY_SEVERITY=CRITICAL -- "${fl[@]}"
  printf 'severity: [CRITICAL]\nignorefile: hack/ign\n' > trivy.yaml; cp hack/ign .trivyignore
  cv "$mode: all at once (trivy.yaml, .trivyignore, the three variables)" -e TRIVY_IGNOREFILE=hack/ign -e TRIVY_IGNORE_POLICY=policy.rego -e TRIVY_SEVERITY=CRITICAL -- "${fl[@]}"
  rm -f trivy.yaml .trivyignore
done
rm -f hack/ign policy.rego
