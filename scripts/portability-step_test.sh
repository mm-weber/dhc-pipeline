#!/usr/bin/env bash
# Tests for scripts/portability-step.sh: the rescan's VEX portability step
# (task 13.4, Req 9.12; review F33, F34). For every authoritative report in
# <out-dir>/trivy the step normalises it (vex-consumer.sh --report), scans
# the same manifest with each other declared consumer, and appends one
# section to <out-dir>/portability/block.md through vex-portability.sh; the
# counts go GITHUB_OUTPUT-style to <outputs-file>. What these tests hold
# (F33 and F34, the owner's option 1 of 2026-11-28):
#   - a report whose authoritative normalisation fails is a failure by name,
#     not "unmeasured";
#   - vex-portability.sh's exit is read directly: 0 a block, 1 a divergence
#     under consumers.gating (the step fails naming the digest), 2 no block
#     (a failure by name);
#   - a block is counted only when its section exists in block.md, so the
#     summary's count is the blocks that exist;
#   - gating off, a divergence changes nothing.
# Seam: the step's siblings. The suite copies portability-step.sh into a
# sandbox root's scripts/ beside the real triage-policy.sh and stubbed
# vex-consumer.sh and vex-portability.sh, and runs it from that root, so a
# sibling reached through the script's own directory or through ./scripts
# is the stub either way.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

SB=$(mktemp -d); trap 'rm -rf "$SB"' EXIT
mkdir -p "$SB/root/scripts"
cp "$ROOT/catalogue-policy.yaml" "$SB/root/"
cp "$HERE/portability-step.sh" "$HERE/triage-policy.sh" "$SB/root/scripts/"
# vex-consumer.sh: writes a one-line record and exits 0; with --report (the
# authoritative normalisation) it exits 1 for a report whose path holds
# STUB_NORM_FAIL, as the real adapter does on an unreadable report
cat > "$SB/root/scripts/vex-consumer.sh" <<'STUB'
#!/usr/bin/env bash
printf 'vex-consumer %s\n' "$*" >> "${STUB_ARGV}"
consumer="$1"; out="$2"; shift 2; report=""
while [ $# -gt 0 ]; do case "$1" in --report) report="$2"; shift 2 ;; *) shift ;; esac; done
if [ -n "$report" ] && [ -n "${STUB_NORM_FAIL:-}" ] && [[ "$report" == *"${STUB_NORM_FAIL}"* ]]; then
  echo "::error::vex-consumer: stub: ${report} could not be normalised" >&2; exit 1
fi
printf '{"consumer":"%s","vulnerability":"CVE-2026-2002","purl":"pkg:apk/alpine/libssl3@3.5.7-r1","key":"pkg:apk/alpine/libssl3@3.5.7-r1","suppressed":true,"by":"vex","status":"fixed"}\n' "$consumer" > "$out"
exit 0
STUB
# vex-portability.sh: what it does per label is STUB_VP_MODES, a list of
# <name>:<mode> (default ok):
#   ok       appends the label's section, exit 0
#   div      appends the section, prints a divergence, exit 0 (gating off)
#   gating   appends the section, a divergence as ::error::, exit 1 (gating on)
#   refuse   writes nothing, exit 2 (the real script's "no block")
#   silent   writes nothing, exit 0 (a crash that left no section)
cat > "$SB/root/scripts/vex-portability.sh" <<'STUB'
#!/usr/bin/env bash
printf 'vex-portability %s\n' "$*" >> "${STUB_ARGV}"
label="" out="" json=""
while [ $# -gt 0 ]; do case "$1" in --label) label="$2"; shift 2 ;; --out) out="$2"; shift 2 ;; --json) json="$2"; shift 2 ;; --root) shift 2 ;; *) shift ;; esac; done
mode=ok
for pair in ${STUB_VP_MODES:-}; do [[ "$label" == "${pair%%:*}@"* ]] && mode="${pair#*:}"; done
section() {
  grep -q '^#### VEX portability (Req 9.12)' "$out" 2>/dev/null || printf '#### VEX portability (Req 9.12)\n\n' >> "$out"
  printf -- '- %s: 1 statement(s) trivy suppressed; grype: %s\n\n' "$label" "$1" >> "$out"
  echo '{}' > "$json"
}
case "$mode" in
  ok) section "1 agree, 0 DIVERGENCE, 0 absent"; echo "vex-portability: ${label}: 1 statement(s), 0 divergence(s)"; exit 0 ;;
  div) section "0 agree, 1 DIVERGENCE, 0 absent"
       echo "vex-portability: ${label}: CVE-2026-2002 (pkg:apk/alpine/libssl3@3.5.7-r1) suppressed by trivy is reported by grype"
       echo "vex-portability: ${label}: 1 statement(s), 1 divergence(s)"; exit 0 ;;
  gating) section "0 agree, 1 DIVERGENCE, 0 absent"
       echo "::error::vex-portability: ${label}: CVE-2026-2002 (pkg:apk/alpine/libssl3@3.5.7-r1) suppressed by trivy is reported by grype (consumers.gating is true)"
       echo "vex-portability: ${label}: 1 statement(s), 1 divergence(s)"; exit 1 ;;
  refuse) echo "::error::vex-portability: no authoritative record" >&2; exit 2 ;;
  silent) exit 0 ;;
