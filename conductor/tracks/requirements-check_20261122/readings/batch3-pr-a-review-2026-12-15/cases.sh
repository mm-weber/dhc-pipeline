#!/usr/bin/env bash
# Real scan-image.sh (tree given as $1) against real Trivy 0.77.0 offline (bin/trivy wrapper).
set -u
RV=/workspace/tmp/dhc-lows-batch3-a-20261215/review
TREE=$1; shift
CVE=CVE-2022-28346; OTHER=CVE-2021-31542
PKGPATH=usr/lib/python3/site-packages/Django-3.2.0.dist-info/METADATA
cd "$TREE"
mkdir -p hack
reset() { rm -rf trivy.yaml other.yaml .trivyignore .trivyignore.yaml hack/ign hack/ign.yaml policy.rego triage/accepted-risk/probe.yaml vexp out.json vex-env.json; mkdir -p vexp; }
exc() { # exceptions file for definition probe covering $1
  cat > triage/accepted-risk/probe.yaml <<YAML
vulnerabilities:
  - id: $1
    purls: ["pkg:pypi/django"]
    paths: ["$PKGPATH"]
    treatment: accept
    owner: probe
    ref: "LOG.md#probe"
    blocked: "probe"
    statement: "accept: probe statement"
    decided_at: 2026-12-15
    expired_at: 2027-01-30
YAML
}
vexdoc() { # OpenVEX not_affected for $1 on the probe image, written to $2
  cat > "$2" <<JSON
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"https://example/vex-probe","author":"probe","timestamp":"2026-12-15T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"$1"},"products":[{"@id":"pkg:pypi/django@3.2.0"}],"status":"not_affected","justification":"vulnerable_code_not_in_execute_path"}]}
JSON
}
report() { # label rc
  local f=out.json
  if [ ! -s "$f" ]; then printf '%-70s rc=%s NO REPORT\n' "$1" "$2"; return; fi
  printf '%-70s rc=%s %s shown=%s %s shown=%s total=%s suppressed=[%s]\n' "$1" "$2" $CVE \
    "$(jq --arg c $CVE '[.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID==$c)] | length' $f)" $OTHER \
    "$(jq --arg c $OTHER '[.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID==$c)] | length' $f)" \
    "$(jq '[.Results[]?.Vulnerabilities[]?] | length' $f)" \
    "$(jq -r '[.Results[]?.ExperimentalModifiedFindings[]? | .Finding.VulnerabilityID + " " + .Status + " by " + .Source + " (" + (.Statement//"") + ")"] | join("; ")' $f)"
}
scan() { # label, then env assignments, then -- then extra scan-image args
  local label=$1; shift; local envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
  local rc=0
  env "${envs[@]}" PATH="$RV/bin:$PATH" scripts/scan-image.sh probe/x probe vexp out.json "$@" > "$RV/last.log" 2>&1 || rc=$?
  report "$label" "$rc"
}
"$@"
