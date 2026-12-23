# Implementation plan: The status branch takes commits from the rescan's one job alone

**Track ID:** status-data-writer_20261223
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-23
**Status:** [~] in progress

## Phase 1 (one pull request)

- [x] **1.1** Req 6.71 with its dated note; task 26.5; this track
- [ ] **1.2 RED and GREEN:** rule R6: the key, the environment, no `contents: write` in any job; the workflow and the policy file
- [ ] **1.3** The second ruleset, the documents, the ledger, the register
- [ ] **1.4** The pull request; the owner creates the key first, merges, then creates the ruleset (checkpoint)
- [ ] **1.5** The first rescan with the key read; a push by another writer refused; the record

### Verification (orchestrator)

- [ ] Every suite this change touches and the lints as validate runs them, green
