# The four policies measured in Kyverno's current kinds (2026-12-15)

Phase 1 of conductor track `kyverno-policy-kinds_20261209` (task 22.2), the owner's go of 2026-12-15: what phases 2 to 6 rest on, measured before any published policy changes its kind (FR-1 of the track's [spec](../conductor/tracks/kyverno-policy-kinds_20261209/spec.md)). The decisions it settles, and the three points it puts to the owner, are in [ADR 0006](../docs/decisions/0006-kyverno-policy-kinds.md). A dated record, not kept current.

**Where it ran.**

- **Offline, tasks 1.1 to 1.6:** every Kyverno call in a container started with `docker run --network none`, on 2026-12-15, from a snapshot of `origin/main` at `94f63b7e5cac72a802af5dadc6d8e34ae10209f0`. Task 1.6 ran a local registry inside such a container, with three throwaway cosign key pairs in place of the keyless identities, because a keyless check needs Sigstore's trust root, which the devcontainer's firewall blocks.
- **In GitHub Actions, task 1.7:** run 49596694605 on 2026-12-15, on branch `slsa-spike` of pull request #401 (never merged), head `709c7b9`; keyless, against ghcr.io and Sigstore's public trust root. Read through its jobs' annotations (the notices a job posts on its check run), because the hosts of a run's logs and artifacts are not reachable from the devcontainer.
- **One read with network from the devcontainer:** the tag lists of the six catalogue repositories, `crane ls` at 2026-12-15 17:10Z, read-only (task 1.6, finding 6).

**Where the commands and the raw outputs lie.** Not in this repository. They are in the scratch folder `/workspace/tmp/dhc-kyverno-phase1-20261215/` of the devcontainer the measurement ran in, a working folder that is neither backed up nor shared. Its file `commands.md` (sha256 `da2811b4b2e55d38dc1ab7408a36a9d4cbd30956345ce8dfeac9d03c934626f8`) is the index of every offline run: 686 runs, each with its run id, its exact command line and its exit status (267 single Kyverno calls under `runs/` and 419 steps of task 1.6 under `i16/out/`), and the command of each of task 1.6's 8 containers. Each run's stdout, stderr and exit status lie beside its command: `runs/<id>.out`, `.err`, `.exit`, and `i16/out/<id>.out`, `.err`, `.exit`. Every run id in this note is an entry of that index. The scripts that issued the runs are quoted verbatim in the appendix, so every command can be made again from this note alone. Task 1.7's annotations are saved in the same folder, one JSON file per job under `v17/run-49596694605/` (checksums in task 1.7), and stay readable on GitHub through the check-run API under the job ids given there; its workflow and scratch policies are on branch `slsa-spike` at `709c7b9`.

