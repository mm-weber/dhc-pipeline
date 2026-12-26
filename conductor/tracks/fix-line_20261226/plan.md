# Implementation plan: What shows a fix when a close is graded, the scanner asked about the recorded version and the versions found

**Track ID:** fix-line_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-26
**Status:** [~] phase 0 written, not yet in a pull request

## Overview

Three phases. Phase 0 is the track and the criterion, one pull request: the owner confirms by merging and answers the open question by review, or leaves it as drafted. Phase 1 is the code and the rescan step, one pull request, built test first: the orchestrator dispatches a RED agent for one failing test and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). Phase 2 is the live reading.

How the values below were got. The agent built the change on a scratch copy of `triage/rescan` outside the worktree on 2026-12-26 and ran it: on a stand-in scanner inside the tests, and on Trivy 0.77.0 with its database of 2026-12-26T07:15:28Z. Built and run there: slices S1 to S7 and the script of S9 by hand on the real scanner. Not built: the command's flags (S8), the stub of S9, the workflow step and its lint rule (S10); their expected values follow from the parts that ran. A value marked **(reasoned)** was not run. No test of this plan needs the network, a scanner or a database.

## Phase 0: the track and the criterion (one pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 6.56 reworded, 6.78 added, with their amendment note; the design's passage and five error-handling rows; ledger row 6.78; task 26.7 with its subtasks
- [x] **0.3** The pull request; the owner merges (checkpoint): #608, merged 2026-12-26

## Phase 1: built (tasks 26.7.2 to 26.7.4, one pull request)

Dependency: phase 0 merged. Written for the drafted answer A to the open question; answer B adds a task of its own and changes no slice. One lane, the slices in their order.

### What the slices share

- **Files.** New: `triage/rescan/control.go`, `control_test.go`, `control_helpers_test.go`, `testdata/control/`, `triage/control-pairs.cdx.json`, `scripts/control-check.sh`, `scripts/control-check_test.sh`. Changed: `lifecycle.go`, `evidence.go`, `lifecycle_test.go`, `cmd/rescan-lifecycle/main.go` and `main_test.go`, `cmd/internal/inputs/inputs.go`, `.github/workflows/rescan.yml`, `.github/workflows/validate.yml`, `scripts/lint-rescan-reads.sh` and its test.
- **`comp`** in `lifecycle_test.go` writes a package URL as syft does, changed by S1's RED agent: `SBOMComponent{Type: "library", Name: name, Version: version, PURL: "pkg:golang/" + name + "@" + strings.TrimPrefix(version, "go")}`. So `comp("stdlib", "go1.27.5")` has the package URL `pkg:golang/stdlib@1.27.5`. No existing test fails by this alone.
- **The stand-in scanner**, written by S3's RED agent in `control_helpers_test.go`:
  - `decideWith(in LifecycleInputs, says func(c ControlCheck, ref string) (ControlFinding, bool)) LifecycleActions` runs `Lifecycle(in)` once, and for each of its `Checks` builds a `ControlAnswer{AskedAt: "2026-09-05T06:31:00Z", DocumentSHA256: <sha256 of c.Document in hex>, Findings: ...}` holding, for each `bom-ref` of the document, what `says` returns; sets `in.Control[c.Key()]`; returns `Lifecycle(in)`.
  - `decide(in LifecycleInputs, reported ...string) LifecycleActions` is `decideWith` with this rule: a component is reported, as `ControlFinding{ID: c.ID, Severity: "HIGH", Fixed: <the Fixed of the issue's first package>}`, when its `version` equals the recorded `Installed` of a package of that issue with its name, or when its `bom-ref` is one of `reported`.
- `…` is the one character `short` writes behind twelve digits of a digest. `grafanaAmd` is `sha256:cc46dc5b6979…`, `cmAmd` is `sha256:42a9c93208a9…`.
- The issue of most slices, called **#90**: `CVEIssue{Number: 90, ID: "CVE-2026-00090", State: "open", Images: []string{grafanaRepo, cmRepo}, Packages: []Package{{Name: "stdlib", Installed: "v1.27.4", Fixed: "1.26.12, 1.27.5"}}}` on `in := baseLifecycle()` with `in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.12"), comp("stdlib", "go1.27.5")}` and `in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.5")}`.

### The slices

