#!/usr/bin/env bash
# Tests for scripts/lint-go-advisories.sh, the check of the hand-written Go
# advisories under triage/go-advisories/ (Req 6.69; FR-5, task 23.4).
# Contract: lint-go-advisories.sh [root] is thin glue around yamale with the
# schema <root>/triage/go-advisories.schema.yaml, plus what a schema cannot
# say. It checks every file <root>/triage/go-advisories/*.json, and root
# defaults to the repository the script sits in.
#   Exit 0: every entry holds. One all-green line that starts with
#     'lint-go-advisories: ' and says how many entries were checked. No
#     ::error line.
#   Exit 1: one line per fault, of the shape
#     ::error file=<relative path>::lint-go-advisories: <reason> (Req 6.69)
#   Exit 2: nothing could be judged (yamale not on PATH, no schema). One
#     ::error:: line names the cause.
#
# Every case builds its own sandbox root from scratch: a copy of THIS
# repository's triage/go-advisories.schema.yaml and a triage/go-advisories/
# of its own, and runs the script with that root. The suite carries no copy of
# the schema, so it cannot fall behind it. It does carry the good entry,
# openfga's x_DHC-2026-137181, because the repository's folder is no fixture:
# an entry leaves it once Go's database names the functions.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
LINT="$HERE/lint-go-advisories.sh"
FAILURES=0
SANDBOXES=()
trap 'rm -rf "${SANDBOXES[@]}"' EXIT
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output
  local name="$1" want="$2" rc="$3" out="$4"
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  pass "$name"
}

# fresh: a sandbox root holding a copy of this repository's schema and an empty
# triage/go-advisories/. With no schema to copy, the case fails under its own
# name and fresh returns 1, so the script is not run on a sandbox that tests
# nothing.
fresh() { # the case's name
  SB=$(mktemp -d); SANDBOXES+=("$SB")
  mkdir -p "$SB/triage/go-advisories"
  if ! cp "$REPO/triage/go-advisories.schema.yaml" "$SB/triage/" 2>/dev/null; then
    fail "$1" "this repository has no triage/go-advisories.schema.yaml to copy; the script was not run"
    return 1
  fi
}

# good_entry: openfga's entry, the good example of the brief: the seventeen
# functions fix 9b420733 changes, read at v1.18.3, the version grafana ships.
good_entry() {
  cat <<'JSON'
{
  "schema_version": "1.3.1",
  "id": "x_DHC-2026-137181",
  "modified": "2026-12-15T00:00:00Z",
  "published": "2026-12-15T00:00:00Z",
  "aliases": [
    "CVE-2026-137181",
    "GHSA-637h-v79h-mvqf"
  ],
  "summary": "OpenFGA: request timeouts can grant unauthorized access (the functions its fix changes)",
  "details": "Written by hand because Go's entry GO-2026-7047 names no function. The functions are the seventeen that fix 9b420733 changes, read in the source of v1.18.3.",
  "affected": [
    {
      "package": {
        "name": "github.com/openfga/openfga",
        "ecosystem": "Go"
      },
      "ranges": [
        {
          "type": "SEMVER",
          "events": [
            {
              "introduced": "1.10.3"
            },
            {
              "fixed": "1.23.0"
            }
          ]
        }
      ],
      "ecosystem_specific": {
        "imports": [
          {
            "path": "github.com/openfga/openfga/internal/check",
            "symbols": [
              "Resolver.executeStrategy"
            ]
          },
          {
            "path": "github.com/openfga/openfga/internal/graph",
            "symbols": [
              "CachedCheckResolver.ResolveCheck",
              "LocalChecker.profiledCheckHandler",
              "LocalChecker.recursiveFastPath",
              "LocalChecker.weight2",
              "fastPathDifference",
              "fastPathIntersection",
              "fastPathUnion",
              "intersection",
              "union"
            ]
          },
          {
            "path": "github.com/openfga/openfga/internal/iterator",
            "symbols": [
              "Stream.Drain",
              "Stream.Head",
              "Stream.Next",
              "Stream.SkipToTargetObject",
              "Stream.fetchSource",
              "channelIterator.Head",
              "channelIterator.Next"
            ]
          }
        ]
      },
      "database_specific": {
        "functions_read_at": "v1.18.3"
      }
    }
  ],
  "references": [
    {
      "type": "ADVISORY",
      "url": "https://github.com/advisories/GHSA-637h-v79h-mvqf"
    },
    {
      "type": "FIX",
      "url": "https://github.com/openfga/openfga/commit/9b420733fc2ef7607e3287405ebaad144c90775e"
    }
  ]
}
JSON
}

