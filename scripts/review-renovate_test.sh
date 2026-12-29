#!/usr/bin/env bash
# Tests for scripts/review-renovate.sh: the approving review of a Renovate pull
# request, written as the verdict file says (Req 3.18, 3.19).
#
# curl is stubbed on PATH. It answers by method and address from the JSON a case
# records: GET pulls/<number> from $SB/pull.json, GET pulls/<number>/reviews
# from $SB/reviews.json, POST pulls/<number>/reviews with 200 and a review. Any
# other request is answered 404. Each request is one line of $SB/sent: method,
# address, Authorization and request body, tab-separated.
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
    case "$url" in *[?\&]page=[2-9]*) answer='[]' ;; *) answer=$(cat "$STUB_DIR/reviews.json") ;; esac ;;
  "POST $STUB_API/reviews") answer='{"id":9001,"state":"APPROVED"}' ;;
  *) status=404 answer='{"message":"Not Found"}' ;;
esac
[ -z "$hdr" ] || { if [ "$hdr" = - ]; then printf 'HTTP/2 %s \r\n\r\n' "$status"; else printf 'HTTP/2 %s \r\n\r\n' "$status" > "$hdr"; fi; }
if [ -n "$out" ] && [ "$out" != - ]; then printf '%s' "$answer" > "$out"; else printf '%s' "$answer"; fi
[ -z "$fmt" ] || { f="${fmt//'%{http_code}'/$status}"; printf '%b' "${f//'%{response_code}'/$status}"; }
STUB
  chmod +x "$SB/bin/curl"
  : > "$SB/sent"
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

echo
if [ "$FAILURES" -eq 0 ]; then echo "all review-renovate tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
