# Track specification: A failed re-attestation holds back only the issues its digest bears on

## Overview

**Track ID:** per-digest-lifecycle_20261218
**Type:** feature
**Priority:** medium (no clock; one failed digest now holds back every issue of the catalogue for the day)
**Created:** 2026-12-18
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2026-12-18 after the scalability council; `.specs/dhc-catalogue-mvp/tasks.md` task 26.3

### Description

The rescan closes, reopens and relabels cve issues on evidence from attested scan reports (Req 6.52 to 6.57). Its step "issue lifecycle, applied" applies nothing on a day the re-attestation of any digest failed (`rescan.yml`, its comment citing review D2): one failed digest holds back every issue of every repository.

The real event: on 2026-12-11 the transparency log failed uploads, and the runs of 08:44 and 10:10 UTC each had six and five digests not re-attested, grafana's among them; neither applied any lifecycle action to any issue; the run of 19:56 UTC, with nothing failed, closed #460 (LOG 2026-12-11). At seven images such a day is rare; with hundreds of digests a day with no failure at all becomes rare, and issues would seldom close.

## Functional requirements (EARS)

### FR-1: Measured first (Req 6.52 to 6.57)

THE Repository SHALL measure, before any change, on the runs of 2026-12-11 and every other run since the lifecycle step was built in which a re-attestation failed, which lifecycle actions were held, and for each whether any evidence it rests on came from a digest whose re-attestation failed.

**Acceptance criteria:**

- [ ] A note under `data/` with each such run, its failed digests, the actions held and for each action the digests its evidence came from, read from the runs' published data and the LOG

### FR-2: Held per digest (Req 6.52 to 6.57, 6.63)

IF re-attestation of a supported digest fails THEN THE Scan Pipeline SHALL hold every lifecycle action whose evidence includes that digest's scan report or its repository's supported digests (open question 1), SHALL apply every other lifecycle action that run computes, and SHALL name in that run's failure the actions it held.

**Acceptance criteria:**

- [ ] The lifecycle tool's suite: a failed digest in one repository holds that repository's issues and applies another repository's close; an issue naming both repositories is held; each case seen failing first
- [ ] The design's passage on review D2 amended with a dated note; no criterion reworded

### FR-3: The evidence (Req 7.11)

THE Repository SHALL record the measurement and the change.

**Acceptance criteria:**

- [ ] Ledger rows 6.52 and 6.57 name the change; one LOG entry; the first run after the merge with a failed digest read, if one comes within the track, otherwise a drill on a pull request with the lifecycle's inputs replayed

## Scope

### In scope

- The lifecycle's apply step and the lifecycle tool's selection of actions; the run's failure message

### Out of scope

- What makes a re-attestation fail (Sigstore's availability); the status's held rows (Req 6.63, 6.64, track held-rows_20261211)

## Dependencies

- None open.

## Risks

| Risk | Mitigation |
| --- | --- |
| An issue closes on evidence that a failed digest would have contradicted | FR-2 holds every issue whose evidence includes the failed digest's repository, not only the digest; open question 1 |

## Open questions (the owner's calls)

1. **How wide a hold is.** Drafted: every issue that names the failed digest's repository, since an issue's evidence is every supported digest of the images it names (Req 6.52, 6.56). The narrower choice: only the issues whose finding the failed digest's report carries, which holds less but rests on a report the run could not attest.

## References

- `rescan.yml` step "issue lifecycle, applied"; the lifecycle tool under `triage/rescan`; LOG 2026-12-11, "six digests not re-attested"; review D2
