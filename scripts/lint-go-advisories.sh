#!/usr/bin/env bash
# lint-go-advisories.sh [root]
#
# The check of the hand-written Go advisories (Req 6.69; FR-5, task 23.4).
# Each file triage/go-advisories/*.json under root is one entry, an OSV
# record that govulncheck reads as a second, local database. Thin glue
# around
#
#   yamale -s <root>/triage/go-advisories.schema.yaml <entry>
#
# run once per entry, where root defaults to the repository this script
# sits in. JSON is YAML, so yamale reads an entry as it is. yamale is the
# judge of the form and is strict: a key the schema does not name fails,
# where govulncheck would pass over it without a word.
#
# Exit 0 with one all-green line naming how many entries were checked, also
# 0: the folder is empty, or gone, on a day Go's database names the
# functions of every advisory.
# Exit 1 at the first entry yamale refuses, with what yamale printed.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
SCHEMA=triage/go-advisories.schema.yaml
DIR=triage/go-advisories

# No entry is a good day, and git keeps no empty folder; without nullglob the
# unmatched pattern would reach yamale as a file name.
shopt -s nullglob
n=0
for f in "$ROOT/$DIR"/*.json; do
  out=$(yamale -s "$ROOT/$SCHEMA" "$f") || { printf '%s\n' "$out"; exit 1; }
  n=$((n + 1))
done

if [ "$n" -eq 1 ]; then what="1 entry under ${DIR}/ holds"; else what="$n entries under ${DIR}/ hold"; fi
echo "lint-go-advisories: ${what} to ${SCHEMA} (Req 6.69)"
