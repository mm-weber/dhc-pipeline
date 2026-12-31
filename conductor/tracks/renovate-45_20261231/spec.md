# Track specification: Renovate 45, and the alerts version 42 brings with it

## Overview

**Track ID:** renovate-45_20261231
**Type:** chore
**Priority:** high (the bot holds write access to this repository and runs every four hours)
**Created:** 2026-12-31
**Author:** the owner, drafted by the agent
**Spec source:** the owner's question of 2026-12-31 for a plan against the Dependabot alerts; the owner's yes of the same day to Renovate 45 as the main step, and to this track with `ubuntu-26.04` in place of `setup-node`; the owner's word of the same day that a custom runner is a track of its own; `.specs/dhc-catalogue-mvp/tasks.md` task group 36

### Description

**The question.** Dependabot lists well over a hundred alerts. What fixes them?

**The answer.** One upgrade. All but one come from Renovate 42.68.5 and the packages it brings into `test/renovate/package-lock.json`.

**Today, measured on 2026-12-31 on main 866ec919.** The agent's token cannot read the alerts (HTTP 403), so each pinned version was matched against GitHub's public advisory database. Withdrawn advisories are left out. Dependabot's own count can differ.

| Where | Advisories | Cause |
| --- | --- | --- |
| `test/renovate/package-lock.json` | 139: 11 critical, 64 high, 53 medium, 11 low | Renovate 42.68.5 and about 800 packages |
| `test/go.mod` | 1 high (CVE-2026-56852) | `golang.org/x/text` 0.38.0, fixed in 0.39.0 |
| `.github/requirements-ci.txt`, the Actions pins | 0 | |

**What is exposed.**

- **No published image.** The lockfile installs the tool that checks `renovate.json5` in validation. That job's token reads the repository's contents and no more, and the workflow hands it no secret.
- **The bot.** It runs the same Renovate version from a container image, with a token that writes to this repository and with the dhi.io login. Dependabot does not read that image, so the alert page does not show it.

**Why Req 3.14 did not clear them.** Renovate opens fix pull requests for packages a manifest names. `test/renovate/package.json` names two, `renovate` and `json5`. The packages those two bring in are outside its reach.

**What version 45 changes, on one example.** Renovate 42.68.5 pins `handlebars` 4.7.8, which has 3 critical advisories. Among the packages Renovate names itself, 42.68.5 has 63 advisories and 45.60.5 has 4, none critical or high. The packages further down, `tar` among them, are not measured for 45.

### The design, as drafted

1. **The Go alert:** pull request #637 moves `golang.org/x/text` to 0.45.0. It is rebased and merged as it is.
2. **Validator and bot move together** to one release of Renovate 45 that is at least three days old (Req 3.7). `scripts/lint-pins.sh` holds the two equal. #503 (42.99.0) is closed: it keeps 135 of the 139, all 11 critical ones among them.
3. **The two validation jobs that install Renovate run on `ubuntu-26.04`:** `conventions` and the job of the one-image copies, which repeats its steps. That image has Node 24.24.0; Renovate 45 asks for 24.22.3 or newer, or 26.13.1 or newer. Ubuntu 24.04 starts with Node 22.23.5, which 45 does not support.
4. **What is left is counted again** and each remaining alert is fixed or dismissed with its reason (Req 3.15, register M25).
5. **A Renovate major is looked at once a month,** so the count does not grow back unseen.

### What the release notes of 43, 44 and 45 ask of this repository

Read on 2026-12-31, not yet run.

| Change | Here |
| --- | --- |
| Node 22 no longer supported (43), minimum raised (45) | Design point 3 |
| `postUpgradeTasks` run without a shell (43) | The three commands are plain script calls, executable, with a `bash` first line. To be shown in the dry run |
| Renovate ships as ES modules (43) | `managers.test.mjs` loads internal files with `require`. The ones it names are still in 45.60.5; the suite shows whether they load |
| `minimatch` and `glob` majors can change how file patterns match (45) | Rules here use patterns such as `image/**`; the suite covers them |
| The `docker` command left the bot image (45) | `scripts/refresh-grafana.sh` names `docker` once; to be read |
| 44 | Released as a major by mistake; no breaking change listed |

