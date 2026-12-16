#!/usr/bin/env bash
# Tests for scripts/check-alert-read.sh: the check, after the Renovate run, that
# RENOVATE_TOKEN can read the repository's Dependabot alerts (finding F14). A
# token rotated without "Dependabot alerts: read" loses the security fix PRs of
# Req 3.14 while Renovate only writes a WARN to the Dependency Dashboard; this
# check turns that run red.
#
# curl is stubbed on PATH. The stub answers call <n> with line <n> of
# $STUB_DIR/answers (the last line every later call): the status (or "network")
# and the body, tab-separated. The status may carry response headers after
# it, each behind a '|' ("403|x-ratelimit-remaining: 0"); they are in the
# headers curl writes with -D. Every call is logged to $STUB_ARGV (its
# arguments as given), and to $STUB_DIR/sent its url and the Authorization it
# carried, read as curl reads it: from -H, from -H @<file> or -H @- (stdin),
# or from a config given with -K <file> or -K - (stdin).
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/check-alert-read.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

TOKEN="ghp_RenovateSecret0123456789abcdefABCDEF"
URL='https://api.github.com/repos/acme/dhc/dependabot/alerts?per_page=1'
SEEN=$(mktemp) # every run's output and recorded arguments, over all cases
fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin"
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "${STUB_ARGV}"
out="" hdr="" fmt="" url="" auth="" stdin=""
from_stdin() { [ -n "$stdin" ] || stdin=$(cat; echo x); printf '%s' "${stdin%x}"; }
header() {
  case "$1" in
    @-) local l; while IFS= read -r l; do header "$l"; done < <(from_stdin); return ;;
    @*) local l; while IFS= read -r l || [ -n "$l" ]; do header "$l"; done < "${1#@}"; return ;;
  esac
  local h="${1%$'\r'}"
  case "${h,,}" in authorization:*) auth="${auth:+$auth,}$(sed 's/^[^:]*:[[:space:]]*//' <<<"$h")" ;; esac
}
config() { # a curl config: header lines are read, the rest is left
  local l v
  while IFS= read -r l || [ -n "$l" ]; do
    l="${l#"${l%%[![:space:]]*}"}"
    case "$l" in header*|-H*|--header*) ;; *) continue ;; esac
    v=$(sed -E 's/^(header|--header|-H)[[:space:]]*[=:]?[[:space:]]*//' <<<"$l")
    v="${v#\"}"; v="${v%\"}"
    header "$v"
  done
}
while [ $# -gt 0 ]; do
  case "$1" in
    --*=*) a="${1%%=*}"; v="${1#*=}"; shift; set -- "$a" "$v" "$@"; continue ;;
    --output) out="$2"; shift ;;
    --dump-header) hdr="$2"; shift ;;
    --write-out) fmt="$2"; shift ;;
    --header) header "$2"; shift ;;
    --config) if [ "$2" = - ]; then config < <(from_stdin); else config < "$2"; fi; shift ;;
    --url) url="$2"; shift ;;
    --oauth2-bearer) auth="${auth:+$auth,}Bearer $2"; shift ;;
    --max-time|--connect-timeout|--request|--user-agent|--max-redirs|--proto|--retry) shift ;;
    --*) ;;
    -?*) flags="${1#-}"
      while [ -n "$flags" ]; do
        c="${flags:0:1}"; flags="${flags:1}"
        case "$c" in
          [oDwHXmuKAe]) if [ -n "$flags" ]; then v="$flags"; flags=""; else v="$2"; shift; fi
            case "$c" in
              o) out="$v" ;; D) hdr="$v" ;; w) fmt="$v" ;; H) header "$v" ;;
              K) if [ "$v" = - ]; then config < <(from_stdin); else config < "$v"; fi ;;
            esac ;;
        esac
      done ;;
    *) url="$1" ;;
  esac
  shift
done
printf '%s\t%s\n' "$url" "${auth:-none}" >> "${STUB_DIR}/sent"
echo x >> "${STUB_DIR}/count"; n=$(wc -l < "${STUB_DIR}/count")
status=599 body=""
if [ -e "${STUB_DIR}/answers" ]; then
  line=$(sed -n "${n}p" "${STUB_DIR}/answers"); [ -n "$line" ] || line=$(tail -n 1 "${STUB_DIR}/answers")
  IFS=$'\t' read -r status body <<<"$line"
