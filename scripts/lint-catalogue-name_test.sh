#!/usr/bin/env bash
# Tests for scripts/lint-catalogue-name.sh, the check that holds the places no
# other check held to the two names the policy file declares (Req 7.18;
# task 29.2).
# Contract: lint-catalogue-name.sh [root] reads <root>/catalogue-policy.yaml,
# root defaulting to the repository the script sits in, and takes the two
# declared names from it: the source repository,
# verification.provenance.expectations.source_repository, an address such as
# https://github.com/acme/catalogue, and the registry namespace,
# verification.registry, such as ghcr.io/acme/dhc. The places it judges:
#   in the policy file, every verification.roles.<role>.identity (a signer
#     identity), verification.provenance.expectations.builder_identity (a
#     provenance expectation) and verification.control (the unsigned control
#     digest);
#   in every <root>/image/*/image.yaml, a definition outside the active set
#     too, os-release.home-url (the home address), os-release.bug-report-url
#     (the bug-report address) and annotations."org.opencontainers.image.source"
#     (the source annotation).
# The control is held to the namespace: it is inside when it starts with the
# namespace and one slash. Every other place is held to the source repository:
# it agrees when its value is the source repository itself or starts with the
# source repository and one slash. So under https://github.com/acme/catalogue
# the value https://github.com/acme/catalogue-fork/issues does not agree (the
# repository's text, and no slash behind it), and under ghcr.io/acme/dhc a
# control at ghcr.io/acme/dhc-fork/alpha is outside. A place whose key is
# absent is not judged. A place whose key is written and whose value is no
# text, a list, a map or no value at all, is not passed over: it names no
# repository under the declared name, so it does not agree and is a fault of
# that place, or the tree would pass with a place unjudged. No key but these
# is a place: an issuer, a build type, a package repository or an upstream
# source names another address and is no fault.
#   Exit 0: every place read agrees. One line on standard output that starts
#     with 'lint-catalogue-name: ' and cites Req 7.18. No ::error line.
#   Exit 1: one line per disagreeing place, on standard output, of the shape
#     ::error file=<path relative to root>,line=<line of that value in the file>::lint-catalogue-name: <what and which key> '<value>' ... '<the declared name>' ... Req 7.18)
#     The declared name is the one the place is held to: the namespace for the
#     control, the source repository for every other place. The control's
#     line does not hold the source repository in single quotes. For the
#     policy file the path is catalogue-policy.yaml and the key is named
#     dotted, a role by its name as written
#     (verification.roles.re-attester.identity); for a definition the path is
#     image/<name>/image.yaml and the message names <name>, the definition's
#     directory under image/, and a colon before the key, which is dotted
#     from the top of its file (beta: os-release.home-url), a key whose own
#     name holds dots in double quotes
#     (alpha: annotations."org.opencontainers.image.source"). A place that
#     agrees is not named, nor a definition whose places all agree, and no
#     line of the exit 0 shape stands beside a fault. A place that is written
#     and is no text has no value to quote: its line is of the same shape,
#     with the words 'is no text' where '<value>' stands, a key written with
#     no value named at the key's own line, and the run leaves no Python
#     trace on standard error.
#   Exit 2: nothing could be judged. One line on standard error that starts
#     with '::error::lint-catalogue-name: ', names the cause and cites
#     Req 7.18, no other ::error line and no Python trace beside it, and
#     nothing on standard output: no place is judged, not even one held to
#     a name that is there. The causes: no catalogue-policy.yaml under the
#     root (the line names the file, and no key in it), a
#     catalogue-policy.yaml or a definition that does not parse as YAML (the
#     line names that file by its path under the root and says that it does
#     not parse), a source repository or a namespace that is missing, empty
#     or no text (the line names catalogue-policy.yaml and the dotted key of
#     the name that is not there).
#
# Every case builds its sandbox from nothing: a root that holds a fork's
# policy file, declaring https://github.com/acme/catalogue and
# ghcr.io/acme/dhc, and three definitions under image/, each file cut down to
# what the script reads and a little of what stands around it. Neither name is
# this repository's, so a script that carries a name of its own fails here.
# Each file is written from one fixed text, so every judged key stands on a
# line that is known and stated at its writer. A fault is one file written
# again with another line in one place, or a part of the root taken away, and
# the script runs with the sandbox's root as its root.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-catalogue-name.sh"
SOURCE=https://github.com/acme/catalogue
NAMESPACE=ghcr.io/acme/dhc
DIGEST=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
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
# holds every needle. A place on one line and its criterion on another is no
# line that names the place, so needles spread over the output do not count.
one_line() { # output, line start, needles...
  local out="$1" start="$2" line n; shift 2
  while IFS= read -r line; do
    [[ "$line" == "$start"* ]] || continue
    for n in "$@"; do [[ "$line" == *"$n"* ]] || continue 2; done
    return 0
  done <<<"$out"
  return 1
}

