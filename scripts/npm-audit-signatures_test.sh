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
# read failure, then a clean run). DHC_RETRY_RESTS is "0 0 0": nothing sleeps.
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
run() { # [dir]; default 'project', named from the sandbox as validate names test/renovate from the root
  [ $# -gt 0 ] || set -- project
  (cd "$SB" && PATH="$SB/bin:$PATH" STUB_DIR="$SB" DHC_RETRY_RESTS="0 0 0" \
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
while IFS='|' read -r label rc lines; do
  fresh
  answer "$rc" "" "$lines\n$LOG_LINE\n"
  run
  expect_rc "$label" "$rc"
  expect_calls "$label" 1
  expect_asked "$label"
  expect_carried "$label"
  expect_no_retry "$label"
done <<'ANSWERS'
EUSAGE, exit 7|7|npm error code EUSAGE\nnpm error\nnpm error Run a security audit\nnpm error\nnpm error Usage:\nnpm error npm audit [fix|signatures]
E404, exit 1|1|npm error code E404\nnpm error 404 Not Found - GET https://registry.npmjs.org/-/npm/v1/attestations/json5@2.2.3 - Not found
ANSWERS

echo
if [ "$FAILURES" -eq 0 ]; then echo "all npm-audit-signatures tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
