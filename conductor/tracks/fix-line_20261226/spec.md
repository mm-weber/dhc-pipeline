# Track specification: What shows a package bumped, each found version held to the fixes of its own line

## Overview

**Track ID:** fix-line_20261226
**Type:** bug
**Priority:** medium (no wrong live grade is known; the open issues #546, #548, #549 and #550 record two fixes each and are graded by this rule when they close)
**Created:** 2026-12-26
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 26.7; the orchestrator's measurements and a four-role review of 2026-12-26; Req 6.56

### Description

When a finding is gone from every scan report, the rescan closes its issue and grades the close (Req 6.56). `resolved:fixed` means the SBOMs show the recorded package bumped. `bumpedTo` in `triage/rescan/lifecycle.go` decides that for each version found, and its answer is also the `bumped` key of the evidence file (`foundIn` in `evidence.go`).

**Today.** An issue records one installed version per package, the first the reporter saw (`Aggregate` in `report.go`), and the finding's fixed versions, one per release line. `bumpedTo` picks one fix for the whole issue, the one sharing the longest run of leading numbers with the recorded version, and holds every version found to it by comparing runs of digits. One issue's images hold several versions, so this errs both ways. Measured by the agent on an untouched copy of the code:

| Recorded | Fixed in | Found | Today | Right |
| --- | --- | --- | --- | --- |
| v1.27.4 | 1.26.12, 1.27.5 | go1.26.12 | not bumped: "still go1.26.12", `resolved:absent` | bumped, it is at the fix of its line |
| v1.26.11 | 1.26.12, 1.27.5 | go1.27.4 | bumped, `resolved:fixed` | not bumped, it is below 1.27.5 |
| v1.26.3 | 1.25.11, 1.26.4, 1.27.0-rc.2 | go1.27rc1 | bumped | not bumped, it precedes rc.2 |
| v1.5.0 | 1.5.1 | v1.5.1-0.20251027222923-cbe5f845dc7b | bumped | not bumped, Go orders it below v1.5.1 |

The first row is the record of #546, #548, #549 and #550 (read on GitHub by the orchestrator on 2026-12-26). A wrong `resolved:fixed` is the graver error: it says a vulnerable image is repaired. A close on absence needs the finding gone from every scan report, so a wrong `resolved:fixed` also needs the scanner to have stopped reporting it. No wrong live grade is known: the orchestrator ran the prototype of this rule over the package lines of the 14 closes graded `resolved:fixed` or `resolved:absent` on 11 issues (#22, #24, #28, #39, #107, #112, #325, #343, #420, #520, #547), and every grade came out the same.

**What changes.** The rule, written as Req 6.78. A found version shows the package bumped when it differs from the recorded one, is a plain release, and is

- (a) at or above every recorded fix, or
- (b) at or above every recorded fix with the same first two numbers, one such fix at least.
- Anything else shows nothing: go1.27rc1, a Go pseudo-version, `2025a`, `1.2.3+dfsg-1`.
- A plain release is numbers separated by dots, with "go" or "v" before them or not, then apk's `-rN`, then a plus sign with letters (Go's `+incompatible`), each optional. A missing number is 0: go1.27 is 1.27.0. `-rN` is compared last, as a number: 3.5.7-r10 is above 3.5.7-r9.
- A recorded fix that is a pre-release or a pseudo-version counts as the release it precedes: 1.27.0-rc.2 and `1.27rc2` as 1.27.0, `1.0.4-0.20180125103619-43913f2f4fbd` as 1.0.4. Not where that release is 0.0.0: `0.0.0-20250806193153-183891f8d535` names a commit, every release is above it, and it is not read.
- A recorded fix that cannot be read (that one, `2025b`, `9.9_p2-r0`, an empty entry): nothing is shown for that package.
- Unchanged: no recorded fix, and a different version is enough; no recorded installed version, and nothing is shown; the wording of the close comment's lines. No list of words and no new dependency: `triage/rescan` still requires no module.

**Measured.** On 2026-12-26, with a scratch prototype outside the worktree. The numbers are of a made-up grid, not of real images: releases around every affected range of Go's vulnerability database at f764e30 (4,999 files), each against the lowest and the highest affected version as the recorded one. "Wrong" is an affected version shown as bumped, "missed" a fixed one not shown.

| | Pairs | Today | The first draft (the fix nearest the found version) | Req 6.78 | Req 6.78 without (a) |
| --- | --- | --- | --- | --- | --- |
| Standard library | 25,940 | 567 wrong, 493 missed | 0, 8 | 0, 8 | 0, 8,120 |
| Go modules | 367,460 | 8,230 wrong, 14,060 missed | 660, 6,984 | 304, 16,198 | 23, 146,890 |

