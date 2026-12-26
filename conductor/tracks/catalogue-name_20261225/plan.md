# Implementation plan: A copy under its own name, renamed by one command

**Track ID:** catalogue-name_20261225
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-25
**Status:** [~] in progress (phase 0 merged as #603, 6a1e17e3; phase 1 in its pull request)

## Overview

Three phases, three pull requests, and two drill pull requests that are never merged. Phase 0 is this pull request: the track, Req 7.18 to 7.20 and task group 29; the owner confirms by merging and answers the open questions by review, or leaves them as drafted. Phases 1 and 2 are built test first: the orchestrator dispatches a RED agent for one failing case and a GREEN agent for the smallest change, reviews, runs the suite and commits.

## Phase 0: the track and the criteria (this pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 7.18, 7.19 and 7.20 with their note; the design's policy-file paragraph and two error-handling rows; task group 29 with its coverage; ledger rows 7.18 to 7.20, each `awaiting:`; RFC 0003's open question 4 marked as drafted
- [x] **0.3** The pull request; the owner merges (checkpoint): #603, merged 2026-12-25 as 6a1e17e3 with no review comment, so the three drafted answers stand

## Phase 1: the places nothing held (task 29.2, one pull request)

Dependency: phase 0 merged. Written for the drafted answers.

### Tasks

- [~] **1.1 RED and GREEN, one slice per place:** a role's identity, the builder identity, the control, a definition's `home-url`, its `bug-report-url`, its `org.opencontainers.image.source` (FR-1)
- [ ] **1.2 RED and GREEN:** the third exit, could not judge: a policy file without its source repository or its namespace (FR-1)
- [ ] **1.3** Two validate steps, the lint and its suite; the lint against this repository
- [ ] **1.4** The drill: a draft pull request that spoils one identity line, red naming the file and the line, green after the restore; closed without a merge with a comment, its branch kept (FR-6)
- [ ] **1.5** Ledger row 7.18, one LOG entry, the manual's rows for the lint's failure lines, the design's as-built line
- [ ] **1.6** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] The lint's suite green; the lint green on the tree; `scripts/lint-live-evidence.sh` green
- [ ] `scripts/lint-log-anchors.sh all .`, `scripts/lint-conventions.sh`, `scripts/lint-time.sh` and `scripts/render-verification.sh --check` green
- [ ] Validate green on the pull request

## Phase 2: the rename command and its rehearsal (task 29.3, one pull request)

Dependency: phase 1 merged.

### Tasks

- [ ] **2.1** The list of records and fixtures: every tracked file that names `mm-weber` sorted, each entry with its reason (FR-3)
- [ ] **2.2 RED and GREEN, one slice per spelling:** the namespace plain, without its host, inside a regular expression, percent-encoded; the repository in an address, in a Go module path and bare (FR-2)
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
