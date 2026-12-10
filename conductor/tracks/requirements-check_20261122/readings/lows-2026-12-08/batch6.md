# Batch 6, read against main at f127ebf on 2026-12-08

Paths are relative to the tree export `/tmp/claude-1000/s/601082316524/scratchpad/lows/tree` (main at f127ebf). History is from `git -C /workspace/repos/dhc-pipeline/main` against `origin/main`. Scratch runs are under `/tmp/claude-1000/s/601082316524/scratchpad/lows/scratch6`; no network was used. The seven entries in `conductor/tracks/requirements-check_20261122/low-findings.md` are word for word the batch file's (compared by script), and no decision box is ticked.

## F47: The rescan's switch step cannot fail on a malformed switch
- **Status today:** still open. Not changed since 2026-12-03.
- **Evidence today:**
  - `.github/workflows/rescan.yml:142-143` (was :130-131): `# reader (Req 7.7): a malformed switch fails here by name (D3).`
  - `rescan.yml:147-149` (was :135-137): `set -euo pipefail`, then `echo "page=$(scripts/release-policy.sh . page)" >> "$GITHUB_OUTPUT"` and the same for `provenance`. Lines 142-149 are byte for byte 7c6024e's 130-137 (compared by script).
  - `rescan.yml:105`: `shell: bash {0}`, so the step's own `set` line is its whole error mode.
  - `rescan.yml:1235` (was :1128), the page upload: `if: always() && steps.status.outcome == 'success' && steps.switches.outputs.page == 'true'`.
  - `rescan.yml:1434` (was :1297), the page job: `if: always() && needs.rescan.outputs.page == 'true' && needs.rescan.outputs.generated != ''`.
  - `rescan.yml:998-1003` (was :930-938): `if [ "$MODE" = off ]; then` ... `check=report` / `[ "$MODE" = required ] && check=require`. An empty mode gives `report`.
  - `rescan.yml:1173-1174`: `if [ "$PROVENANCE_MODE" = off ] || [ -s "$OUT/provenance.tsv" ]; then` / `provenance=(--provenance-mode "$PROVENANCE_MODE" --provenance "$OUT/provenance.tsv")`.
  - `triage/rescan/cmd/rescan-status/main.go:256-257` (was :202-203): `if *provenanceFile != "" && *provenanceMode == "" {` / `fatal("--provenance needs --provenance-mode: ...`. So the status step is the one that fails.
  - `rescan.yml:1337`: the summary prints `mode ${{ steps.switches.outputs.provenance || 'not read' }}` (already there at 7c6024e).
  - `.github/workflows/validate.yml:139-140` (was :122-123): `- name: release switches well-formed (Req 2.13, 2.14, 2.17, 7.7)` / `run: scripts/release-policy.sh . check`.
  - `docs/lanes.md:803` (was :798), same text: "The intent (review D3) is that a malformed switch fails here by name; today it does not: ... recorded as an open item."
- **Changed since 2026-12-03:** nothing that bears on it.
  - `rescan.yml` was touched by #474 (7218129), #476 (4a8d51c), #477 (c4b6bef), #478 (1149073), #480 (2192365), #483 (94edc26), #484 (749d04c), #485 (7ca2272) and #495 (e2f28e8). The switch step shows only as context in `git diff 7c6024e origin/main`; it moved down 12 lines.
  - `scripts/release-policy.sh`: no commit.
- **Options:**
  1. Doable as written. The step is at `rescan.yml:144-149`. Both possible test homes exist and run in validate: `scripts/lint-rescan-steps.sh` (`validate.yml:148`) and `scripts/lint-rescan-reads.sh` (`validate.yml:177`). Both pass on today's `rescan.yml` (run in scratch, exit 0 each), so neither looks at this step today.
  2. Doable. The lanes line it names as :755 is `docs/lanes.md:803` today. The comment to change is `rescan.yml:142-143`.
  3. Doable, nothing to do. Its premise holds at `validate.yml:139-140`.
