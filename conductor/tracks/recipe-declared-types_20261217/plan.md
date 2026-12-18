# Implementation plan: The consumer recipe verifies every declared attestation type, and no other

**Track ID:** recipe-declared-types_20261217
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-17
**Status:** [x] complete: phase 0 #556 (7452e8a), phase 1 #558 (91fb6e4); the first consumer smoke test on main after the merge read on 2026-12-18

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the track and task 25.1; the owner confirms by merging and answers the open question by review, or leaves it as drafted. Phase 1 builds it test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md).

## Phase 0: the track (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task 25.1
- [x] **0.2** The pull request; the owner merges (checkpoint) (#556, merged 2026-12-17 as 7452e8a)

## Phase 1: the recipe follows the declaration (one pull request)

Dependency: phase 0 merged, the owner's go. Task 25.1. FR-1 to FR-3.

### Tasks

- [x] **1.1a RED and GREEN: no SBOM declared** (41ed22cd, e035b7a4) renders no SBOM step
- [x] **1.1b RED and GREEN: no OpenVEX declared** (72ef71e7, 1636173e) renders no OpenVEX step, and the scan steps run without `--vex openvex.json`, the file that step writes
- [x] **1.2 RED and GREEN: a declared `cyclonedx`** (860ce8c6, de85ecd0) renders its step from its role
- [x] **1.3 RED and GREEN: a two-role `vuln`** (8ceca1a6, c37835cc) renders its step admitting either role, grouped as the OpenVEX step is
- [x] **1.3b RED and GREEN: a step's form follows its type's roles:** (133d5e50, 4b5ce40c; the refactor to one rule per type, 6e49d78a) one role, the one-role step
- [x] **1.3c RED and GREEN: a step names its role's variable, written once whenever a step names it:** `cyclonedx: [re-attester]` uses `$RESCAN`; a two-role `vuln` beside no OpenVEX writes `RESCAN=` (today unbound under `set -u`)
- [x] **1.3d RED and GREEN: a role of another name** gets its own variable, its name upper-cased with `-` as `_`, and a type of three roles chains all three
- [x] **1.3e RED and GREEN: two roles whose variables would share a name** (add73cdf, 0dc2582a; also `REF`, `ISSUER` and names bash cannot assign) are refused by name
- [x] **1.4 The guard:** (held already by case 10a, today's declaration's whole block as a fixed text, and by `--check` on this repository) today's declaration renders today's blocks byte for byte (FR-2); proved by mutation if it passes at once
- [x] **1.5 The documents and the record:** the manual's description of the recipe; ledger row 7.8; the LOG entry; task 25.1
- [x] **1.6 The pull request**; the owner merges (checkpoint) (#558, merged 2026-12-18 as 91fb6e4)

### Verification (orchestrator)

- [x] `bash scripts/render-verification_test.sh` and every other suite green; `scripts/render-verification.sh --check .` green with no re-render (270 of 270)
- [x] The first consumer smoke test on main after the merge read (2026-12-18, on 08af26a, which holds 91fb6e4: the owner's dispatched rescan 50204875281 green at its step "consumer smoke test (Req 9.13)", the recipe from README.md run against a supported full-release digest; validate, build and chart green on 91fb6e4 and 08af26a)

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-17 | 1.3e | A role whose variable would be one of bash's own (`PATH`, `IFS`, `HOME`) is not refused | Measured by the test agent: a role `path` named by a step sets `PATH`, and the recipe then fails at its next command (`jq` and `cosign` not found); it never admits a wrong identity | The owner's answer of 2026-12-18 on #558: A, left as it is |
| 2026-12-17 | 1.3 | The slices 1.3b to 1.3e replace the three added earlier: a role's variable is `BUILD` for the signing role, `RESCAN` for `re-attester`, and any other role's name upper-cased; a type of three or more roles chains them all instead of being refused; two roles mapping to one variable name are refused | Decided by the orchestrator inside FR-1 ("admitting the identities of its declared roles"): the schema and the policy accept any number of roles and the design says a fork adds roles, so a refusal would stop the policy rendering for a declaration it serves; today's two names keep this repository's recipe byte for byte (FR-2) | Done this way |
| 2026-12-17 | 1.3 | Three slices added, 1.3b to 1.3d | The agents read in the renderer that every single-role step writes the releaser's identity whatever role is declared, that `RESCAN=` is written only for a two-role OpenVEX, and that a third role is dropped silently while the schema and the policy accept any number | Each held by its own failing case |
| 2026-12-17 | 1.1 | Split in two, the SBOM and the OpenVEX; the OpenVEX half also takes `--vex openvex.json` out of the scan steps when no OpenVEX is declared | The scan steps read the file the OpenVEX step writes (one step per declared consumer, Req 9.11), so a recipe without that step and with the flag would fail at the first scan; an empty map is the two halves together | Done this way |

---
