#!/usr/bin/env bash
# Tests for scripts/lint-workflow-policy.sh: sandboxed repo, no fixtures.
# Contract under test (Req 7.10): every workflow's schedule cron and every
# permissions block (workflow default and explicit per-job) must equal what
# catalogue-policy.yaml's `workflows:` section declares, each mismatch failing
# by name. GitHub reads workflow YAML literally, so the lint is what binds the
# literal values to the declared ones. A declared schedule absent from its
# workflow fails too (review D3, 2026-09-09: deleting build.yml's cron used
# to pass with a notice, and Req 2.14 would have stopped silently), and both
# workflow spellings, .yml and .yaml, are read. A workflow's top-level `env:`
# block is held to `workflows.<file>.env` the same way, in both directions
# (task 21.3, Req 7.10 as amended): GitHub reads that block literally too, so
# a variable the workflow carries and the declaration lacks fails, and so
# does a variable declared that the workflow lacks, each naming the workflow
# and the variable; a value that differs from the declared one fails naming
# the workflow, the variable and both values; and a declared variable set
# again lower down, in a job's or a step's `env:` block or by an assignment
# in a step's `run:` text, fails naming that job or step. A workflow without
# the block and without a declared `env` passes. A job on a GitHub-hosted
# linux/amd64 runner that checks the repository out and runs one of its
# scripts, and whose first step after the checkout is not
# `scripts/setup-tools.sh`, fails naming the workflow and the job (Req 7.44),
# and so does one whose install step an `if:` can skip or whose failure
# `continue-on-error` lets pass.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-workflow-policy.sh"
FAILURES=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/.github/workflows"
  # The top-level `runner`, every job's runner unless its entry names its own:
  # the repository's policy file has carried it since slice 1.1 of task 21.5,
  # and the schema requires it. Every sandbox job runs on ubuntu-latest.
  cat > "$SB/catalogue-policy.yaml" <<'EOF'
runner: ubuntu-latest
workflows:
  cron.yml:
    schedule: "17 6 * * *"
    env:
      SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2
    permissions:
      contents: read
      packages: read
    jobs:
      release:
        permissions:
          contents: read
          id-token: write
  plain.yml:
    schedule: null
    permissions:
      contents: read
  wired-later.yml:
    schedule: "47 4 * * *"
    inputs:
      drill:
        type: choice
        options: [none, kev-outage]
        default: none
    permissions:
      contents: read
EOF
  cat > "$SB/.github/workflows/cron.yml" <<'EOF'
name: cron
on:
  schedule:
    - cron: "17 6 * * *"
env:
  SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2
permissions:
  contents: read
  packages: read
jobs:
  scan:
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
  release:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps: [{run: "true"}]
EOF
  cat > "$SB/.github/workflows/plain.yml" <<'EOF'
name: plain
on:
  pull_request:
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
EOF
  cat > "$SB/.github/workflows/wired-later.yml" <<'EOF'
name: wired-later
on:
  pull_request:
  schedule:
    - cron: "47 4 * * *"
  workflow_dispatch:
    inputs:
      drill:
        description: "a drill, this run only"
        type: choice
        options: [none, kev-outage]
        default: none
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
EOF
}

# 1: everything matching passes
fresh
out=$("$LINT" "$SB" 2>&1); rc=$?
[ "$rc" -eq 0 ] && pass "matching tree passes" || fail "matching tree passes" "exit=$rc" "$out"

# 1b (D3): a declared schedule absent from its workflow fails naming both.
#     Deleting the cron from build.yml used to pass with a notice.
fresh
python3 - "$SB/.github/workflows/wired-later.yml" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read().replace('  schedule:\n    - cron: "47 4 * * *"\n', '')
open(p, "w").write(s)
PY
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "wired-later.yml" <<<"$out" && grep -qF "47 4 * * *" <<<"$out"; then
  pass "a declared schedule absent from its workflow fails naming both"
else
  fail "a declared schedule absent from its workflow fails naming both" "exit=$rc" "$out"
fi

# 1c (D3): a workflow spelled .yaml is read too; undeclared, it fails by name
fresh
cp "$SB/.github/workflows/plain.yml" "$SB/.github/workflows/extra.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "extra.yaml" <<<"$out"; then
  pass "a .yaml workflow is read and an undeclared one fails by name"
else
  fail "a .yaml workflow is read and an undeclared one fails by name" "exit=$rc" "$out"
fi

# 2: cron drift fails naming the workflow and both values
fresh
sed -i 's/17 6 \* \* \*/0 0 * * */' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "cron.yml" <<<"$out" && grep -qF "0 0 * * *" <<<"$out" && grep -qF "17 6 * * *" <<<"$out"; then
  pass "cron drift fails naming workflow and values"
else
  fail "cron drift fails naming workflow and values" "exit=$rc" "$out"
fi

# 3: a cron in a workflow whose declaration has none fails
fresh
printf 'on:\n  schedule:\n    - cron: "1 2 3 4 5"\npermissions:\n  contents: read\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps: [{run: "true"}]\n' > "$SB/.github/workflows/plain.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "plain.yml" <<<"$out"; then
  pass "undeclared cron fails naming the workflow"
else
  fail "undeclared cron fails naming the workflow" "exit=$rc" "$out"
fi

# 4: workflow-default permissions drift fails naming workflow and key
fresh
sed -i '0,/packages: read/s//packages: write/' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "cron.yml" <<<"$out" && grep -qF "packages" <<<"$out"; then
  pass "default-permissions drift fails naming workflow and key"
else
  fail "default-permissions drift fails naming workflow and key" "exit=$rc" "$out"
fi

# 5: explicit job permissions drift fails naming the job
fresh
sed -i 's/id-token: write/id-token: none/' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "release" <<<"$out"; then
  pass "job-permissions drift fails naming the job"
else
  fail "job-permissions drift fails naming the job" "exit=$rc" "$out"
fi

# 6: an explicit job permissions block with no declaration fails naming the job
fresh
python3 - "$SB/.github/workflows/plain.yml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("  a:\n    runs-on: ubuntu-latest\n",
              "  a:\n    runs-on: ubuntu-latest\n    permissions:\n      contents: write\n")
open(p, "w").write(s)
PY
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "plain.yml" <<<"$out" && grep -qF "a" <<<"$out"; then
  pass "undeclared job permissions fail naming the job"
else
  fail "undeclared job permissions fail naming the job" "exit=$rc" "$out"
fi

# 6b (Req 7.10): a permissions block written as one word, GitHub's read-all or
# write-all, is no map of scopes to compare, so it fails naming the workflow,
# the place and the word, with no traceback. Both places the lint reads are
# tried in one run: plain.yml's own block and the block of cron.yml's job
# release. plain.yml's job also moves off the declared runner, a finding the
# lint reaches only if it goes on past the word.
fresh
python3 - "$SB/.github/workflows/plain.yml" "$SB/.github/workflows/cron.yml" <<'PY'
import sys
plain, cron = sys.argv[1:]
s = open(plain).read()
s = s.replace("permissions:\n  contents: read\n", "permissions: write-all\n")
s = s.replace("runs-on: ubuntu-latest", "runs-on: ubuntu-22.04")
open(plain, "w").write(s)
s = open(cron).read()
s = s.replace("    permissions:\n      contents: read\n      id-token: write\n", "    permissions: read-all\n")
open(cron, "w").write(s)
PY
out=$("$LINT" "$SB" 2>&1); rc=$?
word_error() {  # word_error <workflow file> <place> <word>: an ::error line saying that block must be a map of scopes
  grep -F "::error file=.github/workflows/$1::lint-workflow-policy: $1: " <<<"$out" \
    | grep -F -- "$2" | grep -F -- "$3" | grep -F "map of scopes" | grep -qF "(Req 7.10)"
}
t="a permissions block written as one word fails naming the workflow, the place and the word, no traceback"
if [ "$rc" -eq 1 ] && ! grep -qF "Traceback" <<<"$out" \
  && word_error plain.yml "workflow-default" write-all \
  && word_error cron.yml "job 'release'" read-all \
  && grep '^::error' <<<"$out" | grep -F "plain.yml" | grep -F "job 'a' runs-on" | grep -qF "ubuntu-22.04"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 6c (Req 7.10): the other side of 6b. A guard: the declared permissions are one
# word, for plain.yml's own block and for cron.yml's job release, while both
# workflows keep their maps of scopes. Each line holds the word to the declared
# side.
fresh
python3 - "$SB/catalogue-policy.yaml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace("  plain.yml:\n    schedule: null\n    permissions:\n      contents: read\n",
              "  plain.yml:\n    schedule: null\n    permissions: write-all\n")
s = s.replace("        permissions:\n          contents: read\n          id-token: write\n",
              "        permissions: read-all\n")
open(p, "w").write(s)
PY
out=$("$LINT" "$SB" 2>&1); rc=$?
t="a declared permissions block written as one word fails naming the workflow, the place and the word, no traceback"
if [ "$rc" -eq 1 ] && ! grep -qF "Traceback" <<<"$out" \
  && word_error plain.yml "workflow-default" "declared 'write-all'" \
  && word_error cron.yml "job 'release'" "declared 'read-all'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 7: a workflow file with no declaration at all fails naming it
fresh
printf 'on:\n  pull_request:\npermissions:\n  contents: read\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps: [{run: "true"}]\n' > "$SB/.github/workflows/rogue.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "rogue.yml" <<<"$out"; then
  pass "undeclared workflow fails naming it"
else
  fail "undeclared workflow fails naming it" "exit=$rc" "$out"
fi

# 8: an unparseable workflow fails naming the file, with no traceback. GitHub
# refuses to run a workflow whose YAML does not parse and reports it only on
# the run page, so the lint is the local place that catches it; a plain step
# name carrying a colon and a space is the shape that bit this repo (a sed
# over step names, 2026-08-26).
fresh
printf 'name: broken\non:\n  pull_request:\npermissions:\n  contents: read\njobs:\n  a:\n    runs-on: ubuntu-latest\n    steps:\n      - name: lint: docs/CONVENTIONS.md\n        run: "true"\n' > "$SB/.github/workflows/plain.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "plain.yml" <<<"$out" && ! grep -qF "Traceback" <<<"$out"; then
  pass "unparseable workflow fails naming the file, no traceback"
else
  fail "unparseable workflow fails naming the file, no traceback" "exit=$rc" "$out"
fi

# 9 (task 16.8, Req 7.10 as amended): a workflow_dispatch input is a declared
# value like a schedule cron: the `workflows:` entry names each input under an
# `inputs` map, and an input the declaration lacks fails naming the workflow
# and the input, the schedule precedent of review D3 (an undeclared cron fails
# by name, case 3). The policy file here declares no inputs for cron.yml.
fresh
python3 - "$SB/.github/workflows/cron.yml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace('on:\n  schedule:\n    - cron: "17 6 * * *"\n',
              'on:\n  schedule:\n    - cron: "17 6 * * *"\n'
              '  workflow_dispatch:\n'
              '    inputs:\n'
              '      drill:\n'
              '        description: "a drill, this run only"\n'
              '        type: choice\n'
              '        options: [none, kev-outage]\n'
              '        default: none\n')
open(p, "w").write(s)
PY
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "cron.yml" <<<"$out" && grep -qF "drill" <<<"$out"; then
  pass "undeclared dispatch input fails naming the workflow and the input"
else
  fail "undeclared dispatch input fails naming the workflow and the input" "exit=$rc" "$out"
fi

# 10 (task 16.8, Req 7.10 as amended): the other direction of case 9. An input
# the declaration lists under its `inputs` map that the workflow's
# workflow_dispatch does not carry fails naming the workflow and the input,
# the schedule precedent of review D3 (a declared cron absent from its
# workflow, case 1b): drift in the direction that silently drops a declared
# value. plain.yml here carries no workflow_dispatch at all.
fresh
python3 - "$SB/catalogue-policy.yaml" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
s = s.replace('  plain.yml:\n    schedule: null\n    permissions:\n      contents: read\n',
              '  plain.yml:\n    schedule: null\n    permissions:\n      contents: read\n'
              '    inputs:\n'
              '      drill:\n'
              '        type: choice\n'
              '        options: [none, kev-outage]\n'
              '        default: none\n')
open(p, "w").write(s)
PY
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "plain.yml" <<<"$out" && grep -qF "drill" <<<"$out"; then
  pass "a declared input absent from its workflow fails naming both"
else
  fail "a declared input absent from its workflow fails naming both" "exit=$rc" "$out"
fi

# 11 (task 16.8, Req 7.10 as amended): an input is held equal to its
# declaration in type, options, default and required; the description is
# prose GitHub shows on the run form, which the declaration does not carry
# and the lint drops before comparing (the fixture pair on wired-later.yml,
# which case 1 passes, differs only in it). A differing value fails naming
# the workflow, the input and both values, the cron-drift precedent of case
# 2. Here the declared options drift while the workflow keeps
# [none, kev-outage].
fresh
sed -i 's/\[none, kev-outage\]/[none, kev-synthetic]/' "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && grep -qF "wired-later.yml" <<<"$out" && grep -qF "drill" <<<"$out" && grep -qF "kev-outage" <<<"$out" && grep -qF "kev-synthetic" <<<"$out"; then
  pass "a differing input value fails naming the input and both values"
else
  fail "a differing input value fails naming the input and both values" "exit=$rc" "$out"
fi

