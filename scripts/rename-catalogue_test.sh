#!/usr/bin/env bash
# Tests for scripts/rename-catalogue.sh, the command a copy of this repository
# runs once to take its own name (Req 7.19, 7.20; task 29.3).
# Contract, as far as the cases below test it. What a later case tests first
# is stated here together with that case:
#   rename-catalogue.sh <owner>/<repository> <registry namespace> [root]
# The two arguments are the copy's new names: its repository, such as
# globex/images, and its registry namespace, such as ghcr.io/globex/hardened.
# The command reads the former registry namespace from
# <root>/catalogue-policy.yaml, verification.registry, such as
# ghcr.io/acme/dhc, and writes the new one wherever the former one stands
# plain, that is with its host, as the policy file declares it, in every file
# git tracks under the root (git -C <root> ls-files). So the policy file's own
# registry line, its control digest ghcr.io/acme/dhc/alpha@sha256:... and a
# definition's image: line ghcr.io/acme/dhc/alpha come to stand under
# ghcr.io/globex/hardened. A file under the root that git does not track is
# never written, whatever it holds.
#   Exit 0: the new namespace is written. Standard output ends with one line
#     that starts with 'rename-catalogue: wrote <N> file(s)', <N> the number
#     of files written, holds the former and the new namespace, each in single
#     quotes, and cites Req 7.19. No ::error line on either stream.
# No case asserts anything about the repository yet: every call gives a new
# one, as the call asks, and no more.
#
# Every case builds its sandbox from nothing: a root that is a git repository
# of its own and holds a fork's files, the policy file declaring
# https://github.com/acme/catalogue and ghcr.io/acme/dhc. Neither name is this
# repository's, so a command that carries a name of its own fails here, and
# the suite names this repository's owner nowhere: a rename of this repository
# finds nothing to write in its own suite. Each file is written from one fixed
# text, so every line a case asserts stands on a line that is known and stated
# at its writer. What is written before the sandbox's one commit is what git
# tracks; what a case writes after it is a file git does not track.
# The command writes files, and without a root it takes the repository the
# script sits in, which is this one. So the suite gives a root on every call,
# a sandbox's, and ends before a call it has no sandbox for.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
RENAME="$HERE/rename-catalogue.sh"
SOURCE=https://github.com/acme/catalogue
NAMESPACE=ghcr.io/acme/dhc
NEW_REPOSITORY=globex/images
NEW_NAMESPACE=ghcr.io/globex/hardened
DIGEST=sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
FAILURES=0
WHY=""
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
# stop: the suite ends here with one FAIL line. For a sandbox that could not be built and for a call that has no sandbox: neither is a
# verdict on the command, and going on would call the command on a root that is not what the case says
stop() { echo "FAIL $1: the suite ends here"; exit 1; }

