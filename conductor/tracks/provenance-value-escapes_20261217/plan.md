# Implementation plan: The five provenance values reach the policy and the recipe as declared, whatever characters they hold

**Track ID:** provenance-value-escapes_20261217
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-17
**Status:** [x] complete: phase 0 #556 (7452e8a), phase 1 #559 (08af26a); the first runs on main after the merge read on 2026-12-18

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 25.2; the owner confirms by merging. Phase 1 measures first, then builds test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). Open question 1 is put to the owner with the measurement, before the first RED.

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 25.2
- [x] **0.2** The pull request; the owner merges (checkpoint) (#556, merged 2026-12-17 as 7452e8a)

## Phase 1: measured, then refused or escaped (one pull request)

Dependency: phase 0 merged, the owner's go. Task 25.2. FR-1 to FR-4.

### Tasks

- [x] **1.1 The measurement** (FR-1) (2026-12-17: `data/provenance-value-escapes-2026-12-17.md` and its folder): the three characters, raw and escaped, through PyYAML, the pinned Kyverno's load, CEL and jq, offline; the note under `data/`
- [x] **1.2 The owner's answer** to open question 1, with the measurement (2026-12-18: A, refuse by name)
- [x] **1.3 RED and GREEN, one slice per character:** (802bde64 to 4ed82889; a second key held as a guard proved by mutation) refused by name (or escaped, per 1.2)
- [x] **1.4 The guard:** (held already by case 10a, today's declaration's whole recipe as a fixed text, and by `--check` on this repository) ordinary values render as today, this repository's renderings byte for byte (FR-3)
- [x] **1.5 The documents and the record:** the manual's note on the five values; the ledger row; the LOG entry; task 25.2
- [x] **1.6 The pull request**; the owner merges (checkpoint) (#559, merged 2026-12-18 as 08af26a; on it validate 50204565146, build 50204565250 and chart 50204565203 green, and the owner's dispatched rescan 50204875281 green, its consumer smoke test included)

### Verification (orchestrator)

- [x] `bash scripts/render-verification_test.sh` and every other suite green; `scripts/render-verification.sh --check .` green with no re-render (207 of 207)

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |

---
