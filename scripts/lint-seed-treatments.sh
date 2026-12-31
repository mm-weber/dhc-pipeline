#!/usr/bin/env bash
# lint-seed-treatments.sh [root]
#
# Req 7.36 (task 35.2): each record of past events that
# records-and-fixtures.yaml names declares what a seed, the tree a new
# catalogue starts from, does with it.
#
# The shape it reads, as YAML (like scripts/rename-catalogue.sh):
#   - The LIST is the entries under the key 'leave' of
#     <root>/records-and-fixtures.yaml. An entry's 'kind' is 'record' (a
#     record of past events) or 'fixture' (a test's own fixture).
#   - A record carries 'seed', one of the three words keep, start-empty and
#     leave-out. A fixture carries no 'seed': a seed keeps every fixture.
#   - The list is counted in one line, exit 0: its records, how many of them
#     carry each of the three words, and its fixture kinds, e.g.
#     'lint-seed-treatments: 3 records of past events in
#     records-and-fixtures.yaml, each with its treatment in a seed (1 keep,
#     1 start-empty, 1 leave-out); 1 fixture kind, kept as written (Req 7.36)'.
#   - With no argument the root is the script's parent.
#
# What it does not hold yet: no list is refused for its shape.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${1:-$(cd "$HERE/.." && pwd)}"

exec python3 - "$ROOT" <<'PY'
import os, sys
sys.dont_write_bytecode = True
import yaml

root = sys.argv[1]
rel = "records-and-fixtures.yaml"
WORDS = ("keep", "start-empty", "leave-out")
with open(os.path.join(root, rel), "rb") as f:
    entries = yaml.safe_load(f)["leave"]

seeds = [e.get("seed") for e in entries if e.get("kind") == "record"]
fixtures = sum(1 for e in entries if e.get("kind") == "fixture")
treatments = ", ".join(f"{seeds.count(w)} {w}" for w in WORDS)
kinds = "1 fixture kind" if fixtures == 1 else f"{fixtures} fixture kinds"
print(f"lint-seed-treatments: {len(seeds)} records of past events in {rel}, each with its treatment in a seed ({treatments}); {kinds}, kept as written (Req 7.36)")
PY
