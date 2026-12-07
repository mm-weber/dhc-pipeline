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
# (printf %q). Each call also writes one line to $STUB_DIR/caches, at the time
# of the call: 'none' when it names no --cache, else what the directory after
# --cache held then (its number of entries, 'absent' when it did not exist), a
# tab, that directory (its physical path when it existed). Every run has
# TMPDIR $SB/tmp. Call <n> plays answer <n>: $STUB_DIR/answers/<n>.out on stdout,
# <n>.err on stderr (npm writes its verdict to stdout, its "npm error" lines to
# stderr), exit code <n>.rc; the last answer every later call. Each 'answer'
# scripts one more call, so a case can script several in a row (a registry
# read failure, then a clean run). DHC_RETRY_RESTS is "0 0 0": nothing sleeps;
# a case that sets other rests (RESTS) puts a sleep on PATH that only records
# its rest in $STUB_DIR/slept.
#
# A registry read failure is retried (item 49, RED-179): when npm fails and its
# output, on either stream, carries "npm error code" FETCH_ERROR, ETIMEDOUT,
# ECONNRESET, ECONNREFUSED, EAI_AGAIN, ENOTFOUND, E429 or E5xx (E500 to E599),
# and since the review of PR I (finding 4, RED-184) ECONNECTIONTIMEOUT,
# EIDLETIMEOUT, ERESPONSETIMEOUT, ETRANSFERTIMEOUT, ERR_SOCKET_TIMEOUT,
# EAI_FAIL, EHOSTUNREACH, ENETUNREACH or E408, the script rests
# by the repository's one retry rule (definition-lib.sh retry_rest,
# DHC_RETRY_RESTS) and runs the whole check again. Each retry is one line on
# stderr, "npm-audit-signatures: retrying ... in <rest>s (attempt <n> of <total>)",
# naming the code apart from npm's reason line, which it also carries (the first
# "npm error" line after the code, errno and syscall lines, without npm's
# "npm error " prefix). What a failed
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
# verdict on the last attempt is returned as it is, and of npm's answers only
# a check that ended unread prints a line starting
# "::error::npm-audit-signatures:" (the usage error and a temporary directory
# that cannot be made print theirs, cases 17 and 18).
#
# A retry reads the registry afresh (item 49, "runs the whole check again";
# review of PR I, finding 1; RED-182): npm reads the registry's attestations
# through its cache (~/.npm/_cacache), so a bad answer the registry marked
# cacheable would answer every retry from that cache and never reach the
# registry again. The first attempt runs exactly `npm audit signatures`, on
# the cache npm ci filled; every later attempt runs `npm audit signatures
# --cache <dir>`, <dir> a directory of its own (no earlier attempt's) in the
# script's own temporary directory (under TMPDIR, so neither the project nor
# HOME), existing and empty when npm is called, and gone once the script has
# ended, after a pass, a verdict or the named failure.
#
# A verdict is never retried (item 48; review of PR I, finding 3; RED-183): a
# failed run whose stdout carries one of npm's verdict headlines, in npm 10's
# words (lib/utils/verify-signatures.js): "1 package has an invalid registry
# signature:", "<n> packages have invalid registry signatures:", "1 package
# has a missing registry signature but the registry is providing signing
# keys:", "<n> packages have missing registry signatures but the registry is
# providing signing keys:", "1 package has an invalid attestation:", "<n>
# packages have invalid attestations:", is a verdict whatever else the output
# holds, a registry read error code too: npm's exit code at once, one call, no
# retry line, no named line. And only the first "npm error code" line of npm's
# output decides: a code that is not in item 49's list followed by one that is
# (EINTEGRITYSIGNATURE, then FETCH_ERROR; E404, then E503) is not retried.
#
# The script's own lines start a line (items 49 and 50; review of PR I,
# finding 5; RED-185): GitHub shows a line as an error annotation only when it
# starts with "::error::", and npm's stderr need not end with a newline. When
# what an attempt wrote through to stderr does not end with one, exactly one
# newline comes before the retry line or the named line; when it does, nothing
# is added (no empty line before the script's line). Otherwise npm's output is
# passed through unchanged: stderr is, call by call, npm's stderr, that one
# newline where it had none, and the script's line for that call.
#
# The exit paths beside npm's answers, and a few survivors of the review's
# mutation run (review of PR I, finding 2; pins, test only): a usage error (no
# argument, two, a file, an empty string, a missing path) is exit 2 with a
# line on stderr starting "::error::npm-audit-signatures: usage" and no npm
# call; a temporary directory that cannot be made (TMPDIR naming no
# directory) is exit 1 with a line starting "::error::npm-audit-signatures:"
# naming it and TMPDIR, and no npm call; a directory that cannot be entered
# (mode 000; skipped by name where chmod does not stop cd, as for root) is
# exit 1 with no npm call. npm's exit 0 is a clean run even beside "npm error
# code FETCH_ERROR"; the total in a retry line is the rule's ("of 3" with
# DHC_RETRY_RESTS "0 0", "of 2" with "0"); a code counts only whole and only
# on a line that starts "npm error code " (FETCH_ERRORX, XFETCH_ERROR, E5000
# and an indented code line are no listed code); a reason is npm's text
# without its "npm error " prefix.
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
c=""; named=""; prev=""
for a in "$@"; do if [ "$prev" = --cache ]; then c=$a; named=1; fi; prev=$a; done
if [ -z "$named" ]; then printf 'none\t\n'
elif [ -d "$c" ]; then printf '%s\t%s\n' "$(ls -A -- "$c" | wc -l | tr -d ' ')" "$(cd -- "$c" && pwd -P)"
else printf 'absent\t%s\n' "$c"
fi >> "${STUB_DIR}/caches"
n=$(wc -l < "${STUB_DIR}/calls" | tr -d ' ')
if ! [ -f "${STUB_DIR}/answers/last" ]; then echo "npm stub: no answer scripted" >&2; exit 99; fi
[ -f "${STUB_DIR}/answers/${n}.rc" ] || n=$(cat "${STUB_DIR}/answers/last")
cat "${STUB_DIR}/answers/${n}.out"
cat "${STUB_DIR}/answers/${n}.err" >&2
exit "$(cat "${STUB_DIR}/answers/${n}.rc")"
STUB
  chmod +x "$SB/bin/npm"
  : > "$SB/calls"; : > "$SB/caches"; mkdir -p "$SB/tmp"
  PROJECT=$(cd "$SB/project" && pwd -P); TMPROOT=$(cd "$SB/tmp" && pwd -P)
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
  # RESTS, when set for one call (RESTS="7 0 0" run), is that run's DHC_RETRY_RESTS; TMPDIR is $SB/tmp, or
  # RUN_TMPDIR when set for one call
  [ $# -gt 0 ] || set -- project
  run_args "$@"
}
run_args() { # [args...]: the script with exactly these arguments, none when none are given (as run)
  (cd "$SB" && PATH="$SB/bin:$PATH" STUB_DIR="$SB" DHC_RETRY_RESTS="${RESTS:-0 0 0}" TMPDIR="${RUN_TMPDIR:-$SB/tmp}" \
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
expect_asked() { # label: every call is in the project; call 1 is exactly 'npm audit signatures' (the cache
  # npm ci filled), each later call exactly 'npm audit signatures --cache <dir>' (a cache of its own, RED-182)
  local bad then=""
  bad=$(awk -F'\t' -v d="$PROJECT" '$1 != d || (NR == 1 && $2 != "audit signatures") || (NR > 1 && $2 !~ /^audit signatures --cache [^ ]+$/)' "$SB/calls")
  [ "$(calls)" -gt 1 ] && then=", each retry 'npm audit signatures --cache <dir>'"
  [ -s "$SB/calls" ] && [ -z "$bad" ] && pass "$1: runs 'npm audit signatures' in $PROJECT$then" \
    || fail "$1: call 1 is not 'npm audit signatures', or a later call not 'npm audit signatures --cache <dir>', in $PROJECT" "npm calls (dir, arguments): $(cat "$SB/calls")"
}
cache_records() { cat "$SB/caches"; } # the cache at each call: "<entries|absent|none>\t<dir>"
expect_first_cache() { # label: call 1 names no --cache, so it reads the cache npm ci filled
  [ "$(head -n 1 "$SB/caches" | cut -f1)" = none ] && pass "$1: call 1 names no --cache (npm ci's cache)" \
    || fail "$1: call 1 names a --cache" "cache at each call (entries|absent|none, dir):" "$(cache_records)"
}
expect_caches_fresh() { # label: each call after the first named after --cache a directory that existed and
  # held no entry when npm was called
  local n bad; n=$(calls)
  bad=$(tail -n +2 "$SB/caches" | awk -F'\t' '$1 != "0"')
  [ "$n" -gt 1 ] && [ -z "$bad" ] \
    && pass "$1: each call after the first (2 to $n) named a --cache directory that existed and was empty when npm was called" \
    || fail "$1: not every call after the first named a --cache directory that existed and was empty when npm was called" "cache at each call (entries|absent|none, dir):" "$(cache_records)"
}
expect_caches_own() { # label: each call after the first named its own --cache directory, no earlier call's
  local n dirs; n=$(calls)
  dirs=$(tail -n +2 "$SB/caches" | awk -F'\t' '$1 != "none" { print $2 }')
  [ "$n" -gt 1 ] && [ "$(grep -c . <<<"$dirs")" -eq $((n - 1)) ] && [ "$(sort -u <<<"$dirs" | grep -c .)" -eq $((n - 1)) ] \
    && pass "$1: each call after the first (2 to $n) named a --cache directory of its own" \
    || fail "$1: not every call after the first (2 to $n) named a --cache directory of its own" "cache at each call (entries|absent|none, dir):" "$(cache_records)"
}
expect_caches_in_tmp() { # label: every --cache directory lies in the script's own temporary directory, one
  # directory the script made in TMPDIR, the same for every retry ($SB/tmp/<it>/...): not TMPDIR itself,
  # not the project, not HOME
  local n tops; n=$(calls)
  tops=$(awk -F'\t' -v t="$TMPROOT/" 'NR > 1 {
      r = ($1 ~ /^[0-9]+$/ && index($2, t) == 1) ? substr($2, length(t) + 1) : ""; p = index(r, "/")
      print (p > 1 && p < length(r)) ? substr(r, 1, p - 1) : "(outside)" }' "$SB/caches" | sort -u)
  [ "$n" -gt 1 ] && [ "$(grep -c . <<<"$tops")" -eq 1 ] && [ "$tops" != "(outside)" ] \
    && pass "$1: every --cache directory lies in the script's temporary directory $TMPROOT/$tops" \
    || fail "$1: not every --cache directory lies in one temporary directory of the script's, under $TMPROOT/<it>/" "cache at each call (entries|absent|none, dir):" "$(cache_records)"
}
expect_caches_gone() { # label: once the script has ended, no directory a call named after --cache exists
  local n dirs d left=""; n=$(calls)
  dirs=$(tail -n +2 "$SB/caches" | awk -F'\t' '$1 != "none" { print $2 }')
  while IFS= read -r d; do
    if [ -n "$d" ] && (cd "$PROJECT" && [ -e "$d" ]); then left+="$d "; fi
  done <<<"$dirs"
  [ "$n" -gt 1 ] && [ "$(grep -c . <<<"$dirs")" -eq $((n - 1)) ] && [ -z "$left" ] \
    && pass "$1: the --cache directories of the calls after the first (2 to $n) are gone once the script ended" \
    || fail "$1: not every call after the first (2 to $n) named a --cache directory, or one is left after the script ended" "left: ${left:-none}" "cache at each call (entries|absent|none, dir):" "$(cache_records)"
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
  # [, attempts in all: default $TOTAL]. The code must be named apart from the reason: npm's reason often holds it
  # too ("connect ETIMEDOUT"); and the reason is npm's text without its "npm error " prefix, so a line whose
  # reason is checked holds no "npm error "
  local line bare said="" asked="" total=${7:-$TOTAL}; line=$(retries | sed -n "${2}p"); bare=${line/"$6"/}
  if [ -n "$6" ]; then said=", with npm's reason, no 'npm error '"; asked=" with '$6' and no 'npm error '"; fi
  grep -qE "(^|[^A-Z0-9_])$3([^A-Z0-9_]|\$)" <<<"$bare" && grep -qF " in ${4}s" <<<"$line" \
    && grep -qF "(attempt $5 of $total)" <<<"$line" && grep -qF -- "$6" <<<"$line" \
    && { [ -z "$6" ] || [[ "$line" != *"npm error "* ]]; } \
    && pass "$1: retry line $2 names $3, the rest ${4}s and attempt $5 of $total$said" \
    || fail "$1: retry line $2 does not name $3, ' in ${4}s' and '(attempt $5 of $total)'$asked" "retry line $2: $line" "stderr: $ERR"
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
  # the code must be named apart from the reason, and the reason without npm's "npm error " prefix, as in a retry line
  local line bare; line=$(named | head -n 1); bare=${line/"$4"/}
  grep -qF "the registry could not be read in $2 attempts" <<<"$line" \
    && grep -qE "(^|[^A-Z0-9_])$3([^A-Z0-9_]|\$)" <<<"$bare" && grep -qF -- "$4" <<<"$line" && [[ "$line" != *"npm error "* ]] \
    && grep -qF "the signatures and attestations of $5 were not judged" <<<"$line" && grep -qF "Req 7.5" <<<"$line" \
    && pass "$1: the named line says the registry could not be read in $2 attempts, names $3 and npm's reason (no 'npm error '), $5 not judged, Req 7.5" \
    || fail "$1: the named line does not say 'the registry could not be read in $2 attempts', $3, '$4' (no 'npm error '), 'the signatures and attestations of $5 were not judged' and 'Req 7.5'" "named line: $line" "stderr: $ERR"
}
expect_err_through() { # label, calls: stderr is, call by call, npm's stderr of that call unchanged, one
  # newline when it does not end with one (none when it does), then the script's line for that call: the
  # nth retry line after call n before the last, the named line, if any, after the last (RED-185)
  local i e want="$SB/want.err"
  : > "$want"
  for i in $(seq "$2"); do
    e="$SB/answers/$i.err"
    cat "$e" >> "$want"
    if [ -s "$e" ] && [ -n "$(tail -c 1 "$e")" ]; then echo >> "$want"; fi
    if [ "$i" -lt "$2" ]; then retries | sed -n "${i}p"; else named; fi >> "$want"
  done
  cmp -s "$SB/stderr" "$want" \
    && pass "$1: stderr is npm's stderr of each call, a newline where it had none, then the script's line" \
    || fail "$1: stderr is not npm's stderr of each call, a newline where it had none, then the script's line at the start of a line" "want:" "$(shown "$want")" "got:" "$(shown "$SB/stderr")"
}
expect_no_blank_before() { # label: the script's own lines on stderr (retry lines, the named line) start a
  # line, and none has an empty line before it: nothing is added when npm's stderr ends with a newline
  local own bad
  own=$( { retries; named; } | grep -c .)
  bad=$(awk -v n="$NAMED" 'NR > 1 && prev == "" && (/^npm-audit-signatures: retrying/ || index($0, n) == 1) { print NR } { prev = $0 }' "$SB/stderr")
  [ "$own" -gt 0 ] && [ -z "$bad" ] && pass "$1: the script's lines start a line, none after an empty line" \
    || fail "$1: no line of the script's starts a line, or one has an empty line before it (line(s) ${bad:-none})" "stderr: $(shown "$SB/stderr")"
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
#    among the codes item 49 retries (case 7's), so it is a verdict too.
#    Each: npm's exit code, one call, the lines passed through, no retry line.
#    E401 (the registry refuses the credentials) and EINTEGRITY (a checksum
#    differs) are verdicts likewise. Since the review of PR I (finding 4,
#    RED-184) also: the registry's other answers E400, E403 and E409; E600 and
#    E50, beside the E5xx family (E500 to E599); and pacote's refusals of a
#    signature or an attestation (EINTEGRITYSIGNATURE, EATTESTATIONVERIFY,
#    EMISSINGSIGNATUREKEY, EEXPIREDSIGNATUREKEY, EATTESTATIONSUBJECT), each in
#    the words npm 10.8.2 prints for it (the HTTP rows measured through its
#    npm-registry-fetch against a local server, pacote's from lib/registry.js).
#    Since finding 2 of that review (pins, test only), the look-alikes of a
#    listed code: FETCH_ERRORX and XFETCH_ERROR (a listed code with a letter
#    after it, before it), E5000 (E5 and three digits, beside the E5xx
#    family), and FETCH_ERROR's code line indented, which is no "npm error
#    code" line at all.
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
E400, exit 1|1|npm error code E400\nnpm error 400 Bad Request - GET https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2
E403, exit 1|1|npm error code E403\nnpm error 403 403 Forbidden - GET https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2\nnpm error 403 In most cases, you or one of your dependencies are requesting\nnpm error 403 a package version that is forbidden by your security policy, or\nnpm error 403 on a server you do not have access to.
E409, exit 1|1|npm error code E409\nnpm error 409 Conflict - GET https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2
E600, beside the E5xx family, exit 1|1|npm error code E600\nnpm error 600 undefined - GET https://registry.npmjs.org/-/npm/v1/keys
E50, beside the E5xx family, exit 1|1|npm error code E50\nnpm error 50 undefined - GET https://registry.npmjs.org/-/npm/v1/keys
EINTEGRITYSIGNATURE, exit 1|1|npm error code EINTEGRITYSIGNATURE\nnpm error @smithy/core@3.41.1 has an invalid registry signature with keyid: SHA256:jl3bwswu80PjjokCgh0o2w5c2U4LhQAE57gj9cz1kzA and signature: MEUCIQDm2Vj0kq7Ry5fWbZc3Xn1Lt8Hs4Pa6Ge2Ow9Ui5Kd0AIgT3nYb7Rx1Qw5Ej8Zp2Mc6Vf0Lk4Hs9Ga3Do7Iu1Nr8=
EATTESTATIONVERIFY, exit 1|1|npm error code EATTESTATIONVERIFY\nnpm error @smithy/core@3.41.1 failed to verify attestation: signature verification failed
EMISSINGSIGNATUREKEY, exit 1|1|npm error code EMISSINGSIGNATUREKEY\nnpm error @smithy/core@3.41.1 has a registry signature with keyid: SHA256:q8Fy2bJ0Tw4Zk6Nm1Pd9Rs3Vx5Ce7Hg2Lj4Oa6Ub8Iy but no corresponding public key can be found
EEXPIREDSIGNATUREKEY, exit 1|1|npm error code EEXPIREDSIGNATUREKEY\nnpm error @smithy/core@3.41.1 has a registry signature with keyid: SHA256:jl3bwswu80PjjokCgh0o2w5c2U4LhQAE57gj9cz1kzA but the corresponding public key has expired 2025-01-29T00:00:00.000Z
EATTESTATIONSUBJECT, exit 1|1|npm error code EATTESTATIONSUBJECT\nnpm error @smithy/core@3.41.1 package name and version (PURL): pkg:npm/%40smithy/core@3.41.1 doesn't match what was signed: pkg:npm/%40smithy/core@3.41.0
FETCH_ERRORX, a listed code with a letter after it, exit 1|1|npm error code FETCH_ERRORX\nnpm error errno FETCH_ERRORX\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input
XFETCH_ERROR, a listed code with a letter before it, exit 1|1|npm error code XFETCH_ERROR\nnpm error errno XFETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input
E5000, beside the E5xx family, exit 1|1|npm error code E5000\nnpm error 5000 undefined - GET https://registry.npmjs.org/-/npm/v1/keys
FETCH_ERROR on an indented code line, exit 1|1|  npm error code FETCH_ERROR\nnpm error errno FETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input
ANSWERS

# The answers of item 49's cases: a clean run (the shape of case 1), a refused
# signature (case 2's first) and the 2026-12-07 answer, as npm printed it
# (the registry's "OK" body splits its reason line in two).
CLEAN='audited 830 packages in 2s\n\n830 packages have verified registry signatures\n\n212 packages have verified attestations\n\n'
INVALID='audited 830 packages in 2s\n\n829 packages have verified registry signatures\n\n212 packages have verified attestations\n\n1 package has an invalid registry signature:\n\n@smithy/core@3.41.1 (https://registry.npmjs.org/)\n\nSomeone might have tampered with this package since it was published on the registry!\n\n'
REASON_1207='invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1 reason: Unexpected token'
FETCH_1207="npm error code FETCH_ERROR\nnpm error errno FETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1 reason: Unexpected token 'O', \"OK\nnpm error \" is not valid JSON\n$LOG_LINE\n"

# 4: the 2026-12-07 answer (FETCH_ERROR, exit 1), then a clean run: the whole
#    check runs again, so npm is called twice in <dir>, 'npm audit signatures'
#    and then with a cache of its own (case 12); one retry line names FETCH_ERROR, the rest (0s here), attempt 2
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

# 7: each code of the list is retried, in the words npm prints for it (E500,
#    E504, E520 and E599 for the E5xx family, the whole of E500 to E599: a
#    proxy's 520 to 524 are the 5xx most likely in front of the registry, and a
#    status without a reason phrase prints "undefined"; ECONNREFUSED,
#    EAI_AGAIN, ENOTFOUND, EAI_FAIL and ENETUNREACH carry a syscall line before
#    their reason), and the code line counts on stdout too. Since the review of
#    PR I (finding 4, RED-184) the list also holds the timeouts npm 10's own
#    fetch layer retries (make-fetch-happen lib/remote.js RETRY_ERRORS,
#    @npmcli/agent: ECONNECTIONTIMEOUT, EIDLETIMEOUT, ERESPONSETIMEOUT,
#    ETRANSFERTIMEOUT), the codes npm's error messages group with ECONNRESET
#    and ETIMEDOUT (lib/utils/error-message.js: ERR_SOCKET_TIMEOUT, EAI_FAIL),
#    the network not reaching the host (EHOSTUNREACH, at the Sigstore key
#    server npm reads before the registry; ENETUNREACH) and the registry's
#    request timeout (E408). Each: a read failure, then a clean run; exit 0, two
#    calls, one retry line naming the code, attempt 2 and npm's reason line.
#    The codes that are not retried are case 3's, and npm 9's wording case 15's.
#    And a code line counts only at the start of a line (finding 2, a pin): an
#    indented "npm error code E404" before FETCH_ERROR's code line is no code
#    line, so FETCH_ERROR is the first code, and it is retried.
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
ECONNECTIONTIMEOUT|ECONNECTIONTIMEOUT|err|npm error code ECONNECTIONTIMEOUT\nnpm error errno ECONNECTIONTIMEOUT\nnpm error request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: Timeout connecting to host `registry.npmjs.org:443`|request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: Timeout connecting to host `registry.npmjs.org:443`
EIDLETIMEOUT|EIDLETIMEOUT|err|npm error code EIDLETIMEOUT\nnpm error errno EIDLETIMEOUT\nnpm error request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: Idle timeout reached for host `registry.npmjs.org:443`|request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: Idle timeout reached for host `registry.npmjs.org:443`
ERESPONSETIMEOUT|ERESPONSETIMEOUT|err|npm error code ERESPONSETIMEOUT\nnpm error errno ERESPONSETIMEOUT\nnpm error request to https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 failed, reason: Response timeout connecting to host `registry.npmjs.org`|request to https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 failed, reason: Response timeout connecting to host `registry.npmjs.org`
ETRANSFERTIMEOUT|ETRANSFERTIMEOUT|err|npm error code ETRANSFERTIMEOUT\nnpm error errno ETRANSFERTIMEOUT\nnpm error Invalid response body while trying to fetch https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1: Transfer timeout for `registry.npmjs.org`|Invalid response body while trying to fetch https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1: Transfer timeout for `registry.npmjs.org`
ERR_SOCKET_TIMEOUT|ERR_SOCKET_TIMEOUT|err|npm error code ERR_SOCKET_TIMEOUT\nnpm error errno ERR_SOCKET_TIMEOUT\nnpm error network request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: Socket timeout\nnpm error network This is a problem related to network connectivity.|request to https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2 failed, reason: Socket timeout
EAI_FAIL|EAI_FAIL|err|npm error code EAI_FAIL\nnpm error syscall getaddrinfo\nnpm error errno EAI_FAIL\nnpm error network request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: getaddrinfo EAI_FAIL registry.npmjs.org\nnpm error network This is a problem related to network connectivity.|request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: getaddrinfo EAI_FAIL registry.npmjs.org
EHOSTUNREACH, the Sigstore key server|EHOSTUNREACH|err|npm error code EHOSTUNREACH\nnpm error errno EHOSTUNREACH\nnpm error request to https://tuf-repo-cdn.sigstore.dev/timestamp.json failed, reason: |request to https://tuf-repo-cdn.sigstore.dev/timestamp.json failed
ENETUNREACH|ENETUNREACH|err|npm error code ENETUNREACH\nnpm error syscall connect\nnpm error errno ENETUNREACH\nnpm error request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: connect ENETUNREACH 2606:4700::6810:b22:443 - Local (:::0)|request to https://registry.npmjs.org/-/npm/v1/keys failed, reason: connect ENETUNREACH 2606:4700::6810:b22:443 - Local (:::0)
E408|E408|err|npm error code E408\nnpm error 408 Request Timeout - GET https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2|408 Request Timeout - GET https://registry.npmjs.org/-/npm/v1/attestations/semver@7.7.2
E520|E520|err|npm error code E520\nnpm error 520 Origin Error - GET https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76|520 Origin Error - GET https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76
E599|E599|err|npm error code E599\nnpm error 599 undefined - GET https://registry.npmjs.org/-/npm/v1/keys|599 undefined - GET https://registry.npmjs.org/-/npm/v1/keys
FETCH_ERROR after an indented code line (E404)|FETCH_ERROR|err|  npm error code E404\nnpm error code FETCH_ERROR\nnpm error errno FETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input|invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input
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

# 12: a retry reads the registry afresh (item 49, "runs the whole check again";
#     review of PR I, finding 1; RED-182). The reviewer measured npm against a
#     server answering 200 "OK" with cache-control: public, max-age=300: three
#     fetches, one server hit, FETCH_ERROR three times, so a retry on npm's
#     cache never reaches the registry again. Call 1 is exactly 'npm audit
#     signatures' (npm ci's cache); every later call is 'npm audit signatures
#     --cache <dir>', <dir> existing and empty when npm is called, not an
#     earlier call's, in the script's own temporary directory, and gone once
#     the script has ended: after a pass, a verdict or the named failure. Rows:
#     the read failures (the 2026-12-07 answer) before the last answer ('all':
#     every attempt the rule allows), the last answer (empty: none, the check
#     ends unread), the exit code (of that answer, and of the script).
while IFS='|' read -r label reads last rc; do
  L="afresh, $label"
  fresh
  [ "$reads" = all ] && reads=$TOTAL
  for _ in $(seq "$reads"); do answer 1 "" "$FETCH_1207"; done
  n=$reads; [ -z "$last" ] || { answer "$rc" "${!last}"; n=$((reads + 1)); }
  run
  expect_rc "$L" "$rc"
  expect_calls "$L" "$n"
  expect_asked "$L"
  expect_first_cache "$L"
  expect_caches_fresh "$L"
  expect_caches_own "$L"
  expect_caches_in_tmp "$L"
  expect_caches_gone "$L"
  if [ -z "$last" ]; then expect_named "$L"; else expect_unnamed "$L"; fi
done <<'ROWS'
a read failure, then a clean run|1|CLEAN|0
three read failures, then a clean run|3|CLEAN|0
a read failure, then a refused signature|1|INVALID|1
unread in every attempt|all||1
ROWS

# 12, a clean first run: one call, exactly 'npm audit signatures', no --cache.
L="afresh, a clean first run"
fresh
answer 0 "$CLEAN"
run
expect_rc "$L" 0
expect_calls "$L" 1
expect_asked "$L"
expect_first_cache "$L"
expect_no_retry "$L"

# 13: a verdict is never retried, whatever else the output holds (item 48;
#     review of PR I, finding 3; RED-183). npm's verdict on stdout under one
#     of its headlines, in npm 10's words (lib/utils/verify-signatures.js),
#     each in its singular and its plural form, beside the 2026-12-07 read
#     error on stderr (npm error code FETCH_ERROR), exit 1; a clean run is
#     scripted as the second answer, so a retry would turn the run green.
#     Each: npm's exit 1 at once, one call, the verdict on stdout unchanged,
#     npm's error lines passed through, no retry line, no named line.
while IFS='|' read -r label verdict; do
  L="verdict beside FETCH_ERROR, $label"
  fresh
  answer 1 "$verdict" "$FETCH_1207"
  answer 0 "$CLEAN"
  run
  expect_rc "$L" 1
  expect_calls "$L" 1
  expect_asked "$L"
  expect_stdout "$L"
  expect_carried "$L"
  expect_no_retry "$L"
  expect_unnamed "$L"
done <<'ANSWERS'
an invalid registry signature, 1 package|audited 830 packages in 2s\n\n829 packages have verified registry signatures\n\n212 packages have verified attestations\n\n1 package has an invalid registry signature:\n\n@smithy/core@3.41.1 (https://registry.npmjs.org/)\n\nSomeone might have tampered with this package since it was published on the registry!\n\n
invalid registry signatures, 2 packages|audited 830 packages in 2s\n\n828 packages have verified registry signatures\n\n212 packages have verified attestations\n\n2 packages have invalid registry signatures:\n\n@smithy/core@3.41.1 (https://registry.npmjs.org/)\nsemver@7.7.2 (https://registry.npmjs.org/)\n\nSomeone might have tampered with these packages since they were published on the registry!\n\n
a missing registry signature, 1 package|audited 830 packages in 2s\n\n829 packages have verified registry signatures\n\n212 packages have verified attestations\n\n1 package has a missing registry signature but the registry is providing signing keys:\n\nzod@3.25.76 (https://registry.npmjs.org/)\n
missing registry signatures, 2 packages|audited 830 packages in 2s\n\n828 packages have verified registry signatures\n\n212 packages have verified attestations\n\n2 packages have missing registry signatures but the registry is providing signing keys:\n\nsemver@7.7.2 (https://registry.npmjs.org/)\nzod@3.25.76 (https://registry.npmjs.org/)\n
an invalid attestation, 1 package|audited 830 packages in 2s\n\n829 packages have verified registry signatures\n\n211 packages have verified attestations\n\n1 package has an invalid attestation:\n\n@smithy/core@3.41.1 (https://registry.npmjs.org/)\n\nSomeone might have tampered with this package since it was published on the registry!\n\n
invalid attestations, 2 packages|audited 830 packages in 2s\n\n828 packages have verified registry signatures\n\n210 packages have verified attestations\n\n2 packages have invalid attestations:\n\n@smithy/core@3.41.1 (https://registry.npmjs.org/)\nzod@3.25.76 (https://registry.npmjs.org/)\n\nSomeone might have tampered with these packages since they were published on the registry!\n\n
ANSWERS

# 14: only the first "npm error code" line of npm's output decides (item 48;
#     review of PR I, finding 3; RED-183): a code that is not in item 49's
#     list, followed by one that is, is not retried. Rows: EINTEGRITYSIGNATURE
#     (pacote's refused registry signature, in its own words) then
#     FETCH_ERROR; E404 then E503. A clean run is scripted second, as in 13.
#     Each: npm's exit 1 at once, one call, the lines passed through, no retry
#     line, no named line.
while IFS='|' read -r label lines; do
  L="first code line decides, $label"
  fresh
  answer 1 "" "$lines\n$LOG_LINE\n"
  answer 0 "$CLEAN"
  run
  expect_rc "$L" 1
  expect_calls "$L" 1
  expect_asked "$L"
  expect_carried "$L"
  expect_no_retry "$L"
  expect_unnamed "$L"
done <<'ANSWERS'
EINTEGRITYSIGNATURE, then FETCH_ERROR|npm error code EINTEGRITYSIGNATURE\nnpm error @smithy/core@3.41.1 has an invalid registry signature with keyid: SHA256:jl3bwswu80PjjokCgh0o2w5c2U4LhQAE57gj9cz1kzA and signature: MEUCIQDm2Vj0kq7Ry5fWbZc3Xn1Lt8Hs4Pa6Ge2Ow9Ui5Kd0AIgT3nYb7Rx1Qw5Ej8Zp2Mc6Vf0Lk4Hs9Ga3Do7Iu1Nr8=\nnpm error code FETCH_ERROR\nnpm error errno FETCH_ERROR\nnpm error invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/zod@3.25.76 reason: Unexpected end of JSON input
E404, then E503|npm error code E404\nnpm error 404 Not Found - GET https://registry.npmjs.org/-/npm/v1/attestations/json5@2.2.3 - Not found\nnpm error code E503\nnpm error 503 Service Unavailable - GET https://registry.npmjs.org/-/npm/v1/keys
ANSWERS

# 15: npm 9's wording is not read as a code (item 49; review of PR I, finding
#     4; RED-184): npm 10, the runner's npm on 2026-12-07, writes "npm error
#     code FETCH_ERROR", and npm 9 and earlier wrote "npm ERR! code
#     FETCH_ERROR"; the script reads npm 10's words only. The 2026-12-07 answer
#     in npm 9's words (its JSON reason in Node 18's words), then a clean run.
#     A guard that this is deliberate: npm's exit 1 at once, one call, the
#     lines passed through, no retry line, no named line.
FETCH_1207_NPM9='npm ERR! code FETCH_ERROR\nnpm ERR! errno FETCH_ERROR\nnpm ERR! invalid json response body at https://registry.npmjs.org/-/npm/v1/attestations/@smithy%2fcore@3.41.1 reason: Unexpected token O in JSON at position 0\n\nnpm ERR! A complete log of this run can be found in: /home/runner/.npm/_logs/2026-12-07T13_21_44_621Z-debug-0.log\n'
L="npm 9 wording (npm ERR! code FETCH_ERROR), not read as a code"
fresh
answer 1 "" "$FETCH_1207_NPM9"
answer 0 "$CLEAN"
run
expect_rc "$L" 1
expect_calls "$L" 1
expect_asked "$L"
expect_carried "$L"
expect_no_retry "$L"
expect_unnamed "$L"

# 16: the script's own lines start a line (items 49 and 50; review of PR I,
#     finding 5; RED-185). npm's stderr need not end with a newline, and
#     GitHub shows a line as an error annotation only when it starts with
#     "::error::": glued to npm's last line, as in "...-debug-0.log::error::
#     npm-audit-signatures: ...", the named failure is no annotation, and the
#     retry line is glued the same way. DHC_RETRY_RESTS "0": two attempts. Rows: case
#     10's answers (ETIMEDOUT_ZOD, then FETCH_1207) and the 2026-12-07 answer
#     with the last newline cut (*_NO_NL); the second answer (stdout, stderr,
#     npm's exit code, the script's too). Each: one retry line and, when the
#     check ends unread, one named line, each at the start of a line; stderr
#     is npm's stderr of each call, one newline where it had none, then the
#     script's line. The last row is the guard: npm's stderr ends with a
#     newline, nothing is added, no empty line before the script's lines.
ETIMEDOUT_ZOD_NO_NL="${ETIMEDOUT_ZOD%\\n}"
FETCH_1207_NO_NL="${FETCH_1207%\\n}"
while IFS='|' read -r label err1 out2 err2 rc; do
  L="own lines start a line, $label"
  fresh
  answer 1 "" "${!err1}"
  answer "$rc" "${out2:+${!out2}}" "${err2:+${!err2}}"
  RESTS="0" run
  expect_rc "$L" "$rc"
  expect_calls "$L" 2
  expect_retries "$L" 1
  if [ "$rc" -eq 0 ]; then expect_unnamed "$L"; else expect_named "$L"; fi
  expect_err_through "$L" 2
  expect_no_blank_before "$L"
done <<'ROWS'
no final newline, unread in two attempts|ETIMEDOUT_ZOD_NO_NL||FETCH_1207_NO_NL|1
no final newline, then a clean run|FETCH_1207_NO_NL|CLEAN||0
final newline, unread in two attempts (guard)|ETIMEDOUT_ZOD||FETCH_1207|1
ROWS

# 17: a usage error (review of PR I, finding 2; a pin, test only): not exactly
#     one argument, or one that is not a directory, is exit 2 with a line on
#     stderr starting "::error::npm-audit-signatures: usage", and npm is not
#     called. A clean run is scripted, so a call of npm would pass the run.
#     Rows: no argument; two arguments, both the project; a file; an empty
#     string (cd reads "" as no move at all); a path that does not exist.
usage_case() { # label, arguments...
  local L="usage, $1"; shift
  fresh; : > "$SB/file"; answer 0 "$CLEAN"
  run_args "$@"
  expect_rc "$L" 2
  expect_calls "$L" 0
  grep -q "^$NAMED usage" "$SB/stderr" && pass "$L: a line on stderr starts '$NAMED usage'" \
    || fail "$L: no line on stderr starts '$NAMED usage'" "stdout: $OUT" "stderr: $ERR"
}
usage_case "no argument"
usage_case "two arguments" project project
usage_case "a file" file
usage_case "an empty string" ""
usage_case "a missing path" no-such-dir

# 18: no temporary directory can be made (finding 2; a pin): TMPDIR names a
#     path that does not exist, so mktemp fails. Exit 1, a line on stderr
#     starting "::error::npm-audit-signatures:" that names the temporary
#     directory and that TMPDIR, and npm is not called (a clean run is
#     scripted, as in 17).
L="no temporary directory, TMPDIR does not exist"
fresh; answer 0 "$CLEAN"
GONE="$SB/no-such-tmp"
RUN_TMPDIR="$GONE" run
expect_rc "$L" 1
expect_calls "$L" 0
named | grep -F 'temporary directory' | grep -qF "$GONE" \
  && pass "$L: a $NAMED line names the temporary directory and TMPDIR $GONE" \
  || fail "$L: no line on stderr starts '$NAMED' and names the temporary directory and TMPDIR $GONE" "stderr: $ERR"

# 19: a directory that cannot be entered (finding 2; a pin): mode 000, so cd
#     fails under set -e. Exit 1, and npm is not called (a clean run is
#     scripted, so a call, in any directory, would pass the run). Skipped, by
#     name, when chmod does not stop this user's cd (root).
L="a directory that cannot be entered (mode 000)"
fresh; answer 0 "$CLEAN"
mkdir "$SB/locked"; chmod 000 "$SB/locked"
if (cd "$SB/locked") 2>/dev/null; then
  echo "skip $L: skipped, this user enters a mode-000 directory (root), so chmod does not stop cd"
else
  run locked
  expect_rc "$L" 1
  expect_calls "$L" 0
fi
chmod 755 "$SB/locked"

# 20: npm's exit 0 is a clean run, whatever its output carries (item 48;
#     finding 2; a pin): npm exits 0 with its clean report on stdout and the
#     2026-12-07 lines on stderr ("npm error code FETCH_ERROR"). A refused
#     signature is scripted second, so a retry would fail the run. Exit 0,
#     one call, npm's report on stdout unchanged, its error lines passed
#     through, no retry line, no named line.
L="npm exit 0 beside npm error code FETCH_ERROR"
fresh
answer 0 "$CLEAN" "$FETCH_1207"
answer 1 "$INVALID"
run
expect_rc "$L" 0
expect_calls "$L" 1
expect_asked "$L"
expect_stdout "$L"
expect_carried "$L"
expect_no_retry "$L"
expect_unnamed "$L"

# 21: the total in a retry line is the rule's (retry_total; finding 2; a pin):
#     with DHC_RETRY_RESTS "0 0" the retry lines say "of 3", with "0" "of 2".
#     Rows: the rests, the read failures (the 2026-12-07 answer) before a
#     clean run, the attempts in all. Each: exit 0, a call per attempt, one
#     retry line per read failure naming FETCH_ERROR, attempt n of that total
#     and npm's reason line.
while IFS='|' read -r label rests reads total; do
  L="attempt total, $label"
  fresh
  for _ in $(seq "$reads"); do answer 1 "" "$FETCH_1207"; done
  answer 0 "$CLEAN"
  RESTS="$rests" run
  expect_rc "$L" 0
  expect_calls "$L" $((reads + 1))
  expect_retries "$L" "$reads"
  for i in $(seq "$reads"); do expect_retry "$L" "$i" FETCH_ERROR 0 $((i + 1)) "$REASON_1207" "$total"; done
  expect_unnamed "$L"
done <<'ROWS'
DHC_RETRY_RESTS "0 0", two read failures|0 0|2|3
DHC_RETRY_RESTS "0", one read failure|0|1|2
ROWS

echo
if [ "$FAILURES" -eq 0 ]; then echo "all npm-audit-signatures tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
