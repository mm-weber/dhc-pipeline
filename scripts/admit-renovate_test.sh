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
# for ls-remote, which is recorded and answered from $SB/refs, fails for an
# address in $SB/unlisted, and waits up to 8s while $SB/stuck exists. curl is the real one, recorded, for file:// alone:
# GitHub's statements are the tree $SB/api.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
ADMIT="$HERE/admit-renovate.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE RENOVATE_AUTHOR
unset DHC_TODAY
REAL_GIT=$(command -v git) REAL_CURL=$(command -v curl) REAL_JQ=$(command -v jq)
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
  : > "$SB/git.log"; : > "$SB/curl.log"; : > "$SB/refs"; : > "$SB/unlisted"; mkdir "$SB/api"
  cat > "$SB/bin/git" <<STUB
#!/usr/bin/env bash
[ "\${1:-}" = ls-remote ] || exec "$REAL_GIT" "\$@"
printf 'git %s\n' "\$*" >> "$SB/git.log"
for ((i = 0; i < 80; i++)); do [ -e "$SB/stuck" ] || break; sleep 0.1; done
rm -f "$SB/stuck"
! grep -qxF -- "\${2:-}" "$SB/unlisted" || { echo "fatal: unable to access '\$2/': Could not resolve host" >&2; exit 128; }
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
  # An empty BOT leaves RENOVATE_AUTHOR unset. The logs hold this run's calls alone.
  : > "$SB/crane.log"; : > "$SB/git.log"; : > "$SB/curl.log"
  OUT=$(cd "$SB" && PATH="$SB/bin:$PATH" DHC_RETRY_RESTS="0 0 0" DHC_GITHUB_API="file://$SB/api" env ${BOT:+"RENOVATE_AUTHOR=$BOT"} \
    "$ADMIT" "$REPO" "$1" "$2" "$SB/verdict.json" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
  VERDICT=$(cat "$SB/verdict.json" 2>/dev/null)
}
nobody_asked() { # -> whether no origin was asked; the replay's own statements lie elsewhere
  [ ! -s "$SB/crane.log" ] && [ ! -s "$SB/git.log" ] && ! grep -qF "curl file://$SB/api/" "$SB/curl.log"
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
  label="$label${1:+ with the reason}, no origin asked"
  want=$(jq -cn '[$ARGS.positional | .[range(0; length; 2):][:2] | {file: (.[0] | if . == "-" then null else . end), line: null, reason: .[1]}]' --args "$@")
  git -C "$REPO" checkout -q main
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq 0 ] \
    && jq -e --arg h "$head" --argjson w "$want" \
      '.verdict == "not-admitted" and .head == $h and ($w - .reasons) == []' <<<"$VERDICT" >/dev/null 2>&1 \
    && nobody_asked && pass "$label" \
    || fail "$label" "want rc=0, verdict not-admitted, head $head, no origin asked, among the reasons:" "$want" "$(got)"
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
  local label="$1: exit 2, not-admitted over an older approve, one error, no origin asked"
  jq -n --arg h "$3" '{verdict: "approve", head: $h, reasons: []}' > "$SB/verdict.json"
  run "$2" "$3"
  [ "$RC" -eq 2 ] \
    && jq -e --arg h "$3" '.verdict == "not-admitted" and .head == $h and (.reasons | length) == 1' <<<"$VERDICT" >/dev/null 2>&1 \
    && [ "$(grep -c '^::error' <<<"$ERR")" -eq 1 ] \
    && nobody_asked && pass "$label" \
    || fail "$label" "want rc=2, verdict not-admitted, head $3, one reason, one ::error, no origin asked" "$(got)"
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

