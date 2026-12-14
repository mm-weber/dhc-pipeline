# Implementation plan: The status says which findings it held from an earlier day

**Track ID:** held-rows_20261211
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-11
**Status:** [ ] phase 0 in review

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (6.63 and 6.64), the record of the event of 2026-12-11 and the track; the owner confirms by merging, and answers the open question by review or leaves it as drafted. Phase 1 is one pull request built by TDD: the mark in the status data, then its words in the issue and on the page, the card's count, the documents and the record. This pull request also carries the closing ticks of track product-record_20261211.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing test, runs it and reports the failure reason, and then a GREEN agent, which makes that test pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites itself and commits, signed: two commits per slice.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `held-rows`, from main afbfec0 and brought to main add4b12 before its first commit.

### Tasks

- [x] **0.1 The amendment** (Req 6.63, 6.64): requirements.md's two criteria and the amendment note; design.md's passage on the re-attestation record and two error-handling rows; tasks.md's group 24 with its coverage and its note
- [x] **0.2 The record of the event** (Req 7.11): the LOG entry of 2026-12-11; ledger row 6.63 exercised by it, the mark named as not built yet
- [x] **0.3 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.4 The closing ticks of track product-record_20261211**: its plan, its metadata, the registry and the index, after #516 merged on 2026-12-11 as afbfec0
- [ ] **0.5 The pull request**: title `conductor: track held-rows_20261211, the status says which findings it held from an earlier day (Req 6.63, 6.64; task 24.1)`, a TL;DR, the open question with its options, costs and recommendation; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-14) The seven FR statements and the two amended criteria pass the EARS validator in their acceptance-criteria shape; `scripts/lint-live-evidence.sh .` and `scripts/lint-log-anchors.sh all .` green; the link check green; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the mark, its words, the documents, the record (one pull request)

Dependency: phase 0 merged, and the owner's answer to the open question, or none, which means as drafted. Worktree from the new main.

### Tasks (slices 1.1 to 1.9: RED agent, GREEN agent, orchestrator commits)

Tests in `triage/rescan/status_test.go` and `page_test.go`. The fixture is the event: grafana's fifteen rows of the status of 2026-12-10T23:21:58Z, and the next morning's 13.1.11 digest not re-attested, its reports carrying three of them.

- [ ] **1.1 RED and GREEN: a finding only an untrusted digest carries** (FR-1): CVE-2026-137181 carries `held_since: 2026-12-10` and `held_reason: not re-attested today`
- [ ] **1.2 RED and GREEN: a finding absent that day** (FR-1): CVE-2026-111943 carries the same two keys
- [ ] **1.3 RED and GREEN: held again** (FR-1): the status of 08:44 read back from its issue body as the previous one, as the second attempt read it; both rows still say 2026-12-10
- [ ] **1.4 RED and GREEN: the other reasons** (FR-1): a digest not scanned completely; one of each kind in one repository, both reasons in order; a repository the enumeration lists no supported digest for
- [ ] **1.5 The rows that carry no mark** (FR-1, FR-5): a row computed from a trusted digest the day after, the twelve turned fixed, a row last published as fixed, a removed repository's row, a row new on an untrusted digest; and a row held on a month's first run keeps its day. A guard that passes at once is proved by a mutation, named in the commit
- [ ] **1.6 RED and GREEN: the issue's words** (FR-2, FR-3): the status cell of a held row, and of a row marked `not re-attested today` that is not held
- [ ] **1.7 RED and GREEN: the page's words** (FR-2, FR-3): the same two cells
- [ ] **1.8 RED and GREEN: the card's count** (FR-4, if the owner keeps it): "held 15, since 2026-12-10"; a card with none held reads as before
- [ ] **1.9 The event replayed** (FR-5): the fixture through `rescan-status`, issue and page rendered; every number and every row but the mark equal to what main's tool renders from the same input
- [ ] **1.10 The documents** (FR-7): the manual's paragraphs on a failed and on a skipped digest, one troubleshooting row; `docs/lanes.md`'s box on Req 6.63; design.md's "from task 24.2" made present
- [ ] **1.11 The record** (FR-6): ledger rows 6.63 and 6.64, the mark awaiting a day a digest is held; one LOG entry; `tasks.md` 24.1 and 24.2 ticked
- [ ] **1.12 The pull request**: title `feat: a held finding says since when and why (Req 6.63, 6.64; task 24.2)`, a TL;DR, grafana's card and one row before and after from 1.9's render; its mergeable state read after the checks; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] `go vet ./...` and `go test ./...` in `triage/rescan` green, and every script suite
- [ ] `yamllint .`; `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .`; the link check; green
- [ ] The pull request's validate run green on its last commit
- [ ] The first rescan on main after the merge read: the status published, no row marked held on a day every digest is re-attested

## Final verification

- [ ] FR-1 to FR-7 each have their evidence in a suite, the ledger, the LOG or this plan
- [ ] Two pull requests merged by squash
- [ ] The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made in the next track's phase 0 pull request

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
