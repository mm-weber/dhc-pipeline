#!/usr/bin/env bash
# Tests for scripts/lint-time.sh (the repository's time rule, spike of
# 2026-12-01): the lint reads scripts/*.sh, scripts/*.py (test suites too) and
# .github/workflows/*.yml of a root as text and fails naming file, line and
# rule for each violation:
#   T1 every call of the date command carries -u;
#   T2 Python never reads a naive clock (now() with empty parentheses,
#      utcnow, today);
#   T3 only scripts/days.py defines a day reader (as_date, as_day);
#   T4 no script takes the newest of timestamps as text (max applied to a
#      name ending in 'stamps' on the same line).
# The lint checks the test suites as well, this file included, so no fixture
# line below is spelled out whole where it would break a rule: the pieces in
# the variables after the helpers are joined when the fixture is written.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-time.sh"
REAL="$HERE/.."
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
absent() { # name, output, needle: the output does not name that violation
  if grep -qF -- "$3" <<<"$2"; then fail "$1" "unexpected '$3'" "$2"; else pass "$1"; fi
}
fresh() { SB=$(mktemp -d); mkdir -p "$SB/scripts" "$SB/.github/workflows"; }
put() { # path under $SB, then the file's lines: line n of the file is argument n+1
  local path="$1"; shift
  printf '%s\n' "$@" > "$SB/$path"
}
at() { # path, line, rule: the needle of one violation. The path is given from
  # the root; a lint that prints the root in front of it matches as well
  printf '%s,line=%s::lint-time: %s' "$1" "$2" "$3"
}
# The pieces of the failing fixtures (see the header).
D='date'                 # the command, called without its flag in a fixture
PY='datetime.datetime.'  # the class whose clock readers T2 refuses
DAY='datetime.date.'
DEF='def as_'            # the head of a day reader's definition (T3)
MAX='max'                # the call T4 refuses on a name ending in 'stamps'

# 1: T1, every call of the date command carries -u: calls with -u at each
#    command position pass, as does the word in a string, a comment or a YAML
#    name; a call without -u at each position fails naming file, line and
#    rule, in a script, a test suite and a workflow
fresh
put scripts/good.sh '#!/usr/bin/env bash' \
  '# the review-by date of an entry is a calendar day' \
  'now=$(date -u +%Y-%m-%dT%H:%M:%SZ)' \
  'date -u +%F' \
  'echo "review-by date" | date -u +%s' \
  'true && date -u; date -u' \
  'if true; then date -u; fi' \
  'echo "the date of the decision"'
put scripts/good_test.sh '#!/usr/bin/env bash' 'stamp=$(date -u -d "2026-12-01" +%s)'
put .github/workflows/good.yml 'name: good' 'on: push' 'jobs:' '  j:' '    runs-on: ubuntu-latest' '    steps:' \
  '      - name: the date of the run' '        run: |' '          echo "built=$(date -u +%FT%TZ)" >> "$GITHUB_OUTPUT"'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T1: every call of the command with -u, the word in strings, comments and names: exit 0 with a summary" 0 "$rc" "$out" "lint-time: "
fresh
put scripts/bad.sh '#!/usr/bin/env bash' \
  "now=\$($D +%Y-%m-%dT%H:%M:%SZ)" \
  "$D +%F" \
  "echo x | $D +%s" \
  "true && $D" \
  "true; $D +%s" \
  "if true; then $D; fi" \
  'ok=$(date -u +%F)'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T1: the call without -u inside \$( ) fails naming file, line and rule" 1 "$rc" "$out" "::error file=" "$(at scripts/bad.sh 2 T1)"
