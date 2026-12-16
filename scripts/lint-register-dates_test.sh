#!/usr/bin/env bash
# Tests for scripts/lint-register-dates.sh [root] (owner's decision of
# 2026-12-05, option 3; Req 9.14): the 'Review by' dates of the manual
# controls register are read, so a passed date fails instead of going
# unnoticed (M5 passed 2026-10-22 and M6 passed 2026-11-21 that way).
#
# The shape held here:
#   - The REGISTER is the table under '## Manual controls (Req 9.14)' in
#     docs/CONVENTIONS.md, read as text; its rows are the table lines after
#     the header and the separator line. A row's id is its first cell, and
#     its review-by cell is the cell of the column headed 'Review by'.
#   - A review-by cell starts with one of:
#       a plain YYYY-MM-DD date, followed by ':' and text or by nothing;
#       'none';
#       'per ' (e.g. 'per entry', 'per alert').
#     Anything else fails by row id: '<id>: review-by cell does not start
#     with a date, none or per'.
#   - A date is compared with today through scripts/days.py (DHC_TODAY is
#     the seam, so every case here fixes today at 2026-12-05):
#       a date before today fails by row id, '<id>: review-by <date> passed
#       <n> days ago (Req 9.14)', exit 1;
#       today itself is not passed;
#       a date within the warning window prints '::warning::' naming the row
#       and the days left, exit 0. The window is catalogue-policy.yaml's
#       triage.expiry_warning (read through scripts/triage-policy.sh), not a
#       second number;
#       a later date passes silently.
#   - A CONVENTIONS.md without the section, or a table without the 'Review
#     by' column, fails by name (exit 1).
#   - Exit 2 on usage: more than one argument, or a root without
#     docs/CONVENTIONS.md. With no argument the root is the script's parent.
#   - Exit 2, naming the hole, when today or the warning window cannot be
#     read: a malformed DHC_TODAY (2027-3-5) or a catalogue-policy.yaml
#     without triage.expiry_warning. Exit 2 lets the rescan step report 'not
#     evaluated' instead of an error row; python's sys.exit(message) is 1.
#
# Every fixture is a sandbox root; the real register is not read here.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-register-dates.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do grep -qF -- "$n" <<<"$out" || { fail "$name" "missing '$n'" "$out"; return; }; done
  pass "$name"; }
lacks() { # name, output, text that must not be in it
  grep -qF -- "$3" <<<"$2" && fail "$1" "unexpected '$3'" "$2" || pass "$1"; }
BADCELL='review-by cell does not start with a date, none or per'
export DHC_TODAY=2026-12-05

# A register in a sandbox repository whose every review-by cell passes
# silently on 2026-12-05, and the policy file the warning window comes from.
fresh() {
  SB=$(mktemp -d); R="$SB/repo"
  mkdir -p "$R/docs" "$R/scripts"
  cat > "$R/catalogue-policy.yaml" <<'EOF'
triage:
  aperture: [CRITICAL, HIGH]
  ceilings: {CRITICAL: 30d, HIGH: 90d}
  kev_ceiling: 14d
  expiry_warning: 14d
  kev_feed: https://example.invalid/kev.json
EOF
  cat > "$R/docs/CONVENTIONS.md" <<'DOC'
# Conventions

## Pull requests (Req 7)

- One logical change per PR. Held at review.

## Manual controls (Req 9.14)

Every step a human takes in operating this catalogue, in one place.

| Id | Step | Class | Reason | Fork switch | Review by |
|---|---|---|---|---|---|
| M1 | Complete a tool-pin bump | deliberate | A checksum that updates itself verifies nothing | A verifier | none |
| M3 | Decide a finding | deliberate | Judgement is the human's | none | per entry: the exception's `expired_at` |
| M5 | Keep cosign on the v2 line | deliberate | cosign v3 writes another bundle layout | The pinned version | 2027-01-20: re-measure with kyverno 1.19.0 |
| M6 | Re-verify the DHI redistribution memo | deliberate | Docker revises the cited pages often | A fork replaces the memo | 2027-03-04 |
| M25 | Dismiss a Dependabot alert | deliberate | The repository's own dependencies have no VEX lane | none | per alert |

## Status (Req 9)

A paragraph after the register.
DOC
}
doc() { echo "$R/docs/CONVENTIONS.md"; }
# swap <old> <new>: replace one literal text in the fixture (python, so no sed quoting)
swap() { python3 - "$(doc)" "$1" "$2" <<'PY'
import sys
p, old, new = sys.argv[1:]
s = open(p).read()
assert s.count(old) == 1, f"fixture text {old!r} found {s.count(old)} times"
open(p, "w").write(s.replace(old, new))
PY
}
run() { OUT=$(timeout 30 "$LINT" "$R" </dev/null 2>&1); RC=$?; }
M5CELL='2027-01-20: re-measure with kyverno 1.19.0'
M6CELL='| 2027-03-04 |'

