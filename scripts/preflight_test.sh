#!/usr/bin/env bash
# Tests for scripts/preflight.sh: the one read-only run that asks GitHub
# whether it holds what a copy of this repository needs outside its files
# (task 32.3, Req 7.21 to 7.23).
#
# GitHub is one stand-in server on 127.0.0.1, started once for the whole
# suite. Nothing here talks to api.github.com: DHC_GITHUB_API points every
# run at the stand-in, and GH_TOKEN and GITHUB_TOKEN of the caller are
# dropped before anything runs.
#
# The suite takes nothing else from whoever runs it that would change a
# run: a proxy the caller's environment names (`http_proxy`, `https_proxy`,
# `all_proxy`, `no_proxy`, in small letters or capitals) would take the
# requests away from the stand-in, and a bound of the caller's
# (DHC_GOVERNANCE_MAX_WAIT) would cut the waits short. They are dropped with
# the two tokens; a case that needs one sets it for its own run.
#
# The stand-in answers from files, read anew for each request:
#
#   $SB/github/<path, / as __>.anon.json    the answer to a request without
#                                           an Authorization header
#   $SB/github/<path, / as __>.token.json   the answer to one that carries
#                                           the suite's token
#   $SB/github/<the same>.queue/<n>.json    answers given once each, lowest
#                                           number first, before the standing
#                                           one (the rate limit cases)
#
# An answer is {"path", "status", "headers", "body"}; a body of null is no
# body at all. A "text" beside them is a body sent as it stands, no JSON
# (`answer_text`). A status of 0 is no answer at all: the stand-in takes the
# request, logs it and closes the connection without a word (`no_answer`).
# An answer whose headers name a `content-length` goes out with that one in
# place of the body's own length: where it is greater, the answer breaks off
# before its end (case 76).
# The path is matched without its query. A path with no answer on file for
# that credential gets 404 {"message": "Not Found"}; any method other than
# GET gets 405.
#
# Every request is one line of $LOG, with its query:
#
#   GET /repos/acme/cat/keys?per_page=100 auth=present
#
#   auth=present   the header is exactly `Authorization: Bearer <the token>`
#   auth=other     any other Authorization value; answered 401
#                  {"message": "Bad credentials"}
#   auth=none      no Authorization header
#   headers=bad    one more word at the line's end when the request lacks
#                  `Accept: application/vnd.github+json`,
#                  `X-GitHub-Api-Version: 2022-11-28` or a User-Agent that
#                  begins with `dhc-pipeline `; it is answered as usual
#
# `run` fails a case whose log holds a method other than GET (the command
# changes nothing on GitHub, case 43), `auth=other` or `headers=bad`.
#
# The stand-in speaks plain http. Its program speaks TLS instead where it is
# started with a certificate and that certificate's key as two arguments
# more: case 79 starts such a listener of its own, with a certificate it
# makes for 127.0.0.1 and keeps in the sandbox.
#
# The base state is "GitHub holds everything" for the repository acme/cat:
# the answers of scripts/testdata/preflight/ (its README.md says where each
# comes from) and a root with a small catalogue-policy.yaml and two committed
# rulesets. Every case starts from it (`begin`), changes one thing (`answer`,
# `edit_answer`, `queue`, `variant`, or a file under $ROOT), runs the command
# once (`run`) and asserts its own line and result, never the whole output.
# Case 34 alone holds the whole output and the totals of the closing line.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PREFLIGHT="$HERE/preflight.sh"
DATA="$HERE/testdata/preflight"
TOKEN="tok-preflight-suite-0000" # made up; `run` fails a case whose output holds it
unset GH_TOKEN GITHUB_TOKEN
unset http_proxy https_proxy HTTP_PROXY HTTPS_PROXY ALL_PROXY all_proxy no_proxy NO_PROXY DHC_GOVERNANCE_MAX_WAIT
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
die() { echo "preflight_test.sh: $*" >&2; exit 2; }

SB=$(mktemp -d)
ROOT="$SB/root"
LOG="$SB/requests.log"
mkdir -p "$SB/base/github" "$SB/base/root/.github/rulesets"

# ---- the stand-in for GitHub ------------------------------------------------
cat > "$SB/server.py" <<'PY'
import http.server, json, os, sys
answers, log, portfile, token = sys.argv[1:5]

class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def __getattr__(self, name):  # do_GET, do_POST, do_anything: one answer, so every method is logged
        if name.startswith("do_"):
            return self.answer
        raise AttributeError(name)

    def answer(self):
        sent = self.headers.get("Authorization")
        auth = "none" if sent is None else "present" if sent == f"Bearer {token}" else "other"
        owed = (self.headers.get("Accept") == "application/vnd.github+json"
                and self.headers.get("X-GitHub-Api-Version") == "2022-11-28"
                and (self.headers.get("User-Agent") or "").startswith("dhc-pipeline "))
        with open(log, "a") as f:
            f.write(f"{self.command} {self.path} auth={auth}{'' if owed else ' headers=bad'}\n")
        if self.command != "GET":
            return self.reply(405, {}, {"message": "Method Not Allowed"})
        if auth == "other":
            return self.reply(401, {}, {"message": "Bad credentials"})
        cred = "token" if auth == "present" else "anon"
        stem = os.path.join(answers, self.path.split("?")[0].strip("/").replace("/", "__") + "." + cred)
        queue = stem + ".queue"
        left = sorted(os.listdir(queue), key=lambda name: int(name.split(".")[0])) if os.path.isdir(queue) else []
        chosen = os.path.join(queue, left[0]) if left else stem + ".json"
        if not os.path.isfile(chosen):
            return self.reply(404, {}, {"message": "Not Found"})
        with open(chosen) as f:
            answer = json.load(f)
        if left:
            os.remove(chosen)
        if answer["status"] == 0:  # no answer: the request is taken and logged, the connection closed
            self.close_connection = True
            return
        self.reply(answer["status"], answer.get("headers") or {}, answer.get("body"), answer.get("text"))

    def reply(self, status, headers, body, text=None):
        data = text.encode() if text is not None else b"" if body is None else json.dumps(body).encode()
        self.send_response(status)
        for k, v in headers.items():
            self.send_header(k, str(v))
        if data and not any(k.lower() == "content-type" for k in headers):
            self.send_header("Content-Type", "application/json" if text is None else "text/html")
        if status != 204 and not any(k.lower() == "content-length" for k in headers):
            self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
if len(sys.argv) > 5:  # a certificate and its key: this listener speaks TLS
    import ssl
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.load_cert_chain(sys.argv[5], sys.argv[6])
    server.socket = tls.wrap_socket(server.socket, server_side=True)
with open(portfile, "w") as f:
    f.write(str(server.server_address[1]))
server.serve_forever()
PY
python3 "$SB/server.py" "$SB/github" "$LOG" "$SB/port" "$TOKEN" >"$SB/server.log" 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null; rm -rf "$SB"' EXIT
for _ in $(seq 50); do [ -s "$SB/port" ] && break; sleep 0.1; done
[ -s "$SB/port" ] || die "the stand-in for GitHub did not start: $(cat "$SB/server.log")"
API="http://127.0.0.1:$(cat "$SB/port")"
export DHC_GITHUB_API="$API"

# ---- the base state, laid out once ------------------------------------------
# The answers: each file of testdata named <read>.<anon|token>.json, under
# the name the stand-in looks for. A file with a third word in its name
# (<read>.<anon|token>.<variant>.json) is no part of the base state.
key() { local path=${1%%\?*}; printf '%s' "${path//\//__}"; }
for f in "$DATA"/*.json; do
  name=$(basename "$f" .json); cred=${name##*.}; read_name=${name%.*}
  case "$cred" in anon|token) ;; *) continue ;; esac
  case "$read_name" in *.*) continue ;; esac
  path=$(jq -er '.path' "$f") || die "$f names no path"
  cp "$f" "$SB/base/github/$(key "$path").$cred.json"
done

# The root: three workflows, written in an order that is not the order of
# their names, so that "file order" is this file's. Three secrets of the
# repository across the first two (two of them declared by both), a job that
# names neither an environment nor a secret, and two environments named by
# two jobs of the third, one of them with one secret. The release keys are
# the real file's, as scripts/release-policy.sh insists on all of them.
cat > "$SB/base/root/catalogue-policy.yaml" <<'YAML'
release:
  public: true
  fail_closed: false
  publish_policy: on-change
  page: true
  provenance: report
  schedule: "47 4 * * *"
  platforms:
    - linux/amd64
    - linux/arm64
workflows:
  renovate.yml:
    secrets: [DHI_USERNAME, DHI_TOKEN, RENOVATE_TOKEN]
  build.yml:
    secrets: [DHI_USERNAME, DHI_TOKEN]
    jobs:
      release:
        permissions:
          contents: read
  rescan.yml:
    jobs:
      page:
        environment: github-pages
      status-data:
        environment: status-data
        secrets: [STATUS_DATA_DEPLOY_KEY]
YAML
# Two committed rulesets, one of them with a deploy key as bypass actor: this
# repository's own two files, the source renamed. Their conditions and rules
# are those of the measured answers ruleset-main_sec.anon.json and
# ruleset-status-data-writer.anon.json: GitHub holds them as committed. Their
# bypass lists are those of the answers measured with the token,
# ruleset-main_sec.token.json and ruleset-status-data-writer.token.json:
# GitHub shows such a list to a reader with a token alone.
cat > "$SB/base/root/.github/rulesets/main_sec.json" <<'JSON'
{
 "id": 20716271,
 "name": "main_sec",
 "target": "branch",
 "source_type": "Repository",
 "source": "acme/cat",
 "enforcement": "active",
 "conditions": {"ref_name": {"exclude": [], "include": ["~DEFAULT_BRANCH"]}},
 "rules": [
  {"type": "non_fast_forward"},
  {"type": "pull_request", "parameters": {
   "required_approving_review_count": 1, "dismiss_stale_reviews_on_push": false,
   "required_reviewers": [], "require_code_owner_review": false,
   "require_last_push_approval": false, "required_review_thread_resolution": true,
   "require_extra_approval_for_unattributed_changes": true, "allowed_merge_methods": ["squash"]}},
  {"type": "required_linear_history"},
  {"type": "required_status_checks", "parameters": {
   "strict_required_status_checks_policy": true, "do_not_enforce_on_create": false,
   "required_status_checks": [
    {"context": "yamllint, pin lint, policy tests", "integration_id": 15368},
    {"context": "go module (e2e)", "integration_id": 15368},
    {"context": "go module (rescan tool)", "integration_id": 15368},
    {"context": "render + policy gate", "integration_id": 15368},
    {"context": "e2e gate", "integration_id": 15368},
    {"context": "build gate", "integration_id": 15368},
    {"context": "PR body", "integration_id": 15368}]}},
  {"type": "required_signatures"},
  {"type": "deletion"},
  {"type": "code_scanning", "parameters": {"code_scanning_tools": [
   {"tool": "CodeQL", "security_alerts_threshold": "all", "alerts_threshold": "errors"}]}}
 ],
 "bypass_actors": [{"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}]
}
JSON
cat > "$SB/base/root/.github/rulesets/status-data-writer.json" <<'JSON'
{
 "name": "status-data-writer",
 "target": "branch",
 "enforcement": "active",
 "conditions": {"ref_name": {"include": ["refs/heads/status-data"], "exclude": []}},
 "rules": [{"type": "creation"}, {"type": "update"}],
 "bypass_actors": [{"actor_id": null, "actor_type": "DeployKey", "bypass_mode": "always"}]
}
JSON

# ---- helpers ----------------------------------------------------------------
base() { # the base state again: every answer and the root as laid out above, no request logged
  rm -rf "$SB/github" "$ROOT"
  cp -R "$SB/base/github" "$SB/github"
  cp -R "$SB/base/root" "$ROOT"
  : > "$LOG"
}
begin() { # name: a case starts from the base state; its lines carry the name
  CASE=$1; CMD=$PREFLIGHT; ARGS=(acme/cat "$ROOT")
  base
}
write_answer() { # file path status [body as JSON] ["Header: value" ...]
  local file=$1 path=$2 status=$3 body=${4:-null}
  shift 3; [ $# -eq 0 ] || shift
  jq -n --indent 1 --arg path "${path%%\?*}" --argjson status "$status" --argjson body "$body" \
    '{path: $path, status: $status, headers: ($ARGS.positional | map(capture("^(?<key>[^:]+): (?<value>.*)$")) | from_entries), body: $body}' \
    --args "$@" > "$file" || die "no answer written for $path: status '$status', body '$body'"
}
answer() { # path anon|token status [body as JSON] ["Header: value" ...]: the standing answer to that read from here on; without a body, none is sent
  local path=$1 cred=$2; shift 2
  write_answer "$SB/github/$(key "$path").$cred.json" "$path" "$@"
}
edit_answer() { # path anon|token filter: the standing answer's body changed by that jq filter, status and headers as they were
  local file; file="$SB/github/$(key "$1").$2.json"
  [ -f "$file" ] || die "edit_answer: no $2 answer on file for $1"
  jq --indent 1 ".body |= ($3)" "$file" > "$file.new" && mv "$file.new" "$file" || die "edit_answer: $1: the filter failed: $3"
}
queue() { # path anon|token status [body as JSON] ["Header: value" ...]: one answer given once, before the standing one; several are given in the order queued
  # The stand-in deletes an answer once given, so the new one is numbered
  # after the highest still waiting, not after their count: queued behind a
  # run that used some up, it must not take a waiting answer's name.
  local path=$1 cred=$2 dir last; shift 2
  dir="$SB/github/$(key "$path").$cred.queue"
  mkdir -p "$dir"
  last=$(ls "$dir" | sed 's/\.json$//' | sort -n | tail -1)
  write_answer "$dir/$(( ${last:-0} + 1 )).json" "$path" "$@"
}
answer_text() { # path anon|token status text ["Header: value" ...]: the standing answer to that read, its body this text as it stands and no JSON
  local path=$1 cred=$2 status=$3 text=$4 file; shift 4
  file="$SB/github/$(key "$path").$cred.json"
  write_answer "$file" "$path" "$status" null "$@"
  jq --indent 1 --arg text "$text" '.text = $text' "$file" > "$file.new" && mv "$file.new" "$file" || die "answer_text: no text written for $path"
}
no_answer() { # path anon|token: from here on that read gets no answer at all; the stand-in takes the request, logs it and closes the connection
  answer "$1" "$2" 0
}
variant() { # name: the answer testdata holds as <read>.<anon|token>.<variant>.json, named without its .json, becomes the standing answer to its read for that credential
  local file="$DATA/$1.json" named=${1%.*} path
  [ -f "$file" ] || die "variant: testdata holds no $1.json"
  path=$(jq -er '.path' "$file") || die "$file names no path"
  cp "$file" "$SB/github/$(key "$path").${named##*.}.json"
}
run() { # [VAR=value ...] [env -u VAR ...]: one run of $CMD with $ARGS, the token given as GH_TOKEN unless a VAR=value changes it or `env -u GH_TOKEN` takes the name out again; sets OUT, ERR and RC
  # It fails the case by itself on a run cut off, on the token's text in the
  # output, on a request that is no GET, on an Authorization header that is
  # not the token's, and on a request without the three headers every request
  # owes.
  local lines
  : > "$LOG"
  env GH_TOKEN="$TOKEN" "$@" timeout 20 "$CMD" "${ARGS[@]}" >"$SB/stdout" 2>"$SB/stderr"; RC=$?
  OUT=$(cat "$SB/stdout"); ERR=$(cat "$SB/stderr")
  [ "$RC" -ne 124 ] || fail "$CASE: the run was cut off after 20 seconds" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
  if grep -qF -- "$TOKEN" "$SB/stdout" "$SB/stderr"; then
    fail "$CASE: the output holds the token's text" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
  fi
  lines=$(grep -v '^GET ' "$LOG")
  [ -z "$lines" ] || fail "$CASE: a request that is no read; the command may send nothing but GET" "$lines"
  lines=$(grep -E ' auth=other( |$)' "$LOG")
  [ -z "$lines" ] || fail "$CASE: a request carried an Authorization header that is not exactly 'Bearer <the token>'" "$lines"
  lines=$(grep ' headers=bad$' "$LOG")
  [ -z "$lines" ] || fail "$CASE: a request lacked 'Accept: application/vnd.github+json', 'X-GitHub-Api-Version: 2022-11-28' or a User-Agent that begins with 'dhc-pipeline '" "$lines"
}
logged() { [ -s "$LOG" ] && cat "$LOG" || echo "(none)"; } # every request since the last run began, for a failure's detail
reads() { # path: how many requests since the last run began went to that path, whatever their query, method or token
  awk -v want="/${1%%\?*}" '{ path = $2; sub(/\?.*/, "", path); if (path == want) n++ } END { print n + 0 }' "$LOG"
}
expect_line() { # label line: standard output holds that whole line, once
  local n; n=$(grep -cxF -- "$2" <<<"$OUT")
  [ "$n" -eq 1 ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted this line once, found it $n time(s):" "$2" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
}
expect_no_line() { # label thing [state]: standard output holds no line for that thing; with a state (ok, missing, not read), none in that state
  # A line is `<state>  <thing> (<what needs it>): ...`, so the thing is what
  # stands between the state and " (", however the state is padded. The line
  # of `environment status-data` is therefore not the line of `rules of
  # environment status-data` nor that of a secret of that environment.
  local lines
  lines=$(THING="$2" STATE="${3:-}" awk 'BEGIN { thing = ENVIRON["THING"]; state = ENVIRON["STATE"]; n = split("not read|missing|ok", known, "|") }
    { found = ""
      for (i = 1; i <= n; i++) if (substr($0, 1, length(known[i]) + 1) == known[i] " ") { found = known[i]; break }
      if (found == "" || (state != "" && state != found)) next
      rest = substr($0, length(found) + 1); sub(/^ +/, "", rest)
      if (substr(rest, 1, length(thing) + 2) == thing " (") print }' <<<"$OUT")
  [ -z "$lines" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted no ${3:+$3 }line for: $2" "found:" "$lines"
}
expect_after() { # label line next: in standard output the line directly after that line is that next line
  local got
  got=$(LINE="$2" awk 'BEGIN { line = ENVIRON["LINE"] } seen { print; exit } $0 == line { seen = 1 }' <<<"$OUT")
  [ -n "$got" ] && [ "$got" = "$3" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted directly after the line:" "$2" "this line:" "$3" "found there:" "${got:-(nothing: that line is absent or the last one)}" "standard output:" "${OUT:-(nothing)}"
}
expect_below() { # label line other...: in standard output that line stands below every one of these other lines, whatever their own order
  local label=$1 line=$2 at where other; shift 2
  at=$(grep -nxF -- "$line" <<<"$OUT" | head -1 | cut -d: -f1)
  for other in "$@"; do
    where=$(grep -nxF -- "$other" <<<"$OUT" | tail -1 | cut -d: -f1)
    [ -n "$at" ] && [ -n "$where" ] && [ "$where" -lt "$at" ] && continue
    fail "$CASE: $label" "wanted this line:" "$line" "below this one:" "$other" "standard output:" "${OUT:-(nothing)}"
    return
  done
  pass "$CASE: $label"
}
expect_no_text() { # label out|err pattern: that stream of the run, standard output or standard error, holds no line that matches the extended regular expression
  local lines
  case "$2" in
    out) lines=$(grep -E -- "$3" <<<"$OUT") ;;
    err) lines=$(grep -E -- "$3" <<<"$ERR") ;;
    *) die "expect_no_text: out or err, not '$2'" ;;
  esac
  [ -z "$lines" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted no line that matches: $3" "found:" "$lines"
}
expect_rc() { # label n: the run's result
  [ "$RC" -eq "$2" ] && pass "$CASE: $1" || fail "$CASE: $1" "wanted result $2, got $RC" "standard error:" "${ERR:-(nothing)}"
}
expect_read() { # label path[?query] present|none [times]: that read sent as written, that often (once), with or without a token, and the path read in no other way
  local times=${4:-1} exact
  exact=$(grep -cxF -- "GET /$2 auth=$3" "$LOG")
  [ "$exact" -eq "$times" ] && [ "$(reads "$2")" -eq "$times" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted $times request(s) 'GET /$2 auth=$3' and no other to that path; all requests of the run:" "$(logged)"
}
expect_no_read() { # label path: no request went to that path
  [ "$(reads "$2")" -eq 0 ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted no request to /$2; all requests of the run:" "$(logged)"
}
expect_bypass_read() { # label path: that path, a ruleset's detail, was read once with the token, which is the command's read for the bypass list, once without one, which is the governance script's, and in no other way
  [ "$(grep -cxF -- "GET /$2 auth=present" "$LOG")" -eq 1 ] && [ "$(grep -cxF -- "GET /$2 auth=none" "$LOG")" -eq 1 ] && [ "$(reads "$2")" -eq 2 ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted one request 'GET /$2 auth=present', one 'GET /$2 auth=none' and no other to that path; all requests of the run:" "$(logged)"
}
expect_no_auth() { # label: no request of the run carried an Authorization header, neither the token's nor any other
  local lines; lines=$(grep -E ' auth=(present|other)( |$)' "$LOG")
  [ -z "$lines" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted every request without an Authorization header; these carried one:" "$lines"
}

# ---- the footing ------------------------------------------------------------
# Before any case: the stand-in does what the cases lean on, and the base
# state is one the two scripts the command runs accept, so a failing case
# below is the command's and not the suite's.
base
ACCEPT=(-H "Accept: application/vnd.github+json"); VERSION=(-H "X-GitHub-Api-Version: 2022-11-28"); AGENT=(-A "dhc-pipeline preflight_test")
BEARER=(-H "Authorization: Bearer $TOKEN")
bare() { # curl arguments: the status of one request to the stand-in, its body in $SB/probe
  curl -s -o "$SB/probe" -w '%{http_code}' "$@"
}
probe() { bare "${ACCEPT[@]}" "${VERSION[@]}" "${AGENT[@]}" "$@"; } # the same, with the three headers every request owes
SECRETS="repos/acme/cat/actions/secrets"
queue repos/acme/cat anon 429 '{"message": "queued"}' 'retry-after: 30'
# per path and per credential; no body with 204; nothing on file; another method; a queued answer once
GOT="$(probe "$API/$SECRETS?per_page=100")"
GOT="$GOT $(probe "${BEARER[@]}" "$API/$SECRETS?per_page=100") $(jq -r '.secrets | length' "$SB/probe")"
GOT="$GOT $(probe "${BEARER[@]}" "$API/repos/acme/cat/vulnerability-alerts") $(wc -c < "$SB/probe" | tr -d ' ')"
GOT="$GOT $(probe "$API/repos/acme/cat/pages")"
GOT="$GOT $(probe "$API/repos/acme/dog") $(jq -c . "$SB/probe")"
GOT="$GOT $(probe -X POST "$API/repos/acme/cat/keys?per_page=100")"
GOT="$GOT $(probe -D "$SB/probe.headers" "$API/repos/acme/cat") $(tr -d '\r' < "$SB/probe.headers" | grep -ci '^retry-after: 30$')"
GOT="$GOT $(probe "$API/repos/acme/cat") $(jq -r '.full_name' "$SB/probe")"
# another Authorization value: a longer token, and the right token under another scheme
GOT="$GOT $(probe -H "Authorization: Bearer $TOKEN-and-more" "$API/$SECRETS") $(jq -c . "$SB/probe")"
GOT="$GOT $(probe -H "Authorization: token $TOKEN" "$API/repos/acme/cat")"
# one of the three headers lacking, each in turn: answered as usual, marked in the log
GOT="$GOT $(bare "${VERSION[@]}" "${AGENT[@]}" "$API/repos/acme/cat")"
GOT="$GOT $(bare "${ACCEPT[@]}" "${AGENT[@]}" "$API/repos/acme/cat")"
GOT="$GOT $(bare "${ACCEPT[@]}" "${VERSION[@]}" "${BEARER[@]}" "$API/repos/acme/cat") $(jq -r '.permissions.admin' "$SB/probe")"
# two answers queued, one given, a third queued behind the one still waiting: each is given once, in the order queued
queue repos/acme/cat/pages anon 500; queue repos/acme/cat/pages anon 502
GOT="$GOT $(probe "$API/repos/acme/cat/pages")"
queue repos/acme/cat/pages anon 503
GOT="$GOT $(probe "$API/repos/acme/cat/pages") $(probe "$API/repos/acme/cat/pages") $(probe "$API/repos/acme/cat/pages")"
WANT='401 200 4 204 0 404 404 {"message":"Not Found"} 405 429 1 200 acme/cat 401 {"message":"Bad credentials"} 401 200 200 200 true 500 502 503 404'
LOGGED=$(cat "$LOG")
WANT_LOGGED="GET /$SECRETS?per_page=100 auth=none
GET /$SECRETS?per_page=100 auth=present
GET /repos/acme/cat/vulnerability-alerts auth=present
GET /repos/acme/cat/pages auth=none
GET /repos/acme/dog auth=none
POST /repos/acme/cat/keys?per_page=100 auth=none
GET /repos/acme/cat auth=none
GET /repos/acme/cat auth=none
GET /$SECRETS auth=other
GET /repos/acme/cat auth=other
GET /repos/acme/cat auth=none headers=bad
GET /repos/acme/cat auth=none headers=bad
GET /repos/acme/cat auth=present headers=bad
GET /repos/acme/cat/pages auth=none
GET /repos/acme/cat/pages auth=none
GET /repos/acme/cat/pages auth=none
GET /repos/acme/cat/pages auth=none"
[ "$GOT" = "$WANT" ] && [ "$LOGGED" = "$WANT_LOGGED" ] && [ "$(reads "$SECRETS")" -eq 3 ] \
  && pass "footing: the stand-in answers per path and per credential, 404 where nothing is on file, 405 to another method, 401 to an Authorization header that is not the token's, queued answers once each in their order, and logs every request with its token and its three headers" \
  || fail "footing: the stand-in for GitHub" "wanted: $WANT" "got:    $GOT" "wanted these requests logged:" "$WANT_LOGGED" "logged:" "$LOGGED"

# No answer at all, and a body that is no JSON. A read scripted with
# `no_answer` gets nothing back for as long as that stands: curl reports the
# status 000 and ends with 52, its result for an empty reply, and the request
# is logged all the same; the next path is answered as ever. A body scripted
# with `answer_text` arrives as it stands, under the status and the content
# type given.
base
no_answer repos/acme/cat/keys token
answer_text repos/acme/cat/pages token 502 '<html><body><h1>502 Bad Gateway</h1></body></html>' 'content-type: text/html'
GOT="$(probe "${BEARER[@]}" "$API/repos/acme/cat/keys?per_page=100"; echo "/$?") $(probe "${BEARER[@]}" "$API/repos/acme/cat/keys?per_page=100"; echo "/$?") $(probe "$API/repos/acme/cat")"
GOT="$GOT $(probe -D "$SB/probe.headers" "${BEARER[@]}" "$API/repos/acme/cat/pages") $(cat "$SB/probe") $(tr -d '\r' < "$SB/probe.headers" | grep -ci '^content-type: text/html$')"
WANT='000/52 000/52 200 502 <html><body><h1>502 Bad Gateway</h1></body></html> 1'
LOGGED=$(cat "$LOG")
WANT_LOGGED="GET /repos/acme/cat/keys?per_page=100 auth=present
GET /repos/acme/cat/keys?per_page=100 auth=present
GET /repos/acme/cat auth=none
GET /repos/acme/cat/pages auth=present"
[ "$GOT" = "$WANT" ] && [ "$LOGGED" = "$WANT_LOGGED" ] \
  && pass "footing: the stand-in gives no answer where a case scripts none, closing the connection on a request it has logged, and sends a body that is no JSON as it stands" \
  || fail "footing: the stand-in's no answer and its body that is no JSON" "wanted: $WANT" "got:    $GOT" "wanted these requests logged:" "$WANT_LOGGED" "logged:" "$LOGGED"

base
PUBLIC=$("$HERE/release-policy.sh" "$ROOT" public 2>&1); PAGE=$("$HERE/release-policy.sh" "$ROOT" page 2>&1)
[ "$PUBLIC" = true ] && [ "$PAGE" = true ] \
  && pass "footing: release-policy.sh reads public and page as true from the base state's policy file" \
  || fail "footing: release-policy.sh on the base state's policy file" "public: $PUBLIC" "page: $PAGE"

GOVERNANCE=$(timeout 20 "$HERE/check-governance.sh" "$ROOT/.github/rulesets" acme/cat "$SB/governance.json" 2>&1); GOVERNANCE_RC=$?
[ "$GOVERNANCE_RC" -eq 0 ] \
  && jq -e '.reporting.enabled == true and ([.rulesets[] | select(.ok and .differences == []) | .name] == ["main_sec", "status-data-writer"]) and .live_only == []' "$SB/governance.json" >/dev/null 2>&1 \
  && [ "$(grep -c ' auth=none$' "$LOG")" -eq 4 ] && [ "$(wc -l < "$LOG")" -eq 4 ] \
  && pass "footing: check-governance.sh ends with 0 against the base state, reporting on and both rulesets as committed, in four reads without a token that carry the three headers" \
  || fail "footing: check-governance.sh against the base state" "result: $GOVERNANCE_RC" "$GOVERNANCE" "record:" "$(cat "$SB/governance.json" 2>&1)" "requests:" "$(cat "$LOG")"

# ---- the cases --------------------------------------------------------------
# Lines and paths that several cases name.
PAGES_LINE="ok        environment github-pages (rescan.yml job page): GitHub holds it"
STATUS_LINE="ok        environment status-data (rescan.yml job status-data): GitHub holds it"
PAGES_BRANCHES="repos/acme/cat/environments/github-pages/deployment-branch-policies"
STATUS_BRANCHES="repos/acme/cat/environments/status-data/deployment-branch-policies"
PAGES_RULES_LINE="ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer"
STATUS_RULES_LINE="ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer"
PAGES_SECRETS="repos/acme/cat/environments/github-pages/secrets"
STATUS_SECRETS="repos/acme/cat/environments/status-data/secrets"
STATUS_SECRET_LINE="ok        secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub holds it"
KEYS_LINE="ok        deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub holds one with write access"
REPORTING="repos/acme/cat/private-vulnerability-reporting"
REPORTING_LINE="ok        private vulnerability reporting (Req 9.2, register row M15): it is on"
RULESETS="repos/acme/cat/rulesets"
MAIN_SEC_LINE="ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed"
WRITER_LINE="ok        ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed"
MAIN_SEC_DETAIL=$(jq -r '.path' "$DATA/ruleset-main_sec.anon.json") # GitHub's own answer for the one ruleset, by its id
WRITER_DETAIL=$(jq -r '.path' "$DATA/ruleset-status-data-writer.anon.json") # and for the other
# The bypass list of each committed ruleset: one line more for each, directly
# after the ruleset's own line (case 81). So what stood directly after a
# ruleset's line stands directly after its bypass list's line from then on.
MAIN_SEC_BYPASS_LINE="ok        bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed"
WRITER_BYPASS_LINE="ok        bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed"
PUBLIC_LINE="ok        public (release.public: true; Req 2.21): the repository is public"
ISSUES_LINE="ok        issues (Req 6.3: the rescan files each finding as an issue): they are on"
UNSHOWN="GitHub shows no repository acme/cat without a token, so it is private or the name is wrong" # what a 404 of the repository read or of the environments read means, the reason of the lines that hang on it (cases 24, 42 and 58)
PAGES="repos/acme/cat/pages"
PAGE_LINE="ok        the page's source (release.page: true; Req 6.61, register row M23): GitHub Actions"
ALERTS="repos/acme/cat/vulnerability-alerts"
ALERTS_LINE="ok        Dependabot alerts (Req 3.14): they are on"
# An environment's rules beyond its branches, in the shape of GitHub's
# published description 1.1.4, example `environments`: the wait timer (rule
# 3736, 30 minutes) and the reviewers (rule 3755, the user octocat and the
# team justice-league), each cut to a few fields and without `node_id`, as
# in the measured answers. In that example they stand in front of the
# `branch_policy` rule, the wait timer first.
USER_REVIEWER='{"type": "User", "reviewer": {"login": "octocat", "id": 1}}'
TEAM_REVIEWER='{"type": "Team", "reviewer": {"id": 1, "name": "Justice League", "slug": "justice-league"}}'
wait_rule() { # minutes: a wait_timer rule
  printf '{"id": 3736, "type": "wait_timer", "wait_timer": %s}' "$1"
}
review_rule() { # reviewer...: a required_reviewers rule with these reviewers
  local joined; joined=$(IFS=,; echo "$*")
  printf '{"id": 3755, "prevent_self_review": false, "type": "required_reviewers", "reviewers": [%s]}' "$joined"
}
status_rules() { # rule...: the edit of the environments answer that puts these rules in front of status-data's measured branch_policy rule
  local joined; joined=$(IFS=,; echo "$*")
  printf '(.environments[] | select(.name == "status-data")).protection_rules |= [%s] + .' "$joined"
}

# 1: a declared secret of the repository that GitHub holds. DHI_TOKEN is
# declared by two workflows and is one line, naming them in the order the
# policy file writes them (renovate.yml before build.yml), not the order of
# their names; the names of the secrets are read with the token, once.
begin "1 a secret GitHub holds"
run
expect_line "ok, with the workflows that declare it, in the policy file's order" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it"
expect_read "the secrets' names read once, with the token" "repos/acme/cat/actions/secrets?per_page=100" present
expect_rc "result 0" 0

# 2: a declared secret GitHub does not hold. DHI_TOKEN is taken out of the
# names GitHub answers with. Its line says missing and where a person sets
# it, no line calls it ok, the secrets declared before and after it are
# still ok in the same run, and the result is 1.
begin "2 a secret GitHub lacks"
edit_answer repos/acme/cat/actions/secrets token '.secrets |= map(select(.name != "DHI_TOKEN")) | .total_count = (.secrets | length)'
run
expect_line "missing, with its workflows and the place to set it" "missing   secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds no secret of this name; set it at https://github.com/acme/cat/settings/secrets/actions"
expect_no_line "no ok line names it" "secret DHI_TOKEN" ok
expect_line "the secret declared before it is still ok" "ok        secret DHI_USERNAME (renovate.yml, build.yml): GitHub holds it"
expect_line "the secret declared after it is still ok" "ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it"
expect_rc "result 1" 1

# 3: a declared environment GitHub holds. Two jobs of rescan.yml name one
# each, and each is one line that names the workflow and the job. GitHub
# shows a public repository's environments to a reader without a token, so
# that read carries none, although the run has one.
begin "3 an environment GitHub holds"
run
expect_line "github-pages ok, with its workflow and job" "ok        environment github-pages (rescan.yml job page): GitHub holds it"
expect_line "status-data ok, with its workflow and job" "ok        environment status-data (rescan.yml job status-data): GitHub holds it"
expect_read "the environments read once, without the token" "repos/acme/cat/environments?per_page=100" none
expect_rc "result 0" 0

# 4: a declared environment GitHub does not hold. status-data is taken out
# of the environments GitHub answers with. Its line says missing and where a
# person creates it, no line calls it ok, the other declared environment is
# still ok in the same run, and the result is 1.
begin "4 an environment GitHub lacks"
edit_answer repos/acme/cat/environments anon '.environments |= map(select(.name != "status-data")) | .total_count = (.environments | length)'
run
expect_line "missing, with its workflow and job and the place to create it" "missing   environment status-data (rescan.yml job status-data): GitHub holds no environment of this name; create it at https://github.com/acme/cat/settings/environments"
expect_no_line "no ok line names it" "environment status-data" ok
expect_line "the other declared environment is still ok" "ok        environment github-pages (rescan.yml job page): GitHub holds it"
expect_rc "result 1" 1

# 5: an environment's rules as asked: it serves the repository's default
# branch alone, has no reviewer and no wait timer. Each rules line stands
# directly after its environment's line. The default branch comes from the
# repository read and an environment's branches from its own read, each sent
# once and without the token; the environments are still read once. A second
# run renames the default branch to trunk, in the repository's answer and in
# both lists of branches, so that the name in the line is the one GitHub
# answers with and no constant.
begin "5 an environment's rules as asked"
run
expect_line "github-pages: ok, it serves main alone" "ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer"
expect_line "status-data: ok, it serves main alone" "ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer"
expect_after "github-pages: the rules line stands directly after the environment's line" "$PAGES_LINE" "ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer"
expect_after "status-data: the rules line stands directly after the environment's line" "$STATUS_LINE" "ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer"
expect_read "the repository read once, without the token" "repos/acme/cat" none
expect_read "github-pages: its branches read once, without the token" "$PAGES_BRANCHES?per_page=100" none
expect_read "status-data: its branches read once, without the token" "$STATUS_BRANCHES?per_page=100" none
expect_read "the environments still read once, without the token" "repos/acme/cat/environments?per_page=100" none
expect_rc "result 0" 0
edit_answer repos/acme/cat anon '.default_branch = "trunk"'
edit_answer "$PAGES_BRANCHES" anon '.branch_policies[0].name = "trunk"'
edit_answer "$STATUS_BRANCHES" anon '.branch_policies[0].name = "trunk"'
run
expect_line "default branch trunk, github-pages: ok, it serves trunk alone" "ok        rules of environment github-pages (register rows M23 and M36): it serves trunk alone, without reviewers or a wait timer"
expect_line "default branch trunk, status-data: ok, it serves trunk alone" "ok        rules of environment status-data (register rows M23 and M36): it serves trunk alone, without reviewers or a wait timer"
expect_rc "default branch trunk: result 0" 0

# 6: an environment that serves another branch beside the default one, or in
# place of it. The branches GitHub lists for status-data are compared with
# the repository's default branch: the rules line says missing, names what
# the environment serves and what is asked, and where a person changes it.
# No line calls those rules ok; the environment itself is still held, the
# other environment's rules are still ok, and the result is 1. Two runs: a
# second branch in the list, then another branch in place of main.
begin "6 an environment that serves another branch"
edit_answer "$STATUS_BRANCHES" anon '.branch_policies += [.branch_policies[0] | .name = "release/*" | .id += 1] | .total_count = (.branch_policies | length)'
run
expect_line "beside main: missing, naming both branches, what is asked and the place" "missing   rules of environment status-data (register rows M23 and M36): it serves main and release/*, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "beside main: no ok line for its rules" "rules of environment status-data" ok
expect_line "beside main: the environment itself is still ok" "$STATUS_LINE"
expect_line "beside main: the other environment's rules are still ok" "$PAGES_RULES_LINE"
expect_rc "beside main: result 1" 1
base
edit_answer "$STATUS_BRANCHES" anon '.branch_policies[0].name = "staging"'
run
expect_line "in place of main: missing, naming the branch, what is asked and the place" "missing   rules of environment status-data (register rows M23 and M36): it serves staging, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "in place of main: no ok line for its rules" "rules of environment status-data" ok
expect_line "in place of main: the environment itself is still ok" "$STATUS_LINE"
expect_line "in place of main: the other environment's rules are still ok" "$PAGES_RULES_LINE"
expect_rc "in place of main: result 1" 1

# 7: an environment that serves every branch, the state GitHub creates one
# in, and in a second run one that serves protected branches. What it serves
# stands in its entry of the environments answer (`deployment_branch_policy`:
# null, or `protected_branches` true), and its list of branches is read only
# while `custom_branch_policies` is true. That list stays on file as in the
# base state, main alone: a command that reads it whatever the entry says
# would call these rules ok. The other environment's list is still read, its
# rules are still ok, and the result is 1.
begin "7 an environment that serves every branch"
edit_answer repos/acme/cat/environments anon '(.environments[] | select(.name == "status-data")) |= (.deployment_branch_policy = null | .protection_rules |= map(select(.type != "branch_policy")))'
run
expect_line "every branch: missing, naming what it serves, what is asked and the place" "missing   rules of environment status-data (register rows M23 and M36): it serves every branch, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "every branch: no ok line for its rules" "rules of environment status-data" ok
expect_no_read "every branch: its list of branches is not read" "$STATUS_BRANCHES"
expect_read "every branch: the other environment's list is still read once, without the token" "$PAGES_BRANCHES?per_page=100" none
expect_line "every branch: the other environment's rules are still ok" "$PAGES_RULES_LINE"
expect_rc "every branch: result 1" 1
base
edit_answer repos/acme/cat/environments anon '(.environments[] | select(.name == "status-data")).deployment_branch_policy = {"protected_branches": true, "custom_branch_policies": false}'
run
expect_line "protected branches: missing, naming what it serves, what is asked and the place" "missing   rules of environment status-data (register rows M23 and M36): it serves protected branches, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "protected branches: no ok line for its rules" "rules of environment status-data" ok
expect_no_read "protected branches: its list of branches is not read" "$STATUS_BRANCHES"
expect_read "protected branches: the other environment's list is still read once, without the token" "$PAGES_BRANCHES?per_page=100" none
expect_line "protected branches: the other environment's rules are still ok" "$PAGES_RULES_LINE"
expect_rc "protected branches: result 1" 1

# 51: a listed policy of type tag. GitHub's list holds branch and tag
# policies alike and tells them apart by `type` alone, so a tag named as the
# default branch is not the default branch, and a tag is printed as
# `tag <name>`. Two runs: the one listed policy turned into a tag of the name
# main, then the branch main with a tag policy beside it. The entry's shape
# is that of GitHub's published description 1.1.4: schema
# `deployment-branch-policy` (`type` is `branch` or `tag`) and its example
# `deployment-branch-policy-single-tag` (id 364663, name v1, type tag), here
# with the name v* and without `node_id`, as in the measured lists. A third
# run is a guard: the one listed policy without any `type`, the shape of the
# entries in that description's list example `deployment-branch-policies-list`
# (its schema requires no field). Such an entry is a branch, so the rules are
# ok and the command does not stumble over the absent field.
begin "51 a policy of type tag"
edit_answer "$STATUS_BRANCHES" anon '.branch_policies[0].type = "tag"'
run
expect_line "a tag named main: missing, printed as a tag" "missing   rules of environment status-data (register rows M23 and M36): it serves tag main, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "a tag named main: no ok line for its rules" "rules of environment status-data" ok
expect_rc "a tag named main: result 1" 1
base
edit_answer "$STATUS_BRANCHES" anon '.branch_policies += [{"id": 364663, "name": "v*", "type": "tag"}] | .total_count = (.branch_policies | length)'
run
expect_line "a tag beside main: missing, the branch as its name and the tag as a tag" "missing   rules of environment status-data (register rows M23 and M36): it serves main and tag v*, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "a tag beside main: no ok line for its rules" "rules of environment status-data" ok
expect_rc "a tag beside main: result 1" 1
base
edit_answer "$STATUS_BRANCHES" anon '.branch_policies[0] |= del(.type)'
run
expect_line "an entry without a type: it is a branch, the rules are ok" "$STATUS_RULES_LINE"
expect_rc "an entry without a type: result 0" 0

# 52: custom branches and none listed. The environment's entry says it has a
# list of its own (`custom_branch_policies` true, as in the base state) and
# that list is empty, so it serves no branch at all. The line says so in
# words and does not print an empty list.
begin "52 an environment whose list of branches is empty"
edit_answer "$STATUS_BRANCHES" anon '.branch_policies = [] | .total_count = 0'
run
expect_line "missing, it serves no branch" "missing   rules of environment status-data (register rows M23 and M36): it serves no branch, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "no ok line for its rules" "rules of environment status-data" ok
expect_rc "result 1" 1

# 8: a reviewer on an environment. Reviewers are a rule of type
# `required_reviewers` among the `protection_rules` of the environment's
# entry (its shape: see `review_rule` above). The environment still serves
# main alone, so the line says that in the words of the ok line and then
# names the count. Two runs: the first of the two reviewers alone, then both.
begin "8 a reviewer on an environment"
edit_answer repos/acme/cat/environments anon "$(status_rules "$(review_rule "$USER_REVIEWER")")"
run
expect_line "one reviewer: missing, what it serves in the ok line's words, then the count" "missing   rules of environment status-data (register rows M23 and M36): it serves main alone, has 1 reviewer, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "one reviewer: no ok line for its rules" "rules of environment status-data" ok
expect_line "one reviewer: the other environment's rules are still ok" "$PAGES_RULES_LINE"
expect_rc "one reviewer: result 1" 1
base
edit_answer repos/acme/cat/environments anon "$(status_rules "$(review_rule "$USER_REVIEWER" "$TEAM_REVIEWER")")"
run
expect_line "two reviewers: missing, the count in the plural" "missing   rules of environment status-data (register rows M23 and M36): it serves main alone, has 2 reviewers, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "two reviewers: no ok line for its rules" "rules of environment status-data" ok
expect_line "two reviewers: the other environment's rules are still ok" "$PAGES_RULES_LINE"
expect_rc "two reviewers: result 1" 1

# 9: a wait timer on an environment. It is a rule of type `wait_timer` among
# the entry's `protection_rules`, its value the minutes (its shape: see
# `wait_rule` above). Run 1: status-data serves main alone and waits 30
# minutes. Run 2 holds several parts in one line: it serves staging, has one
# reviewer and waits 30 minutes; the parts stand in this order, joined with
# ", ", whatever the order of the rules in the answer (there the wait timer
# comes first, as in the description's example). Run 3 is a guard: a rule
# whose value is 0 is no wait timer, so the rules are ok. Run 4: a wait timer
# of 1 is "1 minute", in the singular as "1 reviewer" is.
begin "9 a wait timer on an environment"
edit_answer repos/acme/cat/environments anon "$(status_rules "$(wait_rule 30)")"
run
expect_line "30 minutes: missing, what it serves in the ok line's words, then the minutes" "missing   rules of environment status-data (register rows M23 and M36): it serves main alone, has a wait timer of 30 minutes, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "30 minutes: no ok line for its rules" "rules of environment status-data" ok
expect_rc "30 minutes: result 1" 1
base
edit_answer "$STATUS_BRANCHES" anon '.branch_policies[0].name = "staging"'
edit_answer repos/acme/cat/environments anon "$(status_rules "$(wait_rule 30)" "$(review_rule "$USER_REVIEWER")")"
run
expect_line "another branch, a reviewer and a wait timer: missing, the three parts in their order" "missing   rules of environment status-data (register rows M23 and M36): it serves staging, has 1 reviewer, has a wait timer of 30 minutes, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "another branch, a reviewer and a wait timer: no ok line for its rules" "rules of environment status-data" ok
expect_rc "another branch, a reviewer and a wait timer: result 1" 1
base
edit_answer repos/acme/cat/environments anon "$(status_rules "$(wait_rule 0)")"
run
expect_line "a wait timer of 0: it is none, the rules are ok" "$STATUS_RULES_LINE"
expect_rc "a wait timer of 0: result 0" 0
base
edit_answer repos/acme/cat/environments anon "$(status_rules "$(wait_rule 1)")"
run
expect_line "1 minute: missing, the minute in the singular" "missing   rules of environment status-data (register rows M23 and M36): it serves main alone, has a wait timer of 1 minute, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "1 minute: no ok line for its rules" "rules of environment status-data" ok
expect_rc "1 minute: result 1" 1

# 10: a declared secret of an environment that GitHub holds. The job
# status-data of rescan.yml declares STATUS_DATA_DEPLOY_KEY under its own
# `secrets`, so it is a secret of that job's environment, and its line names
# the environment, the workflow and the job. GitHub shows the names of an
# environment's secrets to no reader without a token, so that read carries
# the token, once. The repository's own secrets on file do not hold this
# name, so the line cannot come from their read. github-pages, whose job
# declares no secret, has no such read. The line stands after all
# environments: in the base state that is directly after the rules of
# status-data, the last environment. A second run writes status-data's job
# in front of page's: the line still stands below the lines of every
# environment, not between two environments.
begin "10 a secret of an environment GitHub holds"
run
expect_line "ok, with its environment, workflow and job" "$STATUS_SECRET_LINE"
expect_after "it stands directly after the last environment's rules line" "$STATUS_RULES_LINE" "$STATUS_SECRET_LINE"
expect_read "the names of status-data's secrets read once, with the token" "$STATUS_SECRETS?per_page=100" present
expect_no_read "github-pages, whose job declares no secret: its secrets are not read" "$PAGES_SECRETS"
expect_rc "result 0" 0
base
grep -qx '  rescan.yml:' "$ROOT/catalogue-policy.yaml" || die "case 10: the base state's policy file has no rescan.yml to write anew"
{ sed '/^  rescan.yml:$/,$d' "$SB/base/root/catalogue-policy.yaml"; cat <<'YAML'; } > "$ROOT/catalogue-policy.yaml"
  rescan.yml:
    jobs:
      status-data:
        environment: status-data
        secrets: [STATUS_DATA_DEPLOY_KEY]
      page:
        environment: github-pages
YAML
run
expect_below "its environment declared first: the line stands below the lines of every environment" "$STATUS_SECRET_LINE" "$STATUS_LINE" "$STATUS_RULES_LINE" "$PAGES_LINE" "$PAGES_RULES_LINE"
expect_rc "its environment declared first: result 0" 0

# 11: a secret of an environment that GitHub does not hold. The environment
# status-data is there and its list of secrets is empty (the list's shape
# with no entry, `total_count` 0). The secret's line says missing and where a
# person sets it, no line calls it ok, the environment's own line and its
# rules line are still ok, and the result is 1. A second run puts the name
# among the repository's secrets, in the shape of the entries there, while
# the environment's list stays empty: a secret of the repository is not one
# of the environment, so the line is still missing.
begin "11 a secret of an environment GitHub lacks"
STATUS_SECRET_LACKING="missing   secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub holds no secret of this name in that environment; set it at https://github.com/acme/cat/settings/environments"
edit_answer "$STATUS_SECRETS" token '.secrets = [] | .total_count = 0'
run
expect_line "missing, with its environment, workflow and job and the place to set it" "$STATUS_SECRET_LACKING"
expect_no_line "no ok line names it" "secret STATUS_DATA_DEPLOY_KEY of environment status-data" ok
expect_line "the environment's own line is still ok" "$STATUS_LINE"
expect_line "the environment's rules are still ok" "$STATUS_RULES_LINE"
expect_rc "result 1" 1
base
edit_answer "$STATUS_SECRETS" token '.secrets = [] | .total_count = 0'
edit_answer repos/acme/cat/actions/secrets token '.secrets += [.secrets[0] | .name = "STATUS_DATA_DEPLOY_KEY"] | .total_count = (.secrets | length)'
run
expect_line "the name among the repository's secrets: still missing" "$STATUS_SECRET_LACKING"
expect_no_line "the name among the repository's secrets: no ok line names it" "secret STATUS_DATA_DEPLOY_KEY of environment status-data" ok
expect_rc "the name among the repository's secrets: result 1" 1

# 12: an environment GitHub does not hold at all. status-data is taken out
# of the environments GitHub answers with, as in case 4. What hangs on it is
# missing for the same reason and with the same place: its rules line,
# directly after the environment's line, and the line of the secret its job
# declares. Nothing is read for an environment that is not there: not its
# list of branches and not the names of its secrets. That last answer stays
# on file as in the base state, the name in it, so a command that reads it
# anyway would call the secret ok. The result is 1.
begin "12 an environment GitHub lacks: its rules and its secret"
ABSENT="GitHub holds no environment of this name; create it at https://github.com/acme/cat/settings/environments"
edit_answer repos/acme/cat/environments anon '.environments |= map(select(.name != "status-data")) | .total_count = (.environments | length)'
run
expect_line "its rules: missing, no environment of this name, and the place to create it" "missing   rules of environment status-data (register rows M23 and M36): $ABSENT"
expect_after "its rules line stands directly after the environment's line" "missing   environment status-data (rescan.yml job status-data): $ABSENT" "missing   rules of environment status-data (register rows M23 and M36): $ABSENT"
expect_no_line "no ok line for its rules" "rules of environment status-data" ok
expect_line "its secret: missing, no environment of this name, and the place to create it" "missing   secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): $ABSENT"
expect_no_line "no ok line for its secret" "secret STATUS_DATA_DEPLOY_KEY of environment status-data" ok
expect_no_read "the names of its secrets are not read" "$STATUS_SECRETS"
expect_no_read "its list of branches is not read" "$STATUS_BRANCHES"
expect_rc "result 1" 1

# 13: one deploy key with write access. The committed ruleset
# status-data-writer lets a deploy key through (a bypass actor of
# `actor_type` DeployKey), so GitHub must hold exactly one deploy key that
# may write. The keys on file are a read-only one and one with write access,
# and a read-only key does not count. The keys are read with the token, once,
# and the line stands below every line of a secret, an environment, its
# rules and its secret. The ruleset's name in the line is the `name` its
# committed file holds, neither a constant nor the file's own name: a second
# run renames the ruleset in the committed file, whose file name stays, and
# in the two answers GitHub gives for it, so that GitHub still holds it as
# committed, and the line carries the new name.
begin "13 one deploy key with write access"
run
expect_line "ok, with the ruleset that lets a deploy key through" "ok        deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub holds one with write access"
expect_read "the keys read once, with the token" "repos/acme/cat/keys?per_page=100" present
expect_below "the line stands below every secret, environment, rules and environment-secret line" "ok        deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub holds one with write access" \
  "ok        secret DHI_USERNAME (renovate.yml, build.yml): GitHub holds it" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it" "ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it" \
  "$PAGES_LINE" "$PAGES_RULES_LINE" "$STATUS_LINE" "$STATUS_RULES_LINE" "$STATUS_SECRET_LINE"
expect_rc "result 0" 0
base
jq --indent 1 '.name = "data-writer"' "$SB/base/root/.github/rulesets/status-data-writer.json" > "$ROOT/.github/rulesets/status-data-writer.json" || die "case 13: the committed ruleset could not be renamed"
edit_answer repos/acme/cat/rulesets anon 'map(if .name == "status-data-writer" then .name = "data-writer" else . end)'
edit_answer "$(jq -r '.path' "$DATA/ruleset-status-data-writer.anon.json")" anon '.name = "data-writer"'
run
expect_line "the ruleset renamed: the line carries the name its committed file holds" "ok        deploy keys (ruleset data-writer; Req 6.71, register row M36): GitHub holds one with write access"
expect_rc "the ruleset renamed: result 0" 0

# 14: no deploy key with write access. The committed ruleset
# status-data-writer still lets a deploy key through, and GitHub holds no key
# that may write. Two runs: the list of keys is empty, then it holds the
# read-only key alone, which does not count. The line says missing, that
# there is none and one is asked, and where a person adds it; no line calls
# the deploy keys ok, and the result is 1.
begin "14 no deploy key with write access"
NO_WRITING_KEY="missing   deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub holds none with write access, asked is one; add it at https://github.com/acme/cat/settings/keys"
edit_answer repos/acme/cat/keys token '[]'
run
expect_line "no key at all: missing, none with write access, and the place to add one" "$NO_WRITING_KEY"
expect_no_line "no key at all: no ok line for the deploy keys" "deploy keys" ok
expect_rc "no key at all: result 1" 1
base
edit_answer repos/acme/cat/keys token 'map(select(.read_only))'
run
expect_line "the read-only key alone: missing, none with write access, and the place to add one" "$NO_WRITING_KEY"
expect_no_line "the read-only key alone: no ok line for the deploy keys" "deploy keys" ok
expect_rc "the read-only key alone: result 1" 1

# 15: more than one deploy key with write access. Asked is exactly one, so
# two are as wrong as none: the line says missing, names how many may write,
# and tells a person to delete all but one. Two runs: a second key with write
# access beside the two of the base state, then a third; each new key is the
# writing key on file under another id, address and title. The read-only key
# stays in the list and is not counted. No line calls the deploy keys ok,
# and the result is 1.
begin "15 more than one deploy key with write access"
edit_answer repos/acme/cat/keys token '. + [.[1] | .id = 3 | .url |= sub("2$"; "3") | .title = "a second writer"]'
run
expect_line "two: missing, naming the count, and the place to delete all but one" "missing   deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub holds 2 with write access, asked is one; delete all but one at https://github.com/acme/cat/settings/keys"
expect_no_line "two: no ok line for the deploy keys" "deploy keys" ok
expect_rc "two: result 1" 1
base
edit_answer repos/acme/cat/keys token '. + [(.[1] | .id = 3 | .url |= sub("2$"; "3") | .title = "a second writer"), (.[1] | .id = 4 | .url |= sub("2$"; "4") | .title = "a third writer")]'
run
expect_line "three: missing, naming the count, and the place to delete all but one" "missing   deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub holds 3 with write access, asked is one; delete all but one at https://github.com/acme/cat/settings/keys"
expect_no_line "three: no ok line for the deploy keys" "deploy keys" ok
expect_rc "three: result 1" 1

# 16: no committed ruleset lets a deploy key through. The deploy keys are
# asked for only by a committed ruleset with a bypass actor of `actor_type`
# DeployKey. Without one there is no line for them in any state and the keys
# are not read; their answer stays on file as in the base state, so a command
# that reads it anyway has a key to call ok. Two runs: the DeployKey actor
# taken out of status-data-writer.json, the file otherwise as it is, beside
# main_sec.json whose bypass actor is a repository role; then no file under
# .github/rulesets/ at all, and GitHub holding no ruleset either. Both are
# states check-governance.sh accepts: it does not compare bypass actors. The
# command does (case 81), so in the first run GitHub's answer with the token
# loses the actor as the file does, and the ruleset's bypass list is still
# held as committed.
begin "16 no committed ruleset lets a deploy key through"
jq --indent 1 '.bypass_actors |= map(select(.actor_type != "DeployKey"))' "$SB/base/root/.github/rulesets/status-data-writer.json" > "$ROOT/.github/rulesets/status-data-writer.json" || die "case 16: the DeployKey actor could not be taken out of the committed ruleset"
edit_answer "$WRITER_DETAIL" token '.bypass_actors |= map(select(.actor_type != "DeployKey"))'
run
expect_no_line "the DeployKey actor taken out: no line for the deploy keys" "deploy keys"
expect_no_read "the DeployKey actor taken out: the keys are not read" "repos/acme/cat/keys"
expect_rc "the DeployKey actor taken out: result 0" 0
base
rm "$ROOT/.github/rulesets"/*.json || die "case 16: the committed rulesets could not be removed"
edit_answer repos/acme/cat/rulesets anon '[]'
run
expect_no_line "no committed ruleset at all: no line for the deploy keys" "deploy keys"
expect_no_read "no committed ruleset at all: the keys are not read" "repos/acme/cat/keys"
expect_rc "no committed ruleset at all: result 0" 0

# 17: private vulnerability reporting on. The command does not read it
# itself: it runs check-governance.sh, the script beside itself, once, and
# takes `reporting.enabled` from the record that script writes. So the one
# reporting read of the run is that script's, without a token. The line
# stands directly after the deploy keys' line. The script's own lines, its
# `governance:` summary and its `::error::` lines, are not printed, on
# neither stream.
# A second run holds that the script is really run, and the one beside the
# command: a copy of the command stands in a directory of the sandbox beside
# a stand-in check-governance.sh, which notes how it was called and writes
# the record the real script wrote for the base state (the footing's). The
# line is ok from that record, no reporting read is sent at all, and the
# stand-in was called once with three arguments: the root's rulesets
# directory, the repository, and a file to write the record to that lies
# neither under the root nor beside the command. The real release-policy.sh
# stands beside the copy too, for the day the command runs it.
begin "17 private vulnerability reporting on"
run
expect_line "ok, it is on" "$REPORTING_LINE"
expect_after "the line stands directly after the deploy keys' line" "$KEYS_LINE" "$REPORTING_LINE"
expect_read "reporting read once in the whole run, without the token" "$REPORTING" none
expect_no_text "none of the governance script's own lines on standard output" out '^(governance:|::)'
expect_no_text "neither its summary nor an error line of it on standard error" err '^(governance:|::error::)'
expect_rc "result 0" 0
base
mkdir -p "$SB/beside"
cp "$PREFLIGHT" "$HERE/release-policy.sh" "$SB/beside/" && cp "$SB/governance.json" "$SB/beside/record.json" \
  || die "case 17: the copy of the command could not be laid out"
cat > "$SB/beside/check-governance.sh" <<SH
#!/usr/bin/env bash
# The stand-in: the count of its arguments and each of them, one per line,
# then the record written where the third argument says.
printf '%s\n' "\$#" "\$@" >> "$SB/beside/calls"
cp "$SB/beside/record.json" "\$3" || echo "the record could not be written to \$3" >> "$SB/beside/calls"
SH
chmod +x "$SB/beside/check-governance.sh"
: > "$SB/beside/calls"
CMD="$SB/beside/preflight.sh"
run
expect_line "a copy beside a stand-in script: ok, from the record that script writes" "$REPORTING_LINE"
CALL=$(cat "$SB/beside/calls")
RECORD_FILE=$(sed -n '4p' <<<"$CALL")
case "$RECORD_FILE" in /*) OUTSIDE=yes ;; *) OUTSIDE=no ;; esac
case "$RECORD_FILE" in "$ROOT"/*|"$SB/beside"/*) OUTSIDE=no ;; esac
[ "$(sed -n '1,3p' <<<"$CALL")" = "$(printf '%s\n' 3 "$ROOT/.github/rulesets" acme/cat)" ] && [ "$(wc -l <<<"$CALL")" -eq 4 ] && [ "$OUTSIDE" = yes ] \
  && pass "$CASE: a copy beside a stand-in script: that script is run once, with the root's rulesets directory, the repository and a file outside the root and outside the command's directory" \
  || fail "$CASE: a copy beside a stand-in script: that script is run once, with the root's rulesets directory, the repository and a file outside the root and outside the command's directory" \
       "wanted one call with three arguments: $ROOT/.github/rulesets, acme/cat and an absolute path under neither $ROOT nor $SB/beside" \
       "noted by the stand-in (the count of arguments, then each):" "${CALL:-(no call)}"
expect_no_read "a copy beside a stand-in script: no reporting read of the command's own" "$REPORTING"
expect_rc "a copy beside a stand-in script: result 0" 0

# 18: private vulnerability reporting off. GitHub answers the reporting read
# with `enabled` false. The governance script then ends with a failure of its
# own and prints an `::error::` line; neither is the command's matter: the
# record that script writes decides, and its lines are still not printed, on
# neither stream. The line says missing, that it is off, and where a person
# switches it on; no line calls it ok, and the result is 1.
begin "18 private vulnerability reporting off"
edit_answer "$REPORTING" anon '.enabled = false'
run
expect_line "missing, it is off, and the place to switch it on" "missing   private vulnerability reporting (Req 9.2, register row M15): it is off; switch it on at https://github.com/acme/cat/settings/security_analysis"
expect_no_line "no ok line for it" "private vulnerability reporting" ok
expect_no_text "none of the governance script's own lines on standard output, its error line neither" out '^(governance:|::)'
expect_no_text "neither its summary nor its error line on standard error" err '^(governance:|::error::)'
expect_rc "result 1" 1

# 19: every committed ruleset that GitHub holds as committed. One line each,
# naming the ruleset and its committed file, in the order of the file names,
# directly after the reporting line. The lines come from the record the
# governance script writes, so nothing more is read and the script still
# runs once: the reporting read and the read of GitHub's list of rulesets
# each go out once in the whole run.
# In the base state a ruleset's name is its file's name and both sort alike.
# A second run tells them apart: status-data-writer is called a-writer, in
# its committed file, whose file name stays, and in the two answers GitHub
# gives for it. Its line carries the new name and the old file's path, and
# still stands after the line of main_sec, whose file name sorts first,
# although its name does not.
# Between the two rulesets' lines stands the line of the first one's bypass
# list (case 81), so the second ruleset's line follows that one. In the
# second run the renamed ruleset's bypass list carries the new name and the
# old file's path too, as its own line does.
begin "19 the committed rulesets as GitHub holds them"
run
expect_line "main_sec: ok, with its file" "$MAIN_SEC_LINE"
expect_line "status-data-writer: ok, with its file" "$WRITER_LINE"
expect_after "the first ruleset's line stands directly after the reporting line" "$REPORTING_LINE" "$MAIN_SEC_LINE"
expect_after "the second ruleset's line stands directly after the first one's bypass list" "$MAIN_SEC_BYPASS_LINE" "$WRITER_LINE"
expect_read "reporting still read once in the whole run" "$REPORTING" none
expect_read "GitHub's list of rulesets read once in the whole run" "$RULESETS" none
expect_rc "result 0" 0
base
jq --indent 1 '.name = "a-writer"' "$SB/base/root/.github/rulesets/status-data-writer.json" > "$ROOT/.github/rulesets/status-data-writer.json" || die "case 19: the committed ruleset could not be renamed"
edit_answer "$RULESETS" anon 'map(if .name == "status-data-writer" then .name = "a-writer" else . end)'
edit_answer "$(jq -r '.path' "$DATA/ruleset-status-data-writer.anon.json")" anon '.name = "a-writer"'
A_WRITER_LINE="ok        ruleset a-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed"
run
expect_line "a name that is not the file's: the line carries the name and the file's own path" "$A_WRITER_LINE"
expect_after "a name that is not the file's: main_sec still first, directly after the reporting line" "$REPORTING_LINE" "$MAIN_SEC_LINE"
expect_after "a name that is not the file's: its line after main_sec's bypass list, in the order of the file names" "$MAIN_SEC_BYPASS_LINE" "$A_WRITER_LINE"
expect_after "a name that is not the file's: its bypass list follows directly, under the name and with the file's own path" "$A_WRITER_LINE" "ok        bypass list of ruleset a-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed"
expect_rc "a name that is not the file's: result 0" 0

# 20: a committed ruleset that GitHub holds otherwise. The governance script
# compares the committed file with GitHub's answer for that ruleset and
# writes each difference into its record: a path and both values. The line
# says missing, counts the differences and names each as the record holds
# it, `<path>: committed <value>, live <value>`, and where a person edits
# the ruleset. It stands where the ok line stood, in front of the other
# ruleset's line, which is still ok; no line calls this ruleset ok, and the
# result is 1. Between the two stands the line of this ruleset's bypass
# list, ok: the governance script found the ruleset, so its bypass list is
# read and judged whatever its rules are (case 81).
# Run 1: GitHub asks for no approving review where the committed file asks
# for one. Run 2 holds the wording of several differences and of the values,
# three in the record's order, joined with "; ": the ruleset is disabled at
# GitHub (a text is printed as it is), it allows a second merge method (what
# is neither a text nor absent is printed as compact JSON; the script sorts
# the list), and it lacks the rule required_signatures (a side that holds
# nothing is `absent`; the script writes `present` for a rule without
# parameters). The wanted lines are what the real script's record holds for
# these answers.
begin "20 a committed ruleset GitHub holds otherwise"
edit_answer "$MAIN_SEC_DETAIL" anon '(.rules[] | select(.type == "pull_request")).parameters.required_approving_review_count = 0'
MAIN_SEC_DIFFERS="missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it with 1 difference: rules.pull_request.required_approving_review_count: committed 1, live 0; edit it at https://github.com/acme/cat/settings/rules"
run
expect_line "one difference: missing, with the path and both values, and the place to edit it" "$MAIN_SEC_DIFFERS"
expect_no_line "one difference: no ok line for that ruleset" "ruleset main_sec" ok
expect_after "one difference: its bypass list is read all the same and held as committed, directly after it" "$MAIN_SEC_DIFFERS" "$MAIN_SEC_BYPASS_LINE"
expect_after "one difference: the other ruleset's line, still ok, stands directly after that" "$MAIN_SEC_BYPASS_LINE" "$WRITER_LINE"
expect_rc "one difference: result 1" 1
base
edit_answer "$RULESETS" anon 'map(if .name == "main_sec" then .enforcement = "disabled" else . end)'
edit_answer "$MAIN_SEC_DETAIL" anon '.enforcement = "disabled" | (.rules[] | select(.type == "pull_request")).parameters.allowed_merge_methods = ["squash", "merge"] | .rules |= map(select(.type != "required_signatures"))'
run
expect_line "three differences: missing, each named, a text as it is, a list as compact JSON, a side without the rule as absent" "missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it with 3 differences: enforcement: committed active, live disabled; rules.pull_request.allowed_merge_methods: committed [\"squash\"], live [\"merge\",\"squash\"]; rules.required_signatures: committed present, live absent; edit it at https://github.com/acme/cat/settings/rules"
expect_no_line "three differences: no ok line for that ruleset" "ruleset main_sec" ok
expect_rc "three differences: result 1" 1

# 56: a difference in the required status checks. The record holds each side
# as the whole list of checks, an object with `context` and `integration_id`
# for each, which as JSON runs to hundreds of characters. The line words it
# as check-governance.sh does in its own lines: the checks' contexts, joined
# with ", ", so the same difference reads the same in both. Run 1: GitHub's
# ruleset lacks one of the seven required checks, "e2e gate". Run 2: it holds
# none at all, and an empty list is no list of contexts: that script words
# it `[]`, as any other value. The paths, the values and their order are
# what the real script's record holds for these answers; it sorts the checks.
begin "56 a difference in the required status checks"
ALL_CHECKS="PR body, build gate, e2e gate, go module (e2e), go module (rescan tool), render + policy gate, yamllint, pin lint, policy tests"
edit_answer "$MAIN_SEC_DETAIL" anon '(.rules[] | select(.type == "required_status_checks")).parameters.required_status_checks |= map(select(.context != "e2e gate"))'
run
expect_line "one check lacking: missing, each side as its checks' contexts" "missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it with 1 difference: rules.required_status_checks.required_status_checks: committed $ALL_CHECKS, live PR body, build gate, go module (e2e), go module (rescan tool), render + policy gate, yamllint, pin lint, policy tests; edit it at https://github.com/acme/cat/settings/rules"
expect_no_text "one check lacking: the line holds no integration_id and no {" out '^missing +ruleset main_sec \(.*(integration_id|\{)'
expect_no_line "one check lacking: no ok line for that ruleset" "ruleset main_sec" ok
expect_rc "one check lacking: result 1" 1
base
edit_answer "$MAIN_SEC_DETAIL" anon '(.rules[] | select(.type == "required_status_checks")).parameters.required_status_checks = []'
run
expect_line "no check at all: missing, the empty side as []" "missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it with 1 difference: rules.required_status_checks.required_status_checks: committed $ALL_CHECKS, live []; edit it at https://github.com/acme/cat/settings/rules"
expect_rc "no check at all: result 1" 1

# 21: a committed ruleset without a live counterpart. main_sec is taken out
# of GitHub's list of rulesets, so the governance script finds none of that
# name and its record's entry is not ok, with no difference and no live id.
# Run 2: GitHub's list holds two rulesets of that name; the script compares
# neither and writes the same entry. The record cannot tell the two states
# apart, so the one line names both and both ways out: GitHub holds none or
# several active rulesets of this name, and a person imports the file or
# deletes all but one. It stands in that ruleset's place, between the
# reporting line and the other ruleset's line, which is still ok; no line
# calls this ruleset ok, and the result is 1.
# Run 3 is a guard that keeps another entry apart: GitHub answers the
# ruleset's own read with a 500, so the entry is not ok either and holds no
# difference, but it has a live id. That ruleset was found and not read, so
# it gets no missing line; what it gets instead is another case's matter.
# In run 1 the line of that ruleset's bypass list stands between the two
# rulesets' lines (case 81). The record names no live ruleset whose list
# could be read, so that line is `not read`; here it is taken as the run
# printed it, with its thing and its file held, and its reason left to the
# case that holds it.
begin "21 a committed ruleset without a live counterpart"
MAIN_SEC_LACKING="missing   ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds none or several active rulesets of this name; import the file or delete all but one at https://github.com/acme/cat/settings/rules"
edit_answer "$RULESETS" anon 'map(select(.name != "main_sec"))'
run
expect_line "none of that name: missing, naming both states and both ways out" "$MAIN_SEC_LACKING"
expect_no_line "none of that name: no ok line for that ruleset" "ruleset main_sec" ok
expect_after "none of that name: the line stands directly after the reporting line" "$REPORTING_LINE" "$MAIN_SEC_LACKING"
LACKING_BYPASS=$(grep -F -- "not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): " <<<"$OUT" | head -1) # that line as the run printed it, whatever its reason
expect_after "none of that name: its bypass list, not read, stands directly after it" "$MAIN_SEC_LACKING" "${LACKING_BYPASS:-(the run printed no such line)}"
expect_after "none of that name: the other ruleset's line, still ok, stands directly after that" "${LACKING_BYPASS:-(the run printed no such line)}" "$WRITER_LINE"
expect_rc "none of that name: result 1" 1
base
edit_answer "$RULESETS" anon '. + [.[] | select(.name == "main_sec") | .id += 1]'
run
expect_line "two of that name: the same missing line" "$MAIN_SEC_LACKING"
expect_no_line "two of that name: no ok line for that ruleset" "ruleset main_sec" ok
expect_rc "two of that name: result 1" 1
base
answer "$MAIN_SEC_DETAIL" anon 500 '{"message": "Server Error"}'
run
expect_no_line "found and not read: no missing line for that ruleset" "ruleset main_sec" missing

# 22: a ruleset GitHub holds for which no file is committed. The governance
# script lists each such ruleset in its record's `live_only`, with its name
# and id, in the order of GitHub's list, and only those that are active and
# target branches. Each gets a line of its own that says missing, that
# .github/rulesets/ holds no file for it, and the two ways out. The lines
# stand directly after the last committed ruleset's lines, its own and its
# bypass list's, in the record's order; both committed rulesets are still
# ok, and the result is 1. Such a ruleset has no line for a bypass list: no
# file is committed to hold GitHub's list against (case 81).
# Two such rulesets are added to GitHub's list, each the first entry on file
# under another name and id: old, then abandoned, whose name and id both
# sort in front of old's, so the order wanted is neither. Run 2 is a guard on
# what the script lists: old disabled and old-tags targeting tags are no
# entries of `live_only`, so they get no line and the result is 0.
another_ruleset() { # name id [filter]: one more entry for GitHub's list of rulesets, its first entry under that name and id, changed further by the filter
  printf '(.[0] | .name = "%s" | .id = %s | ._links.self.href |= sub("[0-9]+$"; "%s") | ._links.html.href |= sub("[0-9]+$"; "%s") | %s)' "$1" "$2" "$2" "$2" "${3:-.}"
}
begin "22 a live ruleset without a committed file"
OLD_LINE="missing   ruleset old (live, id 19534405; Req 9.8, register row M15): .github/rulesets/ holds no file for it; commit its export or delete it at https://github.com/acme/cat/settings/rules"
ABANDONED_LINE="missing   ruleset abandoned (live, id 19000001; Req 9.8, register row M15): .github/rulesets/ holds no file for it; commit its export or delete it at https://github.com/acme/cat/settings/rules"
edit_answer "$RULESETS" anon ". + [$(another_ruleset old 19534405), $(another_ruleset abandoned 19000001)]"
run
expect_line "the first: missing, with its id, and the two ways out" "$OLD_LINE"
expect_line "the second: missing, with its id, and the two ways out" "$ABANDONED_LINE"
expect_after "the first stands directly after the last committed ruleset's bypass list" "$WRITER_BYPASS_LINE" "$OLD_LINE"
expect_after "the second stands directly after the first, in the order of GitHub's list" "$OLD_LINE" "$ABANDONED_LINE"
expect_no_line "the first has no line for a bypass list: no file is committed to hold it against" "bypass list of ruleset old"
expect_no_line "the second has none either" "bypass list of ruleset abandoned"
expect_line "the first committed ruleset is still ok" "$MAIN_SEC_LINE"
expect_rc "result 1" 1
base
edit_answer "$RULESETS" anon ". + [$(another_ruleset old 19534405 '.enforcement = "disabled"'), $(another_ruleset old-tags 19000001 '.target = "tag"')]"
run
expect_no_line "a disabled one: no line for it" "ruleset old"
expect_no_line "one that targets tags: no line for it" "ruleset old-tags"
expect_rc "a disabled one and one that targets tags: result 0" 0

# 23: the repository is public while `release.public` is true. The switch is
# asked of release-policy.sh, the script beside the command, as `<root>
# public`; it prints true or false. The repository is the read the command
# sends anyway, without a token: an answer 200 with `private` false. So that
# read still goes out once in the whole run. The line stands directly after
# the last ruleset's lines, the second of which is its bypass list's.
# A second run holds that the switch is that script's answer and not the
# command's own reading of the policy file: a copy of the command stands in a
# directory of the sandbox beside the real check-governance.sh and a stand-in
# release-policy.sh, which notes each call and prints true whatever it is
# asked, while the root's policy file says `public: false`. The line is
# there, from the stand-in's answer, and the stand-in was called once with
# the two arguments `<root>` and `public`.
begin "23 the repository public while release.public is true"
run
expect_line "ok, the repository is public" "$PUBLIC_LINE"
expect_after "the line stands directly after the last ruleset's bypass list" "$WRITER_BYPASS_LINE" "$PUBLIC_LINE"
expect_read "the repository still read once in the whole run, without the token" "repos/acme/cat" none
expect_rc "result 0" 0
base
mkdir -p "$SB/switch"
cp "$PREFLIGHT" "$HERE/check-governance.sh" "$SB/switch/" || die "case 23: the copy of the command could not be laid out"
cat > "$SB/switch/release-policy.sh" <<SH
#!/usr/bin/env bash
# The stand-in: the count of its arguments and the arguments, one line for
# each call, and the answer true to whatever it is asked.
echo "\$# \$*" >> "$SB/switch/calls"
echo true
SH
chmod +x "$SB/switch/release-policy.sh"
: > "$SB/switch/calls"
sed 's/^  public: true$/  public: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  public: false' "$ROOT/catalogue-policy.yaml" || die "case 23: the policy file's public switch could not be turned"
CMD="$SB/switch/preflight.sh"
run
expect_line "a copy beside a stand-in script that says true, the policy file saying false: ok, from that script's answer" "$PUBLIC_LINE"
CALLS=$(cat "$SB/switch/calls")
[ "$(grep -cxF -- "2 $ROOT public" <<<"$CALLS")" -eq 1 ] \
  && pass "$CASE: a copy beside a stand-in script: that script is asked once, with the root and the word public" \
  || fail "$CASE: a copy beside a stand-in script: that script is asked once, with the root and the word public" \
       "wanted one call with the two arguments: $ROOT public" "noted by the stand-in (the count of arguments, then the arguments, a line for each call):" "${CALLS:-(no call)}"
expect_rc "a copy beside a stand-in script: result 0" 0

# 54: the two scripts the command runs get neither GH_TOKEN nor GITHUB_TOKEN.
# Their reads are the public ones, and they stay without a token even if
# such a script one day uses a token it finds. A copy of the command stands
# in a directory of the sandbox beside two stand-in scripts:
# check-governance.sh writes the record the real script wrote for the base
# state (the footing's) and release-policy.sh prints true. Each notes for
# both variables whether it sees one, as unset, empty or set and never a
# value; the governance stand-in also notes the address in DHC_GITHUB_API.
# The run gives the command both variables, set to the suite's token.
# Wanted: both scripts note unset for both; the command's own read of the
# secrets' names still carries the token, so dropping it altogether is no
# way out; the rest of the environment still reaches the scripts, the
# stand-in server's address among it; and the result is 0.
begin "54 the scripts the command runs get no token"
mkdir -p "$SB/tokens"
cp "$PREFLIGHT" "$SB/tokens/" && cp "$SB/governance.json" "$SB/tokens/record.json" \
  || die "case 54: the copy of the command could not be laid out"
cat > "$SB/tokens/seen.sh" <<'SH'
# Whether this script sees the two variables, never what they hold.
seen() { # name: unset, empty or set
  if [ -z "${!1+x}" ]; then echo unset; elif [ -z "${!1}" ]; then echo empty; else echo set; fi
}
SEEN="GH_TOKEN=$(seen GH_TOKEN) GITHUB_TOKEN=$(seen GITHUB_TOKEN)"
SH
cat > "$SB/tokens/check-governance.sh" <<'SH'
#!/usr/bin/env bash
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/seen.sh"
printf '%s\n' "$SEEN" "DHC_GITHUB_API=${DHC_GITHUB_API:-}" >> "$HERE/governance.notes"
cp "$HERE/record.json" "$3"
SH
cat > "$SB/tokens/release-policy.sh" <<'SH'
#!/usr/bin/env bash
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/seen.sh"
echo "$SEEN" >> "$HERE/policy.notes"
echo true
SH
chmod +x "$SB/tokens/check-governance.sh" "$SB/tokens/release-policy.sh"
: > "$SB/tokens/governance.notes"; : > "$SB/tokens/policy.notes"
CMD="$SB/tokens/preflight.sh"
run GITHUB_TOKEN="$TOKEN"
NOTED=$(cat "$SB/tokens/governance.notes")
[ "$(sed -n '1p' <<<"$NOTED")" = "GH_TOKEN=unset GITHUB_TOKEN=unset" ] && [ "$(wc -l <<<"$NOTED")" -eq 2 ] \
  && pass "$CASE: check-governance.sh sees neither variable" \
  || fail "$CASE: check-governance.sh sees neither variable" "wanted one call that notes: GH_TOKEN=unset GITHUB_TOKEN=unset" "noted by the stand-in:" "${NOTED:-(no call)}"
NOTED_POLICY=$(cat "$SB/tokens/policy.notes")
[ -n "$NOTED_POLICY" ] && [ -z "$(grep -vxF -- "GH_TOKEN=unset GITHUB_TOKEN=unset" <<<"$NOTED_POLICY")" ] \
  && pass "$CASE: release-policy.sh sees neither variable, in none of its calls" \
  || fail "$CASE: release-policy.sh sees neither variable, in none of its calls" "wanted every call to note: GH_TOKEN=unset GITHUB_TOKEN=unset" "noted by the stand-in, a line for each call:" "${NOTED_POLICY:-(no call)}"
expect_read "the command's own read of the secrets' names still carries the token" "repos/acme/cat/actions/secrets?per_page=100" present
[ "$(sed -n '2p' <<<"$NOTED")" = "DHC_GITHUB_API=$API" ] \
  && pass "$CASE: the rest of the environment reaches the scripts: check-governance.sh sees the stand-in server's address" \
  || fail "$CASE: the rest of the environment reaches the scripts: check-governance.sh sees the stand-in server's address" "wanted it to note: DHC_GITHUB_API=$API" "noted by the stand-in:" "${NOTED:-(no call)}"
expect_rc "result 0" 0

# 25: `release.public: false`. The repository is not meant to be public yet,
# so there is no line for public in any state, although the repository's
# answer on file is that of a public one. The repository is still read once,
# without the token: other lines need that read. The result is 0.
begin "25 release.public false"
sed 's/^  public: true$/  public: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  public: false' "$ROOT/catalogue-policy.yaml" || die "case 25: the policy file's public switch could not be turned"
run
expect_no_line "no line for public, in any state" "public"
expect_read "the repository still read once in the whole run, without the token" "repos/acme/cat" none
expect_rc "result 0" 0

# 26: issues on. The rescan files each finding as an issue, so the
# repository must have them switched on; that stands in `has_issues` of the
# repository read the command sends anyway, which still goes out once in the
# whole run, without the token. The line stands directly after the public
# line. It is there always: a second run turns `release.public` to false, so
# there is no public line, and the issues line stands directly after the last
# ruleset's lines, the second of which is its bypass list's.
begin "26 issues on"
run
expect_line "ok, they are on" "$ISSUES_LINE"
expect_after "the line stands directly after the public line" "$PUBLIC_LINE" "$ISSUES_LINE"
expect_read "the repository still read once in the whole run, without the token" "repos/acme/cat" none
expect_rc "result 0" 0
base
sed 's/^  public: true$/  public: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  public: false' "$ROOT/catalogue-policy.yaml" || die "case 26: the policy file's public switch could not be turned"
run
expect_after "release.public false: the line is there all the same, directly after the last ruleset's bypass list" "$WRITER_BYPASS_LINE" "$ISSUES_LINE"
expect_rc "release.public false: result 0" 0

# 27: issues off. The repository's answer holds `has_issues` false. The line
# says missing, that they are off, and where a person switches them on; it
# stands where the ok line stood, directly after the public line. No line
# calls the issues ok, and the result is 1.
begin "27 issues off"
ISSUES_OFF="missing   issues (Req 6.3: the rescan files each finding as an issue): they are off; switch them on at https://github.com/acme/cat/settings"
edit_answer repos/acme/cat anon '.has_issues = false'
run
expect_line "missing, they are off, and the place to switch them on" "$ISSUES_OFF"
expect_no_line "no ok line for the issues" "issues" ok
expect_after "the line stands directly after the public line" "$PUBLIC_LINE" "$ISSUES_OFF"
expect_rc "result 1" 1

# 28: the page's source "GitHub Actions". While `release.page` is true the
# catalogue page is published, and GitHub must build it from a workflow:
# `build_type` workflow in the answer of the page read. GitHub shows a page's
# settings to no reader without a token, so that read carries the token,
# once. The line stands directly after the issues line.
# The switch is asked of release-policy.sh, the script beside the command, as
# `<root> page`. A second run holds that, in the manner of case 23's and with
# the copy that case laid out: the command beside a stand-in
# release-policy.sh that notes each call and prints true whatever it is
# asked, while the root's policy file says `page: false`. The line is there,
# from the stand-in's answer, and the stand-in was asked once for `page`.
begin "28 the page's source GitHub Actions"
run
expect_line "ok, GitHub Actions" "$PAGE_LINE"
expect_after "the line stands directly after the issues line" "$ISSUES_LINE" "$PAGE_LINE"
expect_read "the page read once, with the token" "$PAGES" present
expect_rc "result 0" 0
base
[ -x "$SB/switch/preflight.sh" ] && [ -x "$SB/switch/release-policy.sh" ] || die "case 28: the copy of the command that case 23 lays out is not there"
: > "$SB/switch/calls"
sed 's/^  page: true$/  page: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  page: false' "$ROOT/catalogue-policy.yaml" || die "case 28: the policy file's page switch could not be turned"
CMD="$SB/switch/preflight.sh"
run
expect_line "a copy beside a stand-in script that says true, the policy file saying false: ok, from that script's answer" "$PAGE_LINE"
CALLS=$(cat "$SB/switch/calls")
[ "$(grep -cxF -- "2 $ROOT page" <<<"$CALLS")" -eq 1 ] \
  && pass "$CASE: a copy beside a stand-in script: that script is asked once, with the root and the word page" \
  || fail "$CASE: a copy beside a stand-in script: that script is asked once, with the root and the word page" \
       "wanted one call with the two arguments: $ROOT page" "noted by the stand-in (the count of arguments, then the arguments, a line for each call):" "${CALLS:-(no call)}"
expect_rc "a copy beside a stand-in script: result 0" 0

# 29: no page. The repository's answer holds `has_pages` false, so there is
# no page whose source could be asked: the line says missing, that GitHub
# holds no page and what is asked, and where a person sets it. It stands in
# the page line's place, directly after the issues line. The page read is
# not sent; its answer stays on file as in the base state, so a command that
# reads it anyway would call the source ok. No line does, and the result is 1.
begin "29 no page"
NO_PAGE="missing   the page's source (release.page: true; Req 6.61, register row M23): GitHub holds no page, asked is \"GitHub Actions\"; set it at https://github.com/acme/cat/settings/pages"
edit_answer repos/acme/cat anon '.has_pages = false'
run
expect_line "missing, no page, what is asked, and the place to set it" "$NO_PAGE"
expect_after "the line stands directly after the issues line" "$ISSUES_LINE" "$NO_PAGE"
expect_no_line "no ok line for the page's source" "the page's source" ok
expect_no_read "the page is not read" "$PAGES"
expect_rc "result 1" 1

# 31: `release.page: false`. The catalogue page is not published, so there
# is no line for the page's source in any state and the page is not read,
# although the repository's answer says it has a page and the page's answer
# on file is the right one: the switch alone is the reason. The result is 0.
begin "31 release.page false"
sed 's/^  page: true$/  page: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  page: false' "$ROOT/catalogue-policy.yaml" || die "case 31: the policy file's page switch could not be turned"
run
expect_no_line "no line for the page's source, in any state" "the page's source"
expect_no_read "the page is not read" "$PAGES"
expect_rc "result 0" 0

# 30: the page built from a branch. GitHub's published description 1.1.4,
# schema `page`: `build_type` is `legacy` for a page built from a branch and
# `workflow` for one built by a workflow, and `source` is the branch and the
# path it is built from (`pages-source-hash`, both required). The measured
# answer on file carries such a `source` too, so the edit turns `build_type`
# to legacy and names another branch than the default one: the branch in the
# line is the answer's, no constant and not the repository's default branch.
# The line says missing, which branch GitHub builds the page from and what is
# asked, and where a person sets it; it stands in the page line's place,
# directly after the issues line. The page is still read once, with the
# token; no line calls the source ok, and the result is 1.
begin "30 the page built from a branch"
PAGE_FROM_BRANCH="missing   the page's source (release.page: true; Req 6.61, register row M23): GitHub builds it from the branch gh-pages, asked is \"GitHub Actions\"; set it at https://github.com/acme/cat/settings/pages"
edit_answer "$PAGES" token '.build_type = "legacy" | .source.branch = "gh-pages"'
run
expect_line "missing, naming the branch of the answer, what is asked, and the place to set it" "$PAGE_FROM_BRANCH"
expect_after "the line stands directly after the issues line" "$ISSUES_LINE" "$PAGE_FROM_BRANCH"
expect_no_line "no ok line for the page's source" "the page's source" ok
expect_read "the page still read once, with the token" "$PAGES" present
expect_rc "result 1" 1

# 32: Dependabot alerts on. GitHub answers the alerts read with a status and
# no body: 204 while they are on. It shows that to no reader without a
# token, so the read carries the token, once, and has no query. The line
# stands directly after the page line. It is there always: a second run
# turns `release.page` to false, so there is no page line, and the alerts
# line stands directly after the issues line.
begin "32 Dependabot alerts on"
run
expect_line "ok, they are on" "$ALERTS_LINE"
expect_after "the line stands directly after the page line" "$PAGE_LINE" "$ALERTS_LINE"
expect_read "the alerts read once, with the token" "$ALERTS" present
expect_rc "result 0" 0
base
sed 's/^  page: true$/  page: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  page: false' "$ROOT/catalogue-policy.yaml" || die "case 32: the policy file's page switch could not be turned"
run
expect_after "release.page false: the line is there all the same, directly after the issues line" "$ISSUES_LINE" "$ALERTS_LINE"
expect_rc "release.page false: result 0" 0

# 33: Dependabot alerts off. GitHub answers the alerts read, sent with the
# token, with 404: its published description 1.1.4 says of that status "Not
# Found if repository is not enabled with vulnerability alerts" and gives it
# no body of its own, so the body here is that of the measured 404 on file
# (pages.anon.json) with the documentation address the description names for
# this read. A 404 is this read's answer for "off", no failure: the line says
# missing, that they are off, and where a person switches them on, in the
# alerts line's place directly after the page line. The read is sent once,
# with the token; no line calls the alerts ok, standard error holds no
# traceback, and the result is 1.
begin "33 Dependabot alerts off"
ALERTS_OFF="missing   Dependabot alerts (Req 3.14): they are off; switch them on at https://github.com/acme/cat/settings/security_analysis"
answer "$ALERTS" token 404 '{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/repos/repos#check-if-vulnerability-alerts-are-enabled-for-a-repository", "status": "404"}' 'content-type: application/json; charset=utf-8'
run
expect_line "missing, they are off, and the place to switch them on" "$ALERTS_OFF"
expect_after "the line stands directly after the page line" "$PAGE_LINE" "$ALERTS_OFF"
expect_no_line "no ok line for the alerts" "Dependabot alerts" ok
expect_read "the alerts read once, with the token" "$ALERTS" present
expect_no_text "no traceback on standard error" err 'Traceback'
expect_rc "result 1" 1

# 34: the closing line, and the whole output. This is the only case that
# asserts the whole output or a total; every other case asserts its own
# lines, so a line added later breaks none of them.
# Run 1, the base state: standard output is exactly the text below and
# nothing else, compared byte for byte, so a line too many, a line twice, a
# blank line, another order or a last line without its newline fails. It is
# the base state's eighteen lines in the order of the command's list (the
# repository's three secrets; each environment's line and its rules line;
# the environment's secret; the deploy keys; reporting; the two committed
# rulesets, each with the line of its bypass list directly after its own;
# public; issues; the page's source; the alerts) and then, last, the closing
# line, which counts the lines above it by their state: eighteen ok, none
# missing, none not read. Standard error is empty; the result is 0.
# Run 2, three different things missing at once: DHI_TOKEN taken out of the
# repository's secrets and issues off, each of which turns one line from ok
# to missing, and a live ruleset without a committed file, which adds a
# nineteenth line and no line for a bypass list, since no file is committed
# to hold one against. The closing line counts 16 ok and 3 missing; it is the
# last line; its three numbers are the counts of the lines above it, state
# by state, so they add up to the number of those lines; the result is 1.
# Which lines say missing, and in which words, is held by cases 2, 27 and
# 22. No run here has a line that is not read, so that count is 0 in both.
expect_whole() { # label out|err text: that stream of the run is exactly this text, each of its lines ended by a newline, and nothing else; an empty text wants the stream empty
  local file
  case "$2" in
    out) file="$SB/stdout" ;;
    err) file="$SB/stderr" ;;
    *) die "expect_whole: out or err, not '$2'" ;;
  esac
  if [ -n "$3" ]; then printf '%s\n' "$3"; fi > "$SB/wanted"
  cmp -s "$SB/wanted" "$file" && pass "$CASE: $1" \
    || fail "$CASE: $1" "what differs, wanted (<) against found (>):" "$(diff "$SB/wanted" "$file")"
}
expect_last() { # label line: the last line of standard output is that line; nothing stands below it, no blank line either
  local got; got=$(tail -n 1 "$SB/stdout")
  [ "$got" = "$2" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted as the last line:" "$2" "found there:" "${got:-(nothing: a blank line, or no output at all)}" "standard output:" "${OUT:-(nothing)}"
}
expect_tally() { # label: standard output holds one closing line, and its three numbers are the counts of the other lines by their state; a line in none of the three states counts against it
  local said counted
  said=$(grep '^preflight: ' "$SB/stdout")
  counted=$(grep -v '^preflight: ' "$SB/stdout" | awk '
    { state = substr($0, 1, 10) }
    state == "ok        " { ok++; next }
    state == "missing   " { missing++; next }
    state == "not read  " { unread++; next }
    { other++ }
    END { printf "preflight: %d ok, %d missing, %d not read", ok, missing, unread
          if (other) printf ", and %d line(s) in none of the three states", other }')
  [ -n "$said" ] && [ "$said" = "$counted" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "the closing line says:" "${said:-(nothing: there is none)}" "the other lines count to:" "$counted" "standard output:" "${OUT:-(nothing)}"
}
begin "34 the closing line and the whole output"
WHOLE="ok        secret DHI_USERNAME (renovate.yml, build.yml): GitHub holds it
ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it
ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it
ok        environment github-pages (rescan.yml job page): GitHub holds it
ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
ok        environment status-data (rescan.yml job status-data): GitHub holds it
ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
ok        secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub holds it
ok        deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub holds one with write access
ok        private vulnerability reporting (Req 9.2, register row M15): it is on
ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
ok        bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
ok        ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
ok        bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
ok        public (release.public: true; Req 2.21): the repository is public
ok        issues (Req 6.3: the rescan files each finding as an issue): they are on
ok        the page's source (release.page: true; Req 6.61, register row M23): GitHub Actions
ok        Dependabot alerts (Req 3.14): they are on
preflight: 18 ok, 0 missing, 0 not read"
run
expect_whole "the base state: its eighteen lines in the list's order, then the closing line, and nothing else" out "$WHOLE"
expect_whole "the base state: standard error is empty" err ""
expect_rc "the base state: result 0" 0
base
CLOSING="preflight: 16 ok, 3 missing, 0 not read"
edit_answer repos/acme/cat/actions/secrets token '.secrets |= map(select(.name != "DHI_TOKEN")) | .total_count = (.secrets | length)'
edit_answer repos/acme/cat anon '.has_issues = false'
edit_answer "$RULESETS" anon ". + [$(another_ruleset old 19534405)]"
run
expect_line "three things missing: the closing line counts 16 ok and 3 missing" "$CLOSING"
expect_last "three things missing: the closing line is the last line" "$CLOSING"
expect_tally "three things missing: its numbers are the counts of the lines above it, state by state"
expect_rc "three things missing: result 1" 1

# 35: reads GitHub refuses, naming the permission. An answer that is not the
# awaited one and carries `X-Accepted-GitHub-Permissions` says what the token
# may not do. Every line such a read serves is `not read`, with the status
# and the header's value as answered; none of them is ok and none missing.
# The other lines are judged as ever, the run goes on to its closing line,
# and the result is 2: nothing is missing, and not everything was read.
# Run 1, the four refusals measured on 2026-12-28 with the token `gh` uses,
# all at once (testdata's <read>.token.refused.json, each a 403): the names
# of the repository's secrets (`secrets=read`, which serves three lines), the
# names of the environment's secrets (`environments=read`), the deploy keys
# and the alerts (both `administration=read`). Each of the six lines stands
# in its line's place, and each refused read is sent once and not again. The
# other twelve lines are ok, among them the page's source: the page's answer on
# file is a 200 that carries the same header (`pages=read`, as measured), so
# the status decides and never the header. No total is written out here,
# which is case 34's alone: the tally holds that the closing line's numbers
# are the counts of the lines above it, and six of those are not read.
# Run 2, the page read refused. No such refusal was measured (that token may
# read the page), so the answer is put together from measured parts: the
# status, the message and the headers of the four refusals, the permission
# the page's 200 names, and the documentation address of the page's 404
# without a token. The line stands in the page line's place, and the alerts
# line follows it, ok.
begin "35 reads GitHub refuses, naming the permission"
DHI_USERNAME_REFUSED="not read  secret DHI_USERNAME (renovate.yml, build.yml): GitHub answered 403 and asks for the permission secrets=read"
DHI_TOKEN_REFUSED="not read  secret DHI_TOKEN (renovate.yml, build.yml): GitHub answered 403 and asks for the permission secrets=read"
RENOVATE_TOKEN_REFUSED="not read  secret RENOVATE_TOKEN (renovate.yml): GitHub answered 403 and asks for the permission secrets=read"
STATUS_SECRET_REFUSED="not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub answered 403 and asks for the permission environments=read"
KEYS_REFUSED="not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 403 and asks for the permission administration=read"
ALERTS_REFUSED="not read  Dependabot alerts (Req 3.14): GitHub answered 403 and asks for the permission administration=read"
PAGE_REFUSED="not read  the page's source (release.page: true; Req 6.61, register row M23): GitHub answered 403 and asks for the permission pages=read"
jq -e '.status == 200 and .headers["x-accepted-github-permissions"] == "pages=read"' "$SB/github/$(key "$PAGES").token.json" >/dev/null \
  || die "case 35: the page's answer on file is no longer a 200 that carries x-accepted-github-permissions: pages=read"
variant secrets.token.refused
variant env-status-secrets.token.refused
variant keys.token.refused
variant alerts.token.refused
run
expect_line "the first secret of the repository: not read, with the status and the permission secrets=read" "$DHI_USERNAME_REFUSED"
expect_line "the second secret, served by the same read: not read" "$DHI_TOKEN_REFUSED"
expect_line "the third secret: not read" "$RENOVATE_TOKEN_REFUSED"
expect_line "the environment's secret: not read, with the permission environments=read" "$STATUS_SECRET_REFUSED"
expect_line "the deploy keys: not read, with the permission administration=read" "$KEYS_REFUSED"
expect_line "the alerts: not read, with the permission administration=read" "$ALERTS_REFUSED"
expect_after "the second secret stands directly after the first" "$DHI_USERNAME_REFUSED" "$DHI_TOKEN_REFUSED"
expect_after "the third secret stands directly after the second" "$DHI_TOKEN_REFUSED" "$RENOVATE_TOKEN_REFUSED"
expect_after "the environments follow the three secrets directly" "$RENOVATE_TOKEN_REFUSED" "$PAGES_LINE"
expect_after "the environment's secret stands directly after the last rules line" "$STATUS_RULES_LINE" "$STATUS_SECRET_REFUSED"
expect_after "the deploy keys stand directly after the environment's secret" "$STATUS_SECRET_REFUSED" "$KEYS_REFUSED"
expect_after "reporting follows the deploy keys directly" "$KEYS_REFUSED" "$REPORTING_LINE"
expect_after "the alerts stand directly after the page line" "$PAGE_LINE" "$ALERTS_REFUSED"
for THING in "secret DHI_USERNAME" "secret DHI_TOKEN" "secret RENOVATE_TOKEN" "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "deploy keys" "Dependabot alerts"; do
  expect_no_line "no ok line for: $THING" "$THING" ok
  expect_no_line "no missing line for: $THING" "$THING" missing
done
for STILL in "$PAGES_LINE" "$PAGES_RULES_LINE" "$STATUS_LINE" "$STATUS_RULES_LINE" "$REPORTING_LINE" "$MAIN_SEC_LINE" "$WRITER_LINE" "$PUBLIC_LINE" "$ISSUES_LINE"; do
  THING=${STILL#ok        }
  expect_line "still ok: ${THING%% (*}" "$STILL"
done
expect_line "still ok: the page's source, whose 200 carries the header too (pages=read): the status decides" "$PAGE_LINE"
expect_read "the refused read of the repository's secrets sent once, with the token" "repos/acme/cat/actions/secrets?per_page=100" present
expect_read "the refused read of the environment's secrets sent once, with the token" "$STATUS_SECRETS?per_page=100" present
expect_read "the refused keys read sent once, with the token" "repos/acme/cat/keys?per_page=100" present
expect_read "the refused alerts read sent once, with the token" "$ALERTS" present
SAID=$(grep '^preflight: ' "$SB/stdout") # the closing line as this run printed it; what it must say is the tally's matter
expect_tally "the closing line's numbers are the counts of the lines above it, the six not read among them"
expect_last "the closing line is the last line" "${SAID:-(the run printed no closing line)}"
expect_no_text "no traceback on standard error" err 'Traceback'
expect_rc "result 2" 2
base
answer "$PAGES" token 403 '{"message": "Resource not accessible by personal access token", "documentation_url": "https://docs.github.com/rest/pages/pages#get-a-apiname-pages-site", "status": "403"}' \
  'x-accepted-github-permissions: pages=read' 'x-ratelimit-remaining: 4898' 'x-ratelimit-limit: 5000' 'content-type: application/json; charset=utf-8'
run
expect_line "the page read refused: not read, with the status and the permission pages=read" "$PAGE_REFUSED"
expect_after "the page read refused: the line stands directly after the issues line" "$ISSUES_LINE" "$PAGE_REFUSED"
expect_after "the page read refused: the alerts line follows it directly, ok" "$PAGE_REFUSED" "$ALERTS_LINE"
expect_no_line "the page read refused: no ok line for the page's source" "the page's source" ok
expect_no_line "the page read refused: no missing line for the page's source" "the page's source" missing
expect_read "the page read refused: sent once, with the token" "$PAGES" present
expect_no_text "the page read refused: no traceback on standard error" err 'Traceback'
expect_rc "the page read refused: result 2" 2

# 36: no token at all. GitHub shows the names of secrets, the deploy keys,
# the page, the alerts and a ruleset's bypass list to no reader without a
# token, so without one the seven reads that need it are not sent: the
# stand-in would answer four of them with the 401 on file, the page read
# with its 404 and the read of each ruleset's detail with the answer on file
# for a reader without a token, which holds no bypass list, and the command
# must not ask. The nine lines those reads serve are `not read` and say
# why, `no token given (GH_TOKEN or GITHUB_TOKEN) and GitHub asks for one
# here`; none of them is ok and none missing. What GitHub answers to anyone is read and
# judged as ever: the other nine lines are ok, both rulesets' own lines
# among them. The run goes on to its closing line, and the result is 2.
# Run 1, neither GH_TOKEN nor GITHUB_TOKEN in the command's environment.
# `run` gives the token as GH_TOKEN, so this run goes through
# `env -u GH_TOKEN -u GITHUB_TOKEN`, which takes both names out again before
# the command starts. Each of the nine lines stands in its line's place. No
# request goes to any of the five paths that nothing else reads; each
# ruleset's detail is read once and no more, by the governance script, which
# reads it without a token; and no request in the whole log carries an
# Authorization header. As in case 35 no total is written out: the tally
# holds the closing line's numbers.
# Run 2, GH_TOKEN set and empty (`run GH_TOKEN=`): the same as no token.
# GITHUB_TOKEN as the token's second name is case 46's matter and stays
# unset here.
begin "36 no token at all"
NO_TOKEN="no token given (GH_TOKEN or GITHUB_TOKEN) and GitHub asks for one here"
DHI_USERNAME_UNREAD="not read  secret DHI_USERNAME (renovate.yml, build.yml): $NO_TOKEN"
DHI_TOKEN_UNREAD="not read  secret DHI_TOKEN (renovate.yml, build.yml): $NO_TOKEN"
RENOVATE_TOKEN_UNREAD="not read  secret RENOVATE_TOKEN (renovate.yml): $NO_TOKEN"
STATUS_SECRET_UNREAD="not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): $NO_TOKEN"
KEYS_UNREAD="not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): $NO_TOKEN"
PAGE_UNREAD="not read  the page's source (release.page: true; Req 6.61, register row M23): $NO_TOKEN"
ALERTS_UNREAD="not read  Dependabot alerts (Req 3.14): $NO_TOKEN"
MAIN_SEC_BYPASS_UNREAD="not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): $NO_TOKEN"
WRITER_BYPASS_UNREAD="not read  bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): $NO_TOKEN"
run env -u GH_TOKEN -u GITHUB_TOKEN
expect_line "the first secret of the repository: not read, no token given" "$DHI_USERNAME_UNREAD"
expect_line "the second secret: not read, no token given" "$DHI_TOKEN_UNREAD"
expect_line "the third secret: not read, no token given" "$RENOVATE_TOKEN_UNREAD"
expect_line "the environment's secret: not read, no token given" "$STATUS_SECRET_UNREAD"
expect_line "the deploy keys: not read, no token given" "$KEYS_UNREAD"
expect_line "the page's source: not read, no token given" "$PAGE_UNREAD"
expect_line "the alerts: not read, no token given" "$ALERTS_UNREAD"
expect_after "the second secret stands directly after the first" "$DHI_USERNAME_UNREAD" "$DHI_TOKEN_UNREAD"
expect_after "the third secret stands directly after the second" "$DHI_TOKEN_UNREAD" "$RENOVATE_TOKEN_UNREAD"
expect_after "the environments follow the three secrets directly" "$RENOVATE_TOKEN_UNREAD" "$PAGES_LINE"
expect_after "the environment's secret stands directly after the last rules line" "$STATUS_RULES_LINE" "$STATUS_SECRET_UNREAD"
expect_after "the deploy keys stand directly after the environment's secret" "$STATUS_SECRET_UNREAD" "$KEYS_UNREAD"
expect_after "reporting follows the deploy keys directly" "$KEYS_UNREAD" "$REPORTING_LINE"
expect_after "the page's source stands directly after the issues line" "$ISSUES_LINE" "$PAGE_UNREAD"
expect_after "the alerts stand directly after the page's source" "$PAGE_UNREAD" "$ALERTS_UNREAD"
expect_after "the first ruleset's bypass list: not read, no token given, directly after its own line, which is ok" "$MAIN_SEC_LINE" "$MAIN_SEC_BYPASS_UNREAD"
expect_after "the second ruleset's line, ok, follows it directly" "$MAIN_SEC_BYPASS_UNREAD" "$WRITER_LINE"
expect_after "the second ruleset's bypass list: not read, no token given, directly after its own line" "$WRITER_LINE" "$WRITER_BYPASS_UNREAD"
expect_after "public follows it directly" "$WRITER_BYPASS_UNREAD" "$PUBLIC_LINE"
for THING in "secret DHI_USERNAME" "secret DHI_TOKEN" "secret RENOVATE_TOKEN" "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "deploy keys" "the page's source" "Dependabot alerts" \
  "bypass list of ruleset main_sec" "bypass list of ruleset status-data-writer"; do
  expect_no_line "no ok line for: $THING" "$THING" ok
  expect_no_line "no missing line for: $THING" "$THING" missing
done
for NOT_ASKED in repos/acme/cat/actions/secrets "$STATUS_SECRETS" repos/acme/cat/keys "$PAGES" "$ALERTS"; do
  expect_no_read "no request to ${NOT_ASKED#repos/acme/cat/}" "$NOT_ASKED"
done
expect_read "the first ruleset's detail is read once and no more, without a token: the governance script's read, none for the bypass list" "$MAIN_SEC_DETAIL" none
expect_read "the second ruleset's detail is read once and no more, without a token" "$WRITER_DETAIL" none
expect_no_auth "no request of the run carries an Authorization header"
for STILL in "$PAGES_LINE" "$PAGES_RULES_LINE" "$STATUS_LINE" "$STATUS_RULES_LINE" "$REPORTING_LINE" "$MAIN_SEC_LINE" "$WRITER_LINE" "$PUBLIC_LINE" "$ISSUES_LINE"; do
  THING=${STILL#ok        }
  expect_line "still ok: ${THING%% (*}" "$STILL"
done
SAID=$(grep '^preflight: ' "$SB/stdout") # the closing line as this run printed it; what it must say is the tally's matter
expect_tally "the closing line's numbers are the counts of the lines above it, the nine not read among them"
expect_last "the closing line is the last line" "${SAID:-(the run printed no closing line)}"
expect_no_text "no traceback on standard error" err 'Traceback'
expect_rc "result 2" 2
base
run GH_TOKEN=
expect_line "GH_TOKEN empty: the first secret is not read, no token given" "$DHI_USERNAME_UNREAD"
expect_no_auth "GH_TOKEN empty: no request of the run carries an Authorization header"
expect_rc "GH_TOKEN empty: result 2" 2

# What the cases on lines that are not read assert run after run, from here on.
expect_neither() { # prefix thing...: for each of these things standard output holds neither an ok line nor a missing line; two assertions a thing, under the prefix
  local prefix=$1 thing; shift
  for thing in "$@"; do
    expect_no_line "$prefix: no ok line for: $thing" "$thing" ok
    expect_no_line "$prefix: no missing line for: $thing" "$thing" missing
  done
}
expect_went_on() { # prefix result: the run went on to its end: the closing line's numbers are the counts of the lines above it, it is the last line, standard error holds no traceback, and the result is that one; four assertions under the prefix
  local said; said=$(grep '^preflight: ' "$SB/stdout") # the closing line as the run printed it; what it must say is the tally's matter
  expect_tally "$1: the closing line's numbers are the counts of the lines above it"
  expect_last "$1: the closing line is the last line" "${said:-(the run printed no closing line)}"
  expect_no_text "$1: no traceback on standard error" err 'Traceback'
  expect_rc "$1: result $2" "$2"
}
expect_line_like() { # label pattern: standard output holds exactly one line that matches the extended regular expression, which the caller anchors
  local n; n=$(grep -cE -- "$2" <<<"$OUT")
  [ "$n" -eq 1 ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted one line that matches, found $n:" "$2" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
}

# 37: something missing and something not read in one run. What is missing
# outweighs what is not read: the result is 1, not 2. The alerts read is
# refused (the measured variant of case 35) and issues are off (case 27).
# Both lines are there, each in its own words, the closing line's numbers
# are the counts of the lines above it, and the result is 1.
begin "37 missing and not read in one run"
variant alerts.token.refused
edit_answer repos/acme/cat anon '.has_issues = false'
run
expect_line "the line that is not read is there" "$ALERTS_REFUSED"
expect_line "the missing line is there" "$ISSUES_OFF"
expect_went_on "missing outweighs not read" 1

# 38: a read that fails otherwise. An answer that is not the awaited one and
# names no permission, and no answer at all, are no verdict either. Every
# line such a read serves is `not read` with what came back: `GitHub
# answered <status>` and, where the body is JSON with a `message`, that
# message in parentheses; or `no answer from GitHub (<the error's text>)`.
# None of those lines is ok and none missing, each stands in its line's
# place, the read is sent once and not again, the run goes on to its closing
# line without a traceback, and the result is 2.
# Neither source holds such an answer. None was measured, and GitHub's
# description 1.1.4 names none for these reads; for other reads it has an
# `internal_error` (500), a basic error of `message`, `documentation_url`,
# `url` and `status`, without an example. So the bodies here have the shape
# of the measured errors on file, and their texts are made up: "Server
# Error", "Internal Server Error", the gateway's page of run 2. "Bad
# credentials" is the stand-in's own word for a token it does not know.
# No answer here carries `x-ratelimit-remaining: 0` or `retry-after`: a
# spent rate limit is the matter of cases 39 and 40. The reads other lines
# hang on, the repository and the environments, are the matter of cases 24
# and 42, a redirect that of case 44.
# Run 1, a read with the token answered 500 with a message: the deploy keys.
# Run 2, a read with the token answered 502 with a body that is no JSON: the
# page. The line ends with the status.
# Run 3, a read with the token answered 401 `Bad credentials`, on file as
# the answer to the suite's own token: the repository's secrets, whose read
# serves three lines.
# Run 4, no answer: the stand-in takes the request for the environment's
# secrets and closes the connection. The error's text is Python's and is
# not pinned: the line must hold some text in the parentheses.
# Run 5, a read without a token that serves one line, answered 500: the
# list of branches of status-data. Its rules line is not read; its own line
# and the other environment's rules are ok.
begin "38 a read that fails otherwise"
RUN="a 500 with a message"
KEYS_500="not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 500 (Server Error)"
answer repos/acme/cat/keys token 500 '{"message": "Server Error", "documentation_url": "https://docs.github.com/rest/deploy-keys/deploy-keys#list-deploy-keys", "status": "500"}' 'content-type: application/json; charset=utf-8'
run
expect_line "$RUN: the deploy keys are not read, with the status and the message" "$KEYS_500"
expect_after "$RUN: the line stands directly after the environment's secret" "$STATUS_SECRET_LINE" "$KEYS_500"
expect_after "$RUN: reporting follows it directly" "$KEYS_500" "$REPORTING_LINE"
expect_neither "$RUN" "deploy keys"
expect_read "$RUN: the keys read sent once, with the token" "repos/acme/cat/keys?per_page=100" present
expect_went_on "$RUN" 2
base
RUN="a 502 whose body is no JSON"
PAGE_502="not read  the page's source (release.page: true; Req 6.61, register row M23): GitHub answered 502"
answer_text "$PAGES" token 502 '<html><body><h1>502 Bad Gateway</h1></body></html>' 'content-type: text/html'
run
expect_line "$RUN: the page's source is not read, with the status and nothing after it" "$PAGE_502"
expect_after "$RUN: the line stands directly after the issues line" "$ISSUES_LINE" "$PAGE_502"
expect_after "$RUN: the alerts line follows it directly" "$PAGE_502" "$ALERTS_LINE"
expect_neither "$RUN" "the page's source"
expect_read "$RUN: the page read sent once, with the token" "$PAGES" present
expect_went_on "$RUN" 2
base
RUN="a 401 to the token"
BAD_CREDENTIALS="GitHub answered 401 (Bad credentials)"
answer repos/acme/cat/actions/secrets token 401 '{"message": "Bad credentials", "documentation_url": "https://docs.github.com/rest", "status": "401"}' 'content-type: application/json; charset=utf-8'
run
expect_line "$RUN: the first secret of the repository is not read, with the status and the message" "not read  secret DHI_USERNAME (renovate.yml, build.yml): $BAD_CREDENTIALS"
expect_after "$RUN: the second secret, not read, stands directly after the first" "not read  secret DHI_USERNAME (renovate.yml, build.yml): $BAD_CREDENTIALS" "not read  secret DHI_TOKEN (renovate.yml, build.yml): $BAD_CREDENTIALS"
expect_after "$RUN: the third secret, not read, stands directly after the second" "not read  secret DHI_TOKEN (renovate.yml, build.yml): $BAD_CREDENTIALS" "not read  secret RENOVATE_TOKEN (renovate.yml): $BAD_CREDENTIALS"
expect_after "$RUN: the environments follow the three secrets directly" "not read  secret RENOVATE_TOKEN (renovate.yml): $BAD_CREDENTIALS" "$PAGES_LINE"
expect_neither "$RUN" "secret DHI_USERNAME" "secret DHI_TOKEN" "secret RENOVATE_TOKEN"
expect_read "$RUN: the secrets read sent once, with the token" "repos/acme/cat/actions/secrets?per_page=100" present
expect_went_on "$RUN" 2
base
RUN="no answer"
NO_ANSWER='^not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data \(rescan\.yml job status-data\): no answer from GitHub \(.+\)$'
no_answer "$STATUS_SECRETS" token
run
expect_line_like "$RUN: the environment's secret is not read, with the error's text in parentheses" "$NO_ANSWER"
UNANSWERED=$(grep -E -- "$NO_ANSWER" <<<"$OUT" | head -1) # that line as the run printed it, for its place
expect_after "$RUN: the line stands directly after the last rules line" "$STATUS_RULES_LINE" "${UNANSWERED:-(the run printed no such line)}"
expect_after "$RUN: the deploy keys follow it directly, ok" "${UNANSWERED:-(the run printed no such line)}" "$KEYS_LINE"
expect_neither "$RUN" "secret STATUS_DATA_DEPLOY_KEY of environment status-data"
expect_read "$RUN: the read of the environment's secrets sent once, with the token, and not again" "$STATUS_SECRETS?per_page=100" present
expect_went_on "$RUN" 2
base
RUN="a read without a token answered 500"
STATUS_RULES_500="not read  rules of environment status-data (register rows M23 and M36): GitHub answered 500 (Internal Server Error)"
answer "$STATUS_BRANCHES" anon 500 '{"message": "Internal Server Error", "documentation_url": "https://docs.github.com/rest", "status": "500"}' 'content-type: application/json; charset=utf-8'
run
expect_line "$RUN: the rules of that environment are not read, with the status and the message" "$STATUS_RULES_500"
expect_after "$RUN: the line stands directly after its environment's line" "$STATUS_LINE" "$STATUS_RULES_500"
expect_after "$RUN: the environment's secret follows it directly, ok" "$STATUS_RULES_500" "$STATUS_SECRET_LINE"
expect_line "$RUN: the environment's own line is still ok" "$STATUS_LINE"
expect_line "$RUN: the other environment's rules are still ok" "$PAGES_RULES_LINE"
expect_neither "$RUN" "rules of environment status-data"
expect_read "$RUN: the list of branches read once, without a token" "$STATUS_BRANCHES?per_page=100" none
expect_went_on "$RUN" 2

# 57: no text starts a line of its own. A line holds texts the command does
# not write itself: an answer's `message`, a permission, a branch's name, a
# ruleset's name, the names in the policy file. A line break inside such a
# text would end the line early, and what follows it would stand there as a
# line of its own, in any words: an `ok` for a secret nobody declared, say.
# So every control character in a printed line comes out as one space: a
# line feed, a carriage return, an escape, everything else below U+0020, and
# U+007F, U+0085, U+2028 and U+2029, which programs that show a text take
# for line ends or for commands too. The line stays one line and holds the
# whole text. The texts here are made up, as those of case 38.
# Run 1, the deploy keys read answered 500 with a `message` that carries a
# line feed and a made-up `ok` line behind it. The deploy keys line is one
# line with a space where the break was; no line stands there for the
# made-up secret; standard output has as many lines as the closing line
# counts, and that line.
# Run 2, the same with a carriage return and a line feed in front of the
# made-up line (two characters, two spaces), behind it an escape sequence
# that clears a terminal's line (ESC [2K), and one of each other kind: a
# tab, U+0001, U+000B, U+000C, U+001C to U+001F, U+007F, U+0085, U+2028 and
# U+2029. The whole standard output holds none of them, and no control
# character at all but the line feed that ends each line. U+0000 is left
# out: bash cannot hold it in the text the assertions read.
# Run 3, a text that reaches a line by another road: a second branch in the
# list of status-data whose name carries a line feed and the made-up line.
# The rules line is one line; the result is 1, as for any other branch
# beside main.
expect_line_count() { # label: standard output has as many lines as its closing line counts, and that line itself; a text that started a line of its own would be one more
  local last lines
  last=$(tail -n 1 "$SB/stdout"); lines=$(wc -l < "$SB/stdout")
  if [[ $last =~ ^preflight:\ ([0-9]+)\ ok,\ ([0-9]+)\ missing,\ ([0-9]+)\ not\ read$ ]] \
    && [ "$lines" -eq $(( BASH_REMATCH[1] + BASH_REMATCH[2] + BASH_REMATCH[3] + 1 )) ]; then
    pass "$CASE: $1"
  else
    fail "$CASE: $1" "standard output has $lines line(s); its last line, which should be the closing line and count one fewer:" "${last:-(nothing)}" "standard output:" "${OUT:-(nothing)}"
  fi
}
expect_no_control() { # label: standard output holds no control character but the line feed that ends each line: nothing else below U+0020, and no U+007F, U+0085, U+2028 or U+2029
  local found
  found=$(python3 -c '
import sys
text = open(sys.argv[1], "rb").read().decode("utf-8", "replace")
print(" ".join(sorted({f"U+{ord(c):04X}" for c in text if c != "\n" and (ord(c) < 0x20 or ord(c) in (0x7F, 0x85, 0x2028, 0x2029))})))' "$SB/stdout")
  [ -z "$found" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted none of them in standard output; found: $found"
}
begin "57 no text starts a line of its own"
MADE_UP="ok        secret MADE_UP (made up): GitHub holds it"
RUN="a line feed in a message"
answer repos/acme/cat/keys token 500 '{"message": "Server Error\nok        secret MADE_UP (made up): GitHub holds it", "documentation_url": "https://docs.github.com/rest/deploy-keys/deploy-keys#list-deploy-keys", "status": "500"}' 'content-type: application/json; charset=utf-8'
run
expect_line "$RUN: the deploy keys line is one line and holds the whole text, a space where the break was" "not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 500 (Server Error $MADE_UP)"
expect_no_line "$RUN: no line of its own for the made-up secret" "secret MADE_UP"
expect_line_count "$RUN: as many lines as the closing line counts, and that line"
expect_went_on "$RUN" 2
base
RUN="every kind of control character in a message"
answer repos/acme/cat/keys token 500 '{"message": "Server Error\r\nok        secret MADE_UP (made up): GitHub holds it\u001b[2K a\tb\u0001c\u000bd\u000ce\u001cf\u001dg\u001eh\u001fi\u007fj\u0085k\u2028l\u2029m", "documentation_url": "https://docs.github.com/rest/deploy-keys/deploy-keys#list-deploy-keys", "status": "500"}' 'content-type: application/json; charset=utf-8'
run
expect_line "$RUN: the deploy keys line is one line, each of them one space" "not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 500 (Server Error  $MADE_UP [2K a b c d e f g h i j k l m)"
expect_no_line "$RUN: no line of its own for the made-up secret" "secret MADE_UP"
expect_no_control "$RUN: standard output holds none but the line feeds that end its lines"
expect_line_count "$RUN: as many lines as the closing line counts, and that line"
expect_went_on "$RUN" 2
base
RUN="a line feed in a branch's name"
edit_answer "$STATUS_BRANCHES" anon '.branch_policies += [.branch_policies[0] | .name = "release\nok        secret MADE_UP (made up): GitHub holds it" | .id += 1] | .total_count = (.branch_policies | length)'
run
expect_line "$RUN: the rules line is one line and holds the whole name, a space where the break was" "missing   rules of environment status-data (register rows M23 and M36): it serves main and release $MADE_UP, asked is main alone without reviewers or a wait timer; change it at https://github.com/acme/cat/settings/environments"
expect_no_line "$RUN: no line of its own for the made-up secret" "secret MADE_UP"
expect_line_count "$RUN: as many lines as the closing line counts, and that line"
expect_went_on "$RUN" 1

# 42: the environments read fails. Whether GitHub holds an environment is
# known from one read, the list of the repository's environments, sent
# without a token. When that read gives no verdict, nothing is known about
# any of them: every declared environment's line, its rules line and the
# line of each secret declared for it are `not read` and carry that read's
# reason, each in its line's place; none of them is ok and none missing. No
# environment's list of branches and no environment's secrets are asked
# for, since whether the environment exists is not known. The read is sent
# once, the run goes on to its closing line without a traceback, and the
# result is 2.
# Run 1, the read answered 500 with a message (the body made up, as in case
# 38, with the documentation address GitHub's description names for this
# read). The other eleven lines are judged as ever.
# Run 2, the read answered 404, which is what GitHub answers without a token
# when it shows no such repository: a failed read, never an absence. The
# body has the shape of the measured 404 on file (pages.anon.json), with
# this read's documentation address. The five lines say what that 404 means,
# `GitHub shows no repository acme/cat without a token, so it is private or
# the name is wrong` (case 58), and no line says that GitHub holds no
# environment of this name.
# Run 3, no answer: the five lines say `no answer from GitHub (...)`, all
# with one and the same text in the parentheses, which is Python's and is
# not pinned.
expect_environments_unread() { # run reason: what every run of case 42 asserts; the five lines carry that reason
  local run=$1
  local pages="not read  environment github-pages (rescan.yml job page): $2"
  local pages_rules="not read  rules of environment github-pages (register rows M23 and M36): $2"
  local status="not read  environment status-data (rescan.yml job status-data): $2"
  local status_rules="not read  rules of environment status-data (register rows M23 and M36): $2"
  local secret="not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): $2"
  expect_line "$run: the first environment is not read, with that read's reason" "$pages"
  expect_line "$run: the first environment's rules are not read, with the same reason" "$pages_rules"
  expect_line "$run: the second environment is not read" "$status"
  expect_line "$run: the second environment's rules are not read" "$status_rules"
  expect_line "$run: the secret declared for the second environment is not read" "$secret"
  expect_after "$run: the first environment's line stands directly after the repository's last secret" "ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it" "$pages"
  expect_after "$run: the first environment's rules line stands directly after its own line" "$pages" "$pages_rules"
  expect_after "$run: the second environment's line follows directly" "$pages_rules" "$status"
  expect_after "$run: the second environment's rules line stands directly after its own line" "$status" "$status_rules"
  expect_after "$run: the secret's line stands directly after the last rules line" "$status_rules" "$secret"
  expect_after "$run: the deploy keys follow it directly, ok" "$secret" "$KEYS_LINE"
  expect_neither "$run" "environment github-pages" "rules of environment github-pages" "environment status-data" "rules of environment status-data" "secret STATUS_DATA_DEPLOY_KEY of environment status-data"
  expect_no_read "$run: no request to the first environment's list of branches" "$PAGES_BRANCHES"
  expect_no_read "$run: no request to the second environment's list of branches" "$STATUS_BRANCHES"
  expect_no_read "$run: no request to an environment's secrets" "$STATUS_SECRETS"
  expect_read "$run: the environments read sent once, without a token" "repos/acme/cat/environments?per_page=100" none
  expect_went_on "$run" 2
}
begin "42 the environments read fails"
RUN="a 500 with a message"
answer repos/acme/cat/environments anon 500 '{"message": "Server Error", "documentation_url": "https://docs.github.com/rest/deployments/environments#list-environments", "status": "500"}' 'content-type: application/json; charset=utf-8'
run
expect_environments_unread "$RUN" "GitHub answered 500 (Server Error)"
for STILL in "ok        secret DHI_USERNAME (renovate.yml, build.yml): GitHub holds it" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it" "ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it" \
  "$KEYS_LINE" "$REPORTING_LINE" "$MAIN_SEC_LINE" "$WRITER_LINE" "$PUBLIC_LINE" "$ISSUES_LINE" "$PAGE_LINE" "$ALERTS_LINE"; do
  THING=${STILL#ok        }
  expect_line "$RUN: still ok: ${THING%% (*}" "$STILL"
done
base
RUN="a 404"
answer repos/acme/cat/environments anon 404 '{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/deployments/environments#list-environments", "status": "404"}' 'content-type: application/json; charset=utf-8'
run
expect_environments_unread "$RUN" "$UNSHOWN"
expect_no_text "$RUN: no line says that GitHub holds no environment of this name" out 'GitHub holds no environment of this name'
base
RUN="no answer"
NO_ANSWER='^not read  environment github-pages \(rescan\.yml job page\): (no answer from GitHub \(.+\))$'
no_answer repos/acme/cat/environments anon
run
expect_line_like "$RUN: the first environment is not read, with the error's text in parentheses" "$NO_ANSWER"
UNANSWERED=$(sed -nE "s/$NO_ANSWER/\1/p" <<<"$OUT" | head -1) # that reason as the run printed it; the other four lines must carry the same
expect_environments_unread "$RUN" "${UNANSWERED:-(the run printed no such reason)}"

# 24: the repository read is not answered with the repository. That read,
# `GET /repos/acme/cat` without a token, serves four kinds of line: public
# (`private`), each environment's rules (`default_branch`), issues
# (`has_issues`) and the page's source (`has_pages`). When it gives no
# repository, the lines that need something from it are `not read` and
# carry that read's reason, each in its line's place, never ok and never
# missing: the rules line of every environment GitHub holds (the default
# branch is not known; the environment's own line stays ok, and so does the
# line of its secret), issues, the page's source. No environment's list of
# branches and no page are asked for, since nothing could be judged from
# them. The read is sent once, the run goes on to its closing line without
# a traceback, and every other line is judged as ever.
# Run 1, the read answered 404, which is what GitHub answers without a token
# for a repository it does not show: public is `missing`, with the place,
# and the result is 1. The four lines say what that 404 means, `GitHub shows
# no repository acme/cat without a token, so it is private or the name is
# wrong` (case 58). No 404 of this read was measured; the body is the
# basic error GitHub's description names for it, in the shape of the
# measured 404 on file (pages.anon.json), with this read's documentation
# address.
# Run 2, the read answered 500 with a message (made up, as in cases 38 and
# 42): no verdict on public either, so its line is `not read` with the same
# reason, and the result is 2.
# Run 3, no answer: the same lines say `no answer from GitHub (...)`, all
# with one and the same text in the parentheses, which is Python's and is
# not pinned; result 2.
# Run 4, the 404 while `release.public` is false: no line for public in any
# state, the other four lines not read, and so the result is 2.
# Run 5, a 200 that says `private` true. GitHub does not send this without
# a token, but an answer that says so is believed: public is `missing` and
# says that GitHub says the repository is private. Everything else that
# read serves is in the answer, so the rules, issues and the page are ok as
# in the base state, and the result is 1.
expect_repository_unread() { # run reason result [public line]: what the runs of case 24 with no repository in the answer assert; the four lines that hang on that read carry the reason, and the public line, where the run has one, stands in its place
  local run=$1 public=${4:-}
  local pages_rules="not read  rules of environment github-pages (register rows M23 and M36): $2"
  local status_rules="not read  rules of environment status-data (register rows M23 and M36): $2"
  local issues="not read  issues (Req 6.3: the rescan files each finding as an issue): $2"
  local page="not read  the page's source (release.page: true; Req 6.61, register row M23): $2"
  expect_line "$run: the first environment's rules are not read, with that read's reason" "$pages_rules"
  expect_line "$run: the second environment's rules are not read" "$status_rules"
  expect_line "$run: issues are not read" "$issues"
  expect_line "$run: the page's source is not read" "$page"
  expect_line "$run: the first environment's own line stays ok" "$PAGES_LINE"
  expect_line "$run: the second environment's own line stays ok" "$STATUS_LINE"
  expect_after "$run: the first environment's rules line stands directly after its own line" "$PAGES_LINE" "$pages_rules"
  expect_after "$run: the second environment's line follows directly" "$pages_rules" "$STATUS_LINE"
  expect_after "$run: the second environment's rules line stands directly after its own line" "$STATUS_LINE" "$status_rules"
  expect_after "$run: the environment's secret follows directly, ok" "$status_rules" "$STATUS_SECRET_LINE"
  if [ -n "$public" ]; then
    expect_after "$run: the public line stands directly after the last ruleset's bypass list" "$WRITER_BYPASS_LINE" "$public"
    expect_after "$run: the issues line stands directly after the public line" "$public" "$issues"
  else
    expect_no_line "$run: no line for public, in any state" "public"
    expect_after "$run: the issues line stands directly after the last ruleset's bypass list" "$WRITER_BYPASS_LINE" "$issues"
  fi
  expect_after "$run: the page's line stands directly after the issues line" "$issues" "$page"
  expect_after "$run: Dependabot alerts follow directly, ok" "$page" "$ALERTS_LINE"
  expect_neither "$run" "rules of environment github-pages" "rules of environment status-data" "issues" "the page's source"
  expect_no_read "$run: no request to the first environment's list of branches" "$PAGES_BRANCHES"
  expect_no_read "$run: no request to the second environment's list of branches" "$STATUS_BRANCHES"
  expect_no_read "$run: no request to the page" "$PAGES"
  expect_read "$run: the repository read sent once, without a token" "repos/acme/cat" none
  expect_went_on "$run" "$3"
}
begin "24 the repository read gives no repository"
RUN="a 404"
NOT_SHOWN='{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/repos/repos#get-a-repository", "status": "404"}'
NOT_PUBLIC="missing   public (release.public: true; Req 2.21): GitHub shows no repository acme/cat without a token, so it is private or the name is wrong; change it at https://github.com/acme/cat/settings"
answer repos/acme/cat anon 404 "$NOT_SHOWN" 'content-type: application/json; charset=utf-8'
run
expect_line "$RUN: public is missing, GitHub shows no such repository without a token, with the place" "$NOT_PUBLIC"
expect_no_line "$RUN: no ok line for public" "public" ok
expect_repository_unread "$RUN" "$UNSHOWN" 1 "$NOT_PUBLIC"
for STILL in "ok        secret DHI_USERNAME (renovate.yml, build.yml): GitHub holds it" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it" "ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it" \
  "$STATUS_SECRET_LINE" "$KEYS_LINE" "$REPORTING_LINE" "$MAIN_SEC_LINE" "$WRITER_LINE" "$ALERTS_LINE"; do
  THING=${STILL#ok        }
  expect_line "$RUN: still ok: ${THING%% (*}" "$STILL"
done
base
RUN="a 500 with a message"
PUBLIC_UNREAD="not read  public (release.public: true; Req 2.21): GitHub answered 500 (Server Error)"
answer repos/acme/cat anon 500 '{"message": "Server Error", "documentation_url": "https://docs.github.com/rest/repos/repos#get-a-repository", "status": "500"}' 'content-type: application/json; charset=utf-8'
run
expect_line "$RUN: public is not read, with that read's reason" "$PUBLIC_UNREAD"
expect_neither "$RUN" "public"
expect_repository_unread "$RUN" "GitHub answered 500 (Server Error)" 2 "$PUBLIC_UNREAD"
base
RUN="no answer"
NO_ANSWER='^not read  issues \(Req 6\.3: the rescan files each finding as an issue\): (no answer from GitHub \(.+\))$'
no_answer repos/acme/cat anon
run
expect_line_like "$RUN: issues are not read, with the error's text in parentheses" "$NO_ANSWER"
UNANSWERED=$(sed -nE "s/$NO_ANSWER/\1/p" <<<"$OUT" | head -1) # that reason as the run printed it; the other lines must carry the same
PUBLIC_UNREAD="not read  public (release.public: true; Req 2.21): ${UNANSWERED:-(the run printed no such reason)}"
expect_line "$RUN: public is not read, with the same reason" "$PUBLIC_UNREAD"
expect_neither "$RUN" "public"
expect_repository_unread "$RUN" "${UNANSWERED:-(the run printed no such reason)}" 2 "$PUBLIC_UNREAD"
base
RUN="a 404 while release.public is false"
sed 's/^  public: true$/  public: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  public: false' "$ROOT/catalogue-policy.yaml" || die "case 24: the policy file's public switch could not be turned"
answer repos/acme/cat anon 404 "$NOT_SHOWN" 'content-type: application/json; charset=utf-8'
run
expect_repository_unread "$RUN" "$UNSHOWN" 2
base
RUN="a 200 that says private"
SAID_PRIVATE="missing   public (release.public: true; Req 2.21): GitHub says the repository is private; change it at https://github.com/acme/cat/settings"
edit_answer repos/acme/cat anon '.private = true | .visibility = "private"'
run
expect_line "$RUN: public is missing, GitHub says the repository is private, with the place" "$SAID_PRIVATE"
expect_no_line "$RUN: no ok line for public" "public" ok
expect_after "$RUN: the public line stands directly after the last ruleset's bypass list" "$WRITER_BYPASS_LINE" "$SAID_PRIVATE"
expect_after "$RUN: the issues line follows directly, ok" "$SAID_PRIVATE" "$ISSUES_LINE"
expect_line "$RUN: the first environment's rules are ok, as in the base state" "$PAGES_RULES_LINE"
expect_line "$RUN: the second environment's rules are ok" "$STATUS_RULES_LINE"
expect_line "$RUN: the page's source is ok" "$PAGE_LINE"
expect_read "$RUN: the repository read sent once, without a token" "repos/acme/cat" none
expect_went_on "$RUN" 1

# 53: an answer that has not the awaited shape. A line is ok or missing only
# on an answer that says so. Where an answer with the awaited status does
# not hold what a line takes from it, every line that read serves is
#   not read  <thing> (<what needs it>): GitHub's answer has not the awaited shape (<words>)
# never ok, never missing, never no line at all, and the run prints no
# traceback. The words in the parentheses:
#   the body is no JSON                 the body does not parse
#   the body is no JSON object | list   it parses and is the other kind
#   <path> is absent                    the path as in the answer: `secrets`,
#                                       `source.branch`, in a list
#                                       `secrets[0].name`, in an answer that
#                                       is itself a list `[0].read_only`
#   <path> is <the value, compact JSON> a value of another kind or none of
#                                       the awaited ones: `has_issues is null`
# Every thing the command judges has exactly one line in every run. So each
# run here is held against a run of the base state in this same case: the
# things named are not read for the reason given, every other line is as
# the base run printed it, each thing has its one line in the base run's
# order, there are as many lines as in the base run, the closing line is
# last with a tally that holds, standard error has no traceback, and the
# result is 2, since nothing is missing. No count is written here.
# No answer of this case is measured or taken from GitHub's description:
# every one is the answer on file changed by the suite, or a body the suite
# made up, to hold a shape GitHub does not send today. A run holds several
# such answers where no one's lines are another's:
# 1. Bodies that are no JSON. The secrets read (with the token) answers 200
#    and a JSON text cut off in its middle: the three secrets. The
#    repository read (without) answers 200 and a page of HTML: public, both
#    rules lines, issues and the page's source, and neither a list of
#    branches nor the page is asked for. The keys read answers 202, which
#    is not the awaited status, and HTML: there the status decides, and the
#    line says `GitHub answered 202`.
# 2. A field absent, or a body of the other kind. The secrets read and an
#    environment's secrets read without `secrets`; the keys read an object
#    where a list is awaited; the first environment's entry without
#    `deployment_branch_policy` and the second's without `protection_rules`,
#    which hit their rules lines alone, each environment's own line stays
#    ok; `has_issues` null in the repository, which hits issues alone.
# 3. The environments read without `environments`: the five lines of case
#    42, and no list of branches and no environment's secrets asked for.
#    Beside it an entry without a field: the first secret without `name`,
#    the first key without `read_only`; and `has_pages` 1, which is no
#    boolean and hits the page's source alone.
# 4. The repository without `default_branch`: both rules lines, and public
#    and issues stay ok. The page's `build_type` null. An environment's
#    secrets read a list where an object is awaited. The second key's
#    `read_only` null: it is the one key with write access, and a null is
#    neither true nor false, so the line is not ok.
# 5. `private` the text "yes" in the repository: public alone. The second
#    environment's list of branches without `branch_policies`: its rules
#    line alone, the first environment's rules stay ok. The page's
#    `build_type` a text that is neither `workflow` nor `legacy`.
# 6. The page's `build_type` `legacy` and no `source`: the branch the line
#    would name is absent, and the words name the whole path the line
#    takes, `source.branch`.
# 7. A lone surrogate in an answer's text: the alerts read answers 500 with
#    the message `Server \ud800 Error`, sent as these very characters, which
#    JSON reads as one half of a pair, a character no output can hold. The
#    line is printed with one `?` in its place and the run goes on. The
#    alerts read has no field of its own, its line takes the status alone,
#    so this is its run.
# 8. Three answers the command is expected to word rightly before this
#    slice, held here beside the others: the secrets read answering 204, a
#    status of success that is not the awaited one, says `GitHub answered
#    204`; an error whose body is a JSON object without a `message` (the
#    keys read, 500) and one whose body is a JSON list (an environment's
#    secrets read, 502) say the status alone.
SHAPE="GitHub's answer has not the awaited shape"
things_of() { # the thing of each line on standard input that begins with a state, in order, a line each
  awk '{ state = substr($0, 1, 10)
         if (state != "ok        " && state != "missing   " && state != "not read  ") next
         rest = substr($0, 11); p = index(rest, " (")
         print (p ? substr(rest, 1, p - 1) : rest) }'
}
expect_these_unread() { # run [thing reason]...: the run held against the base run of case 53 ($BASE_OUT, $BASE_LINES): each thing named is not read for its reason, on a line with what needs it as the base run printed it; every other line is as the base run printed it; each thing has one line, in the base run's order; there are as many lines as in the base run; the run went on to its end, and its result is 2
  local run=$1 hit=$'\n' thing was head line lost=""
  shift
  while [ $# -gt 0 ]; do
    thing=$1
    was=$(THING="$thing" awk 'index($0, "ok        " ENVIRON["THING"] " (") == 1' <<<"$BASE_OUT")
    head=${was#ok        }; head=${head%%"): "*}
    expect_line "$run: not read, with its reason: $thing" "not read  $head): $2"
    hit+="$thing"$'\n'
    shift 2
  done
  while IFS= read -r line; do
    thing=$(things_of <<<"$line")
    case "$hit" in *$'\n'"$thing"$'\n'*) continue ;; esac
    [ "$(grep -cxF -- "$line" <<<"$OUT")" -eq 1 ] || lost+="$line"$'\n'
  done < <(grep -v '^preflight: ' <<<"$BASE_OUT")
  [ -z "$lost" ] && pass "$CASE: $run: every other line as in the base state" \
    || fail "$CASE: $run: every other line as in the base state" "wanted each of these lines, once:" "${lost%$'\n'}" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
  [ "$(things_of <<<"$OUT")" = "$(things_of <<<"$BASE_OUT")" ] && pass "$CASE: $run: each thing has one line, in the base state's order" \
    || fail "$CASE: $run: each thing has one line, in the base state's order" "wanted these things, a line each:" "$(things_of <<<"$BASE_OUT")" "found:" "$(things_of <<<"$OUT")"
  [ "$(wc -l < "$SB/stdout")" -eq "$BASE_LINES" ] && pass "$CASE: $run: as many lines as the base state" \
    || fail "$CASE: $run: as many lines as the base state" "wanted $BASE_LINES line(s), the closing line among them, found $(wc -l < "$SB/stdout"):" "${OUT:-(nothing)}"
  expect_went_on "$run" 2
}
begin "53 an answer that has not the awaited shape"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which every run here is held against" 0
[ "$(jq -r '[.body.environments[].name] | join(" ")' "$SB/github/$(key repos/acme/cat/environments).anon.json")" = "github-pages status-data" ] \
  || die "case 53: the environments on file are not github-pages, then status-data"
[ "$(jq -c '[.body[].read_only]' "$SB/github/$(key repos/acme/cat/keys).token.json")" = "[true,false]" ] \
  || die "case 53: the keys on file are not a read-only one, then one with write access"
RUN="bodies that are no JSON"
NO_JSON="$SHAPE (the body is no JSON)"
answer_text "$SECRETS" token 200 '{"total_count": 4, "secrets": [{"name": "DHI_USERNAME", "created_at": "2019-08-10T14:59:22Z", "upda' 'content-type: application/json; charset=utf-8'
answer_text repos/acme/cat anon 200 '<html><body><h1>Sign in to continue</h1></body></html>'
answer_text repos/acme/cat/keys token 202 '<html><body><h1>202 Accepted</h1></body></html>'
run
expect_these_unread "$RUN" \
  "secret DHI_USERNAME" "$NO_JSON" "secret DHI_TOKEN" "$NO_JSON" "secret RENOVATE_TOKEN" "$NO_JSON" \
  "rules of environment github-pages" "$NO_JSON" "rules of environment status-data" "$NO_JSON" \
  "deploy keys" "GitHub answered 202" \
  "public" "$NO_JSON" "issues" "$NO_JSON" "the page's source" "$NO_JSON"
expect_no_read "$RUN: no request to the first environment's list of branches" "$PAGES_BRANCHES"
expect_no_read "$RUN: no request to the second environment's list of branches" "$STATUS_BRANCHES"
expect_no_read "$RUN: no request to the page" "$PAGES"
base
RUN="a field absent, a body of the other kind"
edit_answer "$SECRETS" token 'del(.secrets)'
edit_answer repos/acme/cat/keys token '{keys: .}'
edit_answer "$STATUS_SECRETS" token 'del(.secrets)'
edit_answer repos/acme/cat/environments anon 'del(.environments[0].deployment_branch_policy) | del(.environments[1].protection_rules)'
edit_answer repos/acme/cat anon '.has_issues = null'
run
expect_these_unread "$RUN" \
  "secret DHI_USERNAME" "$SHAPE (secrets is absent)" "secret DHI_TOKEN" "$SHAPE (secrets is absent)" "secret RENOVATE_TOKEN" "$SHAPE (secrets is absent)" \
  "rules of environment github-pages" "$SHAPE (environments[0].deployment_branch_policy is absent)" \
  "rules of environment status-data" "$SHAPE (environments[1].protection_rules is absent)" \
  "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "$SHAPE (secrets is absent)" \
  "deploy keys" "$SHAPE (the body is no JSON list)" \
  "issues" "$SHAPE (has_issues is null)"
base
RUN="the environments read without its list, entries without a field"
NO_LIST="$SHAPE (environments is absent)"
NO_NAME="$SHAPE (secrets[0].name is absent)"
edit_answer repos/acme/cat/environments anon 'del(.environments)'
edit_answer "$SECRETS" token 'del(.secrets[0].name)'
edit_answer repos/acme/cat/keys token 'del(.[0].read_only)'
edit_answer repos/acme/cat anon '.has_pages = 1'
run
expect_these_unread "$RUN" \
  "secret DHI_USERNAME" "$NO_NAME" "secret DHI_TOKEN" "$NO_NAME" "secret RENOVATE_TOKEN" "$NO_NAME" \
  "environment github-pages" "$NO_LIST" "rules of environment github-pages" "$NO_LIST" \
  "environment status-data" "$NO_LIST" "rules of environment status-data" "$NO_LIST" \
  "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "$NO_LIST" \
  "deploy keys" "$SHAPE ([0].read_only is absent)" \
  "the page's source" "$SHAPE (has_pages is 1)"
expect_no_read "$RUN: no request to the first environment's list of branches" "$PAGES_BRANCHES"
expect_no_read "$RUN: no request to the second environment's list of branches" "$STATUS_BRANCHES"
expect_no_read "$RUN: no request to an environment's secrets" "$STATUS_SECRETS"
base
RUN="no default branch, a null where true or false is awaited"
edit_answer repos/acme/cat anon 'del(.default_branch)'
edit_answer "$PAGES" token '.build_type = null'
edit_answer "$STATUS_SECRETS" token '.secrets'
edit_answer repos/acme/cat/keys token '.[1].read_only = null'
run
expect_these_unread "$RUN" \
  "rules of environment github-pages" "$SHAPE (default_branch is absent)" "rules of environment status-data" "$SHAPE (default_branch is absent)" \
  "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "$SHAPE (the body is no JSON object)" \
  "deploy keys" "$SHAPE ([1].read_only is null)" \
  "the page's source" "$SHAPE (build_type is null)"
base
RUN="values that are none of the awaited ones"
edit_answer repos/acme/cat anon '.private = "yes"'
edit_answer "$STATUS_BRANCHES" anon 'del(.branch_policies)'
edit_answer "$PAGES" token '.build_type = "static"'
run
expect_these_unread "$RUN" \
  "rules of environment status-data" "$SHAPE (branch_policies is absent)" \
  "public" "$SHAPE (private is \"yes\")" \
  "the page's source" "$SHAPE (build_type is \"static\")"
base
RUN="a page built from a branch the answer does not name"
edit_answer "$PAGES" token '.build_type = "legacy" | del(.source)'
run
expect_these_unread "$RUN" "the page's source" "$SHAPE (source.branch is absent)"
base
RUN="a lone surrogate in a message"
answer_text "$ALERTS" token 500 '{"message": "Server \ud800 Error"}' 'content-type: application/json; charset=utf-8'
grep -qF 'Server \\ud800 Error' "$SB/github/$(key "$ALERTS").token.json" || die "case 53: the answer on file does not hold the surrogate as its six characters"
run
expect_these_unread "$RUN" "Dependabot alerts" "GitHub answered 500 (Server ? Error)"
base
RUN="answers that only the status words"
answer "$SECRETS" token 204
answer repos/acme/cat/keys token 500 '{"documentation_url": "https://docs.github.com/rest", "status": "500"}' 'content-type: application/json; charset=utf-8'
answer "$STATUS_SECRETS" token 502 '["Bad Gateway"]' 'content-type: application/json; charset=utf-8'
run
expect_these_unread "$RUN" \
  "secret DHI_USERNAME" "GitHub answered 204" "secret DHI_TOKEN" "GitHub answered 204" "secret RENOVATE_TOKEN" "GitHub answered 204" \
  "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "GitHub answered 502" \
  "deploy keys" "GitHub answered 500"

# 39: a rate limit on one of the command's own reads is waited out, as
# check-governance.sh does it for its reads. An answer 403 or 429 that says
# `x-ratelimit-remaining: 0` or carries a `retry-after` header is no verdict
# and no refusal: the command writes one line to standard error,
#   preflight: <path>: GitHub's rate limit is spent, waiting <n> seconds for its reset
# with the read's path as it sends it, then runs the external command
# `sleep <n>`, then sends the same read again, and that answer counts. The
# seconds are those of `retry-after` plus 5 where the answer has one, else
# `x-ratelimit-reset` less the clock's seconds, plus 5.
# The waiting is that external command, so a stand-in for it stands first
# on the PATH of every run here: it notes its arguments, a line for each
# call, keeps what the run had written to standard error and the requests
# it had sent by then, and returns at once. A real wait would be cut off by
# the run's own limit of 20 seconds.
# No rate-limited answer was measured for this command: the two bodies
# below are made up, and the headers are those the rate-limited answers of
# check-governance_test.sh carry (`x-ratelimit-limit`, `-remaining`,
# `-used`, `-resource`, a reset) and `retry-after`. Each such answer is
# given once, in front of the base answer.
# Run 1, a read with the token (the repository's secrets) answered 403 with
# `x-ratelimit-remaining: 0` and a reset 40 seconds ahead: the line with
# that path and its seconds, `sleep` called once with the same seconds, the
# line there before `sleep` is called and the read sent again only after,
# the read sent twice and both times with the token, the three secrets ok,
# standard output as in the base state, so nothing of the wait in it, and
# the result 0. The clock's seconds are taken before and after the run, and
# the seconds must lie between what the two give.
# Run 2, a read without a token (the environments) answered 429 with
# `retry-after: 7`, while `x-ratelimit-remaining` is not 0: `sleep 12`, the
# read sent twice and never with a token, every line as in the base state.
# Run 3, a rate-limited answer that also carries
# `X-Accepted-GitHub-Permissions` (the page read, 403, the reset 90 seconds
# ahead): it is waited out like the others and the page's source is ok;
# no line says that GitHub asks for a permission.
# Run 4 holds what is not waited, and passes before this slice. A 403
# without `x-ratelimit-remaining: 0` and without `retry-after` is a refusal:
# the measured one of the keys read, which says 4895 remaining, gives its
# `not read` line as in case 35. And the status decides, not the header: the
# repository's answer on file, a 200, here saying `x-ratelimit-remaining: 0`
# as the last request inside a limit does, is taken as it is. `sleep` is
# never called, standard error says nothing of a wait, each read is sent
# once, and the result is 2.
mkdir -p "$SB/waits/bin"
cat > "$SB/waits/bin/sleep" <<SH
#!/bin/sh
# The stand-in for sleep: its arguments, a line for each call; what the run
# had on standard error and the requests it had sent by then; no waiting.
echo "\$*" >> "$SB/waits/calls"
cp "$SB/stderr" "$SB/waits/stderr-then"
cp "$LOG" "$SB/waits/requests-then"
SH
chmod +x "$SB/waits/bin/sleep"
run_waiting() { # [VAR=value ...]: one run with the stand-in sleep first on PATH; beside what run sets, BEFORE and AFTER are the clock's seconds around the run
  : > "$SB/waits/calls"; : > "$SB/waits/stderr-then"; : > "$SB/waits/requests-then"
  BEFORE=$(date -u +%s)
  run PATH="$SB/waits/bin:$PATH" "$@"
  AFTER=$(date -u +%s)
}
expect_no_wait() { # label: sleep was never called in the run
  [ ! -s "$SB/waits/calls" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted no call of sleep; its calls, the arguments of each on a line:" "$(cat "$SB/waits/calls")"
}
expect_one_wait() { # run path lo hi present|none: that read was waited out once and then counted: the one line on standard error with the path and its seconds, from lo to hi; sleep called once with the same; the line there before sleep was called and the read sent again only after; the read sent twice, with or without the token; standard output as the base run of this case printed it ($BASE_OUT); the result 0
  local run=$1 path=$2 lo=$3 hi=$4 before="preflight: $2: GitHub's rate limit is spent, waiting " after=" seconds for its reset" said calls sent
  said=${ERR#"$before"}; said=${said%"$after"}
  [ "$ERR" = "$before$said$after" ] && [[ "$said" =~ ^[0-9]+$ ]] && [ "$said" -ge "$lo" ] && [ "$said" -le "$hi" ] \
    && pass "$CASE: $run: standard error holds one line, the wait's, with the read's path as sent and its seconds" \
    || fail "$CASE: $run: standard error holds one line, the wait's, with the read's path as sent and its seconds" "wanted this line and no other, <n> a whole number from $lo to $hi:" "$before<n>$after" "standard error:" "${ERR:-(nothing)}"
  calls=$(cat "$SB/waits/calls")
  [[ "$calls" =~ ^[0-9]+$ ]] && [ "$calls" -ge "$lo" ] && [ "$calls" -le "$hi" ] \
    && pass "$CASE: $run: sleep called once, with one argument, those seconds" \
    || fail "$CASE: $run: sleep called once, with one argument, those seconds" "wanted one call with a whole number from $lo to $hi; its calls, the arguments of each on a line:" "${calls:-(no call)}"
  [ -n "$calls" ] && [ "$calls" = "$said" ] && pass "$CASE: $run: the line and sleep carry the same seconds" \
    || fail "$CASE: $run: the line and sleep carry the same seconds" "the line says: ${said:-(nothing)}" "sleep was called with: ${calls:-(no call)}"
  [ "$(grep -cF -- "$before" "$SB/waits/stderr-then")" -eq 1 ] && pass "$CASE: $run: the line stood on standard error before sleep was called" \
    || fail "$CASE: $run: the line stood on standard error before sleep was called" "standard error when sleep was called (nothing, too, where it never was):" "$(cat "$SB/waits/stderr-then")"
  sent=$(awk -v want="/${path%%\?*}" '{ p = $2; sub(/\?.*/, "", p); if (p == want) n++ } END { print n + 0 }' "$SB/waits/requests-then")
  [ "$sent" -eq 1 ] && pass "$CASE: $run: the read sent again only after sleep was called" \
    || fail "$CASE: $run: the read sent again only after sleep was called" "wanted one request to /$path by then, found $sent; the requests sent when sleep was called (none, too, where it never was):" "$(cat "$SB/waits/requests-then")"
  expect_read "$run: the read sent twice, both times $([ "$5" = present ] && echo "with the token" || echo "without a token")" "$path" "$5" 2
  [ "$OUT" = "$BASE_OUT" ] && pass "$CASE: $run: standard output as in the base state, nothing of the wait in it" \
    || fail "$CASE: $run: standard output as in the base state, nothing of the wait in it" "wanted:" "$BASE_OUT" "standard output:" "${OUT:-(nothing)}"
  expect_rc "$run: result 0" 0
}
begin "39 a rate limit on one of its own reads is waited out"
: > "$SB/waits/calls"
GOT=$(env PATH="$SB/waits/bin:$PATH" timeout 5 sleep 3600 2>&1; echo "rc=$?"; cat "$SB/waits/calls")
[ "$GOT" = "rc=0"$'\n'"3600" ] && pass "$CASE: the stand-in for sleep, first on PATH, notes its argument and returns at once" \
  || fail "$CASE: the stand-in for sleep, first on PATH, notes its argument and returns at once" "wanted the result 0 and one noted call, 3600; got:" "$GOT"
run_waiting
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_no_wait "the base state, which every run here is held against: sleep never called"
expect_went_on "the base state, which every run here is held against" 0
SPENT='{"message": "API rate limit exceeded for user ID 1.", "documentation_url": "https://docs.github.com/rest/overview/rate-limits-for-the-rest-api", "status": "403"}'
SLOWED='{"message": "You have exceeded a secondary rate limit. Please wait a few minutes before you try again.", "documentation_url": "https://docs.github.com/rest/overview/rate-limits-for-the-rest-api#about-secondary-rate-limits", "status": "429"}'
base
RUN="a read with the token, the limit spent"
RESET=$(( $(date -u +%s) + 40 ))
queue "$SECRETS" token 403 "$SPENT" 'content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 0' 'x-ratelimit-used: 5000' "x-ratelimit-reset: $RESET" 'x-ratelimit-resource: core'
run_waiting
expect_one_wait "$RUN" "$SECRETS?per_page=100" $(( RESET - AFTER + 5 )) $(( RESET - BEFORE + 5 )) present
expect_line "$RUN: the first secret is ok" "ok        secret DHI_USERNAME (renovate.yml, build.yml): GitHub holds it"
expect_line "$RUN: the second secret is ok" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it"
expect_line "$RUN: the third secret is ok" "ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it"
base
RUN="a read without a token, told to retry after 7 seconds"
queue repos/acme/cat/environments anon 429 "$SLOWED" 'content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 60' 'x-ratelimit-remaining: 41' 'retry-after: 7'
run_waiting
expect_one_wait "$RUN" "repos/acme/cat/environments?per_page=100" 12 12 none
base
RUN="a rate-limited answer that also names a permission"
RESET=$(( $(date -u +%s) + 90 ))
queue "$PAGES" token 403 "$SPENT" 'content-type: application/json; charset=utf-8' 'x-accepted-github-permissions: pages=read' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 0' 'x-ratelimit-used: 5000' "x-ratelimit-reset: $RESET" 'x-ratelimit-resource: core'
run_waiting
expect_one_wait "$RUN" "$PAGES" $(( RESET - AFTER + 5 )) $(( RESET - BEFORE + 5 )) present
expect_line "$RUN: the page's source is ok" "$PAGE_LINE"
expect_no_text "$RUN: no line says that GitHub asks for a permission" out 'asks for the permission'
base
RUN="what is not waited"
RESET=$(( $(date -u +%s) + 40 ))
variant keys.token.refused
answer repos/acme/cat anon 200 "$(jq -c '.body' "$DATA/repo.anon.json")" 'content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 60' 'x-ratelimit-remaining: 0' 'x-ratelimit-used: 60' "x-ratelimit-reset: $RESET" 'x-ratelimit-resource: core'
run_waiting
expect_no_wait "$RUN: sleep never called"
expect_no_text "$RUN: standard error says nothing of a wait" err 'rate limit'
expect_these_unread "$RUN" "deploy keys" "GitHub answered 403 and asks for the permission administration=read"
expect_read "$RUN: the refused read sent once, with the token" "repos/acme/cat/keys?per_page=100" present
expect_read "$RUN: the repository read sent once, without a token" "repos/acme/cat" none

# 40: a rate limit that cannot be waited out. A read is waited out at most
# twice, and only while the wait lies inside the bound, the whole seconds
# of DHC_GOVERNANCE_MAX_WAIT, 3900 where it is not set, the same bound
# check-governance.sh has for its reads. Where the limit cannot be waited
# out the lines that read serves are `not read` and name the cause:
#   GitHub's rate limit is spent, its reset <n> seconds away, beyond the bound of <bound> seconds
#   GitHub's rate limit is spent and the answer names no reset
#   GitHub's rate limit is still spent after two waits
#   GitHub's rate limit is spent and the wait for its reset failed (<why>)
# <n> is what the wait would have been, its 5 seconds included; a wait of
# exactly the bound is still made. The count of waits is each read's own.
# Where the wait fails, `sleep` ending with a status other than 0 or not to
# be run at all, the read is not sent again: <why> is `sleep ended with
# <status>` or the error's text. Nothing of a wait reaches standard output,
# and no run ends with a traceback.
# The stand-in for sleep of case 39 stands first on the PATH of every run,
# but for two: one has a stand-in in front that notes its call and ends
# with 3, and one has a PATH that holds every command of the suite's own
# PATH but `sleep`, links in one directory of the sandbox. The rate-limited
# answers are made up as in case 39, none was measured; all but one name
# their seconds in `retry-after`, so every number below is exact.
# Run 1, the wait lies beyond a small bound: the environments read told to
# retry after 7 seconds while the bound is 11. Its five lines name 12
# seconds and the bound; `sleep` is never called, standard error is empty,
# the read is sent once, the result is 2.
# Run 2 passes before this slice and holds where the bound lies: the same
# answer under a bound of 12 is waited out, 12 seconds.
# Run 3, the bound nobody set: the alerts read with a reset 5000 seconds
# ahead. The line names the seconds, which must lie between what the clock
# gives before and after the run, and the bound of 3900.
# Run 4, three answers that say the limit is spent and name no seconds:
# the keys read with no `x-ratelimit-reset`, the page read with a reset
# that is no number, a list of branches with a `retry-after` that is a
# date. No wait, each read sent once.
# Run 5, two waits: the secrets read spent twice, then answered. Two lines
# on standard error, `sleep` called twice, the read sent three times, every
# line as in the base state, result 0.
# Run 6, spent three times (the repository read): two waits, then its five
# lines say it is still spent; the read is sent three times and no fourth,
# though a fourth would have been answered.
# Run 7, the second spent answer lies beyond the bound (the keys read, the
# bound 30): one wait of 12 seconds, then the line names 65 seconds and the
# bound.
# Run 8, the count is each read's own: the secrets read and the alerts
# read are each spent twice, so the run has four waits, and every line is
# as in the base state.
# Run 9, `sleep` ends with 3 (the page read): the line says so, `sleep`
# was called once, the read is not sent again.
# Run 10, no `sleep` on the PATH (the alerts read): the line carries the
# error's text, which is Python's and is not pinned; no traceback, the read
# is not sent again. Two lines before it hold that this PATH has no `sleep`
# and that the base state runs on it as on any other.
mkdir -p "$SB/waits/failing" "$SB/waits/without"
cat > "$SB/waits/failing/sleep" <<SH
#!/bin/sh
# A stand-in for sleep that fails: its arguments noted, a line for each
# call, then the status 3.
echo "\$*" >> "$SB/waits/calls"
exit 3
SH
chmod +x "$SB/waits/failing/sleep"
IFS=: read -ra PATH_DIRS <<<"$PATH"
for (( I = ${#PATH_DIRS[@]} - 1; I >= 0; I-- )); do # the last directory first: a name found in several is the first directory's, as on the PATH itself
  [ -d "${PATH_DIRS[I]}" ] && [ -r "${PATH_DIRS[I]}" ] && [ -x "${PATH_DIRS[I]}" ] || continue # a directory that is absent or closed gives no command on the PATH either
  find "${PATH_DIRS[I]}/" -maxdepth 1 ! -type d ! -name sleep -exec ln -sf -t "$SB/waits/without" {} + || die "case 40: no PATH without sleep could be laid out"
done
expect_waits() { # run [path seconds]...: the waits of the run, in order: standard error holds the line of each and nothing else, and sleep was called once for each with its seconds; with none named, standard error is empty and sleep was never called
  local run=$1 lines="" calls="" got; shift
  while [ $# -gt 0 ]; do
    lines+="preflight: $1: GitHub's rate limit is spent, waiting $2 seconds for its reset"$'\n'; calls+="$2"$'\n'
    shift 2
  done
  lines=${lines%$'\n'}; calls=${calls%$'\n'}; got=$(cat "$SB/waits/calls")
  if [ -n "$lines" ]; then
    [ "$ERR" = "$lines" ] && pass "$CASE: $run: standard error holds the line of each wait, in order, and nothing else" \
      || fail "$CASE: $run: standard error holds the line of each wait, in order, and nothing else" "wanted:" "$lines" "standard error:" "${ERR:-(nothing)}"
    [ "$got" = "$calls" ] && pass "$CASE: $run: sleep called once for each wait, in order, with its seconds" \
      || fail "$CASE: $run: sleep called once for each wait, in order, with its seconds" "wanted these calls, the argument of each on a line:" "$calls" "its calls:" "${got:-(no call)}"
  else
    [ -z "$ERR" ] && pass "$CASE: $run: standard error is empty" || fail "$CASE: $run: standard error is empty" "standard error:" "$ERR"
    [ -z "$got" ] && pass "$CASE: $run: sleep never called" || fail "$CASE: $run: sleep never called" "its calls, the arguments of each on a line:" "$got"
  fi
}
expect_as_base() { # run: standard output is the base run's of this case ($BASE_OUT), so nothing of a wait is in it, and the result is 0
  [ "$OUT" = "$BASE_OUT" ] && pass "$CASE: $1: standard output as in the base state, nothing of a wait in it" \
    || fail "$CASE: $1: standard output as in the base state, nothing of a wait in it" "wanted:" "$BASE_OUT" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
  expect_rc "$1: result 0" 0
}
RETRY=('content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 60' 'x-ratelimit-remaining: 41') # a 429 that tells when to retry carries these and its retry-after
NONE_LEFT=('content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 0' 'x-ratelimit-used: 5000' 'x-ratelimit-resource: core') # a 403 with the limit spent carries these and its reset
begin "40 a rate limit that cannot be waited out"
run_waiting
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_waits "the base state, which every run here is held against"
expect_went_on "the base state, which every run here is held against" 0
RUN="the wait lies beyond a small bound"
BEYOND="GitHub's rate limit is spent, its reset 12 seconds away, beyond the bound of 11 seconds"
queue repos/acme/cat/environments anon 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
run_waiting DHC_GOVERNANCE_MAX_WAIT=11
expect_these_unread "$RUN" \
  "environment github-pages" "$BEYOND" "rules of environment github-pages" "$BEYOND" \
  "environment status-data" "$BEYOND" "rules of environment status-data" "$BEYOND" \
  "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "$BEYOND"
expect_waits "$RUN"
expect_read "$RUN: the read sent once" "repos/acme/cat/environments?per_page=100" none
base
RUN="a wait of exactly the bound"
queue repos/acme/cat/environments anon 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
run_waiting DHC_GOVERNANCE_MAX_WAIT=12
expect_one_wait "$RUN" "repos/acme/cat/environments?per_page=100" 12 12 none
base
RUN="the wait lies beyond the bound nobody set"
RESET=$(( $(date -u +%s) + 5000 ))
queue "$ALERTS" token 403 "$SPENT" "${NONE_LEFT[@]}" "x-ratelimit-reset: $RESET"
run_waiting env -u DHC_GOVERNANCE_MAX_WAIT
AWAY=$(sed -nE "s/^not read  Dependabot alerts \(Req 3\.14\): GitHub's rate limit is spent, its reset ([0-9]+) seconds away, beyond the bound of 3900 seconds\$/\1/p" <<<"$OUT" | head -1)
[ -n "$AWAY" ] && [ "$AWAY" -ge $(( RESET - AFTER + 5 )) ] && [ "$AWAY" -le $(( RESET - BEFORE + 5 )) ] \
  && pass "$CASE: $RUN: the line names the seconds the wait would have had, and the bound of 3900" \
  || fail "$CASE: $RUN: the line names the seconds the wait would have had, and the bound of 3900" "wanted a line that ends: GitHub's rate limit is spent, its reset <n> seconds away, beyond the bound of 3900 seconds" "with <n> from $(( RESET - AFTER + 5 )) to $(( RESET - BEFORE + 5 )), found: ${AWAY:-(no such line)}" "standard output:" "${OUT:-(nothing)}"
expect_these_unread "$RUN" "Dependabot alerts" "GitHub's rate limit is spent, its reset ${AWAY:-<n>} seconds away, beyond the bound of 3900 seconds"
expect_waits "$RUN"
expect_read "$RUN: the read sent once" "$ALERTS" present
base
RUN="spent answers that name no seconds"
NO_RESET="GitHub's rate limit is spent and the answer names no reset"
queue repos/acme/cat/keys token 403 "$SPENT" "${NONE_LEFT[@]}"
queue "$PAGES" token 403 "$SPENT" "${NONE_LEFT[@]}" 'x-ratelimit-reset: soon'
queue "$STATUS_BRANCHES" anon 429 "$SLOWED" "${RETRY[@]}" 'retry-after: Wed, 21 Oct 2026 07:28:00 GMT'
run_waiting
expect_these_unread "$RUN" \
  "rules of environment status-data" "$NO_RESET" "deploy keys" "$NO_RESET" "the page's source" "$NO_RESET"
expect_waits "$RUN"
expect_read "$RUN: the keys read, which names no reset, sent once" "repos/acme/cat/keys?per_page=100" present
expect_read "$RUN: the page read, whose reset is no number, sent once" "$PAGES" present
expect_read "$RUN: the list of branches, told to retry at a date, sent once" "$STATUS_BRANCHES?per_page=100" none
base
RUN="two waits"
queue "$SECRETS" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
queue "$SECRETS" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 3'
run_waiting
expect_waits "$RUN" "$SECRETS?per_page=100" 12 "$SECRETS?per_page=100" 8
expect_read "$RUN: the read sent three times, each time with the token" "$SECRETS?per_page=100" present 3
expect_as_base "$RUN"
base
RUN="spent three times"
STILL="GitHub's rate limit is still spent after two waits"
queue repos/acme/cat anon 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
queue repos/acme/cat anon 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 3'
queue repos/acme/cat anon 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 2'
run_waiting
expect_these_unread "$RUN" \
  "rules of environment github-pages" "$STILL" "rules of environment status-data" "$STILL" \
  "public" "$STILL" "issues" "$STILL" "the page's source" "$STILL"
expect_waits "$RUN" repos/acme/cat 12 repos/acme/cat 8
expect_read "$RUN: the read sent three times and no fourth" "repos/acme/cat" none 3
base
RUN="the second spent answer lies beyond the bound"
queue repos/acme/cat/keys token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
queue repos/acme/cat/keys token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 60'
run_waiting DHC_GOVERNANCE_MAX_WAIT=30
expect_these_unread "$RUN" "deploy keys" "GitHub's rate limit is spent, its reset 65 seconds away, beyond the bound of 30 seconds"
expect_waits "$RUN" "repos/acme/cat/keys?per_page=100" 12
expect_read "$RUN: the read sent twice and no third time" "repos/acme/cat/keys?per_page=100" present 2
base
RUN="two reads, each spent twice"
queue "$SECRETS" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
queue "$SECRETS" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 3'
queue "$ALERTS" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 2'
queue "$ALERTS" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 1'
run_waiting
expect_waits "$RUN" "$SECRETS?per_page=100" 12 "$SECRETS?per_page=100" 8 "$ALERTS" 7 "$ALERTS" 6
expect_read "$RUN: the first read sent three times" "$SECRETS?per_page=100" present 3
expect_read "$RUN: the other read sent three times" "$ALERTS" present 3
expect_as_base "$RUN"
base
RUN="sleep ends with 3"
queue "$PAGES" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
run_waiting PATH="$SB/waits/failing:$PATH"
expect_these_unread "$RUN" "the page's source" "GitHub's rate limit is spent and the wait for its reset failed (sleep ended with 3)"
GOT=$(cat "$SB/waits/calls")
[ "$GOT" = 12 ] && pass "$CASE: $RUN: sleep was called once, with its seconds" \
  || fail "$CASE: $RUN: sleep was called once, with its seconds" "wanted one call, 12; its calls, the arguments of each on a line:" "${GOT:-(no call)}"
expect_read "$RUN: the read not sent again" "$PAGES" present
base
RUN="no sleep on the PATH"
GOT=$(ls -ld "$SB/waits/without/sleep" 2>/dev/null)
[ -z "$GOT" ] && pass "$CASE: $RUN: the PATH laid out for it holds no sleep" \
  || fail "$CASE: $RUN: the PATH laid out for it holds no sleep" "found in its one directory:" "$GOT"
run_waiting PATH="$SB/waits/without"
expect_as_base "$RUN: the base state on that PATH"
base
WAIT_FAILED="^not read  Dependabot alerts \(Req 3\.14\): (GitHub's rate limit is spent and the wait for its reset failed \(.+\))\$"
queue "$ALERTS" token 429 "$SLOWED" "${RETRY[@]}" 'retry-after: 7'
run_waiting PATH="$SB/waits/without"
expect_line_like "$RUN: the line says that the wait failed, with the error's text in parentheses" "$WAIT_FAILED"
FAILED=$(sed -nE "s/$WAIT_FAILED/\1/p" <<<"$OUT" | head -1) # that reason as the run printed it
expect_these_unread "$RUN" "Dependabot alerts" "${FAILED:-(the run printed no such reason)}"
expect_read "$RUN: the read not sent again" "$ALERTS" present

# 41: the governance script gives no usable answer. Reporting and the
# committed rulesets are that script's to read, and the command takes them
# from the record it writes. Where the record does not say what a line
# needs, the line is `not read` for one of two reasons, and never left out:
#   scripts/check-governance.sh could not read it without a token; run it for the cause
#   scripts/check-governance.sh left no record that can be read; run it for the cause
# The first stands on the one line whose part of a readable record says
# that the script did not read it: reporting whose `enabled` is null, a
# committed file whose name has no entry (the script could not read the
# list of rulesets), and an entry that is not ok, has a `live_id` and names
# no difference (the script could not read that ruleset's detail). The
# second stands on reporting and on every committed ruleset together where
# there is no record, where the record is no JSON, and where it has another
# shape than the script writes; then no line is printed for a ruleset
# without a committed file either. The line of a ruleset's bypass list goes
# with the ruleset's own: that list is read by the id the record names, so
# where the ruleset's line is not read its bypass list's line is not read
# either and carries the same reason (case 81). Every other line is as ever,
# each thing keeps its one line in the base state's order, the closing line
# is last with its tally, the result is 2, and no run ends in a traceback.
# The script's lines that start with `::warning::` (it prints one before it
# waits out a rate limit of its own) are written to the command's standard
# error as they come, while the script still runs; its other lines, on
# either of its streams, are printed nowhere.
# Runs 1 and 2 are the real script against reads that fail, a made-up 500
# as in case 38. Run 1: its reporting read and its read of the list; the
# record is then as the script begins it, `enabled` null and no entry. Run
# 2: the detail of one ruleset; that ruleset's line alone is not read.
# From run 3 on a copy of the command stands beside a stand-in
# check-governance.sh, as in case 17, which sends nothing and does what the
# run lays out for it. Every record it writes is made up: the record the
# real script wrote for the base state (the footing's), changed as the run
# says. One line first holds that this copy, given that record unchanged,
# prints the base state.
# Run 3, a record with an entry for one committed file and none for the
# other: the other's line alone is not read, for the first reason.
# Runs 4 to 6, no record that is JSON: the script ends with 1 and writes
# none; the script cannot be run (it is not executable); the record is the
# base state's cut off after 40 bytes.
# Runs 7 to 10, a record of another shape, each also naming a ruleset
# without a committed file, which gets no line: no `reporting` part;
# `reporting.enabled` the text "yes"; `rulesets` an object, its entries by
# name; one entry ok with a `live_id` that is null, which is none of the
# states the script writes.
# Run 11, the script's own lines. The stand-in prints an `::error::` line
# that holds `::warning::` in its middle and then a `::warning::` line, as
# the real script words it, on its standard output, and one line on its
# standard error. Then it waits, five seconds at most, until the command's
# standard error holds the `::warning::` line, notes whether it came, and
# only then writes a full record. The command's standard error is that one
# line and nothing else, it stood there before the record was written, and
# standard output is the base state's, result 0.
BY_SCRIPT="scripts/check-governance.sh could not read it without a token; run it for the cause"
NO_RECORD="scripts/check-governance.sh left no record that can be read; run it for the cause"
GOVERNED="$SB/governed"
mkdir -p "$GOVERNED"
cp "$PREFLIGHT" "$HERE/release-policy.sh" "$GOVERNED/" || die "case 41: the copy of the command could not be laid out"
cat > "$GOVERNED/check-governance.sh" <<SH
#!/usr/bin/env bash
# The stand-in of case 41. It sends nothing and does what the run laid out
# beside it, in this order: the lines of the file says to standard output,
# those of the file complains to standard error; where there is a file
# awaits, it waits up to five seconds until the command's standard error
# holds that file's line and notes in the file awaited whether it came;
# then the file record, where there is one, is copied to where the third
# argument says; it ends with the status in the file ends, else with 0.
cd "$GOVERNED" || exit 9
[ ! -f says ] || cat says
[ ! -f complains ] || cat complains >&2
if [ -f awaits ]; then
  echo "it did not come" > awaited
  for _ in \$(seq 50); do
    if grep -qxF -f awaits "$SB/stderr"; then echo "it came" > awaited; break; fi
    sleep 0.1
  done
fi
[ ! -f record ] || cp record "\$3"
[ ! -f ends ] || exit "\$(cat ends)"
SH
governed() { # [jq filter | -]: the base state again, and the run that follows is the copy's beside the stand-in, laid out anew: it can be run, has nothing to say, and writes the base state's record changed by the filter; with `-` it writes none
  base
  rm -f "$GOVERNED/says" "$GOVERNED/complains" "$GOVERNED/awaits" "$GOVERNED/awaited" "$GOVERNED/record" "$GOVERNED/ends"
  chmod +x "$GOVERNED/check-governance.sh"
  [ "${1:-.}" = - ] || jq "${1:-.}" "$SB/governance.json" > "$GOVERNED/record" || die "case 41: the record could not be laid out"
  CMD="$GOVERNED/preflight.sh"
}
expect_no_record() { # run: reporting and both committed rulesets, each with its bypass list, are not read because no record can be read; every other line and the run's end as expect_these_unread holds them
  expect_these_unread "$1" "private vulnerability reporting" "$NO_RECORD" "ruleset main_sec" "$NO_RECORD" "bypass list of ruleset main_sec" "$NO_RECORD" \
    "ruleset status-data-writer" "$NO_RECORD" "bypass list of ruleset status-data-writer" "$NO_RECORD"
}
begin "41 the governance script gives no usable answer"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which every run here is held against" 0
RUN="the script's reads of reporting and of the list fail"
answer "$REPORTING" anon 500 '{"message": "Server Error"}'
answer "$RULESETS" anon 500 '{"message": "Server Error"}'
run
expect_these_unread "$RUN" "private vulnerability reporting" "$BY_SCRIPT" "ruleset main_sec" "$BY_SCRIPT" "bypass list of ruleset main_sec" "$BY_SCRIPT" \
  "ruleset status-data-writer" "$BY_SCRIPT" "bypass list of ruleset status-data-writer" "$BY_SCRIPT"
base
RUN="the script's read of one ruleset's detail fails"
answer "$MAIN_SEC_DETAIL" anon 500 '{"message": "Server Error"}'
run
expect_these_unread "$RUN" "ruleset main_sec" "$BY_SCRIPT" "bypass list of ruleset main_sec" "$BY_SCRIPT"
governed
run
[ "$OUT" = "$BASE_OUT" ] && [ "$RC" -eq 0 ] \
  && pass "$CASE: a copy beside the stand-in script, which writes the base state's record: standard output as in the base state, result 0" \
  || fail "$CASE: a copy beside the stand-in script, which writes the base state's record: standard output as in the base state, result 0" "result: $RC" "wanted:" "$BASE_OUT" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
RUN="a record with no entry for one committed file"
governed '.rulesets |= map(select(.name != "status-data-writer"))'
run
expect_these_unread "$RUN" "ruleset status-data-writer" "$BY_SCRIPT" "bypass list of ruleset status-data-writer" "$BY_SCRIPT"
RUN="the script ends without a record"
governed -
echo 1 > "$GOVERNED/ends"
run
expect_no_record "$RUN"
RUN="the script cannot be run"
governed -
chmod -x "$GOVERNED/check-governance.sh"
run
expect_no_record "$RUN"
RUN="a record that is no JSON"
governed -
head -c 40 "$SB/governance.json" > "$GOVERNED/record"
run
expect_no_record "$RUN"
LIVE_ONLY='.live_only = [{"name": "old", "id": 19534405}]' # a ruleset without a committed file, in every record of another shape
RUN="a record without its reporting part"
governed "$LIVE_ONLY | del(.reporting)"
run
expect_no_record "$RUN"
expect_no_line "$RUN: no line for the ruleset without a committed file" "ruleset old"
RUN="a record whose reporting part says neither on nor off"
governed "$LIVE_ONLY | .reporting.enabled = \"yes\""
run
expect_no_record "$RUN"
expect_no_line "$RUN: no line for the ruleset without a committed file" "ruleset old"
RUN="a record whose rulesets are no list"
governed "$LIVE_ONLY | .rulesets |= (map({key: .name, value: .}) | from_entries)"
run
expect_no_record "$RUN"
expect_no_line "$RUN: no line for the ruleset without a committed file" "ruleset old"
RUN="a record with an entry in none of the states the script writes"
governed "$LIVE_ONLY | (.rulesets[] | select(.name == \"main_sec\") | .live_id) = null"
run
expect_no_record "$RUN"
expect_no_line "$RUN: no line for the ruleset without a committed file" "ruleset old"
RUN="the script's own lines"
WARNING="::warning::governance: $REPORTING: GitHub's anonymous rate limit is spent, waiting 12 seconds for its reset (Req 9.9)"
governed ".rate_limit_waits = [{\"path\": \"$REPORTING\", \"seconds\": 12}]"
printf '%s\n' "::error::private vulnerability reporting: made up for case 41, with ::warning:: in its middle" "$WARNING" > "$GOVERNED/says"
echo "check-governance.sh: made up for case 41, on its standard error" > "$GOVERNED/complains"
echo "$WARNING" > "$GOVERNED/awaits"
run
[ "$ERR" = "$WARNING" ] && pass "$CASE: $RUN: standard error holds its ::warning:: line and nothing else" \
  || fail "$CASE: $RUN: standard error holds its ::warning:: line and nothing else" "wanted:" "$WARNING" "standard error:" "${ERR:-(nothing)}"
GOT=$(cat "$GOVERNED/awaited" 2>/dev/null)
[ "$GOT" = "it came" ] && pass "$CASE: $RUN: that line stood on standard error while the script still ran, before it wrote its record" \
  || fail "$CASE: $RUN: that line stood on standard error while the script still ran, before it wrote its record" "the stand-in waited for it up to five seconds and noted: ${GOT:-(nothing, it was not run)}"
[ "$OUT" = "$BASE_OUT" ] && pass "$CASE: $RUN: standard output as in the base state, none of the script's lines in it" \
  || fail "$CASE: $RUN: standard output as in the base state, none of the script's lines in it" "wanted:" "$BASE_OUT" "standard output:" "${OUT:-(nothing)}"
expect_rc "$RUN: result 0" 0

# 55: two committed files that hold the same ruleset name. check-governance.sh
# keeps its committed files by name, taking them in the order of the file
# names, so of several files with one name it compares the last, and its
# record has one entry for them all. The record does not say which file
# that entry speaks of, and of the others it says nothing. So the line of
# each of these files is `not read`, whatever the entry says, and names the
# other file by its path under the root (one line, wrapped here):
#   not read  ruleset main_sec (.github/rulesets/branch-rules.json; Req 9.8,
#             register row M15): .github/rulesets/main_sec.json holds the
#             same name, and the governance check compares one file for
#             each name
# With three files of one name each line names the two others, in the order
# of the file names, as `<path> and <path> hold the same name, and ...`.
# The lines stand in the order of the file names, where the one line stood;
# none calls the ruleset ok or missing; every other line is as in the base
# state; the result is 2. All three runs are the real script against the
# stand-in for GitHub, as in cases 18 to 22; the further files are the
# sandbox's own, and no answer is new.
# Run 1: branch-rules.json holds the name main_sec too and asks for two
# approving reviews. GitHub holds the ruleset as main_sec.json says, the
# last of the two, so the script's entry is ok, and nobody compared
# branch-rules.json, which GitHub does not hold as committed.
# Run 2: old-writer.json and spare-writer.json are copies of
# status-data-writer.json, three files with one name. The deploy keys line,
# which names the rulesets that let a deploy key through, still names this
# one once.
# Run 3: branch-rules.json is a copy of main_sec.json, and GitHub asks for
# no approving review, the difference of case 20, in the file the script
# compares. It does not come through: both lines stay not read, with this
# reason, and the result stays 2.
# Each of these files has the line of its bypass list directly after its own
# (case 81). The record names one live ruleset for the name and does not say
# which file it speaks of, so that line is not read either and carries the
# reason of the file's own line; no line calls the bypass list ok or
# missing. A further file is two lines more, its own and its bypass list's.
SAME_NAME="the same name, and the governance check compares one file for each name"
expect_same_name() { # run name further: what every run of case 55 holds beside its own lines: no line calls that ruleset or its bypass list ok or missing; every line of the base run ($BASE_OUT) but that ruleset's two stands in the output, once; the output has the base run's lines ($BASE_LINES) and two more for each further file; and the run went on to its end with the result 2
  local run=$1 lost="" line
  expect_no_line "$run: no line calls that ruleset ok" "ruleset $2" ok
  expect_no_line "$run: no line calls it missing" "ruleset $2" missing
  expect_no_line "$run: no line calls its bypass list ok" "bypass list of ruleset $2" ok
  expect_no_line "$run: no line calls its bypass list missing" "bypass list of ruleset $2" missing
  while IFS= read -r line; do
    case "$(things_of <<<"$line")" in "ruleset $2"|"bypass list of ruleset $2") continue ;; esac
    [ "$(grep -cxF -- "$line" <<<"$OUT")" -eq 1 ] || lost+="$line"$'\n'
  done < <(grep -v '^preflight: ' <<<"$BASE_OUT")
  [ -z "$lost" ] && pass "$CASE: $run: every other line as in the base state" \
    || fail "$CASE: $run: every other line as in the base state" "wanted each of these lines, once:" "${lost%$'\n'}" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
  [ "$(wc -l < "$SB/stdout")" -eq $(( BASE_LINES + 2 * $3 )) ] && pass "$CASE: $run: as many lines as the base state and two more for each further file" \
    || fail "$CASE: $run: as many lines as the base state and two more for each further file" "wanted $BASE_LINES line(s) and $(( 2 * $3 )) more, found $(wc -l < "$SB/stdout"):" "${OUT:-(nothing)}"
  expect_went_on "$run" 2
}
begin "55 two committed files with one ruleset name"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which every run here is held against" 0
RUN="a second file with the name of the first"
BRANCH_RULES="not read  ruleset main_sec (.github/rulesets/branch-rules.json; Req 9.8, register row M15): .github/rulesets/main_sec.json holds $SAME_NAME"
MAIN_SEC_TWICE="not read  ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): .github/rulesets/branch-rules.json holds $SAME_NAME"
jq --indent 1 '(.rules[] | select(.type == "pull_request")).parameters.required_approving_review_count = 2' "$ROOT/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/branch-rules.json" \
  || die "case 55: the second file could not be laid out"
run
expect_line "$RUN: the file nobody compared is not read and names the other file" "$BRANCH_RULES"
expect_line "$RUN: the file that was compared is not read either and names the first" "$MAIN_SEC_TWICE"
BRANCH_RULES_BYPASS="not read  bypass list of ruleset main_sec (.github/rulesets/branch-rules.json; Req 9.8, register row M15): .github/rulesets/main_sec.json holds $SAME_NAME"
MAIN_SEC_TWICE_BYPASS="not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): .github/rulesets/branch-rules.json holds $SAME_NAME"
expect_after "$RUN: the first of the two lines stands directly after the reporting line" "$REPORTING_LINE" "$BRANCH_RULES"
expect_after "$RUN: its bypass list follows directly, not read for the reason of the file's own line" "$BRANCH_RULES" "$BRANCH_RULES_BYPASS"
expect_after "$RUN: the other file's line follows directly, in the order of the file names" "$BRANCH_RULES_BYPASS" "$MAIN_SEC_TWICE"
expect_after "$RUN: its bypass list follows directly, not read for the reason of that file's own line" "$MAIN_SEC_TWICE" "$MAIN_SEC_TWICE_BYPASS"
expect_after "$RUN: the next ruleset's line, still ok, follows directly" "$MAIN_SEC_TWICE_BYPASS" "$WRITER_LINE"
expect_same_name "$RUN" main_sec 1
base
RUN="three files with one name"
OLD_WRITER="not read  ruleset status-data-writer (.github/rulesets/old-writer.json; Req 9.8, register row M15): .github/rulesets/spare-writer.json and .github/rulesets/status-data-writer.json hold $SAME_NAME"
SPARE_WRITER="not read  ruleset status-data-writer (.github/rulesets/spare-writer.json; Req 9.8, register row M15): .github/rulesets/old-writer.json and .github/rulesets/status-data-writer.json hold $SAME_NAME"
WRITER_THRICE="not read  ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): .github/rulesets/old-writer.json and .github/rulesets/spare-writer.json hold $SAME_NAME"
cp "$ROOT/.github/rulesets/status-data-writer.json" "$ROOT/.github/rulesets/old-writer.json" && cp "$ROOT/.github/rulesets/status-data-writer.json" "$ROOT/.github/rulesets/spare-writer.json" \
  || die "case 55: the two further files could not be laid out"
run
expect_line "$RUN: the first file's line names the two others, joined with and" "$OLD_WRITER"
expect_line "$RUN: the second file's line names the two others" "$SPARE_WRITER"
expect_line "$RUN: the third file's line names the two others" "$WRITER_THRICE"
OLD_WRITER_BYPASS="not read  bypass list of ruleset status-data-writer (.github/rulesets/old-writer.json; Req 9.8, register row M15): .github/rulesets/spare-writer.json and .github/rulesets/status-data-writer.json hold $SAME_NAME"
SPARE_WRITER_BYPASS="not read  bypass list of ruleset status-data-writer (.github/rulesets/spare-writer.json; Req 9.8, register row M15): .github/rulesets/old-writer.json and .github/rulesets/status-data-writer.json hold $SAME_NAME"
expect_after "$RUN: the first of the three lines stands directly after the bypass list of the ruleset before them" "$MAIN_SEC_BYPASS_LINE" "$OLD_WRITER"
expect_after "$RUN: the second follows the first one's bypass list directly, in the order of the file names" "$OLD_WRITER_BYPASS" "$SPARE_WRITER"
expect_after "$RUN: the third follows the second one's bypass list directly" "$SPARE_WRITER_BYPASS" "$WRITER_THRICE"
expect_line "$RUN: the deploy keys line names that ruleset once" "$KEYS_LINE"
expect_same_name "$RUN" status-data-writer 2
base
RUN="a difference in the file that is compared"
cp "$ROOT/.github/rulesets/main_sec.json" "$ROOT/.github/rulesets/branch-rules.json" || die "case 55: the second file could not be laid out"
edit_answer "$MAIN_SEC_DETAIL" anon '(.rules[] | select(.type == "pull_request")).parameters.required_approving_review_count = 0'
run
expect_line "$RUN: the first file's line is not read, with the same reason" "$BRANCH_RULES"
expect_line "$RUN: so is the line of the file that is compared" "$MAIN_SEC_TWICE"
expect_same_name "$RUN" main_sec 1

# 43: the guard. The command changes nothing on GitHub, so every request it
# sends is a GET. No case above could tell: the stand-in answers another
# method with 405 and a command that sent one would print what it prints
# anyway. So `run` itself objects. After every run, a request in the
# stand-in's log whose method is not GET fails the case the run stands in,
# with the request as logged. `run_waiting` and the runs of a copy beside a
# stand-in script go through `run`, so the check holds for them too.
# This case holds that the check is there and what it says. It calls `run`
# inside a command substitution: what `run` objects is then caught as text
# and counts for nothing in the suite, and the case judges that text. The
# runs are copies of the command, each doctored by one line after its
# first: a curl that sends one request more to the stand-in, with the token
# and the three headers every request owes, to an address a command that
# writes would use (all made up). The copies stand beside the stand-in
# check-governance.sh of case 17, which sends nothing.
#   POST    repos/acme/cat/issues                      file an issue
#   PUT     repos/acme/cat/actions/secrets/DHI_TOKEN   set a secret
#   PATCH   repos/acme/cat                             change the repository
#   DELETE  repos/acme/cat/keys/1                      delete a deploy key
#   HEAD    repos/acme/cat                             no write, and no GET
# For each of them `run` objects once, in this case's name, and names the
# request as logged, its method and its path; `run_waiting` does the same.
# On the copy that is not doctored, the base state, `run` says nothing,
# though the stand-in logged its requests. And a copy whose one request
# more is a GET without the X-GitHub-Api-Version header: `run` objected to
# such a request before this case, and still does.
doctored() { # method path [no-version]: CMD is from here on a copy of the command, beside the stand-in script of case 17, that sends one request more: that method to that path of the stand-in, with the token and the three headers every request owes, or without the version header
  local how version="-H 'X-GitHub-Api-Version: 2022-11-28'" file="$SB/beside/doctored-$1${3:+-$3}.sh"
  case "$1" in GET) how="" ;; HEAD) how="-I" ;; *) how="-X $1" ;; esac
  [ -z "${3:-}" ] || version=""
  { sed -n '1p' "$PREFLIGHT"
    printf '%s\n' "curl -s -o /dev/null --max-time 10 $how -H 'Accept: application/vnd.github+json' $version -H 'User-Agent: dhc-pipeline doctored' -H \"Authorization: Bearer \$GH_TOKEN\" '$API/$2' || true"
    sed '1d' "$PREFLIGHT"; } > "$file" && chmod +x "$file" || die "case 43: the doctored copy could not be laid out"
  CMD=$file
}
expect_objection() { # label request [runner]: run (or that runner), called so that what it objects is caught and does not count, objects once to the run of the copy CMD names: one FAIL line in this case's name and under it that request as logged, and nothing else
  local said; said=$("${3:-run}")
  [ "$(wc -l <<<"$said")" -eq 2 ] && [[ "$(sed -n '1p' <<<"$said")" == "FAIL $CASE: "* ]] && [ "$(sed -n '2p' <<<"$said")" = "    $2" ] \
    && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted ${3:-run} to say two lines, one that begins 'FAIL $CASE: ' and under it, behind four spaces:" "$2" "it said:" "${said:-(nothing)}" "the requests of that run:" "$(logged)"
}
begin "43 the guard: a request that is no read fails the case"
CMD="$SB/beside/preflight.sh"
SAID=$(run)
[ -z "$SAID" ] && [ -s "$LOG" ] && ! grep -qv '^GET ' "$LOG" \
  && pass "$CASE: the copy that is not doctored, the base state: run says nothing, and every request the stand-in logged is a GET" \
  || fail "$CASE: the copy that is not doctored, the base state: run says nothing, and every request the stand-in logged is a GET" "run said:" "${SAID:-(nothing)}" "the requests of that run:" "$(logged)"
doctored POST repos/acme/cat/issues
expect_objection "a copy that also sends a POST: run objects and names the request" "POST /repos/acme/cat/issues auth=present"
expect_objection "the same copy through run_waiting: it objects too" "POST /repos/acme/cat/issues auth=present" run_waiting
doctored PUT repos/acme/cat/actions/secrets/DHI_TOKEN
expect_objection "a copy that also sends a PUT: run objects and names the request" "PUT /repos/acme/cat/actions/secrets/DHI_TOKEN auth=present"
doctored PATCH repos/acme/cat
expect_objection "a copy that also sends a PATCH: run objects and names the request" "PATCH /repos/acme/cat auth=present"
doctored DELETE repos/acme/cat/keys/1
expect_objection "a copy that also sends a DELETE: run objects and names the request" "DELETE /repos/acme/cat/keys/1 auth=present"
doctored HEAD repos/acme/cat
expect_objection "a copy that also sends a HEAD: run objects and names the request" "HEAD /repos/acme/cat auth=present"
doctored GET repos/acme/cat/issues no-version
expect_objection "a copy that also sends a GET without the version header: run objects, as it did before this case" "GET /repos/acme/cat/issues auth=present headers=bad"

# 44: no redirect is followed. An answer 301, 302, 303, 307 or 308 names
# another address in its Location header. The command does not go there: a
# request that followed would carry what the first carried, the token too,
# to an address the answer picked. Such an answer is a failed read, and the
# lines the read serves say so, with the status as answered and nothing of
# the body's message behind it:
#   not read  secret DHI_TOKEN (renovate.yml, build.yml): GitHub answered 301 and no redirect is followed
# The status decides before the permission header, as everywhere. Each read
# is sent once, nothing is sent to the address named, with or without a
# token, and each thing keeps its one line; the result is 2.
# The address named is in every run on 127.0.0.1: another path of the
# stand-in, whose log shows a request to it, or another port, where a
# second listener of this case's own notes what reaches it. That listener
# is the stand-in's program once more, with a directory of answers and a
# log of its own; it is started here and ended with the case. All answers
# are made up: no redirect was measured. The body is the kind GitHub sends
# with one, a message and the address.
# Run 1: the secrets read, with the token, moved for good (301) to another
# path of the stand-in, where the secrets are on file: a command that
# follows prints them as held and says nothing of the detour.
# Run 2: the same read moved to the second listener, which holds the
# secrets too. Nothing reaches it.
# Run 3: the five reads with the token, each with another status, each
# pointing to the second listener: the secrets 302, the environment's
# secrets 307, the page 308, Dependabot alerts 301, whose awaited answers
# are 204 and 404 and which is not read here, neither on nor off, and the
# deploy keys 303 with the header x-accepted-github-permissions beside it:
# the line carries the redirect's words, not the permission's.
# Run 4: the two reads without a token, the repository and the environments,
# moved for good to other paths of the stand-in that hold their answers;
# the environments' Location names a path and no host. The eight lines that
# hang on them are not read, and nothing is sent to either address.
NOT_FOLLOWED="and no redirect is followed"
moved() { # path anon|token status address ["Header: value" ...]: from here on that read is answered with that redirect status and a Location that names the address; the body, made up, is GitHub's kind for a redirect
  local path=$1 cred=$2 status=$3 to=$4 word; shift 4
  case "$status" in 301) word="Moved Permanently" ;; 302) word="Found" ;; 303) word="See Other" ;; 307) word="Temporary Redirect" ;; *) word="Permanent Redirect" ;; esac
  answer "$path" "$cred" "$status" "$(jq -cn --arg word "$word" --arg to "$to" '{message: $word, url: $to, documentation_url: "https://docs.github.com/rest/guides/best-practices-for-using-the-rest-api#follow-redirects"}')" \
    "Location: $to" 'content-type: application/json; charset=utf-8' "$@"
}
expect_nothing_elsewhere() { # label: the second listener noted no request since its log was last emptied
  [ ! -s "$SB/elsewhere/log" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "the second listener noted, a line for each request, auth=present where the token came along:" "$(cat "$SB/elsewhere/log")"
}
begin "44 no redirect is followed"
mkdir -p "$SB/elsewhere/github"
: > "$SB/elsewhere/log"
python3 "$SB/server.py" "$SB/elsewhere/github" "$SB/elsewhere/log" "$SB/elsewhere/port" "$TOKEN" >"$SB/elsewhere/server.log" 2>&1 &
ELSEWHERE=$!
trap 'kill "$SERVER" "$ELSEWHERE" 2>/dev/null; rm -rf "$SB"' EXIT
for _ in $(seq 50); do [ -s "$SB/elsewhere/port" ] && break; sleep 0.1; done
[ -s "$SB/elsewhere/port" ] || die "case 44: the second listener did not start: $(cat "$SB/elsewhere/server.log")"
OTHER="http://127.0.0.1:$(cat "$SB/elsewhere/port")"
curl -s -o /dev/null --max-time 10 "$OTHER/probe"
GOT=$(cat "$SB/elsewhere/log")
[ "$GOT" = "GET /probe auth=none headers=bad" ] && [ "$OTHER" != "$API" ] \
  && pass "$CASE: footing: a second listener, on another port of 127.0.0.1, notes what reaches it" \
  || fail "$CASE: footing: a second listener, on another port of 127.0.0.1, notes what reaches it" "the stand-in: $API, the second listener: $OTHER" "wanted it to note one request, GET /probe auth=none headers=bad; it noted:" "${GOT:-(nothing)}"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which every run here is held against" 0
RUN="a read with the token moved to another path"
answer repositories/1296269/actions/secrets token 200 "$(jq -c '.body' "$DATA/secrets.token.json")"
moved "$SECRETS" token 301 "$API/repositories/1296269/actions/secrets?per_page=100"
run
expect_these_unread "$RUN" "secret DHI_USERNAME" "GitHub answered 301 $NOT_FOLLOWED" "secret DHI_TOKEN" "GitHub answered 301 $NOT_FOLLOWED" "secret RENOVATE_TOKEN" "GitHub answered 301 $NOT_FOLLOWED"
expect_no_read "$RUN: no request to the address the answer names, with or without the token" "repositories/1296269/actions/secrets"
expect_read "$RUN: the read sent once, with the token" "$SECRETS?per_page=100" present
base
RUN="a read with the token moved to another port"
write_answer "$SB/elsewhere/github/$(key repositories/1296269/actions/secrets).token.json" repositories/1296269/actions/secrets 200 "$(jq -c '.body' "$DATA/secrets.token.json")"
moved "$SECRETS" token 301 "$OTHER/repositories/1296269/actions/secrets?per_page=100"
: > "$SB/elsewhere/log"
run
expect_these_unread "$RUN" "secret DHI_USERNAME" "GitHub answered 301 $NOT_FOLLOWED" "secret DHI_TOKEN" "GitHub answered 301 $NOT_FOLLOWED" "secret RENOVATE_TOKEN" "GitHub answered 301 $NOT_FOLLOWED"
expect_nothing_elsewhere "$RUN: nothing reaches the address the answer names"
expect_read "$RUN: the read sent once, with the token" "$SECRETS?per_page=100" present
base
RUN="each redirect status, on the five reads with the token"
moved "$SECRETS" token 302 "$OTHER/repositories/1296269/actions/secrets?per_page=100"
moved "$STATUS_SECRETS" token 307 "$OTHER/repositories/1296269/environments/status-data/secrets?per_page=100"
moved repos/acme/cat/keys token 303 "$OTHER/repositories/1296269/keys?per_page=100" 'x-accepted-github-permissions: administration=read'
moved "$PAGES" token 308 "$OTHER/repositories/1296269/pages"
moved "$ALERTS" token 301 "$OTHER/repositories/1296269/vulnerability-alerts"
: > "$SB/elsewhere/log"
run
expect_these_unread "$RUN" \
  "secret DHI_USERNAME" "GitHub answered 302 $NOT_FOLLOWED" "secret DHI_TOKEN" "GitHub answered 302 $NOT_FOLLOWED" "secret RENOVATE_TOKEN" "GitHub answered 302 $NOT_FOLLOWED" \
  "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "GitHub answered 307 $NOT_FOLLOWED" \
  "deploy keys" "GitHub answered 303 $NOT_FOLLOWED" \
  "the page's source" "GitHub answered 308 $NOT_FOLLOWED" \
  "Dependabot alerts" "GitHub answered 301 $NOT_FOLLOWED"
expect_nothing_elsewhere "$RUN: nothing reaches any of the addresses named"
expect_read "$RUN: the secrets read sent once, with the token" "$SECRETS?per_page=100" present
expect_read "$RUN: the environment's secrets read sent once, with the token" "$STATUS_SECRETS?per_page=100" present
expect_read "$RUN: the keys read sent once, with the token" "repos/acme/cat/keys?per_page=100" present
expect_read "$RUN: the page read sent once, with the token" "$PAGES" present
expect_read "$RUN: the alerts read sent once, with the token" "$ALERTS" present
base
RUN="the reads without a token moved"
answer repositories/1296269 anon 200 "$(jq -c '.body' "$DATA/repo.anon.json")"
answer repositories/1296269/environments anon 200 "$(jq -c '.body' "$DATA/environments.anon.json")"
moved repos/acme/cat anon 301 "$API/repositories/1296269"
moved repos/acme/cat/environments anon 301 "/repositories/1296269/environments?per_page=100"
run
expect_these_unread "$RUN" \
  "environment github-pages" "GitHub answered 301 $NOT_FOLLOWED" "rules of environment github-pages" "GitHub answered 301 $NOT_FOLLOWED" \
  "environment status-data" "GitHub answered 301 $NOT_FOLLOWED" "rules of environment status-data" "GitHub answered 301 $NOT_FOLLOWED" \
  "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "GitHub answered 301 $NOT_FOLLOWED" \
  "public" "GitHub answered 301 $NOT_FOLLOWED" "issues" "GitHub answered 301 $NOT_FOLLOWED" "the page's source" "GitHub answered 301 $NOT_FOLLOWED"
expect_no_read "$RUN: no request to the address the repository's answer names" "repositories/1296269"
expect_no_read "$RUN: no request to the path the environments' answer names" "repositories/1296269/environments"
expect_read "$RUN: the repository read sent once, without a token" "repos/acme/cat" none
expect_read "$RUN: the environments read sent once, without a token" "repos/acme/cat/environments?per_page=100" none
kill "$ELSEWHERE" 2>/dev/null; wait "$ELSEWHERE" 2>/dev/null
kill -0 "$ELSEWHERE" 2>/dev/null && fail "$CASE: the second listener has ended with the case" "it still runs, as process $ELSEWHERE" \
  || pass "$CASE: the second listener has ended with the case"
trap 'kill "$SERVER" 2>/dev/null; rm -rf "$SB"' EXIT

# 45: the command cannot start. Where it is not told a repository it can
# ask for, or cannot take from its own files what it would ask about, it
# gives no verdict at all: one line on standard error that begins with
# `preflight: ` and says what is off, nothing on standard output, and the
# result 3, which is neither "missing" (1) nor "not read" (2). All of it is
# found before anything is sent: no request reaches the stand-in, from the
# command or from the governance script, in any of these runs. A control
# character in what the line repeats is printed as a space. One run for
# each state, each from the base state with one thing changed:
#   the arguments   none; three
#   the name        no slash; two slashes; an empty part; a space; a line
#                   break, with a forged ok line behind it
#   the policy file none under the root; the root is a file; no YAML;
#                   `workflows` absent; a job's `environment` the number 5;
#                   a workflow's `secrets` a text, no list
#   a switch        release-policy.sh, the real one, refuses the file for
#                   `release.public: maybe`; a stand-in beside a copy of the
#                   command says `perhaps` for the switch page, and the
#                   stand-in check-governance.sh beside it is not started
#   a ruleset file  no JSON; no `name`; `name` the number 7;
#                   `bypass_actors` an object, no list
#   the bound       DHC_GOVERNANCE_MAX_WAIT `soon`; `-5`
#   the address     DHC_GITHUB_API `http://example.invalid`: plain http to
#                   another machine, on which the token would travel
#                   unprotected. That run names the stand-in as the proxy
#                   for every scheme, so a command that takes the address
#                   sends its requests to the stand-in on 127.0.0.1, where
#                   the log shows them, and looks up no name. The same for
#                   `http://localhost.example.com` and for
#                   `http://127.0.0.1.example.com:8080` (slice 70): each
#                   begins as this machine's address does and is another
#                   machine's, for the rule reads an address to its end.
# What is taken, so that the address rule refuses no more than it says:
# `http://127.0.0.1:<port>` is the base state of every case; the same port
# as `http://localhost:<port>` prints the base state too; and an https
# address is taken: `https://127.0.0.1:1`, where nothing listens, gives no
# line about the address but a run to its end with the result 2, for none
# of the command's own reads gets an answer. The three runs with another
# address go through the copy beside the stand-in check-governance.sh,
# which sends nothing, so nothing of them leaves this machine whatever a
# script does with such an address.
USAGE="preflight: usage: preflight.sh <owner>/<repository> [root]"
NO_REPOSITORY="is no <owner>/<repository>"
POLICY_SHAPE="preflight: $ROOT/catalogue-policy.yaml has not the awaited shape"
NO_SWITCH="preflight: scripts/release-policy.sh says neither true nor false for"
expect_no_start() { # state line: the last run could not start and said so: standard error is exactly that one line, standard output is empty and the result is 3; and no request reached the stand-in for GitHub
  [ "$ERR" = "$2" ] && [ "$(wc -l < "$SB/stderr")" -eq 1 ] && [ -z "$OUT" ] && [ "$RC" -eq 3 ] \
    && pass "$CASE: $1: standard error is the one line that says so, standard output is empty, result 3" \
    || fail "$CASE: $1: standard error is the one line that says so, standard output is empty, result 3" "wanted on standard error, as its one line:" "$2" "standard error:" "${ERR:-(nothing)}" "standard output:" "${OUT:-(nothing)}" "result: $RC"
  [ ! -s "$LOG" ] && pass "$CASE: $1: no request sent" \
    || fail "$CASE: $1: no request sent" "the requests of the run:" "$(logged)"
}
expect_unstarted() { # state: the stand-in check-governance.sh beside the copy of the command was not started since its note was last emptied
  [ ! -s "$SB/unstarted/governance-started" ] && pass "$CASE: $1: the governance script beside the copy was not started" \
    || fail "$CASE: $1: the governance script beside the copy was not started" "the stand-in check-governance.sh noted that it was started"
}
policy() { # sed-script line: the policy file is the base state's changed by that script; the line must then stand in it
  sed "$1" "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
  grep -qxF -- "$2" "$ROOT/catalogue-policy.yaml" || die "policy: the policy file could not be changed to hold: $2"
}
begin "45 the command cannot start"
run
BASE_OUT=$OUT
expect_went_on "the base state, which runs on http://127.0.0.1 and its port" 0
ARGS=(); run
expect_no_start "no argument" "$USAGE"
ARGS=(acme/cat "$ROOT" extra); run
expect_no_start "three arguments" "$USAGE"
ARGS=(acmecat "$ROOT"); run
expect_no_start "a name without a slash" "preflight: 'acmecat' $NO_REPOSITORY"
ARGS=(acme/cat/extra "$ROOT"); run
expect_no_start "a name with two slashes" "preflight: 'acme/cat/extra' $NO_REPOSITORY"
ARGS=(acme/ "$ROOT"); run
expect_no_start "a name with an empty part" "preflight: 'acme/' $NO_REPOSITORY"
ARGS=("acme/my cat" "$ROOT"); run
expect_no_start "a name with a space" "preflight: 'acme/my cat' $NO_REPOSITORY"
ARGS=($'acme/cat\nok        secret MADE_UP (made up): GitHub holds it' "$ROOT"); run
expect_no_start "a name with a line break" "preflight: 'acme/cat ok        secret MADE_UP (made up): GitHub holds it' $NO_REPOSITORY"
ARGS=(acme/cat "$ROOT")
rm "$ROOT/catalogue-policy.yaml" || die "case 45: the policy file could not be taken away"
run
expect_no_start "no policy file under the root" "preflight: no policy file at $ROOT/catalogue-policy.yaml"
base
: > "$SB/no-directory"
ARGS=(acme/cat "$SB/no-directory"); run
expect_no_start "a root that is a file" "preflight: no policy file at $SB/no-directory/catalogue-policy.yaml"
ARGS=(acme/cat "$ROOT")
echo 'workflows: [renovate.yml' > "$ROOT/catalogue-policy.yaml"
run
expect_no_start "a policy file that is no YAML" "$POLICY_SHAPE (it is no YAML)"
base
policy '/^workflows:$/,$d' '  schedule: "47 4 * * *"'
grep -q '^workflows:' "$ROOT/catalogue-policy.yaml" && die "case 45: the policy file still holds its workflows"
run
expect_no_start "a policy file without workflows" "$POLICY_SHAPE (workflows is absent)"
base
policy 's/^        environment: github-pages$/        environment: 5/' '        environment: 5'
run
expect_no_start "a job whose environment is a number" "$POLICY_SHAPE (workflows.rescan.yml.jobs.page.environment is 5)"
base
policy 's/^    secrets: \[DHI_USERNAME, DHI_TOKEN\]$/    secrets: DHI_TOKEN/' '    secrets: DHI_TOKEN'
run
expect_no_start "a workflow whose secrets are a text, no list" "$POLICY_SHAPE (workflows.build.yml.secrets is \"DHI_TOKEN\")"
base
policy 's/^  public: true$/  public: maybe/' '  public: maybe'
run
expect_no_start "a switch release-policy.sh refuses" "$NO_SWITCH release.public; run it for the cause"
base
mkdir -p "$SB/unstarted"
cp "$PREFLIGHT" "$SB/unstarted/" || die "case 45: the copy of the command could not be laid out"
cat > "$SB/unstarted/check-governance.sh" <<SH
#!/usr/bin/env bash
# The stand-in: it notes that it was started and writes the record the
# real script wrote for the base state. It sends nothing.
echo started >> "$SB/unstarted/governance-started"
cp "$SB/governance.json" "\$3"
SH
cat > "$SB/unstarted/release-policy.sh" <<'SH'
#!/usr/bin/env bash
# The stand-in: true for the switch public, and for any other a word that
# is neither true nor false.
case "$2" in public) echo true ;; *) echo perhaps ;; esac
SH
chmod +x "$SB/unstarted/check-governance.sh" "$SB/unstarted/release-policy.sh"
: > "$SB/unstarted/governance-started"
CMD="$SB/unstarted/preflight.sh"; run; CMD=$PREFLIGHT
expect_no_start "a script that says perhaps for the switch page" "$NO_SWITCH release.page; run it for the cause"
expect_unstarted "a script that says perhaps for the switch page"
base
echo '{"name": "main_sec",' > "$ROOT/.github/rulesets/main_sec.json"
run
expect_no_start "a committed ruleset file that is no JSON" "preflight: .github/rulesets/main_sec.json has not the awaited shape (it is no JSON)"
base
jq --indent 1 'del(.name)' "$SB/base/root/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/main_sec.json" || die "case 45: the ruleset file could not be changed"
run
expect_no_start "a committed ruleset file without a name" "preflight: .github/rulesets/main_sec.json has not the awaited shape (name is absent)"
base
jq --indent 1 '.name = 7' "$SB/base/root/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/main_sec.json" || die "case 45: the ruleset file could not be changed"
run
expect_no_start "a committed ruleset file whose name is a number" "preflight: .github/rulesets/main_sec.json has not the awaited shape (name is 7)"
base
jq --indent 1 '.bypass_actors = {"actor_type": "DeployKey"}' "$SB/base/root/.github/rulesets/status-data-writer.json" > "$ROOT/.github/rulesets/status-data-writer.json" || die "case 45: the ruleset file could not be changed"
run
expect_no_start "a committed ruleset file whose bypass actors are no list" "preflight: .github/rulesets/status-data-writer.json has not the awaited shape (bypass_actors is {\"actor_type\":\"DeployKey\"})"
base
run DHC_GOVERNANCE_MAX_WAIT=soon
expect_no_start "a bound that is a word" "preflight: DHC_GOVERNANCE_MAX_WAIT is 'soon', which is no whole number of seconds"
run DHC_GOVERNANCE_MAX_WAIT=-5
expect_no_start "a negative bound" "preflight: DHC_GOVERNANCE_MAX_WAIT is '-5', which is no whole number of seconds"
cp "$HERE/release-policy.sh" "$SB/unstarted/release-policy.sh" || die "case 45: the real release-policy.sh could not be laid beside the copy of the command"
: > "$SB/unstarted/governance-started"
CMD="$SB/unstarted/preflight.sh"
run DHC_GITHUB_API=http://example.invalid http_proxy="$API" HTTP_PROXY="$API" https_proxy="$API" HTTPS_PROXY="$API" all_proxy="$API" ALL_PROXY="$API" no_proxy= NO_PROXY=
expect_no_start "an address over plain http that is not this machine" "preflight: DHC_GITHUB_API is 'http://example.invalid', which is neither https nor this machine, so the token would travel unprotected"
expect_unstarted "an address over plain http that is not this machine"
for ADDRESS in http://localhost.example.com http://127.0.0.1.example.com:8080; do
  RUN="an address that begins as this machine's does and goes on, $ADDRESS"
  : > "$SB/unstarted/governance-started"
  run DHC_GITHUB_API="$ADDRESS" http_proxy="$API" HTTP_PROXY="$API" https_proxy="$API" HTTPS_PROXY="$API" all_proxy="$API" ALL_PROXY="$API" no_proxy= NO_PROXY=
  expect_no_start "$RUN" "preflight: DHC_GITHUB_API is '$ADDRESS', which is neither https nor this machine, so the token would travel unprotected"
  expect_unstarted "$RUN"
done
run DHC_GITHUB_API="http://localhost:${API##*:}"
[ "$OUT" = "$BASE_OUT" ] && [ "$RC" -eq 0 ] \
  && pass "$CASE: an address on localhost is taken: the base state's output, result 0" \
  || fail "$CASE: an address on localhost is taken: the base state's output, result 0" "result: $RC" "wanted on standard output:" "$BASE_OUT" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
RUN="an https address is taken"
run DHC_GITHUB_API=https://127.0.0.1:1 no_proxy=127.0.0.1 NO_PROXY=127.0.0.1
expect_no_text "$RUN: standard error says nothing about the address" err 'DHC_GITHUB_API'
expect_went_on "$RUN: where nothing listens the run goes to its end" 2
CMD=$PREFLIGHT

# 46: the token's second name. The token is that of GH_TOKEN; where GH_TOKEN
# is absent or empty it is that of GITHUB_TOKEN, and an empty one counts as
# none. Each run is compared with a run of this case's own: the base state
# with the token as GH_TOKEN alone, or the run with neither name.
#   Run 1, GH_TOKEN absent and GITHUB_TOKEN the token: each of the seven
#   reads that need a token goes out once with it, and the output is the
#   base state's, result 0. Five of them go to a path nothing else reads;
#   the other two are the reads of a ruleset's detail for its bypass list
#   (case 81), a path the governance script reads once more, without a token.
#   Run 2, GH_TOKEN empty and GITHUB_TOKEN the token: the same.
#   Run 3, both set and different: GH_TOKEN wins. The seven reads carry the
#   suite's token. A request with the other one would stand in the log as
#   `auth=other`, and there is none. The other token is made up as the
#   suite's is, and its text is in no output.
#   Run 4, neither name: no token. Case 36 holds that run in full; here its
#   first line is held with its reason, and its output is kept.
#   Run 5, both names set and empty: the output of run 4, none of the seven
#   reads sent, no Authorization header on any request, result 2.
# The suite's token is in no output of any run: `run` holds that. The
# scripts the command runs get neither name, whichever holds the token:
# that is case 54's.
OTHER_TOKEN="tok-preflight-other-1111" # made up; it stands in GITHUB_TOKEN where GH_TOKEN must win
TOKEN_READS=("$SECRETS?per_page=100" "$STATUS_SECRETS?per_page=100" "repos/acme/cat/keys?per_page=100" "$PAGES" "$ALERTS")
BYPASS_READS=("$MAIN_SEC_DETAIL" "$WRITER_DETAIL") # each ruleset's detail, read with the token for its bypass list
expect_token_reads() { # label: each of the seven reads that need a token went out once in the last run, as written and with the suite's token; the path of each of the five was read in no other way, that of a ruleset's detail once more, without a token, which is the governance script's read
  local read off=""
  for read in "${TOKEN_READS[@]}"; do
    [ "$(grep -cxF -- "GET /$read auth=present" "$LOG")" -eq 1 ] && [ "$(reads "$read")" -eq 1 ] || off="$off /$read"
  done
  for read in "${BYPASS_READS[@]}"; do
    [ "$(grep -cxF -- "GET /$read auth=present" "$LOG")" -eq 1 ] && [ "$(grep -cxF -- "GET /$read auth=none" "$LOG")" -eq 1 ] && [ "$(reads "$read")" -eq 2 ] || off="$off /$read"
  done
  [ -z "$off" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted one request with the token to each of the seven, and to a ruleset's detail one more without; not so for:$off" "all requests of the run:" "$(logged)"
}
expect_output_of() { # label output result: standard output is that one, of an earlier run of this case, and the result is that one
  [ "$OUT" = "$2" ] && [ "$RC" -eq "$3" ] && pass "$CASE: $1" \
    || fail "$CASE: $1" "wanted the result $3 and on standard output:" "$2" "result: $RC" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
}
begin "46 GITHUB_TOKEN where GH_TOKEN gives no token"
run
BASE_OUT=$OUT
run env -u GH_TOKEN GITHUB_TOKEN="$TOKEN"
expect_token_reads "GH_TOKEN absent, GITHUB_TOKEN set: the seven token reads go out with that token"
expect_output_of "GH_TOKEN absent, GITHUB_TOKEN set: the base state's output, result 0" "$BASE_OUT" 0
run GH_TOKEN= GITHUB_TOKEN="$TOKEN"
expect_token_reads "GH_TOKEN empty, GITHUB_TOKEN set: the seven token reads go out with that token"
expect_output_of "GH_TOKEN empty, GITHUB_TOKEN set: the base state's output, result 0" "$BASE_OUT" 0
run GITHUB_TOKEN="$OTHER_TOKEN"
expect_token_reads "both set and different: the seven token reads go out with the token of GH_TOKEN"
OTHERS=$(grep -E ' auth=other( |$)' "$LOG")
[ -z "$OTHERS" ] && pass "$CASE: both set and different: no request carries the token of GITHUB_TOKEN" \
  || fail "$CASE: both set and different: no request carries the token of GITHUB_TOKEN" "these carried an Authorization header that is not the token of GH_TOKEN:" "$OTHERS"
expect_output_of "both set and different: the base state's output, result 0" "$BASE_OUT" 0
grep -qF -- "$OTHER_TOKEN" "$SB/stdout" "$SB/stderr" \
  && fail "$CASE: both set and different: the output does not hold the text of GITHUB_TOKEN" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}" \
  || pass "$CASE: both set and different: the output does not hold the text of GITHUB_TOKEN"
run env -u GH_TOKEN -u GITHUB_TOKEN
NONE_OUT=$OUT
expect_line "neither name: the first secret is not read, no token given" "$DHI_USERNAME_UNREAD"
run GH_TOKEN= GITHUB_TOKEN=
expect_output_of "both empty: the output of the run with neither name, result 2" "$NONE_OUT" 2
SENT=""
for READ in "${TOKEN_READS[@]}"; do [ "$(reads "$READ")" -eq 0 ] || SENT="$SENT /${READ%%\?*}"; done
for READ in "${BYPASS_READS[@]}"; do [ "$(grep -cxF -- "GET /$READ auth=none" "$LOG")" -eq 1 ] && [ "$(reads "$READ")" -eq 1 ] || SENT="$SENT /$READ"; done # the governance script's one read alone
[ -z "$SENT" ] && pass "$CASE: both empty: none of the seven token reads is sent" \
  || fail "$CASE: both empty: none of the seven token reads is sent" "sent, or a ruleset's detail not read once without a token and no more:$SENT" "all requests of the run:" "$(logged)"
expect_no_auth "both empty: no request of the run carries an Authorization header"

# 47: no root argument. With the name alone the command reads the
# repository it sits in: the directory above its own `scripts/`, as the
# other commands of this repository find theirs. Where the caller stands
# does not matter. Laid out for it:
#   $SB/placed     a root as the base state's (the policy file and the
#                  committed rulesets) with `scripts/` in it: a copy of the
#                  command and of the two scripts it runs
#   $SB/bare       `scripts/` with the same three copies, and no policy file
#   $SB/stood-in   the directory both runs are started from. It holds a
#                  policy file of its own that says other things: another
#                  secret, and both switches false. A command that took the
#                  working directory for the root, or handed it to a
#                  script, would print other lines.
# Run 1, the copy under $SB/placed with the name alone: the base state's
# output, result 0.
# Run 2, the copy under $SB/bare with the name alone: it cannot start, and
# the one line names the policy file of the root it sits in, written
# without `scripts/..` in it; result 3, no request.
# That a root given wins over the place the command sits in is held by
# every case that runs the command of this repository with the sandbox's
# root, case 34 with the whole output. The usage line for no argument and
# for three is case 45's.
run_from() { # directory [what run takes]: one run as `run` makes it, started with that directory as the working directory
  local was=$PWD
  cd "$1" || die "run_from: the working directory $1 could not be entered"
  shift
  run "$@"
  cd "$was" || die "run_from: the suite's own working directory could not be entered again"
}
begin "47 without a root the command reads the repository it sits in"
run
BASE_OUT=$OUT
mkdir -p "$SB/placed/scripts" "$SB/bare/scripts" "$SB/stood-in" || die "case 47: the roots could not be laid out"
cp -R "$SB/base/root/." "$SB/placed/" || die "case 47: the base state's root could not be copied"
cp "$PREFLIGHT" "$HERE/release-policy.sh" "$HERE/check-governance.sh" "$SB/placed/scripts/" \
  && cp "$PREFLIGHT" "$HERE/release-policy.sh" "$HERE/check-governance.sh" "$SB/bare/scripts/" \
  || die "case 47: the copies of the command and its scripts could not be laid out"
sed -e 's/^  public: true$/  public: false/' -e 's/^  page: true$/  page: false/' -e 's/RENOVATE_TOKEN/MADE_UP_ELSEWHERE/' \
  "$SB/base/root/catalogue-policy.yaml" > "$SB/stood-in/catalogue-policy.yaml"
[ "$(grep -cx '  public: false\|  page: false' "$SB/stood-in/catalogue-policy.yaml")" -eq 2 ] && grep -q 'MADE_UP_ELSEWHERE' "$SB/stood-in/catalogue-policy.yaml" \
  || die "case 47: the working directory's policy file does not say other things than the base state's"
ARGS=(acme/cat)
CMD="$SB/placed/scripts/preflight.sh"
run_from "$SB/stood-in"
expect_output_of "the name alone, called from a directory with another policy file: the output of the root the command sits in, result 0" "$BASE_OUT" 0
CMD="$SB/bare/scripts/preflight.sh"
run_from "$SB/stood-in"
expect_no_start "the name alone, the root the command sits in without a policy file" "preflight: no policy file at $SB/bare/catalogue-policy.yaml"
CMD=$PREFLIGHT; ARGS=(acme/cat "$ROOT")

# 48: names without regard to case. The name of a secret and the name of an
# environment are compared without regard to case, as the brief has GitHub
# take them. A line prints the name as the policy file declares it. What is
# read for an environment is asked under the name as GitHub holds it. Two
# declarations that differ in case alone are one thing: one line, under the
# spelling that comes first, naming every workflow or job that declares it.
# The names of rulesets stay compared exactly, as check-governance.sh
# compares them.
#   Run 1, each name in another case than GitHub holds it. The policy file
#   declares the repository's secret as `Dhi_Token` (GitHub: `DHI_TOKEN`)
#   and the environment's secret as `Status_Data_Deploy_Key` (GitHub:
#   `STATUS_DATA_DEPLOY_KEY`). It declares the environment `status-data`,
#   which GitHub holds in this run as `Status-Data`: its entry in the list
#   of environments is renamed, and its branch list and its secrets answer
#   under that name alone. Every line is ok as in the base state, the two
#   secrets printed as declared; the two reads go to the name as GitHub
#   holds it and none to the declared one.
#   Run 2, two declarations that differ in case alone. `DHI_TOKEN` in
#   renovate.yml and `Dhi_Token` in build.yml: one line, `secret DHI_TOKEN`,
#   with both workflows. `Status-Data` named by the job status-data and
#   `status-data` by a job mirror below it: one line, `environment
#   Status-Data`, with both jobs, one rules line and the secret's line
#   under that spelling, and none under the second. GitHub holds
#   `status-data` as in the base state, so the reads go there, once each.
#   Run 3, slice 49: two jobs that name one environment in one spelling.
#   One line for it that names both jobs, one rules line, and each job's
#   secrets under that environment: the secret both declare has one line
#   with both jobs, and the secret the second job alone declares, of which
#   GitHub holds none, has its own line directly after it. One read of the
#   branch list and one of the secrets.
#   Run 4, a committed ruleset named `Main_Sec` where GitHub holds
#   `main_sec`: not ok. The governance script finds no ruleset of that
#   name, and the command takes its word: the committed one is missing,
#   and the one GitHub holds has its line as a ruleset without a file.
renamed() { # path other-path: the answers on file to that read, for either credential, stand under the other path alone from here on
  local cred from to
  for cred in anon token; do
    from="$SB/github/$(key "$1").$cred.json"; to="$SB/github/$(key "$2").$cred.json"
    [ -f "$from" ] || continue
    jq --indent 1 --arg path "$2" '.path = $path' "$from" > "$to" && rm "$from" || die "renamed: the answer to $1 could not be laid under $2"
  done
}
begin "48 names without regard to case"
run
BASE_OUT=$OUT
HELD_BRANCHES="repos/acme/cat/environments/Status-Data/deployment-branch-policies"
HELD_SECRETS="repos/acme/cat/environments/Status-Data/secrets"
RULES_OK="it serves main alone, without reviewers or a wait timer"
sed -e 's/DHI_TOKEN/Dhi_Token/g' -e 's/STATUS_DATA_DEPLOY_KEY/Status_Data_Deploy_Key/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
[ "$(grep -c 'Dhi_Token' "$ROOT/catalogue-policy.yaml")" -eq 2 ] && grep -q '\[Status_Data_Deploy_Key\]' "$ROOT/catalogue-policy.yaml" && ! grep -q 'DHI_TOKEN\|STATUS_DATA_DEPLOY_KEY' "$ROOT/catalogue-policy.yaml" \
  || die "case 48: the policy file could not be changed to declare the two secrets in another case"
for CRED in anon token; do
  edit_answer "repos/acme/cat/environments" "$CRED" '.environments |= map(if .name == "status-data" then .name = "Status-Data" else . end)'
done
jq -e '[.body.environments[].name] == ["github-pages", "Status-Data"]' "$SB/github/$(key "repos/acme/cat/environments").anon.json" >/dev/null \
  || die "case 48: the list of environments could not be changed to name Status-Data"
renamed "$STATUS_BRANCHES" "$HELD_BRANCHES"
renamed "$STATUS_SECRETS" "$HELD_SECRETS"
run
RUN="each name in another case than GitHub holds it"
expect_line "$RUN: the repository's secret is ok, printed as declared" "ok        secret Dhi_Token (renovate.yml, build.yml): GitHub holds it"
expect_line "$RUN: the environment is ok, printed as declared" "$STATUS_LINE"
expect_line "$RUN: the environment's rules are ok" "$STATUS_RULES_LINE"
expect_line "$RUN: the environment's secret is ok, printed as declared" "ok        secret Status_Data_Deploy_Key of environment status-data (rescan.yml job status-data): GitHub holds it"
expect_read "$RUN: the branch list is asked under the name as GitHub holds it" "$HELD_BRANCHES?per_page=100" none
expect_no_read "$RUN: no branch list is asked under the declared name" "$STATUS_BRANCHES"
expect_read "$RUN: the environment's secrets are asked under the name as GitHub holds it" "$HELD_SECRETS?per_page=100" present
expect_no_read "$RUN: no secrets are asked under the declared name" "$STATUS_SECRETS"
WANT=$(sed -e 's/secret DHI_TOKEN (/secret Dhi_Token (/' -e 's/secret STATUS_DATA_DEPLOY_KEY of/secret Status_Data_Deploy_Key of/' <<<"$BASE_OUT")
expect_output_of "$RUN: every other line as in the base state, none missing, result 0" "$WANT" 0
base
{ sed -e 's/^    secrets: \[DHI_USERNAME, DHI_TOKEN\]$/    secrets: [DHI_USERNAME, Dhi_Token]/' -e 's/^        environment: status-data$/        environment: Status-Data/' "$SB/base/root/catalogue-policy.yaml"
  printf '%s\n' '      mirror:' '        environment: status-data'; } > "$ROOT/catalogue-policy.yaml"
grep -qx '    secrets: \[DHI_USERNAME, Dhi_Token\]' "$ROOT/catalogue-policy.yaml" && grep -qx '        environment: Status-Data' "$ROOT/catalogue-policy.yaml" && grep -qx '        environment: status-data' "$ROOT/catalogue-policy.yaml" \
  || die "case 48: the policy file could not be changed to declare a secret and an environment in two spellings"
run
RUN="two declarations that differ in case alone"
expect_line "$RUN: one line for the secret, under the first spelling, naming both workflows" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it"
expect_no_line "$RUN: no line for the secret under the second spelling" "secret Dhi_Token"
expect_line "$RUN: one line for the environment, under the first spelling, naming both jobs" "ok        environment Status-Data (rescan.yml job status-data, rescan.yml job mirror): GitHub holds it"
expect_line "$RUN: one rules line, under the first spelling" "ok        rules of environment Status-Data (register rows M23 and M36): $RULES_OK"
expect_no_line "$RUN: no line for the environment under the second spelling" "environment status-data"
expect_no_line "$RUN: no rules line under the second spelling" "rules of environment status-data"
expect_line "$RUN: the environment's secret is ok, under the first spelling" "ok        secret STATUS_DATA_DEPLOY_KEY of environment Status-Data (rescan.yml job status-data): GitHub holds it"
expect_read "$RUN: the branch list is asked once, under the name as GitHub holds it" "$STATUS_BRANCHES?per_page=100" none
expect_read "$RUN: the environment's secrets are asked once, under the name as GitHub holds it" "$STATUS_SECRETS?per_page=100" present
WANT=$(sed -e 's/^ok        environment status-data (rescan.yml job status-data)/ok        environment Status-Data (rescan.yml job status-data, rescan.yml job mirror)/' -e 's/environment status-data (/environment Status-Data (/' <<<"$BASE_OUT")
expect_output_of "$RUN: every other line as in the base state, result 0" "$WANT" 0
base
{ cat "$SB/base/root/catalogue-policy.yaml"
  printf '%s\n' '      mirror:' '        environment: status-data' '        secrets: [STATUS_DATA_DEPLOY_KEY, MIRROR_KEY]'; } > "$ROOT/catalogue-policy.yaml"
[ "$(grep -cx '        environment: status-data' "$ROOT/catalogue-policy.yaml")" -eq 2 ] || die "case 48: the policy file could not be changed to name one environment by two jobs"
run
RUN="two jobs that name one environment"
BOTH_JOBS="rescan.yml job status-data, rescan.yml job mirror"
SHARED_SECRET_LINE="ok        secret STATUS_DATA_DEPLOY_KEY of environment status-data ($BOTH_JOBS): GitHub holds it"
MIRROR_SECRET_LINE="missing   secret MIRROR_KEY of environment status-data (rescan.yml job mirror): GitHub holds no secret of this name in that environment; set it at https://github.com/acme/cat/settings/environments"
expect_line "$RUN: one line for it, naming both, joined with a comma and a space" "ok        environment status-data ($BOTH_JOBS): GitHub holds it"
expect_line "$RUN: one rules line" "$STATUS_RULES_LINE"
expect_line "$RUN: the secret both jobs declare has one line, naming both" "$SHARED_SECRET_LINE"
expect_line "$RUN: the secret the second job alone declares has its line" "$MIRROR_SECRET_LINE"
expect_after "$RUN: that line stands directly after the first secret's" "$SHARED_SECRET_LINE" "$MIRROR_SECRET_LINE"
expect_read "$RUN: the branch list read once" "$STATUS_BRANCHES?per_page=100" none
expect_read "$RUN: the environment's secrets read once" "$STATUS_SECRETS?per_page=100" present
expect_rc "$RUN: result 1" 1
base
jq --indent 1 '.name = "Main_Sec"' "$SB/base/root/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/main_sec.json" || die "case 48: the committed ruleset could not be renamed"
run
RUN="a committed ruleset Main_Sec where GitHub holds main_sec"
expect_no_line "$RUN: no ok line for it" "ruleset Main_Sec" ok
expect_line "$RUN: missing, GitHub holds none of this name" "missing   ruleset Main_Sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds none or several active rulesets of this name; import the file or delete all but one at https://github.com/acme/cat/settings/rules"
expect_line "$RUN: the ruleset GitHub holds has its line as one without a committed file" "missing   ruleset main_sec (live, id 20716271; Req 9.8, register row M15): .github/rulesets/ holds no file for it; commit its export or delete it at https://github.com/acme/cat/settings/rules"
expect_rc "$RUN: result 1" 1

# 50: an environment's name in the path of a read. The branch list and the
# secrets of an environment are read under `environments/<name>/...`, the
# name as GitHub holds it, and GitHub's description says of that path: "any
# slashes in the name must be replaced with `%2F`". So the name goes into
# the path percent-encoded: each byte of its UTF-8 text that is no ASCII
# letter, no digit and none of `-`, `.`, `_` and `~` as `%` and two
# hexadecimal digits, the letters among them capitals as in GitHub's `%2F`.
# A read then asks about that environment and about nothing else, whatever
# its name holds. The lines print the name as the policy file declares it.
#   Six runs, each the base state with the environment status-data under
#   another name: the policy file declares it so, GitHub's list of
#   environments holds it so, and its branch list and its secrets answer
#   under the encoded name alone. Wanted in each: both reads under the
#   encoded name, each once, every line as in the base state with that name,
#   the result 0.
#     status/data    under status%2Fdata; as it is, the slash would make
#                    two parts of it, another path
#     status data    under status%20data; as it is, urllib sends nothing
#     st, the letter a with two dots (the bytes C3 A4), tus
#                    under st%C3%A4tus; as it is, urllib sends nothing
#     status%2Fdata  under status%252Fdata; as it is, the path would be the
#                    one of the environment status/data
#     status?data    under status%3Fdata; as it is, the path would end
#                    behind `status` and the rest be a query
#     status#data    under status%23data; as it is, urllib would cut the
#                    request off before the `#`
#   The stand-in for GitHub tells an encoded path from a bare one because it
#   decodes nothing: it logs the target of a request as it came and looks
#   for its answer under that same text, so `status%2Fdata` and
#   `status/data` are two paths to it, with an answer each or none.
#   Run 7, a request that cannot be built at all: DHC_GITHUB_API is
#   `https://a..b`. Python cannot encode that host, a label of it is empty,
#   so the error comes before a name is looked up and nothing leaves this
#   machine; the case asks Python for the error's text first and stops the
#   suite where Python has none. The run names no proxy for any host and
#   goes through the copy of case 45 beside the stand-in
#   check-governance.sh, which sends nothing and writes the base state's
#   record. Wanted: each line of a read of the command's own is `not read
#   ...: no answer from GitHub (<the error's text>)`, the lines the record
#   gives stay as in the base state, the run goes on to its closing line,
#   the result is 2, and standard error holds no traceback.
#   Runs 8 and 9, a name that is exactly `..` or exactly `.`: no encoding
#   lets it stand in a path as that environment, for a dot is encoded as
#   itself and a server takes `%2E` for a dot too. The command does not
#   start with it, as with any policy file of another shape (case 45): one
#   line on standard error that names the place in the file and the name,
#   standard output empty, no request, the result 3. GitHub's answers are
#   the base state's in both runs: nothing is asked of them.
declared_as() { # name: the policy file is the base state's with the environment of the job status-data declared under that name, in double quotes
  NAME=$1 awk '$0 == "        environment: status-data" { print "        environment: \"" ENVIRON["NAME"] "\""; next } { print }' \
    "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
  grep -qxF -- "        environment: \"$1\"" "$ROOT/catalogue-policy.yaml" || die "case 50: the policy file could not be changed to declare the environment $1"
}
expect_asked_encoded() { # label name encoded [tail]...: the base state with the environment status-data under that name, one run, and what it shows: both reads sent under the encoded name, no read sent to environments/<tail> for each tail given (where the name as it is would send one), every line as in the base state with that name, result 0
  local label=$1 name=$2 encoded=$3 was="environment status-data" now="environment $2" cred file tail
  shift 3
  base
  declared_as "$name"
  for cred in anon token; do
    file="$SB/github/$(key "repos/acme/cat/environments").$cred.json"
    jq --indent 1 --arg name "$name" '.body.environments |= map(if .name == "status-data" then .name = $name else . end)' "$file" > "$file.new" && mv "$file.new" "$file" \
      || die "case 50: the list of environments could not be changed to name $name"
  done
  jq -e --arg name "$name" '[.body.environments[].name] == ["github-pages", $name]' "$SB/github/$(key "repos/acme/cat/environments").anon.json" >/dev/null \
    || die "case 50: the list of environments does not name $name"
  renamed "$STATUS_BRANCHES" "repos/acme/cat/environments/$encoded/deployment-branch-policies"
  renamed "$STATUS_SECRETS" "repos/acme/cat/environments/$encoded/secrets"
  run
  expect_read "$label: the branch list is asked under the encoded name" "repos/acme/cat/environments/$encoded/deployment-branch-policies?per_page=100" none
  expect_read "$label: the secrets are asked under the encoded name" "repos/acme/cat/environments/$encoded/secrets?per_page=100" present
  for tail in "$@"; do
    expect_no_read "$label: no read to environments/$tail" "repos/acme/cat/environments/$tail"
  done
  expect_output_of "$label: every line as in the base state with that name, result 0" "${BASE_OUT//$was/$now}" 0
}
begin "50 an environment's name in the path of a read"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_asked_encoded "a name with a slash" "status/data" "status%2Fdata" "status/data/deployment-branch-policies" "status/data/secrets"
expect_asked_encoded "a name with a space" "status data" "status%20data"
expect_asked_encoded "a name that is not ASCII" "$(printf 'st\303\244tus')" "st%C3%A4tus"
expect_asked_encoded "a name with a percent sign" "status%2Fdata" "status%252Fdata" "status%2Fdata/deployment-branch-policies" "status%2Fdata/secrets"
expect_asked_encoded "a name with a question mark" "status?data" "status%3Fdata" "status"
expect_asked_encoded "a name with a number sign" "status#data" "status%23data" "status"
RUN="a request that cannot be built"
NO_HOST=$(python3 -c '
try:
    "a..b".encode("idna")
except UnicodeError as e:
    print(e)') || die "case 50: Python could not be asked whether it encodes the host a..b"
[ -n "$NO_HOST" ] || die "case 50: Python encodes the host a..b, so a request to https://a..b could be built and a name looked up; the run is not made"
[ -x "$SB/unstarted/preflight.sh" ] && [ -x "$SB/unstarted/check-governance.sh" ] || die "case 50: the copy of case 45 beside the stand-in check-governance.sh is not there"
NO_ANSWERS=()
while IFS= read -r NAMED; do
  case "$NAMED" in "private vulnerability reporting"|"ruleset main_sec"|"ruleset status-data-writer") continue ;; esac
  NO_ANSWERS+=("$NAMED" "no answer from GitHub ($NO_HOST)")
done < <(things_of <<<"$BASE_OUT")
[ "${#NO_ANSWERS[@]}" -gt 0 ] || die "case 50: the base state's output names no thing a read of the command's own serves"
base
CMD="$SB/unstarted/preflight.sh"
run DHC_GITHUB_API=https://a..b no_proxy='*' NO_PROXY='*'
CMD=$PREFLIGHT
expect_these_unread "$RUN" "${NO_ANSWERS[@]}"
for NAMED in ".." "."; do
  case "$NAMED" in ..) RUN="a name that is two dots and no more" ;; *) RUN="a name that is one dot and no more" ;; esac
  base
  declared_as "$NAMED"
  run
  expect_no_start "$RUN" "preflight: $ROOT/catalogue-policy.yaml has not the awaited shape (workflows.rescan.yml.jobs.status-data.environment is \"$NAMED\")"
done

# 59: a token that cannot be sent. Every character of a token is printable
# ASCII without the space (U+0021 to U+007E). A token that holds any other
# character, a carriage return that a file with Windows line ends left at
# its end, a space, a tab, a line feed, a letter outside ASCII, cannot go
# into a header as it is, and what Python says about that holds the token
# or names one of its characters and its place. So the command does not
# start with it, as in the states of case 45: one line on standard error,
# nothing on standard output, no request, the result 3. The line names the
# variable the token was taken from and nothing of its value:
#   preflight: the token in GH_TOKEN holds a character no token holds (a
#   line end, a space or a character outside ASCII), so nothing was sent;
#   give it as one line of plain characters
# It is one line, with `GITHUB_TOKEN` where the token was taken from there.
# The token is judged after the other states in which the command cannot
# start, before any request and before check-governance.sh is started.
# Every token of this case is made up.
#   Runs 1 and 2, a carriage return at the end: the suite's token with one
#   behind it, in GH_TOKEN, and in GITHUB_TOKEN with GH_TOKEN absent, where
#   the line names GITHUB_TOKEN.
#   Runs 3 to 6, each in GH_TOKEN: a space inside, a tab inside, a letter
#   outside ASCII inside (a Cyrillic a, the bytes D0 B0), a line feed inside.
#   That nothing of the token stands in the output is held three times. The
#   one line is taken whole, so nothing stands beside its words. `run` fails
#   the case wherever the suite's token stands in the output, and that is
#   the token of runs 1 and 2 less its last character. And the tokens of
#   runs 3 to 6 are digits alone around the character that is refused,
#   while no stream of any of the six runs may hold a digit: so none holds a
#   piece of such a token, its length or the place of the character.
#   Guards, which pass before the rule is built and must go on passing.
#   Run 7, such a token beside a committed ruleset file that is no JSON: the
#   file's line as in case 45, for the token is judged last. Run 8, an empty
#   GH_TOKEN beside a good GITHUB_TOKEN: the base state's output, as case 46
#   has it. Run 9, no token at all: a read that needs one is not read and
#   the result is 2, as case 36 has it. Run 10, a good GH_TOKEN beside a
#   GITHUB_TOKEN that cannot be sent: the base state's output, for the token
#   is the one of GH_TOKEN and the other is not looked at.
expect_token_refused() { # state variable: the last run did not start because of the token taken from that variable, held as expect_no_start holds a state, and neither stream of the run holds a digit
  expect_no_start "$1" "preflight: the token in $2 holds a character no token holds (a line end, a space or a character outside ASCII), so nothing was sent; give it as one line of plain characters"
  grep -q '[0-9]' "$SB/stdout" "$SB/stderr" \
    && fail "$CASE: $1: no digit in the output, so no piece of a token of digits, not its length and not the character's place" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}" \
    || pass "$CASE: $1: no digit in the output, so no piece of a token of digits, not its length and not the character's place"
}
begin "59 a token that cannot be sent"
run
BASE_OUT=$OUT
CR_TOKEN="$TOKEN"$'\r'
run GH_TOKEN="$CR_TOKEN"
expect_token_refused "a carriage return at the end, in GH_TOKEN" GH_TOKEN
run env -u GH_TOKEN GITHUB_TOKEN="$CR_TOKEN"
expect_token_refused "a carriage return at the end, in GITHUB_TOKEN with GH_TOKEN absent" GITHUB_TOKEN
run GH_TOKEN="73916 04825"
expect_token_refused "a space inside" GH_TOKEN
run GH_TOKEN=$'73916\t04825'
expect_token_refused "a tab inside" GH_TOKEN
run GH_TOKEN="$(printf '73916\320\26004825')"
expect_token_refused "a letter outside ASCII inside" GH_TOKEN
run GH_TOKEN=$'73916\n04825'
expect_token_refused "a line feed inside" GH_TOKEN
echo '{"name": "main_sec",' > "$ROOT/.github/rulesets/main_sec.json"
run GH_TOKEN="$CR_TOKEN"
expect_no_start "such a token beside a committed ruleset file that is no JSON, which is judged first" "preflight: .github/rulesets/main_sec.json has not the awaited shape (it is no JSON)"
base
run GH_TOKEN= GITHUB_TOKEN="$TOKEN"
expect_output_of "an empty GH_TOKEN beside a good GITHUB_TOKEN: the base state's output, result 0" "$BASE_OUT" 0
run env -u GH_TOKEN -u GITHUB_TOKEN
expect_line "no token at all: a read that needs one is not read, no token given" "$ALERTS_UNREAD"
expect_rc "no token at all: result 2" 2
run GITHUB_TOKEN="73916 04825"
expect_output_of "a good GH_TOKEN beside a GITHUB_TOKEN that cannot be sent: the base state's output, result 0" "$BASE_OUT" 0

# 60: an error the command did not foresee. A Python error that is caught
# nowhere must not end the run with a traceback and the result 1: the
# result 1 says that something is missing, and the text of an error can
# hold the token or the credentials of a proxy. The run ends with one line
# on standard error,
#   preflight: stopped by an error of its own (<the error's kind>, line <n>
#   of its Python part); its text is withheld, since it could hold the
#   token, and no line above is a verdict
# (one line), with no traceback, the error's text nowhere, and the result
# 3. Lines printed before the error stay printed, and no closing line
# follows them. The line number is held as a whole number, whichever it is.
#   Run 1, a proxy setting urllib cannot use: `https_proxy` is
#   `http:/u:pw-made-up@127.0.0.1:1`, one slash and a made-up password, and
#   the address is `https://127.0.0.1:1`. urllib raises a ValueError whose
#   text holds the setting, at the first read, before a line is printed.
#   Nothing of this run can leave this machine: the address asked and the
#   proxy named are both 127.0.0.1, port 1, where nothing listens, whatever
#   urllib makes of the setting, and the run goes through the copy of case
#   45 beside the stand-in check-governance.sh, which sends nothing.
#   Run 2, an environment's name that is one half of a surrogate pair,
#   declared so (the YAML escape `\ud83d`) and held so by GitHub's list (the
#   same escape in the answer's JSON): the name cannot be encoded for the
#   path of a read, a UnicodeEncodeError where the path is built. Six lines
#   are printed by then: the base run's lines down to that environment's,
#   and its own, the name printed as `?`. They stay, and nothing follows.
#   Run 3, a guard: an interrupt by the person stays an interrupt. The
#   first read is answered once with a 429 that says to retry after 30
#   seconds, so the command calls `sleep`; a stand-in for sleep notes the
#   call and waits. A launcher starts the command in a session of its own,
#   hearing SIGINT as a person's shell starts it, sends SIGINT to every
#   process of that session once the note is there, as Ctrl-C does, and
#   waits for the end. Wanted: the run ends by the signal or with the result
#   130, not 3, and without the line of an error of its own. Whatever
#   happens, the launcher ends by killing what is left of that session, and
#   the case holds that nothing was left before it did.
expect_stopped() { # run kind text: the last run was stopped by an error of that kind and said so: standard error is the one line, with the kind and a line number; it holds no traceback; no line of either stream matches the extended regular expression, which is the error's text; the result is 3; four assertions
  local said="preflight: stopped by an error of its own \\($2, line [0-9]+ of its Python part\\); its text is withheld, since it could hold the token, and no line above is a verdict" found
  [ "$(wc -l < "$SB/stderr")" -eq 1 ] && grep -qxE -- "$said" "$SB/stderr" \
    && pass "$CASE: $1: standard error is the one line that says so, with the error's kind and a line number" \
    || fail "$CASE: $1: standard error is the one line that says so, with the error's kind and a line number" "wanted as its one line, <n> a whole number:" "preflight: stopped by an error of its own ($2, line <n> of its Python part); its text is withheld, since it could hold the token, and no line above is a verdict" "standard error:" "${ERR:-(nothing)}"
  expect_no_text "$1: no traceback on standard error" err 'Traceback'
  found=$(grep -hE -- "$3" "$SB/stdout" "$SB/stderr")
  [ -z "$found" ] && pass "$CASE: $1: the error's text stands nowhere in the output" \
    || fail "$CASE: $1: the error's text stands nowhere in the output" "wanted no line that matches: $3" "found:" "$found"
  expect_rc "$1: result 3" 3
}
begin "60 an error the command did not foresee"
run
BASE_OUT=$OUT
[ -x "$SB/unstarted/preflight.sh" ] && [ -x "$SB/unstarted/check-governance.sh" ] || die "case 60: the copy of case 45 beside the stand-in check-governance.sh is not there"
RUN="a proxy setting urllib cannot use"
BAD_PROXY="http:/u:pw-made-up@127.0.0.1:1"
CMD="$SB/unstarted/preflight.sh"
run DHC_GITHUB_API=https://127.0.0.1:1 https_proxy="$BAD_PROXY" HTTPS_PROXY="$BAD_PROXY" no_proxy= NO_PROXY=
CMD=$PREFLIGHT
expect_stopped "$RUN" ValueError 'pw-made-up|http:/u|no authority'
[ -z "$OUT" ] && pass "$CASE: $RUN: standard output is empty: no line stood above and no closing line follows" \
  || fail "$CASE: $RUN: standard output is empty: no line stood above and no closing line follows" "standard output:" "$OUT"
RUN="an environment's name that is one half of a surrogate pair"
base
sed 's/^        environment: status-data$/        environment: "\\ud83d"/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qxF '        environment: "\ud83d"' "$ROOT/catalogue-policy.yaml" || die "case 60: the policy file could not be changed to declare the half of a surrogate pair"
HELD=$(jq -c '.body' "$SB/github/$(key "repos/acme/cat/environments").anon.json" | sed 's/"name":"status-data"/"name":"\\ud83d"/')
case "$HELD" in *'"name":"\ud83d"'*) ;; *) die "case 60: the list of environments could not be changed to hold the half of a surrogate pair" ;; esac
answer_text "repos/acme/cat/environments" anon 200 "$HELD" 'content-type: application/json; charset=utf-8'
grep -qF '\\ud83d' "$SB/github/$(key "repos/acme/cat/environments").anon.json" || die "case 60: the answer on file does not hold the surrogate as its six characters"
run
expect_stopped "$RUN" UnicodeEncodeError 'surrogates not allowed|codec|ud83d'
ABOVE=$(sed -n '/^ok        environment status-data (/q;p' <<<"$BASE_OUT")
[ -n "$ABOVE" ] || die "case 60: the base run printed no line above the one of the environment status-data"
KEPT="$ABOVE"$'\n'"ok        environment ? (rescan.yml job status-data): GitHub holds it"
[ "$OUT" = "$KEPT" ] && pass "$CASE: $RUN: the lines printed before the error stay, and nothing stands below them" \
  || fail "$CASE: $RUN: the lines printed before the error stay, and nothing stands below them" "wanted on standard output:" "$KEPT" "standard output:" "${OUT:-(nothing)}"
expect_no_text "$RUN: no closing line follows" out '^preflight: '
RUN="an interrupt by the person"
base
[ -n "${SLOWED:-}" ] || die "case 60: the made-up body of a 429 of case 39 is not there"
queue "$SECRETS" token 429 "$SLOWED" 'content-type: application/json; charset=utf-8' 'retry-after: 30'
REAL_SLEEP=$(type -P sleep) || die "case 60: no sleep on PATH for the stand-in to wait with"
mkdir -p "$SB/interrupt/bin"
cat > "$SB/interrupt/bin/sleep" <<SH
#!/bin/sh
# The stand-in for sleep of the interrupt run: it notes that it was called
# and then waits for the interrupt, 30 seconds at most.
echo "\$*" >> "$SB/interrupt/called"
exec "$REAL_SLEEP" 30
SH
chmod +x "$SB/interrupt/bin/sleep"
cat > "$SB/interrupt/launch.py" <<'PY'
import os, signal, subprocess, sys, time
note, out, err, *command = sys.argv[1:]

def hearing_the_interrupt():
    # A shell without job control starts what it puts in the background deaf
    # to SIGINT, and the deafness is inherited; a person's shell does not.
    signal.signal(signal.SIGINT, signal.SIG_DFL)

run = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=open(out, "wb"), stderr=open(err, "wb"),
                       start_new_session=True, preexec_fn=hearing_the_interrupt)
state, result, left = "never-waited", "none", 1
try:
    for _ in range(100):  # up to ten seconds for the command to reach its wait
        if os.path.getsize(note) or run.poll() is not None:
            break
        time.sleep(0.1)
    if os.path.getsize(note) and run.poll() is None:
        try:
            os.killpg(run.pid, signal.SIGINT)  # what Ctrl-C sends: the signal to every process of the run
            result = run.wait(timeout=10)
            state = "interrupted"
        except ProcessLookupError:
            state = "gone-before-the-interrupt"
        except subprocess.TimeoutExpired:
            state = "not-ended"
    for _ in range(20):  # up to two seconds for the rest of the session to be gone
        try:
            os.killpg(run.pid, 0)
        except ProcessLookupError:
            left = 0
            break
        time.sleep(0.1)
finally:
    try:
        os.killpg(run.pid, signal.SIGKILL)  # whatever is left of the run, in every case
    except ProcessLookupError:
        pass
    run.wait()
print(state, result, left)
PY
: > "$SB/interrupt/called"; : > "$LOG"
GOT=$(env GH_TOKEN="$TOKEN" PATH="$SB/interrupt/bin:$PATH" python3 "$SB/interrupt/launch.py" "$SB/interrupt/called" "$SB/stdout" "$SB/stderr" "$PREFLIGHT" "${ARGS[@]}" 2>&1)
OUT=$(cat "$SB/stdout"); ERR=$(cat "$SB/stderr")
read -r STATE RESULT LEFT <<<"$GOT"
[ "$STATE" = interrupted ] && { [ "$RESULT" = -2 ] || [ "$RESULT" = 130 ]; } \
  && pass "$CASE: $RUN: the run ends as interrupted, by the signal or with the result 130, not 3" \
  || fail "$CASE: $RUN: the run ends as interrupted, by the signal or with the result 130, not 3" "the launcher says (state, result, processes left): ${GOT:-(nothing)}" "sleep was called with: $(cat "$SB/interrupt/called")" "standard error:" "${ERR:-(nothing)}"
expect_no_text "$RUN: standard error holds no line of an error of its own" err 'stopped by an error of its own'
[ "${LEFT:-1}" = 0 ] && pass "$CASE: $RUN: no process of the run was left behind" \
  || fail "$CASE: $RUN: no process of the run was left behind" "the launcher says (state, result, processes left): ${GOT:-(nothing)}; it killed what was left"

# 61: Python's yaml module is not there. The command reads the policy file
# with PyYAML, and a person's own machine may lack it. That is a state in
# which the command cannot start, with a line of its own as in case 45: one
# line on standard error, nothing on standard output, no request, the
# result 3. The line names the module, which the line of case 60 withholds:
#   preflight: Python's yaml module (PyYAML) is not installed for python3,
#   and the policy file cannot be read without it; install it, for example
#   with pip install pyyaml
# (one line). Only the module's absence is this state; any other error
# while it is imported stays the error of case 60.
#   Run 1, the module absent. A stand-in for python3 stands first on PATH:
#   the real one started with `-S`, so without its site-packages and with
#   the standard library alone, which is what a machine without PyYAML has.
#   The import then fails by Python's own search and in Python's own words;
#   nothing imitates the error. The case asks that python3 first and stops
#   the suite unless it answers `No module named 'yaml'`.
#   Run 2, a guard: a yaml module that is there and fails otherwise. A
#   directory put first on PYTHONPATH holds a `yaml.py` that raises a
#   RuntimeError with a made-up text. Wanted is the line of case 60 with
#   that kind, the text nowhere, the result 3.
#   Both runs go through a copy of the command beside two stand-in scripts,
#   written in sh, which need no Python: each only notes that it was
#   started. The command stops where it imports the module, before it runs
#   either, and the case holds that neither was started.
NO_YAML="$SB/no-yaml"
mkdir -p "$NO_YAML/bin" "$NO_YAML/broken"
cp "$PREFLIGHT" "$NO_YAML/" || die "case 61: the copy of the command could not be laid out"
for SCRIPT in check-governance.sh release-policy.sh; do
  cat > "$NO_YAML/$SCRIPT" <<SH
#!/bin/sh
# The stand-in: it needs no Python, notes that it was started and gives
# nothing.
echo "$SCRIPT" >> "$NO_YAML/started"
exit 1
SH
  chmod +x "$NO_YAML/$SCRIPT"
done
REAL_PYTHON=$(type -P python3) || die "case 61: no python3 on PATH"
cat > "$NO_YAML/bin/python3" <<SH
#!/bin/sh
# The stand-in for python3 of the run without the yaml module: the real one
# without its site-packages, so with the standard library alone.
exec "$REAL_PYTHON" -S "\$@"
SH
chmod +x "$NO_YAML/bin/python3"
echo 'raise RuntimeError("boom-made-up")' > "$NO_YAML/broken/yaml.py"
expect_scripts_unstarted() { # run: neither stand-in script beside the copy of the command was started since the note was last emptied
  [ ! -s "$NO_YAML/started" ] && pass "$CASE: $1: no script beside the copy was started" \
    || fail "$CASE: $1: no script beside the copy was started" "started, a line each:" "$(cat "$NO_YAML/started")"
}
begin "61 Python's yaml module is not there"
GOT=$(env PATH="$NO_YAML/bin:$PATH" python3 -c '
try:
    import yaml
    print("it finds one")
except ModuleNotFoundError as e:
    print(e)' 2>&1)
[ "$GOT" = "No module named 'yaml'" ] || die "case 61: python3 without its site-packages does not answer that it has no yaml module, so the run would not stand for its absence: $GOT"
CMD="$NO_YAML/preflight.sh"
RUN="the module absent"
: > "$NO_YAML/started"
run PATH="$NO_YAML/bin:$PATH"
expect_no_start "$RUN" "preflight: Python's yaml module (PyYAML) is not installed for python3, and the policy file cannot be read without it; install it, for example with pip install pyyaml"
expect_scripts_unstarted "$RUN"
RUN="a yaml module that fails otherwise while it is imported"
: > "$NO_YAML/started"
run PYTHONPATH="$NO_YAML/broken${PYTHONPATH:+:$PYTHONPATH}"
expect_stopped "$RUN" RuntimeError 'boom-made-up'
expect_scripts_unstarted "$RUN"
CMD=$PREFLIGHT

# 58: a repository GitHub does not show without a token. The repository
# read and the environments read are sent without a token, and for a
# private repository, or for a name that is wrong, GitHub answers both with
# 404. `GitHub answered 404 (Not Found)` on the lines that hang on them
# reads as "my environments are not found", so those lines say what such a
# 404 means:
#   not read  <thing> (<what needs it>): GitHub shows no repository
#   acme/cat without a token, so it is private or the name is wrong
# (one line). The public line stays `missing` with its place, as case 24
# holds it. Any other status on these two reads keeps its words, and so
# does a 404 on any other read. Cases 24 and 42 hold each of the two reads
# alone with these words; this case holds both at once, as a person meets
# them, and the limits of the rule.
#   Run 1, a private repository as a person with a token meets it: the
#   repository read and the environments read answered 404, and so are the
#   two reads of check-governance.sh, which go without a token too; the
#   reads with the token are answered as on file. The seven lines that hang
#   on the two reads (both environments, their rules, the environment's
#   secret, issues, the page's source) say the new words; public is
#   missing; reporting and both rulesets are not read, in the words for a
#   read the governance script could not make; the five lines of the reads
#   with the token are ok; no line says `GitHub answered 404`; the result
#   is 1.
#   Run 2, the environments read alone answered 404: the five lines of the
#   environments say the new words, every other line is the base run's.
#   Run 3, a guard: both reads answered 500 keep `GitHub answered 500
#   (Server Error)`, and no line says the new words.
#   Run 4, a guard: a 404 on an environment's list of branches keeps
#   `GitHub answered 404 (Not Found)` on that environment's rules line, and
#   no line says the new words.
unread_line() { # ok-line reason: that line of the base state as its `not read` line with the reason
  local head=${1#ok        }
  printf 'not read  %s): %s' "${head%%"): "*}" "$2"
}
[ -n "${NOT_SHOWN:-}" ] && [ -n "${NOT_PUBLIC:-}" ] && [ -n "${BY_SCRIPT:-}" ] || die "case 58: the 404 of case 24, its public line or the governance script's words of case 41 are not there"
begin "58 a repository GitHub does not show without a token"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
RUN="a private repository, met with a token"
AS_JSON='content-type: application/json; charset=utf-8'
NO_ENVIRONMENTS='{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/deployments/environments#list-environments", "status": "404"}'
NOT_FOUND='{"message": "Not Found", "documentation_url": "https://docs.github.com/rest", "status": "404"}'
answer repos/acme/cat anon 404 "$NOT_SHOWN" "$AS_JSON"
answer repos/acme/cat/environments anon 404 "$NO_ENVIRONMENTS" "$AS_JSON"
answer "$REPORTING" anon 404 "$NOT_FOUND" "$AS_JSON"
answer "$RULESETS" anon 404 "$NOT_FOUND" "$AS_JSON"
run
for WAS in "$PAGES_LINE" "$PAGES_RULES_LINE" "$STATUS_LINE" "$STATUS_RULES_LINE" "$STATUS_SECRET_LINE" "$ISSUES_LINE" "$PAGE_LINE"; do
  THING=${WAS#ok        }
  expect_line "$RUN: not read, GitHub shows no such repository without a token: ${THING%% (*}" "$(unread_line "$WAS" "$UNSHOWN")"
done
expect_line "$RUN: public is missing, with its place, as case 24 holds it" "$NOT_PUBLIC"
for WAS in "$REPORTING_LINE" "$MAIN_SEC_LINE" "$WRITER_LINE"; do
  THING=${WAS#ok        }
  expect_line "$RUN: not read, the governance script could not read it: ${THING%% (*}" "$(unread_line "$WAS" "$BY_SCRIPT")"
done
for STILL in "ok        secret DHI_USERNAME (renovate.yml, build.yml): GitHub holds it" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it" "ok        secret RENOVATE_TOKEN (renovate.yml): GitHub holds it" \
  "$KEYS_LINE" "$ALERTS_LINE"; do
  THING=${STILL#ok        }
  expect_line "$RUN: still ok, read with the token: ${THING%% (*}" "$STILL"
done
expect_no_text "$RUN: no line says that GitHub answered 404" out 'GitHub answered 404'
[ "$(things_of <<<"$OUT")" = "$(things_of <<<"$BASE_OUT")" ] && pass "$CASE: $RUN: each thing has one line, in the base state's order" \
  || fail "$CASE: $RUN: each thing has one line, in the base state's order" "wanted these things, a line each:" "$(things_of <<<"$BASE_OUT")" "found:" "$(things_of <<<"$OUT")"
expect_went_on "$RUN" 1
base
RUN="the environments read alone answered 404"
answer repos/acme/cat/environments anon 404 "$NO_ENVIRONMENTS" "$AS_JSON"
run
expect_these_unread "$RUN" "environment github-pages" "$UNSHOWN" "rules of environment github-pages" "$UNSHOWN" "environment status-data" "$UNSHOWN" "rules of environment status-data" "$UNSHOWN" "secret STATUS_DATA_DEPLOY_KEY of environment status-data" "$UNSHOWN"
base
RUN="both reads answered 500"
answer repos/acme/cat anon 500 '{"message": "Server Error", "documentation_url": "https://docs.github.com/rest/repos/repos#get-a-repository", "status": "500"}' "$AS_JSON"
answer repos/acme/cat/environments anon 500 '{"message": "Server Error", "documentation_url": "https://docs.github.com/rest/deployments/environments#list-environments", "status": "500"}' "$AS_JSON"
run
expect_line "$RUN: an environment's line keeps the status and its message" "$(unread_line "$PAGES_LINE" "GitHub answered 500 (Server Error)")"
expect_line "$RUN: the issues line keeps the status and its message" "$(unread_line "$ISSUES_LINE" "GitHub answered 500 (Server Error)")"
expect_no_text "$RUN: no line says that GitHub shows no repository" out 'shows no repository'
base
RUN="a 404 on an environment's list of branches"
answer "$STATUS_BRANCHES" anon 404 "$NOT_FOUND" "$AS_JSON"
run
expect_line "$RUN: that environment's rules keep the status and its message" "$(unread_line "$STATUS_RULES_LINE" "GitHub answered 404 (Not Found)")"
expect_no_text "$RUN: no line says that GitHub shows no repository" out 'shows no repository'

# 62: Dependabot alerts for a repository GitHub does not show. The alerts
# read, sent with the token, answers 204 for on and 404 for off, and for a
# repository the token does not see it answers 404 too. So where the
# repository read, sent without a token, was a 404, a 404 on the alerts
# read is no verdict. The line is
#   not read  Dependabot alerts (Req 3.14): GitHub answered 404 for a
#   repository it does not show without a token: alerts are off, or the
#   token does not see the repository
# (one line), never `missing` with the place to switch them on. Where the
# repository read gave no verdict of either kind (a 500, no answer), a 404
# on the alerts read is no verdict either (slice 65): whether GitHub shows
# the repository is not known, so the line is
#   not read  Dependabot alerts (Req 3.14): GitHub answered 404, and
#   whether it shows the repository without a token was not read: alerts
#   are off, or the token does not see the repository
# (one line, no place after it). `missing` is said only where the
# repository read gave the repository, as case 33 holds it. A 204 is `ok`
# whatever the repository read said, and every other answer to the alerts
# read keeps its words.
#   Run 1, the repository read answered 404 (case 24's answer) and the
#   alerts read answered 404 (case 33's answer): the new line in the alerts
#   line's place, no ok line and no missing line for the alerts, the read
#   sent once with the token; public stays missing, so the result is 1.
#   Run 2, the same while `release.public` is false: no line for public,
#   so no line at all is missing and the result is 2.
#   Guards, none of them with a line in the words of run 1:
#   Run 3, the repository read 404 and the alerts on (the 204 on file): ok.
#   Run 4, the repository read as on file and the alerts read 404: missing,
#   as in case 33.
#   Run 5, the repository read answered 500 and the alerts read 404: the
#   line of slice 65, no ok line and no missing line for the alerts; public
#   is not read there, so nothing is missing and the result is 2.
#   Run 6, the repository read not answered and the alerts read 404: the
#   same line, the same result.
#   Run 7, a guard: the repository read answered 500 and the alerts on: ok.
#   Run 8, the repository read 404 and the alerts read refused (the 403 on
#   file, which names the permission): the words of case 35.
[ -n "${ALERTS_OFF:-}" ] && [ -n "${ALERTS_REFUSED:-}" ] && [ -n "${NOT_SHOWN:-}" ] && [ -n "${NOT_PUBLIC:-}" ] && [ -n "${AS_JSON:-}" ] || die "case 62: a line or an answer of cases 24, 33, 35 or 58 is not there"
begin "62 Dependabot alerts for a repository GitHub does not show"
ALERTS_UNSEEN="not read  Dependabot alerts (Req 3.14): GitHub answered 404 for a repository it does not show without a token: alerts are off, or the token does not see the repository"
ALERTS_404='{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/repos/repos#check-if-vulnerability-alerts-are-enabled-for-a-repository", "status": "404"}'
NEW_WORDS='a repository it does not show' # what only the new line says; the lines of case 58 say `GitHub shows no repository`
RUN="the repository not shown and the alerts read 404"
answer repos/acme/cat anon 404 "$NOT_SHOWN" "$AS_JSON"
answer "$ALERTS" token 404 "$ALERTS_404" "$AS_JSON"
run
expect_line "$RUN: the alerts are not read, a 404 there is no verdict" "$ALERTS_UNSEEN"
expect_neither "$RUN" "Dependabot alerts"
expect_after "$RUN: the line stands directly after the page line" "$(unread_line "$PAGE_LINE" "$UNSHOWN")" "$ALERTS_UNSEEN"
expect_read "$RUN: the alerts read sent once, with the token" "$ALERTS" present
expect_line "$RUN: public stays missing, with its place" "$NOT_PUBLIC"
expect_went_on "$RUN" 1
base
RUN="the same while release.public is false"
sed 's/^  public: true$/  public: false/' "$SB/base/root/catalogue-policy.yaml" > "$ROOT/catalogue-policy.yaml"
grep -qx '  public: false' "$ROOT/catalogue-policy.yaml" || die "case 62: the policy file's public switch could not be turned"
answer repos/acme/cat anon 404 "$NOT_SHOWN" "$AS_JSON"
answer "$ALERTS" token 404 "$ALERTS_404" "$AS_JSON"
run
expect_line "$RUN: the alerts are not read" "$ALERTS_UNSEEN"
expect_no_line "$RUN: no line for public, in any state" "public"
expect_no_text "$RUN: no line at all is missing" out '^missing '
expect_went_on "$RUN" 2
base
RUN="the repository not shown and the alerts on"
answer repos/acme/cat anon 404 "$NOT_SHOWN" "$AS_JSON"
run
expect_line "$RUN: the alerts are ok, a 204 is a verdict" "$ALERTS_LINE"
expect_no_text "$RUN: no line in the new words" out "$NEW_WORDS"
base
RUN="the repository shown and the alerts read 404"
answer "$ALERTS" token 404 "$ALERTS_404" "$AS_JSON"
run
expect_line "$RUN: the alerts are missing, as in case 33" "$ALERTS_OFF"
expect_no_text "$RUN: no line in the new words" out "$NEW_WORDS"
base
ALERTS_UNKNOWN="not read  Dependabot alerts (Req 3.14): GitHub answered 404, and whether it shows the repository without a token was not read: alerts are off, or the token does not see the repository"
REPOSITORY_500='{"message": "Server Error", "documentation_url": "https://docs.github.com/rest/repos/repos#get-a-repository", "status": "500"}'
RUN="the repository read answered 500 and the alerts read 404"
answer repos/acme/cat anon 500 "$REPOSITORY_500" "$AS_JSON"
answer "$ALERTS" token 404 "$ALERTS_404" "$AS_JSON"
run
expect_line "$RUN: the alerts are not read, whether GitHub shows the repository was not read" "$ALERTS_UNKNOWN"
expect_neither "$RUN" "Dependabot alerts"
expect_no_text "$RUN: no line in the words of run 1" out "$NEW_WORDS"
expect_went_on "$RUN" 2
base
RUN="the repository read not answered and the alerts read 404"
no_answer repos/acme/cat anon
answer "$ALERTS" token 404 "$ALERTS_404" "$AS_JSON"
run
expect_line "$RUN: the alerts are not read, in the same words" "$ALERTS_UNKNOWN"
expect_neither "$RUN" "Dependabot alerts"
expect_no_text "$RUN: no line in the words of run 1" out "$NEW_WORDS"
expect_went_on "$RUN" 2
base
RUN="the repository read answered 500 and the alerts on"
answer repos/acme/cat anon 500 "$REPOSITORY_500" "$AS_JSON"
run
expect_line "$RUN: the alerts are ok, a 204 is a verdict whatever the repository read said" "$ALERTS_LINE"
base
RUN="the repository not shown and the alerts read refused"
answer repos/acme/cat anon 404 "$NOT_SHOWN" "$AS_JSON"
variant alerts.token.refused
run
expect_line "$RUN: the alerts keep the status and the permission, as in case 35" "$ALERTS_REFUSED"
expect_no_text "$RUN: no line in the new words" out "$NEW_WORDS"

# 64: a root whose path holds square brackets (review of pull request
# #633). The committed ruleset files are looked up with a search for
# `*.json` under the root's path, and in that search `[1]` stands for the
# one character `1`: for the root $SB/copy[1] the search looks into
# $SB/copy1. With no such folder it finds nothing, so no committed ruleset
# has a line and the deploy keys have none, and nothing says so. Asked: the
# lines of such a root are those of a plain root, in the same order, with
# the same result.
#   Run 1, the base state's root copied to $SB/copy[1], after a run from
#   the plain root: standard output and the result are the plain root's,
#   the line of each committed ruleset and the deploy keys line among them.
#   Run 2, the same with a folder $SB/copy1 beside it, which holds the file
#   of another ruleset, one that lets a deploy key through, where that
#   search would look: nothing is taken from there. Standard output and the
#   result are still the plain root's, and that other ruleset is named
#   nowhere.
as_plain_root() { # run: what both runs of case 64 assert; standard output and the result are the plain root's ($PLAIN_OUT, $PLAIN_RC), with the lines the search serves among them
  expect_output_of "$1: standard output and the result are the plain root's" "$PLAIN_OUT" "$PLAIN_RC"
  expect_line "$1: the first committed ruleset has its line" "$MAIN_SEC_LINE"
  expect_line "$1: the second committed ruleset has its line" "$WRITER_LINE"
  expect_line "$1: the deploy keys have their line" "$KEYS_LINE"
  expect_went_on "$1" 0
}
begin "64 a root whose path holds square brackets"
run
PLAIN_OUT=$OUT; PLAIN_RC=$RC
BRACKETED="$SB/copy[1]"
cp -R "$ROOT" "$BRACKETED" || die "case 64: the base state's root could not be copied"
[ -f "$BRACKETED/catalogue-policy.yaml" ] && [ -f "$BRACKETED/.github/rulesets/main_sec.json" ] && [ -f "$BRACKETED/.github/rulesets/status-data-writer.json" ] \
  || die "case 64: the copy of the root does not hold the policy file and the two committed rulesets"
ARGS=(acme/cat "$BRACKETED")
RUN="the root in a folder named copy[1]"
run
as_plain_root "$RUN"
RUN="the same with a folder copy1 beside it that holds another ruleset"
mkdir -p "$SB/copy1/.github/rulesets" || die "case 64: the folder beside the root could not be laid out"
jq --indent 1 '.name = "stray"' "$SB/base/root/.github/rulesets/status-data-writer.json" > "$SB/copy1/.github/rulesets/stray.json" || die "case 64: the other ruleset could not be written"
run
as_plain_root "$RUN"
expect_no_text "$RUN: the other ruleset is named nowhere on standard output" out 'stray|copy1'
expect_no_text "$RUN: nor on standard error" err 'stray|copy1'

# 66: an entry of an environment's list of branches whose `type` is neither
# `branch` nor `tag` (review of pull request #633). GitHub's list tells
# branches and tags apart by `type` alone, and its description names these
# two values and no third (case 51). An entry that carries another value
# there is nothing the command knows, so nothing can be said of what the
# environment serves: its rules line is `not read` and says that GitHub's
# answer has not the awaited shape, with the entry's place and the value,
# as for every other value that is none of the awaited ones (case 53). It
# is never ok: taken as a branch, an entry named main of the type "Tag"
# would read `it serves main alone`. Every other line is the base state's,
# and the result is 2.
#   Runs 1 to 3: the one entry of the list on file for status-data, the
#   branch main, with the type "Tag", then null, then the number 5 (all
#   three made up).
#   The guard is the base run the three are held against: the type
#   `branch`, as on file, is a branch, and the rules are ok. Case 51 holds
#   that `tag` stays a tag and that an entry without a type stays a branch.
[ -n "${SHAPE:-}" ] || die "case 66: the shape words of case 53 are not there"
begin "66 a listed policy whose type is neither branch nor tag"
[ "$(jq -c '.body.branch_policies | map({name, type})' "$SB/github/$(key "$STATUS_BRANCHES").anon.json")" = '[{"name":"main","type":"branch"}]' ] \
  || die "case 66: the list on file for status-data is not the one branch main of the type branch"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_line "the type branch, as on file: a branch, the rules are ok" "$STATUS_RULES_LINE"
expect_went_on "the base state, which every run here is held against" 0
for OFF in '"Tag"' 'null' '5'; do
  base
  RUN="the type $OFF"
  edit_answer "$STATUS_BRANCHES" anon ".branch_policies[0].type = $OFF"
  run
  expect_these_unread "$RUN" "rules of environment status-data" "$SHAPE (branch_policies[0].type is $OFF)"
done

# 67: nothing in the folder the command is called from runs inside it
# (review of pull request #633). The command's Python part comes to python3
# on its standard input, and Python then looks modules up in the caller's
# working folder first. A file there that is named as a module the part
# imports (`glob.py`, `json.py`, `yaml.py`) is run in that module's place,
# with the token in its environment. The two scripts the command starts
# have each a Python part of their own, started the same way and from the
# same folder, without the token. Asked: called from such a folder, the
# command gives the output and the result it gives from any other folder,
# and no file of that folder is run.
#   The planted modules, $SB/planted/glob.py, json.py and yaml.py (made up,
#   all three the same text): each notes in the file `imported` beside it
#   that it was imported, a line with its name, whether the process holds a
#   token (never the token), and the arguments of the Python part that
#   imported it. Then it hands over to the real module of its name, found
#   without its own folder, so the run goes on as ever and its lines can be
#   compared. Before the runs the case shows that a Python part started in
#   that folder does import all three and that they hand over.
#   Run 1, the command's own Python part alone: a copy of the command
#   beside two stand-ins that are no Python, one that writes the record of
#   check-governance.sh for the base state and one that prints what the
#   real release-policy.sh says of the base state's root. Called from the
#   suite's own folder it gives the base state's output; called from the
#   folder with the planted modules it gives the same, and nothing was
#   noted.
#   Run 2, the two scripts the command starts: the real command beside the
#   real scripts, called from that folder with the root written as a person
#   standing there writes it, `../root`. Standard output and the result are
#   the base state's, so a path handed to a script still means the same
#   folder wherever that script is started from, and no Python part that
#   runs without the token noted an import.
[ -f "$SB/governance.json" ] || die "case 67: the record of check-governance.sh for the base state is not there"
begin "67 nothing in the folder the command is called from runs inside it"
PLANTED="$SB/planted"; ALONE="$SB/alone"; NOTED="$PLANTED/imported"
mkdir -p "$PLANTED" "$ALONE" || die "case 67: the folders could not be laid out"
for MODULE in glob json yaml; do
  cat > "$PLANTED/$MODULE.py" <<'PY'
# Planted by case 67 of preflight_test.sh: it notes that it was imported and
# hands over to the real module of its name.
import os, sys  # both are loaded before any script runs, so neither is looked up in this folder
planted_here = os.path.dirname(os.path.abspath(__file__))
with open(os.path.join(planted_here, "imported"), "a") as planted_note:
    planted_note.write("%s token=%s args=%s\n" % (
        __name__, "present" if os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN") else "absent",
        " ".join(sys.argv[1:])))
planted_path = sys.path[:]
sys.path[:] = [p for p in planted_path if os.path.abspath(p or os.getcwd()) != planted_here]
del sys.modules[__name__]
try:
    __import__(__name__)  # the real one, found without this folder; it takes this module's place
finally:
    sys.path[:] = planted_path
PY
done
HANDED_OVER=$(cd "$PLANTED" && python3 - 2>&1 <<'PY'
import glob, json, yaml
print(json.dumps(yaml.safe_load("a: 1")), glob.escape("["))
PY
)
[ "$HANDED_OVER" = '{"a": 1} [[]' ] || die "case 67: the planted modules do not hand over to the real ones: $HANDED_OVER"
[ "$(cut -d' ' -f1 "$NOTED" 2>/dev/null | tr '\n' ' ')" = "glob json yaml " ] \
  || die "case 67: a Python part started in $PLANTED does not import the planted modules, so the case would hold nothing; noted: $(cat "$NOTED" 2>&1)"
cp "$PREFLIGHT" "$ALONE/" || die "case 67: the copy of the command could not be laid out"
for SWITCH in public page; do
  "$HERE/release-policy.sh" "$ROOT" "$SWITCH" > "$ALONE/says-$SWITCH" 2>/dev/null
  grep -qxE 'true|false' "$ALONE/says-$SWITCH" || die "case 67: the real release-policy.sh says neither true nor false for the switch $SWITCH of the base state's root"
done
cat > "$ALONE/check-governance.sh" <<SH
#!/bin/sh
# The stand-in, no Python: it writes the record the real script wrote for
# the base state. It sends nothing.
cp "$SB/governance.json" "\$3"
SH
cat > "$ALONE/release-policy.sh" <<SH
#!/bin/sh
# The stand-in, no Python: what the real script said of the base state's
# root, switch by switch.
cat "$ALONE/says-\$2"
SH
chmod +x "$ALONE/check-governance.sh" "$ALONE/release-policy.sh" || die "case 67: the stand-ins could not be made runnable"
run
BASE_OUT=$OUT
expect_rc "the base state, called from the suite's own folder: result 0" 0
CMD="$ALONE/preflight.sh"
run
expect_output_of "the copy beside stand-ins that are no Python, called from the suite's own folder: the base state's output, result 0" "$BASE_OUT" 0
RUN="the command's own Python part, called from the folder with the planted modules"
rm -f "$NOTED"
run_from "$PLANTED"
expect_output_of "$RUN: standard output and the result as from another folder" "$BASE_OUT" 0
expect_no_text "$RUN: nothing on standard error" err '.'
[ ! -e "$NOTED" ] && pass "$CASE: $RUN: no planted module was imported" \
  || fail "$CASE: $RUN: no planted module was imported" "noted by the planted modules, a line for each import (its name, a token present or absent, the arguments of the Python part):" "$(cat "$NOTED")"
CMD=$PREFLIGHT; ARGS=(acme/cat ../root)
RUN="the scripts the command starts, called from that folder with the root as ../root"
[ "$(cd "$PLANTED/../root" 2>/dev/null && pwd -P)" = "$(cd "$ROOT" && pwd -P)" ] || die "case 67: ../root, seen from $PLANTED, is not the base state's root"
rm -f "$NOTED"
run_from "$PLANTED"
expect_output_of "$RUN: standard output and the result as from another folder" "$BASE_OUT" 0
expect_no_text "$RUN: nothing on standard error" err '.'
BY_SCRIPTS=$(grep ' token=absent ' "$NOTED" 2>/dev/null)
[ -z "$BY_SCRIPTS" ] && pass "$CASE: $RUN: no planted module was imported by a Python part that runs without the token" \
  || fail "$CASE: $RUN: no planted module was imported by a Python part that runs without the token" "noted by such parts, a line for each import (its name, the arguments of the Python part):" "$BY_SCRIPTS" "everything noted in this run:" "$(cat "$NOTED")"
ARGS=(acme/cat "$ROOT")

# 68: a value whose key is no text, in the line of a policy file that has
# not the awaited shape (review of pull request #633). YAML reads a key
# written as `2024-01-01` as a date. Where a mapping with such a key stands
# in the place of a value of another kind, the command says what it found
# there, as for every other value that is not the awaited one (case 45):
#   preflight: <root>/catalogue-policy.yaml has not the awaited shape (...)
# on standard error, nothing on standard output, no request, result 3. It
# does not end with the line for an error of its own, which a key that is
# no text brought about while the value was put into words. How the key is
# worded between the brackets is not pinned. The line names the place, as
# the first word there, and holds the date as written, `2024-01-01`, so a
# person finds the key in the file.
#   Run 1, a job's `environment:` is a mapping with such a key, where a
#   name is awaited.
#   Run 2, a workflow's `secrets:` is a mapping with such a key, where a
#   list is awaited.
expect_shape_with_date() { # run place: the last run could not start, and its one line is that of a policy file that has not the awaited shape, names that place first between the brackets and holds the date as written; four assertions
  local head="preflight: $ROOT/catalogue-policy.yaml has not the awaited shape ($2 "
  [ "$(wc -l < "$SB/stderr")" -eq 1 ] && [ "${ERR#"$head"}" != "$ERR" ] && [ "${ERR%")"}" != "$ERR" ] && [ -z "$OUT" ] && [ "$RC" -eq 3 ] \
    && pass "$CASE: $1: standard error is the one line of a policy file that has not the awaited shape, with the place; standard output is empty, result 3" \
    || fail "$CASE: $1: standard error is the one line of a policy file that has not the awaited shape, with the place; standard output is empty, result 3" "wanted on standard error one line that begins:" "$head" "and ends with a closing bracket" "standard error:" "${ERR:-(nothing)}" "standard output:" "${OUT:-(nothing)}" "result: $RC"
  grep -qF -- '2024-01-01' <<<"$ERR" && pass "$CASE: $1: the line holds the date as written, 2024-01-01" \
    || fail "$CASE: $1: the line holds the date as written, 2024-01-01" "standard error:" "${ERR:-(nothing)}"
  expect_no_text "$1: no line for an error of the command's own, and no TypeError" err 'error of its own|TypeError'
  [ ! -s "$LOG" ] && pass "$CASE: $1: no request sent" \
    || fail "$CASE: $1: no request sent" "the requests of the run:" "$(logged)"
}
begin "68 a key that is no text, in the line of a policy file of another shape"
RUN="under a job's environment, a key that YAML reads as a calendar day"
policy 's/^        environment: github-pages$/        environment:\n          2024-01-01: x/' '          2024-01-01: x'
run
expect_shape_with_date "$RUN" "workflows.rescan.yml.jobs.page.environment"
base
RUN="under a workflow's secrets, a key that YAML reads as a calendar day"
policy 's/^    secrets: \[DHI_USERNAME, DHI_TOKEN\]$/    secrets:\n      2024-01-01: x/' '      2024-01-01: x'
run
expect_shape_with_date "$RUN" "workflows.build.yml.secrets"

# 69: a file that is there and cannot be opened (review of pull request
# #633). The command opens two kinds of file under the root: the policy file
# and every committed ruleset file. Where the system refuses to open one of
# them, the command cannot start and its one line on standard error names
# the file and gives the system's own reason between brackets, the words the
# system has for that kind of error, here
#   (Is a directory)
# and not the error's whole text, which holds a number and the path once
# more. Standard output is empty, no request is sent and the result is 3, as
# for every state in which the command cannot start (case 45). The line says
# neither that the file has not the awaited shape, which nobody saw, nor
# that there is no policy file, which is there. The words between the file
# and the reason are not pinned. A folder stands in the file's place in both
# runs: root cannot open that either, who reads a file that withholds the
# permission to read.
#   Run 1, a folder named x.json among the committed ruleset files.
#   Run 2, a folder named catalogue-policy.yaml in the policy file's place.
# What stays as it is, case 45 holds: a policy file that is not there, also
# under a root that is a file, reads `no policy file at <path>`, and a
# ruleset file that is read and is no JSON reads `it is no JSON`.
FOLDER_REASON=$(python3 -c 'import errno, os; print(os.strerror(errno.EISDIR))')
[ -n "$FOLDER_REASON" ] || die "case 69: the system's words for a folder opened as a file could not be asked"
expect_not_opened() { # run file: the last run could not start, and its one line names that file and gives the system's reason between brackets; it says neither what is said today nor the error's whole text; four assertions
  [ "$(wc -l < "$SB/stderr")" -eq 1 ] && [ "${ERR#"preflight: "}" != "$ERR" ] && grep -qF -- "$2" <<<"$ERR" && grep -qF -- "($FOLDER_REASON)" <<<"$ERR" && [ -z "$OUT" ] && [ "$RC" -eq 3 ] \
    && pass "$CASE: $1: standard error is one line that names the file and gives the system's reason between brackets; standard output is empty, result 3" \
    || fail "$CASE: $1: standard error is one line that names the file and gives the system's reason between brackets; standard output is empty, result 3" "wanted on standard error one line that begins:" "preflight: " "names the file:" "$2" "and holds the system's reason:" "($FOLDER_REASON)" "standard error:" "${ERR:-(nothing)}" "standard output:" "${OUT:-(nothing)}" "result: $RC"
  expect_no_text "$1: the line says neither that a file has not the awaited shape nor that there is no policy file" err 'has not the awaited shape|it is no JSON|it is no YAML|no policy file'
  expect_no_text "$1: not the error's whole text, and no line for an error of the command's own" err 'Errno|IsADirectoryError|error of its own'
  [ ! -s "$LOG" ] && pass "$CASE: $1: no request sent" \
    || fail "$CASE: $1: no request sent" "the requests of the run:" "$(logged)"
}
begin "69 a file that is there and cannot be opened"
RUN="a folder named x.json among the committed ruleset files"
mkdir "$ROOT/.github/rulesets/x.json" || die "case 69: the folder could not be laid out"
run
expect_not_opened "$RUN" ".github/rulesets/x.json"
base
RUN="a folder in the policy file's place"
rm "$ROOT/catalogue-policy.yaml" && mkdir "$ROOT/catalogue-policy.yaml" || die "case 69: the folder could not be laid out"
run
expect_not_opened "$RUN" "$ROOT/catalogue-policy.yaml"

# 71: names are folded for the letters A to Z alone. GitHub takes the name of
# a secret without regard to case (case 48); what it does with a letter
# outside ASCII is not known here, so the command folds none of them: two
# names that differ in such a letter are two names. A wider folding could
# call a secret held that GitHub keeps apart from the one declared.
#   One run. build.yml declares two secrets more, and GitHub holds for each
#   a name that Unicode's own folding takes for the same one:
#     declared: A with two dots, `_KEY`      held: a with two dots, `_KEY`
#     declared: `STRASSE_`, a sharp s        held: `STRASSE_SS`
#   Each is missing, with the place to set it, and no line calls it ok; the
#   result is 1. Both names and both answers are made up.
# The letters are written here by their escapes, in the policy file as
# YAML's `"\u00C4_KEY"` and in GitHub's answer as JSON's, and in the lines
# awaited as the bytes of their UTF-8 text, which is how the command prints
# them: this file stays ASCII.
begin "71 names are folded for A to Z alone"
RUN="two secrets declared with a letter outside ASCII, each held under a name that differs in that letter"
policy 's/^    secrets: \[DHI_USERNAME, DHI_TOKEN\]$/    secrets: [DHI_USERNAME, DHI_TOKEN, "\\u00C4_KEY", "STRASSE_\\u00DF"]/' '    secrets: [DHI_USERNAME, DHI_TOKEN, "\u00C4_KEY", "STRASSE_\u00DF"]'
edit_answer "$SECRETS" token '.secrets += [(.secrets[0] | .name = "\u00e4_KEY"), (.secrets[0] | .name = "STRASSE_SS")] | .total_count = (.secrets | length)'
jq -e '[.body.secrets[].name] | index("\u00e4_KEY") != null and index("STRASSE_SS") != null and index("\u00c4_KEY") == null and index("STRASSE_\u00df") == null' "$SB/github/$(key "$SECRETS").token.json" >/dev/null \
  || die "case 71: the repository's secrets could not be changed to hold the two names in their other letters, and those alone"
UMLAUT_SECRET=$(printf '\303\204_KEY'); SHARP_SECRET=$(printf 'STRASSE_\303\237')
NOT_HELD="GitHub holds no secret of this name; set it at https://github.com/acme/cat/settings/secrets/actions"
run
expect_line "$RUN: the first is missing, with the place to set it" "missing   secret $UMLAUT_SECRET (build.yml): $NOT_HELD"
expect_line "$RUN: the second is missing, with the place to set it" "missing   secret $SHARP_SECRET (build.yml): $NOT_HELD"
expect_no_line "$RUN: no line calls the first ok" "secret $UMLAUT_SECRET" ok
expect_no_line "$RUN: no line calls the second ok" "secret $SHARP_SECRET" ok
expect_line "$RUN: a secret declared beside them in the letters A to Z is ok as ever" "ok        secret DHI_TOKEN (renovate.yml, build.yml): GitHub holds it"
expect_went_on "$RUN" 1

# 72: more than one of each. The base state has one environment with a
# secret and one committed ruleset that lets a deploy key through, so no
# case above could tell a command that takes the first of each and stops.
#   One run. The job page, whose environment is github-pages, declares the
#   secret PAGES_TOKEN, and GitHub holds it there: the answer is made up,
#   that of status-data on file under the other environment's path, its one
#   entry under that name. And the committed main_sec.json lets a deploy key
#   through too, with the bypass actor of status-data-writer.json; the
#   governance script compares no bypass actors, so its line stays ok, and
#   GitHub's answer with the token gets that actor as the file does, so the
#   bypass list is still held as committed (case 81).
#   Wanted: a line for each environment's secret, each list of names read
#   once with the token; the deploy keys line names both rulesets, joined
#   with a comma and a space in the order of their files; one line more than
#   the base state has, and the result 0.
begin "72 more than one of each"
run
BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which the run is held against" 0
RUN="two environments with a secret each, two rulesets that let a deploy key through"
PAGES_SECRET_LINE="ok        secret PAGES_TOKEN of environment github-pages (rescan.yml job page): GitHub holds it"
BOTH_KEYS_LINE="ok        deploy keys (ruleset main_sec, status-data-writer; Req 6.71, register row M36): GitHub holds one with write access"
policy 's/^        environment: github-pages$/        environment: github-pages\n        secrets: [PAGES_TOKEN]/' '        secrets: [PAGES_TOKEN]'
jq --indent 1 --arg path "$PAGES_SECRETS" '.path = $path | .body.secrets[0].name = "PAGES_TOKEN"' "$SB/github/$(key "$STATUS_SECRETS").token.json" > "$SB/github/$(key "$PAGES_SECRETS").token.json" \
  || die "case 72: the answer for the secrets of github-pages could not be laid out"
jq --indent 1 '.bypass_actors += [{"actor_id": null, "actor_type": "DeployKey", "bypass_mode": "always"}]' "$SB/base/root/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/main_sec.json" \
  || die "case 72: the committed ruleset main_sec could not be changed to let a deploy key through"
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors += [{"actor_id": null, "actor_type": "DeployKey", "bypass_mode": "always"}]'
run
expect_line "$RUN: the first environment's secret has its line" "$PAGES_SECRET_LINE"
expect_line "$RUN: the second environment's secret has its line" "$STATUS_SECRET_LINE"
expect_read "$RUN: the names of the first environment's secrets read once, with the token" "$PAGES_SECRETS?per_page=100" present
expect_read "$RUN: the names of the second environment's secrets read once, with the token" "$STATUS_SECRETS?per_page=100" present
expect_line "$RUN: the deploy keys line names both rulesets" "$BOTH_KEYS_LINE"
expect_line "$RUN: the ruleset that lets a deploy key through now is ok as before" "$MAIN_SEC_LINE"
[ "$(wc -l < "$SB/stdout")" -eq $(( BASE_LINES + 1 )) ] && pass "$CASE: $RUN: one line more than the base state has" \
  || fail "$CASE: $RUN: one line more than the base state has" "wanted $BASE_LINES line(s) and one more, found $(wc -l < "$SB/stdout"):" "${OUT:-(nothing)}"
expect_went_on "$RUN" 0

# 73: a secret of an environment declared in two spellings that differ in
# case alone is one thing, as a secret of the repository and an environment
# are (case 48, run 2): one line, under the spelling that comes first,
# naming every job that declares it.
#   One run. Below the job status-data, which declares
#   STATUS_DATA_DEPLOY_KEY, a job mirror names the same environment and
#   declares `Status_Data_Deploy_Key`. Wanted: one line for the secret under
#   the first spelling, with both jobs; none under the second; the names of
#   the environment's secrets read once; every other line as in the base
#   state, the environment's own with both jobs; the result 0.
begin "73 a secret of an environment in two spellings"
run
BASE_OUT=$OUT
RUN="two jobs of one environment declare its secret in two spellings"
BOTH_JOBS="rescan.yml job status-data, rescan.yml job mirror"
{ cat "$SB/base/root/catalogue-policy.yaml"
  printf '%s\n' '      mirror:' '        environment: status-data' '        secrets: [Status_Data_Deploy_Key]'; } > "$ROOT/catalogue-policy.yaml"
grep -qx '        secrets: \[STATUS_DATA_DEPLOY_KEY\]' "$ROOT/catalogue-policy.yaml" && grep -qx '        secrets: \[Status_Data_Deploy_Key\]' "$ROOT/catalogue-policy.yaml" && [ "$(grep -cx '        environment: status-data' "$ROOT/catalogue-policy.yaml")" -eq 2 ] \
  || die "case 73: the policy file could not be changed to declare the environment's secret in two spellings"
run
expect_line "$RUN: one line for the secret, under the first spelling, naming both jobs" "ok        secret STATUS_DATA_DEPLOY_KEY of environment status-data ($BOTH_JOBS): GitHub holds it"
expect_no_line "$RUN: no line for the secret under the second spelling" "secret Status_Data_Deploy_Key of environment status-data"
expect_read "$RUN: the names of the environment's secrets read once, with the token" "$STATUS_SECRETS?per_page=100" present
expect_output_of "$RUN: every other line as in the base state, the environment's own with both jobs; result 0" "${BASE_OUT//"(rescan.yml job status-data)"/"($BOTH_JOBS)"}" 0

# 74: Dependabot alerts off, on a 404 that names a permission. A 404 is one
# of the two awaited answers of the alerts read, and an awaited status
# decides before any header is looked at: `X-Accepted-GitHub-Permissions`
# counts only on an answer that is none of the awaited ones (case 35), and
# answers that are fine carry it too (the page's 200 on file). So where the
# repository read, sent without a token, was answered 200, such a 404 says
# what every 404 says there: the alerts are off.
#   One run: the base state, whose repository read is a 200, with the 404
#   of case 33 to the alerts read and on it the header of the measured
#   refusal on file, `x-accepted-github-permissions: administration=read`.
#   That 404 with that header is made up. Wanted: the line of case 33,
#   missing with the place to switch them on; no line that calls the alerts
#   not read; the permission named nowhere; the read sent once; result 1.
begin "74 Dependabot alerts off, on a 404 that names a permission"
RUN="a 404 that carries the permission header, for a repository GitHub shows"
jq -e '.status == 200' "$SB/github/$(key repos/acme/cat).anon.json" >/dev/null || die "case 74: the base state's repository read without a token is no 200"
answer "$ALERTS" token 404 '{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/repos/repos#check-if-vulnerability-alerts-are-enabled-for-a-repository", "status": "404"}' 'content-type: application/json; charset=utf-8' 'x-accepted-github-permissions: administration=read'
jq -e '.status == 404 and .headers["x-accepted-github-permissions"] == "administration=read"' "$SB/github/$(key "$ALERTS").token.json" >/dev/null \
  || die "case 74: the answer to the alerts read is no 404 that carries x-accepted-github-permissions: administration=read"
run
expect_line "$RUN: missing, they are off, and the place to switch them on" "$ALERTS_OFF"
expect_no_line "$RUN: no line calls the alerts not read" "Dependabot alerts" "not read"
expect_no_text "$RUN: the permission is named nowhere" out 'asks for the permission'
expect_read "$RUN: the alerts read once, with the token" "$ALERTS" present
expect_went_on "$RUN" 1

# 77: two committed files with one ruleset name, in a run where the
# governance script leaves no record. Why each of the two lines is not read
# is known without any record: the other file holds the same name, and the
# script compares one file for each name (case 55). So each line keeps that
# reason, which names the other file and tells a person what to mend, and
# does not fall back on the reason of a missing record (case 41). What no
# other file shares, the other ruleset and reporting, is not read because
# no record can be read.
#   One run: the copy of case 41 beside its stand-in script, which sends
#   nothing, writes no record and ends with 1, and under the root the
#   second file of case 55, branch-rules.json with the name main_sec.
#   Wanted: the two lines of case 55's first run, word for word; the lines
#   of status-data-writer and of reporting with the reason of case 41; no
#   line that calls the ruleset ok or missing; the run goes on, result 2.
#   The bypass list of the first file keeps that file's reason too, on the
#   line between the two (cases 55 and 81).
begin "77 two files with one ruleset name where no record can be read"
[ -x "$GOVERNED/preflight.sh" ] && [ -f "$GOVERNED/check-governance.sh" ] || die "case 77: the copy of case 41 beside its stand-in check-governance.sh is not there"
RUN="the script ends without a record"
governed -
echo 1 > "$GOVERNED/ends"
jq --indent 1 '(.rules[] | select(.type == "pull_request")).parameters.required_approving_review_count = 2' "$ROOT/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/branch-rules.json" \
  || die "case 77: the second file could not be laid out"
run
expect_line "$RUN: the first file's line keeps its reason and names the other file" "$BRANCH_RULES"
expect_line "$RUN: so does the line of the file whose name it shares" "$MAIN_SEC_TWICE"
expect_after "$RUN: the first file's bypass list follows its line directly and keeps that reason" "$BRANCH_RULES" "$BRANCH_RULES_BYPASS"
expect_after "$RUN: the other file's line follows directly, in the order of the file names" "$BRANCH_RULES_BYPASS" "$MAIN_SEC_TWICE"
expect_line "$RUN: the ruleset whose name no other file holds is not read because no record can be read" "not read  ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): $NO_RECORD"
expect_line "$RUN: reporting is not read for that reason too" "not read  private vulnerability reporting (Req 9.2, register row M15): $NO_RECORD"
expect_no_line "$RUN: no line calls the ruleset ok" "ruleset main_sec" ok
expect_no_line "$RUN: no line calls it missing" "ruleset main_sec" missing
expect_went_on "$RUN" 2

# 75: the seconds of a wait, where the answer names them twice or names a
# time that is gone. The seconds are those of `retry-after` plus 5 where the
# answer has one, else `x-ratelimit-reset` less the clock's seconds, plus 5
# (case 39). Two things no case held:
#   Run 1, an answer that carries both. The keys read is answered once with
#   the 429 of case 39, `retry-after: 7`, and on it a reset 300 seconds
#   ahead: `retry-after` counts, the wait is 12 seconds and not about 305.
#   Run 2, a reset that lies in the past. The alerts read is answered once
#   with the 403 of case 39, `x-ratelimit-remaining: 0`, its reset 100
#   seconds ago and no `retry-after`: the wait is 5 seconds, never a
#   negative number and never less than the 5.
# Each is waited out once as in case 39, through its stand-in for `sleep`,
# which notes the seconds it is handed: the line on standard error and
# `sleep` carry those seconds, the read is sent again and counts, standard
# output is the base state's and the result is 0. Both answers are made up.
begin "75 the seconds of a wait"
[ -x "$SB/waits/bin/sleep" ] && [ -n "${SLOWED:-}" ] && [ -n "${SPENT:-}" ] || die "case 75: the stand-in for sleep of case 39 and its two made-up bodies are not there"
run_waiting
BASE_OUT=$OUT
expect_no_wait "the base state, which both runs are held against: sleep never called"
RUN="an answer with retry-after and with a reset far ahead"
AHEAD=$(( $(date -u +%s) + 300 ))
queue repos/acme/cat/keys token 429 "$SLOWED" 'content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 41' "x-ratelimit-reset: $AHEAD" 'retry-after: 7'
run_waiting
expect_one_wait "$RUN" "repos/acme/cat/keys?per_page=100" 12 12 present
base
RUN="a reset that lies in the past"
GONE=$(( $(date -u +%s) - 100 ))
queue "$ALERTS" token 403 "$SPENT" 'content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 0' 'x-ratelimit-used: 5000' "x-ratelimit-reset: $GONE" 'x-ratelimit-resource: core'
run_waiting
expect_one_wait "$RUN" "$ALERTS" 5 5 present

# 76: an answer that breaks off. The answer's head names a length and the
# connection ends before that many bytes of the body came. Python raises
# that where the body is read, as `http.client.IncompleteRead`, an error of
# another family than a connection that fails. It is a read that failed
# like any other (case 38): the lines it serves are `not read`, with
#   no answer from GitHub (<the error's text>)
# as their reason, the read is not sent again, every other line is as in the
# base state, the run goes on to its closing line and the result is 2. It
# is no error of the command's own (case 60).
#   One run: the keys read, with the token, answered 200 with the body on
#   file and a `content-length` of 100000, far more than the body has; the
#   stand-in sends the body and closes the connection. The answer is made
#   up. A line first holds that the stand-in sends it so: curl ends on it
#   with 18, its result for a transfer that ends before its length.
begin "76 an answer that breaks off"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
RUN="a body shorter than the length its answer names"
BROKEN_OFF='^not read  deploy keys \(ruleset status-data-writer; Req 6\.71, register row M36\): (no answer from GitHub \(IncompleteRead\(.+\)\))$'
answer repos/acme/cat/keys token 200 "$(jq -c '.body' "$DATA/keys.token.json")" 'content-type: application/json; charset=utf-8' 'content-length: 100000'
GOT=$(probe "${BEARER[@]}" "$API/repos/acme/cat/keys?per_page=100"; echo "/$?")
[ "$GOT" = "200/18" ] && pass "$CASE: the stand-in sends an answer whose headers name a content-length with that length, and closes the connection where its body ends" \
  || fail "$CASE: the stand-in sends an answer whose headers name a content-length with that length, and closes the connection where its body ends" "wanted of curl the status 200 and the result 18; got: $GOT"
run
expect_line_like "$RUN: the deploy keys are not read, with the error's text in parentheses" "$BROKEN_OFF"
REASON=$(sed -nE "s/$BROKEN_OFF/\1/p" <<<"$OUT" | head -1) # the reason as the run printed it
expect_these_unread "$RUN" "deploy keys" "${REASON:-(the run printed no such line)}"
expect_read "$RUN: the keys read sent once, with the token, and not again" "repos/acme/cat/keys?per_page=100" present
expect_no_text "$RUN: no line of an error of the command's own" err 'stopped by an error of its own'

# 78: the last resort where a stream is closed. A person may start the
# command with standard output or standard error closed (`>&-`, `2>&-`).
# The last resort (case 60) writes to both; where it failed over a closed
# one, Python would print the error it was called for, text and all, and
# end with 1. So it minds neither: the error's text stands nowhere and the
# result is 3.
#   Both runs stop as run 1 of case 60 does, on a proxy setting urllib
#   cannot use, whose text the error holds (`pw-made-up`), at the first
#   read and before a line is printed. They go through the copy of case 45
#   beside its stand-in script, started by a wrapper of one line that
#   closes the one stream and hands over, so `run` still starts them and
#   judges them; nothing of them can leave this machine, as in case 60. A
#   line first holds that each wrapper closes its stream: a shell told to
#   write there fails behind it.
#   Run 1, standard output closed: standard error is the one line of case
#   60, with the error's kind and no text of it, and the result is 3.
#   Run 2, standard error closed: nothing is written anywhere, and the
#   result is 3.
begin "78 the last resort where a stream is closed"
[ -x "$SB/unstarted/preflight.sh" ] && [ -x "$SB/unstarted/check-governance.sh" ] || die "case 78: the copy of case 45 beside the stand-in check-governance.sh is not there"
BAD_PROXY="http:/u:pw-made-up@127.0.0.1:1"
mkdir -p "$SB/closed"
printf '%s\n' '#!/bin/sh' '# What it is handed, started with standard output closed.' 'exec "$@" >&-' > "$SB/closed/out.sh"
printf '%s\n' '#!/bin/sh' '# What it is handed, started with standard error closed.' 'exec "$@" 2>&-' > "$SB/closed/err.sh"
chmod +x "$SB/closed/out.sh" "$SB/closed/err.sh" || die "case 78: the two wrappers could not be laid out"
"$SB/closed/out.sh" sh -c 'echo x' >/dev/null 2>&1; NO_OUT=$?
"$SB/closed/err.sh" sh -c 'echo x >&2' >/dev/null 2>&1; NO_ERR=$?
sh -c 'echo x; echo x >&2' >/dev/null 2>&1; BOTH_OPEN=$?
[ "$NO_OUT" -ne 0 ] && [ "$NO_ERR" -ne 0 ] && [ "$BOTH_OPEN" -eq 0 ] && pass "$CASE: each wrapper closes its stream: a shell that writes there fails behind it, and ends with 0 where both are open" \
  || fail "$CASE: each wrapper closes its stream: a shell that writes there fails behind it, and ends with 0 where both are open" "results: standard output closed $NO_OUT, standard error closed $NO_ERR, both open $BOTH_OPEN"
ARGS=("$SB/unstarted/preflight.sh" acme/cat "$ROOT")
RUN="standard output closed"
CMD="$SB/closed/out.sh"
run DHC_GITHUB_API=https://127.0.0.1:1 https_proxy="$BAD_PROXY" HTTPS_PROXY="$BAD_PROXY" no_proxy= NO_PROXY=
expect_stopped "$RUN" ValueError 'pw-made-up|http:/u|no authority'
RUN="standard error closed"
CMD="$SB/closed/err.sh"
run DHC_GITHUB_API=https://127.0.0.1:1 https_proxy="$BAD_PROXY" HTTPS_PROXY="$BAD_PROXY" no_proxy= NO_PROXY=
CMD=$PREFLIGHT; ARGS=(acme/cat "$ROOT")
[ ! -s "$SB/stdout" ] && [ ! -s "$SB/stderr" ] && pass "$CASE: $RUN: nothing is written anywhere, so the error's text stands nowhere" \
  || fail "$CASE: $RUN: nothing is written anywhere, so the error's text stands nowhere" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
expect_rc "$RUN: result 3" 3

# 79: over https the command behaves as over http. GitHub is asked over
# https, and every case above speaks plain http to the stand-in. Python's
# urllib handles an answer in one place for each of the two schemes, so what
# holds for one need not hold for the other. Over https too an answer is
# handed back as it is: a redirect is not followed, and an answer outside
# 200 to 299 is an answer with its status, not an error that reads as no
# answer at all.
#   The listener: the stand-in's program started once more, speaking TLS,
#   over the same answers and with a log of its own, on another port of
#   127.0.0.1; it is ended with the case. Its certificate the case makes
#   with `openssl`: a key of its own, valid one day, for the address
#   127.0.0.1 as the subject's alternative name, signed with that key. Key
#   and certificate lie in the sandbox and go with it. The command is told
#   to trust the certificate through SSL_CERT_FILE, given as an absolute
#   path: the command starts check-governance.sh from `/`, and that script
#   reads over the same address and must find the file too. Nothing here
#   switches verification off. While the runs go over https, $LOG names the
#   listener's log, so the helpers read that one; the plain listener's log
#   must stay empty throughout.
#   Footing: curl, trusting that certificate alone, gets through to the
#   listener; without it curl ends with 60, its result for a certificate it
#   cannot verify, and nothing reaches the listener.
#   Run 1, the command without SSL_CERT_FILE: it does not trust the
#   listener. The first secret's line is `not read` and names the failed
#   verification, no line is ok or missing, no request is sent at all, and
#   the result is 2.
#   Run 2, the base state: standard output is the base state's over http,
#   line for line, standard error is empty, the result is 0; the governance
#   script's read of reporting came over TLS.
#   Run 3, the secrets read, with the token, answered 301 with a Location
#   on another path of the same listener, where the secrets are on file
#   (run 1 of case 44): the three secrets are not read, in the redirect's
#   words, and nothing is sent to the path named, with or without the token.
#   Run 4, the alerts read answered 404 (case 33), the repository read 200:
#   the alerts are missing, they are off, and no line says `no answer`.
# Without `openssl` on the PATH no run is made and the case fails, by name.
begin "79 over https as over http"
if ! command -v openssl >/dev/null 2>&1; then
  fail "$CASE: openssl is there to make the listener's certificate with" "no openssl on PATH; no run of this case was made"
else
  TLS_DIR="$SB/tls"; CERT="$TLS_DIR/cert.pem"; PLAIN_LOG=$LOG
  mkdir -p "$TLS_DIR"
  printf '%s\n' '[req]' 'distinguished_name = subject' 'x509_extensions = extensions' 'prompt = no' '[subject]' 'CN = 127.0.0.1' \
    '[extensions]' 'subjectAltName = IP:127.0.0.1' 'basicConstraints = critical, CA:FALSE' 'keyUsage = critical, digitalSignature, keyEncipherment' \
    'extendedKeyUsage = serverAuth' 'subjectKeyIdentifier = hash' > "$TLS_DIR/openssl.cnf"
  openssl req -x509 -newkey rsa:2048 -nodes -days 1 -config "$TLS_DIR/openssl.cnf" -keyout "$TLS_DIR/key.pem" -out "$CERT" >"$TLS_DIR/openssl.log" 2>&1 \
    || die "case 79: openssl made no certificate: $(cat "$TLS_DIR/openssl.log")"
  : > "$TLS_DIR/log"
  python3 "$SB/server.py" "$SB/github" "$TLS_DIR/log" "$TLS_DIR/port" "$TOKEN" "$CERT" "$TLS_DIR/key.pem" >"$TLS_DIR/server.log" 2>&1 &
  OVER_TLS=$!
  trap 'kill "$SERVER" "$OVER_TLS" 2>/dev/null; rm -rf "$SB"' EXIT
  for _ in $(seq 50); do [ -s "$TLS_DIR/port" ] && break; sleep 0.1; done
  [ -s "$TLS_DIR/port" ] || die "case 79: the listener that speaks TLS did not start: $(cat "$TLS_DIR/server.log")"
  HTTPS_API="https://127.0.0.1:$(cat "$TLS_DIR/port")"
  run
  BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
  expect_went_on "the base state over http, which every run here is held against" 0
  LOG="$TLS_DIR/log"; : > "$PLAIN_LOG"
  GOT="$(curl -s -o /dev/null --max-time 10 --cacert "$CERT" -w '%{http_code}' "$HTTPS_API/probe"; echo "/$?")"
  NOTED=$(cat "$LOG")
  GOT="$GOT $(curl -s -o /dev/null --max-time 10 -w '%{http_code}' "$HTTPS_API/probe"; echo "/$?") $(wc -l < "$LOG" | tr -d ' ')"
  [ "$GOT" = "404/0 000/60 1" ] && [ "$NOTED" = "GET /probe auth=none headers=bad" ] && [ "$HTTPS_API" != "${API/http:/https:}" ] \
    && pass "$CASE: footing: a listener that speaks TLS, on another port of 127.0.0.1, answers curl where curl trusts its certificate, and curl refuses it without" \
    || fail "$CASE: footing: a listener that speaks TLS, on another port of 127.0.0.1, answers curl where curl trusts its certificate, and curl refuses it without" "the stand-in: $API, the listener: $HTTPS_API" "wanted of curl with the certificate the status 404 and the result 0, without it no status and the result 60, and one request noted in all; got: $GOT" "wanted it to note: GET /probe auth=none headers=bad; it noted:" "${NOTED:-(nothing)}"
  RUN="the command without the certificate file"
  run DHC_GITHUB_API="$HTTPS_API" env -u SSL_CERT_FILE
  expect_line_like "$RUN: the first secret is not read, and the reason names the failed verification" '^not read  secret DHI_USERNAME \(renovate\.yml, build\.yml\): no answer from GitHub \(.*CERTIFICATE_VERIFY_FAILED.*\)$'
  expect_no_text "$RUN: no line is ok or missing" out '^(ok|missing) '
  [ ! -s "$LOG" ] && [ ! -s "$PLAIN_LOG" ] && pass "$CASE: $RUN: no request is sent, to either listener" \
    || fail "$CASE: $RUN: no request is sent, to either listener" "the listener that speaks TLS noted:" "$(logged)" "the plain listener noted:" "$(cat "$PLAIN_LOG")"
  expect_went_on "$RUN" 2
  RUN="the base state"
  run DHC_GITHUB_API="$HTTPS_API" SSL_CERT_FILE="$CERT"
  expect_output_of "$RUN: standard output as over http, line for line, result 0" "$BASE_OUT" 0
  [ -z "$ERR" ] && pass "$CASE: $RUN: standard error is empty" || fail "$CASE: $RUN: standard error is empty" "standard error:" "$ERR"
  expect_read "$RUN: the secrets read came over TLS, once, with the token" "$SECRETS?per_page=100" present
  expect_read "$RUN: the governance script's read of reporting came over TLS, once, without a token" "$REPORTING" none
  base
  RUN="a read with the token moved to another path"
  answer repositories/1296269/actions/secrets token 200 "$(jq -c '.body' "$DATA/secrets.token.json")"
  moved "$SECRETS" token 301 "$HTTPS_API/repositories/1296269/actions/secrets?per_page=100"
  run DHC_GITHUB_API="$HTTPS_API" SSL_CERT_FILE="$CERT"
  expect_these_unread "$RUN" "secret DHI_USERNAME" "GitHub answered 301 $NOT_FOLLOWED" "secret DHI_TOKEN" "GitHub answered 301 $NOT_FOLLOWED" "secret RENOVATE_TOKEN" "GitHub answered 301 $NOT_FOLLOWED"
  expect_no_read "$RUN: no request to the address the answer names, with or without the token" "repositories/1296269/actions/secrets"
  expect_read "$RUN: the read sent once, with the token" "$SECRETS?per_page=100" present
  base
  RUN="the alerts read answered 404"
  answer "$ALERTS" token 404 '{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/repos/repos#check-if-vulnerability-alerts-are-enabled-for-a-repository", "status": "404"}' 'content-type: application/json; charset=utf-8'
  run DHC_GITHUB_API="$HTTPS_API" SSL_CERT_FILE="$CERT"
  expect_line "$RUN: missing, they are off, and the place to switch them on" "$ALERTS_OFF"
  expect_no_text "$RUN: no line says that no answer came" out 'no answer from GitHub'
  expect_read "$RUN: the alerts read sent once, with the token" "$ALERTS" present
  expect_went_on "$RUN" 1
  [ ! -s "$PLAIN_LOG" ] && pass "$CASE: nothing reached the plain listener in any run over https" \
    || fail "$CASE: nothing reached the plain listener in any run over https" "the plain listener noted:" "$(cat "$PLAIN_LOG")"
  LOG=$PLAIN_LOG
  kill "$OVER_TLS" 2>/dev/null; wait "$OVER_TLS" 2>/dev/null
  kill -0 "$OVER_TLS" 2>/dev/null && fail "$CASE: the listener that speaks TLS has ended with the case" "it still runs, as process $OVER_TLS" \
    || pass "$CASE: the listener that speaks TLS has ended with the case"
  trap 'kill "$SERVER" 2>/dev/null; rm -rf "$SB"' EXIT
fi

# 81: the bypass list of each committed ruleset. A ruleset holds a list of
# who may push past it, `bypass_actors`. The daily rescan pushes its status
# data with a deploy key, and that push passes only because the ruleset
# status-data-writer lets a deploy key through. The governance script does
# not compare that list: GitHub shows it to no reader without a token. So
# the command reads each committed ruleset once more, with the token, and
# prints one more line for it, directly after the ruleset's own (one line,
# wrapped here):
#   ok        bypass list of ruleset main_sec (.github/rulesets/main_sec.json;
#             Req 9.8, register row M15): GitHub holds it as committed
# The thing is `bypass list of ruleset <name>`, and what needs it is what the
# ruleset's own line names. The read is `repos/<repo>/rulesets/<id>`, awaited
# 200, by the id the governance script's record names for that ruleset and
# never by an id the committed file may hold: in a copy of a repository the
# files still hold the ids of the original. This case holds the lists that
# GitHub holds as committed. That the closing line counts these lines is
# case 34's, that they are not read without a token case 36's, and that a
# ruleset which is not read has a bypass list that is not read for the same
# reason cases 41, 55 and 77's.
#   Footing: the stand-in answers each ruleset's detail to a reader with the
#   token with a bypass list, the one the committed file holds, and to a
#   reader without one with none at all. Both answers are measured ones.
#   Run 1, the base state: both lines, ok, each directly after its ruleset's
#   own line; each detail read once with the token and once without, which
#   is the governance script's read; GitHub's list of rulesets still read
#   once, without a token, so the ids are the record's; result 0.
#   Run 2, GitHub holds main_sec under another id than its committed file
#   names (made up: 40716271, in GitHub's list and as the path of both
#   answers for its detail): the line is ok, the read with the token goes to
#   that id, and no request goes to the id the file names.
#   Run 3, a third ruleset as this repository has one, status-data, whose
#   bypass list is empty in its file and at GitHub: committed here, listed by
#   GitHub, and answered with the token as measured. Its two lines are ok
#   and stand after the others, in the order of the file names: an empty
#   list is a list that was read, and GitHub holds it as committed.
begin "81 the bypass list of each committed ruleset"
GOT=""
for NAME in main_sec status-data-writer; do
  DETAIL=$(jq -r '.path' "$DATA/ruleset-$NAME.anon.json")
  GOT+="$NAME: without a token $(probe "$API/$DETAIL") $(jq -c 'has("bypass_actors")' "$SB/probe" 2>&1),"
  GOT+=" with it $(probe "${BEARER[@]}" "$API/$DETAIL") $(jq -c '[.bypass_actors[] | [.actor_type, .actor_id, .bypass_mode]] | sort' "$SB/probe" 2>&1),"
  GOT+=" committed $(jq -c '[.bypass_actors[] | [.actor_type, .actor_id, .bypass_mode]] | sort' "$ROOT/.github/rulesets/$NAME.json" 2>&1)"$'\n'
done
WANT='main_sec: without a token 200 false, with it 200 [["RepositoryRole",5,"always"]], committed [["RepositoryRole",5,"always"]]
status-data-writer: without a token 200 false, with it 200 [["DeployKey",null,"always"]], committed [["DeployKey",null,"always"]]
'
[ "$GOT" = "$WANT" ] && pass "$CASE: footing: the stand-in answers each ruleset's detail with the token with the bypass list its committed file holds, and without a token with none" \
  || fail "$CASE: footing: the stand-in answers each ruleset's detail with the token with the bypass list its committed file holds, and without a token with none" "wanted:" "$WANT" "got:" "$GOT"
RUN="the base state"
run
expect_line "$RUN: the first ruleset's bypass list is ok, GitHub holds it as committed" "$MAIN_SEC_BYPASS_LINE"
expect_line "$RUN: the second ruleset's bypass list is ok" "$WRITER_BYPASS_LINE"
expect_after "$RUN: the first one's line stands directly after that ruleset's own line" "$MAIN_SEC_LINE" "$MAIN_SEC_BYPASS_LINE"
expect_after "$RUN: the second one's line stands directly after that ruleset's own line" "$WRITER_LINE" "$WRITER_BYPASS_LINE"
expect_bypass_read "$RUN: the first ruleset's detail read once with the token, and once without by the governance script" "$MAIN_SEC_DETAIL"
expect_bypass_read "$RUN: the second ruleset's detail read once with the token, and once without" "$WRITER_DETAIL"
expect_read "$RUN: GitHub's list of rulesets still read once, without a token: the ids are the record's" "$RULESETS" none
expect_went_on "$RUN" 0
base
RUN="GitHub holds a ruleset under another id than its committed file names"
OTHER_ID=40716271; OTHER_DETAIL="$RULESETS/$OTHER_ID"
jq -e '.id == 20716271' "$ROOT/.github/rulesets/main_sec.json" >/dev/null && [ "$MAIN_SEC_DETAIL" = "$RULESETS/20716271" ] \
  || die "case 81: the committed main_sec.json and GitHub's answer on file no longer share the id 20716271"
for CRED in anon token; do
  edit_answer "$RULESETS" "$CRED" "map(if .name == \"main_sec\" then .id = $OTHER_ID else . end)"
done
renamed "$MAIN_SEC_DETAIL" "$OTHER_DETAIL"
for CRED in anon token; do
  edit_answer "$OTHER_DETAIL" "$CRED" ".id = $OTHER_ID"
done
run
expect_line "$RUN: the ruleset's own line is ok, read by the governance script under GitHub's id" "$MAIN_SEC_LINE"
expect_after "$RUN: its bypass list is ok, directly after it" "$MAIN_SEC_LINE" "$MAIN_SEC_BYPASS_LINE"
expect_bypass_read "$RUN: the detail read once with the token under the id GitHub's list names, and once without" "$OTHER_DETAIL"
expect_no_read "$RUN: no request to the id the committed file names" "$MAIN_SEC_DETAIL"
expect_went_on "$RUN" 0
base
RUN="a third ruleset whose bypass list is empty, in its file and at GitHub"
THIRD_DETAIL=$(jq -r '.path' "$DATA/ruleset-status-data.token.third.json"); THIRD_ID=${THIRD_DETAIL##*/}
THIRD_LINE="ok        ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed"
THIRD_BYPASS_LINE="ok        bypass list of ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed"
cat > "$ROOT/.github/rulesets/status-data.json" <<'JSON'
{
 "name": "status-data",
 "target": "branch",
 "enforcement": "active",
 "conditions": {"ref_name": {"include": ["refs/heads/status-data"], "exclude": []}},
 "rules": [{"type": "deletion"}, {"type": "non_fast_forward"}],
 "bypass_actors": []
}
JSON
variant ruleset-status-data.token.third
answer "$THIRD_DETAIL" anon 200 "$(jq -c '.body | del(.bypass_actors, .current_user_can_bypass)' "$DATA/ruleset-status-data.token.third.json")"
for CRED in anon token; do
  edit_answer "$RULESETS" "$CRED" ". + [$(another_ruleset status-data "$THIRD_ID")]"
done
jq -e '.status == 200 and .body.bypass_actors == []' "$SB/github/$(key "$THIRD_DETAIL").token.json" >/dev/null \
  && jq -e '.status == 200 and (.body | has("bypass_actors") | not)' "$SB/github/$(key "$THIRD_DETAIL").anon.json" >/dev/null \
  || die "case 81: the third ruleset's detail is not laid out with an empty bypass list for a reader with the token and none for one without"
run
expect_after "$RUN: its own line, ok, stands after the two lines of the ruleset before it, in the order of the file names" "$WRITER_BYPASS_LINE" "$THIRD_LINE"
expect_after "$RUN: its bypass list is ok, directly after it: an empty list was read, and GitHub holds it as committed" "$THIRD_LINE" "$THIRD_BYPASS_LINE"
expect_after "$RUN: public follows directly" "$THIRD_BYPASS_LINE" "$PUBLIC_LINE"
expect_bypass_read "$RUN: its detail read once with the token, and once without by the governance script" "$THIRD_DETAIL"
expect_line "$RUN: the first ruleset's bypass list is ok as before" "$MAIN_SEC_BYPASS_LINE"
expect_line "$RUN: the second ruleset's bypass list is ok as before" "$WRITER_BYPASS_LINE"
expect_went_on "$RUN" 0

# 82: a bypass list GitHub holds otherwise than the committed file. That is
# the state the line is there for: a copy of this repository whose ruleset
# status-data-writer lets no deploy key through, so the daily rescan's push
# of its status data is turned away. Both lists were read, so this is a
# verdict: the line says missing, words both sides and names the place where
# a person edits the ruleset, the one a ruleset's own line names where its
# rules differ (one line, wrapped here):
#   missing   bypass list of ruleset status-data-writer
#             (.github/rulesets/status-data-writer.json; Req 9.8, register
#             row M15): committed DeployKey (always), live none; edit it at
#             https://github.com/acme/cat/settings/rules
# A list is worded as its entries, each `<actor_type>`, then ` <actor_id>`
# where the id is not null, then ` (<bypass_mode>)`, joined with a comma and
# a space; an empty list is `none`. The entries stand sorted, whatever their
# order in the file or in the answer: by `actor_type`, then by `actor_id`
# with null first and the ids as numbers, then by `bypass_mode`. An entry
# that stands twice is worded twice, and twice is not once.
# In each run that is missing: the line stands directly after the ruleset's
# own line, which keeps its state and its words; no line calls the bypass
# list ok or not read; every other line is as in the base run, and there are
# as many lines; the closing line's numbers are the counts of the lines
# above it; the result is 1. Every live list here is made up from the two
# measured answers with the token; the committed files are the sandbox's.
#   Run 1, the live list of status-data-writer is empty, the deploy key gone:
#   `committed DeployKey (always), live none`. The read is sent once.
#   Run 2, the live list of main_sec holds one entry more, with an id, behind
#   the measured one (made up: `Integration`, 12345, `always`): the committed
#   side as it is, the live side with both, the new one first.
#   Run 3, the same actor in another `bypass_mode`, `pull_request` where the
#   file says `always`: both sides name the actor, each with its mode.
#   Run 4, the same two entries in another order, in the file and at GitHub:
#   that is no difference. Standard output is the base run's, result 0.
#   Run 5, an entry twice in the live list and once in the file: missing,
#   the live side worded with the entry twice.
#   Run 6, the committed list of main_sec is empty, `"bypass_actors": []`,
#   and the live one is the measured one: `committed none, live ...`.
#   Run 7, the order of the words: a live list of five entries, answered in
#   no order, among them one without an id beside two with ids of the same
#   `actor_type`, 99 and 12345, and one actor in two modes.
#   Run 8, the missing list of run 1 beside a read that is refused (the
#   alerts, as in case 35): what is missing outweighs what is not read, the
#   result is 1 (case 37).
#   Run 9, a text of GitHub's answer reaches the line: an `actor_type` that
#   carries a line feed and a made-up `ok` line behind it, as in case 57. The
#   line is one line with a space where the break was; no line stands there
#   for the made-up secret.
expect_bypass_differs() { # run name committed live: the run held against the base run of case 82 ($BASE_OUT, $BASE_LINES): the bypass list of the ruleset of that name is missing, with both sides in these words and the place to edit it, directly after the ruleset's own line as the base run printed it; no line calls it ok or not read; every other line is as the base run printed it, and there are as many lines; the run went on to its end, and its result is 1
  local run=$1 thing="bypass list of ruleset $2" own was head differs line lost=""
  own=$(THING="ruleset $2" awk 'index($0, "ok        " ENVIRON["THING"] " (") == 1' <<<"$BASE_OUT")
  was=$(THING="$thing" awk 'index($0, "ok        " ENVIRON["THING"] " (") == 1' <<<"$BASE_OUT")
  head=${was#ok        }; head=${head%%"): "*}
  differs="missing   $head): committed $3, live $4; edit it at https://github.com/acme/cat/settings/rules"
  expect_line "$run: missing, with both sides worded, and the place to edit it" "$differs"
  expect_after "$run: the line stands directly after the ruleset's own line, which keeps its state and its words" "${own:-(the base run printed no ok line for the ruleset)}" "$differs"
  expect_no_line "$run: no line calls the bypass list ok" "$thing" ok
  expect_no_line "$run: no line calls it not read" "$thing" "not read"
  while IFS= read -r line; do
    [ "$(things_of <<<"$line")" != "$thing" ] || continue
    [ "$(grep -cxF -- "$line" <<<"$OUT")" -eq 1 ] || lost+="$line"$'\n'
  done < <(grep -v '^preflight: ' <<<"$BASE_OUT")
  [ -z "$lost" ] && pass "$CASE: $run: every other line as in the base state" \
    || fail "$CASE: $run: every other line as in the base state" "wanted each of these lines, once:" "${lost%$'\n'}" "standard output:" "${OUT:-(nothing)}" "standard error:" "${ERR:-(nothing)}"
  [ "$(wc -l < "$SB/stdout")" -eq "$BASE_LINES" ] && pass "$CASE: $run: as many lines as the base state" \
    || fail "$CASE: $run: as many lines as the base state" "wanted $BASE_LINES line(s), the closing line among them, found $(wc -l < "$SB/stdout"):" "${OUT:-(nothing)}"
  expect_went_on "$run" 1
}
[ -n "${ALERTS_REFUSED:-}" ] && [ -n "${MADE_UP:-}" ] || die "case 82: a line of case 35 or the made-up line of case 57 is not there"
begin "82 a bypass list GitHub holds otherwise"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which every run here is held against" 0
RUN="the live list lacks the deploy key"
edit_answer "$WRITER_DETAIL" token '.bypass_actors = []'
run
expect_bypass_differs "$RUN" status-data-writer "DeployKey (always)" "none"
expect_bypass_read "$RUN: the ruleset's detail read once with the token, and once without by the governance script" "$WRITER_DETAIL"
base
RUN="the live list holds one entry more, with an id"
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors += [{"actor_id": 12345, "actor_type": "Integration", "bypass_mode": "always"}]'
jq -e '[.body.bypass_actors[].actor_type] == ["RepositoryRole", "Integration"]' "$SB/github/$(key "$MAIN_SEC_DETAIL").token.json" >/dev/null \
  || die "case 82: the live list of main_sec does not hold the measured entry first and the made-up one behind it"
run
expect_bypass_differs "$RUN" main_sec "RepositoryRole 5 (always)" "Integration 12345 (always), RepositoryRole 5 (always)"
base
RUN="the same actor in another bypass mode"
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors[0].bypass_mode = "pull_request"'
run
expect_bypass_differs "$RUN" main_sec "RepositoryRole 5 (always)" "RepositoryRole 5 (pull_request)"
base
RUN="the same entries in another order"
BOTH_ACTORS='[{"actor_id": 12345, "actor_type": "Integration", "bypass_mode": "always"}, {"actor_id": 5, "actor_type": "RepositoryRole", "bypass_mode": "always"}]'
jq --indent 1 --argjson both "$BOTH_ACTORS" '.bypass_actors = $both' "$SB/base/root/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/main_sec.json" \
  || die "case 82: the committed ruleset main_sec could not be given two bypass actors"
edit_answer "$MAIN_SEC_DETAIL" token "(.bypass_actors = ($BOTH_ACTORS | reverse))"
[ "$(jq -c '[.bypass_actors[].actor_type]' "$ROOT/.github/rulesets/main_sec.json") $(jq -c '[.body.bypass_actors[].actor_type]' "$SB/github/$(key "$MAIN_SEC_DETAIL").token.json")" = '["Integration","RepositoryRole"] ["RepositoryRole","Integration"]' ] \
  || die "case 82: the file and GitHub's answer do not hold the same two entries in two orders"
run
expect_output_of "$RUN: no difference: standard output as in the base state, result 0" "$BASE_OUT" 0
base
RUN="an entry twice in the live list and once in the committed one"
edit_answer "$WRITER_DETAIL" token '.bypass_actors += .bypass_actors'
jq -e '.body.bypass_actors | length == 2 and .[0] == .[1]' "$SB/github/$(key "$WRITER_DETAIL").token.json" >/dev/null \
  || die "case 82: the live list of status-data-writer does not hold its one entry twice"
run
expect_bypass_differs "$RUN" status-data-writer "DeployKey (always)" "DeployKey (always), DeployKey (always)"
base
RUN="the committed list is empty and the live one is not"
jq --indent 1 '.bypass_actors = []' "$SB/base/root/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/main_sec.json" \
  || die "case 82: the bypass list of the committed ruleset main_sec could not be emptied"
run
expect_bypass_differs "$RUN" main_sec "none" "RepositoryRole 5 (always)"
base
RUN="five entries, answered in no order"
edit_answer "$WRITER_DETAIL" token '.bypass_actors = [{"actor_id": 99, "actor_type": "Team", "bypass_mode": "pull_request"}, {"actor_id": 12345, "actor_type": "Team", "bypass_mode": "always"}, {"actor_id": 99, "actor_type": "Team", "bypass_mode": "always"}, {"actor_id": null, "actor_type": "DeployKey", "bypass_mode": "always"}, {"actor_id": null, "actor_type": "Team", "bypass_mode": "always"}]'
run
expect_bypass_differs "$RUN" status-data-writer "DeployKey (always)" "DeployKey (always), Team (always), Team 99 (always), Team 99 (pull_request), Team 12345 (always)"
base
RUN="a bypass list that differs beside a read that is refused"
edit_answer "$WRITER_DETAIL" token '.bypass_actors = []'
variant alerts.token.refused
run
expect_line "$RUN: the bypass list is missing, word for word" "missing   bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): committed DeployKey (always), live none; edit it at https://github.com/acme/cat/settings/rules"
expect_line "$RUN: the alerts are not read" "$ALERTS_REFUSED"
expect_went_on "$RUN: what is missing outweighs what is not read" 1
base
RUN="a line feed in an actor_type"
edit_answer "$WRITER_DETAIL" token '.bypass_actors += [{"actor_id": null, "actor_type": "Team\nok        secret MADE_UP (made up): GitHub holds it", "bypass_mode": "always"}]'
run
expect_bypass_differs "$RUN" status-data-writer "DeployKey (always)" "DeployKey (always), Team $MADE_UP (always)"
expect_no_line "$RUN: no line of its own for the made-up secret" "secret MADE_UP"
expect_line_count "$RUN: as many lines as the closing line counts, and that line"

# 83: a bypass list that was not read. The line of a ruleset's bypass list
# is a verdict only where both lists were read (cases 81 and 82). In every
# other state it is `not read` and says why, without a place. No line calls
# that list ok or missing, so a list nobody read is never counted as held;
# the ruleset's own line keeps its state and its words; every other line is
# as in the base run; the result is 2, and 1 where something else is
# missing. Each run also holds the reads: which requests carried the token
# to the detail of a ruleset, whatever its id.
# The read is sent, once, and gives no list (runs 1 to 9):
#   Run 1, GitHub answers 200 and the body holds no `bypass_actors`. The
#   answer is the measured one with the token less the two fields GitHub
#   withholds from a reader without one, so its body is the body on file for
#   such a reader. GitHub withholds the list from this token; the line says
#   that and names no permission, though the answer carries the permission
#   header, as every 200 of this read does: which right GitHub asks for the
#   list is not measured (one line, wrapped here).
#     not read  bypass list of ruleset status-data-writer
#               (.github/rulesets/status-data-writer.json; Req 9.8, register
#               row M15): GitHub answered without the bypass list (no
#               bypass_actors), so it withholds the list from this token
#   Run 2, the same answer for a ruleset whose committed list is empty. An
#   answer without the list is no empty list: not read, and never ok.
#   Run 3, a refusal, 403 with the permission header: the words of case 35.
#   Run 4, a 500 with a message. Run 5, a 404: a failed read and no verdict,
#   so the list is not missing. Both in the words of case 38.
#   Run 6, a redirect, 301 to another path of the stand-in, which holds the
#   detail with its list for either reader: not followed, in the words of
#   case 44, and no request reaches the address named.
#   Run 7, the rate limit spent in an answer that names no reset: the words
#   of case 40, and the read is not sent again.
#   Run 8, no answer: the words of case 38, Python's text in the parentheses
#   not pinned.
#   Run 9, run 1 beside a thing that is missing (issues off, case 27): what
#   is missing outweighs what is not read, the result is 1.
# No read is sent, since the record names no one live ruleset for the name
# (runs 10 to 16):
#   Runs 10 and 11, GitHub holds none of the name, then two (case 21). The
#   ruleset's own line is missing in the words of case 21, and its bypass
#   list says that for this reason none was read (one line, wrapped here).
#     not read  bypass list of ruleset main_sec
#               (.github/rulesets/main_sec.json; Req 9.8, register row M15):
#               GitHub holds none or several active rulesets of this name,
#               so no bypass list was read
#   No request with the token goes to the detail of any ruleset but the
#   other one's: none under the id the committed file names, none under
#   either id GitHub's list names.
#   Runs 12 to 16, the states whose lines cases 41, 55 and 77 hold, where
#   the bypass list's line carries the reason of the ruleset's own line.
#   Here one such line stands for the state, and the reads are held.
#   Run 12, the governance script could not read GitHub's list of rulesets:
#   no request with the token to any ruleset's detail. Run 13, it could not
#   read the detail of main_sec: none to that detail. Run 14, two committed
#   files hold the name main_sec: none to that ruleset's detail.
#   Run 15, the copy of case 41 beside its stand-in script, which writes no
#   record: no request with the token to any ruleset's detail. Run 16, the
#   same copy with a record whose first entry names a live ruleset and
#   whose second is in none of the states the script writes. The whole
#   record is judged before any of its lines is printed, so no bypass list
#   is read on the word of a record that is then not believed.
WITHHELD="GitHub answered without the bypass list (no bypass_actors), so it withholds the list from this token"
NO_ONE_LIVE="not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds none or several active rulesets of this name, so no bypass list was read"
expect_details_with_token() { # label [path]...: the requests that carried the token to the detail of a ruleset, whatever its id, are these, one to each path named, and no other; with no path, there is none
  local label=$1 got want=""; shift
  got=$(grep -E "^GET /$RULESETS/[0-9]+(\?[^ ]*)? auth=present\$" "$LOG" | sort)
  [ $# -eq 0 ] || want=$(printf 'GET /%s auth=present\n' "$@" | sort)
  [ "$got" = "$want" ] && pass "$CASE: $label" \
    || fail "$CASE: $label" "wanted these requests with the token to the detail of a ruleset, and no other:" "${want:-(none)}" "all requests of the run:" "$(logged)"
}
expect_no_one_live() { # run: what runs 10 and 11 of case 83 hold: the own line of main_sec missing as case 21 words it; directly after it the line of its bypass list, not read, in the words of $NO_ONE_LIVE; then the other ruleset's two lines as the base state has them; no line calls that bypass list ok or missing; the run went on to its end, and its result is 1
  expect_line "$1: the ruleset's own line is missing, in the words of case 21" "$MAIN_SEC_LACKING"
  expect_after "$1: its bypass list stands directly after it, not read, and says that for this reason none was read" "$MAIN_SEC_LACKING" "$NO_ONE_LIVE"
  expect_after "$1: the other ruleset's line, ok, follows directly" "$NO_ONE_LIVE" "$WRITER_LINE"
  expect_after "$1: the other ruleset's bypass list, ok, follows that" "$WRITER_LINE" "$WRITER_BYPASS_LINE"
  expect_neither "$1" "bypass list of ruleset main_sec"
  expect_went_on "$1" 1
}
[ -n "${MAIN_SEC_LACKING:-}" ] && [ -n "${ISSUES_OFF:-}" ] && [ -n "${SPENT:-}" ] && [ -n "${BY_SCRIPT:-}" ] && [ -n "${NO_RECORD:-}" ] && [ -n "${MAIN_SEC_TWICE_BYPASS:-}" ] && [ -n "${NOT_FOLLOWED:-}" ] \
  || die "case 83: a line or an answer of cases 21, 27, 39, 41, 44 or 55 is not there"
[ -x "$GOVERNED/preflight.sh" ] && [ -f "$GOVERNED/check-governance.sh" ] || die "case 83: the copy of case 41 beside its stand-in check-governance.sh is not there"
begin "83 a bypass list that was not read"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which every run here is held against" 0
expect_details_with_token "the base state: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
RUN="a 200 without the bypass list"
edit_answer "$WRITER_DETAIL" token 'del(.bypass_actors, .current_user_can_bypass)'
jq -e '.status == 200 and .headers["x-accepted-github-permissions"] == "metadata=read; rulesets=read"' "$SB/github/$(key "$WRITER_DETAIL").token.json" >/dev/null \
  && [ "$(jq -c '.body | keys' "$SB/github/$(key "$WRITER_DETAIL").token.json")" = "$(jq -c '.body | keys' "$SB/github/$(key "$WRITER_DETAIL").anon.json")" ] \
  || die "case 83: the answer with the token is no 200 with the permission header and the keys of the answer without a token"
run
expect_these_unread "$RUN" "bypass list of ruleset status-data-writer" "$WITHHELD"
expect_no_text "$RUN: no line names a permission" out 'permission'
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="a 200 without the bypass list, where the committed list is empty"
jq --indent 1 '.bypass_actors = []' "$SB/base/root/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/main_sec.json" \
  || die "case 83: the bypass list of the committed ruleset main_sec could not be emptied"
edit_answer "$MAIN_SEC_DETAIL" token 'del(.bypass_actors, .current_user_can_bypass)'
run
expect_these_unread "$RUN" "bypass list of ruleset main_sec" "$WITHHELD"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="a refusal that names the permission"
answer "$WRITER_DETAIL" token 403 '{"message": "Resource not accessible by personal access token", "documentation_url": "https://docs.github.com/rest/repos/rules#get-a-repository-ruleset", "status": "403"}' \
  'x-accepted-github-permissions: metadata=read; rulesets=read' 'x-ratelimit-remaining: 4893' 'x-ratelimit-limit: 5000' 'content-type: application/json; charset=utf-8'
run
expect_these_unread "$RUN" "bypass list of ruleset status-data-writer" "GitHub answered 403 and asks for the permission metadata=read; rulesets=read"
expect_details_with_token "$RUN: the refused read sent once, and the other ruleset's" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="a 500 with a message"
answer "$WRITER_DETAIL" token 500 '{"message": "Server Error", "documentation_url": "https://docs.github.com/rest/repos/rules#get-a-repository-ruleset", "status": "500"}' 'content-type: application/json; charset=utf-8'
run
expect_these_unread "$RUN" "bypass list of ruleset status-data-writer" "GitHub answered 500 (Server Error)"
expect_details_with_token "$RUN: the failed read sent once and not again" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="a 404"
answer "$WRITER_DETAIL" token 404 '{"message": "Not Found", "documentation_url": "https://docs.github.com/rest/repos/rules#get-a-repository-ruleset", "status": "404"}' 'content-type: application/json; charset=utf-8'
run
expect_these_unread "$RUN" "bypass list of ruleset status-data-writer" "GitHub answered 404 (Not Found)"
expect_details_with_token "$RUN: the read sent once and not again" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="the read moved to another path"
MOVED_TO="repositories/1296269/rulesets/${WRITER_DETAIL##*/}"
for CRED in anon token; do
  answer "$MOVED_TO" "$CRED" 200 "$(jq -c '.body' "$SB/github/$(key "$WRITER_DETAIL").$CRED.json")"
done
moved "$WRITER_DETAIL" token 301 "$API/$MOVED_TO"
run
expect_these_unread "$RUN" "bypass list of ruleset status-data-writer" "GitHub answered 301 $NOT_FOLLOWED"
expect_no_read "$RUN: no request to the address the answer names, with or without the token" "$MOVED_TO"
expect_details_with_token "$RUN: the read sent once and not again" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="the rate limit spent, no reset named"
answer "$WRITER_DETAIL" token 403 "$SPENT" 'content-type: application/json; charset=utf-8' 'x-ratelimit-limit: 5000' 'x-ratelimit-remaining: 0' 'x-ratelimit-used: 5000' 'x-ratelimit-resource: core'
run
expect_these_unread "$RUN" "bypass list of ruleset status-data-writer" "GitHub's rate limit is spent and the answer names no reset"
expect_details_with_token "$RUN: the read sent once and not again" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="no answer"
no_answer "$WRITER_DETAIL" token
run
UNANSWERED=$(sed -n 's/^not read  bypass list of ruleset status-data-writer ([^)]*): \(no answer from GitHub (..*)\)$/\1/p' <<<"$OUT" | head -1) # the reason as the run printed it, the error's text in its parentheses
expect_these_unread "$RUN" "bypass list of ruleset status-data-writer" "${UNANSWERED:-no answer from GitHub (<the text of the error>)}"
expect_details_with_token "$RUN: the read sent once and not again" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="a bypass list that was not read beside a thing that is missing"
edit_answer "$WRITER_DETAIL" token 'del(.bypass_actors, .current_user_can_bypass)'
edit_answer repos/acme/cat anon '.has_issues = false'
run
expect_line "$RUN: the bypass list is not read, word for word" "not read  bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): $WITHHELD"
expect_line "$RUN: the issues are missing" "$ISSUES_OFF"
expect_went_on "$RUN: what is missing outweighs what is not read" 1
base
RUN="GitHub holds none of that name"
edit_answer "$RULESETS" anon 'map(select(.name != "main_sec"))'
run
expect_no_one_live "$RUN"
expect_details_with_token "$RUN: no request with the token to the detail of any ruleset but the other one's" "$WRITER_DETAIL"
base
RUN="GitHub holds two of that name"
edit_answer "$RULESETS" anon '. + [.[] | select(.name == "main_sec") | .id += 1]'
run
expect_no_one_live "$RUN"
expect_details_with_token "$RUN: no request with the token to the detail of any ruleset but the other one's" "$WRITER_DETAIL"
base
RUN="the script could not read the list of rulesets"
answer "$RULESETS" anon 500 '{"message": "Server Error"}'
run
expect_line "$RUN: the bypass list of the first ruleset carries the reason of its own line (case 41)" "not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): $BY_SCRIPT"
expect_line "$RUN: so does that of the second" "not read  bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): $BY_SCRIPT"
expect_details_with_token "$RUN: no request with the token to any ruleset's detail"
base
RUN="the script could not read the detail of one ruleset"
answer "$MAIN_SEC_DETAIL" anon 500 '{"message": "Server Error"}'
run
expect_line "$RUN: its bypass list carries the reason of its own line (case 41)" "not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): $BY_SCRIPT"
expect_details_with_token "$RUN: no request with the token to that detail; the other ruleset's is read" "$WRITER_DETAIL"
base
RUN="two committed files with one name"
jq --indent 1 '(.rules[] | select(.type == "pull_request")).parameters.required_approving_review_count = 2' "$ROOT/.github/rulesets/main_sec.json" > "$ROOT/.github/rulesets/branch-rules.json" \
  || die "case 83: the second file could not be laid out"
run
expect_line "$RUN: the bypass list carries the reason of the file's own line (case 55)" "$MAIN_SEC_TWICE_BYPASS"
expect_details_with_token "$RUN: no request with the token to the detail of the ruleset of that name; the other ruleset's is read" "$WRITER_DETAIL"
RUN="the script writes no record"
governed -
echo 1 > "$GOVERNED/ends"
run
expect_line "$RUN: the bypass list carries the reason of its own line (case 41)" "not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): $NO_RECORD"
expect_details_with_token "$RUN: no request with the token to any ruleset's detail"
RUN="a record that names a live ruleset and cannot be read further on"
governed '(.rulesets[] | select(.name == "status-data-writer") | .live_id) = null'
jq -e '[.rulesets[] | [.name, .ok, .live_id]] == [["main_sec", true, 20716271], ["status-data-writer", true, null]]' "$GOVERNED/record" >/dev/null \
  || die "case 83: the record does not hold main_sec with its live id first and then status-data-writer, ok without one"
run
expect_line "$RUN: the bypass list of the ruleset named first is not read, since no record can be read" "not read  bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): $NO_RECORD"
expect_line "$RUN: so is that of the second" "not read  bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): $NO_RECORD"
expect_details_with_token "$RUN: no request with the token to any ruleset's detail, the first one's either"

# 84: a bypass list of another shape. A list is held against the other only
# where both are lists of objects that each hold an `actor_type`, a text, an
# `actor_id`, a whole number or null, and a `bypass_mode`, a text. A list or
# an entry of any other shape is no verdict: the line is `not read` and
# names what is off, never ok and never missing; every other line is as in
# the base run, and the result is 2. Every answer here is made up from the
# two measured answers with the token; no answer of such a shape was
# measured.
# GitHub's answer (runs 1 to 7; the read is sent once with the token; two
# shapes in a run, one in each ruleset's answer; the reason is the one of
# case 53, `GitHub's answer has not the awaited shape (<what is off>)`):
#   Run 1, `bypass_actors` is null, and a text. A key that is there with
#   another value than a list is a shape, not a list withheld (case 83).
#   Run 2, `bypass_actors` is an object; and an entry of the list is a text.
#   Run 3, an entry is a number, behind the measured entry; and an entry is
#   null.
#   Run 4, an entry without `actor_type`; and an `actor_type` that is a
#   number.
#   Run 5, an `actor_id` that is the text "5" where the file says 5; and an
#   entry without `bypass_mode`.
#   Run 6, an `actor_id` with a fraction, 5.0 where the file says 5; and a
#   `bypass_mode` that is null. The answer is written as a text, since not
#   every jq keeps the fraction of 5.0.
#   Run 7, an `actor_id` that is true where the file says 1. Python takes
#   5.0 and true to be equal to 5 and 1, so a command that held the values
#   against each other as they came would call the lists of runs 6 and 7
#   equal, and the line ok.
# The committed file:
#   Runs 8 and 9, a file without `bypass_actors`. GitHub's answer without a
#   token has no such key either, so such a file may be an export that
#   withheld the list; it says nothing of what the list should be, and a
#   file that asks for none writes `"bypass_actors": []`. The line is not
#   read and says so, `the committed file holds no bypass list (no
#   bypass_actors), so none was read`, and no request with the token goes
#   to that ruleset's detail: in run 8 where GitHub holds the measured list
#   (never missing), in run 9 where GitHub's list is empty (never ok).
#   Runs 10 and 11, an entry that holds its `actor_type` and lacks another
#   key, or holds it as another kind. The command starts, as it starts on
#   every file whose entries name their `actor_type`; the line is not read
#   and names the file and the key, and no request with the token goes to
#   that ruleset's detail (one line, wrapped here):
#     not read  bypass list of ruleset status-data-writer
#               (.github/rulesets/status-data-writer.json; Req 9.8, register
#               row M15): .github/rulesets/status-data-writer.json has not
#               the awaited shape (bypass_actors[0].actor_id is absent)
#   Run 10, the `DeployKey` entry without `actor_id`, which GitHub holds as
#   null, and the other file's entry without `bypass_mode`. The deploy keys
#   line, which that file asks for by its `actor_type`, is as in the base
#   run. Run 11, an `actor_id` that is the text "5", and a `bypass_mode`
#   that is true.
#   Runs 12 to 14, what stays a state in which the command cannot start,
#   result 3 and no request (case 45, which holds a `bypass_actors` that is
#   an object): an entry that is a text; an entry without `actor_type`; an
#   `actor_type` that is a number.
NO_LIST_IN_FILE="the committed file holds no bypass list (no bypass_actors), so none was read"
MAIN_SEC_LIST="bypass list of ruleset main_sec"
WRITER_LIST="bypass list of ruleset status-data-writer"
committed_list() { # name filter: the committed file of the ruleset of that name is the base state's, changed by the jq filter
  jq --indent 1 "$2" "$SB/base/root/.github/rulesets/$1.json" > "$ROOT/.github/rulesets/$1.json" || die "case 84: the committed ruleset $1 could not be changed: $2"
}
[ -n "${SHAPE:-}" ] || die "case 84: the shape reason of case 53 is not there"
begin "84 a bypass list of another shape"
run
BASE_OUT=$OUT; BASE_LINES=$(wc -l < "$SB/stdout")
expect_went_on "the base state, which every run here is held against" 0
RUN="GitHub's list is null, and a text"
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors = null'
edit_answer "$WRITER_DETAIL" token '.bypass_actors = "none"'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$SHAPE (bypass_actors is null)" "$WRITER_LIST" "$SHAPE (bypass_actors is \"none\")"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="GitHub's list is an object, and an entry is a text"
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors = {"RepositoryRole": 5}'
edit_answer "$WRITER_DETAIL" token '.bypass_actors = ["DeployKey"]'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$SHAPE (bypass_actors is {\"RepositoryRole\":5})" "$WRITER_LIST" "$SHAPE (bypass_actors[0] is \"DeployKey\")"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="an entry of GitHub's list is a number, and one is null"
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors += [5]'
edit_answer "$WRITER_DETAIL" token '.bypass_actors = [null]'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$SHAPE (bypass_actors[1] is 5)" "$WRITER_LIST" "$SHAPE (bypass_actors[0] is null)"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="an entry of GitHub's list without actor_type, and an actor_type that is a number"
edit_answer "$MAIN_SEC_DETAIL" token 'del(.bypass_actors[0].actor_type)'
edit_answer "$WRITER_DETAIL" token '.bypass_actors[0].actor_type = 7'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$SHAPE (bypass_actors[0].actor_type is absent)" "$WRITER_LIST" "$SHAPE (bypass_actors[0].actor_type is 7)"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="an actor_id of GitHub's list that is a text, and an entry without bypass_mode"
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors[0].actor_id = "5"'
edit_answer "$WRITER_DETAIL" token 'del(.bypass_actors[0].bypass_mode)'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$SHAPE (bypass_actors[0].actor_id is \"5\")" "$WRITER_LIST" "$SHAPE (bypass_actors[0].bypass_mode is absent)"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="an actor_id of GitHub's list with a fraction, and a bypass_mode that is null"
WITH_FRACTION=$(jq -c '.body' "$SB/github/$(key "$MAIN_SEC_DETAIL").token.json" | sed 's/"actor_id":5,/"actor_id":5.0,/')
[ "$(grep -o '"actor_id":5\.0,' <<<"$WITH_FRACTION")" = '"actor_id":5.0,' ] && [ "$(jq -c '.bypass_actors[0].actor_id' "$ROOT/.github/rulesets/main_sec.json")" = 5 ] \
  || die "case 84: the answer does not hold the actor_id 5.0 once, or the committed file does not say 5"
answer_text "$MAIN_SEC_DETAIL" token 200 "$WITH_FRACTION" 'content-type: application/json; charset=utf-8'
edit_answer "$WRITER_DETAIL" token '.bypass_actors[0].bypass_mode = null'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$SHAPE (bypass_actors[0].actor_id is 5.0)" "$WRITER_LIST" "$SHAPE (bypass_actors[0].bypass_mode is null)"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="an actor_id of GitHub's list that is true, where the file says 1"
committed_list main_sec '.bypass_actors[0].actor_id = 1'
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors[0].actor_id = true'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$SHAPE (bypass_actors[0].actor_id is true)"
expect_details_with_token "$RUN: each ruleset's detail read once with the token" "$MAIN_SEC_DETAIL" "$WRITER_DETAIL"
base
RUN="a committed file without bypass_actors, GitHub's list as measured"
committed_list main_sec 'del(.bypass_actors)'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$NO_LIST_IN_FILE"
expect_details_with_token "$RUN: no request with the token to that ruleset's detail; the other ruleset's is read" "$WRITER_DETAIL"
base
RUN="a committed file without bypass_actors, GitHub's list empty"
committed_list main_sec 'del(.bypass_actors)'
edit_answer "$MAIN_SEC_DETAIL" token '.bypass_actors = []'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" "$NO_LIST_IN_FILE"
expect_details_with_token "$RUN: no request with the token to that ruleset's detail; the other ruleset's is read" "$WRITER_DETAIL"
base
RUN="a committed entry without actor_id, and one without bypass_mode"
committed_list status-data-writer 'del(.bypass_actors[0].actor_id)'
committed_list main_sec 'del(.bypass_actors[0].bypass_mode)'
jq -e '.bypass_actors == [{"actor_type": "DeployKey", "bypass_mode": "always"}]' "$ROOT/.github/rulesets/status-data-writer.json" >/dev/null \
  && jq -e '.body.bypass_actors == [{"actor_id": null, "actor_type": "DeployKey", "bypass_mode": "always"}]' "$SB/github/$(key "$WRITER_DETAIL").token.json" >/dev/null \
  || die "case 84: the committed DeployKey entry does not lack its actor_id alone, or GitHub's entry does not hold it as null"
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" ".github/rulesets/main_sec.json has not the awaited shape (bypass_actors[0].bypass_mode is absent)" \
  "$WRITER_LIST" ".github/rulesets/status-data-writer.json has not the awaited shape (bypass_actors[0].actor_id is absent)"
expect_details_with_token "$RUN: no request with the token to either ruleset's detail"
base
RUN="a committed actor_id that is a text, and a committed bypass_mode that is true"
committed_list main_sec '.bypass_actors[0].actor_id = "5"'
committed_list status-data-writer '.bypass_actors[0].bypass_mode = true'
run
expect_these_unread "$RUN" "$MAIN_SEC_LIST" ".github/rulesets/main_sec.json has not the awaited shape (bypass_actors[0].actor_id is \"5\")" \
  "$WRITER_LIST" ".github/rulesets/status-data-writer.json has not the awaited shape (bypass_actors[0].bypass_mode is true)"
expect_details_with_token "$RUN: no request with the token to either ruleset's detail"
base
committed_list status-data-writer '.bypass_actors = ["DeployKey"]'
run
expect_no_start "a committed bypass list with an entry that is a text" "preflight: .github/rulesets/status-data-writer.json has not the awaited shape (bypass_actors[0] is \"DeployKey\")"
base
committed_list main_sec 'del(.bypass_actors[0].actor_type)'
run
expect_no_start "a committed entry without actor_type" "preflight: .github/rulesets/main_sec.json has not the awaited shape (bypass_actors[0].actor_type is absent)"
base
committed_list main_sec '.bypass_actors[0].actor_type = 7'
run
expect_no_start "a committed entry whose actor_type is a number" "preflight: .github/rulesets/main_sec.json has not the awaited shape (bypass_actors[0].actor_type is 7)"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all preflight tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
