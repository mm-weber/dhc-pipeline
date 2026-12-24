#!/usr/bin/env bash
# Tests for scripts/lint-log-anchors.sh: F13's mechanical link (task 13.6,
# Req 9.18). triage/LOG.md stays prose; what the lint holds is that every
# accepted-risk exception's `ref:` and every VEX source statement's log
# citation resolves to a real heading, and that every decision carries one.
# Two citation forms, as the records already use them: `LOG.md#<slug>` (the
# heading's GitHub slug: lowercased, punctuation dropped, spaces to dashes)
# and `LOG.md <YYYY-MM-DD>` (a day heading of that date).
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-log-anchors.sh"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }

fresh() {
  SB=$(mktemp -d); mkdir -p "$SB/triage/accepted-risk" "$SB/triage/vex"
  cat > "$SB/triage/LOG.md" <<'EOF'
# triage log

## Rules this log holds itself to

prose

## 2026-08-04 — first treatment: CVE-2026-27145 (#22)

### TRANSFER — stdlib CVE-2026-27145, two bundled plugin binaries (#22)

reasoning

## 2026-08-05 — CVE-2026-21728 is fixed in what we ship (#23)

### FIXED — `github.com/grafana/tempo`, scoped to 13.1.1-alpine3.23 (#23)

reasoning
EOF
}
exception() { # file ref (the ignorefile shape: a vulnerabilities: list)
  cat > "$1" <<EOF
vulnerabilities:
  - id: CVE-2026-27145
    treatment: transfer
    owner: maintainer
    ref: "$2"
    blocked: "no release"
    statement: "transfer: waiting"
    decided_at: 2026-08-04
    expired_at: 2026-10-04
EOF
}
statement() { # file status notes
  cat > "$1" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-08-05T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-21728"},"status":"$2","products":[{"@id":"pkg:oci/grafana@13.1.5-alpine3.23"}],"status_notes":"$3"}]}
EOF
}
run() { "$LINT" "$@" "$SB" 2>&1; }

# 1: both halves resolve: a slug ref, a dated citation
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-plugin-binaries-22"
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" fixed "Commit ancestry; see triage/LOG.md 2026-08-05."
out=$(run all); rc=$?
[ "$rc" -eq 0 ] && grep -q "lint-log-anchors: 1 exception ref(s) and 1 statement citation(s) resolve to LOG.md headings" <<<"$out" && pass "a slug ref and a dated citation both resolve" || fail "both resolve" "rc=$rc" "$out"

# 2: a slug that names no heading fails, naming the file, the ref and the nearest heading
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-binaries-22"
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" fixed "see triage/LOG.md 2026-08-05."
out=$(run all); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=triage/accepted-risk/grafana.yaml::LOG anchor (Req 9.18): CVE-2026-27145 ref 'LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-binaries-22' resolves to no heading in triage/LOG.md" <<<"$out" && pass "an unresolvable ref fails naming the entry and the ref" || fail "unresolvable ref" "rc=$rc" "$out"
grep -q "nearest: LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-plugin-binaries-22" <<<"$out" && pass "and suggests the nearest heading" || fail "nearest" "$out"

# 3: a dated citation with no day heading fails
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-plugin-binaries-22"
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" fixed "see triage/LOG.md 2026-08-06."
out=$(run all); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=triage/vex/CVE-2026-21728.openvex.json::LOG anchor (Req 9.18): statement CVE-2026-21728 (fixed) cites 'triage/LOG.md 2026-08-06', and no heading of that day exists in triage/LOG.md" <<<"$out" && pass "a dated citation without a day heading fails by name" || fail "dated missing" "rc=$rc" "$out"

# 4: a decision without any citation is a decision without a heading: fails
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-plugin-binaries-22"
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" not_affected "the handler is never routed."
out=$(run all); rc=$?
[ "$rc" -eq 1 ] && grep -q "::error file=triage/vex/CVE-2026-21728.openvex.json::LOG anchor (Req 9.18): statement CVE-2026-21728 (not_affected) cites no triage/LOG.md heading; every decision has one" <<<"$out" && pass "a statement without a citation fails" || fail "no citation" "rc=$rc" "$out"
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" ""
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" fixed "see triage/LOG.md 2026-08-05."
out=$(run all); rc=$?
[ "$rc" -eq 1 ] && grep -q "CVE-2026-27145 ref '' resolves to no heading" <<<"$out" && pass "an empty ref fails" || fail "empty ref" "rc=$rc" "$out"

# 5: the halves run alone: refs (what lint-accepted-risk.sh calls) and statements
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-plugin-binaries-22"
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" fixed "no citation here"
out=$(run refs); rc=$?
[ "$rc" -eq 0 ] && grep -q "1 exception ref(s)" <<<"$out" && ! grep -q "statement citation" <<<"$out" && pass "refs half alone ignores the statements" || fail "refs half" "rc=$rc" "$out"
out=$(run statements); rc=$?
[ "$rc" -eq 1 ] && grep -q "cites no triage/LOG.md heading" <<<"$out" && pass "statements half alone fails on the missing citation" || fail "statements half" "rc=$rc" "$out"

# 6: the slug rule is GitHub's: backticks, slashes, parentheses and commas dropped, the em dash dropped
#    leaving its two spaces (so a double dash, which is what GitHub's anchor carries), spaces to dashes
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#fixed--githubcomgrafanatempo-scoped-to-1311-alpine323-23"
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" fixed "see triage/LOG.md 2026-08-05."
out=$(run all); rc=$?
[ "$rc" -eq 0 ] && pass "a heading with backticks, slashes, dots and a hash slugs the GitHub way" || fail "slug rule" "rc=$rc" "$out"

# 7: a slug citation inside a statement's notes resolves too (the same form as a ref)
fresh
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#transfer--stdlib-cve-2026-27145-two-bundled-plugin-binaries-22"
statement "$SB/triage/vex/CVE-2026-21728.openvex.json" fixed "see triage/LOG.md#fixed--githubcomgrafanatempo-scoped-to-1311-alpine323-23"
out=$(run all); rc=$?
[ "$rc" -eq 0 ] && pass "a slug citation in status_notes resolves" || fail "slug in notes" "rc=$rc" "$out"

