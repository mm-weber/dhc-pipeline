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

echo
if [ "$FAILURES" -eq 0 ]; then echo "all status-issue tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
