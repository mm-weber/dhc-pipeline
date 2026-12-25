#!/usr/bin/env bash
# Tests for scripts/lint-live-evidence.sh: the live-evidence ledger covers
# every criterion (task 16.1, Req 7.11). docs/live-evidence.md carries one row
# per criterion the requirements name, and this lint holds that a criterion
# cannot arrive without its evidence obligation: every criterion number in
# requirements.md has exactly one row, every row names a criterion that
# exists (a retired number never gets a row back), every row carries one of
# the four statuses (exercised, defect, drill 16.N, unexercised) and every row
# says what its evidence or its reason is. An unexercised row's reason names
# one of three kinds: 'harms consumers: <why>', the first reason Req 7.11
# admits; 'carried to the successor: <event>', the second, by a maintainer's
# decision, which passes with or without --cut as the first does; or
# 'awaiting: <event>', allowed until the track's cut; with --cut (task 12.1)
# an awaiting row fails. Every exercised or defect row cites at least one
# triage/LOG.md heading, 'LOG <date>' as the ledger writes it or the anchor
# forms lint-log-anchors.sh reads ('LOG.md <date>', 'LOG.md#<slug>', with or
# without 'triage/'), and every citation resolves, by that script's resolver
# (F31, owner 2026-11-28). A row carried to the successor cites the LOG
# heading of its decision, and that citation resolves, as an exercised or
# defect row's does (task 28.2); a drill row, a 'harms consumers:' row and an
# 'awaiting:' row are asked for none.
#
# Row shape, the ledger's own: a Markdown table row whose first cell is the
# criterion number:
#   | 6.55 | mechanism | status | first live exercise | evidence | induced by |
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-live-evidence.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

fresh() { # a sandbox with a three-criterion spec (2.2 is a retired number) and a LOG with two day headings
  SB=$(mktemp -d); mkdir -p "$SB/.specs/dhc-catalogue-mvp" "$SB/docs" "$SB/triage"
  cat > "$SB/triage/LOG.md" <<'EOF'
# Triage log

## Rules this log holds itself to

prose

## 2026-08-04 first treatment of CVE-2026-27145 (#22)

### Scope note

reasoning

## 2026-08-05 the tempo fix (#23)

reasoning, and a date in prose: 2026-08-06
EOF
  cat > "$SB/.specs/dhc-catalogue-mvp/requirements.md" <<'EOF'
# Requirements

## Requirements

### Requirement 1: One

1. THE Catalogue SHALL do the first thing.
2. THE Catalogue SHALL do the second thing.

### Requirement 2: Two

1. WHEN something happens THE CI Pipeline SHALL react.
3. IF a thing is wrong THEN THE CI Pipeline SHALL fail validation naming it.
EOF
}
ledger() { # writes the ledger from the rows given as arguments (full table rows)
  {
    echo "# Live evidence"
    echo
    echo "| Criterion | Mechanism | Status | First live exercise | Evidence | Induced by |"
    echo "|---|---|---|---|---|---|"
    printf '%s\n' "$@"
  } > "$SB/docs/live-evidence.md"
}
R11='| 1.1 | the first thing | exercised | 2026-07-21 | build run 29817266076; LOG 2026-08-04. | nature |'
R12='| 1.2 | the second thing | defect | 2026-09-01 | the field is empty in every attested report, measured 2026-09-27 (LOG 2026-08-05) | nature |'
R21='| 2.1 | the reaction | drill 16.4 | | the step has run daily since 2026-07-29 with nothing to warn about | pull request |'
R23='| 2.3 | the refusal | unexercised | | awaiting: a 16.15 commit adding the violation | pull request |'
run() { "$LINT" "$SB" 2>&1; }

# 1: a complete ledger passes and the summary counts the statuses
fresh; ledger "$R11" "$R12" "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && grep -q "lint-live-evidence: 4 criteria, one ledger row each (1 exercised, 1 defect, 1 drill, 1 unexercised)" <<<"$out" \
  && pass "a complete ledger passes with the status counts" || fail "complete ledger" "rc=$rc" "$out"