# (c) The block is one the managers read, in a file they do not. The definition
#     has no product record.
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
refused "a digest block in a definition" image/x/image.yaml "no compile-from-source definition"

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
sources() { # <definition>...: these definitions, active, in the policy file, each with its real product record
  local name product
  {
    printf 'active_set:\n'; printf '  - %s\n' "$@"
    echo products:
    for name; do
      case "$name" in
        grafana) product="tarball-repackage, origin_proof: cross-origin-checksum" ;;
        valkey*) product="compile-from-source, origin_proof: signed-commit" ;;
        *) product="compile-from-source, origin_proof: signed-tag" ;;
      esac
      echo "  $name: {kind: $product}"
    done
  } >> "$REPO/catalogue-policy.yaml"
  for name; do mkdir -p "$REPO/image/$name"; done
}
lists() { # <owner/repository> <ref> <commit or tag object>: the origin lists the ref there
  printf 'https://github.com/%s.git %s %s\n' "$1" "$2" "$3" >> "$SB/refs"
}
statement() { # <path below the API's root> <true or false> <reason> [<tag> <commit>]: GitHub's answer there, for a commit or a tag object, which names both
  local verification="{\"verified\":$2,\"reason\":\"$3\"}"
  mkdir -p "$(dirname "$SB/api/$1")"
  echo "{\"tag\":\"${4:-}\",\"object\":{\"type\":\"commit\",\"sha\":\"${5:-}\"},\"verification\":$verification,\"commit\":{\"verification\":$verification}}" > "$SB/api/$1"
}
compares() { # <owner/repository> <commit> <newer commit> <status>: how GitHub compares the second with the first
  mkdir -p "$SB/api/repos/$1/compare"
  echo "{\"status\":\"$4\"}" > "$SB/api/repos/$1/compare/$2...$3"
}
proposed() { # the pull request's one commit by the bot, then a later commit on main, where the checkout stays
  commit "a patch" "$BOT"
  git -C "$REPO" checkout -q main
  printf 'after\n' > "$REPO/other.txt"
  commit "a later commit on the base branch"
}
approved() { # <label> <owner/repository> <tag> <path of the statement>: judges branch renovate
  local label="$1: exit 0, approve for the head, the origin asked for the tag, the statement and the history, crane never"
  local listing="git ls-remote https://github.com/$2.git refs/tags/$3" statement="curl file://$SB/api/$4"
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq 0 ] \
    && jq -e --arg h "$head" '. == {verdict: "approve", head: $h, reasons: []}' <<<"$VERDICT" >/dev/null 2>&1 \
    && grep -qxF "$listing" "$SB/git.log" && grep -qxF "$statement" "$SB/curl.log" \
    && grep -qE "^curl file://$SB/api/repos/$2/compare/[0-9a-f]{40}\.\.\.[0-9a-f]{40}$" "$SB/curl.log" \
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
valkeys() { # <version> <commit> <stamp>: every valkey definition of the policy file
  local directory
  for directory in "$REPO"/image/valkey*; do
    valkey_definition "${directory#"$REPO/image/valkey"}" "$@" > "$directory/image.yaml"
  done
}
valkey_commit=29173b67508b2de4c0f0ed551f3b47cf19fc3ca8
valkey_statement="repos/valkey-io/valkey/commits/$valkey_commit"
valkey_present=7f1dffedff6de73058b2c2a389422b6ecd56c8fb
valkey_base() { valkeys 9.1.2 "$valkey_present" signed-commit; }
valkey_head() { # [version]: the new files, and the origin that states them
  local version="${1:-9.1.3}"
  valkeys "$version" "$valkey_commit" \
    "signed-commit, verified $version at ${valkey_commit:0:12} (GitHub verification: valid), 2026-11-03"
  lists valkey-io/valkey "refs/tags/$version" "$valkey_commit"
  statement "$valkey_statement" true valid
  compares valkey-io/valkey "$valkey_present" "$valkey_commit" ahead
}
valkey_patch() { # commits the merge base and writes the patch on branch renovate, not committed yet
  valkey_base
  commit "the merge base"
  git -C "$REPO" checkout -q -b renovate
  valkey_head
}
fresh; sources valkey valkey-compat; valkey_patch; proposed
approved "a patch in two definitions, the commit signed" valkey-io/valkey 9.1.3 "$valkey_statement"

