# Implementation plan: The registry's host taken from the policy file, each definition held to its namespace

**Track ID:** policy-registry_20261209
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-09
**Status:** [ ] phase 0 in review (this pull request)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (7.14 and 7.15 added, their ledger rows awaiting, task 21.4's entry) and the track; the owner confirms by merging, and answers the three open questions of the spec by review or leaves them as drafted. Phase 1 is one pull request built by TDD: the namespace's form, then the reader, then the definition lint and its two callers, then the workflow policy lint's rule with the three workflow places, the documents, the live exercise on the pull request itself and its record. The track's closing ticks ride with the next small step's phase 0 pull request, as this pull request carries those of track policy-addresses_20261208.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing case in the suite the slice names, runs it and reports the failure reason, and then a GREEN agent, which makes that case pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites and the lints against this repository itself, and commits, signed: two commits per slice, the failing case and then the change that passes it, so each case is on record failing.

Every GREEN commit leaves this repository's own checks green. That fixes the order: the reader exists before a workflow calls it, and a workflow stops carrying the host as text in the commit that begins to refuse it.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `policy-registry` from main 00ca296.

### Tasks

- [x] **0.1 The amendment** (Req 7.14, 7.15): requirements.md gains 7.14 and 7.15 and their amendment paragraph; design.md's policy-file paragraph names the reader, the definition lint, the three workflow places and what was rejected, and its error-handling table gains two rows; tasks.md's entry 21.4 with its coverage; the ledger gains rows 7.14 and 7.15, unexercised, awaiting phase 1's pull request
- [x] **0.2 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.3 The closing ticks of track policy-addresses_20261208**: its plan, its spec's boxes, its metadata, the registry and the index, after #500 merged on 2026-12-09 as 00ca296
- [ ] **0.4 The pull request**: title `conductor: track policy-registry_20261209, the registry's host taken from the policy file, each definition held to its namespace (Req 7.14, 7.15; task 21.4)`, a TL;DR, the three open questions each with its options, costs and a recommendation; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-09) The eleven FR statements and criteria 7.14 and 7.15 pass the EARS validator in its acceptance-criteria shape; `scripts/lint-live-evidence.sh .` green after the requirements change; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the form, the reader, the two lints, the live exercise (one pull request)

Dependency: phase 0 merged, and the owner's answers to the open questions, or none, which means as drafted. Worktree from the new main.

### Tasks (slices 1.1 to 1.11: RED agent, GREEN agent, orchestrator commits)

Each slice adds one case to one suite. The assertions of one slice are one refusal shape.

