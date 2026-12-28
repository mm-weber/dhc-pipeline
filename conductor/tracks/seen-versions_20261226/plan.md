# Implementation plan: The versions a finding was reported on, kept while its issue is open, so that a silence on one of them is not read as a fix

**Track ID:** seen-versions_20261226
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-27
**Status:** [~] phases 0 and 1 done, phase 2 (seen live) open

## Overview

Three phases. Phase 0 is the track and the criterion, one pull request: the owner confirms by merging and answers the two open questions by review, or leaves them as drafted. Phase 1 is the code, the workflow and the lint, one pull request, built test first: the orchestrator dispatches a RED agent for one failing test and a GREEN agent for the smallest change, reviews, runs the checks and commits each slice (conductor/workflow.md). Phase 2 is the live reading.

How the values below were got. On 2026-12-27 the agent built the change on a scratch copy of `triage/rescan` at 30dab757, outside the worktree, and ran it: on the stand-in scanner inside the tests, and on Trivy 0.77.0 with its database of 2026-12-27T07:16:26Z over grafana's two real SBOMs. Built and run there: `seen.go` (172 lines), the changes of slices S1 to S8 in `control.go`, `lifecycle.go` and `evidence.go`, and the helper of "What the slices share". Each record, line and reason quoted in S1 to S8 is that run's output. Not built: the command's flags (S9), the workflow and the lint (S10); what they expect is marked **(reasoned)**. No test of this plan needs the network, a scanner or a database.

## Phase 0: the track and the criterion (one pull request)

- [x] **0.1** The spec, this plan, the metadata, the index; `conductor/tracks.md` and `conductor/index.md`
- [x] **0.2** Req 6.79 added, one phrase each of 6.56 and 6.78 reworded, with their amendment note; the design's passage and its error-handling rows; ledger row 6.79; task 26.9 with its subtasks
- [x] **0.3** The pull request; the owner merges (checkpoint): #617, merged 2026-12-27

## Phase 1: built (tasks 26.9.2 to 26.9.4, one pull request)

Dependency: phase 0 merged. Written for the drafted answers, B to question 1 and A to question 2. Answer A to question 1 changes slice S6 alone: its line becomes a further line of a close that stays `resolved:fixed`. Answer B to question 2 adds a task of its own. One lane, the slices in their order.

### What the slices share

- **Files.** New: `triage/rescan/seen.go`, `seen_test.go`. Changed: `control.go`, `lifecycle.go`, `evidence.go`, `control_test.go`, `control_helpers_test.go`, `lifecycle_test.go`, `cmd/rescan-lifecycle/main.go` and `main_test.go`, `cmd/internal/inputs/inputs.go` and its test, `.github/workflows/rescan.yml`, `scripts/lint-rescan-reads.sh` and its test.
- **The types**, in `seen.go`:
  - `SeenRecord{SchemaVersion int; ReportsAt string; Entries []SeenEntry}`, JSON `schema_version`, `reports_at`, `entries`
  - `SeenEntry{Issue int; ID, Since string; Complete bool; Versions []SeenVersion}`, JSON `issue`, `id`, `since`, `complete`, `versions`
  - `SeenVersion{PURL, First, Last string}`, JSON `purl`, `first`, `last`
  - `SeenBefore{State string; Record SeenRecord; Why string}` with the states `SeenRead` ("read") and `SeenNone` ("none": the status branch was fetched and holds no record). The zero value is a record that was not read.
  - `LifecycleInputs` gains `Seen SeenBefore`; `LifecycleActions` gains `Seen *SeenRecord` with `json:"-"`, nil when no record is to be written.
- **The times of the tests** come from the helpers as they are: `manifestReport` gives each report `CreatedAt` 2026-09-05T06:20:00Z, the stand-in scanner gives each answer `AskedAt` 2026-09-05T06:31:00Z. So "today" is 2026-09-05 and the record of the run before has `reports_at` 2026-09-04T06:20:00Z.
- **`recordBefore(entries ...SeenEntry) SeenBefore`**, written by S2's RED agent in `seen_test.go`: `SeenBefore{State: SeenRead, Record: SeenRecord{SchemaVersion: 1, ReportsAt: "2026-09-04T06:20:00Z", Entries: entries}}`, the list empty and not nil without arguments.
- **The record under which Req 6.78 alone decides**, written by S2's RED agent in `control_helpers_test.go`: `seenNothing(issues []CVEIssue) SeenBefore` is `recordBefore` with one entry per open issue, `Since` 2026-09-04T06:20:00Z, `Complete` true, no version. `answeredWithFindings` sets `in.Seen = seenNothing(in.Issues)` when `in.Seen` is the zero value, before its first call of `Lifecycle`. So every existing test that grades through `decide`, `decideWith` or `answered` keeps its meaning. Measured: with this helper five existing tests of the package fail after S8, on `schema_version` 2 becoming 3 and, in one of them, on the new `record` key; without it 21 fail.
- The issue of most slices, **#90**: `CVEIssue{Number: 90, ID: "CVE-2026-00090", State: "open", Filed: <given per slice>, Images: []string{grafanaRepo, cmRepo}, Packages: []Package{{Name: "stdlib", Installed: "v1.27.4", Fixed: "1.26.12, 1.27.5"}}}` on `in := baseLifecycle()`.
- **A reported day**: `in.SBOMs[grafanaAmd] = []SBOMComponent{comp("stdlib", "go1.26.11"), comp("stdlib", "go1.27.3")}`, `in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.4")}`, `in.Digests[0].Reports = []TrivyReport{manifestReport(grafanaRepo, grafanaAmd, []TrivyVuln{high("CVE-2026-00090")})}`.
- **A close day**: the reports of `baseLifecycle()`, which name no finding, `in.SBOMs[cmAmd] = []SBOMComponent{comp("stdlib", "go1.27.5")}`, and `in.SBOMs[grafanaAmd]` as the slice gives it.
- **The entry on record**, called `onRecord`: `recordBefore(SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Versions: []SeenVersion{{PURL: "pkg:golang/stdlib@1.26.11", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"}, {PURL: "pkg:golang/stdlib@1.27.3", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"}}})`.
- `…` is the one character `short` writes behind twelve digits of a digest. `grafanaAmd` is `sha256:cc46dc5b6979…`, `cmAmd` is `sha256:42a9c93208a9…`. The head of every package line is "- `stdlib` recorded v1.27.4 when filed; ".