fi
extra=""; case "$status" in *'|'*) extra="${status#*|}"; status="${status%%|*}" ;; esac
written() { [ -n "$fmt" ] || return 0; local f="${fmt//'%{http_code}'/$1}"; f="${f//'%{response_code}'/$1}"; printf '%b' "$f"; }
if [ "$status" = network ]; then
  echo "curl: (6) Could not resolve host: api.github.com" >&2; written 000; exit 6
fi
headers=$(printf 'HTTP/2 %s \r\ncontent-type: application/json; charset=utf-8\r\n' "$status"; [ -z "$extra" ] || tr '|' '\n' <<<"$extra" | sed 's/$/\r/'; printf '\r\nx'); headers="${headers%x}"
[ -n "$hdr" ] && { if [ "$hdr" = - ]; then printf '%s' "$headers"; else printf '%s' "$headers" > "$hdr"; fi; }
if [ -n "$out" ] && [ "$out" != - ]; then printf '%s' "$body" > "$out"; else printf '%s' "$body"; fi
written "$status"
STUB
  chmod +x "$SB/bin/curl"
  : > "$SB/argv"; : > "$SB/sent"
}
answer() { printf '%s\t%s\n' "$1" "$2" >> "$SB/answers"; } # <status|network> <body>: one more answer
run() { # [repository...]; stdout and stderr together. GH_TOKEN and GITHUB_TOKEN are the workflow's, not the one asked about
  [ $# -gt 0 ] || set -- acme/dhc
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" DHC_RETRY_RESTS="0 0" \
    RENOVATE_TOKEN="$TOKEN" GH_TOKEN=ambient-gh GITHUB_TOKEN=ambient-github \
    timeout 60 "$CHECK" "$@" </dev/null 2>&1); RC=$?
  printf '%s\n' "$OUT" >> "$SEEN"; cat "$SB/argv" >> "$SEEN"
}
calls() { wc -l < "$SB/argv" | tr -d ' '; }
lines() { grep -c . <<<"$1"; }
errors() { grep '^::error::check-alert-read: ' <<<"$OUT"; }
expect_rc() { # label, exit code
  [ "$RC" -eq "$2" ] && pass "$1: exit $2" || fail "$1: rc=$RC, want $2" "output: $OUT" "curl calls: $(cat "$SB/argv")"
}
expect_calls() { # label, calls
  [ "$(calls)" -eq "$2" ] && pass "$1: curl called $2 time(s)" || fail "$1: curl called $(calls) time(s), want $2" "output: $OUT" "curl calls: $(cat "$SB/argv")"
}
expect_asked() { # label: every call asks the alerts endpoint with RENOVATE_TOKEN and nothing else
  local bad
  bad=$(awk -F'\t' -v url="$URL" -v t="$TOKEN" '$1 != url || ($2 != "Bearer " t && $2 != "token " t)' "$SB/sent")
  [ -s "$SB/sent" ] && [ -z "$bad" ] && pass "$1: asks $URL with RENOVATE_TOKEN" \
    || fail "$1: not every request asks $URL with RENOVATE_TOKEN alone" "sent (url, Authorization): $(cat "$SB/sent")"
}
expect_error() { # label, what its one ::error line also holds (a fixed string)
  [ "$(lines "$(errors)")" -eq 1 ] && errors | grep -qF -- "$2" \
    && pass "$1: one ::error::check-alert-read: line holding '$2'" \
    || fail "$1: no one ::error::check-alert-read: line holding '$2'" "output: $OUT"
}
TOTAL=$(DHC_RETRY_RESTS="0 0" bash -c 'source "$1"; retry_total' _ "$HERE/definition-lib.sh")

# 1: GitHub answers 200 with a list of alerts: the token can read them. One
#    line naming the repository, no ::error line, exit 0. The empty list is the
#    answer measured on 2026-11-24 ("No vulnerability alerts found").
while IFS='|' read -r label body; do
  fresh
  answer 200 "$body"
  run
  expect_rc "200, $label" 0
  [ "$(lines "$OUT")" -eq 1 ] && grep -qF acme/dhc <<<"$OUT" && ! grep -q '^::error' <<<"$OUT" \
    && pass "200, $label: one plain line naming the repository" || fail "200, $label: not one plain line naming acme/dhc" "output: $OUT"
  expect_calls "200, $label" 1
  expect_asked "200, $label"
done <<'ANSWERS'
one alert|[{"number":7,"state":"open","dependency":{"package":{"ecosystem":"actions","name":"actions/checkout"}}}]
no alert|[]
ANSWERS

# 2: GitHub refuses (401, 403, 404): the token lacks the permission. One
#    ::error line naming the status and "Dependabot alerts: read", exit 1, not
#    retried: waiting does not give a token a permission.
for code in 401 403 404; do
  fresh
  answer "$code" '{"message":"Resource not accessible by personal access token","documentation_url":"https://docs.github.com/rest/dependabot/alerts","status":"'"$code"'"}'
  run
  expect_rc "$code" 1
  expect_error "$code" "$code"
  expect_error "$code" "Dependabot alerts: read"
  expect_calls "$code" 1
  expect_asked "$code"
done

# 3: a 503, then the list: retried as definition-lib sets it, the retry one
#    line on stderr, then read
fresh
answer 503 'upstream unavailable'
answer 200 '[]'
run
expect_rc "503 once" 0
expect_calls "503 once" 2
expect_asked "503 once"
[ "$(grep -c "(attempt 2 of $TOTAL): .*503" <<<"$OUT")" -eq 1 ] && pass "503 once: the retry is one line" \
  || fail "503 once: no one line holding '(attempt 2 of $TOTAL): ' and 503" "output: $OUT"
! grep -q '^::error' <<<"$OUT" && pass "503 once: no ::error line" || fail "503 once: an ::error line" "output: $OUT"

# 4: no usable answer on any attempt: fails by name after every attempt, and
#    is not mistaken for a missing permission
while IFS='|' read -r label status body; do
  fresh
  answer "$status" "$body"
  run
  expect_rc "$label" 1
  expect_error "$label" "acme/dhc"
  expect_error "$label" "$TOTAL attempts"
  ! grep -qF 'Dependabot alerts: read' <<<"$OUT" && pass "$label: not reported as a missing permission" \
    || fail "$label: reported as a missing permission" "output: $OUT"
  expect_calls "$label" "$TOTAL"
  expect_asked "$label"
done <<'ANSWERS'
503 for ever|503|upstream unavailable
500 for ever|500|{"message":"Server Error"}
network failure|network|
200 of HTML|200|<html>Sign in</html>
200 of a JSON object|200|{"message":"try later"}
200 of JSON text|200|"alerts"
200 empty|200|
ANSWERS

# 4b: a rate limit is not a missing permission (F14 follow-up). GitHub
#     answers 403 or 429 with x-ratelimit-remaining: 0, or with a Retry-After
#     header, when the token's budget is spent (as at 03:00 UTC, after the
#     Renovate run): retried like a 5xx, each rest the Retry-After when there
#     is one, then one ::error line naming the rate limit, never "Dependabot
#     alerts: read". A plain 403 stays the permission error (case 2).
slept_stub() { # a sleep on PATH that only records its rest in $SB/slept
  # shellcheck disable=SC2016  # the stub's own expansion
  printf '#!/usr/bin/env bash\necho "$1" >> "$STUB_DIR/slept"\n' > "$SB/bin/sleep"; chmod +x "$SB/bin/sleep"; : > "$SB/slept"
}
while IFS='|' read -r label code headers; do
  fresh; slept_stub
  answer "$code|$headers" '{"message":"API rate limit exceeded for user ID 1.","documentation_url":"https://docs.github.com/rest/overview/rate-limits-for-the-rest-api","status":"'"$code"'"}'
  run
  expect_rc "$label" 1
  expect_error "$label" "acme/dhc"
  expect_error "$label" "$code"
  [ "$(lines "$(errors)")" -eq 1 ] && errors | grep -qi 'rate limit' && pass "$label: the ::error line names the rate limit" \
    || fail "$label: no one ::error line naming the rate limit" "output: $OUT"
  ! grep -qF 'Dependabot alerts: read' <<<"$OUT" && pass "$label: not reported as a missing permission" \
    || fail "$label: reported as a missing permission" "output: $OUT"
  expect_calls "$label" "$TOTAL"
  expect_asked "$label"
  case "$headers" in
    [Rr]etry-[Aa]fter:*) WANT=$(for _ in $(seq 2 "$TOTAL"); do echo 7; done | paste -sd' ')
      SLEPT=$(paste -sd' ' "$SB/slept")
      [ "$SLEPT" = "$WANT" ] && pass "$label: each rest is the Retry-After ($WANT)" \
        || fail "$label: rested '$SLEPT', want '$WANT'" "output: $OUT" ;;
  esac
