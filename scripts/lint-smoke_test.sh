#!/usr/bin/env bash
# Tests for scripts/lint-smoke.sh, the check that holds every active
# definition to its smoke check (Req 5.13; task 17.5).
# Contract: lint-smoke.sh [root] reads the active set and the smoke checks,
# active_set and smoke in <root>/catalogue-policy.yaml; root defaults to the
# repository the script sits in. A check is the entry of smoke keyed by the
# definition's name: {text: <the text its start must print>, args: [...],
# entrypoint: [...]}, read through smoke_check of definition-lib.sh, the map's
# one reader, and the active set through active_definitions of the same
# library.
#   Exit 0: every active definition holds its check, and every check is an
#     active definition's. One line that starts with 'lint-smoke: ' and names
#     how many active definitions were held. No ::error line.
#   Exit 1: one line per finding, on standard output, of the shape
#     ::error file=catalogue-policy.yaml::lint-smoke: <name>: <what is wrong> (Req 5.13)
#     <name> is the definition's name, its directory under image/. The
#     findings: an active definition with no check under smoke, and a check
#     under smoke for a definition outside the active set. A check commented
#     out, as a deactivation leaves it, is no check. A definition that holds
#     its check is not named. No Python trace on either stream.
# Case 1 holds the first finding, an active definition with no check, and
# case 2 the second, a check for a definition outside the active set; case 3
# guards that a check commented out is no check, so no finding.
#
# Every case builds its sandbox from nothing: a root that holds a fork's
# policy file and the definitions it names under image/, each cut down to the
# image: line, which is all active_definitions needs to find it. The checks
# are written as the spec's table writes them (spec FR-3). The sandbox is read
# back as parsed YAML before the script is judged, so a failure says whether
# the sandbox or the script is at fault. The script runs with the sandbox's
# root as its root.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-smoke.sh"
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
# one_line: true when ONE line of the output starts with the given start and
# holds every needle. A definition on one line and its criterion on another is
# no annotation that names the definition, so needles spread over the output
# do not count.
one_line() { # output, line start, needles...
  local out="$1" start="$2" line n; shift 2
  while IFS= read -r line; do
    [[ "$line" == "$start"* ]] || continue
    for n in "$@"; do [[ "$line" == *"$n"* ]] || continue 2; done
    return 0
  done <<<"$out"
  return 1
}
# reads_as: true when the file parses as YAML and the expression holds over
# it, y being the file as parsed. Each sandbox is read back with it before the
# script is judged
reads_as() { # file, python expression over y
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

# fresh: an empty sandbox, its root to be filled by def and policy
fresh() { SB=$(mktemp -d); mkdir -p "$SB/root"; }
# def: one definition of the sandbox, its image.yaml the image: line alone
def() { # the directory under image/
  mkdir -p "$SB/root/image/$1"
  printf 'image: ghcr.io/acme/imgs/%s\n' "$1" > "$SB/root/image/$1/image.yaml"
}
# policy: the sandbox's policy file, written new, one argument per line
policy() { printf '%s\n' "$@" > "$SB/root/catalogue-policy.yaml"; }
# run: the script on the sandbox's root. out is its standard output alone,
# where the contract puts every verdict. all is that with standard error
# behind it, unmarked, where an ::error line or a trace on either stream is
# counted. seen is the same with each line of standard error marked, and is
# what a failure shows: a script that is not there says so on standard error
# alone
run() {
  out=$("$LINT" "$SB/root" 2>"$SB/stderr"); rc=$?
  all=$(printf '%s' "${out:+$out$'\n'}"; cat "$SB/stderr")
  seen=$(printf '%s' "${out:+$out$'\n'}"; sed 's/^/stderr: /' "$SB/stderr")
}

# 1: an active definition with no smoke check fails by name (Req 5.13).
# grafana and valkey are both active; the smoke map holds valkey's check
# alone, the one of the spec's table. grafana's image would then reach the
# start with nothing to print and nothing to compare, so validate must name
# it before any build does. Exit 1 and exactly one ::error line over both
# streams, the policy file's annotation of grafana on standard output, from
# its start through the lint's name, holding grafana and Req 5.13, and no
# Python trace: valkey holds its check and is no finding
fresh
def grafana
def valkey
policy 'active_set: [grafana, valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '"
run
name="an active definition with no smoke check fails by name: one annotation of the policy file naming grafana and Req 5.13, exit 1, no trace"
start="::error file=catalogue-policy.yaml::lint-smoke: "
errors=$(grep -c '^::error' <<<"$all")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["active_set"] == ["grafana", "valkey"] and y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || [ ! -f "$SB/root/image/grafana/image.yaml" ] || [ ! -f "$SB/root/image/valkey/image.yaml" ]; then
  fail "$name" "the sandbox is not as written: the active set is not [grafana, valkey], the smoke map is not valkey's check alone, or a definition's file is missing"
elif ! one_line "$out" "$start" "grafana" "Req 5.13"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'grafana' and 'Req 5.13'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: grafana's missing check is the one finding, and valkey holds its check" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 2: a check for a definition outside the active set fails by name (Req 5.13).
# A check for nothing is a stale record: a deactivation takes the check along,
# commented out where it stands with the date and the pull request, as it
# takes the product record (spec FR-3). old is the shape a deactivation leaves
# when the check is forgotten: its directory still under image/, its name gone
# from the active set, its check still under smoke, the one of valkey's row of
# the spec's table. Nothing starts old's image, so the check describes a start
# nobody runs, and Req 5.13 refuses it. Exit 1 and exactly one ::error line
# over both streams, the policy file's annotation of old on standard output,
# from its start through the colon behind its name, as the contract writes
# it (old alone is a word other words hold), holding Req 5.13, and no Python
# trace: valkey is active and holds its check, and is no finding
fresh
def valkey
def old
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '" '  old:' '    args: [--version]' "    text: 'v=\${VERSION} '"
run
name="a check for a definition outside the active set fails by name: one annotation of the policy file naming old and Req 5.13, exit 1, no trace"
start="::error file=catalogue-policy.yaml::lint-smoke: old: "
errors=$(grep -c '^::error' <<<"$all")
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$SB/root/catalogue-policy.yaml" 'y["active_set"] == ["valkey"] and y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}, "old": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || [ ! -f "$SB/root/image/valkey/image.yaml" ] || [ ! -f "$SB/root/image/old/image.yaml" ]; then
  fail "$name" "the sandbox is not as written: the active set is not [valkey], the smoke map is not valkey's check and old's, or a definition's file is missing"
elif ! one_line "$out" "$start" "Req 5.13"; then
  fail "$name" "exit=$rc; no line of standard output starts with '$start' and holds 'Req 5.13'" "$seen"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted 1: old's check is the one finding, and valkey is active and holds its check" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
else expect "$name" 1 "$rc" "$seen"; fi

# 3: a check commented out where it stands is no check, so no finding (Req 5.13; a guard).
# A deactivation takes the check along, commented out where it stands with the
# date and the pull request (spec FR-3), so the earlier check can be compared
# with the definition when it returns, as its product record is. That is case
# 2's sandbox done right: old's directory still under image/, its name gone
# from the active set, its three lines kept under smoke behind a '#', a dated
# line above them (#999 is the sandbox's own pull request, made up). The text
# is read back both ways first: parsed, the smoke map is valkey's check alone;
# as written, old's commented lines are there. A lint that read the raw text
# would take old for a stray check and fail it. Exit 0, the all-green line on
# standard output starting 'lint-smoke: ' and naming 1 active definition (its
# leading blank keeps 11 from matching), no ::error line on either stream, no
# Python trace
fresh
def valkey
def old
policy 'active_set: [valkey]' 'smoke:' '  valkey:' '    args: [--version]' "    text: 'v=\${VERSION} '" \
  '  # old left the active set on 2026-12-15 (#999), its check commented out where it stands' \
  '#  old:' '#    args: [--version]' "#    text: 'v=\${VERSION} '"
run
name="a check commented out where it stands is no check: exit 0, the all-green line naming 1 active definition, no ::error line, no trace"
errors=$(grep -c '^::error' <<<"$all")
policy_file="$SB/root/catalogue-policy.yaml"
# shellcheck disable=SC2016  # ${VERSION} is the check's own placeholder, read back as written
if ! reads_as "$policy_file" 'y["active_set"] == ["valkey"] and y["smoke"] == {"valkey": {"args": ["--version"], "text": "v=${VERSION} "}}' \
  || ! grep -qxF '#  old:' "$policy_file" || ! grep -qxF '#    args: [--version]' "$policy_file" \
  || ! grep -qxF "#    text: 'v=\${VERSION} '" "$policy_file" || ! grep -qF '2026-12-15 (#999)' "$policy_file" \
  || [ ! -f "$SB/root/image/valkey/image.yaml" ] || [ ! -f "$SB/root/image/old/image.yaml" ]; then
  fail "$name" "the sandbox is not as written: the active set is not [valkey], the parsed smoke map is not valkey's check alone, old's three commented lines or the dated line are not in the file, or a definition's file is missing"
elif ! one_line "$out" "lint-smoke: " " 1 active definition(s)"; then
  fail "$name" "exit=$rc; no line of standard output starts with 'lint-smoke: ' and names ' 1 active definition(s)'" "$seen"
elif [ "$errors" -ne 0 ]; then fail "$name" "exit=$rc; $errors lines over both streams start with '::error', wanted none: old's check is commented out, so no check, and valkey holds its check" "$seen"
elif grep -qF 'Traceback' <<<"$all"; then fail "$name" "exit=$rc; a Python trace on standard output or standard error" "$seen"
else expect "$name" 0 "$rc" "$seen"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-smoke tests passed"
