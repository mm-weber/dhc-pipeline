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
#   If python imports a PyYAML other than the pinned one, for example because
#   the job sets PYTHONPATH, the script stops with one line that starts with
#   "::error::setup-tools: " and names the version found, its file and the
#   pinned version, and it leaves $GITHUB_PATH as it was.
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

write_pin() { # root, package file: pins PyYAML $VERSION to the file's sha256
  mkdir -p "$1/.github"
  printf 'pyyaml==%s \\\n    --hash=sha256:%s\n' \
    "$VERSION" "$(sha256sum "$2" | cut -d' ' -f1)" > "$1/.github/requirements-ci.txt"
}

check_refused() { # name, text the output must hold...: judges the last run_setup
  local name="$1" why="" text got
  shift
  if [ "$RC" -ne 1 ]; then why="exit $RC, expected 1"; fi
  for text in "$@"; do
    grep -qF -- "$text" <<<"$OUT" || why="$why${why:+; }the output lacks '$text'"
  done
  if [ -z "$why" ]; then pass "$name is a failure, for that reason"
  else fail "$name is a failure, for that reason" "$why" "$OUT"; fi

  got=$(cat "$SB/github-path")
  if [ -z "$got" ]; then pass "GITHUB_PATH stays empty after $name"
  else fail "GITHUB_PATH stays empty after $name" "it holds '$got'"; fi
}

# --- the sandbox every case shares ------------------------------------------

mkdir "$SB/wheels"
WHEEL=$(make_wheel "$SB/wheels" "$VERSION")
ROOT="$SB/root"
write_pin "$ROOT" "$WHEEL"
TOOLS="$SB/runner-temp/tools-python"

run_setup() { # [VAR=value...]: runs the script as a fresh job, sets OUT and RC
  rm -rf "$SB/runner-temp"
  mkdir "$SB/runner-temp"
  : > "$SB/github-path"
  OUT=$(env "RUNNER_TEMP=$SB/runner-temp" "GITHUB_PATH=$SB/github-path" \
    PIP_NO_INDEX=1 "PIP_FIND_LINKS=$SB/wheels" "$@" "$SETUP" "$ROOT" 2>&1); RC=$?
}

# --- 1: the success path ----------------------------------------------------

run_setup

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

# --- 2: another PyYAML wins over the pinned one -----------------------------

OTHER_VERSION=1.1.1
OTHER_FILE="$SB/other/yaml/__init__.py"
mkdir -p "$SB/other/yaml"
printf '__version__ = "%s"\n' "$OTHER_VERSION" > "$OTHER_FILE"

run_setup "PYTHONPATH=$SB/other"

if [ "$RC" -eq 1 ]; then pass "a PyYAML other than the pinned one is a failure"
else fail "a PyYAML other than the pinned one is a failure" "exit $RC, expected 1" "$OUT"; fi

errors=$(grep '^::error::setup-tools: ' <<<"$OUT")
if [ "$(grep -c . <<<"$errors")" -eq 1 ] && grep -qF "$OTHER_VERSION" <<<"$errors" \
  && grep -qF "$OTHER_FILE" <<<"$errors" && grep -qF "$VERSION" <<<"$errors"; then
  pass "one error line names the version found, its file and the pinned version"
else
  fail "one error line names the version found, its file and the pinned version" \
    "expected one ::error::setup-tools: line with $OTHER_VERSION, $OTHER_FILE and $VERSION" "$errors"
fi

got=$(cat "$SB/github-path")
if [ -z "$got" ]; then pass "GITHUB_PATH stays empty when the PyYAML is not the pinned one"
else fail "GITHUB_PATH stays empty when the PyYAML is not the pinned one" "it holds '$got'"; fi

# --- 3: a package that is not the recorded one ------------------------------

# The same wheel with a comment in the zip: it installs, but its sha256 differs.
mkdir "$SB/tampered"
python3 - "$(make_wheel "$SB/tampered" "$VERSION")" <<'EOF'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "a") as wheel:
    wheel.comment = b"tampered"
