# Batch 6, read against main at b68ecea3 on 2026-12-18

Paths are relative to the tree export `/workspace/tmp/dhc-lows-reread-20261218/src` (main at b68ecea3). History is from `git -C /workspace/repos/dhc-pipeline/main` with explicit commits only (`f127ebf..b68ecea3`, 46 commits). Scratch runs are under `/workspace/tmp/dhc-lows-reread-20261218/scratch-6`, each on copies of the tree's files; no network was used, nothing was downloaded. The seven entries in `conductor/tracks/requirements-check_20261122/low-findings.md` differ from f127ebf's only by their added "Status 2026-12-08" line (compared by script), and no decision box is ticked.

## F47: The rescan's switch step cannot fail on a malformed switch
- **Status today:** still open. The step is byte for byte as at f127ebf, and run today on a malformed policy file it still exits 0 and writes empty switches.
- **Evidence today:**
  - `.github/workflows/rescan.yml:160-161` (was :142-143): `# reader (Req 7.7): a malformed switch fails here by name (D3).`
  - `rescan.yml:165-167` (was :147-149): `set -euo pipefail`, then `echo "page=$(scripts/release-policy.sh . page)" >> "$GITHUB_OUTPUT"` and the same for `provenance`. The eight lines from the comment on are identical to f127ebf's (compared by script).
  - `rescan.yml:123` (was :105): `shell: bash {0}`, so the step's own `set` line is its whole error mode.
  - `rescan.yml:1259` (was :1235), the page upload: `if: always() && steps.status.outcome == 'success' && steps.switches.outputs.page == 'true'`.
  - `rescan.yml:1468` (was :1434), the page job: `if: always() && needs.rescan.outputs.page == 'true' && needs.rescan.outputs.generated != ''`.
  - `rescan.yml:1022-1027` (was :998-1003): `if [ "$MODE" = off ]; then` ... `check=report` / `[ "$MODE" = required ] && check=require`. An empty mode gives `report`.
  - `rescan.yml:1197-1198` (was :1173-1174): `if [ "$PROVENANCE_MODE" = off ] || [ -s "$OUT/provenance.tsv" ]; then` / `provenance=(--provenance-mode "$PROVENANCE_MODE" --provenance "$OUT/provenance.tsv")`.
  - `triage/rescan/cmd/rescan-status/main.go:256-257` (unchanged): `if *provenanceFile != "" && *provenanceMode == "" {` / `fatal("--provenance needs --provenance-mode: ...`. So the status step is the one that fails.
  - `rescan.yml:1371` (was :1337): the summary prints `mode ${{ steps.switches.outputs.provenance || 'not read' }}`.
  - `.github/workflows/validate.yml:194-195` (was :139-140): `- name: release switches well-formed (Req 2.13, 2.14, 2.17, 7.7)` / `run: scripts/release-policy.sh . check`.
  - `docs/lanes.md:815` (was :803), the same text: "The intent (review D3) is that a malformed switch fails here by name; today it does not: ... recorded as an open item."
  - `catalogue-policy.yaml:38` (was :37) `page: true` and :59 (was :58) `provenance: report`.
- **Changed since 2026-12-08:** nothing that bears on it.
  - `rescan.yml` was touched by #500 (00ca2968, "the log and feed addresses taken from the policy file"), #512 (636facb1), #524 (dd09a49a, "a re-run of the rescan publishes the catalogue page"), #545 (4dc48013) and #557 (766d8774). None changed the switch step. #500 added 12 lines above it (the comment on the top-level `env` block and `GRYPE_DB_UPDATE_URL`) and #524 added 6 (the `page_artifact` output), so the step moved down 18 lines.
  - #524 changed the page path around the switch: the upload is named per attempt (`rescan.yml:1262-1264`) and the deploy step takes `artifact_name: ${{ needs.rescan.outputs.page_artifact }}` (:1481-1482). The page job's condition at :1468 still keys on `needs.rescan.outputs.page == 'true'`, so an empty switch still skips the upload and the page job with the run green.
  - #524 also gave `scripts/lint-rescan-steps.sh` rules for the upload and deploy steps (its header :41-61). None reads the switch step.
  - `scripts/release-policy.sh` and `main.go`: no commit.
- **Options:**
  1. Doable as written. The step is `rescan.yml:162-167`. The shape it asks for is already used in the same repository: `build.yml:284`, :285, :289 and :310 read four values through the same reader as plain assignments (`fail_closed=$(scripts/release-policy.sh . fail-closed)`) in step `meta`, which starts with `set -euo pipefail` at :275. Both test homes exist and run in validate: `scripts/lint-rescan-steps.sh` (`validate.yml:203`, was :148) and `scripts/lint-rescan-reads.sh` (`validate.yml:232`, was :177). Both pass on today's `rescan.yml` (run in scratch, exit 0 each), and neither names the switch step (grep for `switches` in both: no hit). `lint-rescan-reads.sh` already holds one read "as the exact assignment after a 'set -e...' line" (its rule R6 for the status issue read), a precedent for the check. Cost: `rescan.yml`, one lint and its suite, and `docs/lanes.md:815`, which says "today it does not": 4 files.
  2. Doable. The comment is `rescan.yml:160-161`; the lanes line the option names as :755 is `docs/lanes.md:815` today and already says it. Cost: 1 file.
  3. Doable, nothing to do. Its premise holds at `validate.yml:194-195`.
