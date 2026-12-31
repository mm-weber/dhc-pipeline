# Implementation plan: Renovate 45, and the alerts version 42 brings with it

**Track ID:** renovate-45_20261231
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-31
**Status:** [~] phase 0 in review

## Overview

Four phases, four pull requests. Phase 0 is documents only; the owner confirms by merging and answers the two open questions by review, or leaves them as drafted.

## Phase 0: the track (task 36.1)

- [x] **0.1** Measured before writing: each pinned version of the npm lockfile, `test/go.mod`, the Python pins and the Actions pins against GitHub's advisory database; the release notes of Renovate 43, 44 and 45; the Node versions of GitHub's Ubuntu images
- [x] **0.2** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task group 36
- [ ] **0.3** The pull request; the owner merges (checkpoint)

## Phase 1: the Go alert (task 36.2, pull request #637)

Independent of phase 0.

- [ ] **1.1** #637 rebased on main, its checks green, `golang.org/x/text` at 0.39.0 or newer in `test/go.mod`
- [ ] **1.2** The owner merges (checkpoint)

## Phase 2: Renovate 45 (task 36.3, one pull request)

Dependency: phase 0 merged.

- [ ] **2.1** The release chosen: the newest 45 that is at least three days old; its advisories counted over the whole new lockfile, not only the packages Renovate names
- [ ] **2.2** The jobs `conventions` and the one-image copies on `ubuntu-26.04`; each gets an entry with its runner in `catalogue-policy.yaml`, whose default stays `ubuntu-latest`; `scripts/lint-workflow-policy.sh` holds the two equal
- [ ] **2.3 RED:** `scripts/lint-pins_test.sh` expects the new version and digest and fails
- [ ] **2.4 GREEN:** `test/renovate/package.json` with its lockfile, and `renovate-version` in `renovate.yml` with the image digest read from the registry
- [ ] **2.5** `managers.test.mjs` and the config validator under 45: each failing case repaired where the package changed, none removed
- [ ] **2.6** The one mention of `docker` in `scripts/refresh-grafana.sh` read; the three post-upgrade scripts run in the new bot image
- [ ] **2.7** The dry runs of 42.68.5 and 45 compared (open question 2), each difference explained in the pull request
- [ ] **2.8** The pull request; the owner merges (checkpoint); #503 closed
- [ ] **2.9** The first scheduled run after the merge read: green, and the dashboard as before

## Phase 3: what is left, and the monthly look (task 36.4, one pull request)

Dependency: phase 2 merged.

- [ ] **3.1** The owner reads the open alerts from GitHub, since the agent's token cannot; each is listed with fix or dismissal and its reason
- [ ] **3.2** The fixes; the dismissals are the owner's clicks. The first one also exercises ledger row 3.15
- [ ] **3.3** Req 3.14 reworded and the register row for the monthly look added (open question 1), with one LOG entry
- [ ] **3.4** The pull request; the owner merges (checkpoint); the track closed

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
