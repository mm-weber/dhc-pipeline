#!/usr/bin/env bash
# Tests for scripts/status-issue.sh: the rescan's lookup of the one open
# "Catalogue status" issue (finding F4). The issue counts only when its body
# carries the marker <!-- catalogue-status -->; the lookup prints its number
# and writes its body to the file it is given.
#
# gh is stubbed on PATH. The stub prints its canned JSON
# ($STUB_DIR/issues.json), through real jq when it is given --jq, the way gh
# does. Every call is logged to $STUB_ARGV, one line per call.
# shellcheck disable=SC2015  # `test && pass || fail`: pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
STATUS="$HERE/status-issue.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin"
  cat > "$SB/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "${STUB_ARGV}"
n=$(wc -l < "${STUB_ARGV}")
# The first STUB_GH_FAIL_FIRST calls fail the way a GitHub blip does, then gh
# answers. Line <n> of STUB_GH_ERRORS, when that file is set, is call <n>'s
# error line. Inert unless STUB_GH_FAIL_FIRST is set. STUB_GH_ERROR_TEXT, when
# set, is every failing call's whole stderr, printed as it stands (it may hold
# several lines); inert unless set.
if [ -n "${STUB_GH_FAIL_FIRST:-}" ] && [ "$n" -le "$STUB_GH_FAIL_FIRST" ]; then
  if [ -n "${STUB_GH_ERROR_TEXT:-}" ]; then printf '%s\n' "$STUB_GH_ERROR_TEXT" >&2; exit 1; fi
  msg=""
  [ -n "${STUB_GH_ERRORS:-}" ] && msg=$(sed -n "${n}p" "$STUB_GH_ERRORS")
  echo "${msg:-HTTP 502: Bad Gateway}" >&2
  exit 1
fi
# File <n> of the directory STUB_GH_ANSWERS, when it exists, is call <n>'s
# answer, printed as it stands with exit 0: an answer gh gave that is not the
# issue list. Inert unless STUB_GH_ANSWERS is set.
if [ -n "${STUB_GH_ANSWERS:-}" ] && [ -e "$STUB_GH_ANSWERS/$n" ]; then
  cat "$STUB_GH_ANSWERS/$n"
  exit 0
fi
# A 'gh api' call is answered from the same canned file as any other call:
# issues.json may hold several JSON documents, one array per page, the way
# 'gh api --paginate' prints them one after the other; jq prints (or filters,
# with --jq) each document in turn. One document, as every case before 11
# writes it, is answered as before.
expr="."
while [ $# -gt 0 ]; do case "$1" in --jq|-q) expr="$2"; shift ;; esac; shift; done
jq -c "$expr" "${STUB_DIR}/issues.json"
STUB
  chmod +x "$SB/bin/gh"
  : > "$SB/argv"
  BODY="$SB/body"
}
issue() { # <number> <body> -> one issue as gh issue list --json number,body returns it
  jq -n --argjson n "$1" --arg b "$2" '{number: $n, body: $b}'
}
run() { # [body-file]; the caller's prefix assignments (STUB_GH_*) reach the stub
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" DHC_RETRY_RESTS="0 0" \
    "$STATUS" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
calls() { wc -l < "$SB/argv" | tr -d ' '; }

# 1: of two open issues answering the search, the one whose body carries the
#    marker is the status issue: its number on stdout, its body in the file,
#    gh asked once. The other, listed first, only quotes the title.
fresh
MARKED=$'<!-- catalogue-status -->\n## Catalogue status\n\n| image | clock |\n|---|---|\n| grafana | 2026-11-01 |'
{ issue 7 $'The "Catalogue status" issue shows a wrong clock for grafana.'
  issue 12 "$MARKED"; } | jq -s . > "$SB/issues.json"
run "$BODY"
[ "$RC" -eq 0 ] && pass "one marked issue of two: exit 0" || fail "one marked issue of two: rc=$RC, want 0" "$ERR"
[ "$OUT" = "12" ] && pass "one marked issue of two: stdout is the marked issue's number" \
  || fail "one marked issue of two: stdout is not the marked issue's number" "want: 12" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] && pass "one marked issue of two: the body file holds the marked issue's body" \
  || fail "one marked issue of two: the body file does not hold the marked issue's body" "want: $MARKED" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 1 ] && pass "one marked issue of two: gh called once" || fail "one marked issue of two: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"

