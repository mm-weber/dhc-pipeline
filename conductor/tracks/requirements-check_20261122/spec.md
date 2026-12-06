# Track specification: The requirements checked against the code

## Overview

**Track ID:** requirements-check_20261122
**Type:** chore
**Priority:** high (the successor is seeded from this repository, task 12.1; what it inherits should do what the requirements say)
**Created:** 2026-11-22
**Author:** the owner, drafted by the agent
**Spec source:** the owner's call of 2026-11-21 (the requirements kept as written, and checked against the code in a track of its own, right after the documentation track); the open item in `tasks/todo.md`; the method of the review of 2026-09-09 (`docs/archive/reviews/2026-09-09-requirements-vs-implementation-review.md`), which task group 15 disposed of

### Description

`.specs/dhc-catalogue-mvp/requirements.md` holds 162 live criteria (Requirements 1 to 7 and 9; 8 retired). The last full check of them against the code was the review of 2026-09-09, at 147 criteria; since then task groups 16 to 19 added or amended about twenty, and the code moved under every lane. The ledger (`docs/live-evidence.md`) records that each criterion was once seen working; it does not say that the code still does what the sentence says today.

Drawing the lanes from the code (the documentation track, phase 5, 2026-11-22) already found places where it does not: among them a Renovate rule that keeps GitHub Actions bumps from ever opening, a published verify recipe whose failed checks exit 0, a tag step that moves every tag before it checks any, and a switch step in the rescan that cannot fail. They are listed under the open item in `tasks/todo.md`, read in the code but not yet in a run.

This track reads every criterion against the code once more, lists what it finds with the evidence, puts each finding to the owner as a decision, and fixes what the owner decides, one pull request per fix, code test-first. It changes no requirement unless the owner decides a sentence is what is wrong.

## Functional requirements (EARS)

The subject names follow design.md: the Repository (its maintainer), the CI Pipeline.

### FR-1: Every criterion read against the code

THE Repository SHALL hold a review, in this track's folder, that gives for every live criterion of `requirements.md` the mechanism that implements it (`file:line` at a named commit) and one verdict: HELD (implemented and enforced), PARTIAL (implemented with a stated gap), NOT HELD (no mechanism found) or OWNER-SIDE (live GitHub or registry state the files cannot show, with the daily check that asserts it named); WHERE a reader document (README, SECURITY.md, the manual, CONVENTIONS.md, `triage/README.md`, design.md, `docs/lanes.md`) states a behaviour the code does not have, THE review SHALL list it as a document finding beside the criterion it touches.

**Acceptance criteria:**

- [ ] One reading per requirement group (Requirement 6 in two halves), each by a separate read-only agent, from the files on disk: comments, ticked boxes and design prose are claims, the code is the evidence; a lint's or script's negative path probed against a mutated copy in a scratch directory, never against the tree
- [ ] Every PARTIAL and NOT HELD verdict, and every document finding, re-checked by a second, independent reader before it enters the review; a verdict that does not survive is dropped with its reason
- [ ] The findings of the documentation track's phase 5 (the open item in `tasks/todo.md`) each confirmed or refuted in the review, by a run where one can be read
- [ ] The review states its counts (HELD, PARTIAL, NOT HELD, OWNER-SIDE; document findings) and compares them with the review of 2026-09-09

### FR-2: Each finding a decision of the owner

WHEN the review lists a finding THE Repository SHALL record the owner's disposition of it: fix the code, fix the document, amend the requirement (with the dated paragraph requirements.md uses), or keep it as it is with the reason; a finding is put to the owner with what it is, what happens today, who is affected, the options with their cost and risk, and a recommendation.

**Acceptance criteria:**

- [ ] Every finding in the review carries its disposition and the date of the owner's call
- [ ] The dispositions grouped into fix clusters, each cluster one pull request, ordered by what a consumer or a release is exposed to first

### FR-3: The fixes

WHEN a disposition is to fix the code THE Repository SHALL fix it test-first, a failing test by one agent and the code by another, one behaviour per slice, in the pull request of its cluster; WHEN a disposition is to fix a document or amend a requirement THE Repository SHALL do it in the same pull request as the code it describes, or in a documentation pull request of its own when no code changes.

**Acceptance criteria:**

- [ ] Each cluster merged by the owner, its pull request naming the findings it closes (never with a closing keyword before an issue number)
- [ ] `docs/lanes.md` changed in the pull request that changes a lane (Req 9.21); its "open item" notes removed as their code is fixed
- [ ] A ledger row whose mechanism changed brought up to date in the same pull request

### FR-4: The evidence (Req 7.11)

THE Repository SHALL record the reading and its outcome in `triage/LOG.md` and the ledger, and close this track before task 12.1 seeds the successor.

**Acceptance criteria:**

- [ ] The LOG entry: the counts, the clusters and their pull requests, what was kept and why
- [ ] `scripts/lint-live-evidence.sh .` green; the track listed under Completed

## Cluster 3.17b: the tag step (added 2026-12-03)

The owner's go of 2026-12-03 (finding F10, inside pull request #471): four new criteria, Req 2.33 to 2.36, with an amendment note in `requirements.md`; documents first, the code in later slices.

**The problem.** build.yml's step "apply definition-derived tags" moves every tag of a leg in one `docker buildx imagetools create` call, the aliases first in image.yaml's order (valkey: `9-alpine3.23`, `9.1-alpine3.23`, `9.1.3-alpine3.23`), and only then reads them back. build.yml has no concurrency group, so the nightly, a push to main, a dispatch and a re-run can tag one definition at the same time; the re-run on 2026-10-20 of nightly 39402331027, on its original commit, moved all 21 tags. The copy is byte for byte, so tags land on signed digests, but a racing or older run can move them to another signed build.