# 2: a criterion without a row fails, naming the criterion and the ledger
fresh; ledger "$R11" "$R12" "$R21"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=docs/live-evidence.md::live evidence (Req 7.11): criterion 2.3 has no ledger row" <<<"$out" \
  && pass "a missing criterion is named" || fail "missing criterion" "rc=$rc" "$out"

# 3: a row for a number the requirements do not carry fails (2.2 is retired)
fresh; ledger "$R11" "$R12" "$R21" "$R23" '| 2.2 | a ghost | exercised | 2026-07-21 | run 1 | nature |'
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.2 names no criterion in requirements.md" <<<"$out" \
  && pass "a row for a retired number is refused" || fail "retired number" "rc=$rc" "$out"

# 4: two rows for one criterion fail
fresh; ledger "$R11" "$R12" "$R21" "$R23" "$R11"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=docs/live-evidence.md::live evidence (Req 7.11): criterion 1.1 has 2 ledger rows" <<<"$out" \
  && pass "a duplicate row is refused" || fail "duplicate row" "rc=$rc" "$out"

# 5: a status outside the four is refused, naming the row and the value
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | pending | | later | pull request |'
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 status 'pending' is not exercised, defect, drill 16.N or unexercised" <<<"$out" \
  && pass "an unknown status is refused" || fail "unknown status" "rc=$rc" "$out"

# 6: a drill status must name a task of group 16
fresh; ledger "$R11" "$R12" '| 2.1 | the reaction | drill 15.2 | | later | pull request |' "$R23"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "row 2.1 status 'drill 15.2' is not exercised, defect, drill 16.N or unexercised" <<<"$out" \
  && pass "a drill outside group 16 is refused" || fail "drill outside 16" "rc=$rc" "$out"

# 7: an empty evidence cell is refused: every row says what it rests on or why not
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | | pull request |'
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 carries no evidence or reason" <<<"$out" \
  && pass "an empty evidence cell is refused" || fail "empty evidence" "rc=$rc" "$out"

# 8: an empty mechanism cell is refused too
fresh; ledger '| 1.1 | | exercised | 2026-07-21 | run 1 | nature |' "$R12" "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.1 names no mechanism" <<<"$out" \
  && pass "an empty mechanism cell is refused" || fail "empty mechanism" "rc=$rc" "$out"

# 9: a row with too few cells is refused by shape, not silently skipped
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised |'
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 has 3 cells, the ledger's rows have 6" <<<"$out" \
  && pass "a malformed row is refused" || fail "malformed row" "rc=$rc" "$out"

# 10: every failure is reported, not just the first
fresh; ledger "$R11" "$R12"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -q "criterion 2.1 has no ledger row" <<<"$out" && grep -q "criterion 2.3 has no ledger row" <<<"$out" \
  && pass "all missing criteria are named in one run" || fail "all failures reported" "rc=$rc" "$out"

# 11: no ledger is a non-evaluation, exit 2, never a pass
fresh; rm -f "$SB/docs/live-evidence.md"
out=$(run); rc=$?
[ "$rc" -eq 2 ] && grep -q "::error::lint-live-evidence: no docs/live-evidence.md under" <<<"$out" \
  && pass "a missing ledger is a refusal, exit 2" || fail "missing ledger" "rc=$rc" "$out"

# 12: no requirements file is a non-evaluation too
fresh; ledger "$R11"; rm -f "$SB/.specs/dhc-catalogue-mvp/requirements.md"
out=$(run); rc=$?
[ "$rc" -eq 2 ] && grep -q "::error::lint-live-evidence: no .specs/dhc-catalogue-mvp/requirements.md under" <<<"$out" \
  && pass "missing requirements are a refusal, exit 2" || fail "missing requirements" "rc=$rc" "$out"