- **New since 2026-12-08:** nothing that repeats or covers it.
  - The rescan still does not run the schema lint: the only calls of `release-policy.sh` in `rescan.yml` are :166-167. The schema still admits a bare boolean for both keys and leaves the spelling to the reader (`catalogue-policy.schema.yaml:17-19`, :32 `page: bool()`, :37 `provenance: enum('off', 'report', 'required', False)`, lines unchanged).
  - No live evidence of a malformed switch reaching a rescan (`docs/live-evidence.md:232` row 7.7, :211 row 6.61).
- **Example today:** Made up: someone with the admin bypass merges `page: yes` and `provenance: reprot` into the policy file; this was run on a copy, not seen live.
  - The reader prints its two `::error` lines, the step exits 0 and writes `page=` and `provenance=`.
  - Only `page: True`: the step exits 0 and writes `page=` and `provenance=report`. By `rescan.yml:1259` and :1468 the upload and the page job are then skipped and nothing else fails.
  - Nearest real event, a well-formed off: drill 16.13, run 41311884446 of 2026-11-01, the page job skipped and the served page left with the previous day's data (`catalogue-policy.yaml:34-37`).
- **Run or read:** run. In `scratch-6/f47`: the tree's `scripts/release-policy.sh`, the tree's policy file, and `step.sh` holding `rescan.yml:165-167` without indentation.
  - Unaltered policy: `GITHUB_OUTPUT=out0 bash step.sh` printed `exit=0`, `page=true`, `provenance=report`.
  - Line 38 changed to `page: yes` and line 59 to `provenance: reprot` (`diff` shows the two lines): the step printed
    ```
    ::error file=catalogue-policy.yaml::release-policy: page is 'yes'; write exactly true or false, unquoted (...)
    ::error file=catalogue-policy.yaml::release-policy: provenance is 'reprot'; write exactly off, report or required, unquoted (...)
    exit=0
    page=$
    provenance=$
    ```
  - Option 1's shape (`page=$(scripts/release-policy.sh . page)` on its own line, then the echo) on the altered policy: the first `::error` line, `exit=2`, no output file written.
  - `bash scripts/release-policy.sh . check` on the altered policy: `exit=2`.
  - Only `page: True`: the `::error` line for page, `exit=0`, `page=`, `provenance=report`.
  - `bash scripts/lint-rescan-steps.sh .github/workflows/rescan.yml` and `bash scripts/lint-rescan-reads.sh .github/workflows/rescan.yml` on a copy of today's workflow: `exit=0` each (the first printed "30 step(s) after the scan and 1 other job(s) conditioned on always() ...").
- **Not checked:**
  - No real rescan with a malformed switch.
  - Whether GitHub shows the reader's `::error` lines as annotations on a step that ends green.
  - The downstream chain (report mode, then the status step failing at `main.go:256-257`) is read, not run.

## F48: The release-step lint does not see continue-on-error
- **Status today:** still open. The lint still reads only `if:` on the steps after `relscan`; #531 added three more rules to it, none for `continue-on-error`, and run today it accepts the key on the scan step, on the gate step and on the new start step before the scan.
- **Evidence today:**
  - `scripts/lint-release-steps.sh:128` (was :77): `ESCAPES = ("always()", "failure()", "!cancelled()", "success() ||")`. The loop at :130-135 reads only `cond = str(s.get("if") or "")` (:133, was :82).
  - `continue-on-error` has no hit in `scripts/lint-release-steps.sh` or `scripts/lint-release-steps_test.sh` (grep).
  - `.github/workflows/build.yml:1261-1262` (was :1146-1147): `- name: release-time scan of the pushed digest (Req 2.8)` / `id: relscan`. The lint counts 9 steps after it, as on 2026-12-08. grep finds the key in `build.yml` only at :827 and :887 (was :776 and :833), the pull request's evidence steps.
  - `build.yml:1294`: `- name: fail-closed release gate (Req 2.13)`, ending in `exit 1` at :1322 (was :1207).
  - `build.yml:1328-1341`: the step "attest each platform manifest's scan report (Req 2.9)" sets `report="trivy-${m#sha256:}.json"` (:1337) and runs `scripts/convert-vuln-report.sh "$report" "vuln-${m#sha256:}.json"` (:1341). Before #536 this line was `trivy convert --format cosign-vuln ...` (:1223 at f127ebf).
  - `scripts/convert-vuln-report.sh:16` `set -euo pipefail` and :39-40 `trivy convert --format cosign-vuln --output "$OUT" --config "" --ignorefile "" --ignore-policy "" --severity "$APERTURE" "$REPORT"`. The data dependency on the report file now runs through this script.
- **Changed since 2026-12-08:**
  - #531 (a723e16d, "every image started once before it is published") changed the lint and its suite: rules for the pull request's start (id `smoke`), the release's start (id `smokerel`) and the `detect` step (lint header :50-99, code :233-289). None reads `continue-on-error`. The suite went from 309 to 535 lines.
  - #531 inserted the step `smokerel` before the scan (`build.yml:1244-1253`) and `smoke` on the pull request side (:529-535).
  - #536 (0806c424, "Trivy starts with nothing of its own ...") moved the conversion into `scripts/convert-vuln-report.sh`, as quoted above.
  - `build.yml` was also touched by #500, #507, #533 and #535; none of them changed the steps from `relscan` on in a way that bears on this.
