#!/usr/bin/env bash
# lint-carried.sh [root] (default: the current directory)
#
# The validate-side check that holds every policy file carried from a third
# party under policies/ to its recorded checksum (Req 7.14; FR-17 of track
# kyverno-policy-kinds_20261209, task 22.5). A carried file is upstream's
# text, unedited: the folder holds upstream's files as upstream holds them,
# so a reviewer can compare each with its source, and one changed by hand
# here would be this repository's own text under another's name. Each
# carried folder records one sha256 per file in its SHA256SUMS, sha256sum's
# format ('<sha256>  <file name>'), beside a README.md naming where the files
# come from; this script is thin glue around sha256sum.
#
# It reads <root>/policies/. A carried folder is every directory directly
# under it other than tests/, so a folder whose SHA256SUMS is lost fails on
# every file instead of passing as not carried. A file at the top of
# policies/ is the repository's own and is not judged. In each carried
# folder every file at any depth, whatever its name, but SHA256SUMS and
# README.md at the folder's top must have a line in that folder's SHA256SUMS
# under its path inside the folder, each part of that path letters, digits,
# dot, dash and underscore, and every line of it must name a file of the
# folder whose sha256 it holds.
#
# What it holds today: it finds the carried folders and counts their files,
# SHA256SUMS and README.md at the top not among them, and names each file
# whose sha256 differs from its line in SHA256SUMS, one changed byte enough,
# each file that has no line there, one whose name starts with a dot or in a
# subfolder as well, every file of a folder without SHA256SUMS among them,
# each file a line names that is not in the folder, each line of SHA256SUMS
# not in the form sha256sum writes, by its number, and each file whose path
# holds a character outside that set, for that alone; a root with no
# policies/ folder and a second argument are refused (slices 1 to 10 of
# plan 4.1, conductor/tracks/kyverno-policy-kinds_20261209/plan.md).
#
# Exit 0 with one line on standard output naming how many carried files in
# how many carried folders were held. Exit 1 with one annotation per fault
# on standard output, ::error file=<path relative to root>::lint-carried:
# ... (Req 7.14), naming the file at fault. Exit 2, nothing judged, with one
# usage line on standard error and nothing on standard output, for a root
# with no policies/ folder (read as a root that holds no carried folder, a
# mistyped root would pass over nothing) and for more than one argument (a
# word taken in silence would leave the caller believing it was read).
set -euo pipefail

