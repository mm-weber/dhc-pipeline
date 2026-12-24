#!/usr/bin/env bash
# Tests for scripts/status-branch.sh: the one reader and writer of the branch
# that holds the status data and nothing else (Req 6.47, 6.67; task 26.1).
#
#   status-branch.sh fetch <branch> <dir>
#   status-branch.sh commit <branch> <dir> <message>
#
# git is real; the repositories are local. Each case gets a bare "origin" with
# a main branch and a clone of it, both in a temporary directory, and the
# script runs in the clone. The clone starts with a staged, an unstaged and an
# untracked change, and every run compares its branch, index and working tree
# before and after. A thin git on PATH logs each push and calls the real git;
# with $SB/race there, another writer's commit lands on origin just before the
# push. The machine's git configuration plays no part.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
STATUS_BRANCH="$HERE/status-branch.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

BRANCH=status-data
BOT="github-actions[bot] <41898282+github-actions[bot]@users.noreply.github.com>"
MESSAGE="status: 2026-12-22, run 47668952402"

ROOT=$(mktemp -d) || exit 1
trap 'rm -rf "$ROOT"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
export GIT_CEILING_DIRECTORIES="$ROOT"
REAL_GIT=$(command -v git)
CASE=0       # one directory per case
RUNS=0       # runs of the script
COMMITTED=0  # runs that said "committed"
TOUCHED=""   # runs that changed the checkout
: > "$ROOT/pushes"

identity() { # <repository>
  git -C "$1" config user.name tester
  git -C "$1" config user.email tester@example.invalid
  git -C "$1" config commit.gpgsign false
}

fresh() { # a bare origin with main (README.md, src/app.txt) and a clone with changes in it
  CASE=$((CASE+1)); SB="$ROOT/$CASE"; ORIGIN="$SB/origin.git"; CO="$SB/checkout"
  mkdir -p "$SB/bin"
  {
    git init --bare --initial-branch=main "$ORIGIN"
    git init --initial-branch=main "$SB/seed"
    identity "$ORIGIN"; identity "$SB/seed"
    mkdir "$SB/seed/src"
    echo "the repository" > "$SB/seed/README.md"
    echo "the code" > "$SB/seed/src/app.txt"
    git -C "$SB/seed" add . && git -C "$SB/seed" commit -m "first commit of main"
    git -C "$SB/seed" push "$ORIGIN" main
  } > "$SB/setup.log" 2>&1 || { cat "$SB/setup.log"; echo "the test repositories cannot be made"; exit 1; }
  clone "$ORIGIN"
  cat > "$SB/bin/git" <<'WRAP'
#!/usr/bin/env bash
for a in "$@"; do
  [ "$a" = push ] || continue
  printf '%q ' "$@" | tee -a "$SB_DIR/pushes" >> "$ALL_PUSHES"
  echo | tee -a "$SB_DIR/pushes" >> "$ALL_PUSHES"
  if [ -f "$SB_DIR/race" ]; then
    read -r ref sha < "$SB_DIR/race"
    rm "$SB_DIR/race"
    "$REAL_GIT" --git-dir="$SB_DIR/origin.git" update-ref "$ref" "$sha"
  fi
  break
done
exec "$REAL_GIT" "$@"
WRAP
  chmod +x "$SB/bin/git"
  : > "$SB/pushes"
}
clone() { # <url> [option...]: (re)makes the checkout
  local url=$1; shift
  rm -rf "$CO"
  git clone -q "$@" "$url" "$CO" 2> "$SB/clone.log" || { cat "$SB/clone.log"; echo "the clone cannot be made"; exit 1; }
  identity "$CO"
  echo "staged" > "$CO/staged.txt"; git -C "$CO" add staged.txt
  echo "a change not staged" >> "$CO/README.md"
  echo "untracked" > "$CO/untracked.txt"
}