# fault: the good entry written into the sandbox with ONE line changed by a sed expression anchored
# to the line meant. An expression that stops matching would leave the good entry and a case that
# tests nothing, so unless exactly one line changed, the case fails under its own name and fault
# returns 1: the script is not run on it.
fault() { # the case's name, sed expression
  local name="$1" f="$SB/triage/go-advisories/x_DHC-2026-137181.json" d gone new
  good_entry | sed "$2" > "$f"
  d=$(diff <(good_entry) "$f"); gone=$(grep -c '^<' <<<"$d"); new=$(grep -c '^>' <<<"$d")
  [ "$gone" -eq 1 ] && [ "$new" -eq 1 ] && return 0
  fail "$name" "the fault did not go in: '$2' took $gone line(s) out of the good entry and put $new in, wanted exactly one line changed; the script was not run" "$(head -n 12 <<<"$d")"
  return 1
}

# jq_fault: the good entry turned into a faulty one by a jq filter and written into the sandbox under the given
# file name. A fault over many lines (an emptied list, a key taken out) is no one-line edit, so jq makes it.
# Unless jq succeeds and the result differs from the good entry, the case fails under its own name and
# jq_fault returns 1: the script is not run on it.
jq_fault() { # the case's name, jq filter, file name
  local f="$SB/triage/go-advisories/$3"
  if good_entry | jq "$2" > "$f" && ! cmp -s <(good_entry | jq -S .) <(jq -S . "$f"); then return 0; fi
  fail "$1" "the fault did not go in: jq '$2' failed or left the good entry as it was; the script was not run"
  return 1
}
# named: the shape of a refusal by name (Req 6.69): exit 1, no all-green line, exactly one ::error line per pair
# given, and for each pair one line that starts with the annotation of that file and key, through the colon behind
# the key's dotted path (so a longer path that only starts alike does not count), and ends with " (Req 6.69)".
# yamale's reason behind the path is not asserted. A file in no pair is named by no ::error line, as the count shows.
named() { # name, actual rc, output, pairs "<file name> <dotted path>"...
  local name="$1" rc="$2" out="$3" pair start lines line errors; shift 3
  errors=$(grep -c '^::error' <<<"$out")
  if grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where an entry is refused" "$out"; return; fi
  if [ "$errors" -ne $# ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted $#: one per fault" "$out"; return; fi
  for pair in "$@"; do
    start="::error file=triage/go-advisories/${pair%% *}::lint-go-advisories: ${pair#* }: "
    lines=0
    while IFS= read -r line; do [[ "$line" == "$start"*" (Req 6.69)" ]] && lines=$((lines + 1)); done <<<"$out"
    if [ "$lines" -ne 1 ]; then fail "$name" "exit=$rc; $lines lines start with '$start' and end with ' (Req 6.69)', wanted 1" "$out"; return; fi
  done
  expect "$name" 1 "$rc" "$out"
}

# 1: the good entry passes: exit 0, one all-green line that counts it, no ::error line.
# The count is read as the words "1 entry" with no digit right before them, so
# "11 entries" or "21 entry" does not pass for it.
name="the good entry passes: one all-green line saying 1 entry was checked, no ::error line"
if fresh "$name"; then
  good_entry > "$SB/triage/go-advisories/x_DHC-2026-137181.json"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  greens=$(grep -c '^lint-go-advisories: ' <<<"$out")
  green=$(grep '^lint-go-advisories: ' <<<"$out")
  one='(^|[^0-9])1 entry'
  if [ "$greens" -ne 1 ]; then fail "$name" "exit=$rc; $greens lines start with 'lint-go-advisories: ', wanted 1" "$out"
  elif ! [[ "$green" =~ $one ]]; then fail "$name" "exit=$rc; the all-green line does not say '1 entry' was checked" "$out"
  elif grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; a line starts with '::error' where the entry holds" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

# 2: a folder with no entry passes: exit 0, one all-green line that counts 0 entries, no ::error line.
# The folder is empty on every day Go's database names the functions of every advisory, and
# that day must not read as a fault. "0 entries" with no digit right before it, as in case 1.
name="a folder with no entry passes: one all-green line saying 0 entries were checked, no ::error line"
if fresh "$name"; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  greens=$(grep -c '^lint-go-advisories: ' <<<"$out")
  green=$(grep '^lint-go-advisories: ' <<<"$out")
  none='(^|[^0-9])0 entries'
  if [ "$greens" -ne 1 ]; then fail "$name" "exit=$rc; $greens lines start with 'lint-go-advisories: ', wanted 1" "$out"
  elif ! [[ "$green" =~ $none ]]; then fail "$name" "exit=$rc; the all-green line does not say '0 entries' were checked" "$out"
  elif grep -q '^::error' <<<"$out"; then fail "$name" "exit=$rc; a line starts with '::error' where the folder holds no entry" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

# 3: a key the schema does not name is refused by name (Req 6.69): "symbol" for "symbols" in the
# first import, a key govulncheck would pass over without a word, reading no function of that
# package. yamale names two violations, the key that is there as unexpected and the key that is
# not as missing, so exactly two annotations, each one line with yamale's dotted path and reason
# (one line per violation, or a script printing only the first would pass). None of yamale's own
# lines may stand alone in the output: a line of its own could start an annotation of its own.
# yamale is run here on the same sandbox to know its lines, so the suite does not copy its wording.
name="a key the schema does not name (symbol for symbols) is refused by name: two ::error lines, symbol unexpected and symbols missing, no all-green line"
if fresh "$name" && fault "$name" '/internal\/check",$/{n;s/"symbols":/"symbol":/;}'; then
  entry=triage/go-advisories/x_DHC-2026-137181.json
  want="::error file=$entry::lint-go-advisories: affected.0.ecosystem_specific.imports.0.symbol: Unexpected element (Req 6.69)"
  gone="::error file=$entry::lint-go-advisories: affected.0.ecosystem_specific.imports.0.symbols: Required field missing (Req 6.69)"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named=$(grep -cFx -- "$want" <<<"$out"); missing=$(grep -cFx -- "$gone" <<<"$out"); errors=$(grep -c '^::error' <<<"$out")
  own=$(yamale -s "$SB/triage/go-advisories.schema.yaml" "$SB/$entry" 2>&1)
  strays=$(grep -Fxf <(sed 's/^[[:space:]]*//; s/[[:space:]]*$//; /^$/d' <<<"$own") <(sed 's/^[[:space:]]*//; s/[[:space:]]*$//' <<<"$out"))
  if [ "$named" -ne 1 ]; then fail "$name" "exit=$rc; $named lines read '$want', wanted 1" "$out"
  elif [ "$missing" -ne 1 ]; then fail "$name" "exit=$rc; $missing lines read '$gone', wanted 1" "$out"
  elif [ "$errors" -ne 2 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 2: one per violation yamale names" "$out"
  elif grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where the entry is refused" "$out"
  elif [ -n "$strays" ]; then fail "$name" "exit=$rc; lines of yamale's own stand alone in the output:" "$strays"
  else expect "$name" 1 "$rc" "$out"; fi
fi

# 4: an entry that is not JSON at all is named (Req 6.69): a file holding only '{ "id": ', beside the
# good entry. yamale cannot read it and ends on a Python error with no violation line, so the script
# itself must say which file does not parse: one annotation naming that file, with a reason holding
# the word "parse", and none naming the good entry, which holds. No line of stdout or stderr starts
# with "Traceback": yamale's Python error is no message for the author of the entry.
name="an entry that does not parse is named in one ::error line, the good entry beside it is not, no all-green line"
if fresh "$name"; then
  good_entry > "$SB/triage/go-advisories/x_DHC-2026-137181.json"
  printf '{ "id": ' > "$SB/triage/go-advisories/x_DHC-2026-2.json"
  start="::error file=triage/go-advisories/x_DHC-2026-2.json::lint-go-advisories: "
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  parse=0
  while IFS= read -r line; do
    [[ "$line" == "$start"*[Pp]arse*" (Req 6.69)" ]] && parse=$((parse + 1))
  done <<<"$out"
  if grep '^::error' <<<"$out" | grep -qF 'x_DHC-2026-137181'; then fail "$name" "exit=$rc; an ::error line names the good entry, which holds" "$out"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one entry that does not parse" "$out"
  elif [ "$parse" -ne 1 ]; then fail "$name" "exit=$rc; no line starts with '$start', says 'parse' and ends with ' (Req 6.69)'" "$out"
  elif grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where an entry does not parse" "$out"
  elif grep -q '^Traceback' <<<"$out"; then fail "$name" "exit=$rc; a line of stdout or stderr starts with 'Traceback'" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi

# 5: an entry with no reference of type FIX is refused by name (Req 6.69): the entry names the fix its
# functions were derived from, so review can read the one against the other. The schema reads one
# value at a time and cannot say "at least one of this kind", so the script says it. The fault: the
# good entry's FIX reference turned into WEB, a type the schema admits. One annotation for that file,
# its reason holding "reference" and "FIX".
name="an entry with no reference of type FIX is refused by name: one ::error line saying so, no all-green line"
if fresh "$name" && fault "$name" 's/^      "type": "FIX",$/      "type": "WEB",/'; then
  start="::error file=triage/go-advisories/x_DHC-2026-137181.json::lint-go-advisories: "
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  said=0
  while IFS= read -r line; do
    [[ "$line" == "$start"*reference*" (Req 6.69)" && "$line" == *FIX* ]] && said=$((said + 1))
  done <<<"$out"
  if [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one entry without a FIX reference" "$out"
  elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; no line starts with '$start', holds 'reference' and 'FIX' and ends with ' (Req 6.69)'" "$out"
  elif grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where the entry names no fix" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi

# 6: a file whose name is not its id is refused by name (Req 6.69): the merge of 3.3 writes the entry as
# ID/<id>.json, so a file named otherwise would hide which file an entry came from. The good entry,
# unchanged, stored as x_DHC-2026-1.json; its id stays x_DHC-2026-137181. One annotation for that file,
# its reason naming both. The id starts with the name's x_DHC-2026-1, so the name counts only where no
# digit follows it, with or without .json.
name="a file whose name is not its id is refused by name: one ::error line naming the file and the id, no all-green line"
if fresh "$name"; then
  good_entry > "$SB/triage/go-advisories/x_DHC-2026-1.json"
  start="::error file=triage/go-advisories/x_DHC-2026-1.json::lint-go-advisories: "
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  file_named='x_DHC-2026-1([^0-9]|$)'
  said=0
  while IFS= read -r line; do
    [[ "$line" == "$start"*" (Req 6.69)" ]] || continue
    reason="${line#"$start"}"
    [[ "$reason" =~ $file_named && "$reason" == *x_DHC-2026-137181* ]] && said=$((said + 1))
  done <<<"$out"
  if [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one file named otherwise than its id" "$out"
  elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; no line starts with '$start' and ends with ' (Req 6.69)' with a reason naming both x_DHC-2026-1 and x_DHC-2026-137181" "$out"
  elif grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where a file is named otherwise than its id" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi

# 7: yamale not on PATH is exit 2, nothing judged (Req 6.69): a check that could not run must not read
# as a verdict, so never exit 0 or 1, no all-green line, and exactly one ::error line, with no file=,
# saying yamale is not on PATH and nothing was checked. The sandbox holds the good entry, so there is
# an entry the run could have judged. As in the policy-schema suite: the PATH of this run, with each
# directory that holds a yamale replaced by a directory of links to all else in it, so that no other
# command goes missing with it.
name="yamale not on PATH is exit 2: one ::error line saying so and that nothing was checked, no all-green line"
if fresh "$name"; then
  good_entry > "$SB/triage/go-advisories/x_DHC-2026-137181.json"
  rest=""; i=0
  IFS=: read -ra dirs <<<"$PATH"
  for d in "${dirs[@]}"; do
    if [ -e "$d/yamale" ]; then i=$((i+1)); mkdir "$SB/bin$i"; ln -s "$d"/* "$SB/bin$i/"; rm "$SB/bin$i/yamale"; d="$SB/bin$i"; fi
    rest="$rest:$d"
  done
  out=$(PATH="${rest#:}" "$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  said=0
  while IFS= read -r line; do
    [[ "$line" == "::error::lint-go-advisories: "* && "$line" == *yamale* && "$line" == *PATH* && "$line" == *nothing* && "$line" == *"Req 6.69"* ]] && said=$((said + 1))
  done <<<"$out"
  if grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where nothing could be judged" "$out"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1 naming the cause" "$out"
  elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; the ::error line does not start with '::error::lint-go-advisories: ' and hold 'yamale', 'PATH', 'nothing' and 'Req 6.69'" "$out"
  else expect "$name" 2 "$rc" "$out"; fi
fi

# 8: no schema in the root is exit 2, nothing judged (Req 6.69), and yamale is never asked: told of a
# schema that is not there, yamale searches the parent directories for one of the same name and judges
# by it. So the root is relative, as in the policy-schema suite, and the directory above it holds a
# triage/go-advisories.schema.yaml that accepts anything: an all-green line here is a false verdict.
# Exactly one ::error line, with no file=, naming the missing schema and saying nothing was checked.
# The decoy is first shown to work: unless yamale, asked from the root, accepts the entry by it, the
# case fails saying so, since it would then show nothing.
name="no schema in the root is exit 2 naming it, not a verdict by the schema of the directory above"
SB=$(mktemp -d); SANDBOXES+=("$SB")
mkdir -p "$SB/triage" "$SB/sub/triage/go-advisories"
printf 'any()\n' > "$SB/triage/go-advisories.schema.yaml"
good_entry > "$SB/sub/triage/go-advisories/x_DHC-2026-137181.json"
if ! decoy=$(cd "$SB/sub" && yamale -s ./triage/go-advisories.schema.yaml ./triage/go-advisories/x_DHC-2026-137181.json 2>&1); then
  fail "$name" "the decoy does not work: yamale, asked from the root, did not accept the entry by the schema of the directory above, so this case shows nothing" "$decoy"
else
  out=$(cd "$SB/sub" && "$LINT" . 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  said=0
  while IFS= read -r line; do
    [[ "$line" == "::error::lint-go-advisories: "* && "$line" == *triage/go-advisories.schema.yaml* && "$line" == *nothing* && "$line" == *"Req 6.69"* ]] && said=$((said + 1))
  done <<<"$out"
  if grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where nothing could be judged: a verdict by the schema of the directory above" "$out"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1 naming the cause" "$out"
  elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; the ::error line does not start with '::error::lint-go-advisories: ' and hold 'triage/go-advisories.schema.yaml', 'nothing' and 'Req 6.69'" "$out"
  else expect "$name" 2 "$rc" "$out"; fi
fi

# 9 to 14: faults the schema refuses, or the walk past them, each named by file and key (Req 6.69).
# 9: no package. govulncheck reads an empty list of packages as every package of the module, the very
# reading the entry is written to end (Go's entry GO-2026-7047 names no function).
name="an entry with no package (imports: []) is refused naming the file and affected.0.ecosystem_specific.imports"
if fresh "$name" && jq_fault "$name" '.affected[0].ecosystem_specific.imports = []' x_DHC-2026-137181.json; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.ecosystem_specific.imports"
fi
# 10: a package with no function. govulncheck reads it as every function of the package.
name="a package with no function (symbols: []) is refused naming the file and affected.0.ecosystem_specific.imports.0.symbols"
if fresh "$name" && jq_fault "$name" '.affected[0].ecosystem_specific.imports[0].symbols = []' x_DHC-2026-137181.json; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.ecosystem_specific.imports.0.symbols"
fi
# 11: an id outside x_DHC-<year>-<number>. x_ marks a local database (OSV schema v1.9.3); without it the id
# could pass for one of another database. The file carries the same name, so only the id is at fault.
name="an id outside the prefix (DHC-2026-137181 in file and id) is refused naming the file and id"
if fresh "$name" && jq_fault "$name" '.id = "DHC-2026-137181"' DHC-2026-137181.json; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "DHC-2026-137181.json id"
fi
# 12: no functions_read_at. Without it nothing says at which version of the module the names were read,
# and the check of the names (task 23.4, 3.2) has no source to read them in.
name="an entry with no functions_read_at is refused naming the file and affected.0.database_specific.functions_read_at"
if fresh "$name" && jq_fault "$name" 'del(.affected[0].database_specific.functions_read_at)' x_DHC-2026-137181.json; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.database_specific.functions_read_at"
fi
# 13: a method named with an asterisk. Go's database names a method of a pointer receiver Type.Method, and
# govulncheck would match "(*Stream).Next" to nothing, without a word.
name="a method named with an asterisk ((*Stream).Next) is refused naming the file and affected.0.ecosystem_specific.imports.2.symbols.2"
if fresh "$name" && fault "$name" 's/^              "Stream.Next",$/              "(*Stream).Next",/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.ecosystem_specific.imports.2.symbols.2"
fi
# 14: two faulty entries in one folder are both named, the good one beside them is not: the walk goes on past
# a fault. Each faulty entry carries its own id and is named for it, so each has one fault only.
name="two faulty entries are both named by file and key, the good one beside them is not"
if fresh "$name" \
  && jq_fault "$name" '.id = "x_DHC-2026-1" | .affected[0].ecosystem_specific.imports[0].symbols = []' x_DHC-2026-1.json \
  && jq_fault "$name" '.id = "x_DHC-2026-2" | del(.affected[0].database_specific.functions_read_at)' x_DHC-2026-2.json; then
  good_entry > "$SB/triage/go-advisories/x_DHC-2026-137181.json"
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-1.json affected.0.ecosystem_specific.imports.0.symbols" "x_DHC-2026-2.json affected.0.database_specific.functions_read_at"
fi

# 15: a file holding two JSON objects one after the other is named (Req 6.69): an entry is one OSV record.
# jq reads the two as a stream and passes them, and yamale ends on a Python error that names no entry. So
# exactly one annotation for that file, its reason holding "JSON", no all-green line, and no line of stdout
# or stderr starting with "Traceback".
name="a file holding two JSON objects is named in one ::error line, never a Python traceback, no all-green line"
if fresh "$name"; then
  { good_entry; good_entry; } > "$SB/triage/go-advisories/x_DHC-2026-137181.json"
  start="::error file=triage/go-advisories/x_DHC-2026-137181.json::lint-go-advisories: "
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  said=0
  while IFS= read -r line; do
    [[ "$line" == "$start"*JSON*" (Req 6.69)" ]] && said=$((said + 1))
  done <<<"$out"
  if [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one file that is not one JSON document" "$out"
  elif [ "$said" -ne 1 ]; then fail "$name" "exit=$rc; no line starts with '$start', holds 'JSON' and ends with ' (Req 6.69)'" "$out"
  elif grep -q '^lint-go-advisories: ' <<<"$out"; then fail "$name" "exit=$rc; an all-green line where a file holds two JSON objects" "$out"
  elif grep -q '^Traceback' <<<"$out"; then fail "$name" "exit=$rc; a line of stdout or stderr starts with 'Traceback'" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi

# 16: a version with a leading zero is refused naming its key (Req 6.69). SemVer forbids a leading zero
# in a number, and govulncheck drops an entry whose fix is "1.023.0" without a word (the review's run on
# grafana's server: twelve findings with the good entry, none with this one). The good entry with its fix
# written 1.023.0: exactly one ::error line, naming affected.0.ranges.0.events.1.fixed.
name="a fix with a leading zero (1.023.0) is refused naming the file and affected.0.ranges.0.events.1.fixed"
if fresh "$name" && fault "$name" 's/"fixed": "1.23.0"$/"fixed": "1.023.0"/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.ranges.0.events.1.fixed"
fi
# 17 and 18, beside it: the same fault in the other two versions an entry writes, refused the same way.
name="an introduced with a leading zero (01.10.3) is refused naming the file and affected.0.ranges.0.events.0.introduced"
if fresh "$name" && fault "$name" 's/"introduced": "1.10.3"$/"introduced": "01.10.3"/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.ranges.0.events.0.introduced"
fi
name="a functions_read_at with a leading zero (v1.018.3) is refused naming the file and affected.0.database_specific.functions_read_at"
if fresh "$name" && fault "$name" 's/"functions_read_at": "v1.18.3"$/"functions_read_at": "v1.018.3"/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.database_specific.functions_read_at"
fi

# 19 and 20: an event holds one key, introduced or fixed, never both, never neither (Req 6.69): OSV
# reads an event as one of the two, and govulncheck reads a range from them. Each event at fault is
# refused naming its own dotted path. The faults are made with jq: an event of many lines is no one-line
# edit.
name="an event holding both introduced and fixed is refused naming the file and affected.0.ranges.0.events.0"
if fresh "$name" && jq_fault "$name" '.affected[0].ranges[0].events[0] = {introduced: "1.10.3", fixed: "1.23.0"}' x_DHC-2026-137181.json; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.ranges.0.events.0"
fi
name="an event holding neither introduced nor fixed is refused naming the file and affected.0.ranges.0.events.1"
if fresh "$name" && jq_fault "$name" '.affected[0].ranges[0].events[1] = {}' x_DHC-2026-137181.json; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected.0.ranges.0.events.1"
fi

# 21: an entry names exactly one module (Req 6.69). The scan checks an entry's names with
# advisory-functions -version <the binary's version of that module>, one version per call, so a
# second module would be checked at the first one's version, or not at all. Made up for this case:
# the good entry with a second affected item, example.com/another-module with its own range, import,
# function and functions_read_at, all of a shape the schema admits. Refused in exactly one ::error
# line naming the file and affected: yamale's own message for a list over its max, or a reason
# saying one module per entry, behind the dotted path affected.
name="an entry naming two modules is refused in one ::error line naming the file and affected, no all-green line"
if fresh "$name" && jq_fault "$name" '.affected += [{package: {name: "example.com/another-module", ecosystem: "Go"}, ranges: [{type: "SEMVER", events: [{introduced: "1.0.0"}, {fixed: "1.3.0"}]}], ecosystem_specific: {imports: [{path: "example.com/another-module/pkg", symbols: ["Run"]}]}, database_specific: {functions_read_at: "v1.2.0"}}]' x_DHC-2026-137181.json; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  named "$name" "$rc" "$out" "x_DHC-2026-137181.json affected"
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-go-advisories tests passed"
