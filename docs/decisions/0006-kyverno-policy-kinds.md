# ADR 0006: The published policies in the kinds Kyverno 1.20 runs

Date: 2026-12-15 · Status: **accepted** (measured 2026-12-15, offline and in spike run 49596694605; phase 1's pull request #537 merged 2026-12-15 as ac3d0c6; the owner's answers to the three points put below, all three A, given on 2026-12-15) · Requirements: Req 4.6, 4.2, 4.3, 2.23, 2.24, 2.28, 7.8, 7.9, 7.13, 7.14; conductor track `kyverno-policy-kinds_20261209`, task 22.2 · Settles nothing of register row M5's date or cosign's major

## Context

Kyverno is the tool that checks this catalogue's charts (the chart gate in `chart.yml`) and its released images (the daily admission proof, `scripts/verify-catalogue.sh` in the rescan) against the four policies under `policies/`. All four are of the kind `kyverno.io/v1` `ClusterPolicy`. Kyverno 1.20.0 (2026-11-12) runs none of that kind, from its command line or in a cluster, and Renovate's bump #411 waits on it. The newer kinds of `policies.kyverno.io/v1`, `ValidatingPolicy` and `ImageValidatingPolicy`, write each rule as an expression in CEL (the Common Expression Language that Kubernetes' own admission policies use). The owner decided on 2026-12-09 to migrate now, on today's pin 1.19.2, which runs both kinds, and to move the pin last.

The track's spec left four questions to the owner, each drafted to a recommendation. The owner answered the first on 2026-12-09, on pull request #506 before its merge. #506 merged on 2026-12-09 (531b4df) with no other answer, so questions 2 to 4 stand as drafted: the plan reads "the owner's answers to the open questions or none, which means as drafted". Phase 1 was to measure what each answer rests on before any policy changes its kind (FR-1), as task 18.2 measured the provenance verifier before ADR 0005.

## What the measurement showed

The record, with every command or the index of commands, every table and what was not measured, is [`data/kyverno-policy-kinds-2026-12-15.md`](../../data/kyverno-policy-kinds-2026-12-15.md). Offline: every Kyverno call in a container without network, from main 94f63b7, under the pinned 1.19.2 and the newest 1.20 release, 1.20.0, and under 1.18.2 where the manual needs it. In Actions: spike run 49596694605 on #401's branch, keyless, on the catalogue's own digests.

| Question | Measured |
|---|---|
| Do the two gate policies keep their verdicts in the new kind? | Yes, every input under 1.19.2 and 1.20.0: 11 fixtures, 4 extra probes, the 6 Deployments of the four charts, two charts broken by one line. One difference on purpose: a foreign image in `ephemeralContainers` passes today and fails with the three lists open question 3 drafts |
| Does a policy that matches Pods reach a Deployment's pod template from the command line? | Yes, with no field written, under 1.18.2, 1.19.2 and 1.20.0 (Kyverno's generation of the check for pod controllers is on by default): Deployment, StatefulSet, DaemonSet, ReplicaSet, Job, CronJob, not ReplicationController. Written `autogen.podControllers.enabled: false`, 1.19.2 skips the whole file |
| Old and new kinds in one call, the state between two pull requests | Under 1.19.2 every (policy, resource) keeps the verdict that policy gives alone, with one, two or three policies changed. 1.20.0 refuses any call that still holds an old file, at load, exit 1 |
| The carried set beside today's built-in check | The same verdict on the 11 fixtures, the 4 charts, the 4 extra probes and 45 of 47 pods built to break one control each, under 1.18.2, 1.19.2 and 1.20.0; each refusal names the control's policy. The two that differ run in their own user namespace |
| The carried set's shapes | A folder, one file, upstream's tree and a folder with record files beside the policies give identical verdicts in `kyverno apply` and `kyverno test` |
| The self-test's manifest in the new form | A row needs `policy`, `resources` and `result`; 56 of 56 under 1.18.2, 1.19.2 and 1.20.0. `rule` and `kind` are ignored, and a row for a resource that is not in the file is checked against every resource |
| The image kind on the catalogue, in Actions | Under 1.19.2 and 1.20.0 the report rendering admitted all 35 tag-referenced digests and refused the control, as today's policy did in the same run; the `required` rendering admitted hardened-app `de937d87` (released with provenance) and refused `c559928e` (released before) |
| The image kind's mechanics, offline with keys | Every demand of 2.23 and 2.28 is expressible and held on cosign v3 bundles; v2 signatures are read; v2 attestations were refused offline only for want of a transparency-log entry, which the catalogue's carry. `scripts/verify-catalogue.sh` reads its report unchanged |
| A v2 and a v3 signature under one image-kind policy | Across digests yes, with no type switch. Within one digest no: any v3 bundle hides the v2 layout, and in bundle mode any bundle of the releaser counts as the signature |

