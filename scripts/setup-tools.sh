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
# the file it is imported from. If that file lies outside the environment, for
# example because the job sets PYTHONPATH, the script fails and leaves
# $GITHUB_PATH as it was.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
TOOLS="$RUNNER_TEMP/tools-python"

python3 -m venv --clear "$TOOLS"
# -I: pip ignores PYTHONPATH, or it would skip a package it finds there.
"$TOOLS/bin/python3" -I -m pip install --require-hashes --only-binary :all: \
  -r "$ROOT/.github/requirements-ci.txt"

# The location decides, not the version: only what lies inside the fresh
# environment was held to its checksum.
"$TOOLS/bin/python3" - "$TOOLS" <<'EOF'
import importlib.metadata, pathlib, sys, sysconfig
import yaml

found = f"PyYAML {getattr(yaml, '__version__', '(no version)')} from {yaml.__file__}"
tools = pathlib.Path(sys.argv[1]).resolve()
if tools not in pathlib.Path(yaml.__file__).resolve().parents:
    site = sysconfig.get_path("purelib")
    pinned = next(importlib.metadata.distributions(name="PyYAML", path=[site])).version
    sys.exit(f"::error::setup-tools: python imports {found}, "
             f"not the pinned {pinned} from {tools} (Req 7.43)")
print(found)
EOF

echo "$TOOLS/bin" >> "$GITHUB_PATH"
