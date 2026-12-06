#!/usr/bin/env bash
# Tests for scripts/lint-rescan-reads.sh (requirements check, cluster 3.3,
# "rescan reads fail closed"): in the rescan workflow the two reads of the
# open cve issues fail closed. The lint reads the workflow as YAML and fails
# naming each step that breaks one of three rules:
#   R1 the step with id issues_map runs scripts/open-cve-issues.sh map and
#      the step with id dedup runs scripts/open-cve-issues.sh filed (the ids
#      of every cve issue, open or closed; F76, Req 6.65);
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
IDS_READ='scripts/open-cve-issues.sh filed > "$OUT/existing.json"'  # the dedup read: every cve issue, open or closed (F76)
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
# The status issue's parts (R6). reads_wf writes them by default, so every
# good workflow of this file carries them; a case overrides one of the two
# variables for one variant and restores it.
STATUS_READ_GOOD='answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")'  # the month lookup (F72, Req 6.66)
STATUS_IF_GOOD="always() && steps.status_previous.outcome == 'success' && steps.enrich.outcome == 'success'"
STATUS_READ="$STATUS_READ_GOOD"  # the status_previous step's line(s) reading the status issue
STATUS_IF="$STATUS_IF_GOOD"      # the status step's if:
# The status_previous run block's 'set' line (case 8); inert unless a case
# overrides it for one variant and restores it.
STATUS_SET_GOOD='set -euo pipefail'
STATUS_SET="$STATUS_SET_GOOD"    # the status_previous step's line before the read
# The status_previous step's lines after the read (F72): the answer's mode,
# number and close list handed to the publish step. Inert, no case overrides
# it; it replaces the former 'echo "number=${number}"' of the one-number read.
STATUS_HANDOFF='read -r mode number <<<"$(head -n 1 <<<"$answer")"; { echo "mode=${mode}"; echo "number=${number}"; echo "close=$(sed -n "s/^close //p" <<<"$answer" | paste -sd " ")"; } >> "$GITHUB_OUTPUT"'
NL=$'\n'                         # a new line inside a variable's value
PUB_IND='            '  # a line inside one if/for level of the run block
# The status_previous step's hand-off of the lookup's whole answer to the
# publish step (F72; review of PR B, finding 3; R6). reads_wf writes it by
# default; case 16 overrides it for one variant and restores it.
STATUS_ANSWER_GOOD="printf '%s\\n' \"\$answer\" > \"\$OUT/status/answer.txt\""
STATUS_ANSWER="$STATUS_ANSWER_GOOD"  # the status_previous step's line writing the answer file
# The status_publish step's run block after its set line (F72, Req 6.47,
# 6.66, 6.67; R6). Since the review of PR B (finding 3) it is exactly the
# call of the tested scripts/status-publish.sh. It replaces the inline shape
# this file pinned before (create with the month's title, then comment,
# retitle the legacy issue, close), which case 16 now proves refused.
# reads_wf writes it by default; case 16 overrides it for one variant and
# restores it.
STATUS_PUBLISH_GOOD='scripts/status-publish.sh "$OUT/status/answer.txt" "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md" >> "$GITHUB_OUTPUT"'
# The inline publish the step held before finding 3 (the former good shape).
STATUS_PUBLISH_INLINE='if [ "$MODE" = current ]; then'"${NL}${PUB_IND}"'gh issue edit "$NUMBER" --body-file "$OUT/status/issue.md" > /dev/null'"${NL}          "'else'"${NL}${PUB_IND}"'url=$(gh issue create --title "Catalogue status ${MONTH}" --label status --body-file "$OUT/status/issue.md")'"${NL}${PUB_IND}"'new=${url##*/}'"${NL}${PUB_IND}"'for k in ${NUMBER:+"$NUMBER"} $CLOSE; do'"${NL}${PUB_IND}"'  gh issue comment "$k" --body "Closed at the monthly rollover; continued in #${new}"'"${NL}${PUB_IND}"'  if [ "$k" = "$LEGACY" ]; then gh issue edit "$k" --title "Catalogue status (legacy, to $(date -u +%F))"; fi'"${NL}${PUB_IND}"'  gh issue close "$k"'"${NL}${PUB_IND}"'done'"${NL}          "'fi'
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD"  # the status_publish step's run block after its set line
# The scan step's VEX compile (R8). reads_wf writes it by default, so every
# good workflow of this file carries it; a case overrides the variable for
# one variant and restores it.
VEX_COMPILE_CALL='COMPILE_VEX_REPORT="$report" scripts/compile-vex.sh triage/vex "$vexdir" "$definition" "$digest" "${tags[@]}"'
VEX_COMPILE_GOOD="if ! $VEX_COMPILE_CALL; then"
VEX_COMPILE="$VEX_COMPILE_GOOD"  # the scan step's line calling scripts/compile-vex.sh
# The definition of a digest in step scan (F25, R9): read through
# scripts/definition-of.sh inside 'if ! ', then handed to the compile (the
# "$definition" of VEX_COMPILE_CALL above) and to the scan. reads_wf writes
# both lines by default, so every good workflow of this file carries them; a
# case overrides one variable for one variant and restores it.
DEFINITION_READ_GOOD='if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then'
DEFINITION_READ="$DEFINITION_READ_GOOD"  # the scan step's line reading the definition
IMAGE_SCAN_GOOD='if scripts/scan-image.sh "$ref" "$definition" "$vexdir" "$out" --remote; then'
IMAGE_SCAN="$IMAGE_SCAN_GOOD"    # the scan step's line calling scripts/scan-image.sh
# The compat report of step authenticity and the summary line it feeds (F58,
# Req 4.10; R10). reads_wf writes them by default, so every good workflow of
# this file carries them; a case overrides one variable for one variant and
# restores it. The step keeps the script's output with tee, writes lapsed
# only when the script's closing line was printed, and counts the compat
# records not evaluated; the summary prints "not evaluated" for either,
# never a 0 for a check not made.
AUTH_CALL_GOOD='scripts/check-authenticity.sh . "$OUT/authenticity.jsonl" | tee "$OUT/authenticity.txt"; rc=$?'
AUTH_LAPSED_GOOD="if grep -qE '^check-authenticity: .* lapsed compat review-by date\\(s\\)' \"\$OUT/authenticity.txt\"; then echo \"lapsed=\$(jq -s '[.[] | select(.class == \"compat\" and .ok == false)] | length' \"\$OUT/authenticity.jsonl\")\" >> \"\$GITHUB_OUTPUT\"; fi"
AUTH_UNEVAL_GOOD="echo \"compat_unevaluated=\$(jq -s '[.[] | select(.class == \"compat\" and .ok == null)] | length' \"\$OUT/authenticity.jsonl\")\" >> \"\$GITHUB_OUTPUT\""
AUTH_CALL="$AUTH_CALL_GOOD"      # the authenticity step's call of the script
AUTH_LAPSED="$AUTH_LAPSED_GOOD"  # the authenticity step's line writing lapsed
AUTH_UNEVAL="$AUTH_UNEVAL_GOOD"  # the authenticity step's line counting the compat records not evaluated
SUMMARY_COMPAT_GOOD='if [ "${{ steps.authenticity.outputs.compat_unevaluated || 0 }}" != 0 ]; then'"${NL}          "'  echo "- compat review-by dates: not evaluated for ${{ steps.authenticity.outputs.compat_unevaluated }} chart(s) whose chart.yaml does not parse (Req 4.10)"'"${NL}          "'elif [ -z "${{ steps.authenticity.outputs.lapsed }}" ]; then'"${NL}          "'  echo "- compat review-by dates: not evaluated, check-authenticity.sh did not finish (the authenticity step names why; Req 4.10)"'"${NL}          "'else'"${NL}          "'  echo "- compat review-by dates: ${{ steps.authenticity.outputs.lapsed }} lapsed (Req 4.9)"'"${NL}          "'fi'
SUMMARY_COMPAT="$SUMMARY_COMPAT_GOOD"  # the summary step's lines reporting the compat review-by dates
# The status after a failed re-attestation (F71, Req 6.63; R6). The status
# step reads the re-attestation record: it refuses by name when
# "$OUT/reattest.jsonl" is missing or empty (scripts/reattest.sh's exit 2,
# unusable inputs, writes no line), before it calls rescan-status, and hands
# the record on with --reattest-record. The summary's status line names the
# digests not re-attested today, and its read of the record outlives a last
# line cut off (the re-attestation killed while writing): the names jq
# printed before that line stay, and the status line says the record could
# not be read whole (case 23). As in the real rescan.yml's summary step,
# the status line carries the 'not re-attested today' part (notre_line) only
# when a digest failed, and the cut note (record_cut) only from the '||' of
# the read, so on an ordinary day it claims neither (case 25). reads_wf
# writes them by default, so every good workflow of this file carries them;
# a case overrides one variable for one variant and restores it.
RECORD_GUARD_GOOD='[ -s "$OUT/reattest.jsonl" ] || { echo "::error::catalogue status: ${OUT}/reattest.jsonl is missing or empty (the re-attestation step reports why); no status published today (Req 6.63)"; exit 1; }'
STATUS_BUILD_GOOD='go -C triage/rescan run ./cmd/rescan-status \'"${NL}            "'--enumeration "$OUT/enumeration.tsv" --reattest "$OUT/reattest" --reattest-record "$OUT/reattest.jsonl" --reports "$OUT/trivy" \'"${NL}            "'--out-json "$OUT/status/metrics.json" --out-body "$OUT/status/issue.md" --out-html "$OUT/site/index.html"'
SUMMARY_STATUS_GOOD='record_cut=""'"${NL}          "'notre=$(jq -r '"'"'select(.failed != null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u) || record_cut="; the re-attestation record could not be read whole (jq failed on a line of it, as a re-attestation killed while writing leaves one cut off; the step'"'"'s log names the line), so digests may be missing here"'"${NL}          "'notre_line=""'"${NL}          "'[ -z "$notre" ] || notre_line="; $(grep -c . <<<"$notre") digest(s) not re-attested today: $(paste -sd, <<<"$notre") (Req 6.63)"'"${NL}          "'echo "- catalogue status: ${{ steps.status_publish.outputs.url }}${notre_line}${record_cut}"'
RECORD_GUARD="$RECORD_GUARD_GOOD"    # the status step's refusal on a missing or empty record
STATUS_BUILD="$STATUS_BUILD_GOOD"    # the status step's call of rescan-status
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"  # the summary step's lines naming the digests not re-attested today
# The summary step's group around its lines (F71, Req 6.63; R6; PR E, review
# finding 3). As in the real rescan.yml, the summary step writes its whole
# block into the file GITHUB_STEP_SUMMARY ('{ ... } >> "$GITHUB_STEP_SUMMARY"'):
# on a runner only that file becomes the run's summary page, while stdout
# goes to the step log. reads_wf writes the group by default, so every good
# workflow of this file carries it; case 28 overrides both variables for one
# variant and restores them.
SUMMARY_OPEN_GOOD='{'
SUMMARY_CLOSE_GOOD='} >> "$GITHUB_STEP_SUMMARY"'
SUMMARY_OPEN="$SUMMARY_OPEN_GOOD"    # the summary step's line opening the group, after its set line
SUMMARY_CLOSE="$SUMMARY_CLOSE_GOOD"  # the summary step's line closing the group and sending it into GITHUB_STEP_SUMMARY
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
     "          $UNSCANNED_TRUNCATE" "          $DEFINITION_READ" "          $VEX_COMPILE" '          failed=$((failed + 1))' "          $UNSCANNED_APPEND" "          $IMAGE_SCAN" \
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
     '      - name: previous status issue' '        id: status_previous' "        if: always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')" \
     '        run: |' "          $STATUS_SET" '          mkdir -p "$OUT/status"' "          $STATUS_READ" "          $STATUS_ANSWER" "          $STATUS_HANDOFF" \
     '      - name: catalogue status' '        id: status' "        if: $STATUS_IF" \
     '        run: |' '          set -euo pipefail' "          $RECORD_GUARD" "          $STATUS_BUILD" \
     '      - name: catalogue status, published' '        id: status_publish' "        if: always() && steps.status.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' "          $STATUS_PUBLISH" \
     '      - name: authenticity signals' '        id: authenticity' '        if: always()' \
     '        run: |' '          set -uo pipefail' "          $AUTH_CALL" "          $AUTH_LAPSED" "          $AUTH_UNEVAL" '          exit "$rc"' \
     '      - name: summary' '        id: summary' '        if: always()' \
     '        run: |' '          set -euo pipefail' "          $SUMMARY_OPEN" "          $SUMMARY_COMPAT" "          $SUMMARY_STATUS" "          $SUMMARY_CLOSE" \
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
fresh; reads_wf "$MAP_READ" "scripts/open-cve-issues.sh filed \\${NL}${CONT}"'> "$OUT/existing.json" || echo "[]" > "$OUT/existing.json"' "$REATTEST_IF" "$REPORT_IF"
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
expect "R1: the ids read done inline with gh fails naming dedup" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'dedup'" "scripts/open-cve-issues.sh filed" "R1"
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

