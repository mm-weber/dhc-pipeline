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

## Scope

**In scope:** every live criterion; the reader documents' statements of behaviour; the phase-5 findings; the fixes the owner decides.

**Out of scope:** new requirements beyond an amendment the owner decides; `data/` (the owner's research drop); `triage/LOG.md` history (new entries only); image definitions, except where a disposition requires a definition change (it republishes the image, so it is named in the cluster's pull request); the open tracks (grafana's reactivation) and the carried reads of the SLSA track.

## Risks

- **Scale.** 162 criteria and their documents in nine readings and a re-check: about fifteen agent runs for the review alone. The readings run one requirement group at a time, so a reading that goes wrong is redone alone.
- **Verdicts that are claims.** A reader can mistake a comment for a mechanism. Mitigation: the second reader, and `file:line` for every mechanism.
- **Fix scope creep.** A finding can tempt a redesign. Mitigation: each fix is the owner's decision with its cost stated; a redesign is a track of its own.
- **Definition changes republish.** Any fix that touches `image/*/image.yaml` rebuilds and republishes that image on merge; it is named before the owner decides.