- **New since 2026-12-03:**
  - #494 (d247b73) added a second check on the pull request side, `validate.yml:45-46`, step "policy file schema (Req 7.12)". `catalogue-policy.schema.yaml:32` has `page: bool()` and :37 has `provenance: enum('off', 'report', 'required', False)`.
  - The schema says at :17-19 that a bare yes "pass here, and scripts/release-policy.sh refuses them in its switches". The rescan does not run the schema lint (grep of `rescan.yml`: only :148-149 call a policy reader for the switches).
  - No live evidence of a malformed switch reaching a rescan (`docs/live-evidence.md:226` row 7.7, :207 row 6.61).
- **Example today:** constructed, run.
  - `page: yes` and `provenance: reprot`: the reader prints its two `::error` lines, the step exits 0 and writes `page=` and `provenance=`.
  - Only `page: True`: the step exits 0 and writes `page=` and `provenance=report`. By `rescan.yml:1235` and :1434 the upload and the page job are then skipped and nothing else fails.
  - Nearest real event, a well-formed off: drill 16.13, run 41311884446 of 2026-11-01, "the page job skipped and the served page left with the previous day's data" (`catalogue-policy.yaml:33-36`).
- **Run or read:** run. In `scratch6/f47`: the tree's `scripts/release-policy.sh`, the tree's policy file with line 37 and line 58 altered, and `step.sh` holding `rescan.yml:147-149` without indentation.
  - `GITHUB_OUTPUT=out1 bash step.sh; echo "exit=$?"; cat -A out1` printed:
    ```
    ::error file=catalogue-policy.yaml::release-policy: page is 'yes'; write exactly true or false, unquoted (...)
    ::error file=catalogue-policy.yaml::release-policy: provenance is 'reprot'; write exactly off, report or required, unquoted (...)
    exit=0
    page=$
    provenance=$
    ```
  - Unaltered policy: `exit=0`, `page=true`, `provenance=report`.
  - Option 1's shape (`page=$(scripts/release-policy.sh . page)` on its own line, then the echo) on the altered policy: the first `::error` line, `exit=2`, nothing written.
  - `scripts/release-policy.sh . check` on the altered policy: `exit=2`.
- **Not checked:**
  - No real rescan with a malformed switch.
  - Whether GitHub shows the reader's `::error` lines as annotations on a step that ends green.
  - The downstream chain (report mode, then the status step failing at `main.go:256-257`) is read, not run.

## F48: The release-step lint does not see continue-on-error
- **Status today:** still open. Not changed since 2026-12-03.
- **Evidence today:**
  - `scripts/lint-release-steps.sh:77`: `ESCAPES = ("always()", "failure()", "!cancelled()", "success() ||")`. The loop at :80-87 reads only `cond = str(s.get("if") or "")` (:82).
  - `continue-on-error` has no hit in `scripts/lint-release-steps.sh` or `scripts/lint-release-steps_test.sh` (grep).
  - `.github/workflows/build.yml:1146-1147`: `- name: release-time scan of the pushed digest (Req 2.8)` / `id: relscan`. Neither it nor any of the nine steps after it carries the key (YAML read by script). grep finds the key only at `build.yml:776` and :833.
  - `build.yml:1219-1223`: `set -euo pipefail` ... `report="trivy-${m#sha256:}.json"` / `trivy convert --format cosign-vuln --output "vuln-${m#sha256:}.json" "$report"`.
- **Changed since 2026-12-03:** nothing that bears on it. The lint and its suite have no commit. `build.yml` was changed only by #495 (e2f28e8): nine action pin lines replaced one for one, no line moved.
- **Options:**
  1. Doable as written. The loop is at `scripts/lint-release-steps.sh:80-87`; the suite `scripts/lint-release-steps_test.sh` has 309 lines and no case with the key.
  2. Doable, nothing to do. What the data dependency covers is in the example.
