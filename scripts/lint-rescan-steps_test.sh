#!/usr/bin/env bash
# Tests for scripts/lint-rescan-steps.sh (review disposition D1, 2026-09-09):
# in the rescan workflow, every step after the scan step declares its own
# condition with `always()`, so no daily assertion or publication is
# suspended by an unrelated earlier failure. The lint reads the workflow as
# YAML, finds the step whose id is `scan`, and fails naming each later step
# whose `if:` is missing or lacks `always()`. Steps before the scan are the
# producers (login, install, enumerate) and are not judged.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-rescan-steps.sh"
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
  { printf 'name: rescan\non:\n  schedule:\n    - cron: "17 6 * * *"\nconcurrency:\n  group: rescan\n  cancel-in-progress: false\njobs:\n  rescan:\n    runs-on: ubuntu-latest\n    steps:\n'; printf '%s\n' "$@"; } > "$SB/rescan.yml"
}
fresh() { SB=$(mktemp -d); }

# 1: every step after the scan carries always(): exit 0, counts named
fresh
wf '      - name: enumerate' '        run: true' \
   '      - name: scan' '        id: scan' '        run: true' \
   '      - name: invariants' '        if: always() && steps.scan.outcome == '"'"'success'"'"'' '        run: true' \
   '      - name: summary' '        if: always()' '        run: true'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "every later step conditioned on always(): exit 0" 0 "$rc" "$out" "2 step(s) after the scan"

# 2: a later step without an if: fails naming it
fresh
wf '      - name: scan' '        id: scan' '        run: true' \
   '      - name: authenticity signals' '        run: true' \
   '      - name: summary' '        if: always()' '        run: true'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a step without an if: is named" 1 "$rc" "$out" "authenticity signals" "always()"

# 3: an if: without always() fails naming it (a default-conditioned chain
#    silently inherits every earlier failure)
fresh
wf '      - name: scan' '        id: scan' '        run: true' \
   '      - name: posture' '        if: steps.scan.outcome == '"'"'success'"'"'' '        run: true'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "an if: lacking always() is named" 1 "$rc" "$out" "posture"

# 4: steps before the scan are producers and not judged
fresh
wf '      - name: log in' '        run: true' \
   '      - name: enumerate' '        run: true' \
   '      - name: scan' '        id: scan' '        run: true'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "producers before the scan are not judged" 0 "$rc" "$out" "0 step(s) after the scan"

# 5: no scan step at all is a refusal by name, not a vacuous pass
fresh
wf '      - name: enumerate' '        run: true' '      - name: summary' '        if: always()' '        run: true'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "no step with id scan is refused" 1 "$rc" "$out" "id: scan"

# 7: a second job is a publication too (the catalogue page, task 15.8): it
#    passes when its own if: carries always(), fails by name when it does not
#    or when it declares none; the scan job is found by its scan step
fresh; wf '      - name: scan' '        id: scan' '        run: true' \
   '      - name: summary' '        if: always()' '        run: true'
printf '  page:\n    needs: rescan\n    if: always() && needs.rescan.outputs.page == %s\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/deploy-pages@abc\n' "'true'" >> "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a second job conditioned on always() passes, counted" 0 "$rc" "$out" "1 step(s) after the scan" "1 other job(s) conditioned on always()"
fresh; wf '      - name: scan' '        id: scan' '        run: true'
printf '  page:\n    needs: rescan\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/deploy-pages@abc\n' >> "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a second job without if: fails naming it" 1 "$rc" "$out" "job 'page' declares no if: (it needs one containing always())"
fresh; wf '      - name: scan' '        id: scan' '        run: true'
printf '  page:\n    needs: rescan\n    if: needs.rescan.result == %s\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/deploy-pages@abc\n' "'success'" >> "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a second job whose if: lacks always() fails naming it" 1 "$rc" "$out" "job 'page' has if:" "without always()"
fresh; printf 'jobs:\n  a:\n    steps: []\n  b:\n    steps: []\n' > "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "no job has a scan step: refused by name" 1 "$rc" "$out" "no step with"

