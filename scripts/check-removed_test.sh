#!/usr/bin/env bash
# Tests for scripts/check-removed.sh: the daily check of the repositories the
# catalogue no longer publishes (finding F8). The repositories come from
# catalogue-policy.yaml's removed: list; a tag an anonymous consumer can still
# list there is served unscanned, so it is reported and fails the run.
#
# curl is stubbed on PATH. The stub answers a request from its route file
# ($STUB_DIR/routes/<token|list>.<path, / as _>.<last parameter, or first>):
# line <n> answers call <n>, the last line every later call; a line is the
# status (or "network"), the Link header's target (or -) and the body,
# tab-separated. The target "noheaders" writes no header file and the body
# "nobody" no body file. A headers file beside the routes
# ($STUB_DIR/headers/<the route's name>, the same line per call, - for none)
# holds further raw header lines, \r\n between them. With $STUB_CURLRC set the
# stub reads $HOME/.curlrc as curl does: unless -q or --disable comes first.
# A request without a route is answered 599. Every call is
# logged to $STUB_ARGV, and to $STUB_DIR/auth with its kind and the
# credentials it carried.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/check-removed.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

AUTHLOG=$(mktemp) # every run's credentials, over all cases
fresh() { # a root whose one definition, app, publishes ghcr.io/acme/dhc/app
  SB=$(mktemp -d); mkdir -p "$SB/bin" "$SB/routes" "$SB/root/image/app"
  printf 'image: ghcr.io/acme/dhc/app\n' > "$SB/root/image/app/image.yaml"
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "${STUB_ARGV}"
out="" hdr="" fmt="" url="" auth="" cred="" include="" failflag=""
if [ -n "${STUB_CURLRC:-}" ]; then
  case "${1:-}" in -q* | --disable) ;; *) cred=" curlrc $(tr '\n' ' ' < "$HOME/.curlrc")" ;; esac
fi
header() {
  case "$1" in @*) local l; while IFS= read -r l; do header "$l"; done < "${1#@}"; return ;; esac
  case "${1,,}" in authorization:*) auth="${auth:+$auth,}${1#*: }" ;; cookie:*) cred="$cred $1" ;; esac
}
while [ $# -gt 0 ]; do
  case "$1" in
    --*=*) a="${1%%=*}"; v="${1#*=}"; shift; set -- "$a" "$v" "$@"; continue ;;
    --output) out="$2"; shift ;;
    --dump-header) hdr="$2"; shift ;;
    --write-out) fmt="$2"; shift ;;
    --header) header "$2"; shift ;;
    --url) url="$2"; shift ;;
    --oauth2-bearer) auth="${auth:+$auth,}Bearer $2"; shift ;;
    --user|--netrc-file|--config|--cookie) cred="$cred $1 $2"; shift ;;
    --netrc|--netrc-optional) cred="$cred $1" ;;
    --include) include=1 ;;
    --fail|--fail-with-body) failflag=1 ;;
    --max-time|--connect-timeout|--request|--user-agent|--max-redirs|--proto) shift ;;
    --*) ;;
    -?*) flags="${1#-}"
      while [ -n "$flags" ]; do
        c="${flags:0:1}"; flags="${flags:1}"
        case "$c" in
          [oDwHXmuKAeb]) if [ -n "$flags" ]; then v="$flags"; flags=""; else v="$2"; shift; fi
            case "$c" in
              o) out="$v" ;; D) hdr="$v" ;; w) fmt="$v" ;; H) header "$v" ;; u|K|b) cred="$cred -$c $v" ;;
            esac ;;
          i) include=1 ;; f) failflag=1 ;; n) cred="$cred -n" ;;
        esac
      done ;;
    *) url="$1" ;;
  esac
  shift
done
case "$url" in
  https://ghcr.io/token\?*) kind=token; path="${url#*repository:}"; path="${path%%:pull*}"; last=first ;;
  https://ghcr.io/v2/*/tags/list*) kind=list; path="${url#https://ghcr.io/v2/}"; path="${path%%/tags/list*}"
    last=first; case "$url" in *[?\&]last=*) last="${url#*[?&]last=}"; last="${last%%&*}" ;; esac ;;
  *) echo "curl stub: unexpected url $url" >&2; exit 64 ;;
esac
printf '%s\t%s\t%s\n' "$kind $path" "${auth:-none}" "${cred:-none}" >> "${STUB_DIR}/auth"
key="$kind.${path//\//_}.$last"; route="${STUB_DIR}/routes/$key"
echo x >> "${STUB_DIR}/count.$key"; n=$(wc -l < "${STUB_DIR}/count.$key")
status=599 link=- body=""
if [ -e "$route" ]; then
  line=$(sed -n "${n}p" "$route"); [ -n "$line" ] || line=$(tail -n 1 "$route")
  IFS=$'\t' read -r status link body <<<"$line"