expect "T1: the call without -u at line start fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 3 T1)"
expect "T1: the call without -u after a pipe fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 4 T1)"
expect "T1: the call without -u after '&&' fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 5 T1)"
expect "T1: the call without -u after ';' fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 6 T1)"
expect "T1: the call without -u after 'then' fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 7 T1)"
absent "T1: the call with -u beside the bad ones is not named" "$out" "$(at scripts/bad.sh 8 T1)"
fresh
put scripts/some_test.sh '#!/usr/bin/env bash' "stamp=\$($D +%s)"
put .github/workflows/bad.yml 'name: bad' 'on: push' 'jobs:' '  j:' '    runs-on: ubuntu-latest' '    steps:' \
  '      - run: |' "          echo \"built=\$($D +%FT%TZ)\" >> \"\$GITHUB_OUTPUT\""
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T1: a test suite is checked too" 1 "$rc" "$out" "$(at scripts/some_test.sh 2 T1)"
expect "T1: a workflow is checked too" 1 "$rc" "$out" "$(at .github/workflows/bad.yml 8 T1)"

# 2: T2, Python never reads a naive clock: now() with a time zone passes, in a
#    .py file and in the Python of a shell script; now() with empty
#    parentheses, utcnow, datetime's today and date's today each fail naming
#    file, line and rule
fresh
put scripts/good.py 'import datetime' \
  'a = datetime.datetime.now(datetime.timezone.utc)' \
  'b = datetime.datetime.now(tz=datetime.timezone.utc)'
put scripts/good.sh '#!/usr/bin/env bash' "python3 - <<'PY'" 'import datetime' \
  'print(datetime.datetime.now(datetime.timezone.utc).date())' 'PY'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T2: now() given a time zone, in a .py file and in a script's Python: exit 0" 0 "$rc" "$out"
fresh
put scripts/bad.py 'import datetime' \
  "a = ${PY}now()" \
  "b = ${PY}utcnow()" \
  "c = ${PY}today()" \
  "d = ${DAY}today()" \
  'e = datetime.datetime.now(datetime.timezone.utc)'
put scripts/bad.sh '#!/usr/bin/env bash' "python3 - <<'PY'" 'import datetime' "print(${DAY}today())" 'PY'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T2: now() with empty parentheses fails naming file, line and rule" 1 "$rc" "$out" "::error file=" "$(at scripts/bad.py 2 T2)"
expect "T2: utcnow fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.py 3 T2)"
expect "T2: datetime's today fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.py 4 T2)"
expect "T2: date's today fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.py 5 T2)"
expect "T2: the Python of a shell script is checked too" 1 "$rc" "$out" "$(at scripts/bad.sh 4 T2)"
absent "T2: the now() with a time zone beside the bad ones is not named" "$out" "$(at scripts/bad.py 6 T2)"

# 3: T3, only scripts/days.py defines a day reader: the definition in
#    scripts/days.py passes, as does a script that only calls the reader; a
#    definition of as_date or as_day anywhere else fails naming file, line and
#    rule
fresh
put scripts/days.py 'import datetime' "${DEF}day(value):" '    return value'
put scripts/good.sh '#!/usr/bin/env bash' "python3 - <<'PY'" 'import days' 'print(days.as_day("2026-12-01"))' 'PY'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T3: the one day reader in scripts/days.py, called elsewhere: exit 0" 0 "$rc" "$out"
fresh
put scripts/days.py 'import datetime' "${DEF}day(value):" '    return value'
put scripts/bad.sh '#!/usr/bin/env bash' "python3 - <<'PY'" 'import datetime' "${DEF}date(v):" '    return v' 'PY'
put scripts/other.py 'import datetime' '' "${DEF}day(value):" '    return value'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T3: a script's own copy of as_date fails naming file, line and rule" 1 "$rc" "$out" "::error file=" "$(at scripts/bad.sh 4 T3)"
expect "T3: a second as_day outside scripts/days.py fails naming its line" 1 "$rc" "$out" "$(at scripts/other.py 3 T3)"
absent "T3: scripts/days.py itself is not named" "$out" "scripts/days.py,line="