if [ $# -gt 1 ]; then
  echo "usage: lint-carried.sh [root]" >&2
  exit 2
fi
ROOT="${1:-.}"
if [ ! -d "$ROOT/policies" ]; then
  echo "usage: lint-carried.sh [root]: '$ROOT' has no policies/ folder" >&2
  exit 2
fi
ROOT="${ROOT%/}"

# A line of SHA256SUMS as sha256sum writes it: the sha256, two spaces (its
# text-mode separator), the file's path inside the folder.
CHECKSUM_LINE='^[0-9a-f]{64}  (.+)$'
# A carried file's path inside its folder: each part of it letters, digits,
# dot, dash and underscore, the parts joined by '/'. sha256sum escapes a name
# that holds a backslash or a line break, in SHA256SUMS and in its report,
# so such a name would not read back as the file's path; a name in this set
# never reaches that escaping.
NAME_FORM='^[A-Za-z0-9._-]+(/[A-Za-z0-9._-]+)*$'

shopt -s nullglob
held=0
folders=0
faults=0
declare -A listed=() misnamed=()
for dir in "$ROOT"/policies/*/; do
  dir="${dir%/}"
  if [ "${dir##*/}" = tests ]; then continue; fi
  rel="policies/${dir##*/}"
  folders=$((folders + 1))
  # The names SHA256SUMS lists. sha256sum --check reads only the lines there
  # are and passes over a file without one in silence, so each file of the
  # folder is held to this list. A folder whose SHA256SUMS is lost lists
  # nothing, so each of its files is named for want of its line. Only a line
  # in the form sha256sum writes for a plain name, its sha256 in lowercase
  # hex, two spaces, the name, puts that name on the list: sha256sum --check
  # skips a line it cannot read with a warning alone, so a name on such a
  # line would be held to nothing. Each other line is named by its number,
  # on SHA256SUMS, and a file it meant to hold is then named for want of its
  # line. The form is narrower than what sha256sum reads (it also reads
  # uppercase hex, one space, a '*' before the name, a leading backslash
  # before an escaped name), never wider, so no name on the list goes
  # unchecked. A last line without its line break is read as well.
  listed=()
  lines=()
  if [ -f "$dir/SHA256SUMS" ]; then
    n=0
    while IFS= read -r line || [ -n "$line" ]; do
      n=$((n + 1))
      if [[ "$line" =~ $CHECKSUM_LINE ]]; then
        listed["${BASH_REMATCH[1]}"]=1
        lines+=("$line")
      else
        echo "::error file=${rel}/SHA256SUMS::lint-carried: ${rel}/SHA256SUMS: line ${n} is not in the form '<sha256 in lowercase hex>  <file name>' that sha256sum writes for a plain name, the one form this check reads, so it holds no file to its checksum (Req 7.14)"
        faults=$((faults + 1))
      fi
    done <"$dir/SHA256SUMS"
  fi
  # Every entry under the folder but a directory, at any depth and whatever
  # its name, by find, which a shell's * is not: * passes over a name that
  # starts with a dot and over what lies below the folder's top. Each is
  # looked up by its path inside the folder (sub/deep.yaml), as sha256sum
  # run from the folder writes it. SHA256SUMS and README.md are exempt at
  # the folder's top alone. find's own failure ends the script, so a part
  # of the folder it cannot read is never passed over in silence. A file
  # whose path is outside NAME_FORM is named for its name and for nothing
  # else, here or in the check of its line below: one annotation per file.
  misnamed=()
  files=$(find "$dir" ! -type d | sort)
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    path="${file#"$dir"/}"
    case "$path" in SHA256SUMS | README.md) continue ;; esac
    held=$((held + 1))
    if ! [[ "$path" =~ $NAME_FORM ]]; then
      echo "::error file=${rel}/${path}::lint-carried: ${rel}/${path}: its path inside the folder holds a character outside letters, digits, dot, dash and underscore (the '/' between its parts aside); sha256sum escapes some such names in SHA256SUMS and in its report, so a carried file is held under a name in that set (Req 7.14)"
      faults=$((faults + 1))
      misnamed["$path"]=1
      continue
    fi
    if [ -z "${listed[$path]:-}" ]; then
      echo "::error file=${rel}/${path}::lint-carried: ${rel}/${path}: has no line in ${rel}/SHA256SUMS, so no checksum holds it to upstream's text; a carried file gets its line when it is copied from upstream (Req 7.14)"
      faults=$((faults + 1))
    fi
  done <<<"$files"
  # Each readable line of SHA256SUMS, held to its file one line at a time.
  # The name is the one this script read from the line, never one read out
  # of sha256sum's report: that report is text for people, and how it
  # writes a name differs between coreutils releases (the runner's quotes a
  # name holding a space, validate run 49712533315 on #543). A file whose
  # line names no readable regular file in the folder is named for that;
  # otherwise sha256sum --check --status, given that one line from inside
  # the folder, answers by its exit status alone whether the sha256 differs.
  for line in "${lines[@]}"; do
    [[ "$line" =~ $CHECKSUM_LINE ]]
    name="${BASH_REMATCH[1]}"
    # A file named for its name above has its one annotation already.
    [ -z "${misnamed[$name]:-}" ] || continue
    if [ ! -f "$dir/$name" ] || [ ! -r "$dir/$name" ]; then
      echo "::error file=${rel}/${name}::lint-carried: ${rel}/${name}: is named by a line of ${rel}/SHA256SUMS but is not in the folder, or cannot be read; a carried file taken away takes its line along (Req 7.14)"
      faults=$((faults + 1))
    elif ! (cd "$dir" && printf '%s\n' "$line" | sha256sum --check --status 2>/dev/null); then
      echo "::error file=${rel}/${name}::lint-carried: ${rel}/${name}: differs from its recorded checksum in ${rel}/SHA256SUMS; a carried file is upstream's text, unedited: restore it from upstream at the commit its folder records (Req 7.14)"
      faults=$((faults + 1))
    fi
  done
done
[ "$faults" -eq 0 ] || exit 1

echo "lint-carried: ${held} file(s) in ${folders} carried folder(s) match their recorded checksums (Req 7.14)"