fi
# The registry's own answer to a list request that carries no pull token.
if [ "$kind" = list ] && [ "$status" = 200 ] && [ "$auth" != "Bearer anon-${path##*/}" ]; then status=401 link=- body='{"errors":[{"code":"UNAUTHORIZED"}]}'; fi
written() { [ -n "$fmt" ] || return 0; local f="${fmt//'%{http_code}'/$1}"; f="${f//'%{response_code}'/$1}"; printf '%b' "$f"; }
if [ "$status" = network ]; then
  echo "curl: (6) Could not resolve host: ghcr.io" >&2; written 000; exit 6
fi
more=-
if [ -e "${STUB_DIR}/headers/$key" ]; then
  more=$(sed -n "${n}p" "${STUB_DIR}/headers/$key"); [ -n "$more" ] || more=$(tail -n 1 "${STUB_DIR}/headers/$key")
fi
nohdr=""; [ "$link" = noheaders ] && { nohdr=1; link=-; }
headers=$(printf 'HTTP/2 %s \r\n' "$status"; [ "$link" = - ] || printf 'link: <%s>; rel="next"\r\n' "$link"; [ "$more" = - ] || printf '%b\r\n' "$more"; printf '\r\nx')
headers="${headers%x}"
[ -z "$nohdr" ] && [ -n "$hdr" ] && { if [ "$hdr" = - ]; then printf '%s' "$headers"; else printf '%s' "$headers" > "$hdr"; fi; }
if [ -n "$failflag" ] && [ "$status" -ge 400 ]; then
  echo "curl: (22) The requested URL returned error: $status" >&2; written "$status"; exit 22
