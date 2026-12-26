#!/usr/bin/env bash
# Tests for scripts/consumer-smoke.sh: the daily consumer smoke test (task
# 13.4, Req 9.13). The recipe README.md publishes between the
# render-verification markers is extracted and its commands run unchanged,
# one step per shell, with REF set to one published digest; each step is ok
# or failed, and a failed step reports its exit code; then the authoritative
# consumer's suppressions are asserted from the same extracted document: a
# not_affected or fixed statement whose finding the authoritative consumer
# still REPORTS is a missing suppression and fails the run; the other
# consumers go into the portability block. ADR 0004's regression check rides
# along: trivy reading `--vex oci` must suppress what the extracted document
# suppresses, or the authoritative consumer is missing suppressions for
# anyone who follows that reading. cosign, jq, trivy, grype and docker are
# stubbed; the recipe text is the real renderer's shape.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
SMOKE="$HERE/consumer-smoke.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/root/scripts"
cp "$ROOT/catalogue-policy.yaml" "$SB/root/"
# The cases start with the gating switch off, so the sandbox copy is set to off whatever the live file declares: a
# catalogue that turns the switch on must not get a red suite (found on 2026-12-26 on a copy with the switch on).
sed -i 's/^  gating: .*$/  gating: false/' "$SB/root/catalogue-policy.yaml"
[ "$(grep -c '^  gating: false$' "$SB/root/catalogue-policy.yaml")" -eq 1 ] || { echo "FAIL the sandbox policy file has no single consumers.gating line to set to false: the suite ends here"; exit 1; }
cp "$HERE/triage-policy.sh" "$HERE/trivy-env-check.sh" "$HERE/vex-consumer.sh" "$HERE/vex-portability.sh" "$SB/root/scripts/"
# The README with the rendered recipe, the real shape
cat > "$SB/root/README.md" <<'EOF'
# demo

<!-- render-verification:begin -->
```sh
# rendered by scripts/render-verification.sh from catalogue-policy.yaml; do not edit
set -euo pipefail
# Save this block as a file and run it with bash: the line above stops the run at the first failed check.
# Pasted into a terminal instead, a failed check would end that shell session.
REF=ghcr.io/acme/dhc/IMAGE:TAG        # any catalogue tag, e.g. grafana:13.1.3-alpine3.23
ISSUER='--certificate-oidc-issuer https://token.actions.githubusercontent.com'
BUILD='--certificate-identity https://github.com/acme/dhc/.github/workflows/build.yml@refs/heads/main'
RESCAN='--certificate-identity https://github.com/acme/dhc/.github/workflows/rescan.yml@refs/heads/main'

cosign verify $ISSUER $BUILD "$REF"                          # signature: the release workflow on main
cosign verify-attestation $ISSUER $BUILD --type spdxjson "$REF" \
  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM
{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF" 2>/dev/null \
  || cosign verify-attestation $ISSUER $RESCAN --type openvex "$REF"; } \
  | jq -r '.payload | @base64d | fromjson | .predicate' > openvex.json   # VEX: releaser or re-attester
trivy image --vex openvex.json --show-suppressed --severity CRITICAL,HIGH "$REF"   # authoritative consumer
grype "$REF" --vex openvex.json                                                    # declared consumer, informational
# BuildKit provenance is attached at build time as supplementary detail; no policy verifies it
# (Req 2.25). Inspect it with the buildx CLI plugin:
docker buildx imagetools inspect "$REF" --format '{{ json .Provenance }}'
```
<!-- render-verification:end -->
EOF
# The attested OpenVEX document the stubbed cosign returns: two statements
VEXDOC='{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","statements":[
 {"vulnerability":{"name":"CVE-2026-2001"},"status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/grafana/tempo@v1.5.1"}]}]},
 {"vulnerability":{"name":"CVE-2026-2002"},"status":"fixed","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:apk/alpine/libssl3@3.5.7-r1"}]}]},
 {"vulnerability":{"name":"CVE-2026-7001"},"status":"fixed","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/stdlib@v1.26.4"}]}]},
 {"vulnerability":{"name":"CVE-2026-5001"},"status":"affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/x@1"}]}]}]}'
printf '%s' "$VEXDOC" > "$SB/vexdoc.json"
cat > "$SB/bin/cosign" <<'STUB'
#!/usr/bin/env bash
printf 'cosign %s\n' "$*" >> "${STUB_ARGV}"
[ "${STUB_COSIGN_FAIL:-}" = "$1" ] && { echo "stub: $1 refused" >&2; exit 1; }
case "$2" in
  --certificate-oidc-issuer) ;;
esac
if [ "$1" = verify-attestation ]; then
  type=""; while [ $# -gt 0 ]; do [ "$1" = --type ] && type="$2"; shift; done
  [ -n "${STUB_COSIGN_FAIL_TYPE:-}" ] && [ "${STUB_COSIGN_FAIL_TYPE}" = "$type" ] && { echo "stub: verify-attestation --type $type refused" >&2; exit 1; }
  case "$type" in
    spdxjson) printf '{"payload":"%s"}\n' "$(printf '{"predicateType":"https://spdx.dev/Document","predicate":{"spdxVersion":"SPDX-2.3"}}' | base64 -w0)" ;;
    slsaprovenance1) [ -z "${STUB_PROV:-}" ] || cat "${STUB_PROV}"
      [ "${STUB_PROV_FAIL:-}" = 1 ] && { echo "stub: slsaprovenance1 refused" >&2; exit 1; } ;;
    openvex) printf '{"payload":"%s"}\n' "$(printf '{"predicateType":"https://openvex.dev/ns","predicate":%s}' "$(cat "${STUB_VEXDOC}")" | base64 -w0)" ;;
  esac
fi
exit 0
STUB
# trivy: JSON when asked (the adapter), a table otherwise (the recipe); the
# suppressed set depends on whether --vex oci or a file was given
cat > "$SB/bin/trivy" <<'STUB'
#!/usr/bin/env bash
printf 'trivy %s\n' "$*" >> "${STUB_ARGV}"
out=""; oci=""; while [ $# -gt 0 ]; do case "$1" in --output) out="$2"; shift 2 ;; --vex) [ "$2" = oci ] && oci=1; shift 2 ;; *) shift ;; esac; done
src="${STUB_TRIVY_JSON}"; [ -n "$oci" ] && [ -n "${STUB_TRIVY_OCI_JSON:-}" ] && src="${STUB_TRIVY_OCI_JSON}"
if [ -n "$out" ]; then cp "$src" "$out"; else echo "Total: 1 (HIGH: 1)"; fi
exit 0
STUB
cat > "$SB/bin/grype" <<'STUB'
#!/usr/bin/env bash
printf 'grype %s\n' "$*" >> "${STUB_ARGV}"
[ "${STUB_GRYPE_FAIL:-}" = 1 ] && { echo "grype stub failure" >&2; exit 1; }
if [[ " $* " == *" -o json "* ]]; then cat "${STUB_GRYPE_JSON}"; else echo "NAME  INSTALLED  VULNERABILITY"; fi
STUB
cat > "$SB/bin/docker" <<'STUB'
#!/usr/bin/env bash
printf 'docker %s\n' "$*" >> "${STUB_ARGV}"
echo '{"SLSA":{}}'
STUB
chmod +x "$SB/bin/"*
# trivy JSON: both statements suppressed by the file
cat > "$SB/trivy-good.json" <<'EOF'
{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-2026-1001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/apache/thrift@v0.23.1"}}],
 "ExperimentalModifiedFindings":[
  {"Type":"vulnerability","Status":"not_affected","Source":"openvex.json","Finding":{"VulnerabilityID":"CVE-2026-2001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/grafana/tempo@v1.5.1"}}},
  {"Type":"vulnerability","Status":"fixed","Source":"openvex.json","Finding":{"VulnerabilityID":"CVE-2026-2002","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=3.23.1"}}}]}]}
EOF
# trivy JSON: CVE-2026-2002 still REPORTED, the statement did not land
cat > "$SB/trivy-missing.json" <<'EOF'
{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-2026-2002","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=3.23.1"}}],
 "ExperimentalModifiedFindings":[
  {"Type":"vulnerability","Status":"not_affected","Source":"openvex.json","Finding":{"VulnerabilityID":"CVE-2026-2001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/grafana/tempo@v1.5.1"}}}]}]}
