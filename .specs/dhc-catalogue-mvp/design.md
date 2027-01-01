# Technical Design Document

## Overview

**Purpose**: A miniature hardened-image catalogue ("dhc") built with Docker Hardened Images
tooling and packages, exercising, with real industry tooling, every responsibility of a Docker
Hardened Images engineering role: definition authoring, chart adaptation, upstream tracking,
Go-based integration testing, and CVE triage. The hardening substrate is Docker Hardened
Images' (the build frontend, the builder images, the apk repositories and their signing key);
this catalogue contributes the operating model (definitions, triage lanes, chart adaptations,
tests, the published promise and its invariants). It is not affiliated with, sponsored by or
endorsed by Docker, Inc. (Req 9.17).

**Users**: The project owner (as catalogue maintainer and job candidate); later, reviewers of the
repository evaluating maintainer craft.

**Impact**: New repository built from empty in an initial three-workday MVP (2026-07-18 →
2026-07-21), then left operating (Renovate cron, daily rescans) so genuine maintainer history
accumulates unattended — the operating period is what grew tasks 7.4–8.7. Private throughout the
build (Req 2.4); released publicly under MIT on 2026-08-13.

### Goals

- Author a modular set of archetypal image definitions (four components in the reference set) with DHI-grade pinning discipline (Req 1)
- Operate real automation: Renovate bump PRs, CI gates, daily scans (Req 3, 6)
- Adapt upstream charts (three in the reference set) to hardened non-root images via overrides only (Req 4)
- Prove hardening on live Kubernetes with Go integration tests (Req 5)
- Keep every decision explainable — the owner must be able to defend each one in an interview

### Non-Goals

- mongodb / kyverno / istio images or charts (post-MVP additions once the pattern exists)
- FIPS/STIG variants, ELS, registry mirroring, Docker Scout wiring, full SLSA L3 hermeticity
- Any custom build engine beyond the thin fallback renderer (no wheel-reinvention;
  moot since ADR 0001 retired fallback B)
- Public release ceremony — deferred until the owner flips visibility (flipped 2026-08-13)

## Architecture

### High-Level Architecture

```mermaid
graph TB
    subgraph Upstreams
        UP1[cert-manager monorepo]
        UP2[grafana releases]
        UP3[valkey releases]
    end

    subgraph Repository
        DEF[image/*/image.yaml definitions]
        CHT[chart/*/ pinned upstream + config/ overrides]
        TST[test/ Go module: Ginkgo + kind]
        TRI[triage/ OpenVEX + decisions]
        POL[policies/ Kyverno]
        CON[docs/CONVENTIONS.md + schema]
    end

    subgraph Automation["GitHub Actions"]
        REN["Renovate cron, at most every 6 h (Req 3.1), configured every 4 h"]
        CI[PR gates: schema, build, ct, kind e2e, trivy+VEX, kyverno]
        REL["release on main: a merge, the daily rebuild or a dispatch; build, push by digest, scan, sign, SBOM + VEX + SLSA provenance attest, tag"]
        SCAN["daily rescan: re-attest scan reports and VEX on change, issues"]
    end

    GHCR[(ghcr.io/mm-weber/dhc)]

    UP1 & UP2 & UP3 --> REN --> DEF
    GHCR --> REN --> CHT
    DEF --> CI --> REL --> GHCR
    CHT --> CI
    TST --> CI
    POL --> CI
    GHCR --> SCAN --> TRI
    TRI --> CI
```

