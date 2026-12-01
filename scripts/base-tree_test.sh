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
run() { # <args...>: base-tree.sh in the repository, or in RUN_DIR when the caller sets it
  OUT=$(cd "${RUN_DIR:-$REPO}" && "$BASETREE" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
tree() { # <dir> -> every file under it, one line '<path>: <content>' each, sorted
  [ -d "$1" ] || { echo "(no directory)"; return; }
  (cd "$1" && find . -type f | LC_ALL=C sort | while read -r f; do printf '%s: %s\n' "${f#./}" "$(cat "$f")"; done)
}
nonempty() { [ -e "$1" ] && [ -n "$(find "$1" -mindepth 1 2>/dev/null | head -1)" ]; } # <dir> -> it exists and holds anything
errors() { grep -c '^::error::base-tree: ' <<<"$ERR"; } # -> how many error lines the run gave
base_and_head() { # a base commit on main with the three paths, a head commit on feature (checked out)
  put image/app/image.yaml "app"; put catalogue-policy.yaml "policy"; put triage/vex/app.json "vex"
  commit "the merge base"
  git -C "$REPO" checkout -q -b feature
  put README.md "head"
  commit "the head"
}
refused() { # <label> [text]: the run just made was refused by name: exit 1, one error line (holding text), nothing on stdout, no file under out-dir
  [ "$RC" -eq 1 ] && pass "$1: exit 1" || fail "$1: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  [ "$(errors)" -eq 1 ] && grep '^::error::base-tree: ' <<<"$ERR" | grep -qF -- "${2:-}" \
    && pass "$1: one ::error::base-tree: line${2:+ naming $2}" \
    || fail "$1: no one ::error::base-tree: line${2:+ naming $2}" "error lines: $(errors)" "stderr: $ERR"
  [ -z "$OUT" ] && pass "$1: nothing on stdout" || fail "$1: something on stdout" "got: $OUT"
  ! nonempty "$OUTDIR" && pass "$1: the out-dir is absent or empty" || fail "$1: a partial tree is left in the out-dir" "got:" "$(find "$OUTDIR" -mindepth 1)"
}
stub() { # <name>: stdin is a stub of that command in $SB/bin; @REAL@ in it is the real command's path
  mkdir -p "$SB/bin"; sed "s|@REAL@|$(command -v "$1")|g" > "$SB/bin/$1"; chmod +x "$SB/bin/$1"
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

# 2: a definition the head deleted is in the base tree: the case the check
#    exists for.
fresh
put image/app/image.yaml "app"
put image/gone/image.yaml "gone"
put catalogue-policy.yaml "policy"
put triage/vex/app.json "vex"
commit "the merge base"
WANT_ID=$(id HEAD)
git -C "$REPO" checkout -q -b feature
git -C "$REPO" rm -rq image/gone
commit "the head deletes a definition"
run main "$OUTDIR"
WANT_TREE=$'catalogue-policy.yaml: policy\nimage/app/image.yaml: app\nimage/gone/image.yaml: gone\ntriage/vex/app.json: vex'
GOT_TREE=$(tree "$OUTDIR")
[ "$RC" -eq 0 ] && [ "$OUT" = "$WANT_ID" ] && [ "$GOT_TREE" = "$WANT_TREE" ] \
  && pass "deleted at the head: the file is in the base tree" \
  || fail "deleted at the head: want exit 0, the id and the deleted file in the base tree" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "got:" "$GOT_TREE"

# 3: a path the merge base does not have is left out and the other two are
#    written (triage/vex/ is the one a real base can lack).
for missing in triage/vex image catalogue-policy.yaml; do
  fresh
  put image/app/image.yaml "app"; put catalogue-policy.yaml "policy"; put triage/vex/app.json "vex"
  rm -r "${REPO:?}/$missing"
  commit "the merge base"
  WANT_ID=$(id HEAD)
  git -C "$REPO" checkout -q -b feature
  put image/app/image.yaml "app at the head"; put catalogue-policy.yaml "policy at the head"; put triage/vex/app.json "vex at the head"
  commit "the head"
  run main "$OUTDIR"
  WANT_TREE=$(printf 'catalogue-policy.yaml: policy\nimage/app/image.yaml: app\ntriage/vex/app.json: vex\n' | grep -v "^$missing")
  GOT_TREE=$(tree "$OUTDIR")
  [ "$RC" -eq 0 ] && [ "$OUT" = "$WANT_ID" ] && [ "$GOT_TREE" = "$WANT_TREE" ] \
    && pass "base without $missing: exit 0, the id, the other two paths" \
    || fail "base without $missing: want exit 0, the id, the other two paths" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "want:" "$WANT_TREE" "got:" "$GOT_TREE"
done

# 4: run from a subdirectory of the checkout it writes the same tree. A
#    relative out-dir is read from the caller's directory. An out-dir that
#    exists and is empty is accepted.
for half in "absolute out-dir" "relative out-dir" "empty out-dir"; do
  fresh; base_and_head
  WANT_ID=$(id main)
  case "$half" in
    "absolute out-dir") RUN_DIR="$REPO/image/app" run main "$OUTDIR" ;;
    "relative out-dir") RUN_DIR="$REPO/image/app" run main ../../../out ;;
    "empty out-dir") mkdir "$OUTDIR"; RUN_DIR="$REPO/image/app" run main "$OUTDIR" ;;
  esac
  WANT_TREE=$'catalogue-policy.yaml: policy\nimage/app/image.yaml: app\ntriage/vex/app.json: vex'
  GOT_TREE=$(tree "$OUTDIR")
  [ "$RC" -eq 0 ] && [ "$OUT" = "$WANT_ID" ] && [ "$GOT_TREE" = "$WANT_TREE" ] \
    && pass "from a subdirectory, $half: exit 0, the id, the same tree" \
    || fail "from a subdirectory, $half: want exit 0, the id, the same tree" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "want:" "$WANT_TREE" "got:" "$GOT_TREE"
