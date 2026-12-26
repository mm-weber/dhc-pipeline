#!/usr/bin/env bash
# trivy-env-check.sh <root>
#
# The one check of Trivy's environment, run by its four callers before they
# start Trivy: scan-image.sh, vex-consumer.sh's trivy --scan,
# convert-vuln-report.sh, the conversion of a scan report into the image's
# attestation (Req 6.70 as widened in #539), and control-check.sh (Req 6.78). Trivy reads every TRIVY_
# variable as one of its own settings, so the flags a caller passes do not
# decide what a scan sees while the environment can still change it.
#
# Why (Req 6.70; the owner's decision B of 2026-12-15): measured on Trivy 0.77.0
# offline that day, with --config '', --ignorefile and --ignore-policy '' given,
# TRIVY_SKIP_DIRS, TRIVY_SKIP_FILES, TRIVY_IGNORE_STATUS and TRIVY_SCANNERS each
# still emptied a report, and a step's env: block can set one where no check
# looks. So any TRIVY_ variable is refused, every name it finds named.
#
# The one exception is TRIVY_DB_REPOSITORY, the database's address: build.yml
# and rescan.yml set it for the whole workflow from the policy file (Req 7.10,
# 7.13), and rescan's consumer smoke step reaches vex-consumer.sh's scan. It
# passes only when it holds the address the policy declares, feeds.trivy-db,
# read through triage-policy.sh: a step can write another address to
# $GITHUB_ENV in the heredoc form, which the workflow lint does not see (second
# review of #536, finding 7), and Trivy would then read a database the policy
# does not name while the attestation names the declared one.
#
# Exit 0, printing nothing: the environment is clean. Exit 1: the reason is
# printed on stdout, without a caller's prefix, for the caller to wrap with its
# own (what was not scanned, and what that means for it). Exit 2: the policy
# could not be read (triage-policy.sh names the cause on stderr).
set -uo pipefail
ROOT="${1:?usage: trivy-env-check.sh <root>}"
HERE="$(cd "$(dirname "$0")" && pwd)"

trivy_env=()
for name in $(compgen -e); do
  case "$name" in
    TRIVY_DB_REPOSITORY) ;;
    TRIVY_*) trivy_env+=("$name") ;;
  esac
done
if [ "${#trivy_env[@]}" -gt 0 ]; then
  echo "the environment sets ${trivy_env[*]}, Trivy settings other than TRIVY_DB_REPOSITORY, which can hide findings"
  exit 1
fi

if [ -n "${TRIVY_DB_REPOSITORY+set}" ]; then
  declared_db=$("$HERE/triage-policy.sh" "$ROOT" trivy-db) || exit 2
  if [ "$TRIVY_DB_REPOSITORY" != "$declared_db" ]; then
    echo "TRIVY_DB_REPOSITORY is '${TRIVY_DB_REPOSITORY}', not the address the policy file declares, feeds.trivy-db '${declared_db}' (Req 7.13)"
    exit 1
  fi
fi