### The slices

- [x] **S1 RED and GREEN: the record is read back, and what is no record is refused by name** (FR-1)
  - Test: `TestParseSeenRecord_ReadsARecordAndRefusesWhatIsNone` in `seen_test.go`
  - Input: `ParseSeenRecord([]byte(text))` with this text:
    ```json
    {"schema_version":1,"reports_at":"2026-09-04T06:20:00Z","entries":[{"issue":90,"id":"CVE-2026-00090","since":"2026-09-02T06:20:00Z","complete":true,"versions":[{"purl":"pkg:golang/stdlib@1.26.11","first":"2026-09-02T06:31:00Z","last":"2026-09-04T06:31:00Z"}]}]}
    ```
  - Assert: no error, and the value equals `SeenRecord{SchemaVersion: 1, ReportsAt: "2026-09-04T06:20:00Z", Entries: []SeenEntry{{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Versions: []SeenVersion{{PURL: "pkg:golang/stdlib@1.26.11", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"}}}}}`
  - Assert, a table of texts that are refused, each error containing the words given:

    | Text | The error contains |
    | --- | --- |
    | the empty text | `unexpected end of JSON input` |
    | `[]` | `cannot unmarshal array` |
    | `{}` | `schema_version is 0, not 1` |
    | the text above with `"schema_version":2` | `schema_version is 2, not 1` |
    | with `"reports_at":"2026-09-04"` | `reports_at "2026-09-04" is no time in UTC to the second` |
    | without the key `entries` | `no entries list` |
    | with `"issue":0` | `an entry without its issue number or its finding id` |
    | with `"id":""` | `an entry without its issue number or its finding id` |
    | with `"since":"yesterday"` | `#90: since "yesterday" is no time in UTC to the second` |
    | without the key `versions` | `#90: no versions list` |
    | with `"purl":""` | `#90: a version without its package URL, or one given twice` |
    | with `first` and `last` exchanged | `are not two times in UTC to the second, in that order` |
    | without the key `last` | `are not two times in UTC to the second, in that order` |
    | with the entry of #90 twice | `two entries for #90` |
  - A text without the key `complete` is read, the entry not complete: the side that shows no fix
  - Red today: `ParseSeenRecord` does not exist
  - Change: `seen.go` with the three record types and `ParseSeenRecord(data []byte) (SeenRecord, error)`. A time is read with the one layout `2006-01-02T15:04:05Z`, so two times of a record compare as text. `TestControl_NoVersionIsCompared` gains `seen.go` in the list of files it reads

- [x] **S2 RED and GREEN: the decision returns the record, one entry per open issue, carried from the record before** (FR-1, FR-3)
  - Test: `TestLifecycle_TheRecordCarriesEachOpenIssuesEntry` in `seen_test.go`
  - Input: a reported day with `in.Issues = []CVEIssue{<#90 filed 2026-09-01T06:45:10Z>, {Number: 91, ID: "CVE-2026-00091", State: "closed"}, {Number: 92, ID: "CVE-2026-00092", State: "open", Filed: "2026-09-04T06:45:10Z"}}` and `in.Seen = recordBefore(e90, e91)`, where `e90` is `SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-02T06:20:00Z", Complete: true, Versions: []SeenVersion{{PURL: "pkg:golang/stdlib@1.26.11", First: "2026-09-02T06:31:00Z", Last: "2026-09-04T06:31:00Z"}, {PURL: "pkg:golang/stdlib@1.26.9", First: "2026-09-02T06:31:00Z", Last: "2026-09-03T06:31:00Z"}}}` and `e91` is `SeenEntry{Issue: 91, ID: "CVE-2026-00091", Since: "2026-09-02T06:20:00Z", Complete: true, Versions: []SeenVersion{}}`
  - Assert on `Lifecycle(in).Seen`, no answer given: not nil; `SchemaVersion` 1; `ReportsAt` "2026-09-05T06:20:00Z"; two entries, #90 then #92. #90 equals `e90`. #92 is `{Issue: 92, ID: "CVE-2026-00092", Since: "2026-09-05T06:20:00Z", Complete: true, Versions: []}`, the list empty and not nil. No entry for #91
  - Assert: `json.Marshal` of that record contains no `null`; the same inputs with `in.Issues` in the other order give the same bytes
  - Assert: with `in.Digests = nil` and `in.Seen = recordBefore()`, `Lifecycle(in).Seen` is nil and #90 is kept with "no supported digest examined today"
  - Red after S1: `LifecycleInputs` has no `Seen`, `LifecycleActions` has none
  - Change, in `seen.go`: `reportsAt(digests []SupportedDigest) string`, the latest `CreatedAt` among the reports, written in the one layout, or empty; `func (b SeenBefore) entryFor(is CVEIssue, now string) SeenEntry`, the entry of the record before with that issue number and finding id, its versions copied, else a new one with `Since: now`, no version, and `Complete` false for now (S4). In `Lifecycle`: an entry for each open issue whichever way it is decided, the entries sorted by issue number, and `out.Seen` set when `in.Seen.State` is not empty and a report was read. The two helpers of "What the slices share"

