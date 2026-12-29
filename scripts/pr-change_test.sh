#!/usr/bin/env bash
# Tests for scripts/pr-change.sh: a pull request's own change, for the commits
# between the merge base and the head, as a record without line numbers and
# context, so a rebase that changes nothing leaves it as it was (Req 7.29).
#
# Every case works in a real temporary git repository; nothing uses the
# network, and neither the user's nor the system's git configuration is read.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PRCHANGE="$HERE/pr-change.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

fresh() { # a sandbox with an empty repository on branch main
  SB=$(mktemp -d); REPO="$SB/repo"
  git init -q -b main "$REPO"
  git -C "$REPO" config user.name test
  git -C "$REPO" config user.email test@example.invalid
}
commit() { # <message> -> everything in the checkout committed, unsigned
  git -C "$REPO" add -A && git -C "$REPO" -c commit.gpgsign=false commit -q -m "$1"
}
run() { # <args...>: pr-change.sh in the repository; exit code in RC, stdout in OUT, stderr in ERR
  OUT=$(cd "$REPO" && "$PRCHANGE" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}

# 1: the shape of #566: one modified file, three digests replaced, the three
#    lines not adjacent. The base branch got a later commit in another file, so
#    the change is the one since the merge base. One header line (status, old
#    mode, new mode, path), then the removed and added lines as git diff -U0
#    gives them, six in all.
fresh
pins() { # <a> <b> <c> -> a file with three digest lines, other lines between them
  printf 'first:\n  digest: sha256:%s\n  keep: 1\n  keep: 2\nsecond:\n  digest: sha256:%s\n  keep: 3\n  keep: 4\nthird:\n  digest: sha256:%s\n' "$@"
}
pins aaa bbb ccc > "$REPO/pins.yaml"
printf 'before\n' > "$REPO/other.txt"
commit "the merge base"
git -C "$REPO" checkout -q -b feature
pins ddd eee fff > "$REPO/pins.yaml"
commit "three digests replaced"
git -C "$REPO" checkout -q main
printf 'after\n' > "$REPO/other.txt"
commit "a later commit on the base branch"
run main feature
want='modified 100644 100644 pins.yaml
-  digest: sha256:aaa
+  digest: sha256:ddd
-  digest: sha256:bbb
+  digest: sha256:eee
-  digest: sha256:ccc
+  digest: sha256:fff'
label="one modified file, three line pairs: exit 0, one header line and the six lines"
[ "$RC" -eq 0 ] && [ "$OUT" = "$want" ] && pass "$label" \
  || fail "$label" "want rc=0, stdout:" "$want" "got rc=$RC, stdout:" "${OUT:-(nothing)}" "stderr: $ERR"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all pr-change tests passed"
