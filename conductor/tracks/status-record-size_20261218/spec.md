# Track specification: The status split by definition, out of the issue, for a catalogue of a thousand images

## Overview

**Track ID:** status-record-size_20261218
**Type:** feature
**Priority:** medium (no outage yet; the one issue body that holds the status cannot hold it past a few more definitions)
**Created:** 2026-12-18
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2026-12-18 after the scalability council, and the owner's correction of the same day: no measurement of GitHub's cap; a design that holds from 100 to 1,000 images; `.specs/dhc-catalogue-mvp/tasks.md` task 26.1

### Description

Each scheduled rescan publishes the status (Req 6.46, 6.47) to that month's status issue as a table and as a fenced JSON block (Req 6.66), and the next rescan reads its previous status back from that issue (Req 6.67). The issue is the publication, the run's memory and, through its edit history, the record of each day.

Measured on 2026-12-18 on issue #479 ("Catalogue status 2026-12"), seven definitions:

| Part of the body | Characters | Per definition | At 100 definitions | At 1,000 |
| --- | --- | --- | --- | --- |
| The JSON block | 69,983 | about 10,000 | about 1,000,000 | about 10,000,000 |
| The table and text | 16,856 | about 2,400 | about 240,000 | about 2,400,000 |
| The whole body | 86,839 | about 12,400 | about 1,240,000 | about 12,400,000 |

GitHub documents 65,536 characters for an issue body. Whatever the real cap, no one issue holds the status of 100 definitions, and the table alone outgrows it before 30. The catalogue page (Req 6.61) is one page rendered from the same data, and grows the same way.

So the status has to be kept per definition, in a place built to hold many files, with every reader (the next run, the page, the issue, a consumer) reading only what it needs.

## Functional requirements (EARS)

### FR-1: One status file per definition (Req 6.46, 6.47 amended)

WHEN a scheduled rescan completes THE Scan Pipeline SHALL write that run's status data as one file per active definition, holding that definition's repositories, supported digests and findings with their clocks, and one index file holding the run, the policy's ceilings, the catalogue-wide aggregates and, per definition, its file's name and its counts, so that no file's size depends on the number of definitions but the index's line per definition.

**Acceptance criteria:**

- [x] Req 6.47 amended in `requirements.md`, with a dated note, its new text passing the EARS check
- [x] The status tool's suite: today's catalogue gives seven definition files and an index whose aggregates equal today's status data's; each case seen failing first

### FR-2: Kept where many files belong, with their history (Req 6.47, 6.67 amended)

THE Scan Pipeline SHALL keep the index and the definition files in one declared place that keeps each day's version (open question 1; drafted: a data branch of this repository, written only by a job of its own, as the page's job is the only holder of `pages: write`), and WHEN a scheduled rescan reads the previously published status data THE Scan Pipeline SHALL read the index and each definition's file from that place and SHALL fail that read by name when the index names a file that is not there.

**Acceptance criteria:**

- [x] Req 6.67 amended, with a dated note
- [x] The rescan's suites: the next run's clocks carried forward from the declared place; a definition added or retired between two runs read right (its file new, or kept and no longer named) (held in parts: `status-branch_test.sh` case 10, a file no longer written leaves the tip and stays in the history; `TestSplitStatus_WhatNoDefinitionHoldsIsInItsRepositorysOwnFile`, its open rows go to its repository's own file; no case adds or retires a definition between two whole runs)
- [x] The job that writes the place holds that one write permission and nothing else; the rescan job's permissions unchanged (since task 26.5 that job holds no write permission either: it pushes with a deploy key, Req 6.71)

### FR-3: The issue a bounded summary (Req 6.47, 6.66 amended)

WHEN a scheduled rescan publishes the status THE Scan Pipeline SHALL publish to that month's status issue the catalogue-wide counts, at most a declared number of findings ordered by how far they are past their ceiling and then by age, and a link to the index and to the page, so that the body's size does not grow with the number of definitions (open question 2).

**Acceptance criteria:**

- [x] Req 6.66 amended, with a dated note; the number declared in `catalogue-policy.yaml`
- [x] The issue tool's suite: a catalogue of 1,000 generated definitions gives a body under 20,000 characters; each case seen failing first

### FR-4: The page per definition (Req 6.61 amended)

WHERE that catalogue policy file enables its catalogue page WHEN a scheduled rescan completes THE Scan Pipeline SHALL render one index page listing every definition with its counts and one page per definition with what Req 6.61 asks of each, each from that definition's status file.

**Acceptance criteria:**

- [x] Req 6.61 amended, with a dated note; the page's suite: a catalogue of 1,000 generated definitions renders an index page under 500 KB and each definition's page from its own file alone

### FR-5: Nothing lost in the move (Req 6.46)

WHEN the first scheduled rescan after this change finds no index in the declared place THE Scan Pipeline SHALL read the previously published status data once from the current month's status issue, as today, and SHALL write the index and every definition's file from it.

**Acceptance criteria:**

- [x] A suite case: the move from the issue to the declared place keeps every finding's clocks; the first rescan on main after the merge read, its clocks equal to the run before for every unchanged finding

### FR-6: The evidence (Req 7.11)

THE Repository SHALL record the change and the first rescans after it in its ledger and LOG.

**Acceptance criteria:**

- [x] Ledger rows 6.46, 6.47, 6.61, 6.66 and 6.67 name the change; one LOG entry

## Scope

### In scope

- The status tool's output split per definition, the index, the read-back, the declared place and the job that writes it; the issue's summary; the page split into an index and per-definition pages; the catalogue policy file's new keys

### Out of scope

- What the status computes (Req 6.46's clocks); the cve issues and their lifecycle (track per-digest-lifecycle_20261218); the rescan's own run time (one job, about 66 seconds per digest, a separate wall)

## Dependencies

- None open. Track attest-on-change_20261218 adds a re-check record to the same status data; whichever merges second takes the other's shape.

## Risks

| Risk | Mitigation |
| --- | --- |
| The move loses a month's carried-forward clocks | FR-5's one read from the issue, and the first rescan after the merge compared with the run before |
| A data branch is a place anyone with write access can edit by hand | Open question 1: the branch protected by a ruleset so only the writing job's identity may push to it; a hand edit then needs the administrator, as the ruleset today |
| One definition's file fails to write and the index names it | FR-2's read fails by name; the writing job writes the definition files before the index, so a failed run leaves the earlier index whole |

## Open questions (the owner's calls)

1. **The declared place.** Each choice holds 1,000 small files; they differ in history and in who can write.
   - **A data branch of this repository (drafted).** Each day's status is a commit, so the history and the diff of every day stay in git, and the next run reads it from git. Cost: a job with `contents: write` on that branch, and a ruleset so nothing else writes it.
   - **The GitHub Pages site.** No new permission: the site is already published, and the next run reads the deployed files. Cost: the site keeps only the latest day, so the daily history lives only in the run's artifacts, which expire.
   - **A store outside GitHub** (object storage). Fits beyond 1,000 and other tools can query it. Cost: credentials and a service to run, outside this repository's free and public model.
2. **What the monthly issue keeps.** Drafted: a bounded summary, the counts, the worst findings up to a declared number, and the links; it still notifies watchers and keeps a dated record. The other choice: retire the status issue and leave the page and the cve issues, which amends Req 6.66 further.

## References

- `rescan.yml` steps "catalogue status, the previously published data", "catalogue status, published to the status issue", "upload the status data", "upload the catalogue page", and the job "publish the catalogue page"; `scripts/status-issue.sh`, `scripts/status-publish.sh`; issue #479; the manual's paragraph on the status issue's growth (finding F72)
