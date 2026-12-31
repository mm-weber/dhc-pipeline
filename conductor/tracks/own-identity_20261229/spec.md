# Track specification: Pull requests that do not pile up: Renovate under an identity of its own, an approval by rule, one merge command, small groups, a checksum command

## Overview

**Track ID:** own-identity_20261229
**Type:** feature
**Priority:** high (20 Renovate pull requests are open, 10 of them green and waiting; every merge Renovate makes today goes past the review rule on the owner's bypass)
**Created:** 2026-12-29
**Author:** the owner, drafted by the agent
**Spec source:** the owner's requirements text of 2026-12-28, "Requirements for dhc-pipeline: pull requests that do not pile up" (kept outside the repository; its sixteen criteria are quoted word for word under "Wording that differs from the owner's text" and in the requirements); the owner's decisions after four reviewers read that text (a GitHub App as Renovate's identity, no machine account; the answers drafted under "Open questions" are confirmed by merging this pull request); `.specs/dhc-catalogue-mvp/tasks.md` task group 34

### Description

**The question.** Twenty pull requests of Renovate (the program that follows upstream releases and opens a pull request for each) are open. Why do they pile up, and why does the one kind that does not pile up get merged without anybody's review?

**Today, measured on 2026-12-29 on main 0eaa8993.**

- **22 pull requests are open, 20 of them on a Renovate branch.** 10 are green: #450, #504, #509, #518, #521, #528, #569, #572, #573 and #622 (opened 2026-12-28). 10 are red. The other two are #401, a spike that is never merged, and #623, another track's spec, opened today.
- **A green one waits because `main` moved on.** The ruleset `main_sec` (GitHub's rules for the branch `main`) asks that a branch is up to date with `main` before its merge (`strict_required_status_checks_policy: true`). Each merge makes every other branch stale again, and its checks run again: validate took 12.5 to 19.9 minutes over its last 40 finished runs, a Renovate run 4.5 to 7.7.
- **Renovate merges into `main` without a review.** It acts with a token of the owner's account (the secret `RENOVATE_TOKEN`), and the ruleset lets the administrator bypass every rule (`bypass_mode: always`; GitHub answers `current_user_can_bypass: "always"` to that account's token). Example: #566 changed three digest lines of `chart/cert-manager/config/values-hardened.yaml` and was merged on 2026-12-19 at 19:38:51Z inside Renovate run 50530800107, by `mm-weber`, with 0 reviews. This is how criteria 3.5 and 3.12 work today.
- **Nobody can approve them either.** All 20 were opened with the owner's token, so GitHub shows the owner as their author, and GitHub lets nobody approve a pull request of their own. All 20 have 0 reviews.
- **The repository has `allow_auto_merge: false`**, so Renovate merges with a request of its own on a later run (`PUT .../pulls/<n>/merge`, which names no commit; read in Renovate 42.68.5, `lib/modules/platform/github/index.ts`, `mergePr`).
- **Renovate's commits are unsigned.** 19 of the 20 branches hold one commit, author and committer `renovate@whitesourcesoftware.com`, no signature. GitHub's documentation says that under a rule for signed commits "unsigned commits on the head branch can block a squash merge" for whoever cannot bypass (`github/docs`, `data/reusables/repositories/required-signed-commits.md`, read 2026-12-29).
- **#563 stands still since 2026-12-18.** `main` was merged into its branch from the owner's account (commit 880332fa, author the owner, committer GitHub), and Renovate reports it as "PR Edited (Blocked)". Renovate 42.68.5 decides this from the author addresses of a branch's commits alone (`lib/util/git/index.ts`, `isBranchModified`: every author other than its own and the ones `gitIgnoredAuthors` lists makes a branch "modified"; the committer is not read).
- **No check of a pull request asks an upstream whether a rewritten value is right.** `scripts/check-authenticity.sh` runs in `rescan.yml` alone (line 643), once a day and after the merge; `validate.yml` runs its unit tests (line 653). A refresh verifies the value inside Renovate's own run (Req 3.8), and nothing repeats it before the merge.

**The twenty, by what holds each.** The cause of a red check is taken from the owner's text and was not read again from the logs here.

| Pull request | What it updates | Checks | What holds it | Served by |
| --- | --- | --- | --- | --- |
| #450 | the e2e probe image (`e2e.yml`) | green | a review nobody can give, and "up to date" | part 2 |
| #504, #518 | the image tag of valkey and of grafana in their charts | green | the same | parts 3 and 2 |
| #509 | `golang.org/x/vuln` in `build.yml` | green | the same | part 2 (it stays alone, 3.22) |
| #521 | BuildKit in `build.yml` | green | the same | part 2 |
| #528 | a Go module pin in the three cert-manager definitions | green | the same | part 2 |
| #569 | `actions/upload-pages-artifact` | green | the same | part 2 |
| #572, #573, #622 | cert-manager 1.22.0, its chart, grafana's chart 15.6.0 | green | the same | part 2 |
| #508, #519 | ginkgo and gomega; each also raises the `go` line of `test/go.mod` from 1.26.0 to 1.26.7 | red | `lint-pins.sh` wants `go-version` in `validate.yml` (line 863) and `e2e.yml` (line 137) equal to that line | part 3 |
| #412, #501, #570, #571 | helm 4.3.3, cosign 2.6.6, syft 1.58.0, grype 0.124.0 | red | the checksum is recorded by a person (`install-tool.sh`: "the design, not a defect") | part 4 |
| #563 | pyyaml 6.0.5 | red | its hashes are recorded by a person, and Renovate holds it as edited | part 4 |
| #397, #418 | grafana 13.1.13, the build layer | red | the decision on grafana's own binary | not covered |
| #503 | Renovate 42.99.0, the npm half alone | red | cause not found | not covered |

**Why the two kinds that merge by themselves are not among the twenty.** A digest update of a chart's image pin (3.12) and a patch of a from-source upstream (3.5) are merged by Renovate on its next run, by bypass. Of the 20 open ones none is of these two kinds.

### What changes for whom

- **Renovate:** it acts as a GitHub App (an identity GitHub gives to a program, with permissions of its own, where today it borrows a person's account). The App can bypass no rule. Its commits are signed by GitHub.
- **A digest update or a from-source patch:** a job compares each changed line with what 3.5 and 3.12 admit and asks the origin whether each new value is right. It approves, and Renovate merges under the same rules as everyone. Anything else waits for a maintainer.
- **The owner:** one command merges the chosen pull requests one after another: rebase, wait for the checks, merge, next. One command prints what a publisher states about a new checksum; the owner still records it.
- **The owner's own pull requests:** nothing changes. See "An accepted exception".

### The design, as drafted

**Part 1, Renovate's own identity (Req 3.16 to 3.19).**

1. **A GitHub App owned by the owner's account, installed on this repository alone.** No machine account (a second user account for a program), by the owner's decision.
2. **A token for one run.** `renovate.yml` starts with `actions/create-github-app-token`, pinned by commit (v3.5.0 is acaece7d, published 2026-12-18, read 2026-12-29). It turns the App's key into a token that lives one hour and is revoked when the job ends. A Renovate run takes under 8 minutes. The key and the App's client id are secrets of an environment (GitHub's named place for a job's secrets, with a rule for which branches may use it) named `renovate` that serves `main` alone, so a workflow on a pull request branch cannot read them.
3. **GitHub signs the commits.** With `platformCommit: "enabled"` Renovate creates each commit through GitHub's API, and GitHub signs a commit an App makes that way. In 42.68.5 the default `auto` already turns this on for an App's token (`lib/modules/platform/github/scm.ts`); the value is written out so that it does not rest on a default.
4. **A step before Renovate asks GitHub whether this identity can bypass.** `scripts/check-no-bypass.sh` reads each ruleset of the default branch with the run's token. Anything but `current_user_can_bypass: "never"` fails the run before Renovate starts, and so does an answer without that field (3.17).
5. **An approval by rule.** A second workflow runs when a pull request of that identity opens or gains commits. It runs `main`'s code alone (GitHub's trigger `pull_request_target` starts the workflow file of the default branch, not the one in the pull request), fetches the pull request as files to read, never to run, and decides with `scripts/admit-renovate.sh`:
   - **A chart digest (3.12):** a file the chart-pin managers read; each changed line differs from its old line in the 64 hex digits of a `sha256:` value alone; the image lies in the registry namespace; its tag is unchanged. The value is right when the registry states that digest for that tag.
   - **A from-source patch (3.5):** an `image/<name>/image.yaml` whose product record is of the from-source kind; the version rises in its patch part alone. A commit that changes while the version stays is not admitted (open question f, decided by the owner on 2026-12-31). The file is admitted when it equals, byte for byte, what `main`'s own `scripts/refresh-definition.sh` writes from the base's file for that version. The value is right when `main`'s `scripts/check-authenticity.sh`, run on the pull request's files, reports that definition's signal as verified (the owner's decision e).
   - **Never admitted:** an added, deleted or renamed file, a changed file mode, a second commit or a commit of another author, any other file.
