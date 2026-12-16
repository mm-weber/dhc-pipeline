#!/usr/bin/env bash
# npm-audit-signatures.sh <dir>
#
# validate's "renovate validator signatures" step (review F29, Req 7.5): the
# check that the packages npm ci installed in <dir> (test/renovate) carry valid
# registry signatures and attestations. On 2026-12-07 the registry answered one
# attestation read with "OK" where JSON belongs (npm error code FETCH_ERROR).
#
# Runs `npm audit signatures` with <dir> as the working directory. npm's
# stdout and stderr are held in files until it ends, then written unchanged to
# the script's stdout and stderr. Example: "1 package has an invalid registry
# signature" on stdout, exit 1.
#
# A retry reads the registry afresh (review of PR I, finding 1). npm fetches
# the attestations with its normal cache options (~/.npm/_cacache), so a bad
# answer the registry marked cacheable would be served from that cache to
# every retry and the registry never read again: the review measured npm
# against a local server answering 200 "OK" with cache-control: public,
# max-age=300, three fetches, one server hit, FETCH_ERROR three times. So the
# first attempt runs exactly `npm audit signatures` and keeps the cache npm ci
# filled; every later attempt runs `npm audit signatures --cache <dir>`, <dir>
# a new, empty directory of its own inside the script's temporary directory,
# removed with it when the script ends.
#
# A registry read failure is retried. When npm fails, its stdout carries none
# of npm's verdict headlines ("<n> package has an invalid registry signature:",
# "... a missing registry signature but the registry is providing signing
# keys:", "... an invalid attestation:", each also in its plural form "<n>
# packages have ..."), and the first line "npm error code <CODE>" of its
# output, on either stream, has CODE one of the registry read failure codes,
# the registry could not be read and npm judged no signature, so waiting can
# help. The codes, by kind (READ_FAILURES below): the registry's answer could
# not be read, FETCH_ERROR; the connection timed out, was reset or refused,
# ETIMEDOUT, ECONNRESET, ECONNREFUSED, ERR_SOCKET_TIMEOUT; npm's own timeouts,
# ECONNECTIONTIMEOUT, EIDLETIMEOUT, ERESPONSETIMEOUT, ETRANSFERTIMEOUT; the
# network not reaching the host, EHOSTUNREACH, ENETUNREACH; name resolution,
# EAI_AGAIN, EAI_FAIL, ENOTFOUND; the registry asking to wait or failing, E408,
# E429, E5xx (E5 and two digits). The list follows npm and one measurement
# (review of PR I, finding 4): npm 10's fetch layer treats its timeouts as
# transient and retries them itself, and EHOSTUNREACH was measured on the
# Sigstore key server npm reads before the registry.
# The script rests by the repository's one retry rule (definition-lib.sh
# retry_total and retry_rest: 10s, 30s and 90s between four attempts,
# DHC_RETRY_RESTS) and runs the whole check again. Each retry is one line on
# stderr naming the code, the rest, the attempt and npm's reason line (the
# first "npm error" line after the code, errno and syscall lines), after that
# attempt's output. Any other answer (a clean run, a refused or missing
# signature, E404, E401, EINTEGRITY, a usage error, a verdict printed beside a
# read error, a listed code after one that is not) is returned at once, on the
# first attempt or after a retry. A pass is always one complete clean run of
# npm, so a retry cannot turn a refused signature into a pass, even when npm
# printed a verdict and a read error in one run (review of PR I, finding 3).
# When the last attempt the rule allows is a registry read failure too, its
# output is written through and then one line, the last on stderr:
# "::error::npm-audit-signatures: the registry could not be read in N attempts
# (code <CODE>, <npm's reason line of the last attempt>); the signatures and
# attestations of <dir> were not judged (Req 7.5)", <dir> as given; exit 1
# whatever npm's exit code was. The retry line and the named line always start
# a line: when the stderr written through before it does not end with a
# newline, one newline comes first (review of PR I, finding 5).
#
# Exit codes: 0 a clean run (every signature and attestation verified); npm's
# own code for any answer that is not a registry read failure (its verdict or
# failure, passed through); 1 with the named line when the registry stayed
# unread; 2 usage (not exactly one argument, or one that is not a directory);
# 1 also when <dir> cannot be entered or no temporary directory could be
# created.
#
# Seams for the tests: npm and sleep on PATH, DHC_RETRY_RESTS, TMPDIR (where
# the temporary directory, and so every retry's cache, is made).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/definition-lib.sh
. "$HERE/definition-lib.sh"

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

# The registry read failure codes (see the header), each an awk ERE matched
# whole against the code of the first "npm error code" line.
READ_FAILURES=(
  # the registry's answer could not be read (2026-12-07: "OK" where JSON belongs)
  FETCH_ERROR
  # the connection timed out, was reset or was refused
  ETIMEDOUT ECONNRESET ECONNREFUSED ERR_SOCKET_TIMEOUT
  # npm's own timeouts (npm 10's fetch layer)
  ECONNECTIONTIMEOUT EIDLETIMEOUT ERESPONSETIMEOUT ETRANSFERTIMEOUT
  # the network not reaching the host
  EHOSTUNREACH ENETUNREACH
  # name resolution
  EAI_AGAIN EAI_FAIL ENOTFOUND
  # the registry asking to wait (E408, E429) or failing (E5xx)
  E408 E429 'E5[0-9][0-9]'
)

# read_failure: "<code>\t<npm's reason line>" when npm's output is a registry
# read failure and nothing else: no verdict headline on stdout, and the first
# "npm error code" line names a code of READ_FAILURES; exit 1 otherwise.
read_failure() {
  awk -v codes="^($(IFS='|'; echo "${READ_FAILURES[*]}"))\$" 'FILENAME == ARGV[1] && /^[0-9]+ packages? (has|have) (an? )?(invalid|missing) (registry signatures?|attestations?)( but the registry is providing signing keys)?:$/ { verdict = 1 }
       !seen && /^npm error code / { seen = 1; code = substr($0, 16); next }
       seen && !found && /^npm error / && !/^npm error (errno|syscall) / { reason = substr($0, 11); found = 1 }
       END { if (verdict || code !~ codes) exit 1
             print code "\t" reason }' "$WORK/out" "$WORK/err"
}

attempt=1; total=$(retry_total); args=(audit signatures)
while :; do
  rc=0
  npm "${args[@]}" >"$WORK/out" 2>"$WORK/err" || rc=$?
  cat "$WORK/out"
  cat "$WORK/err" >&2
  [ "$rc" -ne 0 ] || exit 0
  failure=$(read_failure) || exit "$rc"
  code=${failure%%$'\t'*} reason=${failure#*$'\t'}
  # the script's own line (the named line or a retry line) follows: it starts a line
  if [ -s "$WORK/err" ] && [ -n "$(tail -c 1 "$WORK/err")" ]; then echo >&2; fi
  if ! rest=$(retry_rest "$attempt"); then
    err "the registry could not be read in ${attempt} attempts (code ${code}${reason:+, ${reason}}); the signatures and attestations of $1 were not judged (Req 7.5)"
    exit 1
  fi
  attempt=$((attempt + 1))
  echo "npm-audit-signatures: retrying npm audit signatures in ${rest%%|*}s (attempt ${attempt} of ${total}): code ${code}${reason:+, ${reason}}" >&2
  sleep "${rest%%|*}"
  # a cache of its own for this attempt, so it reads the registry (see above)
  mkdir "$WORK/cache-$attempt"
  args=(audit signatures --cache "$WORK/cache-$attempt")
done
