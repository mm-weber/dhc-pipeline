#!/usr/bin/env bash
# Tests for scripts/npm-audit-signatures.sh: validate's "renovate validator
# signatures" step, `npm audit signatures` in test/renovate after its npm ci
# (review F29, Req 7.5; spec, PR I, items 48 to 50). On 2026-12-07 the registry
# answered one attestation read with the text "OK" where JSON belongs (npm
# error code FETCH_ERROR, "invalid json response body at
# https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1"),
# and the step failed within two seconds with no verdict on any signature.
#
# The script returns npm's verdict (item 48, RED-178): a clean run is one call
# of `npm audit signatures` with <dir> as the working directory, its output
# passed through unchanged, exit 0; a refused signature, or any other failure
# without a registry read error, is npm's exit code at once: one call, no retry.
#
# npm is stubbed on PATH. Every call is logged to $STUB_DIR/calls, one line per
# call: its physical working directory, a tab, its arguments shell-quoted
# (printf %q). Call <n> plays answer <n>: $STUB_DIR/answers/<n>.out on stdout,
# <n>.err on stderr (npm writes its verdict to stdout, its "npm error" lines to
# stderr), exit code <n>.rc; the last answer every later call. Each 'answer'
# scripts one more call, so a case can script several in a row (a registry
# read failure, then a clean run). DHC_RETRY_RESTS is "0 0 0": nothing sleeps;
# a case that sets other rests (RESTS) puts a sleep on PATH that only records
# its rest in $STUB_DIR/slept.
#
# A registry read failure is retried (item 49, RED-179): when npm fails and its
# output, on either stream, carries "npm error code" FETCH_ERROR, ETIMEDOUT,
# ECONNRESET, ECONNREFUSED, EAI_AGAIN, ENOTFOUND, E429 or E5xx, the script rests
# by the repository's one retry rule (definition-lib.sh retry_rest,
# DHC_RETRY_RESTS) and runs the whole check again. Each retry is one line on
# stderr, "npm-audit-signatures: retrying ... in <rest>s (attempt <n> of <total>)",
# naming the code apart from npm's reason line, which it also carries (the first
# "npm error" line after the code, errno and syscall lines). What a failed
# attempt printed reaches the log unchanged; the answer after a retry is judged
# like a first answer, so a refused signature after a read failure is exit 1.
#
# Still unread, it fails by name (item 50, RED-180): when every attempt the
# rule allows (retry_total, 4 with "0 0 0", 2 with "0") answers a registry read
# failure, the script prints, after the last attempt's output, exactly one line
# on stderr, the last there: "::error::npm-audit-signatures: the registry could
# not be read in N attempts (...); the signatures and attestations of <dir>
# were not judged (Req 7.5)", the parentheses naming the code and npm's reason
# line of the LAST attempt, <dir> the argument as given. It exits 1 whatever
# npm's own exit code was, so the named failure has one exit code. What every
# attempt printed, the last one's too, reaches the log. A clean run or a
# verdict on the last attempt is returned as it is, and no case but a check
# that ended unread prints a line starting "::error::npm-audit-signatures:".
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
AUDIT="$HERE/npm-audit-signatures.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

LOG_LINE='npm error A complete log of this run can be found in: /home/runner/.npm/_logs/2026-12-07T13_21_44_621Z-debug-0.log'

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/answers" "$SB/project"
  cat > "$SB/bin/npm" <<'STUB'
