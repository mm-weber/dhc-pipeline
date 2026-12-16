#!/usr/bin/env bash
# Tests for scripts/lint-products.sh, the check that holds every active
# definition to its product record (Req 7.16; task 21.6).
# Contract: lint-products.sh [root] reads the active set and the product
# records, active_set and products in <root>/catalogue-policy.yaml, and
# <root>/image/<name>/image.yaml for each active definition; root defaults to
# the repository the script sits in. A record is the entry of products keyed
# by the definition's name: {kind: compile-from-source|tarball-repackage,
# origin_proof: signed-tag|signed-commit|cross-origin-checksum}.
#   Exit 0: every active definition fits its record. One line that starts with
#     'lint-products: ' and names how many active definitions were held. No
#     ::error line.
#   Exit 1: one line per fault, on standard output, of the shape
#     ::error file=<file>::lint-products: <name>: <what is wrong> (Req 7.16)
#     <name> is the definition's name, its directory under image/, not the
#     name: line of its file. <file> is catalogue-policy.yaml for a fault of
#     the records: an active definition without its record, a record for a
#     definition outside the active set, a kind or a proof the script does not
#     know. It is image/<name>/image.yaml for a fault the definition's file
#     shows: a source address that does not fit the record's kind, or no
#     source address at all, a proof the kind does not admit, a proof stated
#     in its '# authenticity:' comment other than the record's, or none
#     stated. A definition that fits its record is not named.
#     A record commented out, as a deactivation leaves it, is no record.
#   Exit 2: nothing was judged. One line on standard error and no other, that
#     starts with '::error::lint-products: ', names the cause and cites
#     Req 7.16, and no line on standard output of the two shapes above. The
#     causes: no catalogue-policy.yaml under the root, or one that does not
#     parse as YAML; an active set that active_definitions of definition-lib.sh
#     refuses, an empty one among them, in this script's line and not the
#     reader's; a products that is no map, or a record in it that is no map;
#     an active definition whose file is not there, does not parse, or holds
#     no contents.builds to read its sources from. A check that could not run
#     reads as no verdict, neither exit 0 nor exit 1.
# Case 1 holds the first fault, an active definition without its record,
# case 2 the second, a record for a definition outside the active set,
# case 3 the third, a record that names a kind or a proof the script does not
# know, and case 4 the fourth, a source address that does not fit the
# record's kind; case 5 holds the same fault in a source whose line is
# written in a way the kind's Renovate rule does not read, its parsed value
# fitting; case 6 the fifth, a proof the kind does not admit, and case 7 the
# sixth, a proof stated in the definition's '# authenticity:' comment other
# than its record's, or none stated. Case 8 holds the causes of exit 2, one
# run each, and case 9 the fourth fault once more, in a definition whose
# files list is empty, so it names no source address at all.
#
# Every case builds its sandbox from nothing: a root that holds a fork's
# policy file, with three active definitions and their three records, and the
# three definitions under image/, each cut down to what the script reads and
# written in the shape of this repository's files. One of each kind, and one
# with each git proof: alpha compile-from-source with signed-tag, beta
# compile-from-source with signed-commit, gamma tarball-repackage with
# cross-origin-checksum. A definition's source address is the url: of its one
# file under contents.builds[].contents.files, with its '# authenticity:'
# comment on the line below; the home-url: and bug-report-url: lines on
# github.com that every definition carries are no source.
# A fault is a line of the sandbox taken away, written again or added, and
# the edit is read back as parsed YAML before the script is judged, so a
# failure says whether the edit or the script is at fault. The script runs
# with the sandbox's root as its root.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-products.sh"
FAILURES=0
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
# holds every needle. A definition on one line and its criterion on another is
# no annotation that names the definition, so needles spread over the output
# do not count.
one_line() { # output, line start, needles...
  local out="$1" start="$2" line n; shift 2
  while IFS= read -r line; do
    [[ "$line" == "$start"* ]] || continue
    for n in "$@"; do [[ "$line" == *"$n"* ]] || continue 2; done
    return 0
  done <<<"$out"
  return 1
}
# reads_as: true when the file parses as YAML and the expression holds over it, y being the file as parsed. Each edit of the sandbox is
# read back with it before the script is judged
reads_as() { # file, python expression over y
  python3 -c '
import sys, yaml
try:
    y = yaml.safe_load(open(sys.argv[1]))
    ok = bool(eval(sys.argv[2]))
except Exception:
    ok = False
sys.exit(0 if ok else 1)
' "$1" "$2"
}

# definition: one definition of the sandbox, written new in the shape of this repository's files: a title on its name: line, as the real
# files carry (so the directory, not that line, is the definition's name), its image: line, one build whose one file is the source with
# its '# authenticity:' comment on the line below, and the os-release and annotations blocks with their addresses on github.com, which
# are no source
definition() { # the directory under image/, the source address, the text of its '# authenticity:' comment
  mkdir -p "$SB/root/image/$1"
  cat > "$SB/root/image/$1/image.yaml" <<EOF
# a definition of the sandbox, cut down to what the lint reads
name: ${1^} 1.x
image: ghcr.io/acme/dhc/$1
contents:
  builds:
    - name: $1
      contents:
        files:
          - url: $2
            # authenticity: $3
            path: /src/$1
os-release:
  name: acme hardened images
  home-url: https://github.com/acme/dhc
  bug-report-url: https://github.com/acme/dhc/issues
annotations:
  org.opencontainers.image.source: https://github.com/acme/dhc
EOF
}
# policy: the sandbox's policy file, written new: the three definitions active, in a block list as the real file writes active_set,
# proofs empty as there, and the three records under products, one per line in flow style as the real file writes them. A fault in a
# record is that line taken away or written again after the call
policy() {
  cat > "$SB/root/catalogue-policy.yaml" <<'EOF'
# a policy file of the sandbox, cut down to what the lint reads
active_set:
  - alpha
  - beta
  - gamma

proofs: {}

products:
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
  beta: {kind: compile-from-source, origin_proof: signed-commit}
  gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}
