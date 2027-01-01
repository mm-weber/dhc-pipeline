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
  { printf 'name: rescan\non:\n  schedule:\n    - cron: "17 6 * * *"\njobs:\n  rescan:\n    runs-on: ubuntu-latest\n%s\n    steps:\n' "$RESCAN_OUTPUTS"; printf '%s\n' "$@"; } > "$SB/rescan.yml"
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
NL=$'\n'                         # a new line inside a variable's value
# The status_previous step's lines after the read (F72): the answer's mode,
# number and close list handed to the publish step. Inert, no case overrides
# them; they replace the former 'echo "number=${number}"' of the one-number
# read. reads_wf closes the group they open.
STATUS_HANDOFF='read -r mode number <<<"$(head -n 1 <<<"$answer")"'"${NL}          "'{'"${NL}          "'  echo "mode=${mode}"; echo "number=${number}"; echo "close=$(sed -n "s/^close //p" <<<"$answer" | paste -sd " ")"'
# The status branch (Req 6.47, 6.61, 6.62, 6.66, 6.67, 6.79; task 26.1; R6,
# task 26.9 slice S10). Step status_store, before step lifecycle, reads the
# branch's name from the policy file, fetches the branch and hands on whether
# it was there; step status_previous takes that word from it and hands it on;
# the build gets the fetched folder (in STATUS_BUILD_GOOD below); the issue is
# written only when the branch was there; and a job of its own, status-data,
# commits the day's status. reads_wf writes all of it by default; cases 86 to
# 90 override one variable for one variant each and restore it.
BRANCH_READ_GOOD='branch=$(scripts/triage-policy.sh . status-branch)'
STORE_FETCH_GOOD='store=$(scripts/status-branch.sh fetch "$branch" "$OUT/status/previous")'
STORE_OUT_GOOD='echo "store=${store%% *}"'
STORE_OUT_CLOSE_GOOD='} >> "$GITHUB_OUTPUT"'
STORE_SET="$STATUS_SET_GOOD"     # the status_store step's set line
BRANCH_READ="$BRANCH_READ_GOOD"  # the status_store step's line reading the branch's name
STORE_FETCH="$STORE_FETCH_GOOD"  # the status_store step's line fetching the branch
STORE_OUT="$STORE_OUT_GOOD"      # the status_store step's line handing on present or absent
STORE_OUT_CLOSE="$STORE_OUT_CLOSE_GOOD"  # the status_store step's line closing the group that writes GITHUB_OUTPUT
STORE_ENV='STORE: ${{ steps.status_store.outputs.store }}'  # env: of steps lifecycle and status_previous
STORE_KNOWN='[ "$STORE" = present ] || [ "$STORE" = absent ] || { echo "::error::catalogue status: the status branch was not fetched (the step that fetches it reports why); no status is built on a guess (Req 6.47)"; exit 1; }'
# The record of the versions seen (Req 6.79; R14): step lifecycle hands the
# fetched one to the decision and has the day's one written into the status
# data folder, and step status carries the fetched one when none was written.
# Case 105 mutates these lines in the real rescan.yml.
SEEN_GUARD='if [ "$STORE" = present ] || [ "$STORE" = absent ]; then seen=(--seen-previous "$OUT/status/previous/seen-versions.json"); fi'
SEEN_ARGS='${seen[@]+"${seen[@]}"}'
SEEN_OUT='--seen-out "$OUT/status/data/seen-versions.json"'
CARRY_IF='if [ ! -e "$OUT/status/data/seen-versions.json" ] && [ -e "$OUT/status/previous/seen-versions.json" ]; then'
CARRY_MKDIR='mkdir -p "$OUT/status/data"'
CARRY_CP='cp "$OUT/status/previous/seen-versions.json" "$OUT/status/data/seen-versions.json"'
PUBLISH_IF_GOOD="always() && steps.status.outcome == 'success' && steps.status_previous.outputs.store == 'present'"
PUBLISH_IF="$PUBLISH_IF_GOOD"    # the status_publish step's if:
DATA_IF_GOOD="always() && needs.rescan.outputs.generated != ''"
DATA_COMMIT_GOOD='scripts/status-branch.sh commit "$branch" status-data "$MESSAGE"'
DATA_JOB=present                 # present | removed: whether the status-data job is there
DATA_NEEDS='    needs: rescan'   # the status-data job's needs: line
DATA_IF="$DATA_IF_GOOD"          # the status-data job's if:
# The status-data job's key (Req 6.71; task 26.5; R6). Its token only reads;
# it pushes with the deploy key its first step, the checkout, leaves behind,
# and the key is a secret of the environment status-data. Cases 91 to 95
# override one variable for one variant each and restore it.
DATA_PERMISSIONS_GOOD="    permissions:${NL}      contents: read"
DATA_ENVIRONMENT_GOOD='    environment: status-data'
DATA_KEY_GOOD='ssh-key: ${{ secrets.STATUS_DATA_DEPLOY_KEY }}'
DATA_CHECKOUT_GOOD="      - uses: actions/checkout@v0${NL}        with:${NL}          $DATA_KEY_GOOD"
DATA_PERMISSIONS="$DATA_PERMISSIONS_GOOD"  # the status-data job's permissions: line(s)
DATA_ENVIRONMENT="$DATA_ENVIRONMENT_GOOD"  # the status-data job's environment: line(s)
DATA_CHECKOUT="$DATA_CHECKOUT_GOOD"  # the status-data job's first step
DATA_BRANCH_READ="$BRANCH_READ_GOOD"  # the status-data job's line reading the branch's name
DATA_COMMIT="$DATA_COMMIT_GOOD"  # the status-data job's line committing the day's status
# A close or reopen is applied after the commit that holds its evidence (Req
# 6.72; task 26.4; R6). Step lifecycle writes the evidence files beside the
# status data, the job status-data hands on the commit it made, and a job of
# its own, lifecycle-apply, applies what was decided with that commit.
# reads_wf writes all of it by default; cases 96 to 102 override one variable
# for one variant each and restore it.
EVIDENCE_DIR_GOOD='--evidence-dir "$OUT/status/data"'
COMMIT_OUTPUT_GOOD='commit: ${{ steps.commit.outputs.commit }}'
COMMIT_LINE_GOOD='echo "commit=$(cut -d'"' '"' -f2 "${RUNNER_TEMP}/status-commit.txt")" >> "$GITHUB_OUTPUT"'
EVIDENCE_DIR="$EVIDENCE_DIR_GOOD"    # the lifecycle step's argument naming the evidence files' folder
DATA_OUTPUTS_GOOD="    outputs:"$'\n'"      $COMMIT_OUTPUT_GOOD"
DATA_OUTPUTS="$DATA_OUTPUTS_GOOD"    # the status-data job's outputs: lines
DATA_COMMIT_ID=commit                # the id of the status-data job's step that commits
COMMIT_LINE="$COMMIT_LINE_GOOD"      # that step's line handing on the commit, after the commit command
APPLY_JOB=present                    # present | removed: whether the lifecycle-apply job is there
APPLY_NEEDS_GOOD='    needs: [rescan, status-data]'
APPLY_IF_GOOD="always() && needs.rescan.outputs.lifecycle == 'success'"
APPLY_PERMISSIONS_GOOD="    permissions:"$'\n'"      contents: read"$'\n'"      issues: write"
APPLY_COMMIT_GOOD='COMMIT: ${{ needs.status-data.outputs.commit }}'
APPLY_CALL_GOOD='scripts/lifecycle-apply.sh lifecycle "$COMMIT" > "${RUNNER_TEMP}/lifecycle-counts.txt" || rc=$?'
APPLY_NEEDS="$APPLY_NEEDS_GOOD"      # the lifecycle-apply job's needs: line
APPLY_IF="$APPLY_IF_GOOD"            # the lifecycle-apply job's if:
APPLY_PERMISSIONS="$APPLY_PERMISSIONS_GOOD"  # the lifecycle-apply job's permissions: line(s)
APPLY_COMMIT="$APPLY_COMMIT_GOOD"    # its applying step's env: line naming the commit
APPLY_CALL="$APPLY_CALL_GOOD"        # its applying step's call of the script
APPLY_RC='rc=0'                      # its applying step's line before that call
APPLY_EXIT_GOOD='exit "$rc"'
APPLY_EXIT="$APPLY_EXIT_GOOD"        # its applying step's last line
# The decided actions reach that job as the artifact lifecycle-actions; the
# job rescan hands on whether its upload succeeded.
RESCAN_OUTPUT_GOOD='lifecycle: ${{ steps.lifecycle_upload.outcome }}'
RESCAN_OUTPUTS_GOOD="    outputs:"$'\n'"      $RESCAN_OUTPUT_GOOD"
RESCAN_OUTPUTS="$RESCAN_OUTPUTS_GOOD"  # the rescan job's outputs: lines
UPLOAD_IF_GOOD="steps.lifecycle.outcome == 'success'"
UPLOAD_GOOD=('      - name: issue lifecycle, the decided actions' '        id: lifecycle_upload' "        if: always() && $UPLOAD_IF_GOOD" \
  '        uses: actions/upload-artifact@v0' '        with:' '          name: lifecycle-actions' '          path: rescan-out/lifecycle')
UPLOAD=("${UPLOAD_GOOD[@]}")          # the lines of step lifecycle_upload, after step lifecycle
UPLOAD_EARLY=()                      # the same lines before step lifecycle; none in the good workflow
DOWNLOAD_GOOD=('      - name: the decided actions of the rescan job' '        uses: actions/download-artifact@v0' '        with:' '          name: lifecycle-actions' '          path: lifecycle')
DOWNLOAD=("${DOWNLOAD_GOOD[@]}")      # the lines of the lifecycle-apply job's step before the applying one
APPLY_MORE=()                        # lines of one more step of lifecycle-apply; none in the good workflow
RESCAN_APPLY=()                      # lines of a step after step lifecycle in the rescan job; none in the good workflow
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
STATUS_BUILD_GOOD='go -C triage/rescan run ./cmd/rescan-status \'"${NL}            "'--enumeration "$OUT/enumeration.tsv" --reattest "$OUT/reattest" --reattest-record "$OUT/reattest.jsonl" --reports "$OUT/trivy" --removed "$OUT/status/removed.txt" \'"${NL}            "'--previous-body "$OUT/status/previous.md" --previous-dir "$OUT/status/previous" \'"${NL}            "'--out-json "$OUT/status/metrics.json" --out-body "$OUT/status/issue.md" --out-html "$OUT/site/index.html"'
SUMMARY_STATUS_GOOD='record_cut=""'"${NL}          "'notre=$(jq -r '"'"'select(.failed != null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u) || record_cut="; the re-attestation record could not be read whole (jq failed on a line of it, as a re-attestation killed while writing leaves one cut off; the step'"'"'s log names the line), so digests may be missing here"'"${NL}          "'notre_line=""'"${NL}          "'[ -z "$notre" ] || notre_line="; $(grep -c . <<<"$notre") digest(s) not re-attested today: $(paste -sd, <<<"$notre") (Req 6.63)"'"${NL}          "'echo "- catalogue status: ${{ steps.status_publish.outputs.url }}${notre_line}${record_cut}"'
RECORD_GUARD="$RECORD_GUARD_GOOD"    # the status step's refusal on a missing or empty record
STATUS_BUILD="$STATUS_BUILD_GOOD"    # the status step's call of rescan-status
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"  # the summary step's lines naming the digests not re-attested today
# The removed list handed to the status build (Req 6.68; R6; PR G, item
# 42). Step status writes the repositories of catalogue-policy.yaml's
# removed list that no current definition publishes to, with exactly the
# line REMOVED_WRITE_GOOD (removed_unpublished of scripts/definition-lib.sh),
# after its guard and before its call of cmd/rescan-status, and the call
# hands that file on with --removed "$OUT/status/removed.txt" (in
# STATUS_BUILD_GOOD above). reads_wf writes both by default, so every good
# workflow of this file carries them; case 80 overrides REMOVED_WRITE or
# STATUS_BUILD for one variant each and restores it.
REMOVED_WRITE_GOOD='removed_unpublished . > "$OUT/status/removed.txt"'
REMOVED_WRITE="$REMOVED_WRITE_GOOD"  # the status step's line writing the removed list, between its guard and its call of rescan-status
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
# The issue lifecycle's re-attestation record (Req 6.52 to 6.54; R6; track
# per-digest-lifecycle, FR-2 to FR-4). As in the real rescan.yml, the
# decision step (id lifecycle) runs after the re-attestation and hands
# cmd/rescan-lifecycle the record with --reattest-record; the command reads
# it itself (inputs.LoadReattestRecord refuses a line cut off, by file and
# line) and refuses to run without it, so the apply step reads no record
# and runs only when the decision step succeeded. reads_wf writes the
# argument by default; case 65 empties it for one variant and restores it.
LIFECYCLE_RECORD_GOOD='--reattest-record "$OUT/reattest.jsonl"'
LIFECYCLE_RECORD="$LIFECYCLE_RECORD_GOOD"  # the lifecycle step's argument handing rescan-lifecycle the record
# The decision step's command before its arguments (Req 6.54; R6; slice
# 1.5e-L1b). reads_wf writes it by default; case 65b replaces it for one
# variant and restores it.
LIFECYCLE_CALL_GOOD='go -C triage/rescan run ./cmd/rescan-lifecycle'
LIFECYCLE_CALL="$LIFECYCLE_CALL_GOOD"  # the lifecycle step's command, the arguments follow it
# Where the decision step sits (Req 6.54; R6; slice 1.5e-L2): after step
# lifecycle_earlier, so after step reattest, as in the real rescan.yml.
# reads_wf writes it there by default; case 65c moves it before step
# reattest for one variant and restores it.
LIFECYCLE_PLACE=after-reattest   # after-reattest | before-reattest: where the lifecycle step's block sits
# The list of every cve issue the decision reads (Req 6.54; R6; track
# per-digest-lifecycle, FR-3, slice 1.5e-L4): as in the real rescan.yml,
# step lifecycle_evidence, after step scan and before step issues_map, lists
# them with gh issue list into "$OUT/lifecycle/issues.json", and its --json
# fields ask for createdAt, each issue's filing time. reads_wf writes it by
# default; case 65d drops createdAt for one variant and restores it.
LIFECYCLE_ISSUES_GOOD='gh issue list --state all --label cve --limit 2000 --json number,state,body,labels,createdAt > "$OUT/lifecycle/issues.json"'
LIFECYCLE_ISSUES="$LIFECYCLE_ISSUES_GOOD"  # the lifecycle_evidence step's line listing every cve issue, open and closed
# The control check before the decision (Req 6.78; R13; task 26.7). As in the
# real rescan.yml, step lifecycle_control, after step lifecycle_earlier and
# before step lifecycle, runs cmd/rescan-lifecycle with --control-plan, which
# writes into the control directory the documents to ask about, and then
# scripts/control-check.sh, which asks them; step lifecycle reads the answers
# from the same directory and runs also after a red check, to hold what got no
# answer. reads_wf writes all of it by default; case 104 overrides one
# variable for one variant each and restores it.
CONTROL_DIR_GOOD='--control-dir "$OUT/lifecycle/control"'
CONTROL_PLAN_GOOD='--control-plan'
CONTROL_CHECK_GOOD='scripts/control-check.sh . "$OUT/lifecycle/control" triage/control-pairs.cdx.json'
LIFECYCLE_IF_GOOD="always() && steps.lifecycle_evidence.outcome == 'success'"
CONTROL_DIR="$CONTROL_DIR_GOOD"      # step lifecycle's argument naming the folder of the answers
CONTROL_PLAN="$CONTROL_PLAN_GOOD"    # the asking call's argument that writes the documents
CONTROL_CHECK="$CONTROL_CHECK_GOOD"  # step lifecycle_control's line calling the script
CONTROL_ORDER=plan-first             # plan-first | check-first: the two calls of step lifecycle_control
CONTROL_PLACE=before-lifecycle       # before-earlier | before-lifecycle | after-lifecycle | removed: where step lifecycle_control sits
LIFECYCLE_IF="$LIFECYCLE_IF_GOOD"    # step lifecycle's if:
# The step that files the new cve issues (Req 6.76; R12): as in the real
# rescan.yml, step file_issues, after step report, reads the aperture and
# calls scripts/file-cve-issues.sh, keeping its exit code in rc, hands its two
# counts to GITHUB_OUTPUT and ends with exit "$rc". reads_wf writes it by
# default; case 103 overrides one variable for one variant each and restores it.
FILE_APERTURE_GOOD='aperture=$(scripts/triage-policy.sh . aperture)'
FILE_CALL_GOOD='scripts/file-cve-issues.sh "$OUT/issues.json" "$aperture" > "${RUNNER_TEMP}/file-cve-issues.txt" || rc=$?'
FILE_EXIT_GOOD='exit "$rc"'
FILE_APERTURE="$FILE_APERTURE_GOOD"  # the file_issues step's line reading the aperture
FILE_CALL="$FILE_CALL_GOOD"          # the file_issues step's call of the script
FILE_EXIT="$FILE_EXIT_GOOD"          # the file_issues step's last line
FILE_MORE=()                         # more lines of that step before the call; none in the good workflow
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
  local decide=('      - name: issue lifecycle, decided on evidence' '        id: lifecycle' "        if: $LIFECYCLE_IF" \
                '        env:' "          $STORE_ENV" \
                '        run: |' '          set -euo pipefail' '          seen=()' "          $SEEN_GUARD" \
                "          $LIFECYCLE_CALL $LIFECYCLE_RECORD"' --earlier "$OUT/lifecycle/earlier" --out "$OUT/lifecycle/actions.json"'" $EVIDENCE_DIR $CONTROL_DIR $SEEN_ARGS $SEEN_OUT")
  local asks=("          $LIFECYCLE_CALL_GOOD \\" "            $LIFECYCLE_RECORD_GOOD"' --earlier "$OUT/lifecycle/earlier" \' "            $CONTROL_DIR_GOOD $CONTROL_PLAN")
  local control=('      - name: issue lifecycle, the scanner asked about the versions a close rests on (Req 6.78)' '        id: lifecycle_control' \
                 "        if: $LIFECYCLE_IF_GOOD" '        run: |' '          set -euo pipefail')
  case "$CONTROL_ORDER" in
    plan-first)  control+=("${asks[@]}" "          $CONTROL_CHECK") ;;
    check-first) control+=("          $CONTROL_CHECK" "${asks[@]}") ;;
  esac
  local control_early=() control_before=() control_after=()
  case "$CONTROL_PLACE" in
    before-earlier)   control_early=("${control[@]}") ;;
    before-lifecycle) control_before=("${control[@]}") ;;
    after-lifecycle)  control_after=("${control[@]}") ;;
    removed)          ;;
  esac
  local decide_before=() decide_after=()
  case "$LIFECYCLE_PLACE" in
    after-reattest)  decide_after=("${decide[@]}") ;;
    before-reattest) decide_before=("${decide[@]}") ;;
  esac
  wf '      - name: scan' '        id: scan' '        run: |' '          set -uo pipefail' \
     "          $UNSCANNED_TRUNCATE" "          $DEFINITION_READ" "          $VEX_COMPILE" '          failed=$((failed + 1))' "          $UNSCANNED_APPEND" "          $IMAGE_SCAN" \
     '      - name: issue lifecycle, the evidence' '        id: lifecycle_evidence' "        if: always() && steps.scan.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' '          mkdir -p "$OUT/lifecycle"' "          $LIFECYCLE_ISSUES" \
     '      - name: open cve issues' '        id: issues_map' "        if: always() && steps.scan.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' "          $1" \
     '      - name: the status branch fetched' '        id: status_store' '        if: always()' \
     '        run: |' "          $STORE_SET" '          mkdir -p "$OUT/status"' "          $BRANCH_READ" "          $STORE_FETCH" '          {' "            $STORE_OUT" "          $STORE_OUT_CLOSE" \
     "${decide_before[@]}" \
     '      - name: re-attest' '        id: reattest' "        if: $3" '        run: scripts/reattest.sh' \
     "${control_early[@]}" \
     '      - name: issue lifecycle, the earlier attested reports' '        id: lifecycle_earlier' "        if: always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')" \
     '        run: |' '          set -euo pipefail' '          scripts/read-earlier-reports.sh . "$OUT/enumeration.tsv" "$OUT/reattest.jsonl" "$OUT/lifecycle/earlier"' \
     "${UPLOAD_EARLY[@]}" "${control_before[@]}" "${decide_after[@]}" "${control_after[@]}" "${UPLOAD[@]}" \
     "${RESCAN_APPLY[@]}" \
     '      - name: enrich' '        id: enrich' "        if: always() && steps.scan.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' '          rc=0' "          $ENRICH_LOOKUP" \
     '      - name: dedup' '        id: dedup' "        if: always() && steps.enrich.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' "          $2" \
     '      - name: fill in the EPSS and KEV cells of open cve issues' '        id: refresh' "        if: always() && steps.dedup.outcome == 'success'" \
     '        run: |' '          set -euo pipefail' "          $REFRESH_READ" '          mv "$RUNNER_TEMP/open-bodies.json" "$OUT/open-bodies.json"' "          $REFRESH_EPSS" \
     '      - name: build issue set' '        id: report' "        if: $4" '        run: true' \
     '      - name: file new-CVE issues' '        id: file_issues' "        if: always() && steps.report.outcome == 'success' && steps.report.outputs.count != '0'" \
     '        env:' '          GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}' \
     '        run: |' '          set -euo pipefail' "          $FILE_APERTURE" '          rc=0' "${FILE_MORE[@]}" "          $FILE_CALL" \
     '          cat "${RUNNER_TEMP}/file-cve-issues.txt" >> "$GITHUB_OUTPUT"' "          $FILE_EXIT" \
     '      - name: previous status issue' '        id: status_previous' "        if: always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')" \
     '        env:' "          $STORE_ENV" \
     '        run: |' "          $STATUS_SET" '          mkdir -p "$OUT/status"' "          $STATUS_READ" "          $STATUS_ANSWER" \
     "          $STORE_KNOWN" "          $STATUS_HANDOFF" '            echo "store=${STORE}"' '          } >> "$GITHUB_OUTPUT"' \
     '      - name: catalogue status' '        id: status' "        if: $STATUS_IF" \
     '        run: |' '          set -euo pipefail' "          $RECORD_GUARD" "          $REMOVED_WRITE" \
     "          $CARRY_IF" "            $CARRY_MKDIR" "            $CARRY_CP" '          fi' "          $STATUS_BUILD" \
     '      - name: catalogue status, published' '        id: status_publish' "        if: $PUBLISH_IF" \
     '        run: |' '          set -euo pipefail' "          $STATUS_PUBLISH" \
     '      - name: authenticity signals' '        id: authenticity' '        if: always()' \
     '        run: |' '          set -uo pipefail' "          $AUTH_CALL" "          $AUTH_LAPSED" "          $AUTH_UNEVAL" '          exit "$rc"' \
     '      - name: summary' '        id: summary' '        if: always()' \
     '        run: |' '          set -euo pipefail' "          $SUMMARY_OPEN" "          $SUMMARY_COMPAT" "          $SUMMARY_STATUS" "          $SUMMARY_CLOSE" \
     "${tail[@]}"
  # before status-data, so that a step a case appends to the file lands in status-data
  [ "$APPLY_JOB" = removed ] || printf '%s\n' '  lifecycle-apply:' "$APPLY_NEEDS" "    if: $APPLY_IF" '    runs-on: ubuntu-latest' "$APPLY_PERMISSIONS" '    steps:' '      - uses: actions/checkout@v0' \
    "${DOWNLOAD[@]}" \
    '      - name: issue lifecycle, applied' '        id: lifecycle_apply' '        env:' '          GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}' "          $APPLY_COMMIT" \
    '        run: |' '          set -euo pipefail' "          $APPLY_RC" "          $APPLY_CALL" '          cat "${RUNNER_TEMP}/lifecycle-counts.txt" >> "$GITHUB_OUTPUT"' "          $APPLY_EXIT" \
    "${APPLY_MORE[@]}" >> "$SB/rescan.yml"
  [ "$DATA_JOB" = present ] || return 0
  printf '%s\n' '  status-data:' "$DATA_NEEDS" "    if: $DATA_IF" '    runs-on: ubuntu-latest' "$DATA_OUTPUTS" "$DATA_PERMISSIONS" "$DATA_ENVIRONMENT" '    steps:' "$DATA_CHECKOUT" \
    '      - name: the status data of the rescan job' '        uses: actions/download-artifact@v0' '        with:' '          name: status-data' '          path: status-data' \
    '      - name: catalogue status, committed to the status branch' "        id: $DATA_COMMIT_ID" '        env:' '          MESSAGE: status of the day' \
    '        run: |' '          set -euo pipefail' "          $DATA_BRANCH_READ" '          {' "            $DATA_COMMIT" '          } > "${RUNNER_TEMP}/status-commit.txt"' "          $COMMIT_LINE" >> "$SB/rescan.yml"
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
#     case 20 set OUT and hand over no env: name (each is unset), so their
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
#     set to a folder that holds bash, python3, grep, sort and paste
#     alone. All are links but python3, which is a small script that starts
#     the python3 of this test's PATH by its full path: Python finds the
#     packages of a virtual environment by the path it is started with, so
#     a link in another folder would lose the pinned PyYAML that
#     scripts/setup-tools.sh installs (Req 7.43). The lint itself needs
#     bash and python3 (the shebang reaches env by its full path, and
#     dirname runs only when no workflow is given), and the runs of step
#     summary call grep, sort and paste beside jq, so jq is the one tool
#     missing there (with jq linked too, the lint passes the real workflow
#     in that folder). Example: a developer's
#     machine without jq; the lint tells them to fix a summary step that is
#     fine, and they go looking in a block that needs no change. When a
#     tool to link is not found on this test's PATH, when jq is still found
#     on the folder's PATH or when python3 cannot import yaml there, the
#     case fails with its own message and the lint is not run, so it never
#     passes or fails for another reason
JQLESS_TOOLS="bash python3 grep sort paste"
JQLESS=$(mktemp -d)
for t in $JQLESS_TOOLS; do
  src=$(type -P "$t") || continue
  if [ "$t" = python3 ]; then
    printf '#!/usr/bin/env bash\nexec %q "$@"\n' "$src" > "$JQLESS/$t" && chmod +x "$JQLESS/$t"
  else
    ln -s "$src" "$JQLESS/$t"
  fi
