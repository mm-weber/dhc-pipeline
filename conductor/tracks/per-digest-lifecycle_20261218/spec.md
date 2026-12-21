# Track specification: A failed re-attestation holds back only the findings its evidence bears on

## Overview

**Track ID:** per-digest-lifecycle_20261218
**Type:** feature
**Priority:** medium (no clock; one failed digest now holds back every issue of the catalogue for the day)
**Created:** 2026-12-18
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2026-12-18 after the scalability council; the owner's answers of 2026-12-18 after the second council (1 C, 2 as recommended, 3 task 26.4); `.specs/dhc-catalogue-mvp/tasks.md` task 26.3

### Description

The rescan closes, reopens and relabels cve issues on evidence from attested scan reports (Req 6.52 to 6.57). Its step "issue lifecycle, applied" applies nothing on a day the re-attestation of any digest failed (`rescan.yml`, its comment citing review D2): one failed digest holds back every issue of every repository.

Measured (`data/per-digest-lifecycle-2026-12-18.md`): over the 125 rescans since the hold was built (#189, 2026-09-09) it fired twice, both in run 48740732431 on 2026-12-11, during an outage of Sigstore's public transparency log. Each time it held one action, the close of #460, which attempt 3 applied at 20:12:57Z. In attempt 1 the one supported digest that failed was Grafana's, at its OpenVEX document: every supported scan report was attested and the close's evidence was whole, yet it waited 11 h 40 min. In attempt 2 two supported digests' scan reports failed, both cited by the close. 9 of that day's 11 failed digests were OpenVEX failures or digests no supported release points at, which no lifecycle action reads.

A close is a claim over the whole catalogue: Req 6.52 and 6.53 ask that the finding be absent or covered on every supported digest's attested scan report, and #460's close cites all seven. So at a hundred or a thousand images, any rule that needs every supported report attested on the same day holds every close on most days. The rule here makes each platform manifest's evidence its latest attested report: today's when today's signing succeeded, otherwise the one attested to it earlier, counted for a finding only where it agrees with the day's scan. The same comparison of a day's scan with the latest attested report is what track attest-on-change_20261218 needs; it is built here first.

## Functional requirements (EARS)

### FR-1: Measured first (Req 6.52 to 6.57)

THE Repository SHALL measure, before any change, on the runs of 2026-12-11 and every other run since the lifecycle step was built in which a re-attestation failed, which lifecycle actions were held, and for each whether any evidence it rests on came from a digest whose re-attestation failed.

**Acceptance criteria:**

- [x] A note under `data/` with each such run, its failed digests, the actions held and for each action the digests its evidence came from (`data/per-digest-lifecycle-2026-12-18.md` and its folder, 2026-12-18)

### FR-2: A failure holds only the evidence it touches (Req 6.52, 6.53, 6.57)

IF the re-attestation of a supported digest fails at its definition or at its scan reports THEN THE Scan Pipeline SHALL treat each platform manifest of that digest as having no scan report attested that day; and THE Scan Pipeline SHALL hold no lifecycle action for a failure of a digest's OpenVEX document (its previous document unreadable, the merge, the compile or its attestation) or for any failure of a digest that is not supported, and SHALL never hold a relabel.

**Acceptance criteria:**

- [x] The lifecycle tool reads the re-attestation record; its suite: a scan report failure on a supported digest, with no earlier report read, keeps the close of a finding absent there; an OpenVEX failure on a supported digest keeps nothing; a failure of a digest not supported keeps nothing; a relabel applies beside a scan report failure; each case seen failing first
- [x] The apply step no longer holds the whole catalogue; the workflow lints' cases changed test first

### FR-3: The latest attested report counts where it agrees (Req 6.52, 6.53, 6.54, 6.57)

WHEN a supported platform manifest has no scan report attested that day THE Scan Pipeline SHALL read the scan report attested to it at that moment, through verification against that catalogue policy file's identities, and SHALL count it as that manifest's evidence on a finding only where it agrees with that day's scan on that finding (absent, reported, or suppressed with the same kind and source) and, for a close, its vulnerability database was updated on or after the day that finding's issue was filed.

**Acceptance criteria:**

- [x] The tool's suite: an earlier report that agrees closes; one that disagrees keeps; one whose database predates the issue keeps; a closed issue whose finding an earlier report and the day's scan both report reopens; each case seen failing first
- [x] The read: a script with its suite, reading the attested scan reports of the platform manifests of every supported digest the record names as failed at its definition or scan reports, refusing by name an attestation that does not verify; a refused or missing read leaves that manifest without evidence
- [x] The design's passage on review D2 amended with a dated note; no criterion reworded: the evidence stays an attested scan report, and the day's unattested scan can only keep a close, never make one

### FR-4: Held per finding, by name (Req 6.52 to 6.57, 6.63)

IF a finding has no counted evidence on a supported platform manifest THEN THE Scan Pipeline SHALL keep open every open issue naming that finding, SHALL not reopen a closed one on that manifest's sighting alone, SHALL apply every other action that run decides, and SHALL fail that run naming each held action and the manifests it waits on.

**Acceptance criteria:**

- [x] The tool's suite: on a failed digest whose earlier report disagrees with the day's scan on one finding and agrees on another, the first close is kept and the second applies; the kept issue's reason names the manifest; seen failing first
- [x] The run's error line names the held actions and the manifests

### FR-4b: A digest not scanned completely reopens nothing on its own sighting (Req 6.57)

WHEN the re-attestation skips a supported digest that was not scanned completely THE Scan Pipeline SHALL not reopen a closed issue on a sighting in that digest's reports unless the scan report attested earlier to that platform manifest agrees with the day's scan on that finding, and SHALL hold that reopen by name as FR-4 holds one; closes stay held for such a digest as before (the owner's answer 2 of 2026-12-18), as ordinary keeps.

**Acceptance criteria:**

- [x] The tool's suite: a skipped digest's sighting holds the reopen, named and in `held`; with an earlier attested report that agrees, the issue reopens; each case seen failing first
- [x] The read script reads the earlier reports of a supported digest the record names as skipped
- [x] Added at the owner's word of 2026-12-18 ("Do small followup") on #567, where this was put as an older rule found on the way

### FR-5: A close names the earlier report it counts (Req 6.52, 6.53)

WHEN a close counts a scan report attested before that day THE Scan Pipeline SHALL name in that close's comment that report's manifest, the time its signed record was made and its scanner and database versions.

**Acceptance criteria:**

- [x] The tool's suite: the comment of a close counting an earlier report names it as FR-5 asks; seen failing first

### FR-6: The evidence (Req 7.11)

THE Repository SHALL record the measurement, the owner's answers and the change.

**Acceptance criteria:**

- [x] Ledger rows 6.52, 6.53 and 6.57 name the change; the manual's lifecycle section; one LOG entry
- [x] (drilled; no failed signing on main yet, see the LOG entry of 2026-12-21) A drill on the pull request: the lifecycle's inputs with one supported digest's scan reports failed, replayed through the built tool; the first real failure on main read if one comes within the track

## Scope

### In scope

- The lifecycle tool's inputs (the re-attestation record, the earlier attested reports, each issue's filing time) and its decisions; the verified read of the earlier reports; the order of the lifecycle steps in `rescan.yml` and the apply step's hold; the run's failure message; the close comment's naming of an earlier report

### Out of scope

- A digest not scanned completely: the tool keeps every open issue open, as today. The owner's answer 2 of 2026-12-18: no earlier report stands in for a scan that did not run; a failed scan is retried and alerted on, with the sharding of the rescan
- The size of a close comment, which names every supported digest examined (#460: 1,737 characters for seven) and passes GitHub's 65,536 at about 565: task 26.4, the owner's answer 3 of 2026-12-18
- Keeping each manifest's attested findings in a data branch, and attesting only on change: tracks status-record-size_20261218 and attest-on-change_20261218, which reuse this comparison
- What makes a re-attestation fail (Sigstore's availability); the status's held rows (Req 6.63, 6.64, track held-rows_20261211)

## Dependencies

- None open.

## Risks

| Risk | Mitigation |
| --- | --- |
| An issue closes on an earlier report that is stale | The earlier report counts only for a finding on which the day's scan agrees, and only when its database was updated on or after the issue was filed, so a database that did not yet know the vulnerability proves nothing; each bound has its own case; the comment names the report |
| The read of an earlier report needs the same transparency log whose outage made the signing fail | A read that fails leaves the manifest without evidence, which keeps only that finding's actions, never more than today's hold; whether cosign can verify from the attestation's own bundle without the log is measured in the read's slice |
| A comparison too loose (an exception that lapsed, a suppression of another kind) | The comparison is of the finding's whole state on the manifest: absent, reported, or suppressed with its kind and source; a case per state |

## Open questions (the owner's calls)

None. Answered on 2026-12-18: 1 C (the latest attested report as the evidence, B's narrowing as its first slices), 2 no earlier report for a digest not scanned, 3 the comment's size as task 26.4.

## References

- `rescan.yml` steps "issue lifecycle, …"; `triage/rescan/lifecycle.go`; `scripts/reattest.sh`, `scripts/fetch-sboms.sh`, `scripts/convert-vuln-report.sh`, `scripts/fill-scanner-db.sh`; `data/per-digest-lifecycle-2026-12-18.md`; LOG 2026-12-11, "six digests not re-attested"; review D2