# 2: no issue answering the search carries the marker (the answers only quote
#    the title), or the search answers with no issue at all: there is no status
#    issue yet. Nothing on stdout, the body file exists and is empty, exit 0.
fresh
{ issue 7 $'The "Catalogue status" issue shows a wrong clock for grafana.'
  issue 9 $'Rename "Catalogue status" to something shorter?'; } | jq -s . > "$SB/issues.json"
run "$BODY"
[ "$RC" -eq 0 ] && pass "unmarked issues only: exit 0" || fail "unmarked issues only: rc=$RC, want 0" "$ERR"
[ -z "$OUT" ] && pass "unmarked issues only: nothing on stdout" \
  || fail "unmarked issues only: something on stdout" "want: (nothing)" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ ! -s "$BODY" ] && pass "unmarked issues only: the body file exists and is empty" \
  || fail "unmarked issues only: the body file is missing or not empty" "want: an empty file" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 1 ] && pass "unmarked issues only: gh called once" || fail "unmarked issues only: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"

fresh
echo '[]' > "$SB/issues.json"
run "$BODY"
[ "$RC" -eq 0 ] && pass "empty answer: exit 0" || fail "empty answer: rc=$RC, want 0" "$ERR"
[ -z "$OUT" ] && pass "empty answer: nothing on stdout" \
  || fail "empty answer: something on stdout" "want: (nothing)" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ ! -s "$BODY" ] && pass "empty answer: the body file exists and is empty" \
  || fail "empty answer: the body file is missing or not empty" "want: an empty file" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 1 ] && pass "empty answer: gh called once" || fail "empty answer: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"

# 3: two open issues carry the marker (a third only quotes the title): the
#    lookup cannot say which one holds the clock history, so it fails by name
#    instead of picking the first. Exit 1, one ::error::status-issue: line on
#    stderr naming every marked issue as #N, nothing on stdout, the body file
#    not written. gh is asked once: asking again returns the same list.
fresh
{ issue 7 $'The "Catalogue status" issue shows a wrong clock for grafana.'
  issue 12 "$MARKED"
  issue 15 $'<!-- catalogue-status -->\n## Catalogue status\n\n| image | clock |\n|---|---|\n| grafana | 2026-11-29 |'; } | jq -s . > "$SB/issues.json"
run "$BODY"
ERRLINES=$(grep -c '^::error::status-issue: ' <<<"$ERR")
ERRLINE=$(grep '^::error::status-issue: ' <<<"$ERR")
[ "$RC" -eq 1 ] && pass "two marked issues: exit 1" || fail "two marked issues: rc=$RC, want 1" "$ERR"
[ "$ERRLINES" -eq 1 ] && pass "two marked issues: one ::error::status-issue: line on stderr" \
  || fail "two marked issues: $ERRLINES ::error::status-issue: line(s) on stderr, want 1" "stderr: $ERR"
grep -Eq '#12([^0-9]|$)' <<<"$ERRLINE" && grep -Eq '#15([^0-9]|$)' <<<"$ERRLINE" \
  && pass "two marked issues: the error line names both marked issues" \
  || fail "two marked issues: the error line does not name both marked issues" "want: #12 and #15 on the ::error::status-issue: line" "stderr: $ERR"
! grep -Eq '#7([^0-9]|$)' <<<"$ERR" && pass "two marked issues: the unmarked issue is not named" \
  || fail "two marked issues: the unmarked issue is named" "stderr: $ERR"
[ -z "$OUT" ] && pass "two marked issues: nothing on stdout" \
  || fail "two marked issues: something on stdout" "want: (nothing)" "got: $OUT"
[ ! -e "$BODY" ] && pass "two marked issues: the body file is not written" \
  || fail "two marked issues: the body file was written" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 1 ] && pass "two marked issues: gh called once" || fail "two marked issues: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"

