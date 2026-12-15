#!/usr/bin/env bash
# Tests for scripts/lint-go-advisories.sh, the check of the hand-written Go
# advisories under triage/go-advisories/ (Req 6.69; FR-5, task 23.4).
# Contract: lint-go-advisories.sh [root] is thin glue around yamale with the
# schema <root>/triage/go-advisories.schema.yaml, plus what a schema cannot
# say. It checks every file <root>/triage/go-advisories/*.json, and root
# defaults to the repository the script sits in.
#   Exit 0: every entry holds. One all-green line that starts with
#     'lint-go-advisories: ' and says how many entries were checked. No
#     ::error line.
#   Exit 1: one line per fault, of the shape
#     ::error file=<relative path>::lint-go-advisories: <reason> (Req 6.69)
#   Exit 2: nothing could be judged (yamale not on PATH, no schema). One
#     ::error:: line names the cause.
#
# Every case builds its own sandbox root from scratch: a copy of THIS
# repository's triage/go-advisories.schema.yaml and a triage/go-advisories/
# of its own, and runs the script with that root. The suite carries no copy of
# the schema, so it cannot fall behind it. It does carry the good entry,
# openfga's x_DHC-2026-137181, because the repository's folder is no fixture:
# an entry leaves it once Go's database names the functions.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
LINT="$HERE/lint-go-advisories.sh"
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

# fresh: a sandbox root holding a copy of this repository's schema and an empty
# triage/go-advisories/. With no schema to copy, the case fails under its own
# name and fresh returns 1, so the script is not run on a sandbox that tests
# nothing.
fresh() { # the case's name
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  mkdir -p "$SB/triage/go-advisories"
  if ! cp "$REPO/triage/go-advisories.schema.yaml" "$SB/triage/" 2>/dev/null; then
    fail "$1" "this repository has no triage/go-advisories.schema.yaml to copy; the script was not run"
    return 1
  fi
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

# 1: the good entry passes: exit 0, one all-green line that counts it, no ::error line.
# The count is read as the words "1 entry" with no digit right before them, so
# "11 entries" or "21 entry" does not pass for it.
name="the good entry passes: one all-green line saying 1 entry was checked, no ::error line"
if fresh "$name"; then
  good_entry > "$SB/triage/go-advisories/x_DHC-2026-137181.json"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  greens=$(grep -c '^lint-go-advisories: ' <<<"$out")
  green=$(grep '^lint-go-advisories: ' <<<"$out")
  one='(^|[^0-9])1 entry'
  if [ "$greens" -ne 1 ]; then fail "$name" "exit=$rc; $greens lines start with 'lint-go-advisories: ', wanted 1" "$out"
  elif ! [[ "$green" =~ $one ]]; then fail "$name" "exit=$rc; the all-green line does not say '1 entry' was checked" "$out"
  elif grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; a line starts with '::error' where the entry holds" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

# 2: a folder with no entry passes: exit 0, one all-green line that counts 0 entries, no ::error line.
# The folder is empty on every day Go's database names the functions of every advisory, and
# that day must not read as a fault. "0 entries" with no digit right before it, as in case 1.
name="a folder with no entry passes: one all-green line saying 0 entries were checked, no ::error line"
if fresh "$name"; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  greens=$(grep -c '^lint-go-advisories: ' <<<"$out")
  green=$(grep '^lint-go-advisories: ' <<<"$out")
  none='(^|[^0-9])0 entries'
  if [ "$greens" -ne 1 ]; then fail "$name" "exit=$rc; $greens lines start with 'lint-go-advisories: ', wanted 1" "$out"
  elif ! [[ "$green" =~ $none ]]; then fail "$name" "exit=$rc; the all-green line does not say '0 entries' were checked" "$out"
  elif grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; a line starts with '::error' where the folder holds no entry" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-go-advisories tests passed"
