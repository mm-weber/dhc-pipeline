#!/usr/bin/env bash
# status-branch.sh fetch <branch> <dir>
# status-branch.sh commit <branch> <dir> <message>
#
# The one reader and writer of the branch that holds the status data and
# nothing else (Req 6.47, 6.67; task 26.1). It runs in a checkout and uses git
# and that checkout's remote "origin". Tested by scripts/status-branch_test.sh.
#
# fetch   writes the files of <branch>, as origin has it now, into <dir> (no
#         .git). Prints one line on stdout:
#           present <commit sha>   <dir> holds that commit's files
#           absent                 origin has no such branch; <dir> is empty
#         Refused, exit 2: a <dir> that exists and is not an empty directory.
#         Origin cannot be asked, or git fails: exit 1 and never "absent",
#         because a failed read is not a first run.
#
# commit  makes <branch> hold exactly the files of <dir>, as one new commit on
#         origin's tip, or as a first commit without a parent when the branch
#         is absent, and pushes it, never forced. A file no longer in <dir> is
#         gone from the new commit and still in the history. Prints one line on
#         stdout:
#           committed <sha>        the new commit, pushed
#           unchanged <sha>        <dir> equals the tip; no commit, no push
#         Refused, exit 2: <branch> is main or origin's default branch.
#         Refused, exit 1, before anything is pushed: <dir> has no index.json,
#         index.json does not parse or has no .files list, or <dir> lacks a
#         file named under .files[].file.
#         Origin cannot be asked, git fails, or origin rejects the push (its
#         rules, or another writer was first): exit 1, and the branch on origin
#         is as it was.
#
# Wrong arguments or a name git does not take for a branch: exit 2. Every exit 1
# has an ::error:: line naming the branch. Errors and git's own output go to
# stderr. The commit is built in a temporary index, so the checkout's branch,
# index and working tree are never touched. Author and committer are
# github-actions[bot].
set -uo pipefail

usage="usage: status-branch.sh fetch <branch> <dir> | commit <branch> <dir> <message>"
case "$#:${1:-}" in
  3:fetch|4:commit) ;;
  *) echo "$usage" >&2; exit 2 ;;
esac
command=$1 branch=$2 dir=$3 message=${4:-}
ref="refs/heads/$branch"
refuse() { echo "status-branch: $1" >&2; exit 2; }
die() { echo "::error::status-branch: branch ${branch}: $1" >&2; exit 1; }
git check-ref-format "$ref" || refuse "'${branch}' is not a branch name"

work=$(mktemp -d) || die "no temporary directory"
trap 'rm -rf "$work"' EXIT
git_dir=$(git rev-parse --absolute-git-dir) || die "not run in a git checkout"

# git with <dir> as the working tree and an index of its own.
dir_git() { GIT_DIR="$git_dir" GIT_WORK_TREE="$dir" GIT_INDEX_FILE="$work/index" git -C "$dir" "$@"; }

# Sets tip (empty: the branch is absent) and default_ref from origin, and gets
# the tip's commit. ls-remote also lists refs that only end the same, so the
# whole name is compared.
read_origin() {
  local listing
  listing=$(git ls-remote --symref origin HEAD "$ref") || die "origin cannot be asked"
  tip=$(awk -F'\t' -v ref="$ref" '$2 == ref && !/^ref: / { print $1 }' <<<"$listing")
  default_ref=$(awk -F'\t' '$2 == "HEAD" && sub(/^ref: /, "") { print $1 }' <<<"$listing")
  [ -z "$tip" ] || git fetch --quiet --no-tags --no-write-fetch-head --refmap= origin "$ref" >&2 \
    || die "commit ${tip} cannot be fetched from origin"
}

if [ "$command" = fetch ]; then
  if [ -e "$dir" ] && { [ ! -d "$dir" ] || [ -n "$(ls -A "$dir")" ]; }; then
    refuse "'${dir}' is not an empty directory"
  fi
  read_origin
  { mkdir -p "$dir" && dir=$(cd "$dir" && pwd); } || die "'${dir}' cannot be made"
  if [ -z "$tip" ]; then echo absent; exit 0; fi
  { dir_git read-tree "$tip" && dir_git checkout-index --all; } \
    || die "the files of ${tip} cannot be written to ${dir}"
  echo "present $tip"
  exit 0
fi

[ "$branch" != main ] || refuse "never commits to main"
[ -f "$dir/index.json" ] || die "${dir} has no index.json; nothing pushed"
dir=$(cd "$dir" && pwd) || die "${dir} cannot be read; nothing pushed"
# Slurped, so that an empty file is an error too.
names=$(jq -rs 'if length == 1 then .[0].files[].file else error("not one JSON document") end' "$dir/index.json") \
  || die "index.json does not parse or has no list of files; nothing pushed"
while IFS= read -r name; do
  [ -z "$name" ] || [ -f "$dir/$name" ] || die "index.json names ${name}, which ${dir} lacks; nothing pushed"
done <<<"$names"

read_origin
[ -n "$default_ref" ] || die "origin does not say which branch is its default; nothing pushed"
[ "$ref" != "$default_ref" ] || refuse "never commits to origin's default branch ${branch}"

# --force and --sparse: every file, whatever the checkout ignores or leaves out.
{ dir_git add --all --force --sparse . && tree=$(dir_git write-tree); } \
  || die "the files of ${dir} cannot be read into git; nothing pushed"
if [ -n "$tip" ]; then
  tip_tree=$(git rev-parse --verify "${tip}^{tree}") || die "the tip ${tip} cannot be read; nothing pushed"
  if [ "$tree" = "$tip_tree" ]; then echo "unchanged $tip"; exit 0; fi
fi

export GIT_AUTHOR_NAME="github-actions[bot]" GIT_AUTHOR_EMAIL="41898282+github-actions[bot]@users.noreply.github.com"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
sha=$(git commit-tree "$tree" ${tip:+-p "$tip"} -m "$message") || die "the commit cannot be made; nothing pushed"
git push --quiet origin "${sha}:${ref}" >&2 || die "origin did not take the push of ${sha}; the branch there is as it was"
echo "committed $sha"