fi
[ "$body" = nobody ] && { written "$status"; exit 0; }
text=$body; [ -n "$include" ] && text="$headers$body"
if [ -n "$out" ] && [ "$out" != - ]; then printf '%s' "$text" > "$out"; else printf '%s' "$text"; fi
written "$status"
STUB
  chmod +x "$SB/bin/curl"
  : > "$SB/argv"; : > "$SB/auth"
  removed
}
removed() { # ["<definition> <repository name>"...] -> the policy, one removed entry each; "empty" -> an empty list; none -> no section
  local e
  {
    printf 'verification:\n  registry: ghcr.io/acme/dhc\nactive_set: [app]\n'
    [ $# -gt 0 ] && { if [ "$1" = empty ]; then echo 'removed: []'; shift; else echo 'removed:'; fi; }
    for e in "$@"; do
      printf '  - definition: %s\n    repository: ghcr.io/acme/dhc/%s\n    date: 2026-11-24\n    reason: retired\n' "${e% *}" "${e#* }"
    done
  } > "$SB/root/catalogue-policy.yaml"
}
route() { # <token|list> <repository name> <first|last tag> <status> <link or -> <body>: one more answer
  printf '%s\t%s\t%s\n' "$4" "$5" "$6" >> "$SB/routes/$1.acme_dhc_$2.$3"
}
header() { # <token|list> <repository name> <first|last tag> <header lines, \r\n between them, or ->: one more answer's further headers
  mkdir -p "$SB/headers"; printf '%s\n' "$4" >> "$SB/headers/$1.acme_dhc_$2.$3"
}
token() { route token "$1" first 200 - "{\"token\":\"anon-$1\"}"; } # <repository name>: its anonymous token
tags() { # <repository name> <tag>... -> the body of one list page
  local name="$1" t list=""; shift
  for t in "$@"; do list="${list:+$list,}\"$t\""; done
  printf '{"name":"acme/dhc/%s","tags":[%s]}' "$name" "$list"
}
next() { printf '/v2/acme/dhc/%s/tags/list?last=%s&n=1000' "$1" "$2"; } # <repository name> <last>: a Link target, as ghcr writes it
run() { # stdout and stderr together; the workflow's tokens are in the environment and must not be sent
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" STUB_ARGV="$SB/argv" DHC_RETRY_RESTS="0 0" \
    GH_TOKEN=ambient GITHUB_TOKEN=ambient RENOVATE_TOKEN=ambient \
    timeout 60 "$CHECK" "$SB/root" 2>&1); RC=$?
  cat "$SB/auth" >> "$AUTHLOG"
}
calls() { wc -l < "$SB/argv" | tr -d ' '; }
asked() { grep -c "^$1 acme/dhc/$2"$'\t' "$SB/auth"; } # <token|list> <repository name>
naming() { grep -E "ghcr\.io/acme/dhc/$1([^a-z0-9-]|$)" <<<"$OUT"; } # the lines naming that repository
errors() { naming "$1" | grep '^::error::check-removed: '; }
lines() { grep -c . <<<"$1"; }
expect_rc() { # label, exit code
  [ "$RC" -eq "$2" ] && pass "$1: exit $2" || fail "$1: rc=$RC, want $2" "output: $OUT" "curl calls: $(cat "$SB/argv")"
}
expect_asked() { # label, token|list, repository name, calls
  [ "$(asked "$2" "$3")" -eq "$4" ] && pass "$1: $2 asked $4 time(s)" \
    || fail "$1: $2 asked $(asked "$2" "$3") time(s), want $4" "output: $OUT" "curl calls: $(cat "$SB/argv")"
}
expect_reported() { # label, repository name, what its one ::error line also holds (a regular expression)
  [ "$(lines "$(errors "$2")")" -eq 1 ] && errors "$2" | grep -qE -- "$3" \
    && pass "$1: one ::error::check-removed: line naming the repository and $3" \
    || fail "$1: no one ::error::check-removed: line naming ghcr.io/acme/dhc/$2 and $3" "output: $OUT"
}
expect_plain() { # label, repository name, what its one plain line also holds (a regular expression, any case)
  [ "$(lines "$(naming "$2")")" -eq 1 ] && naming "$2" | grep -qiE -- "$3" && [ -z "$(errors "$2")" ] \
    && pass "$1: one plain line naming the repository" \
    || fail "$1: no one plain line naming ghcr.io/acme/dhc/$2 and $3" "output: $OUT"
  ! grep -q '^::error' <<<"$OUT" && pass "$1: no ::error line" || fail "$1: an ::error line" "output: $OUT"
}
TOTAL=$(DHC_RETRY_RESTS="0 0" bash -c 'source "$1"; retry_total' _ "$HERE/definition-lib.sh")
SIG1=sha256-$(printf '%064d' 1).sig SIG2=sha256-$(printf '%064d' 2).att

# 1: the daily check reports tags still served from a removed repository.
# (a) the first page holds only sha256- tags, the second six catalogue tags:
#     one ::error line naming the repository, both definitions that published
#     there, the count and the first five; the repository is read once
fresh
removed "olddb gone" "olddb-compat gone"
token gone
route list gone first 200 "$(next gone "$SIG1")" "$(tags gone "$SIG1")"
route list gone "$SIG1" 200 - "$(tags gone edge-a edge-b edge-c edge-d edge-e edge-f "$SIG2")"
run
expect_rc "tags on the second page" 1
expect_reported "tags on the second page" gone '(^|[^A-Za-z0-9.-])6([^A-Za-z0-9.-]|$)'
for word in olddb olddb-compat edge-a edge-b edge-c edge-d edge-e; do
  errors gone | grep -qE "(^|[^A-Za-z0-9._-])$word([^A-Za-z0-9_-]|$)" && pass "tags on the second page: the line names $word" \
    || fail "tags on the second page: the line does not name $word" "output: $OUT"
done
! grep -qE 'edge-f|sha256-' <<<"$OUT" && pass "tags on the second page: no sixth tag, no sha256- tag named" \
  || fail "tags on the second page: the sixth tag or a sha256- tag is named" "output: $OUT"
expect_asked "tags on the second page" token gone 1
expect_asked "tags on the second page" list gone 2
grep -qE 'https://ghcr\.io/v2/acme/dhc/gone/tags/list\?n=1000( |$)' "$SB/argv" && pass "tags on the second page: the list is asked with n=1000" \
  || fail "tags on the second page: the list is not asked with n=1000" "curl calls: $(cat "$SB/argv")"
# (b) only sha256- tags left, on both pages: clean
fresh
removed "olddb gone"
token gone
route list gone first 200 "$(next gone "$SIG1")" "$(tags gone "$SIG1")"
route list gone "$SIG1" 200 - "$(tags gone "$SIG2")"
run
expect_rc "only sha256- tags" 0
expect_plain "only sha256- tags" gone .
expect_asked "only sha256- tags" list gone 2
# (c) a token or list request answered 401, 403 or 404: no anonymous consumer
#     can pull, one plain line saying so; the refusal is an answer, not retried
for code in 401 403 404; do
  for kind in token list; do
    fresh
    removed "olddb gone"
    [ "$kind" = list ] && token gone
    route "$kind" gone first "$code" - '{"errors":[{"code":"DENIED"}]}'
    run
    expect_rc "$kind answered $code" 0
    expect_plain "$kind answered $code" gone 'anonymous|unauthenticated|without credentials'
    expect_asked "$kind answered $code" "$kind" gone 1
  done
done
# (d) a 503, then the answer: retried, the retry one line, the answer read
for kind in token list; do
  fresh
  removed "olddb gone"
  route "$kind" gone first 503 - 'upstream unavailable'
  token gone
  route list gone first 200 - "$(tags gone edge-a)"
  run
  expect_rc "$kind answered 503 once" 1
  expect_reported "$kind answered 503 once" gone edge-a
  expect_asked "$kind answered 503 once" "$kind" gone 2
  [ "$(grep -c "(attempt 2 of $TOTAL): .*503" <<<"$OUT")" -eq 1 ] && pass "$kind answered 503 once: the retry is one line" \
    || fail "$kind answered 503 once: no one line holding '(attempt 2 of $TOTAL): ' and 503" "output: $OUT"
done
# (e) no answer on any attempt: fails by name, never "no tags"
unreadable() { # label, request kind, calls of that kind
  run
  expect_rc "$1" 1
  expect_reported "$1" gone "$TOTAL attempts"
  expect_asked "$1" "$2" gone "$3"
}
for kind in token list; do
  while IFS='|' read -r label status body; do
    fresh
    removed "olddb gone"
    [ "$kind" = list ] && token gone
    route "$kind" gone first "$status" - "$body"
    unreadable "$kind, $label" "$kind" "$TOTAL"
  done <<'ANSWERS'
503 for ever|503|upstream unavailable
network failure|network|none
200 of HTML|200|<html>Sign in</html>
200 of other JSON|200|{"message":"try later"}
ANSWERS
done
fresh
removed "olddb gone"
token gone
route list gone first 200 "$(next gone "$SIG1")" "$(tags gone "$SIG1")"
route list gone "$SIG1" 503 - 'upstream unavailable'
unreadable "second page 503 for ever" list $((TOTAL + 1))
for half in "Link to the same page" "Link back to an earlier page"; do
  fresh
  removed "olddb gone"
  token gone
  case "$half" in
    "Link to the same page") back='/v2/acme/dhc/gone/tags/list?n=1000' ;;
    "Link back to an earlier page") back=$(next gone "$SIG1")
      route list gone "$SIG1" 200 "$(next gone "$SIG2")" "$(tags gone "$SIG2")"
      route list gone "$SIG2" 200 "$back" "$(tags gone "$SIG2")" ;;
  esac
  route list gone first 200 "$back" "$(tags gone "$SIG1")"
  run
  expect_rc "$half" 1
  expect_reported "$half" gone "$TOTAL attempts"
