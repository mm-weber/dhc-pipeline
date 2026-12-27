# dhc-pipeline

> [!WARNING]
> **Work in progress; this repository will be archived soon.** It is the
> proving ground for a hardened-image operating model that restarts as a
> fresh successor repository once the remaining implementation tasks land
> (see `.specs/dhc-catalogue-mvp/tasks.md`, task 12). When that happens this
> repository is archived intact, history and all, and the catalogue it
> publishes under `ghcr.io/mm-weber/dhc` is archived with it: existing
> digests stay pullable, and verifiable where they were signed (the legacy
> stratum SECURITY.md describes is signed at the index only), but no new digests, tags, scans or
> statements will follow here. Do not build anything on this catalogue that
> expects continuity; wait for the successor.

A miniature hardened-image catalogue built with
[Docker Hardened Images](https://docs.docker.com/dhi/) tooling and packages,
made as a skill-building project and then **operated**: image
definitions in native `dhi.io/build` syntax, upstream Helm charts adapted to
hardened non-root images, Renovate tracking upstream releases, Go integration
tests on real Kubernetes, and CVE triage recorded as portable OpenVEX. It grew
out of a one-image supply-chain lab (a hardened Go service plus Kyverno
admission policies — both carried over) into the full maintainer loop, and the
automation has been running unattended since 2026-07: real bump PRs, real scan
findings, real triage decisions, all in this repo's history.

The hardening substrate is Docker Hardened Images': the build frontend, the
builder images, the apk repositories and their signing key. This catalogue
contributes the operating model: the definitions, the triage lanes, the chart
adaptations, the tests, the published promise and its invariants. It is not
affiliated with, sponsored by or endorsed by Docker, Inc.; the names are used
to describe where the substrate comes from.

The catalogue's picture of itself is a small site, rendered by the daily rescan
from its own outputs and published as a workflow artifact:
https://mm-weber.github.io/dhc-pipeline/. An index lists every definition with
its counts, and each definition has a page (tags, digests, platforms, whether
each digest was scanned, attested and admitted by the verification policy that
day, findings by severity, lapsing exceptions, the clocks beneath), the status
data itself beside them.

**How it works, at a glance:** [the lanes](docs/lanes.md), one graph per lane
of the pipeline, each step naming the requirement and the design decision it
rests on.

## Layout

| Path | What |
|---|---|
| `image/` | Definitions: hardened-app, cert-manager ×3, valkey (+`valkey-compat` variant); drill-app, the live-drill fixture of task group 16, retired 2026-11-07 (LOG 2026-11-07; measured 2026-12-01, the registry answers DENIED to an anonymous token request for its repository; the rescan asks daily); grafana, inactive from 2026-10-19 and active again since 2026-11-10 (the owner's call, LOG 2026-11-10), frozen at 13.1.7 until a bump lands |
| `chart/` | Upstream charts pinned + hardened via overrides only; one owned chart |
| `test/` | Ginkgo/kind e2e: readiness, live securityContext, functional probes, upgrades |
| `triage/` | OpenVEX source, accepted-risk exceptions, decision log, upstream investigations |
| `policies/` | Kyverno: the chart gate (digest pins, allowed registry, non-root) and the admission policy the daily proof applies (signature, SBOM and OpenVEX from the declared identities); two of the four are rendered from the policy file |
| `scripts/` | Tested glue: pin lints, VEX compiler, scanner installs |
| `.specs/` | EARS requirements, design, task ledger (the honest one — open gaps included) |
| `docs/` | [User manual](docs/user-manual.md), conventions, ADRs, [RFC 0001 (modularity, proposed)](docs/decisions/rfc-0001-modularity.md), [RFC 0002 (the substrate as a choice, proposed)](docs/decisions/rfc-0002-substrate-choice.md), [RFC 0003 (configuration, proposed)](docs/decisions/rfc-0003-configuration.md), [the archive](docs/archive/README.md) (the operating-loop evidence among it) |

## Verify an image

> [!IMPORTANT]
> **What a signature means here.** A signed, admitted digest is one this
> repository built, scanned and attested, with every known finding rated LOW
> or higher carrying a published status; it is not a digest free of known
> findings.
> The pull request gate blocks an uncovered finding before the merge. The
> release on `main` does not, by its declared default
> (`release.fail_closed: false`, Req 2.12): an advisory landing between a
> pull request's scan and its release ships as `under_investigation` in the
> attested OpenVEX, with an issue and a clock behind it. The admission policy
> checks that the signature and the attestations exist and come from the
> pinned identities, not what the OpenVEX says. Read it before trusting a
> tag; the recipe below prints it.

Every digest a catalogue tag references carries a cosign keyless signature
(GitHub OIDC), an SPDX SBOM and an OpenVEX document, and the daily admission
proof holds it to that (Req 2.24); digests released since 2026-09-01 carry
them on every platform manifest too, with BuildKit provenance. One digest
under a catalogue repository is deliberately unsigned, the must-reject
control the proof tests itself against, and the legacy stratum SECURITY.md
describes is signed at the index only:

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
trivy image --vex openvex.json --show-suppressed --severity CRITICAL,HIGH,MEDIUM,LOW "$REF" # authoritative consumer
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

## Triage, recorded

The PR scan gate (Trivy, the authoritative VEX consumer; Grype as a declared
second consumer, its results in the VEX portability block) fails on any
finding rated LOW or higher not covered by a VEX statement (the release on
`main` does not block; see "What a signature means here" above) (`fixed`, or `not_affected`
with its evidence in the log, such as the govulncheck step's report that the
binary holds none of the functions the advisory lists) or a time-boxed
accepted-risk exception
that decays back to un-triaged on expiry. Every decision is a commit:
[`triage/README.md`](triage/README.md) has the model,
[`triage/LOG.md`](triage/LOG.md) the history — including the retractions.

## Operating loop

Self-hosted Renovate (at most every six hours by Req 3.1, configured every four
hours in `catalogue-policy.yaml`) opens pinned, checksum-recomputed bump PRs;
CI rebuilds, re-scans, and e2e-tests them; a daily rescan of published images
opens issues with severity/EPSS/KEV. See the manual's
[Handling Renovate PRs](docs/user-manual.md#handling-renovate-prs), and
[`docs/archive/operating-loop-2026-07-21.md`](docs/archive/operating-loop-2026-07-21.md)
for a live trace of its first run.

## Security and trust

[`SECURITY.md`](SECURITY.md) states the promise, what a signature attests and
does not, the governance (one maintainer, the bypass kept in force), the
reporting and advisory channels, the revocation record, each definition's
upstream authenticity class, the transparency-log disclosure and the
substrate terms. The trust-boundary table in
[`docs/user-manual.md`](docs/user-manual.md#trust-boundary-who-owns-what-and-where-the-seams-are)
lists every component with its owner class and declared seam alternative.

## License

[MIT](LICENSE) for this repository. The images are built with Docker Hardened
Images tooling and packages, Copyright 2025 Docker Inc., Apache-2.0
([`NOTICE`](NOTICE), [`LICENSES/Apache-2.0.txt`](LICENSES/Apache-2.0.txt)),
and repackage upstream software under upstream licenses (noted per
definition, enumerated per package in the attested SBOMs).