# Every sandbox lives under this one directory, removed when the suite ends, however it ends
TOP=$(mktemp -d) || stop "the directory for the suite's sandboxes could not be made"
trap 'rm -rf "$TOP"' EXIT
# git works on the sandbox alone: no variable of the caller's points it at another repository (a git hook that runs the suite sets them),
# and neither the user's nor the system's configuration is read, so no ignore list, hook or template of theirs reaches a sandbox
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_OBJECT_DIRECTORY GIT_COMMON_DIR
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# put: one file of the sandbox, written new from the text on standard input, the directories above it made. One call is one file: before
# commit it is a file git tracks, after commit one git does not track
put() { # the file's path under the root; its text on standard input
  mkdir -p "$(dirname "$SB/root/$1")" && cat > "$SB/root/$1"
}
# policy: the sandbox's policy file, written from one fixed text of 26 lines, in the shape of a real one under verification:
#   line  7  verification.registry, the former namespace as declared: the namespace, plain
#   line 12  verification.roles.releaser.identity: the former repository, in an address
#   line 15  verification.roles.re-attester.identity: the former repository, in an address
#   line 20  verification.provenance.expectations.builder_identity: the former repository, in an address
#   line 22  verification.provenance.expectations.source_repository, the former repository as declared, an address
#   line 26  verification.control: the namespace, plain, with an image and a digest behind it
# No other line holds either name. The file holds what a real one holds around those keys: an issuer, a log address, a predicate type and
# a build type are addresses too and hold neither name
policy() {
  put catalogue-policy.yaml <<EOF
# a fork's policy file of the sandbox, cut down to the section the command reads and a little of what stands around it
active_set:
  - alpha

verification:
  # the registry namespace every definition publishes under
  registry: $NAMESPACE
  issuer: https://token.actions.githubusercontent.com
  rekor: https://rekor.sigstore.dev
  roles:
    releaser:
      identity: $SOURCE/.github/workflows/build.yml@refs/heads/main
      attests: [spdxjson, cyclonedx, vuln, openvex]
    re-attester:
      identity: $SOURCE/.github/workflows/rescan.yml@refs/heads/main
      attests: [openvex, vuln]
  provenance:
    predicate_type: https://slsa.dev/provenance/v1
    expectations:
      builder_identity: $SOURCE/.github/workflows/build.yml@refs/heads/main
      build_type: https://actions.github.io/buildtypes/workflow/v1
      source_repository: $SOURCE
      workflow_path: .github/workflows/build.yml
      ref: refs/heads/main
  # the must-reject control of the daily proof: a digest under the namespace that carries no signature
  control: $NAMESPACE/alpha@$DIGEST
EOF
}
# definition: one definition of the sandbox, image/<name>/image.yaml, written from one fixed text of 7 lines:
#   line 3  image:, the namespace, plain, with the definition's name behind it
# No other line holds either name: the package repository on line 7 is an address and holds neither
definition() { # the definition's directory under image/
  put "image/$1/image.yaml" <<EOF
# a definition of the sandbox, cut down to the line the command writes and a little of what stands around it
name: $1
image: $NAMESPACE/$1
variant: runtime
contents:
  repositories:
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
EOF
}
# fresh: a new sandbox whose root is an empty git repository. The case writes its files into it and then commits
fresh() {
  SB=$(mktemp -d "$TOP/sandbox.XXXXXX") || stop "a sandbox could not be made under $TOP"
  git init -q "$SB/root" || stop "the sandbox's root could not be made a git repository"
}
# commit: everything written into the root so far, in the sandbox's one commit. These are the files git tracks
commit() {
  git -C "$SB/root" add -A &&
    git -C "$SB/root" -c commit.gpgsign=false -c user.name=suite -c user.email=suite@example.invalid commit -q -m sandbox ||
    stop "the sandbox's files could not be committed"
}
# run: the command on the sandbox's root, with the two new names. A root that is no git repository with a commit is no sandbox, and the
# suite ends before the call. Before the call the root is copied to before/, so that a case can ask whether a file holds what it held
# (kept). Standard output goes to a file, for its last line. seen is standard output with standard error behind it, each of its lines
# marked, and is what a failure shows: a script that is not there says so on standard error alone
run() {
  local out
  { [ -n "${SB:-}" ] && [ -d "$SB/root/.git" ] && git -C "$SB/root" rev-parse -q --verify HEAD >/dev/null 2>&1; } ||
    stop "no call of the command without a sandbox's root: '${SB:-}/root' is no git repository with a commit"
  rm -rf "$SB/before" && cp -R "$SB/root" "$SB/before" || stop "the sandbox's root could not be copied before the call"
  "$RENAME" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root" >"$SB/stdout" 2>"$SB/stderr"; rc=$?
  out=$(<"$SB/stdout")
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}
# The checks on the sandbox's files after a run. Each is true or false and prints nothing; one that is false leaves in WHY what it
# found, for the case's FAIL line.
# reads: one line of a file is the text given, byte for byte, its indent too
reads() { # the file under the root, the line's number, the line wanted
  local got; got=$(sed -n "${2}p" "$SB/root/$1" 2>&1)
  [ "$got" = "$3" ] || { WHY="$1 line $2 reads '$got', wanted '$3'"; return 1; }
}
# free_of: the file is there and no line of it holds the text given
free_of() { # the file under the root, the text
  local hit
  [ -f "$SB/root/$1" ] || { WHY="$1 is not there"; return 1; }
  hit=$(grep -nF -- "$2" "$SB/root/$1" | head -n 1)
  [ -z "$hit" ] || { WHY="$1 still holds '$2', first on line ${hit%%:*}: '${hit#*:}'"; return 1; }
}
# kept: a file holds, byte for byte, what it held before the run
kept() { # the file under the root
  cmp -s "$SB/before/$1" "$SB/root/$1" || { WHY="$1 does not hold, byte for byte, what it held before the run"; return 1; }
}
# wrote: the shape of a run that wrote, the sandbox as the case left it: exit 0, the last line of standard output starting with
# 'rename-catalogue: wrote <N> file(s)' and holding the former and the new namespace and Req 7.19, and no ::error line on either stream.
# The single quotes are part of the needles: the new namespace alone stands in every line the run wrote, and a line that prints a
# definition's image holds it without naming it
wrote() { # name, the number of files the run wrote
  local name="$1" start="rename-catalogue: wrote $2 file(s)" last
  last=$(tail -n 1 "$SB/stdout")
  if [[ "$last" != "$start"* || "$last" != *"'$NAMESPACE'"* || "$last" != *"'$NEW_NAMESPACE'"* || "$last" != *"Req 7.19"* ]]; then
    fail "$name" "exit=$rc; standard output does not end with a line that starts with '$start' and holds '$NAMESPACE' and '$NEW_NAMESPACE', each in single quotes, and 'Req 7.19'" "$seen"
  elif grep -qF -- "::error" <<<"$seen"; then fail "$name" "exit=$rc; an ::error line beside a run that wrote" "$seen"
  else expect "$name" 0 "$rc" "$seen"; fi
}

