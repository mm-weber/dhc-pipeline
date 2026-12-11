#!/usr/bin/env bash
# lint-products.sh [root]
#
# The validate-side check that holds every active definition to its product
# record (Req 7.16; task 21.6). catalogue-policy.yaml declares, under
# `products`, one record per active definition, keyed by its name: its kind,
# how its software arrives, and its proof of origin. Each kind brings its own
# Renovate rule that notices a new version and its own daily check that the
# software is genuine. Until the record the kind was written nowhere:
# scripts/lint-pins.sh guesses it from the shape of the source address, and
# no check held a definition to a kind whose rules see it. That is how
# grafana's pin sat at 13.0.4 while 13.1.1 shipped, its address matching no
# Renovate rule, and nothing failed (ADR 0002). This script reads the active
# set and the records in <root>/catalogue-policy.yaml, and the file
# <root>/image/<name>/image.yaml of each active definition, where root
# defaults to the repository this script sits in. The active set is read
# through active_definitions of definition-lib.sh, the scripts' one reader of
# it; the records and the definitions with python3 + PyYAML, not yq: the
# runner and the devcontainer ship different yq dialects (check-visibility.sh
# precedent).
#
# What it holds today: every active definition has its record, every record
# is an active definition's, every record of an active definition names a
# kind and a proof of origin this script knows, every such definition names a
# source address, every source address of it fits its record's kind, its
# value and its url: line both in the form the kind's Renovate rule reads,
# its record's kind admits its record's proof of origin, a class the kind's
# daily origin check verifies, and its `# authenticity:` comment states that
# same proof, as authenticity_class of definition-lib.sh reads it. A source
# address is the url of each file under contents.builds[].contents.files,
# every one and not the first; the home-url: and bug-report-url: lines are
# no source. The record follows the
# active set, as a functional proof does (Req 5.10): Renovate and the daily
# origin check reach active definitions alone, so a record for an inactive
# one would describe machinery nothing runs. A deactivation takes the record
# along, commented out where it stands; a comment is no record, and the
# records are read from the parsed file, where a comment is not. The
# record's form, its two keys and their words, is the schema's
# (catalogue-policy.schema.yaml, scripts/lint-policy-schema.sh), which
# refuses an unknown word at its key too; this script names it by the
# definition, since it runs alone as well.
# With what it cannot judge (below), these are all the rules of Req 7.16,
# slices 1.2 to 1.8 of task 21.6
# (conductor/tracks/product-record_20261211/plan.md).
#
# Exit 0 with one all-green line naming how many active definitions were
# held. Exit 1 with one annotation per active definition without its record,
# one per record of a definition outside the active set, and one per word a
# record of an active definition names that this script does not know, each
# naming the policy file, the definition and the criterion; and one per
# source address that does not fit its record's kind, or whose url: line the
# kind's Renovate rule does not read, naming the definition's file, the
# definition, the address and the kind; one source, one line at most; one
# per definition that names no source address at all, naming the
# definition's file, the definition and the kind; one per record whose kind
# does not admit its proof of origin, naming the definition's file, the
# definition, the proof and the kind; and one per
# definition whose `# authenticity:` comment states a proof other than its
# record's, naming the definition's file, the definition and both proofs, or
# states none, naming the record's proof. A definition with more than one of
# these faults is named once for each. An active definition that fits its
# record is not named. A definition whose record names a word this
# script does not know is judged no further: the fix is in the record.
# Exit 2, nothing judged, with one line on standard error and no verdict on
# standard output, `::error::lint-products: <the cause> (Req 7.16)`: no
# policy file, or one that does not parse; a `products` or a record that is
# no map; an active set active_definitions refuses, an empty one or an active
# definition whose file is not there among them, in this script's line with
# the reader's reason; an active definition's file that does not parse, or
# holds no contents.builds[].contents.files to read its sources from. All of
# it is read before the first verdict, so a refusal never stands beside a
# fault already named.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
. "$HERE/definition-lib.sh"

