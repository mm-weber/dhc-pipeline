#!/usr/bin/env bash
# Tests for scripts/lint-rescan-reads.sh (requirements check, cluster 3.3,
# "rescan reads fail closed"): in the rescan workflow the two reads of the
# open cve issues fail closed. The lint reads the workflow as YAML and fails
# naming each step that breaks one of three rules:
#   R1 the step with id issues_map runs scripts/open-cve-issues.sh map and
#      the step with id dedup runs scripts/open-cve-issues.sh ids;
#   R2 no line calling scripts/open-cve-issues.sh in either step carries a
#      fallback (a "||" anywhere on that line);
#   R3 the step with id reattest has an if: naming
#      steps.issues_map.outcome == 'success', and the step with id report an
#      if: naming steps.dedup.outcome == 'success'.
# and holds the record of the failed scans (F9), which the same workflow
# writes and reads back:
#   R4 the run block of the step with id scan creates the record (a line
#      truncating "$OUT/unscanned.tsv") and appends to it (a line with
#      >> "$OUT/unscanned.tsv");
#   R5 the LAST step of the job that holds the scan step runs
#      scripts/check-unscanned.sh "$OUT/unscanned.tsv" with no "||" on that
#      line. The always() of that step's if: is held by
#      scripts/lint-rescan-steps.sh, not here.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-rescan-reads.sh"
REAL="$HERE/../.github/workflows/rescan.yml"
FAILURES=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ $# -gt 0 ] && printf '%s\n' "$@" | sed 's/^/    /'; FAILURES=$((FAILURES+1)); }
expect() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local n; for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$out"; then fail "$name" "missing '$n'" "$out"; return; fi
  done
  pass "$name"
}
wf() { # writes $SB/rescan.yml from the step lines given
  { printf 'name: rescan\non:\n  schedule:\n    - cron: "17 6 * * *"\njobs:\n  rescan:\n    runs-on: ubuntu-latest\n    steps:\n'; printf '%s\n' "$@"; } > "$SB/rescan.yml"
}
fresh() { SB=$(mktemp -d); }
# The good workflow's variable parts; a bad variant overrides exactly one.
MAP_READ='scripts/open-cve-issues.sh map > "$OUT/issues.json"'
IDS_READ='scripts/open-cve-issues.sh ids > "$OUT/existing.json"'
REATTEST_IF="always() && steps.issues_map.outcome == 'success'"
REPORT_IF="always() && steps.dedup.outcome == 'success'"
# The unscanned record's parts (R4, R5). reads_wf writes them by default, so
# every good workflow of this file carries them; a case overrides one of the
# four variables for one variant and restores it.
TRUNCATE_GOOD=': > "$OUT/unscanned.tsv"'
APPEND_GOOD='printf "%s\t%s\t%s\n" "$ref" "$p" "$digest" >> "$OUT/unscanned.tsv"'
CHECK_GOOD='scripts/check-unscanned.sh "$OUT/unscanned.tsv"'
UNSCANNED_TRUNCATE="$TRUNCATE_GOOD"  # the scan step's line creating the record empty
UNSCANNED_APPEND="$APPEND_GOOD"  # the scan step's line recording a failed scan
UNSCANNED_CHECK="$CHECK_GOOD"    # the check step's line reading the record back
UNSCANNED_TAIL=last              # last | not-last | removed: where the check step sits
# The third read (cluster 3.6, F18 and F19): step refresh reads the bodies of
# the open cve issues. reads_wf writes it by default; case 5 overrides it for
# one variant and restores it.
BODIES_GOOD='scripts/open-cve-issues.sh bodies > "$RUNNER_TEMP/open-bodies.json"'
REFRESH_READ="$BODIES_GOOD"      # the refresh step's line reading the open issue bodies
# The ids the EPSS lookup asked for (cluster 3.6, second review M-A): step
# enrich looks up cves.txt and step refresh hands the reporter the same list
# as --asked on the command that sets --epss. reads_wf writes both by default;
# case 6 overrides one for one variant and restores it.
LOOKUP_GOOD='scripts/epss-lookup.sh "$OUT/cves.txt" "$OUT/epss.json" || rc=$?'
ASKED_GOOD='epss=(--epss "$OUT/epss.json" --asked "$OUT/cves.txt")'
ENRICH_LOOKUP="$LOOKUP_GOOD"     # the enrich step's line running the EPSS lookup
REFRESH_EPSS="$ASKED_GOOD"       # the refresh step's line setting the reporter's EPSS argument
reads_wf() { # map read line, ids read line, reattest if:, report if:
  local check=('      - name: every platform manifest was scanned' '        id: unscanned' "        if: always() && steps.scan.outcome == 'success'" \
               '        run: |' '          set -euo pipefail' "          $UNSCANNED_CHECK")
  local upload=('      - name: upload rescan artifacts' '        if: always()' '        run: true')
  local tail=()
  case "$UNSCANNED_TAIL" in
    last)     tail=("${upload[@]}" "${check[@]}") ;;
    not-last) tail=("${check[@]}" "${upload[@]}") ;;
    removed)  tail=("${upload[@]}") ;;
  esac
  wf '      - name: scan' '        id: scan' '        run: |' '          set -uo pipefail' \
     "          $UNSCANNED_TRUNCATE" '          failed=$((failed + 1))' "          $UNSCANNED_APPEND" \
     '      - name: open cve issues' '        id: issues_map' "        if: always() && steps.scan.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' "          $1" \
     '      - name: re-attest' '        id: reattest' "        if: $3" '        run: scripts/reattest.sh' \
     '      - name: enrich' '        id: enrich' "        if: always() && steps.scan.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' '          rc=0' "          $ENRICH_LOOKUP" \
     '      - name: dedup' '        id: dedup' "        if: always() && steps.enrich.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' "          $2" \
     '      - name: fill in the EPSS and KEV cells of open cve issues' '        id: refresh' "        if: always() && steps.dedup.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' "          $REFRESH_READ" '          mv "$RUNNER_TEMP/open-bodies.json" "$OUT/open-bodies.json"' "          $REFRESH_EPSS" \
     '      - name: build issue set' '        id: report' "        if: $4" '        run: true' \
     "${tail[@]}"
}

