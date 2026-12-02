#!/usr/bin/env bash
# Tests for scripts/base-tree.sh: the one extraction of a pull request's base
# that the checks comparing against it share (finding F8). Inside a git
# checkout it resolves the merge base of <base-ref> and HEAD, writes image/,
# catalogue-policy.yaml, triage/vex/ and chart/ of that commit under
# <out-dir>, and prints the commit id. chart/ is there for lint-compat.sh,
# which compares the compat decisions in chart/*/chart.yaml with the base
# (cluster 3.11, findings F17 and F20).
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
run() { # <args...>: base-tree.sh in the repository, or in RUN_DIR when the caller sets it; FSIZE, when set, is the largest file it may write, in KiB
  OUT=$(cd "${RUN_DIR:-$REPO}" && { [ -z "${FSIZE:-}" ] || ulimit -c 0 -f "$FSIZE"; } && "$BASETREE" "$@" 2>"$SB/stderr"); RC=$?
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

blobs() { # <commit> -> every file of the four paths in it, NUL-terminated '<blob id> <path>', sorted
  git -C "$REPO" ls-tree -r -z "$1" image catalogue-policy.yaml triage/vex chart | sed -zE 's/^[0-7]+ [a-z]+ ([0-9a-f]+)\t/\1 /' | LC_ALL=C sort -z
}
written() { # -> every file or link under the out-dir, NUL-terminated '<blob id of its bytes> <path>', sorted
  [ -d "$OUTDIR" ] || return 0
  find "$OUTDIR" -mindepth 1 ! -type d -printf '%P\0' \
    | while IFS= read -r -d '' f; do printf '%s %s\0' "$(git -C "$REPO" hash-object --no-filters --stdin < "$OUTDIR/$f")" "$f"; done | LC_ALL=C sort -z
}
exact() { # <label> <commit>: the run just made gave exit 0, the commit's id, and the four paths byte for byte, nothing beside them
  blobs "$2" > "$SB/want"; written > "$SB/got"
  [ -s "$SB/want" ] && [ "$RC" -eq 0 ] && [ "$OUT" = "$(id "$2")" ] && cmp -s "$SB/want" "$SB/got" \
    && pass "$1: exit 0, the id, every blob byte for byte" \
    || fail "$1: want exit 0, the id, every blob of $2 byte for byte" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "want:" "$(tr '\0' '\n' < "$SB/want")" "got:" "$(tr '\0' '\n' < "$SB/got")"
}

# 1: the base branch moved on after the pull request branched off, and the
#    head changed the same files: the base tree is the merge base's, not the
#    base branch's tip and not the head's. Exit 0, the merge base's id alone
#    on stdout, and the four paths under <out-dir> with the merge base's
#    content, nothing beside them (README.md and triage/LOG.md stay out).
fresh
put README.md "readme"
put image/app/image.yaml "app at the merge base"
put catalogue-policy.yaml "policy at the merge base"
put triage/vex/app.json "vex at the merge base"
put chart/app/chart.yaml "chart at the merge base"
put triage/LOG.md "log"
commit "the merge base"
WANT_ID=$(id HEAD)
git -C "$REPO" checkout -q -b feature
put image/app/image.yaml "app at the head"
put catalogue-policy.yaml "policy at the head"
put triage/vex/app.json "vex at the head"
put chart/app/chart.yaml "chart at the head"
commit "the head"
git -C "$REPO" checkout -q main
put image/app/image.yaml "app at the base's tip"
put image/later/image.yaml "added on the base later"
put catalogue-policy.yaml "policy at the base's tip"
put triage/vex/app.json "vex at the base's tip"
put chart/app/chart.yaml "chart at the base's tip"
commit "the base moved on"
git -C "$REPO" checkout -q feature
run main "$OUTDIR"
WANT_TREE=$'catalogue-policy.yaml: policy at the merge base\nchart/app/chart.yaml: chart at the merge base\nimage/app/image.yaml: app at the merge base\ntriage/vex/app.json: vex at the merge base'
GOT_TREE=$(tree "$OUTDIR")
[ "$RC" -eq 0 ] && pass "base moved on: exit 0" || fail "base moved on: rc=$RC, want 0" "stderr: $ERR"
[ "$OUT" = "$WANT_ID" ] && pass "base moved on: stdout is the merge base's commit id" \
  || fail "base moved on: stdout is not the merge base's commit id" "want: $WANT_ID" "got: $OUT" "stderr: $ERR"
[ "$GOT_TREE" = "$WANT_TREE" ] && pass "base moved on: the four paths hold the merge base's content, nothing beside them" \
  || fail "base moved on: the out-dir does not hold the merge base's four paths" "want:" "$WANT_TREE" "got:" "$GOT_TREE" "stderr: $ERR"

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

# 3: a path the merge base does not have is left out and the other three are
#    written (triage/vex/ and chart/ are the ones a real base can lack).
for missing in triage/vex image catalogue-policy.yaml chart; do
  fresh
  put image/app/image.yaml "app"; put catalogue-policy.yaml "policy"; put triage/vex/app.json "vex"; put chart/app/chart.yaml "chart"
  rm -r "${REPO:?}/$missing"
  commit "the merge base"
  WANT_ID=$(id HEAD)
  git -C "$REPO" checkout -q -b feature
  put image/app/image.yaml "app at the head"; put catalogue-policy.yaml "policy at the head"; put triage/vex/app.json "vex at the head"; put chart/app/chart.yaml "chart at the head"
  commit "the head"
  run main "$OUTDIR"
  WANT_TREE=$(printf 'catalogue-policy.yaml: policy\nchart/app/chart.yaml: chart\nimage/app/image.yaml: app\ntriage/vex/app.json: vex\n' | grep -v "^$missing")
  GOT_TREE=$(tree "$OUTDIR")
  [ "$RC" -eq 0 ] && [ "$OUT" = "$WANT_ID" ] && [ "$GOT_TREE" = "$WANT_TREE" ] \
    && pass "base without $missing: exit 0, the id, the other three paths" \
    || fail "base without $missing: want exit 0, the id, the other three paths" "rc=$RC" "stdout: $OUT" "stderr: $ERR" "want:" "$WANT_TREE" "got:" "$GOT_TREE"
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

# 6: a merge base that holds none of the four paths is no base to compare
#    with: refused by name, never an empty tree with exit 0. One that holds
#    chart/ alone is a base: chart/ is written, exit 0.
fresh
put README.md "readme"
commit "the merge base"
git -C "$REPO" checkout -q -b feature
put image/app/image.yaml "app"
commit "the head"
run main "$OUTDIR"
refused "none of the four paths"
fresh
put README.md "readme"; put chart/app/chart.yaml "chart"
commit "the merge base"
git -C "$REPO" checkout -q -b feature
put image/app/image.yaml "app"
commit "the head"
run main "$OUTDIR"
exact "chart/ alone in the merge base" main

# 7: the extraction fails part way: refused by name, and what was extracted
#    before the failure is gone. A git that gives everything and then fails, a
#    git that gives half and fails, and a file that cannot be written whole (a
#    file size limit of 1 KiB, whatever command writes); each with an absent
#    and with an empty out-dir. The git that fails is the one that reads the
#    contents out: archive, cat-file or checkout-index. An out-dir that was
#    there before stays, one the run created goes.
for half in "git fails at the end" "git fails half way" "a write fails"; do
  for before in absent empty; do
    fresh; base_and_head
    [ "$before" = absent ] || mkdir "$OUTDIR"
    LIMIT=
    case "$half" in
      "git fails at the end") stub git <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in archive|cat-file|checkout-index) "@REAL@" "$@"; echo "fatal: stubbed read failure" >&2; exit 128 ;; esac; done