done <<'ANSWERS'
403, x-ratelimit-remaining: 0|403|x-ratelimit-remaining: 0
429, x-ratelimit-remaining: 0|429|X-RateLimit-Remaining: 0
403, Retry-After|403|retry-after: 7
429, Retry-After|429|Retry-After: 7
ANSWERS
#     a rate limit that passes: the alerts are read, the retry line names the
#     Retry-After and no permission
fresh; slept_stub
answer '403|retry-after: 7' '{"message":"You have exceeded a secondary rate limit."}'
answer 200 '[]'
run
expect_rc "rate limited once" 0
expect_calls "rate limited once" 2
expect_asked "rate limited once"
[ "$(grep -cE "in 7s, as Retry-After asks \(attempt 2 of $TOTAL\): .*403" <<<"$OUT")" -eq 1 ] && [ "$(paste -sd' ' "$SB/slept")" = 7 ] \
  && pass "rate limited once: one retry line, resting the 7s Retry-After asks" \
  || fail "rate limited once: no one retry line resting 7s as Retry-After asks" "slept: $(paste -sd' ' "$SB/slept")" "output: $OUT"
! grep -qF 'Dependabot alerts: read' <<<"$OUT" && ! grep -q '^::error' <<<"$OUT" && pass "rate limited once: no ::error line, no permission named" \
  || fail "rate limited once: an ::error line or a permission named" "output: $OUT"

