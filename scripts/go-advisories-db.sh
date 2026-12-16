#!/usr/bin/env bash
# go-advisories-db.sh <folder> <database directory>
#
# The hand-written Go advisories written into a directory as a Go
# vulnerability database (Req 6.69; FR-5, task 23.4). The build writes the
# folder triage/go-advisories/ into an empty directory, a database of its
# own: govulncheck reads it as a second lookup, with -db file://<that
# directory>, beside its own database, whose address the build never writes,
# and the report joins the two by alias (ADR 0007, amendment of 2026-12-15,
# the owner's option A). It writes the form govulncheck reads, the shapes of
# x/vulndb's internal/database and of govulncheck v1.6.0's internal/client:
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
# the script with its exit code. A merge that fails while the index files
# are written leaves the database as it was: they are written beside the old
# ones first, and only once all three are whole are our ID files copied and
# the new index files moved into place.
#
# Before anything else, an id the database already holds as ID/<id>.json is
# refused: exit 1, one ::error:: line naming the id and the directory, the
# database untouched. A second run on the same directory would otherwise read
# our merged entry as Go's in the alias check below, and the copy would
# overwrite it.
#
# Before the merge, an entry of ours is left out when an entry of the
# database shares one of its aliases and names at least one function: the
# functions come from Go's entry where it has them (FR-5), and ours is then
# to be deleted. One ::notice:: line names both ids and says so. The
# database's entries are found through the aliases of index/vulns.json and
# read from their ID files. The rule holds for a directory that holds Go's
# entries; the build's directory is empty, so there it is not reached, and
# scripts/go-function-report.sh makes the same choice by alias.
#
# Exit 0 with one line naming how many entries were merged into the
# directory, also 0: an empty folder, the usual state once Go's database
# names the functions of every advisory, or every entry left out, leaves the
# database as it was.
# Exit 2, with one ::error:: line and nothing written, when it is not given
# exactly two arguments.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "::error::go-advisories-db: usage: go-advisories-db.sh <folder> <database directory> (Req 6.69)"
  exit 2
fi
FOLDER="$1"
DB="$2"

# merged <n>: the closing line.
merged() {
  if [ "$1" -eq 1 ]; then what="1 entry"; else what="$1 entries"; fi
  echo "go-advisories-db: ${what} merged into ${DB} (Req 6.69)"
}

# Without nullglob the unmatched pattern of an empty folder would reach jq as
# a file name.
shopt -s nullglob
for f in "$FOLDER"/*.json; do
  id=$(jq -r '.id' "$f")
  if [ -e "$DB/ID/$id.json" ]; then
    echo "::error::go-advisories-db: the database directory ${DB} already holds ID/${id}.json; nothing was merged (Req 6.69)"
    exit 1
  fi
done

kept=()
for f in "$FOLDER"/*.json; do
  id=$(jq -r '.id' "$f")
  named=""
  if [ -f "$DB/index/vulns.json" ]; then
    for theirs in $(jq -r --slurpfile ours "$f" \
        '.[] | select(any(.aliases[]?; IN($ours[0].aliases[]))) | .id' "$DB/index/vulns.json"); do
      if jq -e 'any(.affected[]?.ecosystem_specific.imports[]?; (.symbols // []) | length > 0)' \
          "$DB/ID/$theirs.json" >/dev/null; then
        named="$theirs"
        break
      fi
    done
  fi
  if [ -n "$named" ]; then
    echo "::notice::go-advisories-db: Go's entry ${named} shares an alias with ${id} and names its functions, so ${id} is left out; delete ${f} (Req 6.69)"
    continue
  fi
  kept+=("$f")
done
# With no entry kept there is nothing to merge, and jq given no file would
# read standard input.
[ "${#kept[@]}" -gt 0 ] || { merged 0; exit 0; }

mkdir -p "$DB/ID" "$DB/index"

# old <index file>: the file to read the database's index from, /dev/null
# where it has none yet. It is read with --slurpfile, never passed as an
# argument: Go's modules.json is larger than one argument may be.
old() { if [ -f "$DB/index/$1" ]; then echo "$DB/index/$1"; else echo /dev/null; fi; }
# new <index file> <command...>: the command's output written as
# <index file>.new beside the index it reads, since the shell would empty the
# index before jq read it. The .new files are removed on any exit, so a
# failed write leaves none behind; after the moves below none is left.
written=()
trap 'rm -f "${written[@]}"' EXIT
new() { local f="$DB/index/$1.new"; shift; written+=("$f"); "$@" > "$f"; }

# The times are compared as text: RFC 3339 in UTC sorts by time, to the
# second.
new db.json jq -n --slurpfile old "$(old db.json)" \
  '{modified: ([($old[0] // {}).modified // empty, (inputs | .modified)] | max)}' \
  "${kept[@]}"

# A fix is a version without a leading v, as the ranges write it, compared by
# its numbers; Go's database leaves "fixed" out where a module has no fix.
new modules.json jq -n --slurpfile old "$(old modules.json)" '
  def latest_fixed:
    [.ranges[].events[] | .fixed // empty]
    | max_by(sub("[-+].*$"; "") | split(".") | map(tonumber));
  ($old[0] // [])
  + [inputs as $e | $e.affected[]
     | {path: .package.name,
        vulns: [{id: $e.id, modified: $e.modified} + (latest_fixed | if . then {fixed: .} else {} end)]}]
  | group_by(.path)
  | map({path: .[0].path, vulns: (map(.vulns[]) | sort_by(.id))})
' "${kept[@]}"

new vulns.json jq -n --slurpfile old "$(old vulns.json)" \
  '($old[0] // []) + [inputs | {id, modified, aliases}] | sort_by(.id)' \
  "${kept[@]}"

for f in "${kept[@]}"; do
  cp "$f" "$DB/ID/$(jq -r '.id' "$f").json"
done
for f in db.json modules.json vulns.json; do
  mv "$DB/index/$f.new" "$DB/index/$f"
done

merged "${#kept[@]}"