- **Options:**
  1. Doable as written. The loop is `lint-release-steps.sh:130-135`; the suite has no case with the key. Code that already reads the key exists elsewhere: `scripts/lint-pins.sh:1075-1076` (`coe = scalar(step, "continue-on-error")`, for the npm audit step). With one change worth deciding: the rule could also cover `smokerel`, which the lint now holds "to its contract whole" in position, condition, env and run, but where the key also passes (run below). Cost: the lint and its suite, 2 files; 3 if `docs/live-evidence.md:91`, which describes the lint by its four `if:` forms, is kept exact.
  2. Doable, nothing to do. The data dependency stands behind the attest step (`build.yml:1337`, :1341), not behind the gate step (:1294-1322) and not behind `smokerel`.
- **New since 2026-12-08:**
  - A new place with the same gap: `smokerel`. Its comment says "A failure stops the job here, before the release-time scan, as the fail-closed gate stops a release (Req 2.13): nothing is scanned, signed, attested or tagged" (`build.yml:1241-1243`). With `continue-on-error: true` on it the lint exits 0 (run below), and `relscan` after it keeps the default `success()`, which a step with `continue-on-error` does not make false.
  - The same holds for `smoke` on the pull request side (`build.yml:530`): its comment at :525-528 says the scans after it are skipped after a failed start.
  - No new check covers the key.
- **Example today:** Made up: a later change adds `continue-on-error: true` to a release step; this was run on copies of today's workflow, no such key sits on these steps at b68ecea3.
  - (a) After `build.yml:1262`, on the scan step: the lint exits 0.
  - (b) After `build.yml:1294`, on the fail-closed gate: the lint exits 0. The gate's `exit 1` (:1322) would no longer stop the steps after it, and their report files exist because the scan succeeded, so no data dependency stands behind the gate step.
  - (c) After `build.yml:1245` (`id: smokerel`): the lint exits 0. A platform that fails to start would then be scanned, signed, attested and tagged.
  - (d) After `build.yml:530` (`id: smoke`): the lint exits 0.
- **Run or read:** run. In `scratch-6/f48`: `bash lint-release-steps.sh <file>` on `build.yml` (unaltered) and four copies, each with one line added (`diff` shows only that line). Each run printed the six all-green lines, the first being `lint-release-steps: 9 step(s) after the release-time scan keep the default success() condition; ...`, and `exit=0`. The suite `scripts/lint-release-steps_test.sh`, run on a copy: 9 `ok` lines, 0 `FAIL`, "all lint-release-steps tests passed", exit 0.
- **Not checked:**
  - Whether a failed scan can leave behind a report file that `trivy convert` accepts (`scripts/scan-image.sh` was not read for this).
  - No workflow run; the consequences in (b) and (c) are read, not run.

## F45: Two publish reasons publish without showing what changed in the package set
- **Status today:** still open. The script and its suite have no commit since f127ebf, the three build steps around it are identical, and run today the two reasons still end the script with one line and no diff.
- **Evidence today:**
  - `scripts/package-set-diff.sh:128-133` (unchanged): `different()` does `emit verdict different`, `emit reason "$1"`, one `echo`, `exit 0`.
  - :152-155 calls it for `platform-set-differs`, before the loop over platforms.
  - :174-177 calls it for `attestation-unreadable` inside that loop (:159-189), so the first unreadable platform ends the script.
  - :183-187: the diff is printed only in the else branch of the per-platform compare.
  - :38-43: "... all publish (Req 2.16), with the reason named."
  - `.github/workflows/build.yml:457-460` (was :432-435): the script's output is the summary's content (`| tee -a "$GITHUB_STEP_SUMMARY"`).
  - `build.yml:472-477` (was :447-453): `- id: build`, comment "On the gha cache this build is a replay of the local one above."; the compared build is `- id: buildlocal` at :400 (was :375). Both use `docker/build-push-action@10e90e36... # v6.19.2` (:403 and :479).
  - Req 2.16 is at `.specs/dhc-catalogue-mvp/requirements.md:152` (was :130, the same sentence): "... SHALL report in its job summary its package-set difference against any published digest carrying that tag."
- **Changed since 2026-12-08:** nothing that bears on it. `scripts/package-set-diff.sh` and `scripts/package-set-diff_test.sh`: no commit. `build.yml` was touched by #500, #507, #531, #533, #535 and #536; parsed as YAML, the steps `buildlocal`, `psd` and `build` are identical at f127ebf and b68ecea3 (compared by script). The lines moved down 25: 12 from #500 (top-level `env` comment and `GRYPE_DB_UPDATE_URL`) and 13 from #531 (the `smoke_changed` lines of the `detect` step).
- **Options:**
  1. Doable, nothing to do.
  2. Doable as written. The two places are :152-155 and :174-177. The suite (300 lines, 31 `ok` lines today) already stubs docker and cosign. Cost: the script and its suite, 2 files.
  3. Doable. The sentence is at `requirements.md:152`. Cost: 1 file, 2 if the script header at :38-43 is aligned.
