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

# go_7047, go_6609: two real entries of Go's database, as golang/vulndb's data/osv holds them
# (e5e5193, 2026-12-11), byte for byte; those files end without a newline, so none is added.
# GO-2026-7047 is Go's entry for openfga's advisory and names no function: its ecosystem_specific is
# empty. GO-2026-6609 is one of another module, stdlib. Their modified is the zero time the repository
# holds; the served database fills it from its history.
go_7047() {
  printf '%s' "$(cat <<'JSON'
{
  "schema_version": "1.3.1",
  "id": "GO-2026-7047",
  "modified": "0001-01-01T00:00:00Z",
  "published": "0001-01-01T00:00:00Z",
  "aliases": [
    "CVE-2026-137181",
    "GHSA-637h-v79h-mvqf"
  ],
  "summary": "OpenFGA: Request timeouts can cause OpenFGA to grant unauthorized access in github.com/openfga/openfga",
  "details": "OpenFGA: Request timeouts can cause OpenFGA to grant unauthorized access in github.com/openfga/openfga",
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
      "ecosystem_specific": {}
    }
  ],
  "references": [
    {
      "type": "ADVISORY",
      "url": "https://github.com/openfga/openfga/security/advisories/GHSA-637h-v79h-mvqf"
    },
    {
      "type": "ADVISORY",
      "url": "https://nvd.nist.gov/vuln/detail/CVE-2026-137181"
    },
    {
      "type": "FIX",
      "url": "https://github.com/openfga/openfga/commit/9b420733fc2ef7607e3287405ebaad144c90775e"
    },
    {
      "type": "WEB",
      "url": "https://github.com/openfga/openfga/releases/tag/v1.23.0"
    }
  ],
  "database_specific": {
    "url": "https://pkg.go.dev/vuln/GO-2026-7047",
    "review_status": "UNREVIEWED"
  }
}
JSON
)"
}
go_6609() {
  printf '%s' "$(cat <<'JSON'
{
  "schema_version": "1.3.1",
  "id": "GO-2026-6609",
  "modified": "0001-01-01T00:00:00Z",
  "published": "0001-01-01T00:00:00Z",
  "aliases": [
    "CVE-2026-78667"
  ],
  "summary": "Lack of limit on size of parsed Range headers in net/http",
  "details": "When parsing a Range header containing a large number of small ranges, FileServer(FS), ServeContent, and ServeFile(FS) can consume an excessive amount of CPU.",
  "affected": [
    {
      "package": {
        "name": "stdlib",
        "ecosystem": "Go"
      },
      "ranges": [
        {
          "type": "SEMVER",
          "events": [
            {
              "introduced": "0"
            },
            {
              "fixed": "1.26.9"
            },
            {
              "introduced": "1.27.0-0"
            },
            {
              "fixed": "1.27.2"
            }
          ]
        }
      ],
      "ecosystem_specific": {
        "imports": [
          {
            "path": "net/http",
            "symbols": [
              "ServeContent",
              "ServeFile",
              "ServeFileFS",
              "fileHandler.ServeHTTP",
              "fileTransport.RoundTrip",
              "parseRange"
            ]
          }
        ]
      }
    }
  ],
  "references": [
    {
      "type": "FIX",
      "url": "https://go.dev/cl/847309"
    },
    {
      "type": "REPORT",
      "url": "https://go.dev/issue/81858"
    },
    {
      "type": "WEB",
      "url": "https://groups.google.com/g/golang-announce/c/U2fTuyDJznI"
    }
  ],
  "credits": [
    {
      "name": "Jakub Ciolek (https://ciolek.dev)"
    }
  ],
  "database_specific": {
    "url": "https://pkg.go.dev/vuln/GO-2026-6609",
    "review_status": "REVIEWED"
  }
}
JSON
)"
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

