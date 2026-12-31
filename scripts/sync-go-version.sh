#!/usr/bin/env bash
# sync-go-version.sh <module-dir>
#
# <module-dir> is a directory that holds a go.mod, relative to the repository
# root (example: test). Moves the go-version of the workflow steps that belong
# to that module to the go line of its go.mod (Req 3.20; task 34.2).
#
# Which lines belong to the module, the version each has and the one it wants
# are asked of lint-pins.sh --go-versions, which reads them from the parsed
# YAML; no rule about that is held here. A listing that fails fails this
# script. Only the value on the named line is replaced: quotes, indentation
# and a comment behind it stay. Each line written is named on stdout; when all
# lines already equal the go line, or the listing names none, one line says so.
#
# Every line of the module is checked before the first is written: a value that
# is no plain version (an expression, say) exits 1 naming file and line. No
# argument, no go.mod or no go line exits 2 with the usage line (Req 3.20).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
module="${1:-}"
module="${module#./}" module="${module%/}"
if [ $# -ne 1 ] || ! grep -qs '^[[:space:]]*go[[:space:]]' "$ROOT/$module/go.mod"; then
  echo "usage: sync-go-version.sh <module-dir> (a directory whose go.mod has a go line)" >&2
  exit 2
fi

# The listing reads YAML with PyYAML, which the bot image of Renovate 45 lacks
# (task 36.3): it is taken for this run from the hash-pinned requirements file
# (Req 7.5), into a directory outside the tree.
if ! python3 -c 'import yaml' 2>/dev/null; then
  deps=$(mktemp -d)
  trap 'rm -rf "$deps"' EXIT
  python3 -m pip install --quiet --disable-pip-version-check --require-hashes --target "$deps" -r "$ROOT/.github/requirements-ci.txt" >&2
  export PYTHONPATH="$deps"
fi

# on its own, not in the pipe below, so nothing is written from half a listing
listing=$("$ROOT/scripts/lint-pins.sh" --go-versions "$ROOT")

lines=$(awk -F'\t' -v m="$module/go.mod" '$1 == m' <<<"$listing")
if [ -z "$lines" ]; then
  echo "sync-go-version: the listing names no go-version line for $module/go.mod"
  exit 0
fi

while IFS=$'\t' read -r _ at has _; do
  if ! [[ $has =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo "::error::sync-go-version: $at: go-version $has is no plain version, so no file is changed (Req 3.20)"
    exit 1
  fi
done <<<"$lines"

moved=0
while IFS=$'\t' read -r _ at has wants; do
  [ "$has" = "$wants" ] && continue
  sed -i -E "${at##*:}s/(go-version:[[:space:]]*['\"]?)${has//./\\.}/\1${wants}/" "$ROOT/${at%:*}"
  echo "sync-go-version: $at: go-version $has -> $wants"
  moved=$((moved+1))
done <<<"$lines"

if [ "$moved" -eq 0 ]; then
  echo "sync-go-version: $(wc -l <<<"$lines") lines already equal $(head -n 1 <<<"$lines" | cut -f4)"
fi
