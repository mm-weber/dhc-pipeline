#!/usr/bin/env bash
# Tests for scripts/status-issue.sh: the rescan's lookup of the
# "Catalogue status" issue (finding F4), one issue per month since F72. An
# issue counts only when its body carries the marker <!-- catalogue-status -->;
# its month is read from <!-- catalogue-status-month: YYYY-MM -->, and a
# marked issue without that second marker is the legacy issue (#151 today).
# The lookup is given <body-file> <month>, prints one answer line (current N,
# rollover M or none), then one 'close K' line per other marked issue still
# open, and writes the body of the issue it names to <body-file>.
#
# Every case before 17 runs for the month $MONTH with the legacy issue alone
# marked, so its answer is 'rollover 12' (or 'none' with no marked issue).
#
# gh is stubbed on PATH. The stub answers the REST list call ('gh api
# --paginate' on the issues) with its canned JSON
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
# writes it, is answered as before; a gh that joins the pages into one array
# prints just that, and the script reads it the same way.
expr="."
while [ $# -gt 0 ]; do case "$1" in --jq|-q) expr="$2"; shift ;; esac; shift; done
jq -c "$expr" "${STUB_DIR}/issues.json"
STUB
  chmod +x "$SB/bin/gh"
  : > "$SB/argv"
  BODY="$SB/body"
}
issue() { # <number> <body> [state] -> one issue as the REST list returns it (number, body, state; open unless given)
  jq -n --argjson n "$1" --arg b "$2" --arg s "${3:-open}" '{number: $n, body: $b, state: $s}'
}
MONTH=2026-12
run() { # [body-file]; the caller's prefix assignments (STUB_GH_*) reach the stub
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" DHC_RETRY_RESTS="0 0" \
    "$STATUS" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
calls() { wc -l < "$SB/argv" | tr -d ' '; }

# 1: of two open issues in the REST list, the one whose body carries the
#    marker is the status issue: its number on stdout, its body in the file,
#    gh asked once. The other, listed first, only quotes the title.
fresh
MARKED=$'<!-- catalogue-status -->\n## Catalogue status\n\n| image | clock |\n|---|---|\n| grafana | 2026-11-01 |'
{ issue 7 $'The "Catalogue status" issue shows a wrong clock for grafana.'
  issue 12 "$MARKED"; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && pass "one marked issue of two: exit 0" || fail "one marked issue of two: rc=$RC, want 0" "$ERR"
[ "$OUT" = "rollover 12" ] && pass "one marked issue of two: stdout is the marked issue's number" \
  || fail "one marked issue of two: stdout is not the marked issue's number" "want: rollover 12" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] && pass "one marked issue of two: the body file holds the marked issue's body" \
  || fail "one marked issue of two: the body file does not hold the marked issue's body" "want: $MARKED" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 1 ] && pass "one marked issue of two: gh called once" || fail "one marked issue of two: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"

# 2: no issue in the REST list carries the marker (the listed ones only quote
#    the title), or the list holds no issue at all: there is no status
#    issue yet. 'none' on stdout, the body file exists and is empty, exit 0.
fresh
{ issue 7 $'The "Catalogue status" issue shows a wrong clock for grafana.'
  issue 9 $'Rename "Catalogue status" to something shorter?'; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && pass "unmarked issues only: exit 0" || fail "unmarked issues only: rc=$RC, want 0" "$ERR"
[ "$OUT" = "none" ] && pass "unmarked issues only: stdout is 'none'" \
  || fail "unmarked issues only: stdout is not 'none'" "want: none" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ ! -s "$BODY" ] && pass "unmarked issues only: the body file exists and is empty" \
  || fail "unmarked issues only: the body file is missing or not empty" "want: an empty file" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 1 ] && pass "unmarked issues only: gh called once" || fail "unmarked issues only: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"

fresh
echo '[]' > "$SB/issues.json"
run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && pass "empty answer: exit 0" || fail "empty answer: rc=$RC, want 0" "$ERR"
[ "$OUT" = "none" ] && pass "empty answer: stdout is 'none'" \
  || fail "empty answer: stdout is not 'none'" "want: none" "got: $OUT" "stderr: $ERR"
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
run "$BODY" "$MONTH"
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
STUB_GH_FAIL_FIRST=1 run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && pass "retried lookup: exit 0" || fail "retried lookup: rc=$RC, want 0" "$ERR"
[ "$OUT" = "rollover 12" ] && pass "retried lookup: stdout is the marked issue's number" \
  || fail "retried lookup: stdout is not the marked issue's number" "want: rollover 12" "got: $OUT" "stderr: $ERR"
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
STUB_GH_FAIL_FIRST=99 STUB_GH_ERRORS="$SB/errors" run "$BODY" "$MONTH"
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

# 5: an answer from gh that is not one JSON array per page, nor the pages
#    joined into one array, which is read the same way (gh exits 0, but
#    with nothing, an object, an object after an array or no JSON at all) is a failed
#    attempt like a failed call: tried again, and the lookup fails by name when
#    no attempt is left. Such an answer never reads as "no status issue yet".
# (i) an object, then the answer: the marked issue's number and body, gh called twice
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
mkdir "$SB/answers"
echo '{"message":"rate limited"}' > "$SB/answers/1"
STUB_GH_ANSWERS="$SB/answers" run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && pass "answer not an array, then the list: exit 0" || fail "answer not an array, then the list: rc=$RC, want 0" "$ERR"
[ "$OUT" = "rollover 12" ] && pass "answer not an array, then the list: stdout is the marked issue's number" \
  || fail "answer not an array, then the list: stdout is not the marked issue's number" "want: rollover 12" "got: $OUT" "stderr: $ERR"
[ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] && pass "answer not an array, then the list: the body file holds the marked issue's body" \
  || fail "answer not an array, then the list: the body file does not hold the marked issue's body" "want: $MARKED" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq 2 ] && pass "answer not an array, then the list: gh called twice" \
  || fail "answer not an array, then the list: gh called $(calls) time(s), want 2" "$(cat "$SB/argv")"
[ "$(grep -c . <<<"$ERR")" -eq 1 ] && grep -q -- "(attempt 2 of $TOTAL): .*not a JSON array" <<<"$ERR" \
  && pass "answer not an array, then the list: the retry is one line on stderr, saying the answer is not a JSON array" \
  || fail "answer not an array, then the list: stderr is not one retry line" "want: one line holding '(attempt 2 of $TOTAL): ' and 'not a JSON array'" "stderr: $ERR"
# (ii) every attempt answers with something else that is not arrays only
#      (nothing, an array followed by an object, no JSON): the lookup fails by name, says nothing
#      on stdout and writes no body file
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
mkdir "$SB/answers"
for n in $(seq 1 "$TOTAL"); do
  case $((n % 3)) in
    1) : > "$SB/answers/$n" ;;
    2) printf '[]\n{"message":"rate limited"}\n' > "$SB/answers/$n" ;;
    0) echo '<html>502 Bad Gateway</html>' > "$SB/answers/$n" ;;
  esac
done
STUB_GH_ANSWERS="$SB/answers" run "$BODY" "$MONTH"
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

# 6: called with other than two arguments (<body-file> <month>), the lookup
#    is not started: exit 2 with the usage line on stderr, nothing on stdout,
#    and gh is not asked.
for half in "no argument" "one argument" "three arguments"; do
  fresh
  issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
  case "$half" in
    "no argument") run ;;
    "one argument") run "$BODY" ;;
    "three arguments") run "$BODY" "$MONTH" "$SB/other" ;;
  esac
  [ "$RC" -eq 2 ] && [ "$ERR" = "usage: status-issue.sh <body-file> <month>" ] && [ -z "$OUT" ] && [ "$(calls)" -eq 0 ] \
    && pass "$half: exit 2 with the usage line, gh not asked" \
    || fail "$half: want exit 2, the usage line on stderr, empty stdout, no gh call" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "gh calls: $(calls)"
done

# 7: no limit cuts the list: gh is asked without --limit (pagination follows
#    every page, case 11), and a page of 100 open issues, the marked one last,
#    is read like any other list: exit 0, its number on stdout, gh asked once.
fresh
jq -n --arg m "$MARKED" \
  '[range(1; 100) | {number: (. + 100), body: "Quotes \"Catalogue status\" only."}] + [{number: 12, body: $m}]' > "$SB/issues.json"
run "$BODY" "$MONTH"
! grep -qE -- ' --limit( |=|$)' "$SB/argv" && pass "no limit: gh is asked without --limit" \
  || fail "no limit: gh is asked with --limit" "got: $(cat "$SB/argv")"
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] && [ "$(calls)" -eq 1 ] && pass "a page of 100 issues: the list is read, the marked issue's number on stdout" \
  || fail "a page of 100 issues: the list is not read" "want: exit 0, rollover 12 on stdout, one gh call" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "gh calls: $(calls)"

# 8: the lookup does not go through GitHub's issue search: a search answer can
#    be stale or incomplete and still be a valid array, which reads as "no
#    status issue yet". 'gh issue list --label' is such a search too (case
#    11), so the gh call of a plain successful lookup asks for the open and
#    closed issues ('state=all', F72) and holds neither '--label' nor '--search'. The marker
#    filter stays (case 1).
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
CALL=$(head -n 1 "$SB/argv")
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] && [ "$(calls)" -eq 1 ] \
  && grep -qF -- 'state=all' <<<"$CALL" \
  && ! grep -qE -- ' --label( |=|$)' <<<"$CALL" && ! grep -qE -- ' --search( |=|$)' <<<"$CALL" \
  && pass "not a search: gh is asked for state=all, without --label and without --search" \
  || fail "not a search: gh is not asked for state=all without --label and --search" \
       "want: one gh call holding 'state=all', and no ' --label', no ' --search'" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "got: $(cat "$SB/argv")"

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
  run "$BODY" "$MONTH"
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
  run "$BODY" "$MONTH"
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
run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] \
  && pass "marker pins: the marker after other text counts, catalogue-status in prose does not" \
  || fail "marker pins: the issue with the marker after other text is not the one status issue" "want: exit 0 and rollover 12 on stdout" "rc=$RC" "stdout: $OUT" "stderr: $ERR"
printf '%s' "$LATE" > "$SB/want-body"
cmp -s "$SB/want-body" "$BODY" && pass "marker pins: the body file holds the body byte for byte, no newline added" \
  || fail "marker pins: the body file is not the body byte for byte" "want: $(od -c "$SB/want-body" | tail -n 3)" "got: $(od -c "$BODY" 2>&1 | tail -n 3)"
