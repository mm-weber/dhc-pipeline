# Track specification: The policy file held to a schema

## Overview

**Track ID:** policy-schema_20261207
**Type:** feature
**Priority:** medium (the first of the small steps of RFC 0003; nothing waits on a clock)
**Created:** 2026-12-07
**Author:** the owner, drafted by the agent
**Spec source:** `.specs/dhc-catalogue-mvp/tasks.md` tasks 21.1 and 21.2 (task group 21, the declared home finished); Req 7.12, added by this track's pull request, and 7.11 (the ledger); design.md's policy-file paragraph as amended here; RFC 0003, "What should be settable and is not", item 6, and its proposal's step 1 (proposed in pull request #473, not merged on this day)

### Description

`catalogue-policy.yaml` is the one committed home of every declared value (Req 7.7) and the file an adopter edits first and most. Nothing checks it as a whole. Each reader refuses what it reads: `release-policy.sh` the release switches, `triage-policy.sh` the triage section, `definition-lib.sh` the active set, the removed list and the proofs, `lint-workflow-policy.sh` the workflows section. A key that no reader asks for passes validation, and a misspelled key is such a key. Example: `kev_cieling: 7d` written beside the real `kev_ceiling: 14d` changes nothing and fails nothing, and the person who wrote it believes the ceiling is seven days.

This track gives the file a shape. One yamale schema beside the file names every key, and validate runs it beside the two schemas that exist. yamale is strict: a key the schema does not name fails by its dotted path, a missing key fails by its path, and so does a value outside the words or the pattern its key admits. One thin script runs yamale and turns each of its lines into an error annotation that names the file, the key and Req 7.12, because the two existing schema steps print their refusal in the step's log only.

The schema adds a wall and replaces none. What it cannot see stays with the readers: a boolean written as `yes` (the YAML parser has turned it into true before any schema reads it; `release-policy.sh` checks the file's own text), an aperture severity without a ceiling, a name outside the active set.

### Background

The owner asked on 2026-12-06 for every value that can be set in this repository and for what is missing. RFC 0003 answered with eight items; the sixth is this check, and its proposal orders it first because the later steps (a record per product, tiers) add keys to the same file. On 2026-12-07 the owner decided that the small steps land in this repository and not only in the successor.

Two other declared files have had a schema for months: the chart pin manifests (`chart/chart.schema.yaml`, Req 4.5, task 11.4) and the revocation record (`triage/revocations.schema.yaml`, Req 9.6, task 13.3).

### The state on 2026-12-07

Measured at main ad25be4.

- `catalogue-policy.yaml`: 404 lines, 11 top-level keys, 97 settings and the empty `proofs` map.
- `validate.yml` runs yamale twice, once per existing schema. yamale 6.1.0 is pinned with its hash in `.github/requirements-ci.txt`.
- No schema file for the policy file exists, and no suite feeds yamale a faulty file.
- The revocation record's schema first refused a record live in drill #323 (task 16.15). The ledger's row 9.6 notes of that run: "yamale names the entry and the field in the step's log, not in a GitHub annotation", kept as a follow-up. Both existing schema steps call yamale directly.
- Tried on 2026-12-07 with a three-section sample, not this repository's file: yamale 6.1.0 printed `triage.kev_cieling: Unexpected element`, `triage.kev_ceiling: Required field missing`, `release.provenance: 'reprot' not in ('off', 'report', 'required')` and, for a map keyed by severity, `triage.ceilings: Key error - 'HIHG' not in (...)`, and exited 1. A YAML anchor in the file under test was read without complaint.

## Functional requirements (EARS)

Each requirement is one EARS statement that passes the repository's validator (`node .claude/skills/ears-notation/scripts/ears-validator.js`, run over the statements in its acceptance-criteria shape); the notes beneath it carry the detail the statement binds.

### FR-1: The schema (Req 7.12)

THE Repository SHALL carry `catalogue-policy.schema.yaml` beside `catalogue-policy.yaml`, one yamale schema that names every key of that file.

Notes: at the repository root, as each existing schema sits beside its file. Its header says what runs it, which criterion it serves and what it leaves to the readers. A new key in the policy file arrives with its schema line in the same pull request, or validation fails.

**Acceptance criteria:**

- [x] `yamale -s catalogue-policy.schema.yaml catalogue-policy.yaml` succeeds on this repository
- [x] `yamllint catalogue-policy.schema.yaml` green

### FR-2: A key the schema does not name (Req 7.12)

IF `catalogue-policy.yaml` carries a key that schema does not name, at any depth, THEN THE CI Pipeline SHALL fail validation naming that key by its dotted path.

Notes: yamale's strict mode, its default. yamale's own line is `<path>: Unexpected element`; the script of FR-6 keeps the path and the reason and adds the file and the criterion.

**Acceptance criteria:**

- [x] The suite: one added key at the top level and one inside each fixed section each fail with exit 1 and the key's path in the output

### FR-3: A missing key (Req 7.12)

IF `catalogue-policy.yaml` lacks a key that schema requires THEN THE CI Pipeline SHALL fail validation naming that key by its dotted path.

Notes: every key the file holds today is required, with one exception per optional field of an entry (a proof's `reason` for the chart kind, a dispatch input's `default`, `options` and `required`, a workflow's `inputs` and `jobs`). A misspelled key therefore fails twice, as the unknown key and as the missing one, and both lines name a path.

**Acceptance criteria:**

- [x] The suite: one removed key per fixed section fails with exit 1 and `Required field missing` beside its path

### FR-4: A value the schema does not admit (Req 7.12)

IF a value in `catalogue-policy.yaml` is not of its key's type, is outside its key's list of words or does not match its key's pattern THEN THE CI Pipeline SHALL fail validation naming that key by its dotted path.

Notes: lists of words for `release.provenance` (off, report, required), `release.publish_policy` (on-change, always), a proof's `kind` (chart, none), a permission (read, write, none) and a dispatch input's `type`. Patterns for a duration (`<n>d`: `compat_ceiling`, the ceilings, `kev_ceiling`, `expiry_warning`), a cron of five fields, a platform (`os/arch`), a digest-pinned reference (`verification.control`), an `https://` address (the identities, the issuer, the feeds, the drills) and a severity as a ceiling's key. Each mirrors what a reader refuses today; where a reader is stricter, the reader stays the judge. Corrected while building (2026-12-08, the plan's deviations log): not every pattern mirrors a reader. Where no reader judges a value the rule is the schema's own and is named in a comment at its key (the `https://` of an address, the severity words, the attestation types, the value rules of `workflows`). And not every feed is an `https://` address: `feeds.trivy-db` is an image reference, so a feed's address is one or the other.

**Acceptance criteria:**

- [x] The suite: one value per kind of pattern and per list of words fails with exit 1 and the key's path

### FR-5: Maps whose keys are data (Req 7.12)

THE Repository SHALL describe each map of `catalogue-policy.yaml` whose keys are data by one pattern for its keys and one shape for its entries.

Notes: `workflows` (a workflow file name), a workflow's `inputs`, `permissions` and `jobs`, `proofs` (a definition name), `triage.ceilings` (a severity), `triage.drills`, `triage.resolved_labels`, `feeds`, `verification.roles` and `verification.required.attestations`. A new workflow, drill or proof entry then needs no schema change, and a misspelled field inside one fails by its path. Corrected in slice 1.6 (2026-12-07): `triage.resolved_labels` is not such a map. Its reader asks for the five grades by name, so the schema names them as fixed keys of one shape, and a misspelled grade fails by name (the plan's deviations log).