The columns "Today" and "The first draft" are the orchestrator's measurements, run again by the agent with the same result; the last two are the agent's. The orchestrator's prototype of the rule as reviewed, which counts a pseudo-version of 0.0.0 as 0.0.0, gives 656 wrong and 15,572 missed for the modules; the agent's differs from it on 978 pairs, all through that one condition (open question 2). The 304 lie in 11 advisories. The agent read them: each names a version affected again above a fix, which a list of fixes cannot show. Example GO-2024-2866, fixed in 0.16.4 and affected again from 0.17.0.

### Limits, each measured on the prototype

Shown as bumped although affected:

- **A fix list that does not bound every affected version.** Only 1.26.12 recorded, found go1.27.4: bumped. The list is written when the issue is filed and not refreshed: `RefreshIssueBody` rewrites the EPSS and KEV cells alone, and the step `refresh` of `rescan.yml` is the only later edit of a body. It is also the first one seen: `Aggregate` keeps one string of fixes per package name, from the first report that names the package.
- **A version affected again above a fix:** the 11 advisories above.
- **A suffix that follows its release where the rule reads one that precedes it.** Debian writes a revision as `1.2.3-4`; as a recorded fix it counts as 1.2.3, so a found `1.2.3` counts as bumped, where today's code says no. The test data of `triage/rescan` holds the package types alpine, gobinary and node-pkg; Debian's is not among them.
- **As today, unchanged:** a pre-release named like apk's revision (found `1.2.3-r1` against the fix 1.2.3 counts; no introduced or fixed version in Go's database has that form), and an issue with no recorded fix, where any different version counts, go1.28rc1 too.

Not shown although fixed, so the close is `resolved:absent` where `resolved:fixed` is right:

- A line between two fixes that was never affected: fixed in 2.3.1 and 3.0.1, found 2.4.0.
- A fix that is a pseudo-version of 0.0.0: fixed in `0.0.0-20220314234659-1baeb1ce4c0b`, found v0.17.0.
- A pre-release or pseudo-version above a fix: go1.28rc1; grafana 13.1.1 pins tempo at `v1.5.1-0.20260427112133-525d1bab07e0` (`triage/LOG.md`), which shows nothing against any recorded fix.
- A version or a fix that is not read: apk's `9.9_p2-r0` and `3.5.8_rc1-r0`, a letter as in `1.1.1w-r0`, `v1.2.3+k3s1`, `go1.27.5 X:boringcrypto`, a list with an empty entry. And four numbers with lines on the third: fixed in 1.2.3.5 and 1.2.4.2, found 1.2.3.9.

### Considered and not built

The fix nearest the found version (the first draft) misses less on the grid, and the review broke it. Run by the agent with the orchestrator's prototype of that draft, all three bumped: fixed in 1.25.11 and 2.0.3, found 1.26.3; fixed in 1.5.1, found v1.5.1-0.20251027222923-cbe5f845dc7b; fixed in 2025b, found 2025a. A version library per package type: the issue records a name and two versions, no type, and the module has no dependency. Refreshing the recorded fixes on a later run would shrink the first limit and is another change.

## Functional requirements (EARS)

### FR-1: A plain release at the fixes of its line (Req 6.78, 6.56)

WHEN THE Scan Pipeline grades a cve issue's close on SBOMs THE Scan Pipeline SHALL take a found version as proving a recorded package bumped solely for a plain release that differs from that package's recorded version and is at or above every recorded fixed version, or at or above every recorded fixed version sharing its first two numbers, at least one sharing them.

**Acceptance criteria:**
- [ ] One image holds `stdlib` go1.26.12 and go1.27.5. The issue that recorded v1.27.4 with the fixes 1.26.12 and 1.27.5 closes `resolved:fixed`, both versions `bumped: true` in its evidence file. The issue that recorded v1.26.11 with the fixes 1.26.12 and 1.27.6 closes `resolved:absent`, its line ending "still go1.27.5 (sha256:cc46dc5b6979…)", go1.27.5 `bumped: false`. Seen failing first with both grades the other way round
- [ ] A table of the forms: what is found, the line, apk's revision, a fix that cannot be read, no recorded fix (plan, slice S4)
- [ ] A grid of the releases 1.24.0 to 1.28.15 against affected ranges written in the test: no affected version shown as bumped in five cases of 158 pairs each, the counts pinned (plan, slice S5)

### FR-2: A recorded fix that is a pre-release (Req 6.78)

WHEN a recorded fixed version is a pre-release or a Go pseudo-version of a release other than 0.0.0 THE Scan Pipeline SHALL count it as that release. IF a recorded fixed version is neither that nor a plain release THEN THE Scan Pipeline SHALL take no found version as proving that package bumped.

**Acceptance criteria:**
- [ ] Fixed in 1.25.11, 1.26.4 and 1.27.0-rc.2: go1.27.0, go1.27 and go1.26.4 are bumped, go1.27rc1 is not
- [ ] Fixed in 1.82.2, 1.83.2 and 1.85.0-dev.0.20260825072537-93e31b48545e: v1.85.0 and v1.83.2 are bumped, v1.84.0 and v1.83.1 are not. Fixed in `2025b`: nothing is bumped, `2026` neither
- [ ] Fixed in `0.0.0-20250806193153-183891f8d535`: v0.1.0 and v2.3.1 are not bumped; with 1.2.3 beside it in the list, v1.2.3 is not either; fixed in `0.0.1-0.20250806193153-183891f8d535`, v0.0.1 is