# (c) every attempt fails with an error of two lines (and an empty line after
#     them): the named failure carries the last non-empty line, not the first
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
STUB_GH_FAIL_FIRST=99 STUB_GH_ERROR_TEXT=$'Post "https://api.github.com/graphql": context deadline exceeded\nHTTP 504: Gateway Timeout\n' run "$BODY" "$MONTH"
NAMED="::error::status-issue: the status issue could not be read after $TOTAL attempts: HTTP 504: Gateway Timeout"
[ "$RC" -eq 1 ] && grep -qxF -- "$NAMED" <<<"$ERR" && pass "two-line gh error: the named failure carries the last non-empty line" \
  || fail "two-line gh error: no '$NAMED' on stderr" "rc=$RC" "stderr: $ERR"

# 11: the lookup reads the REST list of issues, not 'gh issue list'
#     (second review, H1 and M1): 'gh issue list --label' is sent as a search
#     query, so it hangs on the search index and on the label staying on the
#     issue. The REST list is neither.
# (a) the gh call is 'gh api --paginate' on a path holding
#     'issues?state=all&per_page=100', with no 'issue list', '--label' or
#     '--search'; (b) with --paginate gh prints one array per page (a gh that joins
#     the pages into one array is read the same way), and the
#     pages are read as one list: the marked issue on the second page is found,
#     its number on stdout and its body in the file.
fresh
{ jq -n '[range(1; 101) | {number: (. + 100), body: "Quotes \"Catalogue status\" only."}]'
  issue 12 "$MARKED" | jq -s .; } > "$SB/issues.json"
run "$BODY" "$MONTH"
CALL=$(head -n 1 "$SB/argv")
[ "$(calls)" -eq 1 ] && grep -qE -- '^gh api( .*)? --paginate( |$)' <<<"$CALL" && grep -qF -- 'issues?state=all&per_page=100' <<<"$CALL" \
  && ! grep -qF -- 'issue list' <<<"$CALL" && ! grep -qE -- ' --label( |=|$)' <<<"$CALL" && ! grep -qE -- ' --search( |=|$)' <<<"$CALL" \
  && pass "REST list: gh is asked once with 'gh api --paginate' for issues?state=all&per_page=100, without issue list, --label, --search" \
  || fail "REST list: gh is not asked once with 'gh api --paginate' for the issues" \
       "want: one call 'gh api --paginate ...issues?state=all&per_page=100...' holding no 'issue list', ' --label', ' --search'" "got: $(cat "$SB/argv")"
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] && [ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] \
  && pass "REST list, two pages: the marked issue on the second page is found, its number on stdout, its body in the file" \
  || fail "REST list, two pages: the marked issue on the second page is not found" "want: exit 0, rollover 12 on stdout, its body in the file" \
       "rc=$RC" "stdout: $OUT" "stderr: $ERR" "body file: $(cat "$BODY" 2>&1)"
# (c) the REST list also returns pull requests, as entries with a pull_request
#     key: one carrying the marker in its body is not the status issue, and is
#     not a second marked issue beside the real one
fresh
{ jq -n --arg m "$MARKED" '{number: 30, body: $m, pull_request: {url: "https://api.github.com/repos/o/r/pulls/30"}}'
  issue 12 "$MARKED"; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] && [ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] \
  && pass "REST list, marked pull request: it is not the status issue, the marked issue beside it is" \
  || fail "REST list, marked pull request: the marked issue beside it is not the one status issue" "want: exit 0, rollover 12 on stdout, its body in the file" \
       "rc=$RC" "stdout: $OUT" "stderr: $ERR"
# (d) the REST list gives body null for an empty body: such an issue beside
#     the marked one does not break the lookup
fresh
{ jq -n '{number: 8, body: null}'
  issue 12 "$MARKED"; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] && [ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] \
  && pass "REST list, null body: an issue with body null beside the marked one does not break the lookup" \
  || fail "REST list, null body: an issue with body null beside the marked one breaks the lookup" "want: exit 0, rollover 12 on stdout, its body in the file" \
       "rc=$RC" "stdout: $OUT" "stderr: $ERR"

# 12: the body file is written through a temporary file beside it and moved
#     into place (second review, M2, L1, L2): every step of that can fail, and
#     each failure is a failed lookup that leaves nothing behind. mv and jq
#     are stubbed on PATH for this case; each stub runs the real command
#     unless its variable is set.
# (a) the move into place fails; (b) the jq that extracts the body fails (the
#     producing command writes straight into the temporary file, so this is
#     the failed write): exit 1, nothing on stdout, one ::error::status-issue:
#     body file line, and the body file's directory is left empty (no
#     temporary file, no body file); (c) removed: "with TMPDIR read-only the
#     lookup still succeeds" was withdrawn, the lookup keeps gh's stderr in a
#     file made by mktemp; (d) <body-file> names an existing directory: exit
#     1 with the body file line, nothing put inside that directory or beside it.
write_stubs() { # mv, jq in $SB/bin; inert unless STUB_MV_FAIL, STUB_JQ_FAIL_BODY is set
  local real
  real=$(command -v mv)
  cat > "$SB/bin/mv" <<STUB
#!/usr/bin/env bash
# Fails every call when STUB_MV_FAIL is set, and notes that it did.
if [ -n "\${STUB_MV_FAIL:-}" ]; then echo fired >> "\${STUB_DIR}/mv-fired"; echo "mv: cannot move: Input/output error" >&2; exit 1; fi
exec "$real" "\$@"
STUB
  real=$(command -v jq)
  cat > "$SB/bin/jq" <<STUB
#!/usr/bin/env bash
# Fails the call that extracts the body (an argument holding .[0].body) when
# STUB_JQ_FAIL_BODY is set, printing nothing, and notes that it did.
if [ -n "\${STUB_JQ_FAIL_BODY:-}" ]; then
  for a in "\$@"; do case "\$a" in *'.[0].body'*) echo fired >> "\${STUB_DIR}/jq-fired"; echo "jq: error: out of memory" >&2; exit 5 ;; esac; done