# 4: a gh call that fails is tried again, each retry one line on stderr, and
#    the lookup fails by name when no attempt is left: a failed call never
#    reads as "no status issue yet".
# (i) one failure, then the answer: the marked issue's number and body, gh called twice
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
TOTAL=$(DHC_RETRY_RESTS="0 0" bash -c 'source "$1"; retry_total' _ "$HERE/definition-lib.sh")
STUB_GH_FAIL_FIRST=1 run "$BODY"
[ "$RC" -eq 0 ] && pass "retried lookup: exit 0" || fail "retried lookup: rc=$RC, want 0" "$ERR"
[ "$OUT" = "12" ] && pass "retried lookup: stdout is the marked issue's number" \
  || fail "retried lookup: stdout is not the marked issue's number" "want: 12" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] && pass "retried lookup: the body file holds the marked issue's body" \
  || fail "retried lookup: the body file does not hold the marked issue's body" "want: $MARKED" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 2 ] && pass "retried lookup: gh called twice" || fail "retried lookup: gh called $(calls) time(s), want 2" "$(cat "$SB/argv")"
[ "$(grep -c . <<<"$ERR")" -eq 1 ] && grep -qF -- "(attempt 2 of $TOTAL): HTTP 502: Bad Gateway" <<<"$ERR" \
  && pass "retried lookup: the retry is one line on stderr, with the attempt and gh's error" \
  || fail "retried lookup: stderr is not one retry line" "want: one line holding '(attempt 2 of $TOTAL): HTTP 502: Bad Gateway'" "stderr: $ERR"
# (ii) every attempt fails: the lookup fails by name, with gh's last error, says nothing on stdout and writes no body file
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
printf 'HTTP 502: Bad Gateway\nHTTP 502: Bad Gateway\nHTTP 503: Service Unavailable\n' > "$SB/errors"
STUB_GH_FAIL_FIRST=99 STUB_GH_ERRORS="$SB/errors" run "$BODY"
[ "$RC" -eq 1 ] && pass "lookup failed: exit 1" || fail "lookup failed: rc=$RC, want 1" "$ERR"
NAMED="::error::status-issue: the status issue could not be read after $TOTAL attempts: HTTP 503: Service Unavailable"
grep -qxF -- "$NAMED" <<<"$ERR" && pass "lookup failed: named on stderr with the attempts and gh's last error" \
  || fail "lookup failed: no '$NAMED' on stderr" "$ERR"
RETRIES=$(grep -c "(attempt [0-9]* of $TOTAL): " <<<"$ERR")
[ "$RETRIES" -eq $((TOTAL - 1)) ] && pass "lookup failed: each retry is one line on stderr" \
  || fail "lookup failed: $RETRIES retry line(s) on stderr, want $((TOTAL - 1))" "stderr: $ERR"
[ -z "$OUT" ] && pass "lookup failed: nothing on stdout" || fail "lookup failed: something on stdout" "got: $OUT"
[ ! -e "$BODY" ] && pass "lookup failed: the body file is not written" \
  || fail "lookup failed: the body file was written" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq "$TOTAL" ] && pass "lookup failed: gh called $TOTAL times" || fail "lookup failed: gh called $(calls) time(s), want $TOTAL" "$(cat "$SB/argv")"

# 5: an answer from gh that is not exactly one JSON array (gh exits 0, but
#    with nothing, an object, two documents or no JSON at all) is a failed
#    attempt like a failed call: tried again, and the lookup fails by name when
#    no attempt is left. Such an answer never reads as "no status issue yet".
# (i) an object, then the answer: the marked issue's number and body, gh called twice
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
mkdir "$SB/answers"
echo '{"message":"rate limited"}' > "$SB/answers/1"
STUB_GH_ANSWERS="$SB/answers" run "$BODY"
[ "$RC" -eq 0 ] && pass "answer not an array, then the list: exit 0" || fail "answer not an array, then the list: rc=$RC, want 0" "$ERR"
[ "$OUT" = "12" ] && pass "answer not an array, then the list: stdout is the marked issue's number" \
  || fail "answer not an array, then the list: stdout is not the marked issue's number" "want: 12" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] && pass "answer not an array, then the list: the body file holds the marked issue's body" \
  || fail "answer not an array, then the list: the body file does not hold the marked issue's body" "want: $MARKED" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 2 ] && pass "answer not an array, then the list: gh called twice" \
  || fail "answer not an array, then the list: gh called $(calls) time(s), want 2" "$(cat "$SB/argv")"
