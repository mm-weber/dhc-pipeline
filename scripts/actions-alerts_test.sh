#!/usr/bin/env bash
# Tests for scripts/actions-alerts.sh: the daily rescan's report of the open
# Dependabot alerts in the actions ecosystem (requirements check, finding F14,
# Req 3.14). Renovate maps no alert of the actions ecosystem to a package
# manager, so such an alert opens no fix pull request; this script makes each
# one visible as an issue titled 'actions alert: <package> <GHSA id>' and as
# one line in the report file. A failed alert read fails by name: it is never
# "no alerts".
#
# curl is stubbed on PATH (the alert read, with ALERTS_TOKEN). The stub
# answers a request for https://api.github.com/.../dependabot/alerts from its
# page file ($STUB_DIR/pages/<the url's after= cursor, or first>): line <n>
# answers call <n>, the last line every later call; a line is the status (or
# "network"), the Link header's rel="next" target (or -) and the body,
# tab-separated. The status may carry response headers after it, each behind a
# '|' ("403|x-ratelimit-remaining: 0"). A page without a file is answered 599.
# Every call is logged to $STUB_ARGV (its arguments as given), and to
# $STUB_DIR/auth with the Authorization it carried, read as curl reads it: from
# -H, from -H @<file> or -H @- (stdin), or from a config given with -K <file>
# or -K - (stdin).
#
# gh is stubbed on PATH (the issues, as the rescan's issue scripts reach
# them). 'gh api' and 'gh issue list' print $STUB_DIR/issues.json (the open
# issues as the REST list returns them, number, title, body). 'gh issue
# create' records its title, labels and body as one JSON line in
# $STUB_DIR/created and prints the new issue's url, numbered from 101. 'gh
# issue edit <n>' records its number and body in $STUB_DIR/edited. 'gh label
# create' succeeds. Every call is logged to $STUB_ARGV, prefixed by its
# GH_REPO. Failure seams: STUB_GH_READ_FAIL (every 'gh api' and 'gh issue
# list' call fails), STUB_GH_CREATE_FAIL (every 'gh issue create' fails),
# STUB_GH_EDIT_FAIL (every 'gh issue edit' fails).
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ALERTS="$HERE/actions-alerts.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/pages"
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "${STUB_ARGV}"
out="" hdr="" fmt="" url="" auth="" include="" failflag="" stdin=""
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
    --include) include=1 ;;
    --fail|--fail-with-body) failflag=1 ;;
    --max-time|--connect-timeout|--request|--user-agent|--max-redirs|--proto|--retry|--retry-delay|--retry-max-time) shift ;;
    --*) ;;
    -?*) flags="${1#-}"
      while [ -n "$flags" ]; do
        c="${flags:0:1}"; flags="${flags:1}"
        case "$c" in
          [oDwHXmuKAeb]) if [ -n "$flags" ]; then v="$flags"; flags=""; else v="$2"; shift; fi
            case "$c" in
              o) out="$v" ;; D) hdr="$v" ;; w) fmt="$v" ;; H) header "$v" ;;
              K) if [ "$v" = - ]; then config < <(from_stdin); else config < "$v"; fi ;;
            esac ;;
          i) include=1 ;; f) failflag=1 ;;
        esac
      done ;;
    *) url="$1" ;;
  esac
  shift
done
case "$url" in
  https://api.github.com/*/dependabot/alerts*) ;;
  *) echo "curl stub: unexpected url $url" >&2; exit 64 ;;
esac
printf '%s\t%s\n' "$url" "${auth:-none}" >> "${STUB_DIR}/auth"
key=first; case "$url" in *[?\&]after=*) key="${url#*[?&]after=}"; key="${key%%&*}" ;; esac
echo x >> "${STUB_DIR}/count.$key"; n=$(wc -l < "${STUB_DIR}/count.$key")
status=599 link=- body=""
if [ -e "${STUB_DIR}/pages/$key" ]; then
  line=$(sed -n "${n}p" "${STUB_DIR}/pages/$key"); [ -n "$line" ] || line=$(tail -n 1 "${STUB_DIR}/pages/$key")
  IFS=$'\t' read -r status link body <<<"$line"
fi
extra=""; case "$status" in *'|'*) extra="${status#*|}"; status="${status%%|*}" ;; esac
written() { [ -n "$fmt" ] || return 0; local f="${fmt//'%{http_code}'/$1}"; f="${f//'%{response_code}'/$1}"; printf '%b' "$f"; }
if [ "$status" = network ]; then
  echo "curl: (6) Could not resolve host: api.github.com" >&2; written 000; exit 6
fi
headers=$(printf 'HTTP/2 %s \r\ncontent-type: application/json; charset=utf-8\r\n' "$status"; [ -z "$extra" ] || tr '|' '\n' <<<"$extra" | sed 's/$/\r/'; [ "$link" = - ] || printf 'link: <%s>; rel="next"\r\n' "$link"; printf '\r\nx')
headers="${headers%x}"
[ -n "$hdr" ] && { if [ "$hdr" = - ]; then printf '%s' "$headers"; else printf '%s' "$headers" > "$hdr"; fi; }
if [ -n "$failflag" ] && [ "$status" -ge 400 ]; then
  echo "curl: (22) The requested URL returned error: $status" >&2; written "$status"; exit 22
fi
text=$body; [ -n "$include" ] && text="$headers$body"
if [ -n "$out" ] && [ "$out" != - ]; then printf '%s' "$text" > "$out"; else printf '%s' "$text"; fi
written "$status"
STUB
  cat > "$SB/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf 'gh [GH_REPO=%s] %s\n' "${GH_REPO:-}" "$*" >> "${STUB_ARGV}"
