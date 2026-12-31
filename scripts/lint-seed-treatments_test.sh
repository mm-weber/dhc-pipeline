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
#   - A record whose 'seed' is none of the three words fails by its path and
#     that word (exit 1, Req 7.37):
#       '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#       seed '<word>' is none of keep, start-empty, leave-out (Req 7.37)'
#     A value that is no word at all, a list for one, fails the same way,
#     however it is written between the quotes. 'seed:' with nothing behind
#     it is a record without 'seed' and never the word None. No other record
#     is named, and the passing line is not printed.
#   - A fixture that carries 'seed' fails by its path, whatever the word
#     (exit 1, Req 7.36):
#       '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#       a fixture with a treatment in a seed: a seed keeps every fixture, so
#       seed stands under a record alone (Req 7.36)'
#     No record is named, and the passing line is not printed. 'seed:' with
#     nothing behind it is a fixture without a treatment, and passes.
#   - An entry whose 'kind' is not written, 'kind:' with nothing behind it
#     too, fails by its path (exit 1, Req 7.37):
#       '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#       kind is not written: an entry says under kind whether it is a record
#       or a fixture (Req 7.37)'
#     and a 'kind' that is neither word fails by its path and that word:
#       '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#       kind '<word>' is neither record nor fixture (Req 7.37)'
#     Such an entry is refused once: its 'seed' is not judged on top. The
#     passing line is not printed.
#   - An entry with no 'path' as text fails by its place in the list, counted
#     from 1 as scripts/rename-catalogue.sh counts (exit 1, Req 7.37):
#       '::error file=records-and-fixtures.yaml::lint-seed-treatments: entry
#       <n> under leave has no path as text, so it names no file (Req 7.37)'
#     That is an entry without 'path', 'path:' with nothing behind it, and an
#     entry that is no mapping, a bare text for one. It is refused once, with
#     no None and no traceback, and the passing line is not printed.
#   - Every entry in fault is named in one run, in the order of the list.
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
line() { # name, output, text that must stand on a line of its own (an annotation starts at the first column)
  grep -qxF -- "$3" <<<"$2" && pass "$1" || fail "$1" "no line reads exactly '$3'" "$2"; }
begins() { # name, output, how a line must begin, text that same line must hold
  local l; while IFS= read -r l; do
    [[ $l == "$3"* && $l == *"$4"* ]] && { pass "$1"; return; }
  done <<<"$2"
  fail "$1" "no line begins '$3' and holds '$4'" "$2"; }
refusals() { # name, output, then every line of it that starts with '::error', in the order they must stand
  local name="$1" out="$2"; shift 2
  [ "$(grep '^::error' <<<"$out")" = "$(printf '%s\n' "$@")" ] && pass "$name" \
    || fail "$name" "wanted these lines that start with ::error, all of them and in this order:" "$@" "the output:" "$out"; }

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
# How a refusal begins, and what it says after the entry's path.
ERR='::error file=records-and-fixtures.yaml::lint-seed-treatments:'
NOSEED='a record of past events with no treatment in a seed: seed is one of keep, start-empty, leave-out (Req 7.37)'
NOWORD='is none of keep, start-empty, leave-out (Req 7.37)'
FIXSEED='a fixture with a treatment in a seed: a seed keeps every fixture, so seed stands under a record alone (Req 7.36)'
NOKIND='kind is not written: an entry says under kind whether it is a record or a fixture (Req 7.37)'
# What a refusal says after 'entry <n>' of an entry that has no path to be named by.
NOPATH='under leave has no path as text, so it names no file (Req 7.37)'

# 1: a list whose every record carries one of the three words and whose fixtures carry none passes, and is counted
fresh; run
expect "a list whose every record carries one of the three words and whose fixtures carry none passes" 0 "$RC" "$OUT" "$GOOD"
line "the count of the good list stands on a line of its own" "$OUT" "$GOOD"
lacks "a good list refuses nothing" "$OUT" "::error"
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
expect "a record without a treatment fails by its path" 1 "$RC" "$OUT" "$ERR docs/decisions/: $NOSEED"
line "the refusal of a record without a treatment stands on a line of its own" "$OUT" "$ERR docs/decisions/: $NOSEED"
lacks "a list with a record in fault is not called good" "$OUT" "each with its treatment in a seed"
lacks "a record without a treatment: triage/LOG.md is not named" "$OUT" "triage/LOG.md"
lacks "a record without a treatment: docs/archive/ is not named" "$OUT" "docs/archive/"

# 3: a treatment that is none of the three words fails naming that record and that word
fresh; swap 'seed: keep' 'seed: reset'
run
expect "a treatment that is none of the three words fails by its path and that word" 1 "$RC" "$OUT" \
  "$ERR docs/decisions/: seed 'reset' $NOWORD"
line "the refusal of an unknown word stands on a line of its own" "$OUT" "$ERR docs/decisions/: seed 'reset' $NOWORD"
lacks "a list with an unknown word is not called good" "$OUT" "each with its treatment in a seed"
lacks "an unknown word: triage/LOG.md is not named" "$OUT" "triage/LOG.md"
fresh; swap 'seed: keep' 'seed:'
run
expect "'seed:' with nothing behind it is a record with no treatment" 1 "$RC" "$OUT" "$ERR docs/decisions/: $NOSEED"
lacks "'seed:' with nothing behind it is not reported as the word None" "$OUT" "seed 'None'"
fresh; swap 'seed: keep' 'seed: [keep]'
run
expect "a list in place of a word fails" 1 "$RC" "$OUT"
begins "a list in place of a word fails by its path as none of the three words" "$OUT" \
  "$ERR docs/decisions/: seed " "$NOWORD"

