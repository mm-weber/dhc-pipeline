#!/usr/bin/env bash
# lint-conventions.sh [root]
#
# Finding F28 (owner's disposition of 2026-11-28; Req 7.4): every rule in
# docs/CONVENTIONS.md names its check or says it is held at review, and this
# lint keeps that marking.
#
# The shape it reads, as text:
#   - A RULE is a top-level bullet: a line starting '- ' at column 0, after
#     the first '## ' heading and outside a fenced code block (a line whose
#     first non-blank characters are three backticks opens or closes one).
#     The intro before the first '## ', paragraphs, tables, fenced code and
#     indented sub-bullets are not rules.
#   - A rule's text runs from its bullet line to the next non-blank line at
#     column 0; continuation lines, sub-bullets and indented code are part of
#     it. A marker in the paragraph after a rule does not mark it.
#   - Its marker, anywhere in that text, is 'Check: <path>' (one or more) or
#     'Held at review.' (capital H, with its period). 'Check:' is matched with
#     its capital C and not inside a longer word, so 'checklist:' is not one.
#     The path follows on the same line, optionally in backticks, and ends at
#     a blank, ',', ';', ')' or a backtick; one trailing '.' (a sentence's end)
#     is dropped. It must name an existing file, relative to the root, that
#     stays inside the root once resolved, and that file must be a check:
#     resolved, it lies under scripts/, policies/, test/ or .github/workflows/,
#     or is chart/chart.schema.yaml or catalogue-policy.yaml (so a rule cannot
#     name docs/CONVENTIONS.md itself, nor README.md).
#   - Refused, one line per rule as 'docs/CONVENTIONS.md:<line>: <reason>'
#     with the rule's bullet line, and exit 1: no marker; a Check: naming no
#     file in the repository (missing, a directory, outside the root,
#     absolute, or no path at all); a Check: naming a file that is not a
#     check; both markers in one rule. All rules are read in one run. A file
#     with no rules after the first '## ' heading is refused too, as
#     'docs/CONVENTIONS.md: no rules found', exit 1. Otherwise exit 0.
#   - Exit 2 on usage: more than one argument, or a root without
#     docs/CONVENTIONS.md. With no argument the root is the script's parent.
#
# What it does not hold: whether the named check really enforces the rule it
# marks, nor whether a rule held at review is held; a Check: path is followed
# through symlinks by realpath and only its existence as a file is read.
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "usage: lint-conventions.sh [root]" >&2
  exit 2
fi
ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
if [ ! -f "$ROOT/docs/CONVENTIONS.md" ]; then
  echo "lint-conventions: no docs/CONVENTIONS.md under $ROOT (usage: lint-conventions.sh [root])" >&2
  exit 2
fi

exec python3 - "$ROOT" <<'PY'
import os, re, sys

root = os.path.realpath(sys.argv[1])
rel = "docs/CONVENTIONS.md"
lines = open(os.path.join(root, rel), encoding="utf-8").read().split("\n")

# Collect rules: (bullet line number, text).
rules, cur, seen_h2, fence = [], None, False, False
for n, line in enumerate(lines, 1):
    if line.lstrip().startswith("```"):
        fence = not fence
        if not line.startswith((" ", "\t")) and cur is not None:
            rules.append(cur); cur = None
        elif cur is not None:
            cur[1].append(line)
        continue
    if fence:
        if cur is not None:
            cur[1].append(line)
        continue
    if line.startswith("## "):
        seen_h2 = True
    if line.strip() and not line.startswith((" ", "\t")):
        if cur is not None:
            rules.append(cur); cur = None
        if seen_h2 and line.startswith("- "):
            cur = (n, [line])
        continue
    if cur is not None:
        cur[1].append(line)
if cur is not None:
    rules.append(cur)

check_re = re.compile(r"(?<![A-Za-z])Check:[ \t]*`?([^\s,;)`]*)")

def names_file(p):
    if not p or os.path.isabs(p):
        return False
    full = os.path.realpath(os.path.join(root, p))
    return full.startswith(root + os.sep) and os.path.isfile(full)

CHECK_DIRS = ("scripts/", "policies/", "test/", ".github/workflows/")
CHECK_FILES = ("chart/chart.schema.yaml", "catalogue-policy.yaml")

def is_check(p):
    r = os.path.relpath(os.path.realpath(os.path.join(root, p)), root)
    return r.startswith(CHECK_DIRS) or r in CHECK_FILES

if not rules:
    print("%s: no rules found after the first '## ' heading (Req 7.4)" % rel)
    sys.exit(1)

bad = 0
for n, text in rules:
    text = "\n".join(text)
    held = "Held at review." in text
    paths = [m.group(1) for m in check_re.finditer(text)]
    paths = [p[:-1] if p.endswith(".") else p for p in paths]
    reason = None
    if held and paths:
        reason = "rule has both Check: <path> and Held at review; keep one (Req 7.4)"
    elif not held and not paths:
        reason = "rule has neither Check: <path> nor Held at review (Req 7.4)"
    else:
        missing = [p for p in paths if not names_file(p)]
        if missing:
            shown = ", ".join("'%s'" % p if p else "(no path)" for p in missing)
            reason = "Check: names no file in the repository: %s (Req 7.4)" % shown
        else:
            notcheck = [p for p in paths if not is_check(p)]
            if notcheck:
                reason = "Check: %s is not a check (scripts/, policies/, test/, .github/workflows/)" % ", ".join(notcheck)
    if reason:
        print("%s:%d: %s" % (rel, n, reason))
        bad = 1
if not bad:
    print("lint-conventions: %d rules in %s, each marked" % (len(rules), rel))
sys.exit(bad)
PY
