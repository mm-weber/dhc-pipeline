#!/usr/bin/env bash
# Tests for scripts/seed-catalogue.sh, which writes a seed: the tree a new
# catalogue starts from (Req 7.38 to 7.40; task 35.3). A seed is the source
# repository's files without the source catalogue's own records, under the new
# catalogue's two names.
# Contract: seed-catalogue.sh <new directory> <owner>/<repository>
# <registry namespace> [root] reads root and writes the seed into
# <new directory>, which must not be there yet. root defaults to the repository
# the script sits in. The command builds on the commands beside it, each called
# with an explicit root: lint-seed-treatments.sh, one-image-copy.sh off and
# rename-catalogue.sh. It also runs the seed's own
# scripts/render-verification.sh.
#   Exit 0: the seed is written at <new directory>.
#   Exit 2, a refusal: nothing is written, and the last line on standard error
#   has the shape
#     ::error::seed-catalogue: <what> (Req 7.40)
# The behaviours arrive one slice at a time, each with its numbered case.
# Case 1 holds that a seed is written: the root's files are in the new
# directory, under the two new names, with one active definition.
#
# Every case builds its sandbox from nothing: a git repository with one commit,
# in the shape of this repository, cut down. It has three made-up definitions,
# alpha, beta and gamma, alpha first in the active set and so the kept one. Its
# two names are acme/catalogue and ghcr.io/acme/dhc. The new ones are
# globex/images and ghcr.io/globex/hardened, on the same host, since the rename
# refuses another host. Its list, records-and-fixtures.yaml, has one record for
# each of the three treatments and one fixture kind, with the files they name.
# scripts/render-tracking.sh and scripts/definition-lib.sh are the real ones,
# copied in. scripts/render-verification.sh is a stand-in: the real one needs
# far more of the policy file than a sandbox should carry. The stand-in renders
# nothing and adds one line to a file outside the tree: the directory it ran
# from, the root it was given and the release.provenance it read there.
# The command runs with the sandbox's root as its root, and with TMPDIR inside
# the sandbox, so a file it leaves behind goes when the sandbox goes. The
# sandbox is read back before the command is judged, and the commands it builds
# on are run on the sandbox first, so a failure says whether the sandbox or the
# script is at fault.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
SEED="$HERE/seed-catalogue.sh"
FORMER_REPOSITORY=acme/catalogue
FORMER_NAMESPACE=ghcr.io/acme/dhc
NEW_REPOSITORY=globex/images
NEW_NAMESPACE=ghcr.io/globex/hardened
NL=$'\n'
SB=$(mktemp -d) || exit 1
trap 'rm -rf "$SB"' EXIT
CASES=0
FAILURES=0
pass() { echo "ok   $1"; CASES=$((CASES+1)); }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; CASES=$((CASES+1)); FAILURES=$((FAILURES+1)); }

# put: one file of the sandbox's root, written new from the text on standard
# input, the directories above it made
put() { # the file's path under the root
  mkdir -p "$(dirname "$SB/root/$1")" && cat > "$SB/root/$1"
}
# definition: one definition of the sandbox, its image: line under the former
# registry namespace
definition() { # the directory under image/
  put "image/$1/image.yaml" <<EOF
# a definition of the sandbox, cut down
name: ${1^} 1.x
image: $FORMER_NAMESPACE/$1
tags:
  - 1.0.0
EOF
}
# policy: the sandbox's policy file in the shape of the real one, cut down: the
# release switches, the active set, the removed list with one pair that was
# published under the former namespace, the three sections keyed by definition,
# and the two keys that declare the former names
policy() {
  put catalogue-policy.yaml <<EOF
# a policy file of the sandbox, cut down

release:
  # whether the images are public
  public: true
  # the provenance mode, one of off, report and required. This repository
  # stands at report: its first digests carry no provenance statement
  provenance: report

# the definitions the catalogue builds
active_set:
  - alpha
  # beta and gamma came later
  - beta
  - gamma

# the published pairs that left the tree
removed:
  - definition: drill-app
    repository: $FORMER_NAMESPACE/drill-app
    date: 2026-11-08
    reason: a made-up fixture, retired with pull request 7

# how each definition is proved to work
proofs:
  alpha: {kind: chart}
  gamma: {kind: none, reason: a made-up gap}

# the product record of each definition
products:
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
  beta: {kind: compile-from-source, origin_proof: signed-commit}
  gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}

# the smoke check of each definition
smoke:
  alpha: {args: [], text: alpha is ready}
  beta: {args: [--version], text: beta is ready}
  gamma: {entrypoint: [gamma], args: [--version], text: gamma is ready}

verification:
  # the registry namespace every definition publishes under
  registry: $FORMER_NAMESPACE
  provenance:
    predicate_type: https://slsa.dev/provenance/v1
    expectations:
      # the repository a provenance statement has to name
      source_repository: https://github.com/$FORMER_REPOSITORY
