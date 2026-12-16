#!/usr/bin/env bash
# base-tree.sh <base-ref> <out-dir>
#
# The base of a pull request or of a push to main, as files: the one extraction
# the checks that compare against it share (requirements check, finding F8).
# Run anywhere inside a git checkout; a relative <out-dir> is read from the
# caller's directory. The base is the merge base of <base-ref> and HEAD, not
# the tip of <base-ref>: what the base branch gained after a pull request
# branched off is no change of the pull request's. For a push that is a
# fast-forward from <base-ref>, the two are the same commit. image/,
# catalogue-policy.yaml, triage/vex/ and chart/ of that commit, each only if
# the commit has it, are written under <out-dir> (chart/ for lint-compat.sh,
# which compares the compat decisions with the base; findings F17, F20),
# which must not exist or be empty, and the commit id is printed. Every file is the commit's blob byte for byte: no git attribute
# and no line-end setting drops or changes one, and the checkout's index and
# work tree are neither read nor written.
#
# Exit codes: 0 the paths are written and the id printed; 1 there is no base
# tree (no checkout, no merge base, none of the four paths in it, a symlink
# or a submodule at or under them or at triage, or a failed extraction): one
# ::error:: line, no id, and <out-dir> is left absent or empty; 2 wrong usage,
# or an <out-dir> that is not a new or empty directory, which is not touched.
# git's or another command's own message may stand beside the ::error:: line.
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

git rev-parse --show-toplevel > /dev/null || die 1 "not inside a git checkout"
id=$(git merge-base -- "$ref" HEAD) \
  || die 1 "no merge base of $ref and HEAD: an unknown ref, unrelated histories, or a shallow clone without it"
mapfile -d '' -t entries < <(git ls-tree -r -z --full-tree "$id" image catalogue-policy.yaml triage/vex chart)
wait $! || die 1 "the tree of the merge base $id cannot be read"
# triage/vex lists nothing when triage itself is not a directory
triage=$(git ls-tree --full-tree "$id" triage) || die 1 "the tree of the merge base $id cannot be read"
case "$triage" in "120000 "*|"160000 "*)
  die 1 "the merge base $id holds a symlink or a submodule at 'triage': triage/vex cannot be read from it" ;;
esac
[ "${#entries[@]}" -gt 0 ] || die 1 "the merge base $id holds none of image/, catalogue-policy.yaml, triage/vex/ and chart/"
for entry in "${entries[@]}"; do # each '<mode> <type> <id><tab><path>'
  path=${entry#*$'\t'}
  case "$entry" in
    "100644 blob "*|"100664 blob "*|"100755 blob "*) ;;
    *) die 1 "the merge base $id holds a symlink or a submodule at ${path@Q}: only a regular file can be extracted" ;;
  esac
  # git makes no such path; one written by hand would leave <out-dir>
  case "/$path/" in */../*) die 1 "the merge base $id holds a path with '..' in it: ${path@Q}" ;; esac
done

clean() { # what was extracted is removed, and <out-dir> too if this run created it
  [ ! -d "$out" ] || find "$out/" -mindepth 1 -delete
  [ "$created" = no ] || [ ! -d "$out" ] || rmdir "$out"
}
trap clean EXIT
mkdir -p "$out" || die 1 "$2 cannot be created"
for entry in "${entries[@]}"; do
  read -r mode _ blob <<<"${entry%%$'\t'*}"
  path=$out/${entry#*$'\t'}
  { mkdir -p "${path%/*}" && git cat-file blob "$blob" > "$path" && { [ "$mode" != 100755 ] || chmod +x "$path"; }; } \
    || die 1 "the merge base $id cannot be extracted to $2"
done
trap - EXIT
printf '%s\n' "$id"