- **New since 2026-12-03:** nothing. Two existing sentences describe the lint by its four `if:` forms only: the lint's header at :12-15 and `docs/live-evidence.md:91` (row 2.26, still "unexercised").
- **Example today:** constructed, run.
  - (a) `continue-on-error: true` inserted after `build.yml:1147`, on the scan step: the lint exits 0.
  - (b) The same key inserted after `build.yml:1179`, on "fail-closed release gate (Req 2.13)": the lint exits 0.
  - Consequence, read, not run: in (a) the next step needs each manifest's report file at :1223. In (b) the gate's `exit 1` (`build.yml:1207`) would no longer stop the steps after it, and their report files exist because the scan succeeded, so no data dependency stands behind the gate step.
  - No real event: no such key sits on these steps at f127ebf.
- **Run or read:** run. In `scratch6/f48`: `bash lint-release-steps.sh build.yml` (unaltered), `build-coe.yml` (a) and `build-coe2.yml` (b). Each printed `lint-release-steps: 9 step(s) after the release-time scan keep the default success() condition; ...`, the two further all-green lines, and `exit=0`. `diff` shows the one added line in each copy.
- **Not checked:**
  - Whether a failed scan can leave behind a report file that `trivy convert` accepts (`scripts/scan-image.sh` not read).
  - The lint's test suite was not run.
  - No workflow run.

## F45: Two publish reasons publish without showing what changed in the package set
- **Status today:** still open. Not changed since 2026-12-03.
- **Evidence today:**
  - `scripts/package-set-diff.sh:128-133`: `different()` does `emit verdict different`, `emit reason "$1"`, one `echo`, `exit 0`.
  - :152-155 calls it for `platform-set-differs`, before the loop over platforms.
  - :174-177 calls it for `attestation-unreadable` inside that loop (:159-189), so the first unreadable platform ends the script.
  - :183-187: the diff is printed only in the else branch of the per-platform compare.
  - :38-43: "... all publish (Req 2.16), with the reason named."
  - `.github/workflows/build.yml:432-435`: the script's output is the summary's content (`| tee -a "$GITHUB_STEP_SUMMARY"`).
  - `build.yml:447-453`: `- id: build`, comment "On the gha cache this build is a replay of the local one above."; the compared build is `- id: buildlocal` at :375.
  - Req 2.16 is at `.specs/dhc-catalogue-mvp/requirements.md:130` (was :114, same sentence): "... SHALL report in its job summary its package-set difference against any published digest carrying that tag."
- **Changed since 2026-12-03:** nothing that bears on it. The script and its suite have no commit. #495 (e2f28e8) moved `docker/build-push-action` from v6.18.0 to v6.19.2 at `build.yml:378` and :454, the same pin for both builds.
- **Options:**
  1. Doable, nothing to do.
  2. Doable as written. The two places are :152-155 and :174-177. The suite `scripts/package-set-diff_test.sh` (300 lines) already stubs docker and cosign.
  3. Doable. The sentence is at `requirements.md:130`.
- **New since 2026-12-03:** nothing.
- **Example today:** constructed, run with stubbed docker and cosign. Published index: linux/amd64 and linux/arm64, published set `busybox@1.37.0-r30`, rebuilt set `busybox@1.37.0-r31`.
  - Control, both readable: a unified diff for each platform, `reason=package-set-differs`.
  - A, the rebuild has linux/amd64 only: one line and no diff, though amd64 is on both sides.
  - B, amd64 unreadable, arm64 readable and different: one line naming linux/amd64; arm64's difference is not shown.
  - C, both unreadable: the same one line; arm64 is not named.
  - A recorded real occurrence of the reason: `.specs/dhc-catalogue-mvp/design.md:319-326`. From 2026-09-02 to 2026-09-08 every nightly published every definition under `attestation-unreadable`, because cosign was missing on the runner. Since then a missing tool is exit 2 (script :68-73).
