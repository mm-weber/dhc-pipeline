# RFC 0003: What an adopter can set, and one configuration file

Date: 2026-12-06, extended 2026-12-07 (products, kinds and tiers) · Status: **proposed: an RFC for discussion, not decided** · Requirements: none yet (it builds on Req 7.7 to 7.10; a step taken from this RFC gets its own conductor track with EARS criteria) · Measured at commit b04ef80 (#481) · Builds on [RFC 0002](rfc-0002-substrate-choice.md), design Decisions 9, 10, 11 and 14

## Context

**The question.** The owner asked on 2026-12-06 for every value that can be
set across this repository today, for a critical look at which values should
be settable and are not, and for how hard one central configuration file
would be.

**The second question (2026-12-07).** The owner asked how the catalogue
divides into kinds of product (the grafana tarball against the rest), and
whether one running fork can hold several sets of rules or whether each set
needs a fork of its own. The section "Three levels: catalogue, kind and
product" answers both.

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
- **Product**: one definition under `image/` with what belongs to it: its
  chart, its tracking rules, its triage files.
- **Kind**: how a product's payload is received and checked to be genuine.
  The manual calls it the archetype.
- **Tier**: a named set of the rules that say how strict the catalogue is.
  The word "ruleset" is taken: `governance.ruleset` names GitHub's branch
  rules.

**How each statement is marked.**

- **measured**: counted at b04ef80 with a small script; the method is named;
- **read**: read in a named file;
- **inferred**: a reading of the counts or of a file, not a count.

**What was not measured.** Whether a test or a drill exercises each setting
(the ledger in `docs/live-evidence.md` holds that). What adopters ask for:
there are none yet. The rules inside `renovate.json5` were counted, not read
one by one. For the second question: Renovate's list of sources was read on
its main branch on GitHub on 2026-12-07, not in the version pinned here
(41.173.1, `test/renovate/package.json`); no git server other than GitHub
was tried; nothing was built or run.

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
7. **A preflight** for the secrets and the settings GitHub keeps. Built
   on 2026-12-28 and 2026-12-29 (conductor track preflight_20261226; Req
   7.21 to 7.23, with 7.7 and 7.10 amended): the secrets and the
   environments are declared in the policy file's `workflows` map and held
   to the workflows by the lint, and one command, `scripts/preflight.sh`,
   reads what GitHub holds and changes nothing. The settings get no list of
   their own: the owner left that track's open question 5 as drafted. The
   manual's "Operator setup" is the list a person follows.
8. **The substrate section** (RFC 0002).

**Beside the eight steps.** The section "Three levels" below lists five more
in an order of its own. Its first step, the product record, extends the
schema of step 1 here. Its third, tiers, regroups the positions that step 6
seeds.

## Three levels: catalogue, kind and product

Added on 2026-12-07 for the second question, at the same commit. What the
owner said that day is marked as the owner's; everything else is proposed.

**In short.** The policy file knows one level: rules for the whole
catalogue. Two more exist only as habits spread over code: the kind of a
product, and the product's own facts. A product that arrives from a new
source finds its update tracking silent, the daily origin check red with no
setting that turns it green, and no proof that it works. Declaring the two
levels closes that. Splitting the first level into the repository's facts
and one or more tiers lets one catalogue hold products with different
promises.

### Today: one declared level

| Level | Declared today | Evidence | Kind |
|---|---|---|---|
| Catalogue | 94 of the 97 settings hold for every product | three name a product: `active_set`, `removed`, `verification.control` | measured: definition names searched in the leaf values |
| Kind | nowhere | `lint-pins.sh:553-565` infers it from the shape of the source address | read |
| Product | in the files other tools read | the table of grafana's facts below | read |

**Two kinds exist.** The manual calls a kind the archetype: "how a
definition acquires its payload" (`docs/user-manual.md:3555`). A kind is
five parts that belong together.

| Part | Built from signed source (6 products) | The vendor's finished program (grafana) | Kind |
|---|---|---|---|
| Source address | `git+https://github.com/<owner>/<repo>#<tag>` | `https://dl.grafana.com/grafana/release/<version>/...`, one checksum per processor type | read |
| Rule that lets Renovate see a new version | `renovate.json5:84`, source `github-tags` (`:86`) | `renovate.json5:124`, matches `dl.grafana.com` only | read |
| Script that re-pins after an update | `refresh-definition.sh`, 127 lines | `refresh-grafana.sh`, 274 lines | measured: line counts |
| Daily check that the software is genuine | GitHub's statement on the tag or commit (`definition-lib.sh:477`) | two of the vendor's origins agree on the checksum (`definition-lib.sh:509`) | read |
| May an update merge without a person | a patch or digest update may (`renovate.json5:482-484`) | never (`renovate.json5:526`) | read |

How a product is proved genuine has three declared classes
(`definition-lib.sh:373`) and is written as a comment in each definition,
for example `image/grafana/image.yaml:60`. "Nothing verified" is refused:
"the one thing the catalogue does not ship" (`lint-pins.sh:551`).

**Where grafana's own facts live (read).**

| Fact | Where |
|---|---|
| Its kind | written nowhere; inferred by the lint |
| How it is proved genuine | a comment, `image/grafana/image.yaml:60` |
| The vendor's second address | inside a script, `definition-lib.sh:509` |
| Its update track: patches flow, a minor waits for the owner | two Renovate rules, `renovate.json5:418` and `:436` |
| That no update merges without a person | `renovate.json5:526` |
| That it is active | `active_set` in the policy file |

**A product from a new source (read, then inferred; nothing was run).**

| New product | Update tracking | Daily origin check | Proof that it works |
|---|---|---|---|
| A second vendor's finished program | silent: the rule matches `dl.grafana.com` only | red every day: "no version statement origin is known for" that host (`check-authenticity.sh:129`) | as today, if a chart deploys it |
| Source code on a git server other than GitHub | silent: the rule matches `github.com` only | "not measured" every day: the script cuts `https://github.com/` from the address and asks GitHub's service (`check-authenticity.sh:104`) | as today, if a chart deploys it |
| A product no chart deploys | as its kind | as its kind | none: `proofs` knows `chart` and `none`, and refuses `smoke` by name (`definition-lib.sh:241`) |

**Silent tracking has happened once.** ADR 0002 records it for grafana:
"the pin sat at 13.0.4 while 13.1.1 shipped, invisibly"
(`docs/decisions/0002-grafana-upstream-tracking.md:24`). Covering a new
source shape is a step for a person (`docs/CONVENTIONS.md:478`). The manager
tests list the six tracked definitions by hand
(`test/renovate/managers.test.mjs:1185`), and no check was found that holds
every active definition to some manager (read: the lints that name Renovate
and that test file).

**A new kind today (inferred count).** It touches nine code and
configuration files (`renovate.json5`, `renovate.yml` for the list of
allowed commands, a refresh script and its suite, `validate.yml`,
`definition-lib.sh`, `lint-pins.sh`, `check-authenticity.sh`,
`managers.test.mjs`) and three documents (the conventions, the manual,
`SECURITY.md`).

### What changes: three levels

| Level | Holds | Who sets it, how often | Example |
|---|---|---|---|
| 1. Catalogue | the repository's facts, and one or more tiers (below) | the adopter, once | an accepted critical risk expires after at most 30 days (`triage.ceilings.CRITICAL`) |
| 2. Kind | how software is received and checked to be genuine: the five parts above | an engineer, once per way of receiving software | "built from the supplier's signed source" (cert-manager), "the supplier's finished program" (grafana) |
| 3. Product | one product's own facts | whoever adds an image, every time | grafana: the vendor's finished program, patches flow, a minor waits for the owner, every update is reviewed |

**A record per product.** One entry in the policy file states what is a
comment or a scattered rule today. A sketch, not a schema:

```yaml
products:
  grafana:
    kind: vendor-tarball
    origin_proof: cross-origin-checksum
    origins:
      download: https://dl.grafana.com/grafana/release
      statement: https://grafana.com/api/grafana/versions
    track: maintenance-line        # a minor waits for approval
    tier: standard
  hardened-app:
    kind: git-tag
    origin_proof: signed-commit
    substrate: wolfi               # RFC 0002's value for one definition
    tier: strict
```

- **Refused by name.** A record that names a kind, a tier or a proof the
  code does not know fails on the pull request, and so does a source address
  that does not fit its kind. `proofs` follows this rule already: "a kind
  not yet built is a refusal, never a silent pass" (design Decision 14,
  `.specs/dhc-catalogue-mvp/design.md:1069-1070`).
