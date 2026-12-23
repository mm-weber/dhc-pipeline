# Implementation plan: A scan report is attested when its findings change, not on every run

**Track ID:** attest-on-change_20261218
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-18
**Status:** [x] complete: phase 0 #561 (3508e8ca), phase 1 #576 (9f3ac4dd); the first four rescans on main read on 2026-12-23

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.2; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 measures first, puts the drafted answers to the owner with the measurement, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.2
- [x] **0.2** The pull request; the owner merges (checkpoint) (#561)

## Phase 1: measured, then built (one pull request)

Dependency: phase 0 merged, the owner's go. Task 26.2.

### Tasks

- [x] **1.1** Measured first: seven rescans, the changed and unchanged reports per day, the attest step's time (2026-12-21, `data/attest-on-change-2026-12-21.md`: 16 scheduled rescans, 52 of 61 comparisons unchanged)
- [x] **1.2** The owner's answer to what counts as a change, with the measurement (2026-12-21: C, the findings change or the signed report is 7 days old); Req 6.42 amended
- [x] **1.3 Attested on change, test first:**
  - [x] **1.3a** (dea4cc0e to 59d7c087, four cases) `scripts/compare-scan-reports.sh`: two predicates, today and the maximum age in days; unchanged, or changed with the reason in one line
  - [x] **1.3b** (2f03fccf, a04db81d) the policy key `triage.report_max_age` (7d), read by `scripts/triage-policy.sh report-max-age`, held by the schema
  - [x] **1.3c** (0c67a6b9, 4c6739ad; every doubt signs, guarded in 212b87be, proved by three mutations) `scripts/reattest.sh` reads the attested report through verification and signs only on a change; an unreadable or second report signs
  - [x] **1.3d** (03b16853, 08b72b0e) the record and the status data say how many of a digest's reports were kept and re-checked; the run's summary counts them
- [x] **1.4** The documents and the record (46f634d9); the first rescans after the merge read, the step's time before and after
- [x] **1.5** The pull request; the owner merges (checkpoint) (#576, merged 2026-12-21 as 9f3ac4dd)

### Verification (orchestrator)

- [x] Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-21 | 1.1 | Measured from the status issue's edit history, per repository and for supported digests, not per platform manifest over seven new rescans | The history already holds 16 scheduled rescans; the token cannot list old attestations in the registry | The note says what stays unmeasured: older tag-referenced digests and single platforms |

---
