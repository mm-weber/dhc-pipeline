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
# tab-separated. A request without a route is answered 599. Every call is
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
headers=$(printf 'HTTP/2 %s \r\n' "$status"; [ "$link" = - ] || printf 'link: <%s>; rel="next"\r\n' "$link"; printf '\r\nx')
headers="${headers%x}"
[ -n "$hdr" ] && { if [ "$hdr" = - ]; then printf '%s' "$headers"; else printf '%s' "$headers" > "$hdr"; fi; }
if [ -n "$failflag" ] && [ "$status" -ge 400 ]; then
  echo "curl: (22) The requested URL returned error: $status" >&2; written "$status"; exit 22
fi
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
# (i) over every run above: a token request carries no Authorization, a list
#     request only the anonymous token of its repository, and no call carries
#     any other credential
grep -q '^list ' "$AUTHLOG" && pass "credentials: list requests were made" || fail "credentials: no list request was made, so nothing is shown about what it carries"
BAD=$(awk -F'\t' '{ n = split($1, p, "/"); want = ($1 ~ /^token /) ? "none" : "Bearer anon-" p[n]; if ($2 != want || $3 != "none") print }' "$AUTHLOG")
[ -z "$BAD" ] && pass "credentials: nothing but the anonymous token is sent" || fail "credentials: something other than the anonymous token was sent" "$BAD"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all check-removed tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