[ "$(grep -c . <<<"$ERR")" -eq 1 ] && grep -q -- "(attempt 2 of $TOTAL): .*not a JSON array" <<<"$ERR" \
  && pass "answer not an array, then the list: the retry is one line on stderr, saying the answer is not a JSON array" \
  || fail "answer not an array, then the list: stderr is not one retry line" "want: one line holding '(attempt 2 of $TOTAL): ' and 'not a JSON array'" "stderr: $ERR"
# (ii) every attempt answers with something else that is not one JSON array
#      (nothing, two arrays, no JSON): the lookup fails by name, says nothing
#      on stdout and writes no body file
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
mkdir "$SB/answers"
for n in $(seq 1 "$TOTAL"); do
  case $((n % 3)) in
    1) : > "$SB/answers/$n" ;;
    2) printf '[]\n[]\n' > "$SB/answers/$n" ;;
    0) echo '<html>502 Bad Gateway</html>' > "$SB/answers/$n" ;;
  esac
done
STUB_GH_ANSWERS="$SB/answers" run "$BODY"
[ "$RC" -eq 1 ] && pass "no answer is an array: exit 1" || fail "no answer is an array: rc=$RC, want 1" "$ERR"
NAMED="::error::status-issue: the status issue could not be read after $TOTAL attempts: "
[ "$(grep -cF -- "$NAMED" <<<"$ERR")" -eq 1 ] && grep -F -- "$NAMED" <<<"$ERR" | grep -q 'not a JSON array' \
  && pass "no answer is an array: named on stderr with the attempts, saying the answer is not a JSON array" \
  || fail "no answer is an array: no one line '${NAMED}... not a JSON array ...' on stderr" "stderr: $ERR"
RETRIES=$(grep -c "(attempt [0-9]* of $TOTAL): .*not a JSON array" <<<"$ERR")
[ "$RETRIES" -eq $((TOTAL - 1)) ] && pass "no answer is an array: each retry is one line on stderr" \
  || fail "no answer is an array: $RETRIES retry line(s) on stderr, want $((TOTAL - 1))" "stderr: $ERR"
[ -z "$OUT" ] && pass "no answer is an array: nothing on stdout" || fail "no answer is an array: something on stdout" "got: $OUT"
[ ! -e "$BODY" ] && pass "no answer is an array: the body file is not written" \
  || fail "no answer is an array: the body file was written" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq "$TOTAL" ] && pass "no answer is an array: gh called $TOTAL times" \
  || fail "no answer is an array: gh called $(calls) time(s), want $TOTAL" "$(cat "$SB/argv")"

# 6: called without an argument, or with more than one, the lookup is not
#    started: exit 2 with the usage line on stderr, nothing on stdout, and gh
#    is not asked.
for half in "no argument" "two arguments"; do
  fresh
  issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
  case "$half" in
    "no argument") run ;;
    "two arguments") run "$BODY" "$SB/other" ;;
  esac
  [ "$RC" -eq 2 ] && [ "$ERR" = "usage: status-issue.sh <body-file>" ] && [ -z "$OUT" ] && [ "$(calls)" -eq 0 ] \
    && pass "$half: exit 2 with the usage line, gh not asked" \
    || fail "$half: want exit 2, the usage line on stderr, empty stdout, no gh call" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "gh calls: $(calls)"
done

# 7: gh is asked with --limit <n>, and an answer holding as many issues as that
#    limit may be a cut list: the status issue, or a second marked one, can sit
#    past the cut. The lookup does not read such an answer: exit 1 at once
#    (asking again returns the same list), one ::error::status-issue: line on
#    stderr naming the count and the limit, nothing on stdout, the body file
#    not written. The limit is read from the logged gh call.
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
run "$BODY"
LIMIT=$(grep -oE -- ' --limit [0-9]+( |$)' "$SB/argv" | head -n 1 | tr -dc '0-9')
[ -n "$LIMIT" ] && [ "$LIMIT" -gt 1 ] && pass "limit: gh is asked with --limit and a number" \
  || fail "limit: gh is not asked with --limit <number>" "want: ' --limit <n>' (n > 1) in the gh call" "got: $(cat "$SB/argv")"