- [x] **S3 RED and GREEN: an open issue whose finding is reported is asked what its close would be asked, and the answers fill its entry** (FR-2)
  - Test: `TestLifecycle_AReportedIssueIsAskedAndRecorded` in `seen_test.go`
  - Input: a reported day, `in.Issues = []CVEIssue{<#90 filed 2026-09-04T06:45:10Z>}`, `in.Seen = recordBefore()`
  - Assert on `Lifecycle(in)`, no answer given: #90 is kept with the reason "reported on ghcr.io/mm-weber/dhc/grafana@sha256:cc46dc5b6979… (HIGH)"; `Close` and `Held` are empty; `Checks` holds two documents with the keys `90/42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa` and `90/cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170`; the entry of #90 has no version
  - Assert: the second document is exactly this text with one newline at its end:
    ```json
    {
      "bomFormat": "CycloneDX",
      "specVersion": "1.5",
      "version": 1,
      "components": [
        {
          "type": "library",
          "bom-ref": "pkg:golang/stdlib@v1.27.4",
          "name": "stdlib",
          "version": "v1.27.4",
          "purl": "pkg:golang/stdlib@v1.27.4"
        },
        {
          "type": "library",
          "bom-ref": "pkg:golang/stdlib@1.26.11",
          "name": "stdlib",
          "version": "go1.26.11",
          "purl": "pkg:golang/stdlib@1.26.11"
        },
        {
          "type": "library",
          "bom-ref": "pkg:golang/stdlib@1.27.3",
          "name": "stdlib",
          "version": "go1.27.3",
          "purl": "pkg:golang/stdlib@1.27.3"
        }
      ]
    }
    ```
  - Assert: the same inputs with the reports of `baseLifecycle()`, the day #90 closes, give `Checks` with the same two keys and the same bytes
  - Assert on `decide(in, "pkg:golang/stdlib@1.26.11", "pkg:golang/stdlib@1.27.3", "pkg:golang/stdlib@1.27.4")`: #90 kept as above, nothing held, and the entry of #90 is `{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-05T06:20:00Z", Complete: true, Versions: <three>}`, the versions `pkg:golang/stdlib@1.26.11`, `pkg:golang/stdlib@1.27.3`, `pkg:golang/stdlib@1.27.4` in that order, each with `First` and `Last` "2026-09-05T06:31:00Z". `pkg:golang/stdlib@v1.27.4`, the control, is not among them
  - Assert: the same answers with the one of key `90/cc46dc5b…` deleted from `in.Control`: nothing held, and the entry holds `pkg:golang/stdlib@1.27.4` alone. With that answer's `DocumentSHA256` replaced by 64 zeros: the same
  - Assert: with `e90` of S2 as the record before and `decide(in, "pkg:golang/stdlib@1.26.11", "pkg:golang/stdlib@1.27.3")`: `pkg:golang/stdlib@1.26.11` keeps `First` "2026-09-02T06:31:00Z" and has `Last` "2026-09-05T06:31:00Z"; `pkg:golang/stdlib@1.26.9` is as it was; `pkg:golang/stdlib@1.27.3` is new with both times "2026-09-05T06:31:00Z"; the order is 1.26.11, 1.26.9, 1.27.3, as the texts sort
  - Assert: beside #90, three issues reported the same day that their close would not ask about (a cut list as `cutBody` gives it, an issue naming an image that holds no supported digest, an issue recording no package): each has an entry without versions and no document in `Checks`
  - Red after S2: `Checks` is empty for a kept issue, and no entry gains a version
  - Change:
    - `lifecycle.go`: `absentGrade(is, examined, in, seen) grading`, the grading half of `closeAbsent` (its three cases, unchanged), called by `closeAbsent` and by the case "reported" of `Lifecycle`, whose `checks` join `out.Checks`
    - `control.go`: `grading` gains `reportedOn []SeenVersion`, filled where a found occurrence's answer reports the finding, with the answer's `AskedAt`; an answer that does not belong to its document is emptied before it is read, so it is neither graded, as today, nor recorded
    - `seen.go`: `func (e SeenEntry) with(purl, at string) SeenEntry`, the versions kept sorted by package URL

