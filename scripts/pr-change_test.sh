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

# 2: --compare <record file> <record file> (Req 7.29). The commit changes one
#    line in each of two files. (a) Control: rebased onto a base where another
#    file and a distant line of the first file changed, its record is the one it
#    was, and the comparison says nothing. (b) Then the base changes the line
#    next to the commit's line in the first file, and the conflict is resolved
#    by hand with another added line: the comparison names that file alone.
fresh
rebase() { # <args...>: git rebase in the repository, quiet and unsigned
  GIT_EDITOR=true git -C "$REPO" -c commit.gpgsign=false rebase "$@" >/dev/null 2>&1
}
app() { # <image> <replicas> <log level> -> a file with the last line far from the first two
  printf 'image: %s\nreplicas: %s\nkeep: 1\nkeep: 2\nkeep: 3\nkeep: 4\nlog: %s\n' "$@"
}
record() { # <branch> <file>: the branch's record against main, written outside the repository
  run main "$1"; printf '%s\n' "$OUT" > "$2"
}
app app:1 1 info > "$REPO/app.yaml"
printf 'tool: 1\n' > "$REPO/tool.yaml"
printf 'before\n' > "$REPO/other.txt"
commit "the merge base"
git -C "$REPO" checkout -q -b feature
app app:2 1 info > "$REPO/app.yaml"
printf 'tool: 2\n' > "$REPO/tool.yaml"
commit "one line in each of two files"
record feature "$SB/before"
git -C "$REPO" checkout -q main
app app:1 1 debug > "$REPO/app.yaml"
printf 'after\n' > "$REPO/other.txt"
commit "another file and a distant line"
git -C "$REPO" checkout -q -b control feature
rebase main
record control "$SB/control"
run --compare "$SB/before" "$SB/control"
label="compare, a rebase that changes nothing: the records are identical, exit 0, nothing on stdout"
cmp -s "$SB/before" "$SB/control" && [ "$RC" -eq 0 ] && [ -z "$OUT" ] && pass "$label" \
  || fail "$label" "want identical records, rc=0, stdout: (nothing)" \
    "got rc=$RC, stdout:" "${OUT:-(nothing)}" "stderr: $ERR" "records:" "$(diff "$SB/before" "$SB/control")"
git -C "$REPO" checkout -q main
app app:1 2 debug > "$REPO/app.yaml"
commit "the neighbouring line"
git -C "$REPO" checkout -q -b resolved feature
rebase main # stops at the conflict in app.yaml
app app:3 2 debug > "$REPO/app.yaml"
git -C "$REPO" add app.yaml
rebase --continue
record resolved "$SB/resolved"
run --compare "$SB/before" "$SB/resolved"
label="compare, an added line resolved differently by hand: exit 1, one line naming app.yaml only"
[ "$RC" -eq 1 ] && [ "$(printf '%s\n' "$OUT" | wc -l)" -eq 1 ] \
  && [[ $OUT == *app.yaml* ]] && [[ $OUT != *tool.yaml* ]] && pass "$label" \
  || fail "$label" "want rc=1, stdout: one line naming app.yaml" \
    "got rc=$RC, stdout:" "${OUT:-(nothing)}" "stderr: $ERR"

# 3: the header names what happened to a file (Req 7.29). One branch adds a
#    file, deletes one, changes the mode alone of one and renames one. A renamed
#    file is one deletion and one addition; the files come in path order.
fresh
printf 'gone 1\ngone 2\n' > "$REPO/gone.txt"
printf 'echo hi\n' > "$REPO/mode.sh"
printf 'same content\n' > "$REPO/old-name.txt"
commit "the merge base"
git -C "$REPO" checkout -q -b feature
printf 'new 1\nnew 2\n' > "$REPO/added.txt"
rm "$REPO/gone.txt"
chmod +x "$REPO/mode.sh"
git -C "$REPO" mv old-name.txt new-name.txt
commit "added, deleted, mode changed, renamed"
run main feature
want='added 000000 100644 added.txt
+new 1
+new 2
deleted 100644 000000 gone.txt
-gone 1
-gone 2
modified 100644 100755 mode.sh
added 000000 100644 new-name.txt
+same content
deleted 100644 000000 old-name.txt
-same content'
label="added, deleted, mode alone and renamed files: exit 0, each header names what happened"
[ "$RC" -eq 0 ] && [ "$OUT" = "$want" ] && pass "$label" \
  || fail "$label" "want rc=0, stdout:" "$want" "got rc=$RC, stdout:" "${OUT:-(nothing)}" "stderr: $ERR"

# 4: a binary file has no lines to record, so its record names the full blob ids,
#    the old one and the new one, and an added or deleted file the one it has
#    (Req 7.29). The other branch puts another content under the same path: the
#    comparison of the two records names that file.
fresh
bin() { # <text> <file>: bytes with a NUL among them
  printf '%s\0\001\002\n' "$1" > "$REPO/$2"
}
blob() { # <commit:path> -> the full blob id
  git -C "$REPO" rev-parse "$1"
}
bin one blob.bin
bin gone gone.bin
commit "the merge base"
git -C "$REPO" checkout -q -b feature
bin two blob.bin
bin new added.bin
rm "$REPO/gone.bin"
commit "binary files added, deleted and changed"
git -C "$REPO" checkout -q -b other main
bin three blob.bin
bin new added.bin
rm "$REPO/gone.bin"
commit "another content under blob.bin"
run main feature
printf '%s\n' "$OUT" > "$SB/feature"
want="added 000000 100644 added.bin
+binary $(blob feature:added.bin)
modified 100644 100644 blob.bin
-binary $(blob main:blob.bin)
+binary $(blob feature:blob.bin)
deleted 100644 000000 gone.bin
-binary $(blob main:gone.bin)"
got=$OUT got_rc=$RC got_err=$ERR
run main other
printf '%s\n' "$OUT" > "$SB/other"
run --compare "$SB/feature" "$SB/other"
label="binary files: header and full blob ids, exit 0; another content is named by --compare, exit 1"
[ "$got_rc" -eq 0 ] && [ "$got" = "$want" ] && [ "$RC" -eq 1 ] && [ "$OUT" = blob.bin ] && pass "$label" \
  || fail "$label" "want rc=0, stdout:" "$want" "got rc=$got_rc, stdout:" "${got:-(nothing)}" "stderr: $got_err" \
    "want --compare rc=1, stdout: blob.bin" "got rc=$RC, stdout: ${OUT:-(nothing)}" "stderr: $ERR"

# 5: a commit git does not know, as head and then as base (Req 7.29): a refusal,
#    exit 2, nothing on stdout, and stderr names that ref.
fresh
printf 'one\n' > "$REPO/file.txt"
commit "the only commit"
run main no-such-head
head_rc=$RC head_out=$OUT head_err=$ERR
run no-such-base main
label="unknown commit as head or base: exit 2, nothing on stdout, stderr names the ref"
[ "$head_rc" -eq 2 ] && [ -z "$head_out" ] && [[ $head_err == *no-such-head* ]] \
  && [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [[ $ERR == *no-such-base* ]] && pass "$label" \
  || fail "$label" "want rc=2, stdout: (nothing), stderr naming the ref" \
    "got for head rc=$head_rc, stdout: ${head_out:-(nothing)}, stderr: $head_err" \
    "got for base rc=$RC, stdout: ${OUT:-(nothing)}, stderr: $ERR"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all pr-change tests passed"