### FR-3: What does not change (Req 6.56, 6.54)

IF an issue records no fixed version for a package THEN THE Scan Pipeline SHALL take each found version differing from its recorded one as proving that package bumped.

**Acceptance criteria:**
- [ ] Recorded v1.27.4 with no fix: go1.27.3 and go1.28rc1 are bumped, go1.27.4 is not
- [ ] Every existing test of `triage/rescan` passes unchanged, but for the assertions on `fixForLine` and `compareVersions`, which leave with those two functions (measured: the whole module passes on the prototype). The lines of the close comment keep their wording: "every occurrence bumped ... now ...", "not shown as bumped, the scanner stopped reporting it ... still ..."

### FR-4: Seen live and recorded (Req 7.11)

THE Repository SHALL record this change's first live reading in its ledger and LOG.

**Acceptance criteria:**
- [ ] The first close on absence of an issue that records several fixed versions: its package line and its evidence file, each found version read against its own line; ledger row 6.78 and one LOG entry

## Scope and risks

**In scope:** `bumpedTo` and its helpers in `triage/rescan/lifecycle.go`, tests in `lifecycle_test.go`; Req 6.56 and 6.78; the manual, `triage/README.md`, the design, the ledger and the LOG. It builds on task 26.4's evidence file (`PackageFound.Bumped`) and task 26.6's lifecycle, both in the tree at f10f5d3f.

**Out of scope:** refreshing the fixes an issue records; the path of an issue with no recorded fix; issues already closed, whose grades and evidence files stay as written; a version scheme per package type; Req 6.75 and task 26.8.

**Risks.** A fix list that is incomplete or stale gives a wrong `resolved:fixed`, if the scanner has also stopped reporting the finding: stated as a limit, and open question 1 names the stricter rule with its cost. A version form the reader does not know gives `resolved:absent` where `resolved:fixed` is right: the weaker label, never a wrong one, and the comment's line names the version found. Some closes that were `resolved:fixed` become `resolved:absent`, a pre-release found above its fix for one: the manual says what counts (task 26.7.3).

## Open questions (the owner's calls)

Each is drafted to its recommendation. Merging this pull request without an answer takes the drafts.

### 1. A version above every recorded fix, on a line that has no fix of its own

Example: recorded v1.27.4, fixed in 1.26.12 and 1.27.5, found go1.28.0. No recorded fix starts with 1.28.

- **A (drafted): yes, it counts as bumped.** This is clause (a). Most packages need it: 3,653 of the 4,372 Go module entries with a fix in that database name one fix alone, so v1.3.0 against the one fix 1.2.5 has no fix on its line. Cost: the list has to be complete upward. On the grid 304 pairs in 11 advisories are wrong, all of the kind "affected again above a fix".
- **B: no, only a fix on the found version's own line counts.** On the grid 23 wrong pairs in 4 advisories, and 146,890 fixed versions not shown where A misses 16,198 (standard library: 8,120 where A misses 8). A package bumped to its next minor release would close as `resolved:absent`.

Why A is drafted: B gives up most true bumps to remove an error that also needs the scanner to have stopped reporting the finding. Under B the example above is `resolved:absent`.

### 2. A recorded fix that is a pseudo-version of 0.0.0

Example, GO-2025-3853: fixed in `0.0.0-20250806193153-183891f8d535`, and affected again from 0.1.0. Such a fix names a commit, not a release; 418 fixes of that database have this form.

- **B (drafted): it is not read, and nothing is shown for that package.** On the grid: 304 wrong pairs in 11 advisories, 16,198 missed. Cost: one condition in `readRelease` and slice S3. A module fixed long ago in such a version closes as `resolved:absent`: fixed in `0.0.0-20220314234659-1baeb1ce4c0b`, found v0.17.0.
- **A: it counts as 0.0.0,** as every other pseudo-version counts as the release it precedes, so each plain release is above it. On the grid: 656 wrong pairs in 27 advisories, 15,572 missed. 16 of those advisories are on openbao, with this one form of fix.

Why B is drafted: it removes 352 of the 656 wrong pairs for 626 more missed, and a wrong `resolved:fixed` is the graver error. The orchestrator's choice of 2026-12-26, after the agent measured both.

## References

`.specs/dhc-catalogue-mvp/requirements.md`, Req 6.56 and 6.78 with the amendment note of 2026-12-26; `design.md`, Decision 7, the passage "Specified 2026-12-26" and the two error-handling rows marked "from task 26.7"; `docs/live-evidence.md`, rows 6.56 (defect) and 6.78 (unexercised); `conductor/tracks/issue-body-size_20261225/`, the track of task 26.6, which left this task out of its scope.
