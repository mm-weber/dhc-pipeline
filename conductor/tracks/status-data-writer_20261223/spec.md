# Track specification: The status branch takes commits from the rescan's one job alone

**Track ID:** status-data-writer_20261223
**Type:** hardening
**Priority:** medium
**Created:** 2026-12-23
**Author:** the owner, drafted by the agent
**Spec source:** the owner's request of 2026-12-23, after the first rescan that wrote the branch (run 51190707946): protect it also against a workflow job with `contents: write` that adds a commit with wrong data; `.specs/dhc-catalogue-mvp/tasks.md` task 26.5

## Description

The branch `status-data` holds the rescan's clocks and, in its history, the log (Req 6.47, 6.67). The ruleset `status-data` refuses deleting it and rewriting its history. It does not refuse an ordinary commit, so any job with `contents: write` can add one. All workflow jobs push as one GitHub App, so no ruleset tells them apart. A deploy key, an SSH key that belongs to this repository alone, can be the one exception.

## Functional requirements (EARS)

### FR-1: One key, one job (Req 6.71)

THE Scan Pipeline SHALL push that status data with a deploy key that the job `status-data` alone reads, from the environment `status-data` that job alone names, and SHALL hold no write permission on the contents in any job of that workflow.

- [x] Rule R6 of `lint-rescan-reads.sh` holds the shape, each case seen failing first
- [x] A rescan on main commits with the key

### FR-2: Every other writer refused (Req 6.71, 9.8, 9.9)

THE Repository SHALL commit a ruleset that refuses creating or updating the status branch to every writer but a deploy key, apart from the ruleset without a bypass that refuses deletion and force pushes, because a bypass covers its whole ruleset.

- [x] Both files under `.github/rulesets/`, compared daily with the live ones
- [x] A push by another writer refused, seen live

## Out of scope

Wrong data computed by the rescan itself: a new commit repairs it.

## Risks

| Risk | Answer |
| --- | --- |
| A long-lived secret | Its environment serves `main` alone; one job reads it; the register names its renewal |
| The key can push to other branches | `main` keeps its own ruleset; the script refuses `main` |
| Another deploy key with write access gets the same exception | GitHub names the exception by kind, not by key: the register says none other may be added |
| The key is missing or wrong | The job fails by name, nothing is lost, the next run carries the clocks forward |