- [x] **S4 RED and GREEN: an entry is complete only for an issue filed after the record before** (FR-3)
  - Test: `TestLifecycle_AnEntryIsCompleteForAnIssueFiledAfterTheRecordBefore` in `seen_test.go`, a table on the entry of #90 in `decide(in, "pkg:golang/stdlib@1.26.11").Seen`:

    | `in.Seen` | #90 filed | The day | `Complete` |
    | --- | --- | --- | --- |
    | `SeenBefore{State: SeenNone}` | 2026-09-04T06:45:10Z | reported | false |
    | `recordBefore()` | 2026-09-04T06:45:10Z | reported | true |
    | `recordBefore()` | 2026-09-04T06:45:10Z | a close day, go1.26.12 and go1.27.5 on `grafanaAmd` | true, and #90 closes `resolved:fixed` |
    | `recordBefore()` | 2026-08-01T07:00:00Z | reported | false |
    | `recordBefore()` | 2026-09-04T06:20:00Z, the record's own second | reported | false |
    | `recordBefore()` | the empty text | reported | false |
  - Each entry has `Since` "2026-09-05T06:20:00Z"
  - Red after S3: every begun entry is not complete, so row 2 fails
  - Change, in `entryFor`: `Complete` is true when `b.State == SeenRead`, both times parse and the filing time is after the record's `ReportsAt`

- [x] **S5 RED and GREEN: a version on record that is still held and no longer reported shows no fix** (FR-4)
  - Test: `TestLifecycle_AVersionOnRecordAndNoLongerReportedShowsNoFix` in `seen_test.go`. Each case is a close day with #90 filed 2026-09-01T06:45:10Z and `in.Seen = onRecord`:

    | `in.SBOMs[grafanaAmd]` | The scanner | Label | The line after its head |
    | --- | --- | --- | --- |
    | go1.26.11, go1.27.5 | `decide(in)`: the control alone | `resolved:absent` | "no fix shown: the scanner reported CVE-2026-00090 on a version found now and no longer lists it: go1.26.11 (sha256:cc46dc5b6979…; reported until 2026-09-04)" |
    | go1.26.12, go1.27.5 | `decide(in)` | `resolved:fixed` | "the scanner still reports CVE-2026-00090 on it (HIGH, fixed in 1.26.12, 1.27.5) and on no version found now: go1.27.5 (sha256:42a9c93208a9…), go1.26.12 (sha256:cc46dc5b6979…), go1.27.5 (sha256:cc46dc5b6979…)" |
    | go1.26.11, go1.27.5 | `decide(in, "pkg:golang/stdlib@1.26.11")` | `resolved:absent` | "no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:cc46dc5b6979…; HIGH, fixed in 1.26.12, 1.27.5)" |
    | go1.26.11, go1.28rc1 | `decide(in)` | `resolved:absent` | "no fix shown: the scanner is not known to read go1.28rc1 (sha256:cc46dc5b6979…)" |
    | go1.26.11 | a scanner that reports nothing | `resolved:absent` | "no fix shown: the scanner no longer reports CVE-2026-00090 on that version itself, so its silence shows nothing on go1.27.5 (sha256:42a9c93208a9…), go1.26.11 (sha256:cc46dc5b6979…)" |
    | `comp("google.golang.org/grpc", "v1.83.1")`, and `cmAmd` with `comp("golang.org/x/crypto", "v0.54.0")` | `decide(in)` | `resolved:removed` | "in no supported manifest's SBOM now; fixed in 1.26.12, 1.27.5" |
  - Assert, case 3: the entry of #90 afterwards has `pkg:golang/stdlib@1.26.11` with `Last` "2026-09-05T06:31:00Z". Cases 1 and 2: the entry is as `onRecord` gives it
  - Red after S4: case 1 closes `resolved:fixed`
  - Change:
    - `control.go`: `seenView{read bool; entry SeenEntry}`, a further argument of `controlGrade` and `sbomGrade`; for a found occurrence that is asked, readable and not reported, `seen.entry.holds(c.PURL)` gives the version on record, which joins a list `dropped` as "go1.26.11 (sha256:cc46dc5b6979…; reported until 2026-09-04)", the day by `day(v.Last)`; one case of the switch after "the control is silent" and before "fixed"
    - `seen.go`: `func (e SeenEntry) holds(purl string) (SeenVersion, bool)`, equal text or nothing
    - `lifecycle.go`: `Lifecycle` builds `seenView{read: in.Seen.State != "", entry: in.Seen.entryFor(is, now)}` per open issue and hands it to `conclude`; `closeCovered` takes and ignores it

- [x] **S6 RED and GREEN: an entry that is not complete shows no fix** (FR-4; open question 1, answer B)
  - Test: `TestLifecycle_AnEntryThatIsNotCompleteShowsNoFix` in `seen_test.go`
  - Case 1: a close day with go1.26.12 and go1.27.5 on `grafanaAmd`, #90 filed 2026-09-01T06:45:10Z, `in.Seen = recordBefore(SeenEntry{Issue: 90, ID: "CVE-2026-00090", Since: "2026-09-03T06:20:00Z", Complete: false, Versions: []SeenVersion{}})`, `decide(in)`: `resolved:absent`; the line after its head is "no fix shown: the versions CVE-2026-00090 was reported on are on record since 2026-09-03 only and this issue was filed 2026-09-01, so a version reported before and no longer listed would not be seen"
  - Case 2, a first run: the same with `in.Seen = SeenBefore{State: SeenNone}`: `resolved:absent`, the same line with "since 2026-09-05"
  - Case 3: case 1 with go1.26.11 in place of go1.26.12 and `pkg:golang/stdlib@1.26.11` in that entry until 2026-09-04T06:31:00Z: the line of S5's case 1, which says more
  - Case 4: case 1 with `decide(in, "pkg:golang/stdlib@1.26.12")`: "no fix shown: the scanner still reports", as today
  - Red after S5: cases 1 and 2 close `resolved:fixed`
  - Change, in `control.go`: one case of the switch after `dropped` and before "fixed", `!seen.entry.Complete`, the days by `day(seen.entry.Since)` and `day(is.Filed)`