EOF
}
# fresh: a sandbox whose root is a fork's repository as far as the script reads it: three active definitions, each fitting its record.
# alpha and beta build from a signed tag and a signed commit on github.com; gamma repackages a vendor's tarball from dl.grafana.com, its
# address holding the build tool's own ${target.arch}, as grafana's does
fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/root"
  policy
  definition alpha 'git+https://github.com/acme/alpha.git#v1.0.0' 'signed-tag, verified v1.0.0 (GitHub verification: valid), 2026-12-01'
  definition beta 'git+https://github.com/acme/beta.git#v2.0.0' 'signed-commit, verified v2.0.0 at 0123456789ab (GitHub verification: valid), 2026-12-01'
  # shellcheck disable=SC2016  # ${target.arch} is the definition's own expression, written as the real file writes it
  definition gamma 'https://dl.grafana.com/grafana/release/1.0.0/gamma_1.0.0_linux_${target.arch}.tar.gz' 'cross-origin-checksum, verified 1.0.0 (grafana.com versions API and dl.grafana.com sidecars agree, amd64 0123456789ab, arm64 ba9876543210), 2026-12-01'
}
# run: the script on the sandbox's root. out is its standard output alone, where the contract puts every verdict asserted here. seen is
# that with standard error behind it, each of its lines marked, and is what a failure shows: a script that is not there says so on
# standard error alone
run() {
  out=$("$LINT" "$SB/root" 2>"$SB/stderr"); rc=$?
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}
# unknown: the shape of a record that names a word the lint does not know, the fault being that definition's record line of a fresh
# sandbox written again with the kind and the proof given, and read back as parsed YAML: exit 1 and exactly one ::error line on standard
# output, the policy file's annotation of that definition from its start through the colon behind its name, holding the word and Req 7.16.
# One line and no more: a definition whose record names a word the lint does not know is not judged further, so the checks of its source
# and of its stated proof (slices 1.5 to 1.7) add no line for it. The word is the one fault, and the fix is in the record. The two other
# definitions fit their records and are not named
unknown() { # name, the definition, the kind written into its record, the proof written into its record, the word the lint does not know
  local name="$1" def="$2" kind="$3" proof="$4" word="$5" start="::error file=catalogue-policy.yaml::lint-products: $2: " errors others
  others=$(printf '%s\n' alpha beta gamma | grep -vx -- "$def" | paste -sd'|')
  fresh; sed -i "s|^  $def: {.*}\$|  $def: {kind: $kind, origin_proof: $proof}|" "$SB/root/catalogue-policy.yaml"
  run
  errors=$(grep -c '^::error' <<<"$out")
  if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products'] == dict({'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': {'kind': 'compile-from-source', 'origin_proof': 'signed-commit'}, 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}, $def={'kind': '$kind', 'origin_proof': '$proof'})"; then
    fail "$name" "the sandbox edit did not go in: $def's record is not {kind: $kind, origin_proof: $proof}, or the active set or another record changed with it"
  elif ! one_line "$out" "$start" "$word" "Req 7.16"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$word' and 'Req 7.16'" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: the word is the one fault of $def, which is not judged further, and the two others fit their records" "$seen"
  elif grep -qwE -- "$others" <<<"$out"; then fail "$name" "exit=$rc; ${others/|/ or }, which fit their records, is named on standard output" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}
# SOURCES: a definition's source addresses as reads_as sees them, the url: of each file under contents.builds[].contents.files, in order.
# OS_RELEASE: its os-release block as fresh writes it, the home-url: and bug-report-url: lines on github.com
SOURCES="[f['url'] for b in y['contents']['builds'] for f in b['contents']['files']]"
OS_RELEASE="{'name': 'acme hardened images', 'home-url': 'https://github.com/acme/dhc', 'bug-report-url': 'https://github.com/acme/dhc/issues'}"
# misfit: the shape of a source address that does not fit its record's kind, the fault made in the definition's file of a fresh sandbox
# before the call and read back first: the file parses, its sources are the ones given and its os-release block is as written. Then
# exit 1 and exactly one ::error line on standard output, the annotation of that definition's own file, where the address stands, from
# its start through the colon behind its name, holding the address and the kind it does not fit, and Req 7.16. One line and no more: the
# records are as written, so the definition's proof stays admitted by its kind and equal to its comment, and the two other definitions
# fit their records and are not named
misfit() { # name, the definition, its kind, the address that does not fit, the definition's sources as its file now holds them...
  local name="$1" def="$2" kind="$3" address="$4" start="::error file=image/$2/image.yaml::lint-products: $2: " errors others sources
  shift 4
  sources=$(printf "'%s', " "$@")
  others=$(printf '%s\n' alpha beta gamma | grep -vx -- "$def" | paste -sd'|')
  run
  errors=$(grep -c '^::error' <<<"$out")
  if ! reads_as "$SB/root/image/$def/image.yaml" "$SOURCES == [${sources%, }] and y['os-release'] == $OS_RELEASE"; then
    fail "$name" "the sandbox edit did not go in: image/$def/image.yaml does not hold the sources ${sources%, }, or its os-release block changed"
  elif ! one_line "$out" "$start" "$address" "$kind" "Req 7.16"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$address', '$kind' and 'Req 7.16'" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: one address that does not fit, and the two others fit their records" "$seen"
  elif grep -qwE -- "$others" <<<"$out"; then fail "$name" "exit=$rc; ${others/|/ or }, which fit their records, is named on standard output" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}