# 8: two overlapping rescans (the 06:17 schedule and a dispatch at 06:20) at
#    a month start both opened 'Catalogue status 2026-12', and the next day's
#    lookup refused the pair (review of PR B, finding 1). The workflow carries
#    a workflow-level concurrency group 'rescan' with cancel-in-progress false,
#    so the dispatch waits for the schedule; wf() writes that block, and each
#    case below takes it away or bends it
fresh; wf '      - name: scan' '        id: scan' '        run: true'
sed -i '/^concurrency:/,/^  cancel-in-progress:/d' "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a rescan.yml without a workflow-level concurrency group is refused" 1 "$rc" "$out" "concurrency" "group: rescan"
fresh; wf '      - name: scan' '        id: scan' '        run: true'
sed -i 's/^  cancel-in-progress: false$/  cancel-in-progress: true/' "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "cancel-in-progress true is refused by name" 1 "$rc" "$out" "cancel-in-progress"
fresh; wf '      - name: scan' '        id: scan' '        run: true'
sed -i 's/^  group: rescan$/  group: daily/' "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a concurrency group other than rescan is refused naming it" 1 "$rc" "$out" "daily" "group: rescan"
# 9: the status is built after a failed re-attestation, never after a
#    skipped or cancelled one (F71, Req 6.63). Step status_previous, the
#    first step of the status build (step status is keyed on its success,
#    held by scripts/lint-rescan-reads.sh R6), runs with exactly
#    if: always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')
#    Example: valkey@sha256:1a2b... fails its re-attestation with "compile";
#    the reattest step is red, and the status is still built from the
#    record, the failed digest keeping its last known clocks. A re-attestation
#    that did not run (its read of the cve issues failed) or was cancelled
#    wrote no record to build from. The rule is measured when the job holds
#    a step with id status_previous; a workflow without that id is refused by
#    scripts/lint-rescan-reads.sh. The good shape passes; today's shape
#    (success only), always() alone and an if: that lets a cancelled
#    re-attestation through each fail naming the step and the condition
STATUS_PREV_IF_GOOD="always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')"
status_wf() { # the status_previous step's if:
  wf '      - name: scan' '        id: scan' '        run: true' \
     '      - name: re-attest' '        id: reattest' "        if: always() && steps.scan.outcome == 'success'" '        run: true' \
     '      - name: previous status issue' '        id: status_previous' "        if: $1" '        run: true' \
     '      - name: catalogue status' '        id: status' "        if: always() && steps.status_previous.outcome == 'success'" '        run: true'
}
fresh; status_wf "$STATUS_PREV_IF_GOOD"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "status_previous runs after a successful or failed re-attestation: exit 0" 0 "$rc" "$out" "3 step(s) after the scan"
fresh; status_wf "always() && steps.reattest.outcome == 'success'"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "status_previous keyed on a successful re-attestation only (today's shape) fails naming it and the condition" 1 "$rc" "$out" "step 'previous status issue'" "$STATUS_PREV_IF_GOOD"
fresh; status_wf "always()"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "status_previous on always() alone (runs after a skipped re-attestation) fails naming it and the condition" 1 "$rc" "$out" "step 'previous status issue'" "$STATUS_PREV_IF_GOOD"
fresh; status_wf "always() && steps.reattest.outcome != 'skipped'"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "status_previous letting a cancelled re-attestation through fails naming it and the condition" 1 "$rc" "$out" "step 'previous status issue'" "$STATUS_PREV_IF_GOOD"

