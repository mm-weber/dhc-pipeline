#!/usr/bin/env bash
# Tests for scripts/lint-release-steps.sh (Req 2.26): in the build workflow's
# release job the rule is the opposite of the rescan workflow's (review
# disposition D1, scripts/lint-rescan-steps.sh). A pushed digest whose
# release-time scan produced no report, or left a platform manifest
# unscanned, is signed by nothing, attested by nothing and carries no tag, so
# every step after the step whose id is `relscan` must keep GitHub's default
# step condition, success(): the fail-closed gate, the report attestations,
# the OpenVEX compilation, the signing and the tagging are all stopped by a
# failed scan. An `always()`, a `failure()`, a `!cancelled()` or a
# `success() ||` added to any of them would publish that digest anyway. The
# lint reads the workflow as YAML, finds the `relscan` step, and fails naming
# each later step whose condition escapes that default. Steps before the scan
# are the producers (metadata, build, manifest enumeration) and are not
# judged.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
LINT="$HERE/lint-release-steps.sh"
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
wf() { # writes $SB/build.yml: a release job made of the step lines given
  { printf 'name: build\non:\n  push:\n    branches: [main]\njobs:\n  release:\n    runs-on: ubuntu-latest\n    steps:\n'; printf '%s\n' "$@"; } > "$SB/build.yml"
}
fresh() { SB=$(mktemp -d); }

# 1: a step after the scan that escapes the default condition is named, with
#    the requirement it breaks, so the violation cannot pass unnoticed
fresh
wf '      - name: resolve the definition metadata' '        id: meta' '        run: true' \
   '      - name: build and push by digest' '        id: build' '        run: true' \
   '      - name: release-time scan of the pushed digest (Req 2.8)' '        id: relscan' '        run: true' \
   '      - name: sign and attest (Req 2.9)' '        if: always() && github.ref == '"'"'refs/heads/main'"'"'' '        run: true'
out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
expect "a release step that runs after a failure is refused by name" 1 "$rc" "$out" "sign and attest" "Req 2.26"


# 2: a workflow the lint cannot judge is a refusal, not a vacuous pass. A path
#    that is not there, a file that is not parseable YAML, and a release job in
#    which no step carries `id: relscan` each leave the lint without the
#    boundary Req 2.26 is measured from. Printing the success summary for any of
#    them would clear a release whose conditions were never read, and a Python
#    traceback is no refusal either: it cites no requirement and tells a
#    reviewer nothing to fix. So each input stops the lint by name, naming the
#    file and the requirement, and reports no step count it never judged.
report=""
accepted=0
fresh
wf '      - name: resolve the definition metadata' '        id: meta' '        run: true' \
   '      - name: build and push by digest' '        id: build' '        run: true'
printf '%s\n' ': this is not: valid yaml: [' > "$SB/broken.yml"
for shape in missing unparseable no-relscan; do
  case "$shape" in
    missing)     target="$SB/absent-build.yml" ;;
    unparseable) target="$SB/broken.yml" ;;
    no-relscan)  target="$SB/build.yml" ;;
  esac
  out=$("$LINT" "$target" 2>&1); rc=$?
  if [ "$rc" -eq 0 ]; then accepted=$((accepted+1)); fi
  if grep -qF -- "$target" <<<"$out"; then named_path=yes; else named_path=no; fi
  if grep -qF -- "Req 2.26" <<<"$out"; then named_req=yes; else named_req=no; fi
  if grep -qF -- "Traceback" <<<"$out"; then traced=present; else traced=none; fi
  if grep -qF -- "step(s) after the release-time scan" <<<"$out"; then summary=printed; else summary=absent; fi
  report="$report
$shape: exit $rc
$shape: names the path: $named_path
$shape: names Req 2.26: $named_req
$shape: traceback: $traced
$shape: success summary: $summary
$shape: said: $out"
done
# The exit slot carries how many of the three workflows the lint accepted: a
# boundary it cannot find must stop it every time, so that count is 0.
expect "a workflow it cannot judge is refused, never a vacuous pass" 0 "$accepted" "$report" \
  "missing: exit 1" \
  "missing: names the path: yes" \
  "missing: names Req 2.26: yes" \
  "missing: traceback: none" \
  "missing: success summary: absent" \
  "unparseable: exit 1" \
  "unparseable: names the path: yes" \
  "unparseable: names Req 2.26: yes" \
  "unparseable: traceback: none" \
  "unparseable: success summary: absent" \
  "no-relscan: exit 1" \
  "no-relscan: names the path: yes" \
  "no-relscan: names Req 2.26: yes" \
  "no-relscan: traceback: none" \
  "no-relscan: success summary: absent"

