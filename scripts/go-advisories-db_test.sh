#!/usr/bin/env bash
# Tests for scripts/go-advisories-db.sh, the merge of the hand-written Go advisories into a
# directory of Go's vulnerability database (Req 6.69; FR-5, task 23.4).
# Contract: go-advisories-db.sh <folder> <database directory> merges every entry of the folder
# (triage/go-advisories/ in the repository) into the database directory, in the form
# govulncheck reads with -db file://<directory>, creating that form in a directory that is empty:
#   ID/<id>.json         each entry as it is
#   index/db.json        {"modified": the latest modified of all entries}
#   index/modules.json   one object per module, sorted by path, {"path", "vulns"}; each vuln
#                        {"id", "modified", "fixed"}, sorted by id, fixed being the latest fix
#                        of the entry's ranges, without a leading v
#   index/vulns.json     one object per entry, sorted by id, {"id", "modified", "aliases"}
# The shapes are those of x/vulndb's internal/database (database.go, write.go) and of
# govulncheck v1.6.0's internal/client (schema.go, index.go). govulncheck takes a directory for
# a database of this form when index/modules.json is there, and reads index/db.json,
# index/modules.json and ID/<id>.json; index/vulns.json is the rest of the form Go's database
# writes.
#
# Every case builds its own sandbox from scratch: a folder of entries and a database directory,
# both under mktemp -d, and runs the script on them. The suite carries the good entry, openfga's
# x_DHC-2026-137181, the same as scripts/lint-go-advisories_test.sh carries.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
MERGE="$HERE/go-advisories-db.sh"
FAILURES=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output
  local name="$1" want="$2" rc="$3" out="$4"
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  pass "$name"
}
# holds: true when the file is there and holds the JSON given, keys in any order, arrays in the
# order given (both read through jq -S). govulncheck reads JSON, not the bytes of its layout.
holds() { # file, JSON
  [ -f "$1" ] && cmp -s <(jq -S . "$1" 2>/dev/null) <(jq -S . <<<"$2")
}

# good_entry: openfga's entry, the good example of the brief: the seventeen
# functions fix 9b420733 changes, read at v1.18.3, the version grafana ships.
good_entry() {
  cat <<'JSON'
{
  "schema_version": "1.3.1",
  "id": "x_DHC-2026-137181",
  "modified": "2026-12-15T00:00:00Z",
  "published": "2026-12-15T00:00:00Z",
  "aliases": [
    "CVE-2026-137181",
    "GHSA-637h-v79h-mvqf"
  ],
  "summary": "OpenFGA: request timeouts can grant unauthorized access (the functions its fix changes)",
  "details": "Written by hand because Go's entry GO-2026-7047 names no function. The functions are the seventeen that fix 9b420733 changes, read in the source of v1.18.3.",
  "affected": [
    {
      "package": {
        "name": "github.com/openfga/openfga",
        "ecosystem": "Go"
      },
      "ranges": [
        {
          "type": "SEMVER",
          "events": [
            {
              "introduced": "1.10.3"
            },
            {
              "fixed": "1.23.0"
            }
          ]
        }
      ],
      "ecosystem_specific": {
        "imports": [
          {
            "path": "github.com/openfga/openfga/internal/check",
            "symbols": [
              "Resolver.executeStrategy"
            ]
          },
          {
            "path": "github.com/openfga/openfga/internal/graph",
            "symbols": [
              "CachedCheckResolver.ResolveCheck",
              "LocalChecker.profiledCheckHandler",
              "LocalChecker.recursiveFastPath",
              "LocalChecker.weight2",
              "fastPathDifference",
              "fastPathIntersection",
              "fastPathUnion",
              "intersection",
              "union"
            ]
          },
          {
            "path": "github.com/openfga/openfga/internal/iterator",
            "symbols": [
              "Stream.Drain",
              "Stream.Head",
              "Stream.Next",
              "Stream.SkipToTargetObject",
              "Stream.fetchSource",
              "channelIterator.Head",
              "channelIterator.Next"
            ]
          }
        ]
      },
      "database_specific": {
        "functions_read_at": "v1.18.3"
      }
    }
  ],
  "references": [
    {
      "type": "ADVISORY",
      "url": "https://github.com/advisories/GHSA-637h-v79h-mvqf"
    },
    {
      "type": "FIX",
      "url": "https://github.com/openfga/openfga/commit/9b420733fc2ef7607e3287405ebaad144c90775e"
    }
  ]
}
JSON
}

# 1: the good entry merged into an empty database directory: exit 0, no ::error line, the entry
# under ID/ and the three index files holding exactly what Go's database writes for it. The
# values are the good entry's: modified 2026-12-15T00:00:00Z, one range fixed at 1.23.0, the
# aliases CVE-2026-137181 and GHSA-637h-v79h-mvqf.
name="the good entry merged into an empty database directory: exit 0, ID/x_DHC-2026-137181.json and the three index files as Go's database writes them"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/go-advisories" "$SB/db"
good_entry > "$SB/go-advisories/x_DHC-2026-137181.json"
out=$("$MERGE" "$SB/go-advisories" "$SB/db" 2>&1); rc=$?
db_want='{"modified": "2026-12-15T00:00:00Z"}'
modules_want='[{"path": "github.com/openfga/openfga", "vulns": [{"id": "x_DHC-2026-137181", "modified": "2026-12-15T00:00:00Z", "fixed": "1.23.0"}]}]'
vulns_want='[{"id": "x_DHC-2026-137181", "modified": "2026-12-15T00:00:00Z", "aliases": ["CVE-2026-137181", "GHSA-637h-v79h-mvqf"]}]'
if grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the entry merges" "$out"
elif ! holds "$SB/db/ID/x_DHC-2026-137181.json" "$(good_entry)"; then fail "$name" "exit=$rc; ID/x_DHC-2026-137181.json is not there or is not the entry" "$out"
elif ! holds "$SB/db/index/db.json" "$db_want"; then fail "$name" "exit=$rc; index/db.json is not there or does not hold $db_want" "$out" "--- index/db.json:" "$(cat "$SB/db/index/db.json" 2>&1)"
elif ! holds "$SB/db/index/modules.json" "$modules_want"; then fail "$name" "exit=$rc; index/modules.json is not there or does not hold $modules_want" "$out" "--- index/modules.json:" "$(cat "$SB/db/index/modules.json" 2>&1)"
elif ! holds "$SB/db/index/vulns.json" "$vulns_want"; then fail "$name" "exit=$rc; index/vulns.json is not there or does not hold $vulns_want" "$out" "--- index/vulns.json:" "$(cat "$SB/db/index/vulns.json" 2>&1)"
else expect "$name" 0 "$rc" "$out"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all go-advisories-db tests passed"
