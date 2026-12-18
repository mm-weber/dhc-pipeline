# Implementation plan: The status split by definition, out of the issue, for a catalogue of a thousand images

**Track ID:** status-record-size_20261218
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-18
**Status:** [ ] pending: phase 0 is this pull request

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.1; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 measures first, puts the drafted answers to the owner with the measurement, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.1
- [ ] **0.2** The pull request; the owner merges (checkpoint)

## Phase 1: the status split by definition (one pull request)

Dependency: phase 0 merged with the owner's answers to the two open questions (or the drafts), the owner's go. Task 26.1. No measurement phase: the owner's correction of 2026-12-18.

### Tasks

- [ ] **1.1** The amendments: Req 6.47, 6.61, 6.66 and 6.67 reworded with dated notes, each new text passing the EARS check
- [ ] **1.2 RED and GREEN:** the status tool writes one file per definition and an index (FR-1), a slice per property: a definition's file holds only its own; the index's aggregates equal today's; the index's line per definition
- [ ] **1.3 RED and GREEN:** the read-back from the declared place (FR-2): clocks carried forward; a definition added or retired; a file the index names but which is missing, refused by name
- [ ] **1.4 RED and GREEN:** the move (FR-5): no index there, the issue's JSON read once and every file written; no clock lost
- [ ] **1.5 RED and GREEN:** the issue a bounded summary (FR-3), held on 1,000 generated definitions
- [ ] **1.6 RED and GREEN:** the page an index and a page per definition (FR-4), held on 1,000 generated definitions
- [ ] **1.7** The writing job and the declared place: the job with its one permission, the place's protection (a ruleset is the administrator's act: put to the owner with the exact export), the workflow lints green
- [ ] **1.8** The documents and the record; the first rescans on main after the merge read, the clocks compared with the run before
- [ ] **1.9** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |

---
