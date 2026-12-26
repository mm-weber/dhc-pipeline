# Implementation plan: The notice names each advisory, the cve issue names the release

**Track ID:** notice-and-release-names_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-26
**Status:** [~] phase 0 written; nothing is built

## Overview

Four phases: the track and the criteria; addition 1; addition 2; the live reading of addition 2. One pull request for each of the first three. Phases 1 and 2 share no code and can swap places. The code is built test first: a RED agent writes one failing test, a fresh GREEN agent the smallest change, the orchestrator reviews, runs the checks and commits each slice (conductor/workflow.md). A slice marked **guard** can pass at once; its RED is then a mutation that is seen failing and taken back.

## Phase 0: the track and the criteria (task 30.1, one pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 6.77 added, 6.75 and one phrase of 6.56 reworded, with their note; the design's passage and two error-handling rows; ledger rows 6.75 and 6.77; task group 30 and its coverage
- [ ] **0.3** The pull request (#607); the owner merges and answers the two open questions, or leaves the drafts (checkpoint)

## Phase 1: the notice (task 30.2, one pull request)

Dependency: phase 0 merged. Written for draft A of open question 2.

Files: `scripts/go-function-notice.sh` and `scripts/go-function-notice_test.sh` (new), `scripts/go-function-published.sh`, `.github/workflows/build.yml`, `.github/workflows/validate.yml`.

- [ ] **1.1 RED and GREEN: every row named** (FR-1). Input: a report with one binary and three rows, `GO-2026-9901` (alias `CVE-2026-999674`, listed functions present), `GO-2026-9902` (aliases `CVE-2026-999675, GHSA-xxxx-xxxx-xxxx`, no listed package present) and `x_DHC-2026-137181` (no alias, listed functions present). Assert the whole line: today's text up to `0 not measured`, then `; x_DHC-2026-137181: listed functions present; GO-2026-9902 (CVE-2026-999675, GHSA-xxxx-xxxx-xxxx): no listed package present; GO-2026-9901 (CVE-2026-999674): listed functions present`
- [ ] **1.2 RED and GREEN, or guard: the reason stays in the report** (FR-1). A row `not measured: the part for a; b names 3 not measured`: the notice reads `<id>: not measured`
- [ ] **1.3 RED and GREEN: what does not fit is counted** (FR-2). 100 rows; then the last row count that fits whole and one more
- [ ] **1.4 Guard: a refused binary and two binaries** (FR-1). The first counts one and names none; two binaries give two lines
- [ ] **1.5** `go-function-published.sh` calls the script; its suite expects the names. `build.yml` calls it and its copy goes; the suite gets its step in `validate.yml`
- [ ] **1.6** The texts: the manual (the notice's form, the script's row), `triage/README.md`, the design's passage as built, one LOG entry
- [ ] **1.7** The drill on the same pull request: one made-up execute-path statement naming grafana's current tag, the notices read through `GET /check-runs/<job>/annotations`, the statement taken out before the merge; ledger row 6.77
- [ ] **1.8** The exact line and the test's fixture sent to the session of supply-chain-agent, as it asked
- [ ] **1.9** The pull request; the owner merges (checkpoint)

## Phase 2: the release in the issue's row (task 30.3, one pull request)

Dependency: phase 0 merged with draft A of open question 1. Dropped with B.

Files: `triage/rescan/report.go`, `triage/rescan/cmd/rescan-report/main.go`, their tests, `.github/workflows/rescan.yml`.

- [ ] **2.1 RED and GREEN: the full release tag** (FR-3). `BuildIssues` given the tags of each platform manifest: grafana's three tags on two manifests give one entry with `13.1.11-alpine3.23`
- [ ] **2.2 RED and GREEN, one slice each** (FR-3): two definitions in one repository; a floating tag alone; a full tag no longer listed on a digest that is still supported
- [ ] **2.3 Guard: the title and `Issue.Images`** (FR-3). `TestBuildIssues_TheTitleNamesEachRepositoryOnce` stays green with tags given
- [ ] **2.4 RED and GREEN: `--enumeration`** (FR-3). The command reads `enumeration.tsv`; a missing, empty or malformed file ends it by name with no issue printed; the workflow's filing call hands it over
- [ ] **2.5** The limits measured again (FR-4): the tests of #602 with tagged entries. Expected from the prototype, for a tag of 18 characters: 928 entries fit whole; 1,000 give `73 of 1000`
- [ ] **2.6 Guard: read back alike** (FR-4). One issue in three spellings, digest, bare name and tag, graded the same
- [ ] **2.7** The texts: the manual's "The affected images", `triage/README.md`, `docs/lanes.md`, the design's passage as built, one LOG entry
- [ ] **2.8** The pull request; the owner merges (checkpoint)

## Phase 3: addition 2 seen live (task 30.4)

- [ ] **3.1** The first cve issue a scheduled rescan files after phase 2: its row names repository and full release tag; ledger row 6.75; one LOG entry
- [ ] **3.2** The track closed in `conductor/tracks.md` and `conductor/index.md`

## Verification (orchestrator, before each pull request)

- [ ] Phase 1: `scripts/go-function-notice_test.sh`, `go-function-published_test.sh`, `go-function-report_test.sh`, `lint-validate-steps.sh`, `lint-workflow-policy.sh`
- [ ] Phase 2: in `triage/rescan` `go test ./...`, `go vet ./...`, `gofmt -l .` empty; `scripts/lint-rescan-reads.sh` and its suite; `scripts/lint-rescan-steps.sh`
- [ ] Both: `lint-live-evidence.sh`, `lint-log-anchors.sh all .`, `lint-conventions.sh`, `lint-time.sh`; validate green

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-26 | 0.2 | The notice lists the report's rows in reverse, where the request's example shows no order | A cut would otherwise leave out the newest ids, the likeliest to be looked up | The reader looks up by id and accepts any fixed order (its session's answer of 2026-12-26) |
| 2026-12-26 | 0.2 | Req 6.75 says "for such a digest that carries none" where the request says "where such a digest carries none" | The format check reads "where" as a misspelt keyword | The meaning is the same |