**Paths.** A path in backticks is relative to that scratch folder, with two exceptions: `tree/` is the snapshot of main at 94f63b7, and every `scripts/` path names this repository's script except the scratch folder's own, which are `scripts/run.sh`, `run16.sh`, `inner16.sh`, `batch-*.sh`, `replay-vc.sh`, `table*.py`, `verdicts.py`, `compare14.py`, `compare15shapes.py`, `gen-pss-probes.py`, `gen16.py` and `render-note.py` (no name this repository's `scripts/` holds).

## The answer first

**Yes: each of the four policies can change kind on today's pin, as the spec says.** Nothing measured stops the plan. Three points go to the owner before the phases that rest on them (ADR 0006, "Put to the owner by this measurement").

- **`require-image-digest`:** the new kind gives every input the verdict the old kind gives it, under 1.19.2 and under 1.20.0: 11 fixtures, 4 extra probes, the 6 Deployments of the four charts, and two charts changed by one line (one breaks this rule, the other the registry rule).
- **`restrict-registries`:** the same, with one difference on purpose. A foreign image in `ephemeralContainers` (the containers a user attaches to a running pod for debugging) passes today and fails in the new kind, because the new text reads all three container lists (open question 3 as drafted). Written with two lists, the new kind gives exactly today's verdicts.
- **The restricted standard (`require-nonroot`'s subject):** upstream's nineteen policies, carried unedited at `kyverno/policies` commit `16957b00`, give the same verdict as today's built-in check on the 11 fixtures, the 4 charts and 45 of 47 probe pods. The two pods that differ show the first known difference: a pod in its own user namespace (`hostUsers: false`, where UID 0 inside the pod is not UID 0 on the node) without `runAsNonRoot`, or running as UID 0, fails today and passes the carried set. **The second "known" difference is not one:** today's built-in check already refuses a host in a probe, although it is pinned at v1.32, because Kyverno 1.19.2 applies a check whose first version is newer than the pin (its `pkg/pss/evaluate.go`, line 32).
- **Deployments:** a new-kind policy that matches only Pods reaches a Deployment's pod template from the command line, with no field written, under 1.18.2, 1.19.2 and 1.20.0 (Kyverno's "autogen", its generation of the same check for pod controllers, is on by default). So the chart gate evaluates each chart's Deployments: each one appears in the report with its verdict.
- **Old and new kinds in one call:** under 1.19.2 the chart gate's call with one, two or three policies changed gives each (policy, resource) the verdict that policy gives alone. 1.20.0 refuses any call that still holds an old file, at load, with exit 1.
- **The image kind (`ImageValidatingPolicy`) on the catalogue itself, in Actions (task 1.7):** under 1.19.2 and under 1.20.0 alike, its report rendering and its signature-only rendering admitted all 35 tag-referenced digests of the day and refused the declared control ("the image carries no signature from the releaser (Req 2.23)"; 1.20.0 adds "no signatures found"), exactly as today's old-kind policy did in the same run under 1.19.2. Its `required` rendering admitted the digest released with provenance (hardened-app `de937d87`) and refused the one released before the provenance steps (`c559928e`). So the new kind refuses no digest the daily proof admits today (FR-12), and the offline refusal of cosign v2 attestations in task 1.6 does not hold for the catalogue's real attestations, which carry Rekor entries (Rekor is Sigstore's public transparency log).
- **The image kind's mechanics, offline (task 1.6):** it expresses every demand of criterion 2.23 and of the provenance rule (2.28), and holds them on cosign v3 bundles (v3 stores each signature or attestation as one Sigstore bundle): a signature, the SBOM from the releaser alone, the OpenVEX from either of two attestors, an empty OpenVEX document admitted, five fields of the provenance payload. `scripts/verify-catalogue.sh` reads its report unchanged. On cosign v2's layout it read the signature, and refused every key-signed attestation made offline, for want of a verified transparency-log entry; task 1.7 answers that for the catalogue's keyless attestations.

**Four hazards measured on the way**, each with its example in "The hazards found" below:

1. `kyverno apply` skips a policy file it cannot parse, says nothing below verbosity 3, and exits 0 ("Applying 0 policy rule(s)"). Given a folder, one such file drops every policy in the folder. `kyverno test` fails closed on the same file. So the self-test guards the carried set; the chart gate alone does not. Old and new kinds alike. (1.2, 1.5)
2. In `kyverno test`, a row that names a resource absent from the resources file is checked against every resource the policy evaluated, and passes if they all have the expected result. Old and new kinds alike. (1.3)
3. In `kyverno test`, the `rule` and `kind` fields of a row are ignored for a new-kind policy: a row naming today's rule `check-image-digest`, on a Pod or on a Deployment, still passes. (1.3)
4. The image kind reports `pass` for a Pod whose image lies outside its `matchImageReferences`; the old kind prints no report at all for it. (1.6)

**What this puts to the owner** (ADR 0006 puts each with its options, costs and a recommendation):

- **(a) FR-7, the user-namespace difference** (1.5): accept it as the standard's own rule since Kubernetes v1.35, or reopen open question 1. The set is unedited, so it is not patched.
- **(b) The carried set's shape** (1.5): a folder, one file, or the nineteen files listed one by one. A folder and one file give identical verdicts in `apply` and `test`; hazard 1 drops all nineteen with either, and only the broken file with a list.
- **(c) Open question 4 and register row M5** (1.6): one image-kind policy admits a v2-signed digest and a v3-signed one with no `type` switch; but a digest that carries any v3 bundle is read as bundles only, and in bundle mode any bundle from the releaser counts as its "signature", an attestation included. Today no catalogue digest carries a v3 bundle.

## Setup

### Snapshot, tools and their checksums

| What | Version | From | sha256 | Checked against |
|---|---|---|---|---|
| repository | `origin/main` `94f63b7` (2026-12-15 16:16 +0100, #533) | `git archive` into `tree/` after a fetch | | |
| Kyverno CLI | 1.19.2 (the pin) | `tree/scripts/install-tool.sh kyverno bin/k1.19.2` | `357eaf1df8bc24ddd5a73979fadeaae6a032e8710f11af264229756e4956bf4a` (archive) | the pin in `install-tool.sh`, "sha256 verified" |
| Kyverno CLI | 1.20.0, the newest 1.20 release on 2026-12-15 (published 2026-11-12; the API lists no 1.20.1) | `kyverno-cli_v1.20.0_linux_x86_64.tar.gz` from the GitHub release | `06b8f3ca7b5626473be8fb4d343ad54ab84e317142766f72420e7d44b80942e2` | the release's `checksums.txt` (`sha256sum -c`: OK), the GitHub API's asset digest, and the value #411 reports (measured 2026-12-09): all four equal |
| Kyverno CLI | 1.18.2 | the GitHub release, same asset name | `cb2feb8356149fd2fe774c894ccf0969f4a60a83867dd913af724f74ffbbc18b` | `checksums.txt` (OK) and the API digest |
| helm | 4.3.2 (the pin) | `install-tool.sh helm` | `d1c0278d46beab79582d7e50f5b3dc206944ba8e577cde618513fd07daa53983` | the pin |
| cosign | 2.6.5 (the pin) | `install-tool.sh cosign` | `c3b4f5410e608af03a5eb0aaac84a4313d8da131248e08ff1759ac70c79d1644` | the pin |
| cosign | 3.1.6, the newest v3 (2026-11-25) | `cosign-linux-amd64` from the GitHub release | `318a99ade4156a0c4113aa983b46c0a0830fa7896a096c63121ee47b610a94c6` | `cosign_checksums.txt` (OK) and the API digest |
| crane | 0.22.1 (the pin) | `install-tool.sh crane` | `0ab7a1d6932a213aed964ce97666c3077fe691c8606413674a8b3e0b9ec4cda0` | the pin |
| registry | distribution 3.0.0 | the binary copied out of `ghcr.io/distribution/distribution@sha256:4ba3adf47f5c866e9a29288c758c5328ef03396cb8f5f6454463655fa8bc83e2`, the image of 2026-12-05 | | |
| container | alpine | `alpine@sha256:5b10f432ef3da1b8d4c7eb6c487f2f5a8f096bc91145e68878dd4a5019afde11` | | |
| upstream set | `kyverno/policies` `16957b00faccdec146dc85a6c62a6b27799ba912` (2026-11-03), folder `pod-security-vpol`, Apache-2.0 | `git archive` of that commit | the 19 files: `pol/carried-flat.sha256` | byte-equal to the 19 copies of 2026-12-09; the folder's tree object `8734450796a0` is the same at upstream's `main` (`39ad3ceb`, 2026-11-27) and at its `release-1.20` branch, so this commit is the folder as upstream serves it today. Upstream's `release-1.19` branch holds an older set in `v1alpha1`, not this one |

The Kyverno binaries embed Kyverno's fork of Kubernetes' Pod Security checker (`go version -m`): 1.18.2 `github.com/kyverno/pod-security-admission` `v0.0.0-20251031094455-46f20778634f` (for `k8s.io/pod-security-admission v0.34.1`), 1.19.2 `v0.0.0-20261015135348-40bb0fb141a9` (for `v0.36.2`), 1.20.0 the same fork as 1.18.2 (for `v0.37.1`; read on 2026-12-09: 1.20.0's `pkg/pss` holds utilities only, so no policy reaches it).

**Task 1.7, on the runner** (ubuntu-24.04): Kyverno 1.19.2 and crane 0.22.1 through this repository's `scripts/install-tool.sh` at the pins above; Kyverno 1.20.0 fetched from its release and checked against the sha256 above before it is unpacked; each Kyverno checked by `kyverno version` before use.

### How every run was made

Every offline Kyverno call is one `docker run --rm --network none` of the alpine image above, with the scratch folder mounted read-only at `/m` as the working directory and the CLI of the named version at `/k`. `scripts/run.sh <id> <version> <args>` makes the call and keeps the exact docker command in `runs/<id>.cmd`, stdout in `.out`, stderr in `.err`, the exit status in `.exit`. Task 1.6 runs inside one such container per round (`scripts/run16.sh` and `scripts/inner16.sh`): the registry binary on `127.0.0.1:5000`, crane, cosign and Kyverno together, still with `--network none`; each step is kept the same way under `i16/out/`. `commands.md` lists every run id with its exact command and exit status (see "Where the commands and the raw outputs lie" above). The batch scripts that issued them are in the appendix. Network was used only before the offline runs: to fetch the binaries, the upstream set, and the three adapted charts that `scripts/render-chart.sh` pulls. How task 1.7 ran is in its own section.

### Inputs

- **The eleven fixtures:** `tree/policies/tests/resources.yaml` as on main (9 Pods, 2 Deployments).
- **Four extra probes** (`fx/extra-gate.yaml`): `foreign-ephemeral-pod` (a foreign image in `ephemeralContainers` only), `tag-ephemeral-pod` (a tag-only image there), `foreign-registry-deployment` and `escalation-deployment` (FR-4's two new failing Deployments, each breaking one policy alone).
- **The four charts as the gate renders them:** `scripts/render-chart.sh chart/<name>/` from the snapshot with the pinned helm 4.3.2 first on `PATH`, each adapted chart's archive checked against its `upstream.sha256` by the script (exit 0 for all four). Renders: `charts/<name>.yaml`; their pod-bearing kinds are six Deployments (cert-manager 3, grafana 1, hardened-app 1, valkey 1) and nothing else.
- **Two charts broken by one line** (`fx/neg-*.yaml`): hardened-app's image without its digest, grafana's image moved to `docker.io/grafana/grafana`. The shape of FR-5's and FR-6's live refusals.
- **47 probe pods for the restricted standard** (`fx/pss-probes.yaml`, written by `scripts/gen-pss-probes.py`): the restricted-compliant `good-pod` with one change each; the list with each probe's control is in 1.5.
- **Checksums** of every input and scratch policy: `inputs.sha256`.

## Task 1.1: the three gate policies in the new kind

The two policies written in scratch, once each. They are not the shipped ones; phases 2 and 3 write those test first.

`pol/new/require-image-digest.yaml`:

```yaml
# SCRATCH (phase 1 measurement, 2026-12-15): require-image-digest written in
# the new kind. Not the shipped policy; phase 2 writes that one test first.
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: require-image-digest
  annotations:
    policies.kyverno.io/title: Require Image Digest
    policies.kyverno.io/category: dhc-supply-chain
    policies.kyverno.io/description: >-
      A tag is a mutable pointer, a digest is content. Every image reference
      in this catalogue is pinned by sha256 digest (Req 1.2, 4.2); tag-only
      references are rejected, and so is anything after the @sha256: that is
      not a 64-character hex digest.
spec:
  validationActions: [Deny]
  evaluation:
    background:
      enabled: false
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  variables:
    - name: containers
      expression: >-
        object.spec.containers +
        object.spec.?initContainers.orValue([]) +
        object.spec.?ephemeralContainers.orValue([])
  validations:
    - expression: >-
        variables.containers.all(c, c.image.matches('^[^@]+@sha256:[a-f0-9]{64}$'))
      message: >-
        Image references require a resolved sha256 digest
        (repo@sha256:<64 hex>); tag-only and placeholder references are
        rejected (Req 1.2, 4.2).
```

`pol/new/restrict-registries.yaml`:

```yaml
# SCRATCH (phase 1 measurement, 2026-12-15): restrict-registries as
# scripts/render-verification.sh would render it in the new kind from
# verification.registry = ghcr.io/mm-weber/dhc. The glob "ghcr.io/mm-weber/dhc/*"
# becomes a prefix test; the three container lists as open question 3 drafts.
apiVersion: policies.kyverno.io/v1
kind: ValidatingPolicy
metadata:
  name: restrict-registries
  annotations:
    policies.kyverno.io/title: Restrict Registries
    policies.kyverno.io/category: dhc-supply-chain
    policies.kyverno.io/description: >-
      Workloads run only images from this catalogue's declared registry
      namespace ghcr.io/mm-weber/dhc (Req 4.2). Anything else (upstream defaults,
      docker.io, unqualified references) is rejected at the gate.
spec:
  validationActions: [Deny]
  evaluation:
    background:
      enabled: false
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  variables:
    - name: containers
      expression: >-
        object.spec.containers +
        object.spec.?initContainers.orValue([]) +
        object.spec.?ephemeralContainers.orValue([])
  validations:
    - expression: >-
        variables.containers.all(c, c.image.startsWith('ghcr.io/mm-weber/dhc/'))
      message: >-
        Only images from ghcr.io/mm-weber/dhc are allowed (Req 4.2).
```

The registry glob `ghcr.io/mm-weber/dhc/*` becomes `startsWith('ghcr.io/mm-weber/dhc/')`, which accepts the same strings (Kyverno's `*` matches `/` too). `pol/restrict-registries-two-lists.yaml` is the same file reading `containers` and `initContainers` only, today's reach. `require-nonroot`'s subject is the carried set, measured in 1.5.

**Commands.** `scripts/batch-11.sh` and `scripts/batch-11b.sh` (appendix): one `kyverno apply <policy> --resource <input> -p --output-format json` per policy, input and version, old kind under 1.19.2, new kind under 1.19.2 and 1.20.0. The tables are written by `scripts/table.py` from those reports; a cell is the verdict and, where the report names one, the rule (1.20.0 names every new-kind result `validation`; 1.19.2 names none).

### `require-image-digest`

**Input: fixtures**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/good-deployment | pass (autogen-check-image-digest) | pass | pass (validation) |
| Deployment/placeholder-deployment | fail (autogen-check-image-digest) | fail | fail (validation) |
| Pod/container-root-pod | pass (check-image-digest) | pass | pass (validation) |
| Pod/escalation-pod | pass (check-image-digest) | pass | pass (validation) |
| Pod/foreign-registry-pod | pass (check-image-digest) | pass | pass (validation) |
| Pod/good-pod | pass (check-image-digest) | pass | pass (validation) |
| Pod/placeholder-digest-pod | fail (check-image-digest) | fail | fail (validation) |
| Pod/placeholder-init-pod | fail (check-image-digest) | fail | fail (validation) |
| Pod/root-pod | pass (check-image-digest) | pass | pass (validation) |
| Pod/short-digest-pod | fail (check-image-digest) | fail | fail (validation) |
| Pod/tag-pod | fail (check-image-digest) | fail | fail (validation) |
| exit status | 1 | 1 | 1 |
| run ids | `t11-digest-old-fixtures-1.19.2` | `t11-digest-new-fixtures-1.19.2` | `t11-digest-new-fixtures-1.20.0` |

**Input: extra**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/escalation-deployment | pass (autogen-check-image-digest) | pass | pass (validation) |
| Deployment/foreign-registry-deployment | pass (autogen-check-image-digest) | pass | pass (validation) |
| Pod/foreign-ephemeral-pod | pass (check-image-digest) | pass | pass (validation) |
| Pod/tag-ephemeral-pod | fail (check-image-digest) | fail | fail (validation) |
| exit status | 1 | 1 | 1 |
| run ids | `t11-digest-old-extra-1.19.2` | `t11-digest-new-extra-1.19.2` | `t11-digest-new-extra-1.20.0` |

**Input: cert-manager**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/dhc-cert-manager | pass (autogen-check-image-digest) | pass | pass (validation) |
| Deployment/dhc-cert-manager-cainjector | pass (autogen-check-image-digest) | pass | pass (validation) |
| Deployment/dhc-cert-manager-webhook | pass (autogen-check-image-digest) | pass | pass (validation) |
| exit status | 0 | 0 | 0 |
| run ids | `t11-digest-old-cert-manager-1.19.2` | `t11-digest-new-cert-manager-1.19.2` | `t11-digest-new-cert-manager-1.20.0` |

**Input: grafana**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/dhc-grafana | pass (autogen-check-image-digest) | pass | pass (validation) |
| exit status | 0 | 0 | 0 |
| run ids | `t11-digest-old-grafana-1.19.2` | `t11-digest-new-grafana-1.19.2` | `t11-digest-new-grafana-1.20.0` |

**Input: hardened-app**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/hardened-app | pass (autogen-check-image-digest) | pass | pass (validation) |
| exit status | 0 | 0 | 0 |
| run ids | `t11-digest-old-hardened-app-1.19.2` | `t11-digest-new-hardened-app-1.19.2` | `t11-digest-new-hardened-app-1.20.0` |

**Input: valkey**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/dhc-valkey | pass (autogen-check-image-digest) | pass | pass (validation) |
| exit status | 0 | 0 | 0 |
| run ids | `t11-digest-old-valkey-1.19.2` | `t11-digest-new-valkey-1.19.2` | `t11-digest-new-valkey-1.20.0` |

**Input: neg-hardened-app-tag**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/hardened-app | fail (autogen-check-image-digest) | fail | fail (validation) |
| exit status | 1 | 1 | 1 |
| run ids | `t11-digest-old-neg-hardened-app-tag-1.19.2` | `t11-digest-new-neg-hardened-app-tag-1.19.2` | `t11-digest-new-neg-hardened-app-tag-1.20.0` |

**Input: neg-grafana-foreign**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/dhc-grafana | pass (autogen-check-image-digest) | pass | pass (validation) |
| exit status | 0 | 0 | 0 |
| run ids | `t11-digest-old-neg-grafana-foreign-1.19.2` | `t11-digest-new-neg-grafana-foreign-1.19.2` | `t11-digest-new-neg-grafana-foreign-1.20.0` |

**Result:** the same verdict for every input in all three columns.

### `restrict-registries`

**Input: fixtures**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 | new kind, two lists, 1.19.2 |
|---|---|---|---|---|
| Deployment/good-deployment | pass (autogen-check-registry) | pass | pass (validation) | pass |
| Deployment/placeholder-deployment | pass (autogen-check-registry) | pass | pass (validation) | pass |
| Pod/container-root-pod | pass (check-registry) | pass | pass (validation) | pass |
| Pod/escalation-pod | pass (check-registry) | pass | pass (validation) | pass |
| Pod/foreign-registry-pod | fail (check-registry) | fail | fail (validation) | fail |
| Pod/good-pod | pass (check-registry) | pass | pass (validation) | pass |
| Pod/placeholder-digest-pod | pass (check-registry) | pass | pass (validation) | pass |
| Pod/placeholder-init-pod | pass (check-registry) | pass | pass (validation) | pass |
| Pod/root-pod | pass (check-registry) | pass | pass (validation) | pass |
| Pod/short-digest-pod | pass (check-registry) | pass | pass (validation) | pass |
| Pod/tag-pod | pass (check-registry) | pass | pass (validation) | pass |
| exit status | 1 | 1 | 1 | 1 |
| run ids | `t11-registries-old-fixtures-1.19.2` | `t11-registries-new-fixtures-1.19.2` | `t11-registries-new-fixtures-1.20.0` | `t11-registries-twolists-fixtures-1.19.2` |

**Input: extra**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 | new kind, two lists, 1.19.2 |
|---|---|---|---|---|
| Deployment/escalation-deployment | pass (autogen-check-registry) | pass | pass (validation) | pass |
| Deployment/foreign-registry-deployment | fail (autogen-check-registry) | fail | fail (validation) | fail |
| Pod/foreign-ephemeral-pod | pass (check-registry) | fail | fail (validation) | pass |
| Pod/tag-ephemeral-pod | pass (check-registry) | pass | pass (validation) | pass |
| exit status | 1 | 1 | 1 | 1 |
| run ids | `t11-registries-old-extra-1.19.2` | `t11-registries-new-extra-1.19.2` | `t11-registries-new-extra-1.20.0` | `t11-registries-twolists-extra-1.19.2` |

**Input: cert-manager**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 | new kind, two lists, 1.19.2 |
|---|---|---|---|---|
| Deployment/dhc-cert-manager | pass (autogen-check-registry) | pass | pass (validation) | pass |
| Deployment/dhc-cert-manager-cainjector | pass (autogen-check-registry) | pass | pass (validation) | pass |
| Deployment/dhc-cert-manager-webhook | pass (autogen-check-registry) | pass | pass (validation) | pass |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t11-registries-old-cert-manager-1.19.2` | `t11-registries-new-cert-manager-1.19.2` | `t11-registries-new-cert-manager-1.20.0` | `t11-registries-twolists-cert-manager-1.19.2` |

**Input: grafana**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 | new kind, two lists, 1.19.2 |
|---|---|---|---|---|
| Deployment/dhc-grafana | pass (autogen-check-registry) | pass | pass (validation) | pass |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t11-registries-old-grafana-1.19.2` | `t11-registries-new-grafana-1.19.2` | `t11-registries-new-grafana-1.20.0` | `t11-registries-twolists-grafana-1.19.2` |

**Input: hardened-app**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 | new kind, two lists, 1.19.2 |
|---|---|---|---|---|
| Deployment/hardened-app | pass (autogen-check-registry) | pass | pass (validation) | pass |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t11-registries-old-hardened-app-1.19.2` | `t11-registries-new-hardened-app-1.19.2` | `t11-registries-new-hardened-app-1.20.0` | `t11-registries-twolists-hardened-app-1.19.2` |

**Input: valkey**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 | new kind, two lists, 1.19.2 |
|---|---|---|---|---|
| Deployment/dhc-valkey | pass (autogen-check-registry) | pass | pass (validation) | pass |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t11-registries-old-valkey-1.19.2` | `t11-registries-new-valkey-1.19.2` | `t11-registries-new-valkey-1.20.0` | `t11-registries-twolists-valkey-1.19.2` |

**Input: neg-hardened-app-tag**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/hardened-app | pass (autogen-check-registry) | pass | pass (validation) |
| exit status | 0 | 0 | 0 |
| run ids | `t11-registries-old-neg-hardened-app-tag-1.19.2` | `t11-registries-new-neg-hardened-app-tag-1.19.2` | `t11-registries-new-neg-hardened-app-tag-1.20.0` |

**Input: neg-grafana-foreign**

| Resource | old kind 1.19.2 | new kind 1.19.2 | new kind 1.20.0 |
|---|---|---|---|
| Deployment/dhc-grafana | fail (autogen-check-registry) | fail | fail (validation) |
| exit status | 1 | 1 | 1 |
| run ids | `t11-registries-old-neg-grafana-foreign-1.19.2` | `t11-registries-new-neg-grafana-foreign-1.19.2` | `t11-registries-new-neg-grafana-foreign-1.20.0` |

**Result:** the same verdict for every input, except `foreign-ephemeral-pod`: today's policy passes it, the new text with three lists fails it, the new text with today's two lists passes it.

### `kyverno test`

The self-test's manifest in its new form (1.3) passes 56 of 56 under 1.19.2 and under 1.20.0 (and under 1.18.2); today's manifest passes 15 of 15 under 1.19.2 and is refused at load by 1.20.0 (`t13-old-manifest-1.20.0`, exit 1, "Kyverno v1.20 removed execution of legacy kyverno.io policy types").

## Task 1.2: Deployments

**Answer:** yes. A `ValidatingPolicy` whose `matchConstraints` name only `pods` reaches a Deployment's pod template from the command line with **no field written**: the default pod-controller generation is on in 1.19.2 and in 1.20.0. The report names the Deployment itself (`Deployment/placeholder-deployment fail`), with no `autogen-` rule.

Five variants of the digest policy (`pol/probe12/`), each over the fixtures and over one controller of each kind with a tag-only image (`fx/controllers-tag.yaml`):

| Variant | Field | 1.19.2 | 1.20.0 | Controllers reached | Runs |
|---|---|---|---|---|---|
| v0 | none: `matchConstraints` on `pods` only | `placeholder-deployment` fail, `good-deployment` pass | same | Deployment, StatefulSet, DaemonSet, ReplicaSet, Job, CronJob; **not ReplicationController** | `t12-v0-*` |
| v1 | `autogen.podControllers.controllers: [deployments]` | same as v0 | same | Deployment only | `t12-v1-*` |
| v2 | `autogen.podControllers: {}` | same as v0 | same | (not run on controllers) | `t12-v2-*` |
| v3 | `matchConstraints` on `pods` and `deployments`, and a `podSpec` variable, upstream's style | same as v0 | same | Deployment only | `t12-v3-*` |
| v4 | `autogen.podControllers.enabled: false` | **the file is skipped**: "Applying 0 policy rule(s) to 11 resource(s)", every count 0, exit 0; with `-p --output-format json` nothing at all on stdout, exit 0 (1.19.2's schema has no `enabled`) | Deployments not evaluated and absent from the report; the 9 Pods evaluated | none | `t12-v4-*` |
| old kind | autogen | `autogen-check-image-digest` fail | refused at load (`t14-m0-hardened-app-gate-1.20.0`) | all seven, ReplicationController included; CronJob through `autogen-cronjob-check-image-digest` | `t12-old-controllers-json-1.19.2` |

**What the command prints and returns when a policy matches nothing**, the same in both kinds and both versions:

| Case | Prints | Exit | Runs |
|---|---|---|---|
| a policy that matches only ConfigMaps, over the eleven fixtures | "Applying 1 policy rule(s) to 11 resource(s)..." and "pass: 0, fail: 0, warn: 0, error: 0, skip: 0"; with `-p --output-format json`, nothing on stdout | 0 | `t12-v6-nomatch-policy-*` |
| the Pods-only policy over one ConfigMap | "Applying 1 policy rule(s) to 1 resource(s)..." and all counts 0; with `-p`, nothing | 0 | `t12-v0-nomatch-resource-*` |
| the old kind over one ConfigMap (1.19.2) | its deprecation warning on stdout, then all counts 0; with `-p`, only the warning line | 0 | `t12-old-nomatch-resource-*` |
| a policy with an unknown field under `spec` | "Applying 0 policy rule(s) to 11 resource(s)..." and all counts 0; the reason ("skipping invalid YAML file ... value provided for unknown field") only at `-v 3` on stderr | 0 | `t12-v5-unknown-field-*`, `t12-v5-unknown-field-verbose-1.19.2`; old kind `t12-old-unknown-field-text-1.19.2` |

**Under 1.18.2** the same default holds: the new manifest's Deployment rows (`placeholder-deployment`, `foreign-registry-deployment` and `escalation-deployment` failing, `good-deployment` passing) all pass there (`t13-new-manifest-shape-folder-1.18.2`, 56 of 56).

**What it means for the plan:** the chart gate reads the exit status only, so a policy file that does not parse passes the gate green (hazard 1). The self-test catches it: `kyverno test` fails with exit 1 on such a file (`t13-l-unknown-field-*`). Writing the default (no `autogen` field, as v0 and as the scratch policies of 1.1) is the form that runs under every version measured; `enabled: false` is the field to avoid while the pin is 1.19.

## Task 1.3: the self-test's manifest in its new form

**What a row needs for a new-kind policy:** `policy`, `resources` and `result`. Measured with one-row manifests (`pol/t13probe/`), under 1.19.2 and 1.20.0 alike:

| Row | Result | Runs |
|---|---|---|
| with `isValidatingPolicy: true` and `kind` | passes | `t13-a-isvp-kind-*` |
| without `isValidatingPolicy` | passes, same table | `t13-b-no-isvp-*` |
| without `kind` | passes | `t13-c-no-kind-*` |
| with today's rule name `rule: check-image-digest` | **passes**: the rule is ignored | `t13-d-old-rule-name-*` |
| with `rule: validation` | passes | `t13-f-rule-validation-*` |
| with `kind: Deployment` naming the Pod `good-pod` | **passes**: the kind is ignored | `t13-i-wrong-kind-*` |
| naming a policy that is not loaded | fails, reason "Not found", exit 1 | `t13-e-absent-policy-*` |
| expecting `pass` for `tag-pod` | fails, "Want pass, got fail", exit 1 | `t13-h-wrong-expectation-*` |
| naming a resource that is not in the file (`no-such-pod`) | **checked against all 11 resources** the policy evaluated: 6 pass, 5 fail, exit 1 | `t13-j-absent-resource-*` |
| the same, when every evaluated resource has the expected result | **passes** (2 of 2); the old kind does the same | `t13-k-absent-allpass-new-*`, `t13-k-absent-allpass-old-1.19.2` |

**The manifest in its new form** (35 rows, 56 checks), written by a script from today's twelve rows: every (policy, resource) pair of today keeps its expected result; a "pass" for `require-nonroot` becomes a pass row for each of the nineteen carried policies, a "fail" becomes a fail row for the carried policy that names the control (`require-run-as-nonroot` for `root-pod`, for instance); the four `autogen-` rows name the policy alone; FR-4's two Deployments and the ephemeral probe are added.

`pol/tests-new/shape-folder/kyverno-test.yaml`:

```yaml
apiVersion: cli.kyverno.io/v1alpha1
kind: Test
metadata:
  name: dhc-policy-gate-shape-folder
policies:
  - ../../new/require-image-digest.yaml
  - ../../new/restrict-registries.yaml
  - ../../carried-flat
resources:
  - resources.yaml
  - extra-gate.yaml
results:
  # compliant pod passes every policy (today: three rows; the restricted standard is now nineteen policies)
  - policy: require-image-digest
    resources: [good-pod]
    result: pass
  - policy: restrict-registries
    resources: [good-pod]
    result: pass
  - policy: disallow-capabilities-strict
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-capabilities
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-host-namespaces
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-host-path
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-host-ports
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-host-probes
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-host-process
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-privilege-escalation
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-privileged-containers
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-proc-mount-strict
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-proc-mount
    resources: [good-pod, good-deployment]
    result: pass
  - policy: disallow-selinux
    resources: [good-pod, good-deployment]
    result: pass
  - policy: require-run-as-non-root-user
    resources: [good-pod, good-deployment]
    result: pass
  - policy: require-run-as-nonroot
    resources: [good-pod, good-deployment]
    result: pass
  - policy: restrict-apparmor-profiles
    resources: [good-pod, good-deployment]
    result: pass
  - policy: restrict-seccomp-strict
    resources: [good-pod, good-deployment]
    result: pass
  - policy: restrict-seccomp
    resources: [good-pod, good-deployment]
    result: pass
  - policy: restrict-sysctls
    resources: [good-pod, good-deployment]
    result: pass
  - policy: restrict-volume-types
    resources: [good-pod, good-deployment]
    result: pass
  # one violation per policy
  - policy: require-image-digest
    resources: [tag-pod]
    result: fail
  - policy: restrict-registries
    resources: [foreign-registry-pod]
    result: fail
  - policy: require-run-as-nonroot
    resources: [root-pod]
    result: fail
  # restricted standard: every container counts, not the pod alone (F16)
  - policy: require-run-as-nonroot
    resources: [container-root-pod]
    result: fail
  - policy: require-run-as-non-root-user
    resources: [container-root-pod]
    result: fail
  - policy: disallow-privilege-escalation
    resources: [escalation-pod]
    result: fail
  - policy: restrict-seccomp-strict
    resources: [escalation-pod]
    result: fail
  # a digest-shaped reference that resolves to nothing (task 8.4)
  - policy: require-image-digest
    resources: [placeholder-digest-pod, placeholder-init-pod, short-digest-pod]
    result: fail
  # Deployments: the rows that named autogen- rules now name the policy alone
  - policy: require-image-digest
    resources: [good-deployment]
    result: pass
  - policy: require-image-digest
    resources: [placeholder-deployment]
    result: fail
  - policy: restrict-registries
    resources: [good-deployment]
    result: pass
  # FR-4: a failing Deployment for the registry rule and for the restricted standard
  - policy: restrict-registries
    resources: [foreign-registry-deployment]
    result: fail
  - policy: disallow-privilege-escalation
    resources: [escalation-deployment]
    result: fail
  # open question 3 as drafted: the registry rule reads ephemeral containers
  - policy: restrict-registries
    resources: [foreign-ephemeral-pod]
    result: fail
```

| Manifest | 1.18.2 | 1.19.2 | 1.20.0 | Runs |
|---|---|---|---|---|
| the new form, the carried set as a folder | 56 of 56 | 56 of 56 | 56 of 56 | `t13-new-manifest-shape-folder-*` |
| the same, the 19 files listed one by one | | 56 of 56 | 56 of 56 | `t13-new-manifest-shape-files-*` |
| the same, the set as one file | | 56 of 56 | 56 of 56 | `t13-new-manifest-shape-onefile-*` |
| the same, the set in upstream's tree (`baseline/<name>/<name>.yaml`) | | 56 of 56 | 56 of 56 | `t13-new-manifest-shape-tree-*` |
| the same, a folder that also holds `SHA256SUMS`, `README.md` and a non-policy `source.yaml` | | 56 of 56 | 56 of 56 | `t13-new-manifest-shape-record-*` |
| the 19 files listed, `disallow-privilege-escalation.yaml` left out | | 52 passed, **4 failed "Not found"** (its rows for `good-pod`, `good-deployment`, `escalation-pod`, `escalation-deployment`), exit 1 | | `t13-new-manifest-minus-escalation-1.19.2` |
| today's manifest | | 15 of 15 | refused at load, exit 1 | `t13-old-manifest-*` |

**For the RED steps of phases 2 to 4:** a row seen failing with its policy left out fails with "Not found", which is the proof FR-7 asks for. A row whose fixture is not yet written is checked against every other resource instead (hazard 2), so it fails or passes by accident: the RED commit has to hold the fixture as well, and the row has to be read in the test's table, not only in its exit status.

## Task 1.4: old and new kinds in one call

The chart gate's call (`kyverno apply <three policies> --resource <rendered>`) under 1.19.2 with none, one, two and three policies changed (`scripts/batch-14.sh`): m0 is today, m1 the digest policy in the new kind, m2 the registry policy too, m3 both and the carried set in place of `require-nonroot.yaml`. Each call was made twice, as the gate makes it (text, exit status) and with `-p --output-format json`; `scripts/compare14.py` compares every (policy, resource) verdict of the second with that policy's own call from 1.1 and 1.5.

| Mix | Input | gate call exit | gate call summary line | (policy, resource) verdicts in the mixed call | equal to each policy's own call |
|---|---|---|---|---|---|
| m0 | fixtures | 1 | pass: 18, fail: 15, warn: 0, error: 0, skip: 0 | 33 | yes |
| m0 | extra | 1 | pass: 9, fail: 3, warn: 0, error: 0, skip: 0 | 12 | yes |
| m0 | cert-manager | 0 | pass: 9, fail: 0, warn: 0, error: 0, skip: 0 | 9 | yes |
| m0 | grafana | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m0 | hardened-app | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m0 | valkey | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m0 | neg-hardened-app-tag | 1 | pass: 2, fail: 1, warn: 0, error: 0, skip: 0 | 3 | yes (no own call for builtin on this input) |
| m0 | neg-grafana-foreign | 1 | pass: 2, fail: 1, warn: 0, error: 0, skip: 0 | 3 | yes (no own call for builtin on this input) |
| m1 | fixtures | 1 | pass: 18, fail: 15, warn: 0, error: 0, skip: 0 | 33 | yes |
| m1 | extra | 1 | pass: 9, fail: 3, warn: 0, error: 0, skip: 0 | 12 | yes |
| m1 | cert-manager | 0 | pass: 9, fail: 0, warn: 0, error: 0, skip: 0 | 9 | yes |
| m1 | grafana | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m1 | hardened-app | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m1 | valkey | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m1 | neg-hardened-app-tag | 1 | pass: 2, fail: 1, warn: 0, error: 0, skip: 0 | 3 | yes (no own call for builtin on this input) |
| m1 | neg-grafana-foreign | 1 | pass: 2, fail: 1, warn: 0, error: 0, skip: 0 | 3 | yes (no own call for builtin on this input) |
| m2 | fixtures | 1 | pass: 18, fail: 15, warn: 0, error: 0, skip: 0 | 33 | yes |
| m2 | extra | 1 | pass: 8, fail: 4, warn: 0, error: 0, skip: 0 | 12 | yes |
| m2 | cert-manager | 0 | pass: 9, fail: 0, warn: 0, error: 0, skip: 0 | 9 | yes |
| m2 | grafana | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m2 | hardened-app | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m2 | valkey | 0 | pass: 3, fail: 0, warn: 0, error: 0, skip: 0 | 3 | yes |
| m2 | neg-hardened-app-tag | 1 | pass: 2, fail: 1, warn: 0, error: 0, skip: 0 | 3 | yes (no own call for builtin on this input) |
| m2 | neg-grafana-foreign | 1 | pass: 2, fail: 1, warn: 0, error: 0, skip: 0 | 3 | yes (no own call for builtin on this input) |
| m3 | fixtures | 1 | pass: 199, fail: 32, warn: 0, error: 0, skip: 0 | 231 | yes |
| m3 | extra | 1 | pass: 80, fail: 4, warn: 0, error: 0, skip: 0 | 84 | yes |
| m3 | cert-manager | 0 | pass: 63, fail: 0, warn: 0, error: 0, skip: 0 | 63 | yes |
| m3 | grafana | 0 | pass: 21, fail: 0, warn: 0, error: 0, skip: 0 | 21 | yes |
| m3 | hardened-app | 0 | pass: 21, fail: 0, warn: 0, error: 0, skip: 0 | 21 | yes |
| m3 | valkey | 0 | pass: 21, fail: 0, warn: 0, error: 0, skip: 0 | 21 | yes |
| m3 | neg-hardened-app-tag | 1 | pass: 20, fail: 1, warn: 0, error: 0, skip: 0 | 21 | yes (no own call for carried on this input) |
| m3 | neg-grafana-foreign | 1 | pass: 20, fail: 1, warn: 0, error: 0, skip: 0 | 21 | yes (no own call for carried on this input) |

**Result:** in every mix, every verdict equals the policy's own; the exit status follows. The text output keeps each policy's name and message: an old-kind line reads `policy restrict-registries -> resource default/Pod/foreign-registry-pod failed: 1 - check-registry validation error: ...`, a new-kind line `policy require-image-digest -> resource default/Pod/tag-pod failed: 1 -  Image references require ...` (no rule name under 1.19.2, `validation` under 1.20.0), a carried one `policy disallow-privilege-escalation -> resource default/Pod/escalation-pod failed: 1 -  Privilege escalation is disallowed. ...`.

**Under 1.20.0** (`scripts/batch-14b.sh`, hardened-app): m0, m1 and m2 stop at the first old file with exit 1 ("failed to load file tree/policies/require-image-digest.yaml" for m0, `restrict-registries.yaml` for m1, `require-nonroot.yaml` for m2); m3 runs, "Applying 21 policy rule(s) to 2 resource(s)", pass 21, exit 0, and the broken hardened-app chart fails naming `require-image-digest`, exit 1. So the gate fails closed under 1.20 while any old file is left, and the pin can move once m3 is main.

## Task 1.5: the restricted standard

**The set:** upstream's nineteen `ValidatingPolicy` files at `16957b00`, unedited (`pol/carried-flat/`, checksums in `pol/carried-flat.sha256`). Sixteen name `policies.kyverno.io/minversion: 1.19.1`; the three that name 1.17.0 (`disallow-host-probes`, `disallow-proc-mount-strict`, `restrict-apparmor-profiles`) are exactly the three that do not use the CEL variable `exceptions`; upstream raised the other sixteen to 1.19.1 in the change that added it (`141cc642`, #1589, "partial-images-and-values exceptions").

**Commands:** `scripts/batch-15.sh` (appendix): today's `tree/policies/require-nonroot.yaml` (the built-in check, restricted, v1.32) under 1.19.2, and the set as a folder under 1.19.2, 1.20.0 and 1.18.2, one `apply -p --output-format json` per input. A built-in cell names the controls its report lists; a carried cell names the policies that fail.

### One pod per control

**Input: probes**

| Resource | Control targeted | Change | built-in v1.32, 1.19.2 | carried set, 1.19.2 | carried set, 1.20.0 | carried set, 1.18.2 |
|---|---|---|---|---|---|---|
| Pod/pss-baseline-ok | (none) | unchanged good pod | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-host-process | HostProcess | container windowsOptions.hostProcess: true | FAIL [windowsHostProcess] | FAIL: disallow-host-process (18 pass) | FAIL: disallow-host-process (18 pass) | FAIL: disallow-host-process (18 pass) |
| Pod/pss-host-network | Host Namespaces | spec.hostNetwork: true | FAIL [hostNamespaces] | FAIL: disallow-host-namespaces (18 pass) | FAIL: disallow-host-namespaces (18 pass) | FAIL: disallow-host-namespaces (18 pass) |
| Pod/pss-host-pid | Host Namespaces | spec.hostPID: true | FAIL [hostNamespaces] | FAIL: disallow-host-namespaces (18 pass) | FAIL: disallow-host-namespaces (18 pass) | FAIL: disallow-host-namespaces (18 pass) |
| Pod/pss-host-ipc | Host Namespaces | spec.hostIPC: true | FAIL [hostNamespaces] | FAIL: disallow-host-namespaces (18 pass) | FAIL: disallow-host-namespaces (18 pass) | FAIL: disallow-host-namespaces (18 pass) |
| Pod/pss-privileged | Privileged Containers | container privileged: true | FAIL [privileged] | FAIL: disallow-privileged-containers (18 pass) | FAIL: disallow-privileged-containers (18 pass) | FAIL: disallow-privileged-containers (18 pass) |
| Pod/pss-cap-add-sys-admin | Capabilities (baseline and restricted) | container capabilities.add: [SYS_ADMIN], drop ALL kept | FAIL [capabilities_baseline,capabilities_restricted] | FAIL: disallow-capabilities, disallow-capabilities-strict (17 pass) | FAIL: disallow-capabilities, disallow-capabilities-strict (17 pass) | FAIL: disallow-capabilities, disallow-capabilities-strict (17 pass) |
| Pod/pss-host-path | HostPath Volumes (and restricted Volume Types) | a hostPath volume | FAIL [hostPathVolumes,restrictedVolumes] | FAIL: disallow-host-path, restrict-volume-types (17 pass) | FAIL: disallow-host-path, restrict-volume-types (17 pass) | FAIL: disallow-host-path, restrict-volume-types (17 pass) |
| Pod/pss-host-port | Host Ports | container port with hostPort: 8080 | FAIL [hostPorts] | FAIL: disallow-host-ports (18 pass) | FAIL: disallow-host-ports (18 pass) | FAIL: disallow-host-ports (18 pass) |
| Pod/pss-apparmor-pod-field | AppArmor | pod securityContext.appArmorProfile.type: Unconfined | FAIL [appArmorProfile] | FAIL: restrict-apparmor-profiles (18 pass) | FAIL: restrict-apparmor-profiles (18 pass) | FAIL: restrict-apparmor-profiles (18 pass) |
| Pod/pss-apparmor-container-field | AppArmor | container securityContext.appArmorProfile.type: Unconfined | FAIL [appArmorProfile] | FAIL: restrict-apparmor-profiles (18 pass) | FAIL: restrict-apparmor-profiles (18 pass) | FAIL: restrict-apparmor-profiles (18 pass) |
| Pod/pss-apparmor-annotation | AppArmor | annotation container.apparmor.security.beta.kubernetes.io/app: unconfined | FAIL [appArmorProfile] | FAIL: restrict-apparmor-profiles (18 pass) | FAIL: restrict-apparmor-profiles (18 pass) | FAIL: restrict-apparmor-profiles (18 pass) |
| Pod/pss-selinux-type | SELinux | pod seLinuxOptions.type: spc_t | FAIL [seLinuxOptions] | FAIL: disallow-selinux (18 pass) | FAIL: disallow-selinux (18 pass) | FAIL: disallow-selinux (18 pass) |
| Pod/pss-selinux-user | SELinux | container seLinuxOptions.user: system_u | FAIL [seLinuxOptions] | FAIL: disallow-selinux (18 pass) | FAIL: disallow-selinux (18 pass) | FAIL: disallow-selinux (18 pass) |
| Pod/pss-selinux-role | SELinux | container seLinuxOptions.role: system_r | FAIL [seLinuxOptions] | FAIL: disallow-selinux (18 pass) | FAIL: disallow-selinux (18 pass) | FAIL: disallow-selinux (18 pass) |
| Pod/pss-selinux-type-ok | SELinux (allowed value) | pod seLinuxOptions.type: container_t | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-proc-mount | /proc Mount Type | container procMount: Unmasked | FAIL [procMount,procMount_restricted] | FAIL: disallow-proc-mount, disallow-proc-mount-strict (17 pass) | FAIL: disallow-proc-mount, disallow-proc-mount-strict (17 pass) | FAIL: disallow-proc-mount, disallow-proc-mount-strict (17 pass) |
| Pod/pss-seccomp-unconfined | Seccomp (baseline and restricted) | pod seccompProfile.type: Unconfined | FAIL [seccompProfile_baseline,seccompProfile_restricted] | FAIL: restrict-seccomp, restrict-seccomp-strict (17 pass) | FAIL: restrict-seccomp, restrict-seccomp-strict (17 pass) | FAIL: restrict-seccomp, restrict-seccomp-strict (17 pass) |
| Pod/pss-seccomp-container-unconfined | Seccomp (baseline and restricted) | container seccompProfile.type: Unconfined, pod RuntimeDefault kept | FAIL [seccompProfile_baseline,seccompProfile_restricted] | FAIL: restrict-seccomp, restrict-seccomp-strict (17 pass) | FAIL: restrict-seccomp, restrict-seccomp-strict (17 pass) | FAIL: restrict-seccomp, restrict-seccomp-strict (17 pass) |
| Pod/pss-sysctl-unsafe | Sysctls | pod sysctl kernel.msgmax | FAIL [sysctls] | FAIL: restrict-sysctls (18 pass) | FAIL: restrict-sysctls (18 pass) | FAIL: restrict-sysctls (18 pass) |
| Pod/pss-sysctl-safe-1-29 | Sysctls (allowed since v1.29) | pod sysctl net.ipv4.tcp_keepalive_time | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-sysctl-safe-1-32 | Sysctls (allowed since v1.32) | pod sysctl net.ipv4.tcp_rmem | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-host-probe-http | Host Probes / Lifecycle Hooks (v1.34) | livenessProbe.httpGet.host: 10.0.0.1 | FAIL [hostProbesAndHostLifecycle] | FAIL: disallow-host-probes (18 pass) | FAIL: disallow-host-probes (18 pass) | FAIL: disallow-host-probes (18 pass) |
| Pod/pss-host-probe-tcp | Host Probes / Lifecycle Hooks (v1.34) | readinessProbe.tcpSocket.host: 10.0.0.1 | FAIL [hostProbesAndHostLifecycle] | FAIL: disallow-host-probes (18 pass) | FAIL: disallow-host-probes (18 pass) | FAIL: disallow-host-probes (18 pass) |
| Pod/pss-host-lifecycle | Host Probes / Lifecycle Hooks (v1.34) | lifecycle.postStart.httpGet.host: 10.0.0.1 | FAIL [hostProbesAndHostLifecycle] | FAIL: disallow-host-probes (18 pass) | FAIL: disallow-host-probes (18 pass) | FAIL: disallow-host-probes (18 pass) |
| Pod/pss-volume-nfs | Volume Types | an nfs volume | FAIL [restrictedVolumes] | FAIL: restrict-volume-types (18 pass) | FAIL: restrict-volume-types (18 pass) | FAIL: restrict-volume-types (18 pass) |
| Pod/pss-volume-image | Volume Types (image volume) | an image volume | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-volume-ok | Volume Types (allowed) | emptyDir, configMap, secret, projected volumes | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-escalation-true | Privilege Escalation | container allowPrivilegeEscalation: true | FAIL [allowPrivilegeEscalation] | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) |
| Pod/pss-escalation-unset | Privilege Escalation | container allowPrivilegeEscalation unset | FAIL [allowPrivilegeEscalation] | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) |
| Pod/pss-nonroot-false | Running as Non-root | pod runAsNonRoot: false | FAIL [runAsNonRoot] | FAIL: require-run-as-nonroot (18 pass) | FAIL: require-run-as-nonroot (18 pass) | FAIL: require-run-as-nonroot (18 pass) |
| Pod/pss-nonroot-unset | Running as Non-root | runAsNonRoot unset at pod and container | FAIL [runAsNonRoot] | FAIL: require-run-as-nonroot (18 pass) | FAIL: require-run-as-nonroot (18 pass) | FAIL: require-run-as-nonroot (18 pass) |
| Pod/pss-nonroot-container-only | Running as Non-root (allowed form) | runAsNonRoot only on the container | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-runasuser-0-pod | Running as Non-root user | pod runAsUser: 0 | FAIL [runAsUser] | FAIL: require-run-as-non-root-user (18 pass) | FAIL: require-run-as-non-root-user (18 pass) | FAIL: require-run-as-non-root-user (18 pass) |
| Pod/pss-runasuser-0-container | Running as Non-root user | container runAsUser: 0 | FAIL [runAsUser] | FAIL: require-run-as-non-root-user (18 pass) | FAIL: require-run-as-non-root-user (18 pass) | FAIL: require-run-as-non-root-user (18 pass) |
| Pod/pss-seccomp-unset | Seccomp (restricted) | no seccompProfile anywhere | FAIL [seccompProfile_restricted] | FAIL: restrict-seccomp-strict (18 pass) | FAIL: restrict-seccomp-strict (18 pass) | FAIL: restrict-seccomp-strict (18 pass) |
| Pod/pss-seccomp-container-only | Seccomp (allowed form) | seccompProfile RuntimeDefault on the container only | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-seccomp-localhost | Seccomp (allowed form) | pod seccompProfile Localhost with a profile | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-cap-no-drop | Capabilities (restricted) | no capabilities.drop | FAIL [capabilities_restricted] | FAIL: disallow-capabilities-strict (18 pass) | FAIL: disallow-capabilities-strict (18 pass) | FAIL: disallow-capabilities-strict (18 pass) |
| Pod/pss-cap-add-chown | Capabilities (restricted only) | capabilities.add: [CHOWN], drop ALL kept | FAIL [capabilities_restricted] | FAIL: disallow-capabilities-strict (18 pass) | FAIL: disallow-capabilities-strict (18 pass) | FAIL: disallow-capabilities-strict (18 pass) |
| Pod/pss-cap-add-net-bind | Capabilities (allowed form) | capabilities.add: [NET_BIND_SERVICE], drop ALL kept | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-init-root | Running as Non-root user (init container) | an init container with runAsUser: 0 | FAIL [runAsUser] | FAIL: require-run-as-non-root-user (18 pass) | FAIL: require-run-as-non-root-user (18 pass) | FAIL: require-run-as-non-root-user (18 pass) |
| Pod/pss-ephemeral-escalation | Privilege Escalation (ephemeral container) | an ephemeral container without allowPrivilegeEscalation: false | FAIL [allowPrivilegeEscalation] | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) |
| Pod/pss-userns-nonroot-unset | user namespace (hostUsers: false), Running as Non-root | hostUsers: false and runAsNonRoot unset | FAIL [runAsNonRoot] | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-userns-root | user namespace (hostUsers: false), Running as Non-root and Non-root user | hostUsers: false, runAsNonRoot unset, runAsUser: 0 | FAIL [runAsNonRoot,runAsUser] | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/pss-userns-proc-mount | user namespace (hostUsers: false), /proc Mount Type | hostUsers: false and procMount: Unmasked | FAIL [procMount,procMount_restricted] | FAIL: disallow-proc-mount-strict (18 pass) | FAIL: disallow-proc-mount-strict (18 pass) | FAIL: disallow-proc-mount-strict (18 pass) |
| Pod/pss-windows-no-seccomp-caps | Windows pod (spec.os.name: windows) | os windows, no seccomp, no capabilities, no allowPrivilegeEscalation | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| exit status | | | 1 | 1 | 1 | 1 |
| run ids | | | `t15-builtin-probes-1.19.2` | `t15-carried-probes-1.19.2` | `t15-carried-probes-1.20.0` | `t15-carried-probes-1.18.2` |

**Verdict differences, counted on the reports (a pod fails when any of its results is `fail`):** 45 of 47 probes get the same verdict from the built-in check and from the set, under each of the three versions; the two that differ are `pss-userns-nonroot-unset` and `pss-userns-root`.

### The eleven fixtures, the four extra probes, the four charts

**Input: fixtures**

| Resource | built-in v1.32, 1.19.2 | carried set, 1.19.2 | carried set, 1.20.0 | carried set, 1.18.2 |
|---|---|---|---|---|
| Deployment/good-deployment | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Deployment/placeholder-deployment | FAIL [allowPrivilegeEscalation,capabilities_restricted,seccompProfile_restricted] | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) |
| Pod/container-root-pod | FAIL [runAsNonRoot,runAsUser] | FAIL: require-run-as-non-root-user, require-run-as-nonroot (17 pass) | FAIL: require-run-as-non-root-user, require-run-as-nonroot (17 pass) | FAIL: require-run-as-non-root-user, require-run-as-nonroot (17 pass) |
| Pod/escalation-pod | FAIL [allowPrivilegeEscalation,seccompProfile_restricted] | FAIL: disallow-privilege-escalation, restrict-seccomp-strict (17 pass) | FAIL: disallow-privilege-escalation, restrict-seccomp-strict (17 pass) | FAIL: disallow-privilege-escalation, restrict-seccomp-strict (17 pass) |
| Pod/foreign-registry-pod | FAIL [allowPrivilegeEscalation,capabilities_restricted,seccompProfile_restricted] | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) |
| Pod/good-pod | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/placeholder-digest-pod | FAIL [allowPrivilegeEscalation,capabilities_restricted,seccompProfile_restricted] | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) |
| Pod/placeholder-init-pod | FAIL [allowPrivilegeEscalation,capabilities_restricted,seccompProfile_restricted] | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) |
| Pod/root-pod | FAIL [allowPrivilegeEscalation,capabilities_restricted,runAsNonRoot,seccompProfile_restricted] | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, require-run-as-nonroot, restrict-seccomp-strict (15 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, require-run-as-nonroot, restrict-seccomp-strict (15 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, require-run-as-nonroot, restrict-seccomp-strict (15 pass) |
| Pod/short-digest-pod | FAIL [allowPrivilegeEscalation,capabilities_restricted,seccompProfile_restricted] | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) |
| Pod/tag-pod | FAIL [allowPrivilegeEscalation,capabilities_restricted,seccompProfile_restricted] | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) | FAIL: disallow-capabilities-strict, disallow-privilege-escalation, restrict-seccomp-strict (16 pass) |
| exit status | 1 | 1 | 1 | 1 |
| run ids | `t15-builtin-fixtures-1.19.2` | `t15-carried-fixtures-1.19.2` | `t15-carried-fixtures-1.20.0` | `t15-carried-fixtures-1.18.2` |

