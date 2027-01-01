#!/usr/bin/env bash
# Tests for scripts/setup-tools.sh: self-contained sandbox, no network.
#
# Contract under test (Req 7.43): the scripts of this repository run with the
# Python packages it pins, not with the copies the runner's machine brings.
#
#   scripts/setup-tools.sh [root]
#
#   Reads <root>/.github/requirements-ci.txt and installs it, each package
#   held to its recorded checksum and never built from source, into a fresh
#   virtual environment at $RUNNER_TEMP/tools-python. The environment is
#   separate because pip skips a package whose version the machine already
#   has: the machine's own copy would be used and its checksum never checked.
#   The environment's bin directory is appended to the file $GITHUB_PATH, so
#   the python3 of every later step comes from there. The last line of the
#   output names the PyYAML version and the file python imports it from.
#
#   Exit 0 on success, exit 1 on any failure (an absent script exits 127).
#
# venv and pip are the real ones. The package is a stand-in: a tiny PyYAML
# wheel with a version that was never published, so that no copy on the
# machine can be taken for it. PIP_NO_INDEX and PIP_FIND_LINKS make pip look
# for it in the sandbox alone.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SETUP="$HERE/setup-tools.sh"
FAILURES=0
VERSION=9.9.9

SB=$(mktemp -d)
trap 'rm -rf "$SB"' EXIT

pass() { echo "ok   $1"; }
fail() { # name, why, [context]
  echo "FAIL $1: $2"
  if [ -n "${3:-}" ]; then printf '%s\n' "$3" | sed 's/^/    /'; fi
  FAILURES=$((FAILURES+1))
}

make_wheel() { # directory, version: writes the wheel, prints its path
  python3 - "$1" "$2" <<'EOF'
import base64, hashlib, os, sys, zipfile
directory, version = sys.argv[1:]
info = f"PyYAML-{version}.dist-info"
files = {
    "yaml/__init__.py": f'__version__ = "{version}"\n',
    f"{info}/METADATA": f"Metadata-Version: 2.1\nName: PyYAML\nVersion: {version}\n",
    f"{info}/WHEEL": "Wheel-Version: 1.0\nGenerator: dhc-test-fixture\n"
                     "Root-Is-Purelib: true\nTag: py3-none-any\n",
}
record = ""
for name, text in files.items():
    digest = base64.urlsafe_b64encode(hashlib.sha256(text.encode()).digest())
    record += f"{name},sha256={digest.decode().rstrip('=')},{len(text.encode())}\n"
files[f"{info}/RECORD"] = record + f"{info}/RECORD,,\n"
path = os.path.join(directory, f"PyYAML-{version}-py3-none-any.whl")
with zipfile.ZipFile(path, "w") as wheel:
    for name, text in files.items():
        wheel.writestr(name, text)
print(path)
EOF
}

# --- 1: the success path ----------------------------------------------------

mkdir -p "$SB/root/.github" "$SB/wheels" "$SB/runner-temp"
WHEEL=$(make_wheel "$SB/wheels" "$VERSION")
printf 'pyyaml==%s \\\n    --hash=sha256:%s\n' \
  "$VERSION" "$(sha256sum "$WHEEL" | cut -d' ' -f1)" > "$SB/root/.github/requirements-ci.txt"
: > "$SB/github-path"
TOOLS="$SB/runner-temp/tools-python"

OUT=$(env "RUNNER_TEMP=$SB/runner-temp" "GITHUB_PATH=$SB/github-path" \
  PIP_NO_INDEX=1 "PIP_FIND_LINKS=$SB/wheels" "$SETUP" "$SB/root" 2>&1); RC=$?

if [ "$RC" -eq 0 ]; then pass "the pinned packages install cleanly"
else fail "the pinned packages install cleanly" "exit $RC, expected 0" "$OUT"; fi

got=$(cat "$SB/github-path")
if [ "$got" = "$TOOLS/bin" ]; then pass "GITHUB_PATH holds exactly the environment's bin directory"
else fail "GITHUB_PATH holds exactly the environment's bin directory" "it holds '$got', expected '$TOOLS/bin'"; fi

got=$("$TOOLS/bin/python3" -c 'import yaml; print(yaml.__version__, yaml.__file__)' 2>&1)
FILE="${got#"$VERSION "}"
case "$got" in
  "$VERSION $TOOLS/"*) pass "the environment's python3 imports the pinned PyYAML from inside it" ;;
  *) fail "the environment's python3 imports the pinned PyYAML from inside it" \
       "expected $VERSION from below $TOOLS" "$got" ;;
esac

last=$(tail -n 1 <<<"$OUT")
if grep -qF "$VERSION" <<<"$last" && grep -qF "$FILE" <<<"$last"; then
  pass "the last line names the PyYAML version and the file it is imported from"
else
  fail "the last line names the PyYAML version and the file it is imported from" \
    "expected $VERSION and the imported file in: $last"
fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "all setup-tools tests passed"; else echo "$FAILURES failing assertion(s)"; fi
exit $((FAILURES > 0))
