#!/usr/bin/env bash
# lint-catalogue-name.sh [root]
#
# The start of the validate-side check for Req 7.18 (task 29.2), built one
# case at a time. As built so far it judges no place: it takes the root, which
# defaults to the repository this script sits in, reads no file under it, and
# exits 0 with one line on standard output that says so and cites the
# criterion. That line is no verdict on any tree, so this script is not yet
# one for validate.yml to run.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"

echo "lint-catalogue-name: no place under ${ROOT} is judged yet, so none is named as a fault (Req 7.18)"