# 7: the read of the one open status issue fails closed too (F4, R6): step
#    status_previous runs scripts/status-issue.sh "$OUT/status/previous.md"
#    with no fallback and no 'gh issue list' or 'gh issue view' of its own,
#    and step status runs only when that read succeeded; each part broken
#    alone fails naming the step and the rule, a missing step id is refused
IND='          '  # a run block line's indent
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: the status issue read through the script, no fallback, status keyed on it: exit 0" 0 "$rc" "$out"
STATUS_READ='number=$(gh issue list --state open --search '"'"'"Catalogue status" in:title'"'"' --limit 20 --json number,body \'"${NL}${CONT}"'--jq '"'"'first | .number // empty'"'"' || true)'"${NL}${IND}"'gh issue view "$number" --json body --jq .body > "$OUT/status/previous.md"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: the status issue read inline with 'gh issue list ... || true' fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" 'scripts/status-issue.sh "$OUT/status/previous.md"' "R6"
STATUS_READ="$STATUS_READ_GOOD${NL}${IND}"'gh issue view "$number" --json body --jq .body > "$OUT/status/previous.md"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: a 'gh issue view' of the step's own beside the script call fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "gh issue view" "R6"
STATUS_READ='number=$(scripts/status-issue.sh "$OUT/status/previous.md" || true)'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: a fallback on the script call fails naming status_previous and the '||'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "||" "R6"
STATUS_IF="always() && steps.reattest.outcome == 'success' && steps.enrich.outcome == 'success'"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_IF="$STATUS_IF_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: status keyed on reattest fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "steps.status_previous.outcome == 'success'" "R6"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
grep -vxF '        id: status_previous' "$SB/rescan.yml" > "$SB/no-status-previous.yml"
out=$("$LINT" "$SB/no-status-previous.yml" 2>&1); rc=$?
expect "R6: a workflow without the step id status_previous is refused by name" 1 "$rc" "$out" "::error file=$SB/no-status-previous.yml::" 'no step with `id: status_previous`'

# 8: the status issue read fails the step for real (review M2, L4; R6): the
#    job's shell is 'bash {0}', so only the run block's own 'set -e...' line,
#    before the call, makes a failed lookup fail the step, and a call inside a
#    list or as an argument does not fail it either: the command holding the
#    call, stripped, is exactly the assignment and nothing else. Two pins of
#    what the lint already holds (each proven to bite on a mutated copy of the
#    lint): a 'gh issue list' beside a correct call, and a missing step id
#    status refused by name
STATUS_SET='set -uo pipefail'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_SET="$STATUS_SET_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: a run block whose set line has no -e fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "set -e" "R6"
STATUS_SET='true'; STATUS_READ="$STATUS_READ_GOOD${NL}${IND}set -euo pipefail"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_SET="$STATUS_SET_GOOD"; STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: a 'set -e' that only comes after the call fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "set -e" "R6"
STATUS_READ="$STATUS_READ_GOOD && echo x"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: the call inside a list ('&& echo x' appended) fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "$STATUS_READ_GOOD" "R6"
STATUS_READ="echo $STATUS_READ_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: the call as an argument (prefixed by echo) fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "$STATUS_READ_GOOD" "R6"
STATUS_READ="$STATUS_READ_GOOD${NL}${IND}"'gh issue list --state open --json number --jq length'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: a 'gh issue list' of the step's own beside a correct call fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "gh issue list" "R6"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
grep -vxF '        id: status' "$SB/rescan.yml" > "$SB/no-status.yml"
out=$("$LINT" "$SB/no-status.yml" 2>&1); rc=$?
expect "R6: a workflow without the step id status is refused by name" 1 "$rc" "$out" "::error file=$SB/no-status.yml::" 'no step with `id: status`'

# 9: pin from the second review (L6; passes today and is proven to bite on a
#    mutated copy of the lint): the 'set -e...' line of R6 is a command of its
#    own. A line that merely mentions set -e inside another command
#    (echo "set -e") before the call sets nothing, so it does not satisfy R6
STATUS_SET='echo "set -e"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_SET="$STATUS_SET_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: a line that only mentions set -e inside another command (echo \"set -e\") fails naming status_previous" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "set -e" "R6"

