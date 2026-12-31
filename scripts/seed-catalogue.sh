#!/usr/bin/env bash
# seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> <root>
#
# Writes a seed into <new directory>: the tree a new catalogue starts from
# (Req 7.38, 7.39; task 35.3). A seed is root's files without the records of
# past events its list says a seed leaves out, with a log that starts anew,
# under the new catalogue's two names. root is the repository the seed is made
# from, the source, and it is only read. The two words between them are the
# new names: the repository, such as globex/images, and the registry
# namespace, such as ghcr.io/globex/hardened.
#
# Three things are read before anything is written. The day is DHC_TODAY, a
# plain YYYY-MM-DD, or without it the UTC day of the wall clock, read through
# the days.py beside this script. The source repository is what root's
# catalogue-policy.yaml declares under
# verification.provenance.expectations.source_repository, without
# https://github.com/ before it. The source commit is root's HEAD, all 40 hex
# digits, as git rev-parse gives it.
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
# git rm, which takes a directory left with nothing in it too.
#
# Where an entry with seed: start-empty has the path triage/LOG.md, the copy's
# log is written anew. Its opening text stays byte for byte: every line before
# the first dated entry, a line that starts with '## ' and a day, YYYY-MM-DD.
# A heading of level two without a day belongs to the opening text, and a log
# with no dated entry is all opening text. Behind it stands one entry, dated
# with the day: it names the source repository and the source commit, says
# that the source's records stay in that repository, and lists the four things
# a first release still has to make. The source's own entries are not written.
# Every other file stays as the copy holds it, any other record with
# seed: start-empty among them.
#
# The deletions and the log are committed, unsigned and under a made-up
# identity: rename-catalogue.sh refuses a tree with a change that is not
# committed. Given the copy as its root, it then writes the two new names into
# every file it does not leave as written. It leaves the files the list names,
# so a record with seed: keep and a fixture are byte for byte root's, and the
# log still names the source repository.
#
# Exit 0: the seed is written at <new directory>. The lines of
# one-image-copy.sh and rename-catalogue.sh are passed on. Any other exit is
# the exit of the command that failed, and what was written by then stays. A
# list whose leave-out entries name no tracked file ends that way too: git rm
# is given no file and says so. A list that cannot be read ends the same,
# behind python3's own error. A DHC_TODAY that is no plain day and a policy
# file that declares no source repository end in python3's own error as well,
# before anything is written.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

# The reading is scripts/days.py, the one place the time rule is implemented.
TODAY=$(python3 - "$HERE" <<'PY'
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import days
print(days.today(os.environ))
PY
)
SOURCE=$(python3 - "$4/catalogue-policy.yaml" <<'PY'
import sys, yaml
with open(sys.argv[1], "rb") as f:
    declared = yaml.safe_load(f)["verification"]["provenance"]["expectations"]["source_repository"]
print(declared.removeprefix("https://github.com/"))
PY
)
COMMIT=$(git -C "$4" rev-parse HEAD)

"$HERE/one-image-copy.sh" off "$1" "$4"

# The log is written in place, and the names of the files to delete go to
# git rm, which takes each name as it is written, no sign in it read as a
# pattern.
python3 - "$1" "$TODAY" "$SOURCE" "$COMMIT" <<'PY' | git -C "$1" --literal-pathspecs rm -q --pathspec-from-file=- --pathspec-file-nul
import itertools, os, re, subprocess, sys
import yaml

seed, day, source, commit = sys.argv[1:]
with open(os.path.join(seed, "records-and-fixtures.yaml"), "rb") as f:
    entries = yaml.safe_load(f)["leave"]

# How a dated entry of the log starts. In a pattern of bytes \d is a digit of
# ASCII.
DATED = re.compile(rb"## \d{4}-\d{2}-\d{2}")
# The one entry a seed's log starts with.
ENTRY = """\
## {day}: this catalogue starts as a seed of {source}

*Images: none. Req 7.38 and 7.39.*

**The source.** `scripts/seed-catalogue.sh` wrote this tree on {day} from
`{source}` at commit {commit}. The log, the evidence of the ledger,
the triage decisions and the tracks of that catalogue stay in that repository.

**What a first release still has to make.** Four things stay a person's:

- the control digest of the first release (`verification.control` in
  `catalogue-policy.yaml`, Req 2.24): the one written there is the source's
- the chart pins: they name tags and digests the source published
- who reviews (`CODEOWNERS`)
- the secrets and settings GitHub keeps, which `scripts/preflight.sh` reads
"""

if any(entry.get("seed") == "start-empty" and entry["path"] == "triage/LOG.md" for entry in entries):
    log = os.path.join(seed, "triage/LOG.md")
    with open(log, "rb") as f:
        opening = b"".join(itertools.takewhile(lambda line: not DATED.match(line), f))
    with open(log, "wb") as f:
        f.write(opening + ENTRY.format(day=day, source=source, commit=commit).encode())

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
tracked = subprocess.run(["git", "-C", seed, "ls-files", "-z"], stdout=subprocess.PIPE, check=True).stdout
for name in tracked.split(b"\0"):
    if name and any(entry.match(name) for entry in left_out):
        sys.stdout.buffer.write(name + b"\0")
PY
# -a: the log is a tracked file with a change
git -C "$1" -c user.name=seed-catalogue -c user.email=seed-catalogue@example.invalid \
  -c commit.gpgsign=false commit -q -a -m "the records of past events as a seed starts with them"

"$HERE/rename-catalogue.sh" "$2" "$3" "$1"
