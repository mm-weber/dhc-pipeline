# Implementation plan: Pull requests that do not pile up

**Track ID:** own-identity_20261229
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-29
**Status:** [~] In progress

## Overview

Sixteen criteria in four parts, built as fifteen logical changes after the spec (34.2 to 34.16). On 2026-12-29 the owner asked for the spec and the seven parts built first (34.2, 34.3, 34.5, 34.7, 34.10, 34.11, 34.12) in one pull request, #624; the other eight (34.4, 34.6, 34.8, 34.9, 34.13 to 34.16) follow as pull requests of their own. **Each of those eight branches from `main` in a worktree of its own and is never stacked on another:** where one needs another, the other is merged first and the table says so. Eleven of the fifteen need no App (34.2 to 34.12): seven are built in #624, and 34.4, 34.6, 34.8 and 34.9 start next. Two wait for an act of the owner's (34.13, 34.14) and two for the live test (34.15 records it, 34.16 is built on it).

Every behaviour below is one slice of `conductor/workflow.md`: a RED agent writes the failing test and shows it failing for the stated reason, a GREEN agent makes it pass and touches no test. "Input" and "Expected" are what the RED agent encodes. Difficulty picks the building model: **simple** is built by sonnet at medium effort, **hard** by opus at medium effort.

| Task | Pull request (one logical change) | Req | Builds | Merged first | Difficulty |
| --- | --- | --- | --- | --- | --- |
| 34.1 | this spec | all sixteen | now | none | done here |
| 34.2 | a module's `go` line and its workflow versions move together | 3.20 | built, #624 | none | hard |
| 34.3 | two groups: the test libraries, the image versions under `chart/` | 3.21, 3.22 | built, #624 | none (34.2 first makes the Go group green) | simple |
| 34.4 | a test holds that Renovate writes no checksum | 7.35 | built, #639 | none | simple |
| 34.5 | the checksum command, for the 11 pinned tools | 7.32, 7.33, 7.34 | built, #624 | none | hard |
| 34.6 | the checksum command, for the 4 Python packages | 7.32, 7.33, 7.34 | **now** | 34.5 | simple |
| 34.7 | the check that an identity bypasses nothing (the script) | 3.17 | built, #624 | none | simple |
| 34.8 | what an approval admits: a chart's digest line | 3.18, 3.19 | built, #641 | none | hard |
| 34.9 | what an approval admits: a from-source patch | 3.18, 3.19 | built, #645 | 34.8 | hard |
| 34.10 | the review is written and withdrawn (the script) | 3.18, 3.19 | built, #624 | none | simple |
| 34.11 | a pull request's own change, as a record that survives a rebase | 7.29 | built, #624 | none | simple |
| 34.12 | `main_sec` withdraws an approval when the diff changes | open question a | built, #624; applied by the owner (action 9) | none | simple |
| 34.13 | Renovate runs as the App | 3.16, 3.17 | built, #640 | 34.7 | hard |
| 34.14 | the approval job | 3.18, 3.19 | built, in review | 34.8, 34.9, 34.10, 34.13 | hard |
| 34.15 | the live test, recorded; the merge command's details fixed | 7.27 to 7.31 | **waits: 34.12 applied, 34.13, 34.14** | those three | simple (documents) |
| 34.16 | the merge command | 7.27 to 7.31 | **waits: the live test** | 34.11, 34.15 | hard |
| 34.17 | the transition of the twenty | FR-8 | **waits: 34.13** | 34.13 | the owner's, with the agent |
| 34.18 | the definition of done, measured | all | 14 days after the old token is revoked | all | simple |

**Shared by every building pull request.** A new script `scripts/<name>.sh` comes with `scripts/<name>_test.sh` and a step in `validate.yml` that runs the suite (the step "every script has a test suite, and every suite runs here" fails otherwise). Exit 1 is a violation, exit 2 a refusal or a read that failed. An error line has the shape `::error file=<path>::<check>: <what>; <way out> (Req n.m)`. A token is never in an argument or an output. The pull request moves its own rows of `docs/live-evidence.md` from "awaiting" to what it showed, in the same pull request, and its text carries the four parts for each choice inside it.

## Phase 0: The spec (this pull request)

- [x] **34.1** The sixteen criteria in `requirements.md` with their amendment note; the design paragraph and eleven error-handling rows; task group 34 with its coverage; sixteen ledger rows; this track
- [ ] **34.1** The owner merges it, which confirms the six drafted answers of the spec, or comments on one first

## Phase 1: Built now, no App needed

### 34.2 A module's go line and its workflow versions move together (Req 3.20). Hard

