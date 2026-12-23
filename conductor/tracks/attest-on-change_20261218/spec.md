# Track specification: A scan report is attested when its findings change, not on every run

## Overview

**Track ID:** attest-on-change_20261218
**Type:** feature
**Priority:** medium (no clock; the costliest daily step, and the one that depends on the public transparency log every day)
**Created:** 2026-12-18
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2026-12-18 after the scalability council; `.specs/dhc-catalogue-mvp/tasks.md` task 26.2

### Description

Req 6.42 asks every scheduled rescan to attest each tag-referenced platform manifest's scan report to that manifest, replacing the one before, on every run. Each attestation is signed keyless and written to Sigstore's public transparency log. Measured on rescan run 50087212880 (2026-12-17): the step "attest today's reports, re-attest OpenVEX on change" took 13.6 of the run's 38.5 minutes, for 35 tag-referenced digests and their platform manifests. On 2026-12-11 the log failed uploads and six digests could not be re-attested that day (run 48740732431).

Most days a manifest's scan finds what it found the day before. Attesting the same findings again costs time and a dependency on the log, and proves nothing new. The OpenVEX document is already attested only on change (Req 6.43).

## Functional requirements (EARS)

### FR-1: Measured first (Req 6.42)

THE Repository SHALL measure, before any change, over at least seven consecutive scheduled rescans, for how many platform manifests each day's scan report differs from the attested one in its findings, and in its scanner or database version alone, and the time each run spends attesting.

**Acceptance criteria:**

- [x] A note under `data/` with the counts per day and the run ids, measured by a step added for it or read from the runs' published data, nothing attested by the measurement itself

### FR-2: Attested on change (Req 6.42 amended, 6.54, 6.55)

WHEN a scheduled rescan's scan report for a tag-referenced platform manifest differs in its findings, reported or suppressed, from that manifest's attested scan report, that attested report was made that catalogue policy file's declared number of days earlier or more, or a number of attested scan reports of that manifest other than one can be read through verification THE Scan Pipeline SHALL attest that rescan's scan report to that manifest, replacing the attested one; and in every other case SHALL keep the attested one and SHALL record in that run's status data that it was re-checked that day.

A finding is compared whole: vulnerability, package, installed and fixed version, severity, and for a suppressed one its status, source and statement. The age is counted in UTC days from the scan time the signed record carries (`scanFinishedOn`, seconds before the signing). Any doubt signs: the old report unreadable, two of them, an unreadable date.

**Acceptance criteria:**

- [x] Req 6.42 amended, with a dated note, its new text passing the EARS check
- [x] The suites: an unchanged report keeps its attestation and is recorded as re-checked; a report gaining or losing one finding is attested; each case seen failing first
- [x] The cve issues' lifecycle (Req 6.52 to 6.57) unchanged: it reads the attested report, which equals the day's scan in its findings

### FR-3: The evidence (Req 7.11)

THE Repository SHALL record the measurement, the change and the first rescans after it.

**Acceptance criteria:**

- [x] Ledger rows 6.42 and 6.55 name the change; one LOG entry; the first rescans after the merge read, the attest step's time before and after

## Scope

### In scope

- The scan report's attestation in the re-attestation step and its script; the status data's record of a re-check

### Out of scope

- The OpenVEX attestation (already on change, Req 6.43); signing and the release's attestations; running a private transparency log

## Dependencies

- None open. Track status-record-size_20261218 touches the same status data; whichever merges second takes the other's shape.
- The comparison of a day's scan with a manifest's latest attested report, finding by finding, is built first by track per-digest-lifecycle_20261218 (task 26.3, the owner's answer of 2026-12-18 after the second council); this track reuses it rather than building a second one.

## Risks

| Risk | Mitigation |
| --- | --- |
| An attestation weeks old serves as the day's evidence, and a reader takes its database version for today's | FR-2 records in the status data, per digest, how many reports were kept and re-checked that day; the manual tells the reader a signed report can be about a week old |
| "Same findings" is computed wrong and a changed report is not attested | FR-2's suite cases, and the lifecycle reading the attested report, which a mismatch would show as a finding open on one side only |

## Open questions (the owner's calls)

None. Answered on 2026-12-21: C, a report is signed again when its findings change or when the signed one is 7 days old; a new scanner or database version alone is no change.

## References

- `rescan.yml` step "attest today's reports, re-attest OpenVEX on change"; `scripts/reattest.sh` and its suite; ADR 0004; LOG 2026-12-11