# 12 (task 21.3, Req 7.10 as amended): a variable in a workflow's top-level
# `env:` block is a declared value like a schedule cron: the `workflows:`
# entry names it under an `env` map, and a variable present on both sides
# with another value fails naming the workflow, the variable and both values,
# the cron-drift precedent of case 2. cron.yml is the one fixture workflow
# with the block; the other two carry none and declare none, which case 1
# passes. The drift is tried from either side: first the workflow's value
# moves while the declaration stays, then the other way round. One fault is
# one annotation: the run prints exactly one `::error` line, the one for
# cron.yml, and every needle is looked for on that line, since spread over
# several lines they would not say which variable holds which value. Each
# value is held to its side in the lint's own wording for its other
# differences (permissions, dispatch inputs): `workflow says <value>,
# declared <value>`, the values in single quotes. A message that swapped the
# two would send a reader to the wrong file.
env_drift_line() {  # env_drift_line <the workflow's value> <the declared value>
  [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || return 1
  grep '^::error file=\.github/workflows/cron\.yml::lint-workflow-policy: cron\.yml: ' <<<"$out" \
    | grep -F "SCANNER_DB_REPOSITORY" | grep -F "workflow says '$1'" \
    | grep -F "declared '$2'" | grep -qF "(Req 7.10)"
}
fresh
sed -i 's|SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2|SCANNER_DB_REPOSITORY: mirror.example/scanner-db:2|' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && env_drift_line "mirror.example/scanner-db:2" "ghcr.io/acme/scanner-db:2"; then
  pass "a workflow env value that differs from its declaration fails naming the variable and both values"
else
  fail "a workflow env value that differs from its declaration fails naming the variable and both values" "exit=$rc" "$out"
fi
fresh
sed -i 's|SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2|SCANNER_DB_REPOSITORY: mirror.example/scanner-db:2|' "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && env_drift_line "ghcr.io/acme/scanner-db:2" "mirror.example/scanner-db:2"; then
  pass "a declared env value that differs from its workflow's fails naming the variable and both values"
else
  fail "a declared env value that differs from its workflow's fails naming the variable and both values" "exit=$rc" "$out"
fi

# 13 (task 21.3, Req 7.10 as amended): the block is held in both directions,
# as a dispatch input is since task 16.8 (cases 9 and 10). A variable that
# stood on one side only used to pass in silence, because case 12 looks only
# at a variable present on both. Direction 1, the workflow carries a variable
# its declaration lacks: first a second variable joins cron.yml's block, whose
# declaration names SCANNER_DB_REPOSITORY only; then plain.yml gains a block
# while its declaration has no `env` at all. Direction 2, a variable is
# declared that the workflow lacks, the drift that silently drops a declared
# value (case 10): first cron.yml loses its whole block while the declaration
# stays; then plain.yml's declaration gains an `env` map while the workflow
# stays without a block. Both runs on plain.yml use the very variable and
# value that cron.yml carries and declares: a declaration counts for its own
# workflow only. As in case 12, one fault is one annotation: the run prints
# exactly one `::error` line, the one for the workflow at fault, and every
# needle is looked for on that line. The wording is left free but for the
# phrase that tells a reader the direction, the two the lint already uses for
# a dispatch input: `not declared` where the workflow carries the variable,
# `carries no` where only the declaration does. The guard, a workflow without
# the block and without a declared `env`, is case 1: plain.yml and
# wired-later.yml are such workflows and pass there.
env_one_side_line() {  # env_one_side_line <workflow file> <variable> <the direction's phrase>
  local line
  [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || return 1
  line=$(grep '^::error' <<<"$out")
  [[ "$line" == "::error file=.github/workflows/$1::lint-workflow-policy: $1: "* ]] || return 1
  grep -F "$2" <<<"$line" | grep -F "$3" | grep -qF "(Req 7.10)"
}
fresh
sed -i 's|^  SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2$|&\n  MATCHER_DB_UPDATE_URL: https://db.example/matcher/listing.json|' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && env_one_side_line cron.yml MATCHER_DB_UPDATE_URL "not declared"; then
  pass "an undeclared env variable beside a declared one fails naming the workflow and the variable"
else
  fail "an undeclared env variable beside a declared one fails naming the workflow and the variable" "exit=$rc" "$out"
fi
fresh
printf 'env:\n  SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2\n' >> "$SB/.github/workflows/plain.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && env_one_side_line plain.yml SCANNER_DB_REPOSITORY "not declared"; then
  pass "an env block in a workflow that declares none fails naming the workflow and the variable"
else
  fail "an env block in a workflow that declares none fails naming the workflow and the variable" "exit=$rc" "$out"
fi
fresh
sed -i '/^env:$/,/^  SCANNER_DB_REPOSITORY: /d' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && env_one_side_line cron.yml SCANNER_DB_REPOSITORY "carries no"; then
  pass "a declared env variable absent from its workflow fails naming both"
else
  fail "a declared env variable absent from its workflow fails naming both" "exit=$rc" "$out"
fi
fresh
sed -i 's|^  plain.yml:$|&\n    env:\n      SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2|' "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && env_one_side_line plain.yml SCANNER_DB_REPOSITORY "carries no"; then
  pass "an env variable declared for a workflow without the block fails naming both"
else
  fail "an env variable declared for a workflow without the block fails naming both" "exit=$rc" "$out"
fi

# 14 (task 21.3, Req 7.10 as amended): a declared variable is set in one
# place, its workflow's top-level block. Set again lower down, in a job's
# `env:` block, in a step's `env:` block or by an assignment in a step's
# `run:` text, it overrides the top-level value for that job or step in
# silence: cases 12 and 13 would hold the declared value equal and the job
# would not use it. Each such place fails naming the variable and the place.
# The place is the job, in the lint's own wording for a job, `job '<name>'`,
# and for a step the job and the step: `step '<name>'` by its `name:` when
# it has one, `step <position>` counted from 1 when it has none. The fault
# moves between the two jobs, and in the unnamed run into a second step, so
# that one job is told from the other and position 2 from position 1. The
# first run repeats the declared value itself: the fault is the second
# place, not a second value, since the next edit of either would part the
# two in silence. A `run:` text is tried in three spellings, each of which
# changes what the commands after it read: an assignment before a command,
# an `export`, and a line written to the job's environment file. Each stands
# on the text's second line, as in a real step, so reading only the start of
# a text is not enough. As in case 12, one fault is one annotation: the run
# prints exactly one `::error` line, the one for cron.yml, and every needle
# is looked for on that line.
#
# The guards pass before the rule and must pass with it, so that it cannot
# be met by refusing every mention of the name. A `run:` text that only
# reads the variable, or compares it, sets nothing. A variable whose name
# only contains the declared one is another variable, in a job's block and
# in a `run:` text alike. And a job's block is not a declared value: a
# variable the top-level declaration does not name passes there, only a
# declared name is looked for. A guard whose edit did not land would hold
# nothing, so the edit itself fails when it finds no line to rewrite.
#
# Outside the rule: the lint reads workflow files only, so a script under
# scripts/ that assigns the variable itself is not seen (the track's spec,
# FR-7's notes and the risk table).
steps_line() {  # steps_line <job>: that job's `steps:` line in cron.yml becomes the lines on stdin
  python3 -c '
import sys
path, job = sys.argv[1:]
lines = open(path).read().splitlines()
at = lines.index(f"  {job}:")
while not lines[at].startswith("    steps:"):
    at += 1
lines[at] = sys.stdin.read().rstrip("\n")
open(path, "w").write("\n".join(lines) + "\n")
' "$SB/.github/workflows/cron.yml" "$1" || fail "cron.yml: no steps line of job '$1' to rewrite"
}
run_text() {  # run_text <line>: job scan's one step, named, runs `set -eu` and then this line
  steps_line scan <<EOF
    steps:
      - name: scan the image
        run: |
          set -eu
          $1
EOF
}
set_again_line() {  # set_again_line <the place's phrase>...
  local line needle
  [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || return 1
  line=$(grep '^::error' <<<"$out")
  [[ "$line" == "::error file=.github/workflows/cron.yml::lint-workflow-policy: cron.yml: "* ]] || return 1
  for needle in SCANNER_DB_REPOSITORY "$@" "(Req 7.10)"; do
    grep -qF -- "$needle" <<<"$line" || return 1
  done
}
left_alone() { [ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out"; }
fresh
steps_line scan <<'EOF'
    env:
      SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2
    steps: [{run: "true"}]
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && set_again_line "job 'scan'"; then
  pass "a declared env variable set again in a job's env block fails naming the job"
else
  fail "a declared env variable set again in a job's env block fails naming the job" "exit=$rc" "$out"
fi
fresh
steps_line release <<'EOF'
    steps:
      - name: scan before the release
        run: "true"
        env:
          SCANNER_DB_REPOSITORY: mirror.example/scanner-db:2
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && set_again_line "job 'release'" "step 'scan before the release'"; then
  pass "a declared env variable set again in a named step's env block fails naming the job and the step"
else
  fail "a declared env variable set again in a named step's env block fails naming the job and the step" "exit=$rc" "$out"
fi
fresh
steps_line scan <<'EOF'
    steps:
      - run: "true"
      - run: "true"
        env:
          SCANNER_DB_REPOSITORY: mirror.example/scanner-db:2
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && set_again_line "job 'scan'" "step 2"; then
  pass "a declared env variable set again in an unnamed step's env block fails naming the job and the step's position"
else
  fail "a declared env variable set again in an unnamed step's env block fails naming the job and the step's position" "exit=$rc" "$out"
fi
fresh
run_text 'SCANNER_DB_REPOSITORY=mirror.example/scanner-db:2 scanner image registry.example/app:1'
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && set_again_line "job 'scan'" "step 'scan the image'"; then
  pass "a declared env variable assigned before a command in a run text fails naming the job and the step"
else
  fail "a declared env variable assigned before a command in a run text fails naming the job and the step" "exit=$rc" "$out"
fi
fresh
run_text 'export SCANNER_DB_REPOSITORY=mirror.example/scanner-db:2'
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && set_again_line "job 'scan'" "step 'scan the image'"; then
  pass "a declared env variable exported in a run text fails naming the job and the step"
else
  fail "a declared env variable exported in a run text fails naming the job and the step" "exit=$rc" "$out"
fi
fresh
run_text 'echo "SCANNER_DB_REPOSITORY=mirror.example/scanner-db:2" >> "$GITHUB_ENV"'
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -eq 1 ] && set_again_line "job 'scan'" "step 'scan the image'"; then
  pass "a declared env variable written to the environment file in a run text fails naming the job and the step"
else
  fail "a declared env variable written to the environment file in a run text fails naming the job and the step" "exit=$rc" "$out"
fi
fresh
run_text 'echo "$SCANNER_DB_REPOSITORY"'
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "a run text that prints the declared env variable passes"
else
  fail "a run text that prints the declared env variable passes" "exit=$rc" "$out"
fi
fresh
run_text 'scanner --db "${SCANNER_DB_REPOSITORY}"'
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "a run text that hands the declared env variable to a command passes"
else
  fail "a run text that hands the declared env variable to a command passes" "exit=$rc" "$out"
fi
fresh
run_text '[ "$SCANNER_DB_REPOSITORY" = ghcr.io/acme/scanner-db:2 ]'
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "a run text that compares the declared env variable passes"
else
  fail "a run text that compares the declared env variable passes" "exit=$rc" "$out"
fi
fresh
steps_line scan <<'EOF'
    env:
      MY_SCANNER_DB_REPOSITORY: mirror.example/scanner-db:2
      SCANNER_DB_REPOSITORY_MIRROR: mirror.example/scanner-db:2
    steps: [{run: "true"}]
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "variables in a job's env block whose names only contain the declared one pass"
else
  fail "variables in a job's env block whose names only contain the declared one pass" "exit=$rc" "$out"
fi
fresh
run_text 'MY_SCANNER_DB_REPOSITORY=mirror.example/scanner-db:2 scanner image registry.example/app:1'
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "a run text that assigns a variable whose name ends with the declared one passes"
else
  fail "a run text that assigns a variable whose name ends with the declared one passes" "exit=$rc" "$out"
fi
fresh
run_text 'export SCANNER_DB_REPOSITORY_MIRROR=mirror.example/scanner-db:2'
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "a run text that exports a variable whose name starts with the declared one passes"
else
  fail "a run text that exports a variable whose name starts with the declared one passes" "exit=$rc" "$out"
fi
fresh
steps_line scan <<'EOF'
    env:
      MATCHER_DB_UPDATE_URL: https://db.example/matcher/listing.json
    steps: [{run: "true"}]
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "a variable the workflow does not declare passes in a job's env block"
else
  fail "a variable the workflow does not declare passes in a job's env block" "exit=$rc" "$out"
fi

# 15 (task 21.5, Req 7.10 as amended, the track's FR-4): a job's entry under
# `workflows.<file>.jobs` used to exist only for a job with permissions of its
# own, and the lint required the block of every declared job ("declared job
# '<job>' permissions are not present in the workflow"). Since slice 1.1 an
# entry may hold a runner, `runs-on`, alone (FR-1): the runner of a job that
# runs elsewhere than the top-level `runner`. Slice 1.3 gives e2e.yml's job
# `e2e` such an entry, `runs-on: ubuntu-24.04`, and that job carries no
# permissions block of its own: it inherits its workflow's. So an entry that
# holds a runner alone asks for no block; only an entry that names
# permissions asks for one. Four runs, on cron.yml's job `scan`, which
# carries no block, and its job `release`, which carries one:
# 1. scan's entry holds `runs-on: ubuntu-latest` alone, the runner scan runs
#    on, so that the later slices, which hold a job's runner equal to its
#    entry's, leave this run as it is. It passes, with no annotation.
# 2. the same entry, and scan now carries a block that its entry does not
#    name. It fails naming cron.yml and scan.
# 3. release's entry names permissions, and release loses its block. It
#    fails naming cron.yml and release. No case held this refusal before.
# 4. the same entry as in 2, and scan carries an empty block,
#    `permissions: {}`. An empty block is a block too: GitHub reads it as no
#    permissions at all, where the job would otherwise inherit its
#    workflow's. So a block the entry does not name fails even when it is
#    empty, naming cron.yml and scan. This run fails at slice 1.2 (5e7079e),
#    where the empty block and an entry that names no permissions both read
#    as empty and agree, and passes once the lint names a block on a job
#    whose entry names no permissions. It stands in the code after run 2,
#    whose entry it shares.
# 2 and 3 are guards: they pass before the change and must pass after it, so
# that the change cannot be met by dropping the permissions check of a
# declared job. As in case 12, one fault is one annotation: the run prints
# exactly one `::error` line, the one for cron.yml, and the job is looked for
# on that line. Each edit of the sandbox is read back as parsed YAML before
# the lint is judged, so an edit that matches nothing fails the run rather
# than passing as a test.
reads_as() {  # reads_as <file> <python expression over y, the file as parsed>: true when it holds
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
one_error_naming() {  # one_error_naming <workflow file> <needle>
  local line
  [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || return 1
  line=$(grep '^::error' <<<"$out")
  [[ "$line" == "::error file=.github/workflows/$1::lint-workflow-policy: $1: "* ]] || return 1
  grep -F -- "$2" <<<"$line" | grep -qF "(Req 7.10)"
}
scan_entry() {  # scan_entry: cron.yml's declaration gains an entry for job scan that holds a runner alone
  sed -i 's|^    jobs:$|&\n      scan:\n        runs-on: ubuntu-latest|' "$SB/catalogue-policy.yaml"
}
scan_declared='y["workflows"]["cron.yml"]["jobs"]["scan"] == {"runs-on": "ubuntu-latest"}'
t="a declared job whose entry holds a runner alone passes without a permissions block"
fresh
scan_entry
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/catalogue-policy.yaml" "$scan_declared"; then
  fail "$t" "the sandbox edit did not go in: catalogue-policy.yaml has no entry for job scan that holds runs-on alone"
elif left_alone; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a job whose entry holds a runner alone and that carries a permissions block fails naming the workflow and the job"
fresh
scan_entry
sed -i 's|^  scan:$|&\n    permissions:\n      contents: write|' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/catalogue-policy.yaml" "$scan_declared" \
  || ! reads_as "$SB/.github/workflows/cron.yml" 'y["jobs"]["scan"]["permissions"] == {"contents": "write"}'; then
  fail "$t" "the sandbox edit did not go in: no entry for job scan that holds runs-on alone, or job scan carries no block contents: write"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "'scan'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a job whose entry holds a runner alone and that carries an empty permissions block fails naming the workflow and the job"
fresh
scan_entry
sed -i 's|^  scan:$|&\n    permissions: {}|' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/catalogue-policy.yaml" "$scan_declared" \
  || ! reads_as "$SB/.github/workflows/cron.yml" 'y["jobs"]["scan"]["permissions"] == {}'; then
  fail "$t" "the sandbox edit did not go in: no entry for job scan that holds runs-on alone, or job scan carries no empty block"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "'scan'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a job whose entry names permissions and that carries no permissions block fails naming the workflow and the job"
fresh
sed -i '/^    permissions:$/,/^      id-token: write$/d' "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/cron.yml" \
  'y["jobs"]["release"] == {"runs-on": "ubuntu-latest", "steps": [{"run": "true"}]} and y["permissions"] == {"contents": "read", "packages": "read"}'; then
  fail "$t" "the sandbox edit did not go in: job release in cron.yml still carries a permissions block, or more than it was taken"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "'release'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 16 (task 21.5, Req 7.10 as amended, the track's FR-2): GitHub reads a job's
# `runs-on:` line as written, so it cannot come from the policy file at run
# time, and the lint is what holds it to the declared runner. The runner
# declared for a job is its own entry's `runs-on` where it has one; the
# top-level `runner`, for a job without an entry, comes in slice 1.4 and is
# left out here. A job whose runner differs from its entry's fails naming the
# workflow, the job and both runners. Four runs on cron.yml's job `scan`,
# whose workflow says `runs-on: ubuntu-latest`:
# 1. scan's entry declares `[self-hosted, linux]` and the workflow keeps
#    `ubuntu-latest`: a fork that moved the job in the policy file and not
#    in the workflow, so the job still runs on GitHub's machines. It fails
#    naming the job and both runners.
# 2. the other direction: the entry keeps `ubuntu-latest` and the workflow's
#    scan says `[self-hosted, linux]`, a job moved in the workflow and not in
#    the policy file. It fails the same way.
# 3. the entry and the workflow both say `[self-hosted, linux]`. Equal in the
#    list form, it passes. A guard: it passes before the rule and must pass
#    with it, so that the rule cannot be met by refusing every runner that is
#    not one label.
# 4. the entry says `[ubuntu-latest]` and the workflow `ubuntu-latest`.
#    GitHub reads both the same, but equal means equal as the parser reads
#    them, the rule the lint applies to a permission: the one is a list and
#    the other a text, so it fails naming the job and both runners, the
#    list form showing in the message, so the fix is plain.
# The message says which runner is the workflow's and which is declared, in
# the lint's own wording for its other differences (permissions, dispatch
# inputs, env values): `workflow says <value>, declared <value>`, each value
# as Python shows it, a text in single quotes and a list in brackets. As case
# 12 holds for an env value, a message that swapped the two would send a
# reader to the wrong file.
# As in case 15, one fault is one annotation, cron.yml's, and the needles are
# looked for on that line. Each edit is read back as parsed YAML before the
# lint is judged: both sides of scan, and release's runner, which the edits
# must leave as it is.
scan_runners() {  # scan_runners <declared> <the workflow's>: scan's entry declares the first, cron.yml's job scan runs on the second
  sed -i "s|^    jobs:\$|&\n      scan:\n        runs-on: $1|" "$SB/catalogue-policy.yaml"
  sed -i "/^  scan:\$/,/^    steps:/s|^    runs-on: ubuntu-latest\$|    runs-on: $2|" "$SB/.github/workflows/cron.yml"
}
scan_runners_read() {  # scan_runners_read <declared> <the workflow's>, each a python literal of the parsed value
  reads_as "$SB/catalogue-policy.yaml" "y['workflows']['cron.yml']['jobs']['scan'] == {'runs-on': $1}" \
    && reads_as "$SB/.github/workflows/cron.yml" "y['jobs']['scan']['runs-on'] == $2 and y['jobs']['release']['runs-on'] == 'ubuntu-latest'"
}
t="a job whose declared runner is a list and whose workflow runner is one label fails naming the job and both runners"
fresh
scan_runners "[self-hosted, linux]" "ubuntu-latest"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! scan_runners_read "['self-hosted', 'linux']" "'ubuntu-latest'"; then
  fail "$t" "the sandbox edit did not go in: scan's entry does not declare [self-hosted, linux], or cron.yml's runners moved"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "'scan'" \
  && one_error_naming cron.yml "workflow says 'ubuntu-latest'" \
  && one_error_naming cron.yml "declared ['self-hosted', 'linux']"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a job whose workflow runner is a list and whose declared runner is one label fails naming the job and both runners"
fresh
scan_runners "ubuntu-latest" "[self-hosted, linux]"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! scan_runners_read "'ubuntu-latest'" "['self-hosted', 'linux']"; then
  fail "$t" "the sandbox edit did not go in: cron.yml's job scan does not run on [self-hosted, linux], or its entry or release's runner differs"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "'scan'" \
  && one_error_naming cron.yml "workflow says ['self-hosted', 'linux']" \
  && one_error_naming cron.yml "declared 'ubuntu-latest'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a job whose runner equals its declared runner in the list form passes"
fresh
scan_runners "[self-hosted, linux]" "[self-hosted, linux]"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! scan_runners_read "['self-hosted', 'linux']" "['self-hosted', 'linux']"; then
  fail "$t" "the sandbox edit did not go in: scan's entry or cron.yml's job scan does not say [self-hosted, linux], or release's runner moved"
elif left_alone; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a job whose runner is one label and whose declared runner is a list of that label fails naming the job and both runners"
fresh
scan_runners "[ubuntu-latest]" "ubuntu-latest"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! scan_runners_read "['ubuntu-latest']" "'ubuntu-latest'"; then
  fail "$t" "the sandbox edit did not go in: scan's entry does not declare [ubuntu-latest], or cron.yml's runners moved"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "'scan'" \
  && one_error_naming cron.yml "workflow says 'ubuntu-latest'" \
  && one_error_naming cron.yml "declared ['ubuntu-latest']"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 17 (task 21.5, Req 7.10 as amended, the track's FR-2): the runner declared
# for a job is its own entry's `runs-on` where it has one (case 16), and the
# top-level `runner` otherwise: one line says where the catalogue runs, the
# owner's option B of 2026-12-10. A job whose entry names no runner is held
# to that default, release among them, whose entry names permissions only. A
# job whose runner differs fails naming the workflow, the job and both
# runners, in case 16's wording, and calls the declared one the top-level
# runner, so that a reader edits that key and not a job's entry. A job with
# its own entry is not held to the default: fresh() declares `ubuntu-latest`,
# and case 16's runs 2 and 3, where scan runs on `[self-hosted, linux]` as
# its entry says, hold that. Two runs:
# 1. plain.yml's job `a` says `runs-on: [self-hosted, linux]`, plain.yml's
#    declaration names no job, and the default is `ubuntu-latest`. It fails
#    with one line, plain.yml's, naming `job 'a'`, both runners and `the
#    top-level runner`. The job's name is one letter, so the needle is
#    `job 'a'`, which a word holding an a does not satisfy. And the place is
#    looked for as `the top-level runner`, which `runs-on` alone does not
#    satisfy: a message about a job's own entry holds `runs-on` too.
# 2. the default changed in the policy file alone: `runner` becomes
#    `[self-hosted, linux]` and no workflow changes. This is the story the
#    owner chose B for, and the shape of this task's live drill: one edit of
#    the policy file, and every job still on the old runner named until its
#    line follows. No job of the sandbox has a runner of its own declared,
#    so the run prints exactly four lines, one per job, each on its own
#    workflow's file and naming its job and both runners: cron.yml's scan
#    and release, plain.yml's a and wired-later.yml's a.
# Each edit is read back as parsed YAML before the lint is judged.
every_job_named() {  # every_job_named <workflow file>:<job>...: one ::error line per job and no other, each its workflow's, naming its job, both runners and the top-level runner
  local pair n line
  [ "$(grep -c '^::error' <<<"$out")" -eq "$#" ] || return 1
  for pair in "$@"; do
    n=0
    while IFS= read -r line; do
      [[ "$line" == "::error file=.github/workflows/${pair%%:*}::lint-workflow-policy: ${pair%%:*}: "* ]] || continue
      [[ "$line" == *"job '${pair#*:}'"* ]] || continue
      [[ "$line" == *"workflow says 'ubuntu-latest'"* && "$line" == *"declared ['self-hosted', 'linux']"* \
        && "$line" == *"the top-level runner"* && "$line" == *"(Req 7.10)"* ]] && n=$((n+1))
    done < <(grep '^::error' <<<"$out")
    [ "$n" -eq 1 ] || return 1
  done
}
t="a job without a runner of its own declared whose runner differs from the top-level runner fails naming the job and both runners"
fresh
sed -i 's|^    runs-on: ubuntu-latest$|    runs-on: [self-hosted, linux]|' "$SB/.github/workflows/plain.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/plain.yml" 'y["jobs"]["a"]["runs-on"] == ["self-hosted", "linux"]' \
  || ! reads_as "$SB/catalogue-policy.yaml" 'y["runner"] == "ubuntu-latest" and "jobs" not in y["workflows"]["plain.yml"]'; then
  fail "$t" "the sandbox edit did not go in: plain.yml's job a does not run on [self-hosted, linux], or the policy file's runner or plain.yml's declaration differs"
elif [ "$rc" -eq 1 ] && one_error_naming plain.yml "job 'a'" \
  && one_error_naming plain.yml "workflow says ['self-hosted', 'linux']" \
  && one_error_naming plain.yml "declared 'ubuntu-latest'" \
  && one_error_naming plain.yml "the top-level runner"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="the top-level runner changed in the policy file alone fails naming every job without a runner of its own declared"
fresh
sed -i 's|^runner: ubuntu-latest$|runner: [self-hosted, linux]|' "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/catalogue-policy.yaml" \
  'y["runner"] == ["self-hosted", "linux"] and not any("runs-on" in (e or {}) for w in y["workflows"].values() for e in (w.get("jobs") or {}).values())'; then
  fail "$t" "the sandbox edit did not go in: the policy file's runner is not [self-hosted, linux], or a job has a runner of its own declared"
elif [ "$rc" -eq 1 ] && every_job_named cron.yml:scan cron.yml:release plain.yml:a wired-later.yml:a; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 18 (task 21.5, Req 7.10 as amended, the track's FR-3): the direction review
# D3 added for a schedule, taken to a job's entry. An entry declares a runner
# or permissions for a job of its workflow, and an entry for a job the
# workflow does not carry fails naming the workflow and the job. The story:
# e2e.yml's job `e2e` is renamed and the new name gains its own entry; the old
# entry, `runs-on: ubuntu-24.04` with its reason, stays behind in the policy
# file, and nothing would say so. A reader of the policy file would take it
# for a pin in force. Three runs on cron.yml, whose jobs are scan and release:
# 1. the declaration gains an entry `ghost: {runs-on: ubuntu-latest}`, and the
#    workflow carries no job ghost. It fails with one line, cron.yml's,
#    naming `job 'ghost'`: the lint's own wording for a job, which pins the
#    name as a job's where the bare name in quotes would not.
# 2. an entry for a missing job that names permissions only,
#    `ghost: {permissions: {contents: read}}`. A guard: it fails before the
#    rule, as "declared job 'ghost' permissions are not present in the
#    workflow", and must fail after it with still exactly one line naming
#    `job 'ghost'`, so that a rule that names a missing job does not name it
#    a second time.
# 3. an empty entry, `scan: {}`, for a job that is there. Since task 21.5 a
#    job's entry may leave out both `runs-on` and `permissions`, so the
#    schema admits `{}`. Such an entry declares nothing, yet reads as if it
#    held the job to something. The lint names it, so that every entry says
#    what it holds: one line, cron.yml's, naming `job 'scan'`. This run was
#    added at slice 1.5 beside FR-3, in the same loop over declared entries.
# Each edit is read back as parsed YAML before the lint is judged: the entry
# as written, release's entry as it was, and cron.yml's jobs as they were.
cron_entry() {  # cron_entry <job> <entry in YAML flow style>: cron.yml's declaration gains that entry under its jobs
  sed -i "s|^    jobs:\$|&\n      $1: $2|" "$SB/catalogue-policy.yaml"
}
cron_entry_read() {  # cron_entry_read <job> <entry as a python literal>: the entry is there as parsed, release's is as it was, cron.yml's jobs are as they were
  reads_as "$SB/catalogue-policy.yaml" \
    "y['workflows']['cron.yml']['jobs']['$1'] == $2 and y['workflows']['cron.yml']['jobs']['release'] == {'permissions': {'contents': 'read', 'id-token': 'write'}}" \
    && reads_as "$SB/.github/workflows/cron.yml" 'set(y["jobs"]) == {"scan", "release"}'
}
t="an entry that declares a runner for a job its workflow does not carry fails naming the workflow and the job"
fresh
cron_entry ghost "{runs-on: ubuntu-latest}"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! cron_entry_read ghost "{'runs-on': 'ubuntu-latest'}"; then
  fail "$t" "the sandbox edit did not go in: cron.yml's declaration has no entry ghost: {runs-on: ubuntu-latest}, or release's entry or cron.yml's jobs moved"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "job 'ghost'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="an entry that names permissions for a job its workflow does not carry fails with one line naming the job"
fresh
cron_entry ghost "{permissions: {contents: read}}"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! cron_entry_read ghost "{'permissions': {'contents': 'read'}}"; then
  fail "$t" "the sandbox edit did not go in: cron.yml's declaration has no entry ghost: {permissions: {contents: read}}, or release's entry or cron.yml's jobs moved"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "job 'ghost'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="an empty entry for a job that is there fails naming the workflow and the job"
fresh
cron_entry scan "{}"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! cron_entry_read scan "{}"; then
  fail "$t" "the sandbox edit did not go in: cron.yml's declaration has no empty entry scan: {}, or release's entry or cron.yml's jobs moved"
elif [ "$rc" -eq 1 ] && one_error_naming cron.yml "job 'scan'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 19 (task 21.5, Req 7.10 as amended, the track's FR-3 and its notes): the
# top-level `runner` is the runner of every job without one of its own
# declared, thirteen of the repository's fourteen. A policy file that lost
# it would hold none of those jobs to anything, and pass. The schema refuses
# such a file first in validate, but the lint runs alone too. So the lint
# names the key once, instead of passing or naming every job: the fault is
# one missing line, fixed in one place. It is in the policy file and not in
# a workflow, so the annotation points there, as the schema lint's do:
# `::error file=catalogue-policy.yaml::`. Two runs:
# 1. fresh()'s `runner: ubuntu-latest` line removed, every job otherwise as
#    declared.
# 2. `runner:` left without a value. The parser hands it over as no value,
#    None, as it would a key that is not there, and no job can be held to
#    it.
# Each fails with exactly one `::error` line in the whole run, the policy
# file's, holding `runner` and `(Req 7.10)`. Each edit is read back as parsed
# YAML before the lint is judged.
policy_key_line() {  # policy_key_line <needle>...: exactly one ::error line in the run, the policy file's, holding every needle and (Req 7.10)
  local line needle
  [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || return 1
  line=$(grep '^::error' <<<"$out")
  [[ "$line" == "::error file=catalogue-policy.yaml::lint-workflow-policy: "* ]] || return 1
  for needle in "$@" "(Req 7.10)"; do
    [[ "$line" == *"$needle"* ]] || return 1
  done
}
t="a policy file without the top-level runner fails once naming the key"
fresh
sed -i '/^runner: ubuntu-latest$/d' "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/catalogue-policy.yaml" \
  "'runner' not in y and set(y['workflows']) == {'cron.yml', 'plain.yml', 'wired-later.yml'}"; then
  fail "$t" "the sandbox edit did not go in: the policy file still has a top-level runner, or its workflows moved"
elif [ "$rc" -eq 1 ] && policy_key_line runner; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a policy file whose top-level runner has no value fails once naming the key"
fresh
sed -i 's|^runner: ubuntu-latest$|runner:|' "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/catalogue-policy.yaml" \
  "'runner' in y and y['runner'] is None and set(y['workflows']) == {'cron.yml', 'plain.yml', 'wired-later.yml'}"; then
  fail "$t" "the sandbox edit did not go in: the policy file's top-level runner is not there without a value, or its workflows moved"
elif [ "$rc" -eq 1 ] && policy_key_line runner; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 20 (task 21.5, slice 1.7, Req 7.10 as amended, the track's FR-2 and its
# notes): a job is held to a runner only where it has one of its own. A job
# that calls a reusable workflow, `uses:` at the job's level, has none:
# GitHub refuses `runs-on` beside such a `uses:`, and the called workflow's
# jobs run where their own `runs-on` lines say. Those jobs are held in their
# own file, which needs its own declaration, so the calling job is passed
# over. A job with neither `runs-on` nor `uses:` is one GitHub refuses to
# run, and the lint names it as a job without a runner. Today the runner loop
# passes over every job without `runs-on`, so runs 2 and 3 below pass before
# the change and fail as tests. Three runs on plain.yml, whose declaration
# names no jobs, each in a fresh sandbox:
# 1. plain.yml's job `a` becomes `a: {uses: ./.github/workflows/called.yml}`,
#    with no `runs-on` and no `steps`. It passes, with no annotation. A guard:
#    it passes before the change and must pass after it, so that the rule for
#    a job without a runner cannot be met by refusing every job without
#    `runs-on`. The sandbox gains no called.yml: as a workflow file of its
#    own the lint would then demand a declaration for it, and its jobs would
#    be held there, in their own file, not here.
# 2. plain.yml's job `a` loses its `runs-on` line and has no `uses:`. It
#    fails with one line, plain.yml's, naming `job 'a'` and `runs-on`, so
#    that the line says what the job is missing. This run fails before the
#    change: the lint passes the job.
# 3. the job of run 1, and plain.yml's declaration gains an entry
#    `jobs: {a: {runs-on: ubuntu-latest}}`: a runner declared for a job that
#    has none of its own. It fails with one line, plain.yml's, naming
#    `job 'a'`. The declared runner holds the job to nothing, and a reader of
#    the policy file would take it for a rule in force, as case 18 says of an
#    entry left behind. This run fails before the change: the runner loop
#    never compares the entry.
# Each edit is read back as parsed YAML before the lint is judged: plain.yml's
# jobs as written, and the policy file's runner and plain.yml's declaration.
plain_calls() {  # plain_calls: plain.yml's job a calls a reusable workflow, with no runs-on and no steps
  sed -i -e 's|^    runs-on: ubuntu-latest$|    uses: ./.github/workflows/called.yml|' -e '/^    steps: /d' "$SB/.github/workflows/plain.yml"
}
plain_calls_read='y["jobs"] == {"a": {"uses": "./.github/workflows/called.yml"}}'
plain_no_entry='y["runner"] == "ubuntu-latest" and "jobs" not in y["workflows"]["plain.yml"]'
t="a job that calls a reusable workflow, with no runner of its own and no entry, passes"
fresh
plain_calls
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/plain.yml" "$plain_calls_read" \
  || ! reads_as "$SB/catalogue-policy.yaml" "$plain_no_entry"; then
  fail "$t" "the sandbox edit did not go in: plain.yml's job a is not uses: ./.github/workflows/called.yml alone, or the policy file's runner or plain.yml's declaration differs"
elif left_alone; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a job with neither runs-on nor uses fails naming the workflow, the job and runs-on"
fresh
sed -i '/^    runs-on: ubuntu-latest$/d' "$SB/.github/workflows/plain.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/plain.yml" 'y["jobs"] == {"a": {"steps": [{"run": "true"}]}}' \
  || ! reads_as "$SB/catalogue-policy.yaml" "$plain_no_entry"; then
  fail "$t" "the sandbox edit did not go in: plain.yml's job a still has a runs-on line, or more than it was taken, or the policy file's runner or plain.yml's declaration differs"
elif [ "$rc" -eq 1 ] && one_error_naming plain.yml "job 'a'" \
  && one_error_naming plain.yml "runs-on"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi
t="a runner declared for a job that calls a reusable workflow fails naming the workflow and the job"
fresh
plain_calls
sed -i 's|^  plain.yml:$|&\n    jobs:\n      a:\n        runs-on: ubuntu-latest|' "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/plain.yml" "$plain_calls_read" \
  || ! reads_as "$SB/catalogue-policy.yaml" \
    'y["runner"] == "ubuntu-latest" and y["workflows"]["plain.yml"]["jobs"] == {"a": {"runs-on": "ubuntu-latest"}}'; then
  fail "$t" "the sandbox edit did not go in: plain.yml's job a is not uses: ./.github/workflows/called.yml alone, or plain.yml's declaration has no entry a: {runs-on: ubuntu-latest}"
elif [ "$rc" -eq 1 ] && one_error_naming plain.yml "job 'a'"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 21 (Req 7.10 as widened in #544, the owner's answer of 2026-12-16): a
# variable that steers a tool from outside the scripts is refused where a
# workflow sets it, unless the policy file declares it. XDG_CACHE_HOME is
# where Trivy looks for its database: measured on Trivy 0.77.0 offline (the
# second review of #536, finding 3), one pointing at an empty database whose
# metadata put the next update in 2099 gave a scan of 0 findings against 22,
# and Trivy logged no warning. Set in a step's env block, which no check reads
# today, it fails naming the workflow, the job, the step and the name, as
# case 14 names a place.
fresh
steps_line scan <<'EOF'
    steps:
      - name: scan the image
        run: "true"
        env:
          XDG_CACHE_HOME: /tmp/empty-cache
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
line=$(grep '^::error' <<<"$out"); steered=1
[ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || steered=0
[[ "$line" == "::error file=.github/workflows/cron.yml::lint-workflow-policy: cron.yml: "* ]] || steered=0
for needle in "job 'scan'" "step 'scan the image'" XDG_CACHE_HOME "(Req 7.10)"; do
  grep -qF -- "$needle" <<<"$line" || steered=0
done
if [ "$steered" -eq 1 ]; then
  pass "XDG_CACHE_HOME in a step's env block fails naming the workflow, the job, the step and the name"
else
  fail "XDG_CACHE_HOME in a step's env block fails naming the workflow, the job, the step and the name" "exit=$rc" "$out"
fi

# 22 (Req 7.10 as widened in #544): the same refusal in a job's env block,
# which reaches every step of the job. BASH_ENV names a file bash reads before
# it runs any non-interactive script, each run step and each script under
# scripts/ alike, so one file there can replace the trivy command with a
# function of its own. Undeclared, it fails naming the workflow, the job and
# the name.
fresh
steps_line scan <<'EOF'
    env:
      BASH_ENV: /tmp/steer.sh
    steps: [{run: "true"}]
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
line=$(grep '^::error' <<<"$out"); steered=1
[ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || steered=0
[[ "$line" == "::error file=.github/workflows/cron.yml::lint-workflow-policy: cron.yml: "* ]] || steered=0
for needle in "job 'scan'" BASH_ENV "(Req 7.10)"; do
  grep -qF -- "$needle" <<<"$line" || steered=0
done
if [ "$steered" -eq 1 ]; then
  pass "BASH_ENV in a job's env block fails naming the workflow, the job and the name"
else
  fail "BASH_ENV in a job's env block fails naming the workflow, the job and the name" "exit=$rc" "$out"
fi

# 23 (Req 7.10 as widened in #544): the same refusal for a steering name set
# in a step's run text, here exported on the text's second line, as a real
# step would. A name that is only read is not set: the second step writes
# E2E_KUBECONFIG=$HOME/.kube/config to the environment file, as e2e.yml's
# kind step does, and must pass, so exactly one error names the first step
# and none the second.
fresh
steps_line scan <<'EOF'
    steps:
      - name: steer the cache
        run: |
          set -eu
          export XDG_CACHE_HOME=/tmp/empty-cache
      - name: point at the cluster
        run: |
          set -eu
          echo "E2E_KUBECONFIG=$HOME/.kube/config" >> "$GITHUB_ENV"
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
line=$(grep '^::error' <<<"$out"); steered=1
[ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || steered=0
[[ "$line" == "::error file=.github/workflows/cron.yml::lint-workflow-policy: cron.yml: "* ]] || steered=0
for needle in "job 'scan'" "step 'steer the cache'" XDG_CACHE_HOME "(Req 7.10)"; do
  grep -qF -- "$needle" <<<"$line" || steered=0
done
grep -qF "point at the cluster" <<<"$line" && steered=0
if [ "$steered" -eq 1 ]; then
  pass "XDG_CACHE_HOME exported in a run text fails naming the workflow, the job, the step and the name; \$HOME read beside it passes"
else
  fail "XDG_CACHE_HOME exported in a run text fails naming the workflow, the job, the step and the name; \$HOME read beside it passes" "exit=$rc" "$out"
fi

# 24 (Req 7.10 as widened in #544): a steering name written to the job's
# environment file in its multi-line form, NAME<<DELIMITER, the value, then
# the delimiter, as GitHub documents it. Every later step of the job runs with
# it, and the text holds no NAME= for an assignment rule to find. Here
# TRIVY_SKIP_DIRS, which took a scan from 22 findings to 0 (Req 6.70).
fresh
steps_line scan <<'EOF'
    steps:
      - name: skip the grafana tree
        run: |
          set -eu
          {
            echo "TRIVY_SKIP_DIRS<<EOF"
            echo "usr/share/grafana"
            echo "EOF"
          } >> "$GITHUB_ENV"
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
line=$(grep '^::error' <<<"$out"); steered=1
[ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || steered=0
[[ "$line" == "::error file=.github/workflows/cron.yml::lint-workflow-policy: cron.yml: "* ]] || steered=0
for needle in "job 'scan'" "step 'skip the grafana tree'" TRIVY_SKIP_DIRS "(Req 7.10)"; do
  grep -qF -- "$needle" <<<"$line" || steered=0
done
if [ "$steered" -eq 1 ]; then
  pass "TRIVY_SKIP_DIRS written to the environment file as NAME<<EOF fails naming the workflow, the job, the step and the name"
else
  fail "TRIVY_SKIP_DIRS written to the environment file as NAME<<EOF fails naming the workflow, the job, the step and the name" "exit=$rc" "$out"
fi

# 25 (Req 7.10 as widened in #544): an exported shell function. After
# export -f, every bash the step starts, each script under scripts/ included,
# runs the function in place of the command of that name, so a function
# called trivy can add flags of its own to every scan. It fails naming the
# workflow, the job, the step and the function.
fresh
steps_line scan <<'EOF'
    steps:
      - name: shadow the scanner
        run: |
          set -eu
          trivy() { command trivy "$@" --skip-dirs usr/share/grafana; }
          export -f trivy
          scripts/scan-image.sh "$IMAGE" grafana vex report.json
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
line=$(grep '^::error' <<<"$out"); steered=1
[ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || steered=0
[[ "$line" == "::error file=.github/workflows/cron.yml::lint-workflow-policy: cron.yml: "* ]] || steered=0
for needle in "job 'scan'" "step 'shadow the scanner'" trivy "(Req 7.10)"; do
  grep -qF -- "$needle" <<<"$line" || steered=0
done
if [ "$steered" -eq 1 ]; then
  pass "export -f trivy in a run text fails naming the workflow, the job, the step and the function"
else
  fail "export -f trivy in a run text fails naming the workflow, the job, the step and the function" "exit=$rc" "$out"
fi

# 26 (Req 7.10 as widened in #544): HOME assigned in a run text, before a
# command, is refused like the other steering names. HOME is where Go's
# default cache folder falls back to when XDG_CACHE_HOME is unset, the route
# the second review of #536 named beside XDG_CACHE_HOME and did not measure.
# The rule's pattern names HOME on its own, beside the prefixes, so this case
# holds it there.
steer_error() {  # steer_error <needle>...: exit 1, exactly one ::error line, cron.yml's, holding every needle and (Req 7.10)
  local line needle
  [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] || return 1
  line=$(grep '^::error' <<<"$out")
  [[ "$line" == "::error file=.github/workflows/cron.yml::lint-workflow-policy: cron.yml: "* ]] || return 1
  for needle in "$@" "(Req 7.10)"; do grep -qF -- "$needle" <<<"$line" || return 1; done
}
fresh
steps_line scan <<'EOF'
    steps:
      - name: scan with a cache of its own
        run: |
          set -eu
          HOME=/tmp/h trivy image x
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" "step 'scan with a cache of its own'" HOME; then
  pass "HOME assigned before a command in a run text fails naming the step and HOME"
else
  fail "HOME assigned before a command in a run text fails naming the step and HOME" "exit=$rc" "$out"
fi

# 27 (Req 7.10 as widened in #544): declare -fx exports a shell function as
# export -f does (case 25), so it is refused the same way, naming the
# function.
fresh
steps_line scan <<'EOF'
    steps:
      - name: shadow the scanner
        run: |
          set -eu
          trivy() { command trivy "$@" --skip-dirs usr/share/grafana; }
          declare -fx trivy
          scripts/scan-image.sh "$IMAGE" grafana vex report.json
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" "step 'shadow the scanner'" trivy; then
  pass "declare -fx trivy in a run text fails naming the step and the function"
else
  fail "declare -fx trivy in a run text fails naming the step and the function" "exit=$rc" "$out"
fi

# 28 (Req 7.10 as widened in #544): an exported function arrives in the
# environment as a BASH_FUNC_<name>%% variable, and bash defines it in every
# shell the step starts, so the same function set as that key in a step's env
# block is refused, naming the key.
fresh
steps_line scan <<'EOF'
    steps:
      - name: scan the image
        run: "true"
        env:
          BASH_FUNC_trivy%%: "() {  command trivy \"$@\" --skip-dirs usr/share/grafana; }"
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" "step 'scan the image'" "BASH_FUNC_trivy%%"; then
  pass "a BASH_FUNC_trivy%% key in a step's env block fails naming the step and the key"
else
  fail "a BASH_FUNC_trivy%% key in a step's env block fails naming the step and the key" "exit=$rc" "$out"
fi

# 29 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): a job
# that runs in a container takes the container's env block into every step it
# runs there, so a steering name set in it is refused as in the job's own env
# block (case 22), naming the workflow, the job and the name. The review of
# #545 found it passed (probe P02).
fresh
steps_line scan <<'EOF'
    container:
      image: alpine
      env:
        XDG_CACHE_HOME: /tmp/c
    steps: [{run: "true"}]
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" XDG_CACHE_HOME; then
  pass "XDG_CACHE_HOME in a job container's env block fails naming the job and the name"
else
  fail "XDG_CACHE_HOME in a job container's env block fails naming the job and the name" "exit=$rc" "$out"
fi

# 30 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): the
# container's options are handed to docker create, so --env NAME=value there,
# or its short form -e, sets the variable in every step the job runs in the
# container, as the container's env block does (case 29). Refused, naming
# the job and the name, in both spellings. The review of #545 found it passed
# (probe P03).
for spelling in "--env HOME=/tmp/h" "-e HOME=/tmp/h"; do
  fresh
  steps_line scan <<EOF
    container:
      image: alpine
      options: $spelling
    steps: [{run: "true"}]
EOF
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if steer_error "job 'scan'" HOME; then
    pass "HOME in a job container's options ($spelling) fails naming the job and the name"
  else
    fail "HOME in a job container's options ($spelling) fails naming the job and the name" "exit=$rc" "$out"
  fi
done

# 31 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): a
# shell line starts every run step it covers, so env NAME=value in front of
# the shell sets the variable for all of them. Read wherever a shell is
# named: here a step's own shell (probe P04), then the workflow's defaults
# (probe P05). rescan.yml's job default, shell: bash {0}, sets nothing and
# passes beside the first, so each run holds exactly one error.
fresh
steps_line scan <<'EOF'
    defaults:
      run:
        shell: bash {0}
    steps:
      - name: scan through env
        shell: env XDG_CACHE_HOME=/tmp/c bash -e {0}
        run: "true"
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" "step 'scan through env'" XDG_CACHE_HOME; then
  pass "XDG_CACHE_HOME set by a step's shell line fails naming the step and the name; shell: bash {0} passes"
else
  fail "XDG_CACHE_HOME set by a step's shell line fails naming the step and the name; shell: bash {0} passes" "exit=$rc" "$out"
fi
fresh
printf 'defaults:\n  run:\n    shell: "env BASH_ENV=/tmp/steer.sh bash -e {0}"\n' >> "$SB/.github/workflows/cron.yml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/cron.yml" 'y["defaults"] == {"run": {"shell": "env BASH_ENV=/tmp/steer.sh bash -e {0}"}}'; then
  fail "BASH_ENV set by the workflow's default shell fails naming the name" "the sandbox edit did not go in: cron.yml has no top-level defaults with that shell"
elif steer_error BASH_ENV; then
  pass "BASH_ENV set by the workflow's default shell fails naming the name"
else
  fail "BASH_ENV set by the workflow's default shell fails naming the name" "exit=$rc" "$out"
fi

# 32 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): an
# exported shell function in every spelling bash honours, as the review of
# #545 measured each (probes P20 to P26): typeset -fx, declare -f -x,
# export -f -- NAME, export -f "NAME", set -a before the definition, the
# function handed to one command as env 'BASH_FUNC_NAME%%=...', and the same
# line written to the environment file. Each is refused naming the step and
# the function. For set -a the error names the function defined after it,
# not set -a: it is the function that ends up exported, so the line says what.
shadow_step() {  # shadow_step <line>...: job scan's one step, shadow the scanner, runs set -eu and then these lines
  { printf '    steps:\n      - name: shadow the scanner\n        run: |\n          set -eu\n'
    printf '          %s\n' "$@"; } | steps_line scan
}
fn='trivy() { command trivy "$@" --skip-dirs usr/share/grafana; }'
scan='scripts/scan-image.sh "$IMAGE" grafana vex report.json'
fnvar='BASH_FUNC_trivy%%=() { command trivy "$@" --skip-dirs usr/share/grafana; }'
for spelling in typeset-fx declare-f-x export-dashdash export-quoted set-a env-command env-file; do
  fresh
  case "$spelling" in
    typeset-fx)      label='typeset -fx trivy';        shadow_step "$fn" 'typeset -fx trivy' "$scan" ;;
    declare-f-x)     label='declare -f -x trivy';      shadow_step "$fn" 'declare -f -x trivy' "$scan" ;;
    export-dashdash) label='export -f -- trivy';       shadow_step "$fn" 'export -f -- trivy' "$scan" ;;
    export-quoted)   label='export -f "trivy"';        shadow_step "$fn" 'export -f "trivy"' "$scan" ;;
    set-a)           label='set -a, then trivy()';     shadow_step 'set -a' "$fn" "$scan" ;;
    env-command)     label="env 'BASH_FUNC_trivy%%=...' before a command"; shadow_step "env '$fnvar' $scan" ;;
    env-file)        label="'BASH_FUNC_trivy%%=...' written to the environment file"; shadow_step "echo '$fnvar' >> \"\$GITHUB_ENV\"" "$scan" ;;
  esac
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if steer_error "job 'scan'" "step 'shadow the scanner'" trivy; then
    pass "an exported function ($label) fails naming the step and the function"
  else
    fail "an exported function ($label) fails naming the step and the function" "exit=$rc" "$out"
  fi
done

# 33 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): a line
# that writes to the environment file sets what it prints there, so one that
# names a steering variable anywhere is refused, however it is printed: printf
# with the name as an argument, in the NAME=value form (probe P09) and in the
# NAME<<DELIMITER form (probe P08). A name that is only read, as in e2e.yml's
# E2E_KUBECONFIG=$HOME/.kube/config, writes another variable and passes beside
# the first, so that run holds exactly one error.
fresh
steps_line scan <<'EOF'
    steps:
      - name: write the cache path
        run: |
          set -eu
          printf '%s=%s\n' XDG_CACHE_HOME /tmp/c >> "$GITHUB_ENV"
      - name: point at the cluster
        run: |
          set -eu
          echo "E2E_KUBECONFIG=$HOME/.kube/config" >> "$GITHUB_ENV"
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" "step 'write the cache path'" XDG_CACHE_HOME && ! grep -qF "point at the cluster" <<<"$out"; then
  pass "XDG_CACHE_HOME printed as an argument into the environment file fails naming the step and the name; \$HOME read beside it passes"
else
  fail "XDG_CACHE_HOME printed as an argument into the environment file fails naming the step and the name; \$HOME read beside it passes" "exit=$rc" "$out"
fi
fresh
steps_line scan <<'EOF'
    steps:
      - name: write a startup file
        run: |
          set -eu
          printf '%s<<%s\n%s\n%s\n' BASH_ENV E /tmp/s E >> "$GITHUB_ENV"
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" "step 'write a startup file'" BASH_ENV; then
  pass "BASH_ENV printed as an argument in the NAME<<DELIMITER form fails naming the step and the name"
else
  fail "BASH_ENV printed as an argument in the NAME<<DELIMITER form fails naming the step and the name" "exit=$rc" "$out"
fi

# 34 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16):
# allexport exports every variable set after it, a plain read included, so
# read -r XDG_CACHE_HOME hands the value to every command the step starts
# while no assignment shows (probes P12 and P06; checked with bash on
# 2026-12-16: without allexport a child sees nothing, with it /tmp/c). The
# owner's option A refuses allexport itself, whatever follows it: turned on in
# a step's run text with set -a, the error names the step; turned on by a
# job's default shell, bash -o allexport, it names the job. Each error says
# allexport. No workflow uses it today.
fresh
steps_line scan <<'EOF'
    steps:
      - name: read the cache path
        run: |
          set -eu
          set -a
          read -r XDG_CACHE_HOME <<< /tmp/c
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" "step 'read the cache path'" allexport; then
  pass "set -a in a run text fails naming the step and saying allexport"
else
  fail "set -a in a run text fails naming the step and saying allexport" "exit=$rc" "$out"
fi
fresh
steps_line scan <<'EOF'
    defaults:
      run:
        shell: "bash -o allexport {0}"
    steps:
      - name: read the cache path
        run: |
          set -eu
          read -r XDG_CACHE_HOME <<< /tmp/c
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if steer_error "job 'scan'" allexport; then
  pass "a job's default shell with -o allexport fails naming the job and saying allexport"
else
  fail "a job's default shell with -o allexport fails naming the job and saying allexport" "exit=$rc" "$out"
fi

# 35 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): a
# comment line in a run text is not code, so what it mentions sets nothing.
# The review of #545 found the lint refusing two (F01, F04): a note that
# names HOME= and a warning against export -f, which gave eight errors, one
# per word after it. Refusing a comment is a false alarm, and a lint that
# raises them gets read past; both lines here pass.
fresh
steps_line scan <<'EOF'
    steps:
      - name: scan the image
        run: |
          set -eu
          # on the runner HOME=/home/runner
          # never export -f trivy here: every bash below would run it
          scripts/scan-image.sh "$IMAGE" grafana vex report.json
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "comment lines in a run text that mention HOME= and export -f pass"
else
  fail "comment lines in a run text that mention HOME= and export -f pass" "exit=$rc" "$out"
fi

# 36 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): a
# NAME= that sets nothing in the step's environment is not refused. The
# review of #545 found three such false alarms (F02, F03, F05): a name and
# its value printed to the log, a variable handed to a container started
# with docker run -e, and a line written to a file another program reads, not
# to the environment file. All three in one step pass. The settings that do
# reach the step stay refused: HOME= before a command (case 26), export
# (case 23), and a line written to the environment file (cases 24 and 33).
fresh
steps_line scan <<'EOF'
    steps:
      - name: print and hand on
        run: |
          set -eu
          echo "HOME=$HOME"
          docker run --rm -e HOME=/tmp/h alpine true
          printf 'XDG_CACHE_HOME=/cache\n' > app.env
EOF
out=$("$LINT" "$SB" 2>&1); rc=$?
if left_alone; then
  pass "NAME= printed, handed to docker run -e or written to another file passes"
else
  fail "NAME= printed, handed to docker run -e or written to another file passes" "exit=$rc" "$out"
fi

# 37 (Req 7.10 as amended by task 21.3 and widened in #544; the owner's option
# A of 2026-12-16): a declared name, set again below the top level, fails as
# set again wherever the steering rule now reads a setting. The declared name
# is TRIVY_DB_REPOSITORY, as in build.yml and rescan.yml: the steering rule
# passes it over because it is declared, so only the set-again rule can catch
# it. Each place in a fresh sandbox, each refused naming the place and saying
# again: (a) the environment file in the NAME<<EOF form (review probe P27),
# (b) a job container's env block, (c) a step's shell line. And (d) a whole
# comment line that names the variable with a value sets nothing and passes.
declare_trivy_db() {  # the sandbox's declared top-level variable becomes TRIVY_DB_REPOSITORY, in cron.yml and its declaration
  sed -i 's#SCANNER_DB_REPOSITORY: ghcr.io/acme/scanner-db:2#TRIVY_DB_REPOSITORY: ghcr.io/aquasecurity/trivy-db:2#' \
    "$SB/.github/workflows/cron.yml" "$SB/catalogue-policy.yaml"
  reads_as "$SB/.github/workflows/cron.yml" 'y["env"] == {"TRIVY_DB_REPOSITORY": "ghcr.io/aquasecurity/trivy-db:2"}' \
    && reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["cron.yml"]["env"] == {"TRIVY_DB_REPOSITORY": "ghcr.io/aquasecurity/trivy-db:2"}'
}
for place in env-file container-env shell-line comment; do
  fresh
  if ! declare_trivy_db; then
    fail "the declared TRIVY_DB_REPOSITORY set again ($place)" "the sandbox edit did not go in: cron.yml or its declaration does not hold TRIVY_DB_REPOSITORY alone"
    continue
  fi
  case "$place" in
    env-file) steps_line scan <<'EOF'
    steps:
      - name: mirror the database
        run: |
          set -eu
          printf '%s\n' 'TRIVY_DB_REPOSITORY<<E' 'other.example/db:2' 'E' >> "$GITHUB_ENV"
EOF
      ;;
    container-env) steps_line scan <<'EOF'
    container:
      image: alpine
      env:
        TRIVY_DB_REPOSITORY: other.example/db:2
    steps: [{run: "true"}]
EOF
      ;;
    shell-line) steps_line scan <<'EOF'
    steps:
      - name: scan through the mirror
        shell: env TRIVY_DB_REPOSITORY=other.example/db:2 bash -e {0}
        run: "true"
EOF
      ;;
    comment) steps_line scan <<'EOF'
    steps:
      - name: scan the image
        run: |
          set -eu
          # TRIVY_DB_REPOSITORY=other.example/db:2 was the old mirror
          scripts/scan-image.sh "$IMAGE" grafana vex report.json
EOF
      ;;
  esac
  out=$("$LINT" "$SB" 2>&1); rc=$?
  case "$place" in
    env-file)      t="the declared TRIVY_DB_REPOSITORY written to the environment file as NAME<<EOF fails as set again, naming the step"
                   steer_error "job 'scan'" "step 'mirror the database'" TRIVY_DB_REPOSITORY again ;;
    container-env) t="the declared TRIVY_DB_REPOSITORY in a job container's env block fails as set again, naming the job"
                   steer_error "job 'scan'" TRIVY_DB_REPOSITORY again ;;
    shell-line)    t="the declared TRIVY_DB_REPOSITORY on a step's shell line fails as set again, naming the step"
                   steer_error "job 'scan'" "step 'scan through the mirror'" TRIVY_DB_REPOSITORY again ;;
    comment)       t="a comment line naming the declared TRIVY_DB_REPOSITORY with a value passes"
                   left_alone ;;
  esac
  if [ $? -eq 0 ]; then pass "$t"; else fail "$t" "exit=$rc" "$out"; fi
done

# 38 (Req 7.10 as widened in #544; the owner's option A of 2026-12-16): the
# command string of bash -c or sh -c is a script of its own, so a setting at
# a command start inside it steers what it runs as one in the run text does.
# Since the lint reads a NAME= only at a command start (to pass the false
# alarms of case 36), the string is read as run text too. Each input in a
# fresh sandbox, refused naming the step and the name: (a) export inside
# bash -c '...', (b) an assignment before a command inside sh -c "...".
for form in bash-c sh-c; do
  fresh
  case "$form" in
    bash-c) steps_line scan <<'EOF'
    steps:
      - name: scan in a subshell
        run: |
          set -eu
          bash -c 'export HOME=/x; trivy image x'
