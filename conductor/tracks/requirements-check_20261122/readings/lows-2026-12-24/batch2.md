## F58: FIXED
Decision: A `chart.yaml` that does not parse is named and counted as not evaluated, and when the script stops before the compat loop the summary says the compat dates were not evaluated, never 0 (Req 4.10).

On main:
- **Named and counted:** `scripts/check-authenticity.sh:167-168` prints `chart.yaml does not parse; its compat review-by date was not evaluated (Req 4.10)`, records `ok: null` and counts it as not measured. Held by `scripts/check-authenticity_test.sh:158` (case 6b).
- **Early stop:** `.github/workflows/rescan.yml:603` writes `lapsed=` only if the script's closing line was printed. So a refusal at `check-authenticity.sh:57` leaves it empty.
- **Summary:** `rescan.yml:1359` and `:1361` print `compat review-by dates: not evaluated ...` for both cases. Held by rule R10, `scripts/lint-rescan-reads_test.sh:708` (case 14). The lint checks the shape of the step; it does not run this path.
- **Requirement:** 4.10 is at `.specs/dhc-catalogue-mvp/requirements.md:222`.
- **Differs:** when one chart does not parse, the summary gives no lapsed count for the other charts.
- **Outside the decision:** a `compat:` block that parses but has no `review_by` is still skipped silently (`check-authenticity.sh:172`). Req 4.10's wording ("cannot read a compat decision's review-by date") is wider than the code.