- **Run or read:** run. In `scratch6/f45`, the tree's script with stubs first on PATH:
  `PATH="$PWD/bin:$PATH" STUB_INDEX=$PWD/index.json STUB_ATT_DIR=$PWD/att PACKAGE_SET_DIFF_ROOT=$PWD bash scripts/package-set-diff.sh hardened-app ghcr.io/acme/dhc/hardened-app:0.1.0-alpine3.23 - verdict linux/amd64=local-amd64.cdx.json [linux/arm64=local-arm64.cdx.json]`
  - A printed `package-set-diff: hardened-app: DIFFERENT (platform-set-differs): rebuilt [linux/amd64] vs published [linux/amd64,linux/arm64]`, exit 0, verdict file `verdict=different` / `reason=platform-set-differs`.
  - B and C printed `package-set-diff: hardened-app: DIFFERENT (attestation-unreadable): no CycloneDX attestation on linux/amd64 (...@sha256:1111...) verifies against an admitted identity (...)`, exit 0, `reason=attestation-unreadable`.
- **Not checked:**
  - Whether the pushed build can differ from the compared one (open in the entry too).
  - No nightly summary was read, including those of 2026-09-02 to 09-08.
  - The script's test suite was not run.

## F62: A pull request changing only test/go.mod runs no e2e test, though the documents say a harness change smoke-tests
- **Status today:** still open. Not changed since 2026-12-03.
- **Evidence today:**
  - `.github/workflows/e2e.yml:87-89`: comment "When the e2e harness itself changes (this workflow or the Go suite), smoke-test it on the simplest component ..." and `grep -qE '^\.github/workflows/e2e\.yml$|^test/(e2e|checks|install|harness)/'`.
  - `e2e.yml:96`: `if [ "$json" = "[]" ]; then echo "any=false" ...`. :102: `if: needs.affected.outputs.any == 'true'`. :316 (gate job at :304): `success|skipped) echo "e2e: $E2E" ;;`.
  - `.github/workflows/validate.yml:570-571` (was :541-542): `go-unit:` / `name: go module (e2e)`. Its steps: gofmt :611-613, tidy check :620-628, `go vet ./...` :632-634, `go build ./...` :636-638, `go test ./...` :649-651. Comment at :640: "./e2e/ runs cluster-free here (DHC_E2E unset: the Ginkgo specs skip)".
  - `docs/user-manual.md:543-544` (was :520): "a change to the harness itself smoke-tests on hardened-app, or the first component if that is inactive".
  - `docs/lanes.md:454` (was :449): "a harness change adds the simplest one".
  - `renovate.json5:15`: `enabledManagers: ["custom.regex", "github-actions", "gomod", "npm"]`; :454-455 names `test/go.mod`.
  - `test/go.mod:7-14`, the direct requires: ginkgo v2.34.0, gomega v1.44.0, k8s.io/api v0.35.3, k8s.io/apimachinery v0.35.3, sigs.k8s.io/e2e-framework v0.7.0, sigs.k8s.io/yaml v1.6.0.
  - The entry's open point, whether a suite covers the inline selection: none found. The files under `scripts/` and `test/` that name `e2e.yml` test Go toolchain pins, trust-table image lines and the probe image, or name it in a comment. The selection's variable `simplest` has no hit there.
- **Changed since 2026-12-03:** nothing that bears on it. `e2e.yml` was changed only by #495 (e2f28e8): action pins and `PROBE_IMAGE` (curl-multi 8.11.1 to 8.23.0); the selection lines were not touched. `test/go.mod` and `test/go.sum` have no commit.
- **Options:**
  1. Doable as written: one pattern at `e2e.yml:89`. "How it is tested is open" is confirmed: no suite runs the selection.
  2. Doable: `docs/user-manual.md:543-544` and `docs/lanes.md:454`. One fact on its risk line: `renovate.json5:572-574` turns the gomod manager off for `k8s.io/**` (`enabled: false`). The comment at :560-571 says they move with a `sigs.k8s.io/e2e-framework` bump, and :46-53 says a security fix re-enables any dependency. Both kinds of pull request change `test/go.mod` and `test/go.sum`.
  3. Doable, nothing to do.