# (b) cert-manager's shape, 1.21.2 to 1.21.3: a "v" before the version, the
#     version and the commit in ldflags too, an older version in a comment that
#     stays, and an annotated tag, whose object (a made-up id) carries the signature.
cert_manager_definition() { # <component> <version> <commit> <date> -> the definition, cut as valkey's
  local minor="${2%.*}"
  cat <<YAML
name: cert-manager $1 $minor.x
image: $NS/cert-manager-$1
tags:
  - ${2%%.*}-alpine3.23
  - $minor-alpine3.23
  - $2-alpine3.23
vars:
  COMMIT_SHA: $3
  SEMVER_MAJOR_MINOR_VERSION: "$minor"
  SEMVER_MAJOR_VERSION: "${2%%.*}"
  SEMVER_VERSION: $2
  VERSION: $2
contents:
  builds:
    - name: cert-manager-$1
      contents:
        files:
          - url: git+https://github.com/cert-manager/cert-manager.git#v$2
            # authenticity: signed-tag, verified v$2 (GitHub verification: valid), $4
            checksum: $3
      pipeline:
        # 2026-09-02 until v1.21.2 carried both fixes
        - name: build
          uses: go/build@v1
          with:
            ldflags:
              - -X github.com/cert-manager/cert-manager/pkg/util.AppVersion=v$2
              - -X github.com/cert-manager/cert-manager/pkg/util.AppGitCommit=$3
YAML
}
cert_managers() { # <version> <commit> <date>: every cert-manager definition of the policy file
  local directory
  for directory in "$REPO"/image/cert-manager-*; do
    cert_manager_definition "${directory##*cert-manager-}" "$@" > "$directory/image.yaml"
  done
}
object=$(printf '7%.0s' {1..40})
tag_statement="repos/cert-manager/cert-manager/git/tags/$object"
cert_manager_change() { # <version> <commit> <new version> <new commit> <date>: as valkey_patch, the origin states the new tag
  cert_managers "$1" "$2" 2026-09-18
  commit "the merge base"
  git -C "$REPO" checkout -q -b renovate
  cert_managers "$3" "$4" "$5"
  lists cert-manager/cert-manager "refs/tags/v$3" "$object"
  lists cert-manager/cert-manager "refs/tags/v$3^{}" "$4"
  statement "$tag_statement" true valid "v$3" "$4"
  compares cert-manager/cert-manager "$2" "$4" ahead
}
tagged_commit=925c22283de556172d48d96a165dc2fa27f7a6ff
cert_manager_patch() { # [date of the stamp]
  cert_manager_change 1.21.2 922a06aa49ee4bb802db268ef72a174af70edd32 1.21.3 "$tagged_commit" "${1:-2026-11-10}"
}
WEBHOOK=image/cert-manager-webhook/image.yaml
fresh; sources cert-manager-webhook; cert_manager_patch; proposed
approved "a patch in a definition whose tag is signed" cert-manager/cert-manager v1.21.3 "$tag_statement"

# 15: a definition's change that is refused (Req 3.5, 3.19). The origin states
#     each new value, so the reason named is the sole one.
line_of() { # <file> <text> -> the first line of the head's file that holds the text
  git -C "$REPO" show "renovate:$1" | grep -nF -- "$2" | head -n 1 | cut -d: -f1
}
judged() { # <label> <exit code> [<file, or - for none> <line or null> <reason>]...: judges branch renovate; these are all the reasons
  local label="$1: exit $2, not-admitted" code="$2" want errors=""
  shift 2
  want=$(jq -cn '[$ARGS.positional | .[range(0; length; 3):][:3]
    | {file: (.[0] | if . == "-" then null else . end), line: (.[1] | fromjson), reason: .[2]}] | sort_by(.file)' --args "$@")
  if [ "$code" -eq 0 ]; then
    label="$label with the reason alone, no origin asked"
  else
    label="$label, one error for each reason"
    errors=$(jq -r '.[] | "::error file=\(.file),line=\(.line)::admit-renovate: \(.reason) (Req 3.19)"' <<<"$want")
  fi
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq "$code" ] \
    && jq -e --arg h "$head" --argjson w "$want" \
      '.verdict == "not-admitted" and .head == $h and (.reasons | sort_by(.file)) == $w' <<<"$VERDICT" >/dev/null 2>&1 \
    && [ "$(grep '^::error' <<<"$ERR" | LC_ALL=C sort)" = "$(LC_ALL=C sort <<<"$errors")" ] \
    && { [ "$code" -ne 0 ] || nobody_asked; } && pass "$label" \
    || fail "$label" "want rc=$code, verdict not-admitted, head $head, these reasons:" "$want" "$(got)"
}