# 7a: a line inside a fenced code block is not a heading; the heading after the closing fence still is
fresh
cat >> "$SB/triage/LOG.md" <<'EOF'

```text
## fake heading
```

## after the fence
EOF
out=$("$LINT" resolve "$SB" "LOG.md#fake-heading" "LOG.md#after-the-fence" 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$out" = "$(printf 'no\tLOG.md#fake-heading\nok\tLOG.md#after-the-fence')" ] \
  && pass "a line inside a fenced code block is not a heading" || fail "heading inside a fence" "rc=$rc" "$out"

# 7b: backticks open a block only when no further backtick follows on the line, as GitHub renders it:
#     '```make lint``` prints the rule' is inline code, so the heading below it is still a heading
fresh
cat >> "$SB/triage/LOG.md" <<'EOF'

```make lint``` prints the rule

## after inline code
EOF
out=$("$LINT" resolve "$SB" "LOG.md#after-inline-code" 2>&1); rc=$?
[ "$rc" -eq 0 ] && [ "$out" = "$(printf 'ok\tLOG.md#after-inline-code')" ] \
  && pass "three backticks with a further backtick on the line are inline code, not a fence" || fail "inline code taken for a fence" "rc=$rc" "$out"

# 7c: fences that must keep working: a tilde fence opens whatever follows it on the line, a fence may sit
#     three spaces in, and neither a shorter closer, one of the other character nor one with text closes it
fresh
cat >> "$SB/triage/LOG.md" <<'EOF'

~~~ with a `backtick`
## in a tilde fence
~~~

## after the tilde fence

   ```
## in an indented fence
   ```

## after the indented fence

````text
```
## past a shorter closer
~~~~
## past a closer of the other character
```` with text
## past a closer with text
````

## after the long fence
EOF
out=$("$LINT" resolve "$SB" "LOG.md#in-a-tilde-fence" "LOG.md#after-the-tilde-fence" \
  "LOG.md#in-an-indented-fence" "LOG.md#after-the-indented-fence" "LOG.md#past-a-shorter-closer" \
  "LOG.md#past-a-closer-of-the-other-character" "LOG.md#past-a-closer-with-text" "LOG.md#after-the-long-fence" 2>&1); rc=$?
want=$(printf '%s\tLOG.md#%s\n' no in-a-tilde-fence ok after-the-tilde-fence no in-an-indented-fence ok after-the-indented-fence \
  no past-a-shorter-closer no past-a-closer-of-the-other-character no past-a-closer-with-text ok after-the-long-fence)
[ "$rc" -eq 0 ] && [ "$out" = "$want" ] \
  && pass "tilde and indented fences hold, and a false closer does not end a block" || fail "fence shapes" "rc=$rc" "$out"

# 8: no LOG at all is a refusal
fresh; rm "$SB/triage/LOG.md"
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#x"
out=$(run all); rc=$?
[ "$rc" -eq 2 ] && grep -q "no triage/LOG.md" <<<"$out" && pass "a missing LOG refuses" || fail "missing LOG" "rc=$rc" "$out"

# 9: F22 (Req 6.14, option 2, the owner's option A of 2026-12-02): a statement whose justification
#    is vulnerable_code_not_in_execute_path needs an evidence kind, one of govulncheck, callers
#    (F67's FR-7, Req 6.15), function-table, structural, found either in the LOG section it cites
#    (the cited heading up to the next heading of the same or a higher level) as
#    'Evidence kind: <kind>', or in any LOG section as 'Evidence kind (<CVE id>): <kind>'.
#    Statements with other justifications are not asked.
H349='2026-10-21: not affected, CVE-2026-100349, the grafana server links no response validator (#287)'
S349='2026-10-21-not-affected-cve-2026-100349-the-grafana-server-links-no-response-validator-287'
nie_log() { # line in the cited section, line in its subsection, line in the next same-level section
  fresh
  cat >> "$SB/triage/LOG.md" <<EOF

## $H349

reasoning

$1

### Measured, the function table

$2

## 2026-10-22: a later entry

$3
EOF
}
nie() { # justification notes (written into the current sandbox)
  cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-21T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-100349"},"status":"not_affected","justification":"$1","products":[{"@id":"pkg:oci/grafana@13.1.7-alpine3.23"}],"status_notes":"$2"}]}
EOF
}
refused_by_name() { # label out rc: exit 1, exactly one ::error line, naming the file, the CVE and the cited heading
  local label="$1" out="$2" rc="$3" errs n
  errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
  if [ "$rc" -eq 1 ] && [ "$n" -eq 1 ] \
     && grep -qF "::error file=triage/vex/CVE-2026-100349.openvex.json::" <<<"$errs" \
     && grep -qF "CVE-2026-100349" <<<"${errs#*::error file=triage/vex/CVE-2026-100349.openvex.json::}" \
     && { grep -qF "$H349" <<<"$errs" || grep -qF "$S349" <<<"$errs"; }; then
    pass "$label"
  else
    fail "$label" "rc=$rc errors=$n" "$out"
  fi
}
cite349="the pclntab measurement; see triage/LOG.md#$S349."

# 9a: the kind in the cited section passes
nie_log "Evidence kind: function-table" "" ""
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && grep -q "1 statement citation(s)" <<<"$out" && pass "an execute-path statement with 'Evidence kind: function-table' in its cited section passes" || fail "kind in cited section" "rc=$rc" "$out"

# 9b: the cited section runs through its subsections: a kind under a ### of the cited ## counts
nie_log "" "Evidence kind: govulncheck" ""
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && grep -q "1 statement citation(s)" <<<"$out" && pass "a kind in a subsection of the cited heading counts" || fail "kind in subsection" "rc=$rc" "$out"

# 9c: a kind line naming this CVE in another section counts (the dated entry option A adds)
nie_log "" "" "Evidence kind (CVE-2026-100349): structural"
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && grep -q "1 statement citation(s)" <<<"$out" && pass "'Evidence kind (CVE-2026-100349): structural' in a later section counts" || fail "CVE kind elsewhere" "rc=$rc" "$out"

# 9d: a dated citation reads the day heading's section
nie_log "Evidence kind: function-table" "" ""
nie vulnerable_code_not_in_execute_path "the pclntab measurement; see triage/LOG.md 2026-10-21."
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && grep -q "1 statement citation(s)" <<<"$out" && pass "a dated citation finds the kind in that day's section" || fail "kind via dated citation" "rc=$rc" "$out"

# 9e: no kind anywhere is refused by name
nie_log "" "" ""
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
refused_by_name "an execute-path statement with no evidence kind anywhere is refused by name" "$out" "$rc"

# 9f: an unknown kind is refused
nie_log "Evidence kind: reachability" "" ""
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
refused_by_name "an unknown evidence kind ('reachability') is refused by name" "$out" "$rc"

# 9g: a kind line for another CVE only is refused
nie_log "" "" "Evidence kind (CVE-2026-100351): function-table"
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
refused_by_name "a kind line for another CVE only is refused by name" "$out" "$rc"

# 9h: a bare kind line in the next same-level section is outside the cited section: refused
nie_log "" "" "Evidence kind: function-table"
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
refused_by_name "a bare kind line after the cited section ends is refused by name" "$out" "$rc"

# 9i: other justifications are not asked
nie_log "" "" ""
nie component_not_present "$cite349"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && grep -q "1 statement citation(s)" <<<"$out" && pass "a statement with another justification needs no evidence kind" || fail "other justification" "rc=$rc" "$out"

# 9j: FR-7 (Req 6.15; task 5.1): the fourth kind, callers (a present function and every call into it,
#     with the code that holds the call and why it never runs), passes in the cited section as 9a's kind does
nie_log "Evidence kind: callers" "" ""
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" && grep -q "1 statement citation(s)" <<<"$out" && pass "an execute-path statement with 'Evidence kind: callers' in its cited section passes" || fail "callers in cited section" "rc=$rc" "$out"

# 9k: FR-7 (Req 6.15; task 5.1): callers in the second form, a kind line naming this CVE in a later
#     section, passes as 9c's structural does
nie_log "" "" "Evidence kind (CVE-2026-100349): callers"
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" && grep -q "1 statement citation(s)" <<<"$out" && pass "'Evidence kind (CVE-2026-100349): callers' in a later section counts" || fail "callers in CVE form" "rc=$rc" "$out"

# 9l: F66 (the owner's option 2 of 2026-12-10; Req 6.15): the section a
#     not-in-execute-path statement cites must name the statement's CVE id.
#     Re-pointed to an unrelated entry, one with an evidence kind but about
#     another CVE, the statement is refused naming the citation and its CVE,
#     though CVE-2026-100349 is named elsewhere in the LOG (its own heading).
nie_log "" "" ""
S351='2026-10-23-not-affected-cve-2026-100351-the-plugin-links-no-parser-288'
cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-10-23: not affected, CVE-2026-100351, the plugin links no parser (#288)

Evidence kind: function-table
EOF
nie vulnerable_code_not_in_execute_path "the pclntab measurement; see triage/LOG.md#$S351."
out=$(run statements); rc=$?
errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
if [ "$rc" -eq 1 ] && [ "$n" -eq 1 ] \
   && grep -qF "::error file=triage/vex/CVE-2026-100349.openvex.json::" <<<"$errs" \
   && grep -qF "CVE-2026-100349" <<<"${errs#*::error file=triage/vex/CVE-2026-100349.openvex.json::}" \
   && grep -qF "$S351" <<<"$errs"; then
  pass "a cited section that never names the statement's CVE is refused, naming the citation and the CVE"
else
  fail "a cited section that never names the statement's CVE is refused, naming the citation and the CVE" "rc=$rc errors=$n" "$out"
fi

# 9m: F66, the other half of the owner's option 2: an alias the statement's
#     vulnerability carries counts as its id. The section names only the GHSA
#     id, never CVE-2026-100349, and passes. GHSA-4f8q-9m2v-c7xw is made up
#     (well formed, no real advisory); none of our six statements has aliases.
nie_log "" "" ""
SGHSA='2026-10-24-not-affected-ghsa-4f8q-9m2v-c7xw-the-grafana-server-links-no-response-validator-289'
cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-10-24: not affected, GHSA-4f8q-9m2v-c7xw, the grafana server links no response validator (#289)

Evidence kind: function-table
EOF
cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-24T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-100349","aliases":["GHSA-4f8q-9m2v-c7xw"]},"status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@13.1.7-alpine3.23"}],"status_notes":"the pclntab measurement; see triage/LOG.md#$SGHSA."}]}
EOF
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" && grep -q "1 statement citation(s)" <<<"$out" && pass "a cited section that names the statement's alias, not its CVE id, passes" || fail "alias in cited section" "rc=$rc" "$out"

# 9n: a citation of the log's level-1 heading cites the whole file: its section
#     runs to the next heading of the same or a higher level, and there is
#     none, so any CVE and any evidence kind in the file would count (review 2
#     of #536: all six real statements re-pointed there passed). Refused, by
#     name. fresh's LOG opens with "# triage log" as triage/LOG.md opens with
#     "# Triage log"; both slug to triage-log.
nie_log "Evidence kind: function-table" "" ""
nie vulnerable_code_not_in_execute_path "the pclntab measurement; see triage/LOG.md#triage-log."
out=$(run statements); rc=$?
[ "$rc" -eq 1 ] && grep '^::error file=triage/vex/CVE-2026-100349.openvex.json::' <<<"$out" | grep -qF "LOG.md#triage-log" \
  && pass "a citation of the log's level-1 heading, the whole file, is refused by name" || fail "level-1 citation" "rc=$rc" "$out"

# 9o: aliases written as a string, not a list, are not one alias per letter.
#     Read letter by letter, a one-letter "alias" such as f is found in almost
#     any section (here in "function-table"), so 9l's unrelated citation would
#     pass. The statement is refused as in 9l, naming the citation and its CVE.
#     (Trivy refuses such a document itself: "unable to decode VEX".)
nie_log "" "" ""
cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-10-23: not affected, CVE-2026-100351, the plugin links no parser (#288)

Evidence kind: function-table
EOF
cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-24T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-100349","aliases":"GHSA-4f8q-9m2v-c7xw"},"status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@13.1.7-alpine3.23"}],"status_notes":"the pclntab measurement; see triage/LOG.md#$S351."}]}
EOF
out=$(run statements); rc=$?
[ "$rc" -eq 1 ] && grep '^::error file=triage/vex/CVE-2026-100349.openvex.json::' <<<"$out" \
  | sed 's/^::error file=triage\/vex\/CVE-2026-100349.openvex.json:://' | grep -F "$S351" | grep -qF "CVE-2026-100349" \
  && pass "aliases written as a string do not let an unrelated section pass; refused naming the citation and the CVE" || fail "aliases as a string" "rc=$rc" "$out"

# 9p: an alias counts only when it has the shape of an advisory id (CVE-, GHSA-
#     or GO-, the three our triage reads). A word such as grafana says nothing
#     about the cited section: 9l's unrelated entry, here naming grafana but
#     never CVE-2026-100349, is refused, naming the citation and the CVE.
nie_log "" "" ""
cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-10-23: not affected, CVE-2026-100351, the plugin links no parser (#288)

The grafana image's zipkin plugin links no parser.

Evidence kind: function-table
EOF
cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-24T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-100349","aliases":["grafana"]},"status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@13.1.7-alpine3.23"}],"status_notes":"the pclntab measurement; see triage/LOG.md#$S351."}]}
EOF
out=$(run statements); rc=$?
[ "$rc" -eq 1 ] && grep '^::error file=triage/vex/CVE-2026-100349.openvex.json::' <<<"$out" \
  | sed 's/^::error file=triage\/vex\/CVE-2026-100349.openvex.json:://' | grep -F "$S351" | grep -qF "CVE-2026-100349" \
  && pass "an alias that is not an advisory id (grafana) does not let an unrelated section pass; refused naming the citation and the CVE" || fail "alias not an advisory id" "rc=$rc" "$out"

# 9q: a statement whose vulnerability is a bare string, not an object, is named
#     as malformed, not a Python traceback: a crash names no file and no
#     statement, and validate's step would only say the lint failed. The
#     citation resolves and its section names the CVE with an evidence kind,
#     so the shape is the one thing wrong. (Exit 1 alone cannot tell the two
#     apart: an uncaught exception exits 1 too.)
nie_log "Evidence kind: function-table" "" ""
cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-21T00:00:00Z","version":1,
 "statements":[{"vulnerability":"CVE-2026-100349","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@13.1.7-alpine3.23"}],"status_notes":"$cite349"}]}
EOF
out=$(run statements); rc=$?
[ "$rc" -eq 1 ] && ! grep -qF "Traceback" <<<"$out" \
  && grep '^::error file=triage/vex/CVE-2026-100349.openvex.json::' <<<"$out" | grep -qiF "malformed" \
  && pass "a vulnerability written as a bare string is named as malformed, with no traceback" || fail "vulnerability as a bare string" "rc=$rc" "$out"

# 9r: an id that is the start of another id is not named by it: a section
#     naming only CVE-2026-100352 does not name CVE-2026-10035, so a statement
#     on CVE-2026-10035 citing that entry is refused, naming the citation and
#     its CVE. A plain substring test would let it pass.
fresh
S352='2026-10-23-not-affected-cve-2026-100352-the-grafana-server-never-selects-kin-openapis-json-schema-2020-12-validator-275'
cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-10-23: not affected, CVE-2026-100352, the grafana server never selects kin-openapi's JSON schema 2020-12 validator (#275)

Evidence kind: function-table
EOF
cat > "$SB/triage/vex/CVE-2026-10035.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-23T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-10035"},"status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@13.1.7-alpine3.23"}],"status_notes":"the pclntab measurement; see triage/LOG.md#$S352."}]}
EOF
out=$(run statements); rc=$?
[ "$rc" -eq 1 ] && grep '^::error file=triage/vex/CVE-2026-10035.openvex.json::' <<<"$out" \
  | sed 's/^::error file=triage\/vex\/CVE-2026-10035.openvex.json:://' | grep -F "$S352" | grep -qE 'CVE-2026-10035([^0-9]|$)' \
  && pass "an id that is the start of another (CVE-2026-10035 in CVE-2026-100352) is not named by it" || fail "id prefix of another" "rc=$rc" "$out"

# 9s: the closing line counts a cited section that does not name the CVE in
#     those words, not as a citation that does not resolve: 9l's statement
#     resolves, so "do not resolve" would send the reader looking for a broken
#     link that is not there.
nie_log "" "" ""
cat >> "$SB/triage/LOG.md" <<'EOF'

## 2026-10-23: not affected, CVE-2026-100351, the plugin links no parser (#288)

Evidence kind: function-table
EOF
nie vulnerable_code_not_in_execute_path "the pclntab measurement; see triage/LOG.md#$S351."
out=$(run statements); rc=$?
last=$(tail -n 1 <<<"$out")
[ "$rc" -eq 1 ] && grep -qF "lint-log-anchors: 1 vulnerable_code_not_in_execute_path statement(s) cite no section that names their CVE id or an alias" <<<"$last" \
  && ! grep -qF "do not resolve" <<<"$last" \
  && pass "the closing line counts it as a section not naming the CVE, not as a citation that does not resolve" || fail "closing line words for F66" "rc=$rc" "$out"

# 9t: the closing line counts a malformed statement (9q's shape) as malformed,
#     not as a citation that does not resolve: its citation resolves, so
#     "1 citation(s) do not resolve" would send the reader to the wrong fault.
nie_log "Evidence kind: function-table" "" ""
cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-21T00:00:00Z","version":1,
 "statements":[{"vulnerability":"CVE-2026-100349","status":"not_affected","justification":"vulnerable_code_not_in_execute_path","products":[{"@id":"pkg:oci/grafana@13.1.7-alpine3.23"}],"status_notes":"$cite349"}]}
EOF
out=$(run statements); rc=$?
last=$(tail -n 1 <<<"$out")
[ "$rc" -eq 1 ] && grep -qE '(^|[ :;])1 [^;]*malformed' <<<"$last" && ! grep -qF "do not resolve" <<<"$last" \
  && pass "the closing line counts a malformed statement as malformed, not as a citation that does not resolve" || fail "closing line words for a malformed statement" "rc=$rc" "$out"

# 9u: a statement that is not an object at all (a bare string in the
#     statements list) is named as malformed too, not a Python traceback, for
#     9q's reason: a crash names no file and no statement.
nie_log "Evidence kind: function-table" "" ""
cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<'EOF'
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-21T00:00:00Z","version":1,
 "statements":["CVE-2026-100349"]}
EOF
out=$(run statements); rc=$?
[ "$rc" -eq 1 ] && ! grep -qF "Traceback" <<<"$out" \
  && grep '^::error file=triage/vex/CVE-2026-100349.openvex.json::' <<<"$out" | grep -qiF "malformed" \
  && pass "a statement written as a bare string is named as malformed, with no traceback" || fail "statement as a bare string" "rc=$rc" "$out"

# 9v: a '# comment' line inside a fenced block of the cited section does not end that section, so the
#     'Evidence kind:' line after the block still counts
nie_log $'```sh\n# comment\n```\n\nEvidence kind: function-table' "" ""
nie vulnerable_code_not_in_execute_path "$cite349"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" && grep -q "1 statement citation(s)" <<<"$out" \
  && pass "a fenced '# comment' line does not end the cited section before its evidence kind" || fail "comment in a fence" "rc=$rc" "$out"

# 10: Req 6.74 (FR-5 of the track arm64-function-read_20261224; task 27.4): a not_affected statement
#     whose justification is vulnerable_code_not_in_execute_path is attached to every platform
#     manifest of its image, so its LOG entry cites one report for each platform. A report is what
#     the read of a published image prints (scripts/go-function-published.sh, Req 6.73), and a
#     cited report is one line, in a section the statement cites, that holds both
#       run <digits>
#       Go functions: <repository>:<tags> (<platform>, sha256:<64 hex>)
#     or such a line anywhere in the log that also names the statement's vulnerability id, or an
#     alias the statement carries: a published statement and a written LOG entry are not edited,
#     so a report read later, as for a platform a definition gains, is cited from a later entry,
#     as an evidence kind is.
#     The statement is asked for one such line for each product that is a pkg:oci purl and each
#     platform declared (platforms: in image/<name>/image.yaml) by the definitions that publish
#     that product's repository. The repository is the product's repository_url and, when the
#     product carries a version, the tags hold it. A product without a version is asked for each
#     platform alone, whatever the tags. A missing report is one ::error line on the statement's
#     file, which names the vulnerability, the repository (with its version when the product has
#     one), the platform and Req 6.74. A product no definition publishes has no platform to ask
#     for and is refused by name, since the decision is not recorded for a product no image is
#     published for. The rule comes after the checks of group 9 and replaces none of them.
#     Who is asked: a statement that names a measured evidence kind, which is govulncheck,
#     function-table or callers. One whose only kind is structural measures no binary and is not
#     asked, though one that names structural beside a measured kind is.
#     The rule's day is 2026-12-24: a statement whose own timestamp is of an earlier day in UTC
#     is kept as recorded and is not asked. One without a timestamp of its own, or with one that
#     cannot be read, is asked: the document's timestamp never counts. The day is read from the
#     parsed timestamp, never from its text.
#     The closing line counts the failures of this rule apart from the citations that do not
#     resolve.
#
# definition: a definition of the current sandbox, image/$1/image.yaml, which publishes the
# repository $2 for the platforms given. scripts/definition-lib.sh needs no more than that file and
# its top-level image: line to find it (definitions_publishing, published_repository): no name:,
# no tags: and no catalogue-policy.yaml. The platforms: list is what the rule reads beside it.
# Given no platform, the definition has no platforms: key at all.
definition() { # name repository platform... (written into the current sandbox)
  local name="$1" repository="$2"; shift 2
  mkdir -p "$SB/image/$name"
  { printf 'image: %s\n' "$repository"
    [ $# -eq 0 ] || { printf 'platforms:\n'; printf '  - %s\n' "$@"; }
  } > "$SB/image/$name/image.yaml"
}
# nie_on: CVE-2026-100349's document with one statement of that justification, which carries its
# own timestamp $1 and one product for each @id after it, and cites the section nie_log writes.
# The document's timestamp stays the day nie gives it, 2026-10-21, as it does in a file that a
# later statement is appended to. JUSTIFICATION, set for one call, names another justification,
# and ALIAS, set for one call, gives the vulnerability that one alias. Given an empty $1, the
# statement has no timestamp of its own.
nie_on() { # the statement's own timestamp, product @id... (written into the current sandbox)
  local stamp="$1" own="" aliases="" products="" id; shift
  [ -z "$stamp" ] || own="\"timestamp\":\"$stamp\","
  [ -z "${ALIAS:-}" ] || aliases=",\"aliases\":[\"$ALIAS\"]"
  for id in "$@"; do products="${products:+$products,}{\"@id\":\"$id\"}"; done
  cat > "$SB/triage/vex/CVE-2026-100349.openvex.json" <<EOF
{"@context":"https://openvex.dev/ns/v0.2.0","@id":"x","author":"t","timestamp":"2026-10-21T00:00:00Z","version":1,
 "statements":[{"vulnerability":{"name":"CVE-2026-100349"$aliases},"status":"not_affected","justification":"${JUSTIFICATION:-vulnerable_code_not_in_execute_path}",$own"products":[$products],"status_notes":"the read of the published image; see triage/LOG.md#$S349."}]}
EOF
}
GRAFANA=ghcr.io/mm-weber/dhc/grafana
PRODUCT="pkg:oci/grafana@13.1.11-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
REPORT_AMD64="run 51615086375, Go functions: $GRAFANA:13.1.11-alpine3.23 (linux/amd64, sha256:86773a174c5f2623735b03364630f730353cd7d987595e0d075aed5910812698)"
REPORT_ARM64="run 51615086375, Go functions: $GRAFANA:13.1.11-alpine3.23 (linux/arm64, sha256:04dc43e5381d0c87e756a968c0a98d5a10dd66844b808621b4b7965f0a7f55da)"

# 10a: a statement recorded on the rule's day (its own timestamp is 2026-12-24T00:00:00Z) whose
#      cited section names its CVE and 'Evidence kind: govulncheck', so the checks of group 9 pass.
#      Its one product is grafana at 13.1.11-alpine3.23, and the sandbox's one definition publishes
#      that repository for linux/amd64 and linux/arm64. The cited section holds one report line,
#      for linux/amd64. The statement is refused with exactly one ::error line, on its file, which
#      names the CVE, the repository, the version, linux/arm64 and Req 6.74. No ::error line names
#      linux/amd64, whose report is cited, and nothing is a traceback.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
said=${errs#*::error file=triage/vex/CVE-2026-100349.openvex.json::}
if [ "$rc" -eq 1 ] && [ "$n" -eq 1 ] && ! grep -qF "Traceback" <<<"$out" \
   && grep -qF "::error file=triage/vex/CVE-2026-100349.openvex.json::" <<<"$errs" \
   && grep -qF "CVE-2026-100349" <<<"$said" && grep -qF "$GRAFANA" <<<"$said" && grep -qF "13.1.11-alpine3.23" <<<"$said" \
   && grep -qF "linux/arm64" <<<"$said" && grep -qF "Req 6.74" <<<"$said" && ! grep -qF "linux/amd64" <<<"$errs"; then
  pass "an execute-path statement of the rule's day that cites a report for linux/amd64 alone is refused, naming linux/arm64 and Req 6.74"
else
  fail "an execute-path statement of the rule's day that cites a report for linux/amd64 alone is refused, naming linux/arm64 and Req 6.74" "rc=$rc errors=$n" "$out"
fi
#      A guard, which passes before the rule exists and after it: the same sandbox built again,
#      the report line for linux/arm64 added to the cited section, exits 0 with no ::error line.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64"$'\n'"$REPORT_ARM64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" \
  && pass "the same statement with a report cited for each of the two platforms passes" || fail "a report cited for each platform" "rc=$rc" "$out"

# 10b: a statement recorded before the rule's day is kept as recorded and is not asked. 10a's
#      sandbox, a report for linux/amd64 alone, with the statement's own timestamp
#      2026-12-23T23:59:59Z, one second before the rule's day begins in UTC: exit 0, no ::error
#      line, and the closing line counts the statement's citation.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-23T23:59:59Z "$PRODUCT"
out=$(run statements); rc=$?
last=$(tail -n 1 <<<"$out")
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" && grep -qF "1 statement citation(s)" <<<"$last" \
  && pass "a statement whose own timestamp is one second before the rule's day is kept as recorded and is not asked" || fail "a statement dated before the rule's day" "rc=$rc" "$out"

# 10c: a statement whose only evidence kind is structural is not asked, since a structural
#      argument measures no binary and so has no report to cite. 10a's sandbox, a report for
#      linux/amd64 alone and the statement of the rule's day, with the cited section naming
#      'Evidence kind: structural' in place of govulncheck: exit 0, no ::error line.
nie_log "Evidence kind: structural"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" \
  && pass "a statement of the rule's day whose only evidence kind is structural is not asked for a report" || fail "structural as the only evidence kind" "rc=$rc" "$out"

# 10d: a report's heading counts only on a line that also names the run it comes from: a reviewer
#      follows the run to the report, and a heading alone points nowhere. 10a's sandbox and
#      statement, the cited section holding the linux/amd64 line with its run, as before, and the
#      linux/arm64 heading on a line of its own, the run alone on the line before it, so the run is
#      asked on the heading's own line and not somewhere in the section. Refused with exactly one
#      ::error line, on the statement's file, which names linux/arm64 and Req 6.74 and says that
#      the line names the run. No ::error line names linux/amd64.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64"$'\n'"run 51615086375"$'\n'"${REPORT_ARM64#run 51615086375, }" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
said=${errs#*::error file=triage/vex/CVE-2026-100349.openvex.json::}
if [ "$rc" -eq 1 ] && [ "$n" -eq 1 ] \
   && grep -qF "::error file=triage/vex/CVE-2026-100349.openvex.json::" <<<"$errs" \
   && grep -qF "linux/arm64" <<<"$said" && grep -qF "Req 6.74" <<<"$said" && grep -qw "run" <<<"$said" \
   && ! grep -qF "linux/amd64" <<<"$errs"; then
  pass "a report's heading on a line without its run does not count: refused, naming linux/arm64, the run and Req 6.74"
else
  fail "a report's heading on a line without its run" "rc=$rc errors=$n" "$out"
fi

# 10e: a product without a version is asked too, for each platform alone. Such a statement claims
#      every tag of the image, and the tags of a definition move with every release while a
#      recorded statement does not, so any report of that repository on a platform counts,
#      whatever its tags. 10a's sandbox, its product written without a version: the cited
#      linux/amd64 line, whose tags are 13.1.11-alpine3.23, counts for linux/amd64, and the
#      statement is refused with exactly one ::error line, on its file, which names the CVE, the
#      repository, linux/arm64 and Req 6.74. No ::error line names linux/amd64, and the line shows
#      no version that the product does not carry, neither grafana:13.1.11 nor grafana:None.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana"
out=$(run statements); rc=$?
errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
said=${errs#*::error file=triage/vex/CVE-2026-100349.openvex.json::}
if [ "$rc" -eq 1 ] && [ "$n" -eq 1 ] \
   && grep -qF "::error file=triage/vex/CVE-2026-100349.openvex.json::" <<<"$errs" \
   && grep -qF "CVE-2026-100349" <<<"$said" && grep -qF "$GRAFANA" <<<"$said" && grep -qF "linux/arm64" <<<"$said" && grep -qF "Req 6.74" <<<"$said" \
   && ! grep -qF "linux/amd64" <<<"$errs" && ! grep -qF "grafana:13.1.11" <<<"$errs" && ! grep -qF "grafana:None" <<<"$errs"; then
  pass "a product without a version is asked for each platform alone: refused, naming linux/arm64 and Req 6.74, and no version"
else
  fail "a product without a version" "rc=$rc errors=$n" "$out"
fi

# 10f: a product for which no platform is known is refused by name, because the rule would
#      otherwise pass with nothing asked: Req 6.74 ends by saying that the decision is not recorded
#      for a product no image is published for. The statement of the rule's day names ghost at 1.0,
#      and the sandbox's one definition is grafana's, so no definition publishes ghost. So that
#      nothing else is missing, the cited section holds a whole report line for ghost on each of
#      linux/amd64 and linux/arm64: 10a's two lines, the image's name and tag replaced. Refused
#      with exactly one ::error line, on the statement's file, which names the CVE, the repository
#      and Req 6.74 and says that no definition publishes it.
nie_log "Evidence kind: govulncheck"$'\n\n'"${REPORT_AMD64/grafana:13.1.11-alpine3.23/ghost:1.0}"$'\n'"${REPORT_ARM64/grafana:13.1.11-alpine3.23/ghost:1.0}" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "pkg:oci/ghost@1.0?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fghost"
out=$(run statements); rc=$?
errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
said=${errs#*::error file=triage/vex/CVE-2026-100349.openvex.json::}
if [ "$rc" -eq 1 ] && [ "$n" -eq 1 ] \
   && grep -qF "::error file=triage/vex/CVE-2026-100349.openvex.json::" <<<"$errs" \
   && grep -qF "CVE-2026-100349" <<<"$said" && grep -qF "ghcr.io/mm-weber/dhc/ghost" <<<"$said" && grep -qF "Req 6.74" <<<"$said" \
   && grep -qF "no definition" <<<"$said"; then
  pass "a product no definition publishes is refused by name, with Req 6.74, though its reports are cited"
else
  fail "a product no definition publishes" "rc=$rc errors=$n" "$out"
fi

# missing_arm64: what the cases from here on ask of a refusal: exit 1 and exactly one ::error line,
# on the statement's file, which names linux/arm64 and Req 6.74 and does not name linux/amd64.
missing_arm64() { # label out rc
  local label="$1" out="$2" rc="$3" errs n
  errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
  if [ "$rc" -eq 1 ] && [ "$n" -eq 1 ] \
     && grep -qF "::error file=triage/vex/CVE-2026-100349.openvex.json::" <<<"$errs" \
     && grep -qF "linux/arm64" <<<"$errs" && grep -qF "Req 6.74" <<<"$errs" && ! grep -qF "linux/amd64" <<<"$errs"; then
    pass "$label"
  else
    fail "$label" "rc=$rc errors=$n" "$out"
  fi
}

# 10g: every measured kind is asked, not govulncheck alone. 10a's sandbox and statement, a report
#      for linux/amd64 alone, with 'Evidence kind: function-table' and again with 'Evidence kind:
#      callers': each is refused for linux/arm64.
nie_log "Evidence kind: function-table"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a statement of the rule's day whose evidence kind is function-table is asked: refused for linux/arm64" "$out" "$rc"
nie_log "Evidence kind: callers"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a statement of the rule's day whose evidence kind is callers is asked: refused for linux/arm64" "$out" "$rc"

# 10h: structural beside a measured kind is asked. The cited section names 'Evidence kind:
#      structural', and a later section names 'Evidence kind (CVE-2026-100349): callers', the form
#      that counts anywhere in the log: refused for linux/arm64.
nie_log "Evidence kind: structural"$'\n\n'"$REPORT_AMD64" "" "Evidence kind (CVE-2026-100349): callers"
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a statement that names structural beside a measured kind is asked: refused for linux/arm64" "$out" "$rc"

# 10i: a statement of another justification is not asked. 10a's sandbox and statement, with the
#      justification component_not_present and no report at all in the cited section: exit 0, no
#      ::error line.
nie_log "Evidence kind: govulncheck" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
JUSTIFICATION=component_not_present nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" && grep -q "1 statement citation(s)" <<<"$out" \
  && pass "a statement of another justification is not asked for a report" || fail "another justification" "rc=$rc" "$out"

# 10j: for a product with a version, a report of another tag does not count, and the version among
#      several tags joined by commas does. The linux/arm64 line cited at 13.1.10-alpine3.23 is
#      refused for linux/arm64; cited at 13.1.10-alpine3.23,13.1.11-alpine3.23,latest it passes.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64"$'\n'"${REPORT_ARM64/13.1.11/13.1.10}" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a report of another tag does not count for a product with a version: refused for linux/arm64" "$out" "$rc"
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64"$'\n'"${REPORT_ARM64/13.1.11-alpine3.23/13.1.10-alpine3.23,13.1.11-alpine3.23,latest}" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" \
  && pass "a report whose tags, joined by commas, hold the product's version counts" || fail "the version among several tags" "rc=$rc" "$out"

# 10k: a report of another repository does not count. The linux/arm64 line cited for
#      ghcr.io/mm-weber/dhc/grafana-mirror at the same tag is refused for linux/arm64.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64"$'\n'"${REPORT_ARM64/grafana:/grafana-mirror:}" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a report of another repository does not count: refused for linux/arm64" "$out" "$rc"

# 10l: a report line in a section the statement does not cite does not count, unless the line
#      names the statement's vulnerability id (10r). The linux/arm64 line stands in the later
#      section of the same level, which the statement does not cite, and names no id: refused for
#      linux/arm64.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" "$REPORT_ARM64"
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a report line outside every cited section does not count: refused for linux/arm64" "$out" "$rc"

# 10m: each product is asked. Two products, grafana at 13.1.11-alpine3.23 and cert-manager-webhook
#      at v1.20.3, each with a definition of its own for both platforms. The cited section holds
#      grafana's two lines and the webhook's linux/amd64 line alone: exactly one ::error line,
#      which names cert-manager-webhook and linux/arm64, and none that names grafana's repository.
WEBHOOK=ghcr.io/mm-weber/dhc/cert-manager-webhook
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64"$'\n'"$REPORT_ARM64"$'\n'"${REPORT_AMD64/grafana:13.1.11-alpine3.23/cert-manager-webhook:v1.20.3}" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
definition cert-manager-webhook "$WEBHOOK" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT" "pkg:oci/cert-manager-webhook@v1.20.3?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fcert-manager-webhook"
out=$(run statements); rc=$?
errs=$(grep '^::error' <<<"$out"); n=$(grep -c '^::error' <<<"$out")
[ "$rc" -eq 1 ] && [ "$n" -eq 1 ] && grep -qF "$WEBHOOK" <<<"$errs" && grep -qF "linux/arm64" <<<"$errs" \
  && grep -qF "Req 6.74" <<<"$errs" && ! grep -qF "linux/amd64" <<<"$errs" && ! grep -qF "$GRAFANA" <<<"$errs" \
  && pass "each product is asked: the second product's missing report is named, and none of the first's" || fail "two products" "rc=$rc errors=$n" "$out"

# 10n: the platforms are the definition's own. A definition that declares linux/amd64 alone asks
#      for one report, so the linux/amd64 line alone passes.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" \
  && pass "a definition that declares one platform asks for one report" || fail "a definition of one platform" "rc=$rc" "$out"

# 10o: a timestamp that cannot be read does not exempt a statement, and the document's timestamp
#      never counts, as in scripts/lint-vex-append.sh and scripts/lint-vex-product.sh. A statement
#      whose own timestamp is 2026-12-23, a day and no RFC 3339 timestamp, and one with no
#      timestamp of its own in a document of 2026-10-21 are each asked: refused for linux/arm64.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-23 "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a statement whose own timestamp is a day, no RFC 3339 timestamp, is asked: refused for linux/arm64" "$out" "$rc"
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on "" "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a statement with no timestamp of its own, in a document of an earlier day, is asked: refused for linux/arm64" "$out" "$rc"

# 10p: the day is read in UTC from the parsed timestamp, never from its text.
#      2026-12-24T00:30:00+01:00 is 23:30 UTC on the 23rd and is not asked;
#      2026-12-23T23:30:00-01:00 is 00:30 UTC on the 24th and is asked, so refused for linux/arm64.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:30:00+01:00 "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" \
  && pass "a timestamp whose text says the 24th and whose UTC day is the 23rd is not asked" || fail "an offset east of UTC" "rc=$rc" "$out"
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-23T23:30:00-01:00 "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a timestamp whose text says the 23rd and whose UTC day is the 24th is asked: refused for linux/arm64" "$out" "$rc"

# 10q: the closing line counts the failures of this rule apart from the citations that do not
#      resolve. One exception whose ref names no heading beside 10a's statement, one report
#      missing, both halves run: exit 1, and the closing line holds '1 citation(s) do not
#      resolve', '1 report(s)' and Req 6.74.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" ""
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
exception "$SB/triage/accepted-risk/grafana.yaml" "LOG.md#no-such-heading"
out=$(run all); rc=$?
last=$(tail -n 1 <<<"$out")
[ "$rc" -eq 1 ] && grep -qF "1 citation(s) do not resolve" <<<"$last" && grep -qF "1 report(s)" <<<"$last" && grep -qF "Req 6.74" <<<"$last" \
  && pass "the closing line counts a missing report apart from a citation that does not resolve" || fail "closing line words for Req 6.74" "rc=$rc" "$out"

# 10r: a report line anywhere in the log counts when the line also names the statement's
#      vulnerability id. A published statement is never edited (scripts/lint-vex-append.sh) and a
#      written LOG entry is not edited either, so on the day a definition gains a platform the
#      cited section cannot gain the new report: a later entry carries it, as a later entry
#      carries 'Evidence kind (<CVE id>): <kind>'. 10a's sandbox and statement, the cited section
#      holding the linux/amd64 line alone, and the later section, which the statement does not
#      cite, holding the linux/arm64 line of a later run behind 'CVE-2026-100349: ': exit 0, no
#      ::error line.
LATER_ARM64="${REPORT_ARM64/51615086375/51700000001}"
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" "CVE-2026-100349: $LATER_ARM64"
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" \
  && pass "a report line outside the cited sections counts when it names the statement's vulnerability id" || fail "a report line that names the statement's id" "rc=$rc" "$out"
#      Two guards, which pass before the behaviour exists and after it: the same line naming
#      another statement's id, CVE-2026-100351, and the same line naming CVE-2026-1003490, a
#      longer id that begins with this one, do not count. Each is refused for linux/arm64.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" "CVE-2026-100351: $LATER_ARM64"
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a report line outside the cited sections that names another statement's id does not count: refused for linux/arm64" "$out" "$rc"
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" "CVE-2026-1003490: $LATER_ARM64"
definition grafana "$GRAFANA" linux/amd64 linux/arm64
nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a report line outside the cited sections that names a longer id beginning with this one does not count: refused for linux/arm64" "$out" "$rc"

# 10s: a report line outside the cited sections counts when it names an alias the statement
#      carries, and does not count when it names an advisory id the statement does not carry.
#      10r's sandbox, the statement's vulnerability carrying the alias GHSA-aaaa-bbbb-cccc (made
#      up, well formed), and the later section holding the linux/arm64 line behind
#      'GHSA-aaaa-bbbb-cccc: ': exit 0, no ::error line. Behind 'GHSA-xxxx-yyyy-zzzz: ', an id
#      the statement does not carry, the line does not count: refused for linux/arm64.
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" "GHSA-aaaa-bbbb-cccc: $LATER_ARM64"
definition grafana "$GRAFANA" linux/amd64 linux/arm64
ALIAS=GHSA-aaaa-bbbb-cccc nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
[ "$rc" -eq 0 ] && ! grep -q '^::error' <<<"$out" \
  && pass "a report line outside the cited sections counts when it names an alias the statement carries" || fail "a report line that names the statement's alias" "rc=$rc" "$out"
nie_log "Evidence kind: govulncheck"$'\n\n'"$REPORT_AMD64" "" "GHSA-xxxx-yyyy-zzzz: $LATER_ARM64"
definition grafana "$GRAFANA" linux/amd64 linux/arm64
ALIAS=GHSA-aaaa-bbbb-cccc nie_on 2026-12-24T00:00:00Z "$PRODUCT"
out=$(run statements); rc=$?
missing_arm64 "a report line outside the cited sections that names an advisory id the statement does not carry does not count: refused for linux/arm64" "$out" "$rc"

echo
if [ "$FAILURES" -eq 0 ]; then echo "all lint-log-anchors tests passed"; else echo "$FAILURES test(s) failed"; exit 1; fi