**Acceptance criteria:**

- [x] The suite: a misspelled field inside one workflow's declaration and inside one resolved label fails naming its path; an added drill with a well-formed address passes

### FR-6: The check in validation, failing by name (Req 7.12)

WHEN a pull request opens or gains commits THE CI Pipeline SHALL run `scripts/lint-policy-schema.sh` in `validate.yml` beside its two existing schema steps, a script that runs yamale with that schema over `catalogue-policy.yaml` and prints one error annotation per violation naming that file, that key's dotted path, yamale's reason and Req 7.12.

Notes: `scripts/lint-policy-schema.sh [root]`, thin glue around `yamale -s catalogue-policy.schema.yaml catalogue-policy.yaml`: exit 0 with one all-green line, exit 1 with one `::error file=catalogue-policy.yaml::` line per violation, exit 2 naming the cause when yamale cannot judge (no schema, no file, yamale missing). Its suite, `scripts/lint-policy-schema_test.sh`, builds each faulty copy from this repository's file under `mktemp -d`, so it cannot fall behind the file; validate runs the suite like every other. The step's name cites Req 7.12. The two existing schema steps stay as they are: giving them the same script is a follow-up, not this track.

**Acceptance criteria:**

- [x] `scripts/lint-policy-schema.sh .` prints its all-green line on this repository
- [x] The suite: a violation yields exit 1 and an annotation with the path and `Req 7.12`; a missing schema yields exit 2 naming it
- [x] The pull request's validate run shows the lint step and the suite's step green; the repository's other lints stay green

### FR-7: The readers unchanged (Req 7.7, 7.12)

THE Repository SHALL keep every refusal of `release-policy.sh`, `triage-policy.sh`, `definition-lib.sh` and `lint-workflow-policy.sh` as it is.

Notes: no reader is edited by this track. Their suites are the proof.

**Acceptance criteria:**