- **New since 2026-12-03:** nothing. No pull request changed `test/go.mod` since.
- **Example today:** real, by the workflow's text.
  - #410 (544b8ab, 2026-11-18, "update module go.opentelemetry.io/otel/trace to v1.47.0 [security]") changed exactly `test/go.mod` and `test/go.sum`.
  - `e2e.yml` at that commit had the same pattern at :89. So the list is empty, the e2e job is skipped and the gate prints `e2e: skipped`.
  - Eight earlier pull requests changed the same two files only: #373, #264, #236, #235, #234, #233, #199, #197 (the pattern was the same at #197).
- **Run or read:** run. `scratch6/f62/select.sh` holds `e2e.yml:77-91` and :94-97 without indentation; the components file is built from the tree's `chart/*/chart.yaml` deploys lists.
  - `RUNNER_TEMP=$PWD GITHUB_OUTPUT=$PWD/out simplest=hardened-app changed=$'test/go.mod\ntest/go.sum' bash select.sh` printed `affected: []`, with `names=[]` and `any=false` in the output file.
  - With `changed=test/e2e/install_test.go` and with `changed=.github/workflows/e2e.yml`: `affected: ["hardened-app"]`, `any=true`.
- **Not checked:** the runs of #410 and the eight others were not read.

## F57: cert-manager's CRD install flag is a deviation the README does not list
- **Status today:** still open. Not changed since 2026-12-03.
- **Evidence today:**
  - `test/e2e/components_test.go:30-31`: `// The chart ships CRDs off by default; the issuance probe needs them.` / `ExtraArgs: []string{"--set", "crds.enabled=true"},`. Passed on at `test/e2e/install_test.go:39`: `Extra: s.ExtraArgs,`.
  - `chart/cert-manager/config/values-hardened.yaml`: no `crds` key (grep, exit 1).
  - Outside `conductor/`, `crds` occurs only in `test/e2e/components_test.go:31`, `test/install/install.go:40` and `test/install/install_test.go:217-220` (the unit test of the generic Extra mechanism, which uses the same pair as its fixture). No hit in `scripts/`, `.github/`, `policies/` or `chart/`.
  - `chart/cert-manager/README.md:5-7`: "All deltas live in [`config/values-hardened.yaml`] ... and are applied with `-f`".
  - `README.md:11-19`: the recipe, ending at :18 with `helm template dhc-cert-manager "$tgz" -f $c/config/values-hardened.yaml`. :21-22: "the e2e installer installs the same checked file".
  - `README.md:30-36`: the deviations table has three rows (image pins, UID 65532, `startupapicheck.enabled: false`) and no CRD row.
  - `docs/CONVENTIONS.md:642-644` (was :640-642): "All deltas live in `chart/<name>/config/values-hardened.yaml`: the allowed-files rule above refuses any other file in an adapted chart. Check: `scripts/lint-pins.sh`."
  - `docs/user-manual.md:238-249` (was :228-238): `c=cert-manager` at :240 (was :230); :248 is `helm template "dhc-$c" "$tgz" -f chart/$c/config/values-hardened.yaml`.
  - Not in the entry's list: `chart/cert-manager/chart.yaml:31-34`, a comment "Render (chart CI gate, task 5.5) and install (e2e, phase 6):" over one `helm template ... -f chart/cert-manager/config/values-hardened.yaml` command, also without the flag. The file is unchanged since 7c6024e.
- **Changed since 2026-12-03:** nothing that bears on it. The README, `chart.yaml`, `components_test.go` and `install_test.go` have no commit. #495 (e2f28e8) moved the three image pins in the overlay from 1.21.2 to 1.21.3 (tag and digest).
- **Options:**
  1. Doable as written: the overlay has no `crds` key, the table is at `README.md:32-36`, the e2e's flag is at `components_test.go:31`. Its named risk, CRD objects in front of the Kyverno gate, is still not measured.
  2. Doable as written: `README.md:18`, `docs/user-manual.md:248` and the deviations table. A fourth place with the command is `chart/cert-manager/chart.yaml:31-34`.
  3. Doable, nothing to do.