- **New since 2026-12-08:** nothing. No new place repeats the promise; `docs/lanes.md:592` and `docs/user-manual.md:3528` name the reasons and say nothing of a diff.
- **Example today:** real, by the repository's own record. `.specs/dhc-catalogue-mvp/design.md:365-370` (was :319-326): from 2026-09-02 to 2026-09-08 "every nightly rebuild published every definition", because the comparator "read 'cosign: command not found' as `attestation-unreadable`". Each of those publishes named the reason and showed no package-set difference. A missing tool is exit 2 since then (script :68-73). A second recorded case of the reason, measured: `data/cosign-bundle-coexistence-2026-11-11.md:58-60`, a digest released with a provenance bundle beside it, where cosign 2.6.5 "answers `different attestation-unreadable`, and publish-on-change republishes every time".
- **Run or read:** run. In `scratch-6/f45`, the tree's script with my own docker and cosign stubs first on PATH (the stub shapes of the suite's `fresh()`), a published index of linux/amd64 and linux/arm64, published set `busybox@1.37.0-r30`, rebuilt set `busybox@1.37.0-r31`:
  `PATH="$PWD/bin:$PATH" STUB_INDEX=$PWD/index.json STUB_ATT_DIR=$PWD/att PACKAGE_SET_DIFF_ROOT=$PWD bash scripts/package-set-diff.sh hardened-app ghcr.io/acme/dhc/hardened-app:0.1.0-alpine3.23 - verdict linux/amd64=local-amd64.cdx.json [linux/arm64=local-arm64.cdx.json]`
  - Control, both readable: a unified diff for each platform, exit 0, `reason=package-set-differs`.
  - A, the rebuild has linux/amd64 only: `package-set-diff: hardened-app: DIFFERENT (platform-set-differs): rebuilt [linux/amd64] vs published [linux/amd64,linux/arm64]`, exit 0, no diff, though amd64 is on both sides.
  - B, amd64 unreadable, arm64 readable and different: `package-set-diff: hardened-app: DIFFERENT (attestation-unreadable): no CycloneDX attestation on linux/amd64 (...@sha256:1111...) verifies against an admitted identity (...)`, exit 0; arm64's difference is not shown.
  - C, both unreadable: the same one line; arm64 is not named.
  - The suite `scripts/package-set-diff_test.sh` on a copy: 31 `ok`, 0 `FAIL`, "all package-set-diff tests passed", exit 0.
- **Not checked:**
  - Whether the pushed build can differ from the compared one (open in the entry too).
  - No nightly summary was read, including those of 2026-09-02 to 09-08.

## F62: A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests
- **Status today:** still open. The harness pattern is unchanged, and the workflow's own selection step, run today with `test/go.mod` and `test/go.sum` changed, selects no component.
- **Evidence today:**
  - `.github/workflows/e2e.yml:87-89` (unchanged): comment "When the e2e harness itself changes (this workflow or the Go suite), smoke-test it on the simplest component ..." and `grep -qE '^\.github/workflows/e2e\.yml$|^test/(e2e|checks|install|harness)/'`.
  - `e2e.yml:96`: `if [ "$json" = "[]" ]; then echo "any=false" ...`. :102: `if: needs.affected.outputs.any == 'true'`. :316 (gate job at :304): `success|skipped) echo "e2e: $E2E" ;;`.
  - `.github/workflows/validate.yml:654-655` (was :570-571): `go-unit:` / `name: go module (e2e)`. Its steps: gofmt :695-697, tidy check :704-712, `go vet ./...` :718, `go build ./...` :722, `go test ./...` :735. Comment at :724: "./e2e/ runs cluster-free here (DHC_E2E unset: the Ginkgo specs skip)".
  - `docs/user-manual.md:615-616` (was :543-544, the same three lines): "a change to the harness itself smoke-tests on hardened-app, or the first component if that is inactive".
  - `docs/lanes.md:463` (was :454): "a harness change adds the simplest one".
  - `renovate.json5:15`: `enabledManagers: ["custom.regex", "github-actions", "gomod", "npm"]`; :455 names `test/go.mod`.
  - `test/go.mod:5` `toolchain go1.27.5` (was go1.26.11); :7-14 the direct requires, unchanged: ginkgo v2.34.0, gomega v1.44.0, k8s.io/api v0.35.3, k8s.io/apimachinery v0.35.3, sigs.k8s.io/e2e-framework v0.7.0, sigs.k8s.io/yaml v1.6.0.
  - No suite covers the inline selection: `simplest` has no hit under `scripts/` or `test/`. The files there that name `e2e.yml` test Go toolchain pins, trust-table image lines, the probe image, and (new mentions since f127ebf) job runners and environment values in `lint-workflow-policy_test.sh` and `lint-policy-schema_test.sh`, or name it in a comment.
