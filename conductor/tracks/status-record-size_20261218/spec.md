# Track specification: The status keeps its state outside one issue body

## Overview

**Track ID:** status-record-size_20261218
**Type:** feature
**Priority:** medium (no outage yet; the body already exceeds the limit GitHub documents, and the real cap is unmeasured)
**Created:** 2026-12-18
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2026-12-18 after the scalability council (its first wall); `.specs/dhc-catalogue-mvp/tasks.md` task 26.1

### Description

Each scheduled rescan publishes the status (Req 6.46, 6.47) to that month's status issue as a table and as a fenced JSON block, and the next rescan reads its previous status back from that issue's JSON block (`rescan.yml`, step "catalogue status, the previously published data"). The issue is both the publication and the run's memory.

Measured on 2026-12-18 on issue #479 ("Catalogue status 2026-12"): the body is 86,839 characters for seven definitions, of which the JSON block is 69,983 and the table and text 16,856. GitHub documents a 65,536-character limit on an issue body; the manual records that #151 still updated at 88,362 and that the limit was never checked. So the cap that holds is unknown, nothing checks the size before publishing, and a month with more definitions or more open findings can push the body past whatever the cap is: the status would stop publishing, and the next run would lose its memory.

## Functional requirements (EARS)

### FR-1: Measured first (Req 6.47)

THE Repository SHALL measure, before any change, the body size GitHub accepts for an issue edit, and how the status issue's size grows with definitions and open findings over this repository's months so far.

**Acceptance criteria:**

- [ ] A note under `data/`: the cap measured on a repository the owner names for it (open question 1), the body sizes of the status issues of every month so far, and their split between table and JSON

### FR-2: The state kept outside the issue (Req 6.46, 6.47, 6.61; 6.47 amended)

WHEN a scheduled rescan completes THE Scan Pipeline SHALL publish that run's status data as a file in one declared place outside the status issue (open question 2), SHALL read the previously published status data from that place, and SHALL publish to that month's status issue the table and a link to that file instead of the fenced JSON block.

**Acceptance criteria:**

- [ ] Req 6.47 amended in `requirements.md`, with a dated note, and its new text passing the EARS check
- [ ] The rescan's suites: the next run's clocks carried forward from the declared place; a month's first run with no data there reads the issue's JSON block once, so the move loses no history
- [ ] The issue body for today's catalogue under 20,000 characters

### FR-3: The size held (Req 6.47)

IF a status issue body to be published exceeds that catalogue policy file's declared ceiling THEN THE Scan Pipeline SHALL publish the status data and the page, SHALL leave the issue as it was, and SHALL fail that run naming the size and the ceiling.

**Acceptance criteria:**

- [ ] A ceiling declared in `catalogue-policy.yaml`, below the measured cap; a suite case over it, seen failing first

### FR-4: The evidence (Req 7.11)

THE Repository SHALL record the measurement, the move and the first rescan after it in its ledger and LOG.

**Acceptance criteria:**

- [ ] Ledger rows 6.46, 6.47 and 6.61 name the change; one LOG entry; the first rescan after the merge read, its clocks equal to the run before for every finding unchanged

## Scope

### In scope

- The status's publication and its read-back in `rescan.yml` and the scripts that build and publish it; the catalogue policy file's new keys

### Out of scope

- What the status computes (Req 6.46's clocks), the cve issues, the page's layout beyond its data source

## Dependencies

- None open.

## Risks

| Risk | Mitigation |
| --- | --- |
| The move loses a month's carried-forward clocks | FR-2's one-time read of the issue's JSON block, and the first rescan after the merge compared with the run before |
| The declared place can be edited by hand, unlike a bot-written issue | Open question 2 weighs each place by who can write it |

## Open questions (the owner's calls)

1. **Where the cap is measured.** Drafted: a private scratch repository the owner creates for it, one issue edited at growing sizes until GitHub refuses; nothing written to this repository's issues.
2. **The declared place for the status data.** Drafted: the GitHub Pages site the rescan already publishes, where Req 6.61 already puts that run's status data, read back by the next run over HTTPS. The other places: a workflow artifact of the last run (expires, and needs the run's id), or a data branch written by the rescan (versioned, but a branch anyone with write access can edit).

## References

- `rescan.yml` steps "catalogue status, the previously published data", "catalogue status, published to the status issue", "upload the status data"; issue #479; the manual's paragraph on the status issue's growth (finding F72)
