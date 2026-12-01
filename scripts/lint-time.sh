#!/usr/bin/env bash
# lint-time.sh [root]
#
# The repository's time rule (spike of 2026-12-01):
#   an INSTANT is written as an RFC 3339 UTC timestamp to the second;
#   a CALENDAR DAY (decided_at, expired_at, review_by, a revocation date) is a plain ISO date YYYY-MM-DD;
#   every clock has a test seam (DHC_TODAY);
#   timestamps are compared after parsing, never as text.
#
# This lint keeps the rule kept. It reads scripts/*.sh, scripts/*.py (the test
# suites scripts/*_test.sh too) and .github/workflows/*.yml of the root, line
# by line, as text. The rules it holds:
#   T1 every call of the date command carries -u (or --utc, --universal).
#      Read in the .sh and .yml files. A call is the word at a command
#      position: at line start, after a pipe (so after '||' too), after '('
#      (a subshell or '$('), after '&&', after ';', after 'then', 'if' or
#      'while', or after 'run:' in a workflow step written on one line.
#      Environment assignments (LC_ALL=C) and an absolute path (/bin/) in
#      front of the word do not hide it. The word inside a sentence
#      ("review-by date") or as a key or a variable (followed by ':' or '=')
#      is not a call: the word counts only when a blank, the end of the
#      line, ')', ';' or '|' follows it, and the word that follows a pipe
#      character and has a second one directly behind it (a|date|b) is one
#      of several alternatives, not a call. The flag is looked for in the
#      call's own arguments, which end at the first '|', ';', '&' or ')'; so
#      -u is written before an argument that holds one of those, or the call
#      is refused. The flag is read as a flag: a quoted argument (a format
#      string) and a trailing comment are left out, and in a cluster of
#      single-letter flags the u counts only when no flag that takes a value
#      (d, f, r, s, I) stands before it, so -Ru is the flag and -Iminutes is
#      not;
#   T2 Python never reads a naive clock: datetime.now() with empty
#      parentheses, datetime.utcnow(, datetime.today( and date.today( are
#      refused; datetime.now(datetime.timezone.utc) and datetime.now(tz=...)
#      pass;
#   T3 only scripts/days.py defines a day reader: a 'def as_date(' or a
#      'def as_day(' in any other file is refused;
#   T4 no script takes the newest of timestamps as text: 'max(' applied on
#      the same line to a name ending in 'stamps' is refused (the shape the
#      VEX compiler had).
# T2 to T4 are read in every file, so the Python inside a shell script or a
# workflow step is held as well. A line that is only a comment (its first
# character after the indent is '#') is skipped by every rule.
#
# What this lint does not hold: it reads text, not shell and not Python.
#   A clock read through another API (time.time, time.strftime, an imported
#   name such as 'from datetime import datetime as dt', a date call behind a
#   variable, in backticks, after 'do', 'else', 'until', '!' or '{', or
#   between two pipe characters with no blank after the word) is not found.
#   A comparison of timestamps as text in another shape (sorted(...)[-1], a
#   '<' between two strings, max over a name that does not end in 'stamps',
#   sort in shell) is not found.
#   The format of written values (that an instant is RFC 3339 UTC to the
#   second, that a calendar day is YYYY-MM-DD) and the test seam of a clock
#   are not checked: those are held by the suites of the scripts that write
#   and read them.
#   A comment after code on the same line is read as code (T1 alone leaves a
#   trailing comment out of a call's arguments), and a word at a command
#   position inside a quoted string or a here-document is read as a call.
#   A -u written inside quotes ("-u") is not read as the flag: the call is
#   refused.
#
# Each violation is one line '::error file=<path>,line=<n>::lint-time: <rule
# id> ...' with the path given from the root; exit 1 on any violation, exit 0
# with a one-line summary otherwise. A root without any file to read is a
# refusal by name, not a vacuous pass.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
[ -d "$ROOT" ] || { echo "::error::lint-time: ${ROOT} is not a directory"; exit 1; }

python3 - "$ROOT" <<'PY'
import glob, os, re, sys
root = sys.argv[1]
DAYS = "scripts/days.py"  # the one file that defines a day reader (T3)
CALL = re.compile(r'''(?:^\s*(?:-\s+)?(?:run:\s+)?|\|\s*|\(\s*|&&\s*|;\s*|\b(?:then|if|while)\s+)(?:[A-Za-z_]\w*=\S*\s+)*(?:(?:/[\w.-]+)*/)?date(?=\s|$|[);|])([^|;&)]*)''')
QUOTED = re.compile(r'''"[^"]*"|'[^']*\'''')
VALUED = "dfrsI"  # the single-letter flags that take a value: what follows one in a cluster is its value
def utc(args):
    """Whether the arguments of a call carry the UTC flag, read as a flag."""
    args = re.split(r'\s#', QUOTED.sub(" ", args), maxsplit=1)[0]
    for word in args.split():
        word = word.strip("\"'")
        if word in ("--utc", "--universal"):
            return True
        if re.fullmatch(r'-[A-Za-z]+', word):
            for letter in word[1:]:
                if letter == "u":
                    return True
                if letter in VALUED:
                    break
    return False
NAIVE = re.compile(r'\bdatetime\.now\(\s*\)|\bdatetime\.utcnow\(|\bdatetime\.today\(|\bdate\.today\(')
READER = re.compile(r'\bdef\s+as_(?:date|day)\s*\(')
NEWEST = re.compile(r'\bmax\s*\(\s*\w*stamps\b')
files = []
for pattern in ("scripts/*.sh", "scripts/*.py", ".github/workflows/*.yml"):
    files += sorted(glob.glob(os.path.join(root, pattern)))
if not files:
    print(f"::error::lint-time: no scripts/*.sh, scripts/*.py or .github/workflows/*.yml under {root}; nothing to read is not a pass")
    sys.exit(1)
violations = 0
def err(rel, n, msg):
    global violations
    print(f"::error file={rel},line={n}::lint-time: {msg}")
    violations += 1
for path in files:
    rel = os.path.relpath(path, root)
    try:
        lines = open(path, encoding="utf-8").read().splitlines()
    except (OSError, UnicodeDecodeError) as e:
        err(rel, 1, f"not readable as text: {e}")
        continue
    shell = not rel.endswith(".py")
    for n, line in enumerate(lines, 1):
        if line.lstrip().startswith("#"):
            continue
        if shell:
            for m in CALL.finditer(line):
                if m.group(0).startswith("|") and line[m.start(1):m.start(1) + 1] == "|":
                    continue  # one of several alternatives (a|date|b), not a call
                if not utc(m.group(1)):
                    err(rel, n, "T1 the clock command is called without -u; an instant is written in UTC, whatever the time zone of the machine")
        if NAIVE.search(line):
            err(rel, n, "T2 Python reads a naive clock (now with empty parentheses, utcnow or today); the clock is read with a time zone, datetime.timezone.utc")
        if READER.search(line) and rel != DAYS:
            err(rel, n, f"T3 a day reader (as_date or as_day) is defined outside {DAYS}; the one reader is imported, a copy drifts")
        if NEWEST.search(line):
            err(rel, n, "T4 the newest of timestamps is taken as text (max over a name ending in 'stamps'); timestamps are compared after parsing")
if violations:
    print(f"lint-time: {violations} violation(s)")
    sys.exit(1)
print(f"lint-time: {len(files)} file(s) keep the time rule (T1 to T4): every call of the clock command carries -u, no naive Python clock, one day reader in {DAYS}, no newest timestamp taken as text")
PY