if [ -n "$LIMIT" ] && [ "$LIMIT" -gt 1 ]; then
  # one issue fewer than the limit, the marked one last: the list is whole and is read
  fresh
  jq -n --argjson l "$LIMIT" --arg m "$MARKED" \
    '[range(1; $l - 1) | {number: (. + 100), body: "Quotes \"Catalogue status\" only."}] + [{number: 12, body: $m}]' > "$SB/issues.json"
  run "$BODY"
  [ "$RC" -eq 0 ] && [ "$OUT" = "12" ] && [ "$(calls)" -eq 1 ] && pass "one issue fewer than the limit: the list is read, the marked issue's number on stdout" \
    || fail "one issue fewer than the limit: the list is not read" "want: exit 0, 12 on stdout, one gh call" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "gh calls: $(calls)"
  # as many issues as the limit, one of them marked: the list may be cut
  fresh
  jq -n --argjson l "$LIMIT" --arg m "$MARKED" \
    '[{number: 12, body: $m}] + [range(1; $l) | {number: (. + 100), body: "Quotes \"Catalogue status\" only."}]' > "$SB/issues.json"
  run "$BODY"
  ERRLINES=$(grep -c '^::error::status-issue: ' <<<"$ERR")
  ERRLINE=$(grep '^::error::status-issue: ' <<<"$ERR")
  [ "$RC" -eq 1 ] && pass "answer as long as the limit: exit 1" || fail "answer as long as the limit: rc=$RC, want 1" "limit: $LIMIT" "stderr: $ERR"
  [ "$ERRLINES" -eq 1 ] && pass "answer as long as the limit: one ::error::status-issue: line on stderr" \
    || fail "answer as long as the limit: $ERRLINES ::error::status-issue: line(s) on stderr, want 1" "stderr: $ERR"
  # the count equals the limit here, so the number stands on the line twice
  [ "$(grep -oE "(^|[^0-9#])$LIMIT([^0-9]|$)" <<<"$ERRLINE" | grep -c .)" -ge 2 ] && grep -qi 'limit' <<<"$ERRLINE" \
    && pass "answer as long as the limit: the error line names the count and the limit" \
    || fail "answer as long as the limit: the error line does not name the count and the limit" "want: $LIMIT twice (the count, the limit) and the word 'limit' on the ::error::status-issue: line" "stderr: $ERR"
  [ -z "$OUT" ] && pass "answer as long as the limit: nothing on stdout" \
    || fail "answer as long as the limit: something on stdout" "want: (nothing)" "got: $OUT"
  [ ! -e "$BODY" ] && pass "answer as long as the limit: the body file is not written" \
    || fail "answer as long as the limit: the body file was written" "got: $(cat "$BODY" 2>&1)"
  [ "$(calls)" -eq 1 ] && pass "answer as long as the limit: gh called once, no retry" \
    || fail "answer as long as the limit: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"
fi

# 8: the lookup does not go through GitHub's issue search: a search answer can
#    be stale or incomplete and still be a valid array, which reads as "no
#    status issue yet". It lists the open issues by the label the workflow
#    gives the status issue, the way open-cve-issues.sh lists its own: the gh
#    call of a plain successful lookup holds '--state open' and
#    '--label status', and no '--search'. The marker filter stays (case 1).
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
run "$BODY"
CALL=$(head -n 1 "$SB/argv")
[ "$RC" -eq 0 ] && [ "$OUT" = "12" ] && [ "$(calls)" -eq 1 ] \
  && grep -qE -- ' --state open( |$)' <<<"$CALL" && grep -qE -- ' --label status( |$)' <<<"$CALL" \
  && ! grep -qE -- ' --search( |=|$)' <<<"$CALL" \
  && pass "listed by label: gh is asked with --state open and --label status, without --search" \
  || fail "listed by label: gh is not asked with --state open and --label status, without --search" \
       "want: one gh call holding ' --state open' and ' --label status', and no ' --search'" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "got: $(cat "$SB/argv")"

# 9: a body file that cannot be written is a failed lookup (review finding
#    M3): the number with exit 0 beside a cut or missing body reads downstream
#    as "no history". With <body-file> naming a path inside a directory that
#    does not exist: exit 1, nothing on stdout, one ::error::status-issue:
#    line on stderr saying the body file could not be written and naming it;
#    for one marked issue and for none (the empty file cannot be created). A
#    successful run leaves no other file than <body-file> in its directory.
for half in "one marked issue" "no marked issue"; do
  fresh
  case "$half" in
    "one marked issue") issue 12 "$MARKED" | jq -s . > "$SB/issues.json" ;;
    "no marked issue") echo '[]' > "$SB/issues.json" ;;
  esac
  BODY="$SB/missing-dir/body"
  run "$BODY"
  ERRLINES=$(grep -c '^::error::status-issue: ' <<<"$ERR")
  ERRLINE=$(grep '^::error::status-issue: ' <<<"$ERR")
  [ "$RC" -eq 1 ] && pass "body file not writable, $half: exit 1" \
    || fail "body file not writable, $half: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  [ -z "$OUT" ] && pass "body file not writable, $half: nothing on stdout" \
    || fail "body file not writable, $half: something on stdout" "want: (nothing)" "got: $OUT"
  [ "$ERRLINES" -eq 1 ] && grep -q 'body file .*could not be written' <<<"$ERRLINE" && grep -qF -- "$BODY" <<<"$ERRLINE" \
    && pass "body file not writable, $half: one ::error::status-issue: line saying the body file could not be written, naming it" \
    || fail "body file not writable, $half: no one ::error::status-issue: line saying the body file could not be written" \
         "want: one line '::error::status-issue: ... body file ... could not be written ...' holding $BODY" "stderr: $ERR"
  [ ! -e "$SB/missing-dir" ] && pass "body file not writable, $half: the missing directory is not created" \
    || fail "body file not writable, $half: the missing directory was created" "got: $(ls -A "$SB/missing-dir" 2>&1)"
done
for half in "one marked issue" "no marked issue"; do
  fresh
  case "$half" in
    "one marked issue") issue 12 "$MARKED" | jq -s . > "$SB/issues.json" ;;
    "no marked issue") echo '[]' > "$SB/issues.json" ;;
  esac
  mkdir "$SB/out"; BODY="$SB/out/body"
  run "$BODY"
  [ "$RC" -eq 0 ] && [ "$(ls -A "$SB/out")" = "body" ] \
    && pass "body file written, $half: nothing but the body file is left in its directory" \
    || fail "body file written, $half: the body file's directory does not hold the body file alone" "want: exit 0 and only 'body'" "rc=$RC" "got: $(ls -A "$SB/out" 2>&1)" "stderr: $ERR"