fi
exec "$real" "\$@"
STUB
  chmod +x "$SB/bin/mv" "$SB/bin/jq"
}
for half in "move fails" "body extraction fails"; do
  fresh; write_stubs
  issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
  mkdir "$SB/out"; BODY="$SB/out/body"
  case "$half" in
    "move fails") STUB_MV_FAIL=1 run "$BODY" "$MONTH"
      [ -e "$SB/mv-fired" ] && pass "body file, $half: the stub mv was called" || fail "body file, $half: the stub mv was not called" ;;
    "body extraction fails") STUB_JQ_FAIL_BODY=1 run "$BODY" "$MONTH"
      [ -e "$SB/jq-fired" ] && pass "body file, $half: the stub jq failed the body extraction" || fail "body file, $half: the stub jq did not see the body extraction call" ;;
  esac
  ERRLINES=$(grep -c '^::error::status-issue: ' <<<"$ERR")
  ERRLINE=$(grep '^::error::status-issue: ' <<<"$ERR")
  [ "$RC" -eq 1 ] && pass "body file, $half: exit 1" || fail "body file, $half: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  [ -z "$OUT" ] && pass "body file, $half: nothing on stdout" \
    || fail "body file, $half: something on stdout" "want: (nothing)" "got: $OUT"
  [ "$ERRLINES" -eq 1 ] && grep -q 'body file .*could not be written' <<<"$ERRLINE" && grep -qF -- "$BODY" <<<"$ERRLINE" \
    && pass "body file, $half: one ::error::status-issue: line saying the body file could not be written, naming it" \
    || fail "body file, $half: no one ::error::status-issue: line saying the body file could not be written" \
         "want: one line '::error::status-issue: ... body file ... could not be written ...' holding $BODY" "stderr: $ERR"
  [ -z "$(ls -A "$SB/out")" ] && pass "body file, $half: the body file's directory is left empty" \
    || fail "body file, $half: the body file's directory is not left empty" "want: (nothing)" "got: $(ls -A "$SB/out" 2>&1)"
done
# (d) <body-file> names an existing directory
fresh; write_stubs
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
mkdir -p "$SB/out/body"; BODY="$SB/out/body"
run "$BODY" "$MONTH"
ERRLINES=$(grep -c '^::error::status-issue: ' <<<"$ERR")
ERRLINE=$(grep '^::error::status-issue: ' <<<"$ERR")
[ "$RC" -eq 1 ] && [ -z "$OUT" ] && pass "body file is a directory: exit 1, nothing on stdout" \
  || fail "body file is a directory: want exit 1 and nothing on stdout" "rc=$RC" "stdout: $OUT" "stderr: $ERR"
[ "$ERRLINES" -eq 1 ] && grep -q 'body file .*could not be written' <<<"$ERRLINE" && grep -qF -- "$BODY" <<<"$ERRLINE" \
  && pass "body file is a directory: one ::error::status-issue: line saying the body file could not be written, naming it" \
  || fail "body file is a directory: no one ::error::status-issue: line saying the body file could not be written" \
       "want: one line '::error::status-issue: ... body file ... could not be written ...' holding $BODY" "stderr: $ERR"
[ -d "$BODY" ] && [ -z "$(ls -A "$BODY")" ] && [ "$(ls -A "$SB/out")" = "body" ] \
  && pass "body file is a directory: nothing is put inside it or beside it" \
  || fail "body file is a directory: something was put inside it or beside it" "inside: $(ls -A "$BODY" 2>&1)" "its directory: $(ls -A "$SB/out" 2>&1)"

# 13: an answer of arrays whose items are not objects (third review, L-1) is
#     not the issue list either: [1,2] on every attempt is a failed attempt
#     like any answer that is not the list. Tried again, then the lookup fails
#     by name with the attempts, says nothing on stdout and writes no body
#     file; jq's raw error on the items is not the lookup's last word.
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
mkdir "$SB/answers"
for n in $(seq 1 "$TOTAL"); do echo '[1,2]' > "$SB/answers/$n"; done
STUB_GH_ANSWERS="$SB/answers" run "$BODY" "$MONTH"
[ "$RC" -eq 1 ] && pass "array items not objects: exit 1" || fail "array items not objects: rc=$RC, want 1" "$ERR"
NAMED="::error::status-issue: the status issue could not be read after $TOTAL attempts: "
[ "$(grep -cF -- "$NAMED" <<<"$ERR")" -eq 1 ] \
  && pass "array items not objects: named on stderr with the attempts" \
  || fail "array items not objects: no one line '${NAMED}...' on stderr" "stderr: $ERR"