exec "@REAL@" "$@"
STUB
      ;;
      "git fails half way") stub git <<'STUB'
#!/usr/bin/env bash
for a in "$@"; do
  case "$a" in archive|cat-file|checkout-index)
    all=$(mktemp -p "$HALF_SB"); "@REAL@" "$@" > "$all"
    head -c $(( $(stat -c %s "$all") / 2 )) "$all"
    [ "$a" != checkout-index ] || rm -rf "$HALF_SB/out/image"
    echo "fatal: stubbed read failure" >&2; exit 128 ;;
  esac
done
exec "@REAL@" "$@"
STUB
      ;;
      "a write fails")
        git -C "$REPO" checkout -q main
        put triage/vex/app.json "$(printf '%4000s' vex)"
        commit "a vex file over the limit"
        git -C "$REPO" checkout -q feature; git -C "$REPO" merge -q -m "the base merged" main
        LIMIT=1 ;;
    esac
    HALF_SB="$SB" FSIZE="$LIMIT" PATH="$SB/bin:$PATH" run main "$OUTDIR"
    refused "$half, $before out-dir"
    if [ "$before" = empty ]; then
      [ -d "$OUTDIR" ] && pass "$half: the empty out-dir that was there still exists" || fail "$half: the empty out-dir that was there is gone"
    else
      [ ! -e "$OUTDIR" ] && pass "$half: the out-dir the run created is gone" || fail "$half: the out-dir the run created is left"
    fi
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