# 3 to 8 read a whole release job: a workflow-level block, the job's
# concurrency block, the step that installs crane, the tag step, the steps
# before the scan, and the changes job beside it, each given as text so a case
# can change one part and keep the others. The default parts are the release
# job as Req 2.33 to 2.36, 5.11 and 5.12 want it and the changes job as
# Req 5.14 wants it; release_wf with no arguments is a workflow the lint
# accepts.
GOOD_TOP=""
# The release group (Req 2.33, cluster 3.17b): per definition for runs on
# refs/heads/main, unique per run otherwise, so a pull request's leg never
# waits in, cancels or is cancelled from a definition's release queue.
# queue: max (cluster 3.17b F1): without it GitHub keeps one pending job per
# group, so a re-run of an older valkey leg cancels a newer valkey release
# waiting in the group, which then never tags; with it up to 100 wait in
# order (github/docs, data/reusables/actions/actions-group-concurrency.md).
conc() { # group, cancel-in-progress, [queue, max by default; empty leaves the key out]
  printf '    concurrency:\n      group: %s\n      cancel-in-progress: %s\n' "$1" "$2"
  [ -z "${3-max}" ] || printf '      queue: %s\n' "${3-max}"
}
MAIN_GROUP=$'${{ github.ref == \'refs/heads/main\' && format(\'release-{0}\', matrix.name) || format(\'build-{0}-{1}\', matrix.name, github.run_id) }}'
GOOD_CONC=$(conc "$MAIN_GROUP" false)$'\n'
GOOD_CRANE=$'      - name: install cosign and crane\n        if: github.ref == \'refs/heads/main\'\n        run: |\n          set -euo pipefail\n          scripts/install-tool.sh cosign "${RUNNER_TEMP}/bin"\n          scripts/install-tool.sh crane "${RUNNER_TEMP}/bin"\n'
TAG_IF=$'        if: github.ref == \'refs/heads/main\' && (github.event_name != \'schedule\' || steps.psd.outputs.publish == \'true\')\n'
TAG_ENV=$'        env:\n          IMAGE: ${{ steps.meta.outputs.image }}\n          DIGEST: ${{ steps.build.outputs.digest }}\n          TAGS: ${{ steps.meta.outputs.tags }}\n          NAME: ${{ matrix.name }}\n'
TAG_SHA=$'          RUN_SHA: ${{ github.sha }}\n'
TAG_NAME=$'      - name: apply definition-derived tags (Req 2.7, 2.9)\n'
GOOD_TAG="$TAG_NAME$TAG_IF$TAG_ENV$TAG_SHA"$'        run: scripts/apply-tags.sh\n'
# The steps before the scan, in the real job's order: the metadata, the
# build, on a pull request the start of the image the build loaded (Req 5.11,
# 5.12), the local registry, the platform manifests, on main the start of
# every platform the release pushed (Req 5.11, 5.12) and the scan.
STEP_META=$'      - name: resolve the definition metadata\n        id: meta\n        run: true\n'
STEP_BUILD=$'      - name: build and push by digest\n        id: build\n        run: true\n'
SMOKE_PR=$'      - name: start the image once, before it is scanned (Req 5.11, 5.12)\n        id: smoke\n        if: github.event_name == \'pull_request\'\n        env:\n          NAME: ${{ matrix.name }}\n          REF: ${{ steps.build.outputs.imageid }}\n        run: scripts/smoke.sh . "$NAME" "$REF" linux/amd64\n'
STEP_LOCALREG=$'      - name: local registry\n        id: localreg\n        if: github.event_name == \'pull_request\'\n        run: true\n'
# The manifests step's real condition: on main, and for the nightly only when
# the comparator kept its build. The release's start carries the same one.
REL_IF=$'        if: github.ref == \'refs/heads/main\' && (github.event_name != \'schedule\' || steps.psd.outputs.publish == \'true\')\n'
STEP_MANIFESTS=$'      - name: enumerate platform manifests\n        id: manifests\n'"$REL_IF"$'        run: true\n'
# The release's start: the pushed index by its digest, as the manifests step
# reads it, started on every platform the definition declares, each one even
# after another failed.
REL_REF='${{ steps.meta.outputs.image }}@${{ steps.build.outputs.digest }}'
REL_PLATFORMS=$'          PLATFORMS: ${{ steps.meta.outputs.platforms }}\n'
REL_RUN=$'        run: |\n          rc=0\n          for p in ${PLATFORMS//,/ }; do scripts/smoke.sh . "$NAME" "$REF" "$p" || rc=1; done\n          exit "$rc"\n'
SMOKE_REL=$'      - name: start every platform the release pushed once, before the release-time scan (Req 5.11, 5.12)\n        id: smokerel\n'"$REL_IF"$'        env:\n          NAME: ${{ matrix.name }}\n          REF: '"$REL_REF"$'\n'"$REL_PLATFORMS$REL_RUN"
STEP_RELSCAN=$'      - name: release-time scan of the pushed digest (Req 2.8)\n        id: relscan\n        run: true\n'
GOOD_STEPS="$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$STEP_MANIFESTS$SMOKE_REL$STEP_RELSCAN"
# The changes job ("affected definitions"), reduced to what Req 5.14 reads:
# its step detect, in whose pull_request branch the base's policy file is
# written with git show and the definitions whose smoke check differs
# (smoke_changed, scripts/definition-lib.sh) are added to names, as the
# accepted-risk files add theirs (Req 6.9).
DETECT_BASE=$'            git show "origin/${BASE_REF}:catalogue-policy.yaml" > "${RUNNER_TEMP}/base-policy.yaml"\n'
DETECT_SMOKE=$'            names="$names $(smoke_changed "${RUNNER_TEMP}/base-policy.yaml" catalogue-policy.yaml)"\n'
GOOD_CHANGES=$'  changes:\n    name: affected definitions\n    runs-on: ubuntu-latest\n    steps:\n      - id: detect\n        env:\n          EVENT: ${{ github.event_name }}\n          BASE_REF: ${{ github.base_ref }}\n        run: |\n          set -euo pipefail\n          . scripts/definition-lib.sh\n          names=""\n          if [ "$EVENT" = "pull_request" ]; then\n            git fetch --no-tags --depth=1 origin "$BASE_REF"\n            names=$(git diff --name-only "origin/${BASE_REF}...HEAD" -- image/ | cut -d/ -f2 | sort -u)\n'"$DETECT_BASE$DETECT_SMOKE"$'          fi\n          echo "names=$names" >> "$GITHUB_OUTPUT"\n'
release_wf() { # [top] [job concurrency] [crane step] [tag step] [crane step after the tag step] [steps before the scan, relscan included] [changes job]
  local top="${1-$GOOD_TOP}" conc="${2-$GOOD_CONC}" crane="${3-$GOOD_CRANE}" tag="${4-$GOOD_TAG}" late="${5-}" before="${6-$GOOD_STEPS}" changes="${7-$GOOD_CHANGES}"
  {
    printf 'name: build\non:\n  pull_request:\n  push:\n    branches: [main]\n  schedule:\n    - cron: "47 4 * * *"\n'
    printf '%s' "$top"
    printf 'jobs:\n'
    printf '%s' "$changes"
    printf '  release:\n    name: build ${{ matrix.name }}\n    runs-on: ubuntu-latest\n'
    printf '%s' "$conc"
    printf '    strategy:\n      fail-fast: false\n      matrix:\n        name: [valkey, grafana]\n    steps:\n'
    printf '%s' "$crane"
    printf '%s' "$before"
    printf '%s' "$tag"
    printf '%s' "$late"
  } > "$SB/build.yml"
}
# judge <shape> <wanted exit> <needles...>: runs the lint on $SB/build.yml,
# counts in $wrong an exit other than the one wanted, and adds to $report the
# exit and, for each needle, whether the lint's output names it
judge() {
  local shape="$1" want="$2"; shift 2
  local out rc n
  out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
  [ "$rc" -eq "$want" ] || wrong=$((wrong+1))
  report="$report
$shape: exit $rc"
  for n in "$@"; do
    if grep -qF -- "$n" <<<"$out"; then report="$report
$shape: names $n: yes"; else report="$report
$shape: names $n: no"; fi
  done
  report="$report
$shape: said: $out"
}