esac
STUB
chmod +x "$SB/root/scripts/"*.sh
export STUB_ARGV="$SB/argv"

GRAFANA=sha256:aaaa000000000000000000000000000000000000000000000000000000000001
VALKEY=sha256:bbbb000000000000000000000000000000000000000000000000000000000002
# a fresh out dir with the two authoritative reports the scan step wrote,
# named <name>__<d12>__<platform>.json, each naming its manifest
fresh() {
  rm -rf "$SB/out"; mkdir -p "$SB/out/trivy" "$SB/out/vex"
  printf '{"ArtifactName":"ghcr.io/acme/dhc/grafana@%s","Results":[]}\n' "$GRAFANA" > "$SB/out/trivy/grafana__aaaa00000000__linux-amd64.json"
  printf '{"ArtifactName":"ghcr.io/acme/dhc/valkey@%s","Results":[]}\n' "$VALKEY" > "$SB/out/trivy/valkey__bbbb00000000__linux-amd64.json"
  : > "$SB/outputs"; : > "$STUB_ARGV"
}
run() { (cd "$SB/root" && scripts/portability-step.sh "$SB/out" "$SB/outputs" 2>&1); }
outv() { sed -n "s/^$1=//p" "$SB/outputs" | tail -1; }
sections() { grep -c '^- ' "$SB/out/portability/block.md" 2>/dev/null || echo 0; }

# 1: a good day: two blocks, each in block.md, counted, exit 0
fresh; unset STUB_VP_MODES STUB_NORM_FAIL
out=$(run); rc=$?
[ "$rc" -eq 0 ] && pass "good day: exit 0" || fail "good day: exit 0" "rc=$rc" "$out"
grep -q "^- grafana@${GRAFANA:0:19} (linux/amd64): " "$SB/out/portability/block.md" 2>/dev/null && grep -q "^- valkey@${VALKEY:0:19} (linux/amd64): " "$SB/out/portability/block.md" && pass "good day: each manifest's section is in <out-dir>/portability/block.md under its label" || fail "good day: sections" "$(cat "$SB/out/portability/block.md" 2>/dev/null)" "$out"
[ "$(outv blocks)" = 2 ] && [ "$(outv divergences)" = 0 ] && [ "$(outv unmeasured)" = 0 ] && pass "good day: blocks=2 divergences=0 unmeasured=0 in the outputs file" || fail "good day: outputs" "$(cat "$SB/outputs")"
grep -q "vex-consumer grype .* --scan ghcr.io/acme/dhc/grafana@${GRAFANA} --vex-dir $SB/out/vex/grafana__aaaa00000000 --remote" "$STUB_ARGV" && pass "good day: the other consumer scans the manifest with the digest's compiled documents" || fail "good day: other consumer's scan" "$(cat "$STUB_ARGV")"

