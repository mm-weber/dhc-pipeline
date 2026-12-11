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
# set and the records in <root>/catalogue-policy.yaml, where root defaults to
# the repository this script sits in. The active set is read through
# active_definitions of definition-lib.sh, the scripts' one reader of it; the
# records with python3 + PyYAML, not yq: the runner and the devcontainer ship
# different yq dialects (check-visibility.sh precedent).
#
# What it holds today: every active definition has its record, and every
# record is an active definition's. The record follows the active set, as a
# functional proof does (Req 5.10): Renovate and the daily origin check reach
# active definitions alone, so a record for an inactive one would describe
# machinery nothing runs. A deactivation takes the record along, commented
# out where it stands; a comment is no record, and the records are read from
# the parsed file, where a comment is not. The record's form, its two keys
# and their words, is catalogue-policy.schema.yaml's
# (scripts/lint-policy-schema.sh). The rest of Req 7.16 comes in the later
# slices of task 21.6 (conductor/tracks/product-record_20261211/plan.md): a
# kind or a proof this script does not know (1.4), a source address that
# does not fit the record's kind (1.5), a proof the kind does not admit
# (1.6), a proof stated in the definition's `# authenticity:` comment other
# than the record's (1.7), and what cannot be judged (1.8).
#
# Exit 0 with one all-green line naming how many active definitions were
# held. Exit 1 with one annotation per active definition without its record
# and one per record of a definition outside the active set, each naming the
# policy file, the definition and the criterion; an active definition with
# its record is not named. Exit 2, nothing judged, comes today from
# active_definitions alone: no policy file, or an active set it refuses, in
# that reader's own words on standard error. A policy file that does not
# parse, or a `products` that is no map, ends this script on a Python trace
# with exit 1; slice 1.8 makes each a refusal of this script's own.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
. "$HERE/definition-lib.sh"

active=$(active_definitions "$ROOT")

# The names that have a record, one per line. `.keys()` and not a plain
# iteration: a `products` written as a list of names would otherwise read as
# names that have their records. A section written with no value has none.
recorded=$(python3 -c '
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1])) or {}
for name in (doc.get("products") or {}).keys():
    print(name)' "$ROOT/catalogue-policy.yaml")

declare -A has_record=()
while IFS= read -r name; do
  [ -n "$name" ] || continue
  has_record["$name"]=1
done <<<"$recorded"

held=0
faults=0
declare -A is_active=()
while IFS= read -r name; do
  held=$((held + 1))
  is_active["$name"]=1
  if [ -z "${has_record[$name]:-}" ]; then
    echo "::error file=catalogue-policy.yaml::lint-products: ${name}: has no product record under products in catalogue-policy.yaml, so its kind and its proof of origin are declared nowhere (Req 7.16)"
    faults=$((faults + 1))
  fi
done <<<"$active"

while IFS= read -r name; do
  [ -n "$name" ] || continue
  if [ -z "${is_active[$name]:-}" ]; then
    echo "::error file=catalogue-policy.yaml::lint-products: ${name}: has a product record under products in catalogue-policy.yaml but is outside the active set; a deactivation takes its record along, commented out (Req 7.16)"
    faults=$((faults + 1))
  fi
done <<<"$recorded"
[ "$faults" -eq 0 ] || exit 1

echo "lint-products: ${held} active definition(s), each with its product record (Req 7.16)"