case "${1:-} ${2:-}" in
  "api "* | "issue list")
    if [ -n "${STUB_GH_READ_FAIL:-}" ]; then echo "HTTP 502: Bad Gateway" >&2; exit 1; fi
    expr="."
    while [ $# -gt 0 ]; do case "$1" in --jq|-q) expr="$2"; shift ;; esac; shift; done
    jq -c "$expr" "${STUB_DIR}/issues.json"
    exit $? ;;
  "issue create")
    if [ -n "${STUB_GH_CREATE_FAIL:-}" ]; then echo "HTTP 502: Bad Gateway" >&2; exit 1; fi
    shift 2; title="" body="" labels=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --title|-t) title="$2"; shift ;;
        --body|-b) body="$2"; shift ;;
        --body-file|-F) body=$(cat "$2"); shift ;;
        --label|-l) labels="${labels:+$labels,}$2"; shift ;;
        --repo|-R) shift ;;
      esac
      shift
    done
    jq -cn --arg t "$title" --arg b "$body" --arg l "$labels" '{title: $t, labels: ($l | split(",")), body: $b}' >> "${STUB_DIR}/created"
    echo "https://github.com/acme/dhc/issues/$((100 + $(wc -l < "${STUB_DIR}/created")))"
    exit 0 ;;
  "issue edit")
    if [ -n "${STUB_GH_EDIT_FAIL:-}" ]; then echo "HTTP 502: Bad Gateway" >&2; exit 1; fi
    shift 2; number="" body=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --body|-b) body="$2"; shift ;;
        --body-file|-F) body=$(cat "$2"); shift ;;
        --repo|-R|--title|-t|--add-label|--remove-label) shift ;;
        -*) ;;
        *) [ -n "$number" ] || number="${1##*/}" ;;
      esac
      shift
    done
    jq -cn --arg n "$number" --arg b "$body" '{number: $n, body: $b}' >> "${STUB_DIR}/edited"
    echo "https://github.com/acme/dhc/issues/${number}"
    exit 0 ;;
  "label create") exit 0 ;;
