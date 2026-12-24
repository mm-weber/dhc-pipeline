#!/usr/bin/env bash
# Tests for scripts/lint-validate-steps.sh: in the job 'conventions' of the
# validate workflow, every step after the checkout step runs after an earlier
# step failed, provided the checkout worked. The checkout step
# (uses: actions/checkout@...) carries 'id: checkout', and every later step
# carries an if: that is exactly
#   ${{ !cancelled() && steps.checkout.outcome == 'success' }}
# or that text with ' && (<further condition>)' before the closing braces. A
# step without it is named in an ::error line with what it needs.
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
IF_GOOD="\${{ !cancelled() && steps.checkout.outcome == 'success' }}"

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
wf '      - name: lint one' "        if: \${{ !cancelled() && steps.checkout.outcome == 'success' && (github.event_name == 'push') }}" '        run: true'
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
wf '      - name: lint one' "        if: \${{ !cancelled() || steps.checkout.outcome == 'success' }}" '        run: true' \
   '      - name: lint two' "        if: \${{ !cancelled() && steps.checkout.outcome == 'success' || (github.event_name == 'push') }}" '        run: true'
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "a condition with || in place of && is refused" 1 "$rc" "$out" "step 'lint one'" "step 'lint two'" "2 violation(s)"

# 5: the boundary itself: a checkout without the id every condition reads, no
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

out=$("$LINT" "$HERE/../.github/workflows/validate.yml" 2>&1); rc=$?
expect "the repo's validate.yml passes the lint" 0 "$rc" "$out"

# 6: a missing or unparseable file is a refusal by name
out=$("$LINT" "$SB/nope.yml" 2>&1); rc=$?
expect "a missing workflow is refused" 1 "$rc" "$out" "nope.yml does not exist"
fresh; printf 'jobs:\n  conventions: [\n' > "$SB/validate.yml"
out=$("$LINT" "$SB/validate.yml" 2>&1); rc=$?
expect "an unparseable workflow is refused" 1 "$rc" "$out" "not parseable YAML"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-validate-steps tests passed"