# 10: the base tree is what the commit holds, byte for byte: no git attribute
#     and no line-end setting changes or drops a file, wherever it is set (in
#     the merge base, inside image/, in the head's work tree, in the clone's
#     own info/attributes, in core.attributesFile).
attributes() { # <where>: stdin is the attribute file there; main's is committed, the head branches off after it
  case "$1" in
    "the merge base") cat > "$REPO/.gitattributes"; git -C "$REPO" add .gitattributes; git -C "$REPO" commit -q -m "attributes" ;;
    "image/") cat > "$REPO/image/.gitattributes"; git -C "$REPO" add image/.gitattributes; git -C "$REPO" commit -q -m "attributes" ;;
  esac
  git -C "$REPO" checkout -q -b feature
  git -C "$REPO" commit -q --allow-empty -m "the head"
  case "$1" in
    "the head's work tree") cat > "$REPO/.gitattributes" ;;
    "info/attributes") mkdir -p "$REPO/.git/info"; cat > "$REPO/.git/info/attributes" ;;
    "core.attributesFile") cat > "$SB/attributes"; git -C "$REPO" config core.attributesFile "$SB/attributes" ;;
  esac
}
for where in "the merge base" "image/" "the head's work tree" "info/attributes" "core.attributesFile"; do
  for what in export-ignore export-subst "text eol=crlf" filter=loud ident working-tree-encoding=UTF-16; do
    fresh
    put image/app/image.yaml $'app\n$Format:%H$\n$Id$'; put image/gone/image.yaml "app"
    put catalogue-policy.yaml "app policy"; put triage/vex/app.json "app vex"
    commit "the merge base"
    git -C "$REPO" config filter.loud.smudge "sed s/app/smudged/"
    attributes "$where" <<< "*.yaml $what" 2> "$SB/attributes.err" # git remarks that the files are no UTF-16
    run main "$OUTDIR"
    exact "$what in $where" main
  done
done
# a directory pattern drops a whole definition from an archive
fresh
put image/app/image.yaml "app"; put image/gone/image.yaml "gone"
commit "the merge base"
attributes "the merge base" <<< "image/gone export-ignore"
run main "$OUTDIR"
exact "export-ignore on a definition directory" main
# the line-end settings of the clone
for setting in core.autocrlf=true core.eol=crlf; do
  fresh; put .gitattributes "* text=auto"; base_and_head
  git -C "$REPO" config "${setting%=*}" "${setting#*=}"
  run main "$OUTDIR"
  exact "$setting" main
