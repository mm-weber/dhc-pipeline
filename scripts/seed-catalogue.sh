#!/usr/bin/env bash
# seed-catalogue.sh <new directory> <owner>/<repository> <registry namespace> <root>
#
# Writes a seed into <new directory>: the tree a new catalogue starts from
# (Req 7.38; task 35.3). root is the repository the seed is made from, and it
# is only read. The two words between them are the new catalogue's two names:
# its repository, such as globex/images, and its registry namespace, such as
# ghcr.io/globex/hardened.
#
# It builds on the two commands beside it, each called with an explicit root.
# one-image-copy.sh off writes a copy of root into <new directory>, which must
# not be there yet: one active definition, the first of root's active_set, and
# the others switched off. That copy ends with a commit, so
# rename-catalogue.sh can follow it directly: given the copy as its root, it
# writes the two new names into every file it does not leave as written.
#
# Exit 0: the seed is written at <new directory>. The lines of both commands
# are passed on. Any other exit is the exit of the command that failed, and
# what was written by then stays.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"

"$HERE/one-image-copy.sh" off "$1" "$4"
"$HERE/rename-catalogue.sh" "$2" "$3" "$1"
