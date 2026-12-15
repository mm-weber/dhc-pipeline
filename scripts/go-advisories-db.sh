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
# A directory that already holds a database keeps its ID files as they are;
# ours are added beside them and each index file is merged: modules by path,
# each module's vulns by id; vulns by id; db.json the later modified. An
# index the directory does not hold yet is read as empty, so an empty
# directory gets the form created. Entries are read with jq and are taken to
# hold to scripts/lint-go-advisories.sh. Any jq, cp or mv that fails ends
# the script with its exit code.
set -euo pipefail

FOLDER="$1"
DB="$2"

mkdir -p "$DB/ID" "$DB/index"
for f in "$FOLDER"/*.json; do
  cp "$f" "$DB/ID/$(jq -r '.id' "$f").json"
done

# old <index file>: the file to read the database's index from, /dev/null
# where it has none yet. It is read with --slurpfile, never passed as an
# argument: Go's modules.json is larger than one argument may be.
old() { if [ -f "$DB/index/$1" ]; then echo "$DB/index/$1"; else echo /dev/null; fi; }
# put <index file> <command...>: the command's output written beside the
# index it reads and moved over it only once the command has succeeded, since
# the shell would empty the file before jq read it, and a failed jq must not
# leave the index empty.
put() { local f="$DB/index/$1"; shift; "$@" > "$f.new"; mv "$f.new" "$f"; }

# The times are compared as text: RFC 3339 in UTC sorts by time, to the
# second.
put db.json jq -n --slurpfile old "$(old db.json)" \
  '{modified: ([($old[0] // {}).modified // empty, (inputs | .modified)] | max)}' \
  "$FOLDER"/*.json

# A fix is a version without a leading v, as the ranges write it, compared by
# its numbers; Go's database leaves "fixed" out where a module has no fix.
put modules.json jq -n --slurpfile old "$(old modules.json)" '
  def latest_fixed:
    [.ranges[].events[] | .fixed // empty]
    | max_by(sub("[-+].*$"; "") | split(".") | map(tonumber));
  ($old[0] // [])
  + [inputs as $e | $e.affected[]
     | {path: .package.name,
        vulns: [{id: $e.id, modified: $e.modified} + (latest_fixed | if . then {fixed: .} else {} end)]}]
  | group_by(.path)
  | map({path: .[0].path, vulns: (map(.vulns[]) | sort_by(.id))})
' "$FOLDER"/*.json

put vulns.json jq -n --slurpfile old "$(old vulns.json)" \
  '($old[0] // []) + [inputs | {id, modified, aliases}] | sort_by(.id)' \
  "$FOLDER"/*.json