esac
echo "gh stub: unexpected call gh $*" >&2
exit 64
STUB
  chmod +x "$SB/bin/curl" "$SB/bin/gh"
  : > "$SB/argv"; : > "$SB/auth"; : > "$SB/created"; : > "$SB/edited"
  echo '[]' > "$SB/issues.json"
  REPORT="$SB/out/alerts.md"; mkdir -p "$SB/out"
}
page() { # <first|cursor> <status|network> <link target or -> <body>: one more answer for that page
  printf '%s\t%s\t%s\n' "$2" "$3" "$4" >> "$SB/pages/$1"
}
alert() { # <number> <ecosystem> <package> <GHSA id> [severity] [manifest_path] -> one open alert as the REST API returns it
  jq -cn --argjson n "$1" --arg e "$2" --arg p "$3" --arg g "$4" --arg s "${5:-high}" --arg m "${6:-.github/workflows/rescan.yml}" '{
    number: $n, state: "open",
    html_url: ("https://github.com/acme/dhc/security/dependabot/" + ($n | tostring)),
    dependency: {package: {ecosystem: $e, name: $p}, manifest_path: $m, scope: "runtime"},
    security_advisory: {ghsa_id: $g, cve_id: null, summary: ("a flaw in " + $p), severity: $s},
    security_vulnerability: {package: {ecosystem: $e, name: $p}, severity: $s, first_patched_version: {identifier: "4.1.3"}}}'
}
alerts() { jq -cs . ; } # alert lines on stdin -> one page body
next() { printf 'https://api.github.com/repos/acme/dhc/dependabot/alerts?state=open&per_page=100&after=%s' "$1"; } # <cursor>: a Link target
issue() { # <number> <title> [body] -> one open issue as the REST list returns it
  jq -cn --argjson n "$1" --arg t "$2" --arg b "${3:-}" '{number: $n, title: $t, body: $b, state: "open"}'
}
run() { # [args...], default acme/dhc and the report file; the caller's prefix assignments (STUB_GH_*, TOKEN, REPO_ID) reach the stubs
  # GITHUB_REPOSITORY_ID (a runner default) is unset unless the caller gives REPO_ID: the suite reads the same on a runner and here
  local args=("$@"); [ $# -gt 0 ] || args=(acme/dhc "$REPORT")
  local repo_id=(-u GITHUB_REPOSITORY_ID); [ -z "${REPO_ID+x}" ] || repo_id+=("GITHUB_REPOSITORY_ID=$REPO_ID")
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" DHC_RETRY_RESTS="0 0" \
    GH_TOKEN=ambient GITHUB_TOKEN=ambient RENOVATE_TOKEN=ambient-renovate ALERTS_TOKEN="${TOKEN-alerts-secret}" \
    env "${repo_id[@]}" timeout 60 "$ALERTS" "${args[@]}" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
  grep '^curl ' "$SB/argv" >> "$SEEN"
  { printf '%s\n%s\n' "$OUT" "$ERR"; report; } >> "$SEEN_OUT"
}
SEEN=$(mktemp) # every run's curl arguments, over all cases
SEEN_OUT=$(mktemp) # every run's stdout, stderr and report, over all cases
slept_stub() { # a sleep on PATH that only records its rest in $SB/slept
  # shellcheck disable=SC2016  # the stub's own expansion
  printf '#!/usr/bin/env bash\necho "$1" >> "$STUB_DIR/slept"\n' > "$SB/bin/sleep"; chmod +x "$SB/bin/sleep"; : > "$SB/slept"
}
curls() { grep -c '^curl ' "$SB/argv"; }
creates() { grep -c . "$SB/created"; }
edits() { grep -c . "$SB/edited"; }
report() { cat "$REPORT" 2>/dev/null; }
report_lines() { grep -c . "$REPORT" 2>/dev/null || echo 0; }
named() { grep -q '^::error::actions-alerts: ' <<<"$ERR"; }
no_all_clear() { # label: the report does not say there is no alert
  ! report | grep -qiE 'no open' && pass "$1: the report does not say 'no open'" \
    || fail "$1: the report says 'no open' after a failed read" "report: $(report)"
}
TOTAL=$(DHC_RETRY_RESTS="0 0" bash -c 'source "$1"; retry_total' _ "$HERE/definition-lib.sh")
TITLE_DL="actions alert: actions/download-artifact GHSA-aaaa-bbbb-cccc"
TITLE_CO="actions alert: actions/checkout GHSA-dddd-eeee-ffff"

# 1: one open actions alert, no issue for it yet: one issue filed, titled
#    'actions alert: <package> <GHSA id>', labelled security and actions-alert
#    (not cve: the cve issues are the rescan's findings, read by its
#    lifecycle), its body linking the alert; one report line naming it and
#    the issue; exit 0. The alert read carries ALERTS_TOKEN (F14 review: the
#    rescan's own workflow token when it holds 'vulnerability-alerts: read',
#    else a PAT), never RENOVATE_TOKEN, GH_TOKEN or GITHUB_TOKEN, and asks for
#    the open alerts of the repository given.
fresh
page first 200 - "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
run
[ "$RC" -eq 0 ] && pass "one alert: exit 0" || fail "one alert: rc=$RC, want 0" "stderr: $ERR" "calls: $(cat "$SB/argv")"
[ "$(creates)" -eq 1 ] && [ "$(jq -r .title "$SB/created" 2>/dev/null)" = "$TITLE_DL" ] \
  && pass "one alert: one issue filed, titled '$TITLE_DL'" \
  || fail "one alert: not one issue titled '$TITLE_DL'" "created: $(cat "$SB/created")" "stderr: $ERR"
for want in security actions-alert; do
  [ "$(creates)" -eq 1 ] && jq -e --arg l "$want" '.labels | index($l)' "$SB/created" >/dev/null 2>&1 && pass "one alert: the issue is labelled $want" \
    || fail "one alert: the issue is not labelled $want" "created: $(cat "$SB/created")"
done
[ "$(creates)" -eq 1 ] && ! jq -e '.labels | index("cve")' "$SB/created" >/dev/null 2>&1 && pass "one alert: the issue is not labelled cve" \
  || fail "one alert: no issue, or the issue is labelled cve" "created: $(cat "$SB/created")"
FIRST_CREATE=$(grep -n ' issue create' "$SB/argv" | head -n 1 | cut -d: -f1)
LABEL_CREATE=$(grep -n ' label create actions-alert' "$SB/argv" | head -n 1 | cut -d: -f1)
[ -n "$LABEL_CREATE" ] && [ -n "$FIRST_CREATE" ] && [ "$LABEL_CREATE" -lt "$FIRST_CREATE" ] \
  && pass "one alert: the actions-alert label is created before the issue" \
  || fail "one alert: no 'gh label create actions-alert' before the first 'gh issue create'" "calls: $(cat "$SB/argv")"
jq -r .body "$SB/created" 2>/dev/null | grep -qF 'https://github.com/acme/dhc/security/dependabot/3' \
  && pass "one alert: the issue body links the alert" || fail "one alert: the issue body does not link the alert" "created: $(cat "$SB/created")"
grep ' issue create' "$SB/argv" | grep -q 'acme/dhc' && pass "one alert: the issue is filed in acme/dhc" \
  || fail "one alert: 'gh issue create' does not name acme/dhc (--repo or GH_REPO)" "calls: $(cat "$SB/argv")"
[ "$(report_lines)" -eq 1 ] && report | grep -qF "actions/download-artifact" && report | grep -qF "GHSA-aaaa-bbbb-cccc" \
  && report | grep -qE '(#|/issues/)101([^0-9]|$)' \
  && pass "one alert: one report line naming the package, the GHSA id and issue 101" \
  || fail "one alert: the report is not one line naming the package, the GHSA id and issue 101" "report: $(report)" "stderr: $ERR"
FIRST_URL=$(head -n 1 "$SB/auth" | cut -f1)
grep -qE '^https://api\.github\.com/repos/acme/dhc/dependabot/alerts\?' <<<"$FIRST_URL" && grep -qE '[?&]state=open(&|$)' <<<"$FIRST_URL" \
  && pass "one alert: the read asks repos/acme/dhc/dependabot/alerts with state=open" \
  || fail "one alert: the read does not ask repos/acme/dhc/dependabot/alerts with state=open" "got: $FIRST_URL"
AUTH=$(cut -f2 "$SB/auth")
grep -q 'alerts-secret' <<<"$AUTH" && ! grep -q 'ambient' <<<"$AUTH" \
  && pass "one alert: the read carries ALERTS_TOKEN, not RENOVATE_TOKEN, GH_TOKEN or GITHUB_TOKEN" \
  || fail "one alert: the read does not carry ALERTS_TOKEN alone" "authorization: $AUTH"

# 2: an issue with the exact title is open: it is updated in place (its body
#    links the alert), no second issue is filed. Another open issue whose
#    title only holds a second alert's title ('Re: ...') is not that alert's
#    issue: the second alert gets its own. The lookup is the REST list of
#    open issues, not a search.
fresh
{ alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc; alert 4 actions actions/checkout GHSA-dddd-eeee-ffff critical; } | alerts > "$SB/page"
page first 200 - "$(cat "$SB/page")"
{ issue 7 "$TITLE_DL" "old body"; issue 9 "Re: $TITLE_CO" "a question"; } | jq -s . > "$SB/issues.json"
run
[ "$RC" -eq 0 ] && pass "existing issue: exit 0" || fail "existing issue: rc=$RC, want 0" "stderr: $ERR" "calls: $(cat "$SB/argv")"
[ "$(edits)" -eq 1 ] && [ "$(jq -r .number "$SB/edited")" = 7 ] && jq -r .body "$SB/edited" | grep -qF 'https://github.com/acme/dhc/security/dependabot/3' \
  && pass "existing issue: #7 is edited, its body linking the alert" \
  || fail "existing issue: #7 is not the one issue edited with the alert's link" "edited: $(cat "$SB/edited")" "stderr: $ERR"
[ "$(creates)" -eq 1 ] && [ "$(jq -r .title "$SB/created")" = "$TITLE_CO" ] \
  && pass "existing issue: one issue filed, for the second alert only ('Re: ...' is not its issue)" \
  || fail "existing issue: want one issue filed, titled '$TITLE_CO'" "created: $(cat "$SB/created")"
[ "$(report_lines)" -eq 2 ] && report | grep -F 'GHSA-aaaa-bbbb-cccc' | grep -qE '(#|/issues/)7([^0-9]|$)' \
  && report | grep -F 'GHSA-dddd-eeee-ffff' | grep -qE '(#|/issues/)101([^0-9]|$)' \
  && pass "existing issue: two report lines, the first alert with #7, the second with #101" \
  || fail "existing issue: the report is not two lines naming #7 and #101" "report: $(report)"
grep -qE '^gh .* (api|issue list)' "$SB/argv" && ! grep -E '^gh ' "$SB/argv" | grep -qE -- '--search|search/issues' \
  && pass "existing issue: the open issues are read, not searched" \
  || fail "existing issue: the open issues are not read, or a gh call searches" "calls: $(cat "$SB/argv")"

# 3: the alerts come on two pages (the Link header's rel="next"): both are
#    read and both filed
fresh
page first 200 "$(next CUR2)" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
page CUR2 200 - "$(alert 4 actions actions/checkout GHSA-dddd-eeee-ffff | alerts)"
run
[ "$RC" -eq 0 ] && pass "two pages: exit 0" || fail "two pages: rc=$RC, want 0" "stderr: $ERR" "calls: $(cat "$SB/argv")"
[ "$(curls)" -eq 2 ] && pass "two pages: the alerts are asked twice, one call per page" || fail "two pages: $(curls) alert call(s), want 2" "calls: $(cat "$SB/argv")"
[ "$(jq -rs 'map(.title) | sort | join("|")' "$SB/created")" = "$TITLE_CO|$TITLE_DL" ] \
  && pass "two pages: both alerts filed" || fail "two pages: not both alerts filed" "created: $(cat "$SB/created")"
[ "$(report_lines)" -eq 2 ] && pass "two pages: two report lines" || fail "two pages: $(report_lines) report line(s), want 2" "report: $(report)"

# 4: alerts of other ecosystems are Renovate's (it opens their fixes): no
#    issue, no report line. With no actions alert left the report is one line
#    saying there is no open actions alert, exit 0. No alert at all: the same.
for half in "other ecosystems only" "no alert at all"; do
  fresh
  case "$half" in
    "other ecosystems only") page first 200 - "$({ alert 5 npm left-pad GHSA-1111-2222-3333; alert 6 pip requests GHSA-4444-5555-6666; } | alerts)" ;;
    "no alert at all") page first 200 - '[]' ;;
  esac
  run
  [ "$RC" -eq 0 ] && pass "$half: exit 0" || fail "$half: rc=$RC, want 0" "stderr: $ERR" "calls: $(cat "$SB/argv")"
  [ "$(creates)" -eq 0 ] && [ "$(edits)" -eq 0 ] && pass "$half: no issue filed or edited" \
    || fail "$half: an issue filed or edited" "created: $(cat "$SB/created")" "edited: $(cat "$SB/edited")"
  [ "$(report_lines)" -eq 1 ] && report | grep -qiE 'no open .*actions' && ! report | grep -qE 'left-pad|requests|GHSA' \
    && pass "$half: one report line saying there is no open actions alert" \
    || fail "$half: the report is not one line saying there is no open actions alert" "report: $(report)" "stderr: $ERR"
