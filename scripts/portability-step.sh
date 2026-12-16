#!/usr/bin/env bash
# portability-step.sh <out-dir> <outputs-file>
#
# The rescan's VEX portability step (task 13.4, Req 9.12; F33, F34), moved
# out of rescan.yml. For each authoritative report in <out-dir>/trivy (named
# <name>__<d12>__<platform>.json, the scan step's output) the step
# normalises it (vex-consumer.sh --report, no second trivy run), scans the
# same manifest with each other declared consumer and the digest's compiled
# documents (<out-dir>/vex/<name>__<d12>), and appends one section to
# <out-dir>/portability/block.md through vex-portability.sh. Run from the
# repository root (the policy is read from ".").
#
# Failures by name (an ::error:: naming the digest, exit 1 at the end; the
# other manifests are still compared):
#   - the report is not JSON, or its ArtifactName is absent or null (the
#     ::error:: names the report file);
#   - the authoritative normalisation fails (not an unmeasured scan);
#   - vex-portability.sh exits 2, or exits 0 or 1 without writing the
#     manifest's section to block.md (no block);
#   - vex-portability.sh exits 1: a divergence under consumers.gating.
# Another consumer whose scan produced no record is a ::warning:: and counts
# as unmeasured; vex-portability.sh names it "not measured" in the block.
# Gating off, a divergence is informational and changes nothing.
#
# A block is counted only when its section exists in block.md. The counts go
# to <outputs-file> as blocks=, divergences= and unmeasured= lines
# (GITHUB_OUTPUT style).
set -uo pipefail
OUT="${1:?usage: portability-step.sh <out-dir> <outputs-file>}"
OUTPUTS="${2:?usage: portability-step.sh <out-dir> <outputs-file>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$OUT/portability"
auth=$("$HERE/triage-policy.sh" . authoritative-consumer) || { echo "::error::portability: no authoritative consumer in the policy"; exit 1; }
mapfile -t others < <("$HERE/triage-policy.sh" . other-consumers)
BLOCK="$OUT/portability/block.md"
# the number of sections in block.md under one label
sections_of() { if [ -f "$BLOCK" ]; then awk -v p="- $1: " 'index($0, p) == 1 { n++ } END { print n + 0 }' "$BLOCK"; else echo 0; fi; }
blocks=0; divergences=0; unmeasured=0; rc=0
for report in "$OUT"/trivy/*.json; do
  [ -f "$report" ] || continue
  base=$(basename "$report" .json)              # <name>__<d12>__<platform>
  name="${base%%__*}"; rest="${base#*__}"; d7="${rest%%__*}"; platform="${rest#*__}"; platform="${platform//-//}"
  artifact=$(jq -r '.ArtifactName // empty' "$report" 2>/dev/null)
  manifest="${artifact##*@}"; repo="${artifact%%@*}"
  if [ -z "$artifact" ] || [ -z "$manifest" ] || [ -z "$repo" ]; then
    echo "::error::portability: ${base}.json: not JSON or no ArtifactName in the report, no block"
    rc=1; continue
  fi
  if ! "$HERE/vex-consumer.sh" "$auth" "$OUT/portability/${base}.${auth}.jsonl" --root . --report "$report" >/dev/null; then
    echo "::error::portability: ${repo}@${manifest} (${platform}): the ${auth} report could not be normalised, no block"
    rc=1; continue
  fi
  records=("$OUT/portability/${base}.${auth}.jsonl")
  for consumer in "${others[@]}"; do
    if "$HERE/vex-consumer.sh" "$consumer" "$OUT/portability/${base}.${consumer}.jsonl" --root . --scan "${repo}@${manifest}" --vex-dir "$OUT/vex/${name}__${d7}" --remote >/dev/null 2>"$OUT/portability/${base}.${consumer}.err"; then
      records+=("$OUT/portability/${base}.${consumer}.jsonl")
    else
      echo "::warning::portability: ${consumer} produced no record for ${repo}@${manifest} (${platform}): $(tr -d '\n' < "$OUT/portability/${base}.${consumer}.err" | cut -c1-200)"
      unmeasured=$((unmeasured + 1))
      records+=("$OUT/portability/${base}.${consumer}.missing.jsonl")
    fi
  done
  label="${name}@${manifest:0:19} (${platform})"
  before=$(sections_of "$label")
  vp_out=$("$HERE/vex-portability.sh" --root . --label "$label" --out "$BLOCK" --append --json "$OUT/portability/${base}.json" "${records[@]}"); vp_rc=$?
  [ -n "$vp_out" ] && printf '%s\n' "$vp_out"
  after=$(sections_of "$label")
  if [ "$vp_rc" -gt 1 ] || [ "$after" -le "$before" ]; then
    echo "::error::portability: ${repo}@${manifest} (${platform}): vex-portability.sh exited ${vp_rc} and wrote no section to block.md, no block"
    rc=1; continue
  fi
  blocks=$((blocks + 1))
  divergences=$((divergences + $(grep -c 'is reported by' <<<"$vp_out")))
  if [ "$vp_rc" -eq 1 ]; then
    echo "::error::portability: ${repo}@${manifest} (${platform}): divergence under consumers.gating"
    rc=1
  fi
done
{
  echo "blocks=${blocks}"
  echo "divergences=${divergences}"
  echo "unmeasured=${unmeasured}"
} >> "$OUTPUTS"
echo "portability: ${blocks} manifest(s) compared, ${divergences} divergence(s), ${unmeasured} consumer scan(s) not measured"
exit "$rc"
