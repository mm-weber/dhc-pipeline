# RFC 0002: The substrate as a choice, Docker Hardened Images or Wolfi

Date: 2026-12-06 · Status: **proposed: an RFC for discussion, not decided** · Requirements: none yet (ten draft criteria below; a step taken from this RFC gets its own conductor track with EARS criteria) · Measured at commit b04ef80 (#481) · Builds on [RFC 0001](rfc-0001-modularity.md) (steps 3 and 4), design Decisions 9, 11 and 15, [ADR 0001](0001-build-layer.md) and [ADR 0005](0005-slsa-provenance-verifier.md)

## Context

**The question.** The owner asked on 2026-12-06 how to cut this repository
into units so that the base the images are built on can be swapped for an
open-source alternative, and what a build step with apko and Wolfi has to
fulfil so that the SLSA claim still holds.

**The working assumption (the owner's, 2026-12-06).** The project aims to be
an open-source, extensible set of workflows that anyone can run for their own
supply chain, on a substrate they choose: Docker Hardened Images or Wolfi.
Everything below is argued under that assumption. Without it, option A is the
cheaper answer.

**Words used here.**

- **Substrate**: what the images are built from and with: the build tool, the
  builder images, the package source and its signing key (the README's word).
- **Build tool**: the program that turns a definition into an image. Today it
  is `dhi.io/build`, which runs inside BuildKit. For Wolfi it is apko, which
  assembles an image from packages and runs no build commands.
- **Swap point**: a place where the pipeline asks for something through a
  fixed contract, so that two implementations can stand behind it.
- **Adapter**: the one folder that knows a specific substrate.
- **BuildKit's record**: the unsigned provenance statement BuildKit attaches
  inside the image index.
- **GitHub's statement**: the signed provenance statement the release job
  gets from `actions/attest-build-provenance`.
- **Label**: a key and a value stored in the image index (an OCI annotation).
- **Lock file**: apko's list of exact package versions and checksums.

**How each statement is marked.**

- **measured**: counted at b04ef80 with a small script; the method is named;
- **read**: read in a named file, in this repository or in an upstream
  repository fetched from GitHub on 2026-12-06;
- **inferred**: a reading of the counts or of a file, not a count;
- **not tried**: only a build can settle it.

**What was read upstream.** SLSA `releases/v1.2` at ae7fc76 (the commit the
SLSA track cites), `chainguard-dev/apko` at 7e919dd (v1.5.7, released
2026-12-04), `chainguard-dev/melange` at cb960fd, GitHub's documentation page
`content/actions/concepts/security/artifact-attestations.md`, Renovate's
manager list `lib/modules/manager/api.ts`, and the README of `wolfi-dev/os`.

**What was not done.** Nothing was built or run. No image was made with apko,
and no registry was written to. The points only a build can settle are listed
under "Not tried".

## Today

**In short.** The design already names this swap point (Decision 11, Req
1.17, the trust table's alternative "apko plus Wolfi"), and no code builds
it. Everything after the push is free of Docker Hardened Images. Before the
push the build tool reaches into the pipeline in four places, and after it
two scripts read BuildKit's record.

### What each part knows about the substrate

| Part | Lives in | Knows Docker Hardened Images | Reads BuildKit's record |
|---|---|---|---|
| Declared values | `catalogue-policy.yaml` and its readers | no; none of its 97 settings names the build tool | no |
| Definitions and build | 7 `image/*/image.yaml`; in `build.yml` the `dhi.io` login (`:229`) and the two build steps (`:375`, `:447`) | yes, fully | writes it |
| Definition rules | `lint-pins.sh` (the definition part), `lint-accounts.sh`, `verify-arch-pins.sh`, `check-authenticity.sh` | yes: written against the build tool's file format | no |
| Version tracking | `renovate.json5`, `renovate.yml`, `refresh-definition.sh`, `refresh-grafana.sh` | partly: 4 of 14 custom managers target `image/*/image.yaml`; the group rule at `renovate.json5:581`; the registry credentials at `renovate.yml:77` | no |
| Identity (repository, tags, platforms) | `definition-lib.sh` | reads the build tool's file; 3 more reads sit in `build.yml` (`:267`, `:294`, `:302`) | no |
| Release with status | the steps of `build.yml` after the push; `scan-image.sh`, `compile-vex.sh`, `package-set-diff.sh` | no: they work on the pushed digest | `apply-tags.sh` does |
| Triage records | `triage/vex/`, `triage/accepted-risk/`, `triage/LOG.md` | no | no |
| Rescan and status | `rescan.yml`, the Go module `triage/rescan` | no | `definition-of.sh` does, for `reattest.sh` |
| Charts and deploy proof | `chart/`, `test/`, `policies/` | no: charts pin registry digests | no |
| Governance and document lints | the ruleset, `lint-governance-policy.sh` and others | no | no |

| What | Count | Kind | How counted |
|---|---|---|---|
| Scripts that touch a definition | 26 of 69: 20 name `image.yaml` in code, 6 reach it only through `definition-lib.sh` | measured | non-comment lines of the 68 shell scripts and one Python helper in `scripts/`, test suites left out |
| Go files that name `image.yaml` or `dhi.io` | 0 of 47 | measured | `test/` and `triage/rescan/` |
| `dhi.io` on code lines outside the definitions | `lint-pins.sh` 1, `build.yml` 2, `renovate.yml` 1, `renovate.json5` 2 | measured | lines that are not comments |
| `alpine` on code lines of scripts | `lint-pins.sh` 10, `refresh-grafana.sh` 4, `refresh-definition.sh` 2, `render-verification.sh` 1 | measured | same method |
| Fields of an apko file | 16 top-level fields; none holds an image name or a tag | read | `pkg/build/types/types.go`, `ImageConfiguration` |

### Where the swap point leaks

1. **No declared value names the build tool.** Line 1 of each definition
   (`# syntax=dhi.io/build:2-alpine3.23@sha256:...`) and the login step
   choose it.
2. **Identity is read from the build tool's own file.** `definition-lib.sh`
   reads `image:` and `tags:` with awk, and `build.yml` reads `.image`,
   `.platforms[]` and `.tags[]` with `yq`. An apko file carries no image name
   and no tags. The manual says of the downstream steps "None of them reads a
   definition to learn about an image" (`docs/user-manual.md:3155`); for the
   26 scripts above that does not hold.
3. **Rules are checked on the build tool's syntax, not on the result.**
   Example: `lint-accounts.sh:48` reads the uid from the definition. The same
   rule read from the built image would hold for any build tool.
4. **Alpine is assumed beside the build tool.** Tag endings such as
   `-alpine3.23` sit in `lint-pins.sh` and both refresh scripts, and
   `package-set-diff.sh:108` compares the checksum syft records for an apk
   package. Wolfi installs apk packages as well, so the comparison should
   carry over (inferred; see "Not tried").
5. **`apply-tags.sh` reads the served build from BuildKit's record** (its
   header, `:56` to `:74`): the commit and the run of the digest a tag serves
   today. For a digest without a record it prints a warning, treats the
   digest as older and moves the tag.
6. **`definition-of.sh` reads the definition from BuildKit's record** (its
   header, `:7` to `:20`), because two definitions can publish to one
   repository. It refuses an index without a record, and `reattest.sh:207`
   then attests nothing for that digest.

### What a swap removes, and what it does not

Docker Hardened Images is Apache-2.0 already (`NOTICE`,
`data/dhi-terms-2026-12-04.md`). A swap removes three other things: the login
to `dhi.io` with its two secrets, a build tool ADR 0001 calls "a black box",
and the unresolved sentence on standalone redistribution in `SECURITY.md`. It
does not remove a closed licence, because there is none.

### How the SLSA level is reached today

- **BuildKit's record** is unsigned and sits inside the index. It is the
  basis of the Build L1 claim (read: `SECURITY.md`, "SLSA Build level").
- **GitHub's statement** (`build.yml:1344`, the action at v4.2.2) names the
  index and each platform manifest, is stored beside the digest (`:1352`) and
  is verified before any tag moves (`:1369`). GitHub's documentation says:
  "Artifact attestations by itself provides SLSA v1.0 Build Level 2" (read).
- **The claim follows the provenance mode** (Req 9.19). The mode here is
  `report`, so this repository claims Build L1, and Build L2 "from the
  successor repository's first release", where the mode is `required`.
- **apko writes no provenance.** Its Go code and its documents at 7e919dd do
  not mention SLSA, provenance or in-toto (read).

**Reading (inferred).** The level does not depend on the build tool. It
depends on the release job, the provenance steps and the provenance mode. A
second build tool has to stay inside what GitHub's statement describes and
has to replace what the pipeline takes from BuildKit's record.

## Options

### A: keep the swap point declared, not built

**What it is.** Today's state: the manual describes the contract, no code
holds it.

- **Cost**: none now.
- **Risk**: the sentence "a backend that produces these two outputs from that
  one input is a drop-in" (`docs/user-manual.md:3156`) stays untested. Under
  the working assumption it is the product's main promise. Example: the six
  leaks above are found by the first adopter who picks Wolfi.
- **When it is right**: if the substrate choice is not part of the product
  after all.

### B: build the swap point here and prove it on one definition

**What it is.** The six contracts of the proposal land in this repository,
and `hardened-app` is built by a second adapter while the other six
definitions stay as they are.

- **Cost**: six tracks; `apply-tags.sh` and `definition-of.sh` keep a second
  reading path for the digests already published; five requirement texts are
  amended (Req 1.17, 2.2, 2.10, 2.25, 9.19). The claim here stays Build L1,
  because the mode stays `report`.
- **Risk**: a catalogue with two tag endings at once, and work in a
  repository the README says will be archived.
- **Example**: `apply-tags.sh` reads the labels first and falls back to
  BuildKit's record for a digest released before the labels existed.

### C: build the swap point in the successor only

**What it is.** The successor (design Decision 9) starts with the substrate
as a declared value, labels on every digest and the mode `required`.

- **Cost**: the same six contracts, with no second reading path and no
  amendment history. Nothing is exercised here beforehand.
- **Risk**: the swap point is designed on paper and first run in the new
  repository.
- **Example**: the successor's first release builds `hardened-app` once per
  substrate, and both digests pass the same scan gate, the same package
  comparison and the same admission proof. Build L2 is claimed from that
  release.

## Proposal

**C, with the contracts written down now.** Six contracts, in the order they
would be built. Definitions stay in each build tool's own syntax, so Decision
11's refusal of a neutral recipe format stands.

1. **The substrate is a declared value.**
   - Today: no setting names it (leak 1).
   - Smallest change: one section in `catalogue-policy.yaml`, read through one
     reader the way `release-policy.sh` reads the release switches.

     ```yaml
     substrate:
       default: dhi            # dhi or wolfi
       definitions:
         hardened-app: wolfi   # one definition moves alone; this line is the way back
     ```

   - Gain: the choice is visible in one reviewed line, and criterion 5 below
     has something to hold.
2. **Identity is one contract.**
   - Today: repository, tags, platforms, source repository and authenticity
     class are read from the build tool's file in 26 scripts and 3 workflow
     lines (leak 2).
   - Smallest change: the five facts come only through `definition-lib.sh`,
     which gains a platforms reader; the three `yq` reads in `build.yml` move
     behind it; the library asks the definition's adapter.
   - Gain: a second substrate adds one reader, and no caller changes.
3. **The build record is three labels.**
   - Today: the definition, the commit and the run are read from BuildKit's
     record (leaks 5 and 6).
   - Smallest change: every adapter writes three labels into the index: the
     definition's directory, the commit and the run. `apply-tags.sh` and
     `definition-of.sh` read the labels. The index is what cosign signs, so a
     label has the standing BuildKit's record has today (inferred: both sit
     inside the signed index).
   - Gain: both scripts work for every substrate and in every provenance
     mode.
4. **The build is one entry point per substrate.**
   - Today: the login and two `docker/build-push-action` steps sit in
     `build.yml`.
   - Smallest change: `scripts/backend/<name>/build.sh <definition>` takes a
     definition directory and hands back the digest of an index it pushed by
     digest, with no tag and with the three labels. The login belongs to the
     adapter. `build.yml` keeps one build step that calls the entry point the
     policy file names. This is RFC 0001's step 3 applied to the build.
   - Gain: `build.yml` no longer names a build tool.
5. **Neutral rules read the result.**
   - Today: `lint-accounts.sh` reads the uid from the definition (leak 3).
   - Smallest change: the non-root rule reads the built image's
     configuration; rules that only make sense for one substrate (the
     `# syntax=` pin, the `/main` package line of Req 1.12) move into the
     adapter's lint. This is RFC 0001's step 4, split by substrate.
   - Gain: a rule the product promises holds for every substrate.
6. **Tracking is per substrate.**
   - Today: 4 Renovate managers and two refresh scripts know the build
     tool's file.
   - Smallest change: they become the first adapter's tracking part. The
     Wolfi adapter refreshes its lock file with a script, because Renovate's
     manager list has no apko entry (read).
   - Gain: adding a substrate does not touch the other one's rules.

**The layout this gives (a sketch, not decided).**

```text
scripts/backend/dhi/     build.sh  identity.sh  lint.sh  refresh.sh
scripts/backend/wolfi/   build.sh  identity.sh  lint.sh  refresh.sh
scripts/backend.sh       reads the policy file, calls the adapter
```

## Draft criteria for a Wolfi adapter under SLSA v1.2 Build L2

The precise name of the level is "Build L2". SLSA v1.2 also has a Source
track, which the SLSA track of 2026-10-28 left out of scope. The ten criteria
are drafts in EARS, with the subject names of `design.md`. None is in
`requirements.md`.

**Asked by SLSA v1.2 Build L2** (read: `spec/build-requirements.md`,
`spec/verifying-artifacts.md`)

1. **Hosted runner.** WHEN the CI Pipeline builds a definition whose declared
   substrate is Wolfi THE CI Pipeline SHALL run every build step in the
   release job on its hosted runner and SHALL use no image, layer or package
   index prepared outside that job.
   - Serves: "Hosted" ("All build steps ran using a hosted build platform").
   - Example: a committed lock file is source and is fine; an image built in
     the devcontainer and pushed is not.
2. **The digest is handed on.** WHEN a Wolfi build has pushed an index THE CI
   Pipeline SHALL hand that index's digest to the steps that scan, sign,
   attest and name the provenance subjects.
   - Serves: "Provenance Exists" (the output is identified by digest).
   - Example: `steps.build.outputs.digest` feeds `build.yml:1117` and
     `:1321` today. Both read the index from the registry and already skip
     entries that are not platform manifests.
3. **Same job, same provenance steps.** WHEN criterion 2.9 attests a digest
   THE CI Pipeline SHALL attest, store and verify its provenance with the
   same three steps in the same job for every substrate.
   - Serves: "Provenance is Authentic".
   - Example: `build.yml:1344`, `:1352` and `:1369`, with `id-token: write`
     and `attestations: write` (`:184`, `:185`).
4. **One workflow file, one ref.** THE Repository SHALL build every substrate
   from the workflow file and the ref that
   `verification.provenance.expectations` declares.
   - Serves: "Follow a consistent build process" and verification step 2.
   - Example: a `build-apko.yml` of its own, or a reusable workflow, changes
     the signer. The policy file holds one value for each of the five
     expectations (`catalogue-policy.yaml:186` to `:193`).
5. **The substrate is chosen from a committed file.** THE CI Pipeline SHALL
   read a definition's substrate from the catalogue policy file at the commit
   it builds and SHALL take it from no dispatch input, repository variable or
   secret.
   - Serves: verification step 2 (external parameters).
   - Example: `build.yml` has one dispatch input today, `image`. A second
     one, `backend`, would be this case, and none of the five checked values
     would show it.
6. **No Wolfi release without provenance.** IF the provenance mode is off and
   a definition's declared substrate is Wolfi THEN THE CI Pipeline SHALL
   release no digest of that definition and SHALL name the definition.
   - Serves: "Provenance Exists" (Build L1, which Build L2 includes).
   - Example: under `off`, `SECURITY.md` claims Build L1 on BuildKit's
     record. A digest built by apko has neither that record nor GitHub's
     statement.

**Asked by this repository's own rules**

7. **No tag before provenance.** WHEN a Wolfi build pushes an index THE CI
   Pipeline SHALL push it by digest and SHALL apply no catalogue tag before
   criterion 2.9's attestations exist and the provenance self-check has
   passed.
   - Serves: Req 2.7 and 2.9.
   - Example: `apko publish` refuses to run without a tag ("requires at least
     2 arg(s), 1 config file and at least 1 tag for the image", read in
     `internal/cli/publish.go`). `apko build` can write the image into a
     local folder instead (read in `internal/cli/build.go`), which another
     tool then pushes by digest.
8. **The texts say what holds.** THE Repository SHALL state in its consumer
   instructions and in its security policy which digests carry BuildKit's
   record, and SHALL name BuildKit provenance in no criterion as a condition
   of a published digest whose substrate writes none.
   - Serves: Req 2.25 and 9.19; amends Req 1.17, 2.2 and 2.10.
   - Example: `render-verification.sh:236` renders a consumer step that
     asks `docker buildx imagetools inspect` for the `.Provenance` of a
     digest. For a digest built by apko it prints `null`.

**Asked by the pipeline, because BuildKit's record is gone**

9. **The served build can be read.** WHEN the CI Pipeline is about to move a
   tag THE CI Pipeline SHALL read the commit and the run that built the
   digest the tag serves from a record every substrate writes, and IF that
   record cannot be read for a digest released after this criterion binds
   THEN THE CI Pipeline SHALL move no tag.
   - Serves: Req 2.34.
   - Example: without a record `apply-tags.sh` treats the served digest as
     older and moves the tag, so a re-run of an older nightly could move a
     tag back.
10. **The definition can be read.** WHEN the Scan Pipeline re-attests a
    digest THE Scan Pipeline SHALL read which definition built it from a
    record every substrate writes.
    - Serves: Req 6.42 and 6.43.
    - Example: apko's `--annotations` writes labels into the index and into
      each platform image (read in `pkg/build/oci/index.go` and `image.go`).

### What Build L2 does not ask

- **Wolfi's own level.** SLSA: "the SLSA level of an artifact is independent
  of the level of its dependencies" (read: `spec/about.md`). At Build L2 the
  "Completeness of resolved dependencies is best effort" (read:
  `spec/build-requirements.md`).
- **A lock file, a pinned apko binary, a pinned Wolfi key.** They belong to
  this repository's pin rules (Req 7.5), and the adapter's lint would hold
  them: apko's release files carry `.sig` and `.crt` files; the Wolfi key is
  at `https://packages.wolfi.dev/os/wolfi-signing.rsa.pub`; apko verifies
  repository signatures unless `--ignore-signatures` is given, which the
  lint would refuse (all read).
- **Reproducible builds.** apko's README says "Fully reproducible by
  default". Build L2 does not ask for it, and the SLSA track left it out of
  scope.

### Not tried

- Whether the pinned crane (0.22.1) pushes apko's local folder by digest
  (criterion 7).
- Whether `apko build` writes both platforms into one folder; its code
  carries a note on multi-platform builds for the tar output.
- Whether syft records the same pull checksum for Wolfi's package database as
  for Alpine's (leak 4).
- Whether Wolfi publishes per-package provenance. melange can write it
  (`--generate-provenance`, off by default, read in `pkg/cli/build.go`).
- A local run: `packages.wolfi.dev` is not among the hosts the devcontainer
  reaches. GitHub Actions is the authoritative environment (Req 8).

## What we would not do, and why

- **A neutral recipe format over both build tools.** Decision 11 rejected "a
  build-system meta-format (a permanently trailing IR)". Each definition
  stays in its build tool's own syntax; only the facts the pipeline needs
  cross the swap point.
- **One workflow file per substrate.** It would give two signer identities
  where the policy file and every consumer step hold one (criterion 4).
- **A substrate chosen when a build is dispatched.** A verifier could not
  see it (criterion 5).
- **One repository per substrate.** RFC 0001's option C names the cost: every
  repository needs its own ruleset, tokens and governance lints.

## Open questions for the owner

1. **Where**: B (here, with `hardened-app` as the proof) or C (in the
   successor only)?
2. **Granularity**: one substrate for a whole catalogue, or one per
   definition as the sketch allows? Per definition makes a mixed catalogue
   possible, with two tag endings side by side.
3. **Wolfi identity**: where do the repository and the tags of an apko
   definition live: in a small file beside it, or in the policy file?
4. **The build record**: labels in the index (they work in every provenance
   mode), or GitHub's signed statement (signed, but absent under `off` and
   for older digests)?
5. **A spike**: should the points under "Not tried" be measured in a scratch
   repository first, the way ADR 0005's spike was?

## Consequences

**If C is taken.**

- The successor's policy file gains the substrate section, and its first
  release can claim Build L2 for both substrates on the same evidence.
- This repository changes nothing. Its claim stays Build L1, as
  `SECURITY.md` says today.
- RFC 0001's steps 3 and 4 gain a second reason: they are also where the
  build step and the definition rules get their contract.
- The Wolfi adapter needs no secret. The two `dhi.io` secrets become a
  setting of the other adapter (see RFC 0003).

**If A is kept.** The six leaks stay as measured, and the manual's sentence
on the drop-in backend stays a statement no run has tested.