# 4: a fixture that carries a treatment fails naming that fixture, whatever the word
fresh; swap $'    kind: fixture\n' $'    kind: fixture\n    seed: keep\n'
run
expect "a fixture with a treatment fails by its path" 1 "$RC" "$OUT" "$ERR scripts/*_test.sh: $FIXSEED"
line "the refusal of a fixture with a treatment stands on a line of its own" "$OUT" "$ERR scripts/*_test.sh: $FIXSEED"
lacks "a list with a fixture in fault is not called good" "$OUT" "each with its treatment in a seed"
lacks "a fixture with a treatment: docs/decisions/ is not named" "$OUT" "docs/decisions/"
lacks "a fixture with a treatment: triage/LOG.md is not named" "$OUT" "triage/LOG.md"
fresh; swap $'    kind: fixture\n' $'    kind: fixture\n    seed: leave-out\n'
run
expect "a fixture with another of the three words fails the same way" 1 "$RC" "$OUT" "$ERR scripts/*_test.sh: $FIXSEED"

# 5: an entry whose kind is not written, or is neither word, fails naming that entry
fresh; swap $'docs/decisions/\n    kind: record\n' $'docs/decisions/\n'
run
expect "an entry without a kind fails by its path" 1 "$RC" "$OUT" "$ERR docs/decisions/: $NOKIND"
line "the refusal of an entry without a kind stands on a line of its own" "$OUT" "$ERR docs/decisions/: $NOKIND"
refusals "an entry without a kind is refused once, its seed is not judged on top" "$OUT" "$ERR docs/decisions/: $NOKIND"
lacks "a list with an entry of no kind is not called good" "$OUT" "each with its treatment in a seed"
fresh; swap $'docs/decisions/\n    kind: record\n' $'docs/decisions/\n    kind: note\n'
run
expect "a kind that is neither word fails by its path and that word" 1 "$RC" "$OUT" \
  "$ERR docs/decisions/: kind 'note' is neither record nor fixture (Req 7.37)"
line "the refusal of an unknown kind stands on a line of its own" "$OUT" \
  "$ERR docs/decisions/: kind 'note' is neither record nor fixture (Req 7.37)"
fresh; swap $'docs/decisions/\n    kind: record\n' $'docs/decisions/\n    kind:\n'
run
expect "'kind:' with nothing behind it reads as not written" 1 "$RC" "$OUT" "$ERR docs/decisions/: $NOKIND"
lacks "'kind:' with nothing behind it is not reported as the word None" "$OUT" "kind 'None'"

# Pinned after it was built: a fixture whose 'seed:' has nothing behind it carries no treatment and passes
fresh; swap $'    kind: fixture\n' $'    kind: fixture\n    seed:\n'
run
expect "a fixture with 'seed:' and nothing behind it passes and is counted" 0 "$RC" "$OUT" "$GOOD"

# Pinned after it was built: every entry in fault is named in one run, in the order of the list
fresh
swap 'seed: start-empty' 'seed: reset'
swap $'docs/decisions/\n    kind: record\n    seed: keep\n' $'docs/decisions/\n    kind: record\n'
swap $'    kind: fixture\n' $'    kind: fixture\n    seed: keep\n'
run
expect "three entries in fault are all named in one run" 1 "$RC" "$OUT" \
  "$ERR triage/LOG.md: seed 'reset' $NOWORD" "$ERR docs/decisions/: $NOSEED" "$ERR scripts/*_test.sh: $FIXSEED"
refusals "three entries in fault are named in the order of the list" "$OUT" \
  "$ERR triage/LOG.md: seed 'reset' $NOWORD" "$ERR docs/decisions/: $NOSEED" "$ERR scripts/*_test.sh: $FIXSEED"

# 6: an entry with no path as text fails naming its place in the list, counted from 1
fresh; swap $'  - path: docs/decisions/\n    kind: record\n' $'  - kind: record\n'
run
expect "an entry without a path fails by its place in the list" 1 "$RC" "$OUT" "$ERR entry 2 $NOPATH"
line "the refusal of an entry without a path stands on a line of its own" "$OUT" "$ERR entry 2 $NOPATH"
refusals "an entry without a path is refused once" "$OUT" "$ERR entry 2 $NOPATH"
lacks "a list with an entry of no path is not called good" "$OUT" "each with its treatment in a seed"
lacks "an entry without a path is not named None" "$OUT" "None"
fresh; swap $'  - path: docs/decisions/\n' $'  - path:\n'
run
expect "'path:' with nothing behind it reads as no path" 1 "$RC" "$OUT" "$ERR entry 2 $NOPATH"
fresh; swap $'  - path: docs/decisions/\n    kind: record\n    seed: keep\n    reason: decision records, each written on its day\n' $'  - docs/decisions/\n'
run
expect "an entry that is a bare text reads as no path" 1 "$RC" "$OUT" "$ERR entry 2 $NOPATH"
lacks "an entry that is a bare text ends in no traceback" "$OUT" "Traceback"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-seed-treatments tests passed"