**Input: extra**

| Resource | built-in v1.32, 1.19.2 | carried set, 1.19.2 | carried set, 1.20.0 | carried set, 1.18.2 |
|---|---|---|---|---|
| Deployment/escalation-deployment | FAIL [allowPrivilegeEscalation] | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) | FAIL: disallow-privilege-escalation (18 pass) |
| Deployment/foreign-registry-deployment | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/foreign-ephemeral-pod | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Pod/tag-ephemeral-pod | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| exit status | 1 | 1 | 1 | 1 |
| run ids | `t15-builtin-extra-1.19.2` | `t15-carried-extra-1.19.2` | `t15-carried-extra-1.20.0` | `t15-carried-extra-1.18.2` |

**Input: cert-manager**

| Resource | built-in v1.32, 1.19.2 | carried set, 1.19.2 | carried set, 1.20.0 | carried set, 1.18.2 |
|---|---|---|---|---|
| Deployment/dhc-cert-manager | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Deployment/dhc-cert-manager-cainjector | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| Deployment/dhc-cert-manager-webhook | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t15-builtin-cert-manager-1.19.2` | `t15-carried-cert-manager-1.19.2` | `t15-carried-cert-manager-1.20.0` | `t15-carried-cert-manager-1.18.2` |

**Input: grafana**

| Resource | built-in v1.32, 1.19.2 | carried set, 1.19.2 | carried set, 1.20.0 | carried set, 1.18.2 |
|---|---|---|---|---|
| Deployment/dhc-grafana | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t15-builtin-grafana-1.19.2` | `t15-carried-grafana-1.19.2` | `t15-carried-grafana-1.20.0` | `t15-carried-grafana-1.18.2` |