done

# 5: a failed alert read fails by name, exit 1, after every attempt; it is
#    never "no alerts". (a) the API is down (502 on every attempt); (b) the
#    token is refused (403 without rate-limit headers, 401, 404): the error
#    names both ways out, the workflow token's 'vulnerability-alerts: read'
#    and the PAT's 'Dependabot alerts: read' (F14 review);
#    (c) a 200 that is no JSON array; (d) a network failure: none of them
#    files or edits an issue. (e) the second page fails after the first was
#    served: it is tried as often as the first would be.
for half in "502 on every attempt" "403 refused" "401 refused" "404 refused" "200 not an array" "network" "second page fails"; do
  fresh
  case "$half" in
    "502 on every attempt") page first 502 - '{"message":"Server Error"}' ;;
    "403 refused") page first 403 - '{"message":"Resource not accessible by personal access token","documentation_url":"https://docs.github.com/rest/dependabot/alerts","status":"403"}' ;;
    "401 refused") page first 401 - '{"message":"Bad credentials","documentation_url":"https://docs.github.com/rest","status":"401"}' ;;
    "404 refused") page first 404 - '{"message":"Not Found","documentation_url":"https://docs.github.com/rest/dependabot/alerts","status":"404"}' ;;
    "200 not an array") page first 200 - '{"message":"Moved"}' ;;
    "network") page first network - - ;;
    "second page fails") page first 200 "$(next CUR2)" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"; page CUR2 502 - '{"message":"Server Error"}' ;;
  esac
  run
  [ "$RC" -eq 1 ] && pass "$half: exit 1" || fail "$half: rc=$RC, want 1" "stderr: $ERR" "report: $(report)"
  named && pass "$half: named on stderr (::error::actions-alerts:)" || fail "$half: no ::error::actions-alerts: line on stderr" "stderr: $ERR"
  no_all_clear "$half"
  case "$half" in
    "second page fails")
      [ "$(grep -c 'after=CUR2' "$SB/auth")" -eq "$TOTAL" ] && pass "$half: the second page asked $TOTAL times" \
        || fail "$half: the second page asked $(grep -c 'after=CUR2' "$SB/auth") time(s), want $TOTAL" "calls: $(cat "$SB/argv")" ;;
    *)
      [ "$(creates)" -eq 0 ] && [ "$(edits)" -eq 0 ] && pass "$half: no issue filed or edited" \
        || fail "$half: an issue filed or edited" "created: $(cat "$SB/created")"
      [ "$(curls)" -eq "$TOTAL" ] && pass "$half: the read tried $TOTAL times" || fail "$half: $(curls) alert call(s), want $TOTAL" "calls: $(cat "$SB/argv")" ;;
  esac
  case "$half" in
    *refused) code="${half%% *}"
      grep '^::error::actions-alerts: ' <<<"$ERR" | grep -q "$code" && pass "$half: the error names HTTP $code" \
      || fail "$half: the error does not name $code" "stderr: $ERR"
      line=$(grep '^::error::actions-alerts: ' <<<"$ERR")
      grep -qF "'vulnerability-alerts: read'" <<<"$line" && grep -qF "'Dependabot alerts: read'" <<<"$line" && ! grep -qi 'rate limit' <<<"$ERR" \
        && pass "$half: the permission error names 'vulnerability-alerts: read' (workflow token) and 'Dependabot alerts: read' (PAT), no rate limit" \
        || fail "$half: the error does not name both 'vulnerability-alerts: read' and 'Dependabot alerts: read'" "stderr: $ERR" ;;
  esac
done

# 6: one failed attempt, then the answer: the read is tried again and the
#    alert is filed
fresh
page first 502 - '{"message":"Server Error"}'
page first 200 - "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
run
[ "$RC" -eq 0 ] && [ "$(curls)" -eq 2 ] && [ "$(creates)" -eq 1 ] && pass "retried read: exit 0, two calls, the alert filed" \
  || fail "retried read: want exit 0, two alert calls, one issue" "rc=$RC" "calls: $(cat "$SB/argv")" "created: $(cat "$SB/created")" "stderr: $ERR"

# 7: the open issues cannot be read (gh fails on every attempt): exit 1 by
#    name, no issue filed (an unread list would file a duplicate)
fresh
page first 200 - "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
STUB_GH_READ_FAIL=1 run
[ "$RC" -eq 1 ] && named && [ "$(creates)" -eq 0 ] && pass "issue read fails: exit 1 by name, no issue filed" \
  || fail "issue read fails: want exit 1, an ::error::actions-alerts: line and no issue filed" "rc=$RC" "stderr: $ERR" "created: $(cat "$SB/created")"

# 8: an issue that cannot be filed fails the run by name, exit 1
fresh
page first 200 - "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
STUB_GH_CREATE_FAIL=1 run
[ "$RC" -eq 1 ] && named && pass "issue create fails: exit 1 by name" \
  || fail "issue create fails: want exit 1 and an ::error::actions-alerts: line" "rc=$RC" "stderr: $ERR"

