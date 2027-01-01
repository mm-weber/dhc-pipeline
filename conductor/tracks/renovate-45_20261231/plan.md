# Implementation plan: Renovate 45, and the alerts version 42 brings with it

**Track ID:** renovate-45_20261231
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-31
**Status:** [~] phases 1 and 2 in review

## Overview

Four phases, four pull requests. Phase 0 is documents only; the owner confirms by merging and answers the two open questions by review, or leaves them as drafted.

## Phase 0: the track (task 36.1)

- [x] **0.1** Measured before writing: each pinned version of the npm lockfile, `test/go.mod`, the Python pins and the Actions pins against GitHub's advisory database; the release notes of Renovate 43, 44 and 45; the Node versions of GitHub's Ubuntu images
- [x] **0.2** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`; task group 36
- [x] **0.3** The pull request; the owner merged it (#648, d827d48b); no comment, so both drafts stand

## Phase 1: the Go alert (task 36.2, pull request #637)

Independent of phase 0.

- [ ] **1.1** #637 rebased on main, its checks green, `golang.org/x/text` at 0.39.0 or newer in `test/go.mod`
- [ ] **1.2** The owner merges (checkpoint)

## Phase 2: Renovate 45 (task 36.3, one pull request)

Dependency: phase 0 merged.

- [x] **2.1** The release chosen: the newest 45 that is at least three days old; its advisories counted over the whole new lockfile, not only the packages Renovate names. 45.57.0, published 2026-12-28 09:22 UTC; the lockfile resolved with nothing newer than 13:00 UTC that day. `npm audit`: 139 (11 critical, 64 high) before, 40 (0 critical, 21 high) after, 33 of the 40 in `tar`; every high one is in the `tar` 7 that `@yarnpkg/core` asks for
- [x] **2.2** The jobs `conventions` and the one-image copies on `ubuntu-26.04`; each gets an entry with its runner in `catalogue-policy.yaml`, whose default stays `ubuntu-latest`; `scripts/lint-workflow-policy.sh` holds the two equal
- [x] **2.3 RED:** `scripts/lint-pins_test.sh` expects the new version and digest and fails
- [x] **2.4 GREEN:** `test/renovate/package.json` with its lockfile, and `renovate-version` in `renovate.yml` with the image digest read from the registry
- [x] **2.5** `managers.test.mjs` and the config validator under 45: each failing case repaired where the package changed, none removed. 723 cases pass on Node 24.24.0, one of them new
- [x] **2.6** The one mention of `docker` in `scripts/refresh-grafana.sh` read: a comment. The three post-upgrade scripts run in the new bot image: `refresh-definition.sh` for its six definitions and `refresh-grafana.sh` pass; `sync-go-version.sh` failed for want of Python and is now shell only (deviations log)
- [x] **2.7** The dry runs of 42.68.5 and 45 compared (open question 2), each difference explained in the pull request; one more on this branch's own config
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
| 2026-12-31 | 2.6 | `sync-go-version.sh` cannot run in the image of 45 | The image of 42.68.5 held Python 3.12 and PyYAML; the image of 45.57.0 holds neither, and the pin check the script asks needs both | First repair, refused by the owner on 2027-01-01: the bot installs Python for that task (30 to 100 seconds, no checksum, a version nothing bumps). Now each `go-version` line names its go.mod in a comment, the script rewrites it in plain shell, and the pin check, which works the go.mod out from the job, refuses a missing or wrong comment. `lint-pins.sh --go-versions` is gone with its one caller |
| 2026-12-31 | 2.5 | `scripts/check-pr-body.sh` changed too | 45 writes its note above a shortened pull request text in two lines; the check knew one | Both forms are passed over: #528 and #637 are open and carry the old one |