done
# (f) a removed repository a current definition still publishes: one line, no curl
fresh
removed "oldapp app"
run
expect_rc "still published" 0
expect_plain "still published" app 'still'
[ "$(calls)" -eq 0 ] && pass "still published: no curl call" || fail "still published: curl called $(calls) time(s), want 0" "$(cat "$SB/argv")"
# (g) no entries, by no section and by an empty list: one line, no curl
for half in "no section" "empty list"; do
  fresh
  [ "$half" = "empty list" ] && removed empty
  run
  expect_rc "$half" 0
  [ "$(lines "$OUT")" -eq 1 ] && ! grep -q '^::error' <<<"$OUT" && pass "$half: one plain line" \
    || fail "$half: not one plain line" "output: $OUT"
  [ "$(calls)" -eq 0 ] && pass "$half: no curl call" || fail "$half: curl called $(calls) time(s), want 0" "$(cat "$SB/argv")"
done
# (h) two repositories, the first with a tag and the second clean: both reported
fresh
removed "olddb gone" "oldmq quiet"
token gone; token quiet
route list gone first 200 - "$(tags gone edge-a)"
route list quiet first 200 - "$(tags quiet "$SIG1")"
run
expect_rc "one with tags, one clean" 1
expect_reported "one with tags, one clean" gone edge-a
[ "$(lines "$(naming quiet)")" -eq 1 ] && [ -z "$(errors quiet)" ] && pass "one with tags, one clean: the clean one has its plain line" \
  || fail "one with tags, one clean: no one plain line naming ghcr.io/acme/dhc/quiet" "output: $OUT"
# (j) answers that must not read as clean, before the credentials check of (i)
#     so that it covers them. A later page refused: the first page was served,
#     so this is no answer; retried, then failed by name with the status
for code in 401 403 404; do
  fresh
  removed "olddb gone"
  token gone
  route list gone first 200 "$(next gone "$SIG1")" "$(tags gone "$SIG1")"
  route list gone "$SIG1" "$code" - '{"errors":[{"code":"DENIED"}]}'
  unreadable "second page answered $code" list $((TOTAL + 1))
  expect_reported "second page answered $code" gone "(^|[^0-9])$code([^0-9]|$)"
done
#     a Link to another host or another repository: unusable, never followed,
#     so the token stays with the repository it was issued for
while IFS='|' read -r label target; do
  fresh
  removed "olddb gone"
  token gone
  route list gone first 200 "$target" "$(tags gone "$SIG1")"
  route list other "$SIG1" 200 - "$(tags other "$SIG2")"
  unreadable "Link to $label" list "$TOTAL"
  STRAY=$(grep -vE 'https://ghcr\.io/(token\?[^ ]*repository:acme/dhc/gone:pull[^ ]*|v2/acme/dhc/gone/tags/list\?n=1000)( |$)' "$SB/argv")
  [ -z "$STRAY" ] && pass "Link to $label: no request leaves the repository" || fail "Link to $label: a request leaves the repository" "$STRAY"
