#!/usr/bin/env bash
# One case: env assignments, then --, then nothing. Runs HEAD's scripts/scan-image.sh (git archive copy) with the probe trivy.
W=/workspace/tmp/dhc-lows-batch3-a-20261215/review2
T=$W/mut/base
label=$1; shift; envs=(); while [ "$1" != -- ]; do envs+=("$1"); shift; done; shift
cd "$T" && rm -rf vexp out.json && mkdir -p vexp
rc=0
/usr/bin/env "${envs[@]}" PATH="$W/bin:$PATH" scripts/scan-image.sh probe/x probe vexp out.json "$@" > "$W/last.log" 2>&1 || rc=$?
if [ -s out.json ]; then
  printf '%-62s rc=%s total=%s CVE-2022-28346 shown=%s\n' "$label" "$rc" "$(jq '[.Results[]?.Vulnerabilities[]?] | length' out.json)" "$(jq '[.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID=="CVE-2022-28346")] | length' out.json)"
else
  printf '%-62s rc=%s NO REPORT: %s\n' "$label" "$rc" "$(grep -E '::error|FATAL|ERROR' "$W/last.log" | head -2 | cut -c1-260 | tr '\n' ' ')"
fi