- **New since 2026-12-03:** nothing.
- **Example today:**
  - Tested path, real by the code: #495 changed `chart/cert-manager/config/values-hardened.yaml`, which matches `e2e.yml:81` (`pattern="^chart/${c}/"`), so its cert-manager leg installs with `--set crds.enabled=true`.
  - Consumer path, constructed: the commands at `README.md:12-18` render with the overlay alone; by the comment at `components_test.go:30` the chart then ships no CRDs.
- **Run or read:** read, not run. Rendering needs the chart archive from charts.jetstack.io.
- **Not checked:**
  - That chart v1.21.3 defaults `crds.enabled` to false; this rests on the comment at `components_test.go:30`.
  - What the Kyverno gate does with CRD objects.
  - The e2e run of #495 was not read.

## F85: A newer major of a pinned tool waits for dashboard approval
- **Status today:** still open. Both requirement sentences and the rule are as on 2026-12-03.
- **Evidence today:**
  - `.specs/dhc-catalogue-mvp/requirements.md:283` (was :260), Req 7.6: "IF a pinned third-party executable has a newer released version THEN THE Renovate Automation SHALL open a pull request updating that pin."
  - `requirements.md:159` (was :143), Req 3.4: "WHEN an upstream release increments a major version THE Renovate Automation SHALL stage it behind Dependency Dashboard approval instead of opening an automatic pull request."
  - `renovate.json5:402-407`: `// Req 3.4: a new major stages behind Dependency Dashboard approval` / `matchUpdateTypes: ["major"],` / `dependencyDashboardApproval: true,`. The object has no other key, so no scope.
  - `renovate.json5:207-208`: "A renovate major (41 → 44 is real today) stages behind Dependency Dashboard approval like every other major, via the Req 3.4 rule below."
  - `scripts/install-tool.sh:85-87`: "cosign v2: ... v3 changes the bundle and stays behind the major gate." :94: `COSIGN_VERSION="2.6.5"`.
- **Changed since 2026-12-03:** nothing changed the cited lines. `renovate.json5` has an empty diff against 7c6024e. The two criteria only moved. In `scripts/install-tool.sh`, #495 moved helm and syft; the cosign lines were not touched.
- **Options:**
  1. Doable. The sentence is at `requirements.md:283`. Its proposed wording names Req 3.4 as the one route for a major; the second bullet under "New" shows a major that came by another route.
  2. Doable as written. The rule is at `renovate.json5:402-407`. `test/renovate/managers.test.mjs` checks `dependencyDashboardApproval` only for grafana minors (:1127-1129) and nothing about the major rule's scope. The first bullet under "New" gives cosign v3's state.
  3. Doable, nothing to do. Its reference is off: `renovate.json5:337` today is in the Go toolchain manager's comment ("builds, so they move in the go.mod toolchain group below"). The Req 3.4 comment sat at :337 when the review was written (f2f49af, 2026-11-23); it is at :403-404 today and :207-208 repeats it.