# unadmitted: the shape of a proof of origin its record's kind does not admit, the fault being one definition of a fresh sandbox given the
# proof twice: its record line written again with its kind and the proof, and the class of its '# authenticity:' comment, the first word
# after the colon, written again with the proof, the rest of the comment left as fresh writes it. Both, so the comment states the record's
# proof: a comment that states another is the sixth fault (slice 1.7), which must not be what fails here. Each edit is read back first: the
# policy file as parsed YAML, that definition's record the kind and the proof given and the active set and the other records as written;
# the definition's file as parsed YAML, its source the one given and its os-release block as written; and its comment's class as
# authenticity_class of definition-lib.sh reads it, the reader of the update scripts and the daily origin check. Then exit 1 and exactly
# one ::error line on standard output, the annotation of that definition's own file, where the comment states the proof, from its start
# through the colon behind its name, holding the proof and the kind that does not admit it, and Req 7.16. One line and no more: the source
# fits the kind and the comment states the record's proof, and the two other definitions fit their records and are not named
unadmitted() { # name, the definition, its kind, the proof written into its record and its comment, its source as fresh writes it
  local name="$1" def="$2" kind="$3" proof="$4" source="$5" start="::error file=image/$2/image.yaml::lint-products: $2: " file class errors others
  others=$(printf '%s\n' alpha beta gamma | grep -vx -- "$def" | paste -sd'|')
  fresh; file="$SB/root/image/$def/image.yaml"
  sed -i "s|^  $def: {.*}\$|  $def: {kind: $kind, origin_proof: $proof}|" "$SB/root/catalogue-policy.yaml"
  sed -i "s|^\(            # authenticity: \)[a-z-]*,|\1$proof,|" "$file"
  # shellcheck disable=SC2016  # $1 and $2 are the inner shell's, the library's folder and the definition's file
  class=$(bash -c '. "$1/definition-lib.sh"; authenticity_class "$2"' _ "$HERE" "$file")
  run
  errors=$(grep -c '^::error' <<<"$out")
  if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products'] == dict({'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': {'kind': 'compile-from-source', 'origin_proof': 'signed-commit'}, 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}, $def={'kind': '$kind', 'origin_proof': '$proof'})"; then
    fail "$name" "the sandbox edit did not go in: $def's record is not {kind: $kind, origin_proof: $proof}, or the active set or another record changed with it"
  elif ! reads_as "$file" "$SOURCES == ['$source'] and y['os-release'] == $OS_RELEASE" || [ "$class" != "$proof" ]; then
    fail "$name" "the sandbox edit did not go in: image/$def/image.yaml's '# authenticity:' comment states '$class', not '$proof', or its source is not '$source', or its os-release block changed"
  elif ! one_line "$out" "$start" "$proof" "$kind" "Req 7.16"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$proof', '$kind' and 'Req 7.16'" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: one proof the kind does not admit, the source fitting and the comment stating the record's proof, and the two others fit their records" "$seen"
  elif grep -qwE -- "$others" <<<"$out"; then fail "$name" "exit=$rc; ${others/|/ or }, which fit their records, is named on standard output" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}
# misstated: the shape of a proof stated in a definition's '# authenticity:' comment other than its record's, the fault made in the
# definition's file of a fresh sandbox before the call, its comment's line written again or taken away, the records as fresh writes them.
# Each edit is read back first, as unadmitted reads its own: the policy file as parsed YAML, the active set and the three records as
# written, so each kind admits its record's proof; the definition's file as parsed YAML, its source the one given and its os-release block
# as written, so the source fits its kind; and its comment's class as authenticity_class of definition-lib.sh reads it, the class given,
# empty for a definition with no comment. Then exit 1 and exactly one ::error line on standard output, the annotation of that
# definition's own file, where the comment stands or is missing, from its start through the colon behind its name, holding the words
# given and Req 7.16. One line and no more: the comment is the one fault, and the two other definitions fit their records and are not named
misstated() { # name, the definition, the class its comment states (empty: no comment), its source as fresh writes it, the words the line holds...
  local name="$1" def="$2" stated="$3" source="$4" start="::error file=image/$2/image.yaml::lint-products: $2: " file class errors others words
  shift 4
  words=$(printf "'%s', " "$@")
  others=$(printf '%s\n' alpha beta gamma | grep -vx -- "$def" | paste -sd'|')
  file="$SB/root/image/$def/image.yaml"
  # shellcheck disable=SC2016  # $1 and $2 are the inner shell's, the library's folder and the definition's file
  class=$(bash -c '. "$1/definition-lib.sh"; authenticity_class "$2"' _ "$HERE" "$file")
  run
  errors=$(grep -c '^::error' <<<"$out")
  if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products'] == {'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': {'kind': 'compile-from-source', 'origin_proof': 'signed-commit'}, 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}"; then
    fail "$name" "the sandbox edit did not go in: the active set or a record changed, where the comment alone was to change"
  elif ! reads_as "$file" "$SOURCES == ['$source'] and y['os-release'] == $OS_RELEASE" || [ "$class" != "$stated" ]; then
    fail "$name" "the sandbox edit did not go in: image/$def/image.yaml's '# authenticity:' comment states '${class:-no class}', not '${stated:-no class}', or its source is not '$source', or its os-release block changed"
  elif ! one_line "$out" "$start" "$@" "Req 7.16"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds ${words%, } and 'Req 7.16'" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: the comment is the one fault, the record's proof admitted by its kind and the source fitting, and the two others fit their records" "$seen"
  elif grep -qwE -- "$others" <<<"$out"; then fail "$name" "exit=$rc; ${others/|/ or }, which fit their records, is named on standard output" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}
# cannot_judge: the shape of a root the lint cannot judge, modelled on the one of lint-definition-registry_test.sh, the fault made on a
# fresh sandbox and read back before the call: exit 2, exactly one line on standard error, the refusal, that starts with its start and
# holds every needle and Req 7.16, and on standard output no line of either verdict's shape, an annotation or the all-green line. Exit 2
# alone is not enough: the library's reader of the active set refuses in its own words with exit 2 too, and a script that falls over
# on what it cannot read may exit 2 with a message that names no cause. One line alone: a Python trace beside the refusal is a script
# that fell over and then spoke, not one that refused
cannot_judge() { # name, needles of the refusal's line...
  local name="$1" start="::error::lint-products: " lines verdicts needles; shift
  needles=$(printf "'%s', " "$@")
  run
  lines=$(grep -c '' "$SB/stderr")
  verdicts=$(grep -cE '^(::error|lint-products: )' <<<"$out")
  if ! one_line "$(<"$SB/stderr")" "$start" "$@" "Req 7.16"; then
    fail "$name" "exit=$rc; no line of standard error starts with '$start' and holds ${needles%, } and 'Req 7.16'" "$seen"
  elif [ "$lines" -ne 1 ]; then fail "$name" "exit=$rc; $lines lines on standard error, wanted 1: the refusal and nothing else" "$seen"
  elif [ "$verdicts" -ne 0 ]; then fail "$name" "exit=$rc; $verdicts lines of standard output read as a verdict, where nothing could be judged" "$seen"
  else expect "$name" 2 "$rc" "$seen"; fi
}

