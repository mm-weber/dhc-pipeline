# Implementation plan: What shows a package bumped, each found version held to the fixes of its own line

**Track ID:** fix-line_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-26
**Status:** [~] phase 0 written, not yet in a pull request

## Overview

Three phases. Phase 0 is the track and the criterion, one pull request: the owner confirms by merging and answers the two open questions by review, or leaves them as drafted. Phase 1 is the code, one pull request, built test first: the orchestrator dispatches a RED agent for one failing test and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). Phase 2 is the live reading.

Every expected value below was measured by the agent on a scratch prototype outside the worktree, on 2026-12-26, with the inputs written here. A slice marked **guard** passes at once when the slices before it were built as planned; its RED is then a mutation, named with it, that the RED agent applies, sees fail, and takes back.

## Phase 0: the track and the criterion (one pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 6.56 reworded, 6.78 added, with their amendment note; the design's passage and two error-handling rows; ledger row 6.78; task 26.7 with its subtasks and the coverage row
- [ ] **0.3** The pull request; the owner merges (checkpoint)

## Phase 1: built (task 26.7.2 and 26.7.3, one pull request)

Dependency: phase 0 merged, with the owner's answers or the drafts. Written for the drafted answers (A to question 1, B to question 2). One lane, the slices in their order: each changes `triage/rescan/lifecycle.go` and `triage/rescan/lifecycle_test.go`.

### What the slices share

- In `lifecycle_test.go`, written by S2's RED agent: `type bump struct{ found string; want bool }` and `checkBumps(t *testing.T, recorded, fixed string, cases ...bump)`, which reports each case where `bumpedTo(Package{Name: "p", Installed: recorded, Fixed: fixed}, c.found)` is not `c.want`, naming recorded, fixed and found.
- A row below reads: recorded; fixed in; each found version with what is wanted. One row is one call of `checkBumps`.
- `…` is the one character `short` writes behind twelve digits of a digest.

### The slices

- [ ] **S1 RED and GREEN: each version found is held to the fixes of its own line** (FR-1)
  - Test: `TestLifecycle_EachVersionFoundIsHeldToTheFixesOfItsOwnLine`
  - Input: `in := baseLifecycle()`; `in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.12"), comp("stdlib", "go1.27.5")}`; `in.Issues` is a `[]CVEIssue` of two: `{Number: 90, ID: "CVE-2026-00090", State: "open", Images: []string{grafanaRepo}, Packages: []Package{{Name: "stdlib", Installed: "v1.27.4", Fixed: "1.26.12, 1.27.5"}}}`, and the same as number 91, `CVE-2026-00091`, with `Installed: "v1.26.11", Fixed: "1.26.12, 1.27.6"`
  - Assert for #90, on `closeFor(t, Lifecycle(in), 90)`: `Label` is `resolved:fixed`; `Comment` contains "- `stdlib` recorded v1.27.4 when filed; every occurrence bumped; fixed in 1.26.12, 1.27.5; now go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)"; `Evidence.SBOM.Packages[0].Found` equals `[]PackageFound{{Manifest: grafanaAmd, Version: "go1.26.12", Bumped: true}, {Manifest: grafanaAmd, Version: "go1.27.5", Bumped: true}}`
  - Assert for #91: `Label` is `resolved:absent`; `Comment` contains "- `stdlib` recorded v1.26.11 when filed; not shown as bumped, the scanner stopped reporting it; fixed in 1.26.12, 1.27.6; still go1.27.5 (sha256:cc46dc5b6979…)"; `Found` is the same two entries with `Bumped` true, then false; `json.Marshal` of its `Evidence` contains `{"manifest":"` + `grafanaAmd` + `","version":"go1.27.5","bumped":false}`
  - Red today: #90 is `resolved:absent`, its line ending "still go1.26.12 (sha256:cc46dc5b6979…)", its flags false, true; #91 is `resolved:fixed`, its flags true, true
  - Change, in `lifecycle.go`:
    - `type release struct{ nums []int; rev int }`: the numbers, three at least, a missing one 0, and apk's revision. Its `compare` goes through the numbers in turn, a missing one as 0, then `rev`
    - `releaseRe`, the pattern `^(\d+(?:\.\d+)*)(?:-r(\d+))?(?:\+[A-Za-z.-]+)?$`, and `readRelease(version string) (release, bool)`, which matches it on `normVersion(version)`; a number `strconv.Atoi` refuses is not read
    - `bumpedTo`: the same version is false and no recorded fix is true, both as today. Then a found version that is not read is false. Then over `strings.Split(p.Fixed, ",")`: a fix that is not read returns false; `aboveAll` turns false when the found version is below a fix; for a fix with the same first two numbers `onLine` turns true, and `aboveLine` false when the found version is below it. It returns `aboveAll || onLine && aboveLine`
    - `fixForLine`, `compareVersions` and `digitsRe` leave. With them leave, in `TestLifecycle_FixedNeedsAFixedVersion`, the assertion on `fixForLine` and the table and last assertion on `compareVersions`, 13 lines; the rest of that test passes unchanged, as does every other test of the module (measured after this slice alone, after S2 and after S3). The comment above `bumpedTo` states the rule and names Req 6.78
