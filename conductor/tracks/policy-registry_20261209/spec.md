# Track specification: The registry's host taken from the policy file, each definition held to its namespace

## Overview

**Track ID:** policy-registry_20261209
**Type:** feature
**Priority:** medium (the third of the small steps of RFC 0003; nothing waits on a clock)
**Created:** 2026-12-09
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 21.4 (task group 21, the declared home finished); Req 7.14 and 7.15, added by this track's pull request, 7.11 (the ledger) and 7.12 (the schema); design.md's policy-file paragraph as amended here; [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md), "What should be settable and is not", item 2, and its proposal's step 3

### Description

The registry namespace, the place every catalogue image is published under, is declared once: `verification.registry` in `catalogue-policy.yaml`, today `ghcr.io/mm-weber/dhc`. Two things around it are not held to that one line.

| What | Where it stands today | What holds it to the declared value |
| --- | --- | --- |
| Each definition's published repository, its `image:` line | seven files, `image/<name>/image.yaml` | a `case` written into one step of `build.yml`, for the one definition a build job is building; no suite |
| The registry's host, `ghcr.io` | text at three workflow places: the login of `build.yml`, the login of `rescan.yml`, the pull credentials `e2e.yml` writes for its cluster | nothing |

What goes wrong, two examples.

- **A definition left behind.** A fork moves the namespace to `ghcr.io/acme/hardened`, edits `verification.registry` and six of the seven definitions, and forgets `image/valkey-compat/image.yaml`. Its pull request builds the six it edited, which pass, and not the seventh: a build job starts for a definition whose own file changed, so the one check there is never meets the one definition that needs it. Validation is green. The fork learns of it from the next scheduled build on main, which refuses that one definition.
- **The host in three places.** The same fork on another host edits the namespace and reads "fork switch". The two logins still go to `ghcr.io`, and the first build on main fails when it pushes to a registry it never logged in to.

This track holds every definition to the declared namespace in validation, by one script with a suite, which the build then calls too. And it takes the host from the declared namespace at the three workflow places, through one small reader, with the workflow policy lint refusing the host written back as text.

### What the host sets, and what it does not

- **It sets** where the two logins go and which host the e2e cluster's pull credentials are written for.
- **It does not set** the credentials. Both logins pass GitHub's own token (`github.actor`, `GITHUB_TOKEN`), which only GitHub's registry accepts. A fork on another host changes those two lines per login as well, and the secrets behind them.
- **It does not make another registry supported.** `scripts/check-visibility.sh` asks the host for an anonymous token at a path GitHub's registry serves, and ADR 0005's way of storing provenance was measured on `ghcr.io` only (RFC 0003 says so at this item). A fork that stays on GitHub's registry under its own name is the case this step serves whole: it edits the namespace, and the definitions that lag fail by name.
- **So** the key's comment and the manual's passage on forking say all three.

### Background

