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
  cp -r "$HERE/../.github/workflows" "$SB/.github/"
  cp "$HERE/../test/go.mod" "$SB/test/"
  cp "$HERE/../triage/rescan/go.mod" "$SB/triage/rescan/"
  cp -r "$HERE" "$SB/scripts"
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

if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES test(s) failed"; exit 1; fi
echo "all tests passed"
