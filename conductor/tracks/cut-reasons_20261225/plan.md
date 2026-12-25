# Implementation plan: A second reason at the cut, a row carried to the successor

**Track ID:** cut-reasons_20261225
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-25
**Status:** [x] complete with the merge of #601, the last phase (2026-12-25); phase 0 #598 (0786f98a); the drill #599, closed without a merge

## Overview

Two phases, two pull requests, and one drill pull request that is never merged. Phase 0 is this pull request: the track, Req 7.11 as amended and task group 28; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phase 1 is built test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). It branches from main once phase 0 is merged.

## Phase 0: the track and the criterion (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 7.11 amended with its note; design Decision 13 amended and the design's passage on live drills; task group 28 with its coverage; task 12.1's line on the cut
- [x] **0.3** The pull request; the owner merges (checkpoint): #598, merged 2026-12-25 as 0786f98a with no review comment, so the three drafted answers stand

## Phase 1: the check, the rows and the drill (tasks 28.2 and 28.3, one pull request)

Dependency: phase 0 merged. Written for the drafted answers.

### Tasks

- [x] **1.1 RED and GREEN:** a carried row passes, with `--cut` and without it; the refusal names all three kinds (FR-1, FR-2). RED 540a3823: four cases red, 15, 16, 21 and the new 29. GREEN b6dd2e25: 29 of 29
- [x] **1.2 RED and GREEN:** a carried row cites a LOG heading that resolves (FR-3; the draft stands). RED 5f4c913f: cases 30 and 31 red. GREEN 1ba8e13e: 31 of 31
- [x] **1.3** The drill of row 2.31: a draft pull request that takes one published pair out of the tree, red naming it, green with its `removed` entry; closed without a merge with a comment, its branch kept (FR-5). #599, four pushes: 44bc7b30 red (rule V1), d803634f green, f29054ad red (rules V3 and V2), 40c5baf0 green; the branch `removed-pair-drill` stays
- [x] **1.4** The LOG entry of the decisions; the rows as the table of FR-4 has them; the ledger's legend and row 7.11; the manual's rows; task group 28 and the track's closing ticks (FR-4, FR-6)
- [x] **1.5** The pull request: #601; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] `scripts/lint-live-evidence_test.sh` green; `scripts/lint-live-evidence.sh` green on the tree; `scripts/lint-live-evidence.sh --cut` fails on row 6.72 alone (31 of 31 cases; 191 criteria, 179 exercised, 1 defect, 0 drill, 11 unexercised; one failure with `--cut`, row 6.72)
- [x] `scripts/lint-log-anchors.sh all .`, `scripts/lint-conventions.sh`, `scripts/lint-time.sh` and `scripts/render-verification.sh --check` green
- [x] Validate green on the pull request; its ledger step is the first live run over a carried row (run 51826192556 on commit dfc073df, 132 steps green; recorded in the commit after it)

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-25 | 1.3 | The drill ran while phase 0 waited for its merge, before phase 1 | It needs no line of the check and nothing from #598; the owner's word on the rows was "make it happen or scratch it" | #599 opened from main b2bdbeee, read and closed before #598 merged; recorded with #601 |
| 2026-12-25 | 1.3 | A changed `image:` line where the spec says a pair taken out, and four pushes where FR-5 names two states | A deleted directory also fails `scripts/lint-compat.sh` in the same step, so the step would have stayed red with the entry in. The third push showed rules V3 and V2 at the cost of one more run | Rule V1 red and green, rules V3 and V2 red, the last push green with no difference to main |
| 2026-12-25 | 1.1 | Cases 15, 16 and 21 changed in the same red phase as the new case 29 | One behaviour, a third kind the check knows: the refusal's wording and the two probes follow from it | Four cases red together, each for the missing kind |
| 2026-12-25 | 1.2 | The line that collects a row's citations stands twice in the check | The smallest change added a branch for a carried row and left the path of an exercised row untouched | Left as it is; folding both into one block changes no behaviour |
| 2026-12-25 | 1.5 | The pull request was opened as a draft on the code alone | The task lines and the ledger cite its number | #601's text replaced when the documents were in |
| 2026-12-25 | 1.4 | No run of the whole chain in the devcontainer, and no link check or shellcheck there | The scratch folder of the earlier phases, with lychee and the chain script, was gone, and shellcheck is not installed | The ledger's suite and lint, the anchor lint, the conventions, time and register lints and the two render checks were run; validate on #601 is the whole chain |
