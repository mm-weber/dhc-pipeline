#!/usr/bin/env bash
# pr-change.sh <base ref> <head ref>
#
# Prints a pull request's own change, for the commits between the merge base of
# the two refs and the head (Req 7.29; task 34.11). For each file one line,
# "<status> <old mode> <new mode> <path>", then its removed and added lines in
# order, without line numbers and context, so a rebase that changes nothing
# leaves the record as it was. A binary file has "-binary <old blob id>" and
# "+binary <new blob id>" instead, only the side it has. An unknown commit
# exits 2.
#
# pr-change.sh --compare <record file> <record file>
#
# Compares two such records file by file, header included (Req 7.29). Equal
# records print nothing and exit 0. Each file whose record differs, or that
# stands in one record only, is named on a line of its own, and the exit is 1.
# A record file that cannot be read exits 2.
set -euo pipefail

if [ "${1-}" = --compare ]; then
  one=$(cat -- "${2-}") || exit 2
  two=$(cat -- "${3-}") || exit 2
  # A line that begins with neither - nor + is the header of the next file.
  awk '
    /^$/ { next }
    !/^[-+]/ {
      path = $0
      sub(/^[^ ]+ [^ ]+ [^ ]+ /, "", path)
      if (!(path in seen)) { seen[path]; paths[++n] = path }
    }
    { side = FILENAME == ARGV[1]; record[side, path] = record[side, path] $0 "\n" }
    END {
      for (i = 1; i <= n; i++)
        if (record[0, paths[i]] != record[1, paths[i]]) { print paths[i]; differs = 1 }
      exit differs
    }
  ' <(printf '%s\n' "$one") <(printf '%s\n' "$two")
  exit
fi

base=${1:?usage: pr-change.sh <base ref> <head ref>}
head=${2:?usage: pr-change.sh <base ref> <head ref>}
# Both refs are resolved before anything is printed (Req 7.29).
commit() { # <ref> -> its commit id, or exit 2
  git rev-parse --verify --quiet --end-of-options "$1^{commit}" ||
    { echo "pr-change.sh: $1: unknown commit" >&2; exit 2; }
}
base=$(commit "$base")
head=$(commit "$head")
from=$(git merge-base "$base" "$head")

# Every choice a user's git configuration or environment could change is set
# here, so the record is the same on every machine.
unset GIT_DIFF_OPTS
diff_opts=(--no-color --no-ext-diff --no-textconv --no-renames --no-relative
  --src-prefix=a/ --dst-prefix=b/ --diff-algorithm=myers --indent-heuristic
  --inter-hunk-context=0 --ignore-submodules=none --submodule=short -O/dev/null)

git diff "${diff_opts[@]}" --raw --no-abbrev -z "$from" "$head" -- |
  while IFS=' ' read -r -d '' old_mode new_mode old_blob new_blob status; do
    IFS= read -r -d '' path
    case $status in
      A) word=added ;;
      D) word=deleted ;;
      M) word=modified ;;
      *) echo "pr-change.sh: $path: no record for status $status" >&2; exit 2 ;;
    esac
    printf '%s %s %s %s\n' "$word" "${old_mode#:}" "$new_mode" "$path"
    # A file git counts no lines for is binary: its blob ids stand for its
    # content, so two changes of it never compare as equal (Req 7.29).
    if [[ $(git diff "${diff_opts[@]}" --numstat "$from" "$head" -- ":(top,literal)$path") == $'-\t-\t'* ]]; then
      [ "$status" = A ] || printf -- '-binary %s\n' "$old_blob"
      [ "$status" = D ] || printf '+binary %s\n' "$new_blob"
      continue
    fi
    # Only lines inside a hunk are content, also one that begins with -- or ++.
    git diff "${diff_opts[@]}" -U0 "$from" "$head" -- ":(top,literal)$path" |
      awk '/^diff --git /{hunk=0} /^@@ /{hunk=1} hunk && /^[-+]/'
  done
