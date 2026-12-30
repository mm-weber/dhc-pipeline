#!/usr/bin/env bash
# Tests for scripts/admit-renovate.sh: whether a Renovate pull request changes
# nothing but digest lines of the catalogue's own images under chart/, each the
# digest the registry states for its tag, or nothing but a patch of definitions
# compiled from source, each as the refresh writes it and as its origin states
# it (Req 3.5, 3.18, 3.19).
#
# Every case works in a real temporary git repository; nothing uses the
# network, and neither the user's nor the system's git configuration is read.
# crane is a stub on PATH: it records its calls and answers from $SB/registry;
# $SB/failing says how many first calls fail for a reference, and while $SB/hang
# exists a call waits, after it has written $SB/waiting. git is the real one but
# for ls-remote, which is recorded and answered from $SB/refs. curl is the real
# one, recorded, for file:// alone: GitHub's statements are the tree $SB/api.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ADMIT="$HERE/admit-renovate.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE RENOVATE_AUTHOR
REAL_GIT=$(command -v git) REAL_CURL=$(command -v curl)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
BOT=renovate-bot@example.invalid
NS=ghcr.io/mm-weber/dhc

fresh() { # a sandbox with a repository on branch main that holds the policy file, and the stubs
  SB=$(mktemp -d); REPO="$SB/repo"
  git init -q -b main "$REPO"
  git -C "$REPO" config user.name test
  git -C "$REPO" config user.email test@example.invalid
  printf 'verification:\n  registry: %s\n' "$NS" > "$REPO/catalogue-policy.yaml"
  mkdir "$SB/bin"
  : > "$SB/crane.log"; : > "$SB/registry"; : > "$SB/failing"
  cat > "$SB/bin/crane" <<'STUB'
#!/usr/bin/env bash
SB="$(cd "$(dirname "$0")/.." && pwd)"
printf 'crane %s\n' "$*" >> "$SB/crane.log"
[ $# -eq 2 ] && [ "$1" = digest ] || { echo "stub: unexpected crane $*" >&2; exit 2; }
for ((i = 0; i < 300; i++)); do
  [ -e "$SB/hang" ] || break
  : > "$SB/waiting"; sleep 0.1
done
fails=$(awk -v ref="$2" '$1 == ref { print $2 }' "$SB/failing")
if [ "$(grep -cxF "crane digest $2" "$SB/crane.log")" -le "${fails:-0}" ]; then
  echo "Error: GET $2: unexpected status code 503 Service Unavailable" >&2; exit 1
fi
awk -v ref="$2" '$1 == ref { print $2; found = 1 } END { exit !found }' "$SB/registry" ||
  { echo "Error: GET $2: MANIFEST_UNKNOWN: manifest unknown" >&2; exit 1; }
STUB
  : > "$SB/git.log"; : > "$SB/curl.log"; : > "$SB/refs"; mkdir "$SB/api"
  cat > "$SB/bin/git" <<STUB
#!/usr/bin/env bash
[ "\${1:-}" = ls-remote ] || exec "$REAL_GIT" "\$@"
printf 'git %s\n' "\$*" >> "$SB/git.log"
awk -v url="\${2:-}" -v ref="\${3:-}" '\$1 == url && \$2 == ref { print \$3 "\t" ref }' "$SB/refs"
STUB
  cat > "$SB/bin/curl" <<STUB
#!/usr/bin/env bash
url="\${!#}"
printf 'curl %s\n' "\$url" >> "$SB/curl.log"
[[ "\$url" == file://* ]] || { echo "stub: unexpected curl \$url" >&2; exit 2; }
exec "$REAL_CURL" "\$@"
STUB
  chmod +x "$SB/bin/crane" "$SB/bin/git" "$SB/bin/curl"
}
commit() { # <message> [author e-mail] -> everything in the checkout committed, unsigned
  git -C "$REPO" add -A && git -C "$REPO" -c commit.gpgsign=false commit -q \
    --author="author <${2:-test@example.invalid}>" -m "$1"
}
states() { # <image:tag> <64 hex digits>: the registry states that digest for the tag
  printf '%s sha256:%s\n' "$1" "$2" >> "$SB/registry"
}
run() { # <base> <head>: admit-renovate.sh on the clone, called from outside it; RC, OUT, ERR, VERDICT
  # An empty BOT leaves RENOVATE_AUTHOR unset.
  OUT=$(cd "$SB" && PATH="$SB/bin:$PATH" DHC_RETRY_RESTS="0 0 0" DHC_GITHUB_API="file://$SB/api" env ${BOT:+"RENOVATE_AUTHOR=$BOT"} \
    "$ADMIT" "$REPO" "$1" "$2" "$SB/verdict.json" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
  VERDICT=$(cat "$SB/verdict.json" 2>/dev/null)
}
got() { # -> what the last run left, for a failure message
  printf '%s\n' "got rc=$RC, verdict file: ${VERDICT:-(none)}" "stdout: ${OUT:-(nothing)}" \
    "stderr: ${ERR:-(nothing)}" "crane calls:" "$(cat "$SB/crane.log")" \
    "tag listings:" "$(cat "$SB/git.log")" "statements read:" "$(cat "$SB/curl.log")"
}

# 1: #566's real diff: one commit by the bot replaces the digests of
#    cert-manager's three images, the tags stay (Req 3.18). The base branch got a
#    later commit in another file, so the change is the one since the merge base,
#    and the checkout stands on main, so it holds the old digests. The registry
#    states each new digest for its tag: "approve" for the head commit, no
#    reasons, and one question for each image.
fresh
VALUES=chart/cert-manager/config/values-hardened.yaml
TAG=1.21.3-alpine3.23
mkdir -p "$REPO/chart/cert-manager/config"
cert_manager() { # <controller> <webhook> <cainjector> -> the values file with these digests
  cat <<YAML
crds:
  enabled: true

# --- controller (top-level image + pod securityContext) ---
image:
  repository: $NS/cert-manager-controller
  tag: $TAG
  digest: sha256:$1
securityContext:
  runAsUser: 65532

# --- webhook ---
webhook:
  image:
    repository: $NS/cert-manager-webhook
    tag: $TAG
    digest: sha256:$2
  securityContext:
    runAsUser: 65532

# --- cainjector ---
cainjector:
  image:
    repository: $NS/cert-manager-cainjector
    tag: $TAG
    digest: sha256:$3
  securityContext:
    runAsUser: 65532
YAML
}
controller=c0bc3f2c2909aeb924f8b5b933fd458ec546d0d17e71b88bcf40aed54250d897
webhook=687f4ff1bc766cff132bd8067344e3af8b70df1bfad39234af5409ae9ffbfb57
cainjector=f0f95d5d626db3885ef070dc33df61cffe2ac79ce1da0a1aefa4dd4bd8b72564
cert_manager cd55806449dff666eea82686d1a250625fe182413877b9fb7a0de1e95b5cf6de \
  a10f1bd0e55a5d315555ba93e61befb37d9971d420630944b198ccec785bda1d \
  f1797676cce8daa739e7fb48e700d02a36d9eff054a9262cfe9b05dde2c7ec3c > "$REPO/$VALUES"
printf 'before\n' > "$REPO/other.txt"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
cert_manager "$controller" "$webhook" "$cainjector" > "$REPO/$VALUES"
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
printf 'after\n' > "$REPO/other.txt"
commit "a later commit on the base branch"
states "$NS/cert-manager-controller:$TAG" "$controller"
states "$NS/cert-manager-webhook:$TAG" "$webhook"
states "$NS/cert-manager-cainjector:$TAG" "$cainjector"
head=$(git -C "$REPO" rev-parse renovate)
run "$(git -C "$REPO" rev-parse main)" "$head"
want_calls="crane digest $NS/cert-manager-cainjector:$TAG
crane digest $NS/cert-manager-controller:$TAG
crane digest $NS/cert-manager-webhook:$TAG"
label="three digest lines, each as the registry states it: exit 0, approve for the head, each image asked once"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" '. == {verdict: "approve", head: $h, reasons: []}' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ "$(LC_ALL=C sort "$SB/crane.log")" = "$want_calls" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict approve, head $head, no reasons, crane calls in any order:" "$want_calls" "$(got)"

# 2: the other spelling, as valkey's and grafana's charts write it: registry and
#    repository on lines of their own, the digest on the tag. #497's real diff:
#    the 64 hex digits alone differ (Req 3.18). The registry is asked for the
#    three parts put together, without the digest.
fresh
VALUES=chart/valkey/config/values-hardened.yaml
TAG=9.1.3-alpine3.23-compat
mkdir -p "$REPO/chart/valkey/config"
valkey() { # <64 hex digits> -> the values file with this digest
  cat <<YAML
# the digest rides on the tag
image:
  registry: ghcr.io
  repository: mm-weber/dhc/valkey
  tag: $TAG@sha256:$1

podSecurityContext:
  runAsNonRoot: true
YAML
}
digest=b97a59f74c71011407a4fdc7ea6aef142f48506ad2d967905cccbecf97791a44
valkey d98475002e53bfe49ba976f7c49e3b21c1294bdcc5f7f7be706460e54ce78d07 > "$REPO/$VALUES"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
valkey "$digest" > "$REPO/$VALUES"
commit "the digest on the tag replaced" "$BOT"
git -C "$REPO" checkout -q main
states "$NS/valkey:$TAG" "$digest"
head=$(git -C "$REPO" rev-parse renovate)
run "$(git -C "$REPO" rev-parse main)" "$head"
want_calls="crane digest $NS/valkey:$TAG"
label="a digest on the tag, registry and repository apart: exit 0, approve for the head, the image asked once"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" '. == {verdict: "approve", head: $h, reasons: []}' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ "$(cat "$SB/crane.log")" = "$want_calls" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict approve, head $head, no reasons, crane calls:" "$want_calls" "$(got)"

# 3: #504's real line: the tag moves from 9.1.3 to 9.2.2 and its digest with it.
#    The registry states the new digest for the new tag, so the line is true and
#    still not admitted (Req 3.19). The reason names the file and the line in the
#    head's file, in the verdict and on stdout; the registry is not asked.
fresh
mkdir -p "$REPO/chart/valkey/config"
TAG=9.1.3-alpine3.23-compat
valkey b97a59f74c71011407a4fdc7ea6aef142f48506ad2d967905cccbecf97791a44 > "$REPO/$VALUES"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
TAG=9.2.2-alpine3.23-compat
digest=850727a68aa81e55296dde7372b0a6026f9e795c0d1df4d1e2523d60d833b589
valkey "$digest" > "$REPO/$VALUES"
commit "the tag and its digest replaced" "$BOT"
git -C "$REPO" checkout -q main
states "$NS/valkey:$TAG" "$digest"
head=$(git -C "$REPO" rev-parse renovate)
run "$(git -C "$REPO" rev-parse main)" "$head"
reason="the tag changes; 3.12 admits a digest alone"
label="the tag changes with its digest: exit 0, not-admitted naming file, line and reason, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" --arg f "$VALUES" --arg r "$reason" \
    '. == {verdict: "not-admitted", head: $h, reasons: [{file: $f, line: 5, reason: $r}]}' <<<"$VERDICT" >/dev/null 2>&1 \
  && grep -F "$reason" <<<"$OUT" | grep -qE "${VALUES}[^0-9]+5[^0-9]" \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, one reason, also on stdout, no crane call:" \
    "$VALUES line 5: $reason" "$(got)"

# 4: a made-up change: the bot's commit also sets replicas from 1 to 2 beside a
#    digest update that is right in itself. The file is admitted, that line is
#    not (Req 3.19): one reason names it, and the right digest line gets none.
fresh
mkdir -p "$REPO/chart/valkey/config"
TAG=9.1.3-alpine3.23-compat
digest=b97a59f74c71011407a4fdc7ea6aef142f48506ad2d967905cccbecf97791a44
{ valkey d98475002e53bfe49ba976f7c49e3b21c1294bdcc5f7f7be706460e54ce78d07; echo "replicas: 1"; } > "$REPO/$VALUES"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
{ valkey "$digest"; echo "replicas: 2"; } > "$REPO/$VALUES"
commit "the digest and the replicas" "$BOT"
git -C "$REPO" checkout -q main
states "$NS/valkey:$TAG" "$digest"
head=$(git -C "$REPO" rev-parse renovate)
run "$(git -C "$REPO" rev-parse main)" "$head"
label="another line beside a right digest line: exit 0, not-admitted naming that line alone, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" --arg f "$VALUES" '.verdict == "not-admitted" and .head == $h
    and [.reasons[] | [.file, .line]] == [[$f, 9]] and (.reasons[0].reason | strings != "")' <<<"$VERDICT" >/dev/null 2>&1 \
  && grep -qE "${VALUES}[^0-9]+9[^0-9]" <<<"$OUT" \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, one reason, also on stdout, no crane call:" \
    "$VALUES line 9" "$(got)"

# 5: #412's shape: the bot raises a version in scripts/install-tool.sh, a file no
#    chart-pin manager reads. The file as a whole is refused (Req 3.19): one
#    reason with the file and no line, and stdout names the file without a "null"
#    in the line's place.
fresh
mkdir "$REPO/scripts"
helm() { # <version> -> the script with this version
  printf '#!/usr/bin/env bash\n# renovate: datasource=github-releases depName=helm/helm\nHELM_VERSION="%s"\n' "$1"
}
helm 4.3.2 > "$REPO/scripts/install-tool.sh"
chmod +x "$REPO/scripts/install-tool.sh"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
helm 4.3.3 > "$REPO/scripts/install-tool.sh"
commit "a tool's version raised" "$BOT"
git -C "$REPO" checkout -q main
head=$(git -C "$REPO" rev-parse renovate)
run "$(git -C "$REPO" rev-parse main)" "$head"
reason="3.12 admits a chart's values file alone"
label="a file that is no chart's values file: exit 0, not-admitted naming the file without a line, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" --arg r "$reason" \
    '. == {verdict: "not-admitted", head: $h, reasons: [{file: "scripts/install-tool.sh", line: null, reason: $r}]}' \
    <<<"$VERDICT" >/dev/null 2>&1 \
  && grep -F "$reason" <<<"$OUT" | grep -qF scripts/install-tool.sh && [[ $OUT != *null* ]] \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, one reason with line null, no crane call, on stdout without null:" \
    "scripts/install-tool.sh: $reason" "$(got)"

# 6: a made-up change to docker.io/library/redis, an image outside the declared
#    namespace, once in each spelling. The digests alone change and the registry
#    states both, so the namespace is the sole reason (Req 3.18, 3.19).
#    (a) Each digest line is named with the namespace. (b) The commit also sets
#    verification.registry to docker.io/library: the namespace is the base
#    commit's, so the lines are refused with the same reason. (c) A name that only
#    begins like the namespace is outside it. (d) A path that leaves the
#    namespace by ".." is never approved.
fresh
mkdir -p "$REPO/chart/one" "$REPO/chart/two/config"
hex() { # <digit> -> 64 of it
  printf "$1%.0s" {1..64}
}
redis() { # <digit of the first digest> <digit of the second>: both values files with these digests
  printf 'image:\n  repository: docker.io/library/redis\n  tag: 8.0.0\n  digest: sha256:%s\n' \
    "$(hex "$1")" > "$REPO/chart/one/values.yaml"
  printf 'replicas: 1\nimage:\n  registry: docker.io\n  repository: library/redis\n  tag: "8.0.0@sha256:%s"\n' \
    "$(hex "$2")" > "$REPO/chart/two/config/values-hardened.yaml"
}
redis a b
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
redis c c
commit "both digests replaced" "$BOT"
git -C "$REPO" checkout -q -b widened main
redis c c
printf 'verification:\n  registry: docker.io/library\n' > "$REPO/catalogue-policy.yaml"
commit "both digests and the namespace replaced" "$BOT"
git -C "$REPO" checkout -q main
states docker.io/library/redis:8.0.0 "$(hex c)"
main=$(git -C "$REPO" rev-parse main)
want=$(jq -cn --arg r "the image is outside $NS" '[{file: "chart/one/values.yaml", line: 4, reason: $r},
  {file: "chart/two/config/values-hardened.yaml", line: 5, reason: $r}]')
head=$(git -C "$REPO" rev-parse renovate)
run "$main" "$head"
label="images outside the namespace, in both spellings: exit 0, not-admitted naming each line and the namespace, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" --argjson w "$want" \
    '.verdict == "not-admitted" and .head == $h and (.reasons | sort_by(.file)) == $w' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, no crane call, these reasons:" "$want" "$(got)"
head=$(git -C "$REPO" rev-parse widened)
: > "$SB/crane.log"
run "$main" "$head"
label="the same commit widens the namespace for itself: not-admitted, the base commit's namespace holds, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" --argjson w "$want" \
    '.verdict == "not-admitted" and .head == $h and ($w - .reasons) == []' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, no crane call, among the reasons:" "$want" "$(got)"

elsewhere() { # <image> <branch>: a pull request that changes this image's digest alone; the registry states the new one
  git -C "$REPO" checkout -q main
  printf 'image:\n  repository: %s\n  tag: 8.0.0\n  digest: sha256:%s\n' "$1" "$(hex a)" > "$REPO/chart/one/values.yaml"
  commit "the merge base"
  git -C "$REPO" checkout -q -b "$2"
  sed -i "s/sha256:.*/sha256:$(hex c)/" "$REPO/chart/one/values.yaml"
  commit "the digest replaced" "$BOT"
  git -C "$REPO" checkout -q main
  states "$1:8.0.0" "$(hex c)"
  : > "$SB/crane.log"
  head=$(git -C "$REPO" rev-parse "$2")
  run "$(git -C "$REPO" rev-parse main)" "$head"
}
elsewhere "$NS-other/redis" neighbour
want=$(jq -cn --arg r "the image is outside $NS" '[{file: "chart/one/values.yaml", line: 4, reason: $r}]')
label="a name that only begins like the namespace: exit 0, not-admitted naming the line and the namespace, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" --argjson w "$want" '. == {verdict: "not-admitted", head: $h, reasons: $w}' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, no crane call, these reasons:" "$want" "$(got)"
elsewhere "$NS/../../evil/x" dots
label="a path that leaves the namespace by ..: exit 0, not-admitted, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" '.verdict == "not-admitted" and .head == $h' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, no crane call" "$(got)"

# 7: the change of case 1, and the registry states another digest for the
#    webhook's tag alone (Req 3.19). The run fails with exit 1: the verdict and one
#    error on stderr name the line, the digest written, the digest stated and
#    the image with its tag. All three images are asked, so that one mismatch
#    does not hide another.
fresh
VALUES=chart/cert-manager/config/values-hardened.yaml
TAG=1.21.3-alpine3.23
mkdir -p "$REPO/chart/cert-manager/config"
cert_manager "$(hex a)" "$(hex a)" "$(hex a)" > "$REPO/$VALUES"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
cert_manager "$controller" "$webhook" "$cainjector" > "$REPO/$VALUES"
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
states "$NS/cert-manager-controller:$TAG" "$controller"
states "$NS/cert-manager-webhook:$TAG" "$(hex d)"
states "$NS/cert-manager-cainjector:$TAG" "$cainjector"
head=$(git -C "$REPO" rev-parse renovate)
run "$(git -C "$REPO" rev-parse main)" "$head"
want_calls="crane digest $NS/cert-manager-cainjector:$TAG
crane digest $NS/cert-manager-controller:$TAG
crane digest $NS/cert-manager-webhook:$TAG"
reason="the change writes sha256:$webhook, the registry states sha256:$(hex d) for $NS/cert-manager-webhook:$TAG"
error="::error file=$VALUES,line=17::admit-renovate: $reason (Req 3.19)"
label="the registry states another digest for one of three: exit 1, not-admitted and one error naming its line, all three asked"
[ "$RC" -eq 1 ] \
  && jq -e --arg h "$head" --arg f "$VALUES" --arg r "$reason" \
    '. == {verdict: "not-admitted", head: $h, reasons: [{file: $f, line: 17, reason: $r}]}' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ "$(grep '^::error' <<<"$ERR")" = "$error" ] \
  && [ "$(LC_ALL=C sort "$SB/crane.log")" = "$want_calls" ] && pass "$label" \
  || fail "$label" "want rc=1, verdict not-admitted, head $head, one reason with line 17, on stderr:" "$error" \
    "crane calls in any order:" "$want_calls" "$(got)"

# The same change again, two digests differing: neither hides the other.
answers() { # <controller> <webhook> <cainjector>: the registry states these for the three tags, and no call is recorded
  : > "$SB/registry"; : > "$SB/crane.log"; : > "$SB/failing"
  states "$NS/cert-manager-controller:$TAG" "$1"
  states "$NS/cert-manager-webhook:$TAG" "$2"
  states "$NS/cert-manager-cainjector:$TAG" "$3"
}
reasons() { # [<line> <reason>]... -> the list of reasons for the values file, as JSON
  jq -cn --arg f "$VALUES" '[$ARGS.positional | .[range(0; length; 2):][:2] | {file: $f, line: (.[0] | tonumber), reason: .[1]}]' --args "$@"
}
asked() { # <controller> <webhook> <cainjector> -> the calls of crane, each image so many times, sorted
  local name i
  for name in "cainjector $3" "controller $1" "webhook $2"; do
    for ((i = 0; i < ${name#* }; i++)); do echo "crane digest $NS/cert-manager-${name% *}:$TAG"; done
  done
}
check() { # <label> <exit code> <verdict> <reasons> <calls>: runs the change; one ::error for each reason, no other
  local errors
  errors=$(jq -r '.[] | "::error file=\(.file),line=\(.line)::admit-renovate: \(.reason) (Req 3.19)"' <<<"$4" | LC_ALL=C sort)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq "$2" ] \
    && jq -e --arg h "$head" --arg v "$3" --argjson w "$4" \
      '.verdict == $v and .head == $h and (.reasons | sort_by(.line)) == $w' <<<"$VERDICT" >/dev/null 2>&1 \
    && [ "$(grep '^::error' <<<"$ERR" | LC_ALL=C sort)" = "$errors" ] \
    && [ "$(LC_ALL=C sort "$SB/crane.log")" = "$5" ] && pass "$1" \
    || fail "$1" "want rc=$2, verdict $3, head $head, these reasons, each with its ::error:" "$4" \
      "crane calls in any order:" "$5" "$(got)"
}
answers "$(hex d)" "$webhook" "$(hex e)"
check "the registry states another digest for two of three: exit 1, two reasons and two errors" 1 not-admitted \
  "$(reasons 8 "the change writes sha256:$controller, the registry states sha256:$(hex d) for $NS/cert-manager-controller:$TAG" \
    26 "the change writes sha256:$cainjector, the registry states sha256:$(hex e) for $NS/cert-manager-cainjector:$TAG")" \
  "$(asked 1 1 1)"

# 8: the registry cannot be read for the webhook's tag, on case 7's change
#    (Req 3.19). (a) Every attempt fails: one question and three retries, then
#    exit 2 with the line named; the two others are asked once. (b) Two attempts
#    fail and the third states the digest: approved. (c) The controller's digest
#    differs as well: exit 1, and both reasons are given. (d) crane exits 0 and
#    answers nothing, or a text that is no digest: that counts as not read.
unread="origin not read: $NS/cert-manager-webhook:$TAG, after 4 attempts"
answers "$controller" "$webhook" "$cainjector"
echo "$NS/cert-manager-webhook:$TAG 99" > "$SB/failing"
check "the registry fails for one of three on every attempt: exit 2, not-admitted naming its line, asked four times" 2 not-admitted \
  "$(reasons 17 "$unread")" "$(asked 1 4 1)"
answers "$controller" "$webhook" "$cainjector"
echo "$NS/cert-manager-webhook:$TAG 2" > "$SB/failing"
check "the registry fails twice, then states the digest: exit 0, approve, asked three times" 0 approve "[]" "$(asked 1 3 1)"
answers "$(hex d)" "$webhook" "$cainjector"
echo "$NS/cert-manager-webhook:$TAG 99" > "$SB/failing"
check "one digest differs and one cannot be read: exit 1, both reasons" 1 not-admitted \
  "$(reasons 8 "the change writes sha256:$controller, the registry states sha256:$(hex d) for $NS/cert-manager-controller:$TAG" \
    17 "$unread")" "$(asked 1 4 1)"

answers "$controller" "$webhook" "$cainjector"
sed -i '/cert-manager-webhook/s/ .*//' "$SB/registry"
check "crane exits 0 with an empty answer: exit 2, not-admitted, asked four times" 2 not-admitted \
  "$(reasons 17 "$unread")" "$(asked 1 4 1)"
answers "$controller" "$webhook" "$cainjector"
sed -i '/cert-manager-webhook/s/ .*/ not-a-digest/' "$SB/registry"
check "crane exits 0 with a text that is no digest: exit 2, not-admitted, asked four times" 2 not-admitted \
  "$(reasons 17 "$unread")" "$(asked 1 4 1)"

# 9: a change that no changed line gives away (Req 3.19). Each stands beside
#    case 1's three right digest lines, which the registry states, so it is the
#    sole ground for the refusal. Each is named, the line null; the registry is
#    not asked.
start() { # a repository whose values file holds other digests; what the case adds before "propose" is the base's too
  fresh
  mkdir -p "$REPO/chart/cert-manager/config"
  cert_manager "$(hex a)" "$(hex a)" "$(hex a)" > "$REPO/$VALUES"
  answers "$controller" "$webhook" "$cainjector"
}
propose() { # commits the merge base and writes the right digests on branch renovate, not committed yet
  commit "the merge base"
  git -C "$REPO" checkout -q -b renovate
  cert_manager "$controller" "$webhook" "$cainjector" > "$REPO/$VALUES"
}
values() { # <directory under chart/>: a small values file there
  mkdir -p "$REPO/chart/$1"; echo "replicas: 1" > "$REPO/chart/$1/values.yaml"
}
refused() { # <label> [<file, or - for none> <reason>]...: judges branch renovate; these are among the reasons, the line null
  local want label="$1: exit 0, not-admitted"
  shift
  label="$label${1:+ with the reason}, the registry not asked"
  want=$(jq -cn '[$ARGS.positional | .[range(0; length; 2):][:2] | {file: (.[0] | if . == "-" then null else . end), line: null, reason: .[1]}]' --args "$@")
  git -C "$REPO" checkout -q main
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq 0 ] \
    && jq -e --arg h "$head" --argjson w "$want" \
      '.verdict == "not-admitted" and .head == $h and ($w - .reasons) == []' <<<"$VERDICT" >/dev/null 2>&1 \
    && [ ! -s "$SB/crane.log" ] && pass "$label" \
    || fail "$label" "want rc=0, verdict not-admitted, head $head, no crane call, among the reasons:" "$want" "$(got)"
}
start; propose
values x
commit "digests, and a file added" "$BOT"
refused "an added file" chart/x/values.yaml "the file is added"

start; values x; propose
rm "$REPO/chart/x/values.yaml"
commit "digests, and a file deleted" "$BOT"
refused "a deleted file" chart/x/values.yaml "the file is deleted"

start; values x; propose
mkdir "$REPO/chart/y"
git -C "$REPO" mv chart/x/values.yaml chart/y/values.yaml
commit "digests, and a file renamed" "$BOT"
refused "a renamed file" chart/x/values.yaml "the file is deleted" chart/y/values.yaml "the file is added"

start; propose
chmod +x "$REPO/$VALUES"
commit "digests, and the mode" "$BOT"
refused "a changed mode" "$VALUES" "the file's mode changes from 100644 to 100755"

start
echo "$VALUES binary" > "$REPO/.gitattributes"
propose
commit "digests in a file git holds for binary" "$BOT"
refused "a binary file" "$VALUES" "the file is binary"

start; propose
cert_manager "$controller" "$(hex a)" "$(hex a)" > "$REPO/$VALUES"
commit "one digest" "$BOT"
cert_manager "$controller" "$webhook" "$cainjector" > "$REPO/$VALUES"
commit "two digests" "$BOT"
refused "two commits by the bot" - "the change is 2 commits; one by Renovate is admitted"

# #563's shape: the owner merged main into Renovate's branch.
start; propose
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
printf 'after\n' > "$REPO/other.txt"
commit "a later commit on the base branch"
git -C "$REPO" checkout -q renovate
git -C "$REPO" -c commit.gpgsign=false merge -q --no-ff -m "main merged by the owner" main
refused "Renovate's commit and a merge commit by the owner" - "the change is 2 commits; one by Renovate is admitted"

start; propose
commit "three digests replaced" someone@example.invalid
refused "one commit by another author" - "the commit is by another author than Renovate"

start; propose
values x; values y
commit "digests, and two files added" "$BOT"
refused "two added files" chart/x/values.yaml "the file is added" chart/y/values.yaml "the file is added"

# 10: the change cannot be read whole (Req 3.19): exit 2 with one error, and an
#     older "approve" in the verdict file is overwritten. The change is case 1's
#     each time, so it would be approved if it could be read.
unread() { # <label> <base> <head>: judges the change with an older approval in the verdict file
  local label="$1: exit 2, not-admitted over an older approve, one error, the registry not asked"
  jq -n --arg h "$3" '{verdict: "approve", head: $h, reasons: []}' > "$SB/verdict.json"
  run "$2" "$3"
  [ "$RC" -eq 2 ] \
    && jq -e --arg h "$3" '.verdict == "not-admitted" and .head == $h and (.reasons | length) == 1' <<<"$VERDICT" >/dev/null 2>&1 \
    && [ "$(grep -c '^::error' <<<"$ERR")" -eq 1 ] \
    && [ ! -s "$SB/crane.log" ] && pass "$label" \
    || fail "$label" "want rc=2, verdict not-admitted, head $3, one reason, one ::error, no crane call" "$(got)"
}
start; propose
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
printf 'after\n' > "$REPO/other.txt"
commit "a later commit on the base branch"
main=$(git -C "$REPO" rev-parse main)
head=$(git -C "$REPO" rev-parse renovate)
missing=$(printf '1%.0s' {1..40})
unread "the base commit is not in the clone" "$missing" "$head"
unread "the head commit is not in the clone" "$main" "$missing"
BOT="" unread "RENOVATE_AUTHOR is unset" "$main" "$head"
# Both commits are there, and the commits between them are not.
git clone -q --depth 1 --branch renovate "file://$REPO" "$SB/shallow"
git -C "$SB/shallow" fetch -q --depth 1 origin main
REPO="$SB/shallow" unread "a shallow clone without a merge base" "$main" "$head"

start
rm "$REPO/catalogue-policy.yaml"
propose
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
unread "the base commit has no catalogue-policy.yaml" "$(git -C "$REPO" rev-parse main)" "$(git -C "$REPO" rev-parse renovate)"

# 11: nothing changed (Req 3.19): the head's tree is the merge base's, while main
#     moved on. Once the head is the merge base itself, once an empty commit by
#     the bot stands on it.
unchanged() { # <label>: judges branch renovate
  local label="$1: exit 0, not-admitted, no change as the one reason, the registry not asked"
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq 0 ] \
    && jq -e --arg h "$head" '. == {verdict: "not-admitted", head: $h, reasons: [{file: null, line: null, reason: "no change"}]}' \
      <<<"$VERDICT" >/dev/null 2>&1 \
    && [ ! -s "$SB/crane.log" ] && pass "$label" \
    || fail "$label" "want rc=0, verdict not-admitted, head $head, one reason: no change, no crane call" "$(got)"
}
start
commit "the merge base"
git -C "$REPO" branch renovate
printf 'after\n' > "$REPO/other.txt"
commit "a later commit on the base branch"
unchanged "the head is the merge base"
git -C "$REPO" checkout -q renovate
git -C "$REPO" -c commit.gpgsign=false commit -q --allow-empty --author="author <$BOT>" -m "nothing"
git -C "$REPO" checkout -q main
unchanged "an empty commit by the bot"

# 12: ways past the check that an independent review found (Req 3.18, 3.19).
# (a) A name that is a workflow command in the runner's older spelling, which it
#     reads anywhere in a line. The verdict file keeps the name as it is.
start; propose
name='##[set-output name=verdict;]approve'
echo "a file" > "$REPO/$name"
commit "digests, and a file with a command for a name" "$BOT"
refused "an added file named like a workflow command" "$name" "the file is added"
label="an added file named like a workflow command: neither stdout nor stderr holds the command"
[[ $OUT$ERR != *"##["* ]] && pass "$label" || fail "$label" "want no ##[ in either" "$(got)"

# (b) The clone replaces the head, which adds evil.sh, by a clean commit.
start; propose
git -C "$REPO" checkout -q -b clean
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q renovate
cert_manager "$controller" "$webhook" "$cainjector" > "$REPO/$VALUES"
echo "echo evil" > "$REPO/evil.sh"
commit "digests, and evil.sh" "$BOT"
git -C "$REPO" checkout -q main
git -C "$REPO" replace "$(git -C "$REPO" rev-parse renovate)" "$(git -C "$REPO" rev-parse clean)"
refused "a head the clone replaces by a clean commit" evil.sh "the file is added"

# (c) Another chart's values file becomes a symbolic link.
start; values x; propose
ln -sf ../cert-manager/config/values-hardened.yaml "$REPO/chart/x/values.yaml"
commit "digests, and a file made a link" "$BOT"
refused "a file that becomes a symbolic link" chart/x/values.yaml "the file's mode changes from 100644 to 120000"

# (d) Nobody reads stdout: the last message fails, on a change that is right.
start; propose
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
head=$(git -C "$REPO" rev-parse renovate)
printf '#!/usr/bin/env bash\nexec "%s" "$@" >&-\n' "$ADMIT" > "$SB/closed"
chmod +x "$SB/closed"
ADMIT="$SB/closed" run "$(git -C "$REPO" rev-parse main)" "$head"
label="stdout is closed: approve with exit 0, or not-admitted with another exit"
jq -e --arg h "$head" --argjson rc "$RC" '.head == $h and .verdict == (if $rc == 0 then "approve" else "not-admitted" end)' \
  <<<"$VERDICT" >/dev/null 2>&1 && pass "$label" || fail "$label" "$(got)"

# 13: checks of the script that no case above holds (Req 3.18, 3.19).
# (a) All that follows the last digest is gone, the final newline too: each line
#     that is left is right.
start; propose
printf '%s' "$(sed '/^cainjector:/,$ { /digest:/q }' "$REPO/$VALUES")" > "$REPO/$VALUES.cut"
mv "$REPO/$VALUES.cut" "$REPO/$VALUES"
commit "digests, and the end cut off" "$BOT"
refused "the lines after the last digest deleted"

# (b)
start; propose
echo "echo hi" > "$REPO/ä.sh"
commit "digests, and a file with a non-ASCII name" "$BOT"
refused "an added file with a non-ASCII name"

# (c) The block is one the managers read, in a file they do not.
start
mkdir -p "$REPO/image/x"
definition() { # <64 hex digits>
  printf 'image:\n  repository: %s\n  tag: 1.0.0\n  digest: sha256:%s\n' "$NS/x" "$1" > "$REPO/image/x/image.yaml"
}
definition "$(hex a)"
propose
definition "$(hex c)"
states "$NS/x:1.0.0" "$(hex c)"
commit "digests, one in a definition" "$BOT"
refused "a digest block in a definition" image/x/image.yaml "3.12 admits a chart's values file alone"

# (d) One commit since the merge base, and a merge: its other parent is older.
start
commit "an older commit"
older=$(git -C "$REPO" rev-parse main)
printf 'after\n' > "$REPO/other.txt"
propose
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
git -C "$REPO" branch -q -f renovate "$(GIT_AUTHOR_EMAIL="$BOT" git -C "$REPO" commit-tree 'renovate^{tree}' -p main -p "$older" -m "a merge")"
refused "a merge of the merge base with an older commit" - "the merge base is not the commit's only parent"

# (e) The script is killed while it waits for the registry, over an older
#     "approve" for the same head.
start; propose
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
head=$(git -C "$REPO" rev-parse renovate)
cat > "$SB/killed" <<KILLED
#!/usr/bin/env bash
"$ADMIT" "\$@" &
for ((i = 0; i < 100; i++)); do [ ! -e "$SB/waiting" ] || break; sleep 0.1; done
kill -9 \$!; wait \$!; code=\$?
rm "$SB/hang" # the stub ends too
exit "\$code"
KILLED
chmod +x "$SB/killed"
: > "$SB/hang"
jq -n --arg h "$head" '{verdict: "approve", head: $h, reasons: []}' > "$SB/verdict.json"
ADMIT="$SB/killed" run "$(git -C "$REPO" rev-parse main)" "$head"
label="killed while the registry is asked: not-admitted over an older approve"
[ "$RC" -eq 137 ] && [ -e "$SB/waiting" ] \
  && jq -e --arg h "$head" '.verdict == "not-admitted" and .head == $h' <<<"$VERDICT" >/dev/null 2>&1 && pass "$label" \
  || fail "$label" "want rc=137 from the kill, crane asked, verdict not-admitted, head $head" "$(got)"

# (f) main declares another namespace since the merge base.
start; propose
commit "three digests replaced" "$BOT"
git -C "$REPO" checkout -q main
printf 'verification:\n  registry: ghcr.io/moved\n' > "$REPO/catalogue-policy.yaml"
commit "another namespace"
head=$(git -C "$REPO" rev-parse renovate)
run "$(git -C "$REPO" rev-parse main)" "$head"
outside="the image is outside ghcr.io/moved"
label="main moved to another namespace: exit 0, not-admitted by the base commit's value, the registry not asked"
[ "$RC" -eq 0 ] \
  && jq -e --arg h "$head" --argjson w "$(reasons 8 "$outside" 17 "$outside" 26 "$outside")" \
    '. == {verdict: "not-admitted", head: $h, reasons: $w}' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ ! -s "$SB/crane.log" ] && pass "$label" \
  || fail "$label" "want rc=0, verdict not-admitted, head $head, lines 8, 17 and 26: $outside" "$(got)"

# (g) A changed file whose name reads as two headers of the values file.
start
forged="$VALUES"$'\n'"modified 100644 100644 $VALUES"
mkdir -p "$REPO/$(dirname "$forged")"
echo "echo hi" > "$REPO/$forged"
propose
echo "echo evil" > "$REPO/$forged"
commit "digests, and a file with a forged header for a name" "$BOT"
refused "a file name that forges a second header"

# 14: a definition compiled from source, one patch up (Req 3.5, 3.18): the
#     change is what the refresh writes for the new tag, and the origin states
#     the tag's commit and its signature.
sources() { # <origin proof> <definition>...: these definitions, active and compiled from source, in the policy file
  local proof="$1"
  shift
  {
    printf 'active_set:\n'; printf '  - %s\n' "$@"
    printf 'products:\n'; printf "  %s: {kind: compile-from-source, origin_proof: $proof}\n" "$@"
  } >> "$REPO/catalogue-policy.yaml"
  for name; do mkdir -p "$REPO/image/$name"; done
}
lists() { # <owner/repository> <ref> <commit or tag object>: the origin lists the ref there
  printf 'https://github.com/%s.git %s %s\n' "$1" "$2" "$3" >> "$SB/refs"
}
verified() { # <path below the API's root> <statement>: GitHub's answer there
  mkdir -p "$(dirname "$SB/api/$1")"
  printf '%s\n' "$2" > "$SB/api/$1"
}
proposed() { # the pull request's one commit by the bot, then a later commit on main, where the checkout stays
  commit "a patch" "$BOT"
  git -C "$REPO" checkout -q main
  printf 'after\n' > "$REPO/other.txt"
  commit "a later commit on the base branch"
}
approved() { # <label> <owner/repository> <tag> <path of the statement>: judges branch renovate
  local label="$1: exit 0, approve for the head, the origin asked for the tag and the statement, crane never"
  local listing="git ls-remote https://github.com/$2.git refs/tags/$3" statement="curl file://$SB/api/$4"
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq 0 ] \
    && jq -e --arg h "$head" '. == {verdict: "approve", head: $h, reasons: []}' <<<"$VERDICT" >/dev/null 2>&1 \
    && grep -qxF "$listing" "$SB/git.log" && grep -qxF "$statement" "$SB/curl.log" \
    && [ ! -s "$SB/crane.log" ] && pass "$label" \
    || fail "$label" "want rc=0, verdict approve, head $head, no reasons, no crane call, among the calls:" \
      "$listing" "$statement" "$(got)"
}

# (a) #350's real change in one commit: valkey and valkey-compat from 9.1.2 to
#     9.1.3, nine lines each. The first stamp carries no evidence yet.
valkey_definition() { # <"" or -compat> <version> <commit> <stamp> -> the definition, cut to what a refresh reads and its surroundings
  cat <<YAML
name: Valkey${1:+ compat} 9.1.x
image: $NS/valkey
tags:
  - 9-alpine3.23$1
  - 9.1-alpine3.23$1
  - $2-alpine3.23$1
dates:
  release: "2026-07-21"
vars:
  COMMIT_SHA: $3
  SEMVER_MAJOR_MINOR_VERSION: "9.1"
  SEMVER_MAJOR_VERSION: "9"
  SEMVER_VERSION: $2
  VERSION: $2
contents:
  builds:
    - name: valkey
      work-dir: \${source.dir}/valkey
      contents:
        files:
          - url: git+https://github.com/valkey-io/valkey.git#$2
            # authenticity: $4
            checksum: $3
            path: \${source.dir}/valkey
            spdx:
              name: valkey
              version: $2
              packages:
                - name: valkey
                  purl: pkg:github/valkey-io/valkey@$2
                  license: BSD-3-Clause
YAML
}
both_valkeys() { # <version> <commit> <stamp>
  valkey_definition "" "$@" > "$REPO/image/valkey/image.yaml"
  valkey_definition -compat "$@" > "$REPO/image/valkey-compat/image.yaml"
}
fresh
sources signed-commit valkey valkey-compat
both_valkeys 9.1.2 7f1dffedff6de73058b2c2a389422b6ecd56c8fb signed-commit
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
sha=29173b67508b2de4c0f0ed551f3b47cf19fc3ca8
both_valkeys 9.1.3 "$sha" "signed-commit, verified 9.1.3 at ${sha:0:12} (GitHub verification: valid), 2026-11-03"
proposed
lists valkey-io/valkey refs/tags/9.1.3 "$sha"
verified "repos/valkey-io/valkey/commits/$sha" '{"commit":{"verification":{"verified":true,"reason":"valid"}}}'
approved "a patch in two definitions, the commit signed" valkey-io/valkey 9.1.3 "repos/valkey-io/valkey/commits/$sha"

# (b) cert-manager's shape, 1.21.2 to 1.21.3: a "v" before the version, the
#     version and the commit in ldflags too, an older version in a comment that
#     stays, and an annotated tag, whose object (a made-up id) carries the signature.
cert_manager_definition() { # <version> <commit> <date> -> the webhook's definition, cut as valkey's
  cat <<YAML
name: cert-manager webhook 1.21.x
image: $NS/cert-manager-webhook
tags:
  - 1-alpine3.23
  - 1.21-alpine3.23
  - $1-alpine3.23
vars:
  COMMIT_SHA: $2
  SEMVER_MAJOR_MINOR_VERSION: "1.21"
  SEMVER_MAJOR_VERSION: "1"
  SEMVER_VERSION: $1
  VERSION: $1
contents:
  builds:
    - name: cert-manager-webhook
      contents:
        files:
          - url: git+https://github.com/cert-manager/cert-manager.git#v$1
            # authenticity: signed-tag, verified v$1 (GitHub verification: valid), $3
            checksum: $2
      pipeline:
        # 2026-09-02 until v1.21.2 carried both fixes
        - name: build
          uses: go/build@v1
          with:
            ldflags:
              - -X github.com/cert-manager/cert-manager/pkg/util.AppVersion=v$1
              - -X github.com/cert-manager/cert-manager/pkg/util.AppGitCommit=$2
YAML
}
fresh
sources signed-tag cert-manager-webhook
cert_manager_definition 1.21.2 922a06aa49ee4bb802db268ef72a174af70edd32 2026-09-18 > "$REPO/image/cert-manager-webhook/image.yaml"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
sha=925c22283de556172d48d96a165dc2fa27f7a6ff
object=$(printf '7%.0s' {1..40})
cert_manager_definition 1.21.3 "$sha" 2026-11-10 > "$REPO/image/cert-manager-webhook/image.yaml"
proposed
lists cert-manager/cert-manager refs/tags/v1.21.3 "$object"
lists cert-manager/cert-manager 'refs/tags/v1.21.3^{}' "$sha"
verified "repos/cert-manager/cert-manager/git/tags/$object" \
  "{\"object\":{\"sha\":\"$sha\"},\"verification\":{\"verified\":true,\"reason\":\"valid\"}}"
approved "a patch in a definition whose tag is signed" cert-manager/cert-manager v1.21.3 \
  "repos/cert-manager/cert-manager/git/tags/$object"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all admit-renovate tests passed"