done
# names and contents that a line-wise or text-wise reading breaks
fresh
put image/app/image.yaml "app"
mkdir -p "$REPO/image/a b"
for name in 'a b/image.yaml' $'\303\274.yaml' '-n.yaml' 'back\slash.yaml' $'new\nline.yaml' 'quo"te.yaml'; do printf 'app %s\n' "$name" > "$REPO/image/$name"; done
printf 'no line end' > "$REPO/image/app/no-line-end"
: > "$REPO/image/app/empty"
printf 'crlf\r\nand lf\n\n\n' > "$REPO/image/app/line-ends"
printf 'nul\0 and \377' > "$REPO/image/app/binary"
commit "the merge base"
attributes none < /dev/null
run main "$OUTDIR"
exact "odd names and contents" main

# 11: a symlink or a submodule under the four paths in the merge base has no
#     content there to extract: refused by the name of its path, wherever it
#     points; one of the four paths may itself be it.
for path in image/app image/app/image.yaml image catalogue-policy.yaml triage/vex triage/vex/app.json chart chart/app chart/app/chart.yaml; do
  for kind in "symlink out of the paths" "symlink within the paths" "dangling symlink" submodule; do
    fresh
    put image/kept/image.yaml "kept"; put catalogue-policy.yaml "policy"; put triage/vex/kept.json "vex"; put chart/kept/chart.yaml "chart"
    put elsewhere/image.yaml "elsewhere"
    rm -rf "$REPO/${path:?}"; mkdir -p "$(dirname "$REPO/$path")"
    up=$(dirname "$path" | sed 's|^\.$||; s|[^/][^/]*|..|g')
    case "$kind" in
      "symlink out of the paths") ln -s "${up:+$up/}elsewhere" "$REPO/$path" ;;
      "symlink within the paths") ln -s "${up:+$up/}image/kept" "$REPO/$path" ;;
      "dangling symlink") ln -s nowhere "$REPO/$path" ;;
    esac
    git -C "$REPO" add -A
    [ "$kind" != submodule ] || git -C "$REPO" update-index --add --cacheinfo "160000,$(git -C "$REPO" hash-object elsewhere/image.yaml),$path"
    git -C "$REPO" commit -q -m "the merge base"
    MODE=$(git -C "$REPO" ls-tree HEAD "$path" | cut -d' ' -f1)
    case "$kind:$MODE" in submodule:160000|*symlink*:120000) ;; *) fail "$kind at $path: the sandbox is not the one the case needs" "mode: $MODE" ;; esac
    git -C "$REPO" commit -q --allow-empty -m "the head" && git -C "$REPO" branch -q -f feature HEAD && git -C "$REPO" reset -q --soft HEAD~1 && git -C "$REPO" symbolic-ref HEAD refs/heads/feature
    run main "$OUTDIR"
    refused "$kind at $path" "$path"
  done
done
# a symlink outside the four paths, or one only the head has, is none of the base's
fresh
put image/app/image.yaml "app"; put triage/LOG.md "log"
ln -s image/app/image.yaml "$REPO/README.md"; ln -s LOG.md "$REPO/triage/latest"
commit "the merge base"
git -C "$REPO" checkout -q -b feature
ln -s app "$REPO/image/alias"
commit "the head adds a symlink"
run main "$OUTDIR"
exact "symlinks outside the paths and at the head only" main

# 12: the checkout is only read: its index, its work tree and everything in
#     .git are the same bytes after a run, with staged, unstaged and untracked
#     changes in it; after a success and after a refusal.
for half in success refusal; do
  fresh
  put image/app/image.yaml "app"; put catalogue-policy.yaml "policy"; put triage/vex/app.json "vex"
  [ "$half" = success ] || ln -s app "$REPO/image/alias"
  commit "the merge base"
  git -C "$REPO" checkout -q -b feature
  git -C "$REPO" rm -q triage/vex/app.json
  commit "the head"
  put catalogue-policy.yaml "staged"; git -C "$REPO" add catalogue-policy.yaml
  put image/app/image.yaml "unstaged"; put image/new/image.yaml "untracked"
  cp -a "$REPO" "$SB/before"
  run main "$OUTDIR"
  if [ "$half" = success ]; then exact "dirty checkout" main; else refused "dirty checkout" image/alias; fi
  DIFF=$(diff -r --no-dereference "$SB/before" "$REPO" 2>&1) && pass "$half: the index and the work tree are untouched" || fail "$half: the checkout changed" "$DIFF"