# 3: Req 2.33, no two runs tag one definition at once. The release job that
#    runs the definitions matrix carries a concurrency group that, for runs on
#    refs/heads/main, is keyed by the definition (matrix.name), so the 04:47
#    nightly, a merge to main, a dispatch and a re-run of one definition on
#    main queue behind each other, while the other definitions' legs go on.
#    Any other run (a pull request's leg above all) gets a group unique to the
#    run: GitHub keeps one waiting run per group, so a pull request's valkey
#    leg sharing release-valkey would queue behind a running valkey release
#    and could cancel a waiting one or be cancelled by it (cluster 3.17b).
#    cancel-in-progress stays false: a leg cancelled halfway through its tags
#    would leave them split, so the running leg always ends. Refused by name:
#    no group; a group that leaves out matrix.name, on the whole or on the
#    main branch side of the expression, which puts every definition in one
#    queue; a group a pull request shares with the release (plain
#    release-${{ matrix.name }}, which is what the shape before 3.17b was);
#    a main branch side unique per run, which lets the nightly and a merge to
#    main tag one definition at once; cancel-in-progress true; and a
#    workflow-level group, which queues or cancels whole runs, every
#    definition with them. The accepted shape says what it held.
#    Examples, held by the verdicts below: a pull request's valkey leg and the
#    04:47 nightly's valkey leg never share a group (pr-shares-release is
#    refused); the nightly and a merge to main do (main-side-per-run is
#    refused).
#    Cluster 3.17b (F1, F3, F9): the group carries queue: max, since without
#    it GitHub keeps one pending job per group and a re-run of an older
#    valkey leg cancels a newer valkey release waiting there, which never
#    tags (no-queue is refused by name); the side off refs/heads/main holds
#    matrix.name as well as github.run_id, since format('build-{0}',
#    github.run_id) puts every leg of one pull request in one group
#    (pr-side-no-name is refused); and a concurrency written as a plain
#    string is refused saying it must be a mapping with group,
#    cancel-in-progress and queue (string-form), not that it has no group.
report=""; wrong=0
fresh; release_wf
judge good 0 "Req 2.33"
fresh; release_wf "$GOOD_TOP" ""
judge no-group 1 "concurrency" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc 'release-${{ github.ref }}' false)"$'\n'
judge no-matrix-name 1 "matrix.name" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc $'${{ github.ref == \'refs/heads/main\' && \'release\' || format(\'build-{0}-{1}\', matrix.name, github.run_id) }}' false)"$'\n'
judge main-side-no-matrix-name 1 "matrix.name" "refs/heads/main" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc 'release-${{ matrix.name }}' false)"$'\n'
judge pr-shares-release 1 "pull request" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc $'${{ github.ref == \'refs/heads/main\' && format(\'release-{0}\', matrix.name) || format(\'release-{0}\', matrix.name) }}' false)"$'\n'
judge pr-side-is-release 1 "pull request" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc $'${{ github.ref == \'refs/heads/main\' && format(\'release-{0}-{1}\', matrix.name, github.run_id) || format(\'build-{0}-{1}\', matrix.name, github.run_id) }}' false)"$'\n'
judge main-side-per-run 1 "refs/heads/main" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc "$MAIN_GROUP" true)"$'\n'
judge cancel-in-progress 1 "cancel-in-progress" "Req 2.33"
fresh; release_wf $'concurrency:\n  group: build-${{ github.ref }}\n  cancel-in-progress: false\n'
judge workflow-level 1 "workflow-level" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc "$MAIN_GROUP" false "")"$'\n'
judge no-queue 1 "queue: max" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "$(conc $'${{ github.ref == \'refs/heads/main\' && format(\'release-{0}\', matrix.name) || format(\'build-{0}\', github.run_id) }}' false)"$'\n'
judge pr-side-no-name 1 "matrix.name" "Req 2.33"
fresh; release_wf "$GOOD_TOP" "    concurrency: $MAIN_GROUP"$'\n'
judge string-form 1 "concurrency must be a mapping with group, cancel-in-progress and queue" "Req 2.33"
# The exit slot carries how many shapes got an exit other than the one
# wanted (0 for the good shape, 1 for each of the others), so it is 0.
expect "the release job tags one definition at a time on main, a pull request's leg apart from it (Req 2.33)" 0 "$wrong" "$report" \
  "good: exit 0" "good: names Req 2.33: yes" \
  "no-group: exit 1" "no-group: names concurrency: yes" "no-group: names Req 2.33: yes" \
  "no-matrix-name: exit 1" "no-matrix-name: names matrix.name: yes" "no-matrix-name: names Req 2.33: yes" \
  "main-side-no-matrix-name: exit 1" "main-side-no-matrix-name: names matrix.name: yes" "main-side-no-matrix-name: names refs/heads/main: yes" "main-side-no-matrix-name: names Req 2.33: yes" \
  "pr-shares-release: exit 1" "pr-shares-release: names pull request: yes" "pr-shares-release: names Req 2.33: yes" \
  "pr-side-is-release: exit 1" "pr-side-is-release: names pull request: yes" "pr-side-is-release: names Req 2.33: yes" \
  "main-side-per-run: exit 1" "main-side-per-run: names refs/heads/main: yes" "main-side-per-run: names Req 2.33: yes" \
  "cancel-in-progress: exit 1" "cancel-in-progress: names cancel-in-progress: yes" "cancel-in-progress: names Req 2.33: yes" \
  "workflow-level: exit 1" "workflow-level: names workflow-level: yes" "workflow-level: names Req 2.33: yes" \
  "no-queue: exit 1" "no-queue: names queue: max: yes" "no-queue: names Req 2.33: yes" \
  "pr-side-no-name: exit 1" "pr-side-no-name: names matrix.name: yes" "pr-side-no-name: names Req 2.33: yes" \
  "string-form: exit 1" "string-form: names concurrency must be a mapping with group, cancel-in-progress and queue: yes" "string-form: names Req 2.33: yes"