- **New since 2026-12-03:**
  - #478 (1149073, 2026-12-05) re-measured cosign v3.
    - `docs/CONVENTIONS.md:819` (register M5): "The owner's decision of 2026-12-05: stay on v2"; next date "2027-03-01: re-measure; a move to v3 needs all three".
    - `triage/LOG.md:4895-4950` and `data/spike-cosign-v3-2026-12-05.md` hold the results: Trivy 0.76.1 reads v3 bundles; Kyverno 1.19.2 reads them only with `type: SigstoreBundle`, which refuses the v2 signatures; cosign v3.1.6 has no `attest --replace`.
  - #495 (e2f28e8, 2026-12-08) merged a new major of a pinned tool.
    - `test/renovate/package.json:5` has `"renovate": "42.68.5"` and `.github/workflows/renovate.yml:65` has `renovate-version: 42.68.5@sha256:50ef...` (41.173.1 at 7c6024e).
    - Its commit message: "Renovate's security pull request moves the validator alone (test/renovate/package.json and its lockfile, 41.173.1 to 42.68.5, for GHSA-pfq2-hh62-7m96)".
    - That is the route of Req 3.14 (`requirements.md:168`: "SHALL open a fix pull request to its lowest fixed version whatever that dependency's update scope"; `renovate.json5:57-59`, `vulnerabilityAlerts: { enabled: true }`). So a tool's major reached a pull request without the dashboard being named as its route.
  - Since that merge the comment at `renovate.json5:207` ("41 → 44 is real today") names a pin that is no longer 41.
  - `docs/live-evidence.md:110` (row 3.4): "The dashboard (#5) holds eight majors pending approval on 2026-10-08 (grafana 13.2, cosign 3, renovate 44, four docker actions) ... No major has been approved, by choice."
