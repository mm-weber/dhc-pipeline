# Conventions

Rules for every definition, chart, and PR in this catalogue. Each rule is
marked: `Check: <path>` names the file that fails CI on a violation (a
script, a policy, a schema, a fixture or a workflow; Req 7.4), and
`Held at review.` says no check reads it and a reviewer holds it.
`scripts/lint-conventions.sh` keeps that marking in validate: a rule (a
top-level `- ` bullet after the first `##` heading) with neither marker,
with both, with a `Check:` naming no file in the repository, or with a
`Check:` naming a file that is not a check (one outside `scripts/`,
`policies/`, `test/` and `.github/workflows/` other than
`chart/chart.schema.yaml` and `catalogue-policy.yaml`; example:
`Check: README.md`) fails by line. Requirement references point at `.specs/dhc-catalogue-mvp/requirements.md`.

## Naming (Req 2.3)

- Images: `ghcr.io/mm-weber/dhc/<name>:<semver>-<os><osver>[-<variant>]`
  - Example: `ghcr.io/mm-weber/dhc/hardened-app:0.1.0-alpine3.23`
  - A definition's `image:` is the declared registry namespace
    (`verification.registry` in `catalogue-policy.yaml`), a slash and a name
    of one or more segments, none empty, over every definition on every
    pull request and for its own definition in each build job (Req 7.15).
    Check: `scripts/lint-definition-registry.sh`.
    Example: under `ghcr.io/acme/dhc`, `ghcr.io/acme/dhc/valkey` and
    `ghcr.io/acme/dhc/team/valkey` pass; `ghcr.io/mm-weber/dhc/valkey`,
    `ghcr.io/acme/dhc-other/valkey` and `ghcr.io/acme/dhc//valkey` fail by
    the definition's name.
  - `<semver>` is the upstream version, without a `v` prefix
  - `<os><osver>` follows the upstream catalog's dotted form: `alpine3.23`
    (alpine-only for now — ADR 0001; the deb path is unverified)
  - Each release also carries major and major.minor alias tags,
    catalog-style: `tags:` holds exactly three, in the order major,
    major.minor, full (`0-alpine3.23`, `0.1-alpine3.23`,
    `0.1.1-alpine3.23`). The order matters because `build.yml` reads the
    last one as the full release tag. A definition without a `tags:` key
    is not judged by this rule
  - Check: `scripts/lint-pins.sh`. Every tag a definition declares under
    `tags:` is `<version>-alpine<M>.<m>[-dev|-compat]` or its major or
    major.minor alias: the version is `vars: VERSION` without a `v` (a `+`
    spelled `_`), `<M>.<m>` the alpine release its `repositories:` name
    (`v3.23` gives `alpine3.23`), the suffix its `variant:` (review F28).
    Example: for version 0.1.0 on v3.23, `v0.1.0-alpine3.23`,
    `0.1.0-alpine323`, `0.1.0-alpine3.22`, `0.1.0-alpine3.23-debug` and
    `0.2-alpine3.23` each fail as `release tag shape`; `0.1.0-alpine3.23`,
    `0.1-alpine3.23` and `0-alpine3.23` pass. A missing alias, a fourth tag
    and the three in another order each fail as `release tags` (low finding
    F44).
- The catalogue's own name: `catalogue-policy.yaml` declares its source
  repository (`verification.provenance.expectations.source_repository`) and
  its registry namespace (`verification.registry`). Its signer identities and
  its builder identity name that repository, its unsigned control digest lies
  under that namespace, and every definition's `os-release.home-url`,
  `os-release.bug-report-url` and `org.opencontainers.image.source`
  annotation name that repository, on every pull request (Req 7.18).
  Check: `scripts/lint-catalogue-name.sh`.
  Example: under `https://github.com/acme/catalogue`, the identity
  `https://github.com/acme/catalogue/.github/workflows/build.yml@refs/heads/main`
  and the home address `https://github.com/acme/catalogue` pass;
  `https://github.com/acme/catalogue-fork/issues` and
  `https://github.com/mm-weber/dhc-pipeline/issues` fail by file and line.
- Variants: no suffix = runtime (non-root, minimal). `-dev` = build-stage tooling,
  root permitted, never deployed. `-compat` = runtime plus shell/coreutils for
  charts that assume them; using it requires a documented decision (Req 4.5).
  Check: `scripts/lint-compat.sh` (a chart deploying a compat variant
  carries its `compat:` decision; that a `-dev` image is never deployed is
  read at review).
- Charts: directory `chart/<upstream-name>/`; adapted release name `dhc-<name>`.
  Held at review.
- Definitions: directory `image/<name>/` containing `image.yaml`, one per
  emitted image (a definition's top-level `image:` names exactly one
  repository — upstream catalog structure). A monorepo producing several
  images (see cert-manager-{controller,webhook,cainjector}) keeps byte-equal
  source pins (`vars:`, `url:`, `checksum:`) across its definitions; Renovate
  groups their bumps into a single PR (Req 3.3) so one version moves all.
  Held at review. (`lint-pins.sh` compares source pins only for two
  definitions publishing one repository, the variant rule below; a
  monorepo's three repositories are not compared.)
- A **variant** that has to be built rather than merely tagged gets its own
  directory, `image/<name>-<variant>/` (see valkey-compat). It publishes to the
  repository its runtime sibling names — the variant is a tag suffix, per
  Naming above — so this is the one case where two definitions emit to **one**
  repository and a definition's directory name is not its published image name.
  Same byte-equal-source-pins and single-PR rules as a monorepo; the pair is
  additionally checked for parity by `scripts/lint-pins.sh`, since a variant
  that drifts from its runtime sibling stops being that image plus a package.
  - Consequence worth knowing before writing one: Trivy builds a scanned
    image's product purl from its RepoDigest, so **both** valkey definitions
    are read as `valkey`, and a VEX product naming the directory matches
    nothing. `scripts/compile-vex.sh` and `scripts/lint-vex-product.sh`
    therefore resolve the product name through the definition's `image:`, and
    the published tag is what separates the two (Req 6.29, 6.30).
  - So a directory name is never an image name anywhere. Every reader of that
    mapping goes through `scripts/definition-lib.sh` — the two lints above, the
    compiler, and `build.yml`'s affected-definitions step, which derives its
    matrix from the product purls on a VEX-only change. Add a caller there
    rather than re-reading `image:` locally: the reader that misses a spelling
    does not fail, it resolves to the directory name and reports clean.
  - Check: `scripts/lint-pins.sh` (variant parity).

## Pinning (Req 1.2, 1.3, 1.6)

- Every base image reference carries `@sha256:<digest>`. No exceptions.
  Check: `scripts/lint-pins.sh`.
- Every compile-from-source upstream is `git+https://...#<version ref>` plus a
  `checksum:` line holding the commit hash; a repackaged tarball pins its
  per-architecture sha256 in `vars:` and verifies it in the build (the
  Definitions section below says what `lint-pins.sh` checks of each shape).
  Check: `scripts/lint-pins.sh`.
- Every definition declares, beside its source url, how its upstream's
  authenticity is established: `# authenticity: signed-tag` (an annotated tag
  GitHub verifies and whose signed text names that tag and that commit, so an
  old release's tag cannot stand under a new name: cert-manager), `signed-commit` (a lightweight tag on a
  commit GitHub verifies: valkey, hardened-app) or `cross-origin-checksum`
  (two origins state the same per-architecture checksum: grafana). `none` or
  a missing marker fails `lint-pins.sh` (Req 1.10, 1.11); a refresh verifies
  the declared signal before writing any field of a bump and appends what it
  verified and when to the marker (Req 3.8). dhi.io package repositories are
  the `/main` lines only, `dhi.io/apk/<distro>/<release>/main` or
  `dhi.io/deb/<distro>/main`; the others are entitlement-gated (Req 1.12).
  `lint-pins.sh` reads every `repositories:` list from the parsed YAML, so
  block and flow style are held alike (review F7). Example:
  `repositories: [https://dhi.io/apk/alpine/v3.23/security]` fails as
  `- https://dhi.io/apk/alpine/v3.23/security` does;
  `https://dhi.io/apk/alpine/v3.23/main` passes, and a non-dhi.io line such as
  `https://dl-cdn.alpinelinux.org/alpine/v3.23/main` is not judged. The host
  is recognised in any case, with a port, over http or https, and only the
  exact lower-case `https://dhi.io/` spelling passes; a `repositories:` value
  written as one string is read as one entry. Example:
  `https://DHI.io/apk/alpine/v3.23/security`,
  `https://dhi.io:443/apk/alpine/v3.23/security`,
  `http://dhi.io/apk/alpine/v3.23/security` and
  `repositories: https://dhi.io/apk/alpine/v3.23/security` each fail naming
  the line. A `dhi.io/deb/<distro>/main` line passes this rule and is
  refused by the alpine-only rule under Definitions.
  Check: `scripts/lint-pins.sh`.
- Every upstream chart is pinned to an exact version in `chart/<name>/chart.yaml`,
  and Renovate tracks that version against the chart repository through the
  native helm datasource: a new chart release opens a PR that is never
  automerged and runs the e2e upgrade path, because a chart release can
  change what its values mean (Req 3.11, 5.6). The **image** pins in each
  chart's values are tracked with tag + digest (task 8.7), so a definition
  bump reaches the deployed chart and a same-tag rebuild moves the digest; a
  bump that moves only the digest automerges behind green required checks,
  a tag move waits for a human (Req 3.12).
  Check: `chart/chart.schema.yaml` (the exact version, in validate);
  Check: `test/renovate/managers.test.mjs` (the helm manager, never
  automerged, and the digest-only automerge).
- Floating tags (`latest`, bare majors like `:1`, digestless tags) fail CI.
  `lint-pins.sh` reads every `image:` and `base:` reference under `image/`
  and `chart/` and, in a definition, every `uses:` value and every `vars:`
  value that is an image reference or is named `*_REFERENCE` or `*_IMAGE`,
  from the parsed YAML, flow style included
  (review F5; the rules are in the Definitions section below). Example:
  `uses: golang:1.25-alpine`, `uses: library/golang:1.25-alpine`,
  `- {name: build, uses: dhi.io/golang:1.27}` and
  `GOLANG_REFERENCE: dhi.io/golang:1.27` each fail naming the reference;
  `dhi.io/golang:1.27.4-alpine3.23-dev@sha256:<64 hex>` passes. Split
  repository, tag and digest keys in chart values are not read here; the
  rendered manifests go through `policies/require-image-digest.yaml`.
  Check: `scripts/lint-pins.sh`.
- A digest is 64 lowercase hex characters, and both gates read them:
  `scripts/lint-pins.sh` over the sources and `policies/require-image-digest.yaml`
  over rendered manifests. `@sha256:PENDING` is a floating reference wearing the
  separator — never use a placeholder to get a pin past review; leave the
  reference unpinned, which fails for the reason that is actually true.
  Check: `scripts/lint-pins.sh`; Check: `policies/require-image-digest.yaml`.
- Every GitHub Action is pinned to a full commit SHA, and **every third-party
  executable a workflow installs is pinned to an exact version and verified
  against a checksum recorded here** (Req 7.5). Trivy and grype
  (`scripts/install-scanners.sh`) and kind, kyverno, helm, ct, syft, crane,
  vexctl, cosign and lychee (`scripts/install-tool.sh`) meet both halves with
  digests recorded in-repo (cosign since review D4, 2026-09-09; before that
  an installer action pinned its version with no checksum here);
  govulncheck is exact-pinned with the Go module sumdb as its checksum control
  (`build.yml`), and the python
  packages CI installs (yamllint, yamale + their deps) are exact-pinned with
  their sha256 hashes recorded in `.github/requirements-ci.txt` and installed
  by `scripts/setup-tools.sh` (the next rule). The e2e probe image, test scaffolding
  rather than a shipped image, is pinned by digest in `e2e.yml`. Three kinds
  of executable that ran without a checksum here (one admitted, two picked
  by action defaults) are pinned since review F29 and F30, and `scripts/lint-pins.sh` fails a workflow without each pin:
  the Renovate validator's npm tree (renovate, json5 and about 600
  dependencies) installs with `npm ci` from `test/renovate/package.json`
  and its `package-lock.json`, every package at its locked version and
  sha512 (an `npm install` or `npx` in a workflow fails), then
  `npm audit signatures` checks the registry signatures and the provenance
  attestations present; it runs through `scripts/npm-audit-signatures.sh`,
  which tries again when the registry cannot be read and never when a
  signature is refused; the images the Actions would otherwise take from a moving default
  are pinned by digest, BuildKit (`driver-opts: image=moby/buildkit:v0.35.1@sha256:…`
  of `setup-buildx-action`, default `buildx-stable-1`), binfmt
  (`image: tonistiigi/binfmt:qemu-v10.2.3@sha256:…` of `setup-qemu-action`,
  default `latest`) and the Renovate bot (`renovate-version: <version>@sha256:…`
  of `renovatebot/github-action`, default the major `41`, at the version the
  validator lockfile holds); and the Go that runs is the `toolchain` line of
  each go.mod (`toolchain go1.26.11` in `test/go.mod`), set as the job's
  `GOTOOLCHAIN`, which the go command fetches through the module proxy and
  checks against the Go checksum database, as for govulncheck:
  `actions/setup-go` installs only the bootstrap Go of the `go` line, from
  its own download, which nothing here checks. setup-go also writes
  `GOTOOLCHAIN=local` to `GITHUB_ENV` (setup-go v7.0.0 `src/main.ts:190-195`,
  read 2026-12-03), which overrides the job's `GOTOOLCHAIN` for every later
  step, so each Go job writes `GOTOOLCHAIN=go1.x.y` back in the step right
  after setup-go (the go-unit job of `validate.yml` writes
  `GOTOOLCHAIN=go1.26.11`); `lint-pins.sh` requires that step and Renovate
  moves it with the toolchain group. Every one of
  these pins carries a Renovate manager (Req 7.6), the Action pins through
  the built-in `github-actions` manager (bumps reviewed, never automerged;
  no postUpgradeTask runs on them: the definition refresh is limited to
  files under `image/`, review F12, so an `actions/checkout` bump no longer
  opens with a failed renovate/artifacts status as #441 did) and the two Go
  modules through `gomod`. A GitHub vulnerability alert on any of them opens
  a fix PR whatever that dependency's scope (`vulnerabilityAlerts`, since
  2026-09-19; Req 3.14), except an alert in the actions ecosystem, which
  Renovate maps to no manager: the daily rescan files or updates one issue
  per open one instead (`scripts/actions-alerts.sh`, review F14). Example:
  a GHSA advisory against `actions/checkout` becomes the issue
  `actions alert: actions/checkout GHSA-xxxx-xxxx-xxxx`, labelled `security`
  and `actions-alert`, and a person bumps the pin (register M25). A fixture sweeps every
  `# renovate:` marker in a file some manager reads and fails when one
  resolves to no dependency. `curl … | sh` from a branch is a
  floating tag with a shell attached: the tag can be repointed and the script
  re-published under the same URL. That is not hypothetical for this toolchain —
  CVE-2026-33634 (March 2026) repointed 76 of 77 `aquasecurity/trivy-action`
  tags to a credential stealer and published a malicious trivy release.
  Check: `test/renovate/managers.test.mjs` (every Action a full commit SHA,
  every `# renovate:` marker resolving); Check: `scripts/lint-pins.sh`
  (the npm tree, BuildKit, binfmt, the Renovate bot image, the Go
  toolchain); Check: `scripts/install-tool.sh` and
  Check: `scripts/install-scanners.sh` (each refuses a download whose sha256 is
  not the one recorded). A new kind of install step a workflow adds is read
  at review until a check names it.
