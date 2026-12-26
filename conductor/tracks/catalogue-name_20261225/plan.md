# Implementation plan: A copy under its own name, renamed by one command

**Track ID:** catalogue-name_20261225
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-25
**Status:** [~] in progress (phase 0 merged as #603, 6a1e17e3; phase 1 merged as #605, c45ec15e, its drill #606 closed; phase 2 being built)

## Overview

Three phases, three pull requests, and two drill pull requests that are never merged. Phase 0 is this pull request: the track, Req 7.18 to 7.20 and task group 29; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phases 1 and 2 are built test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the suite and commits.

## Phase 0: the track and the criteria (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 7.18, 7.19 and 7.20 with their note; the design's policy-file paragraph and two error-handling rows; task group 29 with its coverage; ledger rows 7.18 to 7.20, each `awaiting:`; RFC 0003's open question 4 marked as drafted
- [x] **0.3** The pull request; the owner merges (checkpoint): #603, merged 2026-12-25 as 6a1e17e3 with no review comment, so the three drafted answers stand

## Phase 1: the places nothing held (task 29.2, one pull request)

Dependency: phase 0 merged. Written for the drafted answers.

### Tasks

- [x] **1.1 RED and GREEN, one slice per place:** a role's identity, the builder identity, the control, a definition's `home-url`, its `bug-report-url`, its `org.opencontainers.image.source` (FR-1). Each pair is the failing case and the change that passes it: a tree that agrees 2cd5f6d1 and 58215b6c; a role's identity 4623f0bd and 9026919b; the builder identity 284485e5 and 151d4bb2; the control 440d999e and 736c2ad7; `home-url` bac63281 and cc3c6535; `bug-report-url` 90101bbe and e20cb10f; the source annotation 5685fdd4 and 90fe3257
- [x] **1.2 RED and GREEN:** the third exit, could not judge: a policy file without its source repository or its namespace (FR-1): 79577735 and 33ad2ce7; a file that is not there or does not parse 4674173a and dc3530d9; and one case the plan did not name, a place that is written and holds no text, 30a49b50 and 24697a7e (deviations log)
- [x] **1.3** Two validate steps, the lint and its suite; the lint against this repository: 90a93e0a; `scripts/lint-catalogue-name.sh` exit 0 on this tree, 4 places of the policy file and 21 of 7 definitions read
- [x] **1.4** The drill: a draft pull request that spoils one identity line, red naming the file and the line, green after the restore; closed without a merge with a comment, its branch kept (FR-6): #606. ec040c66 put the re-attester's identity on `mm-weber/dhc-pipeline-copy`: validate run 51932885356 red at the new step alone of 135, naming `catalogue-policy.yaml` line 248. 557d1dd5 restored it: run 51934510670, 135 steps green. The branch `catalogue-name-drill` stays
- [x] **1.5** Ledger row 7.18, one LOG entry, the manual's rows for the lint's failure lines, the design's as-built line: the manual, the conventions and the design in ed608d01; the ledger row and the LOG entry of 2026-12-26 with the commit that ticks this box
- [x] **1.6** The pull request; the owner merges (checkpoint): #605, merged on 2026-12-26 as c45ec15e without a comment

### Verification (orchestrator)

- [x] The lint's suite green; the lint green on the tree; `scripts/lint-live-evidence.sh` green: 21 cases ok; exit 0 on the tree; 196 criteria, 180 exercised, 1 defect, 15 unexercised
- [x] `scripts/lint-log-anchors.sh all .`, `scripts/lint-conventions.sh`, `scripts/lint-time.sh` and `scripts/render-verification.sh --check` green (76 rules in the conventions, one more)
- [x] Validate green on the pull request: run 51932648233 on ed608d01 and run 51936579026 on 7c3ef0c6, the commit that holds the record, each 135 steps green

## Phase 2: the rename command and its rehearsal (task 29.3, one pull request)

Dependency: phase 1 merged.

### Tasks

- [ ] **2.1** The list of records and fixtures: every tracked file that names `mm-weber` sorted, each entry with its reason (FR-3)
- [~] **2.2 RED and GREEN, one slice per spelling:** the namespace plain, without its host, inside a regular expression, percent-encoded; the repository in an address, in a Go module path and bare (FR-2)
- [ ] **2.3 RED and GREEN:** what is left as written: a listed file, a longer name, an upstream source, the address of a past event, `CODEOWNERS` (FR-2, FR-3)
- [ ] **2.4 RED and GREEN:** a former name left behind is named by file and line and the run fails; a second run changes nothing; a malformed new name is refused before anything is written (FR-2, FR-4)
- [ ] **2.5** The rehearsal on a copy of the tree: every suite and lint that runs without the network on the renamed tree; each row of the spec's table "What holds each place today" measured by spoiling the one place (FR-5)
- [ ] **2.6** The drill: a draft pull request whose tree the command renamed, each validate step read, closed without a merge with a comment, its branch kept (FR-5)
- [ ] **2.7** Ledger rows 7.19 and 7.20, one LOG entry, the manual's section for a copy and its failure rows, register rows M21 and M22, the track's closing ticks (FR-6)
- [ ] **2.8** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] The command's suite green; this repository's tree unchanged by the suite
- [ ] The document lints of phase 1 green
- [ ] Validate green on the pull request

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-25 | 0.1 | The track holds step 5 of RFC 0003's proposal alone, where the question the owner answered named steps 5 to 7 | The RFC asks for one track per step ("Each step is one track and can stop after itself"), as task group 21 did for steps 1 to 4. The seed file needs the owner's answer on three release positions, and the preflight a list of secrets and settings; neither blocks a copy as the name does | Task group 29 says so; steps 6 and 7 follow as tracks of their own |
| 2026-12-26 | 1.1 | The lint is `scripts/lint-catalogue-name.sh`, where the spec gave `scripts/lint-own-name.sh` as a working name | "Own" says whose name only to a reader who already knows; the policy file is `catalogue-policy.yaml` and the name it declares is the catalogue's | The spec's scope names the final file |
| 2026-12-26 | 1.2 | One case more than planned: a place whose key is written and whose value is no text (a list, a map, no value) is a fault of that place, exit 1, by file and line | Without it such a value ended in a Python trace, and passing it over would let the tree pass with a place unjudged. Example: `identity: [https://github.com/acme/catalogue/...]` is named at its line with the words `is no text`. A key that is not written stays not judged | Case 10 of the suite; the manual's failure row names it |
| 2026-12-26 | 1.4 | The drill commit also rendered the verification files again | A changed identity without its renderings turns the renderings' drift check red too, which a rename by hand clears by rendering. Rendered, the new step is the only red one of 135, which shows that nothing else read the line | #606, validate run 51932885356 |
| 2026-12-26 | 2.1 | The list names 13 paths, two of them fixtures (`scripts/*_test.sh`, `scripts/testdata/`) and two added after the drill (`triage/vex/`, `triage/revocations.yaml`, the row for 2.6); the Go tests, their test data, the Renovate fixtures and the Kyverno fixture are written | Measured on two renamed copies of the tree. With the shell suites written two of them fail: `scripts/lint-vex-product_test.sh` holds the namespace on purpose in spellings a check must refuse, and `scripts/provenance-real_test.sh` verifies recorded statements signed for the name they hold. The Go tests import the module path, so they must follow | `records-and-fixtures.yaml`; its header says what is written and why |
| 2026-12-26 | 2.2 | One spelling more than planned: the address of the repository's pages, `<owner>.github.io/<repository>` | Found in measuring: `README.md:35`, `SECURITY.md:311` and `docs/user-manual.md:2625` hold it, and a copy's status page lives under its own address | Case 6 of the suite |
| 2026-12-26 | 2.3 | The code owners file is never written and has a line of its own in the output, where the plan had "`CODEOWNERS` keeps its handles" | A team's handle has the shape of a repository: `/docs/ @acme/catalogue` was written as `@globex/images` | Case 15 |
| 2026-12-26 | 2.4 | A root with an uncommitted change in a tracked file is refused, and the policy file and the list must be tracked files | The GREEN agent's finding at the first slice: the command rewrites the file it reads the former names from, so a run that stopped halfway could not be finished. From a clean tree `git restore .` takes any run back whole (the model: `cargo fix` refuses a dirty work tree) | Case 11 |
| 2026-12-26 | 2.4 | More refusals than the plan named: another registry host, a namespace path of one part, a capital letter or a dot in it, a tag or a digest, one declared text against two new ones | Each wrote a tree a registry or a later run could not read. Example: `ghcr.io/globex/hardened:1.0` turned an image line into `ghcr.io/globex/hardened:1.0/alpha` with exit 0 | Case 12 |
| 2026-12-26 | 2.4 | A name that stays is no former name, and on a root whose namespace lies under its repository's name each place keeps its own name | Without it a run that changed the namespace alone failed on `Acme/Catalogue`, a spelling of the repository that stays. And GitHub's usual namespace shape is `ghcr.io/<owner>/<repository>/...`: there the repository alone renamed wrote `registry: ghcr.io/globex/store/images` into the staying namespace | Cases 13 and 14 |
| 2026-12-26 | 2.4 | What the command wrote stays after a refusal for a name left behind, the policy file included; no second run completes it | The spec's FR-4 asks that what was written stays. A second run could not find the line again, because the policy file declares the new names by then; the first run's lines are the record, and the line is written by hand | Case 10; the manual's failure row |
| 2026-12-26 | 2.5 | Four test files of the rescan tool changed: fixtures with a namespace of their own (`ghcr.io/fixtures/dhc`) and a tracker of their own (`example/tracker`) | On a renamed copy the formatter named `page_test.go` and four tests of the root package failed (five with a shorter name): their counts of names and bytes were worked out by hand for a namespace of 20 characters. Example: `report_test.go:649: 1500 images: row has 1164 names, want 1290` | No assertion changed; the tests pass on the tree as it is and on copies renamed to a longer and a shorter name |
| 2026-12-26 | 2.6 | The drill sent the command back for one more slice and two more list entries, and gets a second push | Its first push (eb3199b5, the command at 9b0f9d9d) showed three records of what was published under the former name written to the new one: the 12 statements under `triage/vex/` (`lint-vex-append: the claim CVE-2026-42151 about pkg:oci/grafana?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana is changed`), the one entry of `triage/revocations.yaml`, and the one entry of the policy file's removed list (`lint-removed: the base's entry for image/drill-app/ and ghcr.io/mm-weber/dhc/drill-app is gone from the removed list`) | d58f9c79 puts the first two on the list; case 16 (8b70ffdc, 0e8a96d5) has the command leave the `repository` of each entry under `removed`; the manual's section for a copy says what stays a person's |
