#!/usr/bin/env bash
# Tests for scripts/one-image-copy.sh, which writes a copy of the repository
# reduced to one image definition, so a CI job can run validation on it
# (Req 7.24 to 7.26; task 33.3).
# Contract: one-image-copy.sh off|removed <new directory> [root] copies the
# files of root, as they stand in its working tree, into <new directory>. root
# defaults to the repository the script sits in. The kept definition is the
# first entry of active_set in <root>/catalogue-policy.yaml, read with
# active_definitions of definition-lib.sh.
#   Exit 0: the copy is written.
#   Exit 2, a refusal: nothing is written, and one line on standard error of
#   the shape
#     ::error::one-image-copy: <what> (Req 7.25)
# The behaviours arrive one slice at a time, each with its numbered case.
# Case 1 holds the copying itself: a changed tracked file, an untracked file,
# the executable bit and a relative symlink all arrive in the copy. Case 2
# holds what stays behind: a file the root's .gitignore ignores, and what the
# root's .git holds. Case 3 holds a tracked file deleted from disk: it is left
# out, the run succeeds, and a dangling symlink is still copied. Case 4 holds
# the copy's catalogue-policy.yaml: reduced to the kept definition, every other
# line byte for byte. Case 5 holds a record written over several lines: it goes
# whole, wherever it stands in its map, and the comments and blank lines around
# it stay. Case 6 holds a map that held only other definitions: it is written as
# {} on its key line, and a policy file without the map gets none. Case 7 holds
# the refusal of a policy file that cannot be reduced by lines. Case 8 holds the
# copy's renovate.json5: rendered again by the copy's own render-tracking.sh.
# Case 9 holds the copy as a git repository: one unsigned commit of every copied
# file, made last, with an identity the script brings itself. Case 10 holds what
# a run that succeeds prints: one line on standard output, nothing on standard
# error. Case 11 holds the refusal of wrong arguments, with the usage in its line.
# Case 12 holds the refusal of a target that is already there, which is left alone.
# Case 13 holds the refusal of a target inside the root, however it is spelled.
# Case 14 holds the refusal of a root that is no git repository of its own.
# Case 15 holds what removed does to image/: every directory but the kept one's is
# deleted and counted, and off still keeps them all. Case 16 holds what removed
# does to chart/: every chart that does not deploy the kept definition is deleted.
# Case 17 holds what removed does to triage/accepted-risk/: the file of every
# definition but the kept one is deleted, and a root without it still works.
# Case 18 holds what removed does to triage/vex/: only the products of the image
# the kept definition publishes are left, and a file that loses nothing stays.
# Case 19 holds a root that has only the kept definition: both forms succeed, the
# policy file stays byte for byte and the line says 0 others.
# Case 20 holds that the script never writes to its root: for both forms every
# file there, git status and HEAD are the same before and after.
#
# Every case builds its sandbox from nothing: a git repository with one commit
# and three made-up definitions, alpha, beta and gamma, alpha first in the
# active set and so the kept one. Its files have the shape of this
# repository's, cut down; scripts/render-tracking.sh and
# scripts/definition-lib.sh are the real ones, copied in. The script runs with
# the sandbox's root as its root, and the sandbox is read back before the
# script is judged, so a failure says whether the sandbox or the script is at
# fault.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
COPY="$HERE/one-image-copy.sh"
SB=$(mktemp -d) || exit 1
trap 'rm -rf "$SB"' EXIT
CASES=0
FAILURES=0
pass() { echo "ok   $1"; CASES=$((CASES+1)); }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; CASES=$((CASES+1)); FAILURES=$((FAILURES+1)); }

# definition: one definition of the sandbox, with its top-level image: line
definition() { # the directory under image/
  mkdir -p "$SB/root/image/$1"
  cat > "$SB/root/image/$1/image.yaml" <<EOF
# a definition of the sandbox, cut down
name: ${1^} 1.x
image: registry.invalid/cat/$1
tags:
  - 1.0.0
EOF
}
# chart: one chart of the sandbox, with the definitions it deploys
chart() { # the directory under chart/, definitions...
  local c="$1"; shift
  mkdir -p "$SB/root/chart/$c"
  {
    echo "# a chart of the sandbox, cut down"
    echo "deploys:"
    printf '  - %s\n' "$@"
  } > "$SB/root/chart/$c/chart.yaml"
}
# policy: the sandbox's policy file in the shape of the real one: a block list
# for active_set, one-line flow records in the sections keyed by definition,
# comments between the lines, and one more top-level key behind them
policy() {
  cat > "$SB/root/catalogue-policy.yaml" <<'EOF'
# a policy file of the sandbox, cut down

# the definitions the catalogue builds
active_set:
  - alpha
  # beta and gamma share a chart
  - beta
  - gamma

# how each definition is proved to work
proofs:
  alpha: {kind: chart}
  # gamma has no chart of its own
  gamma: {kind: none, reason: a made-up gap}

# the product record of each definition
products:
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
  # built from a commit
  beta: {kind: compile-from-source, origin_proof: signed-commit}
  gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}

# the smoke check of each definition
smoke:
  alpha: {args: [], text: 'version="v${VERSION}"'}
  # beta prints its version and stops
  beta: {args: [--version], text: 'v=${VERSION} '}
  gamma: {entrypoint: [gamma], args: [--version], text: 'gamma version ${VERSION}'}

# a key that belongs to no definition
compat_ceiling: 92d
EOF
}
# fresh: the sandbox written new and committed. $SB/root is the repository;
# $SB/copy, where the copy goes, is not there yet
fresh() {
  rm -rf "$SB/root" "$SB/copy"
  mkdir -p "$SB/root/scripts" "$SB/root/docs"
  definition alpha; definition beta; definition gamma
  chart solo alpha
  chart pair beta gamma
  policy
  cat > "$SB/root/renovate.json5" <<'EOF'
{
  // the tracking scope, rendered
  // render-tracking:begin
  ignorePaths: [],
  // render-tracking:end
  customManagers: [],
}
EOF
  cp "$HERE/render-tracking.sh" "$HERE/definition-lib.sh" "$SB/root/scripts/"
  printf '#!/bin/sh\necho hello\n' > "$SB/root/scripts/hello.sh"
  chmod 755 "$SB/root/scripts/hello.sh"
  echo "as committed" > "$SB/root/docs/notes.md"
  ln -s ../docs/notes.md "$SB/root/scripts/notes-link"
  git -C "$SB/root" init -q \
    && git -C "$SB/root" add -A \
    && git -C "$SB/root" -c user.name=sandbox -c user.email=sandbox@example.invalid \
      -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "the sandbox"
}
# run: the script on the sandbox; rc its exit status, seen all it printed
run() { # off|removed
  seen=$("$COPY" "$1" "$SB/copy" "$SB/root" 2>&1); rc=$?
}
# not_run: says in plain words that the script was never there to judge
not_run() { # case name -> true, the case failed, when the script could not run
  if [ ! -e "$COPY" ]; then fail "$1" "the script is missing: no $COPY (exit=$rc)"
  elif [ "$rc" -eq 127 ]; then fail "$1" "exit=127: the script, or a command it calls, was not found" "$seen"
  else return 1; fi
}

