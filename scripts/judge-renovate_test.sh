#!/usr/bin/env bash
# Tests for scripts/judge-renovate.sh: the verdict on one Renovate pull request
# that the approval job hands to review-renovate.sh (Req 3.7, 3.18, 3.19; task
# 34.14).
#
# The script runs from a sandbox repository that stands for main, beside a stub
# of admit-renovate.sh, whose own suite holds what is admitted. The stub records
# how it was called, writes $SB/answer as its verdict and ends with $SB/code.
# The pull request lies in a second repository, $SB/hub, which stands for
# GitHub; git and curl are the real ones, for file:// alone. sleep is a stub
# that runs $SB/meanwhile when there is one.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE RENOVATE_AUTHOR GITHUB_TOKEN GH_TOKEN RENOVATE_TOKEN
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
LOGIN='made-up-renovate[bot]' AUTHOR='1+made-up-renovate[bot]@users.noreply.github.com'
CHART=chart/valkey/values.yaml DEFINITION=image/valkey/image.yaml

commit() { # <repository> <message>
  git -C "$1" add -A && git -C "$1" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -q -m "$2"
}
fresh() { # <file the pull request changes>: main, the pull request's head in HEAD, the stubs, an answer "approve"
  SB=$(mktemp -d); ROOT="$SB/root"
  mkdir -p "$ROOT/scripts" "$ROOT/chart/valkey" "$ROOT/image/valkey" "$SB/bin" "$SB/hub/acme" "$SB/api"
  cp "$HERE/judge-renovate.sh" "$HERE/definition-lib.sh" "$ROOT/scripts/" 2>/dev/null
  printf 'renovate:\n  login: "%s"\n  author: "%s"\n' "$LOGIN" "$AUTHOR" > "$ROOT/catalogue-policy.yaml"
  echo one > "$ROOT/$CHART"; echo one > "$ROOT/$DEFINITION"
  cat > "$ROOT/scripts/admit-renovate.sh" <<STUB
#!/usr/bin/env bash
{ printf '%s\n' "\$2" "\$3" "\$RENOVATE_AUTHOR"; git -C "\$1" cat-file -t "\$3"; ls "\$1"; } > "$SB/called"
[ ! -e "$SB/kill" ] || kill -9 "\$PPID"
[ ! -e "$SB/answer" ] || cp "$SB/answer" "\$4"
exit "\$(cat "$SB/code")"
STUB
  printf '#!/usr/bin/env bash\n[ ! -e "%s/meanwhile" ] || . "%s/meanwhile"\n' "$SB" "$SB" > "$SB/bin/sleep"
  chmod +x "$ROOT/scripts/admit-renovate.sh" "$SB/bin/sleep"
  git init -q -b main "$ROOT"; commit "$ROOT" main
  BASE=$(git -C "$ROOT" rev-parse HEAD)
  git clone -q "$ROOT" "$SB/pr"
  echo two > "$SB/pr/$1"; commit "$SB/pr" "the update"
  HEAD=$(git -C "$SB/pr" rev-parse HEAD)
  git clone -q --bare "$SB/pr" "$SB/hub/acme/dhc.git"
  git -C "$SB/hub/acme/dhc.git" config uploadpack.allowAnySHA1InWant true
  STATUSES="$SB/api/repos/acme/dhc/commits/$HEAD/statuses"; mkdir -p "$(dirname "$STATUSES")"
  echo 0 > "$SB/code"
  jq -n --arg h "$HEAD" '{verdict: "approve", head: $h, reasons: []}' > "$SB/answer"
  cp "$SB/answer" "$SB/verdict.json" # of an earlier run: it must never survive
}
status() { # <state> [login] -> one status as GitHub lists it
  jq -cn --arg s "$1" --arg l "${2:-$LOGIN}" '{context: "renovate/stability-days", state: $s, creator: {login: $l}}'
}
statuses() { jq -s . > "$STATUSES"; } # the statuses on stdin, the newest first
run() {
  ERR=$(cd "$SB" && PATH="$SB/bin:$PATH" DHC_RETRY_RESTS="0 0 0" DHC_GITHUB_API="file://$SB/api" DHC_GITHUB_URL="file://$SB/hub" \
    "$ROOT/scripts/judge-renovate.sh" acme/dhc "$HEAD" "$SB/verdict.json" 2>&1); RC=$?
}
expect() { # <label> <exit code> <verdict> [text of the one reason]
  jq -e --arg v "$3" --arg h "$HEAD" --arg r "${4:-}" '.verdict == $v and .head == $h
    and (if $v == "approve" then .reasons == [] else (.reasons | length) == 1 and (.reasons[0].reason | contains($r)) end)' \
    "$SB/verdict.json" > /dev/null 2>&1 && [ "$RC" -eq "$2" ] && pass "$1: exit $2, $3" \
    || fail "$1: exit $RC, want $2 and $3 ${4:-}" "$(cat "$SB/verdict.json" 2>&1)" "$ERR"
}
TOO_YOUNG="renovate/stability-days is pending"