# (a) #572's real versions and commit in the three definitions of cert-manager,
#     then a major rise and a fall (both made up).
minor="the version rises in its minor part; 3.5 admits a patch"
fresh; sources cert-manager-controller cert-manager-webhook cert-manager-cainjector
cert_manager_change 1.21.3 "$tagged_commit" 1.22.0 33474b711d73750e9b912e0a4f5daf22cb9aff4d 2026-12-30
proposed
line=$(line_of "$WEBHOOK" git+https)
judged "a minor in three definitions" 0 image/cert-manager-cainjector/image.yaml "$line" "$minor" \
  image/cert-manager-controller/image.yaml "$line" "$minor" "$WEBHOOK" "$line" "$minor"
fresh; sources cert-manager-webhook
cert_manager_change 1.21.3 "$tagged_commit" 2.0.0 "$(printf '5%.0s' {1..40})" 2026-12-30
proposed
judged "a major" 0 "$WEBHOOK" "$line" "the version rises in its major part; 3.5 admits a patch"
fresh; sources cert-manager-webhook
cert_manager_change 1.21.3 "$tagged_commit" 1.21.2 922a06aa49ee4bb802db268ef72a174af70edd32 2026-11-10
proposed
judged "a version that falls" 0 "$WEBHOOK" "$line" "the version falls; 3.5 admits a patch"

# (b) #397's real change: grafana repackages a tarball. Then the pull request
#     also calls it compiled from source: the base commit's kind holds.
grafana_definition() { # <version> <build id> <sha256 for amd64> <sha256 for arm64> <date>
  cat <<YAML
name: Grafana 13.1.x
image: $NS/grafana
tags:
  - $1-alpine3.23
vars:
  GRAFANA_SHA256: '#{ target.arch == "amd64" ? "$3" : "$4" }'
  SEMVER_VERSION: $1
  VERSION: $1
contents:
  builds:
    - name: grafana
      contents:
        files:
          - url: https://dl.grafana.com/grafana/release/$1/grafana_$1_$2_linux_\${target.arch}.tar.gz
            # authenticity: cross-origin-checksum, verified $1, $5
YAML
}
GRAFANA=image/grafana/image.yaml
grafana_patch() {
  fresh; sources grafana
  grafana_definition 13.1.11 45404014012 e8823afcd1faace4e96d2eee4e400eaff081578cc068391320233d35c828190d \
    ff63dbbd0e6c7651e76679b73d5b18c124f28fb967d06db9363424cf30431ee7 2026-12-10 > "$REPO/$GRAFANA"
  commit "the merge base"
  git -C "$REPO" checkout -q -b renovate
  grafana_definition 13.1.13 50372696959 42861230e223a9daffc35fa395fd429889281ed54a9f78c1a165f497d26a69ef \
    fa7d35bde2c95b5425089db1891f0fa23308a14210e2b1cfbdb2f5ca154161ad 2026-12-30 > "$REPO/$GRAFANA"
}
grafana_patch; proposed
judged "a repackaged tarball" 0 "$GRAFANA" null "no compile-from-source definition"
grafana_patch
sed -i 's/tarball-repackage/compile-from-source/' "$REPO/catalogue-policy.yaml"
proposed
refused "a repackaged tarball the change calls compiled from source" "$GRAFANA" "no compile-from-source definition"

# (c) A patch with an edit of its own beside what the refresh writes.
edited() { # <label> <sed script> <text of the line named, or "" for the last line>
  local line
  fresh; sources cert-manager-webhook; cert_manager_patch
  sed -i "$2" "$REPO/$WEBHOOK"
  proposed
  line=$(line_of "$WEBHOOK" "$3")
  [ -n "$3" ] || line=$(git -C "$REPO" show "renovate:$WEBHOOK" | wc -l)
  judged "$1" 0 "$WEBHOOK" "$line" "the line is not what scripts/refresh-definition.sh writes"
}
edited "a build step added" 's/^        - name: build$/        - name: fetch\n          runs: curl example.invalid\n&/' "- name: fetch"
edited "a line changed that no version is in" 's/go\/build@v1/go\/build@v2/' go/build@v2
edited "a line deleted" '/uses: go\/build@v1/d' "          with:"
edited "the last line deleted" "\$d" ""

