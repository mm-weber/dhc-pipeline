#!/usr/bin/env bash
# lint-seed-treatments.sh [root]
#
# Req 7.36, 7.37 (task 35.2): each record of past events that
# records-and-fixtures.yaml names declares what a seed, the tree a new
# catalogue starts from, does with it.
#
# The shape it reads, as YAML (like scripts/rename-catalogue.sh):
#   - The LIST is the entries under the key 'leave' of
#     <root>/records-and-fixtures.yaml. An entry's 'kind' is 'record' (a
#     record of past events) or 'fixture' (a test's own fixture).
#   - A record carries 'seed', one of the three words keep, start-empty and
#     leave-out. A fixture carries no 'seed': a seed keeps every fixture.
#   - An entry whose 'kind' is not written, 'kind:' with nothing behind it
#     too, fails by its path (Req 7.37):
#     '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#     kind is not written: an entry says under kind whether it is a record or
#     a fixture (Req 7.37)',
#     and a 'kind' that is neither word fails by its path and that word:
#     '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#     kind '<word>' is neither record nor fixture (Req 7.37)' (e.g. 'note').
#     Such an entry is refused once: its 'seed' is not judged on top.
#   - A record without 'seed' fails by its path (Req 7.37):
#     '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#     a record of past events with no treatment in a seed: seed is one of
#     keep, start-empty, leave-out (Req 7.37)'.
#     'seed:' with nothing behind it is a record without 'seed'.
#   - A record whose 'seed' is none of the three words fails by its path and
#     that word (Req 7.37):
#     '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#     seed '<word>' is none of keep, start-empty, leave-out (Req 7.37)'
#     (e.g. 'reset'). A value that is no text, a list for one, fails the same
#     way, written between the quotes as Python prints it.
#   - A fixture that carries 'seed' fails by its path, whatever the word
#     (Req 7.36):
#     '::error file=records-and-fixtures.yaml::lint-seed-treatments: <path>:
#     a fixture with a treatment in a seed: a seed keeps every fixture, so
#     seed stands under a record alone (Req 7.36)'.
#     'seed:' with nothing behind it is a fixture without 'seed'.
#   - Every entry is read in one run; any failure exits 1, and the counting
#     line is not printed. Otherwise the list is counted in one line, exit 0:
#     its records, how many of them carry each of the three words, and its
#     fixture kinds, e.g.
#     'lint-seed-treatments: 3 records of past events in
#     records-and-fixtures.yaml, each with its treatment in a seed (1 keep,
#     1 start-empty, 1 leave-out); 1 fixture kind, kept as written (Req 7.36)'.
#   - With no argument the root is the script's parent.
#
# What it does not hold yet: a list that cannot be read (no file, no YAML or
# no 'leave' in it) ends in Python's own words, an entry without a path is
# named None, and words after the root are not refused.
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

records = [e for e in entries if e.get("kind") == "record"]
bad = 0
def refuse(path, why):
    global bad
    print(f"::error file={rel}::lint-seed-treatments: {path}: {why}")
    bad = 1

for e in entries:
    path, kind, seed = e.get("path"), e.get("kind"), e.get("seed")
    if kind is None:
        refuse(path, "kind is not written: an entry says under kind whether it is a record or a fixture (Req 7.37)")
    elif kind not in ("record", "fixture"):
        refuse(path, f"kind '{kind}' is neither record nor fixture (Req 7.37)")
    elif kind == "record" and seed is None:
        refuse(path, f"a record of past events with no treatment in a seed: seed is one of {', '.join(WORDS)} (Req 7.37)")
    elif kind == "record" and seed not in WORDS:
        refuse(path, f"seed '{seed}' is none of {', '.join(WORDS)} (Req 7.37)")
    elif kind == "fixture" and seed is not None:
        refuse(path, "a fixture with a treatment in a seed: a seed keeps every fixture, so seed stands under a record alone (Req 7.36)")

seeds = [e.get("seed") for e in records]
fixtures = sum(1 for e in entries if e.get("kind") == "fixture")
treatments = ", ".join(f"{seeds.count(w)} {w}" for w in WORDS)
kinds = "1 fixture kind" if fixtures == 1 else f"{fixtures} fixture kinds"
if not bad:
    print(f"lint-seed-treatments: {len(seeds)} records of past events in {rel}, each with its treatment in a seed ({treatments}); {kinds}, kept as written (Req 7.36)")
sys.exit(bad)
PY