Fixed by: `4a8d51c` (#476).

Elsewhere: none.

Not checked: no test or workflow run; whether validate refuses a `compat:` block without `review_by`.

## F69: FIXED
Decision: A digest skipped today reads "attested earlier, not re-checked today" from the re-attestation record, "not attested" only when the registry shows no OpenVEX attestation, and (amendment) its findings keep their last published clocks.

On main:
- **Record carries the registry's answer:** `scripts/reattest.sh:242-244` reads `att_layers` and writes `openvex_before` into the skip line. Held by `reattest_test.sh` cases 18 and 19 (`:652`, `:711`).
- **Status reads it:** `triage/rescan/cmd/internal/inputs/inputs.go:131` (`LoadReattestRecord`) maps 1 or more to attested earlier, 0 to not attested, and -1 or absent to "not re-checked, attestation unknown". Held by `TestLoadReattestRecord` and `TestBuildStatus_EachDigestCarriesItsAttestation`.
- **Page draws it:** `triage/rescan/page.html.tmpl:36`. Held by `TestRenderDefinitionPage_DrawsTheAttestationOfEachDigest`. The old draw from `.Document` remains only for older data with no word.
- **Clocks kept:** `triage/rescan/status.go:786` and `:963`. Held by `TestBuildStatus_SkippedDigestKeepsTheLastKnownClocks` and `TestRescanStatus_ASkippedDigestKeepsItsRows`.
- **More than decided:** the fourth word for "unknown", and held rows are now marked "held since" (#526).

Fixed by: `2192365` (#480) and `b04ef80` (#481).

Elsewhere: none.

Not checked: tests not run. Ledger row 6.64 in `docs/live-evidence.md` still reads "unexercised".

## F70: FIXED
Decision: Remove the unreachable `VEXUnresolved` path, the `--vex-reports` flag, the status step's vex directory check and the summary row, and fix four stale sentences.

On main:
- **Code and flag:** no `VEXUnresolved` or `vexReports` anywhere in the living tree. `--vex-reports` appears only in a past-tense note (`design.md`, near line 576, which says it was removed) and in the task ledger (`.specs/dhc-catalogue-mvp/tasks.md:406`).
- **Status step and summary row:** no vex directory check, and no "unresolved, no VEX applied" row in the VEX compilation table.
- **`rescan.yml` comment:** `:273` now says a failed compile "writes none, and its digest is counted unscanned".
- **Manual:** "digest unresolved" and "the scan ran unsuppressed" are gone; the troubleshooting row at `docs/user-manual.md:4157` describes the new behaviour.
- **design.md:** "It fails soft" is gone; `:2414` says none of the platform manifests is scanned.
- **Tests that stay:** `TestLifecycle_PartialScanBlocksClosesAndHoldsReopens` and `TestBuildStatus_PartialScanInventsNoAbsence`. The compile failure branch itself (`rescan.yml:307`) is inline shell; rule R8 holds only the shape of the call.

Fixed by: `4a8d51c` (#476). The workflow half was #456.

Elsewhere: none.

Not checked: no Go build or tests run.

## F71: FIXED
Decision: The status, status issue and page are built for every definition, a failed digest shows "not re-attested today" with its last known clocks, and the run stays red naming it (amendment: a row last published fixed that the failed digest reports again reads undecided).

On main:
- **Built anyway:** `rescan.yml:1061` runs the previous-status step on reattest success or failure. The page job (`:1586`) is `always()`. Held by `scripts/lint-rescan-steps_test.sh` (the `status_previous` cases, about lines 106-137).
- **Digest word and clocks:** `status.go:786` and `:963`. Held by `TestBuildStatus_FailedReattestationKeepsTheLastKnownClocks` and `TestRescanStatus_AFailedDigestsDocumentIsNotRead`.
- **Amendment:** `status.go:963` (`p.Status != "fixed"`). Held by `TestBuildStatus_FixedFindingBackOnAFailedDigestIsUndecidedAndMarked`.
- **Run red and named:** `reattest.sh` still exits 1 and the workflow has no `continue-on-error`. The summary line at `rescan.yml:1390` names the digests.
- **Review follow-ups:** both merged (#481 and #483).
- **Since changed:** the status issue is now a bounded summary (#579), and the status data is on a branch.

Fixed by: `2192365` (#480), then `b04ef80` (#481) and `94edc26` (#483).

Elsewhere: none.

Not checked: tests not run.

## F72: FIXED
Decision: One status issue per UTC month, #151 closed as a legacy record, a new month opened from the previous open findings by workflow code, with Req 6.66 and 6.67 added and 6.47 reworded.

On main:
- **Lookup and publish:** `scripts/status-issue.sh` and `scripts/status-publish.sh`. The new issue is created first (`:107`), then the old one gets the note "continued in #NEW" (`:120`), the legacy title if it is #151, and is closed. Month issues keep their title. Held by `status-issue_test.sh` and `status-publish_test.sh`.
- **Open findings only:** `status.go:700` drops fixed rows on rollover. Held by `TestBuildStatus_RolloverStartsTheMonthFromThePreviousOpenFindings`.
- **Legacy step ran:** ledger row 6.66 records that run 47537932892 created #479 and closed #151 on 2026-12-05.
- **Differs:** since #579 the month's issue is a summary. The open findings are carried in the status data, not all listed in the issue.

Fixed by: `c4b6bef` (#477), later changed by #483, #485 and #579.

Elsewhere:
- `.github/workflows/validate.yml:246-249` still says "The read of the one open status issue" and `number=$(scripts/status-issue.sh ...)`. Both are outdated.
- Related staleness from #579, not this finding's statement: `scripts/check-inactive-digests.sh:11-13` and `design.md` near lines 730-731 still speak of the issue's fenced JSON as current.

Not checked: the real state of #151 and #479 on GitHub. No ordinary new-month rollover has happened yet (the next is 2027-01-01).

## F76: PARTLY
Decision: The duplicate check reads open and closed `cve` issues, every page, so a closed issue's finding is never filed again (option 2, "Docs, and dedup against closed issues too").

On main:
- **Behaviour, complete:** `rescan.yml:864` calls `open-cve-issues.sh filed`, which reads `state=all` with `--paginate`. Held by `open-cve-issues_test.sh` case 12 and `lint-rescan-reads_test.sh` case 15 (`:760`). The reopen is held by `TestLifecycle_Reopen`.
- **Docs, mostly done:** `docs/user-manual.md:1595` says "open or closed", `docs/lanes.md:1007` is right, and Req 6.65 is at `requirements.md:307`.
- **Missing:** the diagram at `docs/lanes.md:980` still reads `Dedup: the ids open cve issues carry in their hidden marker · Req 6.3`. That is false today.

Fixed by: `c4b6bef` (#477).

Elsewhere:
- `.github/workflows/rescan.yml:7-8`: "Findings that are new — not already tracked by an open `cve` issue".
- `scripts/lint-rescan-reads.sh:7`: says the open issues are read "as the id list before the reporter". Its rule R1 lower down is right.
- Minor: the Go comment in `triage/rescan/report.go`, near line 125, says "one Finding per CVE".

Not checked: tests not run.

## F80: FIXED
Decision: `design.md` says what each drill publishes, as the manual does.

On main:
- `.specs/dhc-catalogue-mvp/design.md:2847`: with `kev-outage` the run "publishes no issue set, status or page"; with `kev-synthetic` "the issue set, the status and the page publish with the KEV column from that feed".
- This matches `docs/user-manual.md:1364-1369`. The manual also says `kev-outage` applies no close or reopen; `design.md` does not repeat that.
- The old sentence "publishes attestations only" is gone.

Fixed by: `4a8d51c` (#476).

Elsewhere: none.

Not checked: I did not re-trace the workflow's `if:` chains for either drill.

## F81: PARTLY
Decision: The manual tells the catalogue page that exists apart from a fuller website that is not built (for example a page per image, or the history of the clocks).

On main:
- **Old false sentence:** gone. "A Pages dashboard, if one is ever wanted" is not in the manual.
- **Page that exists:** described at `docs/user-manual.md:2581` as "one index page, a page per definition".
- **Missing:** no living document mentions a fuller website or says it is not built. The nearest text is `user-manual.md:2601`: "They are today's picture and draw no history across days; the status branch's commits hold that."
- **History:** #476 added the distinction in two places, and `00d135d` (#579) removed both when it rewrote these sections. "One page" had become untrue then, but the "not built" statement went with it.

Fixed by: `4a8d51c` (#476), partly undone by `00d135d` (#579).

Elsewhere: `design.md:503` still ends "the status issue is the publication), Pages later". It is inside a decision record, but reads as if the page were not built.

Not checked: the deployed page itself.
