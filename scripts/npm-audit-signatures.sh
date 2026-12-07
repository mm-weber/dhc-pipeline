#!/usr/bin/env bash
# npm-audit-signatures.sh <dir>
#
# validate's "renovate validator signatures" step (review F29, Req 7.5): the
# check that the packages npm ci installed in <dir> (test/renovate) carry valid
# registry signatures and attestations. On 2026-12-07 the registry answered one
# attestation read with "OK" where JSON belongs (npm error code FETCH_ERROR).
#
# Runs `npm audit signatures` once, with <dir> as the working directory, and
# exits with npm's exit code. npm's stdout and stderr are held in files until
# it ends, then written unchanged to the script's stdout and stderr. Example:
# "1 package has an invalid registry signature" on stdout, exit 1.
#
# Exit codes: npm's (0 every signature and attestation verified; any other
# code is npm's verdict or failure, passed through); 2 usage (not exactly one
# argument, or one that is not a directory); 1 also when <dir> cannot be
# entered or no temporary directory could be created.
#
# Seam for the tests: an npm on PATH.
set -euo pipefail

err() { printf '::error::npm-audit-signatures: %s\n' "$1" >&2; }

if [ $# -ne 1 ] || [ ! -d "$1" ]; then
  err "usage: npm-audit-signatures.sh <dir>, an existing directory to run 'npm audit signatures' in"
  exit 2
fi

if ! WORK=$(mktemp -d); then
  err "a temporary directory could not be created (TMPDIR=${TMPDIR:-/tmp})"
  exit 1
fi
trap 'rm -rf "$WORK"' EXIT
cd -- "$1"

rc=0
npm audit signatures >"$WORK/out" 2>"$WORK/err" || rc=$?
cat "$WORK/out"
cat "$WORK/err" >&2
exit "$rc"