done
name="R6 (F71): run without jq on PATH (a folder with $JQLESS_TOOLS alone), the lint exits 1 with an '::error::lint-rescan-reads:' line naming jq and PATH, and judges no step (no step 'summary' blamed)"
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

# 33: a comment line is not the call of cmd/rescan-status (F71, Req 6.63;
#     R6; PR E, slice 29, the mutant run; a follow-up of cases 20 and 29).
#     The runs of case 20 take the status step's lines through the last
#     line that tests the record before the call of cmd/rescan-status, and
#     a comment line is neither that test nor that call. The shape this
#     passes is the good guard with a comment line above it that names the
#     tool ('# the record is tested here, before go run ./cmd/rescan-status
#     reads it'). A lint that took the comment for the call would look for
#     the test above the comment only, find none and refuse a good step.
#     Example: a comment that explains the guard, as the real rescan.yml has
#     above its guard, names the tool the guard protects. It passes
RECORD_GUARD="# the record is tested here, before go run ./cmd/rescan-status reads it${NL}${IND}$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a comment line above the guard that names cmd/rescan-status is not the call: exit 0" 0 "$rc" "$out"

# 34: a guard continued onto the next line with a backslash is run whole
#     (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up of
#     case 29). The runs take the guard line together with the lines its
#     trailing backslash continues onto. The shape this passes is the good
#     guard split after its '||': '[ -s "$OUT/reattest.jsonl" ] || \' on
#     one line and the group '{ echo "::error::..."; exit 1; }' on the
#     next. Cut after the first line, the backslash would join the runs'
#     closing echo to the test ('[ -s ... ] || echo <marker>'), so the run
#     without a record would exit 0 and a good step would be refused.
#     Example: a long guard wrapped to keep the line short, as the build
#     call below it is. It passes
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] || \'"${NL}${CONT}"'{ echo "::error::catalogue status: ${OUT}/reattest.jsonl is missing or empty (the re-attestation step reports why); no status published today (Req 6.63)"; exit 1; }'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose group is continued onto the next line with a backslash passes" 0 "$rc" "$out"

# 35: only a line that tests the record is the guard (F71, Req 6.63; R6;
#     PR E, slice 29, the mutant run; a follow-up of case 29). The runs end
#     at the last line before the call that holds the test
#     '[ -s "$OUT/reattest.jsonl" ]' as a command; a comment line that
#     quotes the test, or a line that names reattest.jsonl without testing
#     it, is not such a line, and what follows the guard is not run. The
#     shape this passes is the good guard followed by the page's input
#     check of the real rescan.yml ('[ -s "$OUT/verify-catalogue.json" ] ||
#     { ...; exit 1; }', an input the runs do not make up), then a comment
#     line quoting the test and then a line printing the record's line
#     count ('echo "re-attestation record: $(grep -c . "$OUT/reattest.jsonl")
#     line(s)"'). A lint that took either of the last two lines for the
#     guard would run the page's check too, which fails in the runs, and
#     refuse a good step. Example: the real step, with a note and a count
#     of the record put in after its page checks. It passes
RECORD_GUARD="$RECORD_GUARD_GOOD${NL}${IND}"'[ -s "$OUT/verify-catalogue.json" ] || { echo "::error::catalogue page: ${OUT}/verify-catalogue.json is missing (the invariants step reports why); no page rendered today (Req 6.61)"; exit 1; }'"${NL}${IND}"'# the record was tested above ([ -s "$OUT/reattest.jsonl" ]); the build reads it'"${NL}${IND}"'echo "re-attestation record: $(grep -c . "$OUT/reattest.jsonl") line(s)"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a comment quoting the record's test and a line naming reattest.jsonl after the guard are not the guard (the page's check between them is not run): exit 0" 0 "$rc" "$out"

# 36: a test of the record after the call of cmd/rescan-status is not part
#     of the guard (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a
#     follow-up of case 29). The guard is looked for above the call only:
#     what comes after the build does not decide whether the build runs.
#     The shape this passes is the good step with a line after the build,
#     '[ -s "$OUT/reattest.jsonl" ] && echo "status built from ..."'. A lint
#     that looked for the test below the call too would run the build in
#     its temporary folder, where it fails, and refuse a good step.
#     Example: a line after the build that reports how many record lines
#     the status was built from. It passes
STATUS_BUILD="$STATUS_BUILD_GOOD${NL}${IND}"'[ -s "$OUT/reattest.jsonl" ] && echo "status built from $(grep -c . "$OUT/reattest.jsonl") record line(s)"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a test of the record after the call of cmd/rescan-status is not run with the guard: exit 0" 0 "$rc" "$out"

# real_guard_edit writes $SB/rescan.yml, a copy of the real rescan.yml with
# step status's one guard line ('[ -s "$OUT/reattest.jsonl" ] || {' naming
# 'catalogue status') edited: 'prefix TEXT' puts the text in front of it,
# 'above LINE...' puts the lines above it at its indent. It prints how many
# lines of the copy differ from the real file, so a case can check that its
# edit was made, as case 22 does (cases 37 to 39)
real_guard_edit() {
  cp "$REAL" "$SB/rescan.yml"
  python3 - "$SB/rescan.yml" "$@" <<'PY'
import sys
path, how, texts = sys.argv[1], sys.argv[2], sys.argv[3:]
out = []
for l in open(path).read().split("\n"):
    body = l.lstrip()
    if body.startswith('[ -s "$OUT/reattest.jsonl" ] || {') and "catalogue status" in body:
        if how == "prefix":
            l = l[:len(l) - len(body)] + texts[0] + body
        else:
            out.extend(l[:len(l) - len(body)] + t for t in texts)
    out.append(l)
open(path, "w").write("\n".join(out))
PY
  diff "$REAL" "$SB/rescan.yml" | grep -c '^>'
}

# 37: the guard names no name declared under the workflow's env: (F71, Req
#     6.63; R6; PR E, slice 29, the mutant run; a follow-up of case 22).
#     Case 22 holds a name of the step's own env:; the lint looks at the
#     workflow's env: and the job's too. Written as
#     '[[ -v TRIVY_DB_REPOSITORY ]] ||' in front of the guard, the line
#     passes the three runs (the runs hand over no env: name, so the record
#     test decides), yet the workflow declares TRIVY_DB_REPOSITORY under its
#     top-level env:, so on the runner it is set for every step and the
#     record is never tested. Example: if scripts/reattest.sh exits 2
#     (unusable inputs) and writes no line, the step goes on to
#     rescan-status and no '::error::' line names the missing record. The
#     variant is the real rescan.yml with that text put in front of its one
#     guard line; an edit that does not change exactly one line fails this
#     case with its own message. It fails naming step 'status',
#     TRIVY_DB_REPOSITORY and the rule, "(F71, Req 6.63, R6)"
fresh; changed=$(real_guard_edit prefix '[[ -v TRIVY_DB_REPOSITORY ]] || ')
if [ "$changed" -ne 1 ]; then
  fail "R6 (F71): the variant of case 37 is the real rescan.yml with '[[ -v TRIVY_DB_REPOSITORY ]] || ' in front of step status's guard line" \
    "the edit changed $changed line(s) of the copy, wanted exactly 1: the guard line of step status was not found as written, or found more than once; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): a guard skipped whenever a name of the workflow's env: is set ('[[ -v TRIVY_DB_REPOSITORY ]] ||') fails naming status and TRIVY_DB_REPOSITORY" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "TRIVY_DB_REPOSITORY" "(F71, Req 6.63, R6)"
fi

# 38: the guard names no name declared under the job's env: (F71, Req
#     6.63; R6; PR E, slice 29, the mutant run; a follow-up of cases 22 and
#     37). Written as '[[ -v DRILL ]] ||' in front of the guard, the line
#     passes the three runs, yet the rescan job declares DRILL under its
#     env: ('none' on a scheduled run), so on the runner it is set on every
#     run and the record is never tested. Example: as in case 37, a day
#     scripts/reattest.sh exits 2 goes on to rescan-status unnamed. The
#     variant is the real rescan.yml edited as in case 37. It fails naming
#     step 'status', DRILL and the rule, "(F71, Req 6.63, R6)"
fresh; changed=$(real_guard_edit prefix '[[ -v DRILL ]] || ')
if [ "$changed" -ne 1 ]; then
  fail "R6 (F71): the variant of case 38 is the real rescan.yml with '[[ -v DRILL ]] || ' in front of step status's guard line" \
    "the edit changed $changed line(s) of the copy, wanted exactly 1: the guard line of step status was not found as written, or found more than once; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): a guard skipped whenever a name of the job's env: is set ('[[ -v DRILL ]] ||') fails naming status and DRILL" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "DRILL" "(F71, Req 6.63, R6)"
fi

# 39: an env: name in a comment line or inside a longer word is not a name
#     the guard reads (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a
#     follow-up of case 22). The lint looks for each env: name as a whole
#     word, on the lines that are not comments. The shape this passes is
#     the real rescan.yml with two lines put above its guard: the comment
#     '# STATUS_MODE (rollover or current) does not change this test' and
#     'echo "checking the NUMBERS of the re-attestation record"', while
#     step status declares STATUS_MODE and NUMBER under its env:. Bash
#     reads neither name there. A lint that counted comment lines, or found
#     NUMBER inside NUMBERS, would refuse a good step. Example: a comment
#     that says why the guard does not ask the month's mode. The variant is
#     edited as in case 37; an edit that does not add exactly two lines
#     fails this case with its own message. It passes
fresh; changed=$(real_guard_edit above '# STATUS_MODE (rollover or current) does not change this test' 'echo "checking the NUMBERS of the re-attestation record"')
if [ "$changed" -ne 2 ]; then
  fail "R6 (F71): the variant of case 39 is the real rescan.yml with two lines put above step status's guard line" \
    "the edit changed $changed line(s) of the copy, wanted exactly 2: the guard line of step status was not found as written, or found more than once; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): STATUS_MODE in a comment line and NUMBERS (NUMBER declared) in an echo above the guard are not names the guard reads: exit 0" 0 "$rc" "$out"
fi

# 40: a name read through an indirection is a name the guard reads (F71,
#     Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up of case
#     21). The lint finds the names read with a '$', '${!NAME}' among them,
#     which reads the variable named by NAME's value. Written as the two
#     lines 'skip=STATUS_MODE' and '[ "${!skip:-}" = rollover ] ||' in
#     front of the good guard, the guard passes the three runs (STATUS_MODE
#     is unset there) and names STATUS_MODE only as a word, yet it skips the
#     record's test whenever STATUS_MODE is rollover, as case 21's does.
#     Example: on the month's first run STATUS_MODE is rollover, and a day
#     scripts/reattest.sh exits 2 goes on to rescan-status unnamed. It
#     fails naming step 'status', the variable skip and the rule,
#     "(F71, Req 6.63, R6)"
RECORD_GUARD='skip=STATUS_MODE'"${NL}${IND}"'[ "${!skip:-}" = rollover ] || '"$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard skipped through an indirection ('skip=STATUS_MODE', then '[ \"\${!skip:-}\" = rollover ] ||') fails naming status and skip" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "the variable(s) skip" "(F71, Req 6.63, R6)"

# 41: '$$' is the shell's process id, not a name (F71, Req 6.63; R6; PR E,
#     slice 29, the mutant run; a follow-up of case 21). The lint takes
#     '$$' whole, so the word right after it is no name. The shape this
#     passes is the line 'mkdir -p "$OUT/status.$$_scratch"' above the good
#     guard: bash reads '$OUT' and '$$', then the letters '_scratch'. A lint
#     that read '$_scratch' as a name would refuse a good step, and one that
#     kept the empty name of '$$' would stop on it. Example: a scratch
#     folder named by the process id, as shell scripts often make. It
#     passes
RECORD_GUARD='mkdir -p "$OUT/status.$$_scratch"'"${NL}${IND}$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): '\$\$' glued to a word above the guard ('mkdir -p \"\$OUT/status.\$\$_scratch\"') reads no name: exit 0" 0 "$rc" "$out"

# 42: the guard reads no HOME (F71, Req 6.63; R6; PR E, slice 29, the
#     mutant run; a follow-up of case 21). The runs set HOME to their
#     temporary folder, which holds no file of the runner's home, so a
#     guard that reads HOME is judged for that folder only; HOME is not
#     among the names the lines may read (OUT and f). Written as
#     '[ -e "$HOME/.status-skip" ] ||' in front of the good guard, the
#     line passes the three runs (no such file there), yet it skips the
#     record's test on any runner where an earlier step left that file.
#     Example: a debugging switch left in, and a day scripts/reattest.sh
#     exits 2 goes on to rescan-status unnamed. It fails naming step
#     'status', the variable HOME and the rule, "(F71, Req 6.63, R6)"
RECORD_GUARD='[ -e "$HOME/.status-skip" ] || '"$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard skipped when a file in HOME is there ('[ -e \"\$HOME/.status-skip\" ] ||') fails naming status and HOME" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "the variable(s) HOME" "(F71, Req 6.63, R6)"

# 43: the run without a record is refused on its own (F71, Req 6.63; R6;
#     PR E, slice 29, the mutant run; a follow-up of case 20). Cases 17 to
#     20 refuse shapes that fail without a record and with an empty one
#     alike. The shape this refuses fails only without a record: the line
#     '[ -e "$OUT/reattest.jsonl" ] || exit 0' above the good guard. With
#     an empty record the guard refuses by name, with a record the step goes
#     on, but without a record the step ends green before rescan-status, so
#     a lint that ran only the empty and the full record passes it.
#     Example: a day scripts/reattest.sh exits 2 (unusable inputs) and
#     writes no record; the status step is green, no status is built and
#     nothing names the missing record. It fails naming step 'status', the
#     run without a re-attestation record and the rule,
#     "(F71, Req 6.63, R6)"
RECORD_GUARD='[ -e "$OUT/reattest.jsonl" ] || exit 0'"${NL}${IND}$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a step that ends green when there is no record ('[ -e \"\$OUT/reattest.jsonl\" ] || exit 0' above the guard) fails naming status and the run without a record" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "without a re-attestation record" "(F71, Req 6.63, R6)"

# 44: the run with an empty record is refused on its own (F71, Req 6.63;
#     R6; PR E, slice 29, the mutant run; a follow-up of cases 17 and 43).
#     The shape this refuses lets an empty record through:
#     '[ -s "$OUT/reattest.jsonl" ] || [ -e "$OUT/reattest.jsonl" ] ||
#     { echo "::error::..."; exit 1; }'. Without a record it refuses by
#     name, with a record it goes on, and with an empty one the '[ -e'
#     succeeds, so the step goes on to rescan-status, which reads every
#     digest as missing. A lint that ran only the missing and the full
#     record, or that wrote no file for an empty one, passes it. Example: a
#     re-attestation that created its record and was stopped before its
#     first line. It fails naming step 'status', the run with an empty
#     re-attestation record and the rule, "(F71, Req 6.63, R6)"
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] || [ -e "$OUT/reattest.jsonl" ] || { echo "::error::catalogue status: ${OUT}/reattest.jsonl is missing (the re-attestation step reports why); no status published today (Req 6.63)"; exit 1; }'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard that lets an empty record through ('[ -s ... ] || [ -e ... ] || { ...; }') fails naming status and the run with an empty record" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "with an empty re-attestation record" "(F71, Req 6.63, R6)"

