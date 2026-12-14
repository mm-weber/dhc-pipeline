# Implementation plan: A record per product, its kind and its proof of origin, and each definition held to it

**Track ID:** product-record_20261211
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-11
**Status:** [x] complete (phase 0 as #515, merged 2026-12-11 as 7c83ab6; phase 1 as #516, merged 2026-12-11 as afbfec0)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (7.7 amended, 7.16 added, its ledger row awaiting, task 21.6's entry) and the track; the owner confirms by merging, and answers the open questions of the spec by review or leaves them as drafted. Phase 1 is one pull request built by TDD: the record's shape in the schema and the seven records, then one lint with its rules one by one, the wiring in validate, the documents, the live exercise on the pull request itself and its record. This pull request also carries the closing ticks of track policy-runs-on_20261210, as that track's phase 0 carried those of track policy-registry_20261209.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing case in the suite the slice names, runs it and reports the failure reason, and then a GREEN agent, which makes that case pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites and the lints against this repository itself, and commits, signed: two commits per slice, the failing case and then the change that passes it, so each case is on record failing.

Every GREEN commit leaves this repository's own checks green. The slices below follow the owner's answers of 2026-12-11 to the two open questions: the manual's archetype names, and a record for each active definition, commented out on deactivation.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `product-record` from main 05e9a82.

### Tasks

- [x] **0.1 The amendment** (Req 7.7, 7.16): requirements.md's 7.7 names each active definition's kind and proof of origin among the declared values, 7.16 added, with the amendment paragraph; design.md's policy-file paragraph names the record and what was not taken, and its error-handling row gains it; tasks.md's entry 21.6 with its coverage, and the group's note; ledger row 7.16 added, awaiting phase 1's pull request
- [x] **0.2 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.3 The closing ticks of track policy-runs-on_20261210**: its plan, its metadata, the registry and the index, after #513 merged on 2026-12-10 as 05e9a82
- [x] **0.4 The pull request**: title `conductor: track product-record_20261211, each product's kind and proof of origin declared and held (Req 7.16, 7.7; task 21.6)`, a TL;DR, the open questions with their options, costs and recommendations; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-11) The eight FR statements and the two criteria (7.7 amended, 7.16) pass the EARS validator in their acceptance-criteria shape; `scripts/lint-live-evidence.sh .` green after the requirements change; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the record, the lint, the wiring, the live exercise (one pull request)

Dependency: phase 0 merged, and the owner's answers to the open questions, or none, which means as drafted. Worktree from the new main.

### Tasks (slices 1.1 to 1.8: RED agent, GREEN agent, orchestrator commits)

Each slice adds one case to one suite. The assertions of one slice are one refusal shape.

