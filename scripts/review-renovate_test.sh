#!/usr/bin/env bash
# Tests for scripts/review-renovate.sh: the approving review of a Renovate pull
# request, written as the verdict file says (Req 3.18, 3.19).
#
# curl is stubbed on PATH. It answers by method and address from the JSON a case
# records: GET pulls/<number> from $SB/pull.json, GET pulls/<number>/reviews
# from $SB/reviews.json, POST pulls/<number>/reviews with 200 and a review. Any
# PUT pulls/<number>/reviews/<id>/dismissals with 200. A case that records
# $SB/reviews2.json gets it as the second page of the reviews, and one that
# records $SB/write_status gets that status for every write, and one that records
# $SB/write_status_<id> gets that status for the dismissal of that review. Any
# other request is answered 404. Each request is one line of $SB/sent: method, address,
# Authorization and request body, tab-separated. The arguments of each call are
# one line of $SB/args.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/review-renovate.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

TOKEN="ghs_ApproveSecret0123456789abcdefABCDEF" # made up
LOGIN="dhc-approve[bot]"                        # made up
HEAD_SHA="1111111111111111111111111111111111111111"
API="https://api.github.com/repos/acme/dhc/pulls/566"

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin"
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
out="" hdr="" fmt="" url="" auth="" method="" body=""
printf '%s\n' "${*//$'\n'/ }" >> "$STUB_DIR/args"
header() {
  case "$1" in
    @-) local l; while IFS= read -r l || [ -n "$l" ]; do header "$l"; done; return ;;
    @*) local l; while IFS= read -r l || [ -n "$l" ]; do header "$l"; done < "${1#@}"; return ;;
  esac
  case "${1,,}" in authorization:*) auth=$(sed 's/^[^:]*:[[:space:]]*//' <<<"${1%$'\r'}") ;; esac
}
data() {
  case "$1" in
    @-) body+=$(cat) ;;
    @*) body+=$(cat "${1#@}") ;;
    *) body+="$1" ;;
  esac
}
while [ $# -gt 0 ]; do
  case "$1" in
    -o|--output) out="$2"; shift ;;
    -D|--dump-header) hdr="$2"; shift ;;
    -w|--write-out) fmt="$2"; shift ;;
    -H|--header) header "$2"; shift ;;
    -X|--request) method="$2"; shift ;;
    -d|--data|--data-binary|--json) data "$2"; shift ;;
    --data-raw) body+="$2"; shift ;;
    --url) url="$2"; shift ;;
    --max-time|--connect-timeout|--user-agent|--max-redirs|--proto|--retry) shift ;;
    -*) ;;
    *) url="$1" ;;
  esac
  shift
done
[ -n "$method" ] || { if [ -n "$body" ]; then method=POST; else method=GET; fi; }
printf '%s\t%s\t%s\t%s\n' "$method" "$url" "${auth:-none}" "$(tr -d '\n' <<<"$body")" >> "$STUB_DIR/sent"
status=200
case "$method ${url%%\?*}" in
  "GET $STUB_API") answer=$(cat "$STUB_DIR/pull.json") ;;
  "GET $STUB_API/reviews")
    case "$url" in
      *[?\&]page=2*) if [ -f "$STUB_DIR/reviews2.json" ]; then answer=$(cat "$STUB_DIR/reviews2.json"); else answer='[]'; fi ;;
      *[?\&]page=[3-9]*) answer='[]' ;;
      *) answer=$(cat "$STUB_DIR/reviews.json") ;;
    esac ;;
  "POST $STUB_API/reviews") answer='{"id":9001,"state":"APPROVED"}' ;;
  "PUT $STUB_API/reviews/"*/dismissals) answer='{"state":"DISMISSED"}' ;;
  *) status=404 answer='{"message":"Not Found"}' ;;
esac
if [ "$method" != GET ] && [ -f "$STUB_DIR/write_status" ]; then
  status=$(cat "$STUB_DIR/write_status") answer='{"message":"refused"}'
fi
id="${url%/dismissals}"
if [ "$method" = PUT ] && [ -f "$STUB_DIR/write_status_${id##*/}" ]; then
  status=$(cat "$STUB_DIR/write_status_${id##*/}") answer='{"message":"refused"}'