# 10: each attempt of a run uploads the catalogue page under a name of its
#    own. On 2026-12-11 rescan run 48740732431 was re-run twice, and both
#    times the job "publish the catalogue page" failed at actions/deploy-pages
#    with 'Multiple artifacts named "github-pages" were unexpectedly found for
#    this workflow run. Artifact count is 2' (then 3): every attempt uploads
#    into the same run, actions/upload-pages-artifact names its artifact
#    github-pages unless told otherwise, and deploy-pages refuses more than one
#    of a name. So a step of the scan's job that uses
#    actions/upload-pages-artifact gives a with: name: containing
#    ${{ github.run_attempt }}. Here the step gives a path and no name:, the
#    shape of that day, and fails naming the step and the missing expression
fresh
wf '      - name: scan' '        id: scan' '        run: true' \
   '      - name: upload the catalogue page' "        if: always() && steps.scan.outcome == 'success'" '        uses: actions/upload-pages-artifact@abc' '        with:' '          path: rescan-out/site'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a page upload without a name of its own per attempt is refused naming the step" 1 "$rc" "$out" "step 'upload the catalogue page'" "github.run_attempt"
# the same step with a name that is the run's and not the attempt's: run_id
# stays the same when a run is re-run, so the second attempt uploads the name
# a second time
printf '          name: github-pages-${{ github.run_id }}\n' >> "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a page upload named by the run and not by the attempt is refused naming the step and the name" 1 "$rc" "$out" "step 'upload the catalogue page'" 'github-pages-${{ github.run_id }}'

# 11: the deploy step takes the artifact's name from the scan's job and does
#    not compute it. GitHub's "Re-run failed jobs" can start the page job
#    alone in attempt 2: there github-pages-${{ github.run_attempt }} says
#    github-pages-2, while the rescan job uploaded github-pages-1 in attempt 1
#    and did not run again, so the deployment looks for an artifact nobody
#    uploaded. GitHub keeps the outputs of a job that is not run again, so a
#    step using actions/deploy-pages gives with: artifact_name: as exactly an
#    output of the scan's job, ${{ needs.<its id>.outputs.<key> }}. The rule is
#    measured when the scan's job uploads a page; case 7's workflows deploy
#    without an upload and are not judged. Here the upload is right, the output
#    is there, and the deploy step computes the name all the same
fresh
wf '      - name: scan' '        id: scan' '        run: true' \
   '      - name: upload the catalogue page' "        if: always() && steps.scan.outcome == 'success'" '        uses: actions/upload-pages-artifact@abc' '        with:' '          path: rescan-out/site' '          name: github-pages-${{ github.run_attempt }}'
sed -i 's/^    runs-on: ubuntu-latest$/&\n    outputs:\n      page_artifact: github-pages-${{ github.run_attempt }}/' "$SB/rescan.yml"
printf '  page:\n    needs: rescan\n    if: always() && needs.rescan.outputs.page_artifact != %s\n    runs-on: ubuntu-latest\n    steps:\n      - name: deploy the catalogue page\n        uses: actions/deploy-pages@abc\n        with:\n          artifact_name: github-pages-${{ github.run_attempt }}\n' "''" >> "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a deploy step that computes the artifact's name itself is refused naming the step and the scan job's outputs" 1 "$rc" "$out" "step 'deploy the catalogue page'" "needs.rescan.outputs"
# the same step without a with:, the shape of rescan.yml on 2026-12-11: the
# action then looks for github-pages, a name no attempt uploads any more
sed -i '/^  page:$/,$ { /^        with:$/d; /^          artifact_name:/d }' "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a deploy step without an artifact_name is refused naming the step" 1 "$rc" "$out" "step 'deploy the catalogue page'" "artifact_name"

