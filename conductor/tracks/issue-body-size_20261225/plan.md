# Implementation plan: A cve issue's body within GitHub's limit, and a refused issue that stops nothing

**Track ID:** issue-body-size_20261225
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-25
**Status:** [~] phases 0 and 1 written, not yet in a pull request

## Overview

Three phases. Phase 0 is the track and the criteria, one pull request: the owner confirms by merging and answers the four open questions by review, or leaves them as drafted. Phase 1 is the code, one pull request, built test first: the orchestrator dispatches a RED agent for one failing test and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). Phase 2 is the live reading after the merge.

Every expected value below was measured by the agent on a scratch prototype outside the worktree, on 2026-12-25, with the fixtures written here. A slice marked **guard** passes at once when the slice before it was built as planned; its RED is then a mutation, named with it, that the RED agent applies, sees fail, and takes back.

## Phase 0: the track and the criteria (one pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 6.3 and 6.56 reworded, 6.75 and 6.76 added, with their amendment note; the design's passage and four error-handling rows; ledger rows 6.75 and 6.76; task 26.6 with its subtasks, task 26.7 and the coverage rows
- [x] **0.3** The pull request; the owner merges (checkpoint) (#600)

## Phase 1: built (task 26.6.2 to 26.6.5, one pull request)

Dependency: phase 0 merged, with the owner's answers or the drafts. Written for the drafted answers (A, A, A, A).

### Side by side

| Lane | Files it changes | Can run beside |
| --- | --- | --- |
| A, the body | `triage/rescan/report.go`, `triage/rescan/report_test.go` | C in one tree; B only in a second worktree |
| B, the lifecycle | `triage/rescan/lifecycle.go`, `triage/rescan/evidence.go`, `triage/rescan/lifecycle_test.go` | C in one tree; A only in a second worktree |
| C, the filing script | `scripts/file-cve-issues.sh`, `scripts/file-cve-issues_test.sh` (both new) | A or B, in one tree |
| J, the join | `triage/rescan/lifecycle_test.go` | C or D, once A and B are done |
| D, the workflow | `scripts/lint-rescan-reads.sh`, its suite, `.github/workflows/rescan.yml`, `.github/workflows/validate.yml` | A or B, once C is done |
| E, the texts | documents only | nothing: last |

Why A and B do not share a tree: both are package `rescan`. A test that does not compile in one lane, which is how a RED on a new field looks in Go, stops every test of the package, the other lane's too. One after the other in one tree is the simple way: A, then B, with C beside either.

Inside a lane the slices run in their order.

### Fixtures the slices share

In `report_test.go` (lane A; J uses it too):

- `everyImage(n int) []TrivyReport`: for `i` from 0 to `n-1` the repository `fmt.Sprintf("ghcr.io/mm-weber/dhc/image-name-of-23ch-%04d", i)`, and for `p` in 0, 1 one report `rep(fmt.Sprintf("%s@sha256:%064x", repo, 2*i+p), vuln("CVE-2026-97047", "stdlib", "v1.27.4", "1.26.12, 1.27.5", "HIGH", "", ""))`.
- `threeImages() []TrivyReport`: `rep(alphaRef, v)`, `rep(bravoRef, v)`, `rep(charlieRef, v)` with `v := vuln("CVE-2024-4444", "p", "1", "2", "CRITICAL", "t", "https://x/4444")`.
- Every `Inputs` below also sets `Aperture: defaultAperture`, `EPSS: map[string]EPSSScore{}`, `KEV: map[string]bool{}`, `Existing: map[string]bool{}`, and takes the one issue `BuildIssues` returns.
- "The row" is the body's line that starts `| Affected images | `. "The second row" is the line that starts `| Images left out | `.

In `lifecycle_test.go` (lane B):

- `cutBody(id string, images []string, left string, pkgs ...string) string`: `issueBody(id, images, pkgs...)` with `" |\n\n### Package(s)"` replaced once by `" |\n| Images left out | " + left + " |\n\n### Package(s)"`.
- `std := []Package{{Name: "stdlib", Installed: "v1.26.3", Fixed: "1.26.4"}}` and `gone := []Package{{Name: "github.com/gone/pkg", Installed: "v1.0.0"}}`.
- The inputs are `baseLifecycle()` unless a slice says otherwise. In it grafana's SBOM holds `stdlib go1.26.4` and cert-manager-controller's `stdlib go1.27.0`.

### Lane A: the body (task 26.6.2)

Production file for every slice: `triage/rescan/report.go`.

- [x] **A1 RED and GREEN: a thousand images, each named once** (FR-1) (3eec1306)
  - Test: `report_test.go`, `TestBuildIssues_AThousandImagesAreNamedOnceWithinTheBudget`
  - Input: `Reports: everyImage(1000)`
  - Assert: `len(body) <= 60000` (the prototype gives 46,600 bytes); the row's cell split on `", "` has exactly 1,000 entries and entry `i` equals `fmt.Sprintf("ghcr.io/mm-weber/dhc/image-name-of-23ch-%04d", i)`; the body does not contain `@sha256:`; the body does not contain `Images left out`
  - Red today: 236,600 bytes and 2,000 entries (measured on the untouched code)
  - Change: `renderIssue` writes the row from the repositories, each once and sorted: `imageRepo` (in `lifecycle.go`, same package) of each entry of `f.Images`. `f.Images` itself is not changed
  - Existing test whose expectation changes, in this slice: `TestBuildIssues_BodyHasMarkerAndRequiredSections`. Its `mustContain` entries `grafanaRef` and `valkeyRef` (lines 264 and 265; the failure is reported at line 280) become the one entry `"| Affected images | ghcr.io/mm-weber/dhc/grafana, ghcr.io/mm-weber/dhc/valkey |"`. With the prototype over the whole Go module it is the only existing test that fails; `cmd/rescan-report`, `cmd/rescan-lifecycle` and the four other packages pass unchanged
- [x] **A2 RED and GREEN, or guard: sorted by name, a tag dropped like a digest** (FR-1) (6b397058)
  - Test: `report_test.go`, `TestBuildIssues_TheRowIsSortedByRepositoryName`
  - Input: four reports of `vuln("CVE-2024-5555", "p", "1", "2", "HIGH", "t", "https://x/5555")` for `"ghcr.io/mm-weber/dhc/app-b@sha256:" + strings.Repeat("1", 64)`, `"ghcr.io/mm-weber/dhc/app@sha256:" + strings.Repeat("2", 64)`, `"ghcr.io/mm-weber/dhc/app@sha256:" + strings.Repeat("3", 64)` and `"ghcr.io/mm-weber/dhc/app:1.0.0"`
  - Assert: the row is exactly `| Affected images | ghcr.io/mm-weber/dhc/app, ghcr.io/mm-weber/dhc/app-b |`; the body contains neither `@sha256:` nor `:1.0.0`
  - Why this input: the references sort `app-b@...` before `app:...` and `app@...`, because `-` sorts before `:` and `@`. The names sort `app` before `app-b`
  - Red after A1 only if the names kept the order of the references. Otherwise a guard; mutation: sort the references and then cut them, without sorting the names
- [x] **A3 RED and GREEN: names that do not fit are left out and counted** (FR-2) (6b397058)
  - Test: `report_test.go`, `TestBuildIssues_NamesThatDoNotFitAreLeftOutAndCounted`
  - Input 1: `everyImage(1500)`, no budget given. Assert: `IssueBodyBudget == 60000`; `len(body) <= IssueBodyBudget` (prototype: 59,974); the row has 1,290 names, the first `...-0000`, the last `...-1289`; the line after the row is exactly `| Images left out | 210 of 1500 |`
  - Input 2: `everyImage(1292)`. Assert: 1,290 names and the second row `| Images left out | 2 of 1292 |` (prototype: 59,972 bytes). Making room for the second row costs one more name than the count over the limit
  - Input 3: `everyImage(1291)`. Assert: 1,291 names and no second row (prototype: 59,986 bytes)
  - Red after A2: the constant does not exist; once it does, 69,596 characters and no second row
  - Change: `const IssueBodyBudget = 60000` with a comment saying why 60,000 and why bytes; `renderIssue` builds the body's other parts first and gives the two rows what is left: the largest number of names, from the start of the sorted list, with which the whole body is within the budget; the second row, `fmt.Sprintf("| Images left out | %d of %d |\n", leftOut, all)`, written directly under the row and only when a name is left out. The numbers carry no separator
- [x] **A4 RED and GREEN: a body at the budget is whole, one byte over is cut** (FR-2) (cf0e330e)
  - Test: `report_test.go`, `TestBuildIssues_ABodyAtTheBudgetIsWholeAndOneByteOverIsCut`
  - Input: `threeImages()`. First with no budget: `whole`, and `L := len(whole)` (prototype: 686)
  - Assert with `BodyBudget: L`: the body equals `whole` and has no second row
  - Assert with `BodyBudget: L - 1`: the body contains `"| Affected images | ghcr.io/mm-weber/dhc/alpha, ghcr.io/mm-weber/dhc/bravo |\n| Images left out | 1 of 3 |\n\n### Package(s)"` and `len(body) == L-1`. The dropped name saves 30 bytes and the second row costs 29
  - Assert with `BodyBudget: L - 2`: the row is `| Affected images | ghcr.io/mm-weber/dhc/alpha |`, the second row `| Images left out | 2 of 3 |`, and `len(body) == L-29`
  - Red after A3: `Inputs` has no field `BodyBudget`
  - Change: `Inputs.BodyBudget int`, documented: the most bytes a body takes; zero means `IssueBodyBudget`. `BuildIssues` hands it to `renderIssue`. `cmd/rescan-report/main.go` does not change
- [x] **A5 RED and GREEN, or guard: over the budget with no name, the body is still built** (FR-2) (f75d6086)
  - Test: `report_test.go`, `TestBuildIssues_ABodyOverTheBudgetWithNoNameIsStillBuilt`
  - Input: `threeImages()`, `BodyBudget: 100`
  - Assert: the row is exactly `| Affected images |  |` (two spaces); the second row is `| Images left out | 3 of 3 |`; the body contains `<!-- rescan-cve: CVE-2024-4444 -->` and the package line for `p`; `len(body) > 100` (prototype: 631)
  - Red after A4 only if the search for the number of names stops at one. Otherwise a guard; mutation: never go below one name
- [x] **A6 guard: the issue set keeps every platform manifest** (FR-3) (6b397058)
  - Test: `report_test.go`, `TestBuildIssues_ImagesKeepEveryPlatformManifest`
  - Input: `vuln("CVE-2024-6666", "p", "1", "2", "CRITICAL", "t", "https://x/6666")` reported for `alpha@sha256:` + 64 `a`, `alpha@sha256:` + 64 `b`, `bravo@sha256:` + 64 `c`, `bravo@sha256:` + 64 `d` (each under `ghcr.io/mm-weber/dhc/`), handed in the order d, a, c, b
  - Assert: `Issue.Images` equals the four references in the order a, b, c, d; the row is `| Affected images | ghcr.io/mm-weber/dhc/alpha, ghcr.io/mm-weber/dhc/bravo |`
  - Mutation: give `Issue.Images` the repository list. Why it matters: the step "Grype second opinion on CRITICAL" runs `grype` on each entry of `.images[]`
- [x] **A7 guard: the budget leaves room for the cells a later run rewrites** (FR-2) (cf0e330e)
  - Test: `report_test.go`, `TestRefreshIssueBody_GrowsLessThanTheBudgetLeavesFree`
  - Input: the body of `everyImage(1500)`; then `RefreshIssueBody(body, "CVE-2026-97047", Inputs{KEV: map[string]bool{"CVE-2026-97047": true}, KEVListed: map[string]string{"CVE-2026-97047": "2026-12-25"}})`
  - Assert: it reports a change; the body grew by exactly 21 bytes (prototype: 59,995 bytes after); `21 <= 65536-IssueBodyBudget`; the row and the second row are unchanged
  - Mutation: set `IssueBodyBudget` to 65,530

### Lane B: the lifecycle (task 26.6.3)

Production files: `triage/rescan/lifecycle.go` and `triage/rescan/evidence.go`. Test file for every slice: `triage/rescan/lifecycle_test.go`. No existing test of this file changes its expectation (the prototype passes them all).

- [x] **B1 RED and GREEN: the count is read back** (FR-4) (f75d6086)
  - Test: `TestParseCVEIssue_ReadsHowManyImagesWereLeftOut`
  - Input and assert 1: ``ParseCVEIssue(80, "OPEN", nil, cutBody("CVE-2026-00080", []string{grafanaRepo}, "1 of 2", "`stdlib` v1.26.3 → fixed in 1.26.4"))`` gives `LeftOut == 1`, `Affected == 2`, `Images == []string{grafanaRepo}` and one package
  - Input and assert 2: the same with `nil` images and `"3 of 3"` gives `LeftOut == 3`, `Affected == 3` and no image
  - Input and assert 3: `issueBody("CVE-2026-00080", []string{grafanaRepo})`, no second row, gives 0 and 0
  - Input and assert 4: a second row `some of them` gives 0 and 0
  - Red today: `CVEIssue` has neither field
  - Change: `CVEIssue.LeftOut int` (how many repositories the row left out when filed) and `CVEIssue.Affected int` (of how many); a pattern beside `imagesRe`, `(?m)^\|\s*Images left out\s*\|\s*(\d+) of (\d+)\s*\|\s*$`; `ParseCVEIssue` fills both. `imagesRe` and `packageRe` are not touched
- [x] **B2 RED and GREEN: a cut list is graded absent, with its reason** (FR-4) (a86dcbfc)
  - Test: `TestLifecycle_ACutListIsGradedAbsentWithItsReason`
  - Input: four open issues, each with `Images: []string{grafanaRepo}`: #80 `LeftOut: 1, Affected: 2, Packages: std`; #82 `LeftOut: 1, Affected: 2, Packages: gone`; #83 `Packages: std`; #85 `Packages: gone`
  - Assert for #80 and #82: `Label == "resolved:absent"`; the comment contains the line `- no bump is claimed, the finding is absent from every report: the issue's list of affected images was cut when it was filed, 1 of 2 left out, and the SBOMs of the images left out are not read` (192 characters, under the 400 a line may have); the comment contains neither `every occurrence bumped` nor `in no supported manifest's SBOM now`
  - Assert for the controls: #83 is `resolved:fixed` and #85 is `resolved:removed`, as today
  - Assert for #80: `Evidence.SBOM.Read` equals `[]string{grafanaAmd}`: the SBOMs of the images it names are still shown
  - Red after B1: #80 is `resolved:fixed` and #82 `resolved:removed`
  - Change: `closeAbsent` decides a cut list first, before `sbomGrade` is called: `is.LeftOut > 0` gives the grade `absent` and that one line
- [x] **B3 RED and GREEN, or guard: a cut list with no name reads no SBOM** (FR-4) (e8f3327d)
  - Test: `TestLifecycle_ACutListWithNoNameReadsNoSBOM`
  - Input: #81 `LeftOut: 3, Affected: 3, Packages: std`, no image; #84 `Packages: std`, no image
  - Assert for #81: `resolved:absent`; the comment contains `3 of 3 left out`; `Evidence.SBOM` is not nil and its `Read` and `Missing` are empty
  - Assert for the control #84: `resolved:fixed`, and `Evidence.SBOM.Read` has two entries, as today
  - Red after B2 in the evidence: `Read` lists both manifests, because `issueManifests` reads every SBOM for an empty list. Red in the grade too if B2 put its check behind that path
  - Change: `issueManifests` takes the path "every examined manifest" only for `len(is.Images) == 0 && is.LeftOut == 0`
- [x] **B4 RED and GREEN: the evidence file carries the count** (FR-4) (3b6f19d2)
  - Test: `TestLifecycle_ACutListsEvidenceCarriesTheCount`
  - Input: #80 and #83 as in B2
  - Assert: `json.Marshal` of #80's evidence contains `"filed_against":["ghcr.io/mm-weber/dhc/grafana"],"filed_against_left_out":1,"filed_against_total":2`; that of #83 contains neither `filed_against_left_out` nor `filed_against_total`
  - Red after B3: neither key is written
  - Change: in `evidence.go`, `Evidence.FiledAgainstLeftOut int` with `json:"filed_against_left_out,omitempty"` and `Evidence.FiledAgainstTotal int` with `json:"filed_against_total,omitempty"`, directly under `FiledAgainst`; `baseEvidence` sets both from the issue. `SchemaVersion` stays 1: every file without a cut list is byte for byte as before
- [x] **B5 guard: a close on coverage is unchanged** (FR-5) (e8f3327d)
  - Test: `TestLifecycle_ACoveredCloseOfACutListIsUnchanged`
  - Input, twice: `in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, nil, exception("CVE-2026-39822"))}` and the issue #26 `ID: "CVE-2026-39822", Images: []string{grafanaRepo}, Packages: []Package{{Name: "stdlib", Installed: "v1.26.3"}}`, once with `LeftOut: 1, Affected: 2` and once without
  - Assert: both are `resolved:accepted`, and the two comments are equal
  - Mutation: grade a cut list absent in `closeCovered` too
- [x] **B6 guard: an issue filed before is graded as before** (FR-5) (a86dcbfc)
  - Test: `TestLifecycle_AnIssueFiledBeforeIsGradedAsBefore`
  - Input, twice: ``issueBody("CVE-2026-27145", images, "`stdlib` v1.26.3 → fixed in 1.26.4")`` parsed by `ParseCVEIssue(22, "OPEN", nil, ...)`, with `images` once `{grafanaRepo + ":13-alpine3.23"}` (a tag, the shape of 65 entries in the filed issues) and once `{grafanaRepo + "@" + grafanaAmd, grafanaRepo + "@" + valkeyAmd}` (digests, the shape of 144)
  - Assert: `LeftOut == 0`, `Affected == 0`, `Images` equals the input; `Lifecycle` with that issue closes it `resolved:fixed`
  - Mutation: in `closeAbsent` replace `is.LeftOut > 0` by `true`

### Lane J: the join (after A and B)

- [x] **J1 guard: a body the reporter cut is read back by the lifecycle** (FR-2, FR-4) (3b6f19d2)
  - Test: `lifecycle_test.go`, `TestBuildIssues_ACutBodyIsReadBackByTheLifecycle`
  - Input and assert, each body built by `BuildIssues` and read by `ParseCVEIssue(1, "OPEN", nil, body)`: `threeImages()` with `BodyBudget: L-1` gives `Images == {"ghcr.io/mm-weber/dhc/alpha", "ghcr.io/mm-weber/dhc/bravo"}`, `LeftOut == 1`, `Affected == 3`; with `BodyBudget: 100` no image, 3 and 3; with no budget three images, 0 and 0; `everyImage(1500)` gives 1,290 images, 210 and 1,500
  - Mutation: write the second row as `210 of 1,500`, with a separator, and see the last case read 0 and 0

### Lane C: the filing script (task 26.6.4)

New files: `scripts/file-cve-issues.sh` and `scripts/file-cve-issues_test.sh`. Pattern: `scripts/lifecycle-apply.sh` and its suite (a header comment, `set -euo pipefail`, numbered cases with a one-line intent, the last line "all file-cve-issues tests passed").

The interface: `scripts/file-cve-issues.sh <issues.json> <aperture>`. `<issues.json>` is the reporter's list; each entry has `cve`, `title`, `body` and `labels`. `<aperture>` is what `scripts/triage-policy.sh . aperture` prints, for example `CRITICAL,HIGH`. `filed=N` and `failed=N` go to stdout and nothing else does; progress and `::error::` lines go to stderr. `gh` reads its token from `GH_TOKEN`.

The stub `gh` of the suite, on `PATH` in a fresh sandbox per case: it appends each call's arguments as one line to `$STUB_ARGV`; for `issue create` it copies the file named after `--body-file` to `$STUB_BODIES/<n>.md`, `n` counting the create calls from 1, and prints an issue URL; it fails with exit 1 and `HTTP 422: Validation Failed (body is too long (maximum is 65536 characters))` on stderr for a call whose arguments contain a line of `$STUB_FAILS`.

The set of three, used by cases 1, 2 and 7: entries `N` = 1, 2, 3 with `cve` `CVE-2026-000N`, `title` `CVE-2026-000N: HIGH in app`, `body` `"body N\n"`, `labels` `["cve","security","severity:high"]`.

- [x] **C1 RED and GREEN: three issues, the second refused** (FR-6) (2d01c91a)
  - Case 1 of the suite, intent "a refused issue is named and the others are still filed"
  - Input: the set of three; aperture `CRITICAL,HIGH`; `$STUB_FAILS` holds `CVE-2026-0002: HIGH in app`
  - Assert: exit 1; stdout is exactly the two lines `filed=2` and `failed=1`; stderr holds exactly one line starting `::error::file-cve-issues: CVE-2026-0002: `, and it contains `HTTP 422` and `(Req 6.76)`; the stub saw three `issue create` calls, titles 1, 2, 3 in that order, each with `--label cve,security,severity:high`; before the first of them it saw, in order, `label create cve --color B60205 --description "CVE tracked by the rescan cron"`, `label create security --color D93F0B --description "Security finding"`, `label create severity:critical --color B60205 --description "CRITICAL severity"`, `label create severity:high --color FBCA04 --description "HIGH severity"`
  - Red today: the script does not exist
  - Change: the script, its smallest form: the labels as the workflow step creates them today (a severity other than CRITICAL or HIGH gets the color `0E8A16`), then one `gh issue create` per entry, a failure counted and named, the loop going on, `exit 1` at the end if any failed
  - Case 2, a guard in the same slice, intent "a label that exists already is no error": `$STUB_FAILS` holds `label create`; exit 0, `filed=3`, `failed=0`, no `::error::` line. Mutation: drop the `|| true` behind a label call
- [x] **C2 RED and GREEN, or guard: a body over 131,072 bytes goes by file** (FR-6) (bded8584)
  - Case 3, intent "the body travels as a file, whatever its size"
  - Input: two entries, the first with the body `"small body\n"` (11 bytes), the second with 139,999 `x` and a newline (140,000 bytes). Build the set with `jq --rawfile`: an `--arg` of that size is itself refused by the system (measured)
  - Assert: exit 0; `filed=2`, `failed=0`; `$STUB_BODIES/1.md` has 11 bytes and `$STUB_BODIES/2.md` 140,000, each equal by `cmp` to `jq -j '.[i].body'` of the set; no line of `$STUB_ARGV` is longer than 1,000 characters
  - Red after C1 if C1 handed the body as `--body "$body"`: the call is refused with "argument list too long" and the entry counts as failed. Otherwise a guard; mutation: `--body "$(cat "$body_file")"`
  - Change: the body written with `jq -j` to a file in a `mktemp -d` folder removed by a trap, and handed over with `--body-file`
- [x] **C3 RED and GREEN: an empty list files nothing and asks nothing** (FR-7) (bded8584)
  - Case 4, intent "an empty list is nothing to file, and gh is not called"
  - Input: `[]`
  - Assert: exit 0; stdout `filed=0` and `failed=0`; `$STUB_ARGV` is empty, the label calls included; no `::error::` line
  - Red after C2: the labels are created before the list is looked at
- [x] **C4 RED and GREEN: a set that cannot be read is refused** (FR-7; open question 2, drafted exit 2) (537d3b1e)
  - Case 5, four inputs, intent "a set that cannot be read is refused by name, never read as empty": (a) a path that does not exist; (b) a file of zero bytes; (c) `{"a":1}`; (d) the set of three with the `title` of its second entry removed
  - Assert for each: exit 2; stdout empty; stderr holds one line starting `::error::file-cve-issues: the issue set <path> cannot be read`, with the path given; `$STUB_ARGV` is empty
  - Red after C3: measured on the prototype with jq 1.6, input (b) ends with `filed=0`, `failed=0` and exit 0 when the check is a plain `jq -e '<filter>' <file>`: jq prints nothing for an empty input and exits 0. The check therefore slurps: `jq -e -s 'length == 1 and (.[0] | type == "array" and all(.[]; <each field's type>))'`
  - Case 6, in the same slice, intent "a wrong call is a usage error": no argument, one, three, and an empty aperture each give exit 2, the line `::error::file-cve-issues: usage: file-cve-issues.sh <issues.json> <aperture>`, and no call of `gh`
- [x] **C5 guard: every issue refused** (FR-6) (bded8584)
  - Case 7, intent "every issue is tried even when each one fails": the set of three, `$STUB_FAILS` holds `issue create`; exit 1; `filed=0`, `failed=3`; three `::error::` lines, one per id, in order
  - Mutation: `break` after the first failure

### Lane D: the workflow (task 26.6.4; after C)

- [x] **D1 RED and GREEN: the step calls the script, and a lint holds it** (FR-6; open question 3, drafted yes) (facfdf69)
  - Test: `scripts/lint-rescan-reads_test.sh`, new cases after case 102, one per sentence of the rule
  - The rule, new in `scripts/lint-rescan-reads.sh`: the step with id `file_issues` (a) calls `scripts/file-cve-issues.sh "$OUT/issues.json"` on a line that ends `|| rc=$?`, with no other `||` in the step; (b) ends its run block with `exit "$rc"`; (c) holds no `gh issue create` and no `gh label create` of its own. A workflow without that step id is refused, not passed
  - Cases: the good step passes; a step that still loops over `gh issue create` is named; a call followed by `|| true` is named; a block without `exit "$rc"` is named; a job without the step id is named
  - Red: the cases fail because the rule is missing. Then, with the rule in, the real `rescan.yml` fails it, and the step is changed
  - Change in `.github/workflows/rescan.yml`, step "file new-CVE issues (Req 6.3)": its name, id, `if:` and `env:` stay. Its run block becomes: `set -euo pipefail`; `aperture=$(scripts/triage-policy.sh . aperture)` as a plain assignment; `rc=0`; `scripts/file-cve-issues.sh "$OUT/issues.json" "$aperture" > "${RUNNER_TEMP}/file-cve-issues.txt" || rc=$?`; `cat "${RUNNER_TEMP}/file-cve-issues.txt" >> "$GITHUB_OUTPUT"`; `exit "$rc"`
  - Change in the summary step: the line becomes `echo "- new CVE issues filed: ${{ steps.file_issues.outputs.filed || 0 }} of ${{ steps.report.outputs.count || 0 }} built"`. Rule R6 runs that block with every expression replaced by 0; the line survives it as "0 of 0 built"
  - Also green after it: `scripts/lint-rescan-steps.sh` (the step keeps `always()`), yamllint
- [x] **D2** The suite's step in `.github/workflows/validate.yml`, beside the one for `scripts/lifecycle-apply_test.sh`: name `file-cve-issues unit tests (Req 6.76; stub gh)`, `if: ${{ !cancelled() && steps.checkout.outcome != 'failure' }}` (held by `scripts/lint-validate-steps.sh`), `run: scripts/file-cve-issues_test.sh` (facfdf69)

### Lane E: the texts (task 26.6.5)

- [x] **E1** `docs/user-manual.md`: the rescan's workflow table, the section on cve issues (the row names repositories, the second row, what a cut list means for a close, where the digests are), the summary line "new CVE issues filed", the script reference table, and a troubleshooting row for a red filing step
- [x] **E2** `docs/lanes.md`: the node "File one issue per new finding" and the table row for the step "file new-CVE issues (Req 6.3)"
- [x] **E3** `triage/README.md`, where it describes what a cve issue holds
- [x] **E4** `.specs/dhc-catalogue-mvp/design.md`: the passage "Specified 2026-12-25" reworded to "As built", with what differs; the four error-handling rows checked against the code
- [x] **E5** One entry in `triage/LOG.md`: what changed, the measured numbers, what is not seen live
- [x] **E6** `.specs/dhc-catalogue-mvp/tasks.md`: 26.6.2 to 26.6.5 ticked with a done-note each; ledger rows 6.75 and 6.76 reworded to "built", still unexercised
- [ ] **E7** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] In `triage/rescan`: `go test ./...`, `go vet ./...`, `gofmt -l .` empty
- [x] `scripts/file-cve-issues_test.sh`; `scripts/lint-rescan-reads_test.sh` and `scripts/lint-rescan-reads.sh`; `scripts/lint-rescan-steps.sh`; `scripts/lint-validate-steps.sh`; yamllint
- [x] `node .claude/skills/ears-notation/scripts/ears-validator.js .specs/dhc-catalogue-mvp/requirements.md` (it exits 1 today on 24 older criteria; none of 6.3, 6.56, 6.75, 6.76 among them); `scripts/lint-live-evidence.sh`; `scripts/lint-conventions.sh`; `scripts/render-tracking.sh --check`; `scripts/lint-trust-table.sh`

