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
# and a comment behind it stay. Each line written is named on stdout.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
module="$1"

# on its own, not in the pipe below, so nothing is written from half a listing
listing=$("$ROOT/scripts/lint-pins.sh" --go-versions "$ROOT")

awk -F'\t' -v m="$module/go.mod" '$1 == m' <<<"$listing" \
  | while IFS=$'\t' read -r _ at has wants; do
      sed -i -E "${at##*:}s/(go-version:[[:space:]]*['\"]?)${has//./\\.}/\1${wants}/" "$ROOT/${at%:*}"
      echo "sync-go-version: $at: go-version $has -> $wants"
    done