- **What it buys.** Adding a product of a known kind is one record and its
  definition. A reviewer sees on one screen where the product comes from,
  how it is checked, who approves its updates and which tier it is held to.
- **What it leaves.** `active_set` and `proofs` hold one fact per product
  already; whether they move into the record is for the track to decide. A
  chart's test registration stays four edits in Go test code
  (`docs/user-manual.md:2616`).
- **RFC 0002.** Its sketch keeps the substrate of single definitions in a
  map of its own. With a record, that line moves here.

**A folder per kind.** The pattern RFC 0002 proposes for the substrate. A
folder holds the kind's five parts: the Renovate manager and its merge rule,
the refresh script with its suite, the origin check. The Renovate parts are
rendered into `renovate.json5` between markers with a drift check, the way
`render-tracking.sh` renders one block of that file today
(`renovate.json5:70-72`).

- **What it buys.** A new kind is one folder with its tests, where today it
  is nine files and three documents.
- **What it does not solve.** "The vendor's addresses as data" covers a
  vendor that publishes the way Grafana does. Lines 79 to 143 of
  `refresh-grafana.sh` work out Grafana's build number from three Grafana
  sources, and that stays vendor code. ADR 0002 says the same: a third
  repackaged image would reuse the script "only if it also published a
  `.sha256` sidecar" (`:113`). A vendor that publishes differently is a new
  kind.

