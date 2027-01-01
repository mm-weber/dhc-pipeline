#!/usr/bin/env bash
# setup-tools.sh [root]
#
# Install the Python packages pinned in <root>/.github/requirements-ci.txt and
# make them the ones every later step of the job uses (Req 7.43, 7.5). root
# defaults to the repository this script lies in.
#
# The packages go into a fresh Python environment of their own,
# $RUNNER_TEMP/tools-python, and its bin directory is added to $GITHUB_PATH.
# Why a separate environment: pip skips a package whose version the machine
# already has. The machine's copy would then be used, and its checksum would
# never be checked.
#
# Only ready-made packages (wheels) are accepted, each checked against the
# sha256 in the file. The last line of the output names the PyYAML version and
# the file it is imported from.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
TOOLS="$RUNNER_TEMP/tools-python"

python3 -m venv --clear "$TOOLS"
"$TOOLS/bin/python3" -m pip install --require-hashes --only-binary :all: \
  -r "$ROOT/.github/requirements-ci.txt"
echo "$TOOLS/bin" >> "$GITHUB_PATH"

"$TOOLS/bin/python3" -c 'import yaml; print(f"PyYAML {yaml.__version__} from {yaml.__file__}")'