# (d) The tag and the commit are right, the repository is another one.
fresh; sources cert-manager-webhook; cert_manager_patch
sed -i 's/com\/cert-manager\/cert-manager\.git/com\/evil\/cert-manager.git/' "$REPO/$WEBHOOK"
proposed
judged "another repository" 0 "$WEBHOOK" "$(line_of "$WEBHOOK" git+https)" "the source is another repository"

# (e) The stamp's date, by DHC_TODAY and by the clock. Today itself is admitted.
dated() { # <label> <date>
  fresh; sources cert-manager-webhook; cert_manager_patch "$2"
  proposed
  judged "$1" 0 "$WEBHOOK" "$(line_of "$WEBHOOK" "# authenticity:")" "the date is no day up to today"
}
dated "a stamp of February 30" 2026-02-30
DHC_TODAY=2026-11-09 dated "a stamp of tomorrow" 2026-11-10
dated "a stamp of a far year, no DHC_TODAY" 2999-01-01
fresh; sources cert-manager-webhook; cert_manager_patch; proposed
DHC_TODAY=2026-11-10 approved "a stamp of today" cert-manager/cert-manager v1.21.3 "$tag_statement"
fresh; sources cert-manager-webhook; cert_manager_patch; proposed
DHC_TODAY=tomorrow unread "a DHC_TODAY that is no date" "$(git -C "$REPO" rev-parse main)" "$(git -C "$REPO" rev-parse renovate)"
fresh; sources cert-manager-webhook; cert_manager_patch
sed -i 's/\(# authenticity: .*\), 2026-11-10$/\1/' "$REPO/$WEBHOOK"
proposed
judged "a stamp without a date" 0 "$WEBHOOK" "$(line_of "$WEBHOOK" "# authenticity:")" "the date is no day up to today"
fresh; sources cert-manager-webhook
cert_manager_change 1.21.3 "$tagged_commit" 1.21.3 "$tagged_commit" 2026-11-10
proposed
judged "the stamp's date alone changes" 0 "$WEBHOOK" null "neither the version nor the commit changes"

# (f) Case 1's digests and case 14 (b)'s patch, each right in itself.
start; sources cert-manager-webhook; cert_manager_patch
cert_manager "$controller" "$webhook" "$cainjector" > "$REPO/$VALUES"
proposed
judged "a chart's digest lines beside a definition" 0 - null \
  "a chart's digest line and a definition in one change; one shape is admitted"

# 16: what the origin states of a change that is not refused (Req 3.18, 3.19).
# (a) The version stays: the tag moved, and the definition follows it. The replay
#     is equal and the origin would verify it; a person decides all the same.
fresh; sources valkey
valkeys 9.1.3 "$(printf '1%.0s' {1..40})" "signed-commit, verified 9.1.3 at 111111111111 (GitHub verification: valid), 2026-11-01"
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
valkey_head; proposed
judged "the commit changes, the version stays" 0 image/valkey/image.yaml "$(line_of image/valkey/image.yaml checksum:)" \
  "the commit changes and the version stays; 3.5 admits a patch"

#     And a patch from 9 to 10 (made up): the numbers are compared, not the text.
fresh; sources cert-manager-webhook
cert_manager_change 1.21.9 "$(printf '1%.0s' {1..40})" 1.21.10 "$tagged_commit" 2026-11-10
proposed
approved "a patch from 1.21.9 to 1.21.10" cert-manager/cert-manager v1.21.10 "$tag_statement"

# (b) The origin states otherwise.
VALKEY=image/valkey/image.yaml
writes="the change writes $valkey_commit; check-authenticity:"
unsigned="$writes GitHub reports commit ${valkey_commit:0:12} (9.1.3) as not verified (unsigned)"
fresh; sources valkey; valkey_patch; proposed
statement "$valkey_statement" false unsigned
line=$(line_of "$VALKEY" checksum:)
judged "GitHub does not verify the commit" 1 "$VALKEY" "$line" "$unsigned"
fresh; sources valkey; valkey_patch; proposed
: > "$SB/refs"
lists valkey-io/valkey refs/tags/9.1.3 "$(printf '1%.0s' {1..40})"
judged "the tag lists another commit" 1 "$VALKEY" "$line" \
  "$writes tag 9.1.3 now points at 111111111111, the definition pins ${valkey_commit:0:12}: the tag moved"
