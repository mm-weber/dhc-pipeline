#!/usr/bin/env bash
# Tests for scripts/go-candidates.sh: the candidates for govulncheck in an
# exported image filesystem (finding F21, Req 6.13). A candidate is every
# regular file whose first four bytes are the ELF magic (0x7f 'E' 'L' 'F'),
# whatever its size or name; the build step used to try only files over
# 1 MiB, so a small Go binary was never looked at. The list is printed one
# path per line, below the directory given, sorted (LC_ALL=C). Symlinks are
# not followed. A directory that does not exist or cannot be read: exit 2 by
# name. A file inside that cannot be read, or a directory inside that cannot
# be walked: exit 1 by name, never skipped; the ELF files that were read are
# still printed, sorted, so a caller can still check them (findings F21, F33).
#
# Self-contained sandbox: fixture files are written by the cases, no Go, no
# docker, no network.
# shellcheck disable=SC2015  # `test && pass || fail`: pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
CANDIDATES="$HERE/go-candidates.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

SANDBOXES=()
cleanup() { for d in "${SANDBOXES[@]}"; do chmod -R u+rwx "$d" 2>/dev/null; rm -rf "$d"; done; }
trap cleanup EXIT
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  ROOT="$SB/rootfs"; mkdir -p "$ROOT"
}
elf() { # <path> <size>: a file of <size> bytes that starts with the ELF magic
  mkdir -p "$(dirname "$1")"
  { printf '\177ELF'; head -c "$(( $2 - 4 ))" /dev/zero; } > "$1"
}
run() { # <dir>
  OUT=$("$CANDIDATES" "$@" 2>"$SB/stderr"); RC=$?
  ERR=$(cat "$SB/stderr")
}
listed() { grep -Fxq -- "$1" <<<"$OUT"; }

# 1: one tree holding every kind of file the cases name. The list is exactly
#    the ELF files, below the root, sorted; exit 0, nothing on stderr.
#    - a 200-byte ELF is counted: size does not decide (the old -size +1M did);
#    - a 5 MiB file that is not ELF is not counted: size does not decide;
#    - a shell script with the execute bit is not counted;
#    - a symlink to an ELF file is not counted (its target is, once), and a
#      symlink to a directory outside the tree is not followed;
#    - a file named .so is counted by its bytes only: lib/real.so (ELF) is,
#      lib/fake.so (text) is not;
#    - nested directories are walked: a/b/c/d/deep;
#    - names with spaces come through whole: "opt/my plugin/go bin".
fresh
elf "$ROOT/usr/bin/small" 200
mkdir -p "$ROOT/usr/share"
head -c $((5 * 1024 * 1024)) /dev/zero | tr '\0' 'x' > "$ROOT/usr/share/big.dat"
printf '#!/bin/sh\necho hello\n' > "$ROOT/usr/bin/hello.sh"; chmod +x "$ROOT/usr/bin/hello.sh"
ln -s small "$ROOT/usr/bin/small-link"
elf "$SB/outside/hidden" 200
ln -s "$SB/outside" "$ROOT/outside-link"
elf "$ROOT/lib/real.so" 300
printf 'not an ELF, only named like a library\n' > "$ROOT/lib/fake.so"
elf "$ROOT/a/b/c/d/deep" 4096
elf "$ROOT/opt/my plugin/go bin" 200
WANT=$(printf '%s\n' "usr/bin/small" "lib/real.so" "a/b/c/d/deep" "opt/my plugin/go bin" | LC_ALL=C sort)
run "$ROOT"
[ "$RC" -eq 0 ] && pass "tree: exit 0" || fail "tree: rc=$RC, want 0" "stderr: $ERR"
[ -z "$ERR" ] && pass "tree: nothing on stderr" || fail "tree: something on stderr" "stderr: $ERR"
[ "$OUT" = "$WANT" ] && pass "tree: stdout is exactly the ELF files below the root, sorted" \
  || fail "tree: stdout is not exactly the ELF files below the root, sorted" "want:" "$WANT" "got:" "$OUT"
listed "usr/bin/small" && pass "200-byte ELF: counted" || fail "200-byte ELF: not counted" "got: $OUT"
! listed "usr/share/big.dat" && pass "5 MiB non-ELF: not counted" || fail "5 MiB non-ELF: counted" "got: $OUT"
! listed "usr/bin/hello.sh" && pass "shell script: not counted" || fail "shell script: counted" "got: $OUT"
! listed "usr/bin/small-link" && pass "symlink to an ELF: not counted" || fail "symlink to an ELF: counted" "got: $OUT"
! grep -q 'outside-link' <<<"$OUT" && pass "symlink to a directory: not followed" \
  || fail "symlink to a directory: followed" "got: $OUT"