# 10: a failed VEX compile is never scanned around (time rule review, finding
#     5; R8): in the run block of step scan the command calling
#     scripts/compile-vex.sh carries no fallback (no '||' anywhere in it) and
#     sits on a line starting with 'if ! ' (env assignments allowed before the
#     script path), so a failed compile is a branch the step takes by name and
#     not an empty VEX directory; the good shape passes, a '|| true' on the
#     call, a bare call and a scan step with no compile call each fail naming
#     the step, the script and the rule
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R8: the compile call inside 'if ! ...; then', no fallback: exit 0" 0 "$rc" "$out"
VEX_COMPILE="if ! $VEX_COMPILE_CALL || true; then"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
VEX_COMPILE="$VEX_COMPILE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R8: a '|| true' on the compile call fails naming scan and the '||'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/compile-vex.sh" "||" "R8"
VEX_COMPILE="$VEX_COMPILE_CALL"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
VEX_COMPILE="$VEX_COMPILE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R8: a bare compile call (not inside 'if ! ') fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/compile-vex.sh" "if ! " "R8"
VEX_COMPILE='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
VEX_COMPILE="$VEX_COMPILE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R8: a scan step with no compile call fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/compile-vex.sh" "R8"

# 11: the definition of a digest is read, never guessed from the repository
#     name (F25; R9): in the run block of step scan a command calls
#     scripts/definition-of.sh, starts with 'if ! ' and carries no '||'; the
#     command calling scripts/compile-vex.sh carries "$definition" "$digest"
#     and not "$name" "$digest"; the command calling scripts/scan-image.sh
#     carries "$ref" "$definition" and not "$ref" "$name". The good shape
#     passes; no helper call, the helper call with '|| true', the helper call
#     outside 'if ! ', the compile handed "$name" and the scan handed "$name"
#     each fail naming the step, the script and the rule
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: the definition read inside 'if ! ', handed to the compile and the scan: exit 0" 0 "$rc" "$out"
DEFINITION_READ='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: a scan step with no call of the helper fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" "R9"
DEFINITION_READ='if ! definition=$(scripts/definition-of.sh "$repo" "$digest") || true; then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: a '|| true' on the helper call fails naming scan and the '||'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" "||" "R9"
DEFINITION_READ='definition=$(scripts/definition-of.sh "$repo" "$digest")'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: a bare helper call (not inside 'if ! ') fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" "if ! " "R9"
VEX_COMPILE="if ! ${VEX_COMPILE_CALL/\"\$definition\"/\"\$name\"}; then"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
VEX_COMPILE="$VEX_COMPILE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: the compile handed \"\$name\" fails naming scan and the script" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/compile-vex.sh" '"$definition" "$digest"' "R9"
IMAGE_SCAN='if scripts/scan-image.sh "$ref" "$name" "$vexdir" "$out" --remote; then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
IMAGE_SCAN="$IMAGE_SCAN_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: the scan handed \"\$name\" fails naming scan and the script" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/scan-image.sh" '"$ref" "$definition"' "R9"

# 12: R9 holds what the review found it only claimed (review L6 and "What R9
#     claims but does not hold"; mutants L4, L5, L7, L8). The workflow never
#     names REATTEST_DEFINITION_OF (a replaced helper in the re-attestation
#     makes the two callers disagree); the command reading the definition is,
#     stripped, exactly the good line: its arguments are "$repo" "$digest" and
#     nothing is appended inside the command substitution; step scan calls
#     scripts/scan-image.sh. Then four pins of what the lint already holds:
#     a compile carrying both "$definition" and "$name" (L4), a compile and a
#     scan handed neither (L5), a fallback other than '|| true' (L7), and a
#     second helper call that is the bad one (L8)
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
awk '{print} $0 == "        id: reattest" {print "        env:"; print "          REATTEST_DEFINITION_OF: scripts/other-helper.sh"}' "$SB/rescan.yml" > "$SB/step-env.yml"
out=$("$LINT" "$SB/step-env.yml" 2>&1); rc=$?
expect "R9: REATTEST_DEFINITION_OF in the env: of step reattest fails naming the variable" 1 "$rc" "$out" "::error file=$SB/step-env.yml::" "REATTEST_DEFINITION_OF" "R9"
{ printf 'env:\n  REATTEST_DEFINITION_OF: scripts/other-helper.sh\n'; cat "$SB/rescan.yml"; } > "$SB/top-env.yml"
out=$("$LINT" "$SB/top-env.yml" 2>&1); rc=$?
expect "R9: REATTEST_DEFINITION_OF in the workflow's env: fails naming the variable" 1 "$rc" "$out" "::error file=$SB/top-env.yml::" "REATTEST_DEFINITION_OF" "R9"
sed 's|run: scripts/reattest.sh|run: REATTEST_DEFINITION_OF=scripts/other-helper.sh scripts/reattest.sh|' "$SB/rescan.yml" > "$SB/run-env.yml"
out=$("$LINT" "$SB/run-env.yml" 2>&1); rc=$?
expect "R9: REATTEST_DEFINITION_OF set on the reattest command fails naming the variable" 1 "$rc" "$out" "::error file=$SB/run-env.yml::" "REATTEST_DEFINITION_OF" "R9"
DEFINITION_READ='if ! definition=$(scripts/definition-of.sh "$repo" "${manifests[0]}"); then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: the helper called with another second argument fails naming scan and the arguments" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" '"$repo" "$digest"' "R9"
DEFINITION_READ='if ! definition=$(scripts/definition-of.sh "$repo" "$digest" "$name"); then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: the helper called with a third argument fails naming scan and the arguments" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" '"$repo" "$digest"' "R9"
DEFINITION_READ='if ! definition=$(scripts/definition-of.sh "$repo" "$digest"; echo "$name"); then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: a fallback appended inside the command substitution ('; echo \"\$name\"') fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" "R9"
IMAGE_SCAN='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
IMAGE_SCAN="$IMAGE_SCAN_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9: a scan step with no call of scripts/scan-image.sh fails naming scan" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/scan-image.sh" "R9"
VEX_COMPILE='if ! scripts/compile-vex.sh triage/vex "$vexdir" "$name" "$digest" "$definition" "$digest"; then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
VEX_COMPILE="$VEX_COMPILE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9 (pin L4): a compile carrying \"\$name\" \"\$digest\" beside \"\$definition\" \"\$digest\" fails naming scan and the script" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/compile-vex.sh" '"$name" "$digest"' "R9"
VEX_COMPILE="if ! ${VEX_COMPILE_CALL/\"\$definition\"/\"\${repo##*/}\"}; then"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
VEX_COMPILE="$VEX_COMPILE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9 (pin L5): a compile handed neither \"\$definition\" nor \"\$name\" fails naming scan and the script" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/compile-vex.sh" '"$definition" "$digest"' "R9"
IMAGE_SCAN='if scripts/scan-image.sh "$ref" "${repo##*/}" "$vexdir" "$out" --remote; then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
IMAGE_SCAN="$IMAGE_SCAN_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9 (pin L5): a scan handed neither \"\$definition\" nor \"\$name\" fails naming scan and the script" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/scan-image.sh" '"$ref" "$definition"' "R9"
DEFINITION_READ='if ! definition=$(scripts/definition-of.sh "$repo" "$digest") || definition="$name"; then'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9 (pin L7): a fallback other than '|| true' on the helper call fails naming scan and the '||'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" "with a fallback ('||')" "R9"
DEFINITION_READ="$DEFINITION_READ_GOOD${NL}${IND}"'definition=$(scripts/definition-of.sh "$repo" "$digest") || true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
DEFINITION_READ="$DEFINITION_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R9 (pin L8): a second helper call with a fallback, after a good one, fails naming scan and the '||'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'scan'" "scripts/definition-of.sh" "with a fallback ('||')" "R9"

# 13: the comment half of R9's last part (second review N54, a pin of what the
#     lint already holds): the workflow file never names REATTEST_DEFINITION_OF,
#     in a comment either. The good workflow with the variable in one YAML
#     comment and nowhere else fails naming the variable and the rule, and that
#     is the only violation
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
awk '{print} $0 == "        id: reattest" {print "        # REATTEST_DEFINITION_OF: scripts/other-helper.sh"}' "$SB/rescan.yml" > "$SB/comment.yml"
out=$("$LINT" "$SB/comment.yml" 2>&1); rc=$?
expect "R9 (pin N54): REATTEST_DEFINITION_OF in a YAML comment only fails naming the variable" 1 "$rc" "$out" "::error file=$SB/comment.yml::" "the workflow names REATTEST_DEFINITION_OF" "R9" "lint-rescan-reads: 1 violation(s)"