# 4: Req 2.34 to 2.36 wired. The step "apply definition-derived tags" runs
#    exactly scripts/apply-tags.sh, which checks main's tip and moves the
#    tags one at a time with crane, each read back (scripts/apply-tags_test.sh
#    holds that behaviour). The step hands it IMAGE, DIGEST, TAGS, NAME and
#    RUN_SHA in env, RUN_SHA from github.sha (the commit the leg was built
#    from); the run line holds no expression, so nothing is spliced into the
#    shell. The step keeps its main-only condition, so no pull request moves
#    a tag, and crane is installed in the job before the step, since the
#    script calls it. The old inline body (docker buildx imagetools create
#    of every tag in one call, read back afterwards) is refused by name, and
#    so is a job with no tag step at all: a lint that cannot find the step
#    has held nothing about it.
#    Cluster 3.17b F9: the main condition is required, not merely present:
#    the condition is false whenever github.ref is not refs/heads/main, so
#    the existing github.ref == 'refs/heads/main' && (...) passes and a main
#    condition or-ed with anything is refused, written before or after it or
#    left open by && binding tighter than ||. And the env values are the
#    real step's: IMAGE from steps.meta.outputs.image, DIGEST from
#    steps.build.outputs.digest, TAGS from steps.meta.outputs.tags, NAME
#    from matrix.name; an empty value (TAGS: "") or a value from elsewhere
#    is refused by its name.
report=""; wrong=0
fresh; release_wf
judge good 0 "Req 2.34"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$TAG_NAME$TAG_IF$TAG_ENV$TAG_SHA"$'        run: |\n          set -euo pipefail\n          mapfile -t tags < <(printf \'%s\\n\' "$TAGS")\n          args=()\n          for t in "${tags[@]}"; do args+=(--tag "$t"); done\n          docker buildx imagetools create "${args[@]}" "${IMAGE}@${DIGEST}"\n'
judge inline-imagetools 1 "apply definition-derived tags" "scripts/apply-tags.sh"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$TAG_NAME$TAG_IF$TAG_ENV$TAG_SHA"$'        run: scripts/apply-tags.sh "${{ github.sha }}"\n'
judge expression-in-run 1 "apply definition-derived tags" "scripts/apply-tags.sh"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$TAG_NAME$TAG_IF$TAG_ENV"$'        run: scripts/apply-tags.sh\n'
judge no-run-sha 1 "RUN_SHA" "Req 2.34"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$TAG_NAME$TAG_IF$TAG_ENV"$'          RUN_SHA: ${{ github.event.after }}\n        run: scripts/apply-tags.sh\n'
judge run-sha-elsewhere 1 "RUN_SHA" "github.sha"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$TAG_NAME$TAG_ENV$TAG_SHA"$'        run: scripts/apply-tags.sh\n'
judge no-main-condition 1 "apply definition-derived tags" "refs/heads/main"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" $'      - name: install cosign\n        run: scripts/install-tool.sh cosign "${RUNNER_TEMP}/bin"\n'
judge no-crane 1 "crane" "apply definition-derived tags"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "" "$GOOD_TAG" "$GOOD_CRANE"
judge crane-after-the-step 1 "crane" "apply definition-derived tags"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" ""
judge no-tag-step 1 "apply definition-derived tags"
tag_with() { # if-line, env block: the tag step with RUN_SHA and the run line kept
  printf '%s' "$TAG_NAME$1$2$TAG_SHA"$'        run: scripts/apply-tags.sh\n'
}
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$(tag_with $'        if: github.ref == \'refs/heads/main\' || github.event_name == \'pull_request\'\n' "$TAG_ENV")"
judge main-or-after 1 "apply definition-derived tags" "refs/heads/main"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$(tag_with $'        if: github.event_name == \'pull_request\' || github.ref == \'refs/heads/main\'\n' "$TAG_ENV")"
judge main-or-before 1 "apply definition-derived tags" "refs/heads/main"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$(tag_with $'        if: github.ref == \'refs/heads/main\' && github.event_name != \'schedule\' || steps.psd.outputs.publish == \'true\'\n' "$TAG_ENV")"
judge main-and-then-or 1 "apply definition-derived tags" "refs/heads/main"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$(tag_with "$TAG_IF" "${TAG_ENV/'TAGS: ${{ steps.meta.outputs.tags }}'/'TAGS: ""'}")"
judge tags-empty 1 "TAGS" "Req 2.34"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$(tag_with "$TAG_IF" "${TAG_ENV/'IMAGE: ${{ steps.meta.outputs.image }}'/'IMAGE: ghcr.io/example/valkey'}")"
judge image-literal 1 "IMAGE" "Req 2.34"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$(tag_with "$TAG_IF" "${TAG_ENV/'DIGEST: ${{ steps.build.outputs.digest }}'/'DIGEST: ${{ steps.buildlocal.outputs.digest }}'}")"
judge digest-elsewhere 1 "DIGEST" "Req 2.34"
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$(tag_with "$TAG_IF" "${TAG_ENV/'NAME: ${{ matrix.name }}'/'NAME: ${{ github.ref_name }}'}")"
judge name-elsewhere 1 "NAME" "Req 2.34"
expect "the tag step runs scripts/apply-tags.sh with its env, on main, after crane (Req 2.34 to 2.36)" 0 "$wrong" "$report" \
  "good: exit 0" "good: names Req 2.34: yes" \
  "inline-imagetools: exit 1" "inline-imagetools: names apply definition-derived tags: yes" "inline-imagetools: names scripts/apply-tags.sh: yes" \
  "expression-in-run: exit 1" "expression-in-run: names apply definition-derived tags: yes" "expression-in-run: names scripts/apply-tags.sh: yes" \
  "no-run-sha: exit 1" "no-run-sha: names RUN_SHA: yes" "no-run-sha: names Req 2.34: yes" \
  "run-sha-elsewhere: exit 1" "run-sha-elsewhere: names RUN_SHA: yes" "run-sha-elsewhere: names github.sha: yes" \
  "no-main-condition: exit 1" "no-main-condition: names apply definition-derived tags: yes" "no-main-condition: names refs/heads/main: yes" \
  "no-crane: exit 1" "no-crane: names crane: yes" "no-crane: names apply definition-derived tags: yes" \
  "crane-after-the-step: exit 1" "crane-after-the-step: names crane: yes" "crane-after-the-step: names apply definition-derived tags: yes" \
  "no-tag-step: exit 1" "no-tag-step: names apply definition-derived tags: yes" \
  "main-or-after: exit 1" "main-or-after: names apply definition-derived tags: yes" "main-or-after: names refs/heads/main: yes" \
  "main-or-before: exit 1" "main-or-before: names apply definition-derived tags: yes" "main-or-before: names refs/heads/main: yes" \
  "main-and-then-or: exit 1" "main-and-then-or: names apply definition-derived tags: yes" "main-and-then-or: names refs/heads/main: yes" \
  "tags-empty: exit 1" "tags-empty: names TAGS: yes" "tags-empty: names Req 2.34: yes" \
  "image-literal: exit 1" "image-literal: names IMAGE: yes" "image-literal: names Req 2.34: yes" \
  "digest-elsewhere: exit 1" "digest-elsewhere: names DIGEST: yes" "digest-elsewhere: names Req 2.34: yes" \
  "name-elsewhere: exit 1" "name-elsewhere: names NAME: yes" "name-elsewhere: names Req 2.34: yes"