EOF
cat > "$SB/grype.json" <<'EOF'
{"matches":[{"vulnerability":{"id":"CVE-2026-2002","severity":"High"},"artifact":{"purl":"pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=alpine-3.23"}}],
 "ignoredMatches":[{"match":{"vulnerability":{"id":"CVE-2026-2001","severity":"High"},"artifact":{"purl":"pkg:golang/github.com/grafana/tempo@v1.5.1"}},"appliedIgnoreRules":[{"vulnerability":"CVE-2026-2001","namespace":"","vex-status":"not_affected"}]}]}
EOF
export STUB_ARGV="$SB/argv" STUB_VEXDOC="$SB/vexdoc.json" STUB_TRIVY_JSON="$SB/trivy-good.json" STUB_GRYPE_JSON="$SB/grype.json"
run() { : > "$STUB_ARGV"; (cd "$SB/root" && PATH="$SB/bin:$PATH" "$SMOKE" --root . --readme README.md --ref "$1" --out "$SB/smoke.md" --json "$SB/smoke.json" 2>&1); }
REF="ghcr.io/acme/dhc/grafana@sha256:aaaa"

# 1: a good day: every recipe step ran verbatim with the digest substituted, both suppressions land, exit 0
out=$(run "$REF"); rc=$?
[ "$rc" -eq 0 ] && pass "good day: exit 0" || fail "good day" "rc=$rc" "$out"
grep -q "cosign verify --certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-identity https://github.com/acme/dhc/.github/workflows/build.yml@refs/heads/main $REF" "$STUB_ARGV" && pass "the signature step ran with the recipe's identities and the smoke digest" || fail "signature step" "$(cat "$STUB_ARGV")"
grep -q "trivy image --vex openvex.json --show-suppressed --severity CRITICAL,HIGH $REF" "$STUB_ARGV" && pass "the trivy recipe step ran verbatim" || fail "trivy step" "$(cat "$STUB_ARGV")"
grep -q "grype $REF --vex openvex.json" "$STUB_ARGV" && pass "the grype recipe step ran verbatim" || fail "grype step" "$(cat "$STUB_ARGV")"
grep -q "docker buildx imagetools inspect $REF" "$STUB_ARGV" && pass "the provenance step ran" || fail "provenance step" "$(cat "$STUB_ARGV")"
# Wherever --vex oci stands: vex-consumer.sh puts the three empty flags of
# Req 6.70 first, and what counts is that a trivy call took that reading.
grep '^trivy image ' "$STUB_ARGV" | grep -qE -- ' --vex oci( |$)' && pass "the --vex oci reading was taken for the regression comparison" || fail "vex oci" "$(cat "$STUB_ARGV")"
grep -q "recipe: 6 step(s) ran, 0 failed" "$SB/smoke.md" && pass "the block counts the recipe steps" || fail "steps counted" "$(cat "$SB/smoke.md")"
grep -q "statements in the attested document: 3 suppressing (not_affected or fixed), 1 affected" "$SB/smoke.md" && pass "the block counts the document's statements" || fail "statement counts" "$(cat "$SB/smoke.md")"
grep -q "trivy (authoritative): 3 suppressing statement(s): 2 suppressed a reported finding, 1 had nothing to suppress (finding not reported), 0 missing" "$SB/smoke.md" && pass "the authoritative assertion tells suppressed from nothing-to-suppress" || fail "authoritative line" "$(cat "$SB/smoke.md")"
grep -q -- "--vex oci: same 2 suppression(s) as the extracted document" "$SB/smoke.md" && pass "the oci reading agrees" || fail "oci line" "$(cat "$SB/smoke.md")"
grep -q '#### VEX portability' "$SB/smoke.md" && grep -q 'grype: 1 agree, 1 DIVERGENCE, 0 absent' "$SB/smoke.md" && pass "the other consumer went into the portability block" || fail "portability" "$(cat "$SB/smoke.md")"
jq -e '.ref == "'"$REF"'" and .recipe.failed == 0 and .authoritative.suppressed == 2 and .authoritative.unneeded == 1 and .authoritative.missing == 0 and .oci.agrees == true' "$SB/smoke.json" >/dev/null && pass "the JSON record carries the three buckets" || fail "json" "$(cat "$SB/smoke.json")"

# 2: a recipe step fails: the run fails naming the step
export STUB_COSIGN_FAIL=verify
out=$(run "$REF"); rc=$?
unset STUB_COSIGN_FAIL
[ "$rc" -eq 1 ] && grep -q '::error::consumer-smoke: recipe step 1 failed (exit 1): cosign verify' <<<"$out" && pass "a failed recipe step fails the run naming the step" || fail "failed step" "rc=$rc" "$out"

# 3: a suppression missing in the authoritative consumer fails the run by name
export STUB_TRIVY_JSON="$SB/trivy-missing.json"
out=$(run "$REF"); rc=$?
export STUB_TRIVY_JSON="$SB/trivy-good.json"
[ "$rc" -eq 1 ] && grep -q '::error::consumer-smoke: CVE-2026-2002 (pkg:apk/alpine/libssl3@3.5.7-r1, fixed) is still reported by trivy: the published statement did not land in the authoritative consumer (Req 9.13)' <<<"$out" && pass "a missing authoritative suppression fails by name" || fail "missing suppression" "rc=$rc" "$out"
grep -q "trivy (authoritative): 3 suppressing statement(s): 1 suppressed a reported finding, 1 had nothing to suppress (finding not reported), 1 missing" "$SB/smoke.md" && pass "and the block says so" || fail "block on missing" "$(cat "$SB/smoke.md")"

# 4: the --vex oci reading suppresses less than the extracted document: the authoritative consumer
#    is missing a suppression for anyone who follows that reading (ADR 0004's regression check)
export STUB_TRIVY_OCI_JSON="$SB/trivy-missing.json"
out=$(run "$REF"); rc=$?
unset STUB_TRIVY_OCI_JSON
[ "$rc" -eq 1 ] && grep -q '::error::consumer-smoke: trivy --vex oci suppresses 1 statement(s), the extracted document 2: CVE-2026-2002' <<<"$out" && pass "an oci reading that suppresses less fails by name" || fail "oci less" "rc=$rc" "$out"

# 5: the other consumer failing is not a failure of the run: named in the block
export STUB_GRYPE_FAIL=1
out=$(run "$REF"); rc=$?
unset STUB_GRYPE_FAIL
[ "$rc" -eq 1 ] && grep -q 'recipe step 5 failed' <<<"$out" && pass "a failing grype recipe step is a failed instruction step (the recipe is the contract)" || fail "grype recipe fail" "rc=$rc" "$out"

# 6: no README markers: refused
printf '# nothing\n' > "$SB/root/README-empty.md"
out=$(cd "$SB/root" && PATH="$SB/bin:$PATH" "$SMOKE" --root . --readme README-empty.md --ref "$REF" --out "$SB/s.md" --json "$SB/s.json" 2>&1); rc=$?
[ "$rc" -eq 2 ] && grep -q "no rendered recipe between the render-verification markers" <<<"$out" && pass "a README without the recipe is refused" || fail "no recipe" "rc=$rc" "$out"

# 7: the provenance leg is asserted (slice 4.4.1; Req 9.13; finding 2.4 of the review of 2026-09-09:
#    "the provenance leg is never asserted, an empty result passes"). The recipe's provenance step, the
#    real renderer's shape, runs verbatim as step 7, the last one; jq and base64 are the real ones. What cosign
#    answers for --type slsaprovenance1 is the file STUB_PROV names (unset: nothing, exit 0).
cat > "$SB/prov-step" <<'EOF'
# SLSA provenance (Req 2.25): every digest released while the provenance mode is not off carries it. A digest
# released before that carries none until its definition is released again; the catalogue status issue names
# the supported digests that lack it.
# For a digest that carries none, the recipe stops at this step, the last one.
cosign verify-attestation $ISSUER $BUILD --type slsaprovenance1 "$REF" \
  | jq -r '.payload | @base64d' \
  | jq -es 'any(.[]; .predicate.runDetails.builder.id == "https://github.com/acme/dhc/.github/workflows/build.yml@refs/heads/main" and .predicate.buildDefinition.buildType == "https://actions.github.io/buildtypes/workflow/v1" and .predicate.buildDefinition.externalParameters.workflow.repository == "https://github.com/acme/dhc" and .predicate.buildDefinition.externalParameters.workflow.path == ".github/workflows/build.yml" and .predicate.buildDefinition.externalParameters.workflow.ref == "refs/heads/main")'   # SLSA provenance: signed by the release workflow, and built from this repository, workflow file and ref