- [x] **S1 RED and GREEN: the document holds each control and each version found** (FR-1)
  - Test: `TestControlDocument_HoldsEachControlAndEachVersionFound` in `control_test.go`
  - Input: `controlDocument(is, grafanaAmd, sbom)` with #90 as `is` and `sbom := []SBOMComponent{comp("google.golang.org/grpc", "v1.83.1"), comp("stdlib", "go1.26.12"), comp("stdlib", "go1.27.5")}`
  - Assert: `ok` is true, and `string(doc)` is exactly this text with one newline at its end:
    ```json
    {
      "bomFormat": "CycloneDX",
      "specVersion": "1.5",
      "version": 1,
      "components": [
        {
          "type": "library",
          "bom-ref": "pkg:golang/stdlib@v1.27.4",
          "name": "stdlib",
          "version": "v1.27.4",
          "purl": "pkg:golang/stdlib@v1.27.4"
        },
        {
          "type": "library",
          "bom-ref": "pkg:golang/stdlib@1.26.12",
          "name": "stdlib",
          "version": "go1.26.12",
          "purl": "pkg:golang/stdlib@1.26.12"
        },
        {
          "type": "library",
          "bom-ref": "pkg:golang/stdlib@1.27.5",
          "name": "stdlib",
          "version": "go1.27.5",
          "purl": "pkg:golang/stdlib@1.27.5"
        }
      ]
    }
    ```
  - Assert also: a second call gives the same bytes; with `sbom := []SBOMComponent{comp("google.golang.org/grpc", "v1.83.1")}` `ok` is false; with a package whose `Installed` is empty `ok` is false
  - Red today: `controlDocument` does not exist
  - Change, in `control.go`: `SBOMComponent` gains `Type string` with the tag `json:"type"` (in `lifecycle.go`). `purlParts(purl) (identity, version, rest string)` cuts a package URL with `packageIdentity`. `controlPURL(found, recorded string) string` is the found package URL with `url.PathEscape(recorded)` as its version. `controlDocument(is CVEIssue, manifest string, sbom []SBOMComponent) (doc []byte, byPackage map[string]packageCheck, ok bool)`: for each package of the issue with a recorded installed version, and each component named like it (`strings.EqualFold`) that is no `operating-system` entry and has a package URL, it adds the control, then the component, each package URL once, `bom-ref` equal to the package URL. Written with `json.Encoder`, `SetEscapeHTML(false)` and `SetIndent("", "  ")`, so an `&` of a package URL stays readable. `packageCheck` keeps the controls and every occurrence for the grade

- [x] **S2 RED and GREEN: an answer is read by bom-ref** (FR-2)
  - Test: `TestParseControlAnswer_ReadsAnAnswerByBOMRef`
  - Input: `testdata/control/quic-go.answer.json`, one line, recorded from Trivy 0.77.0 on 2026-12-26 for a document of `quic-go` v0.38.1, v0.38.2, v0.37.6 and v0.38.1+incompatible, then reduced with `jq` to CVE-2023-49295 and to the keys below, its time and file name rewritten:
    ```json
    {"SchemaVersion":2,"CreatedAt":"2026-12-26T14:05:09Z","ArtifactName":"quic-go.cdx.json","ArtifactType":"cyclonedx","Trivy":{"Version":"0.77.0"},"Results":[{"Target":"","Class":"lang-pkgs","Type":"gobinary","Vulnerabilities":[{"VulnerabilityID":"CVE-2023-49295","PkgName":"github.com/quic-go/quic-go","PkgIdentifier":{"PURL":"pkg:golang/github.com/quic-go/quic-go@v0.37.6","BOMRef":"pkg:golang/github.com/quic-go/quic-go@v0.37.6"},"InstalledVersion":"v0.37.6","FixedVersion":"0.40.1, 0.39.4, 0.38.2, 0.37.7","Status":"fixed","Severity":"MEDIUM"},{"VulnerabilityID":"CVE-2023-49295","PkgName":"github.com/quic-go/quic-go","PkgIdentifier":{"PURL":"pkg:golang/github.com/quic-go/quic-go@v0.38.1","BOMRef":"pkg:golang/github.com/quic-go/quic-go@v0.38.1"},"InstalledVersion":"v0.38.1","FixedVersion":"0.40.1, 0.39.4, 0.38.2, 0.37.7","Status":"fixed","Severity":"MEDIUM"},{"VulnerabilityID":"CVE-2023-49295","PkgName":"github.com/quic-go/quic-go","PkgIdentifier":{"PURL":"pkg:golang/github.com/quic-go/quic-go@v0.38.1%2Bincompatible","BOMRef":"pkg:golang/github.com/quic-go/quic-go@v0.38.1+incompatible"},"InstalledVersion":"v0.38.1+incompatible","FixedVersion":"0.40.1, 0.39.4, 0.38.2, 0.37.7","Status":"fixed","Severity":"MEDIUM"}]}]}
    ```
  - Assert: no error; `AskedAt` is `2026-12-26T14:05:09Z`; `Findings` has three keys; `Findings["pkg:golang/github.com/quic-go/quic-go@v0.38.1+incompatible"]` equals `[]ControlFinding{{ID: "CVE-2023-49295", Severity: "MEDIUM", Fixed: "0.40.1, 0.39.4, 0.38.2, 0.37.7"}}`, though the scanner echoes that package URL with `%2B`; no key ends in `@v0.38.2`
  - Assert also: `{"SchemaVersion":2,"CreatedAt":"2026-12-26T14:05:09Z","ArtifactType":"cyclonedx"}` is an answer with no finding (the scanner writes no `Results` key when it reports nothing). An error for each of `{"Results":[]}`, `not json` and `{"SchemaVersion":2,"ArtifactType":"container_image"}`; the first and third say "not the scanner's answer to a CycloneDX document". A `CreatedAt` of `2026-12-26T06:05:09.895695804-08:00` gives `AskedAt` `2026-12-26T14:05:09Z` **(reasoned)**; one that is no time is an error **(reasoned)**
  - Red today: `ParseControlAnswer` does not exist
  - Change, in `control.go`: `ControlAnswer{AskedAt, DocumentSHA256 string; Findings map[string][]ControlFinding}`, `ControlFinding{ID, Severity, Fixed string}`, `ParseControlAnswer(data []byte) (ControlAnswer, error)` keyed by `PkgIdentifier.BOMRef`