# 1: a register of later dates, none and per passes silently
fresh; run
expect "a register of later dates, none and per passes" 0 "$RC" "$OUT"
lacks "a register of later dates, none and per warns of nothing" "$OUT" "::warning::"
lacks "a register of later dates, none and per refuses nothing" "$OUT" "::error"

# 2: a date with text after its colon passes like a bare one
fresh; swap "$M6CELL" '| 2027-03-04: re-verify the memo |'
run
expect "'2027-03-04: re-verify the memo' passes" 0 "$RC" "$OUT"
lacks "'2027-03-04: re-verify the memo' warns of nothing" "$OUT" "::warning::"

# 3: a passed date fails by row id with the days since (M5's real miss)
fresh; swap "$M5CELL" '2026-10-22: re-measure'
run
expect "a review-by 44 days past fails by row id" 1 "$RC" "$OUT" \
  "M5: review-by 2026-10-22 passed 44 days ago (Req 9.14)"
fresh; swap "$M6CELL" '| 2026-11-21 |'
run
expect "a bare passed date fails the same way (M6's real miss)" 1 "$RC" "$OUT" \
  "M6: review-by 2026-11-21 passed 14 days ago (Req 9.14)"

# 4: yesterday has passed, today has not
fresh; swap "$M6CELL" '| 2026-12-04 |'
run
expect "yesterday's review-by fails" 1 "$RC" "$OUT" "M6: review-by 2026-12-04 passed 1 day"
fresh; swap "$M6CELL" '| 2026-12-05 |'
run
expect "today's review-by is not passed" 0 "$RC" "$OUT"
lacks "today's review-by is not reported as passed" "$OUT" "passed"

# 5: a date within the warning window warns, naming the row and the days left
fresh; swap "$M6CELL" '| 2026-12-12 |'
run
expect "a review-by 7 days out warns and passes" 0 "$RC" "$OUT" "::warning::" "M6" "7 days"
grep -F '::warning::' <<<"$OUT" | grep -qF 'M6' && grep -F '::warning::' <<<"$OUT" | grep -qF '7 days' \
  && pass "the warning line itself names the row and the days left" \
  || fail "the warning line itself names the row and the days left" "$OUT"
grep -F '::warning::' <<<"$OUT" | grep -qE 'M1|M3|M5|M25' \
  && fail "only the row in the window warns" "$OUT" || pass "only the row in the window warns"

# 6: the window is the policy's expiry_warning, not a constant
fresh; swap "$M6CELL" '| 2026-12-12 |'
sed -i 's/expiry_warning: 14d/expiry_warning: 3d/' "$R/catalogue-policy.yaml"
run
expect "a review-by 7 days out passes under a 3-day window" 0 "$RC" "$OUT"
lacks "a review-by 7 days out does not warn under a 3-day window" "$OUT" "::warning::"
fresh; swap "$M5CELL" '2027-01-04: re-measure'
sed -i 's/expiry_warning: 14d/expiry_warning: 40d/' "$R/catalogue-policy.yaml"
run
expect "a review-by 30 days out warns under a 40-day window" 0 "$RC" "$OUT" "::warning::" "M5" "30 days"

