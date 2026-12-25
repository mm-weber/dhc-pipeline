# Implementation plan: A second reason at the cut, a row carried to the successor

**Track ID:** cut-reasons_20261225
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-25
**Status:** [~] in progress (phase 0 in this pull request)

## Overview

Two phases, two pull requests, and one drill pull request that is never merged. Phase 0 is this pull request: the track, Req 7.11 as amended and task group 28; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 is built test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). It branches from main once phase 0 is merged.

## Phase 0: the track and the criterion (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 7.11 amended with its note; design Decision 13 amended and the design's passage on live drills; task group 28 with its coverage; task 12.1's line on the cut
- [ ] **0.3** The pull request; the owner merges (checkpoint)

## Phase 1: the check, the rows and the drill (tasks 28.2 and 28.3, one pull request)

Dependency: phase 0 merged. Written for the drafted answers.

### Tasks

- [ ] **1.1 RED and GREEN:** a carried row passes, with `--cut` and without it; the refusal names all three kinds (FR-1, FR-2)
- [ ] **1.2 RED and GREEN:** a carried row cites a LOG heading that resolves (FR-3; the owner's answer 1, or the draft)
- [ ] **1.3** The drill of row 2.31: a draft pull request that takes one published pair out of the tree, red naming it, green with its `removed` entry; closed without a merge with a comment, its branch kept (FR-5)
- [ ] **1.4** The LOG entry of the decisions; the rows as the table of FR-4 has them; the ledger's legend and row 7.11; the manual's rows; task group 28 and the track's closing ticks (FR-4, FR-6)
- [ ] **1.5** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] `scripts/lint-live-evidence_test.sh` green; `scripts/lint-live-evidence.sh` green on the tree; `scripts/lint-live-evidence.sh --cut` fails on row 6.72 alone
- [ ] `scripts/lint-log-anchors.sh all .`, `scripts/lint-conventions.sh`, `scripts/lint-time.sh` and `scripts/render-verification.sh --check` green
- [ ] Validate green on the pull request; its ledger step is the first live run over a carried row

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