# 13: the repository's own ledger covers the repository's own criteria
out=$("$LINT" "$HERE/.." 2>&1); rc=$?
[ "$rc" -eq 0 ] && grep -qE "lint-live-evidence: [0-9]+ criteria, one ledger row each" <<<"$out" \
  && pass "the real ledger covers the real requirements" || fail "real ledger" "rc=$rc" "$out"

# 14: an unexercised row whose reason is harm to consumers passes, with or without --cut
H23='| 2.3 | the refusal | unexercised | | harms consumers: deleting a published tag breaks every pinned pull | pull request |'
fresh; ledger "$R11" "$R12" "$R21" "$H23"
out=$(run); rc=$?
out2=$("$LINT" --cut "$SB" 2>&1); rc2=$?
[ "$rc" -eq 0 ] && [ "$rc2" -eq 0 ] && grep -q "(1 exercised, 1 defect, 1 drill, 1 unexercised)" <<<"$out2" \
  && pass "a harms-consumers reason passes, at the cut too" || fail "harms consumers" "rc=$rc" "$out" "rc2=$rc2" "$out2"

# 15: an unexercised reason of none of the three kinds fails by row id, naming all three kinds
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | no pull request has carried the violation; a 16.15 commit can add it | pull request |'
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 unexercised reason names none of 'harms consumers: <why>', 'carried to the successor: <event>' or 'awaiting: <event>'" <<<"$out" \
  && pass "a reason of no kind is refused" || fail "reason of no kind" "rc=$rc" "$out"

# 16: a kind with nothing after it fails, for all three kinds
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | harms consumers: | pull request |'
out=$(run); rc=$?
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | awaiting:   | pull request |'
out2=$(run); rc2=$?
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | carried to the successor: | pull request |'
out3=$(run); rc3=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 reason 'harms consumers:' gives no text after its kind" <<<"$out" \
  && [ "$rc2" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 reason 'awaiting:' gives no text after its kind" <<<"$out2" \
  && [ "$rc3" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 reason 'carried to the successor:' gives no text after its kind" <<<"$out3" \
  && pass "a kind without its text is refused" || fail "kind without text" "rc=$rc" "$out" "rc2=$rc2" "$out2" "rc3=$rc3" "$out3"

# 17: at the cut every awaiting row fails by id, naming its event; without --cut it passes (case 1)
fresh; ledger "$R11" "$R12" "$R21" "$R23"
out=$("$LINT" --cut "$SB" 2>&1); rc=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): 2.3 is still awaiting: a 16.15 commit adding the violation at the cut (Req 7.11)" <<<"$out" \
  && pass "an awaiting row fails at the cut" || fail "awaiting at the cut" "rc=$rc" "$out"

# 18: an exercised or a defect row that cites no LOG heading fails by row id; drill and unexercised rows need none (case 1)
fresh; ledger '| 1.1 | the first thing | exercised | 2026-07-21 | build run 29817266076 | nature |' \
  '| 1.2 | the second thing | defect | 2026-09-01 | the field is empty, measured 2026-09-27 | nature |' "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.1 exercised cites no LOG <date> heading (Req 7.11)" <<<"$out" \
  && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.2 defect cites no LOG <date> heading (Req 7.11)" <<<"$out" \
  && pass "an exercised or defect row without a LOG citation is refused" || fail "row without LOG citation" "rc=$rc" "$out"