**The criteria** (requirements.md, Requirement 2):

- 2.33: WHILE a release leg is tagging a definition THE CI Pipeline SHALL run no other release leg for that definition.
- 2.34 (reworded by the owner's decision B, 2026-12-03, the review round below): IF a newer commit on main than the one a leg was built from changes that definition's inputs when tagging starts, THEN THE CI Pipeline SHALL move no tag and SHALL name the skip and the change in the run's summary.
- 2.35: WHEN a leg tags a definition THE CI Pipeline SHALL copy the signed manifest's bytes to each tag in turn, the full version tag first, then major.minor, then major, and SHALL read each tag back before writing the next.
- 2.36: IF a tag read back does not resolve to the signed digest THEN THE CI Pipeline SHALL move no further tag and SHALL fail the leg naming the tag, the digest read and the signed digest.

**The design.**

1. A per-definition concurrency group on build.yml's release job, keyed by the matrix name on main (a pull request's legs keyed apart, so they never wait on a release), without cancel-in-progress. GitHub keeps one pending run per group unless the group sets `queue: max`, and without it a third run arriving cancels the one waiting, so a re-run of an older leg can cancel a newer waiting release, which then never tags; the group sets `queue: max`, so waiting runs queue in order and none is cancelled; 2.34 skips any whose definition a newer commit on main changes.
2. A new `scripts/apply-tags.sh`: it compares the leg's commit with the tip of main and, when they differ, reads the files changed between them from GitHub's compare API and hands them to `push_selection` (scripts/definition-lib.sh, the selection build.yml's job "affected definitions" makes on a push, today `image/<name>/image.yaml`); when one picks this definition it moves nothing and writes the skip and the path to the summary, when none does it tags and the summary says main moved without changing it, and an unreadable or possibly incomplete compare (not `ahead`, 300 files or more) moves nothing and fails; otherwise it copies the signed digest to each tag with crane (already installed in the release job), the full version tag first, then major.minor, then major, and reads each back with crane before the next, stopping and failing at the first that resolves elsewhere.
3. The tag step calls that script in place of its inline create and loop.

**Slices, test-first** (a failing test by one agent, the code by another, one behaviour each; crane and git stubbed in the test's sandbox):

1. Tip check: a commit that is not the tip moves no tag, exits 0 and names the skip in the summary.
2. Order: the copies run full version, major.minor, major, each read back before the next copy.
3. Mismatch: a read-back that names another digest stops the copies and fails naming the tag, the digest read and the signed digest.
4. The step: build.yml's tag step calls the script; the existing workflow lints stay green.
5. The concurrency group on the release job, held by a check reading build.yml.
6. The documents and the ledger: the manual's release path, docs/lanes.md's release lane and Tags row, live-evidence rows 2.33 to 2.36 brought to the code.

**The review round (2026-12-03),** slices RED/GREEN-106 to 108 and the test dd86403, after the documents of 2c1803d:

- F4 to F7 (RED/GREEN-106): every TAGS line must be `<IMAGE>:<tag>`, any other exits 2 before anything is read, and the `crane copy` branch is gone (a bare `9.1.3` would have named Docker Hub's `library/9.1.3`); `crane tag` gets the bare tag; a failed read-back stops by name; the summary's `moved:` and `not moved:` lines share no tag.
- F1, F3, F9 (RED/GREEN-107): the group sets `queue: max`, so a re-run of an older valkey leg no longer cancels a newer valkey release waiting in `release-valkey`; the pull request side keys on `matrix.name` and `github.run_id`; the lint refuses a string-form concurrency, a missing `queue: max`, env values from elsewhere, and a tag-step `if:` in which the main condition is or-ed with anything.
- 2.34, the owner's decision B (RED/GREEN-108, dd86403): the leg skips only when a newer commit on main changes this definition's inputs, the paths `push_selection` picks it by on a push, since that commit's push run releases it. Example: a docs merge at 04:55 during the nightly's grafana leg leaves grafana tagged, the summary saying `grafana: built from a1b2c3d, main moved to e4f5a6b without changing grafana (Req 2.34)`; before, it held grafana's security fix back to the next nightly. Known limit: one commit that edits a definition and takes it out of the active set leaves it on its last good release, which is what deactivation wants.
- 2.34, no move back to an older build (RED/GREEN-109, 5a9681d and 72fb598): before any write, each tag on another digest has its build commit read from BuildKit's provenance record in the index (`vcs.revision`, else `github_workflow_sha`) and ordered against the leg's commit by GitHub's compare; a newer build moves no tag (green, named in the summary), a diverged or unreadable order fails the leg, a digest with no record is treated as older with a warning. Example: a re-run of Sunday's failed grafana leg (`5d4c3b2`) no longer moves the tags back over Monday's nightly build (`9e8f7a6`) with its package security fix.
- 2.34, a later run of the same commit (RED/GREEN-110, 7e27a77 and 105f3a6, the test b80e4b6): when a tag's build commit is the leg's own, the record's `github_run_id` is compared with the leg's `GITHUB_RUN_ID` (now required, set by the runner) as numbers; a later run moves no tag (green, the tag and both run ids in the summary), the same or an earlier run moves the tags, a record with no run id is treated as older with a warning; a record that cannot be read (a failed `crane manifest` or `crane blob`) moves no tag and fails the leg; a diverged, other or unreadable compare status is named in the error. Example: Monday's and Tuesday's nightlies build the same commit, Tuesday's picks up a package fix; a re-run of Monday's failed leg holds.

**Not taken: rollback.** Moving the tags back after a failure is itself a set of tag writes that can fail the way the write it undoes did; with the order of 2.35 a failure halfway leaves every tag on a signed release, the full tag on the new one and the aliases on the last good one, which the next release moves on.

**What it cannot guarantee.** An outage halfway leaves the full tag moved and the aliases on the last good release; a window of seconds stays between the tip check and the write; a tag moved by hand is not seen until the next release reads it back.

## Plan 2.4, batch 2: rescan, status issue and page (added 2026-12-05)

The owner's decisions of 2026-12-05 on batch 2 of [low-findings.md](./low-findings.md): F58, F69, F70, F71, F72, F76, F80, F81. Each entry there carries its "Decided 2026-12-05" line. New criteria 4.10 and 6.63 to 6.67 and a reworded 6.47 are in `requirements.md` with the amendment note of 2026-12-05, their ledger rows awaiting. PR A (#476) and PR B (#477) are merged; PR C is built on branch lows-batch2c.

**The decisions, in one line each.**

- F70: finish the cleanup #456 started; the dead "VEX unresolved" path and its summary row go, the stale sentences are fixed.
- F80: design.md says what each drill publishes, as the manual does.
- F81: the manual tells the catalogue page that exists apart from a fuller website that does not.
- F58 (Req 4.10): the compat report says "not evaluated", never 0, and names a chart.yaml that does not parse.
- F76 (Req 6.65): the duplicate check reads open and closed cve issues, every page.
- F72 (Req 6.47, 6.66, 6.67): the status issue rolls over monthly, the workflow code does it, #151 included.
- F69 (Req 6.64): a digest skipped today reads "attested earlier, not re-checked today", from the re-attestation record.
- F71 (Req 6.63): a failed re-attestation withholds that digest, not the day; the run stays red naming it.

**Three pull requests**, each reviewable alone, in this order. Code test-first as in phase 3: one behaviour per slice, a failing test by one agent committed before the code by another; the documents and `docs/lanes.md` in the same pull request; ledger rows whose mechanism changed brought up to date.

### PR A: cleanup and documents (F70, F80, F81, F58)

Small, mostly deletion and prose; F58 is the only new behaviour.

1. **F70, the dead path removed** (refactor, no new behaviour). `VEXUnresolved` is set only by a compile report with an empty digest, which nothing writes since #456: a failed compile now writes no report, records each platform manifest in unscanned.tsv and fails the run. Removed: the field (triage/rescan/status.go:90), its read (cmd/internal/inputs/inputs.go:97-106) and the `--vex-reports` flag that feeds only it (cmd/rescan-status/main.go:63, cmd/rescan-lifecycle/main.go:36, rescan.yml's two calls), the branches in findings.go:52 and lifecycle.go:260, their tests (inputs_test.go:61, lifecycle_test.go:477), and the status step's check that `$OUT/vex` exists (rescan.yml:1034). Held by the tests that stay: a digest with a platform manifest missing a report is unscanned, blocks every close and writes no fix date. Example: valkey@sha256:1a2b... whose compile failed has no report for linux/arm64, so it reads "not scanned" on the page and its cve issues stay open, as today.
2. **F70, the summary row and the sentences** (documents). rescan.yml:1218-1222: the "unresolved, no VEX applied" branch of the VEX compilation table goes; rescan.yml:233-234: "every path writes a report" says what happens now (a failed compile writes no report and is counted unscanned); docs/user-manual.md:881 (the compile report "with digest unresolved, no VEX applied called out") and :3108 (troubleshooting row "the scan ran unsuppressed") rewritten or removed; design.md:1885-1892 ("It fails soft, scanning with no VEX applied") says a failed compile skips the digest's scan and fails the run.
3. **F80** (documents). design.md:2297, "A drill run is red by name and publishes attestations only", says per drill what the manual says at docs/user-manual.md:1026-1035: `kev-outage` publishes no issue set, status or page; `kev-synthetic` publishes them with that feed's KEV column.
4. **F81** (documents). docs/user-manual.md:1550-1551 ("A Pages dashboard, if one is ever wanted, is presentation over that JSON") replaced by two sentences: the catalogue page exists, one page rendered daily from the status JSON and deployed to GitHub Pages (link to "The catalogue page"); a fuller website, for example a page per image or the history of the clocks, is not built, and would be presentation over the same JSON. The same distinction once in "The catalogue page" section (:1670).
5. **F58, a chart.yaml that does not parse** (test first in scripts/check-authenticity_test.sh). Today check-authenticity.sh:154-160 leaves `review_by` empty and `continue`s. Now: an `::error::` naming the chart, a record `{class:"compat", ok:null, detail:"not evaluated: chart.yaml does not parse"}`, counted with the not measured (exit 2, so the step is red as for any unmeasured signal). Example: chart/valkey/chart.yaml with a broken indent gives `::error::check-authenticity: chart valkey: chart.yaml does not parse; its compat review-by date was not evaluated (Req 4.10)`. A chart without a `compat:` block stays silent, as today.
6. **F58, the summary never prints 0 for a check not made** (test first in scripts/lint-rescan-reads_test.sh: no lint reads the summary today, so a new rule R10 holds it). The authenticity step sets `lapsed` only when the script's closing line `check-authenticity: ... lapsed compat review-by date(s)` was printed (the step keeps the output with tee, the pattern of the accepted-risk closing line at rescan.yml:1042); the summary (:1198) prints `compat review-by dates: not evaluated` when `lapsed` is empty, in place of `|| 0`. Example: a run whose active-set read refuses (check-authenticity.sh:53) shows "not evaluated", where it showed "0 lapsed".
7. **Documents and ledger**: the manual's rescan summary lines and troubleshooting rows for 5 and 6; live-evidence row 4.10 to the code.

Files: triage/rescan/{status.go, findings.go, lifecycle.go, lifecycle_test.go, cmd/internal/inputs/inputs.go, cmd/internal/inputs/inputs_test.go, cmd/rescan-status/main.go, cmd/rescan-lifecycle/main.go}, .github/workflows/rescan.yml, scripts/check-authenticity.sh and its test, scripts/lint-rescan-reads.sh and its test (R10), docs/user-manual.md, .specs/dhc-catalogue-mvp/design.md, docs/live-evidence.md, docs/lanes.md where it names the summary.

### PR B: one issue per finding, open or closed, and the monthly status issue (F76, F72)

8. **F76, the read of every filed issue** (test first in scripts/open-cve-issues_test.sh). A new mode `filed` of open-cve-issues.sh prints the sorted ids of every cve issue, open or closed, whose body carries `rescan-cve: <id>`. It reads the REST list, not `gh issue list`: `gh api --paginate "repos/{owner}/{repo}/issues?state=all&labels=cve&per_page=100&sort=created&direction=asc"`, every page, pull requests dropped, each page checked as status-issue.sh checks it, so the 500 limit does not apply to this mode; a failed read retries and then fails by name, never an empty list. The modes `map` and `bodies` stay open-only (the tracking link and the fill-in are about open issues).
9. **F76, the dedup step calls it** (test first in scripts/lint-rescan-reads_test.sh, R1). The step "dedup" (rescan.yml:790-836) runs `scripts/open-cve-issues.sh filed`; R1 requires that mode. Example: the finding CVE-2026-100349 on kin-openapi in grafana, its issue closed, reported again on a day the lifecycle withholds reopens (rescan.yml:426-433): today a second issue is filed; after, nothing is filed, and the next attested day the lifecycle reopens the closed issue (Req 6.57).
10. **F72, the month lookup** (test first in scripts/status-issue_test.sh). status-issue.sh takes `<body-file> <month>` (`YYYY-MM`, the workflow passes `date -u +%Y-%m`, read once per run). It reads the REST list with `state=all` instead of `state=open`, every page, oldest first, and keeps the issues whose body carries `<!-- catalogue-status -->`, as today; each such issue's month is read from a second marker `<!-- catalogue-status-month: YYYY-MM -->`, and one without it is the legacy issue. Neither the title nor the `status` label plays a part (as today, manual :1741). It prints one answer line and writes the body of the issue it names:
    - `current <N>`: an open issue for `<month>`; its body is the previous status.
    - `rollover <M>`: no issue for `<month>`; `M` is the issue of the latest earlier month, open or closed, else the legacy issue; its body is the previous status.
    - `none`: no marked issue at all; the body file is empty (the first run ever).
    - then one line `close <K>` per other marked issue still open (an earlier month, or the legacy issue), so a close that failed yesterday is done today.
11. **F72, the lookup's refusals** (same test file). Two issues for one month, open or closed, fail by name (`#N, #M both name 2026-12`); the current month's issue closed fails by name (reopen it, or a second December issue would start without December's history); more than one legacy issue fails by name; a month marker that is not `YYYY-MM` fails by name.
12. **F72, the month in the status and the rollover in the builder** (test first in triage/rescan/status_test.go). rescan-status takes `--month YYYY-MM` and `--rollover`; the issue body carries both markers and the line "Earlier months: #M" when given `--previous-issue`; `month` joins the JSON. With `--rollover`, previous rows with status `fixed` are dropped before the clocks are computed, so the new month starts from the previous status's open findings only. Example: December's issue holds 40 rows, 12 of them fixed; January's first issue starts from the 28 open ones; a finding fixed on 2027-01-01 itself is computed against December's open rows and is January's first fixed row.
13. **F72, the publish step does the rollover** (test first in the lint that holds the status steps, R6 in scripts/lint-rescan-reads.sh). The read step runs `answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")` as its one call (R6's exact command moves to it) and hands mode, number and the close list to the publish step. `current`: `gh issue edit N`, as today. `rollover` and `none`: `gh issue create --title "Catalogue status <month>" --label status` first; only after it succeeded, for `M` and each `close K`: a comment "Closed at the monthly rollover; continued in #NEW", the legacy issue retitled `Catalogue status (legacy, to <YYYY-MM-DD>)`, then `gh issue close`. A month issue keeps its title. Order: create first, so a failed create changes nothing and the next run rolls over again; a failed close is repeated by the next run's `close` lines.
14. **Documents and ledger**: the manual's "The catalogue status issue" (:1560 onward: one issue per month, the lookup's answers, the refusals, what the owner does on each), the troubleshooting rows, the crons table (:1057, "the Catalogue status issue"), docs/lanes.md's status lane (:942-983), design.md's status decision, triage/README.md:250-252 and docs/user-manual.md:1286-1292 ("the next run skips any ID with an open issue" becomes open or closed), live-evidence rows 6.47 and 6.65 to 6.67.

**The rollover, case by case.**
- First run after PR B merges, in December: the lookup finds #151 open with no month marker, answers `rollover 151`; the builder drops #151's fixed rows; "Catalogue status 2026-12" is created; #151 gets the note, the title "Catalogue status (legacy, to 2026-12-NN)" and is closed. The rest of December edits the December issue.
- 2027-01-01: no January issue, `rollover <December's>`; "Catalogue status 2027-01" is created, December's issue closed with the note, its title kept.
- No status on day 1 (the run failed before the status step, or did not run): nothing rolls over that day, December's issue stays as it was; the first run of January that builds a status rolls over, whatever its day. The month is the run's UTC month, so a whole month without a status has no issue: March's first status after a silent February rolls over from January's issue.
- The page and the status artifact: both are drawn from the same status JSON, so they follow the month. The page's "fixed" counts and the artifact's fixed rows restart each month, and the page's lead says "fixed this month"; the artifact gains `month`. The artifact of each run stays as uploaded; the Pages site is replaced by each deployment, as today.
- The check of the inactive definitions (Req 1.15) reads the previous body as today; on a rollover that is the previous month's issue.

Files: scripts/open-cve-issues.sh, scripts/status-issue.sh and their tests, scripts/lint-rescan-reads.sh and its test, .github/workflows/rescan.yml, triage/rescan/{status.go, status_test.go, page.html.tmpl, page.go, cmd/rescan-status/main.go}, docs/user-manual.md, docs/lanes.md, triage/README.md, design.md, docs/live-evidence.md. If PR B grows past review size, F76 (8, 9) goes alone first.

**Review round of PR B (2026-12-05).** A read-only review of PR B gave findings 1 to 5; the fixes went in test-first on the same branch, one failing test by one agent before the code by another:

- Finding 1, two rescans at once (RED-124, GREEN-124): the 06:17 schedule and a dispatch at 06:20 on a month's first day would both create "Catalogue status 2026-12", and from the next day the lookup refuses the pair. rescan.yml now carries a workflow-level `concurrency:` with `group: rescan` and `cancel-in-progress: false`; lint-rescan-steps.sh refuses the workflow without it.
- Finding 2, the legacy issue after a partial failure (RED-125, GREEN-125): the workflow told the legacy issue by grepping previous.md, which holds the right body only on a rollover. Day 2 after a failed retitle answered `current 477`, `close 151` and closed #151 under its old title; the manual said "fix it by hand". status-issue.sh now prints `legacy K` for each open legacy issue it lists to close, so day 2 answers `current 477`, `close 151`, `legacy 151` and the publish retitles and closes #151.
- Finding 3, the publish held only by a shape lint (RED-126, GREEN-126): the inline shell of the publish step had no test, and all nine workflow mutants of its order passed (for example `new=${url}`, which wrote "continued in #https://..."). The publish is now scripts/status-publish.sh `<answer-file> <body-file> <month> <previous-body-file>`, tested with a stub gh (status-publish_test.sh); the lookup step writes the whole answer to `answer.txt`, and rule R6 of lint-rescan-reads.sh holds that the publish step runs exactly that call and no gh call of its own.
- Finding 4: no test pinned the first-seen date of decided rows across a rollover (mutant G7 dropped decided rows from the previous status, moving CVE-2026-100349's first seen from 2026-10-18 to 2026-10-21 on real data); pinned in TestBuildStatus_RolloverStartsTheMonthFromThePreviousOpenFindings (the four decided rows keep first seen 2026-11-15).
- Mutation survivors, pinned by tests: S9 (months 00 and 13 accepted by status-issue.sh) in RED-125, and G2 and G7 in status_test.go (below).
- Finding 5, a refusal line that plants a marker (RED-125, GREEN-125): the refusal advice quoted `<!-- catalogue-status -->`, so a line pasted into an issue would mark it. The advice now names "the catalogue-status marker line" and "the catalogue-status-month marker line", with no comment delimiters.
- The pins, test only, no production change: TestBuildStatus_RolloverStartsTheMonthFromThePreviousOpenFindings asserts that the four decided rows keep their first-seen date 2026-11-15 across the rollover (mutant G7 dropped decided rows from the previous status, and they came back first seen 2026-11-20, the statement's time), and that a rollover without `--previous-issue` links nothing although December's data carries #400 (mutant G2 linked #400). Each mutant, applied to a copy of the package, fails that test; unmutated, the package passes.

### PR C: per digest, not per day (F69, F71)

The re-attestation record (`reattest.jsonl`) becomes the per-digest input of the status. One gap found while planning: three failure paths of scripts/reattest.sh wrote no `failed` line before this pull request, the vexctl merge (now :274-279) and the compile (now :287-292) wrote no line at all, and a failed OpenVEX attest (now :325-331) wrote a line with `reattested:false` and no `failed` key; the lifecycle's withhold (rescan.yml:427) reads only `.failed`, so it did not see those three. Read in the code, not in a run.

15. **Every failure recorded** (test first in scripts/reattest_test.sh). Each of the three paths writes one line with `failed`: `"previous documents merge"`, `"compile"`, `"openvex attestation"`. Example: compile-vex fails for valkey@sha256:1a2b... and the record holds `{"repository":".../valkey","digest":"sha256:1a2b...","failed":"compile","retries":0}`, so the lifecycle withholds that day's closes, as it means to.
16. **F69, the skip says what the registry shows** (same test file). Before skipping a digest with a report missing, reattest.sh reads its `.att` layers once (`att_layers`, as step 2 does) and writes them into the skip line: `{"skipped":"missing report: ...","openvex_before":{"index":{...}}}`, with `openvex` 1 or more, 0, or -1 when the registry could not say.
17. **F69, the status reads the record** (test first in triage/rescan/status_test.go and cmd/internal/inputs/inputs_test.go). rescan-status takes `--reattest-record`; each digest gets `attestation` in the JSON: `attested` (re-attested or unchanged today), `attested earlier, not re-checked today` (skipped, `openvex` 1 or more), `not attested` (skipped, 0), `not re-checked, attestation unknown` (skipped, -1), `not re-attested today` (failed, with the reason). `document` stays in the JSON for the reader of older data. A digest of the enumeration with no line in the record fails the step by name: a missing record is not a guess. page.html.tmpl:55 draws `attestation`. Example: grafana@sha256:9f8e... whose arm64 scan failed reads "not scanned, attested earlier, not re-checked today".
18. **F71, last known clocks for a failed digest** (test first in status_test.go). A finding carried only by digests whose re-attestation failed keeps its previous row unchanged (status, first seen, decided, attested decision); a finding also on a healthy digest of the repository is computed from the healthy ones; a repository with a failed digest writes no fix date that day. A finding on a failed digest with no previous row is shown undecided from today's report, marked "not re-attested today". Example: valkey@sha256:1a2b... failed with "previous document unreadable"; its row for a HIGH first seen 2026-11-02, decided 2026-11-05 keeps both dates; nothing in valkey turns "fixed" that day. Amended 2026-12-06 (review finding 1, the owner's option A; Req 6.63 amended the same day): a previous row that says `fixed` is not kept when the failed digest's report carries the finding again; that finding is shown undecided, marked "not re-attested today", its first seen the earlier of the published one and today's, no decided or fix date (RED/GREEN-140). Example: CVE-2026-31005 (zlib), fixed 2026-12-02, back in valkey@sha256:64cbb1870ae4's report on a day its compile fails, reads undecided, not fixed.
19. **F71, the workflow builds the status after a failed re-attestation** (test first in scripts/lint-rescan-reads_test.sh R6 and lint-rescan-steps_test.sh). status_previous runs `if: always() && (steps.reattest.outcome == 'success' || steps.reattest.outcome == 'failure')`; the status step refuses by name when `$OUT/reattest.jsonl` is missing or empty (reattest.sh's exit 2, unusable inputs, writes no line). The reattest step stays red with its `::error::` lines naming each digest, so the run is red; the summary's status line adds "N digest(s) not re-attested today: <names>". The lifecycle's withhold (rescan.yml:426-433) is unchanged.
20. **Documents and ledger**: docs/user-manual.md:1597-1598 ("Only the attested document is read") and the page section (what each attestation word means), design.md:311-316 ("a failed re-attestation still withholds the status") and :442, docs/lanes.md:975 and :985 ("runs only when re-attestation succeeded"), triage/rescan/decision.go:14's comment if it no longer holds, live-evidence rows 6.61, 6.63 and 6.64.

Files: scripts/reattest.sh and its test, triage/rescan/{status.go, status_test.go, page.html.tmpl, page.go, cmd/rescan-status/main.go, cmd/internal/inputs/inputs.go, inputs_test.go}, .github/workflows/rescan.yml, scripts/lint-rescan-reads.sh, scripts/lint-rescan-steps.sh and their tests, docs/user-manual.md, design.md, docs/lanes.md, docs/live-evidence.md.

**Review round of PR C (2026-12-06).** A read-only review of PR C, with an end-to-end run against the live status issue #479 and 54 mutants (31 killed, 23 survived before the pins), gave findings 1 to 6 and one finding out of its scope; the fixes went in test-first on the same branch, one failing test by one agent before the code by another:

- Finding 2 (no test read the later digests' lines after each failure path of reattest.sh) and finding 6 (the surviving mutants): pinned, test only. For example, a row carried only by failed digests keeps the previous row's severity and KEV, and a new finding on two failed digests is first seen at the earlier of their reports (status_test.go).
- Finding 3, the mark lost on day 2 (RED-138, GREEN-138): a finding drawn from a failed digest's report was marked "not re-attested today" on its first day and lost the mark the next day the digest still failed, because the carried row took every field of the previous row but `attestation`. It now takes that too (status.go). Example: CVE-2026-31004, new on valkey@sha256:1a2b... on 2026-12-06, keeps the mark on 2026-12-07 when the digest fails again.
- Finding 4, an empty `.att` body (RED-139, GREEN-139): `crane manifest` can exit 0 and print nothing; att_layers then printed nothing, the skipped digest got no line in the record, and rescan-status refuses the whole day's status for a digest with no line. att_layers now counts -1 for any body that is not one manifest (an empty body, `null`, `{}`, no `layers` array) with the line `::warning::reattest: the .att manifest of <repo>@<digest> is not a manifest (not readable JSON, or no layers array), its attestations are counted as unknown` (reattest_test.sh: an empty body, `null` and `{}` in the skip line). The same fix stops step 2 from reading an empty body as "no previous document" (Req 6.40): such a digest now fails by name as `previous document unreadable` and is never compiled as new (reattest_test.sh, pinned against att_layers as it was before).
- Put to the owner on 2026-12-06 and decided the same day:
  - finding 1, option A, built in this pull request: a finding last published `fixed` that the failed digest's report carries again read `fixed` that day; Req 6.63 is amended (requirements.md, the review amendment of 2026-12-06) and item 18 with it, RED/GREEN-140;
  - finding 5, with the reviewer's item 6, option B, a follow-up pull request after the one below: a behavioural check that runs the status step's lines up to the guard, and the summary step's record lines, under bash in a temporary folder (no record or an empty one: a non-zero exit and an `::error::` line; a record: no exit), in place of rule R6's shape rules; it also covers a cut-off record line, which today stops the summary step at rescan.yml's `notre=` line;
  - the out-of-scope finding, option A, the next pull request after this one: a digest skipped for a failed platform scan has its decided findings drawn undecided that day (main does the same); it is to keep its last published rows as a failed digest does, under a new EARS clause beside Req 6.64.

**What this cannot guarantee.** A status built on a day a digest failed shows that digest's clocks as of the last published status, not today's; a finding that first appeared on that digest today has no attested statement and is drawn from the report. The monthly issue bounds the fixed rows, not the open ones: a month with many open findings is as long as they are. #151's size was the owner's count; the 65,536-character body limit the finding named was not checked against a body of 88,362 characters that still updates.

### PR D: a skipped digest keeps its rows (review of PR C, the out-of-scope finding)

The owner's option A of 2026-12-06. Today (main 2192365) BuildStatus takes only a digest whose re-attestation failed down the path that keeps the previous rows (status.go, `failed := d.Attestation == notReattestedToday`). A digest skipped for a missing report has no document that day, and `readDigest` reads no document as undecided, so every finding its remaining reports carry is drawn undecided. Read in the code and in the review's run on the data of #479 (grafana's 14 decided rows undecided, 2 over ceiling); not seen in a live run. Fix dates are already safe on such a day: a repository with an incomplete scan writes none (`repoScanned`).

21a. **Requirement first**: Req 6.64 amended (requirements.md, the second review amendment of 2026-12-06): the clocks of a digest not scanned completely are the last published ones, with 6.63's exception for a returned fix. No new criterion number: the same event, a day a scan fails, proves both halves, so ledger row 6.64 carries both.
22. **A skipped digest's findings keep their rows** (test first in status_test.go, one behaviour over the three skip words `attested earlier, not re-checked today`, `not attested` and `not re-checked, attestation unknown`). A finding carried only by digests the record does not call `attested` that day, failed or skipped, keeps its previous row unchanged. Example: the arm64 scan of grafana@sha256:9f8e... fails; a HIGH in its amd64 report, first seen 2026-11-02 and decided not affected 2026-11-05, keeps status, both dates and its attested decision.
23. **What follows from the same path, pinned** (each pin shown to fail on a mutant, or test first where it does not hold yet): a finding new on a skipped digest reads undecided from the report, marked "not re-attested today"; a row last published fixed that the day's report carries again reads undecided and marked, first seen kept; a finding also on a re-attested digest of the repository is computed from that one; no fix date in the repository that day; at the command level, a skip line of `reattest.jsonl` reaches the builder (cmd/rescan-status/main_test.go).
24. **Refactor**: the record's words as constants in one place (today literals in cmd/internal/inputs/inputs.go and one constant in status.go).
25. **Documents and ledger**: the manual (the day a digest's scan fails, beside the day its re-attestation fails; the attestation-word table), design.md and docs/lanes.md where they describe a skipped digest, live-evidence row 6.64.

Files: triage/rescan/{status.go, status_test.go, cmd/internal/inputs/inputs.go, cmd/rescan-status/main_test.go}, docs/user-manual.md, design.md, docs/lanes.md, docs/live-evidence.md. The workflow and scripts/reattest.sh do not change.

**Review round of PR D (2026-12-06).** A read-only review ran the skip day end to end on the data of the live status issue #479 with the binary of this branch and of main (main: 21 undecided, 0 decided, 2 over ceiling, CVE-2026-21728 and CVE-2026-28377; this branch: 16 decided, 5 undecided, 0 over ceiling, the 14 decided grafana rows unchanged), four days in sequence and a rollover, and 39 mutants (35 killed before the pins). Nothing blocking. Dispositions:
- Finding 1 (a held row's severity and digest list untested): pinned, test only; a held row names today's digest, so the page places it on the right card.
- Finding 2, a marked row absent from a later untrusted day's report lost its mark (RED-142, GREEN-142): the carry-forward loop now keeps the mark while the repository is not looked at completely; a row that turns fixed carries none. Example: CVE-2026-99001, marked on 2026-12-08, still marked on 2026-12-09 when the amd64 report no longer carries it and the digest is skipped again.
- Finding 3, a returned fix lost its first seen on a month's first run (RED-143, GREEN-143): the fixed rows a rollover drops still give their published first seen to a finding that comes back that day on a digest not trusted today. Example: CVE-2026-100354 (CRITICAL), first seen 2026-10-16 and fixed 2026-12-09, back on 2027-01-01 on the skipped grafana digest, reads first seen 2026-10-16, 77 days, over its 30-day ceiling, where it read age 0.
- Finding 4, a skipped digest's document was still parsed when one was there (RED-144, GREEN-144): LoadDocuments leaves out the document of every digest the record does not call attested, the rule BuildStatus uses.
- Finding 5 (ledger row 6.64's line references, FindingClock.Attestation's comment): corrected.
- Not taken, read in the code, for the owner: on a month's first run a returned fix on a re-attested digest takes its first seen from the digest's document alone, not from the fixed row the rollover drops, so it can move later than the published one that day; this is the monthly issue's own path (PR B), not a skipped digest's. And a row whose finding is in no report today names no digest, so the page draws it on every card of its repository; this is older than batch 2.

**What this cannot guarantee.** On a day a digest is skipped its clocks are those of the last published status; a decision made that day (a new statement in the VEX source) shows on the first day the digest is scanned completely again. A finding that only the platform whose scan failed carries is not seen that day at all; its row is carried forward as it was, as today.

### PR E: the guard is run, not read, and a returned fix keeps its first seen on a rollover (reviews of PR C and PR D)

Two decisions of the owner of 2026-12-06 in one pull request: option B on finding 5 of the review of PR C, with the reviewer's item 6, and option A on the first of the two points the review of PR D left for the owner. It is built on PR D's branch, because slice 27 reads what PR D added (`fixedSeen`), and opened once PR D is merged.

Today (main 2192365 with PR D, be918c3), read in the code, none of it seen in a run:

- scripts/lint-rescan-reads.sh holds the status step's refusal of a missing record by the text of one line (`exits_inside_group`, :273-299). Two guards that refuse nothing pass it: one that names nothing (`: "::error::..."` where the `echo` stood) and one in a branch never taken (`if false; then [ -s "$OUT/reattest.jsonl" ] || { ...; exit 1; }; fi`).
- The summary's "not re-attested today" is held as words only (:453): a summary that prints them without reading the record passes.
- The summary step reads the record's failed lines under `set -euo pipefail` (rescan.yml:1308-1313). A cut-off last line fails jq and the step stops there: that day's summary loses its status line, the provenance and inactive lines, the VEX compilation table, the smoke and portability blocks and the re-attestation table. A cut-off line means the re-attestation was killed while writing, so the run is red either way; what is lost is the summary of everything else.
- On a month's first run BuildStatus drops the previous status's fixed rows before it builds (Req 6.66) and remembers their first seen (`fixedSeen`, PR D) only for a finding back on a digest not trusted that day. A finding back on a re-attested digest takes its first seen from its document alone, which can be later than the published one.

26. **Requirement first**: Req 6.66 amended (requirements.md, the third review amendment of 2026-12-06): a finding the previous status shows as fixed that a supported digest carries again on the run that opens a month's issue reads a first seen no later than the published one. The lint and the summary need no new clause: they hold and report what Req 6.63 already asks.
27. **A returned fix on a month's first run** (test first in triage/rescan/status_test.go, RED/GREEN-145). Example: CVE-2026-100354 in grafana, first seen 2026-10-16 and fixed 2026-12-09, is carried again by the re-attested grafana digest on 2027-01-01 with `--rollover`; its document's statement is of 2027-01-01. The row reads first seen 2026-10-16, where it read 2027-01-01.
28. **The guard is run, not read** (test first in scripts/lint-rescan-reads_test.sh, RED/GREEN-146). The lint takes the lines of step status's run block from the first through the line that tests `[ -s "$OUT/reattest.jsonl" ]` and runs them under bash in a temporary folder three times, `$OUT` holding the inputs the lines above the guard ask for: with no record, with an empty record and with a record of one line. Without a record and with an empty one it requires a non-zero exit and a line starting `::error::` that names `reattest.jsonl`; with a record it requires that the lines run to their end. The first failing case is the guard that names nothing.
29. **Pins** (test only, each shown to fail on the lint as it was): the guard in a branch never taken; the cases the shape rule already refused or passed keep their verdicts by what the lines do (no exit, `exit 0`, a bare `exit`, an exit outside the group, a negated test, an exit after the group, `[ -e`, `exit 2`).
30. **Refactor**: `exits_inside_group` and its message leave the lint; the line that finds the guard by its text stays, it is what the run is cut at.
31. **The summary outlives a cut-off record line** (test first in the same file, RED/GREEN-147; rescan.yml follows in the same slice, because the real workflow is one of the lint's cases). The lint runs step summary's run block under bash in a temporary folder, each `${{ }}` expression replaced by a fixed word, with a record whose last line is cut off, and requires that the block runs to its end and that its output says the record could not be read to its end. Example: the record holds valkey@sha256:64cbb1870ae4's `failed` line and then half a line; the summary reads "1 digest(s) not re-attested today: valkey@sha256:64cbb1870ae4", says the record is cut off, and every section after it is there.
32. **The summary's names come from the record** (test first, RED/GREEN-148): run with a record holding one `failed` line, the output names that digest after "not re-attested today"; with no record the block still runs to its end. A summary that prints the words without reading the record is refused. This replaces the words-only rule.
33. **Documents**: the manual's row for lint-rescan-reads.sh and its troubleshooting line for the summary, design.md's sentence on first seen, docs/live-evidence.md where rows 6.63 and 6.66 name the rule or the rollover, this spec and the plan.

Files: triage/rescan/{status.go, status_test.go}, scripts/lint-rescan-reads.sh and its test, .github/workflows/rescan.yml (step summary), .specs/dhc-catalogue-mvp/{requirements.md, design.md}, docs/user-manual.md, docs/live-evidence.md.

The second point the review of PR D left (a row whose finding is in no report that day names no digest, so the page counts it on every card of its repository, valkey's two today) was explained to the owner on 2026-12-06 with its two options, to leave it or to keep the last published digest list; not decided, and left as it is until then.

**What this cannot guarantee.** The lint runs the workflow's lines under its own bash with inputs it makes up, not on a runner: what a `${{ }}` expression evaluates to on a run is not held, and neither is anything the status step does after the guard. The guard line is still found by its text, so a refusal written another way is reported as missing, not run. A new check above the guard that asks for an input the lint does not make fails the lint until the input is added there; that is a loud failure, never a silent pass.

## Scope

**In scope:** every live criterion; the reader documents' statements of behaviour; the phase-5 findings; the fixes the owner decides.

**Out of scope:** new requirements beyond an amendment the owner decides; `data/` (the owner's research drop); `triage/LOG.md` history (new entries only); image definitions, except where a disposition requires a definition change (it republishes the image, so it is named in the cluster's pull request); the open tracks (grafana's reactivation) and the carried reads of the SLSA track.

## Risks

- **Scale.** 162 criteria and their documents in nine readings and a re-check: about fifteen agent runs for the review alone. The readings run one requirement group at a time, so a reading that goes wrong is redone alone.
- **Verdicts that are claims.** A reader can mistake a comment for a mechanism. Mitigation: the second reader, and `file:line` for every mechanism.
- **Fix scope creep.** A finding can tempt a redesign. Mitigation: each fix is the owner's decision with its cost stated; a redesign is a track of its own.
- **Definition changes republish.** Any fix that touches `image/*/image.yaml` rebuilds and republishes that image on merge; it is named before the owner decides.