**Input: hardened-app**

| Resource | built-in v1.32, 1.19.2 | carried set, 1.19.2 | carried set, 1.20.0 | carried set, 1.18.2 |
|---|---|---|---|---|
| Deployment/hardened-app | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t15-builtin-hardened-app-1.19.2` | `t15-carried-hardened-app-1.19.2` | `t15-carried-hardened-app-1.20.0` | `t15-carried-hardened-app-1.18.2` |

**Input: valkey**

| Resource | built-in v1.32, 1.19.2 | carried set, 1.19.2 | carried set, 1.20.0 | carried set, 1.18.2 |
|---|---|---|---|---|
| Deployment/dhc-valkey | pass | pass (19/19) | pass (19/19) | pass (19/19) |
| exit status | 0 | 0 | 0 | 0 |
| run ids | `t15-builtin-valkey-1.19.2` | `t15-carried-valkey-1.19.2` | `t15-carried-valkey-1.20.0` | `t15-carried-valkey-1.18.2` |

**Result:** the same verdict for every resource, under all three versions: two fixtures pass and nine fail, as on 2026-12-09; every chart passes; FR-4's `escalation-deployment` fails both, naming `disallow-privilege-escalation` in the set.

### Every difference, with its example

1. **A pod in its own user namespace** (`hostUsers: false`). Example `pss-userns-nonroot-unset`: the good pod with `hostUsers: false` and no `runAsNonRoot`. Built-in: fail, `runAsNonRoot`. Set: pass. And `pss-userns-root` (also `runAsUser: 0`): built-in fail, `runAsNonRoot,runAsUser`; set pass. This is the standard's own rule from v1.35, which the set follows and the built-in at v1.32 does not (the fork's `CheckRunAsNonRoot` holds a v1.0 and a v1.35 version, and the pin selects v1.0). **No chart and no fixture sets `hostUsers`**, so no verdict of the gate changes today. This is the difference FR-7 puts to the owner (ADR 0006, point (a)).
2. **Not a difference: the host-probe control.** Example `pss-host-probe-http` (`livenessProbe.httpGet.host: 10.0.0.1`), `pss-host-probe-tcp`, `pss-host-lifecycle`: the built-in check at "restricted:v1.32" already fails all three ("Forbidden reason: probe or lifecycle host"), as the set does. Why: Kyverno 1.19.2's `evaluatePSS` starts from `check.Versions[0]` and only moves to a later version when the pin reaches it (`pkg/pss/evaluate.go` lines 32 to 38 at v1.19.2), so a check whose only version is v1.34 (`hostProbesAndHostLifecycle`, its fork's `MinimumVersion: 1.34`) runs at v1.32 anyway. The same holds for `procMount_restricted` (v1.35).
3. **Same verdict, other names:** `pss-userns-proc-mount` (user namespace and `procMount: Unmasked`) fails both; the built-in names `procMount,procMount_restricted`, the set names `disallow-proc-mount-strict` only, because its baseline policy relaxes for user-namespace pods as the standard does from v1.35.

**Detour, not part of the result:** the first probe file named one volume `n`; the old kind's loader read that as a YAML 1.1 boolean and reported an error for that pod. The names were lengthened (`nfs-vol` and the like) and the whole batch re-run; the tables are from the re-run.

### Under 1.18.2, for the manual's statement

The CLI of 1.18.2 runs the set with the same verdict on every input as 1.19.2 and 1.20.0 (all `t15-carried-*-1.18.2`), and runs the two scratch gate policies with the same verdicts as 1.19.2 (`t11-*-new-fixtures-1.18.2`) and the new-form manifest (56 of 56, `t13-new-manifest-shape-folder-1.18.2`). What the upstream minimum of 1.19.1 guards in a cluster (exceptions through `PolicyException`) is not visible from the command line and was not measured.

### The two shapes of the carried set

`kyverno test`: all shapes pass 56 of 56 (1.3). `kyverno apply` (`scripts/batch-15b.sh`, compared by `scripts/compare15shapes.py` with the flat folder's run):

| Version | Input | Shape | (policy, resource) results | equal to the flat folder's run | exit (flat folder's exit) |
|---|---|---|---|---|---|
| 1.19.2 | fixtures | onefile | 209 | yes | 1 (1) |
| 1.19.2 | fixtures | tree | 209 | yes | 1 (1) |
| 1.19.2 | fixtures | record | 209 | yes | 1 (1) |
| 1.19.2 | probes | onefile | 893 | yes | 1 (1) |
| 1.19.2 | probes | tree | 893 | yes | 1 (1) |
| 1.19.2 | probes | record | 893 | yes | 1 (1) |
| 1.19.2 | hardened-app | onefile | 19 | yes | 0 (0) |
| 1.19.2 | hardened-app | tree | 19 | yes | 0 (0) |
| 1.19.2 | hardened-app | record | 19 | yes | 0 (0) |
| 1.20.0 | fixtures | onefile | 209 | yes | 1 (1) |
| 1.20.0 | fixtures | tree | 209 | yes | 1 (1) |
| 1.20.0 | fixtures | record | 209 | yes | 1 (1) |
| 1.20.0 | probes | onefile | 893 | yes | 1 (1) |
| 1.20.0 | probes | tree | 893 | yes | 1 (1) |
| 1.20.0 | probes | record | 893 | yes | 1 (1) |
| 1.20.0 | hardened-app | onefile | 19 | yes | 0 (0) |
| 1.20.0 | hardened-app | tree | 19 | yes | 0 (0) |
| 1.20.0 | hardened-app | record | 19 | yes | 0 (0) |

**One unparsable file in the set** (one carried file given `spec.someFutureField: true`, as a field from a newer Kyverno would be):

| Call | 1.19.2 | 1.20.0 | Runs |
|---|---|---|---|
| `apply pol/broken-folder` over the fixtures | **"Applying 0 policy rule(s)"**, all counts 0, exit 0: the whole folder is dropped | same | `t15-broken-folder-*` |
| `apply pol/broken-one.yaml` (the set as one file) | **"Applying 0 policy rule(s)"**, exit 0 | same | `t15-broken-one-*` |
| `apply` with the 19 files listed | 18 policies applied, exit 1 (the fixtures still fail) | same | `t15-broken-files-*` |
| the gate's call: two gate policies and the broken folder, broken hardened-app chart | 2 policies applied, the digest refusal still there, exit 1 | same | `t14-gate-with-broken-folder-*` |
| `kyverno test` with the broken folder | **exit 1**, "failed to load policies (... value provided for unknown field)" | same | `t13-broken-folder-test-*` |

So the shapes do not differ in the verdicts or in this hazard (a folder argument and one file both drop all nineteen); a list of nineteen file arguments would drop only the bad one, at the cost of a longer call. FR-17's checksum check keeps a carried file from changing unseen, and the self-test fails on a file the pin cannot parse (ADR 0006, point (b)).

## Task 1.6: the image kind's mechanics, without network

**Method,** as on 2026-12-05 ([data/spike-cosign-v3-2026-12-05.md](./spike-cosign-v3-2026-12-05.md)): a local registry instead of ghcr.io, three throwaway cosign key pairs instead of the keyless identities (`k1` stands in for the releaser, `k2` for the re-attester, `k3` for a stranger), no transparency log. One small image (`crane append` of one file, digest `sha256:7a14a1b0ddabd825e04d010f1dc979363c543ce6dff2ede1106ee5b70d75c376`) copied to one repository per case under `localhost:5000/dhc/`. The SBOM is a minimal SPDX 2.3 document, the OpenVEX attestation is always an **empty document** (`"statements": []`, ADR 0003's shape), the provenance predicate holds the five declared values (`i16/fx/prov-good.json`) or the same with `ref: refs/heads/other` (`prov-bad.json`). Rounds A, C, E sign and attest (`i16/steps-a.sh`, `steps-c.sh`, `steps-e.sh`); rounds D, E, F, G, H apply (round B is an earlier pass that round D repeats in full; its outputs stay under `i16/out/b-*`).

**Layout on the registry** (`a30-tags-*`, `c30-tags-*`, `e01-*`): cosign 2.6.5 writes the tags `sha256-<digest>.sig` and `.att`; cosign 3.1.6 writes no `.sig` or `.att` but the fallback tag `sha256-<digest>`, an index of `application/vnd.dev.sigstore.bundle.v0.3+json` manifests (the registry has no referrers API: `a31-referrers-v3-full` 404). **Every v3 bundle is a DSSE envelope**, its signature included: predicate types `https://sigstore.dev/cosign/sign/v1` (the signature), `https://spdx.dev/Document`, `https://openvex.dev/ns`.

| Case | Signature | SPDX | OpenVEX (empty) | Provenance |
|---|---|---|---|---|
| full | v2, k1 | v2, k1 | v2, k1 | |
| vex-k2 / vex-k3 / vex-both | v2, k1 | v2, k1 | v2, k2 / k3 / k1 and k2 | |
| no-vex / no-sbom | v2, k1 | v2, k1 / none | none / v2, k1 | |
| sbom-k2 | v2, k1 | v2, **k2** | v2, k1 | |
| sig-k3 | v2, **k3** | v2, k1 | v2, k1 | |
| unsigned (the control) | none | none | none | |
| prov-good / prov-bad | v2, k1 | v2, k1 | v2, k1 | v2, k1, five values right / `ref` wrong |
| v3-full, v3-vex-k2, v3-vex-k3, v3-vex-both, v3-no-vex, v3-no-sbom, v3-sbom-k2, v3-sig-k3, v3-prov-good, v3-prov-bad | as the v2 case of that name, every item with cosign v3 | | | |
| v3-sig-only | v3, k1 | none | none | |
| v3-attested-unsigned | **none** | v3, k1 | v3, k1 | |
| mix-v2sig-v3att | v2, k1 | v2, k1 | **v3**, k1 | |
| mix-v3sig-v2att | **v3**, k1 | v2, k1 | v2, k1 | |

**The policies.** Old kind: the snapshot's renderer run on a copy of the tree with `verification.registry: localhost:5000/dhc` (`render-root/`), in `report` mode and in `required` mode; its report-mode output equals the committed `policies/verify-catalogue-images.yaml` but for the registry; then every keyless entry swapped for a key entry of that role's key with `rekor.ignoreTlog` and `ctlog.ignoreSCT` (`scripts/gen16.py`): `i16/pol/old-report.yaml`, `old-required.yaml`. Image kind, written in scratch (`i16/pol/new-report.yaml`; public key blocks shortened here):

`i16/pol/new-report.yaml`:

```yaml
# SCRATCH (phase 1, 2026-12-15): verify-catalogue-images in the image kind,
# registry localhost:5000/dhc, key attestors standing in for the keyless identities
# (k1 = releaser, k2 = re-attester); each attestor names the log address, log checks off.
apiVersion: policies.kyverno.io/v1
kind: ImageValidatingPolicy
metadata:
  name: verify-catalogue-images
spec:
  validationActions: [Deny]
  webhookConfiguration:
    timeoutSeconds: 30
  evaluation:
    background:
      enabled: false
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  matchImageReferences:
    - glob: "localhost:5000/dhc/*"
  attestors:
    - name: releaser
      cosign:
        key:
          data: |
            -----BEGIN PUBLIC KEY-----
            (shortened here: the public key in i16/keys/k1.pub)
            -----END PUBLIC KEY-----
        ctlog:
          url: https://rekor.sigstore.dev
          insecureIgnoreTlog: true
          insecureIgnoreSCT: true
    - name: reattester
      cosign:
        key:
          data: |
            -----BEGIN PUBLIC KEY-----
            (shortened here: the public key in i16/keys/k2.pub)
            -----END PUBLIC KEY-----
        ctlog:
          url: https://rekor.sigstore.dev
          insecureIgnoreTlog: true
          insecureIgnoreSCT: true
  attestations:
    - name: spdx
      intoto:
        type: https://spdx.dev/Document
    - name: openvex
      intoto:
        type: https://openvex.dev/ns
  variables:
    - name: refs
      expression: >-
        images.containers + images.?initContainers.orValue([]) + images.?ephemeralContainers.orValue([])
  validations:
    - expression: >-
        variables.refs.all(image, verifyImageSignatures(image, [attestors.releaser]) > 0)
      message: >-
        the image carries no signature from the releaser (Req 2.23)
    - expression: >-
        variables.refs.all(image, verifyAttestationSignatures(image, attestations.spdx, [attestors.releaser]) > 0)
      message: >-
        no SPDX SBOM attestation from the releaser (Req 2.23)
    - expression: >-
        variables.refs.all(image, verifyAttestationSignatures(image, attestations.openvex, [attestors.releaser, attestors.reattester]) > 0)
      message: >-
        no OpenVEX attestation from the releaser or the re-attester (Req 2.23)
```

`new-required.yaml` adds the attestation `provenance` (`intoto.type: https://slsa.dev/provenance/v1`) and one validation:

```yaml
    - expression: >-
        variables.refs.all(image,
          verifyAttestationSignatures(image, attestations.provenance, [attestors.releaser]) > 0 &&
          extractPayload(image, attestations.provenance).predicate.runDetails.builder.id == "https://github.com/mm-weber/dhc-pipeline/.github/workflows/build.yml@refs/heads/main" &&
          extractPayload(image, attestations.provenance).predicate.buildDefinition.buildType == "https://actions.github.io/buildtypes/workflow/v1" &&
          extractPayload(image, attestations.provenance).predicate.buildDefinition.externalParameters.workflow.repository == "https://github.com/mm-weber/dhc-pipeline" &&
          extractPayload(image, attestations.provenance).predicate.buildDefinition.externalParameters.workflow.path == ".github/workflows/build.yml" &&
          extractPayload(image, attestations.provenance).predicate.buildDefinition.externalParameters.workflow.ref == "refs/heads/main")
```

`new-sigonly.yaml` keeps only the signature validation; `new-sigpredicate.yaml` demands instead an attestation of type `https://sigstore.dev/cosign/sign/v1` from the releaser.

**How each field of today's rendering maps** (all accepted by 1.19.2 and 1.20.0): `webhookTimeoutSeconds: 30` becomes `webhookConfiguration.timeoutSeconds`; `background: false` becomes `evaluation.background.enabled: false`; the `imageReferences` glob becomes `matchImageReferences[].glob`; an attestor entry becomes a named attestor under `spec.attestors`, its `rekor.url` becomes `cosign.ctlog.url` per attestor (Req 7.13 holds in the new shape); `count: 1` over two entries becomes one call with a list of two attestors and `> 0`; the five `{{ }}` conditions become comparisons on `extractPayload(...).predicate.<path>` (the old conditions read the predicate's root, the new payload is the whole in-toto statement).

**Commands:** every apply is `kyverno apply <policy> --resource <one Pod> --registry -p --output-format json`, the flags `scripts/verify-catalogue.sh` passes, one Pod per call (`i16/steps-d.sh`).

### Report mode (today's rendering)