EOF
echo '# Releases attest no SLSA provenance while release.provenance is off (Req 2.30); there is no step to run.' > "$SB/prov-off"
cp "$SB/root/README.md" "$SB/README-plain.md"
with_recipe_lines() { awk -v add="$1" '/^```$/ {while ((getline l < add) > 0) print l} {print}' "$SB/README-plain.md" > "$SB/root/README.md"; }
statement() { printf '{"payload":"%s"}\n' "$(printf '{"_type":"https://in-toto.io/Statement/v1","predicateType":"https://slsa.dev/provenance/v1","predicate":{"buildDefinition":{"buildType":"https://actions.github.io/buildtypes/workflow/v1","externalParameters":{"workflow":{"repository":"https://github.com/acme/dhc","path":".github/workflows/build.yml","ref":"%s"}}},"runDetails":{"builder":{"id":"https://github.com/acme/dhc/.github/workflows/build.yml@refs/heads/main"}}}}' "$1" | base64 -w0)"; }
PROV_NAME='cosign verify-attestation $ISSUER $BUILD --type slsaprovenan'
prov_fails() { # <label>: the run fails naming step 7, the provenance step, and the reports say so
  out=$(run "$REF"); rc=$?
  [ "$rc" -eq 1 ] && grep -qF "::error::consumer-smoke: recipe step 7 failed (exit 1): $PROV_NAME" <<<"$out" && grep -qF "recipe: 7 step(s) ran, 1 failed ($PROV_NAME)" "$SB/smoke.md" && jq -e '.recipe.ran == 7 and .recipe.failed == 1' "$SB/smoke.json" >/dev/null && pass "provenance: $1 fails the run naming the step" || fail "provenance: $1" "rc=$rc" "$out" "$(head -4 "$SB/smoke.md")"
}
with_recipe_lines "$SB/prov-step"
statement refs/heads/main > "$SB/prov-good"; statement refs/heads/other > "$SB/prov-other-ref"
printf '{"payload":"%s"}\n' "$(printf 'null' | base64 -w0)" > "$SB/prov-null"
export STUB_PROV="$SB/prov-good"
out=$(run "$REF"); rc=$?
[ "$rc" -eq 0 ] && grep -q "recipe: 7 step(s) ran, 0 failed" "$SB/smoke.md" && pass "provenance: a statement meeting the five expectations passes, the step counted" || fail "provenance: good statement" "rc=$rc" "$out" "$(head -4 "$SB/smoke.md")"
grep -q "cosign verify-attestation --certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-identity https://github.com/acme/dhc/.github/workflows/build.yml@refs/heads/main --type slsaprovenance1 $REF" "$STUB_ARGV" && pass "provenance: the step ran with the releaser's identity and the smoke digest" || fail "provenance: step ran" "$(cat "$STUB_ARGV")"
grep -E 'slsaprovenan' "$SB/smoke.md" | grep -qw ok && pass "provenance: the block names the step with its result (ok)" || fail "provenance: block names the step, ok" "$(cat "$SB/smoke.md")"
jq -e '[.recipe.steps[]? | select(.name | contains("--type slsaprovenan"))] | length == 1 and .[0].result == "ok"' "$SB/smoke.json" >/dev/null && pass "provenance: the JSON record names the step with its result (ok)" || fail "provenance: json names the step, ok" "$(jq -c .recipe "$SB/smoke.json")"
unset STUB_PROV
prov_fails "an empty result (cosign prints nothing, exit 0)"
jq -e '[.recipe.steps[]? | select(.name | contains("--type slsaprovenan"))] | length == 1 and .[0].result == "failed"' "$SB/smoke.json" >/dev/null && pass "provenance: the JSON record names the step with its result (failed)" || fail "provenance: json names the step, failed" "$(jq -c .recipe "$SB/smoke.json")"
export STUB_PROV="$SB/prov-good" STUB_PROV_FAIL=1
prov_fails "a refusal by cosign (exit 1), whatever it printed before"
unset STUB_PROV_FAIL
export STUB_PROV="$SB/prov-other-ref"
prov_fails "a statement missing one of the five expectations (another ref)"
export STUB_PROV="$SB/prov-null"
prov_fails "a payload that decodes to JSON null"
# the provenance mode off: the recipe holds a comment and no step; none is run, and the run is not failed for it
with_recipe_lines "$SB/prov-off"
unset STUB_PROV
out=$(run "$REF"); rc=$?
[ "$rc" -eq 0 ] && grep -q "recipe: 6 step(s) ran, 0 failed" "$SB/smoke.md" && ! grep -q slsaprovenance1 "$STUB_ARGV" && grep -q -- '--type openvex' "$STUB_ARGV" && pass "provenance off: no slsaprovenance1 step is run, the run passes" || fail "provenance off" "rc=$rc" "$out" "$(cat "$STUB_ARGV")"
cp "$SB/README-plain.md" "$SB/root/README.md"

# 8: the recipe opens with 'set -euo pipefail' (finding F11 of the requirements check: without it a
#    failed 'cosign verify-attestation ... | jq' exits 0 for a consumer). The smoke test runs the recipe
#    as published: the opening line is carried into every step's shell with the assignments, it is not a
#    step of its own, and its options are in force inside each step. The published recipe (the fixture
#    carries the line) with one more step that expands a variable nobody set: the seven steps run, none of
#    them is the 'set' line, and that last step fails (-u).
unset SMOKE_NEVER_SET
echo 'echo "seen ${SMOKE_NEVER_SET}"   # expands a variable nobody set' > "$SB/unset-step"
awk -v add="$SB/unset-step" '/^```$/ {while ((getline l < add) > 0) print l} {print}' "$SB/README-plain.md" > "$SB/root/README.md"
out=$(run "$REF"); rc8=$?
[ "$(grep -c "^set -euo pipefail$" "$SB/root/README.md")" -eq 1 ] \
  && jq -e '.recipe.ran == 7 and (.recipe.steps | length) == 7 and ([.recipe.steps[] | select(.name | startswith("set "))] | length) == 0' "$SB/smoke.json" >/dev/null \
  && grep -q "recipe: 7 step(s) ran, 1 failed" "$SB/smoke.md" && ! grep -q 'step [0-9]*: `set -euo pipefail' "$SB/smoke.md" \
  && [ "$rc8" -eq 1 ] && grep -qE "::error::consumer-smoke: recipe step 7 failed \(exit [0-9]+\): echo \"seen" <<<"$out" \
  && jq -e '.recipe.failed == 1 and .recipe.steps[-1].result == "failed" and (.recipe.steps[-1].name | startswith("echo \"seen"))' "$SB/smoke.json" >/dev/null \
  && pass "opening line: 'set -euo pipefail' is carried into every step, not run as a step, and a step expanding an unset variable fails" \
  || fail "opening line: 'set -euo pipefail' carried into every step" "rc=$rc8" "$out" "$(grep -E '^- recipe|^  - step' "$SB/smoke.md")"
cp "$SB/README-plain.md" "$SB/root/README.md"

# 9: a published recipe that lost its opening 'set -euo pipefail' fails the run by name (finding F11: the
#    daily test goes red when the flag is lost). The steps still run exactly as published, the smoke test
#    adds no shell option of its own: cosign refuses the SBOM attestation only (STUB_COSIGN_FAIL_TYPE), and
#    in a recipe that sets no pipefail the step 'cosign verify-attestation ... | jq ...' ends on jq's exit 0,
#    so it is reported ok, as a consumer pasting this recipe would see it; the run fails for the missing line.
sed '/^set -euo pipefail$/d' "$SB/README-plain.md" > "$SB/root/README.md"
export STUB_COSIGN_FAIL_TYPE=spdxjson
out=$(run "$REF"); rc=$?
unset STUB_COSIGN_FAIL_TYPE
! grep -q '^set ' "$SB/root/README.md" && grep -q -- "--type spdxjson $REF" "$STUB_ARGV" \
  && [ "$rc" -eq 1 ] && grep -qF '::error::consumer-smoke: the published recipe does not open with set -euo pipefail' <<<"$out" \
  && jq -e '.recipe.ran == 6 and .recipe.failed == 0 and ([.recipe.steps[] | select(.name | contains("--type spdxjson"))] | length == 1 and .[0].result == "ok")' "$SB/smoke.json" >/dev/null \
  && pass "opening line lost: the run fails by name, and the steps ran as published (no pipefail added: the refused SBOM step is ok)" \
  || fail "opening line lost: the run fails by name, the steps run as published" "rc=$rc" "$out" "$(jq -c .recipe "$SB/smoke.json")"
cp "$SB/README-plain.md" "$SB/root/README.md"

# 10: the reports say when the opening line is missing (finding F11: a run that is red for this reason alone
#     must not read 'N step(s) ran, 0 failed' and nothing else). The block carries one line for it, and the
#     JSON a boolean under .recipe; for the published recipe (the fixture carries the line) the boolean is
#     true and the block says nothing: nothing is said when all is well.
sed '/^set -euo pipefail$/d' "$SB/README-plain.md" > "$SB/root/README.md"
out=$(run "$REF"); rc=$?
md_lost=$(cat "$SB/smoke.md"); json_lost=$(jq -c .recipe "$SB/smoke.json")
cp "$SB/README-plain.md" "$SB/root/README.md"
out_pub=$(run "$REF"); rc_pub=$?
md_pub=$(cat "$SB/smoke.md"); json_pub=$(jq -c .recipe "$SB/smoke.json")
[ "$rc" -eq 1 ] && grep -q '^- recipe opening line: missing' <<<"$md_lost" \
  && jq -e '.opens_with_pipefail == false' <<<"$json_lost" >/dev/null \
  && [ "$rc_pub" -eq 0 ] && ! grep -q '^- recipe opening line' <<<"$md_pub" \
  && jq -e '.opens_with_pipefail == true' <<<"$json_pub" >/dev/null \
  && pass "opening line lost: the block says so in one line and the JSON carries .recipe.opens_with_pipefail (false when lost, true and no line when published)" \
  || fail "opening line lost: the block and the JSON say so" "lost: rc=$rc" "$(grep -E '^- recipe' <<<"$md_lost")" "$json_lost" "published: rc=$rc_pub" "$(grep -E '^- recipe' <<<"$md_pub")" "$json_pub"
cp "$SB/README-plain.md" "$SB/root/README.md"

# 11: a published recipe that holds more than one 'set' line fails the run by name (review of the F11 fix:
#     a second 'set' line can undo the opening one and the opening-line check still passes). Two placements,
#     each in an otherwise good recipe that keeps its opening 'set -euo pipefail': 'set +e +o pipefail' after
#     the assignments, which joins what every step's shell starts with; and 'set +e' between two steps, which
#     the smoke test runs as a step of its own, while in a consumer's one shell it reaches every later step.
SET_TWICE='::error::consumer-smoke: the published recipe holds more than one set line'
awk '{print} /^RESCAN=/ {print "set +e +o pipefail"}' "$SB/README-plain.md" > "$SB/root/README.md"
fx_a=$(grep '^set ' "$SB/root/README.md")
out_a=$(run "$REF"); rc_a=$?
awk '{print} /^cosign verify \$ISSUER \$BUILD "\$REF"/ {print "set +e"}' "$SB/README-plain.md" > "$SB/root/README.md"
fx_b=$(grep '^set ' "$SB/root/README.md")
out_b=$(run "$REF"); rc_b=$?
cp "$SB/README-plain.md" "$SB/root/README.md"
[ "$fx_a" = $'set -euo pipefail\nset +e +o pipefail' ] && [ "$fx_b" = $'set -euo pipefail\nset +e' ] \
  && [ "$rc_a" -eq 1 ] && grep -qF "$SET_TWICE" <<<"$out_a" \
  && [ "$rc_b" -eq 1 ] && grep -qF "$SET_TWICE" <<<"$out_b" \
  && pass "second set line: a recipe holding more than one 'set' line fails the run by name (after the assignments, and between two steps)" \
  || fail "second set line: a recipe holding more than one 'set' line fails the run by name" "after the assignments: rc=$rc_a (fixture: $(tr '\n' ';' <<<"$fx_a"))" "$out_a" "between two steps: rc=$rc_b (fixture: $(tr '\n' ';' <<<"$fx_b"))" "$out_b"

# 12: the opening-line check holds exactly 'set -euo pipefail' as the recipe's FIRST line, nothing less
#     (review of the F11 fix, mutation pass: a check that accepts any 'set' line, the line as a prefix, or the
#     line anywhere before the first step passed cases 8 to 11). Three recipes that are refused by name, the
#     JSON saying .recipe.opens_with_pipefail == false: (a) 'set -eu', pipefail dropped, the regression of the
#     finding itself; (b) 'set -euo pipefail -x', the line with something after it; (c) the line after the
#     REF= assignment instead of first. And (d) a single 'set -euo pipefail' that stands after the first step
#     is not carried into the steps' shells: the run fails for the missing opening line, the line is run and
#     listed as a step of its own (one step more than the published recipe), and the later steps run without
#     pipefail (cosign refuses the SBOM attestation only, the step ends on jq's exit 0 and is reported ok).
OPENING='::error::consumer-smoke: the published recipe does not open with set -euo pipefail'
run "$REF" >/dev/null; pub_ran=$(jq '.recipe.ran' "$SB/smoke.json")
opening_refused() { # <label> <the fixture's 'set' and REF= lines, in order, REF= cut to its name>
  fx=$(grep -E '^(set |REF=)' "$SB/root/README.md" | sed 's/^REF=.*/REF=/')
  out=$(run "$REF"); rc=$?
  [ "$fx" = "$2" ] && [ "$rc" -eq 1 ] && grep -qF "$OPENING" <<<"$out" \
    && jq -e '.recipe.opens_with_pipefail == false' "$SB/smoke.json" >/dev/null \
    && pass "opening line exact: $1 is refused by name, .recipe.opens_with_pipefail false" \
    || fail "opening line exact: $1" "rc=$rc (fixture: $(tr '\n' ';' <<<"$fx"))" "$out" "$(jq -c .recipe "$SB/smoke.json")"
}
sed 's/^set -euo pipefail$/set -eu/' "$SB/README-plain.md" > "$SB/root/README.md"
opening_refused "(a) a recipe that opens with 'set -eu' (pipefail dropped)" $'set -eu\nREF='
sed 's/^set -euo pipefail$/set -euo pipefail -x/' "$SB/README-plain.md" > "$SB/root/README.md"
opening_refused "(b) a recipe that opens with 'set -euo pipefail -x' (more on the line)" $'set -euo pipefail -x\nREF='
awk '/^set -euo pipefail$/ {next} {print} /^REF=/ {print "set -euo pipefail"}' "$SB/README-plain.md" > "$SB/root/README.md"
opening_refused "(c) a recipe whose 'set -euo pipefail' stands after the REF= assignment" $'REF=\nset -euo pipefail'
awk '/^set -euo pipefail$/ {next} {print} /^cosign verify \$ISSUER \$BUILD "\$REF"/ {print "set -euo pipefail"}' "$SB/README-plain.md" > "$SB/root/README.md"
fx_d=$(grep -A1 '^cosign verify \$ISSUER \$BUILD "\$REF"' "$SB/root/README.md" | tail -1); fx_d_sets=$(grep -c '^set ' "$SB/root/README.md")
export STUB_COSIGN_FAIL_TYPE=spdxjson
out=$(run "$REF"); rc=$?
unset STUB_COSIGN_FAIL_TYPE
[ "$fx_d" = 'set -euo pipefail' ] && [ "$fx_d_sets" -eq 1 ] && [ "$pub_ran" -gt 0 ] \
  && [ "$rc" -eq 1 ] && grep -qF "$OPENING" <<<"$out" \
  && jq -e --argjson pub "$pub_ran" '.recipe.opens_with_pipefail == false and .recipe.ran == $pub + 1 and (.recipe.steps | length) == $pub + 1 and .recipe.steps[1] == {"result": "ok", "name": "set -euo pipefail"} and ([.recipe.steps[] | select(.name | startswith("set "))] | length) == 1' "$SB/smoke.json" >/dev/null \
  && jq -e '.recipe.failed == 0 and ([.recipe.steps[] | select(.name | contains("--type spdxjson"))] | length == 1 and .[0].result == "ok")' "$SB/smoke.json" >/dev/null \
  && pass "opening line exact: (d) a 'set -euo pipefail' after the first step is not carried into the steps: refused by name, counted and listed as a step of its own, the later steps run without pipefail" \
  || fail "opening line exact: (d) a 'set -euo pipefail' after the first step is a step of its own" "rc=$rc published steps=$pub_ran (fixture: line after the first step '$fx_d', set lines $fx_d_sets)" "$out" "$(jq -c .recipe "$SB/smoke.json")"
cp "$SB/README-plain.md" "$SB/root/README.md"

# 13: the reports say when the recipe holds more than one 'set' line (review of the F11 fix: a run that is
#     red for this reason alone must not read 'N step(s) ran, 0 failed' with every step ok and nothing else).
#     The block carries one line for it, and the JSON the number of 'set' lines counted under .recipe; for
#     the published recipe (the fixture carries exactly one) the number is 1 and the block says nothing.
awk '{print} /^cosign verify \$ISSUER \$BUILD "\$REF"/ {print "set +e"}' "$SB/README-plain.md" > "$SB/root/README.md"
fx=$(grep '^set ' "$SB/root/README.md")
out=$(run "$REF"); rc=$?
md_twice=$(cat "$SB/smoke.md"); json_twice=$(jq -c .recipe "$SB/smoke.json")
cp "$SB/README-plain.md" "$SB/root/README.md"
out_pub=$(run "$REF"); rc_pub=$?
md_pub=$(cat "$SB/smoke.md"); json_pub=$(jq -c .recipe "$SB/smoke.json")
[ "$fx" = $'set -euo pipefail\nset +e' ] && [ "$rc" -eq 1 ] && grep -q '^- recipe set lines: more than one' <<<"$md_twice" \
  && jq -e '.set_lines == 2' <<<"$json_twice" >/dev/null \
  && [ "$rc_pub" -eq 0 ] && ! grep -q '^- recipe set lines' <<<"$md_pub" \
  && jq -e '.set_lines == 1' <<<"$json_pub" >/dev/null \
  && pass "second set line: the block says so in one line and the JSON carries .recipe.set_lines (2 when a second one stands in the recipe, 1 and no line when published)" \
  || fail "second set line: the block and the JSON say so" "twice: rc=$rc (fixture: $(tr '\n' ';' <<<"$fx"))" "$(grep -E '^- recipe' <<<"$md_twice")" "$json_twice" "published: rc=$rc_pub" "$(grep -E '^- recipe' <<<"$md_pub")" "$json_pub"
cp "$SB/README-plain.md" "$SB/root/README.md"

# 14-17: a statement is matched to a finding by OpenVEX's own rule (go-vex v0.2.9 PurlMatches; owner's
#     decision of 2026-12-02, A), not by the key vex-consumer.sh builds for comparing scanners: purl type,
#     namespace and name equal; a version compared only when the statement carries one (then equal, Trivy's
#     leading v on the finding ignored); every qualifier of the statement present and equal on the finding,
#     extra qualifiers on the finding fine. Our statements' subcomponents carry no version (Req 6.19) and
#     Trivy's findings do, so with the exact key 'missing' could never fire. Each case runs its own document
#     and trivy JSON; the error line naming a missing statement is read by its CVE only.
smoke_on() { # <vex document> <trivy JSON>: one run, its output in $out and its exit code in $rc
  export STUB_VEXDOC="$1" STUB_TRIVY_JSON="$2"
  out=$(run "$REF"); rc=$?
  export STUB_VEXDOC="$SB/vexdoc.json" STUB_TRIVY_JSON="$SB/trivy-good.json"
}
missing_named() { grep -oE '::error::consumer-smoke: CVE-[0-9]+-[0-9]+ \(.*\) is still reported by trivy' <<<"$out" | grep -oE 'CVE-[0-9]+-[0-9]+' | sort -u | tr '\n' ' ' | sed 's/ $//'; }
KIN='pkg:golang/github.com/getkin/kin-openapi@v0.133.0'
SSL='pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=3.23.1'

# 14: the real shape, versionless subcomponents. A not_affected statement whose finding trivy still reports
#     is MISSING and fails the run by name (CVE-2026-100349, the owner's example); one whose finding trivy hid
#     is suppressed; one whose finding trivy does not report at all had nothing to suppress.
cat > "$SB/vex-real.json" <<'EOF'
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","statements":[
 {"vulnerability":{"name":"CVE-2026-100349"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-100350"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/grafana/tempo"}]}]},
 {"vulnerability":{"name":"CVE-2026-100351"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/golang.org/x/net"}]}]}]}
EOF
cat > "$SB/trivy-real.json" <<'EOF'
{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-2026-100349","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}}],
 "ExperimentalModifiedFindings":[
  {"Type":"vulnerability","Status":"not_affected","Source":"openvex.json","Finding":{"VulnerabilityID":"CVE-2026-100350","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/grafana/tempo@v1.5.1"}}}]}]}
