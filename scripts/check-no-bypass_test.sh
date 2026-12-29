#!/usr/bin/env bash
# Tests for scripts/check-no-bypass.sh: the check that the identity behind
# RENOVATE_TOKEN bypasses no ruleset GitHub applies to the default branch
# (Req 3.17).
#
# curl is stubbed on PATH. It answers by address: a request for
# https://api.github.com/<path> gets the recorded answer in
# $STUB_DIR/api/<path, each / written as %> with status 200 (the query is not
# part of the address), and 404 when there is none. Every call's address is logged to
# $STUB_DIR/sent. No network.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CHECK="$HERE/check-no-bypass.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

TOKEN="ghs_MadeUpSecret0123456789abcdefABCDEF"
API='https://api.github.com/repos/acme/dhc'
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB"); mkdir -p "$SB/bin" "$SB/api"
  cat > "$SB/bin/curl" <<'STUB'
#!/usr/bin/env bash
out="" hdr="" fmt="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o|--output) out="$2"; shift ;;
    -D|--dump-header) hdr="$2"; shift ;;
    -w|--write-out) fmt="$2"; shift ;;
    -H|--header) [ "$2" != @- ] || cat > /dev/null; shift ;;
    --url) url="$2"; shift ;;
    --max-time|--connect-timeout) shift ;;
    -*) ;;
    *) url="$1" ;;
  esac
  shift
done
printf '%s\n' "$url" >> "${STUB_DIR}/sent"
path="${url#https://api.github.com/}"; path="${path%%\?*}"; file="${STUB_DIR}/api/${path//\//%}"
if [ -f "$file" ]; then status=200; body=$(cat "$file"); else status=404 body='{"message":"Not Found"}'; fi
[ -z "$hdr" ] || printf 'HTTP/2 %s \r\ncontent-type: application/json; charset=utf-8\r\n\r\n' "$status" > "$hdr"
if [ -n "$out" ]; then printf '%s' "$body" > "$out"; else printf '%s' "$body"; fi
[ -z "$fmt" ] || { f="${fmt//'%{http_code}'/$status}"; printf '%b' "$f"; }
STUB
  chmod +x "$SB/bin/curl"
  : > "$SB/sent"
}
recorded() { # <address after https://api.github.com/> <body>
  printf '%s\n' "$2" > "$SB/api/${1//\//%}"
}
run() { # stdout in OUT, stderr in ERR
  OUT=$(PATH="$SB/bin:$PATH" STUB_DIR="$SB" DHC_RETRY_RESTS="0 0" RENOVATE_TOKEN="$TOKEN" \
    timeout 60 "$CHECK" acme/dhc </dev/null 2>"$SB/err"); RC=$?
  ERR=$(cat "$SB/err")
}

repository() { # <rulesets of the rules of main: id>... ; none gives []
  local id rules=""
  recorded repos/acme/dhc '{"name":"dhc","full_name":"acme/dhc","default_branch":"main"}'
  for id in "$@"; do
    rules="${rules:+$rules,}"'{"type":"deletion","ruleset_source_type":"Repository","ruleset_source":"acme/dhc","ruleset_id":'"$id"'}'
  done
  recorded repos/acme/dhc/rules/branches/main "[$rules]"
}
ruleset() { # <id> <name> [current_user_can_bypass; left out, the answer holds no such field]
  recorded "repos/acme/dhc/rulesets/$1" '{"id":'"$1"',"name":"'"$2"'","target":"branch","source_type":"Repository","source":"acme/dhc","enforcement":"active"'"${3:+,\"current_user_can_bypass\":\"$3\"}"'}'
}

# 1: the one ruleset GitHub applies to the default branch answers "never": one
#    line on stdout naming it, exit 0. Several rules name that one ruleset, and
#    it is read once (Req 3.17)
fresh
repository 20716271 20716271 20716271 20716271
ruleset 20716271 main_sec never
run
[ "$RC" -eq 0 ] && pass "never: exit 0" || fail "never: rc=$RC, want 0" "stdout: $OUT" "stderr: $ERR"
[ "$(grep -c . <<<"$OUT")" -eq 1 ] && grep -qF main_sec <<<"$OUT" && grep -qF 'bypasses nothing' <<<"$OUT" \
  && pass "never: one line naming main_sec and 'bypasses nothing'" \
  || fail "never: want one stdout line naming main_sec and 'bypasses nothing', got '$OUT'" "stderr: $ERR"
READ=$(sed 's/?.*//' "$SB/sent")
WANT=$(printf '%s\n' "$API" "$API/rules/branches/main" "$API/rulesets/20716271")
[ "$READ" = "$WANT" ] && pass "never: reads the repository, the rules of main, the ruleset once" \
  || fail "never: want these reads, in order: ${WANT//$'\n'/ }; got: '${READ//$'\n'/ }'"

# refused <label> <exit> <text the one error line holds>...: the exit code, one
# check-no-bypass error line holding every text, and no "bypasses nothing"
refused() {
  local label="$1" want="$2" line text missing=""
  shift 2
  line=$(grep '^::error::check-no-bypass: ' <<<"$ERR")
  [ "$RC" -eq "$want" ] && pass "$label: exit $want" || fail "$label: rc=$RC, want $want" "stderr: $ERR"
  for text in "$@"; do grep -qF -- "$text" <<<"$line" || missing="$missing [$text]"; done
  [ "$(grep -c . <<<"$line")" -eq 1 ] && [ -z "$missing" ] \
    && pass "$label: one error line holding what is wanted" \
    || fail "$label: want one error line holding $(printf '[%s] ' "$@"), got '$line'" "missing:$missing"
  grep -qF 'bypasses nothing' <<<"$OUT" \
    && fail "$label: want no 'bypasses nothing' on stdout, got '$OUT'" \
    || pass "$label: stdout does not say 'bypasses nothing'"
}

# 2: "always": exit 1, the error names the ruleset, the value, what follows and
#    the way out (Req 3.17)
fresh
repository 20716271
ruleset 20716271 main_sec always
run
refused "always" 1 main_sec always 'Renovate does not start' "take the identity off that ruleset's bypass list"

# 3: any other value than "never" refuses too, and is named (Req 3.17)
fresh
repository 20716271
ruleset 20716271 main_sec pull_requests_only
run
refused "pull_requests_only" 1 main_sec pull_requests_only

# 4: the answer holds no current_user_can_bypass: exit 2, not read as no (Req 3.17)
fresh
repository 20716271
ruleset 20716271 main_sec
run
refused "no field" 2 main_sec "GitHub's answer holds no current_user_can_bypass; not read as no"

# 5: two rulesets, the second one "always": both are read, the error names the
#    second (its name is made up) (Req 3.17)
fresh
repository 20716271 20716272
ruleset 20716271 main_sec never
ruleset 20716272 release_guard always
run
refused "second always" 1 release_guard always
READ=$(sed 's/?.*//' "$SB/sent" | grep /rulesets/)
[ "$READ" = "$API/rulesets/20716271"$'\n'"$API/rulesets/20716272" ] && pass "second always: both rulesets are read" \
  || fail "second always: want both rulesets read, got: '${READ//$'\n'/ }'"

# 6: GitHub applies no ruleset to the default branch: exit 2, naming the branch
#    (Req 3.17)
fresh
repository
run
refused "no ruleset" 2 'to main'

echo
if [ "$FAILURES" -eq 0 ]; then echo "all check-no-bypass tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