The owner asked on 2026-12-06 for every value that can be set in this repository and for what is missing. RFC 0003 answered with eight items; the second is "the registry, fully", and its proposal orders it third. On 2026-12-07 the owner decided that the small steps land in this repository. The first two merged on 2026-12-08 and 2026-12-09: the schema of the policy file (#494, task 21.2) and the log's and the feeds' addresses (#500, task 21.3). This track builds on both: the schema gains the namespace's form, and the workflow policy lint gains one more rule.

RFC 0003 measured the definitions as held by nothing ("neither holds a definition's line to it"). That sentence is about the two scripts that read the declared value. The check written into `build.yml` exists and was not counted there; this track's measurement below names it.

### The state on 2026-12-09

Measured at main 00ca296.

- `catalogue-policy.yaml` line 163: `registry: ghcr.io/mm-weber/dhc`. The schema, line 74: `registry: str(min=1)`, any text that is not empty.
- Three reads of the key, each its own: `build.yml` line 270 (`yq`, in the step `meta`, with `tr` to bridge two `yq` dialects), `scripts/check-visibility.sh` line 49 (python3; the host is cut from it at line 55), `scripts/render-verification.sh` line 66 (inside its own python, for the two Kyverno policies).
- Seven definitions, each with an `image:` line under the namespace. `valkey` and `valkey-compat` publish the same repository, which is the variant case and is meant.
- The one check: `build.yml`, job `release`, step `meta`: a definition whose image does not begin with the namespace and a slash stops the job naming the definition, citing Req 2.2 and 7.7. It runs for the definition the job builds.
- Which definitions a pull request builds, read from the job "affected definitions": those whose `image/<name>/image.yaml` changed, those a changed VEX statement or accepted-risk file names, and one canary when `build.yml` itself changed. A pull request that changes `catalogue-policy.yaml` alone builds none.
- The host as text in a workflow step, found by parsing all seven workflows: `build.yml` job `release`, step "log in to ghcr.io", its `registry:` input (line 252); `rescan.yml` job `rescan`, the step of the same name (line 166); `e2e.yml` job `e2e`, step "give kind nodes ghcr pull credentials", in its `run:` text (line 198); and one shell comment in `build.yml`'s step "Trivy scan (VEX + accepted risk)". Every other mention is someone else's image by its full reference (`TRIVY_DB_REPOSITORY`, `PROBE_IMAGE`).
- The login of `build.yml` runs on main only (`if: github.ref == 'refs/heads/main'`), and the rescan runs on main only. No pull request runs either login.
- `e2e.yml`'s own comment: the packages are public since 2026-08-13, so the pull works without the credentials; the step stays so that a package turned private breaks nothing.
- No script under `scripts/` names the host on a code line, outside fixtures and Renovate's own image in two lints.
- Not in this step, and measured by RFC 0003: the namespace as text in files another tool reads (`renovate.json5`, register row M21; the Kyverno fixture, M22; four chart files; the VEX product identifiers in the triage data). Those are the RFC's fifth step, "the adopter's name in one pass", which the owner has not scheduled.

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: The namespace's form in the schema (Req 7.12)

THE Repository SHALL admit as `verification.registry` in `catalogue-policy.schema.yaml` a host, an optional port and path segments only, without a scheme, white space, an empty segment or a closing slash.

Notes: the host is cut from this value at its first slash, and a definition is held to the value followed by a slash, so `https://ghcr.io/acme` would give the host `https:` and `ghcr.io/acme/` a prefix with two slashes. The schema refuses both on the pull request, naming the key. This is the schema's own rule, said in a comment at the key, as for an address since task 21.2. A value that is no text at all stays the schema's to refuse, as the owner let stand for the addresses in #500.

**Acceptance criteria:**

- [ ] The suite: a copy whose namespace carries a scheme, one with a closing slash and one with white space each fail naming `verification.registry`; a copy with a port and two path segments passes

### FR-2: One reader for the namespace and its host (Req 7.15)

WHEN `scripts/registry-policy.sh` is asked for `namespace` or for `host` THE Repository SHALL print that policy file's `verification.registry`, or the text before its first slash.

Notes: the shape of `release-policy.sh` and `triage-policy.sh`: a root and a query, one value on standard output. The workflows and the definition lint read through it. `check-visibility.sh` and `render-verification.sh` keep their own reads (FR-10 and "Out of scope").

**Acceptance criteria:**

- [ ] The suite: a sandbox whose policy file declares `registry.example:5000/acme/dhc` prints that for `namespace` and `registry.example:5000` for `host`

### FR-3: No default (Req 7.15)

IF `catalogue-policy.yaml` declares no `verification.registry` THEN THE reader SHALL stop with exit 2 naming that key and SHALL print nothing on standard output.

Notes: the readers' rule since task 10.1, in the wording task 21.3 gave it: the message names the key, says that the script keeps no default of its own, and cites Req 7.15. An empty value and a missing policy file are the same refusal. An unknown query is a usage error, exit 2 as well.

**Acceptance criteria:**

- [ ] The suite: no key, an empty value, no `verification` section and no policy file each give exit 2, `verification.registry` and `Req 7.15` on standard error and nothing on standard output

### FR-4: Every definition held to the namespace (Req 7.14)

IF a definition's `image:` line names a repository outside its declared registry namespace THEN THE CI Pipeline SHALL fail validation naming that definition, its image and that namespace.

Notes: `scripts/lint-definition-registry.sh [root] [name]`. A repository is inside when it is the namespace, a slash and a name that is not empty, which is the rule `build.yml` holds today. It reads every `image/*/image.yaml`, a definition outside the active set too: its file still names where it would publish (open question 3). A definition without an `image:` line fails by name. Three exits, as `lint-policy-schema.sh` has them: 0 a verdict, 1 the definitions named, 2 could not judge (no namespace declared, no definition found under the root, or a definition asked for by a name that has no file).

**Acceptance criteria:**

- [ ] The suite: one definition outside the namespace gives exit 1 and one annotation with its file, its image, the namespace and `Req 7.14`; all inside gives exit 0; each cause of exit 2 gives exit 2 and its own message

### FR-5: One rule for validation and for the build (Req 7.14, 2.2)

WHEN a build job reads its definition THE CI Pipeline SHALL refuse a repository outside that namespace through `scripts/lint-definition-registry.sh`, the script validation runs over every definition.

Notes: validation gains the step beside the policy schema's, and runs the two new suites. In `build.yml`'s step `meta` the `yq` read becomes the reader and the `case` becomes a call of the script for the one definition, so the rule stands in one place with a suite (open question 2). The build keeps refusing before anything is built or published; its message now cites Req 7.14.

**Acceptance criteria:**

- [ ] Validation runs the lint over every definition on every pull request; the canary build of the second pull request passes its step `meta`

### FR-6: The two logins take the host from the policy file (Req 7.15)

WHEN `build.yml` or `rescan.yml` logs in to its registry THE CI Pipeline SHALL pass as that login's host what `scripts/registry-policy.sh` prints for `host`.

Notes: `build.yml` gets one step before its login that reads the host into a step output; `rescan.yml` reads it in its step `switches`, which reads the other policy values already. The read is an assignment on a line of its own, so the reader's refusal stops the step: a refusal inside the text of an `echo` would pass in silence and the login would go to the action's default host. No fallback expression. The read runs on a pull request too; the login itself stays as it is (on main only in `build.yml`). The two steps' names stop naming a host.

**Acceptance criteria:**

- [ ] The canary build of the second pull request runs the read green; after the merge the first build on main and the first rescan log in green (FR-9)

### FR-7: The cluster's pull credentials written for the declared host (Req 7.15)

WHEN `e2e.yml` gives its cluster's nodes pull credentials THE CI Pipeline SHALL write them for the host `scripts/registry-policy.sh` prints.

Notes: the step's name stays, `docs/lanes.md` names it. What a live run shows here is thin and the ledger row says so: the packages are public, so the pull works whatever host the credentials name.

**Acceptance criteria:**

- [ ] The e2e jobs of the second pull request, which a change of `e2e.yml` starts for every component, pass the step

### FR-8: The host as text refused (Req 7.15)

IF a workflow step carries its declared registry's host as text outside an image reference THEN THE CI Pipeline SHALL fail validation naming that workflow, that job and that step.

Notes: one more rule of `scripts/lint-workflow-policy.sh`, citing Req 7.15. It looks at a step's `with:` values, at `env:` values of the workflow, of a job and of a step, and at a step's `run:` text. The host inside a longer reference, such as `ghcr.io/aquasecurity/trivy-db:2`, passes: that is someone else's image and not a copy of this value. So do another host, an expression and a longer name that only contains the host. A `run:` text is searched and not parsed, as for a variable since task 21.3: a shell comment that names the host bare is refused too and is reworded (one today, in `build.yml`). The lint reads workflow files only; a script a step calls is outside it. With no namespace declared there is no host to look for, and the schema refuses that file.

**Acceptance criteria:**

- [ ] The suite: the host as a login's `registry:` input, as an `env:` value at each of the three levels and bare in a `run:` text each fail naming the job and the step; the four guards pass

### FR-9: The live exercise and its record (Req 7.11)

THE Repository SHALL record two live refusals on its task 21.4 pull request, each restored by its next commit: one definition's `image:` moved outside its namespace, refused by validation naming that definition, and one login's host written back as text, refused by its workflow policy lint naming that step.

Notes: the precedent is 7.13, drilled on #500 before it merged. Each drill is rehearsed locally first, so the run is red at the step meant; where a second check refuses the same fault (the build job of the moved definition), the LOG entry says so. Ledger rows 7.14 and 7.15 go to `exercised` with their refusals; one `triage/LOG.md` entry names the runs. What has no live run on a pull request: the two logins. Row 7.15 says so, and the first build on main and the first rescan after the merge are read and noted with the next small step's first pull request.

**Acceptance criteria:**

- [ ] `scripts/lint-live-evidence.sh .` and `scripts/lint-log-anchors.sh all .` green with both rows changed
- [ ] Each red run's id and its line naming the definition or the step are in the LOG entry

### FR-10: Named where a reader meets it (Req 7.1, 7.4, 9.21)

THE Repository SHALL name its registry namespace's readers and its limits in `catalogue-policy.yaml`'s comment at that key, in `docs/user-manual.md`, in `docs/lanes.md`, in `docs/CONVENTIONS.md` at each rule that names its check, and in each workflow's comment at the step that reads it.

Notes: the key's comment names the definition lint and the three workflow places beside the readers it names today, and what the host does not set. The manual: the script rows of the reader and the definition lint, the workflow policy lint's row, the passage on what a fork edits, one troubleshooting row for each new refusal. `docs/lanes.md`: the row of validation's new step. The conventions: the naming rule's check, if the rule names one.

**Acceptance criteria:**

- [ ] `scripts/lint-conventions.sh` and the link check green; no em-dashes added

### FR-11: What stays as it is (Req 7.7, 2.2)

THE Repository SHALL keep every definition's `image:` line, every file under `policies/`, both logins' credentials, `scripts/check-visibility.sh`, `scripts/render-verification.sh`, `release-policy.sh`, `triage-policy.sh` and `definition-lib.sh` as they are on main.

Notes: no image moves and no published name changes. The two scripts that read the namespace themselves keep their reads; they work, and each has its own refusal with its own suite.

**Acceptance criteria:**

- [ ] The diff of the pull request shows none of them changed; `scripts/render-verification.sh --check .` green; every suite green

## Scope

### In scope

- The namespace's form in the schema (FR-1)
- The reader and its refusal (FR-2, FR-3)
- The definition lint, in validation and in the build (FR-4, FR-5)
- The host read at the three workflow places, and the rule against the text (FR-6 to FR-8)
- The live exercise, the ledger rows and the LOG entry (FR-9); the documents (FR-10)

### Out of scope

- Another registry than GitHub's as a supported target: the credentials, the anonymous token path of `check-visibility.sh`, ADR 0005's provenance storage
- The namespace as text in files another tool reads: `renovate.json5` (M21), the Kyverno fixture (M22), chart values, the triage data. RFC 0003's fifth step, not scheduled
- The namespace as text in a workflow step: none carries it today (measured), and the new rule looks for the host only
- `scripts/check-visibility.sh` and `scripts/render-verification.sh` moved onto the new reader
- The substrate's registry, `dhi.io`, and its two secrets: RFC 0002
- The other small steps: `runs-on`, a record per product, the `smoke` kind (tasks 21.5, 21.6 and 17.5, each its own track)

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment: 7.14 and 7.15 added | spec | in this pull request | The criteria, the ledger rows, the task entry |
| The schema of task 21.2 | code | merged (#494) | The namespace's form is one line of it |
| The workflow policy lint as task 21.3 left it | code | merged (#500) | It walks every job and step already and reads the policy file |
| `docker/login-action` taking its `registry:` input from an expression | tool | read, not run | The pin is v3.7.0; an input is text GitHub fills in before the action starts. No pull request runs a login, so the first run is on main (risk table) |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| The two logins run with the read host for the first time on main | certain | a fault there fails that day's release build at its login, with nothing published, or that day's rescan | The read itself runs on the pull request (the canary build); the reader has a suite; the owner can dispatch a build and a rescan right after the merge and the session reads them |
| The read's refusal is swallowed by the line that writes the step output | low | the login goes to the action's default host and fails there, not by the key's name | FR-6 names the shape of the line; the diff is reviewed for it |
| The build's own refusal changes hands, from the `case` to the script | low | a fault in the call stops every build job at `meta` | The canary build runs `meta` on the pull request; the first drill shows the build job's refusal live |
| A pull request open at the merge names the host bare in a workflow step | low | validation fails on it by name until it is reworded | Open pull requests that touch a workflow are listed in the second pull request's body |
| A fork on another host expects the logins to work | medium | its logins go to its host with GitHub's token and are refused | The key's comment and the manual's forking passage say what the host does not set |

## Open questions (the owner's calls)

Each is drafted to its recommendation; the pull request that carries this spec puts each with its options and costs.

- [ ] 1. The host at the three workflow places: read at run time, with the lint refusing the text (drafted); kept as text and held equal by the lint; or left as it is and listed as a step done by hand?
- [ ] 2. The build's own check: replaced by a call of the new script (drafted), or left beside it?
- [ ] 3. The definitions the lint reads: every definition file (drafted), or the active set only?

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 2.2, 7.7, 7.11, 7.12, 7.14, 7.15; `.specs/dhc-catalogue-mvp/tasks.md` task group 21; `.specs/dhc-catalogue-mvp/design.md`, "Declared values live in one file"
- `scripts/check-visibility.sh`, `scripts/render-verification.sh`, `scripts/definition-lib.sh` (`published_repository`), `scripts/lint-workflow-policy.sh`, `scripts/lint-policy-schema.sh`, each with its suite; `scripts/release-policy.sh` and `scripts/triage-policy.sh` for the reader's shape
- `catalogue-policy.yaml`, section `verification`; `catalogue-policy.schema.yaml`
- `.github/workflows/build.yml` (the steps "log in to ghcr.io" and `meta`), `.github/workflows/rescan.yml` (the steps `switches` and "log in to ghcr.io"), `.github/workflows/e2e.yml` (the step "give kind nodes ghcr pull credentials")
- `docs/CONVENTIONS.md`, register rows M21 and M22
- `conductor/workflow.md`, principle 5: every check fails by name citing its criterion
- `docs/live-evidence.md` rows 7.14 and 7.15; row 7.13 for the drill's precedent
- [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md): "What should be settable and is not", item 2; option B