- **Changed since 2026-12-08:**
  - #557 (766d8774, 2026-12-18, "gofunc-address refuses an empty symbol table itself, so the tools build with Go 1.27.5") changed `test/go.mod`'s toolchain line together with `e2e.yml`'s `GOTOOLCHAIN` (:119 and :144). Its file list holds `.github/workflows/e2e.yml`, so the harness pattern matched through e2e.yml. A toolchain line cannot move alone: `lint-pins.sh` holds e2e.yml's GOTOOLCHAIN equal to test/go.mod's toolchain line (`lint-pins.sh:67-88`, comment at `e2e.yml:117-118`). The open case is a change to the require lines, which touches `test/go.mod` and `test/go.sum` only.
  - The selection lines were not touched (e2e.yml's two hunks are at :119 and :144, one line each).
- **Options:**
  1. Doable as written: one pattern at `e2e.yml:89` (run below: with `|^test/go\.(mod|sum)$` added, the same change selects hardened-app). "How it is tested is open" still holds: no suite runs the selection. Cost: 1 file, plus a test home if one is wanted.
  2. Doable: `docs/user-manual.md:615-616` and `docs/lanes.md:463`. On its risk line: `renovate.json5:572-574` still turns the gomod manager off for `k8s.io/**` (`enabled: false`); the comment at :560-571 says they move with a `sigs.k8s.io/e2e-framework` bump, and :43-56 with :57-59 (`vulnerabilityAlerts: { enabled: true }`) say a security fix re-enables any dependency. Both kinds of pull request change `test/go.mod` and `test/go.sum`. Cost: 2 files.
  3. Doable, nothing to do.
- **New since 2026-12-08:** nothing. No commit since f127ebf changed `test/go.mod` or `test/go.sum` alone; the one commit that touched `test/go.mod` is #557, with e2e.yml.
- **Example today:** real, by the workflow's text.
  - #410 (544b8ab0, 2026-11-18, "update module go.opentelemetry.io/otel/trace to v1.47.0 [security]") changed exactly `test/go.mod` and `test/go.sum`. By the pattern at `e2e.yml:89` the list is empty, the e2e job is skipped and the gate prints `e2e: skipped`.
  - Counted over the whole history to b68ecea3: 12 commits touch `test/go.mod` or `test/go.sum`; 9 of them touch nothing else: #410, #373, #264, #236, #234, #233, #235, #199, #197.
  - The covered case, real: #557 (above) selects hardened-app through e2e.yml.
- **Run or read:** run. In `scratch-6/f62`: a copy of the tree, the `run:` block of e2e.yml's step `detect` taken out by a YAML read, run with the tree's `scripts/definition-lib.sh` (`active_components .` built the components file: cert-manager, grafana, hardened-app, valkey) and a `git` stub that answers `fetch` with nothing and `diff` with the changed files.
  - `changed=test/go.mod, test/go.sum`: printed `affected: []`, output `names=[]`, `any=false`.
  - `changed=test/e2e/install_test.go`: `affected: ["hardened-app"]`, `any=true`.
  - #557's seven files: `affected: ["hardened-app"]`, `any=true`.
  - The step with option 1's pattern (`diff` shows the one line) and `test/go.mod, test/go.sum`: `affected: ["hardened-app"]`.
- **Not checked:** the runs of #410, the eight others and #557 were not read; whether a Renovate pull request on `test/go.mod` is open today.

## F57: cert-manager's CRD install flag is a deviation the README does not list
- **Status today:** still open. The e2e test still passes `--set crds.enabled=true`, the overlay still has no `crds` key, and neither README, manual nor `chart.yaml` carries the flag.
- **Evidence today:**
  - `test/e2e/components_test.go:30-31` (unchanged): `// The chart ships CRDs off by default; the issuance probe needs them.` / `ExtraArgs: []string{"--set", "crds.enabled=true"},`. Passed on at `test/e2e/install_test.go:39`: `Extra: s.ExtraArgs,`.
  - `chart/cert-manager/config/values-hardened.yaml`: no `crds` key (grep, exit 1).
  - Outside `conductor/`, `crds` occurs only in `test/e2e/components_test.go:31`, `test/install/install.go:40` and `test/install/install_test.go:217-220` (the unit test of the generic `Extra` mechanism). No hit in `scripts/`, `.github/`, `policies/` or `chart/`.
  - `chart/cert-manager/README.md:5-7`: "All deltas live in [`config/values-hardened.yaml`] ... and are applied with `-f`".
  - `README.md:11-19`: the recipe, ending at :18 with `helm template dhc-cert-manager "$tgz" -f $c/config/values-hardened.yaml`. :21-22: "the e2e installer installs the same checked file".
  - `README.md:30-36`: the deviations table has three rows (image pins, UID 65532, `startupapicheck.enabled: false`) and no CRD row.
  - `docs/CONVENTIONS.md:688-690` (was :642-644): "All deltas live in `chart/<name>/config/values-hardened.yaml`: the allowed-files rule above refuses any other file in an adapted chart. Check: `scripts/lint-pins.sh`."
  - `docs/user-manual.md:244-252` (was :240-248): `c=cert-manager` at :244; :252 is `helm template "dhc-$c" "$tgz" -f chart/$c/config/values-hardened.yaml`.
  - `chart/cert-manager/chart.yaml:31-34` (unchanged): "Render (chart CI gate, task 5.5) and install (e2e, phase 6):" over one `helm template ... -f chart/cert-manager/config/values-hardened.yaml` command, also without the flag.
- **Changed since 2026-12-08:**
  - #396 (5a5b63d2, 2026-12-09) and #527 (c0c0f5db, 2026-12-17), both "update cert-manager chart pins", each replaced the three image digests in the overlay (3 lines each); no `crds` key was added.
  - The README, `chart.yaml`, `components_test.go` and `install_test.go` have no commit.
  - The chart gate's policies changed (#540, #541, #543, #553: Kyverno 1.20.0 and policies in its `ValidatingPolicy` kind). That bears on option 1's named risk; see Options.
- **Options:**
  1. Doable as written: the overlay has no `crds` key, the table is at `README.md:32-36`, the e2e's flag at `components_test.go:31`. Its named risk, CRD objects in front of the Kyverno gate, read today: the gate applies `policies/require-image-digest.yaml`, `policies/restrict-registries.yaml` and `policies/pod-security-vpol/` to each render (`.github/workflows/chart.yml:48-52`). Across the 22 policy files under `policies/` the `matchConstraints.resourceRules` name pods (22 files), and pods/ephemeralcontainers, replicationcontrollers, deployments, daemonsets, statefulsets, replicasets, jobs and cronjobs (16 files each); none names customresourcedefinitions (counted by script). Cost: overlay, README, `components_test.go`: 3 files; `install_test.go` stays (it tests the generic mechanism).
  2. Doable as written: `README.md:18` and its table, `docs/user-manual.md:252`, and `chart/cert-manager/chart.yaml:31-34`. Cost: 3 files.
  3. Doable, nothing to do.
- **New since 2026-12-08:** nothing that repeats or covers it.
- **Example today:**
  - Tested path, real by the code: #396 and #527 changed `chart/cert-manager/config/values-hardened.yaml`, which matches `e2e.yml:81` (`pattern="^chart/${c}/"`), so each pull request's cert-manager leg installed with `--set crds.enabled=true`.
  - Consumer path, Made up: a consumer runs the commands at `README.md:12-18` as written; they render with the overlay alone, and by the comment at `components_test.go:30` the chart then ships no CRDs.
- **Run or read:** read, and one count run. `python3 -I scratch-6/f57/rules.py <tree>` printed `policies: 22`, `22 core/pods` and 16 for each of the eight other kinds listed above. Rendering was not run: the chart archive comes from charts.jetstack.io, which the firewall does not allow, and the local `kyverno` is 1.18.2, not the pinned 1.20.0 (`scripts/install-tool.sh:62`).
- **Not checked:**
  - That chart v1.21.3 defaults `crds.enabled` to false; this rests on the comment at `components_test.go:30`.
  - What Kyverno 1.20.0 does with a rendered CRD object; the reading above is of the policies' match rules only.
  - The e2e runs of #396 and #527 were not read.

## F85: A newer major of a pinned tool waits for dashboard approval
- **Status today:** still open. Both requirement sentences and the rule are as on 2026-12-08; the comment beside the rule now names a second live case.
- **Evidence today:**
  - `.specs/dhc-catalogue-mvp/requirements.md:311` (was :283), Req 7.6, same sentence: "IF a pinned third-party executable has a newer released version THEN THE Renovate Automation SHALL open a pull request updating that pin."
  - `requirements.md:181` (was :159), Req 3.4, same sentence: "WHEN an upstream release increments a major version THE Renovate Automation SHALL stage it behind Dependency Dashboard approval instead of opening an automatic pull request."
  - `renovate.json5:402-407` (unchanged): `// Req 3.4: a new major stages behind Dependency Dashboard approval` / `matchUpdateTypes: ["major"],` / `dependencyDashboardApproval: true,`. The object has no other key, so no scope.
  - `renovate.json5:207-208`: "A renovate major (42 → 45 is real on 2026-12-10) stages behind Dependency Dashboard approval like every other major, via the Req 3.4 rule below."
  - `scripts/install-tool.sh:85-87`: "cosign v2: ... v3 changes the bundle and stays behind the major gate." :94: `COSIGN_VERSION="2.6.5"`.
  - `test/renovate/package.json:5` `"renovate": "42.68.5"` and `.github/workflows/renovate.yml:65` `renovate-version: 42.68.5@sha256:50ef...`.
- **Changed since 2026-12-08:**
  - #512 (636facb1, 2026-12-10, "batch 3 of the low findings decided, documents first") rewrote `renovate.json5:207` from "41 → 44 is real today" to "42 → 45 is real on 2026-12-10", one of "Three leftovers of #495" (`conductor/tracks/requirements-check_20261122/spec.md:378`). The stale pin the last reading noted is fixed.
  - #551 (eb39df1e) reworded register row M5 (`docs/CONVENTIONS.md:893`, was :819): "The owner's decision of 2026-12-05: stay on v2" is kept and the next date is still "2027-03-01: re-measure"; the conditions now name the admission policy "of Kyverno's image kind since 2026-12-16 (task 22.6)".
  - #553 (aa78c24c) moved Kyverno 1.19.2 to 1.20.0 (`install-tool.sh:62`), a minor, completing #411 by hand (`docs/live-evidence.md:231`, row 7.6). That is Req 7.6's route, not the major rule.
  - The requirement sentences only moved. `renovate.json5`'s major rule was not touched.
- **Options:**
  1. Doable. The sentence is at `requirements.md:311`. Cost: 1 file.
  2. Doable as written. The rule is at `renovate.json5:402-407`. `test/renovate/managers.test.mjs` checks `dependencyDashboardApproval` only for grafana minors and patches (:1155 and :1157, was :1127-1129) and has no case for the major rule's scope. Cost: 2 files. Its named risk is real twice today: cosign v3 (held by the owner's decision until the 2027-03-01 re-measure) and Renovate 45 would each open a pull request that must be closed by hand.
  3. Doable, nothing to do. Its reference is still off: `renovate.json5:337` is in the Go toolchain manager's comment ("builds, so they move in the go.mod toolchain group below"). The explanation sits at :207-208 and :403-404.
