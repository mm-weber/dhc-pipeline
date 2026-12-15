#!/usr/bin/env bash
# go-advisories-db.sh <folder> <database directory>
#
# The hand-written Go advisories merged into a directory of Go's
# vulnerability database (Req 6.69; FR-5, task 23.4). Phase 4 merges the
# folder triage/go-advisories/ into Go's database, so that one govulncheck
# run, with -db file://<database directory>, reads both and the report has
# one list to read (ADR 0007, decision 2). It writes the form govulncheck
# reads, the shapes of x/vulndb's internal/database and of govulncheck
# v1.6.0's internal/client:
#
#   ID/<id>.json         each entry as it is
#   index/db.json        {"modified"}: the latest modified of all entries
#   index/modules.json   per module, sorted by path, {"path", "vulns"}; each
#                        vuln {"id", "modified", "fixed"}, sorted by id,
#                        fixed the latest fix of the entry's ranges
#   index/vulns.json     per entry, sorted by id, {"id", "modified", "aliases"}
#
# The index files are written from the folder's entries alone, so the
# database directory is one that holds nothing yet. Entries are read with jq
# and are taken to hold to scripts/lint-go-advisories.sh. Any jq or cp that
# fails ends the script with its exit code.
set -euo pipefail

FOLDER="$1"
DB="$2"

mkdir -p "$DB/ID" "$DB/index"
for f in "$FOLDER"/*.json; do
  cp "$f" "$DB/ID/$(jq -r '.id' "$f").json"
done

# The times are compared as text: RFC 3339 in UTC sorts by time, to the
# second.
jq -s '{modified: (map(.modified) | max)}' "$FOLDER"/*.json > "$DB/index/db.json"

# A fix is a version without a leading v, as the ranges write it, compared by
# its numbers; Go's database leaves "fixed" out where a module has no fix.
jq -s '
  def latest_fixed:
    [.ranges[].events[] | .fixed // empty]
    | max_by(sub("[-+].*$"; "") | split(".") | map(tonumber));
  [.[] as $e | $e.affected[]
   | {path: .package.name,
      vuln: ({id: $e.id, modified: $e.modified} + (latest_fixed | if . then {fixed: .} else {} end))}]
  | group_by(.path)
  | map({path: .[0].path, vulns: (map(.vuln) | sort_by(.id))})
' "$FOLDER"/*.json > "$DB/index/modules.json"

jq -s 'map({id, modified, aliases}) | sort_by(.id)' "$FOLDER"/*.json > "$DB/index/vulns.json"
