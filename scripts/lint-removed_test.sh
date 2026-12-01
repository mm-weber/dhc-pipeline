#!/usr/bin/env bash
# Tests for scripts/lint-removed.sh <base-root> [root]: a published pair
# (definition directory, the repository its image: line names) that leaves the
# tree needs an entry in the removed list of catalogue-policy.yaml (finding
# F8). The daily checks build their repository list from the tree, so a pair
# that leaves without an entry leaves its old repository unscanned and
# unreported. The base-root holds image/ and catalogue-policy.yaml as the pull
# request's base has them; root is the head. Both are built in a sandbox here.
#   V1 a pair of the base the head neither publishes nor lists as removed;
#   V2 an entry of the base's removed list that the head's list lost, unless
#      the head publishes that pair again;
#   V3 an entry of the head's removed list whose pair the head publishes.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-removed.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

REPOS=ghcr.io/acme/imgs
def() { # <tree> <directory> <image: value, verbatim>
  mkdir -p "$SB/$1/image/$2"
  printf 'name: %s\nimage: %s\ntags:\n  - "1"\n' "$2" "$3" > "$SB/$1/image/$2/image.yaml"
}
policy() { # <tree> [<definition>=<repository>...] -> its policy, one removed entry per pair; no section without one
  local f="$SB/$1/catalogue-policy.yaml" p; shift
  printf 'active_set:\n  - app\n' > "$f"
  [ $# -eq 0 ] && return 0
  echo 'removed:' >> "$f"
  for p in "$@"; do
    printf '  - definition: %s\n    repository: %s\n    date: 2026-11-24\n    reason: withdrawn\n' "${p%%=*}" "${p#*=}" >> "$f"
  done
}
fresh() { # base and head alike: two sole publishers, and a runtime and its variant in one repository
  SB=$(mktemp -d)
  local t
  for t in base head; do
    def "$t" app "$REPOS/app"
    def "$t" db "$REPOS/db"
    def "$t" valkey "$REPOS/valkey"
    def "$t" valkey-compat "$REPOS/valkey"
    policy "$t"
  done
}
run() { OUT=$("$LINT" "$SB/base" "$SB/head" 2>&1); RC=$?; }
passes() { # label; exit 0 and one summary line that is no error
  run
  [ "$RC" -eq 0 ] && [ -n "$OUT" ] && [ "$(wc -l <<<"$OUT")" -eq 1 ] && ! grep -q '::error' <<<"$OUT" && pass "$1" \
    || fail "$1" "want: exit 0 and one summary line" "exit=$RC" "got: $OUT"
}
refused() { # label, <definition>=<repository>...; exit 1 and exactly one error line per pair, naming both
  local label="$1" p d r lines; shift
  run
  lines=$(grep '^::error file=catalogue-policy.yaml::lint-removed: ' <<<"$OUT")
  if [ "$RC" -ne 1 ]; then fail "$label" "exit=$RC, want 1" "got: $OUT"; return; fi
  if [ "$(grep -c . <<<"$lines")" -ne $# ] || [ "$(grep -c '::error' <<<"$OUT")" -ne $# ]; then
    fail "$label" "want: $# line(s) '::error file=catalogue-policy.yaml::lint-removed: ...' and no other ::error" "got: $OUT"; return
  fi
  # A name counts only as a whole word: db is not named by database, nor a
  # definition by a repository whose last segment it equals.
  for p in "$@"; do
    d="${p%%=*}"; d="${d//./\\.}"; r="${p#*=}"; r="${r//./\\.}"
    if ! grep -E "(^|[^A-Za-z0-9._/-])(image/)?$d([^A-Za-z0-9_-]|$)" <<<"$lines" \
         | grep -qE "(^|[^A-Za-z0-9._/-])$r([^A-Za-z0-9_/-]|$)"; then
      fail "$label" "want: one line naming definition ${p%%=*} and repository ${p#*=}" "got: $OUT"; return
    fi
  done
  pass "$label"
}

# 1: an unchanged tree passes, and so does one that only gained a definition.
#    Both image: lines are read by definition-lib.sh's published_repository,
#    so the same repository spelled with quotes and a comment is unchanged.
fresh; passes "unchanged tree"
fresh; def head extra "$REPOS/extra"; passes "a definition added"
fresh; def base db "\"$REPOS/db\" # the database"; passes "the same repository spelled with quotes and a comment"

# 2: V1, the directory of a repository's sole publisher is deleted. The entry
#    is for the pair: another repository, or another definition, is not it.
fresh; rm -r "$SB/head/image/db"
refused "V1 sole publisher deleted, no entry" "db=$REPOS/db"
policy head "db=$REPOS/db"; passes "V1 sole publisher deleted, its entry"
policy head "db=$REPOS/other"; refused "V1 sole publisher deleted, an entry for another repository" "db=$REPOS/db"
policy head "other=$REPOS/db"; refused "V1 sole publisher deleted, an entry for another definition" "db=$REPOS/db"

# 3: V1, valkey-compat is deleted and valkey still publishes the repository:
#    the repository is still in the tree, the pair is not.
fresh; rm -r "$SB/head/image/valkey-compat"
refused "V1 valkey-compat deleted beside valkey, no entry" "valkey-compat=$REPOS/valkey"
policy head "valkey-compat=$REPOS/valkey"; passes "V1 valkey-compat deleted beside valkey, its entry"
policy head "valkey-compat=$REPOS/other"
refused "V1 valkey-compat deleted beside valkey, an entry for another repository" "valkey-compat=$REPOS/valkey"

# 4: V1, the directory is renamed and publishes the same repository.
fresh; mv "$SB/head/image/db" "$SB/head/image/database"
refused "V1 directory renamed, no entry" "db=$REPOS/db"
policy head "db=$REPOS/db"; passes "V1 directory renamed, its entry"
policy head "db=$REPOS/other"; refused "V1 directory renamed, an entry for another repository" "db=$REPOS/db"

# 5: V1, the directory stays and its image: line names another repository.
#    The line names the repository that left.
fresh; def head db "$REPOS/db-next"
refused "V1 image: line changed, no entry" "db=$REPOS/db"
policy head "db=$REPOS/db"; passes "V1 image: line changed, its entry"
policy head "db=$REPOS/other"; refused "V1 image: line changed, an entry for another repository" "db=$REPOS/db"

# 6: each violation is its own line: two pairs leave, two lines.
fresh; rm -r "$SB/head/image/db"; def head app "$REPOS/app-next"
refused "two pairs left, one line each" "db=$REPOS/db" "app=$REPOS/app"
policy head "db=$REPOS/db"; refused "two pairs left, one entry: the other pair's line alone" "app=$REPOS/app"

# 7: V2, an entry of the base's removed list stays in the head's, unless the
#    head publishes that pair again.
fresh; policy base "old=$REPOS/old" "older=$REPOS/older"; policy head "old=$REPOS/old" "older=$REPOS/older"
passes "V2 both entries kept"
policy head "older=$REPOS/older"; refused "V2 one entry dropped" "old=$REPOS/old"
policy head; refused "V2 the section dropped" "old=$REPOS/old" "older=$REPOS/older"
policy head "older=$REPOS/older" "old=$REPOS/elsewhere"
refused "V2 an entry rewritten to another repository" "old=$REPOS/old"
policy head "older=$REPOS/older"; def head old "$REPOS/old"; passes "V2 entry dropped, the pair published again"
def head old "$REPOS/elsewhere"; refused "V2 entry dropped, the directory publishes another repository" "old=$REPOS/old"

# 8: V3, an entry whose pair the head publishes is refused, new or kept.
fresh; policy head "db=$REPOS/db"; refused "V3 an entry for a pair still published" "db=$REPOS/db"
fresh; policy base "old=$REPOS/old"; policy head "old=$REPOS/old"; def head old "$REPOS/old"
refused "V3 an entry kept for a pair published again" "old=$REPOS/old"

# 9: nothing to compare against is exit 2 by name, never a pass: no base-root
#    argument, a base-root that does not exist, a base-root without image/.
fresh
OUT=$("$LINT" 2>&1); RC=$?
[ "$RC" -eq 2 ] && grep 'lint-removed' <<<"$OUT" | grep -q 'base-root' && pass "no base-root argument: exit 2 by name" \
  || fail "no base-root argument: exit 2 by name" "want: exit 2 and a line of lint-removed naming base-root" "exit=$RC" "got: $OUT"
for GONE in base base/image; do
  fresh; rm -r "$SB/$GONE"; run
  [ "$RC" -eq 2 ] && grep '^::error.*lint-removed' <<<"$OUT" | grep -qF "$SB/base" && pass "no $GONE: exit 2 by name" \
    || fail "no $GONE: exit 2 by name" "want: exit 2 and an ::error line of lint-removed naming $SB/base" "exit=$RC" "got: $OUT"
done

# 10: a malformed removed section in the head is the reader's refusal
#     (definition-lib.sh, removed_pairs), shown; exit 1 on a tree that is
#     otherwise unchanged.
fresh
printf 'active_set:\n  - app\nremoved:\n  - definition: old\n    repository: %s/old\n    date: 2026-11-24\n' "$REPOS" > "$SB/head/catalogue-policy.yaml"
# shellcheck source=scripts/definition-lib.sh
REFUSAL=$(. "$HERE/definition-lib.sh"; removed_pairs "$SB/head" 2>&1)
REFUSAL="${REFUSAL##*removed_pairs: }"
run
[ "$RC" -eq 1 ] && [ -n "$REFUSAL" ] && grep '^::error' <<<"$OUT" | grep -qF -- "$REFUSAL" && pass "malformed removed section: exit 1, its refusal shown" \
  || fail "malformed removed section: exit 1, its refusal shown" "want: exit 1 and an ::error line holding: $REFUSAL" "exit=$RC" "got: $OUT"

# 11: a base that cannot be compared against is exit 2 by name, never a pass:
#     no catalogue-policy.yaml, a removed list the reader refuses (an entry
#     without a reason; a second section, which hides the first one's entry
#     from V2), an image/ that publishes no pair. In the head, a definition
#     whose image.yaml has no image: line publishes no pair, so the base's pair
#     left (V1).
for BROKEN in "no policy" "an entry without a reason" "two removed sections" "image/ empty" "no image: line anywhere"; do
  fresh
  case "$BROKEN" in
    "no policy") rm "$SB/base/catalogue-policy.yaml" ;;
    "an entry without a reason") policy base "old=$REPOS/old"; sed -i '/reason:/d' "$SB/base/catalogue-policy.yaml" ;;
    "two removed sections") policy base "old=$REPOS/old"; echo 'removed: []' >> "$SB/base/catalogue-policy.yaml" ;;
    "image/ empty") rm -r "$SB"/base/image/* ;;
    "no image: line anywhere") sed -i '/^image:/d' "$SB"/base/image/*/image.yaml ;;
  esac
  run
  [ "$RC" -eq 2 ] && grep '^::error.*lint-removed' <<<"$OUT" | grep -qF "$SB/base" && pass "unusable base, $BROKEN: exit 2 by name" \
    || fail "unusable base, $BROKEN: exit 2 by name" "want: exit 2 and an ::error line of lint-removed naming $SB/base" "exit=$RC" "got: $OUT"
