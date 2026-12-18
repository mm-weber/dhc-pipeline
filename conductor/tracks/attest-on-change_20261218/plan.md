# Implementation plan: A scan report is attested when its findings change, not on every run

**Track ID:** attest-on-change_20261218
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-18
**Status:** [ ] pending: phase 0 is this pull request

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.2; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 measures first, puts the drafted answers to the owner with the measurement, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.2
- [ ] **0.2** The pull request; the owner merges (checkpoint)

## Phase 1: measured, then built (one pull request)

Dependency: phase 0 merged, the owner's go. Task 26.2.

### Tasks

- [ ] **1.1** Measured first: seven rescans, the changed and unchanged reports per day, the attest step's time
- [ ] **1.2** The owner's answer to what counts as a change, with the measurement
- [ ] **1.3** Attested on change, test first: an unchanged report kept and recorded as re-checked, a changed one attested; Req 6.42 amended
- [ ] **1.4** The documents and the record; the first rescans after the merge read, the step's time before and after
- [ ] **1.5** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |

---