# 45: the guard's '::error::' starts its line (F71, Req 6.63; R6; PR E,
#     slice 29, the mutant run; a follow-up of case 20). On a runner a
#     line is a workflow command only when it starts with '::error::';
#     anywhere else on the line the words are plain log text, with no
#     annotation on the run. The shape this refuses is the good guard
#     whose echo puts 'status step: ' before '::error::'. It exits 1 on a
#     missing or empty record and its line names reattest.jsonl, so a lint
#     that looked for '::error::' anywhere on a line passes it. Example: a
#     prefix added to every message of the step; the run is red and its
#     summary shows no error that names the record. It fails naming step
#     'status', '::error::' and the rule, "(F71, Req 6.63, R6)"
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] || { echo "status step: ::error::catalogue status: ${OUT}/reattest.jsonl is missing or empty (the re-attestation step reports why); no status published today (Req 6.63)"; exit 1; }'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose '::error::' stands in the middle of its line ('status step: ::error::...') fails naming status and '::error::'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "print no line starting '::error::'" "(F71, Req 6.63, R6)"

# 46: the guard's '::error::' line names reattest.jsonl (F71, Req 6.63; R6;
#     PR E, slice 29, the mutant run; a follow-up of cases 20 and 45). The
#     shape this refuses is the good guard whose message says 'the
#     re-attestation record is missing or empty' without the file's name.
#     It exits 1 and prints an '::error::' line, so a lint that asked for
#     any '::error::' line passes it. Example: on a red day the reader is
#     told a record is missing but not which file to look for in the run's
#     artifacts. It fails naming step 'status', reattest.jsonl and the
#     rule, "(F71, Req 6.63, R6)"
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] || { echo "::error::catalogue status: the re-attestation record is missing or empty (the re-attestation step reports why); no status published today (Req 6.63)"; exit 1; }'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard whose '::error::' line does not name reattest.jsonl fails naming status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "that names reattest.jsonl" "(F71, Req 6.63, R6)"

# 47: a check above the guard that asks for an input the runs do not make
#     up is refused, and the message says where to add it (F71, Req 6.63;
#     R6; PR E, slice 29, the mutant run; a follow-up of case 20). The runs
#     make up the inputs the real step's lines above the guard ask for
#     (GUARD_INPUTS in the lint). The shape this refuses is the real
#     step's page check ('[ -s "$OUT/verify-catalogue.json" ] || { ...;
#     exit 1; }') moved above the good guard: the run with a record stops
#     at it. The lint cannot tell a real new input from a check that never
#     passes, so it refuses and its message names GUARD_INPUTS, the list a
#     new input is added to. Example: a reorder of the step's checks; the
#     developer is told what to change instead of being left to guess why
#     a good-looking guard is refused. It fails naming step 'status',
#     GUARD_INPUTS and the rule, "(F71, Req 6.63, R6)"
RECORD_GUARD='[ -s "$OUT/verify-catalogue.json" ] || { echo "::error::catalogue page: ${OUT}/verify-catalogue.json is missing (the invariants step reports why); no page rendered today (Req 6.61)"; exit 1; }'"${NL}${IND}$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a check above the guard for an input the runs do not make up (verify-catalogue.json) fails naming status and GUARD_INPUTS" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "GUARD_INPUTS" "(F71, Req 6.63, R6)"

# 48: the guard may print its '::error::' line to stderr (F71, Req 6.63;
#     R6; PR E, slice 29, the mutant run; a follow-up of case 20). A runner
#     reads workflow commands from a step's stdout and stderr alike, and
#     the runs read both. The shape this passes is the good guard with its
#     echo sent to stderr ('>&2'). A lint that read stdout only would find
#     no '::error::' line and refuse a good step. Example: a refusal written
#     to stderr, as shell scripts commonly write their errors. It passes
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] || { echo "::error::catalogue status: ${OUT}/reattest.jsonl is missing or empty (the re-attestation step reports why); no status published today (Req 6.63)" >&2; exit 1; }'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard that prints its '::error::' line to stderr passes" 0 "$rc" "$out"

# 49: the made-up inputs are not empty (F71, Req 6.63; R6; PR E, slice 29,
#     the mutant run; a follow-up of case 20). The runs give each of
#     GUARD_INPUTS a line of text, so a check above the guard may test that
#     an input is not empty as well as that it is there. The shape this
#     passes is the good guard with '[ -s "$OUT/kev.json" ] || { echo
#     "::error::..."; exit 1; }' above it. Example: the KEV catalogue's
#     check tightened from '[ -e' to '[ -s', so an empty download is named
#     too. It passes
RECORD_GUARD='[ -s "$OUT/kev.json" ] || { echo "::error::catalogue status: ${OUT}/kev.json is missing or empty (the KEV step reports why); no status published today (Req 6.46)"; exit 1; }'"${NL}${IND}$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a check above the guard that an input is not empty ('[ -s \"\$OUT/kev.json\" ]') passes" 0 "$rc" "$out"

# 50: the record of the run with a record holds a line (F71, Req 6.63; R6;
#     PR E, slice 29, the mutant run; a follow-up of case 20). The runs'
#     record is one line of a re-attestation record, so a guard may test
#     that the record holds a line as well as that it is not empty. The
#     shape this passes is '[ -s "$OUT/reattest.jsonl" ] && grep -q .
#     "$OUT/reattest.jsonl" || { echo "::error::..."; exit 1; }'. A lint
#     whose record were a bare new line would refuse it. Example: a guard
#     that also refuses a record of blank lines. It passes
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] && grep -q . "$OUT/reattest.jsonl" || { echo "::error::catalogue status: ${OUT}/reattest.jsonl is missing, empty or holds no line (the re-attestation step reports why); no status published today (Req 6.63)"; exit 1; }'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a guard that also asks the record for a line ('[ -s ... ] && grep -q . ... || { ...; }') passes" 0 "$rc" "$out"