listed "lib/real.so" && pass ".so with ELF bytes: counted" || fail ".so with ELF bytes: not counted" "got: $OUT"
! listed "lib/fake.so" && pass ".so without ELF bytes: not counted" || fail ".so without ELF bytes: counted" "got: $OUT"
listed "a/b/c/d/deep" && pass "nested dirs: the deep ELF is counted" || fail "nested dirs: the deep ELF is not counted" "got: $OUT"
listed "opt/my plugin/go bin" && pass "names with spaces: the path comes through whole" \
  || fail "names with spaces: the path does not come through whole" "want a line: opt/my plugin/go bin" "got: $OUT"

# 2: the directory does not exist: exit 2, an ::error::go-candidates: line
#    naming it on stderr, nothing on stdout.
fresh
run "$SB/no-such-dir"
[ "$RC" -eq 2 ] && pass "missing dir: exit 2" || fail "missing dir: rc=$RC, want 2" "stdout: $OUT" "stderr: $ERR"
grep -q '^::error::go-candidates: .*no-such-dir' <<<"$ERR" && pass "missing dir: an ::error::go-candidates: line names it" \
  || fail "missing dir: no ::error::go-candidates: line naming it" "stderr: $ERR"
[ -z "$OUT" ] && pass "missing dir: nothing on stdout" || fail "missing dir: something on stdout" "got: $OUT"

# 3: the directory cannot be read (mode 000; skipped when the user reads it
#    anyway, as root does): exit 2 by name, nothing on stdout.
fresh
elf "$ROOT/usr/bin/small" 200
chmod 000 "$ROOT"
if [ -r "$ROOT" ]; then
  echo "skip unreadable dir: this user reads a mode-000 directory (root)"
else
  run "$ROOT"
  [ "$RC" -eq 2 ] && pass "unreadable dir: exit 2" || fail "unreadable dir: rc=$RC, want 2" "stdout: $OUT" "stderr: $ERR"
  grep -qF "$ROOT" <<<"$(grep '^::error::go-candidates: ' <<<"$ERR")" && pass "unreadable dir: an ::error::go-candidates: line names it" \
    || fail "unreadable dir: no ::error::go-candidates: line naming it" "stderr: $ERR"
  [ -z "$OUT" ] && pass "unreadable dir: nothing on stdout" || fail "unreadable dir: something on stdout" "got: $OUT"
fi
chmod 755 "$ROOT"

# 4: a file inside cannot be read: it is not skipped. Exit 1, an
#    ::error::go-candidates: line naming that file. The readable ELF beside
#    it does not hide the failure.
fresh
elf "$ROOT/usr/bin/small" 200
elf "$ROOT/usr/bin/locked" 200
chmod 000 "$ROOT/usr/bin/locked"
if [ -r "$ROOT/usr/bin/locked" ]; then
  echo "skip unreadable file: this user reads a mode-000 file (root)"
else
  run "$ROOT"
  [ "$RC" -eq 1 ] && pass "unreadable file: exit 1" || fail "unreadable file: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  grep -q '^::error::go-candidates: .*usr/bin/locked' <<<"$ERR" && pass "unreadable file: an ::error::go-candidates: line names it" \
    || fail "unreadable file: no ::error::go-candidates: line naming it" "stderr: $ERR"
  [ "$OUT" = "usr/bin/small" ] && pass "unreadable file: the readable ELF beside it is still printed" \
    || fail "unreadable file: the readable ELF beside it is not printed" "want: usr/bin/small" "got: $OUT"
fi

# 5: a directory inside cannot be walked (mode 000; skipped when the user reads
#    it anyway, as root does): exit 1, an ::error::go-candidates: line naming
#    that directory; the ELF files that were readable are still printed on
#    stdout, sorted, so a caller can still check them.
fresh
elf "$ROOT/zz/last" 200
elf "$ROOT/usr/bin/small" 200
elf "$ROOT/a/first" 200
elf "$ROOT/usr/lib/locked/inner" 200
chmod 000 "$ROOT/usr/lib/locked"
if [ -r "$ROOT/usr/lib/locked" ]; then
  echo "skip unreadable inner dir: this user reads a mode-000 directory (root)"
else
  run "$ROOT"
  [ "$RC" -eq 1 ] && pass "unreadable inner dir: exit 1" || fail "unreadable inner dir: rc=$RC, want 1" "stdout: $OUT" "stderr: $ERR"
  grep -q '^::error::go-candidates: .*usr/lib/locked' <<<"$ERR" && pass "unreadable inner dir: an ::error::go-candidates: line names it" \
    || fail "unreadable inner dir: no ::error::go-candidates: line naming it" "stderr: $ERR"
  WANT=$(printf '%s\n' "zz/last" "usr/bin/small" "a/first" | LC_ALL=C sort)
  [ "$OUT" = "$WANT" ] && pass "unreadable inner dir: the readable ELF files are still printed, sorted" \
    || fail "unreadable inner dir: the readable ELF files are not printed, sorted" "want:" "$WANT" "got:" "$OUT"
fi
chmod 755 "$ROOT/usr/lib/locked"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all go-candidates tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