# 9: ALERTS_TOKEN empty: the read is not asked anonymously, nor with
#    RENOVATE_TOKEN (set here); exit 2 naming ALERTS_TOKEN, nothing reported
#    as clear
fresh
page first 200 - '[]'
TOKEN="" run
[ "$RC" -eq 2 ] && [ "$(curls)" -eq 0 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -q ALERTS_TOKEN \
  && pass "no token: exit 2 naming ALERTS_TOKEN, the API not asked" \
  || fail "no token: want exit 2, an ::error::actions-alerts: line naming ALERTS_TOKEN, no alert call" "rc=$RC" "stderr: $ERR" "calls: $(cat "$SB/argv")"
no_all_clear "no token"

# 10: usage: not exactly two arguments is exit 2, nothing asked
for args in none one; do
  fresh
  if [ "$args" = none ]; then set --; else set -- acme/dhc; fi
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" ALERTS_TOKEN=alerts-secret "$ALERTS" "$@" 2>"$SB/stderr"); RC=$?
  [ "$RC" -eq 2 ] && [ ! -s "$SB/argv" ] && pass "usage, $args argument: exit 2, nothing asked" \
    || fail "usage, $args argument: want exit 2 and no call" "rc=$RC" "calls: $(cat "$SB/argv")"
done

# 11: a rate limit is not a missing permission (F14 follow-up). GitHub answers
#     403 or 429 with x-ratelimit-remaining: 0, or with a Retry-After header,
#     when the token's budget is spent (as at 03:00 UTC): the read is retried
#     like a 5xx, each rest the Retry-After when there is one, and then fails
#     by name as a rate limit, never as "Dependabot alerts: read". A plain 403
#     stays the permission error (case 5).
while IFS='|' read -r label code headers; do
  fresh; slept_stub
  page first "$code|$headers" - '{"message":"API rate limit exceeded for user ID 1.","documentation_url":"https://docs.github.com/rest/overview/rate-limits-for-the-rest-api","status":"'"$code"'"}'
  run
  [ "$RC" -eq 1 ] && pass "$label: exit 1" || fail "$label: rc=$RC, want 1" "stderr: $ERR"
  [ "$(grep -c '^::error::actions-alerts: ' <<<"$ERR")" -eq 1 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qi 'rate limit' \
    && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -q "$code" \
    && pass "$label: one ::error::actions-alerts: line naming the rate limit and HTTP $code" \
    || fail "$label: no one ::error::actions-alerts: line naming the rate limit and $code" "stderr: $ERR"
  ! grep -qF 'Dependabot alerts: read' <<<"$ERR" && ! grep -qF 'vulnerability-alerts: read' <<<"$ERR" && pass "$label: not reported as a missing permission" \
    || fail "$label: reported as a missing permission" "stderr: $ERR"
  [ "$(curls)" -eq "$TOTAL" ] && pass "$label: the read tried $TOTAL times" || fail "$label: $(curls) alert call(s), want $TOTAL" "calls: $(cat "$SB/argv")"
  [ "$(creates)" -eq 0 ] && [ "$(edits)" -eq 0 ] && pass "$label: no issue filed or edited" \
    || fail "$label: an issue filed or edited" "created: $(cat "$SB/created")"
  no_all_clear "$label"
  case "$headers" in
    [Rr]etry-[Aa]fter:*) WANT=$(for _ in $(seq 2 "$TOTAL"); do echo 7; done | paste -sd' ')
      SLEPT=$(paste -sd' ' "$SB/slept")
      [ "$SLEPT" = "$WANT" ] && pass "$label: each rest is the Retry-After ($WANT)" \
        || fail "$label: rested '$SLEPT', want '$WANT'" "stderr: $ERR" ;;
  esac
done <<'ANSWERS'
403, x-ratelimit-remaining: 0|403|x-ratelimit-remaining: 0
429, x-ratelimit-remaining: 0|429|X-RateLimit-Remaining: 0
403, Retry-After|403|retry-after: 7
429, Retry-After|429|Retry-After: 7
ANSWERS
#     a rate limit that passes: the alert behind it is read and filed, the
#     retry line names the Retry-After and no permission
fresh; slept_stub
page first '403|retry-after: 7' - '{"message":"You have exceeded a secondary rate limit."}'
page first 200 - "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
run
[ "$RC" -eq 0 ] && [ "$(curls)" -eq 2 ] && [ "$(creates)" -eq 1 ] && pass "rate limited once: exit 0, two calls, the alert filed" \
  || fail "rate limited once: want exit 0, two alert calls, one issue" "rc=$RC" "calls: $(cat "$SB/argv")" "stderr: $ERR"
[ "$(grep -cE "in 7s, as Retry-After asks \(attempt 2 of $TOTAL\): .*403" <<<"$ERR")" -eq 1 ] && [ "$(paste -sd' ' "$SB/slept")" = 7 ] \
  && pass "rate limited once: one retry line, resting the 7s Retry-After asks" \
  || fail "rate limited once: no one retry line resting 7s as Retry-After asks" "slept: $(paste -sd' ' "$SB/slept")" "stderr: $ERR"
! grep -qF 'Dependabot alerts: read' <<<"$ERR" && pass "rate limited once: no permission named" \
  || fail "rate limited once: a permission is named for a rate limit" "stderr: $ERR"

# 12: over every run above: the token was sent, and never in curl's arguments
#     (a process list on the runner shows those); it goes on stdin (-H @-) or
#     in a config on stdin
grep -q 'dependabot/alerts' "$SEEN" && pass "the token: requests were made" || fail "the token: no request was made, so nothing is shown about where the token goes"
! grep -qF -- 'alerts-secret' "$SEEN" && pass "the token: never in curl's arguments" \
  || fail "the token: in curl's arguments" "$(grep -F -- 'alerts-secret' "$SEEN" | head -n 3)"
! grep -qF -- 'alerts-secret' "$SEEN_OUT" && pass "the token: never in the output (stdout, stderr, report)" \
  || fail "the token: in the output" "$(grep -F -- 'alerts-secret' "$SEEN_OUT" | head -n 3)"

# 13: F14 review. Dependabot opens one alert per workflow file (its
#     manifest_path), so one advisory on actions/checkout pinned in three
#     workflow files is three alerts. They are one finding: the alerts are
#     grouped by (package, GHSA id) before filing, one issue per group, its
#     body listing every alert of the group (its link and its manifest_path),
#     and one report line per group naming every file. The same package under
#     another GHSA id is another group.
F_RESCAN=".github/workflows/rescan.yml" F_BUILD=".github/workflows/build.yml" F_RELEASE=".github/workflows/release.yml"
TITLE_CO2="actions alert: actions/checkout GHSA-9999-8888-7777"
fresh
{ alert 4 actions actions/checkout GHSA-dddd-eeee-ffff critical "$F_RESCAN"
  alert 5 actions actions/checkout GHSA-dddd-eeee-ffff critical "$F_BUILD"
  alert 6 actions actions/checkout GHSA-dddd-eeee-ffff critical "$F_RELEASE"
  alert 8 actions actions/checkout GHSA-9999-8888-7777 low "$F_BUILD"
  alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc high "$F_RELEASE"; } | alerts > "$SB/page"
page first 200 - "$(cat "$SB/page")"
run
[ "$RC" -eq 0 ] && pass "one advisory in three files: exit 0" || fail "one advisory in three files: rc=$RC, want 0" "stderr: $ERR" "calls: $(cat "$SB/argv")"
[ "$(creates)" -eq 3 ] && [ "$(jq -rs 'map(.title) | sort | join("|")' "$SB/created")" = "$TITLE_CO2|$TITLE_CO|$TITLE_DL" ] \
  && pass "one advisory in three files: three issues, one per (package, GHSA id)" \
  || fail "one advisory in three files: want three issues, titled '$TITLE_CO', '$TITLE_CO2' and '$TITLE_DL'" "titles: $(jq -r .title "$SB/created" | paste -sd'|')"
CO_BODY=$(jq -r --arg t "$TITLE_CO" 'select(.title == $t) | .body' "$SB/created" 2>/dev/null)
missing=""
for n in 4 5 6; do grep -qF "https://github.com/acme/dhc/security/dependabot/$n" <<<"$CO_BODY" || missing="$missing alert-$n"; done
for f in "$F_RESCAN" "$F_BUILD" "$F_RELEASE"; do grep -qF "$f" <<<"$CO_BODY" || missing="$missing $f"; done
[ "$(jq -r --arg t "$TITLE_CO" 'select(.title == $t) | .title' "$SB/created" 2>/dev/null | grep -c .)" -eq 1 ] && [ -z "$missing" ] \
  && pass "one advisory in three files: its one issue lists the three alerts' links and files" \
  || fail "one advisory in three files: no one issue listing alerts 4, 5, 6 and their three files" "missing:$missing" "bodies: $(cat "$SB/created")"
CO_BODY2=$(jq -r --arg t "$TITLE_CO2" 'select(.title == $t) | .body' "$SB/created" 2>/dev/null)
grep -qF "https://github.com/acme/dhc/security/dependabot/8" <<<"$CO_BODY2" && ! grep -qE 'dependabot/[456]([^0-9]|$)' <<<"$CO_BODY2" \
  && pass "one advisory in three files: the other GHSA id's issue lists its own alert only" \
  || fail "one advisory in three files: the issue for GHSA-9999-8888-7777 does not list alert 8 alone" "body: $CO_BODY2"
CO_LINE=$(report | grep -F 'GHSA-dddd-eeee-ffff')
[ "$(report_lines)" -eq 3 ] && [ "$(grep -c . <<<"$CO_LINE")" -eq 1 ] \
  && grep -qF "$F_RESCAN" <<<"$CO_LINE" && grep -qF "$F_BUILD" <<<"$CO_LINE" && grep -qF "$F_RELEASE" <<<"$CO_LINE" \
  && pass "one advisory in three files: three report lines, the advisory's one line naming the three files" \
  || fail "one advisory in three files: want three report lines, GHSA-dddd-eeee-ffff on one line naming $F_RESCAN, $F_BUILD and $F_RELEASE" "report: $(report)"

# 14: two runs in a row on the grouped alerts edit the same one issue, once a
#     run, with the same body: no run flips the issue between files.
fresh
{ alert 4 actions actions/checkout GHSA-dddd-eeee-ffff critical "$F_RESCAN"
  alert 5 actions actions/checkout GHSA-dddd-eeee-ffff critical "$F_BUILD"
  alert 6 actions actions/checkout GHSA-dddd-eeee-ffff critical "$F_RELEASE"; } | alerts > "$SB/page"
page first 200 - "$(cat "$SB/page")"
issue 7 "$TITLE_CO" "old body" | jq -s . > "$SB/issues.json"
run; RC1=$RC
run; RC2=$RC
[ "$RC1" -eq 0 ] && [ "$RC2" -eq 0 ] && pass "two runs: both exit 0" || fail "two runs: rc=$RC1 then $RC2, want 0 and 0" "stderr: $ERR"
[ "$(creates)" -eq 0 ] && [ "$(edits)" -eq 2 ] && [ "$(jq -r .number "$SB/edited" | sort -u | paste -sd' ')" = 7 ] \
  && pass "two runs: #7 edited once a run, no issue filed" \
  || fail "two runs: want #7 edited twice in all and no issue filed" "edited numbers: $(jq -r .number "$SB/edited" | paste -sd' ')" "created: $(cat "$SB/created")"
[ "$(edits)" -ge 1 ] && [ "$(jq -s 'map(.body) | unique | length' "$SB/edited")" -eq 1 ] \
  && jq -r .body "$SB/edited" | grep -qF "$F_RESCAN" && jq -r .body "$SB/edited" | grep -qF "$F_BUILD" && jq -r .body "$SB/edited" | grep -qF "$F_RELEASE" \
  && pass "two runs: every edit writes the same body, naming the three files" \
  || fail "two runs: the edits write different bodies, or a body does not name the three files" "edited: $(cat "$SB/edited")"

# 15: the issue read's limit (pinned): exactly 1000 open issues listed is no
#     answer (the list may be cut, so an issue could be filed twice): exit 1 by
#     name, no issue filed or edited, no report; 999 is an answer.
for n in 1000 999; do
  fresh
  page first 200 - "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
  jq -n --argjson n "$n" '[range(1; $n + 1) | {number: ., title: ("other issue " + tostring), body: "", state: "open"}]' > "$SB/issues.json"
  run
  if [ "$n" = 1000 ]; then
    [ "$RC" -eq 1 ] && named && [ "$(creates)" -eq 0 ] && [ "$(edits)" -eq 0 ] && [ ! -e "$REPORT" ] \
      && pass "1000 open issues: exit 1 by name, no issue filed or edited, no report" \
      || fail "1000 open issues: want exit 1, an ::error::actions-alerts: line, no issue filed or edited and no report" "rc=$RC" "stderr: $ERR" "created: $(cat "$SB/created")" "report: $(report)"
  else
    [ "$RC" -eq 0 ] && [ "$(creates)" -eq 1 ] && pass "999 open issues: an answer, the alert filed" \
      || fail "999 open issues: want exit 0 and one issue filed" "rc=$RC" "stderr: $ERR"
  fi
done

# 16: a page link that cannot be followed (pinned) fails by name, exit 1, no
#     issue filed or edited, no report: (a) the second page's Link points back
#     to the first page, already read; (b) the first page's Link leaves the
#     alert list (another repository's alerts), and that url is never asked.
for half in "link back to a page already read" "link leaving the alert list"; do
  fresh
  case "$half" in
    "link back to a page already read")
      page first 200 "$(next CUR2)" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
      page CUR2 200 "https://api.github.com/repos/acme/dhc/dependabot/alerts?state=open&per_page=100" "$(alert 4 actions actions/checkout GHSA-dddd-eeee-ffff | alerts)"
      WANT_MSG="already read" ;;
    "link leaving the alert list")
      page first 200 "https://api.github.com/repos/acme/other/dependabot/alerts?state=open&per_page=100&after=X" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
      WANT_MSG="leaves the alert list" ;;
  esac
  run
  [ "$RC" -eq 1 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF "$WANT_MSG" \
    && pass "$half: exit 1, the ::error::actions-alerts: line names '$WANT_MSG'" \
    || fail "$half: want exit 1 and an ::error::actions-alerts: line naming '$WANT_MSG'" "rc=$RC" "stderr: $ERR"
  [ "$(creates)" -eq 0 ] && [ "$(edits)" -eq 0 ] && [ ! -e "$REPORT" ] && pass "$half: no issue filed or edited, no report" \
    || fail "$half: an issue filed or edited, or a report written" "created: $(cat "$SB/created")" "report: $(report)"
  case "$half" in
    "link leaving the alert list") ! grep -qF 'acme/other' "$SB/auth" && pass "$half: the foreign url is never asked" \
      || fail "$half: the foreign url was asked" "auth: $(cat "$SB/auth")" ;;
  esac