# 51: a run that does not end is named for the run it is (F71, Req 6.63;
#     R6; PR E, slice 29, the mutant run; a follow-up of case 32). Case 32
#     hangs every run, so it holds that one of them is named as not ending,
#     not which. The shape this refuses hangs only when the record is
#     there: after the good guard, the line '[ -s "$OUT/reattest.jsonl" ] &&
#     sleep 30', a wait that outlasts the timeout, as case 32's does. Run
#     with LINT_RESCAN_READS_TIMEOUT=1, the run with a record is named as
#     not ending within 1 second. Example: a wait for a file that only the
#     runner's re-attestation makes ('until [ -e "$OUT/reattest.done" ];
#     do sleep 5; done' after a test of the record); the lint says the
#     lines hang, not that they exit with no code. It fails naming step
#     'status', 'do not end within 1 second' and the rule,
#     "(F71, Req 6.63, R6)"
RECORD_GUARD="$RECORD_GUARD_GOOD${NL}${IND}"'[ -s "$OUT/reattest.jsonl" ] && sleep 30'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$(LINT_RESCAN_READS_TIMEOUT=1 "$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): lines that hang only when the record is there ('[ -s ... ] && sleep 30' after the guard), with LINT_RESCAN_READS_TIMEOUT=1, fail naming status and 'do not end within 1 second'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "do not end within 1 second" "(F71, Req 6.63, R6)"

# 52: the runs without a record and with an empty one are named as not
#     ending when they hang (F71, Req 6.63; R6; PR E, slice 29, the mutant
#     run; a follow-up of cases 32 and 51). The shape this refuses hangs
#     only when the record is missing or empty: the line
#     '[ -s "$OUT/reattest.jsonl" ] || sleep 30' above the good guard. Run
#     with LINT_RESCAN_READS_TIMEOUT=1, those two runs are named as not
#     ending within 1 second. Example: a wait for the record put above the
#     guard ('until [ -s "$OUT/reattest.jsonl" ]; do sleep 5; done'); on a
#     day scripts/reattest.sh exits 2 the step waits until GitHub stops the
#     job after six hours. It fails naming step 'status', 'do not end
#     within 1 second' and the rule, "(F71, Req 6.63, R6)"
RECORD_GUARD='[ -s "$OUT/reattest.jsonl" ] || sleep 30'"${NL}${IND}$RECORD_GUARD_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
RECORD_GUARD="$RECORD_GUARD_GOOD"
out=$(LINT_RESCAN_READS_TIMEOUT=1 "$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): lines that hang only when the record is missing or empty ('[ -s ... ] || sleep 30' above the guard), with LINT_RESCAN_READS_TIMEOUT=1, fail naming status and 'do not end within 1 second'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "do not end within 1 second" "(F71, Req 6.63, R6)"

# 53: the summary's own env: names are set in its runs (F71, Req 6.63; R6;
#     PR E, slice 29, the mutant run; a follow-up of case 23). Step summary
#     runs under 'set -euo pipefail', so a name it reads must be set. The
#     runs set each name declared under env: of the workflow, of the job
#     and of the step to the word 0, a number, as a count from another
#     step's output is on a runner. The shape this passes is the good
#     summary step with 'SCANNED: ${{ steps.scan.outputs.scanned || 0 }}'
#     under its env: and two lines that read it: '[ "$SCANNED" -ge 0 ]' and
#     'echo "- platform manifests scanned: ${SCANNED}"'. Left unset, the
#     first line would stop the block on 'set -u'; set to an empty word, it
#     would stop it too (an empty word is no number); either way a good
#     summary would be refused. Example: a count handed to the step through
#     env: rather than written into its lines. reads_wf writes no env: on
#     step summary, so the variant is its file with the two env: lines put
#     in below 'id: summary'; an edit that does not add exactly two lines
#     fails this case with its own message. It passes
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD${NL}${IND}"'[ "$SCANNED" -ge 0 ]'"${NL}${IND}"'echo "- platform manifests scanned: ${SCANNED}"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
cp "$SB/rescan.yml" "$SB/good.yml"
python3 - "$SB/rescan.yml" <<'PY'
import sys
path = sys.argv[1]
lines = open(path).read().split("\n")
at = [i for i, l in enumerate(lines) if l == '        id: summary']
if len(at) == 1:
    lines[at[0] + 1:at[0] + 1] = ['        env:', '          SCANNED: ${{ steps.scan.outputs.scanned || 0 }}']
open(path, "w").write("\n".join(lines))
PY
changed=$(diff "$SB/good.yml" "$SB/rescan.yml" | grep -c '^>')
if [ "$changed" -ne 2 ]; then
  fail "R6 (F71): the variant of case 53 is the good workflow with SCANNED under step summary's env:" \
    "the edit added $changed line(s), wanted exactly 2: the line '        id: summary' was not found once as reads_wf writes it; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): a summary that reads a name of its own env: under 'set -u' and uses it as a number passes" 0 "$rc" "$out"
fi

# 54: each '${{ ... }}' expression of the summary is replaced on its own,
#     and by a number (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a
#     follow-up of case 23). GitHub replaces each expression by its value
#     before the step runs; the runs replace each one, the shortest match
#     on its line, by the word 0. The shape this passes is the good summary
#     with two more lines: 'if [ "${{ steps.scan.outputs.failed || 0 }}" !=
#     0 ]; then echo "- failed scans: ${{ steps.scan.outputs.failed }}";
#     fi', two expressions on one line, and 'test ${{
#     steps.scan.outputs.scanned || 0 }} -ge 0', an expression used as a
#     number. Replaced from the first '${{' to the last '}}' of its line,
#     the first line would lose its 'then' and not parse; replaced by an
#     empty word or a word that is no number, the second would stop the
#     block. Either way a good summary would be refused. Example: a one-line
#     'if' that prints a count only when it is not 0. It passes
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD${NL}${IND}"'if [ "${{ steps.scan.outputs.failed || 0 }}" != 0 ]; then echo "- failed scans: ${{ steps.scan.outputs.failed }}"; fi'"${NL}${IND}"'test ${{ steps.scan.outputs.scanned || 0 }} -ge 0'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary with two expressions on one line and an expression used as a number passes" 0 "$rc" "$out"

# 55: on an ordinary day a skipped digest is not named as not re-attested
#     today (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up
#     of case 27). Case 27 refuses a summary that names an unchanged
#     digest; the whole record of the lint's runs holds a skipped line too
#     (a digest scripts/reattest.sh skipped for a missing scan report), and
#     a skipped digest did not fail either. The shape this refuses is the
#     good summary with its read widened from the failed lines to the
#     failed and the skipped ones ('select(.failed != null or .skipped !=
#     null)'). Run with the record of cases 23 and 24 it names valkey beside
#     the cut-off words, and with a whole record that holds no skipped line
#     it claims nothing, so a lint whose ordinary day skips no digest passes
#     it. Example: an ordinary day, cert-manager-controller skipped for a
#     missing report; the summary reads "1 digest(s) not re-attested today:
#     cert-manager-controller@sha256:...", and its reader looks for a
#     failure that did not happen. An edit that does not change
#     SUMMARY_STATUS_GOOD fails this case with its own message. It fails
#     naming step 'summary', cert-manager-controller, 'not re-attested
#     today' and the rule, "(F71, Req 6.63, R6)"
SUMMARY_STATUS="${SUMMARY_STATUS_GOOD/select(.failed != null)/select(.failed != null or .skipped != null)}"
if [ "$SUMMARY_STATUS" = "$SUMMARY_STATUS_GOOD" ]; then
  SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
  fail "R6 (F71): the variant of case 55 is the good summary with its read widened to the skipped lines" \
    "SUMMARY_STATUS_GOOD holds no 'select(.failed != null)', so the edit changed nothing; fix the edit in this case, the lint was not run on it"
else
  fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
  SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): a summary that names the skipped digests too ('select(.failed != null or .skipped != null)') fails, run with a whole record holding a skipped line, naming summary, cert-manager-controller and 'not re-attested today'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "cert-manager-controller" "not re-attested today" "(F71, Req 6.63, R6)"
fi

# 56: the failed digest is named on the line that says 'not re-attested
#     today' (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up
#     of cases 24 and 26). The shape this refuses prints the count on the
#     status line ('- catalogue status: 1 digest(s) not re-attested today,
#     named on the next line') and the names, with the cut-off note, on a
#     line of their own below it ('  - valkey@sha256:64cbb1870ae4; the
#     re-attestation record could not be read whole'). Run with the record
#     of cases 23 and 24 it reaches its end and its file holds the words,
#     the name and the note, so a lint that asks for the name beside the
#     note only, or for the words anywhere in the file, passes it. Example:
#     the reader of the run's summary page reads the status line, which
#     names no digest, and takes the line below it for an entry of its own.
#     It fails naming step 'summary', valkey@sha256:64cbb1870ae4, 'not
#     re-attested today' and the rule, "(F71, Req 6.63, R6)"
SUMMARY_STATUS='record_cut=""'"${NL}${IND}"'notre=$(jq -r '"'"'select(.failed != null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u) || record_cut="; the re-attestation record could not be read whole"'"${NL}${IND}"'if [ -n "$notre" ]; then'"${NL}${PUB_IND}"'echo "- catalogue status: $(grep -c . <<<"$notre") digest(s) not re-attested today, named on the next line (Req 6.63)"'"${NL}${PUB_IND}"'echo "  - $(paste -sd, <<<"$notre")${record_cut}"'"${NL}${IND}"'fi'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary that says 'not re-attested today' on one line and names valkey on the next fails naming summary, valkey@sha256:64cbb1870ae4 and 'not re-attested today'" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "valkey@sha256:64cbb1870ae4" "not re-attested today" "(F71, Req 6.63, R6)"

# 57: the summary reaches its end on the day the record is cut, also after
#     its status line (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a
#     follow-up of case 23). Case 23 refuses a summary that stops before
#     its status line. The shape this refuses stops after it: the good
#     summary followed by a table of the record that jq prints with no
#     answer to a line it cannot parse ('jq -r '"| \(.repository |
#     split("/") | last) | \(.failed // "-") |"' "$OUT/reattest.jsonl"').
#     Run with the record of cases 23 and 24, the status line names valkey
#     with the cut-off note, then jq fails on the cut line and the block
#     stops, so a lint that judged the status line alone passes it.
#     Example: a re-attestation killed while writing; that day's summary
#     shows the status line and loses every section after it. It fails
#     naming step 'summary', 'without reaching its end' and the rule,
#     "(F71, Req 6.63, R6)"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD${NL}${IND}"'jq -r '"'"'"| \(.repository | split("/") | last) | \(.failed // "-") |"'"'"' "$OUT/reattest.jsonl"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary that prints its status line and then stops on the cut line (a table read by jq with no fallback) fails naming summary" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "without reaching its end" "(F71, Req 6.63, R6)"

# 58: the summary reaches its end on an ordinary day (F71, Req 6.63; R6;
#     PR E, slice 29, the mutant run; a follow-up of case 25). Case 25
#     refuses a summary that claims a failed digest or a cut record on an
#     ordinary day; the run with the whole record also requires that the
#     block reaches its end. The shape this refuses counts the failed
#     digests on a line of its own, 'count=$(grep -c . <<<"$notre")', then
#     prints the good status line with that count. grep exits 1 when it
#     counts 0, so under 'set -euo pipefail' the block stops there on every
#     day no digest failed, before it writes any claim, so a lint that
#     looked for claims only passes it. Example: an ordinary day; the
#     summary page holds the lines above the status line and nothing after
#     it. It fails naming step 'summary', 'ordinary day' and the rule,
#     "(F71, Req 6.63, R6)"
SUMMARY_STATUS='record_cut=""'"${NL}${IND}"'notre=$(jq -r '"'"'select(.failed != null) | "\(.repository | split("/") | last)@\(.digest[0:19])"'"'"' "$OUT/reattest.jsonl" | sort -u) || record_cut="; the re-attestation record could not be read whole"'"${NL}${IND}"'count=$(grep -c . <<<"$notre")'"${NL}${IND}"'notre_line=""'"${NL}${IND}"'[ -z "$notre" ] || notre_line="; ${count} digest(s) not re-attested today: $(paste -sd, <<<"$notre") (Req 6.63)"'"${NL}${IND}"'echo "- catalogue status: ${{ steps.status_publish.outputs.url }}${notre_line}${record_cut}"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a summary that stops on an ordinary day ('count=\$(grep -c . <<<\"\$notre\")' exits 1 when it counts 0) fails naming summary and the ordinary day" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'summary'" "ordinary day" "(F71, Req 6.63, R6)"

# 59: what the summary prints to the step log is not judged as its page
#     (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up of
#     case 28). The lint judges the words the block writes into
#     GITHUB_STEP_SUMMARY; stdout goes to the step log, which is not the
#     summary page. The shape this passes is the good summary followed,
#     after its group, by a line to stdout: 'echo "summary written; the
#     digests not re-attested today, if any, are named on the summary
#     page"'. On an ordinary day the log holds those words while the page
#     claims nothing; a lint that read stdout with the file would refuse a
#     good step. Example: a note in the step log that tells its reader where
#     to look. It passes
SUMMARY_CLOSE="$SUMMARY_CLOSE_GOOD${NL}${IND}"'echo "summary written; the digests not re-attested today, if any, are named on the summary page"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_CLOSE="$SUMMARY_CLOSE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a line to the step log saying 'not re-attested today' on an ordinary day is not a claim of the summary page: exit 0" 0 "$rc" "$out"

# 60: a comment line of another step that names cmd/rescan-status is not a
#     call (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up
#     of case 30). Case 30 refuses a second step that calls the tool; the
#     lint looks at the steps' commands, comment lines left out. The shape
#     this passes is the good workflow with the comment line '# the status
#     itself is built by go run ./cmd/rescan-status in step status' above
#     the status line of step summary. A lint that read the comment as a
#     call would refuse a good workflow. Example: a summary that says in a
#     comment where the status it reports comes from. It passes
SUMMARY_STATUS="# the status itself is built by go run ./cmd/rescan-status in step status${NL}${IND}$SUMMARY_STATUS_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
SUMMARY_STATUS="$SUMMARY_STATUS_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (F71): a comment line of step summary that names cmd/rescan-status is not a call: exit 0" 0 "$rc" "$out"

# 61: cmd/rescan-status is called by step status alone, in any job (F71,
#     Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up of case
#     30). Case 30 puts the second build in the job that holds step status.
#     The shape this refuses puts it in a job of its own: the good workflow
#     with one more job, preview, whose one step (id status_preview) runs
#     'go -C triage/rescan run ./cmd/rescan-status --enumeration
#     "$OUT/enumeration.tsv" --out-body "$OUT/status/preview.md"', with no
#     guard and no record. A lint that looked at the job of step status
#     only passes it. Example: a preview job added later, which on a day
#     scripts/reattest.sh exits 2 builds a status from guesses, as the
#     preview step of case 30 does. The variant is the file reads_wf writes
#     with that job put at its end; when the file then does not hold exactly
#     the jobs rescan, lifecycle-apply, status-data and preview, this case fails with its own message. It
#     fails naming step 'status_preview' of job 'preview', cmd/rescan-status
#     and the rule, "(F71, Req 6.63, R6)"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
printf '%s\n' '  preview:' '    runs-on: ubuntu-latest' '    steps:' '      - name: catalogue status, preview' '        id: status_preview' '        run: |' '          set -euo pipefail' \
  '          go -C triage/rescan run ./cmd/rescan-status --enumeration "$OUT/enumeration.tsv" --out-body "$OUT/status/preview.md"' >> "$SB/rescan.yml"
jobs=$(python3 -c 'import sys, yaml; print(" ".join(yaml.safe_load(open(sys.argv[1]))["jobs"]))' "$SB/rescan.yml" 2>&1)
if [ "$jobs" != "rescan lifecycle-apply status-data preview" ]; then
  fail "R6 (F71): the variant of case 61 is the good workflow with one more job, preview, that calls cmd/rescan-status" \
    "the file holds the job(s) '$jobs', wanted 'rescan lifecycle-apply status-data preview': the appended job did not land as a job of its own; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (F71): a step of another job calling cmd/rescan-status (status_preview in job preview, no guard and no --reattest-record) fails naming that step, its job and cmd/rescan-status" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status_preview' of job 'preview'" "cmd/rescan-status" "(F71, Req 6.63, R6)"
fi

# 62: a LINT_RESCAN_READS_TIMEOUT of 0 is a usage error, exit 2 (F71, Req
#     6.63; R6; PR E, slice 29, the mutant run; a follow-up of case 32).
#     The timeout is a whole number of seconds of at least 1; anything else
#     is refused with exit 2 before the workflow is judged, so it is never
#     taken for a workflow refused (exit 1). With 0 every run would end at
#     once and be named as not ending, and the lint would blame the
#     workflow for the caller's setting. Example: a test that sets the
#     variable to 0 meaning "no timeout". It fails with exit 2 and an
#     '::error::lint-rescan-reads:' line naming LINT_RESCAN_READS_TIMEOUT
#     and '0'
out=$(LINT_RESCAN_READS_TIMEOUT=0 "$LINT" "$REAL" 2>&1); rc=$?
expect "R6 (F71): LINT_RESCAN_READS_TIMEOUT=0 is refused before the workflow is judged, exit 2" 2 "$rc" "$out" "::error::lint-rescan-reads: LINT_RESCAN_READS_TIMEOUT is '0'"

# 63: a LINT_RESCAN_READS_TIMEOUT that is not a whole number is a usage
#     error, exit 2 (F71, Req 6.63; R6; PR E, slice 29, the mutant run; a
#     follow-up of case 62). The shape this refuses is 1.5: a lint that
#     read it as a whole number without checking it first would stop with a
#     Python error, exit 1, which reads as a workflow refused. Example: a
#     test that asks for a timeout of one and a half seconds. It fails with
#     exit 2 and an '::error::lint-rescan-reads:' line naming
#     LINT_RESCAN_READS_TIMEOUT and '1.5'
out=$(LINT_RESCAN_READS_TIMEOUT=1.5 "$LINT" "$REAL" 2>&1); rc=$?
expect "R6 (F71): LINT_RESCAN_READS_TIMEOUT=1.5 is refused before the workflow is judged, exit 2" 2 "$rc" "$out" "::error::lint-rescan-reads: LINT_RESCAN_READS_TIMEOUT is '1.5'"

# 64: an empty LINT_RESCAN_READS_TIMEOUT is read as unset, 20 seconds (F71,
#     Req 6.63; R6; PR E, slice 29, the mutant run; a follow-up of case
#     62). A caller that clears the variable ('LINT_RESCAN_READS_TIMEOUT=')
#     gets the default, not a usage error. Example: a CI step that hands the
#     variable on from an input left empty. The real rescan.yml passes
out=$(LINT_RESCAN_READS_TIMEOUT= "$LINT" "$REAL" 2>&1); rc=$?
expect "R6 (F71): an empty LINT_RESCAN_READS_TIMEOUT is read as unset: the real rescan.yml passes" 0 "$rc" "$out"

# Cases 66 to 79 are retired, with what case 65 held before (Req 6.54; R6;
# PR F, item 34 and its review; track per-digest-lifecycle, slice
# 1.5e-L1). All fifteen held step lifecycle_apply's jq read of the
# re-attestation record (run with a cut-off record and a whole one, no gh
# and no variable but OUT above it, its '::error::issue lifecycle:' line).
# That read is gone: cmd/rescan-lifecycle reads the record itself, through
# inputs.LoadReattestRecord, which refuses a line cut off by file and line
# (Go test TestLoadReattestRecord_RefusesALineCutOff), and the command
# refuses to run without the record and writes no action then (Go test
# TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports). What this lint
# still holds is that the command is handed the record (case 65).

# 65: the issue lifecycle's decision is handed the re-attestation record
#     (Req 6.54; R6; track per-digest-lifecycle, FR-2 to FR-4). Step
#     lifecycle runs cmd/rescan-lifecycle after the re-attestation, and the
#     command reads the record itself, so its call carries --reattest-record
#     "$OUT/reattest.jsonl", the file step reattest writes. The shape this
#     refuses is the decision's command without that argument
#     (LIFECYCLE_RECORD emptied). Example: an edit that rewraps the call
#     and drops the argument; the command then refuses to run every day, so
#     no close or reopen is ever decided, and the lint names it before a run
#     does. It fails naming step 'lifecycle', --reattest-record and the
#     requirement, "(Req 6.54"
LIFECYCLE_RECORD=''
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
LIFECYCLE_RECORD="$LIFECYCLE_RECORD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (Req 6.54): the lifecycle decision calling rescan-lifecycle without --reattest-record fails naming lifecycle and the argument" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'lifecycle'" "--reattest-record" "(Req 6.54"

# 65b: step lifecycle calls cmd/rescan-lifecycle (Req 6.54; R6; track
#     per-digest-lifecycle, slice 1.5e-L1b; a follow-up of case 65). Case
#     65 holds the argument of every command that calls the tool; a step
#     that calls it nowhere has no such command, so that check alone passes
#     it with nothing to check. The shape this refuses is the decision's
#     command replaced by 'true' (LIFECYCLE_CALL), its arguments kept,
#     --reattest-record among them. Example: an edit that stubs the call
#     out while debugging and is merged that way; the step then succeeds
#     every day and no close or reopen is ever decided. It fails naming
#     step 'lifecycle', cmd/rescan-lifecycle and the requirement,
#     "(Req 6.54"
LIFECYCLE_CALL='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
LIFECYCLE_CALL="$LIFECYCLE_CALL_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (Req 6.54): a step lifecycle that calls rescan-lifecycle nowhere (its command replaced by true) fails naming lifecycle and the tool" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'lifecycle'" "cmd/rescan-lifecycle" "(Req 6.54"

# 65c: step lifecycle runs after step reattest (Req 6.54; R6; track
#     per-digest-lifecycle, slice 1.5e-L2; a follow-up of cases 65 and
#     65b). The decision reads the record the day's re-attestation writes,
#     and the earlier reports read after it; cases 65 and 65b hold the call
#     and its argument, not where the step sits. The shape this refuses is
#     the decision step's whole block (name, id, if, run lines) placed
#     before step reattest (LIFECYCLE_PLACE), its call and argument kept.
#     Example: an edit that moves the lifecycle steps up beside step
#     issues_map; the decision then reads the record left from the day
#     before (or none, and the command refuses), so a close or a hold of the
#     day rests on yesterday's attestation outcome. It fails naming step
#     'lifecycle', step 'reattest' and the requirement, "(Req 6.54"
LIFECYCLE_PLACE=before-reattest
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
LIFECYCLE_PLACE=after-reattest
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (Req 6.54): a step lifecycle placed before step reattest fails naming lifecycle and reattest" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'lifecycle'" "step 'reattest'" "(Req 6.54"

# 65d: the issue list the decision reads asks for each issue's filing time
#     (Req 6.54; R6; track per-digest-lifecycle, FR-3, slice 1.5e-L4; a
#     follow-up of cases 65 to 65c). cmd/rescan-lifecycle counts a scan
#     report attested before the day only when its vulnerability database
#     was updated on or after the day the issue was filed, and an issue
#     whose filing time is unknown gets no earlier report at all (fail
#     closed; Go tests TestLifecycle_EarlierReportWithAnOlderDatabaseKeeps,
#     TestLifecycle_EarlierReportNeedsTheIssuesFilingTime). The filing time
#     is gh's createdAt, which rescan.ParseIssuesJSON reads only when the
#     list of step lifecycle_evidence asks for it. The shape this refuses is
#     that list's --json fields without createdAt (LIFECYCLE_ISSUES), as the
#     real step stood before this slice. Example: #22 (CVE-2026-27145 on
#     stdlib in cert-manager), on a day cert-manager's re-attestation fails
#     and its earlier attested report agrees with a database new enough;
#     read without createdAt, #22 has no filing time, so that report never
#     counts and #22 is kept every such day. Nothing fails, the stand-in
#     just never stands in. It fails naming step 'lifecycle_evidence',
#     createdAt and the requirement, "(Req 6.54"
LIFECYCLE_ISSUES='gh issue list --state all --label cve --limit 2000 --json number,state,body,labels > "$OUT/lifecycle/issues.json"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
LIFECYCLE_ISSUES="$LIFECYCLE_ISSUES_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (Req 6.54): a step lifecycle_evidence whose issue list does not ask for createdAt fails naming lifecycle_evidence and createdAt" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'lifecycle_evidence'" "createdAt" "(Req 6.54"

# 80: the status build is handed the removed list (Req 6.68; R6; PR G, item
#     42). Step status writes the repositories of catalogue-policy.yaml's
#     removed list that no current definition publishes to, with exactly the
#     line 'removed_unpublished . > "$OUT/status/removed.txt"' (the reader of
#     scripts/definition-lib.sh, which the real step sources before it builds
#     definitions.tsv), before its call of cmd/rescan-status, and every such
#     call carries --removed "$OUT/status/removed.txt", as it carries
#     --reattest-record "$OUT/reattest.jsonl". Without the list a removed
#     repository's open row is carried forward for ever: nothing scans that
#     repository, so the row cannot read fixed, and no definition is left,
#     so it cannot be decided. Example: drill-app's CVE-2025-30204,
#     undecided since 2026-10-18 under a ceiling of 90 days, counts as over
#     ceiling from 2027-01-17 on, where with the list its row reads removed
#     and leaves the numbers. The good fixture, which carries both lines,
#     passes (a fixture that lost either line, or wrote the list after the
#     call, fails this case with its own message and the lint is not run).
#     Each variant below breaks one of the two and is refused with exactly
#     one line starting '::error' that names step 'status', what is missing
#     (the argument, or the line writing the list) and "(Req 6.68, R6)":
#     the call without --removed; --removed naming another file
#     ("$OUT/removed.txt", which nothing writes); a second call in the step
#     without it, beside a first that has it; no write of the list (the line
#     replaced by 'true'); the write only after the call; an empty list
#     written in its place (': > "$OUT/status/removed.txt"', which keeps
#     every removed row open without a word); and the write with '|| true'
#     behind it (a removed list that removed_unpublished refuses, exit 2 with
#     its '::error' line and nothing printed, would be handed on empty and
#     the step would go on)
# expect_one_error is expect for a refusal of case 80: the exit code, then
# exactly one line of the output starting '::error', which holds every
# needle, so the step, what is missing and the rule stand on that one line
expect_one_error() { # name, expected rc, actual rc, output, needles...
  local name="$1" want="$2" rc="$3" out="$4"; shift 4
  if [ "$rc" -ne "$want" ]; then fail "$name" "exit=$rc, wanted $want" "$out"; return; fi
  local errors count n
  errors=$(grep -- '^::error' <<<"$out")
  count=$(grep -c . <<<"$errors")
  if [ "$count" -ne 1 ]; then fail "$name" "$count line(s) starting '::error', wanted exactly 1" "$out"; return; fi
  for n in "$@"; do
    if ! grep -qF -- "$n" <<<"$errors"; then fail "$name" "the '::error' line does not hold '$n'" "$out"; return; fi
  done
  pass "$name"
}
REMOVED_ARG='--removed "$OUT/status/removed.txt"'  # the argument every call of cmd/rescan-status in step status carries
REMOVED_RULE='(Req 6.68, R6)'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
name="R6 (Req 6.68): the status step writing the removed list ('$REMOVED_WRITE_GOOD') before its call of cmd/rescan-status and handing it on with $REMOVED_ARG passes"
at_write=$(grep -nxF -- "          $REMOVED_WRITE_GOOD" "$SB/rescan.yml" | head -n 1 | cut -d: -f1)
at_call=$(grep -nF -- 'cmd/rescan-status' "$SB/rescan.yml" | head -n 1 | cut -d: -f1)
if [ -z "$at_write" ] || [ -z "$at_call" ] || [ "$at_write" -ge "$at_call" ] || ! grep -qF -- "$REMOVED_ARG" "$SB/rescan.yml"; then
  fail "$name" "the good workflow reads_wf wrote does not carry the line '$REMOVED_WRITE_GOOD' at the run block's indent before the first line naming cmd/rescan-status (found at line(s) '$at_write' and '$at_call'), or carries no $REMOVED_ARG; fix the fixture, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "$name" 0 "$rc" "$out"
fi
STATUS_BUILD="${STATUS_BUILD_GOOD/" $REMOVED_ARG"/}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): rescan-status called without --removed fails naming status and the argument" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$REMOVED_ARG" "$REMOVED_RULE"
other='--removed "$OUT/removed.txt"'
STATUS_BUILD="${STATUS_BUILD_GOOD/"$REMOVED_ARG"/"$other"}"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): --removed naming another file ('$other') fails naming status and the argument" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$REMOVED_ARG" "$REMOVED_RULE"
STATUS_BUILD="$STATUS_BUILD_GOOD${NL}${IND}"'go -C triage/rescan run ./cmd/rescan-status --reattest-record "$OUT/reattest.jsonl" --previous-body "$OUT/status/previous.md" --previous-dir "$OUT/status/previous" --out-body "$OUT/status/preview.md"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): a second call of rescan-status in step status without --removed (beside a first that has it) fails naming status and the argument" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$REMOVED_ARG" "$REMOVED_RULE"
REMOVED_WRITE='true'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): a status step that never writes the removed list (the line replaced by 'true') fails naming status and the line" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$REMOVED_WRITE_GOOD" "$REMOVED_RULE"
REMOVED_WRITE='true'; STATUS_BUILD="$STATUS_BUILD_GOOD${NL}${IND}$REMOVED_WRITE_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"; STATUS_BUILD="$STATUS_BUILD_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): a status step that writes the removed list only after its call of rescan-status fails naming status and the line" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$REMOVED_WRITE_GOOD" "$REMOVED_RULE"
REMOVED_WRITE=': > "$OUT/status/removed.txt"'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): a status step that writes an empty removed list (': > \"\$OUT/status/removed.txt\"', every removed row kept open) fails naming status and the line" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$REMOVED_WRITE_GOOD" "$REMOVED_RULE"
REMOVED_WRITE="$REMOVED_WRITE_GOOD || true"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): a status step that writes the removed list with '|| true' behind it (a refused list handed on empty) fails naming status and the line" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$REMOVED_WRITE_GOOD" "$REMOVED_RULE"

# 81: the write of the removed list stands under errexit (Req 6.68; R6; PR G,
#     item 42, the gap the GREEN of case 80 wrote into the lint's "does not
#     hold"). The exact line of case 80 fails the step on a refused list only
#     when the run block runs under errexit: the job's shell is 'bash {0}',
#     which does not set -e by itself, so only the step's own 'set -e...' line
#     (set -e or set -euo pipefail, the reading of step status_previous in
#     case 8) before the write makes removed_unpublished's exit 2 fail the
#     step. Without it, or with a 'set +e' between that line and the write, a
#     refused list leaves an empty removed.txt and the step goes on to the
#     build. Example: catalogue-policy.yaml declares drill-app's removed pair
#     twice; removed_pairs refuses it (exit 2, its '::error' line, nothing
#     printed), the status is built with an empty list, and drill-app's
#     CVE-2025-30204 stays among the open findings, over ceiling from
#     2027-01-17 on, without a word in the step's outcome. The good fixture,
#     whose status step starts with 'set -euo pipefail' and has no 'set +e'
#     before the write, passes (a fixture that lost the line, or holds a
#     'set +e' there, fails this case with its own message and the lint is
#     not run). Each variant below is refused with exactly one line starting
#     '::error' that names step 'status', the missing 'set -e' (or the
#     'set +e'), why (an empty file, the step going on) and "(Req 6.68, R6)":
#     the status step's set line without -e ('set -uo pipefail'); and a
#     'set +e' line between its 'set -euo pipefail' and the write
status_head() { # step status's lines of $SB/rescan.yml, from its id through its first line naming removed_unpublished
  sed -n '/^        id: status$/,/removed_unpublished/p' "$SB/rescan.yml"
}
SET_E='^ *set -[A-Za-z]*e'  # a 'set -e...' line, as the lint reads it for step status_previous
SET_PLUS_E='^ *set \+e'      # a 'set +e' line
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
name="R6 (Req 6.68): a status step whose 'set -euo pipefail' line comes before its write of the removed list, with no 'set +e' between, passes"
head_lines=$(status_head)
if ! grep -qE -- "$SET_E" <<<"$head_lines" || grep -qE -- "$SET_PLUS_E" <<<"$head_lines" || [ "$(tail -n 1 <<<"$head_lines")" != "          $REMOVED_WRITE_GOOD" ]; then
  fail "$name" "the good workflow reads_wf wrote has no 'set -e...' line in step status before the line '$REMOVED_WRITE_GOOD', or a 'set +e' between them; fix the fixture, the lint was not run on it" "$head_lines"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "$name" 0 "$rc" "$out"
fi
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
sed -i '/^        id: status$/,/removed_unpublished/ s/^          set -euo pipefail$/          set -uo pipefail/' "$SB/rescan.yml"
name="R6 (Req 6.68): a status step with no 'set -e...' line before its write of the removed list (its set line 'set -uo pipefail', so a list removed_unpublished refuses leaves an empty file and the step goes on) fails naming status, the missing 'set -e' and why"
head_lines=$(status_head)
if grep -qE -- "$SET_E" <<<"$head_lines" || ! grep -qxF -- '          set -uo pipefail' <<<"$head_lines"; then
  fail "$name" "the variant did not turn step status's 'set -euo pipefail' into 'set -uo pipefail' before the line '$REMOVED_WRITE_GOOD'; fix the fixture, the lint was not run on it" "$head_lines"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect_one_error "$name" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "set -e" "empty" "$REMOVED_RULE"
fi
REMOVED_WRITE="set +e${NL}${IND}$REMOVED_WRITE_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect_one_error "R6 (Req 6.68): a status step with a 'set +e' line between its 'set -euo pipefail' and its write of the removed list (a refused list leaves an empty file and the step goes on) fails naming status, the 'set +e' and why" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "set +e" "empty" "$REMOVED_RULE"

# 82: the removed list handed to the status build is the one
#     removed_unpublished wrote (Req 6.68; R6; review of PR G, finding 4; a
#     follow-up of case 80). Case 80 refuses a status step without the
#     exact write line, but with that line in place another line of the
#     step can still empty, replace or add to the file before the build
#     reads it, and the status is then built on an empty, missing or changed
#     list: every removed repository's rows stay among the open findings
#     without a word. So in step status no line names the list's file (the
#     text status/removed.txt) but the write line itself and the command(s)
#     calling cmd/rescan-status, with their continuation lines. Example: the
#     real step truncates definitions.tsv with
#     ': > "$OUT/status/definitions.tsv"' 16 lines above its write of the
#     removed list; the same idiom copied below the write,
#     ': > "$OUT/status/removed.txt"', hands the build an empty list, and
#     drill-app's CVE-2025-30204 counts as over ceiling from 2027-01-17 on.
#     The good fixture, which names the file on the write and on the call
#     only, passes (case 80). Each variant below puts one more line naming
#     the file into step status and is refused with exactly one line
#     starting '::error' that names step 'status', quotes that line, says
#     why (the list handed on is the one removed_unpublished wrote) and
#     "(Req 6.68, R6)": ': >' after the write (an empty list); 'rm -f'
#     after it (no list); 'touch' after it (the second half of the
#     reviewer's 'rm -f' then 'touch', which hands on an empty list; the
#     halves are a case each, so each case has one line to refuse); an
#     append after it ('echo ghcr.io/x/y >>', a repository the policy file
#     does not remove read as removed, its rows leaving the numbers); and
#     'cp /dev/null' above the write. The last changes nothing on its own,
#     as the write replaces what it left, and is refused all the same: the
#     rule is by text and holds wherever the line stands, as step
#     status_previous's refusal of a gh call of its own does (cases 7 and
#     8), since the lint does not run these lines and a line above the write
#     can decide what the write leaves ('ln -sf /dev/null
#     "$OUT/status/removed.txt"' above it sends the list into /dev/null and
#     the build reads it empty). A comment line naming the file (first
#     non-blank character '#') is not a command and passes
removed_touched() { # name, REMOVED_WRITE of the variant, the one line naming the file it adds
  REMOVED_WRITE="$2"
  fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
  REMOVED_WRITE="$REMOVED_WRITE_GOOD"
  if ! grep -qxF -- "$IND$REMOVED_WRITE_GOOD" "$SB/rescan.yml" || ! grep -qxF -- "$IND$3" "$SB/rescan.yml"; then
    fail "$1" "the variant reads_wf wrote does not carry both the line '$REMOVED_WRITE_GOOD' and the line '$3' at the run block's indent; fix the fixture, the lint was not run on it"
    return
  fi
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect_one_error "$1" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "$3" "removed_unpublished" "$REMOVED_RULE"
}
touching=': > "$OUT/status/removed.txt"'
removed_touched "R6 (Req 6.68): a line '$touching' after the write of the removed list (the idiom of definitions.tsv; the build handed an empty list) fails naming status and the line" "$REMOVED_WRITE_GOOD${NL}${IND}$touching" "$touching"
touching='rm -f "$OUT/status/removed.txt"'
removed_touched "R6 (Req 6.68): a line '$touching' after the write of the removed list (the build handed no list) fails naming status and the line" "$REMOVED_WRITE_GOOD${NL}${IND}$touching" "$touching"
touching='touch "$OUT/status/removed.txt"'
removed_touched "R6 (Req 6.68): a line '$touching' after the write of the removed list (the second half of 'rm -f' then 'touch', an empty list) fails naming status and the line" "$REMOVED_WRITE_GOOD${NL}${IND}$touching" "$touching"
touching='echo ghcr.io/x/y >> "$OUT/status/removed.txt"'
removed_touched "R6 (Req 6.68): a line '$touching' after the write of the removed list (a repository not removed read as removed) fails naming status and the line" "$REMOVED_WRITE_GOOD${NL}${IND}$touching" "$touching"
touching='cp /dev/null "$OUT/status/removed.txt"'
removed_touched "R6 (Req 6.68): a line '$touching' above the write of the removed list (the rule holds wherever the line stands) fails naming status and the line" "$touching${NL}${IND}$REMOVED_WRITE_GOOD" "$touching"
REMOVED_WRITE="$REMOVED_WRITE_GOOD${NL}${IND}"'# "$OUT/status/removed.txt" is handed on below as --removed, as removed_unpublished wrote it'
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (Req 6.68): a comment line naming the removed list's file after its write is not a command: exit 0" 0 "$rc" "$out"

# 83: the 'set -e...' line that puts the write of the removed list under
#     errexit is looked for before the write alone, and errexit switched
#     back on before the write counts as on (Req 6.68; R6; review of PR G,
#     finding 2; a follow-up of case 81). Case 81 refuses a status step with
#     no 'set -e...' line at all and one with a 'set +e' between that line
#     and the write; it holds neither of the two readings here. A
#     'set -euo pipefail' that stands only after the write leaves the write
#     itself without errexit: a list removed_unpublished refuses (exit 2, its
#     '::error' line, nothing printed) leaves an empty removed.txt, the step
#     goes on, and every removed repository's rows stay among the open
#     findings. Example: the status step's set line turned into
#     'set -uo pipefail' and a 'set -euo pipefail' added right after the
#     write, before the call of cmd/rescan-status; catalogue-policy.yaml
#     declares drill-app's removed pair twice, the write prints nothing, and
#     drill-app's CVE-2025-30204 stays open, over ceiling from 2027-01-17
#     on. That variant is refused with exactly one line starting '::error'
#     that names step 'status', the missing 'set -e', why (an empty file)
#     and "(Req 6.68, R6)". A status step with a 'set +e' line and then a
#     'set -euo pipefail' again, both before the write, has errexit on at
#     the write and passes (a fixture that does not hold the lines as
#     described fails this case with its own message and the lint is not
#     run)
REMOVED_WRITE="$REMOVED_WRITE_GOOD${NL}${IND}set -euo pipefail"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"
sed -i '/^        id: status$/,/removed_unpublished/ s/^          set -euo pipefail$/          set -uo pipefail/' "$SB/rescan.yml"
name="R6 (Req 6.68): a status step whose only 'set -e...' line stands after its write of the removed list (its set line 'set -uo pipefail', a 'set -euo pipefail' right after the write, so a list removed_unpublished refuses still leaves an empty file and the step goes on) fails naming status, the missing 'set -e' and why"
head_lines=$(status_head)
after_write=$(grep -A 1 -xF -- "$IND$REMOVED_WRITE_GOOD" "$SB/rescan.yml" | tail -n 1)
if grep -qE -- "$SET_E" <<<"$head_lines" || ! grep -qxF -- "${IND}set -uo pipefail" <<<"$head_lines" || [ "$after_write" != "${IND}set -euo pipefail" ]; then
  fail "$name" "the variant does not hold step status's set line as 'set -uo pipefail', no 'set -e...' line before the line '$REMOVED_WRITE_GOOD' and the line 'set -euo pipefail' right after it; fix the fixture, the lint was not run on it" "$(sed -n '/^        id: status$/,/rescan-status/p' "$SB/rescan.yml")"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect_one_error "$name" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'status'" "set -e" "empty" "$REMOVED_RULE"
fi
REMOVED_WRITE="set +e${NL}${IND}set -euo pipefail${NL}${IND}$REMOVED_WRITE_GOOD"
fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
REMOVED_WRITE="$REMOVED_WRITE_GOOD"
name="R6 (Req 6.68): a status step with a 'set +e' line and then a 'set -euo pipefail' again, both before its write of the removed list (errexit on again at the write), passes"
head_lines=$(status_head)
if [ "$(tail -n 3 <<<"$head_lines")" != "${IND}set +e${NL}${IND}set -euo pipefail${NL}${IND}$REMOVED_WRITE_GOOD" ]; then
  fail "$name" "the variant's step status does not end, through its line '$REMOVED_WRITE_GOOD', with the lines 'set +e' and 'set -euo pipefail' right before it; fix the fixture, the lint was not run on it" "$head_lines"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "$name" 0 "$rc" "$out"
fi

# 84: the release switches are read as plain assignments (F47, Req 7.7;
#     R11). Step switches reads page and provenance through
#     scripts/release-policy.sh, which refuses a malformed switch with exit
#     2 and its '::error' line. Read inside an echo, as in
#     'echo "page=$(scripts/release-policy.sh . page)" >> "$GITHUB_OUTPUT"',
#     that exit code is lost, also under 'set -euo pipefail': the line exits
#     with the echo's own status, 0. Example: catalogue-policy.yaml says
#     'page: yes'; the step prints the refusal, writes 'page=' and stays
#     green. The accepted shape, as in build.yml's step meta, is the
#     assignment on its own line after 'set -euo pipefail', then the echo of
#     the variable. A workflow reading both switches that way passes (one
#     that does not fails this case with its own message); the same
#     workflow with page alone read inside the echo is refused with exactly
#     one line starting '::error' that names step 'switches', the switch
#     'page', the lost exit code, the assignment to write and
#     "(F47, Req 7.7, R11)"
SWITCH_PAGE_READ='page=$(scripts/release-policy.sh . page)'
SWITCH_PAGE_GOOD="$SWITCH_PAGE_READ${NL}${IND}"'echo "page=$page" >> "$GITHUB_OUTPUT"'
SWITCH_PAGE_ECHO='echo "page=$(scripts/release-policy.sh . page)" >> "$GITHUB_OUTPUT"'
SWITCH_PROVENANCE_READ='provenance=$(scripts/release-policy.sh . provenance)'
SWITCH_PROVENANCE_GOOD="$SWITCH_PROVENANCE_READ${NL}${IND}"'echo "provenance=$provenance" >> "$GITHUB_OUTPUT"'
switches_wf() { # the lines reading page, the lines reading provenance (default: the good ones); writes $SB/rescan.yml, the good workflow with step switches before step scan
  local step l
  step=$(printf '%s\n' '      - name: release switches (Req 7.7)' '        id: switches' '        run: |' "${IND}set -euo pipefail" "$IND$1" "$IND${2:-$SWITCH_PROVENANCE_GOOD}")
  fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"
  while IFS= read -r l; do
    [ "$l" != '      - name: scan' ] || printf '%s\n' "$step"
    printf '%s\n' "$l"
  done < "$SB/rescan.yml" > "$SB/switches.yml"
  mv "$SB/switches.yml" "$SB/rescan.yml"
}
name="R11 (F47): the switch page read inside an echo ('$SWITCH_PAGE_ECHO', a malformed switch leaves the step green) fails naming switches, page and the plain assignment"
switches_wf "$SWITCH_PAGE_GOOD"
good_out=$("$LINT" "$SB/rescan.yml" 2>&1); good_rc=$?
switches_wf "$SWITCH_PAGE_ECHO"
if [ "$good_rc" -ne 0 ]; then
  fail "$name" "the workflow reading both switches as plain assignments is refused (exit=$good_rc), wanted 0; the variant was not judged" "$good_out"
elif ! grep -qxF -- '        id: switches' "$SB/rescan.yml" || ! grep -qxF -- "$IND$SWITCH_PAGE_ECHO" "$SB/rescan.yml"; then
  fail "$name" "the variant does not hold step switches with the line '$SWITCH_PAGE_ECHO' at the run block's indent; fix the fixture, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect_one_error "$name" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'switches'" "switch 'page'" "exit code" "'$SWITCH_PAGE_READ'" "(F47, Req 7.7, R11)"
fi

# 85: rule R11 holds for the switch provenance too, and for the whole
#     command (F47, Req 7.7; review N3; a follow-up of case 84). Case 84
#     refuses page read inside an echo; it holds neither of the two readings
#     here, and each would leave a malformed switch green. Example:
#     catalogue-policy.yaml says 'provenance: yes'; read inside an echo, the
#     step prints the refusal, writes 'provenance=' and goes on. And
#     'page=$(scripts/release-policy.sh . page) || true' starts as the
#     accepted assignment, but the '|| true' behind it swallows the exit
#     code 2, so 'page: yes' writes 'page=' and goes on as well. Each
#     variant changes the read of one switch of case 84's good workflow and
#     is refused with exactly one line starting '::error' that names step
#     'switches', the switch, the command, the lost exit code, the
#     assignment to write and "(F47, Req 7.7, R11)" (a fixture that does not
#     hold the command fails this case with its own message and the lint is
#     not run)
switch_refused() { # name, switch, the command reading it in the variant switches_wf wrote, the assignment to write
  if ! grep -qxF -- '        id: switches' "$SB/rescan.yml" || ! grep -qxF -- "$IND$3" "$SB/rescan.yml"; then
    fail "$1" "the variant does not hold step switches with the line '$3' at the run block's indent; fix the fixture, the lint was not run on it"
    return
  fi
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect_one_error "$1" 1 "$rc" "$out" "::error file=$SB/rescan.yml::" "step 'switches'" "switch '$2'" "in the command '$3'" "exit code" "write '$4'" "(F47, Req 7.7, R11)"
}
reading='echo "provenance=$(scripts/release-policy.sh . provenance)" >> "$GITHUB_OUTPUT"'
switches_wf "$SWITCH_PAGE_GOOD" "$reading"
switch_refused "R11 (F47): the switch provenance read inside an echo ('$reading', a malformed switch leaves the step green) fails naming switches, provenance and the plain assignment" provenance "$reading" "$SWITCH_PROVENANCE_READ"
reading="$SWITCH_PAGE_READ || true"
switches_wf "$reading${NL}${IND}"'echo "page=$page" >> "$GITHUB_OUTPUT"'
switch_refused "R11 (F47): the switch page read by an assignment with a fallback ('$reading', the exit code swallowed) fails naming switches, page and the plain assignment" page "$reading" "$SWITCH_PAGE_READ"

# 86: step status_store reads the status branch (Req 6.47, 6.67; task 26.1,
#     26.9; R6). After its 'set -e...' line it reads the branch's name from
#     the policy file, then fetches the branch into "$OUT/status/previous",
#     each a plain assignment without a fallback, and writes store=present
#     or store=absent into GITHUB_OUTPUT. A fetch that fails must fail the
#     step: read as "absent", it would restart every clock on an outage.
#     Cases 86 to 102 each break one line of the good workflow, which passes
#     (case 1), and hold the lint to exit 1 with one '::error' line that has
#     every needle
reads_wf_good() { fresh; reads_wf "$MAP_READ" "$IDS_READ" "$REATTEST_IF" "$REPORT_IF"; }
reads_wf_good; STORE_GOOD_WF="$SB/rescan.yml"  # the good workflow, to tell a variant from it
store_refused() { # name, needles... (all on one '::error' line); judges the variant in $SB/rescan.yml
  local name="$1" left n; shift
  if cmp -s "$STORE_GOOD_WF" "$SB/rescan.yml"; then
    fail "$name" "the variant is the good workflow unchanged; fix the edit in this case, the lint was not run on it"
    return
  fi
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  if [ "$rc" -ne 1 ]; then fail "$name" "exit=$rc, wanted 1" "$out"; return; fi
  left=$(grep -F -- "::error file=$SB/rescan.yml::" <<<"$out")
  for n in "$@"; do left=$(grep -F -- "$n" <<<"$left"); done
  if [ -z "$left" ]; then fail "$name" "no '::error' line holds all of:" "$@" "the output:" "$out"; return; fi
  pass "$name"
}
STORE_FETCH='true'; reads_wf_good; STORE_FETCH="$STORE_FETCH_GOOD"
store_refused "R6 (task 26.1, a): a status_store that never fetches the status branch fails naming the step and the command" "step 'status_store'" "$STORE_FETCH_GOOD" "R6"
STORE_FETCH="$STORE_FETCH_GOOD || store=absent"; reads_wf_good; STORE_FETCH="$STORE_FETCH_GOOD"
store_refused "R6 (task 26.1, a): the fetch with '|| store=absent' behind it (an outage read as a first run) fails naming status_store and the command" "step 'status_store'" "$STORE_FETCH_GOOD" "||" "R6"
BRANCH_READ='branch=status'; reads_wf_good; BRANCH_READ="$BRANCH_READ_GOOD"
store_refused "R6 (task 26.1, a): the branch's name typed into status_store fails naming the step and the read of the policy file" "step 'status_store'" "$BRANCH_READ_GOOD" "R6"
BRANCH_READ="$BRANCH_READ_GOOD || branch=status"; reads_wf_good; BRANCH_READ="$BRANCH_READ_GOOD"
store_refused "R6 (task 26.1, a): the read of the branch's name with a fallback fails naming status_store and the read" "step 'status_store'" "$BRANCH_READ_GOOD" "||" "R6"
BRANCH_READ="$STORE_FETCH_GOOD"; STORE_FETCH="$BRANCH_READ_GOOD"; reads_wf_good; BRANCH_READ="$BRANCH_READ_GOOD"; STORE_FETCH="$STORE_FETCH_GOOD"
store_refused "R6 (task 26.1, a): the branch's name read only after the fetch fails naming status_store and the read" "step 'status_store'" "$BRANCH_READ_GOOD" "R6"
STORE_SET="$BRANCH_READ_GOOD${NL}${IND}$STORE_FETCH_GOOD${NL}${IND}$STATUS_SET_GOOD"; BRANCH_READ='true'; STORE_FETCH='true'; reads_wf_good
STORE_SET="$STATUS_SET_GOOD"; BRANCH_READ="$BRANCH_READ_GOOD"; STORE_FETCH="$STORE_FETCH_GOOD"
store_refused "R6 (task 26.1, a): the fetch above the step's 'set -euo pipefail' (a failed fetch goes on) fails naming status_store, the script and 'set -e'" "step 'status_store'" "scripts/status-branch.sh" "set -e" "R6"
STORE_OUT='true'; reads_wf_good; STORE_OUT="$STORE_OUT_GOOD"
store_refused "R6 (task 26.1, a): a status_store that does not hand on store= fails naming the step and the line" "step 'status_store'" "$STORE_OUT_GOOD" "R6"
STORE_OUT='true'; STORE_OUT_CLOSE="$STORE_OUT_CLOSE_GOOD${NL}${IND}$STORE_OUT_GOOD"; reads_wf_good
STORE_OUT="$STORE_OUT_GOOD"; STORE_OUT_CLOSE="$STORE_OUT_CLOSE_GOOD"
store_refused "R6 (task 26.1, a): store= echoed below the group that writes GITHUB_OUTPUT (it reaches the step log only) fails naming status_store, the line and GITHUB_OUTPUT" "step 'status_store'" "$STORE_OUT_GOOD" "GITHUB_OUTPUT" "R6"

# 87: the build is handed the fetched folder (Req 6.47, 6.66; task 26.1;
#     R6). Every call of cmd/rescan-status in step status carries
#     --previous-dir "$OUT/status/previous" once, beside --previous-body.
#     Without it the build reads the issue's body for ever, which no longer
#     holds the clocks once the issue is a summary
PREVIOUS_DIR='--previous-dir "$OUT/status/previous"'
PREVIOUS_BODY='--previous-body "$OUT/status/previous.md"'
STATUS_BUILD="${STATUS_BUILD_GOOD/" $PREVIOUS_DIR"/}"; reads_wf_good; STATUS_BUILD="$STATUS_BUILD_GOOD"
store_refused "R6 (task 26.1, b): rescan-status called without --previous-dir fails naming status and the argument" "step 'status'" "$PREVIOUS_DIR" "R6"
STATUS_BUILD="${STATUS_BUILD_GOOD/"$PREVIOUS_DIR"/"--previous-dir \"\$OUT/previous\""}"; reads_wf_good; STATUS_BUILD="$STATUS_BUILD_GOOD"
store_refused "R6 (task 26.1, b): --previous-dir naming a folder nothing fetches into fails naming status and the argument" "step 'status'" "$PREVIOUS_DIR" "R6"
STATUS_BUILD="${STATUS_BUILD_GOOD/"$PREVIOUS_DIR"/"$PREVIOUS_DIR --previous-dir \"\$OUT/previous\""}"; reads_wf_good; STATUS_BUILD="$STATUS_BUILD_GOOD"
store_refused "R6 (task 26.1, b): --previous-dir given twice (the last one wins) fails naming status and the argument" "step 'status'" "$PREVIOUS_DIR" "R6"
STATUS_BUILD="${STATUS_BUILD_GOOD/"$PREVIOUS_BODY "/}"; reads_wf_good; STATUS_BUILD="$STATUS_BUILD_GOOD"
store_refused "R6 (task 26.1, b): rescan-status called without --previous-body (the clocks lost on the run that finds no branch) fails naming status and the argument" "step 'status'" "$PREVIOUS_BODY" "R6"
STATUS_BUILD="$STATUS_BUILD_GOOD${NL}${IND}go -C triage/rescan run ./cmd/rescan-status --reattest-record \"\$OUT/reattest.jsonl\" --removed \"\$OUT/status/removed.txt\" $PREVIOUS_BODY"; reads_wf_good; STATUS_BUILD="$STATUS_BUILD_GOOD"
store_refused "R6 (task 26.1, b): a second call of rescan-status without --previous-dir, beside a first that has it, fails naming status and the argument" "step 'status'" "$PREVIOUS_DIR" "R6"

