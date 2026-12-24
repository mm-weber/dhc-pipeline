**Nothing wrong was found in the evidence numbers or the mechanisms. Seven record or comment errors were found: two are ticked boxes whose criterion is not met, and one is a wrong count in three places.**

## Findings

### 1. The "seven batches" count is wrong: 51 of the 56 low findings were in the batches, not 56
- **Where:** `triage/LOG.md:6978`, `conductor/index.md:140`, `conductor/tracks/requirements-check_20261122/plan.md:6`
- **What is wrong:** all three say the 56 low findings were fixed in seven batches. The last two add "by #474 to #590".
- **Evidence:**
  - The batches hold 8 + 8 + 8 + 6 + 6 + 7 + 8 = 51 findings.
  - The status lines in `low-findings.md` give other pull requests for the remaining five: F46 (#471), F75 (#454 and #457), F78 (#456), F84 (#468) and F41 (#529).
  - The first four were merged before #474. `spec.md:481` says of F41: "fixed by #529 before the re-reading; nothing to do."
  - F88 was also partly fixed by #500, which the LOG table does not list.
- **Smallest correction:** "51 of the 56 low ones followed in seven batches; F46, F75, F78 and F84 were already fixed by #454 to #471, and F41 by #529." Add #500 to batch 4.

### 2. FR-2's first box is ticked, but the review holds no disposition for F39 to F94
- **Where:** `spec.md` FR-2, "Every finding in the review carries its disposition and the date of the owner's call"; also `plan.md:32`, "the decisions recorded in `review.md`"
- **Evidence:**
  - `review.md` has a "Disposition" line for F1 to F38 only. The F39 to F94 entries end at "Sources", with no decision and no pointer to `low-findings.md`.
  - The low decisions are in `low-findings.md`. Even there, F41, F46, F75, F78 and F84 have an empty "Decision" line.
- **Smallest correction:** add one line to `review.md` before F39 saying the dispositions are in `low-findings.md`, and that those five were closed by earlier pull requests without a separate choice. Change `plan.md:32` to name `low-findings.md`.

### 3. FR-4's second box is ticked, but the track is not listed under Completed
- **Where:** `spec.md` FR-4, "the track listed under Completed"; `conductor/tracks.md:91`
- **Evidence:** the entry was changed to `[x]` but still sits under "## Active tracks" (line 9). "## Completed tracks" starts at line 107. Several other finished tracks also sit under Active, but this criterion names the section.
- **Smallest correction:** move the block below line 107.

### 4. The `validate.yml` comment is still false after the change
- **Where:** `.github/workflows/validate.yml:246`, "The read of the one open status issue"
- **Evidence:** the commit corrected `number=` to `answer=` two lines below, but left this. `scripts/status-issue.sh` reads open and closed issues (`state=all`) and picks the month's issue. `batch2.md`, under F72, names both parts as outdated.
- **Smallest correction:** "The read of the month's status issue (open and closed issues are read)".

### 5. Two status lines claim more than the commit did
- **Where:** `low-findings.md`, the 2026-12-24 lines of F90 and F42: "The same statement left in another place is corrected by the closing pull request."
- **Evidence:**
  - **F90:** `batch1.md` names `scripts/render-verification.sh:56-57` ("the recipe the smoke test runs verbatim") and `scripts/consumer-smoke_test.sh:124, 128, 129, 174`. None was changed. The commit corrected only the manual's exit-code wording.
  - **F42:** `batch5.md` names three places. Two were corrected. `design.md:1162`, "every downstream plane reading outputs alone", was not. It is a dated "As built" note, so this one is minor.
- **Smallest correction:** change "verbatim" to "unchanged" in the script comment and the tests, and add a short correction at `design.md:1162`. Or say in the two status lines what was left.

### 6. A correction carries the wrong date
- **Where:** `.specs/dhc-catalogue-mvp/design.md:1059`, "(corrected 2026-12-18, finding F42 ...)"
- **Evidence:** this commit adds the text, on 2026-12-24. 2026-12-18 is the date of the owner's decision.
- **Smallest correction:** "corrected 2026-12-24".

### 7. Small wording errors in the rewritten ledger rows
- **Where:** `docs/live-evidence.md:99` and `:101` (rows 2.34 and 2.36) still say "the code on branch docs-findings". That code was merged as #471 on 2026-12-03.
- **Where:** `docs/live-evidence.md:100` (row 2.35) has a sentence starting in lower case, "the ordered `crane tag` write", left over from the removed opening.
- **Smallest correction:** "the code merged in #471", and "Mechanism: the ordered ...".

## Checked and right:
- **Workflows and scripts:** the changes in both workflows and both scripts are comments only. The other three comments now match the code.
- **Release legs (2.35, 2.36):** the public run data gives exactly 35 legs since #471 whose tag step ran, all successful, from run 48031948161 to run 50475631495.
- **Row 2.33:** the hardened-app times match to the second. The three cert-manager legs of the nightly started 2 to 3 seconds after their push legs ended. Only the cainjector leg went on to tag; the other two skipped the tag step.
- **Row 2.34:** five of the six legs of run 50291805897 carry the "main moved" notice, and the quoted valkey text is exact. "Unexercised" is the right status.
- **Row 2.32:** the step was green in the first run cited and in the two failed rescans, whose failures were in other steps.
- **The `defect` row:** it is 6.56, as the corrected closing paragraph says. Row 6.55 is exercised.
- **Review counts:** 162 criteria (93, 63, 2, 4), 131 findings, 1 refuted, 94 merged (4, 34, 56).
- **Low findings counts:** 30 read, 28 fixed, 2 partly, 26 already marked fixed. The four checksums match.
- **F76 and F81:** both are finished. The diagram box matches `open-cve-issues.sh filed`, and #579 did drop the "not built" sentence.
- **Other text:** the "published unless proven equal" wording, the KEV tier step in `triage/README.md` and the smoke test's exit-code wording match the code.
- **Mermaid:** the three changed labels are quoted and closed; I read them but did not render them.
- **Lints:** `lint-live-evidence.sh`, `lint-log-anchors.sh all` and `render-verification.sh --check` pass.

## Not checked:
- The test suites and the link check, so the ticked "every suite green" box is not confirmed.
- The tag-step notices of the other 21 legs; I read 14 of 35, and none held its tags.
- The removed-repositories step in the other rescans. There are 31 rescans on main in the cited range and the text says 30 were read; I did not find which one was left out.
- Job logs, registry contents, and each of the 28 "fixed" verdicts against the code again.
- FR-3's boxes, pull request by pull request.
