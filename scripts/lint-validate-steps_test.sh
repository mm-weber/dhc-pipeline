#!/usr/bin/env bash
# Tests for scripts/lint-validate-steps.sh: in the job 'conventions' of the
# validate workflow, every step after the checkout step runs after an earlier
# step failed, provided the checkout worked. The checkout step
# (uses: actions/checkout@...) carries 'id: checkout', and every later step
# carries an if: that is exactly
#   ${{ !cancelled() && steps.checkout.outcome != 'failure' }}
# or that text with ' && (<further condition>)' before the closing braces. A
# step without it is named in an ::error line with what it needs.
#
# "!= 'failure'", not "== 'success'": GitHub reads an id that no step carries
# as empty, so a lost 'id: checkout' would skip every step and leave the job
# green; this way the steps run and the lint names the lost id. For the same
# reason a further condition that names 'steps.<id>' for an id no earlier step
# of the job carries is refused naming the step and the id: it would silently
# never run.
#
# The further condition cannot undo the rule: its opening parenthesis closes at
# its end, it holds no status function and no job.status, and it names an id as
# steps.<id>, never as steps['<id>']. Nor can 'continue-on-error' with a value
# other than a literal false, on the job, the checkout step or a later step.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-validate-steps.sh"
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
wf() { # writes $SB/validate.yml: the checkout step, then the step lines given
  { printf 'name: validate\non:\n  pull_request:\njobs:\n  conventions:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@abc\n        id: checkout\n'; printf '%s\n' "$@"; } > "$SB/validate.yml"
}
fresh() { SB=$(mktemp -d); }
IF_GOOD="\${{ !cancelled() && steps.checkout.outcome != 'failure' }}"
further_step() { # a step named $1 whose condition carries $2 behind ' && '
  printf '%s\n' "      - name: $1" "        if: ${IF_GOOD%' }}'} && $2 }}" '        run: true'
}

# 1: a step after the checkout without an if: is skipped by any earlier
#    failure, and is refused by name
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true' \
   '      - name: lint two' '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a step after the checkout without an if: is refused naming it" 1 "$rc" "$out" "::error" "'lint two'"

# 2: the exact condition and the form with a further condition pass
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true' \
   '      - name: lint two' "        if: $IF_GOOD" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "every later step with the exact condition: exit 0, counted" 0 "$rc" "$out" "2 step(s) after the checkout"
fresh
wf '      - name: lint one' "        if: \${{ !cancelled() && steps.checkout.outcome != 'failure' && (github.event_name == 'push') }}" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "the condition with a further condition passes" 0 "$rc" "$out" "1 step(s) after the checkout"

# 3: always() is refused: it runs the step although the checkout failed
fresh
wf '      - name: lint one' '        if: always()' '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "if: always() is refused naming the step" 1 "$rc" "$out" "step 'lint one' has if: 'always()'"

# 4: ' || ' in place of ' && ' is refused, inside the condition and before a
#    further one: either side alone would then run the step
fresh
wf '      - name: lint one' "        if: \${{ !cancelled() || steps.checkout.outcome != 'failure' }}" '        run: true' \
   '      - name: lint two' "        if: \${{ !cancelled() && steps.checkout.outcome != 'failure' || (github.event_name == 'push') }}" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a condition with || in place of && is refused" 1 "$rc" "$out" "step 'lint one'" "step 'lint two'" "2 violation(s)"

# 4b: the further condition stands in one pair of parentheses, its opening one
#     closing at the end: in '(a) || (b)' the second side alone runs the step
fresh
wf "$(further_step 'lint one' "(github.event_name == 'push') || (always())")" \
   "$(further_step 'lint two' "(github.event_name == 'push') || (github.ref == 'refs/heads/main')")"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a further condition of two parenthesised sides is refused" 1 "$rc" "$out" "::error" "step 'lint one'" "step 'lint two'"
fresh
wf "$(further_step 'lint one' "(github.event_name == 'push') || true")"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "text after the last parenthesis is refused" 1 "$rc" "$out" "::error" "step 'lint one'" "1 violation(s)"

# 4c: a parenthesis inside a string does not count. A string stands in single
#     quotes, and a quote inside it is doubled
fresh
wf "$(further_step 'lint one' "(x == '(') || (github.ref != ')')")"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "two sides that only parentheses in strings join are refused" 1 "$rc" "$out" "::error" "step 'lint one'" "1 violation(s)"
fresh
wf "$(further_step 'lint one' "((github.event_name == 'push') && (github.ref == 'refs/heads/main' || (github.actor == 'x')))")" \
   "$(further_step 'lint two' "(contains(github.ref, ')') || github.ref != 'it''s (')")"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "nested parentheses and parentheses in strings pass" 0 "$rc" "$out" "2 step(s) after the checkout"

# 4d: a status function or job.status in the further condition replaces or
#     narrows the default: '(success())' skips the step after an earlier
#     failure again. GitHub reads them in any case of letters
fresh
wf "$(further_step 'lint one' "(success())")" \
   "$(further_step 'lint two' "(github.ref == 'x' && Failure ())")" \
   "$(further_step 'lint three' "(ALWAYS())")" \
   "$(further_step 'lint four' "(!Cancelled ())")" \
   "$(further_step 'lint five' "(Job.Status != 'success')")"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a status function or job.status in a further condition is refused" 1 "$rc" "$out" "::error" "step 'lint one'" "step 'lint two'" "step 'lint three'" "step 'lint four'" "step 'lint five'" "5 violation(s)"

