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
# counts. Case 2 holds the first fault, a carried file with one byte changed
# after its line was written: exit 1 and that file's annotation alone. Case 3
# holds the second, a file in the carried folder with no line in SHA256SUMS:
# exit 1 and that file's annotation alone. Case 4 holds the third, a line of
# SHA256SUMS whose file is not in the folder: exit 1 and that file's
# annotation alone. Case 5 holds a carried folder with no SHA256SUMS at all:
# each of its files has no line, so exit 1 and one annotation per file,
# nothing on standard error. Case 6 holds case 3's fault in the files a
# shell's * passes over, one whose name starts with a dot and one in a
# subfolder: exit 1 and one annotation each, nothing on standard error.
# Case 7 guards that SHA256SUMS and README.md are exempt at the folder's top
# alone: a README.md in a subfolder with no line is case 3's fault, exit 1
# and its annotation alone. Case 8 holds a line of SHA256SUMS that sha256sum
# cannot read: exit 1 and the annotation of SHA256SUMS alone, nothing on
# standard error. Case 9 guards that such a line, where it names a carried
# file, holds that file to nothing: exit 1 and two annotations, SHA256SUMS
# and that file. Case 10 guards that a last line without its line break is
# read: exit 0 and case 1's summary line. Case 11 holds a carried file whose
# name holds a character outside letters, digits, dot, dash and underscore,
# its line written by sha256sum and matching: exit 1 and that file's
# annotation alone, with the reason, nothing on standard error. Case 12
# guards that such a file, one byte of it changed as well, still has that
# one annotation and no other. Case 13 holds a root with no policies/
# folder: refused with exit 2 and one usage line on standard error naming
# the root, as lint-governance-policy.sh refuses a root that is not a
# directory; no summary line, no annotation. Case 14 holds a call with a
# second argument: refused with exit 2 and the usage line alone, as
# lint-governance-policy.sh refuses it; nothing judged. Case 15 holds that
# the check reads no name out of sha256sum's report: under a stand-in
# sha256sum that quotes a name holding a space in its --check report, as
# the runner's newer one does, case 12's sandbox still gives the name's
# annotation alone, and case 2's still gives its one changed file.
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
REAL_SHA256SUM=$(command -v sha256sum)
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
# one_line: true when ONE line of the output starts with the given start and
# holds every needle. A file on one line and its criterion on another is no
# annotation that names the file, so needles spread over the output do not
# count.
one_line() { # output, line start, needles...
  local out="$1" start="$2" line n; shift 2
  while IFS= read -r line; do
    [[ "$line" == "$start"* ]] || continue
    for n in "$@"; do [[ "$line" == *"$n"* ]] || continue 2; done
    return 0
  done <<<"$out"
  return 1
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
# listed: true when the carried folder's SHA256SUMS names exactly the given
# files, in order
listed() { # file names...
  [ "$(awk '{print $2}' "$CARRIED/SHA256SUMS")" = "$(printf '%s\n' "$@")" ]
}
# as_recorded: true when sha256sum finds the given carried file as its line
# in SHA256SUMS records it; false when the file differs or has no line
as_recorded() { # file name
  (cd "$CARRIED" && awk -v f="$1" '$2 == f' SHA256SUMS | sha256sum --check --quiet --strict >/dev/null 2>&1)
}
# matches: true when SHA256SUMS names exactly the given files, in order, and
# sha256sum finds each of them as recorded. Each sandbox is read back with
# these three before the script is judged
matches() { # file names...
  listed "$@" || return 1
  local f; for f in "$@"; do as_recorded "$f" || return 1; done
}
# run: the script on the sandbox's root. out is its standard output alone,
# where the contract puts every verdict. all is that with standard error
# behind it, unmarked, where an ::error line on either stream is counted.
# seen is the same with each line of standard error marked, and is what a
# failure shows: a script that is not there says so on standard error alone
run() { # arguments given after the root, if any
  out=$("$LINT" "$SB/root" "$@" 2>"$SB/stderr"); rc=$?
  all=$(printf '%s' "${out:+$out$'\n'}"; cat "$SB/stderr")
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}
# one_fault: the shape of a single fault, judged on run's output once the
# case has read its sandbox back: exactly one ::error line over both
# streams, the annotation of policies/upstream-vpol/<file> on standard
# output from its start through the lint's name, holding Req 7.14; none of
# the files given after it named on either stream, since each of them
# matches or is not judged; no summary line, since a fault was found; and
# exit 1
one_fault() { # name, the file at fault under the carried folder, why it is the one fault, the files no stream may name...
  local name="$1" file="$2" why="$3" start errors named="" o; shift 3
  start="::error file=policies/upstream-vpol/$file::lint-carried:"
  errors=$(grep -c '^::error' <<<"$all")
  for o in "$@"; do if grep -qF -- "$o" <<<"$all"; then named="$o"; break; fi; done
  if ! one_line "$out" "$start" "(Req 7.14)"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '(Req 7.14)'" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: $why" "$seen"
  elif [ -n "$named" ]; then fail "$name" "exit=$rc; $named is named over both streams, though it matches or is not judged" "$seen"
  elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}
# quoting_sha256sum: a stand-in for sha256sum written into the sandbox's
# bin/, outside its root, so it is never judged. It runs the real sha256sum
# with the same arguments, standard input and standard error, and exits with
# its exit status. In --check mode it writes each line of the report whose
# file name holds a space again with that name in single quotes,
# "'deny gamma.yaml': FAILED" for "deny gamma.yaml: FAILED", as the newer
# GNU coreutils of the GitHub runner does (validate run 49712533315 on
# pull request #543); the devcontainer's coreutils 9.1 does not quote. A
# name the real sha256sum has put in single quotes already, as the runner's
# does, is left as it is, so the stand-in's report is the same on both
# (validate run 49713625388 on #543 found it quoted twice there). Any other
# line, and any other mode, is passed on as it is
quoting_sha256sum() {
  mkdir -p "$SB/bin"
  {
    printf '#!/usr/bin/env bash\nreal=%q\n' "$REAL_SHA256SUM"
    cat <<'EOF'
check=0
for a in "$@"; do
  case "$a" in --check) check=1 ;; --*) ;; -*c*) check=1 ;; esac
