# Implementation plan: The requirements checked against the code

**Track ID:** requirements-check_20261122
**Spec:** [spec.md](./spec.md)
**Created:** 2026-11-22
**Status:** [x] complete: the reading and the review (2026-11-23), the fixes of F1 to F38 (#452 to #471) and of the 56 low findings (51 in seven batches, #474 to #590, five by other pull requests), closed on 2026-12-24

## Overview

Four phases. Phase 0 is this pull request: the track and task group 20; the owner confirms by merging. Phase 1 reads every criterion against the code and writes the review; it changes nothing else. Phase 2 puts each finding to the owner and records the dispositions. Phase 3 fixes what the owner decides, one pull request per cluster, code test-first with separate RED and GREEN agents. Phase 4 records the evidence and closes the track. Each phase ends with a read-only review by a separate agent.

## Phase 0: the track (this pull request)

- [x] **0.1 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`
- [x] **0.2 Task group 20** in `tasks.md` and its coverage note; the open item in `tasks/todo.md` points here
- [x] **0.3 The pull request**; the owner merges (merged, #437)

## Phase 1: the reading (task 20.1)

- [x] **1.1 Nine readings**, one read-only agent each, at one commit of `main`: Requirements 1, 2, 3, 4, 5, 6 (criteria 1 to 30), 6 (31 onward), 7, 9. Each gives per criterion the mechanism (`file:line`) and the verdict, and per reader document of its group the statements the code does not bear out
- [x] **1.2 The re-check**: every PARTIAL, NOT HELD and document finding read again by a second agent that has not seen the first one's reasoning, only its claim; what does not survive is dropped with its reason
- [x] **1.3 The phase-5 findings** confirmed or refuted, each by a run where one can be read (the Renovate run's log for the Actions bumps; a scratch copy of the recipe for `pipefail`)
- [x] **1.4 `review.md`** in this folder: the method, the counts against 2026-09-09, the findings numbered by requirement group; a pull request with the review alone
  - Done 2026-11-23 at commit b8f1844: nine readers and seven re-checks, every output saved raw in `readings/` with its checksum (the owner's call of 2026-11-23). 162 criteria: 93 held, 63 partial, 2 not held, 4 owner-side. 131 reader findings, 124 confirmed, 6 narrowed, 1 refuted; merged into 94 (4 high, 34 medium, 56 low); three claims no re-checker saw held out. The Renovate run's log could not be read from this machine (its storage host is outside the firewall's list), so that finding rests on the code, a reproduction on a copy, and git history. A read-only review held the synthesis against the raw files: eight tracing fixes, all taken

## Phase 2: the dispositions (task 20.2)

- [x] **2.1 Each finding put to the owner** with what it is, today's behaviour, who is affected, the options with cost and risk, and a recommendation; the owner's call recorded in `review.md` with its date
  - Done for F1 to F38 (every high and medium finding), 2026-11-23 to 2026-11-29. The owner stopped there on 2026-11-29 to execute what is decided: F39 to F94 (the 56 low findings) are plan 2.4
- [x] **2.2 The fix clusters**: the dispositions grouped into pull requests and ordered, consumer and release exposure first; this plan's phase 3 written out from them
- [x] **2.3 The pull request** with the dispositions, `kept-for-later.md` and this plan, after a read-only review; the owner merges (merged, #451)
- [x] **2.4 The 56 low findings (F39 to F94)**: decided by the owner by hand from `low-findings.md`, a sheet with each finding's options written by a separate agent, its suggestions apart in `low-findings-suggestions.md`; the decisions recorded in `low-findings.md`, which `review.md` points to, their fixes clustered after phase 3's
  - **Batch 2** (F58, F69, F70, F71, F72, F76, F80, F81; the owner's decisions of 2026-12-05; [spec](./spec.md#plan-24-batch-2-rescan-status-issue-and-page-added-2026-12-05)): Req 4.10 and 6.63 to 6.67 added and 6.47 reworded, documents first; then three pull requests, code test-first
    - [x] Documents first: the decisions ticked in low-findings.md, the spec section, the criteria and their amendment note, the ledger rows awaiting (merged with pull request A, #476)
    - [x] PR A, slice 1: F70, the unreachable `VEXUnresolved` path and the `--vex-reports` flag removed; the existing unscanned tests stay green
    - [x] PR A, slice 2: F70, the summary row "unresolved, no VEX applied" and the stale sentences (rescan.yml:233-234, manual :881 and :3108, design.md:1885-1892)
    - [x] PR A, slice 3: F80, design.md:2297 says per drill what it publishes
    - [x] PR A, slice 4: F81, the manual tells the catalogue page that exists apart from a fuller website that is not built
    - [x] PR A, slice 5: F58, a chart.yaml that does not parse is named and counted not evaluated (check-authenticity_test.sh)
    - [x] PR A, slice 6: F58, the summary prints "not evaluated" when the script never reached the compat loop, never 0 (lint-rescan-reads R10)
    - [x] PR A, slice 7: the manual's summary and troubleshooting lines, live-evidence row 4.10
    - [x] PR B, slice 8: F76, open-cve-issues.sh `filed`: every cve issue open or closed, every page, no limit
    - [x] PR B, slice 9: F76, the dedup step reads `filed` (lint-rescan-reads R1)
    - [x] PR B, slice 10: F72, status-issue.sh `<body-file> <month>`: open and closed issues, the month marker, the answers `current`, `rollover`, `none` and `close`
    - [x] PR B, slice 11: F72, the lookup's refusals: two issues for one month, the current month's issue closed, two legacy issues, a malformed month marker
    - [x] PR B, slice 12: F72, rescan-status `--month`, `--rollover` (the previous fixed rows dropped), `--previous-issue`
    - [x] PR B, slice 13: F72, the publish step creates the month's issue first, then comments on, retitles (legacy only) and closes the earlier ones (lint-rescan-reads R6)
    - [x] PR B, slice 14: the manual's status issue section, lanes.md's status lane, design.md, triage/README.md, live-evidence rows 6.47 and 6.65 to 6.67
    - [x] PR B, review round ([spec](./spec.md#pr-b-one-issue-per-finding-open-or-closed-and-the-monthly-status-issue-f76-f72)): findings 1 to 5; RED/GREEN-124 one rescan at a time (concurrency group `rescan`), RED/GREEN-125 the `legacy K` line and refusal advice without comment delimiters, RED/GREEN-126 the publish as scripts/status-publish.sh with a stub-gh test; the pins for mutants G2 and G7 in status_test.go (test only); the manual, lanes.md, design.md and live-evidence rows 6.47, 6.66, 6.67 brought to the script
    - [x] PR C, slice 15: reattest.sh writes a `failed` line on every failure path (merge, compile, OpenVEX attest)
    - [x] PR C, slice 16: F69, a skipped digest's line carries what the registry shows (`openvex_before`)
    - [x] PR C, slice 17: F69, rescan-status `--reattest-record`, `attestation` per digest, a digest with no line refused; the page draws it
    - [x] PR C, slice 18: F71, a finding only a failed digest carries keeps its last published clocks; no fix date in that repository that day
    - [x] PR C, slice 19: F71, status_previous runs after a failed re-attestation; the status refuses a missing record; the run stays red (lint-rescan-reads R6, lint-rescan-steps)
    - [x] PR C, slice 20: the manual, design.md, lanes.md and live-evidence rows 6.61, 6.63 and 6.64
    - [x] PR C, follow-up slices: RED/GREEN-134 a failed digest's document is not read, REFACTOR-134 LoadSupported no longer reads documents (LoadDocuments does, after LoadReattestRecord); RED/GREEN-135 the record guard must exit, RED/GREEN-136 its exit sits inside its `|| { ...; }` group, RED/GREEN-137 the guard line is the test and its group alone (lint-rescan-reads R6)
    - [x] PR C, review round ([spec](./spec.md#pr-c-per-digest-not-per-day-f69-f71)): findings 1 to 6 and one out of scope; findings 2 and 6 pinned (test only); RED/GREEN-138 a failed digest's new finding keeps its mark on day 2; RED/GREEN-139 an `.att` body that is not a manifest counts -1 in att_layers, so the skipped digest keeps its line and step 2 never reads an empty body as no previous document; findings 1 and 5 (with the reviewer's item 6) and the out-of-scope finding put to the owner and decided on 2026-12-06 (1: A, slice 21 below; 5: B and the out-of-scope finding: A, follow-ups below); the manual, this spec and live-evidence rows 6.63 and 6.64 brought to it
    - [x] PR C, slice 21 (review finding 1, the owner's option A of 2026-12-06): Req 6.63 amended; a finding last published fixed that a failed digest's report carries again reads undecided, marked, first seen kept (RED/GREEN-140); the manual and live-evidence row 6.63
    - [x] The first rescans after pull requests A to C (#476, #477, #480), read on 2026-12-06 (LOG 2026-12-06): rows 6.66 and 6.67 moved to exercised by runs 47537932892 (the rollover from #151 to #479) and 47668952402 (the month's issue rewritten in place); rows 4.10 and 6.63 to 6.65 stay awaiting, each its own day (a compat decision that cannot be read, a failed re-attestation, a failed scan, the lifecycle withholding its reopens while a finding whose cve issue is closed is reported)
    - [x] The first rescan after #481, #483, #484, #485 and #487: run 47811230333 of 2026-12-07, dispatched by the owner; live-evidence row 6.68 moved to exercised (LOG 2026-12-07); rows 4.10 and 6.63 to 6.65 still wait for their day
    - [x] PR D ([spec](./spec.md#pr-d-a-skipped-digest-keeps-its-rows-review-of-pr-c-the-out-of-scope-finding); review of PR C, out-of-scope finding, the owner's option A of 2026-12-06), slice 21a: Req 6.64 amended, the clocks of a digest not scanned completely are the last published ones
    - [x] PR D, slice 22: a finding carried only by digests the record does not call attested, failed or skipped, keeps its previous row
    - [x] PR D, slice 23: the pins (a new finding marked, a returned fix undecided, a finding also on a re-attested digest, no fix date, the record's skip line at the command level)
    - [x] PR D, slice 24: refactor, the record's words as constants in one place
    - [x] PR D, slice 25: the manual, design.md, lanes.md and live-evidence row 6.64
    - [x] PR D, review round ([spec](./spec.md#pr-d-a-skipped-digest-keeps-its-rows-review-of-pr-c-the-out-of-scope-finding)): finding 1 pinned (test only); RED/GREEN-142 a carried row keeps its mark while its repository is not looked at completely; RED/GREEN-143 a returned fix keeps its published first seen on a rollover; RED/GREEN-144 a skipped digest's document is not read; two points not taken, named in the spec for the owner
    - [x] PR E ([spec](./spec.md#pr-e-the-guard-is-run-not-read-and-a-returned-fix-keeps-its-first-seen-on-a-rollover-reviews-of-pr-c-and-pr-d); review of PR C, finding 5 and item 6, the owner's option B, and review of PR D, the first point for the owner, option A, both of 2026-12-06), slice 26: Req 6.66 amended, a returned fix reads a first seen no later than the published one on the run that opens a month's issue
    - [x] PR E, slice 27: a finding last published fixed that a re-attested digest carries again on a rollover keeps the published first seen (RED/GREEN-145)
    - [x] PR E, slice 28: lint-rescan-reads runs the status step's lines through the guard with no record, an empty record and a record (RED/GREEN-146); those lines read no variable but OUT and the loop's own, and name no env: name, with or without a dollar sign (RED/GREEN-147, 148)
    - [x] PR E, slice 29: the pins, cases 33 to 64 of lint-rescan-reads_test.sh (102 mutants of rule R6's runs: 47 killed before, 90 after; the 12 left named in the spec)
    - [x] PR E, slice 30: refactor, `exits_inside_group` leaves the lint (REFACTOR-146; cases 17 to 19 keep verdicts and needles)
    - [x] PR E, slice 31: the summary step outlives a cut-off record line and says so; the lint runs the summary's block (RED/GREEN-149)
    - [x] PR E, slice 32: the summary's names come from the record, in place of the words-only rule (RED/GREEN-150); on an ordinary day the summary says neither a failed digest nor a cut record (RED/GREEN-151)
    - [x] PR E, slice 33: the manual, design.md and the ledger
    - [x] PR E, review round ([spec](./spec.md#pr-e-the-guard-is-run-not-read-and-a-returned-fix-keeps-its-first-seen-on-a-rollover-reviews-of-pr-c-and-pr-d)): nothing blocking; RED/GREEN-152 a fixed row without a package on a rollover, 153 the rollover line leaves other days alone, 154 the note on the line naming the digests (the notes reworded), 155 the ordinary-day record with unchanged and skipped lines, 156 only GITHUB_STEP_SUMMARY counts, 157 the last test of the record, 158 one caller of rescan-status, 159 a missing tool named, 160 a run that does not end; Go pins for findings 5 and 6; one finding outside the pull request put to the owner
    - [x] PR F ([spec](./spec.md#pr-f-the-lifecycles-read-of-the-record-fails-by-name-review-of-pr-e-finding-16); review of PR E, finding 16, the owner's option B of 2026-12-06), slice 34: step lifecycle_apply's read of the re-attestation record fails by name on a line jq cannot read; the lint runs the lines (RED/GREEN-161)
    - [x] PR F, slice 35: the manual and ledger row 6.63; review round ([spec](./spec.md#pr-f-the-lifecycles-read-of-the-record-fails-by-name-review-of-pr-e-finding-16)): nothing blocking; RED/GREEN-162 no gh call before the read (the lint ran such a line itself), the message's words, pins from case 67 on
    - [x] PR G ([spec](./spec.md#pr-g-every-earlier-month-linked-and-a-removed-repositorys-rows-stay-behind-the-owners-answers-of-2026-12-06); the owner's answers of 2026-12-06: the closed monthly issues are the log, and a removed list), documents first: Req 6.66 amended, Req 6.68 added, ledger row 6.68
    - [x] PR G, slice 36: a removed repository's open row reads removed and leaves the numbers (RED/GREEN-163)
    - [x] PR G, slice 37: a new month leaves removed rows behind (RED/GREEN-164)
    - [x] PR G, slice 38: the issue lists them apart, folded (RED/GREEN-165)
    - [x] PR G, slice 39: the page leaves them out (RED/GREEN-166)
    - [x] PR G, slice 40: definition-lib's removed_unpublished (RED/GREEN-167)
    - [x] PR G, slice 41: rescan-status takes the list (RED/GREEN-168), an unreadable file named (slice 169, a test shown to fail without the check)
    - [x] PR G, slice 42: the workflow hands it over, held by rule R6 (RED/GREEN-170); the step's set -e line before the list is written (RED/GREEN-173)
    - [x] PR G, slice 43: every earlier month on one line (RED/GREEN-171)
    - [x] PR G, slice 44: the line is kept through the month (RED/GREEN-172)
    - [x] PR G, slice 45: the manual, design.md, lanes.md and the ledger
    - [x] PR G, review round ([spec](./spec.md#pr-g-every-earlier-month-linked-and-a-removed-repositorys-rows-stay-behind-the-owners-answers-of-2026-12-06)): nothing blocking; RED/GREEN-174 a row that read removed is a finding again once its repository left the list, RED/GREEN-175 no other command of the step names the removed list's file, pins for the lint's set -e rule and the whole-name match, help texts and the manual's wording; RED/GREEN-176 the line of earlier months written from the list (the owner's decision B of 2026-12-06); one finding not taken (the owner's decision A), named in the spec
    - [x] PR H ([spec](./spec.md#pr-h-a-removed-row-that-was-never-decided-says-so-the-owners-decision-b-of-2026-12-06); the owner's decision B of 2026-12-06 on the live page), slice 46: in the list of removed rows a row never decided reads "undecided when removed" (RED/GREEN-177)
    - [x] PR H, slice 47: the manual; review round ([spec](./spec.md#pr-h-a-removed-row-that-was-never-decided-says-so-the-owners-decision-b-of-2026-12-06)): nothing blocking; pins for a row without a record and for the links' order and escaping (test only); the spec says what replaces PR G's note and why Req 6.47 holds; one finding not taken, one as on main (the owner's decision A of 2026-12-07 on both)
    - [x] PR I ([spec](./spec.md#pr-i-the-signature-check-is-retried-when-the-registry-cannot-be-read-review-f29-req-75); found 2026-12-07, the npm registry answering "OK" where JSON belongs), slice 48: scripts/npm-audit-signatures.sh returns npm's verdict, a refused signature never retried (RED/GREEN-178)
    - [x] PR I, slice 49: a registry read failure is retried by the one retry rule (RED/GREEN-179)
    - [x] PR I, slice 50: still unread, it fails by name (RED/GREEN-180)
    - [x] PR I, slice 51: validate.yml calls the script, lint-pins counts it as the audit (RED/GREEN-181)
    - [x] PR I, slice 52: the manual and CONVENTIONS.md; review round ([spec](./spec.md#pr-i-the-signature-check-is-retried-when-the-registry-cannot-be-read-review-f29-req-75)): nothing blocking; RED/GREEN-182 a retry reads the registry afresh (an empty npm cache per retry), 183 a verdict beside a read error is not retried, 184 npm's own timeouts and an unreachable host join the list, 185 the script's lines always start a line, 186 and 187 only the repository's own script counts for the lint; pins for the exit paths; one finding as on main put to the owner, one not taken
  - **Batch 3** (F64, F65, F66, F67, F68, F73, F74, F77; the owner's decisions of 2026-12-10; [spec](./spec.md#plan-24-batch-3-triage-and-exceptions-added-2026-12-10)): Req 6.5 and 6.25 reworded and 6.70 added, documents first; then pull request A, code test-first; F67 in a track of its own (`go-function-presence_20261210`, #511)
    - [x] Documents first: the decisions ticked in low-findings.md with a status line for each of the 36, the readings of 2026-12-08 to 2026-12-10 under `readings/lows-2026-12-08/`, the spec section, the criteria and their amendment note, ledger rows 6.5, 6.25 and 6.70; F77, F74 and F73 corrected in the documents, F64's naming rule in triage/README.md; three leftovers of #495 (#512, merged 2026-12-10)
    - [x] PR A, slice 53: F65, scan-image.sh starts Trivy with `--config ''` and an explicit ignore file, the exceptions file or none (RED/GREEN-188)
    - [x] PR A, slice 54: F65, vex-consumer.sh the same, with no ignore file (RED/GREEN-189); with `--ignore-policy ''` too, measured before this slice ran ([spec](./spec.md#pull-request-a-the-code-f65-f68-f66-f64))
    - [x] PR A, slice 55: F65, `TRIVY_CONFIG`, `TRIVY_IGNOREFILE` and `--ignore-policy` measured on Trivy 0.77.0; a route still open gets its own test and flag (RED/GREEN-190 if needed): `TRIVY_IGNORE_POLICY` was open, scan-image.sh passes `--ignore-policy ''` (RED/GREEN-190)
    - [x] PR A, slice 56: F68, the exception lint refuses two entries in one file with one id and one statement, naming both (RED/GREEN-191)
    - [x] PR A, slice 57: F66, the section a not-in-execute-path statement cites names its CVE id or an alias (RED/GREEN-192, and 192b for the alias)
    - [x] PR A, slice 58: F64, the cve issue's checkbox asks the fix pull request to name the issue, with no closing keyword (RED/GREEN-193)
    - [x] PR A, slice 59: the documents of the code, ledger rows 6.25 and 6.70 to the code, a review round (#536, merged 2026-12-16)
    - [x] The owner's decision B of 2026-12-15 on review finding 2 of PR A ([spec](./spec.md#pull-request-a-the-owners-decision-b-of-2026-12-15-review-finding-2)): Req 6.70 reworded, documents first (#539, merged 2026-12-16)
    - [x] PR A, slice 60: F65, scan-image.sh refuses a Trivy environment variable other than the database's address, naming it (RED/GREEN-196, 196b)
    - [x] PR A, slice 61: F65, vex-consumer.sh the same (RED/GREEN-197)
    - [x] PR A, slice 62: a drill, `TRIVY_SKIP_DIRS` on build.yml's scan step, the build red naming it; the next commit removes it
    - [x] The owner's answer of 2026-12-16 on the second review of PR A: the conversion of a scan report too, Req 6.70 widened, documents first (#539)
    - [x] PR A, slice 63: F65, scripts/convert-vuln-report.sh converts a report with the four flags and the refusal (RED/GREEN-204 onwards)
    - [x] PR A, slice 64: F65, scripts/reattest.sh converts through it
    - [x] PR A, slice 65: F65, build.yml's release attestation converts through it
    - [x] PR A, slice 66: one reader of Trivy's environment for the scan, the consumer check and the conversion
    - [x] The owner's answers of 2026-12-16 on the points PR A left open ([spec](./spec.md#pull-request-b-the-owners-answers-of-2026-12-16)): Req 7.10 widened, documents first (#544, merged 2026-12-16)
    - [x] PR B, slice 67: F65, the consumer smoke runs the check of Trivy's environment before the published recipe (RED/GREEN-209, #545)
    - [x] PR B, slice 68: F65, the workflow lint refuses a steering variable in a job's or a step's env block, in run text and in a write to $GITHUB_ENV (RED/GREEN-210 onwards, #545)
    - [x] PR B, slice 69: the drills, the documents, the ledger rows 6.70 and 7.10, a review round (#545, merged 2026-12-17)
  - **Batch 4** (F43, F49, F54, F55, F79, F88; the owner's decisions of 2026-12-18; [spec](./spec.md#plan-24-batch-4-manual-and-lanes-added-2026-12-18)): documents only, no requirement changes; F54, F55, F79 and F49 by option 1, F43 and F88 by option 2 (F88 with the step renamed "workflow settings vs policy file (Req 7.10)"); one pull request, since clusters 3.6 and 3.13 are merged
    - [x] The re-reading of batches 4 to 7 against b68ecea3, `readings/lows-2026-12-18/`
    - [x] Documents: F54, F55, F79, F49, F43 (option 2), F88 (option 2) in one pull request (#565, merged 2026-12-18)
  - **Batch 5** (F42, F50, F51, F59, F63, F87, the owner's decisions of 2026-12-18, and F41, fixed by #529 before the re-reading; [spec](./spec.md#plan-24-batch-5-design-and-conventions-added-2026-12-18)): documents only, no requirement changes, the one code file a comment (`test/e2e/doc.go`); F42, F51, F87, F59 and F63 by option 1, F50 by option 2 (an "as built, corrected" note under Decision 6); one pull request, since cluster 3.15 is merged
    - [x] F41: fixed by #529 before the re-reading
    - [x] Documents: F42, F50 (option 2), F51, F87, F59, F63 in one pull request (#568, merged 2026-12-19)
  - **Batch 6** (F45, F47, F48, F57, F62, F85, F86; the owner's decisions of 2026-12-21; [spec](./spec.md#plan-24-batch-6-workflow-and-release-added-2026-12-21)): Req 2.16, 7.6, 7.7 and 7.10 reworded; three pull requests: the documents first, then the code, test-first, then a small follow-up for F57 (slice 79); F45 by option 2, the others by option 1; F85 documents only
    - [x] Documents first: the decisions ticked in low-findings.md, the spec section, the criteria and their amendment note, ledger rows 2.16, 7.6, 7.7 and 7.10 (#575, merged 2026-12-21)
    - [x] Slice 70: F47, the rescan's switch step reads each switch into a variable first, the shape held by lint-rescan-reads.sh (#577)
    - [x] Slice 71: F48, lint-release-steps.sh refuses `continue-on-error` on every step after the release-time scan (#577)
    - [x] Slice 72: F48, the same on the scan itself (`relscan`) (#577)
    - [x] Slice 72b: F48, the same on the release's start-up check (`smokerel`) (#577)
    - [x] Slice 73: F45, package-set-diff.sh names every platform whose list cannot be read and shows the difference of the readable ones (#577)
    - [x] Slice 74: F45, differing platform sets: both sets named, and the platforms both sides have still compared, an unreadable one named with its own reason (#577)
    - [x] Slice 74b: F45, an attested list that verifies but holds no package list counts as one that cannot be read (added 2026-12-21) (#577)
    - [x] Slice 74c: F45, an attested package list with an entry that cannot be read (a number, say) counts as one that cannot be read, where it stopped the script with an error (added 2026-12-21, the code review's S1) (#577)
    - [x] Slice 75: F86, a drill option without a `triage.drills` address fails validation by name (#577)
    - [x] Slice 76: F86, a `triage.drills` address without a drill option fails the same way (#577)
    - [x] Slice 76b: F86, an address named `none` under `triage.drills` is refused, although `none` is an option of the input (added 2026-12-21, the code review's S4) (#577)
    - [x] Slice 77: F62, `test/go.mod` and `test/go.sum` in e2e.yml's harness pattern; F57, `crds.enabled: true` in cert-manager's overlay with its README row; the e2e keeps its extra argument here (slice 79 removes it) (#577)
    - [x] Drill for F86, on the code pull request before it merges: commit 8949dd67 deleted `kev-synthetic` from `triage.drills`, validate run 50828021606 went red naming it (2026-12-21), commit 6d77f094 restored it; recorded in ledger rows 7.7 and 7.10, LOG 2026-12-21 (#577)
    - [x] Slice 78: the documents of the code, the ledger, a review round (#577)
    - [x] Slice 79: F57, the follow-up pull request, once the code is on main (the upgrade test installs main's overlay first, which then has the key): the cert-manager e2e loses its `ExtraArgs`, and chart/cert-manager/README.md says so, a change under chart/cert-manager/ that makes the cert-manager e2e run; the fields `ExtraArgs` and `install.Spec.Extra`, which nothing else used, go too (#578)
  - **Batch 7** (F39, F40, F44, F56, F61, F82, F83, F89; the owner's decisions of 2026-12-24; [spec](./spec.md#plan-24-batch-7-lint-gaps-added-2026-12-24)): Req 1.6, 4.5, 5.9, 5.10, 7.2 and 9.18 reworded, 7.17 added; two pull requests, the documents first, then the code, test-first; F82 by option 3, documents only, F83 and F89 by option 1, the others by option 2
    - [x] The eight findings run again or read against main 64aaa4b0, 2026-12-24
    - [x] Documents first: the decisions ticked in low-findings.md, the spec section, the criteria and their amendment note, the ledger rows, F82's reasons in `.yamllint.yaml` and docs/lanes.md (#588)
    - [x] Slice 80: F40, lint-pins.sh requires the frontend's name (#590)
    - [x] Slice 81: F44, exactly three tags; slice 81b, their order (#590)
    - [x] Slice 82: F56, the schema takes an https address for `compat.issue` (#590)
    - [x] Slice 83: F61, a none proof's reason of more than one line is refused; after the review a chart proof's too (#590)
    - [x] Slice 84: F83, a permissions block written as one word is named, in a workflow and in a job, and in their declarations (#590)
    - [x] Slice 85: F89, lint-log-anchors.sh passes over fenced lines; slice 85b, lint-live-evidence.sh the same; slice 85c, inline code of three backticks opens no block (#590)
    - [x] Slice 86: F39, the new lint lint-validate-steps.sh; slice 86b, its guards; slice 86c, a lost checkout id fails safe; slice 86d, the condition on every step of validate.yml (#590)
    - [x] Drill for F39, on the code pull request before it merges: commit 252129ed made six faults, one for each of the others too, validate run 51606880051 named them all and skipped no step (2026-12-24), commit c9e53213 undid them; recorded in ledger rows 1.6, 4.5, 5.10, 7.4, 7.10, 7.17 and 9.18, LOG 2026-12-24 (#590)
    - [x] Slice 87: the documents of the code, the ledger, a review round, its findings fixed test first (#590)

## Phase 3: the fixes (task 20.3)

One cluster per pull request, in this order: consumer exposure first, then what the release and the rescan decide, then the supply chain, then the checks on the documents. Each: code test-first (one behaviour per slice, a failing test by one agent committed before the code by another), the documents and `docs/lanes.md` in the same pull request, the ledger rows whose mechanism changed brought up to date; each ends with a read-only review. The slice counts are the dispositions' estimates.

- [x] **3.1 VEX scoping** (F1): a statement naming subcomponents covers only those packages (merged, #452)
- [x] **3.2 Consumer verification** (F11, F37): the rendered recipe under `set -euo pipefail`, the smoke test running it as published; Req 9.19 per level, the L1 step in "How to verify it", the claim following the provenance mode (merged, #453)
- [x] **3.3 Rescan reads fail closed** (F3, F9, F24): the previous OpenVEX document, the open-issue map, an unscanned platform manifest; the reads retry and then fail by name, an unscanned manifest is counted and fails the run in a final step (merged, #454)
- [x] **3.4 Status issue and page** (F4, F27): the lookup's retries and the duplicate check; generated_at a full UTC timestamp (merged, #456)
- [x] **3.5 e2e coverage** (F2): TestMain fails on a selected component with no spec (merged, #455)
- [x] **3.6 KEV and EPSS** (F18, F19, F26): the KEV shape rule and fatal unreadable file in both readers, the EPSS retry and "unavailable", the fill-in step for both cells (merged, #457)
- [x] **3.7 Definition identity** (F25): one crane helper reading the provenance's definition directory, for rescan.yml and reattest.sh (merged, #458)
- [x] **3.8 Base-branch diffs** (#459, #461, merged 2026-12-02) (F8, F23): the shared base-diff step; the `removed:` list, its daily tag listing (every page) and the `served_by: upstream` mark for a fork; published VEX claims kept exactly as they are, a version bump appends a claim for the new tag
  - The pull request after #459 (F23, the owner's decisions of 2026-12-01): corrections by a later `under_investigation` (Req 6.39 amended), no new claim at a floating tag (Req 6.20)
- [x] **3.9 Scan evidence** (F21, F22, F33, F34): a tool that did not run or a block not written fails by name, on the PR leg, in the rescan and in the smoke test; govulncheck's findings never gate, a divergence gates only under `consumers.gating`; ELF candidates; the govulncheck JSON uploaded and the evidence kind on every not-in-execute-path entry; the tier check's gate mode refuses an unreadable report by name (owner, 2026-12-01: 1A) (merged, #463)
  - Branch scan-evidence (2026-12-02): F21, F33, F34 and 1A in code and documents; F22 in code and documents: the govulncheck JSON uploaded, the evidence kind (`govulncheck`, `function-table`, `structural`) refused when missing by `lint-log-anchors.sh`, the six existing entries named by one new LOG entry (owner, 2026-12-02: option A)
- [x] **3.10 Chart pins and pod security** (F15, F16): exact versions with the archive's sha256; `validate.podSecurity` restricted at a pinned version (merged, #464)
  - Branch chart-pins (2026-12-02): F15 and F16 in code and documents, slices RED/GREEN-41 to 45; the exact version (one optional leading v) and the required `upstream.sha256`, the archive checked by render-chart.sh and the e2e installer (the upgrade base installed unchecked), Renovate moving the sha256 with the version; require-nonroot at restricted v1.32; Req 4.6 reworded
- [x] **3.11 Review-by dates** (F17, F20): the 92-day ceiling and no future decided_at in lint-compat; lint-accepted-risk's exit 2 and the daily step without `|| true`. The valkey record's review_by is 2026-12-24, inside this phase (merged, #465)
  - Branch review-by (2026-12-02): F17 and F20 in code and documents, slices RED/GREEN-48 and 49; `compat_ceiling: 92d` and no future `decided_at` in lint-compat (found while probing: within the 92 days a lapsed `review_by` could be moved alone, written into review.md; closed the same day by the base comparison in validate's F8 step, the owner's option B of 2026-12-02, slices RED/GREEN-50 to 52); lint-accepted-risk's exit 2, the daily step without `|| true` and the status step requiring the closing line; Req 4.8 reworded
- [x] **3.12 Definition lints** (F5, F6, F7): definitions read as YAML, `uses:` and `vars:` references, source pin shapes per authenticity class, /main in either style (merged, #466)
  - Branch definition-lints (2026-12-02): F5, F6 and F7 in code and documents, slices RED/GREEN-54 to 59, and the review follow-ups RED/GREEN-60 to 63 (git pins from the parsed YAML, `*_REFERENCE`/`*_IMAGE` vars and dhi.io in any spelling, the tarball's `sha256sum -c` step and the `path:` every download carries); `uses:` and image-reference `vars:` values read as YAML, flow style included; `git+` version refs and 40-hex commit checksums; the tarball url's `${target.arch}` and both 64-hex pins, verify-arch-pins.sh failing on nothing to verify for that class; /main in either style; the anatomy sketches in block style, CONVENTIONS.md's tarball url example corrected
- [x] **3.13 Renovate** (F12, F13, F14): the refresh rule limited to `image/**`; golang-version under the release age, the exemptions written into Req 3.7; the alert-read check and the actions-alert issues. Unblocks #441, #442 and the other Actions bumps (merged, #467)
  - Branch renovate-fixes (2026-12-03): F12, F13 and F14 in code and documents, slices RED/GREEN-64 to 68; `matchFileNames: ["image/**"]` on the refresh rule; golang-version aged, the datasources that wait pinned by a fixture; the alert-read check after each Renovate run (RENOVATE_TOKEN) and the rescan's actions-alert issues (the workflow token through `vulnerability-alerts: read`, documented by GitHub since 2026-04-23, measured by the first rescan run; RED/GREEN-70), the token on curl's stdin, a rate limit named as one; Req 3.7 and 3.14 amended (2026-12-03); the manual's token row lists every permission; M25 updated
- [x] **3.14 Pins and the trust table** (F29, F30, F36): the validator's lockfile and `npm audit signatures`; BuildKit, binfmt, Go and the bot image pinned and linted; the table's rows and the dependency-to-row lint (merged, #468)
  - Branch pins-trust (2026-12-03): F29, F30 and F36 in code and documents, slices RED/GREEN-71 to 78; `npm ci` from test/renovate/package-lock.json and `npm audit signatures`; BuildKit and binfmt by digest; Go through the go.mod toolchain line and GOTOOLCHAIN, setup-go bootstrapping from the go line, the rescan tool in its own job go-rescan; the Renovate bot image by digest at the lockfile's version, dated on Docker Hub; a Renovate rule per pin; `feeds:` in catalogue-policy.yaml, the trust table's feed and grouped rows, lint-trust-table.sh in validate; Req 7.5 amended (2026-12-03); the review of the work (2026-12-03), slices RED/GREEN-79 to 82 and the anchor test d0bc1b5: `GOTOOLCHAIN` written back after setup-go, the validator's npm deps re-enabled (the lockFiles fallback), the parse and evasion gaps of lint-pins and lint-trust-table, registry:2 and the probe image in the trust table; `npm audit signatures` measured by the first CI run (the Sigstore TUF host is firewalled locally)
- [x] **3.15 Conventions checked** (F28): the mechanical conventions in CI, each rule marked checked or held at review (merged, #469)
  - Branch conventions-checked (2026-12-03): F28 in code and documents, slices RED/GREEN-84, 85 and 87 to 90; alpine-only, the full release tag shape, the ldflags stamp and `.version` annotations, and adapted chart directories limited to chart.yaml, README.md and config/values-hardened.yaml, all in lint-pins.sh; check-pr-body.sh (TL;DR and a `Req N.N` or `F<n>` id, renovate[bot] exempt); lint-conventions.sh keeping every CONVENTIONS.md rule marked, 50 with a check and 15 held at review; the modification notice held at review (nothing marks a derived definition yet, the owner decides later); Req 7.4 amended (2026-12-03)
  - The review round (2026-12-03), slices RED/GREEN-91 to 96: no author exempt, Renovate bodies through a `prHeader` naming Req 3.2 (Renovate opens its pull requests as mm-weber with the owner's token); comments, fenced and inline code ignored by the PR body check, which runs in its own workflow pr-body.yml (`PR body` in the committed ruleset, applied live by the owner before merge); alpine-only as an allowlist, one release per definition; the stamp reading and the chart directories tightened; lint-conventions refuses a `Check:` naming no check; the governance rule held at review (the daily rescan detects drift); 67 rules, 53 with a check, 14 held at review
- [x] **3.16 The ledger and the ruleset** (F31, F32): the ledger lint's kinds and LOG citations, the backfill; `governance:` and lint-governance-policy.sh (merged, #470)
  - Branch ledger-ruleset (2026-12-03): F31 and F32 in code and documents, slices RED/GREEN-97 to 99; `governance:` with the seven checks and seven rule types, lint-governance-policy.sh in validate; the unexercised kinds (`harms consumers:`, `awaiting:`) and `--cut` in task 12.1; every exercised or defect row citing a LOG heading through lint-log-anchors.sh's `resolve` mode, the 97 rows cited (59 existing entries, 12 the seeding entry, 26 the re-read entry LOG 2026-12-03, owner's decision A); corrections from the re-read: 5.1 to 5.4 and 1.4 on the green e2e run, 2.5, 6.17 unexercised awaiting a drill, 7.10's dispatch-input half not live; SECURITY.md, lanes.md, the rulesets README, CONVENTIONS.md and the manual
- [x] **3.17 Documents** (F10, F35, F38): Req 2.5 reworded; the seven register rows and the template line; Req 9.21 narrowed (merged, #471)
  - Branch docs-findings (2026-12-03): F10, F35 and F38 in documents; Req 2.5 "from that image's leg" and Req 9.21 "the design decision where it rests on one", each with an amendment note (2026-12-03); build.yml's header comment, the manual's release path and live-evidence rows 2.5 and 9.21 to match; register rows M28 to M33 and M9 widened to from-source minors; the pull request template's human-step line; the manual and lanes.md citing the new rows
  - **3.17b The tag step** (F10; Req 2.33 to 2.36, the owner's go of 2026-12-03, inside #471; [spec](./spec.md#cluster-317b-the-tag-step-added-2026-12-03)): the criteria, the amendment note, the ledger rows and the wording of the risk (a tag on another signed build, not an unsigned digest) in documents first, then:
    - [x] Documents first: the criteria, the amendment note, the ledger rows (spec commit 74f7c38)
    - [x] Slice 1: the tip check in `scripts/apply-tags.sh`, a stale commit moves no tag and names the skip in the summary (RED/GREEN-103)
    - [x] Slice 2: the ordered crane copy, full version, major.minor, major, each read back before the next (RED/GREEN-102)
    - [x] Slice 3: a read-back elsewhere stops the copies and fails naming the tag, the digest read and the signed digest (RED/GREEN-102)
    - [x] Slice 4: build.yml's tag step calls the script, its wiring held by lint-release-steps.sh (RED/GREEN-104)
    - [x] Slice 5: a per-definition concurrency group on the release job, held by a check (RED/GREEN-104); a pull request's legs keyed apart, never waiting on a release (RED/GREEN-105)
    - [x] Slice 6: the manual, docs/lanes.md and live-evidence rows 2.33 to 2.36 brought to the code
    - [x] The review round (2026-12-03): F4 to F7, apply-tags.sh refuses a TAGS line outside IMAGE's repository, no crane copy (RED/GREEN-106); F1, F3, F9, `queue: max` and the lint's tighter refusals (RED/GREEN-107); Req 2.34 reworded by the owner's decision B, a skip only when a newer commit on main changes this definition, read from GitHub's compare through `push_selection` (RED/GREEN-108, test dd86403); the manual, lanes.md, this spec, review.md F10 and live-evidence rows 2.33 to 2.36 brought to it
    - [x] Slice 7: no tag moves back to an older build, the build commit of each tag's digest read from BuildKit's provenance record and ordered by GitHub's compare (RED/GREEN-109, 5a9681d, 72fb598); the manual, lanes.md, this spec, review.md F10 and live-evidence row 2.34 brought to it
    - [x] Slice 8: a later run of the same commit holds the tags, run ids compared as numbers, a missing run id treated as older with a warning, an unreadable build record moves no tag and fails the leg, `GITHUB_RUN_ID` required (RED/GREEN-110, 7e27a77, 105f3a6, the test b80e4b6); the manual, lanes.md, the 2.33 to 2.36 amendment note, this spec, review.md F10 and live-evidence row 2.34 brought to it
    - [x] The first release runs after #471 read on 2026-12-24, 35 legs from 2026-12-08 on: live-evidence rows 2.33 and 2.35 exercised; 2.34 and 2.36 stay awaiting, each a release that must hold or stop its tags

## Phase 4: the evidence (task 20.4)

- [x] **4.1** The LOG entry, the ledger, task group 20 ticked, this track closed

## Final verification

- [x] Every FR's acceptance criteria met
- [x] The link check, `render-verification.sh --check`, `lint-live-evidence.sh`, `lint-log-anchors.sh` and every suite green
