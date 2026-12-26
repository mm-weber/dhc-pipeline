# Track specification: A cve issue's body within GitHub's limit, and a refused issue that stops nothing

## Overview

**Track ID:** issue-body-size_20261225
**Type:** bug
**Priority:** medium (no clock: seven definitions today, the first wall at about 285 images under one finding)
**Created:** 2026-12-25
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 26.6 (split from 26.4 by the owner's answer of 2026-12-23); the owner's choice of 2026-12-25, option B (the row names repositories, the body has a budget, the filing is a script); Req 6.3, 6.56, 6.65

### Description

The daily rescan files one GitHub issue per new finding (Req 6.3). Two things in that path fail as the catalogue grows.

**The body grows with every platform manifest.** The row "Affected images" names each one in full: a repository and a digest of 64 characters.

| Images under one finding | Body today | Body with names only | Source |
| --- | --- | --- | --- |
| 5 | 1,776 characters | 826 | the session's prototype over `renderIssue`, 2026-12-25, two manifests per image, names of 23 characters; re-run by the agent with the same result |
| 285 | 67,856 | 13,706 | same |
| 1,000 | 236,596 | 46,596 | same |
| 1,400 | 330,996 | 64,996 | same |
| 1,500 | 354,596 | 69,596 | same |

GitHub documents 65,536 characters for a body. So today's body passes it at about 285 images, and names alone pass it near 1,400.

A filed example, #547: five images as ten manifests. That one cell holds 1,118 of the body's 1,896 characters (measured by the agent on the session's saved copy of the issue list). With names only the cell is 198 characters and the body 976.

**One refused issue stops the rest.** The step "file new-CVE issues (Req 6.3)" in `rescan.yml` loops over the issue set under `set -euo pipefail` and calls `gh issue create --body "$body"`. The first call that fails ends the step. Every later issue of that day is not filed, and the next day meets the same issue first. The body also travels as one argument, and Linux refuses a single argument of 131,072 bytes or more (measured by the agent: 131,071 bytes pass, 131,072 do not).

**The task's premise, corrected.** Task 26.6 said the row needs a design of its own because the rescan reads it back to grade a close (Req 6.56). It does read it back. But `imageRepo` in `triage/rescan/lifecycle.go` drops the tag or digest of each entry at once, and the grade uses the repository names alone. The only other use of the entries is a copy into the evidence file's `filed_against`. So the digests in the row are read by nothing.

**What is read where today,** on main a0c38e86:

| Part | Today | Where |
| --- | --- | --- |
| The row is written | every platform manifest of the finding, joined by ", " | `triage/rescan/report.go`, `renderIssue` |
| The row is read back | split on ","; nothing else of the body's table is read by the lifecycle | `triage/rescan/lifecycle.go`, `ParseCVEIssue`, `imagesRe` |
| The grade uses it | repository names only; an issue naming no image is graded on every supported digest's SBOM | `issueManifests`, `imageRepo`, `closeAbsent` |
| Whether an issue closes | decided by the reports of the whole catalogue, not by this list | `Lifecycle` |
| The Grype step | reads `.images[]` of the issue set, the platform manifests, and scans each | `rescan.yml`, step "Grype second opinion on CRITICAL" |
| The filing | a loop in the workflow, the body as an argument, the first failure ends the step | `rescan.yml`, step with id `file_issues` |
| The summary | "new CVE issues filed: N" prints how many were built, not how many were filed | `rescan.yml`, the summary step |

The 48 cve issues in the session's saved copy of the issue list (#22 to #554) hold 144 entries with a digest and 65 with a tag, none with a bare name, and no body holds a line a second row could be mistaken for (measured by the agent).

### What changes for whom

- **The maintainer who reads a new issue:** the row lists each image once by its repository name, sorted. No digest wall. Example: #547's row would read `ghcr.io/mm-weber/dhc/cert-manager-cainjector, ghcr.io/mm-weber/dhc/cert-manager-controller, ghcr.io/mm-weber/dhc/cert-manager-webhook, ghcr.io/mm-weber/dhc/grafana, ghcr.io/mm-weber/dhc/hardened-app`.
- **A day GitHub refuses one issue:** the others are filed, the run is red and names the finding, and the next rescan files it.
- **A catalogue above about 1,290 images under one finding:** the row holds as many names as fit and a second row counts the rest. Such an issue closes as `resolved:absent`, never as fixed or removed on SBOMs.
- **Issues filed before:** read and graded as today.
- **Who needs the digests:** they are in each platform manifest's attested scan report, and the status data lists the supported digests an open finding is on.

### The design, as decided (the owner's option B)

1. **Names once.** The row names each affected repository once, sorted, without tag or digest. `Issue.Images` in the reporter's JSON keeps the platform manifests, because the Grype step scans them.
2. **A budget for the whole body.** 60,000 bytes, a constant `IssueBodyBudget` in `report.go`. A test lowers it through `Inputs.BodyBudget`. It is no policy key: it follows GitHub's limit and is no choice of a catalogue. Names that do not fit are left out from the end. A second row, `| Images left out | <left out> of <all> |`, follows the first, and only then. If the body is over the budget with no name, the first row is empty, the second reads `<all> of <all>`, and the body is still handed on.
3. **The lifecycle reads the count back.** An issue with a cut list that closes on absence is graded `resolved:absent`. Its comment and its evidence file say why, with the count. A close on coverage does not read the list and does not change. An issue filed before this change is graded as today.
4. **The filing is a script.** `scripts/file-cve-issues.sh` with a suite and a stub `gh`: labels as today, the body by `--body-file`, a refused issue named with its id in an `::error::` line, the others still filed, exit 1 at the end if any failed, counts on stdout. The workflow step calls it.
5. **The digests are not lost.** The attested scan reports hold them, and since 2026-12-22 the status data lists the digests of open findings.

**Why 60,000 and why bytes.** A body never holds more characters than bytes, so 60,000 bytes are at most 60,000 characters. The 5,536 below GitHub's number are room for `RefreshIssueBody`, which rewrites the EPSS and KEV cells of an open issue later. Its largest growth is 21 bytes, the KEV cell from `no` to `yes (listed 2026-12-25)` (measured by the agent). The EPSS cell only shrinks: `unavailable (lookup failed on <date>)` becomes a score.

**Measured on a scratch prototype of these five points** (by the agent, outside the worktree; the names and the row's wording are this spec's draft):

| Case | Result |
| --- | --- |
| 1,000 images, two manifests each | every name in the row, 46,596 characters, 46,600 bytes |
| 1,291 images | every name fits, 59,986 bytes |
| 1,292 images | 1,290 names and a second row reading `2 of 1292`, 59,972 bytes: making room for the second row costs one more name |
| 1,500 images | 1,290 names and a second row reading `210 of 1500`, 59,974 bytes |
| Three images, budget one byte under the whole body | two names and `1 of 3`; the body is exactly at the budget |
| Three images, budget 100 | no name and `3 of 3`; the body is 631 bytes and is still built |
| A cut list, the package bumped in every SBOM it names | `resolved:absent`, where the same issue uncut is `resolved:fixed` |
| A cut list with no name, the package bumped everywhere | `resolved:absent`, where today's code reads every SBOM and says `resolved:fixed` |
| The whole Go module with the prototype | one existing test fails, `TestBuildIssues_BodyHasMarkerAndRequiredSections`; six packages pass |
| The script, three issues, the second refused | `filed=2`, `failed=1`, exit 1, one `::error::` line naming `CVE-2026-0002` |
| The script, a body of 140,000 bytes | filed, the file byte for byte; the same body as one argument is refused by the system, "argument list too long" |
| The script, a zero-byte issue set | read as "nothing to file" by a plain `jq -e` check on jq 1.6; the plan has a case for it |

**How the code makes three points read.** None contradicts the decision; each is said here so the plan is exact.

- *"ParseCVEIssue unchanged"* holds for the first row and the package lines. Reading the count back needs `ParseCVEIssue` to read the second row too, because `ParseIssuesJSON` drops the body after it.
- *The cut check comes before everything else in `closeAbsent`.* A cut row with no name has an empty list, and `issueManifests` reads every supported digest's SBOM for an empty list. That is the path #325 took. So the grade is decided whatever the SBOMs say, and `issueManifests` takes that path only for an empty list with nothing left out. The evidence file of a cut list then shows the SBOMs of the images it names, and none when it names none.
- *"Handed in as an input"*: `Inputs.BodyBudget`, where zero means the constant. So the command `rescan-report` does not change, and none of the tests that build `Inputs` without it gets an unbounded or an empty row.

### Considered and not built

- **In reserve: the body carries only its run's number.** The grader reads the repositories from that run's commit on the status branch, whose message names the run (`status: <time>, run <id>`). It removes the list from the body for good. It costs a read of the status branch's history in the lifecycle and a body that names no image to a reader. Trigger: a catalogue nearing 1,400 images, where names alone pass GitHub's number. One fact for that day: under the budget the first cut list appears at 1,292 images of such names, and from there such an issue closes as `resolved:absent` only.
- **Rejected: grading every close over every image's SBOM.** That is the defect of #325 (ledger row 6.56): a package bumped in another image proves nothing about the images an issue was filed against.
- **Rejected: reading superseded digests.** A rebuild reuses its tags, so the old digest loses its tag and is no longer enumerated.
- **Rejected: shortening the digests.** A hash does not compress, and a cut digest names nothing.

## Functional requirements (EARS)

### FR-1: Each affected repository named once (Req 6.75, 6.3)

WHEN THE Scan Pipeline builds a cve issue's body THE Scan Pipeline SHALL name each affected repository once in its row of affected images, sorted, without tag or digest.

**Acceptance criteria:**

- [ ] One finding in 1,000 images of two manifests each: the row holds 1,000 names in order, the body holds no `@sha256:`, and it is at most 60,000 bytes; seen failing first at today's 236,600 bytes with 2,000 entries in the row (measured by the agent on an untouched export of the code)
- [ ] References that sort differently from their names: `app-b@sha256:...` sorts before `app@sha256:...`, and the row reads `app, app-b`; a tag is dropped like a digest
- [ ] `TestBuildIssues_BodyHasMarkerAndRequiredSections` expects the row of names in place of the two tagged references

### FR-2: The whole body held to its budget (Req 6.75)

THE Scan Pipeline SHALL hold a cve issue's whole body to 60,000 bytes, leaving out from its row's end each repository name that does not fit and stating in a second row how many are left out of how many. IF that body exceeds 60,000 bytes with no repository named THEN THE Scan Pipeline SHALL name none, state that count, and still hand that body on.

**Acceptance criteria:**

- [ ] 1,500 images: 1,290 names, the second row `| Images left out | 210 of 1500 |`, the body at most 60,000 bytes; seen failing first
- [ ] A budget equal to the whole body's length: every name, no second row. One byte less: one name fewer and the second row, the body within the budget
- [ ] A budget below the body without names: no name, `3 of 3`, the body built
- [ ] The second row exists only in a body that leaves a name out
- [ ] The budget leaves room for the cells `RefreshIssueBody` rewrites, held by a test

### FR-3: The issue set keeps every platform manifest (Req 6.3)

THE Scan Pipeline SHALL keep every platform manifest of a finding in its issue set's list of images, which its second scanner reads.

**Acceptance criteria:**

- [ ] `Issue.Images` of a finding in two images of two manifests each holds the four references, while the row names two repositories; proved by mutation

### FR-4: A cut list is graded absent, with its reason (Req 6.56)

WHEN THE Scan Pipeline closes on absence a cve issue whose row leaves a repository out THE Scan Pipeline SHALL grade it resolved:absent, never resolved:fixed or resolved:removed, and SHALL state in its comment and its evidence file why, with how many of how many were left out.

**Acceptance criteria:**

- [ ] `ParseCVEIssue` reads the second row; a body without it reads as nothing left out; a row that does not read as `<n> of <m>` reads as nothing left out
- [ ] A cut list whose named images all show the package bumped: `resolved:absent`, the first evidence line names the count; the same issue uncut is `resolved:fixed`. A cut list whose package left every named SBOM: `resolved:absent`, not removed
- [ ] A cut list with no name is `resolved:absent` and reads no SBOM: its evidence file's `sbom.read` is empty, where the same issue with nothing left out reads every manifest's
- [ ] The evidence file carries `filed_against_left_out` and `filed_against_total`; an issue with nothing left out carries neither key

### FR-5: Every other close as before (Req 6.56, 6.53)

THE Scan Pipeline SHALL grade as before this change each close on a covering statement or exception, and each cve issue whose body holds no second row.

**Acceptance criteria:**

- [ ] A covered close of a cut list keeps its label and its comment; proved by mutation
- [ ] A body with tags in its row and a body with digests in its row are read and graded as today; proved by mutation

### FR-6: A refused issue stops nothing (Req 6.76, 6.65)

WHEN THE Scan Pipeline opens cve issues THE Scan Pipeline SHALL hand each body to GitHub as a file and SHALL try every issue of that rescan. IF one of them is not opened THEN THE Scan Pipeline SHALL name that finding's identifier in an error and SHALL fail that run once every other issue was tried.

**Acceptance criteria:**

- [ ] Three issues, the second refused by the stub: two `gh issue create` calls succeed, one `::error::` line names the second finding's id and gh's message, stdout is `filed=2` and `failed=1`, exit 1; seen failing first
- [ ] A body of 140,000 bytes reaches the stub as a file, byte for byte; seen failing first with the body as an argument, or proved by mutation
- [ ] The labels are created as today: `cve`, `security`, one `severity:<name>` per severity of the aperture, a label that exists already no error
- [ ] The workflow step calls the script, keeps its exit code until the counts are step outputs, and the summary says how many were filed of how many built
- [ ] Nothing is filed twice: a finding not filed has no marker on GitHub, and `TestBuildIssues_ExcludesExisting` with the read of every cve issue (Req 6.65) already holds that a finding with a marker is not built again

### FR-7: An issue set that cannot be read is refused (Req 6.76)

IF that issue set is missing, empty as a file, or no list of issues THEN THE Scan Pipeline SHALL refuse it by name, open nothing, and fail that step.

**Acceptance criteria:**

- [ ] A missing file, a zero-byte file, a JSON object, an entry without a title: exit 2 (open question 2), one `::error::` line naming the file, `gh` not called; seen failing first
- [ ] An empty list is not a refusal: `filed=0`, `failed=0`, exit 0, `gh` not called
- [ ] A wrong number of arguments: exit 2 with the usage line

### FR-8: Seen live and recorded (Req 7.11)

THE Repository SHALL record this change's first live readings in its ledger and LOG.

**Acceptance criteria:**

- [ ] The first cve issue a scheduled rescan files after the merge: its row names repositories alone, and the summary reads "1 of 1" or the day's numbers
- [ ] That issue's later close by the lifecycle, graded on the images it names
- [ ] Ledger rows 6.75 and 6.76; one LOG entry. The cut list and the refused issue are proved by test alone and the rows say so

## Scope

### In scope

- `triage/rescan/report.go`, `lifecycle.go`, `evidence.go` and their tests; `scripts/file-cve-issues.sh` and its suite; the filing step and the summary line of `rescan.yml`; the suite's step in `validate.yml`; Req 6.3, 6.56, 6.75, 6.76; the manual, the lane diagram, `triage/README.md`, the ledger and the LOG

### Out of scope

- Task 26.7, the fix chosen by the release line of the version found now: its own task and pull request
- The issue's title (open question 1)
- The reserve design
- The step that files a supply-chain issue (Req 3.10): it also hands its body as an argument, but its body names one definition and does not grow with the catalogue
- Editing issues already filed: their rows stay as they are and are read as today
- `scripts/lifecycle-apply.sh`: its own check of `actions.json` is the plain `jq -e` form the last row of the measured table is about. Noticed, not changed here

## Dependencies

- Task 26.4's evidence file and apply job, in the tree at a0c38e86 (`triage/rescan/evidence.go`, `scripts/lifecycle-apply.sh`)
- Req 6.65's read of every cve issue, open or closed, for the dedup
- `gh issue create --body-file`: in gh 2.23.0's help text in the devcontainer (read by the agent); the runner's gh is newer

## Risks

| Risk | Likelihood | What it does | Mitigation |
| --- | --- | --- | --- |
| A person edits the second row so it no longer reads as `<n> of <m>` | low | the list counts as whole and the close is graded on the SBOMs of the names shown | the same exposure as the first row today; the manual says the table is read back; the row is one exact shape |
| The writer and the reader of the second row drift apart | low | a cut list read as whole | one test builds a cut body with the reporter and reads it with `ParseCVEIssue` (slice J1) |
| GitHub creates an issue and the call still fails, for example on a timeout | low | the script names it as not filed although it exists | the issue carries its marker, so the next rescan does not build it again; nothing is filed twice, the run is red once |
| A cut list can close as `resolved:absent` only | certain above 1,291 images under one finding | a less telling label at that size | the comment and the evidence file say why; the reserve design removes the list |
| The suite passes on one jq and not the other | medium | the zero-byte case differs: jq 1.6 in the devcontainer exits 0 on an empty input with `-e` | the check slurps its input, so it does not rest on that exit code; the suite runs in validate on the runner |
| Lanes A and B share one Go package | certain | a test that does not compile in one lane stops the other lane's tests | one after the other in one tree, or two worktrees joined before slice J1 (plan, "Side by side") |

## Open questions (the owner's calls)

Each is drafted to its recommendation. Merging this pull request without an answer takes the drafts.

### 1. The issue's title

**Today.** The title takes each reference's last path part up to the first ":". For a reference with a digest that leaves `@sha256` on the name. Example, #547: `CVE-2026-97047: HIGH in cert-manager-cainjector@sha256, cert-manager-controller@sha256, cert-manager-webhook@sha256, +2 more`.

- **A (drafted): not in this task.** The decided design names the row, not the title. Cost: none. The title stays as odd as it is.
- **B: built in phase 1 as one more slice.** The title is made from the same repository list: `CVE-2026-97047: HIGH in cert-manager-cainjector, cert-manager-controller, cert-manager-webhook, +2 more`. Cost: one slice in `report_test.go` and `report.go`, `TestBuildIssues_TitleAndLabels` gains a case with digests. Nothing reads a title back.

Why A is drafted: it keeps this change to what was decided. B is cheap and waits on nothing but the owner's yes.

**Answered:** #600 merged with A. On 2026-12-26 the owner chose B, built as task 26.6.7 in a pull request of its own.

### 2. The exit code for an issue set that cannot be read

- **A (drafted): exit 2.** `conductor/product-guidelines.md`: "Exit 2 is a refusal (the input could not be read as what it claims to be, or a tool is missing)". Example: `issues.json` is zero bytes; the script prints `::error::file-cve-issues: the issue set rescan-out/issues.json cannot be read ...; nothing filed` and exits 2.
- **B: exit 1,** as `scripts/lifecycle-apply.sh` does for its `actions.json`.

Either way the step is red and nothing is filed. A follows the written rule; B follows the nearest script.

### 3. A lint rule that holds the filing step

- **A (drafted): one rule in `scripts/lint-rescan-reads.sh`,** with its cases in the suite: the step with id `file_issues` calls `scripts/file-cve-issues.sh`, keeps its exit code (`|| rc=$?`, then `exit "$rc"`), and holds no `gh issue create` of its own. Cost: one slice. It is the only way this repository tests a workflow step before a live run; parts (k) to (q) of rule R6 hold the evidence commit and the apply step the same way. Example of what it catches: a later edit that puts `gh issue create --body "$body"` back into the step.
- **B: no rule.** The step is changed and read in review. Cost: none now; the step's shape is held by nothing.

### 4. The count in every evidence file of a cut issue

**The decision says** the absent close's evidence file carries the count, and that a close on coverage does not change.

- **A (drafted): every evidence file of a cut issue carries the two keys,** the covered close and the reopen too. Their label and comment do not change. Why: each of the three files copies the row into `filed_against`. Example: a covered close of an issue filed against 1,500 images would list 1,290 names under `filed_against` with nothing saying 210 are missing.
- **B: the absent close alone.** A covered close's file stays byte for byte as today, and its `filed_against` is silently short.

## References

- `.specs/dhc-catalogue-mvp/requirements.md`: Req 6.3, 6.56, 6.65, 6.75, 6.76 and the amendment note of 2026-12-25
- `.specs/dhc-catalogue-mvp/design.md`: Decision 7, the passage "Specified 2026-12-25"; the error-handling rows marked "from task 26.6"
- `conductor/tracks/close-comment-size_20261223/`: the track of task 26.4, whose script and suite are the pattern for phase 1's lane C
- `triage/LOG.md`, the entries on #325 (the grade read on images the issue never named) and #547
- `docs/live-evidence.md`: rows 6.56 (defect), 6.75 and 6.76 (unexercised)