fresh; sources cert-manager-webhook; cert_manager_patch; proposed
statement "$tag_statement" true valid v1.21.1 "$tagged_commit"
judged "an old release's signed tag under the new name" 1 "$WEBHOOK" "$(line_of "$WEBHOOK" checksum:)" \
  "the change writes $tagged_commit; check-authenticity: tag object ${object:0:12} is not v1.21.3's: it names tag v1.21.1 at commit ${tagged_commit:0:12}"

# (c) The origin cannot be read. curl's own message differs by version.
fresh; sources valkey; valkey_patch; proposed
rm "$SB/api/$valkey_statement"
message=$("$REAL_CURL" -sS "file://$SB/api/$valkey_statement" 2>&1)
judged "the statement cannot be read" 2 "$VALKEY" "$line" \
  "origin not read: GitHub's verification statement for commit ${valkey_commit:0:12} at file://$SB/api/$valkey_statement: $message, after 4 attempts"
unlisted() { # <owner/repository> -> the reason, when its tags cannot be listed
  echo "https://github.com/$1.git" >> "$SB/unlisted"
  echo "origin not read: tag listing at https://github.com/$1.git: fatal: unable to access 'https://github.com/$1.git/': Could not resolve host, after 4 attempts"
}
fresh; sources valkey; valkey_patch; proposed
judged "the tags cannot be listed" 2 "$VALKEY" "$line" "$(unlisted valkey-io/valkey)"

# (d) Two upstreams in one change (made up): one states otherwise, one is not read.
fresh; sources valkey cert-manager-webhook
valkey_base; cert_manager_patch; valkey_head; proposed
statement "$valkey_statement" false unsigned
judged "one definition is not verified, another is not read" 1 "$VALKEY" "$line" "$unsigned" \
  "$WEBHOOK" "$(line_of "$WEBHOOK" checksum:)" "$(unlisted cert-manager/cert-manager)"

# (e) The group "cert-manager monorepo", then one of the three a minor.
fresh; sources cert-manager-controller cert-manager-webhook cert-manager-cainjector; cert_manager_patch; proposed
approved "a patch in three definitions of one upstream" cert-manager/cert-manager v1.21.3 "$tag_statement"
fresh; sources cert-manager-controller cert-manager-webhook cert-manager-cainjector; cert_manager_patch
cert_manager_definition webhook 1.22.0 "$tagged_commit" 2026-11-10 > "$REPO/$WEBHOOK"
proposed
judged "a minor beside two patches" 0 "$WEBHOOK" "$(line_of "$WEBHOOK" git+https)" "$minor"

# (f) valkey is active too, does not change, and its upstream has no answer.
fresh; sources cert-manager-webhook valkey; valkey_base; cert_manager_patch; proposed
approved "an active definition of another upstream beside the patch" cert-manager/cert-manager v1.21.3 "$tag_statement"
label="an active definition of another upstream beside the patch: that upstream is not asked"
! grep -q valkey "$SB/git.log" "$SB/curl.log" && pass "$label" || fail "$label" "$(got)"

# (g) check-authenticity.sh's records fail it: jq, by which it writes each, is
#     the real one but for that call.
recorded() { # <label> <bash for the call, which finds the right record in $record>
  local label="$1: exit 2, not-admitted"
  cat > "$SB/bin/jq" <<STUB
#!/usr/bin/env bash
[[ "\$*" == "-cn --arg d "* ]] || exec "$REAL_JQ" "\$@"
record=\$("$REAL_JQ" "\$@")
$2
STUB
  chmod +x "$SB/bin/jq"
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq 2 ] \
    && jq -e --arg h "$head" '.verdict == "not-admitted" and .head == $h and (.reasons | length) > 0' <<<"$VERDICT" >/dev/null 2>&1 \
    && pass "$label" || fail "$label" "want rc=2, verdict not-admitted, head $head" "$(got)"
}
fresh; sources valkey; valkey_patch; proposed
recorded "no record for a definition" :
# shellcheck disable=SC2016  # the stub's own variable
recorded "two records for a definition" 'printf "%s\n" "$record" "$record"'
statement "$valkey_statement" false unsigned
# shellcheck disable=SC2016
recorded "a record that says verified, and an exit that does not" 'echo "${record/\"ok\":false/\"ok\":true}"'