done

# 10: pins from the mutation review (lows L2, L3).
# (a) an open issue whose body mentions catalogue-status in prose, without the
#     comment brackets, is not the status issue; (b) an issue whose body
#     carries the marker after other text, not at its start, is: its number on
#     stdout; (d) the body file holds that body byte for byte, with no newline
#     added at its end.
fresh
LATE=$'Maintained by the daily rescan, do not edit by hand.\n\n<!-- catalogue-status -->\n## Catalogue status\n\n| image | clock |\n|---|---|\n| grafana | 2026-11-01 |'
{ issue 7 $'The catalogue-status marker is missing from the page footer.'
  issue 12 "$LATE"; } | jq -s . > "$SB/issues.json"
run "$BODY"
[ "$RC" -eq 0 ] && [ "$OUT" = "12" ] \
  && pass "marker pins: the marker after other text counts, catalogue-status in prose does not" \
  || fail "marker pins: the issue with the marker after other text is not the one status issue" "want: exit 0 and 12 on stdout" "rc=$RC" "stdout: $OUT" "stderr: $ERR"
printf '%s' "$LATE" > "$SB/want-body"
cmp -s "$SB/want-body" "$BODY" && pass "marker pins: the body file holds the body byte for byte, no newline added" \
  || fail "marker pins: the body file is not the body byte for byte" "want: $(od -c "$SB/want-body" | tail -n 3)" "got: $(od -c "$BODY" 2>&1 | tail -n 3)"