# 5: Req 5.11, 5.12, the pull request's start (task 17.5, slice 1.9). On a
#    pull request the release job starts the image its build loaded once,
#    before the local registry hands it to the scans, and holds it to the
#    text its definition's check declares (scripts/smoke.sh, held by
#    scripts/smoke_test.sh). The contract: a step with id smoke, after the
#    step with id build and before the step with id localreg; its condition
#    is exactly github.event_name == 'pull_request'; its env holds NAME
#    ${{ matrix.name }} and REF ${{ steps.build.outputs.imageid }}, the
#    image the build loaded, by its id, so docker can never pull a published
#    image of the same tag instead; its run is exactly
#    scripts/smoke.sh . "$NAME" "$REF" linux/amd64, no expression spliced
#    into the shell, and linux/amd64 because a pull request builds that
#    platform alone. A release job without the step is refused by name:
#    exit 1 and one ::error line naming smoke and Req 5.11, matched as a
#    line, so the two spread over the output do not count. The shape is
#    otherwise the accepted one of 3 and 4.
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$STEP_META$STEP_BUILD$STEP_LOCALREG$STEP_MANIFESTS$SMOKE_REL$STEP_RELSCAN"
out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
if grep -qE '^::error file=.*::lint-release-steps: .*smoke.*Req 5\.11' <<<"$out"; then named=yes; else named=no; fi
expect "a release job without the step smoke, the pull request's start, is refused by name (Req 5.11)" 1 "$rc" "$out
an ::error line names smoke and Req 5.11: $named" "an ::error line names smoke and Req 5.11: yes"

# 6: Req 5.11, 5.12, the pull request's start held to the contract of 5
#    (slice 1.9). A smoke step that deviates from it in exactly one way is
#    refused by name, each shape below on its own: exit 1 and exactly one
#    ::error line, which names smoke and ends with the requirement the
#    deviation breaks, matched as a line as in 5. Req 5.11, which image is
#    started, when and on which platform, for every shape but no-name;
#    Req 5.12 for no-name, since NAME picks the check whose text, its
#    ${VERSION} the definition's version, the start must print, and the
#    definition its failure names. The shapes, each a change of GOOD_STEPS:
#      after-localreg     the step after localreg: the local registry and the scans read an image nobody started
#      before-build       the step before build: there is no image to start yet
#      always             if: always(): it runs on every event, after a failed build too
#      no-condition       no if: it runs on main too, where the build loads no image
#      ref-from-tags      REF ${{ steps.meta.outputs.tags }}: docker may pull a published image of that tag, not the one built
#      no-name            no NAME in env: smoke.sh is handed no definition, so no check
#      expression-in-run  ${{ matrix.name }} spliced into the shell in place of "$NAME"
#      arm64              linux/arm64: a pull request builds and loads linux/amd64 alone
#    GOOD_STEPS itself is the shape 3 and 4 accept.
report=""; wrong=0
PR_IF=$'        if: github.event_name == \'pull_request\'\n'
PR_NAME=$'          NAME: ${{ matrix.name }}\n'
amd64=linux/amd64; arm64=linux/arm64
for shape in after-localreg before-build always no-condition ref-from-tags no-name expression-in-run arm64; do
  smoke=$SMOKE_PR; req=5.11
  case "$shape" in
    after-localreg)    before="$STEP_META$STEP_BUILD$STEP_LOCALREG$SMOKE_PR$STEP_MANIFESTS$SMOKE_REL$STEP_RELSCAN" ;;
    before-build)      before="$STEP_META$SMOKE_PR$STEP_BUILD$STEP_LOCALREG$STEP_MANIFESTS$SMOKE_REL$STEP_RELSCAN" ;;
    always)            smoke=${SMOKE_PR/"$PR_IF"/$'        if: always()\n'} ;;
    no-condition)      smoke=${SMOKE_PR/"$PR_IF"/} ;;
    ref-from-tags)     smoke=${SMOKE_PR/steps.build.outputs.imageid/steps.meta.outputs.tags} ;;
    no-name)           smoke=${SMOKE_PR/"$PR_NAME"/}; req=5.12 ;;
    expression-in-run) smoke=${SMOKE_PR/'"$NAME"'/'${{ matrix.name }}'} ;;
    arm64)             smoke=${SMOKE_PR/"$amd64"/"$arm64"} ;;
  esac
  case "$shape" in
    after-localreg|before-build) ;;
    *) before="$STEP_META$STEP_BUILD$smoke$STEP_LOCALREG$STEP_MANIFESTS$SMOKE_REL$STEP_RELSCAN" ;;
  esac
  fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$before"
  out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
  [ "$rc" -eq 1 ] || wrong=$((wrong+1))
  if grep -qE "^::error file=.*::lint-release-steps: .*smoke.*\(Req $req\)\$" <<<"$out"; then named=yes; else named=no; fi
  report="$report
