# Implementation plan: The status branch takes commits from the rescan's one job alone

**Track ID:** status-data-writer_20261223
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-23
**Status:** [x] complete: #581 (f2a2f059); two rescans on main with the key and one refused push read on 2026-12-23

## Phase 1 (one pull request)

- [x] **1.1** Req 6.71 with its dated note; task 26.5; this track
- [x] **1.2 RED and GREEN:** rule R6: the key, the environment, no `contents: write` in any job; the workflow and the policy file
- [x] **1.3** The second ruleset, the documents, the ledger, the register
- [x] **1.4** The pull request; the owner creates the key first, merges, then creates the ruleset (checkpoint) (#581, merged 2026-12-23 as f2a2f059; both rulesets live before the first rescan)
- [x] **1.5** The first rescan with the key read; a push by another writer refused; the record

### Verification (orchestrator)

- [x] Every suite this change touches and the lints as validate runs them, green
