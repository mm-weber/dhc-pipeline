# Track specification: The versions a finding was reported on, kept while its issue is open, so that a silence on one of them is not read as a fix

## Overview

**Track ID:** seen-versions_20261226
**Type:** bug
**Priority:** high (the owner, 2026-12-26: to say safely that an image can or cannot be trusted at a given time, and why, is the main value of this project, and a wrong "fixed" is the worst outcome; no wrong live grade is known; the open issues #546, #548, #549, #550 and #554 are graded by this when they close)
**Created:** 2026-12-27
**Author:** the owner, drafted by the agent
**Spec source:** `conductor/tracks/fix-line_20261226/spec.md`, open question 1, option B; the owner's approval of 2026-12-26 ("Yes. 613 is merged"); `.specs/dhc-catalogue-mvp/tasks.md` task 26.9; Req 6.78

### Description

Task 26.7 (Req 6.78, merged as #613) grades a closing cve issue `resolved:fixed` when the scanner still reports the finding on the version the issue recorded (the control) and on no version the images hold. This track closes the one case in which that is a wrong "fixed".

**The yardstick.** Is the verdict right for each image, at a stated time, and does the evidence show the reason? "Not shown" is acceptable. A wrong "fixed" is not.

**Today.** An issue records one version per package, the first the reporter saw. Its images hold several. If the scanner's database stops listing one of those versions, the image that still holds it reads as silent beside a control that is still reported, and that is exactly what a repair looks like.

- Real, asked on 2026-12-27 (Trivy 0.77.0, database of 2026-12-27T07:16:26Z): #550, CVE-2026-97053, records `stdlib` v1.27.4. Grafana's two manifests (`sha256:04dc43e5381d…`, `sha256:86773a174c5f…`) hold go1.26.11 and go1.27.3, and the scanner reports the finding on both.
- Made up from here: grafana raises go1.27.3 to go1.27.5, keeps go1.26.11, and the database stops listing go1.26.11 for that CVE. The control v1.27.4 is still reported, nothing found is: `resolved:fixed`, though nobody touched go1.26.11.
- That such a database state exists is real: for CVE-2026-97050 (#554) the scanner reports v1.27.4 and 1.27.3 and is silent on 1.26.11, asked the same day.

**What changes.** The pipeline keeps, per open cve issue, every version its scanner reported the finding on. At the close a version that is on that record, is still held and is no longer reported was not repaired: the close is `resolved:absent` and the line says so.

1. Every day an issue stays open because its finding is reported, the rescan asks the scanner the same documents the close would ask (the control check of Req 6.78), and adds each package URL the finding is reported on to that issue's entry in one file, `seen-versions.json`, on the status branch.
2. At the close, a version found now whose package URL is in the entry and which the scanner no longer reports shows no fix. Run on grafana's two real SBOMs with the real scanner, CVE-2026-97050, the second day and the entry made up: "no fix shown: the scanner reported CVE-2026-97050 on a version found now and no longer lists it: go1.26.11 (sha256:04dc43e5381d…; reported until 2026-12-20), go1.26.11 (sha256:86773a174c5f…; reported until 2026-12-20)". The same inputs without that entry read `resolved:fixed`.
3. An entry that does not cover the issue's whole open time shows no fix either (open question 1).
4. A record that cannot be read holds every close it could change. The issue stays open and the next run decides.

No version is compared in a new way: both sides of the one comparison are package URLs written by the same function from the same kind of file, equal byte for byte or not.

**The price.** About 50 more small documents asked per day today (3.6 seconds, at the measured 72 ms each). One more file on the status branch. One more reason a close can wait. The five issues open today, and every issue that is reopened, can never read `resolved:fixed` under the drafted answer to question 1.

### Why not the status data's rows (the candidate that was tested)

The candidate: the status data keeps a row per repository, finding and package, carried forward by each run; let each row hold the versions. It fails two tests.

- **A row does not live until the close.** A month's first run drops every row that reads fixed (Req 6.66). An issue covers several repositories and closes when the last of them loses the finding. Measured with `BuildStatus` on the real status data of 2026-12-26 (commit 503d4bd5 of the status branch, 57 rows): a rollover on 2027-01-01 keeps 9 rows. Of the five rows of CVE-2026-97048 (#548) one is left, grafana's. The rows of the three cert-manager repositories and of hardened-app, fixed on 2026-12-17, are gone, while #548 is still open. Five days from today.
- **Its versions would be spelled by the wrong tool.** A row is built from the day's scan reports. A report spells Go's standard library `pkg:golang/stdlib@v1.26.4` (a recorded report in `triage/rescan/testdata/status/`). The SBOM the close reads spells the same package `go1.26.11` with the package URL `pkg:golang/stdlib@1.26.11` (the real SBOM of `sha256:04dc43e5381d…`). Asked both ways, the scanner echoes each as written (`1.26.11`, `v1.27.4`) and offers no common spelling. Making them equal needs a rule that trims prefixes, and a rule that misses a spelling fails open: the version is not found on record and the close reads `resolved:fixed`.

What wins is a file of its own, written by the lifecycle decision, filled from the scanner's answers about SBOM components. Its lifetime is the issue's, which only the lifecycle knows, and its spelling is the one the close compares with.

### The parts

- **The record.** `seen-versions.json`, beside the status data on the status branch, not named by the index (as the evidence files of Req 6.72). `schema_version` 1, `reports_at` (the time of the latest scan report the run read, UTC to the second) and `entries`, sorted by issue number. One entry per open cve issue: `issue`, `id`, `since` (the `reports_at` of the run that began it), `complete`, and `versions`, sorted by package URL, each with `purl`, `first` and `last` (the times of the first and the latest answer that reported it).
- **Which identity.** The package URL as the control document asks it: the SBOM component's own, a `+` in the version written `%2B` (`askedPURL`). Not the version string, not the report's spelling. Example: `pkg:golang/stdlib@1.26.11`, `pkg:golang/github.com/blang/semver@v3.5.1%2Bincompatible`, `pkg:apk/alpine/tzdata@2026f-r0?arch=noarch&distro=alpine-3.23`.
- **The daily ask.** For every open issue whose finding is reported that day, the planning run of `cmd/rescan-lifecycle` (`--control-plan`) writes the documents its close would be graded on, into the same folder, under the same names. `scripts/control-check.sh` asks them with the documents of the day's closes. Nothing changes in that script.
- **An entry begins** at the first decision that sees the issue open without one. It is `complete` only when that run read the record of the run before and the issue was filed after that record's scan reports were made. So a new issue is complete from its second day. An issue that was open before the record existed is not, nor is one that was reopened: its earlier open time is not on the new entry.
- **An entry ends** at the first decision that sees the issue closed.
- **The grade.** In `controlGrade`, after today's reasons for "no fix shown" and before "fixed": a found version that was asked, is not reported and whose package URL the entry holds; then an entry that is not complete. A package that left every SBOM stays `removed`.
- **Held.** The record of the run before was not handed over (the status branch could not be fetched), or the file is there and is no record (no JSON, another `schema_version`, an entry or a version without its fields, a time that does not parse). Then every close of which a recorded package would otherwise read fixed is held, named in an `::error::` line, and no record is written: a file that could not be read is left as it is, carried by the status step, until it is put back from the last good commit of the status branch or removed. This is how a damaged status file is treated today (the manual, "When it fails"). A file that is not there on a fetched branch is a first run: nothing is held, a record begins, no entry complete.
- **The evidence file**, `schema_version` 3: under `sbom` a `record` with `since`, `complete` and the number of `versions`; on a found version that is on record and not reported, `reported_until`.
- **The rescan workflow.** Today the status branch is fetched in step `status_previous` (line 1077 of `rescan.yml`), long after step `lifecycle` (line 489), so the decision has no record at hand. The fetch moves into a step of its own, `status_store`, before step `lifecycle`, with `if: always()`: it reads the status branch and nothing from the run. Step `status_previous` keeps the lookup of the status issue, its `if:` and its output `store`, which it now takes from the new step, refusing by name when that step gave none; the three readers of that output stay as they are. Step `lifecycle` hands the fetched file to the decision and writes the day's record into the status data folder. Step `status` carries the record of the run before on a day the decision wrote none, because a commit to the status branch holds exactly that run's files (`scripts/status-branch.sh`: "A file no longer in <dir> is gone from the new commit").
- **What rule R6 of `scripts/lint-rescan-reads.sh` then asks.** The three exact lines it holds today in step `status_previous` (the branch's name read from the policy file, the fetch, `echo "store=${store%% *}"` in the output group, after a `set -e` line) it holds in step `status_store`, which lies before step `lifecycle` and has `if: always()`. Of step `status_previous` it asks that it calls `scripts/status-branch.sh` no more, takes `STORE` from `steps.status_store.outputs.store`, refuses any other word than `present` or `absent` in one exact line, and hands the word on in its output group. Its parts (b) to (e) stay: still one fetch and one commit in the whole workflow. A new rule R14 holds the record's path through steps `lifecycle` and `status`.

### Measured

On 2026-12-27, with the code of main at 30dab757 copied to a scratch folder, Trivy 0.77.0 and its database of 2026-12-27T07:16:26Z. The SBOMs are those of the ten manifests #550 names, the images as filed, downloaded without a signature check.

| Question | Result |
| --- | --- |
| Is the previous status data at hand before the decision? | No. Step `status_previous` is at line 1077 of `rescan.yml`, step `lifecycle` at line 489. Read, not run |
| Does a status row live until the close? | No. `BuildStatus` on the real data of 2026-12-26: 57 rows, 47 of them fixed; after a rollover on 2027-01-01, 9 rows. CVE-2026-97048: 5 rows before, 1 after |
| What survives on the status branch from one run to the next? | Only what the run writes again. `scripts/status-branch.sh commit` makes the branch hold exactly the folder's files. The commit 503d4bd5 holds 9 files and no evidence file. Read, not run |
| Are the spellings of one version equal? | No. Report: `pkg:golang/stdlib@v1.26.4`, `InstalledVersion` `v1.26.4`. SBOM: version `go1.26.11`, package URL `pkg:golang/stdlib@1.26.11` |
| Does the scanner give one spelling back? | No. Asked `pkg:golang/stdlib@1.26.11` and `@v1.27.4` in one document, it echoes `1.26.11` and `v1.27.4` |
| What does the scanner report today? | CVE-2026-97053 on 1.26.11, 1.27.3 and v1.27.4, not on 1.26.12 and 1.27.5. CVE-2026-97050 on 1.27.3 and v1.27.4, not on 1.26.11 |
| Does the existing code give the record its content? | Yes. `controlDocument`, the scanner, `ParseControlAnswer` and `findingOn`, unchanged, on the ten SBOMs with `stdlib` recorded v1.27.4: the control reported in all ten for CVE-2026-97044, -97048, -97049, -97050 and -97053. Grafana's go1.26.11 reported for four of the five (not -97050), its go1.27.3 for all five. The eight other manifests' go1.27.4 for all five |
| Does the whole decision do what this track says? | Yes, on a prototype of 172 new lines and changes in three files, with grafana's two real SBOMs and the real scanner. A first run: #550's entry holds `pkg:golang/stdlib@1.26.11` and `@1.27.3`, #554's holds `@1.27.3`, neither complete. A second day, made up (go1.27.3 raised to go1.27.5, no report names the findings): #550 `resolved:absent`, "the scanner still reports"; #554 `resolved:absent`, "on record since 2026-12-27 only and this issue was filed 2026-12-16". With both entries marked complete by hand: #554 `resolved:fixed`. With go1.26.11 added to #554's entry by hand: #554 `resolved:absent`, the line of "What changes", step 2 |
| What does the change cost the existing tests? | With a helper that gives each test a complete and empty record, five tests fail, on `schema_version` 2 becoming 3 and, in one of them, on the new `record` key; two more in the command's suite, which pass no record. Without that helper, 21 fail |
| How long does the daily ask take? | 10 documents in 718 ms, 72 ms each; 16 in 1.191 s in the whole decision. Five open issues over ten manifests each, the number #550 names and the other four are taken to name: 50 documents, 3.6 seconds |
| How large is the record? | 2,933 bytes for five entries with 14 versions, as the answers on the ten SBOMs fill it. About 150 bytes an entry and 143 a version |
| How often is the `+` spelling needed? | 24 of 2,242 package URLs in the ten SBOMs hold a plus sign, written `%2B` |
| How does an apk package URL look in a real SBOM? | `pkg:apk/alpine/tzdata@2026f-r0?arch=noarch&distro=alpine-3.23`: it names the Alpine release |

Reasoned, not run:

- **At 1,000 images.** The record grows with open issues and distinct package URLs, not with images: 200 open issues with five package URLs each are about 173 kB. The daily ask grows with both: 200 issues over 100 manifests each are 20,000 documents, about 24 minutes.
- **No apk finding** is on a real SBOM at hand, so no apk package URL was ever put on a record.
- **A finding re-rated** below the policy's severities leaves the day's reports, and the issue closes that day. The control check asks at every severity and still reports it (Req 6.78): `resolved:absent`, "the scanner still reports". The record plays no part.
- **The command's two flags, the workflow steps and the lint rules** were not built.
- **Whether a reopened issue can be told from a new one by GitHub's own word** (`stateReason`) was not looked up: the GitHub CLI has no login in the development container. The rule above needs only the filing time, which the decision reads today.

### What happens to an entry

| The finding | The entry |
| --- | --- |
| leaves the reports days before the issue closes (the close is held, or a digest was not scanned) | stays: it lives as long as the issue is open, across a month's start too |
| is covered by a VEX statement or an exception everywhere it is listed | the issue closes as covered, graded by its covering artifact as today; the entry is not read and ends |
| is covered on one image and reported on another | the issue stays open and is asked; the scanner is asked without VEX, so the covered image's versions are recorded too |
| is reported again after a close | the rescan reopens the issue; a new entry begins the next day, not complete, so that later close reads `resolved:absent` (open question 1) |
| sits in a repository on the removed list | that repository is in no supported set and is not asked; versions recorded from it earlier stay in the entry |
| was reported once on a version by mistake, and the database was corrected | the version stays on record. An image that holds it closes `resolved:absent`, "reported until" that day. This is accepted: the line says what was measured, and no later run grades a closed issue again |

### Limits

- **The first day.** The decision runs before the day's issues are filed, so nothing is asked on the day a finding first appears. Made up: a version reported on that day alone, which is not the one the issue records, and which the database drops by the next morning while the image keeps it, is not on record.
- **A day without an answer or without a commit.** A red control step asks nothing; a failed status step commits nothing. A version reported on such days alone is missing. The entry does not say so.
- **It names a version, not an image.** The record is kept per issue and package URL, not per repository or digest. That is enough for the verdict, because the scanner's answer depends on the package URL alone. It is not enough to say which image is unchanged. Made up: grafana serves two supported digests, one with go1.26.11, reported, one without. The database stops listing go1.26.11, and the second digest is later rebuilt with a plugin on go1.26.11. The line names that version on the second digest, rightly as no fix, and a record per digest would have called that digest clean. So the line never says that an image is unchanged: only the version is the same.
- **A version replaced after it was no longer listed** still reads `resolved:fixed` (open question 2).
- **Superseded digests are not asked.** They may feed the record without harm, since an entry only says that the scanner reported the finding on a package URL. They are left out because the lifecycle reads the supported set alone and 35 superseded tags would be fetched and asked every day. The case they would add, made up: a tag moved back onto an old digest after the database stopped listing its version.
- **A version in a form not read** is never asked and never on record. It shows nothing at the close, as today.
- **The scanner of the day.** As in Req 6.78, an answer is that day's database's.

### Considered and not built

- **The versions in the status data's rows.** Above: a row does not live until the close, and its versions are spelled by the report.
- **The versions in the issue body.** The body is being rewritten by task 30.3, is held to 60,000 bytes (Req 6.75), would need an edit of every open issue every day, and anybody with triage rights can change it.
- **Each recorded version as a further control.** The close would ask the scanner about every version on record and show no fix when one is no longer reported. It needs no comparison at all. It is also stricter than asked: an image that was repaired while its old version was still listed would read `resolved:absent` once the database drops that version. And it cannot say that the version is still held.
- **Recording from the day's scan reports with a rule that trims `v` and `go`.** Cheaper, no extra question. A spelling the rule misses is read as "not on record", which is the wrong side to fail on.
- **Asking only the manifests whose report carries the finding.** A fifth of the documents today. It would miss a version the scanner lists below the policy's severities, which the close does ask about.
- **Keeping the entry of a closed issue**, so that a reopened one keeps its history and can read `resolved:fixed` again. The file would then grow with every issue ever filed.
- **Asking on the day a finding first appears.** It would close the first limit. The documents need the package the issue records, and the issue does not exist yet when the decision runs.
- **A new record written over one that cannot be read.** The run would mend itself, and every open issue would lose its history without anybody having looked.
- **Filling in what was reported before the record began.** The scanner of today cannot say what the database of 2026-12-17 listed.

## Functional requirements (EARS)

### FR-1: The record (Req 6.79)

WHILE a cve issue is open THE Scan Pipeline SHALL keep for it, in one record file beside its status data, every package URL on which its scanner reported that issue's finding, spelled as asked, with the time of its first and of its latest such answer.

**Acceptance criteria:**
- [x] The file is `seen-versions.json`, `schema_version` 1, with `reports_at` and `entries`; an entry has `issue`, `id`, `since`, `complete` and `versions`; a version has `purl`, `first` and `last`. What lacks one of these, or holds a time that is not UTC to the second, is refused by name (slice S1)
- [x] One entry for each open cve issue and none for a closed one, sorted by issue number; versions sorted by package URL; no list is null; the same inputs give the same bytes (slice S2)
- [x] An entry of the record before is carried with every version it holds; a version reported again keeps its `first` and takes the new `last` (slice S2)
- [x] A run that read no scan report writes no record (slice S2)

### FR-2: The daily question (Req 6.79, 6.78)

WHEN a scheduled rescan finds an open cve issue's finding reported on a supported digest THE Scan Pipeline SHALL ask its scanner every document that issue's close would be graded on and SHALL add to that issue's entry every package URL those answers report that finding on.

**Acceptance criteria:**
- [x] #90 open and reported on grafana: `Lifecycle(in).Checks` holds one document per manifest of its images, byte for byte the document its close asks, and the issue is kept as today (slice S3)
- [x] With answers reporting `pkg:golang/stdlib@1.26.11`, `@1.27.3` and `@1.27.4`: the entry holds the three, `first` and `last` the answer's time; the control `pkg:golang/stdlib@v1.27.4` is not in it (slice S3)
- [x] A document without an answer adds nothing and holds nothing (slice S3)
- [x] An issue whose close would not ask the scanner (a cut list, no supported digest, no recorded package) gets an entry and no document (slice S3)

### FR-3: When an entry is complete (Req 6.79)

WHEN THE Scan Pipeline begins an issue's entry THE Scan Pipeline SHALL mark it complete solely where it read the record of its previous rescan and that issue was filed after that record's scan reports were made.

**Acceptance criteria:**
- [x] No record before: not complete (slice S4)
- [x] A record before with `reports_at` 2026-09-04T06:20:00Z, the issue filed 2026-09-04T06:45:10Z: complete, whether its finding is reported today or not (slice S4)
- [x] Filed 2026-08-01T07:00:00Z, at the same second as `reports_at`, or at no known time: not complete (slice S4)
- [x] An entry carried from the record before keeps its `since` and its `complete` (slice S2)

### FR-4: The grade (Req 6.79, 6.78, 6.56)

WHEN THE Scan Pipeline grades a cve issue's close on its scanner's answers THE Scan Pipeline SHALL take no recorded package as fixed where a version found, asked and not reported carries a package URL that issue's entry holds, nor where that entry is not complete, and SHALL grade that close resolved:absent with a line naming that version, its manifest and its latest reported day, or the day that entry began.

**Acceptance criteria:**
- [x] #90, the control reported, go1.26.11 found on `grafanaAmd` and not reported, `pkg:golang/stdlib@1.26.11` on record until 2026-09-04T06:31:00Z: `resolved:absent`, "no fix shown: the scanner reported CVE-2026-00090 on a version found now and no longer lists it: go1.26.11 (sha256:cc46dc5b6979…; reported until 2026-09-04)" (slice S5)
- [x] The same with go1.26.12 found in its place: `resolved:fixed`, the line of today (slice S5)
- [x] A version still reported, a version not read and a silent control each keep today's line: the record is read after them (slice S5)
- [x] An entry not complete, nothing else against a fix: `resolved:absent`, "no fix shown: the versions CVE-2026-00090 was reported on are on record since 2026-09-03 only and this issue was filed 2026-09-01, so a version reported before and no longer listed would not be seen" (slice S6)
- [x] A package in no SBOM: `resolved:removed`, whatever the entry holds (slice S5)

### FR-5: A record that cannot be read holds the close (Req 6.79)

IF THE Scan Pipeline cannot read the record of its previous rescan THEN THE Scan Pipeline SHALL leave open every cve issue of which a recorded package would otherwise be taken as fixed, SHALL name each as held with its reason in an error line, SHALL write no record over that file and SHALL decide again at its next rescan.

**Acceptance criteria:**
- [x] No record handed over: #90, otherwise fixed, is in `held` and in `kept`, not in `close`, its reason ending "(Req 6.79)"; no record is written (slice S7)
- [x] The same day an issue closing `resolved:absent` because a version is still reported closes as today (slice S7)
- [x] A file that is no record: the same, and one `::error::seen versions:` line names the file and what is wrong with it (slice S9)
- [x] No file in a fetched status branch: nothing held, a record begins, no entry complete (slices S4, S6, S9)

### FR-6: The evidence file and the comment (Req 6.79, 6.72)

WHEN THE Scan Pipeline closes a cve issue on its scanner's answers THE Scan Pipeline SHALL write to that close's evidence file since when that issue's entry was kept, whether it is complete and how many versions it holds, and for every version found that is on record and not reported its latest reported time.

**Acceptance criteria:**
- [x] `schema_version` is 3; `sbom.record` is `{"since":"2026-09-02T06:20:00Z","complete":true,"versions":2}`; the found entry of go1.26.11 carries `"answer":"not reported","reported_until":"2026-09-04T06:31:00Z"` (slice S8)
- [x] A close graded without the scanner has no `record` key; no evidence file contains `null` (slice S8)
- [x] Each new line says its verdict before its list (slices S5, S6)

### FR-7: The rescan hands the record on (Req 6.79, 6.47)

WHEN a scheduled rescan decides its issue lifecycle THE Scan Pipeline SHALL have fetched its status branch before, SHALL hand that decision the record that fetch holds, and SHALL commit one record with that run's status data, the one that decision wrote or else the one fetched.

**Acceptance criteria:**
- [x] Step `status_store` fetches the status branch before step `lifecycle`; step `status_previous` fetches nothing, hands the store's word on, and fails by name when there is none (slice S10)
- [x] Step `lifecycle` passes `--seen-previous` only when the fetch said `present` or `absent`, and `--seen-out` into the status data folder (slice S10)
- [x] Step `status` copies the fetched record when the decision wrote none (slice S10)
- [x] `scripts/lint-rescan-reads.sh` refuses each of these when taken away (slice S10)

### FR-8: Seen live and recorded (Req 7.11)

THE Repository SHALL record this change's first live readings in its ledger and LOG.

**Acceptance criteria:**
- [ ] The first scheduled rescan after the merge: `seen-versions.json` in that run's commit to the status branch, one entry for each open cve issue, none complete, grafana's versions in them
- [ ] The first issue filed after the merge: its entry complete on its second day
- [ ] The first close graded with the record: its line and its evidence file; ledger row 6.79 and one LOG entry

## Scope and risks

**In scope:** `triage/rescan/seen.go` (new), `control.go`, `lifecycle.go`, `evidence.go`, the command `cmd/rescan-lifecycle` and `cmd/internal/inputs`, their tests; one new step and three changed ones in `.github/workflows/rescan.yml`; rules R6 and R14 of `scripts/lint-rescan-reads.sh` with their tests (`scripts/lint-rescan-steps.sh` is not touched: no `if:` it holds changes); Req 6.56, 6.78 and 6.79; the manual, `triage/README.md`, the design, the ledger, the LOG.

**Out of scope:** what an issue's body records (Req 6.75, task 30.3, another session); the status data's rows and the monthly rollover (Req 6.46, 6.66); `scripts/control-check.sh` and the known pairs; superseded digests; issues already closed, whose labels and evidence files stay.

**Risks.** The record is the lifecycle's alone to write, and a run whose status step fails commits nothing: the next run reads the record of two days before. A record that cannot be read stops every close that could read fixed until somebody repairs it: loud each day, and a push by hand to the status branch, as for a damaged status file. The daily ask makes a red control step matter more: it then also leaves a day out of the record. The moved fetch changes lines that rule R6 holds exactly, so the lint and its test change in the same pull request.

## Amended while building (2026-12-27)

Where this section and the text above differ, this section holds; the reasons are in the plan's deviations log and in the second amendment note of Req 6.79.

1. An entry is complete only while no more than 60 hours lie between two runs that asked the scanner about every image of the issue, counted from the filing. It carries that time as `asked`. One daily run may be missed, two in a row may not. Once lost, `complete` never comes back.
2. Every open issue is asked at every run, also while it waits for another image's scan.
3. A version on record is found by its package URL's type, name and version, without what follows `?` or `#`.
4. Two limits more. A close on coverage reads neither the scanner's answers nor the record. Made up: a `fixed` statement covers grafana, cert-manager still holds go1.26.11, and the database stops listing it: `resolved:fixed`. And an image or a package the issue does not name is not asked.

## Open questions (the owner's calls)

Answered by the merge of #617 on 2026-12-27: both as drafted.

Each is drafted to its recommendation. Merging this pull request without an answer takes the drafts.

### 1. What does an issue read whose record does not cover its whole open time?

This is the case of every issue open on the day of the first run (#546, #548, #549, #550 and #554), and later of every issue that was reopened.

- **Today, on #550** (CVE-2026-97053, filed 2026-12-16). The status data of 2026-12-26 shows the finding gone from the three cert-manager repositories and from hardened-app since 2026-12-17, and still on grafana. Nothing on record says what it was reported on between 2026-12-16 and the first run. When grafana is repaired, #550 closes `resolved:fixed` if the scanner still reports v1.27.4 and nothing found.
- **B (drafted): no fix shown.** #550 closes `resolved:absent`. The line, as the prototype wrote it for a first run on 2026-12-27: "no fix shown: the versions CVE-2026-97053 was reported on are on record since 2026-12-27 only and this issue was filed 2026-12-16, so a version reported before and no longer listed would not be seen". The evidence file still holds every answer.
- **What you give up with B.** The five issues can never read `resolved:fixed`, also when every image was repaired. For #550 that is likely the case for four of five repositories: their SBOMs as filed hold go1.27.4 alone, the scanner reports v1.27.4 to this day (asked 2026-12-27), so an image that kept it would still be reported. The same holds for each issue the rescan reopens: its second close reads `resolved:absent`. Keeping the entries of closed issues would spare the reopened ones, at the price of a file that only grows.
- **A: graded as today, with the caveat as a line.** #550 closes `resolved:fixed`, a further line saying since when the record was kept. Not recommended: for the time before the first run the gap of this track stays open, and the label would claim what was not looked at. Made up, on #554: had the database listed go1.26.11 for CVE-2026-97050 between 2026-12-17 and the first run (today it does not), grafana keeping go1.26.11 would read `resolved:fixed`.

### 2. Should a version that was replaced after the scanner stopped listing it show a fix?

- **Today and with this track, on #550, made up.** The database stops listing go1.26.11 on day 1. Grafana still holds it. On day 5 grafana moves to go1.26.12, and the issue closes: the control is reported, nothing found is, nothing found is on record. `resolved:fixed`, though on day 5 the scanner no longer called go1.26.11 affected, so that change repaired nothing it knew of.
- **A (drafted): leave it.** The record then holds exactly what the owner asked for: a version still held and no longer listed. Nothing more is built.
- **What you give up with A.** In that one order of events the label says more than was shown. The entry's `last` for go1.26.11 lets a reader of the status branch's history see it; the label and the evidence file do not.
- **B: a version seen silent while still held is marked, and the mark shows no fix at the close** even when the version is gone by then. The record gains one time per version and the grade one more reason. Not recommended now: it grades a history, not the image as it stands, and an image that is clean at the close would read `resolved:absent` because of the order in which two things happened.

## References

`.specs/dhc-catalogue-mvp/requirements.md`, Req 6.79 with the amendment note of 2026-12-27, Req 6.56 and 6.78 as reworded; `design.md`, Decision 7, the passage "Specified 2026-12-27, not built yet" and the error-handling rows marked "from task 26.9"; `docs/live-evidence.md`, row 6.79 (unexercised); `conductor/tracks/fix-line_20261226/`, the track of task 26.7, whose open question 1 this track answers with its option B; `conductor/tracks/status-data-writer_20261223/` and `per-digest-lifecycle_20261218/`, the tracks of the status branch's writer and of held actions.
