# Implementation plan: Each job's runner declared in the policy file and held to it

**Track ID:** policy-runs-on_20261210
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-10
**Status:** [x] complete (phase 0 as #510, merged 2026-12-10 as 45ad1c5; phase 1 as #513, merged 2026-12-10 as 05e9a82)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (7.7 and 7.10 amended, ledger row 7.10's runner half awaiting, task 21.5's entry) and the track; the owner confirms by merging; the open question of the spec was answered on this pull request on 2026-12-10: B, as drafted. Phase 1 is one pull request built by TDD: the runner's form in the schema, then the lint's rules one by one, the policy file's declarations, the documents, the live exercise on the pull request itself and its record. This pull request also carries the closing ticks of track policy-registry_20261209, as that track's phase 0 carried those of track policy-addresses_20261208.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing case in the suite the slice names, runs it and reports the failure reason, and then a GREEN agent, which makes that case pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites and the lints against this repository itself, and commits, signed: two commits per slice, the failing case and then the change that passes it, so each case is on record failing.

Every GREEN commit leaves this repository's own checks green. The slices below follow option B of the open question, the owner's answer of 2026-12-10: one default for every job and its exceptions.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `policy-runs-on` from main c8c1290.

### Tasks

- [x] **0.1 The amendment** (Req 7.7, 7.10): requirements.md's 7.7 names every job's runner among the declared values and 7.10 a job's runner among the values held equal, with the amendment paragraph; design.md's policy-file paragraph names the runner and what was rejected, and its error-handling row gains the runner; tasks.md's entry 21.5 with its coverage, and the group's note corrected (21.5 amends 7.10 and brings no criterion of its own); ledger row 7.10 names its runner half, awaiting phase 1's pull request
- [x] **0.2 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.3 The closing ticks of track policy-registry_20261209**: its plan, its metadata, the registry and the index, after #507 merged on 2026-12-10 as c8c1290; the owner's answer A of that day on the name argument recorded in its deviations log and its LOG entry
- [x] **0.4 The pull request**: title `conductor: track policy-runs-on_20261210, each job's runner declared in the policy file and held to it (Req 7.10, 7.7; task 21.5)`, a TL;DR, the open question with its options, costs and a recommendation, answered B by the owner on 2026-12-10; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-10) The seven FR statements and the two amended criteria pass the EARS validator in their acceptance-criteria shape; `scripts/lint-live-evidence.sh .` green after the requirements change; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the form, the lint's rules, the declarations, the live exercise (one pull request)

Dependency: phase 0 merged; the open question is answered (B, 2026-12-10). Worktree from the new main.

### Tasks (slices 1.1 to 1.7: RED agent, GREEN agent, orchestrator commits)

Each slice adds one case to one suite. The assertions of one slice are one refusal shape.

