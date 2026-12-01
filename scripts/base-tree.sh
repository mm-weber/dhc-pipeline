#!/usr/bin/env bash
# base-tree.sh <base-ref> <out-dir>
#
# The base of a pull request, as files: the one extraction the checks that
# compare against it share (requirements check, finding F8). Run at the top
# of a git checkout. The base is the merge base of <base-ref> and HEAD, not
# the tip of <base-ref>: what the base branch gained after the pull request
# branched off is no change of the pull request's. image/,
# catalogue-policy.yaml and triage/vex/ of that commit are written under
# <out-dir>, which is created, and the commit id is printed.
#
# Exit codes: 0 the three paths are written and the id printed; anything else
# is git's or tar's own failure and message, and no id is printed.
set -euo pipefail

id=$(git merge-base "$1" HEAD)
mkdir -p "$2"
git archive "$id" image catalogue-policy.yaml triage/vex | tar -x -C "$2"
printf '%s\n' "$id"