# 2: into a database that holds the module, openfga's case (Req 6.69): Go's entry for the same
# advisory, GO-2026-7047, names no function, so ours goes in beside it. The database is small but in
# Go's form: GO-2026-7047, GO-2026-6609 of stdlib, and the three index files Go's database writes for
# the two (compact, as json.Marshal writes them). db.json stands for the whole database and is later
# than our entry. After the merge: our entry under ID/, theirs byte for byte as they were;
# modules.json sorted by path, openfga's vulns both entries sorted by id, stdlib's untouched;
# vulns.json all three sorted by id; db.json keeps the later modified; exit 0, no ::error line.
name="into a database that holds openfga: ours added beside GO-2026-7047, theirs unchanged, the index merged, db.json keeps the later modified"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/go-advisories" "$SB/db/ID" "$SB/db/index"
good_entry > "$SB/go-advisories/x_DHC-2026-137181.json"
go_7047 > "$SB/db/ID/GO-2026-7047.json"
go_6609 > "$SB/db/ID/GO-2026-6609.json"
printf '%s' '{"modified":"2026-12-15T12:00:00Z"}' > "$SB/db/index/db.json"
printf '%s' '[{"path":"github.com/openfga/openfga","vulns":[{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","fixed":"1.23.0"}]},{"path":"stdlib","vulns":[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","fixed":"1.27.2"}]}]' > "$SB/db/index/modules.json"
printf '%s' '[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-78667"]},{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"]}]' > "$SB/db/index/vulns.json"
out=$("$MERGE" "$SB/go-advisories" "$SB/db" 2>&1); rc=$?
db_want='{"modified": "2026-12-15T12:00:00Z"}'
modules_want='[{"path": "github.com/openfga/openfga", "vulns": [{"id": "GO-2026-7047", "modified": "0001-01-01T00:00:00Z", "fixed": "1.23.0"}, {"id": "x_DHC-2026-137181", "modified": "2026-12-15T00:00:00Z", "fixed": "1.23.0"}]}, {"path": "stdlib", "vulns": [{"id": "GO-2026-6609", "modified": "0001-01-01T00:00:00Z", "fixed": "1.27.2"}]}]'
vulns_want='[{"id": "GO-2026-6609", "modified": "0001-01-01T00:00:00Z", "aliases": ["CVE-2026-78667"]}, {"id": "GO-2026-7047", "modified": "0001-01-01T00:00:00Z", "aliases": ["CVE-2026-137181", "GHSA-637h-v79h-mvqf"]}, {"id": "x_DHC-2026-137181", "modified": "2026-12-15T00:00:00Z", "aliases": ["CVE-2026-137181", "GHSA-637h-v79h-mvqf"]}]'
if grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the entry merges" "$out"
elif ! holds "$SB/db/ID/x_DHC-2026-137181.json" "$(good_entry)"; then fail "$name" "exit=$rc; ID/x_DHC-2026-137181.json is not there or is not the entry" "$out"
elif ! cmp -s <(go_7047) "$SB/db/ID/GO-2026-7047.json"; then fail "$name" "exit=$rc; ID/GO-2026-7047.json is not byte for byte as it was" "$out"
elif ! cmp -s <(go_6609) "$SB/db/ID/GO-2026-6609.json"; then fail "$name" "exit=$rc; ID/GO-2026-6609.json is not byte for byte as it was" "$out"
elif ! holds "$SB/db/index/modules.json" "$modules_want"; then fail "$name" "exit=$rc; index/modules.json is not there or does not hold $modules_want" "$out" "--- index/modules.json:" "$(cat "$SB/db/index/modules.json" 2>&1)"
elif ! holds "$SB/db/index/vulns.json" "$vulns_want"; then fail "$name" "exit=$rc; index/vulns.json is not there or does not hold $vulns_want" "$out" "--- index/vulns.json:" "$(cat "$SB/db/index/vulns.json" 2>&1)"
elif ! holds "$SB/db/index/db.json" "$db_want"; then fail "$name" "exit=$rc; index/db.json is not there or does not hold $db_want" "$out" "--- index/db.json:" "$(cat "$SB/db/index/db.json" 2>&1)"
else expect "$name" 0 "$rc" "$out"; fi

