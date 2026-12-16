# Track specification: The published policies in the policy kinds Kyverno 1.20 runs

## Overview

**Track ID:** kyverno-policy-kinds_20261209
**Type:** feature
**Priority:** high (since 2026-11-12 a Kyverno release exists that runs none of the four published policies; no date forces a step)
**Created:** 2026-12-09
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task group 22, added by this track's pull request; the open item of `tasks/todo.md` on the deprecated kind (seen by task 18.2 on 2026-11-11); the owner's decision of 2026-12-09, "go with A": migrate now, where the other choice was to hold the pin at 1.19; Req 7.14, added by this track's pull request with the owner's answer to open question 1; Req 4.6, 4.2, 2.23, 2.24, 2.28, 7.8, 7.9 and 7.13, whose wording stays; [ADR 0005](../../../docs/decisions/0005-slsa-provenance-verifier.md), which measured the 2.28 rule in the old kind only

### Description

Kyverno is the tool that checks this catalogue's charts and its released images against four policies. All four are written as `kyverno.io/v1` `ClusterPolicy`, the kind Kyverno has had from its start. Kyverno 1.20.0, released on 2026-11-12, runs none of them: not from its command line, and by its own message not in a cluster either. Its newer kinds, which express a rule as an expression in CEL (the Common Expression Language that Kubernetes' own admission policies use), are the only ones it runs.

| Policy | Written | Used by | Old kind's feature it rests on |
| --- | --- | --- | --- |
| `require-image-digest` | by hand | the chart gate, the policy self-test | `foreach` with a `{{ regex_match(...) }}` expression |
| `restrict-registries` | rendered from `verification.registry` | the chart gate, the policy self-test | `pattern:` with a glob |
| `require-nonroot` | by hand | the chart gate, the policy self-test | `validate.podSecurity`, Kyverno's built-in check of the restricted Pod Security Standard |
| `verify-catalogue-images` | rendered from the `verification` section | the daily admission proof in the rescan | a `verifyImages` rule |

What goes wrong today: a consumer whose cluster runs Kyverno 1.20 cannot install `policies/verify-catalogue-images.yaml`, the file Req 2.23 publishes for exactly that. Nothing in this repository shows it, because every gate here runs the pinned 1.19.2. Renovate's bump to 1.20.0 (#411) is open and cannot go green until the policies change kind.