# 1: an active definition without its product record fails by name, and a root whose active definitions all fit their records passes (Req 7.16).
# the three as fresh writes them: one of each kind and one with each git proof, every source fitting its kind and every stated proof its
# record's. A lint that takes any of them for a fault fails here, and so does one that holds nothing and says so with no count
fresh
run
name="three active definitions that fit their records pass: the all-green line naming the 3 held, no ::error line"
green=$(grep -c '^lint-products: ' <<<"$out")
if grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where every active definition fits its record" "$seen"
elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-products: ', wanted 1" "$seen"
elif ! grep '^lint-products: ' <<<"$out" | grep -qw 3; then fail "$name" "exit=$rc; the line that starts with 'lint-products: ' does not name the number 3, the active definitions held" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi
# beta's record taken away, its one line: beta stays in the active set, and alpha and gamma keep their records as written. A missing record
# is a fault of the records, so the annotation's file is the policy file. One line and no more: alpha and gamma fit theirs and are not named
fresh; sed -i '/^  beta: /d' "$SB/root/catalogue-policy.yaml"
run
name="an active definition without its product record fails by name: one annotation with the policy file, beta, 'product record' and Req 7.16, alpha and gamma not named"
start="::error file=catalogue-policy.yaml::lint-products: beta: "
errors=$(grep -c '^::error' <<<"$out")
if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products'] == {'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}"; then
  fail "$name" "the sandbox edit did not go in: beta still has its record, or the active set or another record changed with it"
elif ! one_line "$out" "$start" "product record" "Req 7.16"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'product record' and 'Req 7.16'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: one record missing, and alpha and gamma, which fit theirs, are not named" "$seen"
elif grep -qwE 'alpha|gamma' <<<"$out"; then fail "$name" "exit=$rc; alpha or gamma, whose records are there, is named on standard output" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 2: a record for a definition outside the active set fails by name, and a deactivation that comments the record out where it stands passes (Req 7.16).
# the record follows the active set, as a functional proof does (Req 5.10): a kind exists for tracking, and Renovate and the daily origin
# check reach active definitions alone, so a record for an inactive one describes machinery nothing runs. gamma is deactivated twice over
# a fresh sandbox, its line taken out of active_set; its directory stays under image/, as a deactivated definition's does
# the deactivation that forgot the record: gamma's record stays as written. A stray record is a fault of the records, so the annotation's
# file is the policy file, and its line says why: gamma is outside the active set. One line and no more: alpha and beta are not named
fresh; sed -i '/^  - gamma$/d' "$SB/root/catalogue-policy.yaml"
run
name="a record for a definition outside the active set fails by name: one annotation with the policy file, gamma, 'active set' and Req 7.16, alpha and beta not named"
start="::error file=catalogue-policy.yaml::lint-products: gamma: "
errors=$(grep -c '^::error' <<<"$out")
if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta'] and y['products'] == {'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': {'kind': 'compile-from-source', 'origin_proof': 'signed-commit'}, 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}"; then
  fail "$name" "the sandbox edit did not go in: gamma is still in the active set, or alpha or beta left it, or a record changed with it"
elif ! one_line "$out" "$start" "active set" "Req 7.16"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'active set' and 'Req 7.16'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: one stray record, and alpha and beta, active with their records, are not named" "$seen"
elif grep -qwE 'alpha|beta' <<<"$out"; then fail "$name" "exit=$rc; alpha or beta, active with their records, is named on standard output" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi
# the guard, the deactivation as the owner practises it (2026-12-11): gamma's record line made a comment where it stands, with the date
# and the pull request, so the earlier record can be compared with the definition when it returns. A comment is no record: it neither
# fails nor passes anything by itself, and this run holds that the lint does not read it as one. Passes before the change and must after:
# a lint that closes case 2's first run by finding gamma's name anywhere in the file fails here
commented='  # gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}  inactive since 2026-12-01, #1'
fresh; sed -i '/^  - gamma$/d' "$SB/root/catalogue-policy.yaml"
sed -i "s|^  gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}\$|$commented|" "$SB/root/catalogue-policy.yaml"
run
name="a deactivation that comments the record out where it stands passes, a comment being no record: the all-green line naming the 2 held, no ::error line"
green=$(grep -c '^lint-products: ' <<<"$out")
if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta'] and y['products'] == {'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': {'kind': 'compile-from-source', 'origin_proof': 'signed-commit'}}" \
  || ! grep -qxF -- "$commented" "$SB/root/catalogue-policy.yaml"; then
  fail "$name" "the sandbox edit did not go in: gamma is still in the active set or still has its record, alpha or beta changed, or gamma's record is not the comment where it stood"
elif grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where the two active definitions fit their records and gamma's record is a comment" "$seen"
elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-products: ', wanted 1" "$seen"
elif ! grep '^lint-products: ' <<<"$out" | grep -qw 2; then fail "$name" "exit=$rc; the line that starts with 'lint-products: ' does not name the number 2, the active definitions held" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 3: a record that names a kind or a proof of origin the lint does not know fails by the definition's name and the word (Req 7.16).
# the schema refuses such a word at its key too, but validate runs the schema lint and this lint as separate steps, and this lint runs
# alone as well, so it names the word by the definition itself. The words it knows: the kinds compile-from-source and tarball-repackage,
# the proofs signed-tag, signed-commit and cross-origin-checksum. A kind not yet built is a refusal, never a silent pass: July's event,
# a kind no Renovate rule saw, is this fault
# a kind: vendor-tarball, RFC 0003's sketch word for gamma's kind, which the owner did not take; gamma's proof stays one the lint knows
unknown "a record whose kind is a word the lint does not know fails by name: one annotation with the policy file, gamma, 'vendor-tarball' and Req 7.16, alpha and beta not named" gamma vendor-tarball cross-origin-checksum vendor-tarball
# a proof: signed-blob, a class no daily origin check verifies; alpha's kind stays one the lint knows
unknown "a record whose proof of origin is a word the lint does not know fails by name: one annotation with the policy file, alpha, 'signed-blob' and Req 7.16, beta and gamma not named" alpha compile-from-source signed-blob signed-blob