# 3: Go's entry for the same advisory names a function, so ours is left out (Req 6.69: the functions
# come from Go's entry, and otherwise from ours). GO-2026-7047 shares the alias CVE-2026-137181 with
# ours. The real one names no function, so this case gives it one import and one symbol (internal/graph,
# union, one of the seventeen functions of the fix), as Go's entry may come to name them. The database
# is that of case 2 with this GO-2026-7047, and a db.json earlier than our entry, so that ours read into
# the index would show there too. After the merge: no ID/x_DHC-2026-137181.json, Go's ID files byte for
# byte as they were, the three index files holding what they held, exactly one ::notice line naming both
# ids and saying to delete our entry, ending with (Req 6.69); exit 0, no ::error line.
name="Go's entry names a function: ours left out, the database as it was, one ::notice naming both ids and saying to delete ours"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/go-advisories" "$SB/db/ID" "$SB/db/index"
good_entry > "$SB/go-advisories/x_DHC-2026-137181.json"
go_7047 | jq -c '.affected[0].ecosystem_specific = {imports: [{path: "github.com/openfga/openfga/internal/graph", symbols: ["union"]}]}' > "$SB/db/ID/GO-2026-7047.json"
go_6609 > "$SB/db/ID/GO-2026-6609.json"
printf '%s' '{"modified":"2026-12-14T12:00:00Z"}' > "$SB/db/index/db.json"
printf '%s' '[{"path":"github.com/openfga/openfga","vulns":[{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","fixed":"1.23.0"}]},{"path":"stdlib","vulns":[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","fixed":"1.27.2"}]}]' > "$SB/db/index/modules.json"
printf '%s' '[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-78667"]},{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"]}]' > "$SB/db/index/vulns.json"
cp -R "$SB/db" "$SB/before"
out=$("$MERGE" "$SB/go-advisories" "$SB/db" 2>&1); rc=$?
changed=""
for f in db modules vulns; do holds "$SB/db/index/$f.json" "$(cat "$SB/before/index/$f.json")" || changed="$changed index/$f.json"; done
notices=$(grep -c '^::notice' <<<"$out")
said=0
while IFS= read -r line; do
  [[ "$line" == "::notice::go-advisories-db: "*" (Req 6.69)" && "$line" == *x_DHC-2026-137181* && "$line" == *GO-2026-7047* && "$line" == *delete* ]] && said=$((said + 1))
done <<<"$out"
if grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; an ::error line where ours is only left out" "$out"
elif [ -e "$SB/db/ID/x_DHC-2026-137181.json" ]; then fail "$name" "exit=$rc; ID/x_DHC-2026-137181.json is there, where Go's entry names its functions" "$out"
elif ! cmp -s "$SB/before/ID/GO-2026-7047.json" "$SB/db/ID/GO-2026-7047.json"; then fail "$name" "exit=$rc; ID/GO-2026-7047.json is not byte for byte as it was" "$out"
elif ! cmp -s "$SB/before/ID/GO-2026-6609.json" "$SB/db/ID/GO-2026-6609.json"; then fail "$name" "exit=$rc; ID/GO-2026-6609.json is not byte for byte as it was" "$out"
elif [ -n "$changed" ]; then fail "$name" "exit=$rc; these index files do not hold what they held, though ours is left out:$changed" "$out"
elif [ "$notices" -ne 1 ]; then fail "$name" "exit=$rc; $notices lines start with '::notice', wanted 1" "$out"
elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; no line starts with '::notice::go-advisories-db: ', holds x_DHC-2026-137181, GO-2026-7047 and 'delete', and ends with ' (Req 6.69)'" "$out"
else expect "$name" 0 "$rc" "$out"; fi