- [ ] **S2 RED and GREEN: a fix that is a pre-release counts as the release it precedes** (FR-2)
  - Test: `TestBumpedTo_APreReleaseFixCountsAsTheReleaseItPrecedes`
  - Rows:
    - v1.26.3; `1.25.11, 1.26.4, 1.27.0-rc.2`; true for go1.27.0, go1.27, go1.27.1, go1.28.0, go1.26.4, go1.25.12; false for go1.26.3, go1.25.10
    - v1.82.1; `1.82.2, 1.83.2, 1.85.0-dev.0.20260825072537-93e31b48545e`; true for v1.85.0, v1.83.2; false for v1.84.0, v1.83.1
    - v1.0.3; `1.0.4-0.20180125103619-43913f2f4fbd`; true for v1.0.4; false for v1.0.3
    - v1.26.3; `1.25.11, 1.26.4, 1.27rc2`; true for go1.27.0
    - v1.5.9; `1.5.3, 1.6.0-beta.0.0.20250730135146-231dc69723f3, 1.6.1, 1.7.0-rc.0`; true for v1.6.1; false for v1.6.0
  - Red after S1: the eleven wanted true are false, since a fix that is no plain release is not read
  - Change: `readRelease(version string, precedes bool)`. With `precedes`, a version `releaseRe` refuses is tried on `precedesRe`, the pattern `^(\d+(?:\.\d+)*)(?:-(?:r\d*[^\d]|[^r]).*|(?:rc|beta)\d+)$`: its numbers are taken, `rev` is 0. `bumpedTo` reads the found version with `false` and each fix with `true`
- [ ] **S3 RED and GREEN: a fix that is a pseudo-version of 0.0.0 is not read** (FR-2)
  - Test: `TestBumpedTo_AFixThatIsAPseudoVersionOfZeroIsNotRead`
  - Rows:
    - v0.0.0-20250101000000-aaaaaaaaaaaa; `0.0.0-20250806193153-183891f8d535`; false for v0.1.0, v2.3.1
    - v0.0.0-20210921155107-089bfa567519; `0.0.0-20220314234659-1baeb1ce4c0b`; false for v0.17.0
    - v1.2.2; `0.0.0-20250806193153-183891f8d535, 1.2.3`; false for v1.2.3
    - v0.0.0-20250101000000-aaaaaaaaaaaa; `0.0.1-0.20250806193153-183891f8d535`; true for v0.0.1, v0.1.0
  - Red after S2: the four wanted false are true, since such a fix reads as 0.0.0 and every release is above it. This red is also the slice's mutation: the condition taken out again
  - Change: in `readRelease`, with `precedes`, a version `precedesRe` matches whose numbers are all 0 is not read
- [ ] **S4 guard: a plain release alone, at the fixes of its line** (FR-1, FR-2, FR-3)
  - Test: `TestBumpedTo_OnlyAPlainReleaseAtItsFixesShowsABump`
  - Rows on what is found:
    - v1.5.0; `1.5.1`; false for v1.5.1-0.20251027222923-cbe5f845dc7b; true for v1.5.1, v1.5.1+incompatible
    - v1.26.3; `1.25.11, 1.26.4, 1.27.0-rc.2`; false for go1.27rc1, go1.27rc3
    - v1.27.4; `1.26.12, 1.27.5`; false for go1.28rc1, `go1.27.5 X:boringcrypto`, `latest`; true for go1.27.10, go1.28.0
    - 1.2.3-1; `1.2.3-4`; false for 1.2.3-3
    - 1.2.3+dfsg-0; `1.2.3+dfsg-2`; false for 1.2.3+dfsg-1
  - Rows on the line:
    - 1.25.10; `1.25.11, 2.0.3`; false for 1.26.3; true for 1.25.11, 2.0.3
    - v1.25.10; `1.25.11, 1.27.5`; false for go1.26.3, go1.27.4; true for go1.25.11
    - 2.3.0; `2.3.1, 3.0.1`; false for 2.4.0, 3.0.0; true for 2.3.5, 3.0.1
    - v1.26.2; `1.26.4`; false for go1.26.3, go1.26; true for go1.26.4
  - Rows on apk's revision:
    - 3.5.6-r0; `3.5.7-r1`; false for 3.5.7-r0; true for 3.5.7-r1, 3.6.0-r0
    - 3.5.6-r0; `3.5.7-r9`; true for 3.5.7-r10
    - 1.3-r0; `1.3-r1`; true for 1.3-r1, 1.3.1-r0
  - Rows on a fix that cannot be read, and on none:
    - 2024a; `2025b`; false for 2025a, 2026
    - 9.9_p1-r0; `9.9_p2-r0`; false for 10.0-r0
    - v1.26.3; `1.26.4, ` with its empty entry; false for go1.26.4
    - v1.27.4; no fix, the empty string; false for go1.27.4; true for go1.27.3, go1.28rc1
  - Mutations, one at a time: the found version read with `precedes` true, and five rows fail (the pseudo-version, go1.27rc1, go1.27rc3, go1.28rc1, 1.2.3-3); `compare` without `rev`, and 3.5.7-r0 fails; the plus sign taking digits too, `\+[0-9A-Za-z.-]+`, and 1.2.3+dfsg-1 fails
