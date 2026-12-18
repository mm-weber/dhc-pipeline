# Implementation plan: A failed re-attestation holds back only the issues its digest bears on

**Track ID:** per-digest-lifecycle_20261218
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-18
**Status:** [ ] pending: phase 0 is this pull request

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.3; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 measures first, puts the drafted answers to the owner with the measurement, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.3
- [ ] **0.2** The pull request; the owner merges (checkpoint)

## Phase 1: measured, then built (one pull request)

Dependency: phase 0 merged, the owner's go. Task 26.3.

### Tasks

- [ ] **1.1** Measured first: every run with a failed re-attestation, the actions it held, each action's evidence
- [ ] **1.2** The owner's answer to how wide a hold is, with the measurement
- [ ] **1.3** Held per digest, test first: a failed digest holds its repository's issues, another repository's close applies, an issue naming both is held; the failure names what was held
- [ ] **1.4** The documents and the record; a run with a failed digest read, or a drill replaying the lifecycle's inputs
- [ ] **1.5** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |

---
