#!/usr/bin/env bash
# Tests for scripts/lint-seed-treatments.sh [root] (Req 7.36, 7.37): each
# record of past events that records-and-fixtures.yaml names declares what a
# seed, the tree a new catalogue starts from, does with it.
#
# The shape held here:
#   - The LIST is the entries under the key 'leave' of
#     <root>/records-and-fixtures.yaml. An entry's 'kind' is 'record' (a
#     record of past events) or 'fixture' (a test's own fixture).
#   - A record carries 'seed', one of the three words keep, start-empty and
#     leave-out. A fixture carries no 'seed': a seed keeps every fixture.
#   - A list whose every record carries one of the three words and whose
#     fixtures carry none passes (exit 0) and is counted in one line:
#       'lint-seed-treatments: <n> records of past events in
#       records-and-fixtures.yaml, each with its treatment in a seed (<n>
#       keep, <n> start-empty, <n> leave-out); <n> fixture kind, kept as
#       written (Req 7.36)'
#     The numbers are the list's own counts, and two fixtures read '2 fixture
#     kinds'.
#   - A record without 'seed' fails by its path (exit 1, Req 7.37):
#       '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#       a record of past events with no treatment in a seed: seed is one of
#       keep, start-empty, leave-out (Req 7.37)'
#     No other record is named, and the passing line is not printed.
#
# Every fixture is a sandbox root; the real list is not read here.
# shellcheck disable=SC2015  # 'test && pass || fail': pass never fails, so the idiom is exact here
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-seed-treatments.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do grep -qF -- "$n" <<<"$out" || { fail "$name" "missing '$n'" "$out"; return; }; done
  pass "$name"; }
lacks() { # name, output, text that must not be in it
  grep -qF -- "$3" <<<"$2" && fail "$1" "unexpected '$3'" "$2" || pass "$1"; }

# A list in a sandbox root that passes: three records, one of each treatment,
# and one fixture.
fresh() {
  SB=$(mktemp -d); R="$SB/repo"
  mkdir -p "$R"
  cat > "$R/records-and-fixtures.yaml" <<'EOF'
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
}
list() { echo "$R/records-and-fixtures.yaml"; }
# swap <old> <new>: replace one literal text in the sandbox list (python, so no sed quoting)
swap() { python3 - "$(list)" "$1" "$2" <<'PY'
import sys
p, old, new = sys.argv[1:]
s = open(p).read()
assert s.count(old) == 1, f"fixture text {old!r} found {s.count(old)} times"
open(p, "w").write(s.replace(old, new))
PY
}
run() { OUT=$(timeout 30 "$LINT" "$R" </dev/null 2>&1); RC=$?; }
GOOD='lint-seed-treatments: 3 records of past events in records-and-fixtures.yaml, each with its treatment in a seed (1 keep, 1 start-empty, 1 leave-out); 1 fixture kind, kept as written (Req 7.36)'

# 1: a list whose every record carries one of the three words and whose fixtures carry none passes, and is counted
fresh; run
expect "a list whose every record carries one of the three words and whose fixtures carry none passes" 0 "$RC" "$OUT" "$GOOD"
grep -qxF -- "$GOOD" <<<"$OUT" \
  && pass "the count of the good list stands on a line of its own" \
  || fail "the count of the good list stands on a line of its own" "no line reads exactly '$GOOD'" "$OUT"
lacks "a good list refuses nothing" "$OUT" "::error::"
fresh
cat >> "$(list)" <<'EOF'
  - path: .specs/
    kind: record
    seed: keep
    reason: the specification with its dated amendments
  - path: scripts/testdata/
    kind: fixture
    reason: recorded inputs of those suites
EOF
run
expect "one more keep record and one more fixture are counted, not a fixed text" 0 "$RC" "$OUT" \
  "4 records of past events" "(2 keep, 1 start-empty, 1 leave-out)" "2 fixture kinds"

# 2: a record without a treatment fails naming that record, and the list is not called good
fresh; swap $'docs/decisions/\n    kind: record\n    seed: keep\n' $'docs/decisions/\n    kind: record\n'
run
expect "a record without a treatment fails by its path" 1 "$RC" "$OUT" \
  "::error file=records-and-fixtures.yaml::lint-seed-treatments: docs/decisions/: a record of past events with no treatment in a seed: seed is one of keep, start-empty, leave-out (Req 7.37)"
lacks "a list with a record in fault is not called good" "$OUT" "each with its treatment in a seed"
lacks "a record without a treatment: triage/LOG.md is not named" "$OUT" "triage/LOG.md"
lacks "a record without a treatment: docs/archive/ is not named" "$OUT" "docs/archive/"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-seed-treatments tests passed"