# 4: a source address that does not fit its record's kind fails by the definition's name and the address (Req 7.16).
# July's event (ADR 0002): grafana's download address had a shape no Renovate rule matched, so its pin sat at 13.0.4 while 13.1.1
# shipped, and nothing failed. The kind fixes which addresses its Renovate rule and its daily origin check reach: compile-from-source a
# git source on github.com, git+https://github.com/<owner>/<repo>.git#<ref>; tarball-repackage an https:// address on dl.grafana.com.
# An address outside them is one no rule sees and no check verifies. A second vendor's finished program is a new kind, as ADR 0002 and
# RFC 0003 say: its addresses and its version statement are a kind's code, not a record's data. Each fault is one change to one
# definition's file; the records stay as fresh writes them
# a git source on another host: the pin lint accepts it, a git source on any host, but Renovate's source rule reads github.com alone
fresh; sed -i 's|^          - url: .*$|          - url: git+https://gitlab.com/acme/alpha.git#v1.0.0|' "$SB/root/image/alpha/image.yaml"
misfit "a compile-from-source definition whose git source is on another host than github.com fails by name: one annotation with its file, the address, the kind and Req 7.16, beta and gamma not named" \
  alpha compile-from-source 'git+https://gitlab.com/acme/alpha.git#v1.0.0' 'git+https://gitlab.com/acme/alpha.git#v1.0.0'
# a second vendor's finished program from its own site: a new kind, not tarball-repackage, whose rule and check know dl.grafana.com alone
# shellcheck disable=SC2016  # ${target.arch} is the definition's own expression, written as the real file writes it
gamma_elsewhere='https://downloads.example.com/gamma/1.0.0/gamma_1.0.0_linux_${target.arch}.tar.gz'
fresh; sed -i "s|^          - url: .*\$|          - url: $gamma_elsewhere|" "$SB/root/image/gamma/image.yaml"
misfit "a tarball-repackage definition whose tarball is not on dl.grafana.com fails by name: one annotation with its file, the address, the kind and Req 7.16, alpha and beta not named" \
  gamma tarball-repackage "$gamma_elsewhere" "$gamma_elsewhere"
# every source is held, not the first: alpha gains a second file on another host, its first source and its comment as written. A lint
# that reads one source alone, as source_repository in definition-lib.sh reads the first git source on github.com, passes this one
fresh; sed -i 's|^            path: /src/alpha$|&\n          - url: git+https://gitlab.com/acme/extra.git#v1.0.0\n            path: /src/extra|' "$SB/root/image/alpha/image.yaml"
misfit "a definition's second source that does not fit its kind fails by name, its first fitting: one annotation with its file, the second address, the kind and Req 7.16, beta and gamma not named" \
  alpha compile-from-source 'git+https://gitlab.com/acme/extra.git#v1.0.0' 'git+https://github.com/acme/alpha.git#v1.0.0' 'git+https://gitlab.com/acme/extra.git#v1.0.0'
# the guard: home-url: and bug-report-url: are no sources, so moved off github.com they fail nothing. Passes before the change and must
# after: a lint that takes every address of the file for a source and asks only for the host passes the fresh sandbox, whose two lines
# are on github.com, and fails here (one that asks for the git+ shape fails case 1's first run already)
fresh; sed -i 's|^  home-url: https://github.com/acme/dhc$|  home-url: https://gitlab.com/acme/dhc|; s|^  bug-report-url: https://github.com/acme/dhc/issues$|  bug-report-url: https://gitlab.com/acme/dhc/issues|' "$SB/root/image/alpha/image.yaml"
run
name="a definition whose home-url: and bug-report-url: are on another host than github.com passes, those being no sources: the all-green line naming the 3 held, no ::error line"
green=$(grep -c '^lint-products: ' <<<"$out")
if ! reads_as "$SB/root/image/alpha/image.yaml" "$SOURCES == ['git+https://github.com/acme/alpha.git#v1.0.0'] and y['os-release'] == {'name': 'acme hardened images', 'home-url': 'https://gitlab.com/acme/dhc', 'bug-report-url': 'https://gitlab.com/acme/dhc/issues'}"; then
  fail "$name" "the sandbox edit did not go in: alpha's home-url: and bug-report-url: are not on gitlab.com, or its source changed"
