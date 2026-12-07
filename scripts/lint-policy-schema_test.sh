#!/usr/bin/env bash
# Tests for scripts/lint-policy-schema.sh, the validate-side check that holds
# catalogue-policy.yaml to its schema (Req 7.12; task 21.2).
# Contract: lint-policy-schema.sh [root] is thin glue around
#   yamale -s <root>/catalogue-policy.schema.yaml <root>/catalogue-policy.yaml
# where root defaults to the repository the script sits in.
#   Exit 0: the file holds to its schema. One all-green line that starts with
#     'lint-policy-schema: ' and names both files. No ::error line.
#   Exit 1: one line per violation, of the shape
#     ::error file=catalogue-policy.yaml::lint-policy-schema: <dotted path>: <yamale's reason> (Req 7.12)
#     The file in the annotation is always the relative name
#     catalogue-policy.yaml, whatever root was given.
#   Exit 2: yamale could not judge (the schema absent, the policy file absent,
#     yamale not installed, or yamale failed without a violation line the
#     script could read). One ::error line names the cause. Never exit 0 or 1
#     then: a check that could not run must not read as a verdict.
#
# Every case builds its sandbox by copying THIS repository's
# catalogue-policy.yaml and catalogue-policy.schema.yaml, applies one fault
# (to the copy of the policy file or of the schema, to which of the two files
# the root holds, or to the PATH the script runs under) and runs the script
# with the sandbox, or a directory in it, as root.
# The suite carries no copy of either file, so it cannot fall behind them.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
LINT="$HERE/lint-policy-schema.sh"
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
# holds every needle. A path on one line and its criterion on another is no
# annotation that names the key, so needles spread over the output do not count.
one_line() { # output, line start, needles...
  local out="$1" start="$2" line n; shift 2
  while IFS= read -r line; do
    [[ "$line" == "$start"* ]] || continue
    for n in "$@"; do [[ "$line" == *"$n"* ]] || continue 2; done
    return 0
  done <<<"$out"
  return 1
}
# cannot_judge: the shape of a run that could not judge: exit 2, exactly ONE
# line starting with ::error, that line holding every needle and, where a file
# is missing, not the name of the file that is there (it says which file is
# missing), and no all-green line beside it. A check that could not run must
# not read as a verdict.
cannot_judge() { # name, actual rc, output, the file that is not missing ('' where none is), needles...
  local name="$1" rc="$2" out="$3" other="$4" errors; shift 4
  errors=$(grep -c '^::error' <<<"$out")
  if one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; an all-green line where nothing could be judged" "$out"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1 naming the cause" "$out"
  elif ! one_line "$out" "::error" "$@"; then fail "$name" "exit=$rc; the ::error line does not hold all of: $(printf "'%s' " "$@")" "$out"
  elif [ -n "$other" ] && one_line "$out" "::error" "$other"; then fail "$name" "exit=$rc; the ::error line names '$other', a file that is not the missing one" "$out"
  else expect "$name" 2 "$rc" "$out"; fi
}