# 1: a chart's digest: what admit-renovate.sh says is the verdict, and no age is
#    asked (there is no answer to read, so asking would fail)
fresh "$CHART"; run
expect "a chart's digest" 0 approve
[ "$(cat "$SB/called" 2>/dev/null)" = "$(printf '%s\n' "$BASE" "$HEAD" "$AUTHOR" commit)" ] \
  && pass "admit-renovate.sh gets main's commit, the head, Renovate's author address and a clone without a file checked out" \
  || fail "admit-renovate.sh was called with" "$(cat "$SB/called" 2>&1)" "want $BASE, $HEAD, $AUTHOR, commit and no file"

# 2: a definition's patch needs Renovate's own word that the release has aged
#    three days (Req 3.7); the newest status counts
fresh "$DEFINITION"; status success | statuses; run
expect "a patch that has aged" 0 approve
fresh "$DEFINITION"; status pending | statuses; run
expect "a patch too young" 0 not-admitted "$TOO_YOUNG"
fresh "$DEFINITION"; { status pending; status success; } | statuses; run
expect "the newest status is pending" 0 not-admitted "$TOO_YOUNG"
fresh "$DEFINITION"; { status pending someone; status success; } | statuses; run
expect "a newer status of someone else does not count" 0 approve

# 3: no word of Renovate's is no approval and a red job. The status follows the
#    push by seconds, so it is looked for again first
fresh "$DEFINITION"; status success someone | statuses; run
expect "a status of someone else alone" 2 not-admitted "no status renovate/stability-days"
fresh "$DEFINITION"; echo '[]' > "$STATUSES"
status success | jq -s . > "$SB/later"; echo "cp '$SB/later' '$STATUSES'" > "$SB/meanwhile"; run
expect "the status comes a moment later" 0 approve
fresh "$DEFINITION"; run
expect "the statuses cannot be read" 2 not-admitted "origin not read"
fresh "$DEFINITION"; echo '{}' > "$STATUSES"; run
expect "the statuses are no list" 2 not-admitted "no list"

# 4: a refusal of admit-renovate.sh is handed on with its exit code
for code in 0 1 2; do
  fresh "$CHART"; echo "$code" > "$SB/code"
  jq -n --arg h "$HEAD" '{verdict: "not-admitted", head: $h, reasons: [{file: "x", line: 3, reason: "made up"}]}' > "$SB/answer"; run
  expect "refused with exit $code" "$code" not-admitted "made up"
done

# 5: whatever goes wrong leaves "not-admitted", never the "approve" of a file
#    that was there before or of a script that failed
fresh "$CHART"; echo 1 > "$SB/code"; run
expect "approve with exit 1" 1 not-admitted
fresh "$CHART"; rm "$SB/answer"; run
expect "exit 0 without a verdict" 2 not-admitted
fresh "$CHART"; : > "$SB/kill"; run
expect "killed on the way" 137 not-admitted
fresh "$CHART"; rm -rf "$SB/hub/acme/dhc.git"; run
expect "the pull request cannot be fetched" 2 not-admitted "origin not read"
[ -x "$ROOT/scripts/judge-renovate.sh" ] && [ ! -e "$SB/called" ] && pass "the pull request cannot be fetched: nothing is judged" \
  || fail "the pull request cannot be fetched: admit-renovate.sh was called all the same, or there is no script"
for key in login author; do
  fresh "$DEFINITION"; status success | statuses; sed -i "/^  $key:/d" "$ROOT/catalogue-policy.yaml"; commit "$ROOT" "no $key"; run
  expect "no renovate.$key in the policy file" 2 not-admitted "renovate.$key"
done

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all judge-renovate tests passed"