# (h) A new version's tag on a commit that does not build on the present one
#     (made up): tag and signature are right, and a person decides. A signed
#     commit names no version, so an old release would pass as the next patch.
unrelated() { # <label> <status>: how GitHub compares valkey's new commit with the present one
  local label="$1: exit 0, not-admitted with the reason alone, no error" want
  compares valkey-io/valkey "$valkey_present" "$valkey_commit" "$2"
  want=$(jq -cn --arg f "$VALKEY" --argjson l "$line" --arg s "$2" --arg c "${valkey_present:0:12}" \
    '[{file: $f, line: $l, reason: "the new commit does not build on the present one, \($c): GitHub compares it as \($s)"}]')
  head=$(git -C "$REPO" rev-parse renovate)
  run "$(git -C "$REPO" rev-parse main)" "$head"
  [ "$RC" -eq 0 ] && [[ $ERR != *::error* ]] \
    && jq -e --arg h "$head" --argjson w "$want" '. == {verdict: "not-admitted", head: $h, reasons: $w}' <<<"$VERDICT" >/dev/null 2>&1 \
    && pass "$label" || fail "$label" "want rc=0, verdict not-admitted, head $head, no ::error, these reasons:" "$want" "$(got)"
}
fresh; sources valkey; valkey_patch; proposed
unrelated "an old commit under a new version" behind
unrelated "a commit of another line" diverged
unrelated "the present commit under a new version" identical
fresh; sources valkey cert-manager-webhook
valkey_base; cert_manager_patch; valkey_head; proposed
unrelated "one definition follows its present commit, the other does not" behind

#     No answer is no approval, and an answer without a known word is none.
history="origin not read: GitHub's comparison of ${valkey_present:0:12} with ${valkey_commit:0:12}"
compared="$SB/api/repos/valkey-io/valkey/compare/$valkey_present...$valkey_commit"
echo '{}' > "$compared"
judged "a comparison without a status" 2 "$VALKEY" "$line" "$history: no status in the answer"
rm "$compared"
message=$("$REAL_CURL" -sS "file://$compared" 2>&1)
judged "the comparison cannot be read" 2 "$VALKEY" "$line" "$history at file://$compared: $message, after 4 attempts"

# 17: gaps an independent review found (Req 3.18, 3.19).
# (a) The tag listing never answers: the check is ended with all it started.
fresh; sources valkey; valkey_patch; proposed
: > "$SB/stuck"
head=$(git -C "$REPO" rev-parse renovate)
ADMIT_CHECK_LIMIT=1 run "$(git -C "$REPO" rev-parse main)" "$head"
reason="origin not read: check-authenticity.sh did not end within 1s"
label="the check does not end: exit 2, not-admitted naming the limit, one error for each reason"
[ "$RC" -eq 2 ] && [ -s "$SB/git.log" ] \
  && jq -e --arg h "$head" --arg r "$reason" '.verdict == "not-admitted" and .head == $h
    and ([.reasons[].reason] | unique) == [$r]' <<<"$VERDICT" >/dev/null 2>&1 \
  && [ "$(grep -c '^::error' <<<"$ERR")" = "$(jq '.reasons | length' <<<"$VERDICT")" ] && pass "$label" \
  || fail "$label" "want rc=2, verdict not-admitted, head $head, the origin asked, this reason alone: $reason" "$(got)"