- [x] **S7 RED and GREEN: a record that was not read holds the close and is not written over** (FR-5)
  - Test: `TestLifecycle_ARecordNotReadHoldsTheClose` in `seen_test.go`
  - Case 1: a close day with go1.26.12 and go1.27.5 on `grafanaAmd`, #90, `in.Seen = SeenBefore{Why: "the status branch was not fetched"}`, the answers of `answered(in)`: `Close` is empty; `Held` and `Kept` each hold #90 with the reason "the record of the versions CVE-2026-00090 was reported on was not read (the status branch was not fetched), so a version no longer listed cannot be told from a fix and the close waits for the next run (Req 6.79)"; `Seen` is nil
  - Case 2: `in.Seen = SeenBefore{Why: "seen-versions.json: schema_version is 2, not 1"}`: held, the reason naming that text in its brackets; `Seen` is nil
  - Case 3: the inputs of case 1 after `answered(in)`, then `in.Seen` set back to the zero value `SeenBefore{}` (the helper would otherwise fill it): held, "(none was handed over)"
  - Case 4: case 1 with go1.26.11 in place of go1.26.12 and the scanner reporting it: #90 closes `resolved:absent`, "no fix shown: the scanner still reports CVE-2026-00090 on go1.26.11 (sha256:cc46dc5b6979…; HIGH, fixed in 1.26.12, 1.27.5)", nothing held, its evidence file without the key `record`; `Seen` is nil
  - Case 5: beside #90 of case 1, an issue closed as covered and an issue to reopen, taken from `TestLifecycle_CoveredWhereverListed` and `TestLifecycle_Reopen`: both are decided as in those tests
  - Case 6: a reported day with `in.Seen = SeenBefore{}`: #90 is kept as reported, `Checks` holds its two documents, `Seen` is nil
  - Red after S6: case 1 closes `resolved:absent` with the line of S6, since a new entry is not complete; a close that the next run could grade right would be labelled for good
  - Change: in `control.go` one case of the switch before `!seen.entry.Complete`, `!seen.read`: the package is "not shown", its line "no fix shown: the record of the versions CVE-2026-00090 was reported on was not read, so a version no longer listed cannot be told from a fix", and `grading.unrecorded` is set. In `Lifecycle`, after the hold for a missing answer: `g.unrecorded` holds with the reason above, `in.Seen.Why` in the brackets or "none was handed over"

- [x] **S8 RED and GREEN: the evidence file says what the record held** (FR-6)
  - Test: `TestLifecycle_ACloseCarriesWhatTheRecordHeld` in `seen_test.go`, on the evidence of S5's case 1, marshalled
  - Assert: `schema_version` is 3. `sbom.record` is `{"since":"2026-09-02T06:20:00Z","complete":true,"versions":2}`. `sbom.packages[0].found` is, in this order:
    ```json
    [{"manifest":"sha256:42a9c93208a95fab3c78dbecf68b4f4a505da1ef05fc4deb2d0aaaaaaaaaaaaa","version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"},{"manifest":"sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170","version":"go1.26.11","purl":"pkg:golang/stdlib@1.26.11","answer":"not reported","reported_until":"2026-09-04T06:31:00Z"},{"manifest":"sha256:cc46dc5b6979328a9cadc135f3877d1b1ee15b5eb1d7f085557853329d898170","version":"go1.27.5","purl":"pkg:golang/stdlib@1.27.5","answer":"not reported"}]
    ```
  - Assert: S5's case 2, the fixed close, has the same `record` and no `reported_until`. S6's case 1 has `{"since":"2026-09-03T06:20:00Z","complete":false,"versions":0}`. S5's case 6, graded `removed`, has no `record` key, nor has a close on coverage or a reopen. No evidence of this test contains `null`
  - The existing tests that hold `schema_version` 2 take 3: `TestLifecycle_AFixedCloseCarriesItsQuestionsAndAnswers`, `TestLifecycle_AnAbsentCloseCarriesWhatItExamined`, `TestLifecycle_AnAbsentCloseCarriesWhatItsSBOMsShow`, `TestLifecycle_ACoveredCloseCarriesItsCoveringArtifacts`, `TestLifecycle_AReopenCarriesTheReportsThatNameItsFinding`. Measured: with 3 in place of 2 four of them pass. The third compares the whole `sbom` part, so each of its closes that the scanner graded also gains the `record` of `seenNothing` in what it expects: `{"since":"2026-09-04T06:20:00Z","complete":true,"versions":0}`
  - Red after S7: `schema_version` is 2 and there is no `record`
  - Change, in `evidence.go`: `SBOMEvidence.Record *RecordEvidence` with `json:"record,omitempty"`, `RecordEvidence{Since string; Complete bool; Versions int}`; `PackageFound.ReportedUntil` with `json:"reported_until,omitempty"`, set in `controlGrade` where the entry holds a silent occurrence; `SchemaVersion: 3`. `closeAbsent` sets the record where the scanner was asked and the record was read

