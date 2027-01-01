# dhc-pipeline — User Manual

How to consume, operate, and extend this catalogue: declarative image
definitions built by the real `dhi.io/build` frontend, upstream Helm charts
hardened through overrides, automated upstream tracking, Go integration tests
on real Kubernetes, and CVE triage recorded as portable OpenVEX.

This manual integrates the deeper documents ([CONVENTIONS.md](CONVENTIONS.md),
[live-evidence.md](live-evidence.md) (every criterion's first live exercise, Req 7.11),
the ADRs in [decisions/](decisions/), and [triage/README.md](../triage/README.md)); it does
not replace them. Requirement references like `(Req 6.20)` point at
[`.specs/dhc-catalogue-mvp/requirements.md`](../.specs/dhc-catalogue-mvp/requirements.md),
so every rule here traces to the criterion that demands it. Where this manual
and the repository disagree, the repository is right — and the fix is a PR to
whichever of the two drifted.

**Contents** ·
[Orientation](#orientation) ·
[Part I: Consuming](#part-i-consuming-the-catalogue) ·
[Part II: The pipeline](#part-ii-the-pipeline) ·
[Part III: Operating](#part-iii-operating-the-catalogue) ·
[Part IV: Extending](#part-iv-extending-the-catalogue) ·
[Part V: Local development and setup](#part-v-local-development-and-setup) ·
[Part VI: Reference](#part-vi-reference)

## Orientation

### What this is

dhc-pipeline publishes hardened, non-root, digest-pinned container images to
`ghcr.io/mm-weber/dhc`, plus Helm chart adaptations that deploy them under a
restricted Pod Security profile. Every image is built from a reviewable YAML
definition, signed with cosign (keyless, GitHub OIDC), and shipped with an
SPDX SBOM, BuildKit provenance, a signed SLSA provenance statement (unless
the provenance mode is `off`), and OpenVEX vulnerability statements attached
as attestations.

The repository is also the *operation* of that catalogue. Two unattended loops
keep it honest: self-hosted Renovate opens version-bump pull requests every few
hours, and a daily rescan of the published images files a GitHub issue for
every new HIGH or CRITICAL CVE. A pull-request scan gate refuses to merge
anything carrying an unexcused finding, and the only ways to excuse one are
recorded, reviewable decisions — an OpenVEX statement or a time-boxed risk
exception.

What the catalogue promises, what a signature attests and does not, and where
to report a vulnerability are stated in [`SECURITY.md`](../SECURITY.md); the
trust-boundary table in [Part VI](#trust-boundary-who-owns-what-and-where-the-seams-are)
says which components are the substrate's, which are upstream's and which
are this repository's own.

### Who this is for

| You are…            | You want to…                                              | Start at |
|---------------------|-----------------------------------------------------------|----------|
| A consumer          | pull an image, verify it, deploy a chart                  | [Part I](#part-i-consuming-the-catalogue) |
| The maintainer      | handle bump PRs, triage findings, keep the loops green    | [Part III](#part-iii-operating-the-catalogue), with [Part II](#part-ii-the-pipeline) as the reference under it |
| A contributor       | add a definition, adapt a chart, extend a policy          | [Part IV](#part-iv-extending-the-catalogue) |
| Setting up from zero| wire secrets, branch protection, local tooling            | [Part V](#part-v-local-development-and-setup) |

### Repository map

| Path                          | What lives there |
|-------------------------------|------------------|
| `image/<name>/image.yaml`     | One definition per emitted image, native DHI syntax: hardened-app, cert-manager-{controller, webhook, cainjector}, valkey, valkey-compat; drill-app, the live-drill fixture of task group 16, retired 2026-11-07 (LOG 2026-11-07); grafana, inactive from 2026-10-19 and active again since 2026-11-10 (LOG 2026-11-10), frozen at 13.1.7 until a bump lands |
| `chart/<name>/`               | Chart adaptations: `chart.yaml` pin manifest + `config/values-hardened.yaml` overlay + README; `hardened-app/` is the one owned chart (real `Chart.yaml`) |
| `test/`                       | Go module: Ginkgo v2 + Gomega + e2e-framework suite (`e2e/`), reusable assertions (`checks/`), install/harness helpers, Renovate manager fixtures (`renovate/`) |
| `triage/`                     | The CVE lane: `vex/` (OpenVEX source), `accepted-risk/` (time-boxed exceptions), `LOG.md` (every decision), `upstream/` (drafts for other trackers), `rescan/` (the unit-tested issue-filing Go tool) |
| `policies/`                   | Kyverno policies: digest pins, allowed registry, the restricted Pod Security Standard; `tests/` holds their fixtures |
| `scripts/`                    | Tested glue; every script has an `x_test.sh`, and validate checks both ways |
| `.github/workflows/`          | The six workflows; `.github/requirements-ci.txt` beside them holds the hash-pinned Python deps |
| `.specs/dhc-catalogue-mvp/`   | EARS requirements, design, task ledger |
| `docs/`                       | This manual, conventions, ADRs, the evidence ledger, the lanes, `archive/` (among it the operating-loop evidence of 2026-07-21) |
| `renovate.json5`              | All upstream tracking: custom regex managers for the pins they read, plus three built-in managers, each for its one surface (`github-actions`, `gomod`, `npm`); every other built-in manager is off |
| `SECURITY.md`                 | The promise, what a signature attests, governance, reporting and advisory channels, revocation record, authenticity classes, transparency-log disclosure, substrate terms |
| `triage/revocations.yaml`     | The revocation record, schema-checked; [Revoke a digest](#revoke-a-digest) says how an entry gets there |
| `NOTICE`, `LICENSES/`         | The substrate's copyright and licence (Docker Hardened Images, Apache-2.0) and the SBOM licence statement |

### The two loops

Every change — human-authored or machine-opened — enters as a pull request and
passes the same four gates. Merging to main triggers the release path. Two
crons then feed published state back into new pull requests, and the triage
directory sits in the middle: every scan, PR-side or scheduled, consumes it.

Both loops, and how they meet, are drawn in [the lane map](lanes.md#the-lane-map), each
step in its lane: [upstream tracking](lanes.md#upstream-tracking),
[the pull-request gate](lanes.md#the-pull-request-gate), [the release](lanes.md#the-release)
and [the daily rescan and triage](lanes.md#the-daily-rescan-and-triage).

Ground rule: GitHub Actions is the **authoritative** environment for builds,
kind clusters, registry pushes, and scans. Local runs are for
iteration speed; CI results are what count. The devcontainer is
egress-allowlisted, so anything needing `dhi.io` or arbitrary registries
delegates to CI or the operator host. (An operating convention: the
requirement group that stated it, Req 8, was retired on 2026-08-26 as
owner-environment guidance; it lives in the repository's CLAUDE.md and the
design document's Development Process section.)

## Part I: Consuming the catalogue

### Images and naming

All images publish under `ghcr.io/mm-weber/dhc`. References follow the DHI
naming convention (Req 2.3):

```
ghcr.io/mm-weber/dhc/<name>:<semver>-<os><osver>[-<variant>]
# e.g.  ghcr.io/mm-weber/dhc/grafana:13.1.3-alpine3.23
```

Each release also carries **major** and **major.minor** alias tags
(`13-alpine3.23`, `13.1-alpine3.23`) so consumers pick their update
granularity. An upstream out-of-band security build (`13.0.1+security-01`)
becomes `13.0.1_security-01-alpine3.23` — `+` is illegal in an OCI tag, so the
build separator is spelled `_`.

| Repository                                                                | Contents                                            | Archetype           |
|---------------------------------------------------------------------------|-----------------------------------------------------|---------------------|
| `…/hardened-app`                                                          | The supply-chain lab's Go HTTP service              | compile-from-source |
| `…/cert-manager-controller`, `…/cert-manager-webhook`, `…/cert-manager-cainjector` | cert-manager, three images from one pinned monorepo source | compile-from-source |
| `…/grafana`                                                               | Grafana OSS, official release tarball repackaged    | tarball-repackage   |
| `…/valkey`                                                                | Valkey server (also receives the `-compat` variant tags) | compile-from-source |

The variant taxonomy:

| Variant       | What it is                                                            | Deploy it? |
|---------------|-----------------------------------------------------------------------|------------|
| *(none)* runtime | Binary + deps + certs, non-root 65532, **no shell, no package manager** | Yes — the default |
| `-dev`        | Build-stage toolchain, root permitted                                 | Never — it is the `uses:` stage inside builds |
| `-compat`     | Runtime plus a minimal shell userland (busybox)                       | Only where a documented decision requires it (Req 4.5) |

The rule, from [the variant taxonomy](#the-variant-taxonomy): *deploy the least capable variant
that works, and write down why when you can't.* The one existing compat build
is `valkey:<ver>-alpine3.23-compat`, required because the upstream valkey
chart runs an unconditional `/bin/sh` init container; the cost is documented
in `chart/valkey/README.md`.

Platform note: releases are **linux/amd64 and linux/arm64**, the platforms
the policy file admits (`release.platforms`) and every definition declares
(Req 2.1). arm64 was withdrawn on 2026-08-04 because nothing scanned it and
returned with task 9.3 on 2026-09-02, once the release-time scan and the
rescan covered every platform manifest by its own digest, per the rule that
no platform is published unscanned (Req 2.8, which absorbed the retired
Req 2.6 on 2026-08-26).

### Verify what you pull

Every published image is signed recursively (the index and each platform
manifest) and carries attestations bound to its digests: on every platform
manifest an SPDX SBOM, a CycloneDX SBOM, one scan report and
the OpenVEX document; on the index each platform's SPDX SBOM and the same
OpenVEX document (Req 2.9, 6.4; the index is what a tag resolves to, so
admission is checked there). Unless `release.provenance` is `off`, the index
and each platform manifest also carry a SLSA provenance statement generated
by GitHub's provenance service and signed under the release workflow's
identity (Req 2.27); the recipe below verifies it. BuildKit's own provenance
is attached by the build itself (Req 2.2) as supplementary detail that no
policy verifies. All signing is cosign keyless via GitHub OIDC:
verification pins the workflow identity, not a key. The recipe holds one step
per attestation type that `verification.required.attestations` declares in
`catalogue-policy.yaml`, each admitting that type's declared roles (several
roles chained, any one sufficing), and none for a type not declared; the scan
steps read the OpenVEX document only when it is declared (task 25.1). Save the
recipe as a file and run it with bash:

<!-- render-verification:begin -->
```sh
# rendered by scripts/render-verification.sh from catalogue-policy.yaml; do not edit
set -euo pipefail
# Save this block as a file and run it with bash: the line above stops the run at the first failed check.
# Pasted into a terminal instead, a failed check would end that shell session.
REF=ghcr.io/mm-weber/dhc/IMAGE:TAG        # any catalogue tag, e.g. grafana:13.1.3-alpine3.23
ISSUER='--certificate-oidc-issuer https://token.actions.githubusercontent.com'
BUILD='--certificate-identity https://github.com/mm-weber/dhc-pipeline/.github/workflows/build.yml@refs/heads/main'
RESCAN='--certificate-identity https://github.com/mm-weber/dhc-pipeline/.github/workflows/rescan.yml@refs/heads/main'

cosign verify $ISSUER $BUILD "$REF"                          # signature: the release workflow on main
cosign verify-attestation $ISSUER $BUILD --type spdxjson "$REF" \
  | jq -r '.payload | @base64d | fromjson | .predicate'      # SBOM
{ cosign verify-attestation $ISSUER $BUILD --type openvex "$REF" 2>/dev/null \
  || cosign verify-attestation $ISSUER $RESCAN --type openvex "$REF"; } \
  | jq -r '.payload | @base64d | fromjson | .predicate' > openvex.json   # VEX: releaser or re-attester
trivy image --vex openvex.json --show-suppressed --severity CRITICAL,HIGH "$REF"   # authoritative consumer
grype "$REF" --vex openvex.json                                                    # declared consumer, informational
# BuildKit provenance is attached at build time as supplementary detail; no policy verifies it
# (Req 2.25). Inspect it with the buildx CLI plugin:
docker buildx imagetools inspect "$REF" --format '{{ json .Provenance }}'
# SLSA provenance (Req 2.25): every digest released while the provenance mode is not off carries it. A digest
# released before that carries none until its definition is released again; the catalogue status issue names
# the supported digests that lack it.
# For a digest that carries none, the recipe stops at this step, the last one.
cosign verify-attestation $ISSUER $BUILD --type slsaprovenance1 "$REF" \
  | jq -r '.payload | @base64d' \
  | jq -es 'any(.[]; .predicate.runDetails.builder.id == "https://github.com/mm-weber/dhc-pipeline/.github/workflows/build.yml@refs/heads/main" and .predicate.buildDefinition.buildType == "https://actions.github.io/buildtypes/workflow/v1" and .predicate.buildDefinition.externalParameters.workflow.repository == "https://github.com/mm-weber/dhc-pipeline" and .predicate.buildDefinition.externalParameters.workflow.path == ".github/workflows/build.yml" and .predicate.buildDefinition.externalParameters.workflow.ref == "refs/heads/main")'   # SLSA provenance: signed by the release workflow, and built from this repository, workflow file and ref
```
<!-- render-verification:end -->

Exactly one OpenVEX attestation is on every tag-referenced digest and platform
manifest (Req 6.44; ADR 0004): the daily rescan replaces it when the decisions
change and proves the count. Whichever role signed it, the recipe above returns
one document, never several to merge.

What each artifact gives you:

- **Signature** — the image was pushed by this repository's release workflow,
  not by anyone holding a long-lived key.
- **SBOM** (Syft; SPDX on the index and each platform manifest, CycloneDX on
  each platform manifest) — a signed inventory of contents, joinable to
  advisory databases via purls. The CycloneDX copy carries the apk pull
  checksums the nightly publish-on-change comparison reads (Req 2.15).
- **Scan report** (Trivy, cosign `vuln` predicate): a scan of exactly this
  platform manifest, suppressed findings included, the input the VEX
  document's `under_investigation` and `affected` statements derive from
  (Req 2.12, 6.38). The release signs the first one. The daily rescan scans
  the manifest again and signs a new report when the findings changed or the
  signed one is 7 days old (`triage.report_max_age` in
  `catalogue-policy.yaml`; Req 6.42 as amended 2026-12-21). So the report you
  read can be up to about a week old, and it names the scanner and the
  database it was made with. That it is older does not mean the image was not
  scanned since: for every supported digest the
  [status data](#the-catalogue-page) says whether it was scanned that day
  (`scanned`) and how many of its reports were kept because the day's scan
  found the same (`reports_kept`).
- **BuildKit provenance** (`mode=max`, attached by every build on main): the
  builder, the invocation, and every input with its *resolved* digest. It is
  not signed and no policy verifies it; it is what the Build L1 claim in
  SECURITY.md rests on (see [The trust chain](#the-trust-chain-checksum--purl--sbom--provenance--signature)
  in Part VI).
- **SLSA provenance statement** (from GitHub's provenance service,
  `actions/attest-build-provenance`, on every digest released while
  `release.provenance` is not `off`): the builder, the build type, the
  repository, the workflow file and the ref, signed keyless under the release
  workflow's identity. The recipe's last step checks the signer and holds
  the statement to the five expectations `catalogue-policy.yaml` declares. A
  digest released under `off`, or before the provenance steps (2026-11-18),
  carries none.
- **OpenVEX** — the maintainer's applicability decisions for known CVEs,
  *compiled for exactly this digest* (Req 6.34), so your own scanner can
  consume it directly (e.g. `trivy image --vex <predicate>.json "$REF"`).

### Deploy the charts

Adapted charts consume the upstream chart **unmodified** at a pinned version
and apply one overlay file (Req 4.1). The pin in `chart/<name>/chart.yaml`
is one exact version and the sha256 of the chart archive (finding F15), both
moved by Renovate and therefore never quoted here (a quoted version rots the
day after a chart bump; three did, review 2026-09-09). Rendering locally pulls
the archive, checks it and renders the checked file:

```sh
# an adapted chart: cert-manager, grafana or valkey
c=cert-manager
n=$(yq -r '.upstream.name' chart/$c/chart.yaml)
v=$(yq -r '.upstream.version' chart/$c/chart.yaml)
d=$(mktemp -d)
helm pull "$n" --repo "$(yq -r '.upstream.repository' chart/$c/chart.yaml)" \
  --version "$v" --destination "$d"
tgz=$(ls "$d"/*.tgz)   # the single .tgz helm pull wrote, whatever its name
echo "$(yq -r '.upstream.sha256' chart/$c/chart.yaml)  $tgz" | sha256sum -c -
helm template "dhc-$c" "$tgz" -f chart/$c/config/values-hardened.yaml

# hardened-app — owned chart, hardening baked into defaults
helm template hardened-app chart/hardened-app
```

`scripts/render-chart.sh chart/<name>` does exactly this for either shape.

Every overlay swaps images to **digest-pinned** catalogue builds (Req 4.2)
and states what the restricted profile needs that upstream does not already
set: `runAsNonRoot`, UID/GID 65532, read-only root filesystem, no privilege
escalation, drop-ALL capabilities, seccomp `RuntimeDefault` (Req 4.3), with
`emptyDir` volumes at each path the workload genuinely writes (Req 4.4).
How much of that an overlay has to say differs by chart: grafana's and
valkey's set most of it, cert-manager's sets the UID trio, disables the
startup API check and asks for the CRDs, because the rest are upstream defaults (verified in the
rendered manifests), hardened-app's chart bakes it into its own values. The
live pods are held to the whole profile by the e2e suite either way, and
every deviation from upstream defaults is tabled in that chart's README with
its reason (Req 4.7).

Per-chart notes worth knowing before you deploy:

- **cert-manager** — `startupapicheck` is disabled: it would run a Job from an
  image this catalogue does not build, which the registry policy forbids.
  The overlay sets `crds.enabled: true`, because the chart installs no CRDs
  (the custom resource types cert-manager defines) by default and issues no
  certificate without them; the command above therefore needs no extra flag
  (finding F57).
- **grafana** — the chart comes from grafana-community, where it moved on
  2026-01-30. Its own default image can be another grafana version; the overlay
  deploys the hardened build on its templates. The digest rides on the `tag` value; the chart's bare-hex
  `sha:` field is deliberately unused.
- **valkey** — deploys the `-compat` variant (see the taxonomy above);
  persistence is off by default and stated explicitly — `/data` is an
  emptyDir until you opt into a PVC.
- **hardened-app** — owned chart, no overlay; restricted profile is the
  default.

### What VEX means for you

The catalogue splits vulnerability handling into two lanes, and both are
published in the one OpenVEX document attested to every digest, under
different statuses (the third verb, `affected`, arrived with task 10.2):

| Lane              | Claim                                                                                   | You see it as                                          | Expires? |
|-------------------|-----------------------------------------------------------------------------------------|--------------------------------------------------------|----------|
| **VEX**           | "This CVE does not apply here" (`not_affected`) or "this release carries the remedy" (`fixed`): a claim about the artifact, evidence-backed | A `not_affected` or `fixed` statement in the `openvex` attestation; your scanner suppresses the finding | No |
| **Accepted risk** | "It applies, and the maintainer ships anyway for a bounded time": a decision about *their* exposure | An `affected` statement in the same attestation, its action statement naming the treatment, the upstream issue, the binaries and the expiry (Req 6.38); your scanner suppresses nothing | Yes, within the policy ceiling for its tier: 30 days for a CRITICAL, 90 for a HIGH, 14 when CISA lists it as exploited |
| **Not yet decided** | "Reported, no decision recorded" | An `under_investigation` statement with its first-seen time (Req 2.12), and its age against the ceiling in the catalogue status issue | Until decided |

The consequence for a consumer: a HIGH finding your scanner reports against a
catalogue image, which the VEX attestation does not excuse, is either
`affected` (known, tracked, with an expiry you can read) or
`under_investigation` (its clock is running in the status issue). What you
will never get is a published claim that a vulnerability doesn't apply merely
because someone decided to live with it: an acceptance is published as
`affected` and never as `not_affected` or `fixed` (Req 6.8), precisely because
every downstream consumer would inherit the excuse.

**Which scanners the statements are written for.** The catalogue declares its
VEX consumers in `catalogue-policy.yaml` (`consumers.list`, Req 9.11): Trivy
is authoritative, the one both scan arms gate on and the one the daily smoke
test asserts suppressions in; Grype is a declared second consumer. The
verify recipe above runs one scan step per declared consumer, rendered from
that list. Whether a statement written for Trivy's matcher also lands in
Grype is measured, not promised: every PR scan and every rescan publishes a
**VEX portability** block (Req 9.12) that names, per statement Trivy
suppressed, each other consumer's result: agree, DIVERGENCE (still reported
there) or absent (that consumer's database does not carry the advisory). A
divergence is informational; a block that was not written is not: the pull
request leg, the rescan and the daily smoke test each fail by name when it
is missing (finding F33). A fork that wants a divergence to fail the run
sets `consumers.gating: true`: then the pull request leg fails in the step
"VEX portability gate (Req 9.12)", the rescan's portability step fails
naming the digest, and the smoke test fails (finding F34). For example, a
statement Trivy suppresses and Grype still reports is one DIVERGENCE row in
the block and a green run with the switch off, as this catalogue has it;
with the switch on, the same row also prints
`::error::vex-portability: <label>: <CVE> (<package>) suppressed by trivy is reported by grype (consumers.gating is true)`
and the run is red. Expect the first divergences on Go standard-library
statements, where the two scanners spell the package differently; the block
joins on a canonical package key so a spelling difference reads as agree or
absent, never as a false divergence. If your scanner is neither, the block
tells you how portable the statements have proven to be so far, and
`scripts/vex-consumer.sh` is the adapter contract a fork extends.

## Part II: The pipeline

### The six workflows

| Workflow       | Trigger                    | Job |
|----------------|----------------------------|-----|
| `validate.yml` | every PR + main            | yamllint, pin/definition lints, the link check over every Markdown file, policy self-tests, every script's unit tests, Renovate config + manager fixtures, Go module vet/build/unit tests, and the same steps on two copies of the tree that hold one image |
| `build.yml`    | every PR + main + dispatch + daily 04:47 UTC | Build affected definitions; PR path runs the CVE **scan gate**; main path releases (push by digest, scan every platform manifest, sign, SBOMs, VEX, tag last); the nightly rebuilds everything and publishes each definition unless its package set is proven equal to the published one, or every definition when the catalogue's switch `release.publish_policy` is `always`; a comparator that cannot run fails the run and publishes nothing ([the nightly](#the-release-path-merge-to-main-the-nightly-or-a-dispatch)) |
| `chart.yml`    | every PR + main            | Render *every* chart, evaluate with the Kyverno policies; `ct lint` on owned charts |
| `e2e.yml`      | PR + dispatch              | Per affected component: kind cluster, install the hardened chart, run the Ginkgo suite |
| `renovate.yml` | cron every 4h (Req 3.1: at most 6h) + dispatch | Self-hosted Renovate over the custom regex managers and three built-in managers, each for its one surface (`github-actions`, `gomod`, `npm`); postUpgradeTasks recompute derived fields |
| `rescan.yml`   | daily 06:17 UTC + dispatch (`drill` input: `none`, `kev-outage`, `kev-synthetic`; task 16.8) | Enumerate every catalogue tag; visibility invariant, the tags left in removed repositories and admission proof; scan every platform manifest by digest; attest a scan report again when its findings changed or the attested one is 7 days old, and re-attest the OpenVEX document on change, replacing (exactly one OpenVEX document per digest, proven daily); file new-CVE issues for the supported set (one that is not opened stops none of the others), close them on evidence with graded labels and reopen them on recurrence, applied by a job of its own once their evidence is committed; the clocks over the supported set as status data, one commit per run to the branch `status-data`, their summary to the catalogue status issue and the catalogue page to GitHub Pages; expiry warnings; the VEX portability block over the supported set and the consumer smoke test (the README recipe's published commands run unchanged, one step per shell, against one supported digest with `REF` set to it, each step reported ok or failed, a failed step with its exit code) |

Every GitHub Action is pinned to a full commit SHA, and every third-party
executable a workflow installs is pinned to an exact version and checked
against a checksum (Req 7.5): the CI tools against a sha256 recorded in
[`install-scanners.sh`](../scripts/install-scanners.sh) and
[`install-tool.sh`](../scripts/install-tool.sh); the Python packages against
the hashes in `.github/requirements-ci.txt`; the Renovate validator's npm
tree with `npm ci` from `test/renovate/package-lock.json` and then
`npm audit signatures` (review F29; run through
`scripts/npm-audit-signatures.sh`, which tries again when the registry cannot
be read); the images the Actions run, BuildKit,
binfmt and the Renovate bot, by digest (review F30); and the Go toolchain,
named by each go.mod's `toolchain` line and the job's `GOTOOLCHAIN`, against
the Go checksum database (`actions/setup-go` installs only the bootstrap Go
that fetches it). setup-go writes `GOTOOLCHAIN=local` to `GITHUB_ENV`
(setup-go v7.0.0 `src/main.ts:190-195`, read 2026-12-03), which would
override the job's `GOTOOLCHAIN` for every later step, so each Go job writes
`GOTOOLCHAIN=go1.x.y` back in the step right after setup-go; `lint-pins.sh`
requires that step and Renovate moves it with the toolchain group (example:
the go-unit job of `validate.yml` writes `GOTOOLCHAIN=go1.26.11`).
govulncheck in `build.yml` runs without setup-go on the runner's
preinstalled Go, so the toolchain switch does not cover it. For example `build.yml` runs BuildKit as
`moby/buildkit:v0.35.1@sha256:baf6138e…`, where the action's default is the
moving tag `buildx-stable-1`. `lint-pins.sh` fails a workflow that drops one
of these pins; the [trust-boundary table](#trust-boundary-who-owns-what-and-where-the-seams-are)
has a row for each.

### validate — the lint battery

Fast, deterministic, no Docker. The `conventions` job of
[`validate.yml`](../.github/workflows/validate.yml) runs well over a hundred
steps, most of them a script's unit test suite. The list below describes the main
lints by kind; it does not name every check, and it is not in the order the
job runs them. The job file is the complete list, in run order, and
[Scripts](#scripts) has a row for every script.

**One run reports every failure** (Req 7.17). GitHub normally stops a job at its
first failed step. Here every step after the checkout carries
`if: ${{ !cancelled() && steps.checkout.outcome != 'failure' }}`, so the later
steps still run and the job is red all the same. Example: on #507, before this
rule, the sixth of 107 steps failed and the 101 behind it did not run. So read
all the red steps of a run, not only the first. A step that needs a tool an
earlier, failed step should have installed goes red too: fix the earliest one
first. One step stays skipped: the Renovate config check, when the npm signature
check before it failed, because it would execute the refused packages. The
price: a red run takes as long as a green one. A new step without the condition
fails `scripts/lint-validate-steps.sh`.

**The same steps on a catalogue of one image** (Req 7.24 to 7.26). A new
catalogue starts with one definition switched on, and an adopter may remove the
example images. A suite that names an example passes here and fails there, so
the job `one image` tries both trees on every pull request. It runs twice:

1. `scripts/one-image-copy.sh` writes a copy of the tree that keeps the first
   definition of `active_set`. In the first run the other definitions are
   switched off, in the second they are removed with their charts, their VEX
   statements and their accepted-risk files.
2. `scripts/one-image-checks.sh` reads the steps of the other three jobs from
   the copy's `validate.yml` and runs them there. A new step or suite is
   included without a second list. The step that compares with a base is left
   out, because a copy has none; the log names it with that reason.

The job `one image gate` is red when either run is, and it is the required
check. When it is red while the other three jobs are green, a check or a suite
depends on an example image: let the case bring its own example, or run it only
where the example is and print a line where it is not. Example: a case that
reads `image/grafana/image.yaml` fails in the run "one image, the others
removed", which names the suite. The first definition of `active_set` must be
one that may stand alone; one of a group (valkey and valkey-compat, the three
cert-manager images) fails the copy's active-set check (Req 1.18).

- **YAML and the policy file:** yamllint (hash-pinned install, Req 7.2);
  `lint-policy-schema.sh`: `catalogue-policy.yaml`
  against its yamale schema, `catalogue-policy.schema.yaml`, so a key the
  schema does not name (a misspelled one among them), a missing key or a value
  outside its key's type, words or pattern fails with one annotation per
  violation naming the key by its dotted path, for example
  `triage.kev_cieling: Unexpected element`; a new key of the policy file needs
  its schema line in the same pull request (Req 7.12).
- **Definitions and pins:** `lint-definition-registry.sh`: every
  definition's `image:` line is the declared registry namespace, a slash and a
  name, so a definition a fork forgot to move fails by name, which no build job
  would have met, since a build job starts only for a definition whose own file
  changed (Req 7.15); `lint-catalogue-name.sh`: the policy file's signer
  identities and builder identity name the source repository it declares, its
  unsigned control digest lies under its registry namespace, and every
  definition's home address, bug-report address and source annotation name
  that repository, so a place a copy forgot to rename fails by file and line
  (Req 7.18); `lint-pins.sh`: every `image:` and `base:`
  reference, and in a definition every `uses:` value and every `vars:` value
  that is an image reference or is named `*_REFERENCE` or `*_IMAGE` (top-level
  or under a build), read from the parsed YAML in block or flow style,
  digest-pinned with a real 64-hex digest, no floating tags (failing output
  names the offending reference, Req 1.2, 1.6, 7.4; `go/build@v1`, the
  frontend's action form, is the one `uses:` without a digest), every `git+`
  source at a version ref (`#v0.1.1`, never `#main`) with a 40-hex commit
  `checksum:` of its own entry, a tarball definition's url naming
  `${target.arch}` with both arches' 64-hex pins in `vars:`, amd64 first, and a
  `runs:` line piping each pin and the download into `sha256sum -c`, every
  https download carrying the `path:` that step checks (Req 1.3),
  `dhi.io` package repositories on `/main` only in either style, the host
  matched in any case and with a port (Req 1.12; review F5, F6, F7), plus
  version-coherence across a definition's derived fields, and in the workflows
  the pins of review F29 and F30 (an npm tree only through `npm ci` from a
  lockfile followed by `npm audit signatures`, directly or through
  `scripts/npm-audit-signatures.sh`, BuildKit and binfmt by digest,
  `GOTOOLCHAIN` equal to the go.mod `toolchain` line and written back to
  `GITHUB_ENV` in the step right after setup-go, the Renovate bot image by
  digest at the validator lockfile's version).
- **The documents:** `lint-trust-table.sh`: every
  dependency the repository declares (a workflow's `uses:` and images, the
  tools of `install-tool.sh`, the packages of `.github/requirements-ci.txt`, the
  `feeds:` of `catalogue-policy.yaml`) has a row in the
  [trust-boundary table](#trust-boundary-who-owns-what-and-where-the-seams-are),
  for example a new `uses: actions/cache@…` fails with
  `.github/workflows/<file>:<line>: actions/cache has no row in the trust-boundary table (docs/user-manual.md)`
  (Req 9.15, review F36); the link check (Req 9.20): lychee,
  pinned in `install-tool.sh`, reads every tracked Markdown file offline and
  fails naming the file, the line and the link when a relative link or a
  heading anchor leads nowhere (remote addresses are not fetched);
  `lint-register-dates.sh`, which fails on a manual-controls register row
  whose "Review by" date has passed (Req 9.14, finding F92).
- **Policies, exceptions and VEX:** the Kyverno policy self-tests;
  `lint-accepted-risk.sh` (Req 6.11, 6.12); `lint-vex-product.sh`
  (Req 6.17, 6.19, 6.20).
- **Against a base, on a pull request and on a push to `main`:**
  `lint-removed.sh`, which compares the published pairs with the merge base, or
  with the commit before the push (a push that rewrote `main` fails the step
  instead, Req 2.31), `lint-vex-append.sh`, which compares the published VEX
  claims with the same base (Req 6.22), and `lint-compat.sh`, which refuses a
  compat `review_by` moved against that base without a later `decided_at`
  (Req 4.8, finding F17; all three run and report, whichever fails).
- **Time:** `lint-time.sh`, the time rule (clocks in UTC, one
  reader for calendar days; see [Scripts](#scripts)).
- **Unit tests:** the unit tests of every script in `scripts/`.
- **Renovate:** the validator's npm tree installed with `npm ci` from
  `test/renovate/package-lock.json`, `npm audit signatures` over it (through
  `npm-audit-signatures.sh`: tried again when the registry cannot be read,
  never when a signature is refused), and
  `renovate-config-validator --strict` plus the manager fixtures
  (`test/renovate/managers.test.mjs`), which prove each regex manager still
  extracts its dependencies, and does not capture anyone else's.

The `go-unit` job gofmt/vets/builds the e2e module and runs its pure helper
tests, and the `go-rescan` job does the same for the `triage/rescan`
reporter, each on its own module's Go toolchain (one `GOTOOLCHAIN` per job),
so a broken helper or a broken issue-filing tool can never merge. Since #530
the `go-rescan` job also runs the step
"hand-written Go advisories name functions their modules have (Req 6.69)":
every function a hand-written Go advisory under `triage/go-advisories/`
names must be in its package's source at the entry's `functions_read_at`,
the module fetched through the module proxy and checked against the Go
checksum database, because govulncheck reads a name its package lacks as
absent, without a word.

### build — the scan gate

The heart of the PR path. For each affected definition (matrix), the job:

1. **Detects what's affected.** Changed `image/*/image.yaml` files map
   directly. Four deliberate extras: a change under `triage/vex/` builds
   every image the *changed* statements name, on both sides of the diff
   (resolved through product purls and `definition-lib.sh`, because a
   variant publishes under its sibling's name; since the compiler produces
   each image's gate input from statements naming it alone, an untouched
   image's input cannot change);
   a changed `triage/accepted-risk/<image>.yaml` rebuilds exactly that image,
   so "the exception suppresses what it claims" is re-proved (Req 6.9); a
   smoke check under `smoke:` in `catalogue-policy.yaml` that differs from the
   base's builds its definition, so a changed check is started in the pull
   request that writes it (Req 5.14; `smoke_changed` in `definition-lib.sh`);
   and a change to `build.yml` itself builds hardened-app as a canary (the first
   active definition if hardened-app is not). Whatever a branch collects, the
   active set (`catalogue-policy.yaml` `active_set`, Req 1.14) is the one
   filter: an inactive definition leaves the matrix by name in the log and
   gets no new digest or tag (Req 1.15), the nightly rebuilds every active
   definition, and a dispatch naming an inactive one is refused.
2. **Verifies per-arch pins.** `verify-arch-pins.sh` fetches every per-arch
   pinned artifact and checks the recorded checksums against the bytes
   upstream actually serves, so a pin the PR gate never builds (arm64: the
   gate is amd64-only) is still checked before it can reach a release
   (Req 1.3).
3. **Builds** linux/amd64 through the real `dhi.io/build` frontend (the
   frontend compiling the definition *is* the authoritative schema validation,
   Req 7.2, which absorbed the retired Req 1.5), with a per-image GHA
   cache. PRs `load:` the image into the
   daemon; main builds every platform the definition declares and the policy
   admits (`catalogue-policy.yaml` `release.platforms`), and pushes by digest
   instead. On a pull request the loaded image is then **started once**
   (`scripts/smoke.sh`; Req 5.11, 5.12): by its image id, detached, with no
   network, a read-only root filesystem and every capability dropped, and it
   must print, within 60 seconds, the text its definition's check declares
   under `smoke:` in `catalogue-policy.yaml`, `${VERSION}` replaced by the
   definition's version. valkey's check is `{args: [--version], text: 'v=${VERSION} '}`,
   so valkey 9.2.2 must print `v=9.2.2 `. The exit code is not judged: the
   cert-manager images print their version and exit 1 without a cluster,
   hardened-app serves until the start removes it. A start that does not
   print its text fails the leg before anything is scanned, with an error
   naming the definition and the platform and the image's first and last
   lines under it, each behind `| ` so none can open a workflow command. A
   valkey image missing `libssl.so.3` (a fault made up for the measurement of
   2026-12-15) fails as
   `::error title=smoke::valkey linux/amd64: did not print 'v=9.2.2 ' (Req 5.12)`,
   then `| Error loading shared library libssl.so.3: ...`.
4. **Pushes to a throwaway local registry.** Trivy constructs the `pkg:oci/…`
   product purl a VEX statement must match from the image's *RepoDigest*. A
   buildx-loaded image has none, so no statement could ever match (upstream
   trivy#9399). A push to `localhost:5000` mints one.
5. **Compiles VEX and scans.** `compile-vex.sh` renders `triage/vex/` for this
   build (digest stamped in, out-of-scope statements dropped — see
   [Writing a VEX statement](#writing-a-vex-statement)), then one Trivy run
   over the policy file's decision aperture (`catalogue-policy.yaml`
   `triage.aperture`, HIGH and CRITICAL here, which `scan-image.sh` passes
   as `--severity`; Req 6.49) consumes both suppression inputs: `--vex` (compiled
   applicability claims) and `--ignorefile triage/accepted-risk/<image>.yaml`
   (time-boxed risk decisions). `--show-suppressed` keeps both visible.
   No suppression file or policy of Trivy's own applies: Trivy starts with
   `--config ''` and `--ignore-policy ''`, and an image without exceptions
   gets `--ignorefile ''`, so neither a `trivy.yaml` nor a `.trivyignore` in
   the checkout, nor `TRIVY_CONFIG`, `TRIVY_IGNOREFILE` or
   `TRIVY_IGNORE_POLICY` in the environment, hides a finding (Req 6.70).
   And no other `TRIVY_*` variable: the scan refuses to start Trivy while one
   is set, naming it, `TRIVY_DB_REPOSITORY` aside, which must hold the policy
   file's `feeds.trivy-db`.
   Measured on 2026-12-15, with the three flags given, `TRIVY_SKIP_DIRS`,
   `TRIVY_SKIP_FILES`, `TRIVY_IGNORE_STATUS` and `TRIVY_SCANNERS` each still
   emptied a report.
   Two settings reach a scan from outside the scripts, so validate stops
   them in the workflow files (Req 7.10): `scripts/lint-workflow-policy.sh`
   refuses a `TRIVY_` or `XDG_` name, `HOME`, `BASH_ENV` or an exported
   shell function that the policy file does not declare, set in a job's,
   its container's or a step's `env:` block, in a container's `options`
   (`--env`, `-e`), on any `shell:` line, at a command start in a run text
   or a `bash -c` / `sh -c` string, or on a line written to `$GITHUB_ENV`;
   it refuses a function exported in any spelling (`export -f`,
   `declare -fx`, `typeset -fx`, a `BASH_FUNC_<name>%%` value) and
   `allexport` (`set -a`, `-o allexport`) wherever it is turned on, and
   reads no comment line. It reads text, not the shell's execution, so
   these known limits stay (the owner's option A of 2026-12-16): a name
   assembled at run time (`eval "XDG_CACHE""_HOME=/tmp/c"`); a value set
   without the `NAME=` shape (`read -r XDG_CACHE_HOME`, `for XDG_CACHE_HOME
   in ...`, `printf -v XDG_CACHE_HOME ...`, `: "${XDG_CACHE_HOME:=/tmp/c}"`,
   `export XDG_CACHE_HOME+=...`); a JavaScript step calling
   `core.exportVariable`; `tee` into `$GITHUB_ENV` or a write through a
   variable holding its path; a command string given to another shell
   (`zsh -c`, `dash -c`) or holding an escaped quote; and a folder written
   to `$GITHUB_PATH`, which
   puts another `trivy` first. Each of these is plainly unusual in a workflow
   change; the check stops a setting that looks harmless.
6. **Collects reachability evidence.** govulncheck in binary mode over every
   Go binary in the linux/amd64 image: every ELF file of the exported
   filesystem, by its first four bytes and whatever its size, that
   `go version -m` reads. It reads which functions an advisory lists each
   binary holds, as a copy of their own or inlined: presence, not a call. A
   stripped binary is first given back the one symbol govulncheck needs
   (`go:func.*`, ADR 0007), so it is read as precisely as one that keeps its
   symbol table; one the step cannot read that way is not measured and fails
   the step by name. Its findings are *evidence, not a second gate*
   (`continue-on-error`); see
   [Reachability evidence](#reachability-evidence-govulncheck) (Req 6.13).
   A tool that did not install after three attempts, an image that could not
   be exported, ELF files that could not all be listed, or a binary without
   output fails the step by name, and the evidence gate in item 10 fails the
   leg on it, so "no Go binaries found" is never said about an image nobody
   looked at (review D3, finding F21). A pull request builds linux/amd64 only,
   so this step reads no arm64 binary. The published images, linux/arm64
   included, are read by the pull request that adds a statement about them:
   [the published images of an added statement](#build-the-published-images-of-an-added-statement)
   (Req 6.73).
7. **Grype second opinion** whenever a CRITICAL survives — different DB,
   different matcher, informational. (Its criterion, Req 6.6, was retired on
   2026-08-26 in favour of the declared consumers, Req 9.11 to 9.13, under
   which Grype reads every scan as the second consumer; the step stays as a
   convention.)
8. **Holds each exception to its tier against KEV.** The step "exception
   tiers against KEV (Req 6.50)" fetches the CISA KEV catalogue fresh from
   the policy file's `triage.kev_feed` and runs `check-exceptions.sh gate`
   on this image's `triage/accepted-risk/<image>.yaml` and the scan report of
   item 5. Each exception is held to the ceiling its finding earns in that
   report: a KEV-listed finding at most `kev_ceiling` (14 days here),
   whatever its severity; any other finding the ceiling of its severity
   (`triage.ceilings`); an exception that matches no finding the largest.
   One whose `expired_at` lies further from its `decided_at` than that fails
   the leg, naming the file, the finding and the tier (Req 6.50; the daily
   rescan holds every unexpired exception to the same tiers, Req 6.51). The
   fetch fails closed: a feed that cannot be fetched fails the pull request by
   name, and so does a fetched file that is not the catalogue (no
   `vulnerabilities` list, an empty one, or a `count` that differs from its
   length), rather than tiering every exploited finding as if CISA listed
   none (Req 6.59; the rescan fails the same way, Req 6.60). For example,
   drill #313 pointed the feed at an address no resolver answers, and build
   run 40021724071 failed at this step with `drill-app: the CISA KEV feed
   (https://kev-feed.invalid/known_exploited_vulnerabilities.json) is
   unavailable, so the exception tiers cannot be evaluated; this pull request
   fails closed (Req 6.59)` (ledger row 6.59 in
   [`live-evidence.md`](live-evidence.md)).
9. **Gate.** Any surviving HIGH or CRITICAL fails the job (Req 6.1), with an
   error message that names each finding (id, package, installed and fixed
   version) and the four ways out, strongest first: avoid · fix · prove it
   does not apply · accept/transfer for a bounded time. Scan reports upload
   as artifacts either way, with the govulncheck JSON of each binary
   (`gv/`, per Go binary its extract and scans, with the report).
10. **Evidence gates.** Two steps after the gate fail the job when evidence
   is missing, never on what the evidence says. "govulncheck evidence gate
   (Req 6.13)" fails when step 6 did not produce its evidence (finding F21)
   or could not write its notices (Req 6.77).
   "VEX portability gate (Req 9.12)" fails when no portability block was
   written for the image, or, under `consumers.gating: true`, on a
   divergence (findings F33, F34). For example, a pull request on which
   Grype's portability scan produced no record still gets its block, with Grype "not measured" and a
   warning, and stays green; one on which Trivy's report could not be
   normalised gets no block and is red, the reason named. The lines and what
   to do: [Troubleshooting](#troubleshooting).

Measured, not inferred: the local-registry step exists because it was
measured — with no RepoDigest, *every* OpenVEX product form (digest-pinned,
registry-qualified, bare) matched nothing, silently. Most of this pipeline's
odd-looking moves carry a comment like that in the workflow source; when in
doubt, read `build.yml` — it is deliberately over-commented.

### build: the published images of an added statement

A statement that says `not_affected` because the vulnerable code is never run
(`vulnerable_code_not_in_execute_path`) is attached to every platform manifest
of its image, linux/arm64 as well (Req 6.29), while the report of item 6 above
reads the pull request's own linux/amd64 build. So the pull request that adds
such a statement also reads the images that are already published and that the
statement names, each platform manifest from its own image (Req 6.73). Three
jobs of `build.yml` do it, on a pull request only:

1. **"published images of added statements"** lists what to read.
   `statement-images.sh` takes the statements the pull request adds, added
   as `lint-vex-append.sh` counts it, and prints each product's image: a
   product at a version names that tag, and a product without a version names
   every tag of each definition that publishes its repository.
   `image-manifests.sh` asks the registry for each tag's platform manifests
   with `crane`, without a login. Tags that serve the same manifest are read
   once.
2. **"functions of published `<image>:<tags>` (linux/amd64)"** and the same
   for **linux/arm64** read one platform manifest per leg. The arm64 legs run
   on an arm64 runner (`ubuntu-24.04-arm`, declared under
   `workflows.build.yml.jobs` in `catalogue-policy.yaml`), because a stripped
   binary is given its symbol back by the runner's own `objcopy`, which opens
   files of its own processor only. Each leg runs `go-function-published.sh`:
   the image pulled by its digest, its filesystem exported, and every Go
   binary read by the two scripts of item 6.
3. **"build gate"** takes the three jobs as success or skipped and is red on
   anything else.

What a leg shows: one notice per Go binary on the run page, and in its summary
the report under `### Go functions: <repository>:<tags> (<platform>, <digest>)`,
read as in [Reading job summaries](#reading-job-summaries).

The notice is one line that a program can read through GitHub's API, which
does not give out a job summary (Req 6.77). After `<repository>@<digest>:
<binary>:` it counts the four answers and then names every advisory of the
report. The end of such a line, with two of its advisories:

```
0 no listed package present, 3 not measured; GO-2026-7138 (CVE-2026-85280, GHSA-hwp8-w8pv-xq8f): not measured; GO-2026-7052 (CVE-2026-97047): listed functions present
```

- Each advisory has its identifier, its aliases in brackets where it has any,
  and one of four answers: `listed functions present`, `package present, no
  listed function`, `no listed package present` or `not measured`. Why one was
  not measured stands in the summary's report alone.
- Hand-written advisories (`x_`) come first, then Go's from the newest down.
- A notice is held to 4,000 bytes, because GitHub's runner cuts one at 4,096
  characters without saying so. What does not fit is counted at the end, for
  example `; 6 of 70 advisories left out`: the oldest are left out, and the
  summary's report has them.
- A binary the scan refused has no advisory to name: `1 not measured`.

The build of item 6 writes the same notices for the image a pull request
builds. For example, the drill of #591 added a statement that names grafana
`13.1.11-alpine3.23` and cert-manager-webhook `1.21.3-alpine3.23`, and build
run 51615086375 read their four platform manifests in four green legs. The
arm64 leg of grafana read the server and the two plugins Grafana ships
stripped, with the counts of the amd64 leg and none not measured (ledger row
6.73 in [`live-evidence.md`](live-evidence.md)).

Not measured, and green:

- a tag nothing is published under yet, which is what a statement written in
  the pull request that bumps the version names: one notice and one summary
  line, `not measured, no image is published under this tag`;
- a product that names no image of the catalogue: one notice.

Nothing was read for these, so there is no report to cite for them.

Red, each by name:

- a manifest that cannot be pulled or exported;
- a Go binary the scan cannot read precisely, named with its path, its Go
  release and the manifest's platform; the report is still printed, with that
  binary as not measured;
- a scan that broke on a binary, a govulncheck that did not install after
  three attempts, or any other failure of the read, each naming the manifest;
- a tag whose manifest cannot be read, that serves no image index, or that
  holds a platform other than linux/amd64 and linux/arm64;
- a change `lint-vex-append.sh` refuses, since which statements are new is
  then not settled.

For example, the second run of that drill, 51621389472, gave the arm64 leg a
time limit no restore can meet. The leg failed with
`::error::ghcr.io/mm-weber/dhc/cert-manager-webhook@sha256:0e42f758f8be8c0db327af47edde5173360e4ba949d3e813715e896cb1b73cc9 (linux/arm64): usr/local/bin/cert-manager-webhook (go1.27.5): not read, gofunc-address reached its time limit of 0.001 s (Req 6.73, 6.16)`,
the amd64 leg stayed green, and the build gate said
`function-read-arm64: failure`.

A pull request that adds no such statement runs the first job alone, about
ten seconds, and the two reads are skipped. Which of these reports a
statement's log entry has to cite is Req 6.74.

### chart — render + policy gate

*Every* chart is rendered on *every* PR (`render-chart.sh` handles both
shapes: owned `Chart.yaml` charts via `helm template <dir>`; adapted charts
by `helm pull` at the exact pinned version, the archive's sha256 checked
against `upstream.sha256`, then `helm template` of that local file with the
overlay, Req 4.1, finding F15) and the manifests are evaluated by all three
Kyverno policies and one carried set: `require-image-digest` (a real 64-hex
digest; placeholders fail), `restrict-registries` (only the declared registry
namespace, in any of the three container lists, rendered from
`catalogue-policy.yaml`), and the restricted Pod Security Standard (Req 4.6):
Kyverno's nineteen published policies of it, carried unedited in
`policies/pod-security-vpol/` at commit 16957b00 of `kyverno/policies` and held
to their checksums by `scripts/lint-carried.sh` (Req 7.14), which read the pod
and every container, init container and ephemeral container (finding F16). For example, a pod
with `runAsNonRoot: true` whose container sets `runAsUser: 0` fails it, and
so does a non-root pod with no seccomp profile. Restricted does not check the
exact UID and GID 65532 or a read-only root filesystem: the e2e asserts those
on live pods (Req 5.4). The standard is the carried text at its commit, so a
Kyverno upgrade cannot change it unseen, and moving to a newer commit is a
hand step (register row M35). It follows the standard's rule since Kubernetes
v1.35: a pod in its own user namespace (`hostUsers: false`) may leave
`runAsNonRoot` unset and run as UID 0, the isolation being the cluster's (its
nodes must support user namespaces). The carried files keep upstream's action
`Audit`: the gate reads the command line's result, which fails such a pod
whatever the action says, and a cluster that is to refuse it at admission
takes the set from upstream and sets the action there. Owned charts
additionally get `ct lint`.
Install-level verification is deliberately *not* here — that is the e2e
suite's job.

### e2e — the kind suite

For each component a PR touches (chart *or* any active definition it
deploys; a change to the harness itself, `test/go.mod` and `test/go.sum`
included, smoke-tests on hardened-app, or the first component if that is
inactive), the workflow provisions an ephemeral
kind cluster and runs the Ginkgo suite (Req 5.2). A component is a chart
directory whose `deploys:` list in `chart/<c>/chart.yaml` names an active
definition (Req 1.14; task 14.2): that list, not a name prefix, is how a
changed definition finds its chart, which is what lets three definitions
share cert-manager's chart and the valkey chart stand in for both valkey
definitions.

- **Image access:** kubelet on each kind node gets a ghcr `config.json`,
  because charts pin the multi-arch *index* digest and a `kind load`-ed image
  carries a single-arch manifest digest — containerd would never match it.
  Pods therefore pull the exact pinned digest, authenticated. That digest is
  the published one (Req 5.2): a definition change is exercised after its
  release, through the chart-pin bump that follows it and runs the upgrade
  path (Req 5.6).
- **Assertions:** workload pods Ready within 5 minutes (Req 5.3); live pod
  securityContext matches the restricted profile — UID/GID 65532,
  RunAsNonRoot, read-only rootfs, seccomp RuntimeDefault (Req 5.4); then the
  functional probe the chart declares (`probe:` in `chart/<c>/chart.yaml`,
  resolved through the `probes` registry in `test/e2e`; Req 5.5):
  `certificate-issuance` (cert-manager issues a Certificate to Ready, one
  probe for its three images), `http-health` (grafana answers its HTTP
  health endpoint), `set-get` (valkey completes a SET/GET round-trip through
  the Service via a Job using the live Deployment's own image, one probe for
  both valkey definitions), `http-200` (hardened-app returns HTTP 200). One
  probe per chart, executed once per install however many definitions the
  chart deploys. validate fails an active definition whose chart declares no
  probe, unless the policy file declares a proof of kind none for it with a
  reason of one line, printed by name on every run (`scripts/lint-probes.sh`, Req 5.8 to
  5.10); a Go unit test holds every declared name to a registration.
  A registration no chart declares is allowed (Req 7.24), so removing a chart
  needs no change to the Go code.
- **Upgrade path on bumps** (Req 5.6): two bump shapes are detected, a
  chart-version bump (`chart/<c>/chart.yaml` `upstream.version` changed vs the
  base branch) and an image/values bump (the deployed values file changed; the
  base branch's copy is snapshotted). The suite then installs the base state
  first, upgrades to the proposed one, waits for *rollout completion* (so old
  pods can't pass the assertions), and re-asserts everything.
- **The chart archive is checked** (Req 4.1, finding F15): an adapted chart is
  installed or upgraded from its archive, pulled at the exact pinned version
  and checked against `upstream.sha256` before helm runs
  (`install.Deploy` in `test/install`). The one exception is the base state
  of a chart-version bump: it is installed from `--repo/--version`,
  unchecked, because the pull request's `chart.yaml` holds only the proposed
  version's sha256. The version the pull request ships is always the checked
  archive.
- **Diagnostics on failure** (Req 5.7): the suite dumps
  pods/events/deployments per spec failure, and the workflow adds
  cluster-wide describes, per-pod logs, and `kind export logs` — all uploaded
  as artifacts.

### The release path (merge to main, the nightly, or a dispatch)

The same build job, different arm. On main the affected images are rebuilt
for every declared platform and released in this order, and the order is the
design (Req 2.7 to 2.13; "look first, sign what you looked at, label last"):

1. **Push by digest, no tag.** The image lands in the registry addressed by
   content only; nobody pulling a tag sees a change yet.
2. **Enumerate the platform manifests** of the pushed index (BuildKit's
   attestation manifests excluded), then **start every declared platform
   once** from the pushed index by its digest, as a consumer pulls it, with
   the check and the restrictions of the pull request's start (Req 5.11,
   5.12): linux/amd64 natively, linux/arm64 under the emulation the job
   registers. The build cross-compiles, so this is the first time an image's
   arm64 code runs at length. Every platform is tried and named; if any did
   not print its text, the step fails and nothing below runs: the digest
   stays pushed, untagged. A nightly publish has no pull request, so this is
   its only start.
3. **Scan the pushed digest itself**, one platform manifest at a time by its
   own digest, through `scan-image.sh`, the same script and inputs the PR
   gate uses (compiled VEX + accepted-risk file). No report for any manifest
   means nothing is signed and nothing is tagged (Req 2.26).
4. **Fail-closed switch** (`catalogue-policy.yaml` `release.fail_closed`):
   when on, an uncovered finding stops here, unsigned and untagged (Req 2.13),
   naming each finding per platform manifest in the annotation and the
   summary, the way the PR gate does. Off by default: the finding becomes an
   `under_investigation` statement and the release completes (Req 2.12). The
   switch, the publish policy, the platforms and the cron are read through
   `scripts/release-policy.sh`, which refuses a misspelt value (`yes`,
   `True`, `on_change`) instead of taking the fail-open branch on it; validate
   runs the same check (review D3).
5. **Attest each manifest's scan report** (`scripts/convert-vuln-report.sh`,
   then `cosign attest --type vuln`). The conversion starts Trivy as the scan
   does, with no settings file, no ignore file or policy, the declared
   severities and no stray `TRIVY_` setting (Req 6.70): measured on
   2026-12-16, a stray `trivy.yaml` with `severity: [CRITICAL]` cut a signed
   record of 22 findings to 6, and the scan alone would not have shown it.
6. **Compile the OpenVEX document a second time**, folding in what the scan
   still reports as `under_investigation` with that report's timestamp.
7. **Sign and attest**: `cosign sign --recursive` (index and every platform
   manifest); per manifest, Syft's SPDX and CycloneDX SBOMs and the one
   OpenVEX document; on the index, each platform's SPDX and the same OpenVEX
   document (ADR 0003: exactly one VEX document per digest).
8. **Provenance**, unless `release.provenance` is `off`: GitHub's provenance
   service signs one statement naming the index and every platform manifest,
   `unpack-provenance.sh` stores it beside each digest as one more layer of
   cosign's attestation manifest, and `check-provenance.sh` verifies each
   digest before any tag (Req 2.9, 2.27). A stop here is described in
   [A release stopped at the provenance steps](#a-release-stopped-at-the-provenance-steps).
9. **Tags last, one at a time, unless main has moved on with this
   image or a tag already serves a newer build.** The step "apply definition-derived tags" runs `scripts/apply-tags.sh`, which does four
   things in this order:
   1. **Tip check** (Req 2.34). Before any tag is written it reads main's tip
      with `git ls-remote <server>/<repository> refs/heads/main` (no token,
      the repository is public), tried up to four times, 10, 30 and 90
      seconds apart. When the tip is the commit this leg was built from, the
      tags move. When it is a newer commit, the script asks GitHub's compare
      API which files changed between the two
      (`GET <api>/repos/<repository>/compare/<commit>...<tip>`, with the
      job's `GITHUB_TOKEN` in a header file, never on the command line,
      retried the same way) and hands the paths to `push_selection` in
      `scripts/definition-lib.sh`, the same function build.yml's job
      "affected definitions" uses to pick what a push to main releases
      (today `image/<name>/image.yaml` alone; build.yml, VEX and
      accepted-risk files pick a definition only on a pull request):
      - a changed path picks this definition: that commit's own push run
        releases it, so no tag moves. The leg prints
        `::notice::<name>: not tagged: built from <commit>, main is now at <tip>, which changes <name>: <path> (Req 2.34)`
        (the first such path), writes the same line without `::notice::`
        to the job summary and ends green;
      - no changed path picks it: the tags move as below, and the leg prints
        `::notice::<name>: built from <commit>, main moved to <tip> without changing <name> (Req 2.34)`
        and writes the same line to the summary.

      Both commits are shortened to seven characters. No tag moves and the
      leg goes red, naming the reason in an `::error::` line, when the tip
      cannot be read, or the compare cannot be read, or its answer may not
      name every change: a status other than `ahead` (the leg's commit is
      not an ancestor of the tip), no files list, or 300 files or more (the
      most GitHub lists). It never tags on an unknown tip or an unknown
      change set.
   2. **No move back to an older build** (Req 2.34). Still before any
      write, each tag is read with `crane manifest <image>:<tag>`. A tag not
      there yet (`MANIFEST_UNKNOWN`) is a first publish; any other failed
      read moves no tag and the leg goes red. A tag on another digest than
      the signed one has its build commit read from BuildKit's provenance
      record, which the build step attaches to the index on main
      (`provenance: mode=max`): the index's entries annotated
      `vnd.docker.reference.type: attestation-manifest`, in each the layer
      annotated `in-toto.io/predicate-type: https://slsa.dev/provenance/v1`
      (read with `crane manifest` and `crane blob`), and in that statement
      `.predicate.runDetails.metadata.buildkit_metadata.vcs.revision`, else
      `.predicate.buildDefinition.internalParameters.github_workflow_sha`.
      A `crane manifest` or `crane blob` that fails while reading that
      record moves no tag and the leg goes red:
      `::error::<name>: the build record of <tag> could not be read; no tag moved (Req 2.34)`.
      When the tag's build commit is the leg's own, the later run is the
      newer build (a nightly that picked up a package fix): the record's
      `.predicate.buildDefinition.internalParameters.github_run_id` is
      compared with this run's `GITHUB_RUN_ID` (set by the runner) as
      numbers, not as text:
      - a later run: no tag moves. The leg prints
        `::notice::<name>: not tagged: <tag> already serves a later build of the same commit (run <run id>, this is run <this run id>) (Req 2.34)`,
        writes the same line without `::notice::` to the job summary and
        ends green;
      - the same run (a re-run keeps its run id) or an earlier one: the
        check goes on to the next tag, then the tags move;
      - a record that names no run id: treated as older, the check goes on
        and the leg prints
        `::warning::<name>: <tag> serves a build of the same commit whose record names no run id, treated as older`.

      For any other commit GitHub's compare API orders the two
      (`GET <api>/repos/<repository>/compare/<commit>...<tag's commit>`,
      the same header file and retries; each build commit compared once):
      - `ahead`, the tag's build is newer: no tag moves. The leg prints
        `::notice::<name>: not tagged: <tag> already serves a build of <tag's commit>, newer than <commit> (Req 2.34)`,
        writes the same line without `::notice::` to the job summary and
        ends green;
      - `behind` or `identical`, the tag's build is older: the check goes
        on to the next tag, then the tags move;
      - `diverged` (the line says `is diverged: neither build is newer`),
        any other status (`is <status>`), an answer whose status cannot be
        read (`is unreadable`), or a compare that cannot be read: no tag
        moves and the leg goes red, naming the tag and both commits in an
        `::error::` line.

      A digest whose record was read but names no build commit (published
      before the build attached `mode=max` provenance) is treated as older:
      the tags move and the leg prints
      `::warning::<name>: <tag> has no build record (published before provenance mode=max), treated as older`,
      a choice the owner may revisit.
   3. **Copy, full version first** (Req 2.35). Each tag is written with
      `crane tag <image>@<digest> <tag>`, which copies the signed manifest's
      bytes inside the image's own repository: the full version tag first,
      then major.minor, then major, counted by the dots of the version
      before the first `-`, whatever the order of `tags:` in image.yaml.
      Every line of the step's tags must be `<image>:<tag>`, as the meta
      step writes them; any other line (a bare `9.1.3`, which crane would
      read as Docker Hub's `library/9.1.3`, or a reference in another
      repository such as `ghcr.io/mm-weber/grafana:12` on valkey's
      leg) ends the step with exit 2 naming the line, before anything is
      read or written.
   4. **Read back before the next** (Req 2.36). After each write `crane
      digest` reads the tag back; the next tag is written only when it
      resolves to the signed digest. A read-back that names another digest,
      or a write or a read that fails, stops there: no further tag moves, the
      leg goes red with one `::error::` line naming the tag, then the digest it
      read and the signed digest (a mismatch) or the write or read that
      failed, then the tags not written (`stopped before <tags>`). The job
      summary gets three lines: `<name>: stopped at <tag>, the tags after it
      not written (Req 2.36)`; `moved: <tags>`, the tags written before it
      and, on a mismatch, that tag too, since it was written; `not moved:
      <tags>`, the tag it stopped at and every tag after it. On success it prints `<tag> -> <digest>` per tag and
      writes `<name>: published <n> tag(s) on <digest>` to the summary.

   Example, valkey 9.1.3 (tags `9-alpine3.23`, `9.1-alpine3.23`,
   `9.1.3-alpine3.23`): the nightly builds valkey from, say, commit `a1b2c3d`.
   - Nothing lands on main meanwhile: `9.1.3-alpine3.23` is written and
     read back, then `9.1-alpine3.23`, then `9-alpine3.23`; the summary
     says `valkey: published 3 tag(s) on sha256:...`.
   - A bump of valkey's image.yaml merges while the leg signs, so main's
     tip is now `e4f5a6b`, which changes `image/valkey/image.yaml`: no tag
     moves, the log and the summary say `valkey: not tagged: built from
     a1b2c3d, main is now at e4f5a6b, which changes valkey:
     image/valkey/image.yaml (Req 2.34)`, and the leg is green. The new
     digest is signed and attested but untagged (frozen, Req 2.11); the tags
     stay on the last release until the merge's own push run, whose valkey
     leg waits in `release-valkey` behind this one, releases valkey from
     `e4f5a6b`.
   - A docs-only merge lands at 04:55 while the nightly's grafana leg
     (started 04:47, built from `a1b2c3d`) signs, so main's tip is now
     `e4f5a6b`: the compare lists `docs/user-manual.md` alone, which picks
     no definition, so grafana's tags move as in the first case, and the
     summary says `grafana: built from a1b2c3d, main moved to e4f5a6b
     without changing grafana (Req 2.34)`. The merge's push run has no
     grafana leg, so skipping here would hold grafana's security fix back to
     the next nightly. A merge that changes build.yml alone does the same:
     a push picks definitions by their image.yaml only.
   - Monday's nightly, built from `9e8f7a6`, rebuilt grafana with a
     package security fix and moved its tags. The owner then re-runs
     Sunday's failed grafana leg, built from the older `5d4c3b2`. No commit
     since `5d4c3b2` changes `image/grafana/image.yaml`, so the tip check
     lets it through; but `13.1.7-alpine3.23` already serves a build whose
     provenance record names `9e8f7a6`, and the compare
     `5d4c3b2...9e8f7a6` answers `ahead`. No tag moves, the leg is green,
     and the log and the summary say `grafana: not tagged:
     13.1.7-alpine3.23 already serves a build of 9e8f7a6, newer than
     5d4c3b2 (Req 2.34)`. Without this check the re-run would have moved
     grafana's tags back to Sunday's unpatched build.
   - Monday's and Tuesday's nightlies both build grafana from the same
     commit `3f2e1d0`, nothing having merged in between; Tuesday's
     (run `40198765432`) picks up an Alpine package fix and moves the
     tags. The owner then re-runs Monday's failed grafana leg (run
     `40112233445`; a re-run keeps its run id). The tip check lets it
     through, and the build commit of `13.1.7-alpine3.23` is its own, so
     the run ids decide: `40198765432` is later, no tag moves, the leg is
     green, and the log and the summary say `grafana: not tagged:
     13.1.7-alpine3.23 already serves a later build of the same commit
     (run 40198765432, this is run 40112233445) (Req 2.34)`. Without this
     check the re-run would have moved the tags back to Monday's build,
     without the package fix.
   - The read-back of `9.1-alpine3.23` names another digest: the run goes red
     at that tag, `9.1.3-alpine3.23` is already on the new release,
     `9-alpine3.23` is not written and stays on the last good release.

   Nothing is rolled back after a stop: with this order every tag stays on a
   signed release, the full tag on the new one and the aliases not written on
   the last good one, which the next release moves on. This is the one step
   where a failed leg can still have published. Two runs never tag one
   definition at once (Req 2.33): on main the release job's concurrency group
   is `release-<name>` with `cancel-in-progress: false`, so the nightly, a
   merge, a dispatch and a re-run of one definition wait for each other while
   the other definitions go on. The group carries `queue: max`, so waiting
   legs queue (up to 100) and run in order; none is cancelled by a later
   arrival. A pull request's leg gets a group of its
   own run (`build-<name>-<run id>`) and never waits on a release.
   `lint-release-steps.sh` in validate holds the group and the step's wiring.
   What this cannot close: a window of seconds between the tip check and the
   first write, in which a newer commit can land, and a tag moved by hand,
   which is seen only when the next release reads it back. A known limit: a
   single commit that edits a definition's image.yaml and takes it out of the
   active set skips the older leg's tags (the commit changes the definition)
   while its own push run leaves the definition out (inactive, not built), so
   the tags stay on its last good release, which is what deactivating it
   wants.

A failure at any step before the tag step publishes nothing from its leg and
reports itself (Req 2.5).
Each definition is its own leg of the build matrix (`fail-fast: false`),
so the other legs of the run go on and release: in the nightly run one
broken image does not hold back another image's security fix. Example: in a
run building grafana and valkey whose valkey leg fails at its release-time
scan, grafana's leg still pushes, signs, attests and tags; valkey's digest,
already pushed by digest only, is never signed or tagged, so valkey
publishes nothing; the build gate turns the run red. BuildKit
provenance (`mode=max`) is attached by the build itself.

**The nightly** (`build.yml` on the `47 4 * * *` cron, Req 2.14) runs the
same arm for every definition, but builds locally first and asks
`package-set-diff.sh` whether anything changed: the canonicalised package set
(purl plus apk pull checksum, per platform manifest) of the local build is
compared with the one in the CycloneDX SBOM attested to the digest the full
release tag points at. Every platform both sides have is compared: one whose
attested list cannot be read is named with its reason and the others still show
their difference, and platform sets that differ are both named before the shared
platforms are compared (finding F45). An attested document that verifies but
holds no components list, or a list with an entry that cannot be read, counts
as unreadable, never as an empty package set.
Example, made up: linux/amd64's list cannot be read and linux/arm64 moves from
`busybox@1.37.0-r30` to `busybox@1.37.0-r31`; the summary names amd64 with its
reason and shows arm64's difference, and the image is published. Equal, under the default `on-change` publish policy:
the run stops before the push, publishes nothing, stays green, and logs
whether the digests happened to match (a free reproducibility measurement).
Different, or nothing published yet, or the `always` policy: the release
arm above runs and the summary shows the difference of each platform that could
be compared (Req 2.15 to 2.17). A
manual dispatch never compares: a human asking for a release gets one. A
tool the comparator needs that is not on PATH fails the run by name and
publishes nothing: a broken runner is neither a change nor a no-change
(measured 2026-09-08, when a late cosign install had published every
definition every night for a week).

### Reading job summaries

The scan gate writes its whole story to the job summary (and mirrors it to
the log, which — unlike summaries — is API-readable). The blocks, top to
bottom:

- **Uncovered counts + "Still uncovered" table** — the findings you must act
  on: CVE, severity (CRITICAL first), package, installed/fixed versions, and
  **Binary** — the target inside the image, which on a repackage image is the
  whole triage question.
- **"Not affected — VEX" table** — what the compiled statements suppressed. If
  statements exist but suppressed nothing, the summary says so explicitly —
  an inert statement is otherwise indistinguishable from a correct one.
- **"Accepted risk" table** — what the exception file suppressed, *per binary*
  (Req 6.27), the file itself inlined (owner + expiry visible without leaving
  the page), and a call-out of every entry that suppressed nothing
  (Req 6.26) — a `paths:` matching no file is silently accepted by Trivy, so
  dead entries are reported, never failed.
- **"Product identifier for this image"** — the purl a VEX statement's
  `products[].@id` must match, taken from the same report the gate used. Copy
  it when authoring the next statement (drop the `@sha256:…` digest — the
  compiler adds the right one per build). Below it, "what Trivy matched
  against" and the versionless **subcomponent** purls for the uncovered
  findings — the other half of a statement, so neither half is ever
  hand-guessed.
- **"Go functions"** (the govulncheck table): per Go binary, one row per
  advisory, one of four answers: listed functions present (naming each), the
  package present with no listed function, no listed package present, or not
  measured with its reason; the legend under it says what each answer permits
  and that presence is not a call. A leg that reads a published image
  (Req 6.73) writes the same table under a heading that names the tags, the
  platform and the manifest's digest.

The daily rescan's summary adds the **consumer smoke test** (Req 9.13: the
README's verify recipe, its published commands run unchanged, one step per
shell, against one supported digest (`REF` set to it), each step's result
(ok or failed; the exit code of a failed step stands in the step's error
line), a missing opening line named, each
suppressing statement counted as suppressed a
reported finding, nothing to suppress (the finding is not reported at
all) or missing (Trivy still reports the finding, which fails the run), and
the `--vex oci` reading compared with the extracted document) and the **VEX
portability block** (Req 9.12: per statement the authoritative scanner
suppressed on a supported platform manifest, each other consumer's result);
PR scans carry the same block for the image under review.

How the smoke test finds the finding a statement answers: it matches the
two the way OpenVEX itself does (go-vex v0.2.9 `PurlMatches`, the owner's
decision of 2026-12-02). The package's type, namespace and name must be
equal; a version is compared only when the statement names one (then it
must be equal, Trivy's leading `v` ignored); every qualifier the statement
names must be on the finding with the same value. Our statements name the
package without a version (Req 6.19) and Trivy's findings carry one, so the
statement on CVE-2026-100349 about `pkg:golang/github.com/getkin/kin-openapi`
matches the finding on `pkg:golang/github.com/getkin/kin-openapi@v0.133.0`.
A statement without a subcomponent matches every package of its CVE. When
several statements match one finding, the newest by its own timestamp
decides, so a claim corrected by a later statement is not expected to
suppress. Until 2026-12-02 the test compared the exact package key the
portability block uses, version included: no statement ever matched a
finding, every one counted as nothing to suppress, and missing could not
happen. Then the **VEX
compilation report** (Req 6.33):
per image, the scanned digest, statements applied, statements dropped. A
digest whose compile failed has no row: it is not scanned, and the job's last
step names each of its platform manifests as not scanned (troubleshooting
below). This is what distinguishes "compiled nothing" from "never compiled";
both otherwise produce an identical green run.

The rescan's summary also counts the scan reports (Req 6.42 as amended
2026-12-21): the line `- scan reports kept: N, attested: M (skipped and
failed digests not counted)`, and per digest the columns "Reports attested"
and "Reports kept" of the re-attestation table. A kept report is one platform
manifest whose scan of that day found what its attested report says, so
nothing was signed for it; it was scanned like every other. Many kept and few
attested is an ordinary day.

A red rescan names every promise it did not keep that day, not only the
first: since review disposition D1 (2026-09-09) every step after the scan
runs regardless of what failed above it, with the outcome of the step that
produces its input as its only condition, and refuses by name when that
input is missing. So an upstream signal that moved (a `supply-chain` issue,
register M18) no longer suspends the visibility invariant, the admission
proof, the posture checks, the smoke test or the status issue while it
waits for a decision; a KEV feed outage still withholds the exception
tiers, the issue set and the status, because those are evaluations nobody
made, and says so; without a status nothing is committed, so the day's closes
and reopens are not applied either (Req 6.72). A KEV file that downloads but is not the catalogue
counts as that outage (cluster 3.6): one that does not parse, one that
parses but holds no list (`{}`, or a body like
`{"message":"rate limited"}`), and one whose `count` differs from the
length of its `vulnerabilities` list. Every reader of the file refuses it
by name under the one shared rule: `check-exceptions.sh` in the invariants
step (and in the pull request gate, Req 6.59), the reporter
`cmd/rescan-report` in the fill-in step and in "build issue set (tested
reporter)", and `cmd/rescan-status` in the status step. The reporter used
to warn and go on, filing issues that said "CISA KEV: no"; it now ends
without printing an issue, so no issue set is built on a KEV status nobody
evaluated. Read the summary's annotations top to bottom; each
failing step is one line.

Three reads of the rescan fail by name where they once answered empty
(cluster 3.3). The job's last step, "every platform manifest was scanned
(Req 2.22, 6.3, 6.42)", runs after the summary and the artifact upload: the
scan step skips and counts a platform manifest whose scan failed, and this
step fails the run with one line per such manifest. A failed VEX compile
lands in the same record (time rule review of 2026-12-01, finding 5): the
scan step compiles each digest's VEX before it scans that digest's platform
manifests, and when the compile fails it prints one error line naming the
digest, scans none of that digest's platform manifests, records each of
them in `rescan-out/unscanned.tsv` and counts each as failed, then goes on
with the next digest. The reason: a failed compile leaves an empty VEX
directory, and an image scanned without its VEX shows every decided finding
as open again. Until that day the compile's failure was ignored and the
scan went ahead. For the rest of the run such a digest is treated like one
whose scan failed: the re-attestation skips it that day (no report for its
platform manifests), and the issue lifecycle sees incomplete evidence, so a
supported digest blocks every close. A previous OpenVEX
document that cannot be read through verification fails its digest in the
re-attestation step, and a read of the open cve issues that still fails
after its retries fails its own step ("open cve issues (finding -> issue)",
or the dedup step). The summary's line "issues decided on
evidence" counts what is to close, to reopen, kept open and
`held (evidence missing on a manifest)`, the last being the number of
closes and reopens the decision held because a supported digest's scan
reports were not attested today and no scan report attested earlier
counted for the finding, each also named in its own
`::error::issue lifecycle: #<n> (<id>) held:` line
([rescan CVE issues](#rescan-cve-issues)). What was then applied is a line
of the job "apply the issue closes and reopens", for example
`issue closes and reopens: closed 1 of 1, reopened 0 of 0, relabelled 0 of 0
decided` (Req 6.72). Until 2026-12-18 (task 26.3) the first line
ended with `withheld (re-attestation failed)`, and one failed digest held
back every close, reopen and relabel of the day. On a day the
re-attestation did not run at all (the read of the open cve issues failed
first), the decision step refuses to run without the record
(`rescan-lifecycle: reattest-record: open …/reattest.jsonl: no such file or
directory`), nothing is decided or applied, and every count of the line
reads 0. The same holds on a day the record's last line is cut off by a
re-attestation killed while writing: the decision stops with
`rescan-lifecycle: reattest-record: …/reattest.jsonl:<n>: unexpected end of
JSON input` and nothing is applied. On a day a digest's re-attestation failed, the summary's
line "catalogue status" ends with
`; N digest(s) not re-attested today: <names> (Req 6.63)`, each name the
repository's short name and the digest's first 12 hex digits, read from the
record's `failed` lines, for example
`; 1 digest(s) not re-attested today: valkey@sha256:1a2b3c4d5e6f (Req 6.63)`.
The status is still published that day, that digest held back with its last
published clocks ([the catalogue status issue](#the-catalogue-status-issue)).
When `jq` fails on a line of the record, the summary does not stop there.
The usual cause is a last line cut off because the re-attestation was
killed while writing, by a cancelled or timed-out run: the line then names
the digests whose `failed` lines came before the cut and adds
`; the re-attestation record could not be read whole (...)`, the
re-attestation table keeps its rows and says the same under them, and every
section in between is printed. No status is published on such a day: the
status step refuses a record it cannot read, naming the line.

A digest whose definition cannot be read lands in the same record (cluster
3.7): the scan step prints one error line naming the digest, compiles and
scans nothing under a guessed name, records each of its platform manifests
in `rescan-out/unscanned.tsv` and goes on with the next digest. How the
definition is read, and why the repository's name is not enough:
[which definition a digest belongs to](#which-definition-a-digest-belongs-to).

The lookup of the status issue fails by name the same way (cluster 3.4). The
step "catalogue status, the previously published data (Req 6.46)" finds the
month's status issue through `scripts/status-issue.sh` (one issue per UTC
month since F72; [the catalogue status issue](#the-catalogue-status-issue)).
A lookup that still fails after its retries, a refusal (for example two
issues that both name 2026-12), or a body file that cannot be written fails
that step, and the steps keyed on it do not run: no check of the inactive
definitions, no status issue, no status upload, no commit to the status
branch and no catalogue page that day. The step "catalogue
status, the status branch fetched (Req 6.47, 6.79)" has fetched the status
branch before ([where the status data is](#status-data)); after a fetch that
failed the lookup's step stops too, and it is never read as "no branch yet". The scan, the
re-attestation and the filing of new issues do not depend on it. The closes and
reopens are still decided, but with no commit none is applied: each is named,
and the next run decides again (Req 6.72). A failed lookup is never read as "no status
issue yet", so no second status issue is opened.

A failed EPSS lookup is a warning, not a red run (cluster 3.6). The enrich
step asks FIRST.org once for the day's CVE ids (the file `cves.txt`)
through `scripts/epss-lookup.sh`, at the address `feeds.first-epss` of
`catalogue-policy.yaml`. The script follows redirects and retries
every kind of failure (curl's `--retry 3 --retry-all-errors`), and it
counts an incomplete answer as a failed lookup: one whose `total` is larger
than the number of rows it holds, because the API's page size cut it. When
the lookup still fails, the step warns *"::warning::enrich: the EPSS lookup failed; today's new issues
carry 'EPSS: unavailable' and a later run fills the cell in (F18)"*, the
day's new issues are filed with the EPSS cell `unavailable (lookup failed
on <date>)`, and a later run whose lookup asks for the id fills the cell
in. The line "open cve issues with an EPSS or KEV cell filled in: N of M
read (F18, F19)" is the fill-in step's count: M open issues read, N of
them edited that day. The summary step prints it in the list under
"Daily rescan", after "new CVE issues filed" (the fill-in step used to
write it itself, which put it above that heading). On a day the fill-in
step did not run or failed, the line reads "open cve issues with an EPSS
or KEV cell filled in: the fill-in step did not run or did not finish
(F18, F19)". What the cells say and what the step edits:
[rescan CVE issues](#rescan-cve-issues).

The summary's line "new CVE issues filed: N of M built" counts two things
(task 26.6, Req 6.76): M issues the step "build issue set (tested reporter)"
built, N of them the filing step opened. Example: `2 of 3 built` means one was
not opened, and the step "file new-CVE issues (Req 6.3)" is red and names it.
`0 of 0 built` is a day with nothing new, or a day on which no issue set was
built (that step, or the dedup before it, is then red). `0 of 3 built` is also
what a filing step shows that stopped before its script printed the counts.

The compat review-by dates have a line of their own in the daily
rescan's summary, right under the line "authenticity signals" (Req 4.9,
4.10, finding F58). The authenticity step runs `check-authenticity.sh`,
which ends by printing one closing line, `check-authenticity: N signal(s)
verified, N mismatch(es), N not measured, N lapsed compat review-by date(s),
N inactive definition(s) not re-verified`; the step keeps that output in
`rescan-out/authenticity.txt` and reads the lapsed count only when the
closing line is there. The summary line reads one of three ways:

- `- compat review-by dates: 1 lapsed (Req 4.9)`: every chart was read and
  one compat decision's `review_by` has passed; the step log names it on a
  `::warning::` line. `0 lapsed` means every date was read and none has
  passed.
- `- compat review-by dates: not evaluated for 1 chart(s) whose chart.yaml
  does not parse (Req 4.10)`: a `chart/<name>/chart.yaml` could not be read
  as YAML. The step log names the chart, the chart counts in the "not
  measured" of the line above, and the step fails. That day the line gives
  no lapsed count for the other charts; their `::warning::` lines in the step
  log still name each one that has lapsed.
- `- compat review-by dates: not evaluated, check-authenticity.sh did not
  finish (the authenticity step names why; Req 4.10)`: the script stopped
  before its closing line, so no compat date was read. The known cause is a
  refused read of the active set (`catalogue-policy.yaml` missing, or its
  `active_set` malformed); the script then checks no signal either, and the
  line above reads 0 verified, 0 mismatched, 0 not measured.

A chart without a `compat:` block holds no decision and is not counted.
Before batch 2's pull request A the last two cases printed "0 lapsed compat
review-by date(s)", and a chart.yaml that did not parse was skipped without
a word. `lint-rescan-reads.sh` (rule R10) keeps the summary from falling
back to 0. What each line means and what to do:
[troubleshooting](#troubleshooting).

### Branch protection

Matrix legs are named dynamically (`build grafana`, `e2e valkey`), so no leg
can be a required check — a PR not touching that image would wait forever.
Each matrix workflow therefore ends in a static **fan-in job** (`build gate`,
`e2e gate`) that fails if any leg failed and passes when legs were skipped
("nothing affected" is a pass) — but only if the detection job itself
succeeded, because a failed detection that skips everything gated nothing.
`validate` has one too, `one image gate`, over the two copies of the tree that
hold one image. Require the fan-in jobs plus `validate`'s three other jobs, `chart`'s gate and the
`PR body` job of `pr-body.yml` in branch protection.

The ruleset that does so is committed as `.github/rulesets/main_sec.json`,
GitHub's export format, importable as is (Req 9.8). Its `code_scanning` rule
asks for CodeQL's results, and importing the file does not switch CodeQL on:
enable its default setup at `<web>/settings/security_analysis`. Without it
GitHub blocks every pull request with "Code scanning is waiting for results
from CodeQL", and only an administrator's bypass merges (seen on #644,
2026-12-30). A pull request opened before that needs one new commit to be
scanned; reopening it starts no scan. What the ruleset must keep
requiring is declared under `governance:` in `catalogue-policy.yaml` (the
eight check names, the seven rule types); validate's step "ruleset export
keeps the declared gates (Req 9.8)" (`scripts/lint-governance-policy.sh`,
finding F32) fails when the export lacks one of them, the strict up-to-date
setting or `dismiss_stale_reviews_on_push` (an approval ends with the diff it
was given for, Req 3.19), when it is not switched on for the default branch (`enforcement`
`active`, `target` `branch`, `~DEFAULT_BRANCH` included), or when a declared
check is no job name in a workflow. How to change
the ruleset: `.github/rulesets/README.md` (register row M28). The daily rescan
compares it against the live rulesets API through anonymous reads
(`scripts/check-governance.sh`, Req 9.9): by name, over name, target,
enforcement, conditions and rules, in both directions, with bypass actors
outside the set because anonymous reads withhold them (the export carries
them; `SECURITY.md` states the posture). The same step asserts that private
vulnerability reporting is on (Req 9.3); either failing fails the run by
name. Anonymous reads share GitHub's allowance of 60 an hour per network
address, and a runner's address is shared with other customers, so a read
can be answered "rate limit exceeded" through no fault of this repository.
The script then waits for the reset the answer names (at most
`DHC_GOVERNANCE_MAX_WAIT` seconds, 3900 by default, twice per read), says so
in one warning line per wait, and reads again, still anonymously; only a
read that stays limited fails the run, naming the rate limit. The rescan
can therefore take up to about an hour longer on such a day. The
alternative, repeating the read with the workflow's token, was not built:
it needs criterion 9.9 amended, and the script's header says what else.
`CODEOWNERS` names the maintainer per lane (Req 9.10), and
`require_code_owner_review` in the export is the second-maintainer switch.

A change to `dismiss_stale_reviews_on_push` reaches GitHub only when the owner
applies it: merge the file, then apply it to the live ruleset between two
rescans (the daily check runs at 06:17 UTC and fails while the two differ).
With the administrator's token, `<id>` from `gh api repos/<owner>/<repo>/rulesets`:
`gh api --method PUT repos/<owner>/<repo>/rulesets/<id> --input .github/rulesets/main_sec.json`.

## Part III: Operating the catalogue

### Crons and cadence

| Cron                      | Schedule                 | Produces                                          | Watch it at |
|---------------------------|--------------------------|---------------------------------------------------|-------------|
| Renovate (`renovate.yml`) | every 4h (`catalogue-policy.yaml`; Req 3.1: at most 6h) | Bump PRs; the Dependency Dashboard issue          | Actions tab · issue #5 |
| Rebuild (`build.yml`)     | daily 04:47 UTC (Req 2.14)| Fresh digests for every definition not proven equal to its published package set (a changed set, nothing published yet, an attestation that cannot be read, another platform set), or for every definition when the catalogue's switch `release.publish_policy` is `always`; under the default `on-change`, a discard line for each equal one; a comparator that cannot run fails the run by name and publishes nothing ([the nightly](#the-release-path-merge-to-main-the-nightly-or-a-dispatch)) | Actions tab · the run summary per image |
| Rescan (`rescan.yml`)     | daily 06:17 UTC (Req 2.22, which absorbed the retired Req 6.2)| Enumeration of every catalogue tag; the visibility invariant, the tags left in removed repositories and the admission proof (Req 2.21, 2.32, 2.24); every platform manifest scanned by digest, a failed scan or a failed VEX compile of its digest failing the run by the manifest's name in the job's last step; a scan report attested again when its findings changed or the attested one is 7 days old, and the OpenVEX document re-attested on change, replacing (Req 6.42, 6.43); the cve issue lifecycle over the supported set, closing on evidence with graded labels and reopening on recurrence, applied after their evidence is committed (Req 6.52 to 6.57, 6.72); the clocks as status data committed to the status branch and summed up in the month's catalogue status issue, a new one on a month's first status (Req 6.46, 6.47, 6.66, 6.67), and the catalogue page to GitHub Pages (Req 6.61, 6.62); expiry warnings; VEX compile report | Actions tab · `cve`-labeled issues · the month's "Catalogue status YYYY-MM" issue · the catalogue page |

Both are dispatchable on demand (Renovate with dry-run and debug knobs). The
rescan's dispatch carries one more knob, `drill`, `none` by default:
`kev-outage` substitutes an address under `.invalid` for the KEV feed on that
run alone, so the run fails closed by name (Req 6.60), and `kev-synthetic`
substitutes this repository's feed of one entry, the drill definition's HIGH,
for task 16.3. Every option but `none` has its substitute address under
`triage.drills` in `catalogue-policy.yaml` and every entry there is an option
other than `none`; `lint-workflow-policy.sh` refuses either without the other,
and an entry named `none` (finding F86, Req 7.7). A drill run
attests scan reports as any dispatch does.
With `kev-outage` the fetch fails and the run publishes no issue set, status
or page and applies no close or reopen (Req 6.72); with `kev-synthetic` the feed is read, the issue set, the status
and the page publish with the KEV column from that feed, and the run is red
only when an exception breaches the 14-day KEV tier, by name. The next
scheduled run reads the declared feed and publishes (register row M26,
tasks 16.8 and 16.3). A
healthy quiet day is: Renovate runs green and opens nothing; rescan runs
green, files nothing, and its compile report shows every statement applied.

### A release stopped at the provenance steps

Unless `release.provenance` is `off`, a release runs four steps between
"sign and attest" and the tags (`build.yml`; Req 2.9, 2.27, 2.28):

1. **Name the subjects**: `unpack-provenance.sh subjects` writes one line per
   digest, the index and every platform manifest.
2. **Attest**: `actions/attest-build-provenance` has GitHub's provenance
   service sign one statement naming all of them. It is kept in GitHub's
   attestation store, not in the registry.
3. **Store**: `unpack-provenance.sh store` adds that signed statement as one
   more layer of the attestation manifest cosign wrote beside each digest.
4. **Verify**: `check-provenance.sh verify` asks each digest, the way a
   consumer would, whether its provenance is one the policy would admit.

**What a stop looks like.** A failure in any of the four ends the job before
the tags:

- the run is red, and the failing step's `::error::` line names the digest
  and the cause;
- the new digest is in the registry, signed, with its SBOMs, its scan report
  and its OpenVEX document, and no tag points at it;
- every tag still resolves to the previous digest, so consumers pull what
  they pulled yesterday;
- nothing needs undoing. The next scheduled rebuild tries again by itself
  unless the new package set is proven equal to the tagged digest's (it compares
  against the digest the tag points at, which is still the old one); a
  dispatch of `build` for the image releases at once, whatever the
  comparison would say.

**The mode does not soften this.** `report` withholds such a release exactly
like `required` does (Req 2.9): the two differ in what the verification
policy and the rescan ask afterwards, not in what a release must carry. Only
`off` releases without provenance.

**Reading the error line.**

| Step that failed | The line says | Usual cause |
|------------------|---------------|-------------|
| Attest | the action's own error | GitHub's attestation service or Sigstore is down; or the repository has no artifact attestations (a private repository on a plan without them) |
| Store | `unpack-provenance: <image>@<digest>: ...` | see the table below |
| Verify, exit 1 | `check-provenance: ...: cosign failed on each of 3 attempts`, or `... is not one the catalogue's verification policy would admit: <field> is <found>, expected <expected>` | Sigstore or the registry unreachable; or a statement whose builder identity, build type, source repository, workflow path or ref is not the build workflow's on main |
| Verify, exit 2 | `check-provenance: ...` naming a tool, the policy file, a key of it or a variable | the check could not be made at all: nothing was judged, and the line names what could not serve |

The verify step asks every digest before it ends, the index and each
platform manifest, so one run names all that fail.

What the store step's line says after the digest, and what it means:

| The line says | Meaning |
|---------------|---------|
| `the bundles file cannot be read` | the file the action left is not JSON, or one of its entries is no bundle with a statement; nothing was pulled |
| `no statement in the bundles file names the digest`, or `is of predicate type ...` | the action signed for other digests, or the file holds no SLSA provenance for this one |
| `carries 0 log entries` | the action signed with GitHub's own Sigstore instance, which it picks when the event does not say the repository is public |
| `no signing certificate`, `no integrated time`, `no log index`, `no log id` | the bundle lacks a part the layer needs; a new version of the action, most likely |
| `no attestation manifest could be pulled`, `no attestation manifest is at ... any more` | the registry says there is no attestation manifest beside the digest (`MANIFEST_UNKNOWN`): "sign and attest" did not write one. Not tried again |
| `the pull of ... failed 3 times`, `the push to ... failed 3 times`, `the question for the manifest at ... failed 3 times` | the registry did not serve; crane's own lines stand above |
| `has changed at each of 3 questions in a row` | another writer (the rescan, a second release run) kept rewriting the attestation manifest; run again when it is done |

A `::warning::` line saying that the attestation manifest has changed since
it was read is no failure: right before each push the store step asks the
registry whether the manifest is still the one it read, and prepares its
layer again on the new one when it is not, so that the other writer's
attestation is kept. The registry has no write that is conditional on what
is there, so a writer in the instant between that question and the push is
not seen; the rescan checks its own layers daily and attests again what is
missing, and a provenance layer
lost that way is restored as described below.

**When the cause passes** (an outage, a registry blip): do nothing, or
dispatch `build` for the image.

**When the cause lasts**: set `release.provenance: off` in
`catalogue-policy.yaml` through a pull request. The next release skips the
four steps and is unchanged in everything else: signature, SBOMs, scan
report, OpenVEX, tags (Req 2.30). Set it back the same way once the cause is
gone. A refusal is never loosened to get a release through.

**A tagged digest that lost its provenance layer.** The statement is still in
GitHub's attestation store, and `store` reads the store's answer like the
action's file. With crane logged in to the registry with write access to the
package:

```bash
gh api "repos/mm-weber/dhc-pipeline/attestations/sha256:<hex>" > answer.json
scripts/unpack-provenance.sh store answer.json ghcr.io/mm-weber/dhc/<name> sha256:<hex>
scripts/check-provenance.sh verify . "ghcr.io/mm-weber/dhc/<name>@sha256:<hex>"
```

Once per digest that lost it: the index and each platform manifest
(register row M31).

**A bump of `actions/attest-build-provenance` is merged by hand and
watched** (register row M30). Renovate offers it after three days and never merges it itself.
A green pull request says nothing about the new version: the suites read a
bundle recorded with v4.2.2, and the four steps run on main only. So:

1. Read the action's release notes for four things: the bundle's media type,
   the number of log entries, the signed entry timestamp, and the log it
   writes to. `unpack-provenance.sh` refuses, by name, a bundle with more or
   fewer than one log entry, a log entry without a signed entry timestamp
   or of another kind than `dsse`, and an envelope that does not hash to
   what the log entry records. It does not look at the bundle's media type
   or at which log the entry is from: a change there shows one step later,
   when `check-provenance.sh verify` has cosign check the stored layer
   against the public log, and stops the release there.
2. Merge.
3. Read the four steps of the next release.

A release stopped by the new version is answered by reverting the bump,
never by loosening a refusal.

### Handling Renovate PRs

Every human step in this part is a row of the manual-controls register in
[`CONVENTIONS.md`](CONVENTIONS.md#manual-controls-req-914) (Req 9.14),
cited by id where it applies; a step you find yourself taking that has no
row is either automation missing or a row missing, and both are findings.

Tracking is custom regex managers for the pins they read, plus three built-in
managers, each for its one surface: `github-actions` (the SHA-pinned Actions and the versioned runners in `runs-on`)
and `gomod` (the two Go modules, `test/` and `triage/rescan/`, their
`toolchain` lines included), review D4, and `npm`
(`test/renovate/package.json` alone), review F29. Every other built-in
manager is off, so nothing opens a surprise PR for an unrelated ecosystem. A
third-party release younger than three days is
not offered at all yet (Req 3.7): it waits on the Dependency Dashboard as
pending, and a release Renovate cannot date waits too; the `go` directive of
a Go module waits as well (`go 1.26.0` in `test/go.mod` offered as 1.26.1
waits three days; review F13). What flows without the wait, each for its
reason (Req 3.7 as amended 2026-12-03): the catalogue's own published digests
and the build layer, the same day; the e2e probe image and versioned runners
(`runs-on: ubuntu-24.04`), which publish no release timestamp and would
otherwise never be offered, reviewed at merge; and the `[SECURITY]` fix of a
vulnerability alert (Req 3.14). Age is one half of
the defence; the declared signal is the other: a refresh verifies the
definition's `# authenticity:` class before it writes a field and refuses by
name otherwise (Req 3.8), a repackage checksum change is re-verified at PR
time (Req 3.9), and the daily rescan re-verifies every active definition and files a
`supply-chain` issue on a mismatch (Req 3.10). Each PR shape comes with
different automation and a different reviewer job:

| PR shape | What automation did | Automerge | Your job |
|----------|---------------------|-----------|----------|
| **From-source bump** (cert-manager ×3 grouped, hardened-app, valkey+compat grouped) | `refresh-definition.sh` recomputed checksum, `COMMIT_SHA`, VERSION/SEMVER vars, all three tags, ldflags stamps: from the one ref Renovate moved (Req 3.2) | patch, on green CI (Req 3.5); majors staged behind Dependency Dashboard approval (Req 3.4) | For minors/majors: review the diff coherence, let the gates argue the rest (register M9) |
| **grafana repackage bump** | `refresh-grafana.sh` resolved the opaque build id from three sources (versions API, apt index, GitHub assets; all answering sources must agree), confirmed both arch tarballs are actually served, re-pinned both per-arch SHA-256s from the `dl.grafana.com` sidecars (ADR 0002) | **Never**: it swaps a binary we did not build | Review version sanity + chart implications; the product lint no longer stops a version bump with VEX claims, only the scan gate does, when a finding is open (register M8): [carrying a statement over a bump](#carrying-a-statement-over-a-version-bump) |
| **Build-layer bump** (`syntax=` frontend, `dhi.io/golang` builder) | Tag + digest moved in every definition; source checksums untouched by design | No | Review; expect scan-gate deltas — a newer Go toolchain moves stdlib CVEs in every compiled image (register M2) |
| **Chart pin bump** | Tag and/or digest moved in chart values (same-tag rebuilds reach charts too); triggers the e2e *upgrade* path (Req 5.6) | Digest-only moves: yes, on green required checks (Req 3.12); tag moves: no | Review the upgrade e2e result (register M20) |
| **Chart version bump** (cert-manager, grafana, valkey) | `upstream.version` and `upstream.sha256` in `chart/<name>/chart.yaml` moved together by the helm-datasource manager against the chart repository (the sha256 is the index's digest for that version); the chart gate and the e2e check the pulled archive against it; triggers the e2e *upgrade* path | **Never** (Req 3.11): a chart release can change what its values mean | Read the chart's changelog against the overlay's keys, then the upgrade e2e result (register M7) |
| **Tool pin bump** (trivy/grype/kind/kyverno/helm/ct) | Bumped the `_VERSION` in the install script — **and left the recorded sha256 stale on purpose** | No | Complete the pin by hand — below (register M1) |

**Operator action, completing a tool-pin bump (register M1).** A scanner/tool bump PR
fails `validate` with, e.g., *"trivy: no sha256 pinned for
trivy_0.74.0_Linux-64bit.tar.gz"*. That failure is the design: the hash
refresh is deliberately human (Req 7.5), because a checksum that updates
itself verifies nothing (CVE-2026-33634 re-published bytes under
already-adopted versions). To complete it:

1. Record the new checksum as [Recording a tool's checksum](#recording-a-tools-checksum)
   says.
2. Push to the PR branch and let the unit tests re-verify the install shape.

#### Recording a tool's checksum

A person records the value, no program.

1. Run the command with the tool and the new version:
   `scripts/check-pin.sh <tool> <version>`.
2. Read the answer. There are three:
   - **Agrees and signed** (exit 0, a `signature holds:` line that names the
     signer): the file is what the publisher's checksum states, and the
     signature holds for that signer.
   - **Agrees and not signed** (exit 0, `the publisher signs nothing`): the
     download is whole. Nothing shows who published it.
   - **Not checked or refused** (exit 2 or 1, no line to record): see below.
3. Copy the last line into the install script
   (`scripts/install-scanners.sh` or `scripts/install-tool.sh`) on Renovate's
   branch.

A real run, `scripts/check-pin.sh kind 0.33.0`:

```text
https://github.com/kubernetes-sigs/kind/releases/download/v0.33.0/kind-linux-amd64
sha256 aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d
published aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d at https://github.com/kubernetes-sigs/kind/releases/download/v0.33.0/kind-linux-amd64.sha256sum
the statement comes from the same origin as the file, and the publisher signs nothing: it shows a whole download, not who published it
KIND_SHA256="aee6151561422756b764a4ae28e7f44cda5af5a9eead3cc9985112b1de8d8e0d"
```

**A refusal** (exit 1) means the file and the publisher's checksum differ, or
the signature does not hold. Do not record anything. Look at the release.
**Not checked** (exit 2) means something could not be read or checked. It says
nothing about the file either way: remove the cause and run it again.

**What the command needs on `PATH`**: `curl`, `cosign` for the tools signed
with Sigstore, and `gpg` for helm.

**Sigstore's service**: `cosign` gets Sigstore's keys from that service. On a
machine that does not reach it, `--trusted-root <file>` hands `cosign` those
keys as a file (for ct, syft, crane, vexctl, trivy and grype). `cosign` cannot
use the file for kyverno and for cosign itself, so those two can be checked only
on a machine that reaches the service.

**The limit**: a checksum from the same release does not prove the release is
honest. Only a signature says more.

A new pinned tool also needs a row in the publishers table of
`check-pin.sh`; its test suite fails without it.

Grafana corner case (register M11): when no public index carries a new release's build id
yet (it has happened for several 13.x releases), the refresh *refuses by
name* rather than guessing. Wait, or feed the id via
`REFRESH_GRAFANA_BUILD_ID` once you've confirmed it — the pin is still the
sidecar checksum, so a wrong id can only produce a refusal or a verified
artifact.

#### Bumping a chart pin by hand

Renovate moves a chart pin's version and sha256 together. When you move one
by hand (a Renovate branch that failed, a pin Renovate does not offer yet),
the same rule holds: `upstream.version` and `upstream.sha256` change in the
same commit, never one without the other (finding F15).

1. **Choose one exact version**: `X.Y.Z`, one leading `v` only where the
   chart repository writes it (cert-manager's `v1.21.3`). A range
   (`>=0.0.0`, `~1.21`) or build metadata fails validate.
2. **Read the digest from the repository's index.** It is the sha256 the
   chart repository publishes for that version:

   ```sh
   c=valkey
   n=$(yq -r '.upstream.name' chart/$c/chart.yaml)
   r=$(yq -r '.upstream.repository' chart/$c/chart.yaml)
   v=0.12.1
   curl -fsSL "$r/index.yaml" | yq -r ".entries.\"$n\"[] | select(.version == \"$v\") | .digest"
   ```

3. **Cross-check it against the archive** itself; both must print the same
   64 hex characters:

   ```sh
   d=$(mktemp -d)
   helm pull "$n" --repo "$r" --version "$v" --destination "$d"
   sha256sum "$d"/*.tgz   # the single .tgz helm pull wrote
   ```

   EXAMPLE: valkey 0.12.1 gives
   `4ffe1a53f2902ddefd3774c1aab5bd60bfdc4b74cc670614899967972b153f7d` both
   ways (measured 2026-12-02), the value in `chart/valkey/chart.yaml`.
   If the two differ, stop: the index and the archive it serves disagree,
   which is the republished-chart case the check exists for, and the
   decision is the owner's, not a copy of either value.
4. **Write both into `chart/<name>/chart.yaml`** and run
   `scripts/render-chart.sh chart/<name>` locally: it repeats the check and
   renders the checked file. The pull request then runs the chart gate and
   the e2e upgrade path (Req 5.6) like a Renovate bump.

### Rescan CVE issues

The daily rescan files **one issue per new finding** (Req 6.3; the id is a
CVE or, where the scanner knows the finding only as an advisory, a GHSA id),
labeled `cve` / `security` / `severity:*`, carrying: a table with the
severity, the **EPSS** cell, the **CISA KEV** cell and the affected images,
each repository named once;
the package(s) with installed → fixed versions; and an embedded triage
checklist. A hidden marker (`<!-- rescan-cve: <ID> -->`) makes the dedup
exact: the next run skips any ID with an issue, open or closed (F76, Req
6.65). Example: CVE-2026-100349 on kin-openapi in grafana, its issue
closed, reported again on a day its reopen is held for missing evidence, is
not filed a second time; the next day its evidence counts, the lifecycle
reopens the closed issue (Req 6.57). The dedup reads every page of
GitHub's plain list of the cve issues (`open-cve-issues.sh filed`), so no
limit cuts it. When that
read still fails after its retries, no issue is filed that day and the run
is red by name. CRITICALs get a Grype corroboration in the run
log before filing.

**What the two cells say** (cluster 3.6). The EPSS cell reads one of four
ways:

- `0.0085 (51.2 pct)`: the score and its percentile, as FIRST.org gave
  them on the day the cell was written.
- `n/a`: the lookup answered and holds no score for this CVE.
- `n/a (no CVE id; EPSS scores CVEs only)`: the id is a GHSA advisory.
  EPSS scores CVEs only, so the id is never sent to the lookup.
- `unavailable (lookup failed on <date>)`: the lookup failed on that day
  after its retries. The issue is filed all the same and the run warns; a
  failed lookup is not "no score".

The CISA KEV cell reads `no`, or `yes (listed <date>)` with the day CISA
added the id to its catalogue (the entry's `dateAdded`; plain `yes` where an
entry carries no date). The cell is only ever written from a catalogue that
passed the shape rule: a KEV file the reporter cannot use ends the run's
issue set instead of filing "no".

**The affected images** (tasks 26.6 and 30.3; Req 6.75). The row "Affected
images" names each affected repository once for each release the finding is on,
sorted, without digest, however many platform manifests report it. The release
is the full release tag, never a floating one. Example: a finding in grafana
13.1.11 on both platforms and in valkey 9.2.2 with its compat variant reads
`ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23,
ghcr.io/mm-weber/dhc/valkey:9.2.2-alpine3.23,
ghcr.io/mm-weber/dhc/valkey:9.2.2-alpine3.23-compat`. A repository without a
tag means that the affected image carries floating tags alone. The title names
the images without releases.

- **The releases come from the day's enumeration**, the list of every published
  tag. If it is missing or cannot be read, or a scanned image is not on it, the
  step fails by name and files no issue that day; the next rescan files them.
- **The whole body is held to 60,000 bytes** (GitHub documents 65,536
  characters). Entries that do not fit are left out from the end of the sorted
  list, and a second row, written only then, counts them. Example: one finding
  in 1,000 images, each repository name 43 characters and each tag 18, names
  927 and adds `| Images left out | 73 of 1000 |`.
- **The lifecycle reads both rows back**, so leave them as written. An issue
  whose list was cut closes on absence as `resolved:absent`, never as fixed or
  removed: the images left out are not named, so their SBOMs are not read. The
  first evidence line says so, with the count. A close on coverage is graded as
  for any issue.
- **The digests are not in the issue.** Each platform manifest's attested scan
  report lists its findings, and for an open finding the
  [status data](#status-data) lists the supported digests it is on (a finding's
  `digests` in `definitions/<name>.json` or `unowned/<name>.json`).
- **An issue filed before** keeps its row of bare names, tags or digests and is
  read and graded as before.

**The filing** (Req 6.76). The step "file new-CVE issues (Req 6.3)" runs
`scripts/file-cve-issues.sh`: it creates the labels, then opens each issue with
its body handed to `gh` as a file. An issue that is not opened is named by its
finding's id in an `::error::` line, the others are still opened and the step is
red. That finding has no marker on GitHub, so a later rescan that still reports
it files it.

**The fill-in step.** Both cells are written when the issue is filed and
both can go stale, so the step "fill in the EPSS and KEV cells of open cve
issues (F18, F19; Req 6.3)" runs every day, after the dedup and before the
reporter. It reads the body of every open issue labelled `cve` that carries
the marker (`open-cve-issues.sh bodies`), has the reporter name the issues
whose cells changed (`cmd/rescan-report --refresh`, with the day's scores
as `--epss` and the ids the lookup asked for, `cves.txt`, as `--asked`),
and edits exactly those in place with `gh issue edit`.

- **It edits the KEV cell of every open cve issue** to what the day's
  catalogue says. A CVE that CISA listed after the issue was filed then
  reads `yes (listed <date>)`; an issue filed before the date was shown
  gains it on the first run.
- **It edits an EPSS cell only when the cell starts with `unavailable`,
  the day's lookup answered and the lookup asked for this id**: to the
  score, or to `n/a` when that day's answer holds no score for the id. The
  lookup asks for the CVE ids in that day's supported reports, and the step
  hands the reporter that same list.
- **Why the asked list.** An open issue's finding can be absent from the
  day's supported reports (the scan of its platform manifest failed, or the
  finding is gone and the issue waits to be closed on evidence). Its id was
  then not asked, so the answer says nothing about it. Without the list its
  cell would turn into `n/a`, which reads "FIRST.org has no score", for
  good. With the list the cell stays `unavailable (lookup failed on
  <date>)` until a run asks for the id again.
- **It leaves alone** an EPSS cell that holds a score or `n/a` (a score is
  the one of the day it was written, never refreshed), every other byte of
  the body, closed issues, and an issue without the marker. An issue filed
  today is first looked at tomorrow. On a day the EPSS lookup failed, every
  EPSS cell stays as it is and only the KEV cells are refreshed.
- **When it fails** (the read of the open issues after its retries, the
  reporter, or an edit), the step is red by name and edits no further
  issue. The reporter does not wait for it, so the day's new issues are
  still filed.

An issue is a triage decision waiting to happen. Work it exactly like a red
gate (next section); you never close it by hand. The next rescan closes it
on evidence (task 10.6; Req 6.52 to 6.57), and only on evidence it has
attested: the closes and reopens are decided after the day's
reports are attested, or the attested ones kept because they have the day's
findings (review D2; Req 6.42 as amended 2026-12-21), and applied after their
evidence is committed (Req 6.72, below). When the finding is absent from
every supported digest's attested report, the issue closes with the label
the attested SBOMs justify: `resolved:fixed` when the scanner, asked
again, still reports the finding on the recorded version and on no version
the issue's images hold ([below](#what-resolvedfixed-rests-on)), `resolved:removed` when the package left every
SBOM, `resolved:absent` otherwise, naming the scanner and database versions
so a database regression reads as one. When the finding is still listed but
covered wherever it is listed, the issue closes as `resolved:accepted` (an
exception), `resolved:not_affected` or `resolved:fixed` (a statement),
naming the covering artifact; the weakest grade wins. A closed issue reopens,
history intact, when its finding is reported again on a supported digest,
and nothing is filed twice. Every comment says how much was examined and what
was found, never a judgement (Req 6.54); a supported digest with a platform
manifest unscanned today, or scanned without its VEX, blocks every close.
Such a digest is skipped whole by the re-attestation, so none of its
reports is attested that day either: a finding reported only there reopens
nothing, the reopen held by name, unless the report attested earlier to
that manifest reports it too and agrees with the day's scan (task 26.3,
FR-4b, the owner's word of 2026-12-18; until then a partial scan's
unattested report reopened). There is no "keep closed" switch: an issue closed by hand while its finding
is still reported on a supported digest reopens on the next run, because
the only way to retire a reported finding is a triage artifact (a
statement, an exception, or a fix). The five labels are declared in
`catalogue-policy.yaml` (`triage.resolved_labels`). EPSS and KEV order the
queue; they never justify a status.

**What the comment shows, and where the rest is** (task 26.4, since 2026-12-23;
Req 6.72). The comment on a close or reopen stays short however many images the
catalogue has. It shows:

- the reason, how many supported digests were examined, and the scanner and
  database versions;
- at most `triage.comment_evidence_lines` evidence lines (10 here), each at most
  400 characters, and how many lines were left out;
- on a close, the label;
- a link to the evidence file, `evidence/<issue number>.json` on the
  [status branch](#status-data), at the commit that holds it, and the file's
  SHA-256.

The file holds the whole evidence: every digest examined with its tags and
platform manifests, the covering artifacts, the SBOM findings, the reports that
name the finding again. It also holds the images the issue named when filed
(`filed_against`). For an issue whose images row was cut, two more keys say how
many that list left out and of how many, `filed_against_left_out` and
`filed_against_total` (Req 6.75), on a close and on a reopen; every other file
has neither key. To read it and check it against the comment, take the
commit from the link and the number of the issue, here 460:

```bash
git fetch origin status-data
git show <commit>:evidence/460.json | sha256sum
git show <commit>:evidence/460.json | jq .
```

The second command prints the SHA-256 the comment names.

The comment is posted last. The job "commit the status data" commits the files,
then the job "apply the issue closes and reopens" (`scripts/lifecycle-apply.sh`)
closes or reopens each issue with its comment and sets its labels. When one `gh`
call fails, that issue is named, the others are still applied and the job is
red. Without a commit nothing is applied, each decision is named, and the next
run decides again. Until 2026-12-23 the comment held all its evidence and was
posted before the status data was committed.

<a id="what-resolvedfixed-rests-on"></a>
**What `resolved:fixed` rests on** (task 26.7; Req 6.78). The pipeline compares
no version numbers. It asks the scanner:

1. For each platform manifest of the issue's images it writes a small document
   that lists every version of the recorded package the image holds, and beside
   it the **control**: the version the issue recorded when it was filed.
2. The scanner reads the document with the day's database, at every severity.
3. The package is fixed only when the scanner still reports the finding on the
   control and on none of the versions the images hold. The control is needed
   because a scanner is also silent on a finding its database has dropped.
4. Before that it has to answer 13 known questions as recorded
   (`triage/control-pairs.cdx.json`), so a scanner that answers nothing never
   passes for a repaired image.
5. The same is asked on every day the issue is open, and each version reported
   goes on a record, `seen-versions.json` on the status branch. A version on
   that record that an image still holds and the scanner no longer lists was not
   repaired (task 26.9; Req 6.79).

What a package line of the comment says, on the example of CVE-2026-97053,
`stdlib` recorded v1.27.4:

| The line | Meaning | Label |
|---|---|---|
| "the scanner still reports CVE-2026-97053 on it (HIGH, fixed in 1.26.12, 1.27.5) and on no version found now: go1.27.5 (sha256:…)" | repaired | `resolved:fixed` |
| "no fix shown: the scanner still reports CVE-2026-97053 on go1.26.11 (sha256:…; HIGH, …)" | that image still holds an affected version; the day's scan was silent for another reason, for example a severity lowered below the policy's | `resolved:absent` |
| "no fix shown: the scanner no longer reports CVE-2026-97053 on that version itself, …" | the database dropped the finding, so silence proves nothing | `resolved:absent` |
| "no fix shown: the scanner is not known to read go1.28rc1 (sha256:…)" | a version in a spelling not proven by a known question, or a package type other than Go, apk and npm | `resolved:absent` |
| "no fix shown: the scanner reported CVE-2026-97053 on a version found now and no longer lists it: go1.26.11 (sha256:…; reported until 2027-01-04)" | the database changed, not the version | `resolved:absent` |
| "no fix shown: the versions CVE-2026-97053 was reported on are on record since 2026-12-28 only and this issue was filed 2026-12-16, …" | the issue is older than its record, or was reopened; what was reported before is not known | `resolved:absent` |
| "no fix shown: the record of the versions CVE-2026-97053 was reported on is complete until 2027-01-04 only, …" | for more than two days the scanner was not asked about every image of the issue, for example because a scan report was not attested | `resolved:absent` |

One package without a fix shown is enough for `resolved:absent`. The last two
lines stay for that issue whatever is repaired later: a gap cannot be filled
afterwards. A single missed day is allowed.

What the label does **not** say:

- That every image was changed. The record names a version, never an image.
- Anything about a version reported only on the day the finding first appeared,
  or on one missed day, and listed no more after it.
- Anything about an image or a package the issue does not name.
- That the scanner was asked, when the issue closed on a statement
  (`resolved:fixed` with a covering artifact). Such a close reads neither the
  scanner's answers nor the record, also for the images without a statement.

**What is on record for an issue:**

```bash
git fetch origin status-data
git show origin/status-data:seen-versions.json | jq '.entries[] | select(.issue == 550)'
```

`versions` lists each version with the first and the latest time it was
reported, `since` the run the entry began with, `asked` the latest run that
asked about every image, and `complete` whether a close can read
`resolved:fixed` on it. The entry ends once the issue is closed; the evidence
file keeps what the close was graded on (`sbom.record`, `reported_until`).

**When the check itself fails**, the issue stays open: it is held, named in an
`::error::issue lifecycle: #<n> (<id>) held: the control check gave no answer
…` line, and decided on the next run. It is never graded on a missing answer,
because a closed issue's label is not graded again. A record that cannot be read
holds a close the same way, if the close would otherwise read `resolved:fixed`
([when it fails](#troubleshooting)).

**To ask again yourself**, take the document out of the evidence file and give it
to the scanner (`<commit>` and the number as above; `checks[0]` is the first
manifest):

```bash
git show <commit>:evidence/550.json | jq '.sbom.checks[0].document' > check.cdx.json
trivy sbom --skip-db-update --offline-scan --config "" --ignore-policy "" --ignorefile "" \
  --format json check.cdx.json |
  jq -r '.Results[]?.Vulnerabilities[]? | select(.VulnerabilityID == "CVE-2026-97053") | .PkgIdentifier.BOMRef'
```

It prints each version the finding is reported on. For a repaired image that is
the control alone, `pkg:golang/stdlib@v1.27.4`; nothing at all means your
database no longer lists the finding. The answer is that of your database (leave
out `--skip-db-update` to fetch today's); the pipeline keeps none of a past day,
and the file names the version and date of the one it used. Files with
`schema_version` 1 are from before this check and hold no document.

**A day a digest's scan reports are not attested** (task 26.3, since
2026-12-18). When the re-attestation of a supported digest fails at
`definition unreadable` or `scan report attestation`, the step "issue
lifecycle, the earlier attested reports (Req 6.58; FR-3)" reads the scan
report attested earlier to each of its platform manifests, through
`cosign verify-attestation --offline` only, and the decision counts that
report on a finding only where:

- it agrees with the day's scan on the finding: absent from both, reported
  on both, or suppressed on both with the same kind and source; and
- for a close, its vulnerability database was updated on or after the day
  the finding's issue was filed (an issue whose filing time is unknown gets
  no earlier report).

Where it does not count, that issue is held: kept open, or its reopen
waits, named in one `::error::issue lifecycle: #<n> (<id>) held: <reason>`
line, and decided again the next day. Every other close and reopen of the
day applies, and one that counted an earlier report names it in its
evidence file, and in its comment when that line is among those shown: the manifest, the time its signed record was made, the scanner and
database versions. A failure at the digest's OpenVEX document (`previous
document unreadable`, `previous documents merge`, `compile`,
`openvex attestation`) holds nothing, because its scan reports were attested
or kept before it, and neither does a failure of a digest that is not supported.
A digest the re-attestation skipped as not scanned completely is read the
same way, for its reopens only: its closes stay held by the partial scan
(the owner's answer of 2026-12-18: no earlier report stands in for a scan
that did not run). Until 2026-12-18 one failed digest held back every close,
reopen and relabel of the catalogue for the day. Example: on 2026-12-11 (run
48740732431, attempt 1) grafana's supported digest failed only at its
OpenVEX attestation, and the close of #460 waited 11 h 40 min for the third
attempt; under this rule it would have applied in the first. The
measurement and a drill on the catalogue's live data:
`data/per-digest-lifecycle-2026-12-18.md`.

Since 2026-12-21 (task 26.2) the report attested earlier can be up to about a
week old, where it was the day before's. Its findings are still compared with
the day's scan, so its age matters for a close only: an issue filed after the
report's database was updated stays held until the digest's re-attestation
succeeds again, by signing the report or by keeping it. Example: a report
signed on Monday, an issue filed on Wednesday, a failed re-attestation on
Friday: Friday's close of that issue is held, and decided on the next day the
re-attestation succeeds.

### Which definition a digest belongs to

The rescan reads which definition built a digest. It does not take it from
the repository's name (cluster 3.7, finding F25 of the requirements check,
the owner's decision of 2026-11-26).

**Why the name is not enough.** Two definitions can publish to one
repository: `image/valkey-compat` publishes to the valkey repository, so a
digest there was built by `image/valkey` or by `image/valkey-compat`. The
definition decides which accepted-risk file applies
(`triage/accepted-risk/<definition>.yaml`) and which reports an exception is
tiered against. Until 2026-12-01 the rescan cut the name off the repository,
so a valkey-compat digest was compiled, scanned and tiered as `valkey`. No
result was wrong on that day, because no exception file existed for either
of the two; the first one would have been applied to the wrong digests.

**Where it is read.** Every index the release path pushes carries the build
record BuildKit writes, one per platform (its SLSA provenance statement;
`build.yml` builds main with `provenance: mode=max`). The helper
`scripts/definition-of.sh <repository> <index digest>` reads it with crane,
in three steps:

1. The index (`crane manifest`). Beside each platform manifest it lists an
   attestation manifest: an entry whose annotation
   `vnd.docker.reference.type` is `attestation-manifest`, with
   `vnd.docker.reference.digest` naming the platform manifest it belongs to.
2. Each attestation manifest (`crane manifest`). Its layer with the
   annotation `in-toto.io/predicate-type` =
   `https://slsa.dev/provenance/v1` is the build record.
3. That layer (`crane blob`), an in-toto statement. The directory is its
   field
   `predicate.buildDefinition.externalParameters.request.root.request.args["vcs:localdir:dockerfile"]`,
   for example `image/valkey-compat`.

**What has to hold before the helper answers.**

- Every platform manifest the index lists has a build record: an attestation
  manifest that refers to it. The helper walks the platforms, not the
  records it happens to find, so a platform without a record never passes
  on its neighbour's. An attestation manifest that refers to a digest the
  index does not list as a platform manifest is refused too.
- The index, each attestation manifest and each statement have the expected
  shape, each attestation manifest has exactly one provenance layer, and
  every digest the registry names is `sha256:<64 hex>`. A digest of
  another form is never handed to crane.
- Every platform's build record names the same directory.
- The value is `image/<one name>` and nothing else. It is used as a name,
  never followed as a path.
- `image/<name>/image.yaml` exists and publishes to the repository that was
  asked.

The statement is not signed. Two things bind it: the rescan addresses the
index by its digest, and the index names the attestation manifest, which
names the layer, each by digest; and a statement naming a definition that
does not publish to that repository is refused. The index is checked whole
before any record is read. Each refusal is one line. A value from the
registry that the helper has not checked, or has refused, is shown in it as
JSON (a string in double quotes) and cut at 200 characters (followed by
`... (cut, <n> characters)`). A digest that has been checked to be
`sha256:<64 hex>` is shown bare, and so is a directory name that has passed
its check. crane's own error line is shown as crane wrote it, with carriage
returns removed and cut at 500 characters, with the same mark. So nothing
the registry sends can break the line or start a workflow command. This is
BuildKit's record, not the signed provenance of
[what a provenance statement has to say](#what-a-provenance-statement-has-to-say),
and no policy verifies it.

**Who asks.** The scan step asks once per digest, before it compiles that
digest's VEX, and hands the answer to `compile-vex.sh` and `scan-image.sh`.
`reattest.sh` asks the same helper before it attests anything for a digest
and compiles under the answer. Both must agree: the compiler keeps only the
exceptions of the definition it is handed, so a second caller using another
name would drop the accepted-risk statements from the re-attested document.
The tier check reads the answer from the day's compile reports
(`rescan-out/vex/*.report.json`, field `image`).

**When it cannot be read.** Nothing is compiled or scanned under a guessed
name.

- A registry read that fails, or answers with anything but one JSON
  document, is tried again first: four attempts, resting 10, 30 and 90
  seconds between them. One failure is not tried again: when crane's error
  line holds `MANIFEST_UNKNOWN`, or `BLOB_UNKNOWN` when a statement was asked
  for, the registry says it does not hold that reference, and it will not
  hold it on the next attempt either (both codes measured on ghcr on
  2026-12-01). The refusal then comes after the one call, so a missing
  index, attestation manifest or provenance statement no longer costs the
  130 seconds of rests per digest.
- In the scan step: one error line from the helper names the reason, one
  from the step names the digest. Each of the digest's platform manifests is
  recorded in `rescan-out/unscanned.tsv` and counted as failed, the step
  goes on with the next digest, and the job's last step fails the run naming
  each manifest. For the rest of the run the digest is treated like one
  whose scan failed: the re-attestation skips it (no report), it keeps
  its earlier attested reports and OpenVEX document, and a supported digest
  blocks every close.
- In `reattest.sh`, which asks only for a digest that has all its reports:
  the digest fails by name, nothing is attested for it, not even today's
  scan reports, and the record says `definition unreadable`. `reattest.sh`
  then exits 1, so the run is red; for a supported digest the lifecycle
  reads the scan report attested earlier to each of its platform
  manifests and holds by name only the closes and reopens where none
  counts ([rescan CVE issues](#rescan-cve-issues); until 2026-12-18 it
  withheld the day's closes and reopens); the status is still published,
  the digest drawn `not re-attested today (definition unreadable)` with
  its last published clocks
  ([the catalogue status issue](#the-catalogue-status-issue)).

A digest without a build record is refused every day, not once: a published
digest is never rebuilt. Measured on 2026-11-26 for the owner's decision,
all 25 tag-referenced digests of the six repositories carried the field,
superseded ones included. Measured again on 2026-12-01, all 30 carry it and
name a definition that publishes there, and all 30 have one build record per
platform, each with exactly one provenance layer (27 digests with two
platforms, 3 with one). Every line and what to do: [Troubleshooting](#troubleshooting).

**The files of a digest keep the repository's name.** Under `rescan-out/`
they are `vex/<name>__<12 hex>/`, `vex/<name>__<12 hex>.report.json`,
`trivy/<name>__<12 hex>__<platform>.json` and `reattest/<name>__<12 hex>/`,
where `<name>` is the repository's short name and the 12 hex digits are the
start of the index digest. A valkey-compat digest's files therefore start
with `valkey__`. The key only tells digests apart; the re-attestation, the
status and the lifecycle read the files back under it, which is why it did
not change. The definition is the field `image` of the compile report, and
the summary's VEX compilation table prints it, so the compat rows read
`valkey-compat`.

### A previous OpenVEX document that no longer verifies

The line *"::error::reattest: … could not be read through verification after
3 attempts"* on one day is usually an outage, and a re-dispatch clears it.
The same line for the same digest every day is a state that does not end by
itself: the registry shows an OpenVEX attestation on the digest, and no
identity the policy file admits for openvex signed it. The rescan once
replaced such a document on its next run; it no longer does, because
compiling without the previous document would stamp today as first seen for
every statement (Req 6.40).

**How it is reached.** The identities under `verification.roles` in
`catalogue-policy.yaml` changed (a repository rename or transfer, a workflow
file rename, a default-branch rename: each is part of the identity), or
Sigstore's trust material changed. A signing certificate running out does
not cause it: keyless verification checks the certificate against the time
the transparency log recorded.

**While it lasts**, every day:

- `reattest.sh` exits 1, so the run is red; the status issue, the check of
  the inactive definitions, the status upload and the catalogue page are
  still produced, the digest drawn
  `not re-attested today (previous document unreadable)` with its findings'
  last published clocks (F71, Req 6.63; until batch 2's pull request C none
  of the four was produced);
- the lifecycle holds nothing for it: its scan reports are attested or kept
  before the previous document is read, so the day's closes and reopens are
  decided and applied as on any day (since 2026-12-18, task 26.3; until
  then the lifecycle step withheld every close, reopen and relabel, for all
  images, and named the digest);
- that digest's scan reports are still attested or kept (that comes before the
  previous document is read), the other digests are attested and re-attested
  as on any day, and new cve issues are still filed.

**Two ways out, as the code stands.**

- **(a) Admit the previous identity.** Add a further role under
  `verification.roles` whose `identity` is the previous one and whose
  `attests` lists `openvex`. `reattest.sh` reads the previous document under
  every such role, so it verifies and is carried forward. The document stays
  signed by the previous identity until its statement set changes and the
  rescan replaces it, so the role stays that long. The price depends on where
  the role is named: the rendered admission policy takes its OpenVEX signers
  from `verification.required.attestations.openvex`, not from the roles. A
  role under `roles` alone leaves the rendered policy as it is, and that
  policy then still does not accept the document; a role named in that list
  too makes the rendered policy accept the previous identity for OpenVEX.
- **(b) Remove the attestation that cannot verify.** Delete, by hand, the
  package version that the tag `sha256-<digest>.att` sits on. This is a
  deletion on GitHub's side, the owner's act, and its limits are those of
  [what GHCR can and cannot do](#what-ghcr-can-and-cannot-do). It removes
  everything that tag holds for the digest, not the OpenVEX document alone:
  the SPDX SBOMs the release attested to the index and, where the release
  stored one, the provenance statement. The next rescan finds no attestation,
  compiles without a previous document (every statement's first seen becomes
  that day) and attests the OpenVEX document anew; it writes back nothing
  else. Read from the code, not measured on the registry: the rendered
  admission policy demands the SPDX SBOM from the releaser, and the daily
  admission proof applies it to every tag-referenced digest, so that digest
  would fail the proof every day until a new release of the definition
  replaces it.

Which of the two, if either, is the owner's decision.

### The catalogue status issue

One issue per UTC month, titled "Catalogue status YYYY-MM" (for instance
"Catalogue status 2026-12"), found by hidden markers in its body and
rewritten in place by every rescan of that month, the way Renovate maintains
its Dependency Dashboard (task 10.4; Req 6.46, 6.47, 6.66, 6.67). It is a
summary of the status data, the catalogue's stopwatch, which is kept in files
on a branch of its own ([where the status data is](#status-data)). A finding is
one CVE id on one package, whatever the package's version: the same id on
two packages is two rows with two clocks, because a VEX statement answers
for the packages it names. For every
finding within the aperture on a supported digest the data holds when the finding
was first seen (the attested statement's timestamp), when it was decided
(the exception's `decided_at` for `affected`, the statement's own timestamp
for `not_affected` and `fixed`), and when it was fixed (the first day it was
absent, reported and suppressed alike, from every supported digest of its
repository). An undecided finding has its age against the policy file's
ceiling for its severity, the KEV ceiling when CISA lists it. Beside each
clock stands the decision as attested (Req 6.47): the short form of the
statement the clock was read from ("transfer, accepted risk, expires
2026-11-02", "not affected: vulnerable code not in execute path", "fixed:
Grafana 13.1.5 pins tempo at ...", "undecided, awaiting a triage decision")
with the links it carries, the upstream issue and the tracking issue, and
links into the repository for the records its notes name (the LOG, the
exception file, a hand-written statement). Only the attested document is
read, so the decision says what the signed statement says; a digest whose
re-attestation failed today has its document not read at all, a digest
skipped for a failed scan has none that day, and the rows of both keep what
the last published status said (below). Superseded digests hold no clocks:
the support statement in `catalogue-policy.yaml` says so, and the issue's
opening paragraph quotes it verbatim from there, so the statement and the
status cannot disagree.

The issue holds the counts, the provenance line, the revocations, the first
undecided findings and two links: to the index of the status data and, where
the page is on, to the [catalogue page](#the-catalogue-page). It lists at most
`triage.status_issue_findings` undecided findings (20 here), those furthest
past their ceiling first, then the oldest of the others, and says how many
there are in all. The other lists stop at the same number and say how many
they leave out. It holds no JSON, and its size does not grow with the number
of definitions. The decided and the fixed findings are only counted there; the
status data holds every one.

<a id="status-data"></a>

**Where the status data is** (Req 6.47, 6.67). The rescan splits it into files:

| File | Holds |
|---|---|
| `index.json` | the run, the month, the ceilings, the catalogue-wide counts, the revocations, the support statement, the provenance coverage, and one entry per file below with that file's counts |
| `definitions/<name>.json` | one definition's supported digests and every finding on them, each with its clocks and its decision as attested |
| `unowned/<name>.json` | what no definition's file holds, one file per repository that has any, `<name>` being the repository's short name; for example the findings of a repository that left the catalogue |
| `evidence/<issue number>.json` | the whole evidence of one close or reopen the run decided (Req 6.72); the index does not name it, and a run that decided none has no such folder |
| `seen-versions.json` | for each open cve issue, every version the scanner reported its finding on ([what it is for](#what-resolvedfixed-rests-on), Req 6.79); the index does not name it either |

Two definitions can publish to one repository (valkey and valkey-compat). A
finding on the digests of both, or a fixed one, is in both files and counts once in the
catalogue-wide counts.

The files are the run's `catalogue-status` artifact. The job "commit the status
data" commits them, one commit per run, to the branch `triage.status_branch`
names, `status-data` here:
https://github.com/mm-weber/dhc-pipeline/blob/status-data/index.json. That job
pushes with a deploy key, the secret `STATUS_DATA_DEPLOY_KEY` of the environment
`status-data` ([operator setup](#operator-setup)), and no job of the workflow
has `contents: write` (Req 6.71). It runs
once the status was built, whatever else failed in the rescan. The branch
holds nothing but these files, and its history is the record of each day:
`git log origin/status-data` lists the runs, and
`git show <commit>:definitions/grafana.json` prints grafana's file as of one
of them. The tip holds the evidence files of the latest run only; older ones are
in the history, where each comment's link leads
([rescan CVE issues](#rescan-cve-issues)). `scripts/status-branch.sh` reads and writes the branch; it never
forces a push and refuses `main`.

The next rescan reads the index and every file it names back from the branch,
so a fix date survives the reports being replaced. A branch that cannot be
fetched, an index that does not parse, or a file the index names that is
missing or does not parse stops the status by name; the clocks never start
afresh because of it.

A run that finds no such branch reads the JSON block of the status issue once,
as every run did before the branch existed. It leaves the issues untouched,
because the issue then holds the only copy of the clocks, and its job "commit
the status data" makes the branch. The next run publishes the summary. With no JSON there
either, as in a new fork, the clocks start from the day's evidence.

The ruleset `status-data` (`.github/rulesets/status-data.json`) refuses deleting
the branch and force pushes to it, with no bypass, so its history cannot be
rewritten. The ruleset `status-data-writer` (`.github/rulesets/status-data-writer.json`)
refuses every new commit there but one pushed with a deploy key: a workflow job
with `contents: write` is refused, and so is the administrator. To repair the
branch by hand, set that ruleset to disabled, push the new commit, and set it to
active again before the next rescan. Two rulesets, because an exception covers
its whole ruleset. Neither checks content: wrong data the rescan itself computed
is committed, and a new commit repairs it. The daily rescan fails by name when
either live ruleset is missing or differs (Req 9.9).

The line "generated" in the issue's summary list, the page's lead and the
field `generated_at` of the status data carry one value: the time the status was
built, in UTC to the second (RFC 3339, for instance `2026-12-01T06:31:07Z`).
Until cluster 3.4 it was the day alone, which two runs of one day shared.
The day the clocks count from is a separate date and has not changed: it is
the day of the newest scan report, so an age or a fix date never depends on
the hour the status was built.

**A day one digest's re-attestation fails** (F71; Req 6.63). Until batch
2's pull request C one failed digest withheld the whole day's status, status
issue and page, for every definition. Now only that digest is held back. The
status tool reads the re-attestation's record, `rescan-out/reattest.jsonl`
(its flag `--reattest-record`), before any document, and a digest whose line
says `failed` has its document not read: the step that failed may have left
it cut off. Example: valkey@sha256:1a2b... fails with `compile`, and its
line in the record is
`{"repository":"ghcr.io/mm-weber/dhc/valkey","digest":"sha256:1a2b...","failed":"compile","retries":0}`.
That day:

- the status issue, the page and the `catalogue-status` artifact are still
  published, for every definition;
- a finding that only the failed digest carries keeps its row from the last
  published status as it was: status, first seen, decided and the attested
  decision. A HIGH first seen 2026-11-02 and decided 2026-11-05 still shows
  both dates. The row says that it is held: after its status it reads
  `held since 2026-12-05, not re-attested today`, the day its clocks were
  last computed and why not today ([held rows](#held-rows));
- a finding of valkey that no report carries that day is held and marked
  the same way. It does not turn `fixed`;
- one row is not kept: a finding last published `fixed` that the failed
  digest's scan report carries again. Kept, it would say `fixed` on a day
  the scan sees it. It is drawn `undecided, not re-attested today`, in the
  JSON `"attestation": "not re-attested today"`, with no decided date and no fix
  date, its first seen the earlier of the published one and the report's
  (Req 6.63 as amended 2026-12-06). CVE-2026-31005 (zlib), first seen
  2026-11-20 and fixed 2026-12-02, back in the failed digest's report on
  2026-12-06, reads `undecided`, first seen 2026-11-20, and valkey's card
  counts it among the undecided findings, not the fixed ones;
- a finding that a healthy digest of valkey carries too is computed from the
  healthy digests, as on any day;
- no finding in valkey turns `fixed` that day: an absence read beside a
  digest that was not re-attested would be a fix date invented;
- a finding new on the failed digest today, with no row to keep, is drawn
  from today's scan report: `undecided, not re-attested today`, first seen
  at the report's time, the decision `n/a`, and its row in the JSON carries
  `"attestation": "not re-attested today"`;
- on each further day the digest still fails, that row is the one kept from
  the day before, its mark with it, until a day its re-attestation
  succeeds. CVE-2026-31004, new on the failed digest on 2026-12-06, reads
  `undecided, held since 2026-12-06, not re-attested today` when the digest
  fails again on 2026-12-07, first seen 2026-12-06T06:20:00Z, its mark
  `"attestation": "not re-attested today"` kept in the JSON;
- the digest's card on the page reads `not re-attested today (compile)`
  ([the catalogue page](#the-catalogue-page));
- the re-attestation step is red with the line
  `::error::reattest: compile-vex failed for ghcr.io/mm-weber/dhc/valkey@sha256:1a2b...`,
  so the run is red naming the digest, and the summary's line "catalogue
  status" ends with
  `; 1 digest(s) not re-attested today: valkey@sha256:1a2b3c4d5e6f (Req 6.63)`;
- the lifecycle decides and applies that day's closes and reopens as on
  any day: the failed compile comes after valkey's scan reports were
  attested or kept, so it holds none of them (since 2026-12-18, task 26.3; until
  then it withheld them all) ([rescan CVE issues](#rescan-cve-issues)).

What this cannot guarantee (the track's spec names the same limits): on such
a day the failed digest's clocks are those of the last published status, not
today's, and a finding that first appeared on it today has no attested
statement behind it; it is drawn from the scan report until a day its
re-attestation succeeds. The status is not built at all when the
re-attestation did not run (the read of the open cve issues failed first) or
was cancelled, nor when its record is missing or empty: then no digest has a
line to read ([troubleshooting](#troubleshooting)).

**A day one digest's scan fails** (F69; Req 6.64). When the scan of one
platform manifest fails, the re-attestation skips the whole digest: a
document compiled from half a scan would call uncovered what was not looked
at. Its line in the record says `skipped`, not `failed`, and carries what
the registry shows on the digest. Until batch 2's pull request D the status
read a skipped digest as one with no document, so every finding its other
reports carried was drawn `undecided`, the decided ones included. Now its
findings are held the way a failed digest's are (the paragraph above): no
document of it is read that day, and its rows keep what the last published
status said. Example: the arm64 scan of grafana@sha256:9f8e... fails; its
line in the record carries `"skipped":"missing report: sha256:... (linux/arm64)"`
and, in `openvex_before.index`, `"openvex":1`. That day:

- its card reads "today: not scanned, attested earlier, not re-checked
  today" ([the attestation words](#the-catalogue-page));
- a HIGH in its amd64 report, first seen 2026-11-02 and decided not
  affected on 2026-11-05, keeps its status, both dates and its attested
  decision, and is marked `held since` the day before, `not scanned
  completely today` ([held rows](#held-rows)). Before pull request D it read `undecided` that day, its age
  counted from 2026-11-02 against the ceiling (90 days for a HIGH, 30 for a
  CRITICAL), so a finding older than its ceiling showed over it: 2 of
  grafana's 14 decided rows did in the review's run on the data of the
  live status issue #479;
- a finding new in the amd64 report reads `undecided`, first seen at the
  report's time, with `"attestation": "not re-attested today"`;
- a row last published `fixed` that the amd64 report carries again reads
  `undecided`, marked the same way, its first seen kept, as for a failed
  digest; this holds on a month's first run too, where the fixed row itself
  stays in its month's data and only its first seen is read;
- a marked row whose finding is in no report on a later day the digest is
  still skipped is carried forward as it was, its mark with it;
- a finding that another grafana digest carries too, one the record calls
  `attested`, is computed from that digest, as on any day;
- nothing in grafana turns `fixed` that day: as before, a repository with
  an incomplete scan writes no fix date;
- unlike a failed digest, a skip does not turn the re-attestation step
  red, and the summary's "not re-attested today" count leaves it out; the
  run is red in its last step, which names the arm64 manifest as not
  scanned today, and a supported digest blocks every close, as before
  ([rescan CVE issues](#rescan-cve-issues)).

What this cannot guarantee (the track's spec names the same limits): on such
a day the skipped digest's clocks are those of the last published status, so
a decision made that day (a new statement in the VEX source) shows on the
first day the digest is scanned completely again. A finding that only the
platform whose scan failed carries, arm64 here, is not seen that day at all;
its row is carried forward as it was, as before. A fixed finding that comes
back in a later month than the one it was fixed in, after that month's
first run, starts a new row: its first seen is the day's report's on a
skipped or failed digest and its document's on a re-attested one, because
its fixed row stayed in the earlier month's data
([the log](#the-catalogue-status-issue)). On the month's first
run itself the first seen does not move later than the published one, on
any digest.

<a id="held-rows"></a>

**Held rows** (Req 6.63, 6.64 as amended 2026-12-11). A row is held when its
repository was not looked at completely that day: it keeps the clocks last
published, and the status cell on the definition's page says so. Example,
the event the rule comes from: on 2026-12-11 the re-attestation of grafana
13.1.11 failed. Its card showed the fifteen rows computed the evening before on
13.1.7, twelve of them findings 13.1.11 does not carry, and nothing on a row
said so. The row of CVE-2026-111943 now reads `decided (affected), held since
2026-12-10, not re-attested today`.

| In the cell | In the status data | It says |
|---|---|---|
| `held since <day>` | `held_since` | the day the row's clocks were last computed. A row held three days running names the first day each time, and so does a second run on one day |
| `not re-attested today` | `held_reason` | the re-attestation of a supported digest of the repository failed |
| `not scanned completely today` | `held_reason` | a scan report of a supported digest of the repository is missing; with the line above when both hold |
| `no supported digest today` | `held_reason` | the day's enumeration lists no supported digest for the repository |
| `undecided, not re-attested today`, no `held` | `attestation` | not a held row: there were no earlier clocks to keep, so it is drawn from the day's scan report alone |

A held row is not news about today's image. An undecided one still ages against
its ceiling. A row that says `fixed` is never marked: a fix date is final. On
the next day the repository is looked at completely, the rows are computed
again: the marks go, and a finding no supported digest carries any more turns
`fixed` with that day's date.

**One issue per month** (F72; Req 6.47, 6.66, 6.67). Until F72 there was
one issue, #151, and every fixed finding stayed in it for ever, as a table
row and in its JSON block: 88,362 characters on 2026-12-05 by the owner's
count, still growing daily. Now each month has its own issue. Its body
carries two markers: `<!-- catalogue-status -->`, as before, and
`<!-- catalogue-status-month: 2026-12 -->`. The month is the run's UTC month
(`date -u +%Y-%m`), read once per run by the step "catalogue status, the
previously published data (Req 6.46)" and handed to the status and publish
steps, so a run across midnight at a month's end uses one month.

On a month's first run that publishes a status, the rescan rolls over:

1. The lookup names the issue of the latest earlier month, open or closed,
   or the legacy issue (marked, no month marker) when no month has one. The
   previous status itself is read from the status branch.
2. The status starts from that previous status without its fixed rows: a
   fixed finding stays in the month it was fixed in. Example: December's
   data holds 40 rows, 12 of them fixed; January's first status starts from
   the 28 open ones, and a finding fixed on 2027-01-01 itself is computed
   against December's open rows and is January's first fixed row. One of
   the 12 that a digest carries again on that run starts a new row in
   January whose first seen is the earlier of December's and that day's,
   whether that digest was re-attested that day or not: a first seen never
   moves later (Req 6.66 as amended 2026-12-06). A fixed row published
   without a package serves a package that comes back under its id the
   same way. The rows of a repository that left the catalogue stay behind
   too (Req 6.68, below).
3. The publish step (`scripts/status-publish.sh`) creates the month's issue
   first, "Catalogue status 2027-01" with the label `status`. Its body
   carries one line naming every earlier status issue, newest first: the
   issue it continues, with that issue's month, then the issues that one
   linked. Example: "Earlier months: #479 (2026-12), #151" (#151, the
   legacy issue, named no month). The index carries `month`,
   `previous_issue` and the list as `earlier_issues`, so every later run of
   the month keeps the line (Req 6.66 as amended 2026-12-06).
4. Only then the issue rolled over from, and every other marked issue still
   open, gets the comment "Closed at the monthly rollover; continued in
   #NEW" and is closed. A month's issue keeps its title; the legacy issue is
   retitled "Catalogue status (legacy, to YYYY-MM-DD)", the run's UTC date.

The rest of the month edits the month's issue in place. The order is the
safety: a failed create changes no issue, and the next run creates the month's
issue (the data already committed for the month keeps its rows: a month's data
starts once);
a failed comment, retitle or close fails the step by name after the month's
issue exists, and the next run's lookup lists the issue left open again to
close (and, for the legacy issue, to retitle).

**The status branch's history is the log** (Req 6.47; until 2026-12-22 the
closed issues were). A month's data keeps no fixed or removed row of an earlier
month: the last commit of a month holds that month's rows, the fixed and the
removed ones included. The issues closed before the branch existed hold their
months' rows and stay as they are. A finding that comes back after a fix,
in a later month than the one it was fixed in and after that month's first
run, starts a new row with a new first seen (on the month's first run it
keeps the published one, step 2 above); its earlier row, with its dates and
its decision, is in the data of the month it was fixed in.

**A repository that left the catalogue** (Req 6.68). A finding of a
repository on the policy file's removed list that no current definition
publishes to ([a published pair that leaves the
tree](#a-published-pair-that-leaves-the-tree)) can never read fixed, because
nothing scans that repository, and cannot be decided, because no definition
is left to decide for. Until this rule such a row stayed among the open
findings and one day counted as over its ceiling. Now:

- its row reads `removed` in that repository's own file of the status data
  (`unowned/drill-app.json`), with its first seen, its decision time and its
  last decision as last published; the issue does not list it;
- it counts in none of the status's numbers (findings, undecided, over
  ceiling, decided, the oldest, the medians) and is in no list and on no
  card of the [catalogue page](#the-catalogue-page);
- a row that was already fixed stays fixed;
- the next month's data starts without it: like a fixed row, it stays in
  the month it was last shown in.

Example: drill-app, on the list since 2026-11-08, has CVE-2025-30204
undecided since 2026-10-18 under a ceiling of 90 days; it would have read
over ceiling on every status from 2027-01-17 on. It reads removed in the
data of December 2026 and is not in January's. The
status step writes the list with `removed_unpublished .`
(`scripts/definition-lib.sh`) to `rescan-out/status/removed.txt` and hands
it to the status tool as `--removed`; a list that cannot be read fails the
step by name, and `lint-rescan-reads.sh` (rule R6) holds both lines. A row
reads removed from the first status after its entry is on `main`, so a
month's last commit keeps whichever state its last run published. The rule
holds while the list names the repository: when the pair is published again
and its entry leaves the list, a row that read removed that month is a
finding again, undecided or decided as it stood, and counts.

**The publish script.** The step "catalogue status, published to the status
issue (Req 6.47)" runs one command and no `gh` call of its own:

```sh
scripts/status-publish.sh "$OUT/status/answer.txt" "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md" >> "$GITHUB_OUTPUT"
```

The step runs only on a run that found the status branch
([where the status data is](#status-data)). The four arguments are the lookup's whole answer (its first line, then its
`close K` and `legacy K` lines, written to `answer.txt` by the lookup
step), the new status body, the run's month (`YYYY-MM`) and the body the
lookup wrote for N or M. On `rollover M` with no month marker in that body,
M is the legacy issue. The script prints one line on stdout,
`url=<issue url>`, which the step appends to its outputs for the summary;
everything else goes to the log. Its order is tested with a stub `gh`
(`scripts/status-publish_test.sh`), and `scripts/lint-rescan-reads.sh`
(rule R6) holds that the step runs exactly that command. Until the review
of PR B the publish was inline shell in the workflow, held only by the lint,
and every one of nine mutants of its order passed (for example `new=${url}`,
which wrote "continued in #https://..." on the old issue).

Examples, from the script's tests:

- Day 1 of December, the answer `rollover 151` (#151 has no month marker):
  create "Catalogue status 2026-12", comment on #151, retitle #151, close
  #151.
- Day 2 after a retitle that failed on day 1, the answer `current 477`,
  `close 151`, `legacy 151`: edit #477, comment on #151, retitle #151,
  close #151.

What it checks before it asks `gh` anything, and what it says when a call
fails (each `::error::` line ends the script with exit 1):

- Not four arguments: `usage: status-publish.sh <answer-file> <body-file>
  <month> <previous-body-file>`, exit 2. A month that is not `YYYY-MM`
  (01 to 12): the same line followed by `: the month '2026-13' is not
  YYYY-MM (month 01 to 12)`, exit 2.
- *"status-publish: the lookup's first line '…' is none of 'current N',
  'rollover M', 'none'; nothing published"*, *"status-publish: the lookup's
  line '…' is neither 'close K' nor 'legacy K'; nothing published"* and
  *"status-publish: the lookup names #… legacy but not to close; nothing
  published"*: the answer is read whole first, and nothing is published on
  a guess.
- *"status-publish: the lookup's answer … cannot be read; nothing
  published"*, *"status-publish: the status body … is missing or empty;
  nothing published"*, *"status-publish: the previous body … cannot be read;
  it says whether #… is the legacy issue; nothing published"*,
  *"status-publish: GITHUB_SERVER_URL and GITHUB_REPOSITORY must both be set
  (they name the issue's URL); nothing published"* and *"status-publish:
  DHC_TODAY '…' is not a plain ISO date (YYYY-MM-DD); nothing published"*
  (`DHC_TODAY` is the tests' day; on the runner the legacy title's date is
  the UTC day).
- *"status-publish: editing the month's issue #… failed; no issue was closed
  (F72, Req 6.47)"*.
- *"status-publish: creating the issue 'Catalogue status …' failed; no issue
  was closed, the next run rolls over again (F72, Req 6.67)"* and
  *"status-publish: the created issue's URL '…' ends in no issue number; no
  issue was noted, retitled or closed (F72)"*.
- *"status-publish: the rollover note on #… failed; #… is the month's issue,
  #… stays open and the next run closes it (F72, Req 6.67)"*,
  *"status-publish: retitling the legacy issue #… failed; it stays open and
  the next run retitles and closes it (F72, Req 6.67)"* and
  *"status-publish: closing #… failed; the next run's lookup lists it again
  to close (F72, Req 6.67)"*.

A closed issue is logged as `closed #151, continued in #477`.

**One rescan at a time.** `rescan.yml` carries a workflow-level
`concurrency:` block, group `rescan`, `cancel-in-progress: false`
(review of PR B, finding 1). Without it, the 06:17 schedule and a dispatch
at 06:20 on a month's first day would both see no December issue and both
create "Catalogue status 2026-12", and from the next day the lookup would
refuse the pair. With it the dispatch waits until the scheduled run ends. A
running rescan is never cancelled; GitHub keeps one waiting run per group,
and a third arrival replaces the waiting one, which a daily cron can afford.
`scripts/lint-rescan-steps.sh` refuses the workflow without that block.

**The first run after F72 merged.** In December 2026 the lookup finds #151:
it carries the status marker and no month marker, so it is the legacy
issue, and the answer is `rollover 151`. The status drops #151's fixed
rows; "Catalogue status 2026-12" opens from the open findings with "Earlier
months: #151"; #151 gets the comment "Closed at the monthly rollover;
continued in #NEW", is retitled "Catalogue status (legacy, to 2026-12-NN)"
and closed. The rest of December edits the December issue. On 2027-01-01
"Catalogue status 2027-01" opens and the December issue is closed with the
same comment, its title kept. Read in the code and its tests; not yet seen
in a run.

A month whose day 1 publishes no status (the run failed before the status
step, or did not run) rolls over on its first run that does, whatever its
day. A month with no such run has no issue: March's first status after a
silent February rolls over from January's issue. The page and the
`catalogue-status` artifact are the same data, so their fixed
counts restart with each month too.

**How the rescan finds the issue.** `scripts/status-issue.sh` asks GitHub for
the plain list of the repository's issues, open and closed, every page of it
(`gh api --paginate
"repos/{owner}/{repo}/issues?state=all&per_page=100&sort=created&direction=asc"`),
and keeps the issues whose body carries the marker `<!-- catalogue-status -->`;
the month of each is read from its month marker. Pull requests, which GitHub
returns in the same list, never count, and an issue with an empty body
carries no marker. Neither the title nor a label plays a part: an issue
titled "Catalogue status 2026-12" whose body carries no marker is not read.
The list is not read with `gh issue list`: with a label, gh sends that call
as a search query, and a search answer can be stale or incomplete and still
look like "no status issue yet". The plain list is not the search. Every
page is read, so no limit cuts the list. The list is read oldest first, so
the status issues sit near the start and an issue opened while the pages
are being read cannot push one out of view; an issue seen on two pages
counts once.

The `status` label is a convenience for people, not part of the lookup. The
rescan puts it on each status issue it opens; an issue whose label was
removed is still found, and an issue that only carries the label is not a
status issue.

**What the lookup answers.** One line, then one `close` line for every
other marked issue still open, then one `legacy` line for each legacy issue
among those. The step's log repeats the first two, for instance
`status issue for 2026-12: rollover #151`.

- **`current N`**: issue N is this month's. It is rewritten in place.
- **`rollover M`**: this month has no issue yet. M is the issue of the
  latest earlier month (for 2026-12, November's before October's, whatever
  their numbers), else the legacy issue. The rollover above follows.
- **`none`**: no issue, open or closed, carries the marker. The publish
  step opens the month's issue. The clocks come from the status branch; with
  no branch yet either, they start from today's evidence and the issue opens
  on the next run.
  This is the answer only when GitHub answered with a whole list that holds
  no marked issue.
- **`close K`**: an earlier issue still open, for instance after a close
  that failed yesterday. `current 170` with the legacy #151 and November's
  #160 still open is followed by `close 151` and `close 160`; the step's
  log reads `status issue for 2026-12: current #170, to close: 151 160`.
  The publish step comments on each and closes it, and logs `closed #151,
  continued in #170`. The owner does nothing.
- **`legacy K`**: K, listed to close, is the legacy issue (marked, no month
  marker), so the publish step retitles it before it closes it, whatever
  the first line says (review of PR B, finding 2). Example: day 1 created
  #477 but the comment or the retitle on #151 failed; day 2 answers
  `current 477`, `close 151`, `legacy 151`, and #151 gets the comment,
  the title "Catalogue status (legacy, to 2026-12-NN)" and is closed. A
  closed legacy issue gets no line, nor does `rollover 151` itself (the
  publish step tells it from the body).
- **The lookup fails** (the call fails, or the answer is not a JSON list
  per page): it is tried again, up to four attempts with rests of 10, 30 and 90
  seconds, and then the step fails by name. Before cluster 3.4 a failed
  call read as "none": the fix dates in the old issue were not carried
  forward and a second status issue was opened.
- **The body file cannot be written**: the issue's body is handed to the
  next step as a file, written through a temporary file that is moved into
  place; with no status issue yet the file is created empty the same way.
  When that cannot be done (the directory is missing or not writable, the
  name is an existing directory, the content cannot be produced or moved
  into place) the step fails by name, no temporary file and no new body file is
  left behind (a body file that was there before keeps its old content) and
  no answer is passed on, because a cut or missing body would read as "no
  history".

**What the lookup refuses.** Five cases it cannot answer without losing or
splitting a month's history. Each is one sentence on the line
`::error::status-issue: …` (several joined by `; `); the step fails, nothing
is closed, and every day fails the same way until the owner acts. The
lookup reads closed issues too, so closing an issue never clears a refusal:
the marker has to go.

- *"2 issues carry the status marker without a month marker (legacy), the
  lookup needs at most one: #151, #460; remove the catalogue-status marker
  line from the body of every issue except the one holding the clock
  history (closing them is not enough, closed issues are read too)"*. Keep the one the rescan has been editing (usually the
  older one) and delete the line `<!-- catalogue-status -->` from the
  others' bodies; closing them alone is not enough.
- *"#180 carries the month marker "2026-13", which is not a month YYYY-MM
  (01 to 12); correct the marker"*. Edit the month marker in #180's body to
  the month it holds.
- *"#170, #172 both name 2026-12; remove both markers (the catalogue-status
  marker line and the catalogue-status-month marker line) from every issue
  for that month except the one holding its history"*. The lines name the
  markers without their comment delimiters, so a line pasted into an issue
  plants no marker (review of PR B, finding 5). Keep the one
  the rescan has been editing and delete both markers from the others'
  bodies: an issue left with only `<!-- catalogue-status -->` reads as a
  second legacy issue beside #151, which the first refusal names.
- *"#180 names 2027-01, a month later than 2026-12, the month of the run;
  correct the marker or the clock"*. Never closed by the rescan; correct the
  marker by hand, or the runner's clock if that is what is wrong.
- *"#170, the issue of 2026-12, the month of the run, is closed; reopen it, or
  a second 2026-12 issue would start without its history"*. Reopen #170.

Then re-dispatch the rescan.

On a day the step fails, nothing is published: no status issue, no status
upload, no commit to the status branch, no page, and the check of the inactive definitions does not run.
The issue of the day before stays as it was. The troubleshooting table
carries every error line, the publish step's included.

**What the monthly issue does not guarantee.**

- A partial failure is repaired by the next run, not by hand. If the
  comment or the retitle on #151 fails after the month's issue was created,
  #151 stays open; the next run answers `current 477` with `close 151` and
  `legacy 151`, comments again, retitles and closes #151. The legacy title
  then carries the date of that later run, not of the rollover; #151 may
  also carry the comment twice.
- The issue does not name every finding. Undecided ones past the first 20 are
  in the count alone, and so are all decided and fixed ones; read the
  [status data](#status-data) for them.


### What a provenance statement has to say

Being signed by the release workflow is half of it: cosign answers who
signed. The other half is what the statement says about the build, and the
policy file declares it once, under `verification.provenance` (task 18.5;
Req 2.28; ADR 0005, decision 5): the predicate type and five expectations,
each compared for equality with one field of the statement.

| Expectation | Field of the statement | Says |
|---|---|---|
| `builder_identity` | `runDetails.builder.id` | which workflow built, at which ref |
| `build_type` | `buildDefinition.buildType` | that a GitHub workflow run wrote it |
| `source_repository` | `...externalParameters.workflow.repository` | whose workflow file was run |
| `workflow_path` | `...externalParameters.workflow.path` | which of its workflow files |
| `ref` | `...externalParameters.workflow.ref` | from which branch the file was taken |

Four readers take the five from there and derive none: the release's
self-check and the rescan's coverage (`check-provenance.sh`), the consumer
recipe in the README and here, whose published commands the daily smoke
test runs unchanged, one step per shell,
and the Kyverno rule. That rule is rendered into
`policies/verify-catalogue-images.yaml` only where `release.provenance` is
`required`: one more attestation of the image policy, named `provenance`,
verified from the releaser alone, its five values compared on the
attestation's predicate (an `ImageValidatingPolicy` since task 22.6). Under `report`, this
repository's mode, the cluster policy asks for no provenance, since digests
released before the provenance steps existed carry none. A declaration that
lacks a value, or holds one that is no string, is refused by name by each
reader that needs it. So is a value holding U+0085, U+2028 or U+2029 (task
25.2): YAML readers take those for line breaks, so written into the policy
they would make Kyverno drop the whole policy without a word (measured
2026-12-17, `data/provenance-value-escapes-2026-12-17.md`).

### Provenance coverage in the status

Unless `release.provenance` is `off`, every rescan asks each supported
digest and each platform manifest under it what a release's self-check asks:
does it carry a SLSA provenance attestation the verification policy would
admit (task 18.4; Req 2.29)? The status issue's summary list and the data
carry the answer as one line, for instance:

    - provenance: 21 of 21 supported digests and platform manifests carry an admissible SLSA provenance attestation (mode report, Req 2.29)

A reference that is not covered is named behind it (`; not covered:`), the
first 20 in the issue and every one in `index.json`, and
the rescan's log holds the reason beside it, in the words the self-check
uses. What each mode does with that:

| `release.provenance` | The rescan | A reference that is not covered |
|---|---|---|
| `report` | asks every reference (`check-provenance.sh report`) | is named in the status; the run stays green |
| `required` | asks every reference (`check-provenance.sh require`) | is named in the status and fails the step, after the last reference was asked |
| `off` | asks nothing | the status says that provenance is off and nothing was verified (Req 2.30) |

A check that could not be made at all (the policy file, a tool missing on
the runner) fails the step by name in both asking modes, and that day's
status is published without the line: a check that was never made is not a
day without coverage. A digest released before the provenance steps existed
stays uncovered until its definition is released again; provenance cannot be
attested after the fact.

### The catalogue page

The picture of the catalogue (Req 6.61, 6.62; design Decision 12):
https://mm-weber.github.io/dhc-pipeline/. The status tool renders it in the
same step as the issue, from the same data through a second template, plus
three inputs the issue does not need: the definitions list (name, active or
inactive, published repository, declared tags, derived through
`definition-lib.sh` in the policy file's order), the day's admission proof
(`verify-catalogue.json`: admitted or not, per digest) and the exception
lint's report (lapsing and lapsed entries, attributed to the definition whose
exception file carries them). It is one index page, a page per definition at
`definitions/<name>.html`, and the files of the [status data](#status-data)
beside them.

The index page lists every definition, active or inactive, with its undecided,
over-ceiling and fixed counts and a link to its page. Around that list stand
the catalogue-wide counts, the support statement with the day's superseded
count and the revocation record.

A definition's page is drawn from that definition's own file of the status
data. It opens with one card: its tags and the
digest they reference, the platforms, whether the digest was scanned,
attested and admitted by the verification policy that day, its findings
within the aperture by severity with the undecided and over-ceiling counts
and, when some are held, how many and the earliest day (`held 15, since
2026-12-10`; [held rows](#held-rows)), its lapsing exceptions; an inactive definition shows as inactive with its
frozen tags, and a declared tag no digest carries today is listed as such.
Beneath the card: the clocks table with the decision beside each clock (the
full attested statement opens under the row, no script needed). Every number
is the status data's or a count over it; the pages load nothing from anywhere
and run no code. They are today's picture and draw no history across days;
the status branch's commits hold that. A fuller website, for example one that
draws each finding's clocks over the months, is not built.

What each digest's attestation word means (F69; Req 6.63, 6.64). The status
reads it from the day's re-attestation record, one word per digest, and the
card draws it after "scanned" or "not scanned", in green for `attested` and
in red for the four others:

| The card reads | When | Example |
|---|---|---|
| `attested` | re-attested today, or its statement set was unchanged and exactly one OpenVEX attestation stands on the digest and on each platform manifest | a valkey digest with no new decision: "today: scanned, attested, admitted by the verification policy" |
| `attested earlier, not re-checked today` | a scan report was missing, so the re-attestation skipped the digest, and the registry shows one or more OpenVEX attestations on it (`openvex` 1 or more in the skip line's `openvex_before.index`) | grafana@sha256:9f8e... whose arm64 scan failed: "today: not scanned, attested earlier, not re-checked today"; its findings keep their last published clocks that day ([a day one digest's scan fails](#the-catalogue-status-issue)) |
| `not attested` | skipped, and the registry shows no OpenVEX attestation on it (`openvex` 0): its `.att` tag is not there (`MANIFEST_UNKNOWN`), or it is a manifest whose `layers` array holds no OpenVEX layer; nothing else reads 0 | a digest pushed by hand without the release's attestations, whose scan failed; its findings keep their last published clocks that day ([a day one digest's scan fails](#the-catalogue-status-issue)) |
| `not re-checked, attestation unknown` | skipped, and the registry could not say (`openvex` -1): the read of its `.att` tag failed with another error, or it exited 0 with a body that is not a manifest (an empty body, `null`, `{}`, JSON with no `layers` array, or text that is not JSON), which the re-attestation step's log names with `::warning::reattest: the .att manifest of <repo>@<digest> is not a manifest (not readable JSON, or no layers array), its attestations are counted as unknown` | a `503 Service Unavailable` from ghcr.io on that read; or `crane manifest` exiting 0 with nothing printed; either way its findings keep their last published clocks that day ([a day one digest's scan fails](#the-catalogue-status-issue)) |
| `not re-attested today (<step>)` | its re-attestation failed; `<step>` is the record's `failed` value: `definition unreadable`, `scan report attestation`, `previous document unreadable`, `previous documents merge`, `compile` or `openvex attestation` | valkey@sha256:1a2b... whose compile failed: "not re-attested today (compile)"; its findings keep their last published clocks ([the catalogue status issue](#the-catalogue-status-issue)) |

Status data written before F69 has no `attestation` field; for it the page
draws `attested` or `not attested` from the field `document` (a document
compiled that day), as it did before. `document` stays in the JSON for the
reader of older data; for a digest whose re-attestation failed it is false,
because its document is not read.

A digest's `reports_kept` in the same data (Req 6.42 as amended 2026-12-21)
is the number of its platform manifests whose attested scan report was kept
that day: the day's scan ran and found the same, so the report was re-checked
and not signed again. For example `"scanned": true, "reports_kept": 2` on a
digest with two platforms. The field is absent when none was kept, and on a
digest the re-attestation skipped or failed on. The page does not draw it; it
is in the definition's file of the status data.

Publication is a Pages deployment from a workflow artifact, never a commit:
the rescan job uploads `rescan-out/site/` (`index.html`, `index.json`, and the
pages and files per definition) and a second job with `pages: write` deploys it under GitHub's `github-pages`
environment, then reads the served `index.json` back until its
`generated_at` is the run's, failing by name otherwise (the CDN can lag a
minute). `generated_at` is the time the status was built, in UTC to the
second, and the read-back compares the whole value: twelve reads ten seconds
apart, each asking whether the served value equals this run's. A second run
of the same day therefore cannot pass on the page the earlier run deployed,
which it could while the value was the day alone (cluster 3.4).

A re-run publishes the page too. Every attempt of a run uploads into the same
run, and GitHub's deploy action refuses two artifacts of one name, so the
artifact is named by the attempt: `github-pages-1` at first, `github-pages-2`
on a re-run. The page job takes that name from the rescan job's output
`page_artifact` and does not compute it: "Re-run failed jobs" can start the
page job alone in attempt 2, and GitHub then hands it the output of attempt 1,
`github-pages-1`, the artifact that exists. Before, every attempt uploaded
`github-pages`, and both re-runs of 2026-12-11 failed at the deploy step.
`lint-rescan-steps.sh` holds the names.

The page is a fork switch, `release.page` in `catalogue-policy.yaml`
(read through `release-policy.sh page`): a fork without Pages turns it off
and its rescan stays green. A malformed value (`page: yes`) does not turn it
off in silence: it fails the rescan's step "release switches (Req 7.7)" by name (finding
F47). Enabling Pages with source "GitHub Actions" is an
owner setting (CONVENTIONS register row M23); the `github-pages` environment
GitHub creates with it must stay without reviewers, or the nightly page
waits for a human.

### Clearing a red gate — the four treatments

The gate's own error message names the ways out, strongest first. Work them
in order; the lane you end in determines what gets published:

```
HIGH/CRITICAL survives suppression — the gate is red
  │
  ├─ 1. avoid — can we drop the component? ────► definition change;
  │                                              nothing vulnerable ships
  ├─ 2. fix — does a remedy exist? ────────────► version-bump / rebuild PR
  │                                              (Renovate usually has it open)
  └─ 3. does it apply here at all?
       (evidence first: govulncheck, callers, structural, function-table)
       │
       ├─ "it never applied" ────────► NOT_AFFECTED            [VEX lane]
       │     OpenVEX in triage/vex/ + LOG.md
       │     attested to the image · published · no expiry
       │
       └─ "it applies; we ship anyway" ─► ACCEPT / TRANSFER    [risk lane]
             triage/accepted-risk/<image>.yaml + LOG.md
             published as `affected` · suppresses nothing · expires within its tier's ceiling
             └─ expiry lapses ──► finding re-reds the gate, published as
                                  under_investigation naming the lapse  ↻
```

Why the two lanes stay apart, why an exception decays back to un-triaged on
its own, and where the ceilings live:
[triage/README.md](../triage/README.md#accepted-risk--time-boxed-exceptions-req-67612).

Ground rules that hold across all four:

- Every decision gets a dated `triage/LOG.md` entry: finding → evidence →
  outcome → link.
- One finding at a time. Deciding one binary must not silently decide another
  (per-binary scoping, [the `paths:` rule](../triage/README.md#authoring-an-exception)),
  and deciding one image never covers another (one exception file per image).

### Writing a VEX statement

The decision itself is register row M3, deliberately human; everything
around it is not. Author with `vexctl` into `triage/vex/CVE-….openvex.json`:

```sh
vexctl create \
  --product="pkg:oci/<image>?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2F<image>" \
  --subcomponents="pkg:golang/<vulnerable/module>" \
  --vuln="CVE-…" --status="not_affected" \
  --justification="vulnerable_code_not_in_execute_path" \
  --impact-statement="why the code cannot execute here" \
  --file=triage/vex/CVE-….openvex.json
```

The product-identifier rules (all lint-enforced), why each exists, and how
to choose a statement's scope:
[triage/README.md, Authoring a statement](../triage/README.md#authoring-a-statement).

Practical flow: copy the product purl from the failed gate's job summary
(drop the digest), copy a subcomponent purl from the same summary, write the
statement, add the `LOG.md` entry (for the execute-path justification, with
its `Evidence kind: <kind>` line, [the four kinds](#reachability-evidence-govulncheck)),
open the PR. The PR will automatically
**rebuild the images the statement names** and prove it suppresses what it
claims — that is the affected-detection rule, not a coincidence.

#### Carrying a statement over a version bump

A published claim stays (Req 6.22, finding F23 of the requirements check);
`lint-vex-append.sh` compares each pull request and each push to `main` with
its base, in the step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)".

VEX is additive (the owner's decision of 2026-12-01). A bump leaves the old
claims exactly as they are, version, texts and timestamp included: they are
about the old tag, and the compiler still applies them to a digest that carries
it. In the bump's pull request, for each claim that names the old tag, one of
three:

- **The claim holds on the new version:** append it again as a new statement, in
  the same file, whose product names the new tag, with texts that say what was
  measured on that release (and the `LOG.md` citation).
- **The bump brings the fix:** append a `fixed` statement for the new tag.
- **The claim does not hold on the new version, and the image is affected:**
  append nothing. The compiler drops the old tag's claim for the new digest
  (Req 6.30), so the finding is open on the new version and is decided like any
  other (a fix, an exception, a drop).

An appended statement carries a timestamp of its own, later than every published
claim about the same vulnerability and product (any version, any file) and no
later than tomorrow (UTC). The document's timestamp never counts, because the
compiler discards it. The tag it names is one a current definition of the image
lists, or the tag of a published claim about the same vulnerability and product
(Req 6.20). So a claim for the new tag goes in with the bump, not before it, and
a claim at an old tag can be followed at that tag by a later one.

The tag is an exact one, never a floating tag (the owner's decision of
2026-12-01). grafana lists `13-alpine3.23`, `13.1-alpine3.23` and
`13.1.7-alpine3.23`: the first two move on to the next 13.x release, so a
claim at `13-alpine3.23` would cover a release nobody examined.
`lint-vex-append.sh` refuses a new claim at such a tag and names the exact one
(`13.1.7-alpine3.23`). A claim that holds for every release is written
versionless, with its `version-independent:` reason.

A bump that leaves the old claims alone passes the product lint: only the scan
gate stops the pull request, when a finding is open on the new version, and
without one a cert-manager patch bump is approved by rule and merges on its
checks (Req 3.5, 3.18).

A versionless claim needs nothing on a bump: it is about every build and goes on
suppressing on the new version, so check that it still holds. One that does not
is the open case below.

**Retiring one of two definitions of a repository** (valkey and valkey-compat)
changes no claim: a claim that names a tag only the retired one published stays
at its tag.

**A claim that was wrong from the start, because the image is affected** (a
versionless claim that a later release breaks is one, it was about every
build) may not change or go either. It is taken back by a later
`under_investigation` statement at its versionless product, which needs no
`version-independent:` reason, [below](#correcting-a-published-claim). Where a
`fixed` or another `not_affected` statement is the truth, append that, at an
old tag too.

Any other mistake in a published claim, its texts included, is corrected by
appending ([triage/README.md](../triage/README.md#authoring-a-statement)).

When an image is removed its statements may go with its entry: a claim may be
deleted once its repository is in the `removed:` list and no current definition
publishes to it, and the file with its last claim. The product lint refuses a
statement about an image no definition publishes (Req 6.17), so in the pull
request after which no definition publishes the repository, its statements go.
While another definition still publishes it, they stay.

#### Correcting a published claim

A claim that turns out wrong because the image is affected is corrected by a
later `under_investigation` statement, never edited or deleted (Req 6.22, 6.39;
the owner's decisions of 2026-12-01). Trivy reads, for the finding, the newest
of the statements that survive for the build, so the finding is reported
again. The rules, with the reasons, are in
[triage/README.md, correcting a claim](../triage/README.md#correcting-a-claim).

Example: the `not_affected` of 2026-10-21 for CVE-2026-100349 on grafana
`13.1.7-alpine3.23`, subcomponent kin-openapi, no longer holds on 2026-12-01.

1. Write the `triage/LOG.md` entry of the day: what was found, why the claim
   falls.
2. Append to `triage/vex/CVE-2026-100349.openvex.json` one statement: status
   `under_investigation`; the product @id copied from the claim exactly
   (`pkg:oci/grafana@13.1.7-alpine3.23?repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana`);
   the same subcomponents (`pkg:golang/github.com/getkin/kin-openapi`);
   its own timestamp, `2026-12-01T00:00:00Z`, later than the claim's own
   (a statement without one is refused, the document's never counts);
   `status_notes` saying why, with the LOG citation; no `justification`,
   `impact_statement` or `action_statement`. Leave the claim as it is.
3. In the same pull request, decide the finding again. In the gate's aperture
   (HIGH, CRITICAL) that is an exception in
   `triage/accepted-risk/grafana.yaml` ([writing an accepted-risk
   exception](#writing-an-accepted-risk-exception)) or the fix. Without one the
   scan gate fails the build of the image the statement names. grafana is
   inactive and not built by the gate, so there the daily rescan reports it.
4. After the merge, both statements stay in the published document. The
   correction is the newest statement for the finding, so the compiler counts
   the finding unanswered and publishes it as `affected` (from the exception)
   or `under_investigation` (from the scan report). The status issue and the
   page reopen the row and show the correction as the statement read (a note
   on a lapsed exception comes before it); first seen stays the earliest, the
   corrected claim's time counted, so the clock does not restart.

Correct every claim on the finding that is wrong. A correction takes the
answer back in the builds where it survives, from every claim on the
finding there, and in no other build: with a versionless claim beside the
`13.1.7-alpine3.23` one, a correction at `13.1.7-alpine3.23` reports the
finding on that release only, and the versionless claim goes on hiding it on
every other release until it is corrected too, at its versionless product
([triage/README.md, correcting a claim](../triage/README.md#correcting-a-claim)).

A `fixed` or `not_affected` appended later than the correction is a new claim
and covers again. Grype reads the oldest statement and still hides the finding
under the corrected claim; noted in `tasks/todo.md`, no wrapper (owner,
2026-12-01).

### Writing an accepted-risk exception

The decision is register row M3; a transfer's upstream filing is M12; the
fix-forward hand-bump is M10.

`triage/accepted-risk/<image>.yaml` is a native Trivy ignorefile plus the
fields that make an entry reviewable. `<image>` is the definition's
directory name under `image/`, not the repository it publishes to: an
exception for the compat variant goes into `valkey-compat.yaml`, and the
gate, the release and the rescan apply it to the digests that definition
built and to no other
([which definition a digest belongs to](#which-definition-a-digest-belongs-to)). A live entry, each field
explained: [triage/README.md, "Authoring an exception"](../triage/README.md#authoring-an-exception).

The rules, all machine-enforced by `lint-accepted-risk.sh` (Req 6.7, 6.11,
6.25), and why each exists:
[triage/README.md, Authoring an exception](../triage/README.md#authoring-an-exception) and
[Why the expiry is load-bearing](../triage/README.md#why-the-expiry-is-load-bearing). One
of them is a step for you:

- **Transfer = acceptance with an external owner.** It requires an upstream
  issue to point at — draft it in `triage/upstream/` first (measured
  evidence, re-runnable checks), file it deliberately, then reference it.

**The two dates are plain dates.** `decided_at` and `expired_at` are calendar
days, written `YYYY-MM-DD` and nothing more:

```yaml
    decided_at: 2026-11-22
    expired_at: 2027-02-20            # accepted
    expired_at: 2027-02-20 00:00:00   # refused: a time of day
```

YAML reads the second form as a datetime, not as a day. Until 2026-12-01 the
lint let it pass and the tier check (`check-exceptions.sh`) could not measure
it, so it skipped the entry without a word and reported "0 exception(s)
within their tiers" for an exception over its ceiling. Now
`lint-accepted-risk.sh`, `check-exceptions.sh` and `compile-vex.sh` each
refuse such a value by name, and none of them cuts it to its day (the
messages are in [Troubleshooting](#troubleshooting)). A compat decision's
`decided_at` and `review_by` in `chart/<name>/chart.yaml` follow the same
rule, held by `lint-compat.sh`.

**`expired_at` is the first day without coverage** (the owner's decision of
2026-12-01, Trivy's reading, held by every script). Trivy stops suppressing
the entry at midnight UTC at the start of that day, so the last covered day
is the day before. Write the day you want the finding to count again, not
the last day you want it covered.

- The exception is live while today is before `expired_at` and expired from
  `expired_at` on. Today is the UTC day.
- The warning counts down from 14 to 1: *"risk treatment: … expires in 1 days
  (2026-12-12)"* means today, 2026-12-11, is the last covered day. *"expires
  in 0 days"* no longer appears.
- On `expired_at` itself `validate` fails with the lint's *"has lapsed"* line
  (quoted in [Troubleshooting](#troubleshooting)), the scan gate counts the
  finding, and the compiled document carries it as `under_investigation`
  naming the lapse.
- The ceiling counts covered days: `expired_at` may be at most `decided_at`
  plus the tier's ceiling, and that span is exactly the number of covered
  days.

A compat decision's `review_by` reads differently: it is a deadline, it still
passes on its own day and fails the day after. It is bounded like an
exception's expiry (finding F17, Req 4.8): at most `compat_ceiling` days after
its `decided_at` (`catalogue-policy.yaml`, 92 today), and `decided_at` is not
after today. Example: the valkey record, decided 2026-12-18 with `review_by`
2027-03-20 (92 days, the ceiling), passes; `review_by` moved to 2027-03-25 with
the same `decided_at` fails, 97 days after the decision; a `decided_at` of 2026-12-10
written on 2026-12-02 fails as a future date. Moving `review_by` alone clears
nothing either, inside the 92 days or after them: on a pull request and on a
push to `main` validate compares each decision with the base (the owner's
option B of 2026-12-02), and a `review_by` that differs from the base's needs
a `decided_at` later than the base's. Example: 2026-12-24 moved alone to
2027-02-23, `decided_at` still 2026-11-23, is refused with "review_by moved
from 2026-12-24 to 2027-02-23 but decided_at stayed 2026-11-23; record a new
decision"; a re-decision with `decided_at` 2026-12-20 and `review_by`
2027-03-20 passes.

### Reachability evidence (govulncheck)

What govulncheck measures, and what each answer of the report permits a
statement to claim: [triage/README.md](../triage/README.md#reachability-evidence-govulncheck).
In short: govulncheck reads whether each function an advisory lists is
compiled into the binary, stripped or not (a stripped one is given its one
symbol back first, ADR 0007); it measures no call. A present function forbids
the execute-path statement unless the log entry shows every call into it in
code the image's entrypoint never runs (Req 6.14, the caller clause). For
example, CVE-2026-100352's validator is present in grafana's server, and the
switch that turns it on sits only in a function nothing calls (LOG
2026-10-23), so its statement stands; the drill's `ParseUnverified` was present
and `/whoami` called it (LOG 2026-10-18), so it was accepted, never
`not_affected`.

A `not_affected` with the execute-path justification
(`vulnerable_code_not_in_execute_path`) cites a `LOG.md` entry that names
its evidence kind in a line `Evidence kind: <kind>` (Req 6.14, 6.15; finding
F22), and validate's step "VEX statement LOG citations (Req 9.18)" refuses the
statement by name without one:

- `govulncheck`: the govulncheck step's report on the shipped binary shows
  every listed function absent, the package present without them or no listed
  package present (the JSON is in the pull request's `scan-<image>`
  artifact, `gv/`)
- `callers`: a listed function is present, and the entry shows every call into
  it, with the code that holds the call and why that code never runs
- `function-table`: the binary's own tables (pclntab, symbol table,
  disassembly), read with a named instrument, show the vulnerable functions
  absent or never called; the kind of the five statements written before the
  step read stripped binaries precisely, and since then of a hand reading of a
  binary the step cannot read, not of a new statement on a binary the report
  measures
- `structural`: the shipped entrypoint never starts the affected component,
  for every version, measuring no binary

Where an entry names both an instrument and a structural basis, the kind is
the instrument. For example, an entry that read the server's pclntab with
`debug/gosym` and found the vulnerable package absent carries
`Evidence kind: function-table`; an entry written before the rule gets its
kind from a later entry as `Evidence kind (<CVE id>): <kind>`, as the entry
of 2026-12-02 does for the six existing statements. The lint checks that the
kind is named; whether the measurement holds is the reviewer's call
([triage/README.md, Authoring a statement](../triage/README.md#authoring-a-statement)).

A statement of the first three kinds, the measured ones, also cites one report
for each platform of each published image it names (Req 6.74), because it is
attached to every platform manifest and the arm64 binary is not the amd64 one.
The reports are those of
[the pull request's own read legs](#build-the-published-images-of-an-added-statement).
A cited report is one line of `LOG.md` with the run's number and the leg's
heading, for example
`run 51615086375, Go functions: ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23 (linux/arm64, sha256:04dc43e5381d0c87e756a968c0a98d5a10dd66844b808621b4b7965f0a7f55da)`:

- one line per product and platform, the platforms being those under
  `platforms:` in the image's definition;
- in a section the statement cites, or anywhere in the log on a line that
  also names the statement's CVE id (the form a later entry uses, for example
  when a definition gains a platform);
- for a product at a version the heading's tags hold that version; for a
  product without one, any report of that repository on that platform counts.

The first push of such a pull request is therefore red at this step: the run
has no number before it ran. The second push carries the lines. Not asked: a
`structural` statement, and a statement recorded before 2026-12-24 (its own
timestamp, read in UTC), which is kept as recorded. The lint checks that a
report is cited for each platform; whether it shows what the claim says is the
reviewer's call.

### The triage log

`triage/LOG.md` records *every* outcome as dated entries (finding → evidence
→ outcome → link), including retractions. What goes where, why the three
outcomes stay apart, and how a record cites its entry:
[triage/README.md, `LOG.md`](../triage/README.md#logmd).

### Expiries

The daily rescan lists every exception already lapsed or lapsing within the
policy's warning window (Req 6.10; why the rescan and not a pull request:
[triage/README.md](../triage/README.md#the-daily-rescan-req-222-63-642-to-657)).
An entry is lapsing on the 14 days before its `expired_at` (the warning counts
down from 14 to 1, and "1" is the last covered day) and lapsed from
`expired_at` on, the first day without coverage; that is the same day Trivy
stops suppressing it, so the notice, the gate and the published document
agree.
Each one needs a fresh decision (register row M3; a compat
variant's review date is M13): fix (has a remedy shipped
since?), avoid, prove it does not apply, or re-accept with a new expiry *and
a reason it is still the right call*. Doing nothing is also a decision: from
`expired_at` on, validate's exception lint fails every pull request, whatever
it changes, until the entry is decided again or removed, and a pull request
that builds the image fails at the scan gate too. Handle the warning when it
appears, not when it detonates.

The step reads the lint's exit (finding F20). On 0 or 1 it lists the lines
above; an exit 1 (a lapsed entry is one) does not fail the run, because
`validate` already fails every pull request on it. Any other exit means the
lint could not judge the lane, exit 2: a policy value missing or malformed,
PyYAML not importable, an exceptions file it cannot read. Then the summary
says `_not evaluated: lint-accepted-risk.sh exited 2; the step log names the
cause_` in place of a list, the step fails red by name, and the status step
fails too, so neither the status issue nor the page is published that day,
because `accepted-risk.txt` lacks the lint's closing line
`lint-accepted-risk: N exception(s) checked`. Example: with `expiry_warning`
removed from `catalogue-policy.yaml`, the step log shows
`::error::triage-policy: expiry_warning is missing (catalogue-policy.yaml
triage section, Req 6.49)` and then `::error::accepted-risk expiries:
lint-accepted-risk.sh exited 2 and could not evaluate the lane, so no expiry is
reported today (Req 6.10, finding F20)`. Until 2026-12-02 the same case printed
"_none_" and the run stayed green.

### Revoke a digest

A revocation (Req 9.5 to 9.7; manual-controls register row M14) is the decision that a published digest must not be pulled any
more: a compromised input, a build that shipped what it should not have, a
published status that was wrong in a way a replacement cannot express. The
record, `triage/revocations.yaml`, drives the mechanics, which is why this
section is short: the daily rescan fails by name while any catalogue tag still
references a recorded digest, the status data lists every entry (the status
issue the newest), and
validate refuses an entry that does not fit the schema.

#### What GHCR can and cannot do

Measured for the cluster D review (2026-08-25) and unchanged since:

- **There is no tag deletion.** The packages API deletes packages and package
  versions only; a version is the digest with every tag on it. A tag is
  therefore removed either by deleting the whole version or by pushing
  another manifest under the tag, which re-points it.
- **Deleting a public version is refused past 5,000 downloads.**
- **A digest no catalogue tag references is frozen** (Req 2.11): pullable by
  digest, not rescanned, not re-attested, its last attestations left as they
  were. Frozen is the state a revoked digest should be in the day after.

#### Move A: replacement through the release path

The normal case, and the only one that needs no hand on the registry.

1. Fix the definition in a pull request: an upstream bump, a fetch-phase
   module bump, a dropped package. The scan gate scans it like any change.
2. Merge. The release arm pushes the new digest, scans it, signs and attests
   it, and moves the definition's three tags to it (Req 2.7 to 2.9). The
   revoked digest is now untagged: frozen.
3. Draft the advisory (below), then add the entry with shape `replaced`,
   naming the revoked digest, the reason, the replacement digest, the
   advisory link and the date, and merge it. Publish the advisory.
4. The next rescan asserts no tag references the revoked digest and lists
   the entry in the status issue.

#### Move B: withdrawal, nothing replaces it

When no fixed upstream exists and the definition cannot ship at all. Record
`replacement: none` and the move taken in `withdrawal`.

- **B1, delete the package version** (`withdrawal: delete-version`). Find the
  version id with `gh api /user/packages/container/<name>/versions`, then
  `gh api -X DELETE /user/packages/container/<name>/versions/<id>`. Every tag
  on that digest goes with it, and so does the digest: consumers pinned to it
  by digest break. That is the one deliberate exception to "nothing is
  deleted" (SECURITY.md, retention), and GitHub refuses it for a public
  version past 5,000 downloads.
- **B2, park the tags on a tombstone** (`withdrawal: tombstone`, `tombstone:`
  the manifest digest). A tombstone is a minimal image whose only content is
  a `REVOKED` file naming the advisory, pushed under each of the digest's
  tags so a pull by tag returns something that cannot run instead of the
  revoked bytes; the revoked digest itself stays pullable and frozen. Not
  built: the rescan's verification invariant (Req 2.24) applies the policy to
  every tag-referenced digest, and a tombstone signed by anything but the
  releaser identity is reported every day as a rejected tag. Parking a tag
  therefore needs a signed tombstone, which means a tombstone definition
  released through `build.yml`. Until one exists, B1 or Move A; if B2 is ever
  needed, that definition is the first step and the entry records its digest.

#### Then, whichever move

- **The advisory** is a GitHub repository security advisory on this
  repository (Security tab, Advisories, New draft advisory): the affected
  package is the catalogue repository (`ghcr.io/mm-weber/dhc/<name>`), the
  affected version the revoked digest, the patched version the replacement
  digest or "withdrawn", the description the reason. Its URL goes into the
  entry; publish it when the entry merges. GHSA is the catalogue's advisory
  channel (Req 9.4, SECURITY.md).
- **The entry** is one item of `triage/revocations.yaml`; the schema
  (`triage/revocations.schema.yaml`) decides its shape in validate (Req 9.6),
  and nothing is ever removed from the list.
- **The LOG** gets a dated entry saying what was found, what was decided and
  what moved, in that order.
- **The daily rescan** reports any catalogue tag still referencing the
  digest as a failure by name (Req 9.7) and lists the entry in the status
  issue, so a revocation that was only half executed does not stay quiet.

## Part IV: Extending the catalogue

### Add an image definition

A definition is one file: `image/<name>/image.yaml`, in native DHI syntax,
built by the pinned `dhi.io/build` frontend
([ADR 0001](decisions/0001-build-layer.md)). The anatomy, using hardened-app
as the skeleton, in block style throughout (the lint reads every list either
way, but refuses `tags: [...]` and `vars: {...}`):

```yaml
# syntax=dhi.io/build:2-alpine3.23@sha256:<digest>   ← frontend pin, digest-pinned
name: Hardened App 0.1.x        # display name carries <major.minor>.x
image: ghcr.io/mm-weber/dhc/hardened-app   # publish repo, bare, no digest
variant: runtime
tags:                           # the alias fan, block style: tags: [...] is refused
  - 0-alpine3.23
  - 0.1-alpine3.23
  - 0.1.0-alpine3.23
platforms:                      # declared; main builds every declared platform the policy admits
  - linux/amd64
  - linux/arm64
vars:                           # THE BUMP SURFACE, Renovate rewrites this block (block style, as tags:)
  COMMIT_SHA: 90a8da0c…
  GOLANG_REFERENCE: dhi.io/golang:1.26.5-alpine3.23-dev@sha256:…  # builder, pinned: an image reference here needs its digest
  SEMVER_MAJOR_MINOR_VERSION: "0.1"
  VERSION: 0.1.0
contents:
  repositories:                 # hardened repo first, Alpine fallback; a dhi.io line is /main only
    - https://dhi.io/apk/alpine/v3.23/main
    - https://dl-cdn.alpinelinux.org/alpine/v3.23/main
  packages:                     # deliberately tiny
    - alpine-baselayout-data
    - ca-certificates-bundle
  builds:
    - name: hardened-app
      uses: dhi.io/golang:…-dev@sha256:…   # toolchain stage, digest-pinned
      contents:
        files:
          - url: git+https://github.com/….git#v0.1.0   # a version ref, never a branch
            checksum: 90a8da0c…            # the commit hash, 40 hex: the trust anchor beside every git+ source
            spdx:                          # feeds the SBOM: name, version, purl
              name: hardened-app
              version: 0.1.0
      pipeline:
        - name: test
          runs: go test ./...              # runs: = computation, never acquisition
        - name: build
          uses: go/build@v1                # actions are frontend macros, the one uses: without a digest
          with:
            packages: .
      outputs:                             # the ONLY bridge to runtime
        - source: ${target.dir}/usr/local/bin/hardened-app
          target: /usr/local/bin/hardened-app
accounts:                       # nonroot 65532, Req 1.4, every runtime image
  run-as: nonroot
  users:
    - name: nonroot
      uid: 65532
      gid: 65532
  groups:
    - name: nonroot
      gid: 65532
      members:
        - nonroot
os-release:                     # scanners read this to pick the advisory DB
  id: alpine
entrypoint:
  - hardened-app
```

The walkthrough:

1. **Pick the archetype** and copy the closest existing definition:
   compile-from-source (hardened-app, cert-manager, valkey) or
   tarball-repackage (grafana — versioned vendor URL, per-arch SHA-256 pins in
   `vars:` verified by an in-pipeline `sha256sum -c` step). Prefer from-source
   where the build is tractable; repackage when the upstream toolchain is a
   monster you'd rather triage than own (that split is deliberate —
   [ADR 0002](decisions/0002-grafana-upstream-tracking.md)).
2. **Pin everything**: frontend line, builder `uses:`, every `git+` source
   with its `checksum:`. Never a placeholder digest — an unpinnable reference
   is left unpinned so it fails for the true reason.
3. **Check Renovate coverage.** One manager per archetype reads the pin
   surface; if your source shape is new, add a manager *and* fixture
   assertions in `test/renovate/managers.test.mjs` — both directions: it
   captures yours, it does not capture the others (Req 3.2, Req 7.6). A
   postUpgradeTask must leave the definition coherent (see
   `refresh-definition.sh` / `refresh-grafana.sh`).
4. **Declare how it is proved, for now.** A chart cannot pin the image
   before its first publish, and the e2e installs published digests, so the
   first pull request carries no chart: add an entry for the definition to
   the `proofs:` map in `catalogue-policy.yaml`, kind `none`, with the reason
   (for example "onboarding: the chart follows the first publish"; Req 5.9).
   validate prints the entry by name on every run, so the gap is never
   silent; there is no date to renew, because the chart pull request follows
   the first publish. There is no placeholder value: an unknown kind, a
   missing reason, an entry for an inactive name, or a none for a definition
   a chart deploys is refused by name (Req 5.10).
5. **Activate it**: add the directory name to `active_set:` in
   `catalogue-policy.yaml` (Req 1.13), and its product record under
   `products:`, one line, `<name>: {kind: <archetype>, origin_proof: <class>}`:
   the archetype of step 1 and the class its `# authenticity:` comment
   states (Req 7.16). validate refuses a missing record, a source the
   archetype's Renovate rule does not read, and a class the archetype does
   not admit or the comment does not state, each by the definition's name
   (`scripts/lint-products.sh`). Declare its start too, under `smoke:`, one
   line, `<name>: {args: [...], text: '...'}`, with `entrypoint: [...]`
   only where the image's own must be replaced: the arguments a start needs
   to print something that names the version, and that text with
   `${VERSION}` in place of the version (Req 5.13). Find it by starting a
   local build the way the start does,
   `docker run --rm --network none --read-only --cap-drop ALL <image> --version`;
   if the image's entrypoint swallows the flag (grafana's is
   `grafana server`, so `--version` starts the server), name the program as
   the entrypoint; if it has no version flag (cert-manager), start it bare and
   take the line it logs. validate refuses an active definition without a
   check, and a check for an inactive one (`scripts/lint-smoke.sh`). The active set is the sole source of
   candidates for the build and test matrices and the tracking scope
   (Req 1.14); an unlisted definition is inactive, and an entry naming no
   directory is refused by name. See [Deactivate a definition](#deactivate-a-definition)
   for what the switch does.
6. **Open pull request 1**: the definition, the active entry, the product
   record, the smoke check and the proofs entry, one logical change. The gates: lints (the probe lint prints the
   none entry), frontend compile, the start (its check must hold on the image
   just built), the scan gate (expect to triage real
   findings on a new image). No chart, so the chart gate and the e2e have
   nothing new. On merge, main builds, scans, signs, attests and tags: the
   digest now exists.
7. **Open pull request 2, the chart**: register the component in both
   lists the e2e reads, `harness.Components` in `test/harness/harness.go`
   (name, chart directory, owned or adapted, release, namespace) and
   `componentSpecs` in `test/e2e/components_test.go` (the pod selector, the
   replica count readiness waits on, extra install arguments); the suite
   refuses a selected chart that has only the first, by name. Add the same
   entry to the expected list in `test/harness/harness_test.go`
   (`TestComponentsRegistry` pins the number of entries and all five fields
   of each, so validate fails until it is updated) and the name to the
   `-chart` flag's help text in `test/e2e/e2e_suite_test.go`. Name the
   definition in the chart's `deploys:` list and
   declare its probe there (`probe:`, a registration in `test/e2e`'s
   `probes` map; add a registration if none proves the right thing, next
   sections), pin the published digest, and remove the proofs entry (a none
   proof for a definition a chart deploys is a contradiction the lint
   refuses). The e2e installs the chart as a plain install, no base state on
   main, and runs the probe; from here every change rides the chart-pin bump
   (Req 5.6).

### Add a variant

A variant that must be *built* (not merely tagged) gets its own directory
`image/<name>-<variant>/` — but publishes to its runtime sibling's
repository; the variant is a tag suffix. Rules that follow, all enforced:

- **Byte-equal source pins** with the runtime sibling (`vars:`, `url:`,
  `checksum:`) — checked by `lint-pins.sh`; a variant that drifts stops being
  "that image plus a package".
- Renovate groups the pair into **one bump PR**, like a monorepo.
- **A directory name is never an image name.** Everything mapping directories
  to published repositories goes through `scripts/definition-lib.sh` — the
  two VEX lints, the compiler, and build.yml's affected-detection all read
  it. Add a new consumer there, never a local re-read: a reader that misses
  resolves to the directory name and *reports clean* while matching nothing.
- **The repository does not say which definition built a digest**, because
  the variant shares it with its sibling. The daily rescan reads that from
  each digest's build record
  ([which definition a digest belongs to](#which-definition-a-digest-belongs-to)).
  Nothing has to be registered for a new variant, and two things follow: its
  accepted-risk file is named after its own directory
  (`triage/accepted-risk/<name>-<variant>.yaml`), never after the sibling's,
  and a directory that is renamed later leaves every digest published under
  the old name without a definition, which the rescan refuses by name every
  day. A rename also takes the old pair out of the tree, so it needs an entry
  in the removed list
  ([a published pair that leaves the tree](#a-published-pair-that-leaves-the-tree)).
- Justify the capability increase in the consuming chart's README (the compat
  decision protocol, below).

### Deactivate a definition

The reference set is every directory under `image/`; the active set is the
list in `catalogue-policy.yaml` naming the ones the catalogue builds,
tracks, tests and publishes (Req 1.13). Deactivating a definition is
removing its line and commenting out its product record under `products`
and its smoke check under `smoke`
where they stand, with the date and the pull request, so the earlier record
can be compared when it returns (Req 7.16, 5.13), nothing else (register row M32): the directory stays (the reference keeps
it to demonstrate the switch). Deleting the directory is another step, with
a record of its own: [a published pair that leaves the
tree](#a-published-pair-that-leaves-the-tree), below.

What changes the same day, all of it mechanical (Req 1.14 to 1.16):

- No new digest is pushed and no new tag applied. The nightly skips it, a
  dispatch naming it is refused, and a pull request that changes a file
  under its directory fails validation naming it (activate it in the same
  PR if the change is meant to ship). The daily rescan checks the outcome
  too: each tag the definition declares must reference the digest the last
  published status recorded, and no declared tag may have appeared since; a
  gain fails the run naming the definition, the tag and both digests.
- Renovate stops tracking it: the tracking block in `renovate.json5` is
  re-rendered (`scripts/render-tracking.sh`) to ignore its directory and any
  chart that deploys only it. Commit the re-rendered block with the policy
  change; validate fails on drift.
- It leaves the e2e matrix, its chart stops being a component, and the
  daily authenticity re-check no longer covers it.
- A group moves whole: deactivate valkey and valkey-compat together, or all
  three cert-manager images, or the lint names the group (Req 1.18).

What does not change: everything already published. Its tags stay (nothing
is deleted, see SECURITY.md on retention), and the tag-driven planes keep
running over them: the daily enumeration and scans of every platform
manifest, re-attestation, the admission proof, the visibility invariant.
Its supported digests keep their issues, clocks and public counts, and each
finding keeps every status lane except the fix bump, because no release
will move its tags again. That is the avoid treatment writ large: the
catalogue stops standing behind new builds while the record of what it did
publish stays complete and verifiable. Reactivation is adding the line
back.

The directory is also what the daily rescan needs for those digests. While
a tag still references a digest built from a definition, its directory
`image/<dir>` and the `image:` line of its `image.yaml` must stay as
they are. The rescan reads from each digest's build record which directory
built it and then looks that directory up
([which definition a digest belongs to](#which-definition-a-digest-belongs-to)).
What happens otherwise depends on whether another definition directory still
publishes to that repository, because the enumeration takes its repositories
from the `image:` lines under `image/` (`scripts/enumerate-catalogue.sh`):

- **Another one still does** (valkey beside valkey-compat, or a directory
  renamed with its `image:` line kept). The rescan refuses each of those
  digests, with the directory deleted or renamed as *"the definition
  image/<dir>/image.yaml does not exist"*, with a changed `image:` line as
  *"publishes to <other>, not to <repository>"*. Either way the digest is
  not scanned and the run fails, every day.
- **None does any more** (the only publisher deleted, or its `image:` line
  changed). The repository is no longer enumerated, so its digests are
  neither scanned nor refused. The removed list, below, is what still
  names it: the daily check reports every tag left there and fails the run.

Either way: delete the directory only after the tags are gone.

#### A published pair that leaves the tree

A published pair is a definition directory and the repository its `image:`
line names. Deleting the directory, renaming it and changing the `image:`
line each take a pair out of the tree. Each needs an entry in the
`removed:` list of `catalogue-policy.yaml`, in the same pull request
(finding F8 of the requirements check, Req 2.31):

```yaml
removed:
  - definition: drill-app                    # the directory's name
    repository: ghcr.io/mm-weber/dhc/drill-app  # host and path, no tag, no digest
    date: 2026-11-08                         # the day it left, YYYY-MM-DD
    reason: the live-drill fixture, retired with pull request 378 (task 16.16)
```

- **On a pull request** validate compares the tree with the merge base
  (`base-tree.sh` extracts it, `lint-removed.sh` compares) and fails naming
  the directory and the repository when a pair is gone without an entry.
  The variant whose sibling still publishes to the repository needs its
  entry too: the pair is what left.
- **On a push to `main`** validate compares the tree with the commit `main`
  pointed at before the push, so a merge over a red check or a direct push is
  reported on `main`, after the fact. That run alone reports it: the next
  push starts from the tree without the pair, so add the entry when the run
  is red. A push that is not a fast-forward (the ruleset refuses it to
  everyone but its bypass role) fails by name, because the commit before it
  is not an ancestor of the new one: nothing is compared, and what the
  overwritten commits held is compared by hand. Later pushes start from the
  rewritten tree.
- **A symlink or a submodule** at or under `image/`,
  `catalogue-policy.yaml` or `triage/vex/`, or at `triage`, is refused in the
  commit being checked: on both events the step first runs `base-tree.sh` on
  HEAD, the extraction that will later read that commit as a base. So it fails
  its own pull request and not only the next ones. The line names the first
  one found; nothing is compared.
- **In the catalogue status** the open rows of a repository on the list
  that no current definition publishes to read `removed`, leave the numbers
  and stay behind in their month ([the catalogue status
  issue](#the-catalogue-status-issue), Req 6.68).
- **An entry is never dropped**, with one exception: when the same pair is
  published again, the entry leaves in that pull request, and validate
  refuses one that stays. So an extra entry stays once merged: validate
  accepts one for a pair that never existed and then refuses to let it go,
  and the daily check asks that repository every day. Check the directory
  and the repository of a new entry before merging it.
- **Every day** the rescan's step "removed repositories serve no tag (F8;
  Req 2.32)" (`check-removed.sh`), which runs whatever failed above it,
  asks each repository on the list for its tags as an anonymous consumer
  would, every page of the list. Tags starting `sha256-` (signatures and
  attestations) do not count. Any other tag is an error line naming the
  repository, the definitions that published there, how many tags are left
  and the first five, and the run fails, every day, until the tags are gone
  or the repository refuses anonymous pulls. A repository a current
  definition still publishes to is not asked: its digests are the rescan's.
- **What counts as a refusal** is the registry's own answer to the token
  request or to the first page: a 401, 403 or 404 whose JSON body has a
  non-empty `errors` list with every code `DENIED`, `UNAUTHORIZED` or
  `NAME_UNKNOWN`, with no `Retry-After` header and no
  `x-ratelimit-remaining` of 0 (the quota is not exhausted). It is one plain
  line: `check-removed: <repository> (<definitions>) answered <status> to an
  anonymous pull-token request; no anonymous consumer can pull from it` (or
  `tag list request`). Anything else that is no token and no tag list (a
  rate limit, a proxy's page, a refused later page, another status) is
  retried and then fails by name; it never counts as "no tags". Measured
  2026-12-01, the registry answers `DENIED` to an anonymous token request
  for `drill-app`, so the first rescan is expected clean.
- **What the check cannot do** is remove a tag. GHCR deletes versions, not
  tags, and not every version
  ([what GHCR can and cannot do](#what-ghcr-can-and-cannot-do)); that is the
  owner's step, register row M27.

**A fork that moves every `image:` line to its own registry** takes every
upstream pair out of its tree, so the pull request that does it records each
of them: one entry per definition directory, with the upstream repository
the line named before. Each of those entries gets `served_by: upstream`,
the key's one value, and so does the `drill-app` entry the fork inherits:

```yaml
  - definition: valkey
    repository: ghcr.io/mm-weber/dhc/valkey
    date: 2026-12-01
    reason: this fork publishes to its own registry
    served_by: upstream
```

The daily check does not ask a repository of which every entry is marked; it
prints one plain line: `check-removed: <repository> (<definitions>) is not
asked: every entry for it says upstream serves it`. With one entry unmarked the
repository is asked, and the fork's rescan is red while upstream serves its
tags. A mark may be added or taken back later; the entry itself stays.

**What a wrong mark hides:** nothing checks whether a marked repository is
upstream's. Marked on a repository of the fork's own, its tags stay pullable,
scanned by nothing, and the run is green. Only the plain line shows it, so
check each mark before merging.

### Adapt a chart

1. **Pin the upstream chart** in `chart/<name>/chart.yaml` (upstream name,
   repo URL, exact version, and `sha256`, the archive's checksum, read as in
   [bumping a chart pin by hand](#bumping-a-chart-pin-by-hand); finding F15). Renovate tracks that version against the chart
   repository and opens a never-automerged bump PR that runs the e2e upgrade
   path (Req 3.11); the image pins in the overlay are tracked separately
   (Req 3.12). Upstream templates are never edited, forked, or patched
   (Req 4.1).
2. **Write the overlay**, `config/values-hardened.yaml`: digest-pinned
   catalogue image (Req 4.2), the canonical restricted block (Req 4.3), pod
   level unless the chart only exposes container level. The carried standard
   holds the pod and every container, init and ephemeral container to the
   restricted standard (finding F16), so a container value that undoes the
   pod's (`runAsNonRoot: false`, `runAsUser: 0`) fails the gate:

   ```yaml
   securityContext:
     runAsNonRoot: true
     runAsUser: 65532
     runAsGroup: 65532
     seccompProfile: {type: RuntimeDefault}
   containerSecurityContext:
     allowPrivilegeEscalation: false
     readOnlyRootFilesystem: true
     capabilities: {drop: [ALL]}
   ```

   One named `emptyDir` per writable path, each commented with why the
   workload writes there (Req 4.4). State load-bearing upstream defaults
   explicitly (persistence off, probes on) so a silent upstream flip becomes
   a visible diff.
3. **Document every deviation** in `chart/<name>/README.md` as *what changed →
   why → requirement or upstream link* (Req 4.7).
4. **If the chart assumes a shell** the runtime image doesn't have: measure it
   (render the chart, read the init containers/scripts), then make the compat
   decision — deploy the `-compat` variant and write down what it costs, or
   rule it out (Req 4.5). Forking the chart to remove the offending piece is
   the rejected option: unmodified-upstream is the stronger constraint.
5. **Prove it**: `render-chart.sh` + `kyverno apply` must come back `fail: 0`;
   register the component in both lists the e2e reads, `harness.Components`
   in `test/harness/harness.go` (name, chart directory, owned or adapted,
   release, namespace) and `componentSpecs` in `test/e2e/components_test.go`
   (the pod selector, the replica count readiness waits on, extra install
   arguments; the suite refuses a selected chart that has only the first),
   add the same entry to the expected list in `test/harness/harness_test.go`
   (`TestComponentsRegistry` pins the number of entries and all five fields
   of each, so validate fails until it is updated) and the name to the
   `-chart` flag's help text in `test/e2e/e2e_suite_test.go`,
   list the definitions it deploys in `chart/<c>/chart.yaml` (`deploys:`, which is
   what puts it on the e2e matrix), and declare a functional probe there
   (`probe:`) that exercises real behavior, not liveness (valkey's probe SETs
   and GETs; "answers PING but stores nothing" fails), registering a new one
   in `test/e2e` if none of the four fits.

### Policies

Three Kyverno policies gate every rendered chart: `require-image-digest`
(a `ValidatingPolicy` since 2026-12-15, the kind Kyverno 1.20 runs: one CEL
expression over containers, initContainers *and* ephemeralContainers, each
image `^[^@]+@sha256:[a-f0-9]{64}$`, so `@sha256:PENDING` fails), `restrict-registries`
(a `ValidatingPolicy` too since task 22.4: each image of the same three
lists must start with `verification.registry` and a slash; a debug container
that `kubectl debug` adds from another registry is refused where the policy
runs in a cluster, which the old pattern let through), and the restricted
standard as Kyverno's nineteen published policies, carried unedited in
`policies/pod-security-vpol/` (task 22.5; its `README.md` names the source,
the licence and each file's upstream path; the pod and every container;
finding F16). Fixtures live in `policies/tests/` and run via
`kyverno test` in validate, under the pinned Kyverno, 1.20.0 since task
22.7.

Which Kyverno serves these policies: every file under `policies/` is of
`policies.kyverno.io/v1`, the kind `ValidatingPolicy` (`require-image-digest`,
`restrict-registries` and the nineteen carried files) or `ImageValidatingPolicy`
(`verify-catalogue-images`). A cluster serves these kinds from Kyverno 1.17.0
on; upstream names 1.19.1 as the minimum of sixteen of the carried files, for
policy exceptions in a cluster. The command line of 1.18.2 runs the chart
gate's policies with the same verdicts as 1.19.2 and 1.20.0, and the image
policy was measured under 1.19.2 and 1.20.0 (data/kyverno-policy-kinds-2026-12-15.md).
Kyverno 1.20 and later run no `kyverno.io/v1` `ClusterPolicy`, the kind every
policy here was of before task group 22 (2026-12-15 to 2026-12-17): a copy of
those earlier files does not load in them.

`restrict-registries` is rendered, not edited:
its allowed-image prefix is `verification.registry` from
`catalogue-policy.yaml`, and validate fails on a hand edit (Req 7.9); change
the namespace there and re-run `scripts/render-verification.sh`.

Fixture discipline: when you change a policy, the load-bearing fixture is the
one that must *fail*, and for Deployment-shaped workloads that means a
failing Deployment fixture (charts render Deployments: an old-kind policy
reaches them through its `autogen-*` rule, a new-kind policy through the pod
template it matches by default, task 1.2 of the Kyverno track). A passing fixture cannot
distinguish a working rule from one that resolved to empty. This is how a
placeholder digest passed the old pattern-based rule — reproduce the hole
first, then close it.

## Part V: Local development and setup

### What runs where

| Task | Devcontainer | Operator host | GitHub Actions |
|------|--------------|---------------|----------------|
| Lints, script unit tests, Go unit tests, chart render + policy | ✓ | ✓ | ✓ authoritative |
| Renovate manager fixtures | ✓ (npm reachable) | ✓ | ✓ |
| e2e on kind | ✓ feasible (DinD; images public on ghcr) | ✓ | ✓ authoritative |
| Image builds (`dhi.io` frontend) | needs dhi.io in firewall + `docker login` | ✓ (login once) | ✓ authoritative |
| Registry pushes, scans of published images, rescan feeds (EPSS/KEV) | ✗ | — | ✓ only |

The devcontainer's egress is allowlist-firewalled: GitHub (incl. releases +
ghcr.io), Docker Hub, PyPI, npm, the Go proxy, and the grafana download/index
hosts are reachable; everything else is blocked (an operating convention;
Req 8 retired 2026-08-26). Extending the
allowlist means editing `/workspace/.devcontainer/init-firewall.sh` and
rebuilding.

### Local commands

```sh
# A subset of the lint battery, for a quick local run; the full set, in run
# order, is the conventions job of .github/workflows/validate.yml
scripts/lint-pins.sh
scripts/lint-trust-table.sh
scripts/lint-accepted-risk.sh
scripts/lint-vex-product.sh
for t in scripts/*_test.sh; do "$t"; done

# The link check (Req 9.20), the way validate runs it; lychee needs glibc 2.38
# or newer (Ubuntu 24.04 has it, Debian 12 does not)
scripts/install-tool.sh lychee ~/.local/bin
git ls-files -z '*.md' | xargs -0 lychee --offline --include-fragments \
  --root-dir "$PWD" --no-progress --format detailed

# Chart render + policy gate (kyverno via the pinned installer)
scripts/install-tool.sh kyverno ~/.local/bin
scripts/render-chart.sh chart/grafana/ > /tmp/rendered.yaml
kyverno apply policies/require-image-digest.yaml policies/restrict-registries.yaml \
  policies/pod-security-vpol/ --resource /tmp/rendered.yaml
kyverno test policies/tests/
scripts/lint-carried.sh             # the carried policies against their checksums

# Go unit layers (fast, no cluster, no Docker)
( cd test && go vet ./... && go test ./... )   # ./e2e/ skips without a cluster
( cd triage/rescan && go test ./... )

# Renovate config + manager fixtures (pins: test/renovate/package-lock.json)
( cd test/renovate && npm ci --ignore-scripts --no-audit --no-fund ) && scripts/npm-audit-signatures.sh test/renovate
test/renovate/node_modules/.bin/renovate-config-validator --strict renovate.json5
NODE_PATH="$PWD/test/renovate/node_modules" node test/renovate/managers.test.mjs

# e2e locally — creates and destroys its own kind cluster.
# Without DHC_E2E=1 the suite is a cluster-free no-op, so plain
# `go test ./...` stays fast; KIND_NODE_IMAGE pins the node image if needed.
cd test
DHC_E2E=1 go test ./e2e/ -v -timeout 25m -args --chart hardened-app

# Build a definition (operator host, or a container with dhi.io egress)
docker login dhi.io          # Docker ID + PAT with DHI access
docker buildx build -f image/hardened-app/image.yaml image/hardened-app/
```

### Operator setup

What a person sets on GitHub before the workflows can do their work, as one
numbered list, and the command that reads GitHub and says which items are
still missing (item 16). `<web>` stands for
`https://github.com/<owner>/<repository>`.

The token of item 2 is renewed by hand before it expires, and its two secrets,
the repository's and the environment's of item 3, updated with the new value
(register row M33).

The names of items 1 to 6 are declared in `catalogue-policy.yaml` (task 32.2,
Req 7.7 and 7.10): a secret of the repository under `workflows.<file>.secrets`
of each workflow that reads it, and for a job that runs in an environment the
environment under `workflows.<file>.jobs.<job>.environment` and its secrets
under `workflows.<file>.jobs.<job>.secrets`. The repository has four
environments: `renovate`, named by the job of `renovate.yml`, `renovate-approve`,
named by the job of `renovate-approve.yml`, and `status-data` and
`github-pages`, both named by jobs of `rescan.yml`. `validate` fails a workflow that reads a secret or names an
environment the file does not declare, and a declaration that nothing reads
(`scripts/lint-workflow-policy.sh`); see
[Troubleshooting](#troubleshooting) for its lines.

**Secrets of the repository**, set at `<web>/settings/secrets/actions`:

1. `DHI_USERNAME`. Used by build.yml (frontend + builder pulls) and
    renovate.yml (docker datasource for dhi.io pins). Scope: the account name
    of the Docker Hub credentials with DHI access (Community tier suffices).
2. `DHI_TOKEN`. Used by the same two workflows. Scope: the access token of
    those credentials.
3. The GitHub App Renovate acts as (Req 3.16), not a secret of the repository:
    a GitHub App of the owner's account, installed on this repository alone,
    with the environment `renovate`, created at
    `<web>/settings/environments` and named by renovate.yml's job `renovate`.
    The App's permissions: **Contents**, **Pull requests**, **Issues** (the
    Dependency Dashboard), **Commit statuses** and **Workflows** read and write;
    **Dependabot alerts** (Req 3.14), **Checks** and **Metadata** read; its
    webhook off. The environment's deployment branches: `main` alone; no
    reviewers and no wait timer. Its secrets: `RENOVATE_APP_CLIENT_ID` (the
    Client ID on the App's page), `RENOVATE_APP_PRIVATE_KEY` (the whole
    `.pem` file GitHub generates there), and the values of items 1 and 2 again,
    `DHI_USERNAME` and `DHI_TOKEN`, since a job that names an environment has
    all its secrets declared as that environment's. The App stands on no
    ruleset's bypass list: `scripts/check-no-bypass.sh` ends the run before
    Renovate starts if it does (Req 3.17). The key does not expire; to replace
    it, generate a new one, update the secret, delete the old one.
    A second App of the same owner gives the approval by rule (Req 3.18),
    installed on this repository alone, its one permission **Pull requests**
    read and write, its webhook off, on no bypass list. Its environment
    `renovate-approve`, `main` alone without reviewers or a wait timer, holds
    `APPROVE_APP_CLIENT_ID` and `APPROVE_APP_PRIVATE_KEY`. The first App's login
    and the address its commits carry stand in `catalogue-policy.yaml` under
    `renovate`; a copy writes its own there and in the condition of
    `renovate-approve.yml`.
    GitHub blocks the trigger of that workflow, `pull_request_target`, in every
    public repository since 2026-12-02, unless a policy allows it. So at
    `<web>/settings/actions`, in the sidebar under Actions, **Policies**, one
    policy, active: target the workflow file
    `.github/workflows/renovate-approve.yml` alone, "Restrict events", and allow
    `pull_request_target` alone. `scripts/preflight.sh` does not read it: GitHub
    asks for the permission administration=write even to list policies.

**Environments**, created at `<web>/settings/environments`:

4. `github-pages`, named by rescan.yml's job `page` ("publish the catalogue
    page"). Its deployment branches: `main` alone; no reviewers and no wait
    timer (register row M23).
5. `status-data`, named by rescan.yml's job `status-data` ("commit the status
    data"). Its deployment branches: `main` alone; no reviewers and no wait
    timer (register row M36).
6. `STATUS_DATA_DEPLOY_KEY`, a secret of the environment `status-data` and not
    among the repository's secrets. Used by rescan.yml's job "commit the status
    data" alone (Req 6.71). Scope: The private half of an Ed25519 key pair
    without a passphrase
    (`ssh-keygen -t ed25519 -N "" -C "dhc-pipeline status-data" -f ./dhc-status-data`);
    its public half is the repository's one deploy key with **Allow write
    access**. The environment's deployment
    branches: `main` alone, no reviewers. It does not expire; to replace it,
    add the new deploy key, update the secret, delete the old deploy key
    (register row M36).

**The deploy key**, added at `<web>/settings/keys`:

7. One deploy key with **Allow write access**, the public half of item 6's key
    pair, and no other with write access: the ruleset `status-data-writer` lets
    deploy keys through as a kind, so a second one could push to the status
    branch too (register row M36).

**Rulesets**, each imported at `<web>/settings/rules` from its committed file
and kept equal to it (Req 9.8, register row M15):

8. `main_sec`, from `.github/rulesets/main_sec.json`.
9. `status-data-writer`, from `.github/rulesets/status-data-writer.json`.
10. `status-data`, from `.github/rulesets/status-data.json`.

**Switches:**

11. Private vulnerability reporting on, at `<web>/settings/security_analysis`
    (Req 9.2, register row M15).
12. The repository public, at `<web>/settings`, while `release.public` is true
    (Req 2.21).
13. Issues on, at `<web>/settings` (Req 6.3: the rescan files each finding as
    an issue).
14. The page built from "GitHub Actions", at `<web>/settings/pages`, while
    `release.page` is true (Req 6.61, register row M23).
15. Dependabot alerts on, at `<web>/settings/security_analysis` (Req 3.14).

**The check** (Req 7.21 to 7.23):

16. `scripts/preflight.sh <owner>/<repository>` reads GitHub once and changes
    nothing there. It reads the policy file and the rulesets of the repository
    it lies in, or of a root given as a second argument, and prints one line
    for each of items 1 to 15 and a closing line that counts them. Not every
    item is exactly one line. An environment has two, itself and its rules. A
    ruleset has two, itself and its bypass list, the list of who may push
    past it: the first says whether GitHub holds the rules as committed, as
    the daily governance check compares them, and the second whether GitHub
    lets through whom the committed file lets through, for example the
    deploy key on `status-data-writer`, which the rescan's push of the status
    data needs. The deploy keys line of item 7 is printed only where a
    committed ruleset lets a deploy key through. A ruleset GitHub holds and
    no committed file asks for has a line too: `missing`, to commit its
    export or delete it. A line is `ok`; or `missing`, with
    what GitHub holds instead and the address where a person sets it; or
    `not read`, with the reason, and such a line is never counted as held.
    The command ends with 0 where every line is `ok`, with 1 where something is
    missing, with 2 where nothing is missing and something was not read, and
    with 3 where it gives no verdict. That is a run that could not start, with
    one line on standard error and no request sent: a name that is no
    `<owner>/<repository>`, no policy file, a policy file or a committed
    ruleset file of another shape or one that is there and cannot be read, a
    switch `release-policy.sh` does not answer, a token that holds a line
    end, a space or a character outside ASCII, or Python's yaml module not
    installed. Or it stopped on an error of
    its own: one line names the error's kind and withholds its text, and no
    line printed before it is a verdict.

    The token is that of `GH_TOKEN`, else of `GITHUB_TOKEN`. What GitHub shows
    to anyone (the repository, its environments and their branch lists, and
    through `check-governance.sh` reporting and the rulesets) is read without
    it; it goes only on the reads of the secrets' names, the deploy keys, the
    page, Dependabot alerts and each committed ruleset's bypass list, which
    GitHub shows to no reader without a token, and no answer that points
    elsewhere is followed. Run it once the repository is public: a private one GitHub
    does not show without a token, so its line for public is `missing` and
    the lines read without a token are `not read`, saying that the repository
    is private or the name is wrong. For a verdict on those lines the token needs what GitHub's
    refusals name: `secrets=read`, `environments=read`, `administration=read`
    and `pages=read`. The command reads the first 100 entries of each list, and
    it cannot say whether a credential works: GitHub shows the names of
    secrets, never their values.

    What the command does not say. A secret the repository gets from its
    organization is not read: read are the repository's own secrets and each
    environment's, so such a secret reads `missing`. Where no ruleset file is
    committed and GitHub's list of rulesets cannot be read, no line says so.
    A committed ruleset file without `bypass_actors` names no list to hold
    GitHub's against, so its bypass line is `not read` until the file names
    one, `"bypass_actors": []` for none. A token to which GitHub does not show
    a ruleset's bypass list gets `not read` on that line, and the line names
    no permission: which right GitHub asks for the list is not measured here.
    The command imports nothing from the folder it is called from; a
    `PYTHONPATH` set by the caller it leaves as it is.

    The run against this repository on 2026-12-30, with a token that holds
    `pages=read` alone of the four and reads the bypass lists; it ended with 2:

    ```text
    not read  secret DHI_USERNAME (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
    not read  secret DHI_TOKEN (build.yml, renovate.yml): GitHub answered 403 and asks for the permission secrets=read
    not read  secret RENOVATE_TOKEN (renovate.yml): GitHub answered 403 and asks for the permission secrets=read
    ok        environment github-pages (rescan.yml job page): GitHub holds it
    ok        rules of environment github-pages (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
    ok        environment status-data (rescan.yml job status-data): GitHub holds it
    ok        rules of environment status-data (register rows M23 and M36): it serves main alone, without reviewers or a wait timer
    not read  secret STATUS_DATA_DEPLOY_KEY of environment status-data (rescan.yml job status-data): GitHub answered 403 and asks for the permission environments=read
    not read  deploy keys (ruleset status-data-writer; Req 6.71, register row M36): GitHub answered 403 and asks for the permission administration=read
    ok        private vulnerability reporting (Req 9.2, register row M15): it is on
    ok        ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
    ok        bypass list of ruleset main_sec (.github/rulesets/main_sec.json; Req 9.8, register row M15): GitHub holds it as committed
    ok        ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
    ok        bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): GitHub holds it as committed
    ok        ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed
    ok        bypass list of ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): GitHub holds it as committed
    ok        public (release.public: true; Req 2.21): the repository is public
    ok        issues (Req 6.3: the rescan files each finding as an issue): they are on
    ok        the page's source (release.page: true; Req 6.61, register row M23): GitHub Actions
    not read  Dependabot alerts (Req 3.14): GitHub answered 403 and asks for the permission administration=read
    preflight: 14 ok, 0 missing, 6 not read
    ```

    The same day with a scratch copy of the policy file as the root, in which
    one more job of rescan.yml names an environment `drill-absent` that GitHub
    does not hold, with one secret. The run ended with 1; its three lines for
    that environment and its closing line:

    ```text
    missing   environment drill-absent (rescan.yml job drill): GitHub holds no environment of this name; create it at https://github.com/mm-weber/dhc-pipeline/settings/environments
    missing   rules of environment drill-absent (register rows M23 and M36): GitHub holds no environment of this name; create it at https://github.com/mm-weber/dhc-pipeline/settings/environments
    missing   secret DRILL_ABSENT_SECRET of environment drill-absent (rescan.yml job drill): GitHub holds no environment of this name; create it at https://github.com/mm-weber/dhc-pipeline/settings/environments
    preflight: 14 ok, 3 missing, 6 not read
    ```

    And with a scratch root whose copy of `status-data.json` lets a deploy
    key through, where GitHub's ruleset lets nobody. The run ended with 1; a
    copy whose ruleset `status-data-writer` lets no deploy key through gets
    this line for that ruleset:

    ```text
    missing   bypass list of ruleset status-data (.github/rulesets/status-data.json; Req 9.8, register row M15): committed DeployKey (always), live none; edit it at https://github.com/mm-weber/dhc-pipeline/settings/rules
    preflight: 13 ok, 1 missing, 6 not read
    ```

Not set by a person: the built-in `GITHUB_TOKEN`. Used for: ghcr push/pull,
issue filing, the rescan's read of the Dependabot alerts. Scope: Per-workflow
`permissions:` blocks: least privilege, declared per job; no workflow holds
`contents: write` (rescan.yml's "commit the status data" pushes with the deploy
key above, Req 6.71); rescan.yml holds `vulnerability-alerts: read` for the
actions alerts (documented by GitHub since 2026-04-23, review F14).

- **Branch protection:** require `build gate`, `e2e gate`, the `chart` gate,
  and both `validate` jobs (see
  [Branch protection](#branch-protection) for why the fan-ins exist).
- **Labels** (`cve`, `security`, `severity:*`) are created idempotently by
  the rescan — nothing to pre-create.
- **Renovate self-hosting notes:** postUpgradeTask commands must be
  allowlisted (`RENOVATE_ALLOWED_POST_UPGRADE_COMMANDS` already lists the two
  refresh scripts); the cron runs under a concurrency group so runs never
  overlap; the action runs the full Renovate image, which installs the Go
  version `go.mod` names for the `gomod` manager's tidy (review D4).
- **Forking:** the declared values live in `catalogue-policy.yaml` (the
  runner, each active definition's kind and proof of origin, the registry
  namespace, the active set, the verification
  identities and the provenance expectations that go with the releaser's
  identity, the clocks, the consumers, the transparency log's address and
  the four feed addresses); the rendered artifacts follow them by re-running
  `scripts/render-verification.sh` and `scripts/render-tracking.sh`. The
  two scanner database addresses are also one line each in `build.yml` and
  `rescan.yml`, which validate holds equal to `feeds` (Req 7.10). The runner
  works the same way: `runner` names the machine every job runs on, each
  job keeps its `runs-on:` line, and validate holds every line equal to it
  (Req 7.10). A fork on machines of its own edits `runner`, and validate
  names every job still on `ubuntu-latest` until its line follows; e2e's
  job keeps its own entry, `ubuntu-24.04`, until kind issue 3795 is lifted,
  and the jobs `conventions` and `one-image` of `validate.yml` keep theirs,
  `ubuntu-26.04`, for the Node version Renovate 45 asks for.
  A new catalogue starts from a seed: this tree without this catalogue's
  own past, under the new catalogue's two names. One command writes it
  into a directory that is not there yet:
  `scripts/seed-catalogue.sh <new directory> <owner>/<repository>
  <registry namespace> [root]` (Req 7.38 to 7.40; the script table in
  Part VI says what it writes and refuses). For example
  `scripts/seed-catalogue.sh ../images globex/images
  ghcr.io/globex/hardened`, run in this repository, writes `../images`
  and changes nothing here. What the seed holds:
  - One active definition, the first of `active_set`; the others are
    switched off, as `scripts/one-image-copy.sh off` writes them
    (Req 7.25).
  - Each record of past events as `records-and-fixtures.yaml` declares it
    (Req 7.36). Kept as written: the decisions under `docs/decisions/`,
    the research under `data/` and the spec under `.specs/`, for example.
    Left out: the triage decisions (`triage/vex/`, the exception files
    under `triage/accepted-risk/`), the track folders under
    `conductor/tracks/`, `tasks/` and `docs/archive/`. Started empty:
    `triage/LOG.md` with one entry that names this repository and the
    commit the seed was made of; `docs/live-evidence.md` with every row
    `unexercised`, a row that was exercised here naming the day;
    `triage/revocations.yaml` and the two track registries under
    `conductor/` with no entry.
  - An empty removed list (`removed: []` in `catalogue-policy.yaml`):
    the new catalogue has published nothing, so nothing has left it.
  - `release.provenance` at `required`, with the rule in
    `policies/verify-catalogue-images.yaml` and the step in the consumer
    recipe rendered to it: every digest the new catalogue releases
    carries provenance from the start, so its policy can demand it
    (Req 2.28, 9.19). This repository stands at `report`, because the
    digests it released before 2026-11-18 carry no provenance statement.
    The two other switches that say what a release promises,
    `release.fail_closed` and `consumers.gating`, start where they stand
    here, off: each one's comment in the policy file says why (RFC 0003,
    question 2).
  - Below each list that starts empty, one example of an entry, two for
    the revocation record, commented out and marked as made up (Req
    7.39).
  - Both new names in every file that repeats one: the command runs
    `scripts/rename-catalogue.sh` on the seed (Req 7.19). A link from a
    kept file to one the seed leaves out leads to that file in this
    repository at the seed's commit.
  - One commit on `main`, unsigned, by `seed-catalogue`. This
    repository's history is not in the seed.

  Measured on 2027-01-01 on this tree at commit 7ab3f6a4 with those two
  made-up names (LOG of that day): the seed stood after four seconds, 689
  tracked files in its one commit; one active definition, `hardened-app`,
  6 others switched off; of 21 records of past events 11 kept as written,
  5 started empty, 5 left out (334 files); 8 links to what was left out
  now lead to this repository. A seed of that seed, written by the seed's
  own copy of the command, holds each example once.
  The command refuses, with exit 2 and nothing written, a new directory
  that is already there or lies inside the root, a root that differs from
  its own commit (an edited file, or a file git neither tracks nor
  ignores), a record without a declared treatment, and a name the rename
  refuses, such as a namespace on another registry host (Req 7.40).
  What stays a person's, before the new catalogue's first release:
  1. The first commit. The seed's one commit is the command's own,
     unsigned, by `seed-catalogue`. A person takes it under their own
     name before the first push: `git commit --amend --reset-author
     --no-edit`, with `-S` where the new repository asks for signed
     commits. No base stands behind that commit, so the first push to
     main fails validate's comparison once with `validate: base unknown:
     the push event names no commit before it` (its row under
     [Troubleshooting](#troubleshooting) says how to compare by hand).
  2. The README and the security policy. Until task 35.4 the seed holds
     this repository's own `README.md` and `SECURITY.md`, and the
     command's closing line says so.
  3. The control digest. `verification.control` in the policy file names
     a digest this catalogue published; the new registry does not hold
     it. Until the new catalogue has released an image and names a
     digest of its own there, the daily admission proof fails by name:
     Kyverno's verdict for a digest or a repository the registry does not
     hold is `error`, and `scripts/verify-catalogue.sh` takes `fail`
     alone for a rejection (`control <image>: error (...); not a
     rejection`; measured with kyverno 1.18.2 and 1.20.0, LOG
     2027-01-01).
  4. The chart pins. The charts pin tags and digests that were published
     under the former namespace, and under the new one nothing is
     published yet. The e2e jobs that pull them fail until the new
     catalogue has released its images and the pins name its digests.
  5. Who reviews. A code owners file is never written; the rename's line
     says how many of its lines ask the former owner for review.
  6. What GitHub keeps: the secrets, rulesets and settings of the new
     repository. `scripts/preflight.sh` reads them and names what is
     missing (Req 7.21, 7.22).

  A fork that keeps this repository's history takes the new names with
  the rename alone, run once from a work tree with no uncommitted change:
  `scripts/rename-catalogue.sh <owner>/<repository> <registry namespace>`
  (Req 7.19). It writes both names to `catalogue-policy.yaml` and to
  every tracked file that repeats one: the `image:` lines, the rendered
  policies, the chart values, the Go module paths, and the two files that
  carry the namespace as literals, `renovate.json5`'s manager match
  strings and rules and the Kyverno fixture
  `policies/tests/resources.yaml` (register rows M21, M22). `git restore
  .` takes the run back. A line that holds a former name in a spelling
  the command does not write ends the run with 1, named by file and line
  (Req 7.20). The rename arrives as a pull request, and what the seed
  command does to the records stays that fork's to do by hand: an entry
  in the removed list for every pair the base published under the former
  namespace
  ([a published pair that leaves the tree](#a-published-pair-that-leaves-the-tree);
  `lint-removed.sh` names each one), the statements under `triage/vex/` and the exception files
  deleted in that same pull request (kept, each statement fails
  `lint-vex-product.sh`, Req 6.17; pointed at the new repositories, it
  fails `lint-vex-append.sh`; measured on 2026-12-26: 21 kept), and the
  provenance mode.
  Validate holds every definition's `image:` line to the namespace
  (`lint-definition-registry.sh`, Req 7.15), so one left behind fails by
  name on the pull request. It holds the policy file's own signer
  identities, builder identity and control digest and every definition's
  home address, bug-report address and source annotation to the two
  declared names too (`lint-catalogue-name.sh`, Req 7.18), so one of those
  left behind fails by file and line. The registry's host is not read from the
  file: the two logins and the e2e cluster's pull credentials name
  `ghcr.io` and pass GitHub's own token, so a move to another registry
  edits those three places with their credentials (register row M34), and
  both commands refuse a namespace on another host.

## Part VI: Reference

The first sections of this part say how a definition is built and what the
catalogue trusts: the anatomy of a DHI definition, the trust chain, the
builder contract per archetype and the trust boundary. The working notes that
stood beside them (spikes, BuildKit's internals, Actions as compile-time
macros) are archived in
[archive/concepts-working-notes.md](archive/concepts-working-notes.md).
Running example: the DHI catalog's
[netdata-agent-sd definition](https://github.com/docker-hardened-images/catalog/blob/main/image/netdata-agent-sd/alpine-3.23/0.yaml)
(local copy under `temp/catalog/`, gitignored), built during the ADR 0001 spike.

### Anatomy of a DHI definition

- `image` / `variant` / `tags`: identity; tags form a semver aliasing fan
  (`0-`, `0.2-`, `0.2.10-alpine3.23`) so consumers pick update granularity.
- `vars`: **the bump surface**: VERSION, semver splits, COMMIT_SHA, builder
  reference. Version state in named variables is what makes definitions
  mechanically updatable (Renovate rewrites exactly this block).
- `contents` (top level): the *runtime* image's package manifest:
  repositories in priority order (hardened `dhi.io/apk` first, public Alpine
  as fallback), the DHI signing key, and a deliberately tiny package list.
- `contents.builds[]`: build stages: declarative multi-stage builds.
  `uses:` pins a `-dev` catalog image by digest as the toolchain;
  `files:` acquires source (`git+https://…#tag` **plus commit checksum**:
  the tag is readable, the hash is the trust anchor); `caches:` are BuildKit
  cache mounts (module cache survives rebuilds).
- `pipeline`: ordered steps inside the stage; see
  [The frontend and its actions](#the-frontend-and-its-actions) below, and
  [Actions](archive/concepts-working-notes.md#actions-uses-are-compile-time-macros-not-github-actions)
  in the archived notes.
- `outputs`: the **only bridge** from build stage to runtime image
  (binary + SBOM, explicit uid/gid). Toolchain, sources, caches die with the
  stage. Multi-stage as an enforced contract, not a convention.
- `accounts` / `os-release` / `paths` / `entrypoint`: runtime config as
  data. `os-release` matters: scanners read it to select the advisory DB.

#### The variant taxonomy

One image family, several capability tiers per version:
**runtime** (deploy this: binary + deps + certs + nonroot 65532, no shell/pm/
compiler) · **`-dev`** (build with this: toolchain + shell, root, never
deployed; it's the `uses:` stage) · **`-compat`** (runtime + minimal shell
userland, for charts/entrypoints that need one; choosing it is a documented
decision, Req 4.5). Also `-fips`, `-helm`, `-source`. Rule: deploy the least
capable variant that works; write down why when you can't.

#### The frontend and its actions

A **frontend** is the compiler, and it ships *as a container image*. The
first line `# syntax=dhi.io/build:2-alpine3.23` is a shebang with a version
pin: BuildKit pulls that image and runs it, sandboxed, with **no network**,
to translate YAML into LLB, BuildKit's intermediate build language. The
Dockerfile is not special; its parser (`docker/dockerfile:1`) is just
another frontend.

An action (`uses: go/bump@v2`) borrows GitHub Actions' *syntax*, but a DHI
action is a **named, versioned template inside the frontend**,
macro-expanded at compile time into LLB nodes that run in the sandboxed
stage. Nothing is fetched, so there is nothing to checksum: the action's
implementation hash *is* the frontend image digest, and `@vN` is interface
versioning (which behavior contract), not supply-chain pinning. The residual
gap is the syntax line itself, a floating tag in the upstream catalog.
BuildKit accepts digests there, so **this repository's convention is to
digest-pin the `# syntax=` line too** (provenance records the resolved
digest either way; we pin it up front). The rule and its lint:
[CONVENTIONS.md, "Definitions"](CONVENTIONS.md#definitions-req-17-72-adr-0001).

### The trust chain: checksum → purl → SBOM → provenance → signature

- **Checksums are verified facts**, enforced at fetch time (mismatch fails
  the build), but the verification is an *event* that leaves no trace in the
  artifact by itself.
- **purl** (`pkg:golang/github.com/netdata/sd@0.2.10`) is a cross-ecosystem
  *coordinate*: the join key between SBOM entries and advisory databases.
  It is **not** mechanically linked to the source checksum: the checksum is
  integrity (machine-verified), the purl is identity (an authored claim).
  Consistency between them is editorial: `vars` feeds both, one bump PR
  moves both, review catches drift.
- **SBOMs are signed claims** about contents, bound to the image digest as an
  attestation subject. Accountable, but still assertions.
- **Provenance is what connects them**: an in-toto attestation (SLSA
  predicate) whose subject is the output digest and whose body records the
  builder, the invocation, and the **materials**: every input with its
  *resolved* digest (the frontend tag as resolved, the builder image, the git
  commit). It carries the ephemeral fetch-time facts forward into a durable
  record, a signed one where the build platform generates it (below). That
  enables: **audit** (SBOM claims vs provenance materials), **identity** (who
  signed, where it is signed), and **reproduction**: rebuild from
  the recorded inputs and compare digests. Reproducibility is what upgrades
  provenance from trusted claim to recomputable fact.
- **SLSA levels grade the bridge** (Build track, v1.2): provenance exists
  and is distributed, L1; it is generated and signed by a hosted build
  platform from the platform's own data, and consumers can check both, L2;
  the build is isolated so the job cannot forge it, L3. A local `--load`
  build carries BuildKit's unsigned, self-written provenance, which meets L1
  only once the image is pushed and the provenance travels with it. This
  repository's releases carried that and no more until 2026-11-18. Signing the image
  did not lift that, because a signature on the image says who published it
  and nothing about how it was built, and no verifier read the provenance.
  Since 2026-11-18 a release made while the provenance mode is not `off` also
  stores a statement that GitHub's provenance
  service generates from the job's signed identity token and signs under the
  release workflow's identity, and the release checks it before tagging: that
  is provenance of L2 grade. The level claimed stays L1 while the
  verification policy does not demand it (`release.provenance: report`); the
  successor claims L2 from its first release, where it does. L3 is out of
  scope (design Decision 15, option D; Non-Goals). `SECURITY.md`, "SLSA Build
  level", is the statement of record.

Verification, when images are in a registry: the README's recipe verifies
the signed provenance statement (`cosign verify-attestation --type
slsaprovenance1`, then the five expectations with jq). BuildKit's own
provenance is read with `docker buildx imagetools inspect <ref>` (the
attestation manifests inside the index) or `docker scout attest list <ref>`;
it is unsigned, so there is nothing to verify it against.

### The builder contract per archetype

Req 1.17, the seam design Decision 11 declared and did not build: what the
build backend takes in and what it must hand out, so that everything after
it (scan gate, rescan, publish-on-change, VEX compilation, charts, status)
depends on the outputs, and on the five parts of the definition named at the
end of this section, and a fork can swap the backend without touching a
downstream plane. Today the backend is the `dhi.io/build`
frontend for both archetypes; the declared alternative is apko plus Wolfi
through the same contract.

**Input: one definition directory.** `image/<name>/` holds `image.yaml` in
the backend's native syntax and nothing the build reads from elsewhere.
Every plane that touches an image reads that directory: the build compiles
it, the frontend being the authoritative validator; Renovate rewrites its
`vars:` block and source url and the refresh tooling regenerates the derived
fields; the lints read its pins and its `# authenticity:` marker; the
active set names it by directory (Req 1.13). A variant that must be built
(`-compat`) is one more directory under the same contract, byte-equal in
source to its runtime sibling plus a package, publishing to the sibling's
repository as a tag suffix.

**Outputs, identical for every archetype.**

1. *An image pushed by digest* to the declared registry namespace: an index
   with one platform manifest per declared platform, pushed by digest only
   and tagged last, after the release-time scan, the signature and the
   attestations exist (Req 2.7 to 2.9). BuildKit provenance is attached at
   the push, as attestation manifests inside the index (Req 2.2).
2. *Per-platform SBOM material carrying package pull checksums*: for every
   platform manifest, an SPDX and a CycloneDX SBOM generated from the pushed
   digest and attested to it, the CycloneDX one carrying each apk package's
   pull checksum (syft's `pullChecksum` property, which the SPDX output
   drops). That checksum is what makes the resolved package set a fact
   rather than a name list: the publish-on-change comparison canonicalises
   type, name, version and checksum per platform manifest (Req 1.9, 2.15),
   so a package republished under an unchanged version still moves the set.

**What differs per archetype is the input's source stanza, and only that.**

| Archetype | Source stanza | Authenticity class | Refresh on a bump |
|---|---|---|---|
| compile-from-source (hardened-app, cert-manager, valkey) | `files: url: git+https://…#<tag>` with the commit `checksum:` beside it, built in a build stage whose toolchain is a digest-pinned `-dev` image (`uses:`, the Go ones) or toolchain packages from the pinned repositories (valkey) | `signed-tag` or `signed-commit`, GitHub's verification statement | `refresh-definition.sh` regenerates the checksum and every version-derived field |
| tarball-repackage (grafana) | `files: url: https://<vendor>/…<version>…tar.gz` with per-architecture sha256 pins in `vars:`, verified by an in-pipeline `sha256sum -c` step | `cross-origin-checksum`, the publisher's version statement and the object store's sidecar agreeing | `refresh-grafana.sh` re-pins both checksums from two origins |

**Downstream reads the outputs, and five parts of the definition.** The
scan gate and the rescan scan the pushed digest's platform manifests; the
comparator reads the CycloneDX attestations; the VEX compiler stamps the
digest and its platform digests; the charts pin the digest; the admission
proof verifies the signature and attestations; the status planes read what
is attested. Beside those outputs, these steps take something from the
definition itself after the build:

- *The directory name*: the scan (`scan-image.sh`) and the VEX compiler
  (`compile-vex.sh`) take the image's exceptions from
  `triage/accepted-risk/<name>.yaml`, and the catalogue page lists each
  definition by it. The rescan reads it back for each digest it scans
  (`definition-of.sh`), from each platform manifest's BuildKit provenance
  statement, whose `vcs:localdir:dockerfile` must be `image/<name>`, and
  never from the repository's name, since two definitions can publish to
  one repository. It then holds that definition's `image:` to the
  repository the digest came from.
- *`image:`*: the VEX compiler names its products after the repository's
  last segment, so `image/valkey-compat/` stamps `valkey`, the repository
  it publishes to; the rescan takes its repositories from it
  (`enumerate-catalogue.sh`, `check-visibility.sh`,
  `check-inactive-digests.sh`). `check-removed.sh` takes its repositories
  from `catalogue-policy.yaml`'s `removed:` list instead, and reads
  `image:` only to leave out a removed repository that a current
  definition still publishes to.
- *`tags:`*: the release's last step (`apply-tags.sh`) applies the tags
  `build.yml`'s step `meta` read before the build, beside `image:` and
  `platforms:` (where to push, what to build); the rescan's enumeration
  marks a published tag supported or superseded by them, and the daily
  check of an inactive definition (`check-inactive-digests.sh`, Req 1.15)
  holds each tag it declares to the digest of the last published status.
- *`vars.VERSION`*: since #531 the start before publishing (`smoke.sh`,
  Req 5.11, 5.12) puts it into the text the image must print. Drill #532's
  build run 49546415837 failed with "did not print 'hardened-app 0.1.1
  listening on :9090'", the 0.1.1 read from hardened-app's definition.
- *The source stanza*: the rescan's daily re-check of authenticity
  (`check-authenticity.sh`, Req 3.10) reads the `# authenticity:` marker
  and, by class, the `git+https://…#<tag>` source with its commit
  `checksum:`, or the tarball `url:` template with its per-architecture
  sha256 pins and `SEMVER_VERSION`.

That is the whole seam: a backend that produces these two outputs from that
one input, keeps these five parts readable where these readers look for
them, and writes the provenance field the rescan reads the directory name
from (for each platform manifest, a SLSA provenance statement in the
index's attestation manifests whose `vcs:localdir:dockerfile` is
`image/<name>`; BuildKit writes it today) is a drop-in, and the
trust-boundary table below names the declared alternative per row. Without
that field the rescan cannot tell which definition built a digest: it
records each of the digest's platform manifests as unscanned and fails the
run.

### Trust boundary: who owns what, and where the seams are

Every component the catalogue depends on, with its owner class (Req 9.15):
**substrate-inherited** (Docker Hardened Images), **upstream-inherited** with
the authenticity class or pin that stands behind it, or **own**. The last
column is the seam the framing addendum declared and deliberately did not
build (design Decision 11): a fork changes the row, the operating model
stays. `SECURITY.md` links here; the per-definition classes are also stated
there.

| Component | Owner class | Authenticity or pin | Declared seam alternative |
|---|---|---|---|
| Build frontend `dhi.io/build` | substrate-inherited | digest-pinned `# syntax=` line; docker datasource, bumps reviewed by hand | apko plus Wolfi, the documented backend a fork targets; [the builder contract per archetype](#the-builder-contract-per-archetype) (Req 1.17: definition directory in, image by digest plus SBOM material out) is the seam |
| Builder images `dhi.io/golang:*-dev` | substrate-inherited | digest-pinned `uses:`; reviewed by hand | Wolfi toolchain images through [the same contract](#the-builder-contract-per-archetype) |
| Package repositories `dhi.io/apk/<distro>/<release>/main` and their keyring | substrate-inherited | `/main` lines only, enforced by `lint-pins.sh`; packages float by design (Req 1.9), the resolved set is recorded per digest in the attested SBOMs | Wolfi apk repositories; the `dhi.io` login the build step needs is an adoption constraint, stated, not hidden |
| Runtime base layers (baselayout, certificates, libc) | substrate-inherited | from the repositories above; rebuilt daily, published unless proven equal (Req 2.14 to 2.16) | comes with the backend |
| cert-manager sources (controller, webhook, cainjector) | upstream-inherited, `signed-tag` | GitHub's verification statement for the annotated tag, at bump time and daily | none needed; the class is per definition |
| valkey sources (runtime and compat) | upstream-inherited, `signed-commit` | GitHub's verification statement for the commit the tag points at, at bump time and daily | none needed |
| hardened-app source (the owner's own upstream) | upstream-inherited, `signed-commit` | the same, since v0.1.1 | none needed |
| grafana tarball | upstream-inherited, `cross-origin-checksum` | grafana.com versions API and dl.grafana.com sidecars agree per architecture, at bump time, PR time and daily; no upstream signature exists | the `.deb` route for a cryptographic anchor (ADR 0002); the definition ships as a reference behind the active-set switch |
| Upstream charts (jetstack cert-manager, grafana community, valkey project) | upstream-inherited, none declared | exact version pinned in `chart.yaml`, tracked by the helm datasource, never automerged; templates never edited | a fork's chart source; the overlay is the only delta |
| Definitions, overlays, Kyverno policies, triage records (VEX, exceptions, LOG), scripts, workflows, the rescan tool, tests | own | git history under the committed ruleset; every change a pull request | the operating model is the product; forks change declared values in `catalogue-policy.yaml` |
| Trivy (authoritative scanner and VEX consumer) | upstream-inherited, exact version plus recorded sha256 (Req 7.5) | the PR gate and the rescan | Grype as the measured second consumer and the daily consumer smoke test as migration insurance (task 13.4); a fork flips the authoritative consumer in the policy file |
| Grype, syft, kind, kyverno, helm, ct, crane, cosign, vexctl, lychee (CI tools of `scripts/install-scanners.sh` and `scripts/install-tool.sh`) | upstream-inherited, exact version plus a sha256 recorded in the script (Req 7.5, 7.6) | each download is checked against that sha256 before it is installed; a Renovate custom manager bumps the version, the checksum half is human (a bump without it fails). Example: `install-tool.sh lychee` refuses an archive whose sha256 differs from the one recorded beside `LYCHEE_VERSION` | each is a rendering of a declared value: cosign to notation and Kyverno to policy-controller are declared renderings, not built |
| Go toolchain (`toolchain` line of `test/go.mod` and `triage/rescan/go.mod`) and govulncheck | upstream-inherited, exact version, checked against the Go checksum database (Req 7.5; review F30, F84) | `actions/setup-go` installs only a bootstrap Go at the module's `go` line from its own download, which nothing here checks, and it writes `GOTOOLCHAIN=local` to `GITHUB_ENV` (setup-go v7.0.0 `src/main.ts:190-195`, read 2026-12-03), which overrides the job's `GOTOOLCHAIN` for every later step. So each Go job writes `GOTOOLCHAIN=go1.x.y` back in the step right after setup-go; `lint-pins.sh` requires that step and holds it, and the job's `GOTOOLCHAIN`, equal to the `toolchain` line. The go command then fetches that toolchain through the module proxy, verified by sum.golang.org, and a step fails unless `go version` names it. Example: `toolchain go1.26.11` in `test/go.mod`, `GOTOOLCHAIN: go1.26.11` on the go-unit job of `validate.yml` and its step `echo "GOTOOLCHAIN=go1.26.11" >> "$GITHUB_ENV"`; Renovate moves all three in one pull request (the toolchain group). govulncheck is `go install golang.org/x/vuln/cmd/govulncheck@v1.6.0`, the module checked against the same database, but it is NOT covered by the toolchain switch: its step in `build.yml` (the release job's pull-request leg, around `build.yml:830`) has no setup-go and no `GOTOOLCHAIN`, so it compiles and runs on the Go preinstalled on the `ubuntu-latest` runner, a version this repository neither names nor checks. The two jobs of `build.yml` that read a published manifest (Req 6.73) do set up Go, as `rescan.yml` does, at the `triage/rescan/go.mod` toolchain, and install govulncheck at the same pin under the same marker; the fixture test holds the three pins to one version | none needed; another toolchain source would need its own checksum |
| GNU binutils of the runner image: `objcopy` and `readelf` (the build's govulncheck step) | runner-provided, not pinned (the ubuntu-24.04 image's package) | `readelf -s` tells a binary that keeps `go:func.*` from one that does not; `objcopy --add-symbol` gives that one symbol back to a copy of a stripped binary, never to the image. A wrong result shows as a refusal or a broken binary at the evidence gate, never as an answer: the address comes from `gofunc-address`, which a symbol table, where there is one, confirms (ADR 0007) | none; the runner image |
| Validator npm tree: renovate, json5 and their dependencies (about 600 packages, `test/renovate/package.json`) | upstream-inherited, exact versions in `test/renovate/package-lock.json` (Req 7.5; review F29) | `npm ci --ignore-scripts` installs every package at its locked version and checks its sha512 from the lockfile, then `npm audit signatures` fails on an invalid npm registry signature and verifies the provenance attestations present (renovate carries one, json5 2.2.3 none). Renovate's npm manager rewrites the lockfile in the bump's pull request. Example: renovate 41.173.1 and json5 2.2.3 | the bot image below holds the same renovate version |
| CI Python packages: yamllint, yamale, pathspec, PyYAML (`.github/requirements-ci.txt`) | upstream-inherited, exact version plus sha256 hashes recorded in the file (Req 7.5) | `scripts/setup-tools.sh`, the step right after the checkout of each amd64 job that runs this repository's scripts (Req 7.43, 7.44), installs them into a fresh Python environment that later steps use first. It takes ready-made packages only and refuses an artifact whose hash is not listed, any package not listed, and a PyYAML imported from outside that environment, so the dependencies of yamllint and yamale are pinned too; Renovate's pypi datasource bumps the version, the hash refresh is human. Example: `yamllint==1.38.0` with two `--hash=sha256:` lines. Python itself, jq and yq are not pinned yet: they still come from GitHub's machine, until task 37.3 (jq, yq) and task 37.4 (Python) | none needed |
| Images the Actions run: BuildKit `moby/buildkit` (runs every release build), binfmt `tonistiigi/binfmt` (registers the arm64 emulator), the Renovate bot `ghcr.io/renovatebot/renovate` | upstream-inherited, version plus digest (Req 7.5; review F30) | by tag and digest in the workflow, held by `lint-pins.sh`: `driver-opts: image=moby/buildkit:v0.35.1@sha256:baf6138e…` of `setup-buildx-action` and `image: tonistiigi/binfmt:qemu-v10.2.3@sha256:400a4873…` of `setup-qemu-action` in `build.yml`, `renovate-version: 45.57.0@sha256:bd340e80…` in `renovate.yml`, whose version must equal the renovate of the validator lockfile; unpinned, the actions pull moving tags. Renovate custom managers bump each after three days, the bot image dated on Docker Hub as `renovate/renovate` (the same index digest as ghcr.io for 41.173.1) | none needed; a fork's own mirror by digest |
| Test scaffolding images: the HTTP probe `ghcr.io/curl/curl-container/curl-multi` (`PROBE_IMAGE` of `e2e.yml`, loaded into kind for the e2e probe) and the throwaway local registry `registry` (`registry:2`, started by `docker run` in `build.yml`'s pull-request leg so the scanned image gets a digest VEX can match) | upstream-inherited, version plus digest (Req 7.5; review D4) | by tag and digest where declared, not held by `lint-pins.sh`: `PROBE_IMAGE: ghcr.io/curl/curl-container/curl-multi:8.11.1@sha256:2db4e6a8…` (the probe-image Renovate custom manager bumps it, reviewed, never automerged) and `registry:2@sha256:a3d8aaa6…` on the `docker run` line (no Renovate manager reads a run line; bumped by hand). Neither is shipped; both run only on the CI runner | none needed; a fork's own mirror by digest |
| Actions run as workflow steps: `actions/checkout`, `actions/setup-go`, `actions/upload-artifact`, `actions/download-artifact`, `actions/upload-pages-artifact`, `actions/deploy-pages`, `docker/setup-qemu-action`, `docker/setup-buildx-action`, `docker/login-action`, `docker/build-push-action`, `renovatebot/github-action`, `actions/create-github-app-token` | upstream-inherited, pinned by full commit SHA (Req 7.5, 7.6) | `uses: owner/repo@<40 hex> # vX.Y.Z`; Renovate's github-actions manager bumps them after a three-day wait, reviewed, never automerged; an alert on one becomes an issue filed by the daily rescan (review F14). Example: `actions/checkout@9c091bb1… # v7.0.0` | none needed; a fork pins its own SHAs |
| CISA KEV feed (`cisa-kev`): the list of vulnerabilities known to be exploited | upstream-inherited, service (CISA), HTTPS only, no signature | fetched fresh with `curl -fsSL --max-time 60` from `triage.kev_feed` by each pull request's scan gate and once per rescan; trusted to decide which exceptions get the 14-day KEV ceiling and the KEV cell of each issue. Failure: an unreachable feed fails the gate (Req 6.59) and the rescan (Req 6.60) by name, and the rescan then builds no issue set and no status; a file that parses but is not the catalogue (no non-empty `vulnerabilities` list, or a `count` that differs from its length) is refused by `check-exceptions.sh` and the Go reader `ParseKEV` (review F26). Stale: the KEV cell of every open issue is re-read daily (review F19). Example: the drill run 40024066594 failed by name on the unresolvable `kev-outage` address | another KEV source at `triage.kev_feed`; the drills substitute one for a run (`triage.drills`) |
| FIRST EPSS API (`first-epss`): exploit probability scores | upstream-inherited, service (FIRST.org), HTTPS only, no signature | one bulk request per rescan through `scripts/epss-lookup.sh` (three retries, time-bounded); informational, it gates nothing. Failure: no answer, or an answer that is not a JSON object with a `data` list or is cut by the page size, counts as failed: the day's issues are filed with `EPSS: unavailable (lookup failed on <date>)`, the run warns, and a later run fills the cell in on the open issue (review F18). The address is the declared one, `feeds.first-epss`, which the script reads from the policy file; without it the script ends with exit 2 and the enrich step fails by name (Req 7.13) | another EPSS source at `feeds.first-epss` |
| Trivy vulnerability database (`trivy-db`, `ghcr.io/aquasecurity/trivy-db:2`) | upstream-inherited, Aqua Security; an OCI artifact by tag, no digest (it is rebuilt several times a day by design; the scanner version is the pin) | pulled by trivy on each fresh runner from the one repository `TRIVY_DB_REPOSITORY` declares in `build.yml` and `rescan.yml`, not trivy's default pair with `mirror.gcr.io` first; the address's home is `feeds.trivy-db`, and `lint-workflow-policy.sh` fails validate when either workflow line differs from it (Req 7.10); trusted to decide what is a known vulnerability in both scan arms. Its origin and `UpdatedAt` are written into every attested vuln predicate (`scripts/fill-scanner-db.sh`, Req 6.55), so a consumer sees which database matched. Failure: trivy exits non-zero and `scan-image.sh` refuses by name: the gate fails, and the rescan counts the manifest unscanned and fails the run at its last step (review F9) | Grype's database below, through the declared second consumer; a mirror at `feeds.trivy-db` and the two workflow lines |
| Grype vulnerability database (`grype-db`) | upstream-inherited, Anchore; HTTPS, grype's default `https://grype.anchore.io/databases`, which `build.yml` and `rescan.yml` tell grype as `GRYPE_DB_UPDATE_URL` from `feeds.grype-db` (held equal like Trivy's line, Req 7.10) | downloaded by grype on each fresh runner; by its defaults grype checks the database against its known hash on every start and refuses a database built more than 120 hours ago (read with `grype config`, grype 0.116.0 locally, 0.120.1 in CI); trusted only for the second opinion and the VEX portability block. Failure: the rescan's second opinion warns and goes on; in the pull request leg the portability block reports grype as not measured, and the second-opinion step, which runs only when Trivy found a CRITICAL, fails the job. If a later grype moves its default address, the declared one keeps the old address until `feeds.grype-db` is edited | a mirror at `feeds.grype-db` and the two workflow lines; informational |
| Sigstore public-good instance (Fulcio, Rekor) | upstream-inherited, service | identities pinned in the verification policy; keyless signing. The log's address is declared as `verification.rekor`: the rendered admission policy names it for every attestor, and `reattest.sh` asks it whether a replaced entry is still retained (Req 7.13). cosign's own calls name no log and use cosign's default | a private Sigstore or a key with notation; the transparency-log disclosure fact changes with it. `verification.rekor` alone does not move cosign: a private instance is a trust root, a certificate authority and a log together, and cosign is set up for it separately |
| GitHub: Actions (builds, OIDC identities), the provenance service (`actions/attest-build-provenance`, the SLSA provenance statement of each release), GHCR (registry), Issues (lifecycle, status), Pages (the catalogue page, an artifact deployment), rulesets (governance) | upstream-inherited, platform coupling accepted deliberately | owner, repository and registry names are declared values (Req 1.13 to 1.19); the OIDC issuer is pinned; the provenance action pinned by commit, its statement held against the five declared expectations (Req 2.27, 2.28) | another forge with OIDC, a registry and an issue tracker; the coupling is listed, not abstracted. For provenance: on another forge, signing the build backend's own provenance per platform manifest (design Decision 15, option A); for Build L3 on GitHub, an isolated reusable workflow (option D); neither is built |

### Scripts

Every script has a sibling `_test.sh` run by validate, which checks it both
ways (a script without a suite, a suite without a live step). Headers are
documentation — each states what it enforces and why it exists.

| Script | Invocation | Role |
|--------|------------|------|
| `lint-pins.sh` | `[root]` | Digest pins everywhere (64-hex, anchored): `image:`, `base:`, and a definition's every `uses:` (the action form `go/build@v1` exempt) and image reference or `*_REFERENCE`/`*_IMAGE` var in `vars:`, read as YAML, flow style included; `git+` sources at a version ref with a 40-hex commit `checksum:` in the same entry; a tarball url naming `${target.arch}` with both 64-hex pins in `vars:`, amd64 first, each checked by a `sha256sum -c` step on the download, whose `path:` is required; `dhi.io` repositories on `/main` in either style, the host in any case or with a port; no floating tags, a definition's `# syntax=` line naming `dhi.io/build` and no other frontend (finding F40), definition version-coherence, variant source parity (Req 1.2, 1.3, 1.6, 1.12; review F5, F6, F7); in the workflows (`*.yml` and `*.yaml`), each file exactly one YAML document (one that is not, as two documents or a YAML error, fails by name and line), an npm tree only through `npm ci` beside a `package-lock.json` and followed by `npm audit signatures` in that directory (the step's, the job's or the workflow's `defaults.run.working-directory`, or a leading `cd <dir> &&` of the same line), as the bare command or as a call of the repository's own `scripts/npm-audit-signatures.sh <dir>`, which counts for the directory it names when its path and its directory are written out with no variable in either, any other npm subcommand (`npm install`, `npm --prefix dir i x`, one continued over a backslash line break) and any yarn, pnpm, npx, bunx or corepack refused, text after a `#` not read as a command, and the audit refused when it cannot fail the job (an or-list such as `npm audit signatures` followed by `true`, `continue-on-error` on its step, or `set +e` before it), `setup-buildx-action` and `setup-qemu-action` only with a BuildKit and a binfmt image by digest, a `toolchain` line in every go.mod, the step right after each setup-go writing `GOTOOLCHAIN=go1.x.y` to `GITHUB_ENV` equal to that line (setup-go writes `GOTOOLCHAIN=local` there), any `GOTOOLCHAIN` env key or later write equal to it too, and setup-go's `go-version` equal to the `go` line, and `renovatebot/github-action` only with `renovate-version: <version>@sha256:<64 hex>` at the renovate version of `test/renovate/package-lock.json` (Req 7.5; review F29, F30); and since review F28 (Req 7.4): alpine-only definitions (an allowlist: every `repositories:` entry holds `/alpine/v<M>.<m>/`, all of one definition the same release, so `https://dhi.io/deb/bookworm/main` fails; an `os-release:` id other than alpine in any case, or a `base:` naming a debian, ubuntu, wolfi or distroless image, fails by line, ADR 0001), the full release tag shape (every `tags:` entry is `<VERSION without v>-alpine<M>.<m>[-dev\|-compat]` or its major or major.minor alias, the release the one `repositories:` names, the suffix the `variant:`; exactly three of them, in the order major, major.minor, full, finding F44; with no `vars: VERSION` every tag fails, and a `variant:` other than runtime, dev or compat fails by its line), the ldflags version stamp (`-X <path>.<var>=<value>` in a list or one string, items joined so a split `-X` is read, `-Xpkg.var=` and quotes accepted, read only when the var is `version`, `Version` or `AppVersion`) and every top-level annotation key whose last dotted part is `version` stating `vars: VERSION`, and an adapted chart directory (a lowercase `chart.yaml` and no Helm `Chart.yaml`) holding only `chart.yaml`, `README.md` and `config/values-hardened.yaml`, no symlink and no dotfile, with a non-empty `upstream:` pin. Each such `go-version` line ends with a comment naming its go.mod, `go-version: '1.26.0' # go line of test/go.mod`; the go.mod is worked out from the job, and a missing or wrong comment, or one on any other line, fails by file and line (Req 3.20) |
| `lint-vex-product.sh` | `[root]` | VEX product identity + status/version rules (Req 6.17, 6.19, 6.20, 6.39). `under_investigation` only as a correction: the identical product @id and subcomponents as a claim in a top-level `triage/vex/*.json`, strictly later by both statements' own timestamps, with `status_notes` and without justification, impact or action statement. A file with a control character in an identifier is refused whole. A version must have the form of a tag; whether it is published is asked of a new claim only, by `lint-vex-append.sh` |
| `lint-accepted-risk.sh` | `[root]` | Exception fields incl. `decided_at`, the policy's largest ceiling from the decision date, per-binary paths, one id never twice on one binary nor twice with one statement (Req 6.25), no stray ignore files; doubles as the expiry reporter (Req 6.7, 6.10–6.12). `decided_at` and `expired_at` are plain `YYYY-MM-DD` dates: a value with a time of day is refused by name. `expired_at` is the first day without coverage: the lint warns on the 14 days before it and fails from that day on. Today is `DHC_TODAY` (the test seam) or the UTC day of the wall clock; a `DHC_TODAY` that is not a plain date is refused with exit 2. Three outcomes (finding F20): exit 0, no violation; exit 1, at least one; both close with the line `lint-accepted-risk: N exception(s) checked`. Exit 2, the lint could not evaluate the lane (a policy value missing or malformed, PyYAML not importable, an exceptions file it cannot read): the cause is named and no closing line is printed. Example: with `expiry_warning` removed from `catalogue-policy.yaml` it prints `::error::triage-policy: expiry_warning is missing (catalogue-policy.yaml triage section, Req 6.49)` and exits 2 |
| `triage-policy.sh` | `<root> <query>` | The one reader of the policy's `triage` section: aperture, ceilings, KEV ceiling, warning window, the age an attested scan report is signed again at (`report_max_age`, 7 days here; query `report-max-age`; `0d` signs on every rescan; Req 6.42), the most undecided findings the status issue lists (`status_issue_findings`, 20 here; query `issue-findings`; Req 6.66), the most evidence lines a comment on a closed or reopened cve issue shows (`comment_evidence_lines`, 10 here; query `comment-evidence-lines`; Req 6.72), the branch that holds the status data (`status_branch`, `status-data` here, refused when it is `main`; query `status-branch`; Req 6.47), feed URL, the support statement; refuses a section with holes (Req 6.49) |
| `check-exceptions.sh` | `gate <root> <image> <trivy.json> <kev.json>` / `rescan <root> <reports-dir> <kev.json> <compile-reports-dir>` | Exception ceilings tiered by the finding's severity and KEV status; no KEV set is a refusal, never a pass: a missing or unparseable file, and a file that parses but is not the catalogue (its `vulnerabilities` must be a non-empty list and the feed's `count` must equal the list's length; the Go reader `ParseKEV` holds the same rule), exit 2 (Req 6.50, 6.51, 6.59, 6.60). An `expired_at` that is present but not a plain `YYYY-MM-DD` date is a breach by name in both modes, never a skipped entry. "Unexpired" in rescan mode means today is before `expired_at`, judged against `DHC_TODAY` (the test seam) or the UTC day of the wall clock; a `DHC_TODAY` that is not a plain date is refused with exit 2. In rescan mode the reports read for an exception file `<definition>.yaml` are those of the digests compiled under that definition (finding F25): the report file name carries the repository's short name, which two definitions can share, so the script reads the field `image` of each compile report `<name>__<12 hex>.report.json` in the fourth argument's directory and takes that digest's `<name>__<12 hex>__<platform>.json` reports. The pairing fails closed: a compile report it cannot read or that names no definition in `image`, and a `*.json` in the reports directory that no compile report claims by its `<name>__<12 hex>` stem, are each an error by name and end the run with exit 1 after the tiers are printed, because those findings would be tiered against nothing. A scan report of an exception file's definition that cannot be read, or is JSON but not an object, ends the run the same way, by name and with a count line of its own, because its findings would be missing from the tiers (rescan mode only: the gate skips a report that is not readable JSON, and stops with an uncaught error on one that is not an object). An exception file whose definition no compile report names gets one warning line and its exceptions are held to the largest applicable ceiling |
| `compile-vex.sh` | `<src> <out> <definition> <digest> [tag…]` | Render VEX source per build: stamp digest, drop out-of-scope, record every drop via `COMPILE_VEX_REPORT` (Req 6.28 to 6.30, 6.32). With scan reports it measures exceptions against the UTC day of the newest report, found by time and not by text (an exception is expired when that day is its `expired_at` or later), and refuses a report without a `CreatedAt` that reads as a time instead of taking the wall clock; an exception whose `decided_at` or `expired_at` is not a plain `YYYY-MM-DD` date is refused before a document is written; the document's timestamp is the newest statement's, found by time and written in UTC to the second |
| `definition-lib.sh` | *sourced* | The one directory-↔-published-name mapping, the active set, each chart's `deploys:` and `probe:`, and the proofs declaration (`proof_entries`, `proof_of`) and the removed list (`removed_pairs`, `removed_upstream` for the entries marked `served_by: upstream`, and `removed_unpublished` for the repositories of the list that no definition in the tree publishes to, which the rescan's status step hands to the status tool, Req 6.68); every consumer goes through it. `push_selection` is the one statement of what a push to main picks: it reads changed paths on stdin and prints `<name>\t<path>` for each path that picks definition `<name>`, today `image/<name>/image.yaml` alone (`image/valkey/image.yaml` gives `valkey`; `image/valkey/Dockerfile`, `docs/user-manual.md` and `.github/workflows/build.yml` give nothing). build.yml's job "affected definitions" takes the names from it on a push, and `apply-tags.sh` asks it whether a newer commit on main changes the definition it tags (Req 2.34), so the two cannot disagree; the active set filters the job's picks afterwards and is not read there |
| `sync-go-version.sh` | `<module-dir>` | postUpgradeTask of a `gomod` update: moves the `go-version` of the module's workflow steps to the `go` line of its go.mod (Req 3.20). It finds them by the comment at the end of the line, `# go line of test/go.mod`, which `lint-pins.sh` holds right; a new setup-go step gets that comment by hand, and the lint names the line to write. Shell only, since the bot image has no Python since Renovate 45. Renovate runs it after a `gomod` update; a person can run it as `scripts/sync-go-version.sh test`. Exit 0 lines written or already equal; 1 a `go-version` that is no plain version, or no line that names the module (nothing written); 2 usage: no argument, no go.mod or no `go` line |
| `refresh-definition.sh` | `<dir>` | postUpgradeTask, from-source archetype: recompute checksum/vars/tags/ldflags from the bumped ref |
| `refresh-grafana.sh` | `<dir>` | postUpgradeTask, repackage archetype: three-source build-id resolution, per-arch sha re-pin, existence-gated (ADR 0002) |
| `verify-arch-pins.sh` | `<dir>` | Fetch + verify every per-arch pin against upstream's actual bytes (Req 1.3); a `cross-origin-checksum` definition with no per-arch url and pin fails by name instead of "nothing to verify" (review F6) |
| `install-scanners.sh` | `[destdir]`, or `--url <grype\|trivy> <version>` | trivy + grype, exact version + recorded sha256, both verified before either installs (Req 7.5). `--url` prints the address of that version's file and stops: nothing is downloaded or installed |
| `install-tool.sh` | `<kind\|kyverno\|helm\|ct\|syft\|crane\|vexctl\|cosign\|lychee> [destdir]`, or `--url <tool> <version>` | One pinned, verified tool per call (deliberate sibling, not a generalisation). `--url` prints the address of that version's file and stops: nothing is downloaded or installed |
| `setup-tools.sh` | `[root]`; `RUNNER_TEMP` and `GITHUB_PATH` from the environment | The pinned Python packages of `.github/requirements-ci.txt`, installed into a fresh environment, `$RUNNER_TEMP/tools-python`, that comes first on the path of every later step. Ready-made packages only, each checked against its recorded sha256; a PyYAML imported from elsewhere, as through `PYTHONPATH`, fails the step. Its last line names the PyYAML version and file (Req 7.43, 7.5). `lint-workflow-policy.sh` fails a job that lacks the step (Req 7.44) |
| `check-pin.sh` | `[--trusted-root <file>] <tool> <version>` | Prints the sha256 of a pinned tool's file at that version beside the checksum its publisher states, checks the publisher's signature where there is one, and ends with the line to record ([how to](#recording-a-tools-checksum); Req 7.32 to 7.34). Exit 0: the file agrees with the statement (a tool whose publisher states no checksum also exits 0, with no line to record). Exit 1: it does not, or cosign or gpg refuses the signature. Exit 2: something could not be read or checked (file, statement, signature or signers' keys; no entry for the file; `cosign` or `gpg` missing), or the arguments or the tool's row in its publishers table are wrong. No line to record on exit 1 or 2. Changes no file: downloads go to a temporary directory that is removed |
| `smoke.sh` | `<root> <definition> <image reference> <platform>` | The start every image of an active definition is put through once before it is published (Req 5.11, 5.12), called by `build.yml` on a pull request's linux/amd64 image and on every platform of a release: the check read from `smoke:` in `catalogue-policy.yaml` through `smoke_check` of `definition-lib.sh`, `${VERSION}` in its text replaced by the definition's `vars.VERSION`; the image started detached with no network, a read-only root filesystem and every capability dropped, under its own entrypoint unless the check names one; its output read until the text appears, the container stops or `SMOKE_LIMIT` seconds pass (60 when unset); the exit code not judged; the container removed whatever happened. Exit 0 with one `::notice title=smoke::` line quoting the output line that holds the text; exit 1 with one `::error title=smoke::` line naming the definition, the platform and the text expected, the container's output under it, each line behind `\| ` so none opens a workflow command (its first 10 and last 10 lines when it has more than 20); exit 2 for a usage error, a check `smoke_check` refuses, or an `image.yaml` without `vars.VERSION` |
| `scan-image.sh` | `<ref> <definition> <vex-dir> <out.json> [--remote] [--platform P]` | The one Trivy invocation both arms call: compiled VEX + accepted-risk file and no suppression file or policy of Trivy's own (`--config ''`, `--ignore-policy ''`, an empty `--ignorefile` for a definition without exceptions; Req 6.70), `--show-suppressed`, refuses on a failed scan or a missing report (Req 2.8, 2.26) |
| `convert-vuln-report.sh` | `<report.json> <out.json> [root]` | The one conversion of a scan report into the image's `cosign-vuln` attestation, for the release and the daily re-attestation: `trivy convert` with `--config ''`, `--ignorefile ''`, `--ignore-policy ''` and the policy's severities read from `root`, after `trivy-env-check.sh` (Req 6.70) |
| `fill-scanner-db.sh` | `<predicate.json>`; `TRIVY_DB_REPOSITORY` from the environment | The vulnerability database's origin and timestamp written into a `cosign-vuln` predicate right after its conversion, for the release (`build.yml`) and the daily re-attestation (`reattest.sh`): `trivy convert` leaves `scanner.db.uri` and `scanner.db.version` empty (measured on trivy 0.72.0 and 0.75.0), so the uri comes from the declared `TRIVY_DB_REPOSITORY`, since Trivy records nowhere which repository it pulled the database from, and the version from the `UpdatedAt` that `trivy version --format json` reports. Nothing else in the predicate moves, and the file is replaced whole, never left truncated. Exit 0 once both fields are filled, or when the predicate already carries them and nothing is written; exit 2 with no argument, with no declared origin, or when Trivy reports no database timestamp (Req 6.55) |
| `compare-scan-reports.sh` | `<attested predicate.json> <today's predicate.json> <max age in days>` | Whether a platform manifest's attested scan report is kept or today's has to be signed, asked by `reattest.sh`. The findings, reported and suppressed, are compared whole (vulnerability, package, installed and fixed version, severity, and for a suppressed one its status, source and statement); their order, and a newer scanner or database version alone, are no change. With equal findings the age decides, in whole UTC days since the attested report's scan. Exit 0 prints `unchanged`; exit 1 prints `changed: <reason>`: the findings, the maximum age reached, or a scan time that is missing, in the future or unreadable; exit 2: a file or an argument it cannot use, which the caller signs on too. Today is `DHC_TODAY` (the test seam) or the UTC day of the wall clock (Req 6.42) |
| `control-check.sh` | `<root> <dir> <pairs.cdx.json>` | Asks the scanner about the versions a close rests on, for the rescan's step `lifecycle_control` (Req 6.78): first the known pairs, `triage/control-pairs.cdx.json`, then each document `<dir>/<issue>/<manifest hex>.cdx.json`, which `rescan-lifecycle --control-plan` wrote. Each answer is put beside its document as `.answer.json`, the scanner's version and database date in `<dir>/scanner.json`. Trivy runs on the database already there, without an update, with no configuration, ignore file, ignore policy or VEX and at every severity, after `trivy-env-check.sh`. Exit 1, each reason in an `::error::control check:` line: a pair answered otherwise than recorded (then no document is asked), a document without an answer (the others are still asked), or a scanner that cannot be used |
| `trivy-env-check.sh` | `<root>` | The one check of Trivy's environment, run by its four callers before they start Trivy (`scan-image.sh`, `vex-consumer.sh`'s `--scan`, `convert-vuln-report.sh`, `control-check.sh`); the published recipe the consumer smoke runs is not one of them: exit 1 with the reason for a `TRIVY_` variable other than `TRIVY_DB_REPOSITORY`, or for an address other than the policy's `feeds.trivy-db`; exit 2 when the policy cannot be read (Req 6.70, 7.13) |
| `package-set-diff.sh` | `<definition> <published-ref> <local-index-digest\|-> <verdict-out> <platform>=<cdx.json>…` | Publish-on-change comparator: canonical package set (purl + pull checksum) of the local build vs the attested CycloneDX; `equal` or `different` with a named reason, never raw bytes. Every platform both sides have is compared and its difference printed, also when another platform's attested list is unreadable (no attestation that verifies, a document without a components list, or a list with an entry that cannot be read; each named with its reason) or the platform sets differ (both named). The verdict file carries one reason: `platform-set-differs` before `attestation-unreadable` before `package-set-differs`; without a published digest it is `no-published-digest` (Req 2.15–2.17, finding F45) |
| `enumerate-catalogue.sh` | `<root> <out.tsv>` | Every catalogue tag in every repository via crane, resolved to platform manifests, classified supported or superseded; refuses a partial world (Req 2.22) |
| `check-visibility.sh` | `<root> <enumeration.tsv>` | Daily invariant: anonymous pull token per repository and anonymous manifest GET per tag, bare curl, every failure named (Req 2.21) |
| `check-removed.sh` | `<root>` | Daily invariant: every repository of the removed list that no current definition publishes to is asked for its tags anonymously (one of which every entry is marked `served_by: upstream` is not asked, one plain line), bare curl, every page; a tag left, or a list that cannot be read after its retries, fails by name; only the registry's own refusal (a 401, 403 or 404 with JSON errors `DENIED`, `UNAUTHORIZED` or `NAME_UNKNOWN`, no `Retry-After`, the quota not exhausted) means no anonymous consumer can pull (Req 2.32). Exit 2 on a list `removed_pairs` refuses |
| `verify-catalogue.sh` | `<root> <enumeration.tsv> <report.json>` | Daily admission proof: the rendered policy through the kyverno CLI against the live registry over every tag-referenced digest (must admit) and the declared control (must reject) (Req 2.24) |
| `render-chart.sh` | `<chart-dir>` | Render either chart shape to stdout for the policy gate; an adapted chart from its archive, pulled and checked against `upstream.sha256` first |
| `check-runner-image-store.sh` | none; `ImageOS`, `ImageVersion` (set by GitHub-hosted runners) and, optional, `GITHUB_STEP_SUMMARY` from the environment | The e2e workflow's guard before `kind load docker-image`: kind imports what `docker save` writes with `--all-platforms`, and Docker's containerd image store writes an index naming every platform with only the host's manifest present (kind issue 3795). One `::notice::` line names the runner image (`<ImageOS>/<ImageVersion>`), the Docker server version and the storage driver, and the same line goes to the step summary when there is one. Exit 0 on the classic graph driver; exit 1 with one `::error::` line on the containerd image store (`io.containerd.snapshotter` in the driver status) |
| `accepted-risk-report.sh` | `<trivy.json> <file>` | Per-binary suppression table + dead-entry report (Req 6.26, 6.27) |
| `go-advisories-db.sh` | `<folder> <database directory>` | The hand-written Go advisories merged into a directory of Go's vulnerability database (`ID/`, `index/`) for one govulncheck run: an entry left out with a notice once Go's entry for one of its aliases names a function, an id the directory already holds refused before anything is written, an empty or missing folder merging nothing (Req 6.69) |
| `go-candidates.sh` | `<dir>` | The candidates for govulncheck in an exported image filesystem, read by `go-function-scan.sh` (Req 6.13, finding F21): every regular file below `<dir>` whose first four bytes are the ELF magic, whatever its size or name, one path below `<dir>` per line, sorted; symlinks are not followed. Exit 1 by name for a file inside that cannot be read or a directory inside that cannot be walked, never skipped, the ELF files that were read still printed; exit 2 by name for a `<dir>` that does not exist or cannot be read, with nothing on standard output |
| `go-function-scan.sh` | `<rootfs> <output directory> <database>…` | Every Go binary of an image read precisely or refused by name: a stripped one gets `go:func.*` back on a copy (`gofunc-address` under a limit of time and memory, then objcopy), `govulncheck -mode=extract` lists every function it holds, each database (`default` is govulncheck's own) is asked which advisories affect its module versions, a hand-written entry's names are checked at the module version the binary carries; `binaries.tsv` and the counts the evidence gate reads (Req 6.13, 6.16, 6.69) |
| `go-function-report.sh` | `<label>=<directory> …` | Per Go binary and advisory one of four answers, read from the extract against the advisory's functions: listed functions present (naming each), package present with no listed function, no listed package present, or not measured with its reason (Req 6.13 to 6.16) |
| `go-function-notice.sh` | `<reference> <report.md>` | One `::notice::` line per Go binary of a report that `go-function-report.sh` wrote: its four counts, then every advisory with its identifier, aliases and answer, hand-written ones first and then the newest, at most 4,000 bytes, what does not fit counted. Run by the build's govulncheck step and by `go-function-published.sh`. Exit 1 with one `::error::go-function-notice:` line and no notice at all for a row it cannot read, an input error in the report or a report that names no binary; exit 2 for a missing or empty report or a wrong call (Req 6.77) |
| `statement-images.sh` | `<base-root> [root]` | The published images that the statements a pull request adds name, for a statement that says `not_affected` with `vulnerable_code_not_in_execute_path`: it runs `lint-vex-append.sh` with `LINT_VEX_APPEND_NEW`, so that added has one definition, and prints one line `<repository><TAB><tag>` per image, a product's version being the tag and a product without a version naming every tag of each definition that publishes its repository. A product that names no image of the catalogue (no `pkg:oci` purl, a name no definition publishes, or no version and no tag) is one `::notice::` line, not measured, and fails nothing; a change the append lint refuses is not read, exit 1 by name (Req 6.73) |
| `image-manifests.sh` | `[<summary-file>]`, the pairs on standard input | Each pair's platform manifests, asked of the registry with `crane manifest`: one row `<repository><TAB><tags><TAB><platform><TAB><digest>` per manifest, tags that serve the same manifest joined by commas so that each image is read once, attestation entries left out as `enumerate-catalogue.sh` leaves them out. A tag nothing is published under (the registry answers `MANIFEST_UNKNOWN`, or `DENIED` for a repository never published) is one `::notice::` line and one summary line, not measured, exit 0. Any other failed read, a tag that serves no image index, an index that names no image, or a platform other than linux/amd64 and linux/arm64 is one `::error::` line by name, every pair still read, exit 1 (Req 6.73, 7.7) |
| `go-function-published.sh` | `<repository> <tags> <platform> <digest>`, with `GOVULNCHECK_VERSION` set | The read of one published platform manifest: govulncheck installed at the job's pin in up to three attempts, `gofunc-address` and `advisory-functions` built from `triage/rescan`, the image pulled by its digest and exported, then `go-function-scan.sh` and `go-function-report.sh` as the build's step runs them. On standard output one `::notice::` per Go binary, written by `go-function-notice.sh`, and the section `### Go functions: <repository>:<tags> (<platform>, <digest>)`, the section also in the job summary. A manifest that cannot be pulled or exported, a scan that did not read every binary, a binary the scan refused (named with its Go release) or any other failure ends with one `::error::` line naming the manifest and exit 1; a manifest without a Go binary says so and is green (Req 6.73, 6.16; finding F21) |
| `lint-accounts.sh` | `[root]` | Every definition runs as a non-root account with uid 65532 (Req 1.4) |
| `lint-active-set.sh` | `[--changed <file>] [root]` | The active set is well-formed, splits no group, every chart names existing definitions; on a PR, a change under a frozen definition or chart fails (Req 1.16, 1.18, 1.19) |
| `base-tree.sh` | `<base-ref> <out-dir>` | The base of a pull request or of a push as files: `image/`, `catalogue-policy.yaml` and `triage/vex/` of the merge base of the ref and HEAD, each the commit's blob byte for byte (no git attribute or line-end setting applies), written to a new or empty directory, the commit id printed; without a merge base, or with a symlink or a submodule at or under those paths or at `triage`, it fails by name and leaves nothing written. With `HEAD` as the ref it extracts HEAD itself, which is how validate refuses a commit that could not be extracted as a later base |
| `lint-removed.sh` | `<base-root> [root]` | No published pair (definition directory, repository) of the base leaves the tree without an entry in the policy file's removed list, no entry of the base's list is dropped unless its pair is published again, no entry names a pair the tree publishes (Req 2.31) |
| `lint-vex-append.sh` | `<base-root> [root]` | No published VEX claim of the base is changed or gone, and a new claim carries a timestamp of its own, later than every published one about the same vulnerability and product (version and qualifiers ignored) and of a UTC day no later than tomorrow (Req 6.22, finding F23), and names a published tag that is no floating tag, or the version of a published claim about the same vulnerability and product, if it names a version (Req 6.20). `DHC_TODAY` sets the day. The whole claim is frozen, the version, `status_notes` and `impact_statement` included: a version bump appends. A claim about a repository in the removed list that no current definition publishes to may go. Exit 1 on a violation, a control character in an identifier of a head file, or a head file, directory, definition or removed list that cannot be read, exit 2 when the base cannot be read, a root is no directory or `DHC_TODAY` is no plain date. `LINT_VEX_APPEND_NEW` names a file that gets the new claims, one JSON object per line, whatever the verdict; `statement-images.sh` reads it (Req 6.73) |
| `lint-probes.sh` | `[root]` | Every active definition is deployed by a chart declaring a functional probe, or declares a none proof with a reason of one line in the policy file: printed by name on every run, a violation when a chart deploys it too, a refusal when malformed (Req 5.8 to 5.10) |
| `lint-compat.sh` | `[root] [base-root]` | A chart deploying a compat variant records the decision for it (Req 4.5); every decision's `review_by` is today or later, at most `compat_ceiling` days (`catalogue-policy.yaml`, 92 today) after its `decided_at`, and its `decided_at` is not after today (Req 4.8, finding F17). Example: decided 2026-11-23, `review_by` 2026-12-24 passes; `review_by` 2027-03-01 with the same `decided_at` fails, 98 days after it. `decided_at` and `review_by` are plain `YYYY-MM-DD` dates: a value with a time of day is refused as not a date. Today is `DHC_TODAY` (the test seam) or the UTC day of the wall clock; a `DHC_TODAY` that is not a plain date, a missing `catalogue-policy.yaml` or a `compat_ceiling` that is missing or not written as `<n>d` is refused with exit 2. With `base-root` (the base the F8 step extracts), a decision in both whose `review_by` differs needs a `decided_at` later than the base's (the owner's option B of 2026-12-02); a base without `chart/` (a fork, or the first change adding `chart/`) holds no decision and compares nothing; a `base-root` that is not a directory, or a base `chart.yaml` that is there and cannot be read, is refused with exit 2 |
| `days.py` | *imported* | The shared reader of calendar days, the one place the time rule is implemented: `as_day` reads a written day (a plain `YYYY-MM-DD` date, anything else is no day) and `today` reads `DHC_TODAY` or the UTC wall clock. Imported by `lint-accepted-risk.sh`, `check-exceptions.sh`, `compile-vex.sh`, `lint-compat.sh` and `lint-register-dates.sh`; its cases run in those five suites and in `days_test.sh` |
| `lint-time.sh` | `[root]` | The checkable part of the time rule, read as text in `scripts/*.sh`, `scripts/*.py` and the workflows: every call of the `date` command carries `-u` (T1), Python reads no naive clock (T2), only `days.py` defines a day reader (T3), no newest timestamp is taken as text in the shape `max(...stamps)` (T4). It does not check the format of written values, the seam of a clock, or a clock or a comparison written another way; its header lists what it misses |
| `lint-trust-table.sh` | `[root]` | Every dependency the repository declares has a row in the trust-boundary table (Req 9.15, review F36): each `uses:` of a workflow (`*.yml` and `*.yaml`) as `owner/repo`, each image a workflow names (`image:`, a job `container:` or a service given as a string, an `env:` value whose key ends in `_IMAGE` such as `PROBE_IMAGE`, a `uses: docker://` action, an image by digest in a `docker run` line such as `registry:2@sha256:…`, a `driver-opts` `image=` line, the Renovate bot image), each tool of `install-tool.sh` (each name of an arm that lists several, as `crane` and `cosign`), each package of `.github/requirements-ci.txt` and each name under `feeds:` in `catalogue-policy.yaml`, matched as a whole name in a row's first or second cell; a value holding a GitHub expression is skipped, that value alone. A missing one fails with `<file>:<line>: <name> has no row in the trust-boundary table (docs/user-manual.md)`; a workflow or the policy file that is not exactly one YAML document fails with `<file>:<line>: not one YAML document (lint-trust-table cannot check it)`; a missing manual, heading or table fails by name; exit 2 on usage |
| `lint-conventions.sh` | `[root]` | Every rule of `docs/CONVENTIONS.md` is marked (Req 7.4, review F28): a rule is a `- ` bullet at column 0 after the first `##` heading, outside fenced code, running to the next non-blank line at column 0; it carries `Check: <path>` (one or more, each an existing file inside the repository that is a check: under `scripts/`, `policies/`, `test/` or `.github/workflows/`, or `chart/chart.schema.yaml` or `catalogue-policy.yaml`) or `Held at review.`, never both. Each unmarked rule, rule with both markers, `Check:` naming no file, or `Check:` naming a file that is not a check fails by line, and so does a file with no rules; exit 2 on usage. It does not read whether the named check really enforces the rule |
| `lint-register-dates.sh` | `[root]` | The "Review by" dates of the manual controls register (`docs/CONVENTIONS.md`, "Manual controls"; Req 9.14, the owner's option 3 on finding F92, 2026-12-05). Each cell starts with a plain `YYYY-MM-DD` date (then `:` and text, or nothing), with `none`, or with `per `; any other start fails by row id. A date before today fails by row id; today and later pass; a date at most `expiry_warning` days ahead (`catalogue-policy.yaml`, 14 today, read through `triage-policy.sh`) prints a `::warning::` with the days left. Example: on 2026-12-05 `2026-10-22: re-measure` fails, 44 days passed; `2026-12-12` warns, 7 days left; `2027-03-04` passes. Every row is read in one run, exit 1 on any failure, and a `CONVENTIONS.md` without the section, its table or the `Review by` column fails by name. Today is `DHC_TODAY` (the test seam) or the UTC day of the wall clock; a `DHC_TODAY` that is not a plain date is refused by name. Exit 2 on usage (more than one argument, a root without `docs/CONVENTIONS.md`) and when the window cannot be read. It does not read whether a review was done, nor the text after a date. validate runs it and fails the job; the daily rescan runs it in the step "register review dates (F92; Req 9.14)", which lists its lines in the summary and never fails the run |
| `check-pr-body.sh` | none; `PR_BODY`, `PR_AUTHOR` from the environment | Run by `.github/workflows/pr-body.yml` (job and required check `PR body`, on opened, edited, synchronize and reopened). Once HTML comments, fenced code blocks and inline code spans are removed, the body's first non-empty line is exactly `## TL;DR` (blanks and a CR trimmed; Renovate's truncation note there, the line `> **Note:** This PR body was truncated due to platform limits.` or, from Renovate 45, the two lines `> [!NOTE]` and `> This PR body was truncated due to platform limits.`, is passed over, once, and the next non-empty line must be the heading) and the body names a requirement id, `Req N.N` (`Req 7.4`) or a review finding `F<n>` with n at least 1 (`F28`); each missing item is one `::error::check-pr-body:` line, exit 1; an empty body fails. No author is exempt: Renovate's bodies pass through the `prHeader` of `renovate.json5`, and `PR_AUTHOR` is read only for the messages. The body is read from the environment as data, never from argv or evaluated; exit 2 on usage (Req 7.4, review F28) |
| `review-renovate.sh` | `<owner/repo> <number> <verdict file>`; `APPROVE_TOKEN`, `APPROVE_LOGIN` from the environment | The last step of `renovate-approve.yml` runs it with the second App's token. Verdict `approve` writes one approving review on the verdict's head commit, or none when its approval already stands there; a head that moved gets no write. Verdict `not-admitted` prints every reason and dismisses each standing approval by `APPROVE_LOGIN`; a person's approval is never touched. Exit 0 when done or nothing to do; exit 2 on usage, an unset variable, an unreadable verdict file, a read that fails, a moved head or a refused write. The token goes to curl on stdin, never in its arguments (Req 3.18, 3.19) |
| `judge-renovate.sh` | `<owner/repo> <head commit> <verdict file>`; `GITHUB_TOKEN` from the environment | The step "whether the change needs no person (Req 3.18)" of `renovate-approve.yml`, which runs when Renovate's App opens a pull request, or when one gains commits or is edited, a changed base included. It fetches the commit into a clone without a file checked out, calls `admit-renovate.sh`, and for a definition's patch asks that the newest status `renovate/stability-days` Renovate set on the commit is `success` (Req 3.7). Example: #647, an update of the tool lychee, waits for a person, `scripts/install-tool.sh: 3.12 admits a chart's values file alone`. The file says `not-admitted` from the start and `approve` last. Exit 0 with either verdict, 1 or 2 as `admit-renovate.sh` ends, 2 when the commit or the statuses cannot be read or Renovate set no such status; the next step writes or withdraws the review in each case. After a red run: re-run the job, or wait for Renovate's next push. To switch the approval off: Actions, renovate-approve, "Disable workflow"; an approval already given stands until the change moves or a person dismisses it (Req 3.18, 3.19) |
| `admit-renovate.sh` | `<clone> <base commit> <head commit> <verdict file>`; `RENOVATE_AUTHOR` from the environment, the e-mail address Renovate's commits carry as author | `judge-renovate.sh` calls it. It decides whether a Renovate pull request may be approved without a person. Admitted: one commit by Renovate of one of two kinds. First, a chart's digest line: nothing changes but the 64 hex digits of digests in `chart/**/values.yaml` or `chart/**/config/values-hardened.yaml`, each of an image in the declared registry namespace, its tag unchanged, and each the digest the registry states for that tag (`crane digest`). Example: #566 is admitted; #504 is not, `chart/valkey/config/values-hardened.yaml line 30: the tag changes; 3.12 admits a digest alone`. Second, a patch of images compiled from source (Req 3.5): each `image/<name>/image.yaml` is byte for byte what `refresh-definition.sh` writes from the present file for the new version, and `check-authenticity.sh` finds the tag, the commit and the signature right at the origin. Example: #350 (valkey 9.1.2 to 9.1.3) is admitted; #572 is not, `image/cert-manager-webhook/image.yaml line 43: the version rises in its minor part; 3.5 admits a patch`. A commit that changes while the version stays, a tag that moved, is never admitted: a person decides. Nor is a new version whose commit does not build on the present one, by GitHub's comparison of the two. Made up: valkey's tag 9.2.3 put on the old, signed commit of 9.2.1 waits for a person, `GitHub compares it as behind`. The check of tag, commit and signature is ended after `ADMIT_CHECK_LIMIT` seconds (default 900). `GITHUB_TOKEN`, when set, is used to read GitHub's statements. Exit 0 with either verdict; 1 when the registry or the origin states otherwise, naming the value written; 2 when something cannot be read or the time is up. The file says `not-admitted` from the start and `approve` last (Req 3.18, 3.19) |
| `lint-log-anchors.sh` | `[refs\|statements\|all] [root]`, or `resolve <root> <citation>...` | Every exception ref and statement citation resolves to a `triage/LOG.md` heading (Req 9.18); a `vulnerable_code_not_in_execute_path` statement's entry names its evidence kind (Req 6.14, finding F22), and a section it cites names its CVE id or an alias (Req 6.15, finding F66). Such a statement of a measured kind (`govulncheck`, `callers`, `function-table`), recorded from 2026-12-24 on, cites one report per platform of each published image it names, a line with `run <number>` and the heading `Go functions: <repository>:<tags> (<platform>, sha256:<digest>)`, in a cited section or beside its CVE id anywhere in the log (Req 6.74); the platforms come from the definitions `definition-lib.sh` names for the product. The `resolve` mode lints nothing: it prints `ok` or `no`, a tab and the citation, one line per citation, and exits 0; `lint-live-evidence.sh` resolves the ledger's citations through it (finding F31). A line inside a fenced code block is no heading and ends no section, in both scripts (finding F89) |
| `lint-live-evidence.sh` | `[--cut] [root]` | Every criterion in `requirements.md` has exactly one row in `docs/live-evidence.md`, no row names a retired number, every row carries a status, a mechanism and evidence or a reason (Req 7.11, task 16.1). Since finding F31 (owner 2026-11-28): an `unexercised` row's reason starts with its kind, `harms consumers: <why>` or `carried to the successor: <event>` (the two reasons Req 7.11 admits at the cut; the second since 2026-12-25, task 28.2) or `awaiting: <event>` (allowed until the cut), with text after it; every `exercised` or `defect` row, and every row carried to the successor, cites at least one `triage/LOG.md` heading in its evidence (`LOG <date>`, or `LOG.md <date>` and `LOG.md#<slug>`, with or without `triage/`), and every such citation resolves through `lint-log-anchors.sh resolve`. Drill, `harms consumers:` and `awaiting:` rows need no citation. `--cut`, run by task 12.1, also fails every `awaiting` row naming its event. Exit 1 on a finding, 2 on usage or a missing `requirements.md`, ledger or `triage/LOG.md` |
| `lint-governance-policy.sh` | `[root]` | The committed ruleset export `.github/rulesets/<ruleset>.json` keeps requiring what `catalogue-policy.yaml` declares under `governance:` (Req 9.8, finding F32): every name of `required_checks` among its required status checks, every type of `required_rules` among its rules, `strict_required_status_checks_policy` true, `dismiss_stale_reviews_on_push` true (Req 3.19), its `name` equal to `ruleset`; `enforcement` `active`, `target` `branch`, `~DEFAULT_BRANCH` in `conditions.ref_name.include` and not in its `exclude`; every declared check is a job `name:` in some `.github/workflows/*.yml` or `*.yaml` (a workflow name or a step name does not count). Extra checks and rules are allowed; bypass actors and the values inside rules other than these two settings are not read (the rescan's `check-governance.sh` holds the rule values equal to the live ruleset; nothing compares bypass actors). A missing or unparsable policy file, export or workflow fails by name; exit 2 on usage |
| `lint-workflow-policy.sh` | `[root]` | Every workflow's cron, dispatch inputs, top-level `env:` block and permissions equal the policy file's declarations, both directions. Every job's `runs-on` equals the runner declared for it, compared as parsed YAML: its entry's `runs-on` under `workflows.<file>.jobs` where it has one, the top-level `runner` otherwise, so one edit of `runner` names every job still on the old one. A job that calls a reusable workflow has no runner of its own and is passed over; a job with neither `runs-on` nor `uses:`, an entry for a job the workflow does not carry, an entry that declares nothing, and a policy file without `runner` (once, at the policy file) fail by name. A variable declared under `workflows.<file>.env` is set in that one place: the same name in a job's or a step's `env:` block, or followed by `=` in a step's `run:` text, fails naming the job or the step. The `run:` text is searched, not parsed, and a script a step calls is not read (Req 7.10) A variable that steers a tool, a name starting with `TRIVY_` or `XDG_`, `HOME`, `BASH_ENV` or an exported shell function, fails unless the policy declares it, wherever the workflow sets it: a job's, its container's or a step's `env:` block, a container's `options`, any `shell:` line, a command start in a run text or a `bash -c` string, a line written to `$GITHUB_ENV`; a function exported in any spelling and `allexport` fail too; comment lines are not read; the known limits are in [the scan gate, step 5](#build--the-scan-gate) (Req 7.10, the steering amendment of 2026-12-16 and the owner's option A). In `rescan.yml` alone, every option of the dispatch input `drill` but `none` has an entry under `triage.drills`, and every entry there is an option other than `none` (Req 7.7, finding F86). A permissions block written as one word (`read-all`, `write-all`), in a workflow or in its declaration, fails naming the workflow, the place and the word (finding F83). The secrets and the environments a workflow names are held to the file too, both directions (task 32.2, Req 7.10 as amended): a secret that a job without an `environment:` key names, or that is named outside the jobs, stands in `workflows.<file>.secrets`; a job's environment in `workflows.<file>.jobs.<job>.environment`; that job's secrets in `workflows.<file>.jobs.<job>.secrets`. A read is `secrets.NAME` or `secrets['NAME']` inside an expression or in an `if:` value, the word and the name in any spelling of case; an expression ends where GitHub's runner ends it, at the first `}}` outside a text between single quotes; such a text, a comment and words outside an expression are not read; `GITHUB_TOKEN` is never asked for. A read that names no secret (`toJSON(secrets)`, a computed index, `secrets: inherit`) and an environment given by an expression or without a plain name fail whatever is declared. A job that checks the repository out and runs one of its scripts has `scripts/setup-tools.sh`, and nothing else, as the step directly after its checkout, a step that can neither be skipped nor fail unseen; a job on an arm runner is not judged (Req 7.44). The lint compares the workflows with the file, not with what GitHub holds |
| `lint-go-advisories.sh` | `[root]` | Every file of `triage/go-advisories/` is one JSON document that fits `triage/go-advisories.schema.yaml`, checked by yamale (a key the schema does not name fails), has a reference of type FIX and is named after its id. One annotation per fault; exit 2, naming the cause, when no schema or no yamale (Req 6.69) |
| `lint-policy-schema.sh` | `[root]` | `catalogue-policy.yaml` fits `catalogue-policy.schema.yaml`, checked by yamale: every key is named, every value is of its key's type, word list or pattern. One annotation per violation names the key by its dotted path; exit 2, naming the cause, when it could not judge (a file missing, yamale not on PATH or failing without a violation) (Req 7.12) |
| `lint-definition-registry.sh` | `[root] [name]` | Every definition's `image:` line is `verification.registry`, a slash and a name of one or more segments, none empty; with a name, that one definition alone, which is the call of `build.yml`'s step `meta`. One annotation per definition outside, or without an `image:` line, naming its file, its image and the namespace (exit 1); exit 2, naming the cause, when nothing could be judged: no policy file, one that does not parse or is no map, a `verification` that is no map, a `verification.registry` that is missing, empty or no text (the script keeps no default of its own), no definition, or a name without its file (Req 7.15) |
| `lint-catalogue-name.sh` | `[root]` | The places no other check held are held to the two names `catalogue-policy.yaml` declares. To `verification.provenance.expectations.source_repository` (the repository itself, or it and a slash): every `verification.roles.<role>.identity`, `verification.provenance.expectations.builder_identity`, and in every `image/*/image.yaml`, a definition outside the active set too, `os-release.home-url`, `os-release.bug-report-url` and the annotation `org.opencontainers.image.source`. To `verification.registry` (it and a slash): `verification.control`. A key that is not written is not judged; one that is written and holds no text (a list, a map, no value) is a fault of that place. Exit 0 with one line that counts what was read, for example `places read in catalogue-policy.yaml: 4 (…), definitions read under image/: 7 (…)`; exit 1 with one annotation per place naming its file and the line of its value; exit 2, naming the cause, when nothing could be judged: no policy file, a policy file or a definition that does not parse as one YAML document, or a source repository or a namespace that is missing, empty or no text, and then no verdict on the places it could read (Req 7.18) |
| `rename-catalogue.sh` | `<owner>/<repository> <registry namespace> [root]` | The command a copy runs once to take its own name; without a root it renames the repository it lies in. It reads the two former names from `catalogue-policy.yaml` (`verification.provenance.expectations.source_repository` without `https://github.com/`, and `verification.registry`) and writes the new ones, in one pass over each file's bytes, to that file and to every tracked file that repeats one as a whole name: the repository in an address, in a Go module path, bare, before `.git` and in the address of its pages (`<owner>.github.io/<repository>`); the namespace's path behind its host, behind a host with escaped dots, with no host, and percent-encoded with `%2F`. Left as written: every tracked file `records-and-fixtures.yaml` names (a file, a directory with a closing slash, a pattern whose `*` crosses no slash, each entry with its reason); the address of a past event (the repository before `/actions/runs/<digit>`, `/pull/<digit>`, `/issues/<digit>`, `/commit/<seven hex digits>` or `/security/advisories/GHSA-`); in the policy file the `repository` of each entry under `removed` that lies under the former namespace, the record of a pair published there; a code owners file at one of GitHub's three places; a longer name that only begins with a former one; a name that stays, where the new text equals the declared one. Exit 0 with one line that counts the files the list left, one that counts the addresses of past events, one that counts the entries of the removed list left where there is any, one for each code owners file that asks the former owner for review, and the closing line `wrote <N> file(s), the repository '<former>' is now '<new>' and the registry namespace '<former>' is now '<new>'`; exit 1 where a line still holds a former name in a spelling the command does not write (an escape in lower case or escaped twice, a slash behind a backslash, capitals): everything else is written, and standard error names each such line by file and line (Req 7.20); exit 2 with one line on standard error and nothing written for a call without both names, a root that is no git repository or has an uncommitted change in a tracked file, a policy file or a list that is no tracked file or is malformed, a new repository that is no `<owner>/<repository>`, a new namespace with a scheme, a closing slash, a tag or a digest, another host than the declared one, a path of one part, a capital letter or a dot in its path, or a declared repository whose text equals the declared namespace's path while the new ones differ (Req 7.19) |
| `lint-seed-treatments.sh` | `[root]` | What a seed, the tree a new catalogue starts from, does with each record of past events, held to `records-and-fixtures.yaml` (Req 7.36, 7.37; task 35.2). Each entry under `leave` says its `kind`, `record` or `fixture`. A record says under `seed` one of three words: `keep` (the seed holds the file as written here), `start-empty` (the seed holds the file without this catalogue's events) or `leave-out` (the seed does not hold it). A fixture says no such word: a seed keeps every fixture. Fails by the entry's path, every entry in fault in one run and in the order of the list: a record with no `seed`; a `seed` that is none of the three words, naming the word; a fixture that carries `seed`; an entry whose `kind` is not written or is neither word. An entry with no `path` as text fails by its place in the list, counted from 1. Exit 0 with one line that counts the records, how many carry each word, and the fixture kinds (`21 records of past events ... (11 keep, 5 start-empty, 5 leave-out); 2 fixture kinds` on 2026-12-31). Exit 1 on a fault in the list. Exit 2 when no record was judged: more than one argument, a root without the list, a list that does not parse as YAML, or no list under `leave`. It does not hold whether a path names a tracked file or whether two entries name one file: `seed-catalogue.sh` does nothing for an entry that names no tracked file and refuses a file that two entries name with two treatments. That command runs this check before it writes anything and reads `kind` and `seed` too; `rename-catalogue.sh` reads `path` and `reason` alone. |
| `seed-catalogue.sh` | `<new directory> <owner>/<repository> <registry namespace> [root]` | Writes a seed, the tree a new catalogue starts from, into a directory that is not there yet (Req 7.38, 7.39, 7.40; task 35.3); without a root it reads the repository it lies in, and the root is only read. In order: `lint-seed-treatments.sh` on the root; `one-image-copy.sh off` into a work directory of its own under `TMPDIR`; each record of `records-and-fixtures.yaml` as its `seed` word says (`keep` and every fixture byte for byte; `leave-out` deleted, with the directories that are left empty; `start-empty` in one of five forms: `triage/LOG.md` with its opening text and one entry that names the source repository and commit, `docs/live-evidence.md` with every row `unexercised` and a row that was exercised naming the day, `triage/revocations.yaml`, `conductor/tracks.md` and `conductor/index.md` with no entry); `removed: []` in the policy file; `release.provenance` at `required`, with the seed's own `render-verification.sh` run after it; `rename-catalogue.sh` with the two new names; below each list that starts empty one example of an entry, two for the revocation record, commented out and marked as made up; each link of a tracked `.md` file that leads to a file or directory the seed leaves out written as its address in the source repository at the source commit (`/blob/<commit>/`, `/tree/<commit>/`); one commit on `main`, unsigned, by `seed-catalogue`, with none of the source's history; then the move to the new directory, which is either a whole seed or not there. An entry that names no tracked file does nothing, so a seed of a seed is written the same way. Exit 0 with the rename's lines and the closing line `seed-catalogue: wrote <new directory>, a seed of '<source>' at commit <8 hex> as '<owner>/<repository>' under '<registry namespace>': one active definition, <name>, <n> other(s) switched off; of <R> record(s) of past events <K> kept as written, <E> started empty, <L> left out (<F> file(s)); <X> link(s) to what was left out now lead to the source; README.md and SECURITY.md are still the source's own` (the seed's own two texts are task 35.4). Exit 2, a refusal, with the last line `::error::seed-catalogue: … (Req 7.40)` on standard error and nothing written: a call with fewer than three or more than four arguments; a new directory that is already there (a file or a link too; looked at again right before the move, and nothing there is ever deleted) or that lies inside the root; a list the treatment lint does not pass, its lines first; a record that is to start empty and is none of the five; a tracked file that two entries name with two treatments; a root that differs from its own commit, by an edited, staged or deleted file or by a file git neither tracks nor ignores; a refusal of the copy or of the rename, its line first (a namespace on another host, a repository that is no `<owner>/<repository>`). Any other exit is a failed write with the words of the step that failed (a day `DHC_TODAY` does not hold, a root that is no git repository, a new directory whose parent is not there, the rename's exit 1 for a name left behind); the new directory is not there then, but where it lies on another filesystem than `TMPDIR` a move that is cut off can leave part of a seed, which the command does not delete. |
| `lint-products.sh` | `[root]` | Every active definition held to its product record under `products` in `catalogue-policy.yaml`: a record for each active definition and none for another (a deactivated definition's record stays as a comment, which is no record); a kind and a proof of origin it knows; every source address, the `url:` of each file under `contents.builds[].contents.files`, in the shape and the line form its kind's Renovate rule reads (compile-from-source: `git+https://github.com/<owner>/<repo>.git#<ref>`, a quote allowed, `renovate.json5:84`; tarball-repackage: an address on `dl.grafana.com`, no quote, `:124`), and at least one; a proof the kind admits (compile-from-source: signed-tag, signed-commit; tarball-repackage: cross-origin-checksum); the class the definition's `# authenticity:` comment states equal to the record's. One annotation per fault, on the policy file for a record's fault and on the definition's file for a fault it shows (exit 1); everything is read before the first verdict, and exit 2, one line naming the cause, when nothing could be judged: no policy file, one that does not parse or is no map, an active set its reader refuses, a `products` or a record that is no map, an active definition's file that is not there, does not parse or holds no `contents.builds[].contents.files` (Req 7.16) |
| `lint-smoke.sh` | `[root]` | Every active definition holds its smoke check under `smoke:` in `catalogue-policy.yaml`, and every check is an active definition's (Req 5.13): the active set read through `active_definitions` and each check through `smoke_check` of `definition-lib.sh`, the reader the start uses too, so this script parses no file itself; a deactivated definition's check stays as a comment, which is no check. Exit 0 with one line, for example `lint-smoke: 7 active definition(s), each with its smoke check (Req 5.13)`; exit 1 with one `::error file=catalogue-policy.yaml::` line per finding: an active definition the reader refuses (no check, or a field holding a line break), or a check for a definition outside the active set; exit 2, nothing judged, when `active_definitions` refuses the active set. Example: drill #532 removed hardened-app's check, and validate run 49548727884 failed with `lint-smoke: hardened-app: definition 'hardened-app' has no smoke check; ...` (ledger row 5.13) |
| `lint-carried.sh` | `[root]` | Every policy file carried from a third party under `policies/` held to its recorded checksum (Req 7.14): each directory directly under `policies/` but `tests/` is a carried folder, and every file in it at any depth, but `SHA256SUMS` and `README.md` at its top, needs a line in that folder's `SHA256SUMS` (sha256sum's format) holding its sha256. A file whose sha256 differs (one changed byte is enough), a file without a line, a line naming no file of the folder, a line not in sha256sum's form and a path with a character other than letters, digits, dot, dash and underscore each fail by name; a file at the top of `policies/` is the repository's own and is not judged. Exit 0 with one line, for example `lint-carried: 19 file(s) in 1 carried folder(s) match their recorded checksums (Req 7.14)`; exit 1 with one `::error file=<path>::lint-carried: ...` line per fault; exit 2, nothing judged, for a root with no `policies/` folder or a second argument. Example: commit 72ab910 on #543 changed one byte of the carried `disallow-host-path.yaml`, and validate run 49716736574 failed naming that file (ledger row 7.14) |
| `lint-validate-steps.sh` | `[workflow]` | Every step of validate's job `conventions` after the checkout runs although an earlier one failed (Req 7.17, finding F39): the checkout step carries `id: checkout`, and every later step has exactly `if: ${{ !cancelled() && steps.checkout.outcome != 'failure' }}` or that text with ` && (<further condition>)` before the closing braces, compared as text. An id named in a further condition must be carried by an earlier step, since GitHub reads an unknown id as empty and the step would never run. The further condition cannot undo the rule: its opening parenthesis closes at its end, it holds no status function (`success()`, `failure()`, `always()`, `cancelled()`) and no `job.status`, and it names an id as `steps.<id>`, never `steps['<id>']`. On the job, the checkout step and every later step, `continue-on-error` is absent or a literal `false`. Each step that differs fails by name, and so do a missing or unreadable file, no such job and no checkout step. Not held: what else a further condition says, so it can still skip its step |
| `lint-rescan-steps.sh` | `[workflow]` | Every rescan step after the scan runs regardless of earlier failures (review D1); and one rescan at a time: the workflow carries a workflow-level `concurrency:` with `group: rescan` and `cancel-in-progress: false`, refused by name without it or with `cancel-in-progress` not false (review of PR B, finding 1); and the step `status_previous` runs with exactly `if: always() && (steps.reattest.outcome == 'success' \|\| steps.reattest.outcome == 'failure')`, compared as text, so the old `steps.reattest.outcome == 'success'` alone, `always()` alone and a condition that lets a cancelled re-attestation through are each refused by name: the status is built after a failed re-attestation and never after one that did not run or was cancelled, which wrote no record (finding F71, Req 6.63); and one name per attempt for the page's artifact (Req 6.61, 6.62): the upload's `name:` contains `${{ github.run_attempt }}`, and the deploy step's `artifact_name:` is an output of the rescan job whose text equals that name, and the page job lists the rescan job under `needs:` |
| `lint-rescan-reads.sh` | `[workflow]` | The rescan's reads stay closed, rules R1 to R14: the three reads of the cve issues (the map and the bodies of the open ones, for the compile and the fill-in step, and every filed one, open or closed, for the dedup: mode `filed`, finding F76) go through `open-cve-issues.sh` with no fallback, and the re-attestation and the reporter run only when their read succeeded; the scan step keeps the record of unscanned platform manifests and the job's last step checks it with `check-unscanned.sh`; the lookup of the month's status issue goes through `status-issue.sh` as the exact command `answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")`, with no fallback, after a `set -e...` line (without it a failed lookup would not fail the step) and with no `gh issue list` or `gh issue view` of the step's own, the status step runs only when that read succeeded, the lookup step hands the whole answer on with the line `printf '%s\n' "$answer" > "$OUT/status/answer.txt"`, and the publish step runs exactly `scripts/status-publish.sh "$OUT/status/answer.txt" "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md" >> "$GITHUB_OUTPUT"` with no fallback, after a `set -e...` line and with no `gh ` call of its own, so the order is the tested script's (rule R6, findings F4, F72, review of PR B finding 3); the step `status_store`, before the step `lifecycle` and with `if: always()`, fetches the status branch with `status-branch.sh fetch`, no fallback, and the lookup step refuses to go on without its word `present` or `absent`, the status step is handed the fetched files (`--previous-dir`) and the issue's body (`--previous-body`), the publish step runs only when the branch was found, and the job `status-data` commits with `status-branch.sh commit`, holds `contents: read` and nothing else, and alone names the environment `status-data` and reads its deploy key, in its first step, the checkout; no job holds `contents: write` (rule R6, Req 6.47, 6.67, 6.71); step `lifecycle` writes the evidence files beside the status data (`--evidence-dir "$OUT/status/data"`), `status-data` hands on the commit it made, and the job `lifecycle-apply` alone applies the closes and reopens, after `status-data` and also when that failed, through `lifecycle-apply.sh` with that commit, with `contents: read` and `issues: write` and nothing else, red when the script fails; no run block holds `gh issue close` or `gh issue reopen` (rule R6, Req 6.72; not held: a close spelled another way, such as `gh api`, or made inside another script); the status step calls `cmd/rescan-status`, every such command with `--reattest-record "$OUT/reattest.jsonl"`, and no other step of the workflow calls it; every such command also carries `--removed "$OUT/status/removed.txt"`, and a line before the first one is exactly `removed_unpublished . > "$OUT/status/removed.txt"`, after a `set -e...` line with no `set +e` between them, and no other command of the step names that file (a `: > "$OUT/status/removed.txt"` after the write, the idiom the step uses for `definitions.tsv`, would hand the status an empty list), so a removed list that cannot be read fails the step and never reaches the status as an empty list, which would keep every removed repository's rows among the open findings (Req 6.68; not held, each a deliberate rewrite of the step: that line inside a branch not taken or left of a `\|\|`, a second `--removed` on the call, errexit switched off as `set +o errexit`, the file spelled another way, and a truncation joined to the call itself); a line before the first such command, the guard, tests `[ -s "$OUT/reattest.jsonl" ]`. The guard is run, not read: the lint runs the step's lines from the first through the last line that tests the record under bash in a temporary folder, without a record and with an empty one (they must exit non-zero and print a line starting `::error::` that names `reattest.jsonl`) and with a record of one line (they must run to their end), so a missing or empty record is refused by name and a day with a record never is; those lines may read no variable but `OUT` and the loop's own `f`, and name no name declared under `env:`, with or without a `$`, because a guard that depends on one is judged for the lint's value only (`[ "${STATUS_MODE:-}" = rollover ] \|\| ...` in front of the test would skip it on a month's first run). The summary step's run block is run the same way, each `${{ }}` expression replaced by 0, and judged by what it writes into `GITHUB_STEP_SUMMARY` alone: with a record whose last line is cut off it must reach its end and name the failed digest it read on a line that holds `not re-attested today` and "the re-attestation record could not be read whole"; with a whole record of a re-attested, an unchanged and a skipped digest it must reach its end and write neither; step `lifecycle` calls `cmd/rescan-lifecycle`, every such command with `--reattest-record "$OUT/reattest.jsonl"`, and comes after step `reattest` in its job, and the `gh issue list` of step `lifecycle_evidence` asks for `createdAt` among its `--json` fields, so the decision reads the day's record itself and each issue's filing time (Req 6.54; track per-digest-lifecycle_20261218, cases 65, 65b, 65c and 65d; until 2026-12-18 the lint ran the lines of step `lifecycle_apply` through its jq read of the record instead, cases 65 to 79, a part retired and held now by the Go tests `TestLoadReattestRecord_RefusesALineCutOff` and `TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports`; not held: a second `--reattest-record` on the call, the call inside a branch not taken, and that the list asked with `createdAt` is the file the decision reads) (rule R6, finding F71, Req 6.63; a new check or a new variable above the guard fails the lint until it is added to the lint's lists `GUARD_INPUTS` or `GUARD_NAMES`; a run that does not end within 20 seconds is stopped with everything it started and refused, and `LINT_RESCAN_READS_TIMEOUT` shortens that for the tests; `bash`, `jq`, `grep`, `sort` and `paste` must be on `PATH`, a missing one is named before any verdict; the lint runs lines of the workflow file it is given, so run it only on a workflow you would run yourself; not held: what the status step does after its last test of the record, a guard that depends on a command's output such as `date`, what a `${{ }}` expression evaluates to on a run, and that the summary names every failed line of a longer record); the fill-in step's `--asked "$OUT/cves.txt"` stays beside its `--epss`, and the enrich step's lookup reads the same list, so the ids the cells are filled in for are the ids that were asked (rule R7); the scan step calls `compile-vex.sh` with no fallback (no `\|\|` anywhere in the command) and inside `if ! `, so a failed VEX compile is a branch the step takes by name and never an empty VEX directory the scan reads as "nothing to say" (rule R8, time rule review of 2026-12-01, finding 5; what the branch then does is not read by the lint); the scan step reads the definition of a digest through `definition-of.sh`, and each such command is exactly `if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then` (the two arguments and no third, nothing appended inside the command substitution, no fallback anywhere in it); every command calling `compile-vex.sh` carries `"$definition" "$digest"` and not `"$name" "$digest"`; a command calling `scan-image.sh` exists, and every one carries `"$ref" "$definition"` and not `"$ref" "$name"`, so neither script is handed the repository's name; and the workflow file never holds the text `REATTEST_DEFINITION_OF`, in a comment either, because a replaced helper in the re-attestation would make it disagree with the scan step (rule R9, finding F25; not read by the lint: what the `if ! ` branch does, that the read comes before the compile and the scan, and that nothing overwrites the variable between them); the authenticity step keeps `check-authenticity.sh`'s output with `\| tee "$OUT/authenticity.txt"`, writes `lapsed=` only in a command that greps the script's closing line in that file, and writes `compat_unevaluated=`, the count of compat records with `ok == null`; the summary step names `steps.authenticity.outputs.lapsed` with no `\|\|` fallback, prints `compat review-by dates: not evaluated` and names `steps.authenticity.outputs.compat_unevaluated`, so a compat check not made never reads as 0 lapsed (rule R10, finding F58, Req 4.10; not read by the lint: that the grep is the condition of the write, the order of the summary's branches, and the closing line's wording, which `check-authenticity_test.sh` holds); the step `switches`, where the workflow has one, reads each release switch by a plain assignment on a line of its own, `page=$(scripts/release-policy.sh . page)`, so a malformed switch fails the step, where the same read inside an `echo` loses the script's exit code (rule R11, finding F47, Req 7.7; not read by the lint: the `set -e...` line before it, the write to `GITHUB_OUTPUT` after it, and a read of a switch in another step); step `file_issues` calls `scripts/file-cve-issues.sh "$OUT/issues.json"` on a command that ends `\|\| rc=$?`, holds no other `\|\|`, ends its run block with `exit "$rc"` and holds no `gh issue create` or `gh label create` of its own, and a workflow without that step id is refused (rule R12, Req 6.76; not held: the script's second argument, the lines `rc=0` and `set -e...`, the counts handed to `GITHUB_OUTPUT`, an exit or a second write of `rc` before the last command, and an issue or label created another way or in another step); step `lifecycle_control` lies between the steps `lifecycle_earlier` and `lifecycle`, calls `cmd/rescan-lifecycle` with `--control-plan` and then `scripts/control-check.sh` with no `\|\|`, step `lifecycle` reads the same directory (`--control-dir`), and its `if:` stays `always() && steps.lifecycle_evidence.outcome == 'success'`, so that it runs after a red check and holds what got no answer (rule R13, Req 6.78); step `lifecycle` hands the fetched `seen-versions.json` over (`--seen-previous`) only after a fetch that answered and writes the day's into the status data (`--seen-out`), and the step `status` carries the fetched one on a day none was written, since the commit holds that folder's files alone (rule R14, Req 6.79) (findings F4, F9, F18, F19, F24, F25, F47, F58, F71, F72, F76) |
| `lint-release-steps.sh` | `[workflow]` | Run by validate, step "release steps stay stopped by a failed scan (Req 2.26)". In build.yml's release job (the job holding the step `id: relscan`): every step after the scan keeps GitHub's default `success()` condition, none declaring `always()`, `failure()`, `!cancelled()` or `success() \|\|` (Req 2.26); neither the scan step, nor any step after it, nor the start-up check `id: smokerel` before it carries `continue-on-error:` with a value other than a literal false, an expression included, because GitHub counts such a step as passed when it fails (finding F48, Req 2.26, 5.11). Since cluster 3.17b (Req 2.33), refused by name: a workflow-level `concurrency:`; a job `concurrency:` written as a plain string; no group; a group without `matrix.name`; a group not split by `github.ref == 'refs/heads/main'`, which a pull request's leg shares with the release (plain `release-${{ matrix.name }}`); a main side without `matrix.name` or holding `github.run_id`; an other side without `github.run_id` or without `matrix.name`; `cancel-in-progress` true; no `queue: max`. Req 2.34 to 2.36, refused by name: no step "apply definition-derived tags"; a `run:` other than exactly `scripts/apply-tags.sh`; any of `IMAGE`, `DIGEST`, `TAGS`, `NAME`, `RUN_SHA` missing from `env`; `IMAGE`, `DIGEST`, `TAGS` or `NAME` other than `${{ steps.meta.outputs.image }}`, `${{ steps.build.outputs.digest }}`, `${{ steps.meta.outputs.tags }}` and `${{ matrix.name }}` (an empty value included); `RUN_SHA` other than `${{ github.sha }}`; an `if:` that does not require `github.ref == 'refs/heads/main'` as one of its top-level and-ed terms (any top-level `\|\|` is refused, so `github.ref == 'refs/heads/main' \|\| github.event_name == 'pull_request'` fails while `github.ref == 'refs/heads/main' && (...)` passes); no step before it running `install-tool.sh crane`. A missing `relscan` step or an unreadable file is a refusal. Exit 1 on any violation, each named; on success six lines, one per group of rules |
| `apply-tags.sh` | none; `IMAGE`, `DIGEST`, `TAGS`, `NAME`, `RUN_SHA`, `GITHUB_SERVER_URL`, `GITHUB_REPOSITORY`, `GITHUB_API_URL`, `GITHUB_RUN_ID` (digits, set by the runner) and, optional, `GITHUB_TOKEN` from the environment | Run by build.yml's step "apply definition-derived tags". Reads main's tip with `git ls-remote <server>/<repository> refs/heads/main` before any crane call, with definition-lib.sh's retries (`DHC_RETRY_RESTS`, 10 30 90 by default). A tip other than `RUN_SHA`: reads the files changed between the two from GitHub's compare API (`GET <GITHUB_API_URL>/repos/<repository>/compare/<RUN_SHA>...<tip>`, the token in a header file passed to curl as `-H @file`, never in its arguments; the same retries) and hands them to definition-lib.sh's `push_selection`; when one picks `NAME`, no tag moves, the `::notice::` skip naming the first such path goes to the log and the summary, exit 0; when none does, the tags move and `<NAME>: built from <run>, main moved to <tip> without changing <NAME> (Req 2.34)` goes to the log and the summary (Req 2.34). An unreadable tip or compare, or a compare answer that may be incomplete (not JSON, a status other than `ahead`, no files list, a file entry without a filename, 300 files or more), exits 1 with an `::error::` line and no tag moved. Then, still before any write, reads each tag with `crane manifest`: a tag not there yet (`MANIFEST_UNKNOWN`) is a first publish, any other failed read exits 1; a tag on another digest has its build commit read from BuildKit's provenance record in the index (the attestation manifest's SLSA v1 layer, read with `crane manifest` and `crane blob`; `buildkit_metadata.vcs.revision`, else `github_workflow_sha`); a `crane manifest` or `crane blob` failing on that record exits 1, no tag moved; a record naming no commit is treated as older, with a `::warning::` line. When that commit is `RUN_SHA`, the record's `github_run_id` is compared with `GITHUB_RUN_ID` as numbers: a later run moves no tag, the `::notice::` naming the tag and both run ids goes to the log and the summary, exit 0; the same or an earlier run lets the tags move; a record with no run id is treated as older, with a `::warning::` line. Otherwise that commit is ordered by `GET <GITHUB_API_URL>/repos/<repository>/compare/<RUN_SHA>...<that commit>`: `ahead` (the tag's build is newer) moves no tag, the `::notice::` naming the tag and that commit goes to the log and the summary, exit 0; `behind` or `identical` lets the tags move; `diverged`, any other status, an answer whose status cannot be read or an unreadable compare exits 1 with an `::error::` line (Req 2.34). Otherwise writes each tag with `crane tag <IMAGE>@<DIGEST> <tag>` in the order full version, major.minor, major (by the dots of the version before the first `-`, input order among equals), each read back with `crane digest` before the next; the first mismatch, failed write or failed read stops it with exit 1, an `::error::` line and the moved and not moved tags in the summary, no tag on both lines (Req 2.35, 2.36). Nothing is rolled back. A missing variable, a `DIGEST`, `RUN_SHA` or `GITHUB_RUN_ID` of the wrong shape, or a `TAGS` line that is not `<IMAGE>:<tag>` (blank lines skipped) exits 2 before anything is read or written |
| `release-policy.sh` | `<root> <query>` | The one reader of the policy's `release` section, the page switch included; a misspelt switch is a refusal (Req 2.13, 2.14, 2.17, 6.61, 7.7) |
| `unpack-provenance.sh` | `store <bundles> <repository> <digest>…` / `subjects <repository> <digest>…` | Names the provenance subjects for the action, and stores GitHub's signed provenance statement as one more layer of cosign's attestation manifest beside each digest; signs nothing (Req 2.27) |
| `check-provenance.sh` | `verify <root> <image@sha256:digest>`; `report <root> <image@sha256:digest>...`; `require <root> <image@sha256:digest>...` | `verify` is the release's self-check: cosign under the declared issuer and build identity, then the statement's builder identity, build type, source repository, workflow path and ref; exit 1 for a statement that fails, exit 2 when the check could not be made (Req 2.9, 2.28). `report` and `require` ask the same of several references for the rescan and print one line each, `covered` or `uncovered` with the reason: `report` ends with 0 whatever the answers, `require` with 1 after the last reference when one is not covered; both end with 2, before any reference is asked, when the check cannot be made (Req 2.29) |
| `render-verification.sh` | `[--check] [root]` | Renders the two Kyverno policies and the consumer recipe from the policy file (the recipe one step per declared attestation type, a variable per role a step names), the provenance rule where `release.provenance` is `required` and the provenance step unless it is `off`; every attestor's log address is `verification.rekor`, and a policy file without it ends the run with exit 2 naming the key before anything is written; `--check` fails on drift (Req 7.8, 7.9, 7.13, 2.25, 2.28) |
| `render-tracking.sh` | `[--check] [root]` | Renders the active set into Renovate's ignore block; `--check` fails on drift (Req 1.14) |
| `check-authenticity.sh` | `<root> <out.jsonl>` | Daily re-verification of every active definition's authenticity signal and the compat clocks (Req 3.10, 4.9). A signed tag also has to name itself: made up, cert-manager's signed tag of v1.21.2 hung under the name v1.21.4 fails with `it names tag v1.21.2`. A `chart.yaml` that does not parse is named on an `::error` line, recorded `ok: null` (not evaluated) and counted with the not measured, so the script exits 2 (Req 4.10, finding F58) |
| `check-alert-read.sh` | `<owner/repo>` | After each Renovate run: the token Renovate runs with, passed as `RENOVATE_TOKEN`, can read the repository's Dependabot alerts; a 401, 404 or plain 403 fails naming "Dependabot alerts: read", a rate limit is retried and named as one; the token goes to curl on stdin, never in its arguments (Req 3.14, review F14) |
| `pr-change.sh` | `<base ref> <head ref>`; `--compare <record file> <record file>` | A pull request's own change, for the commits between the merge base of the two refs and the head (Req 7.29). The first mode prints, per file, a header `<status> <old mode> <new mode> <path>` (added, deleted, modified; a rename is one deletion and one addition), then its removed and added lines in order, without line numbers and context, so a rebase that changes nothing leaves the record as it was; a binary file has its blob ids in place of lines. It exits 0, 2 for an unknown commit, and 1 when an argument is missing or the two refs share no commit. `--compare` compares two such records file by file: equal records print nothing and exit 0; each file whose record differs, or that stands in one record only, is named on its own line, exit 1; a record file that cannot be read exits 2. No command uses the script yet: the merge command (Req 7.29, task 34.16) will |
| `check-no-bypass.sh` | `<owner/repo>` | The identity behind the token in `RENOVATE_TOKEN` bypasses no ruleset GitHub applies to the default branch: each must answer `current_user_can_bypass: "never"`. Exit 1 for any other answer, 2 when something cannot be read or is not there; the token goes to curl on stdin, never in its arguments (Req 3.17). renovate.yml runs it before Renovate starts |
| `actions-alerts.sh` | `<owner/repo> <out.md>` | The rescan's report of the open Dependabot alerts in the actions ecosystem, read with ALERTS_TOKEN (the rescan's workflow token), every page: one issue `actions alert: <package> <GHSA id>` per alert, filed or updated (labels `security`, `actions-alert`), one line each in the report; a failed read fails by name and is never "no alerts" (Req 3.14, review F14) |
| `check-attestation-count.sh` | `<enumeration.tsv> <out.json>` | Exactly one OpenVEX attestation on every tag-referenced digest and platform manifest (Req 6.44, 6.45) |
| `check-governance.sh` | `<rulesets-dir> <owner/repo> <out.json>` | Committed rulesets against the live ones, both directions, and private vulnerability reporting, through anonymous reads; a rate-limited read waits for the reset and is made again (Req 9.3, 9.9) |
| `preflight.sh` | `<owner>/<repository> [root]` | The command a person runs before the first run of a new or copied catalogue, and after a setting changed: one pass of reads over GitHub that changes nothing there (Req 7.21), for the list under [Operator setup](#operator-setup). Without a root it reads the repository it lies in. One line for each declared secret of the repository, each declared environment and its rules (asked is the default branch alone, no reviewers, no wait timer), each declared secret of an environment, the deploy keys where a committed ruleset lets a deploy key through (asked is exactly one with write access), private vulnerability reporting and each committed ruleset (both from the record of `check-governance.sh`, which it runs once), each committed ruleset's bypass list (who may push past it, read with the token and held against the committed file), each ruleset GitHub holds that no committed file asks for, public while `release.public` is true, issues, the page's source while `release.page` is true, and Dependabot alerts; then the closing line `preflight: <N> ok, <N> missing, <N> not read`. The names of secrets and environments are compared without regard to case. The token is that of `GH_TOKEN`, else of `GITHUB_TOKEN`, and goes only on the reads GitHub refuses without one and on the read of each bypass list, which GitHub withholds without one; no redirect is followed, the scripts it runs get no token, and nothing is imported from the folder it is called from. Exit 0 where every line is `ok`. Exit 1 where a line is `missing`: each names what GitHub holds instead and the address where a person sets it, for example `missing   environment drill-absent (rescan.yml job drill): GitHub holds no environment of this name; create it at <web>/settings/environments`, or `missing   bypass list of ruleset status-data-writer (.github/rulesets/status-data-writer.json; Req 9.8, register row M15): committed DeployKey (always), live none; edit it at <web>/settings/rules` (Req 7.22). Exit 2 where nothing is missing and a line is `not read`, which is never counted as held (Req 7.23); its reasons: `GitHub answered 403 and asks for the permission secrets=read` (the token lacks that permission), `no token given (GH_TOKEN or GITHUB_TOKEN) and GitHub asks for one here`, `GitHub shows no repository <owner>/<repository> without a token, so it is private or the name is wrong` (the lines read without a token; the line for public is then `missing`), `GitHub answered 404 for a repository it does not show without a token: alerts are off, or the token does not see the repository` (the alerts line for such a repository), `GitHub answered 404, and whether it shows the repository without a token was not read: alerts are off, or the token does not see the repository` (the alerts line where the read of the repository gave no answer), `GitHub answered without the bypass list (no bypass_actors), so it withholds the list from this token`, `GitHub holds none or several active rulesets of this name, so no bypass list was read`, `the committed file holds no bypass list (no bypass_actors), so none was read`, `GitHub answered <status>` with GitHub's message where it gives one, `GitHub answered 301 and no redirect is followed`, `no answer from GitHub (<error>)`, `GitHub's answer has not the awaited shape (<what>)`, `GitHub's rate limit is spent, its reset <n> seconds away, beyond the bound of <bound> seconds` (a spent limit is waited out inside `DHC_GOVERNANCE_MAX_WAIT` seconds, 3900 unless set, at most twice for one read, each wait with one line on standard error; the other causes are an answer that names no reset, a limit still spent after two waits and a wait that failed), `scripts/check-governance.sh could not read it without a token; run it for the cause`, `scripts/check-governance.sh left no record that can be read; run it for the cause`, and for a committed ruleset file whose name another file carries `<path> holds the same name, and the governance check compares one file for each name`. Exit 3 where it gives no verdict. It cannot start, with one line on standard error, nothing on standard output and no request sent: `preflight: usage: preflight.sh <owner>/<repository> [root]`, `'<name>' is no <owner>/<repository>`, `no policy file at <root>/catalogue-policy.yaml`, a policy file or a committed ruleset file that `has not the awaited shape (<what>)` or that `cannot be read (<the system's reason>)`, `scripts/release-policy.sh says neither true nor false for release.<switch>; run it for the cause`, `DHC_GOVERNANCE_MAX_WAIT is '<value>', which is no whole number of seconds`, `DHC_GITHUB_API is '<value>', which is neither https nor this machine, so the token would travel unprotected`, `the token in GH_TOKEN holds a character no token holds (a line end, a space or a character outside ASCII), so nothing was sent; give it as one line of plain characters` (no part of the token is printed), `Python's yaml module (PyYAML) is not installed for python3, and the policy file cannot be read without it; install it, for example with pip install pyyaml`. Or it stops on an error of its own: `preflight: stopped by an error of its own (<kind>, line <n> of its Python part); its text is withheld, since it could hold the token, and no line above is a verdict` |
| `check-revocations.sh` | `<revocations.yaml> <enumeration.tsv> <out.json>` | No catalogue tag references a revoked digest (Req 9.7) |
| `check-inactive-digests.sh` | `<root> <enumeration.tsv> <previous-status> <out.json>` | No inactive definition gained a digest or a tag since the last published status (Req 1.15, the detective half). `<previous-status>` is the directory with the status branch's files, `index.json` and the files it names, or, while there is no branch, the status issue's body as a file; an index that does not parse, or a file it names that is missing or does not parse, fails by name |
| `fetch-sboms.sh` | `<root> <enumeration.tsv> <out-dir>` | The attested CycloneDX SBOMs of the supported set, read through verification against the declared identities (Req 6.58) |
| `reattest.sh` | `<root> <enumeration.tsv> <out-dir>` | Attests each platform manifest's scan report when it says something new, and re-attests each digest's OpenVEX document on change, both replacing. The attested scan report is read once, through `cosign verify-attestation --offline`, and kept when it is the only one, `compare-scan-reports.sh` finds today's findings in it and it is younger than the policy file's `triage.report_max_age`; everything else, an unreadable report or a second one included, is signed, with one line saying why (Req 6.42 as amended 2026-12-21; until then every report was signed on every rescan). The record counts both, `reports_attested` and `reports_kept`. A previous OpenVEX document the registry shows, or cannot rule out, is read up to three times, and a digest whose previous document no attempt verifies fails by name, its document not re-attested. The definition a digest is compiled under is asked of `definition-of.sh`, never cut from the repository's name, so the exception file is the one the scan step used; a digest whose definition cannot be read fails by name before anything is attested for it, recorded as `failed:"definition unreadable"`. The reports and the work directory `reattest/<name>__<12 hex>` stay keyed by the repository's short name. `REATTEST_DEFINITION_OF` names another helper (the test seam; the workflow never names it, `lint-rescan-reads.sh` rule R9), and a run with it set says so once, in one `::notice::reattest: REATTEST_DEFINITION_OF is set: …` line on stderr. Every failure writes one line in `reattest.jsonl` whose `failed` names the step: `definition unreadable`, `scan report attestation`, `previous document unreadable`, `previous documents merge`, `compile` or `openvex attestation` (the last three since finding F71, Req 6.63: before, they wrote no `failed` line, so the lifecycle did not withhold that day's closes). A digest skipped for a missing report has its `.att` tag read once first, and its skip line carries what the registry shows as `openvex_before.index`: `openvex` 1 or more; 0 only when the tag is not there (`MANIFEST_UNKNOWN`) or its manifest's `layers` array holds no OpenVEX layer; -1 when the read failed otherwise, or exited 0 with a body that is not a manifest (an empty body, `null`, `{}`, no `layers` array, or not JSON), with the line `::warning::reattest: the .att manifest of <repo>@<digest> is not a manifest (not readable JSON, or no layers array), its attestations are counted as unknown` on stderr (finding F69, Req 6.64; review of PR C finding 4). Step 2 counts a digest's layers with the same read, so such a body is one the registry cannot rule out, never "no previous document" (Req 6.40). An example skip line: `{"repository":"ghcr.io/mm-weber/dhc/grafana","digest":"sha256:9f8e…","skipped":"missing report: sha256:… (linux/arm64)","openvex_before":{"index":{"openvex":1,"rekor":[4242]}}}`. The log asked whether a replaced entry is still retained is the policy file's `verification.rekor`; without it, without `triage.report_max_age` or without a role that attests `vuln` the run ends with exit 2 naming what is missing, before anything is attested (Req 6.40, 6.42, 6.43, 6.58, 6.63, 6.64, 7.13; findings F25, F69, F71) |
| `read-earlier-reports.sh` | `<root> <enumeration.tsv> <reattest.jsonl> <out-dir>` | The scan reports attested before today, for the issue lifecycle (track per-digest-lifecycle_20261218, task 26.3): for each supported digest whose `reattest.jsonl` line says `failed` at `definition unreadable` or `scan report attestation` (its scan reports not attested today), the report attested earlier to each of its platform manifests, read only through `cosign verify-attestation --type vuln --offline` against the identities of the roles `catalogue-policy.yaml` admits for `vuln` (offline: no call to the transparency log, measured 2026-12-18), the bare predicate written to `<out-dir>/sha256-<hex>.vuln.json` for `cmd/rescan-lifecycle --earlier`. Nothing is read for a digest that failed at its OpenVEX document or is not supported. A read that does not verify is tried three times (`READ_EARLIER_REPORTS_RETRY_DELAY` seconds apart, default 10), then named in one `::warning::read-earlier-reports: no verifiable earlier scan report on <repository>@<manifest> (<platform>): …` line and skipped, exit 0: the lifecycle holds the closes and reopens that manifest bears on. A missing enumeration or record, or a policy file naming no issuer or no role that attests `vuln`, is exit 2 by name (Req 6.58) |
| `lifecycle-apply.sh` | `<dir> <commit>` | Applies what `cmd/rescan-lifecycle` decided: `<dir>` holds `actions.json` and `labels.json`, `<commit>` is the full sha of the status branch commit that holds the evidence files. It creates the declared labels, then closes, reopens and relabels with `gh`, each close and reopen comment ending with the link to its evidence file at that commit and the file's SHA-256. A failed `gh` call is named with its issue, the other issues are still applied, exit 1. With an empty `<commit>` it calls no `gh` and names each decision not applied, exit 1, or 0 when nothing was decided. Wrong arguments are exit 2. stdout is `closed=N`, `reopened=N` and `relabelled=N`, counting only issues applied whole (Req 6.52, 6.53, 6.56, 6.57, 6.72) |
| `file-cve-issues.sh` | `<issues.json> <aperture>` | Opens one cve issue for each entry of the reporter's list, after it has created the labels, one `severity:<name>` per severity of `<aperture>` (the output of `triage-policy.sh . aperture`, such as `CRITICAL,HIGH`); a label that cannot be created is no error. Each body goes to `gh` as a file (`--body-file`). An issue that is not opened is named by its finding's id in one `::error::` line with gh's message, the others are still opened, exit 1. An empty list calls no `gh`, exit 0. A set that cannot be read (a file missing or empty, anything but one list, an entry whose `cve`, `title` or `body` is no string or whose `labels` is no list of strings) or a wrong call is exit 2 before `gh` is called. stdout is `filed=N` and `failed=N`; a refusal prints neither (Req 6.3, 6.49, 6.76) |
| `npm-audit-signatures.sh` | `<dir>` | validate's signature check of an npm tree (review F29, Req 7.5): runs `npm audit signatures` in `<dir>` (`test/renovate`) and returns its verdict, output and exit code unchanged. When npm fails with a registry read error and nothing else (its first `npm error code` line names `FETCH_ERROR`, a timeout, a reset or refused connection, an unreachable host, a failed name lookup, `E408`, `E429` or `E5xx`; the list is `READ_FAILURES` in the script) no signature was judged, so the whole check is run again by the one retry rule (rests of 10, 30 and 90 seconds, `DHC_RETRY_RESTS`), one line per retry on stderr, each retry with an empty npm cache of its own so that it reads the registry and not npm's cache of the failed attempt. A refused or missing signature (npm's verdict headline in the output, whatever stands beside it) and any other failure are returned at once and never retried; a pass is always one complete clean run. Still unread after the last attempt: `::error::npm-audit-signatures: the registry could not be read in N attempts (...); the signatures and attestations of <dir> were not judged (Req 7.5)`, exit 1. Found on 2026-12-07, when the registry answered one attestation read with the text "OK" where JSON belongs |
| `one-image-checks.sh` | `<tree> <label>` | Runs in the tree every `run:` step of its own `.github/workflows/validate.yml`, one after another, as GitHub would, and names every one that fails with the label and its scripts (Req 7.25, 7.26). Left out, each named with its reason: an action; a step whose `if:` names `github.event_name`, which compares with a base; a step whose `if:` asks for an earlier step that did not pass; the job that calls this script, and a job that needs that one. It refuses, before any command runs, what it does not know how to run as GitHub does: another expression, another `if:`, another key of a step, a job or the workflow. Exit 0 when a step ran and none failed, 1 when one failed or none ran, 2 for usage or a refusal |
| `one-image-copy.sh` | `off\|removed <new directory> [root]` | Writes a copy of the tree that keeps one definition, the first of `active_set`, as a git repository of one commit (Req 7.25). `off` takes the other active definitions out of `active_set`, `products`, `smoke` and `proofs`; `removed` also deletes their directories, the charts that do not deploy the kept one, their accepted-risk files and their VEX statements. Every other line of the policy file stays as it is, and the tracking block of `renovate.json5` is rendered again. Files git ignores (`.keys/`) are never copied, and the tree it reads is never written. Exit 2, nothing written: a directory that exists or lies inside the tree, a root that is no git repository, a policy file that cannot be reduced by whole lines |
| `open-cve-issues.sh` | `<map\|ids\|bodies\|filed>` | The rescan's read of the issues labelled cve: `map` prints finding id to issue URL of the open issues for the compile, `ids` the ids of the open issues (the dedup's read until F76), `bodies` each open marked issue's number, id and body for the step that fills in the EPSS and KEV cells, and `filed` the ids of every cve issue, open or closed, for the dedup (F76, Req 6.65), read from every page of GitHub's plain list with pull requests left out, so no limit applies; a failed read is retried, then fails by name and prints nothing, never an empty answer; a read of `map`, `ids` or `bodies` that comes back with as many issues as its limit of 500 fails by name too, because the list may be cut (Req 6.3, 6.37) |
| `status-issue.sh` | `<body-file> <month>` | The rescan's lookup of the month's "Catalogue status" issue (`<month>` is `YYYY-MM`, the run's UTC month; anything else is a usage error, exit 2), found in GitHub's plain list of the issues, open and closed (every page, pull requests left out), by the marker in its body, its month by a second marker; no title, label or search is involved: prints `current N` (the month's issue), `rollover M` (the latest earlier month's issue, else the legacy issue with no month marker) or `none`, then `close K` for every other marked issue still open and `legacy K` for each legacy issue among them (so the caller retitles it whatever the first line, review of PR B finding 2), and writes the body of N or M to the file (empty with `none`); a failed lookup is retried, then fails by name and writes nothing, never `none`; it refuses by name more than one legacy issue, a month marker that is not `YYYY-MM`, two issues naming one month, a month later than the run's, and the month's issue closed, each refusal naming the markers to remove without their comment delimiters; a body file that cannot be written fails by name, nothing is printed and no temporary file and no new body file is left behind, a body file that existed before keeps its old content (findings F4, F72; Req 6.46, 6.47, 6.66, 6.67) |
| `status-publish.sh` | `<answer-file> <body-file> <month> <previous-body-file>` | The rescan's publish of the month's "Catalogue status" issue, run by the step "catalogue status, published to the status issue (Req 6.47)" as its one command: reads the lookup's whole answer first (`current N`, `rollover M` or `none`, then `close K` and `legacy K` lines) and refuses by name an answer it cannot read; `current` edits N's body; `rollover` and `none` create "Catalogue status YYYY-MM" (label `status`) first, and only then M and every `close K` get the comment "Closed at the monthly rollover; continued in #NEW", the legacy title "Catalogue status (legacy, to YYYY-MM-DD)" when they are the legacy issue (a `legacy K` line, or M whose previous body has no month marker), and are closed; each failure exits 1 naming the issue, a failed create touching nothing; one stdout line `url=<issue url>` for the step's outputs; four arguments (else exit 2) and a month `YYYY-MM` (else exit 2) (finding F72, review of PR B finding 3; Req 6.47, 6.66, 6.67) |
| `status-branch.sh` | `fetch <branch> <dir>` or `commit <branch> <dir> <message>` | The one reader and writer of the branch that holds the status data. `fetch` writes the branch's files into an empty directory and prints `present <sha>`, or `absent` when origin has no such branch; a read that fails is exit 1, never `absent`. `commit` makes the branch hold exactly the directory's files, as one commit on its tip or as its first commit, pushes it without force and prints `committed <sha>`, or `unchanged <sha>` when nothing differs. It refuses `main` and origin's default branch (exit 2) and, before any push, a directory without an `index.json` that parses or without a file the index names (exit 1) (Req 6.47, 6.67) |
| `epss-lookup.sh` | `<cves-file> <out.json>` | The rescan's EPSS lookup: one request to the address the policy file declares as `feeds.first-epss` (FIRST.org's API) for the lines of the file that start with `CVE-` (a GHSA id is never sent); curl follows redirects and retries every kind of failure (`--retry 3 --retry-all-errors`). The answer is kept only when it is a JSON object with a `data` list and its `total`, when it is a number, is not larger than the length of that list (a larger `total` means the API's page size cut the answer: incomplete). No CVE id: `{"data":[]}` without a request. A failed lookup leaves no output file, removes an earlier one, warns and exits 3, so the caller files the issues with the EPSS cell "unavailable". An ids file it cannot read: one error line naming it, exit 2, no request and no output file. A policy file that declares no address under `feeds.first-epss`: one error line naming the key, exit 2, no request and nothing written, on a day with nothing to ask too (finding F18; Req 6.3, 7.13) |
| `definition-of.sh` | `<repository> <index-digest> [root]` | Which definition (the directory under `image/`) built the index a repository holds under a digest, read with crane from the BuildKit provenance statement every platform of the index carries (the field `vcs:localdir:dockerfile`); prints the directory's name. Two definitions can publish to one repository, so the repository's name does not say it. The platform manifests are walked, not the records found, so a platform without a record never passes on its neighbour's. Refuses by name, exit 1, nothing on stdout and one `::error::definition-of:` line on stderr, in twenty cases. Fourteen are a build record that cannot be read as one: the index is not of the expected shape; it lists no attestation manifest; it lists an attestation manifest or a platform manifest under a digest that is not `sha256:<64 hex>`; an attestation manifest refers to a digest of another form, or to one the index does not list as a platform manifest; a platform manifest has no build record; an attestation manifest is not of the expected shape, has no provenance layer, has more than one, or names its layer by a digest of another form; the statement is not of the expected shape, has no `vcs:localdir:dockerfile` field, or has it empty. Four are about the answer: the platforms disagree, the value is not `image/<one name>`, `image/<name>/image.yaml` does not exist, or it publishes to another repository. Two are about the read itself: a registry read that fails, or answers with anything but one JSON document, is retried (rests of 10, 30 and 90 seconds, `DHC_RETRY_RESTS`) and then fails by name, and a reference the registry says it does not hold (`MANIFEST_UNKNOWN`, or `BLOB_UNKNOWN` for a statement) is refused after the one call, without a retry. An unchecked value from the registry is shown as JSON, cut at 200 characters; a verified digest is shown bare; crane's own error line has carriage returns removed and is cut at 500 characters. A digest that is not `sha256:<64 hex>` is never handed to crane. Fewer than two or more than three arguments: exit 2 and `usage: definition-of.sh <repository> <index-digest> [root]`. Called by the rescan's scan step and by `reattest.sh` (finding F25; Req 6.38, 6.41, 6.51) |
| `check-unscanned.sh` | `<record file>` | The rescan's last step: fails the run naming each platform manifest whose scan failed today, whose digest's VEX compile failed or whose digest's definition could not be read; a missing record fails by name too (Req 2.22, 6.3, 6.42) |
| `vex-consumer.sh` | `<consumer> <out.jsonl> --root <dir> (--report <trivy.json> \| --scan <ref> …)` | One adapter per declared consumer, emitting the normalised suppression shape (Req 9.11); its trivy starts as `scan-image.sh` starts it, with an empty ignore file (Req 6.70) |
| `vex-portability.sh` | `--root <dir> --label <l> --out <md> --json <auth.jsonl> [<other.jsonl>…]` | The portability block: agree, DIVERGENCE, absent per statement and consumer (Req 9.12) |
| `portability-step.sh` | `<out-dir> <outputs-file>` | The rescan's VEX portability step, run by `rescan.yml` from the repository root (Req 9.12; findings F33, F34): for each authoritative report in `<out-dir>/trivy` it normalises the report through `vex-consumer.sh --report` (no second Trivy run), scans the same manifest with each other declared consumer and the digest's compiled documents, and appends one section to `<out-dir>/portability/block.md` through `vex-portability.sh`; the counts go to `<outputs-file>` as `blocks=`, `divergences=` and `unmeasured=` lines. A report that is not JSON or names no artifact, a failed authoritative normalisation, a manifest left without its section, and a divergence under `consumers.gating` each fail by name, exit 1 at the end, the other manifests still compared; a consumer whose scan produced no record is a warning and counts as unmeasured |
| `consumer-smoke.sh` | `--root <dir> --readme <file> --ref <digest> --out <md> --json <f>` | The README's verify recipe, its published commands run unchanged, one step per shell, against one supported digest (`REF` set to it), the provenance step among its steps; the report names each step with its result (ok or failed), the exit code of a failed step stands in its error line (Req 9.13). Before the first step it runs `trivy-env-check.sh` on the root and refuses to run the recipe while a `TRIVY_` setting other than the declared database address is in the step's environment (Req 6.70); the recipe already runs in an empty folder, so no file of the repository reaches it. A refusal writes both reports anyway, `{"ran": false, "reason": ...}` and a "recipe: not run, because ..." line, and the rescan's summary says the smoke was not run and why instead of counting zeros (rule R10) |

### Renovate managers

`renovate.json5`: `enabledManagers: ["custom.regex", "github-actions", "gomod", "npm"]`
(review D4; npm since review F29): the regex managers below, the built-in one for the SHA-pinned
Actions, the built-in one for the two Go modules and the built-in npm one for
`test/renovate/package.json` alone. One manager per pin
surface; every regex manager is fixture-tested in both directions:

| Surface | Shape | Datasource | postUpgradeTask |
|---------|-------|------------|-----------------|
| From-source definitions | `url: git+https://…#vX.Y.Z` | github-tags | `refresh-definition.sh` |
| grafana repackage | versioned tarball URL (custom `versioningTemplate` — semver build metadata ordered as a 4th component, so `+security-NN` releases rank); patches on the adopted line flow, minors wait in the dashboard, one PR per minor stream: the definition rides Grafana's stable maintenance track (register row M24) | github-releases | `refresh-grafana.sh` |
| Build layer | `syntax=` / `uses:` / `GOLANG_REFERENCE` tag@digest | docker (dhi.io, authenticated) | none — reviewed by hand |
| Chart image pins | digest-keyed values (cert-manager ×3, hardened-app) and tag@digest values (grafana, valkey), capturing tag *and* digest so same-tag rebuilds propagate | docker (ghcr.io) | none; digest-only bumps automerge (Req 3.12) |
| Chart versions | `upstream:` block in `chart/<name>/chart.yaml` (name, repository, version, and `sha256` captured as the digest, so it moves with the version; a block without it is not matched) | helm (the chart repository; its index digest for the new version) | none; never automerged (Req 3.11) |
| Tool pins | `*_VERSION=` blocks in the two install scripts (trivy, grype; kind, kyverno, helm, ct, syft, crane, vexctl, cosign, lychee) | github-releases | none: the sha256 refresh is human |
| Workflow env pins | `# renovate:`-marked `*_VERSION:` (govulncheck) | go | none |
| Validator npm tree | `test/renovate/package.json` (renovate, json5; built-in `npm`, the lockfile rewritten in the same pull request), grouped with the bot image below, whose version `lint-pins.sh` holds equal (review F29) | npm | none; reviewed |
| Images the Actions run (review F30) | `image=moby/buildkit:<tag>@<digest>` and `image: tonistiigi/binfmt:<tag>@<digest>` in `build.yml`; `renovate-version: <version>@<digest>` in `renovate.yml`, looked up as `renovate/renovate` on Docker Hub so its release date is known; each waits three days | docker | none; reviewed |
| Go toolchain (review F30) | `GOTOOLCHAIN: go<version>` in the workflows and the `GOTOOLCHAIN=go<version>` each Go job writes to `GITHUB_ENV` right after setup-go (which writes `GOTOOLCHAIN=local` there), grouped with the go.mod `toolchain` lines (`gomod`), which `lint-pins.sh` holds equal | golang-version | none; reviewed |
| Probe image | `PROBE_IMAGE:` tag@digest in `e2e.yml` (test scaffolding); not aged, it publishes no release timestamp (Req 3.7) | docker (ghcr.io) | none; reviewed |
| GitHub Actions | every `uses: owner/repo@<sha> # vX.Y.Z` (built-in `github-actions` manager); versioned runners (`runs-on: ubuntu-24.04`) through the same manager, not aged (no release timestamp, Req 3.7); a vulnerability alert on an Action opens no PR, the daily rescan files an issue `actions alert: <package> <GHSA id>` instead (Req 3.14, review F14) | github-tags (runners: github-runners) | none: the refresh rule matches files under `image/` only (review F12; before, `actions/checkout` v7.0.1, #441, opened with a failed renovate/artifacts status from `refresh-definition.sh .github/workflows`); reviewed, never automerged |
| Go modules | `test/go.mod`, `triage/rescan/go.mod` (built-in `gomod`, `gomodTidy`); the `go` directive (golang-version datasource) waits three days like every version (review F13); `k8s.io/**` not offered on its own, the harness's client libraries follow `sigs.k8s.io/e2e-framework` (PR #200, 2026-09-10); a GitHub vulnerability alert on any Go module, direct or indirect, opens a `[SECURITY]` fix PR outside the limits (`vulnerabilityAlerts`, Req 3.14) | go, golang-version | `sync-go-version.sh` (moves the workflows' `go-version` with a raised `go` line, Req 3.20); reviewed |
| Python CI deps | `.github/requirements-ci.txt` | pypi | none — hash refresh is human |

Scope: the active set (`catalogue-policy.yaml` `active_set`, Req 1.14) is
rendered into the delimited `ignorePaths` block of `renovate.json5` by
`scripts/render-tracking.sh`, one glob per inactive definition directory and
per chart deploying no active definition, so no bump opens for a frozen
definition; validate fails on drift, and a bump that reaches a frozen
definition anyway fails validation by name (Req 1.16). Grouping:
cert-manager's three definitions move as one PR; valkey runtime +
compat move as one PR. Majors wait behind Dependency Dashboard approval (register M9);
automerge is limited to digest-only chart image pin bumps and, once the
maintainer has merged two that the approval job approved, from-source patch
bumps, both approved by `renovate-approve.yml` and on green CI (Req 3.5, 3.18); every third-party version bump waits its
three-day minimum release age first, except the probe image and versioned
runners (no release timestamp) and a vulnerability alert's fix (Req 3.7).

### Requirements map

| Requirement | Enforced / implemented by |
|-------------|---------------------------|
| **Req 1** — Image definition catalogue | `image/*/image.yaml` · `lint-pins.sh` · frontend compile in build.yml · `verify-arch-pins.sh` · ADR 0001 |
| **Req 2**: Build & release | build.yml release arm: push + cosign + Syft SBOM + provenance; tags from definitions; a failed leg publishes nothing from it · `apply-tags.sh` moves the tags unless a newer commit on main changes the definition, full version first, each read back (Req 2.34 to 2.36), and the release job's per-definition concurrency group, both held by `lint-release-steps.sh` (Req 2.33) · `lint-removed.sh` and `check-removed.sh` for a published pair that leaves the tree (Req 2.31, 2.32) |
| **Req 3**: Upstream tracking | renovate.yml (4h cron; Req 3.1: at most 6h) · renovate.json5 managers · refresh tasks · manager fixtures · Dependency Dashboard · three-day quarantine · declared authenticity signals (bump, PR, daily) · chart-version manager |
| **Req 4** — Chart adaptation | `chart/*/` overlays + READMEs · chart.yml render + Kyverno gate · compat decision protocol |
| **Req 5** — Integration tests | `test/` Ginkgo suite · e2e.yml kind matrix · upgrade path on both bump shapes · diagnostics artifacts |
| **Req 6** — CVE triage | Scan gate + rescan cron · `triage/` two lanes, three published verbs · compile-vex (affected from exceptions, carry-forward) + both lints · govulncheck evidence · re-attestation replacing, exactly one OpenVEX per digest · issue filing, closing and reopening on evidence · the catalogue status issue · the catalogue page on GitHub Pages (Req 6.61, 6.62) |
| **Req 7** — Conventions & enforcement | `docs/CONVENTIONS.md` · validate.yml battery · PR template · pinned + verified tool installs with managers over the pins |
| **Req 9**: Catalogue posture | `SECURITY.md` · `lint-governance-policy.sh` in validate · `check-governance.sh`, `check-revocations.sh`, `check-visibility.sh`, `check-removed.sh`, `verify-catalogue.sh` in the rescan · the declared consumers, the portability block and the smoke test · the manual-controls register · the trust-boundary table · `lint-log-anchors.sh` |
| Req 8 | Retired 2026-08-26: the operating-environment guidance lives in CLAUDE.md and the design's Development Process section |

### Troubleshooting

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `build`, step "start the image once, before it is scanned (Req 5.11, 5.12)": `::error title=smoke::<name> linux/amd64: did not print '<text>' (Req 5.12)`, the image's lines under it behind `\| ` | The image built does not start, or starts and prints something else: a library or file missing from the definition's package list, an entrypoint that changed, or an upstream release that prints its version in another form | Read the first lines under the error: a loader's message (`Error loading shared library ...`) names what is missing; add the package. If the image is sound and the text changed, change the check under `smoke:` in the same pull request (a changed check builds its definition, Req 5.14). Reproduce with `scripts/smoke.sh . <name> <local image> linux/amd64` |
| The same step, or "start every platform once, before it is scanned (Req 5.11, 5.12)" on main: `docker could not start <ref>, so it never printed '<text>'` | `docker run` itself refused: the reference does not resolve, or the platform cannot run on the runner | The lines under the error are docker's own. On main the digest stays pushed and untagged; fix the cause and run the release again |
| `validate`, step "every active definition holds its smoke check (Req 5.13)": `::error file=catalogue-policy.yaml::lint-smoke: <name>: ...` | An active definition without a check under `smoke:`, a check left for a definition outside the active set, or a field holding a line break | Add the check (the walkthrough's step 5 says how to find it), or comment the stray one out where it stands with the date and the pull request |
| Gate summary: *"Statements exist but suppressed nothing here"* | Inert VEX — wrong product purl, or a statement scoped to a tag this build is not | Copy the product identifier printed in the same summary; check the compile report's drop reasons |
| `validate` fails on a scanner/tool bump PR: *"no sha256 pinned for …"* | By design — the hash refresh is the human half of the pin | Run `scripts/check-pin.sh <tool> <version>` and record its last line ([Recording a tool's checksum](#recording-a-tools-checksum)) |
| `validate`, step "pin + definition lint against docs/CONVENTIONS.md (Req 1.6, 7.2, 7.4)": `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): floating reference '<ref>', pin by @sha256 digest (64 hex); only the frontend action form name/name@vN goes without one` | A `uses:` in the definition names an image without its digest, in block or flow style, for example `uses: golang:1.25-alpine`, `uses: library/golang:1.25-alpine` or `- {name: build, uses: dhi.io/golang:1.27}`. A Docker Hub short name is an image, not an action (review F5) | Pin the reference: `uses: dhi.io/golang:1.27.4-alpine3.23-dev@sha256:<64 hex>`. An action is written `<name>/<name>@v<N>`, `go/build@v1` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): vars: <KEY> holds the floating image reference '<ref>', pin by @sha256 digest (64 hex)` | A `vars:` value, top-level or under a build, is an image reference (a registry host with a dot, a path, a tag) without its digest, for example `GOLANG_REFERENCE: dhi.io/golang:1.27`; or a var named `*_REFERENCE` or `*_IMAGE` lacks a 64-hex digest whatever its value, for example `GOLANG_REFERENCE: golang:1.25-alpine`, `GOLANG_REFERENCE: dhi.io/golang` or `BUILDER_IMAGE: golang:1.25-alpine` (review F5) | Pin it as the `uses:` that reads it is pinned: `GOLANG_REFERENCE: dhi.io/golang:1.27.4-alpine3.23-dev@sha256:<64 hex>` |
| The same step: `::error file=image/<name>/image.yaml::pinning convention (docs/CONVENTIONS.md): definition is not readable YAML, so its uses: values cannot be checked (<parser message>)` | PyYAML cannot parse the definition, for example a flow list followed by indented block items. Its `uses:`, `vars:`, `repositories:` and tarball checks did not run | Fix the YAML (`python3 -c 'import yaml,sys; yaml.safe_load(open(sys.argv[1]))' image/<name>/image.yaml` shows the line), then run `scripts/lint-pins.sh` again |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): git source '<url>' carries no version ref (#v1.2.3 or #1.2.3); a branch or a missing ref is not a pin` | The `git+` url ends in a branch (`#main`) or has no `#` at all (review F6) | Name the release tag: `git+https://github.com/mm-weber/hardened-app.git#v0.1.1` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): git source checksum '<value>' is not a commit hash (40 lower-case hex)` | The `checksum:` in a `git+` source's own entry (above or below the url) is not exactly a commit hash, for example `checksum: main`, `checksum: abc` or 41 hex characters (review F6) | The commit the tag points at, 40 lower-case hex: `checksum: 4a12e725a55a520476eac1a4c123e8461024bbef` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): git source '<url>' has no checksum: of its own; every git source pins a commit checksum (40 lower-case hex)` | A `git+` entry under `files:` has no `checksum:` key; another file's `checksum:` later in the definition does not count for it (review F6). Example: hardened-app with its `checksum:` line deleted prints `git source 'git+https://github.com/mm-weber/hardened-app.git#v0.1.1' has no checksum: of its own` | Add the commit hash to that entry: `checksum: 4a12e725a55a520476eac1a4c123e8461024bbef` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): tarball url '<url>' does not name the target architecture; use ${target.arch} so each arch fetches its own pinned artifact` | A `cross-origin-checksum` definition's https url names one arch or none, for example grafana's alias `https://dl.grafana.com/oss/release/grafana-13.1.7.linux-amd64.tar.gz` (review F6) | The per-build url with `${target.arch}`: `https://dl.grafana.com/grafana/release/13.1.7/grafana_13.1.7_36414001255_linux_${target.arch}.tar.gz` |
| The same step: `::error file=image/<name>/image.yaml::pinning convention (docs/CONVENTIONS.md): no per-arch sha256 pin; a vars: value must pin amd64 and arm64 as '#{ target.arch == "amd64" ? "<64 hex>" : "<64 hex>" }'` | A `cross-origin-checksum` definition has no per-arch pin in `vars:`, for example grafana with `GRAFANA_SHA256` removed (review F6) | Put the pin back with both arches' sha256 from upstream's sidecars, and keep the `sha256sum -c` step that reads it |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): vars: <KEY> pins <arch> as '<value>', not a sha256 (64 lower-case hex)` | One half of the per-arch pin is not a full sha256, for example `"abc"` or an upper-case hash (review F6) | The arch's sha256 in 64 lower-case hex |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): vars: <KEY> pins arm64 first; write '#{ target.arch == "amd64" ? "<64 hex>" : "<64 hex>" }', the order verify-arch-pins.sh reads` | The per-arch pin tests `target.arch == "arm64"` first, an order `verify-arch-pins.sh` does not read (review F6). When it is the only pin, the line `no per-arch sha256 pin` above is printed too | Swap the halves: `'#{ target.arch == "amd64" ? "<amd64 sha256>" : "<arm64 sha256>" }'` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): vars: <KEY> is checked by no build step; a runs: line must pipe '${<KEY>}' and the download '<files: path>' into 'sha256sum -c' (or --check)` | No `runs:` line holds the pin var, the download's `files:` path and `sha256sum -c` (or `--check`) together: the `verify checksum` step was removed, pipes into something else (`> /dev/null`), checks another file, or has the hash written in place of the var (review F6). A definition whose download has no `path:` (refused by the row below) gets `the download it fetches` in place of the path, and its `runs:` line needs only the var and `sha256sum -c`. Example: grafana without its `verify checksum` step prints `vars: GRAFANA_SHA256 is checked by no build step; a runs: line must pipe '${GRAFANA_SHA256}' and the download '${source.dir}/grafana.tar.gz' into 'sha256sum -c' (or --check)` | Restore the step, as grafana has it: `echo "${GRAFANA_SHA256}  ${source.dir}/grafana.tar.gz" \| sha256sum -c -` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): tarball url '<url>' has no path:; every download lands at a named file, the one its 'sha256sum -c' step checks` | An https `url:` in a `cross-origin-checksum` definition has no `path:` beside it, so no named file holds the checksum step to the download (review F6). The checksum-step rule still applies. Example: grafana with its `path:` line removed prints `tarball url 'https://dl.grafana.com/grafana/release/13.1.7/grafana_13.1.7_36414001255_linux_${target.arch}.tar.gz' has no path:`; with its `verify checksum` step removed as well, `vars: GRAFANA_SHA256 is checked by no build step; a runs: line must pipe '${GRAFANA_SHA256}' and the download it fetches into 'sha256sum -c' (or --check)` follows | Put the `path:` back under the url, as grafana has it: `path: ${source.dir}/grafana.tar.gz`, and keep the step that checks that file |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::authenticity convention (docs/CONVENTIONS.md): dhi.io package repository '<url>' is not of shape dhi.io/apk/<distro>/<release>/main or dhi.io/deb/<distro>/main (Req 1.12)` | A `repositories:` list, in block or flow style, names an entitlement-gated dhi.io line, for example `repositories: [https://dhi.io/apk/alpine/v3.23/security]` or the single string `repositories: https://dhi.io/apk/alpine/v3.23/security`; or spells the host otherwise than `https://dhi.io/`, for example `https://DHI.io/apk/alpine/v3.23/security`, `https://dhi.io:443/apk/alpine/v3.23/security` or `http://dhi.io/apk/alpine/v3.23/security` (review F7) | Use the `/main` line, `https://dhi.io/apk/alpine/v3.23/main` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::image/<name>/image.yaml:<n>: <entry> is not an alpine repository (CONVENTIONS alpine-only, ADR 0001)` | A `repositories:` entry (top-level or a build's; block list, flow list or one string) does not hold the path segment `/alpine/v<M>.<m>/`: the rule is an allowlist (review F28). Example: `https://dhi.io/deb/bookworm/main` prints `https://dhi.io/deb/bookworm/main is not an alpine repository`, and so do `http://10.0.0.5/pool/main` and `https://apk.cgr.dev/chainguard`; `https://dl-cdn.alpinelinux.org/alpine/v3.23/community` passes | Use an alpine line, `https://dhi.io/apk/alpine/v3.23/main`; a deb definition needs ADR 0001 and the CONVENTIONS rule changed first |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::image/<name>/image.yaml:<n>: alpine releases <vA> and <vB> mixed in one definition's repositories: (CONVENTIONS alpine-only, ADR 0001)` | The definition's `repositories:` entries name two alpine releases; one definition builds on one release (review F28). The line is the first entry of the release that appears last in the file. Example: `.../alpine/v3.22/main` beside `.../alpine/v3.23/community` prints `alpine releases v3.22 and v3.23 mixed` | Name one release in every entry, the one the tags carry (`alpine3.23` for `v3.23`) |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::image/<name>/image.yaml:<n>: base is <base>, not alpine (CONVENTIONS alpine-only, ADR 0001)` | The `os-release:` id is not alpine (compared in any case: `Alpine` passes, `Debian` fails), or a `base:` names a debian, ubuntu, wolfi or distroless image (review F28) | Use an alpine base and `id: alpine`; a deb definition needs ADR 0001 and the CONVENTIONS rule changed first |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::image/<name>/image.yaml:<n>: release tag shape: '<tag>' is not <version>-alpine<M>.<m>[-<variant>] or its major or major.minor alias (<major>-, <major.minor>-) (CONVENTIONS Naming)` | A `tags:` entry is not the declared version with the alpine release the `repositories:` name and the `variant:` suffix, nor one of its two aliases (review F28). Example: hardened-app at 0.1.1 with `0.2-alpine3.23` prints `release tag shape: '0.2-alpine3.23' is not 0.1.1-alpine3.23 or its major or major.minor alias (0-, 0.1-)`; `v0.1.1-alpine3.23`, `0.1.1-alpine323` and `0.1.1-alpine3.22` on v3.23 fail the same way | Write the tags from `vars: VERSION`: `0.1.1-alpine3.23`, `0.1-alpine3.23`, `0-alpine3.23`, with `-dev` or `-compat` after each for that variant |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::image/<name>/image.yaml:<n>: release tags: tags: holds <k> tags, not the three major, major.minor, full (CONVENTIONS Naming)`, or `… tags: is not in the order major, major.minor, full (<major>, <minor>, <full>), got …` | An alias is missing, there is a tag too many, or the three stand in another order; `build.yml` reads the last one as the full release tag (finding F44) | Write the three in the order the line names, for example `0-alpine3.23`, `0.1-alpine3.23`, `0.1.1-alpine3.23` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::pinning convention (docs/CONVENTIONS.md): '# syntax=' names the frontend '<name>', a definition must name dhi.io/build` | The definition's first line names another build frontend; its digest being valid does not help (finding F40) | `# syntax=dhi.io/build:<tag>@sha256:<64 hex>` |
| `validate`, step "conventions steps run after an earlier failure (Req 7.17)": `::error file=…/validate.yml::lint-validate-steps: step '<step>' declares no if:; it needs if: …` | A step was added to the job `conventions` without the condition, so an earlier failure would hide it | Copy the `if:` line of the step above it; a condition of its own goes behind it as ` && (<condition>)` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::image/<name>/image.yaml:<n>: release tag shape: '<tag>' cannot be judged, variant '<variant>' is not runtime, dev or compat (CONVENTIONS Naming)` | The top-level `variant:` is none of the three the Naming rule knows, so no suffix can be derived | Use `runtime` (or no key), `dev` or `compat` |
| The same step: `::error file=image/<name>/image.yaml,line=<n>::image/<name>/image.yaml:<n>: ldflags version stamp <path>.<var>=<value> states <value>, the definition declares VERSION <version> (CONVENTIONS Upstream tracking)`, or `annotation <key> states <value>, the definition declares VERSION <version> (CONVENTIONS Upstream tracking)` | A bump moved `vars: VERSION` and left a `-X ...version=` stamp or a top-level annotation key ending in `.version` behind (review F28). Example: hardened-app at 0.1.1 stamping `-X main.version=0.1.0` prints `ldflags version stamp main.version=0.1.0 states 0.1.0, the definition declares VERSION 0.1.1` | Write the declared version into the stamp or the annotation (a leading `v` is ignored); for a Renovate PR, fix the refresh task that missed it |
| The same step: `::error file=chart/<name>/<path>::chart/<name>/<path>: chart directories hold only chart.yaml, README.md and config/values-hardened.yaml; upstream templates are never edited (CONVENTIONS Chart override style)` | A file other than those three sits in an adapted chart directory, one holding a lowercase `chart.yaml` and no Helm `Chart.yaml` (as `render-chart.sh` decides), dotfiles included (review F28). A `Chart.yaml` beside an `upstream:` key is read as adapted and is named this way. Example: `chart/valkey/templates/statefulset.yaml` added by hand, or `chart/valkey/.helmignore` | Remove the file and express the change as a value in `config/values-hardened.yaml`, with its deviation in the chart's README; if the chart cannot be adapted by values, that is a decision for the owner, not a template edit |
| The same step: `::error file=chart/<name>/<path>::chart/<name>/<path>: a symlink in an adapted chart; chart directories hold only chart.yaml, README.md and config/values-hardened.yaml; upstream templates are never edited (CONVENTIONS Chart override style)`, or `a symlinked directory in an adapted chart; ...` | A symlink, to a file or a directory, sits in an adapted chart directory; it is refused wherever it points (review F28). Example: `chart/valkey/templates` as a symlink to another directory | Remove the symlink; as the row above |
| The same step: `::error file=chart/<name>/chart.yaml::chart/<name>/chart.yaml: adapted chart without an upstream pin (CONVENTIONS Chart override style)` | An adapted chart directory's `chart.yaml` has no `upstream:` key or an empty one (review F28) | Put the pin back: `upstream:` with `name`, `repository`, `version` and `sha256`; an owned chart has a Helm `Chart.yaml` and no `upstream:` key |
| `validate`, step "every convention names its check or review (F28; Req 7.4)": `docs/CONVENTIONS.md:<n>: rule has neither Check: <path> nor Held at review (Req 7.4)` | A rule (a `- ` bullet at column 0 after the first `##` heading) carries no marker, typically a newly added rule | Add `Check: <path>` naming the file that fails CI on a violation, or `Held at review.` if nothing checks it; name a check only if it really enforces the rule |
| The same step: `docs/CONVENTIONS.md:<n>: rule has both Check: <path> and Held at review; keep one (Req 7.4)` | One rule carries both markers | Keep the one that is true; for a rule checked in part, keep `Check:` and say in lower case what is read at review |
| The same step: `docs/CONVENTIONS.md:<n>: Check: names no file in the repository: '<path>' (Req 7.4)` (or `(no path)`) | The path after `Check:` is missing, a directory, absolute or outside the repository, a script was renamed, or the path sits on the next line (it must follow `Check:` on the same line) | Correct the path, or move it onto the `Check:` line |
| The same step: `docs/CONVENTIONS.md:<n>: Check: <path> is not a check (scripts/, policies/, test/, .github/workflows/)` | The path names an existing file that is not a check: one outside `scripts/`, `policies/`, `test/` and `.github/workflows/` other than `chart/chart.schema.yaml` and `catalogue-policy.yaml`, for example `Check: README.md` or a rule naming `docs/CONVENTIONS.md` itself | Name the file that fails CI on a violation, or mark the rule `Held at review.` |
| The same step: `docs/CONVENTIONS.md: no rules found after the first '## ' heading (Req 7.4)` | No `- ` bullet at column 0 follows the first `##` heading, so there is nothing to judge; typically the rules were indented or the headings changed | Restore the rules as column-0 bullets |
| `PR body` workflow (`.github/workflows/pr-body.yml`, the required check `PR body`), step "PR body opens with a TL;DR and names requirement ids (F28; Req 7.4)": `::error::check-pr-body: the body does not open with a '## TL;DR' heading (its first non-empty line must be '## TL;DR', only Renovate's truncation note may stand above it; docs/CONVENTIONS.md, Pull requests)` | The pull request body's first non-empty line, once HTML comments, fenced code blocks and inline code spans are removed and blanks and a CR trimmed, is not exactly `## TL;DR`: for example `## Summary`, `TL;DR: adds the lint`, `## TL;DR: x`, `##TL;DR`, `# TL;DR`, `## TL;DR` only inside a fenced block, or an empty body. One note is passed over when it comes first, once, the one Renovate puts above a body it cut for GitHub's size limit: the line `> **Note:** This PR body was truncated due to platform limits.` (Renovate 42), or `> [!NOTE]` and directly under it `> This PR body was truncated due to platform limits.` (Renovate 45); any other line above the heading fails, that note twice or in other words included. No author is exempt; a Renovate body opens with the `prHeader` of `renovate.json5`, so a Renovate pull request failing here means that header was changed or overridden, or that Renovate now writes another line above it, for example a later version that words its truncation note differently (`test/renovate/managers.test.mjs` fails on that in the pull request that bumps Renovate) | Edit the body so it opens with `## TL;DR`; editing re-runs the PR body workflow only. For Renovate, restore the top-level `prHeader`; when Renovate writes another line of its own above it, the check, its suite and `docs/CONVENTIONS.md` follow the new wording, or the owner decides otherwise |
| The same step: `::error::check-pr-body: the body names no requirement id (a requirement such as 'Req 7.4' or a review finding such as 'F28'; docs/CONVENTIONS.md, Pull requests)` | Outside HTML comments, fenced code and inline code, the body names no `Req N.N` (both numbers; `Req 7` is not one) and no `F<n>` (an uppercase F standing alone, n at least 1; `xF28`, `F28a` and `F0` are not one). A disposition (`D1`), a task, an issue number or a commit hash does not count, nor does an id only in the template's comments or written in backticks | Name the requirement or finding the pull request serves as plain text, `Req 7.4` or `F28`; editing re-runs the PR body workflow only |
| `build`, step "verify per-arch pinned checksums": `::error file=image/<name>/image.yaml::<name>: authenticity class cross-origin-checksum (a repackaged tarball) needs per-arch pins, but no per-arch pinned url and checksum were found (review F6)` | A tarball definition has no url with `${target.arch}` or no pin of two 64-hex halves, so there is nothing to fetch and compare. Before 2026-12-02 the step printed "nothing to verify" and passed. `validate` names the same cause | As for the two rows above: the `${target.arch}` url and the per-arch pin |
| `build`, step "apply definition-derived tags (Req 2.7, 2.9)", green, but the tags did not move: `::notice::<name>: not tagged: built from <commit>, main is now at <tip>, which changes <name>: <path> (Req 2.34)` (both commits seven characters, the first changed path that picks the definition), the same line in the job summary | A newer commit on main than the leg's changes this definition's inputs, the paths a push to main picks it by (`push_selection`, today `image/<name>/image.yaml`): a bump merged while the leg ran, or this was a re-run of an older run. Example: `grafana: not tagged: built from a1b2c3d, main is now at e4f5a6b, which changes grafana: image/grafana/image.yaml (Req 2.34)`. The digest is signed and attested but untagged | None: that commit's own push run releases the definition (its leg waits in the same concurrency group). When the definition is no longer in the active set, that run leaves it out and its tags stay on the last good release, as deactivation wants |
| The same step, green with the tags moved, and `::notice::<name>: built from <commit>, main moved to <tip> without changing <name> (Req 2.34)`, the same line in the job summary | Main moved on while the leg ran, by a commit that picks no definition on a push: a docs merge, a build.yml change. Example: a docs merge at 04:55 during the nightly's grafana leg gives `grafana: built from a1b2c3d, main moved to e4f5a6b without changing grafana (Req 2.34)`, and grafana's tags move, since the merge's push run has no grafana leg | None: a note, not a fault |
| The same step: `::error::<name>: main's tip could not be read (git ls-remote <server>/<repository> refs/heads/main: <reason>, after <n> attempts); no tag moved (Req 2.34)` (reason `no refs/heads/main listed` when the answer lists no main) | GitHub did not answer the read of main's tip on any attempt (four by default, 10, 30 and 90 seconds apart). No tag is moved on an unknown tip | Re-run the failed job once GitHub answers; the tags stay on the last release until then |
| The same step: `::error::<name>: the change from <commit> to main's tip <tip> could not be read (<url>: <reason>, after <n> attempts); no tag moved (Req 2.34)`, or with `<url>: HTTP 403: <message>; hourly budget resets at <HH:MM>Z, not retried` in the brackets | GitHub's compare API did not answer on any attempt (four by default, 10, 30 and 90 seconds apart), or refused for an exhausted rate limit. No tag is moved on an unknown change set | Re-run the failed job once GitHub answers (after the reset time for a rate limit); the tags stay on the last release until then |
| The same step: `::error::<name>: <reason> (<api>/repos/<repository>/compare/<commit>...<tip>); no tag moved (Req 2.34)`, the reason one of `the compare status is <status>, not ahead: the build commit is not an ancestor of the tip of main`, `the compare lists <n> files, 300 or more, the most GitHub lists, so the change set may be cut short`, `the compare answer carries no files list`, `a compare file entry carries no filename`, `the compare answer is not JSON`, `the compare answer is not an object`, `the compare answer could not be read` | The compare answered, but its answer may not name every change: main was rewritten so the leg's commit is not behind the tip (`diverged` or `behind`), more than 299 files changed since the leg's commit, or the answer is not of the shape GitHub documents. The script never tags on a change set it cannot see whole | Dispatch `build` naming the image, which builds from the current tip; the tags stay on the last release until then |
| The same step, green, but the tags did not move: `::notice::<name>: not tagged: <tag> already serves a build of <commit>, newer than <leg's commit> (Req 2.34)` (both commits seven characters, the first tag in the order full version, major.minor, major that does), the same line in the job summary | A tag already serves a build of a commit newer than the leg's, read from BuildKit's provenance record of the tag's digest (`vcs.revision`, else `github_workflow_sha`) and ordered by GitHub's compare (`ahead`). Typically a re-run of an older leg: Monday's nightly, built from `9e8f7a6`, moved grafana's tags; a re-run of Sunday's failed grafana leg, built from `5d4c3b2`, gives `grafana: not tagged: 13.1.7-alpine3.23 already serves a build of 9e8f7a6, newer than 5d4c3b2 (Req 2.34)`. The leg's digest is signed and attested but untagged | None: the tags stay on the newer build, which this leg would have replaced with an older one |
| The same step, green, but the tags did not move: `::notice::<name>: not tagged: <tag> already serves a later build of the same commit (run <run id>, this is run <this run id>) (Req 2.34)`, the same line in the job summary | A tag already serves a build of the leg's own commit by a later run: the build record's `github_run_id`, compared with the leg's `GITHUB_RUN_ID` as numbers, is greater. Typically a re-run of an older run's failed leg after a later nightly of the same commit picked up a package fix: Monday's and Tuesday's nightlies build `3f2e1d0`, Tuesday's (run `40198765432`) moves grafana's tags, and a re-run of Monday's failed grafana leg (run `40112233445`) gives `grafana: not tagged: 13.1.7-alpine3.23 already serves a later build of the same commit (run 40198765432, this is run 40112233445) (Req 2.34)`. A re-run keeps its run id, so a re-run of the run that tagged moves the tags. The leg's digest is signed and attested but untagged | None: the tags stay on the later build, which this leg would have replaced with an earlier one |
| The same step, green with the tags moved, and `::warning::<name>: <tag> serves a build of the same commit whose record names no run id, treated as older` | The tag's build record names the leg's own commit but no `github_run_id` (or one that is not digits), so the two runs cannot be ordered. It is treated as older, so the tags move | None for one such digest. If it recurs on recent releases, read the record (`crane manifest`, `crane blob`) and check `.predicate.buildDefinition.internalParameters.github_run_id` |
| The same step: `::error::<name>: the build record of <tag> could not be read; no tag moved (Req 2.34)` | A `crane manifest` of an attestation manifest or a `crane blob` of a provenance layer of the tag's current digest failed: a registry outage, a refused token, a blob gone. No tag is moved without knowing which build the tag serves | Re-run the failed job once the registry answers; the tags stay on the last release until then |
| The same step, green with the tags moved, and `::warning::<name>: <tag> has no build record (published before provenance mode=max), treated as older` | The tag's current digest carries no BuildKit provenance record that names a build commit (no attestation manifest, no SLSA v1 layer, or no build commit in it; a record that cannot be read is an error, below), as for a digest published before the build attached `provenance: mode=max`. It is treated as older than the leg's build, so the tags move; a choice the owner may revisit | None for a digest from before `mode=max`. On a recent release, check that the build step still sets `provenance: mode=max` on main |
| The same step: `::error::<name>: what <tag> serves could not be read (<crane's error>); no tag moved (Req 2.34)` | `crane manifest <image>:<tag>` failed for a reason other than `MANIFEST_UNKNOWN` (a tag not there yet, a first publish): a registry outage, a refused token. No tag is moved without knowing what each tag serves | Re-run the failed job once the registry answers; the tags stay on the last release until then |
| The same step: `::error::<name>: <tag> serves a build of <commit>, whose order against <leg's commit> could not be read (<url>: <reason>, after <n> attempts); no tag moved (Req 2.34)`, or with `<url>: HTTP 403: <message>; hourly budget resets at <HH:MM>Z, not retried` in the brackets | GitHub's compare API, asked which of the two builds is newer, did not answer on any attempt (four by default, 10, 30 and 90 seconds apart), or refused for an exhausted rate limit | Re-run the failed job once GitHub answers (after the reset time for a rate limit); the tags stay on the last release until then |
| The same step: `::error::<name>: <tag> serves a build of <commit>; the compare status against <leg's commit> is diverged: neither build is newer (<api>/repos/<repository>/compare/<leg's commit>...<commit>); no tag moved (Req 2.34)`, or the same with `is <status>` for any other status the script does not know, or `is unreadable` when the answer is not JSON or carries no status | The two build commits are on separate histories (main was rewritten, or the tag was built from a commit no longer on main), or the compare answer is not of the shape GitHub documents. Neither build can be called newer, so no tag moves | Dispatch `build` naming the image, which builds from the current tip; the tags stay where they are until then |
| The same step: `::error::<name>: tag <tag> resolves to <digest read>, not the signed digest <signed digest>; stopped before <tags not written> (Req 2.36)` (`stopped before no further tag` when it was the last); the summary's `moved:` and `not moved:` lines | The tag read back right after its write names another digest: something else wrote it in between (a hand move, or a run outside the concurrency group). The tags before it are on the new release, the rest on the last good one | Find who wrote the tag (the registry's package page, the other runs); then re-run the leg (it moves no tag when a newer commit on main changes this definition) or dispatch `build` naming the image, which writes every tag again in order |
| The same step: `::error::<name>: writing tag <tag> from <image>@<digest> failed; stopped before <tags> (Req 2.36)`, or `::error::<name>: reading tag <tag> back failed; stopped before <tags> (Req 2.36)`, with crane's own error above it | A registry outage or refusal halfway through the tags. The full version tag is written first, so the tags already written are the most specific ones, and the aliases not written stay on the last good release; nothing is rolled back | Re-run the failed job once the registry answers |
| The same step: `apply-tags.sh: <VARIABLE> is not set`, `apply-tags.sh: DIGEST '<value>' is not a digest (sha256: and 64 lowercase hex digits)` or `apply-tags.sh: RUN_SHA '<value>' is not a commit (40 lowercase hex digits)` or `apply-tags.sh: GITHUB_RUN_ID '<value>' is not a run id (digits)`, or `apply-tags.sh: TAGS line '<line>' is not <image>:<tag>`, exit 2 | The step's `env:` lost a variable, an earlier step's output was empty, `GITHUB_RUN_ID` (a default variable of every runner, not passed in `env:`) was overridden, or a tag line is not in the image's own repository: a bare `9.1.3` (crane would read Docker Hub's `library/9.1.3`), or `ghcr.io/mm-weber/grafana:12` on valkey's leg. Nothing was read or written | Restore the step's `env:` (`lint-release-steps.sh` names a missing key or a value from elsewhere in validate); for a tag line, the meta step writes `<image>:<tag>` from image.yaml's `tags:` |
| `validate`, step "release steps stay stopped by a failed scan (Req 2.26)": `::error file=.github/workflows/build.yml::lint-release-steps: job 'release' has no concurrency group, so two runs can tag one definition at once; it needs a concurrency mapping with group: ${{ github.ref == 'refs/heads/main' && format('release-{0}', matrix.name) \|\| format('build-{0}-{1}', matrix.name, github.run_id) }}, cancel-in-progress: false and queue: max (Req 2.33)` | build.yml's release job lost its `concurrency:` block | Restore the block (build.yml, job `release`): the three keys the message names |
| The same step: `::error file=.github/workflows/build.yml::lint-release-steps: job 'release' has concurrency: '<value>'; concurrency must be a mapping with group, cancel-in-progress and queue, since a plain string leaves cancel-in-progress and queue at GitHub's defaults (Req 2.33)` | The block was written as `concurrency: release-${{ matrix.name }}`, a string, which GitHub reads as the group alone | Write the mapping of the row above |
| The same step: `::error file=.github/workflows/build.yml::lint-release-steps: job 'release' concurrency group '<group>' is the same for a pull request's leg as for a release on main, so a pull request's leg waits behind a running release of its definition and can cancel a waiting one or be cancelled by it; it needs group: ${{ github.ref == 'refs/heads/main' && format('release-{0}', matrix.name) \|\| format('build-{0}-{1}', matrix.name, github.run_id) }} (Req 2.33)` | The group is not split by `github.ref == 'refs/heads/main'`, for example plain `release-${{ matrix.name }}` | Use the group the message gives. The other group refusals: `does not contain matrix.name, so it does not key one queue per definition`, and by side `leaves matrix.name out of its refs/heads/main side`, `is unique per run on its refs/heads/main side`, `lacks github.run_id on its side for runs off refs/heads/main`, `leaves matrix.name out of its side for runs off refs/heads/main` |
| The same step: `::error file=.github/workflows/build.yml::lint-release-steps: job 'release' has cancel-in-progress: true; a leg cancelled halfway through its tags leaves them split, so it stays false (Req 2.33)`, or `::error file=.github/workflows/build.yml::lint-release-steps: a workflow-level concurrency block queues or cancels whole runs, every definition with them; the group belongs on the release job, keyed by matrix.name (Req 2.33)` | A cancelling group, or a group on the whole workflow | Remove `cancel-in-progress: true`, or move the group to the release job |
| The same step: `::error file=.github/workflows/build.yml::lint-release-steps: job 'release' concurrency has no queue: max, so GitHub keeps one pending job per group and a newer arrival cancels the one waiting (a re-run of an older valkey leg cancels a newer valkey release, which then never tags); it needs queue: max (Req 2.33)` | The group lost `queue: max`. Without it GitHub keeps one waiting leg per group, and a third arrival cancels it | Restore `queue: max` beside `cancel-in-progress: false` (GitHub refuses `queue: max` together with `cancel-in-progress: true`) |
| The same step: `::error file=.github/workflows/build.yml::lint-release-steps: step 'apply definition-derived tags (Req 2.7, 2.9)' must run exactly scripts/apply-tags.sh, with no expression in run: and no inline tagging (Req 2.34 to 2.36)`, or the same step named with `has no <keys> in env; scripts/apply-tags.sh reads them`, `sets RUN_SHA to '<value>'; it is github.sha, the commit the leg was built from`, `sets <KEY> to '<value>'; it is ${{ <source> }}` (`IMAGE` from `steps.meta.outputs.image`, `DIGEST` from `steps.build.outputs.digest`, `TAGS` from `steps.meta.outputs.tags`, `NAME` from `matrix.name`; an empty value is refused too), `does not require the condition github.ref == 'refs/heads/main' (it must be one of the and-ed terms of its if:, with no top-level \|\|), so a run off main could move a tag`, or `::error file=.github/workflows/build.yml::lint-release-steps: job 'release' has no step 'apply definition-derived tags', so nothing here holds how the tags move (Req 2.34 to 2.36)`, or `::error file=.github/workflows/build.yml::lint-release-steps: no step before 'apply definition-derived tags (Req 2.7, 2.9)' installs crane (install-tool.sh crane), which scripts/apply-tags.sh calls (Req 2.36)` | The tag step was edited or renamed: inline tagging, a missing variable, a value from another step, `RUN_SHA` from anything but `${{ github.sha }}`, the main-only condition dropped or or-ed with another (`github.ref == 'refs/heads/main' \|\| github.event_name == 'pull_request'`), or crane installed after it | Restore the step: `run: scripts/apply-tags.sh`, the five `env:` keys with the values the message names, an `if:` of the shape `github.ref == 'refs/heads/main' && (...)`, after step "install cosign and crane" |
| The same step: `::error file=.github/workflows/build.yml::lint-release-steps: step '<step>' has continue-on-error: '<value>', so GitHub counts it as passed when it fails and success() stays true for every step after it; … (F48, Req 2.26)`, or `… step '<step>' (id: smokerel) has continue-on-error: '<value>', so GitHub counts it as passed when a platform does not start, … (F48, Req 5.11)` | The release-time scan, a step after it, or the start-up check of every platform was given `continue-on-error:`. A failed scan, a failed gate or an image that does not start would then still be signed, attested and tagged. An expression is refused too, since its value is not known to the lint | Remove the key. If the step fails, clear what it names; the failure is what keeps the digest untagged |
| A release is out upstream but no Renovate PR appears for days | The three-day minimum release age (Req 3.7); the Dependency Dashboard lists it as pending | Wait; if it never ages, the datasource returned no timestamp, which is the point of `timestamp-required` |
| A bump of the runner (`runs-on: ubuntu-24.04`) or of the probe image (`PROBE_IMAGE`) appears as a PR the day the release is out | By design (Req 3.7 as amended 2026-12-03): they publish no release timestamp and are not aged; an Action, by contrast, waits three days like any github-tags release. Since task 21.5 a runner bump's PR is also red at validate's step "workflow settings vs policy file (Req 7.10)", naming e2e's job: Renovate moves the workflow line and not the job's entry in `catalogue-policy.yaml` | Review it at merge as any other. For the runner: the pin is held on purpose (kind issue 3795, the comment above the line in `e2e.yml`); once its lift condition holds, move `workflows.e2e.yml.jobs.e2e.runs-on` in the same PR, otherwise close it |
| `renovate`, step "the token Renovate runs with can read the Dependabot alerts (F14; Req 3.14)": `::error::check-alert-read: <owner/repo>: GitHub answered HTTP 403 to the Dependabot alerts request: the token Renovate runs with lacks 'Dependabot alerts: read', so Renovate opens no security fix pull request (Req 3.14)` (or HTTP 401, 404) | The App lost the "Dependabot alerts: read" permission, or the token expired (401; it lives one hour). Renovate itself only writes "Cannot access vulnerability alerts" to the Dependency Dashboard and carries on | Give the App every permission the [operator setup](#operator-setup) lists, accept the change on its installation, dispatch `renovate` |
| The same step: `::error::check-alert-read: <owner/repo>: the Dependabot alerts request got no usable answer: HTTP 429, GitHub's rate limit, after <n> attempts` (or `HTTP 403, GitHub's rate limit`, `HTTP 502`, a curl error) | GitHub answered with a rate limit (`x-ratelimit-remaining: 0` or a `Retry-After` header) or not at all on every attempt; this is not a missing permission | None if the next run passes; a rate limit that recurs means another job spends the token's budget |
| The same step: `::error::check-alert-read: RENOVATE_TOKEN is unset or empty; nothing to check the alert read with` | The step ran without the token of the step "ask GitHub for the App's one-hour token (Req 3.16)" | Read that step first; the App and its secrets are in the [operator setup](#operator-setup) |
| `renovate`, step "Renovate's identity bypasses no ruleset of main (Req 3.17)": `::error::check-no-bypass: <owner/repo>: ruleset <name>: current_user_can_bypass is "<value>", so Renovate does not start; take the identity off that ruleset's bypass list (Req 3.17)` | Renovate's App is on the bypass list of a ruleset of the default branch. | Take the App off that ruleset's bypass list |
| The same step: `::error::check-no-bypass: <owner/repo>: ruleset <name>: GitHub's answer holds no current_user_can_bypass; not read as no (Req 3.17)` | GitHub left the field out, as it does for an anonymous read, so whether the identity can bypass the ruleset is unknown | Check that the step before it got the App's token, then dispatch `renovate` |
| `rescan`, step "open Dependabot alerts in the actions ecosystem (F14; Req 3.14)": `::error::actions-alerts: <owner/repo>: the open Dependabot alerts could not be read after <n> attempts: HTTP 403 (does ALERTS_TOKEN hold 'vulnerability-alerts: read' (the workflow token) or 'Dependabot alerts: read' (a PAT)?)` (or HTTP 401, 404) | GitHub refused the rescan's workflow token, which reads the alerts through the permission `vulnerability-alerts: read` in rescan.yml's permissions block: the line was removed, or GitHub does not honour it for this repository. With `, GitHub's rate limit` in place of the parenthesis, a rate limit | Check that rescan.yml's permissions block carries `vulnerability-alerts: read` (and catalogue-policy.yaml's declaration with it); if it does and GitHub still refuses, set the step's `ALERTS_TOKEN` to `${{ secrets.RENOVATE_TOKEN }}` (one line; that PAT holds "Dependabot alerts: read"). The summary says "not read" for the day, and no alert is reported as absent |
| The same step: `::error::actions-alerts: <n> open issues came back, the limit of the read; the list may be cut, so no issue is filed (raise the limit in scripts/actions-alerts.sh)` | More open issues than the read's limit; filing on a cut list could duplicate an issue | Raise the limit in the script, or close stale issues |
| An open issue `actions alert: <package> <GHSA id>`, labelled `security` and `actions-alert` | GitHub reports a vulnerability on a pinned Action. Renovate maps no alert of the actions ecosystem to a manager, so no `[SECURITY]` PR opens (Req 3.14, review F14); the rescan updates the issue daily while the alert stays open | Bump the Action's `uses:` pin to a fixed release by hand, or dismiss the alert with its reason (register M25); then close the issue by hand once the alert is fixed or dismissed: the rescan files and updates these issues but never closes one |
| A Renovate PR on an Action (`actions/checkout`, `actions/upload-artifact`) carries a failed `renovate/artifacts` status and an "Artifact update problem" comment; the Renovate debug log shows `refresh: no image.yaml in .github/workflows` | Opened before review F12 (#441, #442): the definition refresh ran on every github-tags update, Actions included | Fixed by the refresh rule's `matchFileNames: ["image/**"]`: the task no longer runs on an Actions branch. After that fix is merged, Renovate rebases #441 and #442 once main moves, and the new commit carries no failed `renovate/artifacts` status. The old "Artifact update problem" comment stays until someone deletes it: Renovate removes that comment only on a run that updated artifacts without an error (Renovate 41.173.1, `workers/repository/update/branch/index.js`), and an Actions branch updates none. If it recurs, `managers.test.mjs` fails first |
| A Renovate run's log ends a branch with "Workflows update rejection - aborting branch." | Renovate's App lacks the Workflows permission, so GitHub refuses any push that changes `.github/workflows` (measured 2026-11-24, run 45315045987, ten branches) | Add "Workflows: Read and write" to the App ([operator setup](#operator-setup)) |
| The nightly publishes every definition every night, and the chart-pin PRs carry digests whose package sets are identical | A tool the comparator reads the published SBOM with is missing at comparator time (measured 2026-09-08: cosign installed later in the job), so every attestation read as unreadable, which publishes by design | Fixed by installing the tool before the comparator; the comparator now refuses on a missing tool. If it recurs, the run is red and names the tool |
| The nightly's summary, under "Publish-on-change": `package-set-diff: <name>: DIFFERENT (attestation-unreadable): no CycloneDX attestation on <platform> (<image>@<digest>) verifies against an admitted identity (…): …`, or `… the CycloneDX attestation on <platform> (<image>@<digest>) verifies, but its document holds no components list`, or `… verifies, but its components list holds an entry that cannot be read`, or `… DIFFERENT (platform-set-differs): rebuilt [<platforms>] vs published [<platforms>]` | Equality could not be proven for every platform, so the image is published (Req 2.16). The other platforms' comparisons are printed beside the line (finding F45). Causes: a registry or Sigstore outage, an attestation by a signer the policy does not admit, a malformed attested document, or a platform added to or taken from the definition | None when the leg is green: the new release carries its own attestations, which the next nightly reads. If the same line returns on the next nightly, run `cosign verify-attestation --type cyclonedx` on the digest it names |
| `rescan` fails at step "release switches (Req 7.7)" with `::error file=catalogue-policy.yaml::release-policy: page is 'yes'; write exactly true or false, unquoted (…) (catalogue-policy.yaml release section, Req 7.7)`, or the same for `provenance` | A malformed release switch reached `main` past validate, which refuses it on every pull request. No tag is enumerated and nothing is scanned that day; only the steps that run whatever failed above still run. Until finding F47 the step stayed green, the page went dark and the provenance check ran as `report` | Write the switch as the line says, merge, dispatch `rescan` |
| `validate`, step "rescan reads fail closed, …": `lint-rescan-reads: step 'switches' reads the switch '<switch>' in the command '<command>', not as a plain assignment; … (F47, Req 7.7, R11)` | The step reads a release switch inside another command, for example `echo "page=$(scripts/release-policy.sh . page)"`, whose own exit code hides the script's refusal | Write `page=$(scripts/release-policy.sh . page)` on a line of its own, then echo the variable |
| `rescan` warns *"cosign attest … failed (attempt 1 of 3)"* | A Sigstore blip. Measured 2026-09-04: Rekor said the upload already existed (cosign's client had retried it), then answered 404 for that entry from a lagging replica | None. The write is tried again with fresh keys, up to three attempts; three failures fail the run and name the digest |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.20): <CVE> product '<product>' pins version '<version>', which cannot be a tag: a source version is a tag ([A-Za-z0-9_][A-Za-z0-9_.-]{0,127}), and compilation looks it up against the build. A digest belongs in compiler output, never in source: it is unreviewable and goes stale at the next rebuild of the same release` | The product names a digest or another text no registry takes as a tag | Name the published tag. A tag no definition publishes any more is not refused here: a claim keeps its tag after a bump |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.17): <vulnerability, product or subcomponent> identifier <text> holds a control character, which no CVE name and no purl does. The document is refused whole and nothing else in it was checked` | An identifier holds a code point 0 to 31, or 127, such as a tab or a line break; one that is not a string holds it in any string or key inside it. `<text>` is its JSON text, the character escaped | Remove the character, then run the lint again: the rest of the file was not checked |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records status '<status>': a source statement may only record not_affected or fixed. Accepted risk and transfers belong in triage/accepted-risk/ (Req 6.8) and are published as affected by the compiler; under_investigation is derived from the attested scan report`, `<status>` in double quotes and escaped (`"fixed\u0000"`) | The status holds a control character, so it is neither `not_affected` nor `fixed`. Another refused status stands there as plain text, a missing one as `<none>`, one that is no string as its JSON text. A `status_notes` text is read the same way: with a control character inside it, `version-independent:` is not found | Type the status again; another status belongs in its own lane ([triage/README.md](../triage/README.md#authoring-a-statement)) |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records under_investigation, which a source statement may only record as a correction, and there is no earlier claim: no not_affected or fixed statement in a top-level triage/vex/*.json on <CVE>, this product and these subcomponents, strictly earlier by its own timestamp` | An `under_investigation` that corrects nothing: no claim on the same vulnerability, product and subcomponents is earlier, or the statement's own timestamp does not read as RFC 3339. Only a claim in a top-level `*.json` of `triage/vex/` counts (not one in a subfolder or a dotfile, which the compiler never reads), and only by the claim's own timestamp: a claim without one is no earlier claim, whatever its document's says. Not a correction, the compiler derives this status from the scan report | Name the claim's product @id and subcomponents exactly and give the statement a later timestamp of its own (every published claim carries one of its own, read on 2026-12-01); otherwise remove the statement ([correcting a published claim](#correcting-a-published-claim)) |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records under_investigation but carries no timestamp of its own: compile-vex.sh keeps only a statement's own timestamp, so nothing says the correction is later than the claim. Give it one` | The correction has no `timestamp` member; its document's timestamp does not count, because the compiler discards it | Give the statement its own RFC 3339 UTC timestamp, later than the claim's (`2026-12-01T00:00:00Z` for the claim of 2026-10-21) |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records under_investigation at the same time as the claim it corrects: Trivy then decides by array order, so the correction holds or not depending on where it was written. Give it a later timestamp` | The correction's timestamp is the claim's own instant | A later timestamp, such as `2026-12-01T00:00:00Z` for the claim of 2026-10-21. `lint-vex-append.sh` reports the same statement as not later than the published one |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records under_investigation, but the earlier claim on <CVE> is at another version of this image: another version is another product, so there is nothing here to correct. Name the claim's product @id exactly` | The correction names another tag than the claim, for example `13-alpine3.23` for a claim at `13.1.7-alpine3.23` | Copy the claim's product @id, version included |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records under_investigation, but the earlier claim on this product lists other subcomponents: a correction names exactly the set the claim names` | The subcomponent set differs from the claim's: one missing, one more, or none | Copy the claim's subcomponents |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records under_investigation without status_notes: a correction says why the earlier claim no longer holds` | No `status_notes`, or an empty one | Say why the claim falls, with the `triage/LOG.md` citation |
| VEX product lint: `::error file=triage/vex/<file>::VEX product identifier (Req 6.39): <CVE> product '<product>' records under_investigation and carries <member>, which OpenVEX allows on not_affected and affected only; a correction carries none of justification, impact_statement or action_statement` | The correction was copied from the claim with its `justification` or `impact_statement` left in | Remove the member named |
| `validate`, step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)": `::error file=triage/vex/<file>::lint-vex-append: the new claim <CVE> about <product> is at the floating tag <tag>, which moves on to <tags>; a new claim names an exact tag, one of those, and a claim that holds for every release is written versionless, with its reason` | A new statement names a tag another tag of the same definition continues (`13-alpine3.23`, which moves on to `13.1.7-alpine3.23`); a correction at such a tag is reported here too | Name the exact tag the message lists, or write the claim versionless with a `version-independent:` reason ([carrying a statement over a bump](#carrying-a-statement-over-a-version-bump)) |
| `validate`, step "VEX statement LOG citations (Req 9.18)": `::error file=triage/vex/<file>::LOG anchor (Req 9.18): statement <CVE> (not_affected, vulnerable_code_not_in_execute_path) cites '<citation>', and neither that section nor any 'Evidence kind (<CVE>): <kind>' line names an evidence kind (govulncheck, callers, function-table, structural) (Req 6.14, 6.15)`, then `lint-log-anchors: <n> vulnerable_code_not_in_execute_path statement(s) name no evidence kind; the cited section or an 'Evidence kind (<CVE id>): <kind>' line names govulncheck, callers, function-table or structural (Req 6.14, 6.15)` | The `LOG.md` section the statement cites (its heading down to the next heading of the same or a higher level) has no `Evidence kind: <kind>` line, or names a kind that is not one of the four, and no line `Evidence kind (<CVE>): <kind>` anywhere in the log names one for this CVE. With several citations they are listed, comma-separated | Add `Evidence kind: govulncheck`, `callers`, `function-table` or `structural` to the entry you are writing; for an entry already merged, add a new dated entry with `Evidence kind (<CVE>): <kind>` and do not edit the old one ([the four kinds](#reachability-evidence-govulncheck)) |
| `validate`, step "VEX statement LOG citations (Req 9.18)": `::error file=triage/vex/<file>::LOG anchor (Req 9.18): statement <CVE> (not_affected, vulnerable_code_not_in_execute_path) cites '<citation>', and no cited section names its CVE id <CVE> or an alias; the claim must cite the evidence for this CVE (Req 6.15)`, then `lint-log-anchors: <n> vulnerable_code_not_in_execute_path statement(s) cite no section that names their CVE id or an alias; the claim cites its evidence (Req 6.15)` | The statement's citations resolve, but none of the sections they cite (a heading down to the next heading of the same or a higher level; a day's section for a dated citation) names the statement's CVE id or any advisory id (`CVE-`, `GHSA-`, `GO-`) in its `vulnerability.aliases` list (finding F66); a citation of the log's title counts as no section. A citation copied from another statement is caught only when the copied section never names this CVE | Cite the entry that holds this CVE's evidence; if that entry names the finding only by another advisory id, list that id under the statement's `aliases`. An alias widens the statement for Trivy too: it suppresses a finding reported under the alias |
| `validate`, step "VEX statement LOG citations (Req 9.18)": `::error file=triage/vex/<file>::LOG anchor (Req 9.18): statement <CVE> (not_affected, vulnerable_code_not_in_execute_path) cites '<citation>', and no report of <repository>:<version> for <platform> is cited: one line that names the run of the read, 'run <number>', and holds the heading that read prints, 'Go functions: <repository>:<tags> (<platform>, sha256:<digest>)', either in a section the statement cites or, for a report read after that entry was written, anywhere in the log on a line that also names <CVE>; the statement is attached to every platform manifest of its image, so it cites one report for each (Req 6.74)`, then `lint-log-anchors: <n> report(s) asked of vulnerable_code_not_in_execute_path statement(s) are cited neither in a section the statement cites nor on a line of the log that names its id, or cannot be asked for because no definition publishes the product for a platform; such a statement cites one report for each platform of each published image it names (Req 6.74)` | A statement of a measured kind (`govulncheck`, `callers`, `function-table`), recorded on 2026-12-24 or later, names an image that is published for that platform, and no line of the log cites that platform's report for it. The first push of the pull request that adds such a statement always meets this, because the run that reads the images has no number before it ran. It also appears for a merged statement on the day its definition gains a platform. A heading counts only with `run <number>` on the same line, for the product's own repository and, where the product carries a version, with that version among the heading's tags | Open the build run of the pull request, take the heading from the summary of the leg "functions of published `<image>:<tags>` (`<platform>`)", write it on one line with `run <number>` in the entry the statement cites, and push again. For a statement that is already merged, write that line in a new dated entry, with the statement's CVE id on the same line; edit neither the statement nor its old entry. If the leg says `not measured, no image is published under this tag`, there is no report to cite: decide the finding by a time-boxed exception and record the statement once the version is published ([the measured kinds](#reachability-evidence-govulncheck)) |
| `validate`, step "VEX statement LOG citations (Req 9.18)": `::error file=triage/vex/<file>::LOG anchor (Req 9.18): statement <CVE> (not_affected, vulnerable_code_not_in_execute_path) names the product <repository>:<version>, and no definition publishes it for a platform: no image/<name>/image.yaml whose image: ends in the product's name declares one under platforms:, so there is no report to ask for; the decision is not recorded for a product no image is published for (Req 6.74)`, then the closing line of the row above | The product's image name is the name of no definition under `image/`, or that definition has no `platforms:` list. With no platform known the rule could ask for nothing, so it refuses the statement instead of passing it | Correct the product to an image the catalogue defines (the step "VEX product identifiers" names the same fault under Req 6.17), or give the definition its `platforms:` list |
| `validate`, step "VEX statement LOG citations (Req 9.18)": `::error file=triage/vex/<file>::LOG anchor (Req 9.18): statement <n> is malformed: …`, then `lint-log-anchors: <n> statement(s) are malformed, not an object or their vulnerability not an object whose name is a string, so nothing in them was checked` | Statement number `<n>` (counted from 0) of that file is not a JSON object, or its `vulnerability` is not an object with a string `name`; the line quotes the start of what it found. Nothing else in that statement was checked | Write the statement in OpenVEX's shape: `{"vulnerability": {"name": "CVE-…"}, "products": […], "status": …}` |
| A build's or the release's scan step, or the rescan's: `::error::scan-image: the environment sets <names>, Trivy settings other than TRIVY_DB_REPOSITORY, which can hide findings, so <ref> was not scanned (Req 6.70); that digest has no usable scan result (Req 2.26)`, or `::error::scan-image: TRIVY_DB_REPOSITORY is '<value>', not the address the policy file declares, feeds.trivy-db '<declared>', …`; the rescan's consumer smoke step: the same text from `vex-consumer`, inside consumer-smoke's own line `::error::consumer-smoke: the authoritative consumer (trivy) could not be run on <ref>: …`, cut at 200 characters | A `TRIVY_*` variable other than the database's address is set where Trivy would start: in a workflow's, a job's or a step's `env:` block, or written to `$GITHUB_ENV`. Trivy would read it as its own setting; `TRIVY_SKIP_DIRS` and three more each emptied a report on 2026-12-15 (the owner's decision B). Trivy is not started, so the digest has no scan. The second form: the database's address differs from the policy file's, set lower down or written to `$GITHUB_ENV` | Remove the variable. A setting the scan needs is passed as a flag in `scripts/scan-image.sh`, where review sees it, and the database's address only through `feeds.trivy-db` in the policy file |
| The scan gate fails on a pull request that appends a correction | The correction is the newest statement for the finding in that build, so no claim answers for it there any more and the finding counts again (Req 6.39) | Add the exception or the fix in the same pull request ([correcting a published claim](#correcting-a-published-claim)) |
| The gate reports a finding after a version bump that a VEX claim covered before | The claim names the old tag and the compiler drops it for the new build (Req 6.30), which is how it should be | Decide for the new release: append a claim for the new tag if one holds, else the finding is open ([carrying a statement over a bump](#carrying-a-statement-over-a-version-bump)). Do not edit the old claim (Req 6.22) |
| Scan gate red on a PR that changed nothing related | An accepted-risk exception reached its `expired_at`, the first day without coverage: Trivy dropped the entry at midnight UTC and the finding decayed back to un-triaged | Make the fresh decision; the rescan had been warning for 14 days, the last time with "expires in 1 days" on the last covered day |
| `validate` or the rescan's expiries step: *"::error file=triage/accepted-risk/…,line=…::risk treatment (Req 6.11): … has lapsed: expired_at … is the first day without coverage, Trivy already counts this finding again, so re-decide the risk or drop the entry"* | Today (UTC) is the entry's `expired_at` or later. `expired_at` is the first day without coverage, so the line appears on that day itself, not the day after. `validate` fails on every pull request until the entry is re-decided or removed; the rescan's step reports the line and does not fail the run | Re-decide (a new `decided_at` and `expired_at` with a LOG entry) or drop the entry. To cover a day, set `expired_at` to the day after it |
| The rescan's expiries step fails with *"::error::accepted-risk expiries: lint-accepted-risk.sh exited 2 and could not evaluate the lane, so no expiry is reported today (Req 6.10, finding F20)"*; its summary says *"not evaluated"* | `lint-accepted-risk.sh` judged nothing (exit 2); the line above it in the step log names why, one of the three below. The status step then fails too, with the next row's line, so neither the status issue nor the page is published that day. Before 2026-12-02 this case printed "none" and stayed green | Repair the cause named above; the next rescan, scheduled or dispatched, reports the expiries again |
| The status step: *"::error::catalogue page: …/accepted-risk.txt has no closing line 'lint-accepted-risk: N exception(s) checked', so the lint did not judge the lane (the expiries step reports why); no page rendered today (Req 6.61, finding F20)"* | The file exists but the lint did not finish a judgement: it ended with exit 2 (the row above) | As for the row above |
| `validate` or the rescan's expiries step: *"::error::lint-accepted-risk: PyYAML is not importable, so neither the policy nor the accepted-risk lane can be read (a workflow installs it with scripts/setup-tools.sh; on your own machine: pip install -r .github/requirements-ci.txt)"*, exit 2 | The job's step "pinned tools (Req 7.43)", which runs `scripts/setup-tools.sh`, failed or was skipped, so the policy and the exceptions cannot be read | Read that step's output; run the job again or repair `.github/requirements-ci.txt` |
| The same steps: *"::error::triage-policy: expiry_warning is missing (catalogue-policy.yaml triage section, Req 6.49)"*, or another `::error::triage-policy:` line naming a policy value missing or malformed, exit 2 | A clock the lint needs is missing from or malformed in `catalogue-policy.yaml`; no exception is judged without it | Restore the value in the policy file's triage section (`expiry_warning: 14d` today) |
| The same steps: *"::error file=triage/accepted-risk/….yaml::lint-accepted-risk: cannot read this exceptions file, so it was not checked (…)"* or *"… this exceptions file could not be evaluated (exit …), so the lane was not judged"*, exit 2 | The file cannot be opened, or the check of it ended in a Python error rather than a verdict | Read the line before it for the cause; repair the file or the environment |
| `rescan` fails with *"::error::rescan: … was not scanned today"* | The scan of that platform manifest failed (a registry or Trivy database outage, for one). Its digest keeps its earlier attested reports and OpenVEX document, gets no issue for a new finding and blocks every close when it is a supported digest | Read the scan step's group for that manifest for the cause; re-dispatch rescan, or let the next scheduled run scan it |
| The rescan's scan step prints *"::error::rescan: the VEX compile failed for <repo>@<digest>; its N platform manifest(s) are not scanned without their VEX, each is recorded as unscanned"*, and the run then fails in its last step with one *"… was not scanned today"* line per platform manifest of that digest | `compile-vex.sh` failed for that digest, so there is no VEX to scan it with. Scanned without its VEX the image would show every decided finding as open again, so none of its platform manifests is scanned; each is recorded in `rescan-out/unscanned.tsv` and counted as failed. The digest is not re-attested that day, keeps its earlier attested reports and OpenVEX document, gets no issue for a new finding and blocks every close when it is a supported digest. The other digests are scanned as usual | Read the compile's own error above that line in the scan step's log. It is usually a malformed statement or exception file that `validate` should have refused; fix the file by pull request, then dispatch the rescan |
| The rescan's scan step prints `::error::rescan: the definition of <repo>@<digest> could not be read; nothing is compiled or scanned under a guessed name, its N platform manifest(s) are each recorded as unscanned`, and the run then fails in its last step with one *"… was not scanned today"* line per platform manifest of that digest | `definition-of.sh` could not say which definition built that digest, and printed its own `::error::definition-of:` line just above (the next seven rows). The digest is not compiled or scanned; each of its platform manifests is recorded in `rescan-out/unscanned.tsv` and counted as failed. It is not re-attested that day, keeps its earlier attested reports and OpenVEX document, gets no issue for a new finding and blocks every close when it is a supported digest. The other digests are scanned as usual | Read the helper's line above it and follow its row. [Which definition a digest belongs to](#which-definition-a-digest-belongs-to) explains the read |
| Above that line: `::error::definition-of: <repository>@<index-digest>: the index could not be read after <N> attempts: <last error line>`, or the same with `attestation manifest <digest>` or `the provenance statement <layer digest>` in place of `the index`. Before it, one line per retry: `retrying crane manifest <repository>@<digest> in <n>s (attempt <k> of <N>): <reason>` (`crane blob` for the statement) | The registry did not answer, or answered with something that is not one JSON document (no JSON, or two documents), four times in a row (rests of 10, 30 and 90 seconds). The last error line is crane's own, carriage returns removed and cut at 500 characters, or `the answer is not one JSON document`. This says nothing about the digest | Re-dispatch rescan, or let the next scheduled run read it |
| Above that line: `::error::definition-of: <repository>@<index-digest>: the index does not exist in the registry: <the error line>`, or the same with `attestation manifest <digest>` or `the provenance statement <layer digest>` in place of `the index`. No retry line comes before it | The registry answered, and said it does not hold that reference: crane's error line holds `MANIFEST_UNKNOWN`, or `BLOB_UNKNOWN` when the provenance statement was asked for (both codes measured on ghcr on 2026-12-01). The helper does not try again, because the next attempt would get the same answer, so the refusal comes after one call. For the index it means the digest was deleted between the enumeration and the scan; for an attestation manifest or a statement, that the index names a record the repository no longer holds | For the index: re-dispatch rescan, the next enumeration no longer lists the digest. For a record: the digest has lost its build record and the line comes back every day while a tag references it; bring it to the owner with the digest and its tags, as in the next row |
| Above that line, one of: `::error::definition-of: <repository>@<index-digest>: the index lists no attestation manifest`; `::error::definition-of: <repository>@<index-digest>: platform manifest <digest> has no build record (no attestation manifest refers to it)`; `::error::definition-of: <repository>@<index-digest>: attestation manifest <digest> has no provenance layer (predicate type https://slsa.dev/provenance/v1)`; `::error::definition-of: <repository>@<index-digest>: the provenance statement <layer digest> has no vcs:localdir:dockerfile field`; `::error::definition-of: <repository>@<index-digest>: vcs:localdir:dockerfile is empty in the provenance statement <layer digest>` | The digest carries no build record the helper can read: its index was pushed without BuildKit's provenance (not by `build.yml` on main), one of its platforms has none (the helper asks for one per platform and does not let a platform pass on another's record), or the record does not name the directory (a `request.root` that is absent or null included). This is a state, not an outage: the digest is never rebuilt, so the line comes back every day while a tag references it | There is no override, and none should be added by hand. Bring it to the owner with the digest and its tags: a new release of the definition moves its tags to a digest that carries the record; a tag that has to stay on the old digest is a decision of its own |
| Above that line, one of: `::error::definition-of: <repository>@<index-digest>: the index is not an image index of the expected shape`; `::error::definition-of: <repository>@<index-digest>: the index lists an attestation manifest under the digest <value>, not sha256:<64 hex>`; `::error::definition-of: <repository>@<index-digest>: the index lists a platform manifest under the digest <value>, not sha256:<64 hex>`; `::error::definition-of: <repository>@<index-digest>: attestation manifest <digest> refers to the digest <value>, not sha256:<64 hex>`; `::error::definition-of: <repository>@<index-digest>: attestation manifest <digest> refers to <digest>, which the index does not list as a platform manifest`; `::error::definition-of: <repository>@<index-digest>: attestation manifest <digest> is not a manifest of the expected shape`; `::error::definition-of: <repository>@<index-digest>: attestation manifest <digest> has <n> provenance layers (predicate type https://slsa.dev/provenance/v1), want one`; `::error::definition-of: <repository>@<index-digest>: attestation manifest <digest> names its provenance layer by the digest <value>, not sha256:<64 hex>`; `::error::definition-of: <repository>@<index-digest>: the provenance statement <layer digest> is not a provenance statement of the expected shape` | The registry answered with JSON, and the answer is not a build record as BuildKit writes it: a `manifests` or `layers` that is there and is no list, a list entry that is no object, a digest that is not `sha256:` and 64 lowercase hex digits (`null` when none is named), a record for a platform the index does not list, two provenance layers where the helper will not pick one, a statement that is a list, or whose `request.root` is there, not null, and no object (an absent or null one gives the line `has no vcs:localdir:dockerfile field`, the row above). `<value>` is shown as JSON, cut at 200 characters and then followed by `... (cut, <n> characters)`. None of these is retried: the answer was read, and it is the answer that is wrong. No index the release path builds looks like this | As the next row: treat it as a supply-chain signal. Read the index and the named manifest with crane and find out who pushed the index, before anything else |
| Above that line: `::error::definition-of: <repository>@<index-digest>: the platforms disagree on the definition: <value>, <value>` (each distinct value once, as JSON in double quotes, in the order the index lists the platforms) | The build records of one index name different directories. No index the release path builds does: every platform of a release comes from one definition | Treat it as a supply-chain signal, not as noise: read the index and each statement with crane (the three steps in [which definition a digest belongs to](#which-definition-a-digest-belongs-to)) and find out who pushed the index, before anything else |
| Above that line: `::error::definition-of: <repository>@<index-digest>: vcs:localdir:dockerfile is <value>, not image/<one path segment of letters, digits, dot, underscore, hyphen>` (`<value>` as JSON: a string in double quotes, or a number or an object as it stands) | The record names something that is not a directory directly under `image/` (a deeper path, `.` or `..`, a value that is no string). The helper refuses it before it looks at any file | As the row on disagreeing platforms: `build.yml` builds every definition from `image/<name>`, so an index with another value was not built by it |
| Above that line: `::error::definition-of: <repository>@<index-digest>: the definition image/<dir>/image.yaml does not exist`, or `::error::definition-of: <repository>@<index-digest>: the definition image/<dir>/image.yaml publishes to <other>, not to <repository>` | The record names a definition this checkout does not have, or one that publishes elsewhere. The line comes every day, but only while another definition directory still publishes to that repository: with none left the repository is no longer enumerated, and its digests drop out of the rescan with no error line. Either the directory was renamed or deleted, or its `image:` was changed, after the digest was published, or the index was built from one definition and pushed to another's repository | A published digest keeps naming the directory it was built from. Restore the directory or its `image:` by pull request while tags still reference the digest; the directory may be deleted only after those tags are gone (a deactivated definition keeps its directory: [Deactivate a definition](#deactivate-a-definition)). If nothing was renamed, treat it as the row on disagreeing platforms |
| `rescan` fails with `::error::reattest: <repo>@<digest>: its definition could not be read (scripts/definition-of.sh refused); nothing was attested for it` | The scan step could read the digest's definition and scanned it, and the re-attestation's own read, some minutes later, failed; the helper's line above says why (usually the registry, after four attempts, or at once when the registry says the reference does not exist). Nothing was attested for that digest, not even today's scan reports, and `rescan-out/reattest.jsonl` records it as `failed:"definition unreadable"`. `reattest.sh` exits 1, so the run is red; for a supported digest the lifecycle reads the scan report attested earlier to each of its platform manifests and holds by name only the closes and reopens where none counts, each in an `::error::issue lifecycle: #<n> (<id>) held:` line (a row below; until 2026-12-18, task 26.3, the closes and reopens were withheld that day); the status, the status issue and the page are still published, the digest drawn `not re-attested today (definition unreadable)` with its last published clocks | Re-dispatch rescan. A digest the scan step already refused never reaches this line: it has no reports and is skipped |
| `rescan` fails with `::error::reattest: vexctl merge of <n> previously attested documents failed for <repo>@<digest>` | More than one OpenVEX document verified on the digest (there should be one, ADR 0004), and `vexctl merge` could not merge them into the one carry-forward input; its own error is just above. The scan reports were attested or kept before it, the OpenVEX document is not compiled or attested. `rescan-out/reattest.jsonl` records `failed:"previous documents merge"` (since batch 2's pull request C: before, this path wrote no line and the lifecycle let the day's closes through). `reattest.sh` exits 1, so the run is red; the lifecycle holds nothing for it, its scan reports being attested or kept (since 2026-12-18, task 26.3; until then the closes and reopens were withheld); the status, the status issue and the page are still published, the digest drawn `not re-attested today (previous documents merge)` with its last published clocks | Read vexctl's error above. If it recurs, list the documents with `cosign verify-attestation --type openvex` against the digest and bring them to the owner with the digest |
| `rescan` fails with `::error::reattest: compile-vex failed for <repo>@<digest>` | The re-attestation's compile of the digest's OpenVEX document failed; `compile-vex.sh` printed its own error just above. The scan reports were attested or kept, the document is not attested. `rescan-out/reattest.jsonl` records `failed:"compile"` (since batch 2's pull request C: before, this path wrote no line and the lifecycle let the day's closes through). `reattest.sh` exits 1, so the run is red; the lifecycle holds nothing for it, its scan reports being attested or kept (since 2026-12-18, task 26.3; until then the closes and reopens were withheld); the status, the status issue and the page are still published, the digest drawn `not re-attested today (compile)` with its last published clocks. Example: valkey@sha256:1a2b... ([the catalogue status issue](#the-catalogue-status-issue)) | Read the compile's own error above and follow its row; a malformed statement or exception file is fixed by pull request. Then dispatch the rescan |
| `rescan` fails with `::error::reattest: cosign attest --type openvex --replace failed for <repo>@<digest>`, after two lines `::warning::reattest: cosign attest --type openvex --replace failed for <repo>@<digest> (attempt <k> of 3); trying again in 15s` | The OpenVEX attest failed on all three attempts, on the digest or on one of its platform manifests (the line then names that manifest's digest): Sigstore, Rekor or ghcr.io did not take the write. `rescan-out/reattest.jsonl` records `failed:"openvex attestation"` (since batch 2's pull request C: before, the line said `reattested:false` with no `failed` key and the lifecycle let the day's closes through). `reattest.sh` exits 1, so the run is red; the lifecycle holds nothing for it, its scan reports being attested or kept (since 2026-12-18, task 26.3; until then the closes and reopens were withheld); the status, the status issue and the page are still published, the digest drawn `not re-attested today (openvex attestation)` with its last published clocks; the document compiled today is not read | Re-dispatch rescan once Sigstore and ghcr.io answer; cosign's own errors are above each warning |
| The re-attestation step prints `::notice::reattest: REATTEST_DEFINITION_OF is set: the definition of each digest is not read by scripts/definition-of.sh, the helper is replaced by <helper>` | The environment variable `REATTEST_DEFINITION_OF` reached `reattest.sh`, so the re-attestation asked `<helper>` and not `definition-of.sh` which definition built each digest. It is the tests' seam. `rescan.yml` never names it (`lint-rescan-reads.sh`, rule R9), so in a workflow run the line means the variable came from outside the workflow file. The scan step still asked the real helper: if the two disagreed, a document was compiled under another definition and its accepted-risk statements were dropped | In a local test run, nothing. In a workflow run: find where the variable is set and remove it, then re-dispatch rescan so every document is compiled again under the definition the scan step used |
| The invariants step warns `::warning::check-exceptions: <exception file>: no compile report in <dir> names the definition <name>, so no report is read for it and its exceptions get the largest applicable ceiling` | No digest was compiled under that definition today, so the tier check has no finding to rate the file's exceptions by and holds each to the largest applicable ceiling. That is expected for a definition with no published digest. It is not expected on a day the scan step refused or failed to compile every digest of that definition. The warning does not fail the run | Look for the scan step's error lines for that definition's digests and clear those; the next run tiers the file against real reports. Without such lines, nothing |
| The invariants step fails with `::error::check-exceptions: compile report <file> cannot be read or names no definition in 'image', so its digest's reports cannot be tiered against any exception file`, followed by `::error::check-exceptions: <n> report(s) could not be paired with a definition, so the tiers are not fully evaluated (Req 6.51)` | A file `rescan-out/vex/<name>__<12 hex>.report.json` is not readable JSON or lacks the field `image`, so the tier check cannot say which definition that digest belongs to. `compile-vex.sh` writes the file in the scan step. Until the review of 2026-12-01 this was a warning and the digest's reports were left out, which rated an exception whose finding is reported on that digest alone as if it had no finding. Now it is an error: `check-exceptions.sh` exits 1 and the invariants step fails. The lines are printed after the tier results, and a tier breach does not hide them: on a day with a breach the breach lines and the pairing errors are printed in the same run | Read the scan step's group for that digest and the file in the run's artifact; re-dispatch rescan. If it recurs for the same digest, the compile is writing a broken report: bring the file to the owner |
| The invariants step fails with `::error::check-exceptions: report <file> is claimed by no compile report in <dir>, so its findings cannot be tiered against any exception file`, followed by the same `… could not be paired with a definition …` line | A Trivy report `rescan-out/trivy/<name>__<12 hex>__<platform>.json` has no compile report `rescan-out/vex/<name>__<12 hex>.report.json` beside it, so nothing says which definition its digest belongs to and its findings would be tiered against no exception file. The scan step writes the compile report before it scans, so this means the compile report was lost or a file of another name sits in the reports directory. `check-exceptions.sh` exits 1 and the invariants step fails, with the same order as the row above: after the tier results, and in the same run as any breach lines | Compare `rescan-out/trivy/` and `rescan-out/vex/` in the run's artifact and read the scan step's group for that digest; re-dispatch rescan |
| The invariants step fails with `::error::check-exceptions: report <file> cannot be read, so its findings are missing from the tiers`, followed by `::error::check-exceptions: <n> report(s) could not be read, so the tiers are not fully evaluated (Req 6.51)` | A Trivy report `rescan-out/trivy/<name>__<12 hex>__<platform>.json` is paired with the definition of an exception file, but it is not readable JSON (cut short, for one) or is JSON and not an object. Until the review of 2026-12-01 such a report was skipped without a line when it was not readable JSON, so an exception whose finding is in that report alone was held to the largest applicable ceiling. Now `check-exceptions.sh` exits 1 and the invariants step fails. The lines come last, after the tier results, any breach lines and any pairing errors, all in the same run. Only the reports of a definition with an exception file are read here | Read the file in the run's artifact and the scan step's group for that digest; re-dispatch rescan. If it recurs for the same digest, bring the file to the owner |
| A pull request's step "exception tiers against KEV (Req 6.50)" fails with `::error::check-exceptions: report trivy.json cannot be read, so its findings are missing from the tiers`, followed by `::error::check-exceptions: 1 report(s) could not be read, so the tiers are not fully evaluated (Req 6.51)` | The scan report is not a Trivy report: missing, empty, not JSON, not an object, an object without `SchemaVersion` (`{}`), or `Results` that is not a list of objects. Before 2026-12-01 the gate skipped such a report and held every exception to the largest ceiling (the owner's decision 1A). A clean report without `Results` is readable and passes: Trivy omits the key when there is nothing to list | Read the Trivy step's log above; for example a `trivy.json` holding `Internal Server Error` means the scan itself failed, so re-run the job once the cause is fixed. Do not hand-edit the report |
| `::error::govulncheck <version> did not install after 3 attempts; no reachability evidence was produced for <ref> (Req 6.13)`, then the step "govulncheck evidence gate (Req 6.13)" fails with `::error::<image>: govulncheck did not install, so no reachability evidence was produced (Req 6.13, finding F21)` | `go install golang.org/x/vuln/cmd/govulncheck@<version>` failed three times, 10 and 30 seconds apart: the Go proxy unreachable, or a `GOVULNCHECK_VERSION` that does not exist | Read the `go install` error in the step log. A blip: re-run the job. A bad version, for example `v1.6.9` that was never released: correct `GOVULNCHECK_VERSION` in `build.yml` |
| `::error::the filesystem of <ref> could not be exported; no reachability evidence was produced (Req 6.13)`, then the evidence gate fails with `::error::<image>: the image filesystem could not be exported, so no reachability evidence was produced (Req 6.13, finding F21)` | `docker create`, `docker export` or the unpack failed, for example on a full runner disk. Before 2026-12-02 the export's failure was ignored (`\|\| true`) and a partial filesystem read as measured | Read the docker or tar error above the line; re-run the job; a full disk is a step that leaves too much behind |
| `::error::go-candidates: <path>: cannot be read` (or a `find` error after `::error::go-candidates:`), then `::error::the ELF files of <ref> could not all be listed (scripts/go-candidates.sh above names them); the evidence is incomplete (Req 6.13)` and the evidence gate's `::error::<image>: the ELF files of the image could not all be listed, so the reachability evidence is incomplete (Req 6.13, finding F21)` | A file or directory in the exported filesystem the runner could not read, for example one with mode `000`. It is never skipped: a skipped file could be the Go binary | Find the path in the image definition and give it a readable mode, or ask why the image ships an unreadable file |
| `::error::govulncheck produced no output for <n> Go binary(ies) in <ref>; the reachability evidence for them was not produced (Req 6.13): <binary>: <its error>`, then the evidence gate's `::error::<image>: govulncheck produced no output for <n> Go binary(ies); the step above names them (Req 6.13, finding F21)` | govulncheck ran on a file `go version -m` reads as a Go binary and wrote nothing, for example on a binary built by a Go release newer than govulncheck supports. That is the tool not running, not absence of findings | Read the error after the binary's name; a version mismatch is a `GOVULNCHECK_VERSION` bump |
| The evidence gate fails with `::error::<image>: the govulncheck step ended before it recorded a result, so no reachability evidence is known to exist (Req 6.13, finding F21)` | The govulncheck step stopped before it wrote `installed=`, for example cancelled or killed by the runner | Re-run the job; if it repeats, read the step's last lines |
| A pull request's job "published images of added statements" fails with `::error::statement-images: scripts/lint-vex-append.sh refuses this change (exit <code>, its lines above), so the statements it adds are not listed (Req 6.73)` | The pull request changes `triage/vex/` in a way `lint-vex-append.sh` refuses, so which statements are new is not settled and nothing is read. `validate` shows the same lines | Clear what the lint's lines name; the next push lists the images and reads them |
| The same job fails with `::error::<repository>:<tag>: its manifest could not be read (<crane's error>), so nothing says which images to read (Req 6.73)` | `crane manifest` failed with something other than the registry's two answers for a tag it does not hold (`MANIFEST_UNKNOWN`, `DENIED`), which are not measured and green: the registry out of reach, or answering with an error | Read crane's text in the line. A blip: re-run the job |
| The same job fails with `::error::<repository>:<tag>: what this tag serves is not an image index, so its platform manifests cannot be read (Req 6.73)`, `… its index names no image, so there is nothing to read (Req 6.73)` or `… its manifest <digest> is for <platform>, and the read has a runner for linux/amd64 and linux/arm64 only (Req 6.73)` | The tag does not serve what a release of this catalogue pushes, one index with one image per declared platform. The third line is what a platform added to `release.platforms` gives until a read job on a runner of that processor exists | For a new platform: add its read job to `build.yml`, its runner under `workflows.build.yml.jobs` and the platform to `image-manifests.sh`. Otherwise look at how the tag was pushed |
| A leg "functions of published `<image>:<tags>` (`<platform>`)" fails with `::error::<repository>@<digest> (<platform>): <path> (<Go release>): not read, <reason> (Req 6.73, 6.16)` | `go-function-scan.sh` could not read that Go binary precisely and refused it, with the reason in the line: a stripped binary whose `go:func.*` could not be given back, for example because `gofunc-address` does not know its Go release and processor or reached its limit of time or memory. What was not read proves nothing, so the leg is red; the summary still holds the report, that binary as not measured | A Go release and processor the command does not know: add the pair test first, as ADR 0007's amendment of 2026-12-24 says. Until the leg is green no absence or call-site statement can rest on that binary |
| The same leg fails with `… the manifest could not be pulled, so nothing of it was read (Req 6.73)` or `… the filesystem could not be exported, so nothing of it was read: a partial filesystem would read as measured (Req 6.73, finding F21)` | `docker pull` by digest, `docker create`, `docker export` or the unpack failed: the registry out of reach, or a full runner disk. The pull is tried once | Read docker's or tar's text above the line; re-run the job |
| `::error::go-function-notice: <binary>: line <n> of the report cannot be read as a table row, so no notice is written (Req 6.77)`, then the step "govulncheck evidence gate (Req 6.13)" fails with `::error::<image>: a notice on a Go binary could not be written; the step above names the row (Req 6.77)` | The report holds a row whose answer, identifier or number of columns `go-function-notice.sh` does not know, for example after a change to `go-function-report.sh`. The image itself may be fine | Read that line of the report in the job summary and correct the script that is wrong, with a case in its suite. Never pass over it: the notice would be missing with nobody told |
| The same leg fails with `… govulncheck <version> did not install after <n> attempts, so nothing of this manifest was read (Req 6.73, finding F21)`, `… the scan did not read every Go binary (its lines above name what broke), so nothing of this manifest is reported: a partial report would read as measured (Req 6.73, finding F21)` or `… the read ended early with exit <code> (the lines above say where), so nothing more of this manifest is reported (Req 6.73, finding F21)` | In that order: `go install` failed on every attempt; `go-function-scan.sh` got no output from a tool for a binary, or could not list every ELF file; any other command of the read failed, for example the build of the two commands from `triage/rescan`, or a notice that `go-function-notice.sh` could not write (Req 6.77) | Read the lines above. A blip: re-run the job. A bad pin: correct `GOVULNCHECK_VERSION`, one value in the three places of `build.yml` |
| `build gate` fails with `::error::published: <result>`, `::error::function-read-amd64: <result>` or `::error::function-read-arm64: <result>` | One of the three jobs that read the published images of an added statement ended as something other than success or skipped. When the build itself failed, the gate stops at `build result: <result>` and does not come to these lines | Open the job the line names; its own error line says what was not read |
| A pull request's portability step: `::error::VEX portability: <ref>: <reason>; no block (Req 9.12)`, then the step "VEX portability gate (Req 9.12)" fails with `::error::<image>: no VEX portability block was written: <reason> (Req 9.12, finding F33)` | No block for this image. The reason says which: `the policy names no authoritative consumer`, `the policy's other consumers could not be read`, `the trivy report trivy.json could not be normalised`, or `vex-portability.sh exited <n> and wrote no section for <image> (<ref>)`. When the gate says `the step ended before it recorded a result`, the step stopped before it wrote anything | A policy reason: run `scripts/triage-policy.sh . consumers` locally and fix `consumers:` in `catalogue-policy.yaml`. A normalisation: read the Trivy step, the report is probably not one. `vex-portability.sh` exiting 2: its own `::error::vex-portability:` line above says why, for example `first record must be the authoritative consumer's (trivy), got grype`. A divergence alone never causes this line |
| The portability gate fails with `::error::<image>: a VEX portability divergence under consumers.gating; the step above names each one (Req 9.12, finding F34)`, the step above holding lines like `::error::vex-portability: <label>: <CVE> (<package>) suppressed by trivy is reported by grype (consumers.gating is true)` | `consumers.gating: true` in `catalogue-policy.yaml` and a statement Trivy honours that another consumer does not. This catalogue keeps the switch off; a fork turns it on | Read the divergence (register row M19). Fix the statement so both matchers honour it, or, if the difference is the other scanner's, turn the switch off |
| The rescan's step "VEX portability over the supported set (Req 9.12)" fails with `::error::portability: <repo>@<digest> (<platform>): the trivy report could not be normalised, no block` | The day's Trivy report for that manifest cannot be read by `vex-consumer.sh`. Before 2026-12-02 it was counted as an unmeasured consumer scan and the run stayed green | Read the scan step's line for the same digest; the other manifests were still compared and are in the block |
| The same step fails with `::error::portability: <repo>@<digest> (<platform>): vex-portability.sh exited <n> and wrote no section to block.md, no block` | `vex-portability.sh` refused (exit 2, its own `::error::vex-portability:` line just above) or ended without writing the manifest's section. The summary's "n supported platform manifest(s) compared" leaves that manifest out: a block is counted only when its section exists. Before 2026-12-02 it was counted and the run was green | Read the `vex-portability.sh` line above; for example `no authoritative record at …` means the normalised Trivy record is missing |
| The same step fails with `::error::portability: <repo>@<digest> (<platform>): divergence under consumers.gating`, or with `::error::portability: no authoritative consumer in the policy` | The first: `consumers.gating: true` and a divergence on that manifest, named on the `::error::vex-portability:` line above it. The second: the policy's `consumers:` block names no authoritative consumer | The first as for the pull request's portability gate above. The second: fix `consumers:` in `catalogue-policy.yaml` |
| The consumer smoke test fails with `::error::consumer-smoke: VEX portability (consumers.gating true): <label>: <CVE> (<package>) suppressed by trivy is reported by grype (consumers.gating is true)`, or with `::error::consumer-smoke: no VEX portability block written: vex-portability.sh exited <n> (Req 9.12, 9.13)` | The first: a divergence on the smoke digest with `consumers.gating: true`. The second: `vex-portability.sh` refused or failed, whatever the switch says; before 2026-12-02 its exit was discarded | The first as for the pull request's portability gate. The second: read the `::error::vex-portability:` line in the same step log |
| `validate`, step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)": `::error file=catalogue-policy.yaml::lint-removed: image/<dir>/ published <repository> in the base and no longer does; add an entry with that definition and repository to the removed list` | The pull request, or the push to `main`, deletes or renames a definition directory, or changes its `image:` line | Add the entry in the same pull request ([a published pair that leaves the tree](#a-published-pair-that-leaves-the-tree)), or put the directory and its line back. Red on `main`: add it in the next pull request, no later run repeats the report |
| The same step: `::error file=catalogue-policy.yaml::lint-removed: the base's entry for image/<dir>/ and <repository> is gone from the removed list; an entry leaves only when the pair is published again` | An entry was dropped or its definition or repository edited | Put it back as it was |
| The same step: `::error file=catalogue-policy.yaml::lint-removed: the removed list has an entry for image/<dir>/ and <repository>, a pair the tree publishes; drop the entry` | The pair is published again, or an entry names one that never left | Drop the entry; the rescan covers the repository |
| The same step, or the rescan's step "removed repositories serve no tag": `::error file=catalogue-policy.yaml::removed_pairs: removed entry <n> has no <key>`, or another line of `removed_pairs:` naming the entry and the problem | The removed list cannot be read: a missing, unknown, repeated or malformed key, a pair declared twice, a section that is not a list. Nothing else of the check ran. The next line says whose list it is: `lint-removed: the removed list is malformed; nothing else checked` is the head's; `::error::lint-removed: the removed list of base-root <dir> cannot be read, so there is nothing to compare against` is the base's, and the entry is on `main` | Correct the entry; entries are counted from 1. For the base's, see the next row |
| The same step: `::error file=catalogue-policy.yaml::removed_pairs: <problem>` twice, followed by `lint-removed: the removed list is malformed; nothing else checked` the first time and by `lint-vex-append: the removed list is malformed; nothing else checked` the second | The head's removed list is malformed. Both lints read it, so one mistake prints twice. Neither checked anything else. When a file of the base also cannot be read, the base's line stands in place of the second of those two lines | Correct the list once, both go |
| The same step: `::error::lint-removed: base-root <dir> publishes no pair, so there is nothing to compare against`, or another line of it ending in `so there is nothing to compare against` | The extracted base has no `image/`, no published pair or a removed list that cannot be read. The check ends with exit 2, it does not pass | Read the base's own state. A base list that cannot be read is repaired on `main` first. The pull request that repairs it, and the push that merges it, are red in this step too, because their base still holds it: the owner merges over the red check (register row M16). Then rebase any open branch |
| The same step: `::error::base-tree: no merge base of <ref> and HEAD: an unknown ref, unrelated histories, or a shallow clone without it` | The base branch was not fetched whole, or the branch shares no history with it | Keep `fetch-depth: 0` and the fetch without `--depth`; rebase the branch |
| The same step: `::error::base-tree: the merge base <id> holds a symlink or a submodule at '<path>': only a regular file can be extracted`, or `::error::base-tree: the merge base <id> holds a symlink or a submodule at 'triage': triage/vex cannot be read from it` | The commit `<id>` has a symlink or a submodule at or under `image/`, `catalogue-policy.yaml` or `triage/vex/`, or at `triage`. HEAD is extracted first, so `<id>` is HEAD (on a pull request GitHub's test merge of it into its base) when the pull request or the push brings it or leaves it in place, else the base. Files are extracted as blobs, so what it points at is not followed, and nothing is compared. Only the first one is named | Brought by the pull request: replace it with a regular file there, or remove it. Already on `main`: do the same on `main`. The pull request that does it, and the push that merges it, are red in this step too, because their base still holds it: the owner merges over the red check (register row M16). Then rebase any open branch |
| The same step, on a push: `::error::validate: base unknown: the push event names no commit before it (before: '<before>'), so nothing can be compared (F8, F17, F23)` | GitHub gave no previous commit, or the all-zero one of a branch just created | Compare by hand: `scripts/base-tree.sh <commit> <new dir>`, then `scripts/lint-removed.sh <new dir> .`, `scripts/lint-vex-append.sh <new dir> .` and `scripts/lint-compat.sh . <new dir>` |
| The same step, on a push: `::error::validate: base unknown: the commit main pointed at before the push, <before>, cannot be fetched, so nothing can be compared (F8, F17, F23)` | `git fetch` failed; its own message stands above the line. GitHub did not answer, or it no longer serves that commit | Re-run the job. If it fails again, compare by hand as in the next row, with a clone that still holds the commit |
| The same step, on a push: `::error::validate: main was rewritten: <before>, the commit it pointed at before the push, is not an ancestor of HEAD, so nothing can be compared (F8, F17, F23)` | `main` was force-pushed: rewound, or replaced with other commits. A later run does not repeat the report | Compare by hand, with the overwritten commit itself and not a merge base: on the new `main`, `git fetch origin <before>`, `git worktree add --detach <new dir> <before>`, then `scripts/lint-removed.sh <new dir> .`, `scripts/lint-vex-append.sh <new dir> .` and `scripts/lint-compat.sh . <new dir>`. Add an entry for each pair the first names, and put back each claim the second names, in the next pull request |
| The same step, on a push: `::error::validate: base unknown: git cannot tell whether <before>, the commit main pointed at before the push, is an ancestor of HEAD, so nothing can be compared (F8, F17, F23)` | `git merge-base --is-ancestor` failed other than with its "no"; its own message stands above the line | Keep `fetch-depth: 0`; re-run the job, else compare by hand as in the row above |
| The same step: `::error file=triage/vex/<file>::lint-vex-append: the file is gone and with it <n> published claim(s): <CVE> about <product>; a published claim stays as it is; append a new statement with a later timestamp instead` (several claims separated by `; `), or `… the claim <CVE> about <product> is missing; …` | A VEX file was deleted or renamed, or a statement or one of its products removed, while a current definition publishes the repository or no removed entry names it | Put it back under its old file name. The image is really removed: the removed entry goes in the same pull request. Red on `main`: put it back in the next pull request, no later run repeats the report |
| The same step: `::error file=triage/vex/<file>::lint-vex-append: the claim <CVE> about <product> is changed (<fields>); a published claim stays as it is; append a new statement with a later timestamp instead` | A published claim was edited in place. `<fields>` names what: for example `status`, `status_notes`, `timestamp`, `subcomponents`, `product @id` (the purl without its version), `product version` | Restore it and append a statement ([triage/README.md](../triage/README.md#authoring-a-statement)). A version bump does not edit a claim either, it appends one for the new tag |
| The same step: `::error file=triage/vex/<file>::lint-vex-append: the new claim <CVE> about <product> is at the version <version>, not a tag published by <paths> (tags: <tags>); a new claim names a published tag (Req 6.20) or the version of a published claim about the same CVE and product`, with `(no tags there)` in place of the list when those definitions list none | An appended claim names a tag that no current definition of the image lists in `tags:` and no published claim about the same CVE and product names: an older release's, one not bumped to yet, or a misspelling. `<paths>` are those definitions (`image/<dir>/image.yaml`). A claim of the base is never asked | Name one of the listed tags, or bump the definition in the same pull request. At a tag no definition lists any more, only a published claim about the same CVE and product can be followed |
| The same step: `::error file=triage/vex/<file>::lint-vex-append: the new claim <CVE> about <product> has the timestamp <timestamp>, not later than the published <timestamp> of <CVE> about <product>; a published claim stays as it is; append a new statement with a later timestamp instead`, or `… has no timestamp of its own; …`, or `… has the timestamp <timestamp>, which is not RFC 3339; …`, or `… has the timestamp <timestamp>, a UTC day later than tomorrow (today is <day>); …` | An appended statement would not supersede the published one, has no readable time, or is dated so far ahead that nothing could follow it until that day. Only the statement's own timestamp counts, never its document's; a lower-case `t` or `z` is not RFC 3339 here. The same product is the same type and name, so a claim under another `repository_url` counts too | Give the statement itself an RFC 3339 UTC timestamp (`2026-12-01T00:00:00Z`) later than the published one and no later than tomorrow |
| The same step: `::error file=triage/vex::lint-vex-append: the directory cannot be read: <why>` | The head's `triage` or `triage/vex` is there but is no directory (`<why>` is `[Errno 20] Not a directory: '<path>'`) or cannot be listed. Nothing of the claims was compared | Make it a directory again, with the published files in it |
| The same step: `::error::lint-vex-append: triage/vex of base-root <dir> cannot be read: <why>` | The same in the base, so it is on `main`. Exit 2, nothing is compared. An absent `triage/vex` is not this: it has no claim to lose | As for a base list that cannot be read, above: repair it on `main`, the owner merges over the red check (register row M16) |
| `::error::lint-vex-append: base-root <dir> is not a directory, so there is nothing to compare against`, `::error::lint-vex-append: root <dir> is not a directory, so there is nothing to compare`, `::error::lint-vex-append: usage: lint-vex-append.sh <base-root> [root]`, or `::error::lint-vex-append: DHC_TODAY '<value>' is not a plain ISO date (YYYY-MM-DD), refusing rather than reading the wall clock instead` | A call by hand with a wrong argument, or a wrong `DHC_TODAY`. Exit 2, nothing is compared | Give the directory `base-tree.sh` extracted; unset `DHC_TODAY` or make it a plain date |
| The same step: `::error file=triage/vex/<file>::lint-vex-append: cannot be read as an OpenVEX document with a statements list: <why>` | A head file is refused. `<why>` is one of: `no statements list` (also a file whose JSON is not an object); `statements is not a list of maps`; `products is not a list of maps`; `subcomponents is not a list of maps`; `a statement without products`; `duplicate key '<key>'`; `a control character in the <vulnerability, product or subcomponent> <name or @id> <text>` (code points 0 to 31, or 127, escaped in `<text>`; a published claim is asked too); the JSON reader's own words when it is not JSON (`Expecting value: line 1 column 1 (char 0)` is an empty file, `Unexpected UTF-8 BOM (decode using utf-8-sig): line 1 column 1 (char 0)` a byte order mark) or is nested too deep (`maximum recursion depth exceeded …`); `'utf-8' codec can't decode byte …` when it is not UTF-8; or the system's when it cannot be opened (`[Errno 21] Is a directory: '<path>'`, `[Errno 13] Permission denied: '<path>'`, `[Errno 2] No such file or directory: '<path>'` for a dangling symlink, which the step's extraction of HEAD refuses first). Every `*.json` of the directory itself is read, dotfiles excluded | Correct the file |
| The same step: `::error::lint-vex-append: base-root <dir>: triage/vex/<file> cannot be read as an OpenVEX document with a statements list: <why>` | The base holds that file, so it is on `main`. Exit 2, nothing is compared | As for a base list that cannot be read, above: repair it on `main`, the owner merges over the red check (register row M16) |
| The same step: `::error::lint-removed: <path> cannot be read`, and `::error::lint-vex-append: <path> cannot be read`, then `lint-vex-append: a definition cannot be read; nothing else checked` | A head `image.yaml` is a directory, a dangling symlink or unreadable. Both lints read it, so it prints twice. The `lint-removed` line alone, with a path in the base's directory, is the base's | Make it a regular file; the base's on `main` |
| The rescan's step "removed repositories serve no tag": `::error::check-removed: <repository> (<definitions>) is no longer published but still serves <n> tag(s) to an anonymous consumer, unscanned; the first: <tags>` | A repository on the removed list can still be pulled from by tag, and nothing scans it | Delete the versions behind the tags, or the package (the owner's, register row M27). The run is red every day until the tags are gone or the repository refuses anonymous pulls. In a fork the repository may be upstream's: mark its entries `served_by: upstream` ([a published pair that leaves the tree](#a-published-pair-that-leaves-the-tree)) |
| The rescan's step "removed repositories serve no tag": `::error::check-removed: <repository> (<definitions>): the anonymous pull-token request got no usable answer, so its tags are not known: <reason>`, or the same with `tag list request`. `<reason>` ends in `, after <n> attempts`. Before it, one line per retry: `retrying <url> in <n>s (attempt <m> of <total>): <reason>`, with `, as Retry-After asks` or `, Retry-After asked <n>s` after the seconds where the registry named a wait | The registry did not answer or answered another status (`HTTP <status>`); refused a later page (`HTTP <status> on a later page`); answered 401, 403 or 404 with something that is not its own refusal (`HTTP <status>, a rate limit`, `HTTP <status>, not JSON`, `HTTP <status>, JSON that is not an object`, `HTTP <status>, an answer without headers`, `HTTP <status>, an answer that is no refusal of the registry's own`); or answered 200 with something that is no token or no tag list (for example `HTTP 200 that is not JSON`) | Re-dispatch rescan when the registry answers again; the list is never read as "no tags" |
| `rescan` fails with *"::error::rescan: the record of unscanned platform manifests … is missing"* | `rescan-out/unscanned.tsv`, which the scan step writes on every run, is not on disk, so nobody can say that every platform manifest was scanned | Read the scan step's log for why the record was not written; re-dispatch rescan |
| `rescan` fails with *"::error::reattest: … could not be read through verification after 3 attempts"* | The registry shows an OpenVEX attestation on that digest, or could not say whether there is one, and no document verified against the declared identities (a registry or Sigstore outage, or an attestation by a signer the policy does not admit). The digest's document was not re-attested, and `rescan-out/reattest.jsonl` records `failed:"previous document unreadable"`; the lifecycle holds nothing for it, its scan reports having been attested or kept before the read (since 2026-12-18, task 26.3; until then the closes and reopens were withheld that day), and the status, the status issue and the page are still published, the digest drawn `not re-attested today (previous document unreadable)` with its last published clocks | Re-dispatch rescan. If it recurs, run `cosign verify-attestation --type openvex` against the digest with the README's identities and read the error. When the cause is no outage, the line comes back every day until the owner acts: [a previous OpenVEX document that no longer verifies](#a-previous-openvex-document-that-no-longer-verifies) |
| `rescan` fails with *"::error::open-cve-issues: the open cve issues could not be read after … attempts"* | `gh issue list` failed on every attempt; the line ends with the last error. In the step "open cve issues (finding -> issue)" nothing is attested or re-attested, the closes and reopens are withheld, and no status or page is published that day; new issues are still filed when the dedup step's own read succeeds. In the step "fill in the EPSS and KEV cells of open cve issues" no open issue is edited that day, and new issues are still filed. The dedup step has its own line, the next row | Re-dispatch rescan once GitHub's API answers; the line's last error names what it said |
| `rescan` fails with *"::error::open-cve-issues: the cve issues (open and closed) could not be read after … attempts: …"*, after lines *"retrying gh api (all cve issues) in …s (attempt … of …): …"* | The dedup step's read of every cve issue, open or closed (`open-cve-issues.sh filed`, `gh api --paginate "repos/{owner}/{repo}/issues?state=all&labels=cve&per_page=100&sort=created&direction=asc"`; F76, Req 6.65) failed on every attempt, or answered with something that is not a JSON list of objects per page; the line ends with the last error. The step "dedup, already-filed CVE issues (open or closed)" leaves no list, so no issue is filed that day; the status and the page still run. On a green day the step's log reads *"already filed (open or closed): N"* | Re-dispatch rescan once GitHub's API answers; the line's last error names what it said |
| `rescan` fails with *"::error::open-cve-issues: 500 open cve issues came back, the limit of the read; …"* | The read asks GitHub for at most 500 open issues labelled cve, and that many came back. The list may be cut, so the script gives no answer and does not retry; the step it ran in fails as in the row above | Raise `LIMIT` in `scripts/open-cve-issues.sh` by pull request, then re-dispatch rescan |
| `rescan` fails in the step "file new-CVE issues (Req 6.3)" with `::error::file-cve-issues: <id>: gh issue create failed: <gh's message> (Req 6.76)`, one line for each issue not opened | `gh issue create` failed for that issue: GitHub refused it or did not answer. The other issues of the day were opened, and the summary reads `new CVE issues filed: N of M built` | Read gh's message at the end of the line. After an outage or a rate limit, do nothing or re-dispatch rescan: the finding has no marker, so a rescan that still reports it files it (Req 6.65). A refusal that comes back every day, of the body or a label, is corrected by pull request |
| The same step: `::error::file-cve-issues: the issue set <path> cannot be read (a list of entries with cve, title, body and labels is expected); nothing filed`, or `::error::file-cve-issues: usage: file-cve-issues.sh <issues.json> <aperture>` (exit 2, nothing filed) | Guards of `scripts/file-cve-issues.sh` that should not be seen: the step "build issue set (tested reporter)" writes the set and the filing step hands on both arguments | Compare `scripts/file-cve-issues.sh`, the step and `cmd/rescan-report` with the last green run; correct the change by pull request, then re-dispatch rescan |
| `rescan` fails with *"::error::status-issue: the status issue could not be read after … attempts: …"* | The read of the issues, open and closed (`gh api --paginate "repos/{owner}/{repo}/issues?state=all&per_page=100&sort=created&direction=asc"`) failed on every attempt, or answered with something that is not a JSON list per page; the line ends with the last error. The step "catalogue status, the previously published data (Req 6.46)" fails, so no status issue, no status upload and no catalogue page are published that day and the check of the inactive definitions does not run. No second status issue is opened, none is closed; the month's issue and its clock history are untouched | Re-dispatch rescan once GitHub's API answers; the line's last error names what it said |
| `rescan` fails with *"::error::status-issue: … issues carry the status marker without a month marker (legacy), the lookup needs at most one: #…, #…; remove the catalogue-status marker line from the body of every issue except the one holding the clock history (closing them is not enough, closed issues are read too)"* | More than one issue, open or closed, carries the marker `<!-- catalogue-status -->` and no month marker. The lookup cannot say which one holds the clock history and does not pick the first; the step fails as in the row above, every day until one is left. Several refusals of one day share one line, joined by `; ` | Keep the one holding the clock history (the one the rescan has been editing, usually the older one) and delete the line `<!-- catalogue-status -->` from the others' bodies: the lookup reads closed issues too, so closing them is not enough. Then re-dispatch rescan. See [the catalogue status issue](#the-catalogue-status-issue) |
| `rescan` fails with *"::error::status-issue: #… carries the month marker "…", which is not a month YYYY-MM (01 to 12); correct the marker"* | An issue's `<!-- catalogue-status-month: … -->` names no month (`2026-1`, `2026-13`). It is refused by name, never read as the legacy issue; the step fails as above | Edit the marker in that issue's body to the month the issue holds, then re-dispatch rescan |
| `rescan` fails with *"::error::status-issue: #…, #… both name …; remove both markers (the catalogue-status marker line and the catalogue-status-month marker line) from every issue for that month except the one holding its history"* | Two issues, open or closed, carry the same month marker; the lookup cannot say which one holds that month's history. The step fails as above. When they name the run's month and one is closed, the line "is closed; reopen it" is not added: the advice here clears both | Keep the one the rescan has been editing and delete both markers from the others' bodies: an issue left with only `<!-- catalogue-status -->` reads as a second legacy issue beside #151 and is refused by the row two above. Then re-dispatch rescan |
| `rescan` fails with *"::error::status-issue: #… names …, a month later than …, the month of the run; correct the marker or the clock"* | An issue's month marker names a month after the run's UTC month: a marker typed wrong, or a runner clock that is wrong. The rescan never closes such an issue; the step fails as above | Correct the marker by hand (or, if the clock is wrong, re-dispatch once it is right) |
| `rescan` fails with *"::error::status-issue: #…, the issue of …, the month of the run, is closed; reopen it, or a second … issue would start without its history"* | The month's issue was closed by hand. Edited, it would stay closed; rolled over, a second issue for the month would start without the month's history. The step fails as above | Reopen the issue the line names, then re-dispatch rescan |
| `rescan` fails with *"::error::catalogue status: the lookup answered '…' without an issue number; nothing is published on a guess (F72)"* or *"::error::catalogue status: the lookup's answer '…' is none of current, rollover, none (F72)"* | Two guards in the step "catalogue status, the previously published data (Req 6.46)" that should not be seen: `status-issue.sh` answers `current N`, `rollover M` or `none` and is tested on it. If one appears, the script or the step's reading of its answer changed. The step fails, so nothing is published that day | Compare `scripts/status-issue.sh` and that step with the last green run; correct the change by pull request, then re-dispatch rescan |
| `rescan` fails with *"::error::catalogue status: …/rescan-out/reattest.jsonl is missing or empty (the re-attestation step reports why); no status published today (Req 6.63)"* | The step "catalogue status, the clocks over the supported set (Req 6.46)" found the re-attestation's work directory but no record, or an empty one: the re-attestation failed before it wrote a line for any digest. For example `reattest.sh`'s exit 2 when `catalogue-policy.yaml` names no issuer or no role that attests openvex (its line `::error::reattest: catalogue-policy.yaml names no issuer or no role that attests openvex …` is above): it empties the record and writes no line. A missing record is refused by name, never read as every digest missing: no status issue, no status upload and no catalogue page that day. On a day the record has lines, a digest whose re-attestation failed is held back alone and the status is published | Read the re-attestation step's error line and fix what it names; then dispatch the rescan |
| `rescan` fails in the step "catalogue status, the clocks over the supported set (Req 6.46)" with `rescan-status: reattest-record: …/rescan-out/reattest.jsonl: no line for <repository>@<digest>, …`, or with `rescan-status: reattest-record: …/rescan-out/reattest.jsonl:<n>: <JSON error>` | The re-attestation record has no line for a digest the enumeration lists (each is named in full, `ghcr.io/mm-weber/dhc/valkey@sha256:…`), or its line `<n>` is not JSON. `reattest.sh` writes one line per digest on every path, re-attested, unchanged, skipped or failed, so a missing line means it stopped before that digest. The status reads each digest's attestation from its own line and does not guess one: no status issue, no status upload and no catalogue page that day | Read the re-attestation step's log for where it stopped; re-dispatch rescan |
| `rescan` fails in the step "catalogue status, the clocks over the supported set (Req 6.46)" with `::error file=catalogue-policy.yaml::removed_pairs: …`, with `::error::removed_unpublished: … cannot be read`, or with `rescan-status: removed: open …/rescan-out/status/removed.txt: no such file or directory` | The removed list of `catalogue-policy.yaml` is malformed (validate's `lint-removed.sh` refuses the same list on a pull request), an `image.yaml` cannot be read, or the file the step writes for the status tool is gone. The status reads which repositories left the catalogue from that list and does not guess it empty, which would count their rows among the open findings: no status issue, no status upload and no catalogue page that day (Req 6.68) | Fix the entry or the file the line names; re-dispatch rescan |
| `validate` fails in the step "renovate validator signatures" with `::error::npm-audit-signatures: the registry could not be read in 4 attempts (code FETCH_ERROR, …); the signatures and attestations of test/renovate were not judged (Req 7.5)` | The npm registry could not be read four times over about two minutes, as on 2026-12-07 when it answered an attestation read with "OK" where JSON belongs. No signature was judged, good or bad; the lines `npm-audit-signatures: retrying …` above it show each retry | Re-run the job later. If the step fails with npm's own verdict instead (for example "1 package has an invalid registry signature"), that is a finding about the package, not a fault of the registry: do not re-run it away, look at the package named |
| The page or the status issue shows findings that the image on the digest line does not carry, for example grafana 13.1.11 with findings of 13.1.7 | The rows are held: that day the repository was not looked at completely, so they keep the clocks of the day they name, `held since 2026-12-10, not re-attested today` ([held rows](#held-rows)); the issue's table does not carry that mark | Read the reason in the row and the digest line on the definition's page; the run is red and its log names the digest. The next run that looks at every supported digest computes the rows again |
| The summary's line "catalogue status" ends with *"; N digest(s) not re-attested today: <name>@sha256:<12 hex>,… (Req 6.63)"*, and the run is red | The re-attestation of those digests failed today: each has a `failed` line in `rescan-out/reattest.jsonl`, and the re-attestation step printed an `::error::reattest:` line for each. The status, the status issue and the page were still published for every definition: those digests read `not re-attested today (<step>)` on their cards, their repositories' findings keep their last published clocks, each row marked `held since <day>, not re-attested today`, those repositories write no fix date today, and a finding new on such a digest today is `undecided, not re-attested today`, drawn from the report. The lifecycle held by name only the closes and reopens for which a supported digest's scan reports were not attested today and no earlier attested report counted, each in an `::error::issue lifecycle: #<n> (<id>) held:` line (a row below); a failure at the OpenVEX document held none (until 2026-12-18, task 26.3, the lifecycle withheld the day's closes and reopens) | Follow the row of each `::error::reattest:` line in the re-attestation step; once its cause is cleared, re-dispatch rescan or let the next scheduled run re-attest the digest |
| The summary's line "catalogue status" ends with *"; the re-attestation record could not be read whole (jq failed on a line of it, …), so digests may be missing here"*, and the re-attestation table ends with a line saying the same | `jq` failed on a line of `rescan-out/reattest.jsonl`; the summary step's log names the line. A re-attestation killed while writing (a cancelled or timed-out run) leaves its last line cut off: `jq` stops there, the digests named are the ones whose `failed` lines came before it, and the digests after it have no line at all. A whole line `jq` cannot process is reported and passed over, so only its row is missing. The rest of the summary is printed as on any day. The status step refuses a record it cannot read (`.../reattest.jsonl:<line>: unexpected end of JSON input`), so no status is published on a day the last line is cut off | Read the re-attestation step's log for where it stopped, then re-dispatch rescan or let the next scheduled run write a whole record. If the step ended normally and the note still shows, a whole line has a shape the summary's `jq` cannot read: compare the line the log names with what `scripts/reattest.sh` writes |
| `rescan` fails in the step "issue lifecycle, decided on evidence (tested)" with `rescan-lifecycle: reattest-record: open …/rescan-out/reattest.jsonl: no such file or directory`, `rescan-lifecycle: reattest-record: …/rescan-out/reattest.jsonl:<n>: <JSON error>` or `rescan-lifecycle: reattest-record: …/rescan-out/reattest.jsonl: no line for <repository>@<digest>, …` | The decision reads each supported digest's attestation from the re-attestation record and decides nothing without it: the record is missing (the re-attestation did not run, for example because the read of the open cve issues failed first), its line `<n>` is not JSON (usually `unexpected end of JSON input`, a last line cut off by a re-attestation killed while writing), or it has no line for a supported digest. No action is written and the job "apply the issue closes and reopens" is skipped: no issue is closed, reopened or relabelled today, and the summary's lifecycle counts read 0. A record cut off also gives the summary's note "the re-attestation record could not be read whole" (the row above). Until 2026-12-18 (task 26.3) the apply step read the record itself and failed with `::error::issue lifecycle: the re-attestation record could not be read whole …` | Read the re-attestation step's log for why it did not run or where it stopped; then re-dispatch rescan or let the next scheduled run decide again on a whole record |
| `rescan`, step "issue lifecycle, decided on evidence (tested)", prints `::error::issue lifecycle: #<n> (<id>) held: <reason>` | A supported digest's re-attestation failed at `definition unreadable` or `scan report attestation`, so its scan reports were not attested today, and for this issue's finding no scan report attested earlier to one of its platform manifests counted: none could be read (the read step's warning, the row below), it disagrees with the day's scan on the finding, or, for a close, its vulnerability database is older than the day the issue was filed (or the issue's filing time is unknown). The reason names the manifests. The issue stays open, or its reopen waits; every other close and reopen of the day was decided, and the summary's line "issues decided on evidence" counts it under `held (evidence missing on a manifest)`. The step itself is green: the run is red by the re-attestation step's `::error::reattest:` line. From the drill of 2026-12-18 on the catalogue's live data (`data/per-digest-lifecycle-2026-12-18.md`, grafana's supported digest failed at its scan reports, no earlier report given): `::error::issue lifecycle: #460 (CVE-2026-137181) held: incomplete evidence today: ghcr.io/mm-weber/dhc/grafana@sha256:1c2e44bfa941… (scan reports of manifest(s) sha256:86773a174c5f…, sha256:04dc43e5381d… not attested today); absence cannot be read` ([rescan CVE issues](#rescan-cve-issues)) | Follow the row of the re-attestation step's `::error::reattest:` line. Close or reopen nothing by hand: the first run whose evidence counts decides the held issue |
| `rescan`, step "issue lifecycle, the scanner asked about the versions a close rests on (Req 6.78)", fails with `::error::control check: the scanner does not answer the known pairs as recorded, so nothing it says today is read: <package URL> expected <reported\|silent> for <id>` | The scanner's answer to a known question changed: its database dropped or changed that advisory, or a new scanner version reads that spelling otherwise. No document is asked, and every close that needs the check is held | Run the pairs yourself: `trivy sbom --format json triage/control-pairs.cdx.json`. When the advisory changed, replace the pair by pull request with one that still answers, one affected and one fixed version of the same kind (`TestControlPairs_EveryFormHasItsPair` holds that each kind keeps both). When the scanner misreads a spelling, take that spelling out of `readableVersion` in `triage/rescan/control.go` too |
| The same step fails with `::error::control check: no answer for <issue>/<manifest hex>: <reason>` | The scanner failed on that one document; the others were asked. The close of that issue is held | Read the reason. The document is in the run's artifact under `lifecycle/control/<issue>/`; the next rescan asks again |
| The step "issue lifecycle, decided on evidence (tested)" prints `::error::control check: <reason>`, for example `scanner.json names …, this run's is …, so no answer is read` | Answers are there but cannot count: they were given by another scanner version or database than the run recorded, or an answer file is not a scanner's answer. Each close that needed them is held in a line of its own | None when it is a single day. Repeated: the scanner or its database changed between the scan and this step, look at what in `rescan.yml` starts Trivy in between |
| The step "issue lifecycle, the earlier attested reports (Req 6.58; FR-3)" prints `::warning::read-earlier-reports: no verifiable earlier scan report on <repository>@<manifest> (<platform>): <cosign's last error line>; the lifecycle tool keeps the closes it would have counted for it` | A supported digest's scan reports were not attested today, and the scan report attested earlier to that platform manifest did not verify, after three attempts, against any identity `catalogue-policy.yaml` admits for `vuln`: the manifest carries no such attestation, its signer is not admitted, or the registry did not answer. The read goes on with the next manifest and the step stays green; the decision has no earlier report for that manifest, so each close and reopen it bears on is held by name (the `held:` row above) | Read cosign's error at the end of the line. A registry outage clears with the next run; a report that does not verify on a day without an outage goes to the owner with the manifest's digest |
| The job "apply the issue closes and reopens" fails with `::error::lifecycle-apply: #<n>: the close of <id> is not applied: its evidence was not committed; the next run decides again` (or `the reopen of`, `the relabel of`), one line per decision | The job "commit the status data" made no commit: it failed, or it was skipped because no status was built that day (a KEV feed outage, a failed lookup of the status issue). A comment links its evidence at that commit, so nothing was applied and no issue was touched (Req 6.72) | Follow the row of the step or job that failed first. Where the commit job failed, "Re-run failed jobs" on that run, before the next rescan, commits and then applies. Otherwise the next rescan decides again; close or reopen nothing by hand |
| The same job: `::error::lifecycle-apply: #<n>: gh issue close failed; its labels are not touched`, `… gh issue reopen failed`, or `… gh issue edit --add-label <label> failed` (or `--remove-label`) | GitHub refused or did not answer one call; gh's own error stands above the line. The other issues were applied, and the summary's line "issue closes and reopens" counts only those applied whole (Req 6.72) | After a failed close or reopen, none: the next rescan decides that issue again. After a failed label on an issue that was closed, set it by hand, since no later run looks at a closed issue's labels: `gh issue edit <n> --add-label <label>`, the label being the comment's "Label:" line, or `--remove-label` for the old one. A failed `--remove-label` on an issue being reopened, or on one that stays open, is tried again by the next rescan |
| The same job: `::error::lifecycle-apply: usage: …`, `… the commit '…' is not a full sha (40 lowercase hex characters); nothing applied`, `… GITHUB_SERVER_URL and GITHUB_REPOSITORY must both be set …`, `… the decided actions … cannot be read …`, `… the declared labels … cannot be read; nothing applied`, `… #<n>: its evidence file has no path or no sha256; the issue is not touched` or `… #<n>: its comment cannot be written; the issue is not touched` | Guards of `scripts/lifecycle-apply.sh` that should not be seen: the decision writes both files and names each evidence file, the commit job hands on the sha, and the runner sets both variables. The last two concern one issue and the others are still applied; the others stop before any issue is touched | Compare the job, `scripts/lifecycle-apply.sh` and `cmd/rescan-lifecycle` with the last green run; correct the change by pull request, then re-dispatch rescan |
| `rescan`, step "catalogue status, published to the status issue (Req 6.47)", fails with `usage: status-publish.sh <answer-file> <body-file> <month> <previous-body-file>` (exit 2), alone or followed by *": the month '…' is not YYYY-MM (month 01 to 12)"*; or with *"::error::status-publish: the lookup's first line '…' is none of 'current N', 'rollover M', 'none'; nothing published"*, *"::error::status-publish: the lookup's line '…' is neither 'close K' nor 'legacy K'; nothing published"*, *"::error::status-publish: the lookup names #… legacy but not to close; nothing published"*, *"::error::status-publish: the lookup's answer … cannot be read; nothing published"*, *"::error::status-publish: the status body … is missing or empty; nothing published"*, *"::error::status-publish: the previous body … cannot be read; it says whether #… is the legacy issue; nothing published"*, *"::error::status-publish: GITHUB_SERVER_URL and GITHUB_REPOSITORY must both be set (they name the issue's URL); nothing published"* or *"::error::status-publish: DHC_TODAY '…' is not a plain ISO date (YYYY-MM-DD); nothing published"* | Guards of `scripts/status-publish.sh` that should not be seen: the lookup step hands over the month (`date -u +%Y-%m`) and the lookup's whole answer in `answer.txt`, the status step writes the body, and the runner sets both variables. The script checked its inputs before asking `gh` anything, so nothing is created, edited or closed | Compare the step, `scripts/status-issue.sh` and `scripts/status-publish.sh` with the last green run; correct the change by pull request, then re-dispatch rescan |
| `rescan` fails with *"::error::status-publish: editing the month's issue #… failed; no issue was closed (F72, Req 6.47)"* | On a `current` day, `gh issue edit` of the month's issue failed; the issue keeps the body of the day before and nothing else is touched | None, or re-dispatch rescan once GitHub's API answers |
| `rescan` fails with *"::error::status-publish: creating the issue 'Catalogue status …' failed; no issue was closed, the next run rolls over again (F72, Req 6.67)"* | On a rollover (or the first status ever), `gh issue create` failed. The create comes first, so nothing else changed: the earlier issue is still open with its title. The status artifact and the page of the day are not affected by this step | None, or re-dispatch rescan once GitHub's API answers; the next run rolls over again |
| `rescan` fails with *"::error::status-publish: the created issue's URL '…' ends in no issue number; no issue was noted, retitled or closed (F72)"* | The month's issue was created, but the last line of gh's answer could not be read as its URL, so the script comments on, retitles and closes nothing. The next run's lookup finds the new issue by its month marker, answers `current` and lists the earlier issue as `close` (and `legacy` when it is #151) | None; the next run closes the earlier issue. If the line repeats, read gh's answer in the step's log |
| `rescan` fails with *"::error::status-publish: the rollover note on #… failed; #… is the month's issue, #… stays open and the next run closes it (F72, Req 6.67)"* | The month's issue exists; the comment "Closed at the monthly rollover; continued in #…" on the earlier issue failed, so that issue was neither retitled nor closed | None; the next run's lookup lists it as `close` (and as `legacy` when it is the legacy issue), and the publish step comments, retitles the legacy issue and closes it |
| `rescan` fails with *"::error::status-publish: retitling the legacy issue #… failed; it stays open and the next run retitles and closes it (F72, Req 6.67)"* | On the rollover from the legacy issue (#151), its comment was written but the title "Catalogue status (legacy, to YYYY-MM-DD)" was not set | None; the next run answers `current` with `close 151` and `legacy 151`, comments again, retitles #151 with that run's date and closes it (review of PR B, finding 2). Before that review the next run closed #151 without the title and the owner set it by hand |
| `rescan` fails with *"::error::status-publish: closing #… failed; the next run's lookup lists it again to close (F72, Req 6.67)"* | The comment (and, for the legacy issue, the title) was written; `gh issue close` failed | None; the next run comments again (and retitles the legacy issue again) and closes it |
| `rescan` fails with *"::error::status-issue: the body file … could not be written"* | The lookup read the open issues but could not write the file the line names. That file holds the status issue's body, or is created empty when there is no status issue yet; the line is the same in both cases. The cause is on the runner: the file's directory is missing or not writable, the name is an existing directory, or the content could not be produced or moved into place. The content goes through a temporary file that is moved into place, so no half-written file and no temporary file is left; no issue number is passed on and the step fails as in the rows above. The status issue and its clock history are untouched | Re-dispatch rescan. If it recurs, read the step "catalogue status, the previously published data (Req 6.46)": it creates the directory (`mkdir -p "$OUT/status"`) before the lookup |
| `rescan`, step "catalogue status, the status branch fetched (Req 6.47, 6.79)", fails with *"::error::status-branch: branch status-data: origin cannot be asked"*, *"… commit … cannot be fetched from origin"* or *"… the files of … cannot be written to …"* | The status branch could not be read, so the last published clocks are unknown. It is never read as "no branch yet": no status, no commit to the branch and no page that day, and the check of the inactive definitions does not run (Req 6.67): the step "catalogue status, the previously published data (Req 6.46)" fails after it with *"::error::catalogue status: the status branch was not fetched …"*. Each close that would read `resolved:fixed` is held (Req 6.79) | Re-dispatch rescan once GitHub answers; git's own error stands above the line |
| `rescan`, step "issue lifecycle, decided on evidence (tested)", green with *"::error::seen versions: seen-versions.json: …; no close that could read fixed is graded and the file is left as it is until it is put back or removed (Req 6.79)"*, and *"::error::issue lifecycle: #… held: the record of the versions … was not read …"* for each close that waits | The record of the reported versions on the status branch is damaged, most likely by a push made by hand. Nothing is written over it, so the lines come back every day, and an issue's record is not filled meanwhile | Put the file back soon: find the last good commit with `git log origin/status-data -- seen-versions.json`, commit its file again on that branch with the ruleset `status-data-writer` disabled for that push ([where the status data is](#status-data)), then re-dispatch rescan. After more than 60 hours without a good record the open issues close as `resolved:absent` only. Removing the file also ends the errors, at the price that no issue open that day can read `resolved:fixed` any more |
| `rescan`, step "catalogue status, the clocks over the supported set (Req 6.46)", fails with `rescan-status: previous-dir: open …/rescan-out/status/previous/definitions/<name>.json: no such file or directory` or `rescan-status: previous-dir: parse …: …`; with an inactive definition the step "no inactive definition gained a digest or a tag (Req 1.15)" fails too, *"::error::check-inactive-digests: the previous status file …, named by index.json, is missing or does not parse (Req 1.15)"* | A file on the status branch is missing or damaged, `index.json` or one it names. The job that writes the branch refuses to commit such a set when a file is missing, so look for a push made by hand. No status and no page until it is repaired (Req 6.67) | Find the last good commit with `git log origin/status-data`, put its files back in a new commit on that branch with the ruleset `status-data-writer` disabled for that push ([where the status data is](#status-data)), then re-dispatch rescan |
| `rescan`, step "catalogue status, the clocks over the supported set (Req 6.46)", fails with `rescan-status: --previous-body: the issue holds a summary and no status data, the clocks are in the status files --previous-dir reads (Req 6.67)` | The rescan found no status branch, and the issue is already a summary, so the clocks are in neither place: the branch was deleted, or `triage.status_branch` was changed to a name that does not exist. Nothing is published and the clocks are not started afresh | Create the branch again at its last commit, whose id is in the summary of the last run's job "commit the status data" (`gh api -X POST repos/<owner>/<repo>/git/refs -f ref=refs/heads/status-data -f sha=<id>`), or push the old branch under the new name, with the ruleset `status-data-writer` disabled for it; then re-dispatch rescan |
| The job "commit the status data" fails with *"::error::status-branch: branch status-data: …"*, ending *"; nothing pushed"* or *"origin did not take the push of …; the branch there is as it was"* | The day's status was built but is not on the branch: GitHub did not answer, a ruleset refused the push, or the artifact lacks a file its index names. The issue and the page may already show the day. The closes and reopens decided that day are not applied (the `lifecycle-apply` rows above). The next rescan carries the clocks forward from the commit before, so a finding first absent on the missed day gets the next run's date as its fix date | Read the line's cause, then "Re-run failed jobs" on that run, before the next rescan; once a later run has committed, leave it, since a re-run would put the older day on top. Where the push was refused, look at the key: the secret `STATUS_DATA_DEPLOY_KEY` in the environment `status-data`, and the deploy key with write access ([operator setup](#operator-setup)) |
| The rescan's summary says *"catalogue status: no status branch yet, so the issue is left as it is and becomes a summary on the next run after the job status-data has made the branch"* | The run found no branch `status-data`: the first run with the status branch, or a new fork. The clocks came from the issue's JSON block, or from the day's evidence without one ([where the status data is](#status-data)) | None on that first run. If it repeats, read the job "commit the status data" |
| The page job fails at "deploy the catalogue page (Req 6.61)" with *"Multiple artifacts named "github-pages" were unexpectedly found for this workflow run"* | A re-run of a rescan whose commit still uploads every attempt under one name (its `rescan.yml` has no `page_artifact`): a re-run uses the workflow file of the run's own commit. Seen on both re-runs of run 48740732431 | Start a new rescan (Actions, rescan, "Run workflow"), or wait for the next scheduled one; either publishes the page. A newer rescan publishes it on a re-run too |
| The page job fails with *"::error::catalogue page: … still serves generated_at '…' after the deployment, expected …"* | The served `index.json` never showed this run's `generated_at` (a UTC timestamp to the second) in twelve reads ten seconds apart: the deployment did not go live, or the CDN still serves an earlier run's data. An earlier run of the same day does not satisfy the check | Read the deploy step of the page job; re-dispatch rescan |
| `validate` or the rescan's expiries step: *"::error file=triage/accepted-risk/…,line=…::risk treatment (Req 6.11): … has expired_at '…'"*, ending *"not a YYYY-MM-DD date, so Trivy will never expire it"*; or the same with *"(Req 6.7)"*, *"has decided_at '…'"* and the ending *"not a YYYY-MM-DD date, so its ceiling cannot be measured"* | The field carries something other than a plain date, most often a time of day (`2027-02-20 00:00:00`), which YAML reads as a datetime. `lint-accepted-risk.sh` refuses it and does not cut it to its day | Write the day alone, `YYYY-MM-DD`, in `triage/accepted-risk/<image>.yaml` |
| `validate`: *"::error file=triage/accepted-risk/…,line=…::risk treatment (Req 6.25): entry N repeats the id '…' and the statement of entry M; the report of Req 6.26 tells a file's entries apart by id and statement alone, so these two cannot be told apart"* | Two entries of one file carry one id and one statement word for word, most often an entry copied for a second binary whose statement was not rewritten. The line points at the first entry of that id (the lint anchors every line of an id there); N and M count the file's entries from 0 | Give each entry the statement of its own decision: what that binary's upstream is asked, or why that binary is accepted |
| The gate's tier step or the rescan's invariants step: *"::error::check-exceptions: triage/accepted-risk/….yaml: … has expired_at '…', not a plain YYYY-MM-DD date, so its ceiling cannot be measured"* | The same value, seen by the tier check. Before 2026-12-01 the entry was skipped silently; now it counts as a breach and the step fails | Write the day alone; the tier is then measured from `decided_at` to `expired_at` |
| A compile step (build, release or rescan) fails with *"compile-vex: ….yaml: … has expired_at '…', which is not a plain YYYY-MM-DD date; refusing to compile a day nobody wrote"* (or `decided_at`) | The compiler would have to publish an "Expires:" or a decision time cut from a datetime, a day nobody wrote. No document is written | Write the day alone in the exception file |
| `validate` fails with *"::error file=chart/…/chart.yaml::compat decision (Req 4.8): review_by is missing or not a YYYY-MM-DD date, so the decision can never be revisited"*, or *"compat decision (Req 4.5): decided_at is missing or not a YYYY-MM-DD date, so the clock has no start"* | The compat decision's date is absent, or carries a time of day or another shape. The line is the same for both causes | Write `review_by` and `decided_at` as plain `YYYY-MM-DD` dates in the chart's `compat:` block |
| `validate` fails with *"::error file=chart/…/chart.yaml::compat decision (Req 4.8): review_by … is more than 92 days after decided_at … (compat_ceiling); a lapse clears only with a dated re-decision, a new decided_at"* | `review_by` was moved past the ceiling without a new `decided_at` (finding F17). Example: decided 2026-11-23, `review_by` 2027-03-01 | Re-decide: today as `decided_at`, a `review_by` at most 92 days later, and the reasoning in the chart README. Inside the 92 days this line does not appear; a `review_by` moved alone is refused by the next row's line instead |
| `validate`, step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)": *"::error file=chart/…/chart.yaml::compat decision (Req 4.8): review_by moved from … to … but decided_at stayed …; record a new decision (a later decided_at)"*, or *"… but decided_at … is not later than the base's …; record a new decision (a later decided_at)"* | The pull request, or the push to `main`, changed the decision's `review_by` against the base without a `decided_at` later than the base's (finding F17, the owner's option B of 2026-12-02). Example: decided 2026-11-23, `review_by` 2026-12-24 moved alone to 2027-02-23 gives `review_by moved from 2026-12-24 to 2027-02-23 but decided_at stayed 2026-11-23; record a new decision (a later decided_at)` | Re-decide: today as `decided_at`, a `review_by` at most 92 days later, and the reasoning in the chart README (`decided_at` 2026-12-20 with `review_by` 2027-03-20 passes); or put the base's `review_by` back |
| `validate` fails with *"::error file=chart/…/chart.yaml::compat decision (Req 4.5): decided_at … is after today …; a decision is dated the day it is made"* | `decided_at` lies in the future, which would start the 92 days late (finding F17) | Write the day the decision was made |
| `validate` fails with *"::error file=chart/…/chart.yaml::compat decision (Req 4.8): review_by … has passed (today …); record a dated re-decision (a new decided_at and review_by) or retire the variant"* | The review date of the compat decision (register row M13) has passed; it fails from the day after `review_by` | Re-decide with a new `decided_at` and `review_by`, or retire the variant |
| The rescan's step "authenticity signals (Req 3.10, 3.13, 4.9)" fails with `::error::check-authenticity: chart <name>: chart.yaml does not parse; its compat review-by date was not evaluated (Req 4.10)`; the summary reads *"compat review-by dates: not evaluated for N chart(s) whose chart.yaml does not parse (Req 4.10)"* | `chart/<name>/chart.yaml` is not valid YAML, so the review-by date of its compat decision could not be read (finding F58). Example: in the valkey chart's `compat:` block, `review_by:` indented one space less than `reason:`. The chart is recorded as not evaluated (`ok: null` in `authenticity.jsonl`), counted in the "not measured" of the line "authenticity signals", and the script exits 2, so the run is red. No `supply-chain` issue is filed for it. On such a day the summary does not give the lapsed count of the other charts; the step log still names each lapsed one on its `::warning::` line. `validate` refuses such a file on a pull request (finding F58), so it reaches `main` by a direct push. Before batch 2's pull request A the chart was skipped without a word | Repair the file by pull request, then re-dispatch rescan |
| Rescan summary: *"compat review-by dates: not evaluated, check-authenticity.sh did not finish (the authenticity step names why; Req 4.10)"* | `check-authenticity.sh` stopped before its closing line (`check-authenticity: … lapsed compat review-by date(s) …`), so no compat date was read (finding F58). The known cause is the read of the active set refusing: the step log carries `::error::active_definitions: no catalogue-policy.yaml under … (Req 1.13)` or a line `::error file=catalogue-policy.yaml::active_definitions: … (Req 1.13)` naming what is wrong with `active_set`. The script stops before any signal too, so the line "authenticity signals" reads 0 verified, 0 mismatched, 0 not measured, and the step is red. Before batch 2's pull request A this case printed *"0 lapsed compat review-by date(s)"* | Repair what the error line names by pull request, then re-dispatch rescan |
| `validate` fails with *"::error::lint-compat: catalogue-policy.yaml compat_ceiling is None; it is required, whole days written as `<n>d`"*, exit 2 (or the same naming the value found) | `compat_ceiling` is missing from `catalogue-policy.yaml` or not whole days like `92d`; no decision is judged without it | Restore `compat_ceiling: 92d` |
| *"::error::lint-accepted-risk: DHC_TODAY '…' is not a plain ISO date (YYYY-MM-DD), refusing rather than reading the wall clock instead"*, exit 2; the same line from `check-exceptions` and `lint-compat` | `DHC_TODAY`, the variable that sets the day for a test or a replay, is set to something that is not exactly `YYYY-MM-DD` (`2026-12-1`, a timestamp). The script does not fall back to the wall clock, so a mistyped day cannot pass as today. No workflow sets the variable | Unset `DHC_TODAY`, or set it to a plain date |
| `validate`, step "register review dates have not passed (F92; Req 9.14)": `::error::lint-register-dates: <id>: review-by <date> passed <n> days ago (Req 9.14)` | The row's review date in the manual controls register (`docs/CONVENTIONS.md`) is before today. Example: `::error::lint-register-dates: M5: review-by 2026-10-22 passed 44 days ago (Req 9.14)` on 2026-12-05. The step fails every pull request until the row changes, whatever the pull request touches | Do the review the row names (M5: re-measure cosign v3), record it (a LOG entry), then write the next date in the row's "Review by" cell in the same pull request |
| The same step: `::error::lint-register-dates: <id>: review-by cell does not start with a date, none or per` | The cell starts with something else: a name before the date (`valkey: 2026-12-24`, M13's old cell), a word (`soon`), a date with a time of day, or nothing | Start the cell with a plain `YYYY-MM-DD` date, `none`, or `per ` (`per entry`); a date kept elsewhere is written `none: the date lives in ...`, as M13 does |
| The same step: `::warning::lint-register-dates: <id>: review-by <date> has <n> days left (window 14 days, Req 9.14)` | The date is at most `expiry_warning` days ahead; a warning, the step stays green | Plan the review before the date; the rescan's summary lists the same line daily |
| The same step: `::error::lint-register-dates: docs/CONVENTIONS.md: no '## Manual controls (Req 9.14)' section, so the register cannot be read`, or `... no table under '## Manual controls (Req 9.14)'`, or `... the register under '## Manual controls (Req 9.14)' has no 'Review by' column` | The heading was renamed, the table moved or split from its heading, or the column renamed | Restore the heading, the table right under it, and the `Review by` column header |
| The rescan's summary, section "Register review dates": `_not evaluated: lint-register-dates.sh exited 2; the step log names the cause_` | The lint could not read the warning window: `expiry_warning` missing from `catalogue-policy.yaml` (the log shows `::error::triage-policy: expiry_warning is missing (catalogue-policy.yaml triage section, Req 6.49)`), or PyYAML not importable. The step does not fail the run | Repair the cause named in the log; the next rescan lists the dates again. `validate` fails on the same cause |
| A compile step fails with *"compile-vex: scan report '…' has no CreatedAt that reads as a time, so the day of the evidence is unknown; refusing to measure exceptions against the wall clock"* | The scan report handed to the compiler has no `CreatedAt`, or one that is not a timestamp: a cut or hand-made report. Dated by the wall clock instead, the compile would not be reproducible from its inputs | Read the scan step that wrote the report and scan again; Trivy writes `CreatedAt` into every report |
| `validate`, step "time rule, clocks in UTC and one day reader (T1 to T4)": *"::error file=<path>,line=<n>::lint-time: T1 the clock command is called without -u; …"* (or `T2`, `T3`, `T4`), then *"lint-time: <n> violation(s)"* | A script, a suite or a workflow reads the clock in local time (T1: `date` without `-u`; T2: `datetime.now()`, `utcnow`, `today`), defines its own `as_date` or `as_day` (T3), or takes `max(` over a name ending in `stamps` (T4) | Fix the named line: add `-u`; read the clock with `datetime.timezone.utc`; import `as_day` from `scripts/days.py`; parse the timestamps before comparing them. The lint reads text: a comment after code on the line and a `date` at a command position inside a quoted string count too |
| The gate or `rescan` fails with *"::error::check-exceptions: no usable KEV set at …: …; the tiers cannot be evaluated, refusing rather than evaluating without it (Req 6.59, 6.60)"* | The KEV file downloaded and parsed but is not the catalogue. The middle of the line says which: *"it has no 'vulnerabilities' list"*, *"its 'vulnerabilities' list is empty"*, *"it has no usable 'count' to check its … entries against"* or *"its 'count' says … but the list holds …"* (an empty object, an API message such as a rate limit, a cut download). The same line with an exception name in brackets, such as *(JSONDecodeError)*, is a file that does not parse or is missing. No tier is evaluated: the pull request fails closed, and in the rescan the reporter and the status refuse the same file (next row) | Re-run the pull request's checks or re-dispatch rescan; if it recurs, fetch the address `triage-policy.sh . kev-feed` prints and read what it serves |
| `rescan` fails at "build issue set (tested reporter)" with `::error::build issue set: …/enumeration.tsv is missing; no issue set today (Req 6.3)`, or its log ends with *"rescan-report: enumeration: …"* or a line that names an image the enumeration does not hold | The day's list of published tags is missing, holds a line of another form (the message names the line), or lacks an image that was scanned. Without it a new issue would name no release (Req 6.75), so none is built that day | Read the step "enumerate" of the same run, which writes that file. A blip: run the rescan again; a finding not filed has no marker, so the next run files it |
| `rescan`: the step log of the fill-in step, "build issue set (tested reporter)" or the status step ends with *"rescan-report: kev: KEV catalogue: 'vulnerabilities' is missing or empty"*, *"rescan-report: kev: KEV catalogue: 'count' is missing"* or *"rescan-report: kev: KEV catalogue: 'count' is … but 'vulnerabilities' holds … entries"* (`rescan-status:` in the status step) | The same shape rule in the Go reader: the KEV file on disk is not the catalogue. Before cluster 3.6 the reporter warned and filed issues saying "CISA KEV: no"; now no open issue is edited, no issue set is built and no status is published that day | As the row above; the invariants step of the same run carries the `check-exceptions` line |
| `rescan` warns *"::warning::epss-lookup: the EPSS lookup failed (curl), no scores for this run"* or *"… (the answer is not a JSON object with a data list), no scores for this run"*, then *"::warning::enrich: the EPSS lookup failed; today's new issues carry 'EPSS: unavailable' and a later run fills the cell in (F18)"* | FIRST.org's EPSS API did not answer after curl's retries (every kind of failure is retried three times, redirects are followed), or answered with something that is no score list. The run is not red for it: new issues are filed with the EPSS cell `unavailable (lookup failed on <date>)`, and open issues keep their EPSS cells that day | None. The first run whose lookup answers and asks for the id fills the cell in on the open issue. If the warning stays for days, read the curl error in the enrich step's log |
| `rescan` warns *"::warning::epss-lookup: the EPSS lookup failed (the answer is incomplete, .total is larger than the data list), no scores for this run"*, then the enrich warning of the row above | FIRST.org answered, but its `total` is larger than the number of rows in the answer: the day's CVE ids exceed the API's page size and the answer was cut. A cut answer is treated as no answer, so no CVE reads `n/a` only because its row fell off the page. The day goes on as in the row above | The warning returns every day while the id count stays above the page size: the lookup in `scripts/epss-lookup.sh` then needs to ask in batches, a code change by pull request |
| `rescan` fails with *"::error::enrich: scripts/epss-lookup.sh ended with exit code …; today's issue set is not built (F18)"*; with exit code 2 the log line above it reads *"epss-lookup: cannot read the ids file …/cves.txt"* or *"::error::epss-lookup: catalogue-policy.yaml feeds.first-epss is missing or empty, and this script keeps no default of its own (Req 7.13)"* | The lookup script ended with a code that is neither 0 (scores) nor 3 (lookup failed). Code 2 is a usage error, an ids file it could not read (the scan step left no `cves.txt`, so nothing was asked), or a policy file that declares no EPSS address. Neither scores nor a failure day exist. The steps after it are skipped, not failed: the dedup step runs only when the enrich step succeeded, and the fill-in step and the reporter run only when the dedup step succeeded. No open issue is edited and no issue set is built that day | Read the enrich step's log for the script's own message and the scan step's log for why the file is missing; for the missing address restore `feeds.first-epss` in `catalogue-policy.yaml` (validate's schema step refuses a pull request without it); re-dispatch rescan |
| `rescan` fails with *"::error::fill in the cells: …/epss.json is missing; no open issue is edited today (F18)"* or *"::error::fill in the cells: …/kev.json is missing; no open issue is edited today (F19, Req 6.60)"* | Two guards that should not be seen. The fill-in step runs only after the enrich step succeeded (through the dedup step's condition), and the enrich step succeeds only with the KEV catalogue on disk and with either the EPSS answer on disk or the failed lookup recorded; a feed outage or a failed lookup script ends at the enrich step and this step is skipped. If one of the lines appears, a step's `if:` condition or the handling of the files changed. The cells of open issues are not touched | Compare the `if:` conditions of the enrich, dedup and fill-in steps in `rescan.yml` and the places that write `epss.json` and `kev.json` with the last run that was green; correct the change by pull request, then re-dispatch rescan |
| `rescan` fails with *"::error::fill in the cells: …/cves.txt is missing, the ids the EPSS lookup asked for; no open issue is edited today (F18)"*, or the fill-in step's log ends with *"rescan-report: asked: …"* | A guard that should not be seen, as in the row above. The enrich step's lookup reads the same list and ends with exit code 2 when it cannot (two rows up), after which this step is skipped; so the line means a step's `if:` condition or the handling of the file changed, or the file went away between the two steps. What the guard protects: without the list the step cannot tell an id that has no score from an id nobody asked about, so it edits no open issue, the KEV cells included. Checked only on a day the lookup answered; the day's new issues are still filed | Compare the `if:` conditions and the scan step, which writes `cves.txt`, with the last run that was green; correct the change by pull request, then re-dispatch rescan |
| An open issue's EPSS cell still says `unavailable (lookup failed on <date>)` although later lookups answered | By design: the cell is filled in only for an id the day's lookup asked for, and the finding has not been in the supported reports since (its platform manifest was not scanned, or the finding is gone and the issue waits for its close). Nobody asked FIRST.org about the id, so the cell does not claim an answer | None. The first run that reports the finding again asks for the id and fills the cell in; an issue whose finding is gone is closed by the rescan on evidence |
| `rescan`: the fill-in step's log shows *"rescan-report: epss: … (leaving the EPSS cells alone)"* | The EPSS file on disk is no score list: it cannot be read, does not parse, or parses but holds no `data` list (the middle of the line says which). A warning: the KEV cells are still refreshed and no EPSS cell is rewritten, so an `unavailable` cell is not turned into `n/a` by a file that holds no answer | None; the next run whose file holds a data list fills the cells in |
| Kyverno gate fails `require-image-digest` on a new chart | Tag-only or placeholder image reference | Pin the real digest; if the image hasn't published yet, leave it unpinned and land the image first (never placeholder) |
| `validate` fails at "chart pins and compat decisions (Req 4.5, 4.8)" with *"upstream.version: '>=0.0.0' is not a regex match."* | The chart pin is not one exact version: a range, a wildcard or build metadata (finding F15). Helm would read it as a constraint and could render a newer chart | Pin one exact version (`X.Y.Z`, one leading `v` only where the repository writes it) and its sha256: [bumping a chart pin by hand](#bumping-a-chart-pin-by-hand) |
| `validate` fails at the same step with *"upstream.sha256: Required field missing"*, or *"upstream.sha256: '…' is not a regex match."* | The pin has no archive checksum, or one in another shape (upper case, too short, a `sha256:` prefix) | Record the 64 lower-case hex of the archive: [bumping a chart pin by hand](#bumping-a-chart-pin-by-hand) |
| `validate` fails at the same step with *"compat.issue: '…' is not a regex match."* | The compat decision's upstream issue is not an https address with a host and a path, for example `n/a` (Req 4.5, finding F56) | File the issue upstream and record its address, for example `https://github.com/valkey-io/valkey-helm/issues/247` |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `… permissions must be a map of scopes: workflow says 'write-all' (Req 7.10)`, or `… declared 'read-all' …` | A permissions block, in the workflow or in its declaration, is one word, which grants every scope at once (finding F83) | Name each scope and its level, for example `contents: read`, in both places |
| `validate` fails with *"proof_entries: proofs entry '…' … reason has more than one line …"* | A reason under `proofs:` in `catalogue-policy.yaml` runs over more than one line; each entry is reported as one line (Req 5.9, 5.10, finding F61) | Write the reason on one line |
| `chart` fails with *"::error::render-chart: <name> <version>: chart.yaml has no upstream.sha256"* | An adapted chart's pin without its checksum reached the render (validate refuses it too) | As the row above |
| `chart` fails with *"::error::render-chart: <name> <version>: helm pull failed"* | helm could not download that version: the version does not exist in the repository, or the repository did not answer. helm's own message is in the lines above | Check the version against the repository's index; re-run when the repository answers |
| `chart` fails with *"::error::render-chart: <name> <version>: sha256 mismatch, expected <pinned>, got <served>"* | The archive the repository serves is not the one pinned: the version was republished upstream under the same number, or the recorded sha256 is wrong (a hand edit, or an index digest that differs from its archive) | Never copy `<served>` into the pin on its own. Compare the index digest with `sha256sum` of the pulled archive ([bumping a chart pin by hand](#bumping-a-chart-pin-by-hand)); a republished version is the owner's decision |
| `e2e` fails with *"<component>: <name> <version>: chart.yaml has no upstream.sha256"*, *"… helm pull failed: …"*, *"… reading the pulled archive: …"* or *"… sha256 mismatch, expected <pinned>, got <served>"* | The same checks in the e2e installer (`install.Deploy`, `test/install`), before helm installs or upgrades the proposed chart; helm's output follows a failed pull | As the `chart` rows above |
| Kyverno gate fails a carried policy: *"policy disallow-privilege-escalation -> resource default/Deployment/<name> failed: 1 - Privilege escalation is disallowed. All containers must set the securityContext.allowPrivilegeEscalation field to `false`."* (or another of the nineteen, each named for its control, for example `require-run-as-nonroot`, `restrict-seccomp-strict`, `disallow-capabilities-strict`) | A pod or one of its containers, init containers or ephemeral containers breaks the restricted Pod Security Standard (finding F16); the policy's name and its message name the control and the field | Set the named field in `config/values-hardened.yaml` at the level the message names; the canonical block is in [Adapt a chart](#adapt-a-chart). Never edit the carried file: `scripts/lint-carried.sh` fails validate on it (Req 7.14) |
| e2e fails before any spec runs: `chart "<name>" is in the harness registry (test/harness) but has no entry in componentSpecs (test/e2e/components_test.go): no spec would run for it` | The chart was added to `harness.Components` only; the specs iterate `componentSpecs`, so nothing would install or probe it | Add the chart's entry to `componentSpecs` in `test/e2e/components_test.go`: its pod selector, the replica count readiness waits on, any extra install arguments |
| e2e pods stuck `ImagePullBackOff` locally | Chart pins the index digest; a `kind load`-ed image can't match it | Let pods pull from ghcr (public), or mirror the workflow's kubelet-credential step |
| grafana bump PR carries the version edit alone and fails validate's coherence lint | No public index carries its build id yet (recurring upstream gap on 13.x) | Wait, or confirm the id and pass `REFRESH_GRAFANA_BUILD_ID`; the refresh refuses rather than guesses |
| Build-layer bump green everywhere except one image's scan gate | Toolchain bump fixed compiled images' stdlib CVEs; a repackage image's prebuilt binaries keep theirs | Triage the repackage image separately — usually the transfer lane |
| `go get` / network call inside a definition's `runs:` fails: *network is unreachable* | Build stages have no egress — by design; acquisition happens only in the declared fetch phase | Declare the source in `files:`, or use the frontend's bump action for dependency surgery |
| `validate`, step "live-evidence ledger covers every criterion (Req 7.11)": `::error file=docs/live-evidence.md::live evidence (Req 7.11): row <criterion> unexercised reason names none of 'harms consumers: <why>', 'carried to the successor: <event>' or 'awaiting: <event>'` | An `unexercised` row's evidence cell starts with anything else, for example `No release-time scan has failed yet` (finding F31) | Start the cell with its kind: `awaiting: <the event that will exercise it>`; only where a live exercise harms consumers, `harms consumers: <why>`; only where the owner has decided that the row goes to the successor unexercised, `carried to the successor: <event>` with the LOG entry of that decision cited (task 28.2) |
| The same step: `::error file=docs/live-evidence.md::live evidence (Req 7.11): row <criterion> reason '<kind>' gives no text after its kind` | The cell is `awaiting:`, `harms consumers:` or `carried to the successor:` and nothing more | Name the event or the harm after the kind |
| The same step: `::error file=docs/live-evidence.md::live evidence (Req 7.11): row <criterion> carried to the successor cites no LOG <date> heading for its decision (Req 7.11)` | A row carried to the successor names no `triage/LOG.md` entry; the decision that carries it is such an entry (Req 7.11 as amended 2026-12-25) | Record the owner's decision in a dated entry and cite it in the row, `LOG 2026-12-25`; without a decision the row stays `awaiting:` |
| The same step: `::error file=docs/live-evidence.md::live evidence (Req 7.11): row <criterion> <exercised\|defect> cites no LOG <date> heading (Req 7.11)` | An `exercised` or `defect` row's evidence names no `triage/LOG.md` entry (finding F31) | Add the entry that records the evidence, `(LOG 2026-10-26)`; if no entry records it yet, write one dated today and cite it |
| The same step: `::error file=docs/live-evidence.md::live evidence (Req 7.11): row <criterion> cites '<citation>', which resolves to no heading in triage/LOG.md` | The cited date or slug is no heading of `triage/LOG.md`, for example a typo in the date | Cite a heading that exists; `scripts/lint-log-anchors.sh resolve . 'LOG.md <date>'` prints `ok` or `no` for one citation |
| `scripts/lint-live-evidence.sh --cut` (task 12.1): `::error file=docs/live-evidence.md::live evidence (Req 7.11): <criterion> is still awaiting: <event> at the cut (Req 7.11)` | By design: at the successor's cut no row may still wait on an event | Exercise the mechanism and record it; or, where a live exercise harms consumers, change the reason to `harms consumers: <why>` with the owner's decision; or, where the owner decides that the row goes to the successor unexercised, to `carried to the successor: <event>` citing the LOG entry of that decision |
| `validate`, job "one image, the others switched off" or "one image, the others removed": `::error::one-image-checks: one image, <copy>: step '<step>' failed with exit <n>: <script> (Req 7.26)`, and `one image gate` red with it | A check or a suite passes on this tree and not on a copy that holds one image: usually a case that names an example image, its chart or a count of definitions | Reproduce it: `scripts/one-image-copy.sh removed /tmp/one-image`, then run the named script there. Let the case bring its own example, or run it only where the example is and print a line where it is not. When the same step is red in the job of this tree too, fix that one first |
| The same job: `::error::one-image-checks: … has a key the script does not handle: '<key>' (Req 7.25)`, `… has a condition the script does not know: …` or `… holds an expression the script does not know: …` | A step or a job of `validate.yml` uses something `one-image-checks.sh` has not been taught to run as GitHub does, for example `timeout-minutes`, so it refuses to guess and ran nothing | Write the step with what the script knows, or teach the script the new form with a case in its suite, in the same pull request |
| `validate`, step "ruleset export keeps the declared gates (Req 9.8)": `::error::lint-governance-policy: main_sec.json does not require "<check>" (catalogue-policy.yaml governance.required_checks)` | A declared check is missing from the export's required status checks, for example `build gate` deleted from `.github/rulesets/main_sec.json` or exported over it from the UI (finding F32) | Put the check back in the export; to drop it on purpose, remove it from `governance.required_checks` in the same pull request ([committed rulesets](../.github/rulesets/README.md)) |
| The same step: `::error::lint-governance-policy: main_sec.json carries no <type> rule (catalogue-policy.yaml governance.required_rules)` | A declared rule type, for example `code_scanning`, is gone from the export | Restore the rule, or remove the type from `governance.required_rules` in the same pull request |
| The same step: `::error::lint-governance-policy: main_sec.json: strict_required_status_checks_policy is False, not true (a gate passed on a stale base would count)` | The export no longer requires branches to be up to date before merging | Set it back to `true` in the export |
| The same step: `::error::lint-governance-policy: main_sec.json: dismiss_stale_reviews_on_push is False, not true (an approval would outlive the change it was given for) (Req 3.19)` | The export no longer withdraws an approval when a push changes the diff | Set it back to `true` in the export |
| The same step: `::error::lint-governance-policy: "<check>" is no job name in any .github/workflows/*.yml or *.yaml (catalogue-policy.yaml governance.required_checks)` | A job was renamed or removed while its name stays declared (a required check nothing reports would block every pull request), or the declaration has a typo | Declare the job's new `name:` in `governance.required_checks` and the export in the same pull request |
| The same step: `::error::lint-governance-policy: main_sec.json: "enforcement": "<value>" does not enforce (main_sec must be active)` | The export is switched off or set to evaluate, for example `"enforcement": "disabled"` exported from the UI; the daily comparison would then keep the live ruleset equal to a ruleset that enforces nothing | Set `"enforcement": "active"` in the export |
| The same step: `::error::lint-governance-policy: main_sec.json: "target": "<value>", not "branch"` | The export targets tags or pushes instead of branches | Set `"target": "branch"` in the export |
| The same step: `::error::lint-governance-policy: main_sec.json: conditions.ref_name.include lacks ~DEFAULT_BRANCH` | The export no longer applies to the default branch, for example `include` narrowed to another branch name | Put `~DEFAULT_BRANCH` back in `conditions.ref_name.include` |
| The same step: `::error::lint-governance-policy: main_sec.json: conditions.ref_name.exclude holds ~DEFAULT_BRANCH` | The export excludes the default branch, so it applies nowhere that counts | Remove `~DEFAULT_BRANCH` from `conditions.ref_name.exclude` |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `::error file=.github/workflows/<wf>::lint-workflow-policy: <wf>: top-level env variable '<NAME>' differs from its declaration in workflows.<wf>.env: workflow says '<a>', declared '<b>' (Req 7.10)`, or `… is not declared under workflows.<wf>.env …`, or `declares env variable '<NAME>' … but the workflow carries no such top-level env variable`, or `job '<job>' step '<step>' sets env variable '<NAME>' again …` | A workflow's top-level `env:` block and its declaration in `catalogue-policy.yaml` no longer say the same, or a declared variable is set a second time below the top level, where it would override the declared value in silence. Example: `feeds.trivy-db` was changed and `TRIVY_DB_REPOSITORY` in `build.yml` was not | Make the workflow line and the feed's address equal (the declaration under `workflows` is an alias of the feed); declare a new top-level variable under `workflows.<wf>.env`; remove the second place. A comment or a printed line in a `run:` text that holds `<NAME>=` is refused too: reword it |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `::error file=.github/workflows/<wf>::lint-workflow-policy: <wf>: job '<job>' runs-on differs from the top-level runner in catalogue-policy.yaml: workflow says '<a>', declared '<b>' (Req 7.10)`, or `… runs-on differs from its declaration in workflows.<wf>.jobs.<job>.runs-on …`, or `declares job '<job>' in catalogue-policy.yaml under workflows.<wf>.jobs, but the workflow carries no such job`, or `job '<job>' has an entry … that declares none of a runner, permissions and an environment`, or `job '<job>' has neither runs-on nor uses …`, or `job '<job>' calls a reusable workflow and has no runner of its own, but … declares one`, or, once at the policy file, `::error file=catalogue-policy.yaml::lint-workflow-policy: catalogue-policy.yaml declares no top-level runner …` | A job's `runs-on:` line and the runner declared for it no longer say the same (task 21.5). The runner declared for a job is its entry's `runs-on` under `workflows.<wf>.jobs` where it has one, the top-level `runner` otherwise; the two are compared as parsed YAML, so `ubuntu-latest` and `[ubuntu-latest]` differ though GitHub reads both the same. Examples: `runner` was changed to `[self-hosted, linux]` and every job still on `ubuntu-latest` is named, one line each, until its line follows (GitHub shows ten error annotations of one step, so past ten jobs read the step's log, which holds every line and the count `N declaration mismatch(es)`; the drill on #513 named thirteen); a job was renamed and its entry stayed behind; Renovate moved e2e's `ubuntu-24.04` and not its entry | Make the job's line and its declaration say the same, in the form the policy file writes; give a job that runs elsewhere its own entry under `workflows.<wf>.jobs.<job>.runs-on` with its reason; remove an entry left behind or one that declares nothing |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `::error file=.github/workflows/<wf>::lint-workflow-policy: <wf>: job '<job>' names secret '<NAME>', which is not declared under workflows.<wf>.secrets (declared secrets: …) (Req 7.10)`, or `… which is not declared under workflows.<wf>.jobs.<job>.secrets, where a job that names an environment has its secrets declared …`, or `… which is declared at the workflow, under workflows.<wf>.secrets, and belongs at the job's entry, under workflows.<wf>.jobs.<job>.secrets …`, or `names secret '<NAME>' outside its jobs, which is not declared under workflows.<wf>.secrets …`, or `declares secret '<NAME>' under workflows.<wf>.secrets in catalogue-policy.yaml, but neither a job of the workflow without an environment nor a text outside its jobs names it`, or `declares secret '<NAME>' under workflows.<wf>.jobs.<job>.secrets in catalogue-policy.yaml, but job '<job>' does not name it`, or `job '<job>' names no environment, but its entry declares secrets under workflows.<wf>.jobs.<job>.secrets …`, or `job '<job>' reads secrets without naming one, in '<expression>' …` (without a job: `reads secrets without naming one outside its jobs …`), or `job '<job>' hands every secret to the workflow it calls, with 'secrets: inherit' …` | A workflow and the policy file no longer name the same secrets (task 32.2). The file's lists are what a copy of the repository is told to set on GitHub, so a secret a workflow reads has to stand on its list and a name nothing reads has to leave it. A job without an `environment:` key reads the repository's secrets, listed once per workflow; a job with that key has its secrets listed at its own entry, as that environment's, which is stricter than GitHub, where such a job can read the repository's secrets too. A read is `secrets.NAME` or `secrets['NAME']` inside `${{ }}` or in an `if:` value; names are compared without regard to case and printed in capitals; `GITHUB_TOKEN` is never asked for; words in a comment, outside an expression or between single quotes are not read. Example: a step of `renovate.yml` gains `DRILL_NEW: ${{ secrets.DRILL_NEW }}` and validate fails with `renovate.yml: job 'renovate' names secret 'DRILL_NEW', which is not declared under workflows.renovate.yml.secrets (declared secrets: 'DHI_USERNAME', 'DHI_TOKEN', 'RENOVATE_TOKEN')` | Add the name to the list the line names, or take the read out; remove a name nothing reads; where the job runs in an environment, list the name at the job's entry and put that secret into the environment on GitHub. A read without a name (`toJSON(secrets)`, a computed index, `secrets: inherit`) cannot be declared: read each secret by its own name, and pass secrets to a called workflow name by name |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `::error file=.github/workflows/<wf>::lint-workflow-policy: <wf>: job '<job>' names environment '<name>', which is not declared under workflows.<wf>.jobs.<job>.environment (Req 7.10)`, or `job '<job>' environment differs from its declaration in workflows.<wf>.jobs.<job>.environment: workflow says '<a>', declared '<b>'`, or `job '<job>' names no environment, but workflows.<wf>.jobs.<job>.environment in catalogue-policy.yaml declares '<name>'`, or `job '<job>' names its environment by an expression, '<as written>' …`, or `job '<job>' has an environment key that holds no plain name … workflow says <what stands there>` | A job's `environment:` and its entry in the policy file no longer say the same (task 32.2). An environment is GitHub's named place for a job's secrets and rules, kept outside the files as a secret is, so the policy file names each one a copy has to create. The name is compared as written, though GitHub compares it without regard to case. A name that GitHub settles only when the job runs (an expression) and a key without a plain name cannot be declared and fail whatever the file says; an expression in the map's `url:` is no part of the name. Example: the line `environment: github-pages` is taken out of the entry of `rescan.yml`'s job `page` and validate fails with `rescan.yml: job 'page' names environment 'github-pages', which is not declared under workflows.rescan.yml.jobs.page.environment` | Make the job's line and its entry's `environment` say the same; remove an entry's `environment` where the job names none; write the environment's name out, in quotes where it is a number |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `::error file=.github/workflows/<wf>::lint-workflow-policy: <wf>: job '<job>' [step '<step>'] sets '<NAME>' in its env block` (or `in its container's env block`, `in its container's options`, `on its shell line`, `in its run text (it holds '<NAME>=')`), or `writes '<NAME>' to the environment file`, `... a variable that steers a tool from outside the scripts, and workflows.<wf>.env does not declare it (Req 7.10)`; `... exports shell function '<fn>' (<how>) ...`; `... turns allexport on ...` | A job, a step, a container, a shell line or a write to the environment file sets a `TRIVY_` or `XDG_` name, `HOME`, `BASH_ENV`, a shell function every later shell inherits, or turns allexport on. Measured on 2026-12-15: `XDG_CACHE_HOME` pointing at an empty database gave a scan of 0 findings, and a `BASH_ENV` file or an exported function switched off the scripts' own refusal of `TRIVY_` settings | Remove it. A setting a scan needs is a flag in the script, where review sees it; a value every job needs is declared in the top-level `env:` block and under `workflows.<file>.env` in the policy file. A comment line is not read; a printed line that sets nothing (`echo "HOME=$HOME"`) passes |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `::error file=.github/workflows/rescan.yml::lint-workflow-policy: rescan.yml: drill option '<name>' has no entry under triage.drills in catalogue-policy.yaml, so it has no substitute address to fetch (F86, Req 7.7)`, or `… drill entry '<name>' under triage.drills in catalogue-policy.yaml is not an option of the drill input, so its address is never fetched (F86, Req 7.7)`, or `… drill entry 'none' under triage.drills in catalogue-policy.yaml is not allowed, because the option none substitutes nothing and so has no substitute address (F86, Req 7.7)` | The rescan's `drill` options and the substitute addresses no longer name the same drills: one was added, renamed or removed alone, or an address was given to `none`, which substitutes nothing. Example, made up: `kev-synthetic` deleted from `triage.drills` and left as an option | Add the missing one or remove the one left over; remove an entry named `none`. An option stands in two places, the workflow's input and its declaration under `workflows.rescan.yml.inputs.drill`; the address stands under `triage.drills` |
| `validate`, step "workflow settings vs policy file (Req 7.10)": `::error file=.github/workflows/<wf>::lint-workflow-policy: <wf>: job '<job>' runs a script of this repository, but the step directly after its checkout is not 'run: scripts/setup-tools.sh', which installs the pinned tools (Req 7.44)`, or `job '<job>' installs the pinned tools in a step whose if: may skip it: workflow says '<condition>', allowed is only the condition scripts/lint-validate-steps.sh requires`, or `job '<job>' installs the pinned tools in a step that may fail unseen: its continue-on-error is <value>, allowed is only false` | The job's scripts could read YAML with the PyYAML of GitHub's machine: the install step is missing, stands later or does more than the one call; or its `if:` may skip it; or the job goes on after it failed. Example: on 2027-01-01 the lint named the job `approve` of `renovate-approve.yml`, which ran `scripts/judge-renovate.sh` without the step | Put a step with `run: scripts/setup-tools.sh` and nothing else directly after the checkout; take its `if:` out, or in `validate.yml` write exactly `${{ !cancelled() && steps.checkout.outcome != 'failure' }}`; take `continue-on-error` out |
| A job's step "pinned tools (Req 7.43)": `::error::setup-tools: python imports PyYAML <version> from <file>, not the pinned <version> from <directory> (Req 7.43)`, exit 1 | Python found a PyYAML outside the fresh environment the script made, so its checksum was never checked. The version may even be the pinned one: the place decides. Example, made up: the job sets `PYTHONPATH` to a directory that holds a `yaml` of its own | Take out what puts the other copy first, most often a `PYTHONPATH` in an `env:` block or a line written to `$GITHUB_ENV`, and run the job again |
| The rescan's consumer smoke step: `::error::consumer-smoke: the environment sets <names>, Trivy settings other than TRIVY_DB_REPOSITORY, which can hide findings, so the published recipe was not run against <ref> (Req 6.70)` | A `TRIVY_` variable other than the declared database address is in the step's environment; the published recipe would have scanned with it | Remove the variable from the workflow; the recipe itself stays as published |
| `validate`, step "verification renderings drift check (Req 7.8, 7.9)", or the rescan's re-attestation step: `::error::render-verification: catalogue-policy.yaml verification.rekor is missing or empty, and this script keeps no default of its own (Req 7.13)`, the same line from `reattest`, exit 2 | The policy file declares no transparency log. Neither script keeps a default: the renderer writes nothing and the re-attestation attests nothing | Restore `verification.rekor` in `catalogue-policy.yaml` (the public log is `https://rekor.sigstore.dev`) and re-run `scripts/render-verification.sh`; validate's schema step refuses a pull request without the key |
| `validate`, step "verification renderings drift check (Req 7.8, 7.9)": `::error::render-verification: catalogue-policy.yaml verification.roles: roles re-attester and rescan both map to the recipe variable RESCAN; rename the role (Req 2.25, 7.8)`, or `... maps to the recipe variable REF ...`, or `... which is no name bash takes for a variable`, exit 2 | A role that a step of the recipe names would get a shell variable another role, or the recipe itself (`REF`, `ISSUER`), already uses, or a name bash cannot assign: the signing role is `BUILD`, `re-attester` is `RESCAN`, any other role its name upper-cased with `-` as `_`. Nothing is written | Rename the role under `verification.roles` and where `verification.required` names it, then re-run `scripts/render-verification.sh` |
| `validate`, step "verification renderings drift check (Req 7.8, 7.9)": `::error::render-verification: catalogue-policy.yaml verification.provenance.expectations.ref holds U+2028, which YAML readers take for a line break, and Kyverno then drops the whole policy (Req 2.25, 2.28)`, exit 2 | A provenance expectation holds U+0085, U+2028 or U+2029, usually pasted in with a value; the renderer names the key and the character and writes nothing | Retype the value under `verification.provenance.expectations` without the character and re-run `scripts/render-verification.sh` |
| `validate`, step "every definition inside the declared registry namespace (Req 7.15)", or a `build` job's step `meta`: `::error file=image/<name>/image.yaml::lint-definition-registry: <name>: image '<image>' is outside the declared registry namespace '<namespace>' (catalogue-policy.yaml verification.registry, Req 7.15)`, exit 1 | The definition publishes somewhere the policy file does not declare: a namespace moved in `catalogue-policy.yaml` and this definition not with it, a typo in the `image:` line, or a name with an empty segment (`…/dhc//valkey`) | Write the definition's `image:` as `verification.registry`, a slash and its name, or move `verification.registry` if the namespace is what changed. A definition without an `image:` line is named the same way, with `no image: line` |
| The same step: `::error::lint-definition-registry: …` with exit 2, for example `catalogue-policy.yaml verification.registry is missing or empty, and this script keeps no default of its own (Req 7.15)` | Nothing could be judged: no policy file, one that does not parse or is no map, a `verification` that is no map, a `verification.registry` that is missing, empty or no text, no definition under `image/`, or, in a build job, a name without its file | Restore the value or the file the line names. The policy file schema step names a malformed value by its key on the same pull request |
| `validate`, step "the catalogue's own name agrees in the policy file and every definition (Req 7.18)": `::error file=catalogue-policy.yaml,line=<n>::lint-catalogue-name: signer identity verification.roles.<role>.identity '<value>' names a repository other than the declared source repository '<repository>' (catalogue-policy.yaml verification.provenance.expectations.source_repository, Req 7.18)`; the same for `provenance expectation verification.provenance.expectations.builder_identity`; `unsigned control digest verification.control '<value>' lies outside the declared registry namespace '<namespace>' (catalogue-policy.yaml verification.registry, Req 7.18)`; with `file=image/<name>/image.yaml` for `home address <name>: os-release.home-url`, `bug-report address <name>: os-release.bug-report-url` and `source annotation <name>: annotations."org.opencontainers.image.source"`; `is no text` in place of the quoted value for a key written as a list, as a map or with no value; exit 1 | One place still names another repository or another namespace than the policy file declares: a copy renamed by hand that left this line behind, or a declared name that moved without its places. Before this step nothing on a pull request read these lines | Write the line the annotation names under the declared name: an identity keeps its path (`<repository>/.github/workflows/<file>@refs/heads/main`), a bug-report address is `<repository>/issues`, the control is a digest of a catalogue repository. If the declared name is what is wrong, correct `source_repository` or `verification.registry`. After a change of an identity or the builder identity, re-run `scripts/render-verification.sh` |
| The same step: `::error::lint-catalogue-name: …` with exit 2, for example `catalogue-policy.yaml declares no source repository as text (verification.provenance.expectations.source_repository), so there is no name to hold a place to and no place is judged (Req 7.18)`, or `image/<name>/image.yaml does not parse as one YAML document, so no place is judged (Req 7.18)` | Nothing could be judged: no policy file, a policy file or a definition that does not parse as one YAML document (the line names the file), or a source repository or a registry namespace that is missing, empty or no text. No verdict is given on the places that could be read | Restore the file or the value the line names. The policy file schema step names a malformed value by its key on the same pull request |
| `scripts/rename-catalogue.sh` ends with 1: `::error file=<path>,line=<n>::rename-catalogue: this line still names the former repository '<repository>' in a spelling the command does not write: write the new one, '<new repository>', on this line by hand (Req 7.20)`, the same for `the former registry namespace`, and last `::error::rename-catalogue: <L> line(s) still name a former name, each named above, and the <N> file(s) the run wrote stay written (Req 7.20)` | A tracked file outside `records-and-fixtures.yaml` holds a former name in a spelling the command does not write: a percent-escape in lower case or escaped twice (`%252F`), a slash behind a backslash as JSON may write it, or capitals. Everything else was written, the policy file included | Write the new name on each named line by hand, in that line's own spelling, and commit with the rest; no second run is needed. `git restore .` takes the whole run back |
| `scripts/rename-catalogue.sh` ends with 2: one line `::error::rename-catalogue: …`, for example `a change that is not committed stands in the tracked file '<path>'; git restore . takes a run back whole only from a tree with no such change, so commit or restore, then run again (Req 7.19)`, or `the new registry namespace '<namespace>' stands on the host <host> and the declared one, '<namespace>', on the host <host>: the command writes paths and never a host, and where a registry is logged in to is set by hand (Req 7.19)` | Nothing was written. The root cannot be renamed safely (it is no git repository, a tracked file has an uncommitted change, the policy file or `records-and-fixtures.yaml` is no tracked file or is malformed), or a name cannot be written (a call without both names, a repository that is no `<owner>/<repository>`, a namespace with a scheme, a closing slash, a tag or a digest, another host, a path of one part, a capital letter or a dot in its path, or one declared text that would have to become two) | Do what the line says: commit or restore the change, restore the file, or give the name in its plain form. Another registry host is three places set by hand with their credentials (register row M34) |
| `scripts/seed-catalogue.sh` ends with 2: the last line `::error::seed-catalogue: … (Req 7.40)`, for example `'<new directory>' is already there, and a seed is written to a new directory only: nothing was written`, `'<root>' differs from its own commit in '<path>', which git status names first: a seed is made of a commit, so commit it, restore it or take it away first; nothing was written`, or `rename-catalogue.sh refused: nothing was written` below the rename's own line | Nothing was written and the root was not touched. The place is taken or lies inside the root; the root holds an edited, staged or deleted file or one git neither tracks nor ignores; the list does not say what a seed does with a record, says to start empty a record the command has no empty form for, or names one file with two treatments; or a name cannot be written (the rename's own line says which) | Do what the line says, then run again: give a directory that is not there, outside the root; commit, restore or take away the named path (or name it in `.gitignore`); give the record its `seed` word in `records-and-fixtures.yaml`; give the name in its plain form, on the source's registry host |
| `validate`, step "hand-written Go advisories (Req 6.69)": `::error file=triage/go-advisories/<id>.json::lint-go-advisories: <key>: <reason> (Req 6.69)`, or `… no reference of type FIX …`, `… the file is named … and its id is …`, `… does not parse as JSON …` | The entry does not have the form govulncheck reads, names no fix, or is named otherwise than its id | Correct the entry as the line says; the form is `triage/go-advisories.schema.yaml`, the example `triage/go-advisories/x_DHC-2026-137181.json` |
| `validate`, job "go module (rescan tool)", step "hand-written Go advisories name functions their modules have (Req 6.69)": `advisory-functions: <id>: <package> has no function <name> (Req 6.69)`, or `… has no package …`, `… could not be fetched …`, `… functions_read_at … lies outside the affected range …` | A name the module's source at `functions_read_at` does not have; govulncheck would read it as absent | Read the name again in the fix and in that version's source, as Go's database writes it (`Func` or `Type.Method`, no asterisk) |
| `validate`, step "every active definition held to its product record (Req 7.16)": `::error file=catalogue-policy.yaml::lint-products: <name>: has no product record under products …`, or `… has a product record under products in catalogue-policy.yaml but is outside the active set …`, or `… names kind '<word>' in its product record, a kind this script does not know …`, exit 1 | A record of `products` and the active set no longer agree, or a record names a word the lint does not know. Examples: a definition added without its record; a definition deactivated and its record left as a record; RFC 0003's sketch word `vendor-tarball` written for grafana | Write the record, `<name>: {kind: <archetype>, origin_proof: <class>}`; on a deactivation make the record a comment where it stands, with the date and the pull request; use the manual's archetype words, compile-from-source and tarball-repackage. A kind the lint does not know is a new kind: its Renovate rule, its refresh script and its daily origin check come first ([ADR 0002](decisions/0002-grafana-upstream-tracking.md)) |
| The same step, `::error file=image/<name>/image.yaml::lint-products: <name>: source '<address>' does not fit kind <kind> …`, or `… is written in a form the <kind> Renovate rule does not read …`, or `… names no source address …`, or `… product record names origin_proof '<class>', which kind <kind> does not admit …`, or `… its # authenticity: comment states '<a>', where its product record names origin_proof '<b>' …`, exit 1 | The definition's file shows something its record's kind does not reach. Examples: a git source on gitlab.com, which the pin lint accepts but no Renovate rule reads; a second vendor's tarball; grafana's address written in quotes, which the grafana rule and `refresh-grafana.sh` do not read; a class changed in the comment and not in the record. Each is how July's silence comes back: grafana's pin sat at 13.0.4 while 13.1.1 shipped, its address matching no rule | Make the source the kind's shape, unquoted for tarball-repackage; or, for a source the catalogue really wants from elsewhere, build the kind first; move the class in the record and the comment together |
| The same step: `::error::lint-products: …` with exit 2, for example `catalogue-policy.yaml does not parse as YAML: …` or `the active set could not be read: …` | Nothing could be judged: no policy file, one that does not parse or is no map, an active set its reader refuses (in that reader's words, behind the lint's own start), a `products` or a record that is no map, an active definition's file that is not there, does not parse, or holds no `contents.builds[].contents.files` | Read the cause; the schema step (Req 7.12) names most of these by their key too |

### Glossary

- **Definition** — the YAML file (`image/<name>/image.yaml`) a hardened image
  is built from, compiled by the `dhi.io/build` BuildKit frontend.
- **Frontend** — BuildKit's pluggable compiler: a container image that
  translates a definition into LLB. Pinned by digest on line 1 of every
  definition.
- **Archetype** — how a definition acquires its payload: *compile-from-source*
  (git ref + commit checksum) or *tarball-repackage* (versioned vendor
  artifact + per-arch SHA-256). Determines the Renovate manager and refresh
  task. Declared per active definition as `kind` in its product record
  (`products` in `catalogue-policy.yaml`) and held by `lint-products.sh`
  (Req 7.16).
- **Variant** — capability tier of one image family: runtime (default),
  `-dev` (build stage), `-compat` (runtime + minimal shell, by documented
  decision).
- **Scan gate** — the PR-side Trivy run in build.yml that fails on any
  HIGH/CRITICAL not excused by VEX or an unexpired exception (Req 6.1).
- **VEX / OpenVEX** — machine-readable statements about whether a
  vulnerability applies to a product. Here: hand-authored source in
  `triage/vex/` (`not_affected`, `fixed`), compiled per digest together with
  `affected` from unexpired exceptions and `under_investigation` from the
  attested scan report, attested to images, exactly one attestation per
  digest, re-attested by the rescan when the decisions change.
- **Product / subcomponent purl** — the two halves of a VEX match: the image
  (`pkg:oci/…`, matched via RepoDigest) and the vulnerable package inside it
  (`pkg:golang/…`, versionless).
- **Accepted-risk exception** — a time-boxed, owner-carrying, per-image +
  per-binary entry recording that a real finding ships anyway (`accept`) or
  waits on upstream (`transfer`). Published as `affected`, never as
  `not_affected`; expires within its tier's ceiling from `decided_at`. Its
  `expired_at` is the first day without coverage; the day before is the last
  covered day.
- **Supported set**: the digests each definition's current `tags:`
  reference. Issues and clocks run over it; a superseded digest keeps its
  daily scans and attestations and holds no issues.
- **Reference set**: every definition directory under `image/`, the seven
  worked examples this repository ships (Req 1.1).
- **Active set**: the list in `catalogue-policy.yaml` naming the definitions
  the catalogue builds, tracks, tests and publishes (Req 1.13); the sole
  source of the build and e2e matrices and the tracking scope. A definition
  outside it is inactive: frozen, never deleted, its published tags still
  scanned daily, and its scan report is signed again when it changes.
- **Catalogue status issue**: the month's issue, "Catalogue status YYYY-MM",
  which the rescan rewrites daily as a summary of the status data: the counts,
  the first undecided findings and the links; a month's first status opens a
  new one and closes the previous one (#151, from before F72, is the legacy
  issue).
- **Status data**: every finding's clocks (first seen, decided, fixed) and
  decision, one file per definition and an index, committed by each rescan to
  the branch `status-data` ([where the status data is](#status-data)).
- **Resolved labels**: `resolved:fixed`, `removed`, `not_affected`,
  `accepted`, `absent`: the evidence grade the rescan closed a cve issue on,
  declared in `catalogue-policy.yaml`.
- **Treatment** — one of the four responses to real risk: avoid, mitigate
  (fix), transfer, accept. `not_affected` is deliberately not a treatment —
  it claims there was never a risk to treat.
- **Reachability**: whether the vulnerable *code* is actually called. No tool
  here measures it: govulncheck's binary mode reads whether each listed
  function is compiled in (presence), finer than a scanner's "the module is
  linked"; whether a present function is called is read for the log entry
  (Req 6.14, the caller clause).
- **RepoDigest** — the registry-minted content digest of a pushed image; the
  identity Trivy builds its product purl from — which is why
  loaded-but-never-pushed images match no VEX.
- **EPSS / KEV** — Exploit Prediction Scoring System (FIRST.org) and CISA's
  Known Exploited Vulnerabilities catalogue — queue-ordering signals on
  rescan issues; never a justification for a status.
- **Provenance (SLSA)**: an in-toto attestation recording who built a
  digest, from which repository, workflow file, ref and commit. Two kinds
  sit on a release here: the statement GitHub's provenance service generates
  and signs, which the recipe verifies and the policy file's expectations
  are held against, and BuildKit's own, unsigned, kept as supplementary
  detail. The level claimed and why: `SECURITY.md`, "SLSA Build level".
- **postUpgradeTask** — a script Renovate runs after bumping a pin so every
  derived field (checksums, vars, tags, ldflags) moves in lockstep and the PR
  is coherent.
- **Fan-in gate** — the static job at the end of a matrix workflow that
  branch protection requires, since dynamic matrix legs can't be.
- **EARS** — Easy Approach to Requirements Syntax: the
  WHEN/WHILE/WHERE/IF-THEN/SHALL pattern every requirement in `.specs/` is
  written in.

---

Written against commit `cdc90e9` (2026-08-19) after a full requirements
review of the working tree and live CI state. Numbers that move (chart
versions, current pins, cron times) were correct at that commit;
`chart/*/chart.yaml`, `image/*/image.yaml`, and the workflow files are always
authoritative.
