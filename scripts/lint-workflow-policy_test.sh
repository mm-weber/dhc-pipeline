#!/usr/bin/env bash
# Tests for scripts/lint-workflow-policy.sh: sandboxed repo, no fixtures.
# Contract under test (Req 7.10): every workflow's schedule cron and every
# permissions block (workflow default and explicit per-job) must equal what
# catalogue-policy.yaml's `workflows:` section declares, each mismatch failing
# by name. GitHub reads workflow YAML literally, so the lint is what binds the
# literal values to the declared ones. A declared schedule absent from its
# workflow fails too (review D3, 2026-09-09: deleting build.yml's cron used
# to pass with a notice, and Req 2.14 would have stopped silently), and both
# workflow spellings, .yml and .yaml, are read. A variable in a workflow's
# top-level `env:` block is held to `workflows.<file>.env` the same way
# (task 21.3, Req 7.10 as amended): GitHub reads that block literally too, so
# a value that differs from the declared one fails naming the workflow, the
# variable and both values.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-workflow-policy.sh"
FAILURES=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

fresh() {
  SB=$(mktemp -d)
  mkdir -p "$SB/.github/workflows"
  cat > "$SB/catalogue-policy.yaml" <<'EOF'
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

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-workflow-policy tests passed"