elif grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where every active definition fits its record and only alpha's home-url: and bug-report-url: moved" "$seen"
elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-products: ', wanted 1" "$seen"
elif ! grep '^lint-products: ' <<<"$out" | grep -qw 3; then fail "$name" "exit=$rc; the line that starts with 'lint-products: ' does not name the number 3, the active definitions held" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 5: a source whose line its kind's Renovate rule does not read fails by name, though its parsed value fits the kind (Req 7.16).
# Renovate's regex managers read the file's text, and the parsed YAML drops a quote. The source manager's match string takes a quote
# before the address (renovate.json5:84, url:\s*["']?git\+https://github\.com/...); the grafana manager's takes none
# (renovate.json5:124, url:\s*https://dl\.grafana\.com/...), and refresh-grafana.sh:70 finds no url line in a quoted one either. A
# grafana address in quotes is one no rule reads and no update script rewrites, while its parsed value fits tarball-repackage: July's
# silence through a quote, and FR-4's fault. Each fault is one change to one definition's file: its url: line written again with the
# address in double quotes, read back as parsed YAML and as text, since the parsed YAML cannot show a quote
# gamma's address in double quotes, the address itself as written. One line and no more: alpha and beta are not named
fresh; sed -i 's|^          - url: \(.*\)$|          - url: "\1"|' "$SB/root/image/gamma/image.yaml"
run
name="a tarball-repackage source written in quotes, which the grafana rule does not read, fails by name: one annotation with its file, the address and Req 7.16, alpha and beta not named"
# shellcheck disable=SC2016  # ${target.arch} is the definition's own expression, written as the real file writes it
address='https://dl.grafana.com/grafana/release/1.0.0/gamma_1.0.0_linux_${target.arch}.tar.gz'
start="::error file=image/gamma/image.yaml::lint-products: gamma: "
errors=$(grep -c '^::error' <<<"$out")
if ! reads_as "$SB/root/image/gamma/image.yaml" "$SOURCES == ['$address'] and y['os-release'] == $OS_RELEASE" \
  || ! grep -qxF -- "          - url: \"$address\"" "$SB/root/image/gamma/image.yaml"; then
  fail "$name" "the sandbox edit did not go in: gamma's source is not '$address', its os-release block changed, or its url: line does not hold the address in double quotes"
elif ! one_line "$out" "$start" "$address" "Req 7.16"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$address' and 'Req 7.16'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: one source no rule reads, and alpha and beta fit their records" "$seen"
elif grep -qwE 'alpha|beta' <<<"$out"; then fail "$name" "exit=$rc; alpha or beta, which fit their records, is named on standard output" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi
# the guard: alpha's git address in double quotes. The source manager's match string takes a quote (renovate.json5:84, ["']?), so
# Renovate reads it. Passes before the change and must after: a lint that refuses every quoted source, rather than mirroring each kind's
# rule, fails here
fresh; sed -i 's|^          - url: \(.*\)$|          - url: "\1"|' "$SB/root/image/alpha/image.yaml"
run
name="a compile-from-source source written in quotes, which the source rule reads, passes: the all-green line naming the 3 held, no ::error line"
green=$(grep -c '^lint-products: ' <<<"$out")
if ! reads_as "$SB/root/image/alpha/image.yaml" "$SOURCES == ['git+https://github.com/acme/alpha.git#v1.0.0'] and y['os-release'] == $OS_RELEASE" \
  || ! grep -qxF -- '          - url: "git+https://github.com/acme/alpha.git#v1.0.0"' "$SB/root/image/alpha/image.yaml"; then
  fail "$name" "the sandbox edit did not go in: alpha's source is not git+https://github.com/acme/alpha.git#v1.0.0, its os-release block changed, or its url: line does not hold the address in double quotes"
elif grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where every active definition fits its record and alpha's git address is in quotes the source rule reads" "$seen"
elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-products: ', wanted 1" "$seen"
elif ! grep '^lint-products: ' <<<"$out" | grep -qw 3; then fail "$name" "exit=$rc; the line that starts with 'lint-products: ' does not name the number 3, the active definitions held" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

# 6: a proof of origin its record's kind does not admit fails by the definition's name, the proof and the kind (Req 7.16).
# a kind admits the classes its daily origin check verifies (check-authenticity.sh:100-148): compile-from-source signed-tag and
# signed-commit, which GitHub's verification answers for a tag or a commit; tarball-repackage cross-origin-checksum, the checksum
# sidecar and the version statement agreeing. Another class sends the daily check down the other kind's road, where it finds nothing to
# verify: a git source has no per-architecture tarball to cross-check (:126), a tarball no git ref (:102). So the check fails on main
# after the merge, every day, and this lint names the fault at the pull request. lint-pins.sh refuses a class that does not fit the
# source's shape too, but by the definition's comment (:566-578), not by the record. The fault shows in the definition's file, where
# its comment states the proof, so the annotation's file is the definition's. Each run gives one definition the proof in its record and
# in its comment alike, its source as written: the source fits the kind and the comment equals the record, so the proof is the one fault
# alpha, compile-from-source, given cross-origin-checksum: a git source with no tarball for the cross-origin check to read
unadmitted "a compile-from-source definition whose record and comment name cross-origin-checksum fails by name: one annotation with its file, the proof, the kind and Req 7.16, beta and gamma not named" \
  alpha compile-from-source cross-origin-checksum 'git+https://github.com/acme/alpha.git#v1.0.0'
# gamma, tarball-repackage, given signed-tag: a tarball with no tag for GitHub's verification to answer
# shellcheck disable=SC2016  # ${target.arch} is the definition's own expression, written as the real file writes it
unadmitted "a tarball-repackage definition whose record and comment name signed-tag fails by name: one annotation with its file, the proof, the kind and Req 7.16, alpha and beta not named" \
  gamma tarball-repackage signed-tag 'https://dl.grafana.com/grafana/release/1.0.0/gamma_1.0.0_linux_${target.arch}.tar.gz'

# 7: a proof of origin stated in a definition's '# authenticity:' comment other than its record's fails by the definition's name and both proofs, and no comment fails as stating no proof (Req 7.16).
# the comment stays where the update scripts write it, with what was verified and when, and the record holds it (the owner's choice A).
# A refresh reads the class from the comment, verifies that class and writes the same class back (refresh-definition.sh:77-87 and :125,
# refresh-grafana.sh:208-218 and :272), so a comment and a record that differ are a hand edit on one side, the class changed in the one
# and not the other. And the daily origin check verifies the comment's class (check-authenticity.sh:98), so a record that differs
# claims a proof nothing verifies. The record and the comment move together. The class is read as authenticity_class reads it
# (definition-lib.sh:405-412): the first word after 'authenticity:' on the first such line. A definition without the comment is refused
# by lint-pins.sh today (:665); here it is named as stating no proof. The records stay as fresh writes them, so each kind admits its
# record's proof and each source fits: the comment is the one fault
# beta's comment states signed-tag, its record signed-commit. compile-from-source admits both, so the difference alone can fail: a lint
# that holds the comment only to the kind passes this one
fresh; sed -i 's|^\(            # authenticity: \)signed-commit,|\1signed-tag,|' "$SB/root/image/beta/image.yaml"
misstated "a definition whose comment states signed-tag where its record says signed-commit fails by name: one annotation with its file, both proofs and Req 7.16, alpha and gamma not named" \
  beta signed-tag 'git+https://github.com/acme/beta.git#v2.0.0' signed-tag signed-commit