# (c) every attempt fails with an error of two lines (and an empty line after
#     them): the named failure carries the last non-empty line, not the first
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
STUB_GH_FAIL_FIRST=99 STUB_GH_ERROR_TEXT=$'Post "https://api.github.com/graphql": context deadline exceeded\nHTTP 504: Gateway Timeout\n' run "$BODY"
NAMED="::error::status-issue: the status issue could not be read after $TOTAL attempts: HTTP 504: Gateway Timeout"
[ "$RC" -eq 1 ] && grep -qxF -- "$NAMED" <<<"$ERR" && pass "two-line gh error: the named failure carries the last non-empty line" \
  || fail "two-line gh error: no '$NAMED' on stderr" "rc=$RC" "stderr: $ERR"

# 11: the lookup reads the REST list of open issues, not 'gh issue list'
#     (second review, H1 and M1): 'gh issue list --label' is sent as a search
#     query, so it hangs on the search index and on the label staying on the
#     issue. The REST list is neither.
# (a) the gh call is 'gh api --paginate' on a path holding
#     'issues?state=open&per_page=100', with no 'issue list', '--label' or
#     '--search'; (b) with --paginate gh prints one array per page, and the
#     pages are read as one list: the marked issue on the second page is found,
#     its number on stdout and its body in the file.
fresh
{ jq -n '[range(1; 101) | {number: (. + 100), body: "Quotes \"Catalogue status\" only."}]'
  issue 12 "$MARKED" | jq -s .; } > "$SB/issues.json"
run "$BODY"
CALL=$(head -n 1 "$SB/argv")
[ "$(calls)" -eq 1 ] && grep -qE -- '^gh api( .*)? --paginate( |$)' <<<"$CALL" && grep -qF -- 'issues?state=open&per_page=100' <<<"$CALL" \
  && ! grep -qF -- 'issue list' <<<"$CALL" && ! grep -qE -- ' --label( |=|$)' <<<"$CALL" && ! grep -qE -- ' --search( |=|$)' <<<"$CALL" \
  && pass "REST list: gh is asked once with 'gh api --paginate' for issues?state=open&per_page=100, without issue list, --label, --search" \
  || fail "REST list: gh is not asked once with 'gh api --paginate' for the open issues" \
       "want: one call 'gh api --paginate ...issues?state=open&per_page=100...' holding no 'issue list', ' --label', ' --search'" "got: $(cat "$SB/argv")"
[ "$RC" -eq 0 ] && [ "$OUT" = "12" ] && [ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] \
  && pass "REST list, two pages: the marked issue on the second page is found, its number on stdout, its body in the file" \
  || fail "REST list, two pages: the marked issue on the second page is not found" "want: exit 0, 12 on stdout, its body in the file" \
       "rc=$RC" "stdout: $OUT" "stderr: $ERR" "body file: $(cat "$BODY" 2>&1)"
# (c) the REST list also returns pull requests, as entries with a pull_request
#     key: one carrying the marker in its body is not the status issue, and is
#     not a second marked issue beside the real one
fresh
{ jq -n --arg m "$MARKED" '{number: 30, body: $m, pull_request: {url: "https://api.github.com/repos/o/r/pulls/30"}}'
  issue 12 "$MARKED"; } | jq -s . > "$SB/issues.json"
run "$BODY"
[ "$RC" -eq 0 ] && [ "$OUT" = "12" ] && [ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] \
  && pass "REST list, marked pull request: it is not the status issue, the marked issue beside it is" \
  || fail "REST list, marked pull request: the marked issue beside it is not the one status issue" "want: exit 0, 12 on stdout, its body in the file" \
       "rc=$RC" "stdout: $OUT" "stderr: $ERR"
# (d) the REST list gives body null for an empty body: such an issue beside
#     the marked one does not break the lookup
fresh
{ jq -n '{number: 8, body: null}'
  issue 12 "$MARKED"; } | jq -s . > "$SB/issues.json"
run "$BODY"
[ "$RC" -eq 0 ] && [ "$OUT" = "12" ] && [ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] \
  && pass "REST list, null body: an issue with body null beside the marked one does not break the lookup" \
  || fail "REST list, null body: an issue with body null beside the marked one breaks the lookup" "want: exit 0, 12 on stdout, its body in the file" \
       "rc=$RC" "stdout: $OUT" "stderr: $ERR"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all status-issue tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