- [x] **1.1 RED and GREEN: the record's form** (FR-1, FR-3): RED in `scripts/lint-policy-schema_test.sh`: a copy without `products` fails naming it; a record whose `kind` or `origin_proof` is a word the schema does not name fails naming that key; a record without either key fails naming it; a new record of the two known kinds passes. GREEN: the key and the entry's shape in the schema, its comment, and the seven records in the policy file
- [x] **1.2 RED and GREEN: the lint's skeleton and an active definition without its record** (FR-2): RED in a new `scripts/lint-products_test.sh`, on a sandbox of three definitions (one of each kind, one with each git proof): the sandbox as written passes with one all-green line; a record removed fails naming the definition. Three exits, as `lint-definition-registry.sh` has: 0 a verdict, 1 definitions named, 2 could not judge. GREEN: `scripts/lint-products.sh [root]`, reading the active set with `definition-lib.sh`'s reader
- [x] **1.3 RED and GREEN: a record for a definition outside the active set** (FR-2): fails naming it; a deactivated definition whose record is commented out passes, a comment being no record
- [x] **1.4 RED and GREEN: a kind or a proof the lint does not know** (FR-3): fails naming the definition and the word, the schema not consulted
- [x] **1.5 RED and GREEN: a source that does not fit its kind** (FR-4): a compile-from-source definition whose `url:` is a git source on another host than github.com fails naming it and the address; a tarball-repackage definition whose `url:` is not on dl.grafana.com fails the same way; a `home-url:` on any host is not a source and passes; every source of a definition is held, not the first
- [x] **1.6 RED and GREEN: a proof its kind does not admit** (FR-4): `signed-tag` on tarball-repackage, `cross-origin-checksum` on compile-from-source, each fails naming the definition and the proof
- [x] **1.7 RED and GREEN: the stated proof differs from the record** (FR-5): a definition whose `# authenticity:` comment states another class fails naming both; one that states none fails naming that
- [x] **1.8 RED and GREEN: what cannot be judged** (exit 2): no policy file, `products` that is no map, a record that is no map, a definition file that is not there or does not parse; one `::error` line naming the cause, never exit 0 or 1
- [x] **1.9 RED and GREEN: the wiring**: validate runs the lint in a step "every active definition held to its product record (Req 7.16)" and its suite with the other suites; RED is validate's own rule that every suite runs, as at task 21.4
- [x] **1.10 The documents** (FR-7): the key's comment in the policy file; CONVENTIONS' rule "Deactivating a definition" (`:430`) and the manual's "Deactivate a definition": the record is commented out with the line, with the date and the pull request, and on return made a record again and compared; the manual's script row, its "Add an image definition" step, the glossary's "Archetype", one troubleshooting row; CONVENTIONS where it says one manager per archetype; `docs/lanes.md`'s row
- [x] **1.11 The live exercise** (FR-6): the pull request opened as a draft, its first validate run green; one commit changes valkey's record to `kind: tarball-repackage` in the policy file alone, its validate run red at the new step alone, naming valkey; the next commit restores it, its run green. Rehearsed locally first; each run read through the check run's annotations
- [x] **1.12 The record** (FR-6): ledger row 7.16 with the runs; the LOG entry; `tasks.md` 21.6 ticked in the house shape
- [x] **1.13 The pull request**: title `feat: each product's kind and proof of origin declared and held (Req 7.16, 7.7; task 21.6)`, a TL;DR, the open pull requests that add a definition listed in the body; ready for review once 1.11's last run is green, its mergeable state read after the checks; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-11) The two suites green (`lint-policy-schema`, `lint-products`), and every other suite, in validate run 48702748739
- [x] (2026-12-11, read again over 7c83ab6..afbfec0 on 2026-12-14) No definition file, no `renovate.json5` change and no change to `active_set` or `proofs` in the diff (FR-8); `scripts/lint-products.sh .` green on this repository with the seven records
- [x] (2026-12-11) `yamllint .`; `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .`; the link check; green
- [x] (2026-12-11) The pull request's validate run green on its last commit (run 48702748739 on 5bc0b67), and its mergeable state read after the checks; main's validate green on the merge, run 48740617360 on afbfec0

## Final verification

- [x] FR-1 to FR-8 each have their evidence in a suite, the ledger, the LOG entry or this plan
- [x] Two pull requests merged by squash; no drill branch left open (the drill was two commits of #516's own branch)
- [x] The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made in the next track's phase 0 pull request, held-rows_20261211's

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-11 | 1.5b | One slice added after 1.5: a source whose `url:` line its kind's Renovate rule does not read fails, though its parsed value fits | Found by the GREEN of 1.5: Renovate's regex managers read the file's text, and the grafana rule (`renovate.json5:124`) takes no quote, where the parsed YAML drops one. A grafana address written in quotes was read by no rule and no update script, and the lint passed it: July's silence through a quote. FR-4 already requires it to fail | Its own RED and GREEN commits; each source is judged once, on its value and then on its line form; a git source in quotes passes, the source rule taking a quote |
| 2026-12-11 | 1.8 | An active set its reader refuses is refused in the lint's own line, one shape of exit 2 | Found by the RED of 1.8: `active_definitions` refuses in its own words, so exit 2 had two shapes | One more run in case 8 (`active_set: []`); the GREEN folds the reader's reason into the lint's line |
| 2026-12-11 | 1.8 | Everything is read before the first verdict | A fault printed for one definition and then exit 2 for an unreadable other would sit a verdict beside "nothing judged" | The GREEN of 1.8 reads the policy file, the active set, the records and every active definition's file before it judges any |
| 2026-12-11 | 1.8b | One slice added after 1.8: a definition that names no source address fails | Probed after 1.8: `files: []` is read whole and has no source, so "every source fits" held over nothing and the lint passed it, while its Renovate rule would read nothing | Its own RED and GREEN commits, exit 1, a fault of the definition. The GREEN's change of the loop also names a `url: ""`, an address no rule reads; no case of its own |
| 2026-12-11 | 1.10 | The spec's path of a source corrected to `contents.builds[].contents.files` | The RED of 1.2 read the real files: builds stand under `contents:` | spec.md FR-4's note corrected |
