# Implementation plan: Each definition held to the declared registry namespace

**Track ID:** policy-registry_20261209
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-09
**Status:** [x] complete (phase 0 as #505, merged 2026-12-09 as 183a90f; phase 1 as #507, merged 2026-12-10 as c8c1290)

## Overview

Two phases, two pull requests. Phase 0 is this pull request: the spec amendment (7.15 added, its ledger row awaiting, task 21.4's entry) and the track; the owner confirms by merging, and answers the open questions of the spec by review or leaves them as drafted. Phase 1 is one pull request built by TDD: the namespace's form, then the definition lint, then its two callers, the documents with the register row, the live exercise on the pull request itself and its record. The track's closing ticks ride with the next small step's phase 0 pull request, as this pull request carries those of track policy-addresses_20261208.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing case in the suite the slice names, runs it and reports the failure reason, and then a GREEN agent, which makes that case pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites and the lints against this repository itself, and commits, signed: two commits per slice, the failing case and then the change that passes it, so each case is on record failing.

Every GREEN commit leaves this repository's own checks green.

## Phase 0: the spec amendment and the track (this pull request)

Worktree `policy-registry` from main 00ca296.

### Tasks

- [x] **0.1 The amendment** (Req 7.15): requirements.md gains 7.15 and its amendment paragraph; design.md's policy-file paragraph names the definition lint, its two callers, the host left as text and what was rejected, and its error-handling table gains one row; tasks.md's entry 21.4 with its coverage; the ledger gains row 7.15, unexercised, awaiting phase 1's pull request
- [x] **0.2 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`. `tasks/todo.md` is left alone: another session keeps the program state there
- [x] **0.3 The closing ticks of track policy-addresses_20261208**: its plan, its spec's boxes, its metadata, the registry and the index, after #500 merged on 2026-12-09 as 00ca296
- [x] **0.5 The owner's answer to open question 1** (2026-12-09: C): the host stays text at the three workflow places. The first draft's second criterion (for the host), its reader and the workflow policy lint's rule leave the spec, the plan, the amendment and the ledger before the merge; one register row takes their place in phase 1
- [x] **0.4 The pull request** (#505, merged 2026-12-09 as 183a90f): title `conductor: track policy-registry_20261209, each definition held to the declared registry namespace (Req 7.15; task 21.4)`, a TL;DR, the open questions each with its options, costs and a recommendation; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-09, again after the owner's answer) The seven FR statements and criterion 7.15 pass the EARS validator in its acceptance-criteria shape; `scripts/lint-live-evidence.sh .` green after the requirements change; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number

## Phase 1: the form, the lint, its callers, the live exercise (one pull request)

Dependency: phase 0 merged, and the owner's answers to open questions 2 and 3, or none, which means as drafted. The owner merged #505 and named no other answer, so both stand as drafted. Worktree `policy-registry-check` from the new main (183a90f).

### Tasks (slices 1.1 to 1.5: RED agent, GREEN agent, orchestrator commits)

Each slice adds one case to one suite. The assertions of one slice are one refusal shape.

- [x] **1.1 RED and GREEN: the namespace's form** (red ebb8f31, green c33d8db) (FR-1): RED in `scripts/lint-policy-schema_test.sh`: a copy whose `verification.registry` carries a scheme, one with a closing slash and one with white space each fail naming the key; a copy with a port and two path segments passes. It fails because the schema admits any text. GREEN: one pattern in the schema with its comment
- [x] **1.2 RED and GREEN: a definition outside the namespace fails by name** (red 299d9a1, green f511fff) (FR-2): RED in a new `scripts/lint-definition-registry_test.sh`: a sandbox with three definitions, one of them outside, gives exit 1 and one annotation with its file, its image, the namespace and Req 7.15; with all three inside, exit 0; an image that is the namespace and a slash alone gives exit 1. GREEN: `scripts/lint-definition-registry.sh [root]`, each image through `published_repository` of `definition-lib.sh`
- [x] **1.2b RED and GREEN: no empty segment in the name** (red 4226f08, green 33b7fa5) (FR-2): `ghcr.io/acme/dhc//`, `ghcr.io/acme/dhc//beta` and `ghcr.io/acme/dhc/beta/` each fail naming the definition; a nested name, `ghcr.io/acme/dhc/team/beta`, passes
- [x] **1.3 RED and GREEN: a definition without its line, and could not judge** (red d72a0d5, green f035c8f) (FR-3): a definition without an `image:` line gives exit 1 naming it; no `verification.registry`, an empty one, no policy file and no definition under the root each give exit 2 with its own message, the first naming the key
- [x] **1.3b RED and GREEN: a key with no value and a policy file that does not parse** (red 5baf414, green b1c8488) (FR-3): `registry:` with no value and a policy file that is not YAML each give exit 2 with its own refusal, not exit 1
- [x] **1.3c RED and GREEN: a policy file or a `verification` that is no map** (red 1539947, green d9fc4ea) (FR-3): each gives exit 2 with its own refusal, not a Python trace with exit 1
- [x] **1.3d RED and GREEN: a `verification.registry` that is no text** (red a6e7299, green 506833e) (FR-3): a list, a map or a number gives exit 2 with its own refusal
- [x] **1.4 RED and GREEN: one definition by name** (red 8ec1ea7, green a736405) (FR-2, FR-4): `lint-definition-registry.sh <root> <name>` judges that definition alone: a fault in another one is not reported, a name without a file gives exit 2
- [x] **1.5 RED and GREEN: validation and the build call the script** (the failing test: validate's wiring step, see the deviations log; green dd13467) (FR-4): the check that holds every suite wired into validation, if one exists, is the failing test for the new suite; if none does, the deviations log says so. GREEN: the step in `validate.yml` beside the policy schema's and the suite; in `build.yml`'s step `meta` a call of the script in place of the `case`. The canary build of the pull request is this slice's live run
- [x] **1.6 The documents and the register row** (this commit; register row M34) (FR-6): the key's comment in the policy file; the manual's script row, its forking passage and one troubleshooting row; `docs/lanes.md`; the register row for a move to another registry, with the next free id
- [x] **1.7 The live exercise** (green 848a2b1, drill 1a99634, restore 4efb8c1; the runs in LOG 2026-12-10) (FR-5): the pull request opened as a draft, its first validate run and its canary build green; one commit moves one definition's `image:` outside the namespace, its validate run red at the definition lint and that definition's build job red at `meta`, each naming it; the next commit restores it, its runs green. Rehearsed locally first; each run read through the check run's annotations
- [x] **1.8 The record** (this commit; ledger row 7.13 also notes the first rescan after #500) (FR-5): ledger row 7.15 to `exercised`, induced by `pull request`; the LOG entry; `tasks.md` 21.4 ticked in the house shape
- [x] **1.9 The pull request** (#507, merged 2026-12-10 as c8c1290): title `feat: each definition held to the declared registry namespace (Req 7.15; task 21.4)`, a TL;DR, the open pull requests that touch a definition listed in the body; ready for review once 1.7's last run is green; the owner merges (checkpoint)

### Verification (orchestrator)

- [x] (2026-12-10, on the record commit) The two suites green (`lint-policy-schema`, 78 assertions; `lint-definition-registry`, 25), and every other suite
- [x] (2026-12-10) `scripts/render-verification.sh --check .` green and no file under `policies/` in the diff; no definition's `image:` line in the diff; `rescan.yml` and `e2e.yml` not in the diff, and in `build.yml` the step `meta` alone; `check-visibility.sh`, `render-verification.sh`, `release-policy.sh`, `triage-policy.sh` and `definition-lib.sh` unchanged (FR-7)
- [x] (2026-12-10) `yamllint` over the schema and the two workflows; `scripts/lint-workflow-policy.sh .`, `scripts/lint-conventions.sh`, `scripts/lint-register-dates.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .`; the link check; green
- [x] (2026-12-10, run 48551029765 on 9294cb8; mergeable, held only for the owner's review, main not moved) The pull request's validate run green on its last commit, and its mergeable state read after the checks

### After the merge

- [x] (2026-12-11: the scheduled build 48638409230 on 45ad1c5, started 2026-12-10 at 20:18 UTC, built all seven definitions, each job green at its step `meta`; the push build 48554350125 on c8c1290 had built none) (2026-12-10: the push build 48554350125 on c8c1290 built no definition, since none changed; the daily rebuild of 2026-12-11 at 04:47 UTC is the first) The first build on main that builds a definition is read: its step `meta`, which calls the script, green for each definition it builds. Noted in ledger row 7.15 with the next pull request that touches the ledger

## Final verification

- [x] (2026-12-10, each box of the spec names its own) FR-1 to FR-7 each have their evidence in a suite, the ledger, the LOG entry or this plan
- [x] (#505 as 183a90f, #507 as c8c1290; the drills were commits of #507's own branch) Two pull requests merged by squash; no drill branch left open
- [x] (2026-12-10, in the phase 0 pull request of track policy-runs-on_20261210) The closing ticks (this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`) made in the next small step's phase 0 pull request, task 21.5's by the order of RFC 0003 unless the owner picks another

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-09 | 0.1 | The first draft of this track also read the registry's host from the policy file at three workflow places (a second criterion, a reader script, a rule of the workflow policy lint) | The owner decided on 2026-12-09 to leave those places as text: the host differs only for a fork that leaves GitHub's registry, and there the logins send GitHub's own token and are refused anyway | Removed before the merge; that criterion was never on main, so no number is retired. One register row in phase 1 |
| 2026-12-09 | 0.1 | The criterion is 7.15, where the first commits of this pull request called it 7.14 | Main moved while the pull request was open: #506 (track kyverno-policy-kinds_20261209) added a criterion of its own under 7.14. Main was merged into the branch, six files with both sides kept | Renumbered in every file of this pull request, its title and its description |
| 2026-12-09 | 1.2b | One slice added between 1.2 and 1.3: the name behind the namespace is one or more segments, none empty | Probed after slice 1.2: `ghcr.io/acme/dhc//`, `ghcr.io/acme/dhc//beta` and `ghcr.io/acme/dhc/beta/` passed the script, whose test asked for anything not empty behind the slash. None of them is a repository name | Closed by its own RED and GREEN commits, the rule against an empty segment that the schema gives the namespace's own path since slice 1.1; a nested name stays inside. A blank inside a segment is not this lint's to judge: it is a malformed reference, not one outside the namespace, and the build refuses it |
| 2026-12-09 | 1.3b | One slice added after 1.3: `registry:` written with no value, and a policy file that does not parse | Probed by the agent of slice 1.3: the first is read as the text `None`, so every definition was named outside with exit 1; the second ended in a Python trace with exit 1. Exit 1 means definitions named, and the build calls this script on main where the schema lint does not run before it. Task 21.3 met the first in `reattest.sh` (its case 22) | Closed by its own RED and GREEN commits |
| 2026-12-09 | 1.3c | One slice added after 1.3b: a policy file that parses but is no map, and a `verification` section that is no map | Probed by the agent of slice 1.3b: a file holding `- a list` ended in `AttributeError` with exit 1, which the contract reserves for definitions named | Closed by its own RED and GREEN commits. A reader failure of another kind (PyYAML missing, a file that cannot be opened) keeps Python's own status and message, so no refusal names a cause it did not see |
| 2026-12-09 | 1.3d | One slice added after 1.3c: a `verification.registry` whose value is a list, a map or a number | Named by the agent of slice 1.3c: such a value is printed as text (`['a']`, `5`) and every definition is named outside it with exit 1 | Closed by its own RED and GREEN commits; with it every value of the key that is no namespace ends in exit 2 |
| 2026-12-09 | 1.4 | Two shapes of the name argument left as they are: an empty name judges every definition as no name does, and a name is not checked to be one path segment | The one caller is build.yml's step `meta`, whose name is `matrix.name`, a directory under `image/` that the job "affected definitions" listed: never empty, never a path. An empty name reports more, not less | None needed; the header states what the argument reads. Put to the owner in #507's description with both options; the owner chose A on 2026-12-10: left as it is |
| 2026-12-09 | 1.5 | No RED agent: the failing test of this slice is validate's step "every script has a test suite, and every suite runs here", which has refused the new suite since slice 1.2 | Run locally on a736405: `::error file=.github/workflows/validate.yml::scripts/lint-definition-registry_test.sh exists but no live step runs it`, exit 1. The step is validate's own rule for every suite (the precedent: slice 1.13 of task 21.3, where the workflow lint was the test) | The GREEN commit wires the suite and the lint; the canary build of the pull request runs the build's call |

---
