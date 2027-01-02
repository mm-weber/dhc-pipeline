# Implementation plan: The tools that decide a verdict, pinned

**Track ID:** tool-pins_20270101
**Spec:** [spec.md](./spec.md)
**Created:** 2027-01-01
**Status:** [~] phase 1 in progress

## Overview

Five phases, five pull requests: this one and four that build. Phase 0 is documents only; the owner confirms by merging and answers the three open questions by review, or leaves them as drafted. Each later phase starts from the main the one before it left.

## Phase 0: the track and the criteria (task 37.1)

- [x] **0.1** Read before writing: every workflow job and what it takes from GitHub's machine; `renovate.json5` and both install scripts; the decisions on record; what `actions/setup-python`, `uv`, Alpine and GitHub's machine images offer. The eleven pinned tools tried on Alpine 3.25
- [x] **0.2** Req 7.43 to 7.46 and the amendment of 7.5; the design's paragraph and its error rows; task group 37; four ledger rows; the spec, this plan, the metadata, the index, both registries
- [x] **0.3** The pull request; the owner merges (checkpoint): #676, 2fbc762d

## Phase 1: the pins we have, used everywhere (task 37.2, one pull request)

- [x] **1.1** Measured on GitHub's machine: which PyYAML each job imports before and after the install, and the seconds the install takes: PyYAML 6.0.3 before (read in one job on `ubuntu-latest`, drill #680), the pinned one after; 2 to 4 seconds
- [x] **1.2 RED and GREEN:** `scripts/setup-tools.sh` installs `.github/requirements-ci.txt` with `--require-hashes --only-binary :all:` and ends by naming the version and the file Python imports; a PyYAML other than the pinned one is a failure
- [x] **1.3 RED and GREEN:** the check of Req 7.44, in `scripts/lint-workflow-policy.sh`; then the step in the 14 jobs, in place of the four `pip install` lines
- [x] **1.4** The comparison: the OpenVEX documents, the release switches and the tag lists of all definitions, old against new, byte by byte; old against new: PyYAML 6.0.1 to 6.0.4 against 6.0.5, the pin since #677, 44 files the same
- [x] **1.5** The manual, the conventions, the trust table; one LOG entry
- [~] **1.6** The pull request, #679; the owner merges (checkpoint); the first release and the first rescan after it read

## Phase 2: jq, yq and the two test images (task 37.3, one pull request)

- [ ] **2.1 RED and GREEN:** `jq` and `yq` in `scripts/install-tool.sh`, each with its Renovate marker, and in `scripts/check-pin.sh` (Req 7.32); each checksum compared with its publisher's
- [ ] **2.2 RED and GREEN:** `scripts/setup-tools.sh` installs both and puts them first on the path
- [ ] **2.3 RED and GREEN:** `registry:2` gets a Renovate rule; `kind`'s node image is named with its digest and gets one
- [ ] **2.4** The comparison of 1.4 again; the documents; one LOG entry
- [ ] **2.5** The pull request; the owner merges (checkpoint)

## Phase 3: Python (task 37.4, one pull request)

- [ ] **3.1 RED and GREEN:** `uv` in `scripts/install-tool.sh` and `scripts/check-pin.sh`
- [ ] **3.2 RED and GREEN:** the Python version in one place, with a Renovate rule; `scripts/setup-tools.sh` installs it through `uv`, and the four packages into it; a download that differs from the checksum `uv` holds stops the job
- [ ] **3.3** The comparison of 1.4 again, on the old and the new Python
- [ ] **3.4** The documents; one LOG entry; ledger row 7.43
- [ ] **3.5** The pull request; the owner merges (checkpoint)

## Phase 4: the machine, named and recorded (task 37.5, one pull request)

- [ ] **4.1 RED and GREEN:** the check of Req 7.46; then `ubuntu-26.04` as the default of `catalogue-policy.yaml` and in the 17 jobs
- [ ] **4.2 RED and GREEN:** the machine image in the summaries of a release and a rescan, and in the status data (Req 7.45)
- [ ] **4.3** One row of the trust table for the programs that stay unpinned; the manual; one LOG entry
- [ ] **4.4** The pull request; the owner merges (checkpoint); the first release and the first rescan read; ledger rows 7.44 to 7.46; the track closed

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2027-01-01 | 1.2 | The packages go into a fresh virtual environment, `$RUNNER_TEMP/tools-python`, and not beside the machine's own | `pip` skips a package whose version the machine already has, so the machine's copy would be used and its checksum never checked | The environment's `bin` directory is put first on the path of every later step |
| 2027-01-01 | 1.3 | 15 jobs and not 14 | #678 added `renovate-approve.yml`, whose job `approve` runs our scripts; the check named it on the rebase | The job got the step. Where the install fails it judges nothing and writes "not-admitted", or a patch of a definition could be approved with the machine's PyYAML (Req 3.19) |