# 1: the two reads of the open cve issues fail closed in the workflow: the
#    good shape passes, as does the real rescan.yml; each rule broken alone
#    fails naming the step
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "both reads through the script, no fallback, consumers keyed on them: exit 0" 0 "$rc" "$out"
out=$("$LINT" "$REAL" 2>&1); rc=$?
expect "the real rescan.yml passes" 0 "$rc" "$out"
fresh; reads_wf "$MAP_READ"' || echo "{}" > "$OUT/issues.json"' "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R2: the fallback put back on the map read fails naming issues_map" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "issues_map" "||"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "always() && steps.scan.outcome == 'success'" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R3: reattest keyed on scan fails naming reattest" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "reattest" "steps.issues_map.outcome == 'success'"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "always() && steps.enrich.outcome == 'success'"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R3: report keyed on enrich fails naming report" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "report" "steps.dedup.outcome == 'success'"
fresh; reads_wf 'gh issue list --state open --label cve --json url,body > "$OUT/issues.json"' "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R1: the map read done inline with gh fails naming issues_map" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "issues_map" "scripts/open-cve-issues.sh map"

# 2: the record of the failed scans is held too (F9): the scan step creates
#    unscanned.tsv and appends to it, and the job's last step reads it back
#    through scripts/check-unscanned.sh with no fallback; each part broken
#    alone fails naming the step and the rule
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "the record created, appended to and read back by the last step: exit 0" 0 "$rc" "$out"
UNSCANNED_TRUNCATE='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
UNSCANNED_TRUNCATE="$TRUNCATE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R4: the truncate of unscanned.tsv removed fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" 'no line truncating "$OUT/unscanned.tsv"' "R4"
UNSCANNED_APPEND='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
UNSCANNED_APPEND="$APPEND_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R4: the append to unscanned.tsv removed fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" '>> "$OUT/unscanned.tsv"' "R4"
UNSCANNED_TAIL=not-last
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
UNSCANNED_TAIL=last
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R5: the check step present but not last fails naming the last step" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "upload rescan artifacts" "scripts/check-unscanned.sh" "R5"
UNSCANNED_TAIL=removed
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
UNSCANNED_TAIL=last
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R5: the check step removed fails naming the last step" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "upload rescan artifacts" "scripts/check-unscanned.sh" "R5"
UNSCANNED_CHECK="$CHECK_GOOD || true"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
UNSCANNED_CHECK="$CHECK_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R5: a fallback on the check line fails naming the step and the '||'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "every platform manifest was scanned" "||" "R5"

# 3: a fallback on a backslash-continued line of a call is found: the call
#    and its continuation lines are one command, so the '||' counts wherever
#    it sits (the removed fallback of the map read had exactly this shape)
NL=$'\n'
CONT='            '  # a continuation line's indent inside the run block
fresh; reads_wf "scripts/open-cve-issues.sh map \\${NL}${CONT}"'> "$OUT/issues.json" || echo "{}" > "$OUT/issues.json"' "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R2: a fallback on the continuation line of the map read fails naming issues_map" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "issues_map" "||"
fresh; reads_wf "$MAP_READ" "scripts/open-cve-issues.sh ids \\${NL}${CONT}"'> "$OUT/existing.json" || echo "[]" > "$OUT/existing.json"' "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R2: a fallback on the continuation line of the ids read fails naming dedup" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "dedup" "||"
UNSCANNED_CHECK="$CHECK_GOOD \\${NL}${CONT}|| true"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
UNSCANNED_CHECK="$CHECK_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R5: a fallback on the continuation line of the check call fails naming the last step" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "every platform manifest was scanned" "||" "R5"

