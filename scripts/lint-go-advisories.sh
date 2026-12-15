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
# Exit 1 after the walk when yamale refused any entry, so every faulty entry
# is named, not only the first. Each tab-indented line yamale prints under a
# refusal, one per violation, becomes one annotation
#
#   ::error file=<path relative to root>::lint-go-advisories: <dotted path>: <reason> (Req 6.69)
#
# and none of yamale's other lines stands on its own: where it refuses and
# names no violation, its output is shown with each line behind `yamale: `,
# so that none of them can start an annotation of its own.
# Before yamale, jq is asked whether the entry parses (`jq empty`). One that
# does not is named in one annotation with jq's message, and yamale never
# reads it: yamale would end on a Python error that names no entry.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
SCHEMA=triage/go-advisories.schema.yaml
DIR=triage/go-advisories
TAB=$'\t'

# No entry is a good day, and git keeps no empty folder; without nullglob the
# unmatched pattern would reach yamale as a file name.
shopt -s nullglob
n=0
refused=0
for f in "$ROOT/$DIR"/*.json; do
  n=$((n + 1))
  rel="${DIR}/${f##*/}"
  if ! err=$(jq empty "$f" 2>&1); then
    echo "::error file=${rel}::lint-go-advisories: the entry does not parse as JSON: $(head -n 1 <<<"$err") (Req 6.69)"
    refused=$((refused + 1))
    continue
  fi
  if out=$(yamale -s "$ROOT/$SCHEMA" "$f"); then continue; fi
  refused=$((refused + 1))
  violations=0
  while IFS= read -r line; do
    case "$line" in
      "$TAB"*) echo "::error file=${rel}::lint-go-advisories: ${line#"$TAB"} (Req 6.69)"; violations=$((violations + 1)) ;;
    esac
  done <<<"$out"
  [ "$violations" -gt 0 ] || sed 's/^/yamale: /' <<<"$out"
done
[ "$refused" -eq 0 ] || exit 1

if [ "$n" -eq 1 ]; then what="1 entry under ${DIR}/ holds"; else what="$n entries under ${DIR}/ hold"; fi
echo "lint-go-advisories: ${what} to ${SCHEMA} (Req 6.69)"