EOF
run_setup "PIP_FIND_LINKS=$SB/tampered"
check_refused "a wheel whose sha256 is not the recorded one" "DO NOT MATCH THE HASHES"

# pip checks a recorded sha256 on its own; only --require-hashes refuses a
# package that has none.
mkdir -p "$SB/root-no-hash/.github"
echo "pyyaml==$VERSION" > "$SB/root-no-hash/.github/requirements-ci.txt"
ROOT="$SB/root-no-hash" run_setup
check_refused "a package with no recorded sha256" "Hashes are required"

# --- 4: a package that exists only as source --------------------------------

# The source package would build and install offline: its build step hands over
# the finished wheel it carries. So only the ban on source packages stops it.
mkdir "$SB/source"
SDIST="$SB/source/pyyaml-$VERSION.tar.gz"
python3 - "$SDIST" "$WHEEL" <<'EOF'
import io, os, sys, tarfile
sdist, wheel = sys.argv[1:]
name = os.path.basename(wheel)
version = name.split("-")[1]
files = {
    "PKG-INFO": f"Metadata-Version: 2.1\nName: PyYAML\nVersion: {version}\n".encode(),
    "pyproject.toml": b'[build-system]\nrequires = []\n'
                      b'build-backend = "backend"\nbackend-path = ["."]\n',
    "backend.py": f"""import shutil
def build_wheel(directory, config_settings=None, metadata_directory=None):
    shutil.copy({name!r}, directory)
    return {name!r}
""".encode(),
    name: open(wheel, "rb").read(),
}
with tarfile.open(sdist, "w:gz") as tar:
    for path, data in files.items():
        entry = tarfile.TarInfo(f"pyyaml-{version}/{path}")
        entry.size = len(data)
        tar.addfile(entry, io.BytesIO(data))
EOF
write_pin "$SB/root-source" "$SDIST"
# PIP_VERBOSE=2: pip then says why it passes over the source package.
ROOT="$SB/root-source" run_setup "PIP_FIND_LINKS=$SB/source" PIP_VERBOSE=2
check_refused "a package available only as source" \
  "No sources permitted for pyyaml" "No matching distribution found for pyyaml==$VERSION"

# --- 5: another PyYAML with the pinned version number -----------------------

# Unpacked from a wheel, so it has the dist-info that makes pip call the pin
# satisfied. Only the file's place tells the two apart.
python3 -m zipfile -e "$WHEEL" "$SB/same-version"
run_setup "PYTHONPATH=$SB/same-version"
check_refused "a PyYAML from elsewhere with the pinned version number" \
  "::error::setup-tools: python imports PyYAML $VERSION from $SB/same-version/yaml/__init__.py"

# --- 6: an environment left over from an earlier run ------------------------

# A RUNNER_TEMP of its own, because run_setup empties the usual one.
mkdir "$SB/reused"
LEFTOVER="$SB/reused/tools-python/bin/python3"
run_setup "RUNNER_TEMP=$SB/reused"
touch "$("$LEFTOVER" -c 'import sysconfig; print(sysconfig.get_path("purelib"))')/leftover_marker.py"
if "$LEFTOVER" -c 'import leftover_marker'; then planted=yes; else planted=no; fi
run_setup "RUNNER_TEMP=$SB/reused"

got=$("$LEFTOVER" -c 'import importlib.util as u; print(u.find_spec("leftover_marker"))' 2>&1)
if [ "$planted" = yes ] && [ "$RC" -eq 0 ] && [ "$got" = None ]; then
  pass "a leftover environment is replaced, not reused"
else
  fail "a leftover environment is replaced, not reused" \
    "marker planted: $planted, exit $RC (expected 0), marker afterwards: $got (expected None)" "$OUT"
fi

echo
if [ "$FAILURES" -eq 0 ]; then echo "all setup-tools tests passed"; else echo "$FAILURES failing assertion(s)"; fi
exit $((FAILURES > 0))