# The kinds this script knows: the manual's archetype words
# (docs/user-manual.md, glossary "Archetype"), the owner's answer of
# 2026-12-11. Each kind brings its own Renovate rule and its own daily origin
# check, so a kind not yet built is a refusal, never a silent pass: a kind no
# Renovate rule sees is July's event again (ADR 0002).
PRODUCT_KINDS="compile-from-source tarball-repackage"
# The sources each kind admits, one per kind above: what the kind's Renovate
# rule reads, so a source outside them is one no rule notices. Both rules
# read every image/<name>/image.yaml (managerFilePatterns, renovate.json5:82
# and :115). A rule reads the file's text, and the parsed YAML drops a
# quote, so each source is judged once on two things in turn: its parsed
# value, held whole against the kind's pattern (Python's re.fullmatch), and,
# when that fits, the file's text, searched for its url: line in the form
# the rule reads: url: and what the rule takes between it and the address,
# then the address as written. With each, its shape in words for the
# annotation.
declare -A SOURCE_PATTERN=() SOURCE_SHAPE=() SOURCE_LINE=() SOURCE_LINE_SHAPE=()
# compile-from-source: the source manager's match string, renovate.json5:84,
# its depName and its currentValue; as there, the repository's name holds no
# dot, and the line is url:, white space, an optional quote, the address.
# The daily check reaches the same addresses: check-authenticity.sh:104 cuts
# https://github.com/ from a git source and asks GitHub's verification for
# what is left.
SOURCE_PATTERN[compile-from-source]='git\+https://github\.com/[^/]+/[^/.]+?(?:\.git)?#v?[0-9][^\s"'\'']*'
SOURCE_SHAPE[compile-from-source]='git+https://github.com/<owner>/<repo>.git#<ref>, a git tag or commit on github.com'
SOURCE_LINE[compile-from-source]='url:\s*["'\'']?'
SOURCE_LINE_SHAPE[compile-from-source]='renovate.json5:84 reads url:, white space, an optional quote, then the address'
# tarball-repackage: the grafana manager's match string, renovate.json5:124,
# the version the path segment behind /grafana/release/; what follows it is
# not read there, so not here. Its line is url:, white space, the address,
# with no quote: a quoted address is one the rule does not read, and the
# update script refresh-grafana.sh:70 finds no url line in it either. The
# daily check reaches the same host: version_statement_url,
# definition-lib.sh:537-543, knows a version statement for dl.grafana.com
# alone.
SOURCE_PATTERN[tarball-repackage]='https://dl\.grafana\.com/grafana/release/[0-9][^\s"'\''/]*/.*'
SOURCE_SHAPE[tarball-repackage]='https://dl.grafana.com/grafana/release/<version>/..., a release download from dl.grafana.com'
SOURCE_LINE[tarball-repackage]='url:\s*'
SOURCE_LINE_SHAPE[tarball-repackage]='renovate.json5:124 reads url:, white space, then the address, and takes no quote'
# The proofs of origin each kind admits: the classes its daily origin check
# verifies, so a proof outside them sends that check down the other kind's
# road, where it finds nothing to verify. compile-from-source: GitHub's
# verification answers for a tag or a commit, check-authenticity.sh:111-119.
# tarball-repackage: the checksum sidecar and the version statement agree,
# check-authenticity.sh:121-148.
declare -A ADMITTED_PROOFS=()
ADMITTED_PROOFS[compile-from-source]='signed-tag signed-commit'
ADMITTED_PROOFS[tarball-repackage]='cross-origin-checksum'
# The proofs of origin this script knows: the classes of
# AUTHENTICITY_CLASSES in definition-lib.sh, read from the library sourced
# above, so the two cannot differ.
ORIGIN_PROOFS="$AUTHENTICITY_CLASSES"
knows() { # word, the known words -> true when the word is one of them, whole
  local w
  for w in $2; do [ "$w" = "$1" ] && return 0; done
  return 1
}

# A refusal: what this script cannot judge, one line on standard error and
# exit 2, nothing judged. refuse for the shell; PY_REFUSE, the same for the
# Python readers below, with a parser's complaint folded onto that one line.
refuse() { # the cause
  echo "::error::lint-products: $1 (Req 7.16)" >&2
  exit 2
}
PY_REFUSE='
import sys, yaml
def refuse(cause):
    print("::error::lint-products: " + cause + " (Req 7.16)", file=sys.stderr)
    sys.exit(2)
def unparsed(e):
    mark = getattr(e, "problem_mark", None)
    where = " at line %d, column %d" % (mark.line + 1, mark.column + 1) if mark else ""
    return " ".join(str(getattr(e, "problem", None) or e).split()) + where
'

# Everything that could leave the root unjudged is read and checked before
# the first verdict, so a refusal never stands beside a fault already named:
# the policy file and its records, the active set, then every active
# definition's file.
[ -f "$ROOT/catalogue-policy.yaml" ] || refuse "no catalogue-policy.yaml under ${ROOT}, so no active set and no product record to read"