# 4: T4, no script takes the newest of timestamps as text: max over another
#    name passes, as does a name ending in 'stamps' with no max on its line;
#    max applied to a name ending in 'stamps' fails naming file, line and rule
fresh
put scripts/good.sh '#!/usr/bin/env bash' "python3 - <<'PY'" \
  'stamps = sorted(found)' \
  'instants = [parse(s) for s in found]' \
  'newest = max(instants)' 'PY'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T4: max over parsed instants, a name ending in 'stamps' without max: exit 0" 0 "$rc" "$out"
fresh
put scripts/bad.sh '#!/usr/bin/env bash' "python3 - <<'PY'" \
  "newest = written(${MAX}(stamps) if stamps else None)" 'PY'
put scripts/bad.py "newest = ${MAX}(timestamps)"
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T4: max over the name stamps, the shape the compiler had, fails naming file, line and rule" 1 "$rc" "$out" "::error file=" "$(at scripts/bad.sh 3 T4)"
expect "T4: max over a name ending in 'stamps' (timestamps) fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.py 1 T4)"

# 5: the real repository keeps the rule
out=$("$LINT" "$REAL" 2>&1); rc=$?
expect "the real repository passes" 0 "$rc" "$out" "lint-time: "

# 6: T1 finds the call in its common shapes and reads the flag as a flag
#    (review of the time rule, finding 4): a call without -u fails naming its
#    line as a workflow step written on one line, with an ISO flag that has an
#    attached value, with -u only inside its format string or only in a
#    trailing comment, after an environment assignment, after 'if' and after
#    'while', inside a subshell parenthesis, by absolute path and directly in
#    front of a pipe character; -u before or after other flags, --utc,
#    --universal and -u in a cluster of single-letter flags pass
fresh
put scripts/good.sh '#!/usr/bin/env bash' \
  'date -u -d "2026-12-01" +%s' \
  'date -d "2026-12-01" -u +%s' \
  'date -R -u' \
  'date --utc +%F' \
  'date --universal +%F' \
  'date -Ru' \
  'date -uR'
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T1: -u before or after other flags, --utc, --universal, -u in a cluster of flags: exit 0" 0 "$rc" "$out" "lint-time: "
fresh
put scripts/bad.sh '#!/usr/bin/env bash' \
  "$D -Iminutes" \
  "$D \"+%Y -u %m\"" \
  "$D +%F # -u is what this call lacks" \
  "now=\$(LC_ALL=C $D +%F)" \
  "if $D +%F >/dev/null; then :; fi" \
  "while $D +%s >/dev/null; do break; done" \
  "( $D +%F )" \
  "/bin/$D +%F" \
  "$D|cat" \
  'ok=$(date -u +%F)'
put .github/workflows/bad.yml 'name: bad' 'on: push' 'jobs:' '  j:' '    runs-on: ubuntu-latest' '    steps:' \
  "      - run: $D +%F"
out=$("$LINT" "$SB" 2>&1); rc=$?
expect "T1: a workflow step on one line ('- run: ' and the call without -u) fails naming its line" 1 "$rc" "$out" "$(at .github/workflows/bad.yml 7 T1)"
expect "T1: an ISO flag with an attached value (-Iminutes) is not -u: the call fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 2 T1)"
expect "T1: -u only inside the format string is not the flag: the call fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 3 T1)"
expect "T1: -u only in a trailing comment is not the flag: the call fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 4 T1)"
expect "T1: the call without -u after an environment assignment inside \$( ) fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 5 T1)"
expect "T1: the call without -u after 'if' fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 6 T1)"
expect "T1: the call without -u after 'while' fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 7 T1)"
expect "T1: the call without -u inside a subshell parenthesis fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 8 T1)"
expect "T1: the call without -u by absolute path fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 9 T1)"
expect "T1: the call without -u directly in front of a pipe character fails naming its line" 1 "$rc" "$out" "$(at scripts/bad.sh 10 T1)"
absent "T1: the call with -u beside those shapes is not named" "$out" "$(at scripts/bad.sh 11 T1)"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-time tests passed"