done

# 13: an out-dir that is a dangling symlink, or a symlink to a directory that
#     holds something, is not written to or through: exit 2, as in case 8.
for half in "dangling symlink as out-dir" "out-dir is a symlink to a non-empty directory"; do
  fresh; base_and_head
  ln -s target "$OUTDIR"
  [ "$half" = "dangling symlink as out-dir" ] || { mkdir "$SB/target"; echo mine > "$SB/target/mine"; }
  WANT_TREE=$(tree "$SB/target")
  run main "$OUTDIR"
  [ "$RC" -eq 2 ] && [ "$(errors)" -eq 1 ] && grep '^::error::base-tree: ' <<<"$ERR" | grep -qF -- "$OUTDIR" && [ -z "$OUT" ] \
    && pass "$half: exit 2, one ::error::base-tree: line naming it, nothing on stdout" \
    || fail "$half: want exit 2, one ::error::base-tree: line naming $OUTDIR, nothing on stdout" "rc=$RC" "stdout: $OUT" "stderr: $ERR"
  [ "$(readlink "$OUTDIR")" = target ] && [ "$(tree "$SB/target")" = "$WANT_TREE" ] \
    && pass "$half: the link and its target are untouched" || fail "$half: the link or its target changed" "got:" "$(tree "$SB/target")"
done

# 14: a base-ref that begins with a dash is a ref that does not exist, not an
#     option of git's: each of these options with HEAD alone would print HEAD.
for option in --octopus --independent; do
  fresh; base_and_head
  [ "$(git -C "$REPO" merge-base "$option" HEAD)" = "$(id HEAD)" ] || fail "base-ref $option: git does not take it as the case needs"
  run "$option" "$OUTDIR"
  refused "base-ref $option" "$option"
done

# 15: triage itself is a symlink or a submodule in the merge base: what is at
#     triage/vex is then not in the commit's own tree, and the base's VEX files
#     would be left out as if there were none. Refused by the name triage. A
#     plain triage directory without vex in it is a base without VEX files.
for kind in "symlink to a directory with vex" "dangling symlink" submodule "plain directory without vex"; do
  fresh
  put image/app/image.yaml "app"; put catalogue-policy.yaml "policy"; put elsewhere/vex/app.json "vex"
  case "$kind" in
    "symlink to a directory with vex") ln -s elsewhere "$REPO/triage" ;;
    "dangling symlink") ln -s nowhere "$REPO/triage" ;;
    "plain directory without vex") put triage/LOG.md "log" ;;
  esac
  git -C "$REPO" add -A
  [ "$kind" != submodule ] || git -C "$REPO" update-index --add --cacheinfo "160000,$(git -C "$REPO" hash-object elsewhere/vex/app.json),triage"
  git -C "$REPO" commit -q -m "the merge base"
  MODE=$(git -C "$REPO" ls-tree HEAD triage | cut -d' ' -f1)
  case "$kind:$MODE" in submodule:160000|*symlink*:120000|plain*:040000) ;; *) fail "$kind at triage: the sandbox is not the one the case needs" "mode: $MODE" ;; esac
  git -C "$REPO" checkout -q -b feature
  git -C "$REPO" commit -q --allow-empty -m "the head"
  run main "$OUTDIR"
  # quoted as case 11's message quotes a path, so that 'triage/vex' does not pass for it
  case "$kind" in plain*) exact "$kind at triage" main ;; *) refused "$kind at triage" "'triage'" ;; esac
done

echo
if [ "$FAILURES" -eq 0 ]; then echo "all base-tree tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
