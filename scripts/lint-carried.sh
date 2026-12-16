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
# folder every file but SHA256SUMS and README.md must have a line in that
# folder's SHA256SUMS, and every line of it must name a file of the folder
# whose sha256 it holds.
#
# What it holds today: it finds the carried folders and counts their files,
# SHA256SUMS and README.md not among them, and names each file whose sha256
# differs from its line in SHA256SUMS, one changed byte enough (slices 1 and
# 2 of plan 4.1, conductor/tracks/kyverno-policy-kinds_20261209/plan.md). A
# file without its line and a line without its file are not named yet: they
# come one slice each.
#
# Exit 0 with one line on standard output naming how many carried files in
# how many carried folders were held. Exit 1 with one annotation per fault
# on standard output, ::error file=<path relative to root>::lint-carried:
# ... (Req 7.14), naming the file at fault.
set -euo pipefail

ROOT="${1:-.}"
ROOT="${ROOT%/}"

shopt -s nullglob
held=0
folders=0
faults=0
for dir in "$ROOT"/policies/*/; do
  dir="${dir%/}"
  if [ "${dir##*/}" = tests ]; then continue; fi
  rel="policies/${dir##*/}"
  folders=$((folders + 1))
  for file in "$dir"/*; do
    [ -f "$file" ] || continue
    case "${file##*/}" in SHA256SUMS | README.md) continue ;; esac
    held=$((held + 1))
  done
  # sha256sum checks every line of SHA256SUMS from inside the folder, where
  # its file names are; with --quiet it prints '<file>: FAILED' for each
  # file whose sha256 differs and nothing for one that matches. Its exit and
  # its standard error, a count of the failures, are not passed through:
  # each failure becomes one annotation here.
  checked=$(cd "$dir" && sha256sum --check --quiet SHA256SUMS 2>/dev/null) || true
  while IFS= read -r line; do
    case "$line" in
      *': FAILED')
        echo "::error file=${rel}/${line%: FAILED}::lint-carried: ${rel}/${line%: FAILED}: differs from its recorded checksum in ${rel}/SHA256SUMS; a carried file is upstream's text, unedited: restore it from upstream at the commit its folder records (Req 7.14)"
        faults=$((faults + 1))
        ;;
    esac
  done <<<"$checked"
done
[ "$faults" -eq 0 ] || exit 1

echo "lint-carried: ${held} file(s) in ${folders} carried folder(s) match their recorded checksums (Req 7.14)"