done
[ "$check" -eq 1 ] || exec "$real" "$@"
"$real" "$@" | while IFS= read -r line || [ -n "$line" ]; do
  if [[ "$line" =~ ^(.*\ .*):\ (OK|FAILED|FAILED\ open\ or\ read)$ ]] && [[ "${BASH_REMATCH[1]}" != \'*\' ]]; then
    printf "'%s': %s\n" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
  else
    printf '%s\n' "$line"
  fi
done
exit "${PIPESTATUS[0]}"
EOF
  } >"$SB/bin/sha256sum"
  chmod +x "$SB/bin/sha256sum"
}
# run_quoting: run with the sandbox's bin/ first on PATH, so the script
# finds the stand-in as its sha256sum; PATH is restored behind it, so no
# other case and no read-back sees the stand-in unless it asks for it
run_quoting() { # arguments given after the root, if any
  local saved="$PATH"
  PATH="$SB/bin:$PATH"
  run "$@"
  PATH="$saved"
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

# 2: a carried file with one byte changed fails by name (Req 7.14). A carried
# file someone edits is this repository's own text under upstream's name, so
# the smallest edit must fail: one byte of deny-beta.yaml, the last letter of
# its name, changed after SHA256SUMS was written, its line left as it was.
# The edit is read back first: SHA256SUMS still names the two files alone,
# sha256sum still finds deny-alpha.yaml as recorded and no longer
# deny-beta.yaml, and deny-beta.yaml has its old size and differs from its
# copy taken before the edit in exactly one byte. Then one_fault: the
# annotation of policies/upstream-vpol/deny-beta.yaml alone. deny-alpha.yaml
# matches, and README.md and own-rule.yaml are not judged, so none of them
# is named
fresh
cp "$CARRIED/deny-beta.yaml" "$SB/deny-beta.yaml.before"
sed -i 's/^  name: deny-beta$/  name: deny-betz/' "$CARRIED/deny-beta.yaml"
run
name="a carried file with one byte changed fails by name: one annotation of policies/upstream-vpol/deny-beta.yaml citing Req 7.14, no other file named, no summary line, exit 1"
if ! listed deny-alpha.yaml deny-beta.yaml || ! as_recorded deny-alpha.yaml || as_recorded deny-beta.yaml \
  || [ "$(wc -c <"$CARRIED/deny-beta.yaml")" -ne "$(wc -c <"$SB/deny-beta.yaml.before")" ] \
  || [ "$(cmp -l "$SB/deny-beta.yaml.before" "$CARRIED/deny-beta.yaml" 2>/dev/null | wc -l)" -ne 1 ]; then
  fail "$name" "the sandbox edit did not go in: SHA256SUMS does not name the two files alone, deny-alpha.yaml is not as recorded, deny-beta.yaml still is, or deny-beta.yaml does not differ from its copy before the edit in exactly one byte"
else one_fault "$name" deny-beta.yaml "deny-beta.yaml's changed byte is the one fault" deny-alpha.yaml README.md own-rule.yaml; fi

# 3: a file in the carried folder with no line in SHA256SUMS fails by name
# (Req 7.14). A file added to the folder and never recorded has no checksum
# to hold it, so it could be anything under upstream's name; sha256sum
# --check reads only the lines there are and passes over it in silence. A
# third policy, deny-gamma.yaml, is written into the folder after SHA256SUMS
# was, and no line is added for it. The sandbox is read back first:
# deny-gamma.yaml is there, SHA256SUMS still names deny-alpha.yaml and
# deny-beta.yaml alone, and sha256sum finds both as recorded. Then
# one_fault: the annotation of policies/upstream-vpol/deny-gamma.yaml alone.
# deny-alpha.yaml and deny-beta.yaml match, and README.md and own-rule.yaml
# are not judged, so none of them is named
fresh
cat > "$CARRIED/deny-gamma.yaml" <<'EOF'
# a carried policy of the sandbox, made up, with no line in SHA256SUMS
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: deny-gamma
EOF
run
name="a file in the carried folder with no line in SHA256SUMS fails by name: one annotation of policies/upstream-vpol/deny-gamma.yaml citing Req 7.14, no other file named, no summary line, exit 1"
if [ ! -f "$CARRIED/deny-gamma.yaml" ] || ! matches deny-alpha.yaml deny-beta.yaml; then
  fail "$name" "the sandbox is not as written: deny-gamma.yaml is missing, SHA256SUMS does not name deny-alpha.yaml and deny-beta.yaml alone, or sha256sum does not find them as recorded"
else one_fault "$name" deny-gamma.yaml "deny-gamma.yaml's missing line is the one fault" deny-alpha.yaml deny-beta.yaml README.md own-rule.yaml; fi

# 4: a line of SHA256SUMS whose file is not in the folder fails by name
# (Req 7.14). A carried file taken away while its line stays makes the record
# claim a file the gate no longer holds; sha256sum --check says
# '<file>: FAILED open or read' for it, not '<file>: FAILED'. deny-beta.yaml
# is deleted after SHA256SUMS was written, and its line is left as it was.
# The sandbox is read back first: deny-beta.yaml is gone, SHA256SUMS still
# names deny-alpha.yaml and deny-beta.yaml alone, and sha256sum still finds
# deny-alpha.yaml as recorded. Then one_fault: the annotation of
# policies/upstream-vpol/deny-beta.yaml alone. deny-alpha.yaml matches, and
# README.md and own-rule.yaml are not judged, so none of them is named
fresh
rm "$CARRIED/deny-beta.yaml"
run
name="a line of SHA256SUMS whose file is not in the folder fails by name: one annotation of policies/upstream-vpol/deny-beta.yaml citing Req 7.14, no other file named, no summary line, exit 1"
if [ -e "$CARRIED/deny-beta.yaml" ] || ! listed deny-alpha.yaml deny-beta.yaml || ! as_recorded deny-alpha.yaml; then
  fail "$name" "the sandbox edit did not go in: deny-beta.yaml is still there, SHA256SUMS does not name deny-alpha.yaml and deny-beta.yaml alone, or deny-alpha.yaml is not as recorded"
else one_fault "$name" deny-beta.yaml "deny-beta.yaml's line without its file is the one fault" deny-alpha.yaml README.md own-rule.yaml; fi

# 5: a carried folder with no SHA256SUMS fails on every one of its files
# (Req 7.14). Every directory under policies/ but tests is carried, so a
# folder whose SHA256SUMS is lost is not taken for one of the repository's
# own: each of its files has no line, which is case 3's fault once per file.
# SHA256SUMS is removed from a fresh sandbox. The sandbox is read back first:
# SHA256SUMS is gone, and deny-alpha.yaml, deny-beta.yaml, README.md and
# own-rule.yaml are there. Then exit 1 and exactly two ::error lines over
# both streams, on standard output the annotation of
# policies/upstream-vpol/deny-alpha.yaml and that of
# policies/upstream-vpol/deny-beta.yaml, each from its start through the
# lint's name and holding Req 7.14. README.md and own-rule.yaml are not
# judged, so neither is named. Standard error is empty: the lost file is a
# finding, not a reason for a shell's own error line. And no summary line,
# since a fault was found. one_fault judges a single fault, so the case
# judges its two here
fresh
rm "$CARRIED/SHA256SUMS"
run
name="a carried folder with no SHA256SUMS fails on every one of its files: one annotation each of deny-alpha.yaml and deny-beta.yaml citing Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/"
errors=$(grep -c '^::error' <<<"$all")
if [ -e "$CARRIED/SHA256SUMS" ] || [ ! -f "$CARRIED/deny-alpha.yaml" ] || [ ! -f "$CARRIED/deny-beta.yaml" ] \
  || [ ! -f "$CARRIED/README.md" ] || [ ! -f "$SB/root/policies/own-rule.yaml" ]; then
  fail "$name" "the sandbox edit did not go in: SHA256SUMS is still there, or deny-alpha.yaml, deny-beta.yaml, README.md or own-rule.yaml is missing"
elif ! one_line "$out" "${start}deny-alpha.yaml::lint-carried:" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '${start}deny-alpha.yaml::lint-carried:' and holds '(Req 7.14)'" "$seen"
elif ! one_line "$out" "${start}deny-beta.yaml::lint-carried:" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '${start}deny-beta.yaml::lint-carried:' and holds '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 2 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 2: one per carried file, each without its line" "$seen"
elif grep -qE 'README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; README.md or own-rule.yaml is named over both streams, though neither is judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 6: a file whose name starts with a dot, or that lies in a subfolder of the
# carried folder, is judged like any other (Req 7.14). A shell's * matches
# neither a name that starts with a dot nor what lies below a folder, so a
# check built on it would let both through unrecorded. Two files with no line
# in SHA256SUMS are written into a fresh sandbox: .hidden.yaml at the carried
# folder's top and sub/deep.yaml in a subfolder of it. Such a file can be
# held: sha256sum run inside the folder writes its line as
# '<sha256>  sub/deep.yaml', and sha256sum --check run from the folder
# accepts that line, so a carried file in a subfolder gets its line the same
# way as one at the top. The sandbox is read back first: both files are
# there, SHA256SUMS still names deny-alpha.yaml and deny-beta.yaml alone and
# sha256sum finds both as recorded, and the line sha256sum writes for
# sub/deep.yaml inside the folder has that shape and is accepted there by
# sha256sum --check (that line is read, not written into SHA256SUMS). Then
# exit 1 and exactly two ::error lines over both streams, on standard output
# the annotation of policies/upstream-vpol/.hidden.yaml and that of
# policies/upstream-vpol/sub/deep.yaml, each from its start through the
# lint's name and holding Req 7.14. deny-alpha.yaml and deny-beta.yaml
# match, and README.md and own-rule.yaml are not judged, so none of them is
# named. Standard error is empty, and no summary line, since a fault was
# found
fresh
mkdir -p "$CARRIED/sub"
cat > "$CARRIED/.hidden.yaml" <<'EOF'
# a carried policy of the sandbox, made up, its name starting with a dot, with no line in SHA256SUMS
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: hidden
EOF
cat > "$CARRIED/sub/deep.yaml" <<'EOF'
# a carried policy of the sandbox, made up, in a subfolder, with no line in SHA256SUMS
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: deep
EOF
deep_line=$(cd "$CARRIED" && sha256sum sub/deep.yaml)
run
name="a file whose name starts with a dot or that lies in a subfolder is judged like any other: one annotation each of .hidden.yaml and sub/deep.yaml citing Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/"
errors=$(grep -c '^::error' <<<"$all")
if [ ! -f "$CARRIED/.hidden.yaml" ] || [ ! -f "$CARRIED/sub/deep.yaml" ] || ! matches deny-alpha.yaml deny-beta.yaml; then
  fail "$name" "the sandbox edit did not go in: .hidden.yaml or sub/deep.yaml is missing, SHA256SUMS does not name deny-alpha.yaml and deny-beta.yaml alone, or sha256sum does not find them as recorded"
elif ! [[ "$deep_line" =~ ^[0-9a-f]{64}\ \ sub/deep\.yaml$ ]] \
  || ! (cd "$CARRIED" && printf '%s\n' "$deep_line" | sha256sum --check --quiet --strict >/dev/null 2>&1); then
  fail "$name" "the line sha256sum writes inside the folder for sub/deep.yaml is not '<sha256>  sub/deep.yaml', or sha256sum --check from the folder does not accept it: '$deep_line'"
elif ! one_line "$out" "${start}.hidden.yaml::lint-carried:" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '${start}.hidden.yaml::lint-carried:' and holds '(Req 7.14)'" "$seen"
elif ! one_line "$out" "${start}sub/deep.yaml::lint-carried:" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '${start}sub/deep.yaml::lint-carried:' and holds '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 2 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 2: .hidden.yaml and sub/deep.yaml, each without its line" "$seen"
elif grep -qE 'deny-alpha\.yaml|deny-beta\.yaml|README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; deny-alpha.yaml, deny-beta.yaml, README.md or own-rule.yaml is named over both streams: the first two match, and the two others are not judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 7: a README.md in a subfolder is a carried file like any other (Req 7.14;
# a guard). The folder's record of where its files come from is the one
# README.md at its top, beside the one SHA256SUMS, so the two exemptions
# hold there alone; a README.md further down is upstream's text and needs
# its line. A check that exempted by the file's name instead of its path
# would let any file called README.md through unrecorded. sub/README.md,
# with no line in SHA256SUMS, is written into a fresh sandbox. The sandbox
# is read back first: sub/README.md and the top-level README.md are there,
# and SHA256SUMS still names deny-alpha.yaml and deny-beta.yaml alone and
# sha256sum finds both as recorded. Then the top-level README.md is not
# named: the file at fault is called README.md too, so one_fault cannot be
# given the bare name; instead, with every 'sub/README.md' taken out of both
# streams, no 'README.md' is left, which catches the top-level file named
# bare or by its path policies/upstream-vpol/README.md. Then one_fault: the
# annotation of policies/upstream-vpol/sub/README.md alone. deny-alpha.yaml
# and deny-beta.yaml match, and own-rule.yaml is not judged, so none of them
# is named
fresh
mkdir -p "$CARRIED/sub"
cat > "$CARRIED/sub/README.md" <<'EOF'
# sub

A README.md of the sandbox below the carried folder's top, made up, with no line in SHA256SUMS.
EOF
run
name="a README.md in a subfolder is judged like any other: one annotation of policies/upstream-vpol/sub/README.md citing Req 7.14, the top-level README.md and no other file named, no summary line, exit 1"
if [ ! -f "$CARRIED/sub/README.md" ] || [ ! -f "$CARRIED/README.md" ] || ! matches deny-alpha.yaml deny-beta.yaml; then
  fail "$name" "the sandbox edit did not go in: sub/README.md or the top-level README.md is missing, SHA256SUMS does not name deny-alpha.yaml and deny-beta.yaml alone, or sha256sum does not find them as recorded"
elif sed 's#sub/README\.md##g' <<<"$all" | grep -qF 'README.md'; then
  fail "$name" "exit=$rc; the top-level README.md is named over both streams: with every 'sub/README.md' taken out, 'README.md' is left, and the folder's own record is not judged" "$seen"
else one_fault "$name" sub/README.md "sub/README.md's missing line is the one fault" deny-alpha.yaml deny-beta.yaml own-rule.yaml; fi

# 8: a line of SHA256SUMS that sha256sum cannot read fails naming SHA256SUMS
# (Req 7.14). sha256sum --check skips a line it cannot read with a warning
# on standard error and exits 0 when the other lines match, so a record
# that no longer reads as one would pass; --strict makes it exit 1, and
# names no line. The line appended to a fresh sandbox's SHA256SUMS is a
# sha256 whose file name is lost, the 64 hex characters alone. It names no
# file, so it can be read neither as a file's line nor as a line without its
# file: the one fault is the line itself, in SHA256SUMS. The sandbox is read
# back first: SHA256SUMS holds three lines, the third the sha256 alone,
# sha256sum still finds deny-alpha.yaml and deny-beta.yaml as recorded, and
# sha256sum --check --strict from the folder exits 1, so sha256sum itself
# cannot read the file whole. Then exit 1 and exactly one ::error line over
# both streams, the annotation of policies/upstream-vpol/SHA256SUMS on
# standard output from its start through the lint's name, holding
# Req 7.14. deny-alpha.yaml and deny-beta.yaml match, and README.md and
# own-rule.yaml are not judged, so none of them is named. Standard error is
# empty, and no summary line, since a fault was found
fresh
lost=$(printf 'a carried file whose name was lost\n' | sha256sum | cut -d' ' -f1)
printf '%s\n' "$lost" >> "$CARRIED/SHA256SUMS"
run
name="a line of SHA256SUMS that sha256sum cannot read fails naming SHA256SUMS: one annotation of policies/upstream-vpol/SHA256SUMS citing Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/SHA256SUMS::lint-carried:"
errors=$(grep -c '^::error' <<<"$all")
if [ "$(wc -l <"$CARRIED/SHA256SUMS")" -ne 3 ] || [ "$(sed -n 3p "$CARRIED/SHA256SUMS")" != "$lost" ] || ! [[ "$lost" =~ ^[0-9a-f]{64}$ ]] \
  || ! as_recorded deny-alpha.yaml || ! as_recorded deny-beta.yaml \
  || (cd "$CARRIED" && sha256sum --check --quiet --strict SHA256SUMS >/dev/null 2>&1); then
  fail "$name" "the sandbox edit did not go in: SHA256SUMS does not hold three lines with the lone sha256 third, deny-alpha.yaml or deny-beta.yaml is not as recorded, or sha256sum --check --strict reads SHA256SUMS whole"
elif ! one_line "$out" "$start" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: the line sha256sum cannot read is the one fault" "$seen"
elif grep -qE 'deny-alpha\.yaml|deny-beta\.yaml|README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; deny-alpha.yaml, deny-beta.yaml, README.md or own-rule.yaml is named over both streams: the first two match, and the two others are not judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 9: a line sha256sum cannot read that names a carried file holds that file
# to nothing (Req 7.14; a guard). sha256sum --check skips the line with a
# warning and, without --strict, exits 0 when the other lines match: the
# file the line meant to hold is then compared with nothing and passes. In a
# fresh sandbox deny-beta.yaml's own line is written again as
# 'not-a-checksum  deny-beta.yaml'. The sandbox is read back first:
# SHA256SUMS holds two lines, deny-alpha.yaml's as recorded and that line,
# deny-beta.yaml is there, and sha256sum --check from the folder exits 0
# while with --strict it exits 1, so sha256sum alone would let the folder
# through. Then exit 1 and exactly two ::error lines over both streams, on
# standard output the annotation of policies/upstream-vpol/SHA256SUMS, for
# the line it cannot read, and that of policies/upstream-vpol/deny-beta.yaml,
# which no line holds; each from its start through the lint's name and
# holding Req 7.14. deny-alpha.yaml matches, and README.md and own-rule.yaml
# are not judged, so none of them is named. Standard error is empty, and no
# summary line, since a fault was found
fresh
sed -i 's/^[0-9a-f]\{64\}  deny-beta\.yaml$/not-a-checksum  deny-beta.yaml/' "$CARRIED/SHA256SUMS"
run
name="a line sha256sum cannot read that names a carried file holds it to nothing: one annotation each of SHA256SUMS and deny-beta.yaml citing Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/"
errors=$(grep -c '^::error' <<<"$all")
if [ "$(wc -l <"$CARRIED/SHA256SUMS")" -ne 2 ] || [ "$(sed -n 2p "$CARRIED/SHA256SUMS")" != 'not-a-checksum  deny-beta.yaml' ] \
  || ! as_recorded deny-alpha.yaml || [ ! -f "$CARRIED/deny-beta.yaml" ] \
  || ! (cd "$CARRIED" && sha256sum --check --quiet SHA256SUMS >/dev/null 2>&1) \
  || (cd "$CARRIED" && sha256sum --check --quiet --strict SHA256SUMS >/dev/null 2>&1); then
  fail "$name" "the sandbox edit did not go in: SHA256SUMS is not deny-alpha.yaml's line as recorded and 'not-a-checksum  deny-beta.yaml', deny-beta.yaml is missing, or sha256sum --check does not exit 0 without --strict and 1 with it"
elif ! one_line "$out" "${start}SHA256SUMS::lint-carried:" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '${start}SHA256SUMS::lint-carried:' and holds '(Req 7.14)'" "$seen"
elif ! one_line "$out" "${start}deny-beta.yaml::lint-carried:" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '${start}deny-beta.yaml::lint-carried:' and holds '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 2 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 2: the line sha256sum cannot read, and deny-beta.yaml, which no line holds" "$seen"
elif grep -qE 'deny-alpha\.yaml|README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; deny-alpha.yaml, README.md or own-rule.yaml is named over both streams: the first matches, and the two others are not judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 10: a SHA256SUMS whose last line has no line break is read whole (Req 7.14;
# a guard). sha256sum writes a line break after every line, but an editor or
# a hand copy can drop the last one, and sha256sum --check still reads that
# line; a reader that stops at the last line break would pass over it and
# take its file for one with no line. The last byte of a fresh sandbox's
# SHA256SUMS, its final line break, is cut off. The sandbox is read back
# first: the file no longer ends in a line break, it still names
# deny-alpha.yaml and deny-beta.yaml alone, and sha256sum --check --strict
# from the folder finds both as recorded. Then case 1's verdict: exit 0, no
# ::error line on either stream, and standard output exactly the summary
# line, naming 2 file(s) in 1 carried folder(s)
fresh
truncate -s -1 "$CARRIED/SHA256SUMS"
run
name="a SHA256SUMS whose last line has no line break is read whole: exit 0, no ::error line, standard output the summary line naming 2 file(s) in 1 carried folder(s)"
summary="lint-carried: 2 file(s) in 1 carried folder(s) match their recorded checksums (Req 7.14)"
errors=$(grep -c '^::error' <<<"$all")
if [ -z "$(tail -c 1 "$CARRIED/SHA256SUMS")" ] || ! matches deny-alpha.yaml deny-beta.yaml \
  || ! (cd "$CARRIED" && sha256sum --check --quiet --strict SHA256SUMS >/dev/null 2>&1); then
  fail "$name" "the sandbox edit did not go in: SHA256SUMS still ends in a line break, does not name deny-alpha.yaml and deny-beta.yaml alone, or sha256sum --check --strict does not find both as recorded"
elif [ "$out" != "$summary" ]; then
  fail "$name" "exit=$rc; standard output is not exactly the one line '$summary'" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: both lines are read and both files match" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 11: a carried file whose name holds a character outside letters, digits,
# dot, dash and underscore fails by name, with the reason (Req 7.14).
# sha256sum writes a name as it is, a space included, but puts a backslash
# before a line whose name holds a backslash or a line break and escapes
# those, so what the check reads from SHA256SUMS would no longer be the
# file's path; names in that narrow set never reach that escaping. The rule
# is on each part of the path inside the folder: the '/' between a subfolder
# and its file is allowed, which case 6 holds (sub/deep.yaml and .hidden.yaml
# are named there for their missing lines alone). deny gamma.yaml, a space in
# its name, is written into a fresh sandbox and its line appended by
# sha256sum run inside the folder, so its line is there and matches: the
# name is the one fault. The sandbox is read back first: deny gamma.yaml is
# there, the third line of SHA256SUMS is '<sha256>  deny gamma.yaml' with
# no escaping, deny-alpha.yaml and deny-beta.yaml are still as recorded, and
# sha256sum --check --strict from the folder finds all three as recorded.
# Then exit 1 and exactly one ::error line over both streams, the annotation
# of 'policies/upstream-vpol/deny gamma.yaml' on standard output from its
# start through the lint's name, holding the reason in the words of the
# rule, 'letters, digits, dot, dash and underscore', and Req 7.14.
# deny-alpha.yaml and deny-beta.yaml match, and README.md and own-rule.yaml
# are not judged, so none of them is named. Standard error is empty, and no
# summary line, since a fault was found
fresh
cat > "$CARRIED/deny gamma.yaml" <<'EOF'
# a carried policy of the sandbox, made up, a space in its name
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: deny-gamma
EOF
(cd "$CARRIED" && sha256sum 'deny gamma.yaml' >> SHA256SUMS)
run
name="a carried file whose name holds a character outside letters, digits, dot, dash and underscore fails by name: one annotation of 'deny gamma.yaml' with the reason and Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/deny gamma.yaml::lint-carried:"
reason="letters, digits, dot, dash and underscore"
errors=$(grep -c '^::error' <<<"$all")
if [ ! -f "$CARRIED/deny gamma.yaml" ] || [ "$(wc -l <"$CARRIED/SHA256SUMS")" -ne 3 ] \
  || ! [[ "$(sed -n 3p "$CARRIED/SHA256SUMS")" =~ ^[0-9a-f]{64}\ \ deny\ gamma\.yaml$ ]] \
  || ! as_recorded deny-alpha.yaml || ! as_recorded deny-beta.yaml \
  || ! (cd "$CARRIED" && sha256sum --check --quiet --strict SHA256SUMS >/dev/null 2>&1); then
  fail "$name" "the sandbox edit did not go in: deny gamma.yaml is missing, SHA256SUMS does not hold three lines with '<sha256>  deny gamma.yaml' third and unescaped, deny-alpha.yaml or deny-beta.yaml is not as recorded, or sha256sum --check --strict does not find all three as recorded"
elif ! one_line "$out" "$start" "$reason" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$reason' and '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: the name of deny gamma.yaml is the one fault, its line is there and matches" "$seen"
elif grep -qE 'deny-alpha\.yaml|deny-beta\.yaml|README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; deny-alpha.yaml, deny-beta.yaml, README.md or own-rule.yaml is named over both streams: the first two match, and the two others are not judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 12: a carried file with a name outside the set and one byte changed has
# the name's annotation alone (Req 7.14; a guard). Its name is the fault the
# reviewer must fix first, and the path in its name is not one the check can
# trust, so it is not judged further: sha256sum's report of its changed
# byte is not passed on as a second annotation. Case 11's sandbox, then one
# byte of deny gamma.yaml changed after its line was written, the last
# letter of its name, its line left as it was. The sandbox is read back
# first: deny gamma.yaml is there, the third line of SHA256SUMS is
# '<sha256>  deny gamma.yaml' with no escaping, sha256sum --check run from
# the folder on that line alone finds the file changed, deny-alpha.yaml and
# deny-beta.yaml are still as recorded, and deny gamma.yaml has its old size
# and differs from its copy taken before the edit in exactly one byte. Then
# case 11's verdict: exit 1 and exactly one ::error line over both streams,
# the annotation of 'policies/upstream-vpol/deny gamma.yaml' holding the
# reason, 'letters, digits, dot, dash and underscore', and Req 7.14; none
# of deny-alpha.yaml, deny-beta.yaml, README.md and own-rule.yaml named;
# standard error empty; no summary line
fresh
cat > "$CARRIED/deny gamma.yaml" <<'EOF'
# a carried policy of the sandbox, made up, a space in its name
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: deny-gamma
EOF
(cd "$CARRIED" && sha256sum 'deny gamma.yaml' >> SHA256SUMS)
cp "$CARRIED/deny gamma.yaml" "$SB/deny gamma.yaml.before"
sed -i 's/^  name: deny-gamma$/  name: deny-gammz/' "$CARRIED/deny gamma.yaml"
run
name="a carried file with a name outside the set and one byte changed has the name's annotation alone: one annotation of 'deny gamma.yaml' with the reason and Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/deny gamma.yaml::lint-carried:"
reason="letters, digits, dot, dash and underscore"
errors=$(grep -c '^::error' <<<"$all")
if [ ! -f "$CARRIED/deny gamma.yaml" ] || [ "$(wc -l <"$CARRIED/SHA256SUMS")" -ne 3 ] \
  || ! [[ "$(sed -n 3p "$CARRIED/SHA256SUMS")" =~ ^[0-9a-f]{64}\ \ deny\ gamma\.yaml$ ]] \
  || (cd "$CARRIED" && sed -n 3p SHA256SUMS | sha256sum --check --quiet --strict >/dev/null 2>&1) \
  || ! as_recorded deny-alpha.yaml || ! as_recorded deny-beta.yaml \
  || [ "$(wc -c <"$CARRIED/deny gamma.yaml")" -ne "$(wc -c <"$SB/deny gamma.yaml.before")" ] \
  || [ "$(cmp -l "$SB/deny gamma.yaml.before" "$CARRIED/deny gamma.yaml" 2>/dev/null | wc -l)" -ne 1 ]; then
  fail "$name" "the sandbox edit did not go in: deny gamma.yaml is missing, SHA256SUMS does not hold three lines with '<sha256>  deny gamma.yaml' third and unescaped, sha256sum still finds deny gamma.yaml as recorded, deny-alpha.yaml or deny-beta.yaml is not, or deny gamma.yaml does not differ from its copy before the edit in exactly one byte"
elif ! one_line "$out" "$start" "$reason" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$reason' and '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: the name of deny gamma.yaml is its one annotation, its changed byte is not passed on" "$seen"
elif grep -qE 'deny-alpha\.yaml|deny-beta\.yaml|README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; deny-alpha.yaml, deny-beta.yaml, README.md or own-rule.yaml is named over both streams: the first two match, and the two others are not judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 13: a root with no policies/ folder is refused, exit 2 (Req 7.14). A root
# mistyped, or the script run from the wrong folder, holds no carried folder
# at all; read as one that holds none, it would pass with '0 file(s) in 0
# carried folder(s)', and validation would be green over nothing. The
# refusal follows lint-governance-policy.sh, which refuses a root that is
# not a directory with one line on standard error, 'usage:
# lint-governance-policy.sh [root]: '<root>' is not a directory', and
# exit 2: nothing was judged, so neither verdict's line is printed. A fresh
# sandbox's policies/ folder is removed, so its root is there and holds
# nothing. The sandbox is read back first: the root is a directory and
# policies/ is not in it. Then standard error is exactly one line, starting
# 'usage: lint-carried.sh [root]' and holding the root as given and 'no
# policies/ folder'; standard output is empty, so no summary line and no
# annotation, and no ::error line on either stream; and exit 2
fresh
rm -r "$SB/root/policies"
run
name="a root with no policies/ folder is refused: exit 2, one usage line on standard error naming the root and saying it has no policies/ folder, nothing on standard output, no ::error line"
start="usage: lint-carried.sh [root]"
errlines=$(wc -l <"$SB/stderr")
errors=$(grep -c '^::error' <<<"$all")
if [ ! -d "$SB/root" ] || [ -e "$SB/root/policies" ]; then
  fail "$name" "the sandbox edit did not go in: the root is not a directory, or policies/ is still in it"
elif ! one_line "$(<"$SB/stderr")" "$start" "$SB/root" "no policies/ folder"; then
  fail "$name" "exit=$rc; no line of standard error starts with '$start' and holds the root '$SB/root' and 'no policies/ folder'" "$seen"
elif [ "$errlines" -ne 1 ]; then fail "$name" "exit=$rc; standard error holds $errlines lines, wanted the one refusal" "$seen"
elif [ -n "$out" ]; then fail "$name" "exit=$rc; standard output is not empty, where nothing was judged: no summary line, no annotation" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: a refusal is no annotation" "$seen"
else expect "$name" 2 "$rc" "$seen"; fi

# 14: a call with a second argument is refused, exit 2 (Req 7.14). The
# script takes one root; a word after it is a call its usage line does not
# describe, and taken in silence it would leave the caller believing it was
# read. The refusal follows lint-governance-policy.sh, which refuses more
# than one argument with the one line 'usage: lint-governance-policy.sh
# [root]' on standard error and exit 2. The call is a fresh sandbox's root,
# a root the script can judge and whose files all match, and the word
# 'extra' behind it. The sandbox is read back first: SHA256SUMS names
# deny-alpha.yaml and deny-beta.yaml alone and sha256sum finds both as
# recorded, so a script that took the root and dropped the word would
# print case 1's summary line. Then standard error is exactly the one line
# 'usage: lint-carried.sh [root]'; standard output is empty, so nothing was
# judged, no summary line and no annotation; no ::error line on either
# stream; and exit 2
fresh
run extra
name="a call with a second argument is refused: exit 2, standard error exactly 'usage: lint-carried.sh [root]', nothing on standard output, no ::error line"
usage="usage: lint-carried.sh [root]"
errors=$(grep -c '^::error' <<<"$all")
if ! matches deny-alpha.yaml deny-beta.yaml; then
  fail "$name" "the sandbox is not as written: SHA256SUMS does not name deny-alpha.yaml and deny-beta.yaml alone, or sha256sum does not find them as recorded"
elif [ "$(<"$SB/stderr")" != "$usage" ] || [ "$(wc -l <"$SB/stderr")" -ne 1 ]; then
  fail "$name" "exit=$rc; standard error is not exactly the one line '$usage'" "$seen"
elif [ -n "$out" ]; then fail "$name" "exit=$rc; standard output is not empty, where nothing may be judged: no summary line, no annotation" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: a refusal is no annotation" "$seen"
else expect "$name" 2 "$rc" "$seen"; fi

# 15: the check reads no name out of sha256sum's report (Req 7.14). The
# report is text for people, and how it writes a name is up to the
# coreutils at hand: the GitHub runner's newer one writes a name holding a
# space in single quotes, so a check that reads names out of it finds
# "'deny gamma.yaml'" where it looks for "deny gamma.yaml". In validate run
# 49712533315 on pull request #543 that is what broke case 12: the skip of a
# misnamed file missed the quoted name, and a second annotation read
# "policies/upstream-vpol/'deny gamma.yaml': differs from its recorded
# checksum". The two sandboxes below are case 12's and case 2's; each is run
# here with quoting_sha256sum first on PATH, so the report quotes the name
# whichever coreutils is at hand, and the case holds nothing about what the
# real sha256sum writes. Its first
# part: case 12's sandbox, a file named outside the set with one byte
# changed, still gives the name's annotation alone. Its second part: case
# 2's sandbox, one byte of deny-beta.yaml changed, still gives that file's
# one annotation saying it differs, so a check that stops reading the
# report must still find a changed file some other way, from sha256sum's
# exit status.
#
# The first part. The sandbox is read back as in case 12, and the stand-in
# with it: in the carried folder, the stand-in found through PATH, run as
# sha256sum --check --quiet, reports "'deny gamma.yaml': FAILED", the name
# in single quotes once, and exits 1. Then case
# 12's verdict: exit 1 and exactly one ::error line over both streams, the
# annotation of 'policies/upstream-vpol/deny gamma.yaml' holding the
# reason, 'letters, digits, dot, dash and underscore', and Req 7.14; none of
# deny-alpha.yaml, deny-beta.yaml, README.md and own-rule.yaml named;
# standard error empty; no summary line
fresh
quoting_sha256sum
cat > "$CARRIED/deny gamma.yaml" <<'EOF'
# a carried policy of the sandbox, made up, a space in its name
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: deny-gamma
EOF
(cd "$CARRIED" && sha256sum 'deny gamma.yaml' >> SHA256SUMS)
cp "$CARRIED/deny gamma.yaml" "$SB/deny gamma.yaml.before"
sed -i 's/^  name: deny-gamma$/  name: deny-gammz/' "$CARRIED/deny gamma.yaml"
run_quoting
name="the check reads no name out of sha256sum's report, a misnamed file with one byte changed: under a sha256sum that quotes the name, one annotation of 'deny gamma.yaml' with the reason and Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/deny gamma.yaml::lint-carried:"
reason="letters, digits, dot, dash and underscore"
errors=$(grep -c '^::error' <<<"$all")
quoted_report=$(cd "$CARRIED" && env PATH="$SB/bin:$PATH" sha256sum --check --quiet SHA256SUMS 2>/dev/null); quoted_rc=$?
if [ ! -f "$CARRIED/deny gamma.yaml" ] || [ "$(wc -l <"$CARRIED/SHA256SUMS")" -ne 3 ] \
  || ! [[ "$(sed -n 3p "$CARRIED/SHA256SUMS")" =~ ^[0-9a-f]{64}\ \ deny\ gamma\.yaml$ ]] \
  || ! as_recorded deny-alpha.yaml || ! as_recorded deny-beta.yaml \
  || [ "$(wc -c <"$CARRIED/deny gamma.yaml")" -ne "$(wc -c <"$SB/deny gamma.yaml.before")" ] \
  || [ "$(cmp -l "$SB/deny gamma.yaml.before" "$CARRIED/deny gamma.yaml" 2>/dev/null | wc -l)" -ne 1 ]; then
  fail "$name" "the sandbox edit did not go in: deny gamma.yaml is missing, SHA256SUMS does not hold three lines with '<sha256>  deny gamma.yaml' third and unescaped, deny-alpha.yaml or deny-beta.yaml is not as recorded, or deny gamma.yaml does not differ from its copy before the edit in exactly one byte"
elif [ "$quoted_report" != "'deny gamma.yaml': FAILED" ] || [ "$quoted_rc" -ne 1 ]; then
  fail "$name" "the stand-in is not as written: its report, found through PATH, is not \"'deny gamma.yaml': FAILED\" with exit 1" "stand-in (exit $quoted_rc): $quoted_report"
elif ! one_line "$out" "$start" "$reason" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$reason' and '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: the name of deny gamma.yaml is its one annotation, whatever sha256sum's report writes" "$seen"
elif grep -qE 'deny-alpha\.yaml|deny-beta\.yaml|README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; deny-alpha.yaml, deny-beta.yaml, README.md or own-rule.yaml is named over both streams: the first two match, and the two others are not judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# The second part. The sandbox is read back as in case 2: SHA256SUMS still
# names the two files alone, sha256sum still finds deny-alpha.yaml as
# recorded and no longer deny-beta.yaml, and deny-beta.yaml has its old size
# and differs from its copy taken before the edit in exactly one byte. Then
# exit 1 and exactly one ::error line over both streams, the annotation of
# policies/upstream-vpol/deny-beta.yaml on standard output from its start
# through the lint's name, holding 'differs' and Req 7.14; none of
# deny-alpha.yaml, README.md and own-rule.yaml named; standard error empty;
# no summary line
fresh
quoting_sha256sum
cp "$CARRIED/deny-beta.yaml" "$SB/deny-beta.yaml.before"
sed -i 's/^  name: deny-beta$/  name: deny-betz/' "$CARRIED/deny-beta.yaml"
run_quoting
name="the check reads no name out of sha256sum's report, a carried file with one byte changed: under a sha256sum that quotes names, one annotation of policies/upstream-vpol/deny-beta.yaml saying it differs, citing Req 7.14, no other file named, nothing on standard error, no summary line, exit 1"
start="::error file=policies/upstream-vpol/deny-beta.yaml::lint-carried:"
errors=$(grep -c '^::error' <<<"$all")
if ! listed deny-alpha.yaml deny-beta.yaml || ! as_recorded deny-alpha.yaml || as_recorded deny-beta.yaml \
  || [ ! -x "$SB/bin/sha256sum" ] \
  || [ "$(wc -c <"$CARRIED/deny-beta.yaml")" -ne "$(wc -c <"$SB/deny-beta.yaml.before")" ] \
  || [ "$(cmp -l "$SB/deny-beta.yaml.before" "$CARRIED/deny-beta.yaml" 2>/dev/null | wc -l)" -ne 1 ]; then
  fail "$name" "the sandbox edit did not go in: SHA256SUMS does not name the two files alone, deny-alpha.yaml is not as recorded, deny-beta.yaml still is, the stand-in is missing, or deny-beta.yaml does not differ from its copy before the edit in exactly one byte"
elif ! one_line "$out" "$start" "differs" "(Req 7.14)"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'differs' and '(Req 7.14)'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: deny-beta.yaml's changed byte is the one fault" "$seen"
elif grep -qE 'deny-alpha\.yaml|README\.md|own-rule\.yaml' <<<"$all"; then
  fail "$name" "exit=$rc; deny-alpha.yaml, README.md or own-rule.yaml is named over both streams: the first matches, and the two others are not judged" "$seen"
elif [ -s "$SB/stderr" ]; then fail "$name" "exit=$rc; standard error is not empty" "$seen"
elif grep -q '^lint-carried: ' <<<"$all"; then fail "$name" "exit=$rc; a summary line, though a fault was found" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-carried tests passed"
