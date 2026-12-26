# Track specification: What shows a fix when a close is graded, the scanner asked about the recorded version and the versions found

## Overview

**Track ID:** fix-line_20261226
**Type:** bug
**Priority:** high (the owner, 2026-12-26: to say safely that an image can or cannot be trusted at a given time, and why, is the main value of this project; no wrong live grade is known; the open issues #546, #548, #549 and #550 record two fixes each and are graded by this check when they close)
**Created:** 2026-12-26
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 26.7; the owner's decision of 2026-12-26 to ask the scanner; the orchestrator's prototype and a four-role review of that day; Req 6.56

### Description

When a finding is gone from every scan report, the rescan closes its issue and grades the close (Req 6.56). `resolved:fixed` says the images were repaired. This track settles what shows that.

**The yardstick.** Is the verdict right for each image, at a stated time, and does the evidence file show the reason so that a reader can ask again? "Not shown" is acceptable. A wrong "fixed" is not.

**Today.** `bumpedTo` in `triage/rescan/lifecycle.go` compares versions itself. It picks one fix for the whole issue, by the version recorded at filing (`fixForLine`), and compares runs of digits (`compareVersions`). An issue records one installed version per package, the first the reporter saw, and its images hold several. So it errs both ways:

- A false absent. `stdlib` recorded v1.27.4, fixed in 1.26.12 and 1.27.5, the record of #546, #548, #549 and #550. An image at go1.26.12 reads "still go1.26.12".
- A false fixed, the graver error. Recorded v1.26.11, same fixes, found go1.27.4: counted as bumped, because it is above 1.26.12.

**A real close with a wrong reason.** #547 (CVE-2026-97047, filed as HIGH) closed on 2026-12-21 as `resolved:absent`, both package lines ending "the scanner stopped reporting it". Grafana's two manifests (`sha256:04dc43e5381d…`, `sha256:86773a174c5f…`) are the ones the issue was filed against: nothing had changed in them. Asked on 2026-12-26 with every severity, the scanner reports the CVE on them, on `stdlib` go1.26.11 and go1.27.3 and on `golang.org/x/net` v0.62.0, as MEDIUM. The day's scan asks for CRITICAL and HIGH alone and is silent. That a lowered severity is what closed the issue is inferred: the database of 2026-12-21 is not kept. The label holds, the reason does not; with this check the line reads "no fix shown: the scanner still reports CVE-2026-97047 on go1.26.11 (…; MEDIUM, fixed in 1.26.12, 1.27.5)". Whether an issue should close at all on a finding below the policy's severities is the policy's question (Req 6.49, 6.52) and is not changed here.

**What changes.** No version is compared any more. The scanner is asked, in what this track calls the control check:

1. For each platform manifest of the issue's images, the pipeline writes a small CycloneDX document. It holds every occurrence of a recorded package, as that manifest's SBOM names it (a `+` in the version always written `%2B`), and beside each its **control**: the same package URL with the version the issue recorded in place of its own.
2. The scanner reads the document with the run's own database: no update, no configuration file, no ignore policy, no ignore file, no VEX, every severity.
3. A package counts as fixed only when the scanner still reports the finding on every control and on no occurrence. Every other outcome shows nothing, and the close is `resolved:absent` with the reason.
4. A check that cannot be made holds the close. The issue stays open and the next run decides.

`bumpedTo`, `fixForLine`, `compareVersions` and `digitsRe` leave. Nothing in the module orders two versions any more.

**Why a control.** A scanner is silent on a version for three reasons, and silence alone cannot tell them apart:

| The scanner is silent because | What rules it out |
| --- | --- |
| the version is not affected | this is the answer wanted |
| its database no longer lists the finding for this package | the control: the recorded version, asked in the same document, must still be reported |
| it cannot read the version | the form: an occurrence is asked only when its version is written in a form the scanner is known to read |
| it is not answering at all (no database, a changed parser) | the known pairs: one document of known affected and fixed versions, asked first on every run |

**One run, as an example** (Trivy 0.77.0, database of 2026-12-26T07:15:28Z, generated documents). Issue: CVE-2026-97048, `stdlib` recorded v1.27.4, fixed in 1.26.12 and 1.27.5. Manifest A holds go1.27.5, manifest B holds go1.26.12. The scanner reports the finding on `pkg:golang/stdlib@v1.27.4` in both documents and on neither found version: `resolved:fixed`. With B at go1.26.11 the scanner reports it there too (HIGH, fixed in 1.26.12, 1.27.5): `resolved:absent`, the line naming that version and manifest.

### The parts

- **The document.** CycloneDX 1.5, one per issue and manifest, written by `controlDocument` with fixed key order. First the SBOM's `operating-system` entry, if any. Then, per recorded package with a recorded installed version, each control and each occurrence that is asked. `bom-ref` is the package URL; each package URL appears once. An apk component carries two properties the scanner needs: `aquasecurity:trivy:SrcName` (the `upstream` qualifier of its package URL, or else its name) and `aquasecurity:trivy:SrcVersion` (its version).
- **The forms read** (`readableVersion`), by the package URL's type, matched by pattern and never by order:

  | Type | Form | Read | Not read |
  | --- | --- | --- | --- |
  | `pkg:golang/stdlib` | `N.N` or `N.N.N` | `1.27.4`, `1.27` | `1.27rc1`, `1.28beta1`, `go1.27.4`, `(devel)` |
  | other `pkg:golang/` | `vN.N.N`, then a pre-release, then a build part | `v0.38.1`, `v0.38.1-0.20230801000000-0123456789ab`, `v0.38.1+incompatible` | `0.38.1`, `(devel)`, `V0.38.1`, `v0.38` |
  | `pkg:apk/` | numbers with dots, a letter, `_p1` and its like, `-rN` | `3.5.7-r1`, `9.3_p2-r0`, `1.1.1w-r1` | `9.3_p1`, `garbage` |
  | `pkg:npm/` | `N.N.N`, then a pre-release, then a build part | `4.17.21`, `4.17.21-rc.1` | `v4.17.20`, `4.17` |
  | any other type, or no package URL | none | | everything |

  A `+` is read written plainly or as `%2B`, and always asked as `%2B`: of the same version in both spellings the scanner answers for one (found while building, slice S4b).

  The forms are narrower than what the scanner accepts (it also reads `0.38.1` and `9.3_p1`): a form is listed only with a pair that proves it. A version not read is not handed to the scanner. Its package shows nothing.
- **The known pairs.** `triage/control-pairs.cdx.json`: 13 components and an Alpine 3.18.3 entry. Each component carries the property `dhc:control:expect` with `reported <id>` or `silent <id>`: one affected and one fixed version per form (`stdlib` 1.27.4 and 1.27.5 for CVE-2026-97048; `quic-go` v0.38.1 and v0.38.2 for CVE-2023-49295; `libcrypto3` 3.1.3-r0 and 3.1.4-r0 under `openssl` for CVE-2023-5363; `lodash` 4.17.20 and 4.17.21 for CVE-2021-23337), and five spellings beside them (`stdlib` 1.27, a pseudo-version, `+incompatible`, `openssh` 9.3_p1-r3 and 9.3_p2-r3 for CVE-2024-6387). The scanner must answer every one as recorded before any document is asked.
- **The script.** `scripts/control-check.sh <root> <dir> <pairs>`: the environment check of Req 6.70, the scanner's version and database date, the pairs, then each document. It writes each answer beside its document.
- **The rescan.** One new step between "the earlier attested reports" and "decided on evidence". It runs the lifecycle command with `--control-plan` (write the documents, decide nothing), then the script. The decision step reads the answers with `--control-dir`.
- **Held.** A document without an answer, an answer that is not a scanner's answer, a document on disk that differs from the one the decision wants, a check made with another scanner version or database date than the run records: the close is held.
- **The evidence file**, `schema_version` 2, and the comment line: FR-4.

### Measured

On 2026-12-26, with Trivy 0.77.0 and its database of 2026-12-26T07:15:28Z, in a scratch prototype outside the worktree, on generated documents; one row, marked so, is on the catalogue's own SBOMs.

| Question | Result |
| --- | --- |
| Where does the scanner read a version? | In the package URL. `purl` `@1.27.4` and `@v1.27.4` are both reported; a component without a package URL is silent |
| Does a fixed version leave a trace? | No. `stdlib` 1.27.5 and 1.26.12: no finding at all |
| What does an unreadable version give? | Silence. With a warning for a language package (`go1.27.4`, `(devel)`, `V0.38.1`, npm `v4.17.20`), with none for apk (`garbage`) |
| Is every readable-looking version read rightly? | No. CVE-2026-33818 is fixed in 1.27.0-rc.3. Go's spelling `1.27rc1`, which precedes it, is not reported; `1.27.0-rc.1` is. So Go's rc and beta spelling is not among the forms |
| What does apk need? | The `operating-system` entry and the source package. `libcrypto3` 3.1.3-r0 on Alpine 3.18.3: reported for CVE-2023-5363 with `SrcName` `openssl`, silent without it, silent at 3.1.4-r0 |
| How is an answer matched to a component? | By `PkgIdentifier.BOMRef`, which is the document's `bom-ref`. The package URL the scanner echoes is rewritten (`+` becomes `%2B`) |
| Does the check see a finding below the policy's severities? | Yes. CVE-2023-49295 is reported as MEDIUM on `quic-go` v0.37.6 |
| How does the scanner fail? | Exit 1 with no answer: no database (`--skip-db-update cannot be specified on the first run`), a file that is no CycloneDX document, a missing file. An empty document: exit 0, no `Results` key |
| Does the whole path work? | Eight cases through the prototype's Go code and the real scanner gave the grades expected: fixed on two manifests, one still reported, Go's rc spelling, the same version, apk fixed and still reported under a source name, two module versions with `(devel)`, a control no longer reported |
| The script | Four paths: every document answered (exit 0), one pair wrong (exit 1, no document asked), one malformed document (exit 1, the other two answered), no database (exit 1) |
| Does it work on the catalogue's own SBOMs? | Yes, run by the orchestrator over the attested SBOMs of the ten manifests #550 names, the images as filed (CycloneDX of syft, downloaded without a signature check). CVE-2026-97053, `stdlib` recorded v1.27.4: the control reported in all ten, and all 14 occurrences reported (go1.26.11, go1.27.3, go1.27.4). CVE-2026-97050, fixed in 1.27.5 alone: grafana's go1.26.11 not reported, its go1.27.3 reported. CVE-2026-97047, `golang.org/x/net` v0.63.0: reported, now as MEDIUM, below the severities the day's scan lists. A made-up issue on `golang.org/x/crypto`, CVE-2022-27191, whose fix is a pseudo-version of 0.0.0: `resolved:fixed` at v0.58.0 and v0.59.0. No apk package was asked on a real SBOM |
| Cost | About 70 ms for one document |
| The existing tests | With a stand-in scanner that reports each control, 6 tests of the package change (the ones that assert the `bumped` key, the old wording, `fixForLine` and `compareVersions`, or the schema number) and 1 of the command, whose fixture needs an answer |

### Limits

- **It says what the scanner reports that day.** The evidence file holds each document as asked, so a reader asks the same question again. The answer they get is that of the database they hold. The pipeline keeps no database of a past day; the file names the run's scanner version and database date.
- **It shows less than is true** for a version in a form not read, and for a finding the scanner no longer reports on the recorded version. Both close `resolved:absent` with the reason.
- **The forms were measured on one scanner version.** The known pairs catch a scanner that stops reading one of the spellings they hold, not every change. A scanner upgrade is the day to run the spellings again.
- **It does not say that an image changed.** This is the open question below. Example, run that day: CVE-2026-97050 is fixed in 1.27.5 alone. The scanner reports it on the control v1.27.4 and on neither go1.26.11 nor go1.27.5. An issue over one image bumped to go1.27.5 and one that always held go1.26.11 closes `resolved:fixed`, and the answer would be the same had the database listed go1.26.11 a week before. What the evidence states stays true in both cases: the finding is still reported on the recorded version and on no version found. It never states that the second image was changed.

### Considered and not built

- **Comparing versions by a stricter rule**, the first draft of Req 6.78 (a plain release at or above every recorded fix, or every recorded fix of its own line). Measured on a made-up grid over Go's vulnerability database at f764e30. Standard library, 25,940 pairs: today's code shows an affected version as bumped in 567 and misses a fixed one in 493; the draft 0 and 8. Go modules, 367,460 pairs: 8,230 and 14,060; the draft 304 and 16,198. The 304 lie in 11 advisories that name a version affected again above a fix, which no list of fixes shows, and the fixes are written at filing and never refreshed. The owner's decision of 2026-12-26: ask the scanner.
- **Evidence that each image changed, from what exists.** The digests an old issue names are those of the filing instant, and issues filed since task 26.6 name none. The status data of the run before holds, per finding, the digests carrying it at that run only, and a row that turned fixed keeps none (the copy of 2026-12-26T09:58:17Z: 47 fixed rows without a digest). An earlier attested report is replaced by the day's before the decision runs. Each knows one instant; none shows "this image lost the finding by a database change on day 1 and that one was bumped on day 5". A changed digest is also the wrong sign: a rebuild changes it and may leave the package where it was.
- **The scanner's warnings as the guard for unread versions.** apk gives none.
- **One document per package for all images.** An apk answer needs each image's operating-system entry and source names.
- **Grading a failed check `resolved:absent`.** A closed issue's label is never graded again, so a repaired image would stay mislabelled.

## Functional requirements (EARS)

### FR-1: The question (Req 6.78)

WHEN THE Scan Pipeline grades a cve issue's close on SBOMs THE Scan Pipeline SHALL write, for each platform manifest whose SBOM holds a package that issue records, one CycloneDX document holding that SBOM's operating system entry, every occurrence written in a form its scanner is known to read, and each occurrence's control.

**Acceptance criteria:**
- [x] `stdlib` recorded v1.27.4; the SBOM holds go1.26.12 and go1.27.5 (package URLs `pkg:golang/stdlib@1.26.12` and `@1.27.5`): the document holds three components in this order, `pkg:golang/stdlib@v1.27.4`, `@1.26.12`, `@1.27.5`, each with `bom-ref` equal to `purl`, byte for byte as the plan writes it (slice S1)
- [x] `libcrypto3` 3.1.4-r0 with `upstream=openssl` on Alpine 3.18.3, recorded 3.1.2-r0: the document starts with the `operating-system` entry, and both components carry `SrcName` `openssl` and their own `SrcVersion` (slice S5)
- [x] `go1.28rc1`, `(devel)`, a component without a package URL, a `pkg:pypi/` component: not in the document (slice S4)
- [x] The same inputs give the same bytes

### FR-2: The grade (Req 6.78, 6.56)

WHEN its scanner has answered every such document THE Scan Pipeline SHALL take a recorded package as fixed solely on every answer reporting that issue's finding on every control and on no occurrence, with every occurrence asked, and SHALL compare no version itself.

**Acceptance criteria:**
- [x] Two manifests at go1.27.5 and go1.26.12, the control reported in both: `resolved:fixed` (slice S3)
- [x] One manifest still reported at go1.26.11: `resolved:absent`, the line naming version, manifest, severity and the fixed versions of that day (slice S3)
- [x] A finding reported at MEDIUM where the policy scans HIGH and CRITICAL: `resolved:absent` (slice S3)
- [x] The control not reported in one manifest: `resolved:absent`, "the scanner no longer reports … on that version itself" (slice S3)
- [x] A version not read: `resolved:absent`, "the scanner is not known to read go1.28rc1" (slice S4)
- [x] An answer is matched by `PkgIdentifier.BOMRef`: the recorded answer for `v0.38.1+incompatible`, whose echoed package URL reads `%2Bincompatible`, is read (slice S2)
- [x] `bumpedTo`, `fixForLine`, `compareVersions` and `digitsRe` are gone, and no test names them

### FR-3: A check that fails holds the close (Req 6.78)

IF its scanner gives no answer to such a document, or answers its known pairs otherwise, or is not that run's scanner version with that run's database, THEN THE Scan Pipeline SHALL leave that issue open, SHALL name it as held with its reason in an error line and SHALL decide again at its next rescan, and its asking step SHALL end in failure on a missing answer and on a pair answered otherwise.

**Acceptance criteria:**
- [x] No answer for one of two manifests: no close, the issue in `held` and in `kept` with "the control check gave no answer for manifest(s) sha256:42a9c93208a9…, so nothing is graded and the close waits for the next run (Req 6.78)" (slice S6)
- [x] A covered close and a reopen in the same run are decided as before (slice S6)
- [x] The script on a stub scanner: a pair answered otherwise, exit 1 and no document asked; one document failing, exit 1 and the others answered; all answered, exit 0 (slice S9)
- [x] The rescan's decision step runs after a red check step and holds what has no answer (slice S10)

### FR-4: The evidence file and the comment (Req 6.78, 6.72)

WHEN THE Scan Pipeline closes a cve issue on such answers THE Scan Pipeline SHALL write to that close's evidence file every document as asked with its answer's time, and for every occurrence and every control its manifest, its package URL and its answer.

**Acceptance criteria:**
- [x] `schema_version` is 2. Under `sbom`: `checks` (`manifest`, `asked_at`, `document`); per package `shown` (`fixed`, `removed`, `not shown`, `not asked`), `controls` and `found`, each entry with `manifest`, `purl`, `answer` (`reported`, `not reported`, `not read`, `not asked`) and, when reported, `severity` and `fixed_now`; `found` also with `version`. No `bumped` key. No list is null (slice S7)
- [x] The package line says its verdict before its list of versions, so a line cut at 400 characters still says it (slice S7)
- [x] The manual's recipe: `jq '.sbom.checks[0].document' evidence/<n>.json > check.cdx.json`, then the scanner command of the script on that file, and what its answer means (task T1)
- [x] Who reads the file: no program reads its content (`scripts/lifecycle-apply.sh` reads path and checksum); files of issues already closed stay at schema 1

### FR-5: What does not change (Req 6.56, 6.54)

WHEN THE Scan Pipeline grades a close that criterion 6.56 settles without reading a package version THE Scan Pipeline SHALL grade it as before and SHALL ask its scanner nothing for it.

**Acceptance criteria:**
- [x] A cut list, an issue with no supported digest, an issue recording no package, a manifest without a verified SBOM: `resolved:absent` with today's lines, no document written, nothing held (slice S6)
- [x] A package in no SBOM: `resolved:removed`, as today
- [x] A package without a recorded installed version: nothing shown, today's line
- [x] Every covered close and every reopen: unchanged but for `schema_version`

### FR-6: Seen live and recorded (Req 7.11)

THE Repository SHALL record this change's first live readings in its ledger and LOG.

**Acceptance criteria:**
- [ ] The first scheduled rescan after the merge: the check step's line naming the pairs answered, the scanner version and the database date
- [ ] The first close on absence graded by the check: its package line and its evidence file; ledger row 6.78 and one LOG entry

## Scope and risks

**In scope:** `triage/rescan/control.go` (new), `lifecycle.go`, `evidence.go`, the command `cmd/rescan-lifecycle` and `cmd/internal/inputs`, their tests; `scripts/control-check.sh` with its test; `triage/control-pairs.cdx.json`; one step of `.github/workflows/rescan.yml`; rule R13 of `scripts/lint-rescan-reads.sh`; `validate.yml`; Req 6.56 and 6.78; the manual, `triage/README.md`, the design, the ledger, the LOG.

**Out of scope:** what an issue's body records (Req 6.75, task 30.3, another session); a record of every version a finding was reported on (the open question); keeping a past day's database; issues already closed, whose labels and evidence files stay; package types without a form (they show nothing until a form and a pair are added).

**Risks.** A known pair goes stale when the database drops its advisory: the check step turns red and closes on absence are held until the pair is replaced, which is loud and safe. A scanner upgrade may read a spelling otherwise: the pairs hold thirteen spellings, and the upgrade's pull request runs `validate.yml`, not the pairs, so the first rescan after it is the test. A held close repeats daily while its cause lasts: each run names it in an `::error::` line.

## Open questions (the owner's calls)

Drafted to its recommendation. Merging this pull request without an answer takes the draft.

### 1. Should a close say which image changed?

The check shows, per image and at a stated time, that the scanner reports the finding on the recorded version and on no version the image holds. It does not show that the image was changed. The two differ in one case: images of one issue held different versions, the database later stops listing one of those versions, that image still holds it, and every other image is bumped or lost the package.

Example. #548 (CVE-2026-97048) covers five repositories. The status data of 2026-12-26 reads `fixed: 2026-12-17` with no digest for four of them and still lists `sha256:1c2e44bfa941…` for grafana. Nothing on record says which versions those four held while the finding was reported on them. Run that day on the scanner: for CVE-2026-97050 the control v1.27.4 is reported, go1.26.11 and go1.27.5 are not; an image that always held go1.26.11 and an image bumped to go1.27.5 give one and the same answer.

- **A (drafted): leave it, and never claim it.** The label says `resolved:fixed`; the line and the evidence file say only what was measured, and the manual says what the label does not claim. Cost: none beyond this track. The statement "this image can be trusted for this finding at this time, and here is the scanner's answer" is complete without the history.
- **B: record every version a finding is reported on.** A follow-up task after task 30.3: the issue's package lines, or a file on the status branch, would hold each version seen per image from filing on, extended by the daily run, and each would become a control. Then a close could say "changed" or "unchanged, no longer listed" per image. Cost: a change to what an issue or the status branch records, its own criterion, and a migration for the open issues, which hold one version each.

Why A is drafted: the limit needs a database change that narrows an advisory while an issue is open, the evidence stays true when it happens, and B changes records that another task is rewriting now.

## References

`.specs/dhc-catalogue-mvp/requirements.md`, Req 6.56 and 6.78 with the amendment note of 2026-12-26; `design.md`, Decision 7, the passage "Specified 2026-12-26" and the five error-handling rows marked "from task 26.7"; `docs/live-evidence.md`, rows 6.56 (defect) and 6.78 (unexercised); `conductor/tracks/issue-body-size_20261225/`, the track of task 26.6, which left this task out of its scope; `conductor/tracks/per-digest-lifecycle_20261218/`, the track that introduced held actions.
