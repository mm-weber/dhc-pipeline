# Implementation plan: The status split by definition, out of the issue, for a catalogue of a thousand images

**Track ID:** status-record-size_20261218
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-18
**Status:** [x] complete: phase 0 #561 (3508e8ca), phase 1 #579 (00d135d3); the first three rescans on main read on 2026-12-23

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.1; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 measures first, puts the drafted answers to the owner with the measurement, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.1
- [x] **0.2** The pull request; the owner merges (checkpoint) (#561, merged 2026-12-18; the owner's go of 2026-12-22 on both drafted answers: a data branch, the issue a bounded summary)

## Phase 1: the status split by definition (one pull request)

Dependency: phase 0 merged with the owner's answers to the two open questions (or the drafts), the owner's go. Task 26.1. No measurement phase: the owner's correction of 2026-12-18.

### Tasks

- [x] **1.1** The amendments (Req 6.68 added to the four: its removed rows sat in the issue): Req 6.47, 6.61, 6.66 and 6.67 reworded with dated notes, each new text passing the EARS check
- [x] **1.2 RED and GREEN:** the status tool writes one file per definition and an index (FR-1), a slice per property:
    - [x] 1.2a a definition's file holds only its own digests and findings; a finding of a shared repository is in the file of each definition whose digest carries it, one naming no digest in every file of the repository (the page's rule, `BuildPage`)
    - [x] 1.2b the index names each definition's file with its counts, and its aggregates equal the status data's
    - [x] 1.2c every finding and digest that no definition's file holds goes to a file of its repository's own (`unowned/<name>.json`): a removed repository's rows, and a finding on a digest no definition's tags reference (found by slice 1.2a), so no clock is lost
    - [x] 1.2d the command writes the files, the definition files before the index
- [x] **1.3 RED and GREEN:** the read-back from the declared place (FR-2): 1.3a the join of an index and its files gives back the status data, a shared finding once; 1.3b a missing file refused by name; 1.3c the command reads them; 1.3d `check-inactive-digests.sh` (Req 1.15) reads its baseline from them
- [x] **1.4 RED and GREEN:** the move (FR-5): no index there, the issue's JSON read once and every file written; no clock lost
- [x] **1.5 RED and GREEN:** the issue a bounded summary (FR-3), held on 1,000 generated definitions (1.5a the summary; 1.5b the command writes it; 1.5c an issue that is already a summary refused as the previous status; 1.5d the refactor)
- [x] **1.6 RED and GREEN:** the page an index and a page per definition (FR-4), held on 1,000 generated definitions (1.6a the index page; 1.6b a definition's page from its own file; 1.6c the command writes the site, the one page of every finding removed)
- [x] **1.7** The writing job and the declared place: the job with its one permission, the place's protection (a ruleset is the administrator's act: put to the owner with the exact export), the workflow lints green (1.7a the two values in the policy file; 1.7b `status-branch.sh`; 1.7c the workflow and lint rule R6; 1.7d a month starts once; the ruleset is put to the owner in the pull request)
- [x] **1.8** The documents and the record; the first rescans on main after the merge read, the clocks compared with the run before
- [x] **1.9** The pull request; the owner merges (checkpoint) (#579, merged 2026-12-22 as 00d135d3)

### Verification (orchestrator)

- [x] (on #579, every check green) Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |

---
| 2026-12-22 | 1.7 | The run that finds no branch leaves the issue untouched; the summary appears one run later | Until the branch's first commit the issue holds the only copy of the clocks, and the publish step runs before that commit | Rule R6 of `lint-rescan-reads.sh` holds the condition |
| 2026-12-22 | 1.7d | A slice added: a rollover on a previous status already of that month is no rollover | Found by the review of 1.7c: data committed before the month's issue exists would start the month twice and drop its fixed rows | Test and fix |