The paths work takes through these parts are drawn one lane at a time in
[docs/lanes.md](../../docs/lanes.md#the-lane-map).

### Technology Stack

| Layer | Technology | Rationale |
|-------|------------|-----------|
| Definitions | Real `dhi.io/build` syntax — spike A succeeded, fallback B retired (ADR 0001) | Req 1.7 (1.8 retired 2026-08-26); literal job practice; the frontend compiling each definition is the schema gate |
| Build | BuildKit / buildx bake, GitHub Actions | Docker-native, no bespoke engine |
| Tracking | Renovate self-hosted (`renovatebot/github-action`) | Industry standard for monorepo/fleet tracking; `postUpgradeTasks` recomputes source checksums (hosted app forbids them) |
| Charts | Upstream charts + values overrides (rudder-style `config/`) | Upstream untouched; deviations reviewable (Req 4) |
| Tests | Go, Ginkgo v2 + Gomega, sigs.k8s.io/e2e-framework, kind, chart-testing (`ct`) | Req 5.1; the JD's Go lives here |
| Policy gate | Kyverno CLI against rendered charts | Reuses owner's lab policies; admission-shaped CI gate |
| Scanning/VEX | Trivy (gate + cron), Grype (second opinion), Syft (SBOM), OpenVEX/`vexctl` | Req 6; DHI's own triage model |
| Signing | cosign keyless (GitHub OIDC) + buildx provenance | Req 2.2 |
| Documentation | Markdown with Mermaid graphs (`docs/lanes.md`); lychee, offline, over every tracked Markdown file in validate | Req 9.20, 9.21; GitHub draws Mermaid itself, and an established link checker beats a bespoke one |

The table names no tool versions: each is declared once, in `scripts/install-scanners.sh` (Trivy, Grype), `scripts/install-tool.sh` (the other workflow tools), the Go modules' `go.mod`, `.github/requirements-ci.txt` (Python) and the workflows' env blocks (Renovate, govulncheck); `conductor/tech-stack.md` lists where.

### Key Design Decisions

1. **Real DHI frontend first, thin renderer fallback (Req 1.7; 1.8 retired 2026-08-26)**
   - **Context**: The JD's first bullet is authoring definition files; DHI's catalog is open source.
   - **Options**: (A) build with Docker's `# syntax=dhi.io/build` frontend; (B) DHI-style YAML rendered to Dockerfiles; (C) plain Dockerfiles FROM dhi.io bases.
   - **Decision**: **A** — the timeboxed spike produced working builds in native DHI syntax, so
     fallback B was retired (ADR 0001, accepted). Every definition opens with a digest-pinned
     `# syntax=dhi.io/build:…` directive; the frontend compiling each changed definition in
     `build.yml` is the schema-conformance gate (Req 7.2, which absorbed 1.5), while `validate.yml`/`lint-pins.sh`
     covers pinning conventions.
   - **Trade-offs**: the frontend is a black box we don't control; accepted because it is the
     literal tool of the role being practiced. C rejected (abandons definition authoring).

2. **Renovate self-hosted, not custom tracker, not hosted app**
   - **Context**: "No wheel-reinvention"; source pins carry checksums Renovate cannot natively recompute.
   - **Decision**: `renovatebot/github-action` on cron, custom regex managers for the pins they
     read, one manager per pin surface, plus three built-in managers, each for its one surface:
     `github-actions` (the SHA-pinned Actions and the versioned runners in `runs-on`) and `gomod` (the two Go modules), review D4, and
     `npm` (`test/renovate/package.json` alone), review F29. Every other built-in manager is
     off, so nothing opens a surprise PR for an unrelated ecosystem.
     The two definition archetypes split by how a bump is made coherent:
     *compile-from-source* (github-tags datasource; `refresh-definition.sh` resolves the tag to a
     commit and recomputes checksum/vars/tags/ldflags) and *tarball-repackage* (github-releases
     datasource; `refresh-grafana.sh` resolves the opaque build id from three cross-checked
     indexes, re-pins both per-arch SHA-256s from the `dl.grafana.com` sidecars, and an explicit
     `versioningTemplate` ranks `+security-NN` builds semver would silently equate — **ADR 0002**).
     Since 2026-09-10 the grafana definition rides Grafana's stable maintenance track:
     patches on the adopted line flow as their own PRs, each minor stream is its own PR,
     and a minor waits behind Dependency Dashboard approval until it has become the stable
     stream, that is, until the next minor ships (register row M24; triage/LOG.md
     2026-09-10, where 13.2.1's eleven newly bundled plugin binaries and 32 CVEs are
     measured against the stable line's 14).
     Further surfaces: the dhi.io build layer (docker datasource), chart image pins and the
     pinned toolchain (both below). Monorepo grouping, Dependency Dashboard for majors (Req 3.4);
     automerge covers patch updates on the github-tags datasource, gated on CI, exactly
     Req 3.5's scope since 2026-12-31 (before, digest updates too: a tag that moved to another
     commit, which a person now decides). Since 2027-01-01 that rule is off until the maintainer
     has merged two such patches the approval job approved; repackage bumps never automerge
     (they swap a binary we did not build), nor do Action bumps (review D4).
   - **Trade-offs**: We own the runner config; slower than hosted app to first PR.
   - **Specified 2026-12-29 (task group 34, conductor track own-identity_20261229), not built
     yet**: Renovate stops acting as the owner. Today its token is a token of the administrator's
     account, whom `main_sec` lets bypass every rule, so the automerge of Req 3.5 and 3.12 is a
     merge without a review (#566, 2026-12-19, 0 reviews), and every other pull request of
     Renovate is one nobody can approve, since GitHub lets no account approve its own. Four
     parts change that (Req 3.16 to 3.22, 7.27 to 7.35).
     *Identity:* a GitHub App of the owner's account, installed on this repository alone and
     on no ruleset's bypass list. `renovate.yml` asks for a one-hour token at its start
     (`actions/create-github-app-token`, pinned by commit); the App's key is a secret of an
     environment that serves `main` alone, so no run for a pull request's branch reads it.
     Renovate commits through GitHub's API (`platformCommit`), which makes GitHub sign each
     commit, as the rule for signed commits asks of every commit on a branch. Before Renovate
     starts, `scripts/check-no-bypass.sh` asks GitHub, with that token, whether it may bypass
     a ruleset of the default branch; any answer but "never", and an answer without that
     field, fails the run (Req 3.17).
     *Approval:* a second workflow, started by `pull_request_target` so that it runs `main`'s
     file and `main`'s scripts, fetches a pull request of that identity as data and never
     runs a file of it. `scripts/admit-renovate.sh` admits two shapes. A chart's digest: a
     file the chart-pin managers read, each changed line differing from its old line in the
     64 hex digits of a digest alone, the image in the catalogue's namespace, the tag
     unchanged; the registry is asked whether it states that digest for that tag. A
     from-source definition: the version rises in its patch part alone; the file equals, byte
     for byte, what `main`'s own `scripts/refresh-definition.sh` writes from the base's file;
     Renovate's own status says that the release has aged three days (Req 3.7); `main`'s
     `scripts/check-authenticity.sh` over the pull request's files records the signal as
     verified; and GitHub's comparison says that the new commit builds on the present one,
     since a signed commit names no version (one that does not is no patch, and a maintainer
     decides). An added, deleted or renamed file, a changed mode, a second commit, a commit
     of another author and a change that cannot be read whole are never admitted. Three
     outcomes: an approving review on the head commit; no approval, an earlier one
     withdrawn, file and line named, the job green and the pull request left to a
     maintainer; or, for a value that differs from its origin and for a read that failed,
     no approval and a red job. The review is written by a second App that holds the
     permission for pull requests and nothing else, its key again a secret of an
     environment for `main` alone: GitHub's own token for Actions was weighed and not
     taken, since the setting that lets it approve holds for every workflow, a pull
     request's own included (the track's open question d). `main_sec` withdraws an
     approval when a pull request's diff changes (`dismiss_stale_reviews_on_push`).
     *Merging:* `scripts/merge-prs.sh` takes the numbers a maintainer names, one at a time:
     a rebase in a local clone that keeps the bot as author (Renovate 42.68.5 reads a branch
     as edited from its commits' author addresses alone) and has the maintainer commit and
     sign, a push with a lease, a wait for every check GitHub's rules for `main` require,
     a merge request that names the commit. It merges solely when GitHub itself reports
     nothing unmet, since GitHub applies an administrator's bypass unasked. A pull
     request's own change is its record of files, modes and changed lines against the merge
     base, without line numbers; a rebase that alters it stops the command. Its details
     wait for a live test that needs the App (task 34.15). "Up to date" stays required: a
     green check says what held against the `main` of that hour, and this catalogue's
     verdicts rest on the `main` they land on. The owner's own pull requests keep the
     bypass: nobody else is there to approve them (register row M16).
     *Pins that move together:* a task after each Go module update writes the module's
     `go` line into every workflow `go-version` the pin check holds equal to it, found by
     the comment that ends the line, which the pin check holds right. Two groups: the minor and patch updates of the libraries
     `test/go.mod` requires, and the version updates of catalogue image pins under `chart/`.
     *Checksums:* `scripts/check-pin.sh` downloads what a pin covers and prints its sha256,
     what the publisher states and whether a signature holds; a person records the line.
     A checksum that comes from the same release as the file shows that the download is
     whole and not that the release is the publisher's, and the output says so.

3. **Stale-pin bootstrap for immediate real history (Req 3.6, retired 2026-08-26 once the loop had been proven)**
   - **Decision**: Initial pins sit ≥1 release behind latest so Renovate opens genuine PRs (including one real major staged in the dashboard) from day 1; cron keeps history growing after the 3 days.
   - **Trade-offs**: First builds are of slightly-old versions; acceptable, honest, and itself demonstrates the bump flow.

4. **Hardening via overrides, never forked charts (Req 4)**
   - **Decision**: Pin the upstream chart at one exact version with the sha256 of its archive, checked before every render and install (finding F15); all changes live in `config/values-hardened.yaml` + per-chart README rationale; compat decisions documented when a chart assumes a shell.

5. **VEX-gated scanning (Req 6)**
   - **Decision**: Trivy PR gate fails only on findings not covered by our OpenVEX; triage outcomes are commits (VEX statement or bump PR), giving auditable history.

6. **Publish with status: scan what you sign (Req 2.7 to 2.25, 6.35, 6.36; review F3, F9, F6, 2026-08-21; as built 2026-09-02, tasks 9.1 to 9.6)**
   - **Context**: Every scan step in `build.yml` was `pull_request`-gated while the release arm
     rebuilt, pushed, signed and attested without any scan (review A finding 1.3, left open
     since 2026-08-04). Package versions float by design, so the released bytes could differ
     from the gated ones, and nothing rebuilt on a schedule, so a fixed base package reached
     consumers only after an unrelated commit. Ten legacy tags still resolved to indexes whose
     arm64 manifest nobody ever scanned, two of six repositories were private while the README
     called every image public, and the consumer verification snippet matched any identity
     containing `github.com/mm-weber/dhc-pipeline` as a substring.
   - **Options**: (A) publish with status: push by digest, scan the pushed digest, record
     anything uncovered as `under_investigation` in the attested VEX, then tag; (B) fail
     closed on `main` until a human decides; (C) scan after publish as information only.
     For packages: declare the float, or pin apk versions (needs a spike plus a bespoke
     Renovate datasource), or lock-and-compare. For cadence: daily rebuild publishing only
     when content changed, or rescan-triggered rebuilds, or both.
   - **Decision**: **A**, under the review's framing of a transparency catalogue (knowledge,
     not speed). The release sequence becomes push-by-digest (no tag), scan that digest per
     platform with the gate's own VEX and exception inputs, compile VEX for exactly that
     digest (and for every platform manifest digest, Req 6.36) as exactly one document per
     digest, empty when nothing applies (ADR 0003, measured 2026-08-22 against vexctl,
     Trivy, cosign v2 and v3, and Kyverno; cosign stays pinned on the v2 line because v3's
     bundle layout is invisible to Kyverno 1.18 and Trivy 0.72), sign the index and every
     platform manifest and attest to each (`--recursive`; one SBOM per platform manifest,
     the single OpenVEX document on index and platform manifests, so a consumer pinning
     either form verifies; revision finding 1.8), and only
     then apply tags (since cluster 3.17b, 2026-12-03, `scripts/apply-tags.sh`: only while the
     leg's commit is main's tip, one tag at a time with crane, the full version first, each
     read back before the next, Req 2.33 to 2.36; before, one `docker buildx imagetools
     create -t …` call). "Published" is thereby defined
     (Req 2.10): tagged, signed, attested; an untagged digest is frozen (Req 2.11). A finding
     uncovered at release time becomes an `under_investigation` statement with a timestamp
     (Req 2.12); the issue link arrives with the next rescan and cluster B's re-attestation,
     so the signing job keeps `contents: read`, `packages: write`, `id-token: write` and gains
     no `issues: write` (a least-privilege refinement of the review's wording, which had the
     statement carry the issue reference from the start). apk packages float by declaration
     (Req 1.9): the DHI model ships base fixes by rebuilding, no versioned apk syntax exists in
     any input, and the SBOM already records the resolved set per digest. Under the
     `on-change` publish policy a daily scheduled rebuild is discarded only when
     `package-set-diff.sh` proves its resolved package set equal to the published one; any
     other verdict publishes (a changed set, no published digest, an attestation that cannot
     be read, another platform set), and the `always` policy publishes every rebuild
     (Req 2.14 to 2.17). Proven equality is what stops provenance timestamps alone from
     minting digests and opening chart-pin PRs. arm64 returns when, and only when, both
     the release-time scan and the rescan scan
     every platform manifest (Req 2.20; 2.18 and 2.19 retired 2026-08-26; task 8.3 is absorbed by task 9.3). The ten
     legacy tags are not re-pointed (cosign signed the index only, so a re-pointed tag
     would serve an unsigned manifest; independent review 1.2, measured): the rescan
     enumerates every catalogue tag daily and scans every platform manifest of every
     tag-referenced digest instead (Req 2.22; 2.18 retired), satisfying the retired Req 2.6 as it was written with
     every existing signature intact; critique F9 (a) amended 2026-08-22.
     Visibility becomes a daily invariant (Req 2.21). Verification inputs live in one
     declared place as **roles**: the *releaser* (`build.yml` at `refs/heads/main`) is the
     sole signer and sole SBOM attestor and attests the first OpenVEX document; the
     *re-attester* (`rescan.yml` at `refs/heads/main`, active from cluster B) may attest
     OpenVEX and scan reports only, never sign, never tag. Each role is one attestor in the Kyverno
     image-policy rendering (an `ImageValidatingPolicy` since task 22.6: the signature and each attestation type demanded from its roles' attestors),
     proven daily over every tag-referenced digest and one unsigned control (Req 2.20,
     2.23 to 2.25). The identity in a certificate therefore tells a consumer which role
     produced what they are reading. A fork adds roles as lines (a dedicated signing
     workflow behind a protected environment, a revocation job with `packages: write` and
     no `id-token`), never by widening an existing role (revision finding 1.11).
   - **Trade-offs**: B was rejected as speed-shaped: one maintainer accumulates blocked
     releases while an unrelated advisory lands between PR scan and merge. Pinning apk would
     reinvent a datasource and turn every base advisory into a bump PR. Deleting the legacy
     indexes would break every digest pin for a hazard that is "unscanned", not "known bad".
     Two declared switches make the fork's choice a value, not a redesign: the fail-closed
     release setting (Req 2.13) and the publish policy `on-change` versus `always`
     (Req 2.17); the cron expression is a third.
   - **Reproducibility, weighed 2026-08-22 (revision finding A1)**: a bit-identical rebuild
     would make "nothing changed" a digest comparison and turn provenance into a recomputable
     fact, and BuildKit has the knobs (`SOURCE_DATE_EPOCH`, `rewrite-timestamp`, provenance
     `reproducible`). It is not the gate, for the reasons
     `data/reproducible-digests-vs-content-diff-2026-08-22.md` documents: no catalogue vendor
     gates publishing on digest equality (Chainguard reproduces with apko and still rebuilds
     daily, absorbing churn with digestabot; DHI, the same frontend architecture as ours,
     claims no digest stability at all; Red Hat reproduces in Konflux and uses it to verify by
     rebuild-and-diff), and a black-box frontend over apk is exactly where "reproducible" flags
     fail in a long tail nobody outside the frontend can fix. The content comparison (Req 2.15)
     therefore carries four guardrails. It compares a canonicalised sorted set of package type,
     name, version and checksum per platform manifest, never SBOM bytes (Syft's ordering and
     CPE output are not stable). The checksum comes from a CycloneDX SBOM attested beside the
     SPDX one, because Syft's SPDX output records `checksums: null` for apk packages while its
     CycloneDX output carries the apk pull checksum as a component property (measured
     2026-08-22 on `hardened-app:0.1.0-alpine3.23`); DHI publishes both formats. The memo's
     "base-image digest check" is, in this architecture, the definition's pins: frontend,
     builder and every source are digest- or checksum-pinned, so a change to them releases
     through the merge path, and what floats is apk alone, which the pull checksum covers,
     including a package republished under an unchanged version (the CVE-2026-33634 shape).
     Reproducibility stays a verification asset: whenever the sets are equal the comparator
     also logs whether the rebuilt index digest equals the published one, a free nightly
     measurement; a `diffoci` spike on its own branch is the later step, and the condition
     that would promote digest equality to the primary gate is zero residual diff across at
     least 95 percent of images over two weeks.
   - **Scan reports are attested (revision finding A2, 2026-08-22)**: Req 2.12 has the
     compiler add `under_investigation` statements for whatever the release-time scan left
     uncovered, and a scan report that lives only in a job log and a 90-day artifact would
     make the attested document impossible to recompute from its inputs, against the
     principle that compiled output is a deterministic rendering of source (Req 6.28 to
     6.32). It would also collide with cluster B's re-attestation, which re-attests when a
     fresh compile differs from the attested document: a statement whose origin vanished
     either disappears from the fresh compile or returns with a new timestamp every night.
     So the release job attests each platform manifest's Trivy report with cosign's standard
     vulnerability predicate (`https://cosign.sigstore.dev/attestation/vuln/v1`, produced by
     `trivy convert --format cosign-vuln` from the gate's own JSON report, no second scan),
     and Req 6.37 names the compiler's inputs exhaustively: source statements, exceptions,
     the attested scan reports, and any previously attested OpenVEX document. The last input
     is the carry-forward rule cluster B needs: a re-attestation may replace an
     `under_investigation` statement with a decided status or keep it with its original
     timestamp, never drop it and never re-date it. Consumers get the scanner's own result
     in-band, and the F4 clocks read "first seen" from a signed timestamp rather than an
     issue date. Rejected: a workflow artifact alone (expires, unverifiable) and committing
     the statements from the release job (a bot commit to `main`, ruled out under F4 ii).
   - **Declared values live in one file (revision finding A3, 2026-08-22)**: the amendment
     says "declared" for the fail-closed setting, the schedule, the publish policy, the
     admitted platforms and the verification inputs, and a declaration nobody can diff
     undercuts the transparency promise. `catalogue-policy.yaml` at the repository root holds
     three sections: `release` (fail-closed, publish policy, cron expression, admitted
     platforms), `triage` (aperture, ceilings, warning window; cluster B fills it, which
     moves F4 (i)'s `triage/policy.yaml` here without changing that decision) and
     `verification` (issuer, roles with their identities, required predicate types).
     Workflows read the switches at run time with `yq` (since D3: through
     `scripts/release-policy.sh`, see the D3 correction below; the one read outside it is
     `release.provenance` in `scripts/render-verification.sh`, the renderer of the next
     clause); the Kyverno policy and the README and
     manual verification snippets are rendered from the `verification` section by a tested
     script, the way `compile-vex.sh` renders VEX, so the consumer instructions cannot drift
     from the policy (Req 7.8, 7.9). Three things GitHub reads only as literal workflow YAML,
     the `schedule:` cron, per-job `permissions:` and a `workflow_dispatch` input's shape
     (its options are what the form offers and the API admits), stay in the workflows and
     `validate` lints them against the file (Req 7.10; the inputs since task 16.8). Rejected: repository variables (outside git, no
     pull request, invisible in a fork's diff) and per-workflow `env:` blocks (policy
     scattered across files, snippets hand-transcribed). A fork's switches are then one
     file's values. Sections that joined since are `active_set`, `proofs`, `consumers` and
     `workflows`, and on 2026-12-01 `removed`, the published pairs that left the tree (Rescan
     flow, the removed list; 2.31, 2.32). The file as a whole gets a shape with task 21.2
     (Req 7.12, specified 2026-12-07): `catalogue-policy.schema.yaml` beside it, checked by
     yamale in `validate` beside the chart pin manifests' and the revocation record's
     schemas, through `scripts/lint-policy-schema.sh`, which turns each of yamale's lines
     into an annotation naming the key and the criterion. Each reader refuses what it reads, so a key no reader asks for, a misspelled
     one among them, passed in silence; yamale is strict, so the schema fails any key it
     does not name, by its dotted path. The schema adds a wall and replaces none: what it
     cannot see (a boolean written as `yes`, which the YAML parser has already turned into
     true; an aperture severity without a ceiling; a name outside the active set) stays
     with the readers. Rejected: a hand-written shape check (the two existing schemas show
     the tool does this) and JSON Schema (a second schema dialect beside yamale's).
     As built (2026-12-08): where no reader judges a value (an address's `https://`, the
     severity and attestation words, every value under `workflows`), the rule is the
     schema's own and says so in a comment at its key. The script exits 2, naming the
     cause, when yamale could not judge: told of a schema that is not there, yamale
     searches the parent directories and judges by a file of the same name.
     The addresses follow with task 21.3 (Req 7.13, and 7.7 and 7.10 as amended, specified
     2026-12-08). The transparency log's address becomes `verification.rekor`:
     `render-verification.sh` writes it for every attestor of the admission policy and
     `reattest.sh` asks it whether a replaced entry is retained. `epss-lookup.sh` reads
     `feeds.first-epss`. None keeps a default: a file without the address is a refusal
     naming the key. The two scanner databases are told to their tools through the
     workflow-level `env:` block of `build.yml` and `rescan.yml` (`TRIVY_DB_REPOSITORY`,
     `GRYPE_DB_UPDATE_URL`), text GitHub reads as written, so the block is declared under
     `workflows` as an alias of the feed's address and `lint-workflow-policy.sh` holds it
     equal both ways, the mechanism of the schedule. That block is the one `env:` block
     the rejection above leaves standing: it carries a tool's configuration, and the
     value's home is the policy file. Rejected: a first step that writes the variable into
     the job's environment from the file (one line to edit where this needs three, but
     both release-path workflows change, every job that scans needs the step, and a job
     without it scans with the tool's default in silence); and handing the log's address
     to cosign's own calls (`--rekor-url` is a flag of cosign 2.6.5, the pin, and is gone
     in cosign 3.1.2, where the services come from a signing config; a private Sigstore
     is a trust root, a certificate authority and a log together, more than one address).
     The registry follows with task 21.4 (Req 7.15, specified 2026-12-09). The namespace
     is declared since task 14.1; each definition repeats it in its `image:` line, and that
     line is now held to it. `scripts/lint-definition-registry.sh` holds every definition in
     `validate`, on every pull request, and the build's step `meta` calls the same script
     for its one definition where it had four lines of its own: a build job starts for a
     definition whose own file changed, so those lines never met a definition that a
     pull request forgot to move. The schema gains the namespace's form. The registry's
     host stays text at its three workflow places, the two logins and the e2e cluster's
     pull credentials, by the owner's decision of 2026-12-09, with one row in the register
     of steps done by hand: the host differs only for a fork that leaves GitHub's
     registry, and there the logins send GitHub's own token and are refused anyway.
     Rejected: the host read from the policy file at those places (it moves the logins
     and not the credentials, and a login has no run on a pull request, so its first run
     is on main); the three places held equal by the lint (it would have to be told which
     login is the catalogue's and which the substrate's, a declaration that belongs to
     RFC 0002); and the lint beside the build's own four lines (one rule in two places,
     one of them without a suite).
     The runner follows with task 21.5 (7.7 and 7.10 as amended, specified 2026-12-10).
     Each job names its machine in its `runs-on:` line, text GitHub reads as written like a
     cron, so the runner is declared and `lint-workflow-policy.sh` holds every job to it
     both ways, the mechanism of the schedule. The owner's choice of 2026-12-10, the track's
     open question: one top-level `runner` for every job, and under
     `workflows.<file>.jobs.<job>` the runner of each job that runs elsewhere, today e2e's
     job pinned to `ubuntu-24.04` with its reason. A job's entry may then carry a runner
     without permissions. No workflow file changes. Rejected: one line per job (a job
     forgotten in the policy file and in its workflow agrees with itself, and validation
     stays green); reading the runner at run time through a first job that hands it to the
     others (that job needs a runner of its own, and every workflow gains a job and a
     wait); and a criterion of its own beside 7.10 (the same check and the same refusal).
     The product record follows with task 21.6 (7.7 as amended and 7.16, specified
     2026-12-11). A definition's kind, how its payload arrives (compile-from-source from a
     GitHub tag, or tarball-repackage from Grafana's own site), chooses its Renovate rule,
     its daily origin check and its merge rule, and is written nowhere: `lint-pins.sh`
     guesses it from the source address. So `products` declares, per active definition,
     its kind and its proof of origin, and one lint holds each definition to it: a record
     missing or stray, a word the code does not know, a source address the kind's rule and
     check do not reach, and a stated proof other than the record's each fail by the
     definition's name. The kinds and what they admit are code, written in the lint beside
     the Renovate and check lines they mirror; a record is data. The owner's choice of
     2026-12-11: the record holds the kind and the proof. Not taken: the update track in
     the record, with `renovate.json5`'s rules generated from it (today's rules are held
     by `managers.test.mjs`, and generating them changes how live tracking is configured);
     the proof moved out of the definition's `# authenticity:` comment into the record
     (five scripts read the comment and two update scripts write it); and no record with
     a test that some Renovate rule matches every definition (it catches the address but
     leaves the kind a guess).
     The catalogue's own name follows with task group 29 (7.18 to 7.20, specified
     2026-12-25; step 5 of RFC 0003's proposal). The file declares two names, its source
     repository and its registry namespace, and 54 other files that a tool or a consumer
     reads repeat one of them, the namespace in four spellings: plain, without its host,
     inside a regular expression and percent-encoded. A copy is renamed by one command.
     It reads both names from the file, writes the new ones to the file and to every
     tracked file that repeats them, and fails naming each line that still holds a former
     name. It leaves three things as written: a record of past events and a test's own
     fixture, each named in one committed list with its reason; the address of a past
     event wherever it stands (a run, a pull request, an issue, a commit, an advisory);
     and the names of people (a code owner, a risk owner, a statement's author). One lint
     holds the places nothing held on a pull request: the file's own signer identities and
     provenance expectations to its source repository, its control to its namespace, and
     each definition's home address, bug-report address and source annotation to that
     repository. No key is added: both names are declared already. The three open
     questions of the track's spec stand as drafted: #603 merged on 2026-12-25 without a
     comment. As built (task 29.2): `scripts/lint-catalogue-name.sh`, validate's step
     "the catalogue's own name agrees in the policy file and every definition (Req 7.18)".
     It reads the files with PyYAML's `compose`, which keeps the line each value starts
     on, so a fault names its file and its line. A key that is not written is not judged;
     one that is written and holds no text is a fault of that place. It refuses the run
     (exit 2) when a declared name is not there as text or a file does not parse, and
     gives no verdict on the places it could read. As built (task 29.3):
     `scripts/rename-catalogue.sh <owner>/<repository> <registry namespace> [root]` and
     the list `records-and-fixtures.yaml` (13 entries: eleven records, among them the
     published claims under `triage/vex/` and the revocation record, then the shell
     suites under `scripts/` and their recorded inputs). It reads each tracked file's
     bytes once against one compiled pattern, the longer text first, so what one
     replacement wrote is never read as another name. Five things were decided in
     building, each for a fault seen. The address of the repository's pages
     (`<owner>.github.io/<repository>`) is a fifth spelling. A root with an uncommitted
     change in a tracked file is refused, so `git restore .` takes any run back whole: the
     command rewrites the file it reads the former names from, and a run that stopped
     halfway could not have been finished. A name it cannot write safely is refused
     before anything is written (another registry host, a namespace path of one part, a
     tag): `ghcr.io/globex/hardened:1.0` had turned an image line into
     `ghcr.io/globex/hardened:1.0/alpha` with exit 0. A name that stays is no former
     name, and where the namespace lies under the repository's name
     (`ghcr.io/<owner>/<repository>/...`, GitHub's usual shape) each place keeps its own
     name. The code owners file is never written, because a team's handle has the shape
     of a repository. A former name left behind is looked for in the same pass in a loose
     form: the name's parts joined by percent-escapes or by characters that are no name
     characters, letters in any case. The drill (pull request 609) added a sixth: a
     record of what was published under the former name is never written. The command
     had pointed the 12 statements under `triage/vex/`, the one entry of
     `triage/revocations.yaml` and the one entry of the policy file's removed list at
     the new namespace, and `lint-vex-append.sh` and `lint-removed.sh` refused them. The
     first two stand on the list now; the third stands in the file the command must
     write, so the command itself leaves the `repository` of each entry under `removed`,
     found by its place in the YAML. Not taken: one value from
     which every place is rendered (GitHub, Renovate, Helm, the build tool and Go each
     read a file of their own, so each of the 54 files would need a template and a drift
     check, where two files are rendered in full today and one block in each of three
     others); and a check that takes the repository's
     name from the runner (a contributor's fork that validates its own pushes would fail
     for being a fork).
     What a copy needs outside its files follows with task group 32 (7.21 to 7.23, 7.7
     and 7.10 amended, specified 2026-12-26; step 7 of RFC 0003's proposal). GitHub
     keeps three secrets of the repository, two environments, one secret of an
     environment, one deploy key, three rulesets and five settings that no file holds.
     The secrets and the environments are declared in the file's `workflows` map, a
     workflow's `secrets`, a job's `environment` and that job's `secrets`, and
     `scripts/lint-workflow-policy.sh` holds them to the workflow files in both
     directions, as it holds a schedule or a runner. As built with task 32.2
     (2026-12-28): five declaration lines on this tree, `build.yml` two secrets,
     `renovate.yml` three, `rescan.yml`'s job `status-data` its environment and one
     secret, its job `page` its environment (the spec counted six; no job of
     `rescan.yml` reads a secret of the repository). A job with an `environment:` key
     has its secrets declared at its own entry, which is stricter than GitHub, where
     such a job reads the repository's secrets too: the file then says for each secret
     where a copy sets it. A read is taken as GitHub's runner takes it: `secrets.NAME`
     or the index form inside an expression or an `if:` value, the word and the name
     without regard to case, the expression ended at the first `}}` outside a quoted
     text; a secret named outside the jobs is held to the workflow's list. What no
     list can hold fails whatever is declared: a read that names no secret
     (`toJSON(secrets)`, a computed index, `secrets: inherit`) and an environment
     given by an expression or without a plain name. An environment's name is
     compared as written, though GitHub compares it without regard to case, and the
     lint compares the workflows with the file, not with what GitHub holds: that is
     the command's part. One command, run by a person on
     their own machine before a copy's first push, reads what GitHub holds and changes
     nothing: one line for each declared secret and environment and for each setting,
     saying held, missing or not read. It reads without a token where GitHub answers
     without one and with the person's token for the rest; a refused read is named with
     the permission GitHub's answer asks for and is never counted as held. The settings
     are fixed in the command, each tied to the criterion or register row that asks for
     it, and follow what the file declares already (`release.page`, `release.public`)
     and the committed rulesets. As built with task 32.3 (2026-12-29):
     `scripts/preflight.sh <owner>/<repository> [root]`, a shell wrapper around Python
     with the standard library and PyYAML. On this tree it prints 20 lines and a closing
     line that counts them (17 before the bypass lists of 2026-12-30). Private
     vulnerability reporting and the rulesets are taken from the record of
     `scripts/check-governance.sh`, which the command runs once, and the two switches
     from `scripts/release-policy.sh`, so nothing is compared a second time. Decided
     2026-12-30 (the owner's yes, after the review of #633) and built the same day: each
     committed ruleset's bypass list, the list of who may push past that ruleset, gets a
     line of its own. The command reads it itself, with the token, one read for each
     ruleset, since GitHub withholds the list without a token and
     `scripts/check-governance.sh` reads without one. Until then a ruleset's `ok` did
     not cover that list: a copy whose ruleset `status-data-writer` lacks the deploy
     key's entry read `ok`, and the daily rescan pushes its status data past that
     ruleset with that key. The command sends the token itself, from `GH_TOKEN` or else
     `GITHUB_TOKEN`, on the five reads GitHub refuses without one, on the read of each
     bypass list, and on no other; `gh` is not used, so the suite can stand a server of
     its own in GitHub's place and fail any request that
     is no read. It follows no redirect, refuses an address that is neither https nor
     this machine, hands the scripts it runs no token and prints no part of a token.
     Four results where the draft had three: 0 all held, 1 something missing, 2 nothing
     missing and something not read, 3 no verdict (it could not start, or it stopped on
     an error of its own, whose text it withholds). One rule holds for every declared
     environment (the default branch alone, no reviewer, no wait timer), the deploy keys
     line is printed where a committed ruleset lets a deploy key through, the names of
     secrets and environments are compared without regard to case, and the first 100
     entries of each list are read. A repository GitHub does not show without a token
     gets `not read`, in those words, on the lines read without one: the command is run
     once the repository is public. Each of these choices is a row of the track's
     deviations log. The owner's calls were the five open questions of the track's
     spec, left as drafted when #615 was merged. Not taken: a workflow started by hand
     (it can run only once the files are on `main`, and that push starts the build it
     was meant to precede);
     a test that a credential works (GitHub shows a secret's name and never its value,
     and the first run that uses a credential fails by name); and a list of the
     settings in the file (each would repeat a value declared already).
     A catalogue of one image follows with task group 33 (7.24 to 7.26, 2026-12-29). A
     case about a rule brings its own example; a case about a shipped example runs where
     that example is and says so where it is not. `scripts/one-image-copy.sh` writes two
     copies of the tree, the other definitions switched off or removed, and one job of
     `validate.yml` per copy runs on it the steps of validation's other jobs, read from
     the workflow by `scripts/one-image-checks.sh`. The steps run one after another, as
     GitHub runs them, and a form the script does not know is refused, not guessed. One
     fan-in job, `one image gate`, is the required check. Not taken: a second list of suites for the copies (it would
     fall behind the first), and frozen copies of the example definitions (they would
     stop following the real files).
     What a copy carries follows with task group 35 (7.36 to 7.42, 9.22, 9.23 and 6.80,
     specified 2026-12-30). A copy written by those two commands still says of itself
     what this catalogue says: 192 of 221 ledger rows exercised, 121 log entries, 12
     files of VEX statements, one revoked digest, one entry of the removed list, and a
     README that says it will be archived soon. Three kinds of file are told apart: the
     machine is carried and renamed; a statement about an image and an event of this
     catalogue are never carried; a record of why the machine is built as it is
     (decisions, requirements, design) is carried as written. The list of records and
     fixtures gains, for each record, what a seed does with it, and one command,
     `scripts/seed-catalogue.sh`, writes the seed into a new directory from the
     one-image copy and the rename: the log starts with one entry that names its
     source, every ledger row starts unexercised, the decisions, the revocation record
     and the removed list start empty, each list that starts empty with one example of
     an entry below it, at most two, commented out and marked as made up (the owner's
     word of 2026-12-31), the provenance mode is `required`, and the
     README and the security policy are the two this repository keeps for a seed. One
     more job of `validate.yml` writes a seed of every pull request's tree and runs
     validation's steps on it. A catalogue that stops declares its closing in the
     policy file, a date and its successor's address, and its README, its security
     policy, its status issue and its catalogue page then say both. Drafted; the
     owner's calls are the six open questions of the track's spec. Not taken: a
     second copy command beside `scripts/one-image-copy.sh` (the seed is that copy with
     its records treated, so it follows every change to the copy); deleting the
     records by hand, as the manual asks today (measured: 271 ledger errors and 156
     broken links when the folders go without their references); and a status
     "exercised in the predecessor" (a copy's secrets, rulesets and settings are new,
     and they are what a live exercise proves). As built (task 35.2): each entry of
     `records-and-fixtures.yaml` says its `kind`, `record` or `fixture`, and each
     record its `seed`: `keep`, `start-empty` or `leave-out`. 21 records (11 kept, 5
     started empty, 5 left out) and 2 fixture kinds. `conductor/` is entered by its
     parts, the exception files under `triage/accepted-risk/` are entered and left
     out, and the hand-written Go advisories are entered and kept.
     `scripts/lint-seed-treatments.sh` holds the list in validation and names a
     record in fault by its path. Not taken: a yamale schema, as four other kinds of
     file here have. With two shapes of entry yamale names a record by its place and adds
     a line from the shape that does not apply (measured: a record without a
     treatment reads `leave.0.seed: Required field missing` and `leave.0.kind:
     'record' not in ('fixture',)`), where 7.37 asks for the record's name. The
     rename command reads `path` and `reason` alone: two scratch copies renamed to
     made-up names, one with the former list and one with this one, had the same 66
     files written. As built (task 35.3, #657): the command builds the seed apart
     and moves it into place last, so the new directory is a whole seed or not
     there. Beyond the two refusals of 7.40 it refuses a new directory inside the
     root, a record to start empty that is none of the five it has an empty form
     for, a file that two entries treat differently, a refusal of the copy or the
     rename, and a root that differs from its own commit: the copy takes the
     working tree, files git does not track among them, so a seed of such a root
     would hold bytes the commit it names does not. The seed is one commit of its
     own with none of the source's objects. A link from a carried file to what is
     left out leads to the source at that commit. An entry that names no tracked
     file does nothing, so a seed of a seed is written the same way. Not taken: a
     cleanup of the new directory after a failed move (it deleted what another had
     put there in the meantime), and refusal lines of the command's own for a day
     that is none, a missing parent directory and a root that is no git
     repository, which end in the words of the tool that found them.

     The tools that decide a verdict follow with task group 37 (7.43 to 7.46, and 7.5
     amended, specified 2027-01-01). Python, jq and yq come with GitHub's machine, and
     the release job takes PyYAML from it too, past the pin this repository has. One
     script, `scripts/setup-tools.sh`, installs the pinned ones right after the
     checkout of each of the 14 jobs that run this repository's scripts on an amd64
     machine, and validation fails a job without that step. jq and yq are pinned as the
     other tools are. Python comes through uv, one pinned program that holds the
     checksum of each Python it fetches. Each job names its Ubuntu version, and a
     release and a rescan say which machine image they ran on, which names every
     program that stays unpinned. Drafted; the owner's calls are the three open
     questions of the track's spec. Not taken: `actions/setup-python` (it checks no
     checksum and takes none); an Alpine or other image of our own for the jobs (the
     Docker service, the kernel and the runner program stay unpinned under it, and it
     would be one more image to build, scan, sign and update); and pinning Docker, git,
     curl and the rest (GitHub patches them about weekly, and a stale pin is worse).
   - **Daily invariants are one convention (revision finding A5; as built, three steps)**:
     the rescan asserts everything the catalogue promises about its own state daily, each
     assertion reported by name and any failure failing the run. Decided as one step; built
     as three, for a reason the D1 correction below records: `invariants` (anonymous pull
     per repository and tag, Req 2.21; the verification proof over every tag-referenced
     digest plus the control digest, Req 2.24; the exception tiers, 6.51; the attestation
     count, 6.44), `authenticity signals` (the upstream re-check from cluster C, Req 3.10,
     and the compat clock, 4.9) and `posture invariants` (ruleset drift, private
     vulnerability reporting and no tag on a revoked digest from cluster D, Req 9.3, 9.7,
     9.9), the last placed after the day's issues and status so a governance failure never
     starves them. One convention, three report shapes, and a fork adds an invariant to the
     step whose inputs it shares. Since 2026-12-01 one more stands on its own, `removed
     repositories serve no tag` (Req 2.32): it shares no input with the others, it needs
     neither the enumeration nor a scan.

   - **As built, corrected 2026-09-08 (task 9.2)**: from 2026-09-02 to 2026-09-08 every
     nightly rebuild published every definition. Not a package-set change: build.yml
     installed cosign only in the release part, after the comparator, the runner image
     ships none, and the comparator read "cosign: command not found" as
     `attestation-unreadable`, which by design publishes (equality must be proven).
     Measured on grafana: the digest of 2026-09-08 and the one it replaced project to the
     same 654 entries. Two changes: cosign is installed before the comparator, and a tool
     missing from PATH is a refusal (exit 2, the run fails naming the tool), never a
     verdict, the same class as a local SBOM that does not parse. The 28 digests published
     in that window are real releases (scanned, signed, attested, tagged in order) and
     stay, superseded, under Decision 9's no-deletion rule; the cost was daily rescans of
     their platform manifests and one digest-only chart-pin PR per definition per night.
   - **As built, corrected 2026-09-09 (review disposition D1)**: the daily assertions are
     not one step. They are three (`invariants` for Req 2.21, 2.24, 6.44 and 6.51;
     `authenticity signals` for 3.10 and 4.9; `posture invariants` for 9.3, 9.7 and 9.9,
     placed last by tasks 13.2 and 13.3 so a governance failure never starves the day's
     issues and status), beside the standalone portability block (9.12), the smoke test
     (9.13), the expiry notice (6.10) and the status publication (6.46, 6.47). Until this
     correction each of them ran only if everything above it had succeeded, so a designed
     persistent failure (an upstream signal that moved, register M18) or a KEV feed outage
     suspended every later assertion and the status issue for as long as it lasted (review
     2026-09-09, theme 1). The rule now: every step after the scan declares its condition
     with `always()` and the outcome of the step that produces its input, refuses by name
     when that input is missing, and the four assertions inside `invariants` run
     independently and fail the step together. A validate lint holds the rule
     (`scripts/lint-rescan-steps.sh`). Order still matters for data, never for whether a
     promise is kept: a failed re-attestation withholds only its digest's document, so the
     status is still built for every definition and that digest keeps its last published
     clocks (F71, Req 6.63; until batch 2's pull request C it withheld the whole status,
     because the documents are the clocks' input), a KEV outage still withholds the tiers,
     the issue set and the status (a non-evaluation, Req 6.60), and both say so by name.
   - **As built, corrected 2026-09-09 (review disposition D2)**: the publish-on-change
     comparator (Req 2.15) read the published CycloneDX SBOM through `cosign download
     attestation`, an unverified read that any attestation under the repository could
     satisfy, while the issue lifecycle read the same document through
     `cosign verify-attestation` against the roles that attest cyclonedx (Req 6.58). The
     comparator now makes the verified read too, taking the issuer and identities from
     the policy file; no admitted identity is a refusal (exit 2), an attestation from a
     non-admitted identity is `attestation-unreadable` and publishes. Equality must be
     proven, and now by the same identities admission is.
   - **As built, corrected 2026-09-09 (review disposition D3)**: four places where nothing
     happening read as all clear. The release switches were read by yq as raw strings and
     matched against `true` and `on-change`, so `yes`, `True` or `on_change` took the
     fail-open branch; they now come through one reader, `scripts/release-policy.sh`, which
     accepts exactly the tokens the criteria name (checked against the file's own text,
     since PyYAML and mikefarah's yq disagree on `yes`) and refuses anything else, and
     validate runs its `check`. The fail-closed release gate reported a count; it now names
     each uncovered finding per platform manifest, the PR gate's shape (Req 2.13). The
     govulncheck step printed "no Go binaries found" when the tool had not installed or had
     produced no output; both now fail the step by name while the step stays non-gating
     (Req 6.13), and the execute-bit filter went, `go version -m` being the test. And
     `lint-workflow-policy.sh` passed a declared schedule absent from its workflow with a
     notice and read only `.yml` files; it now fails that drift (Req 2.14 stops silently
     otherwise) and reads both spellings (Req 7.10).
   - **As built, corrected 2026-12-18 (low finding F50 of the requirements check)**: only
     the signature uses `--recursive`. The step "sign and attest (Req 2.9)" of `build.yml`
     makes one `cosign sign --yes --recursive` on the index, and `cosign sign --recursive`
     was seen reaching the children: on 2026-11-11 the two attestation manifests of valkey
     `9-alpine3.23` each carried a `.sig` (`docs/archive/todo-until-2026-11-21.md`).
     The step's SBOM and OpenVEX attestations are explicit `cosign attest` calls per
     target instead, since what `cosign attest --recursive` would cover was never measured
     here (task 9.1 shipped this fallback without the measurement,
     `docs/archive/reviews/2026-09-09-requirements-vs-implementation-review.md`). On each
     platform manifest the step attests that manifest's SPDX SBOM, its CycloneDX SBOM and
     the OpenVEX document. On the index it attests each platform's SPDX SBOM and, once, the
     OpenVEX document. That is 4N + 1 calls for N platforms. Two of a release's
     attestations are made outside this step: the earlier step "attest each platform
     manifest's scan report (Req 2.9)" attests each manifest's scan report to it, and,
     unless the provenance mode is off, the SLSA provenance of the index and every platform
     manifest comes from `actions/attest-build-provenance` in the later step "attest
     provenance for the index and every platform manifest (Req 2.9, 2.27)", which
     `scripts/unpack-provenance.sh` then stores beside each digest. Example: the release
     of hardened-app 0.1.1, build run 49551704632 (2026-12-15, `triage/LOG.md`), covered
     linux/amd64 and linux/arm64, so the step "sign and attest" made one signature call
     and nine attestation calls. The criteria cited above have moved. Req 6.36 (in the
     heading and the compile clause) was retired on 2026-08-26 into 6.29, which names the
     index digest and every scanned platform manifest digest as products
     (`docs/archive/reviews/2026-08-25-primitives-revision-ledger.md`, row 5.11). The
     Req 2.20 cited for arm64's return, scan every platform manifest and then build every
     declared platform, is today three criteria: Req 2.1 builds every declared platform,
     Req 2.8 scans each platform manifest at release and Req 2.22 scans each one daily.
     The number 2.20 has held the signature-identity rule since 2026-08-22
     (`docs/archive/reviews/2026-08-21-cluster-a-revision-ledger.md`, rows 1.14 and A6),
     the sense in which the roles' sentence cites it. The retired 2.18 and 2.19 went into
     2.22 and 2.26 (the primitives ledger, rows 5.1 and 5.2).
7. **Statuses and clocks: every known finding carries a published status, and the clocks are read from attestations (Req 6.38 to 6.54; review F5, F4, F13 i; ADR 0003, ADR 0004; 2026-08-23; as built 2026-09-06, tasks 10.1 to 10.7)**
   - **Context**: the two-lane model published only `not_affected` and `fixed`; an accepted
     or transferred finding was invisible to anyone pulling the image, which review A had
     called out on 2026-08-04 and the v2 draft had silently decided against. The exception
     ceiling was a flat 90 days compared with whatever day the lint ran; no clock existed
     for time-to-decision or time-to-fix; the rescan opened issues and never closed them.
     Cluster A then made the published set enumerable, put one OpenVEX document on every
     digest, attested the scan reports and named the compiler's inputs (Req 6.37), which is
     what makes the statuses and clocks below derivable rather than bookkept.
   - **Options**: `affected` statements generated from the exception file, or hand-authored
     beside it, or a human-readable advisory page; re-attestation by appending with a
     consumer-side merge, or by replacing; `timestamp` as first seen or as the status-change
     time; ceilings in the policy file or hand-recorded per exception; metrics to a status
     issue, to a bot-committed file, or to a Pages dashboard.
   - **Decision**: exceptions are published as `affected`. `compile-vex.sh` emits one
     `affected` statement per unexpired exception into the single document (Req 6.38),
     with the action statement assembled from the exception's fields and its timestamp from
     a new required `decided_at` (Req 6.7, 6.11); hand-authored statuses other than
     `not_affected` and `fixed` fail the lint (Req 6.39), which also closes review A's
     `wontfix` gap; since 2026-12-01 an `under_investigation` that corrects an earlier
     claim is the one exception (finding F23). Coverage is untouched: neither `affected` nor `under_investigation` ever
     counts (Req 6.35). Re-attestation **replaces** (Req 6.43): ADR 0004 measured that with
     several OpenVEX attestations on a digest `trivy --vex oci` applies one chosen
     nondeterministically, so exactly one attestation per digest and platform manifest is an
     invariant (Req 6.44) proven daily (Req 6.45); history is Rekor plus recompute, and the
     consumer recipe is a single `verify-attestation`. The rescan attests its own scan report
     first, replacing yesterday's (Req 6.42; since 2026-12-21 only when it says something
     new, the note of that day below), so Req 6.37's inputs are complete before it
     compiles. A carried-forward statement keeps its `timestamp` as *first seen* for life and
     records changes in `last_updated` (Req 6.40); a lapsed exception re-emits
     `under_investigation` with the original timestamp and a status note (Req 6.41), so the
     decision clock restarts without losing first seen. The numbers live in the `triage`
     section of `catalogue-policy.yaml` (Req 6.49): the decision aperture, ceilings per
     severity as durations, a KEV ceiling, the warning window and, since 2026-12-21, the age
     an attested scan report is signed again at; `validate` enforces the outer
     ceiling from `decided_at` (Req 6.11), the gate enforces the tier per finding with the
     KEV feed it now fetches (Req 6.50), and the rescan re-evaluates daily because KEV
     status changes after the fact (Req 6.51). The clocks are computed from attestations and
     the enumeration (Req 6.46) and published to one status issue per UTC month plus a
     workflow artifact (Req 6.47, 6.66, 6.67; finding F72, the owner's design of 2026-12-05:
     one issue kept every fixed row for ever, #151 was 88,362 characters; a month's first
     status opens "Catalogue status YYYY-MM" from the previous status's open findings and
     closes the previous issue with a link, #151 closed as the legacy issue); badges were retired before they were built (task 10.5, Req 6.48 removed:
     the status issue is the publication), Pages later. Issues and clocks run
     over the **supported set**, the digests each definition's current `tags:` reference:
     the industry scopes its promises to version streams because a frozen digest's report
     never changes and its findings accrue by design. "Pages later" became Decision 12
     on 2026-09-09 (review D8), once the data had existed daily for three days
     (`data/cve-finding-lifecycle-vs-immutable-tags-2026-08-24.md`: Chainguard states EOL
     images "start to accrue CVEs", Bitnami moved its back catalogue to a no-updates
     namespace); superseded tag-referenced digests keep every knowledge artifact, daily
     scans, attested reports, the re-attested VEX document and the verification proof, but
     hold no issues, so the open `cve` issues and the status issue count work actually
     waiting rather than a floor that grows with every release. The rescan closes `cve` issues on evidence only
     (Req 6.52 to 6.56) and reopens the same issue when a closed finding returns
     (Req 6.57, the Dependency-Track reactivate pattern: durable identity is the hidden
     marker, history stays on one issue); close labels are graded by evidence, with
     `resolved:fixed` requiring the attested SBOMs to prove the package version bumped,
     never inferred from absence alone, and `resolved:absent` naming the scanner and
     database versions so a feed regression is labelled as what it is. It acts on derived
     state, never on judgement.
   - **Trade-offs**: `rescan.yml` gains `packages: write` and `id-token: write` (rewriting
     an `.att` manifest is a push), widening what a compromised rescan could do to
     "publish a bad attestation or move a tag"; the compensating controls are the role split
     (it cannot mint a signed digest, Req 2.23) and the daily invariants over every
     tag-referenced digest in the same run (Req 2.24, 6.45). `decided_at` is one more field
     a human writes, accepted because every alternative (git dates, LOG headings) moves
     under rebase or reordering. Rejected: hand-authored `affected` (two artifacts for one
     decision), appending with a merge recipe (the consumer's document becomes a coin flip),
     bot commits of a metrics file (violates "everything enters as a pull request"), a Pages
     dashboard now (presentation before the data exists). The daily cost is stated rather
     than implied: today's tag-referenced set is 16 digests with 24 platform manifests
     (measured 2026-08-24), so Req 6.42 is roughly 24 scans (about 35 seconds each) and 24
     keyless scan-report attestations per day (since 2026-12-21 the scans only, the note of
     that day below), each a transparency-log entry, growing with
     every release until cluster D decides tag retention; the memo records the industry's
     two poles for that decision (Chainguard's 180-day EOL grace against DHI's paid
     five-year extended support). The greenfield successor (Decision 9) resets that
     baseline: the daily set restarts at its first release, and retention becomes
     the epoch plus a go-forward policy. Fork switches: every number in the `triage` section, the
     support statement's tag set, and the `resolved:*` closing labels.
   - **As built** (tasks 10.1 to 10.7, 2026-09-02 to 2026-09-06): as decided, with these
     measured departures. The previous-statement pairing is by finding, status and
     package, because one package can carry an `affected` and an `under_investigation`
     at once and a looser key re-attested two grafana digests daily (#144). A Sigstore
     write that fails is tried again, three attempts (#145; Rekor answered "already
     exists" then 404 once in ninety writes). The `resolved:*` labels are declared in
     `catalogue-policy.yaml` `triage.resolved_labels` and read through
     `triage-policy.sh`, as the fork switch above implies. The lifecycle runs right after
     the scan, before the compiler's open-issue map, so a day's documents link only to
     issues still open; a digest with a platform manifest unscanned or scanned without
     its VEX blocks every close and gives no reopen evidence; `resolved:fixed` needs the
     scanner's own answer about the versions found (Req 6.78, since 2026-12-26: the bullet
     "As built 2026-12-26 (task 26.7" below; until then an SBOM version at or above the fix
     on the installed version's release line), and no
     fix is claimed without every examined manifest's SBOM. The first status run
     inherits the current statements' first-seen times (a rebuilt digest compiles
     fresh); from then on first seen is carried forward and never moves later, on a month's
     first run too, where a fixed row stays in its month's issue and only its first seen is
     read for a finding a digest carries again (Req 6.66 as amended 2026-12-06). There is
     no "keep closed" switch: a hand-closed issue whose finding is still reported
     reopens, because only a triage artifact retires a reported finding. Measured on
     2026-09-05 against the real supported set: 25 issues, 7 digests, 14 verified SBOMs,
     16 closes (6 `fixed` on SBOM proof, 10 `accepted`), no reopen.

   - **As built, corrected 2026-09-09 (review disposition D2)**: two reads of the day's
     evidence fell short of the criteria's word "attested". The issue lifecycle gathered
     its evidence and applied its closes and reopens right after the scan, on the run's
     own scan reports, before the re-attestation step attested them (Req 6.52 to 6.54,
     6.57); the application now runs after re-attestation and applies nothing on a day the
     re-attestation of any digest failed (its reports were not attested or, since cluster
     3.3, its previous document could not be read; since batch 2's pull request C also when
     the merge of several previous documents, the compile or the OpenVEX attest failed,
     three paths that wrote no `failed` line before and so let the day's closes through),
     naming the digests and failing by name (a digest whose scan failed needs no rule: the
     tool already treats it as unscanned and keeps its issues open). The cost is one day's lag in the compiler's open-issue map,
     read before the closes: a statement may name an issue that closes minutes later and
     learns of a reopened one tomorrow; the link is a pointer, not a status. And the
     status tool was not handed `--vex-reports`, the fence the lifecycle tool gets, so a
     digest scanned without its VEX (over-reporting) fed the clocks while the same digest
     blocked every close; both tools now read the compile reports. (Since finding F70 of
     2026-12-05 neither does: a failed compile writes no report and its digest is counted
     unscanned in the scan step, so the flag and the fence were removed.) Since finding F71
     of 2026-12-05 the status tool reads the re-attestation record (`--reattest-record`)
     before the documents: a digest whose re-attestation failed has its document not read,
     its findings keep their last published clocks, its repository writes no fix date that
     day, and the status is still built for every definition (Req 6.63).
     Since the review of that pull request (its out-of-scope finding, the owner's option A
     of 2026-12-06) a digest the re-attestation skipped, not scanned completely, is held the
     same way: no document of it is read, its findings keep their last published clocks,
     and a row last published fixed that a report of that day carries again reads
     undecided, as for a failed digest (Req 6.64; before, every finding of its other
     reports read undecided, the decided ones included).
     Since the event of 2026-12-11 (rescan run 48740732431, the owner's option A of that
     day) a row held this way says so: it carries the day its clocks were last computed,
     kept on each further day it is held, and the reason, and the status issue and the
     page draw both after the row's status, beside the mark a row read from a report alone
     already carried in the data (Req 6.63, 6.64 as amended; task 24.2). Before, only the
     digest line said "not re-attested today" and the rows read as that day's: under the
     13.1.11 digest grafana's card showed the fifteen findings computed on 13.1.7 the day
     before.
   - **As built, corrected 2026-12-18 (task 26.3, track per-digest-lifecycle_20261218)**:
     the hold above was catalogue-wide, and the measurement found it holding evidence no
     failure had touched. Over the 125 rescans since it was built (#189) it fired twice,
     both in run 48740732431 on 2026-12-11, each time on one action, the close of #460;
     in attempt 1 the one supported digest that failed was grafana's, at its OpenVEX
     attestation, so every report the close cites was attested, and the close still
     waited 11 h 40 min. A close is a claim over every supported digest (Req 6.52, 6.53;
     #460's comment cites all seven), so at a hundred images a rule that needs every
     supported report attested on the same day would hold every close on most days. The
     owner's answers of 2026-12-18, after the second scalability council: 1 C, the latest
     attested report as each platform manifest's evidence; 2 no earlier report for a
     digest not scanned completely; 3 the size of a close comment as task 26.4. The rule
     now: the decision (step `lifecycle`) runs after the re-attestation and reads its
     record itself (`cmd/rescan-lifecycle --reattest-record`, through
     `inputs.LoadReattestRecord`, which refuses a line cut off by file and line; without
     the record the tool refuses to run and writes no action). Before it, for each supported digest whose re-attestation
     failed at `definition unreadable` or `scan report attestation`, the step
     `lifecycle_earlier` (`scripts/read-earlier-reports.sh`) reads the scan report
     attested earlier to each of its platform manifests, only through
     `cosign verify-attestation --type vuln --offline` against the policy's role
     identities (Req 6.58; offline, no call to the transparency log, measured
     2026-12-18), and names a manifest with none in a warning. That report is the
     manifest's evidence on a finding (`--earlier`) only where it agrees with the day's
     scan on that finding (absent, reported, or suppressed with the same kind and source,
     compared both ways) and, for a close, its vulnerability database was updated on or
     after the day the finding's issue was filed (gh's `createdAt`, which step
     `lifecycle_evidence` now asks for; an unknown filing time counts no earlier report).
     Where it does not count, that finding's issue is held, kept open or its reopen
     waiting, named in the `held` list of `actions.json` and in one
     `::error::issue lifecycle: #<n> (<id>) held: <reason>` line each; every other action
     of the day is decided and applied, and a close that counted an earlier report names
     it in its comment (the manifest, the time its signed record was made, the scanner
     and database versions). A failure at the OpenVEX document (`previous document
     unreadable`, `previous documents merge`, `compile`, `openvex attestation`) holds
     nothing, the scan reports having been attested before it, and neither does a
     failure of a digest that is not supported. The apply step reads no record and
     withholds nothing: it runs only when the decision succeeded and applies what was
     decided; on such a day the run is red all the same, the re-attestation step naming
     the digests. A digest not scanned completely still
     keeps every open issue open, as before, and (FR-4b, the owner's word of 2026-12-18 on
     #567) a sighting in its reports, none of them attested since the re-attestation skips
     such a digest whole, reopens nothing unless the report attested earlier to that
     manifest agrees; until then the partial scan's unattested report reopened. No criterion is reworded: the evidence stays
     an attested scan report, and the day's unattested scan can only keep a close, never
     make one. The evidence: `data/per-digest-lifecycle-2026-12-18.md`, the measurement,
     the offline read and a drill on the catalogue's live attested data, read only (a
     failed grafana digest with its earlier reports decides the same closes as an attested
     one, #460 `resolved:accepted` in the drill's copy of the issue list, where #460 was
     set open; without them only #460 is held); the suites `triage/rescan/lifecycle_test.go`
     and `scripts/read-earlier-reports_test.sh`; and rule R6 of `lint-rescan-reads.sh`,
     cases 65, 65b, 65c and 65d, whose part that ran the apply step's jq read of the record
     (cases 65 to 79) is retired, held now by the Go tests
     `TestLoadReattestRecord_RefusesALineCutOff` and
     `TestRescanLifecycle_ReadsTheRecordAndTheEarlierReports`.
   - **As built, amended 2026-12-21 (task 26.2, track attest-on-change_20261218)**: the
     rescan signed every tag-referenced platform manifest's scan report again on every run,
     mostly to say the same. Measured over 16 scheduled rescans, 2026-12-05 to 2026-12-20
     (`data/attest-on-change-2026-12-21.md`): the findings of an unchanged supported digest
     were those of the rescan before in 52 of 61 comparisons, and the attest step, OpenVEX
     included, took 10.6 of 29.2 minutes on average. The owner's answer C of 2026-12-21, now
     Req 6.42: a report is signed again when its findings change or when the signed one is as
     old as `triage.report_max_age` (7 days); a newer scanner or database version alone is no
     change, since with it nearly every report would be signed every day. `reattest.sh` reads
     the attested report once (about 2.6 s, no retry), through `cosign verify-attestation
     --type vuln --offline` against the policy's role identities (Req 6.58), and
     `compare-scan-reports.sh` compares the findings whole, reported and suppressed, and then
     the age in UTC days. Any doubt signs: no readable report, more than one, a scan time
     that cannot be trusted, a comparison that failed. `0d` signs on every rescan. Every
     manifest is still scanned daily, and a kept report is recorded as re-checked:
     `reports_kept` in `reattest.jsonl`, in the status data per supported digest and in the
     run's summary. The gain is some minutes and mainly fewer writes to the transparency log,
     the calls that failed on 2026-12-11. The price is that the attested report can be up to
     about a week old, with that scan's scanner and database versions (Req 6.55). The
     lifecycle still decides on the day's scan, whose findings a kept report has. For a
     failed or skipped digest the earlier attested report can now be that old too; for a
     failed one the bound on a close (the report's database at least as new as the day the
     issue was filed) then holds the close until the digest's re-attestation succeeds again,
     and a skipped one's closes stay held by the partial scan, as before.
   - **As built, amended 2026-12-23 (task 26.4, track close-comment-size_20261223; Req 6.52,
     6.53, 6.57, 6.72)**: a close or reopen comment stays short, and is posted after its
     evidence is committed. The comment held every digest and artifact it rests on, so with
     one finding in every image it would pass the 65,536 characters GitHub documents at about
     95 to 160 images, and that close would fail every day. Now `cmd/rescan-lifecycle` writes
     the whole evidence of each close and reopen to `evidence/<issue number>.json` in the
     status data; the job `status-data` commits it with the rest and hands on the commit; the
     job `lifecycle-apply` runs `scripts/lifecycle-apply.sh`, which posts the comment and then
     sets the labels. The comment holds the reason, the number of digests examined, the
     scanner and database versions, at most `triage.comment_evidence_lines` lines (10) of at
     most 400 characters, how many were left out, the label, a link to the file at that commit
     and its SHA-256. In the test with 1,000 digests the largest of three comments is 4,362
     characters, where the old code wrote 13.5 million; the evidence file of a close with 1,000
     images is about 1 MB, 256 KB gzip'd. Which issues close or reopen, and with which label,
     does not change. One failed `gh` call is named and the others are still applied, the job
     red; before, it stopped the step and every later action. The job is its own, so the one
     with the deploy key cannot write issues and this one cannot push. The price: a day without
     a status commit applies no close, reopen or label change; each is named and the next run
     decides again. Not taken: applying before the commit, since the comment would link a
     commit that does not exist yet and may never; and a short comment only when the long one
     does not fit, which is two shapes to test and read, the short one first seen on the day
     it is needed. The tests: `triage/rescan/lifecycle_test.go`,
     `scripts/lifecycle-apply_test.sh`, and rule R6 of `lint-rescan-reads.sh`, parts (k) to (q).
   - **As built, 2026-12-27 (task 30.3, track notice-and-release-names_20261226; Req 6.75,
     6.56)**: the row "Affected images" of a new cve issue names the release too,
     `ghcr.io/mm-weber/dhc/grafana:13.1.11-alpine3.23`. Built and tested, not yet run on main.
     `ParseReleases` reads the day's enumeration and gives each platform manifest of a supported
     digest the full release tags of that digest, those no other tag of the repository continues;
     a tag its definition no longer lists counts too, since the digest still carries it. A digest
     with floating tags alone is named by its bare repository. The title, `Issue.Images` and the
     grade of a close do not change. The second row keeps its label and counts entries.
     `rescan-report` needs `--enumeration`: a missing or malformed file, or a scanned image it
     does not hold, ends it by name with no issue printed, because a row that silently lacks a
     release would read as complete. The price is a day without new issues. Entries are longer
     than names: with a tag of 18 characters 928 of a repository of 43 characters fit whole (913
     of 44), and 1,000 give `73 of 1000`. The passage below describes the row before this change
     in its points (1) and (2) and in its measures; the rest holds.
   - **As built, 2026-12-25 (task 26.6, track issue-body-size_20261225; Req 6.3, 6.56, 6.75,
     6.76)**: the body of a new cve issue stays within GitHub's limit, and one refused issue no
     longer stops the others. Built and tested, not yet run on main. Before, `renderIssue` wrote
     every platform manifest into the row "Affected images", a repository and a digest of 64
     characters each, so one finding in every image passed the 65,536 characters GitHub
     documents at about 285 images. And the step "file new-CVE issues" handed each body to `gh`
     as one argument, in a loop under `set -e`: the first issue that failed ended the step, the
     later ones were not filed, and the next day was the same. Five points. (1) The row names each affected
     repository once, sorted, without tag or digest. The lifecycle reads nothing else from it:
     `imageRepo` drops the tag or digest of each entry at once. `Issue.Images` in the reporter's
     JSON keeps the platform manifests, because the Grype step scans them. (2) The whole body is
     held to `IssueBodyBudget`, 60,000 bytes, a constant in `report.go`. `Inputs.BodyBudget`
     lowers it for a test, and zero means the constant, so no caller builds an unbounded body by
     leaving it out. It is no policy key: it follows GitHub's limit and is no choice of a
     catalogue. Bytes, since a body never holds more characters than bytes; the 5,536 below
     GitHub's number are room for `RefreshIssueBody`, which adds 21 bytes at most (the KEV cell
     from `no` to `yes (listed <date>)`). Names that do not fit are left out from the end, and a
     second row, `| Images left out | <left out> of <all> |`, follows the first, only then. If
     the body is over the budget with no name at all, the first row is empty, the second reads
     `<all> of <all>`, and the body is handed on; point 4 covers a refusal. (3) `ParseCVEIssue`
     reads the second row into the issue; its reading of the first row and of the package lines
     does not change. An issue with a cut list that closes on absence is graded `resolved:absent`,
     whatever the SBOMs say. That check comes first on purpose: a cut row with no name would
     otherwise be graded on every image's SBOM, the defect of #325; for such an issue no SBOM is
     read. Its first evidence line says why, with the count. Every evidence file of a cut issue,
     a covered close's and a reopen's too, carries `filed_against_left_out` and
     `filed_against_total`, two keys absent from every other file, so the schema version stays 1.
     A close on coverage is not graded on the list, and its label and comment are unchanged. A body filed before this change has no second row
     and is graded as before. (4) `scripts/file-cve-issues.sh <issues.json> <aperture>`, with a
     suite and a stub `gh`, files the set: the labels as today, each body by `--body-file`, an
     issue that fails named by its finding's id in an `::error::` line, the others still filed,
     `filed=N` and `failed=N` on stdout, exit 1 if any failed, exit 2 for a set it cannot read
     or a wrong call. The step keeps that exit code until its counts are handed on to the
     summary step; rule R12 of `lint-rescan-reads.sh` holds that. A finding not filed has no
     marker on GitHub, so the dedup of 6.65 counts it as new on a later rescan, and nothing is
     filed twice. (5) The digests are not lost: every platform manifest's
     attested scan report names its digest, and the status data lists the supported digests an
     open finding is on, committed daily since 2026-12-22. Measured on generated data
     with this code: one finding in 1,000 images, two manifests each and
     names of 23 characters, gives a body of 46,596 characters (46,600 bytes) where the code before wrote 236,596;
     1,291 such names fit in 59,986 bytes; at 1,500 the row names 1,290, the second row reads
     `210 of 1500` and the body is 59,974 bytes; one existing test changed its expectation
     (`TestBuildIssues_BodyHasMarkerAndRequiredSections`). In reserve and not built: the body
     carries only its run's number, and the grader reads the repositories from that run's commit
     on the status branch, whose message names the run (`status: <time>, run <id>`); its trigger
     is a catalogue nearing 1,400 images, where names alone pass GitHub's number under one
     finding. Not taken, each with its reason: grading every close over every image's SBOM, which
     is the defect of #325 (a package bumped elsewhere proves nothing about the images an issue
     was filed against); reading superseded digests, since a rebuild reuses its tags, the old
     digest loses its tag and is no longer enumerated; and shortening the digests, since a hash
     does not compress and a cut one names nothing. The tests are in `triage/rescan/report_test.go`,
     `triage/rescan/lifecycle_test.go` and `scripts/file-cve-issues_test.sh`, named slice by
     slice in the track's plan.
   - **As built 2026-12-26 (task 26.7, track fix-line_20261226; Req 6.56, 6.78)**:
     what shows a fix when a close is graded, called the control check. Until then `bumpedTo` in
     `triage/rescan/lifecycle.go` picked one fix for the whole issue, the recorded fix sharing the
     longest run of leading numbers with the version recorded at filing (`fixForLine`), and held
     every version found to it, comparing runs of digits (`compareVersions`). An issue records one
     installed version per package, the first the reporter saw (`Aggregate` in `report.go`), and its
     images hold several, so that choice erred both ways. Recorded v1.27.4, fixed in 1.26.12 and
     1.27.5: an image at go1.26.12 read "still go1.26.12" and the close was `resolved:absent`.
     Recorded v1.26.11, same fixes: go1.27.4 counted as bumped, being above 1.26.12, and the close was
     `resolved:fixed`. Now those three functions are gone, nothing in the module orders
     two versions any more, and the scanner is asked. In nine points. (1) Two passes over one pure
     function. `Lifecycle` returns, beside its actions, the documents its closes on absence want
     asked (`Checks`), and takes the answers as an input (`Control`). The rescan runs the command
     once to write the documents, a script asks the scanner, and the decision step runs the command
     again with the answers. A close whose document has no answer is held. (2) One document per issue
     and platform manifest, CycloneDX 1.5, written by the module with fixed key order: the SBOM's
     `operating-system` entry if it has one; for each recorded package that has a recorded installed
     version, every component of that SBOM named like it and carrying a package URL whose version is
     in a form read (point 3), as the SBOM writes it but for a `+` in the version, always asked as `%2B`; and for each component named like it
     that carries a package URL, read or not, its control, the same package URL with the recorded
     version in place of its own. `bom-ref` is the package URL, each package URL appears once, and an
     answer is read by `PkgIdentifier.BOMRef`, never by the package URL the scanner echoes, which it
     rewrites. The one spelling of `+` matters: of two components that are the same package and
     version in two spellings the scanner answers for one, so a control written with `+` beside the
     same version written `%2B` in the SBOM would have read as fixed (syft writes `%2B`: 8 of 757
     package URLs of ten SBOMs). An apk component also carries `aquasecurity:trivy:SrcName`, the `upstream` qualifier
     of its package URL or else its name, and `aquasecurity:trivy:SrcVersion`, its version. (3) The
     forms read, in `readableVersion`, decided by the package URL's type and compared by pattern,
     never by order: `pkg:golang/stdlib` as `1.27.4` or `1.27`; any other `pkg:golang/` as `v1.2.3`
     with a pre-release or build part; `pkg:apk/` as `3.5.7-r1`, `9.3_p2-r0`, `1.1.1w-r1`; `pkg:npm/`
     as `4.17.21` with a pre-release or build part. Any other type, any other spelling and a
     component without a package URL are `not read`: not handed to the scanner, and the package shows
     nothing. The control needs no such guard: its silence is the safe side. (4) The script
     `scripts/control-check.sh` runs `trivy-env-check.sh`, records `trivy version --format json`,
     then asks `triage/control-pairs.cdx.json` and compares the answer with the `dhc:control:expect`
     property each of its components carries (`reported CVE-…` or `silent CVE-…`): one affected and
     one fixed version per form, with spellings beside them. Only then it asks each document: `trivy
     sbom --skip-db-update --offline-scan --config "" --ignore-policy "" --ignorefile "" --format
     json`, no `--vex`, no `--severity`. It writes each answer beside its document and exits 1 when
     the pairs fail (no document is asked) or a document gets no answer (the others are still asked).
     (5) The grade. A recorded package is `fixed` when in every document the scanner reports the
     issue's id on every control and on no occurrence, and every occurrence was asked; `removed` when
     no SBOM of the issue's manifests names it; otherwise `not shown`. One package not shown and the
     close is `resolved:absent`; else one fixed and it is `resolved:fixed`; else `resolved:removed`,
     as today. (6) Held, not graded. No answer for a wanted document, an answer file that is not the
     scanner's answer to a CycloneDX document, a document on disk that differs from the one the
     decision wants, or a check that ran with another scanner version or database date than the run's
     `scanner.json`: the issue stays open, is listed in `held` with its reason, gets its `::error::`
     line, and the next run decides. A closed issue's label is never graded again, so grading a
     failed check `resolved:absent` would mislabel a repaired image for good. Reopens, covered closes
     and closes graded without the scanner are not held by it. (7) The evidence file,
     `schema_version` 2. Under `sbom`: `checks`, one entry per manifest with `manifest`, `asked_at`
     and `document`, the document as asked; and per package `shown` (`fixed`, `removed`, `not shown`,
     `not asked`), `controls` (manifest, purl, `answer`, and for a reported one `severity` and
     `fixed_now`) and `found` (manifest, version, purl, `answer`, the same two keys); `answer` is
     `reported`, `not reported`, `not read` or `not asked`. The `bumped` key is gone. No program reads
     the file's content (`lifecycle-apply.sh` reads path and checksum); people read it with the
     manual's `jq` recipe, which holds the repeat too: save `.sbom.checks[n].document` to a file and run
     the command of point 4 on it. The repeat asks the same question; its answer is that of the
     reader's database, since the pipeline keeps no database of a past day, and the file names the
     run's scanner version and database date. (8) The package line of the comment says its verdict
     before its list, as Req 6.72 asks: "the scanner still reports CVE-… on it (HIGH, fixed in
     1.26.12, 1.27.5) and on no version found now: go1.27.5 (sha256:…)"; "no fix shown: the scanner
     still reports CVE-… on go1.26.11 (sha256:…; HIGH, fixed in …)"; "no fix shown: the scanner is
     not known to read go1.28rc1 (sha256:…)"; "no fix shown: the scanner no longer reports CVE-… on
     that version itself, so its silence shows nothing on go1.27.6 (sha256:…)". (9) Unchanged: a cut
     list, an issue with no supported digest, an issue recording no package, a manifest without a
     verified SBOM and a package without a recorded installed version are graded as today, without
     the scanner; `resolved:removed`; every covered close and every reopen. An issue recording no fix
     is asked like any other, where before any differing version counted. The module still requires
     nothing: the document is written and the answer read with the standard library. Measured on
     2026-12-26 with Trivy 0.77.0 and its database of 2026-12-26T07:15:28Z, on generated documents in
     a scratch prototype before the code was written. The scanner takes name and version from the
     package URL; a component without one is silent. A fixed version has no witness (`stdlib` 1.27.5:
     no finding at all). Silent with a warning: `go1.27.4`, `(devel)`, `V0.38.1`, npm's `v4.17.20`;
     silent without one: apk's `garbage`. Misread in silence: CVE-2026-33818, fixed in 1.27.0-rc.3,
     is not reported on `1.27rc1`, which precedes it, and is on `1.27.0-rc.1`. apk: `libcrypto3`
     3.1.3-r0 is reported for CVE-2023-5363 on Alpine 3.18.3 only with the operating-system entry and
     `SrcName` `openssl`. Every severity: CVE-2023-49295 is reported as MEDIUM. Eight cases through
     the prototype and the real scanner gave the grades expected, and the script's four paths
     (answered, a pair wrong, a malformed document, no database) gave exit 0, 1, 1, 1; one document
     takes about 70 ms. The built command and script were then run on the ten SBOMs of the manifests
     #550 names, with the bodies of #547 and #550, the day's scan reports made silent by hand: both
     closes `resolved:absent` on the images as they are, #550 `resolved:fixed` with Go's versions
     raised in the SBOMs, and #550 held with one answer taken away. No rescan has run it yet. Limits. A version in a form not read, and a finding the scanner has dropped
     for the recorded version, close `resolved:absent` though the image may be repaired. The forms
     were measured on one scanner version; the pairs document catches a scanner that stops reading
     one of its spellings, not every change. The check does not say that an image changed: where the
     images of one issue held different versions and the database later stops listing one of them,
     that image's unchanged version is not reported beside a control that still is. What the evidence
     states is still true; a record of every version a finding was reported on would close it and is
     the track's open question. Not taken: comparing versions by a stricter rule, the first draft (on
     a made-up grid over Go's vulnerability database it still showed 304 affected module versions of
     367,460 pairs as bumped, all in 11 advisories that name a version affected again above a fix,
     and it read fixes written at filing and never refreshed); the digests an old issue names, the
     status data of the run before and the earlier attested reports as evidence that an image
     changed, since each knows one instant or one run and a row that turned fixed keeps no digest;
     the scanner's warnings as the guard for unread versions, since apk gives none; one document per
     package, since an apk answer needs each image's operating-system entry. The slices and their
     expected values are in the track's plan.
   - **As built 2026-12-27 (task 26.9, track seen-versions_20261226; Req 6.79)**:
     the versions a finding was reported on, kept while its cve issue is open. It closes the limit
     the bullet above ends on, by option B of that track's open question, which the owner approved
     on 2026-12-26. The gap: an
     issue records one version per package, its images hold several, and a version the database
     stops listing reads as silent beside a control that is still reported. Real, asked on
     2026-12-27 (Trivy 0.77.0, database of 2026-12-27T07:16:26Z): #550 (CVE-2026-97053) records
     `stdlib` v1.27.4, grafana's two manifests hold go1.26.11 and go1.27.3, both reported. Made up
     from there: grafana raises go1.27.3 to go1.27.5, keeps go1.26.11, the database stops listing
     go1.26.11, and the close reads `resolved:fixed`. In eight points. (1) The record is one file,
     `seen-versions.json`, beside the status data on the status branch and not named by its index:
     `schema_version` 1, `reports_at` (the latest scan report the run read, UTC to the second) and
     `entries`, one per open cve issue, by issue number, each with `issue`, `id`, `since`,
     `complete`, `asked` (the `reports_at` of the latest run that asked in full, left out where
     there is none) and `versions`, and each version with `purl`, `first` and `last`. A package URL
     is spelled as the control document asks it (`askedPURL`). The close finds a version on record
     by the text before the first `?` or `#`, so a rebuild on a newer base, which changes `distro=`
     and keeps the version, is not read as another version; nothing is ordered. (2) The daily
     question. For every open issue, also one that waits for another image's scan, the planning run
     writes the documents its close would be graded on, the same bytes under the same names, and `scripts/control-check.sh`,
     unchanged, asks them with the day's closes. The decision adds to the issue's entry each package
     URL of a found occurrence on which the answer reports the finding, with the answer's time. An
     answer that does not belong to its document adds nothing. (3) Why not a field of the status
     data's rows, the candidate: a month's first run drops the rows that read fixed (Req 6.66), and
     an issue over several repositories closes later. On the real data of 2026-12-26 a rollover
     leaves 9 of 57 rows and 1 of the 5 rows of CVE-2026-97048, whose issue #548 is open. And a row
     is built from scan reports, which spell `pkg:golang/stdlib@v1.26.4` what an SBOM spells
     `pkg:golang/stdlib@1.26.11`; the scanner echoes each as asked, so a trimming rule would be
     needed, and one that misses a spelling fails open. (4) An entry begins at the first decision
     that sees the issue open without one and ends at the first that sees it closed. It is complete
     only where that run read the record of the run before and the issue was filed after that
     record's `reports_at`: a new issue from its second day; not an issue open before the record
     existed, and not a reopened one, whose earlier open time is not on the new entry. It stays
     complete only while no more than 60 hours (`askedGap`) lie between two runs that asked in full,
     counted from the filing: every supported digest of the issue's images examined, every SBOM at
     hand, no document without its answer. One daily run may be missed, two in a row may not; an
     entry that lost `complete` never gets it back. (5) The
     grade, in `controlGrade`, after its reasons of today and before `fixed`: a found occurrence
     asked, not reported and on the entry shows no fix ("no fix shown: the scanner reported CVE-…
     on a version found now and no longer lists it: go1.26.11 (sha256:…; reported until
     2026-12-20)"); then an entry that is not complete shows none ("no fix shown: the versions
     CVE-… was reported on are on record since 2026-12-27 only and this issue was filed 2026-12-16,
     so a version reported before and no longer listed would not be seen", or after a gap "the
     record … is complete until 2026-12-28 only, after that the scanner was not asked about every
     image of this issue for more than two days, …"), the owner's question 1. `removed` and every close graded without the scanner are as today. (6) Held. The
     record of the run before was not handed over, or the file is no record: every close of which
     a recorded package would otherwise read fixed is held with its `::error::` line, and nothing
     is written over the file, which the status step carries until it is put back from the
     branch's last good commit or removed, as a damaged status file is today. No file on a fetched
     branch is a first run: a record begins, no entry complete, nothing held. (7) The evidence
     file, `schema_version` 3: `sbom.record` with `since`, `complete`, `asked` and the number of
     `versions`, as the entry stood before the day's asking, and `reported_until` on a found occurrence that is on record and not reported.
     (8) The workflow. The status branch is fetched in a step of its own, `status_store`, before
     step `lifecycle`; step `status_previous` takes the store's word from it
     and hands it on, so its readers stay; step `lifecycle` passes `--seen-previous` when the fetch
     said `present` or `absent` and writes `--seen-out` into the status data folder; step `status`
     copies the fetched record on a day the decision wrote none, since a commit holds exactly the
     folder's files. Rule R6 of `scripts/lint-rescan-reads.sh` holds the fetch's three exact lines
     in the new step and asks of `status_previous` that it fetches no more; a rule R14 holds the
     record's path. Measured on 2026-12-27: ten documents on the ten SBOMs of the manifests #550
     names in 718 ms, five entries with 14 versions in 2,933 bytes; a prototype of points 1 to 7
     (172 new lines, three files changed) on grafana's two real SBOMs with the real scanner gave,
     on a made-up second day, `resolved:fixed` for CVE-2026-97050 without an entry for go1.26.11
     and `resolved:absent` with one. The command as built, with `scripts/control-check.sh`, gave the
     same on three made-up days (LOG, 2026-12-27). The workflow is held by the lint and has not run.
     Limits. Nothing is asked on the day a finding first appears, the decision running before the
     issue is filed. A single day with a red control step, a digest not examined or no commit is
     missing from the record, and the entry does not say so. A close on coverage reads neither the
     scanner's answers nor the record: with a `fixed` statement on one image it reads
     `resolved:fixed` while another still holds a version listed no more. An image or a package the
     issue does not name is not asked. A version in a form not read is not asked, and the run counts
     as full.
     The record is kept per issue and package URL: it names a version and never says that an image
     is unchanged. A version reported once by mistake stays on record. A version replaced after
     the scanner stopped listing it still reads `resolved:fixed`, the owner's question 2. Not
     taken: the versions in the issue body (rewritten by task 30.3, held to 60,000 bytes, editable
     by hand); each recorded version as a further control (it would show no fix for an image
     repaired before the database dropped its old version); the entries of closed issues kept, so
     that a reopened issue could read fixed again (the file would only grow); superseded digests
     asked (harmless, and 35 tags more to fetch each day). The slices and their expected values
     are in the track's plan.
   - **As built, corrected 2026-09-09 (review disposition D5)**: seven criteria said
     something other than what the code does, and the code was right; their texts now say
     it (requirements.md, the 2026-09-09 line of its introduction). Req 6.37 names the open
     cve issue map as the compiler's fifth input (a statement's tracking link is live GitHub
     state, task 10.3's promise). Req 6.27 is scoped to accepted-risk suppressions, the lane
     whose report carries a binary column. Req 6.15 admits the structural basis a claim may
     rest on (the shipped entrypoint and the component it never starts), the basis of the
     catalogue's one such statement (CVE-2026-42151), beside the reachability basis that
     cites govulncheck (since 2026-12-10 three bases, absence, call sites and structure,
     finding F67); either way the LOG entry names its evidence, and the anchor lint
     holds the citation. Req 6.14 and 6.22 stay as written: their subject is THE Triage
     Process, and criteria with that subject are held by the maintainer at review, the
     shape, citation and scope of a statement being what CI holds (lint-vex-product,
     lint-log-anchors, compile-vex); nothing in CI compares a govulncheck result to a
     statement or checks that a superseded statement was retained, and the criteria do not
     ask it to (6.22's half changed on 2026-12-01: `lint-vex-append.sh` holds that a
     published claim stays whole and that a new one is later, finding F23). Req 5.2 says the published images are installed (a definition change is
     exercised after its release, through the chart-pin bump, Req 5.6); Req 5.5 and 5.8 say
     the probe is the chart's declaration standing for every definition it deploys (task
     14.3). Req 6.1 names Trivy as the authoritative consumer, the coupling Decision 10
     stated, and `triage-policy.sh` refuses a policy file marking another consumer
     authoritative until a gate adapter exists. Two criteria kept their text and gained a
     mechanism: Req 1.4 has `scripts/lint-accounts.sh` in validate (nothing read a
     definition's accounts block before), and Req 2.4's registry half has the inverse
     visibility probe, `check-visibility.sh` failing on any catalogue tag served anonymously
     while public release is disabled; its source half is the owner's setting (M15).
   - **As built, corrected 2026-09-09 (review disposition D7)**: the support statement
     was declared and read by nothing, decoration by the aperture lesson's own standard.
     It is kept, since Req 6.49 asks for it, and given its reader and its publication:
     `triage-policy.sh support` refuses a statement missing either sentence, and the
     status issue's opening paragraph quotes both verbatim (`--support` on the status
     tool, the sentences carried in the fenced JSON as `support`), so the statement and
     the clocks it scopes cannot disagree. The `test/` module runs `go test ./...`
     rather than a hand-kept package list, and validate's suite completeness check runs
     both ways (a script without a suite, a suite without a live `run:` line);
     `render-chart.sh` got the suite it lacked, a stub helm recording its argv.
   - **As built, 2026-12-02 (finding F22 of the requirements check, cluster 3.9)**: Req
     6.14 stays held by the maintainer at review, as above; what changed is the evidence in
     front of that review. The LOG entry behind every `vulnerable_code_not_in_execute_path`
     statement names its evidence kind, `govulncheck` (every function the advisory lists
     absent from the shipped binary in the report of Req 6.13; worded as govulncheck's
     levels until task 23.6), `callers` (since task 23.6: a present function and every
     call into it, with the code that holds the call and why it never runs, Req 6.14),
     `function-table` (the binary's own tables, pclntab, symbol table or disassembly,
     read with a named instrument; since task 23.6 kept for the five entries that use it
     and for a hand reading of a binary the step cannot read, not the kind for a new
     statement on a binary the report measures) or `structural` (the shipped entrypoint
     never starts the affected component, Req 6.15), and
     `lint-log-anchors.sh` refuses such a statement without one; where an entry names an
     instrument and a structural basis, the kind is the instrument. The govulncheck JSON
     per binary is uploaded with the PR scan reports (`gv/` in `scan-<image>`, with the report), so
     it outlives the run. For example, the statement on CVE-2026-100349 reads as
     `function-table`: its entry measured the server's pclntab with `debug/gosym`, and
     govulncheck had no report for the CVE. CI still compares no govulncheck result to a
     statement: on a stripped binary govulncheck reports every known symbol (measured
     2026-10-13), so a mechanical comparison would refuse correct statements. The lint
     holds that a kind is named, the reviewer that the measurement holds.
   - **Specified 2026-12-10 (low finding F67, task group 23, conductor track
     go-function-presence_20261210)**: Req 6.14 carries the caller clause, the owner's
     decision of that day: a present function forbids the statement unless the LOG entry
     shows every call into it in code the image's entrypoint never runs. It stays held by
     the maintainer at review. The reason given above for comparing no result with a
     statement, that on a stripped binary govulncheck reports every known symbol, is
     answered by the restore step of "Function presence" in the triage component: with the
     one symbol it needs given back, govulncheck reads a stripped binary precisely. Whether
     a machine compares each statement with the report is put again once the report has run
     on real pull requests (the track's open question 3).
8. **Upstream trust: quarantine, declared authenticity, tracked charts (Req 1.3, 1.10 to 1.12, 3.5, 3.7 to 3.12, 4.5, 4.8, 4.9; review F2, F10, F8, F13 ii and iii, F12 d; ADR 0002 amendment; 2026-08-25; as built 2026-09-07, tasks 11.1 to 11.5)**
   - **Context**: from-source patch bumps automerged while their checksum was recomputed
     from whatever upstream served at that instant, so an adversary publishing a
     malicious release also chose whether a human read the diff (F2); grafana's
     authenticity anchor was a `.sha256` sidecar on the same origin as the tarball,
     presented where readers expect verification (F10); the valkey compat decision
     shipped the only stateful workload with a shell, ranked chart purity above runtime
     hardening, and upstream was never asked (F8); chart versions sat hand-pinned and
     untracked while the task 8.7 managers moved the image pins (F13 ii), and same-tag
     digest bumps of chart pins queued behind a human (F13 iii).
   - **Options**: disable automerge, or quarantine plus signal on top of it; hand-record
     authenticity per bump, or declare a class per definition and enforce it three
     times; convert grafana from-source for a real signature, or state truthfully what
     its anchor is; fork the valkey chart, or compat plus an upstream ask; track chart
     versions with a bespoke watcher, or Renovate's native helm datasource over the
     `upstream:` block chart.yaml already carries.
   - **Decision**: independence comes from age, signal and gates, each declared.
     (a) `minimumReleaseAge` of three days on every third-party version datasource
     (github-tags, github-releases, npm, pypi, helm, go, and since review F13
     golang-version, the `go` directive of the two Go modules: `go 1.26.0` in
     test/go.mod offered as 1.26.1 waits three days), the value a one-line switch
     in `renovate.json5` (Renovate reads only its own config); the docker datasource
     is exempt by name, carrying catalogue-published digests that must reach charts
     same-day and the hand-reviewed build layer. Three more exemptions are kept
     and stated in Req 3.7 (amended 2026-12-03): the e2e probe image (docker too)
     and versioned runners (github-runners, `runs-on: ubuntu-24.04`) publish no
     release timestamp, so under `timestamp-required` they would never be offered
     (the debug run of 2026-11-24 showed none for curl-multi 8.23.0); each is
     pinned by digest or version and reviewed at merge. And the fix of a
     vulnerability alert (Req 3.14) is not aged: Renovate forces its default
     `minimumReleaseAge: null` onto alert updates, and a fix that waited three
     days would leave a known hole open three days. `managers.test.mjs` pins
     which datasources wait and which are exempt, so a new datasource the
     config produces fails until it is placed on one side. Three days is npm's unpublish
     window, and the record it answers is fast-burn: ua-parser-js lived four hours,
     chalk/debug two, the tj-actions and trivy tag repointings days; renovate itself
     is the highest-privilege pin in this repository, one more reason its ecosystem
     ages. (b) Each
     definition declares `# authenticity:` beside its source: `signed-tag`
     (cert-manager), `signed-commit` (valkey, hardened-app), `cross-origin-checksum`
     (grafana); `none` and a missing marker fail lint. The refresh scripts verify the
     declared signal before writing any field: GitHub's verification statement for a
     resolved tag or commit (measured verified for cert-manager v1.21.1 and valkey
     9.1.1), and a signed tag object has to name that tag and that commit itself, per-architecture agreement of the versions-API sha256 with the
     `dl.grafana.com` sidecar for the repackage archetype (measured equal in all 20
     cases, five versions by four architectures). `verify-arch-pins.sh` re-verifies at
     PR time with the API statement included, closing the hand-feed seam; the rescan's
     invariants re-verify every declared signal daily and file a supply-chain issue on
     mismatch. (c) A helm-datasource manager tracks `upstream.version` in the three
     upstream charts' chart.yaml, moving `upstream.sha256` with it (finding F15), never automerged (a chart bump runs the e2e upgrade
     path); digest-only updates from the chart-pin managers automerge behind green
     required checks, so a same-tag rebuild reaches the deployed chart without a human
     in the loop while every tag move keeps one. (d) The valkey compat decision becomes
     structured `compat:` metadata (reason, upstream issue, review-by date) validated
     by yamale for shape, already pinned in CI, and by a validate-lint date test
     past the review-by date (yamale day() constraints are static literals, no
     dynamic today); the rescan reports lapses, and the upstream ask (an init-container image value,
     following upstream's own metrics-exporter precedent) is drafted under
     `triage/upstream/` and filed by the owner. (e) dhi.io package repositories are
     restricted to `/main` paths by lint, the redistribution memo's Q4 rule (F12 d).
   - **Trade-offs**: three days of quarantine delays every third-party version bump,
     security patches and scanner releases included; the clocks measure that cost,
     and a KEV-listed fix can be hand-bumped past the queue through the existing
     fix-forward lane (Req 6.5, CONVENTIONS). It does not catch slow-burn compromise
     (xz shipped five weeks before discovery); that residual stays with the signal
     and the behavioural gates. Signal verification trusts GitHub's verification statement rather
     than a locally managed keyring; a fork wanting local key management swaps the
     check behind the same marker. The API-versus-sidecar comparison makes the
     versions API a hard dependency of grafana bumps (it already resolves the build
     id, so no new origin). Chart-version bumps arrive as reviewable PRs that can lag
     behind upstream; never-automerged is the decided cost of running the upgrade
     path under review. Rejected: disabling automerge (a queue for one person that
     worsens the published clocks), age without signal (forfeits what both upstreams
     provide), vendoring a patched valkey chart (violates Req 4.1), a bespoke chart
     watcher (the datasource exists). Fork switches: the age value, the automerge
     update types, the per-definition class, whether compat is allowed at all, an
     entitled fork's extra dhi.io paths.
   - **As built** (tasks 11.1 to 11.5, 2026-09-04 to 2026-09-07): as decided, with these
     measured departures. A release Renovate cannot date waits rather than passes
     (`minimumReleaseAgeBehaviour: timestamp-required`, 11.1). hardened-app entered the
     `signed-commit` class through a signed v0.1.1 the owner cut on 2026-09-06 and bumped
     through Req 3.8, so the daily check asserted every definition from its first run and
     no grandfather state was built (11.2, 11.3). The daily re-verification is a rescan
     step over `scripts/check-authenticity.sh`, which files one `supply-chain` issue per
     mismatched definition under a marker and reports lapsed compat review-by dates in the
     same pass (Req 4.9). The compat block is checked twice, yamale for shape and
     `scripts/lint-compat.sh` for the clock and, since review D7, for the binding of the
     trigger to the record (a chart whose `deploys:` names a definition declaring
     `variant: compat` must carry a `compat:` block naming it, and a block must name a
     compat variant the chart deploys; before that a second compat variant could have
     shipped undecided, the block being optional in the schema); the ask was cut to the problem and the ask,
     reviewed twice (prior art; an adversarial pass that found no design reason for the
     init container to share the main image, its separation being secret isolation) and
     filed by the owner as valkey-io/valkey-helm#247 on 2026-09-07. The chart manager
     reads the chart repository from the `upstream:` block as `registryUrl`; the
     digest-only automerge rule is scoped to `ghcr.io/mm-weber/dhc/**` and ordered before
     the build-layer rule (11.4). The grafana legacy alias handler, dead since every
     definition migrated, went with the truth pass, refusal replacing migration (11.5).
   - **As built, corrected 2026-09-17 (task 11.6)**: the 2026-09-16 rescan filed six
     `supply-chain` issues (#212 to #217), one per git-sourced definition. Not a signal:
     the step exported the workflow token as `GH_TOKEN` (gh's name) while
     `github_verification` read `GITHUB_TOKEN`, so every statement was read anonymously,
     sixty an hour per address, shared with every tenant of the hosted runners. That day
     the budget was gone and the API was answering 403 to that address (the governance
     step, later in the same job, recorded "HTTP Error 403: rate limit exceeded" from its
     own reads, anonymous by design, and reported unreadable rather than filing
     anything); `curl -f` reduced the 403 to "could not be read", which the check
     recorded as a mismatch. Re-run with a token the same day, all seven signals verify.
     Two changes: the helper reads `GH_TOKEN` too, and every origin the check reads (the
     tag listing, the statement, the version statement, the sidecars) has a third
     outcome, not measured, recorded as `ok: null`, named with the origin and the HTTP
     status or transport error, failing the run without filing an issue (Req 3.13); a
     mismatch is reserved for an origin that answered. The earlier rule "a missing
     statement is a mismatch, not a pass" (suite case 4c) was half right: not a pass,
     and not a verdict either, the class of the 2026-09-08 correction above. Retries,
     the same day, on the owner's ask: every read is tried up to four times, resting
     10s, 30s and 90s (a Retry-After header sets the rest instead, capped at 120s); a
     primary rate limit (`x-ratelimit-remaining: 0`) is asked once, since its budget
     resets on the hour, and the message names when; each retry is one logged line.
     Worst case, every origin down for a whole run: about 130s per read, 21 reads.

9. **Greenfield successor: the catalogue restarts as a new repository, and this one is archived intact (review F9 re-decision, revised on PR #102's independent review; F13, cluster D retention; 2026-08-25)**
   - **Context**: clusters A to C were specified against a registry carrying ten
     multi-arch legacy tags with unsigned platform manifests, thirteen exceptions
     predating `decided_at`, three stacked OpenVEX attestations on one digest, and
     a pre-attestation stratum the superseded set would babysit daily forever. A
     first cut of this decision wiped the registry in place; the independent
     review measured that wipe-first re-privatises the packages (fresh
     personal-scope publishes default private), deadlocks the kickoff window
     (chart re-pin PRs cannot pass an e2e gate whose upgrade path installs
     just-deleted digests), and ends in a postcondition GitHub does not represent
     (findings 2.2, 2.3).
   - **Decision**: no deletion anywhere. Implementation completes in this
     repository, against its real state; the catalogue then restarts as a new
     repository (not a fork) seeded from the cleaned tree, with fresh GHCR
     packages made public on first publish and asserted daily by the visibility
     invariant (fresh packages default private, measured), a fresh issue space,
     and its first release as the epoch framing A's promise attaches to. This
     repository and its registry are archived read-only with a pointer to the
     successor: every digest, attestation, issue and LOG entry stays resolvable,
     consumers' digest pins never break, and the recorded history remains the
     worked example. The successor is the product: a forkable base whose image
     set is modular; the reference definitions, grafana's tarball included, are
     carried by choice, not inheritance.
   - **Consequences**: retirement machinery is unnecessary (no wipe step, no
     issue reset, no transition revocation record); the daily cost baseline
     restarts at the successor's first release; Req 2.24's must-reject control is
     minted fresh in the successor (an unsigned manifest pushed by digest,
     untagged so it is frozen under Req 2.11); the final requirements cleanup
     parameterizes owner, repository and registry names and restates the fixed
     component list as a reference set, the base-repo primitive a fork needs
     anyway. Rejected: the in-place wipe (measured defects above) and a fork of
     this repository (carries the history the greenfield exists to shed). Fork
     switch: the successor mechanism IS the fork path, exercised once by the
     owner.

10. **Catalogue posture: the trust statement, records that drive mechanics, and N consumers compared (Req 9; review F1, F11, F12, F7, F13 register; 2026-08-25)**
   - **Context**: the catalogue asked consumers to trust its signatures while
     holding no SECURITY.md, no disclosure channel except public issues, no
     advisory feed, no revocation record, no CODEOWNERS, no committed ruleset,
     and one scanner's word for what its VEX suppresses; every merge is a
     recorded bypass of a one-review rule nobody stated anywhere. Measured
     2026-08-21 and re-measured 2026-08-25: private vulnerability reporting
     disabled; both gates now required; bypass actors withheld from anonymous
     reads and demonstrably non-empty, since merges land over a one-review
     rule; the weaker `branch` ruleset still active.
   - **Decision**: publish the posture and make records drive mechanics.
     `SECURITY.md` states the promise, the aperture and ceilings by reference,
     the digest state definitions and the epoch, retention, what a signature
     attests and does not, the single-maintainer bypass kept deliberately in
     force, per-definition authenticity classes, the Rekor disclosure fact and
     the terms statement (Req 9.1). Reporting goes private (9.2, 9.3, asserted
     daily); advisories are GHSA (9.4). Revocation is a lint-checked record
     (`triage/revocations.yaml`, 9.5 to 9.7) whose daily invariant asserts no
     catalogue tag references a revoked digest; the runbook is short because
     the record drives it. Governance is committed: the intended ruleset under
     `.github/rulesets/` in GitHub's export format with both gates required
     (9.8), compared daily against the live API (9.9); CODEOWNERS names a
     maintainer per lane (9.10), carried as the switch a second maintainer
     flips. VEX consumers are a declared list of adapters in the policy file
     (9.11, Trivy authoritative, Grype measured second, Scout a fork adds); a
     portability block in every scan summary names divergences (9.12); the
     README's consumer recipe (rendered with the manual's from one source,
     held equal by render-verification.sh --check) runs daily against one
     published digest, its published commands unchanged (9.13), turning the
     README's verification section into a tested contract
     and carrying the trivy-vex-oci regression check from task 10.3. The
     manual-controls register labels every human step deliberate or pending
     automation (9.14); the trust-boundary table lists owner class and seam
     alternative per component (9.15, the 5.1 framing addendum's column); the
     notice file and the non-affiliation sentence close F12's obligations
     (9.16, 9.17), unblocking the "production-ready" wording.
   - **Trade-offs**: the daily invariants gain four assertions (reporting
     enabled, ruleset drift, revoked tags, consumer smoke) and no new
     permissions. Not all of them read anonymously: the rescan job logs in to
     ghcr.io with the workflow token at its start and never logs out, so a
     tool that reads docker's config reads under that login. Anonymous: the
     governance check (check-governance.sh: reporting enabled and ruleset
     drift, plain HTTPS reads with no token), the visibility check
     (check-visibility.sh) and the removed-repositories check
     (check-removed.sh), both curl with no credentials. Under the login: the
     consumer smoke test, the portability scans, and the revoked-tags check,
     which reads the tag list enumerate-catalogue.sh takes with `crane ls`.
     That every catalogue image can be pulled anonymously is asserted by Req
     2.21 (the visibility check), not by the smoke test. The register is one
     more file humans
     must keep honest, accepted because unlabelled toil is how F13 happened.
     Costs owned plainly: the portability block runs every declared consumer
     over each supported digest's suppressed statements, roughly multiplying
     that scan surface by the consumer count, and the smoke test adds one
     digest on top. `bypass_actors` sits outside the drift comparison's field
     set: anonymous reads withhold it, so it is carried by the committed
     export, the SECURITY.md bypass statement, and the operator's admin view
     (dropped into data/ per the critique's open-items table).
     Rejected: a second maintainer now (outside the one-person frame; the
     committed ruleset and CODEOWNERS make it a one-line change), a protected
     release environment (a human approval point on nightly rebuilds is what
     a catalogue must not have), policy and advisories without the revocation
     record (improvised under pressure), and gating on consumer divergence
     (informational first, like govulncheck's findings; a fork flips
     `consumers.gating`, and then the pull request leg, the rescan's
     portability step and the smoke test each fail on a divergence, finding
     F34, as built 2026-12-02). A block that was not written is not
     informational: those three callers fail by name on it whatever the
     switch says (finding F33); for example, a rescan in which
     `vex-portability.sh` crashed for one manifest is red naming that
     digest, and the day's count leaves it out. Fork switches:
     `require_code_owner_review` in the committed ruleset, the consumer list,
     divergence gating, the register's rows.
   - **As built** (tasks 13.1 to 13.4, 2026-09-07 to 2026-09-08): as decided, with these
     measured departures. The revocation verdict and the governance checks run in a
     posture step at the end of the rescan rather than in the invariants step, so a
     failure never starves the day's issues and status (13.2, 13.3). The consumers are a
     `consumers` section of the policy file (`list` with one `authoritative`, a `gating`
     switch, false); the adapter is one script with a case per consumer, the trivy side
     normalised from the report both arms already write so the block costs one scan per
     other consumer per supported platform manifest; the join is a canonical package key
     (qualifiers dropped, a leading v on the version dropped) because the scanners spell
     one package two ways (trivy `stdlib@v1.26.4`, syft `stdlib@1.26.4`), so a spelling
     difference reads as agree or absent, never as a divergence. The smoke test extracts
     the README's rendered recipe and runs it step by step in a scratch directory; its
     first run found the recipe itself wrong (`a || b | jq > file` grouped as
     `a || (b | jq > file)`, so a releaser-signed attestation printed a raw envelope and
     wrote nothing), fixed in the renderer with braces. ADR 0004's `--vex oci` check
     rides inside the smoke test: fewer suppressions through the attestation than through
     the extracted document is a missing suppression in the authoritative consumer and
     fails the run; more is reported. As built, corrected 2026-12-02 (the owner's decision
     A): the smoke test matches a statement to a Trivy finding by OpenVEX's own rule (go-vex
     v0.2.9 `PurlMatches`), not by the portability block's canonical key: type, namespace
     and name equal, a version compared only when the statement names one, every qualifier
     of the statement present on the finding; the newest matching statement decides, so a
     corrected claim is not expected to suppress. The statements' subcomponents carry no
     version (Req 6.19) and Trivy's findings do, so under the key no statement ever matched
     (the one on CVE-2026-100349 about `pkg:golang/github.com/getkin/kin-openapi` against
     the finding at `@v0.133.0`) and a missing suppression could never fail the run.
     Grype's real matching is first measured by the
     first rescan after the merge (its database is unreachable from the devcontainer);
     the rehearsal used a stub that honours the statements.
     The register (13.5) had twenty deliberate rows and two pending automation at that
     date (the cosign pin's Renovate tracking, found missing on 2026-09-08 though ADR 0003
     promised it, closed by review D4 on 2026-09-09; the mechanical half of re-scoping
     version-scoped statements on a grafana bump), and carries twenty-two deliberate rows
     and one pending since task 14.4 and D4; review
     dates as a column (cosign v2 re-measured by 2026-10-22, the terms memo by 2026-11-21,
     the valkey compat by 2026-11-24), and the manual's operator paragraphs cite rows by id.
     F13's mechanical link (13.6) is one resolver, `scripts/lint-log-anchors.sh`, called for
     the `ref:` half from `lint-accepted-risk.sh` and for the statement half by validate;
     it accepts the two citation forms the records already used (a heading's GitHub
     slug, or a day heading by date) rather than rewriting attested statements, and it
     names the nearest heading on a miss. Measured on day one: 12 refs and 6 citations,
     all resolving.

11. **The base-repo contract: a declared active set, parameterized instance values, a documented builder contract (Req 1.1, 1.13 to 1.17, 2.2, 2.7, 2.21, 2.23, 4.1, 5.5, 7.7; the 5.1 framing addendum encoded; 2026-08-25)**
   - **Context**: the criteria hardcoded one instance, `ghcr.io/mm-weber/dhc` in
     four criteria and a fixed four-component list in three more, so a fork had
     to edit requirements to exist, and grafana's tarball was inherited rather
     than chosen. The framing addendum committed to one declared active set, a
     builder contract per archetype, and seams declared rather than built.
   - **Decision**: instance values move behind the catalogue policy file. The
     registry namespace joins Req 7.7's declared inputs and the four registry
     criteria bind to "its declared registry namespace" (identities were
     already repository-relative). Req 1.1's list becomes the reference set;
     the active set is declared in the policy file and solely drives the
     build, chart, test and tracking matrices (1.13, 1.14). Deactivation
     reuses the standing machinery: a definition outside the active set gets
     no new digest (1.15) and its bumps fail validation (1.16), while its
     already-published tags keep every tag-driven plane (enumeration 2.22,
     daily scans, issues over its current tags) until retention retires them;
     nothing about Decision 7 changes. The builder contract is documented per
     archetype (1.17): a definition directory in, an image pushed by digest
     plus per-platform SBOM material with pull checksums out; downstream
     planes consume only contract outputs, already true by construction
     (corrected 2026-12-24, finding F42: they also read five parts of the
     definition, which the manual's builder contract names), and
     the trust-boundary table names each archetype's installed backend and
     its alternative. Grafana's tarball ships as a reference definition
     behind the active-set switch. Two boundaries drawn on the review's
     findings: the render-and-policy chart gate keeps checking every chart
     directory as validation, so the reference tree cannot rot, while only
     the build, test and tracking planes scope to the set (the recorded
     every-chart decision of task 5.5 stands); and the
     definition-to-component mapping the matrices and probes need is
     declared as a `deploys:` list in each chart's chart.yaml. Deliberate
     divergences, recorded: rescan enumeration stays tag-driven (badges were retired before they were built)
     for inactive definitions (Decision 7 unchanged), and a deactivated
     definition's findings keep every status lane except the fix bump,
     deactivation being the avoid treatment writ large.
   - **Trade-offs**: one more policy-file section every plane must read; the
     aperture lesson applies, a switch nothing reads is decoration, so
     "solely" in 1.14 is the criterion. Renovate cannot read the policy file,
     so the bump refusal lands in validation rather than tracking config,
     accepted as the same shape as the refresh refusals. Probes become
     per-definition declarations with a lint that every active definition has
     one, a refactor of an implemented suite. Rejected: a build-system
     meta-format (a permanently trailing IR), runtime per-plane switches
     (half-wired flags), and deleting inactive directories in the reference
     repository (a fork deletes; the reference demonstrates the switch). Fork
     switches: the active set itself, the registry namespace, the reference
     set.
   - **As built** (task 14.1, 2026-09-08): as decided. The namespace was already
     read from `verification.registry` by build.yml's meta step and the visibility
     check when this task landed; what remained was the second Kyverno policy,
     `restrict-registries`, hand-written with the namespace in three places, now
     rendered by `render-verification.sh` and drift-checked by the same validate
     step, plus a dead `REGISTRY` literal in rescan.yml and the PR gate's local
     registry path, both retired. The active set is a top-level `active_set:` list
     (all seven, in build order), with one reader, `active_definitions` in
     `definition-lib.sh` (python3 and PyYAML, the visibility check's precedent):
     it refuses by name a missing or empty or scalar section, a duplicate, and an
     entry with no `image/<name>/image.yaml` (Req 1.19 at the reader, so 14.2's
     validate lint calls it and adds 1.18), and it treats an unlisted directory as
     inactive rather than an error, because that is the switch. No plane reads the
     set yet: 14.2 moves the matrices and the tracking scope onto it, 14.3 the
     probe lint; the manual's add-a-definition walkthrough already carries the
     activation step. One fixture literal remains by design: `policies/tests/
     resources.yaml` names the reference namespace, the one file a fork edits
     with the value.
   - **As built** (task 14.2, 2026-09-08): as decided, with these measured
     details. The definition-to-component mapping is a `deploys:` list in every
     chart directory's chart.yaml, the owned chart included (a chart.yaml beside
     Helm's Chart.yaml carrying only the list; `upstream` became optional in the
     schema for it), and the valkey chart lists both valkey definitions, since
     the pair builds byte-equal source and that chart is the one workload either
     has. Both matrices read the set through `definition-lib.sh`
     (`active_definitions`, `active_components`): build.yml filters every branch
     at one point and refuses a dispatch naming an inactive definition, its
     canary falling to the first active definition; e2e.yml's affected job maps
     a changed definition to its chart through the list, the harness smoke test
     falling to the first component. The tracking scope is `ignorePaths`,
     rendered by `render-tracking.sh` between comment markers in renovate.json5
     (line-based splicing, the file's comments kept), measured on 41.173.1:
     Renovate's `getFilteredFileList` drops every file under the globs before a
     manager reads it, and the strict validator accepts both the empty and the
     populated block; `ignoreDeps` and `matchFileNames` were not needed, since
     every frozen thing is a directory. `lint-active-set.sh` derives the
     Req 1.18 groups from the definitions themselves, two keys: the published
     repository (the pair lint-pins.sh holds byte-equal) and the git source
     repository (what Renovate groups under Req 3.3), so no group list is
     maintained by hand; its Req 1.16 half reads the pull request's diff and
     counts only paths that still exist, so deleting a retired directory passes
     (there; since 2026-12-01 `lint-removed.sh` asks for the entry in the removed list, 2.31)
     and activating in the same pull request passes. check-authenticity.sh is
     scoped to the set (Req 3.10 as amended), the inactive count in its summary.
     The rescan's enumeration, the chart gate and the convention lints keep
     looping every directory, as decided. Review D7 added the detective half of
     Req 1.15, the preventive filter being a branch no reference run had taken:
     the rescan holds each inactive definition's declared tags to the digests
     the last published status recorded and fails by name on a tag that moved or
     appeared (`scripts/check-inactive-digests.sh`, per tag rather than per
     repository since a runtime definition and its compat variant share one).
     The baseline is the status issue's fenced JSON, the one record that persists
     from day to day; a first day without one is a warning, not a pass in
     disguise. Since 2026-12-22 the baseline is the status data on the status
     branch (Decision 12's note of that day), and the issue's JSON only while
     there is no such branch.
   - **As built** (task 14.3, 2026-09-09): as decided, with one placement
     detail. The registry is keyed by probe name rather than by component, and
     the component side of the mapping lives in YAML: each chart.yaml declares
     `probe: <name>` beside its `deploys:` list, the e2e suite resolves the name
     through the `probes` map when the chart's pods are Ready, and the hardcoded
     per-component probe field is gone. Keying by name is what lets a YAML-only
     lint answer Req 5.8 (every active definition is deployed by a chart naming
     a probe) without parsing Go, while a cluster-free Go unit test
     (TestProbeDeclarations) holds every declared name to a registration; one no
     chart declares is only logged (Req 7.24, task 33.2). The four reference
     registrations are today's probes: certificate-issuance, http-health,
     http-200, set-get. A shared registration executes once per install for
     every definition its chart deploys (cert-manager's three, the valkey pair,
     Req 5.5). No placeholder exists anywhere in the chain: the schema keeps
     `probe` optional, the lint refuses an active definition without one, and
     the resolver errors on a missing or unregistered name rather than skipping.
   - **As built** (task 14.4, 2026-09-09): documentation only, as decided.
     concepts.md carries the builder contract per archetype (one definition
     directory in; an image pushed by digest and per-platform SPDX plus
     CycloneDX SBOMs carrying apk pull checksums out; the source stanza the only
     per-archetype difference; every downstream plane reading outputs alone,
     which finding F42 corrected: five parts of the definition too),
     linked from the trust-boundary table's two backend rows (Req 1.17).
     CONVENTIONS gained the active-set section (reference set, active set, what
     deactivation changes the same day and what it leaves running, the avoid
     treatment writ large), the manual a "Deactivate a definition" how-to, a
     cross-reference from the four treatments, glossary entries and a forking
     note. The retired criteria the two documents still cited (1.5, 2.6, 6.2,
     6.6, 8.1, 8.2) are re-anchored to their absorbing criteria with the
     retirement stated; the Grype second opinion stays as a convention under
     Req 9.11 to 9.13. The namespace literals Renovate cannot take from the
     policy file, and the Kyverno fixture's, are register rows M21 and M22.
     README's positioning sentence waits for task 12.1, as the task says.

12. **The catalogue page: one picture, rendered from the day's outputs, deployed as an artifact (Req 6.61, 6.62; review D8, 2026-09-09)**
   - **Context**: the review's deferred ledger traced the question "where is the
     visualisation of the catalogue state" to two refusals, both right at their time:
     README badges over a third-party view path (retired with Req 6.48) and a Pages
     dashboard before the data existed (Decision 7). Since task 10.7 the data has existed
     daily: the status issue's fenced JSON, the enumeration, the admission proof and the
     exception report. What a reader lacked was a page that shows the catalogue at a
     glance without reading an issue's table.
   - **Options**: the status issue as a page (the clocks and nothing more); one card per
     definition drawn from the day's outputs, with the clocks beneath; badges beside
     either; building it here or in the successor.
   - **Decision**: one card per definition (the owner's choice, 2026-09-09): its declared
     tags, each digest they reference with its platforms, whether the digest was scanned,
     attested and admitted by the verification policy that day, its findings within the
     aperture by severity with the undecided and over-ceiling counts, its lapsing
     exceptions; beneath, the clocks, the revocation record and the support statement,
     and the status JSON itself. The status tool renders it, the same data through a
     second template (`html/template`, stdlib, tested like the Markdown), from a
     definitions list the workflow derives through `definition-lib.sh`, the admission
     proof's per-digest verdicts and the exception lint's report. Publication is a
     GitHub Pages deployment from a workflow artifact (`upload-pages-artifact`,
     `deploy-pages`): no commit, so "everything enters as a pull request" holds, and no
     third party in the view path. The rescan's own job stays without `pages: write`; a
     second job carries it with `id-token: write`, under GitHub's `github-pages`
     environment because the deployment API requires it. That environment is the one
     `environment:` key in the repository: it is GitHub's, created with the setting,
     carries no reviewers, and a reviewer added to it would show as a rescan waiting for
     approval, not as silence. After deploying, the job reads the served status data back
     and fails by name unless its generation time is the run's (Req 6.62): `generated_at`,
     the time of the status build as a UTC timestamp to the second (RFC 3339), compared
     whole. Until cluster 3.4 it was the day alone, so a second run of one day could pass
     on the page the earlier run had deployed. The day the clocks count from stays a
     separate date. The artifact is named by the run's attempt (2026-12-14): every
     attempt uploads into the same run and the deploy action refuses two of one name,
     which left the page old after both re-runs of 2026-12-11. The name reaches the page
     job as the rescan job's output, never computed there, since GitHub can re-run the
     page job alone. The page is a
     fork switch, `release.page` in the policy file read through `release-policy.sh`: a
     fork without Pages turns it off and the rescan stays green. Enabling Pages (source:
     GitHub Actions) is an owner setting, register row M23. No arithmetic happens in the
     page: every number it shows is the JSON's or a count over it.
   - **Rejected**: badges (a third-party view path, retired once already); a bot commit
     of the site (Decision 7's reason stands); a client-side page fetching the JSON
     (presentation that runs code in the reader's browser for numbers a template can
     print); a static site generator (a framework for one page of one data set); building
     it in the successor first (the page is workflow and template, which the seed carries;
     the picture is useful for the weeks this repository still runs).
   - **Trade-offs**: one more job, two more pinned actions (Renovate's github-actions
     manager tracks them), one more owner setting asserted by a failing deploy rather
     than a read (the Pages API needs a permission the rescan does not otherwise hold).
     Platforms and the admission verdict join the status JSON per digest (additive,
     schema version unchanged). The page shows supported digests only, superseded tags
     as a count: the support statement's scope, printed beside it.
   - **The decision beside the clock (task 15.9, 2026-09-09)**: a row that says "decided
     (affected)" answers when, not what or why, and the answer was already in the
     attested statement the clock was read from: an action statement ("transfer: waiting
     on a grafana release that bundles zipkin v12.4.7+. Upstream issue: ... Expires:
     2026-11-02."), an impact statement with the reasoning behind a `fixed` or
     `not_affected`, a justification, and notes naming the LOG entry, the exception file
     or the tracking issue. The status tool keeps those fields from the statement it
     took the decision from (the latest across the supported digests, or the
     under_investigation statement of an undecided finding), carries them in the JSON as
     `attested`, and prints a short form beside every clock, in the page's table and the
     issue's: the treatment and expiry of an accepted risk, the justification of a
     not_affected, the first clause of a fixed statement's reasoning, "awaiting a triage
     decision" for the undecided, each with the links the statement carries (the
     upstream issue, the tracking issue) and links into the repository for the files
     the notes name (the LOG, the exception file, the hand-written statement). The
     page opens the full statement under the row without a script. Only the attested
     document is read: what the page says is what the signed document says. The
     compiler is unchanged; the exception file's LOG anchor and "why not avoid" note
     stay out of the statement until a separate decision puts them there, since that
     re-attests every accepted-risk statement once.
   - **Amended 2026-12-22 (task 26.1, track status-record-size_20261218; Req 6.47, 6.61,
     6.62, 6.66 to 6.68)**: the status split by definition and kept on a branch, the issue a
     summary, the page an index and a page per definition. The issue's body was the
     publication, the next run's memory and the log in one, and grew by about 12,400
     characters a definition (86,839 for seven on 2026-12-18, where GitHub documents
     65,536); the one page grew the same way. The status tool now writes `index.json`,
     `definitions/<name>.json` and, for what no definition's file holds,
     `unowned/<name>.json`. The job `status-data` commits them, one commit per run, to the
     branch `triage.status_branch` names, and the branch's history is the record. The next
     rescan reads the clocks back from there. The month's issue keeps the counts, at most
     `triage.status_issue_findings` undecided findings, the worst first, and the links to
     the index and the page; it holds no JSON. The site is `index.html`, a page per
     definition drawn from that definition's own file, and the same data files; the
     read-back of Req 6.62 asks for the served `index.json`.
     This is a bot commit, which Decision 7 and the list above rejected, and its limits are
     why it is taken: it goes to a branch that holds nothing else and never to `main`, so
     every change to the catalogue itself still enters as a pull request. `contents: write`
     sits in that one job, never beside the scanners that read foreign images. The site
     stays an artifact, never a commit. Not taken: the Pages site as the store (it keeps the
     latest day only) and a store outside GitHub (credentials and a service to run).
     The move: the run that finds no branch reads the issue's JSON once, leaves that issue
     untouched, since it then holds the only copy of the clocks, and makes the branch; the
     next run rewrites the issue as a summary. A branch that cannot be read, or an index
     naming a missing file, stops the status by name and never starts the clocks afresh.
     The ruleset `status-data` (2026-12-23) refuses deleting the branch and rewriting its
     history. A second one, `status-data-writer` (task 26.5, Req 6.71), refuses every new
     commit but one pushed with a deploy key, which that job alone reads from an environment
     of its own; since then no job holds `contents: write`. GitHub's rulesets cannot tell one
     workflow job from another, since all push as one App, but they can tell a deploy key.
     The price is one long-lived secret (register row M36). Not taken: a GitHub App of our
     own, whose private key is as long-lived and which is one more thing to register.
   - **Added 2026-12-23 (task 26.4, Req 6.72)**: the same commit also holds
     `evidence/<issue number>.json`, one file per close or reopen decided in that run. The index
     does not name them, the next rescan does not read them and the page does not carry them;
     the tip has the latest run's, the history the older ones. The job `lifecycle-apply` waits
     for this commit (Decision 7, the note of that day).

13. **Live drills: every mechanism exercised once on the real catalogue, with its evidence recorded (Req 7.11; audit of 2026-09-27, decided 2026-10-01)**
    - **Context**: the 2026-09-27 audit counted every step of 1,028 workflow runs and
      re-verified the registry: the daily and per-pull-request paths run on real images
      and real findings, but eleven mechanisms had only ever run in unit tests or local
      rehearsals: the fail-closed release gate (2.13), a KEV feed outage (6.59, 6.60), an
      exception's expiry warning and its lapse (6.10, 6.41), an undecided finding past its
      ceiling (6.46, 6.51), the fix clock (6.46), the automatic reopen (6.57), a revocation
      with its advisory (9.4, 9.5, 9.7), an inactive definition (1.13 to 1.16, 1.19), a true
      authenticity mismatch (3.10), a KEV-listed finding under an exception (6.50), and the
      Grype second opinion on a new CRITICAL. A unit test proves a mechanism works in
      isolation; only a live run proves the wiring around it does: the cosign install
      order and the GH_TOKEN name, both of September, were green in every suite.
    - **Options**: (A) wait for nature to supply each event; (B) induce each event on the
      real catalogue through a throwaway definition and one-run switch flips, recorded like
      any other decision; (C) a parallel drill fork with its own registry.
    - **Decision**: **B**, with rules, the owner's call of 2026-10-01 ("hit everything this
      repo offers live at least once"). A drill definition, `drill-app`, sourced from a
      repository the owner controls, built and published like every other definition and
      named a drill in its definition, its README row and the status page, deliberately
      carrying reachable findings chosen at drill time from the advisory database (one
      KEV-listed HIGH, one CRITICAL), driven through the whole lifecycle: gate, decision,
      expiry, lapse, fix, regression, deactivation, revocation, retirement. Switches
      (`fail_closed`, `page`, `publish_policy`) flip for one run each through a normal pull
      request and flip back. Synthetic inputs only where nature cannot be induced, and only
      as a `drill` input on `workflow_dispatch` that substitutes one declared value (the KEV
      feed URL) for that run, printed in the run's summary and recorded in the LOG; a drill
      never adds a code path production does not take. Three things a drill never does:
      dispatch the rescan from a branch other than main (its re-attestations would carry an
      identity the policy does not admit), touch a real definition's decisions, or make the
      catalogue private (2.4's disabled branch stays unexercised, with that reason, as its
      private era of July and August already exercised it). Evidence per drill, in
      `docs/live-evidence.md` and `triage/LOG.md`: the run id, the issue or pull request,
      the registry state. The ledger is seeded from the audit, so "everything" is a measured
      list rather than a memory, and the rows no drill reaches are named with their reason.
      Option C was rejected because a fork proves the fork; option A because the owner's
      successor cut (task 12.1) waits on nobody's bad day.
    - **Amended 2026-12-25 (task group 28, track cut-reasons_20261225; Req 7.11)**: a row
      may go to the successor unexercised by the owner's decision. Its reason starts
      `carried to the successor:`, keeps the event it waits for and cites the LOG entry of
      that decision; `scripts/lint-live-evidence.sh --cut` lets it pass and still fails a
      row that is only `awaiting:`. Before this, harm to consumers was the one reason that
      passed the cut, so a row waiting for a date in 2027 (4.9) or for the successor's own
      first proof (2.28) could only fail the cut or claim a harm that is none. No criterion
      is retired, and a carried row counts as unexercised. Specified here, built by task
      28.2.

14. **Proof kinds per definition: the functional proof is declared, the chart probe stays the default, a `none` with a reason is admitted, image-level smoke proofs are the next kind (Req 5.8 to 5.10, 7.7; onboarding research of 2026-10-15; decided 2026-10-15, the date dropped 2026-10-16; the smoke proof amended 2026-12-15 into a start of every image, Req 5.11 to 5.14)**
    - **Context**: the drill definition of task 16.2 was the first definition to join the
      catalogue through its own gates (every one of today's seven arrived with the greenfield
      seed of 2026-09-08), and it could not: a pull request that adds a definition must
      activate it (1.16), an active definition must be deployed by a chart with a probe in
      that same pull request (5.8), a chart must pin a published digest, which the e2e pulls
      from the registry (5.2; Kyverno's require-image-digest checks only that the reference
      is a digest, the e2e pull is what demands it exist), and a digest is published only from
      main after the merge (1.15, build.yml). Four rules from four reviews between 2026-08-25
      and 2026-09-09, each right on its own, joined end to end by nobody: the manual's
      one-pull-request walkthrough was written, never run, and the 16.2 sentence of
      2026-10-01 ("no chart by design") contradicts the probe lint of 2026-09-09. The memo
      `data/image-onboarding-practices-2026-10-15.md` read seven catalogues and release
      systems (Docker Hardened Images, Chainguard, Docker Official Images, Bitnami,
      Kubernetes image promotion, Konflux, Helm chart-testing) and found three invariants
      everywhere: functional tests bind to the image candidate and run before it is tagged
      (the DHI definition schema carries a per-image `tests:` block; Chainguard tests the
      pushed digest before its tagger runs), charts and deployments reference published
      digests and follow them through bots, and adding an image is therefore two stages,
      artifact first, consumers second. This catalogue has the second and third invariants
      for changes to an image (the chart-pin bump, Req 5.6) and lacks the first: its only
      proof of an image is the consumer's probe, so a first image has no proof of its own,
      and 5.8 forbids stage one without stage two.
    - **Options**: (A) the chart in the first pull request, impossible without a digest;
      (A1) the same, merged over a red e2e by administrator bypass, one recorded bypass per
      onboarding; (B) a drill-only exemption in the lint; (C) a declared `none` proof with a
      reason, first drafted with a review-by date in the compat decisions' shape (4.5, 4.8);
      (D) a proof kind declared per definition, `chart` the default, `none` as in C, `smoke`
      later, an image-level test on the candidate inside the pull request build; (E) candidate
      digests pushed untagged to the production repository by pull requests and promoted by
      tagging on merge, no rebuild; (F) a staging namespace with promotion by digest, the
      Kubernetes and Konflux shape; (G) 5.8 as a daily report instead of a gate; (H)
      reproducible builds, so a pull request could pin the digest main will publish; (I) the
      e2e as a release gate on the pushed digest before tagging, Chainguard's order.
    - **Decision**: **D**, built as **C** first, the owner's call of 2026-10-15; the review-by
      date dropped on 2026-10-16, the owner's call again (below). The catalogue policy file
      gains a `proofs:` map, one entry per definition that no chart proves: `kind: none` with
      a `reason`; an absent entry means `chart`, today's rule unchanged (5.5, 5.8), and an
      explicit `kind: chart` means the same. `scripts/definition-lib.sh` is the one reader
      (`proof_entries`, every entry validated before any prints; `proof_of` the per-name
      lookup over it), refusing by name a kind it does not implement, a name outside the
      active set and a `none` without a reason (5.10), so a kind not yet built is a refusal,
      never a silent pass (the 6.1 precedent for consumers). `scripts/lint-probes.sh` accepts
      a `none` definition and prints it with its reason on every validation run (5.9), so the
      gap is never silent (the 6.3 lesson); refuses a `none` for a definition a
      probe-declaring chart deploys, one proof per definition, so an entry cannot outlive its
      chart and mask a lost probe (5.10); and keeps refusing an uncovered active definition
      that declares nothing (5.8). Nothing else moves: the e2e keeps installing published
      digests (5.2), the release flow is unchanged, Renovate never reads the map. Deactivating
      a definition that declares a `none` removes its entry with its active-set line in the
      same pull request, the 1.19 shape (the directory and its line leave together, or
      validation names what stayed). Onboarding becomes two pull requests, the industry's two
      stages: the definition with its `none` entry, merged once the scan gate is satisfied and
      published from main; then the chart, its two e2e entries (`harness.Components` in
      `test/harness/harness.go` and `componentSpecs` in `test/e2e/components_test.go`; the
      suite refuses a selected chart that has only the first) and the entry's removal, whose
      e2e is a plain install against the published digest (e2e.yml already treats a chart new
      on the branch as a plain install). The second pull request has the shape of every
      chart-pin bump and follows the first publish within the owner's workflow. Why no date:
      the first draft carried a `review_by` and a lapse criterion, the compat decisions'
      shape (4.5, 4.8), and the 2026-10-16 review of its pull request showed where that shape
      led: a start date and a ceiling to bound it (the accepted-risk shape, 6.7, 6.11), a
      drill to lapse it, a repository-wide red run when it lapsed, all of it to force a second
      pull request that follows in minutes. One pull request to add an image is not possible
      without publishing candidates from pull requests (E), rejected again for the same
      reasons. A `none` that stays is visible by name on every run; an image no chart will
      ever deploy is the `smoke` kind's job, not a calendar's. drill-app is the first `none`:
      it never takes the second step, and its entry leaves with its active-set line (16.11).
      `smoke` is named, not built: the first candidate is the frontend's own `tests:` block
      (name, directory, commands, exit-code, timeout, output in the DHI schema; no public DHI
      definition uses it as of 2026-10-15, and whether `dhi.io/build` executes it is to be
      verified in CI), the fallback a `docker run` against the pull request's local-registry
      image; it arrives with its own criterion and restores the first invariant for images no
      chart will deploy (base and dev images). A1 and G were rejected because a recorded
      bypass or a warning reintroduces the 6.3 gap under another name; B because this
      rulebook has no special cases; E and F because they change the release flow, the
      provenance story and the public namespace for a problem one declaration handles, and
      no surveyed catalogue proves a chart against a candidate image inside the image's own
      pull request; H because Decision 6 measured the frontend as non-reproducible; I because
      the chart pin would still need a declared first-release state before the first install.
    - **Amendment (2026-12-15, the owner's option B of that day; Req 5.11 to 5.14, 7.7)**: the
      `smoke` proof is built as a start of every image, not as a kind for the images no chart
      deploys. What moved it: on 2026-12-14 valkey 9.2.2 was published (#432, build run
      49225426072) without a start, the valkey chart pins 9.1.3-compat and runs the `-compat`
      tag alone, so the plain valkey image had never been started by a test at any version; and
      the nightly published ten new package sets on six of the thirty nights to 2026-12-14 with
      no pull request (Req 2.15 to 2.17), none of them started. A chart proves an image only
      after it is published, so a kind chosen instead of a chart would have left both gaps open.
      The options were A, a start for the images no chart deploys only (today none, so nothing
      would have changed); B, a start for every image; C, none. B restores the first invariant
      of the 2026-10-15 research for every image: the candidate is tested before it is tagged.
      What it is: one start of the image with no network, a read-only root filesystem and no
      capabilities, on a pull request the linux/amd64 build the runner loads, on a release every
      platform manifest of the pushed digest by its own digest, after the manifests are
      enumerated and before the release-time scan, arm64 under the binfmt the job registers for
      its build (5.11). It must print the definition's declared text, `${VERSION}` replaced by
      the definition's version, within 60 seconds; the exit code is not judged (5.12). The
      check is declared per definition under `smoke:` in the policy file, beside `products:`,
      read by `scripts/definition-lib.sh` alone and held by `scripts/lint-smoke.sh` (5.13, 7.7); a
      pull request that changes a check builds its definition (5.14). Measured on 2026-12-15
      on the seven published images: `--version` for both valkey images, `grafana --version`
      with the entrypoint replaced (given to the image's own entrypoint, `grafana server …`,
      the flag starts the server), no arguments for the three cert-manager binaries, which
      have no version flag and print their version before they look for a cluster, and none
      for hardened-app, which prints its version as it starts serving. `proofs:` keeps its two
      kinds; a `smoke` kind there stays refused, since every definition now carries a start
      beside its proof, and a `none` still names a definition no chart proves in a cluster.
      The DHI `tests:` block, the first candidate above, is not taken, the owner's call of
      2026-12-15 on the track's open question 1 (option A, this repository's own step): no public definition uses it (GitHub's code search of
      docker-hardened-images/catalog for `exit-code`, 2026-12-15, finds the schema and three
      guides), so how the frontend runs it is not documented, its `commands` are strings and
      none of the seven images carries a shell.

15. **SLSA Build L2: provenance generated from the platform's signed claims, verifiable by consumers, demanded from the successor's epoch (Req 2.9, 2.10, 2.23, 2.25, 2.27 to 2.30, 7.7, 9.19; SLSA v1.2; decided 2026-10-28, amended 2026-11-11)**
    - **Context**: the catalogue aims at SLSA Build L2. Measured against SLSA v1.2 (released
      2025-11-24; the spec read from the `releases/v1.2` branch of slsa-framework/slsa, commit
      ae7fc76, `spec/build-track-basics.md` and `spec/build-requirements.md`): L1 asks that
      provenance exists, identifies the output by digest and is distributed (met: BuildKit
      `provenance: mode=max` on every release, one attestation manifest per platform manifest
      inside the index); L2 adds a hosted build platform (met: GitHub-hosted runners, and the
      verification policy admits only the build workflow's identity on main, so nothing
      built elsewhere is admitted) and provenance that is authentic: consumers MUST be able
      to validate its signature and the build platform behind it, and its data MUST come from
      the build platform's control plane, not from a tenant, with "some security control" and
      no minimum strength (`provenance-authentic`; the threat "forge values of the provenance",
      Build L2). Neither half holds. The BuildKit attestation manifests carry no envelope
      signature of their own; the cosign signature over the index digest covers them only
      transitively, which no verifier (cosign `verify-attestation`, Kyverno, slsa-verifier)
      reads, and the policy never asks (Req 2.25 says so). And BuildKit writes them inside the
      job, from values the job's own steps set (builder id, invocation), which is the tenant
      side of v1.2's accuracy clause. The consumer half, step 1 and step 2 of
      `spec/verifying-artifacts.md` (signature, subject, predicate type, then expectations on
      builder identity, source repository, build type and external parameters), has no
      instruction and no policy rule.
    - **History**: no decision was ever taken against verified provenance. The cluster A
      review of 2026-08-21 found Req 2.10 and 2.23 silent on provenance and offered two
      fixes, require it in both or state in 2.25 that it is attached and not verified; the
      2026-08-22 revision (ledger row 1.14, #97) took the second for 2.25 and added
      provenance to 2.10's definition of published, but not to 2.23, so "published" names a
      leg nothing asserts; no reason is recorded. The review of 2026-09-09 found exactly that
      (finding 2.4: the provenance leg never asserted, Req 2.10 PARTIAL, the smoke test's
      provenance step passing on a null result), and its eight proposed dispositions (D1 to
      D8) carry no row for it, so it fell through. The only SLSA scope ever written down is
      a non-goal, "full SLSA L3 hermeticity" (Overview); `docs/concepts.md` called the
      catalogue "L2-ish", a claim the verification policy does not back. The substrate's own
      catalogue images carry SLSA Build L3 provenance (`data/docker_internal_build.md`); this
      catalogue's rebuilds of them publish L1.
    - **Options**: (A) sign the BuildKit provenance: extract it per platform manifest and
      `cosign attest --type slsaprovenance1` under the releaser identity; it keeps the
      resolved materials (frontend and builder digests) and fits the role model, but its
      data is still written by the job, so v1.2's accuracy clause is met only arguably;
      (B) GitHub's provenance service, `actions/attest-build-provenance`, per index and per
      platform manifest, stored in the registry beside the digest: the predicate is built
      from the signed OIDC token's claims (repository, workflow path, ref, commit, runner
      environment), the signature is Sigstore keyless under the calling workflow's identity
      (the releaser's), and GitHub documents it as Build L2 (L3 from a reusable workflow);
      (C) declare the index signature an "alternate means" of authenticity (v1.2 allows
      one, footnote to Build L2) and document it, with no new artifact, but no consumer tool
      verifies it and the accuracy half stays open; (D) slsa-github-generator's container
      workflow, Build L3, an isolated reusable workflow; (E) do nothing and correct the
      claim to L1.
    - **Decision**: **B**, the owner's call of 2026-10-28, with BuildKit's provenance left
      attached as supplementary detail: v1.2 lets resolved dependencies be tenant-generated
      at L2, and its materials stay the richest record of what the frontend resolved, but
      no policy reads it and no claim rests on it (read since 2026-11-30 with the
      cross-reference at the end of this decision: the Build L1 claim rests on it).
      Provenance joins the release-time set
      (2.9) before the tags, generated from the token's claims only (2.27); the policy file's
      verification section declares the expectations (builder identity, build type, source
      repository, workflow path, ref; 7.7) and whether provenance is required; the rendered
      policy demands it where required (2.23, 2.28), the consumer instructions gain one step
      (2.25), and the security policy states the level, the version and the covered digests
      and never claims above what the policy demands (9.19). **Binding from the successor's
      epoch**, the owner's second call: publish-on-change never re-releases an unchanged
      digest, superseded tags stay verified daily, and provenance cannot be minted after the
      fact (the rescan's identity must never produce it, or it would be forged by
      construction), so a requirement switched on here would reject published digests that
      cannot be repaired. This repository builds and attests it from task 18.3 on and reports
      coverage daily without failing (2.29); the successor names it required from its first
      release (task 12.1), where every digest is new.
    - **Consequences**: the release job gains `attestations: write`; each release adds Rekor
      entries per digest (the transparency disclosure, Req 9.1, already covers keyless
      signing). The service writes a Sigstore bundle, not cosign v2's `.att` tag layout: what
      verifies it (the pinned Kyverno for 2.28, a consumer command for 2.25, the smoke test
      for 9.13) is measured first (task 18.2, ADR 0005); if only cosign v3 reads it, ADR
      0003's major gate is the owner's call, not this decision's. The GitHub coupling deepens
      by one service; the trust-boundary table names it, with D as the L3 path and A as the
      seam a fork on another forge would take. The comparator, the VEX planes and the
      re-attester are untouched: none reads provenance. Build L3 stays out of scope.
    - **Amendment (2026-11-11, the owner's call): one provenance mode, three positions.**
      The policy file's release section declares `provenance`, one of `off`, `report` and
      `required`, read by `release-policy.sh` like every release switch (a hole refuses by
      name, never a default; 7.7). It replaces "whether provenance is required" above and
      the trigger "required attestations name SLSA provenance" in 2.10, 2.23, 2.28 and 2.29,
      both written before any of it was built. `off`: the release attests no SLSA provenance
      and is otherwise unchanged, the daily report says provenance is off (2.30), the
      instructions say releases attest none (2.25) and the security policy claims Build L1
      (9.19). `report`, this repository's position: attested at release (2.9, 2.27),
      coverage reported daily without failing (2.29). `required`, the successor's position
      from its seed (task 12.1): attested, and the rendered policy demands it (2.23, 2.28).
      One value rather than a switch for attesting beside a list for demanding, so "demanded
      but not attested" cannot be declared and needs no guard. Why `off` exists: GitHub
      offers artifact attestations to public repositories on every plan and to private or
      internal ones on Enterprise Cloud only, and a private repository signs through
      GitHub's own Sigstore instance, which keeps no transparency log (GitHub's
      documentation, read 2026-11-11; neither measured), so a fork there, or this catalogue
      private again (2.4), would fail every release at the attestation step and could not
      use the consumer step as written. The `page` switch is the precedent: a fork without
      Pages turns it off. What the track costs otherwise, asked the same day: no new secret
      (the job's token gains `attestations: write`; `id-token: write` and `packages: write`
      are held already) and nothing paid on a public repository. Not measured: whether a
      private repository on a plan without attestations accepts the permission line.
      BuildKit's provenance is not on this switch: it stays attached as it is, the
      owner's call of 2026-11-11.
    - **Amendment (2026-11-13, the owner's call): the provenance is stored in cosign's
      attestation layout, and no bundle sits beside the digest.** Found on 2026-11-11,
      before 18.3's first slice (`data/cosign-bundle-coexistence-2026-11-11.md`): once a
      Sigstore bundle sits beside a digest, cosign 2.6.5 reads bundles only and no longer
      sees that digest's `.sig` and `.att`. With the action's `push-to-registry`, as first
      specified, the comparator would have republished every day, the rescan's SBOM fetch
      would have failed, the re-attestation would have dropped carried-forward VEX
      silently and the README's commands would have failed. Two sentences of the
      consequences above are replaced by this amendment: "the service writes a Sigstore
      bundle ... what verifies it is measured first", and "the comparator, the VEX planes
      and the re-attester are untouched". Ruled out by the owner on 2026-11-12: the cosign
      major (ADR 0003's gate; consumers on 2.6 would stay blind), deferring provenance,
      and a sibling repository for the bundle. Not buildable on today's pins: moving every
      signature and attestation to bundles (`cosign attest --replace` does nothing on
      bundles at 2.6.5 and 3.1.2, and Trivy 0.76.1 reads no VEX from one; measured
      2026-11-12). **Decided:** the action runs with `push-to-registry: false`. GitHub
      still signs the statement, logs it in Rekor and keeps the bundle in this
      repository's attestation store, and writes nothing to the registry.
      `scripts/unpack-provenance.sh` then stores that same attestation beside each
      subject digest as one more layer of its `sha256-<hex>.att` manifest, where criterion
      2.9's other attestations already live (2.27 as amended). The unpack writes five
      parts: the bundle's signed envelope byte for byte as the layer (its hash is the one
      the Rekor entry records), and as layer annotations the predicate type, the signing
      certificate, the log entry with its signed entry timestamp, and the certificates
      between the signing certificate and the root (`dev.sigstore.cosign/chain`, copied
      from a layer cosign wrote into the same manifest and checked to have issued the
      certificate before anything is written). Nothing the script adds is trusted by a
      verifier: the annotations are packaging, and a wrong one only makes the layer fail.
      Measured on ghcr.io on 2026-11-13 (runs 43402932545 and 43404580566 on #401): cosign
      2.6.5 verifies the layer keyless with its subject check on; Kyverno 1.19.2 admits it
      through the existing `Cosign` entry with the five expectations and refuses a wrong
      ref and a wrong identity, and needs the chain annotation to do so; `cosign attest
      --replace --type openvex` leaves the layer alone; a second unpack replaces it
      rather than adding one; `gh attestation verify` passes against the store; no
      `sha256-<hex>` bundle tag exists. What the planes share from here on: the
      re-attester and `check-attestation-count.sh` read and write the same `.att`
      manifest as the unpack, and both select by predicate type, so neither counts nor
      replaces the provenance layer; the comparator and Trivy read what they read before.
      Subjects: one statement naming the index and every platform manifest (the action's
      `subject-checksums`), unpacked beside each. cosign's subject check passes when any
      subject matches (read in its source); the statement with several subjects is
      measured end to end before the release step is written (track plan 2.1), and one
      statement per subject is the measured fallback. The release verifies every unpacked
      layer with ADR 0005's command before the tags (2.9). **Limits, accepted:** the
      layer is written by this repository's script, not by cosign. The route ends when
      GitHub's service moves to a log without signed entry timestamps (Rekor v2: the
      script refuses such a bundle by name and the release stops before the tags) or
      when a cosign major removes the old layout (announced for v4); at either point,
      moving every signature and attestation to bundles is the path, behind ADR 0003's
      gate. ADR 0005 is amended the same day: no second `verifyImages` entry; the existing
      one gains the provenance attestation where the mode is `required`.
    - **Cross-reference (2026-11-30, finding F37 of the requirements check, the owner's
      decision of 2026-11-29):** "never claims above what the policy demands" above is
      read per level since Req 9.19 was reworded: Build L1 rests on provenance that
      exists, is distributed with the digest and is checkable by the stated step; Build L2
      and above follow the policy, the mode `required`.

16. **The documentation map: each topic explained once, every lane drawn with its decisions, the working notes archived (Req 9.20, 9.21; decided 2026-11-20, the owner's four calls)**
    - **Context**: on 2026-11-20 the repository explained itself in about 30 reader documents
      beside 33 review files, the release and rescan steps in four places, upstream tracking in
      five, the triage treatments in four. Copies had drifted (the Renovate cadence stated as
      Req 3.1's bound in four documents and as the configured cron in four others, a stack file
      four tool versions and one design decision behind, a loop document counting four
      definitions of seven), and every diagram predated the provenance steps. The successor is
      seeded from this tree (task 12.1), so what is cut here is what it inherits.
    - **Options, as put to the owner**: the graphs as Mermaid inside the Markdown (chosen: GitHub
      draws them, they diff as text, a fork edits them like prose), as committed SVG files (best
      looking, redrawn by hand at every change), or as a page published outside the repository
      (interactive, not inherited by the successor); the working notes moved to one archive
      folder (chosen), left in place behind a reader's guide, or deleted with git history as the
      record; the duplication cut by merging documents into fewer (chosen), by one home per topic
      with the other copies reduced to links, or not at all; the first lane drawn SLSA provenance
      (chosen: its requirement, decision, measurements, ADR and plan each exist once and cite each
      other), upstream tracking or the rescan.
    - **Decision, the map**:

      | Topic | Its one home | What the other documents keep |
      |---|---|---|
      | What runs, in which lane, and why | `docs/lanes.md`, one Mermaid graph per lane and a lane map | the manual explains each step; design.md's flows link their lane |
      | What the catalogue promises, its SLSA claim | `SECURITY.md` | the README, one paragraph and the link |
      | Verifying an image | the README's rendered block (also spliced into the manual) | |
      | Operating the catalogue, upstream tracking, revocation | `docs/user-manual.md` (`operating-loop.md` and `revocation-runbook.md` merged into it) | CONVENTIONS the rules, SECURITY.md the runbook's location (Req 9.1) |
      | The seams: builder contract (Req 1.17), trust boundary (Req 9.15), variant taxonomy | `docs/user-manual.md`, reference part (`concepts.md` merged into it) | |
      | Triage: treatments, statements, exceptions | `triage/README.md` (two lints print its path, so it stays and the manual's copies merge into it) | the manual, what an operator does daily |
      | The rules a contributor follows, the manual-controls register | `docs/CONVENTIONS.md` | |
      | Requirements, decisions, tasks; ADRs | `.specs/dhc-catalogue-mvp/`; `docs/decisions/` | |
      | Evidence; the record of decisions | `docs/live-evidence.md`; `triage/LOG.md` | |
      | The stack: why each tool | design.md, Technology Stack | `conductor/tech-stack.md` points to the install scripts for versions, which live there alone |
      | How the repository got here | `docs/archive/` (the review rounds, the todo list as it stood with its closed items, the working notes of `concepts.md`; `tasks/todo.md` keeps the open items) | `data/` stays the owner's research drop (CLAUDE.md) |

    - **Consequences**: three documents leave the tree (`operating-loop.md`, `concepts.md`,
      `revocation-runbook.md`) and about 115 links move with them, so the link check (Req 9.20)
      enters the gate before the first move. A lane graph can lie the way prose can; Req 9.21's
      second clause and review hold it, not a lint. The files code or a requirement opens stay
      where they are (the README, the manual, the LOG, the ledger, the spec files, the conductor
      core set, CONVENTIONS.md, `triage/README.md`, SECURITY.md).

## System Flows

### Release flow (Req 2.7 to 2.17, 2.26; as specified 2026-08-22, implementation task 9)

The release is drawn in [the release lane](../../docs/lanes.md#the-release), its provenance steps in
[SLSA provenance, at release](../../docs/lanes.md#at-release). Three choices in its order carry the
design. The publish-on-change comparison runs before the push, so an unchanged scheduled
rebuild is never pushed, signed or attested. The fail-closed gate runs before the
attestations, so under fail-closed no scan report is attested either. The OpenVEX document
is compiled in two passes: the statements from `triage/vex/` before the scan, then
`affected` from unexpired exceptions (6.38) and `under_investigation` for every uncovered
finding (2.12) after it.

### Rescan flow (Req 2.20 to 2.24, 3.10, 6.42 to 6.54, 9.3, 9.7, 9.9, 9.13; as specified 2026-08-23, amended 2026-08-26; implementation tasks 10, 11.3, 13)

The rescan is drawn in [the daily rescan and triage lane](../../docs/lanes.md#the-daily-rescan-and-triage),
with its provenance check in [SLSA provenance, in the daily rescan](../../docs/lanes.md#in-the-daily-rescan),
the consumer checks in [held true every day](../../docs/lanes.md#held-true-every-day) and the posture checks
in [posture](../../docs/lanes.md#posture-rulesets-reporting-revocations). Two rules in it carry the design.
The issue lifecycle is decided and applied only after the re-attestation, and on a day a
supported digest's scan reports were not attested it holds, by name, only the closes and
reopens for which a manifest of that digest has no evidence that counts, the report
attested to it earlier counting where it agrees with the day's scan (6.54, review D2;
task 26.3, 2026-12-18). A scan report counts as attested that day when the re-attestation
signed it or kept the attested one, which has the same findings and is younger than
`triage.report_max_age` (6.42, task 26.2, 2026-12-21). What was decided is applied by a job
of its own, after the job `status-data` has committed the evidence (6.72, task 26.4,
2026-12-23). Every step after the scan runs under `always()` with its producer's outcome as
its only condition, refusing by name on a missing input (review D1); the run fails once,
naming every promise not kept that day.

Three reads fail closed rather than answer empty (cluster 3.3). A platform manifest whose
scan failed is skipped, counted and recorded, and the last step of the job, after the
summary and the artifact upload, fails the run naming each one (2.22, 6.3, 6.42). A
digest whose VEX compile fails is held to the same record (time rule review of 2026-12-01,
finding 5): the failure is printed as one error line naming the digest, none of its
platform manifests is scanned, each is recorded and counted as failed, and the loop goes on
with the next digest. A failed compile leaves an empty VEX directory, and a scan without
the VEX would show every finding decided `not_affected` as open again; before that date
the compile's failure was ignored and the scan went ahead. Downstream such a digest is a
digest with missing reports: the re-attestation skips it that day and the lifecycle sees
incomplete evidence. The
previous OpenVEX document of a digest the registry shows an OpenVEX attestation on, or
cannot say whether it carries one, is read up to three times; when no attempt verifies a
document, that digest fails by name and its document is not re-attested, because compiling
without it would stamp today as first seen for every statement (6.40). The two reads of the
cve issues, the map of the open ones for the compile and the ids of every filed one, open or
closed, for the dedup (mode `filed`, finding F76, Req 6.65: a finding whose issue was closed
is never filed again, the lifecycle reopens that issue on an attested day), go through
`scripts/open-cve-issues.sh`: retried, then the step fails by name and leaves no file. On
a day the map read fails nothing is attested or re-attested, so the lifecycle decides
nothing (without the re-attestation record its decision refuses to run) and
no status and no page are published, while new issues are still filed when the dedup's read
succeeds; on a day the dedup's read fails no issue is filed, and the status and the page still run.

The lookup of the month's status issue fails closed the same way (cluster 3.4; one issue per
UTC month since finding F72). It goes through `scripts/status-issue.sh <body-file> <month>`,
the month read once per run with `date -u +%Y-%m`, which reads GitHub's plain list of the
issues, open and closed, every page
(`gh api --paginate
"repos/{owner}/{repo}/issues?state=all&per_page=100&sort=created&direction=asc"`, oldest
first), and does not use `gh issue list`: with a label that call is sent as a search query, and a search
answer can be stale or incomplete and still look like "no status issue yet". The plain
list is not the search and does not depend on the `status` label, which the workflow
still puts on each issue it opens as a convenience for people; pagination reads every
page, so no limit cuts the list. An issue counts only when its body carries the status
marker (a pull request in the list never counts, an empty body carries no marker), and its
month is read from a second marker, `<!-- catalogue-status-month: YYYY-MM -->`; a marked
issue without it is the legacy issue, #151. The answer is `current N` (the month's issue),
`rollover M` (the latest earlier month's issue, open or closed, else the legacy issue) or
`none`, then `close K` for every other marked issue still open. A
failed lookup is retried and then fails its step by name, and a body file that cannot
be written is a failure too, leaving no temporary file and no new body file behind (a body
file that existed before keeps its old content). A failed call is never "no status issue yet", which once
lost the fix dates then carried in the issue's JSON and opened a second status issue. The
lookup refuses by name what it cannot answer without losing or splitting a month's
history: more than one legacy issue, a month marker that is not `YYYY-MM`, two issues
naming one month (`#170, #172 both name 2026-12`), a month later than the run's, and the
month's issue closed; the first is never picked. On
such a day no status, no status artifact and no page are published and the check of the
inactive definitions does not run; the scan, the re-attestation, the lifecycle's decision
and the filing of new issues do not depend on it. The decided closes and reopens are not
applied that day, since no commit holds their evidence (6.72).

On a rollover the status is built with `--rollover`, which drops the previous status's fixed
rows, so a month starts from its open findings and a fixed finding stays in the month it was
fixed in; one of them that a digest carries again on that run starts a new row whose first
seen is the earlier of the published one and that day's, on a re-attested digest as on one
not trusted that day, and a fixed row published without a package serves a package back
under its id the same way (Req 6.66 as amended 2026-12-06). The rows shown as removed stay
behind like the fixed ones (Req 6.68, below). The status branch's history is the log (Req
6.47; from 2026-12-06 to 2026-12-22 the closed issues were, and those closed before the
branch existed keep their rows): a month's data carries no fixed or removed row of an earlier
month, and its issue one line naming every earlier status issue, newest first, "Earlier months: #479 (2026-12), #151": the
issue it continues, with the month its data named, then the issues that one linked. The list
rides in the data as `earlier_issues`, built on the rollover and carried unchanged through
the month; data published before it, which holds only `previous_issue`, counts as that one
number. A finding that returns in a later month than the one it was fixed in, after that
month's first run, starts a new row, and the branch's history holds the old one. The publish step runs one command, `scripts/status-publish.sh`, handed the lookup's
whole answer, the new body, the month and the previous body; it is tested with a stub `gh`
(review of PR B, finding 3: as inline shell held only by a lint, all nine mutants of its order
passed). It creates "Catalogue status YYYY-MM" first; only after it succeeded each earlier
issue still open gets the comment "Closed at the monthly rollover; continued in #NEW", the
legacy issue the title "Catalogue status (legacy, to YYYY-MM-DD)", and is closed. A failed
create changes nothing and the next run rolls over again; a failed comment, retitle or close
fails the step by name and the next run's `close` line repeats it. The lookup adds a line
`legacy K` for each legacy issue it lists to close, so a legacy retitle that failed is
repeated too (finding 2: `current 477`, `close 151`, `legacy 151` retitles and closes
#151; before, the owner set the title by hand). One rescan runs at a time: the workflow's
concurrency group `rescan` with `cancel-in-progress: false` (finding 1), so a dispatch on a
month's first day waits for the scheduled run instead of creating the month's issue twice.
The issue's size is bounded whatever the findings (Req 6.66, Decision 12's note of
2026-12-22). One kind of open row leaves the numbers since Req 6.68 (the owner's decision of 2026-12-06): a finding of a
repository on the removed list that no current definition publishes to. Nothing scans such a
repository, so its row could never read fixed, and no definition is left to decide for, so
it could not be decided either; it stayed open and one day counted as over its ceiling. It
now reads `removed`, in its repository's own file of the status data, counts in none of the
numbers, is on no part of the page, and stays behind at the rollover. The status step
computes the repositories with `removed_unpublished` (definition-lib.sh, over the two
readers check-removed.sh uses) and hands them to the status tool as `--removed`; rule R6 of
lint-rescan-reads.sh holds the hand-over, because an empty or missing list would keep those
rows open without a word. The rule holds while the list names the repository: a row that
read removed is a finding again, undecided or decided as it stood, once its pair is
published again and the entry has left the list. Example: drill-app's CVE-2025-30204,
undecided since 2026-10-18, would have counted as over its 90-day ceiling from 2027-01-17
on.

The two feeds an issue quotes are held the same way (cluster 3.6; findings F18, F19, F26).
A KEV file is the catalogue only when its `vulnerabilities` is a non-empty list and the
feed's own `count` equals the list's length. `scripts/check-exceptions.sh` and the Go reader
(`ParseKEV`, `ParseKEVDates`) refuse any other file, the script naming the file and the Go
reader the reason (`rescan-report: kev: KEV catalogue: ...`), so `{}` or an API message never
reads as "nothing is listed", and `cmd/rescan-report` ends on a KEV file it cannot use, as
`cmd/rescan-status` does, where it once warned and filed issues saying "no" (6.59, 6.60).
The EPSS lookup goes through `scripts/epss-lookup.sh`, one request for the day's CVE ids;
curl follows redirects and retries every kind of failure, and an answer whose `total` is
larger than the rows it holds (cut by the API's page size) is refused as incomplete, the
same as no answer. When it still fails the day's issues are filed with the EPSS cell `unavailable (lookup failed on
<date>)` and the run warns: a failed lookup is not "no score", and it is no reason to hold
back a finding (6.3). An id that is no CVE reads `n/a (no CVE id; EPSS scores CVEs only)`.
A third read of the open cve issues, their bodies, feeds the step that brings those cells up
to date on a later run, before the reporter: an `unavailable` EPSS cell gets its score, or
`n/a`, once a lookup answers that asked for its id, and the KEV cell of every open issue is rewritten from the
day's catalogue, so a CVE listed after filing reads `yes (listed <date>)`. A scored EPSS
cell is never touched. The step hands the reporter the ids the lookup asked for (`--asked`,
the workflow's `cves.txt`), because an answer says nothing about an id that was not sent: an
open issue whose finding was not in the day's supported reports keeps its `unavailable`
cell until its id is asked again, where it would otherwise turn into `n/a`, a "no score"
nobody looked up. The step's count reaches the job summary through its outputs, printed by
the summary step under its heading. A failed read or edit fails that step by name; the reporter does not
depend on it, so the day's new issues are still filed.

The definition of a digest is read, never taken from the repository's name (cluster 3.7;
finding F25, Req 6.38, 6.41, 6.51). Two definitions can publish to one repository:
`image/valkey-compat` publishes to the valkey repository. The scan step and
`scripts/reattest.sh` both cut the name off the repository (`${repo##*/}`) and handed it to
the compiler and the scanner as the definition, so a valkey-compat digest was compiled,
scanned and tiered against valkey's exception file. The effect was latent: on 2026-12-01
`triage/accepted-risk/` holds `grafana.yaml` alone.

- **Decision (the owner, 2026-11-26): option 2, the build record.** One shared helper,
  `scripts/definition-of.sh <repository> <index digest>`, reads the definition directory from
  the BuildKit SLSA provenance statement each tag-referenced index carries. The index lists,
  per platform, an attestation manifest (annotation `vnd.docker.reference.type` =
  `attestation-manifest`, `vnd.docker.reference.digest` = the platform manifest); its layer
  with the annotation `in-toto.io/predicate-type` = `https://slsa.dev/provenance/v1` is an
  in-toto statement, and
  `predicate.buildDefinition.externalParameters.request.root.request.args["vcs:localdir:dockerfile"]`
  names the directory (`image/valkey-compat`). Read with crane; a failed registry read is
  retried (`definition-lib.sh`, `retry_rest`) before it counts, except a reference the
  registry says it does not hold (`MANIFEST_UNKNOWN`, or `BLOB_UNKNOWN` for the statement,
  both codes measured on ghcr on 2026-12-01), which is refused after the one call: the next
  attempt would get the same answer. An answer that is not one JSON document counts as a
  failed read.
- **Every platform (review of 2026-12-01).** The helper walks the platform manifests the
  index lists, not the attestation manifests it finds, so a platform without a build record
  never passes on its neighbour's; an attestation manifest that refers to a digest the index
  does not list as a platform manifest is refused as well. The index is checked whole
  before any record is read. An index, attestation manifest or statement of another shape,
  more than one provenance layer in an attestation manifest, and a digest that is not
  `sha256:<64 hex>` are each refused in one named line, and such a digest is never handed to
  crane. In all the helper has twenty refusals by name: fourteen for a build record that
  cannot be read as one, four for the answer (the platforms disagree, the value is not
  `image/<one name>`, the definition does not exist, it publishes elsewhere) and two for
  the read (still failing after its retries, not in the registry). An unchecked value from
  the registry is shown as JSON and cut at 200 characters, a verified digest is shown bare,
  and crane's own error line has carriage returns removed and is cut at 500 characters, so a
  refusal stays one line of the workflow log.
- **Not taken:** option 1, looking the definition up from the tag suffix; option 3, one
  repository per definition, which changes the published address of valkey-compat.
- **Trust.** The statement is unsigned. It is bound by the index digest the rescan
  addresses: the index names the attestation manifest and that names the layer, each by
  digest. And the helper answers only when every platform has a statement, every platform's
  statement names the same directory, the value is `image/<one name>`, and that definition's `image.yaml` publishes to
  the repository asked. The value is used as a name, never followed as a path.
- **Measured twice.** On 2026-11-26, for the decision: all 25 tag-referenced digests of the
  six repositories carried the field, superseded ones included. On 2026-12-01: all 30 carry
  it and name a definition that publishes there: grafana 6, hardened-app 2, valkey 4,
  valkey-compat 3 (the seven digests of the valkey repository), the three cert-manager
  images 5 each. On that day all 30 also had one build record per platform, each with
  exactly one provenance layer (27 digests with two platforms, 3 with one).
- **When it cannot be read**, nothing is compiled or scanned under a guessed name. In the
  scan step the helper names the reason and the step names the digest, each of its platform
  manifests is recorded as unscanned and counted as failed, and the loop goes on with the
  next digest; downstream it is a digest with missing reports, as for a failed compile.
  `reattest.sh` asks the same helper for every digest that has its reports, before it
  attests anything; a refusal there fails that digest by name (record
  `failed:"definition unreadable"`), and for a supported digest the lifecycle counts the
  scan report attested earlier to each of its platform manifests where it agrees with
  the day's scan, holding by name each close or reopen where none counts (since
  2026-12-18, task 26.3; before, it withheld the whole day). A digest without
  a build record is refused every day, since a published digest is never rebuilt. The refusals
  of a definition that does not exist or publishes elsewhere come only while another
  definition directory still publishes to that repository: the enumeration takes its
  repositories from `image/*/image.yaml`, so with none left the repository is no longer
  enumerated. Since 2026-12-01 such a pair leaves the tree only with an entry in the removed
  list, and the daily check names the tags left there (the removed list, below).
- **The wiring (option A of the cluster's inventory).** The key of a digest's files stays the
  repository's short name, `<name>__<12 hex>` (VEX directory, compile report, scan reports,
  the re-attestation's work directory), because the re-attestation, the status and the
  lifecycle read the files back under it; renaming it would have changed the Go readers for
  no gain. The definition is a second value that goes to `scripts/compile-vex.sh` (third
  argument) and `scripts/scan-image.sh` (second argument) alone. The two callers must agree:
  the compiler keeps only the suppressions of the definition's own exception file, so a
  re-attestation compiling under another name would drop the accepted-risk statements from
  the document. The tier check (`scripts/check-exceptions.sh rescan`) takes the compile
  reports directory as a fourth argument and reads, for an exception file
  `<definition>.yaml`, the reports of the digests whose compile report names that definition
  in `image`; a file whose definition no compile report names is said so in one warning and
  held to the largest applicable ceiling. The pairing itself fails closed (review of
  2026-12-01): a compile report that cannot be read or names no definition, and a scan report
  no compile report claims, are each an error by name and the check exits 1, because those
  findings would be tiered against nothing. So does a paired scan report that cannot be read
  or is not an object, by name and with its own count line, because its findings would be
  missing from the tiers.

**The removed list (finding F8 of the requirements check; decided 2026-11-24, extended
2026-12-01; 2.31, 2.32).** Every daily check builds its repositories from the `image:` lines
under `image/`, so a repository whose last publisher left the tree dropped out of all of
them with a green run, its tags still pulled by anyone. Measured on 2026-11-24: drill-app,
retired on 2026-11-08, still served three tags on a digest nothing scanned. Measured on
2026-12-01: the registry answers DENIED to an anonymous token request for it, so nobody can
pull without credentials and the first rescan of the check is expected clean.

- **Decision (owner, 2026-11-24).** A `removed:` list in `catalogue-policy.yaml`; validate
  compares a pull request with its base and fails on a removal without an entry; the daily
  checks list the tags of every removed repository anonymously, every page, and report any
  tag still there.
- **Extended (owner, 2026-12-01).** What is compared is the published pair, the definition
  directory and the repository its `image:` line names, not the directory. A changed `image:`
  line leaves the directory in place and takes the old repository out of the checks in the
  same way, and a comparison of directories would not see it. An entry of the base's list is
  kept too, unless its pair is published again, or one pull request could record a removal
  and the next drop the record.
- **The base** is the merge base of the pull request, extracted as files by
  `scripts/base-tree.sh` (`image/`, `catalogue-policy.yaml`, `triage/vex/`), so what `main`
  gained since is not read as a removal. Without a merge base it fails; it never compares
  against nothing. Each file is the commit's blob byte for byte, so no git attribute and no
  line-end setting drops or changes one; a symlink or a submodule at or under the three
  paths, or at `triage`, is refused by name. On both events the step first runs
  `base-tree.sh` on HEAD itself (the merge base of HEAD with itself is HEAD), so the
  extraction that will later read the commit as a base refuses such a head, symlinks and
  submodules alike: it fails its own pull request and cannot reach `main` over a green
  check and block its own repair. Nothing else uses that extraction.
- **A push to `main`** is compared too, with the commit `main` pointed at before it
  (`github.event.before`), so a merge over a red check or a direct push is reported on
  `main`, after the fact. It is reported once, by that push's run: the next push starts from
  the tree without the pair. The base is again a merge base, and from a common ancestor a pair
  that only the overwritten commits held would not be compared. So a push whose previous
  commit is not an ancestor of the new one fails by name, saying that `main` was rewritten,
  and the comparison is made by hand; the committed ruleset refuses such a push to everyone
  but its bypass role. An empty or all-zero previous commit, one that cannot be fetched and
  one whose ancestry git cannot tell each fail as base unknown.
- **The same base holds published VEX claims** (finding F23, Req 6.22). The step that
  extracts it runs `scripts/lint-removed.sh` and then `scripts/lint-vex-append.sh` on it, on
  a pull request and on a push to `main`. Both run and report when the first fails, and the
  step fails if either does. Without a base neither runs and the step has already failed.
- **A wrong entry stays.** No check knows whether a pair ever existed, so an entry for one
  that never did is accepted, and the rule that keeps entries then keeps it: it is checked
  before the merge.
- **An entry may be marked `served_by: upstream`** (2026-12-01), the key's one value, for a
  fork: the repository is upstream's. The daily check skips a repository of which every entry
  is marked, in one plain line; one unmarked entry and it is asked. `lint-removed.sh` reads a
  marked entry like any other. Nothing checks the mark, so on a repository of the fork's own
  it hides tags still served there.
- **One reader of the list**, `removed_pairs` and `removed_upstream` with one validation in `scripts/definition-lib.sh`, refuses
  anything it cannot read (a missing, unknown or repeated key, a pair declared twice), because
  an empty answer would drop the repository again. `published_repository` stays the one
  reader of an `image:` line.
- **Daily**, `scripts/check-removed.sh` runs in a step of its own right after the invariants
  step, under `if: always()`, with no credentials, as the visibility check does. It needs
  neither the enumeration nor a scan, so a failed scan step, which skips the invariants, does
  not skip it. A repository a current definition publishes to is left to the
  rescan. A refusal of the token request or of the first page by the registry itself is an
  answer, nobody can pull: a 401, 403 or 404 whose JSON body has a non-empty `errors` list
  with every code DENIED, UNAUTHORIZED or NAME_UNKNOWN, with no Retry-After header and no
  x-ratelimit-remaining of 0. Anything else under those statuses (a rate limit, a proxy's
  page), a refused later page and every other failure is retried and then fails by name,
  never read as "no tags". The
  first page alone is not enough: measured on 2026-11-26, one page hid the newest valkey tags
  among 530.
- **Trade-offs.** The run stays red until the tags are gone or anonymous pulls are refused,
  and the check cannot remove a tag. A fork that moves its `image:` lines records the
  upstream pairs, each marked `served_by: upstream`, or its daily check asks upstream's
  repositories, red while they serve tags. Not taken: listing the whole registry namespace (kept for later, I1), and documenting
  the limit with a manual step.

`scripts/lint-rescan-reads.sh` holds the shape of all these reads in the workflow (rules R1
to R9). The three reads of the cve issues, the map and the bodies of the open ones and the
dedup's read of every filed one, open or closed (mode `filed`, F76), each go
through `scripts/open-cve-issues.sh` with no fallback, and the re-attestation and the
reporter run only when their read succeeded. For the status issue the shape is the exact
command `answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")` after a `set -e...`
line, without which a failed lookup would not fail the step; the lookup step writes the
whole answer to `answer.txt`, and the publish step runs exactly
`scripts/status-publish.sh "$OUT/status/answer.txt" "$OUT/status/issue.md" "$MONTH" "$OUT/status/previous.md" >> "$GITHUB_OUTPUT"`
after a `set -e...` line, with no fallback and no `gh` call of its own (rule R6, findings
F4, F72, review of PR B finding 3). The status branch is read and committed only through
`scripts/status-branch.sh`, with no fallback, the publish step runs only when the branch was
found, and the job `status-data` alone reads the deploy key that pushes, with no job
holding `contents: write` (rule R6, Req 6.47, 6.67, 6.71). The job `lifecycle-apply` alone
applies the closes and reopens, after that job, with `contents: read` and `issues: write` and
nothing else (rule R6, Req 6.72). For the status step's refusal of a missing or empty
re-attestation record and for the summary's line naming the digests not re-attested today
(rule R6, finding F71) the lint does not stop at the shape: it runs the status step's lines
through the guard, and the summary step's run block, under bash in a temporary folder with
records it makes up, and judges what they do (the owner's decision of 2026-12-06 on the
review of batch 2's pull request C, finding 5: a line that reads right can still do nothing,
`: "::error::..."` exits without a word). For the fill-in step
it is `--asked "$OUT/cves.txt"` beside every `--epss "$OUT/epss.json"`, with the enrich
step's lookup reading the same list (rule R7). The same lint holds the scan step's
call of `scripts/compile-vex.sh` (rule R8): no fallback anywhere in the command, and
inside `if ! `, so a failed compile is a branch the step takes by name. And it holds the
read of the definition (rule R9): the scan step calls `scripts/definition-of.sh`, and each
such command is exactly `if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then`,
the two arguments and no third, with no fallback; every call of `scripts/compile-vex.sh`
carries `"$definition" "$digest"` and not `"$name" "$digest"`; a call of
`scripts/scan-image.sh` exists and every one carries `"$ref" "$definition"` and not
`"$ref" "$name"`, so neither is handed the repository's name; and the workflow file never
holds the text `REATTEST_DEFINITION_OF`, the seam through which the tests replace the helper
in `scripts/reattest.sh` (which says so in one notice line when it is set), because a
replaced helper there would make the two callers disagree. The lint reads text: what the
branch does, that the read comes before the two calls, and that nothing overwrites the
variable between them, is not held by it.

### Upstream bump flow (the operating heart)

The bump is drawn across three lanes: [upstream tracking](../../docs/lanes.md#upstream-tracking), from
the upstream release to the pull request; [the pull-request gate](../../docs/lanes.md#the-pull-request-gate);
and [the release](../../docs/lanes.md#the-release). The daily rescan that turns a new CVE into an issue, and
the issue into a VEX statement or a fix bump, is
[the daily rescan and triage](../../docs/lanes.md#the-daily-rescan-and-triage).

### Chart pins ride the same loop (task 8.7)

The flow above moves `image/` only; nothing in it would ever touch a chart, which is
how the deployed charts drifted a release behind the registry (issue #64). Two
chart-pin regex managers close that: they read the image references in `chart/**`
values against ghcr's docker datasource, capturing tag **and** digest — so a
definition bump and a *same-tag rebuild* both reach the chart (the digest moves even
when the tag does not), with cert-manager's trio grouped into one PR.

A chart-pin PR is also the ordinary trigger for Req 5.6, giving the upgrade spec two
bump shapes: a **chart-version** bump (`chart/<c>/chart.yaml` `upstream.version`
differs from the base branch) and an **image/values** bump (the deployed values file
differs; `e2e.yml` snapshots the base branch's copy and the suite installs that
state before upgrading — `DHC_UPGRADE_VALUES_FROM`). Upgrade re-asserts wait on
**rollout completion** (`checks.WaitRolloutComplete`, #75): during a rolling update
the old ReplicaSet's pods are still Ready and still backing the Service, so without
that gate a crash-looping bumped image passes the exact assertions Req 5.6 exists
for. Chart *versions* (`chart.yaml`) are tracked by a third manager against the native
`helm` datasource (Req 3.11, Decision 8), never automerged; it captures `upstream.sha256`
as the digest, so the archive checksum moves with the version (finding F15); digest-only chart-pin
updates automerge behind the required checks (Req 3.12). Before cluster C they were
hand-pinned and untracked, the gap `chart/cert-manager/chart.yaml` recorded.

### Onboarding a definition (Req 1.13 to 1.16, 5.8 to 5.13; Decision 14)

```
pull request 1: image/<name>/image.yaml + the active_set entry
                + proofs.<name>: {kind: none, reason}
                + smoke.<name>: {args, text} (5.13)
  ─► validate: lint-active-set (the entry names a directory, no group split)
      lint-probes: "<name>: proof none, <reason>" (5.9); no chart, nothing fails
  ─► build gate: the definition compiles; its start prints its text (5.11, 5.12);
      the scan gate names every uncovered finding (6.1)
  ─► e2e: no component, because no chart deploys <name>
  ─► merge ─► main builds, starts every platform, scans, signs, attests, tags ─► a published digest exists
pull request 2: chart/<name>/ (deploys: [<name>], probe: <registration>)
                + the harness.Components entry (test/harness/harness.go)
                + the componentSpecs entry (test/e2e/components_test.go); the e2e
                  refuses a selected chart that has only the first
                + the proofs.<name> entry removed
  ─► chart gate: render + Kyverno (the reference is a digest; the registry is not consulted)
  ─► e2e: plain install against the published digest (no base state on main) ─► the probe
  ─► merge; from here every change rides the chart-pin bump (5.6)
a definition no chart will ever deploy keeps its none entry, named on every run, its
smoke check its only test (5.11); deactivating it removes the entry with its line (5.10)
```

## Components and Interfaces

### image/<name>/ — definitions (Req 1, 2)
One directory per definition; `image.yaml` in native DHI schema (see Data Models). cert-manager
is three sibling definitions (`cert-manager-{controller,webhook,cainjector}`) driven by one
upstream version, with byte-equal source pins enforced across them by `scripts/lint-pins.sh`.
A variant that must be *built* rather than merely tagged gets its own directory,
`image/<name>-<variant>/`, publishing to its runtime sibling's repository
(`image/valkey-compat/`; docs/CONVENTIONS.md, "Naming"). Which of the two built a published
digest is read from the digest's build record (Rescan flow, cluster 3.7).
Consumed by: CI build workflow; watched by: Renovate regex managers.

### chart/<name>/ — adaptations (Req 4)
`chart.yaml` (pinned upstream chart source, exact version and archive sha256), `config/values-hardened.yaml` (image swap to
digest-pinned refs + restricted-PSS securityContext + emptyDir mounts), `README.md` (every
deviation + rationale + compat decision). Consumed by: ct, kind e2e, kyverno gate.
Additionally `chart/hardened-app/` carries the owner's lab chart over unchanged — an owned chart,
not an upstream adaptation (outside Req 4.1), giving Req 5.5's hardened-app probe a deploy path.

### test/ — Go module (Req 5)
Ginkgo v2 suites per component under `test/e2e/`. In CI the step "create kind cluster" of
`.github/workflows/e2e.yml` creates the kind cluster and the suite attaches to it through
`E2E_KUBECONFIG`; run locally with `DHC_E2E=1` (the entry below) and without that variable,
e2e-framework provisions an ephemeral one and destroys it after (`TestMain` in
`test/e2e/e2e_suite_test.go`). Shared helpers
for install/upgrade (upgrade re-asserts gated on rollout completion — see System Flows),
readiness, live securityContext assertion, functional probes. Entry (from `test/`):
`DHC_E2E=1 go test ./e2e/ -args --chart <name>` — without `DHC_E2E=1` the suite is a deliberate
cluster-free no-op so plain `go test ./...` stays fast; CI matrix runs affected components only.

### triage/ — decisions (Req 6)
`triage/vex/*.openvex.json` (hand-authored source, compiled per build, attached with cosign
attest), `triage/LOG.md` (dated decisions: finding → EPSS/KEV → outcome → link),
`triage/upstream/` (dated upstream-behaviour investigations with re-runnable checks under
`checks/`), and `triage/rescan/` (unit-tested Go report generator behind the daily rescan).
Consumed by Trivy gate.

`triage/accepted-risk/<image>.yaml` (Req 6.7–6.12) covers the two treatments VEX
must never express. Risk has four treatments — avoid (drop the component),
mitigate (bump/patch, Req 6.5), transfer (upstream owns the fix), accept (ship
knowingly) — and before this the gate had machinery only for the first two plus
`not_affected`, so a real-and-unfixable finding could block an image forever with
VEX as the only pressure valve. That is VEX-washing, which Req 6.8 forbids.

The split is by *question*: **VEX answers "does this apply?"** — a claim about the
artifact, evidence-backed, attested, no expiry. **accepted-risk answers "what are
we doing about it?"** — a decision about our exposure, and it expires. That
decision is no longer internal: an unexpired exception no source statement
covers compiles to a published `affected` statement carrying its `decided_at`
(Req 6.38); the file stays the internal source of record. Transfer gets no
separate file: while waiting on upstream we are still carrying the risk, so it
is an acceptance with an external owner.

Mechanically these are native Trivy ignorefiles (`--ignorefile`, one per image so
an acceptance for grafana never silently covers cert-manager), composed with
`--vex` in the same scan. Verified against Trivy 0.72.0: a future `expired_at`
suppresses, a past one is silently counted again (and so is one of today: Trivy
drops the entry at midnight UTC at the start of its `expired_at`, seen live on
2026-10-26, LOG 2026-10-25 and 2026-10-26), versionless `purls:` scope to
one package, and suppressions surface in `ExperimentalModifiedFindings` with a
`Source` that distinguishes VEX from acceptance. So **acceptance decays back to
un-triaged on its own** (Req 6.9) — the property that makes it safe. Our glue is
only what Trivy lacks: `scripts/lint-accepted-risk.sh` enforcing required fields,
the policy file's per-severity ceilings (Req 6.49; formerly a flat 90 days),
and that no ignorefile lives anywhere else (Req 6.11–6.12),
plus expiry reporting (Req 6.10), since Trivy logs nothing when an entry lapses.
And the scan hands Trivy no suppression file or policy of its own (Req 6.70): `scripts/scan-image.sh`
starts it with `--config ''`, `--ignore-policy ''` and `--ignorefile` naming the
image's file or nothing, because Trivy 0.77.0 otherwise loads a `trivy.yaml` from its
working directory and follows its `ignorefile:` and `ignore-policy:` keys, and reads
`TRIVY_CONFIG`, `TRIVY_IGNOREFILE` and `TRIVY_IGNORE_POLICY` (measured offline on
2026-12-15, every one of them hiding a finding without the flags and none with them).
Nor any other `TRIVY_*` variable: `TRIVY_SKIP_DIRS` still emptied a report with all
three flags given, so both scripts refuse to start Trivy while a `TRIVY_*` variable other
than `TRIVY_DB_REPOSITORY` is set, or while that one holds anything but the policy
file's `feeds.trivy-db`, naming it (the owner's decision B of 2026-12-15). The conversion of a scan report into the image's
`cosign-vuln` attestation, at release and in the daily re-attestation, goes through
`scripts/convert-vuln-report.sh` the same way (the owner's answer of 2026-12-16): a stray
`trivy.yaml` with `severity: [CRITICAL]` cut a signed record of 22 findings to 6. Two settings
reach a scan from outside the scripts, so the workflow file is where they are stopped (Req 7.10,
the owner's answers of 2026-12-16): `scripts/lint-workflow-policy.sh` refuses an undeclared
`TRIVY_` or `XDG_` name, `HOME`, `BASH_ENV`, an exported shell function or `allexport`
wherever a workflow sets the environment (an `env:` block, a container, a shell line, a run
text, a write to `$GITHUB_ENV`), and the consumer smoke checks the step's environment before
the published recipe, which already runs in an empty folder. The lint reads text, not the
shell's execution: the spellings it cannot see are listed in the manual (the owner's option A).

**The time rule (2026-12-01).** One rule for every time the repository writes or
reads. An instant is an RFC 3339 UTC timestamp to the second. A calendar day
(`decided_at`, `expired_at`, `review_by`, a revocation date) is a plain ISO date,
`YYYY-MM-DD`; the exception lane's three scripts and the compat lint read it through
one reader, `scripts/days.py`, and refuse a value with a time of day by name instead
of cutting it to its day. Every clock has a test seam, `DHC_TODAY`, and timestamps are
compared after parsing, never as text. What prompted it: each of the four scripts
carried its own date reader, and they disagreed. An `expired_at` written with a time
(`2027-02-20 00:00:00`, which YAML reads as a datetime) passed the lint, and the tier
check could not measure it and skipped the entry, reporting a CRITICAL over its
ceiling as nothing to tier. Unix time everywhere was considered and not chosen, for
three reasons: the formats we publish and sign in, OpenVEX and Trivy's report, are
fixed and write RFC 3339; most of our own values are calendar days, which a count of
seconds cannot state without inventing an hour; and records are matched by run id,
not by time. Unix time stays where an outside party hands it to us (GitHub's
rate-limit header, the transparency log's entry time). `scripts/lint-time.sh` holds
the part a text lint can check (UTC on every `date` call, no naive Python clock, one
day reader, no newest timestamp taken as text); the formats and the seams are held by
the suites.

**Which day counts as expired (decided 2026-12-01).** The time rule as first written
left this open; the owner decided it the same day. `expired_at` is the first day
without coverage: Trivy stops suppressing the entry at midnight UTC at the start of
that day, so the day before is the last covered day. An exception is live while
today < `expired_at` and expired when today >= `expired_at`. The reason is one
reading for the lint, the tier check, the compiler and Trivy. Before, the three
scripts kept an entry live through its `expired_at` while Trivy had already dropped
it, so for one day the gate counted the finding while the lint warned `0 days`, the
page said lapsing and the attested document carried the generic uncovered note
instead of the lapse note (LOG 2026-10-25 and 2026-10-26); with one reading that
day of mismatched notes cannot recur. The comparison is written once, `expired()`
in `scripts/days.py`, and the three scripts call it. On the expiry day the lint
now fails with a "has lapsed" line, the rescan's tier check leaves the entry out as
lapsed, and the compiler publishes `under_investigation` naming the lapse. A span
equal to its ceiling still passes: the covered days run from `decided_at` through
the day before `expired_at`, exactly `expired_at` minus `decided_at` days. A
chart's compat `review_by` is not part of this: it is a deadline that still passes
on its own day and fails the day after (Req 4.8). It is also at most
`compat_ceiling` (92 days) after its `decided_at`, the `decided_at` is not after
today, and on a pull request or a push to `main` a `review_by` moved against the
base needs a later `decided_at` (finding F17, the owner's option B of 2026-12-02).

Each entry carries a `blocked:` field stating why avoid and mitigate were
unavailable — presence machine-enforced, content judged at review. It is what
keeps the file from becoming the path of least resistance.

**Per-binary scope (Req 6.7, 6.25 to 6.27).** One file per image stops an acceptance for
grafana covering cert-manager. It does not stop an acceptance for *one binary
inside* grafana covering another, and a repackage image is exactly where that
bites: CVE-2026-27145 is in both `plugins-bundled/elasticsearch/` and
`plugins-bundled/zipkin/`, compiled at different times, fixed by different
upstreams, on different schedules. An entry keyed only on `id` + `purls` matches
`stdlib` wherever it appears, so deciding elasticsearch silently decides zipkin
— the same failure the per-image filename was introduced to prevent, one level
down. Req 6.7/6.11 (6.23/6.24 retired into them) push the scope into the entry via Trivy's `paths:`, so an
exception names the binary whose exposure was actually argued.

Verified against Trivy 0.72.0 rather than inferred, on a two-binary tree built
from the real plugin release assets:

| Behaviour | Result |
|---|---|
| `paths:` scoping one binary | 12 findings → 11; only that binary suppressed |
| no `paths:` key | 12 → 10; **every** instance suppressed |
| globs `dir/*`, `**/dir/**`, `dir/gpx_*` | all scope correctly |
| a path matching nothing | suppresses nothing, no warning, exit 0 |
| suppression record | `Target` = binary, `Statement` = entry, `Source` = file |

Globs matter because the binaries carry an arch suffix. Measured on the
published index, the same finding sits at
`.../elasticsearch/gpx_..._linux_amd64` on amd64 and at `..._linux_arm64` on
arm64. The catalogue publishes amd64 only (Req 2.1), so an exact path is correct
for every scan that runs today and goes silently wrong the moment arm64 returns
(task 9.3, formerly 8.3) or a consumer scans an arm64 image themselves. A path matching
nothing is completely silent, per the row above, so a glob is what keeps that
from becoming a discovery.

The last two rows are why Req 6.26/6.27 exist. The two failure modes are not
symmetric: a *too narrow* path fails safe (nothing is suppressed, the gate stays
red) but is indistinguishable from an untriaged finding, while a *too broad* or
absent path fails dangerous (the gate goes green over a binary nobody decided
about). Req 6.26 catches the first by reporting any exception that suppressed
nothing, which is also the instrument that would catch Trivy ceasing to honour
`paths:` at all. Req 6.27 catches the second by naming the binary in the
suppression table, so over-broad scope is visible in review rather than inferred
from a count. Neither fails the build: an exception that suppresses nothing
leaves nothing uncovered, so Req 6.1 is not the right lever, and the precedent is
the VEX canary warning — make it visible, do not redden an unrelated PR.

**Reachability evidence (Req 6.13–6.15).** Trivy and Grype answer "is this
module linked", never "is the vulnerable code called". Every `not_affected`
statement in this catalogue rested on architectural argument instead — sound and
checkable, but weaker than a measurement, and useless against an advisory like
kin-openapi's fail-open `ValidationHandler`, where applicability turns entirely
on whether one symbol is wired in. `govulncheck -mode=binary` answers a
question between the two: which functions the Go binary holds, as a copy of
their own or as an inlined copy. A module can be linked without the vulnerable
function, and a function compiled in is not yet called; it measures no call.
It runs on the PR path
against every Go binary in the linux/amd64 image: every ELF file of the
exported filesystem, by its first four bytes and whatever its size, that
`go version -m` reads (`scripts/go-candidates.sh`, finding F21, 2026-12-02;
until then only files over 1 MiB were tried, so a small Go binary was never
looked at). The arm64 image is built from the same source at the same module
versions and is not run through govulncheck: a pull request builds
linux/amd64 only, and building arm64 under QEMU on every image pull request
was rejected for a rare per-architecture difference.

Its findings are **evidence, not a gate**: Trivy remains the only thing that
fails a build on a finding. A measuring tool whose findings can also break
CI is a second gate nobody designed, and its false negatives would then
silently pass images. That the evidence exists is gated (finding F21): the
step "govulncheck evidence gate (Req 6.13)" fails the leg by name when the
tool did not install after three attempts, the image could not be exported,
its ELF files could not all be listed, a Go binary produced no output, or a
Go binary could not be read precisely (a refusal of the scan, for example a Go
release whose layout the restore step does not know; Req 6.16). For
example, a listed function present in grafana's binary leaves the pull request
green; a govulncheck that wrote nothing for that binary turns it red, naming
the binary. The JSON per binary is uploaded with the scan reports.

Split like `triage/rescan/`: `scripts/go-function-report.sh` is the pure,
unit-tested part (each binary's list of functions and govulncheck's findings →
per-binary table, one answer per advisory) and the workflow with
`scripts/go-function-scan.sh` is the I/O around it (export the container
rootfs, list its ELF files, keep the Go binaries, give a stripped one its
symbol back, run govulncheck, print). The
answer is the discriminator: listed functions present (compiled in, which is
not a call); the package present with no listed function; no listed package
present, on a binary read precisely a measured absence; or not measured, with
the reason. A stripped binary is read as precisely as any other once its one
symbol is back; govulncheck alone would name every listed function as found in
it, never a module-only result.

Req 6.14 makes the direction one-way on purpose. A present function *forbids*
`not_affected` unless the LOG entry shows every call into it in code the
image's entrypoint never runs (the caller clause); an absent one does not
compel it, because govulncheck reads the functions of one binary and not what
that binary loads or starts (plugins, `exec`).

**Function presence (Req 6.13 to 6.16, 6.69; specified 2026-12-10, task group
23, conductor track go-function-presence_20261210).** Three sentences above were
wrong, measured on 2026-12-10 and corrected in task 23.6. govulncheck's binary
mode reads which functions are compiled into a binary, as a copy of their own or
as an inlined copy, and measures no call. A module-only result on a binary with
its symbol table means that none of the advisory's packages is there, a
measurement of absence. And a stripped binary never looks like that: without its
symbol table govulncheck prints every function the advisory names as found. What
it needs from the symbol table is one symbol, `go:func.*`, the start of the
records of inlined copies, and the runtime keeps that address in its own module
record, which a stripped binary keeps too. So the govulncheck step gains a
restore step of this repository's own, standard library only (ADR 0007,
decision 1): it finds the module record by the address of the
function table, reads the field at the offset the binary's Go release uses (320
up to go1.26, 344 from go1.27), and prints the address; objcopy gives the symbol
back to the exported copy, and govulncheck, pinned and unedited, reads that
copy. On three stripped binaries of this catalogue its answers then equal a
reader of the function table, function by function. A binary of a Go release the
step does not know, or whose own symbol table names another address, is not
measured and fails the evidence gate by name; govulncheck's fallback, which
prints every function as found, is never read. Advisories Go's database lacks
are OSV records under `triage/go-advisories/`, one per advisory, naming the fix,
read by govulncheck as a second, local database. The report says per finding:
listed functions present, naming each; the package present with no listed
function; no listed package present; or not measured, with the reason. The
findings stay evidence, never a gate. Keeping the symbol table in this
repository's own builds was the other route (10% of grafana server's size, and
no help for the plugins Grafana strips); a reader of this repository's own on
govulncheck's table code gave the same answers and is not drafted, because it
carries third-party code with one file changed.

**Function presence on every published platform (Req 6.73, 6.74; specified
2026-12-24, task group 27, conductor track arm64-function-read_20261224).** The
step above reads a pull request's build, linux/amd64 alone, while a compiled
statement names every platform manifest of its image (6.29). Which functions a
binary holds can differ by processor, so an absence shown on amd64 is no reading
of arm64. Built 2026-12-24 (task 27.3), the track's four drafted answers
standing since the owner merged them without a comment: the pull request that
adds a statement with justification `vulnerable_code_not_in_execute_path` also
reads the published images that statement's products name, a product's version
being a tag of its repository and a product without a version naming every
release tag of each definition that publishes there
(`scripts/statement-images.sh`, added as `scripts/lint-vex-append.sh` counts
it). Each tag is resolved to its platform manifests as the daily enumeration
does (`scripts/image-manifests.sh`), each manifest is pulled by its own digest,
and the same two scripts read it (`scripts/go-function-published.sh`), in a job
on a runner of that manifest's processor, so `objcopy` is the runner's own.
`build.yml` carries it in three jobs, one that lists the manifests and one read
job per processor, because `scripts/lint-workflow-policy.sh` holds each job's
runner to a declared value. The read jobs set up Go as the rescan does and
install govulncheck at the build step's pin; the listing job installs `crane` as
the release does. The read's step is not `continue-on-error`, so it needs no
gate step behind it: each failure ends it with a line that names the manifest,
and the build gate takes the three jobs as success or skipped.
The restore step's table gains the processor: a pair of Go release and processor
is read only where the suite builds a program for it and finds the address its
symbol table names, and every other pair is refused by name. A binary that
cannot be read fails that pull request, never main. A tag nothing is published
under yet is reported not measured and fails nothing, and an absence or
call-site claim is not recorded for it. Built 2026-12-24 (task 27.4):
`scripts/lint-log-anchors.sh` asks such a claim, recorded on the rule's day
2026-12-24 or later by its own timestamp, for one cited report per product and
platform, the platforms being those its image's definitions declare (asked of
`scripts/definition-lib.sh`). A cited report is one line of the log with the
run's number and the heading the read prints, in a section the statement cites
or, for a report read later, on any line that names the statement's id: neither
a published statement nor a written entry is edited, so a definition that gains
a platform is answered by a later entry. A claim on a structural basis measures
no binary and is not asked, and a product no definition publishes for a
platform is refused. The lint holds that a report is cited for each platform,
the reviewer that it shows what the claim says (ADR 0007, decision 3). Not taken: a read at
every release, whose report has no row for an advisory published later, and the
daily rescan, which would export every platform image every day (the owner's
choice of 2026-12-24).

**The notice names each advisory (Req 6.77; built 2026-12-26, task 30.2,
conductor track notice-and-release-names_20261226).** The notice on each Go
binary counts the four answers and goes on, for each row of the report, with
`; <id> (<aliases>): <answer>`, the answer one of the four fixed texts and the
reason of a `not measured` row left to the report. One script,
`scripts/go-function-notice.sh`, writes it for the published images and for a
pull request's own build. A notice is held to 4,000 bytes, below the 4,096
characters at which GitHub's runner cuts it silently. The rows are named newest
first by number, so what is left out are the oldest ids, and a last part
counts them: `; <n> of <m> advisories left out`. The longest report known, 42
rows for grafana's server, takes 3,004 characters. A report the script cannot
read gives no notice at all and a red check: the read's own leg, or the
evidence gate of a pull request's build, whose step runs without `-e` and would
otherwise lose the notice with nobody told (the owner's choice of 2026-12-26;
its price is that a fault in the notice can hold up an image that is fine).

**Statement identity (Req 6.17–6.22).** A VEX statement that matches nothing is
indistinguishable from one that worked, so `scripts/lint-vex-product.sh` checks
the identifiers Trivy compares: the product is a `pkg:oci/` purl naming a real
definition (6.17), its `repository_url` equals that definition's `image:` (6.18),
and subcomponents are versionless so they survive an upstream bump (6.19).

A product name is resolved through each definition's `image:`, never through its
directory — Trivy builds the name from the scanned image's RepoDigest, and a
built variant publishes under its runtime sibling's repository
(docs/CONVENTIONS.md, "Naming"; the tag carries the variant per Req 2.3). So one name can resolve to more than one
definition, which is why 6.20 holds a new claim's version against the tags of
every definition publishing that repository (or the version of a published claim it follows); the tag is then what separates them,
and `scripts/compile-vex.sh` is what enforces it per build (6.30). Whether the tag
is published is asked of a new claim alone, by `scripts/lint-vex-append.sh`, which
has a base to tell new from old; `lint-vex-product.sh` asks that it has the form of
a tag, because a published claim keeps its tag after the bump (6.22, finding F23).
Both refuse a file whole when an identifier in it holds a control character (0 to 31,
or 127), which could shift the fields of a record or forge an output line; a status
with one is neither `not_affected` nor `fixed` (6.39). One reader for
that mapping, `scripts/definition-lib.sh`, shared by the two lints, the compiler
and `build.yml`'s affected-definitions step: a reader that misses resolves to the
directory name, which Trivy never produces, and reports as a clean compile.

**Source is not what a scanner sees (Req 6.28-6.30).** `triage/vex/` holds
hand-authored *source*, and `scripts/compile-vex.sh` renders it per build into
what Trivy is actually given. The split exists because the two have
irreconcilable requirements: source has to be reviewable by a human and stable
in git, while a product identifier has to be a string Trivy matches, and Trivy
builds that string from the image's **RepoDigest**.

Measured on `grafana:13-alpine3.23`, one real finding, one statement each:

| Product identifier | Status | Suppressed |
|---|---|---|
| `pkg:oci/grafana@13.0.4-alpine3.23` (tag) | `fixed` | **no** |
| `pkg:oci/grafana@sha256:b6987eb…` (digest) | `fixed` | yes |
| `pkg:oci/grafana` (versionless) | `fixed` | yes |
| `pkg:oci/grafana` (versionless) | `not_affected` | yes |

So the tag form the earlier design prescribed matched nothing, silently. That
went unnoticed because the one `fixed` statement written under it covers a
finding that had already vanished from the scan, so it never had to suppress
anything. Compilation is what makes the two requirements compatible: the author
writes a tag, the compiler emits the digest.

Version in *source* is therefore a scope, not an identifier:

- **a tag**, published when the claim is added, means the claim is about that release. `fixed` must carry
  one (6.21), because a remedy is always about particular versions.
- **no version** means the claim holds for every build of that image.

Only tags are admissible in source (6.20). A digest in source would be a claim
nobody can review and would go stale at the next rebuild of the same release.

**Versionless is a decision, not a default (Req 6.20; 6.31 retired into it).** The two scopes answer
different questions and neither is right for both kinds of `not_affected`:

- *structural* claims do not depend on a version. "This image runs Grafana's
  dashboard server, which never starts a Prometheus server, so the disclosing
  handler is not routed" is as true of 14.0 as of 13.0.4. Re-arguing it every
  release is churn that teaches nothing.
- *dependency-graph* claims do. "This build does not reach the vulnerable
  symbol" rests on what this release happens to link, and 14.0 may link
  something else entirely.

Left to a default, every statement drifts to versionless, because that is what
suppresses most and costs least to write. So a versionless product must say in
`status_notes` why its claim survives a version change, marked with the literal
token `version-independent:` so the rule is checkable rather than a matter of
taste. It is written into `status_notes` rather than a custom field because it
stays inside standard OpenVEX and because a consumer reading the statement
wants that sentence too.

What this rejects is a versionless claim nobody defended. A tag-scoped claim
needs no such note: its scope already says what it covers.

The compiler then does two things per build: it drops any statement whose tag is
not a tag of the image being scanned (6.30), and it rewrites every surviving
product to that image's digest (6.29). Dropping is what stops a claim outliving
the release it was argued about, which is review finding 2.4: under the old rules
a versionless `not_affected` stayed the latest statement for its own product
forever and suppressed on versions nobody had examined. Rewriting is what makes
the statement match at all.

It also subsumes the qualifier-stripping the gate did inline for trivy#9399,
since the compiler already rewrites the identifier — one tested transform from
source to scan input instead of a `jq` expression in YAML.

**Compilation reports itself (Req 6.32, 6.33).** The rescan resolves the digest
from the registry, and that lookup can fail — a credential problem, a tag that
moved. A compile that fails writes no report: none of the digest's platform
manifests is scanned, each is recorded as unscanned, and the run fails by
their names (time rule review of 2026-12-01, finding 5; until then the scan
ran with no VEX applied, which shows every decided finding as open again).
A compile that succeeds can still apply nothing, and from outside that looks
like one that applied everything: a digest whose statements were all dropped
suppresses nothing, and the findings it should have excused are deduped away
by their own already-open issues, so the run is green with an empty issue set
either way. That is the inert-versus-correct
problem again, one level up from the statements themselves.

So `COMPILE_VEX_REPORT` makes the compiler emit JSON beside its prose — image,
digest, counts, and one record per drop with its reason — and the rescan renders
it into the run summary. JSON rather than grepping the log, because a summary
built on prose breaks the first time the wording changes. A drop is usually
correct, being a claim scoped to another release or a statement about another
image, but it is still what a reviewer has to see: from counts alone a
wrongly-scoped claim and a correctly-scoped one look the same.

**What is attested is compiled too (Req 6.34).** Publishing VEX exists for
consumers, and a consumer feeds the attested predicate to their own scanner. A
source document attested raw carries a tag, which matches nothing — so the
artifact we publish for other people would be inert for exactly the audience it
is for. The release path compiles against `steps.build.outputs.digest` before
`cosign attest`. Attestation is the ideal case for a digest: it is bound to one
immutable artifact, so a compiled predicate stays correct for it forever, with
none of the staleness that makes a hand-written digest wrong in *source*.

Compiling there also replaces the `jq` name-match that step used to decide which
documents belong to this image. That is the compiler's image filter, already
tested. One as-built behavior reverses here: the compiler used to write no
document when nothing matched, and now an empty document is written and
attested (measured acceptable across the toolchain in ADR 0003), so every
published digest carries its exactly-one OpenVEX attestation (Req 6.43).

**Which tags count (Req 6.30).** "A tag of an image being scanned" is a property
of the artifact, never of the definition. The two drift by design: a definition
describes the release it would build *now*, while the registry holds the release
published *last*. The rescan therefore resolves each declared tag against the
registry and keeps only those pointing at the digest it scanned. Passing the
definition's tags instead suppressed a `fixed` claim written for 13.1.1 on a
published 13.0.4, which is the exact failure 6.30 exists to prevent, arriving
through the caller rather than the compiler. `build.yml` is not exposed to it:
it scans the image it just built, so its `meta.outputs.tags` really are that
image's tags.

Req 6.22 keeps a superseded claim on the record. OpenVEX documents hold multiple
timestamped statements and consumers take the latest per (vulnerability,
product), so a superseded claim is retained rather than deleted: the artifact
carries what we argued, when, and what replaced it. Compilation is also what
makes that work, because both statements now compile to the *same* product
identity — the build's digest — so the later timestamp actually supersedes.
Under the old split they named different products and superseded nothing.

**How Req 6.22 is held (finding F23, 2026-12-01).** `scripts/lint-vex-append.sh`
compares `triage/vex/` with the base of a pull request or of a push to `main`:

- **The claim is frozen whole** (the owner's decision of 2026-12-01, the strict rule
  of F23; it replaced option A of the same day, under which the version and the texts
  could move). Everything a statement says about a product stays: the version,
  `status_notes`, `impact_statement` and its own timestamp included. VEX is
  additive: an OpenVEX document is a sequence of statements, each overriding the
  previous, and vexctl replays them in time order. The rule fails 4 of the 10 commits
  to `triage/vex/`, version bumps, and that is the point: they rewrote published
  claims.
- **A version bump appends.** The old claim stays at its tag, and the compiler goes on
  applying it to a digest that carries the tag. Where a claim holds on the new version
  a new statement names the new tag, with a later timestamp. Where none holds, nothing
  is appended: the compiler drops the old one for the new digest (6.30) and the finding
  is open. Retiring one of two definitions of a repository (valkey, valkey-compat)
  changes nothing either: the claim stays at its tag.
- **A new claim names a published tag**, if it names a version (6.20): one that a
  definition of the head lists and whose repository ends in the product's name. Or the
  version of a base claim, in any file, about the same vulnerability and product, so a
  claim at an old tag can be followed at that tag. A base claim is never asked, its
  release may be gone from the definitions.
- **A new claim is later**, by the statement's own timestamp, than every published
  claim about the same vulnerability and product, in any file. The document's
  timestamp never counts, because `compile-vex.sh` discards it. The product is the
  purl's type and name: version, qualifiers and subpath are ignored, because the
  compiler drops them. A new claim of a UTC day later than tomorrow is refused,
  because it would lock its subject until that day.
- **A base that cannot be read fails** with exit 2: a file that is no OpenVEX
  document, or a `triage` or `triage/vex` that is there and is no readable
  directory. An absent one has no claim to lose.
- **A claim about a removed repository may go** once the removed list names it
  and no definition of the head publishes to it. This follows from Req 6.17,
  which refuses a statement about an image no definition publishes.
- **A claim that was wrong from the start is corrected by a later statement**
  (closed 2026-12-01, the owner's decision: VEX is additive). The claim may not change or
  go; an `under_investigation` correction follows it, and Req 6.39 admits that status in
  source as a correction only. `lint-vex-product.sh` holds the shape: the identical product
  @id and subcomponent set as a `not_affected` or `fixed` claim in a file the compiler reads
  (a top-level `*.json` of the lane, no dotfile), a strictly later timestamp, both read from
  the statements' own timestamps because the compiler discards the document's (a correction
  without one refused by name, a claim without one no earlier claim; the same instant refused,
  because Trivy then decides by array order), `status_notes` saying why, and no
  justification, impact or action statement.
  Example: the `not_affected` of 2026-10-21 for CVE-2026-100349 on grafana
  `13.1.7-alpine3.23`, subcomponent kin-openapi, and its correction of 2026-12-01. A
  versionless claim that a later release breaks is corrected the same way, at its
  versionless product. The correction needs no `version-independent:` reason: 6.20 asks it
  of a claim, which hides findings on releases nobody examined, and a correction hides
  nothing.
- **What a correction does.** `compile-vex.sh` carries both statements into the document
  unchanged and reads a finding as Trivy does. Every surviving product is rewritten to the
  build's digest, so Trivy sees one product: for the finding (the CVE id on one package) the
  surviving source statements whose subcomponents name that package, or name none, are read
  together, whichever source product they named, and the newest decides, compared as
  instants. A `not_affected` or `fixed` answers, an `under_investigation` takes the
  answer back; at one and the same instant the statement earlier in the list decides
  (below). A correction is the newest when written, because `lint-vex-append.sh` asks a new
  statement to be later than every published one about the vulnerability and the image, so
  the finding is reported again and published as any unanswered finding, `affected` under a
  live exception, `under_investigation` from the scan report otherwise. A `fixed` or
  `not_affected` later than the correction is a new claim and answers again. This is not
  "as if the claim had never been written" when another claim covers the same finding: a
  correction takes the answer back from every covering claim in a build where it survives,
  and from none in a build where it does not. Example: CVE-2026-100349 with an earlier
  versionless `not_affected` on kin-openapi beside the claim at `13.1.7-alpine3.23`, and
  only the latter corrected. A build tagged `13.1.7-alpine3.23` keeps all three, the
  correction is newest, the finding is reported. A build of another release drops both
  statements at that tag (6.30), and the versionless claim, left alone, still hides the
  finding. So every claim on the finding that is wrong is corrected, the versionless one at
  its versionless product, where its correction survives in every build. The pull request
  with a correction carries the exception or the fix where the finding is in the gate's
  aperture, else the scan gate fails the build.
- **The status data after a correction** (`triage/rescan/status.go`, `readDigest`). The
  corrections and the claims before the latest correction are not the decision (at its own
  instant, a claim after it in the list counts as before it, a decided statement before it
  as later, as Trivy reads a tie): a decided statement later than the latest correction
  decides; otherwise what is left (the derived `affected` or `under_investigation`)
  decides, and nothing left is undecided. Where the package is undecided the statement read
  is the latest correction, the one Trivy reads, unless a derived `under_investigation`
  names a lapsed exception (6.41): that one says why the finding is reported again and is
  read before it. First seen is still the
  earliest timestamp among all the package's statements, the corrected ones included, so
  the row on the status issue and the page reopens without its clock restarting.
- **Grype reads the oldest statement.** Grype 0.120.1 takes the first matching statement,
  so a Grype user still sees a corrected claim as hiding the finding. Noted in
  `tasks/todo.md`; no wrapper, by the owner's decision of 2026-12-01.
- **A new claim at a floating tag is refused** (closed 2026-12-01, the owner's decision,
  option A). A tag such as `13-alpine3.23` is in the definition's `tags:`, and a claim
  at it would apply to every later release that takes the tag over, unexamined.
  `lint-vex-append.sh` (A4) refuses a new claim at a tag that another tag of the same
  definition continues (the same suffix, more version components beginning with its own)
  and names the exact tags behind it, `13.1.7-alpine3.23` here. A claim that holds for
  every release is versionless with its reason; a published claim at a floating tag can
  still be followed at that tag.
- **Limits.** Four things pass this lint:
  - the published-tag check runs once, against the base: a claim at a version that is not
    published, merged over a red check, is red on that push only. From then on it is a
    claim of the base, which is not asked and which a later claim may follow;
  - two pull requests can drop a claim through the removed exemption: the first
    moves the `image:` line with its entry and deletes the claim, the second
    moves the line back;
  - two new claims that contradict each other at one time, because a new claim
    is compared with the base alone (a `not_affected` and a `fixed` both hide the
    finding; a correction at the time of its claim is refused by the product lint);
  - aliases are not compared: a vulnerability under another of its names is
    another subject.

That ordering is measured, not assumed. The first three rows are against the
published image with one real finding; the others were measured on 2026-12-01 with
Trivy 0.76.1 on the published hardened-app 0.1.0 image and one real finding:

| Document | Result |
|---|---|
| earlier `not_affected`, later `affected` | reported, not suppressed |
| same, array order reversed | reported, not suppressed |
| earlier `affected`, later `not_affected` | suppressed |
| earlier `not_affected`, later `under_investigation` | reported, not suppressed |
| same, array order reversed | reported, not suppressed |
| earlier `fixed`, later `under_investigation` | reported, not suppressed |
| `not_affected`, then `under_investigation`, then `fixed` | suppressed |
| `not_affected`, then `under_investigation`, then `not_affected` | suppressed |
| same time, `not_affected` first in the array, then `under_investigation` | suppressed |
| same time, `under_investigation` first in the array, then `not_affected` | reported, not suppressed |

So Trivy orders by `timestamp`, not by array position, and not "affected always
wins". Only at one and the same time does the array decide: the later in the array
lost, the earlier decided. `compile-vex.sh` and the status data read a tie the same way. So a tie is refused: a new claim at the time of a published one fails the lint
(two new ones at one time are a limit, above). Which means supersession is load-bearing rather than decorative: on the
published 13.0.4 image the later `fixed` statement won over the earlier
`not_affected`, and suppressed the finding under a claim that is false for that
release. Getting 6.30's tag set right is what stops that.

### .github/workflows/
`validate.yml` (yamllint/conventions/lints), `build.yml` (PR build + scan gates; main: release),
`chart.yml` (ct lint + kyverno over rendered charts), `e2e.yml` (kind matrix),
`renovate.yml` (cron at most every six hours by Req 3.1, configured every four hours in `catalogue-policy.yaml`), `rescan.yml` (daily; opens issues).

**Platforms: every declared platform as built since task 9.3 (2026-09-02; Req 2.1 as amended 2026-08-22, Req 2.22).** The release arm scans each platform manifest of the pushed digest by its own digest and the rescan enumerates and scans every platform manifest of every tag-referenced digest daily, so arm64 returned once both existed; the PR gate stays amd64. The history that ordered it: the catalogue built and
published both arches until 2026-08-04, when measurement showed nothing ever
scanned the arm64 half. Every scan step in `build.yml` is `pull_request`-gated
and the PR gate builds amd64 only, while `rescan.yml` passes no `--platform`, so
Trivy resolves the published index to the runner's own architecture. arm64 was
therefore built, pushed, signed, SBOM'd and attested with no gate ever reading
it, which is the concrete case in review finding 1.3. Shipping one platform was
the cheap correction; scanning two was the larger change, deferred to task 8.3
(absorbed by task 9.3 on 2026-08-22 and built on 2026-09-02; the first full
sweep is recorded in triage/LOG.md the same day).

Measured on the published `grafana:13-alpine3.23` index, both platforms carry an
identical HIGH/CRITICAL set (11 each, same CVE, package and version), so nothing
is known to be hiding in the arm64 image. That is one observation on one day
rather than a property: apk metadata is per-arch and a fix can land on one arch
before the other.

Definitions keep `platforms: [linux/amd64, linux/arm64]` and their per-arch
pins, and `verify-arch-pins.sh` keeps verifying both. The definitions do support
arm64; the release path publishes one platform. Keeping the pins exercised is
what makes task 9.3 (which absorbed 8.3) a build-matrix change rather than archaeology.

**Cluster A (2026-08-21) states the condition for arm64's return as criteria
rather than a deferral:** Req 2.8, 2.20 and 2.22 (2.20 in its sense of 2026-08-21;
today per-platform scanning is Req 2.8 at release and Req 2.22 daily, and Req 2.1
builds every declared platform) make per-platform scanning in both
the release-time scan and the rescan the precondition for building every
declared platform, and Req 2.22 makes the rescan enumerate every catalogue tag
daily, so the ten pre-2026-08-04 tags that still resolve to never-scanned arm64
manifests (measured in the review, F9) are scanned in place with their
signatures intact. The re-point first specified here was withdrawn on
2026-08-22: cosign signed only the index digests, measured in the independent
review (finding 1.2), so a re-pointed tag would have served an unsigned,
unattested manifest.
Task 8.3 is absorbed by task 9.3. The release arm itself changes shape under
Req 2.7 to 2.9 (push by digest, scan, sign, attest, then tag; Key Design
Decision 6), and `build.yml` gains a `schedule:` trigger for the daily rebuild
(Req 2.14) with publish-on-change (Req 2.15 to 2.17).

Both paths use `type=gha` build cache (per-image scope) so repeat builds of a
large upstream (cert-manager) reuse the Go module + compile layers.

### scripts/install-* — the pinned toolchain (Req 7.5, 7.6)

Every third-party executable a workflow installs is pinned to an exact version
**and** verified against a checksum recorded in this repository, and every pin
carries a Renovate manager. The context that makes both halves load-bearing is
CVE-2026-33634 (March 2026): 76 of 77 `aquasecurity/trivy-action` tags repointed
to a credential stealer and a malicious trivy release published under
already-adopted version numbers — so a version pin alone verifies nothing, and
`curl … main/install.sh | sudo sh` (which `build.yml`/`rescan.yml` originally
ran, on runners holding registry tokens and cosign signing permissions) is a
floating tag with a shell attached. Installs run as the runner user into
`$RUNNER_TEMP/bin`; none of these tools ever needed root.

Two installers, deliberately siblings rather than one generalisation:
`install-scanners.sh` has the tested contract "both scanners (trivy, grype)
verified before either installs", which the gate depends on;
`install-tool.sh <kind|kyverno|helm|ct|syft|crane|vexctl|cosign|lychee>` installs exactly one tool per call,
including helm's nested-tarball member and ct's `etc/` lint configs from the
same verified bytes. The checksum control varies by ecosystem, chosen rather
than uniform: recorded sha256 for release binaries (the two scripts), the Go
module sumdb for `govulncheck` (compiled from source via the proxy), npm
registry integrity for the renovate/json5 test installs, and
`pip` with `--require-hashes` over `.github/requirements-ci.txt` for every
python package CI touches, called by `scripts/setup-tools.sh` right after the
checkout (Req 7.43, 7.44).

The split with Renovate is deliberate: managers bump the *version* (pin
scripts, `# renovate:`-marked workflow env pins, the requirements file), and
the checksum/hash refresh **stays human** — a bump PR fails its own install
until the new digests are recorded, which is the design working, not a defect.
A checksum that updates itself would verify nothing. (Tasks 1.3 and 8.6;
issues #54/#55/#63/#74.)

**As built, corrected 2026-09-09 (review disposition D4).** The pin surface had
four holes the paragraph above did not admit. cosign arrived through the
`sigstore/cosign-installer` action with an exact version and no checksum recorded
here, and no manager could match its line (register row P1); it is now the eighth
tool in `install-tool.sh`, its sha256 recorded and verified against the release's
checksums file and, by hand, against its keyless signature (the certificate
chaining to the Fulcio root in sigstore/root-signing, cosign's release identity in
the SAN), and the pin-script manager tracks it. The 25 SHA-pinned Actions received
no bump because only the regex managers were on; the built-in `github-actions`
manager is now on, under the three-day age rule, with a rule ordered after the
github-tags automerge so Action bumps are reviewed, never automerged. The e2e
probe image was a mutable Docker Hub tag with a comment claiming a digest; it is
now the curl project's own multi-arch image on GHCR, pinned by digest in
`e2e.yml`, pulled by digest and loaded into kind under its tag (a loaded image
cannot match an index digest), with a regex manager of its own. The two Go
modules (`test/`, `triage/rescan`) were untracked since task 6.1 despite the
config's own note; `gomod` is on with `gomodTidy`, the Renovate image installing
the Go version go.mod names. And the fixture suite, which had counted "exactly
one dep" around the unmatched cosign marker, now sweeps every `# renovate:` marker
in a file some manager reads and fails when one resolves to no dependency, the
check that names cosign on the tree as it was.

## Data Models

Definition schema: native `dhi.io/build` syntax (ADR 0001), validated by the frontend itself
compiling each changed definition in CI. Abridged from `image/grafana/image.yaml` as built:

```yaml
# syntax=dhi.io/build:2-alpine3.23@sha256:…        # digest-pinned frontend
name: Grafana 13.1.x
image: ghcr.io/mm-weber/dhc/grafana                # publish repository (VEX product identity)
variant: runtime
tags:                                              # block style: lint-pins refuses tags: [...]
  - 13-alpine3.23
  - 13.1-alpine3.23
  - 13.1.3-alpine3.23
platforms:                                         # release path currently ships amd64 (task 9.3)
  - linux/amd64
  - linux/arm64
vars:
  GRAFANA_SHA256: '#{ target.arch == "amd64" ? "…" : "…" }'   # per-arch pin, Renovate-managed, each half 64 hex
  VERSION: 13.1.3
contents:
  repositories:                                    # apk repos + keyring; a dhi.io line is /main only
    - https://dhi.io/apk/alpine/v3.23/main
    - …
  packages:
    - alpine-baselayout-data
    - ca-certificates-bundle
    - tzdata
  builds:                                          # build stages: files (pinned URL + spdx),
    - name: grafana                                # pipeline (runs), outputs (uid/gid targets)
      contents:
        files:
          - url: https://dl.grafana.com/grafana/release/13.1.3/grafana_13.1.3_<build-id>_linux_${target.arch}.tar.gz
      pipeline:
        - name: verify checksum                    # sha256sum -c against GRAFANA_SHA256
        - name: extract and stage
accounts:
  run-as: nonroot
  users:
    - name: nonroot
      uid: 65532
      gid: 65532
os-release: …                                      # image identity
paths:                                             # writable-path inventory → chart emptyDirs
  - path: /var/lib/grafana
    uid: 65532
entrypoint:
  - grafana
  - server
  - …
ports:
  - 3000/tcp
```

## Error Handling

| Failure | Response | Requirement |
|---------|----------|-------------|
| Definition violates schema/pinning | validate.yml fails naming the rule and reference | 7.2, 1.6, 7.4 |
| Upstream bump breaks build | PR stays red; failure is the triage/fix work, documented in CONVENTIONS | 2.5 |
| Renovate mis-parses a pin | regex managers carry unit fixtures in repo; dashboard shows detection state | 3 |
| kind flake / timeout | no automatic retry (matrix `fail-fast: false` isolates components; rerun is manual); diagnostic logs uploaded as artifacts | 5.7 |
| Trivy DB outage | PR gate hard-fails (retryable); daily rescan skips and counts each platform manifest whose scan failed, and its last step fails the run naming each one; no issue is filed for the outage | 6, 2.22 |
| The VEX compile of a digest fails in the daily rescan | one error line names the digest; none of its platform manifests is scanned without its VEX, each is recorded as unscanned and counted as failed, and the scan goes on with the next digest; the last step fails the run naming each one, the re-attestation skips that digest that day and the lifecycle sees incomplete evidence, as for a failed scan | 2.22, 6.3, 6.42 |
| The definition of a digest cannot be read from its build record in the daily rescan: the index lists no attestation manifest, a platform manifest has no build record or an attestation manifest refers to a digest the index does not list, the index, an attestation manifest or the statement is not of the expected shape, an attestation manifest has no provenance layer or more than one, a digest is not `sha256:<64 hex>`, the field is missing or empty, the platforms disagree, the value is not `image/<one name>`, the named definition does not exist or publishes to another repository, a registry read still fails after its retries, or the registry says it does not hold the reference (refused at once, no retry) | `scripts/definition-of.sh` names the reason in one error line and the scan step names the digest in another; nothing is compiled or scanned under a guessed name, each of its platform manifests is recorded as unscanned and counted as failed, and the scan goes on with the next digest; the last step fails the run naming each one, the re-attestation skips that digest that day and the lifecycle sees incomplete evidence, as for a failed scan. When the scan step could read it and the re-attestation's own read fails, `scripts/reattest.sh` fails that digest by name before it attests anything for it; red run, the status withheld that day; for a supported digest the lifecycle counts the scan report attested earlier to each of its platform manifests where it agrees with the day's scan and holds by name each close or reopen where none counts, every other action applied (since 2026-12-18, task 26.3; before, the whole day's lifecycle was withheld) | 2.22, 6.3, 6.42; 6.38, 6.41, 6.51 |
| A previous OpenVEX document the registry shows on a digest, or cannot say whether the digest carries one, cannot be read through verification | the read is made up to three times; then the re-attestation fails that digest by name and does not re-attest its document; red run; the lifecycle holds nothing for it, its scan reports having been attested before the read (since 2026-12-18, task 26.3; before, the whole day's lifecycle was withheld); the status, the issue and the page built for every definition, that digest shown not re-attested today and its findings held (since F71, 2026-12-05) and marked held | 6.40, 6.58, 6.63 |
| An attestation write to the transparency log still fails in the daily re-attestation after its retries (cosign's own four tries, three attempts 15 seconds apart) | the re-attestation fails that digest by name and its earlier attestation stands; red run; when the write was a supported digest's scan report, the lifecycle counts the report attested earlier to each of its platform manifests where it agrees with the day's scan and holds by name each close or reopen where none counts, and when it was an OpenVEX document it holds nothing (since 2026-12-18, task 26.3; before, the whole day's lifecycle was withheld); the status, the issue and the page built for every definition, that digest shown not re-attested today and its repository's held findings marked held since the day their clocks were last computed, with the reason. Seen first on 2026-12-11, run 48740732431: six digests, 53 writes tried again | 6.42, 6.43, 6.54, 6.63 |
| The cve issues cannot be read (the map of the open ones for the compile, or the ids of every filed one, open or closed, for the dedup) | the read is retried, then its step fails by name and leaves no file; without the map nothing is attested or re-attested and no status or page is published that day, and new issues are still filed when the dedup's read succeeds; without the dedup's read no issue is filed that day | 6.3, 6.37, 6.65 |
| The month's status issue cannot be looked up (the call fails or answers with no JSON list, after its retries) | the lookup step fails by name and writes no previous data, never "no status issue yet"; no status issue, status artifact or page is published that day, the inactive definitions are not checked, and no second status issue is opened | 6.46, 6.47, 6.67 |
| The status branch cannot be read, or its index names a file that is missing or does not parse | the read fails its step by name and is never "no branch yet", so the clocks never start afresh; no status, no commit to the branch and no page that day | 6.47, 6.67 |
| The status data cannot be committed to the status branch | the job `status-data` fails by name with nothing pushed and the branch as it was; the next run carries the clocks forward from the commit before | 6.47, 6.67 |
| The run makes no status commit (it fails, or no status was built) although closes, reopens or label changes were decided | the job `lifecycle-apply` applies none of them, names each as not applied and is red; the next run decides again | 6.72 |
| A `gh` call fails on one issue being closed, reopened or relabelled | the job `lifecycle-apply` names the issue and the call, applies the others and is red | 6.72 |
| The lookup cannot answer without losing or splitting a month's history: more than one issue carries the status marker without a month marker, a month marker is not `YYYY-MM`, two issues name one month, an issue names a month later than the run's, or the month's issue is closed | the lookup step fails naming each issue and picks none; no status or page that day, every day until the owner has removed the extra markers, corrected the marker or reopened the month's issue | 6.46, 6.47, 6.67 |
| On a month's first status, the month's issue cannot be created, or an earlier issue cannot be commented on, retitled or closed | the create comes first: a failed create changes nothing and the next run rolls over again; a failed comment, retitle or close fails the publish step (`scripts/status-publish.sh`) by name after the month's issue exists, and the next run's lookup lists the issue left open to close, the legacy one also as `legacy K`, so its title is set then | 6.66, 6.67 |
| Two rescans run at once on a month's first day (the 06:17 schedule and a dispatch) | the workflow's concurrency group `rescan` (`cancel-in-progress: false`) queues the second until the first ends, so the month's issue is created once; without it both would create one and the lookup would refuse the pair from the next day | 6.66, 6.67 |
| The served status data is not this run's after the page deployment | the read-back compares `generated_at`, a UTC timestamp to the second, twelve times ten seconds apart; then the page job fails by name. An earlier run of the same day does not pass | 6.62 |
| The EPSS lookup still fails after its retries (every kind of failure is retried), or its answer is cut by the API's page size (`total` larger than the rows it holds) | the day's new issues are filed with the EPSS cell `unavailable (lookup failed on <date>)` and the run warns, not red; the first later run whose lookup answers and asks for the id fills the cell in on the open issue | 6.3 |
| The ids the EPSS lookup asked for (`cves.txt`) are missing or unreadable | the lookup script ends with exit 2 naming the file and the enrich step fails, so no issue set is built; on a day the lookup answered, the step that fills in the cells refuses by name without the list and edits no open issue | 6.3 |
| The KEV file downloads but holds no list, or its `count` differs from the list's length | refused like an outage by every reader, the script naming the file and the Go reader the reason: the pull request gate fails, the rescan's tiers are not evaluated, the reporter and the status end without output, so no open issue is edited and no issue set or status is built that day | 6.59, 6.60 |
| The bodies of the open cve issues cannot be read, or an edit of one fails | the step that fills in the EPSS and KEV cells fails by name and edits no further issue; the day's new issues are still filed | 6.3 |
| New CVE on published image | issue with severity/EPSS/KEV → VEX statement or fix-bump PR | 6.3–6.5 |
| Release-time scan yields no report for a platform manifest, or leaves one unscanned | release arm signs nothing, attests nothing, tags nothing; red run naming the scan | 2.26 |
| Uncovered finding at release time | default: stated as `under_investigation` in the attested VEX, release completes; fail-closed setting on: nothing signed, attested or tagged, red run naming the finding | 2.12, 2.13 |
| Scheduled rebuild with an unchanged package set | discarded before any push under the `on-change` publish policy; digest equality logged as the reproducibility measurement | 2.15 |
| A tool the publish-on-change comparator needs (docker, cosign, jq) is missing from PATH | the comparator refuses (exit 2) naming the tool, the rebuild leg fails, nothing is published or discarded; a missing tool never reads as a package-set difference | 2.15, 2.16 |
| Repository or catalogue tag refuses an anonymous pull | daily invariants step fails the rescan run naming it | 2.21 |
| A pull request, or a push to `main`, takes a published pair (definition directory, repository) out of the tree without an entry in the removed list, drops an entry whose pair is not published again, or keeps one for a pair the tree publishes | validate.yml fails naming the directory and the repository; a removed list that cannot be read fails naming the entry | 2.31 |
| The base of a pull request or of a push is unknown, cannot be extracted (no merge base, a symlink or a submodule in it), has a removed list that cannot be read, or publishes no pair; or a push rewrote `main`, so the commit before it is not an ancestor; or the head holds a symlink or a submodule at or under the compared paths or at `triage` | the step fails by name, nothing is compared and nothing passes | 2.31 |
| A repository of the removed list that no current definition publishes to still serves a tag to an anonymous consumer | the daily step "removed repositories serve no tag" fails the rescan run naming the repository, the count and the first five tags, every day until the tags are gone or it refuses anonymous pulls | 2.32 |
| The tags of a removed repository cannot be read (a 401, 403 or 404 that is not the registry's own refusal included) | the request is retried, then the daily step "removed repositories serve no tag" fails the rescan run naming the repository; never read as no tags | 2.32 |
| Tag-referenced digest rejected by the verification policy, or the control digest admitted | daily invariants step fails the rescan run | 2.24 |
| Rendered verification artifact, workflow cron, job permissions, dispatch inputs or, from task 21.3, a workflow's environment values, or, from task 21.5, a job's runner drift from `catalogue-policy.yaml` | validate.yml fails naming the artifact or value, a runner by its workflow and job | 7.9, 7.10 |
| `catalogue-policy.yaml` carries a key its schema does not name, lacks a required key or carries a value the schema does not admit (from task 21.2) | validate.yml fails naming the key by its dotted path | 7.12 |
| `catalogue-policy.yaml` declares no transparency log address, or no address for a feed a script asks (from task 21.3) | the script that reads the key stops naming it, sends no request and writes no artifact; no default is read | 7.13 |
| A policy file carried from a third party under `policies/` differs from its recorded checksum, or has none (from task 22.5) | validate.yml fails naming the file | 7.14 |
| A definition's `image:` names a repository outside the declared registry namespace, or the definition has no such line (from task 21.4) | validate.yml fails naming the definition, its image and the namespace; a build job refuses the same, through the same script, before anything is built | 7.15, 2.2 |
| An active definition has no product record, a record names a definition outside the active set, a kind or a proof the code does not know, a source address that does not fit the record's kind, or a stated proof other than the record's (from task 21.6) | validate.yml fails naming the definition and the word, the address or both proofs | 7.16 |
| A signer identity or a provenance expectation of the policy file names another repository than its source repository, its control lies outside its registry namespace, or a definition's home address, bug-report address or source annotation names another repository (from task 29.2) | validate.yml fails naming the file and the line | 7.18 |
| A tracked file outside the list of records and fixtures still names the former repository or the former registry namespace when the rename command ends, other than in the address of a past event (from task 29.3) | the command exits non-zero naming the file and the line; what it wrote stays in the work tree, for the maintainer to finish or to discard | 7.20, 7.19 |
| A workflow names a secret or an environment the policy file does not declare for it, or the file declares one that no job of that workflow names (from task 32.2) | validate.yml fails naming the workflow and the name | 7.10, 7.7 |
| A workflow reads secrets without naming one (`toJSON(secrets)`, a computed index, `secrets: inherit`), or a job's environment is given by an expression or holds no plain name (from task 32.2) | validate.yml fails naming the workflow, the job and what was written, whatever the policy file declares | 7.10 |
| GitHub does not hold a declared secret, a declared environment or one of the settings the preflight command asks for (from task 32.3) | the command exits 1 naming each one, what GitHub holds instead and where a person sets it; nothing is changed | 7.22, 7.21 |
| GitHub refuses or fails a read the preflight command needs (from task 32.3) | each line that read serves is reported as not read, with the permission GitHub's answer names, and none as held; where nothing is missing the command exits 2 | 7.23 |
| The preflight command cannot start, or stops on an error of its own (from task 32.3) | it exits 3 with one line on standard error: a start that cannot succeed sends no request, and an error of its own is named by its kind while its text is withheld; no line of such a run is a verdict | 7.21, 7.23 |
| A check or a suite of validation fails on a copy of the tree reduced to one active definition | the job of that copy fails naming the copy and each failing check or suite; the tree itself is unchanged | 7.26, 7.25 |
| A Go binary built by a Go release whose layout the restore step does not know, or whose own symbol table names another address than the one found (from task 23.5) | the binary is reported not measured with its Go version and is not read by govulncheck's fallback; the step "govulncheck evidence gate (Req 6.13)" fails the leg naming it | 6.13, 6.16 |
| An entry under `triage/go-advisories/` is not an OSV record, names no package or no function, or names no fix (from task 23.4) | validate.yml fails naming the entry | 6.69 |
| A pull request adds an execute-path statement and a Go binary in a published platform manifest it names cannot be read precisely, or that manifest cannot be pulled or exported (from task 27.3) | the binary or the manifest is reported not measured by name, a binary with its Go release and processor; the read's own leg fails naming it, and the build gate with it | 6.73, 6.16 |
| Such a statement names a tag nothing is published under (from task 27.3) | the tag is reported not measured by name and nothing fails; an absence or call-site claim for it has no report to cite and is refused by the anchor lint (from task 27.4) | 6.73, 6.74 |
| An absence or call-site statement recorded from 2026-12-24 on cites no report for a platform of a published image it names, or names a product no definition publishes for a platform (from task 27.4) | validate.yml fails naming the statement, the image and the platform | 6.74 |
| A definition gains a platform after such a statement was recorded (from task 27.4) | validate.yml fails naming each such statement and the new platform until a later log entry carries that report on a line that names the statement's id; the statement and its entry stay as recorded | 6.74, 6.22 |
| The advisories of one Go binary do not all fit its notice's 4,000 bytes (from task 30.2) | the notice names as many as fit, hand-written ids first and then the newest, and its last part states how many are left out of how many; the job summary holds every row | 6.77 |
| A notice on a Go binary cannot be written, because its report holds a row of another form, an input error or no binary (from task 30.2) | the script names the binary and the line and prints no notice of that report; the read's leg, or the evidence gate of the pull request's own build, is red | 6.77 |
| The enumeration that gives the reporter each digest's tags is missing or cannot be read, or lacks a scanned image (from task 30.3) | the step that builds the issue set fails by name and no issue is filed that day, never one whose row silently lacks its releases; the next rescan files it | 6.75 |
| The repository names of a new cve issue do not all fit its body's 60,000 bytes (from task 26.6) | the row holds as many names as fit, in order, and a second row states how many are left out of how many; a later close of that issue on absence is graded `resolved:absent` and its comment and evidence file say why, with the count | 6.75, 6.56 |
| The body of a new cve issue is over 60,000 bytes with no repository named (from task 26.6) | the row names none, the second row states the count, and the issue is still handed to the filing step; a refusal there is the next row | 6.75 |
| GitHub refuses one new cve issue, or the call that files it fails (from task 26.6) | the filing step names that finding's id in an `::error::` line, files every other issue of the day and is red; the finding has no marker on GitHub, so the next rescan that still reports it files it and none is filed twice | 6.76 |
| The issue set handed to the filing step is missing, empty as a file, or no list of issues (from task 26.6) | the script refuses by name with exit 2 before `gh` is called, never as "nothing to file"; nothing is filed and the step is red | 6.76 |
| A version found in an SBOM is not written in a form the scanner is known to read: Go's `go1.28rc1`, `(devel)`, a package type without a form, a component without a package URL (from task 26.7) | it is not handed to the scanner and shows nothing: the package's line reads "no fix shown: the scanner is not known to read go1.28rc1 (sha256:…)", a close on absence is graded `resolved:absent`, and the evidence file's `answer` for it is `not read` | 6.78, 6.56 |
| The scanner still reports the finding on a version found, for example re-rated below the policy's severities so the day's scan no longer lists it (from task 26.7) | the close is graded `resolved:absent`; the package's line names that version, its manifest, the severity and the fixed versions of that day | 6.78, 6.56 |
| The scanner no longer reports the finding on the version an issue recorded: the control is silent (from task 26.7) | its silence on the versions found shows nothing: the close is graded `resolved:absent`, the line reads "the scanner no longer reports … on that version itself", and the control's `answer` is `not reported` | 6.78, 6.56 |
| The control check gives no answer for a document: the scanner fails on it, the answer is not a scanner's answer, or the document on disk differs from the one the decision wants (from task 26.7) | the close is held, not graded: the issue stays open, is listed in `held` and named in an `::error::` line; the check step is red; the next rescan decides again. Reopens and covered closes go on | 6.78 |
| The scanner answers the known pairs of `triage/control-pairs.cdx.json` otherwise, or the check ran with another scanner version or database date than the run records (from task 26.7) | no answer of that day is read and every close that needs the check is held, each named in an `::error::` line. A pair answered otherwise turns the check step red, naming the pair; another scanner version or database date is named by the decision step in an `::error::` line of its own | 6.78 |
| A version found at a close was reported for the issue's finding on an earlier day, is still held and is no longer reported: the database stopped listing it | it shows no fix: the close is graded `resolved:absent`, the package's line reads "no fix shown: the scanner reported … on a version found now and no longer lists it: go1.26.11 (sha256:…; reported until 2026-12-20)", and the evidence file's entry for that version carries `reported_until` | 6.79, 6.56 |
| The record of an issue does not cover its whole open time: the issue was open before the record began, it was reopened, or more than 60 hours passed without the scanner being asked in full | no fix is shown: the close is graded `resolved:absent`, the line names the day the record began and the day the issue was filed, or the day until which it was complete, and the evidence file's `record` says `complete: false` | 6.79, 6.56 |
| The record of the run before cannot be read: the status branch was not fetched, or `seen-versions.json` is no record | every close of which a recorded package would otherwise read fixed is held, not graded: the issue stays open, is listed in `held` and named in an `::error::` line. Nothing is written over the file; a file that is no record is named in an `::error::seen versions:` line each day until it is put back from the status branch's last good commit or removed. Reopens, covered closes and closes that read `resolved:absent` for another reason go on | 6.79 |
| The status branch holds no `seen-versions.json`: the first run, or the file was removed | a record begins that day with one entry per open cve issue, none complete, and nothing is held; those issues later close as the row on a record that does not cover the whole open time says | 6.79 |
| The scanner gives no answer for a document of an issue that stays open, the daily question | nothing is added to that issue's entry that day and nothing is held; the check step is red as for any document without an answer; that day is missing from the record, and a second one in a row leaves the entry not complete | 6.79 |
| An active definition declares a proof of kind none | validate reports it by name with its reason on every run; nothing installs it | 5.8, 5.9 |
| The policy file declares an unknown proof kind, a proof for a non-active name, a none without a reason, a reason of more than one line, or a none for a definition a chart deploys | validate.yml fails naming the entry or the chart | 5.10 |
| A start of an image does not print its definition's smoke text within 60 seconds | the build fails at the start naming the definition and the platform, the start's first and last lines under it, each behind a mark so none opens a workflow command; on main nothing is scanned, signed or tagged and the pushed digest stays untagged | 5.11, 5.12 |
| An active definition has no smoke check, a check names a definition outside the active set, or a check has no text | validate.yml fails naming the entry | 5.13 |
| A tag-referenced digest carries more than one OpenVEX attestation | daily invariants step fails the rescan run naming it; the next re-attestation replaces | 6.44, 6.45 |
| Exception expiry exceeds its ceiling for the finding's severity or KEV status | validate.yml fails (outer ceiling), the scan gate fails naming the exception (tier), the rescan reports it daily (KEV status moved) | 6.11, 6.50, 6.51 |
| An exception's `decided_at` or `expired_at`, or a compat decision's `decided_at` or `review_by`, carries a time of day or is otherwise not a plain `YYYY-MM-DD` date | refused by name, never cut to its day and never skipped: validate.yml fails (the accepted-risk lint, the compat lint), the tier check counts the entry as a breach in the gate and the rescan, and the VEX compiler writes no document | 6.7, 6.11, 6.50, 6.51, 4.5, 4.8 |
| A scan report handed to the VEX compiler carries no creation time that reads as a time | the compiler refuses naming the report and writes no document; exceptions are never measured against the wall clock | 6.38, 6.41 |
| A VEX source statement records a status the lane does not author | validate.yml fails naming the statement | 6.39 |
| An exception lapses (today reaches its `expired_at`, the first day without coverage) | its `affected` statement is replaced by `under_investigation` with the original first-seen timestamp; the finding re-reds the gate | 6.9, 6.41 |
| A `cve` issue's finding is gone or covered on every supported digest | the rescan closes it, evidence named, label graded (`resolved:fixed` only on SBOM proof; `resolved:absent` names scanner and database versions), never with a judgement; the comment is short and links the whole evidence at its commit | 6.52 to 6.56, 6.72 |
| A closed issue's finding returns as a reported finding on a supported digest | the rescan reopens that issue, history intact, its comment linking the evidence as on a close | 6.57, 6.72 |
| Authenticity signal fails at bump time | refresh task writes no field and names the signal; Renovate may still open its own one-line edit, which the version-coherence lint turns red | 3.8, 7.4 |
| Pinned checksum, served bytes and API statement disagree at PR time | verify-arch-pins fails naming all three values per architecture | 3.9 |
| Daily authenticity re-verification mismatch | rescan run fails; issue filed labelled as a supply-chain signal | 3.10 |
| Daily authenticity re-verification cannot read an origin | rescan run fails naming the definition, the origin and the HTTP status or transport error; the record says not measured (`ok: null`); no issue filed | 3.13 |
| Compat review-by date passes | validate.yml fails on any PR until re-decided; rescan reports it daily | 4.8, 4.9 |
| Compat review-by date more than the compat ceiling (92 days) after its decision date, a decision date after today, or a review-by date moved against the base of a pull request or a push without a later decision date | validate.yml fails naming the decision (lint-compat.sh; the base comparison in the F8 step) | 4.8 |
| Definition names a dhi.io repository off the /main path | validate.yml fails naming the repository | 1.12 |
| Private vulnerability reporting found disabled | daily invariants step fails the rescan run naming it | 9.3 |
| Committed ruleset differs from the live ruleset | daily invariants step fails the rescan run naming each difference | 9.9 |
| A catalogue tag references a revoked digest | daily invariants step fails the rescan run naming that tag | 9.7 |
| A suppression from the authoritative scanner does not land in a declared consumer | portability block names the divergence, informational unless `consumers.gating` is true, when the pull request leg, the rescan and the smoke test fail on it (finding F34); the daily smoke test otherwise fails the run only on a failed instruction step or a suppression missing in its authoritative consumer | 9.12, 9.13 |
| A portability block is not written (the authoritative report cannot be normalised, or `vex-portability.sh` writes no section) | the pull request leg, the rescan's portability step and the smoke test fail by name, naming the image or digest; a block is counted only when its section exists (finding F33) | 9.12 |
| revocations.yaml violates its schema | validate.yml fails naming each violation | 9.6 |
| An exception's reasoning reference or a statement's log citation resolves to no LOG.md heading | validate.yml fails naming that reference | 9.18 |
| A pull request bumps a definition outside the active set, or a chart adaptation deploying no active definition | validate.yml fails naming it | 1.16 |
| An active definition declares no functional probe | validate.yml fails naming that definition | 5.8 |
| An active set splits a byte-equal pair or a grouped monorepo | validate.yml fails naming that group | 1.18 |
| An active-set entry names no definition directory | validate.yml fails naming that entry | 1.19 |
| A ruleset of the default branch lets Renovate's identity bypass a rule, or GitHub's answer holds no such field, or it cannot be read (from task 34.13) | the run fails before Renovate starts, naming the ruleset: exit 1 for a bypass, exit 2 for an answer not read | 3.17 |
| A changed line of a Renovate pull request is not admitted; or it adds, deletes or renames a file, changes a mode, or holds a second commit or a commit of another author (from task 34.14) | no approval; the job's earlier approval is withdrawn; the file and line or the reason is named; the job stays green and the pull request waits for a maintainer | 3.19, 3.18 |
| A value a Renovate pull request writes differs from what its origin states: a digest the registry does not state for that tag, a commit whose signal does not verify (from task 34.14) | no approval, an earlier one withdrawn, and the job fails naming both values | 3.19 |
| The approval job cannot read a pull request's change whole, or an origin it asks (from task 34.14) | no approval, an earlier one withdrawn, and the job fails naming what was not read; never read as admitted | 3.19 |
| A workflow's `go-version` line cannot be rewritten in place after a Go module update (from task 34.2) | the task exits 1 naming file and line and changes no file; the pin lint stays red on that pull request | 3.20 |
| In the merge command a required check fails, a check or an approval is missing at the declared time's end, a rebase meets a conflict, or the branch moved since it was read (from task 34.16) | the command stops, merges neither that pull request nor a later one, and names the reason and each number left | 7.30 |
| A pull request's own change differs after the merge command's rebase (from task 34.16) | nothing is pushed; the command stops naming each file that differs | 7.29 |
| GitHub reports a pull request as blocked although every check the merge command read is green (from task 34.16) | no merge request is sent and GitHub's state is named; the bypass is never used | 7.28 |
| A file the checksum command downloaded differs from a published checksum, or its signature does not hold (from task 34.5) | the command exits 1 naming both values and prints no line to record | 7.33 |
| A publisher states neither a checksum nor a signature, or a statement cannot be read (from task 34.5) | the command says so for that file, never calls it verified and prints no ready line; a statement not read ends the run with exit 2 | 7.34 |
| A manager of `renovate.json5` captures a checksum line of a pinned tool or a hash line of a Python package (from task 34.4) | validate.yml fails naming the manager and the pin | 7.35 |
| A record of past events in the list of records and fixtures has no treatment for a seed, or one that is none of the three (from task 35.2) | validate.yml fails naming the record | 7.37 |
| The seed command is given a directory that exists, or finds a record without a declared treatment (from task 35.3) | the command refuses before it writes anything, naming the cause; the root it reads is unchanged | 7.40 |
| A check or a suite of validation fails on the seed of a pull request's tree (from task 35.5) | the seed's job fails naming the seed and each failing check or suite; the tree itself is unchanged | 7.42, 7.41 |
| The policy file declares the catalogue closed and the README or the security policy lacks the date, the successor's address or the statement that nothing follows (from task 35.6) | validate.yml fails naming the document | 9.23 |
| A job that runs this repository's scripts does not install the pinned tools right after its checkout (from task 37.2) | validate.yml fails naming the workflow and the job | 7.44 |
| A job's runner label names no operating system version, such as `ubuntu-latest` (from task 37.5) | validate.yml fails naming the workflow and the job | 7.46 |

## Testing Strategy

### Unit Tests
- Renovate regex-manager fixtures (does this pin string parse?); schema negative cases; TDD on any fallback-renderer glue (per repo CLAUDE.md).

### Integration Tests
- Req 5 suite: per-chart install on kind → Ready ≤5min → live securityContext assertions → each deployed active definition's declared functional probe (reference registrations: Certificate issued; grafana HTTP health; valkey SET/GET; hardened-app 200) → upgrade path on bump PRs (both shapes, chart-version and image/values, re-asserts gated on rollout completion).

### E2E / Pipeline
- kyverno CLI over every chart's rendered manifests (digest, registry, the restricted Pod Security Standard on the pod and every container) on each PR, `ct lint` on owned charts only: install-level verification lives in the kind e2e suite, not `ct install`; trivy gate with compiled VEX; full bump-flow rehearsal via one deliberately stale pin per component.

### Live drills (Req 7.11, Decision 13)
- `docs/live-evidence.md`: one row per mechanism the criteria name, its first live exercise and the evidence (run, issue, pull request, registry state). Task group 16 fills the empty rows through the drill definition and one-run switch flips; a row no drill reaches without harming consumers names its reason instead, and a row the owner carries to the successor names that decision (Decision 13 as amended 2026-12-25; built by task 28.2).
- Drill inputs (task 16.8, track kev-drill-input_20261023): a `drill` choice on `rescan.yml`'s `workflow_dispatch` substitutes a declared value for one run, the KEV feed address first (`kev-outage`, an address under the reserved `.invalid` domain; `kev-synthetic`, a feed of this repository naming the drill definition's HIGH for task 16.3). The input's allowed values are declared in `catalogue-policy.yaml` (`workflows.<wf>.inputs`, held by `lint-workflow-policy.sh`, Req 7.10) and the substitutes in its `triage.drills` map (read by `triage-policy.sh drill-feed`); the run prints the drill in its summary. A drill run attests scan reports as any dispatch does; what else it publishes depends on the drill. With `kev-outage` the fetch fails, the run is red by name and publishes no issue set, status or page. With `kev-synthetic` the feed is read, and the issue set, the status and the page publish with the KEV column from that feed; the run is red only when an exception breaches the 14-day KEV tier, by name. The next scheduled run reads the declared feed and publishes (docs/user-manual.md, "Crons and cadence"). The gate's half is a drill branch, never merged, whose policy file names the outage address.

## Security Considerations

- Non-root 65532 everywhere; restricted PSS enforced twice (chart overrides + kyverno gate). The gate (Kyverno's nineteen published pod security policies, carried unedited in `policies/pod-security-vpol/` since task 22.5, where `policies/require-nonroot.yaml` with `validate.podSecurity` at level restricted, version v1.32, held it until then) reads the pod and every container, init and ephemeral container included (finding F16); the exact UID and GID 65532 and the read-only root filesystem are asserted by the e2e on live pods (Req 5.4). Since task 22.5 (Req 7.14, specified 2026-12-09, built 2026-12-16) the gate's standard is Kyverno's own published pod security policies, nineteen files of the kind Kyverno 1.20 runs, carried unedited at one named commit, because that release runs no `validate.podSecurity`; each carried file is held to its recorded checksum, and one that differs fails validation by name. Rejected: the controls copied into a file of this repository's own (23 validations in 73 expressions to keep in step by hand), a subset of the standard (the option not taken for finding F16), Kubernetes' checker library called from a script of this repository's own (today's exact check, but code of our own and no Kyverno policy for the third subject of Req 4.6), and the Kyverno pin held at 1.19
- Everything digest/checksum-pinned; floating tags fail CI (Req 1.6). `lint-pins.sh` reads a definition as YAML, flow style included: every `uses:` value, every image reference in `vars:` (top-level or under a build) and every var named `*_REFERENCE` or `*_IMAGE` whatever its value needs its digest (`uses: golang:1.25-alpine`, `GOLANG_REFERENCE: dhi.io/golang:1.27` and `GOLANG_REFERENCE: golang:1.25-alpine` fail, `go/build@v1` is the frontend's action form and passes); a `git+` source needs a version ref and a 40-hex commit `checksum:` in its own entry, read from the parsed YAML (`#main` fails, and so does a `git+` entry without a `checksum:` even when a later file has one); a tarball url needs `${target.arch}` and both 64-hex pins, amd64 first (an arm64-first pin fails by name), each pin piped with the download's `files:` path into a `sha256sum -c` step, every https download carrying that `path:` (grafana without its `verify checksum` step fails naming `GRAFANA_SHA256`, without its `path:` naming its url), and `verify-arch-pins.sh` fails such a definition when it finds nothing to verify; a `dhi.io` repository line passes only as `https://dhi.io/.../main`, the host matched in any case and with a port (`https://DHI.io:443/apk/alpine/v3.23/security` fails) (review F5, F6, F7)
- cosign keyless via GitHub OIDC — no long-lived signing keys; PAT stays in `.keys/` (gitignored)
- What a signature means (review F1, F6): the `build.yml` release job on `refs/heads/main`
  built, scanned and signed this digest; an OpenVEX attestation from `rescan.yml` on
  `refs/heads/main` restates its triage status later and signs nothing. Neither asserts that a
  second human reviewed the change. Consumers verify exactly those identities (Req 2.23 to 2.25, as
  specified; the README's substring pattern, which admits any identity containing the
  repository path, stays until task 9.6 lands)
- SLSA Build level (Req 9.19; Decision 15; task group 18): Build L1 is claimed for this
  repository's digests, measured against SLSA v1.2. Since 2026-11-18 each release made while the
  provenance mode is not `off` also attests
  provenance of L2 grade (generated by GitHub's provenance service from the job's signed
  identity token, signed under the release workflow's identity, verified by the release before
  the tags, coverage reported daily). The claim follows the provenance mode, per level: Build L1
  where provenance exists, is distributed with the digest and is checkable by a stated step,
  Build L2 and above only where the verification policy demands them (Req 9.19 as reworded
  2026-11-30). This repository's mode is `report`; the successor is
  to declare `required` from its first release and claims Build L2 from then (task 12.1).
  `SECURITY.md` is the statement of record
- The published set is defined, not implied (Req 2.10, 2.11): tagged, signed, attested. A digest
  no tag references is frozen. As specified, every published digest is scanned before it is
  tagged (Req 2.7 to 2.9, task 9.1), and every catalogue repository and tag is checked daily
  to answer an anonymous pull (Req 2.21, task 9.4; two of six repositories were private on
  2026-08-21 while the README said otherwise, fixed by hand the same day)
- Private repo + private GHCR through the build phase (Req 2.4 — its WHILE clause ended at the
  2026-08-13 go-live); repo public under MIT since then, and the GHCR packages anonymously
  pullable: one package measured on 2026-08-19 (unauthenticated manifest fetch returned 200),
  all six since 2026-08-21 (the production-readiness review found two still private). No
  secrets in definitions

## Delivery Plan (3 workdays, cut line explicit — historical)

*This is the MVP plan as drawn on day 0, kept as a record. It was executed 2026-07-18 →
2026-07-21; the operating period since then grew tasks 7.4–8.7 (risk-treatment lane,
reachability evidence, VEX compilation, variant convention, toolchain pinning, chart-pin
tracking), which no day below plans for.*

- **Day 1**: skeleton, CONVENTIONS, validate.yml; host spike of `dhi.io/build` (3h box → decision A/B); hardened-app + cert-manager definitions building, signed, pushed; stale pins set.
- **Day 2**: Renovate live (first real bump PRs incl. staged major); grafana + valkey definitions; cert-manager + grafana chart adaptations + kyverno gate.
- **Day 3**: Ginkgo/kind suite across all four; triage lane + first real VEX; valkey chart; README narrative (lab → catalogue arc); cron left running.
- **Cut from tail**: valkey chart → valkey image → grafana upgrade-test depth. **Never cut**: operating Renovate, one full chart adaptation, one real VEX decision.

## Development Process

Per repo CLAUDE.md: requirements writing in EARS (this spec), progress managed in scalable bits
with the agent-orchestration plugin, TDD wherever coding applies (renderer glue, test helpers).
Heavy operations (builds, kind, pushes) run in GitHub Actions or on the operator host — never in
the restricted devcontainer (an operating convention; Req 8 retired 2026-08-26).