data() { # <dir> <value> <definition...>: status data, always with unowned/redis.json
  local dir=$1 value=$2 name files='{"definition":"","repository":"redis","file":"unowned/redis.json"}'
  shift 2
  rm -rf "$dir"; mkdir -p "$dir/definitions" "$dir/unowned"
  printf '{"repository":"redis","value":"%s"}\n' "$value" > "$dir/unowned/redis.json"
  for name in "$@"; do
    printf '{"definition":"%s","value":"%s"}\n' "$name" "$value" > "$dir/definitions/$name.json"
    files="{\"definition\":\"$name\",\"file\":\"definitions/$name.json\"},$files"
  done
  printf '{"schema_version":1,"value":"%s","files":[%s]}\n' "$value" "$files" > "$dir/index.json"
}
seed_branch() { # <branch> <dir>: another writer's commit of <dir> on that branch of origin; prints its sha
  local tree parent sha index="$SB/seed.index"
  rm -f "$index"
  GIT_INDEX_FILE="$index" git --git-dir="$ORIGIN" --work-tree="$2" add -A . || exit 1
  tree=$(GIT_INDEX_FILE="$index" git --git-dir="$ORIGIN" write-tree)
  parent=$(tip "$1")
  sha=$(git --git-dir="$ORIGIN" commit-tree "$tree" ${parent:+-p "$parent"} -m "another writer") || exit 1
  git --git-dir="$ORIGIN" update-ref "refs/heads/$1" "$sha"
  echo "$sha"
}
tip() { git --git-dir="$ORIGIN" rev-parse -q --verify "refs/heads/$1"; }
refs() { git --git-dir="$ORIGIN" for-each-ref --format='%(refname) %(objectname)'; }
pushes() { wc -l < "$SB/pushes"; }

