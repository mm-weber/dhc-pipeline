#!/usr/bin/env bash
# convert-vuln-report.sh <report.json> <out.json> [root]
#
# The one conversion of a scan report into the image's signed vulnerability
# record (trivy convert --format cosign-vuln). The release in build.yml and
# the daily re-attestation in scripts/reattest.sh both run it, so the record
# each signs is converted the same way and a flag one of them gains cannot
# drift from the other.
#
# trivy convert reads Trivy's own inputs as a scan does (Req 6.70). Measured on
# Trivy 0.77.0 offline on 2026-12-16 on a report of 22 findings: a trivy.yaml
# with severity: [CRITICAL], or TRIVY_SEVERITY, cut the signed record to 6; a
# trivy.yaml ignorefile:, a .trivyignore, TRIVY_IGNOREFILE and
# TRIVY_IGNORE_POLICY each removed a finding from it. With the four flags below
# given, all 22 stayed.
set -euo pipefail

if [ "$#" -lt 2 ] || [ "$#" -gt 3 ]; then
  echo "usage: convert-vuln-report.sh <report.json> <out.json> [root]" >&2
  exit 2
fi
# The root's policy, not the starting folder's: reattest.sh is handed a root.
REPORT="$1"; OUT="$2"; ROOT="${3:-.}"

# The record keeps the severities the policy file declares, as the scan does
# (Req 6.49).
HERE="$(cd "$(dirname "$0")" && pwd)"
APERTURE=$("$HERE/triage-policy.sh" "$ROOT" aperture)

# Nothing in Trivy's environment but the declared database address, as for the
# scan; the why is in trivy-env-check.sh (Req 6.70, 7.13).
env_rc=0; env_reason=$("$HERE/trivy-env-check.sh" "$ROOT") || env_rc=$?
case "$env_rc" in
  0) ;;
  1) echo "::error::convert-vuln-report: ${env_reason}, so ${REPORT} was not converted (Req 6.70)" >&2; exit 1 ;;
  *) exit 2 ;;
esac

trivy convert --format cosign-vuln --output "$OUT" \
  --config "" --ignorefile "" --ignore-policy "" --severity "$APERTURE" "$REPORT"