done <<LINKS
another host|https://registry.example/v2/acme/dhc/gone/tags/list?last=$SIG1&n=1000
another host without a scheme|//registry.example/v2/acme/dhc/gone/tags/list?last=$SIG1&n=1000
another host behind a user name|https://ghcr.io@registry.example/v2/acme/dhc/gone/tags/list?last=$SIG1&n=1000
the host without TLS|http://ghcr.io/v2/acme/dhc/gone/tags/list?last=$SIG1&n=1000
another repository|$(next other "$SIG1")
another repository by dot segments|/v2/acme/dhc/gone/../other/tags/list?last=$SIG1&n=1000
LINKS
#     a removed list the reader refuses: exit 2, its refusal, no curl call. A
#     second, empty section must not stand for "no entries"
for half in "an entry without a reason" "two removed sections"; do
  fresh
  removed "olddb gone"
  token gone
  route list gone first 200 - "$(tags gone edge-a)"
  case "$half" in
    "an entry without a reason") sed -i '/reason:/d' "$SB/root/catalogue-policy.yaml" ;;
    "two removed sections") echo 'removed: []' >> "$SB/root/catalogue-policy.yaml" ;;
  esac
  # shellcheck source=scripts/definition-lib.sh
  REFUSAL=$(. "$HERE/definition-lib.sh"; removed_pairs "$SB/root" 2>&1)
  run
  expect_rc "$half" 2
  grep -q '^::error.*removed_pairs: ' <<<"$REFUSAL" && grep -qxF -- "$REFUSAL" <<<"$OUT" && pass "$half: the reader's refusal is shown" \
    || fail "$half: no refusal of the reader is shown" "removed_pairs: $REFUSAL" "output: $OUT"
  [ "$(calls)" -eq 0 ] && pass "$half: no curl call" || fail "$half: curl called $(calls) time(s), want 0" "$(cat "$SB/argv")"
done
# (k) a 401, 403 or 404 is a refusal only when the registry itself says so: no
#     Retry-After, no x-ratelimit-remaining: 0, and a JSON body whose errors
#     are each DENIED, UNAUTHORIZED or NAME_UNKNOWN. Anything else (a rate
#     limit, a proxy's page) is retried and then fails by name with the status
DENIED='{"errors":[{"code":"DENIED","message":"requested access to the resource is denied"}]}'
for code in 401 403 404; do
  for kind in token list; do
    while IFS='|' read -r label headers body; do
      fresh
      removed "olddb gone"
      [ "$kind" = list ] && token gone
      route "$kind" gone first "$code" - "$body"
      header "$kind" gone first "$headers"
      DHC_RETRY_AFTER_CAP=0 unreadable "$kind answered $code, $label" "$kind" "$TOTAL"
      expect_reported "$kind answered $code, $label" gone "(^|[^0-9])$code([^0-9]|$)"
    done <<ANSWERS
Retry-After in seconds|Retry-After: 7|$DENIED
retry-after as a day|retry-after: Wed, 02 Dec 2026 07:28:00 GMT|$DENIED
x-ratelimit-remaining: 0|x-ratelimit-remaining: 0|$DENIED
X-RateLimit-Remaining: 0|X-RateLimit-Remaining: 0|$DENIED
an HTML body|-|<html>DENIED</html>
no body|-|nobody
TOOMANYREQUESTS|-|{"errors":[{"code":"TOOMANYREQUESTS"}]}
an empty errors list|-|{"errors":[]}
DENIED and another code|-|{"errors":[{"code":"DENIED"},{"code":"TOOMANYREQUESTS"}]}
another code and DENIED|-|{"errors":[{"code":"TOOMANYREQUESTS"},{"code":"DENIED"}]}
DENIED and an error without a code|-|{"errors":[{"code":"DENIED"},{"message":"try later"}]}
errors that are no list|-|{"errors":{"code":"DENIED"}}
errors that are text|-|{"errors":["DENIED"]}
a code that is no text|-|{"errors":[{"code":["DENIED"]}]}
JSON without errors|-|{"message":"DENIED"}
JSON that is no object|-|[{"code":"DENIED"}]
ANSWERS
  done
done
#     the registry's own refusals as measured, with quota left: clean at once
while IFS='|' read -r label kind code headers body; do
  fresh
  removed "olddb gone"
  [ "$kind" = list ] && token gone
  route "$kind" gone first "$code" - "$body"
  header "$kind" gone first "$headers"
  run
  expect_rc "refusal, $label" 0
  expect_plain "refusal, $label" gone 'anonymous|unauthenticated|without credentials'
  expect_asked "refusal, $label" "$kind" gone 1