# 12: the output the deploy step names carries the name the upload used. An
#    invented example: the upload says github-pages-${{ github.run_attempt }}
#    and the output github-page-${{ github.run_attempt }}, one letter lost. The
#    deploy step has the right form, and deploy-pages looks for an artifact
#    nobody uploaded, every day and not only on a re-run. An output the scan's
#    job does not declare is the same fault: GitHub hands over an empty text.
#    So the key is one of the job's outputs, and its text is the upload's
#    with: name:. Each fails naming the key; the first names both texts too
page_wf() { # the text of output page_artifact, the deploy step's artifact_name:
  wf '      - name: scan' '        id: scan' '        run: true' \
     '      - name: upload the catalogue page' "        if: always() && steps.scan.outcome == 'success'" '        uses: actions/upload-pages-artifact@abc' '        with:' '          path: rescan-out/site' '          name: github-pages-${{ github.run_attempt }}'
  sed -i "s/^    runs-on: ubuntu-latest\$/&\n    outputs:\n      page_artifact: $1/" "$SB/rescan.yml"
  printf '  page:\n    needs: rescan\n    if: always()\n    runs-on: ubuntu-latest\n    steps:\n      - name: deploy the catalogue page\n        uses: actions/deploy-pages@abc\n        with:\n          artifact_name: %s\n' "$2" >> "$SB/rescan.yml"
}
fresh; page_wf 'github-page-${{ github.run_attempt }}' '${{ needs.rescan.outputs.page_artifact }}'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "an output whose text is not the upload's name is refused naming the output and both texts" 1 "$rc" "$out" "page_artifact" 'github-page-${{ github.run_attempt }}' 'github-pages-${{ github.run_attempt }}'
fresh; page_wf 'github-pages-${{ github.run_attempt }}' '${{ needs.rescan.outputs.page_artefact }}'
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a deploy step naming an output the scan's job does not declare is refused naming it" 1 "$rc" "$out" "page_artefact"

# 13: a job whose deploy step takes the name from the scan's job lists that
#    job in its needs:. An invented example: the line needs: rescan is lost
#    from the page job. On GitHub needs.rescan is then empty, so the repo's own
#    page job, keyed on needs.rescan.outputs.page == 'true', is skipped every
#    day, and a skipped job is not red: the page grows old in silence. Fails
#    naming the job and the line it needs. A needs: that lists the scan's job
#    among others is as good and passes
fresh; page_wf 'github-pages-${{ github.run_attempt }}' '${{ needs.rescan.outputs.page_artifact }}'
sed -i '/^    needs: rescan$/d' "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a page job that does not need the scan's job is refused naming it" 1 "$rc" "$out" "job 'page'" "needs: rescan"
fresh; page_wf 'github-pages-${{ github.run_attempt }}' '${{ needs.rescan.outputs.page_artifact }}'
sed -i 's/^    needs: rescan$/    needs: [rescan, other]/' "$SB/rescan.yml"
printf '  other:\n    if: always()\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n' >> "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a page job that needs the scan's job among others passes" 0 "$rc" "$out" "2 other job(s) conditioned on always()"
# a job whose name only begins with the scan job's is another job: the names
# are compared whole, not searched as text
fresh; page_wf 'github-pages-${{ github.run_attempt }}' '${{ needs.rescan.outputs.page_artifact }}'
sed -i 's/^    needs: rescan$/    needs: rescan-other/' "$SB/rescan.yml"
printf '  rescan-other:\n    if: always()\n    runs-on: ubuntu-latest\n    steps:\n      - run: true\n' >> "$SB/rescan.yml"
out=$("$LINT" "$SB/rescan.yml" 2>&1); rc=$?
expect "a page job that needs only a job of a longer name is refused naming both" 1 "$rc" "$out" "job 'page'" "needs: rescan-other"

out=$("$LINT" "$HERE/../.github/workflows/rescan.yml" 2>&1); rc=$?
expect "the repo's rescan.yml passes the lint" 0 "$rc" "$out"

# 6: a missing or unparseable file is a refusal by name
out=$("$LINT" "$SB/nope.yml" 2>&1); rc=$?
expect "a missing workflow is refused" 1 "$rc" "$out" "nope.yml"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-rescan-steps tests passed"
