# Requirements Document

## Introduction

dhc-pipeline is a miniature hardened-image catalogue built with Docker Hardened Images tooling
and packages; it mirrors the day-to-day
responsibilities of a Docker Hardened Images engineering role: authoring declarative image
definitions, adapting upstream Helm charts to hardened non-root images, tracking upstream
releases automatically, validating behavior with Go-based integration tests on real Kubernetes,
and recording CVE triage decisions as portable VEX artifacts. It was built in an initial
three-workday MVP as a skill-building project using real industry tooling (BuildKit, Renovate,
Ginkgo/kind, Trivy, OpenVEX), then left operating so maintainer history accumulates unattended —
the operating period (2026-07-21 → 2026-08-13) is what grew Req 6.7–6.34 and the tasks-8 series.
Repository and registry images remained private until the public release on 2026-08-13 (MIT).

A production-readiness review on 2026-08-21
(`docs/archive/reviews/2026-08-21-production-readiness-critique.md`) dispositioned thirteen findings under
one promise, a transparency catalogue: every published digest is signed by a pinned identity,
every known HIGH or CRITICAL finding against a published digest carries a published
machine-readable status, and time-to-decision and time-to-fix are measured and published rather
than promised. Its amendments land in dependency clusters A to D.
Cluster A (findings F3, F9, F6: the release path and the published set) added Req 1.9, Req 2.7 to 2.26, Req 6.35 to 6.37 and Req 7.7 to 7.10, and amended Req 2.1 and 2.2.
Cluster B (findings F5, F4 and the issue-closing half of F13: statuses and clocks) added Req 6.38 to 6.60 and amended Req 2.6, 2.8, 6.1, 6.3, 6.7, 6.8, 6.10, 6.11 and 6.35; its spikes are ADR 0003 and ADR 0004.
Cluster C (findings F2, F10, F8, F13 ii and iii, F12 d: upstream trust) added Req 1.10 to 1.12, Req 3.7 to 3.12 and Req 4.8 to 4.9, and amended Req 1.3, 3.5 and 4.5; its spike record is the 2026-08-25 amendment to ADR 0002.
Cluster D (findings F1, F11, F12 obligations, F7, F13 register: catalogue posture) added Req 9; the greenfield successor (F9 re-decision, 2026-08-25) is design Decision 9 and task group 12.
A final cleanup (2026-08-25, encoding the 5.1 framing addendum) added Req 1.13 to 1.19 and Req 5.8, and amended Req 1.1, 2.1, 2.2, 2.7, 2.14, 2.21, 2.23, 3.2, 3.10, 3.11, 4.1, 5.5 and 7.7: parameterized instance values, a declared active set, and a documented builder contract, preparing the forkable base and its greenfield successor.
A primitives pass (2026-08-26, encoding the cross-review numbered 5.x) removed or merged nineteen criteria; a same-day multi-angle code review of that pass restored two of them, 2.4 in revised form and 6.45 unchanged, and repaired four merged texts, leaving 147 criteria.
A review-disposition pass (2026-09-09, D5 of `docs/archive/reviews/2026-09-09-requirements-vs-implementation-review.md`) amended 5.2, 5.5, 5.8, 6.1, 6.15, 6.27 and 6.37 to the mechanisms as built, where the code had settled a shape the sentence still lacked; no criterion was added or retired. Its D8 (the same day) added 6.61 and 6.62, the catalogue page: a picture rendered from the data the rescan already publishes, declined twice before the data existed and decided once it did; a follow-up the same day amended 6.47 so the published status carries each finding's decision as attested, not only its clock.
A correction (2026-09-17, task 11.6, after the 2026-09-16 rescan read a rate-limited GitHub API as six supply-chain mismatches) added 3.13: an origin the daily re-verification cannot read is recorded as not measured, fails the run by name and files no issue; the mismatch verdict is reserved for an origin that answered; the same day the read gained three retries, resting 10, 30 and 90 seconds, a primary rate limit excepted. A second correction (2026-09-20, task 11.7) added 3.14 and 3.15: GitHub's vulnerability alerts on this repository's own dependencies become a Renovate input, a fix pull request for every reported alert whatever its scope, none for a dismissed one.
A live-drills amendment (2026-10-01, after the 2026-09-27 audit found eleven mechanisms that had only ever run in unit tests or rehearsals) added 7.11: every mechanism these criteria name is exercised live at least once, natural or induced, with its evidence recorded, before that successor cut; design Decision 13 and task group 16.
A proof-kinds amendment (2026-10-15, task group 17, after the onboarding research in `data/image-onboarding-practices-2026-10-15.md` found that criteria 1.15, 1.16, 5.2 and 5.8 form a cycle no new chart-backed definition can pass: a chart must pin a published digest, and a digest is published only after the merge that 5.8 blocks) amended 5.8 and 7.7 and added 5.9 and 5.10: the functional proof is declared per definition in the catalogue policy file, the chart probe stays the default, a proof of kind none is admitted with a reason, reported by name on every validation run and refused when stale (a name outside the active set, a definition a chart deploys); design Decision 14. The review-by date and lapse criterion of the first draft were dropped on 2026-10-16, before merge, the owner's call: the chart pull request follows the first publish within the workflow, and a second clock would have guarded a window closed in minutes.
A drill-input amendment (2026-10-23, task 16.8, conductor track kev-drill-input_20261023) amended 7.7 and 7.10: a dispatch input a workflow accepts is declared in the catalogue policy file with its allowed values, a drill's substitute values beside it, and the lint that binds the workflow literals to the declarations holds the inputs too, so a drill substitutes a declared value for one run and never takes a different code path (design Decision 13).
A provenance amendment (2026-10-28, task group 18, conductor track slsa-build-l2_20261028, measured against SLSA v1.2) amended 2.9, 2.10, 2.23, 2.25 and 7.7 and added 2.27 to 2.29 and 9.19: provenance generated from the build platform's signed claims, verifiable, demanded from the successor's first release (design Decision 15). Two amendments followed before any of it was built: on 2026-11-11 one provenance mode, `off`, `report` or `required`, reworded those criteria and added 2.30; on 2026-11-13 criterion 2.27's storage clause was amended, after the finding that a Sigstore bundle beside a digest hides that digest's signature and attestations from cosign 2.6: the provenance is stored in the attestation layout the other attestations use, and no bundle is stored beside the digest (`data/cosign-bundle-coexistence-2026-11-11.md`).
A correction (2026-11-08, found by drills 16.12 and 16.16: a retired image's issue graded resolved:fixed on other images' SBOMs) amended Req 6.56: the fixed and removed grades read the SBOMs of the images the issue names, not every supported digest's.