fi
[ -z "$hdr" ] || { if [ "$hdr" = - ]; then printf 'HTTP/2 %s \r\n\r\n' "$status"; else printf 'HTTP/2 %s \r\n\r\n' "$status" > "$hdr"; fi; }
if [ -n "$out" ] && [ "$out" != - ]; then printf '%s' "$answer" > "$out"; else printf '%s' "$answer"; fi
[ -z "$fmt" ] || { f="${fmt//'%{http_code}'/$status}"; printf '%b' "${f//'%{response_code}'/$status}"; }
STUB
  chmod +x "$SB/bin/curl"
  : > "$SB/sent"
  : > "$SB/args"
  printf '{"number":566,"state":"open","head":{"sha":"%s"}}' "$HEAD_SHA" > "$SB/pull.json"
  echo '[]' > "$SB/reviews.json"
  printf '{"verdict":"approve","head":"%s","reasons":[]}' "$HEAD_SHA" > "$SB/verdict.json"
}
run() { # stdout in OUT, stderr in ERR
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_API="$API" DHC_RETRY_RESTS="0 0" \
    APPROVE_TOKEN="$TOKEN" APPROVE_LOGIN="$LOGIN" \
    timeout 60 "$SCRIPT" acme/dhc 566 "$SB/verdict.json" </dev/null 2>"$SB/err"); RC=$?
  ERR=$(cat "$SB/err")
}
writes() { awk -F'\t' '$1 != "GET"' "$SB/sent"; }
count() { grep -c . <<<"$1"; }
expect_rc() { # label, exit code
  [ "$RC" -eq "$2" ] && pass "$1: exit $2" || fail "$1: rc=$RC, want $2" "stdout: $OUT" "stderr: $ERR" "requests: $(cat "$SB/sent")"
}
expect_line() { # label: one line on stdout naming the pull request and the commit
  [ "$(count "$OUT")" -eq 1 ] && grep -qw 566 <<<"$OUT" && grep -qF "$HEAD_SHA" <<<"$OUT" \
    && pass "$1: one line naming pull request 566 and the commit" \
    || fail "$1: stdout is '$OUT', want one line naming pull request 566 and commit $HEAD_SHA" "stderr: $ERR"
}

# 1: verdict "approve" for the head commit, no review yet: one write, a review
#    with event APPROVE on that commit, sent with APPROVE_TOKEN (Req 3.18)
fresh
run
expect_rc "approve" 0
W=$(writes)
[ "$(count "$W")" -eq 1 ] \
  && [ "$(cut -f1,2 <<<"$W")" = "POST"$'\t'"$API/reviews" ] \
  && cut -f4 <<<"$W" | jq -e --arg h "$HEAD_SHA" '.event == "APPROVE" and .commit_id == $h' >/dev/null 2>&1 \
  && pass "approve: one write, POST $API/reviews with event APPROVE on the head" \
  || fail "approve: writes are '$W', want one: POST $API/reviews with event APPROVE and commit_id $HEAD_SHA"
[[ "$(cut -f3 <<<"$W")" =~ ^(Bearer|token)\ "$TOKEN"$ ]] && pass "approve: the write carries APPROVE_TOKEN" \
  || fail "approve: the write's Authorization is '$(cut -f3 <<<"$W")', want APPROVE_TOKEN"
expect_line "approve"

# 2: its own approval already stands on that commit: no write, one line saying
#    so (Req 3.18)
fresh
printf '[{"id":41,"user":{"login":"%s"},"state":"APPROVED","commit_id":"%s"}]' "$LOGIN" "$HEAD_SHA" > "$SB/reviews.json"
run
expect_rc "already approved" 0
[ -z "$(writes)" ] && pass "already approved: no write" || fail "already approved: writes are '$(writes)', want none"
expect_line "already approved"
grep -qi 'already' <<<"$OUT" && pass "already approved: the line says so" \
  || fail "already approved: stdout is '$OUT', want a line saying the approval already stands"

