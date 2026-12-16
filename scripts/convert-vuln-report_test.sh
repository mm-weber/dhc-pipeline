#!/usr/bin/env bash
# Tests for scripts/convert-vuln-report.sh <report.json> <out.json>: the one
# conversion of a scan report into the image's signed vulnerability record
# (trivy convert --format cosign-vuln), run by the release (build.yml) and by
# the daily re-attestation (reattest.sh) alike, so the two cannot drift.
#
# Why the flags (Req 6.70; the owner's answer of 2026-12-16, option A): trivy
# convert reads Trivy's own inputs as a scan does. Measured on Trivy 0.77.0
# offline that day on a 22-finding report: a trivy.yaml with severity:
# [CRITICAL], or TRIVY_SEVERITY, cut the signed record to 6; a trivy.yaml
# ignorefile:, a .trivyignore, TRIVY_IGNOREFILE or TRIVY_IGNORE_POLICY each
# removed the watched finding from it. With --config '', --ignorefile '',
# --ignore-policy '' and --severity CRITICAL,HIGH given, all 22 stayed.
#
# Trivy itself is stubbed here: what this suite pins is the invocation, not
# Trivy's conversion.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CONVERT="$HERE/convert-vuln-report.sh"
FAILURES=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
argv() { sed 's/^$/<empty>/' "$SB/argv" 2>/dev/null || echo "<trivy not called>"; }
# The argument right after a flag, read by line because the stub writes one
# argument per line: an empty argument is an empty line.
follows() { # label, flag, the argument that must come next
  awk -v f="$2" -v v="$3" 'p && $0 == v { found = 1 } { p = ($0 == f) } END { exit !found }' "$SB/argv" 2>/dev/null \
    && pass "$1" || fail "$1" "$(argv)"
}
# follows() reads a flag's first appearance only, so a second --ignorefile
# <file> after the empty one would pass it unseen.
once() { # flag: given exactly once
  [ "$(grep -cxF -- "$1" "$SB/argv" 2>/dev/null)" = 1 ] && pass "$1 is given exactly once" || fail "$1 is given exactly once" "$(argv)"
}

fresh() { # sandbox with a scan report, the policy file and a stub trivy
  SB=$(mktemp -d)
  mkdir -p "$SB/bin"
  printf '{"SchemaVersion":2,"CreatedAt":"2026-08-28T06:00:00Z","Results":[]}\n' > "$SB/report.json"
  # The aperture comes from the policy file in the working directory
  # (Req 6.49), as scan-image.sh reads it: the signed record keeps exactly the
  # severities the catalogue declared.
  printf 'triage:\n  aperture: [CRITICAL, HIGH]\n  ceilings: {CRITICAL: 30d, HIGH: 90d}\n  kev_ceiling: 14d\n  expiry_warning: 14d\n  kev_feed: https://example.invalid/kev.json\nfeeds:\n  trivy-db: ghcr.io/aquasecurity/trivy-db:2\n' > "$SB/catalogue-policy.yaml"
  cat > "$SB/bin/trivy" <<'STUB'
#!/usr/bin/env bash
# Record the invocation, then write the predicate trivy would have written.
printf '%s\n' "$@" > "${STUB_ARGV}"
out=""
prev=""
for a in "$@"; do
  [ "$prev" = "--output" ] && out="$a"
  prev="$a"
done
[ -n "$out" ] && printf '{"scanner":{"uri":"pkg:github/aquasecurity/trivy@v0.77.0"},"scanner_result":[]}\n' > "$out"
exit 0
STUB
  chmod +x "$SB/bin/trivy"
  export STUB_ARGV="$SB/argv"
}

# Every conversion runs under env -i, as trivy-env-check_test.sh runs its
# check: what the caller's environment holds (a TRIVY_DB_REPOSITORY on a
# runner, say) cannot decide a case. A case's own variables come as
# NAME=value words.
in_env() { env -i PATH="$SB/bin:$PATH" HOME="${HOME:-/tmp}" STUB_ARGV="$SB/argv" "$@" 2>&1; }
run() { # [NAME=value...]: the sandbox's report converted, no root given
  in_env "$@" "$CONVERT" "$SB/report.json" "$SB/vuln.json"
}
run_root() { # root [NAME=value...]: the same, given that root
  local root="$1"; shift
  in_env "$@" "$CONVERT" "$SB/report.json" "$SB/vuln.json" "$root"
}