# 4: pins of what the lint already holds (each passes today and is proven to
#    bite on a mutated copy of the lint): the ids read is held like the map
#    read (R1, R2), a missing step id or a missing workflow file is a refusal
#    and never a vacuous pass, and a comment line is not a call
fresh; reads_wf "$MAP_READ" "$IDS_READ"' || echo "[]" > "$OUT/existing.json"' "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R2: the fallback put back on the ids read fails naming dedup" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'dedup'" "||" "R2"
fresh; reads_wf "$MAP_READ" 'gh issue list --state open --label cve --json body > "$OUT/existing.json"' "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R1: the ids read done inline with gh fails naming dedup" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'dedup'" "scripts/open-cve-issues.sh ids" "R1"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
grep -vxF '        id: dedup' "$SB/rescan.yml" > "$SB/no-dedup.yml"
out=$("$LINT" "$SB/no-dedup.yml" 2>&1); rc=$?
expect "a workflow without the step id dedup is refused by name" 1 "$rc" "$out" "::error file=$SB/no-dedup.yml::" 'no step with `id: dedup`'
fresh
out=$("$LINT" "$SB/absent.yml" 2>&1); rc=$?
expect "a workflow file that does not exist is refused" 1 "$rc" "$out" "::error::" "$SB/absent.yml does not exist"
fresh; reads_wf "# was: scripts/open-cve-issues.sh map || x${NL}          $MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a comment line naming the call with a fallback is not a call: exit 0" 0 "$rc" "$out"

# 5: the third read of the open cve issues is held like the other two (cluster
#    3.6, F18 and F19): step refresh, which fills in the EPSS and KEV cells of
#    the open issues, runs scripts/open-cve-issues.sh bodies with no fallback;
#    a fallback, another mode or a missing step id each fails naming the step
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "the bodies read through the script in step refresh, no fallback: exit 0" 0 "$rc" "$out"
REFRESH_READ="$BODIES_GOOD || true"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REFRESH_READ="$BODIES_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R2: a fallback on the bodies read fails naming refresh" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'refresh'" "||" "R2"
REFRESH_READ="$BODIES_GOOD || echo '[]' > \"\$RUNNER_TEMP/open-bodies.json\""
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REFRESH_READ="$BODIES_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R2: an empty list as the fallback of the bodies read fails naming refresh" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'refresh'" "||" "R2"
REFRESH_READ='scripts/open-cve-issues.sh ids > "$RUNNER_TEMP/open-bodies.json"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REFRESH_READ="$BODIES_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R1: step refresh reading with mode ids fails naming refresh" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'refresh'" "scripts/open-cve-issues.sh bodies" "R1"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
grep -vxF '        id: refresh' "$SB/rescan.yml" > "$SB/no-refresh.yml"
out=$("$LINT" "$SB/no-refresh.yml" 2>&1); rc=$?
expect "a workflow without the step id refresh is refused by name" 1 "$rc" "$out" "::error file=$SB/no-refresh.yml::" 'no step with `id: refresh`'

# 6: the fill-in step hands the reporter the ids the EPSS lookup asked for
#    (cluster 3.6, second review M-A; R7): step refresh sets --asked
#    "$OUT/cves.txt" on the same command as --epss "$OUT/epss.json", and step
#    enrich looks up that same list; without --asked no EPSS cell is ever
#    filled in, and with another list the wrong cells are
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "the lookup asks cves.txt and refresh passes it as --asked beside --epss: exit 0" 0 "$rc" "$out"
REFRESH_EPSS='epss=(--epss "$OUT/epss.json")'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REFRESH_EPSS="$ASKED_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R7: --epss without --asked in step refresh fails naming refresh" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'refresh'" '--asked "$OUT/cves.txt"' "R7"
REFRESH_EPSS='epss=(--epss "$OUT/epss.json" --asked "$OUT/existing-ids.txt")'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REFRESH_EPSS="$ASKED_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R7: --asked with another file than cves.txt fails naming refresh" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'refresh'" '--asked "$OUT/cves.txt"' "R7"
ENRICH_LOOKUP='scripts/epss-lookup.sh "$OUT/all-ids.txt" "$OUT/epss.json" || rc=$?'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
ENRICH_LOOKUP="$LOOKUP_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R7: step enrich looking up another list than cves.txt fails naming enrich" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'enrich'" 'scripts/epss-lookup.sh "$OUT/cves.txt" "$OUT/epss.json"' "R7"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-rescan-reads tests passed"
