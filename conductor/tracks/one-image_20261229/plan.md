# Implementation plan: A catalogue of one image passes every check and suite

**Track ID:** one-image_20261229
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-29
**Status:** [x] completed with #634 (phase 0 merged as #623, d9c2adc4, on 2026-12-29 without a comment, so the four drafted answers stand; phase 1 merged as #632, 2efee458, the same day without a comment; phase 2 merged as #634, 9850bfd6, the same day without a comment)

## Overview

Three phases, three pull requests. Phase 0 is documents only; the owner confirms by merging and answers the four open questions by review, or leaves them as drafted. Phase 1 is built on a local branch meanwhile and its pull request opens after phase 0 merges.

## Phase 0: the track and the criteria (task 33.1)

- [x] **0.1** Measured before writing: both copies of main 0eaa8993 through the 27 repository checks, 94 suites, both Go modules' cluster-free tests that read the tree and the Renovate rule test
- [x] **0.2** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.3** Req 7.24 to 7.26 with their note; the design's paragraph and one error-handling row; task group 33 with its coverage; ledger rows 7.24 to 7.26, each `awaiting:`
- [x] **0.4** The pull request; the owner merges (checkpoint): #623, merged on 2026-12-29 as d9c2adc4

## Phase 1: six places stop depending on the examples (task 33.2, one pull request)

Dependency: phase 0 merged. Each slice is seen failing on a copy first, then green on both copies and on the full tree.

- [x] **1.1** (dab04e17) `scripts/lint-policy-schema_test.sh`: the product faults go into the file's first product record
- [x] **1.2** (9f89fee6) `scripts/lint-probes_test.sh`: case 13 takes its count from the tree
- [x] **1.3** (35455f10) `scripts/lint-pins_test.sh`: cases about a shipped example run where it is there and name it where it is not
- [x] **1.4** (e676a548) `test/renovate/managers.test.mjs`: the same, and the tracking-scope cases bring their own active set
- [x] **1.5** (280a6ffb) `test/e2e`, `TestProbeDeclarations`: a probe no chart declares is logged (open question 3)
- [x] **1.6** (280a6ffb) `validate.yml`: the chart step checks every `chart/*/chart.yaml`, and none found is a failure
- [x] **1.7** The cases counted on the full tree before and after; the manual where it states the old behaviour; one LOG entry
- [x] **1.8** The pull request from branch `one-image-repair`; the owner merges (checkpoint): #632, merged on 2026-12-29 as 2efee458

## Phase 2: both copies on every pull request (task 33.3, one pull request)

Dependency: phase 1 merged.

- [x] (91b69858) **2.1 RED and GREEN, one slice per behaviour:** `scripts/one-image-copy.sh`: the copy switched off; the copy removed; a directory that exists refused; the tree it reads unchanged
- [x] (6c0d2d82) **2.2 RED and GREEN:** the commands read from `validate.yml`; none found is a failure; every failing one named with its copy
- [x] (6fc71579: 15 and 17 minutes on #634) **2.3** The job in `validate.yml`, once per copy; its name in `governance.required_checks` and `.github/rulesets/main_sec.json`; the time it takes on GitHub
- [x] (#635, validate run 52609630676) **2.4** The drill, never merged: a case that needs grafana, the job red naming the suite
- [x] **2.5** The manual, ledger rows 7.24 to 7.26, one LOG entry
- [x] **2.6** The pull request (#634); the owner merges and adds the check to GitHub's ruleset `main_sec` (checkpoint): merged on 2026-12-29 as 9850bfd6; `one image gate` added the same day, and the live ruleset read afterwards equals `.github/rulesets/main_sec.json`

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-29 | 1.5 | The logged line does not show in validate | Go hides what a passing test logs, and validate runs without `-v` | Left as it is and said so in the LOG |
| 2026-12-29 | 2.2 | `provenance-real_test.sh` runs on the copies too, where the spec left it out | The steps before it install its two tools, so it needs no exception | None is made |
| 2026-12-29 | 2.3 | The required check is a job of its own, `one image gate`, not the job of each copy | A matrix leg has no fixed name; `build gate` and `e2e gate` do the same | One name in the ruleset instead of two |
| 2026-12-29 | 2.3 | The steps of a copy run one after another, not four at a time | Order and environment are then GitHub's own | 15 and 17 minutes, where the spec inferred 10 to 12 |
| 2026-12-29 | 2.5 | A seventh place repaired: the manual's link to `chart/valkey/README.md` | The link check had not been run on the copies in phase 1 | The manual names the file without a link |