left_running() { # -> the processes that still have the run's PATH
  grep -lzF "PATH=$SB/bin:" /proc/[0-9]*/environ 2>/dev/null
}
# One that is being ended gets a second for it.
for ((i = 0; i < 10; i++)); do [ -n "$(left_running)" ] || break; sleep 0.1; done
label="the check does not end: no process of it is left, though the listing still waits"
[ -e "$SB/stuck" ] && [ -z "$(left_running)" ] && pass "$label" \
  || fail "$label" "want the stub ended before its 8s, and no process left: $(left_running)"
rm -f "$SB/stuck"

# (b) main changed the definition since the merge base: the merge would hold a
#     file that nobody looked at.
fresh; sources cert-manager-webhook; cert_manager_patch; proposed
sed -i 's/go\/build@v1/go\/build@v2/' "$REPO/$WEBHOOK"
commit "another line of the definition"
judged "main changed the definition" 0 "$WEBHOOK" null "main changed the file since the merge base"
rm "$REPO/$WEBHOOK"
commit "the definition removed"
judged "main deleted the definition" 0 "$WEBHOOK" null "main changed the file since the merge base"

# (c) The base's stamp is of 2026-09-18. That day again is admitted, and valkey's
#     first stamp, in case 14 (a), sets no limit.
fresh; sources cert-manager-webhook; cert_manager_patch 2026-09-17; proposed
judged "a stamp older than the one it replaces" 0 "$WEBHOOK" "$(line_of "$WEBHOOK" "# authenticity:")" \
  "the date is before the one it replaces"
fresh; sources cert-manager-webhook; cert_manager_patch 2026-09-18; proposed
approved "a stamp of the same day as the one it replaces" cert-manager/cert-manager v1.21.3 "$tag_statement"

# (d) One repository for this and case 18: each change stands on its main.
no_patch="the change is not a patch as scripts/refresh-definition.sh writes it"
other_line="the line is not what scripts/refresh-definition.sh writes"
fresh; sources valkey; valkey_base
commit "the merge base"
varied() { # <label> <version> <sed script for the new file, or cut for its last byte> <text of the line named, or "" for none> <reason>
  local line=null
  git -C "$REPO" checkout -q -B renovate main
  valkey_head "$2"
  if [ "$3" = cut ]; then truncate -s -1 "$REPO/$VALKEY"; else sed -i "$3" "$REPO/$VALKEY"; fi
  commit "a patch" "$BOT"
  git -C "$REPO" checkout -q main
  [ -z "$4" ] || line=$(line_of "$VALKEY" "$4")
  judged "$1" 0 "$VALKEY" "$line" "$5"
}
varied "a version part of 5000 digits" "9.1.$(printf '1%.0s' {1..5000})" "" "" "$no_patch"
label="a version part of 5000 digits: no traceback"
[[ $ERR != *Traceback* ]] && pass "$label" || fail "$label" "$(got)"

# 18: checks of a definition that no case above holds (Req 3.5, 3.19). The origin
#     lists each tag, and all but the one thing named is as the refresh writes it.
varied "a pre-release" 9.1.3-rc1 "" "" "$no_patch"
varied "a version part with a leading zero" 9.1.03 "" "" "$no_patch"
lists valkey-io/valkey refs/tags/v9.1.3 "$valkey_commit"
varied "a v the base does not write" 9.1.3 's/git#9/git#v9/; s/verified 9/verified v9/' "" "$no_patch"
varied "a line indented further" 9.1.3 's/^      work-dir:/  &/' work-dir: "$other_line"
varied "no line break at the end" 9.1.3 cut license: "$other_line"
# A kind that is neither of the two, in the base commit.
sed -i 's/compile-from-source/compile-from-fork/' "$REPO/catalogue-policy.yaml"
commit "a third kind"
judged "a third product kind" 0 "$VALKEY" null "no compile-from-source definition"

# 17 (e) The refresh and the check read the first source alone.
second_source() { # a second one at the end of the definition
  printf '          - url: git+https://github.com/valkey-io/other.git#1.0.0\n            checksum: %s\n' \
    "$(printf '1%.0s' {1..40})" >> "$REPO/$VALKEY"
}
fresh; sources valkey; valkey_base; second_source
commit "the merge base"
git -C "$REPO" checkout -q -b renovate
valkey_head; second_source; proposed
judged "two git sources" 0 "$VALKEY" null "the definition has more than one git source"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all admit-renovate tests passed"