# 1: the registry namespace written plain is rewritten in every tracked file, and a file git does not track is not written (Req 7.19).
# plain is the namespace with its host, as the policy file declares it: the policy file's control digest holds it so, and a definition's
# image: line. The sandbox tracks two files, the policy file and alpha's definition, and both hold it: the run writes 2 files.
# the policy file's registry line is where the command reads the former namespace, and it is written too: left as it was, the copy would
# go on declaring the former one. Lines 7 and 26 are the lines of that file that hold it, so after the run no line does.
# image/draft/image.yaml is written after the commit and never added: a definition begun as a copy of alpha's, with alpha's image: line.
# A command that walks the directories under the root, or takes every image/*/image.yaml, writes it too and counts 3 files
name="the namespace written plain is rewritten in every tracked file, and an untracked file is not written: exit 0, the policy file's registry line and control digest and alpha's image: line under the new namespace, no line of the policy file under the former one, the untracked definition byte for byte as it was, a closing line that starts with wrote 2 file(s) and holds both namespaces in single quotes and Req 7.19, no ::error line"
fresh; policy; definition alpha; commit
put image/draft/image.yaml <<EOF
# a definition begun as a copy of alpha's and never added to git
name: draft
image: $NAMESPACE/alpha
EOF
run
if ! { reads catalogue-policy.yaml 7 "  registry: $NEW_NAMESPACE" &&
       reads catalogue-policy.yaml 26 "  control: $NEW_NAMESPACE/alpha@$DIGEST" &&
       free_of catalogue-policy.yaml "$NAMESPACE" &&
       reads image/alpha/image.yaml 3 "image: $NEW_NAMESPACE/alpha" &&
       kept image/draft/image.yaml; }; then fail "$name" "exit=$rc; $WHY" "$seen"
else wrote "$name" 2; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all rename-catalogue tests passed"