# alpha's '# authenticity:' line taken away, its record signed-tag: authenticity_class reads no class, and the annotation names the
# missing comment and the record's proof, so the line tells the reader which class to write back. A lint that compares a class only
# when it finds one passes this one
fresh; sed -i '/^            # authenticity: /d' "$SB/root/image/alpha/image.yaml"
misstated "a definition with no '# authenticity:' comment fails by name as stating no proof: one annotation with its file, 'authenticity', the record's proof and Req 7.16, beta and gamma not named" \
  alpha '' 'git+https://github.com/acme/alpha.git#v1.0.0' authenticity signed-tag

# 8: a root the lint cannot judge gives exit 2 with its own refusal, and no verdict (Req 7.16).
# validate runs the schema lint and this lint as separate steps, and this lint runs alone as well, so it meets a policy file or a
# definition file the schema or the build would refuse, and refuses it itself. A check that could not run must not read as a verdict:
# exit 0 would pass a root nobody held, and exit 1 would read as definitions judged and named. Each run is one fault on a fresh sandbox,
# read back before the lint is judged, a missing file as missing. The parser's own words are not pinned, and the cause is named in
# this lint's words, not left to the reader it calls or to a trace
# no policy file under the root: no active set and no records to read. Today active_definitions of definition-lib.sh refuses in its
# own words, '::error::active_definitions: ', which is that reader's refusal and not this lint's
fresh; rm "$SB/root/catalogue-policy.yaml"
name="no catalogue-policy.yaml under the root: exit 2, one refusal on standard error that names the file and cites Req 7.16, no verdict"
if [ -e "$SB/root/catalogue-policy.yaml" ] || [ ! -f "$SB/root/image/alpha/image.yaml" ]; then
  fail "$name" "the sandbox edit did not go in: catalogue-policy.yaml is still under the root, or the definitions are not"
else cannot_judge "$name" "catalogue-policy.yaml"; fi
# a policy file that does not parse as YAML, beta's record a flow map never closed: today the reader of the active set ends in the
# parser's trace and exit 1, a verdict's exit with no verdict behind it
fresh; sed -i 's|^  beta: {kind: compile-from-source, origin_proof: signed-commit}$|  beta: {kind: compile-from-source, origin_proof: signed-commit|' "$SB/root/catalogue-policy.yaml"
name="a catalogue-policy.yaml that does not parse as YAML: exit 2, one refusal on standard error that names the file and says it does not parse, no verdict"
if reads_as "$SB/root/catalogue-policy.yaml" "True" \
  || ! grep -qxF -- '  beta: {kind: compile-from-source, origin_proof: signed-commit' "$SB/root/catalogue-policy.yaml"; then
  fail "$name" "the sandbox edit did not go in: the policy file still parses, or beta's record is not the flow map without its closing brace"
else cannot_judge "$name" "catalogue-policy.yaml" "does not parse"; fi
# an empty active set, the three names taken out and active_set: [] in their place, the records as written: active_definitions refuses
# it (Req 1.13), and today in its own words, '::error file=catalogue-policy.yaml::active_definitions: '. The run is there so that every
# refusal of the active-set reader becomes this lint's own line, and the contract has one shape of exit 2: a lint that checks the policy
# file and the definition files before it calls the reader closes the runs above and below, and still lets this one through in the
# reader's words
fresh; sed -i '/^  - alpha$/d; /^  - beta$/d; /^  - gamma$/d; s|^active_set:$|active_set: []|' "$SB/root/catalogue-policy.yaml"
name="an empty active set, which the reader of the active set refuses: exit 2, one refusal on standard error in this lint's words that names active_set, no verdict"
if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == [] and y['products'] == {'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': {'kind': 'compile-from-source', 'origin_proof': 'signed-commit'}, 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}"; then
  fail "$name" "the sandbox edit did not go in: active_set is not the empty list, or a record changed with it"
else cannot_judge "$name" "active_set"; fi
# products written as a list of the three names: no record to read. Today .items() ends in AttributeError and exit 1; a lint that
# walked the list instead would read three names as three definitions with their records, each with no kind and no proof
fresh; sed -i '/^products:$/,$ s|^  \([a-z]*\): {.*}$|  - \1|' "$SB/root/catalogue-policy.yaml"
name="a products that is a list of names: exit 2, one refusal on standard error that names products and says it is no map, no verdict"
if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products'] == ['alpha', 'beta', 'gamma']"; then
  fail "$name" "the sandbox edit did not go in: products is not the list of the three names, or the active set changed with it"
else cannot_judge "$name" "products" "no map"; fi
# beta's record a bare word, its kind with no key: today record.get ends in AttributeError and exit 1; a lint that read the word as
# the kind would judge a record with no proof, and name a fault the record does not have
fresh; sed -i 's|^  beta: {.*}$|  beta: compile-from-source|' "$SB/root/catalogue-policy.yaml"
name="a record that is a bare word, beta: compile-from-source: exit 2, one refusal on standard error that names beta's record and says it is no map, no verdict"
if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products'] == {'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': 'compile-from-source', 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}"; then
  fail "$name" "the sandbox edit did not go in: beta's record is not the bare word compile-from-source, or the active set or another record changed with it"
else cannot_judge "$name" "beta" "record" "no map"; fi
# alpha's definition file taken away, alpha staying in the active set with its record: no source and no comment to read. Today
# active_definitions refuses in its own words, on the policy file (Req 1.19), and not in this lint's
fresh; rm "$SB/root/image/alpha/image.yaml"
name="an active definition whose file is not there: exit 2, one refusal on standard error that names image/alpha/image.yaml, no verdict"
if [ -e "$SB/root/image/alpha/image.yaml" ] \
  || ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products']['alpha'] == {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}"; then
  fail "$name" "the sandbox edit did not go in: image/alpha/image.yaml is still there, or alpha left the active set or lost its record"
