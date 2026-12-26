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