done
fresh; sed -i '/^image:/d' "$SB/head/image/db/image.yaml"
refused "V1 image: line dropped, no entry" "db=$REPOS/db"
policy head "db=$REPOS/db"; passes "V1 image: line dropped, its entry"

# 12: an image.yaml that cannot be read is never a pair that is not there:
#     exit 2, one ::error line naming the file, no verdict on the tree. In the
#     base a skipped pair is one the head may lose; in the head a skipped pair
#     is a false V1, and a new one (zz) hides a V3. A failed read is also
#     simulated by an awk stub that fails on that file alone, for a run as root
#     reads a file of mode 000.
unreadable() { # label, the file relative to the sandbox; exit 2 and one error line naming it
  run
  [ "$RC" -eq 2 ] && [ "$(grep -c '::error' <<<"$OUT")" -eq 1 ] && grep '^::error.*lint-removed' <<<"$OUT" | grep -qF "$SB/$2" \
    && ! grep -qE 'violation|published pair' <<<"$OUT" && pass "$1" \
    || fail "$1" "want: exit 2 and one ::error line of lint-removed naming $SB/$2, no verdict" "exit=$RC" "got: $OUT"
}
for T in base/image/db head/image/db head/image/zz; do
  Y="$T/image.yaml"
  fresh; mkdir -p "$SB/$T"; rm -f "$SB/$Y"; ln -s nowhere.yaml "$SB/$Y"; unreadable "a dangling symlink, $Y: exit 2 by name" "$Y"
  fresh; rm -f "$SB/$Y"; mkdir -p "$SB/$Y"; unreadable "a directory named image.yaml, $Y: exit 2 by name" "$Y"
  if [ "$(id -u)" -ne 0 ]; then
    fresh; def "${T%%/*}" "${T##*/}" "$REPOS/${T##*/}"; chmod 000 "$SB/$Y"; unreadable "mode 000, $Y: exit 2 by name" "$Y"
  fi
  fresh; def "${T%%/*}" "${T##*/}" "$REPOS/${T##*/}"; mkdir "$SB/bin"
  # shellcheck disable=SC2016  # the stub expands them
  printf '#!/usr/bin/env bash\nfor a in "$@"; do [ "$a" = "$STUB_UNREADABLE" ] && { echo "awk: cannot read $a" >&2; exit 2; }; done\nexec %s "$@"\n' "$(command -v awk)" > "$SB/bin/awk"
  chmod +x "$SB/bin/awk"
  OLDPATH="$PATH"; export STUB_UNREADABLE="$SB/$Y"; PATH="$SB/bin:$PATH"
  unreadable "a failing read, $Y: exit 2 by name" "$Y"
  PATH="$OLDPATH"; unset STUB_UNREADABLE
