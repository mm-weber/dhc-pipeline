# Implementation plan: Every image started once before it is published

**Track ID:** smoke-proof_20261215
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-15
**Status:** [ ] phase 0 in review

## Overview

Three phases, three pull requests. Phase 0 is this pull request: the spec amendment (5.11 to 5.14 added, 7.7 amended, Decision 14 amended), task 17.5, ledger rows 5.11 to 5.14 and the track; the stale CONVENTIONS lines on the drill definition corrected; the owner answered open question 1 on 2026-12-15, A, and confirms by merging. Phase 1 is one pull request built by TDD: the declaration, its reader and its lint, the start, the affected-definitions rule, the wiring in `build.yml`, the seven checks, the documents. Phase 2 is the evidence: the first release after phase 1's merge read, a drill pull request that is never merged, and the record.

The orchestrator never implements code (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing test case, runs it and reports why it fails, and then a GREEN agent, which makes that case pass with the smallest change; the orchestrator reviews both, runs every suite the change touches and commits each signed, the test and the change apart. A guard that passes at once is proved by a mutation, named in its commit. Documents may be written by the orchestrator.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `smoke-proof`, from main 2d61c98.

### Tasks

- [x] **0.1 The amendment** (Req 5.11 to 5.14, 7.7): requirements.md's four criteria, 7.7 amended and the amendment note; design.md's Decision 14 amended and the onboarding flow; tasks.md's task 17.5 with its steps
- [x] **0.2 The ledger** (Req 7.11): rows 5.11 to 5.14, unexercised, each naming what will exercise it
- [x] **0.3 The stale lines**: `docs/CONVENTIONS.md`'s active-set rule named the drill definition as the reference instance of a `none` entry, retired on 2026-11-08 (task 16.16)
- [x] **0.4 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there. Track held-rows_20261211 marked in progress, #526 merged on 2026-12-15; its closing ticks wait for the first rescan after that merge and go into phase 1's pull request
- [ ] **0.5 The pull request**: title `conductor: track smoke-proof_20261215, every image started once before it is published (Req 5.11 to 5.14; task 17.5)`, a TL;DR, open question 1 with its options and the owner's answer; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-15) The seven FR statements and the four criteria pass the EARS validator in their acceptance-criteria shape; `scripts/lint-live-evidence.sh .`, `scripts/lint-conventions.sh` and `scripts/lint-log-anchors.sh all .` green; `yamllint .`; the link check green; no em-dashes added

## Phase 1: the start, its declaration, the documents (one pull request)

Dependency: phase 0 merged; open question 1 answered A by the owner on 2026-12-15. Worktree from the new main.

### Tasks (slices 1.1 to 1.9: RED agent, GREEN agent, orchestrator commits)

Suites in `scripts/*_test.sh`, as every script here has one. The start is tested against a fake `docker` on `PATH` that records its arguments and prints what the case gives it; the seven real starts were measured on 2026-12-15 (spec, the table).

- [ ] **1.1 RED and GREEN: the shape** (FR-3): `catalogue-policy.schema.yaml` gains `smoke: map(include('smoke_check'), key=str())`; `scripts/lint-policy-schema_test.sh` refuses an entry without `text`
- [ ] **1.2 RED and GREEN: the reader** (FR-3): `scripts/definition-lib.sh` reads one definition's check (entrypoint, arguments, text); `definition-lib_test.sh`. The refusal of a `smoke` proof kind keeps its words but no longer calls it "the next" kind
- [ ] **1.3 RED and GREEN: a check missing** (FR-3): `scripts/lint-smoke.sh` fails naming an active definition with no check
- [ ] **1.4 RED and GREEN: a check stray** (FR-3): the same lint fails naming a check of a definition outside the active set; a commented-out check is no check
- [ ] **1.5 RED and GREEN: a start that prints its text** (FR-1, FR-2): `scripts/smoke.sh` starts the image detached with `--network none --read-only --cap-drop ALL --security-opt no-new-privileges`, `${VERSION}` replaced by the definition's version, passes when the text appears, writes one notice naming the definition, the platform and the line, and removes the container
- [ ] **1.6 RED and GREEN: a start that does not** (FR-2): it fails with an error naming the definition and the platform and shows the last lines; the same when the container keeps running past the limit without the text, and the container is removed either way
- [ ] **1.7 RED and GREEN: the declared start** (FR-1): the arguments passed as declared, the entrypoint replaced only when the check names one, the platform passed when given
- [ ] **1.8 RED and GREEN: a changed check builds its definition** (FR-4): a function of `definition-lib.sh` names the definitions whose check differs between two versions of the policy file, added, edited or removed; the `changes` job calls it beside the accepted-risk rule
- [ ] **1.9 RED and GREEN: the wiring** (FR-1): `scripts/lint-release-steps.sh` holds the two steps in `build.yml`: on a pull request after the step `build` and before the local registry, on main after `manifests` and before `relscan`, each keeping the default condition, each running `scripts/smoke.sh` and nothing spliced into its command
- [ ] **1.10 The seven checks** (FR-3): `smoke:` in `catalogue-policy.yaml` with the table of the spec; `scripts/lint-smoke.sh` green on it; validate runs it beside `lint-products.sh`, and its suite beside the others
- [ ] **1.11 The documents** (FR-7): the manual (what a check is, the onboarding walkthrough's first pull request, one troubleshooting row), the pull request lane and the release lane of `docs/lanes.md`, one CONVENTIONS rule, the policy file's comment block, design.md's present tense
- [ ] **1.12 The record**: the plan's ticks and deviations; the closing ticks of track held-rows_20261211 once the first rescan after #526 is read; `tasks.md` 17.5's step 2; the ledger rows stay unexercised, the pull request's own run named in row 5.11 as the first start on a pull request once it is green
- [ ] **1.13 The pull request**: title `feat: every image started once before it is published (Req 5.11 to 5.14; task 17.5)`, a TL;DR; its own build starts hardened-app (the canary); its mergeable state read after the checks; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] Every script suite green, `yamllint .`, `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .`, the link check
- [ ] The pull request's build: the step that starts the image green for hardened-app, its notice read through the API
- [ ] The pull request's validate run green on its last commit

## Phase 2: the evidence (one pull request, and one drill pull request never merged)

Dependency: phase 1 merged.

- [ ] **2.1 The first release after the merge** (FR-6): a Renovate bump or a nightly publish; one notice per platform manifest, linux/amd64 and linux/arm64, read through the API; nothing tagged before them
- [ ] **2.2 The drill** (FR-6): a pull request, never merged, that touches `image/hardened-app/` so its build runs: commit one gives hardened-app's check a text it does not print, its build fails at the start naming hardened-app and linux/amd64; commit two removes the check, validate fails naming hardened-app. Closed unmerged, its branch kept until the record is merged
- [ ] **2.3 The record**: ledger rows 5.11 to 5.14 exercised with their runs; one LOG entry; `tasks.md` 17.5 ticked; this plan's closing ticks, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`
- [ ] **2.4 The pull request**: title `docs: the smoke check seen live (Req 5.11 to 5.14, 7.11; task 17.5)`; the owner merges (checkpoint)

## Final verification

- [ ] FR-1 to FR-7 each have their evidence in a suite, the ledger, the LOG or this plan
- [ ] Three pull requests merged by squash, the drill closed unmerged

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