# 88: the issue is rewritten only when the status branch was there (Req
#     6.47, 6.66; task 26.1; R6). On the run that finds no branch the issue
#     holds the only copy of the clocks, so it is left alone; the next run
#     finds the branch and rewrites it as a summary
PUBLISH_IF="always() && steps.status.outcome == 'success'"; reads_wf_good; PUBLISH_IF="$PUBLISH_IF_GOOD"
store_refused "R6 (task 26.1, c): a status_publish whose if: does not ask for the status branch (the only copy of the clocks overwritten on the first run) fails naming the step and the condition" "step 'status_publish'" "steps.status_previous.outputs.store == 'present'" "R6"

# 89: the job status-data commits the day's status (Req 6.47, 6.61, 6.62,
#     6.67; task 26.1; R6). It needs rescan, runs whenever the status was
#     generated (a rescan red for another reason included), and runs the
#     tested script's commit, with the branch's name read from the policy
#     file before it. Its permissions are held by case 91
DATA_JOB=removed; reads_wf_good; DATA_JOB=present
store_refused "R6 (task 26.1, d): a workflow without the job status-data fails naming it" "status-data" "R6"
DATA_NEEDS='    # no needs'; reads_wf_good; DATA_NEEDS='    needs: rescan'
store_refused "R6 (task 26.1, d): a status-data that does not need rescan fails naming the job and what it needs" "job 'status-data'" "needs" "rescan" "R6"
for cond in "needs.rescan.outputs.generated != ''" 'always()'; do
  DATA_IF="$cond"; reads_wf_good; DATA_IF="$DATA_IF_GOOD"
  store_refused "R6 (task 26.1, d): a status-data with if: $cond alone fails naming the job and the condition" "job 'status-data'" "$DATA_IF_GOOD" "R6"