RETRIES=$(grep -c "(attempt [0-9]* of $TOTAL): " <<<"$ERR")
[ "$RETRIES" -eq $((TOTAL - 1)) ] && pass "array items not objects: each retry is one line on stderr" \
  || fail "array items not objects: $RETRIES retry line(s) on stderr, want $((TOTAL - 1))" "stderr: $ERR"
[ -z "$OUT" ] && pass "array items not objects: nothing on stdout" || fail "array items not objects: something on stdout" "got: $OUT"
[ ! -e "$BODY" ] && pass "array items not objects: the body file is not written" \
  || fail "array items not objects: the body file was written" "got: $(cat "$BODY" 2>&1)"
[ "$(calls)" -eq "$TOTAL" ] && pass "array items not objects: gh called $TOTAL times" \
  || fail "array items not objects: gh called $(calls) time(s), want $TOTAL" "$(cat "$SB/argv")"

# 14: the pages are offset-based (third review, L-2): an issue opened between
#     two page requests pushes an entry onto the next page, so the same issue
#     can come back on two pages. The one marked issue, present on both pages
#     with the same number and the same body, is one status issue, not two:
#     exit 0, its number on stdout, its body in the file, no refusal on
#     stderr. Two different marked issues are still refused (case 3).
fresh
{ { issue 7 $'The "Catalogue status" issue shows a wrong clock for grafana.'
    issue 12 "$MARKED"; } | jq -s .
  { issue 12 "$MARKED"
    issue 5 $'Rename "Catalogue status" to something shorter?'; } | jq -s .; } > "$SB/issues.json"
run "$BODY" "$MONTH"
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] && [ -f "$BODY" ] && [ "$(cat "$BODY")" = "$MARKED" ] && ! grep -q '^::error::status-issue: ' <<<"$ERR" \
  && pass "same issue on two pages: it is one status issue, its number on stdout, its body in the file" \
  || fail "same issue on two pages: the marked issue returned on both pages is not read as one status issue" \
       "want: exit 0, rollover 12 on stdout, its body in the file, no ::error::status-issue: line" \
       "rc=$RC" "stdout: $OUT" "stderr: $ERR" "body file: $(cat "$BODY" 2>&1)"

# 15: the list is read oldest first (third review, L-3). Read newest first,
#     an issue closed between two page requests moves a later entry back
#     across the page boundary, where it is never read; if that entry is the
#     status issue the answer is "none". Read oldest first, the long-lived
#     status issue sits near the start and a close only moves entries
#     earlier. So the path of the gh api call holds sort=created and
#     direction=asc beside state=all and per_page=100, each as one query
#     parameter; their order is free.
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
CALL=$(head -n 1 "$SB/argv")
MISSING=""
for param in state=all per_page=100 sort=created direction=asc; do
  grep -qE -- "issues\?([^ ]*&)?${param}(&|[[:space:]]|$)" <<<"$CALL" || MISSING="$MISSING $param"
done
[ "$RC" -eq 0 ] && [ "$OUT" = "rollover 12" ] && [ "$(calls)" -eq 1 ] && [ -z "$MISSING" ] \
  && pass "oldest first: the gh api path holds state=all, per_page=100, sort=created and direction=asc" \
  || fail "oldest first: the gh api path does not ask for every issue oldest first" \
       "want: one gh api call whose issues? query holds state=all, per_page=100, sort=created, direction=asc" \
       "missing:${MISSING:- (none)}" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "got: $(cat "$SB/argv")"

# 16: the lookup keeps gh's stderr in a temporary file made by mktemp (third
#     review, L-5). When that file cannot be created, every attempt would fail
#     on the redirect before gh is started, and the run would end, after all
#     rests, with the misleading "gh exited without an error message". With
#     TMPDIR naming a directory that does not exist the lookup is not started:
#     exit 1 at once, one ::error::status-issue: line on stderr saying a
#     temporary file could not be created, no retry line, gh not asked,
#     nothing on stdout, the body file not written.
fresh
issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
TMPDIR="$SB/no-such-dir" run "$BODY" "$MONTH"
ERRLINES=$(grep -c '^::error::status-issue: ' <<<"$ERR")
ERRLINE=$(grep '^::error::status-issue: ' <<<"$ERR")
[ "$RC" -eq 1 ] && pass "no temporary file: exit 1" || fail "no temporary file: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
[ "$ERRLINES" -eq 1 ] && grep -q 'temporary file .*could not be created' <<<"$ERRLINE" \
  && pass "no temporary file: one ::error::status-issue: line saying a temporary file could not be created" \
  || fail "no temporary file: no one ::error::status-issue: line saying a temporary file could not be created" \
       "want: one line '::error::status-issue: ... temporary file ... could not be created ...'" "stderr: $ERR"
! grep -q '(attempt [0-9]* of ' <<<"$ERR" && pass "no temporary file: no retry line on stderr" \
  || fail "no temporary file: the lookup retried" "want: no '(attempt N of M)' line" "stderr: $ERR"
