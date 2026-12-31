#!/usr/bin/env bash
# seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> <root>
#
# Writes a seed into <new directory>: the tree a new catalogue starts from
# (Req 7.38; task 35.3). A seed is root's files without the records of past
# events its list says a seed leaves out, under the new catalogue's two names.
# root is the repository the seed is made from, and it is only read. The two
# words between them are the new names: the repository, such as globex/images,
# and the registry namespace, such as ghcr.io/globex/hardened.
#
# It builds on the two commands beside it, each called with an explicit root.
# one-image-copy.sh off writes a copy of root into <new directory>, which must
# not be there yet: one active definition, the first of root's active_set, and
# the others switched off. The copy is a git repository of its own, with one
# commit.
#
# Each record is then treated as the copy's records-and-fixtures.yaml
# declares, read with python3 + PyYAML. Under its key leave stand the entries,
# and an entry's path is read as rename-catalogue.sh reads it: a whole path
# names that file alone, a path with a closing slash names every file under
# that directory at any depth, and in a pattern * stands for any run of
# characters that holds no slash. The paths are held against the names git
# gives in the copy, so a file git does not track is never touched. Every
# tracked file that an entry with seed: leave-out names is deleted with
# git rm, which takes a directory left with nothing in it too. Every other
# file stays as the copy holds it, a record with seed: start-empty among them.
#
# The deletions are committed, unsigned and under a made-up identity:
# rename-catalogue.sh refuses a tree with a change that is not committed.
# Given the copy as its root, it then writes the two new names into every
# file it does not leave as written. It leaves the files the list names, so a
# record with seed: keep and a fixture are byte for byte root's.
#
# Exit 0: the seed is written at <new directory>. The lines of
# one-image-copy.sh and rename-catalogue.sh are passed on. Any other exit is
# the exit of the command that failed, and what was written by then stays. A
# list whose leave-out entries name no tracked file ends that way too: git rm
# is given no file and says so. A list that cannot be read ends the same,
# behind python3's own error.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

"$HERE/one-image-copy.sh" off "$1" "$4"

# git rm takes each name as it is written, no sign in it read as a pattern
python3 - "$1" <<'PY' | git -C "$1" --literal-pathspecs rm -q --pathspec-from-file=- --pathspec-file-nul
import os, re, subprocess, sys
import yaml

root = sys.argv[1]
with open(os.path.join(root, "records-and-fixtures.yaml"), "rb") as f:
    entries = yaml.safe_load(f)["leave"]

def names(path):
    # An entry's path as rename-catalogue.sh reads it, held against the start
    # of a tracked file's name: a star is any run of characters that holds no
    # slash, a path with a closing slash names every file under it, and any
    # other path is the whole name.
    pattern = re.escape(path.encode()).replace(rb"\*", b"[^/]*")
    return re.compile(pattern if path.endswith("/") else pattern + rb"\Z")

left_out = [names(entry["path"]) for entry in entries if entry.get("seed") == "leave-out"]
# The names of the files git tracks in the copy, as bytes: a name does not
# have to be UTF-8 text.
tracked = subprocess.run(["git", "-C", root, "ls-files", "-z"], stdout=subprocess.PIPE, check=True).stdout
for name in tracked.split(b"\0"):
    if name and any(entry.match(name) for entry in left_out):
        sys.stdout.buffer.write(name + b"\0")
PY
git -C "$1" -c user.name=seed-catalogue -c user.email=seed-catalogue@example.invalid \
  -c commit.gpgsign=false commit -q -m "the records of past events a seed leaves out"

"$HERE/rename-catalogue.sh" "$2" "$3" "$1"