done
DATA_COMMIT='true'; reads_wf_good; DATA_COMMIT="$DATA_COMMIT_GOOD"
store_refused "R6 (task 26.1, d): a status-data that never commits fails naming the job and the command" "job 'status-data'" "$DATA_COMMIT_GOOD" "R6"
DATA_COMMIT="$DATA_COMMIT_GOOD || true"; reads_wf_good; DATA_COMMIT="$DATA_COMMIT_GOOD"
store_refused "R6 (task 26.1, d): the commit with '|| true' behind it (a rejected push ends green) fails naming status-data and the command" "job 'status-data'" "$DATA_COMMIT_GOOD" "R6"
DATA_BRANCH_READ='branch=status'; reads_wf_good; DATA_BRANCH_READ="$BRANCH_READ_GOOD"
store_refused "R6 (task 26.1, d): the branch's name typed into status-data fails naming the job and the read of the policy file" "job 'status-data'" "$BRANCH_READ_GOOD" "R6"
DATA_BRANCH_READ="$BRANCH_READ_GOOD || branch=status"; reads_wf_good; DATA_BRANCH_READ="$BRANCH_READ_GOOD"
store_refused "R6 (task 26.1, d): status-data's read of the branch's name with a fallback fails naming the job and the read" "job 'status-data'" "$BRANCH_READ_GOOD" "||" "R6"

# 90: one writer (Req 6.67; task 26.1; R6). No job of the workflow holds
#     contents: write (status-data and write-all: case 94), so the rescan's
#     token, which runs scanners over foreign images, never can push; and no
#     step but status_store and status-data's commit calls
#     scripts/status-branch.sh
reads_wf_good
sed -i 's/^  rescan:$/  rescan:\n    permissions:\n      contents: write/' "$SB/rescan.yml"
store_refused "R6 (task 26.1, e): the rescan job holding contents: write fails naming the job and the permission" "job 'rescan'" "contents: write" "R6"
reads_wf_good
printf '%s\n' '  preview:' '    runs-on: ubuntu-latest' '    permissions:' '      contents: write' '    steps:' '      - name: preview' '        run: true' >> "$SB/rescan.yml"
store_refused "R6 (task 26.1, e): another job, preview, holding contents: write fails naming the job and the permission" "job 'preview'" "contents: write" "R6"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD${NL}${IND}$DATA_COMMIT_GOOD"; reads_wf_good; STATUS_PUBLISH="$STATUS_PUBLISH_GOOD"
store_refused "R6 (task 26.1, e): a step of the rescan job calling scripts/status-branch.sh (a commit in status_publish) fails naming the step and the script" "step 'status_publish'" "scripts/status-branch.sh" "R6"
reads_wf_good
printf '%s\n' '      - name: a second commit' '        id: second_commit' '        run: |' "${IND}$DATA_COMMIT_GOOD" >> "$SB/rescan.yml"
store_refused "R6 (task 26.1, e): a second step of status-data calling scripts/status-branch.sh fails naming the step and the script" "step 'second_commit'" "scripts/status-branch.sh" "R6"

# 91: status-data's own token only reads (Req 6.71; task 26.5; R6): its
#     permissions are exactly contents: read, declared by the job. The push
#     goes through the deploy key, never through the workflow token
data_variant() { # writes the good workflow with the DATA_ variables as set, then restores them
  reads_wf_good
  DATA_PERMISSIONS="$DATA_PERMISSIONS_GOOD"; DATA_ENVIRONMENT="$DATA_ENVIRONMENT_GOOD"; DATA_CHECKOUT="$DATA_CHECKOUT_GOOD"
}
DATA_PERMISSIONS="    permissions:${NL}      contents: write"; data_variant
store_refused "R6 (task 26.5, f): a status-data with contents: write (the shape before the key) fails naming the job and the one permission" "job 'status-data'" "contents: read" "R6"
DATA_PERMISSIONS="$DATA_PERMISSIONS_GOOD${NL}      packages: write"; data_variant
store_refused "R6 (task 26.5, f): a status-data that also holds packages: write fails naming the job and the one permission" "job 'status-data'" "contents: read" "R6"
for perms in '{}' 'read-all' 'write-all'; do
  DATA_PERMISSIONS="    permissions: $perms"; data_variant
  store_refused "R6 (task 26.5, f): a status-data with permissions: $perms fails naming the job and the one permission" "job 'status-data'" "contents: read" "R6"
done
DATA_PERMISSIONS='    # no permissions'; data_variant
store_refused "R6 (task 26.5, f): a status-data that declares no permissions (the repository's default token) fails naming the job and the one permission" "job 'status-data'" "contents: read" "R6"

# 92: status-data names the environment that holds the key (Req 6.71; task
#     26.5; R6), as a plain string or as a mapping with that name. Without it
#     the secret is empty and the push fails
DATA_ENVIRONMENT="    environment:${NL}      name: status-data"; data_variant
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (task 26.5, g): environment: as a mapping whose name is status-data passes" 0 "$rc" "$out"
DATA_ENVIRONMENT='    # no environment'; data_variant
store_refused "R6 (task 26.5, g): a status-data without environment: fails naming the job and the key" "job 'status-data'" "environment: status-data" "R6"
DATA_ENVIRONMENT='    environment: github-pages'; data_variant
store_refused "R6 (task 26.5, g): a status-data in the environment github-pages fails naming the job and the right one" "job 'status-data'" "environment: status-data" "R6"
DATA_ENVIRONMENT="    environment:${NL}      name: github-pages"; data_variant
store_refused "R6 (task 26.5, g): a mapping whose name is github-pages fails naming the job and the right one" "job 'status-data'" "environment: status-data" "R6"
DATA_ENVIRONMENT="    environment:${NL}      url: https://example.org/status-data"; data_variant
store_refused "R6 (task 26.5, g): a mapping without a name fails naming the job and the right one" "job 'status-data'" "environment: status-data" "R6"