done

# 13: a pair is compared as text, not as a pattern: an entry that differs from
#     the pair only where the pair has a dot is another pair, for V1, V2 and V3.
fresh; def base db "$REPOS/db.next"; rm -r "$SB/head/image/db"; policy head "db=$REPOS/db-next"
refused "V1 an entry that differs only at a dot" "db=$REPOS/db.next"
fresh; policy base "old=$REPOS/old.next"; policy head "old=$REPOS/old-next"
refused "V2 an entry that differs only at a dot" "old=$REPOS/old.next"
fresh; def base db "$REPOS/db.next"; def head db "$REPOS/db-next"; policy head "db=$REPOS/db.next"
passes "V3 an entry that differs from the published pair only at a dot"

# 14: one violation of each rule at once: exit 1, one line each.
fresh; rm -r "$SB/head/image/db"; policy base "old=$REPOS/old"; policy head "app=$REPOS/app"
refused "V1, V2 and V3 at once, one line each" "db=$REPOS/db" "old=$REPOS/old" "app=$REPOS/app"

# 15: the command line: a third argument is a usage error, and root is the
#     repository the script lies in by default, whatever the current directory.
fresh; OUT=$("$LINT" "$SB/base" "$SB/head" "$SB/head" 2>&1); RC=$?
[ "$RC" -eq 2 ] && grep '^::error.*lint-removed' <<<"$OUT" | grep -q 'base-root' && pass "three arguments: exit 2 by name" \
  || fail "three arguments: exit 2 by name" "want: exit 2 and an ::error line of lint-removed naming base-root" "exit=$RC" "got: $OUT"