- [x] **S3 RED and GREEN: fixed on the scanner's answers, and no version compared** (FR-2)
  - Test: `TestLifecycle_FixedOnTheScannersAnswers`, with four cases on #90
  - Case 1, `decide(in)`: `Label` is `resolved:fixed`; `Comment` contains "- `stdlib` recorded v1.27.4 when filed; the scanner still reports CVE-2026-00090 on it (HIGH, fixed in 1.26.12, 1.27.5) and on no version found now: go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"
  - Case 2, `in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.26.11")}` and `decide(in, "pkg:golang/stdlib@1.26.11")`: `resolved:absent`; "- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:42a9c93208a9…; HIGH, fixed in 1.26.12, 1.27.5)"
  - Case 3, the same inputs through `decideWith`: `says` reports the control `pkg:golang/stdlib@v1.27.4` as HIGH and `pkg:golang/stdlib@1.26.11` as `ControlFinding{ID: c.ID, Severity: "MEDIUM", Fixed: "1.26.12, 1.27.5"}`, while `in.Aperture` stays CRITICAL and HIGH: `resolved:absent`, the line ending "(sha256:42a9c93208a9…; MEDIUM, fixed in 1.26.12, 1.27.5)"
  - Case 4, case 1's inputs through `decideWith`, the control reported in `grafanaAmd`'s document and nothing reported in `cmAmd`'s: `resolved:absent`; the line is "- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner no longer reports CVE-2026-00090 on that version itself, so its silence shows nothing on go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"
  - Red today: `LifecycleInputs` has no `Control`, `LifecycleActions` no `Checks`
  - Change:
    - `lifecycle.go`: `LifecycleInputs.Control map[string]ControlAnswer`, keyed by `ControlCheck.Key()`, which is `<issue number>/<manifest hex>`; `LifecycleActions.Checks []ControlCheck` with the tag `json:"-"`; `ControlCheck{Issue int; ID, Manifest string; Document []byte}`. `sbomGrade` keeps its two early answers (no package recorded; a manifest without components) and then calls `controlGrade`. `bumpedTo`, `fixForLine`, `compareVersions`, `digitsRe` and their comment leave; `sameVersion` and `normVersion` leave if nothing else calls them
    - `control.go`: `controlGrade(is, manifests, sboms, answers)` returns the grade, the lines, the packages' evidence, the checks wanted and the manifests still waiting. Per package: `removed` when no SBOM names it; else `not shown` when a version found is reported, or one is not read, or a control is not reported, the line giving the first of these that applies in that order; else `fixed`. One `not shown` makes the close absent; else one `fixed` makes it fixed; else removed
    - In this slice a close whose document has no answer is graded as if every answer were empty; S6 turns that into a hold
  - The existing tests, changed by this slice's RED agent (measured: with these changes every other test of the module passes):
    - every `Lifecycle(in)` in `lifecycle_test.go` becomes `decide(in)`, 56 places
    - `TestLifecycle_AnAbsentCloseCarriesWhatItsSBOMsShow`: its expected `PackageFound` and `PackageEvidence` values in the shape of S7; #71's grafana holds v1.82.1 beside v1.83.1, so `decide(in)` reports it as the control and the close stays absent
    - `TestLifecycle_FixedNeedsAFixedVersion`: renamed `TestLifecycle_FixedNeedsTheScannersSilence`. go1.26.3 in both SBOMs with `decide(in, "pkg:golang/stdlib@1.26.3")`: absent, "no fix shown". go1.26.4 and go1.27.0 with `decide(in)`: fixed. The assertions on `fixForLine` and `compareVersions` leave, 13 lines. Its `libssl3` components gain the package URL `pkg:apk/alpine/libssl3@3.5.8-r1?arch=x86_64&distro=alpine-3.23.0&upstream=openssl`: fixed **(reasoned)**
    - `TestLifecycle_AnEvidenceLineSaysItsVerdictOnOneLine`: "every occurrence bumped" becomes "and on no version found now", "not shown as bumped" becomes "no fix shown" with `decide(in, "pkg:golang/stdlib@1.26.3")`
    - `TestLifecycle_ACutListIsGradedAbsentWithItsReason`: the two claims a cut list must not make become "and on no version found now" and "in no supported manifest's SBOM now"
    - the comment above `std` and `gone`: "bumped" becomes "fixed"