# 1: trivy convert writes the cosign-vuln predicate with none of Trivy's own
#    inputs and the declared aperture, the report last (Req 6.70, 6.49).
fresh
out=$(cd "$SB" && run); rc=$?
[ "$rc" -eq 0 ] && pass "a conversion exits 0" || fail "a conversion exits 0" "rc=$rc" "$out"
[ "$(head -n 1 "$SB/argv" 2>/dev/null)" = "convert" ] && pass "trivy convert is called" || fail "trivy convert is called" "$(argv)"
follows "as cosign-vuln"                               --format cosign-vuln
follows "to the named predicate"                       --output "$SB/vuln.json"
follows "--config gets an empty argument"              --config ""
follows "--ignorefile gets an empty argument"          --ignorefile ""
follows "--ignore-policy gets an empty argument"       --ignore-policy ""
follows "--severity gets the declared aperture, in its order" --severity "CRITICAL,HIGH"
for flag in --config --ignorefile --ignore-policy --severity; do once "$flag"; done
[ "$(tail -n 1 "$SB/argv" 2>/dev/null)" = "$SB/report.json" ] && pass "and the report is the final argument" || fail "and the report is the final argument" "$(argv)"

# 2: a Trivy setting in the environment stops the conversion before Trivy
#    starts, naming it, as it stops the scan (Req 6.70 as widened in #539).
#    TRIVY_SEVERITY=CRITICAL is the measured route: it cut the signed record
#    from 22 findings to 6 on 2026-12-16.
fresh
out=$(cd "$SB" && run TRIVY_SEVERITY=CRITICAL); rc=$?
[ "$rc" -ne 0 ] && pass "TRIVY_SEVERITY set: the conversion fails" || fail "TRIVY_SEVERITY set: the conversion fails" "rc=$rc" "$out"
grep -qF "TRIVY_SEVERITY" <<<"$out" && pass "naming the variable" || fail "naming the variable" "$out"
grep -qF "Req 6.70" <<<"$out" && pass "citing Req 6.70" || fail "citing Req 6.70" "$out"
[ ! -e "$SB/argv" ] && pass "and trivy never starts" || fail "and trivy never starts" "$(argv)"

# 3: the policy is read from the root the script is given, not from the folder
#    it starts in: reattest.sh is handed a root (rescan.yml passes .), and a
#    conversion that read its own folder's policy would sign with whatever
#    aperture and database address that folder declares. Started in a folder
#    with no catalogue-policy.yaml, given the sandbox as its root, whose
#    aperture (with MEDIUM) differs from the repository's.
fresh
printf 'triage:\n  aperture: [CRITICAL, HIGH, MEDIUM]\n  ceilings: {CRITICAL: 30d, HIGH: 90d, MEDIUM: 180d}\n  kev_ceiling: 14d\n  expiry_warning: 14d\n  kev_feed: https://example.invalid/kev.json\nfeeds:\n  trivy-db: ghcr.io/aquasecurity/trivy-db:2\n' > "$SB/catalogue-policy.yaml"
mkdir "$SB/elsewhere"
out=$(cd "$SB/elsewhere" && run_root "$SB"); rc=$?
[ "$rc" -eq 0 ] && pass "given a root: the conversion exits 0" || fail "given a root: the conversion exits 0" "rc=$rc" "$out"
follows "--severity gets the root's aperture, in its order" --severity "CRITICAL,HIGH,MEDIUM"

# 4: the database address is checked against the root's policy too, not the
#    starting folder's (Req 7.13): there the folder declares a mirror, the root
#    the address TRIVY_DB_REPOSITORY holds, and the conversion goes ahead.
fresh
mkdir "$SB/elsewhere"
sed 's#trivy-db: .*#trivy-db: mirror.example/trivy-db:2#' "$SB/catalogue-policy.yaml" > "$SB/elsewhere/catalogue-policy.yaml"
out=$(cd "$SB/elsewhere" && run_root "$SB" TRIVY_DB_REPOSITORY=ghcr.io/aquasecurity/trivy-db:2); rc=$?
[ "$rc" -eq 0 ] && pass "the root's database address, not the folder's: the conversion exits 0" || fail "the root's database address, not the folder's: the conversion exits 0" "rc=$rc" "$out"
[ "$(head -n 1 "$SB/argv" 2>/dev/null)" = "convert" ] && pass "and trivy convert is called" || fail "and trivy convert is called" "$(argv)"

# 5: a policy the check cannot read the database address from is a run that
#    judged nothing: exit 2, and Trivy never starts. The root declares no
#    feeds while TRIVY_DB_REPOSITORY is set, so there is nothing to compare it
#    with, and converting anyway would sign with an address nobody declared.
fresh
printf 'triage:\n  aperture: [CRITICAL, HIGH]\n  ceilings: {CRITICAL: 30d, HIGH: 90d}\n  kev_ceiling: 14d\n  expiry_warning: 14d\n  kev_feed: https://example.invalid/kev.json\n' > "$SB/catalogue-policy.yaml"
out=$(cd "$SB" && run TRIVY_DB_REPOSITORY=ghcr.io/aquasecurity/trivy-db:2); rc=$?
[ "$rc" -eq 2 ] && pass "no feeds.trivy-db to check TRIVY_DB_REPOSITORY against: exit 2" || fail "no feeds.trivy-db to check TRIVY_DB_REPOSITORY against: exit 2" "rc=$rc" "$out"
[ ! -e "$SB/argv" ] && pass "and trivy never starts" || fail "and trivy never starts" "$(argv)"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all convert-vuln-report tests passed"