- **Example today:** real.
  - cosign: the pin is 2.6.5 (`scripts/install-tool.sh:94`). v3 waits on the dashboard under the rule at `renovate.json5:402-407`, and the owner decided on 2026-12-05 to stay on v2 until the re-measure of 2027-03-01. Req 7.6 as written asks for a pull request; the rule opens none.
  - Renovate 42 (#495): a major that did arrive as a pull request, through the vulnerability alert route.
- **Run or read:** read, not run.
- **Not checked:**
  - The live Dependency Dashboard (issue #5), and whether a box was ticked there for the renovate 42 pull request; the tree does not say.
  - That a vulnerability fix passes `dependencyDashboardApproval` is taken from the commit message of e2f28e8 and the comment at `renovate.json5:43-56`, not measured.

## F86: Two dispatch inputs have no allowed values, and drill substitutes are checked only at dispatch
- **Status today:** still open. Req 7.7's sentence grew on 2026-12-08 (#498); the clause this finding is about is unchanged.
- **Evidence today:**
  - `catalogue-policy.yaml:319-321` (was :316-318): `image:` / `required: false` / `type: string`. :376-378 (was :373-375): `component:` / `required: false` / `type: string`.
  - `.github/workflows/build.yml:37-42` and `.github/workflows/e2e.yml:18-23`: the same two inputs, `type: string`.
  - `build.yml:93-95`: `if ! is_active "$DISPATCH_IMAGE"; then` / `echo "::error::dispatch names '${DISPATCH_IMAGE}', which is not in catalogue-policy.yaml's active set; ...` / `exit 1`. `e2e.yml:66-68` does the same for a component.
  - `catalogue-policy.yaml:334-337` (was :331-333): `drill: # task 16.8: the substitutes are triage.drills above` / `type: choice` / `options: [none, kev-outage, kev-synthetic]` / `default: none`.
  - `catalogue-policy.yaml:238-240` (was :235-237): `drills:` with `kev-outage` and `kev-synthetic`.
  - `scripts/triage-policy.sh:87-99`; :95-96: `if arg not in drills:` / `refuse(f"drill '{arg}' is not declared under triage.drills (declared: ...)")`. Its one caller is `rescan.yml:521-522`, on a dispatch with a drill other than none.
  - `requirements.md:284` (was :261), Req 7.7: "... each dispatch input a workflow accepts with its allowed values, a drill's substitute values beside it, its transparency log's address, and every address its scripts and workflows fetch a feed from."
  - Nothing in validate pairs drill options with substitutes. `drills` and `drill-feed` are read only by `scripts/triage-policy.sh`, its test, the shape cases of `scripts/lint-policy-schema_test.sh` and `rescan.yml:522` (grep over `scripts/`, `.github/`, `triage/rescan/`).
- **Changed since 2026-12-03:**
  - #498 (57a032d) amended Req 7.7. At 7c6024e it ended "... and each dispatch input a workflow accepts with its allowed values, a drill's substitute values beside it."; today two more items follow (the log's address, the feed addresses).
  - #494 (d247b73) added three comment lines at `catalogue-policy.yaml:8-10` (the +3 shift) and the schema with its lint. The schema types the shapes: `catalogue-policy.schema.yaml:143` is `drills: map(regex(r'^\s*https://'), key=str())`; :255-259 is `dispatch_input:` with `type: enum('string', 'choice', 'boolean', 'number', 'environment')` and `options: list(str(), required=False)`.
  - The schema does not pair them; its header at :14-16 says "a reference from one key to another ... which a schema cannot follow". The finding stands as it was.
  - `scripts/lint-workflow-policy.sh` and `scripts/triage-policy.sh` have no commit.
- **Options:**
  1. Doable. The sentence to narrow is at `requirements.md:284` and is longer than on 2026-12-03. The check of the pairs does not exist yet (run below).
  2. Doable; the same note on `requirements.md:284`.
  3. Doable as written. `scripts/lint-workflow-policy.sh:86-94` already holds `options` equal between a workflow and its declaration, and schema :259 admits an options list on any input.
  - For 1 and 2: track `policy-addresses_20261208` (phase 0 merged as #498) plans a phase 1 pull request that also edits `scripts/lint-workflow-policy.sh` (`workflows.<file>.env`, `conductor/tracks/policy-addresses_20261208/spec.md:112`) and reads Req 7.7. Its plan boxes are open in the tree.
- **New since 2026-12-03:** the two commits above. `docs/live-evidence.md:229` (row 7.10): "Neither a permissions block nor a dispatch input has been refused live".
- **Example today:** constructed, run.
  - A: the `kev-synthetic` line removed from `triage.drills`, the option left at `catalogue-policy.yaml:336`. The three policy checks of validate pass; the refusal comes only from `drill-feed kev-synthetic`, which on GitHub is `rescan.yml:522` in a dispatched rescan.
  - B: `kev-extra: https://example.invalid/kev.json` added under `triage.drills`, with no option for it. All three checks pass and no dispatch can choose it.
  - No real event: both declared drills have their substitutes today.
- **Run or read:** run. In `scratch6/f86/<case>`: the tree's policy file, schema, `.github/workflows` and the four scripts.
  - Each case ran `bash scripts/lint-policy-schema.sh .`, `bash scripts/lint-workflow-policy.sh .`, `bash scripts/release-policy.sh . check`, then `bash scripts/triage-policy.sh . drill-feed <name>`.
  - Baseline, A and B: the three checks exit 0 (`lint-policy-schema: catalogue-policy.yaml holds to catalogue-policy.schema.yaml (Req 7.12)`; `lint-workflow-policy: every workflow schedule, dispatch input and permissions block matches catalogue-policy.yaml`; `release-policy: public=true ...`).
  - A, `drill-feed kev-synthetic`: `::error::triage-policy: drill 'kev-synthetic' is not declared under triage.drills (declared: kev-outage) (catalogue-policy.yaml triage section, Req 6.49)`, exit 2.
  - B, `drill-feed kev-extra`: `https://example.invalid/kev.json`, exit 0.
- **Not checked:**
  - The other validate steps were not run on the altered files; only these three read the two sections, and the grep shows no other reader of `drills`.
  - No dispatch was made.
  - The live state of the phase 1 pull request of track `policy-addresses_20261208`.

## Seen on the way
- `chart/cert-manager/chart.yaml:31-34` gives the render and install command with `--repo https://charts.jetstack.io --version <the version above>`. `docs/CONVENTIONS.md:629-630` says `render-chart.sh` and the e2e installer "render or install the checked local file, never `--repo/--version`".
- `docs/live-evidence.md:91` (row 2.26) says the release-step lint judges "five steps, 2026-11-08". The lint counts nine steps after `relscan` at f127ebf.