## Phase 2: seen live (task 26.6.6)

Dependency: phase 1 merged. Nothing is induced: the catalogue's own next new finding is the event.

- [ ] **2.1** The first cve issue a scheduled rescan files after the merge: its row names repositories alone; the run's summary says how many were filed of how many built; the step's log shows the script
- [ ] **2.2** That issue's later close by the lifecycle: the grade, the images it was read on, the evidence file without the two keys
- [ ] **2.3** Ledger rows 6.75 and 6.76 with the run and the issue; one LOG entry; task 26.6.6 and task 26.6 ticked. Not seen live and said so in the rows: a cut list (more than 1,291 images under one finding) and an issue GitHub refuses

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-25 | 0.2 | Req 6.56 lost three lowercase articles beside its new clause | It failed the EARS check before this change (three lowercase against two uppercase), and no reworded criterion is to hold one | 24 failing criteria where there were 25; the meaning for an issue whose row is whole is unchanged |
| 2026-12-25 | 0.2 | `ParseCVEIssue` gains a reader for the second row | The decision's "ParseCVEIssue unchanged" is about the first row; `ParseIssuesJSON` drops the body, so the count has no other way into the lifecycle | Slice B1; `imagesRe` and `packageRe` untouched |
| 2026-12-25 | 0.2 | A cut list with no name reads no SBOM, in the grade and in the evidence file | `issueManifests` reads every SBOM for an empty list, the path of #325; found on the prototype, where the evidence file of such a close listed every manifest | Slice B3 |
| 2026-12-25 | 0.2 | The two count keys are in every evidence file of a cut issue, a covered close and a reopen too | All three copy the row into `filed_against`; without the keys a short list reads as whole | Open question 4, drafted A; the covered close's label and comment are held unchanged by slice B5 |
| 2026-12-25 | 0.2 | The check of the issue set slurps its input | On jq 1.6 a plain `jq -e` check passes a zero-byte file, and the script then says "nothing to file" | Slice C4, input (b) |
| 2026-12-25 | 0.1 | No paragraph on task group 26 added to `tasks.md` | The file has none for this group | Left as it is |
| 2026-12-26 | 26.6.7 | The title built after phase 1, in a pull request of its own | The owner's yes to option B of open question 1, given after #602 merged | One slice in `report_test.go` and `report.go`; the body and `Issue.Images` untouched, so rows 6.75 and 6.76 still wait for the same first issue |