done <<ANSWERS
DENIED|token|403|-|$DENIED
UNAUTHORIZED|list|401|-|{"errors":[{"code":"UNAUTHORIZED","message":"authentication required"}]}
NAME_UNKNOWN|list|404|-|{"errors":[{"code":"NAME_UNKNOWN","message":"repository name not known to registry"}]}
two codes of the three|list|403|-|{"errors":[{"code":"DENIED"},{"code":"UNAUTHORIZED"}]}
quota left|token|403|x-ratelimit-remaining: 40|$DENIED
ANSWERS
#     a rate limit that passes: the list behind it is read
for kind in token list; do
  fresh
  removed "olddb gone"
  route "$kind" gone first 403 - '{"errors":[{"code":"TOOMANYREQUESTS"}]}'
  token gone
  route list gone first 200 - "$(tags gone edge-a)"
  run
  expect_rc "$kind rate limited once" 1
  expect_reported "$kind rate limited once" gone edge-a
  expect_asked "$kind rate limited once" "$kind" gone 2
done
#     429, 400 and 500 are no refusals, whatever their body says
for code in 429 400 500; do
  for kind in token list; do
    fresh
    removed "olddb gone"
    [ "$kind" = list ] && token gone
    route "$kind" gone first "$code" - "$DENIED"
    unreadable "$kind answered $code" "$kind" "$TOTAL"
    expect_reported "$kind answered $code" gone "(^|[^0-9])$code([^0-9]|$)"
  done
done
# (l) the Retry-After of a retried answer sets its rest, for that retry only
for code in 429 403; do
  for kind in token list; do
    fresh
    # shellcheck disable=SC2016  # the stub's own expansion
    printf '#!/usr/bin/env bash\necho "$1" >> "$STUB_DIR/slept"\n' > "$SB/bin/sleep"; chmod +x "$SB/bin/sleep"
    removed "olddb gone"
    route "$kind" gone first "$code" - "$DENIED"
    header "$kind" gone first 'Retry-After: 7'
    route "$kind" gone first network - none
    header "$kind" gone first -
    token gone
    route list gone first 200 - "$(tags gone "$SIG1")"
    run
    expect_rc "$kind answered $code with Retry-After" 0
    grep -qE "in 7s, as Retry-After asks \(attempt 2 of $TOTAL\): .*$code" <<<"$OUT" && pass "$kind answered $code with Retry-After: the retry line names the rest" \
      || fail "$kind answered $code with Retry-After: no retry line naming the rest" "output: $OUT"
    SLEPT=$(paste -sd' ' "$SB/slept" 2>/dev/null)
    [ "$SLEPT" = "7 0" ] && pass "$kind answered $code with Retry-After: rests 7s, then as set" \
      || fail "$kind answered $code with Retry-After: rested '$SLEPT', want '7 0'" "output: $OUT"
  done
done
# (m) a list answer that is not this repository's list of tags is unusable
LONG=$(printf '%0129d' 0)
while IFS='|' read -r label body; do
  fresh
  removed "olddb gone"
  token gone
  route list gone first 200 - "$body"
  unreadable "list, $label" list "$TOTAL"
done <<ANSWERS
another repository's name|$(tags other "$SIG1")
another repository's name, null tags|{"name":"acme/dhc/other","tags":null}
a longer name|$(tags gone-x "$SIG1")
the name with the host|{"name":"ghcr.io/acme/dhc/gone","tags":[]}
no name|{"tags":[]}
no tags key|{"name":"acme/dhc/gone"}
tags that are text|{"name":"acme/dhc/gone","tags":""}
tags that are a map|{"name":"acme/dhc/gone","tags":{}}
tags that are false|{"name":"acme/dhc/gone","tags":false}
a tag with a space|$(tags gone 'edge a')
a tag ending in a newline|$(tags gone 'edge\n')
a tag starting with a dash|$(tags gone -edge)
a tag of 129 characters|$(tags gone "$LONG")
an empty tag|$(tags gone '')
a sha256- tag outside the grammar|$(tags gone 'sha256-a/b')
ANSWERS
#     the second page is held to the same name
fresh
removed "olddb gone"
token gone
route list gone first 200 "$(next gone "$SIG1")" "$(tags gone "$SIG1")"
route list gone "$SIG1" 200 - "$(tags other "$SIG2")"
unreadable "second page of another repository" list $((TOTAL + 1))
#     null tags with the right name: the empty list
fresh
removed "olddb gone"
token gone
route list gone first 200 - '{"name":"acme/dhc/gone","tags":null}'
run
expect_rc "null tags" 0
expect_plain "null tags" gone .
expect_asked "null tags" list gone 1
#     an unusable token: the list is not asked with it
while IFS='|' read -r label body; do
  fresh
  removed "olddb gone"
  route token gone first 200 - "$body"
  unreadable "token, $label" token "$TOTAL"
  expect_asked "token, $label" list gone 0
done <<'ANSWERS'
empty|{"token":""}
null|{"token":null}
a number|{"token":5}
a space|{"token":" "}
ANSWERS
# (n) the Link header, read by name in any case and by rel
while IFS='|' read -r label headers; do
  fresh
  removed "olddb gone"
  token gone
  route list gone first 200 - "$(tags gone "$SIG1")"
  header list gone first "$headers"
  route list gone "$SIG1" 200 - "$(tags gone edge-a)"
  run
  expect_rc "$label" 1
  expect_reported "$label" gone edge-a
  expect_asked "$label" list gone 2