- [ ] **1.1 RED and GREEN: the namespace's form** (FR-1): RED in `scripts/lint-policy-schema_test.sh`: a copy whose `verification.registry` carries a scheme, one with a closing slash and one with white space each fail naming the key; a copy with a port and two path segments passes. It fails because the schema admits any text. GREEN: one pattern in the schema with its comment
- [ ] **1.2 RED and GREEN: the reader prints the namespace and its host** (FR-2): RED in a new `scripts/registry-policy_test.sh`: a sandbox whose policy file declares `registry.example:5000/acme/dhc` prints that for `namespace` and `registry.example:5000` for `host`. GREEN: `scripts/registry-policy.sh <root> <namespace|host>`
- [ ] **1.3 RED and GREEN: the reader refuses a file without the key** (FR-3): no key, an empty value, no `verification` section and no policy file each give exit 2 naming `verification.registry` and Req 7.15, nothing on standard output; an unknown query is a usage error
- [ ] **1.4 RED and GREEN: a definition outside the namespace fails by name** (FR-4): RED in a new `scripts/lint-definition-registry_test.sh`: a sandbox with three definitions, one of them outside, gives exit 1 and one annotation with its file, its image, the namespace and Req 7.14; with all three inside, exit 0. GREEN: `scripts/lint-definition-registry.sh [root]`, the namespace through the reader, each image through `published_repository` of `definition-lib.sh`
- [ ] **1.5 RED and GREEN: could not judge, and a definition without its line** (FR-4): no definition under the root, and the reader's refusal passed on, each give exit 2 with its own message; a definition without an `image:` line gives exit 1 naming it
- [ ] **1.6 RED and GREEN: one definition by name** (FR-4, FR-5): `lint-definition-registry.sh <root> <name>` judges that definition alone: a fault in another one is not reported, a name without a file gives exit 2
- [ ] **1.7 RED and GREEN: validation and the build call the script** (FR-5): the check that holds every suite wired into validation, if one exists, is the failing test for the two new suites; if none does, the orchestrator states that in the deviations log. GREEN: the step in `validate.yml` beside the policy schema's and the two suites; in `build.yml`'s step `meta` the reader in place of the `yq` read and the script in place of the `case`. The canary build of the pull request is this slice's live run
- [ ] **1.8 RED and GREEN: a login whose host is text fails by name** (FR-8, FR-6): RED in `scripts/lint-workflow-policy_test.sh`: a workflow whose login step carries the declared host as its `registry:` input fails naming the workflow, the job, the step and Req 7.15; with a namespace that has a port, the host looked for carries the port. The GREEN commit also changes this repository's own two logins, because from this change on the lint refuses them: `build.yml` gets the step that reads the host, `rescan.yml` reads it in `switches`, each as an assignment on its own line, and both logins take the step output
- [ ] **1.9 RED and GREEN: the host bare in a `run:` text** (FR-8, FR-7): RED: a step whose `run:` text names the host outside an image reference fails naming the step. The GREEN commit changes `e2e.yml`'s credentials step to the reader and rewords the one shell comment in `build.yml`
- [ ] **1.10 RED and GREEN: the host as an `env:` value** (FR-8): at the workflow's, a job's and a step's level
- [ ] **1.11 RED and GREEN: the four guards in one case** (FR-8): the host inside an image reference, another host, an expression and a longer name that contains the host each pass, in `with:`, in `env:` and in a `run:` text. If the guards already pass after 1.10, the case is added green and the deviations log says which stand-in showed it can fail
- [ ] **1.12 The documents** (FR-10): the key's comment in the policy file; the manual's script rows, the forking passage and the troubleshooting rows; `docs/lanes.md`; the conventions rule that names the check, if one does; each workflow's comment at the step that reads the host
- [ ] **1.13 The live exercise** (FR-9): the pull request opened as a draft, its first validate run and its canary build green; one commit moves one definition's `image:` outside the namespace, its validate run red at the definition lint naming that definition; the next commit restores it and writes one login's host back as text, its run red at the workflow policy lint naming the step; the next commit restores that, its run green. Each drill rehearsed locally first; each run read through the check run's annotations
- [ ] **1.14 The record** (FR-9): ledger rows 7.14 and 7.15 to `exercised`, induced by `pull request`, row 7.15 saying that the two logins have no live run yet; the LOG entry; `tasks.md` 21.4 ticked in the house shape
- [ ] **1.15 The pull request**: title `feat: the registry's host taken from the policy file, each definition held to its namespace (Req 7.14, 7.15; task 21.4)`, a TL;DR, the open pull requests that touch a workflow listed in the body; ready for review once 1.13's last run is green; the owner merges (checkpoint)

### Verification (orchestrator)

- [ ] The four suites green (`lint-policy-schema`, `registry-policy`, `lint-definition-registry`, `lint-workflow-policy`), and every other suite
- [ ] `scripts/render-verification.sh --check .` green and no file under `policies/` in the diff; no definition's `image:` line and no login's credentials in the diff; `check-visibility.sh`, `render-verification.sh`, `release-policy.sh`, `triage-policy.sh` and `definition-lib.sh` unchanged (FR-11)
- [ ] `yamllint` over the schema and the three workflows; `scripts/lint-workflow-policy.sh .`, `scripts/lint-rescan-reads.sh`, `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .`; the link check; green
- [ ] The pull request's validate run green on its last commit, and its mergeable state read after the checks

### After the merge

- [ ] The first build on main and the first rescan are read: each login green with the host from the policy file, which is the first live run of both. Noted in ledger row 7.15 with the next small step's phase 0 pull request. If the owner dispatches either right after the merge, that run is read instead

## Final verification

- [ ] FR-1 to FR-11 each have their evidence in a suite, the ledger, the LOG entry or this plan
- [ ] Two pull requests merged by squash; no drill branch left open
- [ ] The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made in the next small step's phase 0 pull request, task 21.5's by the order of RFC 0003 unless the owner picks another

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |

---
