#!/usr/bin/env bash
# Tests for scripts/trivy-env-check.sh: the one check of Trivy's environment,
# run by its four callers before they start Trivy (scan-image.sh,
# vex-consumer.sh's trivy --scan, convert-vuln-report.sh, control-check.sh). It is not run before
# every Trivy start: the published recipe the consumer smoke step runs starts
# Trivy without it. Trivy reads every TRIVY_ variable as a setting of its
# own, and with the flags the callers pass, TRIVY_SKIP_DIRS and three more still
# emptied a report on Trivy 0.77.0 (Req 6.70). The one variable let through is
# TRIVY_DB_REPOSITORY, and only with the policy's feeds.trivy-db (Req 7.13).
#
# Each case runs the check with only the variables it names beside PATH and
# HOME, so what the runner's own environment holds cannot decide a case. The
# sandbox declares a fork's mirror as feeds.trivy-db, so a check that keeps
# ghcr.io/aquasecurity/trivy-db:2 as its own constant fails.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/trivy-env-check.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

TRIAGE='triage:
  aperture: [CRITICAL, HIGH]
  ceilings: {CRITICAL: 30d, HIGH: 90d}
  kev_ceiling: 14d
  expiry_warning: 14d
  kev_feed: https://example.invalid/kev.json'
fresh() { # a policy file with the triage section every query needs and the mirror
  SB=$(mktemp -d)
  printf '%s\nfeeds:\n  trivy-db: mirror.example/trivy-db:2\n' "$TRIAGE" > "$SB/catalogue-policy.yaml"
}
chk() { # [NAME=value ...]: exit code in rc, stdout in out, stderr in err
  env -i PATH="$PATH" HOME="${HOME:-/tmp}" "$@" "$CHECK" "$SB" > "$SB/stdout" 2> "$SB/stderr"; rc=$?
  out=$(cat "$SB/stdout"); err=$(cat "$SB/stderr")
}
shown() { printf 'rc=%s\nstdout: %s\nstderr: %s\n' "$rc" "$out" "$err"; }

# 1: no TRIVY_ variable at all: exit 0, nothing printed, so the caller starts
#    Trivy (a pull request gate run by hand sets no database address either).
fresh
chk
[ "$rc" -eq 0 ] && [ -z "$out" ] && [ -z "$err" ] && pass "a clean environment: exit 0, nothing printed" || fail "a clean environment: exit 0, nothing printed" "$(shown)"

# 2: a name nobody measured is refused like the measured ones: the next Trivy
#    release can add an option that hides findings too. The reason goes to
#    stdout, where every caller reads it to wrap with its own prefix.
fresh
chk TRIVY_FOO=bar
[ "$rc" -eq 1 ] && pass "TRIVY_FOO set: exit 1" || fail "TRIVY_FOO set: exit 1" "$(shown)"
grep -qF "TRIVY_FOO" <<<"$out" && [ -z "$err" ] && pass "naming it on stdout" || fail "naming it on stdout" "$(shown)"

# 3: every name found is named, so one run tells the owner all of them.
fresh
chk TRIVY_FOO=bar TRIVY_SKIP_DIRS=usr/share/grafana
[ "$rc" -eq 1 ] && grep -qF "TRIVY_FOO" <<<"$out" && grep -qF "TRIVY_SKIP_DIRS" <<<"$out" \
  && pass "two names set: both named" || fail "two names set: both named" "$(shown)"

# 4: the database's address passes when it holds the declared one, here the
#    sandbox's mirror (build.yml and rescan.yml set it from the policy file).
fresh
chk TRIVY_DB_REPOSITORY=mirror.example/trivy-db:2
[ "$rc" -eq 0 ] && [ -z "$out" ] && [ -z "$err" ] && pass "the declared database address: exit 0, nothing printed" || fail "the declared database address: exit 0, nothing printed" "$(shown)"

# 5: another address is refused, naming the variable, the value it holds and
#    the declared one: a step can write it to $GITHUB_ENV in the heredoc form,
#    which the workflow lint does not see (second review of #536, finding 7).
fresh
chk TRIVY_DB_REPOSITORY=example.invalid/trivy-db:2
[ "$rc" -eq 1 ] && grep -qF "TRIVY_DB_REPOSITORY" <<<"$out" && grep -qF "example.invalid/trivy-db:2" <<<"$out" && grep -qF "mirror.example/trivy-db:2" <<<"$out" \
  && pass "another database address: exit 1, naming the variable, its value and the declared one" || fail "another database address: exit 1, naming the variable, its value and the declared one" "$(shown)"

# 6: with the variable set and no declared address to hold it to, the check
#    cannot decide: exit 2, the cause named by triage-policy.sh on stderr, and
#    never a pass (Req 7.13: no script keeps an address of its own).
SB=$(mktemp -d)
printf '%s\n' "$TRIAGE" > "$SB/catalogue-policy.yaml"
chk TRIVY_DB_REPOSITORY=mirror.example/trivy-db:2
[ "$rc" -eq 2 ] && grep -qF "feeds.trivy-db" <<<"$err" && pass "no feeds.trivy-db with the variable set: exit 2, naming the key" || fail "no feeds.trivy-db with the variable set: exit 2, naming the key" "$(shown)"

# 7: the address is compared whole: one that only contains the declared one,
#    here the mirror with a character added, is another address and refused.
fresh
chk TRIVY_DB_REPOSITORY=mirror.example/trivy-db:2x
[ "$rc" -eq 1 ] && grep -qF "mirror.example/trivy-db:2x" <<<"$out" && pass "an address that only contains the declared one: exit 1, naming it" || fail "an address that only contains the declared one: exit 1, naming it" "$(shown)"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all trivy-env-check tests passed"