[ "$(calls)" -eq 0 ] && pass "no temporary file: gh not asked" || fail "no temporary file: gh called $(calls) time(s), want 0" "$(cat "$SB/argv")"
[ -z "$OUT" ] && pass "no temporary file: nothing on stdout" || fail "no temporary file: something on stdout" "got: $OUT"
[ ! -e "$BODY" ] && pass "no temporary file: the body file is not written" \
  || fail "no temporary file: the body file was written" "got: $(cat "$BODY" 2>&1)"

# 17: the month lookup (F72, Req 6.66): one status issue per month. The REST
#     list holds open and closed issues; of the marked ones, each issue's month
#     is its <!-- catalogue-status-month: YYYY-MM --> marker, and the one
#     without it is the legacy issue (#151). Neither the title nor the status
#     label plays a part: #175 below is titled "Catalogue status 2026-12" and
#     labelled status, but its body carries no marker. The lookup for
#     2026-12 prints one answer line, then one 'close K' line per other marked
#     issue still open (their order is free), and writes the body of the issue
#     the answer names.
#     (a) current: December's issue #170 is open: 'current 170', its body in
#         the file, no close line (the legacy #151 and November's #160 are
#         closed). #170 sits on the second page.
#     (b) rollover: no December issue; of November's #160 and October's #165
#         (opened later, by hand) the latest earlier month is the answer,
#         whatever the list order or the number: 'rollover 160', November's
#         body in the file.
#     (c) rollover from the legacy issue: only #151, closed, is marked:
#         'rollover 151', its body in the file, no close line.
#     (d) current with leftovers: #170 open, and the legacy #151 and November's
#         #160 still open (yesterday's close failed): 'current 170', then
#         'close 151', 'close 160' and 'legacy 151' (case 21).
#     (e) rollover with leftovers: #160 (November) and the legacy #151 open,
#         no December issue: 'rollover 160', then 'close 151' and 'legacy 151'
#         (#160 is the answer, the publish step closes it as M).
missue() { # <number> <month> <state> -> a marked issue of that month, with title and the status label
  jq -n --argjson n "$1" --arg m "$2" --arg s "$3" \
    '{number: $n, state: $s, title: "Catalogue status \($m)", labels: [{name: "status"}],
      body: "<!-- catalogue-status -->\n<!-- catalogue-status-month: \($m) -->\n## Catalogue status \($m)\n\n| image | clock |\n|---|---|\n| grafana | \($m)-01 |"}'
}
mbody() { jq -j '.body' <<<"$(missue "$1" "$2" open)"; }
LEGACY=$'<!-- catalogue-status -->\n## Catalogue status\n\n| image | clock |\n|---|---|\n| grafana | 2026-10-01 |'
legacy() { # <state> -> #151, marked, no month marker, as today's issue is
  jq -n --arg b "$LEGACY" --arg s "$1" '{number: 151, state: $s, title: "Catalogue status", labels: [{name: "status"}], body: $b}'
}
decoy() { # #175: the title and label of December's issue, no marker in its body
  jq -n '{number: 175, state: "open", title: "Catalogue status 2026-12", labels: [{name: "status"}], body: "Why is grafana red in the Catalogue status 2026-12?"}'
}
# check_answer <label> <want answer line> <want body> [want close numbers or 'legacy K'...]
#   A bare number K stands for the line 'close K'; 'legacy K' stands for itself.
check_answer() {
  local label=$1 want_line=$2 want_body=$3; shift 3
  local want_close got_close
  want_close=$(for k in "$@"; do case $k in legacy*) echo "$k" ;; *) echo "close $k" ;; esac; done | sort)
  got_close=$(tail -n +2 <<<"$OUT" | sort)
  [ "$RC" -eq 0 ] && [ "$(head -n 1 <<<"$OUT")" = "$want_line" ] && [ "$got_close" = "$want_close" ] \
    && pass "month lookup, $label: '$want_line'$( [ $# -eq 0 ] && echo ', no close line' || echo ", then $(paste -sd, - <<<"$want_close")")" \
    || fail "month lookup, $label: the answer is not '$want_line'$( [ $# -gt 0 ] && echo " with $(paste -sd, - <<<"$want_close")")" \
         "want: $want_line" "want close lines: ${want_close:-(none)}" "rc=$RC" "stdout: $OUT" "stderr: $ERR"
  printf '%s' "$want_body" > "$SB/want-body"
  [ -f "$BODY" ] && cmp -s "$SB/want-body" "$BODY" && pass "month lookup, $label: the body file holds the named issue's body" \
    || fail "month lookup, $label: the body file does not hold the named issue's body" "want: $want_body" "got: $(cat "$BODY" 2>&1)"
}
# (a)
fresh
{ { legacy closed; missue 160 2026-11 closed; decoy; } | jq -s .
  missue 170 2026-12 open | jq -s .; } > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "current" "current 170" "$(mbody 170 2026-12)"