- A job that runs one of our scripts calls `scripts/setup-tools.sh` in the
  step directly after its checkout (Req 7.44), so that every script reads
  YAML with the pinned PyYAML and not with the one of GitHub's machine.
  The script refuses a package without a matching sha256 in
  `.github/requirements-ci.txt`, a package offered as source only, and a
  PyYAML imported from outside its own environment (Req 7.43). The lint
  refuses a job without the step, a step that does anything else beside the
  call, an `if:` other than the one validation's own steps carry, and a
  `continue-on-error`. Example: a job that checks out and then runs
  `scripts/lint-pins.sh` fails, naming the workflow and the job. Two
  exceptions: a job on an arm64 runner is not judged
  (`function-read-arm64` of `build.yml`); and the scripts Renovate starts
  after an update (`scripts/refresh-definition.sh`,
  `scripts/refresh-grafana.sh`, `scripts/sync-go-version.sh`) run inside the
  bot's container with the programs of that container, which the lint cannot
  see. jq, yq and Python itself still come from GitHub's machine until tasks
  37.3 and 37.4.
  Check: `scripts/lint-workflow-policy.sh`; Check: `scripts/setup-tools.sh`.
- Pinning a **scanner** is only safe if something bumps it, because a stale
  scanner is a silent failure. The pins carry a Renovate manager (Req 7.6); the
  advisory **database** still updates on every run. Version and DB are
  separately versioned, and only the version gets pinned.
  Check: `test/renovate/managers.test.mjs` (the scanner manager yields
  trivy and grype).
- Humans never bump pins by hand when Renovate is able to; hand-bumps are reserved
  for CVE fix-forwards (Req 6.5) and say so in the PR description. A fix-forward
  on a compile-from-source image between upstream releases is a `go/bump@v2`
  step in the definition's fetch phase (the sandbox has no egress, so a `runs:`
  step cannot fetch a module; measured 2026-07-26, established 2026-09-02):
  each bumped module carries a `# renovate:` marker so the pin stays tracked,
  the pin is a floor a later upstream requirement wins over, and its LOG
  entry names the upstream version at which the step is dropped.
  Held at review. So is the hand-bump's PR description.
- **Packages from package repositories are not pinned in definitions, by
  design (Req 1.9).** A definition names its apk repositories and package
  names, never versions: the DHI model ships base fixes by rebuilding, no
  versioned apk syntax exists in any input, and pinning would reinvent a
  datasource and turn every base advisory into a bump PR. What floats is apk
  alone; everything else in a definition (frontend, builder, every upstream
  source) is digest- or checksum-pinned and moves through the merge path.
  Three mechanisms make the float safe rather than blind:
  - **The resolved set is recorded per digest.** Each platform manifest's
    resolved package set is in the SPDX and CycloneDX SBOMs attested to that
    manifest (and each platform's SPDX to the index, which is what a tag
    resolves to); the apk pull checksums are in the CycloneDX one, which
    Syft's SPDX output drops (measured 2026-08-22), so "what exactly is in
    this digest" is a signed answer, not a rebuild.
  - **The pushed digest is scanned before it is tagged.** The release arm
    scans every platform manifest of the digest it just pushed, by that
    manifest's own digest, with the same inputs as the PR gate; only then
    does it sign, attest and, last, tag (Req 2.7 to 2.9).
  - **The daily rebuild is the delivery mechanism for base fixes.** Every
    definition rebuilds daily (Req 2.14); a rebuild whose canonicalised
    package set equals the published one is discarded, and one that differs,
    which is how an apk fix arrives, publishes through the same release arm
    with the difference in the run summary (Req 2.15, 2.16; a fork sets the
    publish policy to `always` to publish every rebuild, Req 2.17).
  Held at review. No check refuses a versioned package name; the release
  arm's order is held by `scripts/lint-release-steps.sh` (Req 2.26).

## Definitions (Req 1.7, 7.2, ADR 0001)

Definitions are native DHI syntax, built by the real `dhi.io/build` frontend.
One file per component at `image/<name>/image.yaml`. Rules, each with the
check that holds it or `Held at review.`:

- Line 1 is the frontend pin, **digest-pinned**, one step stricter than the
  upstream catalog (the frontend is the compiler AND the actions stdlib; its
  digest is their implementation hash; see
  [the user manual, "The frontend and its actions"](user-manual.md#the-frontend-and-its-actions)):

  ```yaml
  # syntax=dhi.io/build:2-alpine3.22@sha256:<digest>
  ```

  The name is `dhi.io/build` and no other (Req 1.6, low finding F40): a digest
  pins whatever the line names, so
  `# syntax=ghcr.io/example/lookalike:2-alpine3.23@sha256:<digest>` fails
  although its digest is valid. Check: `scripts/lint-pins.sh`.

- Top-level `image:` is the publish name — a bare repository reference
  (`ghcr.io/mm-weber/dhc/<name>`): its digest cannot exist before the build,
  and release tags live under `tags:`. Check: `scripts/lint-pins.sh`.
- Every `uses:` value is digest-pinned unless it has the frontend's action
  form, `<name>/<name>@v<N>`: pipeline actions (`go/build@v1`, `go/bump@v2`)
  carry interface versions only, they resolve inside the pinned frontend and
  there is nothing to checksum. The definition is read as YAML, so a step in
  flow style is held like one in block style (review F5). Example:
  `uses: dhi.io/golang:1.27.4-alpine3.23-dev@sha256:<64 hex>` and
  `uses: go/build@v1` pass; `uses: golang:1.25-alpine` (a Docker Hub short
  name is an image, not an action) and
  `- {name: build, uses: dhi.io/golang:1.27}` fail. Check: `scripts/lint-pins.sh`.
- A `vars:` value, top-level or under a build, is digest-pinned too when it
  is an image reference (a registry host with a dot, a path, and a tag or a
  digest) or when its var's name ends in `_REFERENCE` or `_IMAGE`: the steps
  read the builder from it by name, where no `uses:` key shows it (review F5).
  A var named that way is judged by its name, whatever its value looks like.
  Example: `GOLANG_REFERENCE: dhi.io/golang:1.27`,
  `GOLANG_REFERENCE: golang:1.25-alpine` (a Docker Hub short name),
  `GOLANG_REFERENCE: dhi.io/golang` (no tag),
  `GOLANG_REFERENCE: localhost:5000/golang:1.25`,
  `BUILDER_IMAGE: golang:1.25-alpine` and
  `GOLANG_REFERENCE: dhi.io/golang@sha256:abc` (not 64 hex) each fail naming
  the var; `VERSION: 0.1.1`, a commit hash and an `https://` url are not
  image references and are not judged as one. A value without a registry
  host under any other name (`BUILDER: golang:1.27`) is not read as a
  reference: name a builder var `*_REFERENCE` or `*_IMAGE`.
  Check: `scripts/lint-pins.sh`.
- Every `git+` source url carries a version ref, and the `checksum:` of its
  own entry (the same `files:` item, above or below the url) is the commit
  hash, exactly 40 lower-case hex (review F6). Both are read from the parsed
  YAML, so a source never borrows the `checksum:` of another file. The ref
  is judged by the pattern `check-authenticity.sh` reads the tag with, `#`
  then an optional `v` and a digit. Example:
  `git+https://github.com/mm-weber/hardened-app.git#v0.1.1` with
  `checksum: 4a12e725a55a520476eac1a4c123e8461024bbef` passes, written above
  or below the url; `#main`, a url with no `#`, `checksum: main`,
  `checksum: abc`, a 41-hex checksum and a `git+` entry with no `checksum:`
  of its own (even when a later file has one) fail. Whether the hash
  is still the commit upstream's tag names is the daily
  `check-authenticity.sh`'s question, not the lint's: the lint is offline.
  Check: `scripts/lint-pins.sh`.
- **Prebuilt-tarball archetype** (grafana, authenticity class
  `cross-origin-checksum`): the source is a versioned vendor URL naming the
  target architecture, the per-build path upstream does not rewrite
  (`https://dl.grafana.com/grafana/release/<ver>/grafana_<ver>_<build-id>_linux_${target.arch}.tar.gz`),
  never the `/oss/release/grafana-<ver>.linux-<arch>.tar.gz` alias, whose
  bytes upstream replaced about 20 hours after a release
  (image/grafana/image.yaml, triage/LOG.md 2026-07-26). A per-arch release
  has a different SHA-256 per arch, so it can't use one `checksum:` line:
  instead pin both arches' SHA-256 in `vars:` via the catalog's arch-select
  expression (`#{ target.arch == "amd64" ? "<amd64>" : "<arm64>" }`, each
  half 64 lower-case hex, amd64 first) and verify it in a pipeline
  `sha256sum -c` step.
  That pinned-and-verified hash is the content pin (Req 1.3) for this
  archetype. `lint-pins.sh` holds the url's `${target.arch}` and both
  hashes (review F6), and build's `verify-arch-pins.sh` fetches both arches
  and fails a definition of this class in which it finds no per-arch url and
  pin, where it used to print "nothing to verify" and pass. A pin written
  arm64 first (`target.arch == "arm64" ? ...`) is refused by name: it is not
  the order `verify-arch-pins.sh` reads. The lint also reads the pipeline:
  each per-arch pin var must appear on a `runs:` line that also names the
  download's `files:` path and runs `sha256sum -c` (or `--check`), so a pin
  no step checks fails. Every https download of such a definition carries a
  `path:`, the file the step checks: a url without one is refused by name,
  and the step rule applies whether or not a `path:` is there (without one,
  the `runs:` line needs only the pin var and `sha256sum -c`). Example: the url
  `https://dl.grafana.com/oss/release/grafana-13.1.7.linux-amd64.tar.gz`
  fails the lint; grafana with `GRAFANA_SHA256` removed fails both; grafana
  with its `verify checksum` step removed, or with the step piping the pin
  into `> /dev/null`, onto another file, or with the hash written in place
  of `${GRAFANA_SHA256}`, fails the lint naming `GRAFANA_SHA256`; grafana
  with its `path: ${source.dir}/grafana.tar.gz` line removed fails naming
  its url, and with the step removed as well fails naming both the url and
  `GRAFANA_SHA256`; grafana as shipped, with
  `echo "${GRAFANA_SHA256}  ${source.dir}/grafana.tar.gz" | sha256sum -c -`,
  passes. Check: `scripts/lint-pins.sh`; Check: `scripts/verify-arch-pins.sh`.
- Version state lives in `vars:` with the catalog's names (`VERSION`,
  `SEMVER_*`, `COMMIT_SHA`) — that block is the Renovate bump surface.
  Held at review. `lint-pins.sh` compares the fields with `VERSION` when
  it is there and skips a definition without one.
- Runtime `accounts:` declare `nonroot` 65532 with `run-as` (Req 1.4).
  Check: `scripts/lint-accounts.sh`.
- Alpine variants only for now; the deb path is unverified (ADR 0001).
  `lint-pins.sh` reads every `repositories:` entry from the parsed YAML
  (top-level or a build's; a block list, a flow list or one string) against
  an allowlist: an entry passes only when it holds the path segment
  `/alpine/v<M>.<m>/`, and any other fails by line as
  `<entry> is not an alpine repository (CONVENTIONS alpine-only, ADR 0001)`
  (review F28). All entries of one definition name one alpine release, one
  release per definition, else it fails as
  `alpine releases v3.22 and v3.23 mixed in one definition's repositories:`.
  An `os-release:` id other than alpine (compared in any case, so `Alpine`
  passes and `Debian` fails) and a `base:` naming a debian, ubuntu, wolfi
  or distroless image fail by line as `base is <base>, not alpine`. The
  `# syntax=` frontend tag is the build tool's OS and is not read. So a
  `dhi.io/deb/<distro>/main` line, which passes the /main rule (Req 1.12),
  is refused here: the first deb definition changes ADR 0001 and this rule
  first. Example: `https://dhi.io/deb/bookworm/main` fails as
  `https://dhi.io/deb/bookworm/main is not an alpine repository (CONVENTIONS alpine-only, ADR 0001)`,
  and so does an unnamed source such as `http://10.0.0.5/pool/main`;
  `https://dhi.io/apk/alpine/v3.23/main` and
  `https://dl-cdn.alpinelinux.org/alpine/v3.23/community` pass.
  Check: `scripts/lint-pins.sh`.
- The linter is the fast gate; the **frontend itself is the authoritative
  validator**: on a pull request it compiles each definition the pull request
  changes, and the definitions the change affects otherwise: every definition
  publishing to a repository a changed VEX statement names (a `valkey`
  statement builds valkey and valkey-compat), the image of a changed
  accepted-risk file, since #531 the definition whose check in
  `catalogue-policy.yaml`'s `smoke:` map changed, and a canary when
  `build.yml` itself changes (hardened-app, or the first active definition
  while hardened-app is inactive). It never compiles an inactive definition,
  and a pull request that affects no active definition compiles none (Req 7.2,
  which absorbed the retired Req 1.5 on 2026-08-26).
  Check: `.github/workflows/build.yml`, job "affected definitions".

- **A definition copied or adapted from the DHI catalog carries a
  modification notice.** No definition here is one: each was authored in
  this repository against the frontend's documented syntax (the cert-manager
  definitions cross-checked one pin against the catalog, which is reading,
  not copying). A definition that starts from a file in
  `github.com/docker-hardened-images/catalog` opens with a prominent comment
  naming the source file and commit and stating that it was changed here
  (Apache-2.0 section 4(b)), and keeps every copyright and attribution
  notice the source carried (section 4(c)). `NOTICE` names the substrate's
  copyright and licence; `LICENSES/Apache-2.0.txt` is the licence text
  (Req 9.16). Held at review. The owner's disposition of F28 (2026-11-28)
  listed this notice among the CI checks; it is held at review instead,
  because no definition is derived today and nothing in a definition marks
  one as derived, so a check would have nothing to key on. The owner
  decides later whether a marker and a check come with the first derived
  definition.

## Active set, reference set, deactivation (Req 1.13 to 1.16)

The **reference set** is every definition directory under `image/`: the
seven this repository ships as worked examples (Req 1.1). The **active set**
is the list in `catalogue-policy.yaml` naming the ones the catalogue builds,
tracks, tests and publishes (Req 1.13). The reference instance activates all
seven; a fork lists what it stands behind. One reader,
`scripts/definition-lib.sh`'s `active_definitions`, feeds every plane that
scopes to it (Req 1.14): the build matrix on merges, the nightly and a
dispatch; the e2e matrix through each chart's `deploys:` list; Renovate's
tracking scope, rendered into `renovate.json5` (task 14.2); the daily
authenticity re-check; the probe lint (Req 5.8 to 5.10).

- **How an active definition is proved** is declared beside the set. By
  default a chart proves it: the chart names the definition under `deploys:`
  and declares the probe the e2e suite runs once its pods are Ready (Req 5.5,
  5.8). A definition no chart deploys declares a proof of kind `none` in the
  policy file's `proofs:` map, with a reason of one line (Req 5.9): validate prints the
  entry by name on every run, so the gap is never silent; a kind the
  catalogue does not implement, an entry naming a definition outside the
  active set, a none without its reason, a reason of more than one line, or a none for a definition a chart
  deploys is refused by name (Req 5.10; `scripts/definition-lib.sh`'s
  `proof_entries` is the one reader, `scripts/lint-probes.sh` the one
  consumer). A none entry carries no date: the chart pull request that
  closes the gap follows the first publish, and an image no chart will ever
  deploy keeps its entry with no calendar; from task 17.5 its start before
  publishing (Req 5.11) is then its only test (design Decision 14). The
  reference instance declares none: its one entry, the drill definition of
  task 16.2, left with that definition's retirement (task 16.16, LOG
  2026-11-07), and every active definition is chart-proved. The declaration is what makes adding
  an image two pull requests: the definition with its none entry first, the
  chart after the first publish, when a digest exists to pin (Decision 14;
  the manual's walkthrough). Check: `scripts/lint-probes.sh`.

- **Every active definition declares its start** beside its proof, under
  `smoke:` in the policy file, keyed by its name: the text the image must
  print within 60 seconds, `${VERSION}` standing for its version, the
  arguments it is started with, and an entrypoint only where the image's own
  must be replaced (Req 5.11 to 5.13; design Decision 14 as amended
  2026-12-15). A pull request starts the image its build loaded once, and a
  release every declared platform of the pushed index, each with no network,
  a read-only root filesystem and no capabilities, before any scan, signature
  or tag; a pull request that changes a check builds its definition
  (Req 5.14). The check is no kind of proof: a definition a chart proves
  holds one too. Example: grafana's is
  `{entrypoint: [grafana], args: [--version], text: 'grafana version ${VERSION}'}`,
  because `--version` given to the image's own entrypoint, `grafana server`,
  starts the server. An active definition without a check, or a check for an
  inactive one, is refused by name.
  Check: `scripts/lint-smoke.sh`;
  Check: `scripts/lint-release-steps.sh` (the two steps that start it and
  the line that builds a changed check's definition).

- **Deactivating a definition means removing its line, and only that** (a
  definition that declared a `none` proof takes its `proofs:` entry along,
  and every definition takes its product record under `products` and its
  smoke check under `smoke` along, each commented out where it stands with
  the date and the pull request, so the earlier record can be compared when
  the definition returns; Req 7.16, 5.13, the owner's answer of 2026-12-11).
  The directory stays (the reference demonstrates the switch; deleting it
  needs an entry in the removed list, under Pull requests below). Example:
  deactivating grafana is the one line `- grafana` removed from
  `active_set` and its record line made a comment,
  `# grafana: {kind: tarball-repackage, origin_proof: cross-origin-checksum}  inactive since <date>, #<pr>`;
  deleting `image/grafana/` as well without a `removed:`
  entry fails. From that moment the rules below hold for it. That nothing
  else changes is read at review.
  Check: `scripts/lint-probes.sh` (a `proofs:` entry left behind);
  Check: `scripts/lint-removed.sh` (a deleted directory without its entry);
  Check: `scripts/lint-smoke.sh` (a smoke check left for a definition
  outside the active set);
  Check: `scripts/lint-products.sh` (a product record left for a definition
  outside the active set). That the record is kept as a comment is read at
  review.

- No new digest is pushed and no new tag applied for it (Req 1.15); the
  nightly does not rebuild it, a dispatch naming it is refused, Renovate
  opens no bump for it or for a chart deploying only it, and a pull request
  changing a file under its directory fails validation by name (Req 1.16).
  The rescan asserts the outcome daily, whatever the path: each of its
  declared tags references the digest the last published status recorded,
  and none appeared since (`scripts/check-inactive-digests.sh`; review D7).
  Check: `scripts/lint-active-set.sh` (the pull request half);
  Check: `scripts/check-inactive-digests.sh` (the daily half).
- Its already-published tags keep every tag-driven plane until retention
  retires them, and retention deletes nothing (SECURITY.md): the daily
  enumeration, the scans of every platform manifest, the re-attested
  OpenVEX, the admission proof, the visibility invariant. Its supported
  digests, the ones its `tags:` still reference, keep their issues, clocks
  and public counts, and its findings keep every status lane (a statement
  re-attested, an exception recorded and expiring, an issue closed on
  evidence, a KEV tier) except the fix bump: no release will ever move its
  tags again. Held at review.
- The coherence rules still hold over it: a byte-equal pair or a
  source-grouped monorepo activates or deactivates whole (Req 1.18), every
  chart still names existing definitions, and the chart gate still renders
  its chart, so the reference tree cannot rot. Check: `scripts/lint-active-set.sh`.
- Its `proofs:` entry, if it had one, leaves in the same pull request: the
  reader refuses an entry naming a definition outside the active set
  (Req 5.10), so a declaration for nothing cannot linger.
  Check: `scripts/lint-probes.sh`.

Deactivation is the **avoid** treatment writ large: the catalogue stops
standing behind new builds of the image while the record of what it did
publish stays complete and verifiable. Reactivation is adding the line back
(in the same pull request as any change to the directory).

## Runtime accounts (Req 1.4)

- Runtime images run as UID/GID **65532** (`nonroot`), declared in the definition's
  `accounts:` block. Only `-dev` variants run as root, and only at build time.
  Check: `scripts/lint-accounts.sh`.

## Upstream tracking (Req 3, ADR 0002)

- Renovate runs custom regex managers for the catalogue's own pin surfaces
  and three built-in managers, each for one named surface; every other
  built-in manager is off, so nothing opens a surprise PR for an unrelated
  ecosystem. `enabledManagers` in `renovate.json5` is exactly
  `custom.regex`, `github-actions` (the SHA-pinned Actions, review D4),
  `gomod` (the two Go modules, `test/` and `triage/rescan/`, review D4) and
  `npm` (`test/renovate/package.json` alone, review F29: a packageRule turns
  every other `package.json` off). Over `image/*/image.yaml` there is
  **one manager per archetype**, and adding an image means checking its
  source shape is covered: its archetype is declared as `kind` in its
  product record (`products` in `catalogue-policy.yaml`), and a source the
  archetype's manager does not read, by its shape or by the way its `url:`
  line is written, fails validation by the definition's name (Req 7.16); the other pin surfaces (chart versions and chart
  image pins, tool pins, workflow and CI dependency pins) carry one manager
  each, the definition and chart ones in the table below.
  Check: `test/renovate/managers.test.mjs` (the three built-ins enabled, each
  manager capturing its own files and not the others);
  Check: `scripts/lint-products.sh` (a definition's source outside its
  archetype's manager). That no further
  built-in is added is read at review.

| Archetype | Source shape | Datasource | postUpgradeTask |
|---|---|---|---|
| compile-from-source | `url: git+https://…#vX.Y.Z` | `github-tags` | `refresh-definition.sh` |
| tarball-repackage | `url: https://dl.grafana.com/grafana/release/<version>/…_linux_${target.arch}.tar.gz` (the per-build artifact; the legacy `/oss/release/` alias is not read) | `github-releases` | `refresh-grafana.sh` |
| build layer | `syntax=` / `uses:` / `GOLANG_REFERENCE:` | `docker` | none (reviewed by hand) |
| upstream chart version | `upstream:` block in `chart/<name>/chart.yaml` | `helm` (the chart repository) | none (never automerged; a bump runs the e2e upgrade path, Req 3.11) |
| chart image pins | tag@digest or digest values in `chart/<name>/config/values-hardened.yaml` (an owned chart's in its `values.yaml`) | `docker` (ghcr.io) | none (digest-only bumps automerge, Req 3.12) |

- **The download host and the version datasource are separate concerns.** A
  vendor that ships prebuilt tarballs off its own CDN can still be tracked
  against its GitHub releases; do not assume an untrackable download URL means
  an untrackable dependency (ADR 0002). Example: grafana's tarball url on
  `dl.grafana.com` is read by its own regex manager and looked up as
  `grafana/grafana` on GitHub Releases, and the git source manager does not
  read it. Whether a new vendor is tracked this way is read at review.
  Check: `test/renovate/managers.test.mjs` (grafana's tarball url tracked
  against `grafana/grafana` releases).
- A bump PR must leave the definition **coherent**: the postUpgradeTask
  regenerates every version-derived field (tags, `SEMVER_*`, checksums, purl,
  spdx version, annotations, the display name's `<major.minor>.x` suffix)
  from the one value Renovate changed. Anything the task cannot derive is
  called out in the ADR and fixed by the reviewer.
  Enforced by `scripts/lint-pins.sh` in `validate` (Req 7.4) for the fields
  it can read: release tags, `vars:` (`SEMVER_*` and any `*_VERSION`), the
  SPDX `version:` and `purl`, semver tokens in `url:` values, and the display
  `name:` version suffix — spelled in block style, which the lint enforces.
  Since review F28 it also reads, from the parsed YAML, the ldflags version
  stamp and the version annotations. In every `ldflags:` value (a list or
  one string; list items joined with blanks as the go command reads them, so
  `-X` and its argument may be two items) each `-X <path>.<var>=<value>`,
  the blank after `-X` optional (`-Xmain.version=0.1.1`, which Go accepts)
  and quotes around the target or the value stripped, is read when its var
  is exactly `version`, `Version` or `AppVersion` (`main.version`,
  `AppVersion`); `main.goVersion`, the Go release, and a commit stamp such as
  `AppGitCommit` are not read. Every top-level annotation key whose last
  dotted part is `version` is read, `org.opencontainers.image.version` and
  `io.dhc.version` alike. Each states `vars: VERSION`, a leading `v` on
  either side ignored. Example: hardened-app at 0.1.1 stamping
  `main.version=0.1.0` fails naming the stamp, and so does a `- -X` item
  followed by a `- main.version=0.1.0` item; `-X main.version='0.1.1'` and
  `-X 'main.version=0.1.1'` pass. The reviewer
  is the fallback, not the mechanism: a
  postUpgradeTask that refuses still leaves Renovate free to open the PR
  carrying the manager's partial edit, and grafana 13.1.3 (#36) is what that
  costs when nothing checks. Check: `scripts/lint-pins.sh`.
- A module's `go` line and the workflow `go-version` values held equal to it
  move in one pull request: after a `gomod` update Renovate runs
  `scripts/sync-go-version.sh`, which finds the lines by the comment each ends
  with (`# go line of test/go.mod`); the pin check holds that comment right
  (Req 3.20). Check: `scripts/lint-pins.sh`;
  Check: `scripts/sync-go-version_test.sh`.
- What automerges, exactly (Req 3.5, 3.12): digest-only updates of the
  catalogue's own image pins under `chart/`, and patch updates of a
  compile-from-source upstream once the maintainer has merged two that the
  approval job approved (the owner, 2027-01-01; until then `automerge: false`),
  both behind green required checks. A from-source
  tag that moved to another commit under the same version **never**: a person
  decides whether a rewritten release goes out. Repackage bumps
  **never** (they swap a binary we did not build), chart versions never (a
  chart release can change what its values mean), tool pins never (their
  checksum half is human, Req 7.5), the build layer never, minors and majors
  of anything never. Every third-party release bump waits its minimum release
  age first, three days, and a release Renovate cannot date waits rather than
  passes (Req 3.7); the `go` directive of a Go module (golang-version) waits
  too since review F13. Example: `go 1.26.0` in `test/go.mod` offered as
  1.26.1 is offered three days after that release. Exempt, each for its
  reason: the docker datasource, which carries the catalogue's own digests
  (they reach the charts the day they are published) and the hand-reviewed
  build layer; the e2e probe image (`PROBE_IMAGE` in `e2e.yml`, docker too)
  and versioned runners (`runs-on: ubuntu-24.04`, github-runners), which
  publish no release timestamp, so under `timestamp-required` they would
  never be offered (the debug run of 2026-11-24 showed none for curl-multi
  8.23.0), each pinned by digest or version and reviewed at merge; and the
  fix PR of a vulnerability alert (Req 3.14: speed wins over age).
  Check: `test/renovate/managers.test.mjs`.
- **Two sets of updates travel as one pull request each** (Req 3.21, 3.22):
  minor and patch updates of the libraries `test/go.mod` requires ("e2e test
  libraries"), and minor and patch updates of the catalogue's image pins
  under `chart/` ("chart image versions"). A major stays out and waits behind
  the Dependency Dashboard (Req 3.4), and a digest update of a chart pin keeps
  its own pull request and its automerge (Req 3.12). What a group costs: one
  red member holds the whole group. Example: ginkgo 2.40.3 and gomega 1.47.5
  arrive in one pull request, and if either fails a required check neither
  merges. Check: `test/renovate/managers.test.mjs` (which group each update
  lands in).
- Age is one half of independence from a compromised release; the declared
  signal is the other. A refresh verifies the definition's `# authenticity:`
  class before it writes any field of a bump and refuses by name otherwise
  (Req 3.8); a repackage checksum change is re-verified at PR time against
  the bytes served and the upstream's version statement
  (`scripts/verify-arch-pins.sh`, Req 3.9); and the daily rescan re-verifies
  every active definition's signal, failing the run and filing a
  `supply-chain` issue on a mismatch (`scripts/check-authenticity.sh`,
  Req 3.10). Check: `test/renovate/managers.test.mjs` (the age);
  Check: `scripts/verify-arch-pins.sh`; Check: `scripts/check-authenticity.sh`.
- **Check how the upstream versions its security releases before trusting the
  default versioning.** Grafana ships out-of-band fixes as semver build
  metadata (`v13.0.1+security-01`), and semver *ignores build metadata for
  precedence* — under the default scheme those releases rank equal to their
  base version and Renovate reports "up to date" straight through a security
  fix. Where an upstream does this, set an explicit `versioningTemplate` that
  maps the counter onto a comparable component (ADR 0002). Example: grafana's
  manager keeps the `+security-01` tail of `v13.0.1+security-01` and its
  versioning ranks `13.0.1+security-01` above `13.0.1` and below `13.0.2`.
  How a new upstream versions its security releases is read at review.
  Check: `test/renovate/managers.test.mjs` (grafana's extract and
  versioning).
- **Release tags must be valid OCI references** —
  `[a-zA-Z0-9_][a-zA-Z0-9._-]{0,127}`, enforced by `lint-pins.sh`. `+` is
  illegal, so a semver build separator becomes `_` in the tag
  (`13.0.1+security-01` → `13.0.1_security-01-alpine3.23`, the eclipse-temurin
  convention) while every other field keeps the upstream version verbatim.
  Check: `scripts/lint-pins.sh`.
- Every manager is covered by `test/renovate/managers.test.mjs`, which asserts
  both that it captures its own definitions and that it does **not** capture
  the others. `renovate-config-validator --strict` proves the config parses;
  only the fixtures prove the regexes still match.
  Check: `test/renovate/managers.test.mjs`.
- **The tracking scope is the active set** (`catalogue-policy.yaml`
  `active_set`, Req 1.14; task 14.2). Renovate reads no policy file, so
  `scripts/render-tracking.sh` renders the set into the delimited
  `ignorePaths` block of `renovate.json5`: one glob per inactive definition
  directory and per chart directory whose `deploys:` list names no active
  definition, so no bump opens for a frozen definition (Renovate skips every
  file under an ignored path before any manager reads it). validate fails on
  drift between the block and the set; edit the set or a chart's `deploys:`
  and re-render, never the block. The same mapping drives the build and e2e
  matrices: `scripts/definition-lib.sh` reads the set and each chart's
  `deploys:` list, and `scripts/lint-active-set.sh` holds the set coherent
  (a byte-equal pair or a source-grouped monorepo activates or deactivates
  whole, Req 1.18; every entry is a definition directory, Req 1.19).
  Check: `scripts/render-tracking.sh` (`--check` in validate);
  Check: `scripts/lint-active-set.sh`.

## Chart override style (Req 4)

- Upstream chart templates are never edited, forked, or patched (Req 4.1).
  A chart directory is adapted when it holds a lowercase `chart.yaml` and no
  Helm `Chart.yaml`, as `render-chart.sh` decides, and owned when it holds a
  `Chart.yaml` (and a `chart.yaml` without an `upstream:` key for its
  `deploys:`). An adapted chart directory holds exactly `chart.yaml`,
  `README.md` and `config/values-hardened.yaml`; any other file in it,
  dotfiles included, fails by path, and so does any symlink in it, file or
  directory (review F28). Its `chart.yaml` carries a non-empty `upstream:`
  pin, else it fails as `adapted chart without an upstream pin`; a
  `Chart.yaml` beside an `upstream:` key is read as adapted, so the
  `Chart.yaml` fails as a file outside the set. Example:
  `chart/valkey/templates/statefulset.yaml` added by hand fails with
  `chart directories hold only chart.yaml, README.md and
  config/values-hardened.yaml; upstream templates are never edited
  (CONVENTIONS Chart override style)`, and so do `chart/valkey/.helmignore`
  and a `chart/valkey/templates` symlink pointing elsewhere. An owned chart
  (`chart/hardened-app`) keeps its templates.
  Check: `scripts/lint-pins.sh`.
- **A chart pin is one exact version and the sha256 of its archive** (Req 4.1;
  finding F15). `upstream.version` in `chart/<name>/chart.yaml` is `X.Y.Z`,
  with an optional pre-release and one optional leading `v` (Jetstack's
  cert-manager chart carries it); a range such as `>=0.0.0` or `~1.21`, or
  build metadata, fails the schema (`chart/chart.schema.yaml`, validate).
  `upstream.sha256` is the sha256 of the chart archive, the single `.tgz`
  `helm pull` writes whatever its name, 64 lower-case hex without a prefix, and is required. `render-chart.sh` and
  the e2e installer pull the archive, check it against that value and render
  or install the checked local file, never `--repo/--version`. The version
  and the sha256 always move together, by Renovate or by hand (the manual,
  "Handling Renovate PRs"). Check: `chart/chart.schema.yaml`;
  Check: `scripts/render-chart.sh`. EXAMPLE:

  ```yaml
  upstream:
    name: valkey
    repository: https://valkey-io.github.io/valkey-helm
    version: 0.12.1
    sha256: 4ffe1a53f2902ddefd3774c1aab5bd60bfdc4b74cc670614899967972b153f7d
  ```
- All deltas live in `chart/<name>/config/values-hardened.yaml`: the
  allowed-files rule above refuses any other file in an adapted chart.
  Check: `scripts/lint-pins.sh`.
- Canonical securityContext block (Req 4.3) — pod level unless the chart only
  exposes container level:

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

  Check: `policies/pod-security-vpol/require-run-as-nonroot.yaml` (with the
  other eighteen policies of the carried restricted standard, on the rendered
  manifests); Check: `test/checks/securitycontext.go` (UID and GID
  65532 and the read-only root filesystem, on live pods in the e2e).

- Writable paths get named `emptyDir` mounts, one per path, commented with why
  the workload writes there (Req 4.4). Held at review.
- Every deviation from upstream defaults appears in `chart/<name>/README.md`
  as: *what changed → why → requirement or upstream issue link* (Req 4.7).
  Held at review.
- **Every chart declares what it deploys and how it is proved.**
  `chart/<c>/chart.yaml` names the definition directories the chart deploys
  (`deploys:`, the e2e matrix and the tracking scope read it, task 14.2) and
  the functional probe the e2e suite runs once its pods are Ready (`probe:`,
  a registration name in `test/e2e`'s `probes` map, task 14.3). One probe
  per chart, executed once per install for every definition it deploys
  (Req 5.5). validate fails an active definition whose chart names no probe,
  unless the policy file declares a none proof for it with a reason
  (Req 5.8 to 5.10; the active-set section above); a Go unit test holds
  every declared name to a registration, and one no chart declares is only
  logged (Req 7.24). There is no
  placeholder: a chart with nothing to prove declares no probe, and its
  definitions stay inactive or declare their gap.
  Check: `scripts/lint-probes.sh`; Check: `test/e2e/probes_registry_test.go`;
  Check: `scripts/lint-active-set.sh` (`deploys:`).

## Policy gate (Req 4.6)

- Rendered manifests of every chart are evaluated by the Kyverno policies in
  `policies/`: images referenced by digest, only from the declared registry
  namespace (`catalogue-policy.yaml` `verification.registry`), and every pod
  meeting the restricted Pod Security Standard (Kyverno's nineteen published
  policies of it, carried unedited in `policies/pod-security-vpol/` and held to
  their checksums, Req 7.14; finding F16): the pod and every container, init
  container and ephemeral container. EXAMPLE: a
  pod with `runAsNonRoot: true` whose container sets `runAsUser: 0` fails, and
  so does a non-root pod with no seccomp profile. What restricted does not
  check, the exact UID and GID 65532 and a read-only root filesystem, the e2e
  asserts on live pods (Req 5.4), on pull requests only.
  Check: `policies/require-image-digest.yaml`;
  Check: `policies/restrict-registries.yaml`;
  Check: `.github/workflows/chart.yml` (the gate's call over
  `policies/pod-security-vpol/`).
- The registry policy is rendered from that value by
  `scripts/render-verification.sh` and drift-checked like the verification
  policy (Req 7.8, 7.9; task 14.1), so a fork's gate admits the fork's
  namespace by editing one line; `policies/tests/resources.yaml` names the
  reference namespace literally and is the one fixture that edit touches.
  Check: `scripts/render-verification.sh` (`--check` in validate).
- A policy carried from a third party sits in a folder of its own directly
  under `policies/`, as upstream holds it, unedited, with a `README.md` naming
  its source (repository, commit, licence, each file's upstream path) and a
  `SHA256SUMS` written by `sha256sum` inside the folder (Req 7.14). A carried
  file changed here would be this repository's text under another's name, so a
  failure is mended by restoring upstream's file, never by a new checksum; a
  move to a newer commit is register row M35. EXAMPLE: one byte changed in
  `policies/pod-security-vpol/disallow-host-path.yaml` fails validate with
  `lint-carried: policies/pod-security-vpol/disallow-host-path.yaml: differs
  from its recorded checksum`.
  Check: `scripts/lint-carried.sh`.
- Policy fixtures live in `policies/tests/` and run via `kyverno test` in CI,
  with the kyverno version pinned in `scripts/install-tool.sh`.
  `scripts/install-tool.sh kyverno ~/.local/bin` installs that version locally
  (without the second argument it targets `/usr/local/bin`). The devcontainer
  may carry an older copy; a local run that should match CI uses the pinned
  one.
  Check: `.github/workflows/validate.yml` (the kyverno policy tests step).

## Scanning & triage (Req 6)

- Every image a PR builds is scanned by Trivy for `HIGH,CRITICAL` in
  `build.yml`; the gate fails on any finding **not** excused by an OpenVEX
  statement in `triage/vex/` or a time-boxed exception in
  `triage/accepted-risk/<image>.yaml`. Check: `.github/workflows/build.yml`.
- A Grype second opinion runs on any surviving `CRITICAL` (the criterion
  behind that step, Req 6.6, was retired in the 2026-08-26 primitives pass in
  favour of the declared-consumer machinery, Req 9.11 to 9.13, which runs
  Grype on every scan as the second consumer; the step stays as a
  convention, not a promise). The step runs in `build.yml` and fails
  nothing; a person reads what it reports. Held at review.
- Red gates are cleared by a recorded decision (drop the component, a
  fix-bump PR, an OpenVEX statement with `vexctl` and `cosign attest`, or an
  accepted-risk entry) plus a `triage/LOG.md` entry, never by silencing the
  scanner. Check: `scripts/lint-log-anchors.sh` (a decision without its
  LOG citation); Check: `scripts/lint-accepted-risk.sh` (a Trivy ignore
  file outside the lane). Whether the decision is the right one is read at
  review.

- The two suppression lanes are **not** interchangeable. VEX states a vulnerability
  does not apply (or that this release carries the remedy), is attested to the
  image, and never expires; `triage/accepted-risk/` records that it *does* apply
  and we ship anyway for a bounded time, and is published in the same attested
  document as an `affected` statement, **never as `not_affected` or `fixed`**
  (Req 6.8): that would launder a business decision into a machine-readable claim
  of technical inapplicability, and every consumer would inherit it. An `affected`
  statement suppresses nothing (Req 6.35); it tells a consumer the truth, with the
  treatment, the upstream issue, the binaries and the expiry in its action
  statement (Req 6.38). Exceptions carry a treatment
  (`accept` / `transfer`), an owner, the reason avoidance and remediation were
  unavailable, a `decided_at`, and an `expired_at` no later than that decision date plus the policy file's largest ceiling (`catalogue-policy.yaml` `triage.ceilings`; the gate and the rescan then hold each entry to the tier its finding earns: the KEV ceiling when CISA lists it, else its severity's ceiling, Req 6.50, 6.51);
  `scripts/lint-accepted-risk.sh` enforces that and rejects any Trivy ignore file
  living anywhere else (Req 6.11, 6.12).
  Check: `scripts/lint-accepted-risk.sh` (the fields, the ceiling and no
  ignore file elsewhere); the `affected` statement is written by
  `scripts/compile-vex.sh`.

A daily `rescan.yml` cron re-scans every platform manifest of every published
digest for CVEs that land after merge, attests a scan report again when its
findings changed or the attested one is as old as `triage.report_max_age`
(7 days), and re-attests the OpenVEX document when the decisions changed, both
replacing (exactly one OpenVEX attestation per digest, Req 6.42 to 6.44). Over the supported set it files one
issue per new HIGH/CRITICAL finding, closes issues on evidence with graded
`resolved:*` labels and reopens them on recurrence (Req 6.52 to 6.57), and
commits every finding's clocks to the status branch and rewrites the catalogue
status issue as their summary (Req 6.46, 6.47), all through the unit-tested `triage/rescan/` Go tools. See
`triage/README.md`.

- **The VEX consumers are a declared list** (`catalogue-policy.yaml`
  `consumers.list`, Req 9.11): exactly one authoritative (Trivy, the gate's
  scanner), every other one an adapter case in `scripts/vex-consumer.sh`
  emitting the same shape (vulnerability, purl, suppressed). A statement is
  written for the authoritative matcher; whether it lands elsewhere is the
  VEX portability block's measurement in every scan summary (Req 9.12). A
  divergence is informational unless `consumers.gating` is flipped; then
  the pull request leg, the rescan's portability step and the smoke test
  each fail on it (finding F34). A block that was not written fails those
  three by name whatever the switch says (finding F33). Example: the
  catalogue keeps the switch off, so a statement Grype does not honour is a
  DIVERGENCE row and a green run; a Trivy report that could not be
  normalised leaves no block and a red run. The README recipe
  carries one scan step per declared consumer, rendered from the list, and
  the rescan runs that recipe's published commands unchanged daily, one step
  per shell, against one supported digest (`REF` set to it), each step
  reported ok or failed with a failed step's exit code (Req 9.13): a step that fails or a suppression the authoritative consumer
  misses fails the run. Adding a consumer means: the list, an adapter case,
  a recipe step in `render-verification.sh`, a pinned install (Req 7.5).
  Check: `scripts/vex-portability.sh` (the block, and the gate under
  `consumers.gating`); Check: `scripts/render-verification.sh` (the
  recipe, `--check` in validate).
- Reading a divergence and deciding whether it matters is register row M19
  below. Held at review.
- **Every decision cites the LOG, and the citation resolves** (Req 9.18):
  an exception's `ref:` and a statement's `status_notes` name a
  `triage/LOG.md` heading as `LOG.md#<slug>` (the heading's GitHub anchor)
  or `LOG.md <date>` (a day heading); `scripts/lint-log-anchors.sh` fails
  validate on a citation that names no heading (a line inside a fenced code
  block is none, as GitHub renders it) and on a decision without
  one, so renaming a heading is caught by the records that rest on it.
  Check: `scripts/lint-log-anchors.sh`.
- **A measured execute-path claim cites one report per platform** (Req 6.74):
  a `not_affected` statement with `vulnerable_code_not_in_execute_path` whose
  evidence kind is `govulncheck`, `callers` or `function-table`, recorded on
  2026-12-24 or later, cites for each platform of each published image it
  names one line of `triage/LOG.md` that holds the run's number and the
  heading the read of that platform manifest prints (Req 6.73). The line
  stands in a section the statement cites, or anywhere in the log beside the
  statement's CVE id, which is how a later entry adds a report, since neither
  a published statement nor a written entry is edited. A claim on a structural
  basis measures no binary and is not asked. Example: a claim that names
  grafana cites one line for linux/amd64 and one for linux/arm64. Whether a
  report shows what the claim says is the reviewer's call
  (`triage/README.md`, Authoring a statement).
  Check: `scripts/lint-log-anchors.sh`.
- **A hand-written Go advisory names its functions and its fix** (Req 6.69):
  one OSV record per advisory, `triage/go-advisories/<id>.json`, the id
  `x_DHC-<year>-<number>` (`x_` is the OSV prefix of a local database),
  written only while Go's entry for the advisory is missing or names no
  function. Each package names its functions as Go's database does,
  `Func` or `Type.Method` with no asterisk, read in the module's source at
  `functions_read_at`, and one reference of type FIX names the fix they
  come from. Example: `x_DHC-2026-137181` names the seventeen functions
  openfga's fix 9b420733 changes, read at v1.18.3, because Go's
  GO-2026-7047 names none. Check: `scripts/lint-go-advisories.sh` (the
  form, the fix, the file's name); Check: `.github/workflows/validate.yml`
  (its step "hand-written Go advisories name functions their modules have",
  which runs `triage/rescan/cmd/advisory-functions`). That the functions are the ones the fix
  changes is read at review, against the fix.

## Manual controls (Req 9.14)

Every step a human takes in operating this catalogue, in one place, so that
no human-per-item control is unlabelled toil (review F13). Two classes only:
**deliberate**, kept on purpose with the reason stated, or **pending
automation**, a gap with its intended mechanism named. A review date is a
column, not a class. The manual's operator paragraphs cite these rows by id;
a row that names no fork switch is one a fork keeps or changes by removing
the step altogether.

- **A review date in the register is read** (Req 9.14; the owner's option 3
  on finding F92, 2026-12-05): a "Review by" cell starts with a plain
  `YYYY-MM-DD` date (then `:` and what is to be done), with `none`, or with
  `per ` (the date lives in each record). `scripts/lint-register-dates.sh`
  fails validate on a date before today and on a cell that starts with
  anything else, and warns within `expiry_warning` (14 days); the daily
  rescan writes the same lines to its summary. Example: on 2026-12-05 M5's
  old date failed with `M5: review-by 2026-10-22 passed 44 days ago (Req
  9.14)`, and M13's old cell `valkey: 2026-12-24` failed as not starting
  with a date, none or per.
  Check: `scripts/lint-register-dates.sh`.

| Id | Step | Class | Reason | Fork switch | Review by |
|---|---|---|---|---|---|
| M1 | Complete a tool-pin bump: record the new sha256 in `scripts/install-scanners.sh` or `scripts/install-tool.sh` (and the hash in `.github/requirements-ci.txt`) after comparing the release's checksums with a second source; `scripts/check-pin.sh <tool> <version>` does the comparison for the tools of the two scripts and prints the line to record (Req 7.5, 7.32). Renovate writes none of these checksums (Req 7.35). Check: `test/renovate/managers.test.mjs` | deliberate | A checksum that updates itself verifies nothing: CVE-2026-33634 republished bytes under already-adopted versions. The second source is a Sigstore bundle, SLSA provenance, or the binary's embedded source commit (measured 2026-09-08: trivy, grype, kyverno and crane sign or attest, kind does not; lychee does not either, 2026-11-20: like kind it has no independent second source, and the release's `.sha256` file and GitHub's own asset digest only confirm the download, since both change with the asset) | A verifier over the published signature where one exists, leaving the unsigned tools human | none |
| M2 | Review and merge build-layer bumps (`dhi.io/build` frontend, `dhi.io/golang` builders) | deliberate | A toolchain change moves stdlib findings in every compiled image at once; the scan-gate delta is what the reviewer reads | `automerge: true` on the build-layer rule in `renovate.json5` | none |
| M3 | Decide a finding: write a VEX statement (`vexctl`, `triage/vex/`), an accepted-risk exception (`triage/accepted-risk/`), a fix bump, or a drop, and the LOG entry that argues it (Req 6.4, 6.5) | deliberate | Judgement is the human's; everything mechanical around it (compile, lint, ceilings, the issue lifecycle, expiries, the status clocks) is automated | none: a fork automates evidence, never the decision | per entry: the exception's `expired_at`, the statement's LOG citation |
| M4 | Sign hardened-app's release tags in its own repository (the `signed-commit` class needs a verified commit) | deliberate | The authenticity signal rests on a key only a person holds; the refresh refuses an unverified bump (Req 3.8) | The definition's class, or an upstream whose release workflow signs with a Sigstore identity | none |
| M5 | Keep cosign on the v2 line (`COSIGN_VERSION` in `scripts/install-tool.sh`, ADR 0003): Renovate offers the bumps since D4, a human records the checksum and holds the major | deliberate | Re-measured on 2026-12-05 against the pins, kyverno 1.19.2 and trivy 0.76.1, with cosign v3.1.6 (`data/spike-cosign-v3-2026-12-05.md`, LOG 2026-12-05; the first measurement, 2026-08-22, is ADR 0003's): Trivy 0.76.1 now reads v3 bundles (`--vex oci` applies a v3 OpenVEX attestation as it does a v2 one), so Trivy is no longer a blocker; Kyverno 1.19.2 reads v3 only with `type: SigstoreBundle` on the verifyImages entry, which refuses the v2 signatures, and a policy with both entries refuses both, so no single policy admits the v2 digests already published and new v3 ones; cosign v3.1.6 has no `attest --replace`, which `scripts/reattest.sh` and ADR 0004 rest on. The owner's decision of 2026-12-05: stay on v2. The daily smoke test is the control that would catch an unmeasured move | The pinned version | 2027-03-01: re-measure; a move to v3 needs all three: cosign v3 has an `attest --replace` equivalent or re-attestation is redesigned without it; the admission policy, of Kyverno's image kind since 2026-12-16 (task 22.6), reads both layouts across digests (measured 2026-12-15, ADR 0006 point (c)), and the move has a plan for a v2 digest that gains a v3 bundle, whose v2 attestations the image kind then no longer reads, and for the signature demand in bundle mode, where any bundle of the releaser counts; keyless signing with v3 is measured in CI (it could not be measured locally) |
| M6 | Re-verify the sources of the DHI redistribution memo (`data/dhi-terms-2026-08-21.md`, last re-verified 2026-12-04 in `data/dhi-terms-2026-12-04.md`) and re-decide the terms statement in `SECURITY.md` (F12 e) | deliberate | Docker revises the cited pages often (the DSSA and the Terms of Use were both rewritten on 2026-08-26); the memo says it holds for a few months, and the tension between the "not on a standalone basis" sentence (DSSA 2.1, Terms of Use 5) and Apache-2.0 is unresolved by any Docker document | A fork under different terms replaces the memo and the statement | 2027-03-04 |
| M7 | Review and merge upstream chart version bumps (`chart/<name>/chart.yaml`, the helm-datasource manager, Req 3.11) | deliberate | A chart release can change what the overlay's values mean; the upgrade e2e argues the rest | `automerge: true` on the helm rule | none |
| M8 | Review and merge grafana repackage bumps (the tarball, `refresh-grafana.sh`, ADR 0002) | deliberate | A repackage bump swaps a binary we did not build; the cross-origin checksum is agreement of origins, not a signature | Convert the definition to from-source, or automerge patch bumps of the repackage archetype | none |
| M9 | Merge the first two patch bumps of a from-source upstream the approval job approved, then set `automerge: true` on that rule in `renovate.json5` with its expectation in `test/renovate/managers.test.mjs` (Req 3.5); approve Renovate majors on the Dependency Dashboard (Req 3.4), and review and merge minor bumps of a from-source upstream (cert-manager, hardened-app, valkey), which open as pull requests and never automerge (Req 3.5) | deliberate | A major of anything is a review, not a bump; Req 3.5's automerge is scoped to patch updates of a from-source upstream, and minors and majors of any upstream are reviewed (the rule's comment in `renovate.json5`): the reviewer reads the diff's coherence and lets the gates argue the rest. Example: a valkey minor opens as a pull request that waits for a merge by hand | `dependencyDashboardApproval` off for a datasource; for minors, `matchUpdateTypes` on the Req 3.5 automerge rule | none |
| M10 | Fix-forward hand-bumps between upstream releases: a `go/bump@v2` step in a definition's fetch phase with a `# renovate:` marker and a LOG entry naming the version at which it is dropped (Req 6.5). The fixtures in `test/renovate/managers.test.mjs` assert the pin at or above the version that fixes the finding, not an exact value, so a newer patch of the same module passes on its own (2026-11-10) | deliberate | The fix lane cannot wait for the next upstream release when a finding is KEV-listed or over its ceiling; the floor stays tracked | none: it is the fix treatment | per entry: the LOG names the drop version |
| M11 | Feed a grafana build id (`REFRESH_GRAFANA_BUILD_ID`) when no public index carries it yet | deliberate | The refresh refuses by name rather than guessing; the pin is still the sidecar checksum, so a wrong id can only refuse or verify | The `.deb` route (ADR 0002) makes the id unnecessary | none |
| M12 | File an upstream issue from a draft under `triage/upstream/` and record its number (a transfer's tracker, Req 6.5) | deliberate | An outward-facing report carries the owner's name and measurements; it is reviewed like code before it is sent | none | none |
| M13 | Re-decide a compat variant at its `review_by` date (`chart/<name>/chart.yaml` `compat:`, Req 4.8) | deliberate | A shell shipped for a chart's sake is a cost with an owner and an expiry; validate fails the day after the date, on a `review_by` more than `compat_ceiling` (92 days, `catalogue-policy.yaml`) after `decided_at`, and on a `decided_at` after today (finding F17). Example: decided 2026-11-23, `review_by` 2026-12-24 passes, 2027-03-01 fails. On a pull request and a push to `main` validate also compares with the base and fails on a `review_by` moved without a later `decided_at` (the owner's option B of 2026-12-02): 2026-12-24 moved alone to 2027-02-23 fails, a re-decision with `decided_at` 2026-12-20 and `review_by` 2027-03-20 passes | Whether compat is allowed at all | none: the date lives in `chart/<name>/chart.yaml` `compat.review_by`, held by `scripts/lint-compat.sh` |
| M14 | Revoke a digest: the entry in `triage/revocations.yaml`, the advisory, the replacement release or the version deletion (`docs/user-manual.md`, "Revoke a digest", Req 9.5) | deliberate | The record drives the mechanics; the decision that a digest must not be pulled is not one a rescan makes | none | none |
| M15 | Repository settings only the administrator holds: private vulnerability reporting on, the ruleset kept equal to its committed export, the weaker ruleset retired, packages public on first publish (Req 9.2, 9.8, 2.21); reporting and the rulesets are items 8 to 11 of the manual's "Operator setup", which `scripts/preflight.sh` reads (Req 7.21) | deliberate | GitHub exposes these as settings, not as files; the daily rescan asserts each and fails by name when one drifts (Req 9.3, 9.9, 2.21) | none: the GitHub coupling is accepted (design Decision 10) | none |
| M16 | Merge a pull request over the one-review rule, the recorded bypass (SECURITY.md, Governance) | deliberate | With one maintainer a review nobody else can give is theatre; the required checks are the gate | A second maintainer in `CODEOWNERS` and `require_code_owner_review: true` in the committed ruleset | none |
| M17 | Dispatch a build (a release) or a rescan by hand | deliberate | A human asking for a release gets one: the dispatch path never runs the publish-on-change comparator | none | none |
| M18 | Decide what a supply-chain signal means (the rescan's `supply-chain` issue: a tag that moved, a rotated key, a compromise, a changed origin; Req 3.10) | deliberate | The rescan can measure a mismatch, not its cause; it fails daily and keeps the issue open until someone decides, while every other daily assertion and the status issue keep running (D1) | none | none |
| M19 | Read the VEX portability block and decide whether a divergence matters (Req 9.12) | deliberate | Matcher semantics differ across scanners; a divergence is information about portability, not a defect in the statement, until someone says otherwise | `consumers.gating: true` in `catalogue-policy.yaml` fails a run on a divergence: the pull request leg, the rescan's portability step and the smoke test (finding F34, 2026-12-02) | none |
| M20 | Review chart image-pin tag bumps (a new image release reaching a chart; digest-only bumps automerge, Req 3.12) | deliberate | A tag move is a release reaching the deployed chart; the upgrade e2e runs, a human reads its result | `matchUpdateTypes` on the digest automerge rule | none |
| M21 | When forking, the registry-namespace literals in `renovate.json5` are written by the rename command, `scripts/rename-catalogue.sh` (Req 7.19, task 29.3), and no longer by hand: the two chart-pin managers' `matchStrings`, the cert-manager chart-pins group's `matchDepNames`, the digest-automerge rule's and the "chart image versions" rule's `matchPackageNames` (five sites), with the expectations in `test/renovate/managers.test.mjs` that name them. They stay literals, so an edit by hand at one site is still possible. Measured on 2026-12-26 on a renamed copy, one site set back at a time: either `matchStrings` and the digest-automerge `matchPackageNames` turn `test/renovate/managers.test.mjs` red, without naming the line; a `matchDepNames` entry set back turns nothing red. Measured on 2026-12-29 the same way: the "chart image versions" `matchPackageNames` set back turns the suite red too | deliberate | Renovate reads no policy file and a regex manager's match strings take no value from one; the tracking block covers what can be rendered (task 14.2), the namespace cannot be (review 4.7) | `verification.registry` in `catalogue-policy.yaml` is the value; the command writes the literals with it, and the fixtures fail when a manager stops matching the catalogue's own images | none |
| M22 | When forking, the reference namespace in the Kyverno fixture `policies/tests/resources.yaml` is written by the rename command, `scripts/rename-catalogue.sh` (Req 7.19, task 29.3), and no longer by hand. Measured on 2026-12-26 on a renamed copy with one image line of the fixture set back: `kyverno test policies/tests/` turns red (`Want pass, got fail` for `good-pod`), without naming the line | deliberate | A fixture states its expected values as literals; one that read the value under test would prove nothing. The policy itself renders from the policy file (task 14.1) | `verification.registry`; the command writes the fixture with it | none |
| M23 | Keep GitHub Pages enabled with source "GitHub Actions" and its `github-pages` environment without reviewers or wait timers (Req 6.61, 6.62); items 4 and 14 of the manual's "Operator setup", which `scripts/preflight.sh` reads (Req 7.21) | deliberate | GitHub exposes Pages as a setting; the rescan's page job fails by name when the deployment is refused or the served data is not the run's, and a reviewer on the environment shows as a rescan waiting for approval. `release.page: false` turns the page off for a fork without Pages | `release.page` | none |
| M24 | Approve a grafana minor stream in the Dependency Dashboard when it has become the stable maintenance track, that is, when the next minor has shipped (triage/LOG.md 2026-09-10) | deliberate | Grafana runs a feature track and a maintenance track in parallel and patches both; the definition rides the maintenance track, so a minor is a decision, not an update. 13.2.1 measured 32 CVEs across eleven newly bundled plugin binaries against the stable line's 14 | the two `grafana/grafana` rules in `renovate.json5` (`separateMultipleMinor`, `dependencyDashboardApproval` on minors) | none |
| M25 | Dismiss a Dependabot alert on a repository dependency, with its reason, when its fix PR is declined (Req 3.15); bump by hand the Action an `actions alert:` issue names (or dismiss its alert), then close the issue by hand once the alert is fixed or dismissed (Req 3.14, review F14) | deliberate | The repository's own dependencies (the test harness, the rescan tool, the CI pins) have no VEX lane and need none: a reported alert opens a fix PR by default (Req 3.14), and declining it is a dismissal that carries name, reason and date, which Renovate honours by opening nothing. An alert in the actions ecosystem is reported, not fixed automatically: Renovate maps no alert of that ecosystem to a manager, so the daily rescan files or updates one issue per open alert instead (example: `actions alert: actions/checkout GHSA-xxxx-xxxx-xxxx`), and the pin is bumped by hand or the alert dismissed with its reason. The rescan never closes such an issue: it is closed by hand once its alert is fixed or dismissed. Measured 2026-09-20: the harness never executes the code the two open alerts name, and the fixes were still taken, a CI-proven bump costing less than a defended analysis | none: the fix PR is the default | per alert |
| M26 | Dispatch the rescan with a drill input (`drill: kev-outage` or `kev-synthetic`; task 16.8, Req 6.59, 6.60) | deliberate | The declared substitute (`triage.drills` in `catalogue-policy.yaml`) replaces the KEV feed address for that run alone, on the same code path; a run attests scan reports as any dispatch does; with `kev-outage` the fetch fails, the run is red by name and publishes no issue set, status or page (observed 2026-10-23); with `kev-synthetic` the feed is read, the issue set, the status and the page publish with the KEV column from that feed, and the run is red only when an exception breaches the 14-day KEV tier, by name (observed 2026-10-25); the next scheduled run reads the declared feed and publishes | none: a fork declares its own substitutes | none |
| M27 | Remove what a retired repository still serves: when the rescan names a repository on the removed list with tags left, delete those versions or the package (Req 2.31, 2.32) | deliberate | Deleting published bytes breaks whoever pins them, so a person decides it; the entry is demanded by validate and the tags left are reported by the rescan every day | none: an entry leaves the `removed:` list only when its pair is published again | none |
| M28 | Keep the gates required: when a gate job is added, renamed or retired, change `required_status_checks` in `.github/rulesets/main_sec.json` and `governance.required_checks` in `catalogue-policy.yaml` in that pull request, then apply the export to the live ruleset with the administrator's token (`gh api --method PUT repos/<owner>/<repo>/rulesets/<id> --input .github/rulesets/main_sec.json`; `.github/rulesets/README.md`, Req 9.8, 9.9, finding F32) | deliberate | Only the administrator can write the live ruleset; the rest is checked. Validate's `lint-governance-policy.sh` fails an export that drops a declared check (deleting `build gate` from `main_sec.json` fails with `main_sec.json does not require "build gate"`), and the daily `check-governance.sh` fails on any difference between the export and the live ruleset. Example: `PR body` (finding F28) entered the declaration and the export in one pull request and was applied live by the owner before the merge | `governance:` in `catalogue-policy.yaml` | none |
| M29 | Redraw a lane in the pull request that changes it: its Mermaid graph and the step table under it in `docs/lanes.md`, each new step naming its criterion and, where it rests on one, its design decision (Req 9.21) | deliberate | Nothing reads `docs/lanes.md` against the workflows: a lane graph can lie the way prose can, and review holds it, not a lint (design Decision 16, Consequences; the owner's option 3 on finding F38, 2026-11-29). Example: a step added to `build.yml`'s release job gets its box in the release lane's graph and its row in the table under it, in that pull request | none | none |
| M30 | Merge a bump of `actions/attest-build-provenance` by hand and watch it: read the action's release notes for the bundle's media type, the number of log entries, the signed entry timestamp and the log it writes to; merge; read the four provenance steps of the next release (`docs/user-manual.md`, "A release stopped at the provenance steps", Req 2.27) | deliberate | A green pull request says nothing about the new version: the suites read a bundle recorded with v4.2.2, and the four steps run on `main` only. Renovate offers each bump after three days and never automerges an Action (the `github-actions` rule in `renovate.json5`). A release the new version stops is answered by reverting the bump, never by loosening a refusal | `release.provenance: off` in `catalogue-policy.yaml` skips the four steps | none |
| M31 | Re-store a lost provenance statement: for a tagged digest that lost its provenance layer, read the statement from GitHub's attestation store (`gh api repos/<owner>/<repo>/attestations/sha256:<hex>`), store it with `scripts/unpack-provenance.sh store` and check it with `scripts/check-provenance.sh verify`, once per digest that lost it, the index and each platform manifest (`docs/user-manual.md`, "A release stopped at the provenance steps", Req 2.27) | deliberate | The statement is never lost, GitHub's store keeps it; only the layer beside the digest can be, when another writer pushes the attestation manifest in the instant between the store step's question and its push (the registry has no conditional write). Seen as a reference the status issue's provenance line names as not covered (Req 2.29) | `release.provenance: off` | none |
| M32 | Activate or deactivate a definition: add or remove its directory name in `active_set:` of `catalogue-policy.yaml`, write its product record under `products` or comment it out where it stands with the date and the pull request (Req 7.16), and commit the re-rendered tracking block (`scripts/render-tracking.sh`) in the same pull request; a group moves whole (`docs/user-manual.md`, "Add an image definition" step 5 and "Deactivate a definition", Req 1.13 to 1.16, 1.18) | deliberate | Which images the catalogue stands behind is a decision; what follows it is mechanical: the nightly, a dispatch, Renovate's tracking, the e2e matrix and the daily re-checks all read the list. Example: grafana was deactivated on 2026-10-19 and active again from 2026-11-10 | `active_set` in `catalogue-policy.yaml` | none |
| M33 | Renew `DHI_TOKEN` (with `DHI_USERNAME`) before it expires and update both places that hold it, the repository's secrets and those of the environment `renovate` (`docs/user-manual.md`, "Operator setup", items 1 to 3, Req 2.1, 3.14); `scripts/preflight.sh` reads that GitHub holds the names, never their values (Req 7.21) | deliberate | A token is a credential only its holder can issue: the DHI token is a Docker Hub account's. Renovate's own token needs no renewal: each run asks GitHub for one that lives an hour (Req 3.16). A missed renewal shows by name: the `build` step "log in to dhi.io (frontend + builder pulls)" fails when the DHI credentials no longer log in | none: a fork issues its own | none: the token's expiry is read where it is issued (dhi.io) |
| M34 | Move the catalogue to another registry than GitHub's: edit the registry's host at its three workflow places together with their credentials, the step "log in to ghcr.io" of `build.yml` and of `rescan.yml` (its `registry:`, `username:` and `password:`) and the step "give kind nodes ghcr pull credentials" of `e2e.yml`, beside `verification.registry` in `catalogue-policy.yaml` (Req 7.15, task 21.4) | deliberate | Each login passes GitHub's own token (`github.actor`, `GITHUB_TOKEN`), which only GitHub's registry accepts, so a host read from the policy file would move the logins and not the credentials: the owner's decision of 2026-12-09 on task 21.4. A fork that stays on GitHub's registry under its own name keeps the host `ghcr.io` and edits nothing here. A forgotten place shows on main: the first build fails at its push, the first rescan at its login. Another registry is also not measured for `scripts/check-visibility.sh`'s anonymous token path and ADR 0005's provenance storage | `verification.registry`; the three places follow it by hand | none |
| M35 | Move the carried restricted standard (`policies/pod-security-vpol/`) to a newer commit of `kyverno/policies`: copy the policy files of upstream's `pod-security-vpol` folder at that commit over these, write `SHA256SUMS` again with `sha256sum` inside the folder, update the commit and the table in its `README.md`, and run the self-test and the chart gate under the pin in the pull request (Req 7.14, 4.6; the folder's `README.md`) | deliberate | The standard is the carried text at its commit and must not change unseen: `scripts/lint-carried.sh` fails validate on any file that differs from its line, so a move is a reviewed act; Renovate tracks no such folder. A file upstream adds comes along and is applied at once by the gate's folder argument; one the pinned Kyverno cannot parse turns the self-test red naming it, while the gate's `kyverno apply` drops the whole folder in silence (ADR 0006, point (b)) | none | 2027-06-16 |
| M36 | Keep the status branch's deploy key: one deploy key with write access and no other, its private half the secret `STATUS_DATA_DEPLOY_KEY` in the environment `status-data`, which serves `main` alone and has no reviewers; replace it when it may have leaked, and disable the ruleset `status-data-writer` only to repair the branch by hand (Req 6.71); items 5 to 7 of the manual's "Operator setup", which `scripts/preflight.sh` reads (Req 7.21) | deliberate | Only the administrator can create a deploy key and an environment. The ruleset's exception is for deploy keys as a kind, so a second one with write access could push there too. A missing or wrong key fails the rescan's job "commit the status data" by name | none: a fork creates its own | none |
| P2 | Append VEX claims for the new tag on a grafana bump: a published claim stays at its tag (Req 6.22), so a person appends, in a triage session, a statement for the new tag where the claim holds, with its own later timestamp (2026-09-03 for 13.1.5 they were still moved in place, which finding F23 ended on 2026-12-01) | pending automation | The mechanical half is scriptable: a claim whose module version is unchanged by the bump is appended for the new tag; only a changed module version needs a person | none: the intended mechanism is a postUpgradeTask beside `refresh-grafana.sh` | none |

**Automated since the register was decided** (F13's three automations and
the ones cluster C added), kept here so the list of human steps reads
against what it used to be: closing and reopening `cve` issues on evidence
(task 10.6, Req 6.52 to 6.57); tracking upstream chart versions (task 11.4,
Req 3.11); automerging digest-only chart image pins (task 11.4, Req 3.12);
re-verifying every definition's authenticity signal daily (task 11.3,
Req 3.10); discarding an unchanged nightly rebuild (task 9.2, Req 2.15);
asserting the repository's governance and its revocation record daily
(tasks 13.2, 13.3, Req 9.3, 9.7, 9.9); tracking the cosign pin, the Action
pins, the Go modules and the probe image (review D4, 2026-09-09; the row
that was P1); opening a fix pull request for every vulnerability alert on
a repository dependency (task 11.7, Req 3.14, 2026-09-20).

## Pull requests (Req 7)

- One logical change per PR; definition bumps and chart changes do not mix
  unless a bump forces the chart change (say so). Held at review.
- PR description references the requirement IDs it serves: at least one
  requirement as the requirements document numbers it, both numbers
  (`Req 7.4`, `Req 1.16`; `Req 7` alone is not one), or a review finding,
  an uppercase `F` standing alone with a number of 1 or more (`F28`; `xF28`,
  `F28a` and `F0` are not one). A disposition (`D1`), a task
  (`task 14.2`), an issue (`#441`) or a commit hash holding F and digits
  (`af28c1d`) does not count. Before this test and the TL;DR test below,
  `scripts/check-pr-body.sh` removes HTML comments (one line or several; one
  left open runs to the end of the body), fenced code blocks (opened by three or
  more backticks or tildes; one left open runs to the end) and inline code spans, so an id only
  inside them does not count. Example: a body made from
  `.github/PULL_REQUEST_TEMPLATE.md` names no id until the author writes one
  outside its comments, and an id written in backticks does not count;
  `Serves Req 7.4 (F28).` as plain text does. The check runs in its own
  workflow, `.github/workflows/pr-body.yml`, whose job `PR body` is a
  required check of the `main_sec` ruleset.
  Check: `.github/workflows/pr-body.yml`; Check: `scripts/check-pr-body.sh`.
- The PR body opens with a `## TL;DR` section: what the pull request ships
  as of its head, in a few lines a reader can merge from. It is updated
  whenever a review comes in, naming each finding's disposition (fixed in
  which commit, accepted, re-decided), so the body, not the threads, says
  what landed (rule of 2026-10-16). `scripts/check-pr-body.sh` reads the
  first non-empty line once comments and code are removed (the rule above):
  with blanks and a CR trimmed on both sides it must be exactly `## TL;DR`.
  One note may stand above it (the owner's decision of 2026-12-08), the one
  Renovate puts above a body it cut for GitHub's size limit. It has two
  forms: `> **Note:** This PR body was truncated due to platform limits.`
  (Renovate 42), or `> [!NOTE]` and directly under it
  `> This PR body was truncated due to platform limits.` (Renovate 45). As
  the first non-empty line or lines, trimmed the same way, it is passed over
  once, and the next non-empty line must be the heading. It is compared as
  that exact text; no other line is passed over.
  Example: a body whose first line is `## TL;DR` passes, and so does one
  opening with an HTML comment and then `## TL;DR`, and one opening with
  that note, a blank line and `## TL;DR` (#411 on 2026-12-08); one opening
  with `## Summary`, `TL;DR: adds the lint`, `## TL;DR: x`, `##TL;DR` or
  `# TL;DR`, with `## TL;DR` only inside a fenced block, with the note
  twice, or with `> **Note:** This PR body was shortened.` above the
  heading, fails with
  `::error::check-pr-body: the body does not open with a '## TL;DR' heading`.
  An empty body fails. `.github/workflows/pr-body.yml` runs on `opened`,
  `edited`, `synchronize` and `reopened`, so editing the body re-runs that
  one job, not validate. No author is exempt: Renovate opens its pull
  requests as its GitHub App (Req 3.16), and its
  bodies open with the `prHeader` of `renovate.json5`, `## TL;DR` and then
  `Dependency update by Renovate (Req 3.2): the table below names each
  update, its source and age.`, above Renovate's own updates table. It is set
  at the top level only, so no packageRule and not `vulnerabilityAlerts`
  takes it away (an automerge pull request the check fails never merges,
  Req 3.5, 3.12). That the TL;DR is updated when a review comes in is read
  at review.
  Check: `.github/workflows/pr-body.yml`; Check: `scripts/check-pr-body.sh`;
  Check: `test/renovate/managers.test.mjs` (the `prHeader`: Renovate's
  default body under it passes `check-pr-body.sh` for every manager and
  update type, a vulnerability fix included; and a body the pinned Renovate
  cut for GitHub's size limit passes it too, so a later Renovate that words
  its note differently fails in the pull request that bumps it).
- A pull request's own change is, for the commits between the merge base with
  the default branch and the head, each file's status (added, deleted,
  modified), old and new mode, and removed and added lines in order without
  line numbers and context (a binary file has its blob ids instead; a rename
  is one deletion and one addition) (Req 7.29). Two changes are equal when the
  sets of files are equal and each file's record is equal. No command uses
  `scripts/pr-change.sh` yet: the merge command (Req 7.29, task 34.16) will.
  Check: `scripts/pr-change.sh`.
- Green checks required: the `main_sec` ruleset requires them before merge.
  No pull request check reads the ruleset, so a pull request never fails on
  this rule: the daily rescan detects drift, comparing the ruleset's required
  checks with `.github/rulesets/main_sec.json` (`scripts/check-governance.sh`
  in `rescan.yml`, Req 9.8, 9.9) and failing that run by name, after the
  fact. Held at review.
- `.github/workflows/renovate-approve.yml` approves two kinds of Renovate's pull
  requests without a person, patch bumps of a from-source upstream and
  digest-only bumps of catalogue image pins under `chart/`, after asking each
  new value's origin (Req 3.18, 3.19); every other one waits for the
  maintainer's review. It is the one workflow started by `pull_request_target`
  and never checks out or runs a file of the pull request; GitHub runs it
  solely while the repository's Actions policy allows that trigger for it.
  Check: `scripts/lint-workflow-policy.sh`; Check: `scripts/judge-renovate_test.sh`.
- Digest-only bumps of catalogue image pins under `chart/` automerge on green
  required checks, and so do patch bumps of a from-source upstream once the
  maintainer has merged two that were approved that way; nothing else does
  (Req 3.5, 3.12); majors wait behind Dependency Dashboard
  approval (Req 3.4); every third-party release bump has aged three days
  before its PR exists (Req 3.7), except the exemptions in the pin rules
  above (the docker datasource, the probe image, versioned runners, a
  vulnerability alert's fix).
  Check: `test/renovate/managers.test.mjs` (the automerge scope and the age).
- Review checklist: pins intact, conventions above, README deviations updated,
  test evidence for behavior claims. Held at review.
- A definition outside the active set is frozen: a pull request changing a
  file under its directory, or under a chart deploying no active definition,
  fails validation naming it (Req 1.16). Activate the definition in the same
  pull request (`active_set` in `catalogue-policy.yaml`) or leave it; deleting
  the directory passes this check, since a deletion changes nothing frozen.
  Check: `scripts/lint-active-set.sh`.
- A published pair (definition directory, the repository its `image:` line
  names) leaves the tree only with an entry in the `removed:` list of
  `catalogue-policy.yaml`, in the same pull request: a deleted directory, a
  renamed one and a changed `image:` line all count (Req 2.31,
  `scripts/lint-removed.sh`). The daily check then fails the rescan while the
  repository serves tags to an anonymous consumer (Req 2.32,
  `scripts/check-removed.sh`). An entry leaves only when its pair is
  published again, so one for a pair that never existed stays: check it
  before merging. A push to `main` is compared with the commit before it, so
  a merge over a red check or a direct push is reported after the fact.
  Check: `scripts/lint-removed.sh`; Check: `scripts/check-removed.sh`.
- A key of `catalogue-policy.yaml` has its line in
  `catalogue-policy.schema.yaml`: a pull request that adds or renames a key
  of the policy file changes the schema with it, or validate fails naming
  the key by its dotted path (Req 7.12). The schema also holds each value to
  its type, its list of words or its pattern. A rule no reader of the file
  makes is named as the schema's own in a comment at its key, and the
  schema's header says what stays with the readers. A map keyed by data (a
  workflow, a drill, a feed, a role, a proof) takes a new entry without a
  schema line. Example: `kev_cieling: 7d` written for `kev_ceiling` fails
  with `triage.kev_cieling: Unexpected element` and
  `triage.kev_ceiling: Required field missing`.
  Check: `scripts/lint-policy-schema.sh`.
- The ruleset that enforces the gates is code: `.github/rulesets/main_sec.json`
  (GitHub's export format) keeps requiring every check and rule type that
  `catalogue-policy.yaml` declares under `governance:`, with the strict
  up-to-date setting and `dismiss_stale_reviews_on_push` on (Req 3.19), and stays switched on for the default branch
  (`enforcement` `active`, `target` `branch`, `~DEFAULT_BRANCH` in
  `conditions.ref_name.include` and not in its `exclude`); every declared
  check is a job name in a workflow; validate fails naming what the export
  lacks (Req 9.8, finding F32). Example: deleting `build gate` from the export turns validate red
  with `main_sec.json does not require "build gate"`. The export matches the
  live ruleset: the daily rescan detects drift, comparing the export with the
  live ruleset through anonymous reads in both directions
  (`scripts/check-governance.sh` in `rescan.yml`, Req 9.8, 9.9) and failing
  that run by name, after the fact. Example: a required check added to the
  export (as `PR body` was) and not yet applied live turns the next rescan
  red. That daily comparison holds the export's name, target, enforcement,
  conditions and the values inside its rules equal to the live ruleset; it
  cannot see bypass actors, which anonymous reads withhold, so nothing
  compares them. No declaration covers bypass actors or the values inside
  the rules other than these two settings: a change to either in the export
  and the live ruleset alike stays green, and only review catches it.
  Check: `scripts/lint-governance-policy.sh`; Check: `scripts/check-governance.sh`.
- `CODEOWNERS` names the maintainer per lane (Req 9.10), and
  `require_code_owner_review` in the ruleset export is the switch a second
  maintainer flips. Held at review.