# policy: the sandbox's policy file, written new from one fixed text of 34 lines, so each key the script reads stands on a known line:
#   line 10  verification.registry, the declared namespace (place: registry)
#   line 15  verification.roles.releaser.identity (place: releaser)
#   line 18  verification.roles.re-attester.identity (place: re-attester)
#   line 28  verification.provenance.expectations.builder_identity (place: builder)
#   line 30  verification.provenance.expectations.source_repository, the declared source repository (place: source)
#   line 34  verification.control (place: control)
# With no argument every place agrees. A fault is a second call that names one place and gives the line written there behind its indent,
# the key with another value, or a comment for a key that is not written: one line for one line, so no other line of the file moves and
# no fault is an edit by a pattern that could stop matching. The file holds what a real one holds around those keys: an issuer, a log
# address, a predicate type and a build type are addresses too and are no place, and the active set lists two of the three definitions
policy() { # pairs, each a place and the line written there behind its indent
  local registry="registry: $NAMESPACE"
  local releaser="identity: $SOURCE/.github/workflows/build.yml@refs/heads/main"
  local reattester="identity: $SOURCE/.github/workflows/rescan.yml@refs/heads/main"
  local builder="builder_identity: $SOURCE/.github/workflows/build.yml@refs/heads/main"
  local source="source_repository: $SOURCE"
  local control="control: $NAMESPACE/alpha@$DIGEST"
  while [ $# -gt 0 ]; do
    case "$1" in
      registry) registry="$2" ;; releaser) releaser="$2" ;; re-attester) reattester="$2" ;;
      builder) builder="$2" ;; source) source="$2" ;; control) control="$2" ;;
      *) fail "policy: the sandbox's policy file has no place '$1'"; return 1 ;;
    esac
    shift 2
  done
  cat > "$SB/root/catalogue-policy.yaml" <<EOF
# a fork's policy file of the sandbox, cut down to the section the lint reads and a little of what stands around it
release:
  public: true
active_set:
  - alpha
  - beta

verification:
  # the registry namespace every definition publishes under
  $registry
  issuer: https://token.actions.githubusercontent.com
  rekor: https://rekor.sigstore.dev
  roles:
    releaser:
      $releaser
      attests: [spdxjson, cyclonedx, vuln, openvex]
    re-attester:
      $reattester
      attests: [openvex, vuln]
  required:
    signature: releaser
    attestations:
      spdxjson: [releaser]
      openvex: [releaser, re-attester]
  provenance:
    predicate_type: https://slsa.dev/provenance/v1
    expectations:
      $builder
      build_type: https://actions.github.io/buildtypes/workflow/v1
      $source
      workflow_path: .github/workflows/build.yml
      ref: refs/heads/main
  # the must-reject control of the daily proof: a digest under the namespace that carries no signature
  $control
EOF
}
# definition: one definition of the sandbox, written new from one fixed text of 21 lines, so each key the script reads stands on a known line:
#   line 15  os-release.home-url (place: home)
#   line 16  os-release.bug-report-url (place: bugs)
#   line 20  annotations."org.opencontainers.image.source" (place: source)
# With the directory alone every place agrees; a fault is a second call for the same directory, as for the policy file. The file holds
# what a real one holds around those keys: its image under the namespace, a package repository, and an upstream source under the fork's
# owner in another repository, which is no name of the catalogue and no place
definition() { # the directory under image/, then pairs, each a place and the line written there behind its indent
  local name="$1"; shift
  local home="home-url: $SOURCE"
  local bugs="bug-report-url: $SOURCE/issues"
  local source="org.opencontainers.image.source: $SOURCE"
  while [ $# -gt 0 ]; do
    case "$1" in
      home) home="$2" ;; bugs) bugs="$2" ;; source) source="$2" ;;
      *) fail "definition: a definition of the sandbox has no place '$1'"; return 1 ;;
    esac
    shift 2
  done
  mkdir -p "$SB/root/image/$name"
  cat > "$SB/root/image/$name/image.yaml" <<EOF