state() { # the checkout's branch, index and working tree
  git -C "$CO" symbolic-ref -q HEAD
  git -C "$CO" rev-parse HEAD
  git -C "$CO" ls-files -s
  (cd "$CO" && find . -path ./.git -prune -o -type f -print | sort | xargs -d '\n' sha256sum)
}
run() { # <args...>: the script, run in the checkout
  local before after
  before=$(state)
  OUT=$(cd "$CO" && PATH="$SB/bin:$PATH" SB_DIR="$SB" REAL_GIT="$REAL_GIT" ALL_PUSHES="$ROOT/pushes" \
    "$STATUS_BRANCH" "$@" 2> "$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
  after=$(state)
  RUNS=$((RUNS+1))
  case $OUT in "committed "*) COMMITTED=$((COMMITTED+1)) ;; esac
  [ "$before" = "$after" ] || TOUCHED="$TOUCHED
case $CASE, $1 $2: $(diff <(echo "$before") <(echo "$after"))"
}
seen() { printf 'rc=%s\nstdout: %s\nstderr: %s\npushes: %s\n' "$RC" "$OUT" "$ERR" "$(cat "$SB/pushes")"; }
error_names() { grep -qE -- "^::error.*$1" <<<"$OUT
$ERR"; } # <text>: an ::error line has it
says() { grep -qF -- "$1" <<<"$OUT
$ERR"; }
holds() { # <commit> <dir>: that commit of origin has exactly the files of <dir>
  rm -rf "$SB/tree"; mkdir "$SB/tree"
  [ -n "$1" ] && git --git-dir="$ORIGIN" archive "$1" 2>&1 | tar -x -C "$SB/tree" 2>/dev/null
  diff -r "$2" "$SB/tree" > "$SB/diff" 2>&1
}

# ---- fetch ----

# 1: the branch is not on origin: an empty <dir>, "absent". <dir> may be
#    missing or empty before.
for before in missing empty; do
  fresh
  [ "$before" = empty ] && mkdir "$SB/out"
  run fetch "$BRANCH" "$SB/out"
  [ "$RC" -eq 0 ] && [ "$OUT" = absent ] && [ -d "$SB/out" ] && [ -z "$(ls -A "$SB/out")" ] \
    && pass "fetch, branch absent, <dir> $before: an empty <dir> and 'absent'" \
    || fail "fetch, branch absent, <dir> $before: want exit 0, 'absent' and an empty <dir>" "$(seen)" "$(ls -lA "$SB/out" 2>&1)"
done

# 2: a branch whose name only ends the same (old/status-data) and a tag of the
#    same name are not the branch.
fresh
data "$SB/old" old grafana
seed_branch "old/$BRANCH" "$SB/old" > /dev/null
git --git-dir="$ORIGIN" update-ref "refs/tags/$BRANCH" "$(tip main)"
run fetch "$BRANCH" "$SB/out"
[ "$RC" -eq 0 ] && [ "$OUT" = absent ] && [ -d "$SB/out" ] && [ -z "$(ls -A "$SB/out")" ] \
  && pass "fetch, only old/$BRANCH and a tag $BRANCH there: 'absent'" \
  || fail "fetch, only old/$BRANCH and a tag $BRANCH there: want exit 0, 'absent' and an empty <dir>" "$(seen)"

# 3: the branch is there: its files, no .git, "present <sha>".
for before in missing empty; do
  fresh
  data "$SB/data" one grafana postgres
  sha=$(seed_branch "$BRANCH" "$SB/data")
  [ "$before" = empty ] && mkdir "$SB/out"
  run fetch "$BRANCH" "$SB/out"
  [ "$RC" -eq 0 ] && [ "$OUT" = "present $sha" ] && diff -r "$SB/data" "$SB/out" > "$SB/diff" 2>&1 \
    && pass "fetch, branch there, <dir> $before: its files, no .git, and 'present <sha>'" \
    || fail "fetch, branch there, <dir> $before: want exit 0, 'present $sha' and exactly the branch's files" "$(seen)" "$(cat "$SB/diff" 2>/dev/null)"
done

# 4: a relative <dir> is read from where the script was called.
fresh
data "$SB/data" one grafana
sha=$(seed_branch "$BRANCH" "$SB/data")
run fetch "$BRANCH" ../out
[ "$RC" -eq 0 ] && [ "$OUT" = "present $sha" ] && diff -r "$SB/data" "$SB/out" > "$SB/diff" 2>&1 \
  && pass "fetch into a relative <dir>" \
  || fail "fetch into a relative <dir>: want exit 0, 'present $sha' and the branch's files in it" "$(seen)"

# 5: origin's tip counts, not the one the clone saw earlier.
fresh
data "$SB/old" old grafana
seed_branch "$BRANCH" "$SB/old" > /dev/null
clone "$ORIGIN"
data "$SB/data" new grafana
sha=$(seed_branch "$BRANCH" "$SB/data")
run fetch "$BRANCH" "$SB/out"
[ "$RC" -eq 0 ] && [ "$OUT" = "present $sha" ] && diff -r "$SB/data" "$SB/out" > "$SB/diff" 2>&1 \
  && pass "fetch, the clone behind origin: origin's tip" \
  || fail "fetch, the clone behind origin: want exit 0, 'present $sha' and its files" "$(seen)"

# 6: a <dir> with something in it: exit 2, and it is left as it was.
fresh
data "$SB/data" one grafana
seed_branch "$BRANCH" "$SB/data" > /dev/null
mkdir "$SB/out"; echo mine > "$SB/out/.kept"
run fetch "$BRANCH" "$SB/out"
[ "$RC" -eq 2 ] && [ "$(ls -A "$SB/out")" = .kept ] && [ "$(cat "$SB/out/.kept")" = mine ] \
  && pass "fetch into a <dir> that is not empty: exit 2, left as it was" \
  || fail "fetch into a <dir> that is not empty: want exit 2 and <dir> left as it was" "$(seen)" "$(ls -A "$SB/out")"

# 7: origin cannot be reached: exit 1, ::error naming the branch, never
#    "absent" (a failed read is not a first run) and never the copy the clone
#    still has.
for known in "never seen" "seen earlier"; do
  fresh
  data "$SB/data" one grafana
  if [ "$known" = "seen earlier" ]; then seed_branch "$BRANCH" "$SB/data" > /dev/null; clone "$ORIGIN"; fi
  git -C "$CO" remote set-url origin "$SB/gone.git"
  run fetch "$BRANCH" "$SB/out"
  [ "$RC" -eq 1 ] && error_names "$BRANCH" && ! grep -qE 'absent|present' <<<"$OUT" \
    && pass "fetch, origin unreachable, branch $known: exit 1, ::error naming it, not 'absent'" \
    || fail "fetch, origin unreachable, branch $known: want exit 1, an ::error line naming $BRANCH, no 'absent' or 'present'" "$(seen)"
done

# 8: origin names the branch but its files cannot be read (one is lost there):
#    git fails, the same answer.
fresh
data "$SB/data" one grafana
seed_branch "$BRANCH" "$SB/data" > /dev/null
blob=$(git --git-dir="$ORIGIN" rev-parse "refs/heads/$BRANCH:definitions/grafana.json")
rm -f "$ORIGIN/objects/${blob:0:2}/${blob:2}"
run fetch "$BRANCH" "$SB/out"
[ "$RC" -eq 1 ] && error_names "$BRANCH" && ! grep -qE 'absent|present' <<<"$OUT" \
  && pass "fetch, git fails after the branch was found: exit 1, ::error naming it" \
  || fail "fetch, git fails after the branch was found: want exit 1, an ::error line naming $BRANCH, no 'absent' or 'present'" "$(seen)"

# ---- commit ----

# 9: the branch is absent: a first commit without a parent, exactly <dir>'s
#    files (no file or history of main), pushed; "committed <sha>"; the
#    message and the bot as author and committer, not the checkout's user.
fresh
data "$SB/data" one grafana postgres
main=$(tip main)
run commit "$BRANCH" "$SB/data" "$MESSAGE"
sha=$(tip "$BRANCH")
[ "$RC" -eq 0 ] && [ -n "$sha" ] && [ "$OUT" = "committed $sha" ] \
  && pass "first commit: pushed, 'committed <sha>'" \
  || fail "first commit: want exit 0, the branch on origin and 'committed <its sha>'" "$(seen)" "$(refs)"
[ -n "$sha" ] && [ "$(git --git-dir="$ORIGIN" rev-list "$sha")" = "$sha" ] \
  && pass "first commit: no parent, no history of main" \
  || fail "first commit: want one commit without a parent" "$(refs)"
holds "$sha" "$SB/data" \
  && pass "first commit: exactly the files of <dir>, none of main" \
  || fail "first commit: want exactly the files of <dir>" "$(cat "$SB/diff")"
[ -n "$sha" ] && [ "$(git --git-dir="$ORIGIN" log -1 --format=%B "$sha")" = "$MESSAGE" ] \
  && pass "first commit: the message given" \
  || fail "first commit: want the message '$MESSAGE'" "$(refs)"
who=""; [ -n "$sha" ] && who=$(git --git-dir="$ORIGIN" log -1 --format='%an <%ae>|%cn <%ce>' "$sha")
[ "$who" = "$BOT|$BOT" ] \
  && pass "first commit: author and committer are the bot" \
  || fail "first commit: want author and committer $BOT" "got: $who"
[ "$RC" -eq 0 ] && [ -n "$sha" ] && [ "$(tip main)" = "$main" ] && [ "$(refs | wc -l)" -eq 2 ] \
  && pass "first commit: origin has the new branch and main as it was, nothing else" \
  || fail "first commit: want main unchanged and one new branch" "$(refs)"

# 10: the branch is there: ONE new commit on its tip. A definition's file no
#     longer in <dir> is gone from it and still in the history.
fresh
data "$SB/one" one grafana postgres
old=$(seed_branch "$BRANCH" "$SB/one")
data "$SB/two" two grafana valkey
run commit "$BRANCH" "$SB/two" "$MESSAGE"
sha=$(tip "$BRANCH")
[ "$RC" -eq 0 ] && [ "$sha" != "$old" ] && [ "$OUT" = "committed $sha" ] \
  && [ "$(git --git-dir="$ORIGIN" rev-list "$sha")" = "$sha
$old" ] \
  && pass "second commit: one new commit on the tip, 'committed <sha>'" \
  || fail "second commit: want exit 0, one new commit on $old and 'committed <sha>'" "$(seen)" "$(git --git-dir="$ORIGIN" rev-list "$sha")"
holds "$sha" "$SB/two" \
  && pass "second commit: exactly the files of <dir>" \
  || fail "second commit: want exactly the files of <dir>" "$(cat "$SB/diff")"
[ "$sha" != "$old" ] && ! git --git-dir="$ORIGIN" cat-file -e "$sha:definitions/postgres.json" 2>/dev/null \
  && git --git-dir="$ORIGIN" cat-file -e "$sha~1:definitions/postgres.json" 2>/dev/null \
  && pass "second commit: a definition's file no longer in <dir> is gone, and still in the history" \
  || fail "second commit: want definitions/postgres.json gone from the tip and in its parent" "$(refs)"
[ "$sha" != "$old" ] && [ "$(git --git-dir="$ORIGIN" log -1 --format='%an <%ae>|%cn <%ce>|%B' "$sha")" = "$BOT|$BOT|$MESSAGE" ] \
  && pass "second commit: the bot as author and committer, the message given" \
  || fail "second commit: want the bot twice and the message" "$(git --git-dir="$ORIGIN" log -1 --format='%an <%ae>|%cn <%ce>|%B' "$sha")"

# 11: the tip is origin's, not the one the clone saw earlier: <dir> equal to
#     the older commit is a change, on top of the newer one.
fresh
data "$SB/one" one grafana
seed_branch "$BRANCH" "$SB/one" > /dev/null
clone "$ORIGIN"
data "$SB/two" two grafana
old=$(seed_branch "$BRANCH" "$SB/two")
run commit "$BRANCH" "$SB/one" "$MESSAGE"
sha=$(tip "$BRANCH")
[ "$RC" -eq 0 ] && [ "$OUT" = "committed $sha" ] && [ "$(git --git-dir="$ORIGIN" rev-parse "$sha~1")" = "$old" ] && holds "$sha" "$SB/one" \
  && pass "commit, the clone behind origin: on origin's tip" \
  || fail "commit, the clone behind origin: want exit 0 and a commit of <dir> on $old" "$(seen)" "$(refs)"

# 12: a shallow clone, as the runner's checkout makes: the branch keeps its
#     whole history.
fresh
data "$SB/one" one grafana; seed_branch "$BRANCH" "$SB/one" > /dev/null
data "$SB/two" two grafana; old=$(seed_branch "$BRANCH" "$SB/two")
clone "file://$ORIGIN" --depth 1
data "$SB/three" three grafana
run commit "$BRANCH" "$SB/three" "$MESSAGE"
sha=$(tip "$BRANCH")
[ "$RC" -eq 0 ] && [ "$OUT" = "committed $sha" ] && [ "$(git --git-dir="$ORIGIN" rev-parse "$sha~1")" = "$old" ] \
  && [ "$(git --git-dir="$ORIGIN" rev-list --count "$sha")" -eq 3 ] && holds "$sha" "$SB/three" \
  && pass "commit from a shallow clone: on the tip, the history whole" \
  || fail "commit from a shallow clone: want exit 0 and a third commit on $old" "$(seen)" "$(refs)"

# 13: exactly the files of <dir>, also when the checkout ignores such names;
#     <dir> given relative to where the script was called.
fresh
printf '%s\n' 'unowned/' 'grafana.json' >> "$CO/.git/info/exclude"
data "$SB/data" one grafana
run commit "$BRANCH" ../data "$MESSAGE"
sha=$(tip "$BRANCH")
[ "$RC" -eq 0 ] && [ -n "$sha" ] && holds "$sha" "$SB/data" \
  && pass "commit of a relative <dir>, names the checkout ignores: every file is in it" \
  || fail "commit of a relative <dir>, names the checkout ignores: want exit 0 and exactly the files of <dir>" "$(seen)" "$(cat "$SB/diff" 2>/dev/null)"

# 14: <dir> equal to the tip: no commit, "unchanged <sha>".
fresh
data "$SB/data" one grafana
old=$(seed_branch "$BRANCH" "$SB/data")
before=$(refs)
run commit "$BRANCH" "$SB/data" "$MESSAGE"
[ "$RC" -eq 0 ] && [ "$OUT" = "unchanged $old" ] && [ "$(refs)" = "$before" ] \
  && pass "commit, <dir> equal to the tip: no commit, 'unchanged <sha>'" \
  || fail "commit, <dir> equal to the tip: want exit 0, 'unchanged $old' and origin as it was" "$(seen)" "$(refs)"

# 15: refused before anything is pushed, exit 1 naming the file: no
#     index.json, one that does not parse (cut short, or empty), a file it
#     names that <dir> lacks.
for hole in "no index.json" "index.json cut short" "index.json empty" "definitions/postgres.json missing" "unowned/redis.json missing"; do
  fresh
  data "$SB/one" one grafana postgres
  seed_branch "$BRANCH" "$SB/one" > /dev/null
  data "$SB/data" two grafana postgres
  want=index.json
  case $hole in
    "no index.json") rm "$SB/data/index.json" ;;
    "index.json cut short") printf '{"files":[' > "$SB/data/index.json" ;;
    "index.json empty") : > "$SB/data/index.json" ;;
    *) want=${hole% missing}; rm "$SB/data/$want" ;;
  esac
  before=$(refs)
  run commit "$BRANCH" "$SB/data" "$MESSAGE"
  [ "$RC" -eq 1 ] && says "$want" && [ "$(pushes)" -eq 0 ] && [ "$(refs)" = "$before" ] \
    && pass "commit, $hole: exit 1 naming $want, nothing pushed" \
    || fail "commit, $hole: want exit 1 naming $want and nothing pushed" "$(seen)"