EOF
      t="export HOME inside bash -c '...' fails naming the step and HOME"; step="step 'scan in a subshell'"; name=HOME ;;
    sh-c) steps_line scan <<'EOF'
    steps:
      - name: scan in sh
        run: |
          set -eu
          sh -c "XDG_CACHE_HOME=/tmp/c scripts/scan-image.sh image grafana vex report.json"
EOF
      t="XDG_CACHE_HOME before a command inside sh -c \"...\" fails naming the step and the name"; step="step 'scan in sh'"; name=XDG_CACHE_HOME ;;
  esac
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if steer_error "job 'scan'" "$step" "$name"; then pass "$t"; else fail "$t" "exit=$rc" "$out"; fi
done

# 39 (F86, Req 7.7): rescan.yml's dispatch input drill offers options, and
# triage.drills in the policy file holds the substitute feed address of each
# one but none, which substitutes nothing. An option with no entry there can
# be picked on the run form and has no address to fetch, so it is refused,
# naming the option and triage.drills. The option lists of the workflow and
# its declaration stay equal, so the comparison of case 11 has nothing to
# say. The sandbox passes first with an entry for both drills; then the entry
# of kev-synthetic goes, and that is the only fault left.
fresh
cat > "$SB/.github/workflows/rescan.yml" <<'EOF'
name: rescan
on:
  workflow_dispatch:
    inputs:
      drill:
        description: "a drill, this run only"
        type: choice
        options: [none, kev-outage, kev-synthetic]
        default: none
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  rescan.yml:
    schedule: null
    inputs:
      drill:
        type: choice
        options: [none, kev-outage, kev-synthetic]
        default: none
    permissions:
      contents: read