# 5: "== 'success'" is refused: a lost 'id: checkout' would skip the step and
#    leave the job green
fresh
IF_SUCCESS="\${{ !cancelled() && steps.checkout.outcome == 'success' }}"
wf '      - name: lint one' "        if: $IF_SUCCESS" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a condition with == 'success' is refused naming the step" 1 "$rc" "$out" "step 'lint one' has if: '$IF_SUCCESS'" "needs if: $IF_GOOD"

# 6: an id named in a further condition is carried by an earlier step: GitHub
#    reads any other as empty, and the step would silently never run
IF_NAMED="\${{ !cancelled() && steps.checkout.outcome != 'failure' && (steps.npm-signatures.outcome == 'success') }}"
expect_id() { # name, actual rc, output: 'lint two' is refused for the id, not for the form of its condition
  if grep -qF 'it needs if:' <<<"$3"; then fail "$1" "refused for the form of its condition, not for the id" "$3"; return; fi
  expect "$1" 1 "$2" "$3" "::error" "step 'lint two'" "npm-signatures" "1 violation(s)"
}
fresh
wf '      - name: lint one' '        id: npm-signatures' "        if: $IF_GOOD" '        run: true' \
   '      - name: lint two' "        if: $IF_NAMED" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a further condition naming the id of an earlier step passes" 0 "$rc" "$out" "2 step(s) after the checkout"
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true' \
   '      - name: lint two' "        if: $IF_NAMED" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect_id "an id no step carries is refused naming step and id" "$rc" "$out"
fresh
wf '      - name: lint two' "        if: $IF_NAMED" '        run: true' \
   '      - name: lint one' '        id: npm-signatures' "        if: $IF_GOOD" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect_id "an id only a later step carries is refused naming step and id" "$rc" "$out"

# 6b: GitHub reads 'steps' in any case of letters, so the check does too
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true' \
   "$(further_step 'lint two' "(STEPS.npm-signatures.outcome == 'success')")"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect_id "an id no step carries is refused behind 'STEPS.' too" "$rc" "$out"

# 6c: the lint does not read the bracket form, so it refuses it, whether or
#     not a step carries the id
fresh
wf '      - name: lint one' '        id: npm-signatures' "        if: $IF_GOOD" '        run: true' \
   "$(further_step 'lint two' "(steps['npm-signatures'].outcome == 'success')")" \
   "$(further_step 'lint three' "(steps['gone'].outcome == 'success')")"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "the bracket form steps['<id>'] is refused" 1 "$rc" "$out" "::error" "step 'lint two'" "step 'lint three'" "steps["

# 7: the boundary itself: a checkout without the id every condition reads, no
#    checkout step, and no job 'conventions' are refusals, not vacuous passes
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true'
sed -i '/^        id: checkout$/d' "$SB/validate.yml"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a checkout without id: checkout is refused" 1 "$rc" "$out" "needs id: checkout"
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true'
sed -i 's|actions/checkout@abc|actions/setup-go@abc|' "$SB/validate.yml"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "no checkout step is refused" 1 "$rc" "$out" "no step that uses actions/checkout"
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true'
sed -i 's/^  conventions:$/  other:/' "$SB/validate.yml"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "no job 'conventions' is refused" 1 "$rc" "$out" "no job 'conventions'"

# 7b: continue-on-error hides a failure. On the checkout GitHub goes on with
#     outcome 'failure', every later step is skipped and the job is green; on a
#     later step it hides that step's failure; on the job, the job's. Any value
#     but a literal false is refused, as in scripts/lint-release-steps.sh
fresh
wf '      - name: lint one' "        if: $IF_GOOD" '        run: true'
sed -i 's/^    runs-on: ubuntu-latest$/&\n    continue-on-error: true/' "$SB/validate.yml"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "continue-on-error on the job is refused naming it" 1 "$rc" "$out" "::error" "job 'conventions'" "continue-on-error" "1 violation(s)"
fresh # the first line still belongs to the checkout step
wf '        continue-on-error: true' \
   '      - name: lint one' "        if: $IF_GOOD" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "continue-on-error on the checkout step is refused naming it" 1 "$rc" "$out" "::error" "step 'actions/checkout@abc'" "continue-on-error" "1 violation(s)"
fresh
wf '      - name: lint one' '        continue-on-error: true' "        if: $IF_GOOD" '        run: true' \
   '      - name: lint two' "        continue-on-error: \${{ github.event_name == 'push' }}" "        if: $IF_GOOD" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "continue-on-error on a later step is refused naming it" 1 "$rc" "$out" "::error" "step 'lint one'" "step 'lint two'" "continue-on-error" "2 violation(s)"
fresh
wf '        continue-on-error: false' \
   '      - name: lint one' '        continue-on-error: false' "        if: $IF_GOOD" '        run: true'
sed -i 's/^    runs-on: ubuntu-latest$/&\n    continue-on-error: false/' "$SB/validate.yml"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "continue-on-error: false on job and steps passes" 0 "$rc" "$out" "1 step(s) after the checkout"

out=$("$LINT" "$HERE/../.github/workflows/validate.yml" 2>&1); rc=$?
expect "the repo's validate.yml passes the lint" 0 "$rc" "$out"

# 8: a missing or unparseable file is a refusal by name
out=$("$LINT" "$SB/nope.yml" 2>&1); rc=$?
expect "a missing workflow is refused" 1 "$rc" "$out" "nope.yml does not exist"
fresh; printf 'jobs:\n  conventions: [\n' > "$SB/validate.yml"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "an unparseable workflow is refused" 1 "$rc" "$out" "not parseable YAML"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-validate-steps tests passed"