# 14: the summary never prints 0 for a compat check not made (F58, Req 4.10;
#     R10). Step authenticity keeps the script's output with tee, writes
#     lapsed only on a command that greps the script's closing line
#     ('check-authenticity: ... lapsed compat review-by date(s)'), and writes
#     compat_unevaluated, the count of compat records with ok == null; step
#     summary carries no fallback on steps.authenticity.outputs.lapsed, prints
#     'compat review-by dates: not evaluated' and names
#     steps.authenticity.outputs.compat_unevaluated. Example: a run whose
#     active-set read refuses (check-authenticity.sh exits before the compat
#     loop) printed "0 lapsed"; it reads "not evaluated". The good shape
#     passes; today's summary line, a summary without the "not evaluated"
#     text, a summary that ignores the not-evaluated count, today's unguarded
#     lapsed write, a call without tee, no not-evaluated count and a missing
#     step id summary each fail naming the step and the rule
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R10: lapsed written on the closing line, not-evaluated counted, the summary says not evaluated: exit 0" 0 "$rc" "$out"
SUMMARY_COMPAT='echo "- authenticity signals: ${{ steps.authenticity.outputs.verified || 0 }} verified, ${{ steps.authenticity.outputs.lapsed || 0 }} lapsed compat review-by date(s)"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_COMPAT="$SUMMARY_COMPAT_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R10: today's summary line ('lapsed || 0') fails naming summary and the fallback" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "steps.authenticity.outputs.lapsed" "||" "R10"
SUMMARY_COMPAT='echo "- compat review-by dates: ${{ steps.authenticity.outputs.lapsed }} lapsed, ${{ steps.authenticity.outputs.compat_unevaluated }} chart(s) not parsed"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_COMPAT="$SUMMARY_COMPAT_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R10: a summary that never prints 'not evaluated' fails naming summary" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "compat review-by dates: not evaluated" "R10"
SUMMARY_COMPAT='if [ -z "${{ steps.authenticity.outputs.lapsed }}" ]; then echo "- compat review-by dates: not evaluated"; else echo "- compat review-by dates: ${{ steps.authenticity.outputs.lapsed }} lapsed"; fi'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_COMPAT="$SUMMARY_COMPAT_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R10: a summary that ignores the count of charts not evaluated fails naming summary" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "steps.authenticity.outputs.compat_unevaluated" "R10"
AUTH_LAPSED="echo \"lapsed=\$(jq -s '[.[] | select(.class == \"compat\" and .ok == false)] | length' \"\$OUT/authenticity.jsonl\")\" >> \"\$GITHUB_OUTPUT\""
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
AUTH_LAPSED="$AUTH_LAPSED_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R10: lapsed written whether or not the closing line was printed (today's shape) fails naming authenticity" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'authenticity'" "lapsed compat review-by date" "R10"
AUTH_CALL='scripts/check-authenticity.sh . "$OUT/authenticity.jsonl"; rc=$?'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
AUTH_CALL="$AUTH_CALL_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R10: the script's output not kept with tee fails naming authenticity" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'authenticity'" "tee" "R10"
AUTH_UNEVAL='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
AUTH_UNEVAL="$AUTH_UNEVAL_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R10: no count of the compat records not evaluated fails naming authenticity" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'authenticity'" "compat_unevaluated" "R10"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
grep -vxF '        id: summary' "$SB/rescan.yml" > "$SB/no-summary.yml"
out=$("$LINT" "$SB/no-summary.yml" 2>&1); rc=$?
expect "R10: a workflow without the step id summary is refused by name" 1 "$rc" "$out" "::error file=$SB/no-summary.yml::" "id: summary"

# 15: the duplicate check reads every filed cve issue, open or closed (F76,
#     Req 6.65; R1). Example: CVE-2026-100349 on kin-openapi in grafana, its
#     issue closed, is reported again on a day the lifecycle withholds
#     reopens. Read with mode ids (open issues only, today's shape) the id is
#     not in existing.json and a second issue is filed; read with mode filed
#     it is, nothing is filed, and the next attested day the lifecycle
#     reopens the closed issue (Req 6.57)
fresh; reads_wf "$MAP_READ" 'scripts/open-cve-issues.sh ids > "$OUT/existing.json"' "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R1: step dedup reading the open issues only (mode ids) fails naming dedup and mode filed" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'dedup'" "scripts/open-cve-issues.sh filed" "R1"

# 16: the status issue rolls over monthly (F72, Req 6.47, 6.66, 6.67; R6).
#     Step status_previous asks the month lookup as its one call, exactly
#     answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH");
#     the one-argument call of before F72 makes status-issue.sh exit 2 (a
#     usage error), so the real run would fail every day. Since the review of
#     PR B (finding 3) the publish is the tested scripts/status-publish.sh:
#     step status_previous writes the whole answer to answer.txt and step
#     status_publish runs exactly the script's call, after a 'set -e...'
#     line, with no gh call of its own. Example: the first run in December
#     answers 'rollover 151'; the script creates "Catalogue status 2026-12",
#     then #151 gets the note, the legacy title and is closed (its order is
#     held by scripts/status-publish_test.sh). Changed in that review: the
#     three variants that pinned the inline publish (a close before the
#     create, a create with '|| true', the publish of before F72 with no
#     close) are replaced by the ones below. The good shape passes; the
#     one-argument read, the inline publish of before finding 3, the call
#     with a fallback, the call without '>> "$GITHUB_OUTPUT"', a gh close
#     beside the call, the 'set -e' only after the call, no answer file
#     written and a missing step id status_publish each fail by name
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6: the month lookup asked as the one call, the publish through scripts/status-publish.sh: exit 0" 0 "$rc" "$out"
STATUS_READ='number=$(scripts/status-issue.sh "$OUT/status/previous.md")'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_READ="$STATUS_READ_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F72): today's one-argument lookup fails naming status_previous and the month call" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" "$STATUS_READ_GOOD" "R6"
STATUS_PUBLISH="$STATUS_PUBLISH_INLINE"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (finding 3): the inline publish of before fails naming status_publish, the script call and its own gh calls" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_publish'" "$STATUS_PUBLISH_GOOD" "gh issue create" "R6"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD || true"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (finding 3): the script call with a fallback fails naming status_publish and the '||'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_publish'" "||" "R6"
STATUS_PUBLISH='scripts/status-publish.sh "$OUT/status/answer.txt" "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (finding 3): the script call without its stdout appended to GITHUB_OUTPUT (the summary's url lost) fails naming status_publish and the exact call" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_publish'" "$STATUS_PUBLISH_GOOD" "R6"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD${NL}          "'for k in $CLOSE; do gh issue close "$k"; done'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (finding 3): a gh close of the step's own beside the script call fails naming status_publish" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_publish'" "gh issue close" "R6"
# the run block's 'set -euo pipefail' line moved from before the call to after it
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
python3 - "$SB/rescan.yml" "$STATUS_PUBLISH_GOOD" <<'PY'
import sys
path, call = sys.argv[1], "          " + sys.argv[2] + "\n"
set_line = "          set -euo pipefail\n"
s = open(path).read()
s = s.replace(set_line + call, call + set_line, 1)
open(path, "w").write(s)
PY
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (finding 3): a 'set -e' only after the script call fails naming status_publish" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_publish'" "set -e" "R6"
STATUS_ANSWER='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_ANSWER="$STATUS_ANSWER_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (finding 3): no answer file written by status_previous fails naming status_previous and answer.txt" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_previous'" '"$OUT/status/answer.txt"' "R6"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
grep -vxF '        id: status_publish' "$SB/rescan.yml" > "$SB/no-status-publish.yml"
out=$("$LINT" "$SB/no-status-publish.yml" 2>&1); rc=$?
expect "R6 (F72): a workflow without the step id status_publish is refused by name" 1 "$rc" "$out" "::error file=$SB/no-status-publish.yml::" 'no step with `id: status_publish`'

# 17: the status is built after a failed re-attestation (F71, Req 6.63;
#     R6). The status step reads the re-attestation record: a line refusing
#     by name when "$OUT/reattest.jsonl" is missing or empty ('[ -s ... ]'
#     with an '::error::'), before the call of cmd/rescan-status, and every
#     such call carries --reattest-record "$OUT/reattest.jsonl". The summary
#     names the digests not re-attested today. Example: valkey@sha256:1a2b...
#     failed with "compile"; the status is still built, its rows keep their
#     last known clocks, and the summary reads "1 digest(s) not re-attested
#     today: valkey@sha256:1a2b...". On a day reattest.sh exits 2 (unusable
#     inputs) no line is written, and the status step refuses by name rather
#     than read every digest as missing. The good shape passes; the call
#     without the record, the record under another path, no call at all, the
#     guard removed, a guard that tests only that the file exists, a guard
#     after the call, a guard that names nothing and a summary that never
#     says "not re-attested today" each fail naming the step and the rule
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): the status refuses an empty record, hands it on, the summary names the digests: exit 0" 0 "$rc" "$out"
STATUS_BUILD="${STATUS_BUILD_GOOD/ --reattest-record \"\$OUT\/reattest.jsonl\"/}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): rescan-status called without --reattest-record fails naming status and the argument" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '--reattest-record "$OUT/reattest.jsonl"' "R6"
STATUS_BUILD="${STATUS_BUILD_GOOD/--reattest-record \"\$OUT\/reattest.jsonl\"/--reattest-record \"\$OUT\/status\/reattest.jsonl\"}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): --reattest-record pointing at another file fails naming status and the argument" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '--reattest-record "$OUT/reattest.jsonl"' "R6"
STATUS_BUILD='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a status step that never calls cmd/rescan-status fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "cmd/rescan-status" "R6"
RECORD_GUARD='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): no refusal on a missing or empty record fails naming status and the test" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "R6"
RECORD_GUARD="${RECORD_GUARD_GOOD/\[ -s /[ -e }"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard testing only that the record exists ('[ -e', an empty record passes) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "R6"
RECORD_GUARD='true'; STATUS_BUILD="$STATUS_BUILD_GOOD${NL}${IND}$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"; STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): the guard only after the call of rescan-status fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "R6"
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] || exit 1'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard that exits without an '::error::' line fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "::error::" "R6"
SUMMARY_STATUS='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary that never says 'not re-attested today' fails naming summary" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "not re-attested today" "R6"