# 5: usage: no repository, or no RENOVATE_TOKEN: exit 2 by name, no request
for half in "no argument" "an empty argument"; do
  fresh
  answer 200 '[]'
  if [ "$half" = "no argument" ]; then
    OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" RENOVATE_TOKEN="$TOKEN" timeout 60 "$CHECK" </dev/null 2>&1); RC=$?
  else
    run ""
  fi
  expect_rc "$half" 2
  grep -q '^::error::check-alert-read: .*usage' <<<"$OUT" && pass "$half: a usage line" || fail "$half: no ::error::check-alert-read: usage line" "output: $OUT"
  expect_calls "$half" 0
done
for half in unset empty; do
  fresh
  answer 200 '[]'
  if [ "$half" = unset ]; then
    OUT=$(env -u RENOVATE_TOKEN PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" GH_TOKEN=ambient-gh GITHUB_TOKEN=ambient-github \
      timeout 60 "$CHECK" acme/dhc </dev/null 2>&1); RC=$?
  else
    OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" RENOVATE_TOKEN="" GH_TOKEN=ambient-gh GITHUB_TOKEN=ambient-github \
      timeout 60 "$CHECK" acme/dhc </dev/null 2>&1); RC=$?
  fi
  expect_rc "RENOVATE_TOKEN $half" 2
  grep -q '^::error::check-alert-read: .*RENOVATE_TOKEN' <<<"$OUT" && pass "RENOVATE_TOKEN $half: named" \
    || fail "RENOVATE_TOKEN $half: no ::error::check-alert-read: line naming RENOVATE_TOKEN" "output: $OUT"
  expect_calls "RENOVATE_TOKEN $half" 0
done

# 6: over every run above: the token was sent, and never shown, neither in the
#    output nor in curl's arguments (a process list shows those)
grep -q 'dependabot/alerts' "$SEEN" && pass "the token: requests were made" || fail "the token: no request was made, so nothing is shown about where the token goes"
! grep -qF -- "$TOKEN" "$SEEN" && pass "the token: never in the output or in curl's arguments" \
  || fail "the token: shown" "$(grep -F -- "$TOKEN" "$SEEN" | head -n 5)"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all check-alert-read tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
