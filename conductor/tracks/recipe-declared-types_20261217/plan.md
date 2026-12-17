# Implementation plan: The consumer recipe verifies every declared attestation type, and no other

**Track ID:** recipe-declared-types_20261217
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-17
**Status:** [ ] pending: phase 0 is this pull request

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 25.1; the owner confirms by merging and answers the open question by review, or leaves it as drafted. Phase 1 builds it test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 25.1
- [x] **0.2** The pull request; the owner merges (checkpoint) (#556, merged 2026-12-17 as 7452e8a)

## Phase 1: the recipe follows the declaration (one pull request)

Dependency: phase 0 merged, the owner's go. Task 25.1. FR-1 to FR-3.

### Tasks

- [ ] **1.1a RED and GREEN: no SBOM declared** renders no SBOM step
- [ ] **1.1b RED and GREEN: no OpenVEX declared** renders no OpenVEX step, and the scan steps run without `--vex openvex.json`, the file that step writes
- [ ] **1.2 RED and GREEN: a declared `cyclonedx`** renders its step from its role
- [ ] **1.3 RED and GREEN: a two-role `vuln`** renders its step admitting either role, grouped as the OpenVEX step is
- [ ] **1.4 The guard:** today's declaration renders today's blocks byte for byte (FR-2); proved by mutation if it passes at once
- [ ] **1.5 The documents and the record:** the manual's description of the recipe; ledger row 7.8; the LOG entry; task 25.1
- [ ] **1.6 The pull request**; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] `bash scripts/render-verification_test.sh` and every other suite green; `scripts/render-verification.sh --check .` green with no re-render
- [ ] The first consumer smoke test on main after the merge read

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-17 | 1.1 | Split in two, the SBOM and the OpenVEX; the OpenVEX half also takes `--vex openvex.json` out of the scan steps when no OpenVEX is declared | The scan steps read the file the OpenVEX step writes (one step per declared consumer, Req 9.11), so a recipe without that step and with the flag would fail at the first scan; an empty map is the two halves together | Done this way |

---
