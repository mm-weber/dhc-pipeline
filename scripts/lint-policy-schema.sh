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
# Exit 0 with one all-green line when yamale accepts the file. Exit 1 when
# yamale exits non-zero and printed at least one violation line, with one
# annotation per line. Exit 2 when nothing was judged, with one annotation
# naming the cause:
#
#   - The schema or the policy file is not a file in the root. The script
#     looks for both itself, before yamale runs, because yamale, told of a
#     schema that is not there, searches the parent directories and judges
#     by one of the same name: a verdict on a check that did not run.
#   - yamale is not on PATH.
#   - yamale exits non-zero and printed no violation line (a policy file
#     that does not parse, a schema yamale cannot read). What yamale printed
#     on stdout is shown first, each line behind `yamale: ` so that none of
#     them can start an annotation of its own. What it prints on stderr is
#     never captured and reaches the log as it is.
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
command -v yamale >/dev/null || { echo "::error::lint-policy-schema: yamale is not on PATH; nothing was checked (Req 7.12)"; exit 2; }

rc=0
out=$(yamale -s "$ROOT/$SCHEMA" "$ROOT/$FILE") || rc=$?

if [ "$rc" -eq 0 ]; then
  echo "lint-policy-schema: ${FILE} holds to ${SCHEMA} (Req 7.12)"
  exit 0
fi

violations=0
while IFS= read -r line; do
  case "$line" in
    "$TAB"*) echo "::error file=${FILE}::lint-policy-schema: ${line#"$TAB"} (Req 7.12)"; violations=$((violations + 1)) ;;
  esac
done <<<"$out"
[ "$violations" -eq 0 ] || exit 1

[ -z "$out" ] || sed 's/^/yamale: /' <<<"$out"
echo "::error::lint-policy-schema: yamale exited ${rc} and named no violation, so nothing was judged; anything it printed is above (Req 7.12)"
exit 2
