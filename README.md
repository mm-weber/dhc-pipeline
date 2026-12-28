# Successor name (to be decided)
<!-- TODO(cut): the successor's name is undecided; replace the title. -->

Build hardened container images of the software you choose, and be able to say which ones you trust, which you do not, and why. You bring the images and set the rules. The workflows here build, sign and rescan them, and record day by day what was known about each current image, what was decided, and the reason.

<!-- TODO(cut): state the epoch here (the date of the first release) and name the archived predecessor. Add its address after running the rename command, which rewrites this file. -->

## The problem

"Can we run this image?" A scanner answers with a list of findings. It does not say whether the vulnerable code runs in your image, who accepted the risk, or until when. A vendor may have decided that for you, with reasons that are theirs.

This repository gives you the pipeline that builds your images and puts a decision and its reason behind every finding your rules cover, or says openly that none has been made yet.

## One real case

On 2026-12-11, in this repository's predecessor, one HIGH finding blocked the Grafana 13.1.11 update: CVE-2026-137181 in the bundled openfga library. The release binary held every function the fix changes, and they run once an operator enables a toggle that is off by default. "Not affected" would have been false for that operator, so the image shipped with the finding marked `affected`, the upstream issue it waits on, and an exception ending 2027-02-08 ([log entry](triage/LOG.md#2026-12-11-cve-2026-137181-openfga-in-grafanas-server-transferred-to-grafana-460)).
<!-- TODO(cut): "predecessor" is false until the cut; the link needs triage/LOG.md in the seed. -->

## You bring the images and the rules

An image is one folder under `image/`, switched on in [`catalogue-policy.yaml`](catalogue-policy.yaml). A new catalogue starts with one small Go service switched on. cert-manager, Grafana and Valkey come along as templates, switched off: copy the closest one, add yours, remove what you do not need. The same file holds your rules:

| You decide | Setting | Starts as |
|---|---|---|
| Which images are built, tracked and published | `active_set` | The small Go service |
| Which severities need a decision (the aperture) | `triage.aperture` | CRITICAL, HIGH, MEDIUM and LOW |
| How long a risk may stay accepted | `triage.ceilings`, `triage.kev_ceiling` | 30 days CRITICAL, 90 days HIGH, 180 days MEDIUM and LOW, 14 days if known to be exploited |
| Whether an undecided finding stops a release | `release.fail_closed` | No: it ships marked `under_investigation` |

A finding outside the aperture gets no issue and no deadline; at the start that is only one nobody has rated yet. Narrow it and the pull request gate, the daily rescan and the record all follow.
<!-- TODO(cut): the owner's decisions of 2026-12-28, not yet true on main. (1) active_set names hardened-app alone; the other six definitions stay as templates. Switching them off needs hand edits: validate.yml names the four example charts, two test suites and the e2e component lists expect the examples. (2) The aperture and the 180 days wait in the unmerged branch wider-aperture; once merged, render the verification block below again. -->

## What you get by running it

- **A recorded answer for every finding in your aperture.** An undecided one fails the pull request. You fix it or commit a decision: an OpenVEX statement (machine-readable: does this vulnerability apply here) or an exception that expires.
- **Images kept current and watched.** Renovate proposes upstream releases as tested pull requests. A daily job rescans every tagged digest, files an issue per new finding and closes it only on signed evidence.
- **An answer for a past day.** Each rescan commits the [status](docs/user-manual.md#status-data) of every current digest to a branch whose rules refuse rewriting. `git show <commit>:definitions/grafana.json` prints what was known about that image on that run: each finding, when it was first seen, decided and fixed, and why.
- **Images others can verify.** Releases are keyless-signed with an SBOM (the package list), the OpenVEX document and build provenance (SLSA Build L2 from the first release). Build L2: GitHub, not the build job, writes and signs the record of which repository, workflow and commit built the image, and the admission policy refuses an image without it. That Kyverno policy, which demands all four, is tested daily. <!-- TODO(cut): false until the seed sets release.provenance to required: today it is report, the policy demands no provenance and SECURITY.md claims Build L1. -->

## Compared with the alternatives

| | Pull a vendor's catalogue | Own Dockerfiles plus a scanner in CI | This repository |
|---|---|---|---|
| Who decides if a finding applies | The vendor, for its build | You, with no record by default | You, with evidence, attached to the image |
| After release | Current tags rebuilt; pinned digests accrue findings | Nothing unless scheduled | Rebuilt daily; every tagged digest rescanned |
| Better at | Many more images, a team, paid fix deadlines, higher SLSA level in some | Far less to run, any base image, no Docker account | Reasons that are yours and on record |

## What it asks, and what it does not do

It needs a public GitHub repository, a Docker account with Docker Hardened Images access (free tier), and someone to decide findings.

- Images are written as Docker Hardened Images definitions; an existing Dockerfile does not work as it is. Software compiled from a repository on github.com works out of the box; the checks refuse any other source until you add a rule for it, as the Grafana example has.
- An image joins in two pull requests: first the image, then its Helm chart with a test on a real cluster ([walkthrough](docs/user-manual.md#add-an-image-definition)). An image no chart deploys says so, with a reason.
- No fix deadline is promised. The history starts with your first rescan, and the registry keeps only the latest OpenVEX document per image.
- [SLSA Build L3](SECURITY.md#slsa-build-level) is not offered; Docker's own hardened images have it.
- Builds are not reproducible and depend on Docker's tooling and packages and on GitHub. Wolfi as a second base to build on is planned; it is not built yet. Docker's redistribution terms have [an open question](SECURITY.md#substrate-redistribution-terms).

## Run your own copy

In a new repository made from this tree, run once:

```sh
scripts/rename-catalogue.sh <owner>/<repository> ghcr.io/<owner>/<namespace>
```

It rewrites the repository and registry names. The rest is manual ([Operator setup](docs/user-manual.md#operator-setup), with known gaps): secrets, a deploy key, branch rules, your own images and decisions in place of the examples. No copy has yet gone from an empty repository to a first release, and nothing checks secrets and settings beforehand.
<!-- TODO(cut): setup gaps confirmed in code: main_sec.json requires CodeQL results that no workflow or setup step provides, and a renamed copy must mint its own unsigned control digest (verification.control). Revisit this paragraph after the cut. -->

## Verify an image

A signature means the release workflow on `main` built, scanned and attested this digest; it does not mean the image has no known vulnerabilities, so read the OpenVEX document the recipe saves. A daily job runs this block unchanged.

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

## Read more

- [User manual](docs/user-manual.md)
- [Security policy](SECURITY.md)
- [Decision log](triage/LOG.md), corrections included
- [The pipeline, drawn](docs/lanes.md)
- [Every setting](catalogue-policy.yaml)

## Licence

[MIT](LICENSE). The images are built with Docker Hardened Images tooling and packages (Apache-2.0, see [NOTICE](NOTICE)). This project is not affiliated with, sponsored by or endorsed by Docker, Inc.