# 19: a citation that resolves to no heading fails by row id, naming it; every citation is checked,
#     a good one beside it does not hide it, and a date that is only in prose is no heading
fresh; ledger '| 1.1 | the first thing | exercised | 2026-07-21 | build run 29817266076; LOG 2026-09-30. | nature |' \
  '| 1.2 | the second thing | defect | 2026-09-01 | measured 2026-09-27, LOG 2026-08-05 and LOG 2026-08-06 | nature |' \
  '| 2.1 | the reaction | exercised | 2026-08-04 | run 1, LOG.md#no-such-heading | pull request |' "$R23"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.1 cites 'LOG 2026-09-30', which resolves to no heading in triage/LOG.md" <<<"$out" \
  && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.2 cites 'LOG 2026-08-06', which resolves to no heading in triage/LOG.md" <<<"$out" \
  && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.1 cites 'LOG.md#no-such-heading', which resolves to no heading in triage/LOG.md" <<<"$out" \
  && ! grep -qF "'LOG 2026-08-05'" <<<"$out" \
  && pass "an unresolved LOG citation is named by row" || fail "unresolved LOG citation" "rc=$rc" "$out"

# 20: the anchor forms lint-log-anchors.sh reads resolve too: a day, a slug, with or without triage/
fresh; ledger '| 1.1 | the first thing | exercised | 2026-07-21 | run 1, triage/LOG.md 2026-08-04 | nature |' \
  '| 1.2 | the second thing | defect | 2026-09-01 | measured 2026-09-27, LOG.md#scope-note | nature |' \
  '| 2.1 | the reaction | exercised | 2026-08-05 | run 2, LOG.md 2026-08-05 | pull request |' "$R23"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && grep -q "(2 exercised, 1 defect, 0 drill, 1 unexercised)" <<<"$out" \
  && pass "the anchor forms resolve" || fail "anchor forms" "rc=$rc" "$out"