- [x] **S4 RED and GREEN: a version the scanner is not known to read is not asked and shows nothing** (FR-1, FR-2)
  - Test: `TestReadableVersion_TheFormsRead`, a table on `readableVersion(purl)`:

    | Package URL | Read |
    | --- | --- |
    | `pkg:golang/stdlib@1.27.4`, `pkg:golang/stdlib@1.27` | yes |
    | `pkg:golang/stdlib@1.27rc1`, `@1.28beta1`, `@go1.27.4`, `@v1.27.4`, `@1.27.4.1`, `@(devel)`, `pkg:golang/stdlib` | no |
    | `pkg:golang/github.com/quic-go/quic-go@v0.38.1`, `@v0.38.1-0.20230801000000-0123456789ab`, `@v0.38.2-rc.1`, `@v0.38.1+incompatible` | yes |
    | `pkg:golang/github.com/quic-go/quic-go@0.38.1`, `@V0.38.1`, `@v0.38`, `@v0.38.x`, `@(devel)`, `@latest` | no |
    | `pkg:apk/alpine/libssl3@3.5.7-r1?arch=x86_64&distro=alpine-3.23.0`, `pkg:apk/alpine/openssh@9.3_p2-r0`, `pkg:apk/alpine/openssl@1.1.1w-r1`, `pkg:apk/alpine/x@1.0_git20240101-r0` | yes |
    | `pkg:apk/alpine/openssh@9.3_p1`, `@garbage`, `@9.3_p1-R3`, `@r3` | no |
    | `pkg:npm/lodash@4.17.21`, `@4.17.21-rc.1`, `@4.17.20+build` | yes |
    | `pkg:npm/lodash@v4.17.20`, `@4.17`, `@^4.17.20`, `@latest` | no |
    | `pkg:pypi/requests@2.31.0`, `pkg:deb/debian/openssl@3.0.11-1`, the empty string | no |
  - Test: `TestLifecycle_AVersionNotReadShowsNothing`. #90 with `in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.28rc1")}`, `decide(in)`: `resolved:absent`; "- `stdlib` recorded v1.27.4 when filed; no fix shown: the scanner is not known to read go1.28rc1 (sha256:42a9c93208a9…)"; the document for `cmAmd` among `Lifecycle(in).Checks` holds the control alone and does not contain "1.28rc1". The same with a component `SBOMComponent{Type: "library", Name: "stdlib", Version: "go1.27.5"}`, no package URL: absent, "is not known to read go1.27.5 (sha256:42a9c93208a9…)", and the document for `cmAmd` has `"components": []`: nothing of it could be asked
  - Red after S3: the release candidate is in the document, the stand-in is silent on it, and the close is `resolved:fixed`
  - Change, in `control.go`: four patterns and `readableVersion(purl string) bool` by the package URL's type: `^[0-9]+\.[0-9]+(\.[0-9]+)?$` for `pkg:golang/stdlib`; `^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$` for other `pkg:golang/`; `^[0-9]+(\.[0-9]+)*[a-z]?(_(alpha|beta|pre|rc|cvs|svn|git|hg|p)[0-9]*)*-r[0-9]+$` for `pkg:apk/`; `^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$` for `pkg:npm/`; false otherwise. `controlDocument` adds an occurrence only when it is read; the occurrence stays in the evidence with the answer `not read`. The comment above the patterns says each was measured on Trivy 0.77.0 and names the pairs file

- [x] **S5 RED and GREEN: an apk package is asked with its operating system and its source package** (FR-1)
  - Test: `TestControlDocument_AnApkPackageNamesItsSourceAndItsSystem`
  - Input: an issue recording `Package{Name: "libcrypto3", Installed: "3.1.2-r0", Fixed: "3.1.4-r0"}` and the SBOM `{Type: "operating-system", Name: "alpine", Version: "3.18.3"}`, `{Type: "library", Name: "libcrypto3", Version: "3.1.4-r0", PURL: "pkg:apk/alpine/libcrypto3@3.1.4-r0?arch=x86_64&distro=alpine-3.18.3&upstream=openssl"}`, `{Type: "library", Name: "alpine", Version: "1.0", PURL: "pkg:npm/alpine@1.0.0"}`
  - Assert, on the document parsed again: three components, the npm component not among them. The first is `{"type": "operating-system", "bom-ref": "os", "name": "alpine", "version": "3.18.3"}` with no `purl` key. The second has `bom-ref` and `purl` `pkg:apk/alpine/libcrypto3@3.1.2-r0?arch=x86_64&distro=alpine-3.18.3&upstream=openssl` and the properties `aquasecurity:trivy:SrcName` `openssl`, `aquasecurity:trivy:SrcVersion` `3.1.2-r0`. The third is the found one with `SrcVersion` `3.1.4-r0`. The text of the document contains `&upstream=openssl` and no `\u0026`. A component without `upstream` gets its own name as `SrcName`. An issue recording `Package{Name: "alpine", Installed: "0.9.0"}` on the same SBOM gets the entry, the control `pkg:npm/alpine@0.9.0` and `pkg:npm/alpine@1.0.0`: the operating-system entry is no occurrence
  - Measured on the real scanner with this document: reported for CVE-2023-5363 on the control, silent on 3.1.4-r0; with 3.1.3-r0 found, reported on both; without the two properties, silent on all
  - Red after S4: the document has no operating-system entry and no properties
  - Change, in `control.go`: the entry copied first, with `bom-ref` `os`; `asked(name, version, purl)` adds the two properties for a `pkg:apk/` package URL, the source name read from the `upstream` qualifier with `url.ParseQuery`

