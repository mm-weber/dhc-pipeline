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
#
# The script is not run in place. It asks the address its repository
# declares, feeds.first-epss of the catalogue-policy.yaml one level above its
# own folder (Req 7.13), and takes no argument for that file. So each sandbox
# is a small repository of the suite's own: a copy of the script under
# repo/scripts/ beside a policy file the suite writes. Run in place, the
# script would read this repository's policy file and the suite would hang
# on a value outside itself.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

EPSS_URL="https://api.first.org/data/v1/epss"

fresh() { # fixture: the day's ids (two CVEs around one GHSA), a curl that answers, and the repository the script sits in
  SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/repo/scripts"
  # the script under test is this copy; its policy file declares the address
  # the cases pin, and a case that needs another one edits that line
  cp "$HERE/epss-lookup.sh" "$SB/repo/scripts/"; chmod +x "$SB/repo/scripts/epss-lookup.sh"
  LOOKUP="$SB/repo/scripts/epss-lookup.sh"
  cat > "$SB/repo/catalogue-policy.yaml" <<EOF
feeds:
  first-epss: $EPSS_URL
EOF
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
# knob, inert unless set (set and empty counts: a 200 with no body):
# STUB_CURL_BODY is the body of a call that exits 0, instead of answer.json
if [ -n "${STUB_CURL_BODY+set}" ]; then
  if [ -n "$out" ]; then printf '%s' "$STUB_CURL_BODY" > "$out"; else printf '%s' "$STUB_CURL_BODY"; fi
  exit 0
fi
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

# 3: the answer is kept only when it is an EPSS object, and the two ways
#    past curl are pinned.
#    (b) curl exits 0 with something that is no JSON object whose .data is a
#        list (an HTML page, an API message, nothing): as a failed curl,
#        exit 3, no output file (an earlier one removed), ONE warning line.
#    (c) no CVE id in the file (only a GHSA id; an empty file): there is
#        nothing to ask, the output file is {"data":[]}, curl is not called,
#        exit 0.
#    (d) one argument or three: exit 2 with a usage line, curl not called.
for spec in 'an HTML page|<html><body>Bad Gateway</body></html>' 'an API message|{"message":"x"}' 'an empty body|'; do
  what=${spec%%|*}; body=${spec#*|}
  fresh
  echo '{"data":[{"cve":"CVE-2026-1111","epss":"0.5","percentile":"0.5","date":"2026-11-29"}]}' > "$SB/epss.json"
  out=$(STUB_CURL_BODY="$body" run); rc=$?
  n=$(printf '%s\n' "$out" | grep -c '^::warning::epss-lookup: ')
  if [ "$rc" -eq 3 ] && [ ! -e "$SB/epss.json" ] && [ "$n" = "1" ]; then
    pass "$what from curl: exit 3, no output file, one warning line"
  else
    fail "$what from curl: exit 3, no output file, one warning line" "rc=$rc" "warning lines: $n" "out: $out" "epss.json: $(cat "$SB/epss.json" 2>&1)"
  fi
done
for what in "only a GHSA id" "an empty file"; do
  fresh
  if [ "$what" = "only a GHSA id" ]; then echo GHSA-hrxh-6v49-42gf > "$SB/cves.txt"; else : > "$SB/cves.txt"; fi
  out=$(run); rc=$?
  n=$(grep -c '^curl ' "$STUB_ARGV")
  if [ "$rc" -eq 0 ] && [ "$(jq -c . "$SB/epss.json" 2>/dev/null)" = '{"data":[]}' ] && [ "$n" = "0" ]; then
    pass "$what: exit 0, the output file is {\"data\":[]}, curl is not called"
  else
    fail "$what: exit 0, the output file is {\"data\":[]}, curl is not called" "rc=$rc" "curl calls: $n" "out: $out" "epss.json: $(cat "$SB/epss.json" 2>&1)"
  fi
done
for what in "one argument" "three arguments"; do
  fresh
  if [ "$what" = "one argument" ]; then out=$(PATH="$SB/bin:$PATH" "$LOOKUP" "$SB/cves.txt" 2>&1); rc=$?
  else out=$(PATH="$SB/bin:$PATH" "$LOOKUP" "$SB/cves.txt" "$SB/epss.json" extra 2>&1); rc=$?; fi
  n=$(grep -c '^curl ' "$STUB_ARGV")
  if [ "$rc" -eq 2 ] && printf '%s\n' "$out" | grep -q '^usage: epss-lookup.sh' && [ "$n" = "0" ]; then
    pass "$what: exit 2 with a usage line, curl is not called"
  else
    fail "$what: exit 2 with a usage line, curl is not called" "rc=$rc" "curl calls: $n" "out: $out"
  fi
done

# 4: review M2, M3 and the surviving mutants, five groups.
#    (1) the curl call follows redirects (-L, alone or in a flag group) and
#        retries every kind of failure (--retry-all-errors beside --retry 3),
#        with -f and a --max-time between 10 and 120 seconds.
#    (2) an answer whose .total is a number larger than the length of .data
#        was cut by the API's page size: refused like any answer that is not
#        the scores (exit 3, no output file, ONE warning line that says the
#        answer is incomplete); without .total, or with .total equal to the
#        length, the answer is kept.
#    (3) an ids file that cannot be read (missing) is a usage-class failure:
#        exit 2 with an error line naming the file, curl not called, never
#        "nothing to ask" (no output file).
#    (4) the warning line goes to stderr, not stdout.
#    (5) after any run, successful or failed, no temporary file is left
#        beside the output file.
run_apart() { # as run, stdout and stderr captured apart, outside the sandbox's top level
  mkdir -p "$SB/cap"
  PATH="$SB/bin:$PATH" "$LOOKUP" "$SB/cves.txt" "$SB/epss.json" >"$SB/cap/stdout" 2>"$SB/cap/stderr"
}
leftovers() { # what a run left beside the output file, besides the fixture and the output file itself
  ls -A "$SB" | grep -vxE 'bin|cap|repo|cves\.txt|answer\.json|argv|epss\.json' || true
}
# (1) and the successful run of (5)
fresh
run_apart; rc=$?
argv=$(cat "$STUB_ARGV")
mt=$(printf '%s\n' "$argv" | sed -nE 's/.* --max-time[ =]([0-9]+)( .*|$)/\1/p' | head -n1)
if [ "$rc" -eq 0 ] \
   && printf '%s\n' "$argv" | grep -Eq -- ' -[A-Za-z]*L[A-Za-z]*( |$)' \
   && printf '%s\n' "$argv" | grep -Eq -- ' --retry-all-errors( |$)' \
   && printf '%s\n' "$argv" | grep -Eq -- ' --retry 3( |$)' \
   && printf '%s\n' "$argv" | grep -Eq -- ' -[A-Za-z]*f[A-Za-z]*( |$)' \
   && [ -n "$mt" ] && [ "$mt" -ge 10 ] && [ "$mt" -le 120 ]; then
  pass "curl follows redirects and retries every failure: -L, --retry-all-errors, --retry 3, -f, --max-time 10..120"
else
  fail "curl follows redirects and retries every failure: -L, --retry-all-errors, --retry 3, -f, --max-time 10..120" "rc=$rc" "max-time: ${mt:-none}" "$argv"
fi
left=$(leftovers)
[ -z "$left" ] && [ -f "$SB/epss.json" ] && pass "a good run leaves no temporary file beside the output file" \
  || fail "a good run leaves no temporary file beside the output file" "left: $left" "$(ls -A "$SB")"
# (2) the cut answer, with (4) and the failed run of (5)
fresh
echo '{"data":[{"cve":"CVE-2026-1111","epss":"0.5","percentile":"0.5","date":"2026-11-29"}]}' > "$SB/epss.json"
STUB_CURL_BODY='{"status":"OK","total":3,"data":[{"cve":"CVE-2026-1111","epss":"0.1","percentile":"0.2","date":"2026-11-30"},{"cve":"CVE-2026-2222","epss":"0.3","percentile":"0.4","date":"2026-11-30"}]}' run_apart; rc=$?
n=$(grep -c '^::warning::epss-lookup: ' "$SB/cap/stderr")
if [ "$rc" -eq 3 ] && [ ! -e "$SB/epss.json" ] && [ "$n" = "1" ] \
   && grep '^::warning::epss-lookup: ' "$SB/cap/stderr" | grep -q 'incomplete'; then
  pass "an answer with .total above the length of .data: exit 3, no output file, one warning line saying incomplete"
else
  fail "an answer with .total above the length of .data: exit 3, no output file, one warning line saying incomplete" "rc=$rc" "warning lines: $n" "stderr: $(cat "$SB/cap/stderr")" "epss.json: $(cat "$SB/epss.json" 2>&1)"
fi
left=$(leftovers)
[ -z "$left" ] && pass "a cut answer leaves no temporary file beside the output file" \
  || fail "a cut answer leaves no temporary file beside the output file" "left: $left"
for spec in 'no .total|{"data":[{"cve":"CVE-2026-1111","epss":"0.1","percentile":"0.2","date":"2026-11-30"}]}' \
            '.total equal to the length|{"total":1,"data":[{"cve":"CVE-2026-1111","epss":"0.1","percentile":"0.2","date":"2026-11-30"}]}'; do
  what=${spec%%|*}; body=${spec#*|}
  fresh
  STUB_CURL_BODY="$body" run_apart; rc=$?
  if [ "$rc" -eq 0 ] && [ "$(jq -cS . "$SB/epss.json" 2>/dev/null)" = "$(printf '%s' "$body" | jq -cS .)" ] && [ ! -s "$SB/cap/stderr" ]; then
    pass "an answer with $what is kept: exit 0, the output file, no warning"
  else
    fail "an answer with $what is kept: exit 0, the output file, no warning" "rc=$rc" "stderr: $(cat "$SB/cap/stderr")" "epss.json: $(cat "$SB/epss.json" 2>&1)"
  fi
done
# (4) a failed curl: the warning is on stderr and stdout is empty; (5) again
fresh
STUB_CURL_RC=22 run_apart; rc=$?
n=$(grep -c '^::warning::epss-lookup: ' "$SB/cap/stderr")
if [ "$rc" -eq 3 ] && [ "$n" = "1" ] && [ ! -s "$SB/cap/stdout" ]; then
  pass "the warning line goes to stderr, stdout stays empty"
else
  fail "the warning line goes to stderr, stdout stays empty" "rc=$rc" "warning lines on stderr: $n" "stdout: $(cat "$SB/cap/stdout")" "stderr: $(cat "$SB/cap/stderr")"
fi
left=$(leftovers)
[ -z "$left" ] && pass "a failed curl leaves no temporary file beside the output file" \
  || fail "a failed curl leaves no temporary file beside the output file" "left: $left"
# (3) the ids file is missing
fresh
rm -f "$SB/cves.txt"
run_apart; rc=$?
n=$(grep -c '^curl ' "$STUB_ARGV")
left=$(leftovers)
if [ "$rc" -eq 2 ] && grep -qF -- "$SB/cves.txt" "$SB/cap/stderr" && [ "$n" = "0" ] \
   && [ ! -e "$SB/epss.json" ] && [ -z "$left" ] && [ ! -s "$SB/cap/stdout" ]; then
  pass "a missing ids file: exit 2 with an error line naming it, curl is not called, no output file, nothing left behind"
else
  fail "a missing ids file: exit 2 with an error line naming it, curl is not called, no output file, nothing left behind" "rc=$rc" "curl calls: $n" "left: $left" "stderr: $(cat "$SB/cap/stderr")" "epss.json: $(cat "$SB/epss.json" 2>&1)"
fi

# 5: the lookup asks the declared address (task 21.3, slice 1.6; Req 7.13;
#    spec FR-4). The address is feeds.first-epss of the policy file of the
#    repository the script sits in, the file one level above its own folder;
#    the script is run with its two arguments as in every case. The sandbox
#    declares another address than FIRST.org's, so a script that holds an
#    address of its own asks the wrong one here: the answer is kept as in
#    case 1 (exit 0, the output file), the lookup is ONE curl call and it
#    goes to the declared address with the same query, and no call names
#    api.first.org.
DECLARED_URL="https://epss.example.org/v1/epss"
fresh
sed -i "s#^  first-epss: ${EPSS_URL}\$#  first-epss: ${DECLARED_URL}#" "$SB/repo/catalogue-policy.yaml"
out=$(run); rc=$?
if [ "$rc" -eq 0 ] && [ -f "$SB/epss.json" ] \
   && [ "$(jq -cS . "$SB/epss.json" 2>/dev/null)" = "$(jq -cS . "$SB/answer.json")" ]; then
  pass "another address declared: a good answer exits 0 and is the output file"
else
  fail "another address declared: a good answer exits 0 and is the output file" "rc=$rc" "out: $out" "epss.json: $(cat "$SB/epss.json" 2>&1)"
fi
n=$(grep -c '^curl ' "$STUB_ARGV")
if [ "$n" = "1" ] && grep -Eq -- " ${DECLARED_URL//./\\.}\\?cve=CVE-2026-1111,CVE-2026-2222( |\$)" "$STUB_ARGV"; then
  pass "another address declared: the one curl call asks the declared address, feeds.first-epss, with the same query (Req 7.13)"
else
  fail "another address declared: the one curl call asks the declared address, feeds.first-epss, with the same query (Req 7.13)" \
       "want one call to: ${DECLARED_URL}?cve=CVE-2026-1111,CVE-2026-2222" "curl calls: $n" "$(cat "$STUB_ARGV")" \
       "policy file: $(cat "$SB/repo/catalogue-policy.yaml")"
fi
n=$(grep -c 'api\.first\.org' "$STUB_ARGV")
[ "$n" = "0" ] && pass "another address declared: no call names api.first.org" \
  || fail "another address declared: no call names api.first.org" "calls naming it: $n" "$(cat "$STUB_ARGV")"

# 6: no default (task 21.3, slice 1.7; Req 7.13; spec FR-5). A policy file
#    that declares no address under feeds.first-epss ends the run with exit 2
#    and one error line naming that key and the criterion; curl is not called
#    and nothing is written, neither the output file nor a temporary one.
#    Exit 2 and not 3: exit 3 says "the lookup failed, go on without scores",
#    and a hole in the policy file is not that. The refusal is by name: a
#    Python traceback is not one. Eight holes, one refusal: no policy file,
#    one that is no YAML, an empty one, feeds without a value, no feeds key,
#    and the key itself missing, without a value or an empty string. Each has
#    a sandbox of its own and is one edit of its policy file (a sed script, or
#    "removed" for the file taken away). Two of the edits leave the address
#    standing under another key, which declares nothing.
#    For the missing key two more runs, each in its own sandbox:
#    - an earlier output file is there: it is byte for byte what it was. Exit
#      3 removes a stale file because that run goes on; a refused run touches
#      nothing.
#    - the ids file holds no CVE id: refused all the same, and no {"data":[]}
#      is written. A hole in the policy file is a hole on a day without
#      findings too and must not wait for the first day with one.
EARLIER='{"data":[{"cve":"CVE-2026-1111","epss":"0.5","percentile":"0.5","date":"2026-11-29"}]}'
refused() { # name exit output: exit 2 and one error line of the script's own holding the key and the criterion, no traceback
  local errs wrong=()
  errs=$(grep '^::error::epss-lookup: ' <<<"$3")
  [ "$2" -eq 2 ] || wrong+=("exit=$2, wanted 2")
  [ "$(grep -c . <<<"$errs")" = "1" ] || wrong+=("$(grep -c . <<<"$errs") error line(s) of the script's own, wanted 1")
  grep -F "feeds.first-epss" <<<"$errs" | grep -qF "Req 7.13" || wrong+=("no error line holds both feeds.first-epss and Req 7.13")
  grep -qF "Traceback" <<<"$3" && wrong+=("the output holds a Python traceback")
  if [ "${#wrong[@]}" -eq 0 ]; then pass "$1"; else fail "$1" "${wrong[@]}" "output: $3"; fi
}
while IFS='|' read -r hole edit; do
  for also in "" "an earlier output file there" "no CVE id to ask"; do
    # the two more runs are for the missing key only
    [ -z "$also" ] || [ "$hole" = "no feeds.first-epss key" ] || continue
    fresh; label="$hole${also:+, $also}"
    if [ "$edit" = "removed" ]; then rm "$SB/repo/catalogue-policy.yaml"; else sed -i "$edit" "$SB/repo/catalogue-policy.yaml"; fi
    [ "$also" = "an earlier output file there" ] && echo "$EARLIER" > "$SB/epss.json"
    [ "$also" = "no CVE id to ask" ] && echo GHSA-hrxh-6v49-42gf > "$SB/cves.txt"
    # the table below is this loop's stdin: the run gets none of it, so a
    # script that reads its stdin cannot swallow the holes still to come
    out=$(run </dev/null); rc=$?
    refused "$label: the run is refused with exit 2 and one error line naming the key and Req 7.13" "$rc" "$out"
    wrong=(); n=$(grep -c '^curl ' "$STUB_ARGV"); left=$(leftovers)
    [ "$n" = "0" ] || wrong+=("$n curl call(s), wanted none: $(cat "$STUB_ARGV")")
    [ -z "$left" ] || wrong+=("left beside the output file: $left")
    if [ "$also" = "an earlier output file there" ]; then
      name="curl is not called, the earlier output file is byte for byte what it was, nothing left behind"
      cmp -s "$SB/epss.json" <(echo "$EARLIER") || wrong+=("epss.json is not what it was: $(cat "$SB/epss.json" 2>&1)")
    else
      name="curl is not called, no output file, nothing left behind"
      [ ! -e "$SB/epss.json" ] || wrong+=("an output file was written: $(cat "$SB/epss.json" 2>&1)")
    fi
    if [ "${#wrong[@]}" -eq 0 ]; then pass "$label: $name"; else fail "$label: $name" "${wrong[@]}"; fi
  done
done <<'EOF'
no policy file|removed
a policy file that is no YAML|s/^feeds:$/feeds: [/
an empty policy file|d
feeds without a value|/^  first-epss: /d
no feeds key|s/^feeds:$/triage:/
no feeds.first-epss key|s/^  first-epss: /  cisa-kev: /
feeds.first-epss without a value|s/^  first-epss: .*$/  first-epss:/
feeds.first-epss an empty string|s/^  first-epss: .*$/  first-epss: ""/
EOF

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all epss-lookup tests passed"
