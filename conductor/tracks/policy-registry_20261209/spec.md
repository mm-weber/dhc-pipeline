# Track specification: Each definition held to the declared registry namespace

## Overview

**Track ID:** policy-registry_20261209
**Type:** feature
**Priority:** medium (the third of the small steps of RFC 0003; nothing waits on a clock)
**Created:** 2026-12-09
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` task 21.4 (task group 21, the declared home finished); Req 7.15, added by this track's pull request, 7.11 (the ledger) and 7.12 (the schema); design.md's policy-file paragraph as amended here; [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md), "What should be settable and is not", item 2, and its proposal's step 3; the owner's decision of 2026-12-09 on the registry's host (open question 1)

### Description

An image's address has three parts. Example: `ghcr.io/mm-weber/dhc/valkey` is the server `ghcr.io`, the catalogue's place on it `mm-weber/dhc`, and the image `valkey`. The first two together are the registry namespace, declared once: `verification.registry` in `catalogue-policy.yaml`.

Each of the seven definitions repeats the namespace in its `image:` line, for example `image: ghcr.io/mm-weber/dhc/valkey` in `image/valkey/image.yaml`. One check holds that line to the declared value today: four lines of shell in one step of `build.yml`, which look at the one definition a build job is building. No suite covers them.

What goes wrong. A fork moves the namespace to `ghcr.io/acme/hardened`, edits `verification.registry` and six of the seven definitions, and forgets `image/valkey-compat/image.yaml`. Its pull request builds the six it edited, which pass, and not the seventh: a build job starts for a definition whose own file changed, so the one check there is never meets the one definition that needs it. Validation is green. The fork learns of it from the next scheduled build on main, which refuses that one definition.

This track holds every definition to the declared namespace in validation, by one script with a suite, and the build calls that script where it has its own four lines today.

### The registry's host: left as it is (the owner's decision of 2026-12-09)

RFC 0003's step also names the host: `ghcr.io` stands as text at three workflow places, the login of `build.yml`, the login of `rescan.yml` and the pull credentials `e2e.yml` writes for its cluster. The first draft of this spec read the host from the policy file at those places. The owner decided on 2026-12-09 to leave them as they are (open question 1, option C). The reasons, with the example that decided it:

- The host differs only for a fork that leaves GitHub's registry. Example: Acme moves its images to `registry.acme.example/hardened`.
- With the host read from the policy file, Acme's logins would go to `registry.acme.example` and still send GitHub's own token (`github.actor`, `GITHUB_TOKEN`), which that server refuses. Acme has to edit the login steps for its own user and password anyway.
- A fork that stays on GitHub's registry under its own name, `ghcr.io/acme/hardened`, keeps the host `ghcr.io`: nothing to edit and nothing to forget.
- No pull request runs a login (the one in `build.yml` runs on main only, and so does the rescan), so a change to the logins would have its first live run on main.

So the three places stay text, and the register of steps done by hand gains one row: moving to another registry means editing those three places, the server and the credentials together. The host becomes a setting on the day the credentials do, as one piece (RFC 0003's seventh step, the check of secrets).

### Background

The owner asked on 2026-12-06 for every value that can be set in this repository and for what is missing. RFC 0003 answered with eight items; the second is "the registry, fully", and its proposal orders it third. On 2026-12-07 the owner decided that the small steps land in this repository. The first two merged on 2026-12-08 and 2026-12-09: the schema of the policy file (#494, task 21.2) and the log's and the feeds' addresses (#500, task 21.3). This track builds on the first: the schema gains the namespace's form.

RFC 0003 measured the definitions as held by nothing ("neither holds a definition's line to it"). That sentence is about the two scripts that read the declared value. The check written into `build.yml` exists and was not counted there; this track's measurement below names it.

### The state on 2026-12-09

Measured at main 00ca296.

- `catalogue-policy.yaml` line 163: `registry: ghcr.io/mm-weber/dhc`. The schema, line 74: `registry: str(min=1)`, any text that is not empty.
- Seven definitions, each with an `image:` line under the namespace. `valkey` and `valkey-compat` publish the same repository, which is the variant case and is meant. All seven are in the active set.
- The one check: `build.yml`, job `release`, step `meta`. It reads the namespace with `yq` and the definition's `image:` line, and a `case` stops the job when the image does not begin with the namespace and a slash, naming the definition and citing Req 2.2 and 7.7.
- Those lines run by hand on three addresses: `ghcr.io/mm-weber/dhc/valkey` passes; `ghcr.io/mm-webr/dhc/valkey` fails with `valkey: image 'ghcr.io/mm-webr/dhc/valkey' is outside the declared registry namespace 'ghcr.io/mm-weber/dhc'`; `ghcr.io/mm-weber/dhc/`, with no name after the slash, passes.
- Which definitions a pull request builds, read from the job "affected definitions": those whose `image/<name>/image.yaml` changed, those a changed VEX statement or accepted-risk file names, and one canary when `build.yml` itself changed. A pull request that changes `catalogue-policy.yaml` alone builds none.
- Four checks of validation run on a copy with the misspelled address above (`lint-pins.sh`, `lint-vex-product.sh`, `lint-accepted-risk.sh`, `lint-policy-schema.sh`): each green. Not run: the check that compares the published repositories of a pull request with its base (finding F8), which needs a base commit.
- Not in this step, and measured by RFC 0003: the namespace as text in files another tool reads (`renovate.json5`, register row M21; the Kyverno fixture, M22; four chart files; the VEX product identifiers in the triage data). Those are the RFC's fifth step, "the adopter's name in one pass", which the owner has not scheduled.

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: The namespace's form in the schema (Req 7.12)

THE Repository SHALL admit as `verification.registry` in `catalogue-policy.schema.yaml` a host, an optional port and path segments only, without a scheme, white space, an empty segment or a closing slash.

Notes: a definition is held to this value followed by a slash, and `scripts/check-visibility.sh` cuts the host from it at its first slash. So `ghcr.io/acme/` would give a prefix with two slashes that no definition begins with, and `https://ghcr.io/acme` the host `https:`. The schema refuses both on the pull request, naming the key. This is the schema's own rule, said in a comment at the key, as for an address since task 21.2. A value that is no text at all stays the schema's to refuse, as the owner let stand for the addresses in #500.

