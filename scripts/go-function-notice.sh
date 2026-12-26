#!/usr/bin/env bash
# go-function-notice.sh <reference> <report.md>
#
# One notice for each Go binary of a report: its answers counted and every row of its table named
# (Req 6.77). <reference> is what the notices name the image by; <report.md> is what
# scripts/go-function-report.sh wrote.
# Standard output is one line per binary, in the report's order:
#   ::notice::<reference>: <label>: <p> listed functions present, <k> package present without a
#     listed function, <a> no listed package present, <n> not measured<names>
# <names> is '; <id> (<aliases>): <answer>' for each row, without the brackets where the row has no
# alias: ids starting x_ first, and in each group the newest first, by year and number.
# The reason of a 'not measured' row stays in the report: it is free text, as long as the names it
# lists, and would push other advisories out of the line. The annotation says which rows to look
# up, the report says why.
# The message, the line without '::notice::', is at most 4000 bytes: GitHub's runner cuts one at
# 4096 characters without a word (actions/runner v2.339.1, ExecutionContext.cs). Where the rows do
# not all fit, the line names as many as fit from the front of that order and ends with
# '; <n> of <m> advisories left out'.
# Exit 0 when every binary has its notice. Exit 1, one '::error::go-function-notice: ' line and
# nothing on standard output, for a table row that cannot be read, for an '> **input error**' line
# of the report, and for a report with no binary's heading: a notice counted from any of these
# would read like a measured binary. Exit 2 for a wrong call, or a report that is missing or empty.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: go-function-notice.sh <reference> <report.md>" >&2
  exit 2
fi
if [ ! -f "$2" ] || [ ! -s "$2" ]; then
  echo "go-function-notice.sh: no report to read: $2 is missing or empty" >&2
  exit 2
fi

# LC_ALL=C makes length() count bytes in gawk as it does in mawk. The reference goes in through
# the environment, since -v would read a backslash as an escape, and the report on standard input,
# since awk takes a file name holding '=' for an assignment.
REF="$1" LC_ALL=C awk '
  function trim(s) { gsub(/^ +| +$/, "", s); return s }
  function red(why) {
    print "::error::go-function-notice: " (label == "" ? "" : label ": ") why ", so no notice is written (Req 6.77)" > "/dev/stderr"
    failed = 1
    exit 1
  }
  # The section that just ended becomes its notice. Notices are kept back until the whole report
  # has been read, so that a later fault leaves standard output empty.
  function flush(   head, line, front, cut, i) {
    if (label == "") return
    head = ENVIRON["REF"] ": " label ": " p+0 " listed functions present, " k+0 " package present without a listed function, " a+0 " no listed package present, " n+0 " not measured"
    line = head
    for (i = 1; i <= m; i++) line = line part[i]
    if (length(line) > 4000) {
      line = head "; " m " of " m " advisories left out"
      front = head
      for (i = 1; i < m; i++) {
        front = front part[i]
        cut = front "; " (m - i) " of " m " advisories left out"
        if (length(cut) > 4000) break
        line = cut
      }
    }
    notice[++notices] = "::notice::" line
  }
  /^#### / { flush(); label = $0; sub(/^#### `/, "", label); sub(/`$/, "", label); p = k = a = n = m = 0; next }
  /^> \*\*input error\*\*/ { red("the report has an input error") }
  /^not measured: / { n++ }
  /^\| (Answer|---) \|/ { next }
  /^\|/ {
    if (label == "") red("line " NR " of the report is a table row before any binary")
    # Cells are counted from the right, because the reason in the first one may hold "|".
    cells = split($0, c, "|")
    answer = trim(c[2]); id = trim(c[cells-5]); aliases = trim(c[cells-4])
    if (cells < 8 || c[cells] != "" || id !~ /^(GO|x_DHC)-[0-9]+-[0-9]+$/) red("line " NR " of the report cannot be read as a table row")
    if (answer ~ /^not measured: /) { answer = "not measured"; n++ }
    else if (cells == 8 && answer == "listed functions present") p++
    else if (cells == 8 && answer == "package present, no listed function") k++
    else if (cells == 8 && answer == "no listed package present") a++
    else red("line " NR " of the report cannot be read as a table row")
    # Kept in the order of the notice: a string key of x_, year and number, highest first.
    split(id, piece, "-")
    key = (id ~ /^x_/ ? "1" : "0") sprintf("%012d%012d", piece[2], piece[3])
    for (i = m; i > 0 && rank[i] < key; i--) { rank[i+1] = rank[i]; part[i+1] = part[i] }
    rank[i+1] = key
    part[i+1] = "; " id (aliases == "" ? "" : " (" aliases ")") ": " answer
    m++
  }
  END {
    if (failed) exit 1
    flush()
    if (!notices) { label = ""; red("the report names no binary") }
    for (i = 1; i <= notices; i++) print notice[i]
  }' <"$2"
