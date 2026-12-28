# Implementation plan: What a copy needs outside its files, declared and checked before its first run

**Track ID:** preflight_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-26
**Status:** [~] in progress (phase 0 merged as #615, 3d80ae2e, on 2026-12-27 without a comment, so the five drafted answers stand; phase 1 merged as #621, 0eaa8993, on 2026-12-28 without a comment, so its four choices stand, its drill #620 closed without a merge; phase 2 is being built)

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

- [x] **1.1 RED and GREEN, one slice per behaviour:** a secret a workflow names and the policy file does not declare; one declared and not named; an environment named and not declared; one declared and not named; a job's secret declared at the workflow instead of the job; GitHub's own token never asked for (FR-1)
  - Built 2026-12-28 in fourteen slices, each seen failing first, one commit each on the branch: cases 42 to 54 of `scripts/lint-workflow-policy_test.sh` (100 cases, 87 before) and case 18 of `scripts/lint-policy-schema_test.sh` (103 cases)
  - The six behaviours listed above are cases 42 to 46 and 48. Seven more were found on the way, each a way past the rule that the six left open (the deviations log): an entry's list held in both directions (47), a secret's name without regard to case (48), the other forms a read is written in (49), a read outside the jobs (50), a read that names no secret (51), a `}}` inside a quoted text (52), an environment that is no plain name (53); and the lint's closing line (54)
- [x] **1.2** The schema's three keys with their cases; the five declaration lines of this tree; the lint against this repository
  - `catalogue-policy.schema.yaml`: `workflow.secrets`, `job.environment`, `job.secrets`, all optional; a secret's name in capitals, digits and underscores
  - `catalogue-policy.yaml`: `build.yml` `secrets: [DHI_USERNAME, DHI_TOKEN]`; `renovate.yml` `secrets: [DHI_USERNAME, DHI_TOKEN, RENOVATE_TOKEN]`; `rescan.yml` job `page` `environment: github-pages`; job `status-data` `environment: status-data` and `secrets: [STATUS_DATA_DEPLOY_KEY]`
  - `scripts/lint-workflow-policy.sh .` ends with 0 on this tree after each slice
- [x] **1.3** The drill: a draft pull request that names a secret no file declares, red naming the workflow and the secret, green after the restore; closed without a merge with a comment, its branch kept (FR-6)
  - #620, branch `preflight-declared-drill`, 2026-12-28. Commit 1de63d9a added `DRILL_NEW: ${{ secrets.DRILL_NEW }}` to `renovate.yml`: validate run 52308919680 red at the one step "workflow settings vs policy file (Req 7.10)", 137 of 138 steps green, the line naming `renovate.yml`, job `renovate` and `DRILL_NEW`. Commit 877a7e91 took the line out: run 52311688134 green, 138 of 138
  - No environment was named, so GitHub created nothing; `renovate.yml` runs from the default branch only, so no run read the made-up secret
- [x] **1.4** The manual's row for the lint and its failure lines; the design's as-built line; one LOG entry
  - `docs/user-manual.md`: the script table's row, two troubleshooting rows (secrets, environments) with one example each run on a scratch copy, the corrected quote in the runner row, a pointer above the secrets table of "Operator setup"
  - `design.md`: the as-built sentences in the policy-file paragraph and one error-handling row; `catalogue-policy.yaml`: the comment above `workflows:`
- [x] **1.5** The pull request; the owner merges (checkpoint): #621, merged on 2026-12-28 as 0eaa8993 without a comment, so the four choices put to the owner in its text stand

## Phase 2: the command (task 32.3, one pull request)

Dependency: phase 1 merged.

### Tasks

- [~] **2.1 RED and GREEN, one slice per line it prints:** a declared secret, an environment and its rules, a secret of an environment, the deploy keys, private vulnerability reporting, the rulesets through `scripts/check-governance.sh`, public, issues, the page's source, Dependabot alerts (FR-2, FR-3)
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
| 2026-12-28 | 1.1 | Fourteen slices, where the plan listed six behaviours | Each further one closes a way past the rule that the six left open, found while building or by the agent that made a case pass: `secrets['NAME']`, `SECRETS.NAME` and an `if:` value were reads the lint did not see; so was a read in a top-level `env:` block; `toJSON(secrets)`, a computed index and `secrets: inherit` take secrets no list can hold; `${{ format('{{0}} is {0}', secrets.NAME) }}` hid a read behind the `}}` inside its text (the runner ends an expression only at a `}}` outside a quoted text, read in `actions/runner`, `TemplateReader.cs`); an environment given by an expression passed where the declaration repeated the expression | Each built test-first as a slice of its own, cases 47 to 53; the closing line as case 54. Each of the new refusals was run on a scratch tree first and passed the committed lint there |
| 2026-12-28 | 1.1 | A job with an `environment:` key declares every secret it names at its own entry, stricter than GitHub, where such a job reads the repository's secrets too | The spec's acceptance case "a job's secret declared at the workflow instead of the job" needs one place per secret to be checkable, and the file then says for each secret where a copy sets it. The price: a copy whose environment job needs a secret of the repository puts that secret into the environment too | Built as drafted (case 46); put to the owner in the pull request with its other choice |
| 2026-12-28 | 1.1 | A text between single quotes inside an expression is no read, for the word `secrets` and for a name alike; an environment's name is compared as written | The first follows GitHub, which reads such a text as a text: without it `contains(x, 'secrets')` could be written in no workflow. The second is the strict side: GitHub compares an environment's name without regard to case | Both in the manual's rows and the design's as-built sentences |
| 2026-12-26 | 0.1 | "Each substrate" of that item is left out | RFC 0002, which names the substrates, is undecided | Out of scope in the spec |
