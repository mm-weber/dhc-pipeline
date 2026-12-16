#!/usr/bin/env bash
# Tests for scripts/scan-image.sh: the one scan both arms call.
#
# Why one script rather than a step per arm (task 9.1): the pull request gate
# and the release-time scan must apply the SAME inputs, or the gate stops
# predicting what release does. Two copies of a long trivy invocation drift on
# the first flag either one gains, and the drift is invisible: a scan missing
# --vex reports findings that are covered, a scan missing --ignorefile fails on
# accepted risk, and both look like a real result.
#
# Trivy itself is stubbed here: what this suite pins is the invocation and the
# refusals, not Trivy's matching, which ADR 0003 and the compiler tests cover.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCAN="$HERE/scan-image.sh"
FAILURES=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
has()  { grep -qF -- "$2" "$SB/argv" && pass "$1" || fail "$1" "$(cat "$SB/argv")"; }
hasnt() { grep -qF -- "$2" "$SB/argv" && fail "$1" "$(cat "$SB/argv")" || pass "$1"; }
# The argument right after a flag, read by line because the stub writes one
# argument per line: an empty argument is an empty line, which grep -F matches
# anywhere.
follows() { # label, flag, the argument that must come next
  awk -v f="$2" -v v="$3" 'p && $0 == v { found = 1 } { p = ($0 == f) } END { exit !found }' "$SB/argv" \
    && pass "$1" || fail "$1" "$(sed 's/^$/<empty>/' "$SB/argv")"
}

REF="ghcr.io/mm-weber/dhc/grafana@sha256:b6987eb3910fe3f4a05011f76f76c5d56728017a6db1afb491d7f4ba51ff182e"

fresh() { # sandbox with a compiled vex dir, an exception file and a stub trivy
  SB=$(mktemp -d)
  mkdir -p "$SB/vex" "$SB/triage/accepted-risk" "$SB/bin"
  printf '{"statements":[]}\n' > "$SB/vex/grafana.openvex.json"
  # The aperture comes from the policy file in the working directory
  # (Req 6.49): what the scanner is asked for is what the catalogue declared.
  # The database's address is declared there too, as feeds.trivy-db, with the
  # real file's value (Req 7.13).
  printf 'triage:\n  aperture: [CRITICAL, HIGH]\n  ceilings: {CRITICAL: 30d, HIGH: 90d}\n  kev_ceiling: 14d\n  expiry_warning: 14d\n  kev_feed: https://example.invalid/kev.json\nfeeds:\n  trivy-db: ghcr.io/aquasecurity/trivy-db:2\n' > "$SB/catalogue-policy.yaml"
  cat > "$SB/bin/trivy" <<'STUB'
#!/usr/bin/env bash
# Record the invocation, then write the report trivy would have written.
printf '%s\n' "$@" > "${STUB_ARGV}"
out=""
prev=""
for a in "$@"; do
  [ "$prev" = "--output" ] && out="$a"
  prev="$a"
done
[ -n "${STUB_NO_REPORT:-}" ] || printf '{"SchemaVersion":2,"CreatedAt":"2026-08-28T06:00:00Z","Results":[]}\n' > "$out"
exit "${STUB_RC:-0}"
STUB
  chmod +x "$SB/bin/trivy"
  export STUB_ARGV="$SB/argv"
}

run() { # extra args after the fixed four
  PATH="$SB/bin:$PATH" "$SCAN" "$REF" grafana "$SB/vex" "$SB/report.json" "$@" 2>&1
}

# 1: the compiled documents and the exception file are both applied, and the
#    report shape is the one both arms attest (Req 2.8, 6.55).
fresh
printf 'exceptions: []\n' > "$SB/triage/accepted-risk/grafana.yaml"
out=$(cd "$SB" && run); rc=$?
[ "$rc" -eq 0 ] && pass "a clean scan exits 0" || fail "a clean scan exits 0" "$out"
has "applies the compiled document"   "--vex"
has "by path"                          "$SB/vex/grafana.openvex.json"
has "applies the accepted-risk file"   "--ignorefile"
has "by path"                          "triage/accepted-risk/grafana.yaml"
has "keeps suppressed findings"        "--show-suppressed"
has "writes json"                      "--format"
has "to the named report"              "$SB/report.json"
has "within the declared aperture, in its order" "CRITICAL,HIGH"
has "over os and library packages"     "os,library"
has "never fails on findings itself"   "--exit-code"
has "and names the ref last"           "$REF"
check_last=$(tail -1 "$SB/argv")
[ "$check_last" = "$REF" ] && pass "the ref is the final argument" || fail "the ref is the final argument" "$check_last"