# (b)
fresh
{ legacy closed; missue 160 2026-11 closed; missue 165 2026-10 closed; decoy; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "rollover from the latest earlier month" "rollover 160" "$(mbody 160 2026-11)"
# (c)
fresh
{ legacy closed; decoy; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "rollover from the closed legacy issue" "rollover 151" "$LEGACY"
# (d)
fresh
{ legacy open; missue 160 2026-11 open; missue 170 2026-12 open; decoy; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "current with earlier issues open" "current 170" "$(mbody 170 2026-12)" 151 160 "legacy 151"
# (e)
fresh
{ legacy open; missue 160 2026-11 open; decoy; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "rollover with the legacy issue open" "rollover 160" "$(mbody 160 2026-11)" 151 "legacy 151"

# 18: the lookup's refusals (F72, Req 6.67). Each one is a state the lookup
#     cannot answer without losing or splitting a month's history, so it
#     fails by name: exit 1, one ::error::status-issue: line naming the issue
#     or issues as #N, nothing on stdout (so no 'close K' line either), the
#     body file not written, gh asked once (asking again returns the same
#     list). The run's month is 2026-12. More than one legacy issue is
#     refused by case 3.
#     (a) two issues for one month: December's #170 open and #172 closed,
#         both marked 2026-12. The line holds '#170, #172 both name 2026-12'.
#     (b) the same for an earlier month: November's #160 and #162, both
#         closed, beside December's #170 open. The line holds
#         '#160, #162 both name 2026-11'.
#     (c) the current month's issue closed: #170 (2026-12) closed. Read as
#         'current' the run would edit a closed issue; read as 'rollover' a
#         second December issue would start without December's history. The
#         line names #170 and says to reopen it.
#     (d) a month marker that is not YYYY-MM: #170 carries
#         <!-- catalogue-status-month: 2026-1 -->. It is not read as legacy
#         (that would answer 'rollover 151' and close nothing, or refuse two
#         legacy issues without saying why): the line names #170 and the
#         marker's value 2026-1.
#     (e) a month later than the run's: #180 marked 2027-01, open, beside
#         December's #170 open (a clock or marker error). Never closed: the
#         line names #180 and 2027-01.
# check_refusal <label> <grep -E pattern the error line must hold...>
check_refusal() {
  local label=$1 p missing=""; shift
  local errlines errline
  errlines=$(grep -c '^::error::status-issue: ' <<<"$ERR")
  errline=$(grep '^::error::status-issue: ' <<<"$ERR")
  for p in "$@"; do grep -Eq -- "$p" <<<"$errline" || missing="$missing '$p'"; done
  [ "$RC" -eq 1 ] && pass "refusal, $label: exit 1" || fail "refusal, $label: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  [ "$errlines" -eq 1 ] && [ -z "$missing" ] \
    && pass "refusal, $label: one ::error::status-issue: line naming it" \
    || fail "refusal, $label: no one ::error::status-issue: line naming it" "missing on the line:${missing:- (none)}" "stderr: $ERR"
  [ -z "$OUT" ] && pass "refusal, $label: nothing on stdout" \
    || fail "refusal, $label: something on stdout" "want: (nothing)" "got: $OUT"
  [ ! -e "$BODY" ] && pass "refusal, $label: the body file is not written" \
    || fail "refusal, $label: the body file was written" "got: $(cat "$BODY" 2>&1)"
  [ "$(calls)" -eq 1 ] && pass "refusal, $label: gh called once" || fail "refusal, $label: gh called $(calls) time(s), want 1" "$(cat "$SB/argv")"
}
# (a)
fresh
{ legacy closed; missue 170 2026-12 open; missue 172 2026-12 closed; decoy; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_refusal "two issues for the run's month" '#170, #172 both name 2026-12'
# (b)
fresh
{ legacy closed; missue 160 2026-11 closed; missue 162 2026-11 closed; missue 170 2026-12 open; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_refusal "two issues for an earlier month" '#160, #162 both name 2026-11'
# (c)
fresh
{ legacy closed; missue 160 2026-11 closed; missue 170 2026-12 closed; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_refusal "the run's month's issue closed" '#170([^0-9]|$)' '[Rr]eopen'
# (d)
fresh
{ legacy closed; missue 160 2026-11 closed; missue 170 2026-1 open; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_refusal "a month marker that is not YYYY-MM" '#170([^0-9]|$)' '2026-1([^0-9]|$)'
# (e)
fresh
{ legacy closed; missue 170 2026-12 open; missue 180 2027-01 open; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_refusal "a month later than the run's" '#180([^0-9]|$)' '2027-01'

# 19: the <month> argument is YYYY-MM (F72, decided by the orchestrator):
#     any other value is a usage error, the lookup is not started. Exit 2,
#     one line on stderr naming the value given, nothing on stdout, gh not
#     asked, the body file not written. Examples: 2026-1 (no leading zero),
#     202612 (no dash), 2026-12-05 (a date), an empty string.
for bad in 2026-1 202612 2026-12-05 ""; do
  fresh
  issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
  run "$BODY" "$bad"
  [ "$RC" -eq 2 ] && [ "$(grep -c . <<<"$ERR")" -eq 1 ] && grep -qF -- "'$bad'" <<<"$ERR" \
    && [ -z "$OUT" ] && [ "$(calls)" -eq 0 ] && [ ! -e "$BODY" ] \
    && pass "month argument '$bad': exit 2, one line naming it, gh not asked" \
    || fail "month argument '$bad': want exit 2, one stderr line holding '$bad' in quotes, empty stdout, no gh call, no body file" \
         "rc=$RC" "stdout: $OUT" "stderr: $ERR" "gh calls: $(calls)" "body file: $( [ -e "$BODY" ] && echo written || echo absent)"
done

# 20: the refusals of 18 (a) and 3 say what clears them (found writing the
#     manual). The lookup reads closed issues too, so closing an extra issue
#     changes nothing; and an issue left with only the status marker is a
#     second legacy issue, refused by 3. So each line says which marker lines
#     to delete, and no longer says 'close all but'. The line names the
#     markers without their comment delimiters (review of PR B, finding 5):
#     an error line pasted into an issue would otherwise plant the markers in
#     it, so no refusal line holds '<!--'.
#     (a) two legacy issues, #151 closed and #460 open: the line holds
#         "#151, #460; remove the catalogue-status marker line from the body of
#         every issue except the one holding the clock history (closing them
#         is not enough, closed issues are read too)".
#     (b) #170 open and #172 closed both name 2026-12 (keep #170, delete both
#         marker lines from #172's body): the line holds "#170, #172 both name
#         2026-12; remove both markers (the catalogue-status marker line and
#         the catalogue-status-month marker line) from every issue for that
#         month except the one holding its history".
# check_advice <label> <fixed text the error line must hold>
check_advice() {
  local errline
  errline=$(grep '^::error::status-issue: ' <<<"$ERR")
  [ "$RC" -eq 1 ] && grep -qF -- "$2" <<<"$errline" && ! grep -qF 'close all but' <<<"$errline" \
    && ! grep -qF -- '<!--' <<<"$ERR" \
    && pass "refusal advice, $1: the line says which marker lines to delete, naming no marker with '<!--'" \
    || fail "refusal advice, $1: the line does not say which marker lines to delete, or holds '<!--'" "want on the line: $2" "and not: close all but" "and no '<!--' on stderr" "rc=$RC" "stderr: $ERR"
}
# (a)
fresh
{ legacy closed; issue 460 "$MARKED" open; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_advice "two legacy issues" "#151, #460; remove the catalogue-status marker line from the body of every issue except the one holding the clock history (closing them is not enough, closed issues are read too)"
# (b)
fresh
{ legacy closed; missue 170 2026-12 open; missue 172 2026-12 closed; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_advice "two issues for one month" "#170, #172 both name 2026-12; remove both markers (the catalogue-status marker line and the catalogue-status-month marker line) from every issue for that month except the one holding its history"

# 21: the legacy line (review of PR B, finding 2). The workflow told the
#     legacy issue by grepping previous.md, which exists only on a rollover.
#     After a partial failure (day 1 rolled over to #477, but the note or the
#     retitle on #151 failed) day 2 answers 'current 477' and 'close 151', and
#     #151 was closed under its old title. So the lookup prints one line
#     'legacy K' for every open marked issue without a month marker, after the
#     answer and beside its 'close K' line, and the caller retitles K whatever
#     the answer. A closed legacy issue and an issue with a month marker get
#     no legacy line. The rollover from an open legacy issue alone ('rollover
#     12', nothing after it) is pinned by case 1.
#     (a) day 2 after the partial failure: #151 open, December's #477 open:
#         'current 477', 'close 151', 'legacy 151'.
#     (b) the same with November's #160 still open: 'current 477', 'close 151',
#         'close 160', 'legacy 151' (no 'legacy 160').
#     (c) #151 closed, #477 open: 'current 477' alone.
# (a)
fresh
{ legacy open; missue 477 2026-12 open; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "legacy issue left open after a partial rollover" "current 477" "$(mbody 477 2026-12)" 151 "legacy 151"
# (b)
fresh
{ legacy open; missue 160 2026-11 open; missue 477 2026-12 open; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "legacy and November's issue left open" "current 477" "$(mbody 477 2026-12)" 151 160 "legacy 151"
# (c)
fresh
{ legacy closed; missue 477 2026-12 open; } | jq -s . > "$SB/issues.json"
run "$BODY" "$MONTH"
check_answer "legacy issue closed" "current 477" "$(mbody 477 2026-12)"

# 22: month 00 and 13 (survivor S9). The argument 2026-00 or 2026-13 is a
#     usage error naming the value (exit 2, gh not asked), as 2026-1 in case
#     19; a month marker 2026-00 or 2026-13 is refused by name, as 2026-1 in
#     case 18 (d).
for bad in 2026-00 2026-13; do
  fresh
  issue 12 "$MARKED" | jq -s . > "$SB/issues.json"
  run "$BODY" "$bad"
  [ "$RC" -eq 2 ] && [ "$(grep -c . <<<"$ERR")" -eq 1 ] && grep -qF -- "'$bad'" <<<"$ERR" \
    && [ -z "$OUT" ] && [ "$(calls)" -eq 0 ] && [ ! -e "$BODY" ] \
    && pass "month argument '$bad': exit 2, one line naming it, gh not asked" \
    || fail "month argument '$bad': want exit 2, one stderr line holding '$bad' in quotes, empty stdout, no gh call, no body file" \
         "rc=$RC" "stdout: $OUT" "stderr: $ERR" "gh calls: $(calls)" "body file: $( [ -e "$BODY" ] && echo written || echo absent)"
  fresh
  { legacy closed; missue 160 2026-11 closed; missue 170 "$bad" open; } | jq -s . > "$SB/issues.json"
  run "$BODY" "$MONTH"
  check_refusal "a month marker $bad" '#170([^0-9]|$)' "${bad}([^0-9]|$)"
done

echo
if [ "$FAILURES" -eq 0 ]; then echo "all status-issue tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