EOF
smoke_on "$SB/vex-real.json" "$SB/trivy-real.json"
[ "$rc" -eq 1 ] && [ "$(missing_named)" = "CVE-2026-100349" ] \
  && jq -e '.authoritative.suppressing == 3 and .authoritative.suppressed == 1 and .authoritative.unneeded == 1 and .authoritative.missing == 1' "$SB/smoke.json" >/dev/null \
  && grep -q "trivy (authoritative): 3 suppressing statement(s): 1 suppressed a reported finding, 1 had nothing to suppress (finding not reported), 1 missing" "$SB/smoke.md" \
  && pass "versionless subcomponents: a reported finding is missing by name, a hidden one suppressed, an unreported one nothing to suppress" \
  || fail "versionless subcomponents: missing, suppressed and nothing to suppress told apart" "rc=$rc missing named: '$(missing_named)'" "$out" "$(jq -c .authoritative "$SB/smoke.json")"

# 15: the matching rule, one CVE per shape, every finding reported: a statement that matches its finding is
#     missing, one that does not had nothing to suppress.
#     match:    01 versionless, finding at v0.133.0; 02 statement at 0.133.0, finding at v0.133.0 (the v
#               ignored); 03 statement at v0.133.0; 07 statement qualifier arch=x86_64, the finding carries
#               arch and distro (extra qualifiers fine)
#     no match: 04 statement at v0.132.0; 05 another namespace; 06 another name; 08 a statement qualifier
#               (os) the finding lacks; 09 a statement qualifier with another value; 10 another purl type
cat > "$SB/vex-rule.json" <<'EOF'
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","statements":[
 {"vulnerability":{"name":"CVE-2026-110001"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-110002"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi@0.133.0"}]}]},
 {"vulnerability":{"name":"CVE-2026-110003"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}]}]},
 {"vulnerability":{"name":"CVE-2026-110004"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi@v0.132.0"}]}]},
 {"vulnerability":{"name":"CVE-2026-110005"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/other/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-110006"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi3"}]}]},
 {"vulnerability":{"name":"CVE-2026-110007"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:apk/alpine/libssl3?arch=x86_64"}]}]},
 {"vulnerability":{"name":"CVE-2026-110008"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:apk/alpine/libssl3?arch=x86_64&os=linux"}]}]},
 {"vulnerability":{"name":"CVE-2026-110009"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:apk/alpine/libssl3?arch=aarch64"}]}]},
 {"vulnerability":{"name":"CVE-2026-110010"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:generic/github.com/getkin/kin-openapi"}]}]}]}
EOF
python3 - "$SB/trivy-rule.json" "$KIN" "$SSL" <<'PY'
import json, sys
out, kin, ssl = sys.argv[1:4]
pkg = {1: kin, 2: kin, 3: kin, 4: kin, 5: kin, 6: kin, 7: ssl, 8: ssl, 9: ssl, 10: kin}
vulns = [{"VulnerabilityID": f"CVE-2026-1100{n:02d}", "Severity": "HIGH", "PkgIdentifier": {"PURL": p}} for n, p in pkg.items()]
json.dump({"Results": [{"Vulnerabilities": vulns}]}, open(out, "w"))
PY
smoke_on "$SB/vex-rule.json" "$SB/trivy-rule.json"
[ "$rc" -eq 1 ] && [ "$(missing_named)" = "CVE-2026-110001 CVE-2026-110002 CVE-2026-110003 CVE-2026-110007" ] \
  && jq -e '.authoritative.suppressing == 10 and .authoritative.missing == 4 and .authoritative.unneeded == 6 and .authoritative.suppressed == 0' "$SB/smoke.json" >/dev/null \
  && pass "matching rule: versionless matches any version, a version matches only itself (v ignored), namespace, name and type must match, a statement qualifier must be on the finding, extra finding qualifiers are fine" \
  || fail "matching rule (PurlMatches): expected missing 110001 110002 110003 110007, the other six nothing to suppress" "rc=$rc missing named: '$(missing_named)'" "$out" "$(jq -c .authoritative "$SB/smoke.json")"

# 16: a statement with no subcomponent matches every package of its CVE: CVE-2026-120001 is reported on
#     two packages and is missing by name; CVE-2026-120002, hidden by trivy, is suppressed.
cat > "$SB/vex-nosub.json" <<'EOF'
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","statements":[
 {"vulnerability":{"name":"CVE-2026-120001"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","products":[{"@id":"pkg:oci/grafana@sha256:aaaa"}]},
 {"vulnerability":{"name":"CVE-2026-120002"},"timestamp":"2026-10-21T00:00:00Z","status":"fixed","products":[{"@id":"pkg:oci/grafana@sha256:aaaa"}]}]}
EOF
cat > "$SB/trivy-nosub.json" <<'EOF'
{"Results":[{"Vulnerabilities":[
  {"VulnerabilityID":"CVE-2026-120001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}},
  {"VulnerabilityID":"CVE-2026-120001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=3.23.1"}}],
 "ExperimentalModifiedFindings":[
  {"Type":"vulnerability","Status":"fixed","Source":"openvex.json","Finding":{"VulnerabilityID":"CVE-2026-120002","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=3.23.1"}}}]}]}
EOF
smoke_on "$SB/vex-nosub.json" "$SB/trivy-nosub.json"
[ "$rc" -eq 1 ] && [ "$(missing_named)" = "CVE-2026-120001" ] \
  && jq -e '.authoritative.suppressing == 2 and .authoritative.missing == 1 and .authoritative.suppressed == 1 and .authoritative.unneeded == 0' "$SB/smoke.json" >/dev/null \
  && pass "no subcomponent: the statement matches every package of its CVE (reported: missing by name; hidden: suppressed)" \
  || fail "no subcomponent: the statement matches every package of its CVE" "rc=$rc missing named: '$(missing_named)'" "$out" "$(jq -c .authoritative "$SB/smoke.json")"

# 17: a CORRECTED claim is not expected to suppress (owner's decisions of 2026-12-01: a wrong claim is
#     corrected by a later statement, never removed). Of the statements on one CVE and package the newest by
#     its own timestamp decides, as Trivy reads it; at one and the same instant the one earlier in the list.
#     (a) corrected, both findings reported, the run passes: CVE-2026-100349 versionless (the real shape),
#         CVE-2026-130002 versioned at v0.133.0; each a not_affected claim, then a later under_investigation.
#     (b) the same instant: CVE-2026-130001, the claim listed first, decides and is missing by name;
#         CVE-2026-130003, the under_investigation listed first, decides and is not missing.
cat > "$SB/vex-corrected.json" <<'EOF'
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","statements":[
 {"vulnerability":{"name":"CVE-2026-100349"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-130002"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}]}]},
 {"vulnerability":{"name":"CVE-2026-100349"},"timestamp":"2026-12-01T00:00:00Z","status":"under_investigation","status_notes":"the claim no longer holds","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-130002"},"timestamp":"2026-12-01T00:00:00Z","status":"under_investigation","status_notes":"the claim no longer holds","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}]}]}]}
EOF
cat > "$SB/vex-tie.json" <<'EOF'
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","statements":[
 {"vulnerability":{"name":"CVE-2026-130001"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-130001"},"timestamp":"2026-10-21T00:00:00Z","status":"under_investigation","status_notes":"the claim no longer holds","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-130003"},"timestamp":"2026-10-21T00:00:00Z","status":"under_investigation","status_notes":"the claim no longer holds","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]},
 {"vulnerability":{"name":"CVE-2026-130003"},"timestamp":"2026-10-21T00:00:00Z","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@sha256:aaaa","subcomponents":[{"@id":"pkg:golang/github.com/getkin/kin-openapi"}]}]}]}
EOF
python3 - "$SB/trivy-corrected.json" "$KIN" CVE-2026-100349 CVE-2026-130002 CVE-2026-130001 CVE-2026-130003 <<'PY'
import json, sys
out, kin, *cves = sys.argv[1:]
json.dump({"Results": [{"Vulnerabilities": [{"VulnerabilityID": c, "Severity": "HIGH", "PkgIdentifier": {"PURL": kin}} for c in cves]}]}, open(out, "w"))
PY
smoke_on "$SB/vex-corrected.json" "$SB/trivy-corrected.json"
rc_c=$rc out_c=$out; named_c=$(missing_named); auth_c=$(jq -c .authoritative "$SB/smoke.json")
smoke_on "$SB/vex-tie.json" "$SB/trivy-corrected.json"
[ "$rc_c" -eq 0 ] && [ -z "$named_c" ] && jq -e '.missing == 0' <<<"$auth_c" >/dev/null \
  && pass "corrected claim: a later under_investigation decides, its reported finding is not missing (versionless and versioned)" \
  || fail "corrected claim: a later under_investigation decides, its reported finding is not missing" "rc=$rc_c missing named: '$named_c'" "$out_c" "$auth_c"
[ "$rc" -eq 1 ] && [ "$(missing_named)" = "CVE-2026-130001" ] && jq -e '.authoritative.missing == 1' "$SB/smoke.json" >/dev/null \
  && pass "corrected claim at the same instant: the statement earlier in the list decides (claim first: missing by name; correction first: not missing)" \
  || fail "corrected claim at the same instant: the statement earlier in the list decides" "rc=$rc missing named: '$(missing_named)'" "$out" "$(jq -c .authoritative "$SB/smoke.json")"

# 18-21: the shape compile-vex.sh publishes, and how trivy's rows are read (owner's decision of 2026-12-02, A).
#     Every statement names one product per digest (the index and each platform manifest, here three:
#     pkg:oci/grafana@sha256:aaaa, @sha256:bbbb, @sha256:cccc), each with the same subcomponents. vex3 writes
#     such a document from "CVE status subcomponent" lines, all at one timestamp.
vex3() { # <out> <"CVE status subcomponent">...: a document whose statements each carry the three products
  local out="$1"; shift
  python3 - "$out" "$@" <<'PY'
import json, sys
out, *lines = sys.argv[1:]
products = lambda sub: [{"@id": f"pkg:oci/grafana@sha256:{d}", "subcomponents": [{"@id": sub}]} for d in ("aaaa", "bbbb", "cccc")]
st = []
for l in lines:
    cve, status, sub = l.split()
    s = {"vulnerability": {"name": cve}, "timestamp": "2026-10-21T00:00:00Z", "status": status, "products": products(sub)}
    if status == "not_affected": s["justification"] = "vulnerable_code_not_in_execute_path"
    st.append(s)
json.dump({"@context": "https://openvex.dev/ns/v0.2.0", "@id": "x", "statements": st}, open(out, "w"))
PY
}

# 18: each statement is counted ONCE, however many products it names: two statements, kin-openapi hidden by
#     trivy and x/net not reported, are 2 suppressing statements, 1 suppressed, 1 nothing to suppress (not 6).
vex3 "$SB/vex-3p.json" "CVE-2026-140001 not_affected pkg:golang/github.com/getkin/kin-openapi" "CVE-2026-140002 not_affected pkg:golang/golang.org/x/net"
cat > "$SB/trivy-3p.json" <<'EOF'
{"Results":[{"Vulnerabilities":[],
 "ExperimentalModifiedFindings":[
  {"Type":"vulnerability","Status":"not_affected","Source":"openvex.json","Finding":{"VulnerabilityID":"CVE-2026-140001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}}}]}]}
EOF
smoke_on "$SB/vex-3p.json" "$SB/trivy-3p.json"
[ "$rc" -eq 0 ] && [ -z "$(missing_named)" ] \
  && grep -qF "2 suppressing statement(s), 1 suppressed, 1 nothing to suppress, 0 missing" <<<"$out" \
  && grep -q "statements in the attested document: 2 suppressing (not_affected or fixed), 0 affected" "$SB/smoke.md" \
  && grep -q "trivy (authoritative): 2 suppressing statement(s): 1 suppressed a reported finding, 1 had nothing to suppress (finding not reported), 0 missing" "$SB/smoke.md" \
  && jq -e '.authoritative.suppressing == 2 and .authoritative.suppressed == 1 and .authoritative.unneeded == 1 and .authoritative.missing == 0' "$SB/smoke.json" >/dev/null \
  && pass "one product per digest: each statement counted once (2 suppressing, 1 suppressed, 1 nothing to suppress), not once per product" \
  || fail "one product per digest: each statement counted once, expected 2 suppressing, 1 suppressed, 1 nothing to suppress" "rc=$rc missing named: '$(missing_named)'" "$out" "$(jq -c .authoritative "$SB/smoke.json")"

# 19: a finding reported in one binary and hidden in another (two rows, one CVE and package, one suppressed by
#     vex, one not) is MISSING: the statement did not land where the finding is reported. Both row orders.
vex3 "$SB/vex-2bin.json" "CVE-2026-150001 not_affected pkg:golang/github.com/getkin/kin-openapi"
two_bin() { # <out> <first: reported|hidden>: the two rows, each in a Result of its own, in the order given
  python3 - "$@" <<'PY'
import json, sys
out, first = sys.argv[1:3]
f = {"VulnerabilityID": "CVE-2026-150001", "Severity": "HIGH", "PkgIdentifier": {"PURL": "pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}}
reported = {"Target": "usr/bin/a", "Vulnerabilities": [f]}
hidden = {"Target": "usr/bin/b", "ExperimentalModifiedFindings": [{"Type": "vulnerability", "Status": "not_affected", "Source": "openvex.json", "Finding": f}]}
json.dump({"Results": [reported, hidden] if first == "reported" else [hidden, reported]}, open(out, "w"))
PY
}
for first in reported hidden; do
  two_bin "$SB/trivy-2bin-$first.json" "$first"
  smoke_on "$SB/vex-2bin.json" "$SB/trivy-2bin-$first.json"
  [ "$rc" -eq 1 ] && [ "$(missing_named)" = "CVE-2026-150001" ] \
    && jq -e '.authoritative.suppressing == 1 and .authoritative.missing == 1 and .authoritative.suppressed == 0 and .authoritative.unneeded == 0' "$SB/smoke.json" >/dev/null \
    && pass "reported in one binary, hidden in another ($first row first): missing by name" \
    || fail "reported in one binary, hidden in another ($first row first): expected missing by name" "rc=$rc missing named: '$(missing_named)'" "$out" "$(jq -c .authoritative "$SB/smoke.json")"
done

# 20: a row hidden by an accepted-risk exception (by: exception) gives our statement no credit: with only
#     that row the statement is not suppressed (and not missing: nothing is reported).
vex3 "$SB/vex-exc.json" "CVE-2026-160001 not_affected pkg:golang/github.com/getkin/kin-openapi"
cat > "$SB/trivy-exc.json" <<'EOF'
{"Results":[{"Vulnerabilities":[],
 "ExperimentalModifiedFindings":[
  {"Type":"vulnerability","Status":"ignored","Source":"accepted-risk.trivyignore.yaml","Finding":{"VulnerabilityID":"CVE-2026-160001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}}}]}]}
EOF
smoke_on "$SB/vex-exc.json" "$SB/trivy-exc.json"
jq -e '.authoritative.suppressing == 1 and .authoritative.suppressed == 0 and .authoritative.missing == 0 and .authoritative.unneeded == 1' "$SB/smoke.json" >/dev/null \
  && pass "a row hidden by an accepted-risk exception gives the statement no credit (not suppressed)" \
  || fail "a row hidden by an accepted-risk exception gives the statement no credit" "rc=$rc" "$out" "$(jq -c .authoritative "$SB/smoke.json")"

# 21: as go-vex does for golang and apk purls, namespace and name compare without case: the statement on
#     pkg:golang/github.com/BurntSushi/toml matches the reported finding pkg:golang/github.com/burntsushi/toml@v1.4.0
#     and is missing by name.
vex3 "$SB/vex-case.json" "CVE-2026-170001 not_affected pkg:golang/github.com/BurntSushi/toml"
cat > "$SB/trivy-case.json" <<'EOF'
{"Results":[{"Vulnerabilities":[{"VulnerabilityID":"CVE-2026-170001","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/burntsushi/toml@v1.4.0"}}]}]}
EOF
smoke_on "$SB/vex-case.json" "$SB/trivy-case.json"
[ "$rc" -eq 1 ] && [ "$(missing_named)" = "CVE-2026-170001" ] \
  && jq -e '.authoritative.suppressing == 1 and .authoritative.missing == 1 and .authoritative.unneeded == 0' "$SB/smoke.json" >/dev/null \
  && pass "namespace and name compare without case (BurntSushi/toml matches burntsushi/toml@v1.4.0): missing by name" \
  || fail "namespace and name compare without case: expected CVE-2026-170001 missing by name" "rc=$rc missing named: '$(missing_named)'" "$out" "$(jq -c .authoritative "$SB/smoke.json")"

# 22-24: consumer-smoke tells vex-portability.sh's exits apart (finding F34 of the requirements check; owner's
#     disposition of 2026-11-28, option 1): 0 clean; 1 a divergence under consumers.gating, the smoke run fails
#     naming it; 2 no portability block written, the smoke run fails naming that. With consumers.gating off a
#     divergence (vex-portability exits 0) changes nothing. One fixture for all three: trivy (authoritative)
#     suppresses CVE-2026-100349 on kin-openapi, grype reports it (the owner's example).
vex3 "$SB/vex-gate.json" "CVE-2026-100349 not_affected pkg:golang/github.com/getkin/kin-openapi"
cat > "$SB/trivy-gate.json" <<'EOF'
{"Results":[{"Vulnerabilities":[],
 "ExperimentalModifiedFindings":[
  {"Type":"vulnerability","Status":"not_affected","Source":"openvex.json","Finding":{"VulnerabilityID":"CVE-2026-100349","Severity":"HIGH","PkgIdentifier":{"PURL":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}}}]}]}
EOF
cat > "$SB/grype-gate.json" <<'EOF'
{"matches":[{"vulnerability":{"id":"CVE-2026-100349","severity":"High"},"artifact":{"purl":"pkg:golang/github.com/getkin/kin-openapi@v0.133.0"}}],"ignoredMatches":[]}
EOF
cp "$SB/root/catalogue-policy.yaml" "$SB/policy-plain.yaml"
with_gating() { sed "s/^  gating: false$/  gating: $1/" "$SB/policy-plain.yaml" > "$SB/root/catalogue-policy.yaml"; }
gate_errors() { grep '::error::' <<<"$out" | grep 'CVE-2026-100349' | grep 'grype'; }
export STUB_GRYPE_JSON="$SB/grype-gate.json"

# 22: consumers.gating false (as published): the divergence is in the block, the run passes, no error names it
with_gating false
smoke_on "$SB/vex-gate.json" "$SB/trivy-gate.json"
[ "$(grep -c '^  gating: false$' "$SB/root/catalogue-policy.yaml")" -eq 1 ] && [ "$rc" -eq 0 ] && [ -z "$(gate_errors)" ] \
  && grep -q 'grype: 0 agree, 1 DIVERGENCE, 0 absent' "$SB/smoke.md" \
  && jq -e '.portability.consumers.grype.divergence == 1' "$SB/smoke.json" >/dev/null \
  && pass "consumers.gating false: a grype divergence on CVE-2026-100349 is in the block and changes nothing (exit 0, no error)" \
  || fail "consumers.gating false: a divergence changes nothing" "rc=$rc errors: '$(gate_errors)'" "$out" "$(grep -A3 '^- smoke' "$SB/smoke.md")"

# 23: consumers.gating true: the same divergence fails the smoke run (exit 1) naming it; the block is still written
with_gating true
smoke_on "$SB/vex-gate.json" "$SB/trivy-gate.json"
[ "$(grep -c '^  gating: true$' "$SB/root/catalogue-policy.yaml")" -eq 1 ] && [ "$rc" -eq 1 ] && [ -n "$(gate_errors)" ] \
  && grep -q 'grype: 0 agree, 1 DIVERGENCE, 0 absent' "$SB/smoke.md" \
  && jq -e '.portability.consumers.grype.divergence == 1 and .authoritative.missing == 0' "$SB/smoke.json" >/dev/null \
  && pass "consumers.gating true: a grype divergence on CVE-2026-100349 fails the smoke run by name (exit 1)" \
  || fail "consumers.gating true: a divergence fails the smoke run by name, expected exit 1 and an ::error:: line naming CVE-2026-100349 and grype" "rc=$rc errors: '$(gate_errors)'" "$out"

# 24: vex-portability exits 2 and writes no block (here: consumers.gating holds no boolean, so it refuses
#     before writing): the smoke run fails naming that no portability block exists
with_gating maybe
smoke_on "$SB/vex-gate.json" "$SB/trivy-gate.json"
[ "$(grep -c '^  gating: maybe$' "$SB/root/catalogue-policy.yaml")" -eq 1 ] && [ "$rc" -eq 1 ] \
  && ! grep -q '#### VEX portability' "$SB/smoke.md" \
  && grep '::error::consumer-smoke:' <<<"$out" | grep -qi 'portability block' \
  && pass "no portability block (vex-portability exit 2): the smoke run fails naming it" \
  || fail "no portability block (vex-portability exit 2): expected exit 1 and an ::error::consumer-smoke: line naming the missing portability block" "rc=$rc" "$out"

# 25: consumers.gating true: the divergence lines vex-portability printed reach the smoke run's stdout (finding
#     F34 of the requirements check), not only the ::error:: lines re-emitted on stderr: read with stderr
#     discarded, CVE-2026-100349 is there
with_gating true
export STUB_VEXDOC="$SB/vex-gate.json" STUB_TRIVY_JSON="$SB/trivy-gate.json"
stdout_only=$(cd "$SB/root" && PATH="$SB/bin:$PATH" "$SMOKE" --root . --readme README.md --ref "$REF" --out "$SB/smoke.md" --json "$SB/smoke.json" 2>/dev/null); rc=$?
export STUB_VEXDOC="$SB/vexdoc.json" STUB_TRIVY_JSON="$SB/trivy-good.json"
[ "$rc" -eq 1 ] && grep -q 'CVE-2026-100349' <<<"$stdout_only" \
  && pass "consumers.gating true: the divergence on CVE-2026-100349 is printed on stdout" \
  || fail "consumers.gating true: the divergence lines are printed on stdout, expected exit 1 and CVE-2026-100349 on stdout" "rc=$rc" "stdout: $stdout_only"

# 26: vex-portability crashes (exit 1, a Python traceback, no ::error:: line; findings F33, F34): exit 1 alone
#     is not read as "a divergence under gating". The smoke run fails (exit 1) with an ::error::consumer-smoke:
#     line saying vex-portability exited 1 without naming a divergence. consumer-smoke runs from a copy beside
#     a vex-portability.sh that crashes; consumers.gating as published (false).
cp "$SB/policy-plain.yaml" "$SB/root/catalogue-policy.yaml"
cp "$HERE/consumer-smoke.sh" "$SB/root/scripts/"
cat > "$SB/root/scripts/vex-portability.sh" <<'STUB'
#!/usr/bin/env bash
printf 'Traceback (most recent call last):\n  File "<stdin>", line 64, in <module>\nKeyError: %s\n' "'key'" >&2
exit 1
STUB
chmod +x "$SB/root/scripts/vex-portability.sh"
SMOKE_REAL="$SMOKE"; SMOKE="$SB/root/scripts/consumer-smoke.sh"
smoke_on "$SB/vex-gate.json" "$SB/trivy-gate.json"
SMOKE="$SMOKE_REAL"
cp "$HERE/vex-portability.sh" "$SB/root/scripts/"; rm -f "$SB/root/scripts/consumer-smoke.sh"
crash_line=$(grep '^::error::consumer-smoke:' <<<"$out" | grep 'vex-portability' | grep 'exited 1' | grep 'without naming a divergence')
[ "$rc" -eq 1 ] && [ -n "$crash_line" ] \
  && pass "vex-portability crashing (exit 1, no ::error:: line) fails the smoke run by name" \
  || fail "vex-portability crashing: expected exit 1 and an ::error::consumer-smoke: line saying vex-portability exited 1 without naming a divergence" "rc=$rc" "$out"

cp "$SB/policy-plain.yaml" "$SB/root/catalogue-policy.yaml"
export STUB_GRYPE_JSON="$SB/grype.json"

# 27: a Trivy setting in the step's environment stops the smoke before the
#     first published recipe step (Req 6.70; the owner's answer of 2026-12-16).
#     The recipe runs in an empty folder, so no file of the repository reaches
#     it, but the environment does: on Trivy 0.77.0 TRIVY_SKIP_DIRS took a
#     report from 22 findings to 0, and the recipe's trivy step would run with
#     it and be reported ok. The published commands stay as they are.
out=$(TRIVY_SKIP_DIRS=usr/share/grafana run "$REF"); rc=$?
[ "$rc" -ne 0 ] && pass "TRIVY_SKIP_DIRS set: the smoke fails" || fail "TRIVY_SKIP_DIRS set: the smoke fails" "rc=$rc" "$out"
grep '^::error::consumer-smoke: ' <<<"$out" | grep -F "TRIVY_SKIP_DIRS" | grep -qF "Req 6.70" \
  && pass "its own error line names TRIVY_SKIP_DIRS and Req 6.70" || fail "its own error line names TRIVY_SKIP_DIRS and Req 6.70" "$out"
[ ! -s "$STUB_ARGV" ] && pass "and no recipe command ran (no cosign, trivy, grype or docker call)" || fail "and no recipe command ran (no cosign, trivy, grype or docker call)" "$(cat "$STUB_ARGV")"

# 28: the declared database address passes: the rescan step carries the
#     top-level TRIVY_DB_REPOSITORY every day, set from the policy's
#     feeds.trivy-db (Req 6.70, 7.10, 7.13), so a check that refused it would
#     make the smoke red every day. The recipe runs as before.
rm -f "$SB/smoke.md"   # so the report read below is this run's
out=$(TRIVY_DB_REPOSITORY=ghcr.io/aquasecurity/trivy-db:2 run "$REF"); rc=$?
[ "$rc" -eq 0 ] && pass "the declared TRIVY_DB_REPOSITORY set: the smoke exits 0" || fail "the declared TRIVY_DB_REPOSITORY set: the smoke exits 0" "rc=$rc" "$out"
grep -q "trivy image --vex openvex.json --show-suppressed --severity CRITICAL,HIGH $REF" "$STUB_ARGV" && grep -q "recipe: 6 step(s) ran, 0 failed" "$SB/smoke.md" \
  && pass "and the recipe ran, its trivy step among its six" || fail "and the recipe ran, its trivy step among its six" "$(cat "$STUB_ARGV")" "$(cat "$SB/smoke.md" 2>/dev/null)"

# 29: any other TRIVY_ name is refused too, not only the one case 27 sets:
#     TRIVY_VEX would hand the recipe's trivy step a VEX document of its own.
out=$(TRIVY_VEX=/tmp/elsewhere.openvex.json run "$REF"); rc=$?
[ "$rc" -ne 0 ] && pass "TRIVY_VEX set: the smoke fails" || fail "TRIVY_VEX set: the smoke fails" "rc=$rc" "$out"
grep '^::error::consumer-smoke: ' <<<"$out" | grep -qF "TRIVY_VEX" && pass "its own error line names TRIVY_VEX" || fail "its own error line names TRIVY_VEX" "$out"
[ ! -s "$STUB_ARGV" ] && pass "and no recipe command ran" || fail "and no recipe command ran" "$(cat "$STUB_ARGV")"

# 30: when the check cannot read the declared address (its exit 2), the smoke
#     exits 2 and runs no recipe step (Req 7.13: no address of its own). For
#     this case only, the policy loses its feeds section (read and written back
#     with its aliases resolved, so the rest stays as the real file has it),
#     and is put back after.
python3 -c 'import sys, yaml; p = sys.argv[1]; d = yaml.safe_load(open(p)); d.pop("feeds"); yaml.safe_dump(d, open(p, "w"))' "$SB/root/catalogue-policy.yaml"
out=$(TRIVY_DB_REPOSITORY=ghcr.io/aquasecurity/trivy-db:2 run "$REF"); rc=$?
cp "$SB/policy-plain.yaml" "$SB/root/catalogue-policy.yaml"
[ "$rc" -eq 2 ] && pass "no feeds.trivy-db with the address set: the smoke exits 2" || fail "no feeds.trivy-db with the address set: the smoke exits 2" "rc=$rc" "$out"
[ ! -s "$STUB_ARGV" ] && pass "and no recipe command ran" || fail "and no recipe command ran" "$(cat "$STUB_ARGV")"

# 31: a smoke that refuses to run the recipe still writes both reports, saying
#     it was not run and why (Req 6.70, 9.13). With no smoke.json the rescan's
#     summary reads "0 failed step(s)" and zeros, which looks like a clean run;
#     the rescan's own rule R10 says a check not made is named, never counted
#     as 0 (review of #545, finding 4). Both files are removed first, so what
#     is read below is this run's.
rm -f "$SB/smoke.md" "$SB/smoke.json"
out=$(TRIVY_SKIP_DIRS=usr/share/grafana run "$REF"); rc=$?
[ "$rc" -ne 0 ] && pass "TRIVY_SKIP_DIRS set: the smoke still fails" || fail "TRIVY_SKIP_DIRS set: the smoke still fails" "rc=$rc" "$out"
jq -e '.ran == false and (.reason | type == "string" and contains("TRIVY_SKIP_DIRS"))' "$SB/smoke.json" >/dev/null 2>&1 \
  && pass "its JSON report says ran: false, with a reason naming TRIVY_SKIP_DIRS" || fail "its JSON report says ran: false, with a reason naming TRIVY_SKIP_DIRS" "$(cat "$SB/smoke.json" 2>/dev/null || echo '<no smoke.json>')"
grep -i "not run" "$SB/smoke.md" 2>/dev/null | grep -qF "TRIVY_SKIP_DIRS" \
  && pass "its markdown report holds a line saying the recipe was not run and why" || fail "its markdown report holds a line saying the recipe was not run and why" "$(cat "$SB/smoke.md" 2>/dev/null || echo '<no smoke.md>')"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all consumer-smoke tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
