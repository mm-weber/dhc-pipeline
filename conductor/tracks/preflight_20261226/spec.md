# Track specification: What a copy needs outside its files, declared and checked before its first run

## Overview

**Track ID:** preflight_20261226
**Type:** feature
**Priority:** medium (no clock; task 12.1, the successor's cut, sets these things up once)
**Created:** 2026-12-26
**Author:** the owner, drafted by the agent
**Spec source:** the owner's go of 2026-12-25 for steps 5 to 7 of RFC 0003's proposal (asked "Shall I start the track for the name `mm-weber` (steps 5 to 7 of RFC 0003), with the requirement as its first pull request?", the owner answered "Yes") and "610 merged, continue" of 2026-12-26; `docs/decisions/rfc-0003-configuration.md`, "What should be settable and is not", item 8, and step 7 of its proposal ("A preflight for the secrets and the settings GitHub keeps"); `.specs/dhc-catalogue-mvp/tasks.md` task 12.1 and task group 32

### Description

**The question.** A copy of this repository needs things that GitHub keeps and no file holds: secrets and settings. Where does a copy read that list, and what tells it that one is missing before a run fails on it?

**What a copy needs, counted on main 57512cf8.**

| Kind | Which | Named where today |
| --- | --- | --- |
| 3 secrets of the repository | `DHI_USERNAME`, `DHI_TOKEN`, `RENOVATE_TOKEN` | `build.yml`, `renovate.yml` (`rescan.yml` names the third in a comment and reads none; corrected 2026-12-28); the manual's table under "Operator setup"; register row M33 |
| 2 environments (GitHub's named place for a job's secrets and rules) | `status-data`, `github-pages` | `rescan.yml:1489` and `:1584`; register rows M36 and M23 |
| 1 secret of an environment | `STATUS_DATA_DEPLOY_KEY` in `status-data` | `rescan.yml:1498`; the manual's table; M36 |
| 1 deploy key (an SSH key that belongs to one repository) | its public half, with write access, and no other | M36 |
| 3 rulesets | `main_sec`, `status-data`, `status-data-writer` | `.github/rulesets/`; M15; Req 9.8 |
| 5 switches in GitHub's settings | private vulnerability reporting on; the repository public; issues on; the page's source "GitHub Actions"; Dependabot alerts on (GitHub's warnings about a vulnerable dependency) | M15, M23, the manual; Req 9.2, 2.21, 3.14 |

**Today, measured on 2026-12-26.**

- **The list is prose in two documents.** The manual's "Operator setup" has a table of four secrets and four bullets; `docs/CONVENTIONS.md` has four register rows (M15, M23, M33, M36). No one place has all of it.
- **Nothing holds that prose to the workflows.** On a scratch copy, `renovate.yml` was given the line `DRILL_NEW: ${{ secrets.DRILL_NEW }}` at line 97. `scripts/lint-workflow-policy.sh` ended with 0 and named nothing.
- **A missing piece shows when the run that needs it fails, one piece per run.** Example: on 2026-11-04 the page was off in GitHub's settings. Rescan run 41748083578 started at 00:36:23Z, its rescan job was green at 00:55:22Z, and its page job failed at 00:55:33Z with `Error: Failed to create deployment (status: 404) ... Ensure GitHub Pages has been enabled` (LOG, 2026-11-01). Nineteen minutes for one missing setting.
- **What GitHub shows to a reader** of `mm-weber/dhc-pipeline`:

| What | Without a token | With the token `gh` uses in this devcontainer | Permission GitHub's answer names |
| --- | --- | --- | --- |
| the repository: public, issues on, a page exists | 200 | 200 | none |
| the environments, their rules and branches | 200 | 200 | none on a public repository |
| private vulnerability reporting | 200 | 200 | none |
| the rulesets | 200 | 200 | none |
| the page's source | 404 | 200 | `pages=read` |
| the names of the repository's secrets | 401 | 403 | `secrets=read` |
| the names of an environment's secrets | not tried | 403 | `environments=read` |
| the deploy keys | 401 | 403 | `administration=read` |
| Dependabot alerts on or off | 401 | 403 | `administration=read` |

- **GitHub never returns a secret's value**, only its name and dates. So no check from outside a run can say that a credential works.

### What changes for whom

- **Whoever sets up a copy:** one command says in one run, before the first push, which of the things above GitHub holds, which are missing and which it could not read.
- **Whoever adds a secret or an environment to a workflow:** validate fails until `catalogue-policy.yaml` declares it.
- **This repository:** five lines more in the policy file (six as first counted; corrected 2026-12-28), one script with its suite, the manual's setup as one list. No workflow gains a step that reads a secret.

### The design, as drafted

1. **The secrets and the environments are declared in `catalogue-policy.yaml`,** in its `workflows` map: a workflow's `secrets`, a job's `environment` and that job's `secrets`. `scripts/lint-workflow-policy.sh` holds them to the workflow files in both directions, as it holds schedules, permissions, inputs and runners (Req 7.10).
2. **One command, `scripts/preflight.sh <owner>/<repository>`,** run by a person on their own machine. It reads from GitHub and changes nothing. One line per thing: `ok`, `missing` or `not read`.
3. **It reads without a token where GitHub answers without one,** as the daily governance check does, and with the person's token for the rest. A refused read is named with the permission GitHub's answer asks for.
4. **Three results:** 0 when everything is there, 1 when something is missing, 2 when nothing is missing and something could not be read.
5. **It does not test that a credential works.** The first run that uses a credential fails by name within its first steps (register row M33).
6. **The settings it checks are fixed in the command,** each tied to the criterion or register row that asks for it. They follow what the policy file already declares (`release.page`, `release.public`) and the committed rulesets.
7. **The manual's "Operator setup" becomes one numbered list** that ends with the command; the register rows point at it.

## Functional requirements (EARS)

### FR-1: Secrets and environments declared (Req 7.7 and 7.10, both amended)

THE Repository SHALL declare in that catalogue policy file each secret, other than GitHub's own token, and each environment that a job of its workflows names, and IF a workflow names one that file does not declare for it, or that file declares one no job of that workflow names, THEN THE CI Pipeline SHALL fail validation naming that workflow and that name.

**Acceptance criteria:**

- [x] Declared on this tree: `build.yml` two secrets, `renovate.yml` three, `rescan.yml` none of the repository (one as first counted; corrected 2026-12-28, the plan's deviations log); `rescan.yml`'s job `status-data` its environment and one secret; its job `page` its environment
- [x] The schema admits the three keys and nothing else new (Req 7.12)
- [x] Seen failing first, each: a secret named and not declared; declared and not named; an environment named and not declared; declared and not named; a job's secret declared at the workflow instead of the job
- [x] `GITHUB_TOKEN` is never asked for

### FR-2: One run that says what is there (Req 7.21, new)

WHEN a maintainer runs this repository's preflight command against a repository THE Repository SHALL report in one run, changing nothing there, one line for each secret and each environment that catalogue policy file declares and one line for each of these settings of that repository: private vulnerability reporting, each committed ruleset, each committed ruleset's bypass list, public visibility while public release is enabled, issues, its catalogue page's source while that file enables its catalogue page, each declared environment's branches, reviewers and wait timer, its deploy keys and its vulnerability alerts, each line saying whether GitHub holds it as this repository asks.

**Acceptance criteria:**

- [x] Each line names the thing, the workflows that need it and what GitHub holds (case 34 holds the whole output)
- [x] The rulesets are compared by `scripts/check-governance.sh`, not by a second comparison: the command runs it once and reads its record (cases 17 to 22, 41, 55, 56)
- [x] Each committed ruleset's bypass list, the list of who may push past that ruleset, has a line of its own. The command reads it itself, with the token, one read for each ruleset: GitHub withholds the list without a token, and `scripts/check-governance.sh` reads without one, so its record cannot hold it (added 2026-12-30 with the owner's yes, after the review of #633; cases 81 to 84)
- [x] Every request is a read; the suite fails on any other method (case 43)

### FR-3: A missing thing fails the run by name (Req 7.22, new)

IF GitHub does not hold one of those as this repository asks THEN THE Repository SHALL fail that run naming it, what GitHub holds instead and where a person sets it.

**Acceptance criteria:**

- [x] One case per kind: a secret, an environment, an environment that serves another branch, a reviewer on an environment, no deploy key, two deploy keys with write access, a ruleset that differs, reporting off, the page off, the page built from a branch, alerts off, issues off, the repository private (cases 2, 4, 6, 8, 14, 15, 20, 18, 29, 30, 33, 27 and 24, in that order)
- [x] Every missing thing of one run is named in that run, not only the first (cases 12 and 37; the drill run of FR-6 names three)
- [x] A bypass list that differs is `missing` with both lists in words, as `committed DeployKey (always), live none`, and the place where a person edits the ruleset (case 82)

### FR-4: A read that was refused is not counted as held (Req 7.23, new)

IF GitHub refuses or fails a read that preflight command needs THEN THE Repository SHALL report each line that read serves as not read, naming that permission GitHub's answer asks for where it names one, SHALL report none of them as held, and SHALL end that run, where criterion 7.22 fails nothing, with a result distinct from success and from that failure.

**Acceptance criteria:**

- [x] A 403 with `X-Accepted-GitHub-Permissions: secrets=read` gives `not read` with `secrets=read` in the line (case 35; live in the run of FR-6)
- [x] Without any token the run still reports what GitHub shows without one (case 36)
- [x] A rate limit is waited out as `scripts/check-governance.sh` does it (cases 39 and 40)
- [x] Missing and not read in one run: the result is the failure of Req 7.22 (case 37; live in the drill run of FR-6)
- [x] A bypass list GitHub withholds, refuses or answers in another shape is `not read` and never `ok`; no read is sent where no one live ruleset is named (cases 83 and 84)

### FR-5: The setup as one list (Req 7.21)

THE Repository SHALL give in its user manual one numbered list of what a person sets in GitHub for a copy, in an order that can be followed, ending with that preflight command and its three results.

**Acceptance criteria:**

- [x] Each of the things in the table above is one item: items 1 to 15, and item 16 the command. As built it has four results, not three: 3 says no verdict (the plan's deviations log)
- [x] Register rows M15, M23, M33 and M36 point at the list; the script table in Part VI has the command's row and its failure lines

### FR-6: Shown live (Req 7.11)

THE Repository SHALL record one pull request that validation refused for an undeclared secret, one run of that preflight command against this repository and one run that names a missing thing, with every line each run printed.

**Acceptance criteria:**

- [x] A draft pull request that names a secret no file declares: validate red naming the workflow and the secret, green after the restore; closed without a merge, its branch kept (#620, runs 52308919680 and 52311688134)
- [x] Against `mm-weber/dhc-pipeline` with the token as it is (open question 4): 2026-12-29T19:10:14Z on commit de37a21b, 11 `ok`, 6 `not read`, result 2
- [x] From a scratch copy whose policy file declares an environment `drill-absent` that GitHub does not hold: result 1, the line names it. Nothing is pushed, so GitHub creates nothing. 2026-12-29T19:10:21Z: three `missing` lines, the environment, its rules and its secret
- [x] Ledger rows 7.21 to 7.23 and one LOG entry (LOG 2026-12-29)
- [x] Repeated on 2026-12-30 on commit ca743149, with the bypass lists: against this repository 14 `ok`, 6 `not read`, result 2; from a scratch root whose `status-data.json` lets a deploy key through, `committed DeployKey (always), live none`, result 1 (LOG 2026-12-30)

## Scope

### In scope

- The `workflows` map of `catalogue-policy.yaml`, its schema, `scripts/lint-workflow-policy.sh` and its suite
- `scripts/preflight.sh`, its suite with GitHub's answers on file, one validate step for the suite
- The manual's "Operator setup" and script table; four register rows; the ledger and the LOG

### Out of scope

- **Setting anything.** The command reads. A person sets, as today
- **Whether a credential works:** the first run says so by name (M33). GitHub shows no secret's value
- **Packages public:** there is no package before the first release; the daily rescan checks it from then on (Req 2.21)
- **Whether GitHub Actions is switched on** for the repository: it needs `administration=read`, and a fork shows it on its Actions page before any run
- **The substrate** (RFC 0002, undecided): "each substrate" in the RFC's wording waits for it
- **This repository's own settings:** none changes

## Dependencies

- None open. Track `seed-positions_20261226` (step 6) touches other lines of the policy file

## Risks

| Risk | What holds it |
| --- | --- |
| The command writes to a repository by mistake | It sends reads alone; the suite's stand-in for GitHub fails on any other method |
| A person reads result 2 as "all there" | The last line counts `ok`, `missing` and `not read`; the manual's list says what 2 means |
| GitHub changes an answer's shape | Each read's answer is on file in the suite; the live run of FR-6 is repeated at the successor's cut |
| The token is shown in output or sent where it does not belong | As built (2026-12-29; `gh` is not used, the plan's deviations log): the command reads it from `GH_TOKEN`, else `GITHUB_TOKEN`, and sends it itself, on the five reads GitHub refuses without one and on no other; it follows no redirect, refuses an address that is neither https nor this machine, hands the scripts it runs no token and prints no header and no token. The suite fails any case whose output holds the token's text, and its cases hold for each read whether the token went along |

## Open questions (the owner's calls)

Each choice is given on one example: today, what you get, what you give up, the other choice.

1. **The form of the check: a command on a person's machine (drafted), a workflow started by hand in the new repository, or the manual's list alone?**
   - **Today:** on 2026-11-04 the missing page setting showed 19 minutes into rescan run 41748083578: `Failed to create deployment (status: 404) ... Ensure GitHub Pages has been enabled`.
   - **What you get with the command:** before the first push, `scripts/preflight.sh <owner>/<copy>` prints in seconds a line like `missing  the page's source: GitHub holds no page, asked is "GitHub Actions" (Settings, Pages; register row M23)`. That line is made up; the command is not built. No run has started and nothing is published.
   - **What you give up:** it cannot say that a token is wrong or expired, since GitHub shows names and never values. For five of the reads the person's token needs read permissions (question 4). One script with its suite to keep; `scripts/check-governance.sh`, its nearest relative, has 214 lines.
   - **The other choice, a workflow:** in that example it could also log in with each credential and say "works". It can run only once the files are on `main`, and that same push starts `build.yml`, so it comes after the first run it was meant to precede. It is one more workflow file with permissions of its own. Not recommended.
   - **The other choice, the list alone:** the manual gets the full list and nothing checks it. In that example the rescan fails after 19 minutes as it did. Cheapest, and not recommended: the register said it already on that day.
2. **Where the list of secrets and environments lives: in the policy file, held by the lint (drafted), or in the manual's table alone?**
   - **Today:** on a scratch copy `renovate.yml` line 97 reads a new secret, `DRILL_NEW`. `scripts/lint-workflow-policy.sh` ends with 0. The manual's table still lists four.
   - **What you get:** validate fails on that pull request and names `renovate.yml` and `DRILL_NEW` until the policy file declares it. The command reads the same map, so its list cannot fall behind the workflows.
   - **What you give up:** five lines more in the policy file (six as first counted). A new secret is one edit more in its pull request. The lint (531 lines, a suite of 87 cases) grows by about five cases.
   - **The other choice, the table alone:** the command would carry the list in its own code, a third place beside the workflows and the manual, and in that example nothing would say that the three differ. Not recommended.
3. **A read GitHub refuses: a result of its own, "not read" (drafted), or counted as missing?**
   - **Today:** with the token `gh` uses here GitHub answers 403 for the names of the secrets and says why: `X-Accepted-GitHub-Permissions: secrets=read`.
   - **What you get:** a line like `not read  secret DHI_TOKEN: the token lacks secrets=read` (made up, not built), and the run ends with 2: neither "all there" nor "something is missing".
   - **What you give up:** a person can take 2 for good enough and push. Three results to explain where two would be simpler.
   - **The other choice, counted as missing:** the run against this repository would end with 1 although nothing is missing, and a person could not tell a weak token from a missing secret. Not recommended.
4. **The live run against this repository: with the token as it is (drafted), or with three read permissions more?**
   - **Today:** of twelve reads tried with that token on 2026-12-26, six were answered and six refused. Four of the refused ones are reads the command needs: the secrets' names (`secrets=read`), the environment's secret (`environments=read`), the deploy keys and the Dependabot alerts (both `administration=read`).
   - **What you get as it is:** no action of yours. The live run shows `ok` for the environments, the reporting, the three rulesets, the page, public and issues, and `not read` for the rest; result 2. The cases with GitHub's answers on file cover `ok` and `missing` for the rest.
   - **What you give up:** no live `ok` for the secrets, the deploy key and the alerts until the successor's cut, where the command meets a new repository.
   - **The other choice:** you add "Secrets: read", "Environments: read" and "Administration: read" to that token, or issue a second one. Then every line is read live here. The price: a token on this machine that can read every setting of the repository, though it can change none through these three. Not recommended before the successor needs it anyway.
5. **Which settings the command checks: the ones named in the table above, fixed in the command (drafted), or a new section of the policy file that lists them?**
   - **Today:** the page is asked for by `release.page: true` and register row M23; reporting by Req 9.2; the rulesets by their committed files.
   - **What you get:** no new section. Each check reads what is declared already: with `release.page: false` in a copy, the line for the page's source is left out.
   - **What you give up:** one more setting to check is a change to the command and a case, not a line in a file.
   - **The other choice, a new section:** `settings:` in the policy file, the RFC's "declared list" to the letter. Its lines would repeat `release.page`, `release.public` and the rulesets directory, so two places would have to be held equal. Not recommended.

## References

- `docs/decisions/rfc-0003-configuration.md`: "What should be settable and is not", item 8; the table row "It cannot live in a file"; step 7 of the proposal
- `.specs/dhc-catalogue-mvp/requirements.md`: Req 7.7, 7.10, 7.11, 7.12, 9.2, 9.3, 9.8, 9.9, 2.21, 3.14, 6.61, 6.71
- `docs/CONVENTIONS.md`: register rows M15, M23, M33, M36
- `docs/user-manual.md`, Part V, "Operator setup"
- `scripts/lint-workflow-policy.sh`, `scripts/check-governance.sh`, `scripts/check-alert-read.sh`
- `triage/LOG.md`, 2026-11-01 (rescan run 41748083578)
