#!/usr/bin/env bash
# control-check.sh <root> <dir> <pairs>
#
# The control check of Req 6.78: before a close on absence is graded, the
# scanner is asked about the versions the close rests on. The documents lie at
# <dir>/<issue>/<hex>.cdx.json and each answer is written beside its document
# as <hex>.answer.json, with <dir>/scanner.json (the scanner's version and
# database date) and <dir>/pairs.answer.json.
#
# Silence alone shows nothing: a scanner with no database, or one that stopped
# reading a form of version, is silent too and would pass every document off
# as fixed. So <pairs> is asked first: a document whose components each say in
# the property dhc:control:expect what the answer holds, 'reported <id>' or
# 'silent <id>'. Only a scanner that answers every one as recorded is asked a
# document.
#
# The scanner gets nothing that could hide a finding (Req 6.70): no database
# update, so it reads the database the day's scans read, no configuration
# file, no ignore policy or file, no VEX and no severity filter.
#
# Exit 0: the pairs are answered as recorded and every document is answered.
# Exit 1: everything else, named in an '::error::control check:' line. A
# document without an answer file is one the decision step holds.
set -uo pipefail
ROOT="${1:?usage: control-check.sh <root> <dir> <pairs>}"
DIR="${2:?usage: control-check.sh <root> <dir> <pairs>}"
PAIRS="${3:?usage: control-check.sh <root> <dir> <pairs>}"
HERE="$(cd "$(dirname "$0")" && pwd)"

die() { echo "::error::control check: $1"; exit 1; }

# Whatever an earlier run left goes before anything can fail: an old answer
# beside a document would be read as this run's.
mkdir -p "$DIR" || die "the directory ${DIR} cannot be made"
rm -f "$DIR/scanner.json" "$DIR/pairs.answer.json" "$DIR"/*.part \
  "$DIR"/*/*.answer.json "$DIR"/*/*.part || die "an earlier answer under ${DIR} cannot be removed"

env_rc=0; env_reason=$("$HERE/trivy-env-check.sh" "$ROOT" 2>&1) || env_rc=$?
[ "$env_rc" -eq 0 ] || die "${env_reason//$'\n'/ }, so the scanner was not asked (Req 6.70)"

LOG=$(mktemp) || die "no temporary file for the scanner's messages"
trap 'rm -f "$LOG"' EXIT

trivy version --format json > "$DIR/scanner.json" || die "'trivy version' failed, so the scanner that would answer is not known"
scanner=$(jq -er 'select(.Version and .VulnerabilityDB.UpdatedAt)
  | "trivy \(.Version), database \(.VulnerabilityDB.UpdatedAt)"' "$DIR/scanner.json") \
  || die "'trivy version' names no scanner version with a database date"

# ask <document> <answer>: the scanner's answer at <answer>, or no file there
# and the reason in $why. It is written to a .part file first, so a half
# written answer never has the name a later step reads.
ask() {
  local rc=0
  trivy sbom --skip-db-update --offline-scan --config "" --ignore-policy "" --ignorefile "" \
    --format json --output "$2.part" "$1" 2> "$LOG" || rc=$?
  cat "$LOG" >&2
  if [ "$rc" -ne 0 ]; then
    why=$(grep -a '[^[:space:]]' "$LOG" | tail -n 1 | tr '\t\r' '  ')
    why=${why:-"trivy exited ${rc} with no message"}
  elif ! jq -es 'length == 1 and .[0].SchemaVersion == 2 and .[0].ArtifactType == "cyclonedx"' "$2.part" > /dev/null; then
    why="trivy exited 0 and wrote no answer to a CycloneDX document"
  elif ! mv "$2.part" "$2"; then
    why="the answer cannot be written to $2"
  else
    return 0
  fi
  rm -f "$2.part"
  return 1
}

known=$(jq '[.components[].properties[]? | select(.name == "dhc:control:expect")] | length' "$PAIRS") \
  || die "the known pairs cannot be read from ${PAIRS}"
[ "$known" -gt 0 ] 2>/dev/null || die "no pair in ${PAIRS}, so nothing shows that the scanner answers"
ask "$PAIRS" "$DIR/pairs.answer.json" || die "no answer for the known pairs: ${why}"
# A pair without a bom-ref or an id would pass as silent, so it counts as wrong.
wrong=$(jq -r --slurpfile answer "$DIR/pairs.answer.json" '
  [$answer[0].Results[]?.Vulnerabilities[]? | "\(.PkgIdentifier.BOMRef) \(.VulnerabilityID)"] as $found
  | [ .components[]
      | ."bom-ref" as $ref
      | .properties[]? | select(.name == "dhc:control:expect")
      | (.value | split(" ")) as [$want, $id]
      | any($found[]; . == "\($ref) \($id)") as $reported
      | select(($ref and $id
          and (($want == "reported" and $reported) or ($want == "silent" and ($reported | not)))) | not)
      | "\($ref) expected \($want) for \($id)" ]
  | join("; ")' "$PAIRS") || die "the answer to the known pairs cannot be compared with ${PAIRS}"
[ -z "$wrong" ] || die "the scanner does not answer the known pairs as recorded, so nothing it says today is read: ${wrong}"

# One document without an answer holds only its own issue, so the rest are
# still asked.
shopt -s nullglob
asked=0
failed=0
for doc in "$DIR"/*/*.cdx.json; do
  asked=$((asked + 1))
  if ! ask "$doc" "${doc%.cdx.json}.answer.json"; then
    name=${doc#"$DIR"/}
    echo "::error::control check: no answer for ${name%.cdx.json}: ${why}"
    failed=1
  fi
done

echo "control check: ${known} known answers as recorded (${scanner}); ${asked} documents asked"
exit "$failed"