# 4: an id the database already holds is refused (Req 6.69): a second run on the same directory, or a
# clash with an entry of that id. The database is the one case 2 ends with: GO-2026-7047, GO-2026-6609,
# ours, and the index files holding all three. The run must not overwrite ours, nor add it to the index
# a second time: exit 1, exactly one line starting with ::error, of the shape
# ::error::go-advisories-db: ..., naming the id and the database directory, and every file of the
# database byte for byte as it was, none added (diff -r), so that nothing is left half merged.
name="an id the database already holds is refused: exit 1, one ::error line naming the id and the directory, the database byte for byte as it was"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/go-advisories" "$SB/db/ID" "$SB/db/index"
good_entry > "$SB/go-advisories/x_DHC-2026-137181.json"
good_entry > "$SB/db/ID/x_DHC-2026-137181.json"
go_7047 > "$SB/db/ID/GO-2026-7047.json"
go_6609 > "$SB/db/ID/GO-2026-6609.json"
printf '%s' '{"modified":"2026-12-15T12:00:00Z"}' > "$SB/db/index/db.json"
printf '%s' '[{"path":"github.com/openfga/openfga","vulns":[{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","fixed":"1.23.0"},{"id":"x_DHC-2026-137181","modified":"2026-12-15T00:00:00Z","fixed":"1.23.0"}]},{"path":"stdlib","vulns":[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","fixed":"1.27.2"}]}]' > "$SB/db/index/modules.json"
printf '%s' '[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-78667"]},{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"]},{"id":"x_DHC-2026-137181","modified":"2026-12-15T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"]}]' > "$SB/db/index/vulns.json"
cp -R "$SB/db" "$SB/before"
out=$("$MERGE" "$SB/go-advisories" "$SB/db" 2>&1); rc=$?
errors=$(grep -c '^::error' <<<"$out")
said=0
while IFS= read -r line; do
  [[ "$line" == "::error::go-advisories-db: "* && "$line" == *x_DHC-2026-137181* && "$line" == *"$SB/db"* ]] && said=$((said + 1))