done <<LINKS
Link:|Link: <$(next gone "$SIG1")>; rel="next"
link:|link: <$(next gone "$SIG1")>; rel="next"
LINK:|LINK: <$(next gone "$SIG1")>; rel="next"
rel prev, then rel next|Link: <$(next gone "$SIG2")>; rel="prev", <$(next gone "$SIG1")>; rel="next"
LINKS
fresh
removed "olddb gone"
token gone
route list gone first 200 - "$(tags gone "$SIG1")"
header list gone first "Link: <$(next gone "$SIG1")>; rel=\"prev\""
route list gone "$SIG1" 200 - "$(tags gone edge-a)"
run
expect_rc "rel prev alone" 0
expect_plain "rel prev alone" gone .
expect_asked "rel prev alone" list gone 1
while IFS='|' read -r label headers; do
  fresh
  removed "olddb gone"
  token gone
  route list gone first 200 - "$(tags gone "$SIG1")"
  header list gone first "$headers"
  unreadable "$label" list "$TOTAL"
done <<LINKS
rel next without angle brackets|Link: $(next gone "$SIG1"); rel="next"
rel next with an open angle bracket|Link: <$(next gone "$SIG1"); rel="next"
LINKS
# (o) two failing repositories fail the run as one does
fresh
removed "olddb gone" "oldcache cache"
token gone; token cache
route list gone first 200 - "$(tags gone edge-a)"
route list cache first 200 - "$(tags cache edge-b)"
run
expect_rc "two with tags" 1
expect_reported "two with tags" gone edge-a
expect_reported "two with tags" cache edge-b
# (p) a repository another's name merely contains, or matches as a pattern, is
#     not still published
for pair in "app app-x" "a.p app"; do
  fresh
  printf 'image: ghcr.io/acme/dhc/%s\n' "${pair#* }" > "$SB/root/image/app/image.yaml"
  removed "oldapp ${pair% *}"
  token "${pair% *}"
  route list "${pair% *}" first 200 - "$(tags "${pair% *}" edge-a)"
  run
  expect_rc "removed ${pair% *}, published ${pair#* }" 1
  expect_reported "removed ${pair% *}, published ${pair#* }" "${pair% *}" edge-a
done
#     an image.yaml that cannot be read (a link to a file every reader, root
#     too, gets an I/O error from): exit 2 by name, no curl call
fresh
removed "olddb gone"
token gone
route list gone first 200 - "$(tags gone "$SIG1")"
ln -sf /proc/self/mem "$SB/root/image/app/image.yaml"
run
expect_rc "unreadable image.yaml" 2
grep -q '^::error::check-removed: .*image/app/image.yaml' <<<"$OUT" && pass "unreadable image.yaml: named" || fail "unreadable image.yaml: not named" "output: $OUT"
[ "$(calls)" -eq 0 ] && pass "unreadable image.yaml: no curl call" || fail "unreadable image.yaml: curl called $(calls) time(s), want 0" "$(cat "$SB/argv")"
# (q) nothing is reused from an earlier request or repository.
#     A body: a retried answer's token, an earlier repository's refusal
fresh
removed "olddb gone"
route token gone first 503 - '{"token":"anon-gone"}'
route token gone first 200 - nobody
unreadable "a token answer without a body after one with" token "$TOTAL"
expect_asked "a token answer without a body after one with" list gone 0
fresh
removed "oldcache cache" "olddb gone"
route token cache first 403 - "$DENIED"
route token gone first 403 - nobody
unreadable "a refusal without a body after another repository's" token "$TOTAL"
#     headers: without its own, a page is not known to be the last
fresh
removed "olddb gone"
token gone
route list gone first 200 noheaders "$(tags gone "$SIG1")"
unreadable "a page without headers after a token answer with" list "$TOTAL"
#     pages seen and tags: the second repository's refusal is of its first page
fresh
removed "oldcache cache" "olddb gone"
token cache; token gone
route list cache first 200 - "$(tags cache edge-b)"
route list gone first 403 - "$DENIED"
run
expect_rc "a refusal after another repository's pages" 1
expect_reported "a refusal after another repository's pages" cache edge-b
[ "$(lines "$(naming gone)")" -eq 1 ] && [ -z "$(errors gone)" ] && pass "a refusal after another repository's pages: one plain line" \
  || fail "a refusal after another repository's pages: no one plain line naming ghcr.io/acme/dhc/gone" "output: $OUT"