# Each record, one line: its name, its kind and its proof of origin, split by
# the unit separator (\037), which no word holds, and not by a tab: read
# folds two tabs into one, so a record without its kind would read its proof
# as its kind. A value that is not there reads as empty text, a word this
# script does not know. A `products` or a record that is no map is refused:
# a `products` written as a list of names would otherwise read as names that
# have their records, and a record written as a bare word as a record with
# no proof. A section written with no value has none.
records=$(python3 -c "$PY_REFUSE"'
try:
    doc = yaml.safe_load(open(sys.argv[1]))
except yaml.YAMLError as e:
    refuse("catalogue-policy.yaml does not parse as YAML: " + unparsed(e))
doc = doc or {}
if not isinstance(doc, dict):
    refuse("catalogue-policy.yaml is no map of sections but a " + type(doc).__name__)
products = doc.get("products") or {}
if not isinstance(products, dict):
    refuse("products in catalogue-policy.yaml is no map but a " + type(products).__name__ + ", so no product record can be read from it")
text = lambda v: "" if v is None else str(v)
for name, record in products.items():
    if not isinstance(record, dict):
        refuse(text(name) + ": its product record under products in catalogue-policy.yaml is no map (" + repr(record) + "), so its kind and its proof of origin cannot be read")
    print("\037".join([text(name), text(record.get("kind")), text(record.get("origin_proof"))]))' "$ROOT/catalogue-policy.yaml") || exit 2

# The active set through its one reader. It refuses in its own words with
# exit 2, an empty active set and an active definition whose file is not
# there among its causes (Req 1.13, 1.19); its reason, the text behind its
# ::error...:: prefix, is put in this script's line, so exit 2 has one shape.
reader_err=$(mktemp)
trap 'rm -f "$reader_err"' EXIT
if ! active=$(active_definitions "$ROOT" 2>"$reader_err"); then
  reason=$(tail -n 1 "$reader_err")
  reason="${reason#::error*::}"
  reason="${reason#active_definitions: }"
  refuse "the active set could not be read: ${reason:-its reader gave no reason}"
fi

# Every active definition's file parsed, with the
# contents.builds[].contents.files the source check below walks: a file that
# does not parse, or holds no such list, leaves its sources unread.
python3 -c "$PY_REFUSE"'
import os
for name in [n for n in sys.stdin.read().splitlines() if n]:
    rel = "image/" + name + "/image.yaml"
    try:
        y = yaml.safe_load(open(os.path.join(sys.argv[1], rel)))
    except yaml.YAMLError as e:
        refuse(rel + " does not parse as YAML: " + unparsed(e))
    contents = y.get("contents") if isinstance(y, dict) else None
    builds = contents.get("builds") if isinstance(contents, dict) else None
    if not isinstance(builds, list) or not all(
            isinstance(b, dict) and isinstance(b.get("contents"), dict)
            and isinstance(b["contents"].get("files"), list)
            and all(isinstance(f, dict) for f in b["contents"]["files"])
            for b in builds):
        refuse(rel + " holds no contents.builds[].contents.files, a list of files in the contents of each build, so its sources cannot be read")' "$ROOT" <<<"$active" || exit 2

declare -A has_record=() kind_of=() proof_of=()
while IFS=$'\037' read -r name kind proof; do
  [ -n "$name" ] || continue
  has_record["$name"]=1
  kind_of["$name"]="$kind"
  proof_of["$name"]="$proof"
done <<<"$records"

held=0
faults=0
declare -A is_active=()
while IFS= read -r name; do
  held=$((held + 1))
  is_active["$name"]=1
  if [ -z "${has_record[$name]:-}" ]; then
    echo "::error file=catalogue-policy.yaml::lint-products: ${name}: has no product record under products in catalogue-policy.yaml, so its kind and its proof of origin are declared nowhere (Req 7.16)"
    faults=$((faults + 1))
    continue
  fi
  # Each word of the record this script does not know is named; the
  # definition is then judged no further, the fix being in the record, so a
  # rule below adds no line for it.
  known=1
  if ! knows "${kind_of[$name]}" "$PRODUCT_KINDS"; then
    echo "::error file=catalogue-policy.yaml::lint-products: ${name}: names kind '${kind_of[$name]}' in its product record, a kind this script does not know (it knows ${PRODUCT_KINDS// /, }) (Req 7.16)"
    faults=$((faults + 1))
    known=0
  fi
  if ! knows "${proof_of[$name]}" "$ORIGIN_PROOFS"; then
    echo "::error file=catalogue-policy.yaml::lint-products: ${name}: names origin_proof '${proof_of[$name]}' in its product record, a proof of origin this script does not know (it knows ${ORIGIN_PROOFS// /, }) (Req 7.16)"
    faults=$((faults + 1))
    known=0
  fi
  [ "$known" -eq 1 ] || continue

  # Every source address of the definition, each judged once: printed with
  # `value` when its parsed value does not fit the kind's pattern, else with
  # `line` when the file's text holds no url: line of it in the rule's form.
  # A file entry without a url is no source; a definition with no source at
  # all is printed once with `none`, as its kind's rule reads nothing from it.
  kind="${kind_of[$name]}"
  misfits=$(python3 -c '
import re, sys, yaml
path, value_form, line_form = sys.argv[1:4]
text = open(path).read()
y = yaml.safe_load(text) or {}
sources = 0
for build in y["contents"]["builds"]:
    for f in build["contents"]["files"]:
        url = f.get("url")
        if url is None:
            continue
        sources += 1
        url = str(url)
        if not re.fullmatch(value_form, url):
            print("value\037" + url)
        elif not re.search(line_form + re.escape(url), text):
            print("line\037" + url)
if not sources:
    print("none\037")' "$ROOT/image/$name/image.yaml" "${SOURCE_PATTERN[$kind]}" "${SOURCE_LINE[$kind]}")
  while IFS=$'\037' read -r misfit address; do
    [ -n "$misfit" ] || continue
    if [ "$misfit" = none ]; then
      echo "::error file=image/${name}/image.yaml::lint-products: ${name}: names no source address under contents.builds[].contents.files, so the ${kind} Renovate rule reads nothing from it and no new version is noticed (Req 7.16)"
    elif [ "$misfit" = value ]; then
      echo "::error file=image/${name}/image.yaml::lint-products: ${name}: source '${address}' does not fit kind ${kind}, whose sources are ${SOURCE_SHAPE[$kind]}: the kind's Renovate rule would not notice its new versions, nor its daily check verify its origin (Req 7.16)"
    else
      echo "::error file=image/${name}/image.yaml::lint-products: ${name}: source '${address}' is written in a form the ${kind} Renovate rule does not read (${SOURCE_LINE_SHAPE[$kind]}); write its url: line in that form (Req 7.16)"
    fi
    faults=$((faults + 1))
  done <<<"$misfits"
  # The record's proof of origin, judged against the classes its kind admits.
  proof="${proof_of[$name]}"
  if ! knows "$proof" "${ADMITTED_PROOFS[$kind]}"; then
    echo "::error file=image/${name}/image.yaml::lint-products: ${name}: product record names origin_proof '${proof}', which kind ${kind} does not admit (it admits ${ADMITTED_PROOFS[$kind]// /, }): the daily origin check has nothing of that class to verify for it (Req 7.16)"
    faults=$((faults + 1))
  fi
  # The proof the definition's `# authenticity:` comment states, held to the
  # record's. Read with authenticity_class of definition-lib.sh, the reader
  # the update scripts and the daily origin check use
  # (check-authenticity.sh:98), so this script reads the class they verify
  # and write back; empty when the file holds no such comment.
  stated=$(authenticity_class "$ROOT/image/$name/image.yaml")
  if [ -z "$stated" ]; then
    echo "::error file=image/${name}/image.yaml::lint-products: ${name}: states no proof of origin: no # authenticity: comment, where its product record names origin_proof '${proof}'; write it beside its source (Req 7.16)"
    faults=$((faults + 1))
  elif [ "$stated" != "$proof" ]; then
    echo "::error file=image/${name}/image.yaml::lint-products: ${name}: its # authenticity: comment states '${stated}', where its product record names origin_proof '${proof}'; the two move together (Req 7.16)"
    faults=$((faults + 1))
  fi
done <<<"$active"

while IFS=$'\037' read -r name _; do
  [ -n "$name" ] || continue
  if [ -z "${is_active[$name]:-}" ]; then
    echo "::error file=catalogue-policy.yaml::lint-products: ${name}: has a product record under products in catalogue-policy.yaml but is outside the active set; a deactivation takes its record along, commented out (Req 7.16)"
    faults=$((faults + 1))
  fi
done <<<"$records"
[ "$faults" -eq 0 ] || exit 1

echo "lint-products: ${held} active definition(s), each with its product record (Req 7.16)"