# 1: 'off' copies the files as they stand in the working tree (Req 7.25).
# A job checks the tree it is given, so a copy of the last commit alone would
# leave out a change not yet committed and pass on files nobody has. The
# executable bit and the symlink matter to the checks that run in the copy: a
# suite without its bit does not start, and a link written out as a file, or
# pointing back into the original, is another tree than the one judged.
name="1: off copies the working tree: a changed file, an untracked file, the executable bit and a relative symlink"
sandbox_ok=1
fresh || sandbox_ok=0
echo "changed, not committed" > "$SB/root/docs/notes.md"
echo "never added" > "$SB/root/docs/untracked.md"
state=$(git -C "$SB/root" status --porcelain 2>&1)
# shellcheck disable=SC2016  # $1 and $2 are the inner shell's
active=$(bash -c '. "$1/definition-lib.sh"; active_definitions "$2"' _ "$HERE" "$SB/root" 2>&1)
tracking=$("$SB/root/scripts/render-tracking.sh" --check "$SB/root" 2>&1) || sandbox_ok=0
if [ "$sandbox_ok" -ne 1 ] \
  || [ "$state" != $' M docs/notes.md\n?? docs/untracked.md' ] \
  || [ "$active" != $'alpha\nbeta\ngamma' ] \
  || [ ! -x "$SB/root/scripts/hello.sh" ] || [ ! -L "$SB/root/scripts/notes-link" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" "active set: $active" "$tracking"
else
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    cmp -s "$SB/root/docs/notes.md" "$SB/copy/docs/notes.md" || wrong+=("docs/notes.md: the change not committed is not in the copy")
    cmp -s "$SB/root/docs/untracked.md" "$SB/copy/docs/untracked.md" || wrong+=("docs/untracked.md: the untracked file is not in the copy")
    cmp -s "$SB/root/scripts/hello.sh" "$SB/copy/scripts/hello.sh" || wrong+=("scripts/hello.sh: missing from the copy or its content differs")
    [ -x "$SB/copy/scripts/hello.sh" ] || wrong+=("scripts/hello.sh: not executable in the copy")
    if [ ! -L "$SB/copy/scripts/notes-link" ]; then wrong+=("scripts/notes-link: no symlink in the copy")
    else
      target=$(readlink "$SB/copy/scripts/notes-link")
      [ "$target" = ../docs/notes.md ] || wrong+=("scripts/notes-link: points to '$target', wanted '../docs/notes.md'")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 2: what git ignores and what the root's .git holds stay behind (Req 7.25).
# .keys/ holds real tokens in a working repository, and a copy handed to a job
# is no place for them. The .git is judged by a marker file and not by its
# absence, since the copy may be a repository of its own. The .gitignore, an
# ordinary untracked file here, must arrive, so an empty copy does not pass.
name="2: off leaves out an ignored file, .keys/token, and the content of the root's .git"
sandbox_ok=1
fresh || sandbox_ok=0
echo ".keys/" > "$SB/root/.gitignore"
mkdir "$SB/root/.keys"
echo "made-up text, no token" > "$SB/root/.keys/token"
echo "the root's own" > "$SB/root/.git/one-image-marker"
state=$(git -C "$SB/root" status --porcelain --ignored 2>&1)
if [ "$sandbox_ok" -ne 1 ] \
  || [ "$state" != $'?? .gitignore\n!! .keys/' ] \
  || [ ! -s "$SB/root/.keys/token" ] || [ ! -s "$SB/root/.git/one-image-marker" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state"
else
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    cmp -s "$SB/root/.gitignore" "$SB/copy/.gitignore" || wrong+=(".gitignore: missing from the copy or its content differs")
    [ ! -e "$SB/copy/.keys" ] || wrong+=(".keys: ignored by the root's .gitignore, but it is in the copy")
    [ ! -e "$SB/copy/.git/one-image-marker" ] || wrong+=(".git/one-image-marker: the content of the root's .git is in the copy")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 3: a tracked file deleted from disk, the deletion not committed, is left out
# and the run still succeeds (Req 7.25). git names such a file until the
# deletion is staged, and the copy is of the tree as it stands. The deleted
# file is the target of scripts/notes-link, so that link now dangles: the link
# itself is on disk and must arrive, which a check that follows links misses.
name="3: off leaves out a tracked file deleted from disk and keeps the symlink that dangles without it"
sandbox_ok=1
fresh || sandbox_ok=0
rm "$SB/root/docs/notes.md" || sandbox_ok=0
state=$(git -C "$SB/root" status --porcelain 2>&1)
cached=$(git -C "$SB/root" ls-files --cached -- docs/notes.md 2>&1)
if [ "$sandbox_ok" -ne 1 ] \
  || [ "$state" != ' D docs/notes.md' ] || [ "$cached" != docs/notes.md ] \
  || [ ! -L "$SB/root/scripts/notes-link" ] || [ -e "$SB/root/scripts/notes-link" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" "git ls-files --cached: $cached"
else
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    [ ! -e "$SB/copy/docs/notes.md" ] || wrong+=("docs/notes.md: deleted from the root's disk, but it is in the copy")
    cmp -s "$SB/root/scripts/hello.sh" "$SB/copy/scripts/hello.sh" || wrong+=("scripts/hello.sh: missing from the copy or its content differs")
    if [ ! -L "$SB/copy/scripts/notes-link" ]; then wrong+=("scripts/notes-link: the dangling symlink is not in the copy")
    else
      target=$(readlink "$SB/copy/scripts/notes-link")
      [ "$target" = ../docs/notes.md ] || wrong+=("scripts/notes-link: points to '$target', wanted '../docs/notes.md'")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 4: the copy's policy file is reduced to alpha, the kept definition: beta and
# gamma lose their line in active_set and their one-line entry under proofs,
# products and smoke (Req 7.25). Every other line stays byte for byte, a
# comment about a dropped definition among them, so the whole file is held
# against the text written out here. The file keeps its mode, and the root's
# own policy file is only read.
name="4: off reduces the copy's catalogue-policy.yaml to the kept definition, every other line as it was"
sandbox_ok=1
fresh || sandbox_ok=0
cat > "$SB/want-policy" <<'EOF'
# a policy file of the sandbox, cut down

# the definitions the catalogue builds
active_set:
  - alpha
  # beta and gamma share a chart

# how each definition is proved to work
proofs:
  alpha: {kind: chart}
  # gamma has no chart of its own

# the product record of each definition
products:
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
  # built from a commit

# the smoke check of each definition
smoke:
  alpha: {args: [], text: 'version="v${VERSION}"'}
  # beta prints its version and stops

# a key that belongs to no definition
compat_ceiling: 92d
EOF
cp "$SB/root/catalogue-policy.yaml" "$SB/root-policy" || sandbox_ok=0
# the text above is the sandbox's own policy without beta's and gamma's lines
state=$(grep -vE '^  (- )?(beta|gamma)(:|$)' "$SB/root/catalogue-policy.yaml" | diff - "$SB/want-policy" 2>&1) || sandbox_ok=0
if [ "$sandbox_ok" -ne 1 ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "its policy file against the wanted text: $state"
else
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    differs=$(diff "$SB/want-policy" "$SB/copy/catalogue-policy.yaml" 2>&1) \
      || wrong+=("catalogue-policy.yaml: the copy's is not the wanted text (< wanted, > in the copy)" "$differs")
    mode=$(stat -c %a "$SB/root/catalogue-policy.yaml"); got=$(stat -c %a "$SB/copy/catalogue-policy.yaml" 2>&1)
    [ "$got" = "$mode" ] || wrong+=("catalogue-policy.yaml: mode $got in the copy, wanted $mode")
    cmp -s "$SB/root-policy" "$SB/root/catalogue-policy.yaml" || wrong+=("catalogue-policy.yaml: the root's own file was changed")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 5: a record written over several lines goes whole, be it the first, a middle or
# the last one of its map, and nothing around it goes with it (Req 7.25). The
# YAML parser says a block record ends where the next key starts, past the
# comments and blank lines between, so a reduction that trusts it eats those,
# and the next record's first line too. Under products beta is first, alpha, the
# kept one, stands in the middle and gamma is last; under smoke beta is the
# middle one. A comment line inside a dropped record goes with the record; one
# between two records, or behind the last one, stays.
name="5: off drops a multi-line block record whole, first, middle or last in its map, and keeps the comments and blank lines around it"
sandbox_ok=1
fresh || sandbox_ok=0
cat > "$SB/root/catalogue-policy.yaml" <<'EOF'
# a policy file of the sandbox, with block records

active_set:
  - alpha
  - beta
  - gamma

# the product record of each definition
products:
  # above the first record
  beta:
    kind: compile-from-source
    # inside beta's record
    origin_proof: signed-commit
  # between beta and alpha
  alpha:
    kind: compile-from-source
    # inside alpha's record
    origin_proof: signed-tag

  # between alpha and gamma
  gamma:
    kind: tarball-repackage
    origin_proof: cross-origin-checksum

# the smoke check of each definition
smoke:
  alpha:
    args: []
    text: |
      alpha ${VERSION}
      ready
  # between alpha and beta
  beta:
    args: [--version]
    text: |
      beta ${VERSION}
      # a line of the text, no comment
      ready
  # between beta and gamma
  gamma:
    text: gamma
    args:
      - --config
      - none

# a key that belongs to no definition
compat_ceiling: 92d
EOF
cat > "$SB/want-policy" <<'EOF'
# a policy file of the sandbox, with block records

active_set:
  - alpha

# the product record of each definition
products:
  # above the first record
  # between beta and alpha
  alpha:
    kind: compile-from-source
    # inside alpha's record
    origin_proof: signed-tag

  # between alpha and gamma

# the smoke check of each definition
smoke:
  alpha:
    args: []
    text: |
      alpha ${VERSION}
      ready
  # between alpha and beta
  # between beta and gamma

# a key that belongs to no definition
compat_ceiling: 92d
EOF
# both texts are read as YAML: the wanted one is the sandbox's without beta and gamma
state=$(python3 - "$SB/root/catalogue-policy.yaml" "$SB/want-policy" 2>&1 <<'PY'
import sys, yaml
have, want = (yaml.safe_load(open(p, encoding="utf-8")) for p in sys.argv[1:])
names = ["alpha", "beta", "gamma"]
assert have["active_set"] == names, "active_set is not alpha, beta, gamma"
have["active_set"] = names[:1]
for section in ("products", "smoke"):
    assert sorted(have[section]) == names, section + " does not hold all three"
    have[section] = {"alpha": have[section]["alpha"]}
assert have == want, "the wanted text is not the sandbox's policy without beta and gamma"
PY
) || sandbox_ok=0
if [ "$sandbox_ok" -ne 1 ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "$state"
else
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    differs=$(diff "$SB/want-policy" "$SB/copy/catalogue-policy.yaml" 2>&1)
    if [ -n "$differs" ]; then
      fail "$name" "catalogue-policy.yaml: the copy's is not the wanted text (< wanted, > in the copy)" "$differs" "$seen"
    else pass "$name"; fi
  fi
fi

# 6: a map that held only other definitions is left as an empty map and not as
# a bare key (Req 7.25). A key with nothing behind it is null in YAML, and the
# policy schema wants a map. Here proofs names beta alone, so its key line
# becomes 'proofs: {}', the comment behind it kept, and so is the comment line
# inside the section. A second run has a policy file with no proofs at all: none
# is written into the copy. proof_entries, the reader the checks use, must take
# both copies and print no line; it reads a bare key as empty too, so it is the
# comparison of the whole file that tells the two apart.
name="6: off writes a map left without entries as '{}' on its key line, the comment there kept, and adds no proofs where there is none"
wrong=()
for proofs in beta absent; do
  sandbox_ok=1
  fresh || sandbox_ok=0
  cat > "$SB/root/catalogue-policy.yaml" <<'EOF'
# a policy file of the sandbox, where alpha has no proofs entry

active_set:
  - alpha
  - beta
  - gamma

# what no chart proves
proofs:  # a definition not named here is proved by its chart
  # beta has no chart of its own
  beta: {kind: none, reason: a made-up gap}

# the product record of each definition
products:
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
  beta: {kind: compile-from-source, origin_proof: signed-commit}
  gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}
EOF
  cat > "$SB/want-policy" <<'EOF'
# a policy file of the sandbox, where alpha has no proofs entry

active_set:
  - alpha

# what no chart proves
proofs: {}  # a definition not named here is proved by its chart
  # beta has no chart of its own

# the product record of each definition
products:
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
EOF
  want_entries=$'beta\tnone\ta made-up gap'
  if [ "$proofs" = absent ]; then
    # the section goes from both texts, its comment and the blank line behind it too
    sed -i '/^# what no chart proves$/,/^$/d' "$SB/root/catalogue-policy.yaml" "$SB/want-policy" || sandbox_ok=0
    want_entries=""
  fi
  # both texts are read as YAML: proofs is as this run needs it in each
  state=$(python3 - "$proofs" "$SB/root/catalogue-policy.yaml" "$SB/want-policy" 2>&1 <<'PY'
import sys, yaml
have, want = (yaml.safe_load(open(p, encoding="utf-8")) for p in sys.argv[2:])
assert have["active_set"] == ["alpha", "beta", "gamma"], "active_set is not alpha, beta, gamma"
if sys.argv[1] == "absent":
    assert "proofs" not in have and "proofs" not in want, "proofs is there"
else:
    assert list(have["proofs"]) == ["beta"], "proofs does not hold beta alone"
    assert want["proofs"] == {}, "the wanted proofs is not an empty map"
PY
  ) || sandbox_ok=0
  # shellcheck disable=SC2016  # $1 and $2 are the inner shell's
  entries=$(bash -c '. "$1/definition-lib.sh"; proof_entries "$2"' _ "$HERE" "$SB/root" 2>&1) || sandbox_ok=0
  if [ "$sandbox_ok" -ne 1 ] || [ "$entries" != "$want_entries" ]; then
    wrong+=("proofs $proofs: the sandbox is not as the case needs it, the script was not run" "$state" "proof_entries: $entries")
    continue
  fi
  run off
  if [ "$rc" -ne 0 ]; then wrong+=("proofs $proofs: exit=$rc, wanted 0" "$seen"); continue; fi
  differs=$(diff "$SB/want-policy" "$SB/copy/catalogue-policy.yaml" 2>&1) \
    || wrong+=("proofs $proofs: the copy's catalogue-policy.yaml is not the wanted text (< wanted, > in the copy)" "$differs")
  # shellcheck disable=SC2016  # $1 and $2 are the inner shell's
  entries=$(bash -c '. "$1/definition-lib.sh"; proof_entries "$2"' _ "$HERE" "$SB/copy" 2>&1); rc=$?
  if [ "$rc" -ne 0 ] || [ -n "$entries" ]; then
    wrong+=("proofs $proofs: proof_entries on the copy: exit=$rc, wanted 0 and no line" "$entries")
  fi
done
if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi

# 7: a policy file that cannot be reduced by lines is refused, and nothing is
# written (Req 7.25). The reduction takes whole lines, so a map or a list
# written on one line loses the kept definition with the others, and a copy
# made from that would be judged as something the repository never said. Four
# runs: products as one flow map on one line; active_set as one flow list on
# one line; an anchor that goes with beta's record while alpha's smoke check
# still points at it, so the reduced text no longer parses; and an empty
# active_set, which active_definitions refuses itself, its own line being
# enough there. Each ends in exit 2 with one ::error line on standard error, no
# traceback beside it, and no target directory.
name="7: off refuses a policy file it cannot reduce by lines: exit 2, one ::error line on standard error, nothing written"
wrong=()
for shape in products-flow active-set-flow lost-anchor active-set-empty; do
  sandbox_ok=1
  fresh || sandbox_ok=0
  cp "$SB/root/catalogue-policy.yaml" "$SB/root-policy" || sandbox_ok=0
  want_line='^::error::one-image-copy: .+ \(Req 7\.25\)$'
  case "$shape" in
    products-flow)
      flow='products: {alpha: {kind: compile-from-source, origin_proof: signed-tag}, beta: {kind: compile-from-source, origin_proof: signed-commit}, gamma: {kind: tarball-repackage, origin_proof: cross-origin-checksum}}'
      edit=(-e "/^products:\$/,/^\$/c\\$flow") ;;
    active-set-flow) edit=(-e '/^active_set:$/,/^$/c\active_set: [alpha, beta, gamma]') ;;
    lost-anchor)
      edit=(-e 's/origin_proof: signed-commit/origin_proof: \&proof signed-commit/'
        -e '/^smoke:$/,/^$/s/^  alpha: .*/  alpha: {args: [], text: *proof }/') ;;
    active-set-empty)
      edit=(-e '/^active_set:$/,/^$/c\active_set: []')
      want_line='^::error.*active_definitions: .+' ;;
  esac
  sed -i "${edit[@]}" "$SB/root/catalogue-policy.yaml" || sandbox_ok=0
  # the edit is read back as YAML: it says what the sandbox's own policy says,
  # but for the one value the last two runs change
  state=$(python3 - "$shape" "$SB/root-policy" "$SB/root/catalogue-policy.yaml" 2>&1 <<'PY'
import sys, yaml
want, have = (yaml.safe_load(open(p, encoding="utf-8")) for p in sys.argv[2:])
lines = open(sys.argv[3], encoding="utf-8").read().splitlines()
shape = sys.argv[1]
if shape == "products-flow":
    assert any(l.startswith("products: {alpha: ") for l in lines), "products is not on one line"
elif shape == "active-set-flow":
    assert "active_set: [alpha, beta, gamma]" in lines, "active_set is not on one line"
elif shape == "lost-anchor":
    want["smoke"]["alpha"]["text"] = "signed-commit"
else:
    want["active_set"] = []
assert have == want, "the edited policy does not say what this run needs"
PY
  ) || sandbox_ok=0
  if [ "$sandbox_ok" -ne 1 ] || [ -e "$SB/copy" ]; then
    wrong+=("$shape: the sandbox is not as the case needs it, the script was not run" "$state")
    continue
  fi
  # not run(): standard error is judged by itself here
  "$COPY" off "$SB/copy" "$SB/root" > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
  before=${#wrong[@]}
  [ "$rc" -eq 2 ] || wrong+=("$shape: exit=$rc, wanted 2")
  if [ "$(wc -l < "$SB/err")" -ne 1 ] || ! grep -qE "$want_line" "$SB/err"; then
    wrong+=("$shape: standard error is not one line of the shape $want_line, it has $(wc -l < "$SB/err") line(s)")
  fi
  [ ! -e "$SB/copy" ] || wrong+=("$shape: the target directory was written")
  [ "${#wrong[@]}" -eq "$before" ] || [ -z "$seen" ] || wrong+=("$shape: it printed:" "$seen")
done
if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi

# 8: the copy's renovate.json5 is rendered again for the reduced policy file, by
# the copy's own scripts/render-tracking.sh run on the copy (Req 7.25). The
# tracking scope is derived from active_set, so a copy that kept the root's
# block would fail its own --check for a reason that is no finding. The copy's
# script counts, not the one beside one-image-copy.sh: a change to it is part
# of the tree a job judges. So the sandbox's script gets one more line, which
# writes the directory it runs from into a marker file. beta and gamma are
# still on disk and no longer active, and chart/pair deploys only those two,
# so three paths are ignored; chart/solo deploys alpha and is not. The root's
# own renovate.json5 is only read.
name="8: off renders the copy's renovate.json5 with the copy's own scripts/render-tracking.sh, and its --check passes on the copy"
sandbox_ok=1
fresh || sandbox_ok=0
# shellcheck disable=SC2016  # the sandbox's script expands $0, not this one
sed -i '1a (cd "$(dirname "$0")" && pwd -P) >> "'"$SB"'/tracking-ran"' "$SB/root/scripts/render-tracking.sh" || sandbox_ok=0
cat > "$SB/want-renovate" <<'EOF'
{
  // the tracking scope, rendered
  // render-tracking:begin
  ignorePaths: [
    "image/beta/**", // inactive definition (catalogue-policy.yaml active_set)
    "image/gamma/**", // inactive definition (catalogue-policy.yaml active_set)
    "chart/pair/**", // chart adaptation deploying no active definition
  ],
  // render-tracking:end
  customManagers: [],
}
EOF
cp "$SB/root/renovate.json5" "$SB/root-renovate" || sandbox_ok=0
# the extra line is harmless: the root's --check still passes, and leaves the marker
rm -f "$SB/tracking-ran"
tracking=$("$SB/root/scripts/render-tracking.sh" --check "$SB/root" 2>&1) || sandbox_ok=0
ran=$(cat "$SB/tracking-ran" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ "$ran" != "$(cd "$SB/root/scripts" && pwd -P)" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "$tracking" "marker file: $ran"
else
  rm -f "$SB/tracking-ran"
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    # read before the --check below, which writes the marker too
    ran=$(sort -u "$SB/tracking-ran" 2>/dev/null)
    if [ -z "$ran" ]; then wrong+=("scripts/render-tracking.sh: the copy's own was not run, there is no marker file")
    elif [ "$ran" != "$(cd "$SB/copy/scripts" && pwd -P)" ]; then wrong+=("scripts/render-tracking.sh: run from another place than the copy's scripts/:" "$ran"); fi
    differs=$(diff "$SB/want-renovate" "$SB/copy/renovate.json5" 2>&1) \
      || wrong+=("renovate.json5: the copy's is not the wanted text (< wanted, > in the copy)" "$differs")
    tracking=$("$SB/copy/scripts/render-tracking.sh" --check "$SB/copy" 2>&1); rc=$?
    [ "$rc" -eq 0 ] || wrong+=("render-tracking.sh --check on the copy: exit=$rc, wanted 0" "$tracking")
    cmp -s "$SB/root-renovate" "$SB/root/renovate.json5" || wrong+=("renovate.json5: the root's own file was changed")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 9: the copy is a git repository of its own, with one commit that holds every
# copied file (Req 7.25). The checks that run in the copy ask git for its files
# and its state, so a file left out of the commit is a file they never judge.
# docs/forced.md is tracked by the root although its .gitignore names it: it is
# copied, and a plain 'git add -A' in the copy would pass over it, with a clean
# status all the same, so the file lists are compared too. An ignored file the
# root does not track is in neither list. A status that is not clean also says
# that the commit came before the last write, renovate.json5's rendering. The
# script runs with an empty HOME and a global git config that has no user and
# signs every commit with a program that always fails, so it must bring its
# identity and commit.gpgsign=false itself. The .invalid addresses belong to nobody.
name="9: off makes the copy a git repository with one unsigned commit of every copied file, a tracked but ignored one too, and a clean status"
sandbox_ok=1
fresh || sandbox_ok=0
printf '%s\n' docs/forced.md .keys/ > "$SB/root/.gitignore"
echo "tracked, though ignored" > "$SB/root/docs/forced.md"
git -C "$SB/root" add -f docs/forced.md || sandbox_ok=0
mkdir "$SB/root/.keys" "$SB/home" || sandbox_ok=0
echo "made-up text, no token" > "$SB/root/.keys/token"
printf '[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = /bin/false\n' > "$SB/gitconfig"
# the caller's own identity and the machine's git config stay out of it
git_env=(env -u EMAIL -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL
  GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$SB/gitconfig" HOME="$SB/home")
state=$(git -C "$SB/root" status --porcelain --ignored 2>&1)
config=$("${git_env[@]}" git config --list --global 2>&1)
want_files=$("${git_env[@]}" git -C "$SB/root" ls-files --cached --others --exclude-standard 2>&1 | LC_ALL=C sort)
if [ "$sandbox_ok" -ne 1 ] \
  || [ "$state" != $'A  docs/forced.md\n?? .gitignore\n!! .keys/' ] \
  || [ "$config" != $'commit.gpgsign=true\ngpg.program=/bin/false' ] \
  || ! grep -qx docs/forced.md <<< "$want_files" || grep -q '^\.keys/' <<< "$want_files"; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state" "global git config: $config" "files: $want_files"
else
  # not run(): the script gets an environment of its own here
  seen=$("${git_env[@]}" "$COPY" off "$SB/copy" "$SB/root" 2>&1 < /dev/null); rc=$?
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  elif [ ! -d "$SB/copy/.git" ]; then fail "$name" "the copy is no git repository of its own: it has no .git directory" "$seen"
  else
    wrong=()
    commits=$("${git_env[@]}" git -C "$SB/copy" rev-list --all --count 2>&1)
    [ "$commits" = 1 ] || wrong+=("commits in the copy: $commits, wanted 1")
    files=$("${git_env[@]}" git -C "$SB/copy" ls-files 2>&1 | LC_ALL=C sort)
    differs=$(diff <(echo "$want_files") <(echo "$files")) \
      || wrong+=("git ls-files: the copy's list is not the root's (< wanted, > in the copy)" "$differs")
    state=$("${git_env[@]}" git -C "$SB/copy" status --porcelain 2>&1)
    [ -z "$state" ] || wrong+=("git status: not clean in the copy" "$state")
    for who in author:%ae committer:%ce; do
      email=$("${git_env[@]}" git -C "$SB/copy" log -1 --format="${who#*:}" 2>&1)
      [[ "$email" == *@*.invalid ]] || wrong+=("${who%%:*} email: '$email', wanted one that ends in .invalid")
    done
    if "${git_env[@]}" git -C "$SB/copy" cat-file commit HEAD 2>&1 | grep -q '^gpgsig'; then wrong+=("the commit is signed"); fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}" "$seen"; else pass "$name"; fi
  fi
fi

# 10: a run that succeeds says what it did in one line on standard output, and
# nothing on standard error (Req 7.25). The line stands in the job's log above
# the checks, so it names the form, the kept definition, how many others were
# switched off and the target. The number counts the other active definitions:
# delta is on disk and was never active, so it is not one of them, and a count
# of the directories under image/ would say 3. render-tracking.sh prints a line
# of its own about the copy, which would say nothing here and is not shown.
name="10: off prints one line on standard output, with the form, the kept definition, the number switched off and the target, and nothing on standard error"
sandbox_ok=1
fresh || sandbox_ok=0
definition delta || sandbox_ok=0
# shellcheck disable=SC2016  # $1 and $2 are the inner shell's
active=$(bash -c '. "$1/definition-lib.sh"; active_definitions "$2"' _ "$HERE" "$SB/root" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ "$active" != $'alpha\nbeta\ngamma' ] || [ ! -s "$SB/root/image/delta/image.yaml" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "active set: $active"
else
  echo "one-image-copy: off: kept alpha, 2 other definition(s) switched off, in $SB/copy" > "$SB/want-out"
  # not run(): standard output and standard error are judged apart here
  "$COPY" off "$SB/copy" "$SB/root" > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    differs=$(diff "$SB/want-out" "$SB/out" 2>&1) \
      || wrong+=("standard output is not the one wanted line (< wanted, > printed)" "$differs")
    [ ! -s "$SB/err" ] || wrong+=("standard error is not empty:" "$(cat "$SB/err")")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi
  fi
fi

# 11: wrong arguments are refused before anything is read or written (Req 7.25).
# A job that passes a wrong form or loses an argument must not go on with a copy
# nobody asked for, or stop with the shell's own message about an unbound
# variable. Each run ends in exit 2 with one ::error line on standard error that
# gives the usage, and for the unknown form names it too, and prints nothing on
# standard output. The runs start in an empty directory, so a file written to a
# relative path shows as well. The root is given wherever the run has room for
# it, so a run that is not refused works on the sandbox.
name="11: wrong arguments are refused: exit 2, one ::error line with the usage on standard error, nothing on standard output, nothing written"
usage='one-image-copy.sh off|removed <new directory> [root]'
wrong=()
for shape in no-argument one-argument four-arguments empty-target unknown-form; do
  sandbox_ok=1
  fresh || sandbox_ok=0
  rm -rf "$SB/cwd"
  mkdir "$SB/cwd" || sandbox_ok=0
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  case "$shape" in
    no-argument) args=() ;;
    one-argument) args=(off) ;;
    four-arguments) args=(off "$SB/copy" "$SB/root" extra) ;;
    empty-target) args=(off "" "$SB/root") ;;
    unknown-form) args=(on "$SB/copy" "$SB/root") ;;
  esac
  if [ "$sandbox_ok" -ne 1 ] || [ -n "$state" ] || [ -e "$SB/copy" ]; then
    wrong+=("$shape: the sandbox is not as the case needs it, the script was not run" "git status: $state")
    continue
  fi
  # not run(): the arguments differ, and the two outputs are judged apart
  (cd "$SB/cwd" && exec "$COPY" "${args[@]}") > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
  before=${#wrong[@]}
  [ "$rc" -eq 2 ] || wrong+=("$shape: exit=$rc, wanted 2")
  if [ "$(wc -l < "$SB/err")" -ne 1 ] || ! grep -qE '^::error::one-image-copy: .+ \(Req 7\.25\)$' "$SB/err"; then
    wrong+=("$shape: standard error is not one line of the shape ::error::one-image-copy: <what> (Req 7.25), it has $(wc -l < "$SB/err") line(s)")
  fi
  grep -qF "$usage" "$SB/err" || wrong+=("$shape: standard error does not give the usage, $usage")
  if [ "$shape" = unknown-form ] && ! grep -qF "'on'" "$SB/err"; then wrong+=("$shape: standard error does not name the form 'on'"); fi
  [ ! -s "$SB/out" ] || wrong+=("$shape: standard output is not empty")
  [ ! -e "$SB/copy" ] || wrong+=("$shape: the target directory was written")
  [ -z "$(ls -A "$SB/cwd")" ] || wrong+=("$shape: something was written to the working directory")
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  [ -z "$state" ] || wrong+=("$shape: the root was changed" "$state")
  [ "${#wrong[@]}" -eq "$before" ] || [ -z "$seen" ] || wrong+=("$shape: it printed:" "$seen")
done
if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi

# 12: a target that is already there is refused and left alone (Req 7.25). A
# copy written into it would mix with what it holds, and the job would judge a
# tree that is neither. A dangling symlink counts as there, although a test
# with -e alone says it is not: the copy would land wherever it points. With a
# slash behind it, -L alone follows it too and misses it, so that spelling has
# a run of its own. Each run ends in exit 2 with one ::error line on standard
# error that names the target, and prints nothing on standard output. What the
# target is, its inode, mode, time and content are compared before and after.
name="12: a target that exists is refused: exit 2, one ::error line that names it, and it stays as it was: a file, an empty directory, a dangling symlink, the same with a trailing slash"
# target_state: all the case compares of the target, and of where its link points
target_state() {
  stat -c '%F, inode %i, mode %a, changed %Y' "$SB/copy" 2>&1
  if [ -L "$SB/copy" ]; then echo "points to $(readlink "$SB/copy")"
  elif [ -d "$SB/copy" ]; then echo "holds: $(ls -A "$SB/copy")"
  else echo "text: $(cat "$SB/copy" 2>&1)"; fi
  if [ -e "$SB/nowhere" ] || [ -L "$SB/nowhere" ]; then echo "$SB/nowhere is there"; else echo "$SB/nowhere is not there"; fi
}
wrong=()
for shape in file empty-directory dangling-symlink dangling-symlink-slash; do
  sandbox_ok=1
  fresh || sandbox_ok=0
  rm -rf "$SB/nowhere"
  target="$SB/copy"
  case "$shape" in
    file) echo "was here first" > "$SB/copy"; kind="regular file" ;;
    empty-directory) mkdir "$SB/copy"; kind="directory" ;;
    dangling-symlink) ln -s "$SB/nowhere" "$SB/copy"; kind="symbolic link" ;;
    dangling-symlink-slash) ln -s "$SB/nowhere" "$SB/copy"; kind="symbolic link"; target="$SB/copy/" ;;
  esac
  was=$(target_state)
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  if [ "$sandbox_ok" -ne 1 ] || [ -n "$state" ] || [ -e "$SB/nowhere" ] || [ "${was%%,*}" != "$kind" ]; then
    wrong+=("$shape: the sandbox is not as the case needs it, the script was not run" "git status: $state" "target: $was")
    continue
  fi
  # not run(): the target's spelling differs, and the two outputs are judged apart
  "$COPY" off "$target" "$SB/root" > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
  before=${#wrong[@]}
  [ "$rc" -eq 2 ] || wrong+=("$shape: exit=$rc, wanted 2")
  if [ "$(wc -l < "$SB/err")" -ne 1 ] || ! grep -qE '^::error::one-image-copy: .+ \(Req 7\.25\)$' "$SB/err"; then
    wrong+=("$shape: standard error is not one line of the shape ::error::one-image-copy: <what> (Req 7.25), it has $(wc -l < "$SB/err") line(s)")
  fi
  grep -qF "$SB/copy" "$SB/err" || wrong+=("$shape: standard error does not name the target, $SB/copy")
  [ ! -s "$SB/out" ] || wrong+=("$shape: standard output is not empty")
  differs=$(diff <(echo "$was") <(target_state)) || wrong+=("$shape: the target is not as it was (< before, > after)" "$differs")
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  [ -z "$state" ] || wrong+=("$shape: the root was changed" "$state")
  [ "${#wrong[@]}" -eq "$before" ] || [ -z "$seen" ] || wrong+=("$shape: it printed:" "$seen")
done
if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi

# 13: a target inside the root is refused (Req 7.25). The copy would land in the
# tree it is taken from, where the original's own checks and the next copy would
# find it. The path is judged by where it leads and not by how it is written, so
# four spellings are run: directly, through .., relative from inside the root,
# and through a symlink outside the root that points into it. Each ends in exit
# 2 with one ::error line on standard error and nothing on standard output. The
# root's files and directories, their inodes, modes and times, are compared
# before and after, so an empty directory, or one made and removed again, shows
# too. The last run is the other side: root-copy, next to the root, only starts
# with the root's name, so a comparison of bare text would refuse it. It must
# be written.
name="13: a target inside the root is refused: exit 2, one ::error line, nothing written in the root: directly, through .., relative, through a symlink; a sibling whose name starts with the root's is allowed"
# root_state: every file and directory of the root, the root itself among them,
# without what is in .git, where git status may write
root_state() { find "$SB/root" -path "$SB/root/.git" -prune -o -printf '%p, type %y, inode %i, mode %m, changed %T@\n' 2>&1 | LC_ALL=C sort; }
wrong=()
for shape in direct dot-dot relative symlink sibling; do
  sandbox_ok=1
  fresh || sandbox_ok=0
  rm -rf "$SB/link" "$SB/root-copy"
  ln -s "$SB/root/docs" "$SB/link" || sandbox_ok=0
  from="$SB"
  case "$shape" in
    direct) target="$SB/root/copy"; lands="$SB/root/copy" ;;
    dot-dot) target="$SB/root/../root/copy"; lands="$SB/root/copy" ;;
    relative) target=copy; lands="$SB/root/copy"; from="$SB/root" ;;
    symlink) target="$SB/link/copy"; lands="$SB/root/docs/copy" ;;
    sibling) target="$SB/root-copy"; lands="$SB/root-copy" ;;
  esac
  resolved=$(cd "$from" && realpath -m "$target"); wanted=$(realpath -m "$lands")
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  if [ "$sandbox_ok" -ne 1 ] || [ -n "$state" ] || [ "$resolved" != "$wanted" ] || [ -e "$lands" ]; then
    wrong+=("$shape: the sandbox is not as the case needs it, the script was not run" "git status: $state" "the target leads to $resolved, wanted $wanted")
    continue
  fi
  was=$(root_state)
  # not run(): target and working directory differ, and the two outputs are judged apart
  (cd "$from" && exec "$COPY" off "$target" "$SB/root") > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
  before=${#wrong[@]}
  if [ "$shape" = sibling ]; then
    [ "$rc" -eq 0 ] || wrong+=("$shape: exit=$rc, wanted 0")
    [ -s "$lands/catalogue-policy.yaml" ] || wrong+=("$shape: the copy was not written")
  else
    [ "$rc" -eq 2 ] || wrong+=("$shape: exit=$rc, wanted 2")
    if [ "$(wc -l < "$SB/err")" -ne 1 ] || ! grep -qE '^::error::one-image-copy: .+ \(Req 7\.25\)$' "$SB/err"; then
      wrong+=("$shape: standard error is not one line of the shape ::error::one-image-copy: <what> (Req 7.25), it has $(wc -l < "$SB/err") line(s)")
    fi
    [ ! -s "$SB/out" ] || wrong+=("$shape: standard output is not empty")
    [ ! -e "$lands" ] || wrong+=("$shape: the target was written inside the root")
  fi
  [ "$was" = "$(root_state)" ] || wrong+=("$shape: the root is not as it was")
  [ "${#wrong[@]}" -eq "$before" ] || [ -z "$seen" ] || wrong+=("$shape: it printed:" "$seen")
done
if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi

# 14: a root that is no git repository of its own is refused (Req 7.25). git
# names the files to copy, so outside any repository there is nothing to go by,
# and in a subdirectory of one git answers for the repository around it. Three
# such roots are run: a copy of the sandbox without its .git, the same copy
# inside another repository, and a root that does not exist. The first two hold
# a policy file that reads well, so nothing but the missing repository is wrong
# with them. Each ends in exit 2 with one ::error line on standard error that
# names the root, without git's own message, and nothing on standard output. No
# copy is written, and the root's files, inodes, modes and times are compared
# before and after. The last run is the other side: a symlink to the sandbox's
# root is the same repository by its physical path. It must be copied.
name="14: a root that is no git repository of its own is refused: exit 2, one ::error line that names it, without git's message, nothing written: outside any repository, a subdirectory of one, a missing root; a symlink to a repository is allowed"
# given_state: every file and directory of the root the run is given
given_state() { find "$given" -printf '%p, type %y, inode %i, mode %m, changed %T@\n' 2>&1 | LC_ALL=C sort; }
wrong=()
for shape in no-repository subdirectory missing symlink; do
  sandbox_ok=1
  fresh || sandbox_ok=0
  rm -rf "$SB/plain" "$SB/outer" "$SB/missing" "$SB/root-link"
  case "$shape" in
    no-repository)
      given="$SB/plain"; top=none
      { cp -a "$SB/root" "$given" && rm -rf "$given/.git"; } || sandbox_ok=0 ;;
    subdirectory)
      given="$SB/outer/inner"; top=$(realpath -m "$SB/outer")
      { mkdir "$SB/outer" && git -C "$SB/outer" init -q && cp -a "$SB/root" "$given" && rm -rf "$given/.git"; } || sandbox_ok=0 ;;
    missing) given="$SB/missing"; top=none ;;
    symlink)
      given="$SB/root-link"; top=$(realpath -m "$SB/root")
      ln -s "$SB/root" "$given" || sandbox_ok=0 ;;
  esac
  found=$(git -C "$given" rev-parse --show-toplevel 2> /dev/null) || found=none
  if [ "$shape" = missing ]; then
    active=""
    [ ! -e "$given" ] || sandbox_ok=0
  else
    # shellcheck disable=SC2016  # $1 and $2 are the inner shell's
    active=$(bash -c '. "$1/definition-lib.sh"; active_definitions "$2"' _ "$HERE" "$given" 2>&1)
    [ "$active" = $'alpha\nbeta\ngamma' ] || sandbox_ok=0
  fi
  if [ "$sandbox_ok" -ne 1 ] || [ "$found" != "$top" ] || [ -e "$SB/copy" ]; then
    wrong+=("$shape: the sandbox is not as the case needs it, the script was not run" "git's top directory: $found, wanted $top" "active set: $active")
    continue
  fi
  was=$(given_state)
  # not run(): the root differs, and the two outputs are judged apart
  "$COPY" off "$SB/copy" "$given" > "$SB/out" 2> "$SB/err"; rc=$?
  seen=$(cat "$SB/out" "$SB/err")
  before=${#wrong[@]}
  if [ "$shape" = symlink ]; then
    [ "$rc" -eq 0 ] || wrong+=("$shape: exit=$rc, wanted 0")
    [ -s "$SB/copy/catalogue-policy.yaml" ] || wrong+=("$shape: the copy was not written")
  else
    [ "$rc" -eq 2 ] || wrong+=("$shape: exit=$rc, wanted 2")
    if [ "$(wc -l < "$SB/err")" -ne 1 ] || ! grep -qE '^::error::one-image-copy: .+ \(Req 7\.25\)$' "$SB/err"; then
      wrong+=("$shape: standard error is not one line of the shape ::error::one-image-copy: <what> (Req 7.25), it has $(wc -l < "$SB/err") line(s)")
    fi
    grep -qF "$given" "$SB/err" || wrong+=("$shape: standard error does not name the root, $given")
    if grep -qF 'fatal:' "$SB/err"; then wrong+=("$shape: standard error shows git's own message"); fi
    [ ! -s "$SB/out" ] || wrong+=("$shape: standard output is not empty")
    [ ! -e "$SB/copy" ] || wrong+=("$shape: the target directory was written")
  fi
  [ "$was" = "$(given_state)" ] || wrong+=("$shape: the root is not as it was")
  [ "${#wrong[@]}" -eq "$before" ] || [ -z "$seen" ] || wrong+=("$shape: it printed:" "$seen")
done
if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi

# 15: 'removed' deletes the directory of every definition but the kept one
# (Req 7.25). off leaves them on disk and only takes them out of the active set;
# removed is the tree of a catalogue that never had them. So delta, on disk and
# never active, goes too, and the number in the printed line counts the
# directories deleted: 3, where the other active definitions are 2. delta holds
# a directory of its own, which is no definition and is not counted. The plain
# file image/.gitkeep stays. The policy file is the one off writes. The
# directories must be gone before render-tracking.sh runs and before the commit:
# the copy's renovate.json5 names no path under image/, its --check passes, and
# git sees nothing changed in the copy. off runs first, on the same sandbox, and
# must still keep every directory. What becomes of the charts is not judged here.
name="15: removed deletes every image directory but the kept one's, an inactive one too, keeps image/.gitkeep, reduces the policy file as off does and prints how many it deleted; off keeps them all"
sandbox_ok=1
fresh || sandbox_ok=0
definition delta || sandbox_ok=0
{ mkdir "$SB/root/image/delta/files" && echo "a file of delta" > "$SB/root/image/delta/files/extra" && : > "$SB/root/image/.gitkeep"; } || sandbox_ok=0
# shellcheck disable=SC2016  # $1 and $2 are the inner shell's
active=$(bash -c '. "$1/definition-lib.sh"; active_definitions "$2"' _ "$HERE" "$SB/root" 2>&1)
all=$'.gitkeep\nalpha\nbeta\ndelta\ngamma'
held=$(LC_ALL=C ls -A "$SB/root/image" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ "$active" != $'alpha\nbeta\ngamma' ] || [ "$held" != "$all" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "active set: $active" "image/ holds:" "$held"
else
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "off: exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    differs=$(diff -r "$SB/root/image" "$SB/copy/image" 2>&1) || wrong+=("off: image/ is not the root's (< root, > copy)" "$differs")
    cp "$SB/copy/catalogue-policy.yaml" "$SB/off-policy" || wrong+=("off: the copy has no catalogue-policy.yaml")
    rm -rf "$SB/copy"
    echo "one-image-copy: removed: kept alpha, 3 other definition(s) removed, in $SB/copy" > "$SB/want-out"
    # not run(): standard output and standard error are judged apart here
    "$COPY" removed "$SB/copy" "$SB/root" > "$SB/out" 2> "$SB/err"; rc=$?
    if [ "$rc" -ne 0 ]; then wrong+=("removed: exit=$rc, wanted 0" "$(cat "$SB/out" "$SB/err")")
    else
      differs=$(diff <(printf '.gitkeep\nalpha\n') <(LC_ALL=C ls -A "$SB/copy/image" 2>&1)) \
        || wrong+=("removed: image/ does not hold .gitkeep and alpha alone (< wanted, > in the copy)" "$differs")
      differs=$(diff -r "$SB/root/image/alpha" "$SB/copy/image/alpha" 2>&1) || wrong+=("removed: image/alpha is not the root's (< root, > copy)" "$differs")
      differs=$(diff "$SB/off-policy" "$SB/copy/catalogue-policy.yaml" 2>&1) \
        || wrong+=("removed: catalogue-policy.yaml is not the one off writes (< off, > removed)" "$differs")
      if differs=$(grep -F '"image/' "$SB/copy/renovate.json5"); then wrong+=("removed: renovate.json5 still names a path under image/:" "$differs"); fi
      tracking=$("$SB/copy/scripts/render-tracking.sh" --check "$SB/copy" 2>&1) || wrong+=("removed: render-tracking.sh --check fails on the copy" "$tracking")
      differs=$(git -C "$SB/copy" status --porcelain 2>&1)
      [ -z "$differs" ] || wrong+=("removed: the copy differs from its own commit" "$differs")
      differs=$(diff "$SB/want-out" "$SB/out" 2>&1) \
        || wrong+=("removed: standard output is not the one wanted line (< wanted, > printed)" "$differs")
      [ ! -s "$SB/err" ] || wrong+=("removed: standard error is not empty:" "$(cat "$SB/err")")
    fi
    { [ "$(LC_ALL=C ls -A "$SB/root/image" 2>&1)" = "$all" ] && [ "$(git -C "$SB/root" status --porcelain 2>&1)" = "$state" ]; } || wrong+=("the root was changed")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi
  fi
fi

# 16: 'removed' deletes every chart that does not deploy the kept definition
# (Req 7.25). A chart is a directory under chart/ with a chart.yaml, and what
# it deploys is what chart_deploys of definition-lib.sh reads there. So pair,
# for beta and gamma, goes, and compat goes too: alpha-compat is another
# definition, though its name starts with the kept one's. mixed names alpha
# behind beta and stays whole, as does solo. notes has no chart.yaml, so it is
# no chart and stays, like the plain files .gitkeep and chart.schema.yaml. The
# charts must be gone before render-tracking.sh runs and before the commit: its
# --check passes on the copy, and git sees nothing changed there. off runs
# first, on the same sandbox, and must keep every chart.
name="16: removed deletes every chart that does not deploy the kept definition, one for alpha-compat too, and keeps a shared chart, a directory without chart.yaml and plain files; off keeps them all"
sandbox_ok=1
fresh || sandbox_ok=0
{ chart mixed beta alpha && chart compat alpha-compat; } || sandbox_ok=0
{ mkdir "$SB/root/chart/notes" "$SB/root/chart/pair/config" \
  && echo "no chart" > "$SB/root/chart/notes/README.md" \
  && echo "replicas: 1" > "$SB/root/chart/pair/config/values.yaml" \
  && echo "deploys: list(str())" > "$SB/root/chart/chart.schema.yaml" \
  && : > "$SB/root/chart/.gitkeep"; } || sandbox_ok=0
all=$'.gitkeep\nchart.schema.yaml\ncompat\nmixed\nnotes\npair\nsolo'
held=$(LC_ALL=C ls -A "$SB/root/chart" 2>&1)
# shellcheck disable=SC2016  # $1, $2 and $c are the inner shell's
deploys=$(bash -c '. "$1/definition-lib.sh"; for c in compat mixed pair solo; do echo "$c:" $(chart_deploys "$2/chart/$c/chart.yaml"); done' _ "$HERE" "$SB/root" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ "$held" != "$all" ] \
  || [ "$deploys" != $'compat: alpha-compat\nmixed: beta alpha\npair: beta gamma\nsolo: alpha' ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "chart/ holds:" "$held" "the charts deploy:" "$deploys"
else
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "off: exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    differs=$(diff -r "$SB/root/chart" "$SB/copy/chart" 2>&1) || wrong+=("off: chart/ is not the root's (< root, > copy)" "$differs")
    rm -rf "$SB/copy"
    run removed
    if [ "$rc" -ne 0 ]; then wrong+=("removed: exit=$rc, wanted 0" "$seen")
    else
      differs=$(diff <(printf '.gitkeep\nchart.schema.yaml\nmixed\nnotes\nsolo\n') <(LC_ALL=C ls -A "$SB/copy/chart" 2>&1)) \
        || wrong+=("removed: chart/ does not hold .gitkeep, chart.schema.yaml, mixed, notes and solo alone (< wanted, > in the copy)" "$differs")
      for kept in .gitkeep chart.schema.yaml mixed notes solo; do
        differs=$(diff -r "$SB/root/chart/$kept" "$SB/copy/chart/$kept" 2>&1) || wrong+=("removed: chart/$kept is not the root's (< root, > copy)" "$differs")
      done
      tracking=$("$SB/copy/scripts/render-tracking.sh" --check "$SB/copy" 2>&1) || wrong+=("removed: render-tracking.sh --check fails on the copy" "$tracking")
      differs=$(git -C "$SB/copy" status --porcelain 2>&1)
      [ -z "$differs" ] || wrong+=("removed: the copy differs from its own commit" "$differs")
    fi
    { [ "$(LC_ALL=C ls -A "$SB/root/chart" 2>&1)" = "$all" ] && [ "$(git -C "$SB/root" status --porcelain 2>&1)" = "$state" ]; } || wrong+=("the root was changed")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi
  fi
fi

# 17: 'removed' deletes the accepted-risk file of every definition but the kept
# one (Req 7.25). triage/accepted-risk/<name>.yaml holds the exceptions of the
# definition <name>. beta and gamma are active, delta was never active, and
# alpha-compat is another definition though its name starts with the kept one's:
# all four files go. alpha.yaml and README.md stay as they were. The files must
# be gone before the commit, so git sees nothing changed in the copy. off runs
# first, on the same sandbox, and must keep every file. The last run is removed
# on a root without triage/accepted-risk: it must succeed, and must not make
# the directory.
name="17: removed deletes triage/accepted-risk/<name>.yaml for every name but the kept one, keeps alpha.yaml and README.md; off keeps them all; a root without the directory still works"
sandbox_ok=1
fresh || sandbox_ok=0
risk=triage/accepted-risk
mkdir -p "$SB/root/$risk" || sandbox_ok=0
for def in alpha alpha-compat beta delta gamma; do
  printf '# the exceptions of %s, made up\nexceptions: []\n' "$def" > "$SB/root/$risk/$def.yaml" || sandbox_ok=0
done
echo "how an accepted risk is written down" > "$SB/root/$risk/README.md" || sandbox_ok=0
all=$'README.md\nalpha-compat.yaml\nalpha.yaml\nbeta.yaml\ndelta.yaml\ngamma.yaml'
held=$(LC_ALL=C ls -A "$SB/root/$risk" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ "$held" != "$all" ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "$risk/ holds:" "$held"
else
  state=$(git -C "$SB/root" status --porcelain 2>&1)
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "off: exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    differs=$(diff -r "$SB/root/$risk" "$SB/copy/$risk" 2>&1) || wrong+=("off: $risk/ is not the root's (< root, > copy)" "$differs")
    rm -rf "$SB/copy"
    run removed
    if [ "$rc" -ne 0 ]; then wrong+=("removed: exit=$rc, wanted 0" "$seen")
    else
      differs=$(diff <(printf 'README.md\nalpha.yaml\n') <(LC_ALL=C ls -A "$SB/copy/$risk" 2>&1)) \
        || wrong+=("removed: $risk/ does not hold README.md and alpha.yaml alone (< wanted, > in the copy)" "$differs")
      for kept in README.md alpha.yaml; do
        differs=$(diff "$SB/root/$risk/$kept" "$SB/copy/$risk/$kept" 2>&1) || wrong+=("removed: $risk/$kept is not the root's (< root, > copy)" "$differs")
      done
      differs=$(git -C "$SB/copy" status --porcelain 2>&1)
      [ -z "$differs" ] || wrong+=("removed: the copy differs from its own commit" "$differs")
    fi
    { [ "$(LC_ALL=C ls -A "$SB/root/$risk" 2>&1)" = "$all" ] && [ "$(git -C "$SB/root" status --porcelain 2>&1)" = "$state" ]; } || wrong+=("the root was changed")
    if ! fresh || [ -e "$SB/root/$risk" ]; then wrong+=("no $risk: the sandbox is not as the case needs it, the script was not run")
    else
      run removed
      [ "$rc" -eq 0 ] || wrong+=("no $risk: removed: exit=$rc, wanted 0" "$seen")
      [ ! -e "$SB/copy/$risk" ] || wrong+=("no $risk: removed: the copy has the directory, the root has not")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi
  fi
fi

# 18: 'removed' filters the VEX files, triage/vex/*.json, down to the products
# of the kept definition (Req 7.25). A product is the kept one's only when its
# "@id" is pkg:oci/<name> followed by @, ? or the end, <name> being the last
# segment of the repository the definition publishes. alpha publishes
# alpha-server here, so pkg:oci/alpha@, its directory name, goes like beta, and
# so does alpha-server-compat, another image whose name starts the same. Four
# files are run:
#   mixed: loses products and one whole statement. It is written again with
#     json.dumps(indent=2, ensure_ascii=False) and a final newline, its other
#     keys unchanged and in order, so it is held against the text written here
#   others: names no product of alpha-server, so the file is deleted
#   own: loses nothing, so it stays byte for byte, its unusual spacing and its
#     missing final newline too
#   README.md: no .json file, it stays
# The files must be settled before the commit, so git sees nothing changed in
# the copy. off runs first, on the same sandbox, and must keep every file byte
# for byte. The last run is removed on a root without triage/vex: it must
# succeed, and must not make the directory.
name="18: removed keeps in triage/vex/*.json only the products of the image the kept definition publishes, drops a statement and a file left empty, and leaves a file that loses nothing byte for byte; off keeps them all; a root without the directory still works"
sandbox_ok=1
fresh || sandbox_ok=0
vex=triage/vex
mkdir -p "$SB/root/$vex" || sandbox_ok=0
sed -i 's|^image: .*|image: registry.invalid/cat/alpha-server|' "$SB/root/image/alpha/image.yaml" || sandbox_ok=0
cat > "$SB/root/$vex/mixed.openvex.json" <<'EOF'
{
    "version": 3,
    "@context": "https://openvex.dev/ns/v0.2.0",
    "author": "Zoë, made up",
    "statements": [
        {"status": "not_affected", "vulnerability": {"name": "CVE-0000-0001"},
         "products": [
            {"@id": "pkg:oci/beta@1.0.0"},
            {"@id": "pkg:oci/alpha-server@1.0.0?repository_url=registry.invalid%2Fcat%2Falpha-server",
             "subcomponents": [{"@id": "pkg:golang/example.invalid/beta"}]},
            {"@id": "pkg:oci/alpha@1.0.0"}],
         "impact_statement": "never called – not even once"},
        {"vulnerability": {"name": "CVE-0000-0002"}, "status": "fixed",
         "products": [{"@id": "pkg:oci/beta@1.0.0"}]},
        {"vulnerability": {"name": "CVE-0000-0003"},
         "products": [
            {"@id": "pkg:oci/alpha-server?repository_url=registry.invalid%2Fcat%2Falpha-server"},
            {"@id": "pkg:oci/alpha-server-compat@1.0.0"}],
         "status": "affected"}
    ],
    "timestamp": "2026-01-01T00:00:00Z"
}
EOF
cat > "$SB/want-vex" <<'EOF'
{
  "version": 3,
  "@context": "https://openvex.dev/ns/v0.2.0",
  "author": "Zoë, made up",
  "statements": [
    {
      "status": "not_affected",
      "vulnerability": {
        "name": "CVE-0000-0001"
      },
      "products": [
        {
          "@id": "pkg:oci/alpha-server@1.0.0?repository_url=registry.invalid%2Fcat%2Falpha-server",
          "subcomponents": [
            {
              "@id": "pkg:golang/example.invalid/beta"
            }
          ]
        }
      ],
      "impact_statement": "never called – not even once"
    },
    {
      "vulnerability": {
        "name": "CVE-0000-0003"
      },
      "products": [
        {
          "@id": "pkg:oci/alpha-server?repository_url=registry.invalid%2Fcat%2Falpha-server"
        }
      ],
      "status": "affected"
    }
  ],
  "timestamp": "2026-01-01T00:00:00Z"
}
EOF
cat > "$SB/root/$vex/others.openvex.json" <<'EOF'
{"statements": [
  {"vulnerability": {"name": "CVE-0000-0004"}, "products": [{"@id": "pkg:oci/beta@1.0.0"}, {"@id": "pkg:oci/alpha@1.0.0"}]},
  {"vulnerability": {"name": "CVE-0000-0005"}, "products": [{"@id": "pkg:oci/alpha-server-compat@1.0.0"}]}
]}
EOF
# no newline at its end
printf '%s\n\n%s' '{ "statements" :[ {"vulnerability":{"name":"CVE-0000-0006"},' \
  '   "products" : [{"@id":"pkg:oci/alpha-server@1.0.0"} , {"@id":"pkg:oci/alpha-server"}] } ]  }' \
  > "$SB/root/$vex/own.openvex.json" || sandbox_ok=0
echo "how a VEX file is written" > "$SB/root/$vex/README.md" || sandbox_ok=0
all=$'README.md\nmixed.openvex.json\nothers.openvex.json\nown.openvex.json'
held=$(LC_ALL=C ls -A "$SB/root/$vex" 2>&1)
# shellcheck disable=SC2016  # $1 and $2 are the inner shell's
repo=$(bash -c '. "$1/definition-lib.sh"; published_repository "$2"' _ "$HERE" "$SB/root/image/alpha/image.yaml" 2>&1)
# every file parses, and the wanted text is in the form json.dumps gives it
parses=$(python3 - "$SB/want-vex" "$SB/root/$vex"/*.json 2>&1 <<'PY'
import json, sys
texts = [open(f, encoding="utf-8").read() for f in sys.argv[1:]]
docs = [json.loads(t) for t in texts]
if json.dumps(docs[0], indent=2, ensure_ascii=False) + "\n" != texts[0]:
    sys.exit("the wanted text is not in the form of json.dumps")
PY
) || sandbox_ok=0
if [ "$sandbox_ok" -ne 1 ] || [ "$held" != "$all" ] || [ "$repo" != registry.invalid/cat/alpha-server ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "$vex/ holds:" "$held" "alpha publishes: $repo" "$parses"
else
  cp -a "$SB/root/$vex" "$SB/vex-before"
  run off
  if not_run "$name"; then :
  elif [ "$rc" -ne 0 ]; then fail "$name" "off: exit=$rc, wanted 0" "$seen"
  else
    wrong=()
    differs=$(diff -r "$SB/root/$vex" "$SB/copy/$vex" 2>&1) || wrong+=("off: $vex/ is not the root's (< root, > copy)" "$differs")
    rm -rf "$SB/copy"
    run removed
    if [ "$rc" -ne 0 ]; then wrong+=("removed: exit=$rc, wanted 0" "$seen")
    else
      differs=$(diff <(printf 'README.md\nmixed.openvex.json\nown.openvex.json\n') <(LC_ALL=C ls -A "$SB/copy/$vex" 2>&1)) \
        || wrong+=("removed: $vex/ does not hold README.md, mixed.openvex.json and own.openvex.json alone (< wanted, > in the copy)" "$differs")
      differs=$(diff "$SB/want-vex" "$SB/copy/$vex/mixed.openvex.json" 2>&1) \
        || wrong+=("removed: $vex/mixed.openvex.json is not the wanted text (< wanted, > in the copy)" "$differs")
      for kept in README.md own.openvex.json; do
        differs=$(diff "$SB/root/$vex/$kept" "$SB/copy/$vex/$kept" 2>&1) || wrong+=("removed: $vex/$kept is not the root's (< root, > copy)" "$differs")
      done
      differs=$(git -C "$SB/copy" status --porcelain 2>&1)
      [ -z "$differs" ] || wrong+=("removed: the copy differs from its own commit" "$differs")
    fi
    differs=$(diff -r "$SB/vex-before" "$SB/root/$vex" 2>&1) || wrong+=("the root was changed (< before, > after)" "$differs")
    if ! fresh || [ -e "$SB/root/$vex" ]; then wrong+=("no $vex: the sandbox is not as the case needs it, the script was not run")
    else
      run removed
      [ "$rc" -eq 0 ] || wrong+=("no $vex: removed: exit=$rc, wanted 0" "$seen")
      [ ! -e "$SB/copy/$vex" ] || wrong+=("no $vex: removed: the copy has the directory, the root has not")
    fi
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi
  fi
fi

# 19: a root that has only the kept definition already is no special case
# (Req 7.25): off and removed both succeed, there is nothing to take out, and
# the copy's policy file is byte for byte the root's. proofs is an empty map
# here, written {}: it names no other definition, so it gets no second {}. The
# line counts 0 others in both forms, and nothing else is printed.
name="19: a root with only the kept definition: off and removed both succeed, the policy file is the root's byte for byte and the line says 0 other definition(s)"
sandbox_ok=1
fresh || sandbox_ok=0
rm -r "$SB/root/image/beta" "$SB/root/image/gamma" "$SB/root/chart/pair" || sandbox_ok=0
cat > "$SB/root/catalogue-policy.yaml" <<'EOF'
# a policy file of the sandbox, with one definition

active_set:
  - alpha # the only one

# no definition is proved to work yet
proofs: {}

# the product record of each definition
products:
  # above the only record
  alpha: {kind: compile-from-source, origin_proof: signed-tag}
  # below the only record

# the smoke check of each definition
smoke:
  alpha:
    args: []
    text: 'version="v${VERSION}"'

# a key that belongs to no definition
compat_ceiling: 92d
EOF
cp "$SB/root/catalogue-policy.yaml" "$SB/root-policy" || sandbox_ok=0
# shellcheck disable=SC2016  # $1 and $2 are the inner shell's
active=$(bash -c '. "$1/definition-lib.sh"; active_definitions "$2"' _ "$HERE" "$SB/root" 2>&1)
held=$(LC_ALL=C ls -A "$SB/root/image" 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ "$active" != alpha ] || [ "$held" != alpha ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "active set: $active" "image/ holds:" "$held"
else
  run off
  if not_run "$name"; then :
  else
    wrong=()
    for form in off removed; do
      if [ "$form" = removed ]; then rm -rf "$SB/copy"; run removed; fi
      if [ "$rc" -ne 0 ]; then wrong+=("$form: exit=$rc, wanted 0" "$seen"); continue; fi
      if [ "$form" = off ]; then what="switched off"; else what=removed; fi
      differs=$(diff "$SB/root-policy" "$SB/copy/catalogue-policy.yaml" 2>&1) \
        || wrong+=("$form: catalogue-policy.yaml is not the root's (< root, > copy)" "$differs")
      differs=$(diff <(echo "one-image-copy: $form: kept alpha, 0 other definition(s) $what, in $SB/copy") <(printf '%s\n' "$seen")) \
        || wrong+=("$form: what is printed is not the one wanted line (< wanted, > printed)" "$differs")
    done
    cmp -s "$SB/root-policy" "$SB/root/catalogue-policy.yaml" || wrong+=("catalogue-policy.yaml: the root's own file was changed")
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi
  fi
fi

# 20: the script only reads its root (Req 7.25): a job, or a person with work not
# yet committed, gets the root back as it was. For both forms a listing of every
# path under the root but .git, with its mode, a symlink's target and a file's
# sha256, is the same before and after, and so are git status and HEAD. The root
# has something for every step to spoil: a policy file to reduce, directories,
# exceptions and VEX products to delete, an ignored file, a change not yet
# committed and untracked files. That change is in renovate.json5, whose block is
# not the rendered one: a rendering run on the root by mistake would write the
# committed text back, and on a block already right it would leave no trace.
name="20: off and removed never write to the root: every path, mode, symlink target and sha256, git status and HEAD are as before, with an uncommitted change and untracked files there"
root_listing() {
  {
    find "$SB/root" -path "$SB/root/.git" -prune -o -printf '%P, type %y, mode %m, target %l\n'
    find "$SB/root" -path "$SB/root/.git" -prune -o -type f -exec sha256sum {} +
  } 2>&1 | LC_ALL=C sort
  echo "HEAD: $(git -C "$SB/root" rev-parse HEAD 2>&1)"
  echo "git status:"
  git -C "$SB/root" status --porcelain 2>&1
}
sandbox_ok=1
fresh || sandbox_ok=0
sed -i 's|ignorePaths: \[\],|ignorePaths: ["old/**"],|' "$SB/root/renovate.json5" || sandbox_ok=0
mkdir -p "$SB/root/.keys" "$SB/root/triage/accepted-risk" "$SB/root/triage/vex" || sandbox_ok=0
echo ".keys/" > "$SB/root/.gitignore"
echo "made-up text, no token" > "$SB/root/.keys/token"
echo "exceptions: []" > "$SB/root/triage/accepted-risk/beta.yaml"
echo '{"statements": [{"products": [{"@id": "pkg:oci/alpha@1.0.0"}, {"@id": "pkg:oci/beta@1.0.0"}]}]}' > "$SB/root/triage/vex/both.openvex.json"
state=$(git -C "$SB/root" status --porcelain --ignored 2>&1)
if [ "$sandbox_ok" -ne 1 ] || [ "$state" != $' M renovate.json5\n?? .gitignore\n?? triage/\n!! .keys/' ]; then
  fail "$name" "the sandbox is not as the case needs it, the script was not run" "git status: $state"
else
  before=$(root_listing)
  run off
  if not_run "$name"; then :
  else
    wrong=()
    for form in off removed; do
      if [ "$form" = removed ]; then rm -rf "$SB/copy"; before=$(root_listing); run removed; fi
      [ "$rc" -eq 0 ] || wrong+=("$form: exit=$rc, wanted 0" "$seen")
      differs=$(diff <(printf '%s\n' "$before") <(root_listing)) || wrong+=("$form: the root was changed (< before, > after)" "$differs")
    done
    if [ "${#wrong[@]}" -gt 0 ]; then fail "$name" "${wrong[@]}"; else pass "$name"; fi
  fi
fi

echo
echo "$CASES case(s), $FAILURES failure(s)"
[ "$FAILURES" -eq 0 ]
