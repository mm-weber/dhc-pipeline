# Implementation plan: The log address and the feed addresses taken from the policy file

**Track ID:** policy-addresses_20261208
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-08
**Status:** [x] complete (phase 0 as #498, merged 2026-12-08 as 57a032d; phase 1 as #500, merged 2026-12-09 as 00ca296)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (7.7 and 7.10 amended, 7.13 added, its ledger row awaiting, task 21.3's entry) and the track; the owner confirms by merging, and answers the four open questions of the spec by review or leaves them as drafted. Phase 1 is one pull request built by TDD: the log's address first, then the EPSS address, then a workflow's environment values, then the schema lines, the wiring, the documents, the live exercise on the pull request itself and its record. The track's closing ticks ride with the next small step's phase 0 pull request, as this pull request carries those of track policy-schema_20261207.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing case in the suite the slice names, runs it and reports the failure reason, and then a GREEN agent, which makes that case pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites and the lints against this repository itself, and commits, signed: two commits per slice, the failing case and then the change that passes it, so each case is on record failing.

Every GREEN commit leaves this repository's own checks green. That fixes the order: a key enters the policy file and the schema before a script asks for it, and the schema admits a workflow's `env` before the lint asks for one.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `policy-addresses` from main d247b73.

### Tasks

- [x] **0.1 The amendment** (Req 7.7, 7.10, 7.13): requirements.md amends 7.7 and 7.10, gains 7.13 and its amendment paragraph; design.md's policy-file paragraph names the addresses, their readers and what was rejected, and its error-handling table gains one row and one clause; tasks.md's entry 21.3 with its coverage; the ledger gains row 7.13, unexercised, awaiting phase 1's pull request
- [x] **0.2 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.3 The closing ticks of track policy-schema_20261207**: its plan, its metadata, the registry and the index, after #494 merged on 2026-12-08 as d247b73
- [x] **0.4 The pull request**: title `conductor: track policy-addresses_20261208, the log and feed addresses taken from the policy file (Req 7.13; task 21.3)`, a TL;DR, the four open questions each with its options, costs and a recommendation; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-08, #498 merged as 57a032d) The twelve FR statements and criteria 7.7, 7.10 and 7.13 pass the EARS validator in its acceptance-criteria shape; `scripts/lint-live-evidence.sh .` green after the requirements change; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the addresses, their readers, the lint, the live exercise (one pull request)

Dependency: phase 0 merged, and the owner's answers to the open questions, or none, which means as drafted. The owner merged #498 and named no other answer, so the four stand as drafted. Worktree `policy-addresses-read` from the new main (57a032d).

### Tasks (slices 1.1 to 1.12: RED agent, GREEN agent, orchestrator commits)

Each slice adds one case to one suite. The assertions of one slice are one refusal shape.

- [x] **1.1 RED and GREEN: `verification.rekor` in the file and in the schema** (FR-1) (red 88810de, green 73c7a2e): RED in `scripts/lint-policy-schema_test.sh`: a copy whose `verification.rekor` is not an `https://` address fails naming the key, and a copy without the key fails with `Required field missing` beside it. It fails because neither the policy file nor the schema has the key. GREEN: one line in each, the policy file's with its comment (what reads it, what it does not set)
- [x] **1.2 RED and GREEN: the renderer writes the declared log** (FR-2) (red 5e7c9f1, green c84837c): RED in `scripts/render-verification_test.sh`: a sandbox whose policy file declares another log renders that address for every attestor and `rekor.sigstore.dev` nowhere. GREEN: the text at line 117 becomes the value read; `--check` on this repository stays green with no rendered file touched
- [x] **1.3 RED and GREEN: the renderer refuses a file without the key** (FR-5) (red eb861cd, green ba24c54): exit 2, `verification.rekor` and `Req 7.13` in the message, no artifact written or changed; an empty value the same
- [x] **1.4 RED and GREEN: the retention lookup asks the declared log** (FR-3) (red f51ed7b, green 4db2302): RED in `scripts/reattest_test.sh`: with another log declared, the lookup after a replacement goes there, also with `REATTEST_REKOR` set to a third address. GREEN: the default and the variable leave the script
- [x] **1.5 RED and GREEN: the re-attestation refuses a file without the key** (FR-5) (red bb2dddf, green 7f42868): exit 2 naming the key and Req 7.13 before anything is attested, no request sent
- [x] **1.6 RED and GREEN: the EPSS lookup asks the declared address** (FR-4) (red 0e9e441, green 9944beb): RED in `scripts/epss-lookup_test.sh`: the script copied into a sandbox repository whose policy file declares another address; the one request goes there with the same query. GREEN: the text at line 40 becomes the value read from the policy file of the repository the script sits in
- [x] **1.7 RED and GREEN: the EPSS lookup refuses a file without the key** (FR-5) (red bb0e5ba, green 873331d): no `feeds.first-epss`, an empty one and no policy file each give exit 2 naming the key and Req 7.13, no request, no `<out.json>` written; exit 3 stays what it was, a lookup that failed
- [x] **1.8 RED and GREEN: the schema admits a workflow's `env`** (FR-9) (red 31251c6, green e2f369a): RED in `scripts/lint-policy-schema_test.sh`: a workflow whose `env` holds a list fails by its path; a workflow with a well-formed `env` passes. The second assertion fails today, because the schema refuses the key
- [x] **1.9 RED and GREEN: an environment value that differs from its declaration fails by name** (FR-6) (red 37decda, green 59c4ea8): RED in `scripts/lint-workflow-policy_test.sh`: a workflow whose top-level `env:` carries a declared variable with another value fails naming the workflow, the variable and both values
- [x] **1.10 RED and GREEN: both directions** (FR-6, FR-8) (red e225a2d, green a22640d): a variable the workflow carries and the declaration lacks fails, and so does one declared that the workflow lacks. The GREEN commit also declares this repository's own `TRIVY_DB_REPOSITORY` for `build.yml` and `rescan.yml`, as an alias of `feeds.trivy-db`, because from this change on the lint refuses an undeclared one (the way task 16.8 declared the `drill` input in the change that began to hold inputs)
- [x] **1.11 RED and GREEN: a declared variable set again lower down fails naming the place** (FR-7) (red 59b1df4, green c2835bc): in a job's `env:`, in a step's `env:` and as an assignment in a step's `run:` text
- [x] **1.12 RED and GREEN: the four feeds by name** (FR-9) (red 003dc94, green 797d02f): RED in `scripts/lint-policy-schema_test.sh`: a copy without `first-epss` fails naming `feeds.first-epss`. The guard "a fifth feed passes" turns around in the same slice: a fifth feed without its schema line fails as an unexpected element. Dropped if the owner answers open question 4 with the map kept
- [x] **1.13 The grype variable** (cc0f911) (FR-8; orchestrator, the lints are the test): `GRYPE_DB_UPDATE_URL` in both workflows' `env:` block and in both declarations, as an alias of `feeds.grype-db`; each workflow's comment above its block; `scripts/lint-workflow-policy.sh .`, `scripts/lint-policy-schema.sh .`, `scripts/lint-rescan-reads.sh`, `scripts/lint-trust-table.sh` and `yamllint` rehearsed. Dropped if the owner answers open question 3 with grype left alone
- [x] **1.14 The documents** (03825bb) (FR-11): the comment above `feeds` and each entry's; the manual's trust-boundary rows, script rows and the passage on what a fork edits; `docs/lanes.md`; the conventions rule that names the workflow policy lint, if one does
- [x] **1.15 The live exercise** (FR-10) (green d915838 run 48105805591; 35879f5 run 48109160268 red; 27308ce run 48110855962 red; e0c78fa restored): the pull request opened as a draft, its first validate run green; one commit changes `feeds.trivy-db` in the policy file alone, its validate run red at the workflow policy lint with one annotation per workflow naming `TRIVY_DB_REPOSITORY`; the next commit restores it and changes `verification.rekor` without re-rendering, its run red at the drift check naming `policies/verify-catalogue-images.yaml`; the next commit restores that, its run green. Each run is read through the check run's annotations
- [x] **1.16 The record** (FR-10): ledger row 7.13 to `exercised`, induced by `pull request`, saying which halves have no live run yet; row 7.10 gains its environment half; the LOG entry `## <date>: the declared addresses, a changed feed and a changed log refused by name (task 21.3)`; `tasks.md` 21.3 ticked in the house shape
- [x] **1.17 The pull request** (#500, merged 2026-12-09 as 00ca296): title `feat: the log and feed addresses taken from the policy file (Req 7.13, 7.10; task 21.3)`, a TL;DR, the open pull requests that touch a workflow's `env:` block or the policy file listed in the body; ready for review once 1.15's last run is green; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-08, on d915838 after the merge of main) The five suites green (`lint-policy-schema`, `render-verification`, `reattest`, `epss-lookup`, `lint-workflow-policy`), and every other suite
- [x] `scripts/render-verification.sh --check .` green and no file under `policies/` in the diff; no cosign call line in the diff; `release-policy.sh`, `triage-policy.sh` and `definition-lib.sh` unchanged (FR-12)
- [x] `TRIVY_DB_REPOSITORY` in both workflows as on main; `yamllint` over the policy file, the schema and both workflows; `scripts/lint-conventions.sh`; `scripts/lint-live-evidence.sh .`; `scripts/lint-log-anchors.sh all .`; the link check; the repository's lints as validate runs them, green
- [x] (2026-12-09, run 48305407310 on 90ffe21, the head after the second merge of main) The pull request's validate run green on its last commit

### After the merge

- [ ] (2026-12-09: no rescan has run on main since the merge at 13:22 UTC; the one before it started on 2026-12-08 at 18:42 UTC. Read when it is there, and noted in ledger row 7.13) The first scheduled rescan on main is read: its enrich step and its re-attestation green, which is the first live run of the two run-time reads. Noted in the ledger row with the next small step's phase 0 pull request. If the owner dispatches a rescan right after the merge, that run is read instead

## Final verification

- [x] FR-1 to FR-12 each have their evidence in a suite, the ledger, the LOG entry or this plan
- [x] (#498 as 57a032d, #500 as 00ca296; the drills were commits of #500's own branch) Two pull requests merged by squash; no drill branch left open
- [x] (2026-12-09, in the phase 0 pull request of track policy-registry_20261209) The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made in the next small step's phase 0 pull request, task 21.4's by the order of RFC 0003 unless the owner picks another

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-08 | 1.1, 1.5, 1.7, 1.9, 1.12 | Five cases hold more than their plan line names: a guard that another `https://` log passes (1.1); the refusal with `REATTEST_REKOR` set (1.5); eight shapes of a policy file without the EPSS address, an earlier output file and a day with nothing to ask (1.7); which value is the workflow's and which the declared one, and one annotation per fault (1.9); the misspelling of each of the four feeds (1.12) | Each closes a gap the test agent or the review found: a schema naming the public log as the only value, a fallback to the variable, a refusal that waits for the first day with a finding, a message with the two values swapped, and no assertion that `trivy-db` and `grype-db` are required | Kept: each was seen failing against a stand-in with the gap, in a scratch copy |
| 2026-12-08 | 1.8 | The case adds a workflow of its own, `example.yml`, where the plan's wording suggests a fault under a workflow of this repository | From slice 1.10 on `build.yml` and `rescan.yml` declare an `env`, and a second `env` line under one of them is a key written twice, of which the parser keeps the last without a word | Kept: the case holds whatever the seven declarations carry |
| 2026-12-08 | 1.3, 1.5, 1.7 | A value that is there and is no address (a number, a list, blanks) is not refused by the three readers | FR-5 names the missing key and the empty value; the schema holds the form on every pull request (`verification.rekor` and the four feeds each have their pattern) | Left to the schema, and named in the pull request's description |
| 2026-12-08 | 1.11 | The `run:` text is searched for the name followed by `=`, not parsed | A shell parser is no thin glue. The search refuses a comment or a printed line of that shape, and does not find `read NAME`, `NAME+=` or the environment file's `NAME<<EOF` form | The lint's header states both limits; put to the owner in the pull request's description |
| 2026-12-08 | 1.15 | The second drill wrote `https://rekor.drill.example`, not the `https://rekor.example.org` of the rehearsal | Case 11 of the schema suite writes that address into its copy of the policy file; with it already there the case's edit changes nothing and the case fails | Seen in the local rehearsal before the drill was pushed; the drill took another address |
| 2026-12-08 | 1.14 | `docs/CONVENTIONS.md` is unchanged, and the enrich step's comment in `rescan.yml` is changed | No rule of the conventions names the workflow policy lint. The enrich comment lists what exit code 2 of `epss-lookup.sh` means, which gained the missing address | None needed |
| 2026-12-08, 2026-12-09 | 1.17 | Main moved twice while the pull request was open, by #499 and by #396; each time main was merged into the branch (d915838, 90ffe21) and the checks ran again | GitHub requires the branch level with main before it merges, and a rebase would have rewritten the commits that hold each case failing | The second merge was not run through the local suites: it brought one chart values file of cert-manager, and the pull request's own run on 90ffe21 covers it |

---