- [x] **1.1 RED and GREEN: the runner's form** (FR-1): RED in `scripts/lint-policy-schema_test.sh`: a copy without `runner` fails naming it; a copy whose `runner` is a number, an empty list or an empty text fails naming it; a label, a list of labels and a group with labels each pass, at `runner` and at a job's `runs-on`; a job entry with `runs-on` alone passes. GREEN: the key and the forms in the schema, its comment, and `runner: ubuntu-latest` in the policy file
- [x] **1.2 RED and GREEN: a job's entry without permissions** (FR-4): RED in `scripts/lint-workflow-policy_test.sh`: a declared job whose entry holds a runner alone passes without a permissions block; the same job carrying a block fails naming it; a job whose entry names permissions keeps today's two refusals. First, because the policy file's entry for e2e's job in 1.3 holds a runner alone
- [x] **1.3 RED and GREEN: a job with its own declared runner is held to it** (FR-2): a sandbox whose job carries another runner than its entry's `runs-on` fails naming the workflow, the job and both runners; equal passes. GREEN: the rule, and e2e's entry `runs-on: ubuntu-24.04` with its reason in the policy file
- [x] **1.4 RED and GREEN: a job without its own entry is held to the default** (FR-2): a job whose runner differs from `runner` fails naming both; a job equal to it passes; a job with an entry is not held to the default
- [x] **1.5 RED and GREEN: a declared runner for a job that is not there** (FR-3): an entry for a job the workflow does not carry fails naming the workflow and the job
- [x] **1.6 RED and GREEN: no default declared** (FR-3): a policy file without `runner` fails once naming the key, not once per job
- [x] **1.7 RED and GREEN: a job with no runner of its own** (FR-2): a job that calls a reusable workflow passes; a job with neither `runs-on` nor `uses:` fails naming it
- [x] **1.8 The documents** (FR-6): the key's comment in the policy file; the manual's script row, its forking passage and one troubleshooting row; `docs/lanes.md`'s row "Workflow values"
- [x] **1.9 The live exercise** (FR-5): the pull request opened as a draft, its first validate run green; one commit changes `runner` in the policy file alone, its validate run red at the workflow policy lint alone, naming each job that differs; the next commit restores it, its run green. Rehearsed locally first; each run read through the check run's annotations
- [x] **1.10 The record** (FR-5): ledger row 7.10's runner half with the runs; the LOG entry; `tasks.md` 21.5 ticked in the house shape
- [x] **1.11 The pull request**: title `feat: each job's runner declared in the policy file and held to it (Req 7.10, 7.7; task 21.5)`, a TL;DR, the open pull requests that touch a workflow's `runs-on` listed in the body; ready for review once 1.9's last run is green, its mergeable state read after the checks; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-10) The two suites green (`lint-policy-schema`, 90 assertions; `lint-workflow-policy`, 50), and every other suite
- [x] (2026-12-10) No workflow file in the diff (FR-7); `scripts/lint-workflow-policy.sh .` green on this repository with the declarations
- [x] (2026-12-10) `yamllint .`; `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .`; the link check; green
- [x] (2026-12-10) The pull request's validate run green on its last commit (run 48649213482 on b289bba), and its mergeable state read after the checks (mergeable, blocked on review only, base 45ad1c5); main's validate green on the merge, run 48667224883 on 05e9a82, after #511 and #512 had merged before it

## Final verification

- [x] FR-1 to FR-7 each have their evidence in a suite, the ledger, the LOG entry or this plan
- [x] Two pull requests merged by squash; no drill branch left open (the drill was two commits of #513's own branch)
- [x] The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made in the next small step's phase 0 pull request, task 21.6's by the order of RFC 0003 unless the owner picks another

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-10 | 1.1b | One slice added after 1.1: a group's `labels` written as one bare label passes | GitHub's own documentation of the group form writes `labels: ubuntu-20.04-16core`, one label; the schema of slice 1.1 held `labels` to a list and refused it, a schema stricter than GitHub | Its own RED and GREEN commits: `labels` is one label or a list |
| 2026-12-10 | 1.1 | Case 9 of the schema suite changed: a misspelled `permisions` in a job's entry is one violation, not two | Since FR-1 a job's entry may leave `permissions` out, so nothing is missing when the field is misspelled; yamale names the field the shape does not name | Changed in slice 1.1's RED commit, before the GREEN; the case's header sentence says so |
| 2026-12-10 | 1.2b | One slice added after 1.2: `permissions: {}` on a job whose entry names no permissions fails | Found by the GREEN of 1.2: the lint read the empty block and the missing declaration as equal and passed. GitHub reads `{}` as no permissions where the job would otherwise inherit its workflow's, so it is a block the declaration does not name (FR-4) | Its own RED and GREEN commits |
| 2026-12-10 | 1.5 | An entry that declares neither `runs-on` nor `permissions` fails naming the job | Since slice 1.1 the schema admits `{}` as a job's entry; yamale cannot ask for at least one of two keys. Such an entry declares nothing and reads as if it held the job to something | Added to slice 1.5's RED, in the same walk over the declared entries. A job that carries a block and has an empty entry prints two lines, one for each fault: deleting the empty entry fixes only the second |
| 2026-12-10 | 1.7 | A runner declared for a job that calls a reusable workflow fails naming the job | Such a job has no runner of its own, so the lint passed over it and never compared the entry: a declared runner holding the job to nothing | Added to slice 1.7's RED |