OLD_SHA="2222222222222222222222222222222222222222" # made up: an earlier commit
NEW_SHA="3333333333333333333333333333333333333333" # made up: pushed since the verdict
FILE1="chart/valkey/values-hardened.yaml" FILE2="scripts/install-tool.sh"
WHY1="the tag changes; 3.12 admits a digest alone" WHY2="no admitted file"
not_admitted() {
  jq -cn --arg h "$HEAD_SHA" --arg f "$FILE1" --arg w "$WHY1" --arg g "$FILE2" --arg x "$WHY2" \
    '{verdict: "not-admitted", head: $h, reasons: [{file: $f, line: 17, reason: $w}, {file: $g, line: 42, reason: $x}]}' \
    > "$SB/verdict.json"
}
review() { # id, login, commit -> one standing approval as GitHub lists it
  printf '{"id":%s,"user":{"login":"%s"},"state":"APPROVED","commit_id":"%s"}' "$1" "$2" "$3"
}
expect_dismissals() { # label, review ids: these dismissals and no other write
  local label="$1" w got want="" id; shift
  w=$(writes)
  got=$(cut -f1,2 <<<"$w" | sort)
  for id in "$@"; do want+="PUT"$'\t'"$API/reviews/$id/dismissals"$'\n'; done
  want=$(printf '%s' "$want" | sort)
  [ "$got" = "$want" ] && pass "$label: one dismissal for each of $*, no other write" \
    || fail "$label: writes are '$got', want '$want'" "stderr: $ERR"
  [ -n "$w" ] && cut -f4 <<<"$w" | jq -es --arg f "$FILE1" \
    'length > 0 and all(.[]; (.message // "") | contains($f) and test("(^|[^0-9])17([^0-9]|$)"))' >/dev/null 2>&1 \
    && pass "$label: the message names $FILE1 line 17" \
    || fail "$label: the dismissals' bodies are '$(cut -f4 <<<"$w")', want a message naming $FILE1 line 17"
}
printed() { # file, line, reason: one printed line holds all three
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -F -- "$1" | grep -w -- "$2" | grep -qF -- "$3"
}
expect_no_done() { # label
  ! grep -qiE 'approved|dismissed|withdrawn' <<<"$OUT" && pass "$1: nothing is reported as done" \
    || fail "$1: stdout is '$OUT', want no line saying it was done"
}

# 3: verdict "not-admitted", its own approval stands on an earlier commit: it is
#    dismissed, and a second one too. A head that moved since the verdict does
#    not keep it standing (Req 3.19)
fresh; not_admitted
printf '[%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" > "$SB/reviews.json"
run
expect_rc "withdraw" 0
expect_dismissals "withdraw" 41
fresh; not_admitted
printf '[%s,%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" "$(review 42 "$LOGIN" "$OLD_SHA")" > "$SB/reviews.json"
run
expect_rc "withdraw two" 0
expect_dismissals "withdraw two" 41 42
fresh; not_admitted
printf '{"number":566,"state":"open","head":{"sha":"%s"}}' "$NEW_SHA" > "$SB/pull.json"
printf '[%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" > "$SB/reviews.json"
run
expect_rc "withdraw, head moved" 0
expect_dismissals "withdraw, head moved" 41

# 4: "not-admitted" and no approval of its own: no write, every reason printed
#    with file, line and reason (Req 3.19)
fresh; not_admitted
run
expect_rc "nothing to withdraw" 0
[ -z "$(writes)" ] && pass "nothing to withdraw: no write" || fail "nothing to withdraw: writes are '$(writes)', want none"
printed "$FILE1" 17 "$WHY1" && printed "$FILE2" 42 "$WHY2" && pass "nothing to withdraw: both reasons printed" \
  || fail "nothing to withdraw: output is '$OUT' / '$ERR', want $FILE1 17 '$WHY1' and $FILE2 42 '$WHY2'"

# 5: a person's approval stands: it is never dismissed (Req 3.19)
fresh; not_admitted
printf '[%s]' "$(review 51 "a-person" "$OLD_SHA")" > "$SB/reviews.json"
run
expect_rc "a person's approval" 0
[ -z "$(writes)" ] && pass "a person's approval: no write" || fail "a person's approval: writes are '$(writes)', want none"

# 6: the head is no longer the verdict's commit: "approve" writes nothing and
#    names both commits (Req 3.19)
fresh
printf '{"number":566,"state":"open","head":{"sha":"%s"}}' "$NEW_SHA" > "$SB/pull.json"
run
expect_rc "head moved" 2
[ -z "$(writes)" ] && pass "head moved: no write" || fail "head moved: writes are '$(writes)', want none"
grep -qF "$HEAD_SHA" <<<"$ERR" && grep -qF "$NEW_SHA" <<<"$ERR" && pass "head moved: both commits named" \
  || fail "head moved: stderr is '$ERR', want $HEAD_SHA and $NEW_SHA"

# 7: GitHub refuses a write: exit 2 with the status, nothing reported as done,
#    the write sent once (Req 3.19)
for status in 403 422; do
  for kind in approval dismissal; do
    fresh
    if [ "$kind" = dismissal ]; then
      not_admitted
      printf '[%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" > "$SB/reviews.json"
    fi
    echo "$status" > "$SB/write_status"
    run
    expect_rc "$kind refused $status" 2
    grep -qw "$status" <<<"$ERR" && pass "$kind refused $status: the status is named" \
      || fail "$kind refused $status: stderr is '$ERR', want it to name $status"
    expect_no_done "$kind refused $status"
    [ "$(count "$(writes)")" -eq 1 ] && pass "$kind refused $status: the write is sent once" \
      || fail "$kind refused $status: writes are '$(writes)', want one"
  done
done