fresh() { # a sandbox holding this repository's policy file and its schema, unchanged
  SB=$(mktemp -d)
  cp "$REPO/catalogue-policy.yaml" "$REPO/catalogue-policy.schema.yaml" "$SB/"
}
# edit: a fault made by changing ONE line of the sandbox's policy copy, with a sed expression anchored to the
# line meant. The policy file moves on, and an expression that no longer matches would leave a copy with no
# fault in it and a case that tests nothing. So the copy is compared with what it was: unless exactly one
# line changed, the case fails under its own name, saying so, and edit returns 1 so the script is not run.
edit() { # the case's name, sed expression
  local name="$1" f="$SB/catalogue-policy.yaml" d gone new
  sed "$2" "$f" > "$f.edited"; d=$(diff "$f" "$f.edited"); mv "$f.edited" "$f"
  gone=$(grep -c '^<' <<<"$d"); new=$(grep -c '^>' <<<"$d")
  [ "$gone" -eq 1 ] && [ "$new" -eq 1 ] && return 0
  fail "$name" "the fault did not go in: the edit '$2' took $gone line(s) out of the policy copy and put $new in, wanted exactly one line changed; fix the edit in this case, the script was not run on it" "$(head -n 12 <<<"$d")"
  return 1
}
# not_admitted: the shape of a value its key does not admit, the fault being one edited line of a fresh sandbox:
# exit 1 and a line that is the annotation of that key, from its start through the colon behind the key's dotted
# path (so the line of a longer path, or of a path that only ends alike, does not count), holding Req 7.12.
# With a number, exactly that many ::error lines; with '', they are not counted.
not_admitted() { # name, sed expression (the fault), the key's dotted path as yamale prints it, ::error lines wanted or ''
  local name="$1" start="::error file=catalogue-policy.yaml::lint-policy-schema: $3: " want="$4" out rc errors
  fresh; edit "$name" "$2" || return 0
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  if ! one_line "$out" "$start" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$start' and holds 'Req 7.12'" "$out"
  elif [ -n "$want" ] && [ "$errors" -ne "$want" ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted $want: one fault, one violation" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
}
# misspelled: the shape of a misspelled key, the fault being one edited line of a fresh sandbox: exit 1 and exactly two ::error
# lines, the key that is there as unexpected and the key that is not as missing, each on a line of its own citing Req 7.12.
# One path can be the start of the other (release.fail_close, release.fail_closed), so the path alone does not tell the two
# lines apart: each path is asserted with yamale's reason right behind it, and no line may hold both. Their order is not asserted
misspelled() { # name, sed expression (the fault), the dotted path of the key as written, the dotted path of the key the schema names
  local name="$1" unexpected="$3: Unexpected element" missing="$4: Required field missing" out rc errors
  fresh; edit "$name" "$2" || return 0
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  if ! one_line "$out" "::error file=catalogue-policy.yaml::" "$unexpected" "Req 7.12"; then
    fail "$name" "exit=$rc; no single line starting with '::error file=catalogue-policy.yaml::' holds both '$unexpected' and 'Req 7.12'" "$out"
  elif ! one_line "$out" "::error file=catalogue-policy.yaml::" "$missing" "Req 7.12"; then
    fail "$name" "exit=$rc; no single line starting with '::error file=catalogue-policy.yaml::' holds both '$missing' and 'Req 7.12'" "$out"
  elif one_line "$out" "::error" "$unexpected" "$missing"; then fail "$name" "exit=$rc; one ::error line holds both violations, wanted one line for each" "$out"
  elif [ "$errors" -ne 2 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 2: one misspelled key, its two violations" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
}

# 1: this repository's file passes with the all-green line, and a top-level key the schema does not name fails by name
fresh
out=$("$LINT" "$SB" 2>&1); rc=$?
name="this repository's policy file passes: the all-green line, no ::error line"
if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
else expect "$name" 0 "$rc" "$out"; fi
# the fault is an append to the same sandbox: no pattern that could stop matching
printf 'extra_section: 1\n' >> "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
name="a top-level key the schema does not name fails by name, citing Req 7.12"
errors=$(grep -c '^::error' <<<"$out")
if ! one_line "$out" "::error file=catalogue-policy.yaml::" "extra_section" "Req 7.12"; then
  fail "$name" "exit=$rc; no single line starting with '::error file=catalogue-policy.yaml::' holds both 'extra_section' and 'Req 7.12'" "$out"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one fault, one line per violation" "$out"
else expect "$name" 1 "$rc" "$out"; fi

# 2: an input file missing from the root is exit 2 naming that file, never a verdict
# the schema: the parent directory holds one of the same name and the root is relative, the layout in which
# yamale searches upwards and judges by the parent's schema, so an all-green line here is a false verdict
fresh; mkdir "$SB/sub"; mv "$SB/catalogue-policy.yaml" "$SB/sub/"
out=$(cd "$SB/sub" && "$LINT" . 2>&1); rc=$?
cannot_judge "no schema in the root is exit 2 naming it, not a verdict by the parent directory's schema" "$rc" "$out" "catalogue-policy.yaml" "lint-policy-schema" "catalogue-policy.schema.yaml" "Req 7.12"
# the policy file, its schema present
fresh; rm "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
cannot_judge "no policy file in the root is exit 2 naming it" "$rc" "$out" "catalogue-policy.schema.yaml" "lint-policy-schema" "catalogue-policy.yaml" "Req 7.12"

# 3: yamale failing without naming a violation is exit 2 naming yamale, never an exit 1 that names nothing
# the policy file does not parse; this fault and the next are appends, as in case 1: no pattern that could stop matching
fresh; printf 'x: [1\n' >> "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
cannot_judge "a policy file that does not parse is exit 2 naming yamale, not an exit 1 that names nothing" "$rc" "$out" "" "lint-policy-schema" "yamale" "Req 7.12"
# the schema asks for a validator yamale does not know; yamale's own words must reach the output, or a reader
# of the log cannot see why. The validator's name is the mark of them: only yamale's refusal prints it
fresh; printf 'unreadable: no_such_validator()\n' >> "$SB/catalogue-policy.schema.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
name="a schema yamale cannot read is exit 2 naming yamale, with yamale's own words in the output"
if ! grep -qF -- "no_such_validator" <<<"$out"; then fail "$name" "exit=$rc; yamale's words are not in the output: nothing names 'no_such_validator', the validator the schema copy asks for" "$out"
else cannot_judge "$name" "$rc" "$out" "" "lint-policy-schema" "yamale" "Req 7.12"; fi
# yamale is not on PATH, wherever it is installed: the PATH of this run, with each directory that holds a
# yamale replaced by a directory of links to all else in it, so that no other command goes missing with it
fresh; rest=""; i=0
IFS=: read -ra dirs <<<"$PATH"
for d in "${dirs[@]}"; do
  if [ -e "$d/yamale" ]; then i=$((i+1)); mkdir "$SB/bin$i"; ln -s "$d"/* "$SB/bin$i/"; rm "$SB/bin$i/yamale"; d="$SB/bin$i"; fi
  rest="$rest:$d"
done
out=$(PATH="${rest#:}" "$LINT" "$SB" 2>&1); rc=$?
cannot_judge "yamale not on PATH is exit 2 naming yamale" "$rc" "$out" "" "lint-policy-schema" "yamale" "Req 7.12"

# 4: a misspelled key inside release fails twice by name: the key that is there as unexpected, the key that is not as missing
misspelled "fail_close for fail_closed in release fails twice by name: release.fail_close unexpected, release.fail_closed missing" '/^release:/,/^[a-z]/ s/^  fail_closed:/  fail_close:/' release.fail_close release.fail_closed

# 5: a value its key does not admit fails naming the key: release's two lists of words, its cron, a platform, its three switches
# each fault replaces the value on its key's line whatever that value is today, so a switch flipped for a drill does not break the case
not_admitted "a provenance mode outside off, report and required fails naming release.provenance" '/^release:/,/^[a-z]/ s/^  provenance: .*/  provenance: enforced/' release.provenance 1
not_admitted "a publish policy outside on-change and always fails naming release.publish_policy" '/^release:/,/^[a-z]/ s/^  publish_policy: .*/  publish_policy: on_change/' release.publish_policy 1
# the anchor stays on the line: the alias at workflows.build.yml.schedule needs it, or the file does not parse. The four fields
# arrive there too, and that key will name a violation of its own once its section closes, so the ::error lines are not counted
not_admitted "a cron of four fields fails naming release.schedule" '/^release:/,/^[a-z]/ s/^  schedule: &build_cron .*/  schedule: \&build_cron "47 4 * *"/' release.schedule ''
# the first entry of the list, whatever it holds; yamale names a list entry by its index, counted from 0
not_admitted "a platform without a slash fails naming release.platforms.0" '/^release:/,/^[a-z]/ { /^  platforms:$/,/^    - / s|^    - .*|    - linuxamd64| }' release.platforms.0 1
# maybe is a word to every YAML reader; yes, no, on and off are booleans to yamale's parser before the schema reads them
for key in public fail_closed page; do
  not_admitted "a word that is no boolean in release.$key fails naming release.$key" "/^release:/,/^[a-z]/ s/^  $key: .*/  $key: maybe/" "release.$key" 1
done
# this assertion is green before the keys are typed. It is here to refuse a schema stricter than the reader: yamale's parser
# hands a bare off over as the boolean false, so a list of the three words alone refuses the position that
# scripts/release-policy.sh accepts. It was seen failing against such a list in a fake repository (slice 1.4).
# When the file says off already, the edit would change no line, and the unchanged copy is the thing to run
name="release.provenance: off passes, the documented position for a fork: a bare off reaches the schema as a boolean"
fresh
if sed -n '/^release:/,/^[a-z]/p' "$SB/catalogue-policy.yaml" | grep -qx '  provenance: off' || edit "$name" '/^release:/,/^[a-z]/ s/^  provenance: .*/  provenance: off/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

# 6: triage: a misspelled key fails twice by name, in the section and under its support statement, and a plain value its key does not admit fails naming the key
# the three maps keyed by data (ceilings, drills, resolved_labels) are not judged here. Each fault is one line inside triage and replaces whatever value is there
misspelled "kev_cieling for kev_ceiling in triage fails twice by name: triage.kev_cieling unexpected, triage.kev_ceiling missing" '/^triage:/,/^[a-z]/ s/^  kev_ceiling:/  kev_cieling:/' triage.kev_cieling triage.kev_ceiling
# a duration is whole days written as <n>d: the number without its unit is a number to the parser, the words are a string that is no duration
not_admitted "a KEV ceiling without its unit fails naming triage.kev_ceiling" '/^triage:/,/^[a-z]/ s/^  kev_ceiling: .*/  kev_ceiling: 14/' triage.kev_ceiling 1
not_admitted "an expiry warning in words fails naming triage.expiry_warning" '/^triage:/,/^[a-z]/ s/^  expiry_warning: .*/  expiry_warning: two weeks/' triage.expiry_warning 1
# the scheme is the one thing wrong with this address. The anchor stays on the line: the alias at feeds.cisa-kev needs it, or the file does not
# parse. The address arrives there too, and that key will name a violation of its own once its section closes, so the ::error lines are not counted
not_admitted "a KEV feed whose address is not https:// fails naming triage.kev_feed" '/^triage:/,/^[a-z]/ s|^  kev_feed: &kev_feed .*|  kev_feed: \&kev_feed http://example.org/kev.json|' triage.kev_feed ''
# the list is written on one line, [A, B]; yamale names its entries by index all the same, counted from 0, and HIHG is the second
not_admitted "an aperture entry that is no severity fails naming triage.aperture.1" '/^triage:/,/^[a-z]/ s/^  aperture: .*/  aperture: [CRITICAL, HIHG]/' triage.aperture.1 1
misspelled "superceded for superseded under triage.support fails twice by name: triage.support.superceded unexpected, triage.support.superseded missing" '/^triage:/,/^[a-z]/ { /^  support:$/,/^  [a-z]/ s/^    superseded:/    superceded:/ }' triage.support.superceded triage.support.superseded

# 7: the three maps of triage: ceilings is keyed by severity and drills by name, so their keys are data; the labels are five named grades of one shape
# a key outside its map's pattern fails at the map, a misspelled grade fails twice by name, a fault inside an entry fails by the entry's path, a new drill passes.
# Each fault is one line inside triage and inside its map. yamale names a key outside the pattern at the map and not at the key, so the annotation wanted is
# triage.ceilings's own, through its colon: the line of triage.ceilings.CRITICAL does not count. The aperture still lists HIGH, which is then without a ceiling:
# that refusal is the reader's, the schema names one violation
not_admitted "a ceiling keyed by a word that is no severity fails naming triage.ceilings, the map" '/^triage:/,/^[a-z]/ { /^  ceilings:$/,/^  [a-z]/ s/^    HIGH:/    HIHG:/ }' triage.ceilings 1
not_admitted "a ceiling without its unit fails naming triage.ceilings.CRITICAL" '/^triage:/,/^[a-z]/ { /^  ceilings:$/,/^  [a-z]/ s/^    CRITICAL: .*/    CRITICAL: 30/ }' triage.ceilings.CRITICAL 1
# the reader asks for the five grades by name, so a grade's name is no data: a misspelled one fails as any misspelled key does. The grade is the start of its line
misspelled "fixd for fixed among the resolved labels fails twice by name: triage.resolved_labels.fixd unexpected, triage.resolved_labels.fixed missing" '/^triage:/,/^[a-z]/ { /^  resolved_labels:$/,/^  [a-z]/ s/^    fixed:/    fixd:/ }' triage.resolved_labels.fixd triage.resolved_labels.fixed
# the labels are written as flow maps, one line each, so a fault in the label fixed changes one word on its line, found behind the name whatever the name is
misspelled "colour for color in the label fixed fails twice by name: triage.resolved_labels.fixed.colour unexpected, triage.resolved_labels.fixed.color missing" '/^triage:/,/^[a-z]/ { /^  resolved_labels:$/,/^  [a-z]/ s/^\(    fixed: {name: "[^"]*", \)color:/\1colour:/ }' triage.resolved_labels.fixed.colour triage.resolved_labels.fixed.color
# the reader hands any colour on, so this refusal is not the reader's: gh label create asks for a 6 character hex value (its own help), and the rescan step
# that creates the labels does not show a failure of it
not_admitted "a label colour that is a word and no six-digit hex code fails naming triage.resolved_labels.fixed.color" '/^triage:/,/^[a-z]/ { /^  resolved_labels:$/,/^  [a-z]/ s/^\(    fixed: {name: "[^"]*", color: \)"[^"]*"/\1"green"/ }' triage.resolved_labels.fixed.color 1
# the first drill's line, whatever it holds, becomes a drill the schema has never seen, with an http:// address: the shape of an entry holds under any name,
# so the one violation is that entry's address. A schema that names today's drills as its keys does not judge this address: it names the entry as
# unexpected or, where it lets a key it does not name pass, only the drill that is gone as missing
not_admitted "a drill whose address is not https:// fails naming triage.drills.kev-http, under a name new to the schema" '/^triage:/,/^[a-z]/ { /^  drills:$/,/^    [a-z]/ s|^    [a-z].*|    kev-http: http://example.org/kev.json| }' triage.drills.kev-http 1
# this assertion is green before the map is typed. It is here to refuse a schema that names today's two drills as its keys: a new drill would then need a
# schema line, and a map keyed by data needs none (FR-5). It was seen failing against such a schema in a fake repository (slice 1.6).
# The fault is a line added, where edit wants a line changed: the drill goes in right behind the drills: line of triage, and unless the copy then differs
# from what it was by that one added line and by nothing else, the assertion fails saying so and the script is not run
name="an added drill with an https:// address passes: a new entry of the map needs no schema line"
drill="    kev-added: https://example.org/kev.json"
fresh; copy="$SB/catalogue-policy.yaml"
sed "/^triage:/,/^[a-z]/ s|^  drills:\$|&\\n$drill|" "$copy" > "$copy.added"; delta=$(diff "$copy" "$copy.added"); mv "$copy.added" "$copy"
if [ "$(grep -c '^[<>]' <<<"$delta")" -ne 1 ] || ! grep -qxF -- "> $drill" <<<"$delta"; then
  fail "$name" "the drill did not go in: the copy must differ from the policy file by the one added line '$drill' and by no other; fix the insertion in this case, the script was not run on it" "$(head -n 12 <<<"$delta")"
else
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-policy-schema tests passed"
