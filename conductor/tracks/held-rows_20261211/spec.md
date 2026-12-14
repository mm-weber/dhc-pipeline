# Track specification: The status says which findings it held from an earlier day

## Overview

**Track ID:** held-rows_20261211
**Type:** feature
**Priority:** medium (no clock; the rows a held day shows are correct data, read as today's)
**Created:** 2026-12-11
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task group 24; Req 6.63 and 6.64 amended by this track's pull request; 6.47 and 6.61 (what the issue and the page show); 7.11 (the ledger); the owner's option A of 2026-12-11

### Description

What happened, on 2026-12-11. Every attestation the rescan signs is written into Sigstore's public transparency log. Between 08:06 and 08:33 UTC that log failed many of the uploads of run 48740732431: 53 were tried again, and six digests still failed after three attempts each, grafana 13.1.11's among them, the supported one (LOG 2026-12-11). The run did what Req 6.63 asks: it built the status, the issue and the page for every definition, marked grafana's digest line "not re-attested today (openvex attestation)", kept grafana's findings at their last published clocks, and went red naming the six digests.

Those clocks were computed the evening before, by the rescan of 2026-12-10 23:00 UTC, on grafana 13.1.7, then the supported digest; #514 had released 13.1.11 at 01:16 UTC. So under the 13.1.11 digest line the page showed fifteen rows, each equal to its row of the evening before (the status issue's edit history keeps both statuses, generated 2026-12-10T23:21:58Z and 2026-12-11T08:44:50Z):

| Rows | What they said | What was true of 13.1.11 |
| --- | --- | --- |
| Twelve: the five kin-openapi findings, CVE-2026-111943, -116587, -78661, -78667, -97031 and both packages of -78669 | decided: not affected (the five kin-openapi ones), or accepted or transferred, expiring 2026-12-12 (the other seven) | not in 13.1.11 at all: no supported digest carried them that day; #514 had retired the seven exceptions as fixed |
| CVE-2026-137181 | undecided, awaiting a triage decision (#460) | transferred to grafana/grafana#140218 by #514 |
| CVE-2026-21728, -28377 | decided (fixed) | the same |

The card above them read "HIGH 15; undecided 1". Nothing on a row said it was the day before's; only the digest line did, and a reader took the rows for 13.1.11's.

The run was started twice more that day. At 10:10 UTC the log still failed uploads, five digests this time, 13.1.11 among them, and the fifteen rows were held again. At 19:56 UTC nothing failed: the twelve rows turned fixed, dated 2026-12-11, CVE-2026-137181 read decided, and #460 was closed by the lifecycle.

This track marks every such row: held since the day its clocks were last computed, and why. The same row of CVE-2026-111943 then reads "decided (affected), held since 2026-12-10, not re-attested today". Which rows are held, and their clocks, do not change: holding is right, since no attested evidence says otherwise that day (Req 6.52 to 6.54, 6.63). Only the reading changes.

Who gains, and when: a reader of the page or the issue on the next day a digest is not re-attested or not scanned completely. On 2026-12-11 that would have been the owner, reading grafana's card.

### The state on 2026-12-11

Measured at main afbfec0.

- A repository counts as looked at completely only when every supported digest of it was scanned completely and is trusted, that is the re-attestation record calls it `attested` (`triage/rescan/status.go:725-743`).
- A finding only untrusted digests carry keeps its previous row, status, decision and dates (`status.go:872-886`); with no previous row, or a previous row that says fixed, it is drawn undecided and marked `not re-attested today` (`:888`, the 6.63 exception of 2026-12-06).
- A finding absent today keeps its previous row when its repository was not looked at completely (`:950-954`); when it was, the row turns fixed that day (`:943-949`).
- A row's mark lives in `FindingClock.Attestation` (`status.go:308-318`). The held rows of the two paths above copy the previous row's mark, empty on a row last computed on a good day, so the twelve and the three rows of the event carried none.
- Neither renderer draws a row's mark: the issue's status cell is `f.Status` and `(f.Decision)` (`status.go:1252-1255`), the page's the same (`page.html.tmpl:72`). Only the digest line draws a word (`page.html.tmpl:54-56`). So even the mark 6.63 has asked for since 2026-12-06 reaches the status data only.
- The previous status's `generated_at` reaches the status tool (`StatusInputs.Previous`, `status.go:116`); its day is the day the clocks of a row it computed were last computed.

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: A held row marked in the status data (Req 6.63, 6.64 as amended)

WHEN a status shows a finding at its last published clocks because its repository was not looked at completely that day THE Scan Pipeline SHALL mark that finding in its status data as held since its clocks were last computed, naming that day and why, unless those clocks say fixed.

Notes: the two paths that take a row from the previous status, `status.go:886` and `:953`. Two keys on the finding, absent on every other row:

- `held_since`: `YYYY-MM-DD`, the previous row's `held_since` when it has one, otherwise the day of the previous status's `generated_at`. So a row held three days running says the first day each time, and so does a second run on one day: at 10:10 UTC on 2026-12-11 the previous status was the one of 08:44, and the rows it held were computed on 2026-12-10.
- `held_reason`: `not re-attested today` when the re-attestation of a supported digest of its repository failed that day; `not scanned completely today` when a supported digest of it was not scanned completely; both, in that order and separated by a comma, when both hold; `no supported digest today` when the enumeration lists none for its repository, the third way a row reaches `:953`, which no criterion of 6.63 or 6.64 describes and whose rows Req 6.46 carries forward.

On the event: the twelve absent rows and the three present ones each carry `held_since: 2026-12-10`, `held_reason: not re-attested today`. A row last published as fixed stays fixed and carries neither: a fix date is final. Neither does a removed repository's row (Req 6.68), nor a row drawn from a report alone (`:888`), which is computed that day and has its own mark; on the next day that one is held like any other, and keeps its mark in the data as now.

### FR-2: The issue and the page draw it (Req 6.47, 6.61, 6.63, 6.64)

WHEN a status issue or a catalogue page shows a finding marked held THE Scan Pipeline SHALL show after its status "held since", its day and its reason.

Notes: the status cell, in the issue's open table and the page's clocks. On the event, CVE-2026-111943: "decided (affected), held since 2026-12-10, not re-attested today"; CVE-2026-137181: "undecided, held since 2026-12-10, not re-attested today". Its age still counts from first seen, and its ceiling still applies: an undecided finding held for days is as old as it is.

### FR-3: The mark of a row read from a report alone drawn too (Req 6.63, 6.64 as written since 2026-12-06)

WHEN a status issue or a catalogue page shows a finding marked not re-attested today and not held THE Scan Pipeline SHALL show that mark after its status.

Notes: the example of the 6.64 amendment of 2026-12-06, valkey's CVE-2026-31005 back on a skipped digest after its fix: "undecided, not re-attested today". Today the mark reaches `metrics.json` and the issue's JSON block only.

### FR-4: The card counts its held findings (Req 6.61; open question 1)

WHEN a catalogue page shows a definition's findings within that decision aperture THE Scan Pipeline SHALL name how many of them are held and their earliest held-since day.

Notes: drafted. On the event grafana's card would read "HIGH 15; undecided 1, over ceiling 0; fixed 0; held 15, since 2026-12-10". A card with none held reads as today. Open question 1 asks whether the card says it or the rows alone.

### FR-5: What stays as it is (Req 6.63, 6.64)

THE Scan Pipeline SHALL keep which findings it holds, their clocks, every count and its issue lifecycle as they are on main.

Notes: the change adds two keys and words; no row moves, no row turns fixed or undecided where it did not, no number on the page or in the issue changes, and the lifecycle (Req 6.52 to 6.57) is not touched. A reader of older status data finds no key and reads no row as held: the first status built with the mark reads `held_since` from the previous data, and a row already held when the change merges takes the day of the previous status, late by the days it was held before.

### FR-6: The evidence (Req 7.11)

THE Repository SHALL record rescan run 48740732431 of 2026-12-11 in its LOG and in ledger row 6.63, and SHALL hold its held mark by suites built on that run's rows.

Notes: the event is the first live run of 6.63's failed path; row 6.63 turns exercised by it, the held mark awaiting a day a digest is held after task 24.2 merges, and row 6.64 keeps awaiting a day a digest's scan fails. No drill input reaches the transparency log or a scan, so both wait for nature. The fixture: grafana's fifteen rows of the status of 2026-12-10T23:21:58Z as the previous status, and the 13.1.11 digest of the next morning, its re-attestation failed at `openvex attestation`, its reports carrying three of the fifteen.

### FR-7: Named for a reader (Req 7.1, 9.21)

THE Repository SHALL describe a held row in `docs/user-manual.md`, beside its text on that page and that status issue, and in one troubleshooting row.

Notes: the troubleshooting row starts from what a reader sees: "the page shows findings the digest line's image does not carry". The manual's paragraphs on a failed and on a skipped digest (`docs/user-manual.md:1650-1750`) and the status lane's box on Req 6.63 (`docs/lanes.md:977`) say a held row is marked.

## Scope

### In scope

- The two keys in the status data (FR-1), the words in the issue and on the page (FR-2, FR-3), the card's count if the owner keeps it (FR-4)
- The LOG entry and ledger row 6.63 of the event, in this pull request; the documents and the ledger's next rows in task 24.2

### Out of scope

- Which rows are held, and their clocks (FR-5); the issue lifecycle
- The re-attestation's retries: three attempts 15 seconds apart, inside cosign's own four tries, met a log that still failed uploads two hours later. Waiting longer would stretch the run through an outage with nothing to gain; the run fails closed and the next one re-decides (Req 6.54)
- The page's deployment on a re-run, which failed on both re-runs of the event because each attempt uploads one more artifact named `github-pages` (LOG 2026-12-11): a defect of its own, put to the owner apart from this track
- The step summary's line, which already names the digests not re-attested (`rescan.yml`, Req 6.63)
- The `smoke` proof (task 17.5), open with the owner

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment: 6.63 and 6.64 amended | spec | in this pull request | The criteria, the note, task group 24, the design passage and rows, ledger row 6.63 |
| The held paths of batch 2 (F69, F71) | code | merged (#480, #481) | `status.go:872-955`, the re-attestation record |
| The previous status | data | on main | `--previous-body`, the issue's fenced JSON block, carries `generated_at` |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| A reader of `metrics.json` rejects unknown keys | low | that reader stops | The two keys are added, never renamed; the page and the status tool are its only readers in this repository |
| A held row's day is read from the wrong status on the month's first run | low | one day off on a held row in the new month's issue | The rollover reads the previous month's status as its previous status; slice 1.5 of the plan holds it |
| The issue's table gets wider | certain | none: the words stand in the status cell | Rows not held read as before |

## Open questions (the owner's calls)

Each is put in the pull request that carries this spec, with its options and costs, drafted to its recommendation.

- [ ] 1. The card's count (FR-4): does a definition's card name how many of its findings are held and since when, or do the rows alone say it? Drafted: the card says it, because the card is what a reader reads first, and on 2026-12-11 it read "HIGH 15" under the 13.1.11 digest.

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 6.46, 6.47, 6.52 to 6.54, 6.61, 6.63, 6.64, 6.66, 7.11; `.specs/dhc-catalogue-mvp/design.md`, the passage on the re-attestation record (F71) and the error-handling rows of the re-attestation; `.specs/dhc-catalogue-mvp/tasks.md` task group 24
- `triage/rescan/status.go` (`BuildStatus`, `FindingClock`, `RenderStatusIssue`), `triage/rescan/page.go`, `triage/rescan/page.html.tmpl`, `triage/rescan/status_test.go` (the hold tests from `TestBuildStatus_FailedReattestationKeepsTheLastKnownClocks` on)
- Rescan run 48740732431; the status issue #479; its edit history holds the statuses of the event