- [ ] **S5 guard: a grid of releases against ranges written in the test** (FR-1)
  - Test: `TestBumpedTo_AGridOfReleasesAgainstWrittenRanges`. No network and no copy of a database: the ranges are the five cases below, held as pairs of integers (minor, patch), and "affected" is decided on those integers, not with the code under test
  - Grid: every 1.minor.patch with minor 24 to 28 and patch 0 to 15, 80 versions. Per case: the recorded version is the lowest affected grid version, then the highest, written with "v"; the found version is every other grid version, written with "go"; 158 pairs
  - Assert per case: no affected version is shown as bumped, each one named in the failure; the number shown as bumped and the number missed (not affected, not shown) are as written

    | Case | Fixed in | Affected, from and up to but not at | Bumped | Missed |
    | --- | --- | --- | --- | --- |
    | two lines, each with its fix | `1.26.12, 1.27.5` | 1.0.0 to 1.26.12; 1.27.0 to 1.27.5 | 62 | 0 |
    | a pre-release fix | `1.25.11, 1.26.4, 1.27.0-rc.2` | 1.0.0 to 1.25.11; 1.26.0 to 1.26.4 | 98 | 0 |
    | a line between two fixes, affected | `1.25.11, 1.27.5` | 1.0.0 to 1.25.11; 1.26.0 to 1.27.5 | 64 | 0 |
    | a line between two fixes, never affected | `1.25.11, 1.27.5` | 1.0.0 to 1.25.11; 1.27.0 to 1.27.5 | 64 | 32 |
    | one fix | `1.26.12` | 1.0.0 to 1.26.12 | 72 | 0 |

  - The 32 are the stated limit: 1.26.0 to 1.26.15, once per recorded version
  - Mutation: clause (a) holding the found version to the first recorded fix alone (`aboveAll` turned false only for the first entry). 66 failures of the kind "is affected and shown as bumped", the first: case one, recorded 1.24.0, found 1.27.0
- [ ] **T1** `docs/user-manual.md`, the paragraph on how a cve issue closes ("`resolved:fixed` when every occurrence of the recorded package bumped"): what counts as bumped, with the example of two lines, and that a pre-release or a pseudo-version found shows nothing
- [ ] **T2** `triage/README.md`, the step that names the labels
- [ ] **T3** `.specs/dhc-catalogue-mvp/design.md`: the passage "Specified 2026-12-26" reworded to "As built", with what differs; the sentence on "the fix on the installed version's release line"; the two error-handling rows checked against the code
- [ ] **T4** One entry in `triage/LOG.md`: what changed, the measured numbers with their kind (a made-up grid), the limits, what is not seen live
- [ ] **T5** `.specs/dhc-catalogue-mvp/tasks.md`: 26.7.2 and 26.7.3 ticked with a done-note each; ledger row 6.78 reworded to "built", still unexercised
- [ ] **T6** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] In `triage/rescan`: `go test ./...`, `go vet ./...`, `gofmt -l .` empty
- [ ] `node .claude/skills/ears-notation/scripts/ears-validator.js .specs/dhc-catalogue-mvp/requirements.md` (it exits 1 today on 24 older criteria; neither 6.56 nor 6.78 among them); `scripts/lint-live-evidence.sh`; `scripts/lint-conventions.sh`; `scripts/lint-trust-table.sh`; `scripts/lint-time.sh`; `scripts/lint-log-anchors.sh all .`; `scripts/render-tracking.sh --check`

## Phase 2: seen live (task 26.7.4)

Dependency: phase 1 merged. Nothing is induced: the event is a close the catalogue's own findings bring.

- [ ] **2.1** The first close on absence of an issue that records several fixed versions, as #546, #548, #549 and #550 do: its package line, and in its evidence file each `found` entry's `bumped` against that version's own line
- [ ] **2.2** Ledger row 6.78 with the run and the issue; one LOG entry; task 26.7.4 and task 26.7 ticked. Not seen live unless such a close comes, and said so in the row: a found version that is no plain release, a fix that cannot be read

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-26 | 0.2 | The plus sign of a plain release takes letters alone, where the rule as handed to the agent said "+metadata" | With digits allowed the prototype showed recorded 1.2.3+dfsg-0, fixed in 1.2.3+dfsg-2, found 1.2.3+dfsg-1 as bumped: Debian writes a revision behind that sign. Today's code says no there | Req 6.78 says "a plus sign with letters"; `+incompatible` is read as before and the grid's numbers are the same; slice S4 holds the row with a mutation |
| 2026-12-26 | 0.2 | A recorded fix that is a pseudo-version of 0.0.0 is not read, where the rule as reviewed counted it as 0.0.0 | Measured by the agent on the grid: 304 wrong pairs in 11 advisories and 16,198 missed, where counting it as 0.0.0 gives 656 in 27 and 15,572 | The orchestrator's choice of 2026-12-26; Req 6.78 says "a release other than 0.0.0"; slice S3; open question 2, drafted B |