A documentation amendment (2026-11-20, task group 19, conductor track docs-consolidation_20261120, the owner's four calls of that day) added 9.20 and 9.21: a relative link that resolves to nothing fails validation, and every lane of the pipeline is drawn once with the decision behind each step (design Decision 16).

A claim amendment (2026-11-30, task group 20, conductor track requirements-check_20261122, finding F37, the owner's decision of 2026-11-29) reworded 9.19 per level: Build L1 is claimed where provenance exists for a digest, is distributed with it and a consumer can check it with a stated recipe; Build L2 and above are claimed only where the verification policy demands them, the provenance mode `required`. The sentence it replaces allowed no level above the one the policy demands, and under `report` the policy demands no provenance, so the Build L1 claim in `SECURITY.md` did not meet it; the mode stays variable and Build L2 stays the goal, not a requirement (design Decision 15).

An expiry-day amendment (2026-12-01, the owner's decision of that day, after the time rule's spike found the scripts and Trivy reading the expiry day differently) defined the expiry date of an accepted-risk exception in the terms below and reworded 6.9 and 6.41 from "has passed its expiry date" to "has reached its expiry date": the expiry date is the first UTC day without coverage, Trivy's reading, held product wide by the lint, the tier check, the compiler and the scan. A compat decision's review-by date (4.8) is not part of it: it is a deadline that still passes on its own day.

A removed-pairs amendment (2026-12-01, task group 20, conductor track requirements-check_20261122, finding F8, the owner's decision of 2026-11-24, extended on 2026-12-01) added 2.31 and 2.32: the daily checks build their repositories from the definitions, so a repository whose last definition left the tree was neither scanned nor reported while its tags could still be pulled. A published pair now leaves the tree only with an entry in the catalogue policy file's removed list, and the repositories of that list are asked for their tags daily. The unit is the pair rather than the directory, because a changed image line takes a repository out of the checks with its directory still in place. No existing criterion was reworded.

Criterion numbers are stable identifiers: a removed number is retired, never reused, and the gaps it leaves are deliberate. Retired: 1.5, 1.8, 2.6, 2.18, 2.19, 3.6, 6.2, 6.6, 6.18, 6.21, 6.23, 6.24, 6.31, 6.36, 6.48, and group 8 whole. Rendered ordered-list numbering on a forge may drift after a gap; the source numbers govern. The successor's seed renumbers contiguously once, with a recorded mapping (task 12.1).

## Requirements

### Requirement 1: Image Definition Catalogue

**Objective:** As a catalogue maintainer, I want declarative definition files for a modular set of archetypal images, so that builds are reproducible, reviewable, and mechanically extensible.

#### Acceptance Criteria

1. THE Catalogue SHALL carry its image definitions as self-contained directory subtrees under image/, its reference set comprising hardened-app, cert-manager (controller, webhook, and cainjector images), grafana, and valkey (runtime and compat images).
2. THE Catalogue SHALL pin every base image reference by sha256 digest.
3. THE Catalogue SHALL pin every upstream source reference by an exact version reference plus content checksum: a git ref plus commit checksum for a compile-from-source archetype, and a versioned artifact URL plus per-architecture content checksum for a repackage archetype.
4. THE Catalogue SHALL define a non-root runtime account with UID 65532 for every runtime image.
6. IF a definition references a floating tag THEN THE CI Pipeline SHALL fail validation with a message naming that reference.
7. THE Catalogue SHALL author every definition in native syntax of its archetype's installed build backend, that backend and its declared alternative being those criterion 9.15's trust-boundary table names.
9. THE Catalogue SHALL record in CONVENTIONS.md that versions of packages installed from package repositories are not pinned in definitions and that each platform manifest's resolved package set is recorded in the SPDX and CycloneDX SBOMs attested to that manifest.
10. THE Catalogue SHALL declare in each definition an upstream authenticity class naming its verification signal: signed-tag, signed-commit, cross-origin-checksum, or none.
11. IF a definition declares authenticity class none or declares no class THEN THE CI Pipeline SHALL fail validation naming that definition.
12. IF a definition names a dhi.io package repository whose path is not of shape dhi.io/apk/(distro)/(release)/main or dhi.io/deb/(distro)/main THEN THE CI Pipeline SHALL fail validation naming that repository.
13. THE Repository SHALL declare in its catalogue policy file an active set naming each definition it builds, tracks, tests and publishes, a definition so named being an active definition.
14. THE CI Pipeline SHALL read that active set as its sole source of candidate definitions for its build and test matrices and its upstream tracking scope, and SHALL admit no definition outside that active set into any of them.
15. WHILE a definition sits outside that active set THE CI Pipeline SHALL push no new digest for it and SHALL apply no new tag for it.
16. IF a pull request bumps a definition outside that active set or a chart adaptation deploying no active definition THEN THE CI Pipeline SHALL fail validation naming that definition or that chart adaptation.
17. THE Repository SHALL document per build archetype a builder contract naming its input, one definition directory, and its outputs, an image pushed by digest and per-platform SBOM material carrying package pull checksums.
18. IF that active set splits a definition group whose source pins are enforced byte-equal or whose bumps are grouped under criterion 3.3 THEN THE CI Pipeline SHALL fail validation naming that group.
19. IF that active set names a definition with no definition directory under image/ THEN THE CI Pipeline SHALL fail validation naming that entry.

### Requirement 2: Image Build and Release

**Objective:** As a catalogue maintainer, I want merged definitions built and released automatically with supply-chain attestations, so that every published image is verifiable.

**Terms used below.** A *catalogue tag* is a tag derived from a definition under criterion 2.3; the `sha256-<digest>.sig` and `sha256-<digest>.att` tags that cosign stores beside an image are not catalogue tags. A *full release tag* is the catalogue tag carrying the complete upstream version (the third of a definition's three tags, for example `13.1.3-alpine3.23`). A *platform manifest* is a manifest that an image index lists with a platform other than `unknown/unknown` and without a `vnd.docker.reference.type` annotation; BuildKit's attestation manifests are therefore not platform manifests. The *decision aperture* is the set of severities that the catalogue policy file's triage section names as requiring a recorded decision (HIGH and CRITICAL in this catalogue; a fork widens it by editing the list). An *uncovered finding* is a finding within that decision aperture covered neither by a VEX statement recording status not_affected or fixed nor by an unexpired accepted-risk exception. The *expiry date* of an accepted-risk exception is the first UTC day on which it covers nothing: Trivy stops suppressing the entry at midnight UTC at the start of that day, so the day before it is the last covered day; an exception is *unexpired* while today's UTC day is before its expiry date, and has *expired* from that day on. A *supported digest* is a digest referenced by a tag its definition currently lists in `tags:`; a tag-referenced digest outside that set is *superseded*: it keeps daily scans, attestations and verification, and sits outside the scope of issues, clocks and public counts, because a frozen digest's content never changes and its findings accrue by design (the industry-wide pattern recorded in `data/cve-finding-lifecycle-vs-immutable-tags-2026-08-24.md`).

#### Acceptance Criteria

1. WHEN a definition change merges to main THE CI Pipeline SHALL build each affected active definition's images for every platform its definition declares.
2. WHEN an image build succeeds THE CI Pipeline SHALL push its image to its declared registry namespace with BuildKit provenance attached and SHALL sign and attest it under criterion 2.9.
3. THE CI Pipeline SHALL derive image tags from upstream semantic versions following DHI naming convention (semver, base OS, and variant segments).
4. WHILE its declared public-release state is disabled THE Repository SHALL keep source and registry images private.
5. IF an image build fails THEN THE CI Pipeline SHALL publish no artifacts from that run and SHALL report each failing step in that run's checks.
7. WHEN THE CI Pipeline builds an image on main for release, from a merged definition change, a declared schedule or a manual dispatch, THE CI Pipeline SHALL push that image to its declared registry namespace by digest only and SHALL apply no tag to it before that digest's release-time scan completes.
8. WHEN an image has been pushed by digest THE CI Pipeline SHALL scan that pushed digest for findings within that decision aperture, once per platform manifest it contains, applying every compiled VEX document and every unexpired accepted-risk exception that THE Scan Gate applies to pull requests.
9. WHEN a pushed digest's release-time scan completes with a report for every platform manifest and criterion 2.13 does not withhold that digest THE CI Pipeline SHALL sign that digest and every platform manifest it contains with a cosign keyless signature, attest an SPDX SBOM, a CycloneDX SBOM and that manifest's release-time scan report to each platform manifest, attest one compiled OpenVEX document carrying every applicable statement or none to that digest and to each platform manifest, attest, unless its catalogue policy file's provenance mode is off, a SLSA provenance attestation generated under criterion 2.27 to that digest and to each platform manifest, and SHALL apply its definition-derived tags only after those signatures and attestations exist.
10. WHILE a digest is referenced by a catalogue tag and carries a cosign keyless signature, an SPDX SBOM attestation, an OpenVEX attestation and BuildKit provenance, and, where its catalogue policy file's provenance mode is required, a SLSA provenance attestation that criterion 2.28 admits, THE Catalogue SHALL treat that digest as published.
11. IF no catalogue tag references a digest THEN THE Catalogue SHALL treat that digest as frozen: not published, not rescanned, and not re-attested.
12. IF a declared fail-closed release setting is disabled AND a release-time scan reports an uncovered finding THEN THE VEX Compiler SHALL add to that digest's compiled document an OpenVEX statement recording status under_investigation for that finding, carrying that scan report's timestamp and derived from that report as criterion 2.9 attests it.
13. WHERE a declared fail-closed release setting is enabled THE CI Pipeline SHALL sign nothing, attest nothing and apply no tag for a digest whose release-time scan reports an uncovered finding, and SHALL report that finding in that run.
14. THE CI Pipeline SHALL rebuild every definition in its declared active set on a declared schedule at least once per day.
15. WHERE a declared publish policy is set to on-change THE CI Pipeline SHALL discard a scheduled rebuild whose canonicalised package set, taken as a sorted set of package type, name, version and package checksum per platform manifest, equals that recorded in the CycloneDX SBOMs attested to a published digest carrying its full release tag, pushing nothing, signing nothing and attesting nothing from it.
16. WHEN a scheduled rebuild produces an image whose resolved package set differs from that of a published digest carrying its full release tag, or for which no published digest carries that tag, THE CI Pipeline SHALL publish that image through criteria 2.7 to 2.9 and SHALL report in its job summary its package-set difference against any published digest carrying that tag.
17. WHERE a declared publish policy is set to always THE CI Pipeline SHALL publish every scheduled rebuild through criteria 2.7 to 2.9 regardless of package-set equality.
20. THE Catalogue SHALL count toward criterion 2.10 only a signature and only attestations whose certificate identities criterion 2.23 admits for that signature or for that attestation type.
21. WHILE public release is enabled THE Scan Pipeline SHALL verify at least once per day that every catalogue repository under its declared registry namespace returns a pull token to an unauthenticated request and serves every catalogue tag's manifest to an unauthenticated request, and SHALL report every repository or tag that does not as a failure of that run.
22. THE Scan Pipeline SHALL enumerate at least once per day every catalogue tag in every catalogue repository together with each digest it references, SHALL scan for findings within that decision aperture every platform manifest of each tag-referenced digest (or, for a single image manifest, that digest itself), and SHALL apply criteria 2.21 and 2.24 to that enumeration.
23. THE Repository SHALL publish under policies/ a verification policy that admits an image from its declared registry namespace solely on a cosign keyless signature whose certificate issuer is https://token.actions.githubusercontent.com and whose certificate identity is exactly this repository's build workflow at refs/heads/main, together with an SPDX SBOM attestation from that same identity and an OpenVEX attestation from either that identity or this repository's rescan workflow at refs/heads/main, and, where its catalogue policy file's provenance mode is required, the SLSA provenance attestation criterion 2.28 describes.
24. WHEN a scheduled rescan runs THE Scan Pipeline SHALL apply that verification policy to every digest a catalogue tag references and to one unsigned control digest held under a catalogue repository, and SHALL report any tag-referenced digest that policy rejects or a control digest that policy admits as a failure of that run.
25. THE Repository SHALL state in its consumer verification instructions which certificate issuer and which exact certificate identities its verification policy admits for the signature and for each attestation type, each identity anchored to its workflow file and ref, SHALL, unless its catalogue policy file's provenance mode is off, state which digests carry a SLSA provenance attestation and give one step verifying it against that issuer, the build workflow's identity and the expectations criterion 2.28 names, SHALL, where that mode is off, state that its releases attest none, and SHALL state that BuildKit provenance is attached at build time as supplementary detail that no policy verifies.
26. IF a pushed digest's release-time scan produces no report for one or more of its platform manifests, or leaves one or more of its platform manifests unscanned, THEN THE CI Pipeline SHALL sign nothing, attest nothing and apply no tag for that digest, and SHALL report that failing scan in that run.
27. WHEN criterion 2.9 attests a SLSA provenance attestation to a pushed digest THE CI Pipeline SHALL generate that attestation, predicate type https://slsa.dev/provenance/v1, from the build platform's signed workload identity token, taking the builder identity, build type, source repository, workflow path, ref and commit from that token's claims and from no value the job's own steps write, SHALL sign it keyless under this repository's build workflow identity at refs/heads/main, SHALL store it, its signed envelope unchanged, in its declared registry namespace beside that digest in the attestation layout that holds criterion 2.9's other attestations, and SHALL store no Sigstore bundle beside that digest.
28. WHERE its catalogue policy file's provenance mode is required THE verification policy SHALL admit an image only with a SLSA provenance attestation signed under this repository's build workflow identity at refs/heads/main whose builder identity, build type, source repository, workflow path and ref equal the expectations that file declares.
29. WHILE its catalogue policy file's provenance mode is report THE Scan Pipeline SHALL report at least once per day, for every supported digest, whether it carries a SLSA provenance attestation that criterion 2.28 would admit, and SHALL not fail that run on an absent one.
30. WHERE its catalogue policy file's provenance mode is off THE CI Pipeline SHALL attest no SLSA provenance attestation to a pushed digest and SHALL release that digest under criterion 2.9 with every other signature and attestation unchanged, and THE Scan Pipeline SHALL state in its daily report that provenance is off and SHALL verify none.
31. IF a pull request takes a published pair (a definition directory together with that registry repository its definition names) out of its merge base's tree without an entry for that pair in its catalogue policy file's removed list, drops an entry of that list whose pair it does not publish again, or leaves an entry there for a pair it publishes THEN THE CI Pipeline SHALL fail validation naming that pair.
32. THE Scan Pipeline SHALL request without credentials, at least once per day, every tag list page of each repository that its catalogue policy file's removed list names and no current definition publishes to, and SHALL report each such repository that serves a tag not starting with sha256-, or whose tag list it cannot read, as a failure of that run; a repository that refuses its pull token or its first page serves no tag.

### Requirement 3: Upstream Version Tracking

**Objective:** As a catalogue maintainer, I want automated upstream release tracking, so that version bumps arrive as reviewable pull requests without manual watching.

#### Acceptance Criteria

1. THE Renovate Automation SHALL run self-hosted via GitHub Actions at least once every six hours.
2. WHEN an upstream release matches an active definition's version policy THE Renovate Automation SHALL open a pull request updating pinned ref, checksum, and derived tags.
3. WHEN multiple images share one upstream monorepo THE Renovate Automation SHALL group their bumps into a single pull request.
4. WHEN an upstream release increments a major version THE Renovate Automation SHALL stage it behind Dependency Dashboard approval instead of opening an automatic pull request.
5. WHERE a pull request contains solely digest or patch updates of a compile-from-source upstream THE Renovate Automation SHALL enable automerge gated on green required checks.
7. THE Renovate Automation SHALL withhold each pull request bumping a pinned third-party release version until that release has aged a declared minimum release age, at least three days in this catalogue, exempting only its docker datasource of catalogue-published digests and hand-reviewed build-layer pins.
8. WHEN a refresh task recomputes a checksum or resolves a commit for a definition's bump THE Refresh Tooling SHALL verify that definition's declared authenticity signal and SHALL write no field of a bump whose signal fails verification, reporting each such refusal naming its signal.
9. WHEN a pull request changes a repackage definition's per-architecture checksum THE CI Pipeline SHALL verify pinned value, bytes served by its download origin and its upstream's published version statement agree per architecture, failing on any disagreement naming each value.
10. THE Scan Pipeline SHALL re-verify at least once per day each active definition's declared authenticity signal against its upstream origin, and SHALL report each mismatch as a failure of that run and file an issue naming it as a supply-chain signal.
11. THE Renovate Automation SHALL track each upstream chart version pinned under chart/ for an active definition against its chart repository and SHALL open a pull request, never automerged, for each new chart release matching its version policy.
12. WHERE a pull request contains solely digest updates of catalogue image pins under chart/ THE Renovate Automation SHALL enable automerge gated on green required checks.
13. IF a daily re-verification cannot read, after its retries, an origin its check needs (an upstream tag listing, GitHub's verification statement, a publisher's version statement, or a download origin's checksum sidecar) THEN THE Scan Pipeline SHALL record that definition's signal as not measured naming that origin and its HTTP status or transport error, SHALL fail that run naming it, and SHALL file no supply-chain issue for it.
14. WHEN GitHub reports a vulnerability alert on a dependency of this repository's own tooling THE Renovate Automation SHALL open a fix pull request to its lowest fixed version whatever that dependency's update scope.
15. IF a maintainer has dismissed a vulnerability alert with a reason THEN THE Renovate Automation SHALL open no fix pull request for it.

### Requirement 4: Helm Chart Adaptation

**Objective:** As a catalogue maintainer, I want upstream charts adapted to hardened images through overrides, so that upstream stays unmodified and every deviation is explicit and reviewable.

#### Acceptance Criteria

1. WHERE a chart adaptation deploying an active definition's images pins an upstream chart THE Chart Adaptation SHALL consume that chart at its pinned version without modifying upstream templates.
2. THE Chart Adaptation SHALL override image references to digest-pinned Catalogue images.
3. THE Chart Adaptation SHALL enforce restricted Pod Security Standard settings: runAsNonRoot true, UID and GID 65532, readOnlyRootFilesystem true, allowPrivilegeEscalation false, all capabilities dropped, and seccompProfile RuntimeDefault.
4. WHERE a workload requires writable filesystem paths THE Chart Adaptation SHALL mount emptyDir volumes at those paths.
5. IF an upstream chart assumes shell utilities absent from a runtime image THEN THE Chart Adaptation SHALL record a compat-variant decision as structured metadata carrying reason, upstream issue reference and review-by date, and SHALL document that decision in its chart's README.
6. WHEN a chart renders in CI THE Policy Gate SHALL evaluate rendered manifests against Kyverno policies requiring digest pinning, allowed registries, and non-root execution.
7. THE Chart Adaptation SHALL document every deviation from upstream defaults with its rationale in a per-chart README.
8. IF a compat decision's review-by date has passed THEN THE CI Pipeline SHALL fail validation until that decision carries a fresh review-by date from a dated re-decision.
9. THE Scan Pipeline SHALL report each lapsed compat review-by date in its daily run.

### Requirement 5: Go Integration Tests on Real Kubernetes

**Objective:** As a catalogue maintainer, I want Go-based integration tests against a real cluster, so that hardening claims are verified on live workloads rather than rendered YAML alone.

#### Acceptance Criteria

1. THE Test Suite SHALL use Ginkgo v2 with Gomega and sigs.k8s.io/e2e-framework against ephemeral kind clusters.
2. WHEN a pull request affects an image or chart THE Test Suite SHALL install each affected chart adaptation deploying an active definition's published images on a kind cluster in CI.
3. WHEN a chart install completes THE Test Suite SHALL assert workload pods reach Ready within five minutes.
4. WHEN pods are Ready THE Test Suite SHALL assert live pod securityContext matches restricted profile settings, including UID 65532 and read-only root filesystem.
5. WHEN pods are Ready THE Test Suite SHALL execute once the functional probe its installed chart adaptation declares, that probe standing for every active definition that chart deploys.
6. WHEN a pull request bumps a component version THE Test Suite SHALL verify an upgrade from currently pinned version to proposed version.
7. IF any assertion fails THEN THE Test Suite SHALL fail its CI check and preserve cluster diagnostic logs as workflow artifacts.

8. IF an active definition is deployed by no chart adaptation declaring a functional probe and the catalogue policy file declares no proof of kind none for it THEN THE CI Pipeline SHALL fail validation naming that definition.
9. WHERE the catalogue policy file declares a proof of kind none for an active definition THE Repository SHALL record with that declaration a reason, and THE CI Pipeline SHALL report that declaration by name with its reason in every validation run.
10. IF the catalogue policy file declares a proof of a kind THE CI Pipeline does not implement, a proof for a definition outside the active set, a proof of kind none without a reason, or a proof of kind none for a definition a chart adaptation declaring a functional probe deploys THEN THE CI Pipeline SHALL fail validation naming that entry.

### Requirement 6: CVE Triage With Recorded Decisions

**Objective:** As a catalogue maintainer, I want scan findings turned into recorded, portable decisions, so that vulnerability handling is auditable instead of anecdotal.

#### Acceptance Criteria

1. WHEN a pull request builds an image THE Scan Gate SHALL scan that image with Trivy, its declared authoritative consumer and the scanner whose ignore-file and suppressed-finding reporting it is built on, and SHALL fail on every uncovered finding in that scan's report.
3. WHEN a rescan finds a new finding within that decision aperture in a supported digest THE Scan Pipeline SHALL open a GitHub issue containing severity, EPSS score, KEV status, and affected images.
4. WHEN a triage decision concludes not-affected THE Triage Process SHALL record an OpenVEX statement under triage/, which THE CI Pipeline and THE Scan Pipeline attach to affected images under criteria 2.9 and 6.43.
5. WHEN a triage decision concludes fix THE Triage Process SHALL produce a version-bump or rebuild pull request.
7. WHEN a triage decision concludes accepted risk or upstream transfer THE Triage Process SHALL record a time-boxed exception under triage/accepted-risk/ carrying a treatment, an owner, a decision date, a reference to its reasoning in triage/LOG.md, a justification for why avoidance and remediation were unavailable, an expiry date, and every binary path to which that exception applies.
8. THE Triage Process SHALL NOT record accepted risk or upstream transfer as a VEX statement recording status not_affected or fixed.
9. WHEN an accepted-risk exception has reached its expiry date THE Scan Gate SHALL count every finding it names as uncovered.
10. WHEN a daily rescan runs THE Scan Pipeline SHALL report every accepted-risk exception that has expired or that expires within that catalogue policy file's expiry warning window.
11. IF an accepted-risk exception omits its treatment, owner, decision date, reasoning reference, unavailability justification, expiry date, or binary paths, or sets an expiry date later than its decision date plus that catalogue policy file's largest ceiling, THEN THE CI Pipeline SHALL fail validation.
12. IF a Trivy ignore file exists outside triage/accepted-risk/ THEN THE CI Pipeline SHALL fail validation.
13. WHEN a pull request builds an image THE Scan Pipeline SHALL run govulncheck in binary mode against every Go binary in that image and SHALL report, for each finding, whether the vulnerable symbol is reachable.
14. IF govulncheck reports a vulnerable symbol as reachable in a binary THEN THE Triage Process SHALL NOT record that finding as not_affected with justification vulnerable_code_not_in_execute_path for that image.
15. WHERE a triage decision records not_affected with justification vulnerable_code_not_in_execute_path THE Triage Process SHALL cite in triage/LOG.md that claim's evidence: for a reachability basis, a govulncheck result for that binary at symbol or package level; for a structural basis, its shipped entrypoint and a component that entrypoint never starts.
16. IF govulncheck reports a finding at module level only THEN THE Triage Process SHALL treat that result as unmeasured and SHALL NOT cite it as evidence of unreachability.
17. IF a VEX statement names a product that is not an OCI package URL for an existing image definition, or names a product identifier declaring a repository other than that image definition's published repository, THEN THE CI Pipeline SHALL fail validation.
19. IF a VEX statement's subcomponent identifier carries a version THEN THE CI Pipeline SHALL fail validation.
20. IF a VEX source statement's product identifier carries a version that is not a published tag of any image definition publishing that product's repository, or carries no version on a statement recording status fixed, or carries no version on a statement whose status notes record no reason its claim holds for every release, THEN THE CI Pipeline SHALL fail validation.
22. WHEN a triage decision supersedes an earlier VEX statement THE Triage Process SHALL retain that earlier statement in its document and SHALL add a superseding statement carrying a later timestamp.
25. IF two accepted-risk exceptions in one file record an identical vulnerability identifier AND name an identical binary path THEN THE CI Pipeline SHALL fail validation.
26. WHEN a scan applies accepted-risk exceptions THE Scan Gate SHALL report every exception that suppressed no finding.
27. WHEN a scan applies an accepted-risk exception that suppressed a finding THE Scan Gate SHALL identify which binary that finding was suppressed in.
28. WHEN a scan applies VEX statements THE Scan Gate SHALL apply compiled documents in place of source documents.
29. WHEN a VEX document is compiled THE VEX Compiler SHALL set every product identifier in that document to a sha256 digest of an image being scanned, covering, for an image index, that index's digest and every scanned platform manifest digest.
30. IF a VEX source statement's product identifier carries a version that is not a tag of an image being scanned THEN THE VEX Compiler SHALL omit that statement from compiled output.
32. WHEN a VEX document is compiled THE VEX Compiler SHALL record every statement omitted from that document and a digest that compilation used.
33. WHEN a scheduled rescan applies VEX statements THE Scan Pipeline SHALL report every statement that compilation omitted.
34. WHEN a VEX document is attested to an image THE CI Pipeline SHALL attest a document compiled for that image's digest.
35. THE Scan Gate SHALL NOT count a VEX statement recording status under_investigation or affected as coverage of a finding.
37. WHEN a VEX document is compiled THE VEX Compiler SHALL derive it from source statements under triage/vex/, exceptions under triage/accepted-risk/, scan reports attested to that document's digest, any OpenVEX document previously attested to that digest, and the open cve issue map that gives a statement its tracking link, and from no other input.
38. WHEN a VEX document is compiled THE VEX Compiler SHALL add, for every unexpired accepted-risk exception naming a finding in that document's digest that no source statement under triage/vex/ covers, an OpenVEX statement recording status affected, whose timestamp is that finding's first-seen time, taken from a statement previously attested for it or, absent one, from that digest's attested scan report, whose action statement carries that exception's treatment, statement text, upstream issue for a transfer, binary paths and expiry date, and whose action statement timestamp is that exception's decision date.
39. IF a VEX source statement under triage/vex/ records a status other than not_affected or fixed THEN THE CI Pipeline SHALL fail validation naming that statement.
40. WHEN THE VEX Compiler carries a statement it wrote forward from a previously attested document THE VEX Compiler SHALL keep that statement's timestamp and SHALL set its last_updated to that compile's scan report timestamp on any change to its status or content.
41. IF an accepted-risk exception has reached its expiry date THEN THE VEX Compiler SHALL compile no affected statement from it and SHALL record status under_investigation for each finding it named that that digest's attested scan report lists, carrying that finding's first-seen time under criterion 6.38 and a status note naming that lapse.
42. WHEN a scheduled rescan runs THE Scan Pipeline SHALL attest each tag-referenced platform manifest's scan report to that manifest, replacing every scan report attestation of that predicate type on that manifest, before compiling VEX for that digest.
43. WHEN a compiled document for a tag-referenced digest differs in its set of statements from that digest's attested OpenVEX document, or a tag-referenced digest or any of its platform manifests carries a number of OpenVEX attestations other than one, THE Scan Pipeline SHALL attest that compiled document to that digest and to each of its platform manifests, replacing every existing OpenVEX attestation on each.
44. THE Catalogue SHALL keep exactly one OpenVEX attestation on every tag-referenced digest and on each of its platform manifests.
45. WHEN a scheduled rescan runs THE Scan Pipeline SHALL report any tag-referenced digest or platform manifest carrying more than one OpenVEX attestation as a failure of that run.
46. WHEN a scheduled rescan runs THE Scan Pipeline SHALL compute for every finding within that decision aperture on every supported digest, a finding being one vulnerability identifier on one package irrespective of that package's version, its first-seen time from the earliest timestamp among its statements, its decision time from its statement's action statement timestamp for status affected and from its statement's timestamp for status not_affected or fixed, and its fix time as that finding's first day absent, reported and suppressed alike, from every supported digest of its repository, carried forward from previously published status data.
47. WHEN a scheduled rescan completes THE Scan Pipeline SHALL publish those times, for every finding its decision as attested (that statement's status, justification, action or impact statement and notes, with every link they carry), and, for every finding on a supported digest not yet decided or fixed, its age against that catalogue policy file's ceilings, to one status issue, as a table and as a fenced JSON block, as a workflow artifact, and to that catalogue page.
49. THE Repository SHALL declare in that catalogue policy file's triage section a decision aperture, an exception ceiling as a duration per severity in that aperture, a ceiling for findings listed in CISA KEV, an expiry warning window, and a support statement naming which tags define that supported set and recording that superseded tag-referenced digests keep scans and attestations and sit outside issue scope.
50. WHEN a pull request builds an image THE Scan Gate SHALL fail on every accepted-risk exception whose expiry date exceeds its decision date plus that catalogue policy file's ceiling for its finding's severity in that image's scan report or, for a KEV-listed finding, that KEV ceiling, naming that exception, and SHALL tier an exception matching no finding in that image by its largest applicable ceiling.
51. WHEN a scheduled rescan runs THE Scan Pipeline SHALL report every unexpired accepted-risk exception whose expiry date exceeds its decision date plus that catalogue policy file's ceiling for its finding's current severity and KEV status as a failure of that run.
52. WHEN a scheduled rescan finds that a finding an open cve issue names appears, as a reported or as a suppressed finding, in no supported digest's attested scan report THE Scan Pipeline SHALL close that issue with a comment naming every supported digest examined and those reports' scanner and database versions.
53. WHEN a scheduled rescan finds that every finding an open cve issue names is covered by a VEX statement recording status not_affected or fixed or by an unexpired accepted-risk exception on every supported digest whose attested scan report lists it THE Scan Pipeline SHALL close that issue with a comment naming each covering artifact.
54. THE Scan Pipeline SHALL close an issue only on evidence derived from attested scan reports, attested SBOMs and merged triage artifacts and SHALL NOT record a triage decision itself.
55. THE Catalogue SHALL include in every attested scan report every suppressed finding and that report's scanner and vulnerability database versions.
56. WHEN THE Scan Pipeline closes a cve issue THE Scan Pipeline SHALL grade its resolved label by its evidence: resolved:fixed solely on SBOMs attested to the supported digests of the images the issue names proving that finding's package version bumped or a fixed statement covering it, resolved:removed on that package leaving every such SBOM, resolved:not_affected or resolved:accepted on a covering statement or exception, and resolved:absent otherwise, an issue none of whose images holds a supported digest among them; an issue naming no image is graded on every supported digest's SBOM.
57. WHEN a scheduled rescan finds a finding named by a closed cve issue, as a reported finding, in a supported digest's attested scan report THE Scan Pipeline SHALL reopen that issue.
58. THE Scan Pipeline SHALL read a previously attested OpenVEX document and attested scan reports only through a verification admitting those identities criterion 2.23 admits for each attestation type.
59. IF that KEV feed is unavailable to a pull request scan THEN THE Scan Gate SHALL fail that pull request naming that outage.
60. IF that KEV feed is unavailable to a scheduled rescan THEN THE Scan Pipeline SHALL report that non-evaluation as a failure of that run.
61. WHERE that catalogue policy file enables its catalogue page WHEN a scheduled rescan completes THE Scan Pipeline SHALL render from that run's status data, enumeration, admission proof and exception report one static page showing, per definition, its declared tags, each digest they reference with its platforms, whether that digest was scanned, attested and admitted by that verification policy that day, its findings within that decision aperture by severity with undecided and over-ceiling counts, and its lapsing exceptions, together with those clocks, that revocation record and that support statement, and SHALL publish that page and that status data to THE Repository's GitHub Pages site as a workflow artifact deployment without a commit.
62. IF that site is not enabled, that deployment fails, or that status data served after that deployment is not that run's THEN THE Scan Pipeline SHALL fail that run naming its cause.

### Requirement 7: Conventions and Review Enforcement

**Objective:** As a catalogue maintainer, I want conventions codified and enforced mechanically, so that drift is caught by tooling and review attention goes to substance.

#### Acceptance Criteria

1. THE Repository SHALL contain a CONVENTIONS.md defining naming, pinning, variant, and override rules.
2. WHEN a pull request opens or gains commits THE CI Pipeline SHALL run yamllint on changed YAML files and SHALL validate schema conformance and pinning conventions of every changed definition file before merge.
3. THE Repository SHALL provide a pull request template prompting for requirement references and convention compliance.
4. IF a pull request violates a codified convention THEN THE CI Pipeline SHALL fail with a message identifying that convention.
5. WHEN a workflow installs a third-party executable THE CI Pipeline SHALL pin that executable to an exact version and SHALL verify its download against a checksum recorded in this repository.
6. IF a pinned third-party executable has a newer released version THEN THE Renovate Automation SHALL open a pull request updating that pin.
7. THE Repository SHALL declare in one committed catalogue policy file every release setting that criteria 2.13, 2.14 and 2.17 name, its provenance mode, one of off, report and required, that criteria 2.9, 2.28, 2.29 and 2.30 read, its public-release state that criterion 2.21 reads, every scheduled workflow's schedule, every platform it admits for publishing, every verification input that criteria 2.23 and 2.28 name, its registry namespace, its active set of definitions, each functional-proof declaration that criteria 5.8 to 5.10 read, and each dispatch input a workflow accepts with its allowed values, a drill's substitute values beside it.
8. THE CI Pipeline SHALL render that verification policy under policies/ and those consumer verification instructions from that catalogue policy file's verification section.
9. IF a rendered verification artifact differs from its committed copy THEN THE CI Pipeline SHALL fail validation naming that artifact.
10. IF a workflow's schedule trigger, a job's permissions or a workflow's dispatch inputs differ from what that catalogue policy file declares THEN THE CI Pipeline SHALL fail validation naming that value.
11. THE Repository SHALL record for every mechanism these criteria name one live exercise, natural or induced, with its evidence (a workflow run, an issue, a pull request or registry state) in a ledger under docs/ and in triage/LOG.md, and SHALL name in that ledger each mechanism left unexercised because a live exercise harms consumers, with its reason, before task 12.1 cuts that successor.

### Requirement 8: Operating Environment Constraints

Retired 2026-08-26 (primitives pass, finding 5.8): both criteria were owner-environment guidance, not catalogue promise; the guidance lives in CLAUDE.md and in design.md's Development Process section. Group number retired, not reused.

### Requirement 9: Catalogue Posture and Trust Statement

**Objective:** As a catalogue consumer, I want the catalogue's promise, governance, disclosure path and revocation mechanics stated and machine-verified, so that trusting its signatures is a decision I can make on published facts.

#### Acceptance Criteria

1. THE Repository SHALL publish a security policy stating: its published promise, every published digest signed by a pinned identity, every known finding within its decision aperture carrying a published machine-readable status, and time-to-decision and time-to-fix measured and published; its decision aperture and ceilings by reference to its catalogue policy file; its definitions of published, supported, superseded and frozen digests and its epoch; its tag retention policy from that epoch; what a signature attests and does not attest; its single-maintainer bypass posture; its vulnerability reporting channel; its advisory channel; its revocation record and runbook locations; each definition's upstream authenticity class; its transparency-log disclosure fact; its substrate redistribution terms statement with its dated evidence; and a link to its status issue.
2. THE Repository SHALL accept vulnerability reports through GitHub private vulnerability reporting.
3. THE Scan Pipeline SHALL verify at least once per day that private vulnerability reporting remains enabled and SHALL report a disabled state as a failure of that run.
4. THE Repository SHALL publish catalogue-level security advisories as GitHub repository security advisories.
5. THE Repository SHALL record every revoked digest in triage/revocations.yaml, each entry carrying digest, reason, replacement digest or a recorded absence of one, advisory link and date.
6. IF triage/revocations.yaml violates its schema THEN THE CI Pipeline SHALL fail validation naming each violation.
7. IF a catalogue tag references a digest recorded in triage/revocations.yaml THEN THE Scan Pipeline SHALL report that tag as a failure of its daily run.
8. THE Repository SHALL commit under .github/rulesets/ its intended branch ruleset in GitHub's native export format, requiring its build gate and its e2e gate as status checks.
9. THE Scan Pipeline SHALL compare at least once per day each committed ruleset's name, target, enforcement, conditions and rules against its live counterpart through anonymous reads, and SHALL report each difference, each committed ruleset lacking an active live counterpart and each active branch ruleset lacking a committed counterpart as a failure of that run.
10. THE Repository SHALL commit a CODEOWNERS file naming a maintainer for each lane: triage/, image/, chart/, policies/ and .github/.
11. THE Repository SHALL declare its VEX consumers as a list in its catalogue policy file, exactly one consumer marked authoritative, each consumer an adapter emitting findings in one normalised shape: vulnerability identifier, package url and suppression state.
12. WHEN a pull request scan or a scheduled rescan completes THE Scan Pipeline SHALL report a VEX portability block naming, for each statement its authoritative scanner suppressed on that pull request's images or on a supported digest, each declared consumer's suppression result and each divergence.
13. THE Scan Pipeline SHALL run at least once per day its published consumer verification instructions verbatim against one published digest, SHALL report a failed instruction step or a suppression missing in its authoritative consumer as a failure of that run, and SHALL report each remaining declared consumer's suppression result and each divergence in that run's portability block.
14. THE Repository SHALL maintain in CONVENTIONS.md a manual-controls register labelling every human step deliberate or pending automation, each entry carrying step, class, reason and fork switch.
15. THE Repository SHALL publish a trust-boundary table listing every component with its owner class, substrate-inherited, upstream-inherited with its authenticity class, or own, and any declared seam alternative.
16. THE Repository SHALL carry a notice file naming its hardening substrate's copyright and licence, SHALL carry a copy of its hardening substrate's licence text, and SHALL state beside them that third-party packages carry upstream licences enumerated in attested SBOMs.
17. THE Repository SHALL state in its README non-affiliation with and non-endorsement by its hardening substrate's vendor.
18. IF an accepted-risk exception's reasoning reference or a VEX source statement's log citation resolves to no heading in triage/LOG.md THEN THE CI Pipeline SHALL fail validation naming that reference.
19. THE Repository SHALL state in its security policy the SLSA Build level it claims, the SLSA specification version that claim is measured against, the digests the claim covers and, for each level it claims, the recipe a consumer verifies that level with, SHALL claim Build L1 only for a digest whose provenance exists, is distributed with that digest and can be checked by a consumer with a stated recipe, and SHALL claim Build L2 or any level above it only where its verification policy demands what that level requires, its catalogue policy file's provenance mode being required.
20. IF a Markdown document of the Repository links to a path or a heading inside the Repository that does not exist THEN THE CI Pipeline SHALL fail validation naming the document and the link.
21. THE Repository SHALL give, in one document linked from its README, one diagram per lane of its pipeline whose every step names the criterion and the design decision it rests on, and one diagram of how the lanes connect, and SHALL change a lane's diagram in the pull request that changes the lane.