- **Why hard:** which `go-version` belongs to which module is a rule inside `scripts/lint-pins.sh` (about 1400 lines); the task reads it from there and must not copy it. Renovate's order of steps is read in source and unseen live.
- **Files:** `scripts/lint-pins.sh`, `scripts/lint-pins_test.sh`, `scripts/sync-go-version.sh` (new), `scripts/sync-go-version_test.sh` (new), `renovate.json5`, `.github/workflows/renovate.yml` (the list of allowed commands), `.github/workflows/validate.yml` (the suite's step), `test/renovate/managers.test.mjs`
- **Behaviours, in order:**
  1. **The pin check lists what it holds equal.** Input: a scratch tree of `main` with `test/go.mod` changed to `go 1.26.7` (#508's state). `scripts/lint-pins.sh` in a listing mode. Expected: for `test/go.mod` two lines, `.github/workflows/e2e.yml:137` and `.github/workflows/validate.yml:863`, each with "has 1.26.0, wants 1.26.7"; for `triage/rescan/go.mod` four lines whose two values are equal; exit 0
  2. **The task writes the two lines.** Input: that tree, `scripts/sync-go-version.sh test`. Expected: both lines read `go-version: '1.26.7'` with quoting and indentation kept; `git diff --stat` shows 2 files, 2 insertions, 2 deletions; stdout names both lines; exit 0
  3. **The other module stays.** Same run. Expected: `validate.yml` line 950, `rescan.yml` line 140, `build.yml` lines 1645 and 1705 still read `'1.25.7'`
  4. **Nothing to do is not an error.** Input: `main`'s tree unchanged, `scripts/sync-go-version.sh test`. Expected: no file changes, one line saying 2 lines already equal 1.26.0, exit 0
  5. **The pin check passes afterwards.** Input: the tree after slice 2. Expected: `scripts/lint-pins.sh` exits 0. Before slice 2 it exits 1 with two errors "with go-version 1.26.0, not go-version 1.26.7", which is the failure of #508 and #519
  6. **A line it cannot rewrite stops everything.** Input: a `go-version` given as an expression (made up). Expected: exit 1 naming file and line, no file changed
  7. **Refusals.** No argument; a directory without `go.mod`; a `go.mod` without a `go` line. Expected: exit 2 each, a usage line
  8. **Renovate runs it.** Input: `renovate.json5` and `renovate.yml`. Expected: a rule for the manager `gomod` names `scripts/sync-go-version.sh {{{packageFileDir}}}` with the workflow files as its file filter, and every task command of the config matches one pattern of `RENOVATE_ALLOWED_POST_UPGRADE_COMMANDS`. RED: the new command without its pattern fails by name
- **REFACTOR:** the rule "which step belongs to which module" has one home, the pin check; the task holds no YAML walk of its own
- **Docs:** `docs/CONVENTIONS.md` "Upstream tracking" (one rule with its `Check:`); the script table of `docs/user-manual.md`; the comment at the group "go toolchain" in `renovate.json5`; ledger row 3.20
- **Live evidence:** Renovate's next run after the merge rebases #508 and #519 (or their successor). The row names the pull request whose diff holds the two workflow lines and whose check "yamllint, pin lint, policy tests" is green. Unverified until then: that Renovate runs the task after `go mod tidy` wrote the new `go` line (read in 42.68.5: tasks run once the artifacts are written)

### 34.3 Two groups (Req 3.21, 3.22). Simple

- **Files:** `renovate.json5`, `test/renovate/managers.test.mjs`
- **How it is tested:** which group a dependency lands in is asked of Renovate's own rule matching, imported from the validator's installed package, so the test holds no second copy of the rule order. Unverified that it imports standing alone; if it does not, the slices assert each rule's fields and its position
- **Behaviours, in order:**
  1. **ginkgo, a minor in `test/go.mod`** (`github.com/onsi/ginkgo/v2` 2.34.0 to 2.40.3, #508). Expected: group "e2e test libraries"
  2. **gomega, a minor** (1.44.0 to 1.47.5, #519). Expected: the same group
  3. **A major of ginkgo** (made up: 3.0.0). Expected: not in that group; held behind the dashboard (Req 3.4)
  4. **The toolchain line of `test/go.mod`.** Expected: still the group "go toolchain"
  5. **A library of `triage/rescan/go.mod`.** Expected: not in that group (the owner's text names `test/go.mod`)
  6. **valkey's image version under `chart/`** (`ghcr.io/mm-weber/dhc/valkey` 9.1.3 to 9.2.2, #504) and grafana's (#518). Expected: both in the group "chart image versions"
  7. **The same pin, a digest update.** Expected: not in that group; `automerge: true` as today (Req 3.12)
  8. **A cert-manager chart pin.** A minor: "chart image versions". A digest: "cert-manager chart pins" as today
  9. **Kept out, one assertion each:** `cert-manager/cert-manager` in `image/` ("cert-manager monorepo"); `aquasecurity/trivy`; `golang.org/x/vuln` in `build.yml` (#509); `helm/helm`; `dhi.io/build` ("dhi.io build layer"); a major of valkey's chart pin
- **REFACTOR:** the two rules stand before the rules that have to win (toolchain, build layer), with one comment each saying so
- **Docs:** `docs/CONVENTIONS.md` "Upstream tracking"; ledger rows 3.21 and 3.22
- **Live evidence:** after the next run, one pull request stands where #504 and #518 stood and one where #508 and #519 stood; the rows name all the numbers
- **What you give up, said in the pull request:** one red member holds its whole group. Today #504 and #518 are both green and #508 and #519 fail for the same reason, so nothing is held that is not held already

### 34.4 A test holds that Renovate writes no checksum (Req 7.35). Simple

- **Files:** `test/renovate/managers.test.mjs`, one fixture under `test/renovate/fixtures/` (a manager that does capture a checksum line: the wrong case)
- **Behaviours, in order:**
  1. **The tool pins.** Input: `scripts/install-tool.sh` and `scripts/install-scanners.sh`, 11 pin blocks. Expected: for each, the text the manager matches ends on the `_VERSION=` line and holds no `_SHA256=`. RED: run against the fixture manager, the test fails naming `helm`
  2. **The Python pins.** Input: `.github/requirements-ci.txt`, 4 packages, 13 `--hash` lines. Expected: no match holds `--hash`. RED: a fixture pattern that runs on into the hash lines fails naming `pyyaml`
  3. **No manager that rewrites hashes.** Expected: `enabledManagers` is the four of today. RED: a fixture config with `pip_requirements` added fails naming it
  4. **No task on their branches.** Expected: no task command resolves for `helm/helm`, `aquasecurity/trivy` or `pyyaml` (a refresh once ran on a tool's branch, 2026-09-02)
- **REFACTOR:** one helper for slices 1 and 2
- **Docs:** ledger row 7.35, exercised by nature in this pull request: #501's diff is one version line, #563's hashes are unchanged; register row M1 gains its `Check:`
- **Live evidence:** those two diffs, named with their commits

### 34.5 The checksum command, for the pinned tools (Req 7.32, 7.33, 7.34). Hard

- **Why hard:** eleven publishers state a checksum in different places and some sign; each is measured, not assumed. A signature is verified without Sigstore's update service, which this devcontainer does not reach
- **Files:** `scripts/check-pin.sh` (new), `scripts/check-pin_test.sh` (new), `scripts/install-tool.sh` and `scripts/install-scanners.sh` with their suites (each prints a tool's address for a version, so that an address has one home), `.github/workflows/validate.yml`
- **Behaviours, in order:**
  1. **An address has one home.** Input: the install script asked for helm 4.3.3's address. Expected: `https://get.helm.sh/helm-v4.3.3-linux-amd64.tar.gz`, exit 0, nothing downloaded
  2. **Agreed.** Input: `scripts/check-pin.sh helm 4.3.3` (#412); the stand-in for curl serves a file with sha256 X and a `.sha256sum` holding X. Expected on stdout, in this order: the file's address; `sha256 X`; "published X at" with the statement's address; one line saying the statement comes from the same origin as the file; last, `HELM_SHA256="X"`. Exit 0
  3. **It changes no file.** The same run in a scratch clone. Expected: `git status --porcelain` empty afterwards; the download directory gone
  4. **Disagreed (7.33).** The statement holds Y. Expected: exit 1; an error naming X, Y and the statement's address; no `HELM_SHA256=` on stdout
  5. **Not read (7.34).** The statement's address answers 404 after the retries. Expected: exit 2; a line "published checksum: not read" with address and status; the word "verified" nowhere; no ready line
  6. **Nothing stated (7.34).** A table row without a statement (a fixture row). Expected: exit 0; the sha256; "publisher states no checksum and no signature; not verified"; no ready line
  7. **A signature holds.** Input: `scripts/check-pin.sh cosign 2.6.6` (#501); the stand-in verifier accepts. Expected: a line saying the signature holds and who signed; the ready line
  8. **A signature does not hold (7.33).** The verifier refuses. Expected: exit 1 naming the file's sha256 and the verifier's answer; no ready line
  9. **Every pinned tool is known.** Input: both install scripts. Expected: 11 of 11 have a row. RED: a twelfth pin block in a scratch copy fails the suite naming it
  10. **Refusals.** An unknown tool (the eleven are listed); a version that is no version. Expected: exit 2
- **REFACTOR:** retries and downloads come from `scripts/definition-lib.sh`; the publishers' table is one block at the script's head
- **Docs:** the script table and a how-to "recording a tool's checksum" in `docs/user-manual.md` with one real run; register row M1 names the command; ledger rows 7.32 to 7.34
- **Live evidence:** the command run for #501 (cosign 2.6.6), #412 (helm 4.3.3), #570 (syft 1.58.0) and #571 (grype 0.124.0); the rows name each output. **Drill for 7.33:** the same command against a local server that serves one altered byte, output in the pull request text
- **Measured in this pull request, unverified here:** which of the eleven publish a checksum file and which a signature. Known today: helm's `.sha256sum` answered 200 on 2026-12-29; cosign's `cosign_checksums.txt` and keyless signature are described in `install-tool.sh`'s own note of 2026-09-18

### 34.6 The checksum command, for the Python packages (Req 7.32, 7.33, 7.34). Simple

- **Merged first:** 34.5
- **Files:** `scripts/check-pin.sh`, `scripts/check-pin_test.sh`
- **Behaviours, in order:**
  1. **The files a pin covers.** Input: `scripts/check-pin.sh pyyaml 6.0.5` (#563); `.github/requirements-ci.txt` pins pyyaml 6.0.4 with its `--hash` lines; the stand-in for PyPI names the file behind each hash. Expected: one block for each file of the same kind in 6.0.5, with its sha256 and "published ... at https://pypi.org/pypi/pyyaml/6.0.5/json"; last, the `--hash=sha256:` lines in the file's order. Exit 0
  2. **A file differs from PyPI's statement (7.33).** Expected: exit 1, both values, no ready line
  3. **A covered kind is gone in the new version** (made up: no wheel for that Python). Expected: exit 2 naming it; no ready line
  4. **A signed provenance** (PyPI serves one for some files). Stand-in answers 404: "nothing signed is stated for this file". Stand-in serves one that holds: who signed. One that does not hold: exit 1
  5. **A package the file does not pin.** Expected: exit 2 listing the four
  6. **4 of 4 are known:** yamllint, yamale, pathspec, pyyaml
- **Docs:** the how-to gains the Python case; ledger rows 7.32 to 7.34 name #563's successor
- **Live evidence:** the command run for pyyaml 6.0.5. Unverified here: which of the four packages publish a provenance

### 34.7 The check that an identity bypasses nothing, as a script (Req 3.17). Simple

- **Files:** `scripts/check-no-bypass.sh` (new), `scripts/check-no-bypass_test.sh` (new), `.github/workflows/validate.yml`. No workflow calls it yet: with the owner's token it would fail every run, since that token's real answer is "always"
- **Reads:** the default branch's name, then `rules/branches/<that branch>` for the rulesets GitHub applies there (GitHub's answer, not this script's reading of conditions), then each ruleset once. The token comes from `RENOVATE_TOKEN` and reaches curl on stdin, as in `scripts/check-alert-read.sh`
- **Behaviours, in order** (curl is a stand-in on PATH, as in `scripts/check-alert-read_test.sh`):
  1. **never.** The ruleset 20716271 answers `"current_user_can_bypass": "never"`. Expected: one line naming `main_sec` and "bypasses nothing"; exit 0
  2. **always** (the owner's token today, recorded 2026-12-29). Expected: exit 1; an error naming `main_sec`, the value, that Renovate does not start, and the way out (take the identity off the bypass list) (Req 3.17)
  3. **Any other value than never** (`pull_requests_only`). Expected: exit 1 naming the value
  4. **The field is absent** (the anonymous answer, recorded). Expected: exit 2; "GitHub's answer holds no current_user_can_bypass; not read as no"
  5. **Two rulesets, the second one always.** Expected: both are read; exit 1 naming the second
  6. **No ruleset on the default branch.** Expected: exit 2
  7. **401, 403, 404, no connection.** Expected: exit 2 naming the status after the retries; a rate limit is waited out
  8. **The token is in no output and no argument.** The test of `check-alert-read_test.sh`, on this script
  9. **Usage.** No repository; `RENOVATE_TOKEN` unset. Expected: exit 2
- **REFACTOR:** the request with its header on stdin and the retry loop, now needed twice, move into `scripts/definition-lib.sh`
- **Docs:** the script table; ledger row 3.17 stays "awaiting" and names 34.13
- **Live evidence:** none before 34.13. One reading is possible today and is the failing side: the script run with the owner's token answers "always", exit 1

### 34.8 What an approval admits: a chart's digest line (Req 3.18, 3.19). Hard

- **Why hard:** it is the decision that replaces a person's review for these pull requests. Every way a change can be more than a digest line has to end in "no approval"
- **Files:** `scripts/admit-renovate.sh` (new), `scripts/admit-renovate_test.sh` (new), `.github/workflows/validate.yml`. No workflow calls it yet
- **Shape of the script:** `scripts/admit-renovate.sh <clone> <base commit> <head commit> <verdict file>`. The clone holds both commits as data; no file of it is ever run. The author Renovate's commits carry comes in `RENOVATE_AUTHOR`. The registry is asked with `crane digest` (a pinned tool). It writes a verdict file `{"verdict": "approve" or "not-admitted", "head": "<commit>", "reasons": [{"file", "line", "reason"}]}`. Exit 0 with either verdict; exit 1 when a value differs from its origin; exit 2 when something could not be read. Exit 1 and 2 always write "not-admitted"
- **Behaviours, in order** (scratch repositories; `crane` is a stand-in on PATH):
  1. **Three digest lines (#566).** Input: one commit by the bot changing three `digest: sha256:` lines of `chart/cert-manager/config/values-hardened.yaml`; the registry states each new digest for its tag. Expected: verdict "approve" with the head commit; exit 0
  2. **The other spelling** (`tag: "9.1.3-alpine3.23@sha256:...`, as valkey's and grafana's charts write it). The 64 hex digits alone differ. Expected: "approve"
  3. **The tag changes too (#504: 9.1.3 to 9.2.2).** Expected: "not-admitted", naming file and line and "the tag changes; 3.12 admits a digest alone"; exit 0
  4. **Another line in an admitted file** (made up: `replicas: 2`). Expected: "not-admitted" naming that line
  5. **A file outside the two patterns** (`scripts/install-tool.sh`, #412). Expected: "not-admitted" naming the file
  6. **An image outside the catalogue's namespace** (made up: `docker.io/library/redis`). Expected: "not-admitted"
  7. **The registry states another digest.** Expected: exit 1; an error with file and line naming the digest written, the digest stated and the image with its tag (Req 3.19)
  8. **The registry cannot be read** (the stand-in fails after the retries). Expected: exit 2; "not-admitted" with the reason "origin not read"
  9. **No changed line, and still not admitted, one test each:** an added file; a deleted file; a renamed file; a mode changed from 100644 to 100755; two commits; a commit of another author (#563's shape: Renovate's commit and a merge commit by the owner); a binary file
  10. **The change cannot be read whole:** the base commit is not in the clone. Expected: exit 2
  11. **Nothing changed** (head's tree equals the merge base's). Expected: "not-admitted", "no change"
- **REFACTOR:** one function yields a change as status, modes and line pairs. 34.11 needs the same record; whichever of the two is built second takes the first one's function
- **Docs:** the script table of `docs/user-manual.md`. The ledger rows 3.18 and 3.19 stay "awaiting" and name 34.14
- **Live evidence:** none before 34.14. The fixture of slice 1 is #566's real diff

### 34.9 What an approval admits: a from-source patch (Req 3.18, 3.19). Hard

- **Merged first:** 34.8
- **Why hard:** "admitted" is defined by replaying `main`'s own refresh, and "right" by `main`'s own authenticity check; both are reused through their seams, and neither is changed
- **Files:** `scripts/admit-renovate.sh`, `scripts/admit-renovate_test.sh`
- **How a definition is admitted:** take the base's `image/<name>/image.yaml`, write the head's version into the one line Renovate's manager rewrites, run `main`'s `scripts/refresh-definition.sh` on that copy with the date of the head's stamp (`REFRESH_TODAY`), and compare the result with the head's file byte for byte. Equal means every other changed line is what the refresh writes. The value is right when `main`'s `scripts/check-authenticity.sh`, run over the head's tree, records `ok: true` for that definition
- **Behaviours, in order** (the refresh's and the check's own seams stand in for the upstream):
  1. **A patch in two definitions (#350: valkey and valkey-compat, 9.1.2 to 9.1.3, 9 lines each).** The replay is equal; the check records `ok: true`. Expected: "approve"
  2. **A minor (#572: cert-manager 1.21.3 to 1.22.0).** Expected: "not-admitted", "the version rises in its minor part; 3.5 admits a patch"
  3. **A repackage definition (#397, grafana).** Expected: "not-admitted", "no compile-from-source definition"
  4. **One line more than the refresh writes** (made up: an added build step). Expected: "not-admitted" naming the file and the first line that differs from the replay
  5. **The version stays, the commit changes** (a tag that moved). The replay is equal and the signal would verify. Expected: "not-admitted", "the commit changes and the version stays; 3.5 admits a patch", the origin not asked (open question f, decided by the owner on 2026-12-31; planned as "approve" until then)
  6. **The signal does not verify** (`ok: false`). Expected: exit 1 naming the commit written and what the origin states
  7. **The origin cannot be read** (`ok: null`, the check's exit 2). Expected: exit 2
  8. **Three definitions of one upstream** (the group "cert-manager monorepo", each a patch). Expected: "approve" when all three are admitted; one of them a minor: "not-admitted" naming that one
  9. **Two shapes in one pull request** (a chart's digest line and a definition). Expected: "not-admitted": Renovate opens no such pull request
- **REFACTOR:** the two shapes share the walk over changed files and the verdict writer; each shape is one function
- **Docs:** the script table. Ledger rows stay "awaiting"
- **Live evidence:** none before 34.14. Slice 1 is #350's real diff

### 34.10 The review is written and withdrawn, as a script (Req 3.18, 3.19). Simple

- **Files:** `scripts/review-renovate.sh` (new), `scripts/review-renovate_test.sh` (new), `.github/workflows/validate.yml`
- **Shape:** `scripts/review-renovate.sh <owner/repo> <number> <verdict file>`; the approving token in `APPROVE_TOKEN`, the approving identity's login in `APPROVE_LOGIN`. It builds against the verdict file's shape as 34.8 states it and needs nothing else of 34.8
- **Behaviours, in order** (curl is a stand-in):
  1. **Approve.** Verdict "approve" for the head commit; no review yet. Expected: one request that creates a review with `event: APPROVE` and that `commit_id`; exit 0
  2. **Safe to run again.** Its own approval already stands on that commit. Expected: no write; exit 0
  3. **Withdraw.** Verdict "not-admitted"; its own approval stands on an earlier commit. Expected: that review is dismissed with a message naming the first file and line; exit 0
  4. **Nothing to withdraw.** Verdict "not-admitted", no approval of its own. Expected: no write; each reason printed with file and line; exit 0
  5. **A person's approval is left alone.** A review by another login stands. Expected: it is never dismissed by this script
  6. **The head moved.** The pull request's head is no longer the verdict's commit. Expected: no write; exit 2
  7. **GitHub refuses a write** (403, 422). Expected: exit 2 naming the status; nothing is reported as done
  8. **The token is in no output and no argument**
  9. **A verdict file that is no such file.** Expected: exit 2
- **Docs:** the script table. Ledger rows stay "awaiting"
- **Live evidence:** none before 34.14

### 34.11 A pull request's own change, as a record that survives a rebase (Req 7.29). Simple

- **Files:** `scripts/pr-change.sh` (new), `scripts/pr-change_test.sh` (new), `.github/workflows/validate.yml`
- **The definition, exact:** for the commits between the merge base with the default branch and the head, per file: its status (added, deleted, modified), its old and its new mode, and its removed and added lines in order, as `git diff -U0 --no-renames` gives them, without line numbers and without context. Two changes are equal when the sets of files are equal and each file's record is equal
- **Behaviours, in order** (scratch repositories):
  1. **#566's shape.** One file, three line pairs. Expected: one header line and six lines
  2. **A rebase that changes nothing.** The same commit rebased onto a base where other files, and distant lines of the same file, changed. Expected: the two records are identical
  3. **A rebase that changed a line** (a conflict resolved by hand). Expected: the comparison names that file; exit 1
  4. **The base took the same change meanwhile,** so the file drops out of the pull request. Expected: the comparison names that file
  5. **A mode change, an added file, a deleted file.** Expected: each shows in its header
  6. **A rename.** Expected: one deletion and one addition
  7. **A binary file.** Expected: the header and the two blob ids, no lines
  8. **An unknown commit.** Expected: exit 2
- **REFACTOR:** see 34.8
- **Docs:** the script table; `docs/CONVENTIONS.md` "Pull requests (Req 7)" gains the definition in one sentence. Ledger row 7.29 stays "awaiting" and names 34.16
- **Live evidence:** none before 34.16

### 34.12 main_sec withdraws an approval when the diff changes (open question a). Simple

- **Files:** `.github/rulesets/main_sec.json` (one value: `dismiss_stale_reviews_on_push` from false to true), `scripts/lint-governance-policy.sh` and its suite, `.github/rulesets/README.md`, `SECURITY.md` "Governance"
- **Behaviours, in order:**
  1. **The setting is held, as the strict setting is.** Input: today's `main_sec.json`. Expected: `scripts/lint-governance-policy.sh` exits 1 naming `dismiss_stale_reviews_on_push` and what turning it off gives up. GREEN: the value becomes true
  2. **A file without the pull request rule.** Expected: exit 1 naming the missing rule, not a crash
- **Docs:** the README of the rulesets lists the value among those a lint holds; `SECURITY.md` says in one sentence that an approval ends with the diff it was given for
- **Applied by the owner (action 9), on the day of the merge and between two rescans:** `scripts/check-governance.sh` compares GitHub's ruleset with the committed file once a day at 06:17 UTC and fails while they differ
- **Live evidence:** the first rescan after the owner's command passes its governance step; live test 2

## Phase 2: The owner's actions

The spec lists them with what each changes and how it is undone.

- [x] Actions 1 to 5, by the owner on 2026-12-30: the App for Renovate, its key, its installation, the environment `renovate` (GitHub answers that it serves `main` alone), its secrets, four and not two (deviations log). The secrets rest on the owner's word: the token here cannot read their names
- [ ] Action 6: the Actions setting left off
- [ ] Action 7: the second App, the environment `renovate-approve`, its two secrets
- [x] Action 9, after #624 is merged (it holds 34.12): the owner applies `.github/rulesets/main_sec.json`, before the next rescan at 06:17 UTC. GitHub answers `dismiss_stale_reviews_on_push` true, read on 2026-12-30

## Phase 3: After the Apps exist

### 34.13 Renovate runs as the App (Req 3.16, 3.17). Hard

- **Waits for:** owner actions 1 to 6. **Merged first:** 34.7
- **Why hard:** one workflow, the policy file and five documents change together, and it cannot be tried before the merge: the key is given to a job for `main` alone
- **Files:** `.github/workflows/renovate.yml`, `renovate.json5` (`platformCommit: "enabled"`), `catalogue-policy.yaml`, `docs/user-manual.md` (the operator's setup table, the trust-boundary table, the failure table), `docs/CONVENTIONS.md` (line 1033 and register row M33), `SECURITY.md` "Governance", `conductor/workflow.md` (the sentence that Renovate's commits stay unsigned), the comments of `scripts/check-pr-body.sh` and `renovate.json5` that name the owner's token
- **Behaviours, in order** (held by the lints, which are this change's tests):
  1. **The policy file first.** Input: `catalogue-policy.yaml` declares for `renovate.yml` the environment `renovate` and the secrets `DHI_USERNAME`, `DHI_TOKEN`, `RENOVATE_APP_CLIENT_ID`, `RENOVATE_APP_PRIVATE_KEY`. Expected: `scripts/lint-workflow-policy.sh` fails naming `RENOVATE_TOKEN` (named, not declared) and the two new names (declared, not named). GREEN: the workflow
  2. **The token step.** `actions/create-github-app-token` at commit acaece7d8da19e4b5d04e168913c70a76932682e (v3.5.0), asked for the eight permissions by name. Expected: `scripts/lint-pins.sh` passes; `scripts/lint-trust-table.sh` fails until the manual has the action's row
  3. **The order.** Expected: a test fails when `scripts/check-no-bypass.sh` does not run after the token step and before Renovate's own step
  4. **Three readers of the token and no fourth:** the bypass check, Renovate, the alert read (Req 3.14)
  5. **GitHub signs.** `platformCommit` is "enabled" in `renovate.json5`; the manager test asserts it
  6. **The words of the alert check.** `scripts/check-alert-read.sh` names "the token Renovate runs with" where it named the owner's token; its suite follows
- **REFACTOR:** the workflow's head comment lists each permission with what it serves, once, and the manual points there
- **Docs:** as under Files; ledger rows 3.16 and 3.17
- **Live evidence:** the first run after the merge: the bypass check's line, Renovate green, the alert read green, one pull request opened or updated by the App with commits GitHub reports as verified. The failing side of 3.17 is real today: the script run with the owner's token answers "always". **If that run is red:** one revert; the old secret is still there (owner action 11 comes last)

### 34.14 The approval job (Req 3.18, 3.19). Hard

- **Waits for:** owner action 7. **Merged first:** 34.8, 34.9, 34.10, 34.13
- **Why hard:** `pull_request_target` gives a job `main`'s rights next to a stranger's files. The job must never run one of them
- **Files:** `.github/workflows/renovate-approve.yml` (new), `catalogue-policy.yaml` and its schema (the workflow's entry, its environment and two secrets, and one new value: the login Renovate acts under), `scripts/lint-workflow-policy.sh` and its suite, `docs/user-manual.md`, `docs/CONVENTIONS.md` "Pull requests (Req 7)", `SECURITY.md` "Governance"
- **Behaviours, in order:**
  1. **The trigger is admitted in one workflow.** Input: a fixture workflow other than `renovate-approve.yml` with `pull_request_target`. Expected: `scripts/lint-workflow-policy.sh` fails naming it
  2. **The checkout is `main`'s.** Input: a fixture of `renovate-approve.yml` whose checkout names the pull request's commit. Expected: the lint fails. The pull request's commits are fetched into a second directory as data
  3. **Environment and secrets are declared** (Req 7.7, 7.10). RED and GREEN as in 34.13, slice 1
  4. **Renovate's pull requests alone.** Expected: the job runs when the author is the login the policy file names, and is skipped for every other author
  5. **A verdict is always followed by the review step.** After exit 1 or 2 of `admit-renovate.sh` the review step still runs, so that an earlier approval is withdrawn, and the job ends red
  6. **One run for one pull request.** A newer commit cancels the older run
- **What 34.8 asks of this job** (found while it was built and reviewed, 2026-12-30):
  - a fresh clone and a new verdict file for each run; any exit other than 0 is no approval
  - `RENOVATE_AUTHOR` is the address the App's commits carry, read on its first pull request; it is not today's `renovate@whitesourcesoftware.com`
  - a time limit of about 6 minutes for each changed line: four attempts of 60 seconds and 130 seconds of rests when the registry hangs
  - (built on 2027-01-01, #655) `scripts/review-renovate.sh` prints a reason without file or line as "null line null" and prints `##[` of a file name as it is: one slice each before the two are connected
  - the approval is for the change against its merge base, so it rests on `main_sec` asking for a branch that is up to date
- **What 34.9 asks of this job** (2026-12-30):
  - the three days a release has to age (Req 3.7) are not read by the script: a pushed commit could take a release minutes old. The job approves a definition's patch solely when the head carries Renovate's status `renovate/stability-days` as success, set by Renovate's App
  - `GITHUB_TOKEN` reaches the script, so that GitHub's statements are read within the token's rate and not the runner's address's; a job limit above `ADMIT_CHECK_LIMIT` (default 900 seconds)
  - (built on 2026-12-31, #651; `scripts/refresh-definition.sh` had both too and is fixed with it) two weaknesses of `scripts/check-authenticity.sh`, there before 34.9, are closed first in a pull request of their own: its tag lookup takes the first line `git ls-remote` prints, which can be a branch named `refs/tags/<tag>`, and it does not compare the tag name inside a signed tag object with the tag, so an old signed tag can stand for a new version. Both need control of the upstream repository. Not closed by it: a signed commit (valkey, hardened-app) names no version, so whoever controls that repository can put a new version's tag on an old signed commit
  - (built on 2026-12-31, #653, the owner's go of that day) for that case `scripts/admit-renovate.sh` asks GitHub last whether the new commit builds on the present one; "behind", "diverged" and "identical" wait for a maintainer, an answer that cannot be read ends with exit 2. Measured on 17 patches (valkey 8, cert-manager 8, hardened-app 1): all "ahead"; valkey 9.2.2 to 9.2.1: "behind" by 56. Not closed by it: a newer signed commit that was never meant as a release. These questions come on top of `ADMIT_CHECK_LIMIT`: up to about 6 minutes for each definition when GitHub does not answer
- **REFACTOR:** none expected; the job is three steps
- **Docs:** as under Files; ledger rows 3.18 and 3.19
- **Live evidence:** the first digest update the App opens is approved by the job and merged by Renovate with one review (#566 had 0). A version update of the App stays without approval and the job is green. **Drill:** one more commit pushed onto an approved pull request of the App; the approval is gone (this is live test 2)

### 34.15 The live test, recorded (Req 7.27 to 7.31). Simple, documents

- **Waits for:** 34.12 applied, 34.13 and 34.14 merged
- **Files:** this track's spec (the nine answers), `design.md` (the merge command as measured), `requirements.md` solely if an answer changes a criterion, this plan's deviations log
- **The nine questions** are the spec's table. Each answer is written with the pull request it was read on and the command that read it
- **Stops the track:** a "no" to question 3 (the approving App's review does not count) or question 9 (the job gets no secret). Both go back to the owner before 34.16 starts
- **Live evidence:** the test is the evidence
- **Read early, on #644 (2026-12-30), to be confirmed here:** question 1, yes for a rebase by Renovate: two approvals stayed when the diff did not change (LOG 2026-12-30); a rebase by the maintainer is not tried. Question 8, yes: the App's token gets the answer "never"

### 34.16 The merge command (Req 7.27 to 7.31). Hard

- **Waits for:** the live test. **Merged first:** 34.11, 34.15
- **Why hard:** it pushes to branches and merges into `main` with the owner's token, which could bypass every rule. Its tests have to show that it never does
- **Files:** `scripts/merge-prs.sh` (new), `scripts/merge-prs_test.sh` (new), `catalogue-policy.yaml` and its schema (the declared time), `.github/workflows/validate.yml`, `docs/user-manual.md` (a how-to with one real run), `docs/CONVENTIONS.md` (register row M16), `SECURITY.md` "Governance", `conductor/workflow.md`
- **Behaviours, in order, as drafted; 34.15 fixes them** (GitHub is a stand-in; origins are scratch repositories):
  1. **One pull request, up to date, green, approved.** Expected: one merge request naming the head commit and the method squash; exit 0
  2. **Behind.** Expected: rebased in a scratch clone; the author unchanged, the committer the maintainer, the commit signed; pushed with a lease on the commit read before; then the checks are waited for
  3. **Three numbers** (`scripts/merge-prs.sh 569 573 622`). Expected: merged in that order; the second is rebased after the first merge, not before
  4. **Its own change differs after the rebase** (`scripts/pr-change.sh`). Expected: nothing pushed; exit 1 naming each file and the numbers left (7.29)
  5. **A conflict.** Expected: exit 1; the branch untouched; the numbers left named
  6. **A required check fails.** Expected: exit 1 naming the check
  7. **A check is missing or has not ended at the declared time's end.** Expected: exit 1 naming it (the test moves the clock through a seam)
  8. **An approval is not given within that time.** Expected: exit 1
  9. **The branch moved** (the lease is refused, or GitHub refuses the named commit). Expected: exit 1
  10. **No bypass.** GitHub reports the pull request as blocked although every check the command knows is green. Expected: no merge request is sent; exit 1 naming GitHub's state (7.28)
  11. **A number already merged.** Expected: passed over with a line; the rest goes on
  12. **A Renovate run is under way.** Expected: the command waits for its end, then reads the branch again
  13. **The required checks are read from GitHub's rules for `main`,** seven today, and stand in no list of the script
  14. **Read everything first.** A number that is no open pull request against the default branch, or a draft. Expected: exit 2 before anything is changed
  15. **The caller's own pull request.** Expected: exit 2 before anything is changed, saying that nobody can approve their own pull request and that it keeps the bypass (the spec's accepted exception)
  16. **The token is in no output and no argument**
- **REFACTOR:** reading (GitHub), deciding (pure) and acting (push, merge) are three parts; the deciding part is tested without a stand-in
- **Docs:** as under Files; ledger rows 7.27 to 7.31
- **Live evidence:** three green successors merged in one call; each shows an approving review and the seven checks on the merged commit. **Drill:** three draft pull requests of which the second fails a check; the first merges, the command stops and names the second and third; never merged, closed afterwards

## Phase 4: The transition and the measure

### 34.17 The twenty open pull requests (FR-8)

Each row gets its end when it has one. Closing is the owner's, or the agent's on the owner's word; nothing here is done by this pull request.

| Pull request | What it updates | Planned end | End, with date and successor |
| --- | --- | --- | --- |
| #397 | grafana 13.1.13 | closed, the App opens it again; stays red (outside this track) | merged 2026-12-30 |
| #412 | helm 4.3.3 | closed, the App opens it again; the owner records the checksum (34.5) | |
| #418 | the build layer | closed, the App opens it again; stays red (outside this track) | |
| #450 | the e2e probe image, curl-multi 8.24.0 | closed first, as the trial; the App opens it again | closed 2026-12-30; #644 of the App, merged 2026-12-30 |
| #501 | cosign 2.6.6 | closed, the App opens it again; the owner records the checksum (34.5) | |
| #503 | Renovate 42.99.0 | closed, the App opens it again; stays red (outside this track) | |
| #504 | valkey's image 9.2.2 under `chart/` | replaced by the group of 34.3 | closed by Renovate 2026-12-29 for the group #636, which was opened with the owner's token and is still to be closed |
| #508 | ginkgo 2.40.3 | replaced by the group of 34.3, green after 34.2 | closed by Renovate 2026-12-29 for the group #637, which was opened with the owner's token and is still to be closed |
| #509 | `golang.org/x/vuln` 1.11.0 | closed, the App opens it again | |
| #518 | grafana's image 13.1.11 under `chart/` | replaced by the group of 34.3 | as #504: #636 |
| #519 | gomega 1.47.5 | replaced by the group of 34.3, green after 34.2 | as #508: #637 |
| #521 | BuildKit 0.35.2 | closed, the App opens it again | |
| #528 | `github.com/go-openapi/swag/yamlutils` 0.31.0 | closed, the App opens it again | |
| #563 | pyyaml 6.0.5 | closed, the App opens it again; the owner records the hashes (34.6) | |
| #569 | `actions/upload-pages-artifact` 5.0.1 | closed, the App opens it again | |
| #570 | syft 1.58.0 | closed, the App opens it again; the owner records the checksum (34.5) | |
| #571 | grype 0.124.0 | closed, the App opens it again; the owner records the checksum (34.5) | |
| #572 | cert-manager 1.22.0 | closed, the App opens it again | |
| #573 | cert-manager's chart 1.22.0 | closed, the App opens it again | |
| #622 | grafana's chart 15.6.0 | closed, the App opens it again | |

- [x] **34.17.1** The first run under the App ended green with those of the twenty still open that had no end yet (run 52810950573, 2026-12-30)
- [x] **34.17.2** #450 closed, its branch deleted; the next run opened it again under the App (#644, run 52823647384)
- [ ] **34.17.3** The others closed the same way; each row has its end
- [ ] **34.17.4** Owner action 11: the secret `RENOVATE_TOKEN` deleted, the old token revoked

### 34.18 The definition of done, measured

- [ ] **34.18.1** 14 days after 34.17.4, the four numbers of the spec's "Definition of done", each with the query that read it
- [ ] **34.18.2** The track closed in `conductor/tracks.md` and `conductor/index.md`; what is still open goes to `tasks/todo.md`

## Verification

For this pull request, on its tree:

- `node .claude/skills/ears-notation/scripts/ears-validator.js .specs/dhc-catalogue-mvp/requirements.md`: 218 criteria, the sixteen new ones valid, the same 27 older ones failing as on `main`
- `scripts/lint-live-evidence.sh`: 218 criteria, one row each
- the link check over every Markdown file, `scripts/lint-policy-schema.sh`, `scripts/lint-workflow-policy.sh`, `scripts/render-verification.sh --check`, `scripts/render-tracking.sh --check`, `scripts/lint-conventions.sh`, `scripts/lint-register-dates.sh`, `scripts/lint-trust-table.sh`
- `git diff --check`

For each building pull request: its own suite, `validate.yml`'s checks, and the live evidence its section names.

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-29 | 34.1 | The nine criteria of Requirement 7 are 7.27 to 7.35 and the task group is 34. The owner's text numbers them 7.24 to 7.32, and the group was to be 33 | Pull request #623 (track one-image_20261229, opened 2026-12-29 at 13:14 UTC) took 7.24 to 7.26 and group 33 while this spec was written. The owner's text says to take the next free ones if others came first | Renumbered in the owner's order before anything was committed; the spec's wording table names the owner's number beside each changed criterion. Whichever of the two pull requests merges second is rebased: both add lines at the same six places |
| 2026-12-29 | 34.1 | The counts are today's: 22 open pull requests, 20 of Renovate, 10 green. The owner's text of 2026-12-28 says 20, 19 and 9 | #621 merged and #622 and #623 opened since | The spec states today's numbers with their date |
| 2026-12-29 | 34.1 | Both Apps' keys are secrets of an environment that serves `main` alone. The reviewers asked this for the approving key alone | A workflow on a pull request's branch reads a repository secret. Whoever holds Renovate's one-hour token could push such a workflow and turn the hour into a key that does not expire | Owner actions 4, 5 and 7. The price: task 34.13 cannot be tried before its merge; going back is one revert |
| 2026-12-29 | 34.1 | A sixth open question, f (a tag that moved), joins the five that were handed to this spec | 3.5 admits a "digest" update of a from-source upstream, and 3.18 follows 3.5; whether a moved tag should ever be approved by rule is the owner's call and was not asked before | Drafted as "the job admits what 3.5 admits"; the other answer is one changed expectation in task 34.9 |
| 2026-12-29 | 34.2, 34.3, 34.5, 34.7, 34.10 to 34.12 | The seven parts are in pull request #624 with the spec, not in seven pull requests of their own | The owner asked on 2026-12-29 to put them into one | #625 (34.3), #626 (34.11), #627 (34.7), #628 (34.12), #629 (34.10), #630 (34.2) and #631 (34.5) closed as superseded by #624. The other eight parts follow as pull requests of their own |
| 2026-12-29 | 34.5 | For crane the command demands more than who signed: the build record also has to name the repository google/go-containerregistry | crane's signer is a build service shared by many repositories | `scripts/check-pin.sh` refuses a record of another repository |
| 2026-12-29 | 34.5 | kyverno's and cosign's signatures cannot be checked where Sigstore's service is out of reach, as in the devcontainer | The check needs keys from that service | The command says the signature is not checked, ends with exit 2 and prints no line to record |
| 2026-12-30 | 34.4 | One session wrote the test and its wrong config; no separate RED and GREEN agents | The task changes no production code: `renovate.json5` met the rule already, so there was nothing for a GREEN agent to write | The test was seen red on four broken copies of `renovate.json5`, one change at a time, and green on the unbroken one (#639) |
| 2026-12-30 | 34.13 | The environment `renovate` holds four secrets, not two: `DHI_USERNAME` and `DHI_TOKEN` stand there beside the App's | The lint has every secret of a job that names an environment declared at the job's entry. Tried on a copy: the two declared at the workflow fail with two lines, all four at the entry pass | Owner action 5 of the spec names all four. The price: the Docker Hub token is renewed in two places, since `build.yml` reads the repository's (register row M33) |
| 2026-12-30 | 34.13 | One session wrote the test and the change; no separate RED and GREEN agents | One workflow, one setting and their documents | The six cases were seen failing before the workflow and the setting changed, each for its stated reason |
| 2026-12-30 | 34.13 | CodeQL's default setup had to be switched on before the first pull request of the App could merge; no owner action named it | `main_sec` asks for CodeQL's results and CodeQL was not set up, which the administrator's bypass had hidden | The owner switched it on; the manual's "Branch protection" says so. The price: each pull request waits for one more check |
| 2026-12-31 | 34.9 | A commit that changes while the version stays is refused, where the plan had it approved; Req 3.5 loses "digest" and the `github-tags` automerge rule in `renovate.json5` its word `digest` | The owner's decision on open question f: a moved tag is a typical sign of a compromised upstream, and once merged the daily check no longer reports it | One session changed the two expectations (case 16 (a) of the script's suite, the rule test) and saw both fail before the fix; no separate RED and GREEN agents |
| 2027-01-01 | 34.14 | From-source patches are approved by the job and merged by the maintainer until two were; Req 3.5 and the rule in `renovate.json5` say so | The owner's decision after a council of four on the price of the job: that route publishes an upstream's code and had never run | One later pull request sets `automerge: true` (register row M9) |
| 2027-01-01 | 34.14 | The job's work stands in a script, `scripts/judge-renovate.sh`, and the policy file gains two values, Renovate's login and its commit address | A workflow cannot be tried before its merge, a script can; the address cannot be derived from the login, since it holds the App's user id | 20 checks of its own; the lint holds the workflow's trigger, condition and checkout |
| 2027-01-01 | 34.14 | The owner adds an Actions policy that allows `pull_request_target` for `renovate-approve.yml` alone | Since 2026-12-02 GitHub blocks that trigger by default in public repositories (its changelog of that day); found on 2027-01-01 while #678 was reviewed, after the spec | One more setting by hand, which preflight cannot read |
| 2027-01-01 | 34.14 | The job also starts when a pull request is edited, and for every base | The security review of #678: base changed, commits pushed, base changed back left an approval standing | More runs, one for each edited title or text; 34.15 tries this case too |
| 2027-01-01 | 34.14 | One session wrote the tests and the change; no separate RED and GREEN agents | The parts depend on each other's names | Every new check was seen failing first, but for the one that holds a correct workflow passes |