# 93: status-data's first step is the checkout with the key (Req 6.71; task
#     26.5; R6). The script pushes with the key the checkout leaves, so the
#     checkout must take exactly that secret and keep it
DATA_CHECKOUT="$DATA_CHECKOUT_GOOD${NL}          persist-credentials: true"; data_variant
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R6 (task 26.5, h): the checkout with persist-credentials: true (its default) passes" 0 "$rc" "$out"
DATA_CHECKOUT='      # no checkout'; data_variant
store_refused "R6 (task 26.5, h): a status-data without a checkout fails naming the job and the action" "job 'status-data'" "actions/checkout" "R6"
DATA_CHECKOUT="      - run: true${NL}$DATA_CHECKOUT_GOOD"; data_variant
store_refused "R6 (task 26.5, h): the checkout as the second step fails naming the job and the action" "job 'status-data'" "actions/checkout" "first step" "R6"
DATA_CHECKOUT="${DATA_CHECKOUT_GOOD/"actions/checkout@"/"example/checkout@"}"; data_variant
store_refused "R6 (task 26.5, h): the key handed to another action, example/checkout, fails naming the job and the right action" "job 'status-data'" "actions/checkout" "R6"
DATA_CHECKOUT='      - uses: actions/checkout@v0'; data_variant
store_refused "R6 (task 26.5, h): the checkout without with: (it leaves the read-only token) fails naming the job and the key's line" "job 'status-data'" "$DATA_KEY_GOOD" "R6"
DATA_CHECKOUT="${DATA_CHECKOUT_GOOD/"$DATA_KEY_GOOD"/"fetch-depth: 1"}"; data_variant
store_refused "R6 (task 26.5, h): the checkout with other inputs but no ssh-key fails naming the job and the key's line" "job 'status-data'" "$DATA_KEY_GOOD" "R6"
DATA_CHECKOUT="${DATA_CHECKOUT_GOOD/"secrets.STATUS_DATA_DEPLOY_KEY"/"secrets.OTHER_KEY"}"; data_variant
store_refused "R6 (task 26.5, h): the checkout with another secret as its ssh-key fails naming the job and the key's line" "job 'status-data'" "$DATA_KEY_GOOD" "R6"
DATA_CHECKOUT="${DATA_CHECKOUT_GOOD/"DEPLOY_KEY }}"/"DEPLOY_KEY || secrets.OTHER_KEY }}"}"; data_variant
store_refused "R6 (task 26.5, h): an ssh-key that falls back to another secret fails naming the job and the key's line" "job 'status-data'" "$DATA_KEY_GOOD" "R6"
for keep in 'false' "'false'"; do
  DATA_CHECKOUT="$DATA_CHECKOUT_GOOD${NL}          persist-credentials: $keep"; data_variant
  store_refused "R6 (task 26.5, h): the checkout with persist-credentials: $keep (the key gone before the push) fails naming the job and the input" "job 'status-data'" "persist-credentials" "R6"
done

# 94: no job pushes with the workflow token (Req 6.71; task 26.5; R6),
#     status-data included, whether the job declares contents: write or
#     write-all or takes it from the workflow's top-level permissions. Case
#     90 holds contents: write declared by rescan and by preview
with_preview() { # the good workflow and a job preview with the job lines given
  reads_wf_good
  printf '%s\n' '  preview:' '    runs-on: ubuntu-latest' "$@" '    steps:' '      - name: preview' '        run: true' >> "$SB/rescan.yml"
}
with_top() { # puts the line(s) given above jobs: in $SB/rescan.yml
  local top; top=$(sed '/^jobs:$/,$d' "$SB/rescan.yml"; printf '%s\n' "$@"; sed -n '/^jobs:$/,$p' "$SB/rescan.yml")
  printf '%s\n' "$top" > "$SB/rescan.yml"
}
DATA_PERMISSIONS="    permissions:${NL}      contents: write"; data_variant
store_refused "R6 (task 26.5, i): status-data itself declaring contents: write fails naming it as a job that has it" "job 'status-data' has contents: write" "R6"
DATA_PERMISSIONS='    permissions: write-all'; data_variant
store_refused "R6 (task 26.5, i): status-data itself declaring write-all fails naming it as a job that has contents: write" "job 'status-data' has contents: write" "R6"
DATA_PERMISSIONS='    # no permissions'; data_variant; with_top 'permissions:' '  contents: write'
store_refused "R6 (task 26.5, i): status-data taking contents: write from the workflow's top-level permissions fails naming it as a job that has it" "job 'status-data' has contents: write" "R6"
with_preview '    permissions: write-all'
store_refused "R6 (task 26.5, i): another job, preview, declaring write-all fails naming it as a job that has contents: write" "job 'preview' has contents: write" "R6"
reads_wf_good; with_top 'permissions:' '  contents: write'
store_refused "R6 (task 26.5, i): rescan taking contents: write from the workflow's top-level permissions fails naming it as a job that has it" "job 'rescan' has contents: write" "R6"
reads_wf_good; with_top 'permissions: write-all'
store_refused "R6 (task 26.5, i): rescan taking write-all from the workflow's top-level permissions fails naming it as a job that has contents: write" "job 'rescan' has contents: write" "R6"

# 95: the key is status-data's alone (Req 6.71; task 26.5; R6). No other job
#     names its environment, and the secret's name stands in the parsed
#     workflow once, on the checkout's ssh-key line. A comment is no use of it
KEY_NAME=STATUS_DATA_DEPLOY_KEY
KEY_REF='${{ secrets.STATUS_DATA_DEPLOY_KEY }}'
reads_wf_good; sed -i "s/^  rescan:$/  # not here: $KEY_NAME\n  rescan:/" "$SB/rescan.yml"
if cmp -s "$STORE_GOOD_WF" "$SB/rescan.yml"; then
  fail "R6 (task 26.5, j): the secret's name in a comment passes" "the variant is the good workflow unchanged; fix the edit in this case, the lint was not run on it"
else
  out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
  expect "R6 (task 26.5, j): the secret's name in a comment passes" 0 "$rc" "$out"
fi
with_preview '    environment: status-data'
store_refused "R6 (task 26.5, j): another job, preview, in the environment status-data fails naming the job and the environment" "job 'preview'" "environment" "status-data" "R6"
with_preview '    environment:' '      name: status-data'
store_refused "R6 (task 26.5, j): preview naming the environment as a mapping fails naming the job and the environment" "job 'preview'" "environment" "status-data" "R6"
with_preview '    env:' "      KEY: $KEY_REF"
store_refused "R6 (task 26.5, j): the secret in another job's env: fails naming the job and the secret" "job 'preview'" "$KEY_NAME" "R6"
with_preview '    env:' "      $KEY_NAME: none"
store_refused "R6 (task 26.5, j): the secret's name as a key of another job's env: fails naming the job and the secret" "job 'preview'" "$KEY_NAME" "R6"
with_preview; printf '%s\n' '      - uses: actions/checkout@v0' '        with:' "          $DATA_KEY_GOOD" >> "$SB/rescan.yml"
store_refused "R6 (task 26.5, j): the same checkout with the key in another job fails naming the job and the secret" "job 'preview'" "$KEY_NAME" "R6"
# GitHub reads the names of environments and secrets without regard to case
with_preview '    environment: Status-Data'
store_refused "R6 (task 26.5, j): preview naming the environment as Status-Data, the same one to GitHub, fails naming the job and the environment" "job 'preview'" "environment" "R6"
with_preview '    env:' "      KEY: ${KEY_REF,,}"
store_refused "R6 (task 26.5, j): the secret's name in small letters in another job, the same one to GitHub, fails naming the job" "job 'preview'" "R6"
STATUS_PUBLISH="$STATUS_PUBLISH_GOOD${NL}${IND}echo \"$KEY_REF\""; reads_wf_good; STATUS_PUBLISH="$STATUS_PUBLISH_GOOD"
store_refused "R6 (task 26.5, j): the secret in a run block of the rescan job fails naming the job and the secret" "job 'rescan'" "$KEY_NAME" "R6"
DATA_ENVIRONMENT="$DATA_ENVIRONMENT_GOOD${NL}    env:${NL}      KEY: $KEY_REF"; data_variant
store_refused "R6 (task 26.5, j): the secret in status-data's own env: (every step sees it) fails naming the job and the secret" "job 'status-data'" "$KEY_NAME" "R6"
DATA_CHECKOUT="$DATA_CHECKOUT_GOOD${NL}          token: $KEY_REF"; data_variant
store_refused "R6 (task 26.5, j): the secret in a second input of the checkout fails naming the job and the secret" "job 'status-data'" "$KEY_NAME" "R6"
reads_wf_good; printf '%s\n' '      - name: a second use' '        env:' "          KEY: $KEY_REF" '        run: true' >> "$SB/rescan.yml"
store_refused "R6 (task 26.5, j): the secret in another step of status-data fails naming the job and the secret" "job 'status-data'" "$KEY_NAME" "R6"
reads_wf_good; with_top 'env:' "  KEY: $KEY_REF"
store_refused "R6 (task 26.5, j): the secret in the workflow's top-level env: (every job sees it) fails naming the place and the secret" "top-level" "$KEY_NAME" "R6"

# 96: the evidence files are in the commit (Req 6.72; task 26.4; R6). The
#     decision writes them into the folder step status writes and
#     status_upload uploads, once; elsewhere the comment links a file the
#     commit does not hold
EVIDENCE_DIR=''; reads_wf_good; EVIDENCE_DIR="$EVIDENCE_DIR_GOOD"
store_refused "R6 (task 26.4, k): rescan-lifecycle called without --evidence-dir fails naming lifecycle and the argument" "step 'lifecycle'" "$EVIDENCE_DIR_GOOD" "6.72" "R6"
EVIDENCE_DIR='--evidence-dir "$OUT/lifecycle/evidence"'; reads_wf_good; EVIDENCE_DIR="$EVIDENCE_DIR_GOOD"
store_refused "R6 (task 26.4, k): --evidence-dir naming a folder that is not committed fails naming lifecycle and the argument" "step 'lifecycle'" "$EVIDENCE_DIR_GOOD" "6.72" "R6"
EVIDENCE_DIR="$EVIDENCE_DIR_GOOD --evidence-dir \"\$OUT/lifecycle/evidence\""; reads_wf_good; EVIDENCE_DIR="$EVIDENCE_DIR_GOOD"
store_refused "R6 (task 26.4, k): --evidence-dir given twice (the last one wins) fails naming lifecycle and the argument" "step 'lifecycle'" "$EVIDENCE_DIR_GOOD" "6.72" "R6"

# 97: status-data hands on the commit it made (Req 6.72; task 26.4; R6): a
#     job output read from its step commit, which writes it after the commit
#     command, so a failed commit leaves it empty
DATA_OUTPUTS='    # no outputs'; reads_wf_good; DATA_OUTPUTS="$DATA_OUTPUTS_GOOD"
store_refused "R6 (task 26.4, l): a status-data without the output commit fails naming the job and the output" "job 'status-data'" "$COMMIT_OUTPUT_GOOD" "6.72" "R6"
DATA_OUTPUTS="    outputs:${NL}      commit: \${{ github.sha }}"; reads_wf_good; DATA_OUTPUTS="$DATA_OUTPUTS_GOOD"
store_refused "R6 (task 26.4, l): the output commit read from github.sha (a commit of main) fails naming the job and the output" "job 'status-data'" "$COMMIT_OUTPUT_GOOD" "6.72" "R6"
DATA_COMMIT_ID=status_commit; reads_wf_good; DATA_COMMIT_ID=commit
store_refused "R6 (task 26.4, l): the commit made by a step with another id (the output stays empty for ever) fails naming the job and the id" "job 'status-data'" "id: commit" "6.72" "R6"
COMMIT_LINE='true'; reads_wf_good; COMMIT_LINE="$COMMIT_LINE_GOOD"
store_refused "R6 (task 26.4, l): a step commit that does not write the output fails naming the job and the line" "job 'status-data'" "$COMMIT_LINE_GOOD" "6.72" "R6"
DATA_BRANCH_READ="$BRANCH_READ_GOOD${NL}${IND}$COMMIT_LINE_GOOD"; COMMIT_LINE='true'; reads_wf_good; DATA_BRANCH_READ="$BRANCH_READ_GOOD"; COMMIT_LINE="$COMMIT_LINE_GOOD"
store_refused "R6 (task 26.4, l): the output written before the commit command fails naming the job and the line" "job 'status-data'" "$COMMIT_LINE_GOOD" "6.72" "R6"

# 98: the job lifecycle-apply applies what was decided, with that commit (Req
#     6.72; task 26.4; R6). It also runs when the commit failed or was
#     skipped: the script then gets an empty commit, applies nothing and
#     names each action it did not apply
APPLY_JOB=removed; reads_wf_good; APPLY_JOB=present
store_refused "R6 (task 26.4, m): a workflow without the job lifecycle-apply fails naming it" "no job 'lifecycle-apply'" "6.72" "R6"
for needs in '    needs: rescan' '    needs: status-data' '    needs: [rescan, status-data, page]' '    # no needs'; do
  APPLY_NEEDS="$needs"; reads_wf_good; APPLY_NEEDS="$APPLY_NEEDS_GOOD"
  store_refused "R6 (task 26.4, m): a lifecycle-apply with '${needs#    }' fails naming the job and the two jobs it needs" "job 'lifecycle-apply'" "needs" "exactly rescan and status-data" "6.72" "R6"
done
for cond in "$APPLY_IF_GOOD && needs.status-data.result == 'success'" "always() && needs.status-data.result == 'success'" "needs.rescan.outputs.lifecycle == 'success'" 'always()'; do
  APPLY_IF="$cond"; reads_wf_good; APPLY_IF="$APPLY_IF_GOOD"
  store_refused "R6 (task 26.4, m): a lifecycle-apply with if: $cond fails naming the job and the condition" "job 'lifecycle-apply'" "not exactly '$APPLY_IF_GOOD'" "6.72" "R6"
done
for commit in '# no COMMIT' 'COMMIT: ${{ github.sha }}' 'COMMIT: ${{ needs.status-data.outputs.commit || github.sha }}'; do
  APPLY_COMMIT="$commit"; reads_wf_good; APPLY_COMMIT="$APPLY_COMMIT_GOOD"
  store_refused "R6 (task 26.4, m): the applying step with '$commit' under env: fails naming the job and the one source" "job 'lifecycle-apply'" "$APPLY_COMMIT_GOOD" "6.72" "R6"
done
for call in 'true' "${APPLY_CALL_GOOD/' "$COMMIT"'/}" "${APPLY_CALL_GOOD/'rc=$?'/true}"; do
  APPLY_CALL="$call"; reads_wf_good; APPLY_CALL="$APPLY_CALL_GOOD"
  store_refused "R6 (task 26.4, m): a lifecycle-apply that runs '$call' for the script's call fails naming the job and the command" "job 'lifecycle-apply'" "$APPLY_CALL_GOOD" "6.72" "R6"
done

# 99: lifecycle-apply holds the two permissions it needs and not the key (Req
#     6.71, 6.72; task 26.4; R6). Part (j) refuses the environment already;
#     that case is a guard
for perms in "    permissions:${NL}      contents: write${NL}      issues: write" "$APPLY_PERMISSIONS_GOOD${NL}      packages: write" "    permissions:${NL}      issues: write" '    permissions: write-all' '    # no permissions'; do
  APPLY_PERMISSIONS="$perms"; reads_wf_good; APPLY_PERMISSIONS="$APPLY_PERMISSIONS_GOOD"
  store_refused "R6 (task 26.4, n): a lifecycle-apply with '$(tr -s ' \n' ' ' <<<"$perms" | sed 's/^ //; s/ $//')' fails naming the job and the two permissions" "job 'lifecycle-apply'" "not exactly contents: read and issues: write" "6.72" "R6"
done
APPLY_PERMISSIONS="$APPLY_PERMISSIONS_GOOD${NL}    environment: status-data"; reads_wf_good; APPLY_PERMISSIONS="$APPLY_PERMISSIONS_GOOD"
store_refused "R6 (task 26.4, j): a lifecycle-apply in the environment status-data fails naming the job and the environment" "job 'lifecycle-apply' names the environment status-data" "R6"

# 100: nothing else applies a decision (Req 6.72; task 26.4; R6): one step
#      calls the script, and no run block closes or reopens an issue itself
OLD_APPLY=('      - name: issue lifecycle, applied' '        id: lifecycle_apply' "        if: always() && steps.lifecycle.outcome == 'success'" '        run: |' '          set -euo pipefail')
RESCAN_APPLY=("${OLD_APPLY[@]}" '          rc=0' "          $APPLY_CALL_GOOD"); reads_wf_good; RESCAN_APPLY=()
store_refused "R6 (task 26.4, o): a step of the rescan job calling scripts/lifecycle-apply.sh fails naming the step, its job and the script" "step 'lifecycle_apply' of job 'rescan'" "calls scripts/lifecycle-apply.sh" "6.72" "R6"
APPLY_MORE=('      - name: a second apply' '        id: second_apply' '        run: |' "          $APPLY_CALL_GOOD"); reads_wf_good; APPLY_MORE=()
store_refused "R6 (task 26.4, o): a second step of lifecycle-apply calling the script fails naming the step, its job and the script" "step 'second_apply' of job 'lifecycle-apply'" "calls scripts/lifecycle-apply.sh" "6.72" "R6"
for verb in close reopen; do
  RESCAN_APPLY=("${OLD_APPLY[@]}" "          gh issue $verb \"\$number\" --comment \"\$comment\" > /dev/null"); reads_wf_good; RESCAN_APPLY=()
  store_refused "R6 (task 26.4, o): step lifecycle_apply of the rescan job running gh issue $verb itself (the shape before the script) fails naming the step, its job and the command" "step 'lifecycle_apply' of job 'rescan'" "gh issue $verb" "6.72" "R6"
done
APPLY_MORE=('      - name: one more close' '        id: one_more_close' '        run: gh issue close 547'); reads_wf_good; APPLY_MORE=()
store_refused "R6 (task 26.4, o): a step of lifecycle-apply running gh issue close beside the script fails naming the step, its job and the command" "step 'one_more_close' of job 'lifecycle-apply'" "gh issue close" "6.72" "R6"

# 101: a failed apply makes the job red (Req 6.72; task 26.4; R6). The call
#      keeps the script's exit code in rc, so the step sets rc=0 before it
#      and ends with exit "$rc"
for end in 'true' 'exit 0' "$APPLY_EXIT_GOOD${NL}${IND}echo applied"; do
  APPLY_EXIT="$end"; reads_wf_good; APPLY_EXIT="$APPLY_EXIT_GOOD"
  store_refused "R6 (task 26.4, p): an applying step that ends with '${end//"$NL$IND"/; }' fails naming the job and the last command" "job 'lifecycle-apply'" "'$APPLY_EXIT_GOOD' as its last command" "6.72" "R6"
