# Security policy

What the catalogue at `ghcr.io/mm-weber/dhc` promises, what its signatures
mean, how it is governed, where to report a vulnerability, and where its
records live. Every number below is a dated snapshot of a value whose home is
elsewhere; the home wins.

> This repository is a proving ground that will be archived intact once its
> implementation tasks complete; the catalogue restarts as a successor
> repository (README, top). Everything below holds for the digests this
> repository has published and keeps holding after archival.

## The promise

A transparency catalogue. One maintainer can keep it unconditionally because
automation produces the status and the human supplies only decisions:

1. **Every published digest is signed by a pinned identity**: this
   repository's release workflow on `main`, through GitHub's OIDC issuer.
   The identities live in `catalogue-policy.yaml` (`verification`) and are
   rendered, unedited, into the verification policy under `policies/` and the
   consumer recipe in the README ("Verify an image").
2. **Every known finding within the decision aperture against a supported
   digest carries a published, machine-readable status**: an OpenVEX
   statement (`not_affected`, `fixed`, `affected` with an action statement,
   or `under_investigation` with the scan's timestamp) attested to the
   digest, exactly one OpenVEX attestation per digest.
3. **Time to decision and time to fix are measured and published** as
   numbers in the status issue, not promised as service levels.

**What a signature does not say.** A signed, published digest can carry a
known HIGH or CRITICAL as `under_investigation`: the pull request gate blocks
an uncovered finding before the merge, the release on `main` publishes it
with that status by the declared default (`release.fail_closed: false`,
Req 2.12; the switch, Req 2.13), and the daily admission proof checks that
the signature and the attestations exist from the pinned identities, not
what they say (Req 2.24). Read "published" as "accounted for", not "clean";
the attested OpenVEX is the statement to read.

Not promised: remediation windows, an on-call duty, a second reviewer, a
release blocked on an uncovered finding. A fork with staff reaches those by
changing numbers and the committed ruleset, not the machinery.

## Decision aperture and ceilings

Declared in `catalogue-policy.yaml`, section `triage`, the only home of these
values; the scan gate, the exception lint, the issue filer and the status
clocks all read them there. Snapshot 2026-09-07: the aperture is CRITICAL and
HIGH; an accepted-risk exception runs at most 30 days (CRITICAL) or 90 days
(HIGH) from its decision date, and 14 days for anything CISA's KEV catalogue
lists; the rescan warns 14 days before an exception lapses. A finding outside
the aperture gets no issue and no clock.

## Digest states, the epoch, retention

- A **catalogue tag** is a tag derived from a definition
  (`<version>-<base>[-<variant>]`). cosign's `.sig` and `.att` tags are not.
- **Published**: a digest a catalogue tag references that carries a keyless
  signature, an SPDX SBOM attestation, an OpenVEX attestation and BuildKit
  provenance. Where the policy file's provenance mode is `required` it also
  carries a SLSA provenance attestation the verification policy admits
  (Req 2.10); this repository's mode is `report`, see "SLSA Build level".
- **Supported**: a digest referenced by a tag its definition currently lists
  in `tags:`. Only supported digests hold issues, clocks and public counts.
- **Superseded**: a tag-referenced digest outside the supported set. It keeps
  its daily scans, attestations and verification and holds no issues, because
  a frozen digest's content never changes and its findings accrue by design.
- **Frozen**: a digest no catalogue tag references. Pullable by digest, not
  rescanned, not re-attested, its last attestations left as they were.

**Epoch.** This repository has none of its own. Its promise machinery has run
in full since 2026-09-01 (release by digest, scanned before it is signed and
tagged) and 2026-09-02 (every platform manifest of every tag-referenced digest
scanned daily). Digests published before those dates form a legacy stratum:
signed at the index only, their platform manifests unsigned, enumerated and
scanned daily since 2026-09-02 but never re-signed. The epoch the promise
attaches to is the successor repository's first release; this repository will
be archived intact when that release is cut (task 12.1).

**Retention from the epoch: nothing is deleted.** A catalogue tag is never
removed except through a recorded revocation; it moves forward as its
definition releases, and the digest it leaves becomes frozen and stays
pullable. Package versions are not deleted (GitHub refuses it for a public
version past 5,000 downloads in any case). The industry's two poles, a
180-day grace after end of life and a paid five-year extended support, are
both stronger promises than this one and are a fork's numbers to set.

## What a signature attests, and what it does not

A signature attests exactly this: this repository's release workflow
(`build.yml` on `main`; `rescan.yml` on `main` for re-attestations) produced
or re-attested this digest, and, since 2026-09-01, that the pushed digest was
scanned with the same VEX and exception inputs the pull-request gate uses
before it was signed and tagged. The SBOM, scan-report and OpenVEX
attestations are that run's outputs, bound to the digest.

It does not attest that a second human reviewed the change (there is one
maintainer, below), that the image is free of vulnerabilities (the OpenVEX
attestation says which are known and what was decided), that upstream's
release is authentic beyond the declared class below, or that the build is
reproducible (BuildKit provenance is attached, not verified by the policy).

## SLSA Build level

Measured against SLSA v1.2 (released 2025-11-24), the Build track (Req 9.19).

**Claimed for this repository's digests: Build L1**, for the digests released
since 2026-09-01: BuildKit provenance exists for each of them and is
distributed with it, inside the index. The legacy stratum before that date
("Digest states, the epoch, retention") is outside the claim.

**Attested beyond the claim: provenance of Build L2 grade**, on every digest
released while the provenance mode is not `off`, from the release of
2026-11-18, 17:01 UTC, on (build run 44353893731). One release has run under
`off` since: the proof of that position on 2026-11-20 (build run
44763409487), whose digest was released again with provenance the same day. For the index and each platform manifest a release
stores one provenance statement (predicate type
`https://slsa.dev/provenance/v1`) beside the digest's other attestations.
GitHub's provenance service generates it from the release job's signed
identity token, so the builder, the repository, the workflow file, the ref
and the commit come from the platform and from no value the job's own steps
write, and it is signed keyless under the release workflow's identity
(Req 2.27). The release verifies it on every digest before any tag moves, and
the daily rescan reports in the status issue how many supported digests and
platform manifests carry it, and the status data names each that does not (Req 2.29).

**Why the claim stays at L1.** The claim follows the provenance mode: Build
L1 under `off` and `report`, Build L2 under `required` (Req 9.19). Build L1 is
claimed where provenance exists for a digest, is distributed with it and can
be checked with the first step below. Build L2 and above are claimed only
where the verification policy demands what the level requires. This
repository's policy file declares `release.provenance: report`: provenance is attested and
reported, and the policy under `policies/` admits an image without it. Digests
released before that release carry no signed provenance statement, and
provenance cannot be attested after the fact, so demanding it here would
refuse them. **Build L2 is claimed from
the successor repository's first release**, where the mode is `required` and
the rendered policy admits no image without a statement that meets the
expectations (Req 2.28).

**How to verify it.** Two steps of the recipe in the README ("Verify an
image").

Build L1, the claim: the recipe's line before the signed provenance step,
`docker buildx imagetools inspect <ref> --format '{{ json .Provenance }}'`,
prints the BuildKit provenance the digest carries. An output of `null` means
the digest carries none. What to look for, measured on 2026-11-30 on
`ghcr.io/mm-weber/dhc/valkey:9-alpine3.23` by reading the attestation manifest
in the index: one provenance statement per platform manifest, of predicate
type `https://slsa.dev/provenance/v1`; its `buildDefinition.buildType` is
BuildKit's
(`https://github.com/moby/buildkit/blob/master/docs/attestations/slsa-definitions.md`);
its `runDetails.builder.id` is the URL of a GitHub Actions run of this
repository
(`https://github.com/mm-weber/dhc-pipeline/actions/runs/<run id>/attempts/<n>`).
The statement is not signed and no policy verifies it. So this step shows
that provenance exists and where the build ran, which is what Build L1 asks;
it does not hold the builder to anything.

The provenance of Build L2 grade, attested beyond the claim: one step of the
same recipe. cosign checks that the release workflow signed a statement of the
provenance type, then jq holds that statement against the five expectations
`catalogue-policy.yaml` declares under `verification.provenance`: the builder
identity, the build type, the source repository, the workflow path and the
ref. A step without the second half verifies the signer only.

**Under the mode `off`**, for a repository whose plan offers no artifact
attestations, releases attest no SLSA provenance and the claim is Build L1
for as long as that mode stands (Req 2.30).

**Not claimed: Build L3.** That level asks for provenance the job cannot
forge, from an isolated build. On GitHub the route is an isolated reusable
workflow, slsa-github-generator's container workflow being the one design
Decision 15 names (option D); it is not built. BuildKit's own provenance
stays attached to every digest as supplementary detail that no policy
verifies.

## Governance: one maintainer, the bypass kept in force

One maintainer. The ruleset on `main` requires eight status checks (the lint
battery `yamllint, pin lint, policy tests`, `go module (e2e)`,
`go module (rescan tool)`, `one image gate`, `render + policy gate`,
`build gate`, `e2e gate` and `PR body`) and one approving review, and grants the
repository administrator an always-on bypass (measured 2026-09-07, when the
two Go modules were one check and `PR body` did not exist; the Go check split
in two on 2026-12-03, review F30, and `PR body` was added the same day,
review F28; `one image gate` was added with task 33.3). Every merge is therefore a
recorded bypass of the one-review rule. The bypass is kept deliberately: with
one person, a review nobody else can give would be theatre, and a protected
release environment with required reviewers would put a human approval point
on nightly rebuilds, which a catalogue must not have. The required checks are
the gate (manual-controls register row M16 in `docs/CONVENTIONS.md`). A second maintainer flips `require_code_owner_review` in the
committed ruleset, and the bypass becomes an exception instead of the rule.
The intended ruleset is committed as `.github/rulesets/main_sec.json` in
GitHub's export format and compared daily against the live one through
anonymous reads, both directions, so a retired ruleset that returns is caught.
Validate holds the export to the checks and rule types `catalogue-policy.yaml`
declares under `governance:` and to being active on the default branch
(`scripts/lint-governance-policy.sh`, Req 9.8), so a gate dropped from the export and the live ruleset alike turns validate
red; bypass actors and the values inside the rules, other than the strict
up-to-date setting and `dismiss_stale_reviews_on_push`, are not checked there.
An approval ends with the diff it was given for: a push that changes the diff
dismisses it (Req 3.19). Renovate acts as a GitHub App of its own, on no
bypass list, with a token that lives one hour, and its run ends before it
changes anything when a ruleset lets that App past (Req 3.16, 3.17). Two kinds of
its pull requests are approved without a person: a digest of the catalogue's own
image under `chart/`, and a patch of a definition compiled from source.
`renovate-approve.yml` runs `main`'s scripts on the change as data, and the review
comes from a second App that can neither push nor merge (Req 3.18, 3.19). A
patch is merged by the maintainer until two were approved that way (Req 3.5).
That wait and the three days a release ages hold against what Renovate does by
itself, not against someone who holds its one-hour token: that token can set the
age status and merge what is approved.
What the approval does not show: that a signed commit was meant as a release. For
valkey, GitHub itself signs the commits, which proves write access to that
repository and not who released. `CODEOWNERS` names the maintainer per lane.

## Reporting a vulnerability

Report vulnerabilities in the catalogue's machinery, its definitions or its
published images through GitHub private vulnerability reporting on this
repository (Security tab, "Report a vulnerability"). Do not open a public
issue for an undisclosed vulnerability. The daily rescan asserts that the
channel stays enabled and fails by name when it is not; if the Security tab shows no
"Report a vulnerability" button, the channel is off and this policy is not
being kept.

Vulnerabilities in the upstream software the images ship are not this
catalogue's to fix; they enter through the scanners and receive a recorded
status. A published status you believe is wrong is a report for this channel
too.

## Advisories

Catalogue-level advisories (a revoked digest, a wrong published status, a
compromised input) are published as GitHub repository security advisories on
this repository. One has been published, in a drill:
[GHSA-mxcv-w9jx-vj6j](https://github.com/mm-weber/dhc-pipeline/security/advisories/GHSA-mxcv-w9jx-vj6j),
on 2026-11-07, for the drill revocation under "Revocation" below.

## Revocation

The record is [`triage/revocations.yaml`](triage/revocations.yaml): one entry
per revoked digest with the digest, the reason, the replacement digest or a
recorded absence of one (and then the move taken, version deletion or a
tombstone), the advisory link and the date, schema-checked in CI. The runbook
is the user manual's section
[Revoke a digest](docs/user-manual.md#revoke-a-digest); it names the
moves GHCR actually has. The daily rescan fails by name while any catalogue
tag still references a recorded digest, and the status data lists every
entry, the status issue the newest. One digest has been revoked, in a drill: drill-app's
`sha256:cf147012fad2...`, withdrawn on 2026-11-05 with no replacement and its
version deleted, nothing compromised (drill 16.12, the only entry in
[`triage/revocations.yaml`](triage/revocations.yaml)).

## Upstream authenticity, per definition

Each definition declares beside its source how its upstream's authenticity is
established. The refresh verifies the declared signal before it writes any
field of a bump, the pull-request gate re-verifies repackage checksums, and
the daily rescan re-verifies every definition and files a `supply-chain`
issue on a mismatch.

| Definition | Class | What it means |
|---|---|---|
| cert-manager-controller, cert-manager-webhook, cert-manager-cainjector | `signed-tag` | an annotated tag GitHub reports as verified |
| valkey, valkey-compat | `signed-commit` | a lightweight tag on a commit GitHub reports as verified |
| hardened-app | `signed-commit` | the same, since v0.1.1 (2026-09-06) |
| grafana | `cross-origin-checksum` | grafana.com's versions API and the dl.grafana.com sidecars state the same per-architecture checksum; grafana publishes no signature for its tarballs, so this is agreement of independent origins, not a signature |

The trust-boundary table in [`docs/user-manual.md`](docs/user-manual.md#trust-boundary-who-owns-what-and-where-the-seams-are)
lists every other component with its owner class and its declared seam
alternative.

## Transparency-log disclosure

Signing is keyless: every signature and attestation is recorded in the public
Sigstore transparency log (Rekor) and stays there whether or not it is later
replaced (measured 2026-09-04: the entries of replaced OpenVEX attestations
still answered from the log). Each entry discloses the signed digest, the
signing identity (this repository, the workflow file and its ref) and the
time. Which digests exist, when they were built and when their statements
changed is therefore public information, independent of registry visibility.
The attestation bodies (SBOMs, scan reports, OpenVEX) are served by the
registry, public since 2026-08-13.

## Substrate redistribution terms

Every runtime image is built with Docker Hardened Images tooling and packages
and contains DHI-origin content, licensed under the Apache License 2.0
(Copyright 2025 Docker Inc.). The catalogue meets that licence's conditions:
[`NOTICE`](NOTICE) names the copyright and licence,
[`LICENSES/Apache-2.0.txt`](LICENSES/Apache-2.0.txt) is the licence text, and
third-party packages carry their own upstream licences, enumerated in the
SBOMs attested to each platform manifest. The evidence is
[`data/dhi-terms-2026-08-21.md`](data/dhi-terms-2026-08-21.md), a
documentation and licensing analysis dated 2026-08-21, re-verified on
2026-12-04 in [`data/dhi-terms-2026-12-04.md`](data/dhi-terms-2026-12-04.md);
neither is legal advice. The residual ambiguity: the Docker Subscription
Service Agreement's section 2.1 and, since 2026-08-26, section 5 of the
Docker Terms of Use allow Docker Images to be redistributed only "bundled
with or incorporated into" one's own software products, "not on a standalone
basis", while the Apache-2.0 grant allows standalone redistribution and the
Terms of Use say they "do not limit or expand any rights granted under those
open source licenses". No Docker document says in words which governs DHI
content; the memos take the position that Apache-2.0 and the packages'
upstream licences govern this catalogue, which ships dhi.io packages in its
own builds and republishes no Docker image, and flag the point as
unresolved. Its sources are re-verified by the date in register row M6 of
`docs/CONVENTIONS.md`, which `scripts/lint-register-dates.sh` holds. "Docker" and
"Docker Hardened Images" are Docker, Inc.'s names, used here descriptively; this catalogue is not affiliated with,
sponsored by or endorsed by Docker, Inc.

## Status

Every rescan commits the status data, each finding's clocks and decision in one
file per definition and an index, to the branch `status-data`, whose history is
the record of each day:
https://github.com/mm-weber/dhc-pipeline/blob/status-data/index.json. The
month's catalogue status issue, rewritten in place by every rescan, sums it up:
the current counts and the undecided findings furthest past their ceiling
(https://github.com/mm-weber/dhc-pipeline/issues?q=label%3Astatus). The same
data, drawn as an index and a page per definition with the clocks, is the
catalogue page the rescan deploys to GitHub Pages as a workflow artifact:
https://mm-weber.github.io/dhc-pipeline/ (`index.json` beside it names the
files the pages were rendered from). The pages load nothing from anywhere and
run no code; a deployment that fails, or a page that serves any day's data
but the run's, fails the rescan by name.