# 21: a reason's kind is read at its start, never anywhere in the text: a kind behind other words is no kind
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | see awaiting: x | pull request |'
out=$(run); rc=$?
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | note; harms consumers: y | pull request |'
out2=$(run); rc2=$?
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | see carried to the successor: x | pull request |'
out3=$(run); rc3=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 unexercised reason names none of 'harms consumers: <why>', 'carried to the successor: <event>' or 'awaiting: <event>'" <<<"$out" \
  && [ "$rc2" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 unexercised reason names none of 'harms consumers: <why>', 'carried to the successor: <event>' or 'awaiting: <event>'" <<<"$out2" \
  && [ "$rc3" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 unexercised reason names none of 'harms consumers: <why>', 'carried to the successor: <event>' or 'awaiting: <event>'" <<<"$out3" \
  && pass "a kind behind other words is no kind" || fail "kind not at the start" "rc=$rc" "$out" "rc2=$rc2" "$out2" "rc3=$rc3" "$out3"

# 22: LOG inside a longer word is no citation: 'CHANGELOG 2026-08-04' cites nothing
fresh; ledger '| 1.1 | the first thing | exercised | 2026-07-21 | build run 29817266076, CHANGELOG 2026-08-04 | nature |' "$R12" "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.1 exercised cites no LOG <date> heading (Req 7.11)" <<<"$out" \
  && pass "CHANGELOG is no LOG citation" || fail "CHANGELOG as a citation" "rc=$rc" "$out"

# 23: the resolver failing or answering short fails the lint naming the resolver, never a silent pass;
#     a stub lint-log-anchors.sh beside a sandbox copy of the lint
stubbed() { # $1: the stub's body (bash); runs the copied lint against the sandbox
  mkdir -p "$SB/scripts"; cp "$LINT" "$SB/scripts/lint-live-evidence.sh"
  printf '#!/usr/bin/env bash\n%s\n' "$1" > "$SB/scripts/lint-log-anchors.sh"
  "$SB/scripts/lint-live-evidence.sh" "$SB" 2>&1
}
fresh; ledger "$R11" "$R12" "$R21" "$R23"
out=$(stubbed 'shift 2; for c in "$@"; do printf "ok\t%s\n" "$c"; done; exit 3'); rc=$?
fresh; ledger "$R11" "$R12" "$R21" "$R23"
out2=$(stubbed 'shift 2; printf "ok\t%s\n" "$1"; exit 0'); rc2=$?
fresh; ledger "$R11" "$R12" "$R21" "$R23"
out3=$(stubbed 'exit 0'); rc3=$?
[ "$rc" -ne 0 ] && grep -qF "lint-log-anchors.sh resolve" <<<"$out" && ! grep -q "one ledger row each" <<<"$out" \
  && [ "$rc2" -ne 0 ] && grep -qF "lint-log-anchors.sh resolve" <<<"$out2" && ! grep -q "one ledger row each" <<<"$out2" \
  && [ "$rc3" -ne 0 ] && grep -qF "lint-log-anchors.sh resolve" <<<"$out3" && ! grep -q "one ledger row each" <<<"$out3" \
  && pass "a failing or short resolver fails the lint, naming it" || fail "resolver failure" "rc=$rc" "$out" "rc2=$rc2" "$out2" "rc3=$rc3" "$out3"

# 24: arguments after --cut root are a usage error, exit 2
fresh; ledger "$R11" "$R12" "$R21" "$R23"
out=$("$LINT" --cut "$SB" extra 2>&1); rc=$?
[ "$rc" -eq 2 ] && grep -qF "::error::lint-live-evidence: usage: lint-live-evidence.sh [--cut] [root]" <<<"$out" \
  && pass "an argument after --cut root is refused, exit 2" || fail "extra argument after --cut root" "rc=$rc" "$out"

# 25: the log's own title is no citation: a citation resolves to a dated entry heading or a heading inside one,
#     so 'LOG.md#triage-log' (the top heading) and a heading before the first entry do not count
fresh; ledger '| 1.1 | the first thing | exercised | 2026-07-21 | build run 29817266076; LOG.md#triage-log | nature |' \
  '| 1.2 | the second thing | defect | 2026-09-01 | measured 2026-09-27, triage/LOG.md#rules-this-log-holds-itself-to | nature |' "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.1 cites 'LOG.md#triage-log', which resolves to no dated entry in triage/LOG.md" <<<"$out" \
  && grep -qF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 1.2 cites 'triage/LOG.md#rules-this-log-holds-itself-to', which resolves to no dated entry in triage/LOG.md" <<<"$out" \
  && pass "the log's title is no citation" || fail "title anchor as a citation" "rc=$rc" "$out"

# 26: a line inside a fenced code block is no heading: a '# ...' comment there does not end the dated entry
fresh; cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-12-01 real entry

```sh
# list the symbols
go tool nm binary
```

### detail

reasoning
EOF
ledger '| 1.1 | the first thing | exercised | 2026-07-21 | build run 29817266076; LOG.md#detail | nature |' "$R12" "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && grep -q "(1 exercised, 1 defect, 1 drill, 1 unexercised)" <<<"$out" \
  && pass "a fenced line does not end a dated entry" || fail "fenced line in a dated entry" "rc=$rc" "$out"

# 27: backticks open a block only when no further backtick follows on the line (case 7b of
#     lint-log-anchors_test.sh): '```make lint``` prints the rule' is inline code, so the heading below it
#     is still a heading of the dated entry
fresh; cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-12-01 real entry

```make lint``` prints the rule

### after inline code
EOF
ledger '| 1.1 | the first thing | exercised | 2026-07-21 | run 1, LOG.md#after-inline-code | nature |' "$R12" "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && grep -q "(1 exercised, 1 defect, 1 drill, 1 unexercised)" <<<"$out" \
  && pass "inline code of three backticks opens no block" || fail "inline code taken for a fence" "rc=$rc" "$out"

# 28: the other fence shapes of case 7c there: a tilde fence opens whatever follows it on the line, a fence
#     may sit three spaces in, and neither a shorter closer, one of the other character nor one with text
#     closes it; a '#' line taken for a heading would end the dated entry before the headings cited
fresh; cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-12-01 real entry

~~~ with a `backtick`
# in a tilde fence
~~~

### after the tilde fence

   ```
# in an indented fence
   ```

### after the indented fence

````text
```
# past a shorter closer
````

### after the shorter closer

```text
~~~
# past a closer of the other character
```

### after the other closer

```text
``` with text
# past a closer with text
```

### after the closer with text
EOF
ledger '| 1.1 | the first thing | exercised | 2026-07-21 | run 1, LOG.md#after-the-tilde-fence, LOG.md#after-the-indented-fence, LOG.md#after-the-shorter-closer, LOG.md#after-the-other-closer, LOG.md#after-the-closer-with-text | nature |' \
  "$R12" "$R21" "$R23"
out=$(run); rc=$?
[ "$rc" -eq 0 ] && grep -q "(1 exercised, 1 defect, 1 drill, 1 unexercised)" <<<"$out" \
  && pass "tilde and indented fences hold, and a false closer does not end a block" || fail "fence shapes" "rc=$rc" "$out"

# 29: an unexercised row carried to the successor passes, with or without --cut, and the summary still counts
#     it as unexercised; its reason cites the LOG entry of the owner's decision, a dated heading the sandbox holds
C23="| 2.3 | the refusal | unexercised | | carried to the successor: a day a review-by date has passed. The owner's decision, LOG 2026-08-04. | pull request |"
fresh; ledger "$R11" "$R12" "$R21" "$C23"
out=$(run); rc=$?
out2=$("$LINT" --cut "$SB" 2>&1); rc2=$?
[ "$rc" -eq 0 ] && grep -q "(1 exercised, 1 defect, 1 drill, 1 unexercised)" <<<"$out" \
  && [ "$rc2" -eq 0 ] && grep -q "(1 exercised, 1 defect, 1 drill, 1 unexercised)" <<<"$out2" \
  && pass "a carried row passes, at the cut too" || fail "carried to the successor" "rc=$rc" "$out" "rc2=$rc2" "$out2"

# 30: a carried row that cites no LOG heading for its decision fails by row id, with or without --cut: the
#     decision that carries a mechanism to the successor is an entry in triage/LOG.md, and the row names it;
#     a harms-consumers row and an awaiting row are asked for none (cases 14 and 1)
fresh; ledger "$R11" "$R12" "$R21" '| 2.3 | the refusal | unexercised | | carried to the successor: a day a review-by date has passed | pull request |'
out=$(run); rc=$?
out2=$("$LINT" --cut "$SB" 2>&1); rc2=$?
[ "$rc" -eq 1 ] && grep -qxF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 carried to the successor cites no LOG <date> heading for its decision (Req 7.11)" <<<"$out" \
  && [ "$rc2" -eq 1 ] && grep -qxF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 carried to the successor cites no LOG <date> heading for its decision (Req 7.11)" <<<"$out2" \
  && pass "a carried row without a LOG citation is refused, at the cut too" || fail "carried row without LOG citation" "rc=$rc" "$out" "rc2=$rc2" "$out2"

# 31: a carried row's citation is resolved as an exercised row's is (case 19): one that resolves to no heading
#     fails by row id, naming it, and is not reported as a missing citation; the sandbox LOG has no heading
#     of 2026-09-30
fresh; ledger "$R11" "$R12" "$R21" "| 2.3 | the refusal | unexercised | | carried to the successor: a day a review-by date has passed. The owner's decision, LOG 2026-09-30. | pull request |"
out=$(run); rc=$?
[ "$rc" -eq 1 ] && grep -qxF "::error file=docs/live-evidence.md::live evidence (Req 7.11): row 2.3 cites 'LOG 2026-09-30', which resolves to no heading in triage/LOG.md" <<<"$out" \
  && ! grep -qF "cites no LOG <date> heading" <<<"$out" \
  && pass "a carried row's unresolved LOG citation is named by row" || fail "carried row with an unresolved LOG citation" "rc=$rc" "$out"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all lint-live-evidence tests passed"; else echo "$FAILURES lint-live-evidence test(s) FAILED"; exit 1; fi
