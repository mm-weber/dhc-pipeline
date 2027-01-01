# The lanes: what runs, and why

The catalogue is a set of lanes: each is one path work takes through the repository, from a trigger to a published result. This page draws each lane once. A box is a step; its label names the requirement it fulfils (`Req n.m`, in [requirements.md](../.specs/dhc-catalogue-mvp/requirements.md)) and, where it rests on one, the design decision or ADR (`Decision n` in [design.md](../.specs/dhc-catalogue-mvp/design.md#key-design-decisions), ADRs in [docs/decisions/](decisions/)). A slanted box is a value declared in `catalogue-policy.yaml`, a diamond a branch on such a value, a rounded box an outcome. The table under each graph says where each step runs and where it is explained. GitHub draws the graphs; their text is in this file and changes in the pull request that changes the lane (Req 9.21; manual-controls register row M29).

## The lane map

How the lanes connect. Each lane is drawn below.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart LR
    U["Upstream tracking<br/>Renovate, at most every 6 h (Req 3.1),<br/>configured every 4 h"] --> G["Pull-request gate<br/>validate, build, scan, chart, e2e<br/>Req 1, 4, 5, 6.1, 7"]
    G -->|merge to main| R["Release<br/>build, scan, sign, attest<br/>Req 2"]
    S["Daily rebuild<br/>04:47 UTC, published unless proven equal<br/>Req 2.14 to 2.17"] --> R
    DSP["Dispatch by the owner<br/>one image or all"] --> R
    R --> P["SLSA provenance<br/>Req 2.27 to 2.30<br/>Decision 15"]
    P --> T(["Tags move<br/>Req 2.7"])
    T --> D["Daily rescan and triage<br/>06:17 UTC<br/>Req 6"]
    D --> ST(["Status data, issue and catalogue page<br/>Req 6.46, 6.61"])
    D --> GOV(["Posture: rulesets, reporting,<br/>revocations · Req 9"])
    T --> C(["Consumer: verify recipe,<br/>Kyverno policy · Req 2.23, 2.25"])
    classDef drawn fill:#d7ecff,stroke:#1f6feb,stroke-width:2px
    class U,G,R,S,DSP,P,D,GOV,C drawn
```

## Upstream tracking

This lane turns a new upstream release into a pull request, so nobody has to watch upstream by hand. Renovate (a bot that reads version pins and proposes updates) runs self-hosted in GitHub Actions every 4 hours, or when the owner dispatches it. It reads every pin in the repository, holds back what is too young or too big to offer, makes each bumped definition consistent again with a refresh script, and opens a pull request. That pull request then enters the [pull-request gate](user-manual.md#part-ii-the-pipeline) like any other change. Why Renovate and not a custom tracker: Decision 2. How much to trust an upstream release: Decision 8 and, for grafana, [ADR 0002](decisions/0002-grafana-upstream-tracking.md). Renovate cannot read `catalogue-policy.yaml`, so the two policy values it depends on reach it through a lint and a rendered block in `renovate.json5`.

### What is offered

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    SCHED[/"workflows: renovate.yml, schedule<br/>every 4 h · Req 3.1, 7.10"/]
    SET[/"active_set<br/>the definitions tracked · Req 1.13, 1.14"/]
    RT["Render the tracking scope into renovate.json5<br/>one ignored path per inactive definition<br/>and per chart deploying none · Req 1.14 · Decision 11"]
    IN(["The cron, or the owner's dispatch<br/>with dry run and log level"])
    RUN["Renovate runs, self-hosted<br/>one manager per pin surface · Req 3.1 · Decision 2"]
    DS{"Datasource?"}
    AGE{"At least three days old,<br/>and Renovate can date it?<br/>Req 3.7 · Decision 8"}
    WAIT(["Pending on the Dependency Dashboard,<br/>offered once it has aged"])
    MAJ{"A major,<br/>or a grafana minor?"}
    DASH(["Waits for the owner's approval<br/>on the Dependency Dashboard · Req 3.4"])
    GRP["Grouped: cert-manager x3, valkey and<br/>compat, the cert-manager chart pins · Req 3.3;<br/>the dhi.io build layer. Grafana: one<br/>branch per minor stream"]
    BR(["A bump branch: one version moved,<br/>refreshed in the next graph"])
    ALERT(["GitHub reports a vulnerability alert<br/>on the repository's own tooling"])
    DIS{"Dismissed with a reason?"}
    SEC(["A SECURITY fix pull request<br/>to the lowest fixed version · Req 3.14"])
    NOPR(["No pull request · Req 3.15"])
    ECO{"Ecosystem actions?"}
    AISS(["No pull request: the daily rescan files<br/>or updates one issue per open alert · Req 3.14"])
    TOK(["The run fails by name: the token<br/>cannot read the alerts · Req 3.14"])
    LINT(["validate fails by name"])
    SCHED --> IN
    SET --> RT --> RUN
    IN --> RUN --> DS
    DS -->|third-party version| AGE
    DS -->|docker: own digests, build layer,<br/>e2e probe image; versioned runners| MAJ
    AGE -->|no| WAIT
    AGE -->|yes| MAJ
    MAJ -->|yes| DASH
    MAJ -->|no| GRP --> BR
    ALERT --> ECO
    ECO -->|yes| AISS
    ECO -->|no| DIS
    DIS -->|no| SEC
    DIS -->|yes| NOPR
    SCHED -.->|cron differs from the declaration| LINT
    RT -.->|rendered block differs| LINT
    ALERT -.->|the alerts cannot be read| TOK
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The schedule | [`renovate.yml`](../.github/workflows/renovate.yml), `cron: "0 */4 * * *"`; held equal to the declaration by [`validate.yml`](../.github/workflows/validate.yml), step "workflow settings vs policy file (Req 7.10)", [`lint-workflow-policy.sh`](../scripts/lint-workflow-policy.sh) | [crons and cadence](user-manual.md#crons-and-cadence) | Req 3.1 (at most 6 h; 4 h leaves margin for GitHub's scheduler delay), 7.10 |
| The tracking scope | [`render-tracking.sh`](../scripts/render-tracking.sh), run by whoever edits the active set; `validate.yml`, step "tracking scope rendering drift check (Req 1.14)" | [deactivate a definition](user-manual.md#deactivate-a-definition), [Renovate managers](user-manual.md#renovate-managers) | Req 1.13, 1.14; Decision 11 |
| Renovate runs | `renovate.yml`, its step without a `name:`, after the token step and the bypass check (Req 3.16, 3.17): `renovatebot/github-action` v43.0.20, pinned by commit; the managers in [`renovate.json5`](../renovate.json5) | [Renovate managers](user-manual.md#renovate-managers) | Req 3.1; Decision 2 |
| The age | `renovate.json5`, the rule with `minimumReleaseAge: "3 days"` and `timestamp-required` over github-tags, github-releases, npm, pypi, helm, go and golang-version | [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.7 (amended 2026-12-03); Decision 8 (a). golang-version waits too (review F13): `go 1.26.0` in `test/go.mod` offered as 1.26.1 waits three days. Exempt, each for its reason: docker carries the catalogue's own digests and the hand-reviewed build layer; the third-party e2e probe image (`PROBE_IMAGE` in `e2e.yml`, docker too) and versioned runners (`runs-on: ubuntu-24.04`, github-runners) publish no release timestamp, so they would never be offered, each reviewed at merge; a vulnerability alert's fix is not aged (Req 3.14). `managers.test.mjs` pins which datasources wait |
| The dashboard | `renovate.json5`, the rules with `dependencyDashboardApproval: true`: every major, and every grafana minor | [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.4; Decision 2: grafana rides the stable maintenance line, a minor is the owner's call (register row M24) |
| The grouping | `renovate.json5`, the four rules with a `groupName`: "cert-manager monorepo", "valkey runtime and compat", "cert-manager chart pins" and "dhi.io build layer"; grafana's rule with `separateMinorPatch` and `separateMultipleMinor` gives each grafana minor stream its own branch | [Renovate managers](user-manual.md#renovate-managers) | Req 3.3 for the first three, each one upstream moving several pins; the build-layer group only tidies the dashboard and rests on no criterion |
| The vulnerability alert | `renovate.json5`, `vulnerabilityAlerts: { enabled: true }` | [Renovate managers](user-manual.md#renovate-managers) | Req 3.14, 3.15: a dismissal in GitHub is the not-affected record for the repository's own dependencies |
| An alert on an Action | `rescan.yml`, step "open Dependabot alerts in the actions ecosystem (F14; Req 3.14)", [`actions-alerts.sh`](../scripts/actions-alerts.sh) with the workflow token (`vulnerability-alerts: read`) | [Renovate managers](user-manual.md#renovate-managers), register M25 in [CONVENTIONS.md](CONVENTIONS.md#manual-controls-req-914) | Req 3.14 (amended 2026-12-03): Renovate maps no alert of the actions ecosystem to a manager, so each open one is an issue, for example `actions alert: actions/checkout GHSA-xxxx-xxxx-xxxx`, and a person bumps the pin, then closes the issue by hand once the alert is fixed or dismissed |
| The alert read | `renovate.yml`, step "the token Renovate runs with can read the Dependabot alerts (F14; Req 3.14)", [`check-alert-read.sh`](../scripts/check-alert-read.sh) | [operator setup](user-manual.md#operator-setup) | Req 3.14: a token without "Dependabot alerts: read" turns the run red; before review F14 Renovate wrote a warning to the dashboard and the run stayed green |

### A bump made consistent

Renovate moves one value, the version. Every field derived from it (commit, checksum, tags, name) is then stale, so a script Renovate runs after the bump (a `postUpgradeTask`) rewrites them. Before it writes anything it checks the authenticity signal the definition declares in its `# authenticity:` comment. A failed check refuses by name and writes nothing, but it does not stop the pull request: the task exits 1, and Renovate still opens the pull request with its own version edit alone, a failed `renovate/artifacts` status and an "Artifact update problem" comment, as it did when the task exited 1 on #441 and #442 (review F12). Validate then fails that pull request: the coherence check of [`lint-pins.sh`](../scripts/lint-pins.sh), step "pin + definition lint against docs/CONVENTIONS.md (Req 1.6, 7.2, 7.4)", finds the source url stating the new version while `vars: VERSION` still holds the old one ([CONVENTIONS.md](CONVENTIONS.md#upstream-tracking-req-3-adr-0002)). For example (a refusal made up for the measurement of 2026-12-18), cert-manager-controller moved to a lightweight tag `v1.21.4` is refused with `authenticity signed-tag declared, but v1.21.4 is a lightweight tag with no tag object to verify (Req 3.8)`, the file keeps the version edit alone, and `lint-pins.sh` fails it with `source url states 1.21.4`, the definition declaring `VERSION 1.21.3`.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    BR(["A bump branch from the graph above"])
    K{"Which pin moved?"}
    DEF["refresh-definition.sh<br/>resolve the new tag to its commit<br/>with git ls-remote · Req 3.2 · Decision 2"]
    C1{"Declared class?"}
    VT["GitHub's verification statement<br/>for the tag object · Req 3.8 · Decision 8"]
    VC["GitHub's verification statement<br/>for the commit · Req 3.8 · Decision 8"]
    W1["Rewrite commit, checksum, versions,<br/>alias tags, name; stamp the evidence<br/>beside the pin · Req 3.2, 3.8"]
    GRA["refresh-grafana.sh<br/>the build id from the versions API,<br/>the apt index and the GitHub release · ADR 0002"]
    SRV["dl.grafana.com serves both tarballs;<br/>read each sha256 sidecar · ADR 0002"]
    XO["Class is cross-origin-checksum, and the<br/>versions API sha256 equals the sidecar,<br/>per architecture · Req 3.8 · Decision 8"]
    W2["Rebuild the url; rewrite versions, tags,<br/>both checksums; stamp the evidence · Req 3.2, 3.8"]
    NOTASK["No task: tool and CI Python pins<br/>keep their old hash on purpose · Req 7.5;<br/>Actions and every pin outside image/ · review F12"]
    SYNC["sync-go-version.sh, after a gomod update<br/>the workflows' go-version follows the go line · Req 3.20"]
    PR(["Pull request opened, into the gate"])
    REF1(["Refused by name, nothing written; Renovate still<br/>opens the pull request with its version edit alone,<br/>a failed renovate/artifacts status and an<br/>Artifact update problem comment; validate's<br/>coherence lint (lint-pins.sh) fails it · Req 3.8"])
    REF2(["Refused by name, nothing written; Renovate still<br/>opens the pull request with its version edit alone,<br/>a failed renovate/artifacts status and an<br/>Artifact update problem comment; validate's<br/>coherence lint (lint-pins.sh) fails it · Req 3.8"])
    BR --> K
    K -->|a from-source definition| DEF --> C1
    C1 -->|signed-tag| VT --> W1
    C1 -->|signed-commit| VC --> W1
    W1 --> PR
    K -->|grafana| GRA --> SRV --> XO --> W2 --> PR
    K -->|a Go module| SYNC --> PR
    K -->|any other pin| NOTASK --> PR
    DEF -.->|the tag does not resolve| REF1
    C1 -.->|none, missing, unknown,<br/>or cross-origin-checksum| REF1
    VT -.->|lightweight tag, not verified, unreadable| REF1
    VC -.->|not verified, unreadable| REF1
    GRA -.->|no id, or the sources disagree| REF2
    SRV -.->|not served, bad checksum| REF2
    XO -.->|another class, or a mismatch| REF2
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Which pin moved | `renovate.json5`, the three `postUpgradeTasks` rules: one keyed on the github-tags datasource and files under `image/` (review F12: the github-actions manager resolves every `uses:` through github-tags too, so before the file match an `actions/checkout` bump ran `refresh-definition.sh .github/workflows`, which exits 1, and opened as #441 with a failed renovate/artifacts status), one on the name `grafana/grafana`, one on the manager `gomod`; all three commands allowlisted in `renovate.yml` (`RENOVATE_ALLOWED_POST_UPGRADE_COMMANDS`) | [Renovate managers](user-manual.md#renovate-managers) | Decision 2: the two definition archetypes, compile-from-source and tarball-repackage |
| From-source refresh | [`refresh-definition.sh`](../scripts/refresh-definition.sh), inside the Renovate run; its tests: `validate.yml`, step "refresh-definition unit tests (postUpgradeTask, Req 3.2)" | [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.2, 3.8; Decision 8 (b) |
| Grafana refresh | [`refresh-grafana.sh`](../scripts/refresh-grafana.sh), inside the Renovate run; its tests: `validate.yml`, step "refresh-grafana unit tests (postUpgradeTask, ADR 0002)" | [handling Renovate PRs](user-manual.md#handling-renovate-prs) (with the corner case of a build id no index carries yet, register M11) | Req 3.2, 3.8; ADR 0002 and its amendments of 2026-08-07, 2026-08-11 and 2026-08-25 |
| Go version sync | [`sync-go-version.sh`](../scripts/sync-go-version.sh), inside the Renovate run after a `gomod` update; its tests: `validate.yml`, step "sync-go-version unit tests (postUpgradeTask, Req 3.20)" | [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.20: a module's `go` line and the workflow versions held equal to it move in one pull request |
| No task | the pin-script, Python and workflow-pin managers in `renovate.json5` | [handling Renovate PRs](user-manual.md#handling-renovate-prs): completing a tool-pin bump (register M1) | Req 7.5: a checksum that updates itself verifies nothing |

### Merged by a machine, or by the owner

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    PR(["A bump pull request, its checks run<br/>in the pull-request gate"])
    A1{"From-source definition,<br/>a patch?"}
    A2{"The catalogue's own image<br/>in a chart, digest only?"}
    AUTO(["Automerged once the required checks are green<br/>Req 3.5, 3.12 · Decision 8 (c)"])
    REV(["Reviewed and merged by the owner: grafana,<br/>chart versions, build layer, Actions,<br/>tool pins, every minor and major<br/>Req 3.5, 3.11 · Decision 2"])
    PR --> A1
    A1 -->|yes| AUTO
    A1 -->|no| A2
    A2 -->|yes| AUTO
    A2 -->|no| REV
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| From-source automerge | `renovate.json5`, the rule `matchDatasources: ["github-tags"]` with `matchUpdateTypes: ["patch"]`; the later rule `matchManagers: ["github-actions"]` takes Actions back out. Off since 2027-01-01, `automerge: false`, until the maintainer has merged two patches that [`renovate-approve.yml`](../.github/workflows/renovate-approve.yml) approved | [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.5; Decision 2: Actions are third-party code holding the workflow's token (review D4) |
| Chart digest automerge | `renovate.json5`, the rule over `ghcr.io/mm-weber/dhc/**` with `matchUpdateTypes: ["digest"]`, ordered before the build-layer rule | [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.12; Decision 8 (c) |
| Reviewed | `renovate.json5`, `automerge: false` on grafana, the helm datasource, the build layer and the Actions manager; no automerge rule reaches the rest | [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.11; Decision 2: a repackage bump swaps a binary this repository did not build |

## The pull-request gate

This lane decides whether a change may reach `main`. Every pull request starts it, whether a person or Renovate opened it, and so does every push to an open pull request. Four workflows run side by side: `validate` checks conventions and declared values and runs every test suite, `build` builds and scans each definition the change touches, `chart` renders every chart and checks it against the Kyverno policies, and `e2e` installs each touched chart on a throwaway Kubernetes cluster. It produces no image and no tag: its result is five check results, and the branch ruleset admits the merge only when all five are green and its other rules hold: one approving review, every review thread resolved, signed commits, the branch up to date with `main`, and no CodeQL alert at its threshold. The merge then starts the [release](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch) on `main`. Two step names in `build.yml` contain a long dash; the tables below print it as a colon.

### What must be green

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    PR(["A pull request opened or updated,<br/>by a person or by Renovate"])
    V["validate.yml, two jobs<br/>conventions, declared values, every test suite<br/>Req 1, 5.8 to 5.10, 7 · Decision 1"]
    B["build.yml<br/>one build and scan per affected definition<br/>Req 1.14, 6.1 · Decision 5"]
    C["chart.yml<br/>every chart rendered and checked by Kyverno<br/>Req 4.6 · Decision 4"]
    E["e2e.yml<br/>one kind cluster per affected chart<br/>Req 5.2 · Decision 11"]
    REQ{"All eight required checks green?<br/>the three validate jobs, one image gate,<br/>build gate, render + policy gate, e2e gate,<br/>PR body · Req 9.8"}
    OK(["Mergeable once also approved, threads<br/>resolved, commits signed, branch up to date,<br/>CodeQL clean; the merge starts the release"])
    RED(["Blocked; the red check names its cause<br/>Req 7.4"])
    PR --> V & B & C & E
    V & B & C & E --> REQ
    REQ -->|yes| OK
    REQ -.->|no| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The four workflows | [`validate.yml`](../.github/workflows/validate.yml), [`build.yml`](../.github/workflows/build.yml), [`chart.yml`](../.github/workflows/chart.yml), [`e2e.yml`](../.github/workflows/e2e.yml), each `on: pull_request` | [the six workflows](user-manual.md#the-six-workflows) | Req 7.2, 7.4 |
| The required checks | [`.github/rulesets/main_sec.json`](../.github/rulesets/main_sec.json), `required_status_checks`: the job names "yamllint, pin lint, policy tests", "go module (e2e)", "go module (rescan tool)", "one image gate", "build gate", "render + policy gate", "e2e gate", "PR body" | [branch protection](user-manual.md#branch-protection) | Req 9.8: a matrix leg has a name per image, so only the fan-in jobs can be required. The same ruleset also holds `required_approving_review_count: 1`, `required_review_thread_resolution`, `required_signatures`, `strict_required_status_checks_policy` (up to date with `main`) and `code_scanning` (CodeQL); its bypass for the repository admin role is stated in [SECURITY.md, governance](../SECURITY.md#governance-one-maintainer-the-bypass-kept-in-force) |

### validate: the declared values

These steps hold the repository to what `catalogue-policy.yaml` declares. Each fails naming the value, file or entry that differs. One of them holds the file itself: every key is named in its schema, and every value is of its key's type, word list or pattern.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart LR
    SET[/"active_set<br/>Req 1.13"/]
    RMV[/"removed<br/>Req 2.31"/]
    PRF[/"proofs<br/>Req 5.9"/]
    VER[/"verification<br/>Req 7.8"/]
    WFS[/"workflows<br/>Req 7.10"/]
    REL[/"release<br/>Req 7.7"/]
    TRI[/"triage<br/>Req 6.49"/]
    ALL[/"the whole file<br/>Req 7.7"/]
    AS["Active set well formed, no group split;<br/>the pull request touches no inactive definition<br/>and no chart deploying none<br/>Req 1.16, 1.18, 1.19 · Decision 11"]
    RP["No published pair (directory, repository)<br/>of the base (pull request or push)<br/>left without an entry<br/>Req 2.31"]
    TS["Renovate's rendered tracking scope<br/>equals a fresh render<br/>Req 1.14 · Decision 11"]
    PB["Every active definition has a chart probe<br/>or a proof of kind none with a reason<br/>Req 5.8 to 5.10 · Decision 14"]
    VR["The Kyverno policies and README block<br/>equal a fresh render<br/>Req 7.8, 7.9 · Decision 6"]
    WP["Every cron, dispatch input, permissions block,<br/>runner and top-level env value<br/>equals the declaration<br/>Req 7.10 · Decision 6"]
    RW["Release switches well formed<br/>Req 2.13, 2.14, 2.17, 7.7"]
    AR["Accepted-risk files complete, no expiry<br/>past the largest ceiling, no ignore file elsewhere<br/>Req 6.11, 6.12 · Decision 7"]
    SC["Every key named in the schema; every value<br/>of its key's type, word list or pattern<br/>Req 7.12 · Decision 6"]
    DR["Every definition's image: line is the<br/>declared registry namespace and a name<br/>Req 7.15"]
    FAIL(["validate fails, naming the value or entry"])
    ALL --> SC
    VER --> DR
    SET --> AS
    RMV --> RP
    SET --> TS
    SET --> PB
    PRF --> PB
    VER --> VR
    WFS --> WP
    REL --> RW
    TRI --> AR
    SC -.->|refused| FAIL
    DR -.->|refused| FAIL
    AS -.->|refused| FAIL
    RP -.->|refused| FAIL
    TS -.->|differs| FAIL
    PB -.->|differs| FAIL
    VR -.->|differs| FAIL
    WP -.->|differs| FAIL
    RW -.->|refused| FAIL
    AR -.->|refused| FAIL
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Policy file schema | `validate.yml`, step "policy file schema (Req 7.12)"; [`lint-policy-schema.sh`](../scripts/lint-policy-schema.sh) runs `yamale` with [`catalogue-policy.schema.yaml`](../catalogue-policy.schema.yaml) | [validate, the lint battery](user-manual.md#validate--the-lint-battery) | Req 7.12; Decision 6. One annotation per violation names the key by its dotted path, for example `triage.kev_cieling: Unexpected element`. A run that could not judge (a file missing, `yamale` not on PATH or failing without a violation) fails with exit 2 and says so. A rule no reader makes is the schema's own and is named in a comment at its key |
| Definition registry | `validate.yml`, step "every definition inside the declared registry namespace (Req 7.15)"; [`lint-definition-registry.sh`](../scripts/lint-definition-registry.sh), which `build.yml`'s step `meta` also calls for the definition its job builds | [validate, the lint battery](user-manual.md#validate--the-lint-battery) | Req 7.15. Every definition on every pull request: a build job starts only for a definition whose own file changed, so it never meets one a pull request forgot to move. One annotation names the definition, its image and the namespace; exit 2 names what could not be judged |
| Product records | `validate.yml`, step "every active definition held to its product record (Req 7.16)"; [`lint-products.sh`](../scripts/lint-products.sh) | [Add an image definition](user-manual.md#add-an-image-definition) | Req 7.16; task 21.6. Each active definition's record under `products` names its kind and its proof of origin; a record missing or stray, a word the lint does not know, a source its kind's Renovate rule does not read (by its shape, by the way its `url:` line is written, or none at all), and a proof its kind does not admit or its comment does not state each fail by the definition's name; exit 2 names what could not be judged. A deactivated definition's record stays as a comment |
| Active set | `validate.yml`, step "active-set coherence and scope (Req 1.16, 1.18, 1.19)"; [`lint-active-set.sh`](../scripts/lint-active-set.sh) with `--changed`, the files the pull request changes against its base | [deactivate a definition](user-manual.md#deactivate-a-definition) | Req 1.16, 1.18, 1.19; Decision 11 |
| Removed pairs | `validate.yml`, step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)", on a pull request and on a push to `main`; [`base-tree.sh`](../scripts/base-tree.sh) extracts HEAD, to refuse what it could not extract as a later base, then the merge base of HEAD and the base branch, or the commit `main` pointed at before the push, [`lint-removed.sh`](../scripts/lint-removed.sh) compares | [a published pair that leaves the tree](user-manual.md#a-published-pair-that-leaves-the-tree) | Req 2.31; finding F8 of the requirements check: the daily checks take their repositories from the definitions, so a pair that leaves without an entry leaves its repository unwatched. A merge over a red check or a direct push is reported on `main`, after the fact, by that push's run; a push that rewrote `main` (the commit before it is not an ancestor) fails by name, and so does a symlink or a submodule under the compared paths in the head. Without a base to compare with the step fails, it does not pass. The same step runs the VEX claims lint and the compat lint on the same base ([below](#validate-conventions-and-suites)); all three report |
| Tracking scope | `validate.yml`, step "tracking scope rendering drift check (Req 1.14)"; [`render-tracking.sh --check`](../scripts/render-tracking.sh) | [Renovate managers](user-manual.md#renovate-managers) | Req 1.14; Decision 11 |
| Functional proofs | `validate.yml`, step "every active definition declares a functional proof (Req 5.8 to 5.10)"; [`lint-probes.sh`](../scripts/lint-probes.sh), which also prints each kind none entry by name | [e2e, the kind suite](user-manual.md#e2e--the-kind-suite) | Req 5.8 to 5.10; Decision 14 |
| Verification renderings | `validate.yml`, step "verification renderings drift check (Req 7.8, 7.9)"; [`render-verification.sh --check`](../scripts/render-verification.sh) | [policies](user-manual.md#policies) | Req 7.8, 7.9; Decision 6 |
| Workflow values | `validate.yml`, step "workflow settings vs policy file (Req 7.10)"; [`lint-workflow-policy.sh`](../scripts/lint-workflow-policy.sh), which also refuses an undeclared variable that steers a tool (`TRIVY_`, `XDG_`, `HOME`, `BASH_ENV`, an exported function, `allexport`) wherever a workflow sets the environment (an `env:` block, a container, a shell line, a run text, the environment file), holds each workflow's top-level `env:` block, the two scanner database addresses among them, equal to its declaration, and each job's `runs-on` line to the runner declared for it: the top-level `runner`, or the job's own entry where it runs elsewhere (e2e's job, pinned to `ubuntu-24.04`), and holds the rescan's `drill` options but `none` and the substitute addresses under `triage.drills` to the same names, both ways, and refuses an address for `none` | [crons and cadence](user-manual.md#crons-and-cadence) | Req 7.7 (the drills, finding F86), 7.10; Decision 6; task 21.5 |
| Release switches | `validate.yml`, step "release switches well-formed (Req 2.13, 2.14, 2.17, 7.7)"; [`release-policy.sh check`](../scripts/release-policy.sh), the reader `build.yml` uses too | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch) | Req 7.7; review D3: a misspelt value is refused, not read as the fail-open branch |
| Accepted-risk lint | `validate.yml`, step "accepted-risk lint for the risk treatment lane (Req 6.11, 6.12)"; [`lint-accepted-risk.sh`](../scripts/lint-accepted-risk.sh) | [writing an accepted-risk exception](user-manual.md#writing-an-accepted-risk-exception) | Req 6.11, 6.12; Decision 7. `decided_at` and `expired_at` are plain `YYYY-MM-DD` dates: a value with a time of day is refused by name, not cut to its day (the time rule of 2026-12-01). `expired_at` is the first day without coverage: the lint fails from that day on |

### validate: conventions and suites

The rest of `validate` reads no policy value. It runs in three jobs, and each is one required check. A fourth job repeats their steps on two copies of the tree that hold one image, and its gate is a required check too. In the first, a failed step does not stop the steps after it, so one run reports every failure; the job is red all the same (Req 7.17).

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    PR(["A pull request"])
    J1["job: yamllint, pin lint, policy tests<br/>a required check · Req 9.8"]
    Y["yamllint · Req 7.2"]
    CP["Chart pins and compat decisions:<br/>shape and review-by date<br/>Req 4.5, 4.8 · Decision 8"]
    PL["Definition lint: digest pins, checksums,<br/>authenticity class, package repositories<br/>Req 1.3, 1.6, 1.10 to 1.12, 7.4 · Decision 8"]
    AC["Runtime account uid 65532 · Req 1.4"]
    KT["Kyverno policy self-tests · Req 4.6"]
    VX["VEX product identity and LOG citations,<br/>published claims kept<br/>Req 6.17, 6.19, 6.20, 6.22, 9.18"]
    RC["Records: revocations schema, links and<br/>anchors, live-evidence ledger,<br/>register review dates<br/>Req 9.6, 9.20, 7.11, 9.14"]
    TM["Time rule: clocks in UTC, one reader<br/>for calendar days · rule of 2026-12-01"]
    SL["Workflow step conditions: rescan steps<br/>always run, release steps stop on a failed scan;<br/>the rescan's reads of the open issues and<br/>of the status issue and its record of<br/>unscanned manifests stay closed;<br/>validate's own later steps run after a failure<br/>Req 2.26, 7.17 · review D1"]
    UT["Every script's unit tests, the provenance<br/>scripts against the real tools, and every<br/>script has a suite that runs · Req 7.4"]
    RN["Renovate config and manager fixtures<br/>Req 3.2 · Decision 2"]
    J2["job: go module (e2e)<br/>a required check · Req 9.8"]
    GO["gofmt, go mod tidy, go vet, go build, go test<br/>for the e2e suite<br/>Req 5.1, 5.5"]
    J3["job: go module (rescan tool)<br/>a required check · Req 9.8"]
    GR["gofmt, go mod tidy, go vet, go test<br/>for the rescan tool<br/>task 7.2"]
    J4["job: one image, once per copy: the other<br/>images switched off, the other images removed;<br/>one image gate is the required check · Req 7.25"]
    OI["The steps of the three jobs, read from<br/>validate.yml, run on the copy;<br/>each failing step named with its copy<br/>Req 7.24, 7.26"]
    GREEN(["Four required checks green"])
    FAIL(["The job fails, the step naming the<br/>file, line or convention · Req 7.4"])
    PR --> J1 --> Y --> CP --> PL --> AC --> KT --> VX --> RC --> TM --> SL --> UT --> RN --> GREEN
    PR --> J2 --> GO --> GREEN
    PR --> J3 --> GR --> GREEN
    PR --> J4 --> OI --> GREEN
    J1 -.->|any step fails| FAIL
    J2 -.->|any step fails| FAIL
    J3 -.->|any step fails| FAIL
    J4 -.->|any step fails| FAIL
```

The boxes group the job's steps by subject; in the workflow they run in a slightly different order, the declared-value checks above among them.

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| yamllint | `validate.yml`, step "yamllint (Req 7.2)", over every YAML file, not only changed ones, except the `ignore` list in [`.yamllint.yaml`](../.yamllint.yaml) (`data/`, `temp/`, `chart/*/templates/`, `policies/pod-security-vpol/`), each with its reason there | [validate, the lint battery](user-manual.md#validate--the-lint-battery) | Req 7.2 |
| Chart pins and compat | `validate.yml`, step "chart pins and compat decisions (Req 4.5, 4.8)"; `yamale` and [`lint-compat.sh`](../scripts/lint-compat.sh) | [adapt a chart](user-manual.md#adapt-a-chart) | Req 4.5, 4.8; Decision 8. `decided_at` and `review_by` are plain `YYYY-MM-DD` dates: a value with a time of day is refused as not a date. `review_by` is at most `compat_ceiling` (92 days, `catalogue-policy.yaml`) after `decided_at`, and `decided_at` is not after today (finding F17). Example: the valkey record, 2026-11-23 to 2026-12-24, passes; `review_by` 2027-03-01 with the same `decided_at` fails. On a pull request and a push to `main` the step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)" runs `lint-compat.sh` against the base too: a `review_by` moved without a later `decided_at` fails (the owner's option B of 2026-12-02). Example: 2026-12-24 moved alone to 2027-02-23, `decided_at` still 2026-11-23, fails; a re-decision with `decided_at` 2026-12-20 and `review_by` 2027-03-20 passes |
| Definition lint | `validate.yml`, step "pin + definition lint against docs/CONVENTIONS.md (Req 1.6, 7.2, 7.4)"; [`lint-pins.sh`](../scripts/lint-pins.sh) | [validate, the lint battery](user-manual.md#validate--the-lint-battery), [CONVENTIONS.md](CONVENTIONS.md) | Req 1.3, 1.6, 1.10 to 1.12, 7.4; Decision 8. The schema half of Req 7.2 is the frontend compiling the definition in `build.yml` (Decision 1) |
| Runtime account | `validate.yml`, step "runtime account lint (Req 1.4)"; [`lint-accounts.sh`](../scripts/lint-accounts.sh) | [add an image definition](user-manual.md#add-an-image-definition) | Req 1.4 |
| Kyverno self-tests | `validate.yml`, step "kyverno policy tests (Req 4.6 gate self-test)" | [policies](user-manual.md#policies) | Req 4.6 |
| VEX lints | `validate.yml`, steps "VEX product identity lint (Req 6.17, 6.19, 6.20)" and "VEX statement LOG citations (Req 9.18)"; [`lint-vex-product.sh`](../scripts/lint-vex-product.sh), [`lint-log-anchors.sh`](../scripts/lint-log-anchors.sh) | [writing a VEX statement](user-manual.md#writing-a-vex-statement), [correcting a published claim](user-manual.md#correcting-a-published-claim) | Req 6.17, 6.19, 6.20, 6.39, 9.18; finding F23: `under_investigation` in source only as a correction, at the identical product @id and subcomponents as an earlier claim in any file, strictly later, with `status_notes` and without justification, impact or action statement; finding F22 (Req 6.14, 6.15): a `vulnerable_code_not_in_execute_path` statement's cited `LOG.md` section carries `Evidence kind: <kind>`, or the log a line `Evidence kind (<CVE id>): <kind>`, the kind one of `govulncheck`, `callers`, `function-table`, `structural`, else the statement is refused by name; for example the statement on CVE-2026-42151 reads as `structural`. The lint holds that a kind is named; whether the measurement holds stays with the reviewer |
| VEX claims kept | `validate.yml`, step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)", on a pull request and on a push to `main`; [`lint-vex-append.sh`](../scripts/lint-vex-append.sh) on the base [`base-tree.sh`](../scripts/base-tree.sh) extracted, after `lint-removed.sh` and whatever it answered | [carrying a statement over a version bump](user-manual.md#carrying-a-statement-over-a-version-bump) | Req 6.20, 6.22; finding F23 of the requirements check: a published claim is not changed or dropped, its version and texts included, so a version bump appends a claim for the new tag; a new claim is later than those it follows by its own timestamp (never the document's), of a UTC day no later than tomorrow, and names a published tag that is no floating tag (the owner's decision of 2026-12-01), or the version of a published claim about the same CVE and product, if it names a version (Req 6.20); a file with a control character in an identifier is refused |
| Records | `validate.yml`, steps "revocation record (Req 9.6)", "relative links and heading anchors resolve (Req 9.20)", "live-evidence ledger covers every criterion (Req 7.11)", "register review dates have not passed (F92; Req 9.14)"; [`lint-register-dates.sh`](../scripts/lint-register-dates.sh) | [revoke a digest](user-manual.md#revoke-a-digest), [validate, the lint battery](user-manual.md#validate--the-lint-battery), [live-evidence.md](live-evidence.md), [scripts](user-manual.md#scripts) | Req 9.6, 9.20, 7.11, 9.14; finding F92 (the owner's option 3 of 2026-12-05): a register row's "Review by" date before today fails the job by row id. Example: M5's 2026-10-22 failed on 2026-12-05, 44 days passed |
| Time rule | `validate.yml`, step "time rule, clocks in UTC and one day reader (T1 to T4)"; [`lint-time.sh`](../scripts/lint-time.sh), which reads the scripts, their suites and the workflows as text | [scripts](user-manual.md#scripts) | The time rule of 2026-12-01 (`conductor/code_styleguides/general.md`), no criterion: every call of the `date` command carries `-u`, Python reads no naive clock, only [`days.py`](../scripts/days.py) defines a day reader, no newest timestamp is taken as text. The format of written values and the test seam of a clock are not checked here; the suites of the scripts hold them |
| Step conditions | `validate.yml`, steps "rescan steps run regardless of earlier failures (D1)", "rescan reads fail closed, the unscanned record is written and read back, a digest's definition is read (F4, F9, F18, F19, F24, F25)", "release steps stay stopped by a failed scan (Req 2.26)" and "conventions steps run after an earlier failure (Req 7.17)"; [`lint-validate-steps.sh`](../scripts/lint-validate-steps.sh), [`lint-rescan-steps.sh`](../scripts/lint-rescan-steps.sh), [`lint-rescan-reads.sh`](../scripts/lint-rescan-reads.sh), [`lint-release-steps.sh`](../scripts/lint-release-steps.sh) | [reading job summaries](user-manual.md#reading-job-summaries) | Req 2.26, 7.17; `lint-validate-steps.sh` holds the condition that lets validate's own later steps run after a failure; review D1 of 2026-09-09; findings F9, F18, F19, F24 and F25 of the requirements check: `lint-rescan-reads.sh` holds the three reads of the cve issues (the map and the bodies of the open ones, and for the dedup every filed one, open or closed, mode `filed`, finding F76) to `open-cve-issues.sh` with no fallback and the re-attestation and the reporter to their read's success, holds the fill-in step's `--asked "$OUT/cves.txt"` beside its `--epss` and the enrich step's lookup to the same list (rule R7), and holds the record of unscanned platform manifests, written by the scan step and checked by the job's last step; finding 5 of the time rule review of 2026-12-01 (rule R8): it holds the scan step's call of `compile-vex.sh` to no fallback and to the inside of `if ! `, so a failed VEX compile is a branch the step takes by name (what the branch does is not read by the lint); finding F25 (rule R9): it holds the scan step's read of a digest's definition to [`definition-of.sh`](../scripts/definition-of.sh) as the exact command `if ! definition=$(scripts/definition-of.sh "$repo" "$digest"); then` with no fallback, every call of `compile-vex.sh` to `"$definition" "$digest"`, a call of `scan-image.sh` to exist and every one to `"$ref" "$definition"`, so neither is handed the repository's name, and the workflow file never to hold the text `REATTEST_DEFINITION_OF`, the tests' seam for replacing the helper in the re-attestation (what the branch does, that the read comes before both calls, and that nothing overwrites the variable between them, is not read by the lint); finding F4 (rule R6): it holds the lookup of the month's status issue to the exact command `answer=$(scripts/status-issue.sh "$OUT/status/previous.md" "$MONTH")` with no fallback, after a `set -e...` line and with no `gh issue list` and no `gh issue view` of the step's own, and the status step to that read's success; Req 6.47, 6.67 (rule R6): the status branch is read and committed through `status-branch.sh` with no fallback, the issue is published only when the branch was found, and the job `status-data` alone reads the deploy key that pushes, with no job holding `contents: write` (Req 6.71); finding F72 (rule R6): the publish step's `gh issue create` carries `--title "Catalogue status ${MONTH}"` and no fallback, comes after a `set -e...` line and before any comment, close or retitle, and a `gh issue close` exists; finding F47 (rule R11): the step `switches` reads each release switch by a plain assignment, so a malformed one fails the step; finding F48: `lint-release-steps.sh` also refuses `continue-on-error:` with a value other than false on the release-time scan, on every step after it and on the start-up check of every platform |
| Suites | `validate.yml`, one step per `scripts/*_test.sh`, then "install the pinned crane and cosign for the real-tool suite (Req 7.5)", "provenance scripts against the real crane and cosign (Req 2.27, 2.28)" and "every script has a test suite, and every suite runs here" | [scripts](user-manual.md#scripts) | Req 7.4; review D7: a suite that never runs in CI proves nothing |
| Renovate fixtures | `validate.yml`, step "renovate config + manager fixtures" | [Renovate managers](user-manual.md#renovate-managers) | Req 3.2; Decision 2 |
| Go module, e2e | `validate.yml`, job "go module (e2e)": steps "gofmt", "go.mod and go.sum are what go mod tidy would write", "go vet", "go build (compiles suite + helpers)", "helper unit tests" | [validate, the lint battery](user-manual.md#validate--the-lint-battery) | Req 5.1; Req 5.5 and 5.8 through `TestProbeDeclarations`, every declared probe registered |
| Go module, rescan tool | `validate.yml`, job "go module (rescan tool)": steps "rescan tool gofmt", "rescan tool go.mod is what go mod tidy would write", "rescan tool go vet", "rescan tool go test", "hand-written Go advisories name functions their modules have (Req 6.69)" | [validate, the lint battery](user-manual.md#validate--the-lint-battery) | Task 7.2: the reporter the daily rescan drives to open issues; its own job because each job runs one `GOTOOLCHAIN` (review F30) |
| One image | `validate.yml`, job "one image", once per copy, then job "one image gate"; [`one-image-copy.sh`](../scripts/one-image-copy.sh) writes the copy, [`one-image-checks.sh`](../scripts/one-image-checks.sh) runs the steps of the three jobs on it | [validate, the lint battery](user-manual.md#validate--the-lint-battery) | Req 7.24 to 7.26: a new catalogue starts with one image switched on, and an adopter removes the examples; a suite that names an example fails here and not at the adopter's. The step that compares with a base is left out, by name |

### build: which definitions

`build.yml` first works out which definitions the pull request touches, and builds only those. The `changes` job does this; the `build gate` job at the end is the one check branch protection can require. It also takes the three jobs that read the published images of an added statement, drawn [further down](#build-the-published-images-of-an-added-statement).

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    SET[/"active_set<br/>Req 1.13"/]
    PR(["A pull request, diffed against its base"])
    K{"Which paths changed?<br/>every rule that matches adds"}
    D1["A definition file under image/:<br/>that definition"]
    D2["triage/vex/: the definitions publishing each<br/>product a changed statement names,<br/>before and after the change · Req 6.4"]
    D3["An image's file in triage/accepted-risk/:<br/>that image · Req 6.9"]
    D4["build.yml itself: hardened-app as a canary,<br/>else the first active definition"]
    D5["catalogue-policy.yaml: each definition whose<br/>smoke check differs from the base's · Req 5.14"]
    FIL["Keep only active definitions;<br/>each one dropped is named in the log<br/>Req 1.14, 1.15 · Decision 11"]
    ANY{"Any left?"}
    LEG(["One build leg per definition,<br/>drawn in the next two graphs"])
    NONE(["No leg runs"])
    GATE{"build gate: detection succeeded,<br/>and every leg passed or none ran?"}
    GREEN(["build gate green"])
    RED(["build gate red"])
    PR --> K
    K --> D1 & D2 & D3 & D4 & D5
    D1 & D2 & D3 & D4 & D5 --> FIL
    SET --> FIL
    FIL --> ANY
    ANY -->|yes| LEG
    ANY -->|no| NONE
    LEG --> GATE
    NONE --> GATE
    GATE -->|yes| GREEN
    GATE -.->|no| RED
    FIL -.->|active set unreadable| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Which paths changed | [`build.yml`](../.github/workflows/build.yml), job "affected definitions", the step after the checkout (`id: detect`, no `name:`), the `pull_request` branch | [build, the scan gate](user-manual.md#build--the-scan-gate), item 1 | Req 6.4, 6.9: a statement or exception change re-proves itself on the images it names; Req 5.14: a changed smoke check, read by `smoke_changed` in [`definition-lib.sh`](../scripts/definition-lib.sh) from the base's policy file and the head's, starts its image in the same pull request. The pull request that first brought the `smoke:` map built all seven, since its base had none |
| Keep only active ones | the same step, after the branches; `active_definitions` in [`definition-lib.sh`](../scripts/definition-lib.sh) | [deactivate a definition](user-manual.md#deactivate-a-definition) | Req 1.14, 1.15; Decision 11. `validate` fails such a pull request separately (Req 1.16) |
| The fan-in | `build.yml`, job "build gate", its one step (no `name:`) | [branch protection](user-manual.md#branch-protection) | Req 9.8: "skipped" passes only when detection itself succeeded |

### build: one definition on a pull request

Each leg builds one definition for linux/amd64 only and loads it into the runner's Docker daemon. Nothing reaches the catalogue registry: the only push goes to a registry that lives on the runner for the length of the job.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    NS[/"verification.registry,<br/>release.platforms · Req 7.7"/]
    LEG(["One leg, one definition"])
    META["Read the definition: its image inside the<br/>declared namespace, every platform admitted<br/>Req 2.1, 2.2, 7.7 · Decision 11"]
    ARCH["Verify every per-architecture checksum<br/>against the bytes upstream serves · Req 1.3"]
    BLD["Build linux/amd64 through the<br/>dhi.io/build frontend, load, no push<br/>Req 7.2 · Decision 1, ADR 0001"]
    SMK["Start it once: no network, a read-only root,<br/>no capabilities; it must print its check's text,<br/>its version in, within 60 seconds · Req 5.11, 5.12"]
    LR["Push to a throwaway registry on the runner,<br/>so the image has a digest VEX can match<br/>Req 6.29"]
    NEXT(["An image with a digest,<br/>scanned in the next graph"])
    STOP(["Leg red, the cause named"])
    LEG --> META
    NS --> META
    META --> ARCH --> BLD --> SMK --> LR --> NEXT
    META -.->|outside the namespace, a platform not admitted,<br/>no platforms declared, a misspelt switch| STOP
    ARCH -.->|checksum differs| STOP
    BLD -.->|does not compile| STOP
    SMK -.->|does not print its text: the definition,<br/>the platform and its first and last lines named| STOP
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Read the definition | [`build.yml`](../.github/workflows/build.yml), job "build ${{ matrix.name }}", the step `id: meta` (no `name:`); [`release-policy.sh`](../scripts/release-policy.sh) | [images and naming](user-manual.md#images-and-naming), its platform note; [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 4, for the switches read through `release-policy.sh` | Req 2.1, 2.2, 7.7; Decision 11. It runs on every event, so a pull request is refused the same way a release would be |
| Build | `build.yml`, the step `id: build` (no `name:`), `docker/build-push-action` with `platforms: linux/amd64` and `load: true` on a pull request | [anatomy of a DHI definition](user-manual.md#anatomy-of-a-dhi-definition) | Req 7.2 (the frontend is the schema check); Decision 1, [ADR 0001](decisions/0001-build-layer.md) |
| Start once | `build.yml`, step "start the image once, before it is scanned (Req 5.11, 5.12)", `id: smoke`: [`smoke.sh`](../scripts/smoke.sh) on the image the build loaded, by its id, linux/amd64; the check read by `smoke_check` in [`definition-lib.sh`](../scripts/definition-lib.sh) from `smoke:` in [`catalogue-policy.yaml`](../catalogue-policy.yaml); the step's wiring held by [`lint-release-steps.sh`](../scripts/lint-release-steps.sh) | [build, the scan gate](user-manual.md#build--the-scan-gate), item 3 | Req 5.11, 5.12; Decision 14 as amended 2026-12-15. The exit code is not judged: the cert-manager images exit 1 without a cluster after printing their version |
| Local registry | `build.yml`, step "local registry: give the image an identity VEX can match" | [build, the scan gate](user-manual.md#build--the-scan-gate), item 4 | Req 6.29; Trivy builds the product identifier from the digest a push mints (upstream trivy#9399) |

### build: the scan and the decision

The scan gate fails the leg on a finding; the two evidence gates follow it, and the upload of the scan reports runs last whatever happened. The exception tiers step before it fails the leg on an exception that outlives its ceiling. An expired exception covers nothing, so its finding counts; an exception is expired from midnight UTC at the start of its `expired_at`, the first day without coverage. Two earlier steps measure and never stop the leg themselves (`continue-on-error`): govulncheck and VEX portability. The two evidence gates after the scan gate read what those steps recorded and fail the leg by name when the evidence is missing, never on what it says: "govulncheck evidence gate (Req 6.13)" when govulncheck did not install after three attempts, the image could not be exported, its ELF files could not all be listed, a Go binary gave no output (finding F21), or the scan could not read a Go binary precisely (ADR 0007, Req 6.16); "VEX portability gate (Req 9.12)" when no block was written, or, under `consumers.gating: true`, on a divergence (findings F33, F34). For example, a listed function present in grafana's binary leaves the leg green and shows in the govulncheck table; a govulncheck that crashed on that binary turns the leg red at the evidence gate, naming the binary. Another consumer whose scan produced no record is still a warning and "not measured" in the block. The Grype step reports and never fails on a finding, but a Grype that does not run turns the leg red.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    AP[/"triage.aperture<br/>CRITICAL, HIGH · Req 6.49"/]
    CO[/"consumers: trivy authoritative,<br/>grype informational · Req 9.11"/]
    CE[/"triage ceilings, kev_ceiling,<br/>kev_feed · Req 6.49"/]
    IMG(["The image from the graph above"])
    SC["Compile VEX for its digest, then one<br/>Trivy scan with it and the accepted-risk file<br/>Req 6.1, 6.28 to 6.30 · Decision 5"]
    PT["VEX portability: Grype reads the same image<br/>Req 9.12 · Decision 10"]
    GV["govulncheck over every Go binary<br/>in the linux/amd64 image, every ELF file<br/>Req 6.13"]
    EV(["Step red, the leg goes on; an evidence gate<br/>after the scan gate fails it by name<br/>Req 6.13, 9.12 · findings F21, F33, F34"])
    PW(["A warning, that consumer reported as<br/>not measured; the step stays green,<br/>the leg goes on"])
    CR{"An uncovered CRITICAL?"}
    GR["Grype second opinion, informational<br/>a convention, its criterion retired"]
    TI["Exception tiers: each exception within<br/>its severity or KEV ceiling<br/>Req 6.50, 6.59 · Decision 7"]
    GA{"Anything uncovered<br/>within the aperture?<br/>Req 6.1, 6.9"}
    OK(["Leg green; scan reports uploaded"])
    RED(["Leg red, each finding named with<br/>the four ways out; reports uploaded · Req 6.1"])
    STOP(["Leg red, the cause named"])
    IMG --> SC
    AP --> SC
    SC --> PT --> GV --> CR
    CO --> PT
    PT -.->|another consumer fails| PW
    PT -.->|no block written, or a divergence<br/>under consumers.gating| EV
    GV -.->|the tool did not install, the export failed,<br/>or a binary gave no output| EV
    CR -->|yes| GR --> TI
    GR -.->|the tool fails| STOP
    CR -->|no| TI
    CE --> TI
    TI --> GA
    GA -->|no| OK
    GA -.->|yes| RED
    SC -.->|no report| STOP
    TI -.->|KEV feed unavailable,<br/>or a ceiling breached| STOP
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Compile and scan | `build.yml`, step "Trivy scan (VEX + accepted risk)"; [`compile-vex.sh`](../scripts/compile-vex.sh), [`scan-image.sh`](../scripts/scan-image.sh), the same script the release scan uses | [writing a VEX statement](user-manual.md#writing-a-vex-statement), [reading job summaries](user-manual.md#reading-job-summaries) | Req 6.1, 6.26 to 6.30, 6.39; Decision 5, [ADR 0003](decisions/0003-one-openvex-document-per-digest.md). A claim a later correction follows answers nothing, so the finding counts again (finding F23). The compiler refuses an exception whose `decided_at` or `expired_at` is not a plain `YYYY-MM-DD` date and writes no document |
| VEX portability | `build.yml`, step "VEX portability (Req 9.12)", `continue-on-error: true`, then the step "VEX portability gate (Req 9.12)" after the scan gate; [`vex-consumer.sh`](../scripts/vex-consumer.sh), [`vex-portability.sh`](../scripts/vex-portability.sh) | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.11, 9.12; Decision 10: with `consumers.gating` off a divergence is reported, never failed. Every exit in the step is read (finding F33): a policy that cannot be read, a Trivy report that cannot be normalised, or `vex-portability.sh` writing no section for the image records `block=false` and the reason, and the gate fails the leg naming it. Under `consumers.gating: true` a divergence makes `vex-portability.sh` exit 1 and the gate fails the leg (finding F34). Example: `vex-portability.sh` refuses with exit 2 because the first record is not Trivy's; the leg is red with `::error::<image>: no VEX portability block was written: vex-portability.sh exited 2 and wrote no section for <image> (<ref>) (Req 9.12, finding F33)`. Until 2026-12-02 the step stayed green in that case |
| govulncheck | `build.yml`, step "govulncheck reachability (Req 6.13)", `continue-on-error: true`, then the step "govulncheck evidence gate (Req 6.13)" after the scan gate; [`go-candidates.sh`](../scripts/go-candidates.sh), [`go-function-scan.sh`](../scripts/go-function-scan.sh), [`go-function-report.sh`](../scripts/go-function-report.sh), [`go-function-notice.sh`](../scripts/go-function-notice.sh) | [reachability evidence](user-manual.md#reachability-evidence-govulncheck) | Req 6.13, 6.77; review D3 and finding F21. The candidates are every ELF file of the exported filesystem by its first four bytes, whatever its size: a Go binary of 800 KiB is tried, where only files over 1 MiB were before. The install is tried three times (rests of 10 and 30 seconds). A tool that did not install, an export that failed (no `|| true` on it any more), a file `go-candidates.sh` could not read, a binary without output, or a binary the scan could not read precisely (a Go release whose layout the restore step does not know, ADR 0007; Req 6.16) fails the step by name, and the gate fails the leg on what the step recorded; a notice that could not be written does the same. The findings never gate. linux/amd64 only, the pull request's own build; the published images, linux/arm64 included, are read by the pull request that adds a statement about them ([build: the published images of an added statement](#build-the-published-images-of-an-added-statement)) |
| Grype | `build.yml`, step "Grype second opinion (CRITICAL present)", run only when Trivy left a CRITICAL uncovered; under `set -euo pipefail` and without `continue-on-error`, so a Grype that does not run fails the leg | [build, the scan gate](user-manual.md#build--the-scan-gate), item 7 | A convention: its criterion, Req 6.6, is retired; a finding never fails it, only the tool failing does |
| Exception tiers | `build.yml`, step "exception tiers against KEV (Req 6.50)"; [`check-exceptions.sh gate`](../scripts/check-exceptions.sh) with the KEV feed fetched fresh | [writing an accepted-risk exception](user-manual.md#writing-an-accepted-risk-exception) | Req 6.50, 6.59; Decision 7: an unavailable feed fails closed, by name, and so does a feed file that is not the catalogue (no `vulnerabilities` list, an empty one, or a `count` that differs from its length; the shape rule of `check-exceptions.sh`). An `expired_at` that is not a plain `YYYY-MM-DD` date is a breach by name, never a skipped entry. In gate mode the one report must read as a Trivy report, an object with `SchemaVersion` whose `Results`, when present, is a list of objects; anything else (missing, empty, not JSON, `{}`) is refused by name, never skipped (the owner's decision 1A of 2026-12-01). A clean report without `Results` is readable: Trivy omits the key when there is nothing to list. Example: a `trivy.json` holding `Internal Server Error` once passed the tier check in silence, every exception held to the largest ceiling; it now fails the step with `::error::check-exceptions: report trivy.json cannot be read, so its findings are missing from the tiers` |
| The scan gate | `build.yml`, step "Scan gate: fail on uncovered findings within the aperture" | [clearing a red gate](user-manual.md#clearing-a-red-gate--the-four-treatments) | Req 6.1, 6.9 (Trivy drops an ignore entry at midnight UTC at the start of its `expired_at`, so its finding counts from that day); Decision 5 |
| Reports | `build.yml`, step "upload scan reports", `if: always()` | [reading job summaries](user-manual.md#reading-job-summaries) | Req 6.26, 6.27: the summary names what each exception suppressed. The govulncheck JSON per binary (`gv/`) is uploaded with them since 2026-12-02, the evidence a `vulnerable_code_not_in_execute_path` review reads (finding F22, its upload half) |

### build: the published images of an added statement

A statement that says the vulnerable code is never run is attached to every platform manifest of its image, and the graph above reads the pull request's own linux/amd64 build alone. So a pull request that adds such a statement also reads the images already published that it names, each platform manifest from its own image and on a runner of its own processor. Three jobs of `build.yml` do it, on a pull request only. Without such a statement the first runs for about ten seconds and the two reads are skipped.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    PL[/"release.platforms, workflows.build.yml.jobs:<br/>the two platforms, the arm64 runner · Req 7.7, 7.10"/]
    PR(["A pull request, compared with its base"])
    NEW{"Does it add a statement that says not_affected<br/>with vulnerable_code_not_in_execute_path?<br/>added as the append lint counts it · Req 6.22, 6.73"}
    SKIP(["The two reads are skipped;<br/>the gate passes them"])
    IMG["Each product's published images: its version<br/>as the tag, or every tag of each definition<br/>publishing its repository"]
    MAN["Each tag's platform manifests, asked of the<br/>registry; tags that serve one manifest read once"]
    NM(["Named as not measured, in a notice<br/>and the summary; nothing fails"])
    RD["One leg per manifest, on a runner of its processor:<br/>pulled by its digest, exported, every Go binary<br/>read as the build's step reads it<br/>Req 6.13, 6.16, 6.73 · ADR 0007"]
    OK(["Leg green: one notice per Go binary that names<br/>each advisory, the report in the job summary · Req 6.77"])
    RED(["Red by name: the manifest, and for a binary its<br/>path, Go release and processor;<br/>the build gate is red with it"])
    PR --> NEW
    NEW -->|no| SKIP
    NEW -->|yes| IMG --> MAN --> RD --> OK
    PL --> MAN
    PL --> RD
    IMG -.->|a product that names no image<br/>of the catalogue| NM
    MAN -.->|a tag nothing is published under| NM
    NEW -.->|the append lint refuses the change| RED
    MAN -.->|a manifest that cannot be read, no image index,<br/>a platform without a runner| RED
    RD -.->|not pulled, not exported, a binary the scan<br/>refuses or breaks on, or a notice not written| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Which images | [`build.yml`](../.github/workflows/build.yml), job "published images of added statements", step "platform manifests of the images the added statements name (Req 6.73)"; [`base-tree.sh`](../scripts/base-tree.sh), [`statement-images.sh`](../scripts/statement-images.sh), which runs [`lint-vex-append.sh`](../scripts/lint-vex-append.sh) and reads the new claims it writes | [the published images of an added statement](user-manual.md#build-the-published-images-of-an-added-statement) | Req 6.22, 6.73: added has one definition, the append lint's. A product at a version names that tag; one without a version names every tag of each definition publishing its repository, a runtime and its variant alike. A product that names no image of the catalogue is a notice, not measured |
| The platform manifests | the same step; [`image-manifests.sh`](../scripts/image-manifests.sh) with the `crane` that [`install-tool.sh`](../scripts/install-tool.sh) pins, no login | [the published images of an added statement](user-manual.md#build-the-published-images-of-an-added-statement) | Req 6.73, 7.7. The index is read as [`enumerate-catalogue.sh`](../scripts/enumerate-catalogue.sh) reads it, attestation entries left out. A tag the registry does not hold (`MANIFEST_UNKNOWN`, or `DENIED` for a repository never published) is not measured and green; any other failed read is red by name. The rows leave as two job outputs, one JSON array per processor |
| The read | `build.yml`, jobs "functions of published ${{ matrix.image }}:${{ matrix.tags }} (linux/amd64)" on `ubuntu-latest` and "... (linux/arm64)" on `ubuntu-24.04-arm`, step "read the Go functions of the published manifest (Req 6.73)"; [`go-function-published.sh`](../scripts/go-function-published.sh), which runs [`go-function-scan.sh`](../scripts/go-function-scan.sh), [`go-function-report.sh`](../scripts/go-function-report.sh) and [`go-function-notice.sh`](../scripts/go-function-notice.sh) | [the published images of an added statement](user-manual.md#build-the-published-images-of-an-added-statement), [reachability evidence](user-manual.md#reachability-evidence-govulncheck) | Req 6.13, 6.16, 6.73, 6.77, 7.10; [ADR 0007](decisions/0007-go-function-presence.md). Two jobs and not one matrix that carries its runner: `lint-workflow-policy.sh` holds each job's `runs-on` to a declared runner, and the arm64 one is declared under `workflows.build.yml.jobs` in [`catalogue-policy.yaml`](../catalogue-policy.yaml). No `continue-on-error`: a manifest or a binary that cannot be read fails its leg. Go is set up as `rescan.yml` sets it up, govulncheck at the pin of the build's own step |
| The gate | `build.yml`, job "build gate" | [build, the scan gate](user-manual.md#build--the-scan-gate) | Req 6.73, 9.8: the three jobs pass as success or skipped, anything else is named with its result. Skipped is what every event but a pull request gives all three, and what a pull request without such a statement gives the two reads |

### chart: every chart, every time

`chart.yml` does not ask what changed: every directory under `chart/` is rendered and checked on every pull request. Installing a chart on a cluster is the next graph's job.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    NS[/"verification.registry<br/>rendered into restrict-registries · Req 7.8"/]
    PR(["A pull request"])
    TL["Install helm, ct and kyverno,<br/>each pinned and checksum-verified · Req 7.5"]
    RD["Render each chart: an owned chart from its<br/>own directory, an adapted one from its pulled<br/>upstream archive, checked against the pinned<br/>sha256, plus the overlay · Req 4.1, 4.2 · Decision 4"]
    KY["Kyverno: digest pinned, allowed registry,<br/>restricted Pod Security Standard on the pod<br/>and every container · Req 4.6 · Decision 4"]
    OW{"An owned chart,<br/>with a Chart.yaml?"}
    CT["ct lint<br/>no criterion of its own"]
    OK(["render + policy gate green"])
    RED(["render + policy gate red,<br/>the chart and the rule named"])
    PR --> TL --> RD --> KY --> OW
    NS --> KY
    OW -->|yes| CT --> OK
    OW -->|no| OK
    RD -.->|does not render| RED
    KY -.->|a policy rejects| RED
    CT -.->|fails| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Tools | [`chart.yml`](../.github/workflows/chart.yml), job "render + policy gate", step "install helm + ct + kyverno"; [`install-tool.sh`](../scripts/install-tool.sh) | [the six workflows](user-manual.md#the-six-workflows) | Req 7.5 |
| Render and check | `chart.yml`, step "render every chart and gate with kyverno (Req 4.6)"; [`render-chart.sh`](../scripts/render-chart.sh), the policies `require-image-digest` and `restrict-registries` and the carried set [`pod-security-vpol/`](../policies/pod-security-vpol/) under [`policies/`](../policies/) | [chart, render + policy gate](user-manual.md#chart--render--policy-gate) | Req 4.1, 4.2, 4.6; Decision 4. An adapted chart is rendered from its archive, pulled at the exact pinned version and checked against `upstream.sha256` (finding F15); example: an archive republished under the same version fails the step with `::error::render-chart: <name> <version>: sha256 mismatch, expected <pinned>, got <served>`. The restricted standard is Kyverno's nineteen published policies, carried unedited and held to their checksums (Req 7.14, task 22.5; finding F16): a root container in a pod that says `runAsNonRoot: true` fails, naming `require-run-as-non-root-user`. Every policy is of `policies.kyverno.io/v1` (`ValidatingPolicy`), which a cluster serves from Kyverno 1.17.0 on; the pin is 1.20.0, which runs no `kyverno.io/v1` `ClusterPolicy` ([which Kyverno serves these policies](user-manual.md#policies)) |
| ct lint | `chart.yml`, step "ct lint owned charts" | [chart, render + policy gate](user-manual.md#chart--render--policy-gate) | No criterion of its own: the chart-testing tool's lint, for the charts this repository owns |

### e2e: the touched charts on a real cluster

`e2e.yml` installs each touched chart on a fresh kind cluster (Kubernetes running inside Docker on the runner). The pods pull the catalogue images the chart pins, which are published digests: a pull request that changes a definition tests its chart with the image already released, and the new image is tested when the chart-pin bump after its release comes through this lane.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    SET[/"active_set, through each chart's<br/>deploys: list · Req 1.13"/]
    PR(["A pull request, diffed against its base"])
    AF["Affected components: a chart whose directory<br/>changed, or that deploys an active definition<br/>that changed; a harness change adds the<br/>simplest one · Req 1.14, 5.2 · Decision 11"]
    ANY{"Any?"}
    NONE(["No leg runs"])
    KC["A kind cluster, its nodes given<br/>ghcr pull credentials · Req 5.1, 5.2"]
    IS["Runner image store checked; the probe image<br/>pulled by digest, loaded into kind by tag · Req 5.5"]
    UP{"A bump: the pinned upstream chart version<br/>or the deployed values file changed? · Req 5.6"}
    IN["Install the proposed chart · Req 5.2"]
    UG["Install the base state, upgrade to<br/>the proposed one, wait for the rollout<br/>Req 5.6"]
    AS["Pods Ready within five minutes; restricted<br/>securityContext on live pods; the chart's probe,<br/>once · Req 5.3 to 5.5 · Decision 14"]
    OK(["Leg green"])
    DG(["Leg red; diagnostics uploaded · Req 5.7"])
    GATE{"e2e gate: detection succeeded,<br/>and every leg passed or none ran?"}
    GREEN(["e2e gate green"])
    RED(["e2e gate red"])
    SET --> AF
    PR --> AF --> ANY
    ANY -->|no| NONE
    ANY -->|yes, one leg each| KC --> IS --> UP
    UP -->|no| IN --> AS
    UP -->|yes| UG --> AS
    AS --> OK
    AS -.->|an assertion fails| DG
    IS -.->|containerd image store| DG
    OK --> GATE
    DG --> GATE
    NONE --> GATE
    GATE -->|yes| GREEN
    GATE -.->|no| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Affected components | [`e2e.yml`](../.github/workflows/e2e.yml), job "affected components", the step after the checkout (`id: detect`, no `name:`); `active_components` in [`definition-lib.sh`](../scripts/definition-lib.sh) | [e2e, the kind suite](user-manual.md#e2e--the-kind-suite) | Req 1.14, 5.2; Decision 11: a definition reaches its chart through `deploys:`, never a name prefix. A change to the harness adds the simplest component: `e2e.yml` itself, `test/e2e/`, `test/checks/`, `test/install/`, `test/harness/`, and `test/go.mod` or `test/go.sum`, whose libraries the suite is built from (finding F62) |
| Cluster | `e2e.yml`, job "e2e ${{ matrix.component }}", steps "install helm + kind", "create kind cluster", "give kind nodes ghcr pull credentials" | [e2e, the kind suite](user-manual.md#e2e--the-kind-suite) | Req 5.1, 5.2: the charts pin the index digest, which a loaded image cannot match |
| Image store and probe image | `e2e.yml`, steps "runner image and image store (kind issue 3795)", [`check-runner-image-store.sh`](../scripts/check-runner-image-store.sh), and "load probe image into kind": pulled by the pinned digest, tagged, and loaded into kind by that tag, because a loaded image cannot match a digest | [e2e, the kind suite](user-manual.md#e2e--the-kind-suite) | Req 5.5 (the probe's image); the job is pinned to `ubuntu-24.04` until kind can load from the containerd store |
| Bump or not | `e2e.yml`, step "compute upgrade-from on a bump": an adapted chart's `upstream.version` in `chart/<name>/chart.yaml`, or its deployed values file, differs from the base branch | [e2e, the kind suite](user-manual.md#e2e--the-kind-suite) | Req 5.6 |
| The suite | `e2e.yml`, step "run e2e suite", `go test ./e2e/` with `DHC_E2E=1`; the Ginkgo specs under [`test/e2e/`](../test/e2e/) | [e2e, the kind suite](user-manual.md#e2e--the-kind-suite) | Req 5.3 to 5.6; Decision 14: one probe per chart, standing for every definition it deploys. An adapted chart is installed from its archive, checked against `upstream.sha256` first (`install.Deploy`, finding F15); the base state of a chart-version bump is installed from `--repo/--version`, unchecked, because only the proposed version's sha256 is in the pull request's `chart.yaml` |
| Diagnostics | `e2e.yml`, steps "collect diagnostics on failure", "upload diagnostics", then "delete kind cluster" | [e2e, the kind suite](user-manual.md#e2e--the-kind-suite) | Req 5.7 |
| The fan-in | `e2e.yml`, job "e2e gate", its one step (no `name:`) | [branch protection](user-manual.md#branch-protection) | Req 9.8 |

## The release

This lane turns a definition into a published image: one that carries tags, a signature, SBOMs, a VEX document and scan reports. It runs in `build.yml` on `main` and has three entries: a merge to `main` that changes a definition, the daily rebuild at 04:47 UTC, and a dispatch by the owner naming one image or none (none means every active definition). The daily rebuild first builds locally and publishes a definition unless its package set is proven equal to the published one. Every release pushes the image by digest (its content address) with no tag, scans exactly that digest, signs and attests it, and moves the tags last. Why this order: Decision 6, "publish with status". The provenance steps between the attestations and the tags are drawn once, in the [SLSA provenance](#slsa-provenance) lane.

### Which definitions

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    CRON[/"release.schedule<br/>47 4 * * * · Req 2.14, 7.10"/]
    SET[/"active_set<br/>Req 1.13"/]
    PUSH(["A merge to main"])
    SCH(["The daily rebuild, 04:47 UTC"])
    DSP(["A dispatch by the owner,<br/>an image name or blank"])
    PD["The definitions whose image.yaml<br/>the push changed · Req 2.1"]
    ALL["Every active definition<br/>Req 2.14"]
    DQ{"An image named?"}
    DA{"Is it active?"}
    ONE["That one definition"]
    FIL["Keep only active definitions;<br/>each one dropped is named in the log<br/>Req 1.14, 1.15 · Decision 11"]
    ANY{"Any left?"}
    LEG(["One leg per definition, on main one at a time<br/>for each definition · Req 2.33;<br/>drawn in the next two graphs"])
    NONE(["No leg runs, nothing released"])
    RED(["The run fails, the name given · Req 1.15"])
    CRON --> SCH
    PUSH --> PD --> FIL
    SCH --> ALL --> FIL
    DSP --> DQ
    DQ -->|yes| DA
    DQ -->|no| ALL
    DA -->|yes| ONE --> FIL
    DA -.->|no| RED
    SET --> FIL
    FIL --> ANY
    ANY -->|yes| LEG
    ANY -->|no| NONE
    FIL -.->|active set unreadable| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The three entries | [`build.yml`](../.github/workflows/build.yml), `on: push: branches: [main]`, `schedule: cron: "47 4 * * *"` and `workflow_dispatch` with the free-text input `image`; cron and input held equal to `catalogue-policy.yaml` by `validate.yml`, step "workflow settings vs policy file (Req 7.10)" | [crons and cadence](user-manual.md#crons-and-cadence), [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch) | Req 2.1, 2.14, 7.10; Decision 6 |
| Which definitions | `build.yml`, job "affected definitions", the step after the checkout (`id: detect`, no `name:`): on a push, the `image/*/image.yaml` files changed between the previous and the new head; on the schedule, the whole active set; on a dispatch, the named image or the whole active set | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch) | Req 2.1, 2.14. A merge that changes only a VEX statement, an exception or a chart releases nothing; the daily rescan carries a VEX change to the published digests |
| Keep only active ones | the same step, after the branches; `active_definitions` in [`definition-lib.sh`](../scripts/definition-lib.sh) | [deactivate a definition](user-manual.md#deactivate-a-definition) | Req 1.14, 1.15; Decision 11 |

### One definition: built, or discarded by the nightly

Each leg runs the job "build ${{ matrix.name }}". The scheduled rebuild builds locally first and asks whether anything a consumer could receive has changed; a merge and a dispatch never ask.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    NS[/"verification.registry,<br/>release.platforms · Req 7.7"/]
    POL[/"release.publish_policy<br/>on-change · always · Req 2.15, 2.17"/]
    LEG(["One leg, one definition"])
    META["Read the definition: its image inside the<br/>declared namespace, every platform admitted,<br/>tags from the definition<br/>Req 2.1, 2.3, 7.7 · Decision 11"]
    ARCH["Verify every per-architecture checksum<br/>against the bytes upstream serves · Req 1.3"]
    EV{"Which entry?"}
    LOC["Build every declared platform locally<br/>into an archive, nothing pushed<br/>Req 2.14 · Decision 6"]
    CMP["Compare the package set per platform<br/>with the CycloneDX SBOMs attested to<br/>the full release tag's digest<br/>Req 2.15, 2.16 · Decision 6"]
    EQ{"Equal, and the policy<br/>is on-change?"}
    DISC(["Discarded: nothing pushed, signed,<br/>attested or tagged; the leg is green · Req 2.15"])
    BLD["Build every declared platform,<br/>with BuildKit provenance on main<br/>Req 2.1, 2.2"]
    MAIN{"On main?"}
    PUSHD(["Pushed by digest, no tag,<br/>released in the next graph · Req 2.7"])
    ONLY(["A dispatch from another branch:<br/>built, nothing pushed"])
    STOP(["Leg red, the cause named;<br/>nothing published from it · Req 2.5"])
    LEG --> META
    NS --> META
    META --> ARCH --> EV
    EV -->|the daily rebuild| LOC --> CMP --> EQ
    POL --> EQ
    EQ -->|yes| DISC
    EQ -->|no: the difference in the<br/>summary · Req 2.16, 2.17| BLD
    EV -->|a merge or a dispatch| BLD
    BLD --> MAIN
    MAIN -->|yes| PUSHD
    MAIN -->|no| ONLY
    META -.->|outside the namespace, a platform not admitted,<br/>no platforms declared, a misspelt switch| STOP
    ARCH -.->|checksum differs| STOP
    CMP -.->|a tool missing, no admitted identity| STOP
    BLD -.->|does not build or push| STOP
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Read the definition | [`build.yml`](../.github/workflows/build.yml), the step `id: meta` (no `name:`); [`release-policy.sh`](../scripts/release-policy.sh) reads the switches and the admitted platforms | [images and naming](user-manual.md#images-and-naming), its platform note; [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 4, for the switches | Req 2.1, 2.3, 7.7; Decision 11. It refuses a definition outside the namespace, a platform not admitted, a definition declaring no platform, and a misspelt switch |
| Checksums | `build.yml`, step "verify per-arch pinned checksums"; [`verify-arch-pins.sh`](../scripts/verify-arch-pins.sh) | [build, the scan gate](user-manual.md#build--the-scan-gate) | Req 1.3: the pull request builds amd64 only, so an arm64 pin is first exercised here |
| Local build | `build.yml`, step "scheduled rebuild, local only (Req 2.14)", `if: github.event_name == 'schedule'` | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), "The nightly" | Req 2.14; Decision 6 |
| The comparison | `build.yml`, step "publish-on-change comparator (Req 2.15-2.17)"; [`package-set-diff.sh`](../scripts/package-set-diff.sh), read through `cosign verify-attestation` against the admitted identities; verdict `equal` or `different` with a reason, each of which publishes (`package-set-differs`, `no-published-digest`, `attestation-unreadable`, `platform-set-differs`); cosign is installed before it by step "install cosign and crane" | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), "The nightly" | Req 2.15 to 2.17; Decision 6, its reproducibility paragraph: package type, name, version and pull checksum, never SBOM bytes. Only proven equality discards; a missing tool is a refusal, not a difference. A platform whose attested list is unreadable is named with its reason and the others are still compared, as are the shared platforms when the platform sets differ (finding F45) |
| Build and push | `build.yml`, the step `id: build` (no `name:`), `docker/build-push-action` with, on `main` only, `provenance: mode=max` and `push-by-digest=true` (elsewhere `provenance: false`); skipped when the comparator discarded | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 1 | Req 2.1, 2.2, 2.7; Decision 6. A failure in one leg leaves the other legs running (`fail-fast: false`) |

### One definition: scanned, signed, tagged

Every step here runs only on `main`, and on the schedule only when the comparator said publish. A failed step skips every step after it, so a digest stopped here stays pushed but untagged: frozen, pullable by digest only.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    FC[/"release.fail_closed<br/>false here · Req 2.13"/]
    DIG(["A digest pushed, no tag"])
    MAN["List the platform manifests,<br/>BuildKit's attestation manifests left out<br/>Req 2.8, 2.26"]
    RSMK["Start every declared platform once from the<br/>pushed index, as a consumer pulls it, arm64<br/>under emulation · Req 5.11, 5.12"]
    SCAN["Scan each platform manifest by its own digest<br/>with the gate's VEX and accepted-risk inputs<br/>Req 2.8 · Decision 6"]
    FCD{"Fail-closed on,<br/>and anything uncovered?"}
    ATTR["Attest each manifest's scan report,<br/>the scanner's database written in<br/>Req 2.9, 6.55 · Decision 6"]
    VEX["Compile the digest's one OpenVEX document<br/>an uncovered finding: under_investigation,<br/>with the report's timestamp<br/>Req 2.12, 6.37 · ADR 0003"]
    SIGN["Sign the index and every manifest<br/>each manifest: SPDX, CycloneDX, OpenVEX<br/>the index: each SPDX, the same OpenVEX<br/>Req 2.9 · Decision 6 · ADR 0003"]
    PROV["SLSA provenance, unless its mode is off<br/>drawn in the SLSA provenance lane<br/>Req 2.27 to 2.30 · Decision 15"]
    TIP{"Has a newer commit on main changed<br/>this definition (push_selection,<br/>read from GitHub's compare)?<br/>Req 2.34"}
    NEWER{"Does a tag already serve a newer build:<br/>of a newer commit, or of the same commit<br/>by a later run? (BuildKit's provenance record<br/>of its digest; commits ordered by GitHub's<br/>compare, run ids compared as numbers)<br/>Req 2.34"}
    HOLD(["No tag moves, the leg is green;<br/>the tag and the newer build's commit<br/>or run named in the summary · Req 2.34"])
    TAG["Copy each tag with crane, full version first,<br/>then major.minor, then major; read each<br/>back before the next · Req 2.7, 2.9, 2.35 · Decision 6"]
    SKIP(["No tag moves, the leg is green;<br/>the skip and the changed path named<br/>in the summary; that commit's push run<br/>releases it · Req 2.34"])
    PUB(["Published: tagged, signed, attested<br/>Req 2.10; the daily rescan takes over"])
    WITH(["Withheld: each finding named, nothing<br/>signed or attested, no tag · Req 2.13"])
    STOP(["No tag moves; the digest stays<br/>frozen, the step named · Req 2.11, 2.26"])
    MOVED(["Run red at that tag: the tags before it moved,<br/>the rest left on the last good release; the error<br/>names the tag, the digest read, the signed digest · Req 2.36"])
    DIG --> MAN --> RSMK --> SCAN --> FCD
    FC --> FCD
    FCD -->|no| ATTR --> VEX --> SIGN --> PROV --> TIP
    TIP -->|"no: main is still the leg's commit,<br/>or moved without changing it"| NEWER
    NEWER -->|"no: an older commit, the same or an earlier run<br/>of the same commit, a first publish, or no commit<br/>or no run id in the record (a warning, treated as older)"| TAG --> PUB
    NEWER -.->|yes| HOLD
    NEWER -.->|"a tag, its build record or the compare<br/>cannot be read, or the histories diverged"| STOP
    TIP -.->|yes| SKIP
    TIP -.->|"cannot be read,<br/>or the compare may be incomplete"| STOP
    FCD -.->|yes| WITH
    MAN -.->|no platform manifest| STOP
    RSMK -.->|a platform does not print its text;<br/>every platform tried, each named| STOP
    SCAN -.->|a manifest without a report| STOP
    ATTR -.->|fails| STOP
    VEX -.->|fails| STOP
    SIGN -.->|fails| STOP
    PROV -.->|fails| STOP
    TAG -.->|a tag resolves elsewhere| MOVED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Platform manifests | [`build.yml`](../.github/workflows/build.yml), step "enumerate platform manifests" | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 2 | Req 2.8, 2.26 and the Terms of Req 2: a manifest under `unknown/unknown` or with a reference-type annotation is BuildKit's, not a platform |
| Start every platform | `build.yml`, step "start every platform once, before it is scanned (Req 5.11, 5.12)", `id: smokerel`: `smoke.sh` once per platform of `steps.meta.outputs.platforms` against the pushed index by its digest, under the condition of the manifests step; held by `lint-release-steps.sh` | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 2 | Req 5.11, 5.12. A nightly publish has no pull request, so this is its only start: ten such publishes went out unstarted in the thirty nights to 2026-12-14. The build cross-compiles, so this start is the first time an image's arm64 code runs at length |
| Release-time scan | `build.yml`, step "release-time scan of the pushed digest (Req 2.8)"; [`compile-vex.sh`](../scripts/compile-vex.sh) for the source statements, then [`scan-image.sh`](../scripts/scan-image.sh) `--remote`, the script the gate uses | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 3 | Req 2.8, 2.26; Decision 6: scan what you sign. That later steps stay skipped after a failed scan, and that neither the scan nor a later step carries `continue-on-error:`, is checked by `validate.yml`, step "release steps stay stopped by a failed scan (Req 2.26)" |
| Fail-closed | `build.yml`, step "fail-closed release gate (Req 2.13)", run only when the switch is on and the scan left a finding uncovered | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 4 | Req 2.13; Decision 6: off by default, option B of that decision was rejected |
| Scan reports | `build.yml`, step "attest each platform manifest's scan report (Req 2.9)": [`convert-vuln-report.sh`](../scripts/convert-vuln-report.sh) (`trivy convert --format cosign-vuln`, Req 6.70), [`fill-scanner-db.sh`](../scripts/fill-scanner-db.sh), `cosign attest --type vuln` | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 5 | Req 2.9, 6.55; Decision 6, "scan reports are attested" |
| The OpenVEX document | `build.yml`, step "compile the digest's OpenVEX document (Req 2.12, 6.37)"; `compile-vex.sh` a second time, with the scan reports | [writing a VEX statement](user-manual.md#writing-a-vex-statement) | Req 2.12, 6.37; [ADR 0003](decisions/0003-one-openvex-document-per-digest.md): one document per digest, empty when nothing applies. The rescan later replaces it, never adds a second ([ADR 0004](decisions/0004-re-attestation-replaces.md)). Exceptions are measured against the UTC day of the newest scan report, found by time; a report without a creation time that reads as one is refused by name, the wall clock is not taken instead |
| Sign and attest | `build.yml`, step "sign and attest (Req 2.9)": `cosign sign --recursive` on the index; Syft's SBOMs and each `cosign attest` made per target, not by `--recursive` | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 7 | Req 2.9; Decision 6; ADR 0003 |
| Provenance | the four steps from "name the provenance subjects (Req 2.27)" to "verify the provenance of each digest (Req 2.9, 2.28)" | [SLSA provenance](#slsa-provenance), the graph "At release" | Req 2.27 to 2.30; Decision 15 |
| One release per definition | `build.yml`, job `release`, its `concurrency:` block: on `main` the group `release-<name>` with `cancel-in-progress: false`, elsewhere a group of the run's own (`build-<name>-<run id>`); held by `validate.yml`, step "release steps stay stopped by a failed scan (Req 2.26)", [`lint-release-steps.sh`](../scripts/lint-release-steps.sh) | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 9 | Req 2.33. The whole leg holds the group, not the tag step alone; GitHub keeps one waiting run per group, so a third arrival cancels the waiting one. A pull request's leg never waits on a release |
| Tags | `build.yml`, step "apply definition-derived tags (Req 2.7, 2.9)": [`apply-tags.sh`](../scripts/apply-tags.sh), the tip check with `git ls-remote` and, when main has moved, GitHub's compare API read with the job's token, its paths handed to `push_selection` in [`definition-lib.sh`](../scripts/definition-lib.sh), the function the job "affected definitions" picks a push's definitions with; then per tag `crane tag` and a `crane digest` read-back, the full version first, then major.minor, then major; the step's wiring held by `lint-release-steps.sh` | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch), item 9 | Req 2.7, 2.9, 2.10, 2.34 to 2.36; Decision 6 (tag last). A newer commit on main that changes this definition's `image/<name>/image.yaml` moves no tag and the leg is green, since that commit's push run releases it; one that does not (a docs merge at 04:55 during the nightly's grafana leg) leaves the tags moving, the summary saying `grafana: built from a1b2c3d, main moved to e4f5a6b without changing grafana`. An unreadable tip or compare, a compare not `ahead` or of 300 files or more, moves no tag and the leg is red. A stop halfway leaves the tags written on the new release and the rest on the last good one; nothing is rolled back (the amendment note of 2.33 to 2.36 says why). Known limit: one commit that edits a definition and takes it out of the active set leaves it on its last good release, which is what deactivation wants |
| The fan-in | `build.yml`, job "build gate", its one step (no `name:`), on `main` as on a pull request | [branch protection](user-manual.md#branch-protection) | Req 9.8: a red leg makes the run's build gate red |

## SLSA provenance

A provenance statement says who built a digest, from which repository, workflow file, branch and commit. Since 2026-11-18 every release made while the provenance mode is not `off` carries one beside the index and each platform manifest, generated and signed by GitHub's provenance service rather than written by the job, and the release checks it before any tag moves. These steps run only on `main`, after a push, a dispatch, or a scheduled rebuild that found a change and publishes; a pull request and a scheduled rebuild that publishes nothing never reach them. What it is for and the level claimed: [SECURITY.md](../SECURITY.md#slsa-build-level). The choice of service, verifier and storage: Decision 15 and [ADR 0005](decisions/0005-slsa-provenance-verifier.md). One switch, `release.provenance`, decides how much of the lane runs: `report` here, `required` in the successor, `off` for a repository GitHub offers no attestations to.

### At release

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    MODE[/"release.provenance<br/>off · report · required · Req 2.30"/]
    EXP[/"verification.provenance: five expectations<br/>Req 2.28 · ADR 0005, decision 5"/]
    IN(["On main: a push, a dispatch, or a scheduled<br/>rebuild that publishes · Req 2.14 to 2.17"])
    SIGN["Sign and attest<br/>the signature, the SBOMs, the VEX document<br/>the scan reports attested just before · Req 2.9"]
    M1{"Mode?"}
    SUBJ["Name the subjects<br/>the index and every platform manifest<br/>Req 2.27 · Decision 15"]
    ATT["Attest<br/>GitHub's provenance service signs a statement<br/>built from the job's signed identity token<br/>Req 2.27 · ADR 0005"]
    STORE["Store beside each digest<br/>one more layer of its attestation manifest<br/>Req 2.27 · ADR 0005, amendment"]
    VER["Self-check every digest<br/>cosign for the signer, then the five expectations<br/>Req 2.9, 2.28"]
    TAG(["Apply the tags · Req 2.7, 2.9"])
    STOP(["No tag, the digest named · Req 2.9"])
    IN --> SIGN
    MODE --> M1
    SIGN --> M1
    M1 -->|report or required| SUBJ --> ATT --> STORE --> VER
    EXP --> VER
    VER -->|every digest passes| TAG
    M1 -->|off| TAG
    SUBJ -.->|fails| STOP
    ATT -.->|fails| STOP
    STORE -.->|fails| STOP
    VER -.->|fails| STOP
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Name the subjects | [`build.yml`](../.github/workflows/build.yml), step "name the provenance subjects (Req 2.27)"; [`unpack-provenance.sh subjects`](../scripts/unpack-provenance.sh) | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch) | Req 2.27; Decision 15 |
| Attest | `build.yml`, step "attest provenance for the index and every platform manifest (Req 2.9, 2.27)"; `actions/attest-build-provenance`, pinned by commit | [ADR 0005](decisions/0005-slsa-provenance-verifier.md) | Req 2.27; Decision 15, option B |
| Store | `build.yml`, step "store the provenance beside each digest (Req 2.27)"; [`unpack-provenance.sh store`](../scripts/unpack-provenance.sh) | [a release stopped at the provenance steps](user-manual.md#a-release-stopped-at-the-provenance-steps) | Req 2.27; ADR 0005, amendment of 2026-11-13: no bundle beside a digest, it hid the other attestations from cosign |
| Self-check | `build.yml`, step "verify the provenance of each digest (Req 2.9, 2.28)"; [`check-provenance.sh verify`](../scripts/check-provenance.sh) | [what a provenance statement has to say](user-manual.md#what-a-provenance-statement-has-to-say) | Req 2.9, 2.28; ADR 0005, decisions 2 and 5 |
| Tags, or none | `build.yml`, step "apply definition-derived tags (Req 2.7, 2.9)" | [the release path](user-manual.md#the-release-path-merge-to-main-the-nightly-or-a-dispatch) | Req 2.7, 2.9: any failure above moves no tag, consumers keep the previous digest |

### In the daily rescan

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    MODE[/"release.provenance · Req 2.30"/]
    EXP[/"verification.provenance · Req 2.28"/]
    M2{"Mode?"}
    COV["Ask every supported digest<br/>and each platform manifest under it<br/>the self-check's question · Req 2.29"]
    LINE(["Status: covered n of m,<br/>each one not covered named in the data · Req 2.29"])
    FAIL(["Step fails after the last one asked<br/>the successor's position · SLSA track, FR-3"])
    CANT(["The check cannot be made: the step fails by name,<br/>the status goes out without the line · SLSA track, FR-3"])
    OFFL(["Status issue: provenance is off,<br/>nothing verified · Req 2.30"])
    MODE --> M2
    EXP --> COV
    M2 -->|report or required| COV --> LINE
    COV -.->|required, and one not covered| FAIL
    COV -.->|a tool or the policy file cannot serve| CANT
    M2 -->|off| OFFL
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Ask every reference | [`rescan.yml`](../.github/workflows/rescan.yml), step "provenance coverage over the supported set (Req 2.29, 2.30)"; `check-provenance.sh report` or `require` | [provenance coverage in the status](user-manual.md#provenance-coverage-in-the-status) | Req 2.29; an absent statement never fails the run under `report`; what `require` and a check that cannot be made do is the SLSA track's FR-3 ([spec](../conductor/tracks/slsa-build-l2_20261028/spec.md)), the owner's call of 2026-11-19 |
| The status line | `rescan.yml`, step "catalogue status, the clocks over the supported set (Req 6.46)"; the status tool in [`triage/rescan`](../triage/rescan/) | [the catalogue status issue](user-manual.md#the-catalogue-status-issue) | Req 2.29, 2.30, 6.46, 6.47 |

### For a consumer

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    EXP[/"verification.provenance · Req 2.28"/]
    MODE[/"release.provenance · Req 2.30"/]
    M3{"Mode is off?"}
    STEP["Recipe step in the README<br/>cosign for the signer, jq for the five<br/>Req 2.25 · ADR 0005, decision 2"]
    NOSTEP(["The README says releases attest none,<br/>no step · Req 2.25, 2.30"])
    SMOKE(["The smoke test runs it every day<br/>an empty result fails · Req 9.13"])
    KYV{"Mode is required?"}
    RULE(["Kyverno admits no image without it<br/>Req 2.28 · the successor"])
    NORULE(["The policy asks for no provenance<br/>this repository, mode report"])
    CLAIM(["SECURITY.md: Build L1 under off and report,<br/>Build L2 under required · Req 9.19"])
    MODE --> M3
    M3 -->|no| STEP
    M3 -->|yes| NOSTEP
    EXP --> STEP --> SMOKE
    EXP --> KYV
    MODE --> KYV
    KYV -->|yes| RULE
    KYV -->|no| NORULE
    MODE --> CLAIM
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The recipe step | the README's block, rendered by [`render-verification.sh`](../scripts/render-verification.sh) from the declaration | [verify an image](../README.md#verify-an-image) | Req 2.25; ADR 0005, decision 2: a step without the jq half verifies the signer only |
| The smoke test | `rescan.yml`, step "consumer smoke test (Req 9.13)"; [`consumer-smoke.sh`](../scripts/consumer-smoke.sh) | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.13; the review of 2026-09-09, finding 2.4: an empty result passed |
| The Kyverno rule | [`policies/verify-catalogue-images.yaml`](../policies/verify-catalogue-images.yaml), rendered only under `required` | [what a provenance statement has to say](user-manual.md#what-a-provenance-statement-has-to-say) | Req 2.28; ADR 0005, amendment: one more attestation of the existing entry |
| The claim | [SECURITY.md](../SECURITY.md#slsa-build-level) | the same | Req 9.19: Build L1 where provenance exists, is distributed with the digest and can be checked with a stated step; Build L2 and above only where the policy demands them |

## The daily rescan and triage

This lane keeps watching what is already published. New advisories land against images every day, long after their pull request passed the gate, so once a day at 06:17 UTC, or when the owner dispatches it, `rescan.yml` lists every tag the catalogue serves, scans every platform manifest behind it, and acts on what it finds. It produces four things: a scan report and a VEX document attested to each digest, signed again when they change (a scan report also when the signed one is 7 days old); `cve` issues opened, closed on evidence and reopened; the status data with its clocks, committed to a branch of its own, the "Catalogue status" issue that sums it up, and the catalogue page; and a set of daily checks that fail the run by name when a promise is not kept. It decides nothing itself. A triage decision is a pull request a person writes (an OpenVEX statement, an accepted-risk exception, or a fix), and the next rescan reads it. Issues and clocks cover the supported set, the digests a definition's current tags point to; an older digest a tag still reaches keeps its scans and attestations but holds no issues (Req 6.49). Every step after the scan runs whatever failed above it and refuses by name when its own input is missing (review disposition D1, Decision 6), so a red run names every promise not kept that day. Why the rescan works this way: [the daily rescan](../triage/README.md#the-daily-rescan-req-222-63-642-to-657) in the triage README. One step name in `rescan.yml` contains a long dash; the tables below print it as a colon.

### Scan, attest, and the issue lifecycle

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    SCHED[/"workflows: rescan.yml, schedule<br/>daily 06:17 UTC · Req 2.22, 7.10"/]
    AP[/"triage.aperture<br/>CRITICAL, HIGH · Req 6.49"/]
    ROLES[/"verification.roles<br/>who may attest what · Req 2.23, 6.58"/]
    LBL[/"triage.resolved_labels<br/>Req 6.56"/]
    AGE[/"triage.report_max_age<br/>7 days · Req 6.42"/]
    LINES[/"triage.comment_evidence_lines<br/>10 · Req 6.72"/]
    IN(["The cron, or the owner's dispatch<br/>with its drill input · Req 7.10"])
    TRI(["Merged triage records: triage/vex/,<br/>triage/accepted-risk/ · Req 6.4, 6.7"])
    SW["Read the release switches<br/>page and provenance · Req 7.7"]
    ENUM["Enumerate every catalogue tag<br/>to its digest and platform manifests<br/>Req 2.22 · Decision 6"]
    SCAN["Per digest: read its definition from its build record,<br/>compile its VEX, then scan each<br/>platform manifest by its own digest,<br/>statements and exceptions applied<br/>Req 2.22, 6.28 to 6.30, 6.55 · Decision 5"]
    EV["Lifecycle evidence: every cve issue with its filing time,<br/>the scanner, the SBOMs read through verification<br/>Req 6.52 to 6.58 · Decision 7"]
    MAP["Map each open cve issue, finding to link,<br/>for the statements' tracking links · Req 6.37"]
    ATT["Per digest: keep each attested scan report that has<br/>today's findings and is young enough, attest<br/>today's otherwise, replacing;<br/>compile the document again; re-attest it,<br/>replacing, when it differs or its attestation<br/>count is not one · Req 6.42, 6.43<br/>ADR 0003, ADR 0004"]
    EARL["Lifecycle, the earlier attested reports: per supported<br/>digest whose scan reports were not attested today, the report<br/>attested earlier to each platform manifest, read through<br/>verification, offline · Req 6.58 · task 26.3"]
    CTL["Lifecycle, the scanner asked: 13 known questions first, then<br/>per manifest the recorded version beside those found now<br/>Req 6.78 · task 26.7"]
    DEC["Lifecycle decided by the tested tool, after the re-attestation,<br/>on its record: close, reopen, relabel, keep open, hold<br/>Req 6.52 to 6.57 · Decision 7"]
    EVC["Job commit the status data: a file with the whole evidence<br/>of each close and reopen, committed with<br/>the day's status · Req 6.47, 6.72"]
    APPLY["Job apply the issue closes and reopens: close with<br/>a graded label, reopen, shed labels<br/>Req 6.52, 6.53, 6.56, 6.57, 6.72"]
    VEXR(["VEX compile report in the summary:<br/>every statement applied or dropped · Req 6.33"])
    ISS(["cve issues closed and reopened on evidence,<br/>each comment short, with a link to its evidence file<br/>and the file's checksum · Req 6.54, 6.72"])
    ENFAIL(["Run fails by name; nothing is scanned,<br/>only the checks that need no enumeration run"])
    CHK["Last step of the job: every platform manifest<br/>was scanned, read from the scan step's record<br/>Req 2.22, 6.3, 6.42"]
    SKIP(["Manifest skipped, named, counted, recorded;<br/>its digest is not re-attested, and blocks<br/>every close when it is a supported digest"])
    UNSC(["The run fails, each skipped<br/>platform manifest named · Req 2.22"])
    NOMAP(["The step fails by name and leaves no map;<br/>nothing is attested or re-attested today,<br/>closes and reopens withheld, no status, no page"])
    NOPREV(["That digest fails by name, its document<br/>not re-attested; the run fails · Req 6.40"])
    HOLD(["Only the closes and reopens without evidence that<br/>counts on a manifest are held, each named;<br/>every other action applied · Req 6.54 · task 26.3"])
    NOCOM(["No close, reopen or label change applied,<br/>each named, the job red; the next run<br/>decides again · Req 6.72"])
    ONEF(["That issue named, the others applied,<br/>the job red"])
    NOLC(["The run fails by name; the lifecycle is neither<br/>decided nor applied, no issue closed<br/>or reopened today"])
    SCHED --> IN --> SW --> ENUM --> SCAN
    AP --> SCAN
    TRI --> SCAN
    SCAN --> VEXR
    SCAN --> EV --> DEC
    ROLES --> EV
    LBL --> DEC
    LINES --> DEC
    SCAN --> MAP --> ATT
    ROLES --> ATT
    AGE --> ATT
    TRI --> ATT
    ATT --> EARL --> CTL --> DEC
    ROLES --> EARL
    DEC --> EVC --> APPLY --> ISS
    SCAN --> CHK
    SW -.->|a malformed switch| ENFAIL
    ENUM -.->|registry unreadable| ENFAIL
    SCAN -.->|one scan fails| SKIP
    SCAN -.->|a digest's VEX compile fails,<br/>all its manifests| SKIP
    SCAN -.->|a digest's definition cannot be read,<br/>all its manifests| SKIP
    CHK -.->|a manifest was skipped| UNSC
    EV -.->|no supported SBOM verifies| NOLC
    MAP -.->|the read fails after its retries| NOMAP
    ATT -.->|a previous document cannot be read| NOPREV
    DEC -.->|a supported digest's scan reports not attested,<br/>its earlier report missing or not agreeing| HOLD
    EVC -.->|no status built, or the commit fails| NOCOM
    APPLY -.->|a gh call fails on one issue| ONEF
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The schedule | [`rescan.yml`](../.github/workflows/rescan.yml), `cron: "17 6 * * *"`, and the dispatch input `drill`; held equal to the declaration by `validate.yml`, step "workflow settings vs policy file (Req 7.10)" | [crons and cadence](user-manual.md#crons-and-cadence) | Req 2.22 (at least once a day), 7.10 |
| Release switches | `rescan.yml`, step "release switches (Req 7.7)"; [`release-policy.sh`](../scripts/release-policy.sh) | [the catalogue page](user-manual.md#the-catalogue-page) | Req 7.7. A malformed switch fails here by name (review D3), so nothing is enumerated or scanned that day and only the steps that run whatever failed above still run: each switch is read by a plain assignment, `page=$(scripts/release-policy.sh . page)`, whose exit code is the reader's, held by [`lint-rescan-reads.sh`](../scripts/lint-rescan-reads.sh), rule R11 (finding F47). On a pull request `validate.yml`, step "release switches well-formed (Req 2.13, 2.14, 2.17, 7.7)", refuses the malformed value |
| Enumerate | `rescan.yml`, step "enumerate the catalogue (Req 2.22)"; [`enumerate-catalogue.sh`](../scripts/enumerate-catalogue.sh) | [crons and cadence](user-manual.md#crons-and-cadence) | Req 2.22; Decision 6: the one step that fails hard, a partial list would shrink what is watched |
| Compile and scan | `rescan.yml`, step "scan every platform manifest of every tag-referenced digest"; [`definition-of.sh`](../scripts/definition-of.sh), [`compile-vex.sh`](../scripts/compile-vex.sh), [`scan-image.sh`](../scripts/scan-image.sh) with `--remote` | [what VEX means for you](user-manual.md#what-vex-means-for-you), [which definition a digest belongs to](user-manual.md#which-definition-a-digest-belongs-to), [reading job summaries](user-manual.md#reading-job-summaries) | Req 2.22, 6.28 to 6.30, 6.55; Decision 5; a failed scan skips one manifest and does not fail the step; it is recorded in `rescan-out/unscanned.tsv`, and the last step of the job fails the run by its name. A VEX compile that fails is not scanned around (time rule review of 2026-12-01, finding 5): one error line names the digest, none of its platform manifests is scanned, each is recorded in the same file and counted as failed, and the step goes on with the next digest; scanned without its VEX the image would show every decided finding as open again. The definition handed to the compile and the scan is read per digest from the build record every platform of its index carries (a platform without one is refused by name), never taken from the repository's name (finding F25, the owner's decision of 2026-11-26): `image/valkey-compat` publishes to the valkey repository, and the definition decides which accepted-risk file applies. A digest whose definition cannot be read is not compiled or scanned under a guessed name: one error line names it, each of its platform manifests is recorded in the same file and counted as failed, and the step goes on with the next digest. The digest's files stay keyed by the repository's short name (`<name>__<12 hex>`), which the re-attestation, the status and the lifecycle read back. A skipped manifest blocks closes only through a supported digest: the lifecycle reads the supported rows of the enumeration alone |
| Lifecycle evidence | `rescan.yml`, step "issue lifecycle, the evidence (Req 6.52 to 6.57)", the issues listed with their filing time (`createdAt`, task 26.3); [`fetch-sboms.sh`](../scripts/fetch-sboms.sh), [`triage-policy.sh`](../scripts/triage-policy.sh) `resolved-labels` | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.52 to 6.58; Decision 7. When not one supported SBOM verifies, `fetch-sboms.sh` exits 1, this step fails, and the lifecycle's decision and application are skipped (an identity, registry or Sigstore problem, not evidence about the images) |
| Issue map | `rescan.yml`, step "open cve issues (finding -> issue)"; [`open-cve-issues.sh`](../scripts/open-cve-issues.sh) `map` | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.37: the open issue map is the compiler's fifth input. A read that still fails after its retries fails this step by name and leaves no map, never an empty one; the re-attestation runs only when this step succeeded. The dedup makes its own read, so new issues are still filed that day when that read succeeds |
| Attest and re-attest | `rescan.yml`, step "attest today's reports, re-attest OpenVEX on change (Req 6.42, 6.43)"; [`reattest.sh`](../scripts/reattest.sh). Scan reports, since 2026-12-21 (task 26.2): the attested one is read once through verification, offline, and kept when it is the only one, [`compare-scan-reports.sh`](../scripts/compare-scan-reports.sh) finds the day's findings in it and it is younger than `triage.report_max_age`; every other case attests the day's report, and the record counts both (`reports_attested`, `reports_kept`). The OpenVEX document: it re-attests when the statement set differs or when the digest or a platform manifest does not carry exactly one OpenVEX attestation; a previous document the registry shows, or cannot rule out, is read up to three times, and when no attempt verifies one the digest fails by name and its document is not re-attested; it compiles under the definition [`definition-of.sh`](../scripts/definition-of.sh) reads for the digest, the same one the scan step used, and a digest whose definition it cannot read fails by name before anything is attested for it (finding F25) | [triage README, the daily rescan](../triage/README.md#the-daily-rescan-req-222-63-642-to-657) | Req 6.42, 6.43, 6.58; [ADR 0003](decisions/0003-one-openvex-document-per-digest.md), [ADR 0004](decisions/0004-re-attestation-replaces.md): one document per digest, replaced, never appended |
| Lifecycle, the earlier attested reports | `rescan.yml`, step "issue lifecycle, the earlier attested reports (Req 6.58; FR-3)", run when the re-attestation succeeded or failed; [`read-earlier-reports.sh`](../scripts/read-earlier-reports.sh) | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.58; task 26.3: for each supported digest the record names as failed at `definition unreadable` or `scan report attestation`, the scan report attested earlier to each of its platform manifests, read only through `cosign verify-attestation --type vuln --offline` against the roles that attest `vuln`; offline, so the transparency log outage that fails a write does not fail this read (measured 2026-12-18, `data/per-digest-lifecycle-2026-12-18.md`). A manifest with none is named in a warning and left without an earlier report |
| Lifecycle, the scanner asked | `rescan.yml`, step "issue lifecycle, the scanner asked about the versions a close rests on (Req 6.78)"; `cmd/rescan-lifecycle --control-plan` writes the documents, [`control-check.sh`](../scripts/control-check.sh) asks them | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.78; task 26.7: a close is `resolved:fixed` only when the scanner still reports the finding on the recorded version and on no version found. A red step does not stop the decision: a close without its answer is held |
| Lifecycle decided | `rescan.yml`, step "issue lifecycle, decided on evidence (tested)", after the re-attestation; `cmd/rescan-lifecycle` in [`triage/rescan`](../triage/rescan/), handed the re-attestation record (`--reattest-record`) and the earlier attested reports (`--earlier`); then the step "issue lifecycle, the decided actions uploaded (Req 6.72)" | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.52 to 6.57, 6.72; Decision 7. It writes the whole evidence of each close and reopen to `evidence/<issue number>.json` beside the status data, and a comment of at most `triage.comment_evidence_lines` evidence lines. Since 2026-12-18 (task 26.3; design, Decision 7, the note of that day): on a supported digest whose scan reports were not attested today, each platform manifest's evidence on a finding is its earlier attested report, counted where it agrees with the day's scan and, for a close, its database is as new as the day the issue was filed; where it does not count, that close or reopen is held, listed in `held` and named in one `::error::issue lifecycle: #<n> (<id>) held:` line, and every other action is decided. A failure at the OpenVEX document, or of a digest not supported, holds nothing. Without the record the tool refuses to run and writes no action; a record line cut off is refused by file and line |
| Lifecycle applied | `rescan.yml`, the job "apply the issue closes and reopens", step "issue lifecycle, applied (Req 6.52, 6.53, 6.56, 6.57, 6.72)"; [`lifecycle-apply.sh`](../scripts/lifecycle-apply.sh) | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.52 to 6.57, 6.72; Decision 7, review D2: it runs after re-attestation because closes rest on attested reports, and since 2026-12-23 (task 26.4) after the job "commit the status data", because each comment links its evidence file at that commit. Without a commit it applies nothing and names each decision; one failed `gh` call is named and the others are still applied. Its token has `issues: write` and cannot push (rule R6 of `lint-rescan-reads.sh`). It runs only when the decision succeeded and applies what was decided, reading no record of its own; until 2026-12-18 (task 26.3) it applied nothing at all on a day any digest's re-attestation failed |
| Compile report | `rescan.yml`, step "summary", the block "VEX compilation (Req 6.28-6.30)"; the step "upload rescan artifacts" keeps every file the run wrote | [reading job summaries](user-manual.md#reading-job-summaries) | Req 6.32, 6.33: "compiled nothing" and "never compiled" stay apart |
| Every manifest scanned | `rescan.yml`, step "every platform manifest was scanned (Req 2.22, 6.3, 6.42)", the last step of the job, after the summary and the artifact upload; [`check-unscanned.sh`](../scripts/check-unscanned.sh) | [reading job summaries](user-manual.md#reading-job-summaries) | Req 2.22, 6.3, 6.42: a failed scan is not an empty answer, and neither is a failed VEX compile, whose digest's platform manifests are in the same record; the step fails the run naming each skipped platform manifest, and a missing record fails by name too |

### The daily checks

Each check reports by name. A check that does not hold fails the run, but never stops the next one from being made. They are drawn in three groups: the invariants step; the checks of what a consumer is given; and the checks that read the repository's own records, which run whatever failed above them.

#### The invariants step

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["Today's enumeration and reports,<br/>from the graph above"])
    FEED[/"triage.kev_feed, triage.drills<br/>Req 6.60, 7.7"/]
    TIERS[/"triage.ceilings, triage.kev_ceiling<br/>Req 6.49, 6.51"/]
    VIS["Every repository and tag pulls anonymously<br/>Req 2.21 · Decision 6"]
    ADM["The admission policy admits every<br/>tagged digest, rejects the unsigned control<br/>Req 2.24 · Decision 6"]
    DR{"Drill input?"}
    KEV["Fetch the KEV feed, or the drill's substitute<br/>Req 6.60 · Decision 13"]
    TIER["Each unexpired exception against today's<br/>severity and KEV status · Req 6.51 · Decision 7"]
    CNT["Exactly one OpenVEX attestation on every<br/>digest and platform manifest · Req 6.44, 6.45<br/>ADR 0004"]
    NOEVAL(["Not evaluated: the run fails by name;<br/>no issue set, status or page today · Req 6.60"])
    RED(["The run fails, naming each check<br/>that did not hold"])
    IN --> VIS & ADM & DR & CNT
    FEED --> DR
    DR -->|none: the declared feed| KEV
    DR -->|kev-outage or kev-synthetic| KEV
    KEV --> TIER
    TIERS --> TIER
    KEV -.->|unreachable, or a file<br/>without its list| NOEVAL
    VIS -.-> RED
    ADM -.-> RED
    TIER -.->|over its tier| RED
    CNT -.-> RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Visibility, admission, tiers, count | `rescan.yml`, step "invariants (Req 2.21, 2.24, 6.44, 6.51)"; [`check-visibility.sh`](../scripts/check-visibility.sh), [`verify-catalogue.sh`](../scripts/verify-catalogue.sh), [`check-exceptions.sh`](../scripts/check-exceptions.sh) `rescan`, [`check-attestation-count.sh`](../scripts/check-attestation-count.sh); the four run independently and fail the step together | [reading job summaries](user-manual.md#reading-job-summaries), [policies](user-manual.md#policies) | Req 2.21, 2.24, 6.44, 6.45, 6.51; Decision 6, review D1. The tier check refuses an `expired_at` that is not a plain `YYYY-MM-DD` date as a breach by name; before 2026-12-01 it skipped such an entry. An entry whose `expired_at` is today or earlier is lapsed and is left to the expiries step. Since finding F25 the tier check takes the day's compile reports (`rescan-out/vex`) as a fourth argument: the reports read for an exception file `<definition>.yaml` are those of the digests whose compile report names that definition, because the report file name carries the repository's name and `valkey-compat` publishes to the valkey repository. A file whose definition no compile report names gets one warning line and the largest applicable ceiling. The pairing fails closed (review of 2026-12-01): a compile report that cannot be read or names no definition, and a scan report no compile report claims, are each an error by name and fail the check. So does a paired scan report that cannot be read or is not an object, by name and with its own count line, because its findings would be missing from the tiers |
| The KEV feed and drills | the same step; `triage-policy.sh kev-feed` is always read, and when the dispatch's `drill` input is not `none`, `triage-policy.sh drill-feed` replaces its address | [crons and cadence](user-manual.md#crons-and-cadence) | Req 6.60: an outage is a failure, not a pass, and so is a file that parses but holds no `vulnerabilities` list, an empty one, or a `count` that differs from the list's length: `check-exceptions.sh` refuses it here, the reporter and the status refuse it in their own steps; Decision 13 (live drills, task 16.8) |

#### What a consumer is given

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["Today's enumeration and reports,<br/>from the graph above"])
    CONS[/"consumers<br/>trivy authoritative, grype · Req 9.11"/]
    PORT["VEX portability: each other consumer scans<br/>what Trivy suppressed · Req 9.12 · Decision 10"]
    SMOKE["Consumer smoke test: the README recipe<br/>run on one supported digest<br/>Req 9.13 · Decision 10"]
    PROV["Provenance coverage, drawn in<br/>the SLSA provenance lane<br/>Req 2.29, 2.30 · Decision 15"]
    PB(["Portability block in the summary; a divergence<br/>fails the run only under consumers.gating · Req 9.12"])
    RED(["The run fails, naming each check<br/>that did not hold"])
    IN --> PORT & SMOKE & PROV
    CONS --> PORT --> PB
    PORT -.->|a manifest without its block, or a<br/>divergence under consumers.gating| RED
    SMOKE -.->|a step fails, or a suppression is missing| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Portability | `rescan.yml`, step "VEX portability over the supported set (Req 9.12)", run when the scan step succeeded; [`portability-step.sh`](../scripts/portability-step.sh), [`vex-consumer.sh`](../scripts/vex-consumer.sh), [`vex-portability.sh`](../scripts/vex-portability.sh); its tests: `validate.yml`, step "rescan portability step unit tests (Req 9.12, findings F33, F34)" | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.11, 9.12; Decision 10: a divergence is informational while `consumers.gating` is false. Since findings F33 and F34 the step fails the run, after comparing every other manifest, naming the digest: when its Trivy report cannot be normalised (no longer counted as "not measured"), when `vex-portability.sh` writes no section for it, and, under `consumers.gating: true`, on a divergence. `vex-portability.sh`'s exit is read directly, no longer through a pipe, and a block is counted only when its section is in `block.md`. Example: a `vex-portability.sh` that crashed for one grafana manifest and wrote nothing used to give `blocks=1` and a green day; it now gives `::error::portability: <repo>@<digest> (linux/amd64): vex-portability.sh exited <n> and wrote no section to block.md, no block`, a count without that manifest, and a red run |
| Smoke test | `rescan.yml`, step "consumer smoke test (Req 9.13)"; [`consumer-smoke.sh`](../scripts/consumer-smoke.sh) | [reading job summaries](user-manual.md#reading-job-summaries), [verify what you pull](user-manual.md#verify-what-you-pull) | Req 9.13; Decision 10, ADR 0004's `--vex oci` check rides inside it |
| Provenance coverage | `rescan.yml`, step "provenance coverage over the supported set (Req 2.29, 2.30)" | drawn in [SLSA provenance, in the daily rescan](#in-the-daily-rescan) | Req 2.29, 2.30; Decision 15 |

#### The repository's own records

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["The daily rescan, whatever failed above"])
    REMV[/"removed<br/>Req 2.31, 2.32"/]
    WIN[/"triage.expiry_warning<br/>Req 6.10, 6.49"/]
    LEFT["No removed repository serves<br/>a tag to an anonymous consumer<br/>Req 2.32"]
    AUTH["Each active definition's authenticity signal<br/>against its origin; lapsed compat review dates<br/>Req 3.10, 3.13, 4.9, 4.10 · Decision 8"]
    EXP["Accepted-risk expiries: lapsed,<br/>or lapsing within the window · Req 6.10"]
    REG["Register review dates: passed,<br/>or within the window · Req 9.14, F92"]
    POST["Posture: rulesets equal the live ones,<br/>private reporting on, no tag<br/>on a revoked digest; drawn in the posture lane<br/>Req 9.3, 9.7, 9.9 · Decision 10"]
    SCI(["One supply-chain issue per definition,<br/>kept open while the mismatch lasts · Req 3.10"])
    EXPL(["Listed in the summary,<br/>never fails the run · Req 6.10"])
    REGL(["Listed in the summary,<br/>never fails the run; validate fails<br/>a pull request on a passed date · Req 9.14"])
    RED(["The run fails, naming each check<br/>that did not hold"])
    IN --> LEFT & AUTH & EXP & REG & POST
    REMV --> LEFT
    WIN --> EXP --> EXPL
    WIN --> REG --> REGL
    LEFT -.->|a tag left, or a list<br/>that cannot be read| RED
    AUTH -.->|mismatch| SCI
    AUTH -.->|mismatch, origin not measured,<br/>or a chart.yaml that does not parse| RED
    POST -.-> RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Removed repositories | `rescan.yml`, step "removed repositories serve no tag (F8; Req 2.32)", right after the invariants step; [`check-removed.sh`](../scripts/check-removed.sh) | [a published pair that leaves the tree](user-manual.md#a-published-pair-that-leaves-the-tree) | Req 2.32; finding F8 (2026-12-01): the removed list's repositories that no current definition publishes to are asked for every page of their tags with no credentials; a tag left, or a list that cannot be read after its retries, fails by name every day. Only the registry's own refusal means nobody can pull: a 401, 403 or 404 with JSON errors DENIED, UNAUTHORIZED or NAME_UNKNOWN, no Retry-After and the quota not exhausted; anything else is retried and fails by name. It needs neither the enumeration nor a scan |
| Authenticity | `rescan.yml`, step "authenticity signals (Req 3.10, 3.13, 4.9)"; [`check-authenticity.sh`](../scripts/check-authenticity.sh) | [SECURITY.md, upstream authenticity](../SECURITY.md#upstream-authenticity-per-definition), [handling Renovate PRs](user-manual.md#handling-renovate-prs) | Req 3.10, 3.13, 4.9, 4.10; Decision 8: an origin that did not answer files no issue. Only active definitions are checked; an inactive one is counted, not re-verified. A `chart.yaml` that does not parse is named and counted not measured, and the summary's line "compat review-by dates" says "not evaluated" when a chart could not be read or the script stopped before the charts, never 0 lapsed (finding F58; the summary held by `lint-rescan-reads.sh`, rule R10) |
| Expiries | `rescan.yml`, step "accepted-risk expiries (Req 6.10)"; [`lint-accepted-risk.sh`](../scripts/lint-accepted-risk.sh) | [expiries](user-manual.md#expiries) | Req 6.10. The gate's "expired" is Trivy's and the notice's is the lint's; both read `expired_at` as the first day without coverage (the lint through `expired()` in [`days.py`](../scripts/days.py), decided 2026-12-01), so an entry is listed as lapsed on the day the gate counts its finding. Warnings count down from 14 to 1. The step reads the lint's exit (finding F20): 0 and 1 are reported, and 1 does not fail the run; any other exit (2: the lint could not evaluate, for example `expiry_warning` missing from the policy file) puts "not evaluated" in the summary and fails the step by name, and the status step, which requires the lint's closing line `lint-accepted-risk: N exception(s) checked` in `accepted-risk.txt`, publishes no status and no page that day. Until 2026-12-02 that case printed "none" and stayed green |
| Register dates | `rescan.yml`, step "register review dates (F92; Req 9.14)", right after the expiries step; [`lint-register-dates.sh`](../scripts/lint-register-dates.sh) | [scripts](user-manual.md#scripts), [CONVENTIONS.md, manual controls](CONVENTIONS.md#manual-controls-req-914) | Req 9.14; finding F92 (the owner's option 3 of 2026-12-05). The register's "Review by" dates read daily with the window `triage.expiry_warning` (14 days): the summary lists each passed date and each date within the window, and the step never fails the run on its own (exit 0 and 1 are listed, any other exit is "not evaluated"); `validate` is what fails a pull request on a passed date. Example: `- warning: M6: review-by 2027-03-04 has 14 days left (window 14 days, Req 9.14)` on 2027-02-18 |
| Posture | `rescan.yml`, step "posture invariants (Req 9.3, 9.7, 9.9)"; [`check-governance.sh`](../scripts/check-governance.sh), [`check-revocations.sh`](../scripts/check-revocations.sh) | [branch protection](user-manual.md#branch-protection), [revoke a digest](user-manual.md#revoke-a-digest) | Req 9.3, 9.7, 9.9; Decision 10: it runs last so a governance failure never starves the issues and status |

### New issues

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["Today's supported reports and the KEV feed,<br/>from the graphs above"])
    AP[/"triage.aperture<br/>Req 6.49"/]
    ENR["Enrich: one EPSS lookup for the day's CVE ids,<br/>retried on every failure; a lookup that still fails,<br/>or whose answer is cut short, is recorded<br/>with its day and the run warns;<br/>KEV from the feed fetched above<br/>Req 6.3, 6.60"]
    DED["Dedup: the ids every cve issue, open or closed,<br/>carries in its hidden marker · Req 6.3, 6.65"]
    FILL["Fill in open issues: read their bodies,<br/>rewrite the KEV cell from today's catalogue<br/>and an EPSS cell that says unavailable,<br/>for an id today's lookup asked for<br/>Req 6.3"]
    UPD(["Open cve issues with their<br/>EPSS and KEV cells up to date"])
    NOEDIT(["The step fails by name; no further<br/>open issue edited today"])
    REP["Build the issue set, the tested reporter:<br/>new findings within the aperture<br/>Req 6.3 · Decision 7"]
    ANY{"Any new finding?"}
    GRY["Grype second opinion on each CRITICAL,<br/>in the log · a convention, Req 9.11 to 9.13"]
    FILE["File one issue per new finding: severity,<br/>EPSS score or why there is none,<br/>KEV with the day of listing,<br/>affected repositories, each once,<br/>in a body of at most 60,000 bytes;<br/>one not opened is named and stops<br/>none of the others · Req 6.3, 6.75, 6.76"]
    NEW(["New cve issues: a person decides<br/>by pull request, a statement,<br/>an exception or a fix · Req 6.4, 6.5, 6.7"])
    NONE(["Nothing filed"])
    NOSET(["No issue set today, named · Req 6.60"])
    NOFILE(["The step fails by name;<br/>no issue filed today"])
    IN --> ENR --> DED --> REP --> ANY
    AP --> REP
    ANY -->|yes| GRY --> FILE --> NEW
    ANY -->|no| NONE
    DED --> FILL --> UPD
    FILL -.->|a read or an edit fails| NOEDIT
    ENR -.->|no KEV file| NOSET
    REP -.->|a KEV file without its list| NOSET
    DED -.->|the read fails after its retries| NOFILE
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Enrich | `rescan.yml`, step "enrich: EPSS + CISA KEV"; [`epss-lookup.sh`](../scripts/epss-lookup.sh) against the EPSS API of FIRST.org at the declared address `feeds.first-epss`, the KEV file the invariants step fetched | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.3, 6.60: no issue set is built on a KEV status nobody evaluated; the step refuses when no KEV file is on disk. The lookup follows redirects and retries every kind of failure; an answer whose `total` is larger than the rows it holds (cut by the API's page size) counts as incomplete, the same as no answer. A lookup that still fails does not fail the step: it records the day, the run warns, and the issues filed that day say `unavailable (lookup failed on <date>)` in the EPSS cell (finding F18). An ids file the script cannot read, or a policy file without the EPSS address (Req 7.13), is exit 2 and fails the step by name |
| Fill in | `rescan.yml`, step "fill in the EPSS and KEV cells of open cve issues (F18, F19; Req 6.3)"; [`open-cve-issues.sh`](../scripts/open-cve-issues.sh) `bodies`, `cmd/rescan-report --refresh` in [`triage/rescan`](../triage/rescan/) with the day's scores (`--epss`) and the ids the lookup asked for (`--asked`, the scan step's `cves.txt`), then `gh issue edit` for each issue whose body changed | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.3; findings F18 and F19. It runs after the dedup and before the reporter, so an issue filed today is first looked at tomorrow. The KEV cell of every open issue is rewritten from today's catalogue (`yes (listed <date>)` for a CVE listed after filing); an EPSS cell is rewritten only when it says `unavailable`, today's lookup answered and it asked for the issue's id. An answer says nothing about an id that was not sent, so an open issue whose finding was not in today's supported reports keeps its cell until its id is asked again, where it would otherwise turn into `n/a`. A failed read, a missing list of asked ids, a KEV file the reporter refuses or a failed edit fails this step by name; the reporter does not depend on it. Its count is printed by the summary step, in the list under "Daily rescan" |
| Dedup | `rescan.yml`, step "dedup, already-filed CVE issues (open or closed)"; [`open-cve-issues.sh`](../scripts/open-cve-issues.sh) `filed` | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.3, 6.65; the marker carries the scanner's id, a CVE or a GHSA advisory, never the title. Every cve issue counts, open or closed, read from every page of GitHub's plain list (finding F76): CVE-2026-100349 on kin-openapi in grafana, its issue closed and reported again on a day its reopen is held for missing evidence, is not filed a second time, and the next day its evidence counts the lifecycle reopens the closed issue (Req 6.57). A read that still fails after its retries fails this step by name and leaves no list, never an empty one, so no issue is filed that day |
| Issue set | `rescan.yml`, step "build issue set (tested reporter)"; `cmd/rescan-report` in [`triage/rescan`](../triage/rescan/), reading the supported reports only | [rescan CVE issues](user-manual.md#rescan-cve-issues) | Req 6.3, 6.49, 6.60, 6.75; Decision 7: the supported set only. A KEV file that cannot be read, or that parses without its list or with a `count` that differs from the list's length, ends the reporter with no issue printed (finding F19, F26); it once warned and filed issues saying "no". The releases in the row of affected images come from the day's enumeration (`--enumeration`, Req 6.75): one that cannot be read, or that lacks a scanned image, ends it the same way |
| Grype | `rescan.yml`, step "Grype second opinion on CRITICAL (convention; Req 9.11 to 9.13)" | [rescan CVE issues](user-manual.md#rescan-cve-issues) | A convention beside the declared consumers of Req 9.11 to 9.13: a second scanner's reading of what is about to be filed, never a gate |
| File | `rescan.yml`, step "file new-CVE issues (Req 6.3)"; [`file-cve-issues.sh`](../scripts/file-cve-issues.sh) | [rescan CVE issues](user-manual.md#rescan-cve-issues), [the four treatments](user-manual.md#clearing-a-red-gate--the-four-treatments) | Req 6.3, 6.75, 6.76; Decision 7: each body goes to `gh` as a file and names each repository once; an issue that is not opened is named by its finding's id, the others are still opened, the step is red, and a later rescan that still reports the finding files it (Req 6.65). The decision after it is Req 6.4, 6.5, 6.7 |

### The status issue and the page

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["Today's attested documents, the re-attestation record,<br/>reports, KEV feed and checks, from the graphs above"])
    TRI[/"triage: aperture, ceilings, kev_ceiling,<br/>support statement · Req 6.49"/]
    PG[/"release.page<br/>Req 6.61"/]
    PREV["Find the month's status issue by its markers,<br/>open and closed: current, rollover or none,<br/>and the earlier ones still open; read the last<br/>status from the status branch · Req 6.46, 6.67"]
    INACT["No inactive definition gained a digest<br/>or a tag since that status<br/>Req 1.15 · Decision 11"]
    CLK["The clocks over the supported set: first seen,<br/>decided, fixed, age against the ceilings;<br/>the page drawn from the same data<br/>Req 6.46, 6.47, 6.61 · Decision 7, 12"]
    PUB(["The month's issue, a bounded summary, edited in place, or on a rollover<br/>Catalogue status YYYY-MM created first, then the<br/>earlier ones commented on and closed (the legacy one<br/>retitled) · Req 6.47, 6.66"])
    COM(["Job commit the status data: the index, a file<br/>per definition and the day's evidence files, one commit<br/>per run on the status branch, where the next run reads<br/>the index and the files it names · Req 6.47, 6.67, 6.72"])
    PON{"Page on?"}
    UP["Upload the index page, a page per definition<br/>and the status data<br/>as a Pages artifact · Req 6.61 · Decision 12"]
    DEP["Job publish the catalogue page:<br/>deploy, then read the data back until its<br/>generated_at, to the second, is this run's<br/>Req 6.61, 6.62"]
    LIVE(["The catalogue page is live"])
    OFF(["No page; the run stays green"])
    NOSTAT(["No status and no page today,<br/>the missing input named · Req 6.46, 6.47"])
    NOLOOK(["The step fails by name; no status, no page<br/>and no check of the inactive definitions today;<br/>no second status issue is opened"])
    PFAIL(["The page job fails by name · Req 6.62"])
    GAIN(["The run fails, the definition<br/>and tag named · Req 1.15"])
    HELD(["The status still built; a digest whose re-attestation<br/>failed keeps its last published clocks, drawn<br/>not re-attested today, each held row marked since when<br/>and why; the run red by its name · Req 6.63"])
    IN --> PREV --> CLK --> PUB
    CLK --> COM
    PREV --> INACT
    TRI --> CLK
    CLK --> PON
    PG --> PON
    PON -->|yes| UP --> DEP --> LIVE
    PON -->|no| OFF
    PREV -.->|re-attestation did not run or was cancelled above| NOSTAT
    PREV -.->|the lookup fails or refuses, or the branch cannot be read| NOLOOK
    CLK -.->|an input missing, the re-attestation record<br/>or a file the last index names included| NOSTAT
    CLK -.->|a digest's re-attestation failed| HELD
    INACT -.->|a gain| GAIN
    DEP -.->|deploy fails, or old data still served| PFAIL
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Last status | `rescan.yml`, step "catalogue status, the previously published data (Req 6.46)"; [`status-issue.sh`](../scripts/status-issue.sh) with the run's UTC month (`date -u +%Y-%m`, read once per run); runs when re-attestation succeeded or failed (`if: always() && (steps.reattest.outcome == 'success' \|\| steps.reattest.outcome == 'failure')`, held by `lint-rescan-steps.sh`, finding F71), not when it did not run or was cancelled, which wrote no record | [the catalogue status issue](user-manual.md#the-catalogue-status-issue) | Req 6.46, 6.67: the step "catalogue status, the status branch fetched (Req 6.47, 6.79)" has fetched the status branch before the issue lifecycle was decided ([`status-branch.sh`](../scripts/status-branch.sh)); its files carry the fix dates forward, and `seen-versions.json` the versions each open issue's finding was reported on; a fetch that failed stops this step, and only the run that finds no branch reads the JSON block of the issue instead. One issue per UTC month (finding F72), found in GitHub's plain list of the issues, open and closed, read oldest first and page by page to its end, by the marker in its body and its month by a second marker; the title, the `status` label and GitHub's issue search play no part, and a pull request in the list never counts. The answer is `current N`, `rollover M` (the latest earlier month's issue, else the legacy #151) or `none`, then `close K` for each other marked issue still open and `legacy K` for each legacy issue among them. A lookup that still fails after its retries, or whose body file cannot be written, fails this step by name and is never read as "no status issue yet", so no second status issue is opened; it refuses by name more than one legacy issue, a month marker that is not `YYYY-MM`, two issues naming one month (`#170, #172 both name 2026-12`), a month later than the run's, and the month's issue closed. The inactive definitions' check and the clocks run only when this step succeeded |
| Inactive definitions | `rescan.yml`, step "no inactive definition gained a digest or a tag (Req 1.15)"; [`check-inactive-digests.sh`](../scripts/check-inactive-digests.sh) | [deactivate a definition](user-manual.md#deactivate-a-definition) | Req 1.15; Decision 11, review D7: the detective half, `build.yml` holds the preventive one |
| The clocks | `rescan.yml`, step "catalogue status, the clocks over the supported set (Req 6.46)"; `cmd/rescan-status` in [`triage/rescan`](../triage/rescan/); it needs the KEV file, the revocation record, the admission proof, the expiry report and the re-attestation record (`--reattest-record "$OUT/reattest.jsonl"`, refused by name when missing or empty, rule R6 of `lint-rescan-reads.sh`), and adds the provenance line when one was measured | [the catalogue status issue](user-manual.md#the-catalogue-status-issue), [the catalogue page](user-manual.md#the-catalogue-page) | Req 6.46, 6.47, 6.49, 6.61, 6.63, 6.64, 6.66, 6.68, and the provenance line of Req 2.29, 2.30; Decision 7, 12. Each digest's attestation word is read from its own line of the record, a digest with no line refused by name (finding F69); a digest whose re-attestation failed has its document not read, its findings keep their last published clocks and its repository writes no fix date that day, while the status is built for every definition (finding F71; example: valkey@sha256:1a2b... failed with `compile` reads `not re-attested today (compile)` on its card). A digest the re-attestation skipped, not scanned completely, is held the same way since batch 2's pull request D (finding F69, Req 6.64 as amended 2026-12-06): the arm64 scan of grafana@sha256:9f8e... fails, its card reads `attested earlier, not re-checked today`, and a HIGH of its amd64 report decided not affected on 2026-11-05 keeps that decision and both dates, where it read undecided before. A correction and the claims before it are not a row's decision; first seen still counts them (finding F23). It takes `--month`; on a rollover also `--rollover`, which drops the previous status's fixed rows so the month starts from its open findings, and `--previous-issue M`, which puts #M with the previous status's month in front of the line of earlier months ("Earlier months: #479 (2026-12), #151"), carried through the month in the index as `earlier_issues` beside `previous_issue` (Req 6.66). It reads the last status from the files of the status branch (`--previous-dir`), refusing by name one the index names that is missing or does not parse (Req 6.67), and writes the index and a file per definition (`--out-dir`), the pages (`--out-site`) and the issue's summary, at most `triage.status_issue_findings` undecided findings (Req 6.66). It takes `--removed`, the file the step writes with `removed_unpublished .`: the open rows of a repository on the removed list that no current definition publishes to read `removed`, in their repository's own file of the status data, count in none of the numbers and stay behind at the rollover (Req 6.68; drill-app's CVE-2025-30204 would have counted as over ceiling from 2027-01-17 on) |
| Commit the data | `rescan.yml`, step "upload the status data (Req 6.47)", the `catalogue-status` artifact; the job "commit the status data", step "commit to the status branch (Req 6.47, 6.67)"; [`status-branch.sh`](../scripts/status-branch.sh) | [where the status data is](user-manual.md#status-data) | Req 6.47, 6.67, 6.72; Decision 12. The evidence files of the day's closes and reopens go in the same commit, whose id the job hands to the job "apply the issue closes and reopens". One commit per run on the branch `triage.status_branch` names, whose history is the record; never forced, never `main`, nothing pushed when a file the index names is missing. That job alone reads the deploy key that pushes, no job holds `contents: write` (Req 6.71), and it runs once the status was built, whatever else failed (rule R6 of `lint-rescan-reads.sh`) |
| Publish | `rescan.yml`, step "catalogue status, published to the status issue (Req 6.47)", run only when the status branch was found, since until then the issue holds the only copy of the clocks; [`status-publish.sh`](../scripts/status-publish.sh), the step's one command, handed the lookup's whole answer (`answer.txt`), the new body, the month and the previous body | [the catalogue status issue](user-manual.md#the-catalogue-status-issue) | Req 6.47, 6.66, 6.67; finding F72, review of PR B findings 1 to 3. `current`: `gh issue edit N`. `rollover` and `none`: `gh issue create --title "Catalogue status <month>" --label status` first; only after it succeeded each earlier issue still open gets the comment "Closed at the monthly rollover; continued in #NEW", the legacy issue the title "Catalogue status (legacy, to YYYY-MM-DD)", and is closed. The legacy issue is the rolled-over issue whose body has no month marker, or one the lookup names in a `legacy K` line, so a retitle that failed yesterday is done today (`current 477`, `close 151`, `legacy 151`). A failed create changes nothing and the next run rolls over again; a failed comment, retitle or close fails the step by name, and the next run closes the issue left open. The order is tested with a stub `gh` (`status-publish_test.sh`); rule R6 of `lint-rescan-reads.sh` holds that the step runs exactly that command and no `gh` call of its own. One rescan at a time: the workflow's concurrency group `rescan` (`cancel-in-progress: false`, held by `lint-rescan-steps.sh`), so a dispatch at a month start waits for the scheduled run instead of opening the month's issue a second time |
| Page | `rescan.yml`, step "upload the catalogue page (Req 6.61)"; the job "publish the catalogue page", steps "deploy the catalogue page (Req 6.61)" and "the served status data is this run's (Req 6.62)" | [the catalogue page](user-manual.md#the-catalogue-page) | Req 6.61, 6.62; Decision 12: an index page, a page per definition and the status data beside them, an artifact, never a commit, and that job alone holds `pages: write`. The read-back compares the served `index.json`'s `generated_at`, the time of the status build as a UTC timestamp to the second, so a second run of the same day cannot pass on the earlier run's page. The artifact is named by the attempt and the page job takes the name from the rescan job's output, so a re-run publishes too |

## Posture: rulesets, reporting, revocations

This lane keeps the catalogue's trust statement, [SECURITY.md](../SECURITY.md), true after it was written. Three promises in it can quietly stop being kept: the ruleset on `main` can be changed in GitHub's settings, private vulnerability reporting can be switched off, and a revoked digest can still sit under a tag. So the daily rescan checks all three in one step, "posture invariants", the last check before the summary; it runs whatever failed above it, so a governance failure never keeps the day's issues and status from going out (Decision 6, review disposition D1). Its reads are anonymous, with no token, so it sees what any consumer sees. The revocation record itself is written by hand when the owner revokes a digest, and `validate` checks its shape on every pull request. The lane produces summary lines, entries in the status issue, and a failed run naming each promise not kept. It reads no value from `catalogue-policy.yaml`, so its graphs have no slanted boxes; its inputs are records committed in the repository, drawn as rounded boxes. Why this lane exists: Decision 10.

### Rulesets and private reporting

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["The daily rescan, 06:17 UTC or dispatched;<br/>this step runs last before the summary,<br/>whatever failed above"])
    RS(["The committed ruleset export<br/>.github/rulesets/main_sec.json · Req 9.8"])
    REP["Read whether private vulnerability<br/>reporting is on, anonymously;<br/>a rate-limited read waits for the reset<br/>Req 9.2, 9.3 · Decision 10"]
    ON{"Enabled?"}
    LIVE["Read the live rulesets, anonymously;<br/>a rate-limited read waits for the reset;<br/>match each committed one by name<br/>Req 9.9 · Decision 10"]
    CMP["Compare name, target, enforcement,<br/>conditions and rules, in both directions;<br/>bypass actors left out, anonymous reads<br/>withhold them · Req 9.9 · Decision 10"]
    DIFF{"A difference, a committed ruleset<br/>with no live one, or an active live<br/>branch ruleset not committed?"}
    DIS(["The run fails: reporting disabled<br/>or unreadable, named · Req 9.3"])
    RED(["The run fails, each ruleset<br/>failure named · Req 9.9"])
    OK(["Summary: reporting enabled, n rulesets<br/>compared, 0 differences, 0 live-only;<br/>the step passes when both hold"])
    IN --> REP & LIVE
    REP --> ON
    RS --> CMP
    LIVE --> CMP --> DIFF
    ON -->|yes| OK
    DIFF -->|no| OK
    ON -.->|no| DIS
    REP -.->|unreadable, or still rate limited| DIS
    LIVE -.->|unreadable, or still rate limited| RED
    DIFF -.->|yes| RED
```

The two reads do not depend on each other: a failed or disabled first read does not stop the second, and the step names every failure of the day. A rate-limited read waits for the reset GitHub names (at most 3900 seconds, twice per read) and is made again, still anonymously; a read that stays limited, or fails for any other reason, fails the run, named "unreadable".

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The trigger | [`rescan.yml`](../.github/workflows/rescan.yml), step "posture invariants (Req 9.3, 9.7, 9.9)", `if: always()` | [the daily rescan and triage](#the-daily-rescan-and-triage) | Decision 6, the D1 correction: placed last so it never starves the issues and status |
| The committed export | [`.github/rulesets/main_sec.json`](../.github/rulesets/main_sec.json), GitHub's own export format; held to the `governance:` declaration of [`catalogue-policy.yaml`](../catalogue-policy.yaml) (the eight required checks, each a job name in a workflow, the seven rule types, the strict up-to-date setting and `dismiss_stale_reviews_on_push`) by [`validate.yml`](../.github/workflows/validate.yml), step "ruleset export keeps the declared gates (Req 9.8)", [`lint-governance-policy.sh`](../scripts/lint-governance-policy.sh); this step's daily comparison keeps the live ruleset equal to the export. Example: deleting `build gate` from `main_sec.json` turns validate red with `main_sec.json does not require "build gate"` | [branch protection](user-manual.md#branch-protection) | Req 9.8; Decision 10; finding F32 |
| Private reporting | the same step; [`check-governance.sh`](../scripts/check-governance.sh), the read of `private-vulnerability-reporting` | [SECURITY.md, reporting a vulnerability](../SECURITY.md#reporting-a-vulnerability) | Req 9.2, 9.3; Decision 10 |
| Live rulesets and the comparison | the same step and script, the reads of `rulesets` and of each matched ruleset by id; its tests: [`validate.yml`](../.github/workflows/validate.yml), step "check-governance unit tests (Req 9.3, 9.9)" | [branch protection](user-manual.md#branch-protection), [SECURITY.md, governance](../SECURITY.md#governance-one-maintainer-the-bypass-kept-in-force) | Req 9.9; Decision 10: bypass actors are carried by the export and stated in SECURITY.md instead |
| The rate-limit wait | the same script, `DHC_GOVERNANCE_MAX_WAIT` (3900 seconds by default) | [branch protection](user-manual.md#branch-protection) | Req 9.9 says "through anonymous reads", so the token is not used as a fallback; on such a day the rescan can take about an hour longer |
| The summary line | `rescan.yml`, step "summary", the line "governance:" | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.3, 9.9 |

### A revocation, by hand

A revocation is the owner's decision that a published digest must not be pulled any more. The registry (GHCR) has no way to delete one tag: a tag goes either with its whole package version or when another image is pushed under it. So there are two moves, and both end in one entry in [`triage/revocations.yaml`](../triage/revocations.yaml).

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    DEC(["The owner decides a published digest<br/>must not be pulled · register row M14"])
    CAN{"Can a fixed definition ship?"}
    MA["Move A: fix the definition by pull request;<br/>the release moves its three tags<br/>to the new digest · Req 2.7 to 2.9"]
    MB["Move B1: the owner deletes<br/>the package version, and every<br/>tag on it goes too · Req 9.5 · Decision 10"]
    ADV["Draft the advisory, a GitHub repository<br/>security advisory · Req 9.4 · Decision 10"]
    ENT["Add one entry by pull request: replaced,<br/>or withdrawn with the move taken;<br/>nothing is ever removed · Req 9.5 · Decision 10"]
    SCH["validate: the record fits its schema<br/>Req 9.6"]
    DONE(["Entry merged, advisory published;<br/>the daily rescan checks it from now on"])
    SFAIL(["validate fails, naming the entry and the field<br/>Req 9.6"])
    DEC --> CAN
    CAN -->|yes| MA --> ADV
    CAN -->|no| MB --> ADV
    ADV --> ENT --> SCH --> DONE
    SCH -.->|does not fit| SFAIL
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The decision | by hand, the owner | [revoke a digest](user-manual.md#revoke-a-digest), [what GHCR can and cannot do](user-manual.md#what-ghcr-can-and-cannot-do) | Req 9.5; the manual-controls register in [CONVENTIONS.md](CONVENTIONS.md), row M14 |
| Move A | the [release](#the-release): `build.yml`, step "apply definition-derived tags (Req 2.7, 2.9)" | [move A](user-manual.md#move-a-replacement-through-the-release-path) | Req 2.7 to 2.9: the revoked digest is left untagged, which is frozen (Req 2.11) |
| Move B1 | by hand: `gh api -X DELETE` on the package version; GitHub refuses it for a public version past 5,000 downloads | [move B](user-manual.md#move-b-withdrawal-nothing-replaces-it) | Req 9.5; Decision 10. Move B2, parking the tags on a signed "tombstone" image, is described in the manual and not built |
| The advisory | by hand, on the repository's Security tab | [then, whichever move](user-manual.md#then-whichever-move), [SECURITY.md, advisories](../SECURITY.md#advisories) | Req 9.4; Decision 10 |
| The entry | a pull request to `triage/revocations.yaml` | [SECURITY.md, revocation](../SECURITY.md#revocation) | Req 9.5; Decision 10: the record drives the mechanics, so the runbook stays short |
| The schema | `validate.yml`, step "revocation record (Req 9.6)": `yamale` against [`revocations.schema.yaml`](../triage/revocations.schema.yaml) | [then, whichever move](user-manual.md#then-whichever-move) | Req 9.6 |

### The daily revocation check

The rescan reads the record twice. The invariants step reads it into the list the status issue shows, and ignores the verdict there; the posture step, last, reads it again and gives the verdict, so a revocation that was only half done fails the run after the day's issues and status are out, not instead of them.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    REC(["The merged record<br/>triage/revocations.yaml · Req 9.5"])
    ENUM(["Today's enumeration: every catalogue tag,<br/>its digest and platform manifests · Req 2.22"])
    READ["invariants step: read the record<br/>into the status list, verdict ignored<br/>Req 9.5 · Decision 10"]
    LIST(["The status data lists every entry,<br/>the status issue the newest<br/>Req 6.46"])
    HAS{"Enumeration present?"}
    VERD["posture step: match every recorded digest<br/>against each tag's index and platform manifests<br/>Req 9.7 · Decision 10"]
    REF{"A tag still on a revoked digest?"}
    OK(["Summary: n recorded,<br/>0 still referenced"])
    TAGRED(["The run fails, one line per tag: the digest,<br/>the platform, the date, the advisory · Req 9.7"])
    NOENUM(["The run fails by name:<br/>the verdict not asserted today · Req 9.7"])
    UNREAD(["Record unreadable or no list:<br/>the run fails by name"])
    ENUM --> READ --> LIST
    REC --> READ
    ENUM --> HAS
    HAS -->|yes| VERD --> REF
    REC --> VERD
    REF -->|no| OK
    REF -.->|yes| TAGRED
    HAS -.->|no| NOENUM
    VERD -.-> UNREAD
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The enumeration | `rescan.yml`, step "enumerate the catalogue (Req 2.22)" | [scan, attest, and the issue lifecycle](#scan-attest-and-the-issue-lifecycle) | Req 2.22; Decision 6 |
| The status list | `rescan.yml`, step "invariants (Req 2.21, 2.24, 6.44, 6.51)", [`check-revocations.sh`](../scripts/check-revocations.sh) with `\|\| true`; then step "catalogue status, the clocks over the supported set (Req 6.46)", which publishes no status when the list is missing | [the catalogue status issue](user-manual.md#the-catalogue-status-issue) | Req 9.5, 6.46; Decision 10 |
| The verdict | `rescan.yml`, step "posture invariants (Req 9.3, 9.7, 9.9)", `check-revocations.sh` again; its tests: `validate.yml`, step "check-revocations unit tests (Req 9.5 to 9.7)" | [revoke a digest](user-manual.md#revoke-a-digest) | Req 9.7; Decision 10, as built: in the posture step rather than the invariants step |
| The summary line | `rescan.yml`, step "summary", the line "revocations:" | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.7 |

## The consumer

This lane is what a person who pulls an image gets to check it with, and the daily proof that those checks still work. It has two outputs, both rendered from one place, the `verification` section of `catalogue-policy.yaml`: a verification recipe (a short list of shell commands) in the [README](../README.md#verify-an-image) and the [manual](user-manual.md#verify-what-you-pull), and a Kyverno admission policy (a rule a Kubernetes cluster applies before it runs a Pod) in [`policies/verify-catalogue-images.yaml`](../policies/verify-catalogue-images.yaml). A person triggers the rendering by editing the policy file; `validate` holds the outputs equal to it on every pull request. The consumer then runs the recipe by hand, or installs the policy in a cluster; nothing in this repository installs it in one. Once a day the rescan does both itself, against the live registry, and fails by name when either no longer holds. The provenance half of the consumer side is drawn in [SLSA provenance, for a consumer](#for-a-consumer) and is not repeated here. Why the recipe and the policy are rendered rather than written: Decision 6. Why the recipe is run every day: Decision 10.

### What a consumer is given

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    VER[/"verification: registry, issuer,<br/>the two roles and their identities,<br/>what is required from whom · Req 2.23, 7.7"/]
    CON[/"consumers.list, triage.aperture<br/>one authoritative consumer · Req 9.11, 6.49"/]
    PRV[/"release.provenance, verification.provenance<br/>drawn in the SLSA provenance lane · Req 2.28, 2.30"/]
    IN(["A person edits catalogue-policy.yaml<br/>and runs the renderer"])
    REN["render-verification.sh: render every<br/>artifact from the one file · Req 7.8 · Decision 6"]
    POL(["The admission policy: signature and SPDX SBOM<br/>from the release workflow, OpenVEX<br/>from it or the rescan workflow · Req 2.23"])
    REG(["The chart gate's registry rule,<br/>the same namespace · Req 4.6 · Decision 11"])
    SNIP(["The recipe between the markers<br/>in README.md and the manual · Req 2.25"])
    PR(["Every pull request"])
    DRIFT["validate: re-render and compare<br/>with the committed copies · Req 7.9 · Decision 6"]
    REF(["Refused by name, nothing written"])
    DFAIL(["validate fails, naming each artifact<br/>that differs · Req 7.9"])
    IN --> REN
    VER & CON & PRV --> REN
    REN --> POL & REG & SNIP
    PR --> DRIFT
    REN -.->|not exactly one authoritative consumer,<br/>no aperture, an incomplete provenance declaration| REF
    DRIFT -.->|a hand edit, or a value changed<br/>without re-rendering| DFAIL
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The declared values | [`catalogue-policy.yaml`](../catalogue-policy.yaml), sections `verification` and `consumers`, and `triage.aperture` | [SECURITY.md, the promise](../SECURITY.md#the-promise) | Req 2.23, 7.7, 9.11; Decision 6 |
| Render | [`render-verification.sh`](../scripts/render-verification.sh), run by whoever edits the values; it refuses before writing anything | [verify what you pull](user-manual.md#verify-what-you-pull), [policies](user-manual.md#policies) | Req 7.8; Decision 6: rendered, so the instructions cannot drift from the policy |
| The admission policy | [`policies/verify-catalogue-images.yaml`](../policies/verify-catalogue-images.yaml), an `ImageValidatingPolicy` since task 22.6: one keyless attestor per role, each naming the log's address; the signature and each required attestation demanded of every image in containers, init containers and ephemeral containers; the OpenVEX from either role, both attestors in one call | [verify what you pull](user-manual.md#verify-what-you-pull) | Req 2.23; Decision 6. The provenance rule is added only under `required` ([SLSA provenance, for a consumer](#for-a-consumer)) |
| The registry rule | [`policies/restrict-registries.yaml`](../policies/restrict-registries.yaml), rendered by the same script for the [pull-request gate](user-manual.md#part-ii-the-pipeline) | [policies](user-manual.md#policies) | Req 4.6; Decision 11 (task 14.1): one namespace for both policies |
| The recipe | the fenced block between `render-verification:begin` and `render-verification:end` in [README.md](../README.md#verify-an-image) and [the manual](user-manual.md#verify-what-you-pull) | [verify an image](../README.md#verify-an-image) | Req 2.25; Decision 6 |
| The drift check | [`validate.yml`](../.github/workflows/validate.yml), step "verification renderings drift check (Req 7.8, 7.9)": `render-verification.sh --check`; its tests: step "render-verification unit tests (Req 7.8, 7.9)" | [validate, the lint battery](user-manual.md#validate--the-lint-battery) | Req 7.9; Decision 6 |

### Two ways to verify

The recipe asks the same questions as the policy, one command at a time, and adds the scans. It is meant to be saved as a file and run with `bash`. Each `cosign` command checks two things: that the issuer is GitHub's, and that the signing identity is exactly the named workflow file on `main`.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    REF(["A catalogue tag or digest"])
    HOW{"By hand, or in a cluster?"}
    SIG["cosign verify: signed by build.yml on main<br/>Req 2.23, 2.25 · Decision 6"]
    SBOM["cosign verify-attestation: the SPDX SBOM,<br/>from build.yml · Req 2.25"]
    VEX["The OpenVEX document from build.yml,<br/>else from rescan.yml, saved as openvex.json<br/>Req 2.25, 6.44 · ADR 0004"]
    TRV["trivy with openvex.json, the declared aperture:<br/>the authoritative consumer · Req 9.11 · Decision 10"]
    GRY["grype with openvex.json:<br/>a declared consumer, informational · Req 9.11"]
    BK["docker buildx imagetools inspect:<br/>BuildKit provenance, read only,<br/>no policy verifies it · Req 2.25"]
    PROV["The SLSA provenance step, drawn in<br/>SLSA provenance, for a consumer<br/>Req 2.25 · Decision 15"]
    DONE(["Verified: the findings left after the<br/>published statements, read beside them"])
    KYV["Kyverno, the published policy installed<br/>by the consumer: signature, SPDX SBOM, OpenVEX<br/>from the declared identities · Req 2.23"]
    RUN(["The Pod runs"])
    STOP(["A command fails: do not trust this digest"])
    DENY(["The Pod is refused"])
    REF --> HOW
    HOW -->|by hand| SIG --> SBOM --> VEX --> TRV --> GRY --> BK --> PROV --> DONE
    HOW -->|in a cluster| KYV -->|all present| RUN
    SIG -.->|another signer, or none| STOP
    SBOM -.->|missing, or another signer| STOP
    VEX -.->|neither role signed one| STOP
    KYV -.->|any one missing or from another identity| DENY
```

The scanners do not decide trust: `trivy` and `grype` exit 0 with findings, and a statement suppresses a finding only when it says `not_affected` or `fixed`. What a signature means and does not mean: [SECURITY.md](../SECURITY.md#what-a-signature-attests-and-what-it-does-not).

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| Signature, SBOM | the recipe, its first two commands | [verify what you pull](user-manual.md#verify-what-you-pull) | Req 2.23, 2.25; Decision 6. The SBOM command pipes `cosign verify-attestation` into `jq`, and the recipe, as [`render-verification.sh`](../scripts/render-verification.sh) writes it, opens with `set -euo pipefail`, so a failed SBOM check fails the recipe for a person running it |
| OpenVEX | the recipe, the braced command: the releaser first, the re-attester when that fails; the braces keep `\|\|` from swallowing the pipe (found by the smoke test's first run, 2026-09-08); the recipe opens with `set -euo pipefail`, so a check that fails under both roles fails the recipe | [what VEX means for you](user-manual.md#what-vex-means-for-you) | Req 2.25, 6.44; ADR 0004: exactly one OpenVEX attestation per digest, whichever role signed it |
| The scans | the recipe, one line per entry of `consumers.list`, the authoritative one first; on the trivy line `--severity` is `triage.aperture`, the grype line has no `--severity` and shows every severity | [what VEX means for you](user-manual.md#what-vex-means-for-you) | Req 9.11; Decision 10 |
| BuildKit provenance | the recipe, the line after the scans | [verify what you pull](user-manual.md#verify-what-you-pull) | Req 2.25: supplementary detail, stated as such |
| Provenance | the recipe, its last step, present while `release.provenance` is not `off`; for a digest that carries no signed provenance the recipe stops at this step, after everything before it has run | [SLSA provenance, for a consumer](#for-a-consumer) | Req 2.25; Decision 15, [ADR 0005](decisions/0005-slsa-provenance-verifier.md) |
| Kyverno | [`policies/verify-catalogue-images.yaml`](../policies/verify-catalogue-images.yaml) in the consumer's cluster; this repository applies it only through the CLI, below | [verify what you pull](user-manual.md#verify-what-you-pull) | Req 2.23; Decision 6 |

### Held true every day

Both ways are run by the [daily rescan](#the-daily-rescan-and-triage) against the live registry. One thing a consumer would not have: the job is logged in to ghcr.io with the workflow's token (`rescan.yml`, step "log in to ghcr.io"), so its pulls and reads are not anonymous. Each of the two checks below fails the run by name and does not stop the other. The first applies the policy the way a cluster would.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["The daily rescan: today's enumeration<br/>of every tag and digest · Req 2.22"])
    CTRL[/"verification.control<br/>an unsigned digest that must be refused · Req 2.24"/]
    ADM["kyverno apply with the rendered policy,<br/>one call per tag-referenced digest<br/>and one for the control · Req 2.24 · Decision 6"]
    AV{"Every digest admitted,<br/>the control refused?"}
    COS["A cosign second opinion on each refused<br/>digest and its platform manifests, to name why<br/>Req 2.24"]
    OK(["The step's log: n admitted, control refused;<br/>the verdicts reach the status and the page"])
    RED(["The run fails, naming each digest<br/>and the reason"])
    REFU(["Refused by name: no enumeration,<br/>or no control declared"])
    IN --> ADM
    CTRL --> ADM --> AV
    AV -->|yes| OK
    AV -.->|a digest refused| COS -.-> RED
    AV -.->|the control admitted| RED
    ADM -.->|kyverno could not verify:<br/>not verified is not admitted| RED
    ADM -.->|an input missing| REFU
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The admission proof | [`rescan.yml`](../.github/workflows/rescan.yml), step "invariants (Req 2.21, 2.24, 6.44, 6.51)", run when the scan step succeeded; [`verify-catalogue.sh`](../scripts/verify-catalogue.sh), the verdicts in `verify-catalogue.json`; its tests: [`validate.yml`](../.github/workflows/validate.yml), step "admission proof unit tests (Req 2.24)" | [the catalogue page](user-manual.md#the-catalogue-page), [SECURITY.md, the promise](../SECURITY.md#the-promise) | Req 2.24; Decision 6: one `kyverno apply` per digest, because a batch verdict was measured wrong on 2026-09-03 |
| The control | `catalogue-policy.yaml`, `verification.control` | [verify what you pull](user-manual.md#verify-what-you-pull) | Req 2.24: a policy that admits everything looks like one that works, until the control gets through |

The second runs the README recipe's commands as published: each step in its own plain `bash -c` shell that starts with the recipe's opening `set -euo pipefail` line and its assignments, `REF` set to the smoke digest. The script adds no shell option of its own. A recipe that does not open with `set -euo pipefail` fails the run by name, and so does one that holds more than one `set` line.

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 340}}}%%
flowchart TB
    IN(["The daily rescan: today's enumeration · Req 2.22"])
    CON[/"consumers.list<br/>trivy authoritative, grype · Req 9.11"/]
    PICK["Pick the first supported full-release tag<br/>in the enumeration, as a digest · Req 9.13"]
    RUN["Extract the README recipe, set REF<br/>to that digest, run each step as published,<br/>in a scratch directory<br/>Req 9.13 · Decision 10"]
    SUP["Count each not_affected or fixed statement<br/>in the authoritative consumer, matched to<br/>its finding as OpenVEX matches: suppressed,<br/>nothing to suppress, or missing · Req 9.13"]
    OCI["Trivy reading the attestation itself, --vex oci:<br/>at least the same suppressions · Req 6.44 · ADR 0004"]
    OTH(["Each other consumer's result in the<br/>portability block; a divergence fails the run<br/>only under consumers.gating<br/>Req 9.12, 9.13 · Decision 10"])
    OK(["Summary: the smoke line, each step<br/>with its result, the three counts"])
    RED(["The run fails, naming the step<br/>or the statement"])
    IN --> PICK --> RUN --> SUP --> OCI --> OK
    CON --> SUP
    SUP --> OTH
    PICK -.->|no supported full-release digest| RED
    RUN -.->|any step exits non-zero,<br/>the grype line included| RED
    RUN -.->|the recipe does not open<br/>with set -euo pipefail| RED
    RUN -.->|the recipe holds more<br/>than one set line| RED
    SUP -.->|a statement missing,<br/>or the consumer could not run| RED
    OCI -.->|fewer suppressions| RED
    OTH -.->|no block written, or a divergence<br/>under consumers.gating| RED
```

| Step | Runs in | Explained in | Rests on |
|---|---|---|---|
| The smoke test | `rescan.yml`, step "consumer smoke test (Req 9.13)", run when the enumeration succeeded; [`consumer-smoke.sh`](../scripts/consumer-smoke.sh); its tests: `validate.yml`, step "consumer-smoke unit tests (Req 9.13)" | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.13; Decision 10: the README section becomes a tested contract. It reads the README's copy; the drift check keeps the manual's equal |
| The suppression count | the same script: a statement is matched to a Trivy finding by OpenVEX's own rule (go-vex v0.2.9 `PurlMatches`): type, namespace and name equal, a version compared only when the statement names one (Trivy's leading `v` ignored), every qualifier of the statement on the finding; the newest matching statement decides, so a corrected claim is not expected to suppress | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.13; the owner's decision of 2026-12-02 (A): the versionless statement on CVE-2026-100349 about `pkg:golang/github.com/getkin/kin-openapi` matches the finding at `@v0.133.0`. Until then the test used the exact key `vex-consumer.sh` builds for comparing scanners, version included, so no statement matched and missing could not fire |
| The `--vex oci` check | the same script, only when Trivy is the authoritative consumer; more suppressions through the attestation are reported, not failed | [reading job summaries](user-manual.md#reading-job-summaries) | ADR 0004; Req 6.44 |
| The other consumers | the same script, then [`vex-portability.sh`](../scripts/vex-portability.sh), its exit read: 0 a block, 1 a divergence under `consumers.gating`, anything else no block | [what VEX means for you](user-manual.md#what-vex-means-for-you) | Req 9.12, 9.13; Decision 10: informational while `consumers.gating` is false. Since finding F34 (2026-12-02) a divergence under `consumers.gating: true` fails the run, each one named as `::error::consumer-smoke: VEX portability (consumers.gating true): <label>: <CVE> (<package>) suppressed by trivy is reported by grype (consumers.gating is true)`, and a block not written fails it whatever the switch says, as `::error::consumer-smoke: no VEX portability block written: vex-portability.sh exited 2 (Req 9.12, 9.13)`. Before, the exit was discarded (`|| true`) |
| The summary | `rescan.yml`, step "summary", the line "consumer smoke test:" and the smoke block | [reading job summaries](user-manual.md#reading-job-summaries) | Req 9.13 |