else cannot_judge "$name" "image/alpha/image.yaml"; fi
# gamma's definition file that does not parse as YAML, its image: line a flow sequence never closed: today alpha and beta are judged
# first and fit, then gamma's read ends in the parser's trace and exit 1
fresh; sed -i 's|^image: ghcr.io/acme/dhc/gamma$|image: [ghcr.io/acme/dhc/gamma|' "$SB/root/image/gamma/image.yaml"
name="an active definition whose file does not parse as YAML: exit 2, one refusal on standard error that names image/gamma/image.yaml and says it does not parse, no verdict"
if reads_as "$SB/root/image/gamma/image.yaml" "True" \
  || ! grep -qxF -- 'image: [ghcr.io/acme/dhc/gamma' "$SB/root/image/gamma/image.yaml"; then
  fail "$name" "the sandbox edit did not go in: image/gamma/image.yaml still parses, or its image: line is not the flow sequence without its closing bracket"
else cannot_judge "$name" "image/gamma/image.yaml" "does not parse"; fi
# alpha's contents cut down to a packages list, its builds gone and so its sources, its '# authenticity:' comment kept and moved to
# the contents level, so the missing builds is the one fault. Today y["contents"]["builds"] ends in KeyError and exit 1; a lint that
# read a missing builds as no source would pass a definition whose sources it never saw
fresh; sed -i '/^  builds:$/,/^            path: \/src\/alpha$/{/# authenticity:/!d}; s|^contents:$|contents:\n  packages:\n    - ca-certificates|; s|^            # authenticity:|  # authenticity:|' "$SB/root/image/alpha/image.yaml"
# shellcheck disable=SC2016  # $1 and $2 are the inner shell's, the library's folder and the definition's file
class=$(bash -c '. "$1/definition-lib.sh"; authenticity_class "$2"' _ "$HERE" "$SB/root/image/alpha/image.yaml")
name="an active definition with no contents.builds to read its sources from: exit 2, one refusal on standard error that names image/alpha/image.yaml and contents.builds, no verdict"
if ! reads_as "$SB/root/image/alpha/image.yaml" "y['contents'] == {'packages': ['ca-certificates']} and y['os-release'] == $OS_RELEASE" || [ "$class" != signed-tag ]; then
  fail "$name" "the sandbox edit did not go in: alpha's contents is not the packages list alone, its os-release block changed, or its '# authenticity:' comment states '${class:-no class}', not 'signed-tag'"
else cannot_judge "$name" "image/alpha/image.yaml" "contents.builds"; fi

# 9: a definition that names no source address at all fails by name and its kind, a fault of the definition and not a file the lint cannot read (Req 7.16).
# a kind is how a definition's software arrives: its Renovate rule reads the source address for a new version, and its daily check
# verifies the origin there. A definition whose one build holds files: [] is read whole, so the lint can judge it, but it names no
# source address its kind's rule could read. Every source fits its kind then holds over nothing, and the lint passes it, while its
# Renovate rule reads nothing from it and no new version is ever noticed: July's silence (ADR 0002), by omission this time and not by
# an address of the wrong shape. The daily origin check finds no git ref to verify (check-authenticity.sh:102), but on main, after the
# merge; this lint names it at the pull request. It is a fault of the definition, exit 1 naming it, and not a file the lint cannot
# read: a definition with no contents.builds leaves its sources unread, exit 2 (case 8)
# alpha's one build with files: [], its one entry taken away. Its '# authenticity:' comment went with the entry and is moved to the
# build's contents level, as case 8's last run moves it, so the comment states the record's proof and is no second fault; the records
# stay as written. One line and no more: beta and gamma fit their records and are not named
fresh; sed -i 's|^        files:$|        files: []|; /^          - url: /d; /^            path: \/src\/alpha$/d; s|^            # authenticity:|        # authenticity:|' "$SB/root/image/alpha/image.yaml"
# shellcheck disable=SC2016  # $1 and $2 are the inner shell's, the library's folder and the definition's file
class=$(bash -c '. "$1/definition-lib.sh"; authenticity_class "$2"' _ "$HERE" "$SB/root/image/alpha/image.yaml")
run
name="a definition whose one build holds files: [] fails by name, naming no source: one annotation with its file, 'source', its kind and Req 7.16, beta and gamma not named"
start="::error file=image/alpha/image.yaml::lint-products: alpha: "
errors=$(grep -c '^::error' <<<"$out")
if ! reads_as "$SB/root/catalogue-policy.yaml" "y['active_set'] == ['alpha', 'beta', 'gamma'] and y['products'] == {'alpha': {'kind': 'compile-from-source', 'origin_proof': 'signed-tag'}, 'beta': {'kind': 'compile-from-source', 'origin_proof': 'signed-commit'}, 'gamma': {'kind': 'tarball-repackage', 'origin_proof': 'cross-origin-checksum'}}" \
  || ! reads_as "$SB/root/image/alpha/image.yaml" "$SOURCES == [] and y['contents']['builds'] == [{'name': 'alpha', 'contents': {'files': []}}] and y['os-release'] == $OS_RELEASE" \
  || [ "$class" != signed-tag ]; then
  fail "$name" "the sandbox edit did not go in: alpha's one build does not hold files: [] alone, its os-release block changed, its '# authenticity:' comment states '${class:-no class}', not 'signed-tag', or the active set or a record changed"
elif ! one_line "$out" "$start" "source" "compile-from-source" "Req 7.16"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'source', 'compile-from-source' and 'Req 7.16'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines of standard output start with '::error', wanted 1: no source address is the one fault of alpha, its comment stating its record's proof, and beta and gamma fit their records" "$seen"
elif grep -qwE 'beta|gamma' <<<"$out"; then fail "$name" "exit=$rc; beta or gamma, which fit their records, is named on standard output" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-products tests passed"