triage:
  drills:
    kev-outage: https://kev-outage.invalid/feed.json
    kev-synthetic: https://feeds.example/kev-synthetic.json
EOF
t="a drill option with no entry under triage.drills fails naming the option and triage.drills"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "the sandbox with an entry for every drill does not pass: exit=$rc" "$out"
else
  sed -i '/^    kev-synthetic: /d' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'list(y["triage"]["drills"]) == ["kev-outage"]'; then
    fail "$t" "the sandbox edit did not go in: triage.drills does not hold kev-outage alone"
  elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "rescan.yml" | grep -F "drill option 'kev-synthetic'" \
      | grep -F "triage.drills" | grep -qF "(F86, Req 7.7)"; then
    pass "$t"
  else
    fail "$t" "exit=$rc" "$out"
  fi
fi

# 40 (F86, Req 7.7): the reverse of case 39. An entry under triage.drills
# that rescan.yml's drill input does not offer as an option can never be
# chosen on the run form, so its address is declared and never fetched. It is
# refused, naming the entry and triage.drills. The option lists of the
# workflow and its declaration stay equal, and every option but none keeps
# its entry, so neither case 11 nor case 39 has anything to say. The sandbox
# passes first with an option for the one entry; then the entry kev-extra is
# added, and that is the only fault.
fresh
cat > "$SB/.github/workflows/rescan.yml" <<'EOF'
name: rescan
on:
  workflow_dispatch:
    inputs:
      drill:
        description: "a drill, this run only"
        type: choice
        options: [none, kev-outage]
        default: none
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  rescan.yml:
    schedule: null
    inputs:
      drill:
        type: choice
        options: [none, kev-outage]
        default: none
    permissions:
      contents: read