- [x] **S6 RED and GREEN: a close without an answer is held** (FR-3, FR-5)
  - Test: `TestLifecycle_ACloseWithoutAnAnswerIsHeld`
  - Case 1, #90 and `Lifecycle(in)` with no `Control`: `Close` is empty; `Held` and `Kept` each hold one entry for #90 with the reason "the control check gave no answer for manifest(s) sha256:42a9c93208a9…, sha256:cc46dc5b6979…, so nothing is graded and the close waits for the next run (Req 6.78)"; `Checks` holds two documents with the keys `90/42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa` and `90/cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170`
  - Case 2, the answers of `decide` with the `DocumentSHA256` of `cmAmd`'s answer replaced by 64 zeros: held, naming `sha256:42a9c93208a9…` alone
  - Case 3, beside #90 without answers: an issue closed as covered and an issue to reopen, taken from `TestLifecycle_CoveredWhereverListed` and `TestLifecycle_Reopen`: both are decided as in those tests
  - Case 4, without answers: a cut list (`cutBody`), an issue naming an image that holds no supported digest (as #76 of `TestLifecycle_AnAbsentCloseCarriesWhatItsSBOMsShow` does), an issue recording no package, #90 with `in.SBOMs[cmAmd] = []SBOMComponent{}`, and an issue recording `github.com/gone/pkg` v1.0.0 alone: each closes with the label and line it has today, `Held` stays empty, and `Checks` names none of them
  - Red after S5: #90 closes `resolved:absent` on the missing answers
  - Change, in `lifecycle.go`: `conclude` and `closeAbsent` return the checks wanted and the manifests waiting; `Lifecycle` appends the checks to `out.Checks` and, when a manifest waits, calls `hold` with the reason above and goes on. `controlGrade` counts a manifest as waiting when `answers` has no entry for its key or the entry's `DocumentSHA256` is not that of the document it just wrote

- [x] **S7 RED and GREEN: the evidence file says what was asked and what was answered** (FR-4)
  - Test: `TestLifecycle_AFixedCloseCarriesItsQuestionsAndAnswers`
  - Input: #90 with `Images: []string{cmRepo}` and `in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.5")}`, `decide(in)`
  - Assert: `Evidence.SchemaVersion` is 2; `json.Marshal(Evidence.SBOM.Packages)` is exactly
    ```json
    [{"name":"stdlib","recorded":"v1.27.4","fixed":"1.26.12, 1.27.5","shown":"fixed","controls":[{"manifest":"sha256:42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa","purl":"pkg:golang/stdlib@v1.27.4","answer":"reported","severity":"HIGH","fixed_now":"1.26.12, 1.27.5"}],"found":[{"manifest":"sha256:42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa","version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"}]}]
    ```
    `Evidence.SBOM.Checks` has one entry: `Manifest` is `cmAmd`, `AskedAt` is `2026-09-05T06:31:00Z`, and `Document`, parsed, equals the document of `Lifecycle(in).Checks[0]`, parsed
  - Assert also: case 2 of S3 gives the found entry `"answer":"reported","severity":"HIGH","fixed_now":"1.26.12, 1.27.5"` and `"shown":"not shown"`; S4's release candidate gives `"answer":"not read"`; a close graded before the scanner is asked (a cut list) gives `"shown":"not asked"`, `"controls":[]`, each found entry `"answer":"not asked"`, and `"checks":[]`; no evidence file of this test contains `null` or `bumped`
  - `TestLifecycle_AnAbsentCloseCarriesWhatItExamined`, `TestLifecycle_ACoveredCloseCarriesItsCoveringArtifacts` and `TestLifecycle_AReopenCarriesTheReportsThatNameItsFinding`: `schema_version` 2 in their expected files, nothing else
  - Red after S6: `PackageFound` has `Bumped`, and the schema is 1
  - Change, in `evidence.go`: `SchemaVersion: 2`. `SBOMEvidence.Checks []CheckEvidence` (`manifest`, `asked_at`, `document` as `json.RawMessage`). `PackageEvidence` gains `Shown string` (`shown`) and `Controls []PackageControl` (`controls`); `PackageControl{Manifest, PURL, Answer, Severity, FixedNow}` with the keys `manifest`, `purl`, `answer`, `severity,omitempty`, `fixed_now,omitempty`; `PackageFound{Manifest, Version, PURL, Answer, Severity, FixedNow}` with `manifest`, `version`, `purl`, `answer` and the same two; `Bumped` leaves. The four answers are constants: `reported`, `not reported`, `not read`, `not asked`. `absentEvidence` takes the packages and checks of the grade; `foundIn` serves the closes graded without the scanner

- [x] **S8 RED and GREEN: the command writes the documents, then reads the answers** (FR-3)
  - Tests, in `cmd/rescan-lifecycle/main_test.go`: `TestRescanLifecycle_WritesTheDocumentsItWantsAsked` and `TestRescanLifecycle_HoldsWithoutAnAnswer`
  - Fixture: `lifecycleFixture`'s SBOM in syft's spelling, `{"type":"library","name":"stdlib","version":"go1.26.4","purl":"pkg:golang/stdlib@1.26.4"}`
  - Assert 1: with `--control-dir <dir>/control --control-plan` the command exits 0, writes `control/22/b2ce3f12aabe499707298e184b631a12571b2bc29abe34c94865be976713e3e3.cdx.json` holding `pkg:golang/stdlib@v1.26.3` and `pkg:golang/stdlib@1.26.4`, and writes neither `actions.json` nor an evidence file
  - Assert 2: run again without `--control-plan`, after the test wrote beside that document an answer file, the same name ending `.answer.json`, reporting CVE-2026-27145 on the control alone, and `control/scanner.json` equal to the fixture's `trivy-version.json`: #22 closes `resolved:fixed`, and `evidence/22.json` has `schema_version` 2 and one entry under `sbom.checks`
  - Assert 3: without the answer file, or without `--control-dir`: exit 0, no close, #22 in `held`, and stdout holds "::error::issue lifecycle: #22 (CVE-2026-27145) held: the control check gave no answer for manifest(s) sha256:b2ce3f12aabe…"
  - Assert 4: `control/scanner.json` with another `UpdatedAt` than the fixture's: #22 held, and stdout names both database dates in one `::error::` line starting "::error::control check:" **(reasoned)**
  - `TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports` gets the answer of assert 2 in its fixture (measured: it is the one command test that fails without it)
  - Red after S7: the flags do not exist
  - Change: `inputs.LoadControl(dir string, run rescan.Scanner) (map[string]rescan.ControlAnswer, []string, error)` reads `scanner.json` with `rescan.ParseScanner` and returns no answer and one note when its version or database date differs from the run's; else, for each `<issue>/<hex>.cdx.json` with an `.answer.json` beside it, `ParseControlAnswer` and the document's SHA-256; a file that does not parse is a note, not an answer. `main.go`: `--control-dir`, `--control-plan`; in plan mode it removes the directory's old documents, writes `Lifecycle(in).Checks` and stops; else it loads the answers, prints each note as `::error::control check: …` and decides as today

- [x] **S9 RED and GREEN: the script asks the known pairs first, then every document** (FR-3)
  - Test: `scripts/control-check_test.sh`, with a stub `trivy` on `PATH` written by the test. The stub answers `version --format json` with `{"Version":"0.77.0","VulnerabilityDB":{"UpdatedAt":"2026-12-26T07:15:28Z"}}`. For `sbom … --output <file> <document>` it writes an answer built with `jq` from the document: one vulnerability, with `PkgIdentifier.BOMRef`, for each component whose `dhc:control:expect` starts with `reported` (under the id that property names) and for each `bom-ref` listed in `$STUB_REPORTED` (under `$STUB_ID`). It appends its arguments to `$STUB_LOG`. `$STUB_FAIL` names a document it fails on with exit 1 and a line on stderr; `$STUB_WRONG` names a `bom-ref` it leaves out
  - Cases and expected values (measured on the real scanner with the prototype of this script; the stub's cases are **(reasoned)** from them):
    1. two documents under `<dir>/548/` and `<dir>/552/`, the pairs file of this slice: exit 0; `<dir>/scanner.json`, `<dir>/pairs.answer.json` and one `.answer.json` beside each document; the log shows the pairs asked before any document, and every `sbom` call with `--skip-db-update`, `--offline-scan`, `--config ""`, `--ignore-policy ""`, `--ignorefile ""`, `--format json`, and with none of `--vex`, `--severity`, `--ignore-status`
    2. `STUB_WRONG=pkg:npm/lodash@4.17.20`: exit 1; stdout holds "::error::control check: the scanner does not answer the known pairs as recorded, so nothing it says today is read: pkg:npm/lodash@4.17.20 expected reported for CVE-2021-23337"; no document asked, no `.answer.json` written
    3. `STUB_FAIL` on one of three documents: exit 1; "::error::control check: no answer for 9/bad: " and the stub's line; the other two answered; no file left for the failed one
    4. a pairs file without any `dhc:control:expect`: exit 1, "no pair in"
    5. `TRIVY_SEVERITY=HIGH` in the environment: exit 1 before the stub is called, the reason of `trivy-env-check.sh` in the line
    6. no document at all: exit 0 after the pairs; stdout holds "control check: 13 known answers as recorded (trivy 0.77.0, database 2026-12-26T07:15:28Z); 0 documents asked"
  - `TestControlPairs_EveryFormHasItsPair` in `control_test.go` reads `../control-pairs.cdx.json`: every component with the property is read by `readableVersion`; each of the four types has one `reported` and one `silent` entry at least; `bom-ref` equals `purl` in each
  - The pairs file `triage/control-pairs.cdx.json`: CycloneDX 1.5, the entry `{"type": "operating-system", "bom-ref": "os", "name": "alpine", "version": "3.18.3"}` and 13 components, each with `bom-ref` equal to `purl` and the property `dhc:control:expect`; the apk ones also with `SrcName` and `SrcVersion`. All 13 answered as recorded by Trivy 0.77.0 on 2026-12-26, in one document:

    | Package URL | Expect |
    | --- | --- |
    | `pkg:golang/stdlib@1.27.4`, `pkg:golang/stdlib@1.27` | reported CVE-2026-97048 |
    | `pkg:golang/stdlib@1.27.5` | silent CVE-2026-97048 |
    | `pkg:golang/github.com/quic-go/quic-go@v0.38.1`, `@v0.38.1-0.20230801000000-0123456789ab`, `@v0.38.1+incompatible` | reported CVE-2023-49295 |
    | `pkg:golang/github.com/quic-go/quic-go@v0.38.2` | silent CVE-2023-49295 |
    | `pkg:apk/alpine/libcrypto3@3.1.3-r0?arch=x86_64&distro=alpine-3.18.3&upstream=openssl` (source `openssl`) | reported CVE-2023-5363 |
    | `pkg:apk/alpine/libcrypto3@3.1.4-r0?arch=x86_64&distro=alpine-3.18.3&upstream=openssl` (source `openssl`) | silent CVE-2023-5363 |
    | `pkg:apk/alpine/openssh@9.3_p1-r3?arch=x86_64&distro=alpine-3.18.3` (source `openssh`) | reported CVE-2024-6387 |
    | `pkg:apk/alpine/openssh@9.3_p2-r3?arch=x86_64&distro=alpine-3.18.3` (source `openssh`) | silent CVE-2024-6387 |
    | `pkg:npm/lodash@4.17.20` | reported CVE-2021-23337 |
    | `pkg:npm/lodash@4.17.21` | silent CVE-2021-23337 |
  - Red today: the script does not exist
  - Change: `scripts/control-check.sh <root> <dir> <pairs>`, `set -uo pipefail`. It runs `trivy-env-check.sh <root>` and stops on its exit 1 or 2 with its reason in an `::error::control check:` line; writes `trivy version --format json` to `<dir>/scanner.json`; asks the pairs and compares with `jq`; then asks every `<dir>/<issue>/<hex>.cdx.json` in sorted order, writing to a `.part` file that becomes `.answer.json` only when the scanner exited 0 and the file is an answer to a CycloneDX document. Exit 1 at the end when one document got no answer. `validate.yml` gains the step that runs the test, beside the other script tests

- [x] **S10 RED and GREEN: the rescan asks before it decides, and the lint holds that shape** (FR-3)
  - Test: `scripts/lint-rescan-reads_test.sh`, four mutations of `rescan.yml`, each refused by name of rule R13: the step `lifecycle_control` removed; it moved behind the step `lifecycle`; `--control-dir` removed from the step `lifecycle`; `scripts/control-check.sh … || true`. The file as changed passes
  - Red today: the lint knows no R13 and passes all four
  - Change:
    - `.github/workflows/rescan.yml`, a step between `lifecycle_earlier` and `lifecycle`, id `lifecycle_control`, named "issue lifecycle, the scanner asked about the versions a close rests on (Req 6.78)", `if: always() && steps.lifecycle_evidence.outcome == 'success'`. Its run block calls `go -C triage/rescan run ./cmd/rescan-lifecycle` with the decision's flags except `--evidence-dir` and `--out`, plus `--control-dir "$OUT/lifecycle/control" --control-plan`, then `scripts/control-check.sh . "$OUT/lifecycle/control" triage/control-pairs.cdx.json`. The step `lifecycle` gains `--control-dir "$OUT/lifecycle/control"` and keeps its `if:`, so it runs after a red check and holds what has no answer
    - The scans of that job leave the day's database in Trivy's cache and the script passes `--skip-db-update`, so the check reads the database the scans read; `inputs.LoadControl` refuses another one
    - `scripts/lint-rescan-reads.sh`, rule R13: the step `lifecycle_control` exists, lies after `lifecycle_earlier` and before `lifecycle`, calls the command with `--control-plan` and the script with no `||` on its line; the step `lifecycle` passes `--control-dir` with the same directory
    - If the two calls ever pass different inputs, the documents differ and each such close is held with its `::error::` line: no rule compares the flag lists
    - The folder `rescan-out/lifecycle/control` is part of the artifact that already uploads `rescan-out/`

- [x] **S11 guard: nothing orders two versions** (FR-2)
  - Test: `TestControl_NoVersionIsCompared` in `control_test.go` reads `lifecycle.go`, `control.go` and `evidence.go` and fails when one of them contains `bumpedTo`, `fixForLine`, `compareVersions`, `digitsRe` or the word "Bumped"
  - A guard: it passes at once after S7. Its RED is a mutation: the RED agent restores `compareVersions` from the parent commit, sees the test fail naming it, and takes it back

### The texts (task 26.7.4)

- [x] **T1** `docs/user-manual.md`, the paragraph on how a cve issue closes and the `jq` recipe on evidence files: what `resolved:fixed` rests on, in the four steps of the spec; what it does not claim (that an image changed); the lines a reader meets; a held close and what to do (read the `::error::` line; a stale pair is replaced in `triage/control-pairs.cdx.json` by pull request). The recipe that repeats a check: `git show <commit>:evidence/<n>.json | jq '.sbom.checks[0].document' > check.cdx.json`, then `trivy sbom --skip-db-update --offline-scan --config "" --ignore-policy "" --ignorefile "" --format json check.cdx.json | jq -r '.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID == "<id>") | .PkgIdentifier.BOMRef'`, and that its answer is the one of the reader's database
- [x] **T2** `triage/README.md`, the step that names the labels; one paragraph on the pairs file and when to change it (a pair gone stale, a new package type with its form)
- [x] **T3** `.specs/dhc-catalogue-mvp/design.md`: the passage "Specified 2026-12-26" reworded to "As built", with what differs; the sentence on "the fix on the installed version's release line"; the five error-handling rows no longer "not built yet"
- [x] **T4** One entry in `triage/LOG.md`: what changed, what was measured with its kind (generated documents, Trivy 0.77.0), the limits, what is not seen live
- [x] **T5** `.specs/dhc-catalogue-mvp/tasks.md`: 26.7.2 to 26.7.4 ticked with a done-note each; ledger row 6.78 reworded to "built", still unexercised
- [ ] **T6** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] In `triage/rescan`: `go test ./...`, `go vet ./...`, `gofmt -l .` empty
- [ ] `scripts/control-check_test.sh`, `scripts/lint-rescan-reads_test.sh`, `scripts/lint-rescan-reads.sh`
- [ ] `node .claude/skills/ears-notation/scripts/ears-validator.js .specs/dhc-catalogue-mvp/requirements.md` (it exits 1 on 24 older criteria; neither 6.56 nor 6.78 among them); `bash scripts/lint-live-evidence.sh .`; `bash scripts/lint-conventions.sh .`; `bash scripts/lint-trust-table.sh .`; `bash scripts/lint-time.sh .`; `bash scripts/lint-log-anchors.sh all .`; `scripts/render-tracking.sh --check`

## Phase 2: seen live (task 26.7.5)

Dependency: phase 1 merged. One reading comes with the next scheduled rescan, the other by nature.

- [ ] **2.1** The daily drill, on the first scheduled rescan after the merge: the step `lifecycle_control` is green and its log holds "control check: 13 known answers as recorded" with the scanner version and the database date of that run. This runs on every rescan from then on, whether or not an issue closes
- [ ] **2.2** The first close on absence that reaches the check, as #546, #548, #549 and #550 would: its package line; in its evidence file, one document per manifest, each control `reported`, each found version's `answer`; the recipe of T1 run once on that file
- [ ] **2.3** Ledger row 6.78 with the runs and the issue; one LOG entry; task 26.7.5 and task 26.7 ticked. Not seen live unless such a day comes, and said so in the row: a version not read, a silent control, a held close

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-26 | 0.2 | The first draft of this track compared versions (a plain release at the fixes of its line). It is withdrawn | The owner's decision of 2026-12-26: the scanner is asked, and no version arithmetic decides a grade | Req 6.78 rewritten; the draft and its measured numbers are in the spec under "Considered and not built" |
| 2026-12-26 | 0.2 | One document per issue and platform manifest, where the decision as handed to the agent said one per package | Measured: an apk answer needs each image's operating-system entry and its source package, and the evidence is per manifest | Spec, "The parts"; slices S1 and S5 |
| 2026-12-26 | 0.2 | An answer is matched by `bom-ref`, not by package URL, and Go's `1.27rc1` spelling is not read | Measured: the scanner rewrites the package URL it echoes (`+` to `%2B`); CVE-2026-33818 is not reported on `1.27rc1` though that version precedes its fix 1.27.0-rc.3 | Slices S2 and S4 |
| 2026-12-26 | 0.2 | A failed check holds the close, where "graded absent" was the other candidate | A closed issue's label is never graded again; a held issue is decided by the next run | Req 6.78, FR-3, slice S6 |
| 2026-12-26 | 0.2 | Whether each image changed is not specified | No record in the repository holds, per image, the versions a finding was reported on: old issue digests, the status data of the run before and the earlier attested reports each know one instant | Stated as a limit; open question 1, drafted A |
| 2026-12-26 | S4b | A slice more than planned: a version's `+` is always asked as `%2B`, on the control and on the version found, and the `+incompatible` pair is spelled so. The tables of S4 and S9 still show the plain `+` | Measured 2026-12-26 on Trivy 0.77.0: of two components that are the same package and version in two spellings the scanner answers for one. A control with `+` beside the same version found as `%2B` read as fixed; 8 of 757 package URLs of ten real SBOMs hold `%2B`, and the plan would have read none of them | `askedPURL` in `control.go`, with its tests |
| 2026-12-26 | S3 | The grade reads only findings that carry the issue's own id | A trial that took any finding on the control as an answer graded a wrong `resolved:fixed` | Three cases more in S3's table |
| 2026-12-26 | S2, S6 | An answer without `CreatedAt`, or with a finding that has no `BOMRef` or no id, is refused; two cases more hold an answer that belongs to another document | Each could have counted as silence | `ParseControlAnswer`; S6 cases 5 and 6 |
| 2026-12-26 | S9 | The script was built beside S1, clears old answers when it starts, and a pair expected silent but reported is refused too. The pairs test also holds the source name and version of an apk pair | The script does not depend on the module; an answer of an earlier run must not be read as today's | `scripts/control-check_test.sh`; `TestControlPairs_EveryFormHasItsPair` |
| 2026-12-26 | S8 | Plan mode needs neither `--out` nor `--evidence-dir`, and clears only files of the check's own shapes; a missing `scanner.json` or another scanner version is a note, exit 0, and the close is held | The plan named neither; a mistyped directory must not cost a file | `clearControl`, `LoadControl` |
| 2026-12-26 | S10 | R13 also holds the exact `if:` of the step `lifecycle` | No rule refused a condition that skips the decision after a red check, which would leave a held close unnamed | `scripts/lint-rescan-reads.sh`, case 104 |
| 2026-12-26 | S7 | The evidence's shape was left to S7 whole; `purl` in the evidence is the one asked, and a version not read that equals its control says `reported` when the scanner reports it | One slice changes the file once; the file has to show the question as it was put | `evidence.go` |
