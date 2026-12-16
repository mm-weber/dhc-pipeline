#!/usr/bin/env bash
# Probe: trivy convert (cosign-vuln) on Trivy 0.77.0 offline: which flags it takes, which settings change its output.
set -u
M=$1
cd "$M/w" || exit 2
rm -f trivy.yaml .trivyignore hack/ign policy.rego report.json
docker run --rm --network none -u "$(id -u):$(id -g)" -v "$M/cache:/cache" -v "$M/w:/w" -w /w ghcr.io/aquasecurity/trivy:0.77.0 \
  fs --cache-dir /cache --skip-db-update --skip-java-db-update --offline-scan --scanners vuln --severity CRITICAL,HIGH \
  --show-suppressed --format json --output /w/report.json --exit-code 0 --no-progress /w/target >/dev/null 2>&1
echo "report: $(jq '[.Results[]?.Vulnerabilities[]?] | length' report.json) findings"
CVE=CVE-2022-28346
printf '%s\n' "$CVE" > hack/ign
printf 'package trivy\n\nimport rego.v1\n\ndefault ignore := false\n\nignore if {\n\tinput.VulnerabilityID == "%s"\n}\n' "$CVE" > policy.rego
cv() { # label, env..., --, flags...
  local label=$1; shift; local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  rm -f out.json
  docker run --rm --network none -u "$(id -u):$(id -g)" -v "$M/cache:/cache" -v "$M/w:/w" -w /w "${envs[@]}" ghcr.io/aquasecurity/trivy:0.77.0 \
    convert --cache-dir /cache --format cosign-vuln --output /w/out.json "$@" /w/report.json >log.txt 2>&1
  local rc=$?
  printf '%-62s rc=%s records=%s cve=%s %s\n' "$label" "$rc" "$(jq '[.scanner.result.Results[]?.Vulnerabilities[]?] | length' out.json 2>/dev/null)" "$(jq --arg c $CVE '[.scanner.result.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID==$c)] | length' out.json 2>/dev/null)" "$(grep -o -E 'unknown flag[^"]*|FATAL.*' log.txt | head -1 | cut -c1-90)"
}
cv "A control" --
cv "B flags accepted: --config '' --ignorefile '' --ignore-policy '' --severity" -- --config '' --ignorefile '' --ignore-policy '' --severity CRITICAL,HIGH
printf 'severity: [CRITICAL]\n' > trivy.yaml
cv "C trivy.yaml severity CRITICAL" --
cv "C2 same, --config ''" -- --config ''
printf 'ignorefile: hack/ign\n' > trivy.yaml
cv "D trivy.yaml ignorefile:" --
rm trivy.yaml; cp hack/ign .trivyignore
cv "E .trivyignore" --
rm .trivyignore
cv "F TRIVY_IGNOREFILE" -e TRIVY_IGNOREFILE=hack/ign --
cv "F2 TRIVY_IGNOREFILE, --ignorefile ''" -e TRIVY_IGNOREFILE=hack/ign -- --ignorefile ''
cv "G TRIVY_IGNORE_POLICY" -e TRIVY_IGNORE_POLICY=policy.rego --
cv "G2 TRIVY_IGNORE_POLICY, --ignore-policy ''" -e TRIVY_IGNORE_POLICY=policy.rego -- --ignore-policy ''
cv "H TRIVY_SEVERITY=CRITICAL" -e TRIVY_SEVERITY=CRITICAL --
cv "H2 TRIVY_SEVERITY=CRITICAL, --severity CRITICAL,HIGH" -e TRIVY_SEVERITY=CRITICAL -- --severity CRITICAL,HIGH
cv "I TRIVY_IGNORE_STATUS=fixed" -e TRIVY_IGNORE_STATUS=fixed --
rm -f hack/ign policy.rego
