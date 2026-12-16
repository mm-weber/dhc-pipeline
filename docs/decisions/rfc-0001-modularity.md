# RFC 0001: Modules inside one repository

Date: 2026-12-03 · Status: **proposed: an RFC for discussion, not decided** · Requirements: none yet (a step taken from this RFC gets its own conductor track with EARS criteria) · Measured at commit 7c6024e (#471)

## Context

**The question.** The owner asked how tightly the parts of this repository
hang together, and whether it should become modules, or several repositories,
so that one change stops touching many files.

**What was measured.** Every number below was counted in this worktree at
7c6024e, with a small script over the files and over `git log` (237 commits on
`main`, squash merges, so one commit is one pull request). Each number is
marked:

- **measured**: counted, the method is given in the same row;
- **inferred**: a reading of the counts or of a file, not a count.

**What was not measured.** Review time, CI minutes per change, and how a
reader finds their way: none of them is recorded in the repository.

## Today

**In short.** The code is loosely coupled. The cost sits in three other
places: the shell inside two workflows, documents that repeat what scripts and
workflows say, and status written in four to five files at once.

### Coupling in code

| What | Count | Kind | How counted |
|---|---|---|---|
| Script calls another script | 51 caller to callee pairs, no cycles | measured | a non-comment line in `scripts/<a>.sh` names `<dir>/<b>` or sources `<b>`; test suites left out |
| Shared library `scripts/definition-lib.sh` | 22 callers | measured | same method |
| Shared library `scripts/triage-policy.sh` | 7 callers (`check-exceptions`, `consumer-smoke`, `lint-accepted-risk`, `portability-step`, `scan-image`, `vex-consumer`, `vex-portability`) | measured | same method |
| Readers of `catalogue-policy.yaml` | 30 files: 26 scripts and 4 workflows (`build`, `e2e`, `rescan`, `validate`) | measured | the file name appears in the file |
| Go modules | 2, already separate: `test/go.mod` (go 1.26.0) and `triage/rescan/go.mod` (go 1.25.7) | measured | `find -name go.mod` |

**Reading (inferred).** Scripts talk through two small libraries and one policy
file. That is the shape modules would have anyway; nothing here needs untangling.

### Coupling in workflows

| What | Count | Kind |
|---|---|---|
| Shell inside `run:` blocks of `build.yml` | 807 lines in 26 steps (829 lines counting blank lines in the YAML block) | measured, from the parsed YAML |
| Shell inside `run:` blocks of `rescan.yml` | 781 lines in 33 steps (810 with blanks) | measured |
| Largest single steps | `build.yml` step `trivy` 214 lines, `govulncheck` 144; `rescan.yml` step `scan` 123, the summary step 89 | measured |
| Lints that read the workflow text | 7: `lint-pins`, `lint-release-steps`, `lint-rescan-steps`, `lint-rescan-reads`, `lint-workflow-policy`, `lint-governance-policy`, `lint-time` | measured (the workflow path appears in their code) |
| Lints that find a step by its name | 1: `lint-release-steps.sh:156` looks for the step whose name starts with "apply definition-derived tags" | measured |
| Lints that find a step by its id | the rest: `relscan`, `scan`, `issues_map`, `dedup`, `status_previous` | measured |
| Lints that read the shell inside a step | `lint-rescan-reads.sh` reads the commands in step `scan` as text (for example that `compile-vex.sh` is called as `if ! ... "$definition" "$digest"`) | measured, by reading the script |

**Reading (inferred).** The step ids are already a good contract. The weak spot
is that 1,588 lines of shell live where no `_test.sh` suite reaches them, so a
lint has to read that shell as text to hold a rule a test could hold directly.

### Coupling in documents

| What | Count | Kind |
|---|---|---|
| Lints that read documents | 6: `lint-conventions` (CONVENTIONS.md), `lint-live-evidence` (live-evidence.md, requirements.md), `lint-log-anchors` (triage/LOG.md), `lint-trust-table` (the manual's trust table), `render-verification` (README and manual block), `check-pr-body` (the PR body) | measured; with the 7 workflow readers above, 13 lints read text written for people |
| A script message quoted in documents | `lint-pins.sh:894` prints "<entry> is not an alpine repository (CONVENTIONS alpine-only, ADR 0001)"; the same words sit in `docs/CONVENTIONS.md:350`, `:361` and `docs/user-manual.md:2942` | measured |
| Requirement citations ("Req 1.2") | 504 in scripts (test suites left out), 368 in workflows | measured |
| Workflow steps whose name carries a "Req" | 121 of 218 steps | measured |
| Review finding ids ("F28") in workflows | 144 | measured |
| Required check names | written in `.github/rulesets/main_sec.json`, `catalogue-policy.yaml:387` (`governance.required_checks`) and the workflow job names, which `lint-governance-policy.sh` holds together; also in `SECURITY.md:182`, `docs/lanes.md:168` and `docs/user-manual.md:2569`, which no lint reads | measured |
| One status fact in many places | the valkey compat `review_by` 2026-12-24 is set in `chart/valkey/chart.yaml:55` and restated in `chart/valkey/README.md:133`, `docs/live-evidence.md:279`, `docs/user-manual.md:1943` and `tasks/todo.md:394` | measured |

### Change cost

| What | Count | Kind |
|---|---|---|
| Code commits that also change Markdown | 57 of 72 (79%); a code commit changes a `scripts/*.sh`, a workflow or a `.go` file | measured |
| ... since 2026-11-15 | 26 of 26 | measured |
| `docs/user-manual.md` changed with `validate.yml` | 26 of 31 commits | measured |
| ... with `rescan.yml` | 22 of 24 | measured |
| ... with `build.yml` | 11 of 12 | measured |
| Status files changed per commit | `tasks/todo.md` 96 commits, `.specs/dhc-catalogue-mvp/tasks.md` 70, `conductor/index.md` 44, `conductor/tracks.md` 43, a track `plan.md` 73 | measured |
| Status files changed together | any two of the four: 37 to 61 commits; a track plan with `tasks/todo.md`: 55 of 73 | measured |
| Largest files | `docs/user-manual.md` 3,203 lines, `.specs/dhc-catalogue-mvp/design.md` 2,336, `build.yml` 1,430, `scripts/lint-pins.sh` 1,420, `rescan.yml` 1,333, `docs/lanes.md` 1,235 | measured |
| Growth of `lint-pins.sh` | 806 lines added by two pull requests: #468 (460) and #469 (346) | measured |
| Files per pull request, last four | #468 26, #469 19, #470 17, #471 18 | measured |

**Reading (inferred).** A change to a rule is cheap in code and expensive in
prose: the same fact is written in the script, its test, the workflow step
name, the manual, the lanes page and the status files. That is where the
spread of #468 (26 files) comes from, not from code calling code.

## Options

### A: keep as is

**What it is.** No structural change; keep paying the spread per pull request.

- **Cost**: none now. Each rule change keeps touching about 17 to 26 files
  (the last four pull requests) and the manual in most workflow changes.
- **Risk**: the copies that no lint reads drift. Example: the required check
  names in `SECURITY.md:182` are held by review only; a renamed job is caught
  in `main_sec.json` and `catalogue-policy.yaml`, not there.
- **When it is right**: if the repository is close to being frozen for the
  successor (design Decision 9), so the cost has few pull requests left to
  hit.

### B: modules inside this repository, with explicit contracts

**What it is.** Same repository, same pull request for an atomic change, but
each area owns its facts and the others link to it instead of copying.

- **Cost**: five small tracks (see the proposal), each with tests first. No
  new tooling, no new repository settings.
- **Risk**: a link replaces a quote, so a reader clicks once more; a moved
  script header breaks a link (inferred: the link check of Req 9.20 catches a
  missing file, not a line that moved inside a script, so a link names the
  script, not a line number).
- **Example**: the alpine-only message stays in `lint-pins.sh` and its test;
  `CONVENTIONS.md:350` says "refused by `lint-pins.sh`, see its header" and
  stops quoting the text.

### C: split into several repositories

**What it is.** For example: catalogue data, the definition toolkit, the rescan
engine, the Renovate preset and the Kyverno policies, each in its own
repository with its own releases.

- **Cost**: each repository needs its own ruleset, required checks, Renovate
  configuration, tokens and the administrator settings of register M15
  (`docs/CONVENTIONS.md`); the governance lints would hold several
  rulesets instead of one. A change to the finding format of the rescan engine
  becomes two pull requests and a version bump between them.
- **Risk**: atomic changes stop being atomic. Example: retiring an image
  changes `image/`, `chart/`, `catalogue-policy.yaml`, `triage/vex/` and a
  `triage/LOG.md` entry together; across repositories there is a window where
  one says the image exists and the other does not, and the daily rescan reads
  both.
- **Cheap parts, if a split is ever wanted** (inferred): the two Go modules
  (already separate `go.mod` files), the Renovate rules as a shared preset
  pulled in with `extends` (`renovate.json5`, 655 lines, has no `extends`
  today, measured), and the Kyverno policies (`policies/`, four policies and
  their tests).

## Proposal

**B, staged.** Five loosenings, cheapest first. Each is one conductor track and
one pull request, and each can stop after itself without leaving the repository
half-moved.

1. **Manual links to script headers instead of quoting messages.**
   - Today: `docs/CONVENTIONS.md:350`, `:361` and `docs/user-manual.md:2942`
     repeat the message `lint-pins.sh:894` prints, which 11 lines of
     `lint-pins_test.sh` already hold.
   - Smallest change: the document names the rule and the script, and points
     at the header that explains it (`lint-pins.sh:90` to `:96` for this one);
     only the script and its test hold the exact words.
   - Gain: a reworded message touches two files, not four.
2. **One home for status.**
   - Today: in-flight state is written in `tasks/todo.md`, the spec's
     `tasks.md`, `conductor/index.md`, `conductor/tracks.md` and the track
     plan; 55 of 73 plan commits also change `tasks/todo.md`.
   - Smallest change: the track plan is the one home for a track's progress;
     `conductor/tracks.md` keeps one line and a link per track; the spec's
     `tasks.md` keeps the task group's box; `tasks/todo.md` keeps only items
     that belong to no track. A date that lives in data (the valkey
     `review_by` in `chart/valkey/chart.yaml:55`) is cited by path, not
     restated.
   - Gain: a finished task changes one file and ticks one box elsewhere.
3. **Workflow shell moved into scripts, lints keyed on step ids.**
   - Today: `rescan.yml` step `scan` is 123 lines of shell with no test suite;
     `lint-rescan-reads.sh` reads its commands as text to hold the
     fail-closed shapes. `lint-release-steps.sh:156` finds the tag step by its
     name.
   - Smallest change: move one step first, `scan`, into
     `scripts/rescan-scan.sh` with a `_test.sh`; the step keeps its id and runs
     the script; the lint checks the step calls the script, and the
     fail-closed shapes move into the script's tests. Give the tag step an id
     and key `lint-release-steps` on it. Then the next largest steps
     (`build.yml` `trivy`, `govulncheck`), one per pull request.
   - Gain: the rules are tested by running them, not by reading shell as text.
4. **`lint-pins.sh` split into definition, workflow and chart lints with a
   shared helper.**
   - Today: 1,420 lines; its sections already split by target: definitions and
     charts up to line 969, workflows from line 970 (one document per file,
     npm lockfile, BuildKit and binfmt, the Renovate image, the Go toolchain).
   - Smallest change: `lint-pins-definitions.sh`, `lint-pins-workflows.sh`,
     `lint-pins-charts.sh`, and a sourced helper for the YAML loading and the
     `::error file=,line=` printer, the way `definition-lib.sh` is shared
     today. `lint-pins.sh` stays as a three-line wrapper, so the 19 `Check:`
     paths naming it in `CONVENTIONS.md` and the `validate.yml` step
     (`validate.yml:43`) do not change.
   - Gain: a new workflow rule (as #468 and #469 added) reads and tests one
     file of a few hundred lines.
5. **Requirement ids out of step names into one map file.**
   - Today: 121 of 218 step names carry "Req", for example `build.yml:1235`
     "compile the digest's OpenVEX document (Req 2.12, 6.37)", and
     `docs/lanes.md` quotes step names, so adding a requirement to a step
     renames it in the workflow and in the documents.
   - Smallest change: one file (for example
     `.specs/dhc-catalogue-mvp/trace.yaml`) maps workflow and step id to its
     requirement ids; a lint holds that every step id in it exists and every
     id is in `requirements.md`; step names become short and stable; documents
     cite the step id. Done after step 3, so the ids are settled first.
   - Gain: tracing becomes a lookup instead of a text search; a requirement
     change does not rename steps.

## What we would not split, and why

- **Catalogue data with its policy and triage data**: `image/`, `chart/`,
  `catalogue-policy.yaml`, `triage/vex/`, `triage/accepted-risk/`,
  `triage/revocations.yaml` and `triage/LOG.md`. Retiring or adding an image
  changes all of them in one commit, and the release and the rescan read them
  together.
- **The governance lints and what they guard**: `lint-governance-policy.sh`
  holds `main_sec.json` to `catalogue-policy.yaml` and the job names. In
  separate places they could drift without a red check.
- **The requirements and their ledger**: `requirements.md` and
  `docs/live-evidence.md` are read together by `lint-live-evidence.sh`.

## How Docker Hardened Images separates the same parts

Only from the research notes in `data/`; nothing here was fetched again.

| Part | Where DHI keeps it | Source | Our counterpart |
|---|---|---|---|
| Definitions of every image, chart and package | one catalog repository, `image/`, `chart/`, `package/` | `data/docker_internal_build.md:21`, `:90` | `image/`, `chart/` in this repository |
| The build tool | the `dhi.io/build` frontend, built from its own repository `docker-hardened-images/frontend` | `data/docker_internal_build.md:4`, `:19` | we use their frontend (ADR 0001); our own toolkit is `scripts/definition-lib.sh` and its callers |
| Reusable build steps | pipeline actions such as `helm/rudder@v1`, `go/build` | `data/docker_internal_build.md:22` | none |
| VEX for consumers | a separate advisories repository, besides the OCI attestation | `data/docker_internal_build.md:74` | `triage/vex/`, compiled into one attestation per digest (ADR 0003) |
| Package signing keys | a separate keyring repository | `data/dhi-terms-2026-08-21.md:89`, `:149` | none: we consume their packages |

**Reading (inferred).** DHI keeps all definitions together and splits out what
has another audience or another release cycle: the build tool, the keys, the
advisories for scanners. That matches option B here: the data stays in one
place. How DHI organises its own CI and documents is not in `data/`.

## Open questions for the owner

1. **Direction**: B as the direction, or A until the successor (Decision 9)?
2. **Successor**: should the five steps land here, or only in the successor
   repository seeded from this tree?
3. **Status home**: is the track plan the one home, with `tasks/todo.md` kept
   only for work outside tracks?
4. **Map file**: in `.specs/` beside the requirements, or as columns of the
   ledger in `docs/live-evidence.md`?
5. **Order**: start with step 1 (cheapest) or step 3 (largest gain)?

## Consequences

**If B is taken.**

- Each step is a track of its own, tests first; nothing changes for consumers
  of the images, the registry or the required checks.
- Documents get shorter and point at scripts; a reader follows one more link.
- Step names change once (step 5), so the documents that quote them change
  once with it.
- Option C stays open: the parts named as cheap splits become easier to lift
  out, because their contracts are written down.

**If A is kept.** The measurements above stay true, and the 79% of code
commits that change Markdown is the cost to expect.