**Acceptance criteria:**

- [x] (1.1, case 14 of `lint-policy-schema_test.sh`) The suite: a copy whose namespace carries a scheme, one with a closing slash and one with white space each fail naming `verification.registry`; a copy with a port and two path segments passes

### FR-2: Every definition held to the namespace (Req 7.15)

IF a definition's `image:` line names a repository outside its declared registry namespace THEN THE CI Pipeline SHALL fail validation naming that definition, its image and that namespace.

Notes: `scripts/lint-definition-registry.sh [root] [name]`. A repository is inside when it is the namespace, a slash and a name of one or more path segments, none of them empty. That is the rule `build.yml` holds today, with its holes closed: `ghcr.io/mm-weber/dhc/`, with no name, and `ghcr.io/mm-weber/dhc//valkey`, with an empty segment, pass there and fail here. A nested name, `ghcr.io/mm-weber/dhc/team/valkey`, is inside. The script reads every `image/*/image.yaml`, a definition outside the active set too: its file still names the place it would publish to (open question 3). The image is read through `published_repository` of `definition-lib.sh`, the scripts' reader of that line.

**Acceptance criteria:**

- [x] (1.2, 1.2b; `lint-definition-registry_test.sh`) The suite: one definition outside the namespace gives exit 1 and one annotation with its file, its image, the namespace and `Req 7.15`; all inside gives exit 0; a definition whose image is the namespace and a slash alone, or whose name has an empty segment, gives exit 1 naming it; a nested name passes