# 18: the guard's '::error::' branch exits (F71, Req 6.63; R6; a follow-up
#     of case 17, which holds the test and the '::error::' but not the
#     exit). Written as '[ -s "$OUT/reattest.jsonl" ] || echo "::error::..."'
#     the step prints the refusal and goes on, and rescan-status then fails
#     on a missing record without the guard's name. The good shape
#     ('|| { echo "::error::..."; exit 1; }') passes, and so does 'exit 2'
#     (non-zero is the rule, not 1 only); the echo alone, the braces without
#     an exit, an 'exit 0' and a bare 'exit' (it exits with the echo's
#     status, 0, so the step goes on) each fail naming step 'status' and the
#     rule, "(F71, Req 6.63, R6)" like the other R6 errors
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose '::error::' branch exits 1 passes" 0 "$rc" "$out"
RECORD_GUARD="${RECORD_GUARD_GOOD/exit 1/exit 2}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose '::error::' branch exits 2 passes (non-zero is the rule, not 1 only)" 0 "$rc" "$out"
RECORD_GUARD="${RECORD_GUARD_GOOD/\{ /}"; RECORD_GUARD="${RECORD_GUARD%; exit 1; \}}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard that prints its '::error::' and goes on ('|| echo', no exit) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "exit" "(F71, Req 6.63, R6)"
RECORD_GUARD="${RECORD_GUARD_GOOD/ exit 1;/}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose braces hold the '::error::' and no exit fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "exit" "(F71, Req 6.63, R6)"
RECORD_GUARD="${RECORD_GUARD_GOOD/exit 1/exit 0}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose '::error::' branch exits 0 fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "exit" "(F71, Req 6.63, R6)"
RECORD_GUARD="${RECORD_GUARD_GOOD/exit 1/exit}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose '::error::' branch ends in a bare 'exit' (the echo's status, 0) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "exit" "(F71, Req 6.63, R6)"

# 19: the guard's '::error::' and its exit sit inside the '|| { ...; }' group
#     (F71, Req 6.63; R6; a follow-up of case 18, which holds that the
#     refusal exits non-zero but not that the exit is taken only on the
#     refusal). Written as
#     '[ -s "$OUT/reattest.jsonl" ] || echo "::error::..."; exit 1' the exit
#     is a command of its own after the guard, so it runs on every run: the
#     step exits 1 and the status is never built, also on a day the record
#     is there. '|| { echo "::error::..."; }; exit 1' is the same, its braces
#     closing before the exit, and so is '|| echo "::error::..." && exit 1'
#     (bash reads it as '(test || echo) && exit 1', so on a present record
#     the test succeeds and the exit runs, on a missing one the echo does).
#     Example: valkey@sha256:1a2b... failed with "compile", the record holds
#     its failed line beside the healthy digests' lines, and the step still
#     exits 1 before rescan-status. The real shape
#     ('|| { echo "::error::..."; exit 1; }') passes; the three shapes each
#     fail naming step 'status', the guard and the exit,
#     "(F71, Req 6.63, R6)" like case 18's refusals
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose '::error::' and exit sit inside its '|| { ...; }' group passes" 0 "$rc" "$out"
RECORD_GUARD="${RECORD_GUARD_GOOD/\{ /}"; RECORD_GUARD="${RECORD_GUARD%; \}}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): an unbraced guard ('|| echo \"::error::...\"; exit 1', the exit runs on every run) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "exit" "(F71, Req 6.63, R6)"
RECORD_GUARD="${RECORD_GUARD_GOOD%; exit 1; \}}; }; exit 1"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose braces close before its exit ('|| { echo \"::error::...\"; }; exit 1') fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "exit" "(F71, Req 6.63, R6)"
RECORD_GUARD="${RECORD_GUARD_GOOD/\{ /}"; RECORD_GUARD="${RECORD_GUARD%; exit 1; \}} && exit 1"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard chained with '&&' ('|| echo \"::error::...\" && exit 1', the exit runs on every run) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '[ -s "$OUT/reattest.jsonl" ]' "exit" "(F71, Req 6.63, R6)"
#     What comes before the test and after the group's closing '}' counts
#     too, since the whole guard line is run. Written as
#     '! [ -s "$OUT/reattest.jsonl" ] || { echo "::error::..."; exit 1; }'
#     the '!' flips the test, so the group runs when the record is there;
#     written as '[ -s ... ] || { echo "::error::..."; exit 1; }; exit 1'
#     a second exit follows the group and runs on every run. Either way the
#     step exits 1 on a day the record is there (valkey@sha256:1a2b...'s
#     failed line beside the healthy digests' lines), so the status is never
#     built. Each fails naming step 'status', the guard as written and the
#     rule, "(F71, Req 6.63, R6)"; the good shapes above, case 18's 'exit 2'
#     and the real rescan.yml (its guard, line 1121; case 1) still pass
RECORD_GUARD="! $RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose test is negated ('! [ -s ... ] || { echo \"::error::...\"; exit 1; }', the group runs when the record is there) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" '! [ -s "$OUT/reattest.jsonl" ] || { echo "::error::catalogue status' "exit" "(F71, Req 6.63, R6)"
RECORD_GUARD="$RECORD_GUARD_GOOD; exit 1"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard with an exit after its group ('|| { echo \"::error::...\"; exit 1; }; exit 1', the second exit runs on every run) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" 'no status published today (Req 6.63)"; exit 1; }; exit 1' "exit" "(F71, Req 6.63, R6)"

# 20: the guard is run, not read (F71, Req 6.63; R6; PR E, item 28; a
#     follow-up of cases 17 to 19, whose guard lines these runs now hold).
#     The lint runs the status step's lines, from the first through the
#     guard line, under bash in a temporary folder: with no record, with an
#     empty record and with a record of one line. Without a record or with
#     an empty one the lines exit non-zero and print a line starting
#     '::error::' that names reattest.jsonl; with a record they run to
#     their end. The first shape this refuses is a guard that names
#     nothing: written as
#     '[ -s "$OUT/reattest.jsonl" ] || { : "::error::..."; exit 1; }'
#     (the ':' no-op where the 'echo' stood) the step exits 1 on a missing
#     record but prints no '::error::' line, so the run fails without
#     saying why. Its text still holds '::error::' followed by 'exit 1'
#     inside the group, so a lint that reads the line passes it. Example:
#     on a day scripts/reattest.sh exits 2 (unusable inputs) and writes no
#     line, the status step goes red and nothing in the log names the
#     missing record. It fails naming step 'status', reattest.jsonl,
#     '::error::' and the rule, "(F71, Req 6.63, R6)" like the other R6
#     refusals
RECORD_GUARD="${RECORD_GUARD_GOOD/echo /: }"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard that names nothing ('|| { : \"::error::...\"; exit 1; }', exit 1 with no '::error::' line) fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "reattest.jsonl" "::error::" "(F71, Req 6.63, R6)"

# 21: the lines run up to the guard read no variable the lint cannot answer
#     for (F71, Req 6.63; R6; PR E; a follow-up of case 20). The runs of
#     case 20 set OUT and give each env: name one made-up word, so their
#     verdict holds for those values only. The lines from the step's first
#     through the guard may read OUT and the names the real workflow's lines
#     above the guard use as their own (its loop variable 'f'), and nothing
#     else. A guard written as '[ "${STATUS_MODE:-}" = rollover ] ||'
#     followed by the good guard passes all three runs, since STATUS_MODE is
#     unset there and the record test decides (the ':-' keeps the runs'
#     'set -u' quiet), but it skips that test whenever STATUS_MODE is
#     rollover. Example: on the month's first run step status_previous
#     answers 'rollover 151', so STATUS_MODE is rollover on the runner; if
#     scripts/reattest.sh exits 2 that day (unusable inputs) and writes no
#     line, the step goes on to rescan-status and no '::error::' line names
#     the missing record. It fails naming step 'status', the variable
#     STATUS_MODE and the rule, "(F71, Req 6.63, R6)" like the other R6
#     refusals
RECORD_GUARD='[ "${STATUS_MODE:-}" = rollover ] || '"$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard skipped when STATUS_MODE is rollover (the month's first run never tests the record) fails naming status and STATUS_MODE" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "STATUS_MODE" "(F71, Req 6.63, R6)"

