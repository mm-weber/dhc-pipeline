# Implementation plan: The notice names each advisory, the cve issue names the release

**Track ID:** notice-and-release-names_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-26
**Status:** [~] phases 0 to 2 built; phase 3 waits for a new cve issue

## Overview

Four phases: the track and the criteria; addition 1; addition 2; the live reading of addition 2. One pull request for each of the first three. Phases 1 and 2 share no code and can swap places. The code is built test first: a RED agent writes one failing test, a fresh GREEN agent the smallest change, the orchestrator reviews, runs the checks and commits each slice (conductor/workflow.md). A slice marked **guard** can pass at once; its RED is then a mutation that is seen failing and taken back.

## Phase 0: the track and the criteria (task 30.1, one pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 6.77 added, 6.75 and one phrase of 6.56 reworded, with their note; the design's passage and two error-handling rows; ledger rows 6.75 and 6.77; task group 30 and its coverage
- [x] **0.3** The pull request (#607), merged 2026-12-26 without a comment, so both drafts stand (A, A)

## Phase 1: the notice (task 30.2, one pull request)

Dependency: phase 0 merged. Written for draft A of open question 2.

Files: `scripts/go-function-notice.sh` and `scripts/go-function-notice_test.sh` (new) with one real report as its fixture; `scripts/go-function-published.sh` and its suite; `.github/workflows/build.yml`; `.github/workflows/validate.yml`; the texts of 1.6.

Changed on 2026-12-26 after a review by four roles and the owner's yes to its four trade-offs (the deviations log names each).

- [x] **1.1 RED and GREEN: every row named** (FR-1). Input: a report with one binary and three rows, `GO-2026-9901` (alias `CVE-2026-999674`, listed functions present), `GO-2026-9902` (no alias, no listed package present) and `x_DHC-2026-137181` (aliases `CVE-2026-137181, GHSA-637h-v79h-mvqf`, as its entry has them, listed functions present). Assert the whole line: today's text up to `0 not measured`, then `; x_DHC-2026-137181 (CVE-2026-137181, GHSA-637h-v79h-mvqf): listed functions present; GO-2026-9902: no listed package present; GO-2026-9901 (CVE-2026-999674): listed functions present`
- [x] **1.2 RED and GREEN: the reason stays in the report** (FR-1). A row `not measured: the part for a | b; c names 3 not measured`: the notice reads `<id>: not measured`, and the `|` shifts no column
- [x] **1.3 RED and GREEN: what does not fit is counted** (FR-2). 100 rows; the last row count that fits whole and one more; the count itself inside the 4,000 bytes; a first binary cut beside a second that is whole
- [x] **1.4 RED and GREEN: newest first by number** (FR-2). `GO-2026-10000` stands before `GO-2026-9999`: as text it would sort as the older one and be cut first
- [x] **1.5 RED and GREEN: refused by name** (FR-1). An answer outside the four or a row with too few columns: exit 1, one `::error::` line, nothing on stdout. A missing or empty report or a wrong call: exit 2
- [x] **1.6 Guards** (FR-1): a refused binary counts one and names none; a binary no advisory affects counts nothing; two binaries give two lines; the real report of grafana 13.1.7's server, 42 rows on linux/arm64, gives one whole line, every id in it (2,987 bytes behind the published reference; the amd64 report measured for the design gives 3,004)
- [x] **1.7 RED and GREEN: the callers.** `go-function-published.sh` calls the script, held by a case whose scan has a finding (its fixture had none). `build.yml` calls it, records whether the notices were written, and its evidence gate is red when they were not; the suite gets its step in `validate.yml`
- [x] **1.8** The texts: the manual (the notice's form, the script's row, the failure rows), `docs/lanes.md`, `triage/README.md`, the design's passage as built, one LOG entry
- [x] **1.9** The drill, on a pull request of its own cut from this branch and closed without a merge: one made-up execute-path statement naming grafana's current tag. Each notice read through `GET /check-runs/<job>/annotations` and its ids compared with the report in the same job's section; six notices, three binaries on two platforms. Red by design there: validate at the citation of reports, and grafana's own build at the scan gate. Ledger row 6.77
- [x] **1.10** The exact line and the fixture sent to the session of supply-chain-agent, as it asked
- [x] **1.11** The pull request (#616), merged 2026-12-27

## Phase 2: the release in the issue's row (task 30.3, one pull request)

Dependency: phase 0 merged with draft A of open question 1. Dropped with B.

Files: `triage/rescan/report.go`, `triage/rescan/cmd/rescan-report/main.go`, their tests, `.github/workflows/rescan.yml`.

- [x] **2.1 RED and GREEN: the full release tag** (FR-3). `BuildIssues` given the tags of each platform manifest: grafana's three tags on two manifests give one entry with `13.1.11-alpine3.23`
- [x] **2.2 RED and GREEN, one slice each** (FR-3): two definitions in one repository; a floating tag alone; a full tag no longer listed on a digest that is still supported
- [x] **2.3 Guard: the title and `Issue.Images`** (FR-3). `TestBuildIssues_TheTitleNamesEachRepositoryOnce` stays green with tags given
- [x] **2.4 RED and GREEN: `--enumeration`** (FR-3). The command reads `enumeration.tsv`; a missing, empty or malformed file ends it by name with no issue printed; the workflow's filing call hands it over
- [x] **2.5** The limits measured again (FR-4): the tests of #602 with tagged entries. Expected from the prototype, for a tag of 18 characters: 928 entries fit whole; 1,000 give `73 of 1000`
- [x] **2.6 Guard: read back alike** (FR-4). One issue in three spellings, digest, bare name and tag, graded the same
- [x] **2.7** The texts: the manual's "The affected images", `triage/README.md`, `docs/lanes.md`, the design's passage as built, one LOG entry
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
| 2026-12-26 | 1.9 | The drill has a pull request of its own, where phase 0 planned it on the code's pull request as #591 did | Since #593 such a statement turns validate red until reports are cited, and a merged statement can never be taken out | The owner's yes of 2026-12-26; #595, #599 and #606 are the pattern |
| 2026-12-26 | 1.5, 1.7 | A notice that cannot be written turns the check red in both places | `build.yml`'s step runs without `-e`: the notice would be missing with nobody told | The owner's yes of 2026-12-26, its price named: a fault in the notice can hold up a good update |
| 2026-12-26 | 1.1 | The hand-written entry of the first test has its two aliases | The plan's row had none; a script that drops them would have passed | Found by the QA role |
| 2026-12-26 | 1.4 | Ids are ordered by number, where the plan said the report's order reversed | The report sorts ids as text, so `GO-2026-10000` counts as older than `GO-2026-9901` | A slice of its own |
| 2026-12-27 | 1.9 | The report's rows were printed as one more notice by a second reader, on the drill's branch alone | The log of a job could not be downloaded from the workspace, whose firewall does not allow that address | Compared through the API: equal for all six notices |
| 2026-12-27 | 2.4 | A scanned image that the enumeration does not hold ends the reporter too | Its entry would silently lack the release, the same fault as a missing file | Named in the manual and the design; the price is a day without new issues |
| 2026-12-27 | 2.5 | 928 entries is the figure for a repository of 43 characters, not 44; with 44 it is 913 | The prototype's table named the wrong length | Measured by the test, corrected in the spec |