# 1b: a fork's wider aperture reaches the scanner unchanged.
fresh
printf 'triage:\n  aperture: [CRITICAL, HIGH, MEDIUM]\n  ceilings: {CRITICAL: 30d, HIGH: 90d, MEDIUM: 180d}\n  kev_ceiling: 14d\n  expiry_warning: 14d\n  kev_feed: https://example.invalid/kev.json\n' > "$SB/catalogue-policy.yaml"
(cd "$SB" && run) >/dev/null
has "a wider aperture is scanned as declared" "CRITICAL,HIGH,MEDIUM"

# 2: no exception file is a normal state (most definitions have none).
fresh
out=$(cd "$SB" && run); rc=$?
[ "$rc" -eq 0 ] && pass "no exception file still scans" || fail "no exception file still scans" "$out"

# 3: several compiled documents each arrive as their own --vex.
fresh
printf '{"statements":[]}\n' > "$SB/vex/second.json"
(cd "$SB" && run) >/dev/null
n=$(grep -cF -- "--vex" "$SB/argv")
[ "$n" = "2" ] && pass "one --vex per compiled document" || fail "one --vex per compiled document" "got $n"

# 4: an empty vex dir is not a failure: ADR 0003 says a digest can legitimately
#    have nothing to say, and the scan still has to run.
fresh
rm -f "$SB/vex"/*.json
out=$(cd "$SB" && run); rc=$?
[ "$rc" -eq 0 ] && pass "an empty vex dir still scans" || fail "an empty vex dir still scans" "$out"
hasnt "and passes no --vex" "--vex"

# 5: scanning a pushed digest reads the registry, not the local daemon, and
#    scans one named platform manifest (Req 2.8, 2.22).
fresh
(cd "$SB" && run --remote --platform linux/arm64) >/dev/null
has "reads the image from the registry" "--image-src"
has "remotely"                          "remote"
has "for the named platform"            "linux/arm64"

# 6: a trivy failure is a failing scan, named. Req 2.26 turns that into "sign
#    nothing, tag nothing" at the workflow level, which it can only do if the
#    script refuses rather than returning a half report.
fresh
out=$(cd "$SB" && STUB_RC=2 run); rc=$?
[ "$rc" -ne 0 ] && pass "a trivy failure fails the scan" || fail "a trivy failure fails the scan" "$out"
grep -qF "$REF" <<<"$out" && pass "naming the ref" || fail "naming the ref" "$out"

# 7: trivy exiting 0 while writing no report is the shape Req 2.26 is really
#    about: a manifest that ends up with no report at all.
fresh
out=$(cd "$SB" && STUB_NO_REPORT=1 run); rc=$?
[ "$rc" -ne 0 ] && pass "no report written fails the scan" || fail "no report written fails the scan" "$out"
grep -qF "no report" <<<"$out" && pass "saying no report was produced" || fail "saying no report was produced" "$out"

# 8: Trivy starts with no configuration file and no ignore file but the
#    definition's exceptions (Req 6.70). Trivy 0.77.0 loads a trivy.yaml in the
#    directory it runs in unasked and follows its ignorefile: key, and reads a
#    .trivyignore there; --config '' stops the load, and an explicit
#    --ignorefile wins over TRIVY_IGNOREFILE. So a definition without
#    exceptions and a trivy.yaml naming hack/scan-ignores.yaml scans as if
#    neither were there.
fresh
printf 'exceptions: []\n' > "$SB/triage/accepted-risk/grafana.yaml"
(cd "$SB" && run) >/dev/null
follows "with exceptions: --config gets an empty argument" --config ""
follows "and --ignorefile the definition's exceptions file" --ignorefile "triage/accepted-risk/grafana.yaml"
fresh
printf 'ignorefile: hack/scan-ignores.yaml\n' > "$SB/trivy.yaml"
(cd "$SB" && run) >/dev/null
follows "without, beside a trivy.yaml: --config gets an empty argument" --config ""
follows "and --ignorefile an empty argument" --ignorefile ""

# 9: Trivy gets --ignore-policy '', so no ignore policy hides anything
#    (Req 6.70). Measured on Trivy 0.77.0 offline on 2026-12-15: with
#    --config '' and --ignorefile '', a Rego policy named by TRIVY_IGNORE_POLICY
#    still hid CVE-2022-28346; --ignore-policy '' showed it again. The variable
#    itself is refused before Trivy starts (case 10), so it is not set here.
fresh
printf 'exceptions: []\n' > "$SB/triage/accepted-risk/grafana.yaml"
(cd "$SB" && run) >/dev/null
follows "with exceptions: --ignore-policy gets an empty argument" --ignore-policy ""
fresh
(cd "$SB" && run) >/dev/null
follows "without them: --ignore-policy gets an empty argument" --ignore-policy ""

# 10: a Trivy setting in the environment stops the scan before Trivy starts
#     (Req 6.70), and a scan that did not run has no usable result (Req 2.26).
#     Measured on Trivy 0.77.0 offline on 2026-12-15: with --config '',
#     --ignorefile and --ignore-policy '' given, TRIVY_SKIP_DIRS,
#     TRIVY_SKIP_FILES, TRIVY_IGNORE_STATUS and TRIVY_SCANNERS each still took a
#     report from 22 findings to 0. One line TRIVY_SKIP_DIRS: usr/share/grafana
#     in the env of build.yml's scan step would empty grafana's scan.
fresh
out=$(cd "$SB" && TRIVY_SKIP_DIRS=usr/share/grafana run); rc=$?
[ "$rc" -ne 0 ] && pass "TRIVY_SKIP_DIRS set: the scan fails" || fail "TRIVY_SKIP_DIRS set: the scan fails" "$out"
grep -qF "TRIVY_SKIP_DIRS" <<<"$out" && pass "naming the variable" || fail "naming the variable" "$out"
grep -qF "Req 6.70" <<<"$out" && pass "citing Req 6.70" || fail "citing Req 6.70" "$out"
[ ! -e "$SB/argv" ] && pass "and trivy never starts" || fail "and trivy never starts" "$(sed 's/^$/<empty>/' "$SB/argv")"

# 11: the vulnerability database's address is the one TRIVY_ variable a scan
#     runs with, and it reaches Trivy unchanged. build.yml and rescan.yml set
#     TRIVY_DB_REPOSITORY for the whole workflow from the policy file's
#     feeds.trivy-db (Req 7.10, 7.13): refusing it would stop every scan, and
#     dropping it would scan with Trivy's default database while the
#     attestation names the declared one (fill-scanner-db.sh, Req 6.55).
fresh
# For this case only, the stub first writes down the address it was given.
mv "$SB/bin/trivy" "$SB/bin/trivy-stub"
cat > "$SB/bin/trivy" <<'WRAP'
#!/usr/bin/env bash
printf '%s\n' "${TRIVY_DB_REPOSITORY-<unset>}" > "$(dirname "$STUB_ARGV")/db-repository"
exec "$(dirname "$0")/trivy-stub" "$@"
WRAP
chmod +x "$SB/bin/trivy"
out=$(cd "$SB" && TRIVY_DB_REPOSITORY=ghcr.io/aquasecurity/trivy-db:2 run); rc=$?
[ "$rc" -eq 0 ] && pass "TRIVY_DB_REPOSITORY set: the scan exits 0" || fail "TRIVY_DB_REPOSITORY set: the scan exits 0" "$out"
[ -e "$SB/argv" ] && pass "and trivy is called" || fail "and trivy is called" "$out"
db=$(cat "$SB/db-repository" 2>/dev/null || echo "<trivy not called>")
[ "$db" = "ghcr.io/aquasecurity/trivy-db:2" ] && pass "with the declared database address" || fail "with the declared database address" "trivy saw: $db"

# 12: the database's address passes only with the value the policy file
#     declares, feeds.trivy-db (Req 6.70, 7.13). A step can write another
#     address to $GITHUB_ENV in the heredoc form, which the workflow lint does
#     not see (second review of #536, finding 7); the scan would then read a
#     database the policy does not name, and the attestation would still name
#     the declared one.
fresh
out=$(cd "$SB" && TRIVY_DB_REPOSITORY=example.invalid/trivy-db:2 run); rc=$?
[ "$rc" -ne 0 ] && pass "another database address: the scan fails" || fail "another database address: the scan fails" "$out"
grep -qF "TRIVY_DB_REPOSITORY" <<<"$out" && pass "naming the variable" || fail "naming the variable" "$out"
grep -qF "example.invalid/trivy-db:2" <<<"$out" && pass "the address it holds" || fail "the address it holds" "$out"
grep -qF "ghcr.io/aquasecurity/trivy-db:2" <<<"$out" && pass "and the declared one" || fail "and the declared one" "$out"
grep -qF "Req 6.70" <<<"$out" && pass "citing Req 6.70" || fail "citing Req 6.70" "$out"
[ ! -e "$SB/argv" ] && pass "and trivy never starts" || fail "and trivy never starts" "$(sed 's/^$/<empty>/' "$SB/argv")"

# 13: the declared address is read from the policy file, not kept in the
#     script (Req 7.13). A fork that mirrors the Trivy database changes
#     feeds.trivy-db and the workflows' TRIVY_DB_REPOSITORY together, the
#     policy file's own example; its scan runs with the mirror. A script with
#     ghcr.io/aquasecurity/trivy-db:2 as its own constant would refuse it.
fresh
sed -i 's#trivy-db: ghcr.io/aquasecurity/trivy-db:2#trivy-db: mirror.example/trivy-db:2#' "$SB/catalogue-policy.yaml"
# For this case only, the stub first writes down the address it was given.
mv "$SB/bin/trivy" "$SB/bin/trivy-stub"
cat > "$SB/bin/trivy" <<'WRAP'
#!/usr/bin/env bash
printf '%s\n' "${TRIVY_DB_REPOSITORY-<unset>}" > "$(dirname "$STUB_ARGV")/db-repository"
exec "$(dirname "$0")/trivy-stub" "$@"
WRAP
chmod +x "$SB/bin/trivy"
out=$(cd "$SB" && TRIVY_DB_REPOSITORY=mirror.example/trivy-db:2 run); rc=$?
[ "$rc" -eq 0 ] && pass "a fork's declared mirror: the scan exits 0" || fail "a fork's declared mirror: the scan exits 0" "$out"
[ -e "$SB/argv" ] && pass "and trivy is called" || fail "and trivy is called" "$out"
db=$(cat "$SB/db-repository" 2>/dev/null || echo "<trivy not called>")
[ "$db" = "mirror.example/trivy-db:2" ] && pass "with the mirror's address" || fail "with the mirror's address" "trivy saw: $db"

# 14: every TRIVY_ name but the database's address is refused, not only the
#     four measured ones (Req 6.70; second review of #536, finding 8): Trivy
#     reads each of its options from a TRIVY_ variable, and the next release can
#     add one that hides findings too.
fresh
out=$(cd "$SB" && TRIVY_FOO=bar run); rc=$?
[ "$rc" -ne 0 ] && pass "TRIVY_FOO set: the scan fails" || fail "TRIVY_FOO set: the scan fails" "$out"
grep -qF "TRIVY_FOO" <<<"$out" && pass "naming the variable" || fail "naming the variable" "$out"
[ ! -e "$SB/argv" ] && pass "and trivy never starts" || fail "and trivy never starts" "$(sed 's/^$/<empty>/' "$SB/argv")"

# 15: the refusal holds for a pushed digest read from the registry (Req 6.70;
#     second review of #536, finding 8). The release scan (build.yml) and the
#     rescan (rescan.yml) call this script with --remote, and only the pull
#     request gate without it.
fresh
out=$(cd "$SB" && TRIVY_SKIP_DIRS=usr/share/grafana run --remote --platform linux/arm64); rc=$?
[ "$rc" -ne 0 ] && pass "TRIVY_SKIP_DIRS set, --remote --platform: the scan fails" || fail "TRIVY_SKIP_DIRS set, --remote --platform: the scan fails" "$out"
grep -qF "TRIVY_SKIP_DIRS" <<<"$out" && pass "naming the variable" || fail "naming the variable" "$out"
[ ! -e "$SB/argv" ] && pass "and trivy never starts" || fail "and trivy never starts" "$(sed 's/^$/<empty>/' "$SB/argv")"

# 16: when the shared check cannot read the declared address (exit 2), the
#     scan stops there with exit 2 and Trivy never starts (Req 7.13): the
#     database's address is set and the policy has no feeds.trivy-db to hold
#     it to, which is never a pass.
fresh
sed -i '/^feeds:/,$d' "$SB/catalogue-policy.yaml"
out=$(cd "$SB" && TRIVY_DB_REPOSITORY=ghcr.io/aquasecurity/trivy-db:2 run); rc=$?
[ "$rc" -eq 2 ] && pass "no feeds.trivy-db with the address set: the scan exits 2" || fail "no feeds.trivy-db with the address set: the scan exits 2" "rc=$rc" "$out"
grep -qF "feeds.trivy-db" <<<"$out" && pass "naming the key" || fail "naming the key" "$out"
[ ! -e "$SB/argv" ] && pass "and trivy never starts" || fail "and trivy never starts" "$(sed 's/^$/<empty>/' "$SB/argv")"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all scan-image tests passed"
