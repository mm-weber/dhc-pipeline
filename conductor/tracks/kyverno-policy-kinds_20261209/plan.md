# Implementation plan: The published policies in the policy kinds Kyverno 1.20 runs

**Track ID:** kyverno-policy-kinds_20261209
**Spec:** [spec.md](./spec.md)
**Created:** 2026-12-09
**Status:** [x] complete: phase 0 #506 (531b4df), phase 1 #537 (ac3d0c6, ADR 0006 accepted with the owner's answers A, A, A), phase 2 #540 (fb73aec), phase 3 #541 (72c6e43), phase 4 #543 (3e60d26), phase 5 #551 (eb39df1), phase 6 #553 (aa78c24); the runs on main under 1.20 read on 2026-12-17

## Overview

Seven phases, seven pull requests. Phase 0 is this pull request: the track, the task group and the two readings; the owner confirms by merging, and answers the four open questions of the spec by review or leaves them as drafted. Phase 1 measures and builds nothing that ships. Phases 2 to 5 change one policy each, test first, on today's pin. Phase 6 moves the pin. Each phase starts at the owner's go and ends at the owner's merge.

No criterion of `requirements.md` is reworded by this track (spec, "The state on 2026-12-09"). One is added in phase 0, with the owner's answer to open question 1: 7.14, a carried policy file held to its recorded checksum, with its amendment note, one passage and one error-handling row of the design and its ledger row, awaiting phase 4. The other passages of the design and the other ledger rows change in the phase that changes their mechanism, and the one amendment note that becomes wrong is corrected in phase 4.

The orchestrator never implements (conductor/workflow.md, principle 3). For each slice it dispatches a RED agent, which writes exactly one failing case, runs it and reports the failure reason, and then a GREEN agent, which makes that case pass with the smallest change and runs the whole suite. The orchestrator reviews the diff, runs the suites and the lints against this repository itself, and commits, signed: two commits per slice. For a policy the failing case is a row of `policies/tests/kyverno-test.yaml` with its fixture, run by `kyverno test` under the pin; for the renderer it is a case of `scripts/render-verification_test.sh`.

Every GREEN commit leaves this repository's own gates green under the pinned 1.19.2. That fixes the order: the measurement before any policy, the three gate policies before the image policy, and the pin last, because 1.20 refuses a file of the old kind at load.

## Phase 0: the track (this pull request)

Worktree `kyverno-track` from main 00ca296.

### Tasks