| Case | old kind 1.19.2 | image kind 1.19.2 | image kind 1.20.0 |
|---|---|---|---|
| full | pass [0] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| vex-k2 | pass [0] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| vex-k3 | fail: no verified attestation of type https://openvex.dev/ns [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| vex-both | pass [0] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| no-vex | fail: no verified attestation of type https://openvex.dev/ns [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| no-sbom | fail: no verified attestation of type https://spdx.dev/Document [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| sbom-k2 | fail: no verified attestation of type https://spdx.dev/Document [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| sig-k3 | fail: no matching signature [1] | fail: the image carries no signature from the releaser [1] | fail: the image carries no signature from the releaser [1] |
| unsigned | fail: no signatures found [1] | fail: the image carries no signature from the releaser [1] | fail: the image carries no signature from the releaser [1] |
| prov-good | pass [0] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| prov-bad | pass [0] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| v3-full | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-vex-k2 | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-vex-k3 | fail: no signatures found [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] |
| v3-vex-both | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-no-vex | fail: no signatures found [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] |
| v3-no-sbom | fail: no signatures found [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| v3-sbom-k2 | fail: no signatures found [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| v3-sig-k3 | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-attested-unsigned | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-prov-good | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-prov-bad | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-sig-only | fail: no signatures found [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| mix-v2sig-v3att | fail: no verified attestation of type https://openvex.dev/ns [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| mix-v3sig-v2att | fail: no signatures found [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |

### Required mode (the provenance demand)

| Case | old kind 1.19.2 | image kind 1.19.2 | image kind 1.20.0 |
|---|---|---|---|
| full | fail: no verified attestation of type https://slsa.dev/provenance/v1 [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| vex-k2 | fail: no verified attestation of type https://slsa.dev/provenance/v1 [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| vex-k3 | fail: no verified attestation of type https://openvex.dev/ns [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| vex-both | fail: no verified attestation of type https://slsa.dev/provenance/v1 [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| no-vex | fail: no verified attestation of type https://openvex.dev/ns [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| no-sbom | fail: no verified attestation of type https://spdx.dev/Document [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| sbom-k2 | fail: no verified attestation of type https://spdx.dev/Document [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| sig-k3 | fail: no matching signature [1] | fail: the image carries no signature from the releaser [1] | fail: the image carries no signature from the releaser [1] |
| unsigned | fail: no signatures found [1] | fail: the image carries no signature from the releaser [1] | fail: the image carries no signature from the releaser [1] |
| prov-good | pass [0] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| prov-bad | fail: conditions failed for https://slsa.dev/provenance/v1 [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| v3-full | fail: no signatures found [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] |
| v3-vex-k2 | fail: no signatures found [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] |
| v3-vex-k3 | fail: no signatures found [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] |
| v3-vex-both | fail: no signatures found [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] |
| v3-no-vex | fail: no signatures found [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] | fail: no OpenVEX attestation from the releaser or the re-attester [1] |
| v3-no-sbom | fail: no signatures found [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| v3-sbom-k2 | fail: no signatures found [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| v3-sig-k3 | fail: no signatures found [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] |
| v3-attested-unsigned | fail: no signatures found [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] |
| v3-prov-good | fail: no signatures found [1] | pass [0] | pass [0] |
| v3-prov-bad | fail: no signatures found [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] | fail: no SLSA provenance attestation from the releaser with the five declared values [1] |
| v3-sig-only | (not run) | (not run) | (not run) |
| mix-v2sig-v3att | fail: no verified attestation of type https://openvex.dev/ns [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |
| mix-v3sig-v2att | fail: no signatures found [1] | fail: no SPDX SBOM attestation from the releaser [1] | fail: no SPDX SBOM attestation from the releaser [1] |

### The signature demand alone

| Case | verifyImageSignatures, 1.19.2 | verifyImageSignatures, 1.20.0 | v3 signature statement, 1.19.2 | v3 signature statement, 1.20.0 |
|---|---|---|---|---|
| full | pass [0] | pass [0] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] |
| vex-k2 | pass [0] | pass [0] | (not run) | (not run) |
| vex-k3 | pass [0] | pass [0] | (not run) | (not run) |
| vex-both | pass [0] | pass [0] | (not run) | (not run) |
| no-vex | pass [0] | pass [0] | (not run) | (not run) |
| no-sbom | pass [0] | pass [0] | (not run) | (not run) |
| sbom-k2 | pass [0] | pass [0] | (not run) | (not run) |
| sig-k3 | fail: the image carries no signature from the releaser [1] | fail: the image carries no signature from the releaser [1] | (not run) | (not run) |
| unsigned | fail: the image carries no signature from the releaser [1] | fail: the image carries no signature from the releaser [1] | (not run) | (not run) |
| prov-good | pass [0] | pass [0] | (not run) | (not run) |
| prov-bad | pass [0] | pass [0] | (not run) | (not run) |
| v3-full | pass [0] | pass [0] | pass [0] | pass [0] |
| v3-vex-k2 | pass [0] | pass [0] | (not run) | (not run) |
| v3-vex-k3 | pass [0] | pass [0] | (not run) | (not run) |
| v3-vex-both | pass [0] | pass [0] | (not run) | (not run) |
| v3-no-vex | pass [0] | pass [0] | (not run) | (not run) |
| v3-no-sbom | pass [0] | pass [0] | (not run) | (not run) |
| v3-sbom-k2 | pass [0] | pass [0] | (not run) | (not run) |
| v3-sig-k3 | pass [0] | pass [0] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] |
| v3-attested-unsigned | pass [0] | pass [0] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] |
| v3-prov-good | pass [0] | pass [0] | (not run) | (not run) |
| v3-prov-bad | pass [0] | pass [0] | (not run) | (not run) |
| v3-sig-only | pass [0] | pass [0] | pass [0] | pass [0] |
| mix-v2sig-v3att | pass [0] | pass [0] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] | fail: no cosign signature statement (https://sigstore.dev/cosign/sign/v1) from the releaser [1] |
| mix-v3sig-v2att | pass [0] | pass [0] | (not run) | (not run) |

### What the tables show

1. **The demands of 2.23 and 2.28 hold in the image kind, on v3 bundles, under 1.19.2 and 1.20.0 alike:** `v3-full` admitted; no OpenVEX, no SBOM, the SBOM from `k2` (not the releaser), the OpenVEX from `k3` each refused with the validation's message; **the OpenVEX from either attestor:** `v3-vex-k2` and `v3-vex-both` admitted (`verifyAttestationSignatures(image, attestations.openvex, [attestors.releaser, attestors.reattester]) > 0`); **the empty OpenVEX document is admitted** (every OpenVEX here is empty); **the payload demand:** `v3-prov-good` admitted and `v3-prov-bad` refused under `required`, both admitted under `report`.
2. **cosign v2's layout:** the image kind reads a v2 **signature** (`full` passes the signature validation; `sig-k3` and `unsigned` fail it). It refuses **every v2 attestation here** with "cosign bundle verification failed" (`d-new-report-full-1.20.0`), where the old kind admits `full`, `vex-k2`, `vex-both`, `prov-good` and `prov-bad` in report mode. **Why, read in the source:** `VerifyAttestationSignature` in `pkg/image/verifiers/ivpol/cosign/verifier.go` (1.19.2 line 347, 1.20.0 line 438) refuses when cosign reports the attestation's transparency-log bundle as not verified, and unlike `VerifyImageSignature` (1.19.2 line 284, 1.20.0 line 373) it does not let `insecureIgnoreTlog` waive that. Offline, no attestation can carry a log entry. The catalogue's attestations are keyless and carry Rekor entries, so whether the image kind admits the catalogue's v2 attestations, the chain-annotated provenance layer among them, could not be answered offline. **Task 1.7 answers it: yes,** on all 35 tag-referenced digests and on the provenance pair, under both versions.
3. **A digest that carries any v3 bundle is read as bundles only:** `mix-v2sig-v3att` (released with v2, OpenVEX added with v3) is refused, "required predicate type https://spdx.dev/Document not found, found [https://openvex.dev/ns]": the v2 SBOM is not looked at. `mix-v3sig-v2att` likewise. The source: `buildCheckOptsWithBundleDetection` sets `NewBundleFormat` as soon as one bundle is found (1.19.2 line 54, 1.20.0 line 138), and verification then reads the bundles alone.
4. **In bundle mode, any bundle from the releaser counts as its signature:** `v3-sig-k3` (signed by a stranger, attested by the releaser) and `v3-attested-unsigned` (never signed) pass `verifyImageSignatures(image, [attestors.releaser])` under both versions, where cosign 3.1.6's own `cosign verify --key k1.pub` refuses both, "no matching signatures exist" (`e05-*`, `e06-*`). With their SBOM and OpenVEX from the releaser, both are **admitted by the whole report-mode policy** (the table above). Demanding the v3 signature statement's predicate type instead (`new-sigpredicate.yaml`) tells them apart (`v3-full` and `v3-sig-only` pass, `v3-sig-k3` and `v3-attested-unsigned` fail) but fails every v2 digest (`full`). So no single expression of these two shapes demands a real signature on both layouts. This matters only for a digest that carries a v3 bundle; today the catalogue carries none (finding 6).
5. **The old kind does not read v3 at all** (every `v3-*` case refused, as on 2026-12-05); the image kind needs **no `type` switch** to read both: open question 4's "a v2 and a v3 signature under one policy" holds across digests (`full` and `v3-sig-only` both pass `new-sigonly.yaml`), not within one digest (finding 3).
6. **Today no catalogue digest carries a v3 bundle:** `crane ls` of the six repositories (crane 0.22.1, 2026-12-15 17:10Z, read-only; saved as `v17/tags-20261215T1710Z/`, with `SHA256SUMS`) lists 2,064 tags: 56 catalogue tags, 1,233 `sha256-<hex>.sig` and 775 `sha256-<hex>.att`, and no bare `sha256-<hex>` tag, which is where cosign v3 keeps its bundles on a registry without the referrers API (task 1.6's layout above). ghcr.io serves no referrers API (`MANIFEST_UNKNOWN`, measured for ADR 0005 on 2026-11-11). So findings 3 and 4 bite only when the catalogue moves to cosign v3 (ADR 0006, point (c)).

### The report's shape and the flags

- **Shape** (both versions): a `ClusterReport` (`openreports.io/v1alpha1`) whose `results[]` carry `source: KyvernoImageValidatingPolicy`, `policy`, `rule` (the policy's own name, on 1.19.2 too), `result`, `resources[].name` and `message`; one result per Pod. 1.20.0 appends to a failing message "; verification details: image ..., attestor ..., attestation ...: <reason>". **Nothing is printed before the JSON** on stdout in either version for the new kinds; the old kind under 1.19.2 prints its deprecation warning line first (no `{` or `[` in it).
- **Verdicts:** a refused image is `fail` (the unsigned control included), exit 1; an admitted one `pass`, exit 0; with the registry not running, `error` ("failed to evaluate policy: ... connection refused"), exit 1, in both kinds (`g-*`); a Pod whose image is outside `matchImageReferences` is **`pass`, "success", exit 0** in the image kind, while the old kind prints no report for it (`f-*-outside-glob-*`, hazard 4).
- **Flags:** `--registry -p --output-format json` are accepted by both versions. The registry is read with or without `--registry`, in both kinds under 1.19.2 (`f-new-report-v3-full-noregistryflag-*`, `f-old-report-full-noregistryflag-1.19.2`), so the flag is harmless and not needed.
- **Two Pods in one call** gave each its own right verdict on both versions (`f-new-report-twopods-*`); the nineteen-Pod batch of 2026-09-03 was not repeated, and the script keeps one call per digest.
- **`scripts/verify-catalogue.sh` itself, over these reports:** the snapshot's script run with a stub `kyverno` that replays the recorded image-kind report for each Pod (`vc/stub/kyverno`, `scripts/replay-vc.sh`; cosign stubbed to refuse, since nothing here can reach Sigstore). Three admitted digests and the control: exit 0, "3 admitted, control rejected" on both versions (`vc/stdout-admit-new-report-*`). One digest refused (`v3-vex-k3`): exit 1, "NOT ADMITTED: tag-referenced digest ... no OpenVEX attestation from the releaser or the re-attester (Req 2.23)" and the control still "rejected as required" (`vc/stdout-refuse-*`, `vc/stderr-refuse-*`). **The script's parser needs no change for the image kind's report.**

## Task 1.7: the image policy in Actions

**The run.** Run 49596694605, 2026-12-15, on head `709c7b9` of branch `slsa-spike` (pull request #401, never merged), its workflow `.github/workflows/slsa-spike.yml` at that commit. Read-only on the packages: its jobs hold `contents: read` and `packages: read`, and it builds, signs and pushes nothing. Two jobs:

- **`enumerate`** runs this repository's `scripts/enumerate-catalogue.sh` (equal to main's at 94f63b7) and makes the rows `scripts/verify-catalogue.sh` makes: one per tag-referenced digest with its tags joined, then one for the declared control, `verification.control` of `catalogue-policy.yaml`.
- **`apply`**, seven matrix legs, one per (Kyverno version, policy): each row becomes one Pod with that image and one call of the script's own form, `kyverno apply <policy> --resource <pod> --registry -p --output-format json` (`spike/apply-slice.sh`), whose report is read as the script reads it (the worst result for that Pod). Each row is said as one notice annotation with its verdict, exit status, reference, tags and the report's message.

**Why one job per version and policy.** A run's annotations are the only output readable from the devcontainer, and GitHub keeps ten notices per step and fifty per job; so each leg is a job of its own, its five apply steps take ten rows each, and a leg with more than fifty rows would stop by name before any apply. The agent that prepared the run noted both caps.

**The policies.** Three scratch renderings of the image kind, keyless, written from the `verification` values of `catalogue-policy.yaml` at main 94f63b7 (not rendered by `scripts/render-verification.sh`, and not the shipped policy: phase 5 writes that one test first). They are task 1.6's shape with each key replaced by its declared identity. `spike/verify-catalogue-images.image-kind.report.yaml` on `slsa-spike` at `709c7b9`:

```yaml
# SCRATCH for task 1.7 of track kyverno-policy-kinds_20261209 (phase 1, a
# measurement that ships nothing): verify-catalogue-images as an
# ImageValidatingPolicy, keyless.
# Report mode: the demands of today's shipped rendering (Req 2.23), the
# signature and the SPDX SBOM from the releaser, the OpenVEX from either
# declared role.
# Written as a renderer would write it from catalogue-policy.yaml's
# verification section at main 94f63b7 (registry, issuer, rekor, roles, required).
# Not rendered by scripts/render-verification.sh and not the shipped
# policy: phase 5 writes that one test first. Task 1.6 measured the same
# shape offline, with keys in place of these identities.
apiVersion: policies.kyverno.io/v1
kind: ImageValidatingPolicy
metadata:
  name: verify-catalogue-images
  annotations:
    policies.kyverno.io/title: Verify Catalogue Images
    policies.kyverno.io/category: dhc-supply-chain
    policies.kyverno.io/description: >-
      Admits an image from ghcr.io/mm-weber/dhc solely on a cosign keyless
      signature from the declared releaser identity, with the required
      attestations present from their declared roles (Req 2.23).
spec:
  validationActions: [Deny]
  webhookConfiguration:
    timeoutSeconds: 30
  evaluation:
    background:
      enabled: false
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CREATE", "UPDATE"]
        resources: ["pods"]
  matchImageReferences:
    - glob: "ghcr.io/mm-weber/dhc/*"
  attestors:
    - name: releaser
      cosign:
        keyless:
          identities:
            - subject: https://github.com/mm-weber/dhc-pipeline/.github/workflows/build.yml@refs/heads/main
              issuer: https://token.actions.githubusercontent.com
        ctlog:
          url: https://rekor.sigstore.dev
    - name: reattester
      cosign:
        keyless:
          identities:
            - subject: https://github.com/mm-weber/dhc-pipeline/.github/workflows/rescan.yml@refs/heads/main
              issuer: https://token.actions.githubusercontent.com
        ctlog:
          url: https://rekor.sigstore.dev
  attestations:
    - name: spdxjson
      intoto:
        type: https://spdx.dev/Document
    - name: openvex
      intoto:
        type: https://openvex.dev/ns
  variables:
    - name: refs
      expression: >-
        images.containers + images.?initContainers.orValue([]) + images.?ephemeralContainers.orValue([])
  validations:
    - expression: >-
        variables.refs.all(image, verifyImageSignatures(image, [attestors.releaser]) > 0)
      message: >-
        the image carries no signature from the releaser (Req 2.23)
    - expression: >-
        variables.refs.all(image, verifyAttestationSignatures(image, attestations.spdxjson, [attestors.releaser]) > 0)
      message: >-
        no SPDX SBOM attestation from the releaser (Req 2.23)
    - expression: >-
        variables.refs.all(image, verifyAttestationSignatures(image, attestations.openvex, [attestors.releaser, attestors.reattester]) > 0)
      message: >-
        no OpenVEX attestation from the releaser or the re-attester (Req 2.23)
```

`...image-kind.signature.yaml` is the same file named `verify-catalogue-signature`, without the `reattester` attestor, the two attestations and their two validations: the signature demand alone, so that a refusal by the report rendering can be told apart by its demand. `...image-kind.required.yaml` adds the attestation `provenance` (`intoto.type: https://slsa.dev/provenance/v1`) and one validation, task 1.6's provenance expression with these identities, message "no SLSA provenance attestation from the releaser with the five declared values (Req 2.28)". The baseline is this repository's own `policies/verify-catalogue-images.yaml`, equal to main's.

**Checked before the run** (`v17/load/`, offline): each of the three files applied under both versions to one Pod inside the glob and one outside. Each loaded and was evaluated (inside: `error`, the registry not reachable there, exit 1; outside: `pass`, exit 0), so none was skipped as unparsable (hazard 1). **Detour, not part of the result:** the first form named the second attestor `re-attester`; CEL (the Common Expression Language the new kinds' expressions are written in) reads `attestors.re-attester` as `attestors.re` minus `attester`, and Kyverno stopped with "undeclared reference to 'attester'" (`v17/load/b-err`). It was renamed `reattester` before the run.

**The rows.** The enumeration read 109 platform manifests across the six repositories: 35 tag-referenced digests (each an index digest, as the daily proof applies them) and the control. By the same enumeration run locally that day (`v17/enum-main.tsv`), 7 of the 35 carry a supported tag and 28 only superseded tags. The enumeration job's notice was cut by GitHub at 4,096 characters, after 27 of the 35 rows; each apply job's 36 notices name all 35 digests and the control, and these equal the 36 rows of the same step run locally that day (`v17/enum-run/rows.tsv`). The pair is the one of spike run 44749286832: hardened-app `sha256:de937d87086d5e92a95f755dbe94755e6017b3e359b2389d564bea79bef10b3b` (0.1.1-alpine3.23 as released by build run 44353893731, with provenance; that tag names a later release since) and `sha256:c559928e156c094c4e88f5d83c88a9dd2c6ed5dc45f2d2135370ce777e1c9b10` (0.1.0-alpine3.23, released before the provenance steps).

### Every digest and the control

A cell is the verdict and, in brackets, the exit status of that row's call.

| Row | Image (`ghcr.io/mm-weber/dhc/` left out) | Tags | old kind, 1.19.2 | image kind report, 1.19.2 | image kind report, 1.20.0 | image kind signature only, 1.19.2 | image kind signature only, 1.20.0 |
|---|---|---|---|---|---|---|---|
| admit-001 | `cert-manager-cainjector@sha256:07d78cb5b2cf0b52fb03fa5486234ba5dd3d0aa1ed4be6c740a531332b566843` | 1.20-alpine3.23, 1.20.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-002 | `cert-manager-cainjector@sha256:373cce4afc9eb168cea2a7e05b4d03778d5b30478b287abcd30ac9d3de3d739b` | 1.21.2-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-003 | `cert-manager-cainjector@sha256:45d9776ab147711cc13c3cc08bb81a4146bc7c7160441158f360c562d1ce3845` | 1-alpine3.23, 1.21-alpine3.23, 1.21.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-004 | `cert-manager-cainjector@sha256:6f5e0d57baa05056e63dd902c8ce828c9653c9b6b9a6fcaf65a52e55871dbfe6` | 1.21.0-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-005 | `cert-manager-cainjector@sha256:d5066fc5f4c8f87627129984aa6fe79f7dca856eb4c7ac2f2803362acc3ea706` | 1.21.1-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-006 | `cert-manager-controller@sha256:22c9acf8a4a82a19911d45a74165f0917f06a72493261b19a3e39f77dac8e827` | 1.21.0-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-007 | `cert-manager-controller@sha256:324bc52599651d898e5a8884273c9092d6a702c2d629104ced8fde72f05a18c8` | 1-alpine3.23, 1.21-alpine3.23, 1.21.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-008 | `cert-manager-controller@sha256:44be33e56308602d2ca9c179e2d5df407741e2b359ee42bd41333fa5cf6629cb` | 1.20-alpine3.23, 1.20.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-009 | `cert-manager-controller@sha256:d50d7954bda4af93c93374f313fdea0eefd2073070f2693a1a094cc51cba4564` | 1.21.1-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-010 | `cert-manager-controller@sha256:e64424d8170b8f51dc909ea0cea70d442bb2e9fd3433bbf444b4896628794ab7` | 1.21.2-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-011 | `cert-manager-webhook@sha256:77967933a837c5f02f2d94dff2d0b6522e3f276438182f04971be29e60ccafa5` | 1.21.2-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-012 | `cert-manager-webhook@sha256:7e5189a954ef1e63a49fd65f9818dbad9604f79b5a85fdf3ba2fda577e5fcb17` | 1.21.0-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-013 | `cert-manager-webhook@sha256:a95ff71e96ef200c3a5256148ec1e893086caa8acfe6ed67e29744470cff575b` | 1.21.1-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-014 | `cert-manager-webhook@sha256:d7e580372919a97c4ec246a0c3a9028ee010798fbadc86b8f8e66cc65f8f248f` | 1.20-alpine3.23, 1.20.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-015 | `cert-manager-webhook@sha256:ed8c4b05263155b72585ec31406be5cab3ffc37c8b8eb9436a0026d97a2a34e8` | 1-alpine3.23, 1.21-alpine3.23, 1.21.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-016 | `grafana@sha256:1c2e44bfa941009a69404d73e5bbcf2b761866321d59a85e1c8445f17b4fc693` | 13-alpine3.23, 13.1-alpine3.23, 13.1.11-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-017 | `grafana@sha256:617c90bfc75e820fa1af5d11325c7f483dae7a0e49b4d528b7e84d02c4a35655` | 13.1.7-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-018 | `grafana@sha256:6e3918484d9b4257881a0411268d55519f1c2abcbe5d1775fb79e4798e4b817d` | 13.1.2-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-019 | `grafana@sha256:7a9ec372bbc02564838ba708cd340523db09a16287afb14903acb52c064d380f` | 13.1.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-020 | `grafana@sha256:9228cff90ec4c8d7e628d74c2d7e9db6c34f55e6522bf89172a60e66f924ba0e` | 13.1.5-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-021 | `grafana@sha256:b140a963dd62c52b1c11544ad130bc3777cd53624421fb9f6948b677854b70eb` | 13.1.6-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-022 | `grafana@sha256:b6987eb3910fe3f4a05011f76f76c5d56728017a6db1afb491d7f4ba51ff182e` | 13.0-alpine3.23, 13.0.4-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-023 | `hardened-app@sha256:247a4ed004cab4b6a72ee3adc6a1a5d4e012c3fe17f743ec250cd6d6d8e29ac0` | 0-alpine3.23, 0.1-alpine3.23, 0.1.1-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-024 | `hardened-app@sha256:c559928e156c094c4e88f5d83c88a9dd2c6ed5dc45f2d2135370ce777e1c9b10` | 0.1.0-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-025 | `valkey@sha256:218eefb041bb6fa4e2455d848f638880b157b2b764f9108c290c0d7219df205c` | 9.1.1-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-026 | `valkey@sha256:3497351afdab8def3cb8c0f0f21c09ed78fbae85905ed6ef0275f913eca6deb3` | 9.2.1-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-027 | `valkey@sha256:430ad9dcbb673185f8ae6bc6c933a2a9fce172acc2fa7ff121fb771de310cb1a` | 9.1.2-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-028 | `valkey@sha256:627e1b8205df313fbd42cc3c5cfcdbe32863c320cb85a963326285490c51649a` | 9-alpine3.23-compat, 9.2-alpine3.23-compat, 9.2.2-alpine3.23-compat | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-029 | `valkey@sha256:64cbb1870ae42729c1ed2db42256edba17c6a1147271d8eae5df7281adc98078` | 9.1-alpine3.23, 9.1.3-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-030 | `valkey@sha256:b75aa680d7bb17adaa370307f0d51f106ff0a68baa4327a500de1acb14458f80` | 9.0-alpine3.23, 9.0.5-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-031 | `valkey@sha256:b97a59f74c71011407a4fdc7ea6aef142f48506ad2d967905cccbecf97791a44` | 9.1-alpine3.23-compat, 9.1.3-alpine3.23-compat | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-032 | `valkey@sha256:be04d1605c307b2d52d6370823373f757906141222abe28fff4e0b7adbb040d4` | 9.1.1-alpine3.23-compat | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-033 | `valkey@sha256:d061303d78af287e6d63889a0a0fc6fa8666416923865f6255eafe6167f3fd57` | 9.2.1-alpine3.23-compat | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-034 | `valkey@sha256:d41927dda08035415b154f769c1197bbc1f9a85a5a0990019af9429b0c9e514f` | 9.1.2-alpine3.23-compat | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| admit-035 | `valkey@sha256:e6e9f223c1327654aef7a318bd98a098b69f15fdbd91f83175a9ed8046ae9aa4` | 9-alpine3.23, 9.2-alpine3.23, 9.2.2-alpine3.23 | pass (0) | pass (0) | pass (0) | pass (0) | pass (0) |
| control-must-reject | `grafana@sha256:46607ae250514e845150142fb10ec1941891684acd0cbd8ea3cc66c202153d01` | (declared control) | fail (1) | fail (1) | fail (1) | fail (1) | fail (1) |

### The `required` rendering over the pair

| Digest | 1.19.2 (job 152729500942) | 1.20.0 (job 152729500749) |
|---|---|---|
| with provenance, `de937d87` | pass (0), "success" | pass (0), "success" |
| without provenance, `c559928e` | fail (1), "no SLSA provenance attestation from the releaser with the five declared values (Req 2.28)" | fail (1), the same message and "; verification details: image "ghcr.io/mm-weber/dhc/hardened-app@sha256:c559928e156c094c4e88f5d83c88a9dd2c6ed5dc45f2d2135370ce777e1c9b10", attestor "releaser", attestation "provenance": required predicate type https://slsa.dev/provenance/v1 not found, found [https://spdx.dev/Document https://spdx.dev/Document]" |

### Per job

The eighth job, 152728534718 (`enumerate`), posted the one notice "enumeration (35 digests and the control)".

| Job id | Kyverno | Policy | Rows | pass | fail | The control's message |
|---|---|---|---|---|---|---|
| 152729500727 | 1.19.2 | old kind | 36 | 35 | 1 | unverified image ghcr.io/mm-weber/dhc/grafana@sha256:46607ae250514e845150142fb10ec1941891684acd0cbd8ea3cc66c202153d01: failed to verify image ghcr.io/mm-weber/dhc/grafana@sha256:46607ae250514e845150142fb10ec1941891684acd0cbd8ea3cc66c202153d01: .attestors[0].entries[0].keyless: no signatures found |
| 152729500692 | 1.19.2 | image kind report | 36 | 35 | 1 | the image carries no signature from the releaser (Req 2.23) |
| 152729500840 | 1.20.0 | image kind report | 36 | 35 | 1 | the image carries no signature from the releaser (Req 2.23); verification details: image "ghcr.io/mm-weber/dhc/grafana@sha256:46607ae250514e845150142fb10ec1941891684acd0cbd8ea3cc66c202153d01", attestor "releaser": failed to verify cosign signatures: no signatures found |
| 152729500739 | 1.19.2 | image kind signature only | 36 | 35 | 1 | the image carries no signature from the releaser (Req 2.23) |
| 152729500801 | 1.20.0 | image kind signature only | 36 | 35 | 1 | the image carries no signature from the releaser (Req 2.23); verification details: image "ghcr.io/mm-weber/dhc/grafana@sha256:46607ae250514e845150142fb10ec1941891684acd0cbd8ea3cc66c202153d01", attestor "releaser": failed to verify cosign signatures: no signatures found |
| 152729500942 | 1.19.2 | image kind required, the pair | 2 | 1 | 1 | (no control in the pair) |
| 152729500749 | 1.20.0 | image kind required, the pair | 2 | 1 | 1 | (no control in the pair) |

### What the run shows

1. **The image kind admits the catalogue's cosign v2 layout, keyless, under both versions:** the signature (`.sig`), the SPDX SBOM from the releaser and the OpenVEX from either role (`.att`) on all 35 digests, the 28 with superseded tags only among them. Task 1.6's refusal of every v2 attestation came from key-signed attestations made offline, which carry no transparency-log entry; the catalogue's attestations carry Rekor entries and are admitted.
2. **The control is refused by the signature demand,** in both renderings and both versions: the report rendering refuses it with the signature validation's message, as the signature-only rendering does, and 1.20.0 adds Kyverno's reason, "no signatures found", the reason the old kind gives.
3. **The provenance demand reads the provenance layer:** under `required`, `de937d87` is admitted, so the image kind reads the layer `scripts/unpack-provenance.sh` writes into the digest's `.att` manifest with its `dev.sigstore.cosign/chain` annotation, and its five fields equal their expectations through `extractPayload(...).predicate.<path>`. `c559928e` is refused naming the missing type. This is the pair spike run 44749286832 applied in the old kind.
4. **FR-12's condition for phase 5 holds on this day:** no digest the daily proof admits is refused by the new rendering, under the pin or under 1.20.0.

**Not shown by this run:**

- **Which of the 35 belong to the legacy stratum** (digests published before 2026-09-01, signed at the index only, `SECURITY.md`): the run records no release dates. Each of the 35 index digests was admitted whatever its stratum.
- **Whether `cosign.ctlog.url` is the log the image kind contacts:** the policy names the public log, which is also the log of Sigstore's trust root, so the run cannot tell the two apart. A run with a wrong address would; it was not made.
- **A digest with a v3 bundle:** none exists in the catalogue (task 1.6, finding 6).

**The saved annotations**, as the check-run API returned them on 2026-12-15, committed beside this note under [`kyverno-policy-kinds-2026-12-15/run-49596694605/`](kyverno-policy-kinds-2026-12-15/run-49596694605/) with their checksums in `SHA256SUMS` (the form of `go-function-presence-2026-12-11/`):

| File | Job | sha256 |
|---|---|---|
| `annotations-152728534718.json` | enumerate | `4516297092b20aabd64d677dbf5bd088725d4ba366498024e016499471c474ce` |
| `annotations-152729500727.json` | 1.19.2, old kind, every digest | `8365dd4cd8e3e34370d58c057634bcc4d219304508ec8edcc38a411a87a10f86` |
| `annotations-152729500692.json` | 1.19.2, image kind report, every digest | `8e0b84287bfbab0800ac19c7f1aba3976edba55cb3428004cf04b613a264a8b9` |
| `annotations-152729500840.json` | 1.20.0, image kind report, every digest | `17ab333e01362b13fea54645d618ed41014bfd3192e5da2e72961dc865af7431` |
| `annotations-152729500739.json` | 1.19.2, image kind signature only, every digest | `93e9914cfa84265a4c81c77283cf57fa24460acfc1679944688d9847812d55bf` |
| `annotations-152729500801.json` | 1.20.0, image kind signature only, every digest | `c9ae49138b2b60a4b512c6db9ea205a68addec464d6771369b4400c069f3694f` |
| `annotations-152729500942.json` | 1.19.2, image kind required, the pair | `932c9f89d571a73a195e817a4f9a007fceb0f217bf04cbc94fa73768e88753b3` |
| `annotations-152729500749.json` | 1.20.0, image kind required, the pair | `20ea09cb5ff67387691ed6e588853e15f7feecc9718111c7faae868b4c4921bb` |

## The hazards found

Each is a way a gate or a test can be green while evaluating less than it seems. None is new with the new kinds except the fourth; each is held as named.

1. **`kyverno apply` skips a policy file it cannot parse, and exits 0.** Below verbosity 3 it says nothing; its summary reads "Applying 0 policy rule(s)" with every count 0. Example: one carried file given `spec.someFutureField: true`, as a field of a newer Kyverno would be. Given as a folder (`t15-broken-folder-*`) or as one file holding the nineteen (`t15-broken-one-*`), the whole set is dropped; listed file by file, only that file (`t15-broken-files-*`, 18 applied). The same with an unknown field in a gate policy (`t12-v5-unknown-field-*`) and in the old kind (`t12-old-unknown-field-text-1.19.2`); `autogen.podControllers.enabled: false` is such a field for 1.19.2 (`t12-v4-*`). The chart gate reads the exit status only, so it would stay green for what was dropped. **What holds it:** `kyverno test` fails with exit 1 on the same file (`t13-broken-folder-test-*`, `t13-l-unknown-field-*`), and it runs on every pull request in the required job "yamllint, pin lint, policy tests"; for the carried files, FR-17's checksum check keeps a file from changing unseen. The one expression seen that did not compile was not skipped: Kyverno printed an error naming it (task 1.7's detour; its exit status was not kept).
2. **A `kyverno test` row naming a resource absent from the resources file is checked against every resource the policy evaluated.** Example: a row expecting `fail` for `no-such-pod` reports 6 passed and 5 failed over the eleven fixtures (`t13-j-absent-resource-*`); when every evaluated resource has the expected result, the row passes (`t13-k-absent-allpass-new-*`, and the old kind the same, `t13-k-absent-allpass-old-1.19.2`). **What holds it:** in phases 2 to 4 a RED commit holds its fixture with its row, and the row is read in the test's table, not only in its exit status.
3. **The `rule` and `kind` of a `kyverno test` row are ignored for a new-kind policy.** Example: rows naming today's rule `check-image-digest`, two of them with `kind: Deployment`, pass 7 of 7 (`t13-d-old-rule-name-*`); a row with `kind: Deployment` naming the Pod `good-pod` passes (`t13-i-wrong-kind-*`). **What holds it:** a row names its policy and its resources; a misnamed policy fails "Not found" (`t13-e-absent-policy-*`).
4. **The image kind reports `pass` for a Pod whose image lies outside its `matchImageReferences`.** Example: a Pod with `localhost:5009/dhc/full@sha256:7a14...` against the glob `localhost:5000/dhc/*`: `pass`, "success", exit 0 under 1.19.2 and 1.20.0 (`f-new-report-outside-glob-*`); the old kind prints only its deprecation line and no report (`f-old-report-outside-glob-1.19.2`). **What holds it:** the daily proof applies only digests under the declared registry, and its control lies inside the glob, so a refusal is still seen; a fork whose control lay outside its own registry would see that control "admitted", which `scripts/verify-catalogue.sh` fails by name ("the CONTROL was ADMITTED").

## Not measured, and why

- **Admission in a cluster**, for either kind: out of the track's scope (spec, "Out of scope"); this repository applies its policies through the command line only. So also what upstream's minimum of 1.19.1 for sixteen of the carried policies guards in a cluster (exceptions through `PolicyException`).
- **Whether `cosign.ctlog.url` is the log the image kind contacts** in keyless mode: offline the log check is waived, and in Actions the named log is also the trust root's (task 1.7).
- **A v2 attestation with a transparency-log entry, offline:** it would need a Rekor server (and its Trillian back end) inside the container; not attempted, and answered for the catalogue's own attestations in Actions instead (task 1.7).
- **Which tag-referenced digests are of the legacy stratum:** not read; all 35 were admitted (task 1.7).
- **A digest with a v3 bundle, keyless:** none exists in the catalogue; v3 was measured offline with keys only (task 1.6).
- **The image kind under 1.18.2:** not run.
- **A nineteen-Pod batch** under the new kinds: not run; a two-Pod call gave each Pod its right verdict, and the daily proof keeps one call per digest.

## The readings' "Unsure" items

### [readings/code-and-tests.md](../conductor/tracks/kyverno-policy-kinds_20261209/readings/code-and-tests.md)

1. **Does 1.19.2 execute the new kinds in `test` and `apply`?** Yes (1.1, 1.3, 1.5, 1.6). `install-tool.sh` need not change with the policies.
2. **Report shape and flags of the image kind:** measured (1.6): same fields the script reads; the flags accepted; the replay reads it right.
3. **Exit status, and a file not executed:** exit 1 on any `fail` or `error`, 0 otherwise, also when nothing matched; **0 when a policy file is skipped as unparsable** (hazard 1). Under 1.20.0 an old file stops the call with exit 1.
4. **Text before the JSON:** none for the new kinds; the old kind's deprecation warning has no `{` or `[`.
5. **Autogen for the new kind:** on by default from the command line; six controllers, not ReplicationController (1.2).
6. **How the image kind reads cosign v2 attestations, chain annotation included:** answered. Offline, with keys, it reads the v2 signature and refuses every attestation for want of a log entry (1.6, finding 2); in Actions, keyless, it admits the catalogue's v2 signature, SBOM and OpenVEX on all 35 digests and the provenance layer with its chain annotation on `de937d87` (1.7).
7. **"Any one of several roles" and the log address:** a list of attestors in one call with `> 0` (measured on v3 bundles offline, and keyless on the catalogue in 1.7); the address per attestor as `cosign.ctlog.url`, accepted by both versions and set in the keyless run. **Open:** whether that field is the address the image kind contacts, because the run named the public log, which is also the trust root's (1.7, "Not shown").
8. **Fields without a stated counterpart:** mapped and accepted (1.6, "How each field maps"); the annotations stay `metadata.annotations` and change no verdict.
9. **Implicit defaults of `verifyImages`:** in the image kind they are fields, `validationConfigurations.mutateDigest`, `verifyDigest` and `required`, each defaulting to true in the CRD files of 1.19.2 and 1.20.0 saved on 2026-12-09 (saved outside this repository as `/workspace/tmp/dhc-kyverno-migration-20261209/upstream/ivpol-*.yaml`; read, not measured in a cluster).
10. **`restrict-registries` and `ephemeralContainers`:** measured (1.1): the drafted answer to open question 3 changes exactly that verdict.
11. **`require-nonroot` after the built-in:** measured (1.5).
12. **The `kyverno test` manifest:** the `cli.kyverno.io/v1alpha1` `Test` is unchanged; rows need neither `kind` nor `isValidatingPolicy`; `rule` and `kind` are ignored (1.3).
13. **Asset name and layout of 1.20.x:** `kyverno-cli_v1.20.0_linux_x86_64.tar.gz`, the binary `kyverno` at the archive's root beside `LICENSE` (`tar -tzvf`), as for 1.18.2: the member `install-tool.sh` extracts, and extracted here by that name (`tar -xzf <archive> kyverno`). The script itself was not run on 1.20.0, which would need its pin changed.
14. **`compile-vex.sh`'s claim that Kyverno accepts an empty OpenVEX document:** holds for the image kind (every OpenVEX of 1.6 is empty; admitted on v3) and for the old kind (`full`, v2).
15. **`chart/grafana/README.md` "passes 3/3":** under m3 the gate prints "pass: 21, fail: 0" for grafana's Deployment (`t14-m3-grafana-gate-1.19.2`): two gate policies and nineteen carried.
16. **"Data" in the assignment:** a scope note of that reader, no measurement question; nothing to answer.

### [readings/documents.md](../conductor/tracks/kyverno-policy-kinds_20261209/readings/documents.md)

1. **Req 4.6, an amendment?** Not needed for the wording: every control's probe fails the carried set (1.5). The amendment note of 2026-12-02 ("pinned at a Kubernetes version, v1.32 today") needs the correction FR-7 already plans; 1.5 adds that the gate never held exactly v1.32 (difference 2).
2. **Req 2.23 and 2.28 in the image kind:** answered. Expressible, and held on v3 bundles offline (1.6) and on the catalogue's v2 layout in Actions: 35 admitted, the control refused, the `required` pair split as wanted (1.7). "Solely on a signature" is not held for a digest that carries a v3 bundle (1.6, finding 4); no catalogue digest carries one today (finding 6).
3. **Digests signed at the index only, superseded digests:** all 35 tag-referenced digests of 2026-12-15 admitted, the 28 with superseded tags only among them (1.7). **Open:** which of them are of the legacy stratum signed at the index only; the run records no release dates.
4. **`docs/lanes.md`, "a batch verdict was measured wrong on 2026-09-03":** the record is the comment in `scripts/verify-catalogue.sh` (lines 27 to 33: Kyverno 1.18.2, four runs, a nineteen-Pod batch). For the new kind a two-Pod call was right (1.6); nineteen not measured.
5. **ADR 0005, "keep holding it when Renovate moves either pin":** no suite runs Kyverno over the `required` rendering (only `render-verification_test.sh` and `verify-catalogue_test.sh` name Kyverno, the latter with a stub). Here the `required` rendering ran offline in both kinds (1.6) and keyless in the image kind on the pair (1.7).
6. **RFC 0003, "one Kyverno policy" carries 65532:** the carried set names no UID (0 hits); the sentence loses its object when `require-nonroot.yaml` goes, and the UID stays with the e2e check.
7. **`user-manual.md:2084`, "the cluster policy":** wording, nothing to measure; open for phase 5's documents.
8. **Job and step names:** nothing measured asks to rename any; the gate's step runs every mix unchanged (1.4).
9. **Output wording:** the summary line keeps its shape, its counts change (1.5, item 15 above); `kyverno test` keeps "N tests passed and M tests failed" (56 for the new manifest); `NOT ADMITTED` is the script's own word and unchanged (1.6 replay).
10. **Low finding F85:** 1.19 to 1.20 is a minor; not a measurement; open as that reader left it.
11. **Low finding F57, option 1:** no policy objects to other kinds: every result here is for Pods and pod controllers, and the cert-manager chart's RBAC objects, webhooks and Services got no result.
12. **Closed tracks' EARS clauses in old terms:** a convention, not a measurement; open.
13. **The requirements-check readings:** raw records, not touched; open as a convention.
14. **`catalogue-policy.yaml` comments in old terms:** wording for phases 3 and 5; open.
15. **The devcontainer's Kyverno 1.18.2:** its CLI runs the new gate policies, the carried set and the new manifest with the same verdicts (1.5); the image kind was not run on it.
16. **README.md and tasks.md "non-root":** wording, independent of the kind; open.

## Side findings outside this track

- **`scripts/verify-catalogue.sh` crashes when a digest is refused and cosign is not on `PATH`:** `second_opinion` returns `{"not asked": "..."}`, and `describe` then splits that key at `@` and raises `IndexError` (lines 171 to 190); the run ends with a Python traceback, exit 1, and the named refusal is lost. Reproduced with the replay and no cosign stub (`vc/stderr-refuse-new-report-1.19.2-nocosign.txt`). The rescan job installs cosign before its proof runs (`rescan.yml`, step "install cosign + trivy + grype + crane + kyverno + vexctl"), so no live run is affected, and the crash fails closed either way; its comment (lines 145 to 151) says a runner without cosign is "recorded as "not asked", never as a pass". Independent of the kind.
- **Kyverno's built-in check does not hold a version below a check's first version** (1.5, difference 2): today's gate at "v1.32" already applies the v1.34 host-probe check and the v1.35 `procMount_restricted` check. `policies/require-nonroot.yaml`'s description ("the version is pinned, not latest, so a Kyverno upgrade cannot change the standard unseen") was never exact for these two.

## Appendix: the batch scripts

The scripts that issued the runs, verbatim; `commands.md` has each run's resulting command line.

`scripts/run.sh`:

```bash
#!/usr/bin/env bash
# run.sh <id> <kyverno-version> <kyverno args...>
# Runs the Kyverno CLI of that version in a container WITHOUT network
# (docker run --network none), the scratch folder mounted read-only at /m and
# used as the working directory. Records, under runs/:
#   <id>.cmd   the exact docker command line
#   <id>.out   stdout, <id>.err stderr, <id>.exit the exit status
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215
ALPINE=alpine@sha256:5b10f432ef3da1b8d4c7eb6c487f2f5a8f096bc91145e68878dd4a5019afde11
id=$1; v=$2; shift 2
cmd=(docker run --rm --network none -e HOME=/tmp -v "$W/bin/k$v:/k:ro" -v "$W:/m:ro" -w /m "$ALPINE" /k/kyverno "$@")
{ printf '%q ' "${cmd[@]}"; echo; } > "$W/runs/$id.cmd"
"${cmd[@]}" > "$W/runs/$id.out" 2> "$W/runs/$id.err"
rc=$?
echo "$rc" > "$W/runs/$id.exit"
echo "$id kyverno-$v exit=$rc"
```

`scripts/batch-11.sh`:

```bash
#!/usr/bin/env bash
# Task 1.1: each gate policy, old and new kind, one apply per input file.
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215; cd "$W"; R=scripts/run.sh
inputs="fixtures:tree/policies/tests/resources.yaml extra:fx/extra-gate.yaml cert-manager:charts/cert-manager.yaml grafana:charts/grafana.yaml hardened-app:charts/hardened-app.yaml valkey:charts/valkey.yaml"
specs="digest-old:1.19.2:tree/policies/require-image-digest.yaml digest-new:1.19.2:pol/new/require-image-digest.yaml digest-new:1.20.0:pol/new/require-image-digest.yaml registries-old:1.19.2:tree/policies/restrict-registries.yaml registries-new:1.19.2:pol/new/restrict-registries.yaml registries-new:1.20.0:pol/new/restrict-registries.yaml registries-twolists:1.19.2:pol/restrict-registries-two-lists.yaml"
for s in $specs; do
  IFS=: read -r name v p <<< "$s"
  for i in $inputs; do
    IFS=: read -r iname ipath <<< "$i"
    $R "t11-$name-$iname-$v" "$v" apply "$p" --resource "$ipath" -p --output-format json
  done
done
```

`scripts/batch-11b.sh`:

```bash
#!/usr/bin/env bash
# Task 1.1, negative charts: one rendered chart changed in one line each.
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215; cd "$W"; R=scripts/run.sh
inputs="neg-hardened-app-tag:fx/neg-hardened-app-tag.yaml neg-grafana-foreign:fx/neg-grafana-foreign.yaml"
specs="digest-old:1.19.2:tree/policies/require-image-digest.yaml digest-new:1.19.2:pol/new/require-image-digest.yaml digest-new:1.20.0:pol/new/require-image-digest.yaml registries-old:1.19.2:tree/policies/restrict-registries.yaml registries-new:1.19.2:pol/new/restrict-registries.yaml registries-new:1.20.0:pol/new/restrict-registries.yaml"
for s in $specs; do
  IFS=: read -r name v p <<< "$s"
  for i in $inputs; do
    IFS=: read -r iname ipath <<< "$i"
    $R "t11-$name-$iname-$v" "$v" apply "$p" --resource "$ipath" -p --output-format json
  done
done
```

`scripts/batch-13a.sh`:

```bash
#!/usr/bin/env bash
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215; cd "$W"; R=scripts/run.sh
for d in a-isvp-kind b-no-isvp c-no-kind d-old-rule-name e-absent-policy f-rule-validation g-unlisted-ignored; do
  for v in 1.19.2 1.20.0; do $R "t13-$d-$v" "$v" test "pol/t13probe/$d"; done
done
```

`scripts/batch-14.sh`:

```bash
#!/usr/bin/env bash
# Task 1.4: the chart gate's call with 0, 1, 2 and 3 policies changed, under
# 1.19.2 (and under 1.20.0 to show which mixes it accepts). Two forms per
# input: the gate's own call (text, exit status) and -p --output-format json.
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215; cd "$W"; R=scripts/run.sh
OD=tree/policies/require-image-digest.yaml; OR=tree/policies/restrict-registries.yaml; ON=tree/policies/require-nonroot.yaml
ND=pol/new/require-image-digest.yaml; NR=pol/new/restrict-registries.yaml; NC=pol/carried-flat
declare -A MIX=(
  [m0]="$OD $OR $ON"
  [m1]="$ND $OR $ON"
  [m2]="$ND $NR $ON"
  [m3]="$ND $NR $NC"
)
inputs="fixtures:tree/policies/tests/resources.yaml extra:fx/extra-gate.yaml cert-manager:charts/cert-manager.yaml grafana:charts/grafana.yaml hardened-app:charts/hardened-app.yaml valkey:charts/valkey.yaml neg-hardened-app-tag:fx/neg-hardened-app-tag.yaml neg-grafana-foreign:fx/neg-grafana-foreign.yaml"
for v in ${VERSIONS:-1.19.2}; do
  for m in m0 m1 m2 m3; do
    for i in $inputs; do
      IFS=: read -r iname ipath <<< "$i"
      # shellcheck disable=SC2086
      $R "t14-$m-$iname-gate-$v" "$v" apply ${MIX[$m]} --resource "$ipath"
      # shellcheck disable=SC2086
      $R "t14-$m-$iname-json-$v" "$v" apply ${MIX[$m]} --resource "$ipath" -p --output-format json
    done
  done
done
```

`scripts/batch-14b.sh`:

```bash
#!/usr/bin/env bash
# Task 1.4 under 1.20.0: which mixes the newest release loads at all.
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215; cd "$W"; R=scripts/run.sh
OD=tree/policies/require-image-digest.yaml; OR=tree/policies/restrict-registries.yaml; ON=tree/policies/require-nonroot.yaml
ND=pol/new/require-image-digest.yaml; NR=pol/new/restrict-registries.yaml; NC=pol/carried-flat
$R t14-m0-hardened-app-gate-1.20.0 1.20.0 apply $OD $OR $ON --resource charts/hardened-app.yaml
$R t14-m1-hardened-app-gate-1.20.0 1.20.0 apply $ND $OR $ON --resource charts/hardened-app.yaml
$R t14-m2-hardened-app-gate-1.20.0 1.20.0 apply $ND $NR $ON --resource charts/hardened-app.yaml
$R t14-m3-hardened-app-gate-1.20.0 1.20.0 apply $ND $NR $NC --resource charts/hardened-app.yaml
$R t14-m3-neg-hardened-app-tag-gate-1.20.0 1.20.0 apply $ND $NR $NC --resource fx/neg-hardened-app-tag.yaml
```

`scripts/batch-15.sh`:

```bash
#!/usr/bin/env bash
# Task 1.5: the built-in check and the carried set side by side.
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215; cd "$W"; R=scripts/run.sh
inputs="fixtures:tree/policies/tests/resources.yaml extra:fx/extra-gate.yaml probes:fx/pss-probes.yaml cert-manager:charts/cert-manager.yaml grafana:charts/grafana.yaml hardened-app:charts/hardened-app.yaml valkey:charts/valkey.yaml"
specs="builtin:1.19.2:tree/policies/require-nonroot.yaml carried:1.19.2:pol/carried-flat carried:1.20.0:pol/carried-flat carried:1.18.2:pol/carried-flat"
for s in $specs; do
  IFS=: read -r name v p <<< "$s"
  for i in $inputs; do
    IFS=: read -r iname ipath <<< "$i"
    $R "t15-$name-$iname-$v" "$v" apply "$p" --resource "$ipath" -p --output-format json
  done
done
```

`scripts/batch-15b.sh`:

```bash
#!/usr/bin/env bash
# Task 1.5, the shapes of the carried set through kyverno apply: one file,
# upstream's tree, a folder with record files, against the flat folder.
set -uo pipefail
W=/workspace/tmp/dhc-kyverno-phase1-20261215; cd "$W"; R=scripts/run.sh
for v in 1.19.2 1.20.0; do
  for s in onefile:pol/carried-one.yaml tree:pol/carried-tree record:pol/carried-with-record; do
    IFS=: read -r sname spath <<< "$s"
    for i in fixtures:tree/policies/tests/resources.yaml probes:fx/pss-probes.yaml hardened-app:charts/hardened-app.yaml; do
      IFS=: read -r iname ipath <<< "$i"
      $R "t15-shape-$sname-$iname-$v" "$v" apply "$spath" --resource "$ipath" -p --output-format json
    done
  done
done
```

`scripts/run16.sh`:

```bash
#!/usr/bin/env bash
# run16.sh <steps-file>: the container for task 1.6, WITHOUT network.
W=/workspace/tmp/dhc-kyverno-phase1-20261215; I=$W/i16
ALPINE=alpine@sha256:5b10f432ef3da1b8d4c7eb6c487f2f5a8f096bc91145e68878dd4a5019afde11
cmd=(docker run --rm --network none -u "$(id -u):$(id -g)" -e HOME=/i16/home -e COSIGN_PASSWORD= -e COSIGN_YES=true -e NOREG=${NOREG:-0}
     -v "$W:/m:ro" -v "$I:/i16" -v "$I/regdata:/reg" -w /i16 "$ALPINE" sh /m/scripts/inner16.sh "$1")
printf '%q ' "${cmd[@]}" > "$I/out/container-$(basename "$1").cmd"; echo >> "$I/out/container-$(basename "$1").cmd"
"${cmd[@]}"
```

`scripts/inner16.sh`:

```sh
#!/bin/sh
# inner16.sh <steps-file>: runs INSIDE a container started with
# --network none. Starts the local registry (distribution 3.0.0's binary) on
# 127.0.0.1:5000 over /reg, then sources the steps file. Each `step <id>
# <command...>` records /i16/out/<id>.cmd (the command), .out, .err, .exit.
set -u
if [ "${NOREG:-0}" = 1 ]; then echo "registry NOT started (NOREG=1)"; else
/m/bin/registry/registry serve /i16/registry.yml >/i16/out/registry.log 2>&1 &
i=0; until wget -q -O /dev/null http://127.0.0.1:5000/v2/ 2>/dev/null; do i=$((i+1)); [ $i -gt 50 ] && { echo "registry did not start"; exit 1; }; sleep 0.2; done
fi
step() {
  id=$1; shift
  printf '%s\n' "$*" > "/i16/out/$id.cmd"
  "$@" > "/i16/out/$id.out" 2> "/i16/out/$id.err"
  echo $? > "/i16/out/$id.exit"
  echo "$id exit=$(cat /i16/out/$id.exit)"
}
CRANE=/m/bin/crane/crane; COS2=/m/bin/cosign2/cosign; COS3=/m/bin/cosign3/cosign
K18=/m/bin/k1.18.2/kyverno; K19=/m/bin/k1.19.2/kyverno; K20=/m/bin/k1.20.0/kyverno
. "$1"
```

`i16/steps-a.sh`:

```sh
# Round A: one image, copied to one repository per case; three key pairs;
# signatures and attestations with cosign v2.6.5 (and v3.1.6 for one case).
step a00-versions sh -c "$COS2 version 2>&1 | grep GitVersion; $COS3 version 2>&1 | grep GitVersion; $CRANE version"
step a01-push-base $CRANE append -f /i16/fx/layer.tar -t localhost:5000/dhc/base:t
DIG=$($CRANE digest localhost:5000/dhc/base:t); echo "$DIG" > /i16/out/digest.txt
for c in full vex-k2 vex-k3 vex-both no-vex no-sbom sbom-k2 sig-k3 unsigned prov-good prov-bad v3-full; do
  step a02-copy-$c $CRANE copy localhost:5000/dhc/base:t localhost:5000/dhc/$c:t
done
cd /i16/keys && for k in k1 k2 k3; do [ -f $k.key ] || step a03-genkey-$k $COS2 generate-key-pair --output-key-prefix $k; done; cd /i16
R=localhost:5000/dhc
sig2() { step "a10-sign-$1-$2" $COS2 sign --yes --key /i16/keys/$2.key --tlog-upload=false --allow-insecure-registry "$R/$1@$DIG"; }
att2() { step "a11-attest-$1-$3-$2" $COS2 attest --yes --key /i16/keys/$2.key --tlog-upload=false --allow-insecure-registry --type "$3" --predicate "$4" "$R/$1@$DIG"; }
SB=/i16/fx/sbom.spdx.json; VX=/i16/fx/empty.openvex.json
sig2 full k1;     att2 full k1 spdxjson $SB;     att2 full k1 openvex $VX
sig2 vex-k2 k1;   att2 vex-k2 k1 spdxjson $SB;   att2 vex-k2 k2 openvex $VX
sig2 vex-k3 k1;   att2 vex-k3 k1 spdxjson $SB;   att2 vex-k3 k3 openvex $VX
sig2 vex-both k1; att2 vex-both k1 spdxjson $SB; att2 vex-both k1 openvex $VX; att2 vex-both k2 openvex $VX
sig2 no-vex k1;   att2 no-vex k1 spdxjson $SB
sig2 no-sbom k1;  att2 no-sbom k1 openvex $VX
sig2 sbom-k2 k1;  att2 sbom-k2 k2 spdxjson $SB;  att2 sbom-k2 k1 openvex $VX
sig2 sig-k3 k3;   att2 sig-k3 k1 spdxjson $SB;   att2 sig-k3 k1 openvex $VX
sig2 prov-good k1; att2 prov-good k1 spdxjson $SB; att2 prov-good k1 openvex $VX; att2 prov-good k1 slsaprovenance1 /i16/fx/prov-good.json
sig2 prov-bad k1;  att2 prov-bad k1 spdxjson $SB;  att2 prov-bad k1 openvex $VX;  att2 prov-bad k1 slsaprovenance1 /i16/fx/prov-bad.json
SC=/i16/fx/signing-config.json
step a20-v3-sign-v3-full-k1 $COS3 sign --yes --key /i16/keys/k1.key --signing-config $SC --allow-insecure-registry "$R/v3-full@$DIG"
step a21-v3-attest-v3-full-spdxjson-k1 $COS3 attest --yes --key /i16/keys/k1.key --signing-config $SC --allow-insecure-registry --type spdxjson --predicate $SB "$R/v3-full@$DIG"
step a21-v3-attest-v3-full-openvex-k1 $COS3 attest --yes --key /i16/keys/k1.key --signing-config $SC --allow-insecure-registry --type openvex --predicate $VX "$R/v3-full@$DIG"
for c in full vex-k2 vex-both unsigned v3-full prov-good; do step a30-tags-$c wget -q -O - http://127.0.0.1:5000/v2/dhc/$c/tags/list; done
step a31-referrers-v3-full wget -q -O - "http://127.0.0.1:5000/v2/dhc/v3-full/referrers/$DIG"
```

`i16/steps-c.sh`:

```sh
# Round C: the same cases signed and attested with cosign v3.1.6 (bundle
# layout, key, no log), two mixed digests, and an attested-but-unsigned one.
DIG=$(cat /i16/out/digest.txt); R=localhost:5000/dhc
SC=/i16/fx/signing-config.json; SB=/i16/fx/sbom.spdx.json; VX=/i16/fx/empty.openvex.json
for c in v3-vex-k2 v3-vex-k3 v3-vex-both v3-no-vex v3-no-sbom v3-sbom-k2 v3-sig-k3 v3-attested-unsigned v3-prov-good v3-prov-bad mix-v2sig-v3att mix-v3sig-v2att; do
  step c02-copy-$c $CRANE copy localhost:5000/dhc/base:t localhost:5000/dhc/$c:t
done
sig3() { step "c10-v3-sign-$1-$2" $COS3 sign --yes --key /i16/keys/$2.key --signing-config $SC --allow-insecure-registry "$R/$1@$DIG"; }
att3() { step "c11-v3-attest-$1-$3-$2" $COS3 attest --yes --key /i16/keys/$2.key --signing-config $SC --allow-insecure-registry --type "$3" --predicate "$4" "$R/$1@$DIG"; }
sig2() { step "c12-v2-sign-$1-$2" $COS2 sign --yes --key /i16/keys/$2.key --tlog-upload=false --allow-insecure-registry "$R/$1@$DIG"; }
att2() { step "c13-v2-attest-$1-$3-$2" $COS2 attest --yes --key /i16/keys/$2.key --tlog-upload=false --allow-insecure-registry --type "$3" --predicate "$4" "$R/$1@$DIG"; }
sig3 v3-vex-k2 k1;   att3 v3-vex-k2 k1 spdxjson $SB;   att3 v3-vex-k2 k2 openvex $VX
sig3 v3-vex-k3 k1;   att3 v3-vex-k3 k1 spdxjson $SB;   att3 v3-vex-k3 k3 openvex $VX
sig3 v3-vex-both k1; att3 v3-vex-both k1 spdxjson $SB; att3 v3-vex-both k1 openvex $VX; att3 v3-vex-both k2 openvex $VX
sig3 v3-no-vex k1;   att3 v3-no-vex k1 spdxjson $SB
sig3 v3-no-sbom k1;  att3 v3-no-sbom k1 openvex $VX
sig3 v3-sbom-k2 k1;  att3 v3-sbom-k2 k2 spdxjson $SB;  att3 v3-sbom-k2 k1 openvex $VX
sig3 v3-sig-k3 k3;   att3 v3-sig-k3 k1 spdxjson $SB;   att3 v3-sig-k3 k1 openvex $VX
att3 v3-attested-unsigned k1 spdxjson $SB; att3 v3-attested-unsigned k1 openvex $VX
sig3 v3-prov-good k1; att3 v3-prov-good k1 spdxjson $SB; att3 v3-prov-good k1 openvex $VX; att3 v3-prov-good k1 slsaprovenance1 /i16/fx/prov-good.json
sig3 v3-prov-bad k1;  att3 v3-prov-bad k1 spdxjson $SB;  att3 v3-prov-bad k1 openvex $VX;  att3 v3-prov-bad k1 slsaprovenance1 /i16/fx/prov-bad.json
sig2 mix-v2sig-v3att k1; att2 mix-v2sig-v3att k1 spdxjson $SB; att3 mix-v2sig-v3att k1 openvex $VX
sig3 mix-v3sig-v2att k1; att2 mix-v3sig-v2att k1 spdxjson $SB; att2 mix-v3sig-v2att k1 openvex $VX
for c in v3-vex-both v3-attested-unsigned mix-v2sig-v3att mix-v3sig-v2att; do step c30-tags-$c wget -q -O - http://127.0.0.1:5000/v2/dhc/$c/tags/list; done
step c31-v3-fallback-index-v3-full sh -c "wget -q -O - --header 'Accept: application/vnd.oci.image.index.v1+json' http://127.0.0.1:5000/v2/dhc/v3-full/manifests/sha256-${DIG#sha256:}"
```

`i16/steps-d.sh`:

```sh
# Round D: every policy over every case, one apply per Pod, the flags of
# scripts/verify-catalogue.sh. Old kind under 1.19.2; image kind under 1.19.2 and 1.20.0.
for c in full vex-k2 vex-k3 vex-both no-vex no-sbom sbom-k2 sig-k3 unsigned prov-good prov-bad v3-full v3-vex-k2 v3-vex-k3 v3-vex-both v3-no-vex v3-no-sbom v3-sbom-k2 v3-sig-k3 v3-attested-unsigned v3-prov-good v3-prov-bad mix-v2sig-v3att mix-v3sig-v2att; do
  for p in old-report old-required; do
    [ -f /i16/out/d-$p-$c-1.19.2.exit ] || step d-$p-$c-1.19.2 $K19 apply /i16/pol/$p.yaml --resource /i16/pods/$c.yaml --registry -p --output-format json
  done
  for vv in 1.19.2 1.20.0; do
    case $vv in 1.19.2) K=$K19;; 1.20.0) K=$K20;; esac
    for p in new-report new-required new-sigonly; do
      step d-$p-$c-$vv $K apply /i16/pol/$p.yaml --resource /i16/pods/$c.yaml --registry -p --output-format json
    done
  done
done
```

`i16/steps-e.sh`:

```sh
# Round E: what each v3 bundle holds; a digest with a v3 signature alone.
DIG=$(cat /i16/out/digest.txt); R=localhost:5000/dhc; SC=/i16/fx/signing-config.json
idx=$(wget -q -O - --header 'Accept: application/vnd.oci.image.index.v1+json' "http://127.0.0.1:5000/v2/dhc/v3-full/manifests/sha256-${DIG#sha256:}")
n=0
for m in $(echo "$idx" | grep -o '"digest":"sha256:[0-9a-f]*"' | cut -d'"' -f4); do
  n=$((n+1))
  man=$(wget -q -O - --header 'Accept: application/vnd.oci.image.manifest.v1+json' "http://127.0.0.1:5000/v2/dhc/v3-full/manifests/$m")
  layer=$(echo "$man" | grep -o '"layers":\[{[^]]*' | grep -o '"digest":"sha256:[0-9a-f]*"' | head -1 | cut -d'"' -f4)
  step e01-v3-full-bundle-$n wget -q -O - "http://127.0.0.1:5000/v2/dhc/v3-full/blobs/$layer"
done
step e02-copy-v3-sig-only $CRANE copy localhost:5000/dhc/base:t localhost:5000/dhc/v3-sig-only:t
step e03-v3-sign-v3-sig-only-k1 $COS3 sign --yes --key /i16/keys/k1.key --signing-config $SC --allow-insecure-registry "$R/v3-sig-only@$DIG"
for vv in 1.19.2 1.20.0; do
  case $vv in 1.19.2) K=$K19;; 1.20.0) K=$K20;; esac
  for p in new-report new-sigonly; do step d-$p-v3-sig-only-$vv $K apply /i16/pol/$p.yaml --resource /i16/pods/v3-sig-only.yaml --registry -p --output-format json; done