# 22: the lines run up to the guard name no env: name, with or without a
#     '$' (F71, Req 6.63; R6; PR E; a follow-up of case 21). Case 21 finds a
#     variable by its '$', but bash also reads a name bare: '[[ -v NAME ]]'
#     tests whether NAME is set, and '(( ))' reads a name without one. The
#     lines from the step's first through the guard name no name declared
#     under env: of the workflow, of the job that holds the step or of the
#     step itself, other than OUT. Written as '[[ -v STATUS_MODE ]] ||' in
#     front of the guard, the line passes the three runs (STATUS_MODE is not
#     set there, so the record test decides) and holds no '$STATUS_MODE',
#     yet step status declares STATUS_MODE under env:, so on the runner it
#     is set on every run and the record is never tested. Example: on the
#     month's first run step status_previous answers 'rollover 151' and
#     STATUS_MODE is rollover (on the other days current, set all the same);
#     if scripts/reattest.sh exits 2 that day (unusable inputs) and writes
#     no line, the step goes on to rescan-status and no '::error::' line
#     names the missing record. The workflow reads_wf writes declares no
#     env: on step status, so the variant is a copy of the real rescan.yml
#     with that text put in front of its one guard line (the issue
#     lifecycle's own test of the same file stays as it is). An edit that
#     does not change exactly one line fails this case with its own
#     message, so a reworded workflow never lets it pass on an unchanged
#     copy. It fails naming step 'status', STATUS_MODE and the rule,
#     "(F71, Req 6.63, R6)" like the other R6 refusals
fresh; cp "$REAL" "$SB/rescan.yml"
python3 - "$SB/rescan.yml" <<'PY'
import sys
path = sys.argv[1]
lines = open(path).read().split("\n")
for i, l in enumerate(lines):
    body = l.lstrip()
    if body.startswith('[ -s "$OUT/reattest.jsonl" ] || {') and "catalogue status" in body:
        lines[i] = l[:len(l) - len(body)] + "[[ -v STATUS_MODE ]] || " + body
open(path, "w").write("\n".join(lines))
PY
changed=$(diff "$REAL" "$SB/rescan.yml" | grep -c '^>')
if [ "$changed" -ne 1 ]; then
  fail "R6 (F71): the variant of case 22 is the real rescan.yml with '[[ -v STATUS_MODE ]] || ' in front of step status's guard line" \
    "the edit changed $changed line(s) of the copy, wanted exactly 1: the guard line of step status ('[ -s \"\$OUT/reattest.jsonl\" ] || {' naming 'catalogue status') was not found as written, or found more than once; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): a guard skipped whenever STATUS_MODE is set ('[[ -v STATUS_MODE ]] ||', no '\$'; step status declares it under env:, so the record is never tested) fails naming status and STATUS_MODE" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "STATUS_MODE" "(F71, Req 6.63, R6)"
fi

# 23: the summary outlives a cut-off record line (F71, Req 6.63; R6; PR E,
#     item 31; a follow-up of case 17, which holds that the summary says
#     'not re-attested today' but not that it gets that far). The lint runs
#     step summary's run block under bash in a temporary folder, each
#     '${{ ... }}' expression replaced by a fixed word, with a record whose
#     last line is cut off, and requires that the block runs to its end and
#     that its output says the record could not be read whole. The
#     shape this refuses is the summary's read of the record as the real
#     rescan.yml has it today, written out here (not SUMMARY_STATUS_GOOD,
#     which a later change rewrites): 'notre=$(jq -r ... "$OUT/reattest.jsonl"
#     | sort -u)' under 'set -euo pipefail', with nothing that answers a
#     line jq cannot parse. jq fails on that line and the step stops there,
#     yet the words 'not re-attested today' are in its text, so a lint that
#     reads the text passes it. Example: scripts/reattest.sh is killed while
#     writing, and the record holds valkey@sha256:64cbb1870ae4's failed line
#     and then half of grafana's line; that day's summary ends before the
#     status line and loses the provenance and inactive-definitions lines,
#     the VEX compilation table, the smoke and portability blocks and the
#     re-attestation table. It fails naming step 'summary', reattest.jsonl
#     and the rule, "(F71, Req 6.63, R6)" like the other R6 refusals
SUMMARY_STATUS='notre=""'"${NL}${IND}"'if [ -f "$OUT/reattest.jsonl" ]; then'"${NL}${PUB_IND}"'notre=$(jq -r '"'"'select(.failed != null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u)'"${NL}${IND}"'fi'"${NL}${IND}"'[ -z "$notre" ] || echo "- catalogue status: $(grep -c . <<<"$notre") digest(s) not re-attested today: $(paste -sd, <<<"$notre") (Req 6.63)"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary whose read of the record stops the step on a cut-off line (jq under 'set -euo pipefail', nothing answers a line it cannot parse) fails naming summary and reattest.jsonl" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "reattest.jsonl" "(F71, Req 6.63, R6)"

# 24: the summary names the digests it read from the record (F71, Req 6.63;
#     R6; PR E, item 32; a follow-up of cases 17 and 23). Case 17 holds that
#     the summary's text says 'not re-attested today' and case 23 that, run
#     with a record whose last line is cut off, it reaches its end and says
#     so; neither holds that the digests it names come from the record. Run
#     with that record (valkey@sha256:64cbb1870ae4's failed line, then half
#     of grafana's), the summary prints a line holding both
#     'not re-attested today' and 'valkey@sha256:64cbb1870ae4' (the
#     repository's last path part, '@' and the first 19 characters of the
#     digest, as the real rescan.yml prints it). The shape this refuses is
#     one echo that reads no record: '- catalogue status: digest(s) not
#     re-attested today: see the re-attestation step (Req 6.63); the
#     re-attestation record could not be read whole'. Its text holds
#     the words, and run it reaches its end and says the cut-off words, so a
#     lint that reads the text and runs the block for the cut-off words only
#     passes it. Example: valkey@sha256:64cbb1870ae4 failed with "compile";
#     a summary that only says "see the re-attestation step" names no digest
#     and leaves the reader to search the log for the one that failed. It
#     fails naming step 'summary', valkey@sha256:64cbb1870ae4,
#     'not re-attested today' and the rule, "(F71, Req 6.63, R6)" like the
#     other R6 refusals
SUMMARY_STATUS='echo "- catalogue status: digest(s) not re-attested today: see the re-attestation step (Req 6.63); the re-attestation record could not be read whole"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary that prints 'not re-attested today' without reading the record (one echo, 'see the re-attestation step') fails naming summary and valkey@sha256:64cbb1870ae4" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "valkey@sha256:64cbb1870ae4" "not re-attested today" "(F71, Req 6.63, R6)"

# 25: on an ordinary day the summary claims neither a cut record nor a
#     failed digest (F71, Req 6.63; R6; PR E; a follow-up of cases 23 and
#     24). Cases 23 and 24 run step summary with one record only, a failed
#     line and then a cut-off one, and hold what it says on that day;
#     nothing holds what it says when the record is whole and no digest
#     failed. Run with a whole record that holds no failed line (one line of
#     a re-attested digest), the summary reaches its end, no line of its
#     output holds 'not re-attested today' and its output does not say the
#     record could not be read whole. The shape this refuses is the
#     good summary with the '||' of its read made harmless ('|| true'), the
#     cut note set after the read on every run, and a line saying
#     'published' when no digest failed. Run with the record of cases 23
#     and 24 it reaches its end, says the cut-off words and names valkey, so
#     a lint that runs the block with that record only passes it. Example:
#     every digest re-attested, the record whole; that day's summary reads
#     "- catalogue status: published; the re-attestation record could not
#     be read whole", the reader is told every day that the record is
#     cut, and the note means nothing on the day it really is. It fails
#     naming step 'summary', the cut-off words and the rule,
#     "(F71, Req 6.63, R6)" like the other R6 refusals
SUMMARY_STATUS='record_cut=""'"${NL}${IND}"'notre=$(jq -r '"'"'select(.failed != null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u) || true'"${NL}${IND}"'record_cut="; the re-attestation record could not be read whole"'"${NL}${IND}"'[ -z "$notre" ] || echo "- catalogue status: $(grep -c . <<<"$notre") digest(s) not re-attested today: $(paste -sd, <<<"$notre") (Req 6.63)${record_cut}"'"${NL}${IND}"'[ -n "$notre" ] || echo "- catalogue status: published${record_cut}"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary that says the record could not be read whole on every run (the read's '||' made harmless, the cut note set after it) fails, run with a whole record holding no failed line, naming summary and the cut-off words" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "could not be read whole" "(F71, Req 6.63, R6)"