done
APPLY_RC='true'; reads_wf_good; APPLY_RC='rc=0'
store_refused "R6 (task 26.4, p): an applying step without rc=0 fails naming the job and the line" "job 'lifecycle-apply'" "the line 'rc=0' before its call" "6.72" "R6"
APPLY_RC='true'; APPLY_CALL="$APPLY_CALL_GOOD${NL}${IND}rc=0"; reads_wf_good; APPLY_RC='rc=0'; APPLY_CALL="$APPLY_CALL_GOOD"
store_refused "R6 (task 26.4, p): rc=0 only after the call (the failure is forgotten) fails naming the job and the line" "job 'lifecycle-apply'" "the line 'rc=0' before its call" "6.72" "R6"

# 102: the decided actions reach lifecycle-apply (Req 6.72; task 26.4; R6):
#      step lifecycle_upload uploads them after the decision, the job rescan
#      hands on that upload's outcome, and lifecycle-apply downloads them
#      before it applies them
RESCAN_OUTPUTS='    # no outputs'; reads_wf_good; RESCAN_OUTPUTS="$RESCAN_OUTPUTS_GOOD"
store_refused "R6 (task 26.4, q): a rescan without the output lifecycle (nothing is ever applied) fails naming the job and the output" "job 'rescan'" "$RESCAN_OUTPUT_GOOD" "6.72" "R6"
RESCAN_OUTPUTS="${RESCAN_OUTPUTS_GOOD/lifecycle_upload/lifecycle}"; reads_wf_good; RESCAN_OUTPUTS="$RESCAN_OUTPUTS_GOOD"
store_refused "R6 (task 26.4, q): the output read from step lifecycle (the job runs although the upload failed) fails naming the job and the output" "job 'rescan'" "$RESCAN_OUTPUT_GOOD" "6.72" "R6"
UPLOAD=(); reads_wf_good; UPLOAD=("${UPLOAD_GOOD[@]}")
store_refused "R6 (task 26.4, q): a rescan without the step lifecycle_upload fails naming the step" "no step 'lifecycle_upload'" "6.72" "R6"
UPLOAD=("${UPLOAD_GOOD[@]/name: lifecycle-actions/name: lifecycle}"); reads_wf_good; UPLOAD=("${UPLOAD_GOOD[@]}")
store_refused "R6 (task 26.4, q): the upload under another name fails naming the step and the name" "step 'lifecycle_upload'" "name: lifecycle-actions" "6.72" "R6"
UPLOAD=("${UPLOAD_GOOD[@]/upload-artifact/cache}"); reads_wf_good; UPLOAD=("${UPLOAD_GOOD[@]}")
store_refused "R6 (task 26.4, q): a step lifecycle_upload that uses another action fails naming the step and the action" "step 'lifecycle_upload'" "actions/upload-artifact" "6.72" "R6"
UPLOAD=(); UPLOAD_EARLY=("${UPLOAD_GOOD[@]}"); reads_wf_good; UPLOAD=("${UPLOAD_GOOD[@]}"); UPLOAD_EARLY=()
store_refused "R6 (task 26.4, q): the upload before the decision fails naming both steps" "step 'lifecycle_upload'" "after step 'lifecycle'" "6.72" "R6"
for cond in '        if: always()' '        # no if'; do
  UPLOAD=("${UPLOAD_GOOD[@]}"); UPLOAD[2]="$cond"; reads_wf_good; UPLOAD=("${UPLOAD_GOOD[@]}")
  store_refused "R6 (task 26.4, q): a step lifecycle_upload with '${cond#        }' fails naming the step and the condition" "step 'lifecycle_upload'" "$UPLOAD_IF_GOOD" "6.72" "R6"
done
download_refused() { # name; judges the variant DOWNLOAD and APPLY_MORE give, then restores them
  reads_wf_good; DOWNLOAD=("${DOWNLOAD_GOOD[@]}"); APPLY_MORE=()
  store_refused "R6 (task 26.4, q): $1 fails naming the job and the download" "job 'lifecycle-apply'" "actions/download-artifact" "name: lifecycle-actions" "path: lifecycle" "before" "6.72" "R6"
}
DOWNLOAD=(); download_refused "a lifecycle-apply that never downloads the decided actions"
DOWNLOAD=("${DOWNLOAD_GOOD[@]/name: lifecycle-actions/name: lifecycle}"); download_refused "the download of an artifact with another name"
DOWNLOAD=("${DOWNLOAD_GOOD[@]/path: lifecycle/path: actions}"); download_refused "the download into another folder"
DOWNLOAD=(); APPLY_MORE=("${DOWNLOAD_GOOD[@]}"); download_refused "the download after the script's call"

# 103: the new cve issues are filed by the tested script (Req 6.76; R12): a
#      shell loop over gh in the workflow is run by no test, and one refused
#      issue ended it with the rest unfiled. Step file_issues calls
#      scripts/file-cve-issues.sh on a line that ends '|| rc=$?', the step
#      holds no other '||', its run block ends with exit "$rc", and it holds
#      no gh issue create and no gh label create of its own. Each variant
#      breaks one of these; the loop and the label create stand beside the
#      good call, so only the last rule can refuse them
reads_wf_good
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R12: step file_issues calling the script, keeping rc and ending with exit \"\$rc\" passes" 0 "$rc" "$out"
FILE_MORE=('          gh label create cve --color B60205 --description "CVE tracked by the rescan cron" 2> /dev/null'
  '          jq -c '"'"'.[]'"'"' "$OUT/issues.json" | while read -r issue; do'
  '            gh issue create --title "$(jq -r .title <<<"$issue")" --body "$(jq -r .body <<<"$issue")"'
  '          done')
reads_wf_good; FILE_MORE=()
store_refused "R12: a step file_issues that still loops over gh issue create fails naming the step and the command" "step 'file_issues'" "gh issue create" "R12"
store_refused "R12: a step file_issues that creates a label itself fails naming the step and the command" "step 'file_issues'" "gh label create" "R12"
FILE_CALL="$FILE_CALL_GOOD || true"; reads_wf_good; FILE_CALL="$FILE_CALL_GOOD"
store_refused "R12: the script's call with '|| true' behind it fails naming the step and the '||'" "step 'file_issues'" "||" "R12"
FILE_CALL="${FILE_CALL_GOOD/'rc=$?'/true}"; reads_wf_good; FILE_CALL="$FILE_CALL_GOOD"
store_refused "R12: '|| true' in the place of '|| rc=\$?' (a refused issue ends green) fails naming the step and the '||'" "step 'file_issues'" "||" "R12"
FILE_APERTURE="$FILE_APERTURE_GOOD || aperture=HIGH"; reads_wf_good; FILE_APERTURE="$FILE_APERTURE_GOOD"
store_refused "R12: a second '||' in the step, on the read of the aperture, fails naming the step and the '||'" "step 'file_issues'" "||" "R12"
for end in 'true' "$FILE_EXIT_GOOD${NL}${IND}echo filed"; do
  FILE_EXIT="$end"; reads_wf_good; FILE_EXIT="$FILE_EXIT_GOOD"
  store_refused "R12: a step file_issues that ends with '${end//"$NL$IND"/; }' fails naming the step and the last command" "step 'file_issues'" "$FILE_EXIT_GOOD" "R12"
done
reads_wf_good
grep -vxF '        id: file_issues' "$SB/rescan.yml" > "$SB/no-file-issues.yml"
out=$("$LINT" "$SB/no-file-issues.yml" 2>&1); rc=$?
expect "a workflow without the step id file_issues is refused by name" 1 "$rc" "$out" "::error file=$SB/no-file-issues.yml::" 'no step with `id: file_issues`'

# 104: the scanner is asked before the decision (Req 6.78; R13; task 26.7).
#      A close on absence is graded only on the scanner's own answers, and a
#      close without one is held, so a workflow that stops asking closes
#      nothing as fixed and only an '::error::' line per held issue says so.
#      Step lifecycle_control, after step lifecycle_earlier and before step
#      lifecycle, runs cmd/rescan-lifecycle with --control-plan and then
#      scripts/control-check.sh with no '||'; step lifecycle reads the answers
#      with --control-dir naming the directory the check wrote into, and its
#      if: does not wait for the check to succeed: a red check is what it has
#      to hold on. (An if: without always() is refused by
#      scripts/lint-rescan-steps.sh, D1; one with always() beside a term about
#      the check passes that lint.) Each variant breaks one of these in the
#      good workflow, which passes
reads_wf_good
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "R13: step lifecycle_control asking before step lifecycle, which reads the answers from the same directory, passes" 0 "$rc" "$out"
CONTROL_PLACE=removed; reads_wf_good; CONTROL_PLACE=before-lifecycle
store_refused "R13: a workflow without the step lifecycle_control fails naming it" "lifecycle_control" "6.78" "R13"
CONTROL_PLACE=after-lifecycle; reads_wf_good; CONTROL_PLACE=before-lifecycle
store_refused "R13: step lifecycle_control behind step lifecycle (the decision reads no answer of the day) fails naming both steps" "step 'lifecycle_control'" "step 'lifecycle'" "6.78" "R13"
CONTROL_PLACE=before-earlier; reads_wf_good; CONTROL_PLACE=before-lifecycle
store_refused "R13: step lifecycle_control before step lifecycle_earlier (the documents are planned without the earlier attested reports) fails naming both steps" "step 'lifecycle_control'" "step 'lifecycle_earlier'" "6.78" "R13"
CONTROL_DIR=''; reads_wf_good; CONTROL_DIR="$CONTROL_DIR_GOOD"
store_refused "R13: step lifecycle without --control-dir fails naming the step and the argument" "step 'lifecycle'" "--control-dir" "6.78" "R13"
CONTROL_DIR='--control-dir "$OUT/lifecycle/answers"'; reads_wf_good; CONTROL_DIR="$CONTROL_DIR_GOOD"
store_refused "R13: step lifecycle reading another directory than the check writes into fails naming the step and the argument" "step 'lifecycle'" "--control-dir" "6.78" "R13"
CONTROL_CHECK="$CONTROL_CHECK_GOOD || true"; reads_wf_good; CONTROL_CHECK="$CONTROL_CHECK_GOOD"
store_refused "R13: the script's call with '|| true' behind it (a red check reads green) fails naming the step and the '||'" "step 'lifecycle_control'" "scripts/control-check.sh" "||" "6.78" "R13"
CONTROL_PLAN=''; reads_wf_good; CONTROL_PLAN="$CONTROL_PLAN_GOOD"
store_refused "R13: an asking step without --control-plan (no document is written to ask about) fails naming the step and the argument" "step 'lifecycle_control'" "--control-plan" "6.78" "R13"
CONTROL_ORDER=check-first; reads_wf_good; CONTROL_ORDER=plan-first
store_refused "R13: the documents written only after the script has asked fails naming the step, the argument and the script" "step 'lifecycle_control'" "--control-plan" "scripts/control-check.sh" "6.78" "R13"
for cond in "always() && steps.lifecycle_control.outcome == 'success'" 'always() && !failure()'; do
  LIFECYCLE_IF="$cond"; reads_wf_good; LIFECYCLE_IF="$LIFECYCLE_IF_GOOD"
  store_refused "R13: step lifecycle with if: $cond (skipped after a red check, so nothing is held or decided) fails naming the step and the condition" "step 'lifecycle'" "if:" "6.78" "R13"
done

# 105: the rescan fetches the status branch before it decides, and the record
#      of the versions seen is handed over and carried (Req 6.79, 6.47; R6,
#      R14; task 26.9, slice S10). Each variant is the real rescan.yml, which
#      passes (case 1), with one step edited: real_step_edit fails the case
#      when the step, or the text to replace, is not there exactly once
real_step_edit() { # name, step id, then: remove | after ID | sub OLD NEW...; writes $SB/rescan.yml
  local name="$1" msg; shift
  fresh
  if ! msg=$(python3 - "$REAL" "$SB/rescan.yml" "$@" 2>&1 <<'PY'
import re, sys
src, dst, sid, how, args = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5:]
lines = open(src).read().split("\n")
def block(sid):  # the first and the past-the-end line of the step with this id
    at = [i for i, l in enumerate(lines) if l == "        id: " + sid]
    if len(at) != 1:
        sys.exit(f"the real rescan.yml holds 'id: {sid}' {len(at)} time(s), wanted once")
    a = at[0]
    while not lines[a].startswith("      - "):
        a -= 1
    b = a + 1
    while b < len(lines) and (not lines[b].strip() or lines[b].startswith(("        ", "      #"))):
        b += 1
    return a, b
a, b = block(sid)
if how == "remove":
    del lines[a:b]
elif how == "after":
    step = lines[a:b]
    del lines[a:b]
    end = block(args[0])[1]
    lines[end:end] = step
else:
    text = "\n".join(lines[a:b]) + "\n"
    for old, new in zip(args[::2], args[1::2]):
        hits = [m.start() for m in re.finditer(re.escape(old), text)
                if not text[text.rfind("\n", 0, m.start()) + 1:].lstrip().startswith("#")]
        if len(hits) != 1:
            sys.exit(f"step {sid} holds {old!r} {len(hits)} time(s) outside comments, wanted once")
        text = text[:hits[0]] + new + text[hits[0] + len(old):]
    lines[a:b] = text[:-1].split("\n")
open(dst, "w").write("\n".join(lines))
PY
  ); then fail "$name" "$msg" "fix the edit in this case, the lint was not run on it"; return 1; fi
  if cmp -s "$REAL" "$SB/rescan.yml"; then fail "$name" "the variant is the real rescan.yml unchanged; fix the edit in this case, the lint was not run on it"; return 1; fi
}

name="R6 (S10): a rescan without the step status_store fails naming it"
real_step_edit "$name" status_store remove &&
  store_refused "$name" "status_store" "R6"
name="R6 (S10): step status_store behind step lifecycle (the decision has no record at hand) fails naming both steps"
real_step_edit "$name" status_store after lifecycle &&
  store_refused "$name" "step 'status_store'" "step 'lifecycle'" "R6"
name="R6 (S10): status_store's fetch with '|| store=absent' behind it fails naming the step, the command and the '||'"
real_step_edit "$name" status_store sub "$STORE_FETCH_GOOD" "$STORE_FETCH_GOOD || store=absent" &&
  store_refused "$name" "step 'status_store'" "$STORE_FETCH_GOOD" "||" "R6"
name="R6 (S10): step status_store with if: success() (no fetch after a red step) fails naming the step and always()"
real_step_edit "$name" status_store sub "        if: always()$NL" "        if: success()$NL" &&
  store_refused "$name" "step 'status_store'" "always()" "R6"
# the needle names status_previous as the subject of the line: rule (e)'s line
# about another step names status_previous too
name="R6 (S10): step status_previous fetching the status branch again fails naming the step and the script"
real_step_edit "$name" status_previous sub "$STATUS_READ_GOOD" "$STATUS_READ_GOOD$NL$IND$BRANCH_READ_GOOD$NL$IND$STORE_FETCH_GOOD" &&
  store_refused "$name" "lint-rescan-reads: step 'status_previous'" "scripts/status-branch.sh" "R6"
name="R6 (S10): step status_previous without its refusal of another word than present or absent fails naming the step and the line"
real_step_edit "$name" status_previous sub "$STORE_KNOWN" 'true' &&
  store_refused "$name" "step 'status_previous'" '[ "$STORE" = present ] || [ "$STORE" = absent ]' "R6"
# the output of a step that has not run yet where the lint reads it: empty
OTHER_STORE_ENV='STORE: ${{ steps.status_previous.outputs.store }}'
name="R6 (S10): step status_previous taking STORE from another expression than status_store's output fails naming the step and STORE"
real_step_edit "$name" status_previous sub "$STORE_ENV" "$OTHER_STORE_ENV" &&
  store_refused "$name" "step 'status_previous'" "STORE" "R6"
name="R6 (S10): step status_previous not handing on store= (the steps after it read an empty word) fails naming the step and the line"
real_step_edit "$name" status_previous sub 'echo "store=${STORE}"' 'true' &&
  store_refused "$name" "step 'status_previous'" "store=" "R6"

name="R14: step lifecycle without --seen-out (the day's record is never written) fails naming the step and the argument"
real_step_edit "$name" lifecycle sub "$SEEN_OUT" '' &&
  store_refused "$name" "step 'lifecycle'" "--seen-out" "R14"
OTHER_OUT='--seen-out "$OUT/lifecycle/seen-versions.json"'
name="R14: --seen-out into another folder than --evidence-dir names (not committed) fails naming the step and the argument"
real_step_edit "$name" lifecycle sub "$SEEN_OUT" "$OTHER_OUT" &&
  store_refused "$name" "step 'lifecycle'" "--seen-out" "R14"
name="R14: --seen-out given twice (the last one wins) fails naming the step and the argument"
real_step_edit "$name" lifecycle sub "$SEEN_OUT" "$SEEN_OUT $OTHER_OUT" &&
  store_refused "$name" "step 'lifecycle'" "--seen-out" "R14"
name="R14: --seen-previous written into the command, outside its guard, fails naming the step and the argument"
real_step_edit "$name" lifecycle sub "$SEEN_ARGS" '--seen-previous "$OUT/status/previous/seen-versions.json"' &&
  store_refused "$name" "step 'lifecycle'" "--seen-previous" "R14"
name="R14: the array of --seen-previous set without its guard (after a failed fetch too) fails naming the step and the argument"
real_step_edit "$name" lifecycle sub "$SEEN_GUARD" 'seen=(--seen-previous "$OUT/status/previous/seen-versions.json")' &&
  store_refused "$name" "step 'lifecycle'" "--seen-previous" "R14"
name="R14: step lifecycle taking STORE from another expression (no record handed over, every close held) fails naming the step and STORE"
real_step_edit "$name" lifecycle sub "$STORE_ENV" "$OTHER_STORE_ENV" &&
  store_refused "$name" "step 'lifecycle'" "STORE" "R14"
name="R14: the command of step lifecycle without the array of --seen-previous fails naming the step and the argument"
real_step_edit "$name" lifecycle sub "$SEEN_ARGS" '' &&
  store_refused "$name" "step 'lifecycle'" "--seen-previous" "R14"
name="R14: step status without the two lines that carry the record ('true' in their place) fails naming the step and the file"
real_step_edit "$name" status sub "$CARRY_MKDIR" 'true' "$CARRY_CP" 'true' &&
  store_refused "$name" "step 'status'" "seen-versions.json" "R14"
name="R14: step status without the whole block that carries the record fails naming the step and the file"
real_step_edit "$name" status sub "$IND$CARRY_IF$NL$IND  $CARRY_MKDIR$NL$IND  $CARRY_CP$NL${IND}fi$NL" '' &&
  store_refused "$name" "step 'status'" "seen-versions.json" "R14"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-rescan-reads tests passed"