done

# 16: never main, and never origin's default branch (here trunk, which the
#     clone has no origin/HEAD for, as on a runner): exit 2, nothing pushed.
for name in main trunk; do
  fresh
  git --git-dir="$ORIGIN" update-ref refs/heads/trunk "$(tip main)"
  git --git-dir="$ORIGIN" symbolic-ref HEAD refs/heads/trunk
  git -C "$CO" remote set-head origin --delete
  data "$SB/data" one grafana
  before=$(refs)
  run commit "$name" "$SB/data" "$MESSAGE"
  [ "$RC" -eq 2 ] && [ "$(pushes)" -eq 0 ] && [ "$(refs)" = "$before" ] \
    && pass "commit to $name, origin's default branch trunk: exit 2, nothing pushed" \
    || fail "commit to $name, origin's default branch trunk: want exit 2 and nothing pushed" "$(seen)" "$(refs)"
done

# 17: origin rejects the push (a pre-receive hook): exit 1, ::error naming the
#     branch, origin as it was.
for there in absent there; do
  fresh
  data "$SB/one" one grafana
  [ "$there" = there ] && seed_branch "$BRANCH" "$SB/one" > /dev/null
  printf '#!/bin/sh\necho "not allowed by the ruleset" >&2\nexit 1\n' > "$ORIGIN/hooks/pre-receive"
  chmod +x "$ORIGIN/hooks/pre-receive"
  data "$SB/data" two grafana
  before=$(refs)
  run commit "$BRANCH" "$SB/data" "$MESSAGE"
  [ "$RC" -eq 1 ] && error_names "$BRANCH" && ! grep -qE 'committed|unchanged' <<<"$OUT" \
    && [ "$(pushes)" -gt 0 ] && [ "$(refs)" = "$before" ] \
    && pass "commit, push rejected, branch $there: exit 1, ::error naming it, origin as it was" \
    || fail "commit, push rejected, branch $there: want a push, exit 1, an ::error line naming $BRANCH, origin as it was" "$(seen)" "$(refs)"
