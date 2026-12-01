#!/usr/bin/env bash
# Tests for scripts/base-tree.sh: the one extraction of a pull request's base
# that the checks comparing against it share (finding F8). Inside a git
# checkout it resolves the merge base of <base-ref> and HEAD, writes image/,
# catalogue-policy.yaml and triage/vex/ of that commit under <out-dir>, and
# prints the commit id.
#
# Every case works in a real temporary git repository; nothing uses the
# network, and neither the user's nor the system's git configuration is read.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
BASETREE="$HERE/base-tree.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

fresh() { # a sandbox with an empty repository on branch main; OUTDIR does not exist yet
  SB=$(mktemp -d); REPO="$SB/repo"; OUTDIR="$SB/out"
  git init -q -b main "$REPO"
  git -C "$REPO" config user.name test
  git -C "$REPO" config user.email test@example.invalid
  git -C "$REPO" config commit.gpgsign false
}
put() { # <path> <content> -> the file in the checkout, its directories created
  mkdir -p "$REPO/$(dirname "$1")"; printf '%s\n' "$2" > "$REPO/$1"
}
commit() { # <message> -> everything in the checkout committed
  git -C "$REPO" add -A && git -C "$REPO" commit -q -m "$1"
}
id() { git -C "$REPO" rev-parse "$1"; } # <ref> -> its commit id
run() { # <args...>: base-tree.sh in the repository
  OUT=$(cd "$REPO" && "$BASETREE" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
tree() { # <dir> -> every file under it, one line '<path>: <content>' each, sorted
  [ -d "$1" ] || { echo "(no directory)"; return; }
  (cd "$1" && find . -type f | LC_ALL=C sort | while read -r f; do printf '%s: %s\n' "${f#./}" "$(cat "$f")"; done)
}

# 1: the base branch moved on after the pull request branched off, and the
#    head changed the same files: the base tree is the merge base's, not the
#    base branch's tip and not the head's. Exit 0, the merge base's id alone
#    on stdout, and the three paths under <out-dir> with the merge base's
#    content, nothing beside them (README.md and triage/LOG.md stay out).
fresh
put README.md "readme"
put image/app/image.yaml "app at the merge base"
put catalogue-policy.yaml "policy at the merge base"
put triage/vex/app.json "vex at the merge base"
put triage/LOG.md "log"
commit "the merge base"
WANT_ID=$(id HEAD)
git -C "$REPO" checkout -q -b feature
put image/app/image.yaml "app at the head"
put catalogue-policy.yaml "policy at the head"
put triage/vex/app.json "vex at the head"
commit "the head"
git -C "$REPO" checkout -q main
put image/app/image.yaml "app at the base's tip"
put image/later/image.yaml "added on the base later"
put catalogue-policy.yaml "policy at the base's tip"
put triage/vex/app.json "vex at the base's tip"
commit "the base moved on"
git -C "$REPO" checkout -q feature
run main "$OUTDIR"
WANT_TREE=$'catalogue-policy.yaml: policy at the merge base\nimage/app/image.yaml: app at the merge base\ntriage/vex/app.json: vex at the merge base'
GOT_TREE=$(tree "$OUTDIR")
[ "$RC" -eq 0 ] && pass "base moved on: exit 0" || fail "base moved on: rc=$RC, want 0" "stderr: $ERR"
[ "$OUT" = "$WANT_ID" ] && pass "base moved on: stdout is the merge base's commit id" \
  || fail "base moved on: stdout is not the merge base's commit id" "want: $WANT_ID" "got: $OUT" "stderr: $ERR"
[ "$GOT_TREE" = "$WANT_TREE" ] && pass "base moved on: the three paths hold the merge base's content, nothing beside them" \
  || fail "base moved on: the out-dir does not hold the merge base's three paths" "want:" "$WANT_TREE" "got:" "$GOT_TREE" "stderr: $ERR"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all base-tree tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
