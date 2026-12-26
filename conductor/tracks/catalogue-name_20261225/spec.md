# Track specification: A copy under its own name, renamed by one command

## Overview

**Track ID:** catalogue-name_20261225
**Type:** feature
**Priority:** medium (no clock; task 12.1, the successor's cut, depends on it)
**Created:** 2026-12-25
**Author:** the owner, drafted by the agent
**Spec source:** the owner's go of 2026-12-25 (asked "Shall I start the track for the name `mm-weber` (steps 5 to 7 of RFC 0003), with the requirement as its first pull request?", the owner answered "Yes"); `docs/decisions/rfc-0003-configuration.md`, step 5 of its proposal and its open question 4; `.specs/dhc-catalogue-mvp/tasks.md` task 12.1 and task group 29

### Description

**The question.** What must change in a copy of this repository before it releases under its own name, and how does the copy know that nothing was left?

**Two names.** `catalogue-policy.yaml` declares both. Other files repeat them.

| Name | Declared as | A place that repeats it |
| --- | --- | --- |
| the repository, `mm-weber/dhc-pipeline` | `verification.provenance.expectations.source_repository` | `image/valkey/image.yaml:185`, `org.opencontainers.image.source: https://github.com/mm-weber/dhc-pipeline` |
| the registry namespace, `ghcr.io/mm-weber/dhc` | `verification.registry` | `chart/hardened-app/values.yaml:6`, `repository: ghcr.io/mm-weber/dhc/hardened-app` |

**Four spellings of the namespace.**

| Spelling | Example |
| --- | --- |
| plain | `image/grafana/image.yaml:4`, `image: ghcr.io/mm-weber/dhc/grafana` |
| without its host | `chart/grafana/config/values-hardened.yaml:13`, `repository: mm-weber/dhc/grafana` |
| inside a regular expression | `renovate.json5:241`, `ghcr\\.io/mm-weber/dhc/[^\\s\"']+` |
| percent-encoded | a VEX product identifier, `repository_url=ghcr.io%2Fmm-weber%2Fdhc%2Fgrafana` |

**Where the names stand,** measured with `git grep` on main 544125f9 on 2026-12-25: `mm-weber` stands on 1,266 lines in 249 files.

| Kind of file | Files | Lines | Example | In a copy |
| --- | --- | --- | --- | --- |
| read by a tool or a consumer | 54 | 219 | definitions, charts, policies, `renovate.json5`, `README.md`, `SECURITY.md`, the manual | must carry the copy's names |
| a record of past events, or a test's own fixture | 195 | 1,047 | `triage/LOG.md`, `data/`, `conductor/`, `scripts/lint-pins_test.sh` | stays as written |

The split is a first sorting by path (the records: `triage/LOG.md`, `docs/live-evidence.md`, `docs/decisions/`, `docs/archive/`, `data/`, `conductor/`, `.specs/`, `tasks/`, `triage/upstream/`; the fixtures: test suites and their data). The list itself, each entry with its reason, is the first task of phase 2.

**What holds each place today,** read in the scripts and workflows on 2026-12-25; phase 2 measures each row by spoiling that one place on a copy of the tree.

| Place | Held by | Fails by name |
| --- | --- | --- |
| each definition's `image:` line | `scripts/lint-definition-registry.sh` (Req 7.15) | yes |
| the two rendered policies and the README's verification block | `scripts/render-verification.sh --check` (Req 7.9) | yes |
| VEX product identifiers under `triage/vex/` | `scripts/lint-vex-product.sh` (Req 6.17) | yes |
| chart image repositories | the chart workflow applies `policies/restrict-registries.yaml` to each rendered chart (Req 4.2) | yes |
| the four literals in `renovate.json5` (register row M21) | `test/renovate/managers.test.mjs`, which reads the real file | red, no name |
| the Kyverno fixture `policies/tests/resources.yaml` (register row M22) | the policies' own test | red, no name |
| the policy file's two signer identities, its provenance expectations, its control | nothing on a pull request; the release's provenance check compares the expectations with the signed statement (Req 2.28) | no |
| each definition's `home-url`, `bug-report-url` and `org.opencontainers.image.source` | nothing | no |
| Go module paths, the ruleset export's `source`, `NOTICE`, comments, prose | nothing; none is read for a decision | no |

**Why the last rows matter.** Example: `org.opencontainers.image.source` is the label GitHub's registry reads to tie a package to its repository. A copy that keeps `https://github.com/mm-weber/dhc-pipeline` there publishes packages that point at this repository.

### What changes for whom

- **Whoever makes a copy** (the owner at the cut, or an adopter): one command with the new repository and the new namespace. Today it is a search through 54 files.
- **A reviewer of the copy:** the command fails by file and line where an old name is left, and validation fails by file and line where an identity line or a source annotation disagrees with the declared repository.
- **A reader of the copy's history:** a record keeps the name its events happened under.
- **This repository:** nothing is renamed here. One lint is added to validation, and it passes on today's tree.

### The design, as drafted

1. **One rename command** (working name `scripts/rename-catalogue.sh <owner>/<repository> <registry namespace>`). It reads the two old names from the policy file, writes the new ones to that file and to every tracked file that repeats them, the namespace in its four spellings, then fails naming each line that still holds an old name (open question 1).
2. **Three things it never rewrites** (open question 2):
   - a record of past events or a test's own fixture, each named in one committed list with its reason;
   - the address of a past event wherever it stands: a run, a pull request, an issue, a commit, an advisory;
   - the names of people: code owners, risk owners, a statement's author.
3. **One lint for the places nothing held** (`scripts/lint-catalogue-name.sh` as built; `scripts/lint-own-name.sh` was its working name): the policy file's signer identities and provenance expectations against its source repository, its control against its namespace, each definition's three source lines against that repository.
4. **No new key in the policy file.** Both names are declared there already.
5. **Shown live on a drill pull request that is never merged** (open question 3).

## Functional requirements (EARS)

### FR-1: The places nothing held (Req 7.18)

IF a signer identity or a provenance expectation in that catalogue policy file names a repository other than that file's source repository, that file's unsigned control digest lies outside its registry namespace, or a definition's home address, bug-report address or source annotation names a repository other than that source repository, THEN THE CI Pipeline SHALL fail validation naming that file and that line.

**Acceptance criteria:**

- [x] One case per place, each seen failing first: a role's identity, the builder identity, the control, and a definition's `home-url`, `bug-report-url` and `org.opencontainers.image.source` (cases 2 to 7 of `scripts/lint-catalogue-name_test.sh`)
- [x] A definition outside the active set is read too, as `lint-definition-registry.sh` reads it: its file still names where it would publish (case 6: `gamma`, which the sandbox's active set does not list)
- [x] Three exits, as the lints of task group 21 have them: a verdict, the lines named, could not judge (a policy file without its source repository or its namespace) (cases 1, 8 and 9; case 10 adds a place that is written and holds no text, a fault of that place)
- [x] The lint passes on today's tree; one validate step runs it and one runs its suite (validate run 51932648233 on ed608d01: steps 9 and 49 of 135 green)

### FR-2: A copy renamed in one run (Req 7.19)

WHEN a maintainer runs this repository's rename command with a new repository and a new registry namespace THE Repository SHALL write both in one run to that catalogue policy file and to every tracked file that names its repository or its registry namespace, except a file its committed list of records and fixtures names and except an address of a past event.

**Acceptance criteria:**

- [x] One case per spelling of the namespace, each seen failing first: plain, without its host, inside a regular expression, percent-encoded (cases 1, 4, 3 and 5 of `scripts/rename-catalogue_test.sh`; case 6 adds a spelling the first sorting did not have, the address of the repository's pages)
- [x] One case: the repository inside an address (`https://github.com/<repository>`), inside a Go module path and bare (`"source": "<repository>"`) (case 2)
- [x] One case: a longer name that only starts with the old one is left (`ghcr.io/mm-weber/dhc-other`, `mm-weber/dhc-pipeline-fork`) (case 7)
- [x] One case: the upstream source of a definition is no name of the catalogue and is left (`github.com/mm-weber/hardened-app`) (case 7: another repository of the same owner)
- [x] One case: a second run with the same names changes nothing (case 13; case 14 holds it on a root whose namespace lies under its repository's name)
- [x] A new name that is no `<owner>/<repository>`, or a namespace with a scheme or a closing slash, is refused before anything is written (case 12, with the refusals the plan did not name; case 11 refuses a root that cannot be renamed safely)

### FR-3: What the rename leaves as written (Req 7.19)

THE Repository SHALL hold in one committed list, each entry with its reason, every tracked path that is a record of past events or a test's own fixture.

**Acceptance criteria:**

- [x] The list names every path of the first sorting above that survives the measuring, one reason per entry (`records-and-fixtures.yaml`, 13 entries naming 650 tracked files: 11 after the measuring on two renamed copies, and `triage/vex/` and `triage/revocations.yaml` after the drill)
- [x] One case: a file the list names keeps every byte (case 8)
- [x] One case: an address of a past event in a rewritten file keeps the old repository. Example: `SECURITY.md:224`, `https://github.com/mm-weber/dhc-pipeline/security/advisories/GHSA-mxcv-w9jx-vj6j` (case 9; case 16 holds the record the drill found inside the policy file, the repository of an entry of its removed list)
- [x] One case: `CODEOWNERS` keeps its handles, and the command's last lines name the file as a person's to set (case 15: the file is never written, and one line says how many of its lines ask the former owner)

### FR-4: A name left behind is refused (Req 7.20)

IF a tracked file outside that list still names that former repository or that former registry namespace at that run's end, other than in an address of a past event, THEN THE Repository SHALL fail that run naming that file and that line.

**Acceptance criteria:**

- [x] One case, seen failing first: a former name in a spelling the command does not write is named by file and line, and the exit is not 0 (case 10: exit 1)
- [x] One case: a run that leaves nothing behind exits 0 and says how many files it wrote (cases 1 to 9, each with the closing line `wrote <N> file(s)`)
- [x] What the command wrote stays in the work tree after a refusal (case 10: every other place is written, the policy file included, and the last line says so)

### FR-5: The renamed tree, rehearsed (Req 7.19, 7.20)

THE Repository SHALL record one rehearsal of that rename over its own tree, with every check that passed on that renamed tree and every check that failed with its reason.

**Acceptance criteria:**

- [x] On a copy of the tree, renamed by the command: every suite and every lint that runs without the network, each named with its result (the tree at 89d9064e: 145 steps of validate, 141 exit 0, 2 that need a pull request's base, 1 red for the statements the command leaves, 1 red for the devcontainer's network; LOG 2026-12-26)
- [x] Each row of the table "What holds each place today" measured on that copy by spoiling the one place (LOG 2026-12-26, "What holds each place": one entry of `matchDepNames` in `renovate.json5` and `NOTICE` are held by nothing)
- [x] A draft pull request whose tree the command renamed, never merged: each validate step green, or red with its reason (#609: validate runs 51963175424 and 51967529258; the second is red at the removed-list step and at the product lint, and the link check stayed green, the plan's deviation for 2.6). Expected red: the step "published pairs leave recorded, published VEX claims stay, compat review dates move with a decision (F8, F17, F23)", because every published pair leaves; and the link check where an address names the repository that does not exist
- [x] The pull request closed without a merge, with a comment; its branch kept, as #595 and #599 were (#609, closed on 2026-12-26; branch `catalogue-rename-drill`)

### FR-6: Seen live and recorded (Req 7.11)

THE Repository SHALL record one live exercise of criteria 7.18, 7.19 and 7.20 in its ledger and in triage/LOG.md.

**Acceptance criteria:**

- [x] Ledger row 7.18 `exercised` from a drill pull request that spoils one identity line: red naming the file and the line, green after the restore (#606: validate runs 51932885356 and 51934510670)
- [x] Ledger rows 7.19 and 7.20 `exercised` from the rehearsal of FR-5, or each still `awaiting:` with what was not seen (7.19 from drill #609; 7.20 from a run induced on a copy, since no run left a former name of itself)
- [x] The manual: one section for a copy (the command, what it leaves, the rename in the copy's first commit) and one row per new failure line (Part V, "Forking"; the script table's row; two rows under Troubleshooting, for exit 1 and exit 2)
- [x] Register rows M21 and M22 reworded or removed, by what the measuring of FR-5 shows (reworded: the command writes the literals; each row says what turns red when one is set back, and what does not)

## Scope

### In scope

- One lint and its suite, two validate steps
- One command, its suite and its list of records and fixtures
- The manual's section, register rows M21 and M22, three ledger rows, two LOG entries
- Two drill pull requests that are never merged

### Out of scope

- **Renaming this repository:** nothing here changes its name
- **The names of people:** `CODEOWNERS` (`/triage/ @mm-weber`), a risk owner (`owner: mm-weber` under `triage/accepted-risk/`), a VEX statement's author
- **The registry's host:** the three login places stay text (the owner's decision of 2026-12-09, register row M34)
- **What a copy carries:** which records, triage data and definitions the seed keeps is task 12.1's ("this repository's cleaned tree"). Example: the `removed:` list names `ghcr.io/mm-weber/dhc/drill-app`, a pair this repository once published and a copy never did
- **The seed file and the preflight** (RFC 0003, steps 6 and 7): each a track of its own, as the RFC asks ("Each step is one track and can stop after itself")

## Found while reading, for task 12.1

Neither is solved here; both shape FR-5.

1. **A rename cannot arrive as a pull request in a repository that has a base.** Validation's step "published pairs leave recorded, published VEX claims stay" refuses it: every definition's `image:` line changes, so every published pair leaves (Req 2.31, rule V1; seen for one pair on #599, run 51810544831), and every VEX claim changes its product (Req 6.22). So a copy is renamed in its first commit.
2. **The first push to a new repository's main fails that same step once:** `validate: base unknown: the push event names no commit before it`. The manual has the row and the comparison by hand.

## Dependencies

- Phase 1 branches from main once phase 0 is merged; phase 2 from main once phase 1 is merged
- Task 12.1 depends on this track, and on the seed's contents, which are not this track's

## Risks

| Risk | What holds it |
| --- | --- |
| The command rewrites a line it should not | It writes whole names only, in the spellings listed; the cases of FR-2 for a longer name and for an upstream source; the rehearsal's diff is reviewed line by line |
| A spelling the command does not know stays behind | FR-4: the command names it and fails |
| The list of records hides a file a tool reads | Each entry carries its reason, and the rehearsal runs every check on the renamed tree |
| The rehearsal publishes something | A pull request pushes nothing: every release step of `build.yml` runs on `refs/heads/main` alone |

## Open questions (the owner's calls)

1. **A rename command with a check, or one value from which every place is rendered?** (RFC 0003, open question 4.)
   - **A, the command and the check (drafted):** the names stay literal text where each tool reads them. Example: `renovate.json5:241` holds the namespace inside a regular expression Renovate reads, `ghcr\\.io/mm-weber/dhc/[^\\s\"']+`; the command rewrites that line and fails if an old name is left anywhere.
   - **B, rendered:** each of the 54 files becomes a template with a drift check, the way `policies/verify-catalogue-images.yaml` is rendered today. GitHub, Renovate, Helm, the build tool and Go each read a file of their own, so nothing gets shorter. Today two files are rendered in full and one block in each of three others (`README.md`, the manual, `renovate.json5`).
2. **What does the command leave as written?**
   - **A, records, fixtures, addresses of past events and people (drafted).** Example: `triage/LOG.md` cites validate run 51826192556 of this repository; rewritten, that line would name a run the copy never had. Example: `SECURITY.md:224` links advisory GHSA-mxcv-w9jx-vj6j, which exists under `mm-weber/dhc-pipeline` alone.
   - **B, it rewrites everything:** the copy shows no trace of where it came from, and every cited run, pull request and advisory address is dead.
3. **How is the command shown live?**
   - **A, a drill pull request here whose tree the command renamed, never merged (drafted):** validation runs over the whole renamed tree. Two steps are expected red for a reason this spec names (FR-5); every other step green is the proof. Cost: one pull request, closed with a comment.
   - **B, a scratch repository you create:** the full proof, the first push and a release included. It needs your clicks, the secrets and the settings of the manual's operator setup.
   - **C, carried to the successor:** rows 7.19 and 7.20 go to the cut unexercised by your decision (`carried to the successor:`), and the cut itself is the first run.

## References

- `docs/decisions/rfc-0003-configuration.md`: "What an adopter edits by hand today", step 5 of the proposal, open question 4
- `catalogue-policy.yaml`: `verification.registry`, `verification.roles`, `verification.provenance.expectations`, `verification.control`
- `scripts/lint-definition-registry.sh` (Req 7.15), `scripts/render-verification.sh` (Req 7.8, 7.9), `scripts/lint-vex-product.sh` (Req 6.17), `scripts/lint-removed.sh` (Req 2.31)
- `docs/CONVENTIONS.md`: register rows M21, M22 and M34
- `.specs/dhc-catalogue-mvp/requirements.md` Req 7.18 to 7.20 and their note of 2026-12-25; `tasks.md` task 12.1 and task group 29
- Drill pull requests #595 and #599, closed without a merge, as the form a drill takes