done
step d-old-report-v3-sig-only-1.19.2 $K19 apply /i16/pol/old-report.yaml --resource /i16/pods/v3-sig-only.yaml --registry -p --output-format json
step e04-cos3-verify-v3-sig-only $COS3 verify --key /i16/keys/k1.pub --insecure-ignore-tlog --allow-insecure-registry --trusted-root /i16/fx/trusted_root-empty.json "$R/v3-sig-only@$DIG"
step e05-cos3-verify-v3-sig-k3-with-k1 $COS3 verify --key /i16/keys/k1.pub --insecure-ignore-tlog --allow-insecure-registry --trusted-root /i16/fx/trusted_root-empty.json "$R/v3-sig-k3@$DIG"
step e06-cos3-verify-v3-attested-unsigned-with-k1 $COS3 verify --key /i16/keys/k1.pub --insecure-ignore-tlog --allow-insecure-registry --trusted-root /i16/fx/trusted_root-empty.json "$R/v3-attested-unsigned@$DIG"
```

`i16/steps-f.sh`:

```sh
# Round F: an unreachable registry; the call without --registry; two Pods in one call.
for vv in 1.19.2 1.20.0; do
  case $vv in 1.19.2) K=$K19;; 1.20.0) K=$K20;; esac
  step f-new-report-unreachable-$vv $K apply /i16/pol/new-report.yaml --resource /i16/pods/unreachable.yaml --registry -p --output-format json
  step f-new-report-v3-full-noregistryflag-$vv $K apply /i16/pol/new-report.yaml --resource /i16/pods/v3-full.yaml -p --output-format json
  step f-new-report-v3-full-text-$vv $K apply /i16/pol/new-report.yaml --resource /i16/pods/v3-full.yaml --registry
  step f-new-report-unsigned-text-$vv $K apply /i16/pol/new-report.yaml --resource /i16/pods/unsigned.yaml --registry
  step f-new-report-twopods-$vv $K apply /i16/pol/new-report.yaml --resource /i16/pods/two-pods-full-unsigned.yaml --registry -p --output-format json