expect_asked "a refusal after another repository's pages" list gone 1
# (r) a curlrc in HOME adds no credentials (PYTHONUSERBASE: PyYAML may live in the real HOME)
fresh
removed "olddb gone"
token gone
route list gone first 200 - "$(tags gone "$SIG1")"
mkdir "$SB/home"; echo 'user = "ambient:secret"' > "$SB/home/.curlrc"
PYTHONUSERBASE="${PYTHONUSERBASE:-$HOME/.local}" HOME="$SB/home" STUB_CURLRC=1 run
expect_rc "a curlrc in HOME" 0
expect_asked "a curlrc in HOME" list gone 1
! grep -q curlrc "$SB/auth" && pass "a curlrc in HOME: not read" || fail "a curlrc in HOME: its credentials are sent" "$(cat "$SB/auth")"
# (s) a repository of which every entry says upstream serves it is not asked
#     (a fork's record of upstream's repository): one plain line, exit 0, though
#     tags are served there. One unmarked entry, and it is asked
mark() { # "<definition> <repository name>": that entry gets served_by: upstream
  local name="${1#* }"
  sed -i "/definition: ${1% *}\$/{n;s|/${name//./\\.}\$|&\n    served_by: upstream|}" "$SB/root/catalogue-policy.yaml"
}
served() { # <repository name>: it still serves a tag
  token "$1"; route list "$1" first 200 - "$(tags "$1" edge-a)"
}
expect_upstream() { # label, repository name, definition...: one plain line naming them and upstream, no request
  local label="$1" name="$2" d; shift 2
  [ "$(lines "$(naming "$name")")" -eq 1 ] && [ -z "$(errors "$name")" ] && naming "$name" | grep -qiE 'upstream.*serve|served.*upstream' \
    && pass "$label: one plain line naming the repository and upstream" \
    || fail "$label: no one plain line naming ghcr.io/acme/dhc/$name and that upstream serves it" "output: $OUT"
  for d in "$@"; do
    naming "$name" | grep -qE "(^|[^A-Za-z0-9._/-])$d([^A-Za-z0-9._-]|$)" && pass "$label: the line names $d" || fail "$label: the line does not name $d" "output: $OUT"
  done
  expect_asked "$label" token "$name" 0
  expect_asked "$label" list "$name" 0
}
fresh
removed "olddb gone" "olddb-compat gone"
mark "olddb gone"; mark "olddb-compat gone"
served gone
run
expect_rc "every entry marked" 0
expect_upstream "every entry marked" gone olddb olddb-compat
! grep -q '^::error' <<<"$OUT" && pass "every entry marked: no ::error line" || fail "every entry marked: an ::error line" "output: $OUT"
[ "$(calls)" -eq 0 ] && pass "every entry marked: no curl call" || fail "every entry marked: curl called $(calls) time(s), want 0" "$(cat "$SB/argv")"
for which in olddb olddb-compat; do # the marked entry first, then last
  fresh
  removed "olddb gone" "olddb-compat gone"
  mark "$which gone"
  served gone
  run
  expect_rc "only $which marked" 1
  expect_reported "only $which marked" gone edge-a
  expect_asked "only $which marked" list gone 1
done
#     a marked entry spares its own repository alone: not one the same
#     definition left too, nor one its name is part of or matches as a pattern
for other in cache gone-x goxe; do
  name=gone; [ "$other" = goxe ] && name=go.e
  fresh
  removed "olddb $name" "olddb $other"
  mark "olddb $name"
  served "$name"; served "$other"
  run
  expect_rc "$name marked, $other not" 1
  expect_upstream "$name marked, $other not" "${name//./\\.}" olddb
  expect_asked "$name marked, $other not" list "$other" 1
  grep -F '::error::check-removed: ' <<<"$OUT" | grep -F "ghcr.io/acme/dhc/$other " | grep -q edge-a && pass "$name marked, $other not: $other is reported" \
    || fail "$name marked, $other not: $other is not reported" "output: $OUT"
done
#     a current definition still publishes it: that line, as without the mark
fresh
removed "oldapp app"
run; UNMARKED="$OUT"
mark "oldapp app"
run
expect_rc "marked and still published" 0
[ "$OUT" = "$UNMARKED" ] && pass "marked and still published: the still-published line" || fail "marked and still published: not the line it has without the mark" "want: $UNMARKED" "output: $OUT"
[ "$(calls)" -eq 0 ] && pass "marked and still published: no curl call" || fail "marked and still published: curl called $(calls) time(s), want 0" "$(cat "$SB/argv")"
# (i) over every run above: a token request carries no Authorization, a list
#     request only the anonymous token of its repository, and no call carries
#     any other credential
grep -q '^list ' "$AUTHLOG" && pass "credentials: list requests were made" || fail "credentials: no list request was made, so nothing is shown about what it carries"
BAD=$(awk -F'\t' '{ n = split($1, p, "/"); want = ($1 ~ /^token /) ? "none" : "Bearer anon-" p[n]; if ($2 != want || $3 != "none") print }' "$AUTHLOG")
[ -z "$BAD" ] && pass "credentials: nothing but the anonymous token is sent" || fail "credentials: something other than the anonymous token was sent" "$BAD"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all check-removed tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