# 8: APPROVE_TOKEN is in no output and in no argument of curl, on passing and
#    failing runs (Req 3.18)
for kind in approval "refused approval" dismissal "refused dismissal"; do
  fresh
  case "$kind" in *dismissal)
    not_admitted
    printf '[%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" > "$SB/reviews.json" ;;
  esac
  case "$kind" in refused*) echo 403 > "$SB/write_status" ;; esac
  run
  [ -s "$SB/args" ] && ! grep -qF "$TOKEN" "$SB/args" && ! grep -qF "$TOKEN" <<<"$OUT$ERR" \
    && pass "token, $kind: in no output and no argument" \
    || fail "token, $kind: found APPROVE_TOKEN in output or arguments, or curl was not called" "stderr: $ERR"
done

# 9: a verdict file that is missing, no JSON or has another word: exit 2 and no
#    request (Req 3.19)
for kind in missing "no JSON" "another word"; do
  fresh
  case "$kind" in
    missing) rm "$SB/verdict.json" ;;
    "no JSON") echo 'approve' > "$SB/verdict.json" ;;
    *) printf '{"verdict":"maybe","head":"%s","reasons":[]}' "$HEAD_SHA" > "$SB/verdict.json" ;;
  esac
  run
  expect_rc "verdict file $kind" 2
  [ ! -s "$SB/sent" ] && pass "verdict file $kind: no request" \
    || fail "verdict file $kind: requests are '$(cat "$SB/sent")', want none"
done

# 10: the approval to withdraw stands on the second page of the reviews
#     (Req 3.19)
fresh; not_admitted
jq -cn --arg c "$OLD_SHA" '[range(100) | {id: (1000 + .), user: {login: "a-person"}, state: "COMMENTED", commit_id: $c}]' > "$SB/reviews.json"
printf '[%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" > "$SB/reviews2.json"
run
expect_rc "second page" 0
expect_dismissals "second page" 41

# 11: two approvals to withdraw, GitHub refuses the first dismissal and accepts
#     the second: both are sent, exit 2, the refused one is named and is not
#     reported as done (Req 3.19)
fresh; not_admitted
printf '[%s,%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" "$(review 42 "$LOGIN" "$OLD_SHA")" > "$SB/reviews.json"
echo 422 > "$SB/write_status_41"
run
expect_rc "first refused" 2
expect_dismissals "first refused" 41 42
grep -E '^::error::.*approval 41 still stands.*422' <<<"$ERR" >/dev/null && pass "first refused: approval 41 is named with the status" \
  || fail "first refused: stderr is '$ERR', want approval 41 still standing, HTTP 422"
! grep -qE 'approval 41 dismissed' <<<"$OUT" && grep -qE 'approval 42 dismissed' <<<"$OUT" \
  && pass "first refused: 42 is reported as dismissed, 41 is not" \
  || fail "first refused: stdout is '$OUT', want 42 dismissed and not 41"

# 12: a reason about the whole change has no file and no line, one about a whole
#     file has no line: neither the log nor the dismissal says "null" (Req 3.19)
unplaced() { # label, file as JSON, the text after "not admitted: "
  fresh
  jq -cn --arg h "$HEAD_SHA" --argjson f "$2" \
    '{verdict: "not-admitted", head: $h, reasons: [{file: $f, line: null, reason: "the change is 2 commits"}]}' > "$SB/verdict.json"
  printf '[%s]' "$(review 41 "$LOGIN" "$OLD_SHA")" > "$SB/reviews.json"
  run
  expect_rc "$1" 0
  grep -qxF "review-renovate: not admitted: $3" <<<"$OUT" && pass "$1: the line reads '$3'" \
    || fail "$1: stdout is '$OUT', want the line 'review-renovate: not admitted: $3'"
  [ "$(writes | cut -f4 | jq -r .message)" = "not admitted: $3" ] && pass "$1: the dismissal reads the same" \
    || fail "$1: the dismissal's body is '$(writes | cut -f4)', want the message 'not admitted: $3'"
}
unplaced "the whole change" null "the change is 2 commits"
unplaced "a whole file" '"scripts/install-tool.sh"' "scripts/install-tool.sh: the change is 2 commits"

# 13: a file name cannot give the runner a command: it reads "##[" anywhere in a
#     line (Req 3.19)
FILE1='##[set-output name=verdict;]approve'
fresh; not_admitted
run
expect_rc "a command as file name" 0
[[ $OUT$ERR != *"##["* ]] && printed '## [set-output name=verdict;]approve' 17 "$WHY1" \
  && pass "a command as file name: printed without ##[" \
  || fail "a command as file name: output is '$OUT' / '$ERR', want the name with '## [' and no '##['"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all review-renovate tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
