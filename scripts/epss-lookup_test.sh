#!/usr/bin/env bash
# Tests for scripts/epss-lookup.sh: the rescan's EPSS lookup (requirements
# check, finding F18). Until now an inline curl in rescan.yml whose failure
# was replaced by {"data":[]}, so the issue said "n/a" for good. The script
# asks FIRST.org once for the CVE ids of the day (curl itself retries),
# keeps the answer only when it is an EPSS object, and says so by exit code
# when it is not, so the caller can file "unavailable" instead of "n/a".
#
# curl is stubbed (the seam is a curl on PATH); what the suite pins is the
# one call (flags and URL), the file left behind and the exit code.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
LOOKUP="$HERE/epss-lookup.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

EPSS_URL="https://api.first.org/data/v1/epss"

fresh() { # fixture: the day's ids (two CVEs around one GHSA) and a curl that answers
  SB=$(mktemp -d); mkdir -p "$SB/bin"
  printf '%s\n' CVE-2026-1111 GHSA-hrxh-6v49-42gf CVE-2026-2222 > "$SB/cves.txt"
  cat > "$SB/answer.json" <<'EOF'
{"status":"OK","status-code":200,"version":"1.0","total":2,"data":[
 {"cve":"CVE-2026-1111","epss":"0.004320000","percentile":"0.618900000","date":"2026-11-30"},
 {"cve":"CVE-2026-2222","epss":"0.912340000","percentile":"0.996100000","date":"2026-11-30"}]}
EOF
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "curl $*" >> "${STUB_ARGV}"
# the body goes where curl would put it: the -o/--output file, else stdout
out=""; prev=""
for a in "$@"; do
  case "$prev" in -o|--output) out="$a" ;; esac
  case "$a" in --output=*) out="${a#--output=}" ;; esac
  prev="$a"
done
# knob, inert unless set: STUB_CURL_RC makes the call fail with that exit
# code and no body, as curl -f does once its retries are used up
if [ -n "${STUB_CURL_RC:-}" ]; then echo "curl: (22) The requested URL returned error: 503" >&2; exit "$STUB_CURL_RC"; fi
if [ -n "$out" ]; then cat "${STUB_DIR}/answer.json" > "$out"; else cat "${STUB_DIR}/answer.json"; fi
exit 0
STUB
  chmod +x "$SB/bin/curl"
  export STUB_ARGV="$SB/argv" STUB_DIR="$SB"; : > "$STUB_ARGV"
}
run() { PATH="$SB/bin:$PATH" "$LOOKUP" "$SB/cves.txt" "$SB/epss.json" 2>&1; }

# 1: two CVE ids and one GHSA id, FIRST.org answers: exit 0, the answer is
#    the output file, and the lookup was ONE curl call that retries by
#    itself, fails on an HTTP error, is bounded in time, and asks for exactly
#    the two CVE ids (EPSS scores CVEs only; a GHSA id is never sent).
fresh
out=$(run); rc=$?
if [ "$rc" -eq 0 ] && [ -f "$SB/epss.json" ] \
   && [ "$(jq -cS . "$SB/epss.json" 2>/dev/null)" = "$(jq -cS . "$SB/answer.json")" ]; then
  pass "a good answer exits 0 and is the output file"
else
  fail "a good answer exits 0 and is the output file" "rc=$rc" "out: $out" "epss.json: $(cat "$SB/epss.json" 2>&1)"
fi
n=$(grep -c '^curl ' "$STUB_ARGV")
[ "$n" = "1" ] && pass "the lookup is one curl call" || fail "the lookup is one curl call" "got $n" "$(cat "$STUB_ARGV")"
grep -Eq -- ' --retry 3( |$)' "$STUB_ARGV" \
  && pass "curl retries three times" || fail "curl retries three times" "$(cat "$STUB_ARGV")"
grep -Eq -- ' (-[A-Za-z]*f[A-Za-z]*|--fail)( |$)' "$STUB_ARGV" \
  && pass "an HTTP error fails the call (-f)" || fail "an HTTP error fails the call (-f)" "$(cat "$STUB_ARGV")"
grep -Eq -- ' --max-time[ =][0-9]+' "$STUB_ARGV" \
  && pass "the call is bounded (--max-time)" || fail "the call is bounded (--max-time)" "$(cat "$STUB_ARGV")"
if grep -Eq -- " ${EPSS_URL//./\\.}\\?cve=CVE-2026-1111,CVE-2026-2222( |\$)" "$STUB_ARGV" && ! grep -q "GHSA-" "$STUB_ARGV"; then
  pass "the URL asks for exactly the CVE ids, comma-joined"
else
  fail "the URL asks for exactly the CVE ids, comma-joined" "$(cat "$STUB_ARGV")"
fi

# 2: curl fails (its retries are used up): exit 3, so the caller files the
#    issues with the EPSS cell "unavailable" instead of "n/a"; no output file
#    is left, not even the one from an earlier run (a stale score file must
#    not be read as today's); the run says so in ONE warning line.
fresh
echo '{"data":[{"cve":"CVE-2026-1111","epss":"0.5","percentile":"0.5","date":"2026-11-29"}]}' > "$SB/epss.json"
out=$(STUB_CURL_RC=22 run); rc=$?
[ "$rc" -eq 3 ] && pass "a failed curl exits 3" || fail "a failed curl exits 3" "rc=$rc" "out: $out"
[ ! -e "$SB/epss.json" ] && pass "a failed curl leaves no output file, an earlier one is removed" \
  || fail "a failed curl leaves no output file, an earlier one is removed" "epss.json: $(cat "$SB/epss.json" 2>&1)"
n=$(printf '%s\n' "$out" | grep -c '^::warning::epss-lookup: ')
[ "$n" = "1" ] && pass "a failed curl is one ::warning::epss-lookup: line" \
  || fail "a failed curl is one ::warning::epss-lookup: line" "got $n" "out: $out"

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all epss-lookup tests passed"
