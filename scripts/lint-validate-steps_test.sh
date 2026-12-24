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

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-validate-steps tests passed"