done

# 17: an issue that cannot be edited or filed fails the run (exit 1, by name)
#     and no report is written: a report would read as every alert handled.
#     Two groups: download-artifact has issue #7, checkout has none.
for half in "edit fails" "create fails"; do
  fresh
  { alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc; alert 4 actions actions/checkout GHSA-dddd-eeee-ffff critical; } | alerts > "$SB/page"
  page first 200 - "$(cat "$SB/page")"
  issue 7 "$TITLE_DL" "old body" | jq -s . > "$SB/issues.json"
  case "$half" in
    "edit fails") STUB_GH_EDIT_FAIL=1 run; WANT_MSG="#7" ;;
    "create fails") STUB_GH_CREATE_FAIL=1 run; WANT_MSG="$TITLE_CO" ;;
  esac
  [ "$RC" -eq 1 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF "$WANT_MSG" \
    && pass "$half: exit 1, the ::error::actions-alerts: line names '$WANT_MSG'" \
    || fail "$half: want exit 1 and an ::error::actions-alerts: line naming '$WANT_MSG'" "rc=$RC" "stderr: $ERR"
  [ ! -e "$REPORT" ] && pass "$half: no report written" || fail "$half: a report was written after a failure" "report: $(report)"
done

# 18: rescan run 47359767343 (2026-12-04, scheduled) failed on 'a Link header
#     that leaves the alert list': GitHub's Link for this endpoint names the
#     repository by its numeric id (/repositories/<id>/dependabot/alerts, a
#     cursor in after=), not by owner/repo. (a) the first request asks
#     ecosystem=actions, state=open kept; (b) a next link on the same scheme
#     and host whose path is /repositories/<GITHUB_REPOSITORY_ID>/dependabot/alerts
#     is read; (c) any other id, host, endpoint or http is refused by name and
#     never asked; (d) with GITHUB_REPOSITORY_ID unset the id form is refused,
#     the refusal naming GITHUB_REPOSITORY_ID; (e) an id-form link back to a
#     page already read is still refused.
ID_PAGE="https://api.github.com/repositories/123456789/dependabot/alerts?state=open&per_page=100&after=Y3Vyc29yOnYyOpK0"
fresh
page first 200 "$ID_PAGE" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
page Y3Vyc29yOnYyOpK0 200 - "$(alert 4 actions actions/checkout GHSA-dddd-eeee-ffff | alerts)"
REPO_ID=123456789 run
FIRST_URL=$(head -n 1 "$SB/auth" | cut -f1)
grep -qE '^https://api\.github\.com/repos/acme/dhc/dependabot/alerts\?' <<<"$FIRST_URL" && grep -qE '[?&]ecosystem=actions(&|$)' <<<"$FIRST_URL" \
  && grep -qE '[?&]state=open(&|$)' <<<"$FIRST_URL" \
  && pass "repository-id link: the first request asks ecosystem=actions and state=open" \
  || fail "repository-id link: the first request does not ask ecosystem=actions and state=open" "got: $FIRST_URL"
[ "$RC" -eq 0 ] && [ "$(curls)" -eq 2 ] && [ "$(sed -n 2p "$SB/auth" | cut -f1)" = "$ID_PAGE" ] \
  && pass "repository-id link: GITHUB_REPOSITORY_ID=123456789, the second page at /repositories/123456789/... is read, exit 0" \
  || fail "repository-id link: want exit 0 and the second call to $ID_PAGE" "rc=$RC" "stderr: $ERR" "asked: $(cut -f1 "$SB/auth")"
[ "$(jq -rs 'map(.title) | sort | join("|")' "$SB/created")" = "$TITLE_CO|$TITLE_DL" ] && [ "$(report_lines)" -eq 2 ] \
  && pass "repository-id link: both pages' alerts filed and reported" \
  || fail "repository-id link: not both alerts filed and reported" "created: $(cat "$SB/created")" "report: $(report)"
while IFS='|' read -r label link; do
  fresh
  page first 200 "$link" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
  REPO_ID=123456789 run
  [ "$RC" -eq 1 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF "leaves the alert list" \
    && pass "$label: exit 1, the ::error::actions-alerts: line names 'leaves the alert list'" \
    || fail "$label: want exit 1 and an ::error::actions-alerts: line naming 'leaves the alert list'" "rc=$RC" "stderr: $ERR"
  [ "$(cut -f1 "$SB/auth" | sort -u | grep -c .)" -eq 1 ] && [ "$(creates)" -eq 0 ] && [ ! -e "$REPORT" ] \
    && pass "$label: the link is never asked, no issue filed, no report" \
    || fail "$label: the link was asked, or an issue filed or a report written" "asked: $(cut -f1 "$SB/auth" | sort -u)" "created: $(cat "$SB/created")"
done <<'LINKS'
another repository id (987654321)|https://api.github.com/repositories/987654321/dependabot/alerts?state=open&per_page=100&after=Y3Vyc29yOnYyOpK0
an id the right id begins (1234567890)|https://api.github.com/repositories/1234567890/dependabot/alerts?state=open&per_page=100&after=Y3Vyc29yOnYyOpK0
another host|https://api.example.com/repositories/123456789/dependabot/alerts?state=open&per_page=100&after=Y3Vyc29yOnYyOpK0
another endpoint|https://api.github.com/repositories/123456789/issues?state=open&per_page=100&after=Y3Vyc29yOnYyOpK0
a path below the alert list|https://api.github.com/repositories/123456789/dependabot/alerts/5?state=open&after=Y3Vyc29yOnYyOpK0
http|http://api.github.com/repositories/123456789/dependabot/alerts?state=open&per_page=100&after=Y3Vyc29yOnYyOpK0
LINKS
fresh
page first 200 "$ID_PAGE" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
run
[ "$RC" -eq 1 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF "leaves the alert list" && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF GITHUB_REPOSITORY_ID \
  && [ "$(cut -f1 "$SB/auth" | sort -u | grep -c .)" -eq 1 ] && [ "$(creates)" -eq 0 ] && [ ! -e "$REPORT" ] \
  && pass "GITHUB_REPOSITORY_ID unset: the id-form link is refused, the error names GITHUB_REPOSITORY_ID, never asked" \
  || fail "GITHUB_REPOSITORY_ID unset: want exit 1, an ::error::actions-alerts: line naming 'leaves the alert list' and GITHUB_REPOSITORY_ID, the link never asked" "rc=$RC" "stderr: $ERR" "asked: $(cut -f1 "$SB/auth" | sort -u)"
fresh
page first 200 "$ID_PAGE" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
page Y3Vyc29yOnYyOpK0 200 "$ID_PAGE" "$(alert 4 actions actions/checkout GHSA-dddd-eeee-ffff | alerts)"
REPO_ID=123456789 run
[ "$RC" -eq 1 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF "already read" && [ "$(creates)" -eq 0 ] && [ ! -e "$REPORT" ] \
  && pass "repository-id link back to a page already read: exit 1 naming 'already read', no issue, no report" \
  || fail "repository-id link back to a page already read: want exit 1 and an ::error::actions-alerts: line naming 'already read'" "rc=$RC" "stderr: $ERR"

# 19: a refused next-page link is named (rescan run 47359767343 logged four
#     'a Link header that leaves the alert list' lines and no url, so nobody
#     could see which link GitHub sent). Every refusal of a rel="next" link
#     names the refused url: the ::error::actions-alerts: line and every
#     retrying line that gives the refusal carry it, e.g. 'a Link header that
#     leaves the alert list: https://api.example.com/repositories/123456789/...'.
#     (a) another repository, (b) another host on the id form, (c) the id form
#     with GITHUB_REPOSITORY_ID unset, (d) a link back to a page already read.
#     (e) a link that is not printable ASCII (an escape sequence, a non-ASCII
#     letter) is named '<unprintable link>' and none of its bytes is printed.
#     No token and no header other than the url is printed.
while IFS='|' read -r label repo_id want link; do
  fresh
  case "$label" in
    "page already read")
      page first 200 "$(next CUR2)" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
      page CUR2 200 "$(next CUR3)" "$(alert 4 actions actions/checkout GHSA-dddd-eeee-ffff | alerts)"
      page CUR3 200 "$(next CUR2)" "$(alert 5 actions actions/cache GHSA-gggg-hhhh-iiii | alerts)"
      link=$(next CUR2) ;;
    *) page first 200 "$link" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)" ;;
  esac
  if [ "$repo_id" = - ]; then run; else REPO_ID="$repo_id" run; fi
  ERRLINE=$(grep '^::error::actions-alerts: ' <<<"$ERR")
  [ "$RC" -eq 1 ] && grep -qF "$want" <<<"$ERRLINE" && grep -qF "$link" <<<"$ERRLINE" \
    && ! grep -F "$want" <<<"$ERR" | grep -vqF "$link" \
    && pass "named refusal, $label: the ::error:: line and every retrying line name '$want' and the url" \
    || fail "named refusal, $label: want exit 1 and every line naming '$want' to name $link" "rc=$RC" "stderr: $ERR"
  ! grep -qF -- 'alerts-secret' <<<"$OUT$ERR" && ! grep -qiE 'rel=|content-type|authorization|bearer' <<<"$ERR" \
    && pass "named refusal, $label: no token and no other header printed" \
    || fail "named refusal, $label: a token or another header printed" "stderr: $ERR"
done <<'LINKS'
another repository|-|leaves the alert list|https://api.github.com/repos/acme/other/dependabot/alerts?state=open&per_page=100&after=X
another host|123456789|leaves the alert list|https://api.example.com/repositories/123456789/dependabot/alerts?after=X
GITHUB_REPOSITORY_ID unset|-|GITHUB_REPOSITORY_ID|https://api.github.com/repositories/123456789/dependabot/alerts?state=open&per_page=100&after=Y3Vyc29yOnYyOpK0
page already read|-|already read|
LINKS
for label in "an escape sequence" "a non-ASCII letter"; do
  fresh
  case "$label" in
    "an escape sequence") link=$'https://api.github.com/repos/acme/other/dependabot/alerts?after=X\e]0;pwned\a' ;;
    "a non-ASCII letter") link=$'https://api.github.com/repos/acme/other/dependabot/alerts?after=pwn\xc3\xa9d' ;;
  esac
  page first 200 "$link" "$(alert 3 actions actions/download-artifact GHSA-aaaa-bbbb-cccc | alerts)"
  run
  [ "$RC" -eq 1 ] && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF "leaves the alert list" \
    && grep '^::error::actions-alerts: ' <<<"$ERR" | grep -qF '<unprintable link>' \
    && ! LC_ALL=C grep -q '[^ -~]' <<<"$ERR" && ! grep -qF 'pwn' <<<"$ERR" \
    && pass "named refusal, $label: the link is named '<unprintable link>', none of its bytes printed" \
    || fail "named refusal, $label: want exit 1, '<unprintable link>' on the ::error:: line and only printable ASCII on stderr" "rc=$RC" "stderr: $(LC_ALL=C cat -v <<<"$ERR")"
done

echo
if [ "$FAILURES" -eq 0 ]; then echo "all actions-alerts tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