done

# 5: the base cannot be found: refused by name.
# (i) an unknown ref
fresh; base_and_head
run no-such-ref "$OUTDIR"
refused "unknown ref" no-such-ref
# (ii) unrelated histories: there is no merge base
fresh; base_and_head
git -C "$REPO" checkout -q --orphan unrelated
commit "another root"
git -C "$REPO" checkout -q feature
run unrelated "$OUTDIR"
refused "unrelated histories" unrelated
# (iii) a shallow clone that does not hold the merge base: both tips are there, their common parent is not
fresh; base_and_head
git -C "$REPO" checkout -q main
put image/app/image.yaml "app at the base's tip"
commit "the base moved on"
git clone -q --depth 1 --no-single-branch --branch feature "file://$REPO" "$SB/shallow"
REPO="$SB/shallow"
[ "$(id origin/main)" != "$(id HEAD)" ] && [ "$(git -C "$REPO" rev-parse --is-shallow-repository)" = true ] \
  && ! git -C "$REPO" merge-base origin/main HEAD >/dev/null \
  && pass "shallow clone: both tips are there, the merge base is not" || fail "shallow clone: the sandbox is not the one the case needs"
run origin/main "$OUTDIR"
refused "shallow clone" origin/main

# 6: a merge base that holds none of the three paths is no base to compare
#    with: refused by name, never an empty tree with exit 0.
fresh
put README.md "readme"
commit "the merge base"
git -C "$REPO" checkout -q -b feature
put image/app/image.yaml "app"
commit "the head"
run main "$OUTDIR"
refused "none of the three paths"

# 7: the archive fails part way: refused by name, and what was extracted
#    before the failure is gone. A git that prints a whole archive and then
#    fails, a git that prints half of one, a tar that extracts and then fails;
#    each with an absent and with an empty out-dir.
for half in "git fails at the end" "git fails half way" "tar fails"; do
  for before in absent empty; do
    fresh; base_and_head
    [ "$before" = absent ] || mkdir "$OUTDIR"
    case "$half" in
      "git fails at the end") stub git <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do [ "$a" != archive ] || { "@REAL@" "$@"; echo "fatal: stubbed archive failure" >&2; exit 128; }; done
exec "@REAL@" "$@"
STUB
      ;;
      "git fails half way") stub git <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do [ "$a" != archive ] || { "@REAL@" "$@" | head -c 2560; echo "fatal: stubbed archive failure" >&2; exit 128; }; done
exec "@REAL@" "$@"
STUB
      ;;
      "tar fails") stub tar <<'STUB'
#!/usr/bin/env bash
"@REAL@" "$@"
echo "tar: stubbed extraction failure" >&2
exit 2
STUB
      ;;
    esac
    PATH="$SB/bin:$PATH" run main "$OUTDIR"
    refused "$half, $before out-dir"
  done
done

# 8: an out-dir that holds something, or is a file, is not written to: exit 2,
#    one error line naming it, nothing on stdout, the out-dir as it was.
for half in "non-empty out-dir" "out-dir with a hidden file only" "out-dir is a file"; do
  fresh; base_and_head
  case "$half" in
    "non-empty out-dir") mkdir -p "$OUTDIR/image/app"; echo mine > "$OUTDIR/image/app/image.yaml" ;;
    "out-dir with a hidden file only") mkdir "$OUTDIR"; echo mine > "$OUTDIR/.mine" ;;
    "out-dir is a file") echo mine > "$OUTDIR" ;;
  esac
  cp -a "$OUTDIR" "$SB/before"
  run main "$OUTDIR"
  [ "$RC" -eq 2 ] && [ "$(errors)" -eq 1 ] && grep '^::error::base-tree: ' <<<"$ERR" | grep -qF -- "$OUTDIR" && [ -z "$OUT" ] \
    && pass "$half: exit 2, one ::error::base-tree: line naming it, nothing on stdout" \
    || fail "$half: want exit 2, one ::error::base-tree: line naming $OUTDIR, nothing on stdout" "rc=$RC" "stdout: $OUT" "stderr: $ERR"
  DIFF=$(diff -r "$SB/before" "$OUTDIR" 2>&1) && pass "$half: the out-dir is untouched" || fail "$half: the out-dir changed" "$DIFF"
done

# 9: any other number of arguments than two: exit 2 with the usage line,
#    nothing on stdout, nothing written.
for half in "no argument" "one argument" "three arguments"; do
  fresh; base_and_head
  case "$half" in
    "no argument") run ;;
    "one argument") run main ;;
    "three arguments") run main "$OUTDIR" "$SB/other" ;;
  esac
  [ "$RC" -eq 2 ] && [ "$ERR" = "usage: base-tree.sh <base-ref> <out-dir>" ] && [ -z "$OUT" ] && [ ! -e "$OUTDIR" ] && [ ! -e "$SB/other" ] \
    && pass "$half: exit 2 with the usage line, nothing written" \
    || fail "$half: want exit 2, the usage line on stderr, empty stdout, nothing written" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "out-dir:" "$(tree "$OUTDIR")"
done

echo
if [ "$FAILURES" -eq 0 ]; then echo "all base-tree tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
