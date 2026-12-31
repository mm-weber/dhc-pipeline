#!/usr/bin/env bash
# Tests for scripts/sync-go-version.sh: a module's go line and the go-version
# of its workflow steps move together (Req 3.20; task 34.2).
#
#   sync-go-version.sh <module-dir>
#
# Each case gets a scratch git repository with copies of the real workflows,
# go.mod files and scripts/, and runs the copy of the script in it. Which line
# belongs to which module is asked of scripts/lint-pins.sh --go-versions before
# the run, never worked out here. No network; the machine's git configuration
# plays no part.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

ROOT=$(mktemp -d) || exit 1
trap 'rm -rf "$ROOT"' EXIT
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
CASE=0  # one directory per case

fresh() { # a scratch tree with the real workflows, go.mod files and scripts
  CASE=$((CASE+1)); SB="$ROOT/$CASE/repo"
  mkdir -p "$SB/.github" "$SB/test" "$SB/triage/rescan"
  cp -R "$HERE/../.github/workflows" "$SB/.github/"
  cp "$HERE/../test/go.mod" "$SB/test/"
  cp "$HERE/../triage/rescan/go.mod" "$SB/triage/rescan/"
  cp -R "$HERE" "$SB/scripts"
}
commit_tree() { # the state the run starts from, so git diff shows what the run changed
  {
    git -C "$SB" init --initial-branch=main && git -C "$SB" add -A \
      && git -C "$SB" -c user.name=tester -c user.email=tester@example.invalid -c commit.gpgsign=false commit -m "before the run"
  } > "$ROOT/$CASE/setup.log" 2>&1 || { cat "$ROOT/$CASE/setup.log"; echo "the scratch repository cannot be made"; exit 1; }
}
listed() { # <go.mod>: its lines in the listing (go.mod, workflow:line, has, wants)
  "$SB/scripts/lint-pins.sh" --go-versions "$SB" | awk -F'\t' -v m="$1" '$1 == m'
}
texts_at() { # reads <workflow>:<line> per line, prints each with the text now there
  local at
  while IFS= read -r at; do printf '%s:%s\n' "$at" "$(sed -n "${at##*:}p" "$SB/${at%:*}")"; done
}

# 1: test/go.mod says a newer go line than its two workflow lines (1.26.7, as
#    pull request #508 did; 1.26.8 once 1.26.7 is the shipped one, so the two
#    always differ). The run writes the new version into those two lines and
#    nothing else in them, names both on stdout and exits 0; the lines of
#    triage/rescan/go.mod stay (Req 3.20)
NAME="go line raised: both workflow lines of test/go.mod follow, those of triage/rescan/go.mod stay"
fresh
HAS=$(sed -nE 's/^go ([0-9.]+)$/\1/p' "$SB/test/go.mod")
WANTS=1.26.7; [ "$HAS" = "$WANTS" ] && WANTS=1.26.8
sed -i -E "s/^go .*/go $WANTS/" "$SB/test/go.mod"
commit_tree
listing=$(listed test/go.mod)
moved=$(cut -f2 <<<"$listing"); stays=$(listed triage/rescan/go.mod | cut -f2)
# shellcheck disable=SC2001 # one anchored pattern per line, which sed says plainest
if [ "$(cut -f3,4 <<<"$listing" | sort -u)" != "$HAS"$'\t'"$WANTS" ] || [ -z "$stays" ] \
  || [ "$(sed 's/:[0-9]*$//' <<<"$moved" | sort)" != $'.github/workflows/e2e.yml\n.github/workflows/validate.yml' ]; then
  fail "case 1 fixture: the listing does not name one line of e2e.yml and one of validate.yml with has $HAS, wants $WANTS, and lines of triage/rescan/go.mod" "$listing"
else
  # the same text with only the version changed, so quotes and indentation count
  want_moved=$(texts_at <<<"$moved" | sed "s/'${HAS//./\\.}'/'$WANTS'/")
  want_stays=$(texts_at <<<"$stays")
  out=$(cd "$SB" && scripts/sync-go-version.sh test 2>"$ROOT/$CASE/stderr"); rc=$?
  got_moved=$(texts_at <<<"$moved"); got_stays=$(texts_at <<<"$stays")
  stat=$(git -C "$SB" diff --stat -- .github/workflows | tail -n 1)
  want_stat=" 2 files changed, 2 insertions(+), 2 deletions(-)"
  problems=()
  [ "$rc" -eq 0 ] || problems+=("exit $rc, expected 0; stderr: $(cat "$ROOT/$CASE/stderr")")
  [ "$got_moved" = "$want_moved" ] || problems+=("lines of test/go.mod, expected:" "$want_moved" "actual:" "$got_moved")
  [ "$got_stays" = "$want_stays" ] || problems+=("lines of triage/rescan/go.mod, expected:" "$want_stays" "actual:" "$got_stays")
  [ "$stat" = "$want_stat" ] || problems+=("git diff --stat of the workflows, expected '$want_stat', actual '${stat:- no change}'")
  while IFS= read -r at; do
    grep -qE "(^|[^[:alnum:]_./-])${at//./\\.}([^0-9]|$)" <<<"$out" || problems+=("stdout, expected to name $at, actual '$out'")
  done <<<"$moved"
  if [ "${#problems[@]}" -eq 0 ]; then pass "$NAME"; else fail "$NAME" "${problems[@]}"; fi
fi

shipped() { sed -nE 's/^go ([0-9.]+)$/\1/p' "$SB/test/go.mod"; } # the go line of test/go.mod
raise() { # sets HAS and WANTS and writes WANTS into test/go.mod, as case 1 does
  HAS=$(shipped); WANTS=1.26.7; [ "$HAS" = "$WANTS" ] && WANTS=1.26.8
  sed -i -E "s/^go .*/go $WANTS/" "$SB/test/go.mod"
}
run_sync() { # [argument]: runs the copy of the script; sets out, err and rc
  out=$(cd "$SB" && scripts/sync-go-version.sh "$@" 2>"$ROOT/$CASE/stderr"); rc=$?
  err=$(cat "$ROOT/$CASE/stderr")
}
unchanged() { # adds a problem for every file the run changed
  local changed
  changed=$(git -C "$SB" status --porcelain)
  [ -z "$changed" ] || problems+=("${1:-}files, expected none changed, actual:" "$changed")
}
verdict() { if [ "${#problems[@]}" -eq 0 ]; then pass "$NAME"; else fail "$NAME" "${problems[@]}"; fi; }

# 2: nothing to do: both lines of test/go.mod already have its go line. No file
#    changes, one line on stdout says so, exit 0 (Req 3.20)
NAME="nothing to do: no file changes and one line says the 2 lines already equal the go line"
fresh
HAS=$(shipped)
commit_tree
run_sync test
problems=()
[ "$rc" -eq 0 ] || problems+=("exit $rc, expected 0; stderr: $err")
unchanged
[ "$(grep -c . <<<"$out")" -eq 1 ] && grep -qE "(^|[^0-9.])2 lines .*already equal.* ${HAS//./\\.}([^0-9]|$)" <<<"$out" \
  || problems+=("stdout, expected one line saying 2 lines already equal $HAS, actual:" "$out")
verdict

# 3: the pin check refuses a raised go line and accepts the tree after the run
#    (Req 3.20). The pin check reads far more than `fresh` copies, so this tree
#    is every file of the working tree that git does not ignore.
NAME="the pin check exits 1 with two go-version errors before the run and 0 after it"
CASE=$((CASE+1)); SB="$ROOT/$CASE/repo"
mkdir -p "$SB"
(cd "$HERE/.." && git ls-files -z --cached --others --exclude-standard | tar --null -T - -cf -) | tar -xf - -C "$SB" \
  || { echo "the working tree cannot be copied"; exit 1; }
raise
commit_tree
before=$("$SB/scripts/lint-pins.sh" "$SB" 2>&1); before_rc=$?
run_sync test
after=$("$SB/scripts/lint-pins.sh" "$SB" 2>&1); after_rc=$?
problems=()
[ "$before_rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$before")" -eq 2 ] \
  && [ "$(grep -c "^::error.*with go-version ${HAS//./\\.}, not go-version ${WANTS//./\\.}" <<<"$before")" -eq 2 ] \
  || problems+=("before the run, expected exit 1 and two errors 'with go-version $HAS, not go-version $WANTS', actual exit $before_rc:" "$before")
[ "$rc" -eq 0 ] || problems+=("the run, exit $rc, expected 0; stderr: $err")
[ "$after_rc" -eq 0 ] || problems+=("after the run, expected the pin check to exit 0, actual exit $after_rc:" "$after")
verdict

# 4: one of the two go-version values is an expression (made up), in
#    validate.yml, so the line of e2e.yml comes before it in the listing. The
#    run exits 1 with one error naming file and line and writes neither line
#    (Req 3.20)
NAME="a go-version that is an expression: exit 1, one error naming file and line, no file changed"
fresh
raise
at=$(listed test/go.mod | cut -f2 | grep '^\.github/workflows/validate\.yml:')
sed -i -E "${at##*:}s/(go-version:[[:space:]]*).*/\1\${{ env.GO }}/" "$SB/${at%:*}"
commit_tree
# shellcheck disable=SC2016 # the expression is meant as text
if [ "$(listed test/go.mod | grep -cF "$at"$'\t''${{ env.GO }}')" -ne 1 ]; then
  fail "case 4 fixture: the listing does not name $at with the expression" "$(listed test/go.mod)"
else
  run_sync test
  problems=()
  [ "$rc" -eq 1 ] || problems+=("exit $rc, expected 1")
  said=$(printf '%s\n%s\n' "$out" "$err" | grep .)
  [ "$(grep -c . <<<"$said")" -eq 1 ] && grep -qE "(^|[^[:alnum:]_./-])${at//./\\.}([^0-9]|$)" <<<"$said" \
    || problems+=("output, expected one error naming $at, actual:" "$said")
  unchanged
  verdict
fi

# 5: what the script cannot work from is refused: exit 2, a usage line, nothing
#    changed (Req 3.20)
NAME="refusals (no argument, no go.mod, no go line): exit 2, a usage line, nothing changed"
problems=()
refused() { # <label> [argument]
  local label="$1: "; shift
  run_sync "$@"
  [ "$rc" -eq 2 ] || problems+=("${label}exit $rc, expected 2")
  grep -qi '^usage: .*sync-go-version\.sh <module-dir>' <<<"$err" \
    || problems+=("${label}stderr, expected a usage line, actual '$err'; stdout '$out'")
  unchanged "$label"
}
fresh
commit_tree
refused "no argument"
refused "a directory without go.mod" triage
fresh
sed -i '/^go /d' "$SB/test/go.mod"
commit_tree
refused "a go.mod without a go line" test
verdict

# 6: the bot image of Renovate 45 gives this script a Python without PyYAML,
#    which the pin check's listing reads YAML with (task 36.3). A python3 that
#    stands in for that one, first in PATH, hides the machine's packages and
#    answers 'python3 -m pip install' itself: it notes the call and puts the
#    machine's PyYAML into the directory the call names. The run installs from
#    the hash-pinned requirements file of its own tree, outside the tree, and
#    writes both lines as in case 1 (Req 3.20, 7.5)
REAL_PYTHON=$(command -v python3)
YAML_DIR=$(python3 -c 'import os, yaml; print(os.path.dirname(yaml.__file__))')
bot_python() { # <pip's exit code>
  mkdir -p "$ROOT/$CASE/bin"
  {
    printf '#!/usr/bin/env bash\nlog=%q yaml=%q real=%q rc=%q\n' "$ROOT/$CASE/pip.log" "$YAML_DIR" "$REAL_PYTHON" "$1"
    cat <<'STUB'
if [ "${1:-} ${2:-}" = "-m pip" ]; then
  printf '%s\n' "$*" >> "$log"
  while [ $# -gt 0 ]; do [ "$1" = --target ] && dir=$2; shift; done
  [ "$rc" -ne 0 ] || { mkdir -p "$dir" && ln -s "$yaml" "$dir/yaml"; }
  exit "$rc"
fi
exec "$real" -S "$@"
STUB
  } > "$ROOT/$CASE/bin/python3"
  chmod +x "$ROOT/$CASE/bin/python3"
}
NAME="a Python without PyYAML: it is installed from the hash-pinned requirements file and both lines follow"
fresh
cp "$HERE/../.github/requirements-ci.txt" "$SB/.github/"
raise
commit_tree
bot_python 0
PATH="$ROOT/$CASE/bin:$PATH" run_sync test
problems=()
[ "$rc" -eq 0 ] || problems+=("exit $rc, expected 0; stderr: $err")
[ "$(git -C "$SB" status --porcelain)" = $' M .github/workflows/e2e.yml\n M .github/workflows/validate.yml' ] \
  || problems+=("files, expected the two workflows changed and nothing else, actual:" "$(git -C "$SB" status --porcelain)")
grep -qE -- "--require-hashes .*-r .*/\.github/requirements-ci\.txt$" "$ROOT/$CASE/pip.log" 2>/dev/null \
  || problems+=("pip, expected one install with --require-hashes from the tree's requirements file, actual:" "$(cat "$ROOT/$CASE/pip.log" 2>/dev/null)")
dir=$(sed -nE 's/.*--target ([^ ]+).*/\1/p' "$ROOT/$CASE/pip.log" 2>/dev/null)
[ -n "$dir" ] && [ ! -e "$dir" ] || problems+=("the directory pip installed into, expected gone after the run: '$dir'")
verdict

# 7: a refused install (a hash that does not match, say) ends the run and
#    nothing is written; where PyYAML is there, pip is not called (Req 7.5)
NAME="a refused install fails the run with no file changed; with PyYAML there pip is not called"
fresh
cp "$HERE/../.github/requirements-ci.txt" "$SB/.github/"
raise
commit_tree
bot_python 1
PATH="$ROOT/$CASE/bin:$PATH" run_sync test
problems=()
[ "$rc" -ne 0 ] || problems+=("exit 0 after a refused install")
[ -s "$ROOT/$CASE/pip.log" ] || problems+=("pip was not called")
unchanged "after a refused install, "
sed -i 's/ -S / /' "$ROOT/$CASE/bin/python3"
rm -f "$ROOT/$CASE/pip.log"
PATH="$ROOT/$CASE/bin:$PATH" run_sync test
[ "$rc" -eq 0 ] || problems+=("with PyYAML there, exit $rc, expected 0; stderr: $err")
[ ! -e "$ROOT/$CASE/pip.log" ] || problems+=("with PyYAML there, pip was called:" "$(cat "$ROOT/$CASE/pip.log")")
verdict

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all tests passed"