# 26: the status line itself says the record was cut (F71, Req 6.63; R6;
#     PR E, review finding 1; a follow-up of cases 23 and 24). Case 23
#     holds that, run with a record whose last line is cut off, the
#     summary's output says the record could not be read whole, and
#     case 24 that a line names the failed digest beside 'not re-attested
#     today'; the words of case 23 are accepted on any line, so the note of
#     the re-attestation table at the end of the summary satisfies them
#     alone. Run with that record (valkey@sha256:64cbb1870ae4's failed
#     line, then half of grafana's), the line that names the failed digest
#     beside 'not re-attested today' is itself the line that says the
#     record could not be read whole. The shape this refuses is the
#     good summary with the '||' of its read only setting a flag
#     (record_cut=yes), the status line printed without the cut note, and
#     the note printed on a later line of its own when the flag is set. Run
#     with that record it reaches its end, names valkey on the status line
#     and says the cut-off words on the next line, and run with a whole
#     record it claims neither, so a lint that looks for the cut-off words
#     anywhere in the output passes it. Example: a re-attestation killed
#     while writing after valkey's failed line; the status line reads
#     "- catalogue status: ...; 1 digest(s) not re-attested today:
#     valkey@sha256:64cbb1870ae4 (Req 6.63)", nothing on that line says
#     more may be missing, and its reader takes valkey for the one digest
#     not re-attested today, although grafana's line and any after it were
#     never read. It fails naming step 'summary',
#     valkey@sha256:64cbb1870ae4, the words 'could not be read' and the
#     rule, "(F71, Req 6.63, R6)" like the other R6 refusals
SUMMARY_STATUS='record_cut=""'"${NL}${IND}"'notre=$(jq -r '"'"'select(.failed != null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u) || record_cut=yes'"${NL}${IND}"'notre_line=""'"${NL}${IND}"'[ -z "$notre" ] || notre_line="; $(grep -c . <<<"$notre") digest(s) not re-attested today: $(paste -sd, <<<"$notre") (Req 6.63)"'"${NL}${IND}"'echo "- catalogue status: ${{ steps.status_publish.outputs.url }}${notre_line}"'"${NL}${IND}"'[ -z "$record_cut" ] || echo "_the re-attestation record could not be read whole_"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary whose status line names the digests read before the cut but says nothing of the cut (the note printed on a later line of its own) fails, run with a record whose last line is cut off, naming summary, valkey@sha256:64cbb1870ae4 and the cut-off words" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "valkey@sha256:64cbb1870ae4" "could not be read" "(F71, Req 6.63, R6)"

# 27: on an ordinary day an unchanged digest is not named as not
#     re-attested today (F71, Req 6.63; R6; PR E, review finding 2; a
#     follow-up of case 25). Case 25 runs step summary with a whole record
#     of one line, a digest re-attested, but scripts/reattest.sh writes two
#     more kinds of line on an ordinary day: a digest whose document did
#     not change ("reattested": false, no "failed", no "skipped") and a
#     digest skipped whole for a missing scan report ("skipped": "missing
#     report: ...", with "openvex_before" and no "reattested"). Neither is
#     a failure, and in this workflow 'not re-attested today' names the
#     failed digests only. Run with a whole record that holds a re-attested
#     line, an unchanged line and a skipped line, the summary reaches its
#     end and no line of its output holds 'not re-attested today'. The
#     shape this refuses is the good summary with its read widened from the
#     failed lines to every line not re-attested and not skipped
#     ('select(.reattested != true and .skipped == null)'). A failed line
#     has no "reattested": true either, so run with the record of cases 23
#     and 24 it still names valkey beside the cut-off words, and run with
#     the whole record of case 25 (its one line re-attested) it claims
#     nothing, so a lint that runs the block with those two records only
#     passes it. Example: an ordinary day, grafana re-attested, valkey
#     unchanged and cert-manager-controller skipped for a missing report;
#     that day's summary reads "- catalogue status: ...; 1 digest(s) not
#     re-attested today: valkey@sha256:...", its reader takes valkey for a
#     failed re-attestation, and on most days the line lists every
#     unchanged digest, so a real failure no longer stands out. It fails
#     naming step 'summary', 'not re-attested today' and the rule,
#     "(F71, Req 6.63, R6)" like the other R6 refusals
SUMMARY_STATUS='record_cut=""'"${NL}${IND}"'notre=$(jq -r '"'"'select(.reattested != true and .skipped == null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u) || record_cut="; the re-attestation record could not be read whole"'"${NL}${IND}"'notre_line=""'"${NL}${IND}"'[ -z "$notre" ] || notre_line="; $(grep -c . <<<"$notre") digest(s) not re-attested today: $(paste -sd, <<<"$notre") (Req 6.63)"'"${NL}${IND}"'echo "- catalogue status: ${{ steps.status_publish.outputs.url }}${notre_line}${record_cut}"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary that names every digest not re-attested and not skipped (its read widened from the failed lines, so an unchanged digest is listed too) fails, run with a whole record holding an unchanged and a skipped line, naming summary and 'not re-attested today'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "not re-attested today" "(F71, Req 6.63, R6)"

# 28: what the summary says is what it writes into GITHUB_STEP_SUMMARY
#     (F71, Req 6.63; R6; PR E, review finding 3; a follow-up of cases 23 to
#     27). Cases 23 to 27 run step summary's run block and judge what it
#     says, but they take its stdout and the text of the file
#     GITHUB_STEP_SUMMARY together. On a runner only that file becomes the
#     run's summary page; stdout goes to the step log, which the reader of
#     the summary does not open. The words the lint judges are the ones the
#     block writes into the file. The shape this refuses is the good
#     summary with its group's redirect dropped: the same lines, the
#     opening '{' and the closing '} >> "$GITHUB_STEP_SUMMARY"' each
#     replaced by ':' (the shell's command that does nothing), so every
#     line goes to stdout only and the file stays empty. Its output holds
#     every word cases 23 to 27 look for, so a lint that reads stdout and
#     the file together passes it. Example: an edit drops the redirect at
#     the end of the block; the step log shows every line, the run's
#     summary page is empty, and nobody is told which digest failed. It
#     fails naming step 'summary', GITHUB_STEP_SUMMARY and the rule,
#     "(F71, Req 6.63, R6)" like the other R6 refusals
SUMMARY_OPEN=':'; SUMMARY_CLOSE=':'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_OPEN="$SUMMARY_OPEN_GOOD"; SUMMARY_CLOSE="$SUMMARY_CLOSE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary whose lines go to stdout only (its group's '{' and '} >> \"\$GITHUB_STEP_SUMMARY\"' each replaced by ':', the file left empty) fails naming summary and GITHUB_STEP_SUMMARY" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "GITHUB_STEP_SUMMARY" "(F71, Req 6.63, R6)"

# 29: every line before the call of cmd/rescan-status that tests the record
#     is run (F71, Req 6.63; R6; PR E, review finding 15; a follow-up of
#     cases 18 to 20). The runs of case 20 take the status step's lines
#     from its first through the first line before that call that holds
#     '[ -s "$OUT/reattest.jsonl" ]', so a later line holding the same test
#     is never run. Taken through the last such line, the runs hold every
#     line before the call that tests the record. The shape this refuses is
#     the good guard followed, on the next line of the step, by
#     '[ -s "$OUT/reattest.jsonl" ] && exit 0': without a record and with
#     an empty one the good guard refuses by name, but with a record the
#     second line ends the step with success before rescan-status, so that
#     run does not reach its end. The first line alone passes the three
#     runs, so a lint that stops at the first such line passes it. Example:
#     on a day the record is there (valkey@sha256:1a2b...'s failed line
#     beside the healthy digests' lines), the status step is green without
#     building the status, so no status is published; the publish step
#     after it only finds the status body missing, and nothing says the
#     status step left early. It fails naming step 'status', 'exit 0' and
#     the rule, "(F71, Req 6.63, R6)" like the other R6 refusals
RECORD_GUARD="$RECORD_GUARD_GOOD${NL}${IND}"'[ -s "$OUT/reattest.jsonl" ] && exit 0'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a second test of the record after the guard that ends the step with success ('[ -s \"\$OUT/reattest.jsonl\" ] && exit 0' on the next line, the run with a record does not reach its end) fails naming status and 'exit 0'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "exit 0" "(F71, Req 6.63, R6)"