$shape: exit $rc
$shape: ::error lines: $(grep -c '^::error' <<<"$out")
$shape: the line names smoke and Req $req: $named
$shape: said: $out"
done
# The exit slot carries how many shapes got an exit other than 1, so it is 0.
expect "a smoke step that deviates from the contract in one way is refused by name (Req 5.11, 5.12)" 0 "$wrong" "$report" \
  "after-localreg: exit 1" "after-localreg: ::error lines: 1" "after-localreg: the line names smoke and Req 5.11: yes" \
  "before-build: exit 1" "before-build: ::error lines: 1" "before-build: the line names smoke and Req 5.11: yes" \
  "always: exit 1" "always: ::error lines: 1" "always: the line names smoke and Req 5.11: yes" \
  "no-condition: exit 1" "no-condition: ::error lines: 1" "no-condition: the line names smoke and Req 5.11: yes" \
  "ref-from-tags: exit 1" "ref-from-tags: ::error lines: 1" "ref-from-tags: the line names smoke and Req 5.11: yes" \
  "no-name: exit 1" "no-name: ::error lines: 1" "no-name: the line names smoke and Req 5.12: yes" \
  "expression-in-run: exit 1" "expression-in-run: ::error lines: 1" "expression-in-run: the line names smoke and Req 5.11: yes" \
  "arm64: exit 1" "arm64: ::error lines: 1" "arm64: the line names smoke and Req 5.11: yes"

# 7: Req 5.11, 5.12, the release's start (task 17.5, slice 1.9). On main the
#    release job starts every platform the release pushed once, before the
#    release-time scan reads it. The contract: a step with id smokerel, after
#    the step with id manifests and before the step with id relscan; its
#    condition is the manifests step's, compared without blanks, so it runs
#    exactly when the release enumerates manifests, keeps the default
#    success(), and a nightly the comparator discards starts nothing; its env
#    holds NAME ${{ matrix.name }}, REF
#    ${{ steps.meta.outputs.image }}@${{ steps.build.outputs.digest }} (the
#    pushed index by its digest, as the manifests step reads it) and
#    PLATFORMS ${{ steps.meta.outputs.platforms }} (every platform the
#    definition declares, comma-separated); its run is exactly the three
#    lines of REL_RUN, so every platform is started even after one fails,
#    each named by smoke.sh, and the step fails if any did. A release job
#    whose smokerel step is missing or deviates from it in exactly one way is
#    refused by name, each shape below on its own: exit 1 and exactly one
#    ::error line, which names smokerel and ends with the requirement the
#    deviation breaks, matched as a line as in 6. Req 5.11 for every shape
#    but no-name, Req 5.12 for no-name. The shapes, each a change of
#    GOOD_STEPS:
#      no-step           no smokerel step: main signs and tags platforms nobody started
#      after-relscan     the step after relscan: the scan reads a digest nobody started
#      before-manifests  the step before manifests: the start comes before the release has read the pushed index
#      main-only         if: github.ref == 'refs/heads/main' alone: a nightly the comparator discards starts, and can fail on, a digest never published
#      ref-from-tags     REF ${{ steps.meta.outputs.tags }}: the tags still name the last release, so docker pulls an image this run never built
#      no-name           no NAME in env: smoke.sh is handed no definition, so no check
#      no-platforms      no PLATFORMS in env: the loop has nothing to start and the step passes
#      amd64-only        the run starts linux/amd64 alone: arm64 is tagged on main without ever being started
#      no-rc             the run without || rc=1: under bash -e the first platform that fails stops the loop, so the platforms after it are never started
#    GOOD_STEPS itself is the shape 3 and 4 accept.
report=""; wrong=0
for shape in no-step after-relscan before-manifests main-only ref-from-tags no-name no-platforms amd64-only no-rc; do
  rel=$SMOKE_REL; req=5.11
  case "$shape" in
    no-step)          before="$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$STEP_MANIFESTS$STEP_RELSCAN" ;;
    after-relscan)    before="$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$STEP_MANIFESTS$STEP_RELSCAN$SMOKE_REL" ;;
    before-manifests) before="$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$SMOKE_REL$STEP_MANIFESTS$STEP_RELSCAN" ;;
    main-only)        rel=${SMOKE_REL/"$REL_IF"/$'        if: github.ref == \'refs/heads/main\'\n'} ;;
    ref-from-tags)    rel=${SMOKE_REL/"$REL_REF"/'${{ steps.meta.outputs.tags }}'} ;;
    no-name)          rel=${SMOKE_REL/"$PR_NAME"/}; req=5.12 ;;
    no-platforms)     rel=${SMOKE_REL/"$REL_PLATFORMS"/} ;;
    amd64-only)       rel=${SMOKE_REL/"$REL_RUN"/$'        run: scripts/smoke.sh . "$NAME" "$REF" linux/amd64\n'} ;;
    no-rc)            rel=${SMOKE_REL/' || rc=1'/} ;;
  esac
  case "$shape" in
    no-step|after-relscan|before-manifests) ;;
    *) before="$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$STEP_MANIFESTS$rel$STEP_RELSCAN" ;;
  esac
  fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$before"
  out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
  [ "$rc" -eq 1 ] || wrong=$((wrong+1))
  if grep -qE "^::error file=.*::lint-release-steps: .*smokerel.*\(Req $req\)\$" <<<"$out"; then named=yes; else named=no; fi
  report="$report
$shape: exit $rc
$shape: ::error lines: $(grep -c '^::error' <<<"$out")
$shape: the line names smokerel and Req $req: $named
$shape: said: $out"
done
# The exit slot carries how many shapes got an exit other than 1, so it is 0.
expect "a release job whose smokerel step, the release's start, is missing or deviates from the contract in one way is refused by name (Req 5.11, 5.12)" 0 "$wrong" "$report" \
  "no-step: exit 1" "no-step: ::error lines: 1" "no-step: the line names smokerel and Req 5.11: yes" \
  "after-relscan: exit 1" "after-relscan: ::error lines: 1" "after-relscan: the line names smokerel and Req 5.11: yes" \
  "before-manifests: exit 1" "before-manifests: ::error lines: 1" "before-manifests: the line names smokerel and Req 5.11: yes" \
  "main-only: exit 1" "main-only: ::error lines: 1" "main-only: the line names smokerel and Req 5.11: yes" \
  "ref-from-tags: exit 1" "ref-from-tags: ::error lines: 1" "ref-from-tags: the line names smokerel and Req 5.11: yes" \
  "no-name: exit 1" "no-name: ::error lines: 1" "no-name: the line names smokerel and Req 5.12: yes" \
  "no-platforms: exit 1" "no-platforms: ::error lines: 1" "no-platforms: the line names smokerel and Req 5.11: yes" \
  "amd64-only: exit 1" "amd64-only: ::error lines: 1" "amd64-only: the line names smokerel and Req 5.11: yes" \
  "no-rc: exit 1" "no-rc: ::error lines: 1" "no-rc: the line names smokerel and Req 5.11: yes"