- [x] **S9 RED and GREEN: the command reads the record it is handed and writes the day's** (FR-5, FR-7) **(reasoned)**
  - Test: `TestRescanLifecycle_ReadsAndWritesTheRecord` in `cmd/rescan-lifecycle/main_test.go`, on the fixture of `TestRescanLifecycle_WritesTheDocumentsItWantsAsked`, whose #22 (CVE-2026-27145) closes `resolved:fixed` with its answers. The record handed over, `ok.json`:
    ```json
    {"schema_version":1,"reports_at":"2026-09-04T06:20:00Z","entries":[{"issue":22,"id":"CVE-2026-27145","since":"2026-09-04T06:20:00Z","complete":true,"versions":[]}]}
    ```
  - Case 1, `--seen-previous <dir>/ok.json --seen-out <out>/seen-versions.json`: #22 closes `resolved:fixed`; the written file parses with `ParseSeenRecord`, ends in one newline, is indented by two spaces, and holds the entry of #22 as handed over; no `::error::` line
  - Case 2, no `--seen-previous`: #22 is held, the line "::error::issue lifecycle: #22 (CVE-2026-27145) held: the record of the versions CVE-2026-27145 was reported on was not read (no --seen-previous was given), so a version no longer listed cannot be told from a fix and the close waits for the next run (Req 6.79)"; the file of `--seen-out` does not exist
  - Case 3, `--seen-previous` naming a file that holds `{"schema_version":2}`: held as case 2 with "(seen-versions.json: schema_version is 2, not 1)" in its brackets; one line "::error::seen versions: seen-versions.json: schema_version is 2, not 1; no close that could read fixed is graded and the file is left as it is until it is put back or removed (Req 6.79)"; the file of `--seen-out` does not exist; exit 0
  - Case 4, `--seen-previous` naming a file that is not there, in a folder that is: #22 closes `resolved:absent` with the line of S6 "on record since" the day of the fixture's reports; the written record holds #22 not complete
  - Case 5, `--control-plan` with both flags: the documents are written, no record is read or written
  - The two existing tests that expect #22 fixed, `TestRescanLifecycle_WritesTheDocumentsItWantsAsked` and `TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports`, are given `ok.json`. Measured on the prototype: without it both hold #22, with the reason of case 2 but "(none was handed over)"
  - Red after S8: the command knows neither flag
  - Change: `inputs.LoadSeen(path string) (rescan.SeenBefore, string)`: the empty path gives `SeenBefore{Why: "no --seen-previous was given"}`; a file that is not there gives `SeenBefore{State: rescan.SeenNone}`; any other read error and any error of `ParseSeenRecord` give `SeenBefore{Why: "<the file's base name>: <the error>"}` and that text as a note. In `main.go`: the two flags; outside plan mode `in.Seen` is loaded and a note printed as the `::error::seen versions:` line; after `actions.json` is written, `actions.Seen`, when not nil and `--seen-out` is given, is written with `json.MarshalIndent(v, "", "  ")` and one newline