- [x] **0.1 The readings**: two read-only readers over main 00ca296, one for code, tests and workflows, one for the documents; their outputs saved raw under [readings/](./readings/README.md) with checksums before the spec was written
- [x] **0.2 The first measurements** (spec, "The state on 2026-12-09"): 1.20.0's refusal in `kyverno test` and `kyverno apply`; the pin's results on the old kind; upstream's own test sets for the new kind under 1.18.2, 1.19.2 and 1.20.0 with `apiVersion: policies.kyverno.io/v1`; the report's shape; where the kinds are served
- [x] **0.3 The track**: this folder, `conductor/tracks.md`, `conductor/index.md`; `.specs/dhc-catalogue-mvp/tasks.md` gains task group 22 and its coverage; the open item of `tasks/todo.md` on the deprecated kind now points here
- [x] **0.4 The pull request** (#506): title `conductor: track kyverno-policy-kinds_20261209, the published policies in the kinds Kyverno 1.20 runs (Req 4.6, 2.23; task 22.1)`, a TL;DR, the four open questions each with its options, costs and a recommendation; the owner merges (checkpoint)
- [x] **0.5 Open question 1 answered** (the owner, 2026-12-09, on this pull request before its merge): Kyverno's published policies for the restricted standard, carried unedited at a pinned commit. Upstream's set read and measured on the fixtures first (spec, "The state on 2026-12-09"). Following the answer: spec FR-2 to FR-4, FR-7 and the new FR-17; phase 4 of this plan; task 22.5; criterion 7.14 with its amendment note, the design's passage and row, and ledger row 7.14, awaiting phase 4

### Verification (orchestrator)

- [x] (2026-12-09, on 4e559f1, and again after the answer to open question 1) The seventeen FR statements and criterion 7.14 pass the EARS validator in its acceptance-criteria shape; `scripts/lint-conventions.sh`, `scripts/lint-live-evidence.sh .`, `scripts/lint-log-anchors.sh all .` and `scripts/lint-register-dates.sh` green; the link check green over every tracked Markdown file; no em-dashes in the added lines; no closing keyword before an issue number; the readings' checksums verify

## Phase 1: the measurement, its note and ADR 0006 (one pull request, documents only)

Dependency: phase 0 merged, the owner's go, and the owner's answers to the open questions or none, which means as drafted. Task 22.2. Worktree from the new main.

The measurement's policies are scratch files. They are quoted in the note and are not the shipped ones: phases 2 to 5 write each policy test first.

### Tasks

- [x] **1.1 The three gate policies in the new kind, without network**: each written once in scratch; `kyverno test` and `kyverno apply` under 1.19.2 and under the newest 1.20 release over the eleven fixtures and over the four charts as `scripts/render-chart.sh` renders them; a table per policy of every input with its verdict in the old kind and in the new (FR-1). Done 2026-12-15, offline, under 1.19.2 and 1.20.0: [the note](../../../data/kyverno-policy-kinds-2026-12-15.md), section "Task 1.1"
- [x] **1.2 Deployments**: whether a new-kind policy that matches Pods reaches a Deployment's pod template from the command line, with which field of the policy, and what the command prints and returns when a policy matches nothing (FR-4; the readings' unsure items on autogen and on the exit status). Done 2026-12-15, offline: the note, section "Task 1.2" (reached with no field written; a file that does not parse is skipped with exit 0, hazard 1)
- [x] **1.3 The self-test's manifest in its new form**: the rows without rule names, the Deployment rows, what a row needs for a new-kind policy. Done 2026-12-15, offline: the note, section "Task 1.3" (56 of 56 under 1.18.2, 1.19.2 and 1.20.0)
- [x] **1.4 Old and new kinds in one call** under 1.19.2: the chart gate's call with one, two and three policies changed. Done 2026-12-15, offline: the note, section "Task 1.4"
- [x] **1.5 The restricted standard** (FR-7, open question 1 as answered): upstream's nineteen policies at one named commit, unedited; the eleven fixtures again (2026-12-09: the same verdict for each), the four charts as the gate renders them, and one pod per control that breaks that control alone; the built-in check and the carried set side by side under 1.19.2; every difference listed, the two known ones (a pod in its own user namespace, the host-probe control) with an example each; the set under 1.18.2, for the manual's statement; both shapes of the carried set, a folder and one file, through `kyverno apply` and `kyverno test`. Done 2026-12-15, offline: the note, section "Task 1.5"; the user-namespace difference and the set's shape put to the owner in [ADR 0006](../../../docs/decisions/0006-kyverno-policy-kinds.md), points (a) and (b)
- [x] **1.6 The image kind's mechanics, without network**: a local registry and a key in place of a keyless identity, as the measurement of 2026-12-05 did; a signature and attestations in cosign v2's layout; an attestation from any one of two attestors; a demand on fields of the payload; an empty OpenVEX document; the report's shape and the flags `scripts/verify-catalogue.sh` passes; with open question 4 as drafted, a v2 and a v3 signature under one policy. Done 2026-12-15, offline: the note, section "Task 1.6"; the v2 attestations it could not show offline are task 1.7's; the v2 and v3 finding put to the owner in ADR 0006, point (c)
- [x] **1.7 The image policy in Actions** (FR-8, FR-9, FR-12): on the branch `slsa-spike` of pull request #401, which never merges, or on a fresh branch of that shape if the owner has removed it; read-only on the packages; the new rendering applied to every tag-referenced digest of the day's enumeration and to the control; the `required` rendering applied to the pair of run 44749286832; each run's id recorded. The owner's go for this phase covers these runs. Done 2026-12-15: run 49596694605 on `slsa-spike` at 709c7b9, 35 digests admitted and the control refused under 1.19.2 and 1.20.0, the pair split as wanted; the note, section "Task 1.7"
- [x] **1.8 The note and the ADR**: `data/kyverno-policy-kinds-<date>.md` with every command, every table and what was not measured; `docs/decisions/0006-...` with the answers to open questions 1 to 4 and what the measurement showed for each; both readings' "Unsure" lists answered or named as open. Done 2026-12-15: [data/kyverno-policy-kinds-2026-12-15.md](../../../data/kyverno-policy-kinds-2026-12-15.md) and [ADR 0006](../../../docs/decisions/0006-kyverno-policy-kinds.md)
- [x] **1.9 The pull request** (#537, merged 2026-12-15 as ac3d0c6): title `docs: the four policies measured in Kyverno's current kinds, ADR 0006 (Req 4.6, 2.23, 2.28; task 22.2)`; the owner merges (checkpoint). If the measurement shows that a policy cannot change kind as specified, the pull request says so first and puts the choice to the owner; nothing after it starts

### Verification (orchestrator)

- [x] (2026-12-15, #537) Every table row in the note comes from a run whose command is in the note; the Actions runs are read through their check runs and their uploaded results
- [x] (2026-12-15, #537) The link check and `scripts/lint-conventions.sh` green; no file outside `data/`, `docs/decisions/` and this folder changed

## Phase 2: `require-image-digest` (one pull request)

Dependency: phase 1 merged, the owner's go. Task 22.3. FR-2 to FR-5, FR-14, FR-15.

### Tasks (RED agent, GREEN agent, orchestrator commits)

- [x] **2.1 RED and GREEN: Kyverno 1.20 beside the pin** (2026-12-15: a536d17, b0461e3; Renovate's test counts both pins, f768507) (re-planned 2026-12-15, the owner's option A): `scripts/install-tool.sh` gains the tool `kyverno-next`, Kyverno 1.20.0 with its sha256 checked, in its suite first; it stays until phase 6 moves the pin and folds it back
- [x] **2.2 RED and GREEN: the policy in the new kind** (2026-12-15: 90b7bba, d5ecb96; the verdict on all eleven resources): RED: `policies/tests/next/kyverno-test.yaml` (under `policies/tests/`, so FR-3 holds as written), this policy's rows in their new form over the same resources, run by `kyverno test` under 1.20.0, which refuses the old kind at load; GREEN: `policies/require-image-digest.yaml` as a `ValidatingPolicy` with the same anchored pattern over the three container lists, green under 1.20.0, and the self-test and the chart gate under the pin still green (both kinds in one call, task 1.4); validate runs the new manifest under `kyverno-next` in a step of its own
- [x] **2.3 The documents of this policy** (2026-12-15: fba8c68) (orchestrator; the lints are the test): the manual's passages on the digest rule, `docs/lanes.md`, the conventions' rule, the comments in `policies/tests/resources.yaml` that describe the old rule
- [x] **2.4 The live exercise** (2026-12-15: 09484f6, chart gate run 49663025511 red; 7f133d0 restored): one commit with a tag-only image in one chart, the chart gate red naming the policy, the next commit restores it; read through the check run
- [x] **2.5 The record**: ledger row 4.2's evidence, one LOG entry, `tasks.md` 22.3
- [x] **2.6 The pull request**; the owner merges (checkpoint) (#540, merged 2026-12-15 as fb73aec)

### Verification (orchestrator)

- [x] `kyverno test policies/tests/` and the chart gate's call over the four charts green under 1.19.2, run in a container without network; the same under the newest 1.20 release for this policy alone (2026-12-15: 19 of 19 and 11 of 11; four charts, every verdict as before)
- [x] FR-3: no file renamed, no job or step name changed; the repository's lints as validate runs them, green (#540's checks)

## Phase 3: `restrict-registries`, rendered (one pull request)

Dependency: phase 2 merged, the owner's go. Task 22.4. FR-2 to FR-4, FR-6, FR-10, FR-14, FR-15.

### Tasks

- [x] **3.1 RED and GREEN: the renderer writes the new kind** (2026-12-16: 44745ec, 735ce97): RED in `scripts/render-verification_test.sh`: the case that reads the rendered registry policy expects a `ValidatingPolicy` naming the sandbox's namespace. GREEN: the renderer's text for this file; `--check` green on this repository after a re-render
- [x] **3.2 RED and GREEN: the self-test's rows** (2026-12-16: b1bf8c5, 51f79f4; the old manifest's rows moved out, ba8c146): this policy's rows in their new form, and the committed rendering that satisfies them
- [x] **3.3 RED and GREEN: a Deployment that fails** (2026-12-16: b4b36a5, a guard proved by mutation) (FR-4): a new fixture with an image outside the namespace in a pod template
- [x] **3.4 RED and GREEN: ephemeral containers** (2026-12-16: 29c1589, 96314d5) (FR-6, open question 3): a fixture with a foreign image in that list. Dropped if the owner answers with today's two lists
- [x] **3.5 RED and GREEN: the drift case** (2026-12-16: 4c3e70a, first, a refactor green before and after) (FR-10): the suite's hand-edit case, whose edit rests on the old glob text, follows the new text
- [x] **3.6 The documents, the live exercise, the record** (2026-12-16: af6ae5e; drift check red on 2ab4aa9, chart gate red on f2b175a, each restored by the next commit): as 2.2 to 2.4, for this policy and for the rendering; ledger rows 4.2, 7.8 and 7.9; one live refusal by the chart gate and one by the drift check
- [x] **3.7 The pull request**; the owner merges (checkpoint) (#541, merged 2026-12-16 as 72c6e43)

### Verification (orchestrator)

- [x] As phase 2; `scripts/render-verification.sh --check .` green; `policies/verify-catalogue-images.yaml` and the recipe blocks unchanged byte for byte (#541's checks green; `git diff 3dfe4d2 72c6e43` leaves the verification policy and README.md as they were and changes no recipe line of the manual)

## Phase 4: the restricted standard as Kyverno's published policies, carried unedited (one pull request)

Dependency: phase 3 merged, the owner's go, and no difference from phase 1's table left unanswered. Task 22.5. FR-2 to FR-4, FR-7, FR-14, FR-15, FR-17.

### Tasks

- [x] **4.1 RED and GREEN, the check that holds a carried file to its checksum** (2026-12-16: fifteen cases, 0c2643c to the fix after 17a928e) (FR-17, Req 7.14), one slice per fault, in the check's own suite: a carried file with one byte changed fails naming it; a file in the folder without a checksum fails; a checksum without its file fails; a folder that matches passes. The script is thin glue; its messages cite Req 7.14
- [x] **4.2 RED and GREEN: the carried set takes the gate** (2026-12-16: b440d1c, 8b215bf): RED: the self-test's rows for today's five fixtures of this subject in their new form, naming upstream's policies; they fail because the set is not there. GREEN: the nineteen files copied unedited from the commit phase 1 named, their checksums and the record of their source; `chart.yml`'s call and the self-test's manifest name the set where they name `policies/require-nonroot.yaml`, and that file goes
- [x] **4.3 One failing fixture per carried policy** (2026-12-16: 6eaa05f) (FR-7): each row is expected to fail; because the set is already there, each is proven by a run with that policy's file left out of the call, in which the row does not fail, and the run is named in the pull request
- [x] **4.4 RED and GREEN: a Deployment that fails** (2026-12-16: 3802778) (FR-4), proven the same way
- [x] **4.5 The wiring** (2026-12-16: 5f4924f): the check as a step of validate with its suite, the conventions' new rule naming it, the workflow policy and step lints green; `NOTICE`; the register row for moving to a newer commit, with a review date
- [x] **4.6 The amendment note** (2026-12-16: 0647666): `requirements.md` gains a dated note beside the one of 2026-12-02: the standard is the carried set at its commit, no Kubernetes version is pinned; Req 4.6's wording stays. `scripts/lint-live-evidence.sh .` after the change
- [x] **4.7 The documents, the dated notes, the live exercises, the record** (2026-12-16: 0a589f0; checksum check red on 72ab910, chart gate red on 199455a, each restored by the next commit): the manual's passages, its commands and its troubleshooting row, `docs/lanes.md`, the conventions' rule on the policy gate and its three check lines, the design's security passage; a dated note at finding F16 in the review; the open item of `tasks/todo.md` on v1.37 closed; ledger rows 4.3, 4.6 and 7.14; one live refusal by the chart gate and one by the checksum check
- [x] **4.8 The pull request**; the owner merges (checkpoint) (#543, merged 2026-12-16 as 3e60d26)

### Verification (orchestrator)

- [x] As phase 2; every chart that passes the gate on main passes it here; each carried file equals upstream's at the named commit, compared once more from a fresh download; the table of differences from phase 1 is empty or each row carries the owner's answer (2026-12-16: 693 of 693 under 1.19.2 and 1.20.0; the four charts pass, 63, 21, 21, 21; a fresh fetch of 16957b00 equal file for file, `cmp` 19 of 19; the one difference, point (a), carries the owner's answer A)

## Phase 5: `verify-catalogue-images` and the daily proof (one pull request)

Dependency: phase 4 merged, the owner's go, and phase 1's Actions runs without a digest refused. Task 22.6. FR-2, FR-3, FR-8 to FR-12, FR-14 to FR-16.

### Tasks

- [x] **5.1 RED and GREEN: the renderer writes the image kind** (2026-12-16: 72354767 to ab3911e3) (FR-8): one slice per property the suite holds today: the registry, the issuer and the signature's identity; the SBOM from the releaser alone; the OpenVEX from either role; the log for every attestor; the whole expected text
- [x] **5.2 RED and GREEN: the provenance demand** (2026-12-16: eb1bdd57, 8547eceb) (FR-9): under `required` exactly one more demand with the five expectations; under `report` and `off` none; the refusal of a faulty declaration unchanged
- [x] **5.3 RED and GREEN: the drift cases** (2026-12-16: 19ccef16, guards proved by mutation) (FR-10), in every mode
- [x] **5.4 The admission proof** (2026-12-16: 62f2669f, 57e120e4; no change to the script's code) (FR-11): `scripts/verify-catalogue.sh` and its suite; a change only where phase 1 showed the new kind's report or flags differ, that difference as one failing case first; the script's comments that state measurements of the old kind
- [x] **5.5 The run before the merge** (2026-12-17: spike run 49936356402 on #401) (FR-12): the shipped rendering applied in Actions to the day's enumeration and the control, and the `required` rendering to its pair; the run ids in the pull request
- [x] **5.6 The documents, the dated notes, the record** (2026-12-16 and 17: 34dd737d and the record): the manual, `docs/lanes.md`, the design's Decision 6 and Decision 15 passages, the comments in the policy file and its schema; dated notes at ADR 0003 and ADR 0005 and, with open question 4 as drafted, the new wording of register row M5's condition; ledger rows 2.23, 2.24, 2.28, 7.8, 7.9 and 7.13; the LOG entry
- [x] **5.7 The pull request**; the owner merges (checkpoint) (#551, merged 2026-12-17 as eb39df1)

### Verification (orchestrator)

- [x] The renderer's and the proof's suites green, and every other suite; the recipe blocks, every cosign call line and every value of `catalogue-policy.yaml` unchanged (FR-16) (2026-12-17: 191 and 31 checks; README.md, the manual's recipe and catalogue-policy.yaml unchanged by the renderer, the schema's comment alone edited)

### After the merge

- [x] The first rescan on main is read: every tag-referenced digest admitted, the control rejected (FR-11). If the owner dispatches one right after the merge, that run is read (2026-12-17: the owner's dispatch, run 50033099609 on main b7f3609, #551 and one update round after it, under the 1.19.2 pin: its step "invariants (Req 2.21, 2.24, 6.44, 6.51)", which runs `scripts/verify-catalogue.sh` and fails on any digest not admitted or a control admitted, green)

## Phase 6: the pin (Renovate's pull request #411, completed by hand)

Dependency: phase 5 merged and its first rescan read, the owner's go. Task 22.7. FR-13 to FR-15.

### Tasks

- [x] **6.1 The pin** (2026-12-17: ce953779 to 46342637): the version Renovate offers on that day, its sha256 in `scripts/install-tool.sh` and the two constants of `scripts/install-tool_test.sh`, compared with the release's checksums file and a second source (register row M1)
- [x] **6.2 What is left of the old kind** (2026-12-17: 4b82ff73; the search's result in the LOG entry of that day and the pull request) (FR-14): the search of the spec's criterion, its result in the pull request; the manual's statement on which Kyverno releases serve the kind
- [x] **6.3 The record and the closing ticks** (2026-12-17; the closing ticks of `conductor/tracks.md`, `metadata.json` and `conductor/index.md` wait for the readings after the merge, deviations log): ledger row 7.6; the LOG entry; `tasks.md` group 22; this plan, `conductor/tracks.md`, `metadata.json`, `conductor/index.md`; the open item of `tasks/todo.md` closed
- [x] **6.4 The pull request**; the owner merges (checkpoint) (#553, merged 2026-12-17 as aa78c24)

### After the merge

- [x] The first validate, chart and rescan runs on main under 1.20 are read (2026-12-17, on aa78c24: validate run 50057713385, its pinned self-test and the carried policies' checksum check green; chart run 50057713168 green; the owner's dispatched rescan 50087212880, its step "invariants (Req 2.21, 2.24, 6.44, 6.51)", the admission proof under the 1.20.0 pin, green)

## Final verification

- [x] FR-1 to FR-17 each have their evidence in a suite, the note, the ledger, a LOG entry or this plan (FR-1 the note and ADR 0006, #537; FR-2, FR-4, FR-5 #540; FR-6, FR-10 #541; FR-7, FR-17 #543; FR-8, FR-9, FR-12, FR-16 #551 and spike run 49936356402; FR-11 rescans 50033099609 and 50087212880; FR-13, FR-14 #553; FR-3 and FR-15 on every pull request: no step renamed, the live exercises of #540, #541 and #543; the LOG entries of 2026-12-15 to 2026-12-17)
- [x] Seven pull requests merged by squash; the spike branch holds no change that was not recorded (#506, #537, #540, #541, #543, #551, #553; the spike branch of #401 holds 709c7b9, task 1.7, and 1e51185 with its merge of main e060bff, task 5.5, each recorded in the note or this plan and the LOG)
- [x] #411 merged or closed with a pointer to the pull request that moved the pin (closed 2026-12-17; its comment 7810749548 points to #553, with the owner's yes)

## Deviations log

| Date | Task | Deviation | Reason | Resolution |
| --- | --- | --- | --- | --- |
| 2026-12-09 | 0.4 | The pull request's first version drafted open question 1 to the controls copied into a file of this repository's own, gave three options and called the cost "about nineteen expressions" | Upstream's set had been listed, not read: it is nineteen policies with 23 validations in 73 expressions | Corrected the same day when the owner asked for more context and all options: the set read and run on the fixtures, seven options put, the owner chose the set carried unedited (task 0.5) |
| 2026-12-15 | 1.6, 1.7 | Task 1.6 ran with key pairs against a local registry, offline, and could not show the image kind admitting a cosign v2 attestation; that half moved to task 1.7, keyless in Actions | Offline no attestation can carry a transparency-log entry, and the image kind refuses a v2 attestation without one whatever `insecureIgnoreTlog` says; a keyless check needs Sigstore's trust root, which the devcontainer's firewall blocks | Run 49596694605 answered it on the catalogue's own digests: every v2 signature and attestation admitted, the provenance layer included |
| 2026-12-15 | 1.7 | Seven matrix jobs, one per Kyverno version and policy, where the plan names one run; and two renderings more than the plan names, the signature demand alone and today's old-kind policy as the baseline | GitHub keeps ten notices per step and fifty per job, and a run's notices are the only output readable from the devcontainer; the signature-only rendering tells a refusal apart by its demand; the baseline gives that day's verdict of the daily proof in the same run | One run, 49596694605, eight jobs, each read through its annotations |
| 2026-12-15 | 1.7 | Read through the jobs' annotations only, where the verification below names "their uploaded results" too | The hosts of a run's logs and artifacts are not reachable from the devcontainer | The annotations saved per job with checksums beside the raw outputs, outside the repository; still readable on GitHub through the check-run API |
| 2026-12-15 | 1.8 | The note quotes the batch scripts that issued the 686 offline runs, not each command line | The index of every command with its exit status is 703 lines; it stays with the raw outputs | The note says where the index lies and gives its sha256 |
| 2026-12-15 | 1.5 | The spec's second known difference, the host-probe control of v1.34, is not one | Kyverno 1.19.2's built-in check applies a check from that check's first version even below the pinned v1.32 | Listed in the note and ADR 0006; phase 4's correction of the amendment note of 2026-12-02 says the gate never held exactly v1.32 |
| 2026-12-15 | 2 | The failing case is a self-test under Kyverno 1.20.0, in a manifest of its own, with 1.20.0 pinned beside 1.19.2 until phase 6 | Task 1.3 measured that a row names no kind the old kind fails on: this policy's five rows marked `isValidatingPolicy: true` still pass against today's old-kind policy under 1.19.2 (15 of 15, re-run 2026-12-15). Kyverno 1.20.0 refuses the old kind at load (task 1.4), so it is the test that tells the kinds apart; the owner chose it, option A, over a lint of our own (B) and no failing case (C) |
| 2026-12-15 | 2 | The new manifest sits at `policies/tests/next/`, not `policies/tests-next/` | FR-3's criterion admits no file under `policies/` outside `policies/tests/`; the pinned self-test searches subfolders and runs it too, harmlessly |
| 2026-12-15 | 2 | `install-tool.sh` gained a second Kyverno pin, and Renovate's managers test counts ten deps with a check for each Kyverno pin | The re-plan's option A; the trust-boundary table names `kyverno-next` (Req 9.15) |
| 2026-12-15 | 2 | The live exercise's policy name read by deduction, not from the log | The job log is not readable from the devcontainer; the commit changed only the image reference, which the other two policies do not read, and the same call on the same rendering names require-image-digest |
| 2026-12-15 | 3 | The slices run in the order 3.5, 3.1, 3.2, 3.3, 3.4: the drift case first, then the renderer, then the rows with the committed rendering | The drift case's hand edit rests on the old glob text, so it changes first, still green, and the renderer's change does not break it; the renderer's slice writes the template and leaves the committed file, so the rows of 3.2 are seen failing under 1.20 before the rendering that satisfies them is committed (FR-4); between those two commits `--check` on this repository is red, a state no push carries | Done this way |
| 2026-12-15 | 3 | The renderer's slice keeps today's two container lists; the third comes with its own fixture in 3.4 | So the one verdict that changes, a foreign image in ephemeral containers alone, is seen failing before the renderer reads that list (open question 3, as drafted) | Done this way |
| 2026-12-16 | 3 | The chart gate's refusal names its policy by the same call run here, not from the log | The job log is not readable from the devcontainer; the commit changed only the image's registry, and `kyverno apply` on that commit's rendering printed `policy restrict-registries -> resource default/Deployment/hardened-app failed` | Recorded in the LOG entry |
| 2026-12-16 | 3 | The renderer's suite reads the rendered file's structure, not its behaviour | Decided by the orchestrator on the test agent's question, of three options (structure only; the exact expression text; a CEL evaluator in the suite): the self-test rows run the committed rendering through Kyverno, and the drift check binds that file to the renderer | Recorded here |
| 2026-12-16 | 4 | The carried folder is `policies/pod-security-vpol/`, flat: the nineteen policy files at its top under upstream's file names, from upstream's `baseline/<name>/` and `restricted/<name>/` folders; its record is a `README.md` naming repository, commit, licence and each file's upstream path, beside `SHA256SUMS` | Phase 1 measured the flat folder as the reference shape (task 1.5); upstream's test files beside each policy are not carried; the folder keeps upstream's folder name so a reviewer finds the source by it | Done this way |
| 2026-12-16 | 4 | yamllint skips the carried folder | Upstream's text has 57 yamllint errors under this repository's configuration (indentation, spaces), and the files are carried unedited (FR-17) | In 4.2's GREEN, with the folder |
| 2026-12-16 | 4 | The check is `scripts/lint-carried.sh`: every folder directly under `policies/` other than `tests/` is a carried folder, each of its files but `SHA256SUMS` and `README.md` must have a line in `SHA256SUMS`, and every line must name a file whose sha256 it holds | So a folder whose `SHA256SUMS` is lost fails on every file instead of passing as not carried | Done this way |
| 2026-12-16 | 4 | The old manifest `policies/tests/kyverno-test.yaml` goes in 4.2 | Its last rows are `require-nonroot`'s, which move to `next/` naming the carried policies | Phase 6 renames `next/` back |
| 2026-12-16 | 4.1 | The check reads sha256sum's exit status one line at a time and no text of its report | Validate run 49712533315 on #543: the runner's sha256sum, a newer GNU coreutils than the devcontainer's 9.1, quotes a name holding a space in its `--check` report, so the first version, which read names out of that report, named one file twice; case 15 reproduces it with a stand-in that quotes the same way (no newer coreutils image could be pulled: its layers are on a host the firewall rejects) | Fixed on the branch, 17a928e and the next commit |
| 2026-12-16 | 4.3 | Four carried policies fail their fixture only together with their restricted twin | For a Linux pod the standard ties `disallow-capabilities`, `disallow-host-path`, `disallow-proc-mount` and `restrict-seccomp` to `disallow-capabilities-strict`, `restrict-volume-types`, `disallow-proc-mount-strict` and `restrict-seccomp-strict`; the fixtures are phase 1's Linux probes, each tested as the gate's command line evaluates a rendered manifest, and each is proved by a run with its policy's file left out | Recorded here |
| 2026-12-16 | 4 | The chart gate's refusal names its policy by the same call run here, not from the log | As in phases 2 and 3: the job log is not readable from the devcontainer | Recorded in the LOG entry |
| 2026-12-16 | 5.1 | The first slice's failing test rewrites case 1 to the image kind and takes the old kind's checks of the other properties out of the suite; each later slice brings one property back in the image kind, seen failing before the renderer writes it | The renderer writes one kind at a time, so a renderer of the new kind cannot pass a check written on the old kind's text; no commit between the first slice and the last property's is pushed, so main and every pushed state hold every property | Done this way |
| 2026-12-17 | 5.5 | The spike's first push did not start a run | #401 had a merge conflict with main, and GitHub runs no pull-request workflow on a pull request it cannot merge; main was merged into the spike branch | Run 49936356402 |
| 2026-12-16 | 5.1 | Four properties the plan did not list were held on the way: the reach to every container list, every declared attestation type and an empty map, the log field holding the url alone, the provenance attestation's name | Each was a check the old kind did not need, or a hole the agents found in the new kind | Held in the suite |
| 2026-12-17 | 5 | Two gaps older than the track, put to the owner with #551: the consumer recipe checks the SBOM and the OpenVEX even where `required.attestations` is an empty map; the renderer copies the five provenance values without escaping U+0085, U+2028 and U+2029 | Neither opened by this track; FR-16 keeps the recipe unchanged; no value here holds such a character | The owner's answers of 2026-12-17: 1 A and 2 A, both left as they are |
| 2026-12-17 | 6 | The pin moves on a branch of this track, not on Renovate's #411; #411 is closed with a pointer to it | #411 changes the version line alone, and register row M1 leaves the checksum to a human; the move also takes `kyverno-next` out and folds the second self-test back, which are this track's | The final verification's item on #411 |
| 2026-12-17 | 6.1 | The slices: the pin in `install-tool.sh`'s suite first; then `kyverno-next` refused as an unknown tool, with Renovate's managers test counting one Kyverno pin; then the manifest under `policies/tests/next/` moved back to `policies/tests/kyverno-test.yaml` and validate's second Kyverno step gone | One behaviour per slice; the managers test and the tool's suite both hold that only one Kyverno pin is left, so they change in one slice | Done this way |
| 2026-12-17 | 6.1 | 1.20.0's sha256 `06b8f3ca...` read from two sources: the line of the release's `checksums.txt` and GitHub's digest of the release asset (`gh api repos/kyverno/kyverno/releases/tags/v1.20.0`); equal to the value phase 2 recorded for `kyverno-next` | Register row M1's second source | Recorded here |
| 2026-12-17 | 6.3 | The track's closing ticks (`conductor/tracks.md`, `metadata.json`, `conductor/index.md`, this plan's status) wait for the first validate, chart and rescan runs on main under 1.20, and for phase 5's first rescan; they go in the next pull request after those readings, as the held-rows track's did | A track marked complete before its runs on main are read would say more than is known | Done in this closing pull request, after the readings of 2026-12-17 |

---
