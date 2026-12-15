#!/usr/bin/env bash
# lint-smoke.sh [root]
#
# The validate-side check that holds every active definition to its smoke
# check (Req 5.13; task 17.5). Every image of an active definition is started
# once before it is published (Req 5.11), and its start passes when it prints
# its definition's declared text (Req 5.12). catalogue-policy.yaml declares,
# under `smoke`, one check per active definition, keyed by its name as
# `products` is: {text: <the text its start must print>, args: [...],
# entrypoint: [...]}. An active definition without one would reach its start
# with nothing to print and nothing to compare, so this script names it
# before any build does. It reads the active set and the checks in
# <root>/catalogue-policy.yaml, where root defaults to the repository this
# script sits in: the active set through active_definitions of
# definition-lib.sh, each check through smoke_check of the same library, the
# map's one reader of a check, which the start uses too, and the map's names
# through smoke_names beside it. This script parses no file itself.
#
# What it holds today: every active definition has its check, and every
# check is an active definition's (slices 1.3 and 1.4 of task 17.5's second
# step, conductor/tracks/smoke-proof_20261215/plan.md). The check follows the
# active set, as the product record does (Req 7.16): nothing starts the image
# of an inactive definition, so its check would describe a start nobody runs.
# A deactivation takes the check along, commented out where it stands; a
# comment is no check, since the names are read from the parsed file.
#
# Exit 0 with one all-green line naming how many active definitions were
# held. Exit 1 with one annotation per finding on standard output, each
# naming the policy file, the definition and the criterion: one per active
# definition the reader refuses, with the reader's reason, its own words for
# what is wrong and what to do (no check under smoke, or a field of the
# check holding a line break); and one per check under smoke for a
# definition outside the active set, a stale record. The reader's own line
# on standard error is not passed through, so each finding is one ::error
# line. A definition that holds its check is not named. An active set
# active_definitions refuses ends this script with its exit 2 and its line
# on standard error, nothing judged.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
ROOT="${ROOT%/}"

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=definition-lib.sh
. "$HERE/definition-lib.sh"

active=$(active_definitions "$ROOT")

held=0
faults=0
declare -A is_active=()
while IFS= read -r name; do
  [ -n "$name" ] || continue
  held=$((held + 1))
  is_active["$name"]=1
  # The reader's refusal, its standard error alone; the check it prints on
  # success is not judged here. Its reason is the text behind its
  # ::error...::smoke_check: prefix, without its own criterion, put in this
  # script's line.
  if ! reason=$(smoke_check "$ROOT" "$name" 2>&1 >/dev/null); then
    reason=$(tail -n 1 <<<"$reason")
    reason="${reason#::error*::}"
    reason="${reason#smoke_check: }"
    reason="${reason% (Req 5.13)}"
    echo "::error file=catalogue-policy.yaml::lint-smoke: ${name}: ${reason:-its smoke check could not be read, and its reader gave no reason} (Req 5.13)"
    faults=$((faults + 1))
  fi
done <<<"$active"

# Every check under smoke held to the active set: one for a definition
# outside it is a stale record.
names=$(smoke_names "$ROOT")
while IFS= read -r name; do
  [ -n "$name" ] || continue
  if [ -z "${is_active[$name]:-}" ]; then
    echo "::error file=catalogue-policy.yaml::lint-smoke: ${name}: has a smoke check under smoke in catalogue-policy.yaml but is outside the active set; a check for a definition outside the active set is a stale record, which leaves with the deactivation, commented out where it stands (Req 5.13)"
    faults=$((faults + 1))
  fi
done <<<"$names"
[ "$faults" -eq 0 ] || exit 1

echo "lint-smoke: ${held} active definition(s), each with its smoke check (Req 5.13)"
