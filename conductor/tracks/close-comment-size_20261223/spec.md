# Track specification: A close comment that stays short, its evidence in the data branch

## Overview

**Track ID:** close-comment-size_20261223
**Type:** feature
**Priority:** low (no clock; the catalogue has seven supported digests)
**Created:** 2026-12-23
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 26.4; the owner's answer 3 of 2026-12-18 (the comment cites a checksummed list in the data branch) and go of 2026-12-23

### Description

When the rescan closes a cve issue, its comment carries all the evidence: the images the issue was filed against, every supported digest examined, and the covering statements or the SBOM versions. Each of these lists grows with the catalogue. GitHub documents 65,536 characters for a body.

**The limit is nearer than task 26.4 says.** Its 565 digests count one list, the examined digests of #460. Measured on 2026-12-23 on three real closes:

| Part of the comment | Measured | Per digest |
| --- | --- | --- |
| Filed against, both platforms in full | 1,134 characters for 10 manifests (#547) | about 227 |
| Examined, with tags and manifests | 1,205 characters for 7 digests (#547) | about 172 |
| Covering artifacts, one per manifest | 457 characters for 2 manifests (#460) | about 457 |
| Covering artifacts, six per manifest | 3,047 characters for 2 manifests (#263) | about 3,000 |

A finding in a library every image carries fills the first two lists for every image: 65,536 characters at about 160 digests. Covered by one exception per manifest, the first and third do so at about 95. These are projections from today's lines, not runs.

**What happens there:** `gh issue close --comment` fails, the step stops at that issue, and the remaining closes and reopens of that day are not applied. The next day it fails again.

**What the real limit is** is not known: the body of #479 was accepted with 86,847 characters. This track does not depend on it, because the comment gets a bound of its own far below.

### The order problem

The comment is posted in the job `rescan`. The data branch is written afterwards, by the job `status-data`, the only one that can (Req 6.71). A comment that cites a file there would cite it before it exists, and for ever wrongly when that commit fails. The status branch also holds only the latest run's files at its tip, so a link has to name the commit, which is known only after the push.

So the closes and reopens are applied after the commit, by a job of their own (open question 1).

## Functional requirements (EARS)

### FR-1: Evidence in the data branch (Req 6.47, 6.52, 6.53, 6.57 amended)

WHEN a scheduled rescan decides to close or to reopen a cve issue THE Scan Pipeline SHALL write that decision's whole evidence, everything its comment names today, to one file per issue in that run's status data, and SHALL commit those files to that status branch in that run's one commit.

**Acceptance criteria:**

- [ ] The lifecycle tool's suite: a close on absence, a close on coverage and a reopen each give a file holding every digest, manifest, covering artifact, SBOM version and earlier report today's comment names; each case seen failing first
- [ ] A run that closes and reopens nothing writes no such file, and the previous run's are gone from the tip and still in the history
- [ ] The next run's read of the status data (Req 6.67) is unchanged by these files

### FR-2: A comment of bounded size (Req 6.52, 6.53, 6.57 amended)

WHEN THE Scan Pipeline closes or reopens a cve issue THE Scan Pipeline SHALL comment on that issue with that decision's reason and label, how many supported digests it examined, those reports' scanner and database versions, at most a declared number of evidence lines with how many it left out, a link to that decision's evidence file at that run's commit, and that file's SHA-256 checksum, so that no comment's size depends on how many digests that catalogue has.

**Acceptance criteria:**

- [ ] The suite: 1,000 generated digests, all carrying one finding with six covering artifacts per manifest, give a comment under 20,000 characters; the same for a close on absence and a reopen
- [ ] The checksum in the comment is that of the committed file, byte for byte
- [ ] The number of lines is declared in `catalogue-policy.yaml` and held by its schema

### FR-3: Applied after the commit (Req 6.52, 6.53, 6.57)

WHEN that run's status data is committed to that status branch THE Scan Pipeline SHALL apply that run's closes, reopens and label changes in a job of its own. IF that commit fails THEN THE Scan Pipeline SHALL apply none of them in that run and SHALL name each one it did not apply.

**Acceptance criteria:**

- [ ] The job holds `issues: write` and no other write permission, and does not name the deploy key or its environment (rule R6 of `lint-rescan-reads.sh` still green)
- [ ] The apply step is a script with a suite and a stub `gh`: the order of state change and label as today; one issue's failure named, the others still applied, the job red
- [ ] A lint rule holds that the job runs only after a successful commit, seen failing first
- [ ] The next run decides an action that was not applied again, from that day's evidence

### FR-4: Seen live and recorded (Req 7.11)

THE Repository SHALL record this change and its first live close in its ledger and LOG.

**Acceptance criteria:**

- [ ] Ledger rows 6.52, 6.53 and 6.57 name the change; one LOG entry
- [ ] The first close on main read: the link opens, the checksum equals the file's

## Scope

### In scope

- The comments of closes and reopens; the evidence files; the job that applies them; the criteria named above, each amended with a dated note in phase 1

### Out of scope

- **Which issues close or reopen, and their labels:** no rule changes.
- **The body of a new cve issue** (open question 3). Its row "Affected images" lists the same manifests in full, 1,134 characters for five images in #547, and passes 65,536 at about 285 images carrying one finding. The rescan reads that row back to grade a close (Req 6.56), so it needs a design of its own.
- Comments already posted: they stay as they are.

## Dependencies

- Tasks 26.1 and 26.5 (#579, #581), both merged.

## Risks

| Risk | Answer |
| --- | --- |
| A reader of a closed issue has to follow a link for the full list | The comment keeps the reason, the counts, the versions and the first lines |
| The branch is lost, and the evidence with it | A ruleset refuses deleting it and rewriting it, for everyone (Req 6.71) |
| A day whose status data is not built or not committed applies no close | The run is red and names them; the next run decides them again. A late close is safe, and a reopen a day late is the price |
| Many closes on one day repeat the examined digests in each file | About 172 characters a digest: 1,000 digests and 30 closes are about 5 MB before git compresses them. Measured in phase 1; one shared file per run if it matters |

## Open questions (the owner's calls)

1. **When are closes applied?**
   - **A, after the commit (drafted):** the link always works and names the exact commit. A failed commit delays the closes by a day.
   - **B, before it, as today:** no new job. The comment can name only a file that may never arrive, and no commit.
2. **Is every comment short?**
   - **A, always (drafted):** one shape, exercised on every close from the first day.
   - **B, only when the full text would not fit:** today's comments stay complete on the page, but the short shape first runs live years from now, on the day it is needed.
3. **The body of a new issue, which has the same limit?**
   - **A, a task of its own, 26.6 (drafted):** this track stays small.
   - **B, in this track:** one design for both, and a larger pull request.

## References

- `triage/rescan/lifecycle.go` (`closeCovered`, `closeAbsent`, `Lifecycle`); `rescan.yml` step "issue lifecycle, applied" and job `status-data`; `scripts/status-branch.sh`; issues #263, #460, #547