# 2 (F33): the authoritative normalisation fails: a failure naming the digest, not "unmeasured";
#    the other manifest's block still made and counted
fresh; export STUB_NORM_FAIL=grafana__
out=$(run); rc=$?
unset STUB_NORM_FAIL
[ "$rc" -eq 1 ] && pass "normalisation failed: the step fails" || fail "normalisation failed: the step fails" "rc=$rc" "$out"
grep -E '^::error::portability: ' <<<"$out" | grep -qF "$GRAFANA" && pass "normalisation failed: an ::error:: names the digest" || fail "normalisation failed: named" "$out"
[ "$(outv unmeasured)" = 0 ] && pass "normalisation failed: not counted as an unmeasured consumer scan" || fail "normalisation failed: not unmeasured" "$(cat "$SB/outputs")"
[ "$(outv blocks)" = 1 ] && [ "$(sections)" = 1 ] && pass "normalisation failed: the other manifest's block is made and counted (blocks=1)" || fail "normalisation failed: other block" "$(cat "$SB/outputs")" "$out"

# 3 (F33): vex-portability exits 2, no block: a failure naming the digest, not counted
fresh; export STUB_VP_MODES="grafana:refuse"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -E '^::error::portability: ' <<<"$out" | grep -qF "$GRAFANA" && pass "exit 2: the step fails, an ::error:: names the digest" || fail "exit 2: fails by name" "rc=$rc" "$out"
[ "$(outv blocks)" = 1 ] && [ "$(sections)" = 1 ] && pass "exit 2: only the block that exists is counted (blocks=1)" || fail "exit 2: count" "$(cat "$SB/outputs")"

# 4 (F33, the review's probe): exit 0 but no section written: no block, a failure by name, not counted
fresh; export STUB_VP_MODES="grafana:silent"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -E '^::error::portability: ' <<<"$out" | grep -qF "$GRAFANA" && pass "no section written: the step fails, an ::error:: names the digest" || fail "no section: fails by name" "rc=$rc" "$out"
[ "$(outv blocks)" = 1 ] && [ "$(sections)" = 1 ] && pass "no section written: blocks equals the sections that exist (1, not 2)" || fail "no section: count" "$(cat "$SB/outputs")" "$(cat "$SB/out/portability/block.md" 2>/dev/null)"

# 5 (F34): consumers.gating on, a divergence (exit 1): the step fails naming the digest; the block exists and counts
fresh; export STUB_VP_MODES="grafana:gating"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -E '^::error::portability: ' <<<"$out" | grep -qF "$GRAFANA" && pass "gating divergence: the step fails, an ::error:: of the step names the digest" || fail "gating divergence: fails by name" "rc=$rc" "$out"
[ "$(outv blocks)" = 2 ] && [ "$(outv divergences)" = 1 ] && pass "gating divergence: the block exists and is counted (blocks=2, divergences=1)" || fail "gating divergence: counts" "$(cat "$SB/outputs")"

# 6 (F34): gating off, a divergence (exit 0): nothing changes, exit 0, counted
fresh; export STUB_VP_MODES="grafana:div"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error::' <<<"$out" && pass "divergence, gating off: exit 0, no ::error::" || fail "divergence, gating off: exit 0" "rc=$rc" "$out"
[ "$(outv blocks)" = 2 ] && [ "$(outv divergences)" = 1 ] && pass "divergence, gating off: blocks=2, divergences=1" || fail "divergence, gating off: counts" "$(cat "$SB/outputs")"
unset STUB_VP_MODES

echo
if [ "$FAILURES" -eq 0 ]; then echo "all portability-step tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