### Two kinds an adopter will ask for first

**Source code on a git server other than GitHub.**

- **Today, what works on any server**: the pin lint accepts any host
  (`lint-pins.sh:166`), and where a tag points is read with plain git
  (`refresh-definition.sh:64`, `check-authenticity.sh:85`).
- **Today, what is GitHub only**: the Renovate rule and its source
  (`renovate.json5:84`, `:86`), and the question "is this signed by its
  author", which is put to GitHub's service (`definition-lib.sh:477`).
- **What changes for tracking**: Renovate follows tags on any git server
  (`git-tags`) and has sources of its own for GitLab, Gitea, Forgejo and
  Bitbucket (read on Renovate's main branch, 2026-12-07).
- **What changes for the signature, two ways**:
  1. Ask that server's own service. This needs one piece of code per
     server product.
  2. Let git check the signature against the author's public key, written
     in the product record. This works on every server. It is also
     stricter: GitHub's answer means "signed by a key this account
     registered", a pinned key means "signed by this key". The cost is one
     key per product, and a key change upstream becomes a reviewed change
     here.
- **Recommended**: the second (question 7).
- **What stays**: an upstream that signs nothing cannot join, by the rule
  quoted above. An adopter will meet such upstreams (inferred).

**A product no chart deploys.**

- **Today**: the only proof that an image works is its chart installed on a
  test cluster and one check run against it. Four checks exist
  (`test/e2e/probes_test.go:37-41`). A product without a chart declares
  `none` with a reason, which every validation run prints. `smoke` is named
  in Decision 14 and refused by the code; its task 17.5 is "deferred,
  unscheduled: needs its own criterion first"
  (`.specs/dhc-catalogue-mvp/tasks.md:516`).
- **Who needs it**: drill-app, the first `none`, until it retired. The Go
  builder image this repository takes from Docker: nobody installs a
  compiler with a chart, and an adopter on Wolfi who builds a builder image
  of their own has exactly this product. A base image that teams build on.
- **It concerns chart products too**: onboarding is two pull requests, and
  the first ships the image with no proof of function
  (`docs/user-manual.md:2610`). The research behind Decision 14 read seven
  catalogues: "functional tests bind to the image candidate and run before
  it is tagged", and this catalogue "lacks the first"
  (`.specs/dhc-catalogue-mvp/design.md:1040-1048`).
- **What changes**: the pull request build starts the new image, runs one
  command and compares the result, before anything is tagged. A sketch for
  a builder image:

  ```yaml
  proof:
    kind: smoke
    run: ["go", "version"]
    expect_exit: 0
  ```

- **A choice that touches the substrate**: Decision 14's first candidate is
  the `tests:` block of Docker's build tool, which exists on that substrate
  only; whether the tool runs it is still to be verified
  (`.specs/dhc-catalogue-mvp/design.md:1096-1099`). Its fallback, a
  `docker run` against the pull request's image, works whatever built the
  image. **Recommended**: the fallback as the rule (question 8).
- **What stays**: a pull request builds one processor type
  (`build.yml:467`), so the proof covers amd64 before the merge.

**Not examined.** Two more kinds an adopter may ask for: a package of the
substrate itself (Wolfi's package repository holds `valkey-9.2.yaml`, and
neither cert-manager nor a Grafana server; file list of `wolfi-dev/os` read
on 2026-12-07), and a signed source archive.

### Tiers: several sets of rules in one catalogue

**The question.** One running fork that holds one or more named sets of
rules, at least one; or one fork per set.

**The owner's position (2026-12-07).** One fork, if no hard limit speaks
against it. None was found in the tooling. Two cases still call for a second
fork (below).

**What a tier holds (inferred grouping).** 12 of the 97 settings say how
strict the catalogue is: `triage.aperture`, the two `triage.ceilings`,
`triage.kev_ceiling`, `triage.expiry_warning`, the two `triage.support`
sentences, `release.fail_closed`, `release.provenance`,
`release.publish_policy`, `consumers.gating` and `compat_ceiling`. With
`verification.required` (what a digest must carry) they are 15. This is the
row "How strict am I?" of the table above. The rest are the repository's
facts: the identities, the registry, 37 workflow settings, 15 label
settings, the feeds. Only a tier can exist more than once.

**What the catalogue promises today (read).** No service levels. Time to
decision and time to fix are "measured and published as numbers in the
status issue, not promised as service levels" (`SECURITY.md:28-29`). "Not
promised: remediation windows", and a fork "reaches those by changing
numbers and the committed ruleset, not the machinery" (`SECURITY.md:40-42`).
A tier can promise more. The numbers are the adopter's.

**Why one set is not enough (measured).** The weakest product sets the
rules for all seven. Grafana has the only accepted-risk file: 16 entries,
9 running 60 days and 7 running 32 days. Of the 12 VEX files, 9 name
grafana and 3 cert-manager; none names valkey or hardened-app. Example: a
ceiling of 7 days for an accepted critical risk could hold for hardened-app
and not for grafana, so today no product can have it.

**What reads the rules per product already (read).**

- The build runs one job per product (`build.yml:208-209`) and reads the
  release switches inside it (`build.yml:259-264`).
- The scan and the exception check are called with the product's name
  (`scan-image.sh:67`, `build.yml:1022`).

**What reads them once for the whole catalogue (read).**

- The two readers take no product: `triage-policy.sh <root> <query> [arg]`
  and `release-policy.sh <root> <query>`.
- The daily rescan hands one aperture and one set of ceilings to the status
  tool (`rescan.yml:1146-1175`; the flags at
  `triage/rescan/cmd/rescan-status/main.go:78-80`), which publishes one
  policy block (`triage/rescan/status.go:935`). The same holds for the
  lifecycle tool (`rescan.yml:355`, `:928`), the exception check over the
  catalogue (`rescan.yml:527`) and the issue labels (`rescan.yml:961`).
- The published text states one set of numbers: `SECURITY.md:44-52`, and
  the README's verification recipe, rendered with one aperture.

**What stays one per repository (read, then inferred).**

| What | Why | Consequence | Example |
|---|---|---|---|
| Signing identity | one workflow file on one branch signs every image (`catalogue-policy.yaml:165`) | a signature cannot tell tiers apart, so the tier is published another way (question 6) | nothing the release attests names a set of rules (the `cosign attest` steps of `build.yml`) |
| People and permissions | the branch rules (`governance.ruleset`) and the release job's `packages: write` (`build.yml:183`) cover the whole repository | whoever can merge to `main` can change any tier and release any product | a security team and a platform team that must not change each other's rules need two forks |
| Visibility | `release.public` is one switch (`catalogue-policy.yaml:12`), and triage decisions are files in the repository | a private tier cannot sit beside a public one | VEX statements and accepted risks of a private product would be public with the rest |
| Required checks | the accepted-risk lint runs over the whole repository (`validate.yml:104`), and a lapsed entry is an error (`lint-accepted-risk.sh:224`) | a lapse in one tier stops merges for all | grafana's 16 entries all expire on 2026-12-12 |
| Daily clock | one rescan a day (`rescan.yml:37`), durations in whole days (`triage-policy.sh:31`) | no tier is faster than the repository | a ceiling of hours needs a change of the clock first |
| Registry names | one namespace (`verification.registry`), one name per product | the same software in two tiers is two definitions | `valkey` and `valkey-compat` publish as two variants of one repository today |

**When a second fork is right (inferred).** When different people must own
different tiers so that neither can change the other's, or when one tier
must stay private. Assumed here, and said to the owner on 2026-12-07: the
same people run every tier, and every tier is public.

**Three rules (the owner's yes, 2026-12-07).**

1. **One product, one tier.** RFC 0002's question 2 asks the same of the
   substrate.
2. **A declared default**, and a tier name the file does not hold is
   refused by name.
3. **A tier change is a reviewed change.** Example: moved to a tier whose
   longest ceiling is 30 days, grafana's nine entries that run 60 days
   breach on the day of the move, because the lint bounds every entry by
   the longest ceiling from its decision date.

A sketch; the numbers of `strict` are an example, not a proposal:

```yaml
default_tier: standard
tiers:
  standard:                      # the numbers of today
    aperture: [CRITICAL, HIGH]
    ceilings: {CRITICAL: 30d, HIGH: 90d}
    kev_ceiling: 14d
    fail_closed: false
  strict:
    aperture: [CRITICAL, HIGH]
    ceilings: {CRITICAL: 7d, HIGH: 30d}
    kev_ceiling: 7d
    fail_closed: true
```

**What it takes (inferred).**

- The two readers take a product's name and answer with its tier's value.
- The rescan tools take the rules per definition; the status data and the
  catalogue page name each product's tier.
- `SECURITY.md` states the numbers per tier.
- Fixtures: 36 test files name the policy file (measured).
- Size: medium. It needs the product record first.

### Order and size

Inferred. Each step is one track with its own EARS criteria and can stop
after itself.

| Step | Size | What it buys |
|---|---|---|
| 1. The product record; an unknown kind, tier or proof refused by name | small | a product whose source no kind covers is refused on the pull request, where today its tracking stops in silence |
| 2. The `smoke` proof | small to medium | base images and tools can be proved, and every product is proved in its first pull request |
| 3. Tiers | medium | products with different promises in one catalogue |
| 4. The two kinds moved into folders | medium | a new kind is one folder |
| 5. Git outside GitHub, with a pinned signer key | medium | GitLab, Codeberg and private servers |

## Open questions for the owner

1. **Where**: answered by the owner on 2026-12-07: the small steps land
   here. They are steps 1 to 4 of the proposal, the product record and the
   `smoke` proof. The first, the schema, is specified in pull request #492
   (conductor track policy-schema_20261207, Req 7.12). Still open: whether
   the substrate, the kind folders and tiers wait for the successor
   (recommended).
2. **Defaults**: which positions does the seed file ship for
   `release.provenance`, `release.fail_closed` and `consumers.gating`?
   Drafted on 2026-12-26 from decisions already taken: `required` (design
   Decision 15, the owner's call of 2026-10-28 for the successor), `false`
   (design Decision 6, option A) and `false` (design Decision 10). One value
   differs from this repository's, so no second file is drafted: each
   switch's comment in `catalogue-policy.yaml` is to state the position a new
   catalogue starts with, and the manual's section for a copy the one edit
   (conductor track seed-positions_20261226, its open questions 1 to 4); the
   owner answers by the review of that track's first pull request.
3. **One file or five**: keep one file, or one small file per question of
   the table above?
4. **The adopter's name**: a rewriting helper with a lint (step 5), or one
   value from which the rest is derived? Drafted on 2026-12-25 to the helper
   with a lint (conductor track catalogue-name_20261225, Req 7.18 to 7.20,
   that track's open question 1); the owner answers by the review of that
   track's first pull request.
5. **Lanes**: which lanes may an adopter leave out? The status page has a
   switch (`release.page`). The chart and deploy-proof lanes were not
   examined here.
6. **How a consumer learns a product's tier**: on the catalogue page and in
   the status data only (small), or also as a signed statement on each
   digest, so that a consumer's admission policy can admit by tier?
   Recommended: the page first, the statement when a consumer asks for it.
7. **The signature of a git source outside GitHub**: the author's key
   pinned in the product record (recommended), or one adapter per server
   product?
8. **The form of `smoke`**: a `docker run` on both substrates
   (recommended), or the `tests:` block of Docker's build tool where it
   exists?
9. **Where tiers live**: a map in the policy file (recommended: a tier is a
   dozen values and no code), or one file per tier? Question 3 decides the
   frame.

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

**If the three levels are taken.**

- Adding a product of a known kind is one record and its definition, and a
  product from a source no kind covers is refused on the pull request.
- One catalogue can hold products with different promises. `SECURITY.md`
  then states its numbers per tier, and a consumer has to be able to see
  which tier a product is held to.
- An adopter with one tier and the two kinds of today sees one change: the
  record.
- A second fork stays the answer where tiers have different owners or one
  of them is private.
