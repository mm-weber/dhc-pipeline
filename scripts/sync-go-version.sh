#!/usr/bin/env bash
# sync-go-version.sh <module-dir>
#
# <module-dir> is a directory that holds a go.mod, relative to the repository
# root (example: test). Moves the go-version of the workflow steps that belong
# to that module to the go line of its go.mod (Req 3.20; task 34.2).
#
# The lines are the ones that end with the comment naming that go.mod:
#   go-version: '1.26.0' # go line of test/go.mod
# lint-pins.sh works out from each job which go.mod that is, and refuses a line
# whose comment is missing or names another, so no rule about it is held here.
# Shell only: the Renovate bot image this runs in has no Python (task 36.3).
# Only the version is replaced: quotes, indentation and the comment stay. Each
# line written is named on stdout; when all equal the go line, one line says so.
#
# Every line of the module is checked before the first is written: a value that
# is no plain version (an expression, say) exits 1 naming file and line, and so
# does a module no line names. No argument, no go.mod or no go line exits 2
# with the usage line (Req 3.20).
set -euo pipefail

cd "$(dirname "$0")/.."
module="${1:-}"
module="${module#./}" module="${module%/}"
wants=""
[ -f "$module/go.mod" ] && wants=$(sed -nE 's/^[[:space:]]*go[[:space:]]+([0-9]+(\.[0-9]+)*)[[:space:]]*$/\1/p' "$module/go.mod")
if [ $# -ne 1 ] || [ -z "$wants" ]; then
  echo "usage: sync-go-version.sh <module-dir> (a directory whose go.mod has a go line)" >&2
  exit 2
fi

comment="# go line of $module/go.mod"
lines=$(grep -HnE " ${comment//./\\.}$" .github/workflows/*.yml || true)
if [ -z "$lines" ]; then
  echo "::error::sync-go-version: no workflow line ends with '$comment', so no go-version follows that go line (Req 3.20)" >&2
  exit 1
fi

shape="^[[:space:]]*go-version:[[:space:]]*['\"]?([0-9]+(\.[0-9]+)*)['\"]? #"
while IFS=: read -r file line text; do
  if ! [[ $text =~ $shape ]]; then
    echo "::error::sync-go-version: $file:$line: no go-version with a plain version, so no file is changed (Req 3.20)" >&2
    exit 1
  fi
done <<<"$lines"

moved=0
while IFS=: read -r file line text; do
  [[ $text =~ $shape ]]
  has="${BASH_REMATCH[1]}"
  [ "$has" = "$wants" ] && continue
  sed -i -E "${line}s/(go-version:[[:space:]]*['\"]?)${has//./\\.}/\1${wants}/" "$file"
  echo "sync-go-version: $file:$line: go-version $has -> $wants"
  moved=$((moved+1))
done <<<"$lines"

if [ "$moved" -eq 0 ]; then
  echo "sync-go-version: $(wc -l <<<"$lines") lines already equal $wants"
fi