- [x] The diff of the pull request touches no reader; every suite green

### FR-8: The live exercise and its record (Req 7.11)

THE Repository SHALL record one live refusal on its task 21.2 pull request: one commit that misspells one key of `catalogue-policy.yaml`, that commit's validate run red naming that key, a next commit restoring it, ledger row 7.12 set to `exercised` and one `triage/LOG.md` entry naming both runs.

Notes: the precedent is 9.20, drilled on #430 before it merged. The row's inducer is `pull request`.

**Acceptance criteria:**

- [x] `scripts/lint-live-evidence.sh .` and `scripts/lint-log-anchors.sh all .` green with the row exercised
- [x] The red run's id and its line naming the key are in the LOG entry

### FR-9: Named where a reader meets it (Req 7.1, 7.4, 9.21)

THE Repository SHALL name that schema and its check in `docs/CONVENTIONS.md`, in `docs/user-manual.md`, in `docs/lanes.md`'s validation lane, in `conductor/tech-stack.md` and in `catalogue-policy.yaml`'s header.

Notes: the conventions rule names its check (Req 7.4); the lane's step names Req 7.12 (Req 9.21); the policy file's header gains one sentence: a new key needs its schema line.

**Acceptance criteria:**

- [x] `scripts/lint-conventions.sh` and the link check green; no em-dashes added

## Scope

### In scope

- The schema file, the script that runs it, its suite and their two validate steps (FR-1 to FR-6)
- The live exercise, the ledger row and the LOG entry (FR-8)
- The documents that name the file (FR-9)

### Out of scope

- Any change to a reader or to the policy file's values (FR-7)
- The other small steps: the log and feed addresses, the registry host, `runs-on`, a record per product, the `smoke` kind (tasks 21.3 to 21.6 and 17.5, each its own track)
- A schema for any other file, and the same script for the two existing schema steps
- Tiers, kind folders and the substrate: RFC 0003 and RFC 0002 leave them to the successor unless the owner says otherwise

## Dependencies

| Dependency | Type | Status | Notes |
| --- | --- | --- | --- |
| The spec amendment adding 7.12 | spec | in this pull request | The criterion, its ledger row, the task group |
| yamale 6.1.0 in validate | tool | present | Pinned with its hash; no new tool |
| RFC 0003 | document | proposed, pull request #473 | Cited by name only: no link, because the file is not on main |

## Risks

| Risk | Likelihood | Impact | Mitigation |
| --- | --- | --- | --- |
| A pull request that adds a policy key after the merge fails validation | certain, by design | its author adds one schema line | The policy file's header and the conventions rule say so; the failure names the key |
| A pull request open at the merge that adds a policy key turns main red when it merges | low | validate fails on main until the schema line follows | Open pull requests that touch the policy file are listed in task 21.2's pull request body before its merge |
| The schema is stricter than a reader and refuses a value that works today | low | a false refusal | The first slice holds this repository's file green; every pattern mirrors a reader |
| The schema is looser than a reader | certain in places | none: the reader still refuses | FR-7; the header says what the schema does not judge |
| yamale's wording or the shape of its output changes with a version bump | low | the script finds no violation lines to turn into annotations | The script fails with exit 2 when yamale fails and no line could be read; the suite asserts the exit code and the key's path, and yamale's wording only where the path alone is ambiguous |

## Open questions (the owner's calls)

- [x] (stood as drafted: the spec merged as #492 and was built so in #494) How strict on values: lists of words and patterns as drafted in FR-4, or keys and types only? Drafted: lists and patterns, because each mirrors a refusal a reader already makes and costs one schema line.
- [x] (stood as drafted: one track per step; task 21.3 has its own, policy-addresses_20261208) One track per small step, as RFC 0003 says and as drafted here, or one track with a phase per step? One track per step means one spec pull request more for each step.
- [x] (stood as drafted) The file name and place, `catalogue-policy.schema.yaml` at the root (drafted): rename or move by review.

## References

- `.specs/dhc-catalogue-mvp/requirements.md` Req 7.7, 7.11, 7.12; `.specs/dhc-catalogue-mvp/tasks.md` task group 21; `.specs/dhc-catalogue-mvp/design.md`, "Declared values live in one file"
- `chart/chart.schema.yaml`, `triage/revocations.schema.yaml`; `.github/workflows/validate.yml`, the two schema steps
- `scripts/release-policy.sh`, `scripts/triage-policy.sh`, `scripts/definition-lib.sh`, `scripts/lint-workflow-policy.sh`
- `conductor/workflow.md`, principle 5: every check fails by name citing its criterion
- `docs/live-evidence.md` row 7.12; row 9.20 for the drill's precedent
- RFC 0003 (pull request #473): "What should be settable and is not", item 6
