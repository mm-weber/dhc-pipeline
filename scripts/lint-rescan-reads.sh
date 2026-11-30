#!/usr/bin/env bash
# lint-rescan-reads.sh [workflow]
#
# Cluster 3.3 of the requirements check, "rescan reads fail closed": the two
# reads of the open cve issues in the rescan workflow (the finding to issue
# map before the re-attestation, the id list before the reporter) go through
# scripts/open-cve-issues.sh, carry no fallback, and the step that consumes
# each one runs only when its read succeeded.
#
# STUB: argument handling only, no rule is checked yet.
set -euo pipefail

WF="${1:-$(cd "$(dirname "$0")/.." && pwd)/.github/workflows/rescan.yml}"
: "$WF"
exit 0
