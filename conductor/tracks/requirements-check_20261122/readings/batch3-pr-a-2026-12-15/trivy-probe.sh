#!/usr/bin/env bash
# Probe: which of Trivy 0.77.0's own inputs can still hide a finding.
# Runs the official image offline; prints where the chosen CVE lands.
set -u
M=$1; CVE=${2:-}
run() { # $1 label, rest: env assignments (-e X=Y ...) then -- trivy flags
  local label=$1; shift; local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  rm -f "$M/w/out.json"
  docker run --rm --network none -u "$(id -u):$(id -g)" -v "$M/cache:/cache" -v "$M/w:/w" -w /w "${envs[@]}" \
    ghcr.io/aquasecurity/trivy:0.77.0 fs --cache-dir /cache --skip-db-update --skip-java-db-update --offline-scan \
    --scanners vuln --severity CRITICAL,HIGH --show-suppressed --format json --output /w/out.json --exit-code 0 --no-progress "$@" /w/target >"$M/w/log.txt" 2>&1
  local rc=$?
  if [ -z "$CVE" ]; then jq -r '[.Results[]?.Vulnerabilities[]?.VulnerabilityID] | unique | .[:8] | join(" ")' "$M/w/out.json"; return; fi
  local shown sup
  shown=$(jq --arg c "$CVE" '[.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID==$c)] | length' "$M/w/out.json" 2>/dev/null)
  sup=$(jq -r --arg c "$CVE" '[.Results[]?.ExperimentalModifiedFindings[]? | select(.Finding.VulnerabilityID==$c) | .Status + " by " + .Source] | join("; ")' "$M/w/out.json" 2>/dev/null)
  printf '%-58s rc=%s shown=%s suppressed=[%s] %s\n' "$label" "$rc" "${shown:-?}" "$sup" "$(grep -o -E 'Loaded file_path=[^ ]+|config file[^"]*|FATAL.*' "$M/w/log.txt" | head -1)"
}
cd "$M/w"
rm -f trivy.yaml other.yaml .trivyignore hack/ign policy.rego
if [ -z "$CVE" ]; then run "baseline" --; exit; fi
printf '%s\n' "$CVE" > hack/ign
printf 'package trivy\n\nimport rego.v1\n\ndefault ignore := false\n\nignore if {\n\tinput.VulnerabilityID == "%s"\n}\n' "$CVE" > policy.rego
run "A baseline" --
printf 'ignorefile: hack/ign\n' > trivy.yaml
run "B trivy.yaml ignorefile:, no flag" --
run "C trivy.yaml ignorefile:, --config ''" -- --config ''
run "C2 trivy.yaml ignorefile:, --config '' --ignorefile ''" -- --config '' --ignorefile ''
rm trivy.yaml; printf 'ignorefile: hack/ign\n' > other.yaml
run "D TRIVY_CONFIG=other.yaml, no flag" -e TRIVY_CONFIG=other.yaml --
run "D2 TRIVY_CONFIG=other.yaml, --config ''" -e TRIVY_CONFIG=other.yaml -- --config ''
run "E TRIVY_IGNOREFILE=hack/ign, no flag" -e TRIVY_IGNOREFILE=hack/ign --
run "E2 TRIVY_IGNOREFILE=hack/ign, --ignorefile ''" -e TRIVY_IGNOREFILE=hack/ign -- --ignorefile ''
cp hack/ign .trivyignore
run "F .trivyignore, no flag" --
run "F2 .trivyignore, --ignorefile ''" -- --ignorefile ''
rm .trivyignore
run "G TRIVY_IGNORE_POLICY, --config '' --ignorefile ''" -e TRIVY_IGNORE_POLICY=policy.rego -- --config '' --ignorefile ''
run "G2 TRIVY_IGNORE_POLICY, + --ignore-policy ''" -e TRIVY_IGNORE_POLICY=policy.rego -- --config '' --ignorefile '' --ignore-policy ''
run "G3 --ignore-policy policy.rego (control)" -- --config '' --ignorefile '' --ignore-policy policy.rego
printf 'vulnerability:\n  ignore-policy: policy.rego\n' > trivy.yaml
run "H trivy.yaml ignore-policy:, no flag" --
run "H2 trivy.yaml ignore-policy:, --config ''" -- --config ''
rm -f trivy.yaml other.yaml
