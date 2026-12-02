#!/usr/bin/env bash
# go-candidates.sh <dir>
#
# The candidates for govulncheck in an exported image filesystem (finding
# F21, Req 6.13): every regular file below <dir> whose first four bytes are
# the ELF magic (0x7f 'E' 'L' 'F'), whatever its size or name. Printed one per
# line, the path below <dir>, sorted (LC_ALL=C). Symlinks are not followed. A
# <dir> that does not exist or cannot be read: exit 2 by name. A file inside
# that cannot be read, or a directory inside that cannot be walked: exit 1 by
# name, never skipped; the ELF files that were read are still printed, sorted,
# so a caller can still check them. Every failure is an ::error::go-candidates:
# line on stderr; an exit 2 leaves stdout empty.
set -uo pipefail
die() { echo "::error::go-candidates: $2" >&2; exit "$1"; } # <exit code> <message>

[ $# -eq 1 ] || die 2 "usage: go-candidates.sh <dir>"
DIR=$1
[ "$DIR" = / ] || DIR=${DIR%/}   # find prints dir/ + name, so x/ would list x//name
[ -d "$DIR" ] || die 2 "$DIR: no such directory"
{ [ -r "$DIR" ] && [ -x "$DIR" ]; } || die 2 "$DIR: cannot be read"

LIST=$(mktemp); ERRS=$(mktemp)
trap 'rm -f "$LIST" "$ERRS"' EXIT
# find -P (the default) does not follow symlinks; -type f is regular files only.
find "$DIR" -type f -print0 > "$LIST" 2> "$ERRS"; FIND_RC=$?

BAD=0
while IFS= read -r line; do
  echo "::error::go-candidates: $line" >&2; BAD=1
done < "$ERRS"
[ "$FIND_RC" -eq 0 ] || BAD=1

FOUND=()
while IFS= read -r -d '' f; do
  if [ ! -r "$f" ] || ! hex=$(head -c 4 -- "$f" | od -An -tx1); then
    echo "::error::go-candidates: $f: cannot be read" >&2; BAD=1; continue
  fi
  [ "${hex//[[:space:]]/}" = 7f454c46 ] && FOUND+=("${f#"$DIR"/}")
done < "$LIST"

[ ${#FOUND[@]} -eq 0 ] || printf '%s\n' "${FOUND[@]}" | LC_ALL=C sort
[ "$BAD" -eq 0 ] || exit 1