done
step f-old-report-unreachable-1.19.2 $K19 apply /i16/pol/old-report.yaml --resource /i16/pods/unreachable.yaml --registry -p --output-format json
step f-old-report-full-noregistryflag-1.19.2 $K19 apply /i16/pol/old-report.yaml --resource /i16/pods/full.yaml -p --output-format json
step f-old-report-1.20.0 $K20 apply /i16/pol/old-report.yaml --resource /i16/pods/full.yaml --registry -p --output-format json
```

Round F's first step and its old-kind twin are recorded under the ids `f-new-report-outside-glob-1.19.2`, `f-new-report-outside-glob-1.20.0` and `f-old-report-outside-glob-1.19.2`, in `commands.md` and in the raw files, where the script above names them `...-unreachable-...`: the Pod's image `localhost:5009/dhc/full@...` lies outside the policy's glob `localhost:5000/dhc/*`, so the step measured the glob (hazard 4), not an unreachable registry. The unreachable registry is round G.

`i16/steps-g.sh`:

```sh
# Round G: the registry is NOT running (NOREG=1): what a call reports when it
# cannot reach the registry of an image inside the policy's glob.
for vv in 1.19.2 1.20.0; do
  case $vv in 1.19.2) K=$K19;; 1.20.0) K=$K20;; esac
  for c in v3-full unsigned; do step g-new-report-$c-noregistry-$vv $K apply /i16/pol/new-report.yaml --resource /i16/pods/$c.yaml --registry -p --output-format json; done
done
for c in full unsigned; do step g-old-report-$c-noregistry-1.19.2 $K19 apply /i16/pol/old-report.yaml --resource /i16/pods/$c.yaml --registry -p --output-format json; done
```

`i16/steps-h.sh`:

```sh
# Round H: the signature demanded as the cosign v3 signature statement's
# predicate type, instead of verifyImageSignatures.
for c in full v3-full v3-sig-only v3-sig-k3 v3-attested-unsigned mix-v2sig-v3att; do
  for vv in 1.19.2 1.20.0; do
    case $vv in 1.19.2) K=$K19;; 1.20.0) K=$K20;; esac
    step d-new-sigpredicate-$c-$vv $K apply /i16/pol/new-sigpredicate.yaml --resource /i16/pods/$c.yaml --registry -p --output-format json
  done
done
```

`scripts/replay-vc.sh`:

```bash
#!/usr/bin/env bash
# replay-vc.sh <set> <version> [<policy-run-prefix>] : scripts/verify-catalogue.sh from the
# snapshot, run over the reports recorded in i16/out, via the stubs in vc/stub.
W=/workspace/tmp/dhc-kyverno-phase1-20261215; set=$1; v=$2; pol=${3:-new-report}
tag="$set-$pol-$v"; : > "$W/vc/calls-$tag.log"
cd "$W/vc" && env -i PATH="$W/vc/stub:/usr/bin:/bin" HOME=/tmp REPLAY_POLICY="$pol" REPLAY_VERSION="$v" REPLAY_LOG="$W/vc/calls-$tag.log" \
  bash "$W/tree/scripts/verify-catalogue.sh" "$W/vc/root-$set" "$W/vc/enum-$set.tsv" "$W/vc/record-$tag.json" > "$W/vc/stdout-$tag.txt" 2> "$W/vc/stderr-$tag.txt"
echo $? > "$W/vc/exit-$tag.txt"
echo "== $tag exit $(cat "$W/vc/exit-$tag.txt")"; cat "$W/vc/stdout-$tag.txt"; cut -c1-400 "$W/vc/stderr-$tag.txt"
```

The single-run probes of 1.2 and 1.3 and the shape checks of 1.5 not issued by a batch script were made by `scripts/run.sh` directly; each is in `commands.md` under its run id (`t12-*`, `t13-*` beyond the batch, `t15-broken-*`, `t15-shape-record-*`, `t14-gate-with-broken-folder-*`).

Task 1.7's workflow (`.github/workflows/slsa-spike.yml`) and its `spike/apply-slice.sh` are on branch `slsa-spike` at `709c7b9`; the call each row makes is quoted in task 1.7.