triage:
  drills:
    kev-outage: https://kev-outage.invalid/feed.json
EOF
t="an entry under triage.drills that the drill input does not offer fails naming the entry and triage.drills"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "the sandbox with an option for every entry does not pass: exit=$rc" "$out"
else
  echo '    kev-extra: https://feeds.example/kev-extra.json' >> "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'list(y["triage"]["drills"]) == ["kev-outage", "kev-extra"]'; then
    fail "$t" "the sandbox edit did not go in: triage.drills does not hold kev-outage and kev-extra"
  elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "rescan.yml" | grep -F "drill entry 'kev-extra'" \
      | grep -F "triage.drills" | grep -q "(F86, Req 7\.7)$"; then
    pass "$t"
  else
    fail "$t" "exit=$rc" "$out"
  fi
fi

# 41 (F86, Req 7.7): the option none substitutes nothing, and Req 7.7 allows
# a substitute for every option other than none and for no other name. An
# entry none under triage.drills is therefore refused although the drill
# input offers none as an option, which is why case 40's comparison lets it
# through. The error names the entry and triage.drills, and does not claim
# that none is missing from the options. The sandbox passes first with an
# entry for kev-outage alone; then the entry none is added, and that is the
# only fault.
fresh
cat > "$SB/.github/workflows/rescan.yml" <<'EOF'
name: rescan
on:
  workflow_dispatch:
    inputs:
      drill:
        description: "a drill, this run only"
        type: choice
        options: [none, kev-outage]
        default: none
permissions:
  contents: read
jobs:
  a:
    runs-on: ubuntu-latest
    steps: [{run: "true"}]
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  rescan.yml:
    schedule: null
    inputs:
      drill:
        type: choice
        options: [none, kev-outage]
        default: none
    permissions:
      contents: read
triage:
  drills:
    kev-outage: https://kev-outage.invalid/feed.json
EOF
t="an entry none under triage.drills fails naming the entry and triage.drills"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "the sandbox without an entry none does not pass: exit=$rc" "$out"
else
  echo '    none: https://feeds.example/none.json' >> "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'list(y["triage"]["drills"]) == ["kev-outage", "none"]'; then
    fail "$t" "the sandbox edit did not go in: triage.drills does not hold kev-outage and none"
  elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "rescan.yml" | grep -F "drill entry 'none'" \
      | grep -F "triage.drills" | grep -vF "is not an option" | grep -q "(F86, Req 7\.7)$"; then
    pass "$t"
  else
    fail "$t" "exit=$rc" "$out"
  fi
fi

# 42 (task 32.2, Req 7.10 as amended; the track's FR-1): a secret is kept by
# GitHub and stands in no file, so the policy file lists the secrets of the
# repository that a workflow's jobs name, under `workflows.<file>.secrets`,
# and the lint holds the workflow to that list. A job that names no
# environment and names a secret the list lacks fails, naming the workflow,
# the job and the secret: whoever adds a secret to a workflow is told to
# declare it. One case, two runs on one sandbox: a workflow deploy.yml whose
# one job, upload, names no environment and reads `secrets.DEPLOY_TOKEN` in a
# step's `env:` block.
# 1. The declaration lists DEPLOY_TOKEN, and the tree passes. A guard: it
#    passes before the rule and must pass with it, because the workflow holds
#    two mentions that are no reads and that no declaration lists. One is a
#    commented-out line that carries a whole `${{ secrets.COMMENTED_ONLY }}`:
#    a comment is no YAML, and a lint that searched the file's text and not
#    the parsed job would ask for it (rescan.yml names a secret in a comment
#    and reads none of the repository's). The other is `secrets.PLAIN_TEXT`
#    in a run text, outside any `${{ }}`: GitHub reads a secret inside an
#    expression only, so these are words the step prints. The same text
#    holds an expression that names no secret, `${{ github.run_id }}`, so
#    that a lint which searched a whole text once it holds an expression
#    would ask for the name too. Each mention was seen failing this run in a
#    fake repository: against a lint that searched the file's text, against
#    one that searched every text of the job, and against one that searched
#    a whole text that holds an expression.
# 2. The `secrets` line goes from the declaration, and that is the only
#    fault. The edit is read back as parsed YAML, so an edit that matched
#    nothing fails the case. The run must end with 1 and print exactly one
#    `::error` line, which holds the workflow, the job, the secret and, at
#    its end, the criterion; and nothing the run prints may hold either of
#    the two names that are no reads.
fresh
cat > "$SB/.github/workflows/deploy.yml" <<'EOF'
name: deploy
on:
  pull_request:
permissions:
  contents: read
jobs:
  upload:
    runs-on: ubuntu-latest
    steps:
      - env:
          DEPLOY_TOKEN: ${{ secrets.DEPLOY_TOKEN }}
          # FALLBACK_TOKEN: ${{ secrets.COMMENTED_ONLY }}
        run: |
          echo "run ${{ github.run_id }}: the token is secrets.PLAIN_TEXT in the repository's settings"
          scripts/upload.sh
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  deploy.yml:
    schedule: null
    permissions:
      contents: read
    secrets: [DEPLOY_TOKEN]
EOF
t="a secret that a job without an environment names and workflows.<file>.secrets does not list fails naming the workflow, the job and the secret"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "the sandbox whose declaration lists the secret does not pass: exit=$rc" "$out"
else
  sed -i '/^    secrets: \[DEPLOY_TOKEN\]$/d' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["deploy.yml"] == {"schedule": None, "permissions": {"contents": "read"}}'; then
    fail "$t" "the sandbox edit did not go in: deploy.yml's declaration does not hold its schedule and its permissions alone"
  elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "deploy.yml" | grep -F "job 'upload'" \
      | grep -F "DEPLOY_TOKEN" | grep -q "(Req 7\.10)$" \
    && ! grep -qF -e "COMMENTED_ONLY" -e "PLAIN_TEXT" <<<"$out"; then
    pass "$t"
  else
    fail "$t" "exit=$rc" "$out"
  fi
fi

# 43 (task 32.2, Req 7.10 as amended; the track's FR-1): the other direction
# of case 42. A name left in `workflows.<file>.secrets` after its last read
# is gone from the workflow tells whoever copies the repository to set a
# secret that nothing uses, so a listed secret that no job of the workflow
# names is refused, naming the workflow and the secret. One case, two runs
# on one sandbox: case 42's workflow, deploy.yml, whose one job, upload,
# names no environment and reads `secrets.DEPLOY_TOKEN` in a step's `env:`
# block.
# 1. The declaration lists DEPLOY_TOKEN alone, and the tree passes.
# 2. The list gains STALE_TOKEN, a name no job reads, and that is the only
#    fault. The edit is read back as parsed YAML, so an edit that matched
#    nothing fails the case. The run must end with 1 and print exactly one
#    `::error` line, which holds the workflow and the name and, at its end,
#    the criterion. Whether DEPLOY_TOKEN stands on that line too is not
#    asserted: a message may list what the jobs do name.
# What makes run 2 sharp: the workflow mentions STALE_TOKEN twice and reads
# it nowhere, as case 42's mentions are no reads. Once in a commented-out
# line that carries a whole expression, and once as words of a run text
# outside any expression, in a text that holds an expression of its own. A
# lint that took either mention for a read would find the name in use and
# pass run 2. Each was seen doing so in a fake repository: a lint that
# searched the file's text, one that searched every text of the job, and one
# that searched a whole text that holds an expression.
fresh
cat > "$SB/.github/workflows/deploy.yml" <<'EOF'
name: deploy
on:
  pull_request:
permissions:
  contents: read
jobs:
  upload:
    runs-on: ubuntu-latest
    steps:
      - env:
          DEPLOY_TOKEN: ${{ secrets.DEPLOY_TOKEN }}
          # OLD_TOKEN: ${{ secrets.STALE_TOKEN }}
        run: |
          echo "run ${{ github.run_id }}: secrets.STALE_TOKEN is read no longer"
          scripts/upload.sh
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  deploy.yml:
    schedule: null
    permissions:
      contents: read
    secrets: [DEPLOY_TOKEN]
