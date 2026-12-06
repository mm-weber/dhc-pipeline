# RFC 0003: What an adopter can set, and one configuration file

Date: 2026-12-06 · Status: **proposed: an RFC for discussion, not decided** · Requirements: none yet (it builds on Req 7.7 to 7.10; a step taken from this RFC gets its own conductor track with EARS criteria) · Measured at commit b04ef80 (#481) · Builds on [RFC 0002](rfc-0002-substrate-choice.md), design Decisions 9, 10 and 11

## Context

**The question.** The owner asked on 2026-12-06 for every value that can be
set across this repository today, for a critical look at which values should
be settable and are not, and for how hard one central configuration file
would be.

**The working assumption (the owner's, 2026-12-06).** The project aims to be
an open-source, extensible set of workflows that anyone can run for their own
supply chain, on a substrate they choose: Docker Hardened Images or Wolfi.

**Words used here.**

- **Adopter**: someone who runs these workflows for their own images. The
  design calls this a fork.
- **Setting**: a value an adopter may change without changing code.
- **Declared home**: `catalogue-policy.yaml`, which Req 7.7 makes the one
  committed home of every declared value.
- **Pin**: a version with a checksum that Renovate moves.
- **Test seam**: a variable that exists so a test can replace a clock, an
  address or a helper.

**How each statement is marked.**

- **measured**: counted at b04ef80 with a small script; the method is named;
- **read**: read in a named file;
- **inferred**: a reading of the counts or of a file, not a count.

**What was not measured.** Whether a test or a drill exercises each setting
(the ledger in `docs/live-evidence.md` holds that). What adopters ask for:
there are none yet. The rules inside `renovate.json5` were counted, not read
one by one.

## Today

**In short.** One declared home exists and is enforced. Its header says
"Every value here is a fork switch", and it holds 97 settings. What an
adopter cannot set there falls into four groups: the substrate, which is
declared nowhere; the adopter's own name, repeated in 39 other files; a few
values fixed in code that differ per adopter; and what GitHub or another tool
keeps in a file or a screen of its own.

### Where a value can be set today

| Where | What | Kind | How counted |
|---|---|---|---|
| `catalogue-policy.yaml` | 97 settings: `workflows` 37, `triage` 25, `verification` 16, `release` 7, `feeds` 4, `governance` 3, `consumers` 2, `active_set` 1, `removed` 1, `compat_ceiling` 1; `proofs` is empty | measured | leaf values of the parsed YAML; a list counts once |
| Files that name it | 27 scripts, 4 workflows, 4 Go files | measured | the file name appears in the file; test files left out |
| Environment variables with a default | 45 names in the scripts | measured | `${NAME:-default}` and its variants on non-comment lines; test suites left out |
| Workflow files | 7 workflows: 5 dispatch inputs, 3 schedules, 14 `runs-on` lines (13 `ubuntu-latest`, 1 `ubuntu-24.04`), 30 `uses:` lines, 4 secrets, no repository variable | measured | parsed YAML and text |
| `renovate.json5` | 655 lines, 14 custom managers | measured | line count; `customType` entries |
| Tool pins | 11 tools: 9 in `install-tool.sh`, 2 in `install-scanners.sh`; 2 Go toolchains written in 4 workflow places; the Renovate image | measured | `*_VERSION=` lines; `GOTOOLCHAIN:` lines |
| Definitions and charts | 7 definitions, 4 charts | measured | directories under `image/` and `chart/` |
| GitHub's own screens | repository settings, Pages, secrets | read | register rows M15 and M23, `docs/CONVENTIONS.md` |

### How the declared home reaches the code

| Way | Example | Held by | Kind |
|---|---|---|---|
| Read at run time | `release.provenance` through `release-policy.sh`; the `triage` section through `triage-policy.sh` | the reader refuses a value it does not know, by name | read |
| Rendered into a committed file | the `verification` section into `policies/verify-catalogue-images.yaml` and the README block | `render-verification.sh --check` (Req 7.9) | read |
| Written a second time as literal text | every schedule, permissions block and dispatch input in `.github/workflows/` | `lint-workflow-policy.sh` (Req 7.10) | read |
| Listed as a copy | `feeds`: "nothing reads an address from here" (the file's own comment) | `lint-trust-table.sh` reads the names only | read |

### The 45 environment variables

Sorted by name and default; the uses were not read one by one (inferred).

| Kind | Count | Examples |
|---|---|---|
| Test seams | 21 | `DHC_TODAY`, `INSTALL_TOOL_BASE_URL`, `REATTEST_DEFINITION_OF` |
| Operating values with a default | 11 | five retry delays, `DHC_RETRY_RESTS`, `DHC_RETRY_AFTER_CAP`, `DHC_GOVERNANCE_MAX_WAIT`, `DHC_GITHUB_API`, `REATTEST_REKOR`, `TRIVY_DB_REPOSITORY` |
| Set by the runner, or a credential | 7 | `GITHUB_TOKEN`, `GITHUB_STEP_SUMMARY`, `TMPDIR` |
| Fed by a person for one run | 3 | `REFRESH_GRAFANA_BUILD_ID` (register M11) |
| Message defaults, not settings | 3 | `ANSWER`, `REASON`, `COMPILED` |

### What an adopter edits by hand today

| What | Count | Kind |
|---|---|---|
| Lines of the policy file that name the owner | 8 | measured: `mm-weber` on non-comment lines |
| Lines outside it that name the owner | 131 lines in 39 files | measured, same method; tests, documents and the Renovate manager tests under `test/` left out |
| ... by place | triage data 50 (16 files), definitions 32 (7), Kyverno policies with their fixture 23 (3), Go module paths 7 (5), charts 6 (4), `renovate.json5` 6, `CODEOWNERS` 5, the ruleset export 1, `NOTICE` 1 | measured |
| ... of which not the adopter's own name | 4: the upstream source of `hardened-app` | measured |
| Scripts that name the owner on a code line | 0 | measured |
| The registry host written into workflows | `ghcr.io` at three login places: `build.yml:240`, `rescan.yml:154`, `e2e.yml:198` | measured |
| Adopter steps the register already lists | M21 (the registry literals in `renovate.json5`), M22 (the Kyverno fixture), M15 and M23 (GitHub's screens) | read |

**Reading (inferred).** The scripts are already free of the owner's name:
they read the policy file. The name sits in data and in files that other
tools read. The largest group, the triage data, names the registry inside
VEX product identifiers; an adopter who starts a catalogue of their own
starts with none of it.

## What should be settable and is not

In order of weight for an adopter.

1. **The substrate.**
   - Evidence: no setting names it (RFC 0002, leak 1). Two secrets for
     `dhi.io` are written into `build.yml:233` and `renovate.yml:77`.
   - Why: it is the choice the product offers.
   - How: RFC 0002's first contract. What belongs to one substrate becomes
     that substrate's own settings: package source, signing key, builder
     images, tag ending, the secrets it needs.
   - Size: large.
2. **The registry, fully.**
   - Evidence: `verification.registry` is declared, yet the login host is
     literal in three workflow places and each definition repeats the
     registry in its `image:` line. Two scripts read the declared value,
     `check-visibility.sh` and `render-verification.sh` (measured); neither
     holds a definition's line to it (read).
   - Why: the registry is the first thing that differs for an adopter.
   - How: the workflows take the login host from the declared value; a lint
     holds each definition, or RFC 0002's identity contract supplies the
     name.
   - Size: small to medium. ADR 0005's way of storing provenance was
     measured on ghcr.io only.
3. **The transparency log.**
   - Evidence: `https://rekor.sigstore.dev` is a default at `reattest.sh:87`
     and a literal at `render-verification.sh:117`. The issuer beside it is
     declared (`verification.issuer`).
   - Why: the SLSA track's risk table already names the adopter this breaks:
     a private repository on a plan whose signing service keeps no public
     log.
   - How: one value under `verification`, read by both scripts.
   - Size: small.
4. **The feed addresses.**
   - Evidence: `feeds` lists copies. `TRIVY_DB_REPOSITORY` is literal at
     `build.yml:53` and `rescan.yml:60`.
   - Why: an adopter who mirrors the scanner database edits two workflows
     and the copy. The file's own comment gives this example.
   - How: a first step sets the variable from the declared value, or the
     lint of Req 7.10 holds the literal equal.
   - Size: small.
5. **Product defaults, apart from this repository's positions.**
   - Evidence: `release.provenance: report`, `release.fail_closed: false`
     and `consumers.gating: false`. The file explains each by this
     repository's history: drills, and digests released before provenance
     existed.
   - Why: an adopter who copies the file inherits the lenient positions
     without their reasons.
   - How: a seed file for adopters with the positions the product stands
     for, and without this repository's history in its comments.
   - Size: small. It is a decision more than work (question 2).
6. **A check of the file as a whole.**
   - Evidence: there is no schema for `catalogue-policy.yaml`. Two other
     files have one, checked with yamale (`validate.yml:31`, `:38`). Each
     reader refuses what it reads, so a misspelled key that no reader asks
     for passes (inferred).
   - Why: this is the file an adopter edits first and most.
   - How: a third yamale schema, checked in the same job.
   - Size: small.
7. **The runner.**
   - Evidence: 14 `runs-on` lines in 7 files, none declared.
   - Why: an adopter with larger runners or runners of their own edits
     seven files. Criterion 1 of RFC 0002 ("hosted") also deserves a line
     that a review sees.
   - How: declared per job under `workflows`, held by
     `lint-workflow-policy.sh` like the permissions.
   - Size: small.
8. **What must exist outside the repository.**
   - Evidence: 4 secrets are named in workflows, one of them GitHub's own
     token; register rows M15 and M23 list GitHub's screens. `check-governance.sh` checks two of those
     settings daily (Req 9.3, 9.9). Nothing tells an adopter before the
     first run what is missing (inferred).
   - How: a declared list of the secrets and settings each lane and each
     substrate needs, and one preflight script for what can be checked.
   - Size: medium.

## What should stay fixed, and why

- **The order of a release.** No tag moves before the scan, the signature,
  the attestations and the provenance check (Req 2.7, 2.9;
  `lint-release-steps.sh` holds the conditions of the steps). It is what the
  product promises. A switch would make the promise optional.
- **Signing and the SBOM attestation.** They have no `off`, and should have
  none. The provenance mode has one only because GitHub does not offer
  attestations to every repository (the file's comment).
- **The non-root user id 65532.** It is written in the definitions, the
  charts, one Kyverno policy, `lint-accounts.sh:48` and
  `test/checks/securitycontext.go`. A setting would let charts, policy and
  images drift apart for no adopter's gain. Whether Wolfi's packages use the
  same id was not checked here.
- **The branch `main` and the workflow file names.** They are part of the
  signer identities, 13 conditions in `build.yml` test `refs/heads/main`,
  and GitHub reads them as text.
- **The forge.** The provenance service, the signer identities and the
  ruleset are GitHub's. The design names another forge as a seam nobody has
  built (`.specs/dhc-catalogue-mvp/design.md:1183`).
- **The tool pins.** They stay where they stand. Renovate's managers point
  at those lines, and register M1 describes the bump.
- **The 21 test seams.** They exist for tests. Listing them as settings
  would invite their use in a release.

## One central configuration file: how hard

**In short.** It exists already. Req 7.7 made `catalogue-policy.yaml` "the
one committed home of every declared value", and three mechanisms carry its
values to where they are needed. The work is to finish it. Its size depends
on the kind of value, not on how many values there are.

| Kind of value | Today | What "central" can mean | Size (inferred) |
|---|---|---|---|
| A script can read it at run time | the log address, the feed addresses and the registry host are fixed in code | move it into the policy file and read it through the existing readers | small: 3 values, about 6 files with their suites |
| GitHub reads it as literal text | schedules, permissions and inputs are declared and held equal; `runs-on` is not | declare it and extend `lint-workflow-policy.sh` (129 lines) | small per value |
| Another tool reads it from its own file | `renovate.json5` (M21), chart values, the Kyverno fixture (M22), `CODEOWNERS`, the ruleset export, each definition's `image:` line | render it from the policy file with a drift check (the way of Req 7.9), hold it by lint, or leave it in the register | medium: one decision per file |
| It cannot live in a file | secrets, repository settings, Pages | a declared list and a preflight check | medium |
| The substrate | declared nowhere | a new section and two adapters | large: RFC 0002 |

**What "one file" should not mean.**

- **Every tool reading the same file.** GitHub Actions, Renovate, Helm and
  Kyverno read only their own files. The central file is the source; their
  files are copies that a render or a lint holds equal.
- **The pins moving into it.** 14 Renovate managers would have to be pointed
  somewhere else, for no adopter's gain.
- **Workflows generated from a template.** `build.yml` has 1,430 lines.
  Behind a generator, the 7 lints that read workflow text (RFC 0001) would
  read generated text, and a reviewer would read two files for one change.

**The file answers five questions today (inferred grouping).**

| Question | Sections | Who edits it |
|---|---|---|
| Who am I, and where do I publish? | `verification.registry`, the identities under `verification`, `governance` | every adopter, once |
| What do I build on? | none yet (RFC 0002) | every adopter, once |
| What do I build? | `active_set`, `removed`, `proofs`, `compat_ceiling` | with every image |
| How strict am I? | `release`, `triage`, `consumers`, `verification.required` | rarely, by decision |
| What must GitHub be told? | `workflows`, `feeds` | when a workflow changes |

## Options

### A: keep as is

**What it is.** The policy file as it stands, and register rows for what it
does not reach.

- **Cost**: none now.
- **Risk**: an adopter finds the 131 lines by searching. Example: M21 lists
  the registry literals in `renovate.json5`; no row lists the three login
  places in the workflows.
- **When it is right**: if nobody but the owner runs this before the
  successor.

### B: finish the declared home, in small steps

**What it is.** Each value outside the file gets the cheapest of the three
existing mechanisms. No new mechanism, no generator.

- **Cost**: eight small tracks (see the proposal), each with tests first.
- **Risk**: the file grows. It has 404 lines today, most of them reasons.
- **Example**: the log address becomes `verification.rekor`;
  `reattest.sh` and `render-verification.sh` read it; the drift check of Req
  7.9 holds the rendered policy.

### C: one file, everything else generated

**What it is.** Workflows, the Renovate configuration, chart values and
policies are rendered from one file by a generator.

- **Cost**: a generator and its tests; every lint that reads workflow text
  changes its target.
- **Risk**: generated files in review, and a second place where a release
  can go wrong. The working principle "real, industry-standard tools over
  bespoke code" (`CLAUDE.md`) speaks against a generator of our own.
- **Example**: a changed schedule would be one line in the central file and
  a regenerated `build.yml`, where today it is two lines held equal by a
  lint.

## Proposal

**B, in this order.** Each step is one track and can stop after itself.

1. **A schema for the policy file**, checked with yamale beside the two that
   exist.
2. **The log address and the feed addresses read from the file.**
3. **The registry host taken from the declared value**, and each
   definition's registry held to it.
4. **`runs-on` declared and held** by `lint-workflow-policy.sh`.
5. **The adopter's name in one pass.** One helper rewrites the name in the
   files of the table above for a new catalogue, and one lint holds that
   every place agrees. Rows M21 and M22 leave the register. The five
   provenance expectations stay written out: the SLSA track decided on
   2026-11-20 that none of them is derived.
6. **A seed file with the product's defaults** (question 2).
7. **A preflight** for the secrets and the settings GitHub keeps.
8. **The substrate section** (RFC 0002).

## Open questions for the owner

1. **Where**: here or in the successor? Steps 1 to 4 are cheap here and
   carry over unchanged.
2. **Defaults**: which positions does the seed file ship for
   `release.provenance`, `release.fail_closed` and `consumers.gating`?
3. **One file or five**: keep one file, or one small file per question of
   the table above?
4. **The adopter's name**: a rewriting helper with a lint (step 5), or one
   value from which the rest is derived?
5. **Lanes**: which lanes may an adopter leave out? The status page has a
   switch (`release.page`). The chart and deploy-proof lanes were not
   examined here.

## Consequences

**If B is taken.**

- An adopter's first hour is one file, one helper run and one preflight,
  where today it is a search through 39 files.
- The register loses the rows that only exist because a value could not be
  declared (M21, M22).
- Nothing changes for consumers of the images, the registry or the required
  checks.
- Option C stays open, and becomes smaller: what a generator would render
  is by then already declared.

**If A is kept.** The counts above stay true, and each adopter repeats the
search.