# 7: a cell that starts with neither a date, none nor per fails by row id
bad_cell() { # name, the M6 cell's new text
  fresh; swap "$M6CELL" "| $2 |"; run
  expect "$1" 1 "$RC" "$OUT" "M6: $BADCELL"; }
bad_cell "a name before the date fails (the real M13's shape)" 'valkey: 2026-12-24 (re-decided 2026-11-23)'
bad_cell "a word fails" 'soon'
bad_cell "an empty cell fails" ''
bad_cell "a date without its leading zero fails" '2027-3-04'
bad_cell "a day the calendar does not have fails" '2027-02-30'
bad_cell "a date followed by text without a colon fails" '2027-03-04 re-verify the memo'
bad_cell "'per' glued to a word fails" 'perhaps in March'
bad_cell "'None' with a capital fails" 'None'

# 8: every bad row is named, not only the first
fresh; swap "$M5CELL" '2026-10-22: re-measure'; swap "$M6CELL" '| soon |'
run
expect "a passed date and a bad cell are both named" 1 "$RC" "$OUT" \
  "M5: review-by 2026-10-22 passed 44 days ago (Req 9.14)" "M6: $BADCELL"

# 9: a missing register or column fails by name
fresh; swap '## Manual controls (Req 9.14)' '## Manual steps'
run
expect "a CONVENTIONS.md without the register fails by name" 1 "$RC" "$OUT" "Manual controls (Req 9.14)"
fresh; swap '| Id | Step | Class | Reason | Fork switch | Review by |' '| Id | Step | Class | Reason | Fork switch | Revisit |'
run
expect "a register without the 'Review by' column fails by name" 1 "$RC" "$OUT" "Review by"

# 10: with no argument the root is the script's parent
fresh; cp "$LINT" "$HERE/days.py" "$HERE/triage-policy.sh" "$R/scripts/"
OUT=$(cd "$SB" && timeout 30 "$R/scripts/lint-register-dates.sh" </dev/null 2>&1); RC=$?
expect "no argument reads the script's own repository" 0 "$RC" "$OUT"
swap "$M5CELL" '2026-10-22: re-measure'
OUT=$(cd "$SB" && timeout 30 "$R/scripts/lint-register-dates.sh" </dev/null 2>&1); RC=$?
expect "no argument reads the script's own repository, and refuses in it" 1 "$RC" "$OUT" \
  "M5: review-by 2026-10-22 passed 44 days ago (Req 9.14)"

# 11: usage errors exit 2
fresh
OUT=$(timeout 30 "$LINT" "$R" "$R" </dev/null 2>&1); RC=$?
expect "two arguments are a usage error" 2 "$RC" "$OUT"
rm "$(doc)"
OUT=$(timeout 30 "$LINT" "$R" </dev/null 2>&1); RC=$?
expect "a root without docs/CONVENTIONS.md is a usage error" 2 "$RC" "$OUT" "docs/CONVENTIONS.md"

# 12: today or the warning window that cannot be read exits 2, naming it
fresh
OUT=$(DHC_TODAY=2027-3-5 timeout 30 "$LINT" "$R" </dev/null 2>&1); RC=$?
expect "a malformed DHC_TODAY exits 2 naming it" 2 "$RC" "$OUT" "DHC_TODAY '2027-3-5'"
fresh; sed -i '/expiry_warning:/d' "$R/catalogue-policy.yaml"
run
expect "a policy without expiry_warning exits 2 naming it" 2 "$RC" "$OUT" "expiry_warning is missing"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-register-dates tests passed"