EOF
}
# records: the sandbox's list of what the rename leaves as written and of what
# a seed does with each record, and the files its entries name, all made up:
# one record for each treatment and one fixture kind. The records name the
# former names, as a record of past events does
records() {
  put records-and-fixtures.yaml <<'EOF' || return 1
# the list of the sandbox, cut down
leave:
  - path: triage/LOG.md
    kind: record
    seed: start-empty
    reason: the dated record of what happened here
  - path: docs/decisions/
    kind: record
    seed: keep
    reason: decision records, each written on its day
  - path: docs/archive/
    kind: record
    seed: leave-out
    reason: documents that are no longer current
  - path: scripts/*_test.sh
    kind: fixture
    reason: a suite states its own values
EOF
  put triage/LOG.md <<EOF || return 1
# Triage log

Dated triage decisions, one entry for each pass.

## 2026-11-01: the first triage pass

*Images: alpha.* The scan of https://github.com/$FORMER_REPOSITORY/actions/runs/101 left nothing to decide.

## 2026-11-08: the drill fixture is retired

*Images: drill-app.* $FORMER_NAMESPACE/drill-app left the tree with pull request 7.
EOF
  put docs/decisions/0001-one-namespace.md <<EOF || return 1
# 0001: one registry namespace

Decided on 2026-10-01: every image is published under $FORMER_NAMESPACE.
EOF
  put docs/archive/first-plan.md <<EOF || return 1
# The first plan

No longer current. It was written for $FORMER_REPOSITORY before its first release.
EOF
  put scripts/hello_test.sh <<'EOF' || return 1
#!/bin/sh
# a suite of the sandbox: it states its own value
test "$(scripts/hello.sh)" = hello
EOF
  chmod 755 "$SB/root/scripts/hello_test.sh"
}
# tools: the scripts that run in a copy of the root. render-tracking.sh and
# definition-lib.sh are the real ones, with the renovate.json5 the first one
# renders into. render-verification.sh is the stand-in. hello.sh is a plain
# script with its executable bit, which no command changes
tools() {
  put renovate.json5 <<'EOF' || return 1
{
  // the tracking scope, rendered
  // render-tracking:begin
  ignorePaths: [],
  // render-tracking:end
  customManagers: [],
}
EOF
  { mkdir -p "$SB/root/scripts" && cp "$HERE/render-tracking.sh" "$HERE/definition-lib.sh" "$SB/root/scripts/"; } || return 1
  # the file the stand-in adds its line to is named in its second line
  {
    printf '#!/usr/bin/env bash\nran=%q\n' "$SB/verification-ran"
    cat <<'EOF'
# the sandbox's stand-in for scripts/render-verification.sh [root]. It renders
# nothing and adds one line to the file above: the directory it ran from, the
# root it was given and the release.provenance it read there
set -euo pipefail
root="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
mode=$(python3 -c 'import sys, yaml
with open(sys.argv[1], encoding="utf-8") as f:
    print((yaml.safe_load(f).get("release") or {}).get("provenance"))' "$root/catalogue-policy.yaml")
printf '%s\t%s\t%s\n' "$(cd "$(dirname "$0")" && pwd -P)" "$root" "$mode" >> "$ran"
EOF
  } | put scripts/render-verification.sh || return 1
  printf '#!/bin/sh\necho hello\n' | put scripts/hello.sh || return 1
  chmod 755 "$SB/root/scripts/render-verification.sh" "$SB/root/scripts/hello.sh"
}
# fresh: the sandbox written new and committed. $SB/root is the repository.
# $SB/seed, where the seed goes, is not there yet
fresh() {
  rm -rf "$SB/root" "$SB/seed" "$SB/trial" "$SB/tmp" "$SB/verification-ran"
  mkdir -p "$SB/root" "$SB/tmp" || return 1
  { definition alpha && definition beta && definition gamma && policy && records && tools; } || return 1
  git -C "$SB/root" init -q \
    && git -C "$SB/root" add -A \
    && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
      -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "the sandbox"
}
# declared: what a tree says of its two names and of its active set, read as
# YAML: four lines, the same four for the sandbox's root and for a seed
declared() { # the tree's top directory
  python3 - "$1" 2>&1 <<'PY'
import os, sys, yaml
def read(path):
    with open(os.path.join(sys.argv[1], path), encoding="utf-8") as f:
        return yaml.safe_load(f)
try:
    policy = read("catalogue-policy.yaml")
    print("verification.registry:", policy["verification"]["registry"])
    print("verification.provenance.expectations.source_repository:", policy["verification"]["provenance"]["expectations"]["source_repository"])
    print("active_set:", " ".join(policy["active_set"]))
    print("image/alpha/image.yaml, image:", read("image/alpha/image.yaml")["image"])
except Exception as e:
    print("cannot be read:", type(e).__name__, " ".join(str(e).split()))
PY
}
# names: the four lines declared prints for a tree with these two names and
# this active set
names() { # the repository, the registry namespace, the active definitions
  printf '%s\n' "verification.registry: $2" \
    "verification.provenance.expectations.source_repository: https://github.com/$1" \
    "active_set: $3" \
    "image/alpha/image.yaml, image: $2/alpha"
}
# sound: the commands the seed command builds on, run on the sandbox before the
# command is judged. The lint passes on the root. one-image-copy.sh off writes
# a trial copy of it, and rename-catalogue.sh, given that copy as its root,
# writes the two new names into it. The stand-in render-verification.sh runs on
# the root and adds its one line. The trial copy and that line are then
# deleted. unsound is empty, or it says what did not hold
sound() {
  local said
  unsound=""
  said=$("$HERE/lint-seed-treatments.sh" "$SB/root" 2>&1) \
    || unsound+="lint-seed-treatments.sh does not pass on the root:$NL$said$NL"
  rm -rf "$SB/trial"
  if ! said=$("$HERE/one-image-copy.sh" off "$SB/trial" "$SB/root" 2>&1); then
    unsound+="one-image-copy.sh off writes no copy of the root:$NL$said$NL"
  elif ! said=$("$HERE/rename-catalogue.sh" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/trial" 2>&1); then
    unsound+="rename-catalogue.sh does not write the two new names into a copy of the root:$NL$said$NL"
  fi
  rm -rf "$SB/trial"
  rm -f "$SB/verification-ran"
  said=$("$SB/root/scripts/render-verification.sh" "$SB/root" 2>&1) \
    || unsound+="the stand-in scripts/render-verification.sh does not run on the root:$NL$said$NL"
  { [ -f "$SB/verification-ran" ] && [ "$(wc -l < "$SB/verification-ran")" = 1 ]; } \
    || unsound+="the stand-in scripts/render-verification.sh did not add its one line$NL"
  rm -f "$SB/verification-ran"
  unsound=${unsound%"$NL"}
}
# run: the command on the sandbox, with the two new names. rc is its exit
# status, $SB/out its standard output, $SB/err its standard error, seen both
run() {
  TMPDIR="$SB/tmp" "$SEED" "$SB/seed" "$NEW_REPOSITORY" "$NEW_NAMESPACE" "$SB/root" > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
}
# not_run: says in plain words that the script was never there to judge
not_run() { # case name -> true, the case failed, when the script could not run
  if [ ! -e "$SEED" ]; then fail "$1" "the script is missing: no $SEED (exit=$rc)"
  elif [ "$rc" -eq 127 ]; then fail "$1" "exit=127: the script, or a command it calls, was not found" "$seen"
  else return 1; fi
}

# 1: a seed is written (Req 7.38). The command copies the root, switches off
# every definition but the first, and writes the two new names. So the new
# directory holds the root's files: a plain script arrives byte for byte, with
# its executable bit. The seed's policy file declares the new registry
# namespace and the new repository's address, and its active set is alpha
# alone. Both are read as YAML and not by a search for text, which a comment
# would satisfy. A definition's image: line is under the new namespace too: the
# names are written in every file, not only where they are declared. What
# becomes of the records and the lists, and what the run prints, is held by
# later cases.
name="1: a seed is written: exit 0, a plain script of the root byte for byte with its mode, the two new names declared in the seed's policy file, alpha alone active, a definition's image: line under the new namespace"
sandbox_ok=1
fresh || sandbox_ok=0
sound
state=$(git -C "$SB/root" status --porcelain 2>&1)
commits=$(git -C "$SB/root" rev-list --count HEAD 2>&1)
have=$(declared "$SB/root")
mode=$(stat -c %a "$SB/root/scripts/hello.sh" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ -n "$unsound" ] || [ -n "$state" ] || [ "$commits" != 1 ] \
  || [ "$have" != "$(names "$FORMER_REPOSITORY" "$FORMER_NAMESPACE" "alpha beta gamma")" ] \
  || [ "$mode" != 755 ] || [ -e "$SB/seed" ] || [ -L "$SB/seed" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" "commits: $commits" \
    "scripts/hello.sh: mode $mode" "the root declares:" "$have" ${unsound:+"$unsound"}
else
  run
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -d "$SB/seed" ] || [ -L "$SB/seed" ]; then fail "$name" "exit=0, but the new directory $SB/seed is no directory" "$seen"
  else
    wrong=()
    cmp -s "$SB/root/scripts/hello.sh" "$SB/seed/scripts/hello.sh" || wrong+=("scripts/hello.sh: missing from the seed or its content differs")
    mode=$(stat -c %a "$SB/seed/scripts/hello.sh" 2>&1)
    [ "$mode" = 755 ] || wrong+=("scripts/hello.sh: mode $mode in the seed, wanted 755")
    differs=$(diff <(names "$NEW_REPOSITORY" "$NEW_NAMESPACE" alpha) <(declared "$SB/seed")) \
      || wrong+=("the seed does not declare the two new names with alpha alone active (< wanted, > in the seed)" "$differs")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES of $CASES case(s) failed"; exit 1; fi
echo "all $CASES case(s) passed"