- **New since 2026-12-08:** the comment at `renovate.json5:207` now names Renovate 45 as a major staged on the dashboard. No major was merged since f127ebf: the dependency commits of the range are digests (#496, #497, #527, #396, #560), minors (#432 valkey 9.2.2, #553 Kyverno 1.20.0) and Go toolchain moves (#552, #557).
- **Example today:** real.
  - cosign: the pin is 2.6.5 (`scripts/install-tool.sh:94`). v3 waits on the dashboard under the rule at `renovate.json5:402-407`, and the owner decided on 2026-12-05 to stay on v2 until the re-measure of 2027-03-01 (`docs/CONVENTIONS.md:893`). Req 7.6 as written asks for a pull request; the rule opens none.
  - Renovate: the pin is 42.68.5; by `renovate.json5:207` the 42 → 45 major was real on 2026-12-10 and stages on the dashboard.
- **Run or read:** read, not run.
- **Not checked:**
  - The live Dependency Dashboard (issue #5): whether cosign 3 and Renovate 45 are listed there today.
  - That a vulnerability fix passes `dependencyDashboardApproval` rests on the comment at `renovate.json5:43-56` and the commit message of e2f28e8, not on a measurement.

## F86: Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch
- **Status today:** still open. Req 7.7's sentence grew three more times; the clause this finding is about is unchanged, the two inputs are still free text, and no validate check pairs drill options with substitutes (run today).
- **Evidence today:**
  - `catalogue-policy.yaml:424-426` (was :319-321): `image:` / `required: false` / `type: string` under `workflows.build.yml.inputs`. :491-493 (was :376-378): `component:` / `required: false` / `type: string` under `workflows.e2e.yml.inputs`.
  - `.github/workflows/build.yml:39-42` and `.github/workflows/e2e.yml:20-23`: the same two inputs, `type: string`.
  - `build.yml:105-107` (was :93-95): `if ! is_active "$DISPATCH_IMAGE"; then` / `echo "::error::dispatch names '${DISPATCH_IMAGE}', which is not in catalogue-policy.yaml's active set; ...` / `exit 1`. `e2e.yml:66-68` does the same for a component.
  - `catalogue-policy.yaml:444-447` (was :334-337): `drill: # task 16.8: the substitutes are triage.drills above` / `type: choice` / `options: [none, kev-outage, kev-synthetic]` / `default: none`.
  - `catalogue-policy.yaml:314-316` (was :238-240): `drills:` with `kev-outage` and `kev-synthetic`.
  - `scripts/triage-policy.sh:90-102` (was :87-99); :98-99: `if arg not in drills:` / `refuse(f"drill '{arg}' is not declared under triage.drills (declared: ...)")`. Its one caller is `rescan.yml:540` (was :522), on a dispatch with a drill other than none.
  - `requirements.md:312` (was :284), Req 7.7: "... each dispatch input a workflow accepts with its allowed values, a drill's substitute values beside it, its transparency log's address, every address its scripts and workflows fetch a feed from, the runner of every job its workflows run, and each active definition's kind and proof of origin."
  - Nothing in validate pairs drill options with substitutes. `drills` and `drill-feed` are read only by `scripts/triage-policy.sh`, its test, the shape cases of `scripts/lint-policy-schema_test.sh` and `rescan.yml:540`; two more files hold the word only as a fixture path or a comment example (`triage/rescan/report_test.go:661`, `scripts/lint-rescan-reads_test.sh:2015`, both there at f127ebf). `validate.yml` has no hit for `drill`.
  - Measured today, code unchanged since before f127ebf: the step that calls the reader, "invariants" (`rescan.yml:515-566`), runs under `set -uo pipefail` (:519) in a job whose shell is `bash {0}`, so the reader's refusal at :540 does not stop the step. The run still fails at the step's end (`exit "$rc"`, :566), through the outage branch (run below).
- **Changed since 2026-12-08:**
  - Req 7.7 grew three times, the dispatch and drill clause unchanged: #510 (45ad1c58, the runner of every job), #515 (7c83ab63, each active definition's kind and proof of origin) and #529 (b1f9962e, each active definition's smoke check). Req 7.10 (`requirements.md:315`, was :287) gained runners (#510) and variables that steer a tool (#544); its dispatch-input clause is unchanged.
  - `catalogue-policy.yaml` was changed by #500, #507, #513, #516, #531 and #541; the input declarations and `triage.drills` only moved.
  - `scripts/lint-workflow-policy.sh` was changed by #500 (environment values), #513 (runners) and #545 (variables that steer a tool). Its dispatch-input block is byte for byte as at f127ebf (23 lines compared, now :150-172, was :76-98).
  - `scripts/triage-policy.sh` gained the `trivy-db` query in #536 (0806c424); `drill-feed` is unchanged.
  - The schema types the shapes and does not pair them: `catalogue-policy.schema.yaml:173` (was :143) `drills: map(regex(r'^\s*https://'), key=str())`; :314-318 (was :255-259) `dispatch_input:` with `type: enum('string', 'choice', 'boolean', 'number', 'environment')` and `options: list(str(), required=False)`; its header at :14-16 still says "a reference from one key to another ... which a schema cannot follow".
- **Options:**
  1. Doable. The sentence to narrow is `requirements.md:312`, longer than on 2026-12-08. The pair check does not exist yet (run below). `lint-workflow-policy.sh` already reads both the `drill` input and the policy file, so it is a natural home. Cost: `requirements.md`, the lint and its suite: 3 files.
  2. Doable; the same note on `requirements.md:312`. Cost: 1 file.
  3. Doable as written. `scripts/lint-workflow-policy.sh:160-168` already holds `options` equal between a workflow and its declaration, and schema :318 admits an options list on any input. Cost: `build.yml`, `e2e.yml`, `catalogue-policy.yaml`, and the same three again at every activation.
  - The 2026-12-08 reading's note for 1 and 2 is overtaken: track `policy-addresses_20261208` is closed (`conductor/tracks/policy-addresses_20261208/plan.md:71`, ticked: "#498 as 57a032d, #500 as 00ca296"), and #500 added no drill pair check.
- **New since 2026-12-08:** no new check covers it. `docs/live-evidence.md:235` (row 7.10, was :229) still says "Neither a permissions block nor a dispatch input has been refused live".
- **Example today:** Made up: the `kev-synthetic` line is deleted from `triage.drills` and the option left in place, or a substitute is added with no option; both were run on copies, and both declared drills have their substitutes today.
  - A: `kev-synthetic` removed from `triage.drills`, the option left at `catalogue-policy.yaml:446`. The three policy checks of validate pass. A dispatched rescan with that drill prints the reader's refusal, then `::warning::drill kev-synthetic: the KEV feed is substituted with  for this run only` (an empty address), then the outage error `the substituted KEV feed (drill kev-synthetic) () is unavailable ... (Req 6.60)`, and the step ends with rc 1. So the run goes red, but under an outage message with an empty address beside the refusal.
  - B: `kev-extra: https://example.invalid/kev.json` added under `triage.drills`, with no option for it. All three checks pass and no dispatch can choose it.
- **Run or read:** run. In `scratch-6/f86/<case>`, each a copy of the tree, through `scratch-6/f86/run.sh`:
  - Each case ran `bash scripts/lint-policy-schema.sh .`, `bash scripts/lint-workflow-policy.sh .`, `bash scripts/release-policy.sh . check`, then `bash scripts/triage-policy.sh . drill-feed <name>` for kev-outage, kev-synthetic and kev-extra.
  - Baseline, A and B: the three checks exit 0 (`lint-policy-schema: catalogue-policy.yaml holds to catalogue-policy.schema.yaml (Req 7.12)`; `lint-workflow-policy: every workflow schedule, dispatch input, environment value, permissions block and job runner matches catalogue-policy.yaml`; `release-policy: public=true ...`).
  - A, `drill-feed kev-synthetic`: `::error::triage-policy: drill 'kev-synthetic' is not declared under triage.drills (declared: kev-outage) (catalogue-policy.yaml triage section, Req 6.49)`, exit 2.
  - B, `drill-feed kev-extra`: `https://example.invalid/kev.json`, exit 0. Baseline, `drill-feed kev-extra`: exit 2.
  - A, `rescan.yml:534-555` (the feed lines of the invariants step) run under the step's own `set -uo pipefail` with `DRILL=kev-synthetic`: the four lines quoted under A above, `rc=1`, and `feed=` written to the output file. curl failed at once on the empty address (`curl: (3) URL using bad/illegal format or missing URL`), so no network was touched.
- **Not checked:**
  - The other validate steps were not run on the altered files; only these three read the two sections, and the grep shows no other reader of `drills`.
  - No dispatch was made; the rest of the invariants step after :555 was not run.

## Seen on the way
- `chart/cert-manager/chart.yaml:31-34` still gives the render and install command with `--repo https://charts.jetstack.io --version <the version above>`, while `docs/CONVENTIONS.md:675-676` (was :629-630) says `render-chart.sh` and the e2e installer "render or install the checked local file, never `--repo/--version`".
- `docs/live-evidence.md:91` (row 2.26) still says the release-step lint judges "five steps, 2026-11-08"; the lint counts nine steps after `relscan` at b68ecea3, as at f127ebf.
- `scripts/lint-rescan-reads.sh:297-299` states the same limit as F48 for its own rules: "continue-on-error on a step, a shell: override on the step, and an if: that names the right step inside a larger expression ... are not found" (no commit since f127ebf).
- `scripts/install-tool.sh:85-86` says the cosign v2 bundle layout is the one "Kyverno 1.18.2 and Trivy 0.72.0 read", while the Kyverno pin is 1.20.0 since #553 (:62).