- [x] **S10 RED and GREEN: the rescan fetches the status branch before it decides, hands the record over and carries it, and the lint holds that shape** (FR-7) **(reasoned)**
  - Test: `scripts/lint-rescan-reads_test.sh`. The file as changed passes. Each of these mutations of `rescan.yml` is refused by name of its rule:

    | Mutation | Rule |
    | --- | --- |
    | step `status_store` removed | R6 |
    | step `status_store` moved behind step `lifecycle` | R6 |
    | its fetch line given a fallback, `… \|\| store=absent` | R6 |
    | its `if:` changed to `success()` | R6 |
    | step `status_previous` fetching again, a second call of `scripts/status-branch.sh` | R6 |
    | step `status_previous` without its line that refuses another word than `present` or `absent` | R6 |
    | step `lifecycle` without `--seen-out` | R14 |
    | step `lifecycle` with `--seen-out` into another folder than `--evidence-dir` names | R14 |
    | step `lifecycle` with `--seen-previous` outside its guard | R14 |
    | step `status` without the two lines that carry the record | R14 |
  - The existing cases of R6 that mutate the fetch in step `status_previous` move to step `status_store`
  - Red today: the lint passes none of the mutations by name, and refuses the changed file under R6 (a)
  - Change, `.github/workflows/rescan.yml`:
    - A step before step `lifecycle`, id `status_store`, named "catalogue status, the status branch fetched (Req 6.47, 6.79)", `if: always()`. Its run block: `set -euo pipefail`, `mkdir -p "$OUT/status"`, then the three lines that leave step `status_previous`: `branch=$(scripts/triage-policy.sh . status-branch)`, `store=$(scripts/status-branch.sh fetch "$branch" "$OUT/status/previous")`, `echo "status branch ${branch}: ${store}"`, and the group `{ echo "store=${store%% *}"; } >> "$GITHUB_OUTPUT"` written over three lines as today
    - Step `status_previous`: `env` gains `STORE: ${{ steps.status_store.outputs.store }}`; in place of the fetch, the line `[ "$STORE" = present ] || [ "$STORE" = absent ] || { echo "::error::catalogue status: the status branch was not fetched (the step that fetches it reports why); no status is built on a guess (Req 6.47)"; exit 1; }`; its group writes `echo "store=${STORE}"`. Its `if:` stays, so `scripts/lint-rescan-steps.sh` is not touched, and the three readers of `steps.status_previous.outputs.store` stay as they are
    - Step `lifecycle`: `env` gains the same `STORE`; before the command, `seen=()` and `if [ "$STORE" = present ] || [ "$STORE" = absent ]; then seen=(--seen-previous "$OUT/status/previous/seen-versions.json"); fi`; the command gains `${seen[@]+"${seen[@]}"} --seen-out "$OUT/status/data/seen-versions.json"`. Its `if:` stays, as R13 holds it: after a failed fetch the decision runs, hands over no record and holds
    - Step `lifecycle_control` is not changed: a document does not depend on the record
    - Step `status`, before its call of `cmd/rescan-status`: `if [ ! -e "$OUT/status/data/seen-versions.json" ] && [ -e "$OUT/status/previous/seen-versions.json" ]; then mkdir -p "$OUT/status/data"; cp "$OUT/status/previous/seen-versions.json" "$OUT/status/data/seen-versions.json"; fi`, written over four lines, with a comment saying why: the commit holds this folder's files only
  - Change, `scripts/lint-rescan-reads.sh`:
    - R6 (a) reads step `status_store` where it reads step `status_previous`: the exact line of the branch's name, the exact fetch, the exact `echo "store=${store%% *}"` in the group, after a `set -e` line. Added: that step's `if:` is exactly `always()` and it lies before step `lifecycle`
    - R6 (a), second half, new: step `status_previous` has no line naming `scripts/status-branch.sh`, has `STORE` from `steps.status_store.outputs.store`, the exact refusing line, and `echo "store=${STORE}"` in its group
    - R6 (b) to (e) are not changed. (e), "no other step calls scripts/status-branch.sh", now holds for step `status_previous` too
    - R14 (Req 6.79), new: every command of step `lifecycle` that calls `cmd/rescan-lifecycle` carries `--seen-out "$OUT/status/data/seen-versions.json"` exactly once and `--seen-previous` only as `${seen[@]+"${seen[@]}"}`; the array is set by the exact guarded line; step `status` has the exact carrying lines before its call of `cmd/rescan-status`
    - The closing line of the lint and the count "rules R1 to R13" in `docs/user-manual.md` take R14
  - Not changed: `scripts/control-check.sh`, `scripts/status-branch.sh`, the job `status-data`, whose artifact already is the whole folder `rescan-out/status/data`
  - `scripts/lint-time.sh` is not concerned: no step gains a clock read, and `MONTH=$(date -u +%Y-%m)` stays in step `status_previous`

- [x] **S4b and S4c, added while building** (FR-3, FR-2)
  - S4b: an entry stays complete only while no more than 60 hours lie between two runs that asked in full, counted from the filing (`askedGap`, the field `asked`). Test: `TestLifecycle_AnEntryStaysCompleteOnlyWhileTheScannerIsFullyAsked`, with the 60 hours to the second, `TestParseSeenRecord_HoldsAskedToARecordsTime`
  - S4c: every open issue is asked at every run, whichever way it is kept. Test: `TestLifecycle_EveryOpenIssueIsAskedAtEveryRun`
  - Why, and what differs from S1 to S10 as written above: the deviations log. Where it and a slice differ, the log holds

### The texts (task 26.9.4)

- [x] **T1** `docs/user-manual.md`: where the status data is, the file `seen-versions.json` and what an entry says; the paragraph on how a cve issue closes, the two new lines a reader meets and what each claims and does not claim (never that an image is unchanged); a `jq` recipe that lists an issue's entry from the status branch, run once before it is written down: `git show origin/status-data:seen-versions.json | jq '.entries[] | select(.issue == 550)'`; "When it fails": the `::error::seen versions:` line, with the recipe of the damaged status file (the last good commit's file put back with the ruleset `status-data-writer` disabled for that push) and the other way out, the file removed, with what that costs (every open issue's entry not complete)
- [x] **T2** `triage/README.md`, the step that names the labels: `resolved:absent` now also says "reported once on a version still held" and "the record does not reach back"
- [x] **T3** `.specs/dhc-catalogue-mvp/design.md`: the passage "Specified 2026-12-27, not built yet" reworded to "As built", with what differs; the error-handling rows no longer "not built yet"
- [x] **T4** One entry in `triage/LOG.md`: what changed, what was measured with its kind (a prototype on two real SBOMs, Trivy 0.77.0), the limits, what is not seen live
- [x] **T5** `.specs/dhc-catalogue-mvp/tasks.md`: 26.9.2 to 26.9.4 ticked with a done-note each; ledger row 6.79 reworded to "built", still unexercised
- [ ] **T6** The pull request; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] In `triage/rescan`: `go test ./...`, `go vet ./...`, `gofmt -l .` empty
- [ ] `scripts/lint-rescan-reads_test.sh`, `scripts/lint-rescan-reads.sh`, `scripts/lint-rescan-steps.sh`, `scripts/control-check_test.sh`
- [ ] `node .claude/skills/ears-notation/scripts/ears-validator.js .specs/dhc-catalogue-mvp/requirements.md` (it exits 1 on 24 older criteria; none of 6.56, 6.78 and 6.79 among them); `bash scripts/lint-live-evidence.sh .`; `bash scripts/lint-conventions.sh .`; `bash scripts/lint-trust-table.sh .`; `bash scripts/lint-time.sh .`; `bash scripts/lint-log-anchors.sh all .`; `scripts/render-tracking.sh --check`

