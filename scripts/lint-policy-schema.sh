#!/usr/bin/env bash
# lint-policy-schema.sh [root]
#
# The validate-side check that holds catalogue-policy.yaml to its schema
# (task 21.2; Req 7.12). Thin glue around
#
#   yamale -s <root>/catalogue-policy.schema.yaml <root>/catalogue-policy.yaml
#
# where root defaults to the repository this script sits in. yamale is the
# judge and is strict: a key the schema does not name fails. It prints a
# refusal on stdout, one tab-indented `<dotted path>: <reason>` line per
# violation under three header lines, which a step's log shows and no
# annotation carries. This script runs yamale once and turns each of those
# tab-indented lines, and no other line, into one error annotation naming the
# file, the key's dotted path, yamale's reason and the criterion. Nothing
# here reads the policy file itself.
#
# Exit 0 with one all-green line when yamale accepts the file. Exit 1
# whenever yamale exits non-zero, with one annotation per violation line it
# printed. Exit 2 when the schema or the policy file is not a file in the
# root: one annotation names the missing file, and yamale is not run. The
# script looks for both itself because yamale, told of a schema that is not
# there, searches the parent directories and judges by one of the same name:
# a verdict on a check that did not run.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"
FILE=catalogue-policy.yaml
SCHEMA=catalogue-policy.schema.yaml
TAB=$'\t'

for f in "$SCHEMA" "$FILE"; do
  if [ ! -f "$ROOT/$f" ]; then
    echo "::error::lint-policy-schema: no file ${ROOT}/${f}; nothing was checked (Req 7.12)"
    exit 2
  fi
done

rc=0
out=$(yamale -s "$ROOT/$SCHEMA" "$ROOT/$FILE") || rc=$?

if [ "$rc" -eq 0 ]; then
  echo "lint-policy-schema: ${FILE} holds to ${SCHEMA} (Req 7.12)"
  exit 0
fi

while IFS= read -r line; do
  case "$line" in
    "$TAB"*) echo "::error file=${FILE}::lint-policy-schema: ${line#"$TAB"} (Req 7.12)" ;;
  esac
done <<<"$out"
exit 1
