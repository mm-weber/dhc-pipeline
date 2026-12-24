# Implementation plan: A close comment that stays short, its evidence in the data branch

**Track ID:** close-comment-size_20261223
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-23
**Status:** [~] phase 0 merged (#584, 62ffdfae); phase 1 merged (#585, 845857da), its first rescan read; the first close or reopen on main awaited (task 1.8)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 26.4 corrected; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 is built test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 26.4 with the measured limit
- [x] **0.2** The pull request; the owner merges (checkpoint) (#584, merged 2026-12-23; the drafted answers A, A, A stand)

## Phase 1: built (one pull request)

Dependency: phase 0 merged, with the owner's answers or the drafts. Task 26.4. Written for the drafted answers (A, A, A).

### Tasks

- [x] **1.1** Req 6.52, 6.53 and 6.57 amended and 6.72 added with a dated note, each new text passing the EARS check; the policy key for the number of evidence lines, held by the schema
- [x] **1.2 RED and GREEN:** the evidence file (FR-1), a slice per kind: a close on absence, a close on coverage, a reopen; then the command writes them with the status data
- [x] **1.3 RED and GREEN:** the bounded comment (FR-2), held on 1,000 generated digests; the link and the checksum
- [x] **1.4 RED and GREEN:** the apply step as a script with a stub `gh` (FR-3), first with today's behaviour, then one failure no longer stopping the rest
- [x] **1.5 RED and GREEN:** the job after the commit, its permission, the lint rule; the run's summary line moves with it
- [x] **1.6** The documents: the manual, the lane diagram, the design's note; ledger rows 6.52, 6.53, 6.57; the LOG entry
- [x] **1.7** The pull request; the owner merges (checkpoint) (#585, merged 2026-12-24)
- [~] **1.8** The first rescan after the merge read (51543466871, 2026-12-24: the job got the run's commit, nothing was decided to apply); the first live close or reopen still to come: its link and checksum

### Verification (orchestrator)

- [x] Every suite green; `scripts/render-verification.sh --check .` and the lints as validate runs them, green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-23 | 1.1 | Req 6.72 added and 6.47 left as it is; the track named 6.47, 6.52, 6.53 and 6.57 as amended | The comment's shape and its order after the commit are one rule for closes and reopens, so one criterion holds it; the evidence files are not named by the index and not on the page, so 6.47 says nothing wrong | The three criteria point to 6.72; ledger row 6.72 |
| 2026-12-23 | 1.2 | A reopen's evidence needed a slice of its own | The first version listed earlier reports and reports below the aperture that do not count for the finding, and missed the earlier report of a partly scanned digest; the RED agent found it | One counting rule in the reopen loop decides both (TestLifecycle_AReopenListsOnlyTheReportsThatCount) |
| 2026-12-23 | 1.2 | One file per issue kept, no shared examined file | Measured: a close with 1,000 images of two manifests is about 1 MB, 256 KB gzip'd; at today's seven supported digests about 7 KB in proportion | Look again when a run closes many issues at hundreds of images |
| 2026-12-23 | 1.3 | An evidence line is cut at 400 characters and says its verdict before any list | The number of lines alone does not bound a comment: one statement text or version list can be long | TestLifecycle_AnEvidenceLineSaysItsVerdictOnOneLine |
| 2026-12-23 | 1.5 | The lint also holds the hand-over between the jobs, parts (p) and (q) | A missing output or a swallowed exit code would leave the job skipped, or green with nothing applied | scripts/lint-rescan-reads_test.sh, cases 101 and 102 |