# 8: Req 5.14, a changed check builds its definition (task 17.5, slice 1.9).
#    On a pull request the changes job ("affected definitions") builds every
#    definition whose smoke check the pull request changed, as it builds the
#    image an accepted-risk file names (Req 6.9): in the pull_request branch
#    of its step detect, one line writes the base's policy file with
#    git show "origin/${BASE_REF}:catalogue-policy.yaml" into a file and one
#    adds $(smoke_changed <that file> catalogue-policy.yaml) to names
#    (scripts/definition-lib.sh, held by cases 45 to 47 of
#    definition-lib_test.sh). Without the second, a pull request that only
#    edits a check builds nothing, so a text the image never prints passes
#    review and is found at that image's next build, on main. A detect step
#    whose run lacks the smoke_changed line is refused by name: exit 1 and
#    exactly one ::error line, which names detect and ends with (Req 5.14),
#    matched as a line as in 6. The shape is otherwise the accepted one of 3
#    and 4.
changes=${GOOD_CHANGES/"$DETECT_SMOKE"/}
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$GOOD_STEPS" "$changes"
out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
if grep -qE '^::error file=.*::lint-release-steps: .*detect.*\(Req 5\.14\)$' <<<"$out"; then named=yes; else named=no; fi
expect "a detect step that does not build the definitions whose smoke check changed is refused by name (Req 5.14)" 1 "$rc" "$out
::error lines: $(grep -c '^::error' <<<"$out")
an ::error line names detect and ends (Req 5.14): $named" \
  "::error lines: 1" "an ::error line names detect and ends (Req 5.14): yes"

# 9: Req 5.14, the other line of 8 (task 17.5, slice 1.9). The smoke_changed
#    line reads the base's policy file from ${RUNNER_TEMP}/base-policy.yaml,
#    and the line before it is what writes it there, with
#    git show "origin/${BASE_REF}:catalogue-policy.yaml". Without that line
#    smoke_changed reads a base file nobody wrote, so it fails, or, with a
#    file left there from elsewhere, compares the head with the wrong base and
#    builds the wrong definitions. A detect step whose run keeps the
#    smoke_changed line but lacks the git show line is refused by name: exit
#    1 and exactly one ::error line, which names detect and ends with
#    (Req 5.14), matched as a line as in 6. The shape is otherwise the
#    accepted one of 3 and 4.
changes=${GOOD_CHANGES/"$DETECT_BASE"/}
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$GOOD_STEPS" "$changes"
out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
if grep -qE '^::error file=.*::lint-release-steps: .*detect.*\(Req 5\.14\)$' <<<"$out"; then named=yes; else named=no; fi
expect "a detect step that does not write the base's policy file smoke_changed reads is refused by name (Req 5.14)" 1 "$rc" "$out
::error lines: $(grep -c '^::error' <<<"$out")
an ::error line names detect and ends (Req 5.14): $named" \
  "::error lines: 1" "an ::error line names detect and ends (Req 5.14): yes"

# 10: Req 2.26, finding F48: continue-on-error is the other way past a failed
#    step. With the key set to true GitHub counts the failed step as passed,
#    so success() stays true for every step after it, although no condition
#    was touched. On the fail-closed gate, the step after the scan, that means
#    the gate finds an uncovered finding, exits 1, and the digest is signed,
#    attested and tagged all the same. The gate step here carries its real
#    condition, which keeps the default success(), so the key is the only
#    deviation; the shape is otherwise the accepted one of 3 and 4. It is
#    refused by name: exit 1 and exactly one ::error line, which names the
#    step and the key and ends with (F48, Req 2.26), matched as a line as
#    in 6.
GATE_COE=$'      - name: fail-closed release gate (Req 2.13)\n        if: github.ref == \'refs/heads/main\' && (github.event_name != \'schedule\' || steps.psd.outputs.publish == \'true\') && steps.meta.outputs.fail_closed == \'true\' && steps.relscan.outputs.uncovered != \'0\'\n        continue-on-error: true\n        run: exit 1\n'
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$GOOD_STEPS$GATE_COE"
out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
if grep -qE '^::error file=.*::lint-release-steps: .*fail-closed release gate.*continue-on-error.*\(F48, Req 2\.26\)$' <<<"$out"; then named=yes; else named=no; fi
expect "a fail-closed gate step with continue-on-error: true is refused by name (F48, Req 2.26)" 1 "$rc" "$out
::error lines: $(grep -c '^::error' <<<"$out")
an ::error line names the step and continue-on-error and ends (F48, Req 2.26): $named" \
  "::error lines: 1" "an ::error line names the step and continue-on-error and ends (F48, Req 2.26): yes"

# 11: Req 2.26, finding F48, the scan step itself. 10 covers the steps after
#    the scan; the same key on the step with id relscan opens the boundary
#    they are measured from. With continue-on-error: true a scan that fails,
#    having produced no report or left a platform manifest unscanned, counts
#    as passed, so success() stays true and no later step is stopped by it,
#    although every one of them keeps the default condition. The key is the
#    only deviation; the shape is otherwise the accepted one of 3 and 4. It is
#    refused by name: exit 1 and exactly one ::error line, which names the
#    scan step and the key and ends with (F48, Req 2.26), matched as a line as
#    in 6.
SCAN_COE=${STEP_RELSCAN/$'        id: relscan\n'/$'        id: relscan\n        continue-on-error: true\n'}
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$STEP_MANIFESTS$SMOKE_REL$SCAN_COE"
out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
if grep -qE '^::error file=.*::lint-release-steps: .*release-time scan of the pushed digest.*continue-on-error.*\(F48, Req 2\.26\)$' <<<"$out"; then named=yes; else named=no; fi
expect "a release-time scan step with continue-on-error: true is refused by name (F48, Req 2.26)" 1 "$rc" "$out
::error lines: $(grep -c '^::error' <<<"$out")
an ::error line names the scan step and continue-on-error and ends (F48, Req 2.26): $named" \
  "::error lines: 1" "an ::error line names the scan step and continue-on-error and ends (F48, Req 2.26): yes"