This track moves the four policies to `policies.kyverno.io/v1`, the kinds `ValidatingPolicy` and `ImageValidatingPolicy`, one policy per pull request, on today's pin, which already runs both kinds. Three policies keep their file, their name and their verdicts. The fourth, `require-nonroot`, gives way to Kyverno's own published policies for the restricted standard, carried unedited (the owner's decision of 2026-12-09, open question 1); every fixture keeps its verdict there too. The pin moves to 1.20 last, when nothing of the old kind is left.

### What changes for whom

- **A consumer** finds the same files under `policies/`, with one exception: `require-nonroot.yaml` gives way to a folder of Kyverno's own policies. From then on they need a Kyverno that serves `policies.kyverno.io/v1`, which is 1.17.0 and newer, and 1.19.1 and newer for most of the carried policies; today's files need a Kyverno older than 1.20. The manual says so (FR-14).
- **A contributor** sees the same gates under the same job and step names. A refusal names the policy and prints the policy's message; it no longer names a rule, because the new kinds have none. For the restricted standard it names the control's own policy, `disallow-privilege-escalation` for one.
- **A fork** edits the same values in `catalogue-policy.yaml` and re-renders.

### Background

Task 18.2 saw the deprecation notice on 2026-11-11 and put one decision into `tasks/todo.md`: when to migrate, and in which kind the 2.28 rule is written. At that time upstream named no removal version. Kyverno 1.20.0 removed the old kinds' execution a day later. On 2026-12-08 the update round (#495) left #411 out for that reason. On 2026-12-09 the owner decided to migrate now.

Two decisions of the owner rest on the old kind and come back with this track:

- **Finding F16, 2026-11-24:** `require-nonroot` became `validate.podSecurity` at level restricted, version v1.32, and Req 4.6 was reworded to the restricted standard. The new kinds have no such built-in. Answered on 2026-12-09 (open question 1): Kyverno's published policies for the standard, carried unedited.
- **cosign stays on v2, 2026-12-05:** register row M5 names as one condition of a later move that "the admission policy moves to `type: SigstoreBundle`", which is a field of the old kind (open question 4).

### The state on 2026-12-09

Read at main 00ca296; `policies/` is unchanged since 5a5b63d, where the first runs were made. Every Kyverno binary ran in a container without network. The 1.19.2 archive has the sha256 that `scripts/install-tool.sh` pins; the 1.20.0 archive has the one #411's install step reports.

Measured:

- **1.20.0 refuses the old kind.** `kyverno test policies/tests/` and the chart gate's `kyverno apply` with the three gate policies both stop at the first file with exit 1: "Kyverno v1.20 removed execution of legacy kyverno.io policy types and no longer accepts create or update requests for them". Neither command has a flag that allows the old kind, and upstream's change that blocks it says there is none (kyverno/kyverno pull request 17553). So a gate under 1.20 fails closed; it does not pass by evaluating nothing.
- **The pin, 1.19.2, on the old kind:** `kyverno test policies/tests/` passes 15 of 15. `kyverno apply` with the three gate policies over the fixtures gives pass 18, fail 15, exit 1.
- **The new kinds on three versions.** Two of upstream's own test sets for `ValidatingPolicy` (tag v1.19.2: a registry restriction and one control of the restricted standard), with their `apiVersion` set to `policies.kyverno.io/v1`, pass 7 of 7 each under 1.18.2, 1.19.2 and 1.20.0.
- **The report of a new-kind policy.** `kyverno apply -p --output-format json` exits 1 when a resource fails and prints a `ClusterReport` whose results carry `policy`, `result`, `resources[].name` and `message`, on 1.19.2 and 1.20.0 alike. 1.20.0 adds `rule: validation`; 1.19.2 prints no rule. `scripts/verify-catalogue.sh` reads `results`, `resources[].name`, `result` and `message`, and neither a rule nor a policy name.
- **Upstream's policies for the restricted standard, unedited, on this repository's fixtures.** `kyverno/policies`, folder `pod-security-vpol`, commit 16957b0 of 2026-11-03, Apache-2.0: nineteen `ValidatingPolicy` files of `policies.kyverno.io/v1`, twelve for the baseline level and seven for the restricted level, 23 validations in 73 expressions. Applied together over the eleven fixtures, under 1.19.2 and under 1.20.0, they give each fixture the verdict today's built-in check gives it: two pass, nine fail. Each refusal names the control's policy. Each policy names pods and every workload kind that holds a pod template in its own match, so a Deployment is reached without autogen.
- **Where the kinds are served.** Upstream's CRD files serve `policies.kyverno.io/v1` for both kinds from tag v1.17.0 on; v1.16.0 serves `v1alpha1` and `v1beta1` only.

Read, not measured:

- **Upstream's migration guide** says of `validate.podSecurity`: "Not supported; use `spec.validations` for each pod security control". It maps a `verifyImages` rule to `ImageValidatingPolicy`: attestors (cosign keyless with a log address), attestations by type, and the expressions `verifyImageSignatures`, `verifyAttestationSignatures` and `extractPayload`.
- **What the built-in check was:** Kubernetes' own checker library. Kyverno 1.19.2's `pkg/pss/evaluate.go` calls `k8s.io/pod-security-admission`; in 1.20.0 that file is gone and the CEL libraries hold nothing in its place.
- **Upstream's set follows the current standard, not v1.32.** It exempts a pod that runs in its own user namespace (`hostUsers: false`), as the standard does from v1.35, and it has the host-probe control the standard gained in v1.34. Sixteen of the nineteen name Kyverno 1.19.1 as their minimum, three name 1.17.0. Their action is `Audit`; the command line reports a failure all the same.
- **The change surface,** from the two readings under [readings/](./readings/README.md): nine files change (the four policies, the self-test's manifest, the renderer and its suite, the pin and its suite), five more carry wording of the old kind, and 343 places in the documents name the topic. No criterion of `requirements.md` names the kind, a rule or a Kyverno version, so none is reworded.
- **The provenance mode here is `report`,** so the rendered policy carries no provenance rule today; `required` adds one more attestation with five conditions written as `{{ }}` expressions.

Not measured, and the subject of phase 1:

- this repository's own policies in the new kinds;
- upstream's set over the four charts as the gate renders them, and under a Kyverno older than the pin;
- whether the command line reaches a Deployment's pod template with a new-kind policy that matches Pods, as the old kind's autogen rules do (every chart renders Deployments);
- old and new kinds in one `kyverno apply` call, which is the state between two of this track's pull requests;
- any `ImageValidatingPolicy`: a keyless signature and attestations stored in cosign v2's layout, an attestation from any one of two identities, an empty OpenVEX document, the provenance layer that `unpack-provenance.sh` writes with its chain annotation, the digests signed at the index only;
- admission in a cluster, which this repository has never measured for the old kind either (`docs/lanes.md`: "this repository applies it only through the CLI").

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: The measurement comes first (Req 7.11; workflow principle 1)

THE Repository SHALL record, before any published policy changes its kind, one measurement of each policy in both kinds under its pinned Kyverno, verdict by verdict, in a note under data/, and SHALL record every decision that measurement settles in an ADR under docs/decisions/.

Notes: the precedent is task 18.2, which measured the provenance verifier before anything was built (ADR 0005). The measurement's policies are scratch files, quoted in the note; the shipped ones are written test-first in the later phases. Two halves. Without network, in a container: the three gate policies over the fixtures and over the four charts as the gate renders them, the self-test's manifest in its new form, old and new kinds in one call, and the image kind's mechanics against a local registry with a key instead of a keyless identity. In Actions, because a keyless verification needs Sigstore's trust root and ghcr.io: the image policy over one day's enumeration and the control. The ADR is 0006.

**Acceptance criteria:**

- [ ] The note holds, per policy, a table of every input with its verdict in the old kind and in the new, each row from a run under 1.19.2, and the same new-kind runs under the newest 1.20 release
- [ ] Every item of both readings' "Unsure" lists is answered in the note or named there as still open, with its reason
- [ ] ADR 0006 states the answers to open questions 1 to 4 as the owner gave them and what the measurement showed for each

### FR-2: The kind of each published policy (Req 4.6, 2.23)

THE Repository SHALL publish each policy under policies/ in a kind of `policies.kyverno.io/v1`: `ValidatingPolicy` for require-image-digest, for restrict-registries and for every carried policy of its restricted standard, `ImageValidatingPolicy` for verify-catalogue-images.

Notes: `v1` and not `v1beta1`, the version the CRDs store: `v1` is served from 1.17.0 on and is the version upstream's guide writes. One policy changes per pull request, so main holds both kinds for a while; FR-1 measures that state first.

**Acceptance criteria:**

- [ ] After the last policy's pull request no file under `policies/` and no text `scripts/render-verification.sh` emits carries the line `apiVersion: kyverno.io/v1` or the kind `ClusterPolicy`
- [ ] `kyverno test policies/tests/` and the chart gate's call are green under the pin after each pull request

### FR-3: Names and places kept (Req 7.4, 9.10)

THE Repository SHALL keep every job name and step name that runs a policy, and for require-image-digest, restrict-registries and verify-catalogue-images each file name and each `metadata.name`, as they are on main.

Notes: three rules of `docs/CONVENTIONS.md` name a policy file as their check, `chart.yml` names three files, `docs/lanes.md` links to two, `CODEOWNERS` names the directory, and two job names are required checks of the ruleset. No job or step is renamed, so no ruleset change and no administrator's act is part of this track. `policies/require-nonroot.yaml` is the one file that goes: the carried set takes its place (FR-7, FR-17), and phase 4 moves what names the file, which is `chart.yml`'s call, three check lines of the conventions, the manual's commands and its passages. The carried set's shape, a folder with the nineteen files as upstream holds them (drafted, because each file then equals upstream's byte for byte) or one file under today's name, is settled with ADR 0006 from what phase 1 measures.

**Acceptance criteria:**

- [ ] The diff of every pull request of this track shows no file added, removed or renamed under `policies/` outside `policies/tests/`, phase 4's carried set and the file it replaces, and no change to a `name:` line of a job or step in a workflow
- [ ] `scripts/lint-conventions.sh` and `scripts/lint-governance-policy.sh` green

### FR-4: The self-test holds every verdict, and a Deployment both ways (Req 4.6)

WHEN its policy self-test runs THE CI Pipeline SHALL hold for every resource under policies/tests/ that verdict each gate policy gives it on main, and SHALL hold for its digest rule, its registry rule and its restricted standard each one Deployment that passes and one Deployment that fails.

Notes: today the manifest has twelve rows over eleven resources, each naming a rule; four name an `autogen-` rule, the form in which the old kind reaches a Deployment's pod template. The new kinds have no rule names, so a row names the policy and the resource. The failing Deployment matters most: every chart renders Deployments, and a policy that matches Pods and does not reach a pod template evaluates nothing and passes. Today only `require-image-digest` has a failing Deployment; the registry rule and the restricted standard gain one each, test first.

**Acceptance criteria:**

- [ ] Every (policy, resource) pair of today's twelve rows is a row of the new manifest with the same expected result
- [ ] Two new fixtures: a Deployment with an image outside the declared namespace, and a Deployment whose container breaks the restricted standard, each expected to fail its policy
- [ ] Each new or changed row was seen failing before the policy that satisfies it was written (one commit each)

### FR-5: The digest rule (Req 4.2, 4.6, 1.2)

IF a container, an init container or an ephemeral container of a rendered pod names an image whose reference does not end in `@sha256:` followed by 64 lowercase hex characters THEN THE Policy Gate SHALL fail that manifest naming require-image-digest.

Notes: today's rule in other words: the same anchored pattern, the same three lists. The five fixtures that hold it stay: a tag-only reference, two placeholders, a short digest, and a placeholder in a Deployment's init container.

**Acceptance criteria:**

- [ ] The self-test's rows for this policy green; the chart gate green over the four charts
- [ ] A commit on the pull request with a tag-only image in one chart turns the chart gate red naming `require-image-digest`, and the next commit restores it (FR-15)

### FR-6: The registry rule, rendered (Req 4.2, 4.6, 7.8)

IF a container of a rendered pod, in any of its three container lists, names an image outside `verification.registry` THEN THE Policy Gate SHALL fail that manifest naming restrict-registries.

Notes: `scripts/render-verification.sh` keeps writing this file from `verification.registry`, and the drift check keeps holding it. One thing changes on purpose, drafted so: today's pattern reads containers and init containers and not ephemeral containers, while the digest rule reads all three (open question 3).

**Acceptance criteria:**

- [ ] The renderer's suite: a sandbox with another namespace renders that namespace into the policy and this repository's nowhere; a hand edit of the rendered file fails `--check` naming it
- [ ] The self-test's rows for this policy green, the new failing Deployment among them
- [ ] One live refusal on the pull request, as in FR-5

### FR-7: The restricted standard as Kyverno's published policies (Req 4.6, 4.3)

IF a rendered pod, or one of its containers, init containers or ephemeral containers, fails a control of Kubernetes' restricted Pod Security Standard THEN THE Policy Gate SHALL fail that manifest naming that control's policy.

Notes: the owner's decision of 2026-12-09 (open question 1). The built-in check is gone with the old kind, and Kyverno publishes the standard in its place: the nineteen policies of `kyverno/policies`, folder `pod-security-vpol`. They are carried unedited at one named commit and nothing of this repository's own is written. The gate applies them where it applies `require-nonroot.yaml` today. Upstream's action `Audit` stays as carried: the gate reads the command line's result, which is a failure whatever the action says; a cluster that is to refuse takes the set from upstream and sets the action there, and the manual says so. The pinned `v1.32` loses its object: the standard is the carried text at its commit, which cannot change unseen, and moving to a newer commit is a hand step with its own register row and review date. Two differences from v1.32 are known before anything is measured: a pod in its own user namespace is exempt from the non-root controls, as in the standard from v1.35, and the host-probe control of v1.34 is checked. The amendment note of 2026-12-02 in `requirements.md` says "pinned at a Kubernetes version, v1.32 today"; the pull request that changes the gate corrects that sentence with a dated note of its own and closes the open item of `tasks/todo.md` on raising v1.32 to v1.37. Req 4.6 itself keeps its wording.

**Acceptance criteria:**

- [ ] FR-1's note: the eleven fixtures (measured on 2026-12-09: the same verdict for each), the four rendered charts, and one pod per control that breaks that control alone, each with the verdict of the built-in check and of the carried set under 1.19.2; every difference listed with both verdicts and put to the owner before the gate changes. The set is unedited, so a difference is accepted or the decision is reopened; it is not patched
- [ ] The self-test: today's rows for this subject in their new form, one failing fixture per carried policy and the failing Deployment of FR-4; each new row seen failing with that policy's file left out of the call
- [ ] One live refusal on the pull request, as in FR-5

### FR-8: The admission condition in the image kind (Req 2.23, 2.20)

WHEN `scripts/render-verification.sh` renders `policies/verify-catalogue-images.yaml` THE Repository SHALL write one `ImageValidatingPolicy` that admits an image from `verification.registry` solely on what criterion 2.23 names: a keyless signature from its releaser's identity under its declared issuer, an SPDX SBOM attestation from that identity, and an OpenVEX attestation from any one identity declared for that type.

Notes: the same declared values as today (`registry`, `issuer`, `rekor`, the roles' identities, `required`), read by the same script; no key is added to the policy file. "Any one identity" is today's `count: 1` over two entries. Each attestor names `verification.rekor` as its log, which keeps Req 7.13 and FR-2 of track policy-addresses_20261208 true in the new shape. An empty OpenVEX document stays admitted (ADR 0003). Whether the image kind reads all of this from cosign v2's layout is FR-1's to measure; if it does not, this policy does not change and FR-13's pin does not move (risk table).

**Acceptance criteria:**

- [ ] The renderer's suite, test first: the policy for a sandbox's values names its registry, its issuer, both identities, both predicate types and its log for every attestor; the SBOM is demanded from the releaser alone and the OpenVEX from either role
- [ ] `scripts/render-verification.sh --check .` green; the README's and the manual's rendered recipe unchanged byte for byte

### FR-9: The provenance rule under `required` (Req 2.28, 9.19)

WHERE its policy file's provenance mode is required THE Repository SHALL render into that policy one more demand, a SLSA provenance attestation from its releaser's identity whose five declared fields equal their expectations, and SHALL render no such demand under report or off.

Notes: the five fields and their paths are those of ADR 0005, decision 5. This repository's mode is `report`, so its own rendered file carries no such demand; the successor's seed does (task 12.1). ADR 0005 gains a dated note: the rule it measured in the old kind is now written in the new one, and measured again.

**Acceptance criteria:**

- [ ] The renderer's suite: under `required` exactly one more demand, with the five expectations; under `report` and `off` the rendering equals the one without it; a faulty declaration is refused before anything is written, as today
- [ ] In Actions (FR-1, and again on this policy's pull request): the `required` rendering admits a digest released with provenance and rejects one released before the provenance steps, the pair that spike run 44749286832 used

### FR-10: Held by the drift check in every mode (Req 7.9, 7.13)

IF a rendered policy differs from its committed copy, in any provenance mode, THEN THE CI Pipeline SHALL fail validation naming that file.

Notes: unchanged behaviour, stated because both rendered policies change their whole text. The annotation's wording stays, since ledger rows 7.9 and 7.13 quote it.

**Acceptance criteria:**

- [ ] The renderer's suite cases on drift green for both files in the new kinds
- [ ] One live refusal: a hand edit of a rendered policy on its pull request, red at the drift check naming the file, restored by the next commit (FR-15)

### FR-11: The daily proof (Req 2.24, 6.61)

WHEN a scheduled rescan runs THE Scan Pipeline SHALL apply that rendered policy through its pinned Kyverno CLI to every tag-referenced digest and to its declared control, one call each, and SHALL fail that run on a digest not admitted, on a control not rejected and on a call without a verdict.

Notes: `scripts/verify-catalogue.sh` stays the mechanism: one Pod per digest, one call per Pod, the report read by resource name and result, "not verified is not admitted", the cosign second opinion on a refusal, the record `verify-catalogue.json` that the status and the page read. What the script needs from the new kind is measured by FR-1: the flags it passes, the report's shape for an image policy, and that a refusal reads as `fail`. One call per digest stays whatever a batch would do now, because `docs/lanes.md` records that a batch verdict was measured wrong on 2026-09-03, in the old kind.

**Acceptance criteria:**

- [ ] The script's suite green; if FR-1 shows a difference the script has to follow, that difference is one failing case first
- [ ] After the merge of the image policy's pull request the first rescan on main is read: every tag-referenced digest admitted, the control rejected, the line "N admitted, control rejected" in the step's log

### FR-12: Nothing published stops being admitted (Req 2.24, 2.10)

THE Repository SHALL change its image policy's kind only after one run in Actions has applied that new rendering to every tag-referenced digest of that day's enumeration and to its control, and has returned for each that day's verdict of its daily proof.

Notes: the catalogue holds digests of several ages: signed at the index only, superseded, released before and after the provenance layer. The old kind admits them all today. The run is read-only on the packages, on a branch that never merges, as the two Kyverno reads of task group 18 were (spike runs 44411812054 and 44749286832 on #401).

**Acceptance criteria:**

- [ ] The run's id and its counts (digests applied, admitted, the control's verdict) are in the image policy's pull request and in the LOG entry
- [ ] A digest the new rendering refuses and the old admits stops that pull request and is put to the owner with the digest named

### FR-13: The pin moves last (Req 7.5, 7.6)

WHEN all four policies are of their new kinds THE Repository SHALL move its Kyverno pin to a 1.20 release with that release's checksum recorded and compared against a second source.

Notes: 1.20 refuses a file of the old kind at load, so the pin cannot move while one is left. The bump is Renovate's pull request #411 completed by hand, register row M1: the sha256 in `scripts/install-tool.sh` and the two constants of its suite.

**Acceptance criteria:**

- [ ] `scripts/install-tool_test.sh` green with the new version and checksum; the checksum compared with the release's own checksums file and one second source, both named in the pull request
- [ ] The pull request's validate and chart runs green: the first runs of the self-test and the chart gate under 1.20

### FR-14: Named where a reader meets it (Req 7.1, 9.15, 9.21)

THE Repository SHALL state in `docs/user-manual.md` and `docs/lanes.md` which kind each published policy is of, which Kyverno releases serve that kind, and that a Kyverno release from 1.20 on runs none of its earlier `ClusterPolicy` files, and SHALL change each document and each lane's diagram in whichever pull request changes that lane.

Notes: the list of places is `readings/documents.md`. Each pull request takes the places of its own policy: the manual's passages and its troubleshooting row that quotes `autogen-check-run-as-nonroot`, the lane graphs, the conventions' rule on the policy gate, the design's passages, the comments in the policy file, in the schema and in the scripts. A decision record is not rewritten: ADR 0003, ADR 0005, the review's F16 entry and register row M5 each gain a dated note. Nothing today tells a consumer which Kyverno they need; from this track on the manual does. Raw readings and records of past runs (the ledger's quoted lines, the LOG, `data/`) stay as they are.

**Acceptance criteria:**

- [ ] After the last pull request a search for `ClusterPolicy`, `verifyImages`, `podSecurity`, `autogen-` and `v1.32` over the tracked files finds only dated records, raw readings and the statement this requirement asks for; the list of what is left is in that pull request
- [ ] `scripts/lint-conventions.sh`, `scripts/lint-trust-table.sh`, `scripts/lint-register-dates.sh` and the link check green on every pull request; no em-dashes added

### FR-15: The live exercises and their record (Req 7.11)

THE Repository SHALL record one live refusal per changed policy on that policy's pull request, restored by its next commit, and SHALL read and record its first daily proof on main under its new image policy.

Notes: the precedent is task 16.15, where the chart gate's three policies and the drift check each refused a deliberate violation by name. The ledger rows whose mechanism changes say so in their evidence: 4.2, 4.3 and 4.6 (the gate), 7.14 (the carried set), 7.8 and 7.9 (the rendering), 2.23 and 2.24 (the image policy and its proof), 2.28 (whose text names Kyverno 1.19.2 and "that rendered shape"; it stays unexercised, waiting for the successor). One `triage/LOG.md` entry per pull request that changes a mechanism.

**Acceptance criteria:**

- [ ] `scripts/lint-live-evidence.sh .` and `scripts/lint-log-anchors.sh all .` green on every pull request
- [ ] Each red run's id and its line naming the policy are in that pull request's LOG entry

### FR-16: What stays as it is (Req 2.25, 7.7)

THE Repository SHALL keep every cosign call, `scripts/check-provenance.sh`, its rendered consumer recipe in `README.md` and `docs/user-manual.md`, every value of `catalogue-policy.yaml` and its control digest as they are on main.

Notes: the recipe is cosign, trivy and grype and names no Kyverno. `check-provenance.sh` judges the same five fields as the policy's rule and says so in its messages; the rule keeps judging those five. cosign stays on v2 (the owner's decision of 2026-12-05). Comments in the policy file that name the old kind's fields change with FR-14; no value does.

**Acceptance criteria:**

- [ ] No pull request of this track changes a value of `catalogue-policy.yaml`, a cosign call line or the text between the recipe's two markers

### FR-17: The carried set held unedited (Req 7.14)

IF a policy file carried from a third party under policies/ differs from its recorded checksum, or has no checksum recorded, THEN THE CI Pipeline SHALL fail validation naming that file.

Notes: criterion 7.14, added by this track's pull request. The folder holds upstream's files as upstream holds them, one record of where they come from (repository, commit, licence) and one checksum per file. Unedited is the point of the owner's choice: a carried file someone changes is this repository's own text under another's name. The check is thin glue with its suite, built test first in phase 4, and its messages cite Req 7.14. `NOTICE` gains upstream's attribution; `LICENSES/Apache-2.0.txt` is in the repository already. A new rule of `docs/CONVENTIONS.md` names the check, and the register of manual controls gains the hand step of moving to a newer commit, with a review date.

**Acceptance criteria:**

- [ ] The check's suite: a carried file with one byte changed, a file in the folder without a checksum and a checksum without its file each fail with exit 1 naming the file and Req 7.14; this repository's folder passes
- [ ] One live refusal on phase 4's pull request: a commit that changes one carried file, validation red naming it, the next commit restores it; ledger row 7.14 goes to `exercised`

## Scope

### In scope

- The measurement, its note and ADR 0006 (FR-1)
- The policies in the new kinds, the self-test's manifest and fixtures (FR-2 to FR-9)
- The carried set for the restricted standard and the check that holds it unedited (FR-7, FR-17)
- The renderer, its suite and the drift check for both rendered policies (FR-6, FR-8 to FR-10)
- The daily proof under the new image policy, and the run that precedes it (FR-11, FR-12)
- The pin moved to 1.20 (FR-13); the documents, the dated notes, the ledger rows and the LOG entries (FR-14, FR-15)

### Out of scope

- Admission in a cluster: never measured here for the old kind, and not added by this track. The manual keeps saying that this repository applies its policies through the command line only
- A move of cosign to v3 and anything else behind register row M5's date of 2027-03-01, beyond the one read of open question 4
- Requiring provenance in this repository: the mode stays `report`; `required` is the successor's (task 12.1)
- The Kyverno 1.18.2 in the devcontainer image, which is built outside this repository (low finding F59, undecided)
- Annotations for the chart gate's refusals, which reach the log only today (an open item of `tasks/todo.md` since task 16.15)
- A rendering for another admission tool; `docs/user-manual.md` names policy-controller as a declared rendering that is not built

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The pinned Kyverno 1.19.2 runs both kinds | tool | measured 2026-12-09 for `ValidatingPolicy` on upstream's test sets | This repository's own policies and the image kind are FR-1's |
| Sigstore's trust root and ghcr.io for a keyless read | environment | reachable from Actions only | The devcontainer's firewall blocks Sigstore's trust root; phase 1's second half and FR-12 run on a branch that never merges |
| #500 (task 21.3) merged | code | merged 2026-12-09 as 00ca296 | It changed `scripts/render-verification.sh`, which phases 3 and 5 change again |
| The accepted-risk entries of grafana | state | all sixteen lapse on 2026-12-12 | From that day the exception lint fails every pull request, this track's included, until the owner's pending grafana decision is carried out. Not this track's to settle |
| Kyverno 1.19.1 or newer for sixteen of the nineteen carried policies | tool | the pin is 1.19.2 | Upstream's own annotation; phase 1 runs the set under 1.18.2 as well, for the manual's statement |
| Open questions 2 to 4 | the owner | drafted to a recommendation each; question 1 answered on 2026-12-09 | Phase 1 measures what each answer rests on; phases 3 to 5 build what the answers say |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| A new-kind policy that matches Pods does not reach a Deployment's pod template from the command line | unknown until measured | the chart gate evaluates nothing and is green for every chart | FR-1 measures it on the four rendered charts; FR-4 holds one failing Deployment per policy in the self-test from then on |
| The image kind does not read something the catalogue publishes in cosign v2's layout: an attestation of one of two identities, the provenance layer, a digest signed at the index only | unknown until measured | the image policy cannot change, so the pin cannot move | FR-1 and FR-12 measure before anything changes. The fallback is the owner's other choice of 2026-12-09 for that one policy: the three gate policies change kind, the pin is held at 1.19 by a Renovate rule and a dated register row, and the finding goes upstream |
| Upstream's set and today's built-in check disagree on a pod | certain for two controls, unknown for the rest | a chart that passes today fails, or a pod that fails today passes | The eleven fixtures agree (measured). FR-7's first criterion: the four charts and one pod per control, both verdicts side by side, every difference put to the owner before the gate changes |
| Old and new kinds in one `kyverno apply` call behave unlike either alone | low | the chart gate is wrong between two pull requests | FR-1 measures the mixed call under 1.19.2 before the first policy changes; if it fails, the three gate policies change in one pull request, slice by slice |
| A Kyverno patch release changes the command line's report or exit status | low | `verify-catalogue.sh` misreads a verdict | It fails closed on a missing or unknown verdict already; its suite and the daily control hold it |
| Upstream changes or withdraws a carried policy, or Kubernetes changes the standard | low | the carried commit goes stale | A register row with a review date; moving is a hand step: the files, their checksums, the fixtures run again. The built-in check was pinned at v1.32 and did not follow either |
| The carried text is under another licence (Apache-2.0, this repository is MIT) | certain | attribution is owed | The files are carried unedited with upstream's own headers; `NOTICE` names them; the licence text is in `LICENSES/` already |
| A consumer on a Kyverno older than 1.17 takes the new files | low | their cluster refuses to store them | The manual names the oldest release and the last commit that holds the old files (open question 2) |

## Open questions (the owner's calls)

Each is drafted to its recommendation; the pull request that carries this spec puts each with its options and costs.

- [x] (the owner, 2026-12-09: upstream's set carried unedited) 1. The restricted standard without the built-in check. Put with seven options: the controls copied into `policies/require-nonroot.yaml` as this repository's own text (the first draft of this spec); Kyverno's nineteen published policies carried unedited at a pinned commit, with their checksums (taken); only the controls Req 4.3 names; Kubernetes' checker library called from a small Go check; the test cluster's own admission by a namespace label, alone or beside another; the built-in kept and the pin held at 1.19; another scanner for this one check. The draft changed after upstream's set was read and measured: 23 validations in 73 expressions, and the same verdict as today's check on every fixture. The cluster's own admission was offered beside the choice and not taken up. One point stays for ADR 0006: the carried set's shape (FR-3)
- [ ] 2. One switch or two kinds for a while: each file changes kind in place and the manual names the last commit with the old kind (drafted); or the old files are kept beside the new ones until a date
- [ ] 3. The registry rule's reach: containers, init containers and ephemeral containers, as the digest rule (drafted); or containers and init containers only, as today
- [ ] 4. cosign v3 and register row M5: phase 1 also reads whether the new image kind admits a v2 and a v3 signature in one policy, and M5's condition is reworded from that (drafted); or M5 is left for its date, 2027-03-01

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 2.23, 2.24, 2.28, 4.2, 4.3, 4.6, 7.5, 7.6, 7.8, 7.9, 7.11, 7.13, 7.14 and the amendment notes of 2026-12-02 and 2026-12-09; `.specs/dhc-catalogue-mvp/tasks.md` task group 22
- `policies/` and `policies/tests/`; `scripts/render-verification.sh` and `scripts/verify-catalogue.sh`, each with its suite; `scripts/install-tool.sh`
- `.github/workflows/validate.yml` (step "kyverno policy tests"), `chart.yml` (step "render every chart and gate with kyverno"), `rescan.yml` (step "invariants")
- `catalogue-policy.yaml`, section `verification` and `release.provenance`
- [ADR 0003](../../../docs/decisions/0003-one-openvex-document-per-digest.md) and [ADR 0005](../../../docs/decisions/0005-slsa-provenance-verifier.md); `docs/CONVENTIONS.md`, the rule "Policy gate (Req 4.6)" and register rows M1, M5 and M22
- `conductor/tracks/requirements-check_20261122/review.md`, finding F16 and the owner's disposition of 2026-11-24
- [readings/](./readings/README.md): the two readings of 2026-12-09, raw
- Upstream, read on 2026-12-09: the release notes of Kyverno 1.20.0; kyverno/kyverno pull request 17553; the migration guide and the two policy-type pages of kyverno/website; the CRD files under `config/crds/policies.kyverno.io/` at tags v1.16.0 to v1.20.0; `kyverno/policies`, folder `pod-security-vpol`, at commit 16957b00faccdec146dc85a6c62a6b27799ba912; `pkg/pss/evaluate.go` of Kyverno at tags v1.19.2 and v1.20.0; kyverno/kyverno issues 17639 and 18233
- `conductor/workflow.md`, principles 1 to 5