### FR-3: A definition without its line, and what the lint cannot judge (Req 7.15)

IF a definition carries no `image:` line THEN THE CI Pipeline SHALL fail validation naming that definition.

Notes: three exits, as `lint-policy-schema.sh` has them: 0 a verdict, 1 the definitions named, 2 could not judge. Could not judge: `catalogue-policy.yaml` declares no `verification.registry` or an empty one (the message names the key and says that the script keeps no default of its own, the wording of task 21.3), no policy file under the root, no definition found under the root, or a definition asked for by a name that has no file. A lint that finds nothing to read says so and does not pass.

**Acceptance criteria:**

- [x] (1.3 to 1.3d; `lint-definition-registry_test.sh`) The suite: a definition without the line gives exit 1 naming it; each of the four causes gives exit 2 with its own message, and the first names `verification.registry`

### FR-4: One rule for validation and for the build (Req 7.15, 2.2)

WHEN a build job reads its definition THE CI Pipeline SHALL refuse a repository outside that namespace through `scripts/lint-definition-registry.sh`, the script validation runs over every definition.

Notes: validation gains the step beside the policy schema's, and runs the new suite. In `build.yml`'s step `meta` the four lines of the `case` become a call of the script for the one definition, so the rule stands in one place with a suite (open question 2). The build keeps refusing before anything is built or published; its message now cites Req 7.15. The step's `yq` read of the namespace stays: a later step takes it as the step's output.

**Acceptance criteria:**

