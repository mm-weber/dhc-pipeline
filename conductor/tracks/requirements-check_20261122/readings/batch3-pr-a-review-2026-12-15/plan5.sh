#!/usr/bin/env bash
RV=/workspace/tmp/dhc-lows-batch3-a-20261215/review; T=$1
source "$RV/cases.sh" "$T" true
reset; scan "base scan for convert" --; cp out.json scan-base.json
cv() { local label=$1 fmt=$2; shift 2; local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  rm -f conv.json; local rc=0
  env "${envs[@]}" PATH="$RV/bin:$PATH" trivy convert --format "$fmt" --output conv.json "$@" scan-base.json > "$RV/last-cv.log" 2>&1 || rc=$?
  printf "%-58s rc=%s CVE-2022-28346 occurrences in output=%s\n" "$label" "$rc" "$(grep -o CVE-2022-28346 conv.json 2>/dev/null | wc -l)"; [ "$rc" = 0 ] || tail -2 "$RV/last-cv.log"; }
POL='package trivy\n\nimport rego.v1\n\ndefault ignore := false\n\nignore if {\n\tinput.VulnerabilityID == "CVE-2022-28346"\n}\n'
for fmt in cosign-vuln cyclonedx; do
  rm -f trivy.yaml .trivyignore other.yaml policy.rego hack/ign
  cv "$fmt: plain (control)" $fmt --
  printf "%s\n" CVE-2022-28346 > hack/ign; printf "ignorefile: hack/ign\n" > trivy.yaml
  cv "$fmt: trivy.yaml ignorefile: in cwd" $fmt --
  cv "$fmt: same, with --config '' --ignorefile ''" $fmt -- --config "" --ignorefile ""
  rm -f trivy.yaml
  cv "$fmt: TRIVY_IGNOREFILE=hack/ign" $fmt TRIVY_IGNOREFILE=hack/ign --
  printf "$POL" > policy.rego
  cv "$fmt: TRIVY_IGNORE_POLICY=policy.rego" $fmt TRIVY_IGNORE_POLICY=policy.rego --
  rm -f policy.rego hack/ign
done
rm -f conv.json scan-base.json; reset
