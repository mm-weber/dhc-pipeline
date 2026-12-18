# Implementation plan: The status keeps its state outside one issue body

**Track ID:** status-record-size_20261218
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-18
**Status:** [ ] pending: phase 0 is this pull request

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.1; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 measures first, puts the drafted answers to the owner with the measurement, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.1
- [ ] **0.2** The pull request; the owner merges (checkpoint)

## Phase 1: measured, then built (one pull request)

Dependency: phase 0 merged, the owner's go. Task 26.1.

### Tasks

- [ ] **1.1** Measured first: the cap, on a repository the owner names, and every month's issue size
- [ ] **1.2** The state kept outside the issue: the declared place, the read-back, the one-time read of the issue's JSON, Req 6.47 amended
- [ ] **1.3** The ceiling: a declared size, a run that would pass it fails by name and leaves the issue
- [ ] **1.4** The documents and the record; the first rescan after the merge read
- [ ] **1.5** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |

---