done

# 18: never forced: another writer's commit that lands just before the push
#     stays the tip, and the push fails.
for there in absent there; do
  fresh
  data "$SB/one" one grafana
  old=""; [ "$there" = there ] && old=$(seed_branch "$BRANCH" "$SB/one")
  data "$SB/rival" rival grafana
  rival=$(seed_branch "$BRANCH" "$SB/rival")
  if [ -n "$old" ]; then git --git-dir="$ORIGIN" update-ref "refs/heads/$BRANCH" "$old"
  else git --git-dir="$ORIGIN" update-ref -d "refs/heads/$BRANCH"; fi
  echo "refs/heads/$BRANCH $rival" > "$SB/race"
  data "$SB/data" two grafana
  run commit "$BRANCH" "$SB/data" "$MESSAGE"
  [ ! -f "$SB/race" ] && [ "$RC" -eq 1 ] && error_names "$BRANCH" && [ "$(tip "$BRANCH")" = "$rival" ] \
    && pass "commit, another writer first, branch $there before: exit 1, the other commit stays" \
    || fail "commit, another writer first, branch $there before: want a push, exit 1, an ::error line naming $BRANCH, and $rival still the tip" "$(seen)" "$(refs)"
done

# 19: origin cannot be reached: no first commit on a guess.
fresh
data "$SB/data" one grafana
git -C "$CO" remote set-url origin "$SB/gone.git"
run commit "$BRANCH" "$SB/data" "$MESSAGE"
[ "$RC" -eq 1 ] && error_names "$BRANCH" && ! grep -qE 'committed|unchanged' <<<"$OUT" \
  && pass "commit, origin unreachable: exit 1, ::error naming the branch" \
  || fail "commit, origin unreachable: want exit 1 and an ::error line naming $BRANCH" "$(seen)"