# 30: cmd/rescan-status is called by step status alone (F71, Req 6.63; R6;
#     PR E, review variant A10; a follow-up of cases 17 to 20). Cases 17 to
#     20 hold that step status refuses a missing or empty re-attestation
#     record by name before it calls cmd/rescan-status, and that every such
#     call carries --reattest-record "$OUT/reattest.jsonl"; the lint looks
#     at step status only. A run block of any other step of the workflow
#     that calls the tool is refused, naming that step. The shape this
#     refuses is the good workflow with one more step right after step
#     status: id status_preview, 'if: always()', and a run block of two
#     lines, 'set -euo pipefail' and 'go -C triage/rescan run
#     ./cmd/rescan-status --enumeration "$OUT/enumeration.tsv" --out-body
#     "$OUT/status/preview.md"', with no guard and no record. Step status is
#     as good as before, so a lint that looks at step status only passes
#     it. Example: a preview step added later, to show the status before it
#     is published; on a day valkey@sha256:1a2b... failed with "compile" the
#     preview, without the record, does not know that valkey's
#     re-attestation failed, reads every document as attested today and
#     builds its status from guesses, and on a day scripts/reattest.sh exits
#     2 (unusable inputs) and writes no line it runs all the same, and no
#     '::error::' line names the missing record. reads_wf writes a fixed
#     list of steps, so the variant is the file it writes with the step put
#     in after step status (the job's last step stays the check of the
#     failed scans, R5). An edit that does not add exactly one step, with
#     id status_preview, fails this case with its own message, so a changed
#     reads_wf never lets it pass on an unchanged copy. It fails naming step
#     'status_preview', cmd/rescan-status and the rule, "(F71, Req 6.63,
#     R6)" like the other R6 refusals
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
cp "$SB/rescan.yml" "$SB/good.yml"
python3 - "$SB/rescan.yml" <<'PY'
import sys
path = sys.argv[1]
lines = open(path).read().split("\n")
preview = ['      - name: catalogue status, preview',
           '        id: status_preview',
           '        if: always()',
           '        run: |',
           '          set -euo pipefail',
           '          go -C triage/rescan run ./cmd/rescan-status --enumeration "$OUT/enumeration.tsv" --out-body "$OUT/status/preview.md"']
at = next((i for i, l in enumerate(lines) if l == '        id: status'), None)
if at is not None:
    end = next((j for j in range(at + 1, len(lines)) if lines[j].startswith('      - ')), len(lines))
    lines[end:end] = preview
open(path, "w").write("\n".join(lines))
PY
steps=$(( $(grep -c '^      - ' "$SB/rescan.yml") - $(grep -c '^      - ' "$SB/good.yml") ))
ids=$(grep -c '^        id: status_preview$' "$SB/rescan.yml")
if [ "$steps" -ne 1 ] || [ "$ids" -ne 1 ]; then
  fail "R6 (F71): the variant of case 30 is the good workflow with step status_preview put in right after step status" \
    "the edit added $steps step(s) and the file holds $ids line(s) 'id: status_preview', wanted exactly 1 of each: the line '        id: status' was not found as reads_wf writes it; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): a second step calling cmd/rescan-status (status_preview, right after step status, 'if: always()', no guard and no --reattest-record) fails naming status_preview and cmd/rescan-status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "status_preview" "cmd/rescan-status" "(F71, Req 6.63, R6)"
fi

# 31: without jq on PATH the lint says so by name, before it judges the
#     workflow (F71, Req 6.63; R6; PR E, review finding 12). Since R6 the
#     lint runs the run block of step summary under bash, and that block
#     calls jq to read the re-attestation record. On a machine without jq
#     the block fails for a reason that is not the workflow's: every read
#     of the record fails, so no line names the failed digest and the note
#     that the record could not be read whole is written on an ordinary day
#     too, and the lint blames step 'summary' for both. The lint names the
#     missing tool instead: it exits 1 with an '::error::lint-rescan-reads:'
#     line that holds 'jq' and 'PATH', and judges no step, so no line of its
#     output names step 'summary'. The run is the real workflow with PATH
#     set to a folder of links to bash, python3, grep, sort and paste
#     alone: the lint itself needs bash and python3 (the shebang reaches
#     env by its full path, and dirname runs only when no workflow is
#     given), and the runs of step summary call grep, sort and paste beside
#     jq, so jq is the one tool missing there (with jq linked too, the lint
#     passes the real workflow in that folder). Example: a developer's
#     machine without jq; the lint tells them to fix a summary step that is
#     fine, and they go looking in a block that needs no change. When a
#     tool to link is not found on this test's PATH, when jq is still found
#     on the folder's PATH or when python3 cannot import yaml there, the
#     case fails with its own message and the lint is not run, so it never
#     passes or fails for another reason
JQLESS_TOOLS="bash python3 grep sort paste"
JQLESS=$(mktemp -d)
for t in $JQLESS_TOOLS; do
  src=$(type -P "$t") && ln -s "$src" "$JQLESS/$t"
done
name="R6 (F71): run without jq on PATH (a folder of links to $JQLESS_TOOLS alone), the lint exits 1 with an '::error::lint-rescan-reads:' line naming jq and PATH, and judges no step (no step 'summary' blamed)"
missing=""; for t in $JQLESS_TOOLS; do [ -x "$JQLESS/$t" ] || missing="$missing $t"; done
if [ -n "$missing" ]; then
  fail "$name" "the tool(s)$missing were not found on this test's PATH, so the folder lacks more than jq; install them, the lint was not run"
elif found=$(PATH="$JQLESS" "$JQLESS/bash" -c 'command -v jq'); then
  fail "$name" "jq is still found on the folder's PATH ($found), so the run would not be without jq; fix the folder in this case, the lint was not run"
elif ! yaml=$(PATH="$JQLESS" "$JQLESS/python3" -c 'import yaml' 2>&1); then
  fail "$name" "python3 cannot import yaml on the folder's PATH, so the lint would fail for that and not for jq; the lint was not run" "$yaml"
else
  out=$(PATH="$JQLESS" "$LINT" "$REAL" 2>&1); rc=$?
  if grep -qF -- "step 'summary'" <<<"$out"; then
    fail "$name" "the output names step 'summary': run without jq, the lint judged the workflow and blames step 'summary' for a tool that is missing, where it should name jq and stop" "$out"
  else
    expect "$name" 1 "$rc" "$out" "::error::lint-rescan-reads:" "jq" "PATH"
  fi
fi
rm -rf "$JQLESS"

# 32: a run that does not end is refused by name within the timeout, and
#     the timeout can be shortened for the tests (F71, Req 6.63; R6; PR E,
#     review finding 13 and the mutant run; a follow-up of cases 20 to 22
#     and 29, whose runs these are). The lint runs the status step's lines
#     through the guard, and step summary's run block, under bash with a
#     timeout of 20 seconds, and refuses a run that does not end within it,
#     naming the step. The job that runs the lint (conventions in
#     validate.yml) has no timeout of its own, so without the lint's a
#     hanging line above the guard would hold that job for hours, until
#     GitHub stops it after six. The timeout is read from
#     LINT_RESCAN_READS_TIMEOUT in whole seconds (unset means 20), so a test
#     can see the refusal without waiting three times 20 seconds. No case
#     held this before: a lint without the timeout, or one that took a
#     timeout for a success, passed this file. On a timeout the lint stops
#     every process the lines started, not bash alone. The shape this
#     refuses is the line 'sleep 30' above the good guard, so none of the
#     three runs ends. Example: a wait put above the guard for a file the
#     runs never make ('until [ -e "$OUT/reattest.done" ]; do sleep 5;
#     done'); the lint names step 'status' as the one that hangs, and the
#     'sleep 5' inside it does not live on after the lint. Run with
#     LINT_RESCAN_READS_TIMEOUT=1, the lint exits 1 naming step 'status',
#     'within 1 second' and the rule, "(F71, Req 6.63, R6)", in less than
#     15 seconds (the sleep alone takes 30), and no process whose whole
#     command line is 'sleep 30' and that was not running before the lint
#     is running after it. The time and the processes left are each checked
#     with a message of their own. When pgrep is not found the case fails
#     with its own message and the lint is not run
name="R6 (F71): a run that does not end ('sleep 30' above step status's guard), with LINT_RESCAN_READS_TIMEOUT=1, is refused naming status and 'within 1 second', in less than 15 seconds, and leaves no 'sleep 30' running"
if ! command -v pgrep >/dev/null; then
  fail "$name" "pgrep was not found on this test's PATH, so a 'sleep 30' left behind could not be seen; install it (procps), the lint was not run"
else
  RECORD_GUARD="sleep 30${NL}${IND}$RECORD_GUARD_GOOD"
  fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
  RECORD_GUARD="$RECORD_GUARD_GOOD"
  sleeps_before=$(pgrep -xf 'sleep 30')
  start=$SECONDS
  out=$(LINT_RESCAN_READS_TIMEOUT=1 "$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  took=$((SECONDS - start))
  sleeps_left=""
  for p in $(pgrep -xf 'sleep 30'); do
    grep -qx -- "$p" <<<"$sleeps_before" || sleeps_left="$sleeps_left $p"
  done
  expect "$name" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "within 1 second" "(F71, Req 6.63, R6)"
  if [ "$took" -ge 15 ]; then
    fail "$name" "the lint took $took seconds with LINT_RESCAN_READS_TIMEOUT=1, wanted less than 15: it did not take its timeout from the variable, or it waited for the runs to end"
  fi
  if [ -n "$sleeps_left" ]; then
    fail "$name" "after the lint, 'sleep 30' process(es) that were not running before it are still running (pid(s)$sleeps_left): on a timeout the lint stopped bash alone, and what the lines started lives on"
  fi
fi

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-rescan-reads tests passed"