own_root() { mkdir "$SB/head/scripts"; cp "$HERE/lint-removed.sh" "$HERE/definition-lib.sh" "$HERE/days.py" "$SB/head/scripts/"; }
run_default() { OUT=$(cd "$SB/base" && "$SB/head/scripts/lint-removed.sh" "$SB/base" 2>&1); RC=$?; }
fresh; own_root; rm -r "$SB/head/image/db"; run_default
[ "$RC" -eq 1 ] && grep '^::error file=catalogue-policy.yaml::lint-removed: ' <<<"$OUT" | grep -qF "$REPOS/db " && pass "no root argument: the script's repository, not the current directory" \
  || fail "no root argument: the script's repository, not the current directory" "want: exit 1 and the V1 line for $REPOS/db" "exit=$RC" "got: $OUT"
fresh; own_root; run_default
[ "$RC" -eq 0 ] && ! grep -q '::error' <<<"$OUT" && pass "no root argument: the script's repository, unchanged" \
  || fail "no root argument: the script's repository, unchanged" "want: exit 0" "exit=$RC" "got: $OUT"

# 16: base-tree.sh refuses a merge base with a symlink at or under image/,
#     catalogue-policy.yaml or triage/vex, or at triage, so a head holding one
#     would block its own repair once on main. It is refused here: exit 1 and
#     one ::error line naming the path below root, shell-quoted as base-tree.sh
#     quotes it, whether the link's target is there or not. A dangling
#     image.yaml stays exit 2 (case 12). A plain tree is unaffected, and so is
#     a link base-tree.sh does not read.
linkable() { # fresh, with every place of this case a plain file or directory in the head
  fresh
  mkdir -p "$SB/head/image/db/rootfs/etc" "$SB/head/triage/vex/app" "$SB/head/docs"
  local f
  for f in image/README.md image/.hidden image/db/rootfs/etc/conf "$ODD" triage/LOG.md triage/vex/a.json triage/vex/app/b.json docs/page.md; do
    echo plain > "$SB/head/$f"
  done
}
ODD=$'image/db/it\'s\nodd'
linked() { # label, path; exit 1 and one error line naming the path
  run
  [ "$RC" -eq 1 ] && [ "$(grep -c '::error' <<<"$OUT")" -eq 1 ] && grep '^::error::lint-removed: ' <<<"$OUT" | grep -qF -- "${2@Q}" && pass "$1" \
    || fail "$1" "want: exit 1 and one ::error::lint-removed: line naming ${2@Q}" "exit=$RC" "got: $OUT"
}
linkable; passes "a plain tree with triage/vex and files beside every image.yaml"
for P in image image/README.md image/.hidden image/db image/db/image.yaml image/db/rootfs image/db/rootfs/etc/conf "$ODD" \
         catalogue-policy.yaml triage triage/vex triage/vex/a.json triage/vex/app triage/vex/app/b.json; do
  linkable; mv "$SB/head/$P" "$SB/moved"; ln -s "$SB/moved" "$SB/head/$P"
  linked "a live symlink in the head at ${P@Q}: exit 1 by name" "$P"
  [ "$P" != image/db/image.yaml ] || continue # case 12
  linkable; rm -r "${SB:?}/head/$P"; ln -s nowhere "$SB/head/$P"
  linked "a dangling symlink in the head at ${P@Q}: exit 1 by name" "$P"
done
for P in triage/LOG.md docs/page.md docs; do
  linkable; mv "$SB/head/$P" "$SB/moved"; ln -s "$SB/moved" "$SB/head/$P"
  passes "a symlink base-tree.sh does not read, $P: unaffected"
done
linkable; mv "$SB/head" "$SB/moved"; ln -s moved "$SB/head"; passes "root itself reached through a symlink: unaffected"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all lint-removed tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
