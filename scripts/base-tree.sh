#!/usr/bin/env bash
# base-tree.sh <base-ref> <out-dir>
#
# The base of a pull request, as files: the one extraction the checks that
# compare against it share (requirements check, finding F8). Run anywhere
# inside a git checkout; a relative <out-dir> is read from the caller's
# directory. The base is the merge base of <base-ref> and HEAD, not the tip
# of <base-ref>: what the base branch gained after the pull request branched
# off is no change of the pull request's. image/, catalogue-policy.yaml and
# triage/vex/ of that commit, each only if the commit has it, are written
# under <out-dir>, which must not exist or be empty, and the commit id is
# printed.
#
# Exit codes: 0 the paths are written and the id printed; 1 there is no base
# tree (no checkout, no merge base, none of the three paths in it, or a
# failed extraction): one ::error:: line, no id, and <out-dir> is left absent
# or empty; 2 wrong usage, or an <out-dir> that is not a new or empty
# directory, which is not touched. git's or tar's own message may stand
# beside the ::error:: line.
set -euo pipefail

die() { echo "::error::base-tree: $2" >&2; exit "$1"; } # <exit code> <message>

[ $# -eq 2 ] || { echo "usage: base-tree.sh <base-ref> <out-dir>" >&2; exit 2; }
ref=$1
case "$2" in /*) out=$2 ;; *) out=$PWD/$2 ;; esac

created=yes
if [ -e "$out" ] || [ -L "$out" ]; then
  created=no
  # a directory that cannot be listed is not known to be empty
  { [ -d "$out" ] && held=$(ls -A "$out") && [ -z "$held" ]; } \
    || die 2 "$2 is not a new or empty directory; nothing is written"
fi

top=$(git rev-parse --show-toplevel) || die 1 "not inside a git checkout"
id=$(git merge-base -- "$ref" HEAD) \
  || die 1 "no merge base of $ref and HEAD: an unknown ref, unrelated histories, or a shallow clone without it"
found=$(git ls-tree --full-tree --name-only "$id" image catalogue-policy.yaml triage/vex) \
  || die 1 "the tree of the merge base $id cannot be read"
[ -n "$found" ] || die 1 "the merge base $id holds none of image/, catalogue-policy.yaml and triage/vex/"
mapfile -t paths <<<"$found"

clean() { # what was extracted is removed, and <out-dir> too if this run created it
  [ ! -d "$out" ] || find "$out/" -mindepth 1 -delete
  [ "$created" = no ] || [ ! -d "$out" ] || rmdir "$out"
}
trap clean EXIT
mkdir -p "$out" || die 1 "$2 cannot be created"
git -C "$top" archive "$id" "${paths[@]}" | tar -x -C "$out" \
  || die 1 "the merge base $id cannot be extracted to $2"
trap - EXIT
printf '%s\n' "$id"
