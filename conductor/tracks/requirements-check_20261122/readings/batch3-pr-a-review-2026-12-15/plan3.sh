#!/usr/bin/env bash
RV=/workspace/tmp/dhc-lows-batch3-a-20261215/review; T=$1
source "$RV/cases.sh" "$T" true
mkdir -p tmpd
vc() {
  local label=$1; shift; local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  rm -f out.jsonl; local rc=0
  env "${envs[@]}" TMPDIR="$T/tmpd" PATH="$RV/bin:$PATH" scripts/vex-consumer.sh trivy out.jsonl --root . --scan probe/x "$@" > "$RV/last-vc.log" 2>&1 || rc=$?
  printf "%-62s rc=%s 28346=%s 31542=%s rows=%s | %s\n" "$label" "$rc" \
    "$(jq -r -c 'select(.vulnerability=="CVE-2022-28346") | [.suppressed,.by,.status]' out.jsonl 2>/dev/null | head -1)" \
    "$(jq -r -c 'select(.vulnerability=="CVE-2021-31542") | [.suppressed,.by,.status]' out.jsonl 2>/dev/null | head -1)" \
    "$(wc -l < out.jsonl 2>/dev/null)" "$(tail -1 "$RV/last-vc.log")"
}
POL='package trivy\n\nimport rego.v1\n\ndefault ignore := false\n\nignore if {\n\tinput.VulnerabilityID == "CVE-2022-28346"\n}\n'
reset; vc "VA baseline, empty vex dir" -- --vex-dir vexp
reset; vexdoc CVE-2021-31542 vexp/a.json; vc "VB vex doc for OTHER" -- --vex-dir vexp
reset; exc CVE-2022-28346; vc "VC exceptions file exists (consumer must ignore it)" -- --vex-dir vexp
reset; printf "%s\n" CVE-2022-28346 > hack/ign; printf "ignorefile: hack/ign\n" > trivy.yaml; vc "VD trivy.yaml ignorefile:" -- --vex-dir vexp
reset; printf "%s\n" CVE-2022-28346 > .trivyignore; vc "VE .trivyignore" -- --vex-dir vexp
reset; printf "%s\n" CVE-2022-28346 > hack/ign; printf "ignorefile: hack/ign\n" > other.yaml; vc "VF TRIVY_CONFIG" TRIVY_CONFIG=other.yaml -- --vex-dir vexp
reset; printf "%s\n" CVE-2022-28346 > hack/ign; vc "VG TRIVY_IGNOREFILE" TRIVY_IGNOREFILE=hack/ign -- --vex-dir vexp
reset; printf "$POL" > policy.rego; vc "VH TRIVY_IGNORE_POLICY" TRIVY_IGNORE_POLICY=policy.rego -- --vex-dir vexp
reset; vexdoc CVE-2022-28346 vex-env.json; vc "VI TRIVY_VEX, empty vex dir" TRIVY_VEX=vex-env.json -- --vex-dir vexp
reset; vc "VJ --vex-oci offline (no registry)" -- --vex-oci
