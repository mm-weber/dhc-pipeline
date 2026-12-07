#!/usr/bin/env bash
# lint-register-dates.sh [root]
#
# Owner's decision of 2026-12-05 (option 3; Req 9.14): the 'Review by' dates
# of the manual controls register are read, so a passed date fails instead of
# going unnoticed (M5 passed 2026-10-22 and M6 passed 2026-11-21 that way).
#
# The shape it reads, as text (like scripts/lint-conventions.sh):
#   - The REGISTER is the table under '## Manual controls (Req 9.14)' in
#     docs/CONVENTIONS.md: its first table line is the header, the next the
#     separator, and the rows run to the first line that is not a table line.
#     A row's id is its first cell; its review-by cell is the cell under the
#     column headed 'Review by'.
#   - A review-by cell starts with one of:
#       a plain YYYY-MM-DD date that the calendar has, followed by ':' and
#       text or by nothing ('2027-03-04: re-verify the memo', '2027-03-04');
#       'none' as a word;
#       'per ' ('per entry', 'per alert').
#     Anything else fails by row id, '<id>: review-by cell does not start
#     with a date, none or per' (e.g. 'valkey: 2026-12-24', 'soon', '').
#   - A date is compared with today through scripts/days.py (DHC_TODAY is the
#     test seam):
#       before today fails, '<id>: review-by <date> passed <n> days ago
#       (Req 9.14)';
#       today itself and later days are not passed;
#       a day at most <window> days ahead prints '::warning::' naming the row
#       and the days left. The window is catalogue-policy.yaml's
#       triage.expiry_warning, read through scripts/triage-policy.sh (the
#       window the rescan reports lapsing exceptions in), not a second number.
#     With DHC_TODAY=2026-12-05 and a 14-day window: '2026-10-22: re-measure'
#     fails 44 days ago, '2026-12-12' warns 7 days left, '2027-03-04' passes.
#   - Every row is read in one run; any failure exits 1. A CONVENTIONS.md
#     without the section, or a register without the 'Review by' column,
#     fails by name, exit 1. Otherwise exit 0.
#   - Exit 2 on usage: more than one argument, or a root without
#     docs/CONVENTIONS.md; and when the policy window or today cannot be read.
#     With no argument the root is the script's parent.
#
# What it does not hold: whether a review was done, nor what a cell's text
# after the date says; a 'none' or 'per ...' cell is taken as written.
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "usage: lint-register-dates.sh [root]" >&2
  exit 2
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="${1:-$(cd "$HERE/.." && pwd)}"
if [ ! -f "$ROOT/docs/CONVENTIONS.md" ]; then
  echo "lint-register-dates: no docs/CONVENTIONS.md under $ROOT (usage: lint-register-dates.sh [root])" >&2
  exit 2
fi
WINDOW=$("$HERE/triage-policy.sh" "$ROOT" expiry-warning) || exit 2

exec python3 - "$ROOT" "$HERE" "$WINDOW" <<'PY'
import os, re, sys
sys.dont_write_bytecode = True
root, here, window = sys.argv[1], sys.argv[2], int(sys.argv[3])
sys.path.insert(0, here)
import days

try:
    today = days.today(os.environ)
except ValueError as e:
    # Exit 2, not sys.exit(message)'s 1: today unread is 'not evaluated'.
    print(f"::error::lint-register-dates: {e}")
    sys.exit(2)

rel = "docs/CONVENTIONS.md"
SECTION = "## Manual controls (Req 9.14)"
COLUMN = "Review by"
lines = open(os.path.join(root, rel), encoding="utf-8").read().split("\n")

def refuse(msg):
    print(f"::error::lint-register-dates: {rel}: {msg}")
    sys.exit(1)

def cells(line):
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|") and not s.endswith("\\|"):
        s = s[:-1]
    return [c.strip() for c in re.split(r"(?<!\\)\|", s)]

try:
    start = next(i for i, l in enumerate(lines) if l.rstrip() == SECTION)
except StopIteration:
    refuse(f"no '{SECTION}' section, so the register cannot be read")
table = []
for l in lines[start + 1:]:
    if l.startswith("## "):
        break
    if l.lstrip().startswith("|"):
        table.append(l)
    elif table:
        break
if len(table) < 2:
    refuse(f"no table under '{SECTION}'")
header = cells(table[0])
if COLUMN not in header:
    refuse(f"the register under '{SECTION}' has no '{COLUMN}' column")
col = header.index(COLUMN)

DATED = re.compile(r"(\d{4}-\d{2}-\d{2})(:.*)?")
def plural(n):
    return f"{n} day" if n == 1 else f"{n} days"

bad = 0
rows = 0
for line in table[2:]:
    row = cells(line)
    rid = row[0] if row and row[0] else "(no id)"
    cell = row[col] if col < len(row) else ""
    rows += 1
    if re.match(r"none\b", cell) or cell.startswith("per "):
        continue
    m = DATED.fullmatch(cell)
    day = days.as_day(m.group(1)) if m else None
    if day is None:
        print(f"::error::lint-register-dates: {rid}: review-by cell does not start with a date, none or per")
        bad = 1
        continue
    left = (day - today).days
    if left < 0:
        print(f"::error::lint-register-dates: {rid}: review-by {day} passed {plural(-left)} ago (Req 9.14)")
        bad = 1
    elif left <= window:
        print(f"::warning::lint-register-dates: {rid}: review-by {day} has {plural(left)} left (window {window} days, Req 9.14)")
if not bad:
    print(f"lint-register-dates: {rows} rows in the register of {rel}, no review-by date behind today")
sys.exit(bad)
PY
