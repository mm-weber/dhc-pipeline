#!/usr/bin/env bash
# Tests for scripts/lint-carried.sh, the check that holds every policy file
# carried from a third party under policies/ to its recorded checksum
# (Req 7.14; FR-17; task 22.5, plan 4.1).
# Contract: lint-carried.sh [root] reads <root>/policies/; root defaults to
# '.'. A carried folder is every directory directly under <root>/policies/
# other than tests. A file at the top of policies/ is the repository's own
# and is not judged. In each carried folder every file but SHA256SUMS and
# README.md must have a line in that folder's SHA256SUMS, which is
# sha256sum's format ('<sha256>  <file name>'), and every line of it must
# name a file of the folder whose sha256 it holds. The script is thin glue
# around sha256sum.
#   Exit 0: every carried file matches its recorded checksum. Standard output
#     is one line and no other:
#     lint-carried: <n> file(s) in <m> carried folder(s) match their recorded checksums (Req 7.14)
#     <n> counts the carried files held, SHA256SUMS and README.md not among
#     them, and <m> the carried folders. No ::error line.
#   Exit 1: one line per fault, on standard output, of the shape
#     ::error file=<path relative to root>::lint-carried: ... (Req 7.14)
#     naming the file at fault.
# Case 1 holds a folder that matches: exit 0 and the summary line with its
# counts.
#
# Every case builds its sandbox from nothing: a root whose policies/ holds
# one policy file of the repository's own at its top, and one carried folder,
# upstream-vpol/, with two small policy files, their SHA256SUMS written by
# sha256sum in the folder, and a README.md, the record of where they come
# from. None of it is taken from the real carried set. The sandbox is read
# back with sha256sum before the script is judged, so a failure says whether
# the sandbox or the script is at fault. The script runs with the sandbox's
# root as its root.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-carried.sh"
FAILURES=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then fail "$name" "missing '$n'" "$out"; return; fi
  done
  pass "$name"
}

# fresh: a sandbox whose root holds policies/ as described above. CARRIED is
# the carried folder, written new each time
fresh() {
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  CARRIED="$SB/root/policies/upstream-vpol"
  mkdir -p "$CARRIED"
  cat > "$SB/root/policies/own-rule.yaml" <<'EOF'
# the repository's own policy of the sandbox, not carried, so not judged
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: own-rule
EOF
  cat > "$CARRIED/deny-alpha.yaml" <<'EOF'
# a carried policy of the sandbox, made up
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: deny-alpha
EOF
  cat > "$CARRIED/deny-beta.yaml" <<'EOF'
# a carried policy of the sandbox, made up
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: deny-beta
EOF
  cat > "$CARRIED/README.md" <<'EOF'
# upstream-vpol

Carried unedited from a made-up upstream of the sandbox.
EOF
  (cd "$CARRIED" && sha256sum deny-alpha.yaml deny-beta.yaml > SHA256SUMS)
}
# matches: true when the carried folder's SHA256SUMS holds exactly the given
# file names, in order, and sha256sum finds each of them as recorded. Each
# sandbox is read back with it before the script is judged
matches() { # file names...
  [ "$(awk '{print $2}' "$CARRIED/SHA256SUMS")" = "$(printf '%s\n' "$@")" ] \
    && (cd "$CARRIED" && sha256sum --check --quiet --strict SHA256SUMS >/dev/null 2>&1)
}
# run: the script on the sandbox's root. out is its standard output alone,
# where the contract puts every verdict. all is that with standard error
# behind it, unmarked, where an ::error line on either stream is counted.
# seen is the same with each line of standard error marked, and is what a
# failure shows: a script that is not there says so on standard error alone
run() {
  out=$("$LINT" "$SB/root" 2>"$SB/stderr"); rc=$?
  all=$(printf '%s' "${out:+$out$'\n'}"; cat "$SB/stderr")
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}

# 1: a carried folder that matches its SHA256SUMS passes, with the right
# counts (Req 7.14). The sandbox as fresh writes it: deny-alpha.yaml and
# deny-beta.yaml each match their line, README.md and SHA256SUMS have none
# and need none, and own-rule.yaml at the top of policies/ is the
# repository's own and is not judged. Exit 0, no ::error line on either
# stream, and standard output exactly the summary line, naming 2 file(s) in
# 1 carried folder(s): the README, SHA256SUMS or the top-level file counted
# would make it 3 or more, and a line of sha256sum's own per file ('OK')
# would be a second line
fresh
run
name="a carried folder that matches its SHA256SUMS passes: exit 0, no ::error line, standard output the summary line naming 2 file(s) in 1 carried folder(s)"
summary="lint-carried: 2 file(s) in 1 carried folder(s) match their recorded checksums (Req 7.14)"
errors=$(grep -c '^::error' <<<"$all")
if ! matches deny-alpha.yaml deny-beta.yaml || [ ! -f "$CARRIED/README.md" ] || [ ! -f "$SB/root/policies/own-rule.yaml" ]; then
  fail "$name" "the sandbox is not as written: SHA256SUMS does not hold deny-alpha.yaml and deny-beta.yaml alone, sha256sum does not find them as recorded, or README.md or own-rule.yaml is missing"
elif [ "$out" != "$summary" ]; then
  fail "$name" "exit=$rc; standard output is not exactly the one line '$summary'" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: every carried file matches" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-carried tests passed"