done <<<"$out"
if [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one id the database already holds" "$out"
elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; the ::error line does not start with '::error::go-advisories-db: ' and hold both x_DHC-2026-137181 and $SB/db" "$out"
elif ! d=$(diff -r "$SB/before" "$SB/db" 2>&1); then fail "$name" "exit=$rc; the database is not byte for byte as it was:" "$d" "--- the output:" "$out"
else expect "$name" 1 "$rc" "$out"; fi

# 5: a folder with no entry (Req 6.69): the usual state once Go's database names the functions of every
# advisory, and phase 4 runs the merge on every build, so it must pass and leave Go's database alone.
# The database is the one case 2 starts from: GO-2026-7047, GO-2026-6609 and their three index files.
# Expected: exit 0, no ::error line, every file of the database byte for byte as it was, none added
# (diff -r), and exactly one line holding "go-advisories-db: " that says 0 entries were merged: "0 entries"
# with no digit right before it, and "merged".
name="a folder with no entry: exit 0, Go's database byte for byte as it was, one line saying 0 entries were merged"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/go-advisories" "$SB/db/ID" "$SB/db/index"
go_7047 > "$SB/db/ID/GO-2026-7047.json"
go_6609 > "$SB/db/ID/GO-2026-6609.json"
printf '%s' '{"modified":"2026-12-15T12:00:00Z"}' > "$SB/db/index/db.json"
printf '%s' '[{"path":"github.com/openfga/openfga","vulns":[{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","fixed":"1.23.0"}]},{"path":"stdlib","vulns":[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","fixed":"1.27.2"}]}]' > "$SB/db/index/modules.json"
printf '%s' '[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-78667"]},{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"]}]' > "$SB/db/index/vulns.json"
cp -R "$SB/db" "$SB/before"
out=$("$MERGE" "$SB/go-advisories" "$SB/db" 2>&1); rc=$?
none='(^|[^0-9])0 entries'
said=0
while IFS= read -r line; do
  [[ "$line" == *"go-advisories-db: "* && "$line" =~ $none && "$line" == *merged* ]] && said=$((said + 1))
done <<<"$out"
if grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the folder holds no entry" "$out"
elif ! d=$(diff -r "$SB/before" "$SB/db" 2>&1); then fail "$name" "exit=$rc; Go's database is not byte for byte as it was:" "$d" "--- the output:" "$out"
elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; $said lines hold 'go-advisories-db: ', '0 entries' and 'merged', wanted 1" "$out"
else expect "$name" 0 "$rc" "$out"; fi

# 6: called without the database directory is a usage fault: exit 2, exactly one line starting with
# ::error, of the shape ::error::go-advisories-db: usage ..., and nothing written. The script runs from
# inside the sandbox, so that a file written by a relative path would show there; the sandbox is then
# compared with its copy from before the run (diff -r).
name="called without the database directory: exit 2, one ::error::go-advisories-db: usage line, nothing written"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/work/go-advisories"
good_entry > "$SB/work/go-advisories/x_DHC-2026-137181.json"
cp -R "$SB/work" "$SB/before"
out=$(cd "$SB/work" && "$MERGE" "$SB/work/go-advisories" 2>&1); rc=$?
errors=$(grep -c '^::error' <<<"$out")
if [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1 naming the usage" "$out"
elif ! grep -q '^::error::go-advisories-db: usage' <<<"$out"; then fail "$name" "exit=$rc; no line starts with '::error::go-advisories-db: usage'" "$out"
elif ! d=$(diff -r "$SB/before" "$SB/work" 2>&1); then fail "$name" "exit=$rc; something was written:" "$d" "--- the output:" "$out"
else expect "$name" 2 "$rc" "$out"; fi

# 7, a pin of what the merge does already: a module the database lacks lands in path order (Req 6.69).
# The database holds only GO-2026-6609 of stdlib, with a db.json earlier than our entry. Ours is of
# github.com/openfga/openfga, which sorts before stdlib, so a module appended at the end would show.
# After the merge: ours under ID/, Go's ID file byte for byte as it was; modules.json openfga then
# stdlib; vulns.json GO-2026-6609 then ours; db.json ours, the later modified; exit 0, no ::error line.
name="a module the database lacks lands in path order, before stdlib, and db.json takes the later modified, ours"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/go-advisories" "$SB/db/ID" "$SB/db/index"
good_entry > "$SB/go-advisories/x_DHC-2026-137181.json"
go_6609 > "$SB/db/ID/GO-2026-6609.json"
printf '%s' '{"modified":"2026-12-14T12:00:00Z"}' > "$SB/db/index/db.json"
printf '%s' '[{"path":"stdlib","vulns":[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","fixed":"1.27.2"}]}]' > "$SB/db/index/modules.json"
printf '%s' '[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-78667"]}]' > "$SB/db/index/vulns.json"
out=$("$MERGE" "$SB/go-advisories" "$SB/db" 2>&1); rc=$?
db_want='{"modified": "2026-12-15T00:00:00Z"}'
modules_want='[{"path": "github.com/openfga/openfga", "vulns": [{"id": "x_DHC-2026-137181", "modified": "2026-12-15T00:00:00Z", "fixed": "1.23.0"}]}, {"path": "stdlib", "vulns": [{"id": "GO-2026-6609", "modified": "0001-01-01T00:00:00Z", "fixed": "1.27.2"}]}]'
vulns_want='[{"id": "GO-2026-6609", "modified": "0001-01-01T00:00:00Z", "aliases": ["CVE-2026-78667"]}, {"id": "x_DHC-2026-137181", "modified": "2026-12-15T00:00:00Z", "aliases": ["CVE-2026-137181", "GHSA-637h-v79h-mvqf"]}]'
if grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the entry merges" "$out"
elif ! holds "$SB/db/ID/x_DHC-2026-137181.json" "$(good_entry)"; then fail "$name" "exit=$rc; ID/x_DHC-2026-137181.json is not there or is not the entry" "$out"
elif ! cmp -s <(go_6609) "$SB/db/ID/GO-2026-6609.json"; then fail "$name" "exit=$rc; ID/GO-2026-6609.json is not byte for byte as it was" "$out"
elif ! holds "$SB/db/index/modules.json" "$modules_want"; then fail "$name" "exit=$rc; index/modules.json is not there or does not hold $modules_want" "$out" "--- index/modules.json:" "$(cat "$SB/db/index/modules.json" 2>&1)"
elif ! holds "$SB/db/index/vulns.json" "$vulns_want"; then fail "$name" "exit=$rc; index/vulns.json is not there or does not hold $vulns_want" "$out" "--- index/vulns.json:" "$(cat "$SB/db/index/vulns.json" 2>&1)"
elif ! holds "$SB/db/index/db.json" "$db_want"; then fail "$name" "exit=$rc; index/db.json is not there or does not hold $db_want" "$out" "--- index/db.json:" "$(cat "$SB/db/index/db.json" 2>&1)"
else expect "$name" 0 "$rc" "$out"; fi

# 8: a merge that fails part way leaves the database as it was (Req 6.69). Otherwise the directory is half
# merged: our ID file copied, the index without it, and a re-run refuses it as an id already held (the
# review's finding 5). The failure is made by making index/ read-only (chmod a-w), so no index file can
# be written. Expected: a non-zero exit and every file of the database byte for byte as it was, none added
# (diff -r): no ID file of ours, no *.new. The mode is given back right after the run, so the sandbox can
# be removed. Where the mode does not hold (root writes to it all the same), the case is skipped with a
# note: it would show nothing.
name="a merge that fails part way (index/ read-only) exits non-zero and leaves the database byte for byte as it was"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/go-advisories" "$SB/db/ID" "$SB/db/index"
good_entry > "$SB/go-advisories/x_DHC-2026-137181.json"
go_7047 > "$SB/db/ID/GO-2026-7047.json"
go_6609 > "$SB/db/ID/GO-2026-6609.json"
printf '%s' '{"modified":"2026-12-15T12:00:00Z"}' > "$SB/db/index/db.json"
printf '%s' '[{"path":"github.com/openfga/openfga","vulns":[{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","fixed":"1.23.0"}]},{"path":"stdlib","vulns":[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","fixed":"1.27.2"}]}]' > "$SB/db/index/modules.json"
printf '%s' '[{"id":"GO-2026-6609","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-78667"]},{"id":"GO-2026-7047","modified":"0001-01-01T00:00:00Z","aliases":["CVE-2026-137181","GHSA-637h-v79h-mvqf"]}]' > "$SB/db/index/vulns.json"
cp -R "$SB/db" "$SB/before"
chmod a-w "$SB/db/index"
if ( : > "$SB/db/index/.probe" ) 2>/dev/null; then
  rm -f "$SB/db/index/.probe"; chmod u+w "$SB/db/index"
  echo "skip $name: a read-only directory is written all the same here (root?), so the case would show nothing"
else
  out=$("$MERGE" "$SB/go-advisories" "$SB/db" 2>&1); rc=$?
  chmod u+w "$SB/db/index"
  if [ "$rc" -eq 0 ]; then fail "$name" "exit=0 where no index file could be written" "$out"
  elif ! d=$(diff -r "$SB/before" "$SB/db" 2>&1); then fail "$name" "exit=$rc; the database is not byte for byte as it was:" "$d" "--- the output:" "$out"
  else pass "$name"; fi
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all go-advisories-db tests passed"