#!/usr/bin/env bash
line=$(printf '%q ' "$@")
printf '%s\t%s\n' "$(pwd -P)" "${line% }" >> "${STUB_DIR}/calls"
n=$(wc -l < "${STUB_DIR}/calls" | tr -d ' ')
if ! [ -f "${STUB_DIR}/answers/last" ]; then echo "npm stub: no answer scripted" >&2; exit 99; fi
[ -f "${STUB_DIR}/answers/${n}.rc" ] || n=$(cat "${STUB_DIR}/answers/last")
cat "${STUB_DIR}/answers/${n}.out"
cat "${STUB_DIR}/answers/${n}.err" >&2
exit "$(cat "${STUB_DIR}/answers/${n}.rc")"
STUB
  chmod +x "$SB/bin/npm"
  : > "$SB/calls"
  PROJECT=$(cd "$SB/project" && pwd -P)
}
answer() { # <exit code> <stdout> [<stderr>]: one more scripted call; the texts are written
  # with printf %b, so \n stands for a newline and closing newlines are kept
  local n; n=$(( $(cat "$SB/answers/last" 2>/dev/null || echo 0) + 1 ))
  printf '%b' "$2" > "$SB/answers/$n.out"
  printf '%b' "${3:-}" > "$SB/answers/$n.err"
  echo "$1" > "$SB/answers/$n.rc"
  echo "$n" > "$SB/answers/last"
}
run() { # [dir]; default 'project', named from the sandbox as validate names test/renovate from the root.
  # RESTS, when set for one call (RESTS="7 0 0" run), is that run's DHC_RETRY_RESTS
  [ $# -gt 0 ] || set -- project
  (cd "$SB" && PATH="$SB/bin:$PATH" STUB_DIR="$SB" DHC_RETRY_RESTS="${RESTS:-0 0 0}" \
    timeout 60 "$AUDIT" "$@" </dev/null >"$SB/stdout" 2>"$SB/stderr"); RC=$?
  OUT=$(cat "$SB/stdout"); ERR=$(cat "$SB/stderr")
}
calls() { wc -l < "$SB/calls" | tr -d ' '; }
shown() { sed -n l "$1"; } # a file with its line ends ($) and control bytes visible
expect_rc() { # label, exit code
  [ "$RC" -eq "$2" ] && pass "$1: exit $2" || fail "$1: rc=$RC, want $2" "stdout: $OUT" "stderr: $ERR"
}
expect_calls() { # label, calls
  [ "$(calls)" -eq "$2" ] && pass "$1: npm called $2 time(s)" \
    || fail "$1: npm was called $(calls) times, expected $2" "npm calls: $(cat "$SB/calls")" "stderr: $ERR"
}
expect_asked() { # label: every call is 'npm audit signatures' in the project, nothing else
  local bad
  bad=$(awk -F'\t' -v d="$PROJECT" '$1 != d || $2 != "audit signatures"' "$SB/calls")
  [ -s "$SB/calls" ] && [ -z "$bad" ] && pass "$1: runs 'npm audit signatures' in $PROJECT" \
    || fail "$1: not every npm call is 'npm audit signatures' in $PROJECT" "npm calls (dir, arguments): $(cat "$SB/calls")"
}
expect_stdout() { # label: the script's stdout is npm's stdout (answer 1), byte for byte
  cmp -s "$SB/stdout" "$SB/answers/1.out" && pass "$1: npm's output on stdout, unchanged" \
    || fail "$1: stdout is not npm's output unchanged" "want:" "$(shown "$SB/answers/1.out")" "got:" "$(shown "$SB/stdout")" "stderr: $ERR"
}
expect_carried() { # label: npm's stderr (answer 1) reaches the script's stdout or stderr whole
  local want; want=$(cat "$SB/answers/1.err")
  [[ "$OUT" == *"$want"* || "$ERR" == *"$want"* ]] && pass "$1: npm's error lines passed through" \
    || fail "$1: npm's error lines are not in the script's output" "want:" "$want" "stdout: $OUT" "stderr: $ERR"
}
expect_no_retry() { # label: no line speaks of a retry or an attempt
  ! grep -Eiq 'retr(y|ying|ied|ies)|attempt' "$SB/stdout" "$SB/stderr" && pass "$1: no retry line" \
    || fail "$1: a retry line" "stdout: $OUT" "stderr: $ERR"
}
TOTAL=$(DHC_RETRY_RESTS="0 0 0" bash -c 'source "$1"; retry_total' _ "$HERE/definition-lib.sh")
retries() { grep '^npm-audit-signatures: retrying' "$SB/stderr"; } # the retry lines, in order
expect_retries() { # label, retries: that many retry lines on stderr, none on stdout
  local n; n=$(retries | grep -c .)
  [ "$n" -eq "$2" ] && ! grep -q 'npm-audit-signatures: retrying' "$SB/stdout" \
    && pass "$1: $2 retry line(s) on stderr" \
    || fail "$1: $n retry line(s) on stderr, want $2 (and none on stdout)" "stdout: $OUT" "stderr: $ERR"
}
expect_retry() { # label, nth retry line, code, rest, attempt, npm's reason line (a fixed string; empty: not checked)
  # the code must be named apart from the reason: npm's reason often holds it too ("connect ETIMEDOUT")
  local line bare said="" asked=""; line=$(retries | sed -n "${2}p"); bare=${line/"$6"/}
  if [ -n "$6" ]; then said=", with npm's reason"; asked=" with '$6'"; fi
  grep -qE "(^|[^A-Z0-9_])$3([^A-Z0-9_]|\$)" <<<"$bare" && grep -qF " in ${4}s" <<<"$line" \
    && grep -qF "(attempt $5 of $TOTAL)" <<<"$line" && grep -qF -- "$6" <<<"$line" \
    && pass "$1: retry line $2 names $3, the rest ${4}s and attempt $5 of $TOTAL$said" \
    || fail "$1: retry line $2 does not name $3, ' in ${4}s' and '(attempt $5 of $TOTAL)'$asked" "retry line $2: $line" "stderr: $ERR"
}
expect_stdout_ends() { # label, call n: the script's stdout ends with npm's stdout of call n, byte for byte
  local want="$SB/answers/$2.out" size; size=$(wc -c < "$want" | tr -d ' ')
  tail -c "$size" "$SB/stdout" | cmp -s - "$want" && pass "$1: stdout ends with npm's output of call $2, unchanged" \
    || fail "$1: stdout does not end with npm's output of call $2" "want:" "$(shown "$want")" "got:" "$(shown "$SB/stdout")" "stderr: $ERR"
}
expect_kept() { # label, call n: what npm printed on call n, each stream whole, reaches the script's stdout or stderr
  local s want
  for s in out err; do
    want=$(cat "$SB/answers/$2.$s"); [ -n "$want" ] || continue
    [[ "$OUT" == *"$want"* || "$ERR" == *"$want"* ]] \
      || { fail "$1: npm's std$s of call $2 is not in the script's output" "want:" "$want" "stdout: $OUT" "stderr: $ERR"; return; }
  done
  pass "$1: what npm printed on call $2 is kept"
}
slept_stub() { # a sleep on PATH that only records its rest in $SB/slept
  # shellcheck disable=SC2016  # the stub's own expansion
  printf '#!/usr/bin/env bash\necho "$1" >> "$STUB_DIR/slept"\n' > "$SB/bin/sleep"; chmod +x "$SB/bin/sleep"; : > "$SB/slept"
}
NAMED='::error::npm-audit-signatures:'
named() { grep "^$NAMED" "$SB/stderr"; } # the script's named failure lines on stderr, in order
expect_unnamed() { # label: no line carries "::error::npm-audit-signatures:", on either stream (item 50)
  ! grep -qF "$NAMED" "$SB/stdout" "$SB/stderr" && pass "$1: no $NAMED line" \
    || fail "$1: a $NAMED line, though the check did not end unread" "stdout: $OUT" "stderr: $ERR"
}
expect_named() { # label: exactly one line on stderr starts "::error::npm-audit-signatures:", it is
  # stderr's last line (after the last attempt's output), and none is on stdout
  local n; n=$(named | grep -c .)
  [ "$n" -eq 1 ] && ! grep -qF "$NAMED" "$SB/stdout" && [ "$(tail -n 1 "$SB/stderr")" = "$(named)" ] \
    && pass "$1: one $NAMED line, the last on stderr" \
    || fail "$1: $n line(s) starting '$NAMED' on stderr, want exactly 1, stderr's last line (and none on stdout)" "stdout: $OUT" "stderr: $ERR"
}
expect_named_says() { # label, attempts, code, npm's reason line (a fixed string), dir: what the named line says
  # the code must be named apart from the reason, as in a retry line
  local line bare; line=$(named | head -n 1); bare=${line/"$4"/}
  grep -qF "the registry could not be read in $2 attempts" <<<"$line" \
    && grep -qE "(^|[^A-Z0-9_])$3([^A-Z0-9_]|\$)" <<<"$bare" && grep -qF -- "$4" <<<"$line" \
    && grep -qF "the signatures and attestations of $5 were not judged" <<<"$line" && grep -qF "Req 7.5" <<<"$line" \
    && pass "$1: the named line says the registry could not be read in $2 attempts, names $3 and npm's reason, $5 not judged, Req 7.5" \
    || fail "$1: the named line does not say 'the registry could not be read in $2 attempts', $3, '$4', 'the signatures and attestations of $5 were not judged' and 'Req 7.5'" "named line: $line" "stderr: $ERR"
}

# 1: a clean run. npm prints its report (the shape of npm's own, about 830
#    packages in test/renovate) and exits 0: one call in <dir>, the report on
#    stdout byte for byte (its closing blank line too), exit 0, no ::error line.
fresh
answer 0 'audited 830 packages in 2s\n\n830 packages have verified registry signatures\n\n212 packages have verified attestations\n\n'
run
expect_rc "clean run" 0
expect_calls "clean run" 1
expect_asked "clean run"
expect_stdout "clean run"
! grep -q '^::error' "$SB/stdout" "$SB/stderr" && pass "clean run: no ::error line" || fail "clean run: an ::error line" "stdout: $OUT" "stderr: $ERR"

# 2: a refused signature. npm prints its verdict on stdout, in its own words,
#    and exits 1: the script passes the verdict through, exits 1 at once, calls
#    npm once and prints no retry line. A retry cannot turn a refusal into a
#    pass (Req 7.5).
while IFS='|' read -r label verdict; do
  fresh
  answer 1 "$verdict"
  run
  expect_rc "$label" 1
  expect_calls "$label" 1
  expect_asked "$label"
  expect_stdout "$label"
  expect_no_retry "$label"
  expect_unnamed "$label"
done <<'ANSWERS'
an invalid registry signature|audited 830 packages in 2s\n\n829 packages have verified registry signatures\n\n212 packages have verified attestations\n\n1 package has an invalid registry signature:\n\n@smithy/core@3.41.1 (https://registry.npmjs.org/)\n\nSomeone might have tampered with this package since it was published on the registry!\n\n
two missing registry signatures|audited 830 packages in 2s\n\n828 packages have verified registry signatures\n\n212 packages have verified attestations\n\n2 packages have missing registry signatures but the registry is providing signing keys:\n\nsemver@7.7.2 (https://registry.npmjs.org/)\nzod@3.25.76 (https://registry.npmjs.org/)\n
ANSWERS

# 3: any other failure, without a registry read error: npm's "npm error" lines
#    on stderr and an exit code of npm's own. EUSAGE exits 7 here, a code other
#    than 1, so the pass-through is seen; E404 is a registry answer that is not
#    among the codes item 49 retries (FETCH_ERROR, ETIMEDOUT, ECONNRESET,
#    ECONNREFUSED, EAI_AGAIN, ENOTFOUND, E429, E5xx), so it is a verdict too.
#    Each: npm's exit code, one call, the lines passed through, no retry line.
#    E401 (the registry refuses the credentials) and EINTEGRITY (a checksum
#    differs) are verdicts likewise.
while IFS='|' read -r label rc lines; do
  fresh
  answer "$rc" "" "$lines\n$LOG_LINE\n"
  run
  expect_rc "$label" "$rc"
  expect_calls "$label" 1
  expect_asked "$label"
  expect_carried "$label"
  expect_no_retry "$label"
  expect_unnamed "$label"
done <<'ANSWERS'
EUSAGE, exit 7|7|npm error code EUSAGE\nnpm error\nnpm error Run a security audit\nnpm error\nnpm error Usage:\nnpm error npm audit [fix|signatures]
E404, exit 1|1|npm error code E404\nnpm error 404 Not Found - GET https://registry.npmjs.org/-/npm/v1/attestations/json5@2.2.3 - Not found
E401, exit 1|1|npm error code E401\nnpm error Unable to authenticate, your authentication token seems to be invalid.\nnpm error To correct this please try logging in again with:\nnpm error   npm login
EINTEGRITY, exit 1|1|npm error code EINTEGRITY\nnpm error sha512-9Qy4rJ2kR0Pd3bWm1Ea7Xc5Tn8Lf6Gh0Vs2Kz4Ou7Ij3Mp1Nq9Rb5Yw8Ct6Ax0Ze2Hd4Jk7Gl1Sv3Fu9Bo5Ri== integrity checksum failed when using sha512: wanted sha512-9Qy4rJ2kR0Pd3bWm1Ea7Xc5Tn8Lf6Gh0Vs2Kz4Ou7Ij3Mp1Nq9Rb5Yw8Ct6Ax0Ze2Hd4Jk7Gl1Sv3Fu9Bo5Ri== but got sha512-Lm3Zp8Qa1Wd6Xs0Ek4Rc7Vf2Tb9Yn5Ug1Hi8Oj3Kl6Mz0Nx4Pq7As2Dg5Fh9Jw1Ce6Bv3Rt8Iy0Ou4Sk7Gl2Ea== (24301 bytes)
ANSWERS

# The answers of item 49's cases: a clean run (the shape of case 1), a refused
# signature (case 2's first) and the 2026-12-07 answer, as npm printed it
# (the registry's "OK" body splits its reason line in two).
CLEAN='audited 830 packages in 2s\n\n830 packages have verified registry signatures\n\n212 packages have verified attestations\n\n'
INVALID='audited 830 packages in 2s\n\n829 packages have verified registry signatures\n\n212 packages have verified attestations\n\n1 package has an invalid registry signature:\n\n@smithy/core@3.41.1 (https://registry.npmjs.org/)\n\nSomeone might have tampered with this package since it was published on the registry!\n\n'
REASON_1207='invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1 reason: Unexpected token'
FETCH_1207="npm error code FETCH_ERROR\nnpm error errno FETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1 reason: Unexpected token 'O', \"OK\nnpm error \" is not valid JSON\n$LOG_LINE\n"

# 4: the 2026-12-07 answer (FETCH_ERROR, exit 1), then a clean run: the whole
#    check runs again, so npm is called twice, both times 'npm audit signatures'
#    in <dir>; one retry line names FETCH_ERROR, the rest (0s here), attempt 2
#    of 4 and npm's reason line, on one line (the registry's "OK" splits that
#    line in npm's own output; its second half appears once, in npm's output).
#    Exit 0, stdout ending with the clean run's report, the failed attempt's
#    lines kept, no ::error line.
L="2026-12-07 read failure, then clean"
fresh
answer 1 "" "$FETCH_1207"
answer 0 "$CLEAN"
run
expect_rc "$L" 0
expect_calls "$L" 2
expect_asked "$L"
expect_retries "$L" 1
expect_retry "$L" 1 FETCH_ERROR 0 2 "$REASON_1207"
expect_stdout_ends "$L" 2
expect_kept "$L" 1
[ "$(cat "$SB/stdout" "$SB/stderr" | grep -c 'is not valid JSON')" -eq 1 ] \
  && pass "$L: the retry line is one line, the second half of npm's reason only in npm's own output" \
  || fail "$L: 'is not valid JSON' is not printed exactly once" "stdout: $OUT" "stderr: $ERR"
! grep -q '^::error' "$SB/stdout" "$SB/stderr" && pass "$L: no ::error line" || fail "$L: an ::error line" "stdout: $OUT" "stderr: $ERR"

# 5: two read failures of different codes (E503, then ETIMEDOUT), then a clean
#    run: three calls, two retry lines, each naming its own code, attempt and
#    reason; exit 0, stdout ending with the clean report, both failed attempts'
#    lines kept.
L="E503, ETIMEDOUT, then clean"
fresh
answer 1 "" "npm error code E503\nnpm error 503 Service Unavailable - GET https://registry.npmjs.org/-/npm/v1/keys\n$LOG_LINE\n"
answer 1 "" "npm error code ETIMEDOUT\nnpm error errno ETIMEDOUT\nnpm error network request to https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 failed, reason: connect ETIMEDOUT 104.16.2.35:443\nnpm error network This is a problem related to network connectivity.\nnpm error network In most cases you are behind a proxy or have bad network settings.\n$LOG_LINE\n"
answer 0 "$CLEAN"
run
expect_rc "$L" 0
expect_calls "$L" 3
expect_asked "$L"
expect_retries "$L" 2
expect_retry "$L" 1 E503 0 2 "503 Service Unavailable - GET https://registry.npmjs.org/-/npm/v1/keys"
expect_retry "$L" 2 ETIMEDOUT 0 3 "request to https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 failed, reason: connect ETIMEDOUT 104.16.2.35:443"
expect_stdout_ends "$L" 3
expect_kept "$L" 1
expect_kept "$L" 2
expect_unnamed "$L"

# 6: a read failure, then a refused signature: the answer after a retry is
#    judged like a first answer, so the verdict exits 1 at once with its output
#    on stdout, after one retry line and no further attempt. A retry never
#    turns a refused signature into a pass (Req 7.5).
L="read failure, then a refused signature"
fresh
answer 1 "" "$FETCH_1207"
answer 1 "$INVALID"
run
expect_rc "$L" 1
expect_calls "$L" 2
expect_asked "$L"
expect_retries "$L" 1
expect_retry "$L" 1 FETCH_ERROR 0 2 "$REASON_1207"
expect_stdout_ends "$L" 2
expect_kept "$L" 1
expect_unnamed "$L"

# 7: each code of the list is retried, in the words npm prints for it (E500
#    and E504 for the E5xx family; ECONNREFUSED, EAI_AGAIN and ENOTFOUND carry
#    a syscall line before their reason), and the code line counts on stdout
#    too. Each: a read failure, then a clean run; exit 0, two calls, one retry
#    line naming the code, attempt 2 and npm's reason line. The codes that are
#    not retried are case 3's.
while IFS='|' read -r label code stream lines reason; do
  L="retried, $label"
  fresh
  if [ "$stream" = out ]; then answer 1 "$lines\n$LOG_LINE\n"; else answer 1 "" "$lines\n$LOG_LINE\n"; fi
  answer 0 "$CLEAN"
  run
  expect_rc "$L" 0
  expect_calls "$L" 2
  expect_asked "$L"
  expect_retries "$L" 1
  expect_retry "$L" 1 "$code" 0 2 "$reason"
  expect_stdout_ends "$L" 2
  expect_kept "$L" 1
  expect_unnamed "$L"
done <<'ANSWERS'
FETCH_ERROR|FETCH_ERROR|err|npm error code FETCH_ERROR\nnpm error errno FETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input|invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input
FETCH_ERROR on stdout|FETCH_ERROR|out|npm error code FETCH_ERROR\nnpm error errno FETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input|invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input
ETIMEDOUT|ETIMEDOUT|err|npm error code ETIMEDOUT\nnpm error errno ETIMEDOUT\nnpm error network request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: connect ETIMEDOUT 104.16.1.34:443\nnpm error network This is a problem related to network connectivity.|request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: connect ETIMEDOUT 104.16.1.34:443
ECONNRESET|ECONNRESET|err|npm error code ECONNRESET\nnpm error errno ECONNRESET\nnpm error network request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: read ECONNRESET\nnpm error network This is a problem related to network connectivity.|request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: read ECONNRESET
ECONNREFUSED|ECONNREFUSED|err|npm error code ECONNREFUSED\nnpm error syscall connect\nnpm error errno ECONNREFUSED\nnpm error FetchError: request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: connect ECONNREFUSED 104.16.3.35:443|request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: connect ECONNREFUSED 104.16.3.35:443
EAI_AGAIN|EAI_AGAIN|err|npm error code EAI_AGAIN\nnpm error syscall getaddrinfo\nnpm error errno EAI_AGAIN\nnpm error request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: getaddrinfo EAI_AGAIN registry.npmjs.org|request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: getaddrinfo EAI_AGAIN registry.npmjs.org
ENOTFOUND|ENOTFOUND|err|npm error code ENOTFOUND\nnpm error syscall getaddrinfo\nnpm error errno ENOTFOUND\nnpm error network request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: getaddrinfo ENOTFOUND registry.npmjs.org\nnpm error network This is a problem related to network connectivity.|request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: getaddrinfo ENOTFOUND registry.npmjs.org
E429|E429|err|npm error code E429\nnpm error 429 Too Many Requests - GET https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2|429 Too Many Requests - GET https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2
E500|E500|err|npm error code E500\nnpm error 500 Internal Server Error - GET https://registry.npmjs.org/-/npm/v1/keys|500 Internal Server Error - GET https://registry.npmjs.org/-/npm/v1/keys
E504|E504|err|npm error code E504\nnpm error 504 Gateway Time-out - GET https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1|504 Gateway Time-out - GET https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1
ANSWERS

# 8: the rests are the rule's (definition-lib.sh retry_rest): with
#    DHC_RETRY_RESTS "7 0 0" the first retry rests 7s, with "7 11 0" the second
#    rests 11s. Each retry line names its rest and attempt, and the sleep on
#    PATH records exactly those rests (nothing really waits).
while IFS='|' read -r label rests reads want; do
  L="rests, $label"
  fresh; slept_stub
  for _ in $(seq "$reads"); do answer 1 "" "$FETCH_1207"; done
  answer 0 "$CLEAN"
  RESTS="$rests" run
  expect_rc "$L" 0
  expect_calls "$L" $((reads + 1))
  expect_retries "$L" "$reads"
  i=0
  for rest in $want; do i=$((i + 1)); expect_retry "$L" "$i" FETCH_ERROR "$rest" $((i + 1)) ""; done
  SLEPT=$(paste -sd' ' "$SB/slept")
  [ "$SLEPT" = "$want" ] && pass "$L: rested $want, as DHC_RETRY_RESTS sets" \
    || fail "$L: rested '$SLEPT', want '$want'" "stderr: $ERR"
  expect_unnamed "$L"
done <<'ROWS'
DHC_RETRY_RESTS "7 0 0", one read failure|7 0 0|1|7
DHC_RETRY_RESTS "7 11 0", two read failures|7 11 0|2|7 11
ROWS

# The read failures of item 50's cases, one apart from the other so that each
# attempt's output is told apart in the log and the last attempt's code and
# reason are not an earlier one's: case 5's E503 and ETIMEDOUT, case 7's
# ECONNRESET, and the 2026-12-07 answer (FETCH_1207).
E503_KEYS="npm error code E503\nnpm error 503 Service Unavailable - GET https://registry.npmjs.org/-/npm/v1/keys\n$LOG_LINE\n"
ETIMEDOUT_ZOD="npm error code ETIMEDOUT\nnpm error errno ETIMEDOUT\nnpm error network request to https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 failed, reason: connect ETIMEDOUT 104.16.2.35:443\nnpm error network This is a problem related to network connectivity.\nnpm error network In most cases you are behind a proxy or have bad network settings.\n$LOG_LINE\n"
ECONNRESET_SEMVER="npm error code ECONNRESET\nnpm error errno ECONNRESET\nnpm error network request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: read ECONNRESET\nnpm error network This is a problem related to network connectivity.\n$LOG_LINE\n"
REASON_ECONNRESET='request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: read ECONNRESET'

# 9: still unread after the last attempt (item 50): every one of the four
#    attempts ("0 0 0") answers a registry read failure. npm is called four
#    times, three retry lines, what every attempt printed kept (the last one's
#    too), then exactly one line "::error::npm-audit-signatures: ..." as
#    stderr's last line, naming 4 attempts, the LAST attempt's code and reason
#    line, <dir> not judged and Req 7.5; exit 1. npm exits 1 in the first row
#    (the last attempt ECONNRESET, whose reason holds the code too) and 7 in
#    the second (the 2026-12-07 answer last): exit 1 both times, so the named
#    failure has one exit code.
while IFS='|' read -r label rc a1 a2 a3 a4 code reason; do
  L="unread in every attempt, $label"
  fresh
  for a in "$a1" "$a2" "$a3" "$a4"; do answer "$rc" "" "${!a}"; done
  run
  expect_rc "$L" 1
  expect_calls "$L" "$TOTAL"
  expect_asked "$L"
  expect_retries "$L" $((TOTAL - 1))
  for i in $(seq "$TOTAL"); do expect_kept "$L" "$i"; done
  expect_named "$L"
  expect_named_says "$L" "$TOTAL" "$code" "${!reason}" project
done <<'ROWS'
npm exit 1, ECONNRESET last|1|FETCH_1207|E503_KEYS|ETIMEDOUT_ZOD|ECONNRESET_SEMVER|ECONNRESET|REASON_ECONNRESET
npm exit 7, the 2026-12-07 answer last|7|E503_KEYS|ETIMEDOUT_ZOD|ECONNRESET_SEMVER|FETCH_1207|FETCH_ERROR|REASON_1207
ROWS

# 10: the number of attempts is the rule's: with DHC_RETRY_RESTS "0" (one
#     rest) npm is called twice, one retry line, and the named line says 2
#     attempts and names the last one's code and reason; exit 1.
L="unread, DHC_RETRY_RESTS \"0\", two attempts"
fresh
answer 1 "" "$ETIMEDOUT_ZOD"
answer 1 "" "$FETCH_1207"
RESTS="0" run
expect_rc "$L" 1
expect_calls "$L" 2
expect_asked "$L"
expect_retries "$L" 1
expect_kept "$L" 1
expect_kept "$L" 2
expect_named "$L"
expect_named_says "$L" 2 FETCH_ERROR "$REASON_1207" project

# 11: the last attempt answers, after three read failures: a clean run, a
#     refused signature, or a failure of npm's own code (EUSAGE, exit 7) is
#     returned as it is, exit 0 or npm's code, with no named line. The named
#     failure is only for a check that ended unread.
EUSAGE_7="npm error code EUSAGE\nnpm error\nnpm error Run a security audit\nnpm error\nnpm error Usage:\nnpm error npm audit [fix|signatures]\n$LOG_LINE\n"
while IFS='|' read -r label rc out err; do
  L="three read failures, then $label"
  fresh
  answer 1 "" "$FETCH_1207"
  answer 1 "" "$E503_KEYS"
  answer 1 "" "$ETIMEDOUT_ZOD"
  answer "$rc" "${out:+${!out}}" "${err:+${!err}}"
  run
  expect_rc "$L" "$rc"
  expect_calls "$L" "$TOTAL"
  expect_asked "$L"
  expect_retries "$L" $((TOTAL - 1))
  expect_stdout_ends "$L" "$TOTAL"
  expect_kept "$L" "$TOTAL"
  expect_unnamed "$L"
done <<'ROWS'
a clean run|0|CLEAN|
a refused signature|1|INVALID|
EUSAGE, exit 7|7||EUSAGE_7
ROWS

echo
if [ "$FAILURES" -eq 0 ]; then echo "all npm-audit-signatures tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