## The four open questions

1. **The restricted standard without the built-in check** (answered by the owner on 2026-12-09): Kyverno's nineteen published policies, `kyverno/policies` folder `pod-security-vpol` at `16957b00faccdec146dc85a6c62a6b27799ba912`, carried unedited, each file held to its checksum (Req 7.14).
   - **Measured:** the same verdict as the built-in check on every fixture, every chart and 45 of 47 probe pods, under 1.18.2, 1.19.2 and 1.20.0. The two pods that differ are point (a) below.
   - The second difference the spec expected, the host-probe control Kubernetes added in v1.34, is not one: Kyverno 1.19.2's built-in check at "restricted v1.32" applies it already, and the v1.35 `procMount` check too, because it runs a check from that check's first version even when the pinned version is older (`pkg/pss/evaluate.go`, lines 32 to 38 at v1.19.2). Today's gate never held exactly v1.32; the correction FR-7 plans for the amendment note of 2026-12-02 says so.
   - The shape the spec left to this ADR is point (b) below.
2. **One switch or two kinds for a while** (as drafted: one switch). Each file changes kind in place, and the manual names the last commit that holds the old kind.
   - **Measured:** the switch can go one policy per pull request. Under the pin a mixed call gives every policy its own verdict, so main holds both kinds between two pull requests without a wrong verdict.
   - Old files kept beside new ones would not serve a consumer on 1.20: 1.20.0 refuses any call that holds one old file.
   - For the manual: the new kinds are served from Kyverno 1.17.0 on (upstream's CRD files, read 2026-12-09); the command line of 1.18.2 runs the new gate policies, the carried set and the new manifest with the pin's verdicts; upstream names 1.19.1 as the minimum of sixteen of the nineteen carried files, for exceptions in a cluster, which the command line does not show.
3. **The registry rule's reach** (as drafted: containers, init containers and ephemeral containers, as the digest rule).
   - **Measured:** exactly one verdict changes, a foreign image in `ephemeralContainers` alone, which passes today and fails with three lists. The four charts pass with two lists and with three. Phase 3 holds the change with its fixture (task 3.4).
4. **cosign v3 and register row M5** (as drafted: phase 1 reads whether the image kind admits a v2 and a v3 signature in one policy, and M5's condition is reworded from that).
   - **Measured:** across digests yes, with no `type` switch: the policy that admits the catalogue's v2 digests also admits a digest signed with v3. Within one digest no, in a way M5 has to name: point (c) below.

## Put to the owner by this measurement

Three points, each answered with one letter, for example "a: A, b: A, c: A". Each recommendation is the drafted one. Phase 4 waits for (a) and (b), phase 5 for (c).

### (a) The user-namespace difference of the carried set

**What happened.** Probe pod `pss-userns-root` is the restricted-compliant test pod with `hostUsers: false`, no `runAsNonRoot` and `runAsUser: 0`. With `hostUsers: false` the pod runs in its own user namespace, where UID 0 inside the pod is an unprivileged UID on the node. Today's built-in check refuses it (controls `runAsNonRoot` and `runAsUser`); the carried set passes it, 19 of 19, under 1.18.2, 1.19.2 and 1.20.0. `pss-userns-nonroot-unset`, without `runAsNonRoot` only, the same. This is the standard's own rule since Kubernetes v1.35, which the set follows and the built-in check pinned at v1.32 does not. No chart and no fixture sets `hostUsers`, so no verdict of the gate changes today.

**A made-up example, run through each option:** a chart update sets `hostUsers: false` and runs its container as UID 0.

| Option | That chart at the gate | Cost |
|---|---|---|
| **A. Accept** the difference as the standard's rule (drafted) | passes; the note and the manual name the difference | nothing to build; the manual says that a pod in its own user namespace may run as UID 0, and that the isolation is the cluster's (its nodes must support user namespaces) |
| **B. Reopen open question 1**, and keep today's verdict with a policy of this repository's own beside the set: non-root also in a user namespace | fails, naming this repository's policy | this repository's own CEL text again, which the answer of 2026-12-09 avoided; a rule stricter than the standard; one more policy, fixture and self-test row in phase 4 |
| **C. Keep today's state:** the built-in check stays and the pin is held at 1.19 (the other choice of 2026-12-09) | fails, naming `require-nonroot` | the restricted standard stays in a kind 1.20 does not run, so #411 stays open and a consumer on Kyverno 1.20 cannot install that file; it reverses the owner's decision of 2026-12-09 for this policy |

**The owner's answer, 2026-12-15: A.** **Recommendation: A.** The point of the carried set is the standard as Kubernetes publishes it; running in a user namespace is more isolation, not less; FR-7 named this difference before it was measured.

### (b) The carried set's shape

**What happened.** Run `t15-broken-folder-1.19.2`: one of the nineteen files given an unknown field, `spec.someFutureField: true`, as a field of a newer Kyverno would be. `kyverno apply` with the folder over the fixtures printed "Applying 0 policy rule(s)" with every count 0 and exited 0: the whole set dropped, without a word below verbosity 3. With the set as one file, the same. With the nineteen files listed one by one, only the broken file dropped: 18 applied, exit 1 as the fixtures still fail. `kyverno test` stopped with exit 1, naming the file (measured with the folder and with a single policy file). The chart gate reads only `kyverno apply`'s exit status; the self-test, `kyverno test`, runs on every pull request in the required job "yamllint, pin lint, policy tests". In every other run all shapes gave the same verdicts.

**An example, run through each option:** upstream's next commit changes `disallow-host-probes.yaml` and adds a field the pinned Kyverno cannot parse, and the carried set is moved to that commit.

| Option | The move's diff | The chart gate on that pull request | The self-test on that pull request |
|---|---|---|---|
| **A. A folder** `policies/<name>/`: the nineteen files byte for byte as upstream holds them, the record of their source, one checksum per file; the gate's call names the folder (drafted) | one changed file, its checksum equal to upstream's file | drops all nineteen, green | red, naming the file |
| **B. One file** under today's name, `policies/require-nonroot.yaml`, the nineteen joined | one changed region in a file of this repository's making | drops all nineteen, green | red, naming the file |
| **C. A folder as A, and the gate's call lists the nineteen files one by one** | as A | drops that one file, still evaluates eighteen | red (not run in this shape; the same loader as A) |

Costs:

- **A** relies on the self-test for this case, which is required and runs on every pull request. FR-17's check holds each file to upstream's text, and a file upstream adds is applied by the folder argument as soon as it is carried.
- **B** keeps today's file name, so `chart.yml`, three check lines of the conventions and the manual keep their path. But no file equals upstream's, so FR-17's checksum holds a text of this repository's making, and a reviewer compares it with upstream by splitting it first.
- **C** keeps eighteen controls at the gate when one file breaks. But `chart.yml` carries nineteen paths, and a file upstream adds is not applied until someone adds its path, without a word.
- Keeping today's file with the built-in check is not a shape of the carried set; it is option C of point (a).

**The owner's answer, 2026-12-15: A.** **Recommendation: A.** The case that hurts A hurts B the same way, and the required self-test turns red on the same pull request; C trades that loud failure for a quiet gap when upstream adds a policy.

### (c) Open question 4 and register row M5

**Today.** Register row M5 keeps cosign on v2 until its review on 2027-03-01. One of its three conditions for a move to v3 is "the admission policy moves to `type: SigstoreBundle` with a plan for the digests signed with v2"; `type: SigstoreBundle` is a field of the old kind, which phase 5 retires.

**What happened**, offline with keys (task 1.6; cosign v3 keeps each signature or attestation as one Sigstore bundle):

- One image-kind policy admitted a digest signed with v2 (`full`, the signature demand) and one signed with v3 (`v3-full`, the whole policy), with no `type` switch.
- `mix-v2sig-v3att`, signed and SBOM-attested with v2, its OpenVEX added with v3, was refused: "required predicate type https://spdx.dev/Document not found, found [https://openvex.dev/ns]". Once a digest carries any v3 bundle, the image kind reads bundles only, and its v2 SBOM is invisible.
- `v3-attested-unsigned`, never signed, its SBOM and OpenVEX attested by the releaser with v3, was admitted by the whole policy: in bundle mode any bundle of the releaser counts as the signature. cosign 3.1.6's own `cosign verify` refuses it, "no matching signatures exist". `v3-sig-k3`, signed by a stranger, the same.
- Today no catalogue digest carries a v3 bundle: on 2026-12-15 the six repositories hold 1,233 `.sig` and 775 `.att` tags and no bare `sha256-<hex>` tag, where v3 would keep its bundles, and their v2 digests are all admitted (task 1.7). So this matters only when the catalogue moves to cosign v3.

**A made-up example, run through each option:** on a day after 2027-03-01 the rescan's re-attestation, which writes a fresh OpenVEX document onto a published digest whenever its compile differs from the attested one (ADR 0004), moves to cosign v3 before the release does.

| Option | That day | Cost |
|---|---|---|
| **A. Reword M5's condition now from the measurement** (drafted): in phase 5's dated note at M5, the condition reads that the image-kind policy reads both layouts across digests (measured 2026-12-15), and that the move needs a plan for a v2 digest that gains a v3 bundle, whose v2 attestations the image kind then no longer reads, and for the signature demand in bundle mode, where any bundle of the releaser counts; the review date stays 2027-03-01 | the reviewer on 2027-03-01 reads both findings in M5 and plans the move with them, for example all of a digest's items in one layout | one dated note and one changed condition in phase 5 (plan task 5.6 holds it already); no behaviour changes |
| **B. Leave M5 for its date** | M5 still names `type: SigstoreBundle`, which no policy here has after phase 5; a reviewer who does not find this note lets the move go, and the next daily proof refuses each re-attested v2 digest, its v2 SBOM unread | nothing now; the findings live in the note only |
| **C. A, and report the bundle-mode signature finding upstream now** (an issue on kyverno/kyverno: `verifyImageSignatures` counts an attestation bundle as a signature) | as A, and Kyverno's maintainers know of it; a fix upstream may remove the second plan item before 2027 | as A, plus an issue in another project's tracker, which is the owner's act |

**The owner's answer, 2026-12-15: A.** **Recommendation: A.** Neither finding bites before the catalogue writes a v3 bundle, and M5 is where that move is decided; the upstream report of C can follow when the move is planned.

## Consequences

- **Phases 2 and 3 write `ValidatingPolicy` files with no `autogen` field.** The default reaches every pod controller the charts render; `enabled: false` is the field to avoid while the pin is 1.19.
- **The self-test's rows name a policy, its resources and a result.** Each RED step's proof for FR-7 is a row that fails "Not found" with its policy's file left out of the call; a RED commit holds its fixture with its row, and the row is read in the test's table, because a row for a missing resource is checked against every resource.
- **The image kind's shape for phase 5 (FR-8, FR-9):** one named attestor per role, each with `cosign.ctlog.url` from `verification.rekor` (Req 7.13 in the new shape); "any one identity" as one call with a list of attestors and `> 0`; the five provenance expectations as comparisons on `extractPayload(...).predicate.<path>`; `webhookConfiguration.timeoutSeconds`, `evaluation.background.enabled: false` and `matchImageReferences[].glob` for today's three fields.
- **The daily proof needs no change for the new report.** `scripts/verify-catalogue.sh` read the image kind's report right in a replay; its flags are accepted; one call per digest stays.
- **FR-12's condition held on 2026-12-15** (run 49596694605: no digest refused). Phase 5 runs it again with the shipped rendering (task 5.5).
- **The pin can move once every old file is gone:** 1.20.0 gave every new-kind policy measured the pin's verdicts.
- **ADR 0005 gains a dated note in phase 5:** the 2.28 rule, measured in the old kind on 2026-11-11, is measured in the image kind by run 49596694605.

## Not decided here

- Whether `cosign.ctlog.url` is the log address the image kind contacts in keyless mode: the run named the public log, which is also the one of Sigstore's trust root, so it cannot tell them apart.
- Admission in a cluster, for either kind: out of the track's scope.
- Which of the 35 tag-referenced digests belong to the legacy stratum signed at the index only: the run records no release dates; all 35 were admitted.
- `scripts/verify-catalogue.sh` crashes with an `IndexError` when a digest is refused and cosign is not on the PATH (the note's side findings). Outside this track; it fails closed, and the rescan installs cosign before the proof. It goes to the owner as an open item.