- [x] (1.5; validate run 48432011482, build run 48432011609 on #507) Validation runs the lint over every definition on every pull request; the canary build of the second pull request passes its step `meta`

### FR-5: The live exercise and its record (Req 7.11)

THE Repository SHALL record one live refusal on its task 21.4 pull request, restored by its next commit: one definition's `image:` moved outside its namespace, refused by validation and by that definition's build job, each naming that definition.

Notes: the precedent is 7.13, drilled on #500 before it merged. The drill is rehearsed locally first, so the validate run is red at the step meant. The changed file starts that definition's build job on the pull request, which shows the build's refusal through the same script: the LOG entry names both runs. Ledger row 7.15 goes to `exercised`.

**Acceptance criteria:**

- [x] (2026-12-10, on the record commit) `scripts/lint-live-evidence.sh .` and `scripts/lint-log-anchors.sh all .` green with the row changed
- [x] (LOG 2026-12-10: runs 48438541363 and 48438541614) Each red run's id and its line naming the definition are in the LOG entry

### FR-6: Named for a reader, and the host's row in the register (Req 7.1, 7.4, 9.21)

THE Repository SHALL name its definition lint in `catalogue-policy.yaml`'s comment at `verification.registry`, in `docs/user-manual.md` and in `docs/lanes.md`, and SHALL list in its register of steps done by hand that a move to another registry means editing both logins and its e2e cluster's pull credentials, each server and its credentials together.

Notes: the key's comment names the lint beside the readers it names today. The manual: the script's row, the passage on what a fork edits, one troubleshooting row for the refusal. `docs/lanes.md`: the row of validation's new step. The register row is class `deliberate`; its reason is the one above: the logins send GitHub's own token, so the host alone moves nothing.

**Acceptance criteria:**

- [x] (2026-12-10) `scripts/lint-conventions.sh`, `scripts/lint-register-dates.sh` and the link check green; no em-dashes added

### FR-7: What stays as it is (Req 7.7, 2.2)

THE Repository SHALL keep every definition's `image:` line, every file under `policies/`, its three workflow places that name its registry's host, `scripts/check-visibility.sh`, `scripts/render-verification.sh`, `release-policy.sh`, `triage-policy.sh` and `definition-lib.sh` as they are on main.

Notes: no image moves and no published name changes. The two logins and the e2e step are not touched (the owner's decision above). The two scripts that read the namespace themselves keep their reads.

**Acceptance criteria:**

- [x] (2026-12-10) The diff of the pull request shows none of them changed; `rescan.yml` and `e2e.yml` are not in it; `scripts/render-verification.sh --check .` green; every suite green

## Scope

### In scope

- The namespace's form in the schema (FR-1)
- The definition lint, in validation and in the build (FR-2 to FR-4)
- The live exercise, the ledger row and the LOG entry (FR-5); the documents and the register row (FR-6)

### Out of scope

- The registry's host at the two logins and the e2e pull credentials: left as text by the owner's decision of 2026-12-09; one register row
- Another registry than GitHub's as a supported target: the credentials, the anonymous token path of `check-visibility.sh`, ADR 0005's provenance storage
- The namespace as text in files another tool reads: `renovate.json5` (M21), the Kyverno fixture (M22), chart files, the triage data. RFC 0003's fifth step, not scheduled
- One reader for the namespace: three places read the key after this step as before it (`build.yml`'s step, `check-visibility.sh`, `render-verification.sh`), and the lint is a fourth
- The other small steps: `runs-on`, a record per product, the `smoke` kind (tasks 21.5, 21.6 and 17.5, each its own track)

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment: 7.15 added | spec | in this pull request | The criterion, the ledger row, the task entry |
| The schema of task 21.2 | code | merged (#494) | The namespace's form is one line of it |
| `published_repository` in `scripts/definition-lib.sh` | code | on main | The scripts' reader of a definition's `image:` line; not changed |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| The build's own refusal changes hands, from the `case` to the script | low | a fault in the call stops every build job at `meta` | A pull request that changes `build.yml` runs a canary build of `hardened-app`, which runs `meta`; the drill shows the build job's refusal live |
| The lint is stricter than the `case` in one point, an image with no name after the namespace | low | a definition that passed the build's check fails validation | None of the seven is of that shape (measured) |
| A pull request open at the merge adds or moves a definition outside the namespace | low | validation fails on it by name | That is the check working; open pull requests that touch a definition are listed in the second pull request's body |
| A fork on another host expects the logins to follow the policy file | low | its logins go to `ghcr.io` and its first push on main is refused | The key's comment, the manual's forking passage and the register row say that the three places are edited by hand |

## Open questions (the owner's calls)

Each is put in the pull request that carries this spec, with its options and costs.

- [x] (the owner, 2026-12-09: C, left as it is, with one register row) 1. The host at the three workflow places: read at run time, with the lint refusing the text; kept as text and held equal by the lint; or left as it is and listed as a step done by hand?
- [x] (stood as drafted: the owner merged #505 on 2026-12-09 and named no other answer) 2. The build's own check: replaced by a call of the new script (drafted), or left beside it?
- [x] (stood as drafted: the owner merged #505 on 2026-12-09 and named no other answer) 3. The definitions the lint reads: every definition file (drafted), or the active set only?

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 2.2, 7.7, 7.11, 7.12, 7.15; `.specs/dhc-catalogue-mvp/tasks.md` task group 21; `.specs/dhc-catalogue-mvp/design.md`, "Declared values live in one file"
- `scripts/definition-lib.sh` (`published_repository`), `scripts/lint-policy-schema.sh` with its suite, for the three exits; `scripts/check-visibility.sh` and `scripts/render-verification.sh`, the two scripts that read the namespace
- `catalogue-policy.yaml`, section `verification`; `catalogue-policy.schema.yaml`
- `.github/workflows/build.yml`, the job "affected definitions" and the step `meta`; `.github/workflows/validate.yml`
- `docs/CONVENTIONS.md`, the register of steps done by hand, rows M21 and M22
- `conductor/workflow.md`, principle 5: every check fails by name citing its criterion
- `docs/live-evidence.md` row 7.15; row 7.13 for the drill's precedent
- [RFC 0003](../../../docs/decisions/rfc-0003-configuration.md): "What should be settable and is not", item 2; option B
