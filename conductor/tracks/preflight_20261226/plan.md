# Implementation plan: What a copy needs outside its files, declared and checked before its first run

**Track ID:** preflight_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-26
**Status:** [~] in progress (phase 0 merged as #615, 3d80ae2e, on 2026-12-27 without a comment, so the five drafted answers stand; phase 1 is being built)

## Overview

Three phases, three pull requests. Phase 0 was #615: the track, Req 7.7 and 7.10 amended, Req 7.21 to 7.23 and task group 32; the owner confirms by merging and answers the five open questions by review, or leaves them as drafted. Phases 1 and 2 are written for the drafted answers.

## Phase 0: the track and the criteria (task 32.1, #615)

- [x] **0.1** Measured before writing: what a copy needs, counted from the workflows, the manual and the register; a scratch copy with a secret no file declares; what GitHub answers without a token and with the token `gh` uses in the devcontainer, with the permission each refusal names
- [x] **0.2** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.3** Req 7.7 and 7.10 amended, Req 7.21, 7.22 and 7.23 with their note; the design's policy-file paragraph and error-handling rows; task group 32 with its coverage; ledger rows 7.21 to 7.23, each `awaiting:`; RFC 0003's step 7 marked as drafted
- [x] **0.4** The pull request; the owner merges (checkpoint): #615, merged on 2026-12-27 as 3d80ae2e without a comment

## Phase 1: secrets and environments declared (task 32.2, one pull request)

Dependency: phase 0 merged.

### Tasks

- [~] **1.1 RED and GREEN, one slice per behaviour:** a secret a workflow names and the policy file does not declare; one declared and not named; an environment named and not declared; one declared and not named; a job's secret declared at the workflow instead of the job; GitHub's own token never asked for (FR-1)
- [ ] **1.2** The schema's three keys with their cases; the five declaration lines of this tree; the lint against this repository
- [ ] **1.3** The drill: a draft pull request that names a secret no file declares, red naming the workflow and the secret, green after the restore; closed without a merge with a comment, its branch kept (FR-6)
- [ ] **1.4** The manual's row for the lint and its failure lines; the design's as-built line; one LOG entry
- [ ] **1.5** The pull request; the owner merges (checkpoint)

## Phase 2: the command (task 32.3, one pull request)

Dependency: phase 1 merged.

### Tasks

- [ ] **2.1 RED and GREEN, one slice per line it prints:** a declared secret, an environment and its rules, a secret of an environment, the deploy keys, private vulnerability reporting, the rulesets through `scripts/check-governance.sh`, public, issues, the page's source, Dependabot alerts (FR-2, FR-3)
- [ ] **2.2 RED and GREEN:** a refused read named with its permission; no token at all; a rate limit; missing and not read in one run; the three results (FR-4)
- [ ] **2.3 RED and GREEN:** the stand-in for GitHub fails on any request that is not a read (FR-2)
- [ ] **2.4** One validate step for the suite; the manual's "Operator setup" as one numbered list and the script table's row; register rows M15, M23, M33 and M36 point at the list (FR-5)
- [ ] **2.5** The run against this repository and the run from a scratch copy that declares `drill-absent`; ledger rows 7.21 to 7.23; one LOG entry (FR-6)
- [ ] **2.6** The pull request; the owner merges (checkpoint)

### Verification

- [ ] The suites of both phases pass; validate green on each pull request
- [ ] The two runs of 2.5 with every line they printed

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-26 | 0.1 | The settings get no declared list of their own, where RFC 0003's item 8 asks for "a declared list of the secrets and settings each lane and each substrate needs" | Each setting is asked for by a value the policy file declares already (`release.page`, `release.public`), by a committed file (the rulesets) or by a criterion (Req 9.2). A second list would have to be held equal to those | The secrets and environments are declared; the settings are fixed in the command; the spec's open question 5 puts the choice to the owner |
| 2026-12-28 | 1.2 | Five declaration lines, where the spec counted six and gave `rescan.yml` one secret of the repository | The spec's count read `rescan.yml`'s mention of `secrets.RENOVATE_TOKEN` as a read. It stands in a comment (line 660 on main 3d80ae2e, a fallback that was never wired): no job of `rescan.yml` reads a secret of the repository. Found when each job's parsed YAML was read, not the file's text | `rescan.yml` declares no `secrets` of its own, its job `status-data` its environment and one secret, its job `page` its environment; the spec's four places are corrected with this pull request. The three secrets of the repository stay three: `build.yml` and `renovate.yml` read them |
| 2026-12-26 | 0.1 | "Each substrate" of that item is left out | RFC 0002, which names the substrates, is undecided | Out of scope in the spec |