# 20: a file the index does not name is committed too: evidence/22.json, what
#     the close of issue #22 rests on (Req 6.72; task 26.4). The next day's
#     <dir> has none: it is gone from the tip, and a link to the first commit
#     still finds it.
fresh
data "$SB/one" one grafana
mkdir "$SB/one/evidence"
printf '{\n  "issue": 22,\n  "action": "close"\n}\n' > "$SB/one/evidence/22.json"
run commit "$BRANCH" "$SB/one" "$MESSAGE"
first=$(tip "$BRANCH")
[ "$RC" -eq 0 ] && [ -n "$first" ] && [ "$OUT" = "committed $first" ] && holds "$first" "$SB/one" \
  && pass "commit, an evidence file the index does not name: pushed byte for byte, 'committed <sha>'" \
  || fail "commit, an evidence file the index does not name: want exit 0, 'committed <the tip>' and exactly the files of <dir>" "$(seen)" "$(cat "$SB/diff" 2>/dev/null)"
data "$SB/two" two grafana
run commit "$BRANCH" "$SB/two" "$MESSAGE"
sha=$(tip "$BRANCH")
[ "$RC" -eq 0 ] && [ "$sha" != "$first" ] && [ "$OUT" = "committed $sha" ] && holds "$sha" "$SB/two" && holds "$first" "$SB/one" \
  && pass "next commit without the evidence file: gone from the tip, still in the first commit" \
  || fail "next commit without the evidence file: want it gone from the tip and still in $first" "$(seen)" "$(cat "$SB/diff" 2>/dev/null)"

# ---- over all runs above ----

# 21: no push used a force option or a +refspec.
forced=$(grep -E -- '(^| )(-f|--force[^ ]*|--mirror|\\?\+[^ ]*) ' "$ROOT/pushes")
[ -s "$ROOT/pushes" ] && [ -z "$forced" ] \
  && pass "no push was forced" \
  || fail "want pushes, and none forced" "pushes: $(wc -l < "$ROOT/pushes")" "$forced"

# 22: the checkout's branch, index and working tree are as they were after
#     every run (and some of those runs did commit).
[ "$COMMITTED" -gt 0 ] && [ -z "$TOUCHED" ] \
  && pass "the checkout is left as it was in all $RUNS runs" \
  || fail "want runs that commit, and the checkout left as it was in every run" "runs: $RUNS, committed: $COMMITTED" "$TOUCHED"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all status-branch tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