# 12: Req 5.11, finding F48, the release's start. 10 and 11 cover the scan and
#    the steps after it; the step with id smokerel stands before the scan, so
#    their rule does not judge it. With continue-on-error: true an image that
#    does not start on some platform counts as started, success() stays true,
#    and the digest is scanned, signed, attested and tagged all the same. The
#    key is the only deviation; the shape is otherwise the accepted one of 3
#    and 4. It is refused by name: exit 1 and exactly one ::error line, which
#    names smokerel and the key and ends with (F48, Req 5.11), matched as a
#    line as in 6.
REL_COE=${SMOKE_REL/$'        id: smokerel\n'/$'        id: smokerel\n        continue-on-error: true\n'}
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$STEP_MANIFESTS$REL_COE$STEP_RELSCAN"
out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
if grep -qE '^::error file=.*::lint-release-steps: .*smokerel.*continue-on-error.*\(F48, Req 5\.11\)$' <<<"$out"; then named=yes; else named=no; fi
expect "a smokerel step, the release's start, with continue-on-error: true is refused by name (F48, Req 5.11)" 1 "$rc" "$out
::error lines: $(grep -c '^::error' <<<"$out")
an ::error line names smokerel and continue-on-error and ends (F48, Req 5.11): $named" \
  "::error lines: 1" "an ::error line names smokerel and continue-on-error and ends (F48, Req 5.11): yes"

# coe_judge <shape> <wanted exit> <name the line must hold> <Req>: runs the
# lint on $SB/build.yml, counts in $wrong an exit other than the one wanted,
# and adds to $report the exit, the number of ::error lines and whether one
# line names the step and the key and ends with (F48, Req <Req>)
coe_judge() {
  local shape="$1" want="$2" step="$3" req="$4" out rc named
  out=$("$LINT" "$SB/build.yml" 2>&1); rc=$?
  [ "$rc" -eq "$want" ] || wrong=$((wrong+1))
  if grep -qE "^::error file=.*::lint-release-steps: .*$step.*continue-on-error.*\(F48, Req $req\)\$" <<<"$out"; then named=yes; else named=no; fi
  report="$report
$shape: exit $rc
$shape: ::error lines: $(grep -c '^::error' <<<"$out")
$shape: the line names the step, the key and Req $req: $named
$shape: said: $out"
}
# coe_wf <where> <value>: writes the accepted shape of 3 and 4, with the gate
# step after the scan, and the key with that value on one step: later (the
# gate), scan (relscan) or smokerel
coe_wf() {
  local key="        continue-on-error: $2"$'\n' gate="$GATE_COE" scan="$STEP_RELSCAN" rel="$SMOKE_REL"
  gate=${gate/$'        continue-on-error: true\n'/}
  case "$1" in
    later)    gate=${GATE_COE/$'        continue-on-error: true\n'/"$key"} ;;
    scan)     scan=${STEP_RELSCAN/$'        id: relscan\n'/$'        id: relscan\n'"$key"} ;;
    smokerel) rel=${SMOKE_REL/$'        id: smokerel\n'/$'        id: smokerel\n'"$key"} ;;
  esac
  fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "" "$STEP_META$STEP_BUILD$SMOKE_PR$STEP_LOCALREG$STEP_MANIFESTS$rel$scan$gate"
}

# 13: Req 2.26 and 5.11, finding F48, an expression as the value. GitHub
#    evaluates it when the job runs, so the lint cannot know that it is false:
#    this one is true on every nightly, and a lint that refused only the
#    literal true would let the nightly publish past a failed step. It is
#    refused on each of the three places 10 to 12 cover: a step after the
#    scan, the scan and smokerel. The key is the only deviation each time.
report=""; wrong=0
COE_EXPR=$'${{ github.event_name == \'schedule\' }}'
coe_wf later "$COE_EXPR";    coe_judge later 1 "fail-closed release gate" 2.26
coe_wf scan "$COE_EXPR";     coe_judge scan 1 "release-time scan of the pushed digest" 2.26
coe_wf smokerel "$COE_EXPR"; coe_judge smokerel 1 "smokerel" 5.11
# The exit slot carries how many shapes got an exit other than 1, so it is 0.
expect "continue-on-error with an expression is refused on a later step, the scan and smokerel (F48, Req 2.26, 5.11)" 0 "$wrong" "$report" \
  "later: exit 1" "later: ::error lines: 1" "later: the line names the step, the key and Req 2.26: yes" \
  "scan: exit 1" "scan: ::error lines: 1" "scan: the line names the step, the key and Req 2.26: yes" \
  "smokerel: exit 1" "smokerel: ::error lines: 1" "smokerel: the line names the step, the key and Req 5.11: yes"

# 14: Req 2.26, finding F48, the last step of the job. In 10 the key stands on
#    the step right after the scan, so a lint that judged only that one would
#    pass it. Here the gate and the tag step stand in between without the key,
#    and the last step carries it. It is refused by name.
report=""; wrong=0
LAST_COE=$'      - name: the last step of the release\n        if: github.ref == \'refs/heads/main\'\n        continue-on-error: true\n        run: true\n'
fresh; release_wf "$GOOD_TOP" "$GOOD_CONC" "$GOOD_CRANE" "$GOOD_TAG" "$LAST_COE" "$GOOD_STEPS${GATE_COE/$'        continue-on-error: true\n'/}"
coe_judge last 1 "the last step of the release" 2.26
expect "continue-on-error on the last step after the scan is refused, not only on the next one (F48, Req 2.26)" 0 "$wrong" "$report" \
  "last: exit 1" "last: ::error lines: 1" "last: the line names the step, the key and Req 2.26: yes"

# 15: Req 2.26 and 5.11, finding F48, the literal false. It is GitHub's own
#    default written out, so a failed step still stops the release. The rule
#    is about the value, not about the key being there: on each of the three
#    places the workflow is accepted, exit 0 and no ::error line.
report=""; wrong=0
for where in later scan smokerel; do
  coe_wf "$where" false; coe_judge "$where" 0 "" ""
  if grep -q 'continue-on-error: false' "$SB/build.yml"; then report="$report
$where: carries the key: yes"; fi
done
expect "continue-on-error: false is accepted on a later step, the scan and smokerel (F48, Req 2.26, 5.11)" 0 "$wrong" "$report" \
  "later: exit 0" "later: ::error lines: 0" "later: carries the key: yes" \
  "scan: exit 0" "scan: ::error lines: 0" "scan: carries the key: yes" \
  "smokerel: exit 0" "smokerel: ::error lines: 0" "smokerel: carries the key: yes"

echo
if [ "$FAILURES" -gt 0 ]; then echo "$FAILURES failure(s)"; exit 1; fi
echo "all lint-release-steps tests passed"
