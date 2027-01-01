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
# The one thing it brings is an entry of removed, for a tree whose own list
# is written []: three assertions of case 10 copy this repository's policy
# file with that entry in it, made when the suite runs.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
LINT="$HERE/lint-policy-schema.sh"
FAILURES=0
POLICY="" # empty but in front of the three calls of case 10 that set it, each for its own call alone: a value from the environment must not reach fresh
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
  # the one exception, the three assertions of case 10 at removed: with POLICY set, the sandbox holds that file as its policy copy (see there)
  [ -z "$POLICY" ] || cp "$POLICY" "$SB/catalogue-policy.yaml"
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
# added_passes: the shape of a new entry of a map keyed by data, the entry being ONE line put into a fresh sandbox right behind the map's own line: exit 0, the
# all-green line, no ::error line. edit wants a line changed and this is a line added, so the copy is compared here: unless it differs from the policy file by that
# one added line and by no other, the assertion fails saying so and the script is not run. The same when another line of the copy starts as the added one does,
# through the colon behind its key: the entry is then a key written twice, of which yamale's parser keeps the last without a word, and no new entry was judged
added_passes() { # name, sed expression (puts the line in), the line
  local name="$1" line="$3" copy delta alike out rc
  fresh; copy="$SB/catalogue-policy.yaml"
  sed "$2" "$copy" > "$copy.added"; delta=$(diff "$copy" "$copy.added"); mv "$copy.added" "$copy"
  alike=$(awk -v start="${line%%:*}:" 'index($0, start) == 1 { n++ } END { print n + 0 }' "$copy")
  if [ "$(grep -c '^[<>]' <<<"$delta")" -ne 1 ] || ! grep -qxF -- "> $line" <<<"$delta"; then
    fail "$name" "the entry did not go in: the copy must differ from the policy file by the one added line '$line' and by no other; fix the insertion in this case, the script was not run on it" "$(head -n 12 <<<"$delta")"
  elif [ "$alike" -ne 1 ]; then
    fail "$name" "the entry is not new: $alike lines of the copy start with '${line%%:*}:', wanted the added one alone; add an entry the policy file does not hold, the script was not run on it"
  else
    out=$("$LINT" "$SB" 2>&1); rc=$?
    if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
    elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
    else expect "$name" 0 "$rc" "$out"; fi
  fi
}
# added_not_admitted: the shape of a value its key does not admit where the policy file holds no line of that key to change, so the fault is ONE line put into a
# fresh sandbox, as added_passes puts one in and under its two checks: the copy differs from the policy file by that one added line and by no other, and no other
# line of the copy starts as the added one does; if not, the assertion fails saying so and the script is not run. Then exit 1 and exactly one ::error line, the
# annotation of that key from its start through the colon behind the key's dotted path, holding Req 7.12, as not_admitted asks. yamale names a key its schema
# does not know by the same path, as an unexpected element, so the path alone does not show that the value was judged: the reason behind it must not be that one
added_not_admitted() { # name, sed expression (puts the line in), the line, the key's dotted path as yamale prints it
  local name="$1" line="$3" start="::error file=catalogue-policy.yaml::lint-policy-schema: $4: " copy delta alike out rc errors
  fresh; copy="$SB/catalogue-policy.yaml"
  sed "$2" "$copy" > "$copy.added"; delta=$(diff "$copy" "$copy.added"); mv "$copy.added" "$copy"
  alike=$(awk -v start="${line%%:*}:" 'index($0, start) == 1 { n++ } END { print n + 0 }' "$copy")
  if [ "$(grep -c '^[<>]' <<<"$delta")" -ne 1 ] || ! grep -qxF -- "> $line" <<<"$delta"; then
    fail "$name" "the fault did not go in: the copy must differ from the policy file by the one added line '$line' and by no other; fix the insertion in this case, the script was not run on it" "$(head -n 12 <<<"$delta")"
  elif [ "$alike" -ne 1 ]; then
    fail "$name" "the entry is not new: $alike lines of the copy start with '${line%%:*}:', wanted the added one alone; add an entry the policy file does not hold, the script was not run on it"
  else
    out=$("$LINT" "$SB" 2>&1); rc=$?
    errors=$(grep -c '^::error' <<<"$out")
    if ! one_line "$out" "$start" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$start' and holds 'Req 7.12'" "$out"
    elif one_line "$out" "${start}Unexpected element"; then fail "$name" "exit=$rc; the line of '$4' says 'Unexpected element': the key is refused as one the schema does not name, its value was not judged" "$out"
    elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one fault, one violation" "$out"
    else expect "$name" 1 "$rc" "$out"; fi
  fi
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

# 8: verification: the section, required, provenance and its five expectations are fixed maps that name their keys; roles is keyed by a role's name and
# required.attestations by an attestation type, so the keys of those two are data and each has one shape for its entries. A misspelled key fails twice by name,
# an address that is not https://, a control without a digest and a fault inside an entry fail by the key's path, a new entry of either map passes.
# Each fault is one line inside verification and inside its sub-map, and replaces whatever value is there. No line of the section carries an anchor, so one fault
# is one violation and the ::error lines are counted.
# buildType is the statement's own name for the field and build_type the policy file's. scripts/check-provenance.sh refuses a file without the key by name, and so
# does scripts/render-verification.sh while release.provenance is not off
misspelled "buildType for build_type among the provenance expectations fails twice by name: verification.provenance.expectations.buildType unexpected, verification.provenance.expectations.build_type missing" '/^verification:/,/^[a-z]/ { /^  provenance:$/,/^  [a-z]/ { /^    expectations:$/,/^    [a-z]/ s/^      build_type:/      buildType:/ } }' verification.provenance.expectations.buildType verification.provenance.expectations.build_type
# a role is an entry of roles, so its name stands in the path. No reader misses attests by name: the role then attests nothing, and scripts/reattest.sh,
# scripts/fetch-sboms.sh and scripts/package-set-diff.sh read what is published through one identity fewer
misspelled "atests for attests in the role releaser fails twice by name: verification.roles.releaser.atests unexpected, verification.roles.releaser.attests missing" '/^verification:/,/^[a-z]/ { /^  roles:$/,/^  [a-z]/ { /^    releaser:$/,/^    [a-z]/ s/^      attests:/      atests:/ } }' verification.roles.releaser.atests verification.roles.releaser.attests
# the scheme is the one thing wrong with this identity. It is the other role's, so each of the two entries is held to the shape once. No reader looks at the
# scheme: check-provenance.sh takes any for the releaser, and the rest hand on whatever is written
not_admitted "a role's identity whose address is not https:// fails naming verification.roles.re-attester.identity" '/^verification:/,/^[a-z]/ { /^  roles:$/,/^  [a-z]/ { /^    re-attester:$/,/^    [a-z]/ s|^      identity: .*|      identity: http://github.com/example/repo/.github/workflows/rescan.yml@refs/heads/main| } }' verification.roles.re-attester.identity 1
# the same kind of address at a plain key of the section
not_admitted "an issuer whose address is not https:// fails naming verification.issuer" '/^verification:/,/^[a-z]/ s|^  issuer: .*|  issuer: http://token.actions.githubusercontent.com|' verification.issuer 1
# a tag where the digest belongs, the one thing wrong with this reference. No reader looks at its form: scripts/verify-catalogue.sh asks only that the key is not empty
not_admitted "a control pinned by a tag and by no digest fails naming verification.control" '/^verification:/,/^[a-z]/ s|^  control: .*|  control: ghcr.io/example/dhc/grafana:13.0.4-alpine3.23|' verification.control 1
# a bare word where the list of roles belongs, inside an entry of the map keyed by attestation type. render-verification.sh takes the word's letters for roles
# and ends on a Python trace that names the first of them, r, and no key
not_admitted "a required attestation that holds a word and no list of roles fails naming verification.required.attestations.spdxjson" '/^verification:/,/^[a-z]/ { /^  required:$/,/^  [a-z]/ { /^    attestations:$/,/^    [a-z]/ s/^      spdxjson: .*/      spdxjson: releaser/ } }' verification.required.attestations.spdxjson 1
# render-verification.sh walks four attestation types and drops any other key without a word: the misspelling takes the SBOM requirement out of the
# rendered admission policy, and no script names the key. yamale names a key outside the pattern at the map, as in case 7, so the annotation wanted is the map's
not_admitted "a required attestation keyed by a word that is no attestation type fails naming verification.required.attestations, the map" '/^verification:/,/^[a-z]/ { /^  required:$/,/^  [a-z]/ { /^    attestations:$/,/^    [a-z]/ s/^      spdxjson:/      spdxjsn:/ } }' verification.required.attestations 1
# these two assertions are green before the section is typed. They are here to refuse a schema that names today's entries as the keys of either map: one more
# required attestation or a fork's new role would then need a schema line, and a map keyed by data needs none (FR-5). Each was seen failing against such a schema
# in a fake repository (slice 1.7). The type added is cyclonedx, one of the four render-verification.sh knows and one the releaser attests: a type outside the four
# it leaves out of the rendered policy without a word, so a schema may refuse such a type as a key. The role is written on one line, as a flow map, the way the
# resolved labels are written, and its identity has the form check-provenance.sh asks of the releaser's
added="      cyclonedx: [releaser]"
added_passes "an added required attestation, cyclonedx from the releaser, passes: a new entry of verification.required.attestations needs no schema line" "/^verification:/,/^[a-z]/ { /^  required:\$/,/^  [a-z]/ s|^    attestations:\$|&\\n$added| }" "$added"
added='    auditor: {identity: "https://github.com/example/repo/.github/workflows/audit.yml@refs/heads/main", attests: [vuln]}'
added_passes "an added role with an https:// identity passes: a new entry of verification.roles needs no schema line" "/^verification:/,/^[a-z]/ s|^  roles:\$|&\\n$added|" "$added"

# 9: workflows: the section is keyed by a workflow's file name, and beneath a workflow inputs is keyed by an input's name, permissions by a permission's name and
# jobs by a job's name. The keys of all four maps are data and each map has one shape for its entries. A misspelled permissions block fails twice by name in a
# workflow, and once in a job, where since task 21.5 the block may be left out; a field an input's shape does not name fails by its path, and so do a
# permission, an input type and a cron GitHub does not take; a new workflow passes. Each fault is one line inside workflows and inside the one workflow's block,
# and replaces whatever value is there. A block ends at the next key of its own depth, whatever that key starts with: a file name need not start with a small
# letter. yamale writes a file name into the path with its dot.
# scripts/lint-workflow-policy.sh holds each workflow file equal to its declaration and judges no value: it reports every fault below as a difference, in an
# annotation of the workflow file, and it passes the permission, the misspelled field, the type and the cron once the workflow file says the same.
# validate.yml declares a schedule and this block and nothing else. Without the key the reader reads a declaration of no permissions
misspelled "permisions for permissions in the declaration of validate.yml fails twice by name: workflows.validate.yml.permisions unexpected, workflows.validate.yml.permissions missing" '/^workflows:/,/^[a-z]/ { /^  validate\.yml:$/,/^  [^ #]/ s/^    permissions:/    permisions:/ }' workflows.validate.yml.permisions workflows.validate.yml.permissions
# rescan.yml declares a job's block beneath its own, so the fault is anchored to the workflow's block, which ends at the next key of the workflow
not_admitted "a permission worded admin, none of read, write and none, fails naming workflows.rescan.yml.permissions.contents" '/^workflows:/,/^[a-z]/ { /^  rescan\.yml:$/,/^  [^ #]/ { /^    permissions:$/,/^    [^ #]/ s/^      contents: .*/      contents: admin/ } }' workflows.rescan.yml.permissions.contents 1
# required is a field an input may leave out, so its misspelling is one violation: the field that is there is unexpected and none is missing
not_admitted "requried for required in a dispatch input fails naming workflows.build.yml.inputs.image.requried, a field the shape of an input does not name" '/^workflows:/,/^[a-z]/ { /^  build\.yml:$/,/^  [^ #]/ { /^    inputs:$/,/^    [^ #]/ { /^      image:$/,/^      [^ #]/ s/^        required:/        requried:/ } } }' workflows.build.yml.inputs.image.requried 1
# the workflow files of this repository use string, choice and boolean; bool is no type GitHub takes for a workflow_dispatch input
not_admitted "a dispatch input of type bool, no type GitHub takes, fails naming workflows.renovate.yml.inputs.dryRun.type" '/^workflows:/,/^[a-z]/ { /^  renovate\.yml:$/,/^  [^ #]/ { /^    inputs:$/,/^    [^ #]/ { /^      dryRun:$/,/^      [^ #]/ s/^        type: .*/        type: bool/ } } }' workflows.renovate.yml.inputs.dryRun.type 1
# rescan.yml's schedule is written on its own line. build.yml's is the alias of release.schedule and takes that key's fault in case 5, so it is not the one
# edited here. No line of this fault carries an anchor: one fault, one violation, and the ::error lines are counted
not_admitted "a cron of four fields in a workflow's own schedule fails naming workflows.rescan.yml.schedule" '/^workflows:/,/^[a-z]/ { /^  rescan\.yml:$/,/^  [^ #]/ s/^    schedule: .*/    schedule: "17 6 * *"/ }' workflows.rescan.yml.schedule 1
# a job is an entry of jobs, so its name stands in the path, and the block misspelled is the job's own and not the workflow's above it. Since task 21.5 a job's
# entry may leave permissions out, because it may hold a runner alone (FR-1), so the misspelling is one violation, as requried is in a dispatch input: the field
# that is there is unexpected and none is missing. A job whose workflow carries a permissions block that its entry does not name is the workflow policy lint's
# to refuse (FR-4, slice 1.2 of task 21.5)
not_admitted "permisions for permissions in the job release of build.yml fails naming workflows.build.yml.jobs.release.permisions, a field the shape of a job's entry does not name" '/^workflows:/,/^[a-z]/ { /^  build\.yml:$/,/^  [^ #]/ { /^    jobs:$/,/^    [^ #]/ { /^      release:$/,/^      [^ #]/ s/^        permissions:/        permisions:/ } } }' workflows.build.yml.jobs.release.permisions 1
# this assertion is green before the section is typed. It is here to refuse a schema that names today's seven workflows as its keys: a new workflow would then
# need a schema line, and a map keyed by data needs none (FR-5). It was seen failing against such a schema in a fake repository (slice 1.8), and against one that
# takes a file name ending in .yml alone: the reader reads .yml and .yaml (its header), and a workflow file it reads must be declared. The declaration is written
# on one line, as a flow map: no schedule, written as null, and one permission, actions, a name no declaration holds today, so that a schema which lists
# today's permission names as the fixed keys of a permissions block fails here too (seen in a fake repository as well)
added='  docs.yaml: {schedule: null, permissions: {actions: read}}'
added_passes "an added workflow, docs.yaml with a null schedule, passes: a new entry of workflows needs no schema line" "s|^workflows:\$|&\\n$added|" "$added"

# 10: the seven small sections: active_set is a list of names, removed a list of entries of one shape, proofs a map keyed by a definition's name and empty today,
# compat_ceiling a duration, feeds, consumers and governance fixed maps, feeds of four named feeds (case 13), consumers with a list of entries of one shape. A value its
# key does not admit fails by the key's path, a misspelled key fails twice by name, a new entry of proofs or of removed passes. Each fault is one line inside its section
# and replaces whatever value is there; in a list it is the first entry's, found from the section's own line through the first line of that kind.
# removed is a list that a tree may hold without an entry: in a seed, the tree a new catalogue starts from, its line reads removed: [] (Req 7.39; task 35.3), and
# a list without an entry holds no line of an entry to change. So the three assertions at removed do not build on what the tree's own list holds: they start from
# with_entry (below), this repository's policy file in which a line removed: [] has become the key and one made-up entry under it. Each of the three is then one
# line changed or added in a copy of that file, under its helper's own check, as every other fault of this case is.
# scripts/definition-lib.sh's active_definitions refuses an entry that is no text, by name
not_admitted "a number where a definition's name belongs fails naming active_set.0" '/^active_set:$/,/^[a-z]/ { /^active_set:$/,/^  - / s/^  - .*/  - 42/ }' active_set.0 1
# with_entry: the made-up entry stands on four lines, as an entry of the list is written, so the edits below find its lines as they find a real entry's. Where the
# list holds entries, no line reads removed: [] and with_entry is the policy file byte for byte: the faults are then the first real entry's, as they always were.
# A list that is empty and written another way, removed: [ ] for one, gets no entry, and each of the three then fails under its own name, its helper saying that
# the line did not go in. POLICY in front of a call lasts for that call alone: fresh, which the helper calls, then hands out a copy of with_entry
with_entry=$(mktemp)
sed 's|^removed: \[\]$|removed:\n  - definition: gone-app\n    repository: ghcr.io/example/dhc/gone-app\n    date: 2026-01-01\n    reason: made up, so that the list holds an entry|' "$REPO/catalogue-policy.yaml" > "$with_entry"
# definition-lib.sh's removed_pairs asks an entry for its four keys by name and refuses one it does not know
POLICY="$with_entry" misspelled "repositry for repository in the first removed entry fails twice by name: removed.0.repositry unexpected, removed.0.repository missing" '/^removed:$/,/^[a-z]/ { /^removed:$/,/^    repository:/ s/^    repository:/    repositry:/ }' removed.0.repositry removed.0.repository
# the parser makes a date of 2026-11-08 written bare and text of these words. removed_pairs takes the day with or without its quotes, and yamale has one validator
# for a date and another for text: a schema that admits both names this fault once for each, so the ::error lines are not counted
POLICY="$with_entry" not_admitted "a removed entry's date written in words fails naming removed.0.date" '/^removed:$/,/^[a-z]/ { /^removed:$/,/^    date:/ s/^    date: .*/    date: 8 November 2026/ }' removed.0.date ''
# the map is written {} today, so the fault is that line with one entry in it, keyed by a definition's name. definition-lib.sh's proof_entries refuses the kind by
# name: chart and none are the two it implements. One fault, one violation: a schema that writes the two kinds as two shapes names this one three times
not_admitted "a proof of kind smoke, neither chart nor none, fails naming proofs.hardened-app.kind" 's/^proofs: .*/proofs: {hardened-app: {kind: smoke}}/' proofs.hardened-app.kind 1
# the number without its unit is a number to the parser; scripts/lint-compat.sh refuses all but whole days written as <n>d
not_admitted "a compat ceiling without its unit fails naming compat_ceiling" 's/^compat_ceiling: .*/compat_ceiling: 92/' compat_ceiling 1
# scripts/epss-lookup.sh asks this address: it refuses a missing or an empty one and does not judge the form. So the form is the schema's own rule, and it is
# first-epss's own (case 13): an https:// address. The scheme is the one thing wrong with this one. Not cisa-kev, the alias of triage.kev_feed
not_admitted "a feed whose address is http://, no https:// address and no image reference, fails naming feeds.first-epss" '/^feeds:$/,/^[a-z]/ s|^  first-epss: .*|  first-epss: http://api.first.org/data/v1/epss|' feeds.first-epss 1
# scripts/triage-policy.sh reads a missing gating as false, so the misspelled switch is off without a word, whatever it says
misspelled "gatting for gating in consumers fails twice by name: consumers.gatting unexpected, consumers.gating missing" '/^consumers:$/,/^[a-z]/ s/^  gating:/  gatting:/' consumers.gatting consumers.gating
# the first entry of consumers.list, whatever it names; triage-policy.sh refuses a flag that is no boolean without naming the entry
not_admitted "a word that is no boolean for a consumer's authoritative fails naming consumers.list.0.authoritative" '/^consumers:$/,/^[a-z]/ { /^  list:$/,/^      authoritative: / s/^      authoritative: .*/      authoritative: maybe/ }' consumers.list.0.authoritative 1
# scripts/lint-governance-policy.sh refuses a declaration without the ruleset's name
misspelled "rulset for ruleset in governance fails twice by name: governance.rulset unexpected, governance.ruleset missing" '/^governance:$/,/^[a-z]/ s/^  ruleset:/  rulset:/' governance.rulset governance.ruleset
# the two assertions below are green before the sections are typed. Each is here to refuse a schema stricter than its reader, and each was seen failing against
# such a schema in a fake repository (slice 1.9).
# proofs holds no entry today, so nothing in the file holds a schema to an entry's shape. This one is what proof_entries takes for a declared gap: the kind none
# with its reason. A schema whose entry does not name reason refuses it. Whether the definition is active and no chart deploys it is for the readers to say
name="a proof of kind none with its reason passes: an entry of proofs in the shape its reader takes"
fresh
if edit "$name" 's/^proofs: .*/proofs: {hardened-app: {kind: none, reason: "the chart follows the first publish"}}/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi
# served_by is the one field of a removed entry that the file does not hold today: removed_pairs takes it with the one value upstream, for a repository that is
# upstream's in a fork (its header). A schema written from today's entry refuses it as a field it does not name. The entry is written on one line, as a flow map,
# and goes into a copy of with_entry (above) right behind the key's line, before the entry that is there: a line put behind removed: [] is a file that does not parse
added='  - {definition: old-app, repository: ghcr.io/example/dhc/old-app, date: 2026-01-01, reason: upstream serves it, served_by: upstream}'
POLICY="$with_entry" added_passes "an added removed entry marked served_by: upstream passes: the one optional field its reader names" "s|^removed:\$|&\\n$added|" "$added"

# 11: verification.rekor, the transparency log's address (task 21.3): a plain key of verification, beside issuer, that the schema requires and holds to issuer's
# rule, an https:// address. An address that is not https:// fails naming the key, and so does a file without the key, as a required field that is missing;
# another log with an https:// address passes.
# Each fault is one line inside verification, found whatever address is there. The line carries no anchor: one fault, one violation, and the ::error lines are counted.
# the scheme is the one thing wrong with this address, as with the issuer's in case 8
not_admitted "a transparency log whose address is not https:// fails naming verification.rekor" '/^verification:/,/^[a-z]/ s|^  rekor: .*|  rekor: http://rekor.sigstore.dev|' verification.rekor 1
# the key gone. edit wants a line changed and not a line taken out, so the key's line is emptied: to yamale's parser an empty line is no key. A key that is only
# missing is one violation where a misspelled one is two, so misspelled does not fit: the annotation wanted is the key's own, from its start through yamale's
# reason behind the path, the reason misspelled asks for
name="a verification section without its log's address fails by name: verification.rekor missing"
missing="::error file=catalogue-policy.yaml::lint-policy-schema: verification.rekor: Required field missing"
fresh
if edit "$name" '/^verification:/,/^[a-z]/ s|^  rekor: .*||'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  if ! one_line "$out" "$missing" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$missing' and holds 'Req 7.12'" "$out"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one key missing, one violation" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi
# this assertion is here to refuse a schema that names the public log as the key's only value: such a schema passes the two refusals above, and a fork with its
# own log, the point of the key, is then refused. It was seen failing against such a schema in a fake repository (slice 1.1 of task 21.3)
name="another log with an https:// address passes: verification.rekor is a fork's to set"
fresh
if edit "$name" '/^verification:/,/^[a-z]/ s|^  rekor: .*|  rekor: https://rekor.example.org|'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

# 12: a workflow's env, the declaration of a workflow file's top-level env: block (task 21.3): a key of a workflow's shape that may be left out, absent meaning
# none, and that holds a map of variable names to text. A workflow with a well-formed env passes; an env that is no map fails by its path, and a variable whose
# value is no text fails by the variable's own path.
# No declaration of this repository's is changed: each assertion adds a workflow of its own, example.yml, on one line as a flow map, the way docs.yaml is added
# in case 9. So the case holds whatever the seven declarations come to carry: an env line put into a block that declares an env already is a key written twice,
# of which the parser keeps the last without a word. Without its env the line passes, as docs.yaml does, so the env is the one thing judged
added='  example.yml: {schedule: null, permissions: {contents: read}, env: {EXAMPLE_DB_REPOSITORY: "ghcr.io/example/db:2"}}'
added_passes "an added workflow whose env maps a variable's name to its text passes: env is a key the shape of a workflow names" "s|^workflows:\$|&\\n$added|" "$added"
# a list of names, the way a dispatch input's options are written, where the block is a map. yamale refuses a key the schema does not name by this same path,
# so added_not_admitted asks for more than the path: a reason that is not the one of an unexpected element
added='  example.yml: {schedule: null, permissions: {contents: read}, env: [EXAMPLE_DB_REPOSITORY]}'
added_not_admitted "a workflow whose env is a list and no map fails naming workflows.example.yml.env, as a value and not as a key the schema does not name" "s|^workflows:\$|&\\n$added|" "$added" workflows.example.yml.env
# a variable is an entry of env, so its name stands in the path
added='  example.yml: {schedule: null, permissions: {contents: read}, env: {EXAMPLE_DB_REPOSITORY: [ghcr.io/example/db]}}'
added_not_admitted "a variable whose value is a list and no text fails naming workflows.example.yml.env.EXAMPLE_DB_REPOSITORY" "s|^workflows:\$|&\\n$added|" "$added" workflows.example.yml.env.EXAMPLE_DB_REPOSITORY
# a bare 3 is a number to the parser and no text. In a declaration a number is written in quotes, as the schema already asks of a dispatch input's options
added='  example.yml: {schedule: null, permissions: {contents: read}, env: {EXAMPLE_RETRIES: 3}}'
added_not_admitted "a variable whose value is a bare number fails naming workflows.example.yml.env.EXAMPLE_RETRIES: a number is written in quotes" "s|^workflows:\$|&\\n$added|" "$added" workflows.example.yml.env.EXAMPLE_RETRIES

# 13: the four feeds by name (task 21.3): feeds is a fixed map of four named keys, cisa-kev, first-epss, trivy-db and grype-db, each with its own address form:
# an https:// address for three of them and, for trivy-db, an image reference without a scheme. Until this task feeds was a map keyed by a feed's name, with one
# rule for every address. A script asks for a feed by name now: scripts/epss-lookup.sh reads feeds.first-epss and refuses at run time when it is missing, and
# that run is the daily rescan. So a feed's name is no data any more, as a grade's is none in case 7, and a fault in it fails on the pull request: a misspelled
# feed fails twice by name, a feed gone fails as a required field that is missing, a fifth feed fails as a key the schema does not name, and an address in
# another feed's form fails naming its own key. Each fault is one line inside feeds.
# each of the four, with the underscore that kev_feed and fail_closed are written with. The feed is the start of its line and the edit changes the name alone:
# an anchor or an alias behind the name stays where it is, so the copy parses
for key in cisa-kev first-epss trivy-db grype-db; do
  wrong="${key/-/_}"
  misspelled "$wrong for $key among the feeds fails twice by name: feeds.$wrong unexpected, feeds.$key missing" "/^feeds:\$/,/^[a-z]/ s/^  $key:/  $wrong:/" "feeds.$wrong" "feeds.$key"
done
# a feed gone: its line emptied, as verification.rekor's is in case 11, and the annotation wanted is the key's own with yamale's reason behind the path: one key
# missing, one violation. cisa-kev's line holds an alias, and the anchor it leaves behind at triage.kev_feed parses without it. Not trivy-db: its line carries
# the anchor that workflows.build.yml.env and workflows.rescan.yml.env alias, so a copy without the line does not parse and nothing is judged (case 3). grype-db's
# line comes to carry one as well, once a workflow's env declares grype's address as its alias, so that line is not built on either. That those two are required
# is held by their misspelling above, where the line stays and the name the schema asks for is gone
for key in first-epss cisa-kev; do
  name="a feeds section without $key fails by name: feeds.$key missing"
  missing="::error file=catalogue-policy.yaml::lint-policy-schema: feeds.$key: Required field missing"
  fresh
  if edit "$name" "/^feeds:\$/,/^[a-z]/ s|^  $key: .*||"; then
    out=$("$LINT" "$SB" 2>&1); rc=$?
    errors=$(grep -c '^::error' <<<"$out")
    if ! one_line "$out" "$missing" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$missing' and holds 'Req 7.12'" "$out"
    elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one key missing, one violation" "$out"
    else expect "$name" 1 "$rc" "$out"; fi
  fi
done
# a fifth feed without its schema line. This is the reverse of a guard that case 10 held until task 21.3, "an added feed with an https:// address passes: a new
# entry of feeds needs no schema line". What changed: a script asks for a feed by name now, so the schema names the feeds, and a new feed needs its schema line,
# as every other new key does. The address is well-formed, so the one violation is the key, which yamale names as an unexpected element. The fault is a line
# added right behind the feeds: line, under the two checks of added_passes: the copy differs from the policy file by that one added line and by no other, and no
# other line of the copy starts as the added one does; if not, the assertion fails saying so and the script is not run
name="a fifth feed without its schema line fails by name: feeds.nvd-api unexpected"
added='  nvd-api: https://services.nvd.nist.gov/rest/json/cves/2.0'
unexpected="::error file=catalogue-policy.yaml::lint-policy-schema: feeds.nvd-api: Unexpected element"
fresh; copy="$SB/catalogue-policy.yaml"
sed "s|^feeds:\$|&\\n$added|" "$copy" > "$copy.added"; delta=$(diff "$copy" "$copy.added"); mv "$copy.added" "$copy"
alike=$(awk -v start="${added%%:*}:" 'index($0, start) == 1 { n++ } END { print n + 0 }' "$copy")
if [ "$(grep -c '^[<>]' <<<"$delta")" -ne 1 ] || ! grep -qxF -- "> $added" <<<"$delta"; then
  fail "$name" "the feed did not go in: the copy must differ from the policy file by the one added line '$added' and by no other; fix the insertion in this case, the script was not run on it" "$(head -n 12 <<<"$delta")"
elif [ "$alike" -ne 1 ]; then
  fail "$name" "the feed is not new: $alike lines of the copy start with '${added%%:*}:', wanted the added one alone; add a feed the policy file does not hold, the script was not run on it"
else
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  if ! one_line "$out" "$unexpected" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$unexpected' and holds 'Req 7.12'" "$out"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one key the schema does not name, one violation" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi
# each feed has its own address form, where one rule admitted both forms for every feed. This is the EPSS address without its scheme: a host, a slash and a
# path, which is an image reference to the rule trivy-db's is held to. epss-lookup.sh hands the value to curl as it is, so the scheme is held here or nowhere
not_admitted "an EPSS address without its scheme, the form of an image reference, fails naming feeds.first-epss" '/^feeds:$/,/^[a-z]/ s|^  first-epss: .*|  first-epss: api.first.org/data/v1/epss|' feeds.first-epss 1
# the same fault at grype-db. The edit keeps an anchor where the line carries one and puts none in: the line carries none today and comes to carry one (above).
# Its aliases are then entries of a workflow's env, which is held to plain text and to no form, so with them or without the one ::error line is feeds.grype-db's
not_admitted "a grype database address without its scheme fails naming feeds.grype-db" '/^feeds:$/,/^[a-z]/ s|^\(  grype-db: \(&[a-z_]* \)*\).*|\1grype.anchore.io/databases|' feeds.grype-db 1
# the reverse at trivy-db: its reference with https:// in front, the scheme being the one thing wrong with it. The anchor stays on the line: the aliases at
# workflows.build.yml.env.TRIVY_DB_REPOSITORY and workflows.rescan.yml.env.TRIVY_DB_REPOSITORY need it, or the file does not parse. The address arrives there
# too, and there it is text as any other, which a workflow's env admits: those two keys must not be named, so the ::error lines are counted and one is wanted
not_admitted "an https:// address where trivy-db's image reference belongs fails naming feeds.trivy-db and no env entry that aliases it" '/^feeds:$/,/^[a-z]/ s|^  trivy-db: &trivy_db .*|  trivy-db: \&trivy_db https://ghcr.io/aquasecurity/trivy-db:2|' feeds.trivy-db 1

# 14: the form of verification.registry, the registry namespace (task 21.4): a host, an optional port and path segments, with no scheme, no white space, no empty
# segment and no closing slash. Until this task the key admitted any text that is not empty. Its readers build on the form and judge none of it: a definition's
# image is held to this value followed by a slash, and scripts/check-visibility.sh takes for the host what stands before the value's first slash. So the form is
# the schema's own rule, as an address's is in case 8: a namespace outside it fails on the pull request naming the key, and a registry on a port passes.
# Each fault is one line inside verification and replaces whatever namespace is there, with a fork's namespace, ghcr.io/acme/dhc, that has one thing wrong with
# it. The line carries no anchor: one fault, one violation, and the ::error lines are counted.
# the scheme is the one thing wrong with this one: check-visibility.sh would take https: for the host
not_admitted "a registry namespace with a scheme, https://, fails naming verification.registry" '/^verification:/,/^[a-z]/ s|^  registry: .*|  registry: https://ghcr.io/acme/dhc|' verification.registry 1
# with the slash a definition is held to behind it, this value is a prefix that ends in two slashes, and no definition's image begins with that
not_admitted "a registry namespace with a closing slash fails naming verification.registry" '/^verification:/,/^[a-z]/ s|^  registry: .*|  registry: ghcr.io/acme/dhc/|' verification.registry 1
# a blank between two segments, which the parser keeps: the value is one text to it, and no image's address holds a blank
not_admitted "a registry namespace with white space inside fails naming verification.registry" '/^verification:/,/^[a-z]/ s|^  registry: .*|  registry: ghcr.io/acme /dhc|' verification.registry 1
# the segment acme with nothing in it: two slashes in a row, as the closing slash gives at the end, here in the middle of the value
not_admitted "a registry namespace with an empty segment, two slashes in a row, fails naming verification.registry" '/^verification:/,/^[a-z]/ s|^  registry: .*|  registry: ghcr.io//dhc|' verification.registry 1
# this assertion is green before the key is held to a form. It is here to refuse a schema stricter than the rule: a pattern written from today's value, with
# ghcr.io for the host or with a host that carries no port, passes the four refusals above, and a fork that publishes to its own registry is then refused.
# It was seen failing against each of the two in a fake repository (slice 1.1 of task 21.4)
name="a registry on a port with two path segments passes: verification.registry is a fork's to set"
fresh
if edit "$name" '/^verification:/,/^[a-z]/ s|^  registry: .*|  registry: registry.example:5000/acme/dhc|'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi

# 15: the runner, the machine a job runs on (task 21.5): a top-level key that the schema requires and that names the runner of every job, and, in a job's entry
# under workflows.<file>.jobs, the job's own runs-on, for a job that runs elsewhere. Both are written as GitHub takes a workflow's runs-on: one label, a list of
# labels, or a group written as a map of group and, where it wants them, labels. Until this task a job's entry held its permissions, required, and nothing else.
# scripts/lint-workflow-policy.sh comes to hold each job's runs-on equal to the runner declared for it and judges no value, as it judges no permission (case 9),
# so the form is the schema's own rule: a runner that is gone, a number, an empty list or an empty text fails naming runner; each of the three forms passes,
# there and at a job's runs-on; and a number at a job's runs-on fails naming it.
# Each fault at runner is one line, the top-level runner: line, and replaces whatever runner is there. A key that admits three forms is written with any(), and
# yamale prints one line for each form the value is not, as it does for a dispatch input's default, so the ::error lines are not counted.
# the key gone: its line emptied, as a feed's is in case 13; to yamale's parser an empty line is no key, and the annotation at runner is a required field that is
# missing. Without the key no job has a runner declared for it, so the file is refused by name before a job is compared
not_admitted "a policy file without its runner fails naming runner, a required field that is missing" 's/^runner: .*//' runner ''
# none of these three names a machine: a bare 3 is a number to the parser and no label, and the list and the text are empty
not_admitted "a runner that is a bare number fails naming runner" 's/^runner: .*/runner: 3/' runner ''
not_admitted "a runner that is an empty list fails naming runner" 's/^runner: .*/runner: []/' runner ''
not_admitted "a runner that is an empty text fails naming runner" 's/^runner: .*/runner: ""/' runner ''
# one label is the policy file's own runner, ubuntu-latest, which case 1 passes. Each of the other two forms replaces it here: a list of labels, the way a fork on
# machines of its own writes them, and a group with its labels
name="a runner written as a list of labels passes: [self-hosted, linux], a fork on machines of its own"
fresh
if edit "$name" 's/^runner: .*/runner: [self-hosted, linux]/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi
name="a runner written as a group with its labels passes: {group: acme-runners, labels: [linux]}"
fresh
if edit "$name" 's/^runner: .*/runner: {group: acme-runners, labels: [linux]}/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi
# this assertion guards against a schema stricter than GitHub, as case 14's last assertion guards the registry: GitHub takes a group without labels, so a schema
# that asks for labels would refuse a fork that runs on a group alone. Like every assertion of this case it failed at slice 1.1 of task 21.5, before the policy
# file held a runner: line
name="a runner written as a group alone, without labels, passes: {group: acme-runners}"
fresh
if edit "$name" 's/^runner: .*/runner: {group: acme-runners}/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi
# this assertion too guards against a schema stricter than GitHub, as the one above guards the group alone: GitHub takes labels as one label or a list, and its
# documentation's own example of a group writes one bare label, {group: ubuntu-runners, labels: ubuntu-20.04-16core}; a schema that asks for a list refuses a fork
# that copies it. It was seen failing against the schema of slice 1.1, which held labels to a list (slice 1.1b of task 21.5)
name="a runner written as a group with one bare label passes: {group: acme-runners, labels: linux}, the form of GitHub's own example"
fresh
if edit "$name" 's/^runner: .*/runner: {group: acme-runners, labels: linux}/'; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
  elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
  else expect "$name" 0 "$rc" "$out"; fi
fi
# at a job's runs-on, each assertion puts ONE job's entry into build.yml's jobs map, on one line as a flow map, right behind build.yml's own jobs: line: the
# section holds a second one, rescan.yml's, so the insertion is anchored to build.yml's block and goes in once. The jobs are changes and gate, two jobs of
# build.yml that its declaration does not name, so each line is a new entry and no key written twice. No line put in starts with jobs: or runs-on: of its own:
# the helpers count every line of the file that starts as the added one does, and e2e.yml's entry comes to hold a runs-on: line (slice 1.3)
into_build_jobs='/^workflows:/,/^[a-z]/ { /^  build\.yml:$/,/^  [^ #]/ s|^    jobs:$|&\n'
# a label alone and no permissions: an entry that holds a runner and nothing else, the shape e2e's job comes to have (slice 1.3), where until this task an entry
# without permissions failed as a required field that is missing
added='      changes: {runs-on: ubuntu-latest}'
added_passes "a job's entry that holds a runner alone, one label and no permissions, passes: workflows.build.yml.jobs.changes" "$into_build_jobs$added| }" "$added"
# a list of labels beside permissions: an entry with both, as a job with a block of its own that runs elsewhere would have
added='      gate: {runs-on: [self-hosted, linux], permissions: {contents: read}}'
added_passes "a job's entry with a list of labels beside its permissions passes: workflows.build.yml.jobs.gate" "$into_build_jobs$added| }" "$added"
# the third form at a job: a group with its labels
added='      changes: {runs-on: {group: acme-runners, labels: [linux]}}'
added_passes "a job's runner written as a group with its labels passes: workflows.build.yml.jobs.changes" "$into_build_jobs$added| }" "$added"
# a bare number at a job's runs-on fails naming it, as a value and not as a key the schema does not name: a job's runner is typed as runner is, and not left to
# any value. yamale prints one line for each form the value is not, as at runner, so added_not_admitted, which wants exactly one ::error line, does not fit.
# Its other checks are written out here: the copy differs from the policy file by the one added line and by no other, no other line starts as that one does,
# and the key's annotation holds Req 7.12 and is no unexpected element. In place of the count, every ::error line is that key's, so the fault is judged at its key
# and nowhere else. yamale writes the line of a shape the schema includes with a blank before the colon, so the key's lines start either way
name="a job's runner that is a bare number fails naming workflows.build.yml.jobs.changes.runs-on, as a value and not as a key the schema does not name"
added='      changes: {runs-on: 3}'
at="::error file=catalogue-policy.yaml::lint-policy-schema: workflows.build.yml.jobs.changes.runs-on"
fresh; copy="$SB/catalogue-policy.yaml"
sed "$into_build_jobs$added| }" "$copy" > "$copy.added"; delta=$(diff "$copy" "$copy.added"); mv "$copy.added" "$copy"
alike=$(awk -v start="${added%%:*}:" 'index($0, start) == 1 { n++ } END { print n + 0 }' "$copy")
if [ "$(grep -c '^[<>]' <<<"$delta")" -ne 1 ] || ! grep -qxF -- "> $added" <<<"$delta"; then
  fail "$name" "the fault did not go in: the copy must differ from the policy file by the one added line '$added' and by no other; fix the insertion in this case, the script was not run on it" "$(head -n 12 <<<"$delta")"
elif [ "$alike" -ne 1 ]; then
  fail "$name" "the entry is not new: $alike lines of the copy start with '${added%%:*}:', wanted the added one alone; add an entry the policy file does not hold, the script was not run on it"
else
  out=$("$LINT" "$SB" 2>&1); rc=$?
  elsewhere=$(awk -v a="$at: " -v b="$at : " '/^::error/ && index($0, a) != 1 && index($0, b) != 1 { n++ } END { print n + 0 }' <<<"$out")
  if ! one_line "$out" "$at: " "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$at: ' and holds 'Req 7.12'" "$out"
  elif one_line "$out" "$at: Unexpected element"; then fail "$name" "exit=$rc; the line of 'workflows.build.yml.jobs.changes.runs-on' says 'Unexpected element': the key is refused as one the schema does not name, its value was not judged" "$out"
  elif [ "$elsewhere" -ne 0 ]; then fail "$name" "exit=$rc; $elsewhere line(s) start with '::error' and name another key: one fault, its violations at its own key" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi

# 16: the product record (task 21.6): a top-level key that the schema requires, a map keyed by an active definition's name, each entry a record of exactly two
# keys: kind, one of compile-from-source and tarball-repackage, the manual's words for an archetype and the owner's answer of 2026-12-11 to the track's first
# open question, and origin_proof, one of signed-tag, signed-commit and cross-origin-checksum, the three classes of AUTHENTICITY_CLASSES in
# scripts/definition-lib.sh. The schema judges the record's form and nothing else: which definitions have a record, and whether a kind fits its definition's
# source, scripts/lint-products.sh comes to judge (slices 1.2 to 1.7), as at proofs a reader judges whether a proof's definition is active (case 10). So a file
# without the section fails by name, a kind or a proof the schema does not name fails at its key, a record without either key fails naming the key that is
# missing, a key beside the two fails as one the shape does not name, and a new record of either kind passes. The policy file's own records pass in case 1.
# Each fault is one line inside products, the first record there whatever its definition's name, so the case runs in a catalogue of any images (Req 7.24). It
# is written on one line as a flow map and replaces the record that is there with one that has one thing wrong with it: one fault, one violation, and the
# ::error lines are counted. Where no record is found the name is empty, no line is changed and edit fails the case.
first=$(sed -n '/^products:$/,/^[a-z]/ s/^  \([^ :#][^ :#]*\): .*/\1/p' "$REPO/catalogue-policy.yaml" | head -n 1)
record_line="/^products:\$/,/^[a-z]/ s/^  $first: .*/  $first:" # the start of each fault's sed expression, the faulty record comes behind it
# the section's key misspelled, products: to prodcuts:. A file without the section is held this way: the section is many lines and edit changes one, so its
# key's line is the one changed, and the key the schema asks for is then missing beside the one it does not name
misspelled "prodcuts for products fails twice by name: prodcuts unexpected, products missing" 's/^products:/prodcuts:/' prodcuts products
# vendor-tarball is RFC 0003's sketch word for grafana's kind, which the owner did not take: the word that comes to mind first is the one to refuse. A kind the
# code does not know is a refusal on the pull request and never a silent pass (FR-3), and the lint comes to refuse it again by the definition's name, as it runs alone too
not_admitted "a kind the schema does not name, vendor-tarball, fails naming products.$first.kind" "$record_line {kind: vendor-tarball, origin_proof: cross-origin-checksum}/" "products.$first.kind" 1
# signed-blob reads like a proof of origin and is none of the three classes, so no script that reads a definition's class knows what to verify for it
not_admitted "a proof of origin the schema does not name, signed-blob, fails naming products.$first.origin_proof" "$record_line {kind: tarball-repackage, origin_proof: signed-blob}/" "products.$first.origin_proof" 1
# a record without one of its two keys, the other written with a value the schema names. Both are required: without its kind a record says nothing of how a new version
# is noticed, and without its proof nothing of how the origin is checked. A key that is only missing is one violation where a misspelled one is two, so
# misspelled does not fit, as in case 11: the annotation wanted is the key's own, from its start through yamale's reason behind the path
for key in kind origin_proof; do
  if [ "$key" = kind ]; then record='{origin_proof: cross-origin-checksum}'; else record='{kind: tarball-repackage}'; fi
  name="a product record without its $key fails by name: products.$first.$key missing"
  missing="::error file=catalogue-policy.yaml::lint-policy-schema: products.$first.$key: Required field missing"
  fresh
  if edit "$name" "$record_line $record/"; then
    out=$("$LINT" "$SB" 2>&1); rc=$?
    errors=$(grep -c '^::error' <<<"$out")
    if ! one_line "$out" "$missing" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$missing' and holds 'Req 7.12'" "$out"
    elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one key missing, one violation" "$out"
    else expect "$name" 1 "$rc" "$out"; fi
  fi
done
# track: maintenance-line is the update track of RFC 0003's sketch, the line grafana rides. The owner's choice A of 2026-12-11: a record holds its kind and its
# proof of origin and nothing else, and the Renovate rules that say who approves an update stay in renovate.json5 (option B, generating them from the record,
# was not taken). So a third key fails as one the shape of a record does not name. yamale's reason behind the path is asserted, and not the path alone, so
# not_admitted does not fit: a schema that named track with words of its own would refuse maintenance-line at the same path, and hold a track in the record
name="a product record that holds a track fails naming products.$first.track, a key the shape of a record does not name"
unexpected="::error file=catalogue-policy.yaml::lint-policy-schema: products.$first.track: Unexpected element"
fresh
if edit "$name" "$record_line {kind: tarball-repackage, origin_proof: cross-origin-checksum, track: maintenance-line}/"; then
  out=$("$LINT" "$SB" 2>&1); rc=$?
  errors=$(grep -c '^::error' <<<"$out")
  if ! one_line "$out" "$unexpected" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$unexpected' and holds 'Req 7.12'" "$out"
  elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one key the shape does not name, one violation" "$out"
  else expect "$name" 1 "$rc" "$out"; fi
fi
# these two assertions are here to refuse a schema that names today's seven definitions as its keys: a new definition would then need a schema line, and a map
# keyed by data needs none, as at proofs. Like every assertion of this case they failed at slice 1.1 of task 21.6, before the policy file held a products: line.
# Each puts ONE record right behind the products: line, on one line as a flow map, under a name the policy file does not hold, one record of each kind, so that
# each kind's word passes under a name the schema has never seen. drill-app left the tree (removed lists it), so its record is one the lint comes to refuse by
# name (slice 1.3): the schema does not know the active set, the lint does
added='  drill-app: {kind: compile-from-source, origin_proof: signed-commit}'
added_passes "an added record of kind compile-from-source with signed-commit passes: a new entry of products needs no schema line" "s|^products:\$|&\\n$added|" "$added"
added='  vendor-app: {kind: tarball-repackage, origin_proof: cross-origin-checksum}'
added_passes "an added record of kind tarball-repackage with cross-origin-checksum passes: a new entry of products needs no schema line" "s|^products:\$|&\\n$added|" "$added"

# 17: the smoke check (task 17.5): a top-level map keyed by a definition's name, as products is, each entry the start that the definition's image is put through
# once before it is published (Req 5.13): text, the text the start must print, ${VERSION} standing for the definition's version; args, a list of strings, empty or
# left out; and entrypoint, a list of strings, written only where the image's own must be replaced. A check without its text names nothing the start must show, so
# text is required. Which definitions hold a check is for scripts/lint-smoke.sh to judge, as at products; the schema judges the form.
# The fault is an append, as in case 1: no pattern that could stop matching. It is the whole map, on one line as a flow map: valkey's start, its arguments, and no
# text. The policy file holds no smoke: section today; once it holds one, the appended map is a key written twice, of which yamale's parser keeps the last without
# a word, so the map judged is the fault's either way, and the line wanted can come from no other entry: a copy whose fault was not judged cannot pass. A key that
# is only missing is one violation, as in case 11: the annotation wanted is the key's own, from its start through yamale's reason behind the path
name="a smoke check without its text fails by name: smoke.valkey.text missing"
missing="::error file=catalogue-policy.yaml::lint-policy-schema: smoke.valkey.text: Required field missing"
fresh; printf 'smoke: {valkey: {args: [--version]}}\n' >> "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
errors=$(grep -c '^::error' <<<"$out")
if ! one_line "$out" "$missing" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$missing' and holds 'Req 7.12'" "$out"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one key missing, one violation" "$out"
else expect "$name" 1 "$rc" "$out"; fi
# an empty text is found in every output, so a check that holds one passes the start whatever the image printed, an error included (FR-3; Req 5.12, 5.13).
# The fault is appended as above, the text written '' and nothing else wrong with the entry. The annotation wanted is the key's own, from its start through the
# colon behind its path, holding Req 7.12, as not_admitted asks of runner's empty text in case 15: yamale's words for the reason are not asserted. yamale names a
# key its schema does not know by the same path, as an unexpected element, so that reason is refused, as added_not_admitted refuses it: the value must be judged
name="a smoke check whose text is empty fails naming smoke.valkey.text: an empty text is found in every output"
at="::error file=catalogue-policy.yaml::lint-policy-schema: smoke.valkey.text: "
fresh; printf "smoke: {valkey: {args: [--version], text: ''}}\n" >> "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
errors=$(grep -c '^::error' <<<"$out")
if ! one_line "$out" "$at" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$at' and holds 'Req 7.12'" "$out"
elif one_line "$out" "${at}Unexpected element"; then fail "$name" "exit=$rc; the line of 'smoke.valkey.text' says 'Unexpected element': the key is refused as one the schema does not name, its value was not judged" "$out"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one fault, one violation" "$out"
else expect "$name" 1 "$rc" "$out"; fi
# a text of blanks alone is found in any output that holds blanks, so it passes the start as an empty text does, and the schema refuses it so that no reader
# needs to (FR-3; Req 5.12, 5.13). The fault is three spaces and no line break, so yamale's reason stays on one line; the same annotation is wanted as above
name="a smoke check whose text is blanks alone fails naming smoke.valkey.text: blanks are found in any output that holds them"
fresh; printf "smoke: {valkey: {args: [--version], text: '   '}}\n" >> "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
errors=$(grep -c '^::error' <<<"$out")
if ! one_line "$out" "$at" "Req 7.12"; then fail "$name" "exit=$rc; no line starts with '$at' and holds 'Req 7.12'" "$out"
elif one_line "$out" "${at}Unexpected element"; then fail "$name" "exit=$rc; the line of 'smoke.valkey.text' says 'Unexpected element': the key is refused as one the schema does not name, its value was not judged" "$out"
elif [ "$errors" -ne 1 ]; then fail "$name" "exit=$rc; $errors lines start with '::error', wanted 1: one fault, one violation" "$out"
else expect "$name" 1 "$rc" "$out"; fi
# a check may replace the image's entrypoint. grafana's needs to (the spec's table, FR-3): its image's own entrypoint is grafana server, and --version given to
# that starts the server, so the check starts grafana with --version in its place. The entry is grafana's check as the table writes it, appended as above.
# added_passes does not fit: it puts an entry behind the map's own line and refuses a second line that starts as the added one does, and the map's line is
# smoke: {} today and comes to hold the seven checks (slice 1.10). So the appended map is a key written twice, and a pass alone does not show it was judged:
# before the schema named entrypoint this assertion failed naming smoke.grafana.entrypoint as an unexpected element (slice 1.1d), the appended map's own key
name="a smoke check that replaces the image's entrypoint passes: grafana's, entrypoint [grafana] with args [--version]"
fresh; printf "smoke: {grafana: {entrypoint: [grafana], args: [--version], text: 'grafana version \${VERSION}'}}\n" >> "$SB/catalogue-policy.yaml"
out=$("$LINT" "$SB" 2>&1); rc=$?
if ! one_line "$out" "lint-policy-schema: "; then fail "$name" "exit=$rc; no line starts with 'lint-policy-schema: '" "$out"
elif grep -qF -- "::error" <<<"$out"; then fail "$name" "exit=$rc; an ::error line where the file passes" "$out"
else expect "$name" 0 "$rc" "$out"; fi

# 18: the secrets and the environments a workflow names (task 32.2): three keys of the workflows section, each of which may be left out. A workflow's secrets
# lists the repository's secrets that its jobs name. A job's entry holds environment, the environment the job names, and secrets, the secrets of that
# environment that the job names. scripts/lint-workflow-policy.sh comes to hold the three to what the workflow files name; the form is the schema's own rule:
# a secret's name is capitals, digits and underscores with no digit first, a list of them is a list, and an environment's name is text that is not empty.
# This is ONE case under one name, and its four steps run in order: a step runs only when the step before it answered ok, and the first answer that is no ok
# is shown under the case's name, so the suite counts one line for the case. Each step is an assertion of case 12's kind: it puts ONE workflow of its own,
# example.yml, right behind the workflows: line, on one line as a flow map, so no declaration of this repository's is changed, and the helper refuses a copy
# that the line did not go into. The helper runs in a command substitution, where its own ok or FAIL line is the step's answer and is not counted.
name="a workflow's secrets, a job's environment and a job's secrets are keys the schema names and holds to a form: valid they pass; a name that ends in lower case, an empty environment and a job's secrets that is no list each fail naming their key"
# step 1, the three keys in valid form, the job's entry holding the two of them and nothing else. Before the schema named them this step failed with each of
# the three as an unexpected element (slice 0 of task 32.2). The workflow's two names hold what the rule admits beside capitals, a digit behind the first
# character and an underscore first, so that a schema stricter than the rule fails here: it was seen failing in a fake repository against a pattern of
# capitals and underscores alone, and against one that asks for a capital first
added='  example.yml: {schedule: null, permissions: {contents: read}, secrets: [EXAMPLE_TOKEN_2, _EXAMPLE], jobs: {deploy: {environment: example-env, secrets: [EXAMPLE_DEPLOY_KEY]}}}'
answer=$(added_passes "step 1 of 4: an added workflow that holds secrets and a job's entry of environment and secrets passes" "s|^workflows:\$|&\\n$added|" "$added")
# each of the three lines below is step 1's with one thing wrong in it: one fault, one violation, which added_not_admitted counts.
# step 2, a name that ends in lower case: it holds to the rule at its start, EXAMPLE_, and not behind it. A name in lower case throughout would fail at its
# first character, also under a pattern without its end anchor, which reads a name from its start and asks nothing of its end: such a pattern was seen passing
# this case in a fake repository while the name here was example_token. yamale names a list's entry by its index, counted from 0, as in case 5
added='  example.yml: {schedule: null, permissions: {contents: read}, secrets: [EXAMPLE_token], jobs: {deploy: {environment: example-env, secrets: [EXAMPLE_DEPLOY_KEY]}}}'
[[ "$answer" == "ok "* ]] && answer=$(added_not_admitted "step 2 of 4: a secret's name that ends in lower case fails naming workflows.example.yml.secrets.0" "s|^workflows:\$|&\\n$added|" "$added" workflows.example.yml.secrets.0)
# step 3, an environment written "", a text that names no environment
added='  example.yml: {schedule: null, permissions: {contents: read}, secrets: [EXAMPLE_TOKEN_2, _EXAMPLE], jobs: {deploy: {environment: "", secrets: [EXAMPLE_DEPLOY_KEY]}}}'
[[ "$answer" == "ok "* ]] && answer=$(added_not_admitted "step 3 of 4: a job's environment that is an empty text fails naming workflows.example.yml.jobs.deploy.environment" "s|^workflows:\$|&\\n$added|" "$added" workflows.example.yml.jobs.deploy.environment)
# step 4, one name written bare where the list belongs, which is text to the parser and no list
added='  example.yml: {schedule: null, permissions: {contents: read}, secrets: [EXAMPLE_TOKEN_2, _EXAMPLE], jobs: {deploy: {environment: example-env, secrets: EXAMPLE_DEPLOY_KEY}}}'
[[ "$answer" == "ok "* ]] && answer=$(added_not_admitted "step 4 of 4: a job's secrets that is one bare name and no list fails naming workflows.example.yml.jobs.deploy.secrets" "s|^workflows:\$|&\\n$added|" "$added" workflows.example.yml.jobs.deploy.secrets)
if [[ "$answer" == "ok "* ]]; then pass "$name"; else fail "$name" "$answer"; fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-policy-schema tests passed"