## Requirements

No criterion is added. These hold already and are what the work is measured against: Req 3.7 (age), 3.14 and 3.15 (alerts), 7.5 (pins and hashes), 7.6 (newer versions reach us), 7.25 (the copies). Open question 1 rewords Req 3.14 in phase 3.

**Acceptance criteria:**

- [ ] `test/go.mod` holds `golang.org/x/text` at 0.39.0 or newer
- [ ] The lockfile and `renovate.yml` name the same release of Renovate 45, the bot image by digest
- [ ] Validation is green, both one-image copies included, with no case of the Renovate suite removed
- [ ] The dry runs of 42.68.5 and 45 are compared and each difference is explained
- [ ] The first scheduled run after the merge is green
- [ ] No critical or high advisory is open without a fix or a dismissal with its reason

## Scope

### In scope

- The four pull requests of the plan, and the register row for the monthly look

### Out of scope

- **A custom or smaller runner,** the Renovate check in a small job of its own included: a track of its own, the owner's word of 2026-12-31. It would not remove these alerts, since they come with Renovate's packages on any base image
- **`renovatebot/github-action` 43 to 48:** a pull request of its own, so that a failure has one possible cause
- **The other open Renovate pull requests:** track own-identity_20261229

## Dependencies

- None that block. #643 (track seed-tree_20261230, merged on 2026-12-31) holds task group 35; this track takes 36

## Risks

| Risk | What holds it |
| --- | --- |
| Version 45 proposes other updates, or merges by another rule | The dry runs compared before the merge; the rulesets bind the bot, which bypasses none (Req 3.17) |
| The bot fails after the merge | Reverting the pull request brings back the old version and digest |
| GitHub moves the Node version inside `ubuntu-26.04` | It moves within what GitHub ships for that label. A Node that Renovate does not support is an error Renovate reports |
| Validation runs on Node 24, the bot on Node 26 | Renovate supports both; the dry run uses the bot's own image |

## Open questions (the owner's call)

A merge without a comment accepts both drafts.

### 1. What Req 3.14 promises for packages a dependency brings in

- **Today:** Req 3.14 says Renovate opens a fix pull request for every alert on this repository's tooling. For `handlebars`, which only Renovate itself brings in, none was opened and none can be.
- **Drafted:** reword it in phase 3 to the dependencies a manifest names, and add a register row: once a month a maintainer looks at the pending Renovate major and at the open alerts. For `handlebars`, the monthly look finds the major that drops the old version.
- **The drafted text:** WHEN GitHub reports a vulnerability alert on a dependency that a manifest of this repository's own tooling names, in an ecosystem other than actions, THE Renovate Automation SHALL open a fix pull request to its lowest fixed version whatever that dependency's update scope. The rest of 3.14 stays as it is
- **What it costs:** the look rests on a person. An alert can stand up to a month.
- **The other choice:** the daily rescan files an issue for such an alert, as it does for Actions. `handlebars` would have been named the next day. It needs new code and tests, and on version 42 the issue would have listed over a hundred advisories. Not recommended until the count after the upgrade is known.

### 2. How version 45 is tried before the merge

- **Today:** `renovate.yml` has a dry-run switch, but its environment `renovate` serves `main` alone. A run from the pull request's branch gets no token, so 45 cannot be tried there before the merge.
- **Drafted:** run both bot images in the devcontainer with Renovate's full dry run, which writes nothing to GitHub, and compare the updates they propose. Example: both should propose lychee 0.25.0, as #647 does.
- **What it costs:** the devcontainer's firewall blocks some sources, and dhi.io needs its login, so those updates are not compared. The token there cannot read the alerts either.
- **The other choice:** open the environment to the branch for one run. That compares everything, and it hands the App's key to code that is not on `main`, which Req 3.16's setup exists to prevent. Not recommended.