# a definition of the sandbox, cut down to the keys the lint reads and a little of what stands around them
name: $name
image: $NAMESPACE/$name
contents:
  repositories:
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
  builds:
    - name: $name
      contents:
        files:
          - url: git+https://github.com/acme/$name.git#1.0.0
os-release:
  name: acme hardened images (Alpine)
  id: alpine
  $home
  $bugs
work-dir: /data
annotations:
  org.opencontainers.image.description: Minimal $name image
  $source
  org.opencontainers.image.licenses: BSD-3-Clause
EOF
}
# broken: one file of the sandbox written new as a text that is no YAML document: the key given opens a bracket that is never closed. The
# whole file is that text, so the fault is a file written again like any other, and what stood in it before is gone
broken() { # the file under the root, the key whose value is the bracket
  printf '# a file of the sandbox that is no YAML document: the bracket is never closed\n%s: [\n' "$2" > "$SB/root/$1"
}
# fresh: a sandbox whose root is a fork's repository as far as the script reads it: the policy file declaring the fork's two names, and three
# definitions that agree with them. gamma is outside the active set the policy file lists, and its file is read all the same
fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/root"
  policy
  definition alpha
  definition beta
  definition gamma
}
# run: the script on the sandbox's root. out is its standard output alone, where the contract puts every verdict line asserted here. seen is
# that with standard error behind it, each of its lines marked, and is what a failure shows: a script that is not there says so on standard
# error alone
run() {
  out=$("$LINT" "$SB/root" 2>"$SB/stderr"); rc=$?
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}
# agrees: the shape of a root whose places all agree, the sandbox as the case left it: exit 0, exactly one line of standard output that
# starts with the all-green start, that line citing Req 7.18, and no ::error line on either stream
agrees() { # name
  local name="$1" start="lint-catalogue-name: " green
  run
  green=$(grep -c "^$start" <<<"$out")
  if grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line where every place agrees" "$seen"
  elif [ "$green" -ne 1 ]; then fail "$name" "exit=$rc; $green lines of standard output start with '$start', wanted 1" "$seen"
  elif ! one_line "$out" "$start" "Req 7.18"; then fail "$name" "exit=$rc; the line of standard output that starts with '$start' does not cite 'Req 7.18'" "$seen"
  else expect "$name" 0 "$rc" "$seen"; fi
}
# disagrees: the shape of one place that disagrees, the sandbox as the case left it: exit 1 and one line of standard output that is the
# annotation of that place from its start through the script's name, so with the file and the line of the value, and that holds the key,
# the value, the declared name the place is held to, the two each in the single quotes the message puts it in, and Req 7.18.
# The quotes are part of the needles: a value that begins with the declared name's text holds that text, and would stand for it without them.
# One ::error line on either stream and no more: every other place agrees and is not named. And no all-green line: a run that names a fault
# does not say beside it that the tree passes. Where the case gives the other declared name too, the one the place is not held to, no line of
# that start holds it in single quotes: a script that holds a place to the wrong name, or prints both, puts it there.
# A definition's key is given with the definition's directory and a colon before it, as the message names it: the directory alone stands in
# the file's path too, so alone it would pin nothing of the message
disagrees() { # name, the file under the root, the line of the value in it, the key as the message names it, the value, the declared name, the other declared name if the case gives it
  local name="$1" start="::error file=$2,line=$3::lint-catalogue-name: " key="$4" value="$5" declared="$6" other="${7:-}" errors green
  run
  errors=$(grep -cF -- "::error" <<<"$seen")
  green=$(grep -c '^lint-catalogue-name: ' <<<"$out")
  if ! one_line "$out" "$start" "$key" "'$value'" "'$declared'" "Req 7.18"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$key', '$value' and '$declared', the two each in single quotes, and 'Req 7.18'" "$seen"
  elif [ -n "$other" ] && one_line "$out" "$start" "'$other'"; then
    fail "$name" "exit=$rc; the line of standard output that starts with '$start' holds '$other' in single quotes, the declared name this place is not held to" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines hold '::error', wanted 1: one place disagrees, and the places that agree are not named" "$seen"
  elif [ "$green" -ne 0 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-catalogue-name: ', the all-green line beside a fault" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}
# no_text: the shape of one place whose key is written and whose value is no text, the sandbox as the case left it. It is what disagrees
# asks, with one difference and one check more. There is no value to quote, so the place's line holds the words 'is no text' where a value
# stands, beside the key, the declared name in its single quotes and Req 7.18. And standard error holds no Python trace: a script that asks
# a list or a map whether it begins with a name falls over, and its trace is no line that names the place
no_text() { # name, the file under the root, the line of the value in it (the key's line where there is no value), the key as the message names it, the declared name
  local name="$1" start="::error file=$2,line=$3::lint-catalogue-name: " key="$4" declared="$5" errors green
  run
  errors=$(grep -cF -- "::error" <<<"$seen")
  green=$(grep -c '^lint-catalogue-name: ' <<<"$out")
  if ! one_line "$out" "$start" "$key" "is no text" "'$declared'" "Req 7.18"; then
    fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds '$key', 'is no text', '$declared' in single quotes and 'Req 7.18'" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines hold '::error', wanted 1: one place is no text, and the places that agree are not named" "$seen"
  elif [ "$green" -ne 0 ]; then fail "$name" "exit=$rc; $green lines of standard output start with 'lint-catalogue-name: ', the all-green line beside a fault" "$seen"
  elif grep -qF -- "Traceback" "$SB/stderr"; then fail "$name" "exit=$rc; a Python trace on standard error beside the fault" "$seen"
  else expect "$name" 1 "$rc" "$seen"; fi
}
# cannot_judge: the shape of a root the script cannot judge, the fault made on a fresh sandbox before the call: exit 2, one line of standard
# error that starts with the refusal's start and holds every needle, no other line of either stream that holds ::error, nothing on standard
# output, where every verdict line stands, the all-green line or an annotation naming a place, and no Python trace on standard error.
# Exit 2 alone is not enough: a script that falls over on the root it cannot read may exit 2 too, with a message that names no cause.
# A call with without=<text> before it asks one thing more: no line of that start holds the text, the mark of another cause's refusal
cannot_judge() { # name, needles of the refusal's line...; without, set for the call alone: a text the refusal's line does not hold
  local name="$1" start="::error::lint-catalogue-name: " errors needles; shift
  needles=$(printf "'%s', " "$@")
  run
  errors=$(grep -cF -- "::error" <<<"$seen")
  if ! one_line "$(<"$SB/stderr")" "$start" "$@"; then
    fail "$name" "exit=$rc; no line of standard error starts with '$start' and holds each of ${needles%, }" "$seen"
  elif [ -n "${without:-}" ] && one_line "$(<"$SB/stderr")" "$start" "$without"; then
    fail "$name" "exit=$rc; the line of standard error that starts with '$start' holds '$without', the refusal of another cause" "$seen"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines hold '::error', wanted 1: the refusal and no line beside it" "$seen"
  elif [ -n "$out" ]; then fail "$name" "exit=$rc; standard output is not empty, where nothing could be judged and no verdict stands" "$seen"
  elif grep -qF -- "Traceback" "$SB/stderr"; then fail "$name" "exit=$rc; a Python trace on standard error beside the refusal" "$seen"
  else expect "$name" 2 "$rc" "$seen"; fi
}

# 1: a tree whose places all agree with the declared names passes (Req 7.18).
# the sandbox as fresh writes it: two signer identities and the builder identity under the source repository, the control under the
# namespace, and three definitions whose home address is the source repository itself and whose bug-report address stands one slash behind it.
# the names are the fork's, so a script that holds the tree to this repository's names calls every place a fault, and one that judges any
# address it finds names the issuer, the build type or an upstream source
fresh
agrees "a tree whose places all agree with the declared names passes: the all-green line citing Req 7.18, no ::error line"

# 2: a signer identity that names another repository fails, by file and line (Req 7.18).
# a role's identity is the workflow its signatures are verified against: left on another repository, it names that repository's workflow as the signer
# the releaser's identity under another owner, the path behind the repository as it was: line 15 of the policy file, and every other place agrees
value=https://github.com/elsewhere/catalogue/.github/workflows/build.yml@refs/heads/main
fresh; policy releaser "identity: $value"
disagrees "a signer identity on another repository fails by file and line: one annotation at catalogue-policy.yaml line 15 with its key, its value, the declared source repository and Req 7.18, no other place named, no all-green line" catalogue-policy.yaml 15 verification.roles.releaser.identity "$value" "$SOURCE"
# the re-attester's identity on a repository whose name begins with the declared one's text, and no slash behind that text: a script that asks only
# whether the value begins with the repository takes it for the repository, and one that takes the line of the first identity: key says 15
value=https://github.com/acme/catalogue-fork/.github/workflows/rescan.yml@refs/heads/main
fresh; policy re-attester "identity: $value"
disagrees "a signer identity that begins with the repository's text, but not at a slash, fails by file and line: https://github.com/acme/catalogue-fork is another repository, one annotation at catalogue-policy.yaml line 18 with its key, its value, the declared source repository and Req 7.18" catalogue-policy.yaml 18 verification.roles.re-attester.identity "$value" "$SOURCE"

# 3: a provenance expectation, the builder identity, that names another repository fails, by file and line (Req 7.18).
# the builder identity is the builder a provenance statement has to name, and it is the releaser's identity: a fork edits the two together.
# left on another repository alone, both signer identities agree, so a script that reads the roles and stops there passes the tree.
# line 28 of the policy file, the first of the expectations: the build type on the line behind it is an address too and is no place
value=https://github.com/elsewhere/catalogue/.github/workflows/build.yml@refs/heads/main
fresh; policy builder "builder_identity: $value"
disagrees "a builder identity on another repository fails by file and line: one annotation at catalogue-policy.yaml line 28 with its key, its value, the declared source repository and Req 7.18, no other place named, no all-green line" catalogue-policy.yaml 28 verification.provenance.expectations.builder_identity "$value" "$SOURCE"

# 4: the unsigned control digest outside the registry namespace fails, by file and line (Req 7.18).
# the control is a digest that carries no signature, under a catalogue repository so that the rendered image check matches it. It is held to
# the namespace, verification.registry, and not to the source repository: its line names the namespace, in quotes, as the name it is held to
# under another owner on the same host, the repository and the digest behind it as they were: line 34, the last of the policy file, with a
# comment on the line before it that holds the key's word. Both signer identities and the builder identity agree, so a script that stops at
# the source repository's places passes the tree, and one that prints the source repository as the control's declared name fails on that name
value=ghcr.io/elsewhere/dhc/alpha@$DIGEST
fresh; policy control "control: $value"
disagrees "the control digest under another namespace fails by file and line: one annotation at catalogue-policy.yaml line 34 with its key, its value, the declared namespace and Req 7.18, the source repository not named in quotes, no other place named, no all-green line" catalogue-policy.yaml 34 verification.control "$value" "$NAMESPACE" "$SOURCE"
# a namespace whose name begins with the declared one's text, and no slash behind that text: a script that asks only whether the control
# begins with the namespace takes it for inside
value=ghcr.io/acme/dhc-fork/alpha@$DIGEST
fresh; policy control "control: $value"
disagrees "a control digest that begins with the namespace's text, but not at a slash, fails by file and line: ghcr.io/acme/dhc-fork is another namespace, one annotation at catalogue-policy.yaml line 34 with its key, its value, the declared namespace and Req 7.18, the source repository not named in quotes" catalogue-policy.yaml 34 verification.control "$value" "$NAMESPACE" "$SOURCE"

# 5: a definition's home address that names another repository fails, by file and line (Req 7.18).
# os-release.home-url is the address an image gives as its home: left on another repository, it sends its reader to that repository
# beta's alone, the repository under another owner: line 15 of image/beta/image.yaml, and the message names the definition before the key. The
# four places of the policy file agree, so a script that stops at that file passes the tree. alpha and gamma agree in their three places and are
# not named: one ::error line and no more. The upstream source on line 11 of beta's file is a url: key too, and an address, and is no place
value=https://github.com/elsewhere/catalogue
fresh; definition beta home "home-url: $value"
disagrees "a definition's home address on another repository fails by file and line: one annotation at image/beta/image.yaml line 15 with its name and key, its value, the declared source repository and Req 7.18, alpha and gamma not named, no all-green line" image/beta/image.yaml 15 "beta: os-release.home-url" "$value" "$SOURCE"

# 6: a definition's bug-report address that names another repository fails, by file and line (Req 7.18).
# os-release.bug-report-url is the address an image gives for a fault report: left on another repository, the report goes to that repository
# gamma's alone, the definition outside the active set the policy file lists: its file is read all the same, and a script that reads the active
# definitions alone passes the tree. The value begins with the repository's text and has no slash behind that text: catalogue-fork is another
# repository, and its issues are not the declared one's. Line 16 of image/gamma/image.yaml; the home address on the line before it agrees and
# is not named, so a script that holds a definition's first address alone, or names both of the os-release block, fails here
value=https://github.com/acme/catalogue-fork/issues
fresh; definition gamma bugs "bug-report-url: $value"
disagrees "a definition's bug-report address that begins with the repository's text, but not at a slash, fails by file and line, in a definition outside the active set: one annotation at image/gamma/image.yaml line 16 with its name and key, its value, the declared source repository and Req 7.18, no other place named, no all-green line" image/gamma/image.yaml 16 "gamma: os-release.bug-report-url" "$value" "$SOURCE"

# 7: a definition's source annotation that names another repository fails, by file and line (Req 7.18).
# org.opencontainers.image.source is the annotation an image carries for the repository its source lies in: left on another repository, the
# image names that repository as its source
# alpha's alone, the repository under another owner: line 20 of image/alpha/image.yaml. The key's own name holds dots, so the message writes it
# in double quotes behind its block, annotations."org.opencontainers.image.source": with dots alone it would read as a path of five keys.
# the description on line 19 and the licences on line 21 are annotations too and are no place, and alpha's home and bug-report addresses agree
# and are not named, so a script that reads the os-release block alone passes the tree
value=https://github.com/elsewhere/catalogue
fresh; definition alpha source "org.opencontainers.image.source: $value"
disagrees "a definition's source annotation on another repository fails by file and line: one annotation at image/alpha/image.yaml line 20 with its name and key, the key's own name in double quotes, its value, the declared source repository and Req 7.18, no other place named, no all-green line" image/alpha/image.yaml 20 'alpha: annotations."org.opencontainers.image.source"' "$value" "$SOURCE"

# 8: a policy file that does not declare one of its two names as text refuses the run: exit 2, nothing judged (Req 7.18).
# each place is held to one of the two names. With one name not there, the places held to the other agree all the same, and a verdict on them
# alone would read as a verdict on the tree: so no place is judged, and the refusal names the file and the key of the name that is not there
# the source repository's line a comment, so the key is not written: a script that reads the missing key as empty text holds twelve places to
# '' and names them all, and one that skips what it cannot hold passes the tree on the control alone
fresh; policy source "# no source repository here"
cannot_judge "no source repository in the policy file: exit 2, one refusal on standard error that names the file and the key, nothing on standard output" catalogue-policy.yaml verification.provenance.expectations.source_repository "Req 7.18"
# the key there and empty: the same twelve places held to ''
fresh; policy source 'source_repository: ""'
cannot_judge "an empty source repository: exit 2, one refusal on standard error that names the file and the key, nothing on standard output" catalogue-policy.yaml verification.provenance.expectations.source_repository "Req 7.18"
# a list of one item, the repository itself: a script that prints what it read holds every place to the list's print, and one that takes the
# item for the name passes the tree
fresh; policy source "source_repository: [$SOURCE]"
cannot_judge "a source repository that is no text, a list: exit 2, one refusal on standard error that names the file and the key, nothing on standard output" catalogue-policy.yaml verification.provenance.expectations.source_repository "Req 7.18"
# the namespace's line a comment: the control has no name to be held to, and the twelve places held to the source repository agree, so a
# script that judges what it can passes the tree
fresh; policy registry "# no registry here"
cannot_judge "no namespace in the policy file: exit 2, one refusal on standard error that names the file and the key, nothing on standard output" catalogue-policy.yaml verification.registry "Req 7.18"
# the key there and empty: a script that asks whether the control begins with '' and a slash names the control as outside ''
fresh; policy registry 'registry: ""'
cannot_judge "an empty namespace: exit 2, one refusal on standard error that names the file and the key, nothing on standard output" catalogue-policy.yaml verification.registry "Req 7.18"
# a number, which YAML reads as no text: a script that prints what it read holds the control to '5'
fresh; policy registry "registry: 5"
cannot_judge "a namespace that is no text, a number: exit 2, one refusal on standard error that names the file and the key, nothing on standard output" catalogue-policy.yaml verification.registry "Req 7.18"

# 9: a file the script cannot read as YAML refuses the run, naming that file: exit 2, nothing judged (Req 7.18).
# a name or a place that cannot be read is no place that agrees: the refusal names the file, and no verdict is given on what could be read
# no policy file under the root, so neither name to read. The refusal names the file and no key in it: a script that reads a file that is not
# there as an empty one gives the refusal of case 8, that the file declares no source repository, and sends its reader to look for a key
fresh; rm "$SB/root/catalogue-policy.yaml"
without=verification.provenance.expectations.source_repository cannot_judge "no catalogue-policy.yaml under the root: exit 2, one refusal on standard error that names the file and no key in it, nothing on standard output" catalogue-policy.yaml "Req 7.18"
# the policy file a text that is no YAML document, its verification section a bracket never closed: a script that reads it unguarded ends in
# the parser's trace and exit 1; the parser's own words are not pinned
fresh; broken catalogue-policy.yaml verification
cannot_judge "a catalogue-policy.yaml that does not parse as YAML: exit 2, one refusal on standard error that names the file and says it does not parse, nothing on standard output" catalogue-policy.yaml "does not parse" "Req 7.18"
# beta's definition such a text, the policy file and the two other definitions as fresh wrote them: the four places of the policy file and the
# six of alpha and gamma agree, and a script that skips the file it cannot read passes the tree on those ten
fresh; broken image/beta/image.yaml os-release
cannot_judge "a definition that does not parse as YAML: exit 2, one refusal on standard error that names image/beta/image.yaml and says it does not parse, nothing on standard output, no verdict on the places that could be read" image/beta/image.yaml "does not parse" "Req 7.18"

# 10: a place that is written and holds no text fails, by file and line (Req 7.18).
# a key that is written and names no repository under the declared name does not agree: passed over, the tree would pass with a place unjudged.
# a key that is not written stays not judged. There is no value to quote, so the line says 'is no text' where a value stands
# a signer identity a list of one item, the item an identity that agrees: a script that takes the item for the value passes the tree, and one
# that asks the list whether it begins with the repository ends in a trace. Line 15 of the policy file, the key and its list on one line
fresh; policy releaser "identity: [$SOURCE/.github/workflows/build.yml@refs/heads/main]"
no_text "a signer identity written as a list fails by file and line: one annotation at catalogue-policy.yaml line 15 with its key, the words is no text, the declared source repository and Req 7.18, no all-green line, no Python trace" catalogue-policy.yaml 15 verification.roles.releaser.identity "$SOURCE"
# the control written with no value, which YAML reads as null: a script that makes the null the empty text names the control as outside with
# '' for its value, a value the file does not hold. Held to the namespace as the control is: line 34, the line of its key
fresh; policy control "control:"
no_text "the control digest written with no value fails by file and line: one annotation at catalogue-policy.yaml line 34 with its key, the words is no text, the declared namespace and Req 7.18, no all-green line, no Python trace" catalogue-policy.yaml 34 verification.control "$NAMESPACE"
# beta's source annotation a map of one item, the item an address under the repository: a script that looks into the map passes the tree. The
# item has a path behind the repository: a map of the repository alone, printed as Python prints it, would hold the repository in single
# quotes and stand for the declared name on a line that does not name it
fresh; definition beta source "org.opencontainers.image.source: {url: $SOURCE/tree/main}"
no_text "a definition's source annotation written as a map fails by file and line: one annotation at image/beta/image.yaml line 20 with its name and key, the words is no text, the declared source repository and Req 7.18, no all-green line, no Python trace" image/beta/image.yaml 20 'beta: annotations."org.opencontainers.image.source"' "$SOURCE"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-catalogue-name tests passed"