## Phase 2: seen live (task 26.9.5)

Dependency: phase 1 merged. The first reading comes with the next scheduled rescan, the others by nature.

- [ ] **2.1** The first scheduled rescan after the merge: step `status_store` green before step `lifecycle`; `seen-versions.json` in that run's commit to the status branch, one entry for each open cve issue, none complete; in the entry of #550, `pkg:golang/stdlib@1.26.11` and `pkg:golang/stdlib@1.27.3` if grafana is as it was on 2026-12-27; the number of documents the control step asked and its time, against the 50 documents and 3.6 seconds reasoned here
- [ ] **2.2** The second rescan: each `last` moved by a day, each `first` and `since` as they were
- [ ] **2.3** The first cve issue filed after the merge: its entry `complete` on its second day
- [ ] **2.4** The first close graded with the record, as #546, #548, #549, #550 and #554 would be: its package line; in its evidence file `schema_version` 3 and `sbom.record`
- [ ] **2.5** Ledger row 6.79 with the runs and the issue; one LOG entry; tasks 26.9.5 and 26.9 ticked. Not seen live unless such a day comes, and said so in the row: a version on record that the database stops listing, a record that cannot be read

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-27 | 0.2 | The record is a file of its own, written by the lifecycle decision, where the task as handed to the agent named a row of the status data as its candidate | Measured: a month's first run leaves 9 of 57 rows and 1 of the 5 rows of CVE-2026-97048, whose issue is open; and a row is built from scan reports, which spell a version otherwise than the SBOMs a close reads | Spec, "Why not the status data's rows" |
| 2026-12-27 | 0.2 | An entry is kept per issue and package URL, not per repository | The scanner's answer depends on the package URL alone, and a repository leaves the status data before its issue closes | Spec, "The parts" and the limit "It names a version, not an image" |
| 2026-12-27 | 0.2 | The record is filled by asking the scanner each day, not from the day's scan reports | A report's spelling and an SBOM's are not equal (`v1.26.4`, `1.26.11`), and the scanner offers no common one; a trimming rule fails open | Req 6.79, FR-2, slice S3 |
| 2026-12-27 | 0.2 | A reopened issue's new entry is not complete, where a first draft of the rule took any entry begun on a day the finding is reported as complete | With that draft a version reported before the first close, still held and no longer listed, read `resolved:fixed` at the second close | FR-3, slice S4, open question 1 |
| 2026-12-27 | 0.2 | A record that cannot be read is left as it is and holds, where a first draft began a new record over it | The new record would have graded the same closes `resolved:absent` a day later, for good, without anybody having looked; a damaged status file is treated the same way today | FR-5, slice S7 |
| 2026-12-27 | 0.2 | The status branch's fetch moves into a step of its own | It runs at line 1077 of `rescan.yml` today, the decision at line 489 | FR-7, slice S10 |
| 2026-12-27 | S1 | A time is read back only in the record's one spelling, where the layout alone also takes a fraction and a one-digit hour | Two times of the record are compared as text | `isSeenTime`, two rows of S1's test |
| 2026-12-27 | S2, S3 | The issue whose new entry the tests of S2 and S3 expect is filed before the record before, its entry not complete | The plan expected `complete` there and left the rule to S4 | S4 keeps its red |
| 2026-12-27 | S4b | New: an entry stays complete only while no more than 60 hours lie between two full askings | A search for a wrong `resolved:fixed` found two while building: three days with a digest not examined, and a record put back from weeks ago, each with an entry that still said complete | Req 6.79, second amendment note; the limit "a day without an answer" now holds for one missed run, not for any number |
| 2026-12-27 | S4c | New: every open issue is asked at every run, not only where its finding is reported | An issue whose finding is gone waits while any supported digest is unscanned; with S4b two such runs, caused by another image, would have cost it `resolved:fixed` for good | Req 6.79 |
| 2026-12-27 | S5 | `holds` compares the package URL up to its first `?` or `#`, where the plan compared the whole text | An image rebuilt on a newer Alpine keeps the version and changes `distro=`; equal text would have read the silence as a fix | Req 6.79; it errs towards "no fix shown" |
| 2026-12-27 | S6 | A second line, for an entry that was complete until a day | The planned line would give a false reason after a gap | The manual's table |
| 2026-12-27 | S6 to S9 | One commit | Two tests of the command are red until it hands the record over | |
| 2026-12-27 | S9, S10 | The command makes the folder of `--seen-out` | Only an evidence file made it, and an ordinary day writes none, so the step would have failed | S9's test starts without the folder |
| 2026-12-27 | S10 | The rules also hold `STORE` in both steps that read it, the line that hands it on, and the array in the command | Each could be broken with the lint green, and every close would then be held | Four more cases |
| 2026-12-27 | limits | Not built, found by the same search: a close on coverage reads neither the answers nor the record; an image or a package the issue does not name is not asked | Rules older than this track (Req 6.53, 6.56); the spec says of a covered close "the entry is not read" | For the owner, as a follow-up |