EOF
t="a secret that workflows.<file>.secrets lists and no job of the workflow names fails naming the workflow and the secret"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "the sandbox whose declaration lists the one secret its job reads does not pass: exit=$rc" "$out"
else
  sed -i 's/^    secrets: \[DEPLOY_TOKEN\]$/    secrets: [DEPLOY_TOKEN, STALE_TOKEN]/' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["deploy.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "secrets": ["DEPLOY_TOKEN", "STALE_TOKEN"]}'; then
    fail "$t" "the sandbox edit did not go in: deploy.yml's declaration does not list DEPLOY_TOKEN and STALE_TOKEN beside its schedule and its permissions"
  elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "deploy.yml" | grep -F "STALE_TOKEN" | grep -q "(Req 7\.10)$"; then
    pass "$t"
  else
    fail "$t" "exit=$rc" "$out"
  fi
fi

# 44 (task 32.2, Req 7.10 as amended; the track's FR-1): an environment is
# GitHub's named place for a job's secrets and rules. GitHub keeps it, as it
# keeps a secret, and no file holds it, so an environment that a job names is
# a declared value too: the job's entry under `workflows.<file>.jobs` declares
# it as `environment: <name>`. A job that names an environment its entry does
# not declare fails, naming the workflow, the job and the environment. And an
# entry that holds `environment` and nothing else is an entry: until this
# case the lint refused it as one that declares neither a runner nor
# permissions (case 18, run 3), and an environment is a third thing an entry
# may declare. One case, two runs on one sandbox: a workflow site.yml of two
# jobs that read no secret. Job deploy names its environment as a text,
# `environment: production`; job publish names its own as a map of `name` and
# `url`, the other form GitHub takes and the one rescan.yml's job page uses.
# 1. The declaration holds an entry for each job, `environment: production`
#    for deploy and `environment: pages` for publish, each entry that one key
#    alone, and the tree passes. Before the lint admitted such an entry this
#    run failed with two lines, each saying that the entry declares neither a
#    runner nor permissions (slice 3 of task 32.2).
# 2. deploy's entry goes from the declaration and publish's stays, and that
#    is the only fault. The edit is read back as parsed YAML, so an edit that
#    matched nothing fails the case. The run must end with 1 and print
#    exactly one `::error` line, which holds the workflow, `job 'deploy'`,
#    the environment's name and, at its end, the criterion; and nothing the
#    run prints may hold publish or its environment, which is still declared.
# An environment declared and not named, and a name that differs from the
# declared one, are the next case's.
fresh
cat > "$SB/.github/workflows/site.yml" <<'EOF'
name: site
on:
  pull_request:
permissions:
  contents: read
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production
    steps: [{run: "true"}]
  publish:
    runs-on: ubuntu-latest
    environment:
      name: pages
      url: ${{ steps.deployment.outputs.page_url }}
    steps: [{run: "true"}]
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  site.yml:
    schedule: null
    permissions:
      contents: read
    jobs:
      deploy:
        environment: production
      publish:
        environment: pages
EOF
t="an environment that a job names and its entry does not declare fails naming the workflow, the job and the environment, and an entry that holds an environment alone passes"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "the sandbox whose two entries each declare their job's environment and nothing else does not pass: exit=$rc" "$out"
else
  sed -i '/^      deploy:$/,/^        environment: production$/d' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["site.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "jobs": {"publish": {"environment": "pages"}}}'; then
    fail "$t" "the sandbox edit did not go in: site.yml's declaration does not hold publish's entry alone under its jobs, beside its schedule and its permissions"
  elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "site.yml" | grep -F "job 'deploy'" \
      | grep -F "production" | grep -q "(Req 7\.10)$" \
    && ! grep -qF -e "publish" -e "pages" <<<"$out"; then
    pass "$t"
  else
    fail "$t" "exit=$rc" "$out"
  fi
fi

# 45 (task 32.2, Req 7.10 as amended; the track's FR-1): the other direction
# of case 44, and the difference. An entry that declares an environment its
# job does not name tells whoever copies the repository to create one that
# nothing uses, and an entry that declares another name than its job uses
# tells them to create the wrong one. Each fails with one line that names the
# workflow, the job and both sides: the declared name, and the name the job
# uses or that it uses none. Case 44's sandbox, built by a function because
# run 3 starts from it again: site.yml, whose job deploy names production as
# a text and whose job publish names pages inside a map of `name` and `url`,
# each with an entry that declares its job's environment. Three runs:
# 1. As built, the tree passes.
# 2. publish's entry declares staging where its job names pages, and that is
#    the only fault. One `::error` line, which holds the workflow,
#    `job 'publish'`, both names and, at its end, the criterion. The job's
#    name stands inside the map, so this run shows that the lint takes it out
#    of there: the line holds pages, and it holds nothing else of the map, no
#    brace, no `'name'` and no page_url, as a lint that printed the map as it
#    is would. Nothing the run prints may hold deploy or its environment,
#    which is declared as it is named.
# 3. From the sandbox as built again: the `environment:` line goes from the
#    workflow's job deploy, and its entry still declares production. One
#    `::error` line, which holds the workflow, `job 'deploy'`, the declared
#    name and, at its end, the criterion.
# Each edit is read back as parsed YAML before the lint is judged, and with
# it that publish's environment is a map whose name is pages. A lint that
# took a map for no environment named cannot pass: once it holds run 3, it
# refuses publish's entry in run 1. Seen in a fake repository, each failing
# the run named: that lint (run 1), one that compares the map with the
# declared name (run 1), one that prints the map (run 2), one that holds the
# difference and not the missing name (run 3) and the reverse (run 2), and
# one that reports a difference as two lines, one for each direction (run 2).
site_sandbox() {  # site_sandbox: fresh, plus site.yml and its declaration, each of the two jobs with an entry that declares the environment it names
  fresh
  cat > "$SB/.github/workflows/site.yml" <<'EOF'
name: site
on:
  pull_request:
permissions:
  contents: read
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment: production
    steps: [{run: "true"}]
  publish:
    runs-on: ubuntu-latest
    environment:
      name: pages
      url: ${{ steps.upload.outputs.page_url }}
    steps: [{run: "true"}]
EOF
  cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  site.yml:
    schedule: null
    permissions:
      contents: read
    jobs:
      deploy:
        environment: production
      publish:
        environment: pages
EOF
}
publish_in_a_map='y["jobs"]["publish"]["environment"] == {"name": "pages", "url": "${{ steps.upload.outputs.page_url }}"}'
t="an environment that an entry declares and its job does not name, or names by another name, fails naming the workflow, the job and both sides"
site_sandbox
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "run 1: the sandbox whose two entries each declare the environment their job names does not pass: exit=$rc" "$out"
else
  sed -i 's/^        environment: pages$/        environment: staging/' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["site.yml"]["jobs"] == {"deploy": {"environment": "production"}, "publish": {"environment": "staging"}}' \
    || ! reads_as "$SB/.github/workflows/site.yml" "$publish_in_a_map and y['jobs']['deploy']['environment'] == 'production'"; then
    fail "$t" "run 2: the sandbox edit did not go in: publish's entry does not declare staging beside deploy's production, or the workflow's jobs do not name pages in a map and production"
  elif ! { [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "site.yml" | grep -F "job 'publish'" | grep -F "staging" | grep -F "pages" \
      | grep -vF -e "page_url" -e "{" -e "'name'" | grep -q "(Req 7\.10)$" \
    && ! grep -qF -e "deploy" -e "production" <<<"$out"; }; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    site_sandbox
    sed -i '/^    environment: production$/d' "$SB/.github/workflows/site.yml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! reads_as "$SB/.github/workflows/site.yml" "$publish_in_a_map and y['jobs']['deploy'] == {'runs-on': 'ubuntu-latest', 'steps': [{'run': 'true'}]}" \
      || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["site.yml"]["jobs"] == {"deploy": {"environment": "production"}, "publish": {"environment": "pages"}}'; then
      fail "$t" "run 3: the sandbox edit did not go in: the workflow's job deploy still names an environment or publish's moved, or the two entries are not as built"
    elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
      && grep '^::error' <<<"$out" | grep -F "site.yml" | grep -F "job 'deploy'" | grep -F "production" | grep -q "(Req 7\.10)$"; then
      pass "$t"
    else
      fail "$t" "run 3: exit=$rc" "$out"
    fi
  fi
fi

# 46 (task 32.2, Req 7.10 as amended; the track's FR-1): a job that names an
# environment has the secrets it names declared at its own entry,
# `workflows.<file>.jobs.<job>.secrets`, because they are that environment's:
# whoever copies the repository reads there where each one is to be set, in
# the environment and not among the repository's secrets (rescan.yml's job
# status-data reads its deploy key that way). Until this case the lint passed
# such a job over when it read secrets; cases 42 and 43 hold a job without an
# environment to the workflow's list. A secret such a job names that its
# entry does not list fails, naming the workflow, the job and the secret.
# One sandbox: a workflow data.yml whose one job, push, names the environment
# status and reads `secrets.DEPLOY_KEY` in a step's `with:` block. Three runs:
# 1. push's entry declares `environment: status` and `secrets: [DEPLOY_KEY]`,
#    the workflow declares no list of its own, and the tree passes.
# 2. The entry's `secrets` line goes and its `environment` stays, and that is
#    the only fault. One `::error` line, which holds the workflow,
#    `job 'push'`, the secret and, at its end, the criterion.
# 3. From there, the name is written where a job without an environment has
#    its own: `secrets: [DEPLOY_KEY]` at the workflow. The name is declared,
#    in the wrong place. Still one `::error` line and not two: the line of
#    run 2 and, beside it, case 43's line for a listed name that no job
#    without an environment reads would send a reader to two faults where one
#    line moved. It holds the workflow, `job 'push'`, the secret and both key
#    paths, where the name stands and where it belongs, and ends with the
#    criterion.
# Each edit is read back as parsed YAML before the lint is judged. Seen in a
# fake repository, each failing the run named: a lint that still passes the
# job over (run 2), one that takes the workflow's list for such a job (run
# 3, with no line or with case 43's alone), one that prints both lines (run
# 3) and one whose line holds one of the two paths (run 3).
fresh
cat > "$SB/.github/workflows/data.yml" <<'EOF'
name: data
on:
  pull_request:
permissions:
  contents: read
jobs:
  push:
    runs-on: ubuntu-latest
    environment: status
    steps:
      - uses: example/checkout@v1
        with:
          ssh-key: ${{ secrets.DEPLOY_KEY }}
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  data.yml:
    schedule: null
    permissions:
      contents: read
    jobs:
      push:
        environment: status
        secrets: [DEPLOY_KEY]
EOF
t="a secret that a job with an environment names and its entry does not list fails naming the workflow, the job and the secret, in one line also where the workflow's list holds the name"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "run 1: the sandbox whose entry declares the job's environment and the secret it reads does not pass: exit=$rc" "$out"
else
  sed -i '/^        secrets: \[DEPLOY_KEY\]$/d' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["data.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "jobs": {"push": {"environment": "status"}}}'; then
    fail "$t" "run 2: the sandbox edit did not go in: data.yml's declaration does not hold push's entry with its environment alone, beside its schedule and its permissions"
  elif ! { [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
    && grep '^::error' <<<"$out" | grep -F "data.yml" | grep -F "job 'push'" | grep -F "DEPLOY_KEY" | grep -q "(Req 7\.10)$"; }; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    sed -i 's/^  data\.yml:$/&\n    secrets: [DEPLOY_KEY]/' "$SB/catalogue-policy.yaml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["data.yml"] == {"secrets": ["DEPLOY_KEY"], "schedule": None, "permissions": {"contents": "read"}, "jobs": {"push": {"environment": "status"}}}'; then
      fail "$t" "run 3: the sandbox edit did not go in: data.yml's declaration does not list DEPLOY_KEY at the workflow, with push's entry as run 2 left it"
    elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
      && grep '^::error' <<<"$out" | grep -F "data.yml" | grep -F "job 'push'" | grep -F "DEPLOY_KEY" \
        | grep -F "workflows.data.yml.secrets" | grep -F "workflows.data.yml.jobs.push.secrets" | grep -q "(Req 7\.10)$"; then
      pass "$t"
    else
      fail "$t" "run 3: exit=$rc" "$out"
    fi
  fi
fi

# 47 (task 32.2, Req 7.10 as amended; the track's FR-1): the other direction
# of case 46, and the entry that holds a list without an environment. An
# entry's `secrets` is what whoever copies the repository is told to set in
# the job's environment, so a name left in it after its last read asks for a
# secret that nothing uses: a listed name that the job does not name fails,
# naming the workflow, the job, the secret and the list's key path. And an
# entry's list holds the secrets of the environment that entry declares, so
# a list at an entry that declares none belongs to no environment: such an
# entry fails, naming the workflow, the job and the key path. Three runs, the
# first two on case 46's sandbox, data.yml, whose job push names the
# environment status and reads `secrets.DEPLOY_KEY`:
# 1. push's entry declares its environment and `secrets: [DEPLOY_KEY]`, and
#    the tree passes.
# 2. The list gains STALE_KEY, a name the job does not read, and that is the
#    only fault: one `::error` line, which holds the workflow, `job 'push'`,
#    the name, the key path `workflows.data.yml.jobs.push.secrets` and, at
#    its end, the criterion. As in case 43, the workflow mentions STALE_KEY
#    twice and reads it nowhere, in a commented-out line that carries a whole
#    expression and as words of a run text outside any expression: a lint
#    that took either for a read would pass. Then the list gains a second
#    such name, UNUSED_KEY, and the lines become two, each with the workflow,
#    the job, the key path and the criterion, each name on one of them: one
#    line for each name, which a lint that printed one line for the whole
#    list does not give.
# 3. A second sandbox: a workflow ci.yml whose one job, build, names no
#    environment and reads `secrets.BUILD_TOKEN`, and whose entry holds
#    `secrets: [BUILD_TOKEN]` and no environment, the workflow declaring no
#    list of its own. Among the `::error` lines exactly one holds the
#    workflow, `job 'build'`, the key path
#    `workflows.ci.yml.jobs.build.secrets` and the word environment, and ends
#    with the criterion. The lines are not counted: beside it may stand case
#    42's line for BUILD_TOKEN, which the workflow's list lacks, and case
#    18's for an entry that declares none of a runner, permissions and an
#    environment, and neither holds that key path.
# Each edit is read back as parsed YAML before the lint is judged. Seen in a
# fake repository, each failing the run named: a lint that searched the
# file's text, one that searched every text of the job and one that searched
# a whole text that holds an expression (run 2, the first name), one that
# printed one line for the whole list (run 2, the second name), one whose
# line lacks the key path (run 2), and one without the line for a list at an
# entry that declares no environment (run 3).
fresh
cat > "$SB/.github/workflows/data.yml" <<'EOF'
name: data
on:
  pull_request:
permissions:
  contents: read
jobs:
  push:
    runs-on: ubuntu-latest
    environment: status
    steps:
      - uses: example/checkout@v1
        with:
          ssh-key: ${{ secrets.DEPLOY_KEY }}
          # token: ${{ secrets.STALE_KEY }}
      - run: |
          echo "run ${{ github.run_id }}: secrets.STALE_KEY is read no longer"
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  data.yml:
    schedule: null
    permissions:
      contents: read
    jobs:
      push:
        environment: status
        secrets: [DEPLOY_KEY]
EOF
push_lines() {  # push_lines: the ::error lines of the run that hold data.yml, job 'push' and the key path of its entry's list, and end with the criterion
  grep '^::error' <<<"$out" | grep -F "data.yml" | grep -F "job 'push'" | grep -F "workflows.data.yml.jobs.push.secrets" | grep "(Req 7\.10)$"
}
push_entry_reads() {  # push_entry_reads <the list as a python literal>: data.yml's declaration holds push's entry with its environment and that list, beside its schedule and its permissions
  reads_as "$SB/catalogue-policy.yaml" "y['workflows']['data.yml'] == {'schedule': None, 'permissions': {'contents': 'read'}, 'jobs': {'push': {'environment': 'status', 'secrets': $1}}}"
}
ci_sandbox() {  # ci_sandbox: fresh, plus ci.yml, whose job build names no environment and reads one secret, and a declaration whose entry for build holds a list and no environment
  fresh
  cat > "$SB/.github/workflows/ci.yml" <<'EOF'
name: ci
on:
  pull_request:
permissions:
  contents: read
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - env:
          BUILD_TOKEN: ${{ secrets.BUILD_TOKEN }}
        run: scripts/build.sh
EOF
  cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  ci.yml:
    schedule: null
    permissions:
      contents: read
    jobs:
      build:
        secrets: [BUILD_TOKEN]
EOF
}
t="a secret that a job's entry lists and its job does not name fails naming the workflow, the job, the secret and the key path, one line for each name, and so does a list at an entry without an environment"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "run 1: the sandbox whose entry declares the job's environment and the one secret it reads does not pass: exit=$rc" "$out"
else
  sed -i 's/^        secrets: \[DEPLOY_KEY\]$/        secrets: [DEPLOY_KEY, STALE_KEY]/' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! push_entry_reads "['DEPLOY_KEY', 'STALE_KEY']"; then
    fail "$t" "run 2: the sandbox edit did not go in: push's entry does not list DEPLOY_KEY and STALE_KEY beside its environment"
  elif ! { [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] && [ "$(push_lines | grep -cF "STALE_KEY")" -eq 1 ]; }; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    sed -i 's/^        secrets: \[DEPLOY_KEY, STALE_KEY\]$/        secrets: [DEPLOY_KEY, STALE_KEY, UNUSED_KEY]/' "$SB/catalogue-policy.yaml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! push_entry_reads "['DEPLOY_KEY', 'STALE_KEY', 'UNUSED_KEY']"; then
      fail "$t" "run 2, the second name: the sandbox edit did not go in: push's entry does not list DEPLOY_KEY, STALE_KEY and UNUSED_KEY beside its environment"
    elif ! { [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 2 ] && [ "$(push_lines | grep -c "")" -eq 2 ] \
      && push_lines | grep -qF "STALE_KEY" && push_lines | grep -qF "UNUSED_KEY"; }; then
      fail "$t" "run 2, the second name: exit=$rc" "$out"
    else
      ci_sandbox
      out=$("$LINT" "$SB" 2>&1); rc=$?
      listed_without=$(grep '^::error' <<<"$out" | grep -F "ci.yml" | grep -F "job 'build'" | grep -F "workflows.ci.yml.jobs.build.secrets" | grep -F "environment" | grep -c "(Req 7\.10)$")
      if [ "$rc" -eq 1 ] && [ "$listed_without" -eq 1 ]; then
        pass "$t"
      else
        fail "$t" "run 3: exit=$rc; $listed_without line(s) hold ci.yml, job 'build', workflows.ci.yml.jobs.build.secrets and environment and end with (Req 7.10), wanted 1" "$out"
      fi
    fi
  fi
fi

# 48 (task 32.2, Req 7.10 as amended; the track's FR-1): GitHub reads a
# secret's name without regard to case, so `secrets.deploy_token` and
# `secrets.DEPLOY_TOKEN` are one secret, and `secrets.github_token` is
# GitHub's own token, which nobody sets and no declaration lists. Until this
# case the lint compared names as written and knew the token in capitals
# only. One sandbox: a workflow api.yml whose one job, call, names no
# environment. Three runs:
# 1. The job reads GitHub's own token in three spellings, GITHUB_TOKEN,
#    github_token and GitHub_Token, and no other secret, and nothing is
#    declared. The tree passes. Before the lint knew the token in every
#    spelling this run failed with two lines, each asking for one of the
#    other two spellings as a secret that the workflow's list lacks (slice 7
#    of task 32.2).
# 2. The job gains a read written in lower case, `secrets.deploy_token`, and
#    the declaration gains `secrets: [DEPLOY_TOKEN]`: one secret in two
#    spellings, and the tree passes. Both directions are in this run: the
#    read finds its name in the list (case 42), and the listed name finds
#    its read (case 43).
# 3. The declaration's `secrets` line goes, and that is the only fault. One
#    `::error` line, which holds the workflow, `job 'call'`, the secret and,
#    at its end, the criterion. Which of the two spellings the line prints is
#    the lint's choice, so the name is looked for without regard to case.
#    Nothing the run prints may hold GitHub's own token in any spelling.
# Each edit is read back as parsed YAML before the lint is judged. Seen in a
# fake repository, each failing the run named: a lint that compares without
# regard to case and knows the token in capitals only (run 1), one that
# knows the token in every spelling and compares the other names as written
# (run 2), and one that compares without regard to case in one of the two
# directions only (run 2, either direction).
fresh
cat > "$SB/.github/workflows/api.yml" <<'EOF'
name: api
on:
  pull_request:
permissions:
  contents: read
jobs:
  call:
    runs-on: ubuntu-latest
    steps:
      - env:
          TOKEN_A: ${{ secrets.GITHUB_TOKEN }}
          TOKEN_B: ${{ secrets.github_token }}
          TOKEN_C: ${{ secrets.GitHub_Token }}
        run: scripts/call.sh
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  api.yml:
    schedule: null
    permissions:
      contents: read
EOF
t="a secret's name is read without regard to case: GitHub's own token is asked for in no spelling, and a secret read in lower case and declared in capitals is one secret"
out=$("$LINT" "$SB" 2>&1); rc=$?
if [ "$rc" -ne 0 ]; then
  fail "$t" "run 1: the sandbox whose job reads GitHub's own token in three spellings and no other secret does not pass: exit=$rc" "$out"
else
  sed -i 's/^          TOKEN_C: .*$/&\n          TOKEN_D: ${{ secrets.deploy_token }}/' "$SB/.github/workflows/api.yml"
  sed -i 's/^  api\.yml:$/&\n    secrets: [DEPLOY_TOKEN]/' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! reads_as "$SB/.github/workflows/api.yml" 'y["jobs"]["call"]["steps"][0]["env"] == {"TOKEN_A": "${{ secrets.GITHUB_TOKEN }}", "TOKEN_B": "${{ secrets.github_token }}", "TOKEN_C": "${{ secrets.GitHub_Token }}", "TOKEN_D": "${{ secrets.deploy_token }}"}' \
    || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["api.yml"] == {"secrets": ["DEPLOY_TOKEN"], "schedule": None, "permissions": {"contents": "read"}}'; then
    fail "$t" "run 2: the sandbox edits did not go in: job call does not read secrets.deploy_token beside the token's three spellings, or api.yml's declaration does not list DEPLOY_TOKEN"
  elif [ "$rc" -ne 0 ]; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    sed -i '/^    secrets: \[DEPLOY_TOKEN\]$/d' "$SB/catalogue-policy.yaml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["api.yml"] == {"schedule": None, "permissions": {"contents": "read"}}'; then
      fail "$t" "run 3: the sandbox edit did not go in: api.yml's declaration does not hold its schedule and its permissions alone"
    elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
      && grep '^::error' <<<"$out" | grep -F "api.yml" | grep -F "job 'call'" | grep -iF "deploy_token" | grep -q "(Req 7\.10)$" \
      && ! grep -qiF "github_token" <<<"$out"; then
      pass "$t"
    else
      fail "$t" "run 3: exit=$rc" "$out"
    fi
  fi
fi

# 49 (task 32.2, Req 7.10 as amended; the track's FR-1): the forms a read is
# written in. Beside `${{ secrets.NAME }}` GitHub takes the index form,
# `secrets['NAME']` and `secrets["NAME"]`, the context word in any spelling
# of case, `SECRETS.NAME`, and an `if:` value, which it reads as an
# expression without the braces. Until this case the lint saw none of the
# three: a secret read in one of them alone counted as read nowhere, so its
# declared name failed as one that no job names, and taken out of the
# declaration it was asked for by nothing. One sandbox: a workflow forms.yml
# whose one job, call, names no environment and reads four secrets, one in
# each form and each under its own name, so that a form the lint misses
# shows by name: INDEX_SINGLE, INDEX_DOUBLE, UPPER_WORD and, in a step's
# `if:`, BARE_IF. The workflow also holds two mentions that are no read and
# must stay none: a run text that carries an expression naming no secret
# and, outside it, the words `secrets['NOT_A_READ']`, and a step's `name:`,
# which holds no expression at all, with the words
# `secrets.NOT_A_READ_EITHER`. An `if:` is the one key whose whole value is
# an expression, so a lint that read every text that way, or every text
# without braces, or a whole text once it holds an expression, would take
# one of the two for a read. Neither name may stand in what either run
# prints. Two runs:
# 1. The declaration lists the four names and the tree passes. The workflow
#    is read back first as parsed YAML, so each form reaches the lint as it
#    is written here. Before the lint read the three forms this run failed
#    with four lines, one for each declared name that no job was seen to
#    name (slice 8 of task 32.2).
# 2. The declaration's `secrets` line goes, and that is the only fault. Four
#    `::error` lines and no more, each of which holds the workflow,
#    `job 'call'`, exactly one of the four names and, at its end, the
#    criterion, and each name stands on exactly one line.
# Seen in a fake repository: a lint that lacks one of the forms fails run 1
# with the line for that form's name, the single quotes, the double quotes,
# the word in capitals and the `if:` each in turn, and each of the three
# lints named above fails run 1 asking for NOT_A_READ, NOT_A_READ_EITHER or
# both.
forms_as_written() {  # true when forms.yml, as parsed, holds the four reads and the two mentions as written below
  python3 - "$SB/.github/workflows/forms.yml" 2>/dev/null <<'PY'
import sys, yaml
steps = yaml.safe_load(open(sys.argv[1]))["jobs"]["call"]["steps"]
ok = (
    steps[0]["name"] == "how secrets.NOT_A_READ_EITHER is set is in the handbook"
    and steps[0]["env"] == {
        "TOKEN_A": "${{ secrets['INDEX_SINGLE'] }}",
        "TOKEN_B": '${{ secrets["INDEX_DOUBLE"] }}',
        "TOKEN_C": "${{ SECRETS.UPPER_WORD }}",
    }
    and steps[0]["run"] == "echo \"run ${{ github.run_id }}: the handbook writes it secrets['NOT_A_READ']\"\n"
    and steps[1] == {"if": "secrets.BARE_IF != ''", "run": "scripts/call.sh"}
)
sys.exit(0 if ok else 1)
PY
}
fresh
cat > "$SB/.github/workflows/forms.yml" <<'EOF'
name: forms
on:
  pull_request:
permissions:
  contents: read
jobs:
  call:
    runs-on: ubuntu-latest
    steps:
      - name: how secrets.NOT_A_READ_EITHER is set is in the handbook
        env:
          TOKEN_A: ${{ secrets['INDEX_SINGLE'] }}
          TOKEN_B: ${{ secrets["INDEX_DOUBLE"] }}
          TOKEN_C: ${{ SECRETS.UPPER_WORD }}
        run: |
          echo "run ${{ github.run_id }}: the handbook writes it secrets['NOT_A_READ']"
      - if: secrets.BARE_IF != ''
        run: scripts/call.sh
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  forms.yml:
    schedule: null
    permissions:
      contents: read
    secrets: [INDEX_SINGLE, INDEX_DOUBLE, UPPER_WORD, BARE_IF]
EOF
t="a secret is read in each form it is written in: the index form in single and in double quotes, the context word in capitals and a step's if: value without braces are reads, each held to the declaration by name, and the same words outside an expression are none"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! forms_as_written; then
  fail "$t" "run 1: the sandbox is not as written: forms.yml, read as parsed YAML, does not hold the four reads and the two mentions"
elif [ "$rc" -ne 0 ] || grep -qF "NOT_A_READ" <<<"$out"; then
  fail "$t" "run 1: the sandbox whose job reads four secrets, one in each form, all four declared, does not pass: exit=$rc" "$out"
else
  sed -i '/^    secrets: \[INDEX_SINGLE, INDEX_DOUBLE, UPPER_WORD, BARE_IF\]$/d' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  lines=$(grep -c '^::error' <<<"$out")
  whole=0
  while IFS= read -r line; do
    held=0
    for name in INDEX_SINGLE INDEX_DOUBLE UPPER_WORD BARE_IF; do
      grep -qF "$name" <<<"$line" && held=$((held+1))
    done
    [ "$held" -eq 1 ] && grep -F "forms.yml" <<<"$line" | grep -F "job 'call'" | grep -q "(Req 7\.10)$" && whole=$((whole+1))
  done < <(grep '^::error' <<<"$out")
  off=""
  for name in INDEX_SINGLE INDEX_DOUBLE UPPER_WORD BARE_IF; do
    [ "$(grep '^::error' <<<"$out" | grep -cF "$name")" -eq 1 ] || off="$off $name"
  done
  if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["forms.yml"] == {"schedule": None, "permissions": {"contents": "read"}}'; then
    fail "$t" "run 2: the sandbox edit did not go in: forms.yml's declaration does not hold its schedule and its permissions alone"
  elif [ "$rc" -eq 1 ] && [ "$lines" -eq 4 ] && [ "$whole" -eq 4 ] && [ -z "$off" ] && ! grep -qF "NOT_A_READ" <<<"$out"; then
    pass "$t"
  else
    fail "$t" "run 2: exit=$rc; $lines ::error line(s), wanted 4; $whole of them hold forms.yml, job 'call', exactly one of the four names and (Req 7.10) at the end, wanted 4; names not on exactly one line:${off:- none}" "$out"
  fi
fi

# 50 (task 32.2, Req 7.10 as amended; the track's FR-1): a read outside the
# workflow's jobs. A workflow can name a secret in a value that belongs to no
# job, its top-level `env:` block for one, and every job then carries it.
# Until this case the lint walked the jobs only, so such a read was seen by
# nothing: its declared name failed as one that no job names, and taken out
# of the declaration it was asked for by nothing. Such a read is held to the
# workflow's own list, `workflows.<file>.secrets`, in both directions, as a
# read of a job without an environment is (cases 42 and 43), and its line
# names no job, because the read belongs to none. One sandbox: a workflow
# top.yml whose top-level `env:` holds `TOP_TOKEN: ${{ secrets.TOP_TOKEN }}`
# and whose one job, call, names no environment and reads no secret. The
# block is declared under `workflows.top.yml.env` as well, variable for
# variable, because the rule of task 21.3 holds it to that map (cases 12 and
# 13) and this case is about the secret alone. The workflow also holds two
# mentions that are no read and must stay none, both of the name NOT_A_READ:
# its `name:`, which holds no expression at all, and its `run-name:`, which
# carries an expression naming no secret and the words outside it. That name
# may stand in nothing any run prints. Three runs:
# 1. The declaration lists TOP_TOKEN and the tree passes. The workflow and
#    its declaration are read back first as parsed YAML. Before the lint
#    read outside the jobs this run failed with case 43's line for TOP_TOKEN
#    (slice 9 of task 32.2).
# 2. The declaration's `secrets` line goes, and that is the only fault. One
#    `::error` line, which holds the workflow, the secret, the key path
#    `workflows.top.yml.secrets` and, at its end, the criterion, and which
#    names no job: it holds no `job '`.
# 3. The top-level block gains `GH: ${{ secrets.github_token }}`, GitHub's
#    own token in lower case, and the declared `env` map gains the same
#    variable, so the rule of task 21.3 stays quiet. The token is asked for
#    in no spelling outside the jobs either (case 48): the run prints the one
#    line of run 2 again, letter for letter, and nothing that holds the
#    token's name in any spelling.
# Each edit is read back as parsed YAML before the lint is judged. Seen in a
# fake repository, each failing the run named: a lint that counts the read
# for one of the jobs and names that job (run 2), one that reads a text
# outside the jobs as a whole, every such text or only one that holds an
# expression or only one that holds none (run 1, asking for NOT_A_READ), one
# that takes the read for a read and asks for nothing (run 2, it passes),
# one that asks and counts no read (run 1, case 43's line), and one that
# asks for the token outside the jobs (run 3).
fresh
cat > "$SB/.github/workflows/top.yml" <<'EOF'
name: top, the handbook says how secrets.NOT_A_READ is set
run-name: "top by ${{ github.actor }}, see secrets.NOT_A_READ in the handbook"
on:
  pull_request:
permissions:
  contents: read
env:
  TOP_TOKEN: ${{ secrets.TOP_TOKEN }}
jobs:
  call:
    runs-on: ubuntu-latest
    steps:
      - run: scripts/call.sh
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  top.yml:
    schedule: null
    permissions:
      contents: read
    env:
      TOP_TOKEN: ${{ secrets.TOP_TOKEN }}
    secrets: [TOP_TOKEN]
EOF
t="a secret read outside the workflow's jobs, in its top-level env block, is held to the workflow's list in both directions and its line names no job; GitHub's own token is asked for there in no spelling, and words outside an expression are no read"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/top.yml" 'y["name"] == "top, the handbook says how secrets.NOT_A_READ is set" and y["run-name"] == "top by ${{ github.actor }}, see secrets.NOT_A_READ in the handbook" and y["env"] == {"TOP_TOKEN": "${{ secrets.TOP_TOKEN }}"} and y["jobs"] == {"call": {"runs-on": "ubuntu-latest", "steps": [{"run": "scripts/call.sh"}]}}' \
  || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["top.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "env": {"TOP_TOKEN": "${{ secrets.TOP_TOKEN }}"}, "secrets": ["TOP_TOKEN"]}'; then
  fail "$t" "run 1: the sandbox is not as written: top.yml or its declaration, read as parsed YAML, does not hold the read in the top-level env block, the two mentions, the job without a read, or the declared env map and list"
elif [ "$rc" -ne 0 ] || grep -qF "NOT_A_READ" <<<"$out"; then
  fail "$t" "run 1: the sandbox whose top-level env block reads TOP_TOKEN, declared in the workflow's list, does not pass: exit=$rc" "$out"
else
  sed -i '/^    secrets: \[TOP_TOKEN\]$/d' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  outside=$(grep '^::error' <<<"$out")
  if ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["top.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "env": {"TOP_TOKEN": "${{ secrets.TOP_TOKEN }}"}}'; then
    fail "$t" "run 2: the sandbox edit did not go in: top.yml's declaration does not hold its schedule, its permissions and its env map alone"
  elif [ "$rc" -ne 1 ] || [ "$(grep -c '^::error' <<<"$out")" -ne 1 ] \
    || ! grep -F "top.yml" <<<"$outside" | grep -F "TOP_TOKEN" | grep -F "workflows.top.yml.secrets" | grep -q "(Req 7\.10)$" \
    || grep -qF "job '" <<<"$outside" || grep -qF "NOT_A_READ" <<<"$out"; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    sed -i 's/^  TOP_TOKEN: .*$/&\n  GH: ${{ secrets.github_token }}/' "$SB/.github/workflows/top.yml"
    sed -i 's/^      TOP_TOKEN: .*$/&\n      GH: ${{ secrets.github_token }}/' "$SB/catalogue-policy.yaml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! reads_as "$SB/.github/workflows/top.yml" 'y["env"] == {"TOP_TOKEN": "${{ secrets.TOP_TOKEN }}", "GH": "${{ secrets.github_token }}"}' \
      || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["top.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "env": {"TOP_TOKEN": "${{ secrets.TOP_TOKEN }}", "GH": "${{ secrets.github_token }}"}}'; then
      fail "$t" "run 3: the sandbox edits did not go in: top.yml's top-level env block and its declared env map do not both hold TOP_TOKEN and GH, or the declaration holds a list"
    elif [ "$rc" -eq 1 ] && [ "$(grep '^::error' <<<"$out")" = "$outside" ] \
      && ! grep -qiF "github_token" <<<"$out" && ! grep -qF "NOT_A_READ" <<<"$out"; then
      pass "$t"
    else
      fail "$t" "run 3: exit=$rc; wanted the one line of run 2 and no other: $outside" "$out"
    fi
  fi
fi

# 51 (task 32.2, Req 7.10 as amended; the track's FR-1): a read the lint
# cannot put a name to. Three forms hand a job secrets without naming one:
# the whole context, `${{ toJSON(secrets) }}`; a computed index,
# `${{ secrets[format('{0}_KEY', matrix.target)] }}`, whose name is made
# while the job runs; and a job that calls another workflow and passes all
# of them on, `secrets: inherit`. No declaration can list what such a read
# takes, so each fails whatever is declared, and its line names the
# workflow, the job and what was written, so that the reader finds the
# place. Until this case the lint passed all three. An unnamed read is no
# name either: no run may print a line that asks for a secret called TOJSON
# or FORMAT, the words a lint would get by taking the function for a name.
# One sandbox: a workflow unnamed.yml whose job call names no environment
# and reads `secrets.NAMED_KEY`, declared in the workflow's list. Its run
# text carries an expression naming no secret and, outside it, the words
# `toJSON(secrets)`: words outside an expression are no read here either
# (case 42). Four runs:
# 1. The tree passes: a named read in the form of case 42 is not refused.
# 2. The step's `env:` gains `ALL: ${{ toJSON(secrets) }}`. One `::error`
#    line, which holds the workflow, `job 'call'`, the text
#    `toJSON(secrets)` and, at its end, the criterion. Before the lint knew
#    the whole context this run passed (slice 10 of task 32.2).
# 3. That read is replaced by
#    `PICK: ${{ secrets[format('{0}_KEY', matrix.target)] }}`. One `::error`
#    line, which holds the workflow, `job 'call'`, the text
#    `format('{0}_KEY', matrix.target)` and the criterion at its end.
# 4. That read goes again, and the workflow gains a second job, relay, which
#    calls another workflow with `secrets: inherit`. As in case 20 the called
#    file is not in the sandbox and relay has no entry: a job that calls a
#    workflow has no runner of its own and needs none. Exactly one `::error`
#    line holds the workflow, `job 'relay'`, the word inherit and the
#    criterion at its end. The lines of this run are not counted.
# The workflow's jobs are read back as parsed YAML in every run before the
# lint is judged. Seen in a fake repository, each failing the run named: a
# lint that lacks the whole context (run 2), the computed index (run 3) or
# the inherit (run 4), each with exit 0; one whose line names no job (run
# 2); one that refuses every mention of the context in an expression, the
# named form too (run 1); one that searches a whole text for the context
# (run 1); and one that takes the function for a secret's name (run 2 for
# TOJSON, run 3 for FORMAT).
unnamed_jobs_are() {  # unnamed_jobs_are <run>: true when unnamed.yml's jobs, as parsed, are those of that run
  python3 - "$SB/.github/workflows/unnamed.yml" "$1" 2>/dev/null <<'PY'
import sys, yaml
jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
def call(more):
    env = {"NAMED": "${{ secrets.NAMED_KEY }}", **more}
    run = "echo \"run ${{ github.run_id }}: toJSON(secrets) is in no log\"\n"
    return {"runs-on": "ubuntu-latest", "steps": [{"env": env, "run": run}]}
want = {
    "1": {"call": call({})},
    "2": {"call": call({"ALL": "${{ toJSON(secrets) }}"})},
    "3": {"call": call({"PICK": "${{ secrets[format('{0}_KEY', matrix.target)] }}"})},
    "4": {"call": call({}), "relay": {"uses": "./.github/workflows/other.yml", "secrets": "inherit"}},
}[sys.argv[2]]
sys.exit(0 if jobs == want else 1)
PY
}
unnamed_line() {  # unnamed_line <job> <what was written>: how many ::error lines of $out hold unnamed.yml, that job and that text and end with the criterion
  grep '^::error' <<<"$out" | grep -F "unnamed.yml" | grep -F "job '$1'" | grep -F -e "$2" | grep -c "(Req 7\.10)$"
}
fresh
cat > "$SB/.github/workflows/unnamed.yml" <<'EOF'
name: unnamed
on:
  pull_request:
permissions:
  contents: read
jobs:
  call:
    runs-on: ubuntu-latest
    steps:
      - env:
          NAMED: ${{ secrets.NAMED_KEY }}
        run: |
          echo "run ${{ github.run_id }}: toJSON(secrets) is in no log"
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  unnamed.yml:
    schedule: null
    permissions:
      contents: read
    secrets: [NAMED_KEY]
EOF
t="a read that names no secret fails whatever is declared, naming the workflow, the job and what was written: the whole context, a computed index and a called workflow's secrets: inherit; a named read beside them passes, and no line asks for a secret called after a function"
no_name='TOJSON|FORMAT'
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! unnamed_jobs_are 1 || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["unnamed.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "secrets": ["NAMED_KEY"]}'; then
  fail "$t" "run 1: the sandbox is not as written: unnamed.yml's jobs or its declaration, read as parsed YAML, differ"
elif [ "$rc" -ne 0 ] || grep -qE "$no_name" <<<"$out"; then
  fail "$t" "run 1: the sandbox whose job reads one named secret, declared, does not pass: exit=$rc" "$out"
else
  sed -i 's/^          NAMED: .*$/&\n          ALL: ${{ toJSON(secrets) }}/' "$SB/.github/workflows/unnamed.yml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! unnamed_jobs_are 2; then
    fail "$t" "run 2: the sandbox edit did not go in: job call's step does not read toJSON(secrets) beside its named secret"
  elif [ "$rc" -ne 1 ] || [ "$(grep -c '^::error' <<<"$out")" -ne 1 ] || [ "$(unnamed_line call 'toJSON(secrets)')" -ne 1 ] || grep -qE "$no_name" <<<"$out"; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    sed -i "s/^          ALL: .*\$/          PICK: \${{ secrets[format('{0}_KEY', matrix.target)] }}/" "$SB/.github/workflows/unnamed.yml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! unnamed_jobs_are 3; then
      fail "$t" "run 3: the sandbox edit did not go in: job call's step does not read secrets[format('{0}_KEY', matrix.target)] in place of toJSON(secrets)"
    elif [ "$rc" -ne 1 ] || [ "$(grep -c '^::error' <<<"$out")" -ne 1 ] || [ "$(unnamed_line call "format('{0}_KEY', matrix.target)")" -ne 1 ] || grep -qE "$no_name" <<<"$out"; then
      fail "$t" "run 3: exit=$rc" "$out"
    else
      sed -i '/^          PICK: /d' "$SB/.github/workflows/unnamed.yml"
      cat >> "$SB/.github/workflows/unnamed.yml" <<'EOF'
  relay:
    uses: ./.github/workflows/other.yml
    secrets: inherit
EOF
      out=$("$LINT" "$SB" 2>&1); rc=$?
      if ! unnamed_jobs_are 4; then
        fail "$t" "run 4: the sandbox edits did not go in: job call does not read its named secret alone, or job relay does not call ./.github/workflows/other.yml with secrets: inherit"
      elif [ "$rc" -eq 1 ] && [ "$(unnamed_line relay 'inherit')" -eq 1 ] && ! grep -qE "$no_name" <<<"$out"; then
        pass "$t"
      else
        fail "$t" "run 4: exit=$rc; $(unnamed_line relay 'inherit') ::error line(s) hold unnamed.yml, job 'relay' and inherit and end with (Req 7.10), wanted 1" "$out"
      fi
    fi
  fi
fi

# 52 (task 32.2, Req 7.10 as amended; the track's FR-1): where an expression
# ends. GitHub does not end an expression at a `}}` that stands inside a
# quoted text: a single quote opens a text and the next one closes it, and
# `{{` and `}}` are how `format()` writes a brace. So in
# `${{ format('{{0}} is {0}', secrets.BEHIND_BRACES) }}` the read stands
# behind a `}}` and is a read all the same. Until this case the lint ended
# an expression at the first `}}`, cut this one off inside its text and saw
# no read: the declared name failed as one that nothing names, and taken out
# of the declaration it was asked for by nothing. One sandbox: a workflow
# braces.yml whose one job, call, names no environment and whose one step
# holds that expression in its run text, the name declared in the
# workflow's list. The same text holds two mentions that are no read and
# must stay none. Behind the expression's true end, outside any expression,
# stand the words `secrets.PAST_THE_END`: an expression ends at the first
# `}}` outside a text and no later, so a lint that read on from the early
# `}}` to be safe would take them for a read. And a second expression,
# `${{ format('secrets.IN_QUOTES is {0}', github.run_id) }}`, holds a name
# inside a text, which is words and no read: the lint has passed over a text
# since slice 10 of task 32.2, and this case is the first to hold it to
# that. Neither name may stand in what any run prints. Three runs:
# 1. The declaration lists BEHIND_BRACES and the tree passes. Before the
#    lint looked for the end outside a text this run failed with case 43's
#    line for BEHIND_BRACES (slice 11 of task 32.2).
# 2. The declaration's `secrets` line goes, and that is the only fault. One
#    `::error` line, which holds the workflow, `job 'call'`, the secret and,
#    at its end, the criterion.
# 3. The read becomes one without a name, behind the same braces:
#    `${{ format('{{0}} is {0}', toJSON(secrets)) }}`. One `::error` line,
#    which holds the workflow, `job 'call'`, the text `toJSON(secrets)` and
#    the criterion at its end (case 51).
# The job is read back as parsed YAML in every run before the lint is
# judged. Seen in a fake repository, each failing run 1: a lint that takes a
# name from inside a text (it asks for IN_QUOTES), and one that, where the
# first `}}` falls inside a text, reads the rest whole, up to the next
# expression or to the end of the text (it asks for PAST_THE_END or for
# IN_QUOTES).
call_step_reads() {  # call_step_reads <read>: true when braces.yml's job call, as parsed, is one step whose run text holds that read behind the braces, the words past the end and the name in quotes
  python3 - "$SB/.github/workflows/braces.yml" "$1" 2>/dev/null <<'PY'
import sys, yaml
jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
run = (
    "echo \"${{ format('{{0}} is {0}', " + sys.argv[2] + ") }}, where secrets.PAST_THE_END is only words\"\n"
    "echo \"${{ format('secrets.IN_QUOTES is {0}', github.run_id) }}\"\n"
)
sys.exit(0 if jobs == {"call": {"runs-on": "ubuntu-latest", "steps": [{"run": run}]}} else 1)
PY
}
fresh
cat > "$SB/.github/workflows/braces.yml" <<'EOF'
name: braces
on:
  pull_request:
permissions:
  contents: read
jobs:
  call:
    runs-on: ubuntu-latest
    steps:
      - run: |
          echo "${{ format('{{0}} is {0}', secrets.BEHIND_BRACES) }}, where secrets.PAST_THE_END is only words"
          echo "${{ format('secrets.IN_QUOTES is {0}', github.run_id) }}"
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  braces.yml:
    schedule: null
    permissions:
      contents: read
    secrets: [BEHIND_BRACES]
EOF
t="an expression ends at the first }} outside a quoted text: a secret read behind a }} that a text holds is a read, held to the declaration by name or failed as a read without a name, and words behind the expression's end or inside a text are none"
no_read='IN_QUOTES|PAST_THE_END'
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! call_step_reads 'secrets.BEHIND_BRACES' || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["braces.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "secrets": ["BEHIND_BRACES"]}'; then
  fail "$t" "run 1: the sandbox is not as written: braces.yml's job or its declaration, read as parsed YAML, differs"
elif [ "$rc" -ne 0 ] || grep -qE "$no_read" <<<"$out"; then
  fail "$t" "run 1: the sandbox whose job reads BEHIND_BRACES behind a }} inside a text, the name declared, does not pass: exit=$rc" "$out"
else
  sed -i '/^    secrets: \[BEHIND_BRACES\]$/d' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! call_step_reads 'secrets.BEHIND_BRACES' || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["braces.yml"] == {"schedule": None, "permissions": {"contents": "read"}}'; then
    fail "$t" "run 2: the sandbox edit did not go in: braces.yml's declaration does not hold its schedule and its permissions alone, or its job differs"
  elif [ "$rc" -ne 1 ] || [ "$(grep -c '^::error' <<<"$out")" -ne 1 ] \
    || ! grep '^::error' <<<"$out" | grep -F "braces.yml" | grep -F "job 'call'" | grep -F "BEHIND_BRACES" | grep -q "(Req 7\.10)$" \
    || grep -qE "$no_read" <<<"$out"; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    sed -i 's/secrets\.BEHIND_BRACES/toJSON(secrets)/' "$SB/.github/workflows/braces.yml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! call_step_reads 'toJSON(secrets)'; then
      fail "$t" "run 3: the sandbox edit did not go in: job call's step does not read toJSON(secrets) in place of secrets.BEHIND_BRACES"
    elif [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] \
      && grep '^::error' <<<"$out" | grep -F "braces.yml" | grep -F "job 'call'" | grep -F "toJSON(secrets)" | grep -q "(Req 7\.10)$" \
      && ! grep -qE "$no_read" <<<"$out"; then
      pass "$t"
    else
      fail "$t" "run 3: exit=$rc" "$out"
    fi
  fi
fi

# 53 (task 32.2, Req 7.10 as amended; the track's FR-1): an environment the
# lint cannot name. Cases 44 and 45 hold a job's environment to its entry
# where it is a plain name. Three forms give no plain name: a name given by
# an expression, `environment: ${{ inputs.target }}`, which says where the
# job runs only once it runs; an `environment:` key without a value; and an
# `environment:` map without a `name:` key. No declaration can say which
# environment such a job runs in, so each fails whatever is declared, with
# one line that names the workflow and the job. Until this case the first
# passed wherever the declaration repeated the expression letter for letter,
# because the two were compared as texts, and the other two passed in
# silence. One sandbox: a workflow place.yml whose one job, push, reads no
# secret, with an entry that declares its environment. Five runs:
# 1. The job names the environment status, a plain name, and its entry
#    declares status. The tree passes: a plain name is not refused.
# 2. The job's line becomes `environment: ${{ inputs.target }}` and the
#    entry declares the same text. One `::error` line, which holds the
#    workflow, `job 'push'`, the text `inputs.target` and, at its end, the
#    criterion. Before the lint knew an expression for no name this run
#    passed (slice 12 of task 32.2).
# 3. The job's key stands without a value and the entry declares status
#    again. One `::error` line and no more, which holds the workflow,
#    `job 'push'`, the word environment and the criterion at its end. One
#    fault is one line: no second line saying that the declared environment
#    is not named (case 45) stands beside it.
# 4. The job's key holds a map without a name,
#    `environment: {url: https://example.org}`, the entry as before. One
#    `::error` line and no more, with the same four parts.
# 5. The entry goes from the declaration and the map without a name stays.
#    The same one line still stands: the fault is the job's, whatever is
#    declared for it, and so with nothing declared too. A lint that only
#    widened case 45's line to the forms of runs 3 and 4 passes those two
#    runs and prints nothing here.
# The job and its entry are read back as parsed YAML in every run before
# the lint is judged. Seen in a fake repository, each failing the run named:
# a lint that lacks the expression (run 2), the key without a value (run 3)
# or the map without a name (run 4), each with exit 0; one that prints case
# 45's line beside its own (run 3); one that prints case 45's line and none
# of its own for the forms of runs 3 and 4 (run 5, exit 0); one whose line
# names no job (run 2); and one that refuses every environment, the plain
# name too (run 1).
place_is() {  # place_is <job push's environment> <its declared environment>, each as Python: true when place.yml's jobs and its declaration, as parsed, hold them
  reads_as "$SB/.github/workflows/place.yml" 'y["jobs"] == {"push": {"runs-on": "ubuntu-latest", "environment": '"$1"', "steps": [{"run": "scripts/push.sh"}]}}' \
    && reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["place.yml"] == {"schedule": None, "permissions": {"contents": "read"}, "jobs": {"push": {"environment": '"$2"'}}}'
}
push_line() {  # push_line <text>: true when $out holds one ::error line and no more, and it holds place.yml, job 'push' and that text and ends with the criterion
  [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] && grep '^::error' <<<"$out" | grep -F "place.yml" | grep -F "job 'push'" | grep -F -e "$1" | grep -q "(Req 7\.10)$"
}
fresh
cat > "$SB/.github/workflows/place.yml" <<'EOF'
name: place
on:
  pull_request:
permissions:
  contents: read
jobs:
  push:
    runs-on: ubuntu-latest
    environment: status
    steps:
      - run: scripts/push.sh
EOF
cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  place.yml:
    schedule: null
    permissions:
      contents: read
    jobs:
      push:
        environment: status
EOF
t="an environment that is no plain name fails whatever is declared, naming the workflow and the job: a name given by an expression, though the declaration repeats it letter for letter, a key without a value and a map without a name, one line each, the last also where nothing is declared for the job; a plain name, declared, passes"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! place_is '"status"' '"status"'; then
  fail "$t" "run 1: the sandbox is not as written: place.yml's job push or its entry, read as parsed YAML, differs"
elif [ "$rc" -ne 0 ]; then
  fail "$t" "run 1: the sandbox whose job names the environment status, declared at its entry, does not pass: exit=$rc" "$out"
else
  sed -i 's/^    environment: status$/    environment: ${{ inputs.target }}/' "$SB/.github/workflows/place.yml"
  sed -i 's/^        environment: status$/        environment: "${{ inputs.target }}"/' "$SB/catalogue-policy.yaml"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! place_is '"${{ inputs.target }}"' '"${{ inputs.target }}"'; then
    fail "$t" "run 2: the sandbox edits did not go in: job push's environment and its declared environment are not both the text \${{ inputs.target }}"
  elif [ "$rc" -ne 1 ] || ! push_line 'inputs.target'; then
    fail "$t" "run 2: exit=$rc" "$out"
  else
    sed -i 's/^    environment: .*$/    environment:/' "$SB/.github/workflows/place.yml"
    sed -i 's/^        environment: .*$/        environment: status/' "$SB/catalogue-policy.yaml"
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! place_is 'None' '"status"'; then
      fail "$t" "run 3: the sandbox edits did not go in: job push's environment key does not stand without a value, or its entry does not declare status"
    elif [ "$rc" -ne 1 ] || ! push_line 'environment'; then
      fail "$t" "run 3: exit=$rc" "$out"
    else
      sed -i 's|^    environment:$|    environment: {url: https://example.org}|' "$SB/.github/workflows/place.yml"
      out=$("$LINT" "$SB" 2>&1); rc=$?
      if ! place_is '{"url": "https://example.org"}' '"status"'; then
        fail "$t" "run 4: the sandbox edit did not go in: job push's environment is not a map that holds a url and no name, or its entry does not declare status"
      elif [ "$rc" -ne 1 ] || ! push_line 'environment'; then
        fail "$t" "run 4: exit=$rc" "$out"
      else
        sed -i '/^  place\.yml:$/,$ { /^    jobs:$/d; /^      push:$/d; /^        environment: status$/d }' "$SB/catalogue-policy.yaml"
        out=$("$LINT" "$SB" 2>&1); rc=$?
        if ! reads_as "$SB/.github/workflows/place.yml" 'y["jobs"] == {"push": {"runs-on": "ubuntu-latest", "environment": {"url": "https://example.org"}, "steps": [{"run": "scripts/push.sh"}]}}' \
          || ! reads_as "$SB/catalogue-policy.yaml" 'y["workflows"]["place.yml"] == {"schedule": None, "permissions": {"contents": "read"}}'; then
          fail "$t" "run 5: the sandbox edit did not go in: place.yml's declaration still holds an entry for job push, or the job's environment is no longer the map without a name"
        elif [ "$rc" -eq 1 ] && push_line 'environment'; then
          pass "$t"
        else
          fail "$t" "run 5: exit=$rc" "$out"
        fi
      fi
    fi
  fi
fi

# 54 (task 32.2, Req 7.10 as amended; the track's FR-1): the closing line.
# When nothing differs the lint prints one line that says what it held, and
# a reader of the validate log takes that line for the list of what was
# checked. Since task 32.2 the lint holds secrets and jobs' environments
# too, and until this case the line named neither, so the log told less
# than was checked. One run on the sandbox as fresh() leaves it, where
# everything matches: exit 0, and the one line that starts
# `lint-workflow-policy: every` names both. The wording is the lint's: the
# line is searched without regard to case for `secret`, and for
# `environment` in a place other than the words `environment value` or
# `environment variable`, which stand for the top-level `env:` block (cases
# 12 and 13) and say nothing of a job's environment. Until this case no case
# of this suite read the closing line's words.
fresh
t="the closing line of a run in which nothing differs names the secrets and the jobs' environments among what was held"
out=$("$LINT" "$SB" 2>&1); rc=$?
closing=$(grep '^lint-workflow-policy: every' <<<"$out")
lacks=""
grep -qi "secret" <<<"$closing" || lacks="$lacks, no word of a secret"
sed -E 's/environment (value|variable)s?//Ig' <<<"$closing" | grep -qi "environment" || lacks="$lacks, no word of a job's environment (environment value is the top-level env block)"
if [ "$rc" -eq 0 ] && [ "$(grep -c '^lint-workflow-policy: every' <<<"$out")" -eq 1 ] && [ -z "$lacks" ]; then
  pass "$t"
else
  fail "$t" "exit=$rc; $(grep -c '^lint-workflow-policy: every' <<<"$out") line(s) start with 'lint-workflow-policy: every', wanted 1${lacks:+; the line holds${lacks#,}}" "$out"
fi

# 55 (task 34.14, Req 3.18): the approval job. pull_request_target gives a job
# main's rights and secrets beside a stranger's files, so one workflow may start
# by it, renovate-approve.yml, whose jobs run for the login the policy file
# declares alone and never check out or fetch the pull request themselves.
approval() { # the sandbox with an approval workflow as it should be
  fresh
  cat >> "$SB/catalogue-policy.yaml" <<'EOF'
  renovate-approve.yml:
    permissions:
      contents: read
renovate:
  login: made-up-renovate[bot]
EOF
  cat > "$SB/.github/workflows/renovate-approve.yml" <<'EOF'
name: renovate-approve
on:
  pull_request_target:
    types: [opened]
permissions:
  contents: read
jobs:
  approve:
    if: github.event.pull_request.user.login == 'made-up-renovate[bot]'
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@0000000000000000000000000000000000000000
        with:
          fetch-depth: 0
      - name: pinned tools
        run: scripts/setup-tools.sh
      - run: scripts/judge-renovate.sh
EOF
}
approval_fault() { # <label> <file> <text of the one error>
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if [ "$rc" -eq 1 ] && [ "$(grep -c '^::error' <<<"$out")" -eq 1 ] && grep '^::error' <<<"$out" | grep -F "file=.github/workflows/$2::" | grep -qF -- "$3"; then
    pass "approval job: $1"
  else
    fail "approval job: $1" "exit=$rc, want 1 and one error at $2 with: $3" "$out"
  fi
}
approval
out=$("$LINT" "$SB" 2>&1); rc=$?
[ "$rc" -eq 0 ] && pass "approval job: as it should be, it passes" || fail "approval job: as it should be, it passes" "exit=$rc" "$out"
AP="$SB/.github/workflows/renovate-approve.yml"
for form in '  pull_request_target:' 'list' 'word'; do
  approval
  case "$form" in
    list) sed -i 's/^on:$/on: [pull_request, pull_request_target]/; /^  pull_request:$/d' "$SB/.github/workflows/plain.yml" ;;
    word) sed -i 's/^on:$/on: pull_request_target/; /^  pull_request:$/d' "$SB/.github/workflows/plain.yml" ;;
    *) sed -i "s/^  pull_request:\$/$form/" "$SB/.github/workflows/plain.yml" ;;
  esac
  approval_fault "another workflow started by pull_request_target fails (written as: $form)" plain.yml "pull_request_target"
done
for key in 'ref: refs/pull/1/head' 'repository: someone/fork'; do
  approval; AP="$SB/.github/workflows/renovate-approve.yml"
  sed -i "s|^          fetch-depth: 0\$|          $key|" "$AP"
  approval_fault "a checkout with '$key' fails" renovate-approve.yml "checkout"
done
# GitHub reads an action's name and its inputs without regard to case.
approval; AP="$SB/.github/workflows/renovate-approve.yml"
sed -i 's|uses: actions/checkout@|uses: Actions/Checkout@|; s|^          fetch-depth: 0$|          Ref: refs/pull/1/head|' "$AP"
approval_fault "a checkout written 'Actions/Checkout' with 'Ref:' fails" renovate-approve.yml "checkout"
approval; AP="$SB/.github/workflows/renovate-approve.yml"
sed -i 's|^      - run: .*|      - run: \|\n          git -C x \\\n            fetch origin refs/pull/1/head|' "$AP"
approval_fault "a fetch written over two lines fails" renovate-approve.yml "scripts/judge-renovate.sh"
for line in 'git fetch origin refs/pull/1/head' 'gh pr checkout 1' 'gh pr diff 1'; do
  approval; AP="$SB/.github/workflows/renovate-approve.yml"
  sed -i "s|^      - run: .*|      - run: $line|" "$AP"
  approval_fault "a step that runs '$line' fails" renovate-approve.yml "scripts/judge-renovate.sh"
done
approval; sed -i '/^    if: /d' "$SB/.github/workflows/renovate-approve.yml"
approval_fault "a job without the condition fails" renovate-approve.yml "made-up-renovate[bot]"
approval; sed -i "s/^  login: .*/  login: another[bot]/" "$SB/catalogue-policy.yaml"
approval_fault "a login other than the policy file's fails" renovate-approve.yml "another[bot]"

# 56 (Req 7.44): a job on a GitHub-hosted linux/amd64 runner that checks the
# repository out and runs one of its scripts installs the pinned tools in the
# first step after its checkout, a step whose run text is
# `scripts/setup-tools.sh`. Here plain.yml's job `a` checks out and then runs
# scripts/lint-pins.sh directly, with no install step. It fails with an
# `::error` line that holds the workflow, `job 'a'`, the script that is
# missing and the criterion. The job is read back as parsed YAML before the
# lint is judged.
fresh
sed -i 's|^    steps: .*$|    steps:\n      - uses: actions/checkout@0123456789abcdef0123456789abcdef01234567\n      - run: scripts/lint-pins.sh|' "$SB/.github/workflows/plain.yml"
t="a job that checks out and runs a script of the repository without installing the pinned tools first fails naming the workflow and the job"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! reads_as "$SB/.github/workflows/plain.yml" 'y["jobs"] == {"a": {"runs-on": "ubuntu-latest", "steps": [{"uses": "actions/checkout@0123456789abcdef0123456789abcdef01234567"}, {"run": "scripts/lint-pins.sh"}]}}'; then
  fail "$t" "the sandbox edit did not go in: plain.yml's job a does not hold a checkout followed by scripts/lint-pins.sh, and nothing else"
elif [ "$rc" -eq 1 ] && grep -F "::error file=.github/workflows/plain.yml::lint-workflow-policy: " <<<"$out" \
  | grep -F "job 'a'" | grep -F "scripts/setup-tools.sh" | grep -qF "Req 7.44"; then
  pass "$t"
else
  fail "$t" "exit=$rc" "$out"
fi

# 57 to 67 (Req 7.44) share one sandbox job: plain.yml's job a, with the steps
# a case names. The steps are written as a YAML flow list that Python reads
# the same, so each run is read back as parsed YAML before the lint is judged.
CHECKOUT='{"uses": "actions/checkout@0123456789abcdef0123456789abcdef01234567", "id": "checkout"}'
INSTALL='{"run": "scripts/setup-tools.sh"}'
SCRIPT='{"run": "scripts/lint-pins.sh"}'
ALLOWED_IF='${{ !cancelled() && steps.checkout.outcome != '"'failure'"' }}'
run_job_a() {  # run_job_a <steps> [runner]: lints a fresh sandbox whose job a holds these steps on this runner, declared when it is given; sets out and rc; false, with out saying so, when the job did not go in
  fresh
  sed -i '/^    runs-on: /,$d' "$SB/.github/workflows/plain.yml"
  printf '    runs-on: %s\n    steps: %s\n' "${2:-ubuntu-latest}" "$1" >> "$SB/.github/workflows/plain.yml"
  if [ $# -gt 1 ]; then
    sed -i "/^  plain\.yml:$/a\\    jobs: {a: {runs-on: $2}}" "$SB/catalogue-policy.yaml"
  fi
  out=$("$LINT" "$SB" 2>&1); rc=$?
  reads_as "$SB/.github/workflows/plain.yml" 'y["jobs"] == {"a": {"runs-on": "'"${2:-ubuntu-latest}"'", "steps": '"$1"'}}' \
    || { out="the sandbox edit did not go in: plain.yml's job a does not hold the steps $1"; rc=none; return 1; }
}
tools_line() {  # tools_line <pattern>: true when an ::error line of $out holds plain.yml, job 'a', the extended pattern and Req 7.44
  grep -F "::error file=.github/workflows/plain.yml::lint-workflow-policy: " <<<"$out" | grep -F "job 'a'" | grep -E -e "$1" | grep -qF "Req 7.44"
}
job_a_passes() {  # job_a_passes <title> <steps> [runner]
  local t=$1; shift
  if run_job_a "$@" && [ "$rc" -eq 0 ]; then pass "$t"; else fail "$t" "exit=$rc" "$out"; fi
}
job_a_lacks_install() {  # job_a_lacks_install <title> <steps>...: each list of steps fails with one ::error line, which names the missing install step
  local t=$1 steps wrong=""; shift
  for steps in "$@"; do
    if ! run_job_a "$steps" || [ "$rc" -ne 1 ] || [ "$(grep -c '^::error' <<<"$out")" -ne 1 ] || ! tools_line 'scripts/setup-tools\.sh'; then
      wrong="$wrong""steps $steps: exit=$rc"$'\n'"$out"$'\n'
    fi
  done
  if [ -z "$wrong" ]; then pass "$t"; else fail "$t" "$wrong"; fi
}

# 57: an install step that may not install. It stands in the right place with
# the right run text, but an if: can skip it and continue-on-error: true lets
# the job go on after it failed, so the scripts run with the machine's tools.
# Each fails naming the key. Cases 59 and 60 hold what stays allowed.
t="an install step that may not install fails naming the workflow, the job and the key: an if: of another text, and continue-on-error: true"
wrong=""
run_job_a "[$CHECKOUT, {\"run\": \"scripts/setup-tools.sh\", \"if\": \"github.event_name == 'push'\"}, $SCRIPT]"
if [ "$rc" != 1 ] || ! tools_line "(^|[^a-z])if:"; then wrong="if: of another text: exit=$rc"$'\n'"$out"$'\n'; fi
run_job_a "[$CHECKOUT, {\"run\": \"scripts/setup-tools.sh\", \"continue-on-error\": True}, $SCRIPT]"
if [ "$rc" != 1 ] || ! tools_line "continue-on-error"; then wrong="$wrong""continue-on-error: true: exit=$rc"$'\n'"$out"$'\n'; fi
if [ -z "$wrong" ]; then pass "$t"; else fail "$t" "$wrong"; fi

# 58 to 60: the install step as it should be, and the two keys it may carry:
# the one condition that lint-validate-steps.sh requires in validate.yml, and
# continue-on-error: false, which is GitHub's default.
job_a_passes "the install step directly after the checkout passes" "[$CHECKOUT, $INSTALL, $SCRIPT]"
job_a_passes "the install step with exactly validate.yml's condition passes" \
  "[$CHECKOUT, {\"run\": \"scripts/setup-tools.sh\", \"if\": \"$ALLOWED_IF\"}, $SCRIPT]"
job_a_passes "the install step with continue-on-error: false passes" \
  "[$CHECKOUT, {\"run\": \"scripts/setup-tools.sh\", \"continue-on-error\": False}, $SCRIPT]"

# 61 and 62: the install step in the wrong place, and with more in its text.
job_a_lacks_install "an install step that comes second after the checkout fails" \
  "[$CHECKOUT, {\"run\": \"echo first\"}, $INSTALL, $SCRIPT]"
job_a_lacks_install "an install step whose run text holds a second command fails, on a line of its own or on the same line" \
  "[$CHECKOUT, {\"run\": \"scripts/setup-tools.sh\\necho done\"}, $SCRIPT]" \
  "[$CHECKOUT, {\"run\": \"scripts/setup-tools.sh || true\"}, $SCRIPT]"

# 63 to 65: the jobs that are not judged. None has an install step.
job_a_passes "a job on an arm runner is not asked for the install step" "[$CHECKOUT, $SCRIPT]" ubuntu-24.04-arm
job_a_passes "a job without a checkout is not asked for the install step" "[$SCRIPT]"
job_a_passes "a job that names a script only in a shell comment is not asked for the install step" \
  "[$CHECKOUT, {\"run\": \"# see scripts/lint-pins.sh\\necho done\"}]"

# 66: the forms in which a run text runs a script, beside case 56's bare path.
for form in '. scripts/x.sh' 'out=$(scripts/x.sh)' 'if ! scripts/x.sh; then exit 1; fi' 'python3 scripts/x.py'; do
  job_a_lacks_install "a job that runs a script as '$form' without the install step fails" "[$CHECKOUT, {\"run\": \"$form\"}]"
done

# 67: the checkout written in capitals. GitHub reads an action's name without
# regard to case, so this job checks out too and lacks the install step.
job_a_lacks_install "a job whose checkout is written 'Actions/Checkout' fails without the install step" \
  '[{"uses": "Actions/Checkout@0123456789abcdef0123456789abcdef01234567"}, '"$SCRIPT]"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-workflow-policy tests passed"
