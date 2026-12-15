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
# Exit 1 after the walk when any entry was refused, so every faulty entry
# is named, not only the first. Each tab-indented line yamale prints under a
# refusal, one per violation, becomes one annotation
#
#   ::error file=<path relative to root>::lint-go-advisories: <dotted path>: <reason> (Req 6.69)
#
# and none of yamale's other lines stands on its own: where it refuses and
# names no violation, its output is shown with each line behind `yamale: `,
# so that none of them can start an annotation of its own.
# Before yamale, jq is asked whether the entry parses (`jq empty`) and how
# many JSON values the file holds, since an entry is one OSV record. A file
# that does not parse is named in one annotation with jq's message, one that
# holds more than one value in one annotation saying so, and yamale never
# reads either: it would end on a Python error that names no entry.
# An entry yamale accepts must also hold a reference of type FIX, the fix its
# functions were derived from, so review can read the one against the other,
# and be stored as <its id>.json, the name Go's database form gives it
# (ID/<id>.json), so the file an entry came from is known by its id; and
# each event of its ranges must hold exactly one of introduced and fixed, as
# OSV reads an event. The schema reads one value at a time and never the
# file's name, so jq is asked, and each fault is one annotation, an event's
# naming its dotted path.
# Exit 2 when nothing could be judged, with one annotation naming the cause:
# the schema is not a file in the root, or yamale is not on PATH. Both are
# checked before any entry is read, so a check that could not run never
# reads as a verdict on an entry. The schema is looked for here, before
# yamale runs, because yamale, told of a schema that is not there, searches
# the parent directories and judges by one of the same name.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
SCHEMA=triage/go-advisories.schema.yaml
DIR=triage/go-advisories
TAB=$'\t'

[ -f "$ROOT/$SCHEMA" ] || { echo "::error::lint-go-advisories: no file ${ROOT}/${SCHEMA}; nothing was checked (Req 6.69)"; exit 2; }
command -v yamale >/dev/null || { echo "::error::lint-go-advisories: yamale is not on PATH; nothing was checked (Req 6.69)"; exit 2; }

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
  values=$(jq -n '[inputs] | length' "$f")
  if [ "$values" -gt 1 ]; then
    echo "::error file=${rel}::lint-go-advisories: the file holds ${values} JSON values, not one JSON document (Req 6.69)"
    refused=$((refused + 1))
    continue
  fi
  if out=$(yamale -s "$ROOT/$SCHEMA" "$f"); then
    if ! jq -e 'any(.references[]; .type == "FIX")' "$f" >/dev/null; then
      echo "::error file=${rel}::lint-go-advisories: no reference of type FIX names the fix the functions were derived from (Req 6.69)"
      refused=$((refused + 1))
    fi
    id=$(jq -r '.id' "$f")
    if [ "${f##*/}" != "${id}.json" ]; then
      echo "::error file=${rel}::lint-go-advisories: the file is named ${f##*/} and its id is ${id}; name it ${id}.json (Req 6.69)"
      refused=$((refused + 1))
    fi
    while IFS= read -r line; do
      echo "::error file=${rel}::lint-go-advisories: ${line} (Req 6.69)"
      refused=$((refused + 1))
    done < <(jq -r '
      path(.affected[].ranges[].events[] | select(has("introduced") == has("fixed"))) as $p
      | "\($p | map(tostring) | join(".")): the event holds \(if getpath($p) | has("fixed")
          then "both introduced and fixed" else "neither introduced nor fixed" end); OSV reads one of the two"' "$f")
    continue
  fi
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
