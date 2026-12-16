# Implementation plan: The status says which findings it held from an earlier day

**Track ID:** held-rows_20261211
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-11
**Status:** [x] complete: phase 0 merged 2026-12-14 (#522, 2d61c98), phase 1 merged 2026-12-15 (#526, 80b322e); the first rescan on main after it read on 2026-12-16

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (6.63 and 6.64), the record of the event of 2026-12-11 and the track; the owner confirms by merging; the open question was answered on 2026-12-14, the card says it. Phase 1 is one pull request built by TDD: the mark in the status data, then its words in the issue and on the page, the card's count, the documents and the record. This pull request also carries the closing ticks of track product-record_20261211.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing test, runs it and reports the failure reason, and then a GREEN agent, which makes that test pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites itself and commits, signed: two commits per slice.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `held-rows`, from main afbfec0 and brought to main add4b12 before its first commit.

### Tasks

- [x] **0.1 The amendment** (Req 6.63, 6.64): requirements.md's two criteria and the amendment note; design.md's passage on the re-attestation record and two error-handling rows; tasks.md's group 24 with its coverage and its note
- [x] **0.2 The record of the event** (Req 7.11): the LOG entry of 2026-12-11; ledger row 6.63 exercised by it, the mark named as not built yet
- [x] **0.3 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.4 The closing ticks of track product-record_20261211**: its plan, its metadata, the registry and the index, after #516 merged on 2026-12-11 as afbfec0
- [x] **0.5 The pull request**: title `conductor: track held-rows_20261211, the status says which findings it held from an earlier day (Req 6.63, 6.64; task 24.1)`, a TL;DR, the open question with the owner's answer; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-14) The seven FR statements and the two amended criteria pass the EARS validator in their acceptance-criteria shape; `scripts/lint-live-evidence.sh .` and `scripts/lint-log-anchors.sh all .` green; the link check green; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the mark, its words, the documents, the record (one pull request)

Dependency: phase 0 merged. Worktree from the new main.

### Tasks (slices 1.1 to 1.9: RED agent, GREEN agent, orchestrator commits)

Tests in `triage/rescan/status_test.go` and `page_test.go`. The fixture is the event: grafana's fifteen rows of the status of 2026-12-10T23:21:58Z, and the next morning's 13.1.11 digest not re-attested, its reports carrying three of them.

- [x] **1.1 RED and GREEN: a finding only an untrusted digest carries** (FR-1): CVE-2026-137181 carries `held_since: 2026-12-10` and `held_reason: not re-attested today`
- [x] **1.2 RED and GREEN: a finding absent that day** (FR-1): CVE-2026-111943 carries the same two keys
- [x] **1.3 RED and GREEN: held again** (FR-1): the status of 08:44 read back from its issue body as the previous one, as the second attempt read it; both rows still say 2026-12-10
- [x] **1.4 RED and GREEN: the other reasons** (FR-1): a digest not scanned completely; one of each kind in one repository, both reasons in order; a repository the enumeration lists no supported digest for
- [x] **1.5 The rows that carry no mark** (FR-1, FR-5): a row computed from a trusted digest the day after, the twelve turned fixed, a row last published as fixed, a removed repository's row, a row new on an untrusted digest; and a row held on a month's first run keeps its day. A guard that passes at once is proved by a mutation, named in the commit
- [x] **1.6 RED and GREEN: the issue's words** (FR-2, FR-3): the status cell of a held row, and of a row marked `not re-attested today` that is not held
- [x] **1.7 RED and GREEN: the page's words** (FR-2, FR-3): the same two cells
- [x] **1.8 RED and GREEN: the card's count** (FR-4): "held 15, since 2026-12-10"; a card with none held reads as before
- [x] **1.9 The event replayed** (FR-5): the fixture through `rescan-status`, issue and page rendered; every number and every row but the mark equal to what main's tool renders from the same input
- [x] **1.10 The documents** (FR-7): the manual's paragraphs on a failed and on a skipped digest, one troubleshooting row; `docs/lanes.md`'s box on Req 6.63; design.md's "from task 24.2" made present
- [x] **1.11 The record** (FR-6): ledger rows 6.63 and 6.64, the mark awaiting a day a digest is held; one LOG entry; `tasks.md` 24.1 and 24.2 ticked
- [x] **1.12 The pull request**: title `feat: a held finding says since when and why (Req 6.63, 6.64; task 24.2)`, a TL;DR, grafana's card and one row before and after from 1.9's render; its mergeable state read after the checks; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-14) `go vet ./...` and `go test ./...` in `triage/rescan` green; every script suite runs in validate
- [x] (2026-12-14) `yamllint .`; `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .`; the link check; green
- [x] (2026-12-15) The pull request's validate run green on its last commit, 3422cc1, every check green
- [x] The first rescan on main after the merge read: the status published, no row marked held on a day every digest is re-attested (2026-12-16: scheduled run 49701578081 on main 8eaa1dd, its step "attest today's reports, re-attest OpenVEX on change (Req 6.42, 6.43)" green; issue #479's body, generated 2026-12-16T02:56:36Z, holds no `held_since`, no `held_reason` and no "not re-attested today")

## Final verification

- [x] FR-1 to FR-7 each have their evidence in a suite, the ledger, the LOG or this plan (tasks 1.1 to 1.11 above; ledger row 6.64's mark still awaits a day a digest is held, as task 1.11 recorded)
- [x] Two pull requests merged by squash (#522 as 2d61c98, #526 as 80b322e)
- [x] The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made once the first rescan after #526 is read: not in track smoke-proof_20261215's phase 0 pull request (#529), which was opened before #526 merged and before that rescan could run, but in its next one

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-14 | 1.5 | Three guards more than planned, each half of the reason's condition | The GREEN of 1.4 measured that either half could go with the suite green: a report missing without a word of the record, and a skip word alone | A failed digest with a report missing is the third; a skip word with every report there cannot come from a real run (`scripts/reattest.sh` skips for a missing report only) |
| 2026-12-14 | 1.6 | A held row whose day is not known says `held, <reason>` | FR-1 is silent on a previous status whose `generated_at` does not parse | A case of the issue's test; the card counts such a row and names the earliest known day, or none |
| 2026-12-14 | 1.6 | A held row shows its reason and never the mark `not re-attested today` beside it | A row new on a failed digest one day and held the next carries both; the mark is the earlier day's | FR-3 says it; one case holds it where the two texts differ |
| 2026-12-14 | 1.7 | One sentence of the page's introduction explains "Held since" | The paragraph explains every other date of the table | It stands on the page every day; the replay of 1.9 expects it |