6. **Three outcomes, as every check here has them.** Approved: an approving review on the head commit. Not admitted: no approval, an earlier one withdrawn, the file and line named, the job green, since the pull request simply waits for a maintainer. A value that differs from its origin, or a read that failed: no approval, the job red, exit 1 and exit 2.
7. **The approval comes from a second, small App** whose key sits in an environment of its own, `renovate-approve`, that serves `main` alone. Open question d says why not GitHub's own token.
8. **`dismiss_stale_reviews_on_push` becomes `true` in `main_sec`:** GitHub then withdraws an approval when the diff changes, whether or not the job runs. Open question a.

**Part 2, one command merges the chosen pull requests (Req 7.27 to 7.31).** `scripts/merge-prs.sh <number> ...`, run by a maintainer. For each number in order: read it; rebase it onto `main` in a local clone when it is behind (the bot stays author, the maintainer becomes committer and signs); push with a lease (git refuses the push when the branch is no longer the commit the command read); wait for every check the live ruleset requires; merge exactly the commit it checked. Its details are specified after the live test below, in a pull request of their own.

- **"Its own change differs" is defined exactly:** per file, its status, its two modes and its removed and added lines in order, taken against the merge base, without context lines and without line numbers. Two changes are equal when these are equal for every file.
- **No bypass, although the maintainer's token could.** GitHub's merge request applies an administrator's bypass unasked (#566: 0 reviews). So the command merges solely when GitHub itself reports nothing unmet (merge state `clean`). Measured with the owner's token on 2026-12-29: #572 reads `BLOCKED` and `REVIEW_REQUIRED`, so GitHub reports the state without the bypass.
- **Safe to run again.** It keeps no state of its own. A number already merged is passed over.
- **It does not race Renovate.** It waits while a Renovate run is under way, pushes with the lease, and names the commit in its merge request.

**Part 3, small groups and pins that move together (Req 3.20 to 3.22).** Two rules in `renovate.json5`: one group for the minor and patch updates of the libraries `test/go.mod` requires, one for the version updates of catalogue image pins under `chart/`. A task after each Go module update, `scripts/sync-go-version.sh`, writes the `go` line into every `go-version` the pin lint holds equal to it.

**Part 4, a command checks a new checksum, a person records it (Req 7.32 to 7.35).** `scripts/check-pin.sh <tool or package> <version>` downloads what the pin covers, prints its sha256, what the publisher states and whether a signature holds, and changes no file. It prints the ready line to record solely when a statement of the publisher agreed and none disagreed or went unread.

### Definition of done

Measured with the queries of this spec, 14 days after the old token is revoked:

1. **0** pull requests merged by the Renovate identity without an approving review (today: every one; #566).
2. **At most 8** open Renovate pull requests (today 20), and **0** of them green for more than 7 days (today 10; the oldest, #450, is open since 2026-11-26).
3. **20 of 20** Renovate pull requests of today accounted for in the plan's transition table: merged, replaced by a named successor, or named with its reason.
4. **16 of 16** new criteria with a ledger row that is exercised or carries one of the reasons Req 7.11 admits.

### Why "up to date" stays required

Reviewers asked for the reason on record. A green check says what was true against the `main` of that hour. Example: #621 (merged 2026-12-28) added the rule that a workflow's secrets are declared. A pull request checked on the 27th whose workflow names an undeclared secret (made up) would still show green on the 29th. This catalogue's product is a verdict with its evidence, so a green measured against a `main` that no longer exists is not accepted as evidence, and `scripts/lint-governance-policy.sh` fails validate when the setting is off. The price is the pile this track removes: after each merge every other branch runs 12 to 20 minutes of validate again. GitHub's own answer, a merge queue, is offered for repositories of an organization and not of a user account (`github/docs`, `data/reusables/gated-features/merge-queue.md`, read 2026-12-29).

### An accepted exception

The owner's own pull requests have no second reviewer. GitHub lets nobody approve their own pull request, so the merge command cannot merge them, and they keep the bypass (register row M16, `SECURITY.md` "Governance"). After this track the bypass is used by a person for that person's own pull requests, and no longer by a program.

## Functional requirements (EARS)

Each requirement below is a criterion of `.specs/dhc-catalogue-mvp/requirements.md`, word for word. The acceptance boxes say how a building pull request shows it. A box is ticked by the pull request that meets it, never before.

### FR-1: Renovate under an identity of its own (Req 3.16 and 3.17, new)

THE Renovate Automation SHALL act on this repository under an identity of its own, which is no maintainer's account and which no ruleset of this repository lets bypass a rule, holding solely those permissions its pull requests, its merges, its Dependency Dashboard (3.4) and its alert read (3.14) need, and SHALL give each pull request solely commits that GitHub reports as verified.

IF a ruleset of this repository's default branch lets that identity bypass a rule, or GitHub's answer to that question cannot be read, THEN THE Renovate Automation SHALL fail that run before it changes anything, naming that ruleset.

**Acceptance criteria:**

- [ ] A Renovate run under the App ends green, and each pull request it opened or updated in that run has the App as author and commits GitHub reports as verified
- [ ] The App's permissions are the eight of owner action 1 and no other; each is named in `renovate.yml`'s head comment with what it serves
- [ ] `scripts/check-no-bypass.sh` runs before Renovate's own step. Seen failing first, each: the answer `always` (what the owner's token gets today), any other value than `never`, an answer without the field, a refused read
- [ ] `catalogue-policy.yaml` declares the job's environment `renovate` and its two secrets, and no longer `RENOVATE_TOKEN` (Req 7.7, 7.10)
- [ ] The trust-boundary table of `docs/user-manual.md` has a row for `actions/create-github-app-token` (`scripts/lint-trust-table.sh`)

### FR-2: An approval by rule (Req 3.18 and 3.19, new)

WHEN a pull request of that identity opens or gains commits THE CI Pipeline SHALL run solely code of this repository's default branch, SHALL compare its changed lines with what 3.5 and 3.12 admit and each value a changed line writes with what that value's origin states, and SHALL approve that commit solely on finding every changed line admitted and every such value equal.

IF a changed line is not admitted, a file is added, deleted, renamed or changed in its mode, that pull request holds more than one commit or a commit of another author, or its change or an origin cannot be read whole, THEN THE CI Pipeline SHALL give no approval, SHALL withdraw an approval it gave to an earlier commit of that pull request, and SHALL name that file and that line or that reason; and IF a value a changed line writes differs from what its origin states THEN THE CI Pipeline SHALL in addition fail that run naming both values.

**Acceptance criteria:**

- [ ] The three digest lines of #566 replayed as a fixture are approved; #504's lines (a tag changes too) are not, by file and line
- [ ] The two files of #350 (valkey 9.1.2 to 9.1.3) replayed as a fixture are approved; the three of #572 (cert-manager 1.21.3 to 1.22.0, a minor) are not
- [ ] Seen refused, each by its own test: an added file, a deleted file, a renamed file, a changed mode, a second commit, a commit of another author (#563's shape), a change that cannot be read whole, an origin that cannot be read
- [ ] A digest the registry does not state for that tag, and a commit whose signal does not verify, each turn the job red and name both values
- [ ] An approval given to an earlier commit is gone after a commit that is not admitted
- [ ] The workflow file is started by `pull_request_target`, checks out `main`, and no step runs a file of the pull request; `scripts/lint-workflow-policy.sh` admits that trigger in this one workflow alone
- [ ] The approving App's key is a secret of the environment `renovate-approve`, which serves `main` alone; both are declared in `catalogue-policy.yaml`

### FR-3: A go line and its workflow versions move together (Req 3.20, new)

WHEN an update raises a Go module's `go` line THE Renovate Automation SHALL change, in that same pull request, every workflow `go-version` that this repository's pin check holds equal to that line.

**Acceptance criteria:**

- [ ] On #508's tree (`go 1.26.7` in `test/go.mod`) the task writes `'1.26.7'` to `validate.yml` line 863 and `e2e.yml` line 137, changes nothing else, and `scripts/lint-pins.sh` passes
- [ ] The four `'1.25.7'` lines of `triage/rescan/go.mod` (`validate.yml` 950, `rescan.yml` 140, `build.yml` 1645 and 1705) stay as they are
- [ ] Which lines belong to a module is read from the pin check itself, with no second copy of that rule
- [ ] Each command a rule of `renovate.json5` names is admitted by `renovate.yml`'s list of allowed commands, held by a test

### FR-4: Two small groups (Req 3.21 and 3.22, new)

THE Renovate Automation SHALL open one pull request for all pending minor and patch updates of libraries that test/go.mod requires, and one for all pending version updates of catalogue image pins under chart/.

THE Renovate Automation SHALL keep out of those groups each update of image content, of a scanner, of a checksum-pinned tool, of its build layer and each major version.

**Acceptance criteria:**

- [ ] ginkgo and gomega (#508, #519) resolve to one group; valkey's and grafana's image version under `chart/` (#504, #518) resolve to one group
- [ ] A digest update of a chart's image pin stays outside that group and keeps its automerge (Req 3.12)
- [ ] Kept out, each shown on a real dependency: `cert-manager/cert-manager` in `image/` (image content), `aquasecurity/trivy` and `golang.org/x/vuln` (a scanner), `helm/helm` (a checksum-pinned tool), `dhi.io/build` (the build layer), a major of ginkgo

### FR-5: One command merges the chosen pull requests (Req 7.27 to 7.31, new)

WHEN a maintainer runs this repository's merge command with pull request numbers THE Repository SHALL take them one at a time in that order: bring one up to date with its default branch, wait for every check that branch's ruleset requires, merge it, and take its successor next; and SHALL pass over, naming it, each number that is already merged.

THE Repository SHALL merge, in that command, solely a commit whose required checks it has read as passed, naming that commit in its merge request to GitHub, and SHALL use no bypass of a rule.

IF a pull request's own change after its update differs from its change at that command's start THEN THE Repository SHALL stop without merging it, naming each file that differs.

IF a required check fails, or within that command's declared time a required check is missing or has not ended or a required approval is not given, or an update meets a conflict, or that pull request's branch has moved since that command read it, THEN THE Repository SHALL stop, SHALL merge neither that pull request nor any after it, and SHALL name that reason and each number left.

WHEN that command brings a Renovate branch up to date THE Repository SHALL leave it in a state in which Renovate still updates it.

**Acceptance criteria:**

- [ ] Three pull requests named in one call are merged in that order, each after its own rebase and its own green checks, with no bypass: each merged pull request shows an approving review and the seven required checks on the merged commit
- [ ] The merge request names the commit; a branch that moved in between is not merged
- [ ] "Own change" is the record defined under "The design, as drafted"; a rebase that leaves it equal goes on, one that changes it stops and names each file
- [ ] Seen stopping, each: a failed check, a check missing at the declared time's end, an approval missing at that time's end, a conflict, a branch that moved. Each names the reason and the numbers left
- [ ] A second run with the same numbers passes over the merged ones and goes on with the first one left
- [ ] After the command's rebase of a Renovate branch, Renovate's next run does not report that branch as edited
- [ ] The declared time is a value of `catalogue-policy.yaml`, admitted by its schema (Req 7.12)

### FR-6: One command checks a new checksum (Req 7.32 to 7.34, new)

WHEN a maintainer runs this repository's checksum command with a pinned tool or Python package and a version THE Repository SHALL download each file that pin covers and print its sha256, each checksum its publisher states for it with that statement's address, and, for a file its publisher signs, whether that signature holds and who signed, and SHALL change no file.

IF a downloaded file differs from a published checksum or its signature does not hold THEN THE Repository SHALL fail that run naming both values and SHALL print no line to record.

IF a publisher states neither a checksum nor a signature, or one cannot be read, THEN THE Repository SHALL say so for that file and SHALL NOT call it verified.

**Acceptance criteria:**

- [ ] `scripts/check-pin.sh helm 4.3.3` (#412) and `scripts/check-pin.sh cosign 2.6.6` (#501) print the sha256, the publisher's statement with its address and the ready line; the tree is unchanged afterwards
- [ ] `scripts/check-pin.sh pyyaml 6.0.5` (#563) prints one hash line for each file the pin covers
- [ ] Each of the 11 pinned tools and 4 pinned Python packages is known to the command; a twelfth tool without an entry fails validation by name
- [ ] Seen failing first: a download that differs from the published checksum, a signature that does not hold. Neither prints a ready line
- [ ] A statement that cannot be read, and a publisher who states nothing, are each said in words, and the word "verified" does not appear for that file
- [ ] The output says in one line when a checksum comes from the same release as the file: that shows the download is whole, not that the release is the publisher's (the owner's "Limit")

### FR-7: Renovate writes no checksum (Req 7.35, new)

THE Renovate Automation SHALL write no checksum of a pinned tool or Python package into a pull request.

**Acceptance criteria:**

- [x] A test holds that no manager of `renovate.json5` captures a `_SHA256=` line of `scripts/install-tool.sh` or `scripts/install-scanners.sh` or a `--hash` line of `.github/requirements-ci.txt`, and that no task runs on their branches. Seen failing first against a manager that does capture one

### FR-8: The twenty open pull requests are accounted for

WHEN Renovate's identity changes THE Repository SHALL leave no pull request of Renovate that only a bypass merges, and SHALL record for each of today's twenty whether it was merged, replaced by a named successor, or closed with its reason.

**Acceptance criteria:**

- [ ] The plan's transition table has 20 rows and each has one of those three ends
- [ ] No open pull request on a `renovate/` branch has a person's account as author
- [ ] The old token is revoked and the secret `RENOVATE_TOKEN` deleted after one whole run under the App ended green and opened a pull request, not before

### FR-9: Specified before it is built (this pull request)

THE Repository SHALL hold sixteen new criteria, their design, their tasks and their ledger rows before any of them is built.

**Acceptance criteria:**

- [x] `requirements.md` holds 3.16 to 3.22 and 7.27 to 7.35; the EARS validator reads 218 criteria and none of the sixteen fails
- [x] `scripts/lint-live-evidence.sh` counts 218 criteria, each new one with a row that says what it waits for
- [x] `tasks.md` group 34 covers each of the sixteen
- [x] No file outside documents is changed

## Wording that differs from the owner's text

**The numbers moved by three.** The owner's text numbers the nine criteria of Requirement 7 as 7.24 to 7.32 and says "take the next free ones if others came first". On 2026-12-29 at 13:14 UTC pull request #623 (track one-image_20261229) took 7.24 to 7.26 and task group 33. So the nine stand here as 7.27 to 7.35, in the owner's order (the owner's 7.24 is 7.27, and so on up to 7.32, which is 7.35), and this track's task group is 34. Requirement 3's numbers, 3.16 to 3.22, are the owner's. Every number below is the new one.

Eight of the sixteen criteria are the owner's words unchanged: 3.20, 3.21, 3.22, 7.28, 7.31, 7.33, 7.34 and 7.35. Eight differ. Four of them had to change for the validator: `.claude/skills/ears-notation/scripts/ears-validator.js` fails a criterion on a lowercase keyword (7.27 "then", 7.29 "when", 7.32 "where") and on the word "can" (3.17). Two of the four (7.29, 7.32) differ for that reason alone.

| Criterion | The owner's text | This spec | Reason |
| --- | --- | --- | --- |
| 3.16 | "... holding solely those permissions its pull requests, its merges and its alert read (3.14) need." | adds "its Dependency Dashboard (3.4)" among what permissions serve, and "SHALL give each pull request solely commits that GitHub reports as verified" | Finding: Renovate writes the dashboard as an issue, which needs the Issues permission. Finding: `main_sec` requires signed commits, and GitHub's documentation says unsigned commits on a branch block a squash merge for whoever cannot bypass. Without this the new identity could merge nothing |
| 3.17 | "IF that identity can bypass a rule of its default branch's ruleset THEN ..." | "IF a ruleset of this repository's default branch lets that identity bypass a rule, or GitHub's answer to that question cannot be read, THEN ..." | Validator: "can". Finding: an anonymous read of a ruleset comes back without `current_user_can_bypass` (measured 2026-12-29); a check that reads a missing field as "no bypass" would pass on the wrong answer |
| 3.18 | "WHEN a pull request of 3.5 or 3.12 opens or gains commits THE CI Pipeline SHALL compare its changed lines with what that criterion admits and SHALL approve that commit solely when every changed line is admitted." | the trigger is "a pull request of that identity"; adds "SHALL run solely code of this repository's default branch" and the comparison of each written value with its origin | Finding: whether a pull request is "of 3.5 or 3.12" is what the comparison decides, so it cannot be the trigger. Finding: a job that runs the pull request's own copy of the check approves whatever that copy says. The owner's decision e: the value is checked too, since a digest of the right shape need not be the right digest. "solely when" became "solely on finding", so that no keyword stands in lowercase |
| 3.19 | "IF a changed line is not admitted THEN THE CI Pipeline SHALL give no approval, SHALL withdraw an approval ..., and SHALL name that file and that line." | adds the cases that are no changed line: a file added, deleted, renamed or changed in its mode, more than one commit, a commit of another author, a change or an origin that cannot be read whole; adds a failed run for a value that differs | Finding of the review: a rename, a mode change or a second commit changes no line that a line check sees. #563 carries a second commit of another author today. Finding: GitHub cuts long diffs short, and a check that reads half a diff approves the half it saw |
| 7.27 (the owner's 7.24) | "... merge it, then take its successor." | "... merge it, and take its successor next; and SHALL pass over, naming it, each number that is already merged." | Validator: lowercase "then". Finding of the review: after a stop (7.30) the maintainer runs the command again with the same numbers; it has to be safe to do so |
| 7.29 (the owner's 7.26) | "... differs from its change when that command started ..." | "... differs from its change at that command's start ..." | Validator: lowercase "when". The meaning is unchanged |
| 7.30 (the owner's 7.27) | "IF a required check fails, is missing or has not ended within that command's declared time, a required approval is missing, or an update meets a conflict THEN ..." | the approval is "not given within that time"; adds "or that pull request's branch has moved since that command read it" | Finding: with `dismiss_stale_reviews_on_push` on, the command's own rebase can withdraw the approval, and the approval job gives it again a minute later; "missing" read at once would stop every run. Finding: a Renovate run every four hours can move a branch between the command's read and its push |
| 7.32 (the owner's 7.29) | "... and, where its publisher signs it, whether that signature holds ..." | "... and, for a file its publisher signs, whether that signature holds ..." | Validator: lowercase "where". The meaning is unchanged |

**Neighbouring criteria are unchanged, except 3.5 since 2026-12-31** ("digest or patch" became "patch", open question f). 3.5 and 3.12 say what merges without a person; 3.18 and 3.19 say who approves it. 7.7 and 7.10 already ask that each secret and each environment a job names is declared. 9.1 names the "single-maintainer bypass posture"; it stays true for the owner's own pull requests.

## The owner's actions

Nothing below is done by a pull request. Each step says what it changes and how it is undone. Steps 1 to 6 come before task 34.13, step 7 before task 34.14, step 9 after task 34.12 and before the live test, steps 10 and 11 last. **Neither key passes through chat, a pull request, an issue or a log:** the browser saves it as a file, one command reads that file, the file is deleted.

1. **Create the App for Renovate.** GitHub, the owner's account: Settings, Developer settings, GitHub Apps, New GitHub App. Name: free, GitHub wants it unique across GitHub (a suggestion: `dhc-renovate` followed by a word of the owner's). Homepage URL: this repository's address. Webhook: "Active" unticked. "Where can this GitHub App be installed?": "Only on this account". Repository permissions, these eight and no other:

   | Permission | Level | What it serves |
   | --- | --- | --- |
   | Contents | read and write | branches and commits of its pull requests; the merge of 3.5 and 3.12 |
   | Pull requests | read and write | opening, updating and merging them |
   | Issues | read and write | the Dependency Dashboard (Req 3.4) |
   | Commit statuses | read and write | Renovate's own status lines (`renovate/artifacts`, the release age of Req 3.7) |
   | Workflows | read and write | a pull request that changes a file under `.github/workflows/`; GitHub refuses that push without it |
   | Dependabot alerts | read | the fix pull requests of Req 3.14 |
   | Checks | read | reading whether a branch is green |
   | Metadata | read | GitHub sets it for every App |

   Left out on purpose, against Renovate's own list for an App: Administration read (42.68.5 reads a branch's rules through `rules/branches`, which needs none; unverified until the first run), Members read (a permission of organizations), Checks write (Renovate creates no check run; unverified until the first run). **Changes:** an App exists that is installed nowhere and holds no key. **Undone by:** the App's page, Advanced, "Delete GitHub App".
2. **Generate its key.** The App's page, "Private keys", "Generate a private key". The browser saves a `.pem` file. **Changes:** one key exists; whoever holds the file can act as the App wherever it is installed. **Undone by:** deleting that key on the same page.
3. **Install it on this repository alone.** The App's page, "Install App", the owner's account, "Only select repositories", this repository. **Changes:** the App can act here with the eight permissions. **Undone by:** Settings, Applications, Installed GitHub Apps, Configure, "Uninstall" (or "Suspend", which keeps the settings).
4. **Create the environment `renovate` for `main` alone.** This repository: Settings, Environments, New environment, name `renovate`; "Deployment branches and tags": "Selected branches and tags", one rule `main`; no reviewers, no wait timer. **Changes:** a job that names this environment gets its secrets solely when it runs for `main`. **Undone by:** deleting the environment (its secrets go with it).
5. **Put the App's client id and key into that environment.** From the owner's own terminal, never pasted anywhere: `gh secret set RENOVATE_APP_PRIVATE_KEY --env renovate --repo <owner>/<repo> < <the .pem file>`, then `gh secret set RENOVATE_APP_CLIENT_ID --env renovate --repo <owner>/<repo> --body <the Client ID from the App's page>`, then `DHI_USERNAME` and `DHI_TOKEN` the same way, with the values the repository's secrets of those names hold (added 2026-12-30: `scripts/lint-workflow-policy.sh` has every secret of a job that names an environment declared as that environment's, and `scripts/preflight.sh` looks for it there), then delete the `.pem` file. **Changes:** the job `renovate` can ask GitHub for a one-hour token once task 34.13 is merged. Until then nothing reads them. **Undone by:** `gh secret delete <name> --env renovate`.
6. **Leave "Allow GitHub Actions to create and approve pull requests" off.** Settings, Actions, General, "Workflow permissions". Its state could not be read here (`GET /repos/<owner>/<repo>/actions/permissions/workflow` answered 403; it needs the administrator). **Changes:** nothing, if it is off already. If the owner overrules open question d, this is the switch to turn on, and it is undone by turning it off.
7. **Create the second App, for the approval, the same way.** Steps 1 to 5 again with: a name of its own; one repository permission, Pull requests read and write (Metadata read comes with it); environment `renovate-approve`, again for `main` alone; secrets `APPROVE_APP_CLIENT_ID` and `APPROVE_APP_PRIVATE_KEY`. **Changes:** an identity that can review, comment on and close pull requests here and can neither push nor merge. **Undone by:** uninstalling or deleting that App; deleting the environment.
8. **Add neither App to a ruleset's bypass list.** Nothing to do; it is the state today. `scripts/check-no-bypass.sh` fails Renovate's run if it ever changes (Req 3.17).
9. **Apply the ruleset after task 34.12 is merged.** `gh api --method PUT repos/<owner>/<repo>/rulesets/20716271 --input .github/rulesets/main_sec.json`, between two rescans (the daily one starts at 06:17 UTC and compares GitHub's ruleset with the committed file). **Changes:** an approval is withdrawn when a pull request's diff changes. **Undone by:** reverting that pull request and running the same command again.
10. **Close today's Renovate pull requests** as the transition table of the plan says, after the first run under the App ended green. **Changes:** each closed one is opened again by the App on a later run. **Undone by:** reopening it, while its branch exists.
11. **Revoke the old token, last.** After one whole run under the App ended green: `gh secret delete RENOVATE_TOKEN --repo <owner>/<repo>`, then Settings, Developer settings, Personal access tokens, the token, "Revoke". **Changes:** nothing acts as the owner any more without the owner. **Cannot be undone:** a revoked token stays revoked. Going back would mean a new token and a revert of task 34.13, which is why this step is last.

## The live test

**Why.** Four things decide how the merge command is built, and none of them is answered by a document. The owner asked for them to be measured once the App exists and before the merge command is specified in detail. Nobody can approve a pull request opened with their own token, so none of this can be measured today.

**On what.** One real pull request the App opened against `main`, of a kind Renovate does not merge by itself (a version update), with `main_sec` as it then stands. No test ruleset is needed. If one is used after all, it is created after the day's rescan has ended and deleted the same day, and no rescan is dispatched in between: `scripts/check-governance.sh` fails on every active branch ruleset GitHub holds that has no committed file.

| # | Question | How it is read | What it decides |
| --- | --- | --- | --- |
| 1 | Does an approval survive a rebase that leaves the diff unchanged? | the owner approves; the branch is rebased onto `main` with the bot kept as author; the reviews are read again | whether the command waits for a new approval after each rebase (7.30) |
| 2 | Is an approval withdrawn when the diff changes? | one more line is pushed to the branch, the reviews are read, the line is removed again | whether GitHub's own withdrawal works beside the job's (open question a) |
| 3 | Does the approving App's review count as the required one? | after the approval job's first approval: `reviewDecision` and the merge state of that pull request | whether the second App carries part 1 at all (open question d) |
| 4 | Does Renovate still take the branch as its own after that rebase? | the next Renovate run's log for that branch, and the Dependency Dashboard | whether 7.31 holds as designed (open question c) |
| 5 | Does GitHub ask for a second approval on a pull request an App opened? | `require_extra_approval_for_unattributed_changes` is on in `main_sec`; GitHub documents it for Copilot's pull requests alone | whether one approval is enough |
| 6 | Does a pull request that is approved, green and up to date read as mergeable without bypass, with the owner's token? | its merge state, before and after each of the three is taken away | the command's proof that it used no bypass (7.28) |
| 7 | Does a squash merge pass the rule for signed commits when the branch's commits are GitHub's for the App, and when they are the maintainer's with the bot as author? | Renovate's first merge of an approved pull request; the merge state after question 1's rebase | whether 3.16's "verified" and the owner's decision c are enough |
| 8 | Does the App's token get an answer to "can I bypass"? | the first run of `check-no-bypass.sh` under the App | whether 3.17's check reads the field it is built on |
| 9 | Does a job started by `pull_request_target` get the secrets of an environment that serves `main` alone? | the approval job's first run | where the approving key can live |

**Recorded** in a pull request of its own (task 34.15), which also fixes the merge command's details. A "no" to question 3 or 9 changes the design of part 1 and goes back to the owner before anything else is built on it.

## The transition for the twenty open pull requests

**Today.** All 20 were opened with the owner's token. The owner cannot approve them, and Renovate under the App does not take them for its own: 42.68.5 lists the pull requests of its own user alone (`lib/modules/platform/github/index.ts`, `getPrList`), and their commits have an author the App is not.

**Recommended: close them and let the App open each again.**

1. Before the switch, the owner merges by bypass whatever is green and wanted, as today. What is merged needs no successor.
2. Task 34.13 is merged with the old pull requests still open, so that going back stays one revert. The first run under the App ends green. Read in 42.68.5 and unverified live: it leaves a branch alone whose commits have another author, and GitHub refuses a second pull request for a branch that has one, which Renovate logs as a warning.
3. One pull request is closed first, #450, with a comment that says why, and its branch is deleted. The next run has to open it again under the App: its own author, commits verified, open to an approval. Then the others are closed the same way.
4. Renovate opens at most 2 pull requests an hour by default (`prHourlyLimit`) and runs every 4 hours, so 18 successors take about 9 runs, a day and a half. Unverified: that the App opens an update again whose earlier pull request was closed under another author.

**Acceptance for each of the twenty** (the plan's table records the end of each):

| Today | End | Accepted when |
| --- | --- | --- |
| #504 and #518 (image versions under `chart/`) | one successor, the group of 3.21 | it names both; opened by the App; commits verified |
| #508 and #519 (ginkgo, gomega) | one successor, the group of 3.21 | it changes `go-version` in two workflows too (3.20); the pin lint is green |
| #450, #509, #521, #528, #569, #572, #573, #622 | a successor each, or merged before the switch | opened by the App; commits verified; a review can be given |
| #412, #501, #570, #571, #563 | a successor each | the version line alone (7.35); red until the owner records the checksum with `scripts/check-pin.sh`; the owner's commit on that branch is signed |
| #397, #418, #503 | a successor each, still red | named in the table with its reason; outside this track |

**What you give up:** the history of 20 pull requests moves to closed ones, and for a day and a half fewer updates are open than exist.

**The other choice, not recommended:** keep them, with `gitIgnoredAuthors` for the old author address and `ignorePrAuthor`. Renovate would go on updating them, and they would stay pull requests of the owner's account that the owner can never approve, so each one still merges by bypass alone.

## Scope

### In scope

- This pull request: the sixteen criteria, the design, task group 34, the ledger rows, this track
- Later, each in a pull request of its own from `main`: tasks 34.2 to 34.16 as the plan splits them
- The owner's eleven actions, the live test, the transition

### Out of scope

- #397 and #418 (the decision on grafana's own binary) and #503 (cause not found): the owner's text leaves them out
- A second person as reviewer. The owner's own pull requests keep the bypass
- A merge queue: GitHub offers it for repositories of an organization, and this one belongs to a user account
- A machine account (a second user account for a program): the owner decided against it
- Narrowing 3.5 or 3.12. What merges without a person stays what it is today; who approves it changes
- Writing a checksum by program. `scripts/install-tool.sh` calls a person's recording "the design, not a defect", and it stays so
- The preflight command (Req 7.21 to 7.23, tasks 32.2 and 32.3): the new secrets and environments are declared for it; building it is that track's work

## Dependencies

- The owner's actions 1 to 7, for tasks 34.13 and 34.14; action 9 for the live test
- `actions/create-github-app-token` v3.5.0 (commit acaece7d8da19e4b5d04e168913c70a76932682e, published 2026-12-18)
- Renovate 42.68.5 as pinned in `renovate.yml`: every statement about its behaviour here was read in that version's source
- `scripts/refresh-definition.sh` and `scripts/check-authenticity.sh` as they stand on `main`: the approval reuses both and changes neither

## Risks

| Risk | Likelihood | What limits it |
| --- | --- | --- |
| The approving App's review does not count as the required one (live test 3) | unknown | it is the first thing read after task 34.14; a "no" goes back to the owner with the Actions token as the other choice |
| GitHub asks for two approvals on an App's pull request (live test 5) | unknown | the same; turning `require_extra_approval_for_unattributed_changes` off is a ruleset change the owner decides |
| Renovate cannot merge an approved pull request for a reason not seen here | medium | the merge command merges it; nothing merges unreviewed either way |
| A key leaks | low | each key is readable by a job for `main` alone; a token lives one hour; a key is deleted on the App's page and a new one set in one command |
| The replay of a refresh differs from Renovate's although the change is right (`refresh-definition.sh` changed on `main` after Renovate ran it) | medium | no approval, the job stays green, the pull request waits; Renovate's next rebase writes it with `main`'s script |
| A catalogue image is rebuilt between Renovate's run and the approval job, so the registry states a newer digest | low (rebuilds run once a day) | the job turns red and names both digests; Renovate's next run brings the new one |
| One red member holds a whole group (a valkey failure holds grafana's version) | medium | the group is two charts and two libraries today; a member is taken out with a rule if it happens twice |
| The switch leaves fewer open updates for a day and a half | certain | the transition table names each; `prHourlyLimit` is raised for those days if the owner wants |
| Several statements about GitHub rest on its documentation or on one reading, not on a measurement with an App's token | certain | each is a numbered question of the live test and labelled unverified where it stands |

## Open questions (the owner's calls)

Each is drafted as answered. Merging this pull request confirms the six recommendations; a comment on one changes it before anything is built on it.

### a. Withdraw an approval when the diff changes (`dismiss_stale_reviews_on_push`)

**Recommendation: on.** Decided by the owner; written out so that the merge shows what it signs.

- **Today:** off, and it never mattered: none of the 20 has a review. With it off, an approval given to #572 at one commit would still count after Renovate pushed another version into the same pull request (made up: #572 has no approval).
- **What you get:** two locks. The approval job withdraws its own approval (3.19), and GitHub withdraws every approval, the owner's too, when the diff changes, whether or not the job runs.
- **What you give up:** an approval the owner gave to a Renovate pull request is gone each time Renovate changes it, and is given again. If GitHub also withdraws on a rebase that changes nothing (live test 1), the merge command rebases first and waits for the approval after it: for a pull request only a person approves, that person approves within the command's declared time.
- **The other choice:** leave it off. An approval then survives everything, and the job's own withdrawal is the single lock: a job that is broken or switched off leaves an approval standing on a commit nobody looked at. Not recommended for that reason.

### b. The order of the four parts

**Recommendation: build what needs no App now, the rest when the App exists.** The owner's text says 1, 2, 3, 4. Three of four reviewers proposed 1, 3, 2, 4.

- **Today:** nothing is built. #508 and #519 are red for a `go-version` (part 3), five are red for a checksum (part 4), 10 are green and wait (part 2).
- **What you get:** eleven pull requests (tasks 34.2 to 34.12) start now: all of parts 3 and 4, and every piece of parts 1 and 2 that runs against recorded answers. #508 and #519 turn green and #504 and #518 become one while the owner creates the Apps. Part 1 is switched on before part 2, as the owner's text asks, since the merge command's details wait for the live test.
- **What you give up:** the 10 green ones wait for the merge command longer than in the owner's order, and are merged by bypass until then, as today.
- **The other choice:** 1, 2, 3, 4 strictly. Parts 3 and 4 would wait for two Apps that neither of them uses. Not recommended, since no step of part 3 or 4 reads anything part 1 or 2 writes.

### c. How the merge command brings a branch up to date

**Recommendation: a rebase in a local clone; the bot stays author, the maintainer commits and signs.** Decided by the owner.

- **Today:** GitHub's button is off (`allow_update_branch: false`). #563 shows what a merge of `main` from the owner's account does: Renovate has held the branch as edited since 2026-12-18.
- **What you get:** Renovate decides "edited" from the author addresses alone, so a branch whose commits keep the bot as author stays its own. The rebased commit carries the maintainer's signature, which the rule for signed commits asks of every commit on the branch.
- **What you give up:** after the rebase the commit is no longer the one GitHub signed for the App: it reads "written by the bot, committed and signed by the owner". The command needs a clone and the signing key on the machine it runs on. A rebase is a forced push, guarded by a lease on the commit the command read.
- **The other choice:** GitHub's "update branch", which merges `main` into the branch with the caller as author. That is #563's state, and Renovate stops updating the branch. Listing the owner's address under `gitIgnoredAuthors` would hide that, and Renovate would then also overwrite a commit the owner made on purpose, a recorded checksum for one. Not recommended.

### d. Who gives the approval

**Recommendation: a second, small App.** The owner's text names GitHub's own token for Actions.

- **Today:** no workflow asks for `pull-requests: write`, and nothing approves anything.
- **What you get:** an approval can come solely from a job that reads the approving key, and that key is given solely to a job for `main`. A workflow on a pull request's branch cannot approve its own pull request, whatever it asks for.
- **What you give up:** a second App to create, a second key to keep and to renew, two more secrets and one more environment. That App could also comment on or close a pull request; it can neither push nor merge.
- **The other choice:** GitHub's own token, with the repository setting that lets Actions approve. No second App. But the setting holds for every workflow that asks for `pull-requests: write`, and a run for a pull request reads its workflow file from the pull request's branch. Renovate's App holds Contents and Workflows write: whoever holds its one-hour token could push a branch whose workflow approves its own pull request. The rule "an approval comes from `main`'s code alone" would then rest on nobody doing so. Not recommended.

### e. What the approval checks

**Recommendation: the line and the value.** Decided by the owner.

- **Today:** #350 moved valkey from 9.1.2 to 9.1.3. The commit 29173b67 was verified once, inside Renovate's own run (its stamp reads "verified 9.1.3 at 29173b67508b ..., 2026-11-03"). No check of the pull request asked again; it merged on 2026-11-04 with 0 reviews, and the daily rescan asked after the merge.
- **What you get:** before the approval, `main`'s own `scripts/check-authenticity.sh` asks GitHub whether tag 9.1.3 still points at 29173b67 and whether that commit verifies, and for a chart's digest the registry is asked whether it states that digest for that tag.
- **What you give up:** the approval now needs an upstream to answer. An origin that cannot be read means no approval and a red job until a re-run. A digest that went stale by a rebuild turns the job red until Renovate's next run.
- **The other choice:** check the shape of the lines alone. Any 64 hex digits would pass, the digest of an older build of the same image among them (made up). Not recommended.

### f. A tag that moved (3.5's "digest" update of a from-source upstream)

**Decided by the owner on 2026-12-31: the other choice below. The job never admits it, 3.5 says "patch", and the rule in `renovate.json5` lost its word `digest` (#645).** What follows is the question as it was asked on 2026-12-29.

**Recommendation: the job admits what 3.5 admits, a moved tag included, under both conditions (the replay is equal, the signal verifies at the origin).** New in this spec; the owner has not been asked before.

- **Today:** `renovate.json5` line 483 lets Renovate merge a "digest" update of a from-source upstream by itself: the same version, another commit. None was found among the merged pull requests read for this spec (unverified that none ever happened).
- **What you get:** 3.5 stays as it is and the approval follows it. A tag that moved to a commit whose signal verifies is approved like a patch.
- **What you give up:** a moved tag is the one upstream event where a second look is cheap and worth having, and it gets none before the merge. The daily re-verification (Req 3.10) reads it after the merge.
- **The other choice:** the job never admits a commit that changes while the version stays; such a pull request waits for the owner. That narrows 3.5 ("digest or patch" becomes "patch") and the rule at line 483, an amendment this track was not asked to make. It is one sentence in 3.5 and one word in the rule if the owner wants it.

## References

- The owner's text of 2026-12-28, "Requirements for dhc-pipeline: pull requests that do not pile up"
- [.specs/dhc-catalogue-mvp/requirements.md](../../../.specs/dhc-catalogue-mvp/requirements.md), Requirement 3 criteria 16 to 22 and Requirement 7 criteria 24 to 32
- [.specs/dhc-catalogue-mvp/design.md](../../../.specs/dhc-catalogue-mvp/design.md), Key Design Decision 2 and the Error Handling table
- [.specs/dhc-catalogue-mvp/tasks.md](../../../.specs/dhc-catalogue-mvp/tasks.md), task group 34
- [.github/rulesets/README.md](../../../.github/rulesets/README.md), how a ruleset is changed
- [docs/live-evidence.md](../../../docs/live-evidence.md), the sixteen new rows
- GitHub's documentation (`github/docs`, read 2026-12-29): `data/reusables/repositories/required-signed-commits.md`, `available-rules-for-rulesets.md`, `about-protected-branches.md`, `data/reusables/gated-features/merge-queue.md`
- Renovate 42.68.5 (`renovatebot/renovate`): `lib/util/git/index.ts` (`isBranchModified`), `lib/modules/platform/github/scm.ts` (`platformCommit`), `lib/modules/platform/github/index.ts` (`getPrList`, `mergePr`), `lib/workers/repository/update/pr/automerge.ts`
