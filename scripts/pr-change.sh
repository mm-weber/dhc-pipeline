#!/usr/bin/env bash
# pr-change.sh <base ref> <head ref>
#
# Prints a pull request's own change, for the commits between the merge base of
# the two refs and the head (Req 7.29; task 34.11). For each file one line,
# "<status> <old mode> <new mode> <path>", then its removed and added lines in
# order, without line numbers and context, so a rebase that changes nothing
# leaves the record as it was.
set -euo pipefail

base=${1:?usage: pr-change.sh <base ref> <head ref>}
head=${2:?usage: pr-change.sh <base ref> <head ref>}
from=$(git merge-base "$base" "$head")

# Every choice a user's git configuration or environment could change is set
# here, so the record is the same on every machine.
unset GIT_DIFF_OPTS
diff_opts=(--no-color --no-ext-diff --no-textconv --no-renames --no-relative
  --src-prefix=a/ --dst-prefix=b/ --diff-algorithm=myers --indent-heuristic
  --inter-hunk-context=0 --ignore-submodules=none --submodule=short -O/dev/null)

git diff "${diff_opts[@]}" --raw -z "$from" "$head" -- |
  while IFS=' ' read -r -d '' old_mode new_mode _ _ status; do
    IFS= read -r -d '' path
    case $status in
      M) word=modified ;;
      *) echo "pr-change.sh: $path: no record for status $status" >&2; exit 2 ;;
    esac
    printf '%s %s %s %s\n' "$word" "${old_mode#:}" "$new_mode" "$path"
    # Only lines inside a hunk are content, also one that begins with -- or ++.
    git diff "${diff_opts[@]}" -U0 "$from" "$head" -- ":(top,literal)$path" |
      awk '/^diff --git /{hunk=0} /^@@ /{hunk=1} hunk && /^[-+]/'
  done
