# Implementation plan: The positions a new catalogue starts with

**Track ID:** seed-positions_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-26
**Status:** [~] in progress (phase 0 is this pull request)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task group 31, with no criterion added; the owner confirms by merging and answers the five open questions by review, or leaves them as drafted. Phase 1 is the change, written for the drafted answers.

## Phase 0: the track (task 31.1, this pull request)

- [x] **0.1** Measured before writing: status issue #479; the policy file's comments; the rendering on a copy with the mode `required`; three copies of main 57512cf8, each run through every step of validate
- [x] **0.2** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task group 31 with its coverage; RFC 0003's open question 2 marked as drafted
- [ ] **0.3** The pull request; the owner merges (checkpoint)

## Phase 1: the positions stated, the rehearsal recorded (task 31.2, one pull request)

Dependency: phase 0 merged. Written for the drafted answers; a different answer to an open question changes this phase before it is opened.

### Tasks

- [ ] **1.1** `catalogue-policy.yaml`: the position a new catalogue starts with and its reason at `release.provenance`, `release.fail_closed` and `consumers.gating` (FR-1); the five drill records replaced by the ledger rows that hold them (FR-2)
- [ ] **1.2** The manual's section for a copy: the fifth item (FR-3)
- [ ] **1.3 GREEN after the RED seen on a copy:** `scripts/vex-portability_test.sh` and `scripts/consumer-smoke_test.sh` set the gating switch they test (FR-4)
- [ ] **1.4** The LOG entry with the three copies and the two suites run again (FR-5)
- [ ] **1.5** The pull request; the owner merges (checkpoint)

### Verification

- [ ] The policy file's parsed content equals main's; `scripts/release-policy.sh . check`, the schema check and the rendering's drift check pass
- [ ] The two suites pass on this tree and on a copy with the gating switch on
- [ ] Every validate step on a copy of the branch, as it stands and with the three switches strict
- [ ] Validate green on the pull request

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-26 | 0.2 | No second file is drafted, where RFC 0003's step 6 is "a seed file with the product's defaults" | Decisions already taken answer the RFC's question 2, and one value differs from this repository's, `release.provenance`. A second file of 557 lines would have had to follow each of the 20 commits that changed the policy file since 2026-12-01 | The position is to stand in each switch's comment and in the manual; the spec's open question 4 puts the choice to the owner |
| 2026-12-26 | 0.1 | The three copies ran side by side, and one suite failed on the third copy for that reason alone | `scripts/lint-rescan-reads_test.sh` checks that no `sleep 30` it started is left running, and saw the two other runs' own: "after the lint, 'sleep 30' process(es) that were not running before it are still running (pid(s) 196907 196909)" | Run again alone on that copy: "all lint-rescan-reads tests passed". The counts in the spec are the ones after that run |
| 2026-12-26 | 0.1 | The measuring found a defect this track did not set out for: two suites fail where a catalogue turns `consumers.gating` on | Each copies the live policy file into its sandbox and assumes the switch is off. Example: `scripts/consumer-smoke_test.sh`, `FAIL good day`, 8 cases | FR-4 and task 1.3: each suite sets the switch in its own sandbox |
